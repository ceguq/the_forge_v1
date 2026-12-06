# Alur Teleport: Tugu → Portal

Dokumen ini hanya membahas **perpindahan posisi**: bagaimana karakter dipindahkan dari tempatnya sekarang ke **Tugu**, lalu ke **depan portal Asura**.

Batasnya jelas: mulai dari karakter di mana pun di pulau utama, sampai karakter berdiri di depan portal. Tidak membahas membuka pintu arena, pertarungan, atau cooldown.

Sumber: `the_forge_v1.lua` (`SCRIPT_V4.2`).

---

## Mengapa Dua Tahap?

Server menolak lompatan jauh secara langsung. Karena itu rutenya dipisah:

```
posisi sekarang
      │
      │  RequestTeleport("Asura's Temple")   ← jalur resmi server
      ▼
    Tugu  (144.4, 126.7, 145.7)
      │
      │  CFrame langsung
      ▼
   Portal  (90.762, 128.2, 226.069)
```

Tugu adalah titik antara yang **sah** menurut server. Dari Tugu, jarak ke portal hanya puluhan studs, sehingga lompatan CFrame diterima.

Urutan ini ada di `gotoPortal()` (2347). Semua langkah di bawah berasal dari fungsi itu.

---

## Konstanta

| Nama | Nilai | Baris |
|---|---|---|
| Tugu | `Vector3.new(144.4, 126.7, 145.7)` | 2393 |
| Portal | `Vector3.new(90.762, 128.2, 226.069)` | 1648 |
| Toleransi dekat portal | `50` studs | 2280 |
| Nama waypoint | `"Asura's Temple"` | 2364 |
| Batas tunggu teleport | `10` detik | 2370 |
| Ambang "berpindah" | `50` studs | 2374 |

Jarak Tugu ke Portal:

```
dx = 90.762 - 144.4   = -53.638
dy = 128.2  - 126.7   =   1.5
dz = 226.069 - 145.7  =  80.369

jarak = sqrt(53.638² + 1.5² + 80.369²) ≈ 96.6 studs
```

Jadi lompatan kedua sekitar **97 studs** — cukup dekat untuk CFrame, cukup jauh sehingga tidak bisa langsung dari spawn.

---

## Langkah 0 — Cek apakah sudah di portal

```lua
local root = getRoot()
if not root then return false end

if distanceToPortal(root) <= PORTAL_TOLERANCE then
	return true
end
```

`distanceToPortal` (2256):

```lua
local function distanceToPortal(root)
	if not root then return math.huge end
	return (root.Position - PORTAL_POS).Magnitude
end
```

Bila sudah dalam 50 studs, seluruh rute dilewati.

---

## Langkah 1 — Cari remote teleport

`findTeleportRemote()` (2285) menyisir `ReplicatedStorage`:

```lua
for _, obj in ipairs(RS:GetDescendants()) do
	if obj.Name == "RequestTeleport"
		and (obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction")) then
		candidates[#candidates + 1] = obj
	end
end
```

Lalu memilih yang berada di dalam folder bernama `Services` atau `Service`:

```lua
for _, c in ipairs(candidates) do
	local par = c.Parent
	while par and par ~= RS do
		if par.Name == "Services" or par.Name == "Service" then
			cachedTeleportRemote = c
			return c
		end
		par = par.Parent
	end
end
```

Alasan memilih yang di dalam `Services`: struktur Knit menempatkan semua remote di sana, sehingga kandidat itulah yang benar bila ada remote bernama sama di tempat lain.

Cache dipakai, tetapi **divalidasi** setiap panggilan:

```lua
if cachedTeleportRemote and cachedTeleportRemote.Parent then
	return cachedTeleportRemote
end
```

Penting karena Knit membuat ulang folder Service saat respawn, sehingga objek lama bisa hilang.

Path yang terlihat di log lama:

```
ReplicatedStorage.Shared.Packages.Knit.Services.WaypointService.RF.RequestTeleport
```

---

## Langkah 2 — Minta teleport ke Tugu

```lua
if tpRemote then
	setStatus("Minta teleport ke Tugu...")
	logForge("Portal: remote " .. tpRemote:GetFullName())
	pcall(function()
		if tpRemote:IsA("RemoteFunction") then
			tpRemote:InvokeServer("Asura's Temple")
		else
			tpRemote:FireServer("Asura's Temple")
		end
	end)
```

Argumennya **nama waypoint**, bukan koordinat: `"Asura's Temple"`. Server yang menentukan koordinat Tugu.

Tipe remote diperiksa: `RemoteFunction` memakai `InvokeServer`, `RemoteEvent` memakai `FireServer`.

---

