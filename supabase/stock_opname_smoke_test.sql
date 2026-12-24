-- Stock Opname smoke checks for Supabase staging.
-- Run only after warehouse_sync.sql, operator_registration.sql,
-- stock_opname.sql, and stock_opname_inventory_bridge.sql.
-- This script performs read-only catalog checks and deterministic helper tests.

do $$
declare
  v_qty numeric;
  v_table_count integer;
begin
  select count(*) into v_table_count
    from information_schema.tables
   where table_schema='public'
     and table_name in (
       'warehouse_stock_opname_sessions',
       'warehouse_stock_opname_items',
       'warehouse_stock_opname_approvals',
       'warehouse_stock_opname_adjustments'
     );
  if v_table_count <> 4 then
    raise exception 'Expected 4 Stock Opname tables, found %',v_table_count;
  end if;

  if not exists (select 1 from pg_class where oid='public.warehouse_stock_opname_sessions'::regclass and relrowsecurity)
     or not exists (select 1 from pg_class where oid='public.warehouse_stock_opname_items'::regclass and relrowsecurity)
     or not exists (select 1 from pg_class where oid='public.warehouse_stock_opname_approvals'::regclass and relrowsecurity)
     or not exists (select 1 from pg_class where oid='public.warehouse_stock_opname_adjustments'::regclass and relrowsecurity) then
    raise exception 'RLS is not enabled on every Stock Opname table';
  end if;

  if to_regprocedure('public.warehouse_stock_opname_post(uuid)') is null then
    raise exception 'Posting RPC is missing';
  end if;
  if to_regprocedure('public.warehouse_stock_opname_reopen_for_recount(uuid,text)') is null then
    raise exception 'Recount RPC is missing';
  end if;

  v_qty := public.warehouse_stock_opname_qty_from_payload(
    '{
      "records":[
        {"name":"Baut M8","size":"","unit":"PCS","plant":"Plant 1","qty":100},
        {"name":"Baut M8","size":"","unit":"PCS","plant":"Plant 1","qty":-10},
        {"name":"Baut M8","size":"","unit":"PCS","plant":"Plant 2","qty":50},
        {"name":"Baut M8","size":"M10","unit":"PCS","plant":"Plant 1","qty":25},
        {"name":"Elektroda","size":"","unit":"KG","plant":"Plant 1","qty":7}
      ]
    }'::jsonb,
    'Baut M8','','PCS','Plant 1'
  );
  if v_qty <> 90 then
    raise exception 'Stock quantity helper mismatch: expected 90, got %',v_qty;
  end if;

  v_qty := public.warehouse_stock_opname_qty_from_payload(
    '{"records":[{"name":"Baut M8","size":"","unit":"PCS","plant":"Plant 2","qty":50}]}'::jsonb,
    'Baut M8','','PCS','Plant 1'
  );
  if v_qty <> 0 then
    raise exception 'Plant isolation mismatch: expected 0, got %',v_qty;
  end if;

  -- Code-based identity must follow the item code even when the current master specification differs from the transaction label.
  v_qty := public.warehouse_stock_opname_qty_from_payload(
    '{
      "records":[
        {"id":1,"code":"BB-179","name":"Plate Strip","size":"30x3","unit":"BTG","plant":"Plant 2","qty":60},
        {"id":2,"code":"BB-180","name":"Plate Strip","size":"30x5","unit":"BTG","plant":"Plant 2","qty":17}
      ]
    }'::jsonb,
    'Plate Strip','30x5','BTG','Plant 2','BB-179'
  );
  if v_qty <> 60 then
    raise exception 'Stable item-code lookup mismatch: expected 60, got %',v_qty;
  end if;

  -- Legacy five-argument lookup remains specification-sensitive for historical sessions.
  v_qty := public.warehouse_stock_opname_qty_from_payload(
    '{
      "records":[
        {"id":1,"code":"BB-179","name":"Plate Strip","size":"30x3","unit":"BTG","plant":"Plant 2","qty":60},
        {"id":2,"code":"BB-180","name":"Plate Strip","size":"30x5","unit":"BTG","plant":"Plant 2","qty":17}
      ]
    }'::jsonb,
    'Plate Strip','30x5','BTG','Plant 2'
  );
  if v_qty <> 17 then
    raise exception 'Legacy specification lookup mismatch: expected 17, got %',v_qty;
  end if;

  raise notice 'Stock Opname schema/RLS/RPC/helper smoke checks passed.';
end $$;

-- Manual role-based workflow tests must be completed with dedicated staging accounts.
