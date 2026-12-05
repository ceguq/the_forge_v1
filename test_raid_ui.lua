-- ============================================================
-- test_raid_ui.lua - UJI UI: AUTO MASUK RAID
-- ------------------------------------------------------------
-- Mengikuti urutan KLIK yang terekam di data.md:
--
--   17:58:18  KLIK TopbarStandard > ... > TopbarMenu > IconButton
--                    > Menu > IconSpot > ClickRegion
--   17:58:21  KLIK TopbarMenu > Panel > Rows > Event
--   17:58:24  KLIK EventPageV2 > ... > Dungeons > Hit
--   17:58:26  KLIK EventPageV2 > ... > Select > Dungeon_2 > Hit
--   17:58:29  KLIK EventPageV2 > ... > SquadDown   (3x sampai 17:58:34)
--   17:58:40  KLIK EventPageV2 > ... > Hero > TierTile > Hit
--   17:58:43  KLIK Window > ... > TierList > List > Tier10
--   17:58:55  KLIK EventPageV2 > ... > Inner > FindMatch
--   17:58:56  OUT Search [RemoteFunction] "Tower Of Hell", 10, 1, 0
--
-- Panel ini TIDAK menebak remote. Semua tombol bekerja pada elemen GUI
-- nyata seperti klik manual, dengan dua cara:
--   a) memicu koneksi MouseButton1Click lewat getconnections (tanpa mouse)
--   b) klik sintetis VirtualInputManager di tengah tombol (panel kita
--      disembunyikan sesaat agar klik tidak mengenai panel ini)
--
-- Tombol penting:
--   AUTO (UI)    - jalankan 8 langkah berurutan, berhenti bila gagal
--   REMOTE SEARCH- uji langsung Search(dungeon, tier, squad, 0) tanpa UI
--   SALIN LOG    - salin seluruh log untuk laporan
--
-- Verifikasi: panel memasang hook __namecall untuk melihat OUT Search.
-- Bila tombol FindMatch benar, log harus memuat "OUT Search(...)".
-- ============================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
if genv.__RaidUiTestUnload then pcall(genv.__RaidUiTestUnload) end

-- Nilai bawaan mengikuti data.md.
local DUNGEON_DEFAULT = "Dungeon_2"   -- log: Select > Dungeon_2
local TIER_DEFAULT = 10               -- log: Search(..., 10, ...)
local SQUAD_DEFAULT = 1               -- log: 3x SquadDown, lalu Search(..., 1, ...)
local REMOTE_DUNGEON = "Tower Of Hell" -- log: argumen pertama Search

local state = {
	dungeon = DUNGEON_DEFAULT,
	tier = TIER_DEFAULT,
	squad = SQUAD_DEFAULT,
}

-- ------------------------------------------------------------
-- Panel
-- ------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "UjiRaidUi"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 998
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local function mk(cls, props)
	local o = Instance.new(cls)
	for k, v in pairs(props or {}) do o[k] = v end
	return o
end

local PANEL_W, PANEL_H = 470, 630

local panel = mk("Frame", {
	Parent = gui,
	Position = UDim2.fromOffset(24, 40),
	Size = UDim2.fromOffset(PANEL_W, PANEL_H),
	BackgroundColor3 = Color3.fromRGB(24, 26, 32),
	BorderSizePixel = 0,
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
	Text = "UJI AUTO MASUK RAID (UI)",
})

local infoBox = mk("Frame", {
	Parent = panel, Position = UDim2.fromOffset(12, 32),
	Size = UDim2.new(1, -24, 0, 150),
	BackgroundColor3 = Color3.fromRGB(16, 18, 22), BorderSizePixel = 0,
})
mk("UICorner", {Parent = infoBox, CornerRadius = UDim.new(0, 6)})
mk("UIPadding", {
	Parent = infoBox, PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 6),
})

local infoText = mk("TextLabel", {
	Parent = infoBox, BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 1, 0),
	Font = Enum.Font.Code, TextSize = 10, TextWrapped = false,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextColor3 = Color3.fromRGB(180, 220, 180), Text = "",
})

