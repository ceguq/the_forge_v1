-- ============================================================
-- buka_tas.lua - BUKA TAS / STASH
-- ------------------------------------------------------------
-- CARA MEMBUKA: tekan tombol keyboard "T".
--
-- Dikonfirmasi pemain: "tas bisa dibuka pakai shortcut T".
-- Terverifikasi di game: script berhasil membuka tas via sinyal
-- "BackpackGui > Backpack > Hotbar > 12", dan pemain menegaskan
-- shortcut T juga membukanya. T lebih andal karena tidak bergantung
-- pada posisi/nama tombol GUI.
--
-- STRUKTUR MENU (hasil DUMP di game):
--   PlayerGui.Menu                     (ScreenGui, Enabled=true)
--     └─ Frame
--         └─ Frame
--             └─ Menus                 (vis=false saat tertutup)
--                 ├─ Tools, Index, Quests, Achievements
--                 ├─ Stash  -> TabBar, ItemPanel
--                 └─ Profile, Shop
--
-- Jadi "tas terbuka" = node Stash terlihat.
--
-- Pemakaian:
--   1. Jalankan script  -> panel muncul.
--   2. Klik "BUKA TAS"   -> menekan T, lalu memverifikasi Stash terbuka.
--   3. Klik "TUTUP TAS"  -> menekan T lagi.
--   RightShift menyembunyikan panel.
-- ============================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
if genv.__BukaTasUnload then pcall(genv.__BukaTasUnload) end

-- ------------------------------------------------------------
-- Panel
-- ------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "BukaTas"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 998
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local function mk(cls, props)
	local o = Instance.new(cls)
	for k, v in pairs(props or {}) do o[k] = v end
	return o
end

local W, H = 420, 372

local panel = mk("Frame", {
	Parent = gui, Position = UDim2.fromOffset(24, 40),
	Size = UDim2.fromOffset(W, H),
	BackgroundColor3 = Color3.fromRGB(24, 26, 32), BorderSizePixel = 0,
})
mk("UICorner", {Parent = panel, CornerRadius = UDim.new(0, 10)})
mk("UIStroke", {Parent = panel, Color = Color3.fromRGB(60, 64, 78), Thickness = 1})

local bar = mk("Frame", {
	Parent = panel, Size = UDim2.new(1, 0, 0, 26),
	BackgroundColor3 = Color3.fromRGB(34, 37, 46), BorderSizePixel = 0,
})
mk("UICorner", {Parent = bar, CornerRadius = UDim.new(0, 10)})
mk("TextLabel", {
	Parent = bar, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -120, 1, 0),
	Font = Enum.Font.GothamBold, TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(235, 238, 245),
	Text = "BUKA TAS (shortcut T)",
})

local statusBox = mk("Frame", {
	Parent = panel, Position = UDim2.fromOffset(12, 32),
	Size = UDim2.new(1, -24, 0, 84),
	BackgroundColor3 = Color3.fromRGB(16, 18, 22), BorderSizePixel = 0,
})
mk("UICorner", {Parent = statusBox, CornerRadius = UDim.new(0, 6)})
mk("UIPadding", {
	Parent = statusBox, PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 6),
})

local statusText = mk("TextLabel", {
	Parent = statusBox, BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 1, 0),
	Font = Enum.Font.Code, TextSize = 10, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextColor3 = Color3.fromRGB(180, 220, 180), Text = "",
})

local logBox = mk("TextLabel", {
	Parent = panel, Position = UDim2.fromOffset(12, 124),
	Size = UDim2.new(1, -24, 0, 128),
	BackgroundColor3 = Color3.fromRGB(12, 14, 18), BorderSizePixel = 0,
	TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.Code, TextSize = 10,
	TextColor3 = Color3.fromRGB(200, 200, 140), Text = "",
})
mk("UICorner", {Parent = logBox, CornerRadius = UDim.new(0, 6)})
mk("UIPadding", {
	Parent = logBox, PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 8),
})

