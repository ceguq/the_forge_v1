# Alur Portal → Masuk Arena (Asura)

Dokumen ini hanya membahas **satu potongan alur**: dari kondisi *karakter sudah dipindahkan ke dekat portal* sampai *berhasil masuk arena*.

Tidak membahas pertarungan, wave, retry, atau cooldown menit.

Sumber: `the_forge_v1.lua` (`SCRIPT_V4.2`).

---

## Ringkasan Tiga Fase

| Fase | Fungsi | Baris |
|---|---|---|
| `KE_PORTAL` | `gotoPortal()` — minta teleport ke Tugu, lalu ke portal | 2347 |
| `BUKA_UI` | `enterArena()` — CreateParty → SetTier → Activate → ArenaReady | 2422 |
| `TUNGGU_TELEPORT` | tunggu 3 detik, lalu serahkan ke `fightLoop` | 2878 |

Dipanggil dari `fullCycle` (2825):

```lua
setPhase("KE_PORTAL")
if not gotoPortal(token) then
    setStatus("Gagal mencapai portal, ulangi...")
    task.wait(3)
else
    setPhase("BUKA_UI")
    local result = enterArena(token)
    ...
```

---

## Konstanta

| Nama | Nilai | Baris | Arti |
|---|---|---|---|
| `PORTAL_POS` | `Vector3.new(90.762, 128.2, 226.069)` | 1648 | titik portal di pulau |
| `PORTAL_TOLERANCE` | `50` | 2280 | jarak (studs) yang dianggap "sudah di portal" |
| CFrame Tugu | `Vector3.new(144.4, 126.7, 145.7)` | 2393 | titik cadangan bila remote gagal |
| Nama waypoint | `"Asura's Temple"` | 2364/2366 | argumen `RequestTeleport` |
| Nama party | `"Asura's Incarnate"` | 2454 | argumen `CreateParty` |

Titik acuan portal dipakai oleh `distanceToPortal()` (2256):

```lua
local function distanceToPortal(root)
	if not root then return math.huge end
	return (root.Position - PORTAL_POS).Magnitude
end
```

---

## Fase 1 — `gotoPortal()`

### 1.1 Cek apakah sudah di portal

```lua
if distanceToPortal(root) <= PORTAL_TOLERANCE then
	return true
end
```

Bila karakter sudah dalam 50 studs dari `PORTAL_POS`, fase ini selesai langsung tanpa teleport.

### 1.2 Cari remote teleport

`findTeleportRemote()` (2285) menyisir `ReplicatedStorage` untuk objek bernama **`RequestTeleport`** bertipe `RemoteEvent` atau `RemoteFunction`.

Prioritas: yang berada di dalam folder bernama `Services` atau `Service` (struktur Knit). Kalau tidak ada, kandidat pertama dipakai.

Hasilnya di-cache, tetapi **divalidasi ulang** setiap kali:

```lua
if cachedTeleportRemote and cachedTeleportRemote.Parent then
	return cachedTeleportRemote
end
```

Cache diperlukan karena Knit membuat ulang folder Service saat respawn.

### 1.3 Kirim permintaan teleport

```lua
if tpRemote:IsA("RemoteFunction") then
	tpRemote:InvokeServer("Asura's Temple")
else
	tpRemote:FireServer("Asura's Temple")
end
```

Argumennya nama waypoint: **`"Asura's Temple"`**.

### 1.4 Tunggu perpindahan (maks 10 detik)

```lua
local deadline = os.clock() + 10
while os.clock() < deadline do
	local cur = getRoot()
	if cur and (cur.Position - startPos).Magnitude > 50 then
		arrived = true
		break
	end
	task.wait(0.1)
end
```

Yang dipantau adalah **selisih posisi**, bukan apakah remote mengembalikan nilai. Berpindah lebih dari 50 studs = teleport berhasil.

### 1.5 Kalau tidak berpindah

Ada dua kemungkinan yang dibedakan oleh `isLikelyInCombat()` (2331):

```lua
local function isLikelyInCombat()
	if char:FindFirstChildOfClass("Tool") then return true end
	-- atau ada bos hidup dalam radius 120
end
```

| Kondisi | Tindakan |
|---|---|
| Sedang combat | `unequipWeapon()`, tunggu 3 detik, `return false` (ulangi nanti) |
| Bukan combat | paksa CFrame ke Tugu `(144.4, 126.7, 145.7)` |

Alasan cabang combat: senjata masih terhunus membuat server menolak teleport terus-menerus. Menurunkannya dulu adalah syarat agar percobaan berikutnya bisa berhasil.

### 1.6 Pindah ke portal & verifikasi

```lua
teleportTo(PORTAL_POS)
task.wait(0.4)

local final = getRoot()
if final and distanceToPortal(final) > PORTAL_TOLERANCE then
	logForge(string.format("Portal: terlempar ke spawn, %.0f studs", dist))
	return false
end
return true
```

