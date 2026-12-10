# Migrasi pengolahan ke server pribadi (hybrid)

Keputusan pemilik, 2026-12-10:
- pengolahan data dipindah ke server pribadi (victus), app cukup **menampilkan** — seperti WHOOP;
- **hybrid**: bila server mati/tak terjangkau, HP tetap menghitung sendiri;
- server ditulis **Dart, di repositori ini** (`server/`), memakai ulang `packages/analytics`
  dan `packages/protocol` apa adanya, sehingga hasil server = hasil HP;
- aturan data CLAUDE.md diubah: input pengolahan boleh ke server milik pemilik (Funnel `/pfs`
  atau tailnet), TLS + token, opt-in lewat Personal Server Mode.

## Yang tetap di HP
BLE dan decode protokol (real-time), HR/strain live, alarm, notifikasi, Live Activity, dan
cadangan hitung lokal. Server tidak pernah bicara langsung dengan band.

## Fase

| Fase | Isi | Status |
|---|---|---|
| F1 | Deteksi workout + jenis olahraga di server (`/v1/compute/workouts`), app memakai hasil server, cadangan lokal | ✅ 2026-12-10 |
| F2 | Ekstrak mesin derivasi murni: `deriveDayBundle`, `_DayBlocksInput`, pipeline cross-day dari `app/lib/compute/` ke paket Dart murni (mis. `packages/derive`). Lepas ketergantungan ke `LocalDb`, notifikasi, telemetri dan `flutter/foundation` (log & isolate dijadikan parameter). Tanpa ini "semua" tidak bisa dihitung di server dengan kode yang sama | belum |
| F3 | Unggah substrate hari ini/kemarin setiap sinkron (bukan hanya arsip > 30 hari): bucket yang sama dengan Personal Server Mode, ditandai `live`, diunggah ulang bila berubah (`day_sig`) | belum |
| F4 | Server menjalankan derive penuh per hari → day bundle JSON (`/v1/compute/day/<device>/<day>`); app menyimpannya sebagai `day_result` dengan `source: server` bila `algo_version` server = app, selain itu hitung lokal | belum |
| F5 | Cross-day di server: recovery, baseline HRV/RHR, sleep need/debt, strain target, laporan bulanan; riwayat dibaca server dari arsipnya sendiri | belum |
| F6 | App tipis: derive lokal dilewati selama server sehat (hemat baterai); hanya jalan bila server tak terjangkau > N jam atau pengguna memaksa | belum |

## F1 — rincian
- Server: `server/lib/workout_compute.dart` (decode + `AutoWorkoutDetector` +
  `coarseSportClassifier`), `server/lib/http_app.dart` (auth hash token, penulisan atomik, log
  tanpa data), `server/bin/server.dart`. Format: `server/WIRE.md`. Uji: `cd server && dart test`.
- Deploy: `server/deploy/deploy.sh` (kompilasi silang Linux x64 dari Mac, layanan user
  `projectfit-compute`, jalur Funnel `/pfs/v1/compute` dan tailnet `:8771/v1/compute` ditambahkan).
  Perlu jaringan yang meloloskan Tailscale (bukan Wi-Fi kantor).
- App: `app/lib/sync/server_compute.dart`, dipanggil dari `derivation_engine.dart`
  (`_serverWorkoutRows`) sebelum `workout_suggestions` disimpan. Sakelar di Profil › Data ›
  Server pribadi. Uji: `app/test/server_compute_test.dart`.
- Batasan F1: hitungan lokal masih tetap berjalan (hasilnya dibuang bila server menjawab), jadi
  belum ada penghematan baterai — itu F6.

## Risiko yang dijaga
- Funnel terbuka ke internet: setiap rute kecuali `/health` wajib token; server hanya
  mendengar di loopback; badan permintaan dibatasi 8 MB; log tanpa data kesehatan.
- Versi algoritma berbeda antara server dan app → F4 membandingkan `algo_version`, bukan
  memercayai hasil secara buta.
- Server mati → app tidak pernah menampilkan lebih sedikit daripada tanpa server.
