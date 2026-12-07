-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- Secure self-service profile editing.
-- Run this once in Supabase SQL Editor after operator_registration.sql.

create or replace function public.update_my_warehouse_profile(
  p_full_name text,
  p_npk text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  current_user_id uuid := (select auth.uid());
  updated_profile record;
begin
  if current_user_id is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if not public.warehouse_is_approved() then
    raise exception 'ACCOUNT_NOT_APPROVED';
  end if;

  if p_full_name is null or length(trim(p_full_name)) < 2 or length(trim(p_full_name)) > 120 then
    raise exception 'INVALID_FULL_NAME';
  end if;

  if p_npk is null or length(trim(p_npk)) < 2 or length(trim(p_npk)) > 40 then
    raise exception 'INVALID_NPK';
  end if;

  update public.warehouse_operator_profiles as p
     set full_name = trim(p_full_name),
         npk = upper(trim(p_npk)),
         updated_at = now()
   where p.id = current_user_id
   returning p.full_name, p.npk into updated_profile;

  if not found then
    raise exception 'PROFILE_NOT_FOUND';
  end if;

  return jsonb_build_object(
    'full_name', updated_profile.full_name,
    'npk', updated_profile.npk
  );
exception
  when unique_violation then
    raise exception 'NPK_ALREADY_USED';
end;
$function$;

revoke all on function public.update_my_warehouse_profile(text, text) from public, anon;
grant execute on function public.update_my_warehouse_profile(text, text) to authenticated;
