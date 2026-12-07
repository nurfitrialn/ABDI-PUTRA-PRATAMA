-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- Shared state for the GitHub Pages application.
-- Run once (or rerun safely) in Supabase SQL Editor.
--
-- IMPORTANT:
-- 1. After this base schema is installed, run supabase/operator_registration.sql.
-- 2. The second migration gates public self-registration behind Admin approval.
-- 3. Enable email sign-ups only after the operator-registration migration is applied.
-- 4. Never put a Supabase service_role/secret key in the website.

create table if not exists public.warehouse_app_state (
  id text primary key check (id = 'pt-abdi-putra-pratama'),
  payload jsonb not null,
  revision bigint not null default 1 check (revision >= 1),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

alter table public.warehouse_app_state enable row level security;

revoke all on table public.warehouse_app_state from anon, public;
revoke all on table public.warehouse_app_state from authenticated;
grant select, insert, update on table public.warehouse_app_state to authenticated;

drop policy if exists "warehouse_state_read_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_read_authenticated"
  on public.warehouse_app_state
  for select
  to authenticated
  using (true);

drop policy if exists "warehouse_state_insert_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_insert_authenticated"
  on public.warehouse_app_state
  for insert
  to authenticated
  with check (id = 'pt-abdi-putra-pratama' and updated_by = (select auth.uid()));

drop policy if exists "warehouse_state_update_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_update_authenticated"
  on public.warehouse_app_state
  for update
  to authenticated
  using (id = 'pt-abdi-putra-pratama')
  with check (id = 'pt-abdi-putra-pratama' and updated_by = (select auth.uid()));

create or replace function public.save_warehouse_app_state(
  p_expected_revision bigint,
  p_payload jsonb
)
returns table (
  new_revision bigint,
  new_updated_at timestamptz
)
language plpgsql
security invoker
set search_path = public
as $function$
declare
  current_revision bigint;
  saved_revision bigint;
  saved_time timestamptz;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'INVALID_WAREHOUSE_PAYLOAD';
  end if;

  if jsonb_typeof(p_payload -> 'records') is distinct from 'array'
     or jsonb_typeof(p_payload -> 'stockLimits') is distinct from 'object'
     or jsonb_typeof(p_payload -> 'trashItems') is distinct from 'array'
     or jsonb_typeof(p_payload -> 'deliveryNotes') is distinct from 'array' then
    raise exception 'INVALID_WAREHOUSE_PAYLOAD_SHAPE';
  end if;

  select s.revision
    into current_revision
    from public.warehouse_app_state as s
   where s.id = 'pt-abdi-putra-pratama'
   for update;

  if not found then
    if coalesce(p_expected_revision, 0) <> 0 then
      raise exception 'SYNC_CONFLICT: cloud state was initialized by another device';
    end if;

    begin
      insert into public.warehouse_app_state (
        id, payload, revision, updated_at, updated_by
      )
      values (
        'pt-abdi-putra-pratama',
        p_payload,
        1,
        now(),
        (select auth.uid())
      )
      returning revision, updated_at into saved_revision, saved_time;
    exception when unique_violation then
      raise exception 'SYNC_CONFLICT: cloud state was initialized by another device';
    end;
  else
    if current_revision <> p_expected_revision then
      raise exception 'SYNC_CONFLICT: another device saved newer data; reload cloud data before saving';
    end if;

    update public.warehouse_app_state as s
       set payload = p_payload,
           revision = s.revision + 1,
           updated_at = now(),
           updated_by = (select auth.uid())
     where s.id = 'pt-abdi-putra-pratama'
     returning s.revision, s.updated_at into saved_revision, saved_time;
  end if;

  return query select saved_revision, saved_time;
end;
$function$;

revoke all on function public.save_warehouse_app_state(bigint, jsonb) from public, anon;
grant execute on function public.save_warehouse_app_state(bigint, jsonb) to authenticated;

-- Enable database-change notifications for live updates when the application subscribes.
do $publication$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1
         from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'warehouse_app_state'
     ) then
    execute 'alter publication supabase_realtime add table public.warehouse_app_state';
  end if;
end;
$publication$;
