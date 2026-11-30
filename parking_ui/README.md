# PetraPark — UI Flutter deteksi lot parkir

Tampilan mengikuti wireframe Figma "Wireframe Deteksi Lot Parkiran". Deteksi dijalankan oleh
backend YOLO di `../backend`.

## Alur pengunjung

Pengunjung langsung memilih gedung tanpa akun, lalu melihat jumlah lot tersedia, peta foto,
dan status tiap lot. Waktu deteksi ditampilkan pada halaman gedung. Tombol **Perbarui ketersediaan**
memuat hasil terbaru dari pengelola.

## Kelola (admin)

Pilih **Masuk sebagai admin**. Setelah masuk, tombol **Kelola** muncul di halaman pilihan gedung. Pilih gedung dan foto, atur poligon lot, lalu jalankan
deteksi untuk memperbarui data pengunjung. Pengaturan model tersedia dari bilah atas halaman kelola.

## Menjalankan

Gunakan `start.ps1` di Windows atau `./start.sh` di Linux/macOS dari folder proyek.
Untuk pemasangan backend dan pembuatan akun admin, lihat [petunjuk proyek](../README.md).

## Struktur kode

| File | Isi |
|---|---|
| `lib/api.dart` | Klien HTTP ke backend dan model data (Gedung, Foto, Slot, hasil deteksi) |
| `lib/common.dart` | Warna status, dialog, dan widget kecil yang dipakai bersama |
| `lib/theme.dart`, `lib/widgets/petra.dart` | Tema monokrom PetraPark, header/footer, stepper, panel |
| `lib/pages/home_page.dart` | Langkah 1: pilih gedung |
| `lib/pages/auth_page.dart` | Formulir masuk admin |
| `lib/pages/occupancy_page.dart` | Ketersediaan dan status lot per gedung |
| `lib/pages/building_list_page.dart` | Kelola: daftar gedung |
| `lib/pages/building_page.dart` | Kelola: foto dalam satu gedung dan foto acuan |
| `lib/pages/photo_page.dart` | Editor slot dan panel deteksi |
| `lib/pages/model_page.dart` | Pilih folder model, model aktif, ambang deteksi, alamat server |
| `lib/widgets/slot_canvas.dart` | Gambar foto dan slot, serta gestur gambar / pindah / ubah ukuran |

Koordinat slot selalu disimpan dalam piksel foto asli, sama seperti yang dipakai YOLO.
`SlotCanvas` yang mengubahnya ke ukuran layar.
