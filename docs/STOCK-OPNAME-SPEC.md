# Spesifikasi Implementasi Modul Stock Opname
## Warehouse Management System PT Abdi Putra Pratama

- Repository: `nurfitrialn/ABDI-PUTRA-PRATAMA`
- Branch pengembangan: `feat/stock-opname-admin-approval`
- Branch utama: `main`
- Keputusan persetujuan: **Admin**
- Cakupan: **Plant 1 dan Plant 2**, full maupun partial opname.

## Tujuan
Bangun modul Stock Opname yang melakukan snapshot saldo, pencatatan hasil fisik, perhitungan selisih, pengajuan, persetujuan Admin, serta posting penyesuaian secara aman dan dapat diaudit.

## Ketentuan penting
- Jangan mengubah `main` secara langsung.
- Jangan menghapus/reset data existing atau mengubah transaksi lama.
- Pertahankan UI dan fitur existing.
- Audit seluruh alur saldo, Barang Masuk/Keluar, transfer, recycle bin, riwayat, laporan, autentikasi, serta sinkronisasi sebelum implementasi.
- Gunakan perhitungan saldo existing sebagai satu-satunya sumber kebenaran.

## Menu
Tambahkan menu **Stock Opname** setelah Dashboard dan sebelum Persediaan, menggunakan ikon clipboard-check serta navigasi responsif yang konsisten.

## Fitur
1. Dashboard: total sesi, status, jumlah item sesuai/selisih, filter periode/Plant/kategori/status.
2. Buat sesi: nomor unik otomatis, tanggal, Plant 1/Plant 2, full/partial, kategori/pilihan barang, petugas, keterangan.
3. Detail item: kode, nama, ukuran, kategori, satuan, saldo sistem snapshot, stok fisik, selisih, catatan, status.
4. Input manual dan import/export Excel dengan preview serta validasi duplikasi, identitas, dan satuan. Nilai stok sistem selalu dari aplikasi/database, bukan dari Excel.
5. Status: DRAFT, IN_PROGRESS, PENDING_APPROVAL, APPROVED, REJECTED, POSTED, CANCELLED.
6. Petugas dapat membuat, mengisi, mengedit sebelum diajukan, dan mengajukan.
7. Hanya Admin aktif dan approved yang dapat menyetujui/menolak. Validasi wajib di server/database, bukan hanya menyembunyikan tombol.
8. Catat approver user ID/nama, waktu, keputusan, dan catatan.
9. Setelah persetujuan, posting penyesuaian melalui jenis transaksi `STOCK_OPNAME_ADJUSTMENT`; selisih positif menambah, negatif mengurangi, nol tidak membuat transaksi. Posting harus idempotent dan tidak boleh ganda.
10. Penyesuaian terkait ke nomor sesi, tampil di Persediaan, Riwayat, dan Laporan. Jangan hapus histori opname yang sudah diposting melalui Recycle Bin.

## Integritas saldo dan transaksi bersamaan
- Simpan snapshot per item dengan identitas stabil, Plant, satuan, saldo sistem, dan timestamp.
- Barang Masuk/Keluar/transfer tetap berjalan selama opname.
- Rekonsiliasi perubahan transaksi sejak snapshot secara konsisten sebelum posting; jangan menganggap transaksi pasca-snapshot sebagai selisih fisik.
- Jika ada konflik atau saldo berubah dengan cara yang membuat hasil tidak valid, hentikan posting dan minta rekonsiliasi ulang.
- Approval dan posting harus aman dari request berulang dan konkurensi.

## Database dan sinkronisasi
Audit arsitektur saat ini: `warehouse_app_state`, fungsi `save_warehouse_app_state`, localStorage, dan payload `records`, `stockLimits`, `trashItems`, `deliveryNotes`.
Evaluasi tabel relasional khusus untuk sesi, item, approval, dan adjustment. Jika dipilih, buat migrasi SQL aman, RLS least-privilege, validasi role/status, dan operasi posting atomik di database. Jangan expose service_role/secret key di frontend.
Jika tetap memakai snapshot, lakukan perubahan payload secara backward-compatible; perangkat versi lama tidak boleh menghapus data Stock Opname.

## Laporan
Sediakan hasil opname, selisih, kurang, lebih, sesuai, per Plant/kategori, approval, dan penyesuaian. Filter tanggal, Plant, kategori, barang, status, nomor sesi; export Excel dan print.

## Pengujian wajib
Uji Plant 1/2, full/partial, sesuai/kurang/lebih, stok nol, Excel valid/duplikat, pengajuan, approval Admin, penolakan, revisi, posting, idempotensi, transaksi masuk/keluar/transfer saat opname, konflik saldo, dua perangkat, refresh/pemulihan, Riwayat, Laporan, serta regresi semua modul existing.

## Strategi pengerjaan
Kerjakan bertahap:
- Tahap 1: audit arsitektur dan desain skema/migrasi.
- Tahap 2: UI, sesi, item, input fisik, dan import/export.
- Tahap 3: approval Admin, posting atomik, rekonsiliasi, audit trail.
- Tahap 4: integrasi Riwayat/Laporan, regression testing, dokumentasi deployment.

Buat Pull Request ke `main`, jangan merge sebelum review dan seluruh pengujian kritis lulus. Dokumentasikan perubahan, migrasi, risiko, hasil testing, dan langkah deployment.
