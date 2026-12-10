# Project-Fit — Rancangan Arsitektur

Status: **draf v0.2** · Bahasa kerja: Indonesia · Terakhir diperbarui: 2026-12-08

**Keputusan yang sudah diambil:** fork OpenStrap (AGPL-3.0) · nama aplikasi **ProjectFit**.

Satu aplikasi yang menggabungkan apa yang dilakukan tiga aplikasi:

| Sumber inspirasi | Yang diambil |
|---|---|
| **OpenStrap** | Fondasi teknis: baca data langsung dari perangkat via Bluetooth, decode on-device, semua hitungan di HP, local-first |
| **WHOOP** | Model harian *recovery → strain → sleep*, kebutuhan tidur, jurnal kebiasaan → dampak, usia biologis |
| **Garmin Connect** | Sisi latihan: beban latihan, status latihan, VO₂max, prediksi lomba, rencana latihan adaptif, GPS |

Perangkat awal: **WHOOP 4.0/5.0/MG**, **Garmin Forerunner 55**, strap HR Bluetooth standar, sensor HP.
Platform utama: **iPhone** (Android menyusul dari basis kode yang sama).

---

## 0. Keputusan yang harus diambil lebih dulu

### 0.1 Lisensi: fork OpenStrap atau tulis ulang?

Repo inti OpenStrap (`edge`, `protocol`, `analytics`) berlisensi **AGPL-3.0**. `research` dan
`backend` berlisensi MIT. Ada dua jalan:

| | A. Fork OpenStrap (AGPL) | B. Tulis ulang bersih (clean-room) |
|---|---|---|
| Kecepatan | Cepat: ±220 ribu baris aplikasi, decoder dan ±70 algoritma langsung tersedia | Lambat: berbulan-bulan untuk mencapai titik yang sama |
| Kewajiban | Seluruh aplikasi wajib AGPL: source dibuka untuk semua pengguna, termasuk bila dijalankan sebagai layanan | Lisensi bebas dipilih (boleh tertutup) |
| Merek | Wajib ganti nama, logo dan ikon (lihat `TRADEMARKS.md` OpenStrap). Boleh menulis "berbasis OpenStrap" | Tidak terikat |
| Dokumen protokol | Bebas dipakai | `research/PROTOCOL.md` (MIT) tetap boleh dipakai sebagai referensi |

**Diputuskan: A (fork).** ProjectFit berlisensi AGPL-3.0 (lihat `LICENSE`). Alasannya: nilai terbesar
OpenStrap justru ada di bagian yang paling mahal untuk dibuat ulang (decoder yang sudah diuji di
perangkat asli dan mesin metrik).

Catatan yang sama berlaku untuk **Gadgetbridge** (AGPL-3.0): kalau jalan B dipilih, Gadgetbridge
hanya boleh dibaca sebagai referensi perilaku protokol, kodenya tidak disalin.

### 0.2 Nama dan istilah

"WHOOP", "Recovery/Strain" versi WHOOP, "Garmin", "Body Battery", "Training Readiness" adalah merek
atau istilah produk. Aplikasi memakai **nama sendiri** untuk setiap skor (usulan di §5).

---

## 1. Prinsip desain

1. **Local-first.** Data mentah, hasil decode dan semua skor tinggal di HP. Tidak ada akun wajib.
   Cloud hanya opt-in (backup terenkripsi, sinkron antar-perangkat).
2. **Byte mentah tidak pernah dibuang.** Setiap paket/file dari perangkat disimpan apa adanya
   sehingga bisa di-decode ulang saat pemahaman protokol membaik (pola `substrate_archive` OpenStrap).
3. **Jujur soal asal angka.** Setiap angka yang tampil membawa label: *milik kita*, *milik perangkat*,
   *estimasi*, atau *tidak tersedia + alasannya* (pola `canonical.dart` OpenStrap).
4. **Metode terbitan, bukan algoritma rahasia.** Semua skor dibangun dari metode yang dipublikasikan
   dan dicantumkan sumbernya. Tidak menyalin kode atau aset dari aplikasi WHOOP/Garmin.
