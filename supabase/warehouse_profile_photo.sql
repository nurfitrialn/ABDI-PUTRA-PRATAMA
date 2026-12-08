-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- Private profile photo storage. Run once in Supabase SQL Editor.
-- Requires supabase/operator_registration.sql and supabase/warehouse_profile_edit.sql.

alter table public.warehouse_operator_profiles
  add column if not exists avatar_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'warehouse-avatars',
  'warehouse-avatars',
  false,
  3145728,
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update
set public = false,
    file_size_limit = 3145728,
    allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "warehouse_avatar_read_own_or_admin" on storage.objects;
create policy "warehouse_avatar_read_own_or_admin"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'warehouse-avatars'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.warehouse_is_admin()
    )
  );

drop policy if exists "warehouse_avatar_insert_own" on storage.objects;
create policy "warehouse_avatar_insert_own"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'warehouse-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and public.warehouse_is_approved()
  );

drop policy if exists "warehouse_avatar_update_own" on storage.objects;
create policy "warehouse_avatar_update_own"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'warehouse-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and public.warehouse_is_approved()
  )
  with check (
    bucket_id = 'warehouse-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and public.warehouse_is_approved()
  );

drop policy if exists "warehouse_avatar_delete_own" on storage.objects;
create policy "warehouse_avatar_delete_own"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'warehouse-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and public.warehouse_is_approved()
  );

create or replace function public.update_my_warehouse_avatar(p_avatar_path text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  current_user_id uuid := (select auth.uid());
  saved_path text;
begin
  if current_user_id is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if not public.warehouse_is_approved() then
    raise exception 'ACCOUNT_NOT_APPROVED';
  end if;

  if p_avatar_path is not null
     and p_avatar_path !~ (
       '^' || current_user_id::text || '/avatar-[a-f0-9-]+\.(jpg|jpeg|png|webp)$'
     ) then
    raise exception 'INVALID_AVATAR_PATH';
  end if;

  update public.warehouse_operator_profiles as p
     set avatar_path = p_avatar_path,
         updated_at = now()
   where p.id = current_user_id
   returning p.avatar_path into saved_path;

  if not found then
    raise exception 'PROFILE_NOT_FOUND';
  end if;

  return jsonb_build_object('avatar_path', saved_path);
end;
$function$;

revoke all on function public.update_my_warehouse_avatar(text) from public, anon;
grant execute on function public.update_my_warehouse_avatar(text) to authenticated;
