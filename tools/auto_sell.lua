-- ============================================================
-- auto_sell.lua - JUAL SEMUA lewat NPC Sell (setara tekan E)
-- ------------------------------------------------------------
-- Kenapa BUKAN Knit:
--   InventoryService.RF.SellAllStash memerlukan GAMEPASS.
--   Tanpa gamepass server membalas 0 / nil / Resolved-kosong.
--   Jadi jalur yang benar adalah alur UI biasa, sama seperti pemain.
--
-- Alur (dari log pemain yang BERHASIL):
--   1. Tekan E di NPC Forge/Sell   -> dialog "Yes."
--   2. Klik "Yes."                 -> panel Sell terbuka
--   3. Klik SelectAll
--   4. Klik Accept                 -> dialog "Deal."
--   5. Klik "Deal."                -> item terjual
--
-- KENAPA fireproximityprompt:
--   ProximityPrompts > Forge adalah BillboardGui (GUI 3D). Tombol di
--   dalamnya punya handler=0 dan AbsolutePosition-nya tidak valid
--   (pernah terbaca 32,52 sehingga yang terbuka menu Roblox).
--   fireproximityprompt() memicu prompt dengan cara yang SAH -- sama
--   persis dengan menekan E -- tanpa perlu kursor.
--
-- Setelah prompt terpicu, dialog & panel Sell berada di ScreenGui
-- (posisinya nyata), jadi aman diklik.
-- ============================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
if genv.__AutoSellUnload then pcall(genv.__AutoSellUnload) end

-- ------------------------------------------------------------
-- Konfigurasi
-- ------------------------------------------------------------
local cfg = {
	nearRadius = 30,     -- studs: cari prompt terdekat dalam radius ini
	afterPrompt = 4,     -- detik menunggu dialog "Yes."
	afterYes = 4,        -- detik menunggu panel Sell
	afterAccept = 6,     -- detik menunggu dialog "Deal."
	gap = 0.4,           -- jeda antar langkah
}

-- ------------------------------------------------------------
-- Panel
-- ------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "AutoSell"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 998
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local function mk(cls, props)
	local o = Instance.new(cls)
	for k, v in pairs(props or {}) do o[k] = v end
	return o
end

local W, H = 440, 400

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
	Text = "JUAL SEMUA (tekan E di NPC sell)",
})

