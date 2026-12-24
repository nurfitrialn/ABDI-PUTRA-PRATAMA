# PR #6 — Stock Opname End-to-End Testing and Finalization

## Included
- Excel export hasil pemeriksaan.
- Download template Excel.
- Import hasil hitung dengan preview, validasi identitas barang, Plant, satuan, nilai non-negatif, dan duplikasi.
- Penerapan hasil import hanya setelah preview valid.
- Smoke test SQL untuk keberadaan tabel, RLS, RPC, dan perhitungan saldo berdasarkan Plant/varian.
- Panduan pengujian manual dan kriteria go-live.

## Known MVP boundaries
1. Partial Stock Opname saat ini memilih berdasarkan kategori, bukan multi-select item individual.
2. Master barang diambil dari varian yang sudah ada pada transaksi existing. Item master yang belum pernah muncul di transaksi belum tersedia pada sumber master aplikasi.
3. Import Excel menerapkan hitungan per item secara berurutan. Jika terjadi error jaringan di tengah, sebagian item mungkin sudah tersimpan; refresh sesi dan periksa hasil sebelum mengulang import.
4. Posting menggunakan revision snapshot global yang konservatif. Perubahan inventory apa pun setelah hitung menyebabkan posting ditolak dan sesi perlu dibuka ulang untuk hitung ulang.
5. PR ini belum membuktikan migrasi sukses di Supabase project; smoke test dan role test harus dilakukan di staging.

## Urutan migrasi staging
1. `supabase/warehouse_sync.sql`
2. `supabase/operator_registration.sql`
3. `supabase/stock_opname.sql`
4. `supabase/stock_opname_inventory_bridge.sql`

Jangan menjalankan migrasi pada production sebelum backup, review, dan semua tes staging lulus.

## Role test accounts
Siapkan:
- Operator approved Plant 1.
- Operator approved Plant 2.
- Admin approved.

Gunakan akun dan data uji, bukan akun/stock operasional asli.

## Test matrix

### A. Access control
- [ ] Anonymous tidak dapat membaca atau menulis tabel Stock Opname.
- [ ] User pending/rejected tidak dapat membuat sesi.
- [ ] Operator Plant 1 tidak dapat membuat sesi Plant 2.
- [ ] Operator Plant 2 tidak dapat membuka sesi Plant 1 yang bukan miliknya/assignment-nya.
- [ ] Admin approved dapat melihat kedua Plant.
- [ ] Operator tidak dapat menjalankan approval, reopen, atau posting.
- [ ] Admin yang belum approved ditolak.

### B. Session and item workflow
- [ ] Full Stock Opname Plant 1.
- [ ] Full Stock Opname Plant 2.
- [ ] Partial berdasarkan setiap kategori.
- [ ] Duplicate document number ditolak.
- [ ] Barang stok nol tetap dapat dihitung.
- [ ] Physical quantity nol diterima.
- [ ] Nilai negatif dan kosong ditolak.
- [ ] Pengajuan ditolak bila sesi kosong atau masih ada item belum dihitung.
- [ ] Penolakan Admin wajib disertai alasan pada UI.
- [ ] Sesi approved dapat dibuka ulang oleh Admin untuk hitung ulang.

### C. Inventory integrity
- [ ] Snapshot saldo diambil server-side dari `warehouse_app_state.payload.records`.
- [ ] Perhitungan mengisolasi Plant, nama, spesifikasi, dan satuan.
- [ ] Adjustment positif menambah saldo satu kali.
- [ ] Adjustment negatif mengurangi saldo satu kali.
- [ ] Variance nol tidak membuat adjustment.
- [ ] Transfer menghasilkan saldo keluar dan masuk di Plant yang benar.
- [ ] Perubahan cloud revision setelah count membuat posting ditolak.
- [ ] Recount mencatat revision baru.
- [ ] Retry posting tidak membuat transaksi ganda.
- [ ] Dashboard, Persediaan, laporan stok, dan chart konsisten setelah posting.

### D. Excel
- [ ] Download template.
- [ ] Export hasil sesi.
- [ ] Import valid dengan preview.
- [ ] Header wajib hilang ditolak.
- [ ] Barang tidak dikenal ditolak.
- [ ] Plant atau unit tidak cocok ditolak.
- [ ] Duplicate item ditolak.
- [ ] Qty kosong, teks, atau negatif ditolak.
- [ ] File tidak valid ditolak.
- [ ] Gangguan jaringan saat import ditangani tanpa mengulang seluruh baris secara membabi buta.

### E. Regression and multi-device
- [ ] Barang Masuk tetap berjalan.
- [ ] Barang Keluar tetap berjalan.
- [ ] Perpindahan Barang tetap menghasilkan dua sisi transaksi.
- [ ] Recycle Bin dan restore tidak merusak saldo.
- [ ] Riwayat dan Laporan tetap terbuka.
- [ ] Sinkronisasi snapshot revision tidak tertimpa.
- [ ] Dua perangkat melihat status sesi yang sama setelah refresh.
- [ ] Refresh browser tidak menghilangkan sesi atau hitungan.
- [ ] Akun sign-out tidak dapat membuka halaman Stock Opname.


### F. Master item identity and specification synchronization
- [ ] Existing item codes are preserved when the app loads cloud data and runs `ensureCodes()`.
- [ ] Editing the name/specification of a master item preserves its existing code.
- [ ] A master edit is blocked when only a subset of transaction rows belonging to the same code is selected.
- [ ] One code cannot be assigned to two different name/specification/unit variants.
- [ ] Excel import rejects a supplied code that belongs to a different variant.
- [ ] A new Stock Opname session sends the permanent item code as `item_ref`.
- [ ] New-session balance lookup uses item code + unit + Plant and remains correct when the stored transaction label has an older specification.
- [ ] Legacy Stock Opname sessions whose `item_ref` is still name/specification/unit continue to use the old specification-sensitive lookup.
- [ ] Existing session snapshots and physical counts remain unchanged after master edits.
- [ ] BB-179 staging test: Inventory master Plate Strip 30x3, code BB-179, Plant 2; create a new Stock Opname session and verify item code BB-179, specification 30x3, and the corresponding Plant 2 balance.
- [ ] Verify that the above test does not rewrite any historic Stock Opname session.

## SQL smoke check
Run `supabase/stock_opname_smoke_test.sql` di Supabase staging setelah empat migrasi di atas. Script memeriksa tabel, RLS, RPC, dan helper saldo. Script ini bukan pengganti tes otorisasi menggunakan akun nyata.

## Go-live checklist
- [ ] PR #4, #5, #6 direview dan merge dengan urutan dependency.
- [ ] SQL staging berhasil.
- [ ] Role tests lulus.
- [ ] Inventory regression lulus.
- [ ] Excel tests lulus.
- [ ] Backup database dan export JSON warehouse dibuat.
- [ ] Tidak ada perubahan saldo yang tidak dapat dijelaskan.
- [ ] Admin menyetujui waktu deployment.