Bila setelah dipindahkan karakter justru berada jauh dari portal (terlempar ke spawn), fase dianggap gagal dan `fullCycle` akan mengulang.

### Ringkasan nilai balik `gotoPortal`

| Nilai | Arti | Akibat |
|---|---|---|
| `true` | karakter berada di portal | lanjut ke `BUKA_UI` |
| `false` | gagal / terlempar / combat | tunggu 3 detik, ulangi rute |
| `false` (token berubah) | engine dihentikan | loop berhenti |

---

## Fase 2 — `enterArena()`

Nilai balik: `"ok"` · `"cooldown"` · `"retry"` · `"config"` · `"aborted"`.

### 2.1 Sinkronisasi 1,5 detik

```lua
setStatus("Sinkronisasi 1.5s...")
task.wait(1.5)
if not RUNNING or engineToken ~= token then return "aborted" end
```

Jeda ini memberi waktu server menyelesaikan proses teleport sebelum pintu arena diketuk.

### 2.2 Pastikan masih di portal

```lua
if root and distanceToPortal(root) > PORTAL_TOLERANCE then
	return "retry"
end
```

Kalau sudah terlempar jauh, jangan buka pintu — ulangi rute.

### 2.3 Cari `PartyService.RF`

Path lengkap:

```
ReplicatedStorage.Shared.Packages.Knit.Services.PartyService.RF
```

```lua
local shared = RS:FindFirstChild("Shared")
local packages = shared and shared:FindFirstChild("Packages")
local knit = packages and knit:FindFirstChild("Knit")
local services = knit and knit:FindFirstChild("Services")
local partyService = services and services:FindFirstChild("PartyService")
local RF = partyService and partyService:FindFirstChild("RF")
```

Kalau tidak ketemu → `"config"` (bukan cooldown). Ini penting: `"config"` berarti Knit belum siap, sehingga `fullCycle` menunggu 3 detik lalu mengulang, bukan menunggu 10 menit.

### 2.4 `CreateParty` — penentu cooldown

```lua
local ok, resp = pcall(function()
	return createRemote:InvokeServer("Asura's Incarnate")
end)
if ok then
	response = resp
	if resp == true then success = true end
end
```

Dipanggil di dalam `task.spawn` dengan batas tunggu **5 detik**, agar engine tidak macet bila server tidak membalas.

| Nilai balik | Arti |
|---|---|
| `true` | pintu terbuka, lanjut |
| `false` / `nil` | dianggap **cooldown** |

```lua
if not success then
	logForge("Arena: CreateParty ditolak (" .. tostring(response) .. ")")
	return "cooldown"
end
```

### 2.5 `SetTier` — dikirim bertahap

```lua
local tier = math.clamp(math.floor(cfg.tier or 4), 1, 4)
logForge("Arena: pilih tier " .. tier)
local setTierRemote = RF:FindFirstChild("SetTier")
if setTierRemote then
	for t = 1, tier do
		pcall(function() setTierRemote:InvokeServer(t) end)
		task.wait(0.2)
	end
end
```

Remote dipanggil **berulang dari 1 sampai tier**, bukan sekali dengan nilai akhir:

| Tier dipilih | Panggilan |
|---|---|
| 1 | `SetTier(1)` |
| 2 | `SetTier(1)`, `SetTier(2)` |
| 3 | `SetTier(1)`, `SetTier(2)`, `SetTier(3)` |
| 4 | `SetTier(1)` … `SetTier(4)` |

Jarak antar panggilan 0,2 detik. Total untuk Tier 4 sekitar 0,8 detik.

Nilai `tier` berasal dari pengaturan **Combat → Asura → Difficulty** (`cfg.tier`, default 4).

### 2.6 `Activate`

```lua
local activateRemote = RF:FindFirstChild("Activate")
if activateRemote then
	pcall(function() activateRemote:InvokeServer() end)
end
task.wait(1)
```

Tanpa argumen. Ini yang benar-benar memulai proses masuk arena.

### 2.7 `ArenaReady` dengan UUID

```lua
local bossService = services and services:FindFirstChild("BossSpawnService")
local bossRE = bossService and bossService:FindFirstChild("RE")
local arenaReady = bossRE and bossRE:FindFirstChild("ArenaReady")
if arenaReady then
	pcall(function() arenaReady:FireServer(generateUUID()) end)
end
```

Path:

```
ReplicatedStorage.Shared.Packages.Knit.Services.BossSpawnService.RE.ArenaReady
```

Ini `RemoteEvent` (bukan RemoteFunction), jadi memakai `FireServer`. Argumennya UUID acak yang dibuat `generateUUID()` (2315) dengan format `xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx`.

ArenaReady memberi tahu server bahwa client siap menerima spawn bos.

### 2.8 Selesai

```lua
return "ok"
```

---

## Fase 3 — `TUNGGU_TELEPORT`

Setelah `enterArena` mengembalikan `"ok"`:

