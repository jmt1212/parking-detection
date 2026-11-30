# PetraPark — Deteksi Lot Parkir

Pengunjung langsung memilih gedung untuk melihat jumlah lot yang tersedia, peta parkir,
serta status setiap lot berdasarkan deteksi terakhir pengelola. Admin memilih **Masuk sebagai admin**, lalu membuka **Kelola** dari tampilan pengunjung untuk mengatur gedung, foto, lot, dan model deteksi.

Proyek ini terdiri dari dua bagian yang dijalankan bersamaan:

| Folder | Isi | Alamat saat berjalan |
|---|---|---|
| `backend/` | API Python (FastAPI + YOLO) yang menyimpan gedung, foto, dan lot, lalu menjalankan deteksi | http://127.0.0.1:8001 |
| `parking_ui/` | Tampilan aplikasi (Flutter) | http://localhost:5600 (atau jendela Edge/Chrome) |
| `trial1/` | Model YOLO (`best*.pt`), foto contoh, dan prototipe awal | — |

---

## 1. Yang perlu dipasang (sekali saja)

| Perangkat | Versi | Keterangan |
|---|---|---|
| **Python** | 3.10 atau lebih baru (disarankan 3.12) | https://www.python.org/downloads/. Saat memasang di Windows, centang **"Add python.exe to PATH"**. |
| **Flutter SDK** | 3.x stable | https://docs.flutter.dev/get-started/install. Hanya perlu untuk menjalankan atau membangun tampilan. |
| **Git** | versi apa saja | https://git-scm.com/downloads |
| **Browser** | Microsoft Edge atau Google Chrome | Untuk membuka aplikasi |

Cek pemasangan di terminal (PowerShell):

```powershell
python --version
flutter --version
git --version
```

---

## 2. Ambil kode proyek

```powershell
git clone git@github.com:jmt1212/parking-detection.git
cd parking-detection
```

> Jika belum punya SSH key di GitHub, pakai alamat HTTPS:
> `git clone https://github.com/jmt1212/parking-detection.git`

---

## 3. Siapkan backend (sekali saja)

Buat *virtual environment* Python di folder proyek, lalu pasang paket yang dibutuhkan:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt
```

Pemasangan ini mengunduh PyTorch dan Ultralytics (sekitar 1 GB), jadi bisa memakan waktu beberapa menit.

> **macOS / Linux:** ganti `.\.venv\Scripts\python.exe` dengan `.venv/bin/python`.

---

## 4. Jalankan aplikasi

### Cara cepat: satu perintah (Windows)

Dari folder proyek, jalankan:

```powershell
powershell -ExecutionPolicy Bypass -File .\start.ps1
```

Skrip ini menjalankan backend dan aplikasi web di satu jendela, menunggu sampai backend siap, lalu
membuka http://localhost:5600 di browser. Tekan **Ctrl + C** untuk menghentikan keduanya.

Pilihan tambahan:

- `-Build`: bangun ulang aplikasi web dulu (butuh Flutter). Pakai ini setelah mengubah kode di `parking_ui\lib`.
- `-NoBrowser`: jangan buka browser secara otomatis.

Saat pertama kali dijalankan, skrip juga membangun aplikasi web jika belum ada.

### Cara cepat: satu perintah (Linux / macOS)

Dari folder proyek, jalankan:

```bash
./start.sh
```

Skrip ini menjalankan backend di port **8001** dan aplikasi web di port kosong pertama mulai **5600**
(otomatis pindah ke 5601, 5602, ... jika 5600 sedang dipakai), menunggu backend siap, lalu membuka
browser. Tekan **Ctrl + C** untuk menghentikan keduanya.

Pilihan tambahan:

- `--build`: bangun ulang aplikasi web dulu (butuh Flutter).
- `--no-browser`: jangan buka browser secara otomatis.
- `--setup`: buat `.venv` dan pasang `backend/requirements.txt` jika belum (sekali saja).

### Akun dan penggunaan pertama

1. Pengunjung dapat langsung memilih gedung tanpa akun.
2. Untuk membuat admin, jalankan salah satu perintah berikut di terminal lokal setelah menyiapkan backend.
   Masukkan nama pengguna dan kata sandi saat diminta. Setelah akun dibuat, jalankan launcher seperti biasa.

   **Linux / macOS**

   ```bash
   ./start.sh --create-admin
   ```

   **Windows PowerShell**

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\start.ps1 -CreateAdmin
   ```

3. Pilih **Masuk sebagai admin**, masuk dengan akun admin, lalu buka **Kelola**. Pilih gedung dan foto, atur lot, lalu pilih **Jalankan deteksi**. Gunakan tombol kembali untuk melihat hasil di tampilan pengunjung dengan sesi admin yang sama.
   Gedung Q memiliki contoh foto dan konfigurasi lot yang bisa langsung dianalisis.
4. Pengunjung dapat memilih gedung dan menekan **Perbarui ketersediaan** untuk memuat hasil terbaru.
   Gedung yang belum memiliki hasil ditampilkan dengan status **Belum ada hasil deteksi**.

Akun dan sesi tersimpan di SQLite (`backend/data/accounts.sqlite3`), yang dibuat otomatis.
Data parkir tetap tersimpan di `backend/data/db.json` dan `backend/data/photos/`.

### Menghentikan aplikasi

Tekan **Ctrl + C** di terminal launcher.

---

## Struktur folder

```
yolo-project/
├── backend/            API FastAPI (main2.py) dan requirements.txt
│   └── data/           Data gedung, foto, dan lot (dibuat otomatis, tidak masuk git)
├── parking_ui/         Aplikasi Flutter (lihat parking_ui/README.md untuk detail kode)
├── trial1/             Model YOLO .pt, foto contoh, dan prototipe awal (app.py + index.html)
├── start.ps1           Menjalankan backend dan aplikasi web sekaligus (Windows)
├── start.sh            Sama, untuk Linux/macOS
└── README.md           Dokumen ini
```

Untuk mengulang dari data awal, hentikan backend lalu hapus folder `backend/data/`.
Semua akun dan sesi juga akan terhapus. Data gedung awal dibuat lagi saat gedung pertama kali diakses.
