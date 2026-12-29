-- Personal OS · To-dos und Routinen
--
-- Ergänzt drei Tabellen neben den vorhandenen. Bestehende Tabellen, Daten und Zugänge ändert sie nicht.
-- Voraussetzung ist die erste Einrichtung (personal_os_private_sync_v1). Sie bringt die Prüfungen
-- personal_private.is_owner() und personal_private.check_revision() mit, die hier weiterverwendet werden.
-- Darf mehrfach ausgeführt werden. Alles läuft in einer Transaktion: Schlägt etwas fehl, bleibt alles, wie es war.

begin;

do $$
declare
 tab text;
begin
 if to_regprocedure('personal_private.is_owner()') is null
  or to_regprocedure('personal_private.check_revision()') is null then
  raise exception 'Die erste Einrichtung (personal_os_private_sync_v1) fehlt in diesem Projekt.';
 end if;

 foreach tab in array array['todos', 'routines', 'routine_completions'] loop
  execute format($sql$
   create table if not exists public.%I (
    owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
    record_key text not null check(length(record_key) between 1 and 128),
    payload jsonb not null check(jsonb_typeof(payload)='object'),
    revision bigint not null default 1 check(revision>0),
    is_deleted boolean not null default false,
    updated_at timestamptz not null default now(),
    primary key(owner_id,record_key)
   )$sql$, tab);
  execute format('alter table public.%I enable row level security', tab);
  execute format('revoke all on public.%I from public,anon,authenticated', tab);
  execute format('grant select,insert,update on public.%I to authenticated', tab);

  execute format('drop policy if exists personal_only on public.%I', tab);
  execute format($sql$
   create policy personal_only on public.%I for all to authenticated
    using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
    with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()))$sql$, tab);

  execute format('drop trigger if exists guard_revision on public.%I', tab);
  execute format($sql$
   create trigger guard_revision before insert or update on public.%I
    for each row execute function personal_private.check_revision()$sql$, tab);

  if not exists (
   select 1 from pg_publication_tables
   where pubname='supabase_realtime' and schemaname='public' and tablename=tab
  ) then
   execute format('alter publication supabase_realtime add table public.%I', tab);
  end if;
 end loop;
end $$;

commit;

-- Die Schnittstelle soll die neuen Tabellen sofort kennen.
notify pgrst, 'reload schema';

-- Kontrolle: drei Zeilen, überall "true".
select c.relname as tabelle,
 c.relrowsecurity as zugriffsschutz,
 exists(select 1 from pg_policies p where p.schemaname='public' and p.tablename=c.relname and p.policyname='personal_only') as nur_eigentuemer,
 exists(select 1 from pg_trigger t where t.tgrelid=c.oid and t.tgname='guard_revision') as revisionsschutz,
 exists(select 1 from pg_publication_tables r where r.pubname='supabase_realtime' and r.schemaname='public' and r.tablename=c.relname) as realtime
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('todos','routines','routine_completions')
order by 1;
