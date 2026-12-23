# Stock Opname Database — Deployment and Verification

## Status
Migration file: `supabase/stock_opname.sql`  
Branch: `feat/stock-opname-database-rpc`  
This migration has **not** been run against Supabase. Review and staging verification are required.

## Prerequisites
Run these existing migrations first in a non-production Supabase project:
1. `supabase/warehouse_sync.sql`
2. `supabase/operator_registration.sql`
3. `supabase/stock_opname.sql`

Do not rerun or modify the existing production schema without a current backup and an approved change window.

## Objects added
- `warehouse_stock_opname_sessions`
- `warehouse_stock_opname_items`
- `warehouse_stock_opname_approvals`
- `warehouse_stock_opname_adjustments` (reserved for the later, separately reviewed inventory-ledger bridge)
- RPCs for session creation, adding snapshot items, recording physical counts, submission, and Admin decision.
- RLS read policies and Admin/approved-user checks.

## RPC workflow
1. `warehouse_stock_opname_create_session`: approved operator creates a session only for their assigned Plant; Admin can create for either Plant.
2. `warehouse_stock_opname_add_item`: stores a snapshot row; the application must supply the system quantity and snapshot timestamp from the existing inventory calculation.
3. `warehouse_stock_opname_record_count`: stores physical count, including zero; null means not yet counted.
4. `warehouse_stock_opname_submit`: rejects empty sessions or sessions with uncounted items.
5. `warehouse_stock_opname_decide`: only an approved Admin may approve or reject a submitted session; every decision is appended to the approval history.

## Important boundary: live inventory posting is not implemented here
The existing website derives inventory from `warehouse_app_state.payload.records`. This migration does not add adjustment rows to that JSON snapshot and does not mutate the live inventory balance. The adjustments table is reserved for the next integration stage.

Do not mark a session as posted and do not manually insert adjustment rows. A separate ledger bridge must first be implemented and tested so a Stock Opname adjustment affects the existing balance exactly once, while preserving movements that occurred after the physical count.

## Staging verification
Use test accounts only. Create one approved operator for Plant 1, one for Plant 2, and one approved Admin.

- [ ] Unauthenticated and anon cannot read/write any Stock Opname table.
- [ ] Pending/rejected account cannot create a session.
- [ ] Plant 1 operator cannot create Plant 2 session.
- [ ] Plant 2 operator cannot read Plant 1 session unless assigned/admin.
- [ ] Approved Admin can create sessions for both Plants.
- [ ] Duplicate document number is rejected by unique constraint.
- [ ] Full and Partial session scopes are accepted.
- [ ] Negative system/physical quantities are rejected.
- [ ] Zero physical count is accepted and is distinct from null/not counted.
- [ ] Duplicate item identity in one session is rejected.
- [ ] Submission with zero items or uncounted items is rejected.
- [ ] Operator cannot approve/reject.
- [ ] Approved Admin can approve/reject only PENDING_APPROVAL.
- [ ] Approval history is append-only through exposed permissions.
- [ ] A repeated or stale state transition is rejected.
- [ ] Existing warehouse snapshot revision, localStorage records, and live stock balances remain unchanged after migration.

## Frontend contract
Use Supabase RPC calls; do not directly insert/update protected tables from browser code. RPC names and parameter names must match the SQL exactly. The frontend must not trust browser-supplied role claims; database functions are authoritative.

## Production go-live gate
Do not run this migration in production until:
1. PR is reviewed and merged.
2. Staging migration succeeds.
3. RLS tests pass using actual test roles.
4. Existing warehouse data is backed up and verified.
5. The separate stock-ledger integration is implemented and tested before any adjustment posting is enabled.
