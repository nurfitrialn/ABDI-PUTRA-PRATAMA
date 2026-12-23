# PR #10 — Inventory Category Filter

## Changes
- Add a category dropdown beside existing name search and Plant filter.
- Options: All Categories, CS/Consumable, BB/Bahan Baku, MTC/Maintenance, WIP/Work In Progress, BJ/Barang Jadi, AST/Asset.
- Combine name/size search, Plant and canonical category filters in the existing inventory row filter.
- Re-render the inventory table immediately when category changes.
- Preserve existing selection, bulk edit, recycle bin, transaction, stock and Supabase sync behavior.

## Technical notes
- Category matching uses the existing `canonicalCategory()` function so supported legacy aliases map to the canonical six categories.
- No schema, stock movement, item code or Stock Opname logic is changed.
- The category filter is client-side over existing `records`; no reload or additional Supabase request is made.

## Manual test checklist
- [ ] All Categories shows all existing inventory rows.
- [ ] Each of the six categories shows only matching canonical category rows.
- [ ] Category combines correctly with Plant 1 and Plant 2.
- [ ] Category combines correctly with name/size search.
- [ ] Changing a filter updates visible rows without reloading.
- [ ] Select-all and bulk selection act only on currently visible filtered rows.
- [ ] Clearing category and Plant returns all rows matching search.
- [ ] Dashboard, reports, Stock Opname, transfers and cloud sync remain unchanged.
