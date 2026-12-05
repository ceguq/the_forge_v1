-- OrvixLogUI (LocalScript)
-- Taruh di StarterGui sebagai LocalScript.
-- UI saja. Sambungkan logika game kamu lewat tabel Callbacks.
-- Tema sama dengan OrvixUI v6: dasar gelap, garis tembaga, teks tulang.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- ============================================================
-- Config
-- ============================================================
-- Log tidak dibatasi jumlah baris. Semua entri disimpan di `entries`,
-- sehingga Copy/Save selalu lengkap. Untuk menjaga performa saat sesi
-- sangat panjang, instance TextLabel lama di atas ROW_SOFT_CAP dilepas
-- dari UI; teksnya tetap ada di `entries`.
local ROW_SOFT_CAP = 3000

local Callbacks = {
	onStart = function() end,
	onPause = function() end,
	onResume = function() end,
	onStop = function() end,
}

-- ============================================================
-- Theme
-- ============================================================
local C = {
	ink = Color3.fromRGB(13, 23, 20),
	bg = Color3.fromRGB(19, 33, 29),
	raised = Color3.fromRGB(27, 48, 41),
	line = Color3.fromRGB(47, 74, 65),
	text = Color3.fromRGB(237, 230, 211),
	muted = Color3.fromRGB(138, 154, 143),
	copper = Color3.fromRGB(217, 130, 43),
	brick = Color3.fromRGB(208, 88, 63),
	warn = Color3.fromRGB(242, 206, 122),
}
local TITLE = Enum.Font.Oswald
local BODY = Enum.Font.Ubuntu
local MONO = Enum.Font.Code

-- ============================================================
-- Helper
-- ============================================================
local function new(class, props, children)
	local inst = Instance.new(class)
	for k, v in pairs(props) do
		if k ~= "Parent" then inst[k] = v end
	end
	for _, c in ipairs(children or {}) do c.Parent = inst end
	if props.Parent then inst.Parent = props.Parent end
	return inst
end

local function corner(r) return new("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function stroke(color, t)
	return new("UIStroke", { Color = color, Thickness = t or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
local function pad(t, r, b, l)
	return new("UIPadding", {
		PaddingTop = UDim.new(0, t), PaddingRight = UDim.new(0, r),
		PaddingBottom = UDim.new(0, b), PaddingLeft = UDim.new(0, l),
	})
end

local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch
end

local function makeDraggable(handle, target, onClick)
	local dragging, moved, startPoint, startPos = false, false, nil, nil
	handle.InputBegan:Connect(function(input)
		if isPointer(input) then
			dragging, moved = true, false
			startPoint, startPos = input.Position, target.Position
		end
	end)
	UIS.InputChanged:Connect(function(input)
		if dragging and isMove(input) then
			local d = input.Position - startPoint
			if d.Magnitude > 6 then moved = true end
			if moved then
				target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end)
	UIS.InputEnded:Connect(function(input)
		if dragging and isPointer(input) then
			dragging = false
			if not moved and onClick then onClick() end
		end
	end)
end

local function escape(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function safe(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then warn("[OrvixLogUI] callback error: " .. tostring(err)) end
end

-- Logo Orvix: cincin tembaga dengan "V" yang menembus dasarnya.
local function makeLogo(parent, px)
	local k = px / 44
	new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(22 * k, 20 * k),
		Size = UDim2.fromOffset(26 * k, 26 * k),
		BackgroundTransparency = 1,
		Parent = parent,
	}, { corner(math.ceil(13 * k)), stroke(C.copper, math.max(1.5, 3 * k)) })
	local function arm(dx, rot)
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset((22 + dx) * k, 27 * k),
			Size = UDim2.fromOffset(math.max(2, 3 * k), 20 * k),
			Rotation = rot,
			BackgroundColor3 = C.text,
			BorderSizePixel = 0,
			Parent = parent,
		})
	end
	arm(-5.5, -30)
	arm(5.5, 30)
end

-- ============================================================
-- ScreenGui
-- ============================================================
-- Hentikan instance lama bila script dieksekusi ulang, supaya tidak ada
-- dua loop scan / dua remote hook yang berjalan bersamaan.
if type(_G.__OrvixScanLogStop) == "function" then
	pcall(_G.__OrvixScanLogStop)
end
_G.__OrvixScanLogStop = nil

local old = playerGui:FindFirstChild("OrvixLogUI")
if old then old:Destroy() end

local gui = new("ScreenGui", {
	Name = "OrvixLogUI",
	ResetOnSpawn = false,
	-- Panel harus tetap di atas UI game. Tanpa DisplayOrder tinggi, menu
	-- game (EventPageV2, inventory, dll) menutupi panel sehingga terlihat
	-- "hilang" saat modul Klik dijalankan dan sebuah window terbuka.
	DisplayOrder = 1000,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = playerGui,
})

-- ============================================================
-- Panel
-- ============================================================
local panel = new("Frame", {
	Name = "LogPanel",
	Size = UDim2.fromOffset(380, 478),
	Position = UDim2.new(0.5, -190, 0.5, -239),
	BackgroundColor3 = C.ink,
	Active = true,
	Parent = gui,
}, {
	corner(10),
	stroke(C.copper, 2),
	pad(14, 14, 14, 14),
})

local scale = new("UIScale", { Parent = panel })
local function fit()
	local cam = workspace.CurrentCamera
	if cam then scale.Scale = math.clamp(cam.ViewportSize.Y / 560, 0.55, 1) end
end
fit()
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
end

-- ---------- Header
local header = new("Frame", {
	Size = UDim2.new(1, 0, 0, 30),
	BackgroundTransparency = 1,
	Active = true,
	Parent = panel,
})

local left = new("Frame", {
	Size = UDim2.new(1, -40, 1, 0),
	BackgroundTransparency = 1,
	Parent = header,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 10),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})

local mini = new("Frame", {
	LayoutOrder = 0,
	Size = UDim2.fromOffset(28, 28),
	BackgroundTransparency = 1,
	Parent = left,
})
makeLogo(mini, 28)

new("TextLabel", {
	LayoutOrder = 1,
	AutomaticSize = Enum.AutomaticSize.X,
	Size = UDim2.new(0, 0, 1, 0),
	BackgroundTransparency = 1,
	Text = "Process Log: The Forge",
	Font = TITLE,
	TextSize = 22,
	TextColor3 = C.text,
	Parent = left,
})

local chip = new("TextLabel", {
	LayoutOrder = 2,
	AutomaticSize = Enum.AutomaticSize.X,
	Size = UDim2.new(0, 0, 0, 20),
	BackgroundColor3 = C.raised,
	Text = "Stopped",
	Font = BODY,
	TextSize = 13,
	TextColor3 = C.muted,
	Parent = left,
}, { corner(3), pad(0, 8, 0, 8) })

local closeBtn = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, 0, 0.5, 0),
	Size = UDim2.fromOffset(30, 30),
	BackgroundColor3 = C.raised,
	AutoButtonColor = false,
	Text = "×",
	Font = TITLE,
	TextSize = 24,
	TextColor3 = C.text,
	Parent = header,
}, { corner(4) })
closeBtn.MouseEnter:Connect(function() closeBtn.BackgroundColor3 = C.brick end)
closeBtn.MouseLeave:Connect(function() closeBtn.BackgroundColor3 = C.raised end)

makeDraggable(header, panel)

-- ---------- Baris tombol 1: Start / Pause / Resume / Stop
local controlRow = new("Frame", {
	Position = UDim2.fromOffset(0, 40),
	Size = UDim2.new(1, 0, 0, 38),
	BackgroundTransparency = 1,
	Parent = panel,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})

local function makeButton(parent, text, order, widthOffset, fraction)
	return new("TextButton", {
		LayoutOrder = order,
		Size = UDim2.new(fraction, widthOffset, 1, 0),
		BackgroundColor3 = C.raised,
		AutoButtonColor = false,
		Text = text,
		Font = TITLE,
		TextSize = 16,
		TextColor3 = C.muted,
		Parent = parent,
	}, { corner(5) })
end

-- 4 tombol, 3 celah x 6px = 18px -> tiap tombol 0.25 - 4.5
local startBtn = makeButton(controlRow, "Start", 1, -4.5, 0.25)
local pauseBtn = makeButton(controlRow, "Pause", 2, -4.5, 0.25)
local resumeBtn = makeButton(controlRow, "Resume", 3, -4.5, 0.25)
local stopBtn = makeButton(controlRow, "Stop", 4, -4.5, 0.25)

-- ---------- Baris tombol 3: pilih modul test (dropdown)
--
-- PENTING: dropdown TIDAK boleh berada di dalam moduleRow yang tingginya
-- hanya 30px, karena akan terpotong oleh batas parent. Karena itu dropList
-- dipasang langsung ke panel, bukan ke moduleRow.
local moduleRow = new("Frame", {
	Position = UDim2.fromOffset(0, 84),
	Size = UDim2.new(1, 0, 0, 30),
	BackgroundTransparency = 1,
	Parent = panel,
})

local moduleBtn = new("TextButton", {
	Size = UDim2.new(1, 0, 1, 0),
	BackgroundColor3 = C.raised,
	AutoButtonColor = false,
	Text = "",
	Font = BODY,
	TextSize = 15,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 2,
	Parent = moduleRow,
}, { corner(5), pad(0, 10, 0, 10) })

new("TextLabel", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -10, 0.5, 0),
	Size = UDim2.fromOffset(16, 16),
	BackgroundTransparency = 1,
	Text = "v",
	Font = BODY,
	TextSize = 14,
	TextColor3 = C.muted,
	ZIndex = 2,
	Parent = moduleBtn,
})

moduleBtn.MouseEnter:Connect(function() moduleBtn.BackgroundColor3 = C.line end)
moduleBtn.MouseLeave:Connect(function() moduleBtn.BackgroundColor3 = C.raised end)

-- Daftar pilihan: dipasang ke PANEL, di bawah moduleRow.
local dropList = new("Frame", {
	Position = UDim2.fromOffset(0, 116),
	Size = UDim2.new(1, 0, 0, 0),
	BackgroundColor3 = C.ink,
	ClipsDescendants = false,
	Visible = false,
	ZIndex = 20,
	Parent = panel,
}, { corner(5), stroke(C.copper, 1) })

local dropLayout = new("UIListLayout", {
	Padding = UDim.new(0, 2),
	SortOrder = Enum.SortOrder.LayoutOrder,
	Parent = dropList,
})

new("UIPadding", {
	PaddingTop = UDim.new(0, 4),
	PaddingBottom = UDim.new(0, 4),
	PaddingLeft = UDim.new(0, 4),
	PaddingRight = UDim.new(0, 4),
	Parent = dropList,
})

-- Penutup transparan: klik di luar dropdown menutup daftar. Tanpa ini,
-- dropdown yang menutupi baris Copy/Clear hanya bisa ditutup lewat tombol
-- modul, sehingga tombol di bawahnya terasa "mati".
-- ZIndex 19 = di atas isi panel, di bawah dropList (20) dan barisnya (21).
local dropBlocker = new("TextButton", {
	Position = UDim2.fromOffset(0, 114),
	Size = UDim2.new(1, 0, 1, -114),
	BackgroundTransparency = 1,
	AutoButtonColor = false,
	Text = "",
	Visible = false,
	ZIndex = 19,
	Parent = panel,
})

local dropOpen = false

local function closeDrop()
	dropOpen = false
	dropList.Visible = false
	dropList.Size = UDim2.new(1, 0, 0, 0)
	dropBlocker.Visible = false
end

dropBlocker.Activated:Connect(closeDrop)

-- ---------- Baris tombol 2: Copy / Clear
local utilRow = new("Frame", {
	Position = UDim2.fromOffset(0, 120),
	Size = UDim2.new(1, 0, 0, 30),
	BackgroundTransparency = 1,
	Parent = panel,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})

local copyBtn = makeButton(utilRow, "Copy", 1, -6, 1 / 3)
local saveBtn = makeButton(utilRow, "Save", 2, -6, 1 / 3)
local clearBtn = makeButton(utilRow, "Clear", 3, -6, 1 / 3)
copyBtn.TextSize = 15
saveBtn.TextSize = 15
clearBtn.TextSize = 15
copyBtn.TextColor3 = C.text
saveBtn.TextColor3 = C.text
clearBtn.TextColor3 = C.text
copyBtn.MouseEnter:Connect(function() copyBtn.BackgroundColor3 = C.line end)
copyBtn.MouseLeave:Connect(function() copyBtn.BackgroundColor3 = C.raised end)
saveBtn.MouseEnter:Connect(function() saveBtn.BackgroundColor3 = C.line end)
saveBtn.MouseLeave:Connect(function() saveBtn.BackgroundColor3 = C.raised end)
clearBtn.MouseEnter:Connect(function() clearBtn.BackgroundColor3 = C.line end)
clearBtn.MouseLeave:Connect(function() clearBtn.BackgroundColor3 = C.raised end)

-- Deklarasi maju: chip interval Forge butuh `forge` dan `addLog`,
-- yang didefinisikan jauh di bawah. Tanpa ini keduanya menunjuk ke global
-- nil, sehingga klik chip gagal dan interval tidak pernah berubah.
local forge
local addLog

-- ---------- Baris kontrol Hover & Forge ----------
-- Dua baris TERPISAH. Dulu keduanya dijejalkan dalam satu baris 352 px
-- sehingga chip meluber keluar panel dan menimpa label "Log".
-- Deklarasi maju: modul hover didefinisikan di bawah, tetapi tombol di
-- sini butuh fungsi-fungsi tersebut. Tanpa ini, closure akan mencari
-- nama global (nil) saat diklik.
local setHoverMethod, setHoverPitch, setHoverHeight

local hoverBar = new("Frame", {
	Position = UDim2.fromOffset(0, 154),
	Size = UDim2.new(1, 0, 0, 28),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = panel,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 5),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}),
})

-- Baris kedua khusus Forge: 50/100/200 ms. Muat dengan lega di 352 px.
local forgeBar = new("Frame", {
	-- Posisi diatur applyHoverLayout; nilai awal hanya placeholder.
	Position = UDim2.fromOffset(0, 154),
	Size = UDim2.new(1, 0, 0, 28),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = panel,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}),
})

-- parentBar opsional; default baris hover.
local function hoverChip(text, order, width, onClick, parentBar)
	local bar = parentBar or hoverBar
	local b = new("TextButton", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(width, 28),
		BackgroundColor3 = C.raised,
		AutoButtonColor = false,
		Text = text,
		Font = BODY,
		TextSize = 14,
		TextColor3 = C.text,
		Parent = bar,
	}, { corner(4) })
	b.MouseEnter:Connect(function() b.BackgroundColor3 = C.line end)
	b.MouseLeave:Connect(function() b.BackgroundColor3 = C.raised end)
	b.Activated:Connect(onClick)
	return b
end

local hoverChipBar = hoverBar
hoverChip("A", 1, 40, function() setHoverMethod("A") end)
hoverChip("B", 2, 40, function() setHoverMethod("B") end)
hoverChip("C", 3, 40, function() setHoverMethod("C") end)
hoverChip("P-", 4, 40, function() setHoverPitch(-10) end)
hoverChip("P+", 5, 40, function() setHoverPitch(10) end)
hoverChip("H-", 6, 40, function() setHoverHeight(-3) end)
hoverChip("H+", 7, 40, function() setHoverHeight(3) end)

-- Tombol interval Forge (hanya berguna saat modul Forge aktif).
-- 50 ms = presisi, 100 ms = seimbang, 200 ms = hemat/anti-lag.
local forgeChips = {}
local function markForgeChip(active)
	for _, b in ipairs(forgeChips) do
		b.BackgroundColor3 = (b.Text == active) and C.copper or C.raised
	end
end
local function setForgeInterval(sec, label)
	forge.interval = sec
	forge.worldCache = nil
	markForgeChip(label)
	addLog(string.format(
		"Forge interval: %d ms (%s)", math.floor(sec * 1000),
		sec <= 0.05 and "presisi, lebih berat" or
		(sec >= 0.2 and "hemat, lebih ringan" or "seimbang")
	), "info")
end
forgeChips[1] = hoverChip("50ms", 1, 96, function() setForgeInterval(0.05, "50ms") end, forgeBar)
forgeChips[2] = hoverChip("100ms", 2, 96, function() setForgeInterval(0.10, "100ms") end, forgeBar)
forgeChips[3] = hoverChip("200ms", 3, 96, function() setForgeInterval(0.20, "200ms") end, forgeBar)
markForgeChip("100ms")

