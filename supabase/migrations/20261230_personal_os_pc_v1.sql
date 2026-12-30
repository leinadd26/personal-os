-- Personal OS · PC verbinden (Phase 13.2)
--
-- Ergänzt drei Tabellen und ihre Funktionen neben den vorhandenen. Bestehende Tabellen, Daten, Regeln und
-- Zugänge ändert sie nicht. Voraussetzung ist die erste Einrichtung (personal_os_private_sync_v1).
-- Darf mehrfach ausgeführt werden. Alles läuft in einer Transaktion: Schlägt etwas fehl, bleibt alles, wie es war.
-- Der Weg zurück steht in supabase/rollback/20261230_personal_os_pc_v1.sql.
--
-- Wer darf was: Lesen darf nur das eigene Konto. Geschrieben wird ausschließlich über die Funktionen unten.
-- Was der PC meldet, nimmt der Server nur von der Anmeldung an, mit der dieser PC verbunden wurde.

begin;

do $$
begin
 if to_regprocedure('personal_private.is_owner()') is null or to_regclass('public.workspaces') is null then
  raise exception 'Die erste Einrichtung (personal_os_private_sync_v1) fehlt in diesem Projekt.';
 end if;
end $$;

-- MARK: Tabellen

-- Ein verbundener PC und was auf ihm gerade gilt. Ändert sich nur, wenn sich wirklich etwas ändert.
create table if not exists public.pc_devices (
 owner_id uuid not null references auth.users(id) on delete cascade,
 device_id uuid not null,
 name text not null check(length(name) between 1 and 60),
 is_connected boolean not null default true,
 state text not null default 'offline' check(state in ('ready','locked','offline')),
 -- Der aktive Workspace. Leer trotz laufender Sitzung heißt: aktiv ist einer, der nicht geteilt wird.
 workspace_id text check(length(workspace_id) between 1 and 128),
 session_id uuid,
 -- Fenster stehen nach einem Neustart nicht mehr so, wie der Workspace sie hinterlassen hat.
 is_changed boolean not null default false,
 can_restore boolean not null default false,
 changed_at timestamptz not null default now(),
 primary key(owner_id,device_id),
 check(session_id is not null or (workspace_id is null and not is_changed and not can_restore))
);

-- Lebenszeichen und Anmeldung des PCs. Getrennt, damit ein Lebenszeichen niemanden weckt.
create table if not exists personal_private.pc_links (
 owner_id uuid not null,
 device_id uuid not null,
 auth_session uuid not null,
 seen_at timestamptz not null default now(),
 -- Meldungen können sich überholen. Es gilt die mit der höchsten Nummer.
 report_no bigint not null default 0,
 primary key(owner_id,device_id),
 foreign key(owner_id,device_id) references public.pc_devices(owner_id,device_id) on delete cascade
);

-- Nur Monitore, relative Rechtecke und Programmnamen. personal_private.is_layout() lässt nichts anderes zu.
create table if not exists public.pc_previews (
 owner_id uuid not null,
 device_id uuid not null,
 workspace_id text not null check(length(workspace_id) between 1 and 128),
 revision integer not null check(revision>0),
 layout jsonb not null,
 updated_at timestamptz not null default now(),
 primary key(owner_id,device_id,workspace_id),
 foreign key(owner_id,device_id) references public.pc_devices(owner_id,device_id) on delete cascade
);

create table if not exists public.pc_commands (
 -- Vergibt das iPhone. Dieselbe Anfrage zweimal zu senden legt keine zweite an.
 request_id uuid primary key,
 owner_id uuid not null,
 device_id uuid not null,
 kind text not null check(kind in ('start','switch','end_restore','end_keep')),
 workspace_id text check(length(workspace_id) between 1 and 128),
 revision integer,
 expected_session uuid,
 issuer_session uuid not null,
 status text not null default 'open' check(status in ('open','claimed','done','partial','refused','failed','cancelled','unclear')),
 reason text check(reason in ('locked','busy','outdated','choice','missing_windows','missing_monitor','nothing_to_restore','not_shared','too_late','error')),
 arranged integer check(arranged between 0 and 999),
 total integer check(total between 0 and 999),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null,
 claimed_at timestamptz,
 finished_at timestamptz,
 foreign key(owner_id,device_id) references public.pc_devices(owner_id,device_id) on delete cascade,
 check((kind in ('start','switch')) = (workspace_id is not null and revision is not null)),
 check((kind='start') = (expected_session is null))
);
-- Nie zwei Aktionen gleichzeitig auf einem PC.
create unique index if not exists pc_commands_one_at_a_time on public.pc_commands(owner_id,device_id) where status in ('open','claimed');
create index if not exists pc_commands_latest on public.pc_commands(owner_id,device_id,created_at desc);