## Langkah 3 — Tunggu perpindahan (maks 10 detik)

```lua
local deadline = os.clock() + 10
while os.clock() < deadline do
	if not RUNNING or engineToken ~= token then return false end
	local cur = getRoot()
	if cur and (cur.Position - startPos).Magnitude > 50 then
		arrived = true
		break
	end
	task.wait(0.1)
end
```

Yang dipantau adalah **selisih posisi dari titik awal**, bukan nilai balik remote.

| Kondisi | Arti |
|---|---|
| posisi bergeser > 50 studs | teleport diterima server |
| posisi tidak berubah 10 detik | teleport ditolak atau remote tidak berefek |

Pemeriksaan `RUNNING` dan `token` di dalam loop memungkinkan STOP darurat menghentikan penantian seketika.

---

## Langkah 4 — Bila tidak berpindah

### 4.1 Deteksi combat

```lua
local function isLikelyInCombat()
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return false end
	if char:FindFirstChildOfClass("Tool") then return true end
	local root = getRoot()
	if root then
		local b = findBoss(root.Position, 120)
		if b then
			local h = bossHum(b)
			if h and h.Health > 0 then return true end
		end
	end
	return false
end
```

Dua penanda: senjata terhunus, atau ada bos hidup dalam radius 120 studs.

### 4.2 Cabang combat

```lua
if isLikelyInCombat() then
	unequipWeapon()
	setStatus("Teleport ditolak (combat), menurunkan senjata...")
	logForge("Portal: teleport ditolak, senjata diturunkan")
	task.wait(3)
	return false
end
```

`unequipWeapon()` (2323):

```lua
local hum = char and char:FindFirstChildOfClass("Humanoid")
if hum then pcall(function() hum:UnequipTools() end) end
```

Fungsi **tidak** mencoba lagi dalam panggilan yang sama. Ia mengembalikan `false`, sehingga `fullCycle` menunggu 3 detik lalu mengulang rute dari awal. Pada percobaan kedua, senjata sudah turun sehingga teleport bisa diterima.

### 4.3 Cabang non-combat — paksa ke Tugu

```lua
logForge("Portal: teleport tidak terdeteksi, fallback CFrame Tugu")
teleportTo(Vector3.new(144.4, 126.7, 145.7))
```

Ini jalur cadangan bila remote tidak ada atau tidak berefek tetapi karakter tidak sedang combat.

---

## Langkah 5 — Lompat dari Tugu ke Portal

```lua
task.wait(0.3)
if not RUNNING or engineToken ~= token then return false end

setStatus("Menuju portal...")
teleportTo(PORTAL_POS)
task.wait(0.4)
```

Jeda 0,3 detik setelah tahap Tugu memberi waktu server menyelesaikan posisi sebelum CFrame berikutnya.

---

## Cara `teleportTo()` Memindahkan Karakter

Fungsi ini (2213) dipakai dua kali: ke Tugu dan ke Portal.

### 5.1 Cara utama — `PivotTo`

```lua
local ok = pcall(function() char:PivotTo(CFrame.new(pos)) end)
```

`PivotTo` memindahkan **seluruh model** sekaligus: root, torso, kepala, lengan, dan tool yang dipegang.

Versi lama hanya mengubah `HumanoidRootPart.CFrame`. Untuk lompatan 97 studs, bagian tubuh lain tertinggal dan sambungan `Motor6D` merentang, sehingga karakter tampak terbelah atau hilang. Itu sebabnya `PivotTo` dipakai.

### 5.2 Cadangan — anchor root

```lua
if not ok then
	pcall(function() root.Anchored = true end)
	ok = pcall(function() root.CFrame = CFrame.new(pos) end)
	task.wait(0.05)
	pcall(function() root.Anchored = false end)
end
```

Hanya dipakai bila `PivotTo` tidak tersedia atau gagal.

### 5.3 Hentikan gerak

```lua
root.AssemblyLinearVelocity = Vector3.zero
root.AssemblyAngularVelocity = Vector3.zero
```

Tanpa ini, kecepatan lama membuat karakter meluncur setelah dipindahkan.

### 5.4 Verifikasi

```lua
task.wait(0.05)
local check = char:FindFirstChild("HumanoidRootPart")
if not check then
	logForge("Teleport: karakter hilang setelah pindah (root nil)")
	return false
end
local delta = (check.Position - pos).Magnitude
if delta > 50 then
	logForge(string.format("Teleport: ditolak/tertarik balik, selisih %.0f studs", delta))
	return false
end
return true
```

Dua pemeriksaan: karakter masih utuh, dan benar-benar berada di tujuan. Selisih > 50 studs berarti server menarik karakter balik — anti-cheat atau combat.