```lua
setPhase("TUNGGU_TELEPORT")
logForge("Masuk arena, menunggu teleport sistem")
task.wait(3)
```

Server memindahkan karakter ke arena. Jeda 3 detik memberi waktu perpindahan selesai sebelum pencarian bos dimulai.

Setelah itu alur diserahkan ke `fightLoop` — di luar lingkup dokumen ini.

---

## Tabel Keputusan `fullCycle`

| Hasil `enterArena` | Tindakan |
|---|---|
| `"ok"` | tunggu 3 detik → tarung |
| `"cooldown"` | tunggu menit kelipatan 10 (`waitCooldown`, 2517) |
| `"retry"` | tunggu 1 detik → ulangi rute dari portal |
| `"config"` | tunggu 3 detik → ulangi (PartyService belum siap) |
| `"aborted"` | loop berhenti |

---

## Catatan Cooldown

`CreateParty` yang mengembalikan `false` dianggap cooldown.

Perhitungan cooldown (`cooldownRemaining`, 2510):

```lua
local m = tonumber(os.date("%M", now)) or 0
local s = tonumber(os.date("%S", now)) or 0
return (600 - ((m % 10) * 60 + s)) % 600
```

Artinya **reset tiap menit kelipatan 10** menurut jam dunia, bukan 600 detik sejak kill.

`waitCooldown` (2517) memeriksa bos tiap detik; bila bos sudah terlihat, cooldown dibatalkan:

```lua
if root and findBoss(root.Position, cfg.scanRadius) then
	logForge("Cooldown dibatalkan: bos sudah terlihat")
	return
end
```

---

## Penanda di Log

Semua dicetak lewat `logForge`, dan juga ditulis ke `forge_debug.log`.

| Baris log | Arti |
|---|---|
| `Portal: remote ReplicatedStorage...RequestTeleport` | remote teleport ditemukan |
| `Portal: RequestTeleport tidak ditemukan, CFrame langsung` | jalur cadangan dipakai |
| `Portal: teleport ditolak, senjata diturunkan` | combat menghalangi teleport |
| `Portal: terlempar ke spawn, N studs` | pindah tapi bukan ke portal |
| `Arena: PartyService.RF tidak ditemukan` | Knit belum siap (`config`) |
| `Arena: CreateParty ditolak (false)` | cooldown |
| `Arena: terlempar setelah CreateParty` | `retry` |
| `Arena: pilih tier N` | SetTier akan dikirim |
| `Masuk arena, menunggu teleport sistem` | `"ok"`, menunggu 3 detik |

Contoh urutan berhasil dari log lama:

```
13:47:57  Portal: remote ReplicatedStorage.Shared.Packages.Knit.Services.WaypointService.RF.RequestTeleport
13:50:03  Arena: pilih tier 4
13:50:06  Masuk arena, menunggu teleport sistem
13:50:10  Boss terdeteksi: Asura's Incarnate61 (MaxHealth 200000)
```

Contoh jalur cooldown:

```
13:48:03  Arena: CreateParty ditolak (false)
13:48:03  Bos cooldown, menunggu menit kelipatan 10
```

---

## Diagram

```
karakter di dekat portal
        │
        ▼
  distanceToPortal <= 50 ?
        │ ya → gotoPortal = true
        │ tidak
        ▼
  RequestTeleport("Asura's Temple")
        │
        │ tunggu 10 dtk, posisi bergeser > 50 ?
        ├─ ya ──────────────┐
        └─ tidak            │
             ├─ combat → unequip, 3 dtk, gagal
             └─ bukan → CFrame Tugu
                        │
                        ▼
              teleportTo(PORTAL_POS)
                        │
              masih dalam 50 studs ?
                 ├─ tidak → gagal, ulangi
                 └─ ya
                        ▼
            ── enterArena ──
                        │
                  tunggu 1,5 dtk
                        │
              CreateParty("Asura's Incarnate")
                        │
                   true ? ── false → cooldown
                        │
                 SetTier 1..N (0,2 dtk)
                        │
                    Activate()
                        │
                  tunggu 1 dtk
                        │
              ArenaReady(uuid) : FireServer
                        │
                     "ok"
                        ▼
              tunggu 3 dtk → fightLoop
```

---

## Asumsi yang Belum Terverifikasi

| Asumsi | Status |
|---|---|
| `RequestTeleport` menerima `"Asura's Temple"` | dari `orvix.lua`, pernah terlihat di log |
| `CreateParty` mengembalikan `true`/`false` | terlihat di log (`ditolak (false)`) |
| `SetTier` dipanggil bertahap 1..N | dari `orvix.lua`, belum diuji ulang |
| `ArenaReady` butuh UUID | dari `orvix.lua` |
| `PORTAL_POS` `(90.762, 128.2, 226.069)` | diwarisi dari `orvix.lua`, belum diukur ulang |
| `PORTAL_TOLERANCE = 50` | nilai pilihan, bukan hasil pengukuran |