-- MARK: Zugriff

revoke all on personal_private.pc_links from public,anon,authenticated;
do $$
declare
 tab text;
begin
 foreach tab in array array['pc_devices','pc_previews','pc_commands'] loop
  execute format('alter table public.%I enable row level security', tab);
  execute format('revoke all on public.%I from public,anon,authenticated', tab);
  execute format('grant select on public.%I to authenticated', tab);
  execute format('drop policy if exists personal_only on public.%I', tab);
  execute format($sql$
   create policy personal_only on public.%I for select to authenticated
    using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))$sql$, tab);
 end loop;
 foreach tab in array array['pc_devices','pc_commands'] loop
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=tab) then
   execute format('alter publication supabase_realtime add table public.%I', tab);
  end if;
 end loop;
end $$;

-- MARK: Prüfungen

-- Die Anmeldung, aus der ein Aufruf kommt. Eine abgemeldete zählt nicht mehr, auch wenn ihr Token noch gilt.
create or replace function personal_private.pc_auth_session() returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
 session uuid := nullif(auth.jwt()->>'session_id','')::uuid;
begin
 if not personal_private.is_owner() or session is null
  or not exists(select 1 from auth.sessions s where s.id=session and s.user_id=auth.uid()) then
  raise exception 'Kein Zugriff' using errcode='42501';
 end if;
 return session;
end $$;