---

## Langkah 6 — Verifikasi akhir

```lua
local final = getRoot()
if final and distanceToPortal(final) > PORTAL_TOLERANCE then
	local dist = distanceToPortal(final)
	logForge(string.format("Portal: terlempar ke spawn, %.0f studs", dist))
	setStatus(string.format("Terlempar ke spawn (%.0f), ulang rute...", dist))
	return false
end
return true
```

Bahkan setelah `teleportTo` mengembalikan `true`, posisi dicek sekali lagi terhadap portal. Bila karakter ternyata terlempar ke spawn, rute diulang.

---

## Nilai Balik `gotoPortal`

| Nilai | Arti | Akibat di `fullCycle` |
|---|---|---|
| `true` | karakter di depan portal | lanjut buka pintu arena |
| `false` | gagal / combat / terlempar | tunggu 3 detik, ulangi rute |
| `false` (token berubah) | engine dihentikan | loop berhenti |

---

## Diagram

```
            ┌─────────────────────────────┐
            │ karakter di pulau utama     │
            └──────────────┬──────────────┘
                           ▼
              jarak ke portal <= 50 ?
                    ├─ ya ──────────────┐
                    │ tidak             │
                    ▼                   │
        cari RequestTeleport            │
                    │                   │
                    ▼                   │
        InvokeServer("Asura's Temple")  │
                    │                   │
                    ▼                   │
        tunggu 10 dtk, bergeser > 50 ?  │
             ├─ ya ─────────────────────┤
             │ tidak                  │
             ▼                        │
        sedang combat ?               │
          ├─ ya → unequip, 3 dtk, gagal
          └─ tidak → CFrame ke Tugu ──┤
                                      │
                                      ▼
                          teleportTo(PORTAL_POS)
                                      │
                          jarak ke portal <= 50 ?
                             ├─ tidak → gagal, ulangi
                             └─ ya → gotoPortal = true
```

---

## Penanda di Log

| Baris | Arti |
|---|---|
| `Portal: remote ReplicatedStorage...RequestTeleport` | remote ditemukan, memakai jalur resmi |
| `Portal: teleport ditolak, senjata diturunkan` | combat menghalangi |
| `Portal: teleport tidak terdeteksi, fallback CFrame Tugu` | jalur cadangan ke Tugu |
| `Portal: RequestTeleport tidak ditemukan, CFrame langsung` | remote tidak ada sama sekali |
| `Teleport: gagal memindahkan karakter` | `PivotTo` dan anchor sama-sama gagal |
| `Teleport: karakter hilang setelah pindah (root nil)` | model rusak setelah dipindah |
| `Teleport: ditolak/tertarik balik, selisih N studs` | anti-cheat menarik karakter kembali |
| `Portal: terlempar ke spawn, N studs` | berhasil pindah tapi bukan ke portal |

Contoh urutan berhasil dari log lama:

```
13:47:57  Portal: remote ReplicatedStorage.Shared.Packages.Knit.Services.WaypointService.RF.RequestTeleport
13:48:03  Arena: CreateParty ditolak (false)
```

Pada sesi itu teleport ke Tugu berhasil — log tidak memuat baris fallback maupun penolakan.

---

## Hal yang Perlu Diperhatikan

**Pertama**, Tugu bukan tujuan akhir. Ia hanya titik antara yang diterima server. Bila `PORTAL_POS` berubah di pembaruan game, angka Tugu juga perlu disesuaikan, karena keduanya berpasangan.

**Kedua**, `PORTAL_TOLERANCE = 50` adalah nilai pilihan, bukan hasil pengukuran. Bila portal berada di lantai berbeda dari Tugu, jarak 97 studs itu sebagian vertikal, dan toleransi 50 bisa terlalu ketat.

**Ketiga**, bila remote tidak ditemukan sama sekali, rute tetap dijalankan lewat CFrame langsung ke Tugu. Ini bisa ditolak server bila anti-cheat ketat — tetapi pada sesi yang tercatat di log, jalur remote yang dipakai.

---

## Asumsi yang Belum Terverifikasi

| Asumsi | Sumber |
|---|---|
| `RequestTeleport` menerima `"Asura's Temple"` | `orvix.lua`, terlihat di log |
| Koordinat Tugu `(144.4, 126.7, 145.7)` | diwarisi dari `orvix.lua` |
| Koordinat Portal `(90.762, 128.2, 226.069)` | diwarisi dari `orvix.lua` |
| Server menerima `PivotTo` untuk lompatan ±97 studs | diuji di mock, belum diukur di game |
| Ambang 50 studs untuk "berpindah" dan "dekat portal" | nilai pilihan |
