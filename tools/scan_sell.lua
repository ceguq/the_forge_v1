-- ============================================================
-- scan_sell.lua - DAFTAR REMOTE JUAL ITEM (tidak mengklik apa pun)
-- ------------------------------------------------------------
-- Alasan: klik UI menjual itu rapuh. `ProximityPrompts > Forge` adalah
-- BillboardGui (GUI 3D) sehingga AbsolutePosition-nya tidak bisa dipakai
-- untuk klik mouse -- di log pemain klik mendarat di (32,52), yaitu menu
-- Roblox. Sistem Knit jauh lebih andal, seperti yang sudah terbukti pada
-- raid (PartyService/Activate) dan arena.
--
-- Alat ini mencetak SEMUA remote di service yang mungkin menangani
-- penjualan, supaya kita tidak menebak.
--
-- CARA PAKAI: jalankan, klik SALIN, kirim hasilnya. Itu saja.
-- ============================================================

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

if getgenv and getgenv().__ScanSellUnload then pcall(getgenv().__ScanSellUnload) end
local genv = (getgenv and getgenv()) or _G

local lines = {}
local dirty = true

local function log(msg)
	lines[#lines + 1] = tostring(msg)
	dirty = true
	pcall(function() print("[SELLSCAN] " .. tostring(msg)) end)
end

-- ------------------------------------------------------------
-- Panel
-- ------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "ScanSell"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.Parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")

local function mk(cls, props)
	local o = Instance.new(cls)
	for k, v in pairs(props or {}) do o[k] = v end
	return o
end

local panel = mk("Frame", {
	Parent = gui, Position = UDim2.fromOffset(20, 20),
	Size = UDim2.fromOffset(500, 400),
	BackgroundColor3 = Color3.fromRGB(22, 24, 30), BorderSizePixel = 0,
})
mk("UICorner", {Parent = panel, CornerRadius = UDim.new(0, 8)})

mk("TextLabel", {
	Parent = panel, BackgroundTransparency = 1,
	Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 20),
	Font = Enum.Font.GothamBold, TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(235, 238, 245),
	Text = "DAFTAR REMOTE PENJUALAN - klik SALIN lalu kirim",
})

local view = mk("TextLabel", {
	Parent = panel, Position = UDim2.fromOffset(10, 30),
	Size = UDim2.new(1, -20, 0, 318),
	BackgroundColor3 = Color3.fromRGB(12, 14, 18), BorderSizePixel = 0,
	TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.Code, TextSize = 9,
	TextColor3 = Color3.fromRGB(190, 220, 190), Text = "",
})
mk("UICorner", {Parent = view, CornerRadius = UDim.new(0, 6)})
mk("UIPadding", {
	Parent = view, PaddingLeft = UDim.new(0, 6), PaddingTop = UDim.new(0, 4),
	PaddingRight = UDim.new(0, 6),
})

local function flush()
	if not dirty then return end
	dirty = false
	local shown = {}
	for i = math.max(1, #lines - 24), #lines do shown[#shown + 1] = lines[i] end
	pcall(function()
		if view.Parent then view.Text = table.concat(shown, "\n") end
	end)
end

pcall(function()
	game:GetService("RunService").Heartbeat:Connect(flush)
end)

local function button(text, x, w, color, fn)
	local b = mk("TextButton", {
		Parent = panel, Position = UDim2.fromOffset(x, 356),
		Size = UDim2.fromOffset(w, 26),
		BackgroundColor3 = color, BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 10,
		TextColor3 = Color3.fromRGB(245, 247, 250), Text = text,
	})
	mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 4)})
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(fn)
		if not ok then log("ERROR: " .. tostring(e)) end
	end)
end

button("SALIN", 10, 100, Color3.fromRGB(60, 84, 60), function()
	local text = table.concat(lines, "\n")
	local ok = false
	if type(setclipboard) == "function" then ok = pcall(setclipboard, text) end
	if not ok and type(toclipboard) == "function" then ok = pcall(toclipboard, text) end
	log(ok and ("Disalin " .. #lines .. " baris") or "Clipboard tidak tersedia")
	flush()
end)

button("SCAN LAGI", 120, 110, Color3.fromRGB(60, 70, 100), function()
	genv.__ScanSell()
end)

button("TUTUP", 240, 100, Color3.fromRGB(96, 44, 44), function()
	genv.__ScanSellUnload()
end)

-- ------------------------------------------------------------
-- Pencarian
-- ------------------------------------------------------------
local function findServices()
	local shared = RS:FindFirstChild("Shared")
	local packages = shared and shared:FindFirstChild("Packages")
	local knit = packages and packages:FindFirstChild("Knit")
	local services = knit and knit:FindFirstChild("Services")
	if services then return services end

	local ok, found = pcall(function()
		for _, d in ipairs(RS:GetDescendants()) do
			if d.Name == "Services" and d:FindFirstChild("ForgeService") then
				return d
			end
		end
		return nil
	end)
	if ok then return found end
	return nil
end

local function describeService(svc)
	log("")
	log("=== " .. svc.Name .. " ===")

	local rf = svc:FindFirstChild("RF")
	local re = svc:FindFirstChild("RE")

	if rf then
		local names = {}
		for _, c in ipairs(rf:GetChildren()) do
			names[#names + 1] = c.Name
		end
		log("  RF: " .. (#names > 0 and table.concat(names, ", ") or "(kosong)"))
	end
	if re then
		local names = {}
		for _, c in ipairs(re:GetChildren()) do
			names[#names + 1] = c.Name
		end
		log("  RE: " .. (#names > 0 and table.concat(names, ", ") or "(kosong)"))
	end
	if not rf and not re then
		local kids = {}
		for _, c in ipairs(svc:GetChildren()) do kids[#kids + 1] = c.Name end
		log("  anak: " .. table.concat(kids, ", "))
	end
end

genv.__ScanSell = function()
	lines = {}
	log("=== SCAN REMOTE PENJUALAN === " .. os.date("%H:%M:%S"))

	local services = findServices()
	if not services then
		log("Knit Services TIDAK ditemukan", "warn")
		flush()
		return
	end

	-- Service yang paling mungkin menangani jual item.
	local targets = {
		"ForgeService",
		"InventoryService",
		"LootService",
		"OreCraftService",
		"MerchantShopService",
		"RaidShopService",
		"AbyssShopService",
		"ProximityService",
		"DataService",
		"ItemService",
		"ShopService",
		"TradeService",
	}

	local found = 0
	for _, name in ipairs(targets) do
		local svc = services:FindFirstChild(name)
		if svc then
			found = found + 1
			describeService(svc)
		end
	end

	if found == 0 then
		log("Tidak ada service target yang cocok.", "warn")
	end

	-- Semua service yang namanya mengandung kata kunci jual/forge.
	log("")
	log("--- service lain yang mungkin relevan ---")
	for _, svc in ipairs(services:GetChildren()) do
		local n = svc.Name:lower()
		if n:find("sell") or n:find("forge") or n:find("shop")
			or n:find("invent") or n:find("loot") or n:find("craft") then
			describeService(svc)
		end
	end

	-- Daftar semua service untuk jaga-jaga.
	log("")
	log("--- semua service ---")
	local all = {}
	for _, svc in ipairs(services:GetChildren()) do all[#all + 1] = svc.Name end
	log(table.concat(all, ", "))

	log("")
	log("Selesai. Klik SALIN dan kirim hasilnya.")
	flush()
end

function genv.__ScanSellUnload()
	pcall(function() gui:Destroy() end)
	genv.__ScanSellUnload = nil
end

genv.__ScanSell()