-- Nur für den PC selbst: die Anmeldung muss die sein, mit der er verbunden wurde.
create or replace function personal_private.pc_require(p_device uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin
 if not exists(select 1 from personal_private.pc_links l join public.pc_devices d using(owner_id,device_id)
  where l.owner_id=auth.uid() and l.device_id=p_device and l.auth_session=personal_private.pc_auth_session() and d.is_connected) then
  raise exception 'Dieser PC ist nicht verbunden' using errcode='42501';
 end if;
end $$;

create or replace function personal_private.is_part(v jsonb, lowest numeric, highest numeric) returns boolean language sql immutable set search_path = '' as $$
 select case when jsonb_typeof(v)='number' then v::text::numeric between lowest and highest else false end
$$;

-- Ein Name, wie er angezeigt wird. Pfade und Adressen fallen durch.
create or replace function personal_private.is_label(v jsonb, longest integer) returns boolean language sql immutable set search_path = '' as $$
 select case when jsonb_typeof(v)='string' then length(v#>>'{}') between 1 and longest and (v#>>'{}') !~ '\\|://|[[:cntrl:]]|^/' else false end
$$;

create or replace function personal_private.is_layout(v jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare
 monitor jsonb;
 part jsonb;
begin
 if jsonb_typeof(v) is distinct from 'object' or jsonb_typeof(v->'monitors') is distinct from 'array' then return false; end if;
 if exists(select 1 from jsonb_object_keys(v) k where k<>'monitors') or jsonb_array_length(v->'monitors') not between 1 and 8 then return false; end if;
 for monitor in select jsonb_array_elements(v->'monitors') loop
  if jsonb_typeof(monitor)<>'object' or exists(select 1 from jsonb_object_keys(monitor) k where k not in ('name','isMain','x','y','width','height','windows')) then return false; end if;
  -- Anteile an der Breite des ganzen Schreibtischs.
  if not (personal_private.is_label(monitor->'name',40) and coalesce(jsonb_typeof(monitor->'isMain'),'')='boolean'
   and personal_private.is_part(monitor->'x',0,1) and personal_private.is_part(monitor->'y',0,8)
   and personal_private.is_part(monitor->'width',0.01,1) and personal_private.is_part(monitor->'height',0.01,8)
   and coalesce(jsonb_typeof(monitor->'windows'),'')='array') then return false; end if;
  if jsonb_array_length(monitor->'windows')>40 then return false; end if;
  for part in select jsonb_array_elements(monitor->'windows') loop
   if jsonb_typeof(part)<>'object' or exists(select 1 from jsonb_object_keys(part) k where k not in ('app','x','y','width','height')) then return false; end if;
   -- Anteile am Monitor. Fenster dürfen etwas überstehen.
   if not (personal_private.is_label(part->'app',60)
    and personal_private.is_part(part->'x',-2,2) and personal_private.is_part(part->'y',-2,2)
    and personal_private.is_part(part->'width',0,4) and personal_private.is_part(part->'height',0,4)) then return false; end if;
  end loop;
 end loop;
 return true;
end $$;

do $$
begin
 if not exists(select 1 from pg_constraint where conname='pc_previews_only_layout' and conrelid='public.pc_previews'::regclass) then
  alter table public.pc_previews add constraint pc_previews_only_layout check(personal_private.is_layout(layout));
 end if;
end $$;

-- Wie lange ein Lebenszeichen gilt, wie lange eine Anfrage angenommen wird, wie lange auf ein Ergebnis gewartet wird.
create or replace function personal_private.pc_fresh() returns interval language sql immutable set search_path = '' as $$ select interval '40 seconds' $$;
create or replace function personal_private.pc_acceptance() returns interval language sql immutable set search_path = '' as $$ select interval '10 seconds' $$;
create or replace function personal_private.pc_patience() returns interval language sql immutable set search_path = '' as $$ select interval '45 seconds' $$;

-- Was aus einer Anfrage geworden ist. Abgelaufen ist sie, sobald die Frist um ist, auch wenn das niemand eingetragen hat.
create or replace function personal_private.pc_describe(c public.pc_commands) returns jsonb language sql volatile set search_path = '' as $$
 select jsonb_build_object('request',c.request_id,'kind',c.kind,'workspace',c.workspace_id,'reason',c.reason,'arranged',c.arranged,'total',c.total,
  'status',case
   when c.status='open' and c.expires_at<=clock_timestamp() then 'expired'
   when c.status='claimed' and c.claimed_at+personal_private.pc_patience()<=clock_timestamp() then 'unclear'
   else c.status end)
$$;

-- Räumt den Platz für die nächste Anfrage: Abgelaufenes wird nicht mehr angenommen, Verlorenes bleibt unklar.
create or replace function personal_private.pc_settle(p_device uuid) returns void language sql volatile security definer set search_path = '' as $$
 update public.pc_commands set status=case when status='open' then 'cancelled' else 'unclear' end, finished_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device
  and (status='open' and expires_at<=clock_timestamp() or status='claimed' and claimed_at+personal_private.pc_patience()<=clock_timestamp())
$$;

-- MARK: Der PC

-- Verbindet diesen PC mit der Anmeldung, aus der der Aufruf kommt. Was von einem früheren Lauf offen ist, wird nie nachgeholt.
create or replace function personal_private.pc_connect(p_device uuid, p_name text) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
 session uuid := personal_private.pc_auth_session();
begin
 insert into public.pc_devices(owner_id,device_id,name) values(auth.uid(),p_device,p_name)
 on conflict(owner_id,device_id) do update set name=excluded.name, is_connected=true, state='offline',
  workspace_id=null, session_id=null, is_changed=false, can_restore=false, changed_at=clock_timestamp();
 insert into personal_private.pc_links(owner_id,device_id,auth_session,seen_at) values(auth.uid(),p_device,session,clock_timestamp())
 on conflict(owner_id,device_id) do update set auth_session=excluded.auth_session, seen_at=excluded.seen_at, report_no=0;
 update public.pc_commands set status=case when status='open' then 'cancelled' else 'unclear' end, finished_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device and status in ('open','claimed');
 return jsonb_build_object('previews',coalesce((select jsonb_object_agg(workspace_id,revision) from public.pc_previews where owner_id=auth.uid() and device_id=p_device),'{}'::jsonb));
end $$;

-- Lebenszeichen mit dem tatsächlichen Zustand.
create or replace function personal_private.pc_report(p_device uuid, p_no bigint, p_state text, p_workspace text, p_session uuid, p_changed boolean, p_restorable boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
 perform personal_private.pc_require(p_device);
 update personal_private.pc_links set seen_at=clock_timestamp(), report_no=p_no where owner_id=auth.uid() and device_id=p_device and report_no<p_no;
 if found then
  update public.pc_devices set state=p_state, workspace_id=p_workspace, session_id=p_session, is_changed=p_changed, can_restore=p_restorable, changed_at=clock_timestamp()
  where owner_id=auth.uid() and device_id=p_device
   and (state,workspace_id,session_id,is_changed,can_restore) is distinct from (p_state,p_workspace,p_session,p_changed,p_restorable);
 end if;
 return jsonb_build_object('isWaiting',exists(select 1 from public.pc_commands where owner_id=auth.uid() and device_id=p_device and status='open' and expires_at>clock_timestamp()));
end $$;

-- Übernimmt die eine offene Anfrage. Eine übernommene kommt nie wieder, auch nicht nach einem Absturz.
create or replace function personal_private.pc_claim(p_device uuid) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
 taken public.pc_commands;
begin
 perform personal_private.pc_require(p_device);
 update public.pc_commands set status='claimed', claimed_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device and status='open' and expires_at>clock_timestamp()
 returning * into taken;
 if taken.request_id is null then return null; end if;
 return jsonb_build_object('request',taken.request_id,'kind',taken.kind,'workspace',taken.workspace_id,'revision',taken.revision,'session',taken.expected_session);
end $$;

-- Das Ergebnis und der neue Zustand in einem Schritt. Noch einmal gesendet ändert es nichts.
create or replace function personal_private.pc_finish(p_device uuid, p_request uuid, p_status text, p_reason text, p_arranged integer, p_total integer,
 p_no bigint, p_state text, p_workspace text, p_session uuid, p_changed boolean, p_restorable boolean)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
 if p_status is null or p_status not in ('done','partial','refused','failed') then raise exception 'Unbekanntes Ergebnis' using errcode='22023'; end if;
 perform personal_private.pc_report(p_device,p_no,p_state,p_workspace,p_session,p_changed,p_restorable);
 update public.pc_commands set status=p_status, reason=p_reason, arranged=p_arranged, total=p_total, finished_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device and request_id=p_request and status in ('claimed','unclear') and claimed_at is not null;
end $$;

create or replace function personal_private.pc_share(p_device uuid, p_workspace text, p_revision integer, p_layout jsonb) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
 perform personal_private.pc_require(p_device);
 insert into public.pc_previews(owner_id,device_id,workspace_id,revision,layout) values(auth.uid(),p_device,p_workspace,p_revision,p_layout)
 on conflict(owner_id,device_id,workspace_id) do update set revision=excluded.revision, layout=excluded.layout, updated_at=clock_timestamp();
 update public.pc_devices set changed_at=clock_timestamp() where owner_id=auth.uid() and device_id=p_device;
end $$;

create or replace function personal_private.pc_unshare(p_device uuid, p_workspace text) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
 perform personal_private.pc_require(p_device);
 delete from public.pc_previews where owner_id=auth.uid() and device_id=p_device and workspace_id=p_workspace;
 update public.pc_devices set changed_at=clock_timestamp() where owner_id=auth.uid() and device_id=p_device;
end $$;

-- Nimmt Freigabe, Status und geteilte Vorschauen zurück. Die Einträge der Bibliothek bleiben.
create or replace function personal_private.pc_disconnect(p_device uuid) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
 perform personal_private.pc_auth_session();
 update public.pc_commands set status=case when status='open' then 'cancelled' else 'unclear' end, finished_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device and status in ('open','claimed');
 delete from public.pc_previews where owner_id=auth.uid() and device_id=p_device;
 delete from personal_private.pc_links where owner_id=auth.uid() and device_id=p_device;
 update public.pc_devices set is_connected=false, state='offline', workspace_id=null, session_id=null, is_changed=false, can_restore=false, changed_at=clock_timestamp()
 where owner_id=auth.uid() and device_id=p_device;
end $$;

-- MARK: iPhone und iPad

-- Alles, was eine Karte braucht. Das Alter rechnet der Server, damit falsch gehende Uhren nichts ausmachen.
create or replace function personal_private.pc_overview() returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
 perform personal_private.pc_auth_session();
 return jsonb_build_object('now',extract(epoch from clock_timestamp()),'fresh',extract(epoch from personal_private.pc_fresh()),
  'pcs',coalesce((select jsonb_agg(jsonb_build_object(
   'id',d.device_id,'name',d.name,'state',d.state,'age',greatest(0,extract(epoch from clock_timestamp()-l.seen_at)),
   'workspace',d.workspace_id,'session',d.session_id,'isChanged',d.is_changed,'canRestore',d.can_restore,
   'previews',coalesce((select jsonb_agg(jsonb_build_object('workspace',p.workspace_id,'revision',p.revision,'layout',p.layout) order by p.workspace_id)
    from public.pc_previews p where p.owner_id=d.owner_id and p.device_id=d.device_id),'[]'::jsonb),
   'command',(select personal_private.pc_describe(c) from public.pc_commands c where c.owner_id=d.owner_id and c.device_id=d.device_id order by c.created_at desc limit 1)
  ) order by l.seen_at desc) from public.pc_devices d join personal_private.pc_links l using(owner_id,device_id) where d.owner_id=auth.uid() and d.is_connected),'[]'::jsonb));
end $$;

-- Fragt eine Aktion an. Abgelehntes wird gar nicht erst angelegt.
-- p_asked_at ist die Serverzeit, zu der getippt wurde. Eine Anfrage, die unterwegs hängen blieb, startet nichts mehr.
create or replace function personal_private.pc_send(p_request uuid, p_device uuid, p_kind text, p_workspace text, p_revision integer, p_session uuid, p_asked_at double precision)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
 issuer uuid := personal_private.pc_auth_session();
 pc public.pc_devices;
 known public.pc_commands;
 seen timestamptz;
begin
 if p_kind is null or p_kind not in ('start','switch','end_restore','end_keep') then raise exception 'Unbekannte Aktion' using errcode='22023'; end if;
 -- Eine Anfrage nach der anderen.
 select * into pc from public.pc_devices where owner_id=auth.uid() and device_id=p_device for update;
 select * into known from public.pc_commands where request_id=p_request and owner_id=auth.uid();
 if found then return personal_private.pc_describe(known); end if;
 if pc.device_id is null or not pc.is_connected then return jsonb_build_object('request',p_request,'status','refused','reason','not_connected'); end if;
 if p_asked_at is null or abs(extract(epoch from clock_timestamp())-p_asked_at)>extract(epoch from personal_private.pc_acceptance()) then
  return jsonb_build_object('request',p_request,'status','expired');
 end if;

 perform personal_private.pc_settle(p_device);
 select * into known from public.pc_commands where owner_id=auth.uid() and device_id=p_device and status in ('open','claimed');
 if found then
  -- Zweimal getippt ist einmal gemeint.
  if known.issuer_session=issuer and known.kind=p_kind and known.workspace_id is not distinct from p_workspace then return personal_private.pc_describe(known); end if;
  return jsonb_build_object('request',p_request,'status','refused','reason','busy');
 end if;

 select seen_at into seen from personal_private.pc_links where owner_id=auth.uid() and device_id=p_device;
 if seen is null or seen+personal_private.pc_fresh()<=clock_timestamp() or pc.state='offline' then return jsonb_build_object('request',p_request,'status','refused','reason','offline'); end if;
 if pc.state='locked' then return jsonb_build_object('request',p_request,'status','refused','reason','locked'); end if;
 if pc.session_id is distinct from p_session or (p_kind='start') is distinct from (p_session is null) then return jsonb_build_object('request',p_request,'status','refused','reason','outdated'); end if;
 if p_kind in ('start','switch') then
  if not exists(select 1 from public.pc_previews where owner_id=auth.uid() and device_id=p_device and workspace_id=p_workspace) then return jsonb_build_object('request',p_request,'status','refused','reason','not_shared'); end if;
  if not exists(select 1 from public.pc_previews where owner_id=auth.uid() and device_id=p_device and workspace_id=p_workspace and revision=p_revision) then return jsonb_build_object('request',p_request,'status','refused','reason','outdated'); end if;
  if not exists(select 1 from public.workspaces where owner_id=auth.uid() and record_key=p_workspace and not is_deleted and payload->'isArchived' is distinct from 'true'::jsonb) then
   return jsonb_build_object('request',p_request,'status','refused','reason','archived');
  end if;
 end if;

 delete from public.pc_commands where owner_id=auth.uid() and device_id=p_device and created_at<clock_timestamp()-interval '1 day';
 insert into public.pc_commands(request_id,owner_id,device_id,kind,workspace_id,revision,expected_session,issuer_session,created_at,expires_at)
 values(p_request,auth.uid(),p_device,p_kind,case when p_kind in ('start','switch') then p_workspace end,case when p_kind in ('start','switch') then p_revision end,
  p_session,issuer,clock_timestamp(),clock_timestamp()+personal_private.pc_acceptance())
 returning * into known;
 return personal_private.pc_describe(known);
end $$;

-- Was aus einer gesendeten Anfrage wurde, falls die Antwort verloren ging. Null, wenn sie nie ankam.
create or replace function personal_private.pc_command(p_request uuid) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
 known public.pc_commands;
begin
 perform personal_private.pc_auth_session();
 select * into known from public.pc_commands where request_id=p_request and owner_id=auth.uid();
 return case when found then personal_private.pc_describe(known) end;
end $$;

-- MARK: Schnittstelle

-- Dünne Hüllen ohne eigene Rechte. Die Prüfungen stehen in den Funktionen dahinter.
create or replace function public.pc_connect(p_device uuid, p_name text) returns jsonb language sql volatile set search_path = '' as $$ select personal_private.pc_connect(p_device,p_name) $$;
create or replace function public.pc_report(p_device uuid, p_no bigint, p_state text, p_workspace text, p_session uuid, p_changed boolean, p_restorable boolean) returns jsonb language sql volatile set search_path = '' as $$
 select personal_private.pc_report(p_device,p_no,p_state,p_workspace,p_session,p_changed,p_restorable) $$;
create or replace function public.pc_claim(p_device uuid) returns jsonb language sql volatile set search_path = '' as $$ select personal_private.pc_claim(p_device) $$;
create or replace function public.pc_finish(p_device uuid, p_request uuid, p_status text, p_reason text, p_arranged integer, p_total integer,
 p_no bigint, p_state text, p_workspace text, p_session uuid, p_changed boolean, p_restorable boolean) returns void language sql volatile set search_path = '' as $$
 select personal_private.pc_finish(p_device,p_request,p_status,p_reason,p_arranged,p_total,p_no,p_state,p_workspace,p_session,p_changed,p_restorable) $$;
create or replace function public.pc_share(p_device uuid, p_workspace text, p_revision integer, p_layout jsonb) returns void language sql volatile set search_path = '' as $$ select personal_private.pc_share(p_device,p_workspace,p_revision,p_layout) $$;
create or replace function public.pc_unshare(p_device uuid, p_workspace text) returns void language sql volatile set search_path = '' as $$ select personal_private.pc_unshare(p_device,p_workspace) $$;
create or replace function public.pc_disconnect(p_device uuid) returns void language sql volatile set search_path = '' as $$ select personal_private.pc_disconnect(p_device) $$;
create or replace function public.pc_overview() returns jsonb language sql volatile set search_path = '' as $$ select personal_private.pc_overview() $$;
create or replace function public.pc_send(p_request uuid, p_device uuid, p_kind text, p_workspace text, p_revision integer, p_session uuid, p_asked_at double precision) returns jsonb language sql volatile set search_path = '' as $$
 select personal_private.pc_send(p_request,p_device,p_kind,p_workspace,p_revision,p_session,p_asked_at) $$;
create or replace function public.pc_command(p_request uuid) returns jsonb language sql volatile set search_path = '' as $$ select personal_private.pc_command(p_request) $$;

do $$
declare
 f regprocedure;
begin
 for f in select p.oid::regprocedure from pg_proc p where p.pronamespace in ('public'::regnamespace,'personal_private'::regnamespace)
  and (p.proname like 'pc\_%' or p.proname in ('is_layout','is_part','is_label')) loop
  execute format('revoke all on function %s from public,anon,authenticated', f);
 end loop;
 for f in select p.oid::regprocedure from pg_proc p where p.pronamespace in ('public'::regnamespace,'personal_private'::regnamespace)
  and p.proname in ('pc_connect','pc_report','pc_claim','pc_finish','pc_share','pc_unshare','pc_disconnect','pc_overview','pc_send','pc_command') loop
  execute format('grant execute on function %s to authenticated', f);
 end loop;
end $$;

commit;

-- Die Schnittstelle soll Tabellen und Funktionen sofort kennen.
notify pgrst, 'reload schema';

-- Kontrolle: drei Zeilen. "zugriffsschutz" und "nur_lesen" überall true, "realtime" bei pc_commands und pc_devices true.
select c.relname as tabelle,
 c.relrowsecurity as zugriffsschutz,
 has_table_privilege('authenticated',c.oid,'select') and not has_table_privilege('authenticated',c.oid,'insert,update,delete') and not has_table_privilege('anon',c.oid,'select') as nur_lesen,
 exists(select 1 from pg_publication_tables r where r.pubname='supabase_realtime' and r.schemaname='public' and r.tablename=c.relname) as realtime,
 (select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and p.proname like 'pc\_%') as funktionen
from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('pc_devices','pc_previews','pc_commands')
order by 1;
