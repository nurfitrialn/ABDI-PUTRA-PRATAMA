# Sinkronisasi Cloud — WAREHOUSE PT ABDI PUTRA PRATAMA

## Tujuan
Menyediakan satu sumber data cloud untuk komputer dan smartphone. Aplikasi saat ini masih menggunakan localStorage dengan kunci:
- `warehouse_app_pt_abdi_putra_pratama_v1` — transaksi/persediaan
- `warehouse_stock_limits_pt_app_v1` — stok minimum/maksimum
- `warehouse_trash_pt_app_v1` — sampah/pemulihan
- `warehouse_delivery_notes_pt_app_v1` — Surat Jalan

Skema cloud menyimpan empat bagian tersebut sebagai satu snapshot agar master persediaan, batas stok, sampah, dan Surat Jalan ikut berpindah bersama.

## Setup Supabase

1. Buka https://supabase.com/dashboard dan buat satu project untuk PT Abdi Putra Pratama. Pilih region yang dekat dengan pengguna Indonesia jika tersedia.
2. Buka **SQL Editor → New query**.
3. Salin seluruh isi file `supabase/warehouse_sync.sql`, jalankan, dan pastikan tidak ada error.
4. Buka **Project Settings → API Keys** (atau bagian API/Connect pada dashboard). Salin:
   - **Project URL**
   - **Publishable key** (format baru `sb_publishable_...`) atau legacy `anon/public` key.
5. **Jangan pernah gunakan atau membagikan `service_role` / secret key di website.** Website publik harus memakai publishable/anon key dan kebijakan RLS.
6. Setelah SQL `supabase/warehouse_sync.sql` berhasil, jalankan SQL tambahan `supabase/operator_registration.sql` untuk membuat profil operator, status persetujuan Admin, dan aturan akses RLS.
7. Setelah migrasi registrasi selesai, aktifkan email sign-ups di Supabase Auth. Pendaftaran mandiri diperbolehkan, tetapi akun baru selalu berstatus `pending` dan tidak dapat membuka data warehouse sebelum disetujui Admin.
8. Pada **Authentication → URL Configuration**, set Site URL dan Redirect URL ke `https://nurfitrialn.github.io/ABDI-PUTRA-PRATAMA/`. Aktifkan konfirmasi email jika ingin operator memverifikasi email sebelum login.
9. Daftarkan akun pemilik/Admin pertama dari halaman website. Setelah email dikonfirmasi, ubah `role` menjadi `admin` dan `approval_status` menjadi `approved` pada tabel `public.warehouse_operator_profiles` lewat SQL Editor. Contoh query bootstrap tersedia di bagian akhir `operator_registration.sql`.
10. Admin menyetujui atau menolak pendaftaran operator melalui tombol **Persetujuan Akun** di aplikasi.
11. Untuk mengaktifkan fitur edit profil mandiri, jalankan `supabase/warehouse_profile_edit.sql` melalui **SQL Editor → New query**. Fungsi ini hanya mengizinkan pengguna yang sudah disetujui mengubah nama lengkap dan NPK miliknya sendiri; role dan status persetujuan tidak dapat diubah melalui fitur ini.
12. Untuk mengaktifkan foto profil, jalankan `supabase/warehouse_profile_photo.sql` melalui **SQL Editor → New query**. Migrasi ini menambahkan kolom avatar, bucket Storage privat (JPG/PNG/WebP, maksimal 3 MB), policy akses per pengguna, dan fungsi untuk menyimpan/menghapus path foto profil.
13. Setelah sinkronisasi website diaktifkan, login dengan akun warehouse yang sama pada komputer dan smartphone.

## Migrasi pertama dari komputer

- Jangan menghapus data browser komputer.
- Perangkat yang menyimpan data lokal paling lengkap (biasanya komputer utama) harus dipilih sebagai sumber awal cloud.
- Pada aktivasi pertama, aplikasi akan meminta konfirmasi untuk mengunggah snapshot lokal ke cloud.
- Setelah cloud terisi, smartphone dan perangkat lain harus mengunduh snapshot cloud, bukan mengunggah data lokal kosong.
- Jika cloud sudah berisi data, jangan memilih inisialisasi ulang dari perangkat lain.

## Aturan konflik dan keselamatan data

- Setiap snapshot memakai nomor revisi cloud.
- Jika dua perangkat menyimpan perubahan pada waktu bersamaan, database menolak revisi yang sudah usang agar perubahan terbaru tidak diam-diam menimpa data perangkat lain.
- Perangkat yang menerima konflik harus memuat ulang data cloud dan memeriksa perubahan lokal sebelum melanjutkan.
- Ekspor cadangan berkala tetap diperlukan. Pada Supabase Free, backup database otomatis harian tidak disediakan; lakukan backup manual/ekspor berkala.

## Informasi yang diperlukan untuk mengaktifkan website
Setelah project selesai dibuat, siapkan **Project URL** dan **Publishable key** saja. Jangan kirim password akun Supabase atau service_role key.