-- ------------------------------------------------------------
-- Log lewat Heartbeat (bebas error "lacking capability Plugin")
-- ------------------------------------------------------------
local lines = {}
local dirty = true
local pendingStatus = nil

local function flushGui()
	if pendingStatus then
		local t = pendingStatus
		pendingStatus = nil
		pcall(function()
			if statusText.Parent then statusText.Text = t end
		end)
	end
	if not dirty then return end
	dirty = false
	local shown = {}
	for i = math.max(1, #lines - 10), #lines do shown[#shown + 1] = lines[i] end
	local text = table.concat(shown, "\n")
	pcall(function()
		if logBox.Parent then logBox.Text = text end
	end)
end

local function log(msg, level)
	local line = os.date("%H:%M:%S") .. " " .. tostring(msg)
	lines[#lines + 1] = line
	dirty = true
	pcall(function()
		print("[TAS] " .. ((level == "warn" and "[WARN] ") or "") .. line)
	end)
end

pcall(function()
	game:GetService("RunService").Heartbeat:Connect(flushGui)
end)

-- ------------------------------------------------------------
-- Util
-- ------------------------------------------------------------
local function isA(node, cls)
	local ok, res = pcall(function() return node:IsA(cls) end)
	return ok and res
end

local function propOf(node, name)
	local ok, v = pcall(function() return node[name] end)
	if ok then return v end
	return nil
end

local function visibleChain(obj)
	local node, depth = obj, 0
	while node and depth < 14 do
		if node == gui then return false end
		if isA(node, "GuiObject") then
			if propOf(node, "Visible") == false then return false end
		elseif isA(node, "ScreenGui") then
			if propOf(node, "Enabled") == false then return false end
		end
		if isA(node, "LayerCollector") then
			if propOf(node, "Enabled") == false then return false end
			if isA(node, "ScreenGui") then return true end
		end
		node = node.Parent
		depth = depth + 1
	end
	return true
end

local function pg()
	return LP:FindFirstChild("PlayerGui")
end

local function shortPath(obj)
	local parts, node = {}, obj
	while node and node ~= pg() and #parts < 5 do
		table.insert(parts, 1, node.Name)
		node = node.Parent
	end
	return table.concat(parts, " > ")
end

-- ------------------------------------------------------------
-- Apakah tas terbuka?  (Stash terlihat)
-- ------------------------------------------------------------
-- Path dari DUMP:
--   PlayerGui.Menu.Frame.Frame.Menus.Stash
-- Deklarasi maju: findStash dipakai clickTab/waitTabActive, dan
-- fireSignals/clickVim didefinisikan di bawah.
local fireSignals, clickVim
local waitTabActive
-- Kotak nama tab, dipakai selectTab() yang didefinisikan sebelum UI dibuat.
local tabBox

local function findStash()
	local g = pg()
	if not g then return nil end
	local menu = g:FindFirstChild("Menu")
	if not menu then return nil end
	local node = menu
	for _, name in ipairs({ "Frame", "Frame", "Menus", "Stash" }) do
		if not node then return nil end
		node = node:FindFirstChild(name)
	end
	if node and visibleChain(node) then return node end
	return nil
end

local function findMenus()
	local g = pg()
	if not g then return nil end
	local menu = g:FindFirstChild("Menu")
	if not menu then return nil end
	local node = menu
	for _, name in ipairs({ "Frame", "Frame", "Menus" }) do
		if not node then return nil end
		node = node:FindFirstChild(name)
	end
	if node and visibleChain(node) then return node end
	return nil
end

local function isOpen()
	local stash = findStash()
	if stash then return true, "Stash terlihat" end
	local menus = findMenus()
	if menus then return true, "Menus terlihat" end
	return false, nil
end

-- ------------------------------------------------------------
-- Tab di dalam Stash
-- ------------------------------------------------------------
-- Struktur dari log pemain:
--   Menu > Frame > Frame > Menus > Stash > TabBar > Tabs > Quest
--
-- Artinya tombol tab ada di bawah TabBar/Tabs. Nama tab terlihat seperti
-- "Quest" -- dan itu sebabnya setelah menekan T, isi yang tampil adalah
-- daftar quest, bukan item.
local function findTabBar()
	local stash = findStash()
	if not stash then return nil end
	local tb = stash:FindFirstChild("TabBar", true)
	if tb and visibleChain(tb) then return tb end
	return nil
end

-- Wadah tombol tab. Biasanya "Tabs" di dalam TabBar; kalau tidak ada,
-- pakai TabBar itu sendiri.
local function findTabsContainer()
	local tb = findTabBar()
	if not tb then return nil end
	local tabs = tb:FindFirstChild("Tabs", true)
	if tabs then return tabs end
	return tb
end

-- Daftar tombol tab (hanya yang terlihat).
local function listTabs()
	local container = findTabsContainer()
	if not container then return {} end
	local out = {}
	pcall(function()
		for _, d in ipairs(container:GetDescendants()) do
			if isA(d, "GuiButton") and visibleChain(d) then
				out[#out + 1] = d
			end
		end
	end)
	return out
end

-- Daftar nama tab yang tersedia, untuk pesan bantuan.
-- Tab TIDAK punya teks label ("teks="""), jadi namanya diambil dari
-- nama node: All, Ore, Essence, Quest, Rune, Consumable.
local function availableTabNames()
	local tabs = listTabs()
	local names = {}
	for _, d in ipairs(tabs) do
		names[#names + 1] = tostring(d.Name)
	end
	if #names == 0 then return "(belum ada tab terlihat)" end
	return table.concat(names, ", ")
end

-- Cari tab berdasarkan nama (tidak peka huruf besar/kecil, cocok sebagian).-- Cari tab berdasarkan nama (tidak peka huruf besar/kecil, cocok sebagian).
local function findTabByName(name)
	if type(name) ~= "string" or name == "" then return nil end
	local want = name:lower()
	local tabs = listTabs()
	local exact, partial

	for _, d in ipairs(tabs) do
		local n = tostring(d.Name):lower()
		-- Teks label juga diperiksa: nama node bisa "Tab1" sedangkan
		-- tulisannya "Items".
		local text = ""
		if isA(d, "TextButton") or isA(d, "TextLabel") then
			local t = propOf(d, "Text")
			if type(t) == "string" then text = t:lower() end
		end

		if n == want or text == want then
			exact = d
			break
		end
		if not partial and (n:find(want, 1, true) or text:find(want, 1, true)) then
			partial = d
		end
	end

	return exact or partial
end

-- Klik satu tab dan pastikan isinya berganti.
local function clickTab(tab)
	if not tab then return false, "tab tidak ada" end

	local okS, howS = fireSignals(tab)
	if okS and waitTabActive(tab, 0.6) then
		return true, "sinyal [" .. howS .. "]"
	end

	local okV, howV = clickVim(tab)
	if okV and waitTabActive(tab, 0.6) then
		return true, "klik [" .. howV .. "]"
	end

	return false, "tidak ada efek"
end

-- Tab dianggap aktif bila punya penanda "Current"/"Selected", atau bila
-- isi panel berganti (kita pakai penanda bila ada; kalau tidak, anggap
-- berhasil selama kliknya diterima).
waitTabActive = function(tab, seconds)
	-- Cari penanda di dalam tab.
	local marker
	pcall(function()
		marker = tab:FindFirstChild("Current", true)
			or tab:FindFirstChild("Selected", true)
			or tab:FindFirstChild("Active", true)
			or tab:FindFirstChild("Underline", true)
	end)
	if not marker then
		-- Tidak ada penanda: anggap berhasil bila klik diterima.
		return true
	end
	local t0 = os.clock()
	while os.clock() - t0 < seconds do
		if visibleChain(marker) then return true end
		task.wait(0.08)
	end
	return false
end

-- ------------------------------------------------------------
-- Klik elemen (dipakai untuk tab)
-- ------------------------------------------------------------
local function connCount(sig)
	if type(getconnections) ~= "function" then return nil end
	local ok, conns = pcall(getconnections, sig)
	if ok and type(conns) == "table" then return #conns end
	return nil
end

fireSignals = function(btn)
	local node = btn
	for level = 1, 5 do
		if not node then break end
		for _, pair in ipairs({
			{ "MouseButton1Click", node.MouseButton1Click },
			{ "Activated", node.Activated },
		}) do
			local sigName, sig = pair[1], pair[2]
			if sig then
				local n = connCount(sig)
				-- Hanya picu bila jumlah handler diketahui >0, atau tidak
				-- bisa diketahui. Jangan mengaku sukses saat handler=0.
				if n == nil or n > 0 then
					local ok = false
					if type(firesignal) == "function" then
						ok = pcall(firesignal, sig)
					end
					if ok then
						return true, string.format("%s %s", sigName,
							n and (n .. " handler") or "?")
					end
				end
			end
		end
		node = node.Parent
	end
	return false, "handler=0"
end

clickVim = function(btn)
	local pos, size = btn.AbsolutePosition, btn.AbsoluteSize
	if not pos or not size or size.X < 1 or size.Y < 1 then
		return false, "ukuran 0"
	end
	local x, y = pos.X + size.X * 0.5, pos.Y + size.Y * 0.5
	if y < 0 then return false, "di luar layar" end

	local vim = game:GetService("VirtualInputManager")
	if not vim then return false, "VIM tidak ada" end

	-- Sembunyikan panel bila menutupi tombol.
	local pp, ps = panel.AbsolutePosition, panel.AbsoluteSize
	local overlap = panel.Visible and pp and ps
		and x >= pp.X and x <= pp.X + ps.X
		and y >= pp.Y and y <= pp.Y + ps.Y
	if overlap then
		gui.Enabled = false
		task.wait(0.05)
	end

	local ok = pcall(function()
		vim:SendMouseMoveEvent(x, y, game)
		task.wait(0.12)
		vim:SendMouseMoveEvent(x, y, game)
		task.wait(0.08)
		vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
		task.wait(0.06)
		vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
	end)

	if overlap then
		task.wait(0.05)
		gui.Enabled = true
	end

	if ok then return true, string.format("VIM (%.0f, %.0f)", x, y) end
	return false, "VIM gagal"
end

-- ------------------------------------------------------------
-- Tekan tombol keyboard
-- ------------------------------------------------------------
local function pressKey(keyCode, label)
	-- 1) VirtualInputManager: cara paling mirip pemain menekan tombol.
	local vim = game:GetService("VirtualInputManager")
	if vim and type(vim.SendKeyEvent) == "function" then
		local ok = pcall(function()
			vim:SendKeyEvent(true, keyCode, false, game)
			task.wait(0.06)
			vim:SendKeyEvent(false, keyCode, false, game)
		end)
		if ok then return true, "VIM" end
	end

	-- 2) API executor.
	if type(keypress) == "function" then
		local ok = pcall(keypress, keyCode)
		if ok then return true, "keypress" end
	end

	return false, "tidak ada API keyboard"
end

-- ------------------------------------------------------------
-- Status
-- ------------------------------------------------------------
local status = { lastVia = nil, attempts = 0 }

local function pushStatus()
	local rows = {}
	local open, why = isOpen()
	rows[#rows + 1] = "Tas: " .. (open and ("TERBUKA (" .. tostring(why) .. ")")
		or "tertutup")
	if status.lastVia then
		rows[#rows + 1] = "Terakhir via: " .. status.lastVia
	end
	rows[#rows + 1] = "Percobaan: " .. status.attempts
	pendingStatus = table.concat(rows, "\n")
end

local function waitOpen(seconds)
	local t0 = os.clock()
	while os.clock() - t0 < seconds do
		if isOpen() then return true end
		task.wait(0.1)
	end
	return false
end

-- ------------------------------------------------------------
-- Buka / tutup
-- ------------------------------------------------------------
-- Tekan T satu kali, tanpa mengharapkan arah tertentu.
local function tapT()
	status.attempts = status.attempts + 1
	local ok, how = pressKey(Enum.KeyCode.T, "T")
	if not ok then
		log("Gagal mengirim tombol T: " .. tostring(how), "warn")
		return false, how
	end
	log("Tekan T (" .. tostring(how) .. ")")
	return true, how
end

-- Tunggu sampai status tas berubah menjadi `wantOpen`.
local function waitState(wantOpen, seconds)
	local t0 = os.clock()
	while os.clock() - t0 < seconds do
		local open = isOpen()
		if open == wantOpen then return true end
		task.wait(0.1)
	end
	return false
end

-- Pilih tab item (dipakai setelah tas terbuka).
local function selectTab()
	local wanted = tabBox and tabBox.Text or ""
	if wanted == "" then return end

	local tab = findTabByName(wanted)
	if not tab then
		log("Tab " .. wanted .. " tidak ditemukan. Tersedia: "
			.. availableTabNames(), "warn")
		return
	end

	local okTab, howTab = clickTab(tab)
	log(string.format("Pilih tab %s: %s", wanted,
		okTab and howTab or ("GAGAL " .. tostring(howTab))),
		okTab and "ok" or "warn")
end

-- BUKA tas: hanya bila sedang tertutup.
local function openTas()
	local open, why = isOpen()
	if open then
		log("Tas sudah terbuka (" .. tostring(why) .. "); tidak menekan T")
		selectTab()
		return true
	end

	local ok, how = tapT()
	if not ok then return false end

	if waitState(true, 1.2) then
		status.lastVia = "T (" .. tostring(how) .. ")"
		log("BERHASIL: tas terbuka via T")
		selectTab()
		pushStatus()
		return true
	end

	log("T ditekan tetapi tas tidak terdeteksi terbuka", "warn")
	pushStatus()
	return false
end

-- TUTUP tas: hanya bila sedang terbuka.
local function closeTas()
	local open = isOpen()
	if not open then
		log("Tas sudah tertutup; tidak menekan T")
		pushStatus()
		return true
	end

	local ok, how = tapT()
	if not ok then return false end

	if waitState(false, 1.2) then
		status.lastVia = "T (" .. tostring(how) .. ") menutup"
		log("BERHASIL: tas tertutup via T")
		pushStatus()
		return true
	end

	log("T ditekan tetapi tas masih terlihat terbuka", "warn")
	pushStatus()
	return false
end

-- ------------------------------------------------------------
-- Tombol panel
-- ------------------------------------------------------------
local function button(text, x, w, color, fn)
	local b = mk("TextButton", {
		Parent = panel, Position = UDim2.fromOffset(x, H - 74),
		Size = UDim2.fromOffset(w, 30),
		BackgroundColor3 = color, BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 11,
		TextColor3 = Color3.fromRGB(245, 247, 250), Text = text,
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 5)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(fn)
		if not ok then log("ERROR: " .. tostring(e), "warn") end
	end)
end

button("BUKA TAS (T)", 12, 148, Color3.fromRGB(46, 92, 66), function()
	task.spawn(openTas)
end)

button("TEKAN T", 166, 88, Color3.fromRGB(60, 70, 100), function()
	task.spawn(function()
		-- Mentah: hanya menekan T tanpa menebak arah.
		local ok = tapT()
		if ok then
			local open = isOpen()
			log("Setelah T: " .. (open and "terbuka" or "tertutup"))
		end
		pushStatus()
	end)
end)

button("TUTUP TAS (T)", 260, 148, Color3.fromRGB(120, 52, 52), function()
	task.spawn(closeTas)
end)

button("SALIN LOG", 288, 120, Color3.fromRGB(60, 84, 60), function()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then ok = pcall(setclipboard, text) end
	if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, text) end
	log(ok and ("Log disalin (" .. #lines .. " baris)") or "Clipboard tidak tersedia",
		ok and nil or "warn")
end)

-- Baris kedua: pemilihan tab + daftar tab.
local function smallButton(text, x, y, w, color, fn)
	local b = mk("TextButton", {
		Parent = panel, Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, 24),
		BackgroundColor3 = color, BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 9,
		TextColor3 = Color3.fromRGB(245, 247, 250), Text = text,
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 4)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(fn)
		if not ok then log("ERROR: " .. tostring(e), "warn") end
	end)
	return b
end

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, H - 104), Size = UDim2.fromOffset(38, 24),
	Font = Enum.Font.GothamBold, TextSize = 10,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(150, 158, 175), Text = "TAB",
})

