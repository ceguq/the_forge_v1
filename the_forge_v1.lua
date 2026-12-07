--[[
	Auto The Forge | Orvix
	Satu script, 100% lewat kode. Jalankan lewat executor.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local okG, g = pcall(function() return getgenv() end)
local genv = (okG and g) or _G

-- ------------------------------------------------------------
-- PENJAGA RE-ENTRY (WAJIB)
-- ------------------------------------------------------------
-- Bug fatal yang pernah terjadi: script memanggil queue_on_teleport setiap
-- kali dimuat. Executor (Velocity) menjalankan antrean itu, script dimuat
-- lagi, memasang antrean lagi, dan seterusnya. Hasilnya puluhan eksekusi
-- dalam satu detik yang membuat server memutus koneksi (Error Code 256).
--
-- Log bukti: 52x "Raid dimulai" dan 47x "Rejoin: melanjutkan mode Raid"
-- dalam waktu 03:05:57 yang sama.
--
-- Penjaga ini mencatat Place ID + waktu boot terakhir. Bila script dimuat
-- ulang untuk place yang SAMA dalam jendela singkat, eksekusi kedua dan
-- seterusnya dibatalkan sebelum menyentuh apa pun.
--
-- Penanda disimpan di genv sehingga bertahan antar-eksekusi dalam satu
-- sesi, tetapi otomatis hilang saat Roblox/executor restart.
local BOOT_GUARD_WINDOW = 5 -- detik

do
	local placeId = tostring(game.PlaceId)
	local now = os.clock()
	local guard = genv.__forgeBootGuard

	-- Izinkan pengguna memaksa eksekusi (mis. menekan Execute lagi).
	local forced = genv.__forgeForceBoot == true
	genv.__forgeForceBoot = nil

	-- Anggap "boot ganda" hanya bila place sama DAN masih dalam jendela.
	if not forced and type(guard) == "table" and guard.place == placeId
		and type(guard.at) == "number" and (now - guard.at) < BOOT_GUARD_WINDOW then
		warn("[Orvix] Boot ganda terdeteksi untuk place " .. placeId
			.. " (" .. string.format("%.1f", now - guard.at) .. "s lalu). Dibatalkan."
			.. " Set getgenv().__forgeForceBoot = true untuk memaksa.")
		return
	end

	genv.__forgeBootGuard = { place = placeId, at = now }
end

-- Bersihkan instance lama (koneksi lama diputus lewat __OrvixUnload)
pcall(function()
	if genv.__OrvixUnload then genv.__OrvixUnload() end
end)

local function candidateParents()
	local list = {}
	if gethui then
		local ok, h = pcall(gethui)
		if ok and h then list[#list + 1] = h end
	end
	local ok, cg = pcall(function() return game:GetService("CoreGui") end)
	if ok and cg then list[#list + 1] = cg end
	local pg = LocalPlayer and (LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5))
	if pg then list[#list + 1] = pg end
	return list
end

for _, p in ipairs(candidateParents()) do
	pcall(function()
		local old = p:FindFirstChild("OrvixUI")
		if old then old:Destroy() end
	end)
end

-- ===== KONEKSI, PALET, HELPER =====
local conns = {}
local function track(c) conns[#conns + 1] = c return c end

local C = {
	bg     = Color3.fromRGB(11, 12, 14),
	panel  = Color3.fromRGB(16, 18, 20),
	card   = Color3.fromRGB(26, 28, 31),
	hover  = Color3.fromRGB(33, 36, 40),
	line   = Color3.fromRGB(42, 45, 49),
	ink    = Color3.fromRGB(242, 242, 240),
	muted  = Color3.fromRGB(138, 141, 146),
	accent = Color3.fromRGB(43, 179, 238),
	danger = Color3.fromRGB(239, 68, 68),
}

local function new(class, props, children)
	local o = Instance.new(class)
	if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
	if o:IsA("GuiButton") then o.AutoButtonColor = false end
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then parent = v else o[k] = v end
	end
	for _, ch in ipairs(children or {}) do ch.Parent = o end
	if parent then o.Parent = parent end
	return o
end

local function corner(parent, r)
	return new("UICorner", {CornerRadius = UDim.new(0, r), Parent = parent})
end

local function stroke(parent, color, thickness)
	return new("UIStroke", {
		Color = color or C.line,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

local function label(parent, text, size, color, bold, props)
	local p = {
		Parent = parent,
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size or 13,
		TextColor3 = color or C.ink,
		Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	}
	for k, v in pairs(props or {}) do p[k] = v end
	return new("TextLabel", p)
end

local function tween(o, props, t)
	local tw = TweenService:Create(o, TweenInfo.new(t or 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function hover(btn, target, normal, over)
	track(btn.MouseEnter:Connect(function() tween(target, {BackgroundColor3 = over}, 0.1) end))
	track(btn.MouseLeave:Connect(function() tween(target, {BackgroundColor3 = normal}, 0.1) end))
end

-- ===== KONFIGURASI RUNTIME =====
-- Nilai awal harus sama dengan default kontrol di halaman Combat, karena
-- set() memanggil ACTIONS saat UI dibangun.
local cfg = {
	scanRadius = 200,
	tier = 4,
	-- Dodge: menjauh saat HP karakter rendah.
	dodge = false,
	dodgeHp = 25,      -- persen HP karakter
	dodgeDist = 40,    -- studs menjauh
	-- Anti fall: angkat karakter bila jatuh melewati batas.
	antiFall = true,
	fallLimit = 100,   -- Y di bawah -nilai ini dianggap jatuh
	fallLift = 50,     -- Y tujuan setelah diangkat
	-- Melayang menghampiri bos (bukan teleport instan).
	glide = true,
	glideHeight = 10,
	glideSpeed = 35,
	engageRange = 14,
	faceDown = true,
	-- Senjata & ayunan otomatis.
	autoWeapon = true,
	-- Nyalakan mesin otomatis berdasarkan PLACE, bukan sembarang tempat.
	-- Place 84980181568016 = arena raid. Di pulau utama tidak dinyalakan
	-- apa pun, supaya tidak salah tempat.
	autoResume = true,
	-- Place ID arena raid (dari log Roblox).
	raidPlaceId = "84980181568016",
	-- Antrekan ulang script setiap teleport (queue_on_teleport).
	-- Bila OFF, kamu harus menjalankan script manual setelah pindah place.
	rejoinOnTeleport = true,
	autoSwing = true,
	swingDelay = 0.35,
	-- Raid: hanya UI untuk sekarang, belum ada logika.
	raid = false,
	raidTier = 1,
	raidRetry = false,
	-- Mode raid. false = Raid Biasa (scan/bunuh/retry saja),
	-- true = Auto Raid (siklus tiket + farm Asura + masuk arena).
	-- UI belum memakai ini; mesin menyusul.
	autoRaid = false,
	-- Target tiket untuk Auto Raid.
	targetTiket = 7,
	-- RIWAYAT TIKET LINTAS PLACE
	--
	-- Stash hanya bisa dibaca di pulau utama. Begitu masuk arena raid,
	-- menu inventory tidak tersedia sehingga tiket tidak bisa dipindai.
	--
	-- Karena itu angka terakhir yang terbaca SAH di pulau dibawa masuk:
	--   tiketIsland : jumlah tiket saat terakhir terbaca di pulau
	--   tiketUsed   : berapa kali tiket terpakai sejak pembacaan itu
	--
	-- Nilai "sekarang" di arena = tiketIsland - tiketUsed. Tidak ada
	-- pemindaian Stash di arena; pengurangan dilakukan dari kejadian yang
	-- benar-benar memakai tiket (Activate sukses dan retry diterima).
	--
	-- Disimpan ke state karena teleport memuat ulang script.
	tiketIsland = nil,
	tiketUsed = 0,
	tiketIslandAt = 0,
	-- Umur riwayat (os.time saat terbaca sah). Dipakai untuk mencegah
	-- script memakai angka lama terus-menerus: riwayat yang terlalu tua
	-- dianggap tidak layak, sehingga Auto Raid tidak "stuck" di nilai
	-- tiket dari putaran sebelumnya.
	tiketAt = 0,
	-- Jeda sebelum entry ulang setelah mati atau setelah menang wave 10.
	--
	-- Jeda sebelum menekan retry, dihitung sejak layar hasil MUNCUL.
	--
	-- Di game, layar hasil menampilkan reward satu per satu dengan jeda.
	-- Bila retry ditekan terlalu cepat, layar langsung tertutup dan item
	-- yang belum tampil bisa hilang. Karena itu kita beri waktu agar
	-- animasi reward selesai dulu.
	--
	-- Ini jeda minimum; kalau tombol Retry belum bisa ditekan pada detik
	-- itu, script menunggu sampai tombolnya siap.
	retryDelay = 8,
	-- Batas total waktu mencoba entry setelah layar muncul (detik).
	retryWindow = 25,

	-- ---------- SELL ----------
	-- UI dulu; mesin penjualan belum dipasang.
	sellEnabled = false,
	-- 1 = Batu Rune (satu-satunya kategori untuk sekarang).
	sellCategory = 1,
	-- Nama rune yang dipilih di dropdown. Kosong = belum dipilih.
	sellRune = "",
	-- Isi dropdown, diisi dari Stash saat pengguna menekan MUAT.
	sellRunes = {},
}

-- Pilihan tier Asura di gate. UI menampilkan nomor, engine memakai angkanya.
local TIERS = {"Tier 1", "Tier 2", "Tier 3", "Tier 4"}

-- Pilihan tier Raid 1..15. Belum ada logika: isinya hanya UI.
local RAID_TIERS = {}
for i = 1, 15 do RAID_TIERS[i] = "Tier " .. i end

-- Deklarasi maju: ACTIONS dibuat sebelum mesin arena didefinisikan.
local arenaStart, arenaStop
local raidStart, raidStop
local setStatusText = function() end
local setStateText = function() end
local setKillText = function() end
local setLogText = function() end
local setModeText = function() end
local setTiketText = function() end
-- Sell: kategori & penerap visibilitas baris rune. Dideklarasikan maju
-- karena ACTIONS (dibuat sebelum UI) memanggilnya.
local SELL_CATEGORIES = {"Batu Rune"}
local applySellCategory = function() end
-- Tabel `raid` didefinisikan jauh di bawah (mesin raid), sedangkan tombol
-- Sell di halaman Combat sudah membutuhkannya saat diklik. Tanpa
-- deklarasi maju ini, callback melihat `raid` sebagai nil:
--   attempt to index a nil value (global 'raid')
local raid = nil
local asuraToggleRef
local raidToggleRef
local setStatus = function() end
local logForge = function() end
local setPage = function() end

-- ------------------------------------------------------------
-- REJOIN & STATE PERSISTEN
-- ------------------------------------------------------------
-- The Forge memakai beberapa place: pulau utama, arena raid, pulau guild.
-- Setiap pindah place, SEMUA script di executor mati. Agar UI dan mesin
-- muncul lagi sendiri, state disimpan ke file lalu script diantrekan
-- untuk dijalankan ulang lewat queue_on_teleport.
--
-- Velocity mendukung writefile, readfile, isfile, delfile,
-- queue_on_teleport, queueonteleport, request (sudah diverifikasi).
--
-- SYARAT: isi `url` dengan URL tempat script ini di-host.
-- Tanpa URL, rejoin tidak bisa jalan karena sesi baru tidak punya
-- sumber kode untuk dijalankan.
local persist = {
	url = "https://raw.githubusercontent.com/ceguq/the_forge_v1/main/the_forge_v1.lua",
	file = "forge_state.json",
	-- Penanda sesi: satu nilai unik per kali script dimuat. Dipakai agar
	-- auto-resume tidak menyalakan ulang mode yang baru saja dinyalakan
	-- oleh sesi INI (penyebab Raid menyala sendiri setelah OFF).
	session = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)),
}

function persist.available()
	local w = genv.writefile or _G.writefile
	local r = genv.readfile or _G.readfile
	return type(w) == "function" and type(r) == "function"
end

-- Simpan mode aktif + pengaturan penting. Format sederhana key=value
-- agar tidak butuh parser JSON.
function persist.save(mode)
	if not persist.available() then return false end
	local w = genv.writefile or _G.writefile

	local body = table.concat({
		"mode=" .. tostring(mode or "off"),
		"session=" .. tostring(persist.session),
		"tier=" .. tostring(cfg.tier or 4),
		"raidTier=" .. tostring(cfg.raidTier or 1),
		"autoRaid=" .. tostring(cfg.autoRaid and "true" or "false"),
		"targetTiket=" .. tostring(cfg.targetTiket or 7),
		"tiketIsland=" .. tostring(cfg.tiketIsland or ""),
		"tiketUsed=" .. tostring(cfg.tiketUsed or 0),
		"tiketAt=" .. tostring(cfg.tiketAt or 0),
		"raidRetry=" .. tostring(cfg.raidRetry and "true" or "false"),
		"retryDelay=" .. tostring(cfg.retryDelay or 10),
		"rejoinOnTeleport=" .. tostring(cfg.rejoinOnTeleport and "true" or "false"),
		"height=" .. tostring(cfg.glideHeight or 10),
		"speed=" .. tostring(cfg.glideSpeed or 35),
		"scan=" .. tostring(cfg.scanRadius or 200),
		"place=" .. tostring(game.PlaceId),
		"time=" .. tostring(os.time()),
	}, "\n")

	local ok = pcall(w, persist.file, body)
	return ok
end

function persist.read()
	if not persist.available() then return nil end
	local r = genv.readfile or _G.readfile
	local ok, data = pcall(r, persist.file)
	if not ok or type(data) ~= "string" then return nil end

	local out = {}
	for key, value in string.gmatch(data, "([%w_]+)=([^\n]*)") do
		out[key] = value
	end
	return out
end

function persist.clear()
	local d = genv.delfile or _G.delfile
	if type(d) == "function" then pcall(d, persist.file) end
end

-- Pulihkan pengaturan dari file state.
--
-- HARUS didefinisikan lebih awal (sebelum UI dibangun), karena kontrol
-- panel memakai nilai cfg sebagai nilai awal. Dulu fungsi ini baru
-- didefinisikan di akhir file sehingga pemulihan terjadi SETELAH panel
-- jadi ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ akibatnya panel selalu menampilkan default dan pilihanmu
-- seolah hilang setelah teleport.
function persist.restoreSettings(st)
	if not st then return end
	if tonumber(st.tier) then cfg.tier = tonumber(st.tier) end
	if tonumber(st.raidTier) then cfg.raidTier = tonumber(st.raidTier) end
	if st.autoRaid == "true" then cfg.autoRaid = true end
	if st.autoRaid == "false" then cfg.autoRaid = false end
	if tonumber(st.targetTiket) then cfg.targetTiket = tonumber(st.targetTiket) end
	if tonumber(st.tiketIsland) then cfg.tiketIsland = tonumber(st.tiketIsland) end
	if tonumber(st.tiketUsed) then cfg.tiketUsed = tonumber(st.tiketUsed) end
	if tonumber(st.tiketAt) then cfg.tiketAt = tonumber(st.tiketAt) end
	if tonumber(st.height) then cfg.glideHeight = tonumber(st.height) end
	if tonumber(st.speed) then cfg.glideSpeed = tonumber(st.speed) end
	if tonumber(st.scan) then cfg.scanRadius = tonumber(st.scan) end
	if st.raidRetry == "true" then cfg.raidRetry = true end
	if tonumber(st.retryDelay) then cfg.retryDelay = tonumber(st.retryDelay) end
	if st.rejoinOnTeleport == "false" then cfg.rejoinOnTeleport = false end
end

-- Pulihkan pengaturan SEKARANG, sebelum UI dibangun.
-- Kalau ditunda sampai akhir file, panel sudah terlanjur memakai default.
pcall(function()
	local saved = persist.read()
	if saved then persist.restoreSettings(saved) end
end)

-- Antrekan pemanggilan ulang script. Hanya berlaku bila url diisi.
--
-- PENTING: setiap place hanya boleh memasang antrean SEKALI.
-- Tanpa penjagaan ini, executor menjalankan antrean, script dimuat ulang,
-- memasang antrean lagi -> rekursi tak terbatas -> server memutus
-- koneksi (Error Code 256).
function persist.queueRejoin(force)
	-- Tombol ON/OFF di Setting. Bila dimatikan, script TIDAK diantrekan
	-- untuk dijalankan ulang setelah teleport.
	if not cfg.rejoinOnTeleport then
		return false
	end

	if persist.url == "" then
		return false
	end

	local placeId = tostring(game.PlaceId)
	genv.__forgeQueued = genv.__forgeQueued or {}
	if genv.__forgeQueued[placeId] and not force then
		return false
	end

	local fn = genv.queue_on_teleport or _G.queue_on_teleport
		or genv.queueonteleport or _G.queueonteleport
	if type(fn) ~= "function" then
		return false
	end

	local payload = string.format(
		"pcall(function() loadstring(game:HttpGet(%q))() end)", persist.url)

	local ok = pcall(fn, payload)
	if ok then
		genv.__forgeQueued[placeId] = os.clock()
	end
	return ok
end

-- Catatan boot lintas place: ditulis setiap kali script dimuat, apa pun
-- modenya. Berguna untuk membuktikan apakah queue_on_teleport benar-benar
-- menjalankan script di place baru, dan untuk melihat place mana yang
-- dikunjungi.
function persist.logBoot()
	if not persist.available() then return end
	local w = genv.writefile or _G.writefile
	local r = genv.readfile or _G.readfile
	local f = genv.isfile or _G.isfile

	local body = ""
	if type(f) == "function" then
		local ok, exists = pcall(f, "forge_boot.log")
		if ok and exists then
			local okr, prev = pcall(r, "forge_boot.log")
			if okr and type(prev) == "string" then body = prev end
		end
	end

	-- Simpan maksimal 40 baris terakhir agar file tidak membengkak.
	local lines = {}
	for line in string.gmatch(body, "[^\n]+") do lines[#lines + 1] = line end
	while #lines >= 40 do table.remove(lines, 1) end

	lines[#lines + 1] = string.format("%s  boot  place=%s  mode=%s",
		os.date("%Y-%m-%d %H:%M:%S"), tostring(game.PlaceId),
		tostring((persist.read() or {}).mode))

	pcall(w, "forge_boot.log", table.concat(lines, "\n"))
end

-- Tulis satu baris ke forge_debug.log.
--
-- Kenapa perlu: print() dari Madium tidak masuk ke file log Roblox,
-- sehingga kejadian di dalam game sulit diperiksa. File ini bisa dibaca
-- langsung dari folder Workspace executor.
function persist.debug(msg)
	if not persist.available() then return end
	local w = genv.writefile or _G.writefile
	local r = genv.readfile or _G.readfile
	local f = genv.isfile or _G.isfile

	local body = ""
	if type(f) == "function" then
		local ok, exists = pcall(f, "forge_debug.log")
		if ok and exists then
			local okr, prev = pcall(r, "forge_debug.log")
			if okr and type(prev) == "string" then body = prev end
		end
	end

	local lines = {}
	for line in string.gmatch(body, "[^\n]+") do lines[#lines + 1] = line end
	while #lines >= 120 do table.remove(lines, 1) end

	lines[#lines + 1] = string.format("%s  %s", os.date("%H:%M:%S"), tostring(msg))
	pcall(w, "forge_debug.log", table.concat(lines, "\n"))
end

-- ===== ACTIONS (key = nama toggle / slider / pilihan) =====
-- Handler mode raid dipisah sebagai fungsi lokal supaya bisa dipakai
-- dua nama baris ("Mode" dan "Raid Mode") tanpa merujuk ACTIONS dari
-- dalam konstruktornya sendiri.
local function setRaidMode(value, index)
	-- index 1 = Raid Biasa, 2 = Auto Raid.
	-- Hanya menyimpan pilihan; mesin dibaca saat Raid dinyalakan.
	cfg.autoRaid = (index == 2)
	logForge("Raid: mode " .. tostring(value))
	if setModeText then
		setModeText(cfg.autoRaid and "AUTO RAID" or "RAID BIASA")
	end
end

local ACTIONS = {
	-- Combat
	["Height"]              = function(value) cfg.glideHeight = value end,
	["Speed"]               = function(value) cfg.glideSpeed = value end,
	["Scan Area"]           = function(value) cfg.scanRadius = value end,
	-- Dodge
	["Dodge saat HP habis"] = function(on) cfg.dodge = on end,
	["Dodge di HP"]         = function(value) cfg.dodgeHp = value end,
	["Dodge jarak"]         = function(value) cfg.dodgeDist = value end,
	-- Anti fall
	["Anti Fall"]           = function(on) cfg.antiFall = on end,
	["Batas jatuh"]         = function(value) cfg.fallLimit = value end,
	["Angkat ke"]           = function(value) cfg.fallLift = value end,
	["Asura's"]             = function(on)
		if on then
			if arenaStart then arenaStart() end
		else
			if arenaStop then arenaStop() end
		end
	end,
	["Difficulty"]          = function(value, index)
		cfg.tier = index or 4
	end,
	-- Raid
	["Raid"]                = function(on)
		if on then
			if raidStart then raidStart() end
		else
			if raidStop then raidStop() end
		end
	end,
	["Raid Tier"]           = function(value, index)
		cfg.raidTier = index or 1
		pcall(persist.save, "raid")
	end,
	["Raid Mode"]           = function(value, index) setRaidMode(value, index) end,
	-- Nama baris di UI adalah "Mode". Tanpa alias ini, selectRow tidak
	-- menemukan ACTION dan pilihan tidak pernah tersimpan (bug nyata:
	-- memilih Auto Raid tetap tampil "Raid Biasa").
	["Mode"]                = function(value, index) setRaidMode(value, index) end,
	["Target Tiket"]        = function(value)
		cfg.targetTiket = value
		pcall(persist.save, "raid")
	end,
	["Auto Retry"]          = function(on)
		cfg.raidRetry = on
		pcall(persist.save, "raid")
	end,
	["Jeda Retry"]          = function(value)
		cfg.retryDelay = value
		pcall(persist.save, "raid")
	end,
	-- Sell (UI saja untuk sekarang)
	["Sell"]                = function(on)
		cfg.sellEnabled = on
		logForge("Sell: " .. (on and "ON" or "OFF"))
	end,
	["Kategori Sell"]       = function(value, index)
		cfg.sellCategory = index or 1
	end,
	["Kategori Item"]       = function(value)
		-- Dipanggil dropdown kategori. Indeks dicari dari nama agar tidak
		-- bergantung pada urutan argumen dropdown.
		for i, v in ipairs(SELL_CATEGORIES or {}) do
			if v == value then cfg.sellCategory = i break end
		end
		if applySellCategory then applySellCategory(value) end
	end,
	["Batu Rune"]           = function(value)
		-- value = nama rune yang dipilih dari dropdown (atau "").
		cfg.sellRune = value or ""
		logForge("Sell: batu rune dipilih -> " .. (cfg.sellRune == "" and "(kosong)" or cfg.sellRune))
	end,
	["Auto Load saat Teleport"] = function(on)
		cfg.rejoinOnTeleport = on
		if on then
			-- Langsung pasang antrean saat dinyalakan, supaya berlaku
			-- untuk perpindahan berikutnya tanpa menunggu Start.
			pcall(persist.queueRejoin, true)
			logForge("Rejoin: auto load saat teleport ON")
		else
			logForge("Rejoin: auto load saat teleport OFF")
		end
		-- Simpan preferensi agar bertahan setelah pindah place.
		-- Pakai mode terakhir bila ada, supaya tidak menghapus state.
		if persist.available and persist.available() then
			local st = persist.read()
			local mode = (st and st.mode) or "off"
			if mode ~= "off" then
				pcall(persist.save, mode)
			end
		end
	end,
}

-- ===== LOGO ORVIX =====
local LOGO_FILE = "orvix_logo_v2.png"
-- Logo Orvix 128x128, base64 dari file PNG asli.
local LOGO_B64 = [==[
iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAVXUlEQVR42u2df7RcVXXHP3PnvfwgEH6EHyIgAQooBkSklCLUUisL
oQICAWwRqyyLsmytCQQqQi1aBTShroWiVmxLQQgRqayYWlBECwWBKlgggFAB+SFBCvIjJHlv5vSPs7ez383MnTv3nHvfzHtz1po1
D/Leveecvfd3/zz71JxzDMf0HclwC4YMMBxDBhiOIQMMx7QcI8MtyD1qIjDOfAZ/UUMvIAg9FUGbg8oUI30oZf00nMzJAfOA/YBH
gCeADUL49Pzr5m+b5uchAuQgvutjhtwKuA/YEngc+DlwL3APcD/wC+CFDs+pm/X1lQrpBwawhN+0jwi/XqRcCdgA3g18q8PfrBF0
uA+4W5jj58BTXVTIpKqPyWYAhcxx4F+Bw2Sj65MM+wC/Bv7ASHVN5nYT8IfAmBCwljHfV4BHgdXAzwQtHhAEWdeGGcanGwOMykZe
BJzZhyryC8BfC4FVp+8L3GUIV0vpfNfGSLSjITbEg4ISXwEeAmYIAzSnCwOMyII/DHxJGKHeJ4agSxF8tcxLUeDLwGky/5Gcz6ED
WtwGvNUwzNh0YAAl/juB78gGJX3mBagq+q7Ms26ke2thii0MY/TKXE72YCZwMnCloEBDPpX5slUP1fn7AMuNZPSbC6iG3+HAkfKz
BoPWAOcbI65IQKkuKtABnwU2k32pFAWrZIBEJL8BvAb4tiza0b8hafVQPi/S6QxaXSruXxEmsHvSBHYCzjI2RH0qMoBy+0zgOmC+
MEM/5yOUQK8HPiI/K1ptABZHiF/oOxYBuwoKVKYOq9r8Edmkhrh7Bxq46/ehBPoEsJ3R32offMeoixCUmQ1caFBmyjBATaR/gyxw
YQ7rud/UQBMfAfy0IY6Gic+QtYUggTLQ8cChVdoCVTDALOBV4EPAkgEjfppA78fnA6xB+ABwSaAtYMdSeV8l8YCy3cAZIh2HA6v6
1N3r1S38IT4SaN3CueIWbhsoWPqOD0mASN3lgUSAuhB/H+CaPnb3ekWBt4kaa5j1vACcS6teIFTdnI9PPjXLRumyEEDh8DX4SNd8
Jj/GH2Oo/n8UWICP5ztD+DuNiii6VlWRNgzdGCQEUAnfJOXuDTrxdb8awC7iAloJbQIfi4Q0TXyIfC/5uT4oCGATI8uBE/Bp1VGm
SAmVcQPXAm8EnjR2TcOsO4Tp9W//HTiiTBSIzQAqDZcCf8HUH9cDxzCxVnBnfE3ArECbR5ngTyTWUIpBGJMBVO/vDfyT6MdBtfjz
2gMJcAq+8MOiwN8B5wW6vGpvPAi8SZ7bjI2kZSDAqMD+dBnW/1eJn43PE+xEWK5DGWgxsKwMFIjNAFrgUZtGDJDeQCXSe4BvBNoC
qlZeBN6Az0ISM0hUhhsYM4TpqDA3XkLM4D+BgyO5hV8DPhgbBcrwAoYHDVoM8LvA7YSneDXodADw3zG9gjKMwFPx0bIQrlcD6BHg
Ux2gdlCY4Ov4HEKIQah7+SPZ23osgzAWA+iE5uMLHGMle07Bp49LjYaVaBw6fDR0Nb74JYZbeCI+tB5FFcSMBDp8undEvIDxgp/1
sthVQvxkQO0AjeA9DXyG8GxhzezxJkSqGYiBADZJcnMkq7cBvFlcqRoVl0pHtom0HuJnwO6BbqHu7d/iE0bBKJBEWKA+Z1mEDdMS
sS/jo2nJABNfGVpPGZ1JvPKxJcDriFBSl0SS/g8QngXTyNqz+EhaaGq1X4buyfXAjcQpH5tDq3wsSA2EqABlnrn4qphtAplKN+p0
fC6h9GKIij2CJj559FNaYeNQg/AQ4JYQpkoiwNG5+GLJZgTi3wP84wAbft1U272i3mKptovNnteqRADl6D2FaCOROPqPge8PqNuX
V9i2FLdwXiTE/AA++VYIMYu83Ob87YGJUOJfN4WJj3HbngM+Sbzysb8HNqcVLSydAdodmQpx+2r41PESpn4oWWMDXxW3MITZVY1s
D3y8qHuZFOS6UXz5cqgVqnbDxcDDU8Dty8PwCFQvjmhcLgZ2K+IWJgVfeDqterUkkPhPAhdMA+KnVd73gH8LRAEVwAfxDS1UGEfz
0qUXI1AfaI9GxzBi3gdcPoV1f6e9dCK1/yN2VBEjWvfwcOA/iuxh0uPvNiVIE1qzrhP/MYOb7Am1BRJRe/9Q0O3VPVxpiK+IsCe+
gUVXGudFACXQvvj2KLUIbl+C74xxWwAD5GHAkAZMeddY5B367E3xOY/X9mDI6fvG8PWCDzGxg8mV+IZWW9Eqz3NFN9BuwNIUp4VI
/5WBxFdJ6vYJmavr4R1F9feLYsX34gGpAF0i+t8WpO6PTxnPxh9hy2SqPAigAYZjgWuJk+17RYzIJyme7RulVXTZ6V0Jvn7/VwVj
HXMlYNMp9arv+LUQsogbq4b1bcDv5dhf3as1+DrBF82cG/iikUNkHv+CL0bpLGTOuaxPzTmXOOdmO+ceds41nXMNV3yMyfc58vx6
l/d3mlPNOTfLObfaObfBObdOvu1nvbzvCefc5uZv87wjke/r5Rmvtnm+vmOdc25B6u96+egeHCT7O95lD/XfTzV/r884MbXPzzjn
tsh6f7fJjcj3x1MvLzIassBHhKGSHgjSaV5LzbM7vdM5546Td430QPwdhbidRlO+7+yRubKY4IoUATsR/y6ZZ12+E+fcHOfco0ZI
x1NrbytsSRcDqwHsCJxN+ElV1XlL8P0CQqJ++ndXm59dm4/q5xN7MNR0jUfh29mMd3j2uJkDhBV96t78DfByjjDxIiaeRWjiG1Xs
bOik8zwp0w7IgFnlmMsjSL/+7U0B0N9pjvdloIBK6QvOua1zSqoiwM0Z627KZ4NzbrcA+G+Haud0eK+iwtVmDxVFd3bOvWxQ1q79
N865bYzq7IoANVrdvA7E97ALNfzUcl0U0ZdWw+abKeMovZaGJEsOJ7utq4117Ab8foanpEbhf+Erl2NEMRsmLP6/qWeqBL8iaGxb
1DiJpM5JeTy69rn484VOAk5d3cDELHAZ4YWHmgC5DN9EOVbQRzfnWrKPULse1IDuxzG0WrfWMpj6msBoaDs1sJaNE2MK65/H9yao
GwIfLDCfJaTvSb2jowqoO+dmyM8nR4B+NUiec85tawwWIn0U1u7qAtdOIHL7LnCt///HOZ63VgxFIq9J1eNN8p4N8s5HxdBLUgbg
nTnm+qqoCZxzo1kqQLt4bobvXhkr2/cp8VtjJ3w0KLUiI9pVkzXNAd5Fq7lTJ+TbC3gLnU/z6Px/iG/6XFYSa7FItdLgbFEBNuL3
Pgn8dJJ+XfssiQymA3sTNmLELPBssf5D4/2JJI6+RDllXrrx19FqreYyAjsnMLF5c7u9ODanmlqewUwxsoU/xdcNzAB+IN5G3aix
zfHFIN2EVP/tJPkea6cCas65mfK9q8CbtShDLP93RrT8s2D7lhxQuM45N78DbGvQ6+4cXsWLotJC/f+sNdXEen9agkTpoM+FXWIG
6XmPO+f2Sq89MdKvcHORxJFjxPtX4duclJntS4xEdlMDM4Gj26CfSta++K5mnfxm3aMbRaXVKaeCSeMXzwJvlzCxzU3sDnyU/P2D
lB4L02tPmHhbxaHAccQp87K9dMtOrYJvPr2OVlvaLDWQdhv13443+jUrg7ecalre1SRT6Mx/ay3mzB6EVAm+MC2M2rZ8TAyFpRFz
3V/Enxcou8Rb3/c4/jx+p5iASusBwB4p+6YhjHNshlunRuFzwA1U07vAIpES7h0SpexFSDUy+EYxGn9r4NoWZ0fgz+PFONb9jFj+
VZV5JUYyu0HhiEGBJMUYe2YYvgr/38U3hiwL/jvtqZO5FxVSZdYTLepZ6byXVmMnF8ix5wLPU12VrxJnpcTSs7wBJ3qVVJr3hAz0
sPB/NdV3PNWU8Wn4JlxFhFSZ+t0mx1FLDMc/hD9mVDQ/r5P6Cb4pQpVlXgppz+Bv9eoEz6ozbzabosbhMV1Cv3rU+wdU27pGabQ1
/jxB0WPh+pz5+JPcAEmSWvRVEQMYVY88EqpMeU3K+Ds4lUnrZJWvlGDMCNWdX1CB/KQwQejxcmeDQklKP6wEXiqg31T6V4h06UZX
CZNWRz/fZg06n7skOGVV3YkZAaJ2NkZVxFfo31vgP/Q4eD3lMv8WARRC14iP2wvE2STGWSm9X+UpH13D8/gq2fQadC4rUmHvOfhs
WS0j9JvgkzC3dLETylrXUhOpDS3EvUKEdARwSRsIvapHI0cfvAx/f661/Gf3iRpQ5tiAP4xhf/9Q/PGqTohl4wzrK4R/RdGjxPWL
EZt5iVYBagKMJ20g9AaJQOVRA2ocPY5vWJAYHVXD97h9S0kx8yw1cJMYhAqhnfL3edLEOu9rKkQ1RdFZwOcIT8qpkF6AT2CN6l4l
bSD0RSFcHjWQLmWqGaPlvSJd50VYQK9q4CWzBlu2vTwlXVvgL4XsBv8PAnd0iRKWofv/sk3QqkgcoY4vMrnYrNOvI5WE0FzxYV2K
LW3S5dZUiVIiVbhPmURF2Qmhdvn0w1LzXOuc28Gss+acW9il5kHn/5lU2VaZH00EbS+lbLGScsfJ82daOrSrS9OS68e6MMG4TOyA
Npmqi+R31sv3/VJokpSUPUtn9ZA1PG7mu6rNPK+VNYxlZNGazrk3TwIDf72HbF/eWsyRbgUhGhRZh8+xd7J4Nfd+uUCjvV17D+Cv
aB0jb+APMJxOybdfGDUwImv4NhMriGsm+rkNviNJJ/hXo1Cvfa8C/lU17Y8v9ohx04qtxdSs6EYGTruY8dUdfkeNvPSRJv3+HBMz
VWpwnYe/Vav0i5DaEP03+LS0zaodgS+Y7GT96+9+syLGtSO4949hHq3FtCl/s8rOJcqdSq4VVs5O/W47vZvWpV+pEEr1IMiaDvC/
qov+1yKKN5RQ95cF/SdFrMX8P1OL2dPBEIXJdMl1u2PN+m+2a0gnaDuV8IxjL3A6DnxLVIGF/x3wByezULCGvwVsNeVnNW3/vwsi
un3n06rFbGT5uO10vMKfJZZO7EzRsbZA8TT8VWrtiFszRFlWEYzqgi8SJrCMeZQEqaos+86TqDlTchIhIV9VV1qLmZ2U6+KOJKZE
Wi3677Vx+7Z2zj0rsJPHdTy+QlVQ5NSPrneXCuA/63RPjFrMTNc1ycGVK1IW5KKATJVC3UX4jtdVBIhqKWN0V/ypH9cl83drm9B2
mfB/IRuf7ilq+OWuxUy6QAkSO18rOt62NyOVqcpj3etm7kLrgGMVHoEl9tGylnE2bgBhr25fXgH8K4EOkZB0rFrMM1J5EIqoAAt9
t8npknmpkyk4527o0WpVC/Ul59xOphy7Cq+g7py7J8cc1zvnXlsB/Oc53dNr74VlvUQtR3LAE/hWpFvhCyJtLPnoApkqVRub4k8f
nVxRokgl5MM51NTLwFMlp35tp/X9idNpfQ3w6V7UVq9t4uwvz8C3OPsdilWp6ILfKlm6fusUVmY9o9olm4m1vl2gutG9PE3UdO6+
wb22iasZRliEP6AQqsdjnEDuVfK6fcq+q0Al9BP4WoQYt4jcLVG/ngSpFwSoMbE8+SH8rRUxOPfP8Q2NpkO/QGWu3cWgHiVOp/U/
whes9tQ1vBfCOSPtYxL1i9Hx2uEvVZpLdXUD/aBaej3dk0X8a4X4PQtQkfsCbJPIn+DP0sW4GfNC/KnkqYwCurbD8HWLMVrurZcI
7C8ocAorKfhiDf/G7Hj9UTEoq4gNTKbkZ+VMilj+y/DVPoUEJzTeHKPjdez6t36Wfj3ds4CwFLMS/wlatZiF9j/k0ihdUGjH67Q+
e4cw1lRSBSpo88Tt2zLSXr0XX+Zd+IKtEKjVSTwMfIF4MfMYNfD9CP+aM5kXyfC7Hd9vOUhQQm8OVQbaVDg7lk/7Efzx8qmAArqG
ffA3f8e4Mi4BDhImCNqjUGNLdVGRjtdlS0q/DUW2GNJ/RQzix0AAJZrC/+34c/Yx3MJL8HXxg4wCOvd34W8OHSO84eZawjutR2UA
u9CD8Hn0GP5tE38d7b0M5kWSKuWb4e9B3jHSc8/BB86i3KwaiwEsE1wJ/GkgE+jf3ihBk0FEAZ3zKaLSQs4Vqtp4Cn+SaT1hN6GU
xgBN4fT78RU/MVydY/BFnYOqCmbiizRi2DLRU9MxI25KsF/iS75C3UJ7zmDWABuE68l/9Uy3T3w9FREBMBI/S3T3/Ehu4VnCVO1Q
YKTPGaAWWcjU8HP9yAAY42Qhvqw6hkH4kli+vyoLCgdoRDH+ymQAewDjZnxDohgG4T+z8QVIs/FH02eWIG39NBqyxu/jj71Hq1Qu
gwGsBbwf/vCo2hshBmENX859BxOrkr+Gr6ub6kPvCHwghv9fNgNYqPoq8EET4AlBgVvxHb1s1+xNiFNX14+jaQzJt+OPqkU9p1Am
AyghthECbR7JLfwz4BtMrE5+P743YRVnDqsa2qFFO5uuiK3/y5YWzRPEahurbuFn8cknRYA6vp7wLqZWClmJf0ZZxK8CLjVzZRtH
NwPm2sQXoi5hYsfMJvCxKQT9Nh+ylNZJpr6PA2QZhEeIBRvDLVyHr6p5lIknlK+i+wVKg0L8lfgkkj3GNpAMYN3CVfhYdgy3cIXo
RmsQvg6feJlN9Q2dYyGm1vgfLMZfaVHAKi1mJcZiWnFxF4goC02MQfv8PIYPHVfVpj62zaQNqY+idUFUqeuo6kxeumlBrPTuslRM
QO/We2zAmEDnuQ6f/PqlBH7Gyn5xUuECVRXYtiXNQBTYT4JADYMyr7Bxz+J+d/eUeU/GB7o0g8hUYQBlghF8M+dziXOqqCku5pYp
t3A5/vqYQXALx427d23ZRt9kMkDDEOgy/L14IQRSBNlOGCp9kcKiAVABY0LwL9KqGRyvkmmr8ALSRBsV6/ZQfFNnrZMrYrXbq9z3
pRUnV7fwMqMi6n0q+eruaUFNpQSpmgGglQ8Yx3chO64NSiiz5GEK2xfnSCZ2Od9WDM+5k4B4ed29Q/CFno5JsFkmgwFqggJj+JZo
l+Jv69qJ9ski6wfXaJ9V1A09UhjB5gnOENdwrE9QQG2hp4ED8a32J81jmQwGUBSwhJ0pQZw98Qco3oTvL7wLPu6fZVPUjG3xgKiC
cfNvoyJpr+8j+H8Ff57/jsk2VCeLATA6LyvYsT2+kcICYYoF+BPE23aQrAR/luCSlE7dEV+eNtknj5Up1+AbbEx6rGIyGSCtFuwn
67KKzQUZ9hKm2FuQYwdalUF74M8s1iZLt/bgxTBkgGzGsDq/0YGYM8SG2APfi/gW4Edmk0OqkcoM/jBkgOJokbQxEodjGjBAHhUy
ZIoeffJBH/2q5/t+JMMtGDLAcAwZYDiGDDAc03L8P/vuig4Lt1i4AAAAAElFTkSuQmCC
]==]

local function b64decode(s)
	local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local lookup = {}
	for i = 1, 64 do lookup[chars:byte(i)] = i - 1 end
	s = (s:gsub("[^%w%+/=]", ""))
	local out = {}
	for i = 1, #s, 4 do
		local a, b, c, d = s:byte(i, i + 3)
		local v = (lookup[a] or 0) * 262144 + (lookup[b] or 0) * 4096
			+ (lookup[c] or 0) * 64 + (lookup[d] or 0)
		local b1, b2, b3 = math.floor(v / 65536), math.floor(v / 256) % 256, v % 256
		if c == 61 then
			out[#out + 1] = string.char(b1)
		elseif d == 61 then
			out[#out + 1] = string.char(b1, b2)
		else
			out[#out + 1] = string.char(b1, b2, b3)
		end
	end
	return table.concat(out)
end

local logoAsset
local function getLogoAsset()
	if logoAsset ~= nil then return logoAsset or nil end
	local ok, res = pcall(function()
		-- Butuh API file & custom asset. Kalau tidak ada, pakai monogram.
		if not (writefile and (getcustomasset or getsynasset)) then return nil end

		-- Anggap base64 tidak valid bila terlalu pendek (mis. masih
		-- placeholder atau terpotong). Fallback ke monogram.
		if type(LOGO_B64) ~= "string" or #LOGO_B64 < 500 then return nil end

		if not (isfile and isfile(LOGO_FILE)) then
			local raw = b64decode(LOGO_B64)
			-- PNG harus diawali tanda tangan 8 byte.
			if #raw < 100 or raw:sub(1, 4) ~= "\137PNG" then return nil end
			writefile(LOGO_FILE, raw)
		end
		return (getcustomasset or getsynasset)(LOGO_FILE)
	end)
	logoAsset = (ok and res and res ~= "") and res or false
	return logoAsset or nil
end
-- ===== AKHIR LOGO ORVIX =====

local function monogram(parent, s)
	local f = new("Frame", {Parent = parent, BackgroundTransparency = 1, Size = UDim2.fromOffset(s, s)})
	local t = math.max(2, math.floor(s * 0.09))
	local d = math.floor(s * 0.5)
	local ring = new("Frame", {
		Parent = f, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(math.floor(s * 0.02), math.floor(s * 0.25)),
		Size = UDim2.fromOffset(d, d),
	})
	corner(ring, d)
	stroke(ring, C.ink, t)
	local L = math.floor(s * 0.54)
	local cx, cy, off = s * 0.78, s * 0.5, s * 0.09
	for _, a in ipairs({{-1, -20}, {1, 20}}) do
		new("Frame", {
			Parent = f, AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = C.ink,
			Position = UDim2.fromOffset(math.floor(cx + a[1] * off), math.floor(cy)),
			Size = UDim2.fromOffset(t, L), Rotation = a[2],
		})
	end
	return f
end

local function brandMark(parent, s)
	local asset = getLogoAsset()
	if asset then
		return new("ImageLabel", {
			Parent = parent, BackgroundTransparency = 1, Image = asset,
			Size = UDim2.fromOffset(s, s), ScaleType = Enum.ScaleType.Fit,
		})
	end
	return monogram(parent, s)
end

-- ===== SHELL JENDELA =====
-- Panel dibuat seperti di game: hampir selebar layar, memanjang hampir
-- penuh ke bawah, ditempel di kiri. Ukuran mengikuti viewport sehingga
-- di HP (portrait) panel mengisi layar, di PC tetap dibatasi agar tidak
-- terlalu lebar.
local WIN_W, WIN_MAX_H = 520, 900
local SIDE_W, RAIL_W = 132, 48

local gui = new("ScreenGui", {
	Name = "OrvixUI", DisplayOrder = 999999, ResetOnSpawn = false,
	IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)

local attached = false
for _, p in ipairs(candidateParents()) do
	local ok = pcall(function() gui.Parent = p end)
	if ok and gui.Parent == p then attached = true break end
end
if not attached then
	gui:Destroy()
	return warn("[Orvix] Tidak ada parent GUI yang bisa dipakai.")
end

local cam = workspace.CurrentCamera
local function viewport()
	local a = gui.AbsoluteSize
	if a.X <= 0 or a.Y <= 0 then a = (cam and cam.ViewportSize) or Vector2.new(1280, 720) end
	return a
end
local vp = viewport()

-- Ukuran mengikuti viewport, dengan margin agar bagian game tetap terlihat.
-- TOP_GAP    : ruang untuk topbar Roblox (chat, menu, emote)
-- RIGHT_GAP  : sisa layar di kanan, supaya game tidak tertutup penuh
-- BOTTOM_GAP : ruang di bawah untuk HUD (level, uang, hotbar)
local TOP_GAP = 48
local RIGHT_GAP = 60
local BOTTOM_GAP = 120
local EDGE = 8

-- Lebar: layar dikurangi margin kiri dan kanan, dibatasi WIN_W.
local winW = math.min(WIN_W, vp.X - EDGE - RIGHT_GAP)

-- Tinggi: layar dikurangi topbar dan margin bawah, dibatasi WIN_MAX_H.
local winH = math.min(WIN_MAX_H, vp.Y - TOP_GAP - BOTTOM_GAP)

local win = new("Frame", {
	Name = "Window", Parent = gui, BackgroundColor3 = C.bg, ClipsDescendants = true,
	Size = UDim2.fromOffset(winW, winH),
	-- Tempel di sisi kiri layar, di bawah topbar.
	Position = UDim2.fromOffset(EDGE, TOP_GAP),
})
corner(win, 12)
stroke(win, C.line, 1)

local sidebar = new("Frame", {
	Name = "Sidebar", Parent = win, BackgroundColor3 = C.panel,
	Size = UDim2.new(0, SIDE_W, 1, 0), ClipsDescendants = true,
})
corner(sidebar, 12)
new("Frame", { -- pengisi supaya sisi kanan sidebar lurus
	Parent = sidebar, BackgroundColor3 = C.panel, AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 12, 1, 0),
})
new("Frame", { -- garis pemisah
	Parent = sidebar, BackgroundColor3 = C.line, AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0),
})

local content = new("Frame", {
	Name = "Content", Parent = win, BackgroundTransparency = 1,
	Position = UDim2.new(0, SIDE_W, 0, 0), Size = UDim2.new(1, -SIDE_W, 1, 0),
})

-- Header sidebar
local sideHeader = new("Frame", {
	Parent = sidebar, BackgroundTransparency = 1, Active = true, Size = UDim2.new(1, 0, 0, 52),
})
local mark = brandMark(sideHeader, 28)
mark.Position = UDim2.fromOffset(12, 12)
local wordmark = label(sideHeader, "Orvix", 14, C.ink, true, {Position = UDim2.fromOffset(48, 9), Size = UDim2.new(1, -52, 0, 18)})
local subtitle = label(sideHeader, "Auto The Forge", 11, C.muted, false, {Position = UDim2.fromOffset(48, 27), Size = UDim2.new(1, -52, 0, 14)})

-- Header konten
local header = new("Frame", {
	Parent = content, BackgroundTransparency = 1, Active = true, Size = UDim2.new(1, 0, 0, 48),
})
local titleLabel = label(header, "", 15, C.ink, true, {Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -60, 1, 0)})
new("Frame", {
	Parent = header, BackgroundColor3 = C.line, AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1),
})
local closeBtn = new("TextButton", {
	Parent = header, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
	Size = UDim2.fromOffset(28, 28), BackgroundColor3 = C.hover, BackgroundTransparency = 1,
	Text = "X", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.muted,
})
corner(closeBtn, 6)
track(closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundTransparency = 0
	closeBtn.TextColor3 = C.danger
end))
track(closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundTransparency = 1
	closeBtn.TextColor3 = C.muted
end))

local pageHolder = new("Frame", {
	Parent = content, BackgroundTransparency = 1, ClipsDescendants = true,
	Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 1, -48),
})

-- Grip resize (tiga titik di pojok kanan bawah)
local grip = new("TextButton", {
	Parent = win, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -3, 1, -3),
	Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1, Text = "", ZIndex = 10,
})
for _, p in ipairs({{12, 12}, {12, 6}, {6, 12}}) do
	new("Frame", {Parent = grip, BackgroundColor3 = C.muted, Position = UDim2.fromOffset(p[1], p[2]), Size = UDim2.fromOffset(2, 2), ZIndex = 10})
end

-- Ikon kecil saat jendela disembunyikan
local icon = new("TextButton", {
	Name = "Icon", Parent = gui, BackgroundColor3 = C.panel, Text = "", Visible = false,
	Position = UDim2.fromOffset(24, 24), Size = UDim2.fromOffset(44, 44),
})
corner(icon, 12)
stroke(icon, C.line, 1)
local iconMark = brandMark(icon, 28)
iconMark.AnchorPoint = Vector2.new(0.5, 0.5)
iconMark.Position = UDim2.fromScale(0.5, 0.5)

-- ===== DRAG & RESIZE (mouse + touch) =====
local function dragger(handle, onStart, onDelta, onEnd)
	local active, startPos
	track(handle.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			active = input
			startPos = input.Position
			onStart()
		end
	end))
	track(UIS.InputChanged:Connect(function(input)
		if not active then return end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or (t == Enum.UserInputType.Touch and input == active) then
			onDelta(input.Position - startPos)
		end
	end))
	track(UIS.InputEnded:Connect(function(input)
		if not active then return end
		if input == active or (input.UserInputType == Enum.UserInputType.MouseButton1 and active.UserInputType == Enum.UserInputType.MouseButton1) then
			active = nil
			if onEnd then onEnd() end
		end
	end))
end

local function makeDraggable(handle, target, onTap)
	local startUI, moved
	dragger(handle,
		function() startUI = target.Position moved = false end,
		function(d)
			if not moved and d.Magnitude < 4 then return end
			moved = true
			local v = viewport()
			local x = math.clamp(startUI.X.Offset + d.X, -target.AbsoluteSize.X + 80, v.X - 80)
			local y = math.clamp(startUI.Y.Offset + d.Y, 0, v.Y - 40)
			target.Position = UDim2.fromOffset(x, y)
		end,
		function() if not moved and onTap then onTap() end end
	)
end

-- Ikon kembali ke atas tengah setiap kali UI ditutup
local function iconHome()
	local v = viewport()
	icon.Position = UDim2.fromOffset(math.floor((v.X - 44) / 2), 10)
end
iconHome()

local function setOpen(v)
	if not v then iconHome() end
	win.Visible = v
	icon.Visible = not v
end

makeDraggable(sideHeader, win)
makeDraggable(header, win)
makeDraggable(icon, icon, function() setOpen(true) end)

do
	-- Resize dari grip pojok kanan-bawah.
	-- Lebar minimum diturunkan agar UI bisa dibuat kecil, dan tinggi
	-- minimum juga supaya masih bisa dipakai.
	local startSize
	dragger(grip,
		function() startSize = win.AbsoluteSize end,
		function(d)
			win.Size = UDim2.fromOffset(
				math.clamp(startSize.X + d.X, 280, 960),
				math.clamp(startSize.Y + d.Y, 240, 900)
			)
		end
	)
end

-- Grip kedua di sisi kanan (tengah vertikal): menariknya hanya mengubah
-- LEBAR, ketinggian tetap. Berguna untuk memanjangkan panel tanpa
-- mengubah tinggi.
do
	local sideGrip = new("TextButton", {
		Parent = win, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -2, 0.5, 0),
		Size = UDim2.fromOffset(10, 60),
		BackgroundTransparency = 1, Text = "", ZIndex = 10,
	})
	new("Frame", {
		Parent = sideGrip, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -3, 0.5, 0),
		Size = UDim2.fromOffset(2, 40),
		BackgroundColor3 = C.line, BackgroundTransparency = 0.3, ZIndex = 10,
	})
	local startSize
	dragger(sideGrip,
		function() startSize = win.AbsoluteSize end,
		function(d)
			win.Size = UDim2.fromOffset(
				math.clamp(startSize.X + d.X, 280, 960),
				win.AbsoluteSize.Y
			)
		end
	)
end

track(closeBtn.MouseButton1Click:Connect(function() setOpen(false) end))

-- ===== IKON MENU (digambar dari Frame) =====
local function iconBase(parent)
	local f = new("Frame", {Parent = parent, BackgroundTransparency = 1, Size = UDim2.fromOffset(16, 16)})
	local parts = {}
	local function part(props, round)
		props.Parent = f
		props.BackgroundColor3 = C.muted
		local p = new("Frame", props)
		if round then corner(p, round) end
		parts[#parts + 1] = p
		return p
	end
	local function setColor(col)
		for _, p in ipairs(parts) do p.BackgroundColor3 = col end
	end
	return f, part, setColor
end

local ICONS = {}
local ctr = Vector2.new(0.5, 0.5)

ICONS.general = function(parent)
	local f, part, set = iconBase(parent)
	for _, p in ipairs({{1, 1}, {9, 1}, {1, 9}, {9, 9}}) do
		part({Position = UDim2.fromOffset(p[1], p[2]), Size = UDim2.fromOffset(6, 6)}, 2)
	end
	return {Frame = f, SetColor = set}
end

-- Ikon profil: kepala (lingkaran) + bahu (busur). Bahu dipotong oleh mask
-- supaya hanya bagian atas lingkaran yang terlihat.
ICONS.profil = function(parent)
	local f, part, set = iconBase(parent)
	part({Position = UDim2.fromOffset(5, 1), Size = UDim2.fromOffset(6, 6)}, 3)

	local mask = new("Frame", {
		Parent = f, BackgroundTransparency = 1, ClipsDescendants = true,
		Position = UDim2.fromOffset(2, 9), Size = UDim2.fromOffset(12, 6),
	})
	local shoulder = part({
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(12, 12),
	}, 6)
	shoulder.Parent = mask

	return {Frame = f, SetColor = set}
end

ICONS.combat = function(parent)
	local f, part, set = iconBase(parent)
	part({AnchorPoint = ctr, Position = UDim2.fromOffset(9, 7), Size = UDim2.fromOffset(2, 14), Rotation = 45}, 1)
	part({AnchorPoint = ctr, Position = UDim2.fromOffset(7, 9), Size = UDim2.fromOffset(8, 2), Rotation = 45}, 1)
	return {Frame = f, SetColor = set}
end

ICONS.mine = function(parent)
	local f, part, set = iconBase(parent)
	part({AnchorPoint = ctr, Position = UDim2.fromOffset(8, 9), Size = UDim2.fromOffset(2, 14), Rotation = 45}, 1)
	part({AnchorPoint = ctr, Position = UDim2.fromOffset(11, 6), Size = UDim2.fromOffset(10, 2), Rotation = 45}, 1)
	return {Frame = f, SetColor = set}
end

-- Ikon jual: koin bertumpuk (dua lingkaran) di atas alas.
ICONS.sell = function(parent)
	local f, part, set = iconBase(parent)
	part({Position = UDim2.fromOffset(2, 3), Size = UDim2.fromOffset(13, 5)}, 3)
	part({Position = UDim2.fromOffset(2, 9), Size = UDim2.fromOffset(13, 5)}, 3)
	return {Frame = f, SetColor = set}
end

ICONS.setting = function(parent)
	local f, part, set = iconBase(parent)
	local ys = {1, 6, 11}
	local xs = {9, 3, 10}
	for i = 1, 3 do
		part({Position = UDim2.fromOffset(1, ys[i] + 1), Size = UDim2.fromOffset(14, 2)}, 1)
		part({Position = UDim2.fromOffset(xs[i], ys[i]), Size = UDim2.fromOffset(4, 4)}, 2)
	end
	return {Frame = f, SetColor = set}
end

-- ===== NAVIGASI =====
local nav, navOrder, railCallbacks, counts = {}, {}, {}, {}

local navFrame = new("Frame", {
	Parent = sidebar, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 1, -100),
})
new("UIListLayout", {Parent = navFrame, Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder})
new("UIPadding", {Parent = navFrame, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4)})

local function navItem(parent, text, builder, order)
	local btn = new("TextButton", {
		Parent = parent, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = C.card, BackgroundTransparency = 1, Text = "",
	})
	corner(btn, 8)
	local ic = builder(btn)
	ic.Frame.Position = UDim2.fromOffset(10, 9)
	local lbl = label(btn, text, 13, C.muted, false, {Position = UDim2.fromOffset(36, 0), Size = UDim2.new(1, -66, 1, 0)})
	local badge = new("Frame", {
		Parent = btn, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(22, 18), BackgroundColor3 = C.line, Visible = false,
	})
	corner(badge, 9)
	local badgeText = label(badge, "0", 11, C.accent, true, {TextXAlignment = Enum.TextXAlignment.Center})

	local active, hovering, rail, count = false, false, false, 0
	local function paint()
		btn.BackgroundColor3 = active and C.card or C.hover
		btn.BackgroundTransparency = (active or hovering) and 0 or 1
		lbl.TextColor3 = active and C.ink or C.muted
		lbl.Visible = not rail
		ic.SetColor(active and C.accent or C.muted)
		badge.Visible = (not rail) and count > 0
		badgeText.Text = tostring(count)
	end
	track(btn.MouseEnter:Connect(function() hovering = true paint() end))
	track(btn.MouseLeave:Connect(function() hovering = false paint() end))
	paint()

	return {
		Button = btn,
		SetActive = function(v) active = v paint() end,
		SetBadge = function(n) count = n paint() end,
		SetRail = function(v) rail = v paint() end,
	}
end

local function groupLabel(parent, text, order)
	local f = new("Frame", {Parent = parent, LayoutOrder = order, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28)})
	local l = label(f, string.upper(text), 10, C.muted, true, {Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -10, 0, 14)})
	local line = new("Frame", {
		Parent = f, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 1), BackgroundColor3 = C.line, Visible = false,
	})
	railCallbacks[#railCallbacks + 1] = function(r) l.Visible = not r line.Visible = r end
end

local function addNav(name, iconKey, order)
	nav[name] = navItem(navFrame, name, ICONS[iconKey], order)
	navOrder[#navOrder + 1] = name
	railCallbacks[#railCallbacks + 1] = nav[name].SetRail
end

addNav("Profil", "profil", 1)
groupLabel(navFrame, "Features", 2)
addNav("General", "general", 3)
addNav("Combat", "combat", 4)
addNav("Sell", "sell", 5)
addNav("Setting", "setting", 6)

-- Tombol lipat sidebar
local collapseBtn = new("TextButton", {
	Parent = sidebar, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 8, 1, -8),
	Size = UDim2.new(1, -16, 0, 32), BackgroundColor3 = C.hover, BackgroundTransparency = 1,
	Text = "<<", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
})
corner(collapseBtn, 8)
local collapsePad = new("UIPadding", {Parent = collapseBtn, PaddingLeft = UDim.new(0, 12)})
track(collapseBtn.MouseEnter:Connect(function() collapseBtn.BackgroundTransparency = 0 end))
track(collapseBtn.MouseLeave:Connect(function() collapseBtn.BackgroundTransparency = 1 end))

-- ===== HALAMAN & KOMPONEN BARIS =====
local pages, rowCount = {}, {}

local function newPage(name)
	local sf = new("ScrollingFrame", {
		Name = name, Parent = pageHolder, BackgroundTransparency = 1, Visible = false,
		Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3, ScrollBarImageColor3 = C.line,
	})
	new("UIListLayout", {Parent = sf, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder})
	new("UIPadding", {
		Parent = sf, PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14),
	})
	pages[name] = sf
	rowCount[sf] = 0
	return sf
end

local function rowBase(page, class)
	rowCount[page] = rowCount[page] + 1
	local f = new(class or "Frame", {
		Parent = page, LayoutOrder = rowCount[page],
		BackgroundColor3 = C.card, Size = UDim2.new(1, 0, 0, 40),
	})
	corner(f, 8)
	return f
end

local function infoRow(page, text, value)
	local row = rowBase(page)
	label(row, text, 13, C.muted, false, {Position = UDim2.fromOffset(14, 0), Size = UDim2.new(0.45, -14, 1, 0)})
	local val = label(row, tostring(value), 13, C.ink, true, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 0),
		Size = UDim2.new(0.55, -14, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	return function(v) val.Text = tostring(v) end
end

local function refreshBadge(group)
	if nav[group] then nav[group].SetBadge(counts[group] or 0) end
end

local function toggleRow(page, name, group, default)
	local row = rowBase(page)
	label(row, name, 13, C.ink, false, {
		Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -80, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local pill = new("Frame", {
		Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(38, 20), BackgroundColor3 = C.line,
	})
	corner(pill, 10)
	local knob = new("Frame", {
		Parent = pill, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(14, 14), BackgroundColor3 = C.muted,
	})
	corner(knob, 7)
	local btn = new("TextButton", {Parent = row, BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1)})
	hover(btn, row, C.card, C.hover)

	local state = false
	local initializing = true
	local function set(on)
		if state == on then return end
		state = on
		tween(pill, {BackgroundColor3 = on and C.accent or C.line}, 0.15)
		tween(knob, {
			Position = on and UDim2.new(0, 21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
			BackgroundColor3 = on and C.ink or C.muted,
		}, 0.15)
		if group then
			counts[group] = (counts[group] or 0) + (on and 1 or -1)
			refreshBadge(group)
		end
		-- Saat UI dibangun, set(default) hanya menampilkan posisi.
		-- Jangan panggil ACTION: lewat task.spawn nilainya bisa mendarat
		-- belakangan dan menimpa pilihan pengguna.
		if initializing then return end

		local fn = ACTIONS[name]
		if fn then
			task.spawn(function()
				local ok, err = pcall(fn, on)
				if not ok then warn("[Orvix] Action '" .. name .. "' error: " .. tostring(err)) end
			end)
		end
	end
	track(btn.MouseButton1Click:Connect(function() set(not state) end))
	if default then set(true) end
	initializing = false
	return {Set = set, Get = function() return state end}
end

local function buttonRow(page, text, callback, danger)
	local row = rowBase(page, "TextButton")
	row.Text = text
	row.Font = Enum.Font.GothamBold
	row.TextSize = 13
	row.TextColor3 = danger and C.danger or C.ink
	stroke(row, danger and C.danger or C.line, 1)
	hover(row, row, C.card, C.hover)
	track(row.MouseButton1Click:Connect(function()
		local ok, err = pcall(callback)
		if not ok then warn("[Orvix] Button error: " .. tostring(err)) end
	end))
	return row
end

-- ===== KOMPONEN: KOTAK, SLIDER, PILIHAN =====

-- Kotak pembungkus beberapa baris. Baris dimasukkan lewat toggleRow(box, ...), sliderRow(box, ...), dst.
local function cardBox(page, title)
	rowCount[page] = rowCount[page] + 1
	local box = new("Frame", {
		Parent = page, LayoutOrder = rowCount[page], BackgroundColor3 = C.panel,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
	})
	corner(box, 10)
	stroke(box, C.line, 1)
	new("UIPadding", {
		Parent = box, PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
	})
	new("UIListLayout", {Parent = box, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder})
	label(box, string.upper(title), 10, C.muted, true, {LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 16)})
	rowCount[box] = 0
	return box
end

-- Tombol panah: tahan untuk mengulang otomatis
local function holdRepeat(btn, fn)
	local token = 0
	local function stop() token = token + 1 end
	track(btn.MouseButton1Down:Connect(function()
		token = token + 1
		local mine = token
		fn()
		task.spawn(function()
			task.wait(0.4)
			while token == mine and gui.Parent do
				fn()
				task.wait(0.06)
			end
		end)
	end))
	track(btn.MouseButton1Up:Connect(stop))
	track(btn.MouseLeave:Connect(stop))
	track(UIS.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then stop() end
	end))
end

local function arrowButton(parent, text, props)
	props.Parent = parent
	props.Size = UDim2.fromOffset(22, 22)
	props.BackgroundColor3 = C.hover
	props.Text = text
	props.Font = Enum.Font.GothamBold
	props.TextSize = 12
	props.TextColor3 = C.ink
	local b = new("TextButton", props)
	corner(b, 6)
	hover(b, b, C.hover, C.line)
	return b
end

local function runAction(name, ...)
	local fn = ACTIONS[name]
	if not fn then return end
	local args = table.pack(...)

	-- Untuk aksi yang punya penanda on/off (toggle start/stop), jalankan
	-- LANGSUNG tanpa task.spawn. task.spawn membuat klik ON lalu OFF bisa
	-- dieksekusi tidak berurutan, sehingga engine tetap menyala walau
	-- toggle sudah OFF.
	task.spawn(function()
		local ok, err = pcall(fn, table.unpack(args, 1, args.n))
		if not ok then warn("[Orvix] Action '" .. name .. "' error: " .. tostring(err)) end
	end)
end

-- Slider geser + tombol panah. Nilai dikirim ke ACTIONS[name](value)
local function sliderRow(page, name, min, max, step, default, suffix)
	local row = rowBase(page)
	row.Size = UDim2.new(1, 0, 0, 58)
	label(row, name, 13, C.muted, false, {Position = UDim2.fromOffset(12, 6), Size = UDim2.new(0.5, -12, 0, 20)})
	local valLbl = label(row, "", 13, C.ink, true, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.new(0.5, -12, 0, 20), TextXAlignment = Enum.TextXAlignment.Right,
	})

	local left = arrowButton(row, "<", {AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromOffset(10, 30)})
	local right = arrowButton(row, ">", {AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 30)})

	local bar = new("Frame", {
		Parent = row, BackgroundColor3 = C.line,
		Position = UDim2.new(0, 42, 0, 39), Size = UDim2.new(1, -84, 0, 4),
	})
	corner(bar, 2)
	local fill = new("Frame", {Parent = bar, BackgroundColor3 = C.accent, Size = UDim2.fromScale(0, 1)})
	corner(fill, 2)
	local knob = new("Frame", {
		Parent = bar, AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = C.ink,
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(12, 12),
	})
	corner(knob, 6)
	local hit = new("TextButton", {
		Parent = row, BackgroundTransparency = 1, Text = "",
		Position = UDim2.new(0, 36, 0, 28), Size = UDim2.new(1, -72, 0, 26),
	})

	local value
	local initializing = true
	local function apply(v)
		v = math.clamp(math.floor((v - min) / step + 0.5) * step + min, min, max)
		if v == value then return end
		value = v
		local r = (max > min) and (v - min) / (max - min) or 0
		fill.Size = UDim2.fromScale(r, 1)
		knob.Position = UDim2.fromScale(r, 0.5)
		valLbl.Text = string.format("%g", v) .. (suffix or "")
		-- Saat UI dibangun, apply(default) hanya menampilkan nilai. Jangan
		-- panggil ACTION: kalau dipanggil lewat task.spawn, nilainya bisa
		-- mendarat BELAKANGAN dan menimpa pilihan pengguna.
		if not initializing then
			runAction(name, v)
		end
	end

	local dragging
	local function fromX(x)
		local w = bar.AbsoluteSize.X
		if w <= 0 then return end
		apply(min + (max - min) * math.clamp((x - bar.AbsolutePosition.X) / w, 0, 1))
	end
	local function setScroll(on)
		local sf = row:FindFirstAncestorOfClass("ScrollingFrame")
		if sf then sf.ScrollingEnabled = on end
	end
	track(hit.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			dragging = input
			setScroll(false)
			fromX(input.Position.X)
		end
	end))
	track(UIS.InputChanged:Connect(function(input)
		if not dragging then return end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or (t == Enum.UserInputType.Touch and input == dragging) then
			fromX(input.Position.X)
		end
	end))
	track(UIS.InputEnded:Connect(function(input)
		if not dragging then return end
		if input == dragging or (input.UserInputType == Enum.UserInputType.MouseButton1 and dragging.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = nil
			setScroll(true)
		end
	end))

	holdRepeat(left, function() apply((value or default) - step) end)
	holdRepeat(right, function() apply((value or default) + step) end)

	apply(default)
	initializing = false
	return {Set = apply, Get = function() return value end}
end

-- Pilihan bergilir dengan panah kiri/kanan. Nilai dikirim ke ACTIONS[name](teks, index)
local function selectRow(page, name, options, default)
	local row = rowBase(page)
	label(row, name, 13, C.muted, false, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.4, -12, 1, 0)})
	local right = arrowButton(row, ">", {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0)})
	local valLbl = label(row, "", 13, C.ink, true, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -36, 0.5, 0),
		Size = UDim2.fromOffset(70, 22), TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local left = arrowButton(row, "<", {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -110, 0.5, 0)})

	local idx
	local initializing = true
	local function set(i)
		i = ((i - 1) % #options) + 1
		if i == idx then return end
		idx = i
		valLbl.Text = tostring(options[i])
		-- Saat UI dibangun, set(default) hanya menampilkan nilai.
		-- Jangan panggil ACTION: lewat task.spawn nilainya bisa mendarat
		-- belakangan dan menimpa pilihan pengguna (bug nyata pada
		-- Raid Tier yang kembali ke 1).
		if initializing then return end
		runAction(name, options[i], i)
	end
	holdRepeat(left, function() set((idx or default) - 1) end)
	holdRepeat(right, function() set((idx or default) + 1) end)
	set(default)
	initializing = false
	return {Set = set, Get = function() return options[idx], idx end}
end

-- ------------------------------------------------------------
-- ------------------------------------------------------------
-- DROPDOWN INLINE (mekar di dalam baris)
-- ------------------------------------------------------------
-- Riwayat: dua percobaan sebelumnya gagal.
--   1. Panel di `win`  -> meleset, menimpa kartu KONTROL.
--   2. Panel di `gui`  -> tetap melayang, karena baris ada di dalam
--      ScrollingFrame sehingga koordinat layar tidak mengikuti scroll.
--   3. Modal terpusat   -> bukan yang diminta; pemain ingin dropdown.
--
-- Solusi yang tidak mungkin salah posisi: dropdown MEKAR DI DALAM baris.
-- Baris berubah dari tinggi 40 menjadi kartu yang memuat header + daftar
-- opsi. Karena masih elemen yang sama di dalam UIListLayout, baris di
-- bawahnya otomatis terdorong turun. Tidak ada koordinat layar, tidak ada
-- lapisan mengambang, tidak ada yang bisa menimpa kartu lain.
local dropdownOpen = nil

local function closeAllDropdowns()
	if dropdownOpen then
		local fn = dropdownOpen
		dropdownOpen = nil
		pcall(fn)
	end
end

local function dropdownRow(page, name, onOpen)
	-- Wadah yang ikut membesar mengikuti isi.
	rowCount[page] = (rowCount[page] or 0) + 1
	local box = new("Frame", {
		Parent = page, LayoutOrder = rowCount[page],
		BackgroundColor3 = C.card, Size = UDim2.new(1, 0, 0, 40),
		AutomaticSize = Enum.AutomaticSize.Y, ClipsDescendants = true,
	})
	corner(box, 8)
	new("UIListLayout", {
		Parent = box, Padding = UDim.new(0, 0),
		SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = Enum.FillDirection.Vertical,
	})

	-- Header: bagian yang selalu terlihat dan bisa diklik.
	local head = new("TextButton", {
		Parent = box, LayoutOrder = 1, BackgroundTransparency = 1, Text = "",
		Size = UDim2.new(1, 0, 0, 40),
	})
	hover(head, box, C.card, C.hover)
	label(head, name, 13, C.muted, false, {
		Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.38, -12, 1, 0),
	})
	local val = label(head, "-", 13, C.ink, true, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -34, 0.5, 0),
		Size = UDim2.new(0.6, -46, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local caret = label(head, "v", 12, C.muted, true, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(14, 22), TextXAlignment = Enum.TextXAlignment.Center,
	})

	-- Wadah daftar: disembunyikan saat tertutup, jadi tidak ikut dihitung
	-- AutomaticSize.
	local listWrap = new("Frame", {
		Parent = box, LayoutOrder = 2, Visible = false,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	new("UIPadding", {
		Parent = listWrap, PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	})
	local list = new("ScrollingFrame", {
		Parent = listWrap, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 28), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.line,
	})
	new("UIListLayout", {
		Parent = list, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
	})

	local api = { options = {}, value = "", _row = box, _list = list }

	local function setValue(text)
		api.value = text or ""
		val.Text = (api.value == "") and "-" or api.value
	end

	local function close()
		listWrap.Visible = false
		list.Size = UDim2.new(1, 0, 0, 28)
		-- Tinggi eksplisit, TIDAK bergantung AutomaticSize. Ini membuat
		-- tinggi baris pasti: 40 saat tertutup, 40 + tinggi daftar saat
		-- terbuka. Baris di bawahnya terdorong turun karena UIListLayout.
		box.Size = UDim2.new(1, 0, 0, 40)
		caret.Text = "v"
		if dropdownOpen == close then dropdownOpen = nil end
	end

	function api.SetOptions(opts)
		api.options = opts or {}
		local kids = list:GetChildren()
		for _, ch in ipairs(kids) do
			if ch:IsA("GuiButton") then ch:Destroy() end
		end

		if #api.options == 0 then
			local empty = new("TextButton", {
				Parent = list, BackgroundTransparency = 1, Text = "(kosong)",
				Font = Enum.Font.GothamMedium, TextSize = 12,
				TextColor3 = C.muted, Size = UDim2.new(1, 0, 0, 26),
				TextXAlignment = Enum.TextXAlignment.Left,
			})
			new("UIPadding", {Parent = empty, PaddingLeft = UDim.new(0, 8)})
			return
		end

		for i, text in ipairs(api.options) do
			local isCurrent = (tostring(text) == tostring(api.value))
			local btn = new("TextButton", {
				Parent = list, LayoutOrder = i,
				BackgroundColor3 = isCurrent and C.hover or C.panel,
				Text = tostring(text),
				Font = isCurrent and Enum.Font.GothamBold or Enum.Font.GothamMedium,
				TextSize = 12, TextColor3 = isCurrent and C.accent or C.ink,
				TextXAlignment = Enum.TextXAlignment.Left,
				Size = UDim2.new(1, 0, 0, 26),
			})
			corner(btn, 6)
			new("UIPadding", {Parent = btn, PaddingLeft = UDim.new(0, 8)})
			hover(btn, btn, isCurrent and C.hover or C.panel, C.hover)
			track(btn.MouseButton1Click:Connect(function()
				setValue(tostring(text))
				close()
				-- Susun ulang penanda "aktif" mengikuti pilihan baru.
				api.SetOptions(api.options)
				runAction(name, api.value)
			end))
		end
	end

	function api.Set(text)
		setValue(text)
		if api.options then api.SetOptions(api.options) end
	end

	function api.Get() return api.value end

	track(head.MouseButton1Click:Connect(function()
		if listWrap.Visible then close() return end
		closeAllDropdowns()

		if onOpen then
			local ok, opts = pcall(onOpen, api)
			if ok and type(opts) == "table" then api.SetOptions(opts) end
		end

		if #api.options == 0 then
			runAction(name, "")
			setValue("")
			return
		end

		-- Tinggi daftar mengikuti jumlah opsi, dibatasi agar tidak
		-- memanjang melebihi jendela.
		local shown = math.min(#api.options, 8)
		local listH = shown * 30
		list.Size = UDim2.new(1, 0, 0, listH)
		list.CanvasSize = UDim2.new(0, 0, 0, #api.options * 30)
		listWrap.Visible = true
		box.Size = UDim2.new(1, 0, 0, 40 + listH + 6)
		dropdownOpen = close
		caret.Text = "^"
	end))

	return api
end

-- Kartu profil: foto karakter + nama
local function profileHeader(page)
	rowCount[page] = rowCount[page] + 1
	local card = new("Frame", {
		Parent = page, LayoutOrder = rowCount[page], BackgroundColor3 = C.card,
		Size = UDim2.new(1, 0, 0, 84),
	})
	corner(card, 10)

	local av = new("Frame", {
		Parent = card, BackgroundColor3 = C.hover,
		Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(60, 60), ClipsDescendants = true,
	})
	corner(av, 10)
	local initial = label(av, string.upper(string.sub(LocalPlayer.DisplayName, 1, 1)), 22, C.muted, true, {
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local img = new("ImageLabel", {
		Parent = av, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		ScaleType = Enum.ScaleType.Crop,
		Image = "rbxthumb://type=AvatarBust&id=" .. LocalPlayer.UserId .. "&w=150&h=150",
	})
	local function checkLoaded()
		local ok, loaded = pcall(function() return img.IsLoaded end)
		if ok and loaded then initial.Visible = false end
	end
	track(img:GetPropertyChangedSignal("IsLoaded"):Connect(checkLoaded))
	checkLoaded()
	task.spawn(function()
		task.wait(4)
		if not gui.Parent then return end
		checkLoaded()
		if initial.Visible then
			local ok, res = pcall(function()
				return (Players:GetUserThumbAsync(LocalPlayer.UserId, Enum.ThumbnailType.AvatarBust, Enum.ThumbnailSize.Size150x150))
			end)
			if ok and res and gui.Parent then img.Image = res end
			task.wait(2)
			if gui.Parent then checkLoaded() end
		end
	end)

	label(card, LocalPlayer.DisplayName, 16, C.ink, true, {
		Position = UDim2.fromOffset(84, 20), Size = UDim2.new(1, -96, 0, 22),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	label(card, "@" .. LocalPlayer.Name, 12, C.muted, false, {
		Position = UDim2.fromOffset(84, 44), Size = UDim2.new(1, -96, 0, 18),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	return card
end

-- ===== ISI HALAMAN =====
-- Seluruh pembangunan isi halaman dibungkus do..end. Tujuannya agar
-- variabel lokal sementara (setFps, bPerf, setGame, dst) dilepas setelah
-- halaman selesai dibangun, sehingga jumlah lokal aktif di chunk utama
-- tidak melewati batas 200 milik Luau. Callback tetap berfungsi karena
-- menangkap nilai yang diperlukan sebagai upvalue.
do
local pProfil  = newPage("Profil")
local pGeneral = newPage("General")
local pCombat  = newPage("Combat")
local pSell    = newPage("Sell")
local pSetting = newPage("Setting")

local execName = "Unknown"
pcall(function()
	if identifyexecutor then
		local n, v = identifyexecutor()
		execName = tostring(n) .. (v and (" " .. tostring(v)) or "")
	end
end)

local Stats = game:GetService("Stats")
local function getPing()
	local ok, v = pcall(function() return Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	if ok and v then return math.floor(v + 0.5) end
	return nil
end

-- Profil: profil, performa, akun, server, script (isi General lama)
profileHeader(pProfil)

local bPerf = cardBox(pProfil, "Performa")
local setFps  = infoRow(bPerf, "FPS", "-")
local setPing = infoRow(bPerf, "Ping", "-")
local setMem  = infoRow(bPerf, "Memori", "-")
local setIn   = infoRow(bPerf, "Data masuk", "-")
local setOut  = infoRow(bPerf, "Data keluar", "-")

local bAkun = cardBox(pProfil, "Akun")
infoRow(bAkun, "User ID", LocalPlayer.UserId)
infoRow(bAkun, "Umur akun", LocalPlayer.AccountAge .. " hari")
infoRow(bAkun, "Membership", LocalPlayer.MembershipType.Name)
infoRow(bAkun, "Executor", execName)

local bServer = cardBox(pProfil, "Server")
local setGame = infoRow(bServer, "Game", "Memuat...")
infoRow(bServer, "Place ID", game.PlaceId)
infoRow(bServer, "Job ID", (game.JobId ~= "" and game.JobId) or "-")
local setPlayers = infoRow(bServer, "Pemain", "-")

task.spawn(function()
	local ok, info = pcall(function()
		return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
	end)
	if gui.Parent then
		setGame((ok and info and info.Name) or "-")
	end
end)

local bScript = cardBox(pProfil, "Script")
infoRow(bScript, "Script", "Auto The Forge")
infoRow(bScript, "Versi", "v1.0")
local setUptime = infoRow(bScript, "Uptime", "00:00:00")

-- General: setting gerak melayang + deteksi
local bMove = cardBox(pGeneral, "Pergerakan")
sliderRow(bMove, "Height", 0, 40, 1, cfg.glideHeight, " studs")
sliderRow(bMove, "Speed", 5, 120, 5, cfg.glideSpeed, " studs/s")
sliderRow(bMove, "Scan Area", 50, 500, 10, cfg.scanRadius, " studs")

local bDodge = cardBox(pGeneral, "Dodge")
toggleRow(bDodge, "Dodge saat HP habis", "General", cfg.dodge)
sliderRow(bDodge, "Dodge di HP", 5, 90, 5, cfg.dodgeHp, " %")
sliderRow(bDodge, "Dodge jarak", 10, 150, 10, cfg.dodgeDist, " studs")

local bFall = cardBox(pGeneral, "Anti Fall")
toggleRow(bFall, "Anti Fall", "General", cfg.antiFall)
sliderRow(bFall, "Batas jatuh", 50, 500, 25, cfg.fallLimit, " Y")
sliderRow(bFall, "Angkat ke", 0, 300, 10, cfg.fallLift, " Y")

-- Combat: on/off Asura + tier + statusnya
local bAsura = cardBox(pCombat, "Asura")
asuraToggleRef = toggleRow(bAsura, "Asura's", "Combat")
selectRow(bAsura, "Difficulty", TIERS, cfg.tier)

-- Raid: UI saja. Logika belum dipasang (tombol tidak memanggil mesin).
local bRaid = cardBox(pCombat, "Raid")
-- Mode dipilih lebih dulu: menentukan apakah script menyentuh portal
-- (Auto Raid) atau hanya bertarung (Raid Biasa).
selectRow(bRaid, "Mode", {"Raid Biasa", "Auto Raid"},
	cfg.autoRaid and 2 or 1)
raidToggleRef = toggleRow(bRaid, "Raid", "Combat", cfg.raid)
selectRow(bRaid, "Raid Tier", RAID_TIERS, cfg.raidTier)
toggleRow(bRaid, "Auto Retry", "Combat", cfg.raidRetry)
-- Jeda sebelum entry ulang (detik). Dipakai setelah mati maupun setelah
-- menang wave terakhir.
sliderRow(bRaid, "Jeda Retry", 0, 30, 1, cfg.retryDelay, " dtk")
-- Hanya berlaku untuk Auto Raid.
sliderRow(bRaid, "Target Tiket", 1, 7, 1, cfg.targetTiket, " tiket")

-- Status dipakai bersama oleh Asura dan Raid agar tidak makan ruang.
local bStat = cardBox(pCombat, "Status")
setModeText = infoRow(bStat, "Mode", "-")
setTiketText = infoRow(bStat, "Tiket", "-")
setStateText = infoRow(bStat, "State", "-")
setKillText = infoRow(bStat, "Boss defeated", "0")
setStatusText = infoRow(bStat, "Status", "-")
setLogText = infoRow(bStat, "Log", "-")

local bRun = cardBox(pCombat, "Kontrol")
buttonRow(bRun, "STOP DARURAT", function() arenaStop() end, true)

-- ------------------------------------------------------------
-- HALAMAN SELL
-- ------------------------------------------------------------
-- Mesin penjualan belum dipasang. Halaman ini hanya menyediakan kontrol
-- dan mencatat pilihan pengguna ke cfg, supaya logika bisa disambungkan
-- belakangan tanpa mengubah tata letak.
local bSell = cardBox(pSell, "Sell")
toggleRow(bSell, "Sell", "Sell", cfg.sellEnabled)

-- Membaca nama item dari Stash. Hanya NAMA, tidak ada penjualan.
local function loadRuneNames()
	local out = {}
	local stash = raid and raid.findStash and raid.findStash()
	if not stash then return out end
	for _, obj in ipairs(stash:GetDescendants()) do
		if obj:IsA("TextLabel") and obj.Name == "ItemName" then
			local nm = (obj.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
			if nm ~= "" then
				local low = string.lower(nm)
				-- Hanya nama yang benar-benar batu rune.
				if low:find("rune", 1, true) or low:find("batu", 1, true) then
					local dup = false
					for _, v in ipairs(out) do
						if v == nm then dup = true break end
					end
					if not dup then out[#out + 1] = nm end
				end
			end
		end
	end
	table.sort(out)
	return out
end

-- Deklarasi maju SEKALI. Closure dropdown di bawah menulis ke variabel
-- ini; baris info-nya dibuat setelah dropdown agar urutannya rapi
-- (kategori -> batu rune -> data). Versi lama mendeklarasikan ulang
-- dengan `local` kedua sehingga closure menulis ke fungsi kosong.
local setSellInfo = function() end

local sellCatRow = dropdownRow(bSell, "Kategori Item")
sellCatRow.SetOptions(SELL_CATEGORIES)
sellCatRow.Set(SELL_CATEGORIES[cfg.sellCategory] or SELL_CATEGORIES[1])

-- Baris pilihan batu rune, hanya tampil saat kategori "Batu Rune".
-- Daftar dibaca ULANG setiap dropdown dibuka, jadi tidak basi ketika
-- pemain baru memperoleh rune. Tombol MUAT tetap ada untuk memaksa
-- baca tanpa membuka dropdown.
local sellRuneRow = dropdownRow(bSell, "Batu Rune", function()
	local list = loadRuneNames()
	cfg.sellRunes = list
	if #list == 0 then
		setSellInfo("tidak ada rune (buka Stash)")
	else
		setSellInfo(string.format("%d rune", #list))
	end
	return list
end)
sellRuneRow.SetOptions(cfg.sellRunes)
sellRuneRow.Set(cfg.sellRune)

setSellInfo = infoRow(bSell, "Data rune", "belum dimuat")

local function applySellCategoryImpl(name)
	-- Kategori saat ini hanya satu, tetapi struktur ini menyiapkan
	-- penambahan kategori berikutnya.
	sellRuneRow._row.Visible = (name == "Batu Rune")
end
applySellCategory = applySellCategoryImpl
applySellCategory(SELL_CATEGORIES[cfg.sellCategory] or SELL_CATEGORIES[1])

buttonRow(bSell, "MUAT DAFTAR RUNE", function()
	local list = loadRuneNames()
	cfg.sellRunes = list
	sellRuneRow.SetOptions(list)
	if #list == 0 then
		setSellInfo("tidak ada rune (buka Stash)")
		logForge("Sell: tidak ada rune ditemukan di Stash")
	else
		setSellInfo(string.format("%d rune", #list))
		logForge(string.format("Sell: %d rune dimuat", #list))
	end
end)

buttonRow(bSell, "JUAL YANG DIPILIH", function()
	if not cfg.sellEnabled then
		logForge("Sell: aktifkan toggle Sell dulu")
		return
	end
	if cfg.sellRune == "" then
		logForge("Sell: belum ada batu rune yang dipilih")
		return
	end
	logForge("Sell: UI siap, mesin penjualan belum dipasang ("
		.. cfg.sellRune .. ")")
end)

infoRow(pSetting, "Tombol tampil/sembunyi", "RightShift")

-- Rejoin & state: status + tombol uji.
local bRejoin = cardBox(pSetting, "Rejoin")
toggleRow(bRejoin, "Auto Load saat Teleport", "Setting", cfg.rejoinOnTeleport)
local setRejoinUrl = infoRow(bRejoin, "URL script", "(belum diisi)")
local setRejoinMode = infoRow(bRejoin, "Mode tersimpan", "-")
infoRow(bRejoin, "State file", "forge_state.json")

buttonRow(bRejoin, "CEK STATE", function()
	local st = persist.read()
	if not st then
		setRejoinMode("(kosong)")
		logForge("State: belum ada file")
		return
	end
	setRejoinMode(tostring(st.mode or "-"))
	logForge(string.format("State: mode=%s tier=%s place=%s",
		tostring(st.mode), tostring(st.tier), tostring(st.place)))
end)

buttonRow(bRejoin, "HAPUS STATE", function()
	persist.clear()
	setRejoinMode("(kosong)")
	logForge("State dihapus")
end)

buttonRow(bRejoin, "UJI QUEUE", function()
	if persist.url == "" then
		logForge("Rejoin: URL belum diisi di baris SCRIPT_URL")
	else
		persist.queueRejoin()
	end
end)

-- Baca catatan boot lintas place. Ini pembeda utama:
--   * baris baru muncul setelah pindah place -> script benar-benar dijalankan
--     ulang, jadi masalahnya di auto-resume/state.
--   * baris tidak bertambah -> queue_on_teleport tidak menjalankan apa pun.
buttonRow(bRejoin, "CEK BOOT LOG", function()
	if not persist.available() then
		logForge("Boot log: file API tidak tersedia")
		return
	end
	local r = genv.readfile or _G.readfile
	local ok, data = pcall(r, "forge_boot.log")
	if not ok or type(data) ~= "string" or data == "" then
		logForge("Boot log: belum ada catatan")
		return
	end

	local lines = {}
	for line in string.gmatch(data, "[^\n]+") do lines[#lines + 1] = line end
	logForge("Boot log: " .. #lines .. " entri")
	for i = math.max(1, #lines - 4), #lines do
		logForge("  " .. lines[i])
	end
end)

-- Tampilkan status URL saat ini (diisi lewat kode, bukan UI).
if persist.url ~= "" then
	setRejoinUrl(persist.url)
else
	setRejoinUrl("(isi SCRIPT_URL di kode)")
end

-- ===== LOGIKA UTAMA =====
setPage = function(name)
	for n, p in pairs(pages) do p.Visible = (n == name) end
	for n, item in pairs(nav) do item.SetActive(n == name) end
	titleLabel.Text = name
	-- Modal pemilih menempel pada layar, bukan pada halaman. Tutup agar
	-- tidak tertinggal saat pindah halaman.
	if closeAllDropdowns then closeAllDropdowns() end
end
for _, name in ipairs(navOrder) do
	track(nav[name].Button.MouseButton1Click:Connect(function() setPage(name) end))
end

local collapsed = false
local function setCollapsed(v)
	collapsed = v
	local w = v and RAIL_W or SIDE_W
	tween(sidebar, {Size = UDim2.new(0, w, 1, 0)}, 0.18)
	tween(content, {Position = UDim2.new(0, w, 0, 0), Size = UDim2.new(1, -w, 1, 0)}, 0.18)
	wordmark.Visible = not v
	subtitle.Visible = not v
	for _, fn in ipairs(railCallbacks) do fn(v) end
	collapseBtn.Text = v and ">>" or "<<"
	collapseBtn.TextXAlignment = v and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
	collapsePad.PaddingLeft = UDim.new(0, v and 0 or 12)
end
track(collapseBtn.MouseButton1Click:Connect(function() setCollapsed(not collapsed) end))

-- Uptime, FPS, ping, memori, jaringan, jumlah pemain
do
	local t0, frames, acc = os.clock(), 0, 0
	track(RunService.Heartbeat:Connect(function(dt)
		frames = frames + 1
		acc = acc + dt
		if acc >= 0.5 then
			setFps(math.floor(frames / acc + 0.5) .. " FPS")
			local ping = getPing()
			setPing(ping and (ping .. " ms") or "-")

			local okM, mem = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
			setMem(okM and string.format("%d MB", mem) or "-")
			local okI, kin = pcall(function() return Stats.DataReceiveKbps end)
			setIn(okI and kin and string.format("%.1f KB/s", kin) or "-")
			local okO, kout = pcall(function() return Stats.DataSendKbps end)
			setOut(okO and kout and string.format("%.1f KB/s", kout) or "-")

			local s = math.floor(os.clock() - t0)
			setUptime(string.format("%02d:%02d:%02d", math.floor(s / 3600), math.floor(s / 60) % 60, s % 60))
			setPlayers(#Players:GetPlayers() .. " / " .. Players.MaxPlayers)
			frames, acc = 0, 0
		end
	end))
end

-- RightShift
track(UIS.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		setOpen(not win.Visible)
	end
end))

-- STOP DARURAT lewat keyboard: END.
--
-- Ini penting karena saat engine menyerang, klik mouse bisa terpakai
-- sehingga tombol STOP di layar sulit dijangkau. Tombol END selalu bisa
-- dipakai, tanpa menyentuh mouse sama sekali.
track(UIS.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == Enum.KeyCode.End then
		if arenaStop then pcall(arenaStop) end
		setStatus("STOP darurat (END)")
		logForge("STOP darurat via tombol END")
	end
end))

-- Unload
local alive = true
local function unload()
	if not alive then return end
	alive = false

	-- Matikan KEDUA mesin. Sebelumnya hanya arenaStop yang dipanggil,
	-- sehingga loop raid tetap hidup setelah script dimuat ulang.
	-- Akibatnya setiap eksekusi baru menambah satu mesin lagi dan game
	-- menjadi lag parah (penyebab "lokal aman, loadstring lag").
	if raidStop then pcall(raidStop) end
	if arenaStop then pcall(arenaStop) end

	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	-- table.clear hanya ada di Luau; jaga kompatibilitas.
	if table.clear then
		table.clear(conns)
	else
		for i = #conns, 1, -1 do conns[i] = nil end
	end
	pcall(function() gui:Destroy() end)
	if genv.__OrvixUnload == unload then genv.__OrvixUnload = nil end
end
genv.__OrvixUnload = unload

buttonRow(pSetting, "Unload UI", unload, true)
end -- tutup do: isi halaman + monitor

-- ============================================================
-- MESIN ARENA ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ diadaptasi dari engine Kill Asura `orvix.lua`
-- Mulai aktif saat karakter SUDAH di dalam arena Asura.
-- ============================================================

local RUNNING = false
local engineToken = 0
local attacking = false
local lastSwingAt = 0

local BOSS_PATTERN = "asura"
local BOSS_MIN_HEALTH = 5000
local BOSS_MAX_HEALTH = 1e9

local SPAWN_TIMEOUT = 20
local RETURN_TIMEOUT = 20

-- Acuan posisi portal di pulau utama. Dipakai HANYA sebagai pembanding
-- jarak untuk membedakan "di arena" dan "sudah kembali ke pulau".
-- Arena berada di pulau terpisah, jadi jarak ke titik ini melonjak >600
-- saat karakter di arena (heuristik yang sama dipakai engine lama).
local PORTAL_POS = Vector3.new(90.762, 128.2, 226.069)
local RETURN_MAX_DISTANCE = 600

local phaseName = "TUNGGU_SPAWN"
local kills = 0
local spawnWaitStart = 0
local respawnStart = 0
local phase1Max = nil
local arenaPos = nil
local trackedBoss = nil
local lastTeleportPos = nil

logForge = function(msg)
	local line = os.date("%H:%M:%S", os.time()) .. "  " .. msg
	print("[FORGE] " .. line)
	if setLogText then setLogText(line) end
	-- Salin ke file agar bisa diperiksa meski print() tidak masuk log
	-- Roblox (Madium tidak meneruskannya ke file).
	pcall(persist.debug, msg)
end

local function setPhase(p)
	phaseName = p
	if setStateText then setStateText(p) end
end

setStatus = function(s)
	if setStatusText then setStatusText(s) end
end

local function getRoot()
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return nil end
	return char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

local function fmtHealth(v)
	if v == math.huge then return "inf" end
	if v ~= v then return "nan" end
	return tostring(math.floor(v))
end

local function findBoss(rootPos, radius)
	local best, bestDist = nil, radius
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= LocalPlayer.Character then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0
				and string.find(string.lower(obj.Name), BOSS_PATTERN, 1, true) then
				local maxHealth = hum.MaxHealth
				if maxHealth >= BOSS_MIN_HEALTH and maxHealth < BOSS_MAX_HEALTH then
					local part = obj:FindFirstChild("HumanoidRootPart") or obj:FindFirstChild("Head")
					if part then
						local d = (rootPos - part.Position).Magnitude
						if d < bestDist then
							best, bestDist = obj, d
						end
					end
				end
			end
		end
	end
	return best, bestDist
end

local function bossPart(boss)
	if not boss then return nil end
	return boss:FindFirstChild("HumanoidRootPart") or boss:FindFirstChild("Head")
end

local function bossHum(boss)
	if not boss then return nil end
	return boss:FindFirstChildOfClass("Humanoid")
end

-- Validasi referensi boss yang sudah dipegang, tanpa memindai workspace.
-- Full scan hanya dilakukan bila referensi ini tidak valid, sehingga saat
-- menyerang (4 tick/detik) tidak ada GetDescendants berulang.
local function isValidBoss(boss, rootPos)
	if not boss or not boss.Parent then return false end
	local hum = bossHum(boss)
	if not hum or hum.Health <= 0 then return false end
	local part = bossPart(boss)
	if not part then return false end
	return (rootPos - part.Position).Magnitude <= cfg.scanRadius
end

local function resolveBoss(rootPos)
	if isValidBoss(trackedBoss, rootPos) then
		return trackedBoss
	end
	return findBoss(rootPos, cfg.scanRadius)
end

-- ---------- GLIDE (MELAYANG MENGHAMPIRI BOS) ----------
-- Karakter TIDAK di-teleport. Sebuah AlignPosition menarik karakter menuju
-- titik di atas bos. Pengaturan:
--   Height  -> tinggi hover di atas bos
--   Speed   -> MaxVelocity AlignPosition (studs/detik)
--
-- AlignPosition (dengan RigidityEnabled=false) melambat sendiri saat
-- mendekati target, jadi karakter berhenti tepat di titik hover tanpa
-- berayun. BodyVelocity dengan kecepatan konstan sudah dicoba dan gagal:
-- karakter meleset melewati bos lalu berbalik bolak-balik.
local glideAlign = nil
local glideOri = nil
local glideAttach = nil
local glideActive = false

local function stopGlide()
	glideActive = false
	if glideAlign then pcall(function() glideAlign:Destroy() end) end
	glideAlign = nil
	if glideOri then pcall(function() glideOri:Destroy() end) end
	glideOri = nil
	if glideAttach then pcall(function() glideAttach:Destroy() end) end
	glideAttach = nil
end

-- Orientasi menghadap ke bawah yang STABIL dan TANPA ROLL.
--
-- Kenapa tidak memakai CFrame.Angles(-90, yaw, 0):
-- CFrame.Angles menerapkan rotasi sumbu X lebih dulu, lalu Y. Kombinasi
-- itu menyisipkan komponen ROLL, sehingga karakter terlihat miring
-- (kanan ke atas, kiri ke bawah). Sudah terbukti di game.
--
-- Solusi: susun basis rotasi secara eksplisit dengan fromMatrix.
--   LookVector (arah pandang) = (0,-1,0)  -> lurus ke bawah
--   Right  = horizontal, diputar oleh yaw  -> sumbu kanan tetap mendatar
--   Up     = horizontal, tegak lurus Right -> tidak ada roll
--   Back   = (0,1,0)
-- Dengan Up selalu mendatar (Y=0), kemiringan mustahil muncul.
local glideYaw = 0

local function faceDownCFrame(rootPos, bossPos)
	local flat = Vector3.new(bossPos.X - rootPos.X, 0, bossPos.Z - rootPos.Z)
	if flat.Magnitude > 2 then
		local atan2 = math.atan2 or math.atan
		glideYaw = atan2(-flat.X, -flat.Z)
	end

	local c, s = math.cos(glideYaw), math.sin(glideYaw)
	local right = Vector3.new(c, 0, -s)
	local up = Vector3.new(-s, 0, -c)
	local back = Vector3.new(0, 1, 0)

	local ok, cf = pcall(function()
		return CFrame.fromMatrix(rootPos, right, up, back)
	end)
	if ok and cf then return cf end

	-- Fallback: rotasi Euler. Bisa sedikit miring, tapi hanya dipakai
	-- bila fromMatrix tidak tersedia.
	local ok2, cf2 = pcall(function()
		return CFrame.Angles(0, glideYaw, 0) * CFrame.Angles(math.rad(-90), 0, 0)
	end)
	if ok2 and cf2 then return cf2 end
	return nil
end

-- Dipanggil tiap tick. Mengembalikan true bila sudah dekat bos.
local function glideToBoss(root, hum, bossPos)
	if not cfg.glide then return false end
	if not root or not hum then return false end

	local height = math.clamp(cfg.glideHeight, 0, 40)
	local speed = math.clamp(cfg.glideSpeed, 1, 400)

	local goal = bossPos + Vector3.new(0, height, 0)
	local delta = goal - root.Position
	local horizontal = Vector3.new(delta.X, 0, delta.Z).Magnitude

	if not glideAlign or glideAlign.Parent ~= root then
		stopGlide()

		hum.PlatformStand = true
		hum.AutoRotate = false

		glideAttach = Instance.new("Attachment")
		glideAttach.Name = "ForgeGlideAttach"
		glideAttach.Parent = root

		glideAlign = Instance.new("AlignPosition")
		glideAlign.Name = "ForgeGlide"
		glideAlign.Mode = Enum.PositionAlignmentMode.OneAttachment
		glideAlign.Attachment0 = glideAttach
		glideAlign.MaxForce = 1e6
		glideAlign.MaxVelocity = speed
		glideAlign.Responsiveness = 40
		glideAlign.RigidityEnabled = false
		glideAlign.ApplyAtCenterOfMass = true
		glideAlign.Position = goal
		glideAlign.Parent = root

		if cfg.faceDown then
			glideOri = Instance.new("AlignOrientation")
			glideOri.Name = "ForgeGlideFacing"
			glideOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
			glideOri.Attachment0 = glideAttach
			glideOri.MaxTorque = 1e6
			glideOri.Responsiveness = 50
			glideOri.RigidityEnabled = false
			local cf = faceDownCFrame(root.Position, bossPos)
			if cf then glideOri.CFrame = cf end
			glideOri.Parent = root
		end

		glideActive = true
	end

	-- Perbarui target tiap tick: bos bisa bergerak.
	--
	-- Orientasi TIDAK diperbarui tiap tick. Memperbarui CFrame memakai
	-- root.Position yang sedang bergerak membuat sudut yaw berubah terus
	-- dan karakter tampak berkedip/berputar. Yaw sudah dikunci saat glide
	-- dimulai, jadi cukup dipasang sekali.
	glideAlign.MaxVelocity = speed
	glideAlign.Position = goal

	-- "Sudah dekat" diukur HORIZONTAL saja.
	--
	-- BUG yang pernah terjadi: syaratnya juga memeriksa abs(delta.Y) <= 4,
	-- padahal delta.Y dihitung terhadap titik hover setinggi Height. Saat
	-- karakter melayang sedikit di atas/bawah target (selalu terjadi karena
	-- physics), syarat itu gagal terus -> karakter melayang tetapi TIDAK
	-- PERNAH dianggap engaged, sehingga senjata tidak diayun.
	local engaged = horizontal <= cfg.engageRange
	return engaged
end

-- ---------- SENJATA & AYUNAN ----------
-- Fakta dari pengujian dan perbandingan dengan orvix.lua:
--   * Tool bernama "Weapon" HANYA berisi Script, tanpa RemoteEvent.
--   * cara orvix.lua menyerang: tool:Activate() + FireServer remote
--     (bila ada) + VirtualInputManager klik. Tidak memakai mouse OS.
--
-- Karena VIM mengirim input SINTETIS ke dalam game dan tidak menggeser
-- kursor OS, ayunan TIDAK perlu diblokir saat jendela tidak fokus.
-- Dulu ada pengaman fokus di sini; itu sebabnya serangan berhenti saat
-- kursor dipindah ke display lain. Pengaman itu dihapus.
--
-- Semua helper dikumpulkan dalam satu tabel `weapon` supaya jumlah
-- variabel lokal di chunk utama tidak melewati batas 200 milik Luau.
local weapon = {}

function weapon.held()
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return nil end
	return char:FindFirstChildOfClass("Tool")
end

-- Turunkan senjata. Dipakai sebelum teleport: Tool yang terhunus membuat
-- server menolak perpindahan.
function weapon.unequip()
	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function() hum:UnequipTools() end)
	end
end

-- Utamakan nama senjata; hindari tool tambang.
-- BUG yang pernah terjadi: kata kunci "axe" juga cocok dengan "Pickaxe",
-- sehingga Pickaxe ikut terpilih sebagai senjata. Sekarang "axe" hanya
-- diterima bila namanya memang axe dan BUKAN pickaxe.
function weapon.findInBackpack()
	local bp = LocalPlayer and LocalPlayer:FindFirstChild("Backpack")
	if not bp then return nil end
	local fallback = nil
	for _, obj in ipairs(bp:GetChildren()) do
		if obj:IsA("Tool") then
			local n = string.lower(obj.Name)
			local isPick = n:find("pick", 1, true) or n:find("drill", 1, true)
				or n:find("mining", 1, true)
			if not isPick then
				if n:find("weapon", 1, true) or n:find("sword", 1, true)
					or n:find("blade", 1, true) or n:find("scythe", 1, true)
					or n:find("great", 1, true) or n:find("katana", 1, true) then
					return obj
				end
				if not fallback then fallback = obj end
			end
		end
	end
	return fallback
end

-- Equip senjata. PENTING: jangan pernah menukar tool yang sudah terpegang.
--
-- BUG yang pernah terjadi: setiap tick engine memanggil equip; karena
-- Tool yang terpegang dianggap bukan senjata (mis. Pickaxe terpilih lebih
-- dulu), engine terus menukar tool -> karakter "kedip-kedip" dan berganti
-- senjata terus-menerus.
--
-- Sekarang tool yang sudah terpegang DIPERTAHANKAN, kecuali memang bukan
-- kandidat senjata dan ada senjata lain di Backpack.
function weapon.equip()
	local held = weapon.held()
	if held then
		local n = string.lower(held.Name)
		local isPick = n:find("pick", 1, true) or n:find("drill", 1, true)
			or n:find("mining", 1, true)
		if not isPick then
			-- Sudah memegang senjata yang sah: jangan tukar.
			return held
		end
	end

	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return held end

	local tool = weapon.findInBackpack()
	if not tool then return held end
	if held and tool == held then return held end

	pcall(function() hum:EquipTool(tool) end)
	task.wait(0.25)

	-- Bila tool yang dipegang masih bukan senjata (mis. Pickaxe), turunkan
	-- dulu sebelum equip. Tanpa ini, weapon.held() terus mengembalikan
	-- Pickaxe dan equip dipanggil berulang-ulang pada tick berikutnya.
	local now = weapon.held()
	if now and now ~= tool then
		local nn = string.lower(now.Name)
		if nn:find("pick", 1, true) or nn:find("drill", 1, true)
			or nn:find("mining", 1, true) then
			pcall(function() hum:UnequipTools() end)
			task.wait(0.15)
			pcall(function() hum:EquipTool(tool) end)
			task.wait(0.2)
		end
	end

	return weapon.held() or tool
end

-- Titik klik ayunan. Disamakan dengan orvix.lua: bawah-tengah 0.78 lebih
-- dulu, karena panel biasanya berdiri di tengah/bawah 0.6.
-- Titik klik ayunan.
--
-- BUG LAG: versi lama menelusuri SELURUH PlayerGui (GetDescendants) setiap
-- kali dipanggil. Di The Forge, PlayerGui berisi ratusan/ribuan elemen
-- (announcement, backpack, hotbar, boss bar, dsb). Fungsi ini dipanggil
-- 4x/detik oleh serangan, jadi pemindaian besar itu berulang terus dan
-- membuat frame tersendat ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ persis "lag saat membunuh mob".
--
-- Sekarang hasil pemindaian di-cache 2 detik. Titik klik jarang berubah,
-- jadi tidak perlu dihitung ulang tiap ayunan.
local pointCache = { at = -999, x = 0, y = 0 }

function weapon.point()
	local now = os.clock()
	if now - pointCache.at < 2 then
		return pointCache.x, pointCache.y
	end

	local cam = workspace.CurrentCamera
	local v = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
	local points = {
		{v.X * 0.5, v.Y * 0.78},
		{v.X * 0.78, v.Y * 0.70},
		{v.X * 0.22, v.Y * 0.70},
		{v.X * 0.5, v.Y * 0.50},
	}

	local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
	local function blocked(x, y)
		if not playerGui then return false end
		-- Batasi kedalaman agar tidak menelusuri seluruh pohon GUI.
		local function walk(node, depth)
			if depth > 6 then return false end
			for _, obj in ipairs(node:GetChildren()) do
				if obj:IsA("GuiObject") and obj.Visible and obj.AbsoluteSize.X > 4 then
					local p, s = obj.AbsolutePosition, obj.AbsoluteSize
					if x >= p.X and x <= p.X + s.X and y >= p.Y and y <= p.Y + s.Y then
						return true
					end
				end
				if walk(obj, depth + 1) then return true end
			end
			return false
		end
		return walk(playerGui, 0)
	end

	local rx, ry = points[1][1], points[1][2]
	for _, pt in ipairs(points) do
		if not blocked(pt[1], pt[2]) then
			rx, ry = pt[1], pt[2]
			break
		end
	end

	pointCache.at, pointCache.x, pointCache.y = now, rx, ry
	return rx, ry
end


-- Ayunan: disamakan dengan orvix.lua yang sudah terbukti aman dan
-- mengayun di game ini.
--
-- Orvix memakai tiga hal sekaligus, bukan salah satu:
--   1. tool:Activate()            -> memicu event Activated tool
--   2. remote:FireServer()        -> remote serangan di dalam Tool (bila ada)
--   3. VIM SendMouseButtonEvent   -> klik sintetis di titik bebas panel
--
-- VIM TIDAK memindahkan kursor OS. Itu sebabnya orvix terasa aman.
-- Cache remote serangan per Tool.
--
-- Versi lama memanggil tool:GetDescendants() SETIAP ayunan (4x/detik).
-- Senjata seperti Hell Slayer punya ratusan part, sehingga pemindaian itu
-- mahal dan ikut menyebabkan lag. Daftar remote sekarang diambil sekali
-- per Tool, lalu dipakai ulang selama Tool-nya sama.
local swingCacheTool, swingCacheRemotes = nil, nil

local function weaponRemotes(tool)
	if swingCacheTool == tool and swingCacheRemotes then
		return swingCacheRemotes
	end
	local list = {}
	for _, remote in ipairs(tool:GetDescendants()) do
		if remote:IsA("RemoteEvent") then
			list[#list + 1] = remote
		end
	end
	swingCacheTool, swingCacheRemotes = tool, list
	return list
end

-- ------------------------------------------------------------
-- REMOTE SERANGAN: ToolActivated
-- ------------------------------------------------------------
-- Log scan pemain membuktikan remote serangan yang sebenarnya:
--
--   OUT ToolActivated [RemoteFunction] x8  "Weapon", <nil>
--
-- Remote ini BUKAN di dalam Tool (Tool hanya berisi Script), jadi
-- weaponRemotes() selalu kosong dan serangan tidak pernah terkirim.
-- Sekarang ToolActivated dicari di tempat yang mungkin, lalu dipanggil
-- langsung dengan argumen yang sama seperti klik manual.
--
-- Pencarian dicache: hanya sekali per Tool, tidak tiap ayunan.
local toolActivatedRemote = nil
-- Mulai dari -999, bukan 0: os.clock() dimulai dari angka kecil, sehingga
-- nilai 0 membuat pencarian PERTAMA dianggap "baru saja dicari" dan
-- langsung dilewati tanpa mencari.
local toolActivatedSearchedAt = -999

local function findToolActivated()
	-- PENTING: jangan memakai RS di sini. Variabel RS dideklarasikan jauh
	-- setelah fungsi ini (dekat mesin portal), sehingga di sini nilainya
	-- masih nil dan pencarian selalu gagal. Ambil service langsung.
	local replicated = game:GetService("ReplicatedStorage")

	-- Kalau sudah ketemu, pakai terus selama masih valid.
	if toolActivatedRemote and toolActivatedRemote.Parent then
		return toolActivatedRemote
	end
	-- Hasil "tidak ketemu" TIDAK boleh di-cache selamanya: remote bisa
	-- dibuat belakangan (setelah teleport / masuk raid). Cari ulang
	-- maksimal sekali tiap 3 detik.
	local now = os.clock()
	if now - (toolActivatedSearchedAt or 0) < 3 then
		return toolActivatedRemote
	end
	toolActivatedSearchedAt = now

	local roots = { replicated, workspace }
	local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
	if pg then roots[#roots + 1] = pg end

	for _, root in ipairs(roots) do
		pcall(function()
			local direct = root:FindFirstChild("ToolActivated", true)
			if direct and direct:IsA("RemoteFunction") then
				toolActivatedRemote = direct
			end
		end)
		if toolActivatedRemote then break end

		pcall(function()
			for _, obj in ipairs(root:GetDescendants()) do
				if obj.Name == "ToolActivated"
					and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
					toolActivatedRemote = obj
					break
				end
			end
		end)
		if toolActivatedRemote then break end
	end
	return toolActivatedRemote
end

-- Panggil remote serangan. Tool adalah nama Tool yang dipegang.
function weapon.fireToolActivated(tool)
	local remote = findToolActivated()
	if not remote then return false end
	local name = tool and tool.Name or "Weapon"
	local ok = pcall(function()
		if remote:IsA("RemoteFunction") then
			local sent, ret = pcall(function() return remote:InvokeServer(name, nil) end)
			if not sent then
				warn("[FORGE] ToolActivated InvokeServer error: " .. tostring(ret))
			end
		else
			remote:FireServer(name, nil)
		end
	end)
	return ok
end

-- Dipakai sekali untuk memberi tahu apakah remote serangan ditemukan.
function weapon.hasToolActivated()
	return findToolActivated() ~= nil
end

function weapon.swing()
	local tool = weapon.held()

	if tool then
		pcall(function() tool:Activate() end)
		for _, remote in ipairs(weaponRemotes(tool)) do
			pcall(function() remote:FireServer() end)
		end
	end

	local vim = game:GetService("VirtualInputManager")
	if not vim then return true end

	local x, y = weapon.point()
	pcall(function()
		vim:SendMouseMoveEvent(x, y, game)
		vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
		vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
	end)
	return true
end

-- Melepas state melayang dan memulihkan humanoid. Hanya menyentuh
-- ChangeState bila PlatformStand memang aktif, supaya karakter yang
-- sedang berdiri normal tidak tersentak maju.
local function clearHover()
	local hum = getHumanoid()
	local root = getRoot()
	stopGlide()
	if hum then
		if hum.PlatformStand then
			hum.PlatformStand = false
			hum.AutoRotate = true
			pcall(function() hum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
		end
	end
	if root then
		pcall(function()
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end)
	end
end

-- Teleport yang memindahkan SELURUH model sekaligus.
--
-- Versi lama hanya meng-anchor HumanoidRootPart lalu mengubah CFrame-nya.
-- Untuk lompatan ratusan stud (portal -> Tugu -> arena), bagian tubuh lain
-- tertinggal di tempat lama dan karakter bisa tampak hilang/terbelah,
-- karena sambungan (Motor6D/Weld) dipaksa merentang. PivotTo memindahkan
-- seluruh model sebagai satu unit.
local function teleportTo(pos)
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return false end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return false end

	local ok = pcall(function() char:PivotTo(CFrame.new(pos)) end)

	if not ok then
		-- Fallback: anchor root seperti versi lama.
		pcall(function() root.Anchored = true end)
		ok = pcall(function() root.CFrame = CFrame.new(pos) end)
		task.wait(0.05)
		pcall(function() root.Anchored = false end)
	end

	if not ok then
		logForge("Teleport: gagal memindahkan karakter")
		return false
	end

	pcall(function()
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end)

	-- Verifikasi: karakter harus masih utuh dan benar-benar berpindah.
	-- Bila server menariknya kembali (ditolak karena combat/anti-cheat),
	-- selisih posisi akan besar dan kita laporkan gagal, bukan diam-diam.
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
end

local function distanceToPortal(root)
	if not root then return math.huge end
	return (root.Position - PORTAL_POS).Magnitude
end

-- "Sudah kembali ke pulau" = karakter bergerak sangat jauh dari titik tempat
-- bos pertama terlihat. Arena berada di pulau terpisah, jadi perpindahannya
-- besar (ratusan stud). Ini tidak bergantung pada koordinat portal.
local function movedAwayFromArena(root)
	if not arenaPos or not root then return false end
	return (root.Position - arenaPos).Magnitude > 400
end

-- ============================================================
-- RUTE PORTAL + MASUK ARENA
-- Path remote mengikuti yang sudah terverifikasi di orvix.lua:
--   WaypointService.RF.RequestTeleport("Asura's Temple")
--   PartyService.RF.CreateParty("Asura's Incarnate") -> true/false
--   PartyService.RF.SetTier(n)
--   PartyService.RF.Activate()
--   BossSpawnService.RE.ArenaReady(uuid)
-- ============================================================

local RS = game:GetService("ReplicatedStorage")
local PORTAL_TOLERANCE = 50

-- Cari remote berdasarkan nama, tanpa menebak path persis. Knit membuat
-- ulang folder Service saat respawn, jadi path di-cache tetapi divalidasi.
local cachedTeleportRemote = nil
local function findTeleportRemote()
	if cachedTeleportRemote and cachedTeleportRemote.Parent then
		return cachedTeleportRemote
	end
	cachedTeleportRemote = nil

	local candidates = {}
	for _, obj in ipairs(RS:GetDescendants()) do
		if obj.Name == "RequestTeleport"
			and (obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction")) then
			candidates[#candidates + 1] = obj
		end
	end
	if #candidates == 0 then return nil end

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

	cachedTeleportRemote = candidates[1]
	return candidates[1]
end

local function generateUUID()
	local template = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
	return (string.gsub(template, "[xy]", function(c)
		local v = (c == "x") and math.random(0, 0xF) or math.random(8, 0xB)
		return string.format("%x", v)
	end))
end

local function unequipWeapon()
	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function() hum:UnequipTools() end)
	end
end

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

-- Rute ke depan portal. true bila karakter berada di dekat portal.
local function gotoPortal(token)
	local root = getRoot()
	if not root then return false end

	if distanceToPortal(root) <= PORTAL_TOLERANCE then
		return true
	end

	local startPos = root.Position
	local tpRemote = findTeleportRemote()
	local arrived = false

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

		if not arrived then
			if isLikelyInCombat() then
				-- Senjata masih terhunus membuat server menolak teleport
				-- selamanya. Turunkan dulu, tunggu jeda combat, lalu coba lagi
				-- pada pemanggilan berikutnya.
				unequipWeapon()
				setStatus("Teleport ditolak (combat), menurunkan senjata...")
				logForge("Portal: teleport ditolak, senjata diturunkan")
				task.wait(3)
				return false
			end
			logForge("Portal: teleport tidak terdeteksi, fallback CFrame Tugu")
			teleportTo(Vector3.new(144.4, 126.7, 145.7))
		end
	else
		logForge("Portal: RequestTeleport tidak ditemukan, CFrame langsung")
	end

	task.wait(0.3)
	if not RUNNING or engineToken ~= token then return false end

	setStatus("Menuju portal...")
	teleportTo(PORTAL_POS)
	task.wait(0.4)

	local final = getRoot()
	if final and distanceToPortal(final) > PORTAL_TOLERANCE then
		local dist = distanceToPortal(final)
		logForge(string.format("Portal: terlempar ke spawn, %.0f studs", dist))
		setStatus(string.format("Terlempar ke spawn (%.0f), ulang rute...", dist))
		return false
	end
	return true
end

-- Masuk arena. Nilai balik:
--   "ok"       berhasil masuk
--   "cooldown" ditolak server
--   "retry"    perlu ulang rute
--   "config"   remote tidak ditemukan (bukan cooldown)
--   "aborted"  dihentikan pengguna
local function enterArena(token)
	setStatus("Sinkronisasi 1.5s...")
	task.wait(1.5)
	if not RUNNING or engineToken ~= token then return "aborted" end

	local root = getRoot()
	if root and distanceToPortal(root) > PORTAL_TOLERANCE then
		return "retry"
	end

	local shared = RS:FindFirstChild("Shared")
	local packages = shared and shared:FindFirstChild("Packages")
	local knit = packages and packages:FindFirstChild("Knit")
	local services = knit and knit:FindFirstChild("Services")
	local partyService = services and services:FindFirstChild("PartyService")
	local RF = partyService and partyService:FindFirstChild("RF")

	if not RF then
		logForge("Arena: PartyService.RF tidak ditemukan")
		return "config"
	end

	local createRemote = RF:FindFirstChild("CreateParty")
	if not createRemote then
		logForge("Arena: CreateParty tidak ditemukan")
		return "config"
	end

	setStatus("Mengetuk pintu arena...")
	local success, done, response = false, false, nil
	task.spawn(function()
		local ok, resp = pcall(function()
			return createRemote:InvokeServer("Asura's Incarnate")
		end)
		if ok then
			response = resp
			if resp == true then success = true end
		else
			logForge("Arena: CreateParty error " .. tostring(resp))
		end
		done = true
	end)

	local deadline = os.clock() + 5
	while not done and os.clock() < deadline do
		if not RUNNING or engineToken ~= token then return "aborted" end
		task.wait(0.1)
	end

	if not success then
		logForge("Arena: CreateParty ditolak (" .. tostring(response) .. ")")
		return "cooldown"
	end

	local check = getRoot()
	if check and distanceToPortal(check) > PORTAL_TOLERANCE then
		logForge("Arena: terlempar setelah CreateParty")
		return "retry"
	end

	local tier = math.clamp(math.floor(cfg.tier or 4), 1, 4)
	logForge("Arena: pilih tier " .. tier)
	local setTierRemote = RF:FindFirstChild("SetTier")
	if setTierRemote then
		for t = 1, tier do
			pcall(function() setTierRemote:InvokeServer(t) end)
			task.wait(0.2)
		end
	end

	local activateRemote = RF:FindFirstChild("Activate")
	if activateRemote then
		pcall(function() activateRemote:InvokeServer() end)
	end
	task.wait(1)

	setStatus("Masuk arena...")
	local bossService = services and services:FindFirstChild("BossSpawnService")
	local bossRE = bossService and bossService:FindFirstChild("RE")
	local arenaReady = bossRE and bossRE:FindFirstChild("ArenaReady")
	if arenaReady then
		pcall(function() arenaReady:FireServer(generateUUID()) end)
	end

	return "ok"
end

-- Cooldown: reset tiap menit kelipatan 10 mengikuti jam dunia.
local function cooldownRemaining()
	local now = os.time()
	local m = tonumber(os.date("%M", now)) or 0
	local s = tonumber(os.date("%S", now)) or 0
	return (600 - ((m % 10) * 60 + s)) % 600
end

local function waitCooldown(token)
	local loggedAt = nil

	while RUNNING and engineToken == token do
		local remain = cooldownRemaining()
		if remain <= 0 then
			-- Beri jeda kecil setelah cooldown habis.
			--
			-- Tanpa ini ada risiko mahal: bila kita memanggil CreateParty
			-- tepat pada detik pergantian dan server masih menolak, siklus
			-- akan menunggu 10 MENIT LAGI. Dua detik jeda jauh lebih murah.
			logForge("Cooldown selesai, mencoba masuk lagi")
			task.wait(2)
			return
		end

		-- Bos bisa muncul lebih awal (mis. arena baru dibuka atau setelah
		-- OFF/ON). Jangan tidur membuta: bila bos sudah terlihat, langsung
		-- lanjut tarung daripada menunggu cooldown yang tidak relevan.
		local root = getRoot()
		if root and findBoss(root.Position, cfg.scanRadius) then
			logForge("Cooldown dibatalkan: bos sudah terlihat")
			return
		end

		-- Auto Raid: begitu tiket cukup, TIDAK ada alasan menunggu
		-- cooldown Asura. Bukti log pemain 02:49:42: setelah Asura mati
		-- dan tiket bertambah, script tetap "menunggu cooldown" lalu
		-- menyerang Asura lagi, padahal seharusnya langsung berangkat
		-- raid. Cooldown hanya relevan bila tiket masih kurang.
		if raid and raid.farmGoalReached and raid.farmGoalReached() then
			logForge("Cooldown dibatalkan: tiket sudah cukup untuk raid")
			return
		end

		-- Catat sekali saat mulai, lalu tiap menit. Sebelumnya penantian
		-- 6 menit ini tidak menghasilkan log sama sekali, sehingga dari
		-- luar terlihat seolah script berhenti.
		if loggedAt == nil or math.floor(remain / 60) ~= loggedAt then
			loggedAt = math.floor(remain / 60)
			local resume = os.date("%H:%M", os.time() + remain)
			logForge(string.format(
				"Cooldown Asura: sisa %d:%02d (coba lagi ~%s)",
				math.floor(remain / 60), remain % 60, resume))
		end

		setStatus(string.format("Cooldown bos %d:%02d",
			math.floor(remain / 60), remain % 60))
		task.wait(1)
	end
end


-- ---------- UTIL ----------
local function antiFall(root)
	if not cfg.antiFall or not root then return end
	local limit = math.max(1, tonumber(cfg.fallLimit) or 100)
	if root.Position.Y < -limit then
		local lift = math.max(0, tonumber(cfg.fallLift) or 50)
		logForge(string.format(
			"Anti fall: Y=%.0f < -%d, diangkat ke Y=%d",
			root.Position.Y, limit, lift))
		teleportTo(Vector3.new(root.Position.X, lift, root.Position.Z))
	end
end

local function dodgeFrom(root, targetPos)
	local dir = root.Position - targetPos
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 0.01 then dir = Vector3.new(0, 0, 1) end
	local dist = math.max(1, tonumber(cfg.dodgeDist) or 40)
	teleportTo(root.Position + dir.Unit * dist + Vector3.new(0, 10, 0))
end

-- ---------- LOOP PERTARUNGAN ----------
-- Mengembalikan "kill" bila bos terbukti mati (karakter kembali ke pulau),
-- atau "fail" bila harus mengulang rute.
local function fightLoop(token)
	spawnWaitStart = os.clock()
	phase1Max = nil
	trackedBoss = nil
	lastTeleportPos = nil
	arenaPos = nil
	setPhase("TUNGGU_SPAWN")
	logForge("Pertarungan dimulai, menunggu bos di arena")

	while RUNNING and engineToken == token and gui.Parent do
		local root = getRoot()
		local hum = getHumanoid()

		if not root or not hum then
			setStatus("Menunggu karakter...")
			task.wait(1)
		elseif hum.Health <= 0 then
			-- clearHover HANYA saat pertama kali masuk state mati, bukan
			-- setiap dtk. Memanggilnya berulang menolkan kecepatan terus
			-- dan membuat karakter tersentak setelah respawn.
			if phaseName ~= "KARAKTER_MATI" then
				setPhase("KARAKTER_MATI")
				setStatus("Karakter mati, menunggu respawn...")
				logForge("Karakter mati, menunggu respawn")
				clearHover()
			end
			attacking = false
			task.wait(1)
		else
			antiFall(root)

			-- Setelah respawn dari state mati, mulai ulang dari scan awal
			-- tetapi PERTAHANKAN phase1Max supaya transisi fase 2 yang
			-- sudah terjadi tidak salah dibaca sebagai fase 1 lagi.
			if phaseName == "KARAKTER_MATI" then
				trackedBoss = nil
				lastTeleportPos = nil
				spawnWaitStart = os.clock()
				setPhase("TUNGGU_SPAWN")
				logForge("Karakter hidup lagi, memindai bos dari awal")
			end

			-- Dodge: menjauh saat HP karakter rendah.
			-- Ambang HP diatur slider "Dodge di HP".
			local dodgePct = math.clamp(tonumber(cfg.dodgeHp) or 25, 1, 99) / 100
			if cfg.dodge and hum.Health / math.max(hum.MaxHealth, 1) < dodgePct then
				local bossNow = findBoss(root.Position, cfg.scanRadius)
				local bp = bossPart(bossNow)
				if bp then
					dodgeFrom(root, bp.Position)
					setStatus(string.format("Dodge aktif (HP karakter %.0f%%)",
						(hum.Health / math.max(hum.MaxHealth, 1)) * 100))
					task.wait(0.5)
				else
					task.wait(0.2)
				end
			else
				local boss, _ = resolveBoss(root.Position)

				if phaseName == "TUNGGU_SPAWN" then
					if boss then
						local bh = bossHum(boss)
						trackedBoss = boss
						-- Simpan titik arena saat bos pertama terlihat. Dipakai
						-- untuk mengenali "karakter sudah dipindah ke pulau".
						if not arenaPos then
							arenaPos = root.Position
						end
						if phase1Max and bh and bh.MaxHealth > phase1Max * 1.5 then
							-- Boss muncul lagi dalam fase 2 (transisinya tidak
							-- sempat tertangkap sebelum model dihapus).
							setPhase("FIGHT_FASE_2")
							logForge(string.format(
								"Boss muncul lagi di fase 2: %s (MaxHealth %s)",
								boss.Name, fmtHealth(bh.MaxHealth)))
						else
							phase1Max = bh and bh.MaxHealth or nil
							setPhase("FIGHT_FASE_1")
							logForge(string.format("Boss terdeteksi: %s (MaxHealth %s)",
								boss.Name, fmtHealth(phase1Max or 0)))
						end
					elseif os.clock() - spawnWaitStart > SPAWN_TIMEOUT then
						setStatus("Boss tidak muncul, ulangi rute...")
						logForge("Boss tidak muncul dalam " .. SPAWN_TIMEOUT .. " detik")
						return "fail"
					else
						setStatus("Menunggu boss spawn...")
						task.wait(1)
					end

				elseif phaseName == "FIGHT_FASE_1" or phaseName == "FIGHT_FASE_2" then
					if not boss then
						-- Bos tidak terlihat dalam radius. Periksa referensi
						-- terakhir: kalau masih hidup, berarti hanya menjauh
						-- (terkena knockback / lari) -> kejar, JANGAN anggap mati.
						local stillAlive = trackedBoss ~= nil
							and trackedBoss.Parent ~= nil
							and (function()
								local h = bossHum(trackedBoss)
								return h and h.Health > 0
							end)()

						if stillAlive then
							-- Boss masih hidup tapi di luar radius scan.
							-- Jangan teleport: karakter dibiarkan di tempat,
							-- pengguna yang mengatur posisi sendiri.
							setStatus("Boss di luar radius, mendekat manual...")
							task.wait(0.5)
						else
							-- Model benar-benar dihapus. Bisa berarti transisi
							-- fase (model baru dibuat) atau bos mati (server
							-- akan memindahkan karakter ke pulau utama).
							-- PRD: pembeda andal = TELEPORT PULANG, jadi jangan
							-- putuskan kill di sini.
							clearHover()
							attacking = false
							trackedBoss = nil
							lastTeleportPos = nil
							respawnStart = os.clock()
							setPhase("TUNGGU_RESPAWN")
							logForge("Boss hilang, menunggu model baru atau teleport pulang")
						end
					else
						trackedBoss = boss
						local bh = bossHum(boss)
						local bp = bossPart(boss)
						if bh then
						end

						-- Deteksi transisi: MaxHealth naik jadi 2x fase 1.
						if bh and phase1Max and bh.MaxHealth > phase1Max * 1.5
							and phaseName == "FIGHT_FASE_1" then
							setPhase("FIGHT_FASE_2")
							logForge(string.format(
								"Transisi fase 2: MaxHealth %s -> %s",
								fmtHealth(phase1Max), fmtHealth(bh.MaxHealth)))
						end

						-- Fase 1 juga bisa selesai bila HP <= 25% (tanpa MaxHealth berubah).
						if phaseName == "FIGHT_FASE_1" and bh and phase1Max
							and bh.Health <= phase1Max * 0.25 then
							setPhase("FIGHT_FASE_2")
							logForge(string.format("HP boss %.0f%% -> fase 2",
								(bh.Health / phase1Max) * 100))
						end

						-- Melayang menghampiri bos bila di luar jangkauan.
						if bp then
							local dx, dz = root.Position.X - bp.Position.X, root.Position.Z - bp.Position.Z
							local horizontal = math.sqrt(dx * dx + dz * dz)
							local engaged = false

							if cfg.glide then
								engaged = glideToBoss(root, hum, bp.Position)
							end

							-- Pegang senjata begitu mendekat, supaya siap ayun.
							local tool = nil
							if cfg.autoWeapon then
								tool = weapon.equip()
							end

							if engaged then
								-- Sudah di atas bos: ayun bila diizinkan.
								if cfg.autoSwing then
									if not tool then
										setStatus(phaseName .. ": senjata tidak ditemukan di Backpack")
									else
										if os.clock() - lastSwingAt >= cfg.swingDelay then
											lastSwingAt = os.clock()
											weapon.swing()
										end
										setStatus(string.format("%s: menyerang %s (%s)",
											phaseName, boss.Name, tool.Name))
									end
								else
									setStatus(string.format("%s: %s (HP %s/%s, siap serang)",
										phaseName, boss.Name,
										fmtHealth(bh and bh.Health or 0),
										fmtHealth(bh and bh.MaxHealth or 0)))
								end
								task.wait(0.05)
							else
								setStatus(string.format("%s: %s (HP %s/%s, jarak %d)",
									phaseName, boss.Name,
									fmtHealth(bh and bh.Health or 0),
									fmtHealth(bh and bh.MaxHealth or 0),
									math.floor(horizontal)))
								task.wait(0.08)
							end
						else
							setStatus(phaseName .. ": " .. boss.Name .. " (posisi tidak terbaca)")
							task.wait(0.3)
						end
					end

				elseif phaseName == "TUNGGU_RESPAWN" then
					-- Bos bisa muncul lagi (fase 2 / model dibuat ulang) atau
					-- karakter sudah dipindah server ke pulau utama (kill).
					-- clearHover cukup sekali saat masuk state; memanggilnya
					-- tiap 0,5 detik menolkan kecepatan terus-menerus dan
					-- membuat karakter tersentak/berjalan.
					attacking = false
					local elapsed = os.clock() - respawnStart
					local homeDistance = distanceToPortal(root)
					-- Utamakan acuan titik arena (pasti benar). Koordinat portal
					-- hanya dipakai bila titik arena belum tercatat.
					local wentHome
					if arenaPos then
						wentHome = movedAwayFromArena(root)
					else
						wentHome = homeDistance < RETURN_MAX_DISTANCE
					end

					if boss then
						-- Bos hidup mengalahkan sinyal lain: jangan pernah
						-- menghitung kill saat masih ada bos.
						local bh = bossHum(boss)
						local isPhase2 = bh and phase1Max and bh.MaxHealth > phase1Max * 1.5
						trackedBoss = boss
						if isPhase2 then
							setPhase("FIGHT_FASE_2")
							logForge("Boss muncul lagi di fase 2, lanjut serang")
						else
							setPhase("FIGHT_FASE_1")
							logForge("Boss muncul lagi (fase 1), lanjut serang")
						end
					elseif wentHome then
						kills = kills + 1
						setPhase("SELESAI")
						if setKillText then setKillText(kills) end
						logForge(string.format(
							"Boss defeated (total %d), kembali ke pulau (jarak portal %.0f)",
							kills, homeDistance))
						return "kill"
					elseif elapsed > RETURN_TIMEOUT then
						-- Tidak ada bos baru dan karakter tidak pindah. Kill
						-- TIDAK dihitung: satu-satunya bukti sah adalah
						-- teleport pulang (PRD).
						setPhase("SELESAI")
						setStatus("Timeout: bos hilang, teleport pulang tidak terdeteksi")
						logForge(string.format(
							"Timeout %.0fs: bos hilang tanpa teleport pulang (kill tidak dihitung)",
							elapsed))
						return "fail"
					else
						setStatus(string.format(
							"Menunggu bos/teleport pulang (%.0fs)...", elapsed))
						task.wait(0.5)
					end
				end
			end
		end
	end

	attacking = false
	clearHover()
	return "fail"
end

-- ============================================================
-- SIKLUS PENUH: portal -> masuk arena -> tarung -> cooldown -> ulang
-- ============================================================
local function fullCycle(token)
	local attempts = 0

	while RUNNING and engineToken == token and gui.Parent do
		attempts = attempts + 1

		-- Catat tiket SEBELUM tarung. Ini pembanding untuk mengetahui
		-- apakah hadiah Asura benar-benar sudah masuk setelah kill.
		-- (Farm Asura: tier 4 menjatuhkan 3-4 tiket per match.)
		local tiketSebelum
		if raid and raid.tiket then
			tiketSebelum = raid.tiket
		elseif raid and raid.tiketNow then
			tiketSebelum = raid.tiketNow()
		end

		-- 1. Sudah di arena? Kalau ya, langsung tarung.
		setPhase("SCAN_AWAL")
		local root = getRoot()
		local bossHere = root and findBoss(root.Position, cfg.scanRadius)
		if bossHere then
			logForge("Bos sudah terlihat, langsung tarung")
			local result = fightLoop(token)
			if result == "kill" then
				setPhase("COOLDOWN")
				-- Tunggu tiket BENAR-BENAR bertambah (drop 3-4 tiket per
				-- match tier 4, dan hadiahnya tidak selalu masuk seketika).
				if raid and raid.waitTicketGain then
					raid.waitTicketGain(tiketSebelum, 20)
				end
				if raid and raid.farmGoalReached and raid.farmGoalReached() then
					logForge("Farm Asura: tiket cukup, tidak menunggu cooldown")
					break
				end
				logForge("Kill selesai, menunggu cooldown")
				waitCooldown(token)
			elseif result == "fail" then
				local remain = cooldownRemaining()
				if remain > 0 then
					setPhase("TUNGGU_COOLDOWN")
					logForge(string.format(
						"Tarung gagal, cooldown %d:%02d",
						math.floor(remain / 60), remain % 60))
					waitCooldown(token)
				end
			end
		else
			-- 2. Rute portal.
			setPhase("KE_PORTAL")
			if not gotoPortal(token) then
				setStatus("Gagal mencapai portal, ulangi...")
				task.wait(3)
			else
				-- 3. Masuk arena.
				setPhase("BUKA_UI")
				local result = enterArena(token)

				if result == "aborted" or not (RUNNING and engineToken == token) then
					break
				elseif result == "config" then
					setStatus("PartyService belum siap, ulangi...")
					logForge("PartyService belum siap")
					task.wait(3)
				elseif result == "retry" then
					setStatus("Terlempar, ulangi rute...")
					task.wait(1)
				elseif result == "cooldown" then
					-- 4. Cooldown: tunggu menit kelipatan 10.
					setPhase("TUNGGU_COOLDOWN")
					logForge("Bos cooldown, menunggu menit kelipatan 10")
					waitCooldown(token)
				elseif result == "ok" then
					setPhase("TUNGGU_TELEPORT")
					logForge("Masuk arena, menunggu teleport sistem")
					task.wait(3)
					if not (RUNNING and engineToken == token) then break end

					-- 5. Tarung.
					local fight = fightLoop(token)
					if fight == "kill" then
						setPhase("COOLDOWN")
						-- Tunggu tiket BENAR-BENAR bertambah. Drop tier 4
						-- adalah 3-4 tiket dan bisa masuk beberapa detik
						-- setelah bos hilang, jadi membaca sekali tepat
						-- setelah kill hampir selalu mendapat angka lama.
						if raid and raid.waitTicketGain then
							raid.waitTicketGain(tiketSebelum, 20)
						end
						-- Bila tiket sudah cukup, siklus Asura berhenti di
						-- sini: Auto Raid akan lanjut ke raid.
						if raid and raid.farmGoalReached and raid.farmGoalReached() then
							logForge("Farm Asura: tiket cukup, tidak menunggu cooldown")
							break
						end
						logForge("Kill selesai, menunggu cooldown")
						waitCooldown(token)
					elseif fight == "fail" then
						-- Bos tidak muncul / hilang tanpa bukti mati. Jendela
						-- arena kemungkinan sudah terpakai, jadi tunggu
						-- kelipatan 10 menit berikutnya dulu sebelum mengetuk
						-- pintu lagi. Ini mencegah spam CreateParty.
						local remain = cooldownRemaining()
						if remain > 0 then
							setPhase("TUNGGU_COOLDOWN")
							logForge(string.format(
								"Gagal masuk/tarung, cooldown %d:%02d",
								math.floor(remain / 60), remain % 60))
							waitCooldown(token)
						end
					end
				end
			end
		end

		if not (RUNNING and engineToken == token) then break end
		if attempts > 1000 then
			logForge("Batas percobaan tercapai, berhenti")
			break
		end
		task.wait(1)
	end
end


-- ============================================================
-- RAID ENGINE ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ siklus wave berbasis mob
-- ------------------------------------------------------------
-- Alur yang diminta:
--   1. Di arena raid, pindai mob terdekat.
--   2. Terbang menghampiri, lalu serang saat sudah dekat.
--   3. Mob habis -> berhenti menyerang, turun dan BERDIRI DI TANAH.
--   4. Standby 3 detik, lalu pindai lagi.
--   5. Ulangi sampai wave 10.
--   6. Karakter mati -> berhenti menyerang, berhenti melayang,
--      kembali ke mode standby (tidak memaksa serang).
--
-- Berbeda dari v2: di sini wave dihitung dari SIKLUS MOB HABIS,
-- bukan dibaca dari UI/atribut game. Satu siklus "mob habis -> jeda 3 dtk"
-- menaikkan wave satu langkah.
-- ============================================================

local RAID_KEYWORDS = {
	"zombie", "delver", "bomber", "skeleton", "deathaxe", "rogue", "elite",
	"blight", "reaper", "slime", "blazing", "crystal", "diamond", "prismarine",
	"orc", "yeti", "cthulhu", "chuthlu", "golem", "demonic", "mountain",
	"ape", "panda", "oni", "hellbringer", "abyssal", "watcher",
}

-- "asura" SENGAJA TIDAK ADA di daftar di atas.
--
-- Bukti bug nyata (forge_debug.log):
--   00:20:59  Transisi fase 2: MaxHealth 200000 -> 400000
--   00:21:10  Auto Raid: tiket 7 >= 7, berangkat
--   00:21:10  Raid: mob terlihat, lewati rute masuk
--   00:21:13  Raid target: Asura's Incarnate54
--
-- Karakter masih di arena Asura; karena "asura" ada di daftar kata kunci,
-- BOS ASURA dianggap mob raid. Rute masuk raid dilewati, farm Asura
-- dimatikan di tengah fase 2, dan mesin raid malah menyerang bos Asura.
-- Akibatnya Asura tidak pernah mati dan tiket tidak bertambah.
--
-- Nama mob raid yang benar-benar terlihat di log pemain: Zombie, Brute,
-- EliteZombie, Delver, Blazing Slime, Axe Skeleton, Blight Pyromancer,
-- Reaper, Diamond Spider, Crystal Golem, Elite Orc, Skeleton Pirate, Yeti,
-- Prismarine Spider, Demonic Queen Spider, Spirit Golem, Brute/Pale Oni,
-- Hellbringer, Samurai Ape, Monk Panda. Tidak ada "asura".

-- `raid` sudah dideklarasikan maju di atas (dekat ACTIONS) agar tombol UI
-- bisa memakainya. Di sini hanya mengisi tabel itu.
raid = {
	scanInterval = 0.4,
	tolerance = 15,
	maxHeightDiff = 2000,
	landDist = 6,
	tick = 1 / 30,

	-- Auto retry. Dipicu oleh LAYAR HASIL (RaidRewards), bukan wave.
	retryTryAt = 0,      -- kapan Retry dicoba
	retryDeadline = 0,   -- batas menunggu respons Retry
	retryPending = false,
	retryPhase = "idle", -- idle | voting | done
	retryCooldownAt = 0,
	retryWindowEnd = 0,
	retryClicked = false,
	retrySentAt = 0,
	running = false,
	token = 0,
	target = nil,
	attacking = false,
	lastSearchAt = 0,
	alignPos = nil,
	alignOri = nil,
	attach = nil,
	noclipConn = nil,
	charsCache = nil,

	-- ---------- RUTE MASUK RAID ----------
	-- Dari raid/ALUR_MASUK_RAID.md (sudah diuji dan berhasil).
	--
	-- Karakter dipindahkan ke checkpoint dulu, baru ke portal, baru
	-- CreateParty/SetTier/Activate. Dipakai saat kamu menyalakan Raid
	-- dari pulau utama, bukan saat sudah berada di arena.
	checkpointName = "Raids",
	activity = "Tower Of Hell",
	-- Place pulau utama. Dipakai Auto Raid untuk kembali setelah tiket
	-- habis, supaya Stash bisa dibaca lagi dan siklus berulang.
	islandPlaceId = 74414241680540,
	portalPos = Vector3.new(214.06, 84.13, -680.58),
	checkpointPos = Vector3.new(200.87, 82.39, -622.09),
	-- Toleransi DIPISAH. Checkpoint dan portal hanya 60 studs terpisah;
	-- bila toleransi "sudah di portal" 50, karakter di checkpoint sudah
	-- dianggap sampai portal sehingga CFrame tidak pernah dijalankan.
	portalTolerance = 12,
	teleportTolerance = 50,
	checkpointTimeout = 10,
	entryPhase = "idle",   -- idle | checkpoint | portal | masuk | selesai | gagal
	entryToken = 0,
	-- Gerbang: pertarungan belum dimulai sampai rute masuk selesai DAN
	-- jeda lewat. Tanpa ini, raid.step berjalan saat karakter masih di
	-- portal dan PivotTo mendarat bertabrakan dengan rute masuk.
	entryDone = false,
	battleAt = 0,
	entryDelay = 3,        -- detik jeda setelah masuk arena
}

local function raidClearHover()
	if raid.alignPos then pcall(function() raid.alignPos:Destroy() end) end
	if raid.alignOri then pcall(function() raid.alignOri:Destroy() end) end
	if raid.attach then pcall(function() raid.attach:Destroy() end) end
	raid.alignPos, raid.alignOri, raid.attach = nil, nil, nil
end

-- ---------- AUTO RETRY RAID ----------
-- Alur yang diminta:
--   1. Karakter mati ATAU raid menang sampai wave terakhir.
--   2. Tunggu 10 detik (tombol Retry biasanya muncul setelah jeda ini).
--   3. Panggil RaidService.RF.Vote("Retry").
--   4. Bila tidak ada respons / masih di layar mati, Retry dianggap gagal
--      (kemungkinan tiket habis) -> keluar lewat GoToIsland().
--
-- Remote dicari berdasarkan nama, bukan path tetap, karena Knit membuat
-- ulang folder Service.
-- Cari remote berdasarkan nama.
--
-- Bukti dari game: Vote('Retry') mengembalikan true tetapi raid tidak
-- restart, dan tidak ada RaidRestarted. Artinya remote "Vote" yang kita
-- panggil BUKAN remote yang dipakai tombol Retry. Bisa jadi ada beberapa
-- objek bernama Vote, atau letaknya bukan di RaidService.RF.
--
-- Sekarang pencarian menyeluruh: cari di semua RemoteFunction/RemoteEvent
-- bernama sama, urutkan berdasarkan yang paling "raid", lalu kembalikan
-- yang pertama ditemukan. Path dicatat agar bisa diperiksa di log.
local raidRemoteCache = {}

local function raidRemoteFindAll(name)
	local found = {}
	local seen = {}

	local function consider(obj, why)
		if not obj or seen[obj] then return end
		seen[obj] = true
		found[#found + 1] = { obj = obj, why = why }
	end

	local shared = RS and RS:FindFirstChild("Shared")
	local packages = shared and shared:FindFirstChild("Packages")
	local knit = packages and packages:FindFirstChild("Knit")
	local services = knit and knit:FindFirstChild("Services")

	-- 1. Lokasi yang paling mungkin: RaidService.RF
	local raidService = services and services:FindFirstChild("RaidService")
	local rf = raidService and raidService:FindFirstChild("RF")
	if rf then consider(rf:FindFirstChild(name), "RaidService.RF") end

	-- 2. Semua folder RF di dalam Services
	if services then
		pcall(function()
			for _, svc in ipairs(services:GetChildren()) do
				local f = svc:FindFirstChild("RF")
				if f then
					consider(f:FindFirstChild(name), svc.Name .. ".RF")
				end
			end
		end)
	end

	-- 3. Upaya terakhir: seluruh ReplicatedStorage
	if RS then
		pcall(function()
			for _, obj in ipairs(RS:GetDescendants()) do
				if obj.Name == name
					and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
					consider(obj, "RS")
				end
			end
		end)
	end

	return found
end

local function raidRemote(name)
	if raidRemoteCache[name] then
		local cached = raidRemoteCache[name]
		if cached.Parent then return cached end
		raidRemoteCache[name] = nil
	end

	local list = raidRemoteFindAll(name)
	if #list == 0 then return nil end

	-- Catat semua kandidat sekali, supaya kelihatan bila ada duplikat.
	if #list > 1 and not raidRemoteCache["logged_" .. name] then
		raidRemoteCache["logged_" .. name] = true
		local parts = {}
		for _, item in ipairs(list) do
			pcall(function()
				parts[#parts + 1] = item.why .. "=" .. item.obj:GetFullName()
			end)
		end
		logForge(string.format("Remote '%s': %d kandidat -> %s",
			name, #list, table.concat(parts, " | ")))
	end

	local chosen = list[1].obj
	raidRemoteCache[name] = chosen
	return chosen
end

-- ------------------------------------------------------------
-- RUTE MASUK RAID
-- ------------------------------------------------------------
-- Sumber: raid/ALUR_MASUK_RAID.md ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ sudah diuji dan berhasil.
--
-- Tiga fase:
--   checkpoint : RequestTeleport("Raids")   -> tiba di (200.87, 82.39, -622.09)
--   portal     : PivotTo ke (214.06, 84.13, -680.58)  (~60 studs)
--   masuk      : CreateParty("Tower Of Hell") -> SetTier(1..N) -> Activate()
--
-- Karakter dipindahkan dua tahap karena server menolak lompatan jauh.
-- Checkpoint adalah titik antara yang sah menurut server.

-- Cari part checkpoint sebagai cadangan bila koordinat tidak dipakai.
-- Tidak dipanggil selama checkpointPos terisi.
local CHECKPOINT_HINTS = { "raids", "raid", "tugu", "temple", "statue" }

local function raidFindCheckpointPart()
	local root = getRoot()
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("BasePart") or obj:IsA("ProximityPrompt") then
			local n = string.lower(obj.Name)
			local pn = obj.Parent and string.lower(obj.Parent.Name) or ""
			for _, hint in ipairs(raid.checkpointHints) do
				if string.find(n, hint, 1, true) or string.find(pn, hint, 1, true) then
					if obj:IsA("ProximityPrompt") then
						local part = obj.Parent
						if part and part:IsA("BasePart") and root then
							return part.Position
						end
					else
						return obj.Position
					end
				end
			end
		end
	end
	return nil
end

-- Jarak ke portal raid.
-- Apakah kita SUDAH berada di place arena raid?
--
-- Ini pemeriksaan paling murah dan paling andal. game.PlaceId tidak
-- berubah selama kita di arena, sedangkan mob bisa belum spawn atau
-- sedang mati. Dulu "sudah di arena" ditebak dari mob terlihat, sehingga
-- setelah masuk arena tapi mob belum muncul, script mengulang rute
-- teleport dan gagal karena karakter sudah di arena.
--
-- Dibandingkan sebagai ANGKA: game.PlaceId kadang terbaca float
-- (84980181568016.0), sehingga perbandingan string bisa gagal.
function raid.inRaidPlace()
	local here = tonumber(game.PlaceId)
	local want = tonumber(cfg.raidPlaceId)
	return here ~= nil and want ~= nil and here == want
end

-- Apakah karakter sedang di ARENA ASURA (bukan di pulau)?
--
-- PENTING: arena Asura berada di PLACE YANG SAMA dengan pulau utama.
-- Bukti dari log pemain 00:21:10: saat bos Asura fase 2 masih hidup,
-- Stash berhasil terbaca "7/7" ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ menu itu hanya ada di pulau. Artinya
-- PlaceId TIDAK cukup untuk membedakan pulau dan arena Asura.
--
-- JARAK KE PORTAL JUGA TIDAK BISA DIPAKAI.
-- Log pemain 01:08:44: karakter duduk di pulau, tetapi script melaporkan
--   "Tiket: di luar pulau/arena, nilai tidak diketahui"
-- karena jarak ke portal Asura (90.762, 128.2, 226.069) melebihi ambang
-- 600 stud. Area pulau sendiri membentang lebih jauh dari itu, sehingga
-- ambang ini salah dan memblokir seluruh siklus.
--
-- Pembeda yang benar: BOS ASURA YANG HIDUP. Bos itu hanya ada saat
-- karakter benar-benar berada di arena Asura, dan nama serta ukuran
-- healthnya sudah dikenal (Asura's Incarnate, >= 5000 HP).
function raid.asuraBossAlive(radius)
	local root = getRoot()
	if not root then return false end

	-- Pemindaian workspace itu mahal dan fungsi ini dipanggil berkala
	-- (loop tiket + gerbang Auto Raid). Cache 1 detik sudah cukup:
	-- perpindahan place tidak terjadi dalam hitungan milidetik.
	local now = os.clock()
	if raid.asuraAliveCache ~= nil and now - (raid.asuraAliveAt or 0) < 1 then
		return raid.asuraAliveCache, raid.asuraAliveObj
	end

	local r = radius or 2000
	local found, foundObj = false, nil
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= LocalPlayer.Character then
			local name = string.lower(obj.Name)
			if name:find("asura", 1, true) or name:find("incarnate", 1, true) then
				local hum = obj:FindFirstChildOfClass("Humanoid")
				local part = obj:FindFirstChild("HumanoidRootPart") or obj:FindFirstChild("Head")
				if hum and part and hum.Health > 0
					and hum.MaxHealth >= 5000
					and (root.Position - part.Position).Magnitude <= r then
					found, foundObj = true, obj
					break
				end
			end
		end
	end

	raid.asuraAliveAt = now
	raid.asuraAliveCache = found
	raid.asuraAliveObj = foundObj
	return found, foundObj
end

function raid.inAsuraArena()
	if raid.inRaidPlace() then return false end
	return (raid.asuraBossAlive()) == true
end

-- Apakah karakter berada di PULAU UTAMA?
--
-- Auto Raid hanya boleh berangkat dari pulau. Syaratnya:
--   1. PlaceId sama dengan place pulau.
--   2. Tidak ada bos Asura hidup (kalau ada, kita di arena Asura).
--
-- Sengaja TIDAK memakai jarak ke portal: area pulau jauh lebih luas dari
-- ambang jarak mana pun yang aman, dan salah tebak di sini menghentikan
-- seluruh siklus.
function raid.onIsland()
	local here = tonumber(game.PlaceId)
	if here == nil then return false end
	if raid.inRaidPlace() then return false end
	local island = tonumber(raid.islandPlaceId)
	if island ~= nil and here ~= island then return false end
	return not raid.inAsuraArena()
end

function raid.distanceToPortal()
	local root = getRoot()
	if not root or not raid.portalPos then return math.huge end
	return (root.Position - raid.portalPos).Magnitude
end

-- Fase 1: minta teleport ke checkpoint.
-- Nilai balik: true bila sudah di checkpoint/portal, false bila gagal.
function raid.gotoCheckpoint()
	local root = getRoot()
	if not root then return false end

	-- Sudah di portal? Hanya bisa dicek bila koordinat portal diketahui.
	if raid.portalPos and raid.distanceToPortal() <= raid.portalTolerance then
		logForge("Raid: sudah di portal, lewati checkpoint")
		return true
	end

	local tp = raidRemote("RequestTeleport")
	local startPos = root.Position

	if tp then
		logForge("Raid: RequestTeleport(" .. raid.checkpointName .. ")")
		pcall(function()
			if tp:IsA("RemoteFunction") then
				local okR, ret = pcall(function()
					return tp:InvokeServer(raid.checkpointName)
				end)
				if okR then
					logForge("Raid: RequestTeleport -> " .. tostring(ret))
				end
			else
				tp:FireServer(raid.checkpointName)
			end
		end)
	else
		logForge("Raid: RequestTeleport tidak ada, pakai CFrame checkpoint")
	end

	-- Bukti berhasil = posisi bergeser, bukan nilai balik remote.
	local arrived = false
	local deadline = os.clock() + raid.checkpointTimeout
	while os.clock() < deadline do
		if not raid.running then return false end
		local cur = getRoot()
		if cur and (cur.Position - startPos).Magnitude > 50 then
			arrived = true
			break
		end
		task.wait(0.1)
	end

	if not arrived then
		-- Combat menghalangi teleport: turunkan senjata, ulangi nanti.
		local char = LocalPlayer and LocalPlayer.Character
		if char and char:FindFirstChildOfClass("Tool") then
			pcall(function() weapon.unequip() end)
			logForge("Raid: teleport ditolak (combat), senjata diturunkan")
			return false
		end

		local cp = raid.checkpointPos or raidFindCheckpointPart()
		if cp then
			logForge("Raid: fallback CFrame ke checkpoint")
			teleportTo(cp)
		end
	end

	task.wait(0.3)
	return true
end

-- Fase 2: dari checkpoint ke depan portal.
function raid.gotoPortal()
	if not raid.portalPos then
		logForge("Raid: portalPos belum diisi")
		return false
	end

	local root = getRoot()
	if not root then return false end

	if raid.distanceToPortal() <= raid.portalTolerance then
		return true
	end

	logForge(string.format("Raid: CFrame ke portal (jarak %.0f)",
		raid.distanceToPortal()))

	local ok = teleportTo(raid.portalPos)
	if not ok then
		logForge("Raid: CFrame ke portal ditolak")
		return false
	end

	task.wait(0.4)

	if raid.distanceToPortal() > raid.portalTolerance then
		logForge(string.format("Raid: terlempar dari portal, %.0f studs",
			raid.distanceToPortal()))
		return false
	end
	return true
end

-- Fase 3: buka party, pilih tier, masuk.
-- Nilai balik: "ok" | "cooldown" | "config"
function raid.enterParty()
	local create = raidRemote("CreateParty")
	local setTier = raidRemote("SetTier")
	local activate = raidRemote("Activate")

	if not create then
		logForge("Raid: remote CreateParty tidak ditemukan")
		return "config"
	end

	-- CreateParty: "mengetuk pintu". Argumennya NAMA AKTIVITAS, bukan tier.
	logForge("Raid: CreateParty(" .. raid.activity .. ")")
	local okC, retC = pcall(function() return create:InvokeServer(raid.activity) end)
	logForge("Raid: CreateParty -> " .. (okC and tostring(retC) or "ERROR"))
	task.wait(0.5)

	-- SetTier: dikirim BERTAHAP 1..N, bukan sekali dengan nilai akhir.
	-- Ini meniru menekan tombol naik berulang di UI.
	local tier = math.clamp(math.floor(tonumber(cfg.raidTier) or 1), 1, 15)
	if setTier then
		logForge(string.format("Raid: SetTier 1..%d", tier))
		for t = 1, tier do
			if not raid.running then return "config" end
			pcall(function() setTier:InvokeServer(t) end)
			task.wait(0.12)
		end
		-- Pastikan nilai akhir terpasang.
		pcall(function() setTier:InvokeServer(tier) end)
		task.wait(0.2)
	else
		logForge("Raid: remote SetTier tidak ditemukan")
	end

	-- Activate = menekan tombol Enter di footer party.
	if activate then
		logForge("Raid: Activate()")
		local okA, retA = pcall(function() return activate:InvokeServer() end)
		logForge("Raid: Activate -> " .. (okA and tostring(retA) or "ERROR"))
		if okA and retA == false then
			return "cooldown"
		end
		-- Masuk arena terpakai 1 tiket. Dicatat HANYA bila Activate
		-- tidak ditolak, supaya angka riwayat tidak berkurang palsu.
		if okA then
			pcall(raid.consumeTiket, "masuk arena")
		end
	else
		logForge("Raid: remote Activate tidak ditemukan")
		return "config"
	end

	return "ok"
end

-- Alur penuh: checkpoint -> portal -> masuk.
-- Dipanggil sekali saat Raid dinyalakan dari pulau utama.
function raid.entryFlow(token)
	raid.entryPhase = "checkpoint"
	setPhase("RAID_CHECKPOINT")
	setStatus("Raid: menuju checkpoint...")

	if not raid.gotoCheckpoint() then
		raid.entryPhase = "gagal"
		logForge("Raid: gagal mencapai checkpoint")
		return "retry"
	end
	if not raid.running or raid.entryToken ~= token then return "aborted" end

	raid.entryPhase = "portal"
	setPhase("RAID_PORTAL")
	setStatus("Raid: menuju portal...")

	if not raid.gotoPortal() then
		raid.entryPhase = "gagal"
		logForge("Raid: gagal mencapai portal")
		return "retry"
	end
	if not raid.running or raid.entryToken ~= token then return "aborted" end

	raid.entryPhase = "masuk"
	setPhase("RAID_DAFTAR")
	setStatus("Raid: memilih tier " .. tostring(cfg.raidTier) .. "...")

	local res = raid.enterParty()
	if res == "ok" then
		raid.entryPhase = "selesai"
		logForge("Raid: entry selesai, menunggu teleport arena")
		setStatus("Raid: masuk arena, menunggu teleport...")
		return "ok"
	end
	raid.entryPhase = "gagal"
	return res
end

-- ------------------------------------------------------------
-- CARI TOMBOL GUI RAID
-- ------------------------------------------------------------
-- Jalur ini TERVERIFIKASI dari log pemain:
--   PlayerGui > RaidRewards > Mainframe > Frame > Retry
--   PlayerGui > RaidRewards > Mainframe > Frame > GoToIsland
--
-- Tombol ini adalah elemen GUI nyata, jadi jauh lebih andal daripada
-- menebak remote RaidService.RF.Vote yang belum terbukti ada.
--
-- Pencarian dibatasi ke RaidRewards saja, TIDAK menelusuri seluruh
-- PlayerGui ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ PlayerGui The Forge berisi ratusan elemen dan menelusuri
-- semuanya tiap tick adalah penyebab lag.
function raid.findRewardsButton(name)
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then return nil end

	local rewards = pg:FindFirstChild("RaidRewards", true)
	if not rewards then return nil end

	local frame = rewards
	local mainframe = rewards:FindFirstChild("Mainframe", true)
	if mainframe then frame = mainframe end
	local inner = frame:FindFirstChild("Frame", true)
	if inner then frame = inner end

	local btn = frame:FindFirstChild(name, true)
	if btn and btn:IsA("GuiButton") and raid.guiShown(btn) then return btn end

	-- Cadangan: telusuri hanya di dalam RaidRewards.
	-- Tombol harus benar-benar TAMPIL. Tanpa syarat ini, tombol sisa dari
	-- raid sebelumnya (tersembunyi) terbaca seolah layar hasil muncul.
	for _, obj in ipairs(rewards:GetDescendants()) do
		if obj:IsA("GuiButton") and obj.Name == name and raid.guiShown(obj) then
			return obj
		end
	end
	return nil
end

-- Rantai Visible/Enabled dari sebuah Instance sampai ke atas.
--
-- RaidRewards di game TETAP ADA di PlayerGui walau layarnya tertutup:
-- game membuatnya sekali lalu menyembunyikan lewat Visible/Enabled.
-- Karena itu keberadaan objek BUKAN bukti layar tampil.
--
-- Bukti bug nyata (forge_debug.log):
--   21:14:59  Raid: mulai bertarung
--   21:14:59  Raid: layar hasil muncul, retry dalam 24s
-- Deteksi terjadi pada detik yang sama dengan mulai bertarung, jadi yang
-- terdeteksi hanya sisa objek GUI, bukan layar hasil yang sungguhan.
function raid.guiShown(obj)
	if not obj then return false end
	local node = obj
	while node and node ~= game do
		local okV, v = pcall(function() return node.Visible end)
		if okV and v == false then return false end
		local okE, e = pcall(function() return node.Enabled end)
		if okE and e == false then return false end
		node = node.Parent
	end
	return true
end

-- Ada elemen yang benar-benar tampil dan punya ukuran di dalam layar?
-- Anak dari parent yang disembunyikan TETAP melaporkan Visible = true,
-- jadi rantai ancestor harus diperiksa untuk tiap kandidat.
function raid.hasShownChild(root)
	for _, obj in ipairs(root:GetDescendants()) do
		if obj:IsA("GuiObject") and obj.Visible and raid.guiShown(obj) then
			local s = obj.AbsoluteSize
			if s and s.X > 4 and s.Y > 4 then return true end
		end
	end
	return false
end

-- Apakah layar hadiah raid SEDANG TAMPIL? Dasar untuk menentukan selesai.
function raid.rewardsVisible()
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then return false end

	local rw = pg:FindFirstChild("RaidRewards", true)
	if not rw then return false end

	local shown = false
	if raid.guiShown(rw) then
		-- Tanda tangan murah: perubahan Visible di tingkat atas layar
		-- membatalkan cache. Tanpa ini, cache bisa menjawab "tampil"
		-- untuk layar yang baru saja disembunyikan.
		local sig = 0
		local node = rw
		local depth = 0
		while node and node ~= pg and depth < 4 do
			local okV, v = pcall(function() return node.Visible end)
			local okE, e = pcall(function() return node.Enabled end)
			if okV and v == false then sig = sig + 1 end
			if okE and e == false then sig = sig + 2 end
			node = node.Parent
			depth = depth + 1
		end

		local now = os.clock()
		if raid.rewardsShown == nil
			or raid.rewardsShownSig ~= sig
			or now - (raid.rewardsShownAt or 0) >= 0.25 then
			raid.rewardsShownAt = now
			raid.rewardsShownSig = sig
			raid.rewardsShown = raid.hasShownChild(rw)
		end
		shown = raid.rewardsShown == true
	end

	-- Diagnosa sekali per 30 detik: bedakan "tidak ada" dari "ada tapi
	-- tersembunyi". Tanpa ini mustahil tahu dari log mana yang terjadi.
	local now = os.clock()
	if now - (raid.rewardsDiagAt or 0) >= 30 then
		raid.rewardsDiagAt = now
		local chain = {}
		local node = rw
		while node and node ~= game and #chain < 6 do
			local okV, v = pcall(function() return node.Visible end)
			local okE, e = pcall(function() return node.Enabled end)
			chain[#chain + 1] = string.format("%s[%s V=%s E=%s]",
				tostring(node.Name), tostring(node.ClassName),
				(okV and tostring(v) or "-"), (okE and tostring(e) or "-"))
			node = node.Parent
		end
		logForge(string.format("Diagnosa RaidRewards: tampil=%s rantai=%s",
			tostring(shown), table.concat(chain, " < ")))
	end

	return shown
end

-- Klik tombol GUI. Mengembalikan JALUR yang berhasil, atau nil.
--
-- BUG NYATA (forge_debug.log 22:37:36):
--   Raid: klik tombol Retry #1 -> true
--   ... #9 -> true
-- padahal TIDAK ADA satu pun Vote keluar dan RaidRestarted tidak pernah
-- datang. Penyebabnya: fungsi lama mengembalikan true setelah pcall VIM,
-- tanpa tahu apakah kliknya benar-benar sampai. Log jadi berbohong dan
-- retry berputar sampai timeout.
--
-- Sekarang tiap jalur diverifikasi, dan nama jalur ikut dicatat.
local function raidGuiRectsOverlap(aPos, aSize, bPos, bSize)
	if not (aPos and aSize and bPos and bSize) then return false end
	local a2x, a2y = aPos.X + aSize.X, aPos.Y + aSize.Y
	local b2x, b2y = bPos.X + bSize.X, bPos.Y + bSize.Y
	return aPos.X < b2x and bPos.X < a2x and aPos.Y < b2y and bPos.Y < a2y
end

function raid.clickButton(btn)
	if not btn then return nil end

	-- a) Picu handler GUI langsung lewat getconnections.
	-- Diuji pada beberapa sinyal karena game tidak selalu memakai
	-- MouseButton1Click (bisa Activated / Down / Up).
	local triedSignals = {}
	if type(getconnections) == "function" then
		local signals = {
			"MouseButton1Click", "Activated",
			"MouseButton1Down", "MouseButton1Up",
		}
		for _, sigName in ipairs(signals) do
			local ok, conns = pcall(getconnections, btn[sigName])
			if ok and type(conns) == "table" and #conns > 0 then
				local fired = 0
				for _, c in ipairs(conns) do
					local okF = pcall(function()
						if type(c.Function) == "function" then c.Function() end
					end)
					if okF then fired = fired + 1 end
				end
				triedSignals[#triedSignals + 1] =
					string.format("%s=%d/%d", sigName, fired, #conns)
				if fired > 0 then
					return "sinyal:" .. table.concat(triedSignals, ",")
				end
			end
		end
	end

	local pos, size = btn.AbsolutePosition, btn.AbsoluteSize
	if not pos or not size or size.X < 1 then return nil end
	local x = pos.X + size.X * 0.5
	local y = pos.Y + size.Y * 0.5

	-- Panel kita bisa MENUTUPI tombol, jadi klik sintetis akan mengenai
	-- panel. Sembunyikan sebentar bila kotaknya bertumpukan, lalu pulihkan.
	local hidPanel = false
	local winRect = { pos = win and win.AbsolutePosition, size = win and win.AbsoluteSize }
	if win and win.Visible
		and raidGuiRectsOverlap(pos, size, winRect.pos, winRect.size) then
		pcall(function() win.Visible = false end)
		hidPanel = true
		task.wait(0.05)
	end

	local function restore()
		if hidPanel then
			pcall(function() win.Visible = true end)
			hidPanel = false
		end
	end

	-- b) Fungsi mouse milik executor (bila ada). Ini yang paling sering
	-- bekerja di Madium karena tidak melewati Roblox input state.
	if type(mousemoveabs) == "function" and type(mouse1click) == "function" then
		local ok = pcall(function()
			mousemoveabs(x, y)
			task.wait(0.03)
			mouse1click()
		end)
		if ok then
			restore()
			return string.format("executor-mouse(%.0f,%.0f)", x, y)
		end
	end

	-- c) VirtualInputManager.
	local vim = game:GetService("VirtualInputManager")
	if vim then
		local ok = pcall(function()
			vim:SendMouseMoveEvent(x, y, game)
			task.wait(0.03)
			vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
			task.wait(0.05)
			vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
		end)
		restore()
		if ok then
			return string.format("vim(%.0f,%.0f)", x, y)
		end
	else
		restore()
	end

	return nil
end

function raid.retryButtonVisible()
	return raid.findRewardsButton("Retry") ~= nil
end

-- ------------------------------------------------------------
-- KEMBALI KE PULAU (penutup satu putaran Auto Raid)
-- ------------------------------------------------------------
-- Saat tiket habis, retry di arena tidak akan diterima lagi. Daripada
-- menunggu timeout, tekan tombol GoToIsland di layar hasil.
--
-- Bukti lapangan: keluar raid lewat tombol GoToIsland, dan game juga
-- mengeluarkan sendiri bila pemain diam (AGENTS.md).
--
-- Setelah kembali ke pulau, script dimuat ulang di sana; rejoin lalu
-- melanjutkan Auto Raid: baca tiket -> farm Asura bila kurang -> berangkat.
function raid.returnToIsland(why)
	if raid.leaving then return end
	raid.leaving = true
	logForge("Auto Raid: kembali ke pulau (" .. tostring(why) .. ")")

	local btn = raid.findRewardsButton("GoToIsland")
	if btn then
		local path = raid.clickButton(btn)
		logForge("Auto Raid: klik GoToIsland -> " .. tostring(path or "GAGAL"))
		if path then return true end
	end

	-- Cadangan: remote GoToIsland.
	local remote = raidRemote("GoToIsland")
	if remote then
		local ok, ret = pcall(function() return remote:InvokeServer() end)
		logForge("Auto Raid: GoToIsland remote -> "
			.. (ok and tostring(ret) or "ERROR"))
		return ok
	end

	logForge("Auto Raid: tombol/remote GoToIsland tidak ditemukan, tunggu game")
	return false
end

-- ------------------------------------------------------------
-- BACA RAID TICKET DARI MENU INVENTORY (Stash)
-- ------------------------------------------------------------
-- Sumber data sama dengan alat scan: PlayerGui.Menu.Frame.Frame.Menus.Stash.
-- Setiap item punya TextLabel "ItemName" dan "Quantity" di parent yang sama.
-- Nama dibandingkan tanpa spasi/garis bawah, supaya "Raid Ticket" dan
-- "RaidTicket" sama-sama cocok.
--
-- Nilai balik:
--   angka  -> jumlah tiket yang dimiliki
--   nil    -> tidak terbaca (Stash tertutup / item belum dirender)
--
-- CATATAN PENTING: game hanya membuat slot untuk tab yang sedang aktif.
-- Kalau tiket ada di tab yang belum dibuka, itemnya belum ada di PlayerGui
-- dan tidak bisa dibaca. Ini batasan game, bukan bug script.
local stashRef = nil

function raid.findStash()
	if stashRef and stashRef.Parent then
		return stashRef
	end
	stashRef = nil

	local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then return nil end

	-- FindFirstChild berantai, bukan pg.Menu.Frame.Frame... .
	-- Cara ini tidak error bila salah satu node tidak ada, dan tetap
	-- bekerja di Roblox maupun di harness uji.
	local node = nil
	pcall(function()
		node = pg
			:FindFirstChild("Menu")
		if node then node = node:FindFirstChild("Frame") end
		if node then node = node:FindFirstChild("Frame") end
		if node then node = node:FindFirstChild("Menus") end
		if node then node = node:FindFirstChild("Stash") end
	end)
	if not node then return nil end

	stashRef = node
	return node
end

-- ------------------------------------------------------------
-- BUKA TAS OTOMATIS
-- ------------------------------------------------------------
-- Stash hanya dibuat game saat menunya dibuka. Tanpa ini, Auto Raid
-- berhenti di "menunggu tiket terbaca" dan tidak maju selama ditinggal
-- tidur.
--
-- Dikonfirmasi pemain (tools/buka_tas.lua): tas dibuka dengan tombol
-- keyboard "T", dan isi item ada di tab "All". Struktur terverifikasi:
--   PlayerGui.Menu > Frame > Frame > Menus > Stash > TabBar > Tabs
-- Tab tidak punya teks, namanya dari nama node: All, Ore, Essence,
-- Quest, Rune, Consumable.

-- Apakah objek ini benar-benar terlihat (rantai Visible/Enabled)?
function raid.guiVisible(obj)
	if not obj then return false end
	local node, depth = obj, 0
	while node and node ~= game and depth < 14 do
		local okV, v = pcall(function() return node.Visible end)
		if okV and v == false then return false end
		local okE, e = pcall(function() return node.Enabled end)
		if okE and e == false then return false end
		node = node.Parent
		depth = depth + 1
	end
	return true
end

-- Tekan tombol keyboard sungguhan. VIM dulu (paling mirip pemain),
-- cadangan API executor.
--
-- CATATAN: pcall membungkus pemanggilan VIM yang berisi task.wait.
-- Bila executor melarang yield di dalam pcall, pcall mengembalikan
-- false walaupun tombolnya sudah terkirim. Karena itu hasil pcall
-- TIDAK dipakai sebagai satu-satunya penentu: keberadaan API-nya yang
-- menentukan, dan kegagalan di dalamnya hanya dicatat.
function raid.pressKey(keyCode)
	local vim = game:GetService("VirtualInputManager")
	if vim and type(vim.SendKeyEvent) == "function" then
		local okDown, errDown = pcall(function()
			vim:SendKeyEvent(true, keyCode, false, game)
		end)
		local okUp, errUp = pcall(function()
			vim:SendKeyEvent(false, keyCode, false, game)
		end)
		if okDown and okUp then return true, "VIM" end
		-- Sudah dicoba; jangan langsung menyerah bila hanya satu yang
		-- gagal, karena tombol mungkin tetap terkirim.
		logForge(string.format("Tas: VIM SendKeyEvent error (down=%s up=%s)",
			tostring(errDown), tostring(errUp)))
		if okDown or okUp then return true, "VIM(sebagian)" end
	end
	if type(keypress) == "function" then
		local ok = pcall(keypress, keyCode)
		if ok then return true, "keypress" end
	end
	return false, "tidak ada API keyboard"
end

-- Stash ada DAN terlihat.
function raid.stashVisible()
	local s = raid.findStash()
	if not s then return false end
	return raid.guiVisible(s)
end

-- Cari tombol tab di dalam Stash. Tab tidak berlabel teks, jadi dicocokkan
-- lewat nama node ("All", "Ore", ...).
local function raidFindTab(name)
	local stash = raid.findStash()
	if not stash then return nil end

	local container
	pcall(function()
		local tb = stash:FindFirstChild("TabBar", true)
		if tb then container = tb:FindFirstChild("Tabs", true) or tb end
	end)
	if not container then return nil end

	local want = string.lower(name)
	local partial
	local ok, list = pcall(function() return container:GetDescendants() end)
	if not ok then return nil end
	for _, d in ipairs(list) do
		local isBtn = false
		pcall(function() isBtn = d:IsA("GuiButton") end)
		if isBtn and raid.guiVisible(d) then
			local nm = string.lower(tostring(d.Name))
			local txt = ""
			pcall(function()
				if type(d.Text) == "string" then txt = string.lower(d.Text) end
			end)
			if nm == want or txt == want then return d end
			if not partial and (nm:find(want, 1, true) or txt:find(want, 1, true)) then
				partial = d
			end
		end
	end
	return partial
end

-- Pilih tab (mis. "All"). Mengembalikan true bila tombolnya ditemukan dan
-- kliknya diterima.
function raid.selectStashTab(name)
	local tab = raidFindTab(name)
	if not tab then return false, "tab tidak ditemukan" end

	-- 1. Picu handler GUI langsung.
	if type(getconnections) == "function" then
		for _, sigName in ipairs({ "MouseButton1Click", "Activated" }) do
			local ok, conns = pcall(getconnections, tab[sigName])
			if ok and type(conns) == "table" and #conns > 0 then
				for _, c in ipairs(conns) do
					pcall(function()
						if type(c.Function) == "function" then c.Function() end
					end)
				end
				return true, "sinyal " .. sigName
			end
		end
	end

	-- 2. Klik sintetis.
	local path = raid.clickButton(tab)
	if path then return true, path end
	return false, "klik gagal"
end

-- Pastikan tas terbuka dan tab item aktif. Mengembalikan true bila Stash
-- terlihat dan tiket bisa dibaca.
--
-- Dipanggil HANYA saat di pulau (Stash tidak ada di arena raid).
function raid.ensureStashOpen()
	if raid.stashVisible() then
		-- Sudah terbuka. Pastikan tab yang menampilkan semua item aktif,
		-- karena tab yang salah membuat item tiket tidak dirender.
		if not raid.readTicketFresh() then
			raid.selectStashTab("All")
			task.wait(0.35)
		end
		return raid.stashVisible()
	end

	-- Jangan menekan T beruntun: T adalah toggle.
	--
	-- Bila percobaan sebelumnya baru saja dilakukan, tunggu dulu supaya
	-- tekanan tidak menutup apa yang baru dibuka.
	local now = os.clock()
	if now - (raid.lastTapT or 0) < 1.5 then
		task.wait(1.5 - (now - (raid.lastTapT or 0)))
	end
	raid.lastTapT = os.clock()

	-- Stash belum ada/tertutup: tekan T.
	local ok, how = raid.pressKey(Enum.KeyCode.T)
	logForge("Tas: tekan T (" .. tostring(how) .. ")")
	if not ok then return false end

	-- Tunggu Stash muncul. Diberi waktu lebih panjang karena menu game
	-- kadang butuh beberapa detik untuk merender Stash.
	local t0 = os.clock()
	while os.clock() - t0 < 4 do
		if raid.stashVisible() then break end
		task.wait(0.15)
	end
	if not raid.stashVisible() then
		logForge("Tas: T ditekan tetapi Stash tidak terdeteksi terbuka")
		return false
	end
	logForge("Tas: terbuka")

	-- Pilih tab All, lalu tunggu item tiket dirender.
	raid.selectStashTab("All")
	local t1 = os.clock()
	while os.clock() - t1 < 3 do
		if raid.readTicketFresh() then return true end
		task.wait(0.15)
	end
	return true
end

-- Versi yang BOLEH YIELD: buka tas bila perlu, lalu baca tiket.
-- Dipanggil HANYA dari task.spawn/loop yang memang bisa menunggu.
--
-- Kenapa dipisah dari refreshTicket: membuka tas butuh beberapa detik
-- (tekan T, tunggu Stash, pilih tab). refreshTicket dipakai di banyak
-- tempat termasuk yang tidak bisa menunggu, jadi ia harus bebas yield.
-- Versi yang BOLEH YIELD: buka tas bila perlu, lalu baca tiket.
-- Dipanggil HANYA dari task.spawn/loop yang memang bisa menunggu.
--
-- KUNCI PENTING: hanya SATU pemanggil yang boleh membuka tas.
--
-- Bukti bug nyata (forge_debug.log 14:14:46):
--   Tas: tekan T (VIM)
--   Tas: tekan T (VIM)          <- dua pemanggil hampir bersamaan
--   Tas: T ditekan tetapi Stash tidak terdeteksi terbuka
-- T adalah TOGGLE: tekanan pertama membuka, kedua langsung menutup.
-- Karena dua loop memanggil fungsi ini berbarengan, tas tidak pernah
-- sempat terbuka dan siklus berputar tanpa akhir.
--
-- Dengan penjaga ini, pemanggil kedua langsung memakai hasil pemanggil
-- pertama (atau menunggu singkat) alih-alih menekan T lagi.
function raid.openStashForTicket()
	if not raid.onIsland() then return nil end

	-- Sudah terbaca tanpa membuka apa pun.
	local n = raid.readTicket()
	if n then return n end

	if raid.stashBusy then
		-- Pemanggil lain sedang membuka tas. Tunggu sebentar lalu baca.
		local t0 = os.clock()
		while raid.stashBusy and os.clock() - t0 < 6 do
			task.wait(0.2)
		end
		local v = raid.readTicket()
		if v then return v end
		if raid.stashBusy then return nil end
	end

	raid.stashBusy = true
	local ok, res = pcall(function()
		if not raid.ensureStashOpen() then return nil end
		local n2 = raid.readTicketFresh()
		if n2 then
			raid.rememberIslandTiket(n2)
			raid.tiket = n2
			logForge(string.format("Tiket: %d / %d (dibaca setelah buka tas)",
				n2, tonumber(cfg.targetTiket) or 7))
			return n2
		end
		return nil
	end)
	raid.stashBusy = false

	if not ok then
		logForge("Tas: error saat membuka - " .. tostring(res))
		return nil
	end
	return res
end

-- Tutup tas bila sedang terbuka, supaya menu tidak menghalangi gerak.
function raid.closeStashIfOpen()
	if not raid.stashVisible() then return end
	pcall(raid.pressKey, Enum.KeyCode.T)
	task.wait(0.4)
	logForge("Tas: ditutup sebelum bergerak")
end

-- Baca tiket tanpa memakai cache, untuk memverifikasi isi tab.
-- Baca tiket untuk memverifikasi isi tab. Delegasi ke pembaca tunggal.
function raid.readTicketFresh()
	local n = raid.scanStashTicket()
	return n
end

-- SATU-SATUNYA pembaca isi Stash.
--
-- Kenapa disatukan: sebelumnya ada DUA pembaca dengan logika berbeda.
--   * raid.readTicket      -> berlapis (sudah diperbaiki)
--   * raid.readTicketFresh -> masih kaku, hanya ItemName + Quantity
-- Akibatnya (forge_debug.log 15:21:18-22):
--   "Tas: terbuka" muncul, tetapi tiket tetap tidak terbaca dan TIDAK ADA
--   baris "Diag Stash" sama sekali, karena yang gagal dipanggil adalah
--   readTicketFresh yang kaku itu.
--
-- Sekarang semua jalur memakai fungsi ini, sehingga perilakunya identik
-- dan diagnosa selalu tercatat saat gagal.
function raid.scanStashTicket()
	local stash = raid.findStash()
	if not stash then return nil, "tidak ada node Stash" end
	if not raid.guiVisible(stash) then return nil, "Stash tersembunyi" end

	local ok, kids = pcall(function() return stash:GetDescendants() end)
	if not ok then return nil, "gagal membaca subtree" end

	local function onlyNumber(t)
		return t:find("%d") and not t:find("%a")
	end

	local function lbl(obj)
		local b = false
		pcall(function() b = obj:IsA("TextLabel") end)
		return b
	end

	-- 1. Jalur standar: "ItemName" + "Quantity".
	for _, obj in ipairs(kids) do
		if lbl(obj) and obj.Name == "ItemName" then
			local name = string.lower((obj.Text or ""):gsub("[%s_]", ""))
			if name:find("raidticket", 1, true) then
				local parent = obj.Parent
				if parent then
					local qty = parent:FindFirstChild("Quantity", true)
					if qty and qty:IsA("TextLabel") then
						local n = raid.parseQty(qty.Text)
						if n then return n end
					end
					for _, sib in ipairs(parent:GetDescendants()) do
						if lbl(sib) and sib ~= obj and onlyNumber(sib.Text or "") then
							local n = raid.parseQty(sib.Text)
							if n then return n end
						end
					end
				end
			end
		end
	end

	-- 2. Label mana pun yang menyebut Raid Ticket (nama node diabaikan).
	for _, obj in ipairs(kids) do
		if lbl(obj) then
			local raw = obj.Text or ""
			local txt = string.lower(raw:gsub("[%s_]", ""))
			if txt:find("raidticket", 1, true) then
				-- Angka di label yang sama: "Raid Ticket x4".
				local inline = raid.parseQty(raw)
				if inline then return inline end
				-- Angka di saudara kandung / parent.
				local scopes = { obj.Parent, obj.Parent and obj.Parent.Parent }
				for _, scope in ipairs(scopes) do
					if scope then
						local okS, listS = pcall(function()
							return scope:GetDescendants()
						end)
						if okS then
							for _, sib in ipairs(listS) do
								if lbl(sib) and sib ~= obj then
									local t = sib.Text or ""
									if onlyNumber(t) or sib.Name == "Quantity"
										or sib.Name == "Amount" or sib.Name == "Qty" then
										local n = raid.parseQty(t)
										if n then return n end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	return nil, "tidak ada label yang menyebut RaidTicket"
end

-- Parse teks Quantity: "4" / "4/7" / "x4" / "1,234" / "1.2K".
-- Parse teks Quantity: "4" / "4/7" / "x4" / "1,234" / "1.2K".
-- Untuk "4/7" diambil angka pertama (dimiliki).
function raid.parseQty(text)
	local s = tostring(text or "")

	-- Sufiks satuan, mis. "1.2K".
	local suffix = string.lower(s):match("([kmb])%s*$")
	if suffix then
		s = string.gsub(s, "[KkMmBb]%s*$", "")
		s = string.gsub(s, ",", ".")
		local num = string.match(s, "%d+%.?%d*")
		local n = num and tonumber(num)
		if not n then return nil end
		local mult = ({ k = 1e3, m = 1e6, b = 1e9 })[suffix] or 1
		return math.floor(n * mult)
	end

	-- Buang pemisah ribuan berpola 3 digit.
	for _ = 1, 3 do
		local before = s
		s = string.gsub(s, "(%d),(%d%d%d)", "%1%2")
		if s == before then break end
	end
	s = string.gsub(s, "(%d)%.(%d%d%d)", "%1%2")

	-- Angka pertama. "/7" diabaikan.
	local num = string.match(s, "%d+%.?%d*")
	local n = num and tonumber(num)
	if not n then return nil end
	return math.floor(n)
end

-- Baca jumlah Raid Ticket. Kembalikan angka, atau nil bila tidak terbaca.
-- Baca jumlah Raid Ticket. Kembalikan angka, atau nil bila tidak terbaca.
--
-- WAJIB terlihat, bukan sekadar ada.
--
-- BUG NYATA (forge_debug.log 13:27:18): script mencatat "Tiket: 6 / 7"
-- TANPA membuka tas. Game TIDAK menghapus node Stash saat menu ditutup,
-- hanya menyembunyikannya. Versi lama memakai raid.findStash() yang cuma
-- memeriksa keberadaan node, sehingga angka dari menu lama (yang bisa
-- sudah usang setelah raid/retry/Asura) dibaca seolah-olah benar dan
-- dicatat sebagai riwayat sah. Akibatnya keputusan berangkat/farm salah.
-- Diagnostik: catat apa isi Stash saat tiket gagal terbaca.
--
-- Bukti lapangan (forge_debug.log 15:13:22-25): "Tas: terbuka" muncul,
-- tetapi 3 detik kemudian tiket tetap tidak terbaca. Tanpa melihat isi
-- Stash, kita hanya bisa menebak apakah item belum dirender, tab salah,
-- atau nama labelnya berbeda. Fungsi ini mencatatnya SEKALI tiap 30 detik
-- supaya log tidak banjir.
function raid.diagStash(reason)
	local now = os.clock()
	-- `nil` harus langsung lolos: os.clock() bisa mulai dari 0, sehingga
	-- `now - 0 < 30` akan selalu benar dan diag tidak pernah tercatat.
	if raid.stashDiagAt ~= nil and now - raid.stashDiagAt < 30 then return end
	raid.stashDiagAt = now

	local stash = raid.findStash()
	if not stash then
		logForge("Diag Stash (" .. tostring(reason) .. "): node Stash TIDAK ADA")
		return
	end
	if not raid.guiVisible(stash) then
		logForge("Diag Stash (" .. tostring(reason) .. "): Stash ADA tetapi tersembunyi")
		return
	end

--[=[ koleksi label ]=]--
	local labels, buttons, total = {}, {}, 0
	local ok, list = pcall(function() return stash:GetDescendants() end)
	if not ok then return end
	for _, obj in ipairs(list) do
		total = total + 1
		local isLbl = false
		local isBtn = false
		pcall(function()
			isLbl = obj:IsA("TextLabel")
			isBtn = obj:IsA("GuiButton")
		end)
		if (isLbl or isBtn) and raid.guiVisible(obj)
			and #labels + #buttons < 20 then
			local txt = ""
			pcall(function()
				if type(obj.Text) == "string" then txt = obj.Text end
			end)
			local entry = obj.Name .. "=" .. txt
			if isBtn then
				buttons[#buttons + 1] = entry
			elseif txt ~= "" then
				labels[#labels + 1] = entry
			end
		end
	end

	logForge(string.format(
		"Diag Stash (%s): %d node | label: %s | tombol: %s",
		tostring(reason), total,
		#labels > 0 and table.concat(labels, " ; ") or "(kosong)",
		#buttons > 0 and table.concat(buttons, " ; ") or "(kosong)"))
end

function raid.readTicket()
	local n, why = raid.scanStashTicket()
	if not n then
		raid.diagStash(why or "tiket tidak ditemukan")
		return nil, "item"
	end
	return n
end

-- ------------------------------------------------------------
-- TIKET: RIWAYAT DARI PULAU, DIPAKAI DI ARENA
-- ------------------------------------------------------------
-- Stash hanya ada di pulau utama. Saat berada di place raid, menu itu
-- tidak bisa dibuka, jadi tiket TIDAK dipindai di sana.
--
-- Yang dipakai di arena adalah angka terakhir yang terbaca SAH di pulau
-- dikurangi pemakaian yang sudah terjadi:
--
--   sekarang = cfg.tiketIsland - cfg.tiketUsed
--
-- Pemakaian dihitung dari kejadian nyata, bukan tebakan:
--   * Activate() sukses  -> masuk arena  = 1 tiket
--   * retry diterima     -> RaidRestarted = 1 tiket
function raid.tiketNow()
	if cfg.tiketIsland == nil then return nil end
	local used = tonumber(cfg.tiketUsed) or 0
	local left = tonumber(cfg.tiketIsland) - used
	if left < 0 then left = 0 end
	return left
end

-- Catat satu tiket terpakai. Dipanggil hanya dari titik yang terbukti
-- memakai tiket, supaya angka tidak berkurang sendiri.
function raid.consumeTiket(why)
	if cfg.tiketIsland == nil then return end
	cfg.tiketUsed = (tonumber(cfg.tiketUsed) or 0) + 1
	local left = raid.tiketNow()
	logForge(string.format("Tiket: -1 (%s), sisa %d/%d",
		tostring(why), left, tonumber(cfg.targetTiket) or 7))
	if setTiketText then
		setTiketText(string.format("~%d / %d", left, tonumber(cfg.targetTiket) or 7))
	end
	pcall(persist.save, "raid")
end

-- Simpan angka sah dari pulau. Dipanggil hanya saat Stash berhasil dibaca
-- di LUAR arena, sehingga riwayat tidak tertimpa tebakan.
function raid.rememberIslandTiket(n)
	if not n then return end
	local used = tonumber(cfg.tiketUsed) or 0

	-- JANGAN hapus catatan pemakaian yang belum tercermin di Stash.
	--
	-- Bug nyata (laporan pemain): masuk raid mengurangi 1 tiket
	--   Activate sukses -> tiketUsed = 1 (perkiraan 6)
	--   Stash masih 7 karena server belum memotong
	--   rememberIslandTiket(7) -> tiketUsed = 0
	--   di arena: 7 - 0 = 7, padahal seharusnya 6.
	--
	-- Bila Stash sama dengan angka riwayat sementara ada pemakaian
	-- tertunda, itu berarti server belum memotong: pertahankan pemakaian.
	-- Bila Stash LEBIH KECIL (server sudah memotong) atau LEBIH BESAR
	-- (dapat hadiah), terima angka baru dan reset.
	if used > 0 and cfg.tiketIsland == n then
		return
	end

	-- Nilai dan pemakaian sama -> tidak perlu menulis state tiap 3 detik.
	if cfg.tiketIsland == n and used == 0 then
		return
	end
	if cfg.tiketIsland ~= n then
		logForge(string.format("Tiket: riwayat pulau disimpan %d/%d",
			n, tonumber(cfg.targetTiket) or 7))
	elseif (tonumber(cfg.tiketUsed) or 0) > 0 then
		logForge(string.format("Tiket: riwayat pulau dikonfirmasi %d/%d, pemakaian direset",
			n, tonumber(cfg.targetTiket) or 7))
	end
	cfg.tiketIsland = n
	cfg.tiketIslandAt = os.clock()
	cfg.tiketAt = os.time()
	cfg.tiketUsed = 0
	pcall(persist.save, "raid")
end

-- ------------------------------------------------------------
-- TIKET REAL-TIME DARI REPLICAWRITE
-- ------------------------------------------------------------
-- Inilah solusi sebenarnya untuk "tidak perlu buka Stash".
--
-- Menu inventory hanya membuat slot item untuk tab yang sedang dibuka,
-- sehingga tiket tidak terbaca kalau tabnya tidak dibuka. Tapi server
-- SUDAH mengirim jumlah tiket lewat remote, tanpa peduli tab mana yang
-- terbuka. Bukti dari log scan di repo ini (docs/alur-log-raid.md) dan
-- dari log pemain:
--
--   IN ReplicaWrite [RemoteEvent] 1, 10, "RaidTicket", 1
--
-- Empat argumen itu kemungkinan (id, slot, namaItem, jumlah). Karena
-- arti pastinya belum dipastikan, pembacaannya dibuat berdasarkan NAMA:
-- cari argumen teks yang menyebut "RaidTicket", lalu ambil angka
-- sesudahnya sebagai jumlah. Bila tidak ada angka sesudahnya, pakai
-- angka sebelumnya.
--
-- Nilai ini adalah KEBENARAN SERVER, jadi diperlakukan sebagai angka sah:
-- riwayat dan pemakaian direset mengikutinya. Efek sampingnya, bug
-- "masih 7/7 setelah teleport" juga hilang karena tidak lagi menebak.
raid.ticketFeed = { live = nil, at = 0, hooked = 0, rawLogged = 0, conns = {}, attached = {} }

local function flattenArgs(v, out, depth)
	if depth > 3 then return end
	if type(v) == "table" then
		for _, x in pairs(v) do flattenArgs(x, out, depth + 1) end
	else
		out[#out + 1] = v
	end
end

-- Ringkas isi tabel untuk log. TANPA ini, log hanya menulis "<table>"
-- sehingga isi payload tidak pernah terlihat ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â itu yang terjadi pada
-- log pemain: "ReplicaWrite mentah: 118, <table>, 373.128".
local function describeValue(v, depth)
	depth = depth or 0
	if type(v) == "string" then return '"' .. v .. '"' end
	if type(v) ~= "table" then return tostring(v) end
	if depth >= 2 then return "{...}" end
	local parts = {}
	local n = 0
	for k, x in pairs(v) do
		n = n + 1
		if n > 12 then parts[#parts + 1] = "..." break end
		local key = (type(k) == "string") and k or tostring(k)
		parts[#parts + 1] = key .. "=" .. describeValue(x, depth + 1)
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end

-- ------------------------------------------------------------
-- PARSER REPLICAWRITE (format nyata dari game)
-- ------------------------------------------------------------
-- Bentuk payload yang TERBUKTI dari forge_debug.log:
--
--   ReplicaWrite mentah: 110, {1="Weapon", 2="Damage"}, 437.99
--   ReplicaWrite mentah: 110, {1="Stamina"}, 350
--   ReplicaWrite mentah: 109, {1="CurrentIsland"}, "Crimson Sakura Isles"
--
-- Jadi: (idReplica, PATH, nilai). Tabel kedua adalah JALUR kunci, bukan
-- objek item. Nilai ada di argumen ketiga.
--
-- Konsekuensinya parser lama SALAH: ia mencari angka di mana saja di
-- dalam tabel dan bisa mengambil angka yang bukan jumlah tiket. Bukti
-- dari log: "Tiket (replica): 2/7" padahal Stash barusan 5/7.
--
-- Aturan baru:
--   * Jalur dibentuk dari tabel: {1="A",2="B"} -> "A.B"
--   * Hanya dianggap tiket bila segmen TERAKHIR jalur menyebut
--     "RaidTicket" (mis. "Inventory.RaidTicket").
--   * Nilainya adalah argumen setelah jalur (angka).
local function replicaPath(t)
	if type(t) ~= "table" then return nil end
	local parts = {}
	for i = 1, 32 do
		local v = t[i]
		if v == nil then break end
		if type(v) == "string" or type(v) == "number" then
			parts[#parts + 1] = tostring(v)
		else
			return nil
		end
	end
	-- Jalur juga bisa memakai kunci teks.
	if #parts == 0 then
		local keys = {}
		for k, v in pairs(t) do
			if (type(k) == "string" or type(k) == "number")
				and (type(v) == "string" or type(v) == "number") then
				keys[#keys + 1] = tostring(k) .. "=" .. tostring(v)
			else
				return nil
			end
		end
		if #keys == 0 then return nil end
		return table.concat(keys, ".")
	end
	return table.concat(parts, ".")
end

-- Apakah jalur ini menunjuk RaidTicket, dan bila ada angka di belakang
-- segmen terakhir?
--
--   "RaidTicket"            -> ya, tanpa angka
--   "Inventory.RaidTicket"  -> ya, tanpa angka
--   "RaidTicket.6"          -> ya, dengan angka 6 (jumlahnya di jalur)
--   "Weapon.Damage"         -> bukan
local function pathTicketValue(path)
	if not path then return nil end
	local segs = {}
	for s in string.gmatch(path, "[^%.]+") do segs[#segs + 1] = s end
	if #segs == 0 then return nil end

	-- Cari segmen terakhir yang BUKAN angka.
	local nameIdx
	for i = #segs, 1, -1 do
		if not tonumber(segs[i]) then nameIdx = i break end
	end
	if not nameIdx then return nil end

	local nm = string.lower((string.gsub(segs[nameIdx], "[%s_]", "")))
	if not string.find(nm, "raidticket", 1, true) then return nil end

	-- Angka setelah nama = jumlah.
	for i = nameIdx + 1, #segs do
		local n = tonumber(segs[i])
		if n then return math.floor(n) end
	end
	return false -- cocok, tetapi jumlahnya bukan di jalur
end

function raid.parseTicketReplica(...)
	if select("#", ...) == 0 then return nil end

	local args = table.pack(...)

	-- Format nyata: (id, pathTable, value)
	for i = 1, args.n do
		local path = replicaPath(args[i])
		if path then
			local q = pathTicketValue(path)
			if q then return q end
			if q == false then
				-- Jalur menunjuk RaidTicket; nilainya di argumen sesudahnya.
				for j = i + 1, args.n do
					local v = args[j]
					if type(v) == "number" then return math.floor(v) end
				end
				return nil
			end
		end
	end

	-- Cadangan: bentuk posisional lama 1, 10, "RaidTicket", 6
	local flat = {}
	for i = 1, args.n do flattenArgs(args[i], flat, 0) end

	local idx
	for i, v in ipairs(flat) do
		if type(v) == "string" then
			local s = string.lower((string.gsub(v, "[%s_]", "")))
			if string.find(s, "raidticket", 1, true) then idx = i break end
		end
	end
	if not idx then return nil end

	for i = idx + 1, #flat do
		if type(flat[i]) == "number" then return math.floor(flat[i]) end
	end
	for i = idx - 1, 1, -1 do
		if type(flat[i]) == "number" then return math.floor(flat[i]) end
	end
	return nil
end

function raid.hookTicketFeed()
	if raid.ticketFeed.hooked > 0 then return raid.ticketFeed.hooked end

	local function attach(obj, why)
		if not obj or not obj:IsA("RemoteEvent") then return end
		-- Satu remote bisa ditemukan lewat beberapa jalur (FindFirstChild
		-- dan GetDescendants). Tanpa penjaga ini, listener terpasang dua
		-- kali pada objek yang sama sehingga setiap tiket diproses dua
		-- kali: terlihat di uji sebagai dua log "listener terpasang"
		-- untuk ReplicatedStorage.ReplicaWrite.
		if raid.ticketFeed.attached[obj] then return end
		raid.ticketFeed.attached[obj] = true
		local ok = pcall(function()
			local c = obj.OnClientEvent:Connect(function(...)
				local a = table.pack(...)
				local txt
				-- Log dibatasi, KECUALI yang menyebut tiket. Entri tiket
				-- selalu dicatat supaya nilainya bisa diverifikasi dari
				-- log game, bukan dari tebakan.
				local function render()
					if txt then return txt end
					local parts = {}
					for i = 1, a.n do
						parts[#parts + 1] = describeValue(a[i], 0)
					end
					txt = table.concat(parts, ", ")
					return txt
				end

				local mentionsTicket = false
				for i = 1, a.n do
					local v = a[i]
					if type(v) == "table" then
						for _, x in pairs(v) do
							if type(x) == "string"
								and string.find(string.lower(x), "raidticket", 1, true) then
								mentionsTicket = true
							end
						end
					elseif type(v) == "string"
						and string.find(string.lower(v), "raidticket", 1, true) then
						mentionsTicket = true
					end
				end

				if mentionsTicket then
					logForge("ReplicaWrite TIKET: " .. render())
				elseif raid.ticketFeed.rawLogged < 6 then
					raid.ticketFeed.rawLogged = raid.ticketFeed.rawLogged + 1
					logForge("ReplicaWrite mentah: " .. render())
				end

				local q = raid.parseTicketReplica(table.unpack(a, 1, a.n))
				local q = raid.parseTicketReplica(table.unpack(a, 1, a.n))
				if q ~= nil then
					-- PENTING: angka pada ReplicaWrite RaidTicket BUKAN
					-- jumlah total di tas, melainkan JUMLAH PERUBAHAN.
					--
					-- Bukti nyata (forge_debug.log 04:29:12):
					--   ReplicaWrite TIKET: 107, 10, "RaidTicket", 1
					--   Tiket (replica): 1/7        <- SALAH
					--   Tiket: -1 (masuk arena), sisa 0/7
					-- Saat itu tiket sebenarnya 7, lalu terpakai 1 menjadi 6.
					-- Angka "1" adalah banyaknya tiket yang berubah.
					--
					-- Versi sebelumnya menganggapnya total sehingga tiket
					-- langsung runtuh ke 1 lalu 0. Sekarang nilai itu hanya
					-- dipakai sebagai SINYAL bahwa tiket berubah: kita
					-- catat, lalu baca ulang sumber yang sah (Stash di pulau).
					raid.ticketFeed.live = nil   -- bukan angka total
					raid.ticketFeed.at = os.clock()
					raid.ticketFeed.why = why
					raid.ticketFeed.lastDelta = q
					raid.ticketFeed.dirty = true

					logForge(string.format("Tiket berubah di server (delta %d), membaca ulang", q))

					-- Bila sedang di pulau, Stash bisa dibaca langsung.
					if raid.onIsland and raid.onIsland() then
						local fresh = raid.readTicket()
						if fresh then
							raid.rememberIslandTiket(fresh)
							raid.tiket = fresh
							raid.ticketFeed.dirty = false
							if setTiketText then
								setTiketText(string.format("%d / %d", fresh,
									tonumber(cfg.targetTiket) or 7))
							end
						end
					end
				end
			end)
			raid.ticketFeed.conns[#raid.ticketFeed.conns + 1] = c
			raid.ticketFeed.hooked = raid.ticketFeed.hooked + 1
		end)
		if ok then
			logForge("Replica: listener terpasang di " .. why)
		end
	end

	local roots = { RS, workspace }
	local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
	if pg then roots[#roots + 1] = pg end
	if LocalPlayer then roots[#roots + 1] = LocalPlayer end

	for _, root in ipairs(roots) do
		if root then
			pcall(function()
				local direct = root:FindFirstChild("ReplicaWrite", true)
				if direct then attach(direct, "ReplicaWrite[" .. root.Name .. "]") end
			end)
			pcall(function()
				for _, obj in ipairs(root:GetDescendants()) do
					if obj:IsA("RemoteEvent")
						and (obj.Name == "ReplicaWrite" or obj.Name == "ReplicaSet") then
						attach(obj, obj:GetFullName())
					end
				end
			end)
		end
	end

	if raid.ticketFeed.hooked == 0 then
		logForge("Replica: remote ReplicaWrite tidak ditemukan")
	end
	return raid.ticketFeed.hooked
end

-- ------------------------------------------------------------
-- PENGECEKAN TIKET BERKALA
-- ------------------------------------------------------------
-- SATU pintu untuk tahu nilai tiket saat ini. Dipanggil berkala oleh
-- pembaca tiket dan oleh gerbang Auto Raid, sehingga tidak mungkin
-- keputusan memakai angka lama dari putaran sebelumnya.
--
-- Aturan (diminta): pemindaian Stash HANYA di pulau utama.
--
--   DI PULAU  -> pindai Stash. Hasilnya menjadi angka SAH (riwayat).
--                Gagal baca -> nil, bukan angka lama.
--   DI ARENA  -> tidak memindai. Pakai riwayat pulau - pemakaian.
--   DI LAINNYA (mis. arena Asura) -> tidak memindai dan tidak memakai
--                riwayat: nilai tidak diketahui, jadi nil.
--
-- Mengembalikan: nilai (angka/nil), sumber ("pulau"/"riwayat"/"luar")
function raid.refreshTicket()
	-- ReplicaWrite TIDAK dipakai sebagai nilai.
	--
	-- Angka pada ReplicaWrite RaidTicket adalah DELTA (jumlah yang
	-- berubah), bukan total di tas. Bukti nyata (forge_debug.log
	-- 04:29:12): "ReplicaWrite TIKET: 107, 10, "RaidTicket", 1" lalu
	-- "Tiket (replica): 1/7" padahal tiket sebenarnya 7 dan baru
	-- terpakai 1. Menganggapnya total membuat tiket runtuh ke 0.
	--
	-- Yang dipakai sebagai nilai tetap Stash (di pulau), dan riwayat
	-- dikurangi pemakaian (di arena). Replica hanya memberi tahu KAPAN
	-- harus membaca ulang; itu sudah ditangani di listener.
	pcall(raid.hookTicketFeed)

	-- 1. Stash hanya di pulau.
	if raid.onIsland() then
		local n = raid.readTicket()
		if n then
			raid.rememberIslandTiket(n)
			return n, "pulau"
		end
		-- TIDAK membuka tas di sini.
		--
		-- refreshTicket harus BEBAS YIELD: ia dipanggil juga dari tempat
		-- yang tidak bisa menunggu, dan membuka tas memerlukan beberapa
		-- detik. Pembukaan tas ditangani terpisah oleh
		-- raid.openStashForTicket() yang dipanggil dari loop (boleh yield).
		return nil, "pulau"
	end

	-- 3. Arena raid: riwayat pulau dikurangi pemakaian.
	if raid.inRaidPlace() then
		return raid.tiketNow(), "riwayat"
	end

	-- 4. Place lain (arena Asura / guild): nilai tidak diketahui.
	return nil, "luar"
end

-- ------------------------------------------------------------
-- PENANDA SUKSES RETRY (dari log nyata)
-- ------------------------------------------------------------
-- Log pemain membuktikan urutan ini:
--
--   13:43:33  KLIK: RaidRewards > Mainframe > Frame > Retry
--   13:43:33  OUT Vote [RemoteFunction] "Retry"
--   13:43:34  IN  VoteUpdated [RemoteEvent]
--   13:43:36  IN  RaidRestarted [RemoteEvent]
--   13:43:36  IN  ReplicaWrite [RemoteEvent] 1, 10, "RaidTicket", 1
--
-- Artinya:
--   * Tombol GUI "Retry" memanggil Vote("Retry") secara otomatis.
--   * Server membalas RaidRestarted saat retry BERHASIL.
--   * RaidTicket berkurang 1 -> tiket terpakai.
--
-- RaidRestarted adalah penanda sukses paling andal. Kita pasang listener
-- sekali saja (lazy), tidak memindai berulang.
raid.retrySignals = { restarted = false, hooked = false, conns = {} }

function raid.hookRetrySignals()
	if raid.retrySignals.hooked then return end
	raid.retrySignals.hooked = true

	local function tryConnect(obj)
		if not obj or not obj:IsA("RemoteEvent") then return end
		local ok = pcall(function()
			local c = obj.OnClientEvent:Connect(function()
				raid.retrySignals.restarted = true
			end)
			table.insert(raid.retrySignals.conns, c)
		end)
		return ok
	end
	-- Cari berdasarkan nama di SELURUH tempat yang mungkin, bukan hanya
	-- ReplicatedStorage/workspace/Player. Remote bisa berada di dalam
	-- PlayerGui, Backpack, atau folder lain.
	local roots = { RS, workspace }
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if pg then roots[#roots + 1] = pg end
	roots[#roots + 1] = LocalPlayer

	for _, root in ipairs(roots) do
		pcall(function()
			local direct = root:FindFirstChild("RaidRestarted", true)
			if direct then tryConnect(direct) end
		end)
		pcall(function()
			for _, obj in ipairs(root:GetDescendants()) do
				if obj.Name == "RaidRestarted" and obj:IsA("RemoteEvent") then
					tryConnect(obj)
				end
			end
		end)
	end

	logForge("Retry: listener RaidRestarted terpasang (" ..
		#raid.retrySignals.conns .. " koneksi)")
end

-- Mulai hitungan retry. Dipanggil saat mati atau selesai wave terakhir.
--
-- Alur yang diminta:
--   1. Mati sebelum wave 10, ATAU menang sampai wave 10.
--   2. Tunggu N detik (diatur slider "Jeda Retry").
--   3. Entry ulang lewat Vote("Retry").
--   4. Bila entry gagal (tidak ada RaidRestarted) -> GoToIsland.
function raid.beginRetry(reason)
	if not cfg.raidRetry then
		raid.retryPhase = "off"
		return
	end
	raid.retryPhase = "voting"
	-- Penanda waktu belum dimulai: jeda baru dihitung setelah layar hasil
	-- benar-benar muncul (di raid.stepRetry).
	raid.retryTryAt = 0
	raid.retryDeadline = 0
	raid.retryWindowEnd = 0
	raid.retryClicked = false
	raid.retrySentAt = 0
	raid.retryGoneAt = nil
	-- WAJIB direset. Tanpa ini, siklus raid kedua mewarisi voteAccepted
	-- dari siklus sebelumnya, menganggap vote sudah diterima, lalu tidak
	-- pernah mengirim vote sama sekali.
	raid.voteAccepted = false
	raid.retryLastTryAt = 0
	raid.retryHits = 0
	raid.retrySignals.restarted = false

	pcall(raid.hookRetrySignals)
	setStatus(string.format("Raid %s, tunggu reward %.0fs",
		reason, tonumber(cfg.retryDelay) or 8))
	logForge(string.format("Raid %s, retry %s detik setelah layar hasil muncul",
		reason, tostring(tonumber(cfg.retryDelay) or 8)))
end

-- Dipanggil tiap tick saat retryPhase == "voting".
-- Mengembalikan "waiting" | "retried" | "exhausted".
function raid.stepRetry()
	if raid.retryPhase ~= "voting" then return "idle" end

	local now = os.clock()

	-- Vote sudah diterima server pada tick sebelumnya?
	-- Ini penanda sukses yang PASTI, bukan tebakan dari layar.
	if raid.voteAccepted then
		raid.retryPhase = "done"
		logForge("Raid: vote diterima, entry ulang selesai")
		return "retried"
	end

	-- Cadangan: layar hilang + karakter hidup (mis. di-restart manual).
	do
		local char = LocalPlayer and LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local alive = hum and hum.Health > 0
		local rewardsGone = not raid.rewardsVisible()

		-- RaidRestarted adalah bukti server, bukan tebakan layar. Kalau
		-- sinyal ini masuk, retry pasti berhasil walau UI belum sempat
		-- menutup. Menunggu layar hilang saja bisa menggantung selamanya.
		if raid.retrySignals.restarted then
			raid.retryPhase = "done"
			logForge("Raid: RaidRestarted diterima, entry ulang berhasil")
			return "retried"
		end

		if raid.retrySignals.restarted and alive and rewardsGone then
			raid.retryPhase = "done"
			logForge("Raid: entry ulang berhasil (layar hilang + karakter hidup)")
			return "retried"
		end
	end

	-- Tahap 1: tunggu layar hasil muncul.
	--
	-- Layar ini menampilkan reward satu per satu. Jeda retry harus
	-- dihitung SEJAK layar muncul, bukan sejak karakter mati. Kalau
	-- dihitung sejak mati, jeda bisa habis sebelum reward tampil.
	local screenUp = raid.rewardsVisible() or raid.findRewardsButton("Retry") ~= nil
	if not screenUp then
		setStatus("Raid: menunggu layar hasil muncul")
		return "waiting"
	end

	-- Tahap 2: layar sudah muncul. Mulai hitung jeda sekali saja.
	if (raid.retryTryAt or 0) == 0 then
		raid.retryTryAt = now + (tonumber(cfg.retryDelay) or 8)
		logForge(string.format("Raid: layar hasil muncul, retry dalam %.0fs",
			tonumber(cfg.retryDelay) or 8))
	end

	if now < raid.retryTryAt then
		setStatus(string.format("Raid: reward tampil, retry %.0fs",
			raid.retryTryAt - now))
		return "waiting"
	end

	-- Layar hadiah sudah tidak ada? Berarti raid sudah restart / keluar.
	if not raid.rewardsVisible() then
		raid.retryPhase = "done"
		logForge("Raid: layar hadiah hilang, entry ulang selesai")
		return "retried"
	end

	-- Kirim retry. DUA jalur, tombol GUI DIDAHULUKAN.
	--
	-- Bukti dari log pemain: tombol GUI Retry-lah yang memicu Vote dengan
	-- benar:
	--   13:43:33  KLIK: RaidRewards > Mainframe > Frame > Retry
	--   13:43:33  OUT Vote [RemoteFunction] "Retry"
	--   13:43:36  IN  RaidRestarted
	--
	-- Memanggil remote Vote langsung TERBUKTI ditolak terus (17x false
	-- berturut-turut di forge_debug.log). Jadi klik tombol dulu; remote
	-- hanya cadangan bila tombol tidak ditemukan.
	if not raid.voteAccepted then
		local every = 3
		if now - (raid.retryLastTryAt or 0) >= every then
			raid.retryLastTryAt = now
			raid.retryHits = (raid.retryHits or 0) + 1

			local vote = raidRemote("Vote")
			local btn = raid.findRewardsButton("Retry")

			-- URUTAN: remote Vote dulu, klik tombol hanya cadangan.
			--
			-- Bukti dari log pemain: tombol Retry GUI memanggil
			-- Vote("Retry") -> RaidRestarted. Jadi remote itu memang
			-- jalur yang benar.
			--
			-- Klik tombol terbukti TIDAK sampai di Madium: 9x tercatat
			-- "klik -> true" (22:37:36..22:38:00) tetapi tidak ada satu
			-- pun Vote keluar dan RaidRestarted tidak pernah datang.
			-- Karena itu klik tidak lagi dijadikan jalur utama.
			if vote then
				local ok, ret = pcall(function() return vote:InvokeServer("Retry") end)
				if ok then
					logForge(string.format("Raid: Vote('Retry') #%d -> %s",
						raid.retryHits, tostring(ret)))
					if ret == true then
						raid.voteAccepted = true
						logForge("Raid: vote DITERIMA, menunggu arena restart")
					end
				else
					logForge("Raid: Vote('Retry') error: " .. tostring(ret))
				end
			elseif btn then
				local path = raid.clickButton(btn)
				logForge(string.format("Raid: Vote tidak ada, klik tombol #%d -> %s",
					raid.retryHits, path or "GAGAL"))
			else
				logForge("Raid: tombol Retry dan remote Vote tidak ditemukan")
			end
		end
	end

	-- Vote diterima server? Tunggu teleport, jangan berhenti.
	--
	-- Bukti dari game: setelah Vote('Retry') -> true, server memindahkan
	-- pemain ke arena baru. Layar RaidRewards bisa masih tampil
	-- sesaat selama proses itu, jadi layar BUKAN penanda gagal.
	-- Yang menentukan hanyalah nilai balik vote.
	if raid.voteAccepted then
		setStatus("Raid: vote diterima, menunggu teleport ke arena")
		return "waiting"
	end

	-- Belum pernah diterima: beri waktu sampai batas, lalu berhenti.
	if not raid.retryGoneAt then
		raid.retryGoneAt = now
	end

	local elapsed = now - raid.retryGoneAt
	if elapsed > (tonumber(cfg.retryWindow) or 20) then
		raid.retryPhase = "off"
		logForge(string.format("Raid: entry ulang timeout %.0fs, berhenti", elapsed))
		setStatus("Raid: entry gagal, berhenti")
		return "exhausted"
	end

	setStatus(string.format("Raid: vote ulang (%.0fs)", elapsed))
	return "waiting"
end

function raid.setupHover(root)
	if raid.alignPos and (not raid.alignPos.Parent or raid.alignPos.Parent ~= root) then
		raidClearHover()
	end
	if raid.alignPos then return end

	raid.attach = Instance.new("Attachment")
	raid.attach.Name = "ForgeRaidAttach"
	raid.attach.Parent = root

	raid.alignPos = Instance.new("AlignPosition")
	raid.alignPos.Name = "ForgeRaidPos"
	raid.alignPos.Mode = Enum.PositionAlignmentMode.OneAttachment
	raid.alignPos.Attachment0 = raid.attach
	raid.alignPos.MaxForce = 1e6
	raid.alignPos.MaxVelocity = math.clamp(cfg.glideSpeed, 5, 400)
	raid.alignPos.Responsiveness = 40
	raid.alignPos.RigidityEnabled = false
	raid.alignPos.Position = root.Position
	raid.alignPos.Parent = root

	raid.alignOri = Instance.new("AlignOrientation")
	raid.alignOri.Name = "ForgeRaidOri"
	raid.alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	raid.alignOri.Attachment0 = raid.attach
	raid.alignOri.MaxTorque = 1e6
	raid.alignOri.Responsiveness = 50
	raid.alignOri.RigidityEnabled = false
	raid.alignOri.Parent = root
end

function raid.enableNoclip()
	if raid.noclipConn then return end

	-- Noclip TIDAK memakai GetDescendants() tiap frame.
	--
	-- Versi lama menelusuri seluruh isi karakter 60x/detik hanya untuk
	-- mengatur CanCollide. Itu pemborosan besar dan ikut menyebabkan lag
	-- saat mob banyak. Sekarang daftar part diambil SEKALI saat noclip
	-- dimulai, lalu hanya diulang bila karakter berganti.
	local function applyParts()
		local char = LocalPlayer and LocalPlayer.Character
		if not char then return end
		for _, part in ipairs(char:GetChildren()) do
			if part:IsA("BasePart") then part.CanCollide = false end
		end
	end

	applyParts()
	raid.noclipConn = game:GetService("RunService").Stepped:Connect(function()
		-- Hanya periksa langsung anak karakter (bukan seluruh descendant).
		applyParts()
	end)
end

function raid.disableNoclip()
	if raid.noclipConn then
		pcall(function() raid.noclipConn:Disconnect() end)
		raid.noclipConn = nil
	end
	local char = LocalPlayer and LocalPlayer.Character
	if not char then return end
	for _, part in ipairs(char:GetChildren()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.CanCollide = true
		end
	end
end

-- Pindai mob raid terdekat.
--
-- PENTING: jangan menolak target berdasarkan MaxHealth.
-- Versi lama memakai `hum.MaxHealth < 1e6`, sehingga mob wave tinggi yang
-- HP-nya menembus 1 juta dianggap "dummy" dan TIDAK diserang. Akibatnya
-- karakter berdiam diri di wave 5+ lalu mati.
--
-- Sekarang dummy dikenali dari NAMANYA, bukan dari HP.
function raid.isDummy(name)
	local n = string.lower(name)
	return string.find(n, "dummy", 1, true) ~= nil
		or string.find(n, "training", 1, true) ~= nil
end

-- Apakah model ini BOS ASURA, bukan mob raid?
--
-- Dipakai sebagai penjaga kedua selain menghapus "asura" dari daftar kata
-- kunci: kalau suatu saat kata kunci lain tidak sengaja cocok (mis. nama
-- "Asura's Incarnate" mengandung "incarnate"), bos tetap tidak dijadikan
-- target raid.
function raid.isAsuraBoss(name)
	-- DI ARENA RAID, Asura's Incarnate adalah MUSUH SAH.
	--
	-- Bukti lapangan: wave 10 punya DUA bos, yaitu Golem dan Asura.
	-- Versi sebelumnya menyaring semua nama "asura"/"incarnate" tanpa
	-- melihat tempat, sehingga setelah Golem mati tidak ada target lagi:
	-- karakter berhenti menyerang dan akhirnya mati.
	--
	-- Penyaringan ini hanya diperlukan di arena Asura, karena di sana
	-- bos Asura bisa terbaca sebagai "mob raid" oleh mesin raid.
	if raid.inRaidPlace() then return false end

	local n = string.lower(name or "")
	if string.find(n, "incarnate", 1, true) then return true end
	if string.find(n, "asura", 1, true) then
		-- "asura" saja bisa juga nama mob raid di masa depan, jadi hanya
		-- tolak bila ini memang bos (health besar diperiksa pemanggil).
		return true
	end
	return false
end

-- Cari mob raid terdekat.
--
-- FIX LAG PALING BESAR: versi lama memakai workspace:GetDescendants(),
-- yang menelusuri SELURUH isi map (ribuan objek: terrain, dekorasi, part,
-- efek). Itu dilakukan tiap 0,4 detik, dan lebih sering saat mob banyak.
-- Di The Forge, ini penyebab utama frame tersendat saat membunuh mob.
--
-- Sekarang hanya folder yang mungkin berisi mob yang diperiksa:
--   Workspace.Living  (tempat mob/bos biasanya)
--   Workspace         (anak langsung, untuk kasus mob di root)
-- Bila tidak ditemukan, baru jatuh ke pemindaian penuh sebagai upaya
-- terakhir ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ dan itu pun dibatasi maksimal sekali tiap 2 detik.
raid.mobFolders = { "Living", "Mobs", "Mob", "Enemies", "Monsters" }
raid.lastFullScanAt = 0
-- ---------- PEMBACA WAVE DARI GAME ----------

-- ---------- HITUNG MOB (DASAR WAVE) ----------
-- Logika wave mengikuti permintaan pengguna, bukan teks UI:
--
--   1. Pindai area, hitung berapa mob hidup yang ada.
--   2. Bila jumlahnya 0 SETELAH sebelumnya ada mob -> wave selesai.
--   3. Jeda 3 detik, wave + 1, pindai lagi.
--   4. Ulangi sampai wave 10.
--
-- Ini jauh lebih andal daripada membaca label "Wave N" di UI, yang
-- sering tidak ketemu karena teksnya beda / belum tampil.

-- Hitung mob hidup dalam radius. Tidak memilih target, hanya menghitung.
function raid.countMobs(rootPos, radius)
	local count = 0
	local function scan(container)
		if not container then return end
		for _, obj in ipairs(container:GetChildren()) do
			if obj:IsA("Model") and obj ~= LocalPlayer.Character then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			local part = obj:FindFirstChild("Head") or obj:FindFirstChild("HumanoidRootPart")
			if hum and part and hum.Health > 0 and not raid.isDummy(obj.Name)
				and not raid.isAsuraBoss(obj.Name) then
					local lower = string.lower(obj.Name)
					for _, kw in ipairs(RAID_KEYWORDS) do
						if string.find(lower, kw, 1, true) then
							count = count + 1
							break
						end
					end
				end
			end
		end
	end

	for _, folderName in ipairs(raid.mobFolders) do
		scan(workspace:FindFirstChild(folderName))
	end
	if count == 0 then
		scan(workspace)
	end
	return count
end


-- Apakah nama ini TARGET SAH di arena raid?
--
-- Wave 10 punya DUA bos: Golem dan Asura's Incarnate. Karena "asura" dan
-- "incarnate" sengaja TIDAK ada di RAID_KEYWORDS (agar bos Asura tidak
-- dikejar mesin raid di arena Asura), keduanya harus diizinkan secara
-- KHUSUS saat kita berada di place raid.
--
-- Bukti lapangan: golem mati duluan -> Asura diabaikan -> tidak ada target
-- -> karakter berhenti menyerang lalu mati.
function raid.isRaidTarget(name)
	local lower = string.lower(name or "")
	for _, kw in ipairs(RAID_KEYWORDS) do
		if string.find(lower, kw, 1, true) then return true end
	end
	-- Di arena raid, Asura's Incarnate adalah musuh sah.
	if raid.inRaidPlace() then
		if string.find(lower, "asura", 1, true)
			or string.find(lower, "incarnate", 1, true) then
			return true
		end
	end
	return false
end

function raid.scanContainer(container, rootPos, radius, best, bestDist)
	if not container then return best, bestDist end
	for _, obj in ipairs(container:GetChildren()) do
		if obj:IsA("Model") then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			local part = obj:FindFirstChild("Head") or obj:FindFirstChild("HumanoidRootPart")
			if hum and part and hum.Health > 0 and not raid.isDummy(obj.Name)
				and not raid.isAsuraBoss(obj.Name) then
				if raid.isRaidTarget(obj.Name) then
					local mobPos = part.Position
					if math.abs(rootPos.Y - mobPos.Y) <= raid.maxHeightDiff then
						local d = (rootPos - mobPos).Magnitude
						if d < bestDist then
							bestDist = d
							best = obj
						end
					end
				end
			end
		end
	end
	return best, bestDist
end

function raid.findMob(rootPos, radius)
	local best, bestDist = nil, radius

	-- 1. Folder khusus mob (cepat, biasanya cukup).
	for _, folderName in ipairs(raid.mobFolders) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			best, bestDist = raid.scanContainer(folder, rootPos, radius, best, bestDist)
		end
	end
	if best then return best end

	-- 2. Anak langsung workspace (mob yang tidak di dalam folder).
	best, bestDist = raid.scanContainer(workspace, rootPos, radius, best, bestDist)
	if best then return best end

	-- 3. Pemindaian penuh, maksimal tiap 2 detik.
	local now = os.clock()
	if now - raid.lastFullScanAt < 2 then return nil end
	raid.lastFullScanAt = now

	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= LocalPlayer.Character then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			local part = obj:FindFirstChild("Head") or obj:FindFirstChild("HumanoidRootPart")
			if hum and part and hum.Health > 0 and not raid.isDummy(obj.Name)
				and not raid.isAsuraBoss(obj.Name) then
				if raid.isRaidTarget(obj.Name) then
					local mobPos = part.Position
					if math.abs(rootPos.Y - mobPos.Y) <= raid.maxHeightDiff then
						local d = (rootPos - mobPos).Magnitude
						if d < bestDist then
							bestDist = d
							best = obj
						end
					end
				end
			end
		end
	end
	return best
end

-- Serangan memakai jalur yang sama dengan Asura: Activate + remote + VIM.
function raid.attackOnce(mob)
	local tool = weapon.held()
	if not tool then return end
	pcall(function() tool:Activate() end)

	-- UTAMA: panggil remote ToolActivated, sesuai bukti log scan:
	--   OUT ToolActivated [RemoteFunction] x8  "Weapon", <nil>
	-- Inilah jalur serangan yang benar; RemoteEvent di dalam Tool tidak ada.
	pcall(function() weapon.fireToolActivated(tool) end)

	-- Cadangan: RemoteEvent di dalam Tool (biasanya kosong).
	for _, remote in ipairs(weaponRemotes(tool)) do
		pcall(function() remote:FireServer(mob) end)
		pcall(function() remote:FireServer() end)
	end

	local vim = game:GetService("VirtualInputManager")
	if not vim then return end
	-- weapon.point() sudah punya cache internal, jadi aman dipanggil.
	local x, y = weapon.point()
	pcall(function()
		vim:SendMouseMoveEvent(x, y, game)
		vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
		vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
	end)
end

-- Mode standby: karakter berdiri di tanah, hover dilepas, senjata turun.
function raid.standbyUnit(root, hum)
	raidClearHover()
	raid.disableNoclip()
	if hum then
		hum.PlatformStand = false
		hum.AutoRotate = true
	end
	local tool = weapon.held()
	if tool then
		local n = string.lower(tool.Name)
		if not (n:find("pick", 1, true) or n:find("drill", 1, true)) then
			pcall(function() hum:UnequipTools() end)
		end
	end
end

function raid.stopAttack()
	raid.attacking = false
end

function raid.startAttack()
	if raid.attacking then return end
	raid.attacking = true
	task.spawn(function()
		while raid.running and raid.target do
			local mob = raid.target
			local mh = mob and mob:FindFirstChildOfClass("Humanoid")
			if not mob or not mob.Parent or not mh or mh.Health <= 0 then break end
			raid.attackOnce(mob)
			task.wait(0.25)
		end
		raid.attacking = false
	end)
end

-- Satu langkah raid. Mengembalikan nama keadaan untuk log/status.
function raid.step(token)
	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")

	-- Karakter HILANG (mati di raid menghancurkan Character) harus
	-- diperlakukan sebagai MATI, bukan "nochar".
	--
	-- BUG yang pernah terjadi: baris `if not (hum and root) then return
	-- "nochar" end` berada SEBELUM pengecekan kematian. Saat karakter mati
	-- di raid, Character dihapus, fungsi langsung kembali "nochar" dan
	-- retry tidak pernah terpicu. Itulah sebabnya Auto Retry menyala tapi
	-- tidak melakukan apa pun.
	if not char or not hum or not root then
		raid.stopAttack()
		raidClearHover()
		raid.disableNoclip()
		raid.target = nil
		if raid.retryPhase == "idle" and os.clock() >= (raid.retryCooldownAt or 0) then
			raid.beginRetry("karakter hilang/mati")
		end
		return "dead"
	end

	-- Karakter mati: berhenti menyerang & melayang, kembali standby.
	if hum.Health <= 0 then
		raid.stopAttack()
		raidClearHover()
		raid.disableNoclip()
		raid.target = nil
		-- Mulai hitungan retry sekali saja (bukan tiap tick).
		--
		-- Masa tenggang: setelah retry berhasil, karakter kadang belum
		-- hidup seketika. Tanpa jeda ini, raidStep melihat "mati" lagi dan
		-- langsung memicu retry kedua pada detik yang sama.
		if raid.retryPhase == "idle" and os.clock() >= (raid.retryCooldownAt or 0) then
			raid.beginRetry("karakter mati")
		end
		return "dead"
	end

	-- ---------- RAID BERAKHIR? LAYAR HASIL ADALAH PENANDA ----------
	-- Layar RaidRewards muncul saat raid selesai, baik karena karakter mati
	-- maupun karena semua wave habis. Itu kebenaran dari game, bukan tebakan.
	--
	-- Karena itu wave TIDAK dihitung sama sekali. Selama ada mob, bunuh.
	-- Begitu layar ini muncul, raid dianggap selesai dan retry dijalankan.
	if raid.rewardsVisible() then
		raid.stopAttack()
		raidClearHover()
		raid.disableNoclip()
		raid.target = nil
		-- Sedang pulang ke pulau: jangan memicu retry lagi. Tanpa
		-- penjagaan ini, "done" berulang memicu siklus retry baru
		-- selagi karakter sedang menunggu dikeluarkan dari arena.
		if raid.leaving then
			return "leaving"
		end
		if raid.retryPhase == "idle"
			and os.clock() >= (raid.retryCooldownAt or 0) then
			raid.beginRetry("layar hasil muncul")
		end
		return "done"
	end

	-- Buang target tidak valid.
	if raid.target then
		local mh = raid.target:FindFirstChildOfClass("Humanoid")
		if not raid.target.Parent or not mh or mh.Health <= 0 then
			raid.stopAttack()
			raid.target = nil
		end
	end

	-- Cari mob.
	local now = os.clock()
	if not raid.target and now - raid.lastSearchAt >= raid.scanInterval then
		raid.lastSearchAt = now
		local found = raid.findMob(root.Position, cfg.scanRadius)
		if found then
			raid.target = found
			logForge("Raid target: " .. found.Name)
		end
	end

	if raid.target then
		raid.enableNoclip()
		pcall(function() weapon.equip() end)

		local mh = raid.target:FindFirstChildOfClass("Humanoid")
		local part = raid.target:FindFirstChild("HumanoidRootPart")
			or raid.target:FindFirstChild("Head")
		if not mh or not part or mh.Health <= 0 then
			raid.stopAttack()
			raid.target = nil
			return "retarget"
		end

		local mobPos = part.Position
		local height = math.clamp(cfg.glideHeight, 0, 40)
		local goal = mobPos + Vector3.new(0, height, 1.5)

		raid.setupHover(root)
		hum.PlatformStand = true
		hum.AutoRotate = false
		raid.alignPos.MaxVelocity = math.clamp(cfg.glideSpeed, 5, 400)
		raid.alignPos.Position = goal
		-- Hadap ke mob, tanpa roll (basis eksplisit seperti glide Asura).
		local flat = Vector3.new(mobPos.X - root.Position.X, 0, mobPos.Z - root.Position.Z)
		local yaw = (flat.Magnitude > 0.01) and (math.atan2 or math.atan)(-flat.X, -flat.Z) or 0
		local c, s = math.cos(yaw), math.sin(yaw)
		pcall(function()
			raid.alignOri.CFrame = CFrame.fromMatrix(
				goal, Vector3.new(c, 0, -s), Vector3.new(-s, 0, -c), Vector3.new(0, 1, 0))
		end)

		local dist = (root.Position - mobPos).Magnitude
		local tolerance = math.abs(height) + raid.tolerance
		if dist <= tolerance then
			setStatus("Raid serang " .. raid.target.Name)
			raid.startAttack()
			return "attack"
		end

		setStatus(string.format("Raid kejar %s (%.0f studs)",
			raid.target.Name, dist))
		return "chase"
	end

	-- Tidak ada mob sama sekali.
	-- Wave dihitung di awal raidStep. Di sini cukup standby di tanah dan
	-- tunggu jeda selesai; wave akan naik saat jeda habis.
	raid.stopAttack()
	raid.target = nil
	raid.standby = true
	raid.standbyUnit(root, hum)

	-- Mendarat rapi bila masih melayang.
	local hit = nil
	pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { char }
		params.IgnoreWater = true
		hit = workspace:Raycast(root.Position, Vector3.new(0, -500, 0), params)
	end)
	if hit and (root.Position.Y - hit.Position.Y) > raid.landDist then
		pcall(function()
			char:PivotTo(CFrame.new(Vector3.new(root.Position.X, hit.Position.Y + 3.5, root.Position.Z)))
		end)
	end

	setStatus("Raid standby, menunggu mob")
	return "waitmob"
end

function raidStart()
	if raid.running then return end

	-- Jangan jalankan dua mesin hover sekaligus pada satu karakter.
	if RUNNING then
		setStatus("Matikan Asura dulu sebelum Raid")
		logForge("Raid ditolak: Asura masih berjalan")
		return
	end

	raid.running = true
	raid.token = raid.token + 1
	local myToken = raid.token

	raid.target = nil
	raid.attacking = false
	raid.lastSearchAt = 0
	raid.retryPhase = "idle"
	raid.retryTryAt = 0
	raid.retryDeadline = 0
	raid.retryCooldownAt = 0
	raid.entryPhase = "idle"
	raid.entryDone = false
	raid.battleAt = 0
	-- Putaran baru: izinkan kembali memanggil returnToIsland bila tiket
	-- habis lagi nanti.
	raid.leaving = false

	setPhase("RAID_MULAI")
	logForge("Raid dimulai")

	-- Diagnostik: apakah remote serangan ditemukan? Kalau baris ini
	-- "TIDAK ADA", karakter akan melayang menghampiri mob tetapi tidak
	-- pernah melukainya.
	task.spawn(function()
		task.wait(2)
		local has = weapon.hasToolActivated and weapon.hasToolActivated()
		logForge(has and "Diagnosa: remote ToolActivated DITEMUKAN"
			or "Diagnosa: remote ToolActivated TIDAK ADA")
	end)

	-- Pembaca tiket HANYA untuk Auto Raid.
	--
	-- Raid Biasa tidak boleh membaca tiket sama sekali (desain: scan,
	-- bunuh, retry saja).
	--
	-- Pengecekan BERKALA tiap 3 detik lewat raid.refreshTicket(), yang
	-- memusatkan aturan:
	--   * DI PULAU  -> pindai Stash (satu-satunya tempat yang dipindai).
	--   * DI ARENA  -> jangan pindai; pakai riwayat pulau - pemakaian.
	--   * DI LAIN   -> nilai tidak diketahui (nil), jangan pakai angka lama.
	-- Dengan begitu nilai tiket tidak pernah "nyangkut" di angka lama.
	raid.tiket = nil
	if cfg.autoRaid then
		-- Pasang feed server dulu. Kalau ReplicaWrite berhasil ditangkap,
		-- tiket terbaca tanpa membuka Stash dan berlaku di semua place.
		pcall(raid.hookTicketFeed)

		task.spawn(function()
			local warned = false
			local lastSource = nil
			local lastValue
			while raid.running and raid.token == myToken do
				local n, source = raid.refreshTicket()

				-- Di pulau, bila belum terbaca: buka tas sendiri.
				-- Loop ini boleh menunggu, jadi aman.
				if n == nil and source == "pulau" then
					n = raid.openStashForTicket()
					if n then source = "pulau" end
				end

				raid.tiket = n
				raid.tiketAt = os.clock()

				-- Catat perubahan sumber/nilai saja, agar log tidak banjir.
				if source ~= lastSource then
					lastSource = source
					if source == "pulau" then
						logForge("Tiket: memindai Stash di pulau")
					elseif source == "riwayat" then
						logForge(string.format(
							"Tiket: di arena, pakai riwayat pulau (sisa %s)",
							n and tostring(n) or "tidak ada"))
					else
						logForge("Tiket: di luar pulau/arena, nilai tidak diketahui")
					end
				end

				if n then
					if setTiketText then
						if source == "riwayat" then
							setTiketText(string.format("~%d / %d", n,
								tonumber(cfg.targetTiket) or 7))
						else
							setTiketText(string.format("%d / %d", n,
								tonumber(cfg.targetTiket) or 7))
						end
					end
					if lastValue ~= n or lastSource ~= source then
						logForge(string.format("Tiket: %d / %d", n,
							tonumber(cfg.targetTiket) or 7))
					end
					warned = false
				else
					if setTiketText then
						setTiketText(source == "pulau" and "BUKA STASH" or "-")
					end
					if source == "pulau" and not warned then
						warned = true
						logForge("Tiket: TIDAK TERBACA. Buka menu inventory (Stash), "
							.. "lalu pilih tab yang memuat Raid Ticket. "
							.. "Script akan membaca ulang otomatis.")
						setStatus("Buka menu inventory (Stash) untuk membaca tiket")
					end
				end

				lastValue = n
				task.wait(3)
			end
		end)
	end

	-- Simpan mode + antrekan script agar setelah pindah place
	-- (raid/guild/pulau) UI dan mesin muncul lagi sendiri.
	pcall(persist.save, "raid")
	pcall(persist.queueRejoin)

	if not cfg.autoRaid then
		-- Raid Biasa: murni pindai + serang + retry. TIDAK ada teleport,
		-- portal, CreateParty, cek place, atau baca tiket. Rute masuk
		-- DILEWATI TOTAL; gerbang langsung dibuka.
		--
		-- Konsekuensinya karakter harus SUDAH di arena. Kalau dinyalakan
		-- di pulau, ia hanya standby memindai ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ bukan teleport. Itu memang
		-- perilaku yang diminta.
		raid.entryPhase = "selesai"
		raid.entryDone = true
		raid.battleAt = 0
		logForge("Raid Biasa: rute masuk dilewati, langsung pindai & serang")
		setPhase("RAID_MULAI")
	else
		-- Auto Raid: berangkat HANYA bila tiket >= target, KECUALI
		-- karakter sudah berada di place arena (tiket sudah terpakai
		-- untuk masuk, jadi tinggal bertarung).
		--
		-- Kelayakan dicek ULANG tiap 3 detik, bukan sekali. Bila tiket
		-- masih kurang, script TIDAK teleport: pemain membuka Stash,
		-- menunggu tiket bertambah, dan begitu cukup raid berangkat
		-- sendiri tanpa start ulang.
		task.spawn(function()
			local lastLog = nil
			while raid.running and raid.token == myToken do
				if raid.inRaidPlace() then
					logForge("Auto Raid: sudah di place arena, langsung bertarung")
					pcall(raid.stopFarmAsura)
					raid.entryPhase = "selesai"
					return
				end

				-- Nilai tiket diambil SEGAR tiap putaran loop, bukan dari
				-- raid.tiket yang bisa tertinggal dari putaran sebelumnya.
				local tiket, sumber = raid.refreshTicket()

				-- Belum terbaca di pulau: buka tas sendiri. Gerbang ini
				-- berjalan di dalam task.spawn, jadi boleh menunggu.
				if tiket == nil and sumber == "pulau" then
					tiket = raid.openStashForTicket()
					if tiket then sumber = "pulau" end
				end

				raid.tiket = tiket
				local target = tonumber(cfg.targetTiket) or 7

				-- TIKET CUKUP: berangkat HANYA DARI PULAU.
				--
				-- Bukti bug nyata (forge_debug.log 00:21:10):
				--   Tiket: riwayat pulau disimpan 7/7
				--   Auto Raid: tiket 7 >= 7, berangkat
				--   Raid: mob terlihat, lewati rute masuk
				-- Padahal karakter masih di ARENA ASURA (fase 2 baru saja
				-- mulai). Farm Asura dihentikan di tengah tarung, lalu
				-- mesin raid menyerang bos Asura.
				--
				-- Karena itu saat tiket cukup:
				--   * di pulau          -> hentikan farm, berangkat.
				--   * di arena Asura    -> JANGAN cabut farm di tengah
				--     tarung; tunggu sampai karakter pulang sendiri.
				if tiket ~= nil and tiket >= target then
					-- Bila angka datang dari ReplicaWrite, itu kebenaran
					-- server dan berlaku di place mana pun. Kita tetap
					-- hanya berangkat dari pulau, karena rute masuk raid
					-- dimulai dari sana. Di arena Asura, angka itu
					-- berguna untuk memastikan tidak perlu farm lagi.
					if raid.onIsland() then
						logForge(string.format(
							"Auto Raid: tiket %d >= %d, berangkat dari pulau",
							tiket, target))
						pcall(raid.stopFarmAsura)
						-- Tutup tas sebelum bergerak: menu terbuka bisa
						-- menghalangi klik dan membuat rute tersendat.
						pcall(raid.closeStashIfOpen)
						break
					end
					-- Bukan di pulau (mis. arena Asura): tiket sudah cukup,
					-- tapi belum boleh berangkat.
					--
					-- JANGAN mematikan farm di sini. Bukti log 00:21:10:
					-- "Farm Asura: dihentikan" terjadi saat bos fase 2
					-- masih hidup, sehingga Asura tidak pernah mati dan
					-- karakter tidak pernah pulang. Biarkan siklus Asura
					-- selesai sendiri (bos mati -> karakter kembali ke
					-- pulau), baru kita berangkat.
					if lastLog ~= "pulang" then
						lastLog = "pulang"
						logForge("Auto Raid: tiket cukup, menunggu pulang ke pulau sebelum berangkat")
					end
					setStatus("Auto Raid: menunggu pulang ke pulau")
					task.wait(3)
				elseif tiket == nil then
					-- Nilai tidak diketahui.
					--
					-- Di arena Asura / place lain: JANGAN memulai farm dan
					-- JANGAN berangkat. Farm baru sah dijalankan dari pulau,
					-- setelah Stash benar-benar terbaca.
					if sumber == "luar" then
						if lastLog ~= "luar" then
							lastLog = "luar"
							logForge("Auto Raid: di luar pulau, tiket belum diketahui; menunggu pulang")
						end
						setStatus("Auto Raid: menunggu pulang ke pulau")
					else
						if lastLog ~= "tunggu" then
							lastLog = "tunggu"
							logForge("Auto Raid: menunggu tiket terbaca (buka Stash)")
						end
						setStatus("Auto Raid: menunggu tiket terbaca")
					end
					task.wait(3)
				else
					if lastLog ~= tiket then
						lastLog = tiket
						logForge(string.format(
							"Auto Raid: tiket %d < %d, farm Asura dulu",
							tiket, target))
					end
					setStatus(string.format(
						"Auto Raid: tiket %d/%d, farm Asura", tiket, target))
					-- Tiket kurang: JANGAN cuma diam. Jalankan mesin
					-- Asura untuk mengejar tiket, lalu cek lagi tiap 3 dtk.
					pcall(raid.startFarmAsura)
					task.wait(3)
				end
			end
			-- Keluar dari loop (berangkat / dihentikan): farm tidak boleh
			-- tertinggal berjalan.
			pcall(raid.stopFarmAsura)
			if not raid.running or raid.token ~= myToken then return end

			-- ------------------------------------------------------------
			-- RUTE MASUK ARENA
			-- ------------------------------------------------------------
			-- Checkpoint -> portal -> CreateParty/SetTier/Activate, lalu
			-- tunggu server memindahkan karakter ke arena.
			local root = getRoot()
			local bossHere = root and raid.findMob(root.Position, cfg.scanRadius)

			-- Lompati rute HANYA bila mob raid benar-benar terlihat DAN
			-- kita sedang di place arena raid. Tanpa syarat place, bos
			-- Asura yang kebetulan terdeteksi membuat rute dilewati.
			if bossHere and raid.inRaidPlace() then
				logForge("Raid: mob terlihat di place arena, lewati rute masuk")
				raid.entryPhase = "selesai"
				return
			end

			raid.entryToken = raid.entryToken + 1
			local entryTok = raid.entryToken

			local res = raid.entryFlow(entryTok)
			if not raid.running or raid.token ~= myToken then return end

			if res == "ok" then
				-- Server akan memindahkan karakter ke arena. Beri waktu.
				-- Penanda tiba: place berubah ATAU mob terlihat.
				logForge("Raid: menunggu teleport ke arena...")
				local waited = 0
				while waited < 25 and raid.running and raid.token == myToken do
					if raid.inRaidPlace() then
						logForge("Raid: tiba di place arena, mulai bertarung")
						return
					end
					local r2 = getRoot()
					if r2 and raid.findMob(r2.Position, cfg.scanRadius) then
						logForge("Raid: mob terlihat, mulai bertarung")
						return
					end
					task.wait(0.5)
					waited = waited + 0.5
				end
				if waited >= 25 then
					logForge("Raid: arena tidak terdeteksi setelah 25 detik")
					setStatus("Raid: arena tidak terdeteksi")
				end
			elseif res == "cooldown" then
				logForge("Raid: Activate ditolak (cooldown/tiket habis)")
				setStatus("Raid: cooldown atau tiket habis")
				raid.running = false
			elseif res == "config" then
				logForge("Raid: remote party tidak lengkap, berhenti")
				setStatus("Raid: PartyService tidak siap")
				raid.running = false
			end
		end)
	end

	task.spawn(function()
		local lastLogged = nil
		while raid.running and raid.token == myToken and gui.Parent do
			-- RETRY diperiksa LEBIH DULU. Kalau gerbang didahulukan,
			-- retry yang sudah aktif tidak akan diproses saat gerbang
			-- masih tertutup (mis. rute masuk gagal).
			if raid.retryPhase == "voting" then
				local okR, res = pcall(raid.stepRetry)
				if not okR then
					logForge("Raid retry error: " .. tostring(res))
				elseif res == "retried" then
					-- Vote diterima. Server memindahkan pemain ke arena baru.
					raid.target = nil
					raid.attacking = false
					raid.lastSearchAt = 0
					raid.retryPhase = "idle"
					raid.voteAccepted = false
					raid.retryGoneAt = nil
					raid.retryHits = 0
					-- Karakter butuh waktu hidup lagi setelah teleport.
					raid.retryCooldownAt = os.clock() + 10
					raid.battleAt = raid.retryCooldownAt
					-- Tutup gerbang lagi selama tenggang, KECUALI Raid Biasa.
					-- Raid Biasa tidak punya rute masuk untuk membuka gerbang;
					-- menutupnya membuat raid berhenti permanen setelah retry
					-- bila mob belum spawn.
					if not cfg.autoRaid then
						raid.entryDone = true
						raid.entryPhase = "selesai"
					else
						raid.entryDone = false
					end
					setPhase("RAID_MULAI")
					-- Satu retry yang DITERIMA memakai satu tiket.
					-- Dicatat di sini, di luar stepRetry, supaya hanya
					-- dihitung sekali walau stepRetry mengembalikan
					-- "retried" lewat cabang mana pun.
					pcall(raid.consumeTiket, "retry diterima")
					logForge("Raid: siklus baru setelah retry diterima")
				elseif res == "exhausted" then
					-- Retry tidak diterima. Untuk Auto Raid ini berarti
					-- tiket habis, jadi putaran selesai: kembali ke pulau
					-- dan siklus dimulai lagi di sana.
					if cfg.autoRaid then
						logForge("Raid: retry tidak diterima, Auto Raid pulang")
						raid.retryPhase = "idle"
						raid.target = nil
						raid.attacking = false
						raidClearHover()
						raid.disableNoclip()
						-- Layar hasil mungkin sudah tertutup; tunggu
						-- sebentar agar tombol GoToIsland bisa ditemukan.
						task.spawn(function()
							for _ = 1, 10 do
								if not raid.running then return end
								if raid.findRewardsButton("GoToIsland") then break end
								task.wait(1)
							end
							raid.returnToIsland("tiket habis / retry ditolak")
						end)
						-- Mesin tetap hidup menunggu teleport ke pulau.
						raid.retryCooldownAt = os.clock() + 15
						task.wait(raid.tick)
					else
						raid.running = false
						logForge("Raid: berhenti, retry gagal")
						setStatus("Raid berhenti: retry tidak diterima")
						break
					end
				end
				task.wait(raid.tick)

			-- GERPANG ENTRY: selama rute masuk belum selesai, raid.step
			-- tidak dijalankan. raid.step akan menyangka tidak ada mob lalu
			-- PivotTo mendarat, bertabrakan dengan rute checkpoint/portal.
			elseif not raid.entryDone then
				if raid.entryPhase == "gagal" then
					-- Rute gagal: ulangi, jangan diam selamanya.
					raid.entryPhase = "idle"
					raid.entryDone = false
					task.spawn(function()
						task.wait(3)
						if not raid.running or raid.token ~= myToken then return end
						if raid.inRaidPlace() then
							raid.entryPhase = "selesai"
							return
						end
						raid.entryToken = raid.entryToken + 1
						raid.entryFlow(raid.entryToken)
					end)
					logForge("Raid: rute masuk gagal, ulangi dalam 3 detik")
					task.wait(raid.tick)

				elseif raid.entryPhase == "selesai" then
					-- Pemicu jeda: PLACE arena, BUKAN mob terlihat.
					--
					-- Memakai "mob terlihat" berbahaya: bos Asura ikut
					-- terhitung mob (bug log 00:21:10), sehingga gerbang
					-- terbuka di tempat yang salah. Place adalah bukti
					-- yang tidak bisa salah.
					local inArena = raid.inRaidPlace()

					if inArena and raid.battleAt == 0 then
						raid.battleAt = os.clock() + raid.entryDelay
						logForge(string.format(
							"Raid: arena terdeteksi, jeda %.0fs sebelum bertarung",
							raid.entryDelay))
						setStatus("Raid: bersiap...")
					end

					if raid.battleAt > 0 and os.clock() >= raid.battleAt then
						raid.entryDone = true
						raid.battleAt = 0
						setPhase("RAID_MULAI")
						logForge("Raid: mulai bertarung")
						setStatus("Raid: memindai mob...")
					end
				end
				task.wait(raid.tick)

			else
				local ok, state = pcall(raid.step, myToken)
				if not ok then
					logForge("Raid error: " .. tostring(state))
				elseif state == "dead" then
					setStatus("Raid: karakter mati, standby")
					if lastLogged ~= "dead" then
						logForge("Raid: karakter mati, kembali standby")
					end
				elseif state == "done" then
					setStatus("Raid selesai, menunggu layar hasil")
					if lastLogged ~= "done" then
						logForge("Raid selesai, menunggu layar hasil")
					end
				end
				lastLogged = state

				-- Retry dimatikan pengguna: berhenti seperti biasa.
				if (state == "done" or state == "dead") and not cfg.raidRetry then
					raid.running = false
					break
				end

				task.wait(raid.tick)
			end
		end

		raidClearHover()
		raid.disableNoclip()
		raid.target = nil
		raid.attacking = false
		raid.retryPhase = "idle"
	end)
end

function raidStop()
	if not raid.running then return end
	raid.running = false
	raid.token = raid.token + 1
	raid.target = nil
	raid.attacking = false

	-- Farm Asura yang dijalankan Auto Raid juga harus ikut berhenti.
	-- Tanpa ini, mematikan Raid meninggalkan mesin Asura berjalan
	-- sendirian dan karakter terus terbang ke arena Asura.
	if raid.farming and raid.stopFarmAsura then
		pcall(raid.stopFarmAsura)
	end

	-- Mode dimatikan: hapus state agar tidak dilanjutkan otomatis
	-- setelah pindah place.
	pcall(persist.clear)

	local char = LocalPlayer and LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	raidClearHover()
	raid.disableNoclip()
	if hum then
		hum.PlatformStand = false
		hum.AutoRotate = true
		pcall(function() hum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
	end
	setPhase("BERHENTI")
	logForge("Raid dihentikan")
end

-- ------------------------------------------------------------
-- FARM ASURA UNTUK AUTO RAID
-- ------------------------------------------------------------
-- Auto Raid butuh tiket. Kalau tiket < target, jalankan mesin Asura
-- yang SUDAH ADA (fullCycle) alih-alih menulis ulang.
--
-- Beda penting dengan tombol "Asura's":
--   * TIDAK memanggil persist.save("asura"), karena mode yang disimpan
--     harus tetap "raid" agar rejoin melanjutkan Auto Raid.
--   * Tidak melalui raid.ensureAsuraLoop, karena fungsi itu menolak
--     berjalan selama raid.running (dan saat farm, raid.running = true).
--   * Bisa dihentikan kapan saja oleh raid.stopFarmAsura.
function raid.startFarmAsura()
	if raid.farming then return end
	if RUNNING then
		logForge("Farm Asura: mesin Asura sudah berjalan, pakai yang ada")
		raid.farming = true
		raid.farmToken = engineToken
		return
	end

	RUNNING = true
	engineToken = engineToken + 1
	raid.farming = true
	raid.farmToken = engineToken
	local myToken = engineToken

	-- Reset state tarung, sama seperti start Asura biasa.
	spawnWaitStart = os.clock()
	respawnStart = 0
	phase1Max = nil
	trackedBoss = nil
	lastTeleportPos = nil
	arenaPos = nil
	lastSwingAt = 0
	attacking = false
	stopGlide()
	setPhase("MENUNGGU")

	logForge("Farm Asura: tiket kurang, mulai farm tiket")
	setStatus("Auto Raid: farm Asura mengejar tiket")

	task.spawn(function()
		while RUNNING and engineToken == myToken and raid.farming do
			local ok, err = pcall(fullCycle, myToken)
			if ok then
				break
			end
			logForge("Farm Asura error: " .. tostring(err))
			pcall(clearHover)
			attacking = false
			if engineToken ~= myToken or not RUNNING or not raid.farming then break end
			task.wait(3)
		end
		if engineToken == myToken then
			RUNNING = false
			pcall(clearHover)
			attacking = false
			if raid.farming then
				raid.farming = false
				logForge("Farm Asura: siklus berhenti sendiri")
			end
		end
	end)
end

-- Apakah sasaran tiket untuk Auto Raid sudah tercapai?
--
-- Dipakai untuk MEMBERHENTIKAN siklus Asura lebih awal. Tanpa ini, setelah
-- Asura mati script tetap menunggu cooldown lalu menyerang Asura lagi,
-- padahal tiket sudah cukup: kejadian nyata di forge_debug.log
--   02:49:42  Boss defeated, kembali ke pulau
--   02:50:01  Portal: RequestTeleport      <- masuk Asura LAGI
--
-- Nilainya diambil lewat raid.refreshTicket(), sehingga memakai sumber
-- TERBAIK yang tersedia: ReplicaWrite bila ada, lalu Stash, lalu riwayat.
-- Versi sebelumnya hanya membaca Stash, sehingga di arena (atau saat
-- Stash tidak terbuka) fungsi ini buta padahal server sudah memberi angka.
function raid.farmGoalReached()
	if not cfg.autoRaid then return false end
	local target = tonumber(cfg.targetTiket) or 7

	local n = raid.refreshTicket()
	-- Urutan cadangan PENTING: riwayat (tiketIsland - pemakaian) lebih
	-- dapat dipercaya daripada raid.tiket, yang bisa tertinggal dari
	-- putaran sebelumnya. Di arena Asura tanpa replica, refreshTicket
	-- mengembalikan nil; memakai raid.tiket di situ bisa menjawab
	-- "belum cukup" padahal riwayat bilang cukup.
	if n == nil then n = raid.tiketNow() end
	if n == nil then n = raid.tiket end
	if n == nil then return false end

	raid.tiket = n
	return n >= target
end

-- Tunggu sampai tiket BENAR-BENAR bertambah setelah Asura mati.
--
-- Data lapangan: tier 4 menjatuhkan 3-4 tiket per match, dan hadiah itu
-- tidak selalu masuk seketika bos hilang. Bukti log pemain:
--   02:49:36  Boss hilang
--   02:49:39  Tiket: 6/7        <- masih angka SEBELUM hadiah
--   02:49:42  Boss defeated
-- Membaca sekali tepat setelah kill karena itu hampir selalu mendapat
-- angka lama, sehingga script menyimpulkan "belum cukup" lalu menyerang
-- Asura lagi padahal tiket sudah bertambah.
--
-- Fungsi ini memantau Stash tiap 1 detik sampai nilainya NAIK, atau
-- sampai batas waktu. Mengembalikan nilai terakhir dan apakah naik.
function raid.waitTicketGain(before, timeout)
	before = tonumber(before)
	local limit = tonumber(timeout) or 20
	local t0 = os.clock()
	local last = before

	while raid.running and os.clock() - t0 < limit do
		-- refreshTicket memakai ReplicaWrite bila tersedia, lalu Stash,
		-- lalu riwayat. Versi sebelumnya hanya mau membaca Stash saat
		-- berada di pulau, sehingga hadiah yang datang lewat ReplicaWrite
		-- (atau saat karakter masih di arena) tidak pernah terlihat.
		local n = raid.refreshTicket()
		if n then
			last = n
			if not before or n > before then
				raid.tiket = n
				logForge(string.format(
					"Farm Asura: tiket %s -> %d/%d",
					before and tostring(before) or "?", n,
					tonumber(cfg.targetTiket) or 7))
				return n, true
			end
		end
		task.wait(1)
	end

	if last then
		raid.tiket = last
		logForge(string.format(
			"Farm Asura: tiket tidak bertambah dalam %.0fs (tetap %d)",
			limit, last))
	end
	return last, false
end

function raid.stopFarmAsura()
	if not raid.farming then return end
	raid.farming = false
	raid.farmToken = nil

	if RUNNING then
		RUNNING = false
		engineToken = engineToken + 1
		attacking = false
		pcall(stopGlide)
		pcall(clearHover)
	end
	logForge("Farm Asura: dihentikan (tiket cukup atau Raid dimatikan)")
end

function raid.ensureAsuraLoop()
	if RUNNING then return end

	-- Sama seperti Raid: satu mesin hover pada satu karakter.
	if raid.running then
		setStatus("Matikan Raid dulu sebelum Asura")
		logForge("Asura ditolak: Raid masih berjalan")
		if asuraToggleRef then asuraToggleRef.Set(false) end
		return
	end

	RUNNING = true
	engineToken = engineToken + 1
	local myToken = engineToken

	-- Reset SEMUA state tarung. Tanpa ini, start ulang (OFF lalu ON) bisa
	-- mewarisi phaseName/trackedBoss dari pertarungan sebelumnya sehingga
	-- bos baru dideteksi tetapi tidak pernah diserang.
	spawnWaitStart = os.clock()
	respawnStart = 0
	phase1Max = nil
	trackedBoss = nil
	lastTeleportPos = nil
	arenaPos = nil
	lastSwingAt = 0
	attacking = false
	stopGlide()
	setPhase("MENUNGGU")

	-- Simpan mode + antrekan script agar setelah pindah place
	-- (arena/guild/pulau) UI dan mesin muncul lagi sendiri.
	pcall(persist.save, "asura")
	pcall(persist.queueRejoin)

	task.spawn(function()
		while RUNNING and engineToken == myToken do
			local ok, err = pcall(fullCycle, myToken)
			if ok then
				break
			end
			logForge("Error: " .. tostring(err))
			pcall(clearHover)
			attacking = false
			if engineToken ~= myToken or not RUNNING then break end
			task.wait(3)
		end

		-- Engine berhenti. JANGAN mematikan toggle sendiri: itu membuat
		-- tombol "Asura's" berubah OFF tanpa disentuh pengguna.
		-- Toggle hanya boleh berubah karena aksi pengguna (klik OFF atau
		-- STOP DARURAT), atau saat engine benar-benar keluar dari siklus.
		-- Di sini kita hanya merapikan state internal dan menjelaskan
		-- alasannya di log supaya perilakunya tidak membingungkan.
		if engineToken == myToken then
			RUNNING = false
			clearHover()
			setPhase("BERHENTI")
			setStatus("Engine berhenti")
			logForge("Engine berhenti; tombol Asura's tidak diubah otomatis")
		end
	end)
end

function raid.stopAsuraLoop()
	-- STOP darurat harus mematikan KEDUA mesin (Asura dan Raid),
	-- karena keduanya bisa berjalan bersamaan tanpa disadari.
	if raidStop then pcall(raidStop) end

	if not RUNNING then return end
	RUNNING = false
	engineToken = engineToken + 1
	attacking = false
	clearHover()
	setPhase("BERHENTI")
	setStatus("Dihentikan")
	logForge("STOP darurat ditekan")

	-- Mode dimatikan: hapus state agar tidak dilanjutkan otomatis.
	pcall(persist.clear)
end

arenaStart = raid.ensureAsuraLoop
arenaStop = raid.stopAsuraLoop

-- ===== MULAI =====
setPage("General")
setOpen(true)

-- Isi awal baris status agar tidak menampilkan "-" saat panel dibuka.
setModeText(cfg.autoRaid and "AUTO RAID" or "RAID BIASA")
setTiketText("-")

-- Catat boot ini. Kalau setelah pindah place baris baru tidak muncul di
-- forge_boot.log, berarti script memang tidak dijalankan ulang dan
-- masalahnya ada di queue_on_teleport, bukan di kode ini.
pcall(persist.logBoot)

-- PENTING: pasang antrean rejoin SETIAP kali script dijalankan, bukan
-- hanya saat Asura/Raid dinyalakan.
--
-- BUG yang pernah terjadi: queueRejoin hanya dipanggil di dalam
-- arenaStart/raidStart. Akibatnya, kalau pemain menjalankan script lalu
-- langsung pindah place tanpa menyalakan mode apa pun, antrean belum
-- pernah dipasang dan UI tidak muncul lagi di place baru.
--
-- Antrean bersifat "sekali pakai" di banyak executor. Karena script ini
-- dijalankan ulang di tiap place, baris ini otomatis memasang antrean
-- untuk perpindahan berikutnya.
pcall(persist.queueRejoin)

-- ------------------------------------------------------------
-- AUTO-RESUME setelah pindah place
-- ------------------------------------------------------------
-- Saat script dimuat ulang di place baru (arena raid / guild / pulau),
-- pengaturan dari sesi sebelumnya dipulihkan (Height, Speed, Scan, Tier).
--
-- PENTING: mesin TIDAK dinyalakan otomatis kecuali cfg.autoResume = true.
--
-- Bug yang pernah terjadi: auto-resume selalu menyalakan mode terakhir.
-- Kalau pemain sebelumnya memakai Asura, setiap reload akan menyalakan
-- Asura lagi. Akibatnya tombol Raid selalu ditolak ("Asura masih
-- berjalan") dan log menampilkan "Gagal mencapai portal" berulang ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚ÂÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬ÃƒÂ¢Ã¢â‚¬Å¾Ã‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€¦Ã‚Â¡ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã†â€™ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â¦ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¡ÃƒÆ’Ã†â€™Ãƒâ€ Ã¢â‚¬â„¢ÃƒÆ’Ã¢â‚¬Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Â¦Ãƒâ€šÃ‚Â¡
-- padahal pemain sedang menyalakan Raid.
--
-- Default sekarang: hanya pulihkan pengaturan, jangan nyalakan mesin.

task.spawn(function()
	if not persist.available() then return end

	local st = persist.read()
	if not st or not st.mode or st.mode == "off" then return end

	-- Abaikan state yang ditulis oleh sesi ini sendiri.
	if st.session == persist.session then return end

	persist.restoreSettings(st)

	-- Auto-resume SADAR PLACE.
	--
	-- Raid hanya dinyalakan bila kita benar-benar di arena raid.
	-- Di pulau utama, tidak ada yang dinyalakan.
	--
	-- PlaceId dibandingkan sebagai ANGKA, bukan string. game.PlaceId
	-- kadang terbaca sebagai float (mis. 84980181568016.0), sehingga
	-- perbandingan string bisa gagal padahal place-nya sama.
	local hereNum = tonumber(game.PlaceId)
	local raidNum = tonumber(cfg.raidPlaceId)
	local isRaidPlace = (hereNum ~= nil and raidNum ~= nil and hereNum == raidNum)

	if not cfg.autoResume then
		logForge("Rejoin: pengaturan dipulihkan (mesin tidak dinyalakan otomatis)")
		return
	end

	-- AUTO RAID BERSIKLUS: boleh dilanjutkan DI PULAU JUGA.
	--
	-- Sebelumnya rejoin menolak semua place selain arena:
	--   "Rejoin: bukan arena raid (place 74414241680540), mesin tidak dinyalakan"
	-- akibatnya setiap kali raid selesai dan game mengembalikan pemain ke
	-- pulau, tombol Raid mati dan siklus berhenti.
	--
	-- Untuk Auto Raid, pulau adalah TITIK MULAI siklus berikutnya: baca
	-- tiket, farm Asura bila kurang, lalu berangkat. Jadi diizinkan.
	--
	-- Raid Biasa tetap hanya di arena: mode itu tidak punya rute masuk,
	-- jadi menyalakannya di pulau hanya akan standby tanpa mob.
	local allowHere = isRaidPlace
	if not allowHere and st.autoRaid == "true" then
		allowHere = true
		logForge("Rejoin: Auto Raid di pulau, lanjutkan siklus tiket")
	end
	if not allowHere then
		logForge("Rejoin: bukan arena raid (place " .. tostring(game.PlaceId)
			.. "), mesin tidak dinyalakan")
		return
	end

	-- Tunggu karakter dan bos/mob tersedia.
	local waited = 0
	while waited < 30 do
		local char = LocalPlayer and LocalPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then break end
		task.wait(0.5)
		waited = waited + 0.5
	end
	if waited >= 30 then
		logForge("Rejoin: karakter tidak siap, auto-resume dibatalkan")
		return
	end

	task.wait(1)

	-- Cek ULANG state tepat sebelum menyalakan. Selama jeda di atas,
	-- pengguna bisa saja menekan OFF (yang menghapus file state).
	local st2 = persist.read()
	if not st2 or st2.mode ~= st.mode then
		logForge("Rejoin: state berubah/terhapus, auto-resume dibatalkan")
		return
	end

	if st2.mode == "raid" then
		if raid.running then return end
		logForge("Rejoin: melanjutkan mode Raid")
		-- Set(true) memanggil raidStart lewat ACTIONS. Guard di raidStart
		-- mencegah dobel, jadi cukup satu pintu.
		if raidToggleRef then
			raidToggleRef.Set(true)
		elseif raidStart then
			pcall(raidStart)
		end
	elseif st2.mode == "asura" then
		if RUNNING then return end
		logForge("Rejoin: melanjutkan mode Asura")
		if asuraToggleRef then
			asuraToggleRef.Set(true)
		elseif arenaStart then
			pcall(arenaStart)
		end
	end
end)
