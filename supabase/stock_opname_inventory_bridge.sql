-- Compatibility: new sessions identify items by preserved item_code; legacy item_ref values remain untouched.
-- Existing historical item rows are intentionally not backfilled or rewritten by this migration.
-- Review duplicate item_code values in legacy sessions before any separately approved backfill.

-- WAREHOUSE PT ABDI PUTRA PRATAMA
-- PR #4: connect Stock Opname adjustments to the existing records-based inventory.
-- Additive migration. Test in Supabase staging before production.
-- Requires warehouse_sync.sql, operator_registration.sql and stock_opname.sql.

begin;

-- The PR #3 status check did not include POSTED. Extend it additively.
alter table public.warehouse_stock_opname_sessions
  add column if not exists posted_at timestamptz;

alter table public.warehouse_stock_opname_sessions
  drop constraint if exists warehouse_stock_opname_sessions_status_check;
alter table public.warehouse_stock_opname_sessions
  add constraint warehouse_stock_opname_sessions_status_check
  check (status in ('DRAFT','IN_PROGRESS','PENDING_APPROVAL','APPROVED','REJECTED','POSTED','CANCELLED'));

-- Store the inventory balance and cloud revision at the time the physical count is entered.
alter table public.warehouse_stock_opname_items
  add column if not exists system_qty_at_count numeric(20,6),
  add column if not exists inventory_revision_at_count bigint;

alter table public.warehouse_stock_opname_items
  drop column if exists variance_qty;
alter table public.warehouse_stock_opname_items
  add column variance_qty numeric(20,6)
  generated always as (
    case
      when physical_qty is null then null
      else physical_qty - coalesce(system_qty_at_count, system_qty_at_snapshot)
    end
  ) stored;

-- Use the exact item dimensions used by the current frontend stockAt() function.
create or replace function public.warehouse_stock_opname_qty_from_payload(
  p_payload jsonb,
  p_item_name text,
  p_specification text,
  p_unit text,
  p_plant text,
  p_item_code text
)
returns numeric
language sql
immutable
set search_path = public
as $function$
  select coalesce(sum(
    case
      when coalesce(r->>'qty','') ~ '^-?[0-9]+([.][0-9]+)?$'
        then (r->>'qty')::numeric
      else 0
    end
  ),0)
  from jsonb_array_elements(
    case when jsonb_typeof(p_payload->'records')='array' then p_payload->'records' else '[]'::jsonb end
  ) as r
  where (
      (
        nullif(trim(coalesce(p_item_code,'')),'') is not null
        and upper(trim(coalesce(r->>'code',''))) = upper(trim(p_item_code))
      )
      or
      (
        nullif(trim(coalesce(p_item_code,'')),'') is null
        and lower(regexp_replace(trim(coalesce(r->>'name','')), '\\s+', ' ', 'g'))
          = lower(regexp_replace(trim(coalesce(p_item_name,'')), '\\s+', ' ', 'g'))
        and lower(regexp_replace(trim(coalesce(r->>'size','')), '\\s+', ' ', 'g'))
          = lower(regexp_replace(trim(coalesce(p_specification,'')), '\\s+', ' ', 'g'))
      )
    )
    and lower(regexp_replace(trim(coalesce(r->>'unit','')), '\\s+', ' ', 'g'))
        = lower(regexp_replace(trim(coalesce(p_unit,'')), '\\s+', ' ', 'g'))
    and coalesce(r->>'plant','') = p_plant;
$function$;

revoke all on function public.warehouse_stock_opname_qty_from_payload(jsonb,text,text,text,text,text) from public, anon;

-- Keep the original five-argument helper available for historical rows and callers.
-- The six-argument overload is called only by new code-based Stock Opname sessions.
create or replace function public.warehouse_stock_opname_qty_from_payload(
  p_payload jsonb,
  p_item_name text,
  p_specification text,
  p_unit text,
  p_plant text
)
returns numeric
language sql
immutable
set search_path = public
as $function$
  select public.warehouse_stock_opname_qty_from_payload(
    p_payload,p_item_name,p_specification,p_unit,p_plant,null::text
  );