-- ---------- Label + area log
local logLabel = new("TextLabel", {
	Position = UDim2.fromOffset(0, 158),
	Size = UDim2.new(1, 0, 0, 16),
	BackgroundTransparency = 1,
	Text = "Log",
	Font = BODY,
	TextSize = 13,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = panel,
})

local logBlock = new("Frame", {
	Position = UDim2.fromOffset(0, 178),
	Size = UDim2.new(1, 0, 1, -178),
	BackgroundColor3 = C.bg,
	ClipsDescendants = true,
	Parent = panel,
}, { corner(6) })

-- Saat modul Hover aktif, sisipkan baris kontrol dan geser log ke bawah.
-- activeHover / activeForge dipisah karena tiap modul punya barisnya
-- sendiri. Menampilkan dua baris tanpa menggeser log membuat label "Log"
-- dan baris pertama tertimpa (bug yang terlihat di screenshot).
-- Satu tabel untuk konstanta tata letak (menjaga batas 200 local Lua).
local LAYOUT = {
	BAR_Y = 154,        -- posisi baris kontrol pertama
	BAR_H = 28,         -- tinggi satu baris
	BAR_GAP = 4,        -- jarak antar baris
	LOG_LABEL_H = 16,   -- tinggi label "Log"
	LOG_GAP = 6,        -- jarak label ke blok log
}

local function applyHoverLayout(activeHover, activeForge)
	hoverBar.Visible = activeHover
	forgeBar.Visible = activeForge

	-- Susun baris yang tampil secara berurutan. Baris yang tidak tampil
	-- tetap punya posisi valid agar tidak menimpa apa pun bila diaktifkan.
	local y = LAYOUT.BAR_Y
	if activeHover then
		hoverBar.Position = UDim2.fromOffset(0, y)
		y = y + LAYOUT.BAR_H + LAYOUT.BAR_GAP
	end
	if activeForge then
		forgeBar.Position = UDim2.fromOffset(0, y)
		y = y + LAYOUT.BAR_H + LAYOUT.BAR_GAP
	end

	-- Label log selalu DI BAWAH baris terakhir, dengan jarak aman.
	local logY = y + 2
	logLabel.Position = UDim2.fromOffset(0, logY)
	logBlock.Position = UDim2.fromOffset(0, logY + LAYOUT.LOG_LABEL_H + LAYOUT.LOG_GAP)
	logBlock.Size = UDim2.new(1, 0, 1, -(logY + LAYOUT.LOG_LABEL_H + LAYOUT.LOG_GAP))
end

local logList = new("ScrollingFrame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 4,
	ScrollBarImageColor3 = C.copper,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	Parent = logBlock,
}, {
	pad(8, 10, 8, 10),
	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }),
})

-- tempel otomatis ke bawah, kecuali pengguna sedang scroll ke atas
local stickToBottom = true
logList:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
	local maxY = logList.AbsoluteCanvasSize.Y - logList.AbsoluteWindowSize.Y
	stickToBottom = logList.CanvasPosition.Y >= maxY - 8
end)
logList:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(function()
	if stickToBottom then
		local maxY = math.max(0, logList.AbsoluteCanvasSize.Y - logList.AbsoluteWindowSize.Y)
		logList.CanvasPosition = Vector2.new(0, maxY)
	end
end)

local emptyLabel = new("TextLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(1, -20, 0, 20),
	BackgroundTransparency = 1,
	Text = "Belum ada log",
	Font = BODY,
	TextSize = 14,
	TextColor3 = C.muted,
	Parent = logBlock,
})

-- ---------- Overlay copy (cadangan kalau clipboard tidak tersedia)
local copyOverlay = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.bg,
	Visible = false,
	ZIndex = 5,
	Parent = logBlock,
}, { pad(8, 8, 8, 8) })

new("TextLabel", {
	Size = UDim2.new(1, -70, 0, 18),
	BackgroundTransparency = 1,
	Text = "Pilih teks, lalu Ctrl+A dan Ctrl+C",
	Font = BODY,
	TextSize = 13,
	TextColor3 = C.warn,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 6,
	Parent = copyOverlay,
})

local overlayClose = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 0),
	Size = UDim2.fromOffset(60, 20),
	BackgroundColor3 = C.raised,
	AutoButtonColor = false,
	Text = "Tutup",
	Font = BODY,
	TextSize = 13,
	TextColor3 = C.text,
	ZIndex = 6,
	Parent = copyOverlay,
}, { corner(4) })

local copyBox = new("TextBox", {
	Position = UDim2.fromOffset(0, 26),
	Size = UDim2.new(1, 0, 1, -26),
	BackgroundColor3 = C.ink,
	ClearTextOnFocus = false,
	TextEditable = false,
	MultiLine = true,
	TextWrapped = true,
	Text = "",
	Font = MONO,
	TextSize = 13,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	ZIndex = 6,
	Parent = copyOverlay,
}, { corner(4), pad(6, 6, 6, 6) })

overlayClose.Activated:Connect(function() copyOverlay.Visible = false end)

-- ============================================================
-- Resize grip (sudut kanan-bawah panel)
-- ============================================================
-- Panel bisa dilebarkan/dikecilkan dengan menyeret sudut kanan-bawah.
-- Ukuran dibaca dari Offset (bukan AbsoluteSize) karena panel dibungkus
-- UIScale; memakai AbsoluteSize akan membuat ukuran "melompat" setiap
-- kali grip mulai diseret pada skala selain 1.
local RESIZE_MIN_W = 320
local RESIZE_MIN_H = 320
local RESIZE_MAX_W = 1400
local RESIZE_MAX_H = 1000

local resizeGrip = new("TextButton", {
	Name = "ResizeGrip",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, 0, 1, 0),
	Size = UDim2.fromOffset(16, 16),
	BackgroundTransparency = 1,
	AutoButtonColor = false,
	Text = "",
	ZIndex = 20,
	Parent = panel,
})

-- Tiga garis diagonal sebagai petunjuk visual bisa diseret.
for i = 1, 3 do
	new("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -2 - (i - 1) * 4, 1, -2),
		Size = UDim2.fromOffset(2 + (i - 1) * 4, 2),
		BackgroundColor3 = C.muted,
		BorderSizePixel = 0,
		ZIndex = 20,
		Parent = resizeGrip,
	})
end

local resizing = false
local resizeStart, resizeBase = nil, nil
-- addLog sudah dideklarasikan maju di bagian panel di atas.

resizeGrip.InputBegan:Connect(function(input)
	if isPointer(input) then
		resizing = true
		resizeStart = input.Position
		resizeBase = Vector2.new(panel.Size.X.Offset, panel.Size.Y.Offset)
	end
end)

UIS.InputChanged:Connect(function(input)
	if not resizing or not isMove(input) then return end
	local d = input.Position - resizeStart

	-- Seret ke kanan = lebih lebar; seret ke bawah = lebih tinggi.
	local w = math.clamp(resizeBase.X + d.X, RESIZE_MIN_W, RESIZE_MAX_W)
	local h = math.clamp(resizeBase.Y + d.Y, RESIZE_MIN_H, RESIZE_MAX_H)
	panel.Size = UDim2.fromOffset(w, h)
end)

UIS.InputEnded:Connect(function(input)
	if resizing and isPointer(input) then
		resizing = false
		addLog(string.format("Panel: %dx%d", panel.Size.X.Offset, panel.Size.Y.Offset), "info")
	end
end)

-- ============================================================
-- Log
-- ============================================================
local LEVEL_COLORS = { info = C.text, ok = C.copper, warn = C.warn, err = C.brick }
local entries = {} -- { time, level, message }
local lineCount = 0