5. **Tidak merusak ekosistem asli.** Integrasi Garmin tidak boleh membuat jam berhenti sinkron
   dengan Garmin Connect (file tidak ditandai "sudah dibaca", tidak ada perintah destruktif).
6. **Bukan alat medis.** Semua metrik adalah perkiraan untuk kebugaran, ditandai jelas.

---

## 2. Gambaran besar

```
┌─────────────────────────── PERANGKAT & SUMBER ───────────────────────────┐
│ WHOOP (BLE)   Garmin FR55        Strap HR (BLE)   Apple Health   Sensor HP │
│               ├ Apple Health                       / Health Connect  (GPS, │
│               ├ Impor FIT (USB/ekspor)                               langkah)│
│               └ BLE GFDI (eksperimental)                                    │
└──────┬───────────────┬──────────────────┬──────────────┬───────────────┬──┘
       ▼               ▼                  ▼              ▼               ▼
┌──────────────────────── 1. INGEST (adapter per sumber) ──────────────────┐
│ ble/<device>_link  ·  import/fit_importer  ·  health/healthkit_reader     │
└──────┬───────────────────────────────────────────────────────────────────┘
       ▼
┌──────────────────────── 2. ARSIP MENTAH (immutable) ──────────────────────┐
│ raw_frames / raw_files  — byte asli + sumber + waktu terima + hash        │
└──────┬───────────────────────────────────────────────────────────────────┘
       ▼  decode (package protocol — Dart murni, tanpa I/O)
┌──────────────────────── 3. SUBSTRAT KANONIK ──────────────────────────────┐
│ deret 1 Hz (HR, RR, gerak, kulit…) · deret per menit · episode            │
│ (tidur, aktivitas, wear) · nilai bawaan perangkat ("observation")         │
└──────┬───────────────────────────────────────────────────────────────────┘
       ▼  fusi multi-perangkat (§4)  →  mesin hitung (package analytics)
┌──────────────────────── 4. METRIK TURUNAN ────────────────────────────────┐
│ harian: Kesiapan, Beban, Energi, Tidur, Stres · jangka panjang: Status     │
│ Latihan, VO₂max, Usia Kebugaran · wawasan: jurnal → dampak                 │
└──────┬───────────────────────────────────────────────────────────────────┘
       ▼
┌──────────────────────── 5. APLIKASI (Flutter) ────────────────────────────┐
│ Hari Ini · Tidur · Latihan · Kesehatan · Jurnal · Coach (BYOK AI)          │
└──────────────────────────────────────────────────────────────────────────┘
       ┆ opt-in saja
┌──────────────────────── 6. CLOUD OPSIONAL ────────────────────────────────┐
│ backup terenkripsi end-to-end · info update · telemetri crash (opt-in)    │
│ Personal Server Mode: arsip ke server milik pemilik (tailnet/Funnel §7.1) │
└──────────────────────────────────────────────────────────────────────────┘
```

Pemisahan package mengikuti OpenStrap:

| Package | Isi | Aturan |
|---|---|---|
| `protocol` | Codec byte semua perangkat | Dart murni, nol dependensi, tanpa I/O |
| `analytics` | Semua algoritma metrik | Dart murni, deterministik, tiap metrik punya `confidence` dan `tier` |
| `app` (fork `edge`) | BLE, database, impor, UI, notifikasi | Satu-satunya yang boleh menyentuh platform |

---

## 3. Sumber data per perangkat

### 3.1 WHOOP 4.0 / 5.0 / MG — langsung via Bluetooth
Sudah dibuktikan oleh OpenStrap: framing, ACK sinkron historis, rekaman 1 Hz (HR, RR, akselerometer,
ADC PPG/suhu), event wrist on/off, live stream. Kualitas data **tertinggi** dari semua sumber.

Batasan: BLE satu central. Selama WHOOP dipakai di aplikasi ini, aplikasi resmi WHOOP tidak boleh
terhubung (risiko update firmware mengubah protokol).

### 3.2 Garmin Forerunner 55 — empat jalur, dipakai bertahap