$function$;

revoke all on function public.warehouse_stock_opname_qty_from_payload(jsonb,text,text,text,text) from public, anon;

-- Replace PR #3 item creation so the system quantity is calculated from the authoritative cloud snapshot.
-- p_system_qty and p_snapshot_at are retained for API compatibility but deliberately ignored.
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
  v_payload jsonb;
  v_revision bigint;
  v_qty numeric;
  v_id uuid;
begin
  if v_uid is null or not public.warehouse_is_approved() then
    raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED';
  end if;

  select * into v_session
    from public.warehouse_stock_opname_sessions
   where id=p_session_id
   for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if not (public.warehouse_is_admin() or v_session.created_by=v_uid or v_session.assigned_to=v_uid) then
    raise exception 'STOCK_OPNAME_ACCESS_DENIED';
  end if;
  if v_session.status not in ('DRAFT','IN_PROGRESS','REJECTED') then
    raise exception 'STOCK_OPNAME_SESSION_LOCKED';
  end if;
  if nullif(trim(p_item_ref),'') is null
     or nullif(trim(p_item_name),'') is null
     or nullif(trim(p_unit),'') is null then
    raise exception 'INVALID_STOCK_OPNAME_ITEM';
  end if;

  if exists (
    select 1
      from public.warehouse_stock_opname_items existing
     where existing.session_id=p_session_id
       and (
         existing.item_ref=trim(p_item_ref)
         or (
           nullif(trim(coalesce(p_item_code,'')),'') is not null
           and upper(trim(coalesce(existing.item_code,'')))=upper(trim(p_item_code))
         )
       )
  ) then
    raise exception 'DUPLICATE_STOCK_OPNAME_ITEM_IDENTITY';
  end if;

  select payload,revision into v_payload,v_revision
    from public.warehouse_app_state
   where id='pt-abdi-putra-pratama'
   for update;
  if not found then raise exception 'WAREHOUSE_CLOUD_STATE_NOT_INITIALIZED'; end if;

  v_qty := public.warehouse_stock_opname_qty_from_payload(
    v_payload,p_item_name,coalesce(p_specification,''),p_unit,v_session.plant,case when upper(trim(coalesce(p_item_ref,'')))=upper(trim(coalesce(p_item_code,''))) then p_item_code else null end
  );

  insert into public.warehouse_stock_opname_items
    (session_id,item_ref,item_code,item_name,specification,category,unit,plant,
     system_qty_at_snapshot,snapshot_at)
  values
    (p_session_id,trim(p_item_ref),nullif(trim(p_item_code),''),trim(p_item_name),
     coalesce(p_specification,''),coalesce(p_category,'Uncategorized'),trim(p_unit),
     v_session.plant,v_qty,now())
  returning id into v_id;

  update public.warehouse_stock_opname_sessions
     set status='IN_PROGRESS',updated_at=now(),row_version=row_version+1
   where id=p_session_id;
  return v_id;
end;
$function$;

-- Count against the live balance at the moment the physical count is recorded.
-- Save the global snapshot revision. Any subsequent warehouse transaction causes a safe posting conflict.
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
  v_payload jsonb;
  v_revision bigint;
  v_uid uuid := auth.uid();
  v_qty numeric;