local statusBox = mk("Frame", {
	Parent = panel, Position = UDim2.fromOffset(12, 32),
	Size = UDim2.new(1, -24, 0, 104),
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
	Parent = panel, Position = UDim2.fromOffset(12, 144),
	Size = UDim2.new(1, -24, 0, 168),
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
-- Log lewat Heartbeat
-- ------------------------------------------------------------
local lines = {}
local dirty = true
local pendingStatus = nil
local pendingMain = nil
local mainBtn

local function flushGui()
	if pendingStatus then
		local t = pendingStatus
		pendingStatus = nil
		pcall(function()
			if statusText.Parent then statusText.Text = t end
		end)
	end
	if pendingMain ~= nil then
		local running = pendingMain
		pendingMain = nil
		if mainBtn and mainBtn.Parent then
			pcall(function()
				if running then
					mainBtn.Text = "BEKERJA..."
					mainBtn.BackgroundColor3 = Color3.fromRGB(120, 92, 52)
				else
					mainBtn.Text = "JUAL SEMUA"
					mainBtn.BackgroundColor3 = Color3.fromRGB(46, 92, 66)
				end
			end)
		end
	end
	if not dirty then return end
	dirty = false
	local shown = {}
	for i = math.max(1, #lines - 13), #lines do shown[#shown + 1] = lines[i] end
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
		print("[SELL] " .. ((level == "warn" and "[WARN] ") or "") .. line)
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

local function connCount(sig)
	if type(getconnections) ~= "function" then return nil end
	local ok, conns = pcall(getconnections, sig)
	if ok and type(conns) == "table" then return #conns end
	return nil
end

local function getRoot()
	local ch = LP.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- ------------------------------------------------------------
-- Klik (hanya untuk tombol di ScreenGui)
-- ------------------------------------------------------------
local function fireSignals(btn)
	local node = btn
	for level = 1, 5 do
		if not node then break end
		-- Akses properti WAJIB lewat pcall: BillboardGui tidak punya
		-- MouseButton1Click, dan menyentuhnya melempar error.
		local sigList = {
			{ "MouseButton1Click", propOf(node, "MouseButton1Click") },
			{ "Activated", propOf(node, "Activated") },
		}
		for _, pair in ipairs(sigList) do
			local sigName, sig = pair[1], pair[2]
			if sig then
				local n = connCount(sig)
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

local function inScreenGui(btn)
	local node, depth = btn, 0
	while node and depth < 12 do
		if isA(node, "ScreenGui") then return true end
		if isA(node, "BillboardGui") then return false end
		node = node.Parent
		depth = depth + 1
	end
	return false
end

local function clickVim(btn)
	if not isA(btn, "GuiObject") then return false, "bukan GuiObject" end
	local pos = propOf(btn, "AbsolutePosition")
	local size = propOf(btn, "AbsoluteSize")
	if not pos or not size or size.X < 1 or size.Y < 1 then
		return false, "ukuran 0"
	end
	local x = pos.X + size.X * 0.5
	local y = pos.Y + size.Y * 0.5
	if y < 0 then return false, "di luar layar" end

	local vim = game:GetService("VirtualInputManager")
	if not vim then return false, "VIM tidak ada" end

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

local function click(btn)
	local ok, how = fireSignals(btn)
	if ok then return true, how end

	if not inScreenGui(btn) then
		return false, string.format(
			"sinyal gagal (%s); klik mouse tidak aman untuk BillboardGui",
			tostring(how))
	end

	local okV, howV = clickVim(btn)
	if okV then return true, howV end
	return false, tostring(how)
end

-- ------------------------------------------------------------
-- Tekan E (setara menekan tombol prompt)
-- ------------------------------------------------------------
local function pressKey(keyCode)
	local vim = game:GetService("VirtualInputManager")
	if vim and type(vim.SendKeyEvent) == "function" then
		local ok = pcall(function()
			vim:SendKeyEvent(true, keyCode, false, game)
			task.wait(0.06)
			vim:SendKeyEvent(false, keyCode, false, game)
		end)
		if ok then return true, "VIM SendKeyEvent" end
	end
	if type(keypress) == "function" then
		local ok = pcall(keypress, keyCode)
		if ok then return true, "keypress" end
	end
	return false, "tidak ada API keyboard"
end

-- ------------------------------------------------------------
-- Cari ProximityPrompt sell terdekat
-- ------------------------------------------------------------
-- Deklarasi maju: triggerSellPrompt() memakainya untuk memeriksa efek,
-- padahal fungsinya didefinisikan setelahnya.
local findDialogueButton

local SELL_HINTS = { "forge", "sell", "jual", "merchant", "shop", "trader" }

local function hintMatch(text)
	text = tostring(text or ""):lower()
	for _, h in ipairs(SELL_HINTS) do
		if text:find(h, 1, true) then return true end
	end
	return false
end

local function findSellPrompt()
	local root = getRoot()
	local origin = root and root.Position

	local best, bestDist, bestName
	pcall(function()
		for _, d in ipairs(workspace:GetDescendants()) do
			if isA(d, "ProximityPrompt") and propOf(d, "Enabled") ~= false then
				local own = tostring(d.Name)
				local par = d.Parent and tostring(d.Parent.Name) or ""
				local part = d.Parent
				local pos = part and propOf(part, "Position")

				local dist
				if pos and origin then
					local dx, dy, dz = pos.X - origin.X, pos.Y - origin.Y, pos.Z - origin.Z
					dist = math.sqrt(dx * dx + dy * dy + dz * dz)
				end

				local named = hintMatch(own) or hintMatch(par)
				local near = dist and dist <= cfg.nearRadius

				-- Utamakan yang namanya cocok; kalau tidak ada, yang terdekat.
				if named and (not bestDist or (dist and dist < bestDist)) then
					best, bestDist, bestName = d, dist or 0, own
				elseif near and not best and (not bestDist or dist < bestDist) then
					best, bestDist, bestName = d, dist, own
				end
			end
		end
	end)

	return best, bestDist, bestName
end

-- ------------------------------------------------------------
-- Pemicu prompt: fireproximityprompt, atau tekan E
-- ------------------------------------------------------------
-- Percobaan pemicu. Semua cara dicoba; berhenti HANYA bila dialog
-- "Yes." benar-benar muncul. Log mencatat cara mana yang berhasil,
-- jadi tidak ada lagi "dipicu tapi tidak terjadi apa-apa".
local function triggerSellPrompt()
	local prompt, dist, name = findSellPrompt()
	local attempts = {}

	local function dialogAda()
		return findDialogueButton("Yes.") ~= nil
	end

	-- Tunggu efek setelah satu cara dicoba.
	local function tungguEfek(seconds)
		local t0 = os.clock()
		while os.clock() - t0 < (seconds or 1.5) do
			if dialogAda() then return true end
			task.wait(0.1)
		end
		return false
	end

	-- 1) fireproximityprompt pada prompt yang ditemukan.
	if prompt and type(fireproximityprompt) == "function" then
		local ok = pcall(fireproximityprompt, prompt)
		attempts[#attempts + 1] = string.format("fireproximityprompt(%s)=%s",
			tostring(name), tostring(ok))
		if ok and tungguEfek(1.5) then
			return true, "fireproximityprompt(" .. tostring(name) .. ")"
		end
	end

	-- 2) fireproximityprompt pada SEMUA prompt dalam radius.
	--    Prompt bernama generik "ProximityPrompt" bisa jadi bukan yang
		--    dimaksud; jadi semuanya dicoba satu per satu.
	if type(fireproximityprompt) == "function" then
		local root = getRoot()
		local origin = root and root.Position
		local tried = 0
		local okAll = pcall(function()
			for _, d in ipairs(workspace:GetDescendants()) do
				if isA(d, "ProximityPrompt") and propOf(d, "Enabled") ~= false
					and tried < 12 then
					local part = d.Parent
					local pos = part and propOf(part, "Position")
					local near = true
					if pos and origin then
						local dx, dy, dz = pos.X - origin.X, pos.Y - origin.Y, pos.Z - origin.Z
						near = math.sqrt(dx * dx + dy * dy + dz * dz) <= cfg.nearRadius
					end
					if near then
						tried = tried + 1
						pcall(fireproximityprompt, d)
						if tungguEfek(0.8) then
							attempts[#attempts + 1] = "prompt#" .. tried .. "=OK"
							return true
						end
					end
				end
			end
			return false
		end)
		if okAll and dialogAda() then
			return true, "fireproximityprompt(salah satu prompt)"
		end
		attempts[#attempts + 1] = "coba " .. tried .. " prompt"
	end

	-- 3) Tekan E berkali-kali (pemain sering perlu beberapa kali).
	for i = 1, 4 do
		local okKey, howKey = pressKey(Enum.KeyCode.E)
		attempts[#attempts + 1] = string.format("E#%d=%s", i, tostring(okKey))
		if okKey and tungguEfek(1.2) then
			return true, "tekan E (" .. tostring(howKey) .. ")"
		end
	end

	if not prompt then
		return false, string.format(
			"tidak ada prompt dalam %d studs; dicoba: %s",
			cfg.nearRadius, table.concat(attempts, ", "))
	end
	return false, "semua cara gagal: " .. table.concat(attempts, ", ")
end
-- ------------------------------------------------------------
-- Pencarian elemen UI
-- ------------------------------------------------------------
findDialogueButton = function(wantText)
	local g = pg()
	if not g then return nil end

	local function norm(t)
		return tostring(t):lower()
			:gsub("[%[%]\"']", "")
			:gsub("[%s%.!?,:;]+", "")
	end

	local want = norm(wantText)
	if want == "" then return nil end

	local exact, partial
	pcall(function()
		for _, d in ipairs(g:GetDescendants()) do
			if isA(d, "GuiButton") and visibleChain(d) then
				local text = propOf(d, "Text")
				if type(text) == "string" then
					local clean = norm(text)
					if clean == want then
						exact = d
						return
					end
					if not partial and clean:find(want, 1, true) then
						partial = d
					end
				end
			end
		end
	end)
	return exact or partial
end

local function findSellPanel()
	local g = pg()
	if not g then return nil end
	local sell = g:FindFirstChild("Sell")
	if not sell then return nil end
	local misc = sell:FindFirstChild("MiscSell")
	if not misc or not visibleChain(misc) then return nil end
	return misc
end

local function findSellButton(name)
	local misc = findSellPanel()
	if not misc then return nil end
	local btn = misc:FindFirstChild(name, true)
	if btn and visibleChain(btn) then return btn end
	return nil
end

-- ------------------------------------------------------------
-- Status
-- ------------------------------------------------------------
local status = { phase = "idle", step = 0 }
local TOTAL_STEPS = 5

local function pushStatus()
	local rows = {
		"Fase: " .. status.phase,
		string.format("Langkah: %d/%d", status.step, TOTAL_STEPS),
	}
	local _, dist, name = findSellPrompt()
	if name then
		rows[#rows + 1] = string.format("Prompt: %s (%.0f studs)", name, dist or 0)
	else
		rows[#rows + 1] = "Prompt: tidak ada dalam " .. cfg.nearRadius .. " studs"
	end
	rows[#rows + 1] = "Panel Sell: " .. (findSellPanel() and "terbuka" or "tertutup")
	pendingStatus = table.concat(rows, "\n")
end

local function setPhase(p, step)
	status.phase = p
	if step then status.step = step end
	pushStatus()
end

-- ------------------------------------------------------------
-- Tunggu kondisi
-- ------------------------------------------------------------
local function waitFor(fn, seconds)
	local t0 = os.clock()
	while os.clock() - t0 < seconds do
		local ok, v = pcall(fn)
		if ok and v then return true end
		task.wait(0.15)
	end
	return false
end

-- ------------------------------------------------------------
-- Alur jual
-- ------------------------------------------------------------
local run = { active = false, token = 0 }

local function stopRun()
	run.token = run.token + 1
	run.active = false
	pendingMain = false
end

local function sellAll()
	if run.active then
		stopRun()
		log("Dihentikan", "warn")
		setPhase("idle", 0)
		return
	end

	run.token = run.token + 1
	local my = run.token
	local function alive() return run.active and my == run.token and gui.Parent ~= nil end

	run.active = true
	pendingMain = true

	task.spawn(function()
		local okRun, err = pcall(function()
			-- 1. Picu prompt sell (setara tekan E).
			setPhase("pemicu", 1)
			local okP, howP = triggerSellPrompt()
			log("Picu prompt: " .. (okP and howP or ("GAGAL " .. tostring(howP))),
				okP and "ok" or "warn")
			if not okP then
				setPhase("prompt-gagal", 1)
				log("Kirim log ini: baris \"semua cara gagal\" berisi cara "
					.. "yang sudah dicoba.", "warn")
				return
			end

			-- 2. Dialog "Yes."
			setPhase("tunggu-yes", 2)
			if not waitFor(function() return findDialogueButton("Yes.") ~= nil end,
				cfg.afterPrompt) then
				log("Dialog Yes tidak muncul", "warn")
				setPhase("gagal-yes", 2)
				return
			end
			if not alive() then return end

			local yes = findDialogueButton("Yes.")
			local okY, howY = click(yes)
			log("Klik Yes: " .. (okY and howY or ("GAGAL " .. tostring(howY))),
				okY and "ok" or "warn")
			if not okY then setPhase("gagal-yes", 2) return end

			-- 3. Panel Sell terbuka.
			setPhase("tunggu-panel", 3)
			if not waitFor(function() return findSellPanel() ~= nil end, cfg.afterYes) then
				log("Panel Sell tidak terbuka", "warn")
				setPhase("gagal-panel", 3)
				return
			end
			if not alive() then return end

			-- 4. SelectAll.
			local selAll = findSellButton("SelectAll")
			if selAll then
				local okS, howS = click(selAll)
				log("Klik SelectAll: " .. (okS and howS or ("GAGAL " .. tostring(howS))),
					okS and "ok" or "warn")
			else
				log("SelectAll tidak ditemukan", "warn")
			end
			task.wait(cfg.gap)
			if not alive() then return end

			-- 5. Accept.
			setPhase("accept", 4)
			local accept = findSellButton("Accept")
			if not accept then
				log("Accept tidak ditemukan", "warn")
				setPhase("gagal-accept", 4)
				return
			end
			local okA, howA = click(accept)
			log("Klik Accept: " .. (okA and howA or ("GAGAL " .. tostring(howA))),
				okA and "ok" or "warn")
			if not okA then setPhase("gagal-accept", 4) return end

			-- 6. Dialog "Deal."
			setPhase("tunggu-deal", 5)
			if not waitFor(function() return findDialogueButton("Deal.") ~= nil end,
				cfg.afterAccept) then
				log("Dialog Deal tidak muncul", "warn")
				setPhase("gagal-deal", 5)
				return
			end
			if not alive() then return end

			local deal = findDialogueButton("Deal.")
			local okD, howD = click(deal)
			log("Klik Deal: " .. (okD and howD or ("GAGAL " .. tostring(howD))),
				okD and "ok" or "warn")
			if not okD then setPhase("gagal-deal", 5) return end

			log("SELESAI: semua langkah dijalankan")
			setPhase("selesai", 5)
		end)

		run.active = false
		pendingMain = false
		pushStatus()
		if not okRun then
			log("ERROR: " .. tostring(err), "warn")
			setPhase("error", status.step)
		end
	end)
end

-- ------------------------------------------------------------
-- Tombol panel
-- ------------------------------------------------------------
local function button(text, x, y, w, h, color, fn)
	local b = mk("TextButton", {
		Parent = panel, Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = color, BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 10,
		TextColor3 = Color3.fromRGB(245, 247, 250), Text = text,
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 5)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(fn)
		if not ok then log("ERROR: " .. tostring(e), "warn") end
	end)
	return b
end

mainBtn = button("JUAL SEMUA", 12, 326, 176, 32, Color3.fromRGB(46, 92, 66),
	function() task.spawn(sellAll) end)

button("TEKAN E", 194, 326, 96, 32, Color3.fromRGB(60, 70, 100), function()
	local ok, how = triggerSellPrompt()
	log("Picu prompt: " .. (ok and how or ("GAGAL " .. tostring(how))),
		ok and "ok" or "warn")
	pushStatus()
end)

button("SALIN LOG", 296, 326, 124, 32, Color3.fromRGB(60, 84, 60), function()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then ok = pcall(setclipboard, text) end
	if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, text) end
	log(ok and ("Log disalin (" .. #lines .. " baris)") or "Clipboard tidak tersedia",
		ok and nil or "warn")
end)

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, 364), Size = UDim2.new(1, -24, 0, 28),
	Font = Enum.Font.Gotham, TextSize = 9, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(130, 138, 155),
	Text = "Memakai ProximityPrompt (setara tekan E) lalu klik dialog. "
		.. "Berdiri dekat NPC sell. RightShift menyembunyikan panel.",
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
genv.__AutoSellUnload = function()
	stopRun()
	if toggleConn then pcall(function() toggleConn:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	genv.__AutoSellUnload = nil
end

local p0, d0, n0 = findSellPrompt()
if p0 then
	log(string.format("Siap. Prompt sell: %s (%.0f studs)", tostring(n0), d0 or 0))
else
	log("Siap. Belum ada prompt sell dalam " .. cfg.nearRadius
		.. " studs; berdirilah dekat NPC sell.", "warn")
end
pushStatus()