FR55 punya: HR per menit, stres, Body Battery, tidur (tahap + skor), respirasi, langkah, VO₂max,
recovery time, aktivitas GPS. **Tidak punya** HRV Status dan Training Readiness.

| Jalur | Data | Kelebihan | Kekurangan | Tahap |
|---|---|---|---|---|
| **a. Apple Health** (`health` plugin) | Yang ditulis Garmin Connect ke Health: langkah, HR, tidur, workout, kalori (daftar pasti perlu diverifikasi) | Resmi, otomatis, Garmin Connect tetap jalan | Tidak ada stres/Body Battery; resolusi bisa turun | 1 |
| **b. Impor file FIT** (USB folder `GARMIN/` atau zip ekspor akun) | Semua yang disimpan jam: HR per menit, stres, Body Battery (`stress_level` field 3), tidur, respirasi, aktivitas lengkap | Data terlengkap, bisa offline | Manual (colok kabel / minta ekspor) | 1 |
| **c. BLE GFDI langsung** | Sama dengan (b), otomatis | Tanpa Garmin Connect | FR55 hanya bisa dipasangkan ke satu aplikasi; protokol eksperimental; menggantikan Garmin Connect | 3 (opsional) |
| **d. Garmin Health API** (cloud resmi) | Ringkasan harian, tidur, stres, Body Battery | Resmi, otomatis | Butuh pendaftaran & persetujuan bisnis Garmin; data lewat server | Evaluasi |

Rekomendasi: **(a) + (b) dulu.** Jalur (c) hanya bila pengguna memilih melepas Garmin Connect.

### 3.3 Strap HR standar (BLE Heart Rate Service 0x180D)
HR + interval RR saat latihan. Sumber HRV yang bagus untuk Garmin FR55 yang tidak mengekspos RR.

### 3.4 Sensor HP
GPS untuk aktivitas, langkah dari pedometer HP sebagai cadangan.

---

## 4. Model data

### 4.1 Lapisan penyimpanan (SQLite on-device)

| Lapisan | Tabel (usulan) | Isi | Bisa dihitung ulang? |
|---|---|---|---|
| Arsip mentah | `raw_frame`, `raw_file` | Byte asli + `source`, `device_id`, `received_at`, `sha256` | Tidak (sumber kebenaran) |
| Substrat | `sample_1hz`, `sample_minute` | Deret waktu ter-decode per sinyal | Ya, dari arsip |
| Episode | `sleep_episode`, `activity`, `wear_span` | Rentang waktu bermakna | Ya |
| Observasi perangkat | `observation` | Angka asli perangkat (mis. Body Battery Garmin, sleep score Garmin) | Ya |
| Metrik | `daily_metric`, `metric_series` | Skor kita + `method`, `confidence`, `tier`, `inputs_hash` | Ya |
| Pengguna | `journal_entry`, `profile`, `goal`, `plan` | Input manual | Tidak |

### 4.2 Kosakata sinyal kanonik
`hr_bpm`, `rr_ms`, `accel_g[3]`, `steps`, `skin_temp_raw`, `spo2_pct`, `resp_rate`,
`stress_device`, `energy_device`, `sleep_stage_device`, `speed`, `position`, …
Setiap adapter hanya memetakan ke kosakata ini (pola `compute/inputs/*_inputs.dart`).

### 4.3 Fusi multi-perangkat
Kalau dua perangkat mengirim sinyal yang sama pada waktu yang sama:

1. **Resolusi lebih tinggi menang**: WHOOP 1 Hz > strap HR > Garmin per menit > Apple Health.
2. **Yang sedang dipakai menang**: perangkat dengan wear-span aktif mengalahkan yang off-wrist.
3. **Tidak dirata-ratakan diam-diam**: pilihan sumber per jendela waktu dicatat, dan UI bisa
   menunjukkan "HR malam ini dari WHOOP, latihan pagi dari strap".
4. **Angka bawaan perangkat tidak menjadi input** skor kita. Angka itu ditampilkan berdampingan
   untuk pembanding.

