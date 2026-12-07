-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- Operator self-registration, administrator approval, and access control.
-- Run this script in Supabase SQL Editor after warehouse_sync.sql.
--
-- New registrations receive role='operator' and approval_status='pending'.
-- Only an approved operator or an admin can access the shared warehouse state.
-- First administrator setup is described at the end of this file.

create table if not exists public.warehouse_operator_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  npk text not null unique,
  email text not null,
  plant text not null check (plant in ('Plant 1', 'Plant 2')),
  role text not null default 'operator' check (role in ('operator', 'admin')),
  approval_status text not null default 'pending' check (approval_status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.warehouse_operator_profiles enable row level security;

create or replace function public.warehouse_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $function$
  select exists (
    select 1
    from public.warehouse_operator_profiles p
    where p.id = (select auth.uid())
      and p.role = 'admin'
      and p.approval_status = 'approved'
  );
$function$;

create or replace function public.warehouse_is_approved()
returns boolean
language sql
stable
security definer
set search_path = public
as $function$
  select exists (
    select 1
    from public.warehouse_operator_profiles p
    where p.id = (select auth.uid())
      and (
        (p.role = 'operator' and p.approval_status = 'approved')
        or (p.role = 'admin' and p.approval_status = 'approved')
      )
  );
$function$;

revoke all on function public.warehouse_is_admin() from public, anon;
revoke all on function public.warehouse_is_approved() from public, anon;
grant execute on function public.warehouse_is_admin() to authenticated;
grant execute on function public.warehouse_is_approved() to authenticated;

revoke all on table public.warehouse_operator_profiles from public, anon;
revoke all on table public.warehouse_operator_profiles from authenticated;
grant select, update on table public.warehouse_operator_profiles to authenticated;

drop policy if exists "warehouse_profile_read_self_or_admin" on public.warehouse_operator_profiles;
create policy "warehouse_profile_read_self_or_admin"
  on public.warehouse_operator_profiles
  for select
  to authenticated
  using (id = (select auth.uid()) or public.warehouse_is_admin());

drop policy if exists "warehouse_profile_update_admin_only" on public.warehouse_operator_profiles;
create policy "warehouse_profile_update_admin_only"
  on public.warehouse_operator_profiles
  for update
  to authenticated
  using (public.warehouse_is_admin())
  with check (public.warehouse_is_admin());

create or replace function public.handle_new_warehouse_operator()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  metadata jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  new_name text := nullif(trim(metadata ->> 'full_name'), '');
  new_npk text := upper(nullif(trim(metadata ->> 'npk'), ''));
  new_plant text := nullif(trim(metadata ->> 'plant'), '');
begin
  if new_name is null or new_npk is null or new_plant not in ('Plant 1', 'Plant 2') then
    raise exception 'REGISTRATION_DATA_INCOMPLETE';
  end if;

  insert into public.warehouse_operator_profiles
    (id, full_name, npk, email, plant, role, approval_status)
  values
    (new.id, new_name, new_npk, lower(new.email), new_plant, 'operator', 'pending');

  return new;
end;
$function$;

drop trigger if exists on_auth_user_created_warehouse_operator on auth.users;
create trigger on_auth_user_created_warehouse_operator
  after insert on auth.users
  for each row execute procedure public.handle_new_warehouse_operator();

-- Replace the original authenticated-only policies with approval-aware policies.
drop policy if exists "warehouse_state_read_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_read_approved"
  on public.warehouse_app_state
  for select
  to authenticated
  using (public.warehouse_is_approved());

drop policy if exists "warehouse_state_insert_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_insert_approved"
  on public.warehouse_app_state
  for insert
  to authenticated
  with check (
    id = 'pt-abdi-putra-pratama'
    and updated_by = (select auth.uid())
    and public.warehouse_is_approved()
  );

drop policy if exists "warehouse_state_update_authenticated" on public.warehouse_app_state;
create policy "warehouse_state_update_approved"
  on public.warehouse_app_state
  for update
  to authenticated
  using (public.warehouse_is_approved())
  with check (
    id = 'pt-abdi-putra-pratama'
    and updated_by = (select auth.uid())
    and public.warehouse_is_approved()
  );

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

  if not public.warehouse_is_approved() then
    raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED';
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

-- FIRST ADMINISTRATOR SETUP:
-- 1. Register your own account using the website form.
-- 2. Confirm the email if Supabase requests it.
-- 3. Replace the email below with your registered email, then run this UPDATE.
--
-- update public.warehouse_operator_profiles
--    set role = 'admin', approval_status = 'approved', updated_at = now()
--  where lower(email) = lower('admin@company.com');
--
-- Do not expose the Supabase service_role/secret key in the website.