tabBox = mk("TextBox", {
	Parent = panel, Position = UDim2.fromOffset(54, H - 104),
	Size = UDim2.fromOffset(96, 24),
	BackgroundColor3 = Color3.fromRGB(34, 37, 46), BorderSizePixel = 0,
	Font = Enum.Font.Code, TextSize = 10, ClearTextOnFocus = false,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = Color3.fromRGB(235, 238, 245),
	Text = "All",   -- tab yang menampilkan semua item (termasuk tiket)
})
mk("UICorner", {Parent = tabBox, CornerRadius = UDim.new(0, 5)})

smallButton("PILIH TAB", 156, H - 104, 92, Color3.fromRGB(52, 60, 80), function()
	local name = tabBox.Text
	if name == nil or name == "" then
		log("Nama tab kosong", "warn")
		return
	end
	local tab = findTabByName(name)
	if not tab then
		log("Tab '" .. name .. "' tidak ditemukan. Tersedia: "
			.. availableTabNames(), "warn")
		return
	end
	local ok, how = clickTab(tab)
	log(string.format("Pilih tab %s (%s): %s",
		name, shortPath(tab), ok and how or ("GAGAL " .. tostring(how))),
		ok and "ok" or "warn")
	pushStatus()
end)

smallButton("DAFTAR TAB", 254, H - 104, 96, Color3.fromRGB(60, 70, 100), function()
	local tabs = listTabs()
	log("Tab terlihat (" .. #tabs .. "):")
	for i = 1, math.min(#tabs, 20) do
		local d = tabs[i]
		local text = ""
		if isA(d, "TextButton") or isA(d, "TextLabel") then
			local t = propOf(d, "Text")
			if type(t) == "string" then text = t end
		end
		log(string.format("  %s | teks=%q", shortPath(d), text))
	end
	pushStatus()
end)

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, H - 40), Size = UDim2.new(1, -24, 0, 32),
	Font = Enum.Font.Gotham, TextSize = 9, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(130, 138, 155),
	Text = "Menekan tombol T sungguhan (VirtualInputManager), lalu memeriksa "
		.. "apakah Stash benar-benar terbuka. RightShift menyembunyikan panel.",
})

-- ------------------------------------------------------------
-- Drag & toggle
-- ------------------------------------------------------------
local dragging, dragStart, startPos
bar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging, dragStart, startPos = true, input.Position, panel.Position
	end
end)
bar.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end)
UIS.InputChanged:Connect(function(input)
	if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
		local d = input.Position - dragStart
		panel.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
	end
end)

local toggleConn = UIS.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		panel.Visible = not panel.Visible
	end
end)

-- ------------------------------------------------------------
-- Unload & mulai
-- ------------------------------------------------------------
genv.__BukaTasUnload = function()
	if toggleConn then pcall(function() toggleConn:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	genv.__BukaTasUnload = nil
end

local open0, why0 = isOpen()
log("Siap. Tombol T membuka/menutup tas.")
log("Status awal: " .. (open0 and ("terbuka (" .. tostring(why0) .. ")") or "tertutup"))
pushStatus()