**Jalur Garmin paralel (disetujui pemilik, Desember 2026).** Aturan di atas berlaku untuk jalur
utama (`day_result` / `metric_series`): satu hari dimiliki satu sumber — band bila band melihat
hari itu, wearable aktif hanya pada hari yang kosong dari band. Di sampingnya ada **jalur
Garmin** (`app/lib/compute/garmin_lane.dart`) yang menurunkan hari jam Garmin Connect IQ dari
HR-nya sendiri (`decoded_onehz`, device `garmin_ciq`, satu nilai per menit) pada **setiap** hari
yang ada datanya, termasuk hari yang juga dilihat WHOOP:

- disimpan terpisah di `lane_day_result` / `lane_metric_series` (skema v60); jalur utama tidak
  pernah ditulis dari sini, jadi angka WHOOP, baseline-nya, dan semua yang membacanya tidak
  berubah (dikunci `test/whoop_freeze_golden_test.dart` dan `test/garmin_lane_test.dart`);
- pipeline harian yang sama (`deriveDayBundle`), malam dari jendela HR-led (detektor cadangan
  band, aturan ≥ 3 jam dan tidak mulai 10.00–19.00), baseline dari hari-hari jalur Garmin
  sendiri saja (keluarga metode `hr_1min`, tidak pernah dicampur dengan baseline band);
- yang tidak bisa didukung HR per menit tanpa beat/akselerometer/suhu kulit (HRV, tahap tidur,
  suhu kulit, bagian HRV dari kesiapan) tetap null; paruh kedua jalur utama (nap, latihan,
  HRR, energi berbasis langkah) belum dijalankan di jalur ini;
- hanya berjalan bila jam terdaftar (baris `device` `garmin_ciq`) dan punya HR hari itu; tidak
  bergantung pada pilihan wearable aktif atau flag developer-nya. Jam CIQ tidak pernah dipilih
  otomatis sebagai wearable aktif; "Lupakan" menghentikan jalur ini sampai jam dipilih lagi di
  Garmin Connect;
- pembacaan berdampingan untuk pembanding: `app/lib/data/source_values.dart`
  (`daySourceValues`): nilai band, nilai jalur Garmin (ours) dan angka jam sendiri (device),
  masing-masing bertanda sumbernya.

**Fase C: sumber utama angka harian (disetujui pemilik, Desember 2026).** Butir 3 kini berbunyi
"tidak dirata-ratakan *diam-diam*": pengguna yang punya jam Garmin terdaftar memilih di Profil ›
Sumber saya › *Tampilkan angka dari*: **WHOOP** (bawaan), **Garmin**, atau **Rata-rata**, untuk
semua angka harian termasuk skor (pemulihan, strain, waktu tidur, dst.). Setiap angka yang
tersentuh pilihan ini diberi label sumbernya.

- **Hanya saat membaca** (`app/lib/data/source_choice.dart`, di atas `daySourceRead()` dari
  `source_values.dart`). Tidak ada yang ditulis: `day_result`, `metric_series`, tabel jalur, dan
  `kAlgoVersion` / `kGarminLaneVersion` tidak berubah; pilihan bisa dibolak-balik tanpa derive
  ulang. Mode WHOOP, atau hari tanpa sisi Garmin, mengembalikan payload yang sama persis (objek
  yang sama), jadi golden test WHOOP tetap berlaku.
- **Sisi Garmin** = nilai kita dari HR jam (jalur Garmin, `ours`) bila ada, kalau tidak angka jam
  sendiri (`device`). Ours didahulukan karena dihitung dengan cara yang sama seperti angka band.
- **Garmin**: sisi Garmin; bila Garmin tidak punya nilai, angka WHOOP dengan label "tidak ada
  nilai Garmin". WHOOP: angka band, Garmin tidak pernah mengisi kekosongannya.
