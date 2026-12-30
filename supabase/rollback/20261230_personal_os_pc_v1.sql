-- Personal OS · Weg zurück für 20261230_personal_os_pc_v1.sql
--
-- Entfernt nur, was diese Migration angelegt hat: verbundene PCs, geteilte Vorschauen und Anfragen.
-- Pläne, Bibliothek, To-dos, Konten und die Workspaces am PC bleiben unberührt. Vom PC angelegte Einträge
-- der Bibliothek bleiben ebenfalls, weil Vorlagen und Pläne schon auf sie verweisen können.
-- Apps und PC merken das von selbst und zeigen, dass kein PC verbunden ist.

begin;

do $$
declare
 f regprocedure;
 tab text;
begin
 foreach tab in array array['pc_commands','pc_devices'] loop
  if exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=tab) then
   execute format('alter publication supabase_realtime drop table public.%I', tab);
  end if;
 end loop;
 -- Die Hüllen zuerst, dann was dahinter liegt.
 for f in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace
  and p.proname in ('pc_connect','pc_report','pc_claim','pc_finish','pc_share','pc_unshare','pc_disconnect','pc_overview','pc_send','pc_command') loop
  execute format('drop function %s', f);
 end loop;
 drop function if exists personal_private.pc_describe(public.pc_commands);
end $$;

drop table if exists public.pc_commands;
drop table if exists public.pc_previews;
drop table if exists personal_private.pc_links;
drop table if exists public.pc_devices;

do $$
declare
 f regprocedure;
begin
 for f in select p.oid::regprocedure from pg_proc p where p.pronamespace='personal_private'::regnamespace
  and (p.proname like 'pc\_%' or p.proname in ('is_layout','is_part','is_label')) loop
  execute format('drop function %s', f);
 end loop;
end $$;

commit;

notify pgrst, 'reload schema';

-- Kontrolle: beide Werte 0.
select (select count(*) from pg_class where relname in ('pc_devices','pc_previews','pc_commands','pc_links')) as tabellen,
 (select count(*) from pg_proc where proname like 'pc\_%' and pronamespace in ('public'::regnamespace,'personal_private'::regnamespace)) as funktionen;
