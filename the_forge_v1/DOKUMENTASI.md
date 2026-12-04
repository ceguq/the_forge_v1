# Dokumentasi `the_forge_v1.lua`

**Auto The Forge — Asura's Incarnate**

| | |
|---|---|
| Versi | v1.0 |
| Tanggal | 2026-12-04 |
| Script | `SCRIPT_V4.2/the_forge_v1.lua` |
| Backup | `SCRIPT_V4.2/the_forge_v1/the_forge_v1.lua` |

---

## 1. Ringkasan

Script ini menjalankan siklus penuh melawan bos **Asura's Incarnate**:

```
portal → masuk arena → melayang ke bos → menyerang
      → bos mati → kembali ke pulau → cooldown → ulang otomatis
```

- Semua UI berada dalam satu `ScreenGui` bernama **OrvixUI**.
- Panel tampil/sembunyi: **RightShift**.
- STOP darurat: tombol **STOP DARURAT** di panel, atau tombol **END**.

---

## 2. Struktur File

| Bagian | Isi |
|---|---|
| 1 | Service & helper UI (`new`, `corner`, `stroke`, `label`, `tween`) |
| 2 | Konfigurasi runtime (tabel `cfg`) dan `ACTIONS` |
| 3 | Shell jendela, sidebar, navigasi, ikon |
| 4 | Komponen baris (toggle, slider, select, button, card) |
| 5 | Isi halaman Profil / General / Combat / Setting |
| 6 | Mesin arena (glide, senjata, portal, cooldown, fight loop) |
| 7 | Start/stop engine dan pemanggilan awal |

---

## 3. Halaman UI

### Profil

- Kartu profil (nama, avatar)
- **Performa** — FPS, ping, memori, data masuk/keluar
- **Akun** — User ID, umur akun, membership, executor
- **Server** — nama game, Place ID, Job ID, jumlah pemain
- **Script** — nama, versi, uptime

### General — semua pengaturan tempur

| Kartu | Kontrol | Rentang | Arti |
|---|---|---|---|
| Pergerakan | Height | 0–40 studs | tinggi hover di atas bos |
| | Speed | 5–120 studs/s | kecepatan melayang (`MaxVelocity`) |
| | Scan Area | 50–500 studs | radius pencarian bos |
| Dodge | Dodge saat HP habis | on/off | aktifkan menjauh |
| | Dodge di HP | 5–90 % | ambang HP karakter |
| | Dodge jarak | 10–150 studs | jarak menjauh |
| Anti Fall | Anti Fall | on/off | aktifkan pengangkat |
| | Batas jatuh | 50–500 Y | Y di bawah `-nilai` dianggap jatuh |
| | Angkat ke | 0–300 Y | Y tujuan setelah diangkat |

### Combat

| Kartu | Kontrol | Arti |
|---|---|---|
| Asura | Asura's | start/stop engine |
| | Difficulty | Tier 1–4 (dipakai `SetTier`) |
| Raid | Raid | on/off — start/stop mesin Raid |
| | Raid Tier | Tier 1–15 — **belum dipakai mesin** |
| | Auto Retry | on/off — **belum dipakai mesin** |
| Status | State | fase mesin saat ini |
| | Boss defeated | jumlah kill |
| | Status | keterangan singkat |
| | Log | kejadian terakhir |
| Kontrol | STOP DARURAT | hentikan engine |

> **Catatan Raid:** tombol `Raid` menyalakan mesin raid. Kartu Status dipakai
> bersama Asura dan Raid supaya tidak memakan ruang. `Raid Tier` dan
> `Auto Retry` sudah tampil dan nilainya tersimpan di `cfg`, tetapi belum
> dibaca mesin — menunggu fitur tier.

### Setting

- **Tombol tampil/sembunyi** — RightShift
- **Unload UI** — lepas semua koneksi & hapus GUI

---

## 4. State Mesin

| State | Arti |
|---|---|
| `MENUNGGU` | engine baru start, belum mulai siklus |
| `SCAN_AWAL` | memeriksa apakah bos sudah terlihat |
| `KE_PORTAL` | minta teleport ke Tugu lalu ke portal |
| `BUKA_UI` | `CreateParty` → `SetTier` → `Activate` → `ArenaReady` |
| `TUNGGU_TELEPORT` | menunggu server memindahkan ke arena |
| `TUNGGU_SPAWN` | di arena, menunggu model bos muncul |
| `FIGHT_FASE_1` | bos terdeteksi, `MaxHealth` fase 1 |
| `FIGHT_FASE_2` | transisi (`MaxHealth` ~2× atau HP ≤ 25%) |
| `TUNGGU_RESPAWN` | model bos hilang; tunggu model baru atau pulang |
| `COOLDOWN` | menunggu menit kelipatan 10 |
| `TUNGGU_COOLDOWN` | cooldown akibat gagal masuk/tarung |
| `KARAKTER_MATI` | karakter mati, menunggu respawn |
| `SELESAI` | kill dihitung, siklus berhenti |
| `RAID_MULAI` | mesin Raid berjalan |
| `BERHENTI` | engine berhenti |

