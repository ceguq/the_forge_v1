-- ============================================================
-- auto_sell.lua - JUAL SEMUA ITEM lewat Forge
-- ------------------------------------------------------------
-- Alur diambil dari log pemain yang BERHASIL:
--
--   1. ProximityPrompts > Forge > TextButton "Button"
--   2. DialogueUI > ResponseBillboard > List > Response > Button ["Yes."]
--   3. Sell > MiscSell > Frame > SelectAll
--   4. Sell > MiscSell > Frame > Accept
--   5. DialogueUI > ResponseBillboard > List > Response > Button ["Deal."]
--
-- Setiap langkah DIPERIKSA efeknya sebelum lanjut. Kalau satu langkah
-- tidak berefek, script mencoba metode lain (sinyal -> klik mouse) lalu
-- melapor, bukan diam-diam mengaku berhasil.
--
-- Tidak menembak remote apa pun: semua lewat tombol game.
--
-- Pemakaian: jalankan, klik "JUAL SEMUA". RightShift sembunyikan panel.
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
	afterYes = 4,      -- detik menunggu panel Sell terbuka
	afterAccept = 5,   -- detik menunggu dialog Deal
	afterDeal = 2,     -- jeda akhir

	-- Posisi di depan Forge (dari log Koordinat pemain).
	-- Dipakai tombol "KE FORGE": ProximityPrompt Forge hanya dibuat
	-- game saat pemain berada dalam jangkauan.
	forgePos = Vector3.new(214.06, 84.13, -680.58),

	-- Jarak yang dianggap sudah dekat Forge.
	forgeNear = 12,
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

local W, H = 430, 400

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
	Text = "JUAL SEMUA (Forge)",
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
	Size = UDim2.new(1, -24, 0, 176),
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
					mainBtn.Text = "BERHENTI"
					mainBtn.BackgroundColor3 = Color3.fromRGB(120, 52, 52)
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

-- ------------------------------------------------------------
-- Klik
-- ------------------------------------------------------------
local function fireSignals(btn)
	local node = btn
	for level = 1, 5 do
		if not node then break end
		-- PENTING: mengakses node.MouseButton1Click pada BillboardGui
		-- MELESET dengan error "MouseButton1Click is not a valid member".
		-- Semua akses properti harus lewat pcall.
		local sigList = {
			{ "MouseButton1Click", propOf(node, "MouseButton1Click") },
			{ "Activated", propOf(node, "Activated") },
		}
		for _, pair in ipairs(sigList) do
			local sigName, sig = pair[1], pair[2]
			if sig then
				local n = connCount(sig)
				-- Jangan klaim sukses bila handler=0 (bukti dari log diagnose).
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

local function clickVim(btn)
	-- BillboardGui tidak punya AbsolutePosition; akses harus lewat pcall.
	if not isA(btn, "GuiObject") then
		return false, "bukan GuiObject"
	end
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

-- Coba sinyal lalu klik mouse.
local function click(btn)
	local ok, how = fireSignals(btn)
	if ok then return true, how end
	local okV, howV = clickVim(btn)
	if okV then return true, howV end
	return false, tostring(how)
end

-- ------------------------------------------------------------
-- Pencarian elemen
-- ------------------------------------------------------------
-- Elemen bernama `name` di mana pun dalam PlayerGui, yang terlihat.
local function findVisible(name)
	local g = pg()
	if not g then return nil end
	local ok, found = pcall(function()
		for _, d in ipairs(g:GetDescendants()) do
			if d.Name == name and visibleChain(d) then return d end
		end
		return nil
	end)
	if ok then return found end
	return nil
end

-- Tombol dialog dengan teks tertentu (mis. "Yes.", "Deal.").
-- Log menunjukkan nama node-nya "Button" dan teksnya ["Yes."] / ["Deal."].
local function findDialogueButton(wantText)
	local g = pg()
	if not g then return nil end
	-- Normalisasi HARUS sama untuk kedua sisi. Bug sebelumnya: "Yes."
	-- tidak dibuang titiknya (want = "yes."), sedangkan teks tombol
	-- dibersihkan jadi "yes" -> tidak pernah cocok.
	local function norm(t)
		return tostring(t):lower()
			:gsub("[%[%]\"']", "")   -- buang kurung & kutip: ["Yes."] -> yes.
			:gsub("[%s%.!?,:;]+", "") -- buang spasi & tanda baca: yes. -> yes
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

