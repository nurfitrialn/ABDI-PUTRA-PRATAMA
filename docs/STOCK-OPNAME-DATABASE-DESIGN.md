# PR #2 — Audit Arsitektur dan Desain Database Stock Opname

Repository: `nurfitrialn/ABDI-PUTRA-PRATAMA`  
Target branch: `main`  
Feature branch: `feat/stock-opname-db-design`  
Status dokumen: rancangan untuk direview; **belum merupakan migrasi SQL**.

## 1. Tujuan PR

PR ini mendokumentasikan audit awal arsitektur data warehouse dan rancangan database Stock Opname. Ruang lingkupnya adalah audit, keputusan desain, relasi, keamanan, konsistensi saldo, rencana migrasi, dan test plan.

PR ini **tidak** mengubah frontend, tidak menambahkan tabel produksi, tidak menjalankan SQL pada Supabase, dan tidak mengubah data operasional.

## 2. Artefak existing yang diperiksa

### `supabase/warehouse_sync.sql`
- Tabel `public.warehouse_app_state` menyimpan satu baris state dengan `payload jsonb`, `revision`, `updated_at`, dan `updated_by`.
- Payload saat ini divalidasi memiliki `records` (array), `stockLimits` (object), `trashItems` (array), dan `deliveryNotes` (array).
- RPC `save_warehouse_app_state(p_expected_revision, p_payload)` menggunakan revision check dan row lock `FOR UPDATE` untuk mencegah overwrite snapshot dari perangkat yang memakai revision lama.
- RPC berjalan sebagai `SECURITY INVOKER`; bukan service-role API.

### `supabase/operator_registration.sql`
- Profil pengguna berada di `public.warehouse_operator_profiles`.
- Role yang ada: `operator` dan `admin`.
- Status persetujuan: `pending`, `approved`, dan `rejected`.
- Fungsi `warehouse_is_admin()` memeriksa role admin dan status approved.
- Fungsi `warehouse_is_approved()` memeriksa operator/admin yang sudah approved.
- Policy state existing memberi akses baca/tulis snapshot kepada pengguna approved. Ini **belum cukup** untuk otorisasi persetujuan Stock Opname per aksi; modul baru harus memiliki policy/RPC khusus admin.

### `warehouse/SYNC-SETUP.md` dan `warehouse/index.html`
- Browser menggunakan localStorage dengan key untuk records, stock limits, trash, dan delivery notes.
- Data cloud disinkronkan sebagai snapshot tunggal.
- Aplikasi memiliki mekanisme revision conflict dan realtime update untuk snapshot.
- Karena transaksi operasional berada di dalam JSONB snapshot, tabel relasional Stock Opname yang baru tidak otomatis menjadi bagian dari perhitungan saldo existing. Integrasi saldo harus dirancang eksplisit sebelum fitur posting diaktifkan.

## 3. Temuan dan risiko

1. Snapshot JSONB cocok untuk sinkronisasi state aplikasi yang ada, tetapi tidak ideal sebagai satu-satunya penyimpanan untuk workflow Stock Opname yang membutuhkan row-level audit, approval, constraint unik, dan posting atomik.
2. RLS snapshot mengizinkan seluruh akun approved mengubah state sesuai hak existing. Persetujuan Stock Opname tidak boleh mengandalkan pembatasan tombol frontend atau policy snapshot tersebut.
3. Stock Opname tidak boleh langsung mengedit saldo/master item atau mengubah transaksi lama. Penyesuaian harus berupa pergerakan stok baru yang memiliki referensi sesi dan item opname.
4. Transaksi Barang Masuk/Keluar/Transfer dapat terjadi ketika hitung fisik berlangsung. Selisih mentah antara snapshot sesi dan hitungan fisik tidak boleh langsung diposting jika ada transaksi setelah snapshot.
5. Sumber saldo saat ini berasal dari struktur transaksi di aplikasi. Sebelum implementasi, pemetaan semua jenis transaksi, pasangan transfer, identitas item, plant, satuan, tanggal efektif, dan aturan pembatalan/pemulihan harus divalidasi terhadap fungsi saldo existing.
6. Migrasi tidak boleh menghapus, mengubah, atau menimpa snapshot lokal/cloud yang sudah ada.

## 4. Keputusan desain yang direkomendasikan