local logBox = mk("TextLabel", {
	Parent = panel, Position = UDim2.fromOffset(12, 188),
	Size = UDim2.new(1, -24, 0, 150),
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

local lines = {}
local function log(msg, level)
	local line = os.date("%H:%M:%S") .. " " .. tostring(msg)
	lines[#lines + 1] = line
	print("[RAIDUI] " .. ((level == "warn" and "[WARN] ") or "") .. line)
	local shown = {}
	for i = math.max(1, #lines - 12), #lines do shown[#shown + 1] = lines[i] end
	logBox.Text = table.concat(shown, "\n")
end

local function copyLog()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then
		ok = pcall(setclipboard, text)
	elseif type(toclipboard) == "function" then
		ok = pcall(toclipboard, text)
	end
	log(ok and ("Log disalin (" .. #lines .. " baris)") or "Clipboard tidak tersedia",
		ok and nil or "warn")
end

-- ------------------------------------------------------------
-- Pencarian elemen GUI
-- ------------------------------------------------------------
local function pg()
	return LP:FindFirstChild("PlayerGui")
end

-- EventPageV2 dan TopbarStandard dicari ulang hanya bila referensi lama
-- hilang. FindFirstChild(..., true) menelusuri SELURUH PlayerGui, dan
-- panel ini memanggilnya belasan kali per langkah; cache menjaga agar
-- proses klik tidak tersendat.
local eventRootCache, topbarCache

local function eventRoot()
	if eventRootCache and eventRootCache.Parent then return eventRootCache end
	eventRootCache = nil
	local g = pg()
	if not g then return nil end
	eventRootCache = g:FindFirstChild("EventPageV2", true)
	return eventRootCache
end

local function topbarRoot()
	if topbarCache and topbarCache.Parent then return topbarCache end
	topbarCache = nil
	local g = pg()
	if not g then return nil end
	topbarCache = g:FindFirstChild("TopbarStandard", true)
	return topbarCache
end

local function shortPath(obj, maxLen)
	maxLen = maxLen or 42
	local parts, node = {}, obj
	while node and node ~= pg() and #parts < 6 do
		table.insert(parts, 1, node.Name)
		node = node.Parent
	end
	local s = table.concat(parts, " > ")
	if #s > maxLen then
		s = "..." .. s:sub(-(maxLen - 3))
	end
	return s
end

-- Ambil objek yang benar-benar bisa diklik dari node yang ditemukan.
-- Di log, banyak baris berakhiran "> Hit", jadi node Frame dicek dulu
-- ke anak bernama Hit, lalu ke turunan GuiButton pertama.
local function asClickable(node)
	if not node then return nil, "node kosong" end
	if node:IsA("GuiButton") then return node end

	for _, nm in ipairs({ "Hit", "ClickRegion", "Click", "Button" }) do
		local c = node:FindFirstChild(nm, true)
		if c and c:IsA("GuiButton") then return c end
	end

	for _, c in ipairs(node:GetDescendants()) do
		if c:IsA("GuiButton") then return c end
	end
	return nil, "tidak ada GuiButton di " .. shortPath(node)
end

-- Apakah objek dan seluruh leluhurnya terlihat? Panel yang ditutup game
-- biasanya menyembunyikan Frame induknya (Visible = false), jadi ini cukup
-- untuk membedakan "sudah terbuka" dari "masih tersembunyi" tanpa
-- bergantung pada nama. Berhenti di ScreenGui.
local function visibleChain(obj)
	local node = obj
	local depth = 0
	while node and depth < 12 do
		if node:IsA("GuiObject") and not node.Visible then return false end
		if node:IsA("LayerCollector") then
			return node.Enabled ~= false
		end
		node = node.Parent
		depth = depth + 1
	end
	return true
end

local function findInEvent(name)
	local g = pg()
	if not g then return nil, "PlayerGui belum ada" end
	-- Semua tombol raid di log berada di bawah EventPageV2. Membatasi
	-- pencarian di sini penting: GetDescendants pada PlayerGui penuh
	-- membuat refresh panel tersendat.
	local root = eventRoot()
	if not root then
		-- Sebagian elemen (mis. Window) bisa sudah dibuat sebelum
		-- EventPageV2 muncul; cari di Window sebagai cadangan.
		local win = g:FindFirstChild("Window", true)
		if not win then return nil, "EventPageV2 belum tampil" end
		local found = win:FindFirstChild(name, true)
		if not found then return nil, name .. " belum tampil" end
		return found
	end
	local found = root:FindFirstChild(name, true)
	if not found then return nil, name .. " belum tampil" end
	return found
end

local function resolveMenu()
	local g = pg()
	if not g then return nil, "PlayerGui belum ada" end
	-- Path di log: TopbarStandard > Holders > Left > TopbarMenu > ... ClickRegion
	local topbar = topbarRoot()
	local left = topbar and topbar:FindFirstChild("Left", true)
	local top = (left and left:FindFirstChild("TopbarMenu", true))
		or g:FindFirstChild("TopbarMenu", true)
	if not top then return nil, "TopbarMenu tidak ada" end
	local click = top:FindFirstChild("ClickRegion", true)
	return click or top
end

local function resolveEventRow()
	local topbar = topbarRoot()
	if not topbar then return nil, "menu belum dibuka (TopbarStandard tidak ada)" end

	local rows = topbar:FindFirstChild("Rows", true)
	if not rows then return nil, "menu belum dibuka (Rows tidak ada)" end
	local row = rows:FindFirstChild("Event", true)
	if not row then return nil, "baris Event belum tampil" end
	return row
end

local function resolveDungeonsTab()
	return findInEvent("Dungeons")
end

local function resolveDungeon()
	return findInEvent(state.dungeon)
end

local function resolveSquadDown()
	return findInEvent("SquadDown")
end

local function resolveTierTile()
	return findInEvent("TierTile")
end

local function resolveTierItem()
	local g = pg()
	if not g then return nil, "PlayerGui belum ada" end
	-- Log: Window > Frame > Content > Dungeon > Hero > TierList > List > Tier10
	local list = nil
	local root = eventRoot()
	if root then list = root:FindFirstChild("TierList", true) end
	if not list then
		local win = g:FindFirstChild("Window", true)
		list = win and win:FindFirstChild("TierList", true)
	end
	if not list then return nil, "TierList belum tampil (klik TierTile)" end

	local wanted = tostring(state.tier)
	local node = list:FindFirstChild("Tier" .. wanted, true)
		or list:FindFirstChild("Tier " .. wanted, true)
	if not node then return nil, "Tier" .. wanted .. " tidak ditemukan" end
	return node
end

local function resolveFindMatch()
	return findInEvent("FindMatch")
end

local steps = {
	{ name = "BUKA MENU", resolve = resolveMenu },
	{ name = "TAB EVENT", resolve = resolveEventRow },
	{ name = "DUNGEONS", resolve = resolveDungeonsTab },
	{ name = "PILIH DUNGEON", resolve = resolveDungeon },
	{ name = "SQUAD -1", resolve = resolveSquadDown },
	{ name = "TIER TILE", resolve = resolveTierTile },
	{ name = "PILIH TIER", resolve = resolveTierItem },
	{ name = "FIND MATCH", resolve = resolveFindMatch },
}

-- ------------------------------------------------------------
-- Baca teks / nilai squad
-- ------------------------------------------------------------
local function cleanText(t)
	if type(t) ~= "string" then return nil end
	t = t:gsub("%s+", " ")
	t = t:gsub("^%s+", ""):gsub("%s+$", "")
	if t == "" then return nil end
	return t
end

local function readText(obj)
	if not obj then return nil end
	if obj:IsA("TextLabel") or obj:IsA("TextButton") then
		local t = cleanText(obj.Text)
		if t then return t end
	end
	for _, d in ipairs(obj:GetDescendants()) do
		if d:IsA("TextLabel") then
			local t = cleanText(d.Text)
			if t then return t end
		end
	end
	return nil
end

local function readSquad()
	local g = pg()
	if not g then return nil end
	local node = g:FindFirstChild("SquadValue", true)
	if not node then return nil end
	local text = readText(node)
	if not text then return nil end
	local n = tonumber(text:match("%d+"))
	return n
end

local function dungeonNames()
	local g = pg()
	if not g then return {} end
	local selectNode = g:FindFirstChild("Select", true)
	-- Jangan menelusuri seluruh PlayerGui: pohonnya besar. Tanpa Select,
	-- daftar dungeon memang belum dibuka.
	if not selectNode then return {} end

	local names = {}
	for _, c in ipairs(selectNode:GetDescendants()) do
		if c.Name:match("^Dungeon_%d+$") then
			names[#names + 1] = c.Name
		end
	end
	table.sort(names, function(a, b)
		return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0)
	end)
	return names
end

local function dungeonDisplay()
	local node = findInEvent(state.dungeon)
	local text = node and readText(node)
	if text then return text end
	if state.dungeon == DUNGEON_DEFAULT then return REMOTE_DUNGEON end
	return state.dungeon
end

-- ------------------------------------------------------------
-- Hook OUT remote (verifikasi FindMatch)
-- ------------------------------------------------------------
local hook = { active = true, original = nil, lastOut = nil, busy = false }
-- Hanya Search (penanda FindMatch) dan Vote (retry) yang dicatat. "State"
-- sengaja tidak ikut: nama itu umum dan bisa membanjiri log.
local WATCH = { Search = true, Vote = true }

local function summarizeArgs(...)
	local parts = {}
	local n = select("#", ...)
	for i = 1, math.min(n, 4) do
		local v = select(i, ...)
		local t = type(v)
		if t == "string" then
			parts[#parts + 1] = string.format("%q", v)
		elseif t == "number" or t == "boolean" or t == "nil" then
			parts[#parts + 1] = tostring(v)
		else
			parts[#parts + 1] = "<" .. t .. ">"
		end
	end
	if n > 4 then parts[#parts + 1] = "..." end
	return table.concat(parts, ", ")
end

local function installHook()
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		log("HOOK: hookmetamethod tidak tersedia; OUT Search tidak terekam", "warn")
		return
	end
	local ok, err = pcall(function()
		local original
		original = hookmetamethod(game, "__namecall", function(self, ...)
			-- Guard: log() sendiri memanggil method Roblox (mis. print),
			-- yang bisa masuk kembali ke __namecall dan membuat rekursi.
			if hook.active and not hook.busy then
				hook.busy = true
				pcall(function()
					local okm, m = pcall(getnamecallmethod)
					if okm and (m == "FireServer" or m == "InvokeServer") then
						local okn, name = pcall(function() return self.Name end)
						if okn and type(name) == "string" and WATCH[name] then
							log("OUT " .. name .. "(" .. summarizeArgs(...) .. ")")
							hook.lastOut = { name = name, at = os.clock() }
						end
					end
				end)
				hook.busy = false
			end
			return original(self, ...)
		end)
		hook.original = original
	end)
	if ok then
		log("HOOK: __namecall aktif (memantau Search/Vote)")
	else
		log("HOOK gagal: " .. tostring(err), "warn")
	end
end

-- ------------------------------------------------------------
-- Klik elemen
-- ------------------------------------------------------------
local function clickButton(btn)
	if not btn then return false, "tombol kosong" end

	local pos, size = btn.AbsolutePosition, btn.AbsoluteSize
	local usable = pos and size and size.X >= 1 and size.Y >= 1

	-- a) Klik sintetis VirtualInputManager. Ini jalur PALING MIRIP klik
	--    manual: engine Roblox sendiri yang meneruskan pointer ke
	--    GuiButton, jadi listener Activated / MouseButton1Click game
	--    sama-sama terpicu.
	if usable then
		local vim = game:GetService("VirtualInputManager")
		if vim then
			local x, y = pos.X + size.X * 0.5, pos.Y + size.Y * 0.5

			-- Panel uji bisa menutupi tombol game. Sembunyikan sesaat
			-- hanya bila tombol memang berada di bawah panel, supaya
			-- klik sintetis mengenai elemen game.
			local pp, ps = panel.AbsolutePosition, panel.AbsoluteSize
			local overlap = panel.Visible and pp and ps
				and x >= pp.X and x <= pp.X + ps.X
				and y >= pp.Y and y <= pp.Y + ps.Y
			local wasEnabled = gui.Enabled
			if overlap then
				gui.Enabled = false
				task.wait(0.05)
			end
			local ok = pcall(function()
				vim:SendMouseMoveEvent(x, y, game)
				task.wait(0.03)
				vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
				task.wait(0.03)
				vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
			end)
			if overlap then
				task.wait(0.05)
				gui.Enabled = wasEnabled
			end

			if ok then
				return true, string.format("VIM (%.0f, %.0f)", x, y)
			end
		end
	end

	-- b) Cadangan: panggil handler klik tanpa input mouse.
	if type(getconnections) == "function" then
		local ok, conns = pcall(getconnections, btn.MouseButton1Click)
		if ok and type(conns) == "table" and #conns > 0 then
			local fired = 0
			for _, c in ipairs(conns) do
				local good = pcall(function()
					if type(c.Function) == "function" then
						c.Function()
						fired = fired + 1
					end
				end)
				if not good then
					pcall(function()
						if type(c.func) == "function" then
							c.func()
							fired = fired + 1
						end
					end)
				end
			end
			if fired > 0 then
				return true, "sinyal (" .. fired .. " handler)"
			end
		end
	end

	if not usable then
		return false, "ukuran tombol 0 (tersembunyi?)"
	end
	return false, "tidak bisa diklik (VIM & sinyal gagal)"
end

local function waitUntil(fn, seconds, tick)
	local t0 = os.clock()
	tick = tick or 0.1
	while os.clock() - t0 < seconds do
		local ok, v = pcall(fn)
		if ok and v then return true, os.clock() - t0 end
		task.wait(tick)
	end
	return false, seconds
end

-- ------------------------------------------------------------
-- Status
-- ------------------------------------------------------------
local function refresh()
	local ok, err = pcall(function()
		local out = {}
		for i, st in ipairs(steps) do
			local node, why = st.resolve()
			if node then
				local vis = visibleChain(node)
				out[#out + 1] = string.format("%d %-13s %s  %s",
					i, st.name, vis and "OK " or "HID", shortPath(node))
			else
				out[#out + 1] = string.format("%d %-13s --  %s",
					i, st.name, why or "belum tampil")
			end
		end
		out[#out + 1] = string.format("Setelan: tier=%d squad=%d %s",
			state.tier, state.squad, state.dungeon)
		infoText.Text = table.concat(out, "\n")
	end)
	if not ok then
		log("refresh error: " .. tostring(err), "warn")
	end
end

-- Tahap langkah dianggap siap bila node ada DAN rantai induknya terlihat.
-- Game sering membiarkan panel tertutup di PlayerGui dengan Visible=false;
-- mengekliknya tidak akan mengirim apa pun.
local function stepReady(index)
	local st = steps[index]
	if not st then return false end
	local node = st.resolve()
	if not node then return false end
	return visibleChain(node)
end

-- ------------------------------------------------------------
-- Jalankan satu langkah
-- ------------------------------------------------------------
local function doStep(index, quiet)
	local st = steps[index]
	if not st then return false end

	local node, why = st.resolve()
	if not node then
		if not quiet then log("Langkah " .. index .. " (" .. st.name .. "): " .. tostring(why), "warn") end
		refresh()
		return false, why
	end

	local btn, whyBtn = asClickable(node)
	if not btn then
		if not quiet then
			log("Langkah " .. index .. " (" .. st.name .. "): " .. tostring(whyBtn), "warn")
		end
		refresh()
		return false, whyBtn
	end

	local ok, how = clickButton(btn)
	log(string.format("%d. %s -> %s [%s]", index, st.name,
		shortPath(btn), ok and tostring(how) or ("GAGAL: " .. tostring(how))),
		ok and "ok" or "warn")
	refresh()
	return ok
end

-- ------------------------------------------------------------
-- Setelan: kotak angka + pilih dungeon
-- ------------------------------------------------------------
local function labeledLabel(text, x, w)
	mk("TextLabel", {
		Parent = panel, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(x, 344), Size = UDim2.fromOffset(w, 26),
		Font = Enum.Font.GothamBold, TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(150, 158, 175), Text = text,
	})
end

labeledLabel("TIER", 12, 34)
labeledLabel("SQUAD", 96, 48)

local function numberBox(x, minV, maxV, getter, setter)
	local box = mk("TextBox", {
		Parent = panel, Position = UDim2.fromOffset(x, 344),
		Size = UDim2.fromOffset(44, 26),
		BackgroundColor3 = Color3.fromRGB(34, 37, 46), BorderSizePixel = 0,
		Font = Enum.Font.Code, TextSize = 11, ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.fromRGB(235, 238, 245),
		Text = tostring(getter()),
	})
	mk("UICorner", {Parent = box, CornerRadius = UDim.new(0, 5)})
	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if not n then
			box.Text = tostring(getter())
			return
		end
		n = math.floor(n)
		if n < minV then n = minV end
		if n > maxV then n = maxV end
		box.Text = tostring(n)
		setter(n)
		refresh()
	end)
	return box
end

numberBox(48, 1, 15,
	function() return state.tier end,
	function(n) state.tier = n end)

numberBox(144, 1, 8,
	function() return state.squad end,
	function(n) state.squad = n end)

local dungeonBtn
local function cycleDungeon()
	local names = dungeonNames()
	if #names == 0 then
		log("DUNGEON: daftar belum terbaca (buka tab Dungeons dulu)", "warn")
		return
	end
	local idx = table.find(names, state.dungeon) or 1
	state.dungeon = names[(idx % #names) + 1]
	dungeonBtn.Text = "DUNGEON: " .. state.dungeon
	log("Dungeon dipilih: " .. state.dungeon)
	refresh()
end

dungeonBtn = mk("TextButton", {
	Parent = panel, Position = UDim2.fromOffset(194, 344),
	Size = UDim2.fromOffset(264, 26),
	BackgroundColor3 = Color3.fromRGB(52, 60, 80), BorderSizePixel = 0,
	AutoButtonColor = false,
	Font = Enum.Font.GothamBold, TextSize = 10,
	TextColor3 = Color3.fromRGB(235, 238, 245),
	Text = "DUNGEON: " .. state.dungeon,
})
mk("UICorner", {Parent = dungeonBtn, CornerRadius = UDim.new(0, 5)})
dungeonBtn.MouseButton1Click:Connect(function()
	local ok, e = pcall(cycleDungeon)
	if not ok then log("cycle dungeon error: " .. tostring(e), "warn") end
end)

-- ------------------------------------------------------------
-- Tombol langkah + AUTO
-- ------------------------------------------------------------
local btnY = 378
local function stepButton(index)
	local b = mk("TextButton", {
		Parent = panel, Position = UDim2.fromOffset(12, btnY),
		Size = UDim2.new(1, -24, 0, 24),
		BackgroundColor3 = Color3.fromRGB(40, 44, 56), BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(225, 230, 238),
		Text = string.format(" %d. %s", index, steps[index].name),
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 5)})
	mk("UIPadding", {Parent = b, PaddingLeft = UDim.new(0, 8)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(doStep, index)
		if not ok then log("ERROR langkah " .. index .. ": " .. tostring(e), "warn") end
	end)
	btnY = btnY + 26
	return b
end

for i = 1, #steps do stepButton(i) end

local auto = { running = false, token = 0 }
local autoBtn
local function setAutoLabel()
	if not autoBtn then return end
	if auto.running then
		autoBtn.Text = "STOP AUTO"
		autoBtn.BackgroundColor3 = Color3.fromRGB(120, 52, 52)
	else
		autoBtn.Text = "AUTO (UI)"
		autoBtn.BackgroundColor3 = Color3.fromRGB(46, 92, 66)
	end
end

local function stopAuto()
	if not auto.running then return end
	auto.token = auto.token + 1
	auto.running = false
	setAutoLabel()
	log("AUTO dihentikan", "warn")
end

local function autoEnter()
	if auto.running then stopAuto(); return end

	auto.token = auto.token + 1
	local my = auto.token
	auto.running = true
	setAutoLabel()

	task.spawn(function()
		local function alive()
			return auto.running and my == auto.token
		end
		local function fail(msg)
			log("AUTO berhenti: " .. tostring(msg), "warn")
			auto.running = false
			setAutoLabel()
			refresh()
		end

		log(string.format("AUTO mulai: tier=%d squad=%d %s",
			state.tier, state.squad, state.dungeon))

		-- 1. Menu: lewati bila baris Event sudah terlihat.
		if not stepReady(2) then
			if not doStep(1) then return fail("buka menu gagal") end
			local ok = waitUntil(function()
				return stepReady(2)
			end, 3)
			if not ok then return fail("baris Event tidak muncul") end
		else
			log("Menu sudah terbuka, langkah 1 dilewati")
		end
		if not alive() then return end

		-- 2. Tab Event.
		if not doStep(2) then return fail("tab Event gagal") end
		if not waitUntil(function()
			return stepReady(3)
		end, 4) then
			return fail("sidebar Dungeons tidak muncul")
		end
		if not alive() then return end

		-- 3. Sidebar Dungeons.
		if not doStep(3) then return fail("tab Dungeons gagal") end
		if not waitUntil(function()
			return stepReady(4)
		end, 4) then
			return fail("daftar dungeon tidak muncul")
		end
		if not alive() then return end

		-- 4. Pilih dungeon.
		if not doStep(4) then return fail("pilih " .. state.dungeon .. " gagal") end
		if not waitUntil(function()
			return stepReady(6) or stepReady(5)
		end, 4) then
			return fail("detail dungeon tidak muncul")
		end
		if not alive() then return end

		-- 5. Squad: turunkan sampai target; bila nilai tak terbaca,
		--    tiru log (3x SquadDown).
		local cur = readSquad()
		if cur then
			log("Squad terbaca: " .. cur .. " -> target " .. state.squad)
			local guard = 0
			while cur > state.squad and guard < 12 do
				if not alive() then return end
				if not doStep(5) then return fail("SquadDown gagal") end
				task.wait(0.35)
				cur = readSquad()
				guard = guard + 1
			end
		else
			log("Nilai SquadValue tidak terbaca; SquadDown 3x seperti log")
			for _ = 1, 3 do
				if not alive() then return end
				if not doStep(5) then return fail("SquadDown gagal") end
				task.wait(0.35)
			end
		end
		if not alive() then return end

		-- 6. Buka daftar tier (lewati bila sudah terbuka).
		local tierOpen = stepReady(7)
		if not tierOpen then
			if not doStep(6) then return fail("TierTile gagal") end
			if not waitUntil(function()
				return stepReady(7)
			end, 4) then
				return fail("TierList tidak terbuka")
			end
		else
			log("TierList sudah terbuka, langkah 6 dilewati")
		end
		if not alive() then return end

		-- 7. Pilih tier.
		if not doStep(7) then return fail("pilih Tier" .. state.tier .. " gagal") end
		task.wait(0.6)
		if not alive() then return end

		-- 8. FindMatch + verifikasi OUT Search.
		hook.lastOut = nil
		if not doStep(8) then return fail("FindMatch gagal") end
		local ok = waitUntil(function()
			return hook.lastOut and hook.lastOut.name == "Search" and true or false
		end, 3)
		if ok then
			log("VERIFIKASI: OUT Search terkirim")
		else
			log("VERIFIKASI: OUT Search belum terlihat (hook tidak aktif?)", "warn")
		end

		if alive() then
			auto.running = false
			setAutoLabel()
			log("AUTO selesai")
			refresh()
		end
	end)
end

autoBtn = mk("TextButton", {
	Parent = panel, Position = UDim2.fromOffset(12, 590),
	Size = UDim2.fromOffset(214, 28),
	BackgroundColor3 = Color3.fromRGB(46, 92, 66), BorderSizePixel = 0,
	AutoButtonColor = false,
	Font = Enum.Font.GothamBold, TextSize = 11,
	TextColor3 = Color3.fromRGB(245, 247, 250), Text = "AUTO (UI)",
})
mk("UICorner", {Parent = autoBtn, CornerRadius = UDim.new(0, 6)})
autoBtn.MouseButton1Click:Connect(function()
	autoEnter()
end)

-- ------------------------------------------------------------
-- Uji remote Search (tanpa klik UI)
-- ------------------------------------------------------------
local function findRemote(name)
	local RS = game:GetService("ReplicatedStorage")
	local ok, direct = pcall(function() return RS:FindFirstChild(name, true) end)
	if ok and direct and (direct:IsA("RemoteFunction") or direct:IsA("RemoteEvent")) then
		return direct
	end
	return nil
end

local function remoteSearch()
	local remote = findRemote("Search")
	if not remote then
		log("REMOTE: Search tidak ditemukan di ReplicatedStorage", "warn")
		return
	end
	if not remote:IsA("RemoteFunction") then
		log("REMOTE: Search bukan RemoteFunction", "warn")
		return
	end

	local args = { dungeonDisplay(), state.tier, state.squad, 0 }
	log(string.format("REMOTE: Search(%q, %d, %d, 0)", args[1], args[2], args[3]))

	task.spawn(function()
		local ok, ret = pcall(function()
			return remote:InvokeServer(table.unpack(args))
		end)
		if ok then
			log("REMOTE: balasan -> " .. tostring(ret))
		else
			log("REMOTE gagal: " .. tostring(ret), "warn")
		end
	end)
end

local remoteBtn = mk("TextButton", {
	Parent = panel, Position = UDim2.fromOffset(226, 590),
	Size = UDim2.fromOffset(232, 28),
	BackgroundColor3 = Color3.fromRGB(112, 78, 40), BorderSizePixel = 0,
	AutoButtonColor = false,
	Font = Enum.Font.GothamBold, TextSize = 11,
	TextColor3 = Color3.fromRGB(245, 247, 250), Text = "REMOTE SEARCH",
})
mk("UICorner", {Parent = remoteBtn, CornerRadius = UDim.new(0, 6)})
remoteBtn.MouseButton1Click:Connect(function()
	local ok, e = pcall(remoteSearch)
	if not ok then log("REMOTE error: " .. tostring(e), "warn") end
end)

-- ------------------------------------------------------------
-- Tombol kecil di bar
-- ------------------------------------------------------------
local function barButton(text, x, w, color, callback)
	local b = mk("TextButton", {
		Parent = bar, Position = UDim2.fromOffset(x, 3),
		Size = UDim2.fromOffset(w, 20),
		BackgroundColor3 = color, BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 9,
		TextColor3 = Color3.fromRGB(245, 247, 250), Text = text,
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 4)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(callback)
		if not ok then log("ERROR: " .. tostring(e), "warn") end
	end)
	return b
end

barButton("SALIN", PANEL_W - 104, 46, Color3.fromRGB(60, 84, 60), copyLog)
barButton("TUTUP", PANEL_W - 52, 46, Color3.fromRGB(96, 44, 44), function()
	genv.__RaidUiTestUnload()
end)

-- ------------------------------------------------------------
-- Drag panel + toggle RightShift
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
genv.__RaidUiTestUnload = function()
	hook.active = false
	auto.token = auto.token + 1
	auto.running = false
	if toggleConn then pcall(function() toggleConn:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	genv.__RaidUiTestUnload = nil
end

installHook()
refresh()
log("Siap. Urutan mengikuti data.md; tier=" .. state.tier .. ", squad=" .. state.squad)
log("Tekan AUTO (UI) atau langkah 1..8 satu per satu. RightShift menyembunyikan panel.")