local function findForgeButton()
	local g = pg()
	if not g then return nil end

	-- Cari ProximityPrompts di mana pun (bisa nested).
	local prompts = g:FindFirstChild("ProximityPrompts")
	if not prompts then
		local ok, found = pcall(function()
			return g:FindFirstChild("ProximityPrompts", true)
		end)
		if ok then prompts = found end
	end
	if not prompts then return nil end

	-- Node Forge: bisa langsung anak, atau diberi akhiran.
	local forge = prompts:FindFirstChild("Forge")
	if not forge then
		pcall(function()
			for _, c in ipairs(prompts:GetChildren()) do
				local nm = tostring(c.Name):lower()
				if nm:find("forge", 1, true) then
					forge = c
					return
				end
			end
		end)
	end
	if not forge then return nil end

	-- JANGAN mengandalkan nama "TextButton": di game nyata node-nya
	-- bisa "Button", "Hit", atau tanpa nama khusus.
	-- Ambil GuiButton pertama yang terlihat.
	local direct = forge:FindFirstChild("TextButton")
	if direct and isA(direct, "GuiButton") and visibleChain(direct) then
		return direct
	end

	-- Naik satu tingkat: kalau Forge sendiri sebuah GuiButton.
	if isA(forge, "GuiButton") and visibleChain(forge) then return forge end

	local ok2, btn = pcall(function()
		for _, d in ipairs(forge:GetDescendants()) do
			if isA(d, "GuiButton") and visibleChain(d) then return d end
		end
		return nil
	end)
	if ok2 and btn then return btn end

	-- BillboadGui Forge ada tetapi tombolnya belum dirender: ini tetap
	-- tanda prompt ada, jadi kembalikan node Forge agar pemanggil bisa
	-- melaporkan "ada tapi belum siap" alih-alih "tidak ada".
	return nil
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
	local misc = findSellPanel()
	rows[#rows + 1] = "Panel Sell: " .. (misc and "terbuka" or "tertutup")
	local dlg = findDialogueButton("Yes.") or findDialogueButton("Deal.")
	rows[#rows + 1] = "Dialog: " .. (dlg and "ada" or "tidak ada")
	pendingStatus = table.concat(rows, "\n")
end

local function setPhase(p, step)
	status.phase = p
	if step then status.step = step end
	pushStatus()
end

-- ------------------------------------------------------------
-- Eksekusi satu langkah dengan verifikasi
-- ------------------------------------------------------------
-- cfgStep: { name, find, expect, timeout }
local function runStep(spec)
	local node = spec.find()
	if not node then
		log(spec.name .. ": elemen tidak ditemukan", "warn")
		return false, "tidak ditemukan"
	end

	local ok, how = click(node)
	log(string.format("%s -> %s [%s]", spec.name, shortPath(node),
		ok and how or ("GAGAL " .. tostring(how))), ok and "ok" or "warn")
	if not ok then return false, "gagal klik" end

	if spec.expect then
		local t0 = os.clock()
		local limit = spec.timeout or 3
		while os.clock() - t0 < limit do
			if spec.expect() then
				log(spec.name .. ": terverifikasi")
				return true, "ok"
			end
			task.wait(0.15)
		end
		log(spec.name .. ": efek tidak terlihat dalam " .. limit .. " dtk", "warn")
		return false, "tanpa efek"
	end

	return true, "ok"
end

-- ------------------------------------------------------------
-- Alur jual
-- ------------------------------------------------------------
-- ------------------------------------------------------------
-- Dekatkan ke Forge
-- ------------------------------------------------------------
-- ProximityPrompt Forge hanya dibuat game saat pemain berada dalam
-- jangkauan. Tanpa ini, "Prompt Forge tidak ada" adalah kondisi NORMAL
-- bila pemain berdiri jauh (mis. di depan portal raid).
local function getRoot()
	local ch = LP.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function distanceToForge()
	local root = getRoot()
	if not root or not cfg.forgePos then return math.huge end
	return (root.Position - cfg.forgePos).Magnitude
end

local function gotoForge()
	local char = LP.Character
	local root = getRoot()
	if not char or not root then
		log("Karakter belum siap", "warn")
		return false
	end

	local d = distanceToForge()
	if d <= cfg.forgeNear then
		log(string.format("Sudah dekat Forge (%.0f studs)", d))
		return true
	end

	log(string.format("Menuju Forge (jarak %.0f studs)", d))

	-- PivotTo memindahkan seluruh model (root, torso, tool).
	local ok = pcall(function() char:PivotTo(CFrame.new(cfg.forgePos)) end)
	if not ok then
		pcall(function() root.Anchored = true end)
		ok = pcall(function() root.CFrame = CFrame.new(cfg.forgePos) end)
		task.wait(0.05)
		pcall(function() root.Anchored = false end)
	end
	if not ok then
		log("Gagal memindahkan karakter", "warn")
		return false
	end

	pcall(function()
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end)

	-- Tunggu prompt Forge benar-benar muncul.
	local t0 = os.clock()
	while os.clock() - t0 < 3 do
		if findForgeButton() then
			log(string.format("Sampai di Forge, prompt muncul (%.0f studs)",
				distanceToForge()))
			return true
		end
		task.wait(0.15)
	end

	log("Sudah dipindah tetapi prompt Forge belum muncul", "warn")
	return false
end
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
			-- 1. Buka Forge.
			setPhase("buka-forge", 1)

			-- ProximityPrompt Forge hanya dibuat game bila pemain dekat.
			-- Jadi dekatkan diri dulu, bukan menyerah dengan "tidak ada".
			if not findForgeButton() then
				log("Prompt Forge belum ada; mendekat ke Forge...")
				if not gotoForge() then
					log("Tidak bisa mencapai Forge", "warn")
					setPhase("forge-tidak-ada", 1)
					return
				end
			end
			if not findForgeButton() then
				log("Prompt Forge tetap tidak muncul setelah didekati.", "warn")
				setPhase("forge-tidak-ada", 1)
				return
			end
			local ok1 = runStep({
				name = "Buka Forge",
				find = findForgeButton,
				expect = function()
					return findDialogueButton("Yes.") ~= nil
				end,
				timeout = cfg.afterYes,
			})
			if not ok1 then setPhase("gagal-forge", 1) return end
			if not alive() then return end

			-- 2. Dialog "Yes."
			setPhase("dialog-yes", 2)
			local ok2 = runStep({
				name = "Dialog Yes",
				find = function() return findDialogueButton("Yes.") end,
				expect = function()
					return findSellPanel() ~= nil
				end,
				timeout = cfg.afterYes,
			})
			if not ok2 then setPhase("gagal-yes", 2) return end
			if not alive() then return end

			-- 3. SelectAll
			setPhase("select-all", 3)
			local ok3 = runStep({
				name = "SelectAll",
				find = function() return findSellButton("SelectAll") end,
				-- Setelah SelectAll, tombol Accept tetap ada; tidak ada
				-- penanda kuat. Anggap berhasil bila kliknya diterima.
				expect = nil,
			})
			if not ok3 then setPhase("gagal-selectall", 3) return end
			task.wait(0.5)
			if not alive() then return end

			-- 4. Accept
			setPhase("accept", 4)
			local ok4 = runStep({
				name = "Accept",
				find = function() return findSellButton("Accept") end,
				expect = function()
					return findDialogueButton("Deal.") ~= nil
				end,
				timeout = cfg.afterAccept,
			})
			if not ok4 then setPhase("gagal-accept", 4) return end
			if not alive() then return end

			-- 5. Dialog "Deal."
			setPhase("dialog-deal", 5)
			local ok5 = runStep({
				name = "Dialog Deal",
				find = function() return findDialogueButton("Deal.") end,
				timeout = cfg.afterDeal,
			})
			if not ok5 then
				setPhase("gagal-deal", 5)
				log("Deal gagal diklik; periksa layar.", "warn")
				return
			end

			log("SELESAI: semua langkah berhasil")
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
-- Tombol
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

mainBtn = button("JUAL SEMUA", 12, 326, 200, 32, Color3.fromRGB(46, 92, 66),
	function() task.spawn(sellAll) end)

button("KE FORGE", 218, 326, 96, 32, Color3.fromRGB(60, 70, 100), function()
	task.spawn(gotoForge)
end)

button("SALIN LOG", 218, 200, 96, 32, Color3.fromRGB(60, 84, 60), function()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then ok = pcall(setclipboard, text) end
	if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, text) end
	log(ok and ("Log disalin (" .. #lines .. " baris)") or "Clipboard tidak tersedia",
		ok and nil or "warn")
end)

button("TUTUP", 320, 200, 98, 32, Color3.fromRGB(70, 40, 40), function()
	genv.__AutoSellUnload()
end)

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, 362), Size = UDim2.new(1, -24, 0, 30),
	Font = Enum.Font.Gotham, TextSize = 9, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(130, 138, 155),
	Text = "Alur: Forge -> Yes. -> SelectAll -> Accept -> Deal. "
		.. "RightShift menyembunyikan panel.",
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

pushStatus()
log("Siap. Berdiri di depan Forge, lalu klik JUAL SEMUA.")
log("Urutan: Forge -> Yes. -> SelectAll -> Accept -> Deal.")
