# PR #5 — Frontend Stock Opname

## Implementasi
File aplikasi: `warehouse/index.html`.

- Menambahkan menu Stock Opname pada sidebar dan halaman responsif.
- Menambahkan ringkasan jumlah sesi, sesi berjalan, menunggu Admin, dan selesai diposting.
- Menambahkan pembuatan sesi Full dan Partial berdasarkan kategori.
- Master item diambil dari varian barang yang sudah dikenal aplikasi; snapshot kuantitas dihitung server-side melalui RPC.
- Menampilkan daftar sesi dengan filter Plant dan status.
- Menampilkan detail item, saldo saat hitung, input fisik, dan selisih.
- Menghubungkan tindakan Ajukan, Setujui, Tolak, Posting Penyesuaian, dan Hitung Ulang ke RPC Supabase.
- UI membatasi tombol sesuai role, tetapi otorisasi final tetap dilakukan database.
- Fitur memerlukan cloud aktif dan tidak berjalan pada mode lokal/offline.

## Dependency
Frontend ini membutuhkan kedua migrasi berikut telah dijalankan di Supabase staging:
1. `supabase/stock_opname.sql`
2. `supabase/stock_opname_inventory_bridge.sql`

Urutan migrasi lengkap tetap mengikuti dokumentasi deployment.

## Batasan MVP
- Partial Stock Opname saat ini memilih berdasarkan kategori, bukan pilihan multi-item individual.
- Input hitung fisik dilakukan per item; import/export Excel dan laporan khusus Stock Opname akan diselesaikan pada tahap berikutnya.
- Master item bersumber dari varian yang sudah tercatat pada transaksi existing.
- Jika cloud revision berubah setelah hitung, posting ditolak dan Admin perlu membuka ulang sesi untuk hitung ulang.
- Jangan deploy ke GitHub Pages sebelum migrasi staging dan smoke test selesai.

## Pengujian manual
1. Login sebagai operator approved Plant 1 dan Plant 2.
2. Pastikan operator hanya dapat membuat sesi untuk Plant profilnya.
3. Login sebagai Admin approved; buat sesi untuk kedua Plant.
4. Uji Full dan Partial berdasarkan kategori.
5. Simpan hitungan fisik nol, positif, dan pecahan.
6. Ajukan sesi; pastikan operator tidak memiliki tombol approval.
7. Setujui/tolak sebagai Admin.
8. Posting sesi approved; verifikasi dashboard dan saldo berubah satu kali.
9. Ubah inventory setelah hitung; pastikan posting ditolak dan hitung ulang tersedia.
10. Refresh dan login di perangkat kedua; pastikan sesi dan status tetap sama.
