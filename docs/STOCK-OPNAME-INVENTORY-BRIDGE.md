# PR #4 — Integrasi Stock Opname dengan Saldo Inventory

## Ruang lingkup
PR ini menambahkan migrasi database untuk menghubungkan hasil Stock Opname yang disetujui Admin ke sumber saldo existing, yaitu `warehouse_app_state.payload.records`.

## Temuan dari frontend existing
- Saldo varian dihitung oleh `stockAt(name, unit, plant, source, size)` dengan menjumlahkan `qty` berdasarkan nama, ukuran, satuan, dan Plant.
- Ringkasan dashboard menggunakan `grouped()` dari array `records`.
- Barang masuk/keluar disimpan sebagai record dengan `qty` bertanda positif/negatif.
- Perpindahan barang disimpan sebagai dua record: `TRANSFER_OUT` pada Plant asal dan `TRANSFER_IN` pada Plant tujuan.
- Snapshot cloud disimpan di `warehouse_app_state` dengan revision dan RPC optimistic concurrency `save_warehouse_app_state`.

## Implementasi migrasi
File: `supabase/stock_opname_inventory_bridge.sql`

- Menambahkan waktu posting pada sesi dan status `POSTED`.
- Menyimpan saldo sistem saat hitung fisik dan revision cloud pada item.
- Mengganti perhitungan selisih agar menggunakan saldo sistem pada waktu pencatatan hitung fisik.
- Mengubah RPC tambah item agar mengambil saldo langsung dari payload cloud; nilai stok yang dikirim browser tidak dipercaya.
- Mengubah RPC catat hitung agar menyimpan saldo dan revision cloud saat hitung.
- Menambahkan RPC Admin untuk membuka ulang sesi approved ketika perlu hitung ulang.
- Menambahkan RPC posting atomik yang menulis record penyesuaian ke array `records` dan tabel audit adjustment dalam satu transaksi database.
- Record penyesuaian menggunakan `movementType='STOCK_OPNAME_ADJUSTMENT'`, nilai `qty` bertanda, Plant, dan referensi dokumen opname.

## Strategi konflik yang konservatif
Aplikasi existing tidak memiliki ledger event terpisah untuk setiap mutasi, dan beberapa transaksi dapat diedit/dipindah melalui snapshot. Karena itu, posting memakai revision cloud saat setiap item dihitung sebagai watermark.

Jika revision inventory berubah setelah item dihitung, posting ditolak dengan error `INVENTORY_CHANGED_AFTER_COUNT_RECOUNT_REQUIRED`. Admin dapat membuka ulang sesi, lalu petugas menghitung ulang. Strategi ini lebih konservatif daripada mencoba menebak transaksi mana yang terjadi sesudah hitung.

Revision adalah revision global snapshot; perubahan transaksi pada barang lain juga dapat memicu hitung ulang. Ini disengaja sebagai pengaman tahap awal.

## Dampak terhadap saldo
Record penyesuaian ditulis ke array `records` yang sama sehingga fungsi existing `stockAt()`, `grouped()`, dashboard, laporan stok, dan chart menghitung penyesuaian satu kali. Tabel adjustment berfungsi sebagai audit/idempotency record, bukan sumber saldo kedua.

## Deployment
Urutan migrasi:
1. `warehouse_sync.sql`
2. `operator_registration.sql`
3. `stock_opname.sql`
4. `stock_opname_inventory_bridge.sql`

Uji di Supabase staging terlebih dahulu. Jangan jalankan di production sebelum review SQL, backup, dan verifikasi RLS.

## Batasan
PR ini hanya menambahkan database bridge. UI belum memanggil RPC baru. Frontend akan dikerjakan pada PR #5. Migrasi SQL belum dijalankan pada project Supabase mana pun oleh PR ini.