- **Rata-rata**: rata-rata aritmetika bila kedua sisi ada (`kCombineRules`: dibulatkan untuk
  hitungan, bpm, menit, kkal; tanpa pembulatan untuk skor, persen, HRV, strain). Bila satu sisi
  kosong, nilai sisi yang ada saja, berlabel cadangan, bukan "rata-rata". Tidak pernah
  dirata-ratakan: `max_hr_used` (plafon tempat zona dipotong; rata-rata dua plafon adalah plafon
  ketiga yang tidak dipakai perangkat mana pun) — mode rata-rata menampilkan milik band, berlabel
  "tidak dirata-ratakan". Menit tahap tidur, hipnogram, jam tidur/bangun, dan batang zona HR tidak
  lewat resolver sama sekali: selalu malam milik band.
- **Yang dirutekan**: `getToday` (kesiapan/pemulihan, HR istirahat, strain, kalori aktif/total,
  langkah, durasi tidur, HRV, napas, skor stres), `getDayOverview` (+ waktu tidur di
  `sources.sleep_min` untuk cincin Home hari lampau), `getDayStrain`, `getChart` (tren dari
  `lane_metric_series`, tiap titik bertanda `src`, plus `source_choice.counts`). Label tampil di
  cincin Home, kartu HR/langkah/energi Home, layar Pemulihan, dan keterangan di bawah grafik
  MetricDetail. Konteks coach (`todayHeadlineOf` → `get_today`) dan briefing pagi membawa label
  teks; ekspor CSV mendapat set `daily_by_source` (hanya bila jalur Garmin punya hari).
- **Sengaja tidak dirutekan**: penulis Apple Health / Health Connect, layar per-malam
  (`getDaySleepV2`: tahap & stempel waktu), dan set CSV harian yang lama (tetap `metric_series`).
- **Kebijakan penyimpanan kesehatan eksternal (pemilik, 2026-12-08): satu sumber yang konsisten.**
  `health_export.dart` membaca `day_result` langsung dan tetap menulis angka WHOOP apa pun pilihan
  tampilannya, supaya Apple Health / Health Connect tidak pernah berisi campuran hari band dan hari
  jam, dan membalik pilihan tidak menulis ulang riwayat di sana.
- **Widget dan Watch**: label ringkas hanya bila angka yang tampil bukan milik WHOOP: `G` (Garmin)
  atau `Avg` (rata-rata), dari `WidgetService.compactSourceTag` ke kunci App Group
  `ring_*_src` / `hrv_src` / `rhr_src`. Mode WHOOP dan cadangan ke WHOOP menulis string kosong, jadi
  keluaran WHOOP identik. Tidak ada komplikasi jam.
- **Skor gaya Garmin yang dihitung saat dibaca** (`garmin_style.dart`): Body Battery dan stres
  sepanjang hari ikut pilihan, dengan angka jam sendiri (baris `body_battery` / `stress` dari
  `daySourceRead`) sebagai sisi Garmin (`resolveOnReadScore`); grafiknya tetap estimasi kita dan
  diberi keterangan. Sleep Score tidak punya padanan Garmin (jam tidak mengirimnya): di luar mode
  WHOOP diberi label "WHOOP · tidak ada padanan Garmin" (`noCounterpartSource`). Penurunan dan
  `kAlgoVersion` tidak berubah.

---

## 5. Peta fitur gabungan

Nama skor di kolom pertama adalah usulan nama sendiri (bukan merek WHOOP/Garmin).

### 5.1 Inti harian

| Fitur (nama kita) | Mirip | Input | Metode terbitan | Di OpenStrap | Prioritas |
|---|---|---|---|---|---|
| **Kesiapan** 0–100 | WHOOP Recovery, Garmin Training Readiness | HRV malam (ln RMSSD), RHR, tidur, respirasi, suhu | Plews/Buchheit ln-RMSSD vs baseline 7/60 hari | ✅ `readiness_*` | P0 |
| **Beban harian** | WHOOP Strain | HR sepanjang hari & latihan | Banister TRIMP / Edwards zones, skala logaritmik sendiri | ✅ `load_trimp`, `session_cost` | P0 |
| **Tidur** + kebutuhan tidur | WHOOP Sleep, Garmin Sleep Score | Tahap tidur, durasi, efisiensi, regularitas, utang tidur | Cole-Kripke / van Hees, SRI (Phillips 2017) | ✅ sebagian; kebutuhan tidur ❌ | P0 |
| **Energi** 0–100 sepanjang hari | Garmin Body Battery | HRV/stres (menguras), istirahat & tidur (mengisi), aktivitas | Model anggaran energi dari stres HRV (pendekatan Firstbeat yang dipublikasikan) | ❌ | P1 |
| **Stres** | Garmin Stress, WHOOP Stress Monitor | HRV & HR saat diam | Baevsky Stress Index | ✅ `stress_si` | P1 |