---

## 5. Alur Engine

```
ensureLoop()
  reset seluruh state tarung
  spawn 1 thread:
    a) fullCycle() — siklus utama

fullCycle()
  1. SCAN_AWAL        bos terlihat? → fightLoop()
  2. KE_PORTAL        RequestTeleport("Asura's Temple")
  3. BUKA_UI          CreateParty("Asura's Incarnate")
                      true  → SetTier(tier), Activate, ArenaReady(uuid)
                      gagal → dianggap cooldown
  4. TUNGGU_TELEPORT  → fightLoop()
  5. kill  → waitCooldown()
     fail  → tunggu cooldown bila masih ada sisa

fightLoop()
  TUNGGU_SPAWN → FIGHT_FASE_1 → (FIGHT_FASE_2) → TUNGGU_RESPAWN
```

**Aturan kill:** kill dihitung **hanya** setelah karakter terbukti kembali ke pulau. Model bos yang hilang saat transisi fase **tidak** dihitung kill.

---

## 6. Cara Melayang (Glide)

Karakter **tidak** di-teleport. `AlignPosition` menarik karakter menuju titik `posisi bos + Height`.

- `RigidityEnabled = false` → gerakan melambat sendiri saat mendekat, berhenti tepat di target.
- Orientasi memakai `AlignOrientation` dengan basis `CFrame.fromMatrix`:

| Vektor | Nilai | Arti |
|---|---|---|
| `LookVector` | `(0, -1, 0)` | menunduk lurus |
| `UpVector` | horizontal (`Y = 0`) | mustahil miring |

- Yaw dihitung **sekali** saat glide dimulai lalu dikunci, agar karakter tidak berputar-putar.
- **Engaged** diukur **horizontal saja**. Versi lama juga memeriksa selisih Y; itu membuat karakter melayang tetapi tidak pernah dianggap dekat sehingga tidak menyerang.
- Glide **tetap berjalan** saat fokus jendela berpindah.

---

## 7. Senjata & Ayunan

Disamakan dengan `orvix.lua` yang terbukti aman dan mengayun:

1. `tool:Activate()`
2. `remote:FireServer()` untuk setiap `RemoteEvent` di dalam Tool
3. `VirtualInputManager:SendMouseButtonEvent` di titik bebas panel

> **Penting:** tidak ada `mousemoveabs` / `mouse1click`. VIM mengirim input sintetis ke dalam game dan **tidak menggeser kursor OS**. Karena itu ayunan tidak diblokir saat jendela tidak fokus.

**Titik klik:** `0.78` lebar/tinggi (bawah-tengah) → digeser ke `0.78`/`0.22` bila tertutup panel → `0.5` tengah sebagai cadangan.

**Pemilihan senjata:**

- Tool yang sudah terpegang dipertahankan bila bukan pickaxe.
- Nama `pick`/`drill`/`mining` selalu ditolak.
  *(Bug lama: kata kunci "axe" cocok dengan "Pickaxe" sehingga Pickaxe ikut terpilih.)*
- Prioritas nama: `weapon`, `sword`, `blade`, `scythe`, `great`, `katana`.
- Bila Pickaxe masih terpegang, diturunkan dulu sebelum equip.

---

## 8. Portal, Arena, Cooldown

- `RequestTeleport` dicari berdasarkan **nama** di `ReplicatedStorage`, bukan path tetap, karena Knit membuat ulang folder Service.
- `CreateParty` mengembalikan `true`/`false`. Selain `true` dianggap cooldown.
- Cooldown dihitung dari jam: `600 - (os.time() % 600)` — menit kelipatan 10.
- `waitCooldown` memeriksa bos tiap detik; bila bos sudah terlihat, cooldown dibatalkan.

---

## 9. Mesin Raid (wave berbasis mob)

Mesin raid berjalan **terpisah** dari mesin Asura. Keduanya tidak boleh
aktif bersamaan: menyalakan Raid saat Asura jalan akan ditolak, dan
sebaliknya.

**Alur satu siklus:**

