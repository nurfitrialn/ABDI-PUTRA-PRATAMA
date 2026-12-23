# Stock Opname — Three-Tab Workflow QA

## Automated/static checks completed
- [x] The full inline application JavaScript parses successfully.
- [x] Required tab, panel, input, preview, summary, and action element IDs exist.
- [x] No duplicate static element IDs were found in the Stock Opname section.
- [x] Existing Stock Opname RPC names remain in use; no schema or migration change was introduced.
- [x] Existing login, inventory, recycle bin, transfer, and cloud-sync code was not intentionally modified.

## Browser/UAT checklist — required before merge
### Tab 1 — Sesi Stock Opname
- [ ] Page opens on the Sesi tab by default.
- [ ] Create a FULL session for Plant 1 and confirm a document/session is created.
- [ ] Create a PARTIAL session and confirm category validation remains active.
- [ ] Search by document number.
- [ ] Filter sessions by Plant and status.
- [ ] Click Buka and confirm the selected session loads in Tab 2.
- [ ] Admin can see Hapus only for eligible DRAFT/IN_PROGRESS sessions; RPC authorization remains enforced.

### Tab 2 — Input Stock Opname
- [ ] Active session document number, Plant, scope and status are visible.
- [ ] Search by item code/name/specification.
- [ ] Filter by category.
- [ ] Enter zero and a positive physical count; save each row.
- [ ] Saving displays a temporary "Menyimpan..." state and a success/error notice.
- [ ] Switch to Tab 1 and back; saved counts are still loaded from Supabase.
- [ ] PENDING_APPROVAL / APPROVED / POSTED sessions are read-only for operators.

### Tab 3 — Pratinjau Stock Opname
- [ ] Total, counted, match, more, less and uncounted counts match the detail rows.
- [ ] All status filters return the expected rows.
- [ ] Export workbook and blank template download successfully.
- [ ] Import preview validates rows; Apply Import saves counts to the same active session.
- [ ] Ajukan ke Admin changes the session through the existing submit RPC.
- [ ] Admin approve/reject and posting/recount actions remain available according to status and role.

### Responsive/regression checks
- [ ] Desktop layout is readable.
- [ ] Tablet and mobile tabs can be horizontally scrolled and activated.
- [ ] Tables scroll horizontally on narrow screens.
- [ ] Login/logout still work.
- [ ] Inventory, Recycle Bin, Transfers, History and Reports still open and work.
- [ ] Cloud synchronization status remains healthy.

## Database
No new SQL is required for this UI refactor. Existing tables and RPCs are retained.