### 5.2 Latihan (dari Garmin)

| Fitur | Input | Metode | Di OpenStrap | Prioritas |
|---|---|---|---|---|
| **Beban akut/kronis** + rasio | TRIMP per hari | Banister fitness-fatigue (ATL 7 hari / CTL 42 hari / TSB), ACWR | ❌ | P1 |
| **Status latihan** (produktif, mempertahankan, berlebih, …) | Tren CTL + tren VO₂max + Kesiapan | Aturan transparan di atas ATL/CTL/TSB | ❌ | P2 |
| **VO₂max** | HR vs kecepatan lari | Uth–Sørensen (diam) dan regresi HR-kecepatan (aktivitas) | ✅ `vo2max` | P1 |
| **Prediksi lomba** 5K–maraton | VO₂max / lomba terbaru | Daniels VDOT, Riegel | ❌ | P2 |
| **Zona HR & pemulihan HR** | HR max/istirahat | Karvonen, HRR 1 menit | ✅ | P0 |
| **Waktu pemulihan** | Beban sesi + Kesiapan | Aturan transparan | ❌ | P2 |
| **Rencana latihan adaptif** | Tujuan + semua di atas | Periodisasi + penyesuaian harian dari Kesiapan | ❌ | P3 |
| **Rekam aktivitas GPS** | GPS HP / file FIT jam | — | ✅ sebagian (`gps/`) | P2 |

### 5.3 Kesehatan & wawasan (dari WHOOP)

| Fitur | Input | Metode | Di OpenStrap | Prioritas |
|---|---|---|---|---|
| **Jurnal → dampak** | Jurnal harian + Kesiapan/Tidur | Perbandingan berpasangan dengan uji signifikansi | ✅ `associations` | P1 |
| **Deteksi anomali / sakit** | RHR, suhu, respirasi | CUSUM, change-point | ✅ `illness_cusum`, `anomaly` | P2 |
| **Siklus menstruasi** | Suhu kulit + log | Cosinor / deteksi kenaikan suhu | ✅ `cycle_lengths`, `temp_*` | P2 |
| **Usia kebugaran** | VO₂max, RHR, tidur, aktivitas | Model terbitan (mis. fitness age dari VO₂max, Nes 2013) | ❌ | P3 |
| **Coach AI** | Ringkasan metrik lokal | LLM dengan kunci milik pengguna (BYOK) | ✅ `ai/` | P2 |

---

## 6. Aplikasi (lapisan UI)

Tab usulan: **Hari Ini** (Kesiapan · Beban · Energi · Tidur) → **Tidur** → **Latihan**
(beban akut/kronis, status, VO₂max, aktivitas) → **Kesehatan** (tren, anomali, siklus) →
**Jurnal** → **Profil & Perangkat**.

Stack mengikuti OpenStrap: Flutter, `flutter_blue_plus`, `sqflite`, `health`, `workmanager`.
Hitungan berat dijalankan di isolate terpisah (OpenStrap pernah kena ANR karena staging tidur di
main thread).

Catatan iOS: sinkron latar belakang dibatasi iOS. Rencananya: sinkron saat aplikasi dibuka,
BLE state restoration untuk WHOOP, dan `BGTaskScheduler` untuk impor Apple Health.

---

## 7. Privasi & keamanan

- Data kesehatan tetap di HP, tidak pernah masuk repositori, dan tidak pernah dikirim ke pihak
  ketiga. Satu-satunya pengecualian adalah **Personal Server Mode** (§7.1): khusus pemilik,
  opt-in, mati secara bawaan.
