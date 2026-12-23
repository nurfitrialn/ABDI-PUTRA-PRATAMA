# Stock Opname — Staging Runbook

## Preconditions
- Gunakan project Supabase staging yang terpisah dari production.
- Siapkan backup sebelum pengujian.
- Buat akun uji operator Plant 1, operator Plant 2, dan Admin.
- Pastikan GitHub Pages staging/test deployment tidak mengarah ke data produksi.

## Migration order
1. `supabase/warehouse_sync.sql`
2. `supabase/operator_registration.sql`
3. `supabase/stock_opname.sql`
4. `supabase/stock_opname_inventory_bridge.sql`

Jalankan satu per satu dan periksa error sebelum lanjut. Jangan menyalin service-role key ke file HTML atau repository.

## Smoke checks
Jalankan `supabase/stock_opname_smoke_test.sql`. Kemudian lakukan semua role tests pada dokumen `STOCK-OPNAME-TEST-PLAN.md`.

## First functional scenario
1. Catat beberapa barang uji masuk ke Plant 1.
2. Login operator Plant 1 dan buat Full Stock Opname.
3. Pastikan snapshot database sama dengan saldo yang tampil pada menu Persediaan.
4. Input hitungan fisik untuk semua item, termasuk satu item dengan nilai nol.
5. Ajukan sesi.
6. Login Admin, tinjau, lalu setujui.
7. Posting penyesuaian.
8. Pastikan record `STOCK_OPNAME_ADJUSTMENT` masuk ke `warehouse_app_state.payload.records`.
9. Pastikan saldo Persediaan berubah sesuai variance tepat satu kali.
10. Ulangi untuk Plant 2.

## Conflict scenario
1. Buat sesi dan catat item.
2. Setelah hitungan disimpan, lakukan transaksi barang masuk/keluar pada aplikasi.
3. Coba posting.
4. Posting harus ditolak karena revision berubah.
5. Admin membuka ulang sesi dan petugas menghitung ulang.
6. Ajukan, setujui, dan posting kembali.

## Import recovery
Jika import berhenti di tengah, jangan langsung mengulang file. Refresh sesi, periksa kolom Fisik pada setiap item, lalu import ulang hanya item yang belum tersimpan.

## Production restriction
Belum ada izin deployment produksi yang diberikan oleh dokumen ini. Migrasi produksi memerlukan backup terverifikasi, hasil staging lulus, dan persetujuan eksplisit pemilik sistem.