Gunakan tabel relasional khusus untuk workflow Stock Opname. Pertahankan `warehouse_app_state` untuk sinkronisasi modul existing selama fase migrasi; jangan menyimpan salinan kedua dari data detail opname ke snapshot sebagai sumber kebenaran.

Tabel yang direncanakan:

### A. `warehouse_stock_opname_sessions`
Kolom minimum:
- `id uuid primary key`
- `document_no text unique not null`
- `plant text not null check (plant in ('Plant 1','Plant 2'))`
- `scope text not null check (scope in ('FULL','PARTIAL'))`
- `category_filter text null`
- `status text not null` dengan state transition tervalidasi
- `created_by uuid references auth.users(id)`
- `assigned_to uuid references auth.users(id)`
- `started_at timestamptz`
- `submitted_at timestamptz`
- `approved_by uuid references auth.users(id)`
- `approved_at timestamptz`
- `approval_note text`
- `posted_at timestamptz`
- `created_at/updated_at timestamptz`
- `row_version bigint` untuk optimistic concurrency jika diperlukan

### B. `warehouse_stock_opname_items`
Kolom minimum:
- `id uuid primary key`
- `session_id uuid references ... on delete restrict`
- `item_ref text not null` — identitas stabil dari master/record barang existing, ditentukan setelah audit mapping
- `item_code`, `item_name`, `specification`, `category`, `unit` sebagai snapshot label untuk audit
- `plant text not null`
- `system_qty_at_snapshot numeric not null`
- `snapshot_at timestamptz not null`
- `physical_qty numeric null`
- `counted_at timestamptz null`
- `variance_qty numeric` (hasil hitung; bukan input manual)
- `notes text`
- `counted_by uuid references auth.users(id)`
- constraint unique `(session_id, item_ref, plant)`

Item yang tidak ditemukan fisiknya tetap harus dapat dicatat dengan hitungan nol. Nilai stok fisik yang belum dihitung harus dibedakan dari nol.

### C. `warehouse_stock_opname_approvals`
Kolom minimum:
- `id uuid primary key`
- `session_id uuid references ... on delete restrict`
- `decision text check (decision in ('APPROVED','REJECTED'))`
- `actor_id uuid references auth.users(id)`
- `actor_role text` (audit snapshot)
- `note text`
- `created_at timestamptz`
- Riwayat keputusan bersifat append-only; jangan menimpa keputusan sebelumnya.

### D. `warehouse_stock_opname_adjustments`
Kolom minimum:
- `id uuid primary key`
- `session_id uuid references ... on delete restrict`
- `opname_item_id uuid references ... on delete restrict`
- `item_ref text not null`
- `plant text not null`
- `adjustment_qty numeric not null check (adjustment_qty <> 0)`
- `unit text not null`
- `posting_key text unique not null`
- `posted_by uuid references auth.users(id)`
- `posted_at timestamptz not null`
- constraint unique `(session_id, opname_item_id)`

Tabel adjustment menyimpan jejak posting, tetapi **belum boleh dianggap otomatis mengubah saldo aplikasi** sampai jalur integrasi ledger/saldo diputuskan dan diuji.

## 5. Model saldo dan rekonsiliasi transaksi berjalan

Definisi:
- (Q_s): saldo sistem pada waktu snapshot sesi.
- (M_{s,c}): net pergerakan stok dari snapshot sampai waktu item dihitung.
- (Q_c): saldo fisik yang dicatat pada waktu hitung.
- (M_{c,p}): net pergerakan setelah item dihitung sampai waktu posting.

Saldo sistem yang diharapkan saat hitung adalah (Q_s + M_{s,c}). Penyesuaian yang diperlukan pada saat hitung adalah:

`adjustment = Q_c - (Q_s + M_{s,c})`

Jika pergerakan setelah hitung dapat direkonsiliasi dengan andal, saldo akhir setelah posting menjadi:

`current_system_balance + adjustment`

dengan `current_system_balance = Q_s + M_{s,c} + M_{c,p}`.

Dengan demikian, transaksi setelah hitung tidak dihapus atau salah dianggap sebagai selisih. Jika sumber transaksi, timestamp efektif, atau identitas item tidak dapat direkonsiliasi secara deterministik, posting harus ditolak dan item dihitung ulang. Jangan memakai waktu update snapshot global sebagai pengganti waktu efektif setiap transaksi.

## 6. Otorisasi dan RLS