- Backup cloud (bila dibuat) dienkripsi di HP dengan kunci pengguna.
- Telemetri crash opt-in, tanpa data kesehatan, dimatikan di level platform sampai ada izin
  (pola Firebase OpenStrap: `*_collection_enabled=false` di Info.plist/Manifest).
- Endpoint backend apa pun yang menerima data wajib terautentikasi. Pelajaran dari backend
  OpenStrap: unggahan keyed `device_id` tanpa autentikasi, dan README menjanjikan `DELETE /data`
  yang tidak ada di kode.

### 7.1 Personal Server Mode (F0, pemilik saja)

Disetujui pemilik 2026-12-08. Tujuannya: HP berhenti menyimpan bucket arsip lama
(`substrate_archive` ±1 MB/hari, retensi 365 hari; `raw_archive` disimpan selamanya), tanpa
kehilangan apa pun.

- **Hanya ke server milik pemilik**, lewat nama Tailscale-nya: URL wajib `https://<mesin>.<tailnet>.ts.net`,
  baik port tailnet-only (`:8771`) maupun, sejak 2026-12-10 atas keputusan pemilik agar HP tidak
  perlu app Tailscale, jalur Funnel `https://victus.tail05ccdb.ts.net/pfs` yang terjangkau dari
  internet. Selalu TLS; setiap permintaan kecuali `/v1/health` wajib token bearer (tanpa token → 401).
  Host lain tidak bisa dipasang. Token bearer di keychain/keystore
  (`flutter_secure_storage`, first-unlock), tidak pernah di log atau di repositori. Server:
  `projectfit-server` di victus (stdlib Python, 127.0.0.1; `tailscale serve` di :8771 dan Funnel
  `/pfs` di :443).
- **Mati = nol jaringan.** Aktif hanya bila pemilik menyalakannya di Profil › Data › Server pribadi
  dan menyimpan URL + token.
- **Bucket:** substrate = satu baris `substrate_archive` (kunci `utc_day`, blob persis seperti
  tersimpan); raw = semua baris satu perangkat dengan `captured_at` pada satu hari UTC, diserialisasi
  deterministik (gzip JSON lines, `app/lib/data/raw_archive_bucket.dart`). Status per bucket di tabel
  `archive_upload` (skema v61).
- **Unggah:** SHA-256 blob → `PUT` → diterima hanya bila ACK server (dibaca ulang dari disk) cocok
  `sha256` dan `bytes`. Raw baru diunggah setelah 7 hari (sesudah penipisan v20). Berjalan dari jalur
  background sync dan saat aplikasi dibuka, paling sering sekali sejam, dengan batas per putaran.
- **Prune:** hanya bucket yang sudah di-ACK, tidak berubah sejak ACK, dan salinan servernya lolos
  `HEAD` (SHA cocok); 30 hari terakhir selalu tetap di HP.
- **Ambil kembali:** pembaca arsip (ekspor hari, input Colmi/Ultrahuman dari `raw_archive`) memanggil
  `ensureLocal`; blob diunduh, SHA dicek terhadap catatan ACK, lalu disimpan lagi di HP. Mati/tidak
  terjangkau = perilaku sama seperti bucket hilang hari ini.
- **Hapus hari oleh pengguna** tetap berlaku di server: bucket yang hanya ada di server ditandai,
  lalu putaran berikutnya mengambil, memotong, dan mengunggah ulang (atau `DELETE`).
- **Pemulihan (server v2):** tiap `PUT` membawa `X-Meta` (JSON base64: kolom `substrate_archive`
  selain blob, atau `src_version` / `day_sig` / `tz_offset_min` untuk raw) yang disimpan server di
  sidecar. *Pulihkan dari server* membaca daftar (`GET /v1/archive/<kind>/` dan
  `/v1/archive/<kind>/<device>/`) dan membangun ulang baris `archive_upload` yang sudah di-prune,
  sehingga HP yang kehilangan database bisa mengambil kembali bucket-nya saat dibutuhkan. Bucket
  substrate yang diunggah sebelum `X-Meta` tidak bisa dipulihkan. Kode server tidak ada di
  repositori ini (hanya di victus).

