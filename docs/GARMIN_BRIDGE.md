# ProjectFit Bridge — jam Garmin bersama Garmin Connect

ProjectFit membaca **detak jantung, stres, Body Battery, SpO₂, langkah dan
aktivitas harian** (plus resting HR rata-rata 7 hari dan VO₂ max versi jam) dari
jam Garmin tanpa memutus Garmin Connect. Caranya memakai jalur resmi Garmin untuk
aplikasi pendamping (Connect IQ):

- di **jam** terpasang aplikasi kecil **ProjectFit** (ProjectFit Bridge) yang
  membaca angka yang sudah diukur jam;
- di **iPhone**, ProjectFit menerimanya lewat Connect IQ Mobile SDK, di samping
  Garmin Connect yang tetap tersambung seperti biasa.

Garmin Connect tidak perlu dimatikan, dan datanya tidak diubah.

## 1. Unduh file untuk jam Anda

1. Buka halaman rilis **garmin-bridge**:
   <https://github.com/MahendraDharma/Project-Fit/releases/tag/garmin-bridge>
2. Unduh file yang namanya sesuai model jam Anda:

| Jam | File |
| --- | --- |
| Forerunner 165 / 165 Music | `ProjectFit-fr165.prg` / `ProjectFit-fr165m.prg` |
| Forerunner 170 / 170 Music | `ProjectFit-fr170.prg` / `ProjectFit-fr170m.prg` |
| Forerunner 245 / 245 Music | `ProjectFit-fr245.prg` / `ProjectFit-fr245m.prg` |
| Forerunner 255 / 255 Music | `ProjectFit-fr255.prg` / `ProjectFit-fr255m.prg` |
| Forerunner 255S / 255S Music | `ProjectFit-fr255s.prg` / `ProjectFit-fr255sm.prg` |
| Forerunner 265 / 265S | `ProjectFit-fr265.prg` / `ProjectFit-fr265s.prg` |
| Forerunner 55 / 70 | `ProjectFit-fr55.prg` / `ProjectFit-fr70.prg` |
| Forerunner 570 (42 mm / 47 mm) | `ProjectFit-fr57042mm.prg` / `ProjectFit-fr57047mm.prg` |
| Forerunner 645 Music | `ProjectFit-fr645m.prg` |
| Forerunner 745 | `ProjectFit-fr745.prg` |
| Forerunner 945 / 945 LTE | `ProjectFit-fr945.prg` / `ProjectFit-fr945lte.prg` |
| Forerunner 955 / 965 / 970 | `ProjectFit-fr955.prg` / `ProjectFit-fr965.prg` / `ProjectFit-fr970.prg` |

Forerunner 230/235/630/645 (non-Music)/735XT/920XT/935 dan 45 tidak bisa
menjalankan aplikasi ini (versi Connect IQ-nya terlalu lama).

## 2. Salin ke jam lewat kabel USB

