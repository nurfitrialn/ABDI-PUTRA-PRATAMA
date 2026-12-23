-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- Stock Opname relational workflow: sessions, counted items, approvals, adjustment ledger placeholder.
-- Safe additive migration. Do NOT run in production before review and staging verification.
-- Requires supabase/warehouse_sync.sql and supabase/operator_registration.sql.

begin;

create table if not exists public.warehouse_stock_opname_sessions (
  id uuid primary key default gen_random_uuid(),
  document_no text not null unique,
  plant text not null check (plant in ('Plant 1', 'Plant 2')),
  scope text not null check (scope in ('FULL', 'PARTIAL')),
  category_filter text,
  status text not null default 'DRAFT'
    check (status in ('DRAFT','IN_PROGRESS','PENDING_APPROVAL','APPROVED','REJECTED','CANCELLED')),
  notes text,
  created_by uuid not null references auth.users(id) on delete restrict,
  assigned_to uuid references auth.users(id) on delete restrict,
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  approved_by uuid references auth.users(id) on delete restrict,
  approved_at timestamptz,
  approval_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  row_version bigint not null default 1 check (row_version > 0),
  constraint warehouse_stock_opname_document_no_nonempty check (length(trim(document_no)) > 0)
);

create table if not exists public.warehouse_stock_opname_items (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.warehouse_stock_opname_sessions(id) on delete restrict,
  item_ref text not null,
  item_code text,
  item_name text not null,
  specification text not null default '',
  category text not null,
  unit text not null,
  plant text not null check (plant in ('Plant 1', 'Plant 2')),
  system_qty_at_snapshot numeric(20,6) not null check (system_qty_at_snapshot >= 0),
  snapshot_at timestamptz not null,
  physical_qty numeric(20,6) check (physical_qty is null or physical_qty >= 0),
  counted_at timestamptz,
  variance_qty numeric(20,6) generated always as
    (case when physical_qty is null then null else physical_qty - system_qty_at_snapshot end) stored,
  notes text,
  counted_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint warehouse_stock_opname_item_ref_nonempty check (length(trim(item_ref)) > 0),
  constraint warehouse_stock_opname_item_name_nonempty check (length(trim(item_name)) > 0),
  constraint warehouse_stock_opname_item_unit_nonempty check (length(trim(unit)) > 0),
  constraint warehouse_stock_opname_item_unique unique (session_id, item_ref, plant)
);