### 7.2 Pengolahan di server (hybrid, pemilik saja)

Keputusan pemilik 2026-12-10: pengolahan data dipindah ke server pribadi, app cukup menampilkan,
dengan cadangan di HP (hybrid). Rencana bertahap: `docs/SERVER_MIGRATION.md`.

- **Server:** `server/` di repositori ini (Dart murni, memakai `packages/analytics` yang sama
  persis dengan app, jadi hasilnya identik). Di victus: layanan user `projectfit-compute`,
  127.0.0.1:8772, dipasang di `<base>/v1/compute` — Funnel `/pfs/v1/compute` dan tailnet
  `:8771/v1/compute` (jalur ditambahkan, tidak mengganti). Token: berkas token server arsip
  (hanya hash SHA-256). Data: `~/projectfit-server/data/compute` (0700).
- **App:** `app/lib/sync/server_compute.dart`. Aktif hanya bila Personal Server Mode aktif (URL +
  token) dan sakelar *Olah data saya di server* menyala (bawaan menyala). Saat derive, input hari
  itu dikirim (gzip JSON v1, `server/WIRE.md`); jawaban server yang disimpan dan ditampilkan.
  Gagal, timeout 20 detik, atau mati → hasil hitungan HP dipakai; setelah gagal jaringan, jeda
  10 menit.
- **Fase 1 (sekarang):** deteksi workout + jenis olahraga. Fase berikutnya: lihat rencana.

---

## 8. Batasan legal & etika

- Tidak menyalin kode, aset, atau teks dari aplikasi WHOOP/Garmin. Reverse engineering hanya untuk
  **interoperabilitas** dengan perangkat milik pengguna sendiri dan untuk memahami perilaku,
  lalu diimplementasikan ulang dengan metode terbitan.
- Tidak membongkar langganan, DRM, atau layanan berbayar.
- Tidak memakai nama/merek pihak lain sebagai nama fitur. Penyebutan kompatibilitas ("bekerja
  dengan Garmin Forerunner 55") boleh.
- Disclaimer medis di onboarding dan di setiap layar metrik kesehatan.

---

## 9. Roadmap

| Fase | Isi | Hasil |
|---|---|---|
| **0. Fondasi** | Fork/setup repo; CI; ganti nama & branding ke ProjectFit ✅ (build iOS/Android belum diverifikasi) | App build di iPhone (TestFlight) |
| **1. Data masuk** | WHOOP BLE (dari OpenStrap); impor FIT Garmin (+ Body Battery field 3); Apple Health reader; alat inventaris data ✅ (`tools/garmin_inventory`) | Semua data FR55 + WHOOP pengguna terbaca |
| **2. Inti harian** | Kesiapan, Beban, Tidur + kebutuhan tidur, Stres dengan fusi multi-perangkat | Layar Hari Ini lengkap |
| **3. Latihan** | ATL/CTL/TSB, VO₂max, Energi, zona, aktivitas GPS | Tab Latihan |
| **4. Wawasan** | Jurnal → dampak, anomali, prediksi lomba, status latihan | Tab Kesehatan & Jurnal |
| **5. Lanjutan** | Rencana latihan adaptif, Coach AI, BLE Garmin langsung (opsional), Android | — |

---

## 10. Pertanyaan terbuka

1. Data apa yang ditulis Garmin Connect iOS ke Apple Health untuk FR55? → diverifikasi dari data
   ekspor/HP pengguna.
2. Apakah ekspor akun Garmin berisi data per menit, atau hanya ringkasan harian? → diverifikasi saat
   ekspor tiba.
3. Perlu cloud sync antar-perangkat, atau cukup backup?

## Referensi

- OpenStrap: https://github.com/OpenStrap (edge, protocol, analytics: AGPL-3.0; research, backend: MIT)
- Protokol WHOOP 4.0: `OpenStrap/research/PROTOCOL.md`
- Protokol Garmin: https://gadgetbridge.org/internals/specifics/garmin-protocol/
- Format FIT: https://developer.garmin.com/fit/protocol/
- Katalog algoritma: `OpenStrap/analytics/ALGORITHMS.md`