local function refreshEmpty()
	emptyLabel.Visible = (#entries == 0)
end

-- ============================================================
-- Konfigurasi output log
-- ============================================================
-- Log ditulis ke TIGA tempat:
--   1. Panel UI       (selalu)
--   2. Console executor (print/warn)
--   3. Console F9 Roblox (otomatis ikut dari print/warn)
--
-- print() dan warn() di Roblox otomatis masuk ke console F9, jadi
-- tidak perlu API khusus. Yang membedakan hanya warn (kuning) untuk
-- level warn/err, print untuk sisanya.

local LOG_TO_CONSOLE = true
local LOG_TAG = "[SCANLOG]"

local function nowStamp()
	local ok, t = pcall(function() return os.date("%H:%M:%S") end)
	return ok and t or "--:--:--"
end

local function pushConsole(level, message)
	if not LOG_TO_CONSOLE then return end

	local line = string.format("%s %s [%s] %s",
		LOG_TAG, nowStamp(), string.upper(level), tostring(message))

	if level == "warn" or level == "err" then
		warn(line)
	else
		print(line)
	end
end

-- Jaga agar jumlah instance TextLabel tidak membuat game tersendat saat
-- log mencapai puluhan ribu baris. Yang dihapus HANYA instance UI lama;
-- teksnya tetap tersimpan penuh di `entries` sehingga Copy/Save utuh.
local function trimLogRows()
	local rows = {}
	for _, child in ipairs(logList:GetChildren()) do
		if child:IsA("TextLabel") then table.insert(rows, child) end
	end
	if #rows <= ROW_SOFT_CAP then return end

	table.sort(rows, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
	local excess = #rows - ROW_SOFT_CAP
	for i = 1, excess do
		rows[i]:Destroy()
	end
end
addLog = function(message, level)
	level = LEVEL_COLORS[level or "info"] and (level or "info") or "info"
	local stamp = nowStamp()
	table.insert(entries, { time = stamp, level = level, message = tostring(message) })

	-- Console executor + F9
	pushConsole(level, message)

	lineCount += 1
	local row = new("TextLabel", {
		LayoutOrder = lineCount,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		RichText = true,
		TextWrapped = true,
		Font = MONO,
		TextSize = 13,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = string.format(
			'<font color="#%s">%s</font>  <font color="#%s">%s</font>',
			C.muted:ToHex(), stamp, LEVEL_COLORS[level]:ToHex(), escape(message)
		),
		Parent = logList,
	})

	trimLogRows()
	refreshEmpty()
end

local function clearLog()
	for _, child in ipairs(logList:GetChildren()) do
		if child:IsA("TextLabel") then child:Destroy() end
	end
	table.clear(entries)
	lineCount = 0
	copyOverlay.Visible = false
	stickToBottom = true
	refreshEmpty()
end

local function logAsText()
	local lines = {}
	for _, e in ipairs(entries) do
		table.insert(lines, string.format("[%s] [%s] %s", e.time, string.upper(e.level), e.message))
	end
	return table.concat(lines, "\n")
end

-- ============================================================
-- State: stopped / running / paused
-- ============================================================
local state = "stopped"

-- Diisi nanti setelah modul remote didefinisikan. Dipanggil setiap state
-- berubah agar hook remote tahu kapan harus merekam.
local onStateChanged = function() end

local function styleButton(btn, enabled, bgOn, textOn)
	btn.Active = enabled
	btn.BackgroundColor3 = enabled and bgOn or C.raised
	btn.TextColor3 = enabled and textOn or C.line
	btn.TextTransparency = enabled and 0 or 0.35
end

local function refresh()
	local stopped, running, paused = state == "stopped", state == "running", state == "paused"
	styleButton(startBtn, stopped, C.copper, C.ink)
	styleButton(pauseBtn, running, C.warn, C.ink)
	styleButton(resumeBtn, paused, C.copper, C.ink)
	styleButton(stopBtn, running or paused, C.brick, C.text)

	if running then
		chip.Text, chip.TextColor3, chip.BackgroundColor3 = "Running", C.ink, C.copper
	elseif paused then
		chip.Text, chip.TextColor3, chip.BackgroundColor3 = "Paused", C.ink, C.warn
	else
		chip.Text, chip.TextColor3, chip.BackgroundColor3 = "Stopped", C.muted, C.raised
	end
end

local api = {}

-- Daftar modul untuk diagnosa/uji (mis. memastikan getInterval bekerja).
-- Dikembalikan sebagai referensi langsung; jangan diubah dari luar.
-- MODULES dideklarasikan maju di bawah agar closure ini menunjuk ke
-- variabel lokal yang sama, bukan global nil.
local MODULES

function api.listModules()
	return MODULES or {}
end

local function setState(newState)
	if state == newState then return end
	state = newState
	refresh()
	pcall(onStateChanged, newState)
end

startBtn.Activated:Connect(function()
	if state ~= "stopped" then return end
	setState("running")
	addLog("Started", "ok")
	safe(Callbacks.onStart)
end)

pauseBtn.Activated:Connect(function()
	if state ~= "running" then return end
	setState("paused")
	addLog("Paused", "warn")
	safe(Callbacks.onPause)
end)

resumeBtn.Activated:Connect(function()
	if state ~= "paused" then return end
	setState("running")
	addLog("Resumed", "ok")
	safe(Callbacks.onResume)
end)

stopBtn.Activated:Connect(function()
	if state == "stopped" then return end
	setState("stopped")
	addLog("Stopped", "warn")
	safe(Callbacks.onStop)
end)

copyBtn.Activated:Connect(function()
	if #entries == 0 then
		addLog("Tidak ada log untuk disalin", "warn")
		return
	end
	local text = logAsText()
	local copied = false
	if typeof(setclipboard) == "function" then
		copied = pcall(setclipboard, text)
	end
	if copied then
		addLog("Log disalin ke clipboard (" .. #entries .. " baris)", "ok")
	else
		-- Roblox biasa tidak punya akses clipboard: tampilkan teks agar bisa dipilih manual
		copyBox.Text = text
		copyOverlay.Visible = true
	end
end)

clearBtn.Activated:Connect(clearLog)

-- Save: tulis log lengkap ke file. Roblox tidak punya akses filesystem,
-- jadi bergantung pada `writefile` milik executor. Kalau tidak tersedia,
-- buka overlay teks sebagai cadangan agar isinya tetap bisa disimpan
-- manual (Ctrl+A -> Ctrl+C).
--
-- Lokasi file BERBEDA di tiap executor, jadi jangan menebak:
--   - `getworkspace()` / `getworkspacefolder()` (bila ada) memberi path
--     folder yang dipakai writefile relatif.
--   - Hasilnya dicatat ke log supaya kamu tahu persis di mana filenya.
local function executorWorkspace()
	-- Executor menaruh fungsi ini sebagai global. Cek langsung, jangan pakai
	-- getfenv (tidak selalu ada dan tidak perlu).
	for _, fnName in ipairs({ "getworkspace", "getworkspacefolder" }) do
		local fn = _G[fnName]
		if typeof(fn) == "function" then
			local ok, path = pcall(fn)
			if ok and type(path) == "string" and path ~= "" then
				return path
			end
		end
	end
	-- getcustomasset("x") mengembalikan URL file di workspace; potong nama file.
	local gca = _G.getcustomasset
	if typeof(gca) == "function" then
		local ok, url = pcall(gca, "__probe__")
		if ok and type(url) == "string" then
			local folder = url:match("^(.*)[/\\][^/\\]+$")
			if folder then return folder end
		end
	end
	return nil
end

saveBtn.Activated:Connect(function()
	if #entries == 0 then
		addLog("Tidak ada log untuk disimpan", "warn")
		return
	end

	local text = logAsText()
	-- Nama file: buang karakter yang tidak aman untuk filesystem, karena
	-- sebagian executor menolak nama berisi ':' atau '/'.
	local okStamp, stamp = pcall(function() return os.date("%Y%m%d_%H%M%S") end)
	if not okStamp or not stamp then stamp = "log" end
	stamp = tostring(stamp):gsub("[^%w_%-]", "-")
	local name = string.format("the_forge_log_%s.txt", stamp)

	local ok = false
	if typeof(writefile) == "function" then
		ok = pcall(writefile, name, text)
	end

	if ok then
		local folder = executorWorkspace()
		addLog(string.format(
			"Log disimpan: %s (%d baris, %d byte)", name, #entries, #text
		), "ok")
		if folder then
			addLog("Folder: " .. folder, "info")
		else
			addLog(
				"Folder: bawaan workspace executor (buka menu Workspace/Files di executor)",
				"info"
			)
		end
	else
		-- Fallback: tampilkan supaya bisa disalin manual.
		copyBox.Text = text
		copyOverlay.Visible = true
		addLog(string.format(
			"writefile tidak tersedia; log %d baris ditampilkan untuk disalin manual", #entries
		), "warn")
	end
end)

-- ============================================================
-- Icon (buka / tutup panel) + tombol close
-- ============================================================
local dock = new("Frame", {
	Name = "Dock",
	Size = UDim2.fromOffset(44, 44),
	Position = UDim2.new(0, 24, 0.5, -22),
	BackgroundTransparency = 1,
	Visible = false, -- muncul setelah panel di-close
	Parent = gui,
})

local icon = new("TextButton", {
	Name = "Icon",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.ink,
	AutoButtonColor = false,
	Text = "",
	Parent = dock,
}, { corner(10), stroke(C.copper, 2) })
makeLogo(icon, 44)

local function setPanelVisible(v)
	-- Tutup dropdown (dan blocker-nya) saat panel disembunyikan, supaya
	-- saat dibuka lagi tidak ada daftar menggantung + klik tersangkut.
	if not v then closeDrop() end
	panel.Visible = v
	dock.Visible = not v
end

closeBtn.Activated:Connect(function() setPanelVisible(false) end)
makeDraggable(icon, dock, function() setPanelVisible(true) end)

-- ============================================================
-- Selesai
-- ============================================================
refresh()
refreshEmpty()

api.log = addLog
api.clear = clearLog
api.getText = logAsText
api.getState = function() return state end
api.setVisible = setPanelVisible
api.callbacks = Callbacks

-- ============================================================
-- API untuk script lain di game kamu
-- ============================================================
-- local Orvix = require(...)  -- atau bagikan lewat _G / BindableEvent
-- Orvix.log("Mencari target...")        -> level default "info"
-- Orvix.log("Target ditemukan", "ok")   -> "info" | "ok" | "warn" | "err"
-- Orvix.clear()                         -> kosongkan log
-- Orvix.getState()                      -> "stopped" | "running" | "paused"
-- Orvix.setVisible(true/false)          -> tampil / sembunyikan panel
-- Orvix.callbacks.onStart = function() ... end   -- ganti isi callback

--[[
=====================================================================
 MODUL TEST (bisa dipilih lewat dropdown)
 -------------------------------------------------------------------
 Setiap modul berdiri sendiri. Hanya SATU yang aktif, sehingga log
 tidak tercampur antara koordinat, remote, dan tas.

 Tambah modul baru: cukup masukkan ke tabel MODULES dengan
   name, label, description, scan = function() end
=====================================================================
]]

-- ============================================================
-- Helper umum
-- ============================================================
local function sanitize(text)
	return tostring(text):gsub("[%c]", " "):sub(1, 400)
end

-- Nama item dibandingkan tanpa spasi/garis bawah, supaya "Raid Ticket"
-- dan "RaidTicket" sama-sama cocok.
local function nameKey(text)
	return (string.lower(tostring(text)):gsub("[%s_%-]", ""))
end

local function fmtNum(v)
	if v == math.huge then return "inf" end
	if v ~= v then return "nan" end
	if type(v) ~= "number" then return tostring(v) end
	return tostring(math.floor(v))
end

local function getChar()
	local char = player.Character
	if not char then return nil, nil end
	return char, char:FindFirstChild("HumanoidRootPart")
end

-- Parse angka dari teks label Quantity.
--
-- Menangani beberapa format yang umum:
--   "2"       -> 2
--   "2/7"     -> 2     (dimiliki/kapasitas, ambil yang dimiliki)
--   "x2"      -> 2
--   "1,234"   -> 1234  (pemisah ribuan)
--   "1.234"   -> 1234  (pemisah ribuan gaya lain)
--   "1.2K"    -> 1200  (sufiks K/M/B)
--   "1,2K"    -> 1200  (koma desimal + sufiks)
--
-- Pemisah ribuan dibuang HANYA bila polanya benar (kelompok 3 digit),
-- supaya "2.5" tidak berubah jadi "25".
local QTY_MULTIPLIER = { k = 1000, m = 1000000, b = 1000000000 }

local function parseQty(text)
	local s = tostring(text)

	-- Sufiks satuan di akhir, mis. "1.2K" atau "3 M".
	-- Dengan sufiks, titik/koma selalu dianggap desimal ("1.2K" = 1200),
	-- karena format ringkas Roblox memakai paling banyak dua desimal.
	local suffix = string.lower(s):match("([kmb])%s*$")
	if suffix then
		s = string.gsub(s, "[KkMmBb]%s*$", "")
		s = string.gsub(s, ",", ".")
		local num = string.match(s, "%d+%.?%d*")
		local n = num and tonumber(num)
		if not n then return nil end
		return math.floor(n * QTY_MULTIPLIER[suffix])
	end

	-- Ulangi sampai tidak ada perubahan, untuk angka seperti 12,345,678.
	-- gsub Lua mengganti SEMUA kemunculan, tetapi pola bertumpuk
	-- (12,345,678) butuh dua putaran: 12,345,678 -> 12345,678 -> 12345678.
	for _ = 1, 3 do
		local before = s
		s = string.gsub(s, "(%d),(%d%d%d)", "%1%2")
		if s == before then break end
	end

	-- Titik sebagai pemisah ribuan (1.234) — hanya bila polanya benar
	-- (kelompok 3 digit), supaya desimal seperti "2.5" tetap 2.5.
	s = string.gsub(s, "(%d)%.(%d%d%d)", "%1%2")

	-- Ambil angka pertama (termasuk desimal), abaikan sisa seperti "/7".
	local num = string.match(s, "%d+%.?%d*")
	local n = num and tonumber(num)
	if not n then return nil end

	return math.floor(n)
end

-- ============================================================
-- STASH (sumber data tas)
-- ============================================================
-- Path UI tas di-cache supaya pembacaan berikutnya tidak perlu pcall.
-- Yang dikembalikan adalah node "Stash" (bukan hanya Background), supaya
-- scan bisa menjangkau SEMUA tab/kategori, bukan satu panel yang aktif.
local stashCache = nil

local function findStash()
	if stashCache and stashCache.Parent then
		return stashCache
	end
	stashCache = nil

	local ok, node = pcall(function()
		return playerGui.Menu.Frame.Frame.Menus.Stash
	end)
	if not ok or not node then return nil end

	stashCache = node
	return node
end

-- ============================================================
-- KOORDINAT
-- ============================================================
local lastCoord = nil

local function scanCoords()
	local _, root = getChar()
	if not root then
		if lastCoord ~= "nochar" then
			lastCoord = "nochar"
			addLog("Karakter belum ada", "warn")
		end
		return
	end

	local p = root.Position
	local text = string.format("X %.1f | Y %.1f | Z %.1f", p.X, p.Y, p.Z)

	-- Log hanya bila bergerak > 5 studs dari posisi terakhir pada karakter
	-- yang sama. Perbandingan diikat ke root lama supaya pindah karakter
	-- (posisi jauh) tidak diam-diam dianggap "belum bergerak".
	if type(lastCoord) == "table" and lastCoord.root == root then
		if (p - lastCoord.pos).Magnitude < 5 then return end
	end

	lastCoord = { root = root, pos = p }
	addLog("Pos: " .. text, "info")
	addLog(string.format("CFrame.new(%.2f, %.2f, %.2f)", p.X, p.Y, p.Z), "ok")
end

-- ============================================================
-- MODUL 3 : REMOTE (link client-server)
-- ============================================================
local remoteHook = nil
-- Deklarasi maju: noteRemote (di atas) memanggil forgeNoteRemote yang baru
-- didefinisikan di modul Forge (bawah). Tanpa ini nilainya nil saat runtime.
local forgeNoteRemote = nil
local remoteOriginal = nil
-- Remote hanya dicatat saat panel benar-benar running. Hook tetap terpasang
-- selama modul remote dipilih, tetapi diam saat paused/stopped.
local remoteCapturing = false

local REMOTE_FILTER = { "boss", "asura", "raid", "party", "tier", "portal", "teleport", "arena", "ticket" }

-- Remote dicatat bila namanya cocok filter ATAU objeknya memang
-- RemoteEvent/RemoteFunction. Dengan begitu teleport dan aksi lain
-- tetap terlihat walau namanya tidak mengandung kata kunci.
local REMOTE_CLASSES = { RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true }

local function matchRemote(obj, name)
	if REMOTE_CLASSES[obj.ClassName] then return true end
	local lower = string.lower(name)
	for _, kw in ipairs(REMOTE_FILTER) do
		if string.find(lower, kw, 1, true) then return true end
	end
	return false
end

local function summarizeArgs(...)
	local n = select("#", ...)
	if n == 0 then return "(no args)" end
	local parts = {}
	for i = 1, math.min(n, 4) do
		local v = select(i, ...)
		local t = typeof(v)
		if t == "string" then
			table.insert(parts, string.format("%q", #v > 28 and (v:sub(1,28).."...") or v))
		elseif t == "number" or t == "boolean" then
			table.insert(parts, tostring(v))
		elseif t == "Instance" then
			table.insert(parts, v.Name)
		else
			table.insert(parts, "<" .. t .. ">")
		end
	end
	if n > 4 then table.insert(parts, "...") end
	return table.concat(parts, ", ")
end

-- ------------------------------------------------------------
-- Arah masuk: server -> client (OnClientEvent / OnClientInvoke)
-- ------------------------------------------------------------
-- Ini bagian "backend" yang paling sering tidak terlihat: apa yang
-- server kirim balik setelah kamu klik sesuatu. Read-only: hanya
-- menambah listener, fungsi asli tidak diubah.

-- Banyak game mengirim 10-50 RemoteEvent per detik (update musuh, timer,
-- posisi pemain). Mencatat semuanya mentah-mentah langsung membanjiri log.
-- Karena itu semua remote (OUT maupun IN) dikumpulkan dulu, lalu ditulis
-- sekali per interval dengan pola yang sama seperti modul Klik.
local REMOTE_FLUSH_EVERY = 1.0      -- detik
local REMOTE_MAX_LINES = 10         -- baris ringkasan per flush
local REMOTE_UNIQUE_ARGS = 2        -- contoh argumen yang disimpan per remote

-- Dikumpulkan dalam satu tabel agar tidak menambah variabel lokal
-- (script ini sudah dekat batas 200 local Lua).
local remoteBatch = {
	pending = {},
	order = {},
	inCount = 0,
	outCount = 0,
	task = nil,
}

-- Catat satu remote yang lewat. Menyimpan nama, kelas, LOKASI, dan
-- contoh argumen.

local function noteRemote(direction, remote, args)
	local name = sanitize(remote.Name)
	local key = direction .. "|" .. name

	-- Simpan lokasi (GetFullName). Tanpa ini kita hanya tahu namanya,
	-- bukan tempatnya, sehingga sulit memasang listener di script lain.
	local location = ""
	pcall(function()
		local okFN, full = pcall(function() return remote:GetFullName() end)
		if okFN and type(full) == "string" then location = full end
	end)

	local slot = remoteBatch.pending[key]
	if slot then
		slot.count = slot.count + 1
		if #slot.samples < REMOTE_UNIQUE_ARGS then
			local s = summarizeArgs(table.unpack(args, 1, args.n))
			local seen = false
			for _, existing in ipairs(slot.samples) do
				if existing == s then seen = true break end
			end
			if not seen then table.insert(slot.samples, s) end
		end
	else
		remoteBatch.pending[key] = {
			direction = direction,
			name = name,
			class = remote.ClassName,
			path = location,
			count = 1,
			samples = { summarizeArgs(table.unpack(args, 1, args.n)) },
		}
		table.insert(remoteBatch.order, key)
	end

	if direction == "IN" then
		remoteBatch.inCount = remoteBatch.inCount + 1
	else
		remoteBatch.outCount = remoteBatch.outCount + 1
	end

	-- Modul Forge butuh tahu remote apa yang dikirim tepat setelah klik.
	-- Dipanggil di sini supaya tidak perlu hook __namecall kedua.
	if forgeNoteRemote then
		pcall(forgeNoteRemote, name, args)
	end
end

local function flushRemotePending()
	if #remoteBatch.order == 0 then return end

	local lines = 0
	for _, key in ipairs(remoteBatch.order) do
		if lines >= REMOTE_MAX_LINES then break end
		local slot = remoteBatch.pending[key]
		if slot then
			local sample = slot.samples[1] or "(no args)"
			if #slot.samples > 1 then
				sample = sample .. " | " .. slot.samples[2]
			end
			-- Sertakan lokasi remote agar bisa dipakai untuk memasang
			-- listener di script lain.
			local where = slot.path
			if type(where) == "string" and #where > 0 then
				where = where:gsub("^ReplicatedStorage%.?", "RS.")
				where = where:gsub("^Workspace%.?", "WS.")
			else
				where = "?"
			end
			addLog(string.format(
				"%s %s [%s] x%d  %s  @ %s",
				slot.direction, slot.name, slot.class, slot.count, sample, where
			), slot.direction == "IN" and "warn" or "ok")
			lines = lines + 1
		end
	end

	local remaining = #remoteBatch.order - lines
	if remaining > 0 then
		addLog(string.format("... %d remote lain diringkas", remaining), "info")
	end

	remoteBatch.pending = {}
	remoteBatch.order = {}
end

-- Satu tabel untuk state spy remote masuk (hemat variabel lokal).
local incoming = {
	conns = {},
	addedConn = nil,
	handles = {},
}

local function startRemoteFlusher()
	if remoteBatch.task then return end
	-- Flusher: tulis ringkasan tiap 1 detik. Tanpa ini, batch terakhir
	-- tidak akan pernah keluar kalau tidak ada remote berikutnya.
	remoteBatch.task = task.spawn(function()
		while remoteHook do
			task.wait(REMOTE_FLUSH_EVERY)
			if remoteCapturing then
				flushRemotePending()
			else
				remoteBatch.pending = {}
				remoteBatch.order = {}
			end
		end
		remoteBatch.task = nil
	end)
end

local function hookIncoming(remote)
	if not remote:IsA("RemoteEvent") and not remote:IsA("RemoteFunction") then
		return
	end
	if incoming.conns[remote] then return end
	incoming.conns[remote] = true

	if remote:IsA("RemoteEvent") then
		local ok, conn = pcall(function()
			return remote.OnClientEvent:Connect(function(...)
				if not remoteCapturing then return end
				local args = table.pack(...)
				pcall(noteRemote, "IN", remote, args)
			end)
		end)
		if ok and conn then
			table.insert(incoming.handles, conn)
		else
			incoming.conns[remote] = nil
		end
	else
		-- RemoteFunction: OnClientInvoke adalah callback milik game, jadi
		-- tidak bisa di-Connect tanpa mengambil alih. Cukup dilewati.
		incoming.conns[remote] = nil
	end
end

local function startIncomingSpy()
	-- Pindai wadah yang lazim berisi remote, bukan seluruh DataModel
	-- (game:GetDescendants() terlalu berat di game besar).
	local containers = {}
	local function addContainer(name)
		local ok, svc = pcall(function() return game:GetService(name) end)
		if ok and svc then table.insert(containers, svc) end
	end
	addContainer("ReplicatedStorage")
	addContainer("ReplicatedFirst")
	addContainer("Workspace")
	addContainer("Players")
	table.insert(containers, playerGui)

	for _, root in ipairs(containers) do
		local ok, list = pcall(function() return root:GetDescendants() end)
		if ok and list then
			for _, obj in ipairs(list) do hookIncoming(obj) end
		end
	end

	-- Remote yang dibuat setelah Start (mis. dibuat per-request).
	if not incoming.addedConn then
		incoming.addedConn = game.DescendantAdded:Connect(function(obj)
			hookIncoming(obj)
		end)
	end
end

local function stopIncomingSpy()
	if incoming.addedConn then
		incoming.addedConn:Disconnect()
		incoming.addedConn = nil
	end
	for _, conn in ipairs(incoming.handles) do
		pcall(function() conn:Disconnect() end)
	end
	incoming.handles = {}
	incoming.conns = {}
end

local function startRemoteHook()
	if remoteHook then return end
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		addLog("hookmetamethod tidak tersedia", "err")
		return
	end

	local ok, err = pcall(function()
		remoteOriginal = hookmetamethod(game, "__namecall", function(self, ...)
			-- getnamecallmethod bisa melempar error di sebagian executor;
			-- jangan sampai hook merusak namecall milik game.
			local okM, m = pcall(getnamecallmethod)
			if not okM or type(m) ~= "string" then
				return remoteOriginal(self, ...)
			end

			if remoteCapturing and (m == "FireServer" or m == "InvokeServer") then
				local okName, name = pcall(function() return self.Name end)
				if okName and type(name) == "string" and matchRemote(self, name) then
					local args = table.pack(...)
					pcall(noteRemote, "OUT", self, args)
				end
			end
			return remoteOriginal(self, ...)
		end)
	end)

	if ok then
		remoteHook = true
		remoteCapturing = (state == "running")
		startIncomingSpy()
		startRemoteFlusher()
		addLog("Remote hook aktif (mode ringkas: ringkasan tiap 1 dtk)", "ok")
	else
		addLog("Remote hook gagal: " .. tostring(err), "err")
	end
end

local function stopRemoteHook()
	if not remoteHook then return end
	remoteCapturing = false
	flushRemotePending()
	stopIncomingSpy()
	pcall(function()
		hookmetamethod(game, "__namecall", remoteOriginal)
	end)
	remoteHook = false
	remoteOriginal = nil
	remoteBatch.pending = {}
	remoteBatch.order = {}
	remoteBatch.inCount = 0
	remoteBatch.outCount = 0
end

-- ============================================================
-- MODUL 4 : INFO PEMAIN
-- ============================================================
local lastInfo = nil

local function scanInfo()
	local char, root = getChar()
	if not char or not root then
		if lastInfo ~= "nochar" then
			lastInfo = "nochar"
			addLog("Karakter belum ada", "warn")
		end
		return
	end

	local hum = char:FindFirstChildOfClass("Humanoid")
	local tool = char:FindFirstChildOfClass("Tool")
	local plr = player

	local text = string.format(
		"%s | Level? | HP %s/%s | Tool %s",
		plr.Name,
		hum and fmtNum(hum.Health) or "-",
		hum and fmtNum(hum.MaxHealth) or "-",
		tool and tool.Name or "kosong"
	)

	if text ~= lastInfo then
		lastInfo = text
		addLog("Info: " .. text, "info")
	end
end

-- ============================================================
-- MODUL : DETEKSI MONSTER + HP
-- ============================================================
-- Memindai workspace untuk Model ber-Humanoid selain karakter sendiri,
-- lalu melaporkan nama, HP, jarak, dan apakah itu monster atau dummy.
-- Hanya membaca; tidak pernah menyentuh objek atau memanggil remote.
--
-- Pembeda monster vs dummy diambil dari pengalaman asura_v2:
--   - dummy  : MaxHealth == math.huge atau >= 1e9 (latihan, HP tak habis)
--   - NPC    : MaxHealth kecil (di bawah MONSTER_MIN_HP)
--   - monster: sisanya
-- Nama yang mengandung "dummy" juga dianggap dummy.

local MONSTER_MIN_HP = 5000      -- di bawah ini dianggap NPC
local MONSTER_DUMMY_HP = 1e9     -- di atas ini dianggap dummy
local MONSTER_RADIUS = 500       -- hanya dalam radius ini yang dilaporkan
local MONSTER_MAX_ROWS = 12      -- maksimum baris per perubahan

local monsterLastSummary = nil

local function classifyMonster(name, hum)
	local lower = string.lower(name)
	if string.find(lower, "dummy", 1, true) then
		return "dummy"
	end
	local maxHp = hum.MaxHealth
	if maxHp == math.huge or maxHp >= MONSTER_DUMMY_HP then
		return "dummy"
	end
	if maxHp < MONSTER_MIN_HP then
		return "npc"
	end
	return "monster"
end

local function monsterPosition(model)
	local part = model:FindFirstChild("HumanoidRootPart")
		or model:FindFirstChild("Head")
		or model:FindFirstChild("Torso")
		or model:FindFirstChild("UpperTorso")
	return part and part.Position or nil
end

-- Format HP supaya angka besar tetap terbaca: 1234567 -> 1.23M
local function fmtHp(v)
	if v == math.huge then return "inf" end
	if v ~= v then return "nan" end
	if v >= 1e9 then return string.format("%.2fB", v / 1e9) end
	if v >= 1e6 then return string.format("%.2fM", v / 1e6) end
	if v >= 1e3 then return string.format("%.1fK", v / 1e3) end
	return tostring(math.floor(v))
end

local function scanMonsters()
	local char, root = getChar()
	if not char or not root then
		if monsterLastSummary ~= "nochar" then
			monsterLastSummary = "nochar"
			addLog("Monster: karakter belum ada", "warn")
		end
		return
	end

	local origin = root.Position
	local found = {}

	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= char then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				local pos = monsterPosition(obj)
				if pos then
					local dist = (origin - pos).Magnitude
					if dist <= MONSTER_RADIUS then
						local kind = classifyMonster(obj.Name, hum)
						table.insert(found, {
							name = sanitize(obj.Name),
							hp = hum.Health,
							max = hum.MaxHealth,
							dist = dist,
							kind = kind,
						})
					end
				end
			end
		end
	end

	-- Terdekat dulu.
	table.sort(found, function(a, b) return a.dist < b.dist end)

	local parts = {}
	for _, m in ipairs(found) do
		table.insert(parts, string.format("%s:%s/%s@%d",
			m.kind, fmtHp(m.hp), fmtHp(m.max), math.floor(m.dist)))
	end

	local key = #found .. "|" .. table.concat(parts, ";")
	if key == monsterLastSummary then return end
	monsterLastSummary = key

	if #found == 0 then
		addLog(string.format("Monster: tidak ada dalam radius %d", MONSTER_RADIUS), "info")
		return
	end

	local counts = { monster = 0, dummy = 0, npc = 0 }
	for _, m in ipairs(found) do
		counts[m.kind] = counts[m.kind] + 1
	end

	addLog(string.format(
		"Monster: %d monster, %d dummy, %d npc dalam radius %d",
		counts.monster, counts.dummy, counts.npc, MONSTER_RADIUS
	), counts.monster > 0 and "ok" or "info")

	local limit = math.min(#found, MONSTER_MAX_ROWS)
	for i = 1, limit do
		local m = found[i]
		addLog(string.format(
			"%d. %s [%s] HP %s/%s (%d%%) @ %d studs",
			i, m.name, m.kind, fmtHp(m.hp), fmtHp(m.max),
			m.max > 0 and math.floor(m.hp / m.max * 100) or 0,
			math.floor(m.dist)
		), m.kind == "monster" and "ok" or "info")
	end

	if #found > limit then
		addLog(string.format("... dan %d monster lain", #found - limit), "warn")
	end
end

-- ============================================================
-- MODUL : ISI TAS (Stash)
-- ============================================================
-- Membaca SEMUA item di Stash, termasuk Raid Ticket. Dulu ada modul
-- "Test Tas" terpisah yang hanya subset dari ini, jadi keduanya digabung:
-- ringkasan Raid Ticket dicetak lebih dulu, lalu daftar lengkap item.

local fullInvSignature = nil

-- Nama node UI generik yang tidak berguna sebagai kategori.
local SKIP_CATEGORY = {
	Slot = true, Content = true, Items = true, List = true,
	Grid = true, Container = true, ScrollingFrame = true,
}

-- Kumpulkan semua item: { name, qty, category }
--
-- PENTING soal "tidak semua kelihatan": game hanya membuat slot untuk tab
-- yang sedang aktif. Tab lain isinya belum ada di PlayerGui sampai diklik,
-- jadi tidak ada cara membaca slot yang belum di-render — bukan bug script.
-- Yang bisa dilakukan:
--   1. Pindai SELURUH subtree Stash, bukan hanya Background.
--   2. Catat tab/kategori yang punya wadah kosong sebagai "belum dimuat",
--      supaya kamu tahu ada isi yang perlu diklik manual.
local TAB_CANDIDATES = { "Folder", "ScrollingFrame", "Frame" }

local function collectInventory()
	local stash = findStash()
	if not stash then
		return nil, "Stash belum dibuka"
	end

	local items = {}
	local seen = {}
	local emptyContainers = {}

	for _, obj in ipairs(stash:GetDescendants()) do
		if obj.Name == "ItemName" and obj:IsA("TextLabel") then
			local parent = obj.Parent
			if parent then
				local qty = parent:FindFirstChild("Quantity", true)
				if qty and qty:IsA("TextLabel") then
					local n = parseQty(qty.Text)
					local itemName = sanitize(obj.Text)

					if n and itemName and itemName ~= "" then
						-- Kunci unik per slot. Instance dipakai langsung sebagai
						-- kunci tabel: tostring(instance) hanya mengembalikan
						-- Name, sehingga slot bernama sama akan saling menimpa.
						if not seen[parent] then
							seen[parent] = true

							-- Kategori dari ancestor terdekat (nama tab/folder).
							-- Nama generik UI dilewati; pencarian berhenti di
							-- node Stash supaya tidak naik ke kerangka menu.
							local category = "lain"
							local node = parent.Parent
							local guard = 0
							while node and node ~= stash and guard < 8 do
								local nm = node.Name
								if nm == "Stash" or nm == "Background" then
									break
								end
								if (node:IsA("Folder") or node:IsA("Frame")
									or node:IsA("ScrollingFrame"))
									and not SKIP_CATEGORY[nm] then
									category = sanitize(nm)
									break
								end
								node = node.Parent
								guard = guard + 1
							end

							table.insert(items, {
								name = itemName,
								qty = n,
								category = category,
								slot = parent,
							})
						end
					end
				end
			end
		end
	end

	-- Cari wadah yang tampak seperti daftar item tetapi belum berisi slot.
	-- Ini indikator "isi belum dimuat", bukan item.
	--
	-- Agar tidak salah lapor (banyak Frame hiasan punya anak), hanya
	-- dianggap wadah daftar bila punya UIListLayout/UIGridLayout — bentuk
	-- khas grid item — atau namanya sama dengan sebuah kategori item.
	for _, obj in ipairs(stash:GetDescendants()) do
		if obj:IsA("ScrollingFrame") or obj:IsA("Frame") or obj:IsA("Folder") then
			local nm = obj.Name
			if not SKIP_CATEGORY[nm] and nm ~= "Stash" and nm ~= "Background" then
				local hasItem = false
				for _, child in ipairs(obj:GetChildren()) do
					if child.Name == "ItemName" or child.Name == "Slot" or child.Name == "Item" then
						hasItem = true
						break
					end
				end

				if not hasItem then
					local isList = obj:FindFirstChildOfClass("UIListLayout") ~= nil
						or obj:FindFirstChildOfClass("UIGridLayout") ~= nil
					local knownCategory = false
					for _, it in ipairs(items) do
						if it.category == nm then knownCategory = true break end
					end

					if isList or knownCategory then
						emptyContainers[nm] = (emptyContainers[nm] or 0) + 1
					end
				end
			end
		end
	end

	-- Urutkan: jumlah terbanyak dulu, lalu nama A-Z.
	table.sort(items, function(a, b)
		if a.qty ~= b.qty then return a.qty > b.qty end
		return a.name < b.name
	end)

	return items, nil, emptyContainers
end

local function scanFullInventory()
	local items, err, emptyContainers = collectInventory()

	if not items then
		if fullInvSignature ~= "closed" then
			fullInvSignature = "closed"
			addLog("Stash belum dibuka", "warn")
		end
		return
	end

	-- Signature untuk mendeteksi perubahan isi tas.
	-- Menyertakan nama item, bukan hanya jumlah jenis + total quantity,
	-- supaya tukar item (mis. Wood 10 -> Stone 10) tetap terdeteksi.
	local parts = {}
	local totalQty = 0
	local ticketTotal, ticketStacks = 0, 0
	local ticketRaw = {}
	for _, it in ipairs(items) do
		totalQty = totalQty + it.qty
		table.insert(parts, it.name .. "=" .. it.qty)

		if string.find(nameKey(it.name), "raidticket", 1, true) then
			ticketTotal = ticketTotal + it.qty
			ticketStacks = ticketStacks + 1
			if #ticketRaw < 4 then
				table.insert(ticketRaw, it.name .. " x" .. it.qty)
			end
		end
	end

	local signature = "#" .. #items .. "|q" .. totalQty .. "|t" .. ticketTotal .. "|"
		.. table.concat(parts, ";")
	if signature == fullInvSignature then return end
	fullInvSignature = signature

	-- Ringkasan tas
	addLog(string.format(
		"Isi tas: %d jenis item, %d total quantity",
		#items, totalQty
	), "ok")

	-- Ringkasan Raid Ticket (sebelumnya modul terpisah)
	addLog(string.format(
		"Raid Ticket: %d (%d stack)", ticketTotal, ticketStacks
	), ticketTotal > 0 and "ok" or "info")
	if #ticketRaw > 0 then
		addLog("Stack ticket: " .. table.concat(ticketRaw, ", "), "info")
	end

	-- Daftar lengkap, satu baris per item.
	-- Dibatasi 60 baris supaya panel tidak terlalu panjang.
	local limit = math.min(#items, 60)
	for i = 1, limit do
		local it = items[i]
		addLog(string.format(
			"%d. %s x%d  [%s]",
			i, it.name, it.qty, it.category
		), "info")
	end

	if #items > limit then
		addLog(string.format("... dan %d item lainnya", #items - limit), "warn")
	end

	-- Beri tahu tab yang wadahnya ada tapi belum berisi item. Ini yang
	-- membuat "tidak semua kelihatan": isinya baru dibuat game setelah
	-- tab itu diklik, jadi memang harus dibuka manual.
	local emptyNames = {}
	for nm, count in pairs(emptyContainers or {}) do
		table.insert(emptyNames, string.format("%s x%d", sanitize(nm), count))
	end
	if #emptyNames > 0 then
		table.sort(emptyNames)
		addLog(
			"Belum dimuat (klik tab-nya): " .. table.concat(emptyNames, ", "),
			"warn"
		)
	end
end

-- ============================================================
-- MODUL : AKTIVITAS KLIK
-- ============================================================
-- Mencatat apa yang kamu klik DI LAYAR dan apa yang muncul sebagai
-- reaksinya (popup/panel baru di PlayerGui). Semua hanya membaca;
-- tidak pernah mengubah input atau membatalkan klik.

local clickSpy = {
	click = nil,
	added = nil,
	removed = nil,
	hooked = {},
	conns = {},
	flushTask = nil,
}

-- UI BARU/HILANG bisa datang ratusan kali dalam satu aksi (game membangun
-- ulang seluruh daftar/panel). Semua dikumpulkan dulu, lalu diringkas
-- sekali per detik supaya log tidak habis untuk satu klik saja.
local GUI_MAX_GROUP = 4        -- kedalaman path untuk pengelompokan
local GUI_MAX_LINES = 8        -- maksimum baris ringkasan per detik
local MAX_GUI_EVENTS = 2000    -- batas total event per sesi modul
local guiPending = {}          -- key -> { kind, group, count, sample, class }
local guiPendingOrder = {}
local guiEventCount = 0

local function pathOf(obj, stopAt)
	local parts = {}
	local node = obj
	local guard = 0
	while node and node ~= stopAt and guard < 8 do
		local nm = node.Name
		if nm ~= "" then table.insert(parts, 1, nm) end
		node = node.Parent
		guard = guard + 1
	end
	return table.concat(parts, " > ")
end

-- Path pendek untuk pengelompokan: memakai PARENT, bukan nama objek itu
-- sendiri. Dengan begitu Item1..Item62 (saudara sekandung) jatuh ke satu
-- grup, bukan 62 grup terpisah.
--
-- Saat objek dihapus, Parent bisa saja sudah nil (tergantung timing
-- DescendantRemoving), jadi pakai nama objeknya sebagai fallback agar
-- baris "UI HILANG: ..." tetap informatif, bukan "(root)".
local function groupPath(obj)
	local parts = {}
	local node = obj.Parent
	local depth = 0
	while node and node ~= playerGui and depth < GUI_MAX_GROUP do
		if node.Name ~= "" then table.insert(parts, 1, node.Name) end
		node = node.Parent
		depth = depth + 1
	end
	local group = table.concat(parts, " > ")
	if group == "" then
		group = obj.Name ~= "" and obj.Name or obj.ClassName
	end
	return group
end

-- Cari objek GUI paling atas yang terlihat di posisi klik.
-- Mengembalikan teks deskripsi + objeknya (untuk menyaring panel kita sendiri).
local function describeAt(x, y)
	local ok, objs = pcall(function()
		return playerGui:GetGuiObjectsAtPosition(x, y)
	end)
	if not ok or not objs then return "(?)", nil end

	for _, obj in ipairs(objs) do
		if obj.Visible then
			local kind = obj.ClassName
			local label = ""
			if obj:IsA("TextButton") or obj:IsA("TextLabel") then
				label = sanitize(obj.Text)
			end
			if label ~= "" then
				return string.format("%s [%s] \"%s\"", pathOf(obj, nil), kind, label), obj
			end
			return string.format("%s [%s]", pathOf(obj, nil), kind), obj
		end
	end
	return "(kosong)", nil
end

local function logGuiEvent(kind, text, level)
	if state ~= "running" then return end
	-- Klik/TAP tidak dibatasi MAX_GUI_EVENTS: baris ini justru yang paling
	-- penting. Batas hanya berlaku untuk event UI massal di queueGuiEvent.
	addLog(kind .. ": " .. text, level or "info")
end

-- Simpan event UI ke antrean, bukan langsung ke log.
local function queueGuiEvent(kind, obj)
	if state ~= "running" then return end
	if guiEventCount >= MAX_GUI_EVENTS then return end
	guiEventCount = guiEventCount + 1

	-- Hitung path sekali saja; groupPath memanggil pathOf juga.
	local group = groupPath(obj)
	local key = kind .. "|" .. group
	local slot = guiPending[key]
	if slot then
		slot.count = slot.count + 1
	else
		guiPending[key] = {
			kind = kind,
			group = group,
			count = 1,
			-- Path lengkap contoh pertama; dipakai saat grup hanya 1.
			sample = pathOf(obj, playerGui),
			class = obj.ClassName,
		}
		table.insert(guiPendingOrder, key)
	end

	if guiEventCount == MAX_GUI_EVENTS then
		addLog("Batas log aktivitas tercapai; klik/objek berikutnya diabaikan.", "warn")
	end
end

-- Keluarkan antrean sebagai baris ringkas. Dipanggil tiap 1 detik dan
-- saat Stop, supaya satu aksi (yang bisa memicu 60+ objek) jadi 1-3 baris.
local function flushGuiPending()
	if #guiPendingOrder == 0 then return end

	local lines = 0
	for _, key in ipairs(guiPendingOrder) do
		if lines >= GUI_MAX_LINES then break end
		local slot = guiPending[key]
		if slot then
			local text
			if slot.count == 1 and slot.sample then
				text = string.format("%s: %s", slot.kind, slot.sample)
			elseif slot.count == 1 then
				text = string.format("%s: %s [%s]", slot.kind, slot.group, slot.class)
			else
				text = string.format("%s: %s x%d", slot.kind, slot.group, slot.count)
			end
			addLog(text, slot.kind == "UI HILANG" and "warn" or "info")
			lines = lines + 1
		end
	end

	local remaining = #guiPendingOrder - lines
	if remaining > 0 then
		addLog(string.format("... %d grup UI lain tidak ditampilkan", remaining), "info")
	end

	guiPending = {}
	guiPendingOrder = {}
end

local function logGuiEvent(kind, text, level)
	if state ~= "running" then return end
	-- Klik selalu dicatat langsung; hanya event UI massal yang diantrekan.
	addLog(kind .. ": " .. text, level or "info")
end

-- Jangan pernah mencatat panel log kita sendiri: klik tombolnya, atau
-- Frame/TextLabel yang dibuat untuk baris log, bukan aktivitas game.
local function isOurGui(obj)
	return obj == gui or obj:IsDescendantOf(gui)
end



-- Deklarasi maju: startClickSpy memanggil stopClickSpy untuk membersihkan
-- sisa listener, padahal stopClickSpy didefinisikan setelahnya. Tanpa ini,
-- panggilan itu mengenai global nil dan Start yang kedua gagal diam-diam.
local stopClickSpy

local function attachButtonLog(obj)
	if not (obj:IsA("TextButton") or obj:IsA("ImageButton")) then return end
	if isOurGui(obj) or clickSpy.hooked[obj] then return end
	clickSpy.hooked[obj] = true
	local conn = obj.Activated:Connect(function()
		if isOurGui(obj) then return end
		-- Klik memutus kelompok UI massal sebelumnya, supaya urutannya jelas.
		flushGuiPending()
		local label = obj:IsA("TextButton") and sanitize(obj.Text) or obj.Name
		logGuiEvent("KLIK", pathOf(obj, playerGui) .. " \"" .. label .. "\"", "ok")
	end)
	table.insert(clickSpy.conns, conn)
end

local function startClickSpy()
	-- Selalu bersihkan dulu. Kalau listener lama tertinggal (mis. Start
	-- ditekan dua kali setelah Stop yang gagal), tanpa ini setiap event
	-- akan tercatat dua kali dan batas log cepat habis.
	if clickSpy.click or clickSpy.added or clickSpy.removed or #clickSpy.conns > 0 then
		stopClickSpy()
	end

	for _, obj in ipairs(playerGui:GetDescendants()) do
		attachButtonLog(obj)
	end

	clickSpy.added = playerGui.DescendantAdded:Connect(function(obj)
		if isOurGui(obj) then return end
		attachButtonLog(obj)
		-- Hanya elemen struktural; Tint/Shade/Edge/Notification/Bar
		-- adalah hiasan yang muncul puluhan kali per panel.
		if obj:IsA("ScreenGui") or obj:IsA("Frame") or obj:IsA("BillboardGui") then
			queueGuiEvent("UI BARU", obj)
		end
	end)

	-- Saat objek hilang, Parent sering sudah nil sehingga path hilang.
	-- groupPath sudah fallback ke nama objek itu sendiri.
	clickSpy.removed = playerGui.DescendantRemoving:Connect(function(obj)
		if isOurGui(obj) then return end
		if obj:IsA("ScreenGui") or obj:IsA("Frame") or obj:IsA("ScrollingFrame") then
			queueGuiEvent("UI HILANG", obj)
		end
	end)

	clickSpy.click = UIS.InputBegan:Connect(function(input, processed)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local pos = input.Position
		local desc, obj = describeAt(pos.X, pos.Y)
		if obj and isOurGui(obj) then return end

		-- processed=true berarti klik sudah ditangkap GUI game. Kalau yang
		-- kena adalah tombol, KLIK akan mencatatnya; jangan dobel sebagai
		-- TAP. Tapi kalau yang kena label/frame, TAP tetap berguna.
		if processed and obj and (obj:IsA("TextButton") or obj:IsA("ImageButton")) then
			return
		end

		flushGuiPending()
		logGuiEvent("TAP", string.format("(%.0f, %.0f) -> %s",
			pos.X, pos.Y, desc), "ok")
	end)

	-- Flusher: tanpa ini, batch terakhir tidak pernah keluar kalau tidak
	-- ada event berikutnya yang memicunya.
	clickSpy.flushTask = task.spawn(function()
		while clickSpy.click do
			task.wait(1)
			if state == "running" then
				flushGuiPending()
			else
				-- Saat Pause, buang antrean agar tidak menumpuk lalu
				-- tumpah saat Resume.
				guiPending = {}
				guiPendingOrder = {}
			end
		end
	end)
end

stopClickSpy = function()
	-- Keluarkan batch terakhir sebelum dilepas, supaya reaksi aksi
	-- terakhir tidak hilang.
	flushGuiPending()
	if clickSpy.click then clickSpy.click:Disconnect(); clickSpy.click = nil end
	if clickSpy.added then clickSpy.added:Disconnect(); clickSpy.added = nil end
	if clickSpy.removed then clickSpy.removed:Disconnect(); clickSpy.removed = nil end
	for _, conn in ipairs(clickSpy.conns) do
		pcall(function() conn:Disconnect() end)
	end
	clickSpy.conns = {}
	clickSpy.hooked = {}
	-- Flusher berhenti sendiri karena clickSpy.click = nil; buang antreannya.
	clickSpy.flushTask = nil
	guiPending = {}
	guiPendingOrder = {}
end

-- ============================================================
-- MODUL : AKTIVITAS MAP
-- ============================================================
-- Memantau objek baru/hilang di workspace (boss, drop, dummy) dan
-- pemain masuk/keluar. Read-only: hanya event listener.

local worldSpy = {
	added = nil,
	removed = nil,
	playerAdded = nil,
	playerRemoved = nil,
	seen = {},
	count = 0,
}

-- Kelas objek yang menarik untuk dipantau. Partikel/efek sengaja
-- dilewati supaya log tidak banjir.
local WORLD_CLASSES = {
	Model = true, Tool = true, Accessory = true, Highlight = true,
	BillboardGui = true, SurfaceGui = true, MeshPart = true, UnionOperation = true,
}

local MAX_WORLD_EVENTS = 400

local function logWorldEvent(kind, text, level)
	if state ~= "running" then return end
	if worldSpy.count >= MAX_WORLD_EVENTS then return end
	worldSpy.count = worldSpy.count + 1
	addLog(kind .. ": " .. text, level or "info")
	if worldSpy.count == MAX_WORLD_EVENTS then
		addLog("Batas log map tercapai; objek berikutnya diabaikan.", "warn")
	end
end

local function startWorldSpy()
	if worldSpy.added then return end

	worldSpy.added = workspace.DescendantAdded:Connect(function(obj)
		if not WORLD_CLASSES[obj.ClassName] then return end
		local key = obj.ClassName .. ":" .. obj.Name
		local now = os.clock()
		if worldSpy.seen[key] and (now - worldSpy.seen[key]) < 2 then return end
		worldSpy.seen[key] = now
		logWorldEvent("MAP +", string.format("%s [%s] @ %s",
			sanitize(obj.Name), obj.ClassName, pathOf(obj, workspace)), "ok")
	end)

	worldSpy.removed = workspace.DescendantRemoving:Connect(function(obj)
		if not WORLD_CLASSES[obj.ClassName] then return end
		logWorldEvent("MAP -", string.format("%s [%s]",
			sanitize(obj.Name), obj.ClassName), "warn")
	end)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			logWorldEvent("PEMAIN", plr.Name .. " sudah di server", "info")
		end
	end

	worldSpy.playerAdded = Players.PlayerAdded:Connect(function(plr)
		logWorldEvent("PEMAIN +", plr.Name, "ok")
	end)

	worldSpy.playerRemoved = Players.PlayerRemoving:Connect(function(plr)
		logWorldEvent("PEMAIN -", plr.Name, "warn")
	end)
end

local function stopWorldSpy()
	if worldSpy.added then worldSpy.added:Disconnect(); worldSpy.added = nil end
	if worldSpy.removed then worldSpy.removed:Disconnect(); worldSpy.removed = nil end
	if worldSpy.playerAdded then worldSpy.playerAdded:Disconnect(); worldSpy.playerAdded = nil end
	if worldSpy.playerRemoved then worldSpy.playerRemoved:Disconnect(); worldSpy.playerRemoved = nil end
	worldSpy.seen = {}
end

-- ============================================================
-- MODUL : HOVER (melayang + menunduk ke DPS Dummy)
-- ============================================================
-- Dipindahkan dari test_houver_v1/test_hover.lua. Menguji tiga metode
-- rotasi supaya karakter menunduk ke dummy tanpa roll:
--   A = AlignOrientation (Rigidity)
--   B = tulis root.CFrame tiap Heartbeat
--   C = BodyGyro (deprecated, masih jalan di banyak game)
--
-- Perbedaan dari script asli:
--   - Tidak membuat GUI sendiri; tombol START/STOP dan pilihan metode
--     memakai panel log (lihat tombol tambahan di bawah panel).
--   - Hasil dicatat ke log panel, bukan hanya print.

-- Semua state hover dikumpulkan dalam satu tabel: script ini sudah
-- mendekati batas 200 variabel lokal Lua, dan satu tabel menggantikan
-- 15 local sekaligus.
local hover = {
	running = false,
	method = "A",
	height = 12,
	pitch = 60,
	radius = 300,
	alignPos = nil,
	alignOri = nil,
	attachment = nil,
	bodyGyro = nil,
	rotConn = nil,
	targetCF = nil,
	cache = nil,
	cacheDist = nil,
	cacheAt = 0,
	lastKey = nil,
}

local HOVER_METHOD_LABEL = {
	A = "AlignOrientation",
	B = "CFrame/Heartbeat",
	C = "BodyGyro",
}

local function hoverCharacter()
	local char = player.Character
	if not char then return nil, nil, nil end
	return char,
		char:FindFirstChildOfClass("Humanoid"),
		char:FindFirstChild("HumanoidRootPart")
end

-- Cari DPS Dummy terdekat: nama mengandung "dummy" ATAU HP tak terbatas.
-- Hasil di-cache supaya tidak memindai seluruh workspace 10x per detik
-- (hoverStep berjalan tiap 0.1 dtk). Pencarian ulang paling cepat 0.75 dtk.

local HOVER_SEARCH_INTERVAL = 0.75

local function hoverFindDummy(radius)
	local now = os.clock()
	if hover.cache and hover.cache.Parent
		and (now - hover.cacheAt) < HOVER_SEARCH_INTERVAL then
		return hover.cache, hover.cacheDist
	end

	local char, _, root = hoverCharacter()
	if not root then return nil, nil end

	local best, bestDist = nil, radius

	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= char then
			local hum = obj:FindFirstChildOfClass("Humanoid")
			if hum then
				local lower = string.lower(obj.Name)
				local isDummy = string.find(lower, "dummy", 1, true) ~= nil
					or hum.MaxHealth == math.huge
					or hum.MaxHealth >= 1e9

				if isDummy then
					local part = obj:FindFirstChild("HumanoidRootPart")
						or obj:FindFirstChild("Head")
						or obj:FindFirstChild("Torso")
						or obj:FindFirstChild("UpperTorso")

					if part then
						local d = (root.Position - part.Position).Magnitude
						if d < bestDist then
							best, bestDist = obj, d
						end
					end
				end
			end
		end
	end

	hover.cache, hover.cacheDist = best, bestDist
	hover.cacheAt = now

	return best, bestDist
end

local function hoverDummyPosition(dummy)
	if not dummy then return nil end
	local part = dummy:FindFirstChild("HumanoidRootPart")
		or dummy:FindFirstChild("Head")
		or dummy:FindFirstChild("Torso")
		or dummy:FindFirstChild("UpperTorso")
	return part and part.Position or nil
end

-- Bangun CFrame menghadap ke bawah tanpa roll.
-- right = forward x worldUp selalu mendatar, jadi hanya pitch+yaw.
local function hoverBuildCFrame(fromPos, dummyPos)
	local v = dummyPos - fromPos
	local flatLen = math.sqrt(v.X * v.X + v.Z * v.Z)
	local pitch = math.atan2(v.Y, flatLen)
	local maxPitch = math.rad(hover.pitch)
	pitch = math.clamp(pitch, -maxPitch, maxPitch)

	local dirXZ
	if flatLen > 0.05 then
		dirXZ = Vector3.new(v.X, 0, v.Z).Unit
	else
		local _, _, root = hoverCharacter()
		local look = root and root.CFrame.LookVector or Vector3.new(0, 0, -1)
		local flatLook = Vector3.new(look.X, 0, look.Z)
		dirXZ = flatLook.Magnitude < 0.01 and Vector3.new(0, 0, -1) or flatLook.Unit
	end

	local forward = (dirXZ * math.cos(pitch)) + Vector3.new(0, math.sin(pitch), 0)
	forward = forward.Unit

	local right = forward:Cross(Vector3.new(0, 1, 0))
	right = right.Magnitude < 0.001 and Vector3.new(1, 0, 0) or right.Unit
	local up = right:Cross(forward).Unit

	return CFrame.fromMatrix(fromPos, right, up), math.deg(pitch)
end

local function hoverClearAll()
	if hover.rotConn then
		hover.rotConn:Disconnect()
		hover.rotConn = nil
	end
	if hover.alignPos then pcall(function() hover.alignPos:Destroy() end) hover.alignPos = nil end
	if hover.alignOri then pcall(function() hover.alignOri:Destroy() end) hover.alignOri = nil end
	if hover.attachment then pcall(function() hover.attachment:Destroy() end) hover.attachment = nil end
	if hover.bodyGyro then pcall(function() hover.bodyGyro:Destroy() end) hover.bodyGyro = nil end

	hover.targetCF = nil

	local _, hum, root = hoverCharacter()
	if hum then
		hum.PlatformStand = false
		hum.AutoRotate = true
		pcall(function()
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end)
	end
	if root then
		pcall(function()
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end)
	end
end

local function hoverEnsureAttachment(root)
	if not hover.attachment then
		hover.attachment = Instance.new("Attachment")
		hover.attachment.Position = Vector3.zero
		hover.attachment.Parent = root
	end
end

local function hoverEnsureAlignPos(root)
	if not hover.alignPos then
		hoverEnsureAttachment(root)
		hover.alignPos = Instance.new("AlignPosition")
		hover.alignPos.Mode = Enum.PositionAlignmentMode.OneAttachment
		hover.alignPos.Attachment0 = hover.attachment
		hover.alignPos.MaxForce = math.huge
		hover.alignPos.Responsiveness = 30
		hover.alignPos.RigidityEnabled = true
		hover.alignPos.Position = root.Position
		hover.alignPos.Parent = root
	end
end

local function hoverApply(root)
	if hover.method == "A" then
		hoverEnsureAlignPos(root)
		if not hover.alignOri then
			hoverEnsureAttachment(root)
			hover.alignOri = Instance.new("AlignOrientation")
			hover.alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
			hover.alignOri.Attachment0 = hover.attachment
			hover.alignOri.MaxTorque = math.huge
			hover.alignOri.Responsiveness = 100
			hover.alignOri.RigidityEnabled = true
			hover.alignOri.Parent = root
		end
		if hover.targetCF then hover.alignOri.CFrame = hover.targetCF end

	elseif hover.method == "B" then
		hoverEnsureAlignPos(root)
		if not hover.rotConn then
			hover.rotConn = RunService.Heartbeat:Connect(function()
				if not hover.running or hover.method ~= "B" then return end
				if not hover.targetCF then return end
				local _, _, r = hoverCharacter()
				if not r then return end
				pcall(function()
					local p = r.Position
					local t = hover.targetCF
					r.CFrame = CFrame.fromMatrix(p, t.RightVector, t.UpVector)
				end)
			end)
		end

	elseif hover.method == "C" then
		hoverEnsureAlignPos(root)
		if not hover.bodyGyro then
			hover.bodyGyro = Instance.new("BodyGyro")
			hover.bodyGyro.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
			hover.bodyGyro.P = 30000
			hover.bodyGyro.D = 500
			hover.bodyGyro.Parent = root
		end
		if hover.targetCF then hover.bodyGyro.CFrame = hover.targetCF end
	end
end



local function hoverStep()
	if not hover.running then return end

	local char, hum, root = hoverCharacter()
	if not char or not hum or not root then
		if hover.lastKey ~= "nochar" then
			hover.lastKey = "nochar"
			addLog("Hover: menunggu karakter...", "warn")
		end
		return
	end

	local dummy, dist = hoverFindDummy(hover.radius)
	if not dummy then
		if hover.lastKey ~= "nodummy" then
			hover.lastKey = "nodummy"
			addLog(string.format(
				"Hover: dummy tidak ditemukan dalam radius %d", hover.radius
			), "warn")
		end
		return
	end

	local dummyPos = hoverDummyPosition(dummy)
	if not dummyPos then return end

	local targetPos = dummyPos + Vector3.new(0, hover.height, 0)
	local cf, usedPitch = hoverBuildCFrame(targetPos, dummyPos)
	hover.targetCF = cf

	hoverApply(root)
	if hover.alignPos then hover.alignPos.Position = targetPos end

	hum.PlatformStand = true
	hum.AutoRotate = false

	local key = string.format("%s|%d|%d", hover.method, math.floor(usedPitch), hover.height)
	if hover.lastKey ~= key then
		hover.lastKey = key
		addLog(string.format(
			"Hover: '%s' %d studs | %s | pitch %.0f | tinggi %+d",
			sanitize(dummy.Name), math.floor(dist),
			HOVER_METHOD_LABEL[hover.method] or hover.method,
			usedPitch, hover.height
		), "ok")
	end
end

local function startHover()
	if hover.running then return end
	hover.running = true
	hover.lastKey = nil
	-- Buang cache supaya Start selalu mencari dummy baru.
	hover.cache, hover.cacheDist = nil, nil
	addLog("Hover mulai: metode " .. hover.method, "ok")
end

local function stopHover()
	if not hover.running and not hover.alignPos and not hover.rotConn
		and not hover.bodyGyro then
		-- Tetap bersihkan bila ada sisa constraint.
		hoverClearAll()
		hover.lastKey = nil
		hover.cache, hover.cacheDist = nil, nil
		return
	end
	hover.running = false
	hoverClearAll()
	hover.lastKey = nil
	hover.cache, hover.cacheDist = nil, nil
	addLog("Hover berhenti, semua constraint dilepas", "warn")
end

setHoverMethod = function(id)
	hover.method = id
	hoverClearAll()
	if hover.running then
		local _, _, root = hoverCharacter()
		if root then hoverApply(root) end
	end
	addLog("Hover metode: " .. id .. " (" .. (HOVER_METHOD_LABEL[id] or id) .. ")", "info")
end

setHoverPitch = function(delta)
	hover.pitch = math.clamp(hover.pitch + delta, 0, 90)
	addLog(string.format("Hover pitch: %d", hover.pitch), "info")
end

setHoverHeight = function(delta)
	hover.height = math.clamp(hover.height + delta, -30, 40)
	addLog(string.format("Hover tinggi: %+d", hover.height), "info")
end

-- ============================================================
-- MODUL : FORGE (rekam timing lingkaran mengecil)
-- ============================================================
-- TUJUAN: MEREKAM, BUKAN MENGOTOMASI.
-- Fitur tempa punya lingkaran yang mengecil dan harus diklik tepat waktu.
-- Supaya bisa memahami mekanismenya, modul ini mencatat:
--   1. Ukuran/posisi lingkaran tiap 50 ms (sampel).
--   2. Persentase "kesempitan" saat kamu menekan klik.
--   3. Remote + argumen apa yang dikirim PERSIS setelah klik.
-- Dari data itu ketahuan apakah game mengirim angka hasil hitungan lokal
-- (mis. "perfect") atau hanya "saya klik" lalu server yang menilai.
--
-- Cara mendeteksi lingkaran tanpa tahu nama node-nya: cari objek GUI yang
-- ukurannya (AbsoluteSize atau UIScale) berubah-ubah sambil terlihat.
-- Objek yang terus berubah dicurigai sebagai indikator timing.

local FORGE = {
	CHANGE_EPS = 0.25,      -- ukuran dianggap berubah di atas 0.25 px
	LOG_EVERY = 0.5,        -- jendela log tren (detik)
	CLICK_WINDOW = 0.5,     -- jendela "remote setelah klik" (detik)
	DEAD_PATTERN = "old",   -- minigame mati: "MeltMinigameOLD"
	-- Remote polling yang tidak berhubungan dengan klik hammer.
	REMOTE_IGNORE = {
		checkcraftcompletions = true,
		getcraft = true,
	},
	HINT = {
		"circle", "ring", "indicator", "timing", "bar", "meter", "perfect",
		"zone", "target", "marker", "hit", "sweet", "focus", "gauge",
		"forge", "temp", "hammer", "anvil", "smelt", "minigame", "mold", "clock",
	},
	CLASS_3D = {
		MeshPart = true, Part = true, UnionOperation = true,
		BillboardGui = true, SurfaceGui = true, Model = true,
	},
	TIMING_KEYS = {
		"circle", "ring", "zone", "perfect", "sweet", "target", "marker", "indicator",
	},
	PROGRESS_KEYS = {
		"bar", "meter", "timer", "gauge", "progress", "clock",
	},
}

-- Satu tabel untuk seluruh state forge (menjaga batas 200 local Lua).
-- `forge` sudah dideklarasikan maju di bagian panel.
forge = {
	running = false,
	target = nil,
	lastSize = nil,
	lastAt = 0,
	peakSize = nil,
	samples = 0,
	clickArmedAt = 0,
	lastClickLog = "",
	remoteAtClick = nil,
	remoteAtClickAt = 0,
	remoteConns = {},
	clickConn = nil,
	minX = nil,
	maxX = nil,
	remoteOriginal = nil,
	candidates = {},
	prev = {},
	lastScanAt = 0,
	lastChangeAt = nil,
	lastMetric = nil,
	targetHint = nil,
	pendingTarget = nil,
	-- 0.05 = 20 sampel/detik (presisi, lebih berat)
	-- 0.10 = 10 sampel/detik (seimbang, disarankan)
	-- 0.20 =  5 sampel/detik (ringan untuk HP/perangkat lemah)
	interval = 0.10,
	worldCache = nil,
	worldCacheAt = 0,
}

-- Cari kandidat lingkaran: GuiObject terlihat yang ukurannya berubah.
-- Prioritas nama yang berbau timing, lalu objek apa pun yang berubah.
-- Disimpan dalam satu tabel bersama konstanta lain agar tidak menambah
-- variabel lokal; isinya tetap daftar kata kunci.
-- Kata kunci dari data tempa nyata: node indikatornya bernama
-- "Forge > HammerMinigame > Frame > Frame > Circle" (ImageLabel) dan
-- "Forge > HammerMinigame > Timer > Bar". "mold" adalah cetakan yang
-- ditempa; "clock" adalah lingkaran lama di menu Melt.

-- Path lengkap objek (nama leluhur ikut), karena nama objek sendiri bisa
-- sama ("Circle") di minigame lama dan baru. Dipakai untuk membedakan
-- MeltMinigameOLD (mati) dari HammerMinigame (aktif).
forge.fullPath = function(obj)
	local parts = {}
	local node = obj
	local guard = 0
	while node and guard < 10 do
		if node == playerGui or node == workspace or node == game then break end
		if node.Name ~= "" then table.insert(parts, 1, node.Name) end
		node = node.Parent
		guard = guard + 1
	end
	return table.concat(parts, " > ")
end

-- Data nyata: "Forge > MeltMinigameOLD > Clock > Circle" masih ada di
-- PlayerGui dengan ukuran beku 264.4. Objek di bawah ancestor seperti itu
-- tidak boleh jadi target (lihat FORGE.DEAD_PATTERN).

forge.classOf = function(obj)
	local nm = string.lower(tostring(obj.Name or ""))
	for _, kw in ipairs(FORGE.TIMING_KEYS) do
		if string.find(nm, kw, 1, true) then return "timing" end
	end
	for _, kw in ipairs(FORGE.PROGRESS_KEYS) do
		if string.find(nm, kw, 1, true) then return "progress" end
	end
	return "other"
end

forge.score = function(obj)
	local nm = string.lower(tostring(obj.Name or ""))
	for i, kw in ipairs(FORGE.HINT) do
		if string.find(nm, kw, 1, true) then
			return #FORGE.HINT - i + 1
		end
	end
	return 0
end

-- Ukuran skalar sebuah objek, apa pun jenisnya.
--   GuiObject   -> AbsoluteSize (x UIScale)
--   BasePart    -> Size maksimum (x Mesh.Scale bila ada)
--   BillboardGui-> Size offset
--   Model       -> GetExtentsSize / GetBoundingBox
-- Nilai ini yang dibandingkan antar tick untuk melihat pengecilan.
forge.metricOf = function(obj)
	if obj:IsA("GuiObject") then
		local ok, size = pcall(function() return obj.AbsoluteSize end)
		if not ok or not size then return nil end
		local x, y = size.X, size.Y
		local sc = obj:FindFirstChildOfClass("UIScale")
		if sc then x, y = x * sc.Scale, y * sc.Scale end
		return math.max(x, y)
	end

	if obj:IsA("BasePart") then
		local ok, size = pcall(function() return obj.Size end)
		if not ok or not size then return nil end
		local m = math.max(size.X, size.Y, size.Z)
		-- Mesh dengan Scale (SpecialMesh/FileMesh) mengubah tampilan tanpa
		-- mengubah Size part, jadi skalanya harus ikut dihitung.
		for _, child in ipairs(obj:GetChildren()) do
			if child:IsA("SpecialMesh") or child:IsA("FileMesh") then
				local okS, scale = pcall(function() return child.Scale end)
				if okS and scale then
					m = m * math.max(scale.X, scale.Y, scale.Z)
				end
			end
		end
		return m
	end

	if obj:IsA("BillboardGui") then
		local ok, size = pcall(function() return obj.Size end)
		if ok and size then
			return math.max(size.X.Offset, size.Y.Offset)
		end
		return nil
	end

	if obj:IsA("Model") then
		local ok, ext = pcall(function() return obj:GetExtentsSize() end)
		if ok and ext then
			return math.max(ext.X, ext.Y, ext.Z)
		end
		local ok2, cf, size = pcall(function()
			return obj:GetBoundingBox()
		end)
		if ok2 and size then
			return math.max(size.X, size.Y, size.Z)
		end
		return nil
	end

	return nil
end

-- Kumpulkan kandidat dari PlayerGui DAN workspace. Indikator tempa di
-- banyak game adalah BillboardGui/Part 3D, bukan ScreenGui, jadi memindai
-- satu dunia saja akan melewatkannya.
forge.collectCandidates = function()
	local list = {}
	local seen = {}
	local now = os.clock()

	-- Kata kunci yang menandakan objek berada di dalam minigame aktif.
	-- Tanpa syarat ini, aset map seperti "Circle_Curve" di folder Land
	-- ikut terpilih (terjadi di data 22:48).
	local ACTIVE_CONTEXT = { "minigame", "forge", "hammer", "anvil", "craft" }

	local function inActiveContext(path)
		local low = string.lower(path)
		for _, kw in ipairs(ACTIVE_CONTEXT) do
			if string.find(low, kw, 1, true) then return true end
		end
		return false
	end

	local function add(obj, from)
		if seen[obj] then return end
		-- Jangan masukkan objek dari minigame mati. Cek lewat nama leluhur,
		-- bukan nama objek, karena namanya sendiri bisa "Circle" yang sama.
		local full = string.lower(forge.fullPath(obj))
		if string.find(full, FORGE.DEAD_PATTERN, 1, true) then return end
		-- Kandidat hanya boleh berasal dari dalam minigame. Aset map
		-- (Land/Model/Circle_Curve) bisa berada di workspace MAUPUN
		-- PlayerGui, jadi filter ini berlaku untuk keduanya.
		if not inActiveContext(full) then return end
		-- Objek harus benar-benar terlihat (leluhurnya juga).
		local visible = true
		local node = obj
		local guard = 0
		while node and node ~= playerGui and node ~= workspace and guard < 8 do
			if node:IsA("GuiObject") and not node.Visible then
				visible = false
				break
			end
			node = node.Parent
			guard = guard + 1
		end
		if not visible then return end

		seen[obj] = true
		table.insert(list, { obj = obj, from = from })
	end

	-- 1. Semua GUI di PlayerGui (kecuali panel kita).
	for _, obj in ipairs(playerGui:GetDescendants()) do
		if obj:IsA("GuiObject") and obj.Visible and not isOurGui(obj) then
			add(obj, "gui")
		end
	end

	-- 2. GUI yang menempel di dunia (BillboardGui/SurfaceGui) beserta
	--    anak GuiObject-nya, plus mesh/part yang mungkin mengecil.
	--
	-- LAG: workspace:GetDescendants() pada game besar berisi puluhan ribu
	-- instance. Memanggilnya tiap 0.5 detik membuat game tersendat parah.
	-- Hasilnya di-cache 5 detik; struktur dunia jarang berubah, sedangkan
	-- yang kita butuhkan hanya daftar objek kandidat (bukan nilainya).
	forge.worldCacheAt = forge.worldCacheAt or 0
	if not forge.worldCache or (now - forge.worldCacheAt) >= 5 then
		local ok, world = pcall(function() return workspace:GetDescendants() end)
		forge.worldCache = (ok and world) or {}
		forge.worldCacheAt = now
	end
	local world = forge.worldCache
	if world then
		for _, obj in ipairs(world) do
			local cls = obj.ClassName
			-- Saring nama DULU (murah) sebelum menghitung ukuran (mahal).
			-- Ribuan part di workspace tanpa kata kunci timing hampir pasti
			-- bukan indikator; melewatinya menghilangkan lag.
			if FORGE.CLASS_3D[cls] and forge.score(obj) > 0 then
				local m = forge.metricOf(obj)
				-- Batasi ukuran agar tidak mengambil gedung/map raksasa.
				if m and m >= 1 and m <= 400 then
					add(obj, "world")
				end
				-- BillboardGui yang ukurannya statis tapi anaknya beranimasi
				-- tetap perlu diperiksa anaknya.
				if cls == "BillboardGui" or cls == "SurfaceGui" then
					for _, child in ipairs(obj:GetDescendants()) do
						if child:IsA("GuiObject") and child.Visible then
							add(child, "world")
						end
					end
				end
			end
		end
	end

	return list
end

forge.path = function(obj)
	local parts = {}
	local node = obj
	local guard = 0
	while node and guard < 10 do
		if node == playerGui or node == workspace or node == game then break end
		if node.Name ~= "" then table.insert(parts, 1, node.Name) end
		node = node.Parent
		guard = guard + 1
	end
	return table.concat(parts, " > ")
end

-- Deteksi otomatis: objek mana yang ukurannya berubah antar tick.
-- Ini yang membuat modul bekerja tanpa tahu nama node-nya.
forge.prev = {}

forge.detectChanging = function()
	local best, bestDelta, bestMetric, bestHint = nil, 0, nil, nil
	local now = os.clock()

	for _, entry in ipairs(forge.candidates) do
		local obj = entry.obj
		-- LAG: menghitung metrik untuk ratusan objek 20x/detik itu mahal.
		-- Yang perlu diukur tiap tick hanya kandidat relevan: target aktif,
		-- calon target, dan objek bernama timing/forge/circle.
		if obj.Parent then
			local relevant = obj == forge.target
				or obj == forge.pendingTarget
				or forge.score(obj) > 0
			local m = relevant and forge.metricOf(obj) or nil
			if m then
				local prev = forge.prev[obj]
				if prev and math.abs(m - prev) >= 0.5 then
					local delta = math.abs(m - prev)
					-- Rasio perubahan (bukan selisih absolut) supaya objek kecil
					-- yang mengecil 50% mengalahkan teks UI besar yang berubah 1 px.
					local ratio = prev > 0 and (delta / prev) or 0
					local hint = forge.score(obj)
					-- Pisahkan peran: "Circle/Ring/Zone" adalah indikator yang
					-- harus diklik; "Bar/Meter/Timer" hanya progres. Data nyata
					-- menunjukkan target bolak-balik Circle <-> Timer Bar, jadi
					-- kelas timing diberi bobot jauh lebih tinggi.
					local class = forge.classOf(obj)
					local weighted
					if class == "timing" then
						weighted = 5000 + hint * 100 + ratio * 10
					elseif hint > 0 then
						weighted = 1000 + hint * 100 + ratio * 10
					else
						weighted = ratio
					end
					if weighted > bestDelta then
						best, bestDelta, bestMetric, bestHint = obj, weighted, m, hint
					end
				end
				forge.prev[obj] = m
			end
		end
	end

	if best then
		forge.lastChangeAt = now
		return best, bestMetric, bestHint
	end
	return nil
end

forge.hookRemotes = function()
	-- Tangkap remote apa pun yang terkirim tepat setelah klik. Ini yang
	-- menjawab "apakah klien mengirim angka unik ke server".
	forge.remoteOriginal = nil

	-- Arm klik (batas waktu 0.3 dtk setelah klik).
	local ok = pcall(function()
		table.insert(forge.remoteConns, UIS.InputBegan:Connect(function(input, processed)
			if not forge.running then return end
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			forge.clickArmedAt = os.clock()
		end))
	end)
	if not ok then return end

	-- Hook __namecall SENDIRI. Sebelumnya Forge hanya menumpang hook
	-- modul Remote yang tidak dipasang saat modul Forge aktif, sehingga
	-- tidak ada satu pun remote yang tertangkap (terlihat di data: semua
	-- FORGE REMOTE kosong).
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		addLog("Forge: hookmetamethod tidak tersedia, remote tidak bisa direkam", "warn")
		return
	end

	local hookOk, hookErr = pcall(function()
		forge.remoteOriginal = hookmetamethod(game, "__namecall", function(self, ...)
			local okM, m = pcall(getnamecallmethod)
			if okM and (m == "FireServer" or m == "InvokeServer") then
				if forge.running then
					local okN, name = pcall(function() return self.Name end)
					if okN and type(name) == "string" then
						local args = table.pack(...)
						pcall(forgeNoteRemote, name, args)
					end
				end
			end
			return forge.remoteOriginal(self, ...)
		end)
	end)
	if not hookOk then
		forge.remoteOriginal = nil
		addLog("Forge: hook gagal: " .. tostring(hookErr), "warn")
	end
end

forgeNoteRemote = function(name, args)
	if not forge.running then return end
	local key = string.lower(name)
	if FORGE.REMOTE_IGNORE[key] then return end
	local dt = os.clock() - forge.clickArmedAt
	if dt > FORGE.CLICK_WINDOW then return end

	local text = string.format("%s(%s) @ %.0f ms", name,
		summarizeArgs(table.unpack(args, 1, args.n)), dt * 1000)

	-- Simpan SEMUA remote dalam jendela, bukan hanya yang terakhir: aksi
	-- hammer bisa mengirim lebih dari satu remote (mis. damage + progress).
	forge.remoteAtClick = forge.remoteAtClick
		and (forge.remoteAtClick .. " ; " .. text)
		or text
	forge.remoteAtClickAt = os.clock()
end

forge.step = function()
	if not forge.running then return end
	local now = os.clock()

	-- Pindai ulang daftar kandidat: indikator tempa biasanya baru dibuat
	-- saat menu dibuka. Scan dipaksa bila belum pernah, bila target belum
	-- ada, atau bila tidak ada perubahan sama sekali selama 0.5 dtk —
	-- dengan begitu objek baru (mis. mesh indikator) cepat ikut terpantau.
	-- LAG: rescan kandidat itu mahal. Saat target sudah aktif dan sedang
	-- beranimasi, tidak perlu mencari kandidat lain — cukup ukur target.
	-- Rescan hanya bila belum ada target, target hilang, atau idle lama.
	local idleTooLong = forge.lastChangeAt == nil
		or (now - forge.lastChangeAt) >= 1.0
	if forge.lastScanAt == 0
		or not forge.target
		or idleTooLong
		or now - forge.lastScanAt >= 3.0 then
		forge.lastScanAt = now
		forge.candidates = forge.collectCandidates()
		if #forge.candidates > 0 then
			-- JANGAN langsung mengunci target hanya karena namanya cocok.
			-- Data nyata: "MeltMinigameOLD > Clock > Circle" berukuran beku
			-- 264.4 dan tidak pernah beranimasi, tetapi mengunci semua klik.
			-- Target hanya boleh ditetapkan setelah terlihat BERGERAK.
			local best, bestScore
			for _, entry in ipairs(forge.candidates) do
				local s = forge.score(entry.obj)
				if s > 0 and (not bestScore or s > bestScore) then
					best, bestScore = entry.obj, s
				end
			end

			if not forge.target and best then
				-- Catat sebagai calon, belum target.
				forge.pendingTarget = best
				if forge.lastClickLog ~= "pending" then
					forge.lastClickLog = "pending"
					addLog("Forge: calon target = " .. forge.path(best)
						.. " (menunggu animasi)", "info")
				end
			elseif #forge.candidates > 0 and not best and forge.lastClickLog ~= "nocand" then
				forge.lastClickLog = "nocand"
				addLog(string.format(
					"Forge: %d objek dipantau, belum ada yang cocok", #forge.candidates
				), "warn")
			end
		end
	end

	-- Deteksi otomatis: objek yang ukurannya berubah antar tick.
	-- detectChanging hanya MENENTUKAN target. Perbandingan tren tetap
	-- dilakukan oleh step() memakai forge.lastMetric, jadi nilai itu tidak
	-- boleh ditimpa di sini.
	-- Kunci target: sekali objek yang jelas indikator ditemukan (nama
	-- mengandung kata kunci), jangan diganti oleh teks UI yang berubah
	-- sedikit. Data nyata menunjukkan target berpindah-pindah ke
	-- "Notification > Title" setiap kali teks itu berubah 1 px.
	local changed, metric, hint = forge.detectChanging()
	if changed then
		local currentClass = forge.target and forge.classOf(forge.target) or "other"
		local changedClass = forge.classOf(changed)

		-- Prioritas: target "timing" (lingkaran) tidak boleh digeser oleh
		-- "progress" (timer bar). Data nyata menunjukkan perpindahan bolak-
		-- balik Circle <-> Timer Bar yang membuat setengah klik tidak
		-- mengukur lingkaran sama sekali.
		local function rank(cls)
			if cls == "timing" then return 3 end
			if cls == "progress" then return 2 end
			if cls == "other" then return 1 end
			return 0
		end

		if changed ~= forge.target and rank(changedClass) > rank(currentClass) then
			forge.setTarget(changed)
			forge.targetHint = hint
			addLog(string.format(
				"Forge: target = %s [%s] (%s)",
				forge.targetPath, changed.ClassName, changedClass
			), "ok")
		elseif changed == forge.target then
			forge.targetHint = hint
		end

		-- Target baru sah hanya setelah objeknya benar-benar bergerak.
		-- Tanpa syarat ini, "kalon" yang beku bisa langsung jadi target.
		if forge.pendingTarget and not forge.target then
			if changed == forge.pendingTarget then
				local picked = forge.pendingTarget
				forge.pendingTarget = nil
				forge.setTarget(picked)
				forge.targetHint = hint
				addLog("Forge: target aktif = " .. forge.targetPath
					.. " (terdeteksi bergerak)", "ok")
			end
		end
	end

	-- Bila belum ada target sama sekali, pakai kalon yang sedang bergerak.
	if not forge.target and forge.pendingTarget then
		local pm = forge.metricOf(forge.pendingTarget)
		local prev = pm and forge.prev[forge.pendingTarget]
		if pm and prev and math.abs(pm - prev) >= 0.5 then
			local picked = forge.pendingTarget
			forge.pendingTarget = nil
			forge.setTarget(picked)
			addLog("Forge: target aktif = " .. forge.targetPath
				.. " (terdeteksi bergerak)", "ok")
		end
	end

	local t = forge.target
	if not t or not t.Parent then return end

	local m = forge.metricOf(t)
	-- Metrik 0 berarti objek tidak punya ukuran (hidden, di-destroy, atau
	-- bukan indikator). Jangan pernah dipakai: semua perbandingan jadi 0
	-- dan klik menghasilkan angka palsu.
	if not m or m < 0.5 then
		forge.zeroCount = (forge.zeroCount or 0) + 1
		-- Beri toleransi 0.5 detik (bisa jadi animasi reset sesaat), lalu
		-- lepas target agar pencarian dimulai lagi dari kandidat lain.
		if forge.zeroCount >= 10 then
			addLog(string.format(
				"Forge: target tidak valid (ukuran %.1f), cari ulang", m or 0
			), "warn")
			forge.target = nil
			forge.lastMetric = nil
			forge.peakSize = nil
			forge.minX, forge.maxX = nil, nil
			forge.samples = 0
			forge.zeroCount = 0
			forge.lastScanAt = 0
		end
		return
	end
	forge.zeroCount = 0

	if not forge.lastMetric then
		forge.lastMetric = m
		forge.peakSize = m
		forge.minX, forge.maxX = m, m
		return
	end

	-- Perbarui lingkaran tetap (saudara target yang ukurannya stabil).
	forge.siblingStep()

	-- Deteksi "sejajar": ukuran lingkaran mengecil menyentuh lingkaran tetap.
	-- Menurut mekanismenya, di sinilah PERFECT. Catat sekali per siklus
	-- agar log tidak banjir.
	if forge.fixedMetric and forge.fixedMetric > 0 then
		local diff = math.abs(m - forge.fixedMetric)
		if diff <= math.max(1.5, forge.fixedMetric * 0.04) then
			if not forge.alignedThisCycle then
				forge.alignedThisCycle = true
				local ms = forge.cycleStart
					and math.floor((now - forge.cycleStart) * 1000) or 0
				addLog(string.format(
					"Forge SEJAJAR: %.1f vs tetap %.1f (selisih %.1f) | +%d ms",
					m, forge.fixedMetric, diff, ms
				), "ok")
			end
		else
			forge.alignedThisCycle = false
		end
	end

	if math.abs(m - forge.lastMetric) < FORGE.CHANGE_EPS then
		if now - forge.lastAt >= FORGE.LOG_EVERY then
			forge.lastAt = now
			if forge.lastClickLog ~= "idle" then
				forge.lastClickLog = "idle"
				addLog(string.format(
					"Forge: target diam di %.1f (%s) — mulai tempa",
					m, forge.path(t)
				), "info")
			end
		end
		return
	end

	-- Deteksi siklus: lingkaran mengecil lalu MELOMPAT besar untuk
	-- percobaan berikutnya. Mulai dari keadaan shrink, jadi lompatan
	-- besar = awal siklus baru.
	if forge.lastMetric then
		if forge.wasShrinking and m > forge.lastMetric * 1.5 then
			forge.cycle = (forge.cycle or 0) + 1
			forge.samples = 0
			forge.cycleStart = now
			forge.cyclePeak = m
			forge.alignedThisCycle = false
			addLog(string.format(
				"Forge: siklus #%d mulai (%.0f -> %.0f)", forge.cycle, forge.lastMetric, m
			), "info")
		end
		-- Siklus pertama: mulai dihitung dari sampel valid pertama.
		if not forge.cycleStart then
			forge.cycleStart = now
			forge.cyclePeak = m
		end
		if m < forge.lastMetric then
			forge.wasShrinking = true
		end
	end

	forge.lastMetric = m
	forge.samples = forge.samples + 1
	forge.peakSize = math.max(forge.peakSize or 0, m)
	forge.minX = math.min(forge.minX or m, m)
	forge.maxX = math.max(forge.maxX or m, m)

	local pct = 0
	if forge.peakSize and forge.peakSize > 0 then
		pct = math.floor((m / forge.peakSize) * 100)
	end

	if now - forge.lastAt >= FORGE.LOG_EVERY then
		forge.lastAt = now
		forge.lastClickLog = "trend"
		addLog(string.format(
			"Forge: %.1f (%.0f%% puncak) | rentang %.1f-%.1f | sampel %d | %s",
			m, pct, forge.minX, forge.maxX, forge.samples, forge.path(t)
		), "info")
	end
end
-- Dicatat saat klik: ukuran saat itu + remote yang menyusul.
-- Kumpulkan teks yang terlihat di konteks minigame (mis. "PERFECT!").
-- Dipakai untuk menangkap umpan balik penilaian dari game sendiri.
-- Kumpulkan saudara target yang berbentuk lingkaran (ImageLabel/Frame
-- persegi) untuk menemukan lingkaran TETAP. Dipanggil hanya saat target
-- berubah, jadi tidak menambah beban tiap tick.
forge.scanSiblings = function(t)
	forge.sibList = {}
	forge.sibPrev = {}
	forge.sibStable = {}
	forge.fixedRing = nil
	forge.fixedMetric = nil

	local parent = t and t.Parent
	if not parent then return end

	local ok, kids = pcall(function() return parent:GetChildren() end)
	if not ok or not kids then return end

	for _, obj in ipairs(kids) do
		if obj ~= t and obj:IsA("GuiObject") and obj.Visible then
			local m = forge.metricOf(obj)
			-- Lingkaran biasanya persegi dan tidak terlalu kecil/besar.
			if m and m >= 6 and m <= 600 then
				local ok2, abs = pcall(function() return obj.AbsoluteSize end)
				local square = true
				if ok2 and abs and abs.X > 0 and abs.Y > 0 then
					local r = abs.X / abs.Y
					square = r > 0.7 and r < 1.4
				end
				if square then
					table.insert(forge.sibList, obj)
					forge.sibPrev[obj] = m
				end
			end
		end
	end
end

-- Perbarui status "tetap": saudara yang ukurannya tidak berubah selama
-- beberapa tick dianggap lingkaran tetap. Yang terbesar dipilih, karena
-- cincin pembatas biasanya yang paling luar.
forge.siblingStep = function()
	if not forge.sibList then return end
	for _, obj in ipairs(forge.sibList) do
		if obj.Parent then
			local m = forge.metricOf(obj)
			if m then
				local prev = forge.sibPrev[obj]
				local stable = forge.sibStable[obj] or 0
				if prev and math.abs(m - prev) < 0.5 then
					stable = stable + 1
				else
					stable = 0
				end
				forge.sibStable[obj] = stable
				forge.sibPrev[obj] = m

				if stable >= 5 then
					if not forge.fixedMetric or m > forge.fixedMetric then
						forge.fixedRing = obj
						forge.fixedMetric = m
					end
				end
			end
		end
	end
end

-- Tetapkan target sekaligus pindai lingkaran tetap (saudara).
-- SEMUA jalur penetapan target harus lewat sini supaya lingkaran tetap
-- selalu ikut dipindai. Sebelumnya hanya satu jalur yang memanggil
-- scanSiblings, sehingga SEJAJAR tidak pernah terdeteksi.
forge.setTarget = function(obj)
	forge.target = obj
	forge.targetPath = obj and forge.path(obj) or nil
	forge.lastMetric = nil
	forge.peakSize = nil
	forge.minX, forge.maxX = nil, nil
	forge.samples = 0
	forge.alignedThisCycle = false
	if obj then forge.scanSiblings(obj) end
end

-- Selisih ukuran terhadap lingkaran tetap. Inilah penentu PERFECT.
forge.compareFixed = function(m)
	local fixed = forge.fixedMetric
	if not fixed or fixed <= 0 then return nil, nil end
	local delta = m - fixed
	local ratio = m / fixed
	return delta, ratio
end

forge.snapshotTexts = function()
	local texts = {}
	local ok, list = pcall(function() return playerGui:GetDescendants() end)
	if not ok or not list then return texts end
	for _, obj in ipairs(list) do
		if obj:IsA("TextLabel") or obj:IsA("TextButton") then
			local txt = tostring(obj.Text or "")
			if txt ~= "" and #txt <= 40 then
				local path = string.lower(forge.fullPath(obj))
				if string.find(path, "minigame", 1, true)
					or string.find(path, "forge", 1, true) then
					texts[txt] = true
				end
			end
		end
	end
	return texts
end

forge.recordClick = function()
	if not forge.running or not forge.target or not forge.lastMetric then return end
	local t = forge.target
	local m = forge.metricOf(t)
	-- Jangan mencatat klik bila ukuran 0: hasilnya angka palsu
	-- ("0.0 | 0% puncak") yang tidak bisa dipakai untuk analisis.
	if not m or m < 0.5 then
		addLog("Forge: klik diabaikan, target belum valid (ukuran 0)", "warn")
		return
	end

	local pct = 0
	if forge.peakSize and forge.peakSize > 0 then
		pct = math.floor((m / forge.peakSize) * 100)
	end

	-- Ukuran lingkaran DIPERKIRAKAN dari waktu: peakSize mengecil menuju
	-- minimum. Persentase di atas puncak berguna, tapi yang dibutuhkan
	-- untuk autohit adalah ukuran saat ini dibanding rentang penuh.
	local span = (forge.maxX or m) - (forge.minX or m)
	local progress = span > 0 and ((m - forge.minX) / span) or 0

	-- PENTING: mulai arm SEBELUM log, karena klik ini sendiri yang memicu
	-- remote. Sebelumnya arming terjadi di listener InputBegan yang berjalan
	-- bersamaan, sehingga remote pertama kadang terlewat.
	forge.clickArmedAt = os.clock()
	forge.remoteAtClick = nil

	-- Waktu sejak siklus mulai: ini satuan yang dipakai game kalau
	-- sweet spot-nya berbasis waktu, bukan ukuran.
	local msIntoCycle = 0
	if forge.cycleStart then
		msIntoCycle = math.floor((os.clock() - forge.cycleStart) * 1000)
	end
	forge.lastClickMs = msIntoCycle
	forge.lastClickPct = pct
	forge.lastClickSize = m

	-- Teks sebelum klik untuk mendeteksi hasil yang muncul sesudahnya.
	forge.textBefore = forge.snapshotTexts()

	-- Selisih terhadap lingkaran tetap — inilah penentu PERFECT.
	local delta, ratio = forge.compareFixed(m)
	forge.lastClickDelta = delta
	forge.lastClickRatio = ratio

	local fixedTxt = "tetap ?"
	if delta then
		fixedTxt = string.format(
			"tetap %.1f | selisih %+.1f (%+.0f%%)",
			forge.fixedMetric, delta, (ratio - 1) * 100
		)
	end

	addLog(string.format(
		"FORGE KLIK: %.1f | %s | +%d ms | %s [%s]",
		m, fixedTxt, msIntoCycle,
		forge.targetPath or forge.path(t), t.ClassName
	), "ok")

	-- Persentase puncak & posisi rentang tetap dicatat, tapi di baris
	-- terpisah agar baris utama fokus ke selisih (penentu perfect).
	addLog(string.format(
		"  ukuran %d%% puncak | posisi %d%% rentang",
		pct, math.floor(progress * 100)
	), "info")

	-- Tunggu seluruh jendela, lalu laporkan SEMUA remote yang masuk.
	task.delay(FORGE.CLICK_WINDOW + 0.1, function()
		if not forge.running then return end
		if forge.remoteAtClick then
			addLog("FORGE REMOTE: " .. forge.remoteAtClick, "warn")
		else
			addLog("FORGE REMOTE: tidak ada remote dalam jendela", "info")
		end

		-- Bandingkan teks: yang MUNCUL setelah klik adalah penilaian game.
		if forge.textBefore then
			local after = forge.snapshotTexts()
			local muncul = {}
			for txt in pairs(after) do
				if not forge.textBefore[txt] then table.insert(muncul, txt) end
			end
			if #muncul > 0 then
				table.sort(muncul)
				addLog(string.format(
					"FORGE HASIL: %s  (saat klik +%d ms, %d%% puncak)",
					table.concat(muncul, " / "),
					forge.lastClickMs or 0,
					forge.lastClickPct or 0
				), "ok")
			end
			forge.textBefore = nil
		end
		forge.remoteAtClick = nil
	end)
end

forge.start = function()
	if forge.running then return end
	forge.running = true
	forge.target = nil
	forge.targetPath = nil
	forge.cycleStart = nil
	forge.cyclePeak = nil
	forge.textBefore = nil
	forge.fixedRing = nil
	forge.fixedMetric = nil
	forge.sibList = {}
	forge.sibPrev = {}
	forge.sibStable = {}
	forge.alignedThisCycle = false
	forge.pendingTarget = nil
	forge.targetHint = nil
	forge.lastMetric = nil
	forge.lastClickLog = ""
	forge.cycle = nil
	forge.wasShrinking = nil
	forge.peakSize = nil
	forge.minX, forge.maxX = nil, nil
	forge.samples = 0
	-- Reset cache deteksi: daftar kandidat dan ukuran sebelumnya harus
	-- dibuang, kalau tidak objek dari sesi lama dianggap "tidak berubah".
	forge.candidates = {}
	forge.prev = {}
	forge.lastScanAt = 0

	forge.hookRemotes()
	forge.clickConn = UIS.InputBegan:Connect(function(input, processed)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		forge.recordClick()
	end)

	addLog("Forge recorder mulai (50 ms). Buka menu tempa lalu klik tepat waktu.", "ok")
end

forge.stop = function()
	if not forge.running then return end
	forge.running = false
	if forge.clickConn then
		forge.clickConn:Disconnect()
		forge.clickConn = nil
	end
	for _, conn in ipairs(forge.remoteConns) do
		pcall(function() conn:Disconnect() end)
	end
	forge.remoteConns = {}
	-- Lepas hook __namecall milik Forge sendiri.
	if forge.remoteOriginal then
		pcall(function()
			hookmetamethod(game, "__namecall", forge.remoteOriginal)
		end)
		forge.remoteOriginal = nil
	end
	forge.target = nil
	forge.candidates = {}
	forge.prev = {}
	addLog("Forge recorder berhenti", "warn")
end

-- ============================================================
-- Daftar modul
-- ============================================================
-- (deklarasi maju ada di bagian api)
MODULES = {
	{
		id = "inventory",
		label = "Tas",
		scan = scanFullInventory,
		start = nil,
		stop = nil,
	},
	{
		id = "coords",
		label = "Koordinat",
		scan = scanCoords,
		start = nil,
		stop = nil,
	},
	{
		id = "remote",
		label = "Remote (Client-Server)",
		scan = nil,          -- remote hanya log lewat hook
		start = startRemoteHook,
		stop = stopRemoteHook,
	},
	{
		id = "clicks",
		label = "Aktivitas Klik",
		scan = nil,          -- event-driven, tidak perlu polling
		start = startClickSpy,
		stop = stopClickSpy,
	},
	{
		id = "world",
		label = "Aktivitas Map",
		scan = nil,          -- event-driven
		start = startWorldSpy,
		stop = stopWorldSpy,
	},
	{
		id = "monster",
		label = "Deteksi Monster",
		scan = scanMonsters,
		start = nil,
		stop = nil,
	},
	{
		id = "forge",
		label = "Forge (rekam timing)",
		scan = forge.step,
		-- PENTING: pakai getInterval, bukan angka tetap. Tombol 50/100/200 ms
		-- mengubah forge.interval saat runtime; kalau modul menyimpan angka
		-- statis, perubahan itu tidak pernah dibaca loop.
		getInterval = function() return forge.interval end,
		start = forge.start,
		stop = forge.stop,
		pause = forge.stop,
		resume = forge.start,
	},
	{
		id = "hover",
		label = "Hover Dummy",
		scan = hoverStep,
		interval = 0.1,      -- rotasi harus rapat supaya tidak bergetar
		start = startHover,
		stop = stopHover,
		-- Pause harus melepas constraint, bukan hanya berhenti meng-update:
		-- kalau tidak, karakter tetap PlatformStand + melayang selama Pause.
		pause = stopHover,
		resume = startHover,
	},
	{
		id = "info",
		label = "Info Pemain",
		scan = scanInfo,
		start = nil,
		stop = nil,
	},
}

-- ============================================================
-- MODUL AKTIF (MULTI-PILIH)
-- ============================================================
-- Setiap modul punya toggle sendiri. Beberapa modul boleh aktif
-- bersamaan, misalnya "Remote" + "Aktivitas Klik" untuk menangkap
-- remote sekaligus tombol GUI yang diklik.
--
-- Semua state dikumpulkan dalam satu tabel `sel` agar jumlah variabel
-- lokal tidak melewati batas 200 milik Luau.
local sel = { on = {} }

function sel.has(id)
	return sel.on[id] == true
end

function sel.list()
	local t = {}
	for _, mod in ipairs(MODULES) do
		if sel.on[mod.id] then t[#t + 1] = mod end
	end
	return t
end

function sel.names(sep)
	local t = {}
	for _, mod in ipairs(sel.list()) do t[#t + 1] = mod.label end
	return table.concat(t, sep or ", ")
end

sel.on[MODULES[1].id] = true
local activeModule = MODULES[1]


-- Reset seluruh penanda "hasil terakhir" supaya log pertama setelah Start
-- atau setelah pindah modul selalu tercetak, walaupun isinya kebetulan sama
-- dengan hasil sebelum Start.
local function resetModuleState()
	fullInvSignature = nil
	lastCoord = nil
	lastInfo = nil
	monsterLastSummary = nil
	guiEventCount = 0
	worldSpy.count = 0
end

-- ============================================================
-- Dropdown
-- ============================================================
local function refreshModuleButton()
	local list = sel.list()
	if #list == 0 then
		moduleBtn.Text = "Modul: (tidak ada dipilih)"
	elseif #list == 1 then
		moduleBtn.Text = "Modul: " .. list[1].label
	else
		moduleBtn.Text = string.format("Modul: %d dipilih", #list)
	end
end

local function openDrop()
	dropOpen = true
	-- Tinggi = (jumlah baris x 30) + padding antar baris + padding atas/bawah.
	-- Baris 30px, gap 2px, padding 4px atas + 4px bawah.
	local count = #MODULES
	local height = count * 30 + (count - 1) * 2 + 8
	dropList.Size = UDim2.new(1, 0, 0, height)
	dropList.Visible = true
	dropBlocker.Visible = true
end

-- Buat baris pilihan.
-- Dibungkus fungsi agar variabel lokal di dalamnya (row, lbl, check,
-- paintRow) dilepas setelah selesai. Tanpa ini jumlah lokal melewati
-- batas 200 milik Luau.
local function buildModuleRows()
	for i, mod in ipairs(MODULES) do
		local row = new("TextButton", {
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 30),
			BackgroundColor3 = C.ink,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 21,
			Parent = dropList,
		}, { corner(4), pad(0, 8, 0, 8) })

		local lbl = new("TextLabel", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = mod.label,
			Font = BODY,
			TextSize = 14,
			TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 21,
			Parent = row,
		})

		row.MouseEnter:Connect(function()
			row.BackgroundColor3 = C.raised
		end)
		row.MouseLeave:Connect(function()
			row.BackgroundColor3 = C.ink
		end)

		-- Penanda centang di kanan baris
		local check = new("TextLabel", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(20, 20),
			BackgroundTransparency = 1,
			Text = "",
			Font = BODY,
			TextSize = 15,
			TextColor3 = C.copper,
			ZIndex = 21,
			Parent = row,
		})

		local function paintRow()
			if sel.has(mod.id) then
				check.Text = "OK"
				lbl.TextColor3 = C.copper
			else
				check.Text = ""
				lbl.TextColor3 = C.muted
			end
		end
		paintRow()

		-- Klik = nyalakan/matikan modul ini. TIDAK menutup daftar, supaya
		-- beberapa modul bisa dipilih sekaligus.
		row.Activated:Connect(function()
			if sel.has(mod.id) then
				sel.on[mod.id] = nil
				if mod.stop then pcall(mod.stop) end
				addLog("Matikan: " .. mod.label, "warn")
			else
				sel.on[mod.id] = true
				-- Bila panel sedang running, langsung jalankan modul baru.
				if state == "running" and mod.start then
					pcall(mod.start)
				end
				addLog("Nyalakan: " .. mod.label, "ok")
			end
			paintRow()
			refreshModuleButton()
			applyHoverLayout(sel.has("hover"), sel.has("forge"))
		end)
	end
end
buildModuleRows()

moduleBtn.Activated:Connect(function()
	if dropOpen then closeDrop() else openDrop() end
end)

-- ============================================================
-- Loop pemindaian
-- ============================================================
local SCAN_INTERVAL = 1
local scanToken = 0

local function runScanOnce()
	for _, mod in ipairs(sel.list()) do
		if mod.scan then
			local ok, err = pcall(mod.scan)
			if not ok then
				addLog("Scan error (" .. mod.label .. "): " .. tostring(err), "err")
			end
		end
	end
end

local function startScanLoop(token)
	task.spawn(function()
		while state ~= "stopped" and scanToken == token do
			if state == "running" then
				runScanOnce()
			end
			-- Interval = yang terkecil di antara modul aktif, supaya modul
			-- yang butuh rapat (hover 0.1) tidak tertahan modul lain.
			local iv = SCAN_INTERVAL
			for _, mod in ipairs(sel.list()) do
				local miv = mod.interval
				if mod.getInterval then
					local okIv, v = pcall(mod.getInterval)
					if okIv and type(v) == "number" and v > 0 then miv = v end
				end
				if type(miv) == "number" and miv > 0 and miv < iv then
					iv = miv
				end
			end
			task.wait(iv)
		end
	end)
end

-- ============================================================
-- Sambungkan ke tombol panel
-- ============================================================
-- Beri tahu hook remote kapan harus merekam. Hook tetap terpasang selama
-- modul remote dipilih, tetapi hanya mencatat saat state running.
onStateChanged = function(newState)
	if remoteHook then
		remoteCapturing = (newState == "running")
	end
end

Callbacks.onStart = function()
	scanToken = scanToken + 1
	local token = scanToken

	resetModuleState()

	if #sel.list() == 0 then
		addLog("Tidak ada modul dipilih. Buka daftar modul lalu pilih minimal satu.", "err")
		return
	end

	addLog("Mulai: " .. sel.names(" + "), "ok")

	for _, mod in ipairs(sel.list()) do
		if mod.start then pcall(mod.start) end
	end

	startScanLoop(token)
end

Callbacks.onPause = function()
	for _, mod in ipairs(sel.list()) do
		if mod.pause then pcall(mod.pause) end
	end
	addLog("Dijeda: " .. sel.names(" + "), "warn")
end

Callbacks.onResume = function()
	-- start() bersifat idempotent (hook remote tidak dipasang dua kali),
	-- jadi aman dipanggil lagi saat panel sedang paused.
	for _, mod in ipairs(sel.list()) do
		if mod.start then pcall(mod.start) end
	end
	addLog("Dilanjutkan: " .. sel.names(" + "), "ok")
end

Callbacks.onStop = function()
	scanToken = scanToken + 1

	for _, mod in ipairs(sel.list()) do
		if mod.stop then pcall(mod.stop) end
	end

	addLog("Dihentikan: " .. sel.names(" + "), "warn")
end

-- Nilai awal
refreshModuleButton()
applyHoverLayout(sel.has("hover"), sel.has("forge"))

-- ============================================================
-- Log startup: bukti bahwa seluruh script selesai dieksekusi
-- ============================================================
addLog("Script siap. Pilih modul (boleh lebih dari satu) lalu klik Start.", "ok")
addLog("Log ini juga dicetak ke console eksekutor dan F9.", "info")
addLog("Modul aktif: " .. sel.names(", "), "info")

-- Hook untuk eksekusi ulang: script baru memanggil ini sebelum mengganti
-- UI, sehingga loop lama berhenti dan hook __namecall dilepas dengan rapi.
_G.__OrvixScanLogStop = function()
	scanToken = scanToken + 1
	-- Lepas constraint modul yang sedang aktif (mis. Hover), supaya
	-- eksekusi ulang tidak meninggalkan karakter melayang.
	for _, mod in ipairs(sel.list()) do
		if mod.stop then pcall(mod.stop) end
	end
	setState("stopped")
	if remoteHook then stopRemoteHook() end
end

print("[SCANLOG] === SIAP ===")
print("[SCANLOG] Modul: " .. sel.names(", "))
print("[SCANLOG] Klik Start untuk memulai scan.")

return api