create table if not exists public.warehouse_stock_opname_approvals (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.warehouse_stock_opname_sessions(id) on delete restrict,
  decision text not null check (decision in ('APPROVED','REJECTED')),
  actor_id uuid not null references auth.users(id) on delete restrict,
  actor_role text not null default 'admin',
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.warehouse_stock_opname_adjustments (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.warehouse_stock_opname_sessions(id) on delete restrict,
  opname_item_id uuid not null references public.warehouse_stock_opname_items(id) on delete restrict,
  item_ref text not null,
  plant text not null check (plant in ('Plant 1', 'Plant 2')),
  adjustment_qty numeric(20,6) not null check (adjustment_qty <> 0),
  unit text not null,
  posting_key text not null unique,
  status text not null default 'PREPARED' check (status in ('PREPARED','APPLIED','VOID')),
  posted_by uuid references auth.users(id) on delete restrict,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint warehouse_stock_opname_adjustment_item_unique unique (session_id, opname_item_id)
);

create index if not exists warehouse_stock_opname_sessions_plant_status_idx
  on public.warehouse_stock_opname_sessions (plant, status, created_at desc);
create index if not exists warehouse_stock_opname_sessions_created_by_idx
  on public.warehouse_stock_opname_sessions (created_by, created_at desc);
create index if not exists warehouse_stock_opname_items_session_idx
  on public.warehouse_stock_opname_items (session_id);
create index if not exists warehouse_stock_opname_approvals_session_idx
  on public.warehouse_stock_opname_approvals (session_id, created_at desc);
create index if not exists warehouse_stock_opname_adjustments_session_idx
  on public.warehouse_stock_opname_adjustments (session_id);

alter table public.warehouse_stock_opname_sessions enable row level security;
alter table public.warehouse_stock_opname_items enable row level security;
alter table public.warehouse_stock_opname_approvals enable row level security;
alter table public.warehouse_stock_opname_adjustments enable row level security;

revoke all on public.warehouse_stock_opname_sessions from public, anon, authenticated;
revoke all on public.warehouse_stock_opname_items from public, anon, authenticated;
revoke all on public.warehouse_stock_opname_approvals from public, anon, authenticated;
revoke all on public.warehouse_stock_opname_adjustments from public, anon, authenticated;

grant select on public.warehouse_stock_opname_sessions to authenticated;
grant select on public.warehouse_stock_opname_items to authenticated;
grant select on public.warehouse_stock_opname_approvals to authenticated;
grant select on public.warehouse_stock_opname_adjustments to authenticated;

-- SECURITY DEFINER helper avoids RLS recursion in child-table policies.
create or replace function public.warehouse_stock_opname_can_access(p_session_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $function$
  select exists (
    select 1
      from public.warehouse_stock_opname_sessions s
      join public.warehouse_operator_profiles p on p.id = (select auth.uid())
     where s.id = p_session_id
       and p.approval_status = 'approved'
       and (
         (p.role = 'admin')
         or (p.role = 'operator' and (s.plant = p.plant)
             and (s.created_by = p.id or s.assigned_to = p.id))
       )
  );
$function$;

revoke all on function public.warehouse_stock_opname_can_access(uuid) from public, anon;
grant execute on function public.warehouse_stock_opname_can_access(uuid) to authenticated;

drop policy if exists warehouse_stock_opname_sessions_read on public.warehouse_stock_opname_sessions;
create policy warehouse_stock_opname_sessions_read
  on public.warehouse_stock_opname_sessions for select to authenticated
  using (
    public.warehouse_is_approved()
    and (
      public.warehouse_is_admin()
      or (
        plant = (select p.plant from public.warehouse_operator_profiles p where p.id = (select auth.uid()))
        and (created_by = (select auth.uid()) or assigned_to = (select auth.uid()))
      )
    )
  );

drop policy if exists warehouse_stock_opname_items_read on public.warehouse_stock_opname_items;
create policy warehouse_stock_opname_items_read
  on public.warehouse_stock_opname_items for select to authenticated
  using (public.warehouse_stock_opname_can_access(session_id));

drop policy if exists warehouse_stock_opname_approvals_read on public.warehouse_stock_opname_approvals;
create policy warehouse_stock_opname_approvals_read
  on public.warehouse_stock_opname_approvals for select to authenticated
  using (public.warehouse_stock_opname_can_access(session_id));

drop policy if exists warehouse_stock_opname_adjustments_read on public.warehouse_stock_opname_adjustments;
create policy warehouse_stock_opname_adjustments_read
  on public.warehouse_stock_opname_adjustments for select to authenticated
  using (public.warehouse_stock_opname_can_access(session_id));

-- Create a session. Operators may only create sessions for their assigned Plant.
create or replace function public.warehouse_stock_opname_create_session(
  p_document_no text,
  p_plant text,
  p_scope text,
  p_category_filter text default null,
  p_assigned_to uuid default null,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_profile public.warehouse_operator_profiles%rowtype;
  v_assigned public.warehouse_operator_profiles%rowtype;
  v_id uuid;
begin
  if v_uid is null or not public.warehouse_is_approved() then
    raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED';
  end if;
  select * into v_profile from public.warehouse_operator_profiles where id = v_uid;
  if p_plant not in ('Plant 1','Plant 2') or p_scope not in ('FULL','PARTIAL') then
    raise exception 'INVALID_STOCK_OPNAME_SCOPE';
  end if;
  if v_profile.role <> 'admin' and p_plant <> v_profile.plant then
    raise exception 'PLANT_ACCESS_DENIED';
  end if;
  if nullif(trim(p_document_no),'') is null then
    raise exception 'DOCUMENT_NO_REQUIRED';
  end if;
  if p_assigned_to is not null then
    select * into v_assigned from public.warehouse_operator_profiles where id = p_assigned_to;
    if not found or v_assigned.approval_status <> 'approved' or v_assigned.plant <> p_plant then
      raise exception 'INVALID_ASSIGNED_OPERATOR';
    end if;
  end if;
  insert into public.warehouse_stock_opname_sessions
    (document_no, plant, scope, category_filter, notes, created_by, assigned_to)
  values
    (trim(p_document_no), p_plant, p_scope, nullif(trim(p_category_filter),''), nullif(trim(p_notes),''), v_uid, coalesce(p_assigned_to,v_uid))
  returning id into v_id;
  return v_id;
end;
$function$;

-- Add a row to the frozen system-balance snapshot.
create or replace function public.warehouse_stock_opname_add_item(
  p_session_id uuid,
  p_item_ref text,
  p_item_code text,
  p_item_name text,
  p_specification text,
  p_category text,
  p_unit text,
  p_system_qty numeric,
  p_snapshot_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_session public.warehouse_stock_opname_sessions%rowtype;
  v_id uuid;
begin
  if v_uid is null or not public.warehouse_is_approved() then raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED'; end if;
  select * into v_session from public.warehouse_stock_opname_sessions where id=p_session_id for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if not (public.warehouse_is_admin() or v_session.created_by=v_uid or v_session.assigned_to=v_uid) then raise exception 'STOCK_OPNAME_ACCESS_DENIED'; end if;
  if v_session.status not in ('DRAFT','IN_PROGRESS','REJECTED') then raise exception 'STOCK_OPNAME_SESSION_LOCKED'; end if;
  if nullif(trim(p_item_ref),'') is null or nullif(trim(p_item_name),'') is null or nullif(trim(p_unit),'') is null then raise exception 'INVALID_STOCK_OPNAME_ITEM'; end if;
  if p_system_qty is null or p_system_qty < 0 or p_snapshot_at is null then raise exception 'INVALID_STOCK_SNAPSHOT'; end if;
  insert into public.warehouse_stock_opname_items
    (session_id,item_ref,item_code,item_name,specification,category,unit,plant,system_qty_at_snapshot,snapshot_at)
  values
    (p_session_id,trim(p_item_ref),nullif(trim(p_item_code),''),trim(p_item_name),coalesce(p_specification,''),coalesce(p_category,'Uncategorized'),trim(p_unit),v_session.plant,p_system_qty,p_snapshot_at)
  returning id into v_id;
  update public.warehouse_stock_opname_sessions
     set status='IN_PROGRESS', updated_at=now(), row_version=row_version+1
   where id=p_session_id;
  return v_id;
end;
$function$;

create or replace function public.warehouse_stock_opname_record_count(
  p_item_id uuid,
  p_physical_qty numeric,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_item public.warehouse_stock_opname_items%rowtype;
  v_session public.warehouse_stock_opname_sessions%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not public.warehouse_is_approved() then raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED'; end if;
  if p_physical_qty is null or p_physical_qty < 0 then raise exception 'INVALID_PHYSICAL_QTY'; end if;
  select * into v_item from public.warehouse_stock_opname_items where id=p_item_id for update;
  if not found then raise exception 'STOCK_OPNAME_ITEM_NOT_FOUND'; end if;
  select * into v_session from public.warehouse_stock_opname_sessions where id=v_item.session_id for update;
  if v_session.status not in ('DRAFT','IN_PROGRESS','REJECTED') then raise exception 'STOCK_OPNAME_SESSION_LOCKED'; end if;
  if not (public.warehouse_is_admin() or v_session.created_by=v_uid or v_session.assigned_to=v_uid) then raise exception 'STOCK_OPNAME_ACCESS_DENIED'; end if;
  update public.warehouse_stock_opname_items
     set physical_qty=p_physical_qty, counted_at=now(), counted_by=v_uid,
         notes=nullif(trim(p_notes),''), updated_at=now()
   where id=p_item_id;
  update public.warehouse_stock_opname_sessions
     set status='IN_PROGRESS', updated_at=now(), row_version=row_version+1
   where id=v_session.id;
end;
$function$;

create or replace function public.warehouse_stock_opname_submit(p_session_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_session public.warehouse_stock_opname_sessions%rowtype;
  v_uid uuid := auth.uid();
  v_total integer;
  v_uncounted integer;
begin
  if v_uid is null or not public.warehouse_is_approved() then raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED'; end if;
  select * into v_session from public.warehouse_stock_opname_sessions where id=p_session_id for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if not (v_session.created_by=v_uid or v_session.assigned_to=v_uid or public.warehouse_is_admin()) then raise exception 'STOCK_OPNAME_ACCESS_DENIED'; end if;
  if v_session.status not in ('IN_PROGRESS','REJECTED') then raise exception 'INVALID_STOCK_OPNAME_TRANSITION'; end if;
  select count(*), count(*) filter (where physical_qty is null)
    into v_total,v_uncounted
    from public.warehouse_stock_opname_items where session_id=p_session_id;
  if v_total=0 or v_uncounted>0 then raise exception 'STOCK_OPNAME_ITEMS_INCOMPLETE'; end if;
  update public.warehouse_stock_opname_sessions
     set status='PENDING_APPROVAL', submitted_at=now(), updated_at=now(), row_version=row_version+1
   where id=p_session_id;
end;
$function$;

create or replace function public.warehouse_stock_opname_decide(
  p_session_id uuid,
  p_decision text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_session public.warehouse_stock_opname_sessions%rowtype;
begin
  if v_uid is null or not public.warehouse_is_admin() then raise exception 'ADMIN_APPROVAL_REQUIRED'; end if;
  if p_decision not in ('APPROVED','REJECTED') then raise exception 'INVALID_APPROVAL_DECISION'; end if;
  select * into v_session from public.warehouse_stock_opname_sessions where id=p_session_id for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if v_session.status <> 'PENDING_APPROVAL' then raise exception 'INVALID_STOCK_OPNAME_TRANSITION'; end if;
  insert into public.warehouse_stock_opname_approvals(session_id,decision,actor_id,actor_role,note)
  values(p_session_id,p_decision,v_uid,'admin',nullif(trim(p_note),''));
  update public.warehouse_stock_opname_sessions
     set status=p_decision,
         approved_by=case when p_decision='APPROVED' then v_uid else null end,
         approved_at=case when p_decision='APPROVED' then now() else null end,
         approval_note=nullif(trim(p_note),''),
         updated_at=now(), row_version=row_version+1
   where id=p_session_id;
end;
$function$;

-- No function in this migration posts adjustments to the live inventory.
-- The live application calculates stock from records in warehouse_app_state.
-- Posting is deliberately deferred until the transaction-ledger bridge is implemented and tested.

revoke all on function public.warehouse_stock_opname_create_session(text,text,text,text,uuid,text) from public, anon;
revoke all on function public.warehouse_stock_opname_add_item(uuid,text,text,text,text,text,text,numeric,timestamptz) from public, anon;
revoke all on function public.warehouse_stock_opname_record_count(uuid,numeric,text) from public, anon;
revoke all on function public.warehouse_stock_opname_submit(uuid) from public, anon;
revoke all on function public.warehouse_stock_opname_decide(uuid,text,text) from public, anon;

grant execute on function public.warehouse_stock_opname_create_session(text,text,text,text,uuid,text) to authenticated;
grant execute on function public.warehouse_stock_opname_add_item(uuid,text,text,text,text,text,text,numeric,timestamptz) to authenticated;
grant execute on function public.warehouse_stock_opname_record_count(uuid,numeric,text) to authenticated;
grant execute on function public.warehouse_stock_opname_submit(uuid) to authenticated;
grant execute on function public.warehouse_stock_opname_decide(uuid,text,text) to authenticated;

commit;