begin
  if v_uid is null or not public.warehouse_is_approved() then
    raise exception 'WAREHOUSE_ACCOUNT_NOT_APPROVED';
  end if;
  if p_physical_qty is null or p_physical_qty < 0 then
    raise exception 'INVALID_PHYSICAL_QTY';
  end if;

  select * into v_item
    from public.warehouse_stock_opname_items
   where id=p_item_id
   for update;
  if not found then raise exception 'STOCK_OPNAME_ITEM_NOT_FOUND'; end if;

  select * into v_session
    from public.warehouse_stock_opname_sessions
   where id=v_item.session_id
   for update;
  if v_session.status not in ('DRAFT','IN_PROGRESS','REJECTED') then
    raise exception 'STOCK_OPNAME_SESSION_LOCKED';
  end if;
  if not (public.warehouse_is_admin() or v_session.created_by=v_uid or v_session.assigned_to=v_uid) then
    raise exception 'STOCK_OPNAME_ACCESS_DENIED';
  end if;

  select payload,revision into v_payload,v_revision
    from public.warehouse_app_state
   where id='pt-abdi-putra-pratama'
   for update;
  if not found then raise exception 'WAREHOUSE_CLOUD_STATE_NOT_INITIALIZED'; end if;

  v_qty := public.warehouse_stock_opname_qty_from_payload(
    v_payload,v_item.item_name,v_item.specification,v_item.unit,v_item.plant,case when upper(trim(coalesce(v_item.item_ref,'')))=upper(trim(coalesce(v_item.item_code,''))) then v_item.item_code else null end
  );

  update public.warehouse_stock_opname_items
     set system_qty_at_count=v_qty,
         inventory_revision_at_count=v_revision,
         physical_qty=p_physical_qty,
         counted_at=now(),
         counted_by=v_uid,
         notes=nullif(trim(p_notes),''),
         updated_at=now()
   where id=p_item_id;

  update public.warehouse_stock_opname_sessions
     set status='IN_PROGRESS',updated_at=now(),row_version=row_version+1
   where id=v_session.id;
end;
$function$;

