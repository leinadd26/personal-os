create schema personal_private;
revoke all on schema personal_private from public, anon, authenticated;
grant usage on schema personal_private to authenticated;
create table personal_private.owner_email (
 singleton boolean primary key default true check(singleton),
 email text not null
);
revoke all on personal_private.owner_email from public, anon, authenticated;
create function personal_private.is_owner() returns boolean language sql stable security definer set search_path = '' as $$
 select exists(select 1 from auth.users u join personal_private.owner_email o on lower(u.email)=o.email
 where u.id=auth.uid() and u.email_confirmed_at is not null and u.deleted_at is null and not u.is_anonymous and (u.banned_until is null or u.banned_until<now()))
$$;
revoke all on function personal_private.is_owner() from public,anon,authenticated;
grant execute on function personal_private.is_owner() to authenticated;
create function personal_private.check_revision() returns trigger language plpgsql set search_path = '' as $$
begin
 if tg_op='INSERT' then
  if new.revision<>1 then raise exception 'Initial revision must be 1'; end if;
 elsif new.revision<>old.revision+1 or new.record_key<>old.record_key or new.owner_id<>old.owner_id then
  raise exception 'Stale or invalid revision';
 end if;
 new.updated_at=clock_timestamp();
 return new;
end $$;
revoke all on function personal_private.check_revision() from public,anon,authenticated;
create table public.day_plans (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.day_plans enable row level security;
revoke all on public.day_plans from public,anon,authenticated;
grant select,insert,update on public.day_plans to authenticated;
create policy personal_only on public.day_plans for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.day_plans for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.day_plans;
create table public.day_runs (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.day_runs enable row level security;
revoke all on public.day_runs from public,anon,authenticated;
grant select,insert,update on public.day_runs to authenticated;
create policy personal_only on public.day_runs for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.day_runs for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.day_runs;
create table public.activities (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.activities enable row level security;
revoke all on public.activities from public,anon,authenticated;
grant select,insert,update on public.activities to authenticated;
create policy personal_only on public.activities for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.activities for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.activities;
create table public.workspaces (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.workspaces enable row level security;
revoke all on public.workspaces from public,anon,authenticated;
grant select,insert,update on public.workspaces to authenticated;
create policy personal_only on public.workspaces for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.workspaces for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.workspaces;
create table public.templates (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.templates enable row level security;
revoke all on public.templates from public,anon,authenticated;
grant select,insert,update on public.templates to authenticated;
create policy personal_only on public.templates for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.templates for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.templates;
create table public.devices (
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 record_key text not null check(length(record_key) between 1 and 128),
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 revision bigint not null default 1 check(revision>0),
 is_deleted boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(owner_id,record_key)
);
alter table public.devices enable row level security;
revoke all on public.devices from public,anon,authenticated;
grant select,insert,update on public.devices to authenticated;
create policy personal_only on public.devices for all to authenticated
 using (owner_id=(select auth.uid()) and (select personal_private.is_owner()))
 with check (owner_id=(select auth.uid()) and (select personal_private.is_owner()));
create trigger guard_revision before insert or update on public.devices for each row execute function personal_private.check_revision();
alter publication supabase_realtime add table public.devices;

