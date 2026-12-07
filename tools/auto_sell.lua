-- ============================================================
-- auto_sell.lua - JUAL SEMUA via Knit (tanpa klik UI)
-- ------------------------------------------------------------
-- Remote nyata (hasil scan_sell):
--   InventoryService.RF: SellAllStash, SellMisc, SellAnywhere,
--                        Sell, RecycleBasket, FavoriteItem,
--                        RemoveItemByGUID
--   ForgeService.RF    : ChangeSequence, StartForge, EndForge
--   ProximityService.RF: Purchase, Functionals, Dialogue,
--                        ForceDialogue, Forge
--
-- Jadi tidak perlu membuka UI Forge, tidak perlu berdiri di depan tungku,
-- dan tidak ada klik koordinat sama sekali (itu penyebab menu Roblox
-- terbuka).
--
-- Urutan:
--   1. InventoryService.RF.SellAllStash  <- jalur utama
--   2. Bila ditolak: InventoryService.RF.SellMisc
--   3. Bila ditolak: InventoryService.RF.SellAnywhere
--
-- Setiap panggilan mencatat NILAI BALIK, jadi kita tahu mana yang
-- diterima server. Tidak ada tebakan.
-- ============================================================

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local genv = (getgenv and getgenv()) or _G
if genv.__AutoSellUnload then pcall(genv.__AutoSellUnload) end

-- ------------------------------------------------------------
-- Konfigurasi
-- ------------------------------------------------------------
local cfg = {
	-- Remote dicoba berurutan sampai ada yang mengembalikan true.
	order = { "SellAllStash", "SellMisc", "SellAnywhere" },

	-- Jeda antar percobaan (detik).
	gap = 1.2,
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

local W, H = 440, 380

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
	Text = "JUAL SEMUA (Knit)",
})

