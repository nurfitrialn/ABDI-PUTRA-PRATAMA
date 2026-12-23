-- Safe Stock Opname session deletion.
-- Only admins may delete sessions that have not entered approval/posting workflow.
-- Existing approval and adjustment history is never deleted.

begin;

create or replace function public.warehouse_stock_opname_delete_session(p_session_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_session public.warehouse_stock_opname_sessions%rowtype;
begin
  if auth.uid() is null or not public.warehouse_is_approved() or not public.warehouse_is_admin() then
    raise exception 'ADMIN_APPROVAL_REQUIRED';
  end if;

  select * into v_session
    from public.warehouse_stock_opname_sessions
   where id = p_session_id
   for update;

  if not found then
    raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND';
  end if;

  if v_session.status not in ('DRAFT', 'IN_PROGRESS') then
    raise exception 'STOCK_OPNAME_DELETE_NOT_ALLOWED_FOR_STATUS';
  end if;

  if exists (
    select 1 from public.warehouse_stock_opname_approvals
     where session_id = p_session_id
  ) or exists (
    select 1 from public.warehouse_stock_opname_adjustments
     where session_id = p_session_id
  ) then
    raise exception 'STOCK_OPNAME_HAS_AUDIT_OR_ADJUSTMENT_HISTORY';
  end if;

  delete from public.warehouse_stock_opname_items
   where session_id = p_session_id;

  delete from public.warehouse_stock_opname_sessions
   where id = p_session_id;
end;
$function$;

revoke all on function public.warehouse_stock_opname_delete_session(uuid) from public, anon;
grant execute on function public.warehouse_stock_opname_delete_session(uuid) to authenticated;

commit;