```
pindai mob (raidFindMob)
  → kejar / terbang ke mob
  → serang saat jarak <= |Height| + 15
  → mob habis
  → berhenti menyerang, turun dan BERDIRI DI TANAH
  → standby 3 detik
  → wave + 1, pindai lagi
  → ulangi sampai wave 10
```

**Parameter** (di tabel `raid`):

| Field | Nilai | Arti |
|---|---|---|
| `waveGap` | 3 | detik standby di tanah |
| `scanInterval` | 0.4 | jeda antar pemindaian mob |
| `maxWave` | 10 | batas wave |
| `tolerance` | 15 | toleransi jarak serang |
| `maxHeightDiff` | 2000 | beda Y maksimum yang masih dianggap target |
| `landDist` | 6 | jarak ke tanah untuk dianggap mendarat |
| `tick` | 1/30 | interval loop |

**Pemilihan target:** `workspace:GetDescendants()`, nama mengandung salah
satu dari 27 kata kunci mob (zombie, skeleton, oni, asura, abyssal, dst.),
`MaxHealth < 1e6` (menolak dummy), beda Y ≤ `maxHeightDiff`, lalu ambil
yang terdekat dalam `Scan Area`.

**Karakter mati:** serangan dihentikan dan hover dilepas, lalu kembali ke
mode standby. Log hanya ditulis sekali per kejadian, bukan 30× per detik.
Loop tetap berjalan sehingga setelah respawn raid lanjut sendiri.

**Jeda tidak menunggu mendarat.** Bila Raycast gagal (arena bertingkat atau
di atas void), jeda 3 detik tetap dimulai. Ini mencegah bug lama: wave tidak
pernah naik dan karakter melayang terus.

**Serangan** memakai jalur yang sama dengan Asura: `tool:Activate()` +
`FireServer` remote + VIM klik. Tidak menyentuh kursor OS.

**STOP darurat** mematikan kedua mesin sekaligus.

---

## 10. Pengaman

- **STOP darurat** — tombol panel dan tombol END.
- **Anti Fall** — angkat karakter bila Y melewati batas.
- **Dodge** — menjauh saat HP karakter di bawah ambang.
- **Teleport** memakai `PivotTo` untuk memindahkan seluruh model, lalu memverifikasi posisi. Bila server menarik balik, dilaporkan gagal.
- **`clearHover`** hanya mengubah `ChangeState` bila `PlatformStand` aktif — mencegah karakter tersentak maju saat bos mati.
- **Reset state penuh** di `ensureLoop` — mencegah sisa state pertarungan sebelumnya saat OFF lalu ON.

---

## 11. Rejoin & State Persisten

The Forge memakai **beberapa place** dalam satu universe: pulau utama
(`74414241680540`), arena raid (`84980181568016`), pulau guild
(`77021753415709`). Setiap perpindahan place mematikan semua script di
executor, terbukti dari log Roblox (`Client:Disconnect` +
`SessionTransitionFSM: Teleported`).

**Mekanisme:** state disimpan ke `forge_state.json`, lalu script
diantrekan lewat `queue_on_teleport` agar dijalankan ulang di sesi baru.

**API yang sudah diverifikasi tersedia di Velocity:**

| API | Status |
|---|---|
| `writefile` / `readfile` / `isfile` / `delfile` | tersedia |
| `queue_on_teleport` / `queueonteleport` | tersedia |
| `request` / `http_request` | tersedia |

**URL hosting (sudah diisi):**

```lua
local persist = {
    url = "https://raw.githubusercontent.com/ceguq/the_forge_v1/main/the_forge_v1.lua",
    file = "forge_state.json",
}
```

Script di-host publik di GitHub, sehingga `queue_on_teleport` bisa memanggil
ulang dirinya di sesi baru. **Bila script diubah di komputer, upload ulang ke
repo** — kalau tidak, versi yang dijalankan setelah pindah place adalah
versi lama.

Tanpa URL (mis. repo dihapus/diprivatkan), `queueRejoin` menolak dan rejoin
tidak terjadi, tetapi semua fitur lain tetap jalan normal.

**Isi file state:**

```
mode=asura|raid|off
tier=4
raidTier=1
raidRetry=true|false
height=10
speed=35
scan=200
place=<PlaceId>
time=<unix>
```

**Kapan disimpan / antrean dipasang:**

| Aksi | Efek |
|---|---|
| **Setiap kali script dijalankan** | `persist.queueRejoin()` — **antrean selalu dipasang**, meski tanpa menyalakan mode |
| Setiap kali script dijalankan | `persist.logBoot()` — catatan boot di `forge_boot.log` |
| Toggle Asura ON | `persist.save("asura")` + antre ulang |
| Toggle Raid ON | `persist.save("raid")` + antre ulang |
| STOP darurat / OFF | `persist.clear()` — tidak dilanjutkan otomatis |