- Pengguna harus authenticated dan profilnya `approval_status='approved'` untuk membuat/mengisi sesi sesuai hak operasional.
- Hanya `warehouse_is_admin()` yang boleh menjalankan approval.
- Hanya RPC database yang tervalidasi yang boleh melakukan transisi status dan posting.
- Jangan memberi operator akses langsung untuk INSERT/UPDATE keputusan approval atau adjustment.
- Gunakan `SECURITY INVOKER` bila memungkinkan. Jika `SECURITY DEFINER` memang diperlukan untuk operasi atomik, tetapkan `search_path` tetap, validasi `auth.uid()` di dalam fungsi, revoke execute dari `public/anon`, grant hanya ke `authenticated`, dan lakukan pemeriksaan role eksplisit.
- RLS harus membatasi sesi/item sesuai aturan akses aplikasi; admin dapat meninjau semua Plant.
- Jangan pernah menaruh service_role/secret key di frontend.

## 7. Posting atomik dan idempotensi

RPC posting yang akan dibuat pada tahap implementasi harus, dalam satu transaksi database:
1. Mengunci sesi dan item yang akan diposting.
2. Memastikan sesi berstatus `APPROVED` dan belum `POSTED`.
3. Memastikan approval berasal dari Admin approved.
4. Memvalidasi seluruh item sudah dihitung dan tidak ada konflik.
5. Menghitung adjustment dari pergerakan yang tervalidasi.
6. Menulis adjustment dan entri ledger/pergerakan stok yang disepakati.
7. Mengubah status sesi menjadi `POSTED` dan mencatat aktor/waktu.
8. Menolak retry yang menghasilkan posting ganda melalui unique key/constraint.

Jangan memecah approval dan posting menjadi beberapa write browser yang dapat berhenti di tengah.

## 8. Rencana migrasi

- Buat migrasi baru yang hanya menambah objek; jangan mengubah atau drop tabel existing.
- Tambahkan constraint, index, RLS, policy, dan RPC dengan nama eksplisit.
- Migrasi harus aman dijalankan ulang bila memungkinkan.
- Jangan otomatis backfill transaksi lama ke ledger sebelum mapping dan rekonsiliasi diverifikasi.
- Siapkan rollback plan yang tidak menghapus data sesi/approval/adjustment yang sudah dibuat.
- Uji di Supabase staging/non-production terlebih dahulu.
- Produksi hanya setelah review SQL, backup, dan persetujuan eksplisit.

## 9. Hal yang harus dipastikan sebelum PR implementasi

1. Struktur lengkap objek `records` dan identitas item yang stabil.
2. Formula saldo existing untuk setiap tipe transaksi.
3. Bagaimana transfer direpresentasikan (asal dan tujuan) dan bagaimana recycle/restore memengaruhi saldo.
4. Apakah timestamp transaksi mencerminkan waktu efektif atau hanya waktu input.
5. Apakah master item mempunyai ID permanen atau masih memakai kombinasi nama/ukuran/satuan.
6. Jalur tunggal yang akan dipakai agar adjustment opname ikut masuk ke saldo, dashboard, laporan, dan transfer tanpa double count.
7. Hak akses operator per Plant dan cakupan akses Admin.

## 10. Test plan database

- RLS: anon ditolak; user pending/rejected ditolak; operator approved tidak dapat approve/post; Admin approved dapat approve.
- Plant: item Plant 1 tidak tercampur dengan Plant 2.
- Scope: full dan partial; item stok nol; item belum dihitung.
- Konsistensi: transaksi masuk/keluar/transfer antara snapshot, waktu hitung, dan posting.
- Konflik: transaksi berubah setelah hitung menyebabkan rekonsiliasi atau penolakan, bukan adjustment salah.
- Idempotensi: request posting berulang hanya membuat satu adjustment per item.
- Atomicity: kegagalan di tengah tidak meninggalkan status POSTED tanpa adjustment atau sebaliknya.
- Audit: actor, timestamp, keputusan, catatan, dan sumber dokumen tersimpan.
- Regresi: snapshot existing, localStorage, sinkronisasi multi-device, dan saldo modul existing tetap utuh.

## 11. Batas PR ini

PR #2 hanya berisi hasil audit dan desain database. Implementasi migration SQL, RPC, UI, dan integrasi saldo menjadi PR terpisah setelah desain disetujui. Jangan merge atau deploy migrasi produksi berdasarkan dokumen ini saja.