1. Sambungkan jam ke komputer dengan kabel charger Garmin.
2. Buka penyimpanan jam:
   - **Windows:** jam muncul di File Explorer sebagai perangkat.
   - **Mac:** pasang aplikasi gratis **OpenMTP** (<https://openmtp.ganeshrvel.com>)
     lalu buka jam di sana. (Finder tidak bisa membuka jam Garmin model baru.)
3. Salin file `.prg` tadi ke folder **`GARMIN/APPS`** di jam.
4. Lepas kabel. Jam akan memasang aplikasinya sendiri dalam beberapa detik.

Di jam, aplikasi **ProjectFit** ada di daftar aktivitas/aplikasi (tekan tombol
START, gulir ke bawah). Kalau dibuka, layarnya menulis `ProjectFit` dan
statusnya (`Sending…`, `Sent to phone`).

Memperbarui: salin file `.prg` yang baru ke tempat yang sama (timpa yang lama).

## 3. Sambungkan di ProjectFit (iPhone)

1. Buka **ProjectFit → Profil → Perangkat**.
2. Di kartu **Jam Garmin (bersama Garmin Connect)**, ketuk
   **Pilih jam di Garmin Connect**.
3. Garmin Connect terbuka: pilih jam Anda lalu izinkan ProjectFit. Anda akan
   dibawa kembali ke ProjectFit.
4. Kartunya sekarang menunjukkan nama jam, **ProjectFit sudah ada di jam**, dan
   tombol **Sinkron sekarang**.

Setelah itu, setiap kali Anda menekan **Sinkron** di Home (atau menarik layar ke
bawah), ProjectFit meminta data baru dari jam. Hasilnya muncul di kartu
**Stress & energy** di Home, layar **Stres** dan **Body Battery**, dengan label
"Data dari Garmin".

## Kalau tidak berhasil

| Pesan di kartu | Artinya / yang perlu dicoba |
| --- | --- |
| *jam tidak terjangkau* | Jam harus dekat HP dan tersambung ke Garmin Connect (lihat di Garmin Connect apakah jam "Terhubung"). |
| *ProjectFit belum ada di jam* | Langkah 2 belum berhasil, atau file `.prg` tidak sesuai model jam. |
| *jam tidak mengirim datanya tepat waktu* | Buka aplikasi ProjectFit di jam (atau ketuk **Buka ProjectFit di jam**), lalu sinkron lagi. Sebagian jam hanya menjawab saat aplikasinya terbuka. |
| Jam tidak muncul di Garmin Connect saat memilih | Perbarui Garmin Connect ke versi terbaru, lalu coba lagi. |

## Catatan teknis

- Kode jam: `garmin-bridge/` (Monkey C). Build: `.github/workflows/garmin-bridge.yml`
  (SDK dan definisi perangkat dari image `ghcr.io/matco/connectiq-tester`).
- Kode iPhone: `app/ios/ConnectIQBridge/` (Connect IQ Mobile SDK, diunduh saat
  `pod install`) dan `app/lib/garmin/connectiq_link.dart`.
- Yang dibaca jam (perlu izin `SensorHistory` dan `UserProfile` di manifest):
  - `SensorHistory` (hingga 48 jam terakhir): detak jantung (`hr`, dijarangkan
    jadi paling banyak satu nilai per 60 detik), stres, Body Battery, SpO₂;
  - `ActivityMonitor`: langkah, kalori, jarak, lantai naik/turun, menit
    intensitas (sedang/berat/total) — hari ini dan hari yang masih disimpan jam
    (±7 hari); laju napas saat ini dan waktu pemulihan (API 3.3+);
  - `UserProfile`: resting HR rata-rata 7 hari dan VO₂ max lari/sepeda versi jam
    (kalau jam menyediakannya).
- **Tidak disediakan Connect IQ** untuk aplikasi pihak ketiga: interval detak
  (HRV), tahap tidur, suhu kulit, resting HR harian yang terukur
  (`UserProfile.restingHeartRate` adalah angka yang diketik pengguna, jadi tidak
  dikirim), dan riwayat laju napas (hanya nilai saat ini).
- Di HP: detak jantung disimpan di `decoded_onehz` (device `garmin_ciq`,
  family/source `garmin`) — tempat yang sama dengan detak jantung jalur
  Bluetooth langsung, jadi bisa dibaca `compute/inputs/garmin_inputs.dart`
  bila jam ini dipilih sebagai wearable dan flag-nya menyala. Sisanya di
  `observation` (device `garmin_ciq`, atribusi "Garmin"). Jam terdaftar sebagai
  baris `device` (`garmin_ciq`, adapter `garmin`, tanpa remote id); jalur
  Bluetooth langsung melewati baris ini.
- Jalur Garmin (`app/lib/compute/garmin_lane.dart`, lihat docs/ARCHITECTURE.md §4.3):
  hasil harian jam ini diturunkan dari HR-nya sendiri pada setiap hari yang ada datanya,
  termasuk hari WHOOP, dan disimpan terpisah (`lane_day_result`). "Lupakan" pada baris jam
  menghentikannya sampai jam dipilih lagi di Garmin Connect.
- Sumber angka harian (fase C): di **Profil › Sumber saya**, di bawah kartu jam, muncul
  **Tampilkan angka dari: WHOOP / Garmin / Rata-rata** (hanya bila jam terdaftar). Bawaan WHOOP
  (seperti sebelumnya). Garmin = angka kita dari HR jam, atau angka jam sendiri bila kita tidak
  punya; bila Garmin kosong, angka WHOOP dengan label "Garmin tidak ada nilai". Rata-rata =
  rata-rata keduanya, termasuk skor; satu sisi saja bila sisi lain kosong, dan diberi label.
  Setiap angka yang terpengaruh diberi label kecil (WHOOP / Garmin / Jam Garmin / Rata-rata).
  Tidak ada yang dihitung ulang atau disimpan ulang; aturan lengkap di docs/ARCHITECTURE.md §4.3
  dan `app/lib/data/source_choice.dart`. Widget dan aplikasi Watch menulis `G` / `Avg` di samping
  angka yang bukan milik WHOOP. Body Battery dan stres jam sendiri menjadi sisi Garmin untuk kartu
  Body Battery / stres sepanjang hari; Sleep Score tidak punya padanan di jam. Apple Health / Health
  Connect tetap menerima angka WHOOP saja (satu sumber yang konsisten).
- Jalur Bluetooth langsung yang lama (`ble/garmin_link.dart`) otomatis tidak
  dipakai begitu jam disambungkan lewat Connect IQ, karena jalur itu harus
  merebut saluran jam dari Garmin Connect.

### Format pesan (wire)

Permintaan HP → jam:

```
{"cmd": "pull", "since": <epoch s>,
 "from": {"hr": s, "stress": s, "body_battery": s, "spo2": s}}
```

`from` = sampel terbaru tiap seri yang sudah disimpan HP (0 = belum ada), jadi
tiap seri dilanjutkan dari titik putusnya sendiri. Jam versi lama mengabaikan
`from` dan memakai `since` (sampel terbaru tertua dari seri-seri tersebut).
Jam tidak pernah melihat ke belakang lebih dari 48 jam.

Jam → HP, satu Dictionary per pesan:

| Pesan | Isi |
| --- | --- |
| `{"k": "hr" / "stress" / "body_battery" / "spo2", "d": [t, v, ...]}` | t = epoch detik, v = nilai jam (bilangan bulat); maks. 240 angka per pesan |
| `{"k": "steps_day", "d": [t, langkah, ...]}` | t = awal hari |
| `{"k": "bundle", "m": {kunci: [t, v, ...], ...}}` | `kcal_day`, `distance_day` (cm), `floors_up_day`, `floors_down_day`, `intensity_moderate_day`, `intensity_vigorous_day`, `intensity_total_day` (t = awal hari); `rhr_7d`, `vo2max_run`, `vo2max_bike` (t = awal hari ini); `resp_now` (napas/menit), `recovery_h` (jam) (t = saat dibaca). Kunci tanpa nilai tidak dikirim. |
| `{"k": "end", "n": <jumlah pesan>, "now": <epoch s>, "part": <part number>, "more": <bool>}` | `more` = true bila run berhenti sebelum semua terkirim |

Batas waktu: run latar belakang jam ±30 detik, maks. 10 pesan
(`MAX_BG_MESSAGES`): langkah (1) + bundle (1) + maks. 2 pesan per seri × 4 seri.
Di aplikasi jam yang terbuka maks. 8 pesan per seri. Seri yang terpotong
membuat `end` berisi `more: true`; HP lalu meminta lagi (maks. 4 kali per
sinkron di depan layar, 1 kali di sinkron latar belakang iOS). 48 jam detak
jantung per menit ≈ 24 pesan, jadi sinkron pertama bisa butuh beberapa putaran.

Batas kewajaran di HP (di luar batas = dibuang, tidak pernah dipotong): HR
25–230, SpO₂ 70–100, stres/Body Battery 0–100, `rhr_7d` 25–150, VO₂ max 10–100,
napas 4–60, pemulihan 0–168 jam; batas aktivitas hanya menolak penghitung rusak
(lihat `kCiqKinds` di `app/lib/garmin/connectiq_link.dart`).