> **Kenapa antrean dipasang saat startup:** versi sebelumnya hanya
> memanggil `queueRejoin` di dalam `arenaStart`/`raidStart`. Kalau pemain
> menjalankan script lalu langsung pindah place tanpa menyalakan mode,
> antrean belum pernah dipasang dan UI tidak muncul di place baru.

**Catatan boot:** `forge_boot.log` menyimpan maksimal 40 baris terakhir,
satu baris per kali script dimuat (`waktu`, `place`, `mode`). Tombol
**CEK BOOT LOG** di Setting → Rejoin menampilkan 5 entri terakhir.

Cara membacanya:

| Temuan | Arti |
|---|---|
| Baris bertambah setelah pindah place | Script benar-benar dijalankan ulang; masalah ada di auto-resume/state |
| Baris **tidak** bertambah | `queue_on_teleport` tidak menjalankan apa pun — masalah di sisi executor |
| Baris bertambah tapi UI tidak muncul | Script jalan, lalu error sebelum UI selesai dibangun |

**Auto-resume saat reload:** setelah script dimuat di place baru, state
dibaca. Bila `mode=raid` atau `mode=asura`, mesin dinyalakan otomatis
setelah karakter siap (maksimal tunggu 30 detik). Pengaturan yang
tersimpan (`tier`, `height`, `speed`, `scan`, `raidRetry`) ikut dipulihkan.

**Kontrol di halaman Setting → Rejoin:** `CEK STATE`, `HAPUS STATE`,
`UJI QUEUE`.

---

## 12. Batasan & Asumsi

- Nama bos mengandung `asura` (tidak peka huruf besar/kecil).
- `MaxHealth` bos antara `5000` dan `1e9` (menolak dummy ber-HP tak hingga).
- Tier Asura valid `1..4`. Log scan pernah menunjukkan Tier 1..13; belum dikonfirmasi untuk script ini.
- Tier Raid `1..15` hanya untuk UI; belum ada pemetaan ke tier game.
- Nama waypoint `Asura's Temple` dan party `Asura's Incarnate`.
- Tool bernama `Weapon` hanya berisi Script, tanpa `RemoteEvent`.
- Kill hanya dihitung bila karakter terbukti jauh dari titik arena (`movedAwayFromArena`) atau mendekat ke portal.

---

## 13. Tombol Pintas

| Tombol | Fungsi |
|---|---|
| `RightShift` | tampil / sembunyikan panel |
| `END` | STOP darurat |

---

## 14. Catatan Pengujian

Diuji memakai harness Lua (fengari) dengan mock Roblox:

- Siklus portal → `CreateParty` → `SetTier` → `Activate` → `ArenaReady`
- Glide bertahap lalu berhenti tepat di target
- Orientasi menunduk tanpa roll pada 72 nilai yaw
- Pemilihan senjata menolak Pickaxe
- Equip tidak berulang (1× untuk 10 panggilan)
- Ayunan tidak menyentuh kursor OS (0 panggilan `mousemoveabs`)
- OFF lalu ON menyerang bos berikutnya
- Kill hanya dihitung setelah kembali ke pulau
- Raid: 15 pilihan tier tersedia di UI
- Raid: mob dibunuh → standby tepat **2,93 detik** (target 3) → wave naik
- Raid: `PlatformStand = false` saat standby (berdiri di tanah)
- Raid: siklus berulang sampai wave 10 lalu berhenti sendiri
- Raid: menyalakan Raid saat Asura jalan **ditolak**; dan sebaliknya
- Raid: STOP darurat mematikan kedua mesin
- Rejoin: state tersimpan & terbaca kembali (`mode`, `tier`, `place`)
- Rejoin: antrean ditolak saat URL kosong, berhasil saat URL diisi
- Rejoin: auto-resume menyalakan Raid dan memulihkan `tier`, `height`,
  `speed`, `scan`, `raidRetry`
- Batas 200 variabel lokal Luau terpenuhi (`load` berhasil)
- File yang di-host di GitHub identik baris-per-baris dengan file lokal

**Belum dapat diuji tanpa Roblox:**

- Apakah VIM benar-benar mengayunkan senjata di game ini
- Apakah `CreateParty` mengembalikan `false` saat cooldown
- Koordinat portal dan jarak pulang yang sebenarnya
- Apakah kata kunci mob di `RAID_KEYWORDS` cocok dengan nama mob raid asli
- Apakah arena raid memakai wave 10 atau jumlah lain
- Apakah `queue_on_teleport` benar-benar menjalankan script setelah
  pindah place di Velocity