-- Admin can reopen an approved session when inventory changed after the count.
-- Previous approval remains in the append-only approval history.
create or replace function public.warehouse_stock_opname_reopen_for_recount(
  p_session_id uuid,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_session public.warehouse_stock_opname_sessions%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not public.warehouse_is_admin() then
    raise exception 'ADMIN_APPROVAL_REQUIRED';
  end if;
  select * into v_session
    from public.warehouse_stock_opname_sessions
   where id=p_session_id
   for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if v_session.status <> 'APPROVED' then
    raise exception 'ONLY_APPROVED_SESSION_CAN_BE_REOPENED';
  end if;
  update public.warehouse_stock_opname_sessions
     set status='IN_PROGRESS',
         submitted_at=null,
         approved_by=null,
         approved_at=null,
         approval_note=concat_ws(' | ',nullif(approval_note,''),'Dibuka ulang untuk hitung ulang: '||coalesce(nullif(trim(p_note),''),'Revisi stok')),
         updated_at=now(),
         row_version=row_version+1
   where id=p_session_id;
end;
$function$;

-- Atomically append approved adjustments to the same JSON records array used by stockAt()/grouped().
-- Global revision check is deliberately conservative: ANY inventory snapshot change after a count
-- forces recount, preventing stale adjustments and double counting.
create or replace function public.warehouse_stock_opname_post(p_session_id uuid)
returns table (posted_items integer, new_revision bigint)
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_session public.warehouse_stock_opname_sessions%rowtype;
  v_state public.warehouse_app_state%rowtype;
  v_item public.warehouse_stock_opname_items%rowtype;
  v_current_qty numeric;
  v_variance numeric;
  v_records jsonb;
  v_record jsonb;
  v_next_id numeric;
  v_count integer := 0;
  v_date text := (now() at time zone 'Asia/Jakarta')::date::text;
  v_operator text;
begin
  if v_uid is null or not public.warehouse_is_admin() then
    raise exception 'ADMIN_POSTING_REQUIRED';
  end if;

  select * into v_session
    from public.warehouse_stock_opname_sessions
   where id=p_session_id
   for update;
  if not found then raise exception 'STOCK_OPNAME_SESSION_NOT_FOUND'; end if;
  if v_session.status <> 'APPROVED' then
    raise exception 'STOCK_OPNAME_MUST_BE_APPROVED';
  end if;

  select * into v_state
    from public.warehouse_app_state
   where id='pt-abdi-putra-pratama'
   for update;
  if not found then raise exception 'WAREHOUSE_CLOUD_STATE_NOT_INITIALIZED'; end if;

  if jsonb_typeof(v_state.payload->'records') is distinct from 'array' then
    raise exception 'INVALID_WAREHOUSE_RECORDS_PAYLOAD';
  end if;
  v_records := v_state.payload->'records';

  if exists (
    select 1 from public.warehouse_stock_opname_items i
     where i.session_id=p_session_id
       and (i.physical_qty is null or i.inventory_revision_at_count is null or i.system_qty_at_count is null)
  ) then
    raise exception 'STOCK_OPNAME_ITEMS_INCOMPLETE';
  end if;

  if exists (
    select 1 from public.warehouse_stock_opname_items i
     where i.session_id=p_session_id
       and i.inventory_revision_at_count <> v_state.revision
  ) then
    raise exception 'INVENTORY_CHANGED_AFTER_COUNT_RECOUNT_REQUIRED';
  end if;

  select coalesce(max((r->>'id')::numeric),0)+1
    into v_next_id
    from jsonb_array_elements(v_records) r
   where coalesce(r->>'id','') ~ '^[0-9]+$';

  select full_name into v_operator
    from public.warehouse_operator_profiles
   where id=v_uid;

  for v_item in
    select * from public.warehouse_stock_opname_items
     where session_id=p_session_id
     order by created_at,id
     for update
  loop
    v_current_qty := public.warehouse_stock_opname_qty_from_payload(
      v_state.payload,v_item.item_name,v_item.specification,v_item.unit,v_item.plant,case when upper(trim(coalesce(v_item.item_ref,'')))=upper(trim(coalesce(v_item.item_code,''))) then v_item.item_code else null end
    );
    if v_current_qty <> v_item.system_qty_at_count then
      raise exception 'INVENTORY_BALANCE_CHANGED_RECOUNT_REQUIRED';
    end if;

    v_variance := v_item.physical_qty - v_item.system_qty_at_count;
    if v_variance <> 0 then
      v_record := jsonb_build_object(
        'id',v_next_id,
        'code',coalesce(v_item.item_code,''),
        'name',v_item.item_name,
        'size',coalesce(v_item.specification,''),
        'category',v_item.category,
        'unit',v_item.unit,
        'qty',v_variance,
        'plant',v_item.plant,
        'date',v_date,
        'operator',coalesce(v_operator,'Admin'),
        'notes','Penyesuaian Stock Opname '||v_session.document_no,
        'movementType','STOCK_OPNAME_ADJUSTMENT',
        'stockOpnameSessionId',v_session.id,
        'stockOpnameDocumentNo',v_session.document_no
      );
      v_records := v_records || jsonb_build_array(v_record);
      insert into public.warehouse_stock_opname_adjustments
        (session_id,opname_item_id,item_ref,plant,adjustment_qty,unit,posting_key,status,posted_by,posted_at)
      values
        (p_session_id,v_item.id,v_item.item_ref,v_item.plant,v_variance,v_item.unit,
         'SO:'||v_session.id::text||':'||v_item.id::text,'APPLIED',v_uid,now());
      v_next_id := v_next_id+1;
      v_count := v_count+1;
    end if;
  end loop;

  update public.warehouse_app_state
     set payload=jsonb_set(v_state.payload,'{records}',v_records,true),
         revision=v_state.revision+1,
         updated_at=now(),
         updated_by=v_uid
   where id='pt-abdi-putra-pratama'
   returning revision into new_revision;

  update public.warehouse_stock_opname_sessions
     set status='POSTED',posted_at=now(),updated_at=now(),row_version=row_version+1
   where id=p_session_id;

  posted_items := v_count;
  return next;
end;
$function$;

revoke all on function public.warehouse_stock_opname_reopen_for_recount(uuid,text) from public, anon;
revoke all on function public.warehouse_stock_opname_post(uuid) from public, anon;
grant execute on function public.warehouse_stock_opname_reopen_for_recount(uuid,text) to authenticated;
grant execute on function public.warehouse_stock_opname_post(uuid) to authenticated;

commit;
