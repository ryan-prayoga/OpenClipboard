# Landing page OpenClipboard

Disetujui Ryan pada 30 Desember 2026.

**Tujuan.** Pengguna Mac yang belum kenal OpenClipboard paham kegunaannya dalam satu layar, mencobanya di halaman, lalu mengunduh DMG.

**Alamat.** Satu halaman yang sama untuk `openclipboard.ryanprayoga.dev` (canonical) dan `openclipboard.dibuatryan.com`. Tautan footer dan alamat email mengikuti domain yang dibuka. Deploy memakai `scripts/deploy-site.sh`, dengan konfigurasi Caddy di `deploy/openclipboard.caddy`.

**Pendekatan yang dipilih.** HTML, CSS, dan JavaScript statis di `site/` tanpa proses build.

- SvelteKit: menambah build dan dependensi untuk satu halaman.
- Halaman screenshot tanpa demo: lebih cepat, tetapi pengunjung tidak merasakan alur salin, cari, tempel.

**Isi.** Hero dengan demo popup, jenis klip yang bisa disalin, panel bawah, sematan dan koleksi, pintasan, privasi, cara pasang, tanya jawab, unduh.

**Demo.** ⌘⇧V atau tombol membuka popup di dekat kursor teks. Ketik untuk mencari, Enter menempel ke catatan. Teks yang disalin pengunjung di halaman ikut masuk ke riwayat demo. Data hanya ada di memori halaman.

**Batasan isi.**

- Rilis belum dinotarisasi, jadi langkah Open Anyway tampil di bagian pasang dan disebut di dekat tombol unduh.
- Repo belum punya LICENSE. Tulis "kode bisa dilihat di GitHub", jangan "open source".
- Semua klaim harus cocok dengan README atau kode aplikasi.

**Gaya.** Warna dari wallpaper screenshot dan video promo, font sistem Apple, copy Bahasa Indonesia. Tidak ada font, skrip, atau analitik pihak ketiga. Satu permintaan ke GitHub API dipakai untuk mengambil tautan DMG terbaru, dengan halaman rilis sebagai cadangan.

**Halaman tambahan.**

- `/rilis/` dibuat dari `docs/releases/` dan tanggal tag git lewat `scripts/build-changelog.py`. Jalankan lagi setelah ada tag baru.
- `/masukan/` menyusun pesan lalu membuka aplikasi email atau GitHub Issues. Halaman ini tidak menyimpan atau mengirim data sendiri.