local statusBox = mk("Frame", {
	Parent = panel, Position = UDim2.fromOffset(12, 32),
	Size = UDim2.new(1, -24, 0, 92),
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
	Parent = panel, Position = UDim2.fromOffset(12, 132),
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

-- Ubah nilai balik remote jadi teks ringkas.
local function describe(v, depth)
	depth = depth or 0
	if depth > 2 then return "..." end
	local t = type(v)
	if t == "string" then
		if #v > 40 then return string.format("%q..", v:sub(1, 40)) end
		return string.format("%q", v)
	elseif t == "number" or t == "boolean" or t == "nil" then
		return tostring(v)
	elseif t == "table" then
		local parts, n = {}, 0
		for k, val in pairs(v) do
			n = n + 1
			if n > 6 then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = tostring(k) .. "=" .. describe(val, depth + 1)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return "<" .. t .. ">"
end

-- ------------------------------------------------------------
-- Services (Knit)
-- ------------------------------------------------------------
local function findServices()
	local shared = RS:FindFirstChild("Shared")
	local packages = shared and shared:FindFirstChild("Packages")
	local knit = packages and packages:FindFirstChild("Knit")
	local services = knit and knit:FindFirstChild("Services")
	if services then return services end

	local ok, found = pcall(function()
		for _, d in ipairs(RS:GetDescendants()) do
			if d.Name == "Services" and d:FindFirstChild("InventoryService") then
				return d
			end
		end
		return nil
	end)
	if ok then return found end
	return nil
end

local rem = {}

local function loadRemotes()
	local services = findServices()
	if not services then
		return false, "Knit Services tidak ditemukan"
	end

	local inv = services:FindFirstChild("InventoryService")
	if not inv then
		return false, "InventoryService tidak ditemukan"
	end

	local rf = inv:FindFirstChild("RF")
	if not rf then
		return false, "InventoryService.RF tidak ditemukan"
	end

	rem.rf = rf
	rem.sellAll = rf:FindFirstChild("SellAllStash")
	rem.sellMisc = rf:FindFirstChild("SellMisc")
	rem.sellAnywhere = rf:FindFirstChild("SellAnywhere")
	rem.sell = rf:FindFirstChild("Sell")

	if not (rem.sellAll or rem.sellMisc or rem.sellAnywhere) then
		return false, "tidak ada remote jual di InventoryService.RF"
	end
	return true
end

-- ------------------------------------------------------------
-- Panggil remote
-- ------------------------------------------------------------
local function callSell(remote, name)
	if not remote then
		return false, "remote tidak ada", nil
	end
	if not isA(remote, "RemoteFunction") then
		return false, "bukan RemoteFunction", nil
	end

	log("Panggil " .. name .. "()")
	local ok, ret = pcall(function()
		return remote:InvokeServer()
	end)

	if not ok then
		return false, "ERROR: " .. tostring(ret), nil
	end

	log("  -> " .. describe(ret))
	return ret == true, nil, ret
end

-- ------------------------------------------------------------
-- Status
-- ------------------------------------------------------------
local status = {
	phase = "idle",
	lastOk = nil,
	lastName = nil,
	lastRet = nil,
}

local function pushStatus()
	local rows = { "Fase: " .. status.phase }
	if status.lastName then
		rows[#rows + 1] = string.format("Terakhir: %s -> %s",
			status.lastName, describe(status.lastRet))
	end

	-- Sebut remote mana saja yang tersedia.
	local parts = {}
	if rem.sellAll then parts[#parts + 1] = "SellAllStash" end
	if rem.sellMisc then parts[#parts + 1] = "SellMisc" end
	if rem.sellAnywhere then parts[#parts + 1] = "SellAnywhere" end
	if rem.sell then parts[#parts + 1] = "Sell" end
	rows[#rows + 1] = "Remote: " .. (#parts > 0 and table.concat(parts, ", ")
		or "belum dimuat")

	pendingStatus = table.concat(rows, "\n")
end

local function setPhase(p)
	status.phase = p
	pushStatus()
end

-- ------------------------------------------------------------
-- Alur jual
-- ------------------------------------------------------------
local function sellNow()
	local ok, why = loadRemotes()
	if not ok then
		log("Gagal: " .. tostring(why), "warn")
		setPhase("gagal")
		return
	end
	pushStatus()

	local byName = {
		SellAllStash = rem.sellAll,
		SellMisc = rem.sellMisc,
		SellAnywhere = rem.sellAnywhere,
		Sell = rem.sell,
	}

	local tried = {}
	for _, name in ipairs(cfg.order) do
		local remote = byName[name]
		if remote then
			setPhase("panggil " .. name)
			local accepted, err, ret = callSell(remote, name)

			status.lastName = name
			status.lastRet = ret

			if accepted then
				status.lastOk = name
				log("BERHASIL: " .. name .. " diterima server")
				setPhase("selesai")
				pushStatus()
				return true
			end

			tried[#tried + 1] = name .. "=" .. describe(ret)
			if err then
				log("  " .. name .. ": " .. tostring(err), "warn")
			else
				log("  " .. name .. " ditolak (balasan " .. describe(ret) .. ")",
					"warn")
			end
			pushStatus()
			task.wait(cfg.gap)
		else
			tried[#tried + 1] = name .. "=tidak ada"
		end
	end

	log("Semua percobaan ditolak: " .. table.concat(tried, ", "), "warn")
	log("Kirim log ini; balasan server menunjukkan penyebabnya.", "warn")
	setPhase("gagal")
	pushStatus()
	return false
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

mainBtn = button("JUAL SEMUA", 12, 318, 180, 32, Color3.fromRGB(46, 92, 66),
	function()
		task.spawn(function()
			pendingMain = true
			local okRun, err = pcall(sellNow)
			pendingMain = false
			if not okRun then log("ERROR: " .. tostring(err), "warn") end
		end)
	end)

button("CEK REMOTE", 198, 318, 108, 32, Color3.fromRGB(52, 60, 80), function()
	local ok, why = loadRemotes()
	log(ok and "Remote dimuat" or ("Gagal: " .. tostring(why)),
		ok and "ok" or "warn")
	pushStatus()
end)

button("SALIN LOG", 312, 318, 108, 32, Color3.fromRGB(60, 84, 60), function()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then ok = pcall(setclipboard, text) end
	if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, text) end
	log(ok and ("Log disalin (" .. #lines .. " baris)") or "Clipboard tidak tersedia",
		ok and nil or "warn")
end)

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, 354), Size = UDim2.new(1, -24, 0, 26),
	Font = Enum.Font.Gotham, TextSize = 9, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(130, 138, 155),
	Text = "Memakai InventoryService.RF.SellAllStash. Tanpa klik UI, "
		.. "tanpa mendekati Forge. RightShift menyembunyikan panel.",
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
	if toggleConn then pcall(function() toggleConn:Disconnect() end) end
	pcall(function() gui:Destroy() end)
	genv.__AutoSellUnload = nil
end

local ok0, why0 = loadRemotes()
if ok0 then
	log("Siap. Remote dimuat: SellAllStash/SellMisc/SellAnywhere.")
else
	log("PERINGATAN: " .. tostring(why0), "warn")
end
pushStatus()
