-- GameClient : interface, effets, musique, pièces visuelles, météores, panneau admin.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local HitChest = Remotes:WaitForChild("HitChest")
local HitMeteor = Remotes:WaitForChild("HitMeteor")
local Collect = Remotes:WaitForChild("Collect")
local SpawnCoins = Remotes:WaitForChild("SpawnCoins")
local SpawnMeteor = Remotes:WaitForChild("SpawnMeteor")
local DataSync = Remotes:WaitForChild("DataSync")
local ChestFx = Remotes:WaitForChild("ChestFx")
local Notify = Remotes:WaitForChild("Notify")
local Action = Remotes:WaitForChild("Action")

local World = workspace:WaitForChild("Monde")

-- Attend que le serveur nous attribue une parcelle
local plotName = player:GetAttribute("Plot")
while not plotName do
	player:GetAttributeChangedSignal("Plot"):Wait()
	plotName = player:GetAttribute("Plot")
end
local Plot = World:WaitForChild("Parcelles"):WaitForChild(plotName) :: Model
local Chest = Plot:WaitForChild("Coffre") :: Model
local Boards = Plot:WaitForChild("Panneaux")
local Altar = Plot:WaitForChild("AutelRunes")

local Col = Config.Colors
local FONT = Enum.Font.FredokaOne
local fmt = Config.Format
local GREY = Color3.fromRGB(105, 108, 135)

---------------------------------------------------------------------
-- État local
---------------------------------------------------------------------
local data: any = nil
local chestInfo = { HP = 100, MaxHP = 100, OnGround = 0, ServerTime = os.time() }
local timeOffset = 0
local settings = { Sound = true, Music = true, DamageNumbers = true, Particles = true }
local listeners: { () -> () } = {}
local coins: { [string]: any } = {}

local function onData(fn: () -> ())
	table.insert(listeners, fn)
end

local function serverNow(): number
	return os.time() + timeOffset
end

---------------------------------------------------------------------
-- Outils d'interface
---------------------------------------------------------------------
local function new(class: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(class)
	if props then
		for k, v in props do
			if k ~= "Parent" then
				(inst :: any)[k] = v
			end
		end
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	if props and props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function corner(r: number?): UICorner
	return new("UICorner", { CornerRadius = UDim.new(r or 0.2, 0) })
end

local function borderStroke(thick: number?, color: Color3?): UIStroke
	return new("UIStroke", { Thickness = thick or 3, Color = color or Color3.new(0, 0, 0), ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function gradient(top: Color3, bottom: Color3, rot: number?): UIGradient
	return new("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = rot or 90 })
end

local function label(text: string, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		Font = FONT,
		Text = text,
		TextScaled = true,
		TextColor3 = Color3.new(1, 1, 1),
		Size = UDim2.fromScale(1, 1),
	}, { new("UIStroke", { Thickness = 2.5, Color = Color3.fromRGB(20, 15, 40) }) })
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end

local function darker(c: Color3, f: number): Color3
	return Color3.new(c.R * f, c.G * f, c.B * f)
end

local function lighter(c: Color3, f: number): Color3
	return c:Lerp(Color3.new(1, 1, 1), f)
end

-- Sons (doux, avec une petite variation de hauteur)
local sounds: { [string]: Sound } = {}
local soundCfg = Config.Sounds :: any
for name, cfg in soundCfg do
	sounds[name] = new("Sound", { SoundId = cfg.Id, Volume = cfg.Volume, Parent = SoundService })
end
local function play(name: string, pitchMult: number?)
	if not settings.Sound then
		return
	end
	local s = sounds[name]
	if s then
		local c = s:Clone()
		c.PlaybackSpeed = (soundCfg[name].Pitch or 1) * (pitchMult or 1) * (0.95 + math.random() * 0.1)
		c.Parent = SoundService
		c:Play()
		task.delay(3, function()
			c:Destroy()
		end)
	end
end

-- Gros bouton rebondissant
local function button(text: string, color: Color3, props: { [string]: any }?, onClick: (() -> ())?): (any, TextLabel)
	local b = new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Text = "",
		Size = UDim2.fromScale(1, 1),
	}, {
		corner(0.3),
		borderStroke(3, darker(color, 0.45)),
		gradient(lighter(color, 0.25), color),
	})
	local txt = label(text, { Name = "Label", Size = UDim2.fromScale(0.88, 0.66), Position = UDim2.fromScale(0.06, 0.17), Parent = b })
	local scale = new("UIScale", { Parent = b })
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.05 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back), { Scale = 1.03 }):Play()
	end)
	b.Activated:Connect(function()
		play("UI")
		if onClick then
			onClick()
		end
	end)
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	return b, txt
end

local function setButtonColor(b: Instance, color: Color3)
	local g = b:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(lighter(color, 0.25), color)
	end
	local s = b:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = darker(color, 0.45)
	end
end

-- Vrai hexagone dessiné avec 3 rectangles tournés (0°, 60°, 120°)
local function hexagon(parent: Instance, center: Vector2, radius: number, z: number)
	local holder = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(center.X, center.Y),
		Size = UDim2.fromOffset(radius * 2, radius * 2),
		BackgroundTransparency = 1,
		ZIndex = z,
		Parent = parent,
	})
	local border, fill = {}, {}
	local function rects(r: number, list: { Frame }, zi: number)
		for i, rot in { 0, 60, 120 } do
			list[i] = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(math.sqrt(3) * r, r),
				Rotation = rot,
				BorderSizePixel = 0,
				BackgroundColor3 = Color3.new(1, 1, 1),
				ZIndex = zi,
				Parent = holder,
			}, { new("UIGradient", { Rotation = 90 - rot }) })
		end
	end
	rects(radius, border, z)
	rects(radius - 6, fill, z + 1)
	local function setColors(fillColor: Color3, borderColor: Color3)
		for _, f in fill do
			(f:FindFirstChildOfClass("UIGradient") :: UIGradient).Color = ColorSequence.new(lighter(fillColor, 0.3), fillColor)
		end
		for _, f in border do
			(f:FindFirstChildOfClass("UIGradient") :: UIGradient).Color = ColorSequence.new(borderColor)
		end
	end
	return holder, setColors
end

---------------------------------------------------------------------
-- Écran principal
---------------------------------------------------------------------
local screen = new("ScreenGui", {
	Name = "CoffreInfiniHUD",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = playerGui,
})
local uiScale = new("UIScale", { Parent = screen })
local function updateScale()
	local vp = camera.ViewportSize
	uiScale.Scale = math.clamp(math.min(vp.Y / 1000, vp.X / 1500), 0.45, 1.2)
end
updateScale()
camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)

-- Barre du haut
local topBar = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 10),
	Size = UDim2.fromOffset(560, 54),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.5), borderStroke(4, Color3.fromRGB(110, 40, 10)), gradient(Color3.fromRGB(80, 40, 28), Color3.fromRGB(45, 22, 16)) })
local topFill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = topBar }, {
	corner(0.5),
	gradient(lighter(Col.Orange, 0.35), Col.OrangeDark),
})
new("Frame", {
	Size = UDim2.new(1, -24, 0.3, 0),
	Position = UDim2.new(0, 12, 0.08, 0),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BackgroundTransparency = 0.82,
	ZIndex = 2,
	Parent = topBar,
}, { corner(1) })
local topText = label("0/5k Pièces", { Size = UDim2.fromScale(0.94, 0.78), Position = UDim2.fromScale(0.03, 0.11), ZIndex = 3, Parent = topBar })
local topSub = label("Progression vers le prestige 1", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 68),
	Size = UDim2.fromOffset(500, 26),
	Parent = screen,
})

-- Bandeau événement
local eventBanner = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 98),
	Size = UDim2.fromOffset(420, 34),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.5), borderStroke(3, Color3.fromRGB(30, 20, 50)), gradient(Col.Purple, Col.PurpleDark) })
local eventText = label("", { Size = UDim2.fromScale(0.94, 0.72), Position = UDim2.fromScale(0.03, 0.14), Parent = eventBanner })
local boostText = label("", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 142),
	Size = UDim2.fromOffset(400, 24),
	TextColor3 = Col.Gold,
	Visible = false,
	Parent = screen,
})

-- Compteur de pièces (droite)
local coinPill = new("Frame", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -12, 0.34, 0),
	Size = UDim2.fromOffset(260, 60),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.5), borderStroke(4, Col.GoldDark), gradient(Color3.fromRGB(255, 238, 120), Col.Gold) })
local coinIcon = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.02, 0.5),
	Size = UDim2.fromOffset(78, 78),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = coinPill,
}, { corner(1), borderStroke(5, Col.GoldDark), gradient(Color3.fromRGB(255, 248, 160), Color3.fromRGB(255, 185, 0)) })
new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.62, 0.62),
	BackgroundColor3 = Color3.fromRGB(255, 205, 30),
	Parent = coinIcon,
}, { corner(1), borderStroke(3, Color3.fromRGB(230, 160, 0)) })
local coinText = label("0", { Size = UDim2.fromScale(0.66, 0.74), Position = UDim2.fromScale(0.3, 0.13), TextXAlignment = Enum.TextXAlignment.Right, Parent = coinPill })
local coinScale = new("UIScale", { Parent = coinPill })
local perSecText = label("+0/s", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0.34, 34),
	Size = UDim2.fromOffset(220, 28),
	TextXAlignment = Enum.TextXAlignment.Right,
	TextColor3 = Color3.fromRGB(190, 255, 170),
	Parent = screen,
})
local ticketText = label("🎟️ 0", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0.34, 64),
	Size = UDim2.fromOffset(160, 30),
	TextXAlignment = Enum.TextXAlignment.Right,
	Parent = screen,
})
local multText = label("x1", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0.34, 96),
	Size = UDim2.fromOffset(240, 26),
	TextXAlignment = Enum.TextXAlignment.Right,
	TextColor3 = Color3.fromRGB(255, 200, 120),
	Parent = screen,
})
local gainLbl = label("", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -24, 0.34, -56),
	Size = UDim2.fromOffset(240, 40),
	TextColor3 = Col.Gold,
	TextTransparency = 1,
	Parent = screen,
})

---------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------
local toastHolder = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 172),
	Size = UDim2.fromOffset(640, 300),
	BackgroundTransparency = 1,
	ZIndex = 50,
	Parent = screen,
}, { new("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center }) })

local function toast(text: string, color: Color3?)
	local c = color or Col.Purple
	local f = new("Frame", {
		Size = UDim2.fromOffset(600, 46),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 50,
		Parent = toastHolder,
	}, { corner(0.45), borderStroke(3, darker(c, 0.45)), gradient(lighter(c, 0.2), c) })
	label(text, { Size = UDim2.fromScale(0.94, 0.66), Position = UDim2.fromScale(0.03, 0.17), ZIndex = 51, Parent = f })
	local sc = new("UIScale", { Scale = 0.3, Parent = f })
	TweenService:Create(sc, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(3.2, function()
		TweenService:Create(sc, TweenInfo.new(0.25), { Scale = 0 }):Play()
		task.wait(0.3)
		f:Destroy()
	end)
end

Notify.OnClientEvent:Connect(function(text: string, kind: string)
	local c = if kind == "prestige" then Col.Orange elseif kind == "reward" then Col.GreenDark elseif kind == "event" then Col.Pink else Col.Purple
	toast(text, c)
	play("Buy")
end)

local function act(name: string, ...: any): (boolean, any)
	local args = table.pack(...)
	local ok, res, extra = pcall(function()
		return Action:InvokeServer(name, table.unpack(args, 1, args.n))
	end)
	if not ok then
		return false, nil
	end
	if not res and type(extra) == "string" then
		toast(extra, Col.Red)
	end
	return res, extra
end

---------------------------------------------------------------------
-- Fenêtres
---------------------------------------------------------------------
local panels: { [string]: Frame } = {}
local openPanel: string? = nil

local function makePanel(name: string, title: string, color: Color3, size: Vector2?): (Frame, Frame)
	local sz = size or Vector2.new(860, 580)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.53),
		Size = UDim2.fromOffset(sz.X, sz.Y),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Visible = false,
		ZIndex = 10,
		Parent = screen,
	}, { corner(0.05), borderStroke(5, Color3.fromRGB(15, 15, 35)), gradient(Color3.fromRGB(48, 52, 104), Color3.fromRGB(26, 28, 62)) })
	new("UIScale", { Parent = frame })
	local header = new("Frame", {
		Size = UDim2.new(1, 0, 0, 84),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 11,
		Parent = frame,
	}, { corner(0.35), gradient(lighter(color, 0.3), color) })
	label(title, { Size = UDim2.new(0.7, 0, 0.7, 0), Position = UDim2.fromScale(0.035, 0.15), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12, Parent = header })
	local close = button("X", Col.Red, { Size = UDim2.fromOffset(58, 58), Position = UDim2.new(1, -72, 0, 13), ZIndex = 12, Parent = header })
	close.Label.ZIndex = 13
	close.Activated:Connect(function()
		frame.Visible = false
		openPanel = nil
	end)
	local body = new("Frame", {
		Name = "Body",
		Position = UDim2.new(0, 24, 0, 100),
		Size = UDim2.new(1, -48, 1, -118),
		BackgroundTransparency = 1,
		ZIndex = 11,
		Parent = frame,
	})
	panels[name] = frame
	return frame, body
end

local function togglePanel(name: string)
	for n, f in panels do
		if n ~= name then
			f.Visible = false
		end
	end
	local f = panels[name]
	if not f then
		return
	end
	if f.Visible then
		f.Visible = false
		openPanel = nil
		return
	end
	f.Visible = true
	openPanel = name
	local sc = f:FindFirstChildOfClass("UIScale") :: UIScale
	sc.Scale = 0.6
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

---------------------------------------------------------------------
-- Menu de gauche (carrés colorés : icône + nom + touche)
---------------------------------------------------------------------
local menu = new("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 14, 0.52, 0),
	Size = UDim2.fromOffset(200, 440),
	BackgroundTransparency = 1,
	Parent = screen,
}, { new("UIGridLayout", { CellSize = UDim2.fromOffset(94, 94), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })

local isAdmin = player:GetAttribute("IsAdmin") == true
local menuItems = {
	{ Panel = "Boutique", Icon = "🛒", Name = "Boutique", Key = Enum.KeyCode.P, Color = Col.Orange },
	{ Panel = "Talents", Icon = "🌳", Name = "Talents", Key = Enum.KeyCode.T, Color = Col.Green },
	{ Panel = "Runes", Icon = "🔮", Name = "Runes", Key = Enum.KeyCode.R, Color = Col.Purple },
	{ Panel = "Quetes", Icon = "📜", Name = "Quêtes", Key = Enum.KeyCode.Q, Color = Col.Gold },
	{ Panel = "Stats", Icon = "📊", Name = "Stats", Key = Enum.KeyCode.F, Color = Col.Blue },
	{ Panel = "Parametres", Icon = "⚙️", Name = "Réglages", Key = Enum.KeyCode.Z, Color = Color3.fromRGB(110, 120, 160) },
	{ Panel = "Admin", Icon = "🛡️", Name = "Admin", Key = Enum.KeyCode.K, Color = Col.Red, AdminOnly = true },
}
local keyMap: { [Enum.KeyCode]: string } = {}
local menuBadges: { [string]: Frame } = {}

for i, item in menuItems do
	if item.AdminOnly and not isAdmin then
		continue
	end
	local b = button("", item.Color, { LayoutOrder = i, Parent = menu }, function()
		togglePanel(item.Panel)
	end)
	b.Label:Destroy()
	label(item.Icon, { Size = UDim2.fromScale(0.56, 0.5), Position = UDim2.fromScale(0.22, 0.08), Parent = b })
	label(item.Name, { Size = UDim2.fromScale(0.94, 0.26), Position = UDim2.fromScale(0.03, 0.64), Parent = b })
	label("[" .. item.Key.Name .. "]", { Size = UDim2.fromOffset(34, 22), Position = UDim2.new(1, -30, 0, -6), TextColor3 = Col.Gold, Parent = b })
	local badge = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		Position = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Col.Red,
		Visible = false,
		Parent = b,
	}, { corner(1), borderStroke(2, Color3.new(1, 1, 1)) })
	label("!", { Parent = badge })
	menuBadges[item.Panel] = badge
	keyMap[item.Key] = item.Panel
end

-- les badges "!" pulsent
task.spawn(function()
	local big = false
	while true do
		big = not big
		for _, badge in menuBadges do
			if badge.Visible then
				TweenService:Create(badge, TweenInfo.new(0.4), { Size = if big then UDim2.fromOffset(30, 30) else UDim2.fromOffset(24, 24) }):Play()
			end
		end
		task.wait(0.45)
	end
end)

local function setBadge(name: string, on: boolean)
	local b = menuBadges[name]
	if b then
		b.Visible = on
	end
end

---------------------------------------------------------------------
-- Carte de quête
---------------------------------------------------------------------
local questCard = new("TextButton", {
	AutoButtonColor = false,
	Text = "",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -40),
	Size = UDim2.fromOffset(560, 140),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.14), borderStroke(5, Color3.fromRGB(20, 30, 20)), gradient(Color3.fromRGB(150, 245, 230), Color3.fromRGB(215, 240, 160)) })
local questIcon = label("⬆️", { Size = UDim2.fromOffset(100, 100), Position = UDim2.fromOffset(18, 20), Parent = questCard })
local questTitle = label("Quête", { Size = UDim2.new(1, -170, 0, 44), Position = UDim2.fromOffset(140, 14), Parent = questCard })
local questBar = new("Frame", {
	Size = UDim2.new(1, -170, 0, 38),
	Position = UDim2.fromOffset(140, 70),
	BackgroundColor3 = Color3.fromRGB(30, 50, 40),
	Parent = questCard,
}, { corner(0.4), borderStroke(3, Color3.fromRGB(15, 25, 15)) })
local questFill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = questBar }, { corner(0.4), gradient(Color3.fromRGB(170, 255, 140), Col.Green) })
local questProg = label("0/0", { Size = UDim2.fromScale(1, 0.8), Position = UDim2.fromScale(0, 0.1), ZIndex = 2, Parent = questBar })
local questReward = label("Récompense : 1 ticket", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 1, 4),
	Size = UDim2.fromOffset(360, 26),
	TextColor3 = Col.Gold,
	Parent = questCard,
})
questCard.Activated:Connect(function()
	if act("ClaimQuest") then
		play("Buy", 1.2)
	end
end)

---------------------------------------------------------------------
-- BOUTIQUE
---------------------------------------------------------------------
do
	local _, body = makePanel("Boutique", "🛒 Boutique", Col.Red)
	local scroll = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 12,
		Parent = body,
	}, { new("UIListLayout", { Padding = UDim.new(0, 14), HorizontalAlignment = Enum.HorizontalAlignment.Center }), new("UIPadding", { PaddingTop = UDim.new(0, 6) }) })

	local vip = new("Frame", { Size = UDim2.new(1, -20, 0, 160), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 12, Parent = scroll }, {
		corner(0.12),
		borderStroke(4, Col.GoldDark),
		gradient(Color3.fromRGB(255, 225, 110), Color3.fromRGB(255, 165, 30)),
	})
	label("👑 VIP", { Size = UDim2.fromOffset(260, 60), Position = UDim2.fromOffset(24, 14), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = vip })
	label("x1.5 pièces • +20% chance des runes • pour toujours", { Size = UDim2.new(0.62, 0, 0, 30), Position = UDim2.fromOffset(24, 84), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = vip })
	local vipBtn = button("Acheter", Col.Green, { Size = UDim2.fromOffset(200, 68), Position = UDim2.new(1, -224, 0.5, -34), ZIndex = 13, Parent = vip }, function()
		act("BuyProduct", "Vip")
	end)
	vipBtn.Label.ZIndex = 14
	onData(function()
		vipBtn.Label.Text = if data.Vip then "Possédé ✔" elseif Config.Shop.VipGamepassId == 0 then "Bientôt" else "Acheter"
	end)

	local cardColors = { Col.Pink, Col.Gold, Col.Blue }
	for i, p in Config.Shop.Products do
		local c = cardColors[(i - 1) % #cardColors + 1]
		local card = new("Frame", { Size = UDim2.new(1, -20, 0, 116), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 12, Parent = scroll }, {
			corner(0.15),
			borderStroke(4, darker(c, 0.45)),
			gradient(lighter(c, 0.3), c),
		})
		label(p.Icon, { Size = UDim2.fromOffset(86, 86), Position = UDim2.fromOffset(16, 15), ZIndex = 13, Parent = card })
		label(p.Name, { Size = UDim2.new(0.5, 0, 0, 46), Position = UDim2.fromOffset(116, 14), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = card })
		label(p.Desc, { Size = UDim2.new(0.5, 0, 0, 28), Position = UDim2.fromOffset(116, 66), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = card })
		local b = button(if p.ProductId == 0 then "Bientôt" else ("R$ " .. p.Price), Col.Green, {
			Size = UDim2.fromOffset(180, 64),
			Position = UDim2.new(1, -200, 0.5, -32),
			ZIndex = 13,
			Parent = card,
		}, function()
			act("BuyProduct", p.Key)
		end)
		b.Label.ZIndex = 14
	end
end

---------------------------------------------------------------------
-- TALENTS : nid d'abeille + fiche détaillée
---------------------------------------------------------------------
do
	local _, body = makePanel("Talents", "🌳 Arbre de talents", Col.Green, Vector2.new(900, 600))
	local tree = new("Frame", {
		Size = UDim2.new(0, 540, 1, 0),
		BackgroundColor3 = Color3.fromRGB(18, 20, 46),
		BackgroundTransparency = 0.2,
		ClipsDescendants = true,
		ZIndex = 11,
		Parent = body,
	}, { corner(0.05) })
	local areaH = 482
	local center = Vector2.new(270, areaH / 2)
	local spacing = 56
	local R = 50
	local function hexPos(q: number, r: number): Vector2
		return center + Vector2.new(spacing * math.sqrt(3) * (q + r / 2), spacing * 1.5 * r)
	end

	for _, t in Config.Talents do
		if t.Requires then
			local p = Config.TalentById[t.Requires]
			local a, b = hexPos(t.Q, t.R), hexPos(p.Q, p.R)
			local mid, d = (a + b) / 2, b - a
			new("Frame", {
				Name = "Lien_" .. t.Id,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(mid.X, mid.Y),
				Size = UDim2.fromOffset(d.Magnitude, 14),
				Rotation = math.deg(math.atan2(d.Y, d.X)),
				BackgroundColor3 = Color3.fromRGB(70, 76, 130),
				BorderSizePixel = 0,
				ZIndex = 12,
				Parent = tree,
			}, { corner(1) })
		end
	end

	local info = new("Frame", {
		Position = UDim2.new(0, 556, 0, 0),
		Size = UDim2.new(1, -556, 1, 0),
		BackgroundColor3 = Color3.fromRGB(18, 20, 46),
		BackgroundTransparency = 0.2,
		ZIndex = 11,
		Parent = body,
	}, { corner(0.06) })
	local ticketsLbl = label("🎟️ 0", { Size = UDim2.new(0.9, 0, 0, 40), Position = UDim2.new(0.05, 0, 0, 10), TextColor3 = Col.Gold, ZIndex = 12, Parent = info })
	local _, setBigHex = hexagon(info, Vector2.new(148, 128), 62, 12)
	local bigIcon = label("🌳", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(148, 128), Size = UDim2.fromOffset(64, 64), ZIndex = 15, Parent = info })
	local nameLbl = label("Racines", { Size = UDim2.new(0.92, 0, 0, 38), Position = UDim2.new(0.04, 0, 0, 198), ZIndex = 12, Parent = info })
	local lvlLbl = label("0/1", { Size = UDim2.new(0.6, 0, 0, 28), Position = UDim2.new(0.2, 0, 0, 238), TextColor3 = Color3.fromRGB(200, 210, 255), ZIndex = 12, Parent = info })
	local descLbl = label("", {
		Size = UDim2.new(0.9, 0, 0, 60),
		Position = UDim2.new(0.05, 0, 0, 272),
		TextScaled = false,
		TextSize = 22,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(220, 225, 255),
		ZIndex = 12,
		Parent = info,
	})
	local effLbl = label("", { Size = UDim2.new(0.9, 0, 0, 30), Position = UDim2.new(0.05, 0, 0, 338), TextColor3 = Color3.fromRGB(150, 255, 160), ZIndex = 12, Parent = info })
	local buyBtn, buyTxt = button("Améliorer", Col.Green, { Size = UDim2.new(0.86, 0, 0, 64), Position = UDim2.new(0.07, 0, 1, -82), ZIndex = 12, Parent = info })
	buyTxt.ZIndex = 13

	local selected = "Root"
	local nodes = {}
	local refreshInfo: () -> ()

	for _, t in Config.Talents do
		local p = hexPos(t.Q, t.R)
		local holder, setColors = hexagon(tree, p, R, 13)
		local icon = label(t.Icon, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(40, 40), ZIndex = 16, Parent = holder })
		local lvl = label("0/1", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(60, 18), ZIndex = 16, Parent = holder })
		local cost = label("", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.fromOffset(64, 18), TextColor3 = Col.Gold, ZIndex = 16, Parent = holder })
		local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(0.86, 0.86), Position = UDim2.fromScale(0.07, 0.07), ZIndex = 17, Parent = holder })
		local sc = new("UIScale", { Parent = holder })
		hit.MouseEnter:Connect(function()
			TweenService:Create(sc, TweenInfo.new(0.12), { Scale = 1.08 }):Play()
		end)
		hit.MouseLeave:Connect(function()
			TweenService:Create(sc, TweenInfo.new(0.12), { Scale = if selected == t.Id then 1.05 else 1 }):Play()
		end)
		hit.Activated:Connect(function()
			selected = t.Id
			play("UI")
			sc.Scale = 0.9
			TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1.05 }):Play()
			refreshInfo()
		end)
		nodes[t.Id] = { Talent = t, SetColors = setColors, Icon = icon, Level = lvl, Cost = cost, Scale = sc }
	end

	local function state(t: any): (number, boolean, boolean)
		local l = data.Talents[t.Id] or 0
		local unlocked = t.Requires == nil or (data.Talents[t.Requires] or 0) > 0
		local canBuy = unlocked and l < t.Max and data.Tickets >= Config.TalentCost(t, l)
		return l, unlocked, canBuy
	end

	refreshInfo = function()
		if not data then
			return
		end
		local t = Config.TalentById[selected]
		local l, unlocked, canBuy = state(t)
		setBigHex(if unlocked then t.Color else GREY, Col.Gold)
		bigIcon.Text = if unlocked then t.Icon else "🔒"
		nameLbl.Text = t.Name
		lvlLbl.Text = "Niveau " .. l .. "/" .. t.Max
		descLbl.Text = if unlocked then t.Desc else ("🔒 Débloque d'abord : " .. Config.TalentById[t.Requires :: string].Name)
		if l >= t.Max then
			effLbl.Text = t.Effect(l)
			buyTxt.Text = "MAXIMUM"
			setButtonColor(buyBtn, GREY)
		else
			effLbl.Text = (if l > 0 then t.Effect(l) .. " → " else "") .. t.Effect(l + 1)
			buyTxt.Text = "Améliorer (🎟️ " .. Config.TalentCost(t, l) .. ")"
			setButtonColor(buyBtn, if canBuy then Col.Green else GREY)
		end
	end

	buyBtn.Activated:Connect(function()
		if act("BuyTalent", selected) then
			play("Buy", 1.1)
			local n = nodes[selected]
			n.Scale.Scale = 1.3
			TweenService:Create(n.Scale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1.05 }):Play()
		end
	end)

	onData(function()
		ticketsLbl.Text = "🎟️ " .. data.Tickets .. " tickets"
		local anyBuy = false
		for id, n in nodes do
			local t = n.Talent
			local l, unlocked, canBuy = state(t)
			n.Level.Text = l .. "/" .. t.Max
			n.Icon.Text = if unlocked then t.Icon else "❓"
			n.Cost.Text = if l >= t.Max then "MAX" else "🎟️" .. Config.TalentCost(t, l)
			local border = if id == selected then Color3.new(1, 1, 1)
				elseif l >= t.Max then Col.Gold
				elseif canBuy then Color3.fromRGB(140, 255, 140)
				else Color3.fromRGB(14, 14, 32)
			n.SetColors(if unlocked then (if l > 0 then t.Color else darker(t.Color, 0.55)) else GREY, border)
			if canBuy then
				anyBuy = true
			end
			local link = tree:FindFirstChild("Lien_" .. id) :: Frame?
			if link then
				link.BackgroundColor3 = if l > 0 then t.Color else Color3.fromRGB(70, 76, 130)
			end
		end
		setBadge("Talents", anyBuy)
		refreshInfo()
	end)
end

---------------------------------------------------------------------
-- RUNES : tirage, emplacements, inventaire, fusion
---------------------------------------------------------------------
local function runeInfo(key: string): any
	local rt, tier = Config.ParseRune(key)
	if not rt then
		return nil
	end
	return { Type = rt, Tier = tier, Rarity = Config.Rarities[tier], Text = rt.Format(rt.Values[tier]) }
end

local function runeCard(parent: Instance, key: string?, size: Vector2, z: number): Frame
	local info = key and runeInfo(key)
	local color = if info then info.Rarity.Color else Color3.fromRGB(55, 58, 95)
	local card = new("Frame", {
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = z,
		Parent = parent,
	}, { corner(0.14), borderStroke(4, darker(color, 0.45)), gradient(lighter(color, 0.25), darker(color, 0.7)) })
	if info then
		label(info.Type.Icon, { Size = UDim2.fromScale(0.5, 0.36), Position = UDim2.fromScale(0.25, 0.08), ZIndex = z + 1, Parent = card })
		label(info.Rarity.Name, { Size = UDim2.fromScale(0.9, 0.15), Position = UDim2.fromScale(0.05, 0.47), ZIndex = z + 1, Parent = card })
		label(info.Text, { Size = UDim2.fromScale(0.92, 0.14), Position = UDim2.fromScale(0.04, 0.64), TextColor3 = Color3.fromRGB(230, 255, 200), ZIndex = z + 1, Parent = card })
	else
		label("+", { Size = UDim2.fromScale(0.5, 0.5), Position = UDim2.fromScale(0.25, 0.2), TextColor3 = Color3.fromRGB(150, 155, 200), ZIndex = z + 1, Parent = card })
	end
	return card
end

do
	local _, body = makePanel("Runes", "🔮 Runes", Col.Purple, Vector2.new(940, 620))
	local left = new("Frame", { Size = UDim2.new(0, 300, 1, 0), BackgroundColor3 = Color3.fromRGB(18, 20, 46), BackgroundTransparency = 0.2, ZIndex = 11, Parent = body }, {
		corner(0.05),
	})
	local orb = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(150, 150),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 12,
		Parent = left,
	}, { corner(1), borderStroke(6, Color3.fromRGB(30, 20, 60)), gradient(Color3.fromRGB(140, 235, 255), Col.PurpleDark) })
	label("🔮", { Size = UDim2.fromScale(0.6, 0.6), Position = UDim2.fromScale(0.2, 0.2), ZIndex = 13, Parent = orb })
	local orbScale = new("UIScale", { Parent = orb })
	local luckLbl = label("Chance x1", { Size = UDim2.new(0.9, 0, 0, 26), Position = UDim2.new(0.05, 0, 0, 170), TextColor3 = Color3.fromRGB(150, 255, 200), ZIndex = 12, Parent = left })
	local roll1, roll1Txt = button("Tirer x1", Col.Green, { Size = UDim2.new(0.9, 0, 0, 54), Position = UDim2.new(0.05, 0, 0, 202), ZIndex = 12, Parent = left })
	local roll5, roll5Txt = button("Tirer x5", Col.Blue, { Size = UDim2.new(0.9, 0, 0, 54), Position = UDim2.new(0.05, 0, 0, 262), ZIndex = 12, Parent = left })
	local bestBtn, bestTxt = button("Équiper le meilleur", Col.Orange, { Size = UDim2.new(0.9, 0, 0, 44), Position = UDim2.new(0.05, 0, 0, 322), ZIndex = 12, Parent = left })
	roll1Txt.ZIndex = 13
	roll5Txt.ZIndex = 13
	bestTxt.ZIndex = 13
	local chances = new("Frame", { Size = UDim2.new(0.9, 0, 0, 120), Position = UDim2.new(0.05, 0, 0, 374), BackgroundTransparency = 1, ZIndex = 12, Parent = left }, {
		new("UIListLayout", { Padding = UDim.new(0, 2) }),
	})
	local chanceRows = {}
	for i, r in Config.Rarities do
		local row = new("Frame", { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, ZIndex = 12, Parent = chances })
		label(r.Name, { Size = UDim2.fromScale(0.6, 1), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = r.Color, ZIndex = 13, Parent = row })
		chanceRows[i] = label("", { Size = UDim2.fromScale(0.4, 1), Position = UDim2.fromScale(0.6, 0), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13, Parent = row })
	end

	local right = new("Frame", { Position = UDim2.new(0, 316, 0, 0), Size = UDim2.new(1, -316, 1, 0), BackgroundTransparency = 1, ZIndex = 11, Parent = body })
	local slotTitle = label("Runes équipées", { Size = UDim2.new(0.6, 0, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12, Parent = right })
	local bonusLbl = label("", { Size = UDim2.new(0.4, 0, 0, 28), Position = UDim2.fromScale(0.6, 0), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Col.Gold, ZIndex = 12, Parent = right })
	local slotRow = new("Frame", { Position = UDim2.new(0, 0, 0, 34), Size = UDim2.new(1, 0, 0, 120), BackgroundTransparency = 1, ZIndex = 12, Parent = right }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	label("Inventaire  (clic = équiper • 5 identiques = fusion)", {
		Size = UDim2.new(1, 0, 0, 24),
		Position = UDim2.new(0, 0, 0, 162),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(190, 195, 240),
		ZIndex = 12,
		Parent = right,
	})
	local inv = new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 192),
		Size = UDim2.new(1, 0, 1, -192),
		BackgroundColor3 = Color3.fromRGB(18, 20, 46),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 12,
		Parent = right,
	}, {
		corner(0.04),
		new("UIGridLayout", { CellSize = UDim2.fromOffset(110, 140), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
		new("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10) }),
	})
	local emptyLbl = label("Aucune rune… Tire ta première rune à gauche !", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 340),
		Size = UDim2.new(0.9, 0, 0, 30),
		TextColor3 = Color3.fromRGB(170, 175, 220),
		ZIndex = 14,
		Parent = right,
	})

	-- révélation des tirages
	local reveal = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 10, 25),
		BackgroundTransparency = 0.2,
		Visible = false,
		ZIndex = 40,
		Parent = body,
	}, { corner(0.04) })
	local revealRow = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.44), Size = UDim2.new(1, 0, 0, 200), BackgroundTransparency = 1, ZIndex = 41, Parent = reveal }, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 14),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local _, okTxt = button("Super !", Col.Green, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.78, 0), Size = UDim2.fromOffset(220, 60), ZIndex = 41, Parent = reveal }, function()
		reveal.Visible = false
	end)
	okTxt.ZIndex = 42

	local rolling = false
	local function doRoll(n: number)
		if rolling then
			return
		end
		rolling = true
		local ok, results = act("RollRune", n)
		if ok and type(results) == "table" then
			for i = 1, 10 do
				orbScale.Scale = 1 + (i % 2) * 0.08
				play("UI", 0.8 + i * 0.06)
				task.wait(0.05 + i * 0.006)
			end
			orbScale.Scale = 1
			for _, c in revealRow:GetChildren() do
				if c:IsA("GuiObject") then
					c:Destroy()
				end
			end
			reveal.Visible = true
			local bestTier = 1
			for i, key in results do
				local card = runeCard(revealRow, key, Vector2.new(140, 180), 42)
				card.LayoutOrder = i
				local sc = new("UIScale", { Scale = 0, Parent = card })
				task.delay(i * 0.18, function()
					TweenService:Create(sc, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Scale = 1 }):Play()
					play("Coin", 0.8 + i * 0.1)
				end)
				local info = runeInfo(key)
				if info and info.Tier > bestTier then
					bestTier = info.Tier
				end
			end
			if bestTier >= 4 then
				task.delay(#results * 0.18 + 0.2, function()
					toast("✨ Incroyable ! Rune " .. Config.Rarities[bestTier].Name .. " !", Config.Rarities[bestTier].Color)
				end)
			end
		end
		rolling = false
	end
	roll1.Activated:Connect(function()
		doRoll(1)
	end)
	roll5.Activated:Connect(function()
		doRoll(5)
	end)
	bestBtn.Activated:Connect(function()
		act("EquipBest")
	end)

	local lastSig = ""
	onData(function()
		local cost = Config.RuneRollCost(data.Prestige)
		roll1Txt.Text = "Tirer x1  (" .. fmt(cost) .. ")"
		roll5Txt.Text = "Tirer x5  (" .. fmt(cost * 5) .. ")"
		setButtonColor(roll1, if data.Coins >= cost then Col.Green else GREY)
		setButtonColor(roll5, if data.Coins >= cost * 5 then Col.Blue else GREY)
		luckLbl.Text = "🍀 Chance des runes x" .. string.format("%.2f", Config.RuneLuck(data))
		local w, total = Config.RarityWeights(data)
		for i in Config.Rarities do
			chanceRows[i].Text = string.format("%.2f%%", w[i] / total * 100)
		end
		local slots = Config.RuneSlots(data)
		slotTitle.Text = "Runes équipées (" .. #data.Equipped .. "/" .. slots .. ")"
		bonusLbl.Text = "Pièces x" .. string.format("%.2f", Config.RuneStat(data, "Coins"))

		-- on ne reconstruit les cartes que si quelque chose a changé
		local keys = {}
		for k, n in data.Runes do
			table.insert(keys, k .. "=" .. n)
		end
		table.sort(keys)
		local sig = table.concat(keys, ",") .. "|" .. table.concat(data.Equipped, ",") .. "|" .. slots
		if sig == lastSig then
			return
		end
		lastSig = sig

		for _, c in slotRow:GetChildren() do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		for i = 1, slots do
			local key = data.Equipped[i]
			local card = runeCard(slotRow, key, Vector2.new(96, 116), 13)
			card.LayoutOrder = i
			if key then
				local b = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 16, Parent = card })
				b.Activated:Connect(function()
					play("UI")
					act("UnequipSlot", i)
				end)
			end
		end

		for _, c in inv:GetChildren() do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		local sorted = {}
		for k, n in data.Runes do
			if n > 0 then
				table.insert(sorted, k)
			end
		end
		emptyLbl.Visible = #sorted == 0
		table.sort(sorted, function(a, b)
			local ia, ib = runeInfo(a), runeInfo(b)
			if not ia or not ib then
				return a < b
			end
			if ia.Tier ~= ib.Tier then
				return ia.Tier > ib.Tier
			end
			return a < b
		end)
		for i, key in sorted do
			local count = data.Runes[key]
			local card = runeCard(inv, key, Vector2.new(110, 140), 13)
			card.LayoutOrder = i
			label("x" .. count, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 4), Size = UDim2.fromOffset(44, 22), ZIndex = 15, Parent = card })
			local eq = 0
			for _, k in data.Equipped do
				if k == key then
					eq += 1
				end
			end
			if eq > 0 then
				label("✔", { Position = UDim2.fromOffset(6, 4), Size = UDim2.fromOffset(22, 22), TextColor3 = Col.Green, ZIndex = 15, Parent = card })
				local st = card:FindFirstChildOfClass("UIStroke") :: UIStroke
				st.Color = Col.Gold
				st.Thickness = 5
			end
			local b = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0.8, 0), ZIndex = 16, Parent = card })
			b.Activated:Connect(function()
				play("UI")
				act("EquipRune", key)
			end)
			local info = runeInfo(key)
			if info and count >= Config.RuneFuseAmount and info.Tier < #Config.Rarities then
				local _, ft = button("Fusion", Col.Pink, { Size = UDim2.new(0.86, 0, 0, 24), Position = UDim2.new(0.07, 0, 1, -28), ZIndex = 17, Parent = card }, function()
					if act("FuseRune", key) then
						play("Buy", 1.3)
					end
				end)
				ft.ZIndex = 18
			end
		end
	end)
end

---------------------------------------------------------------------
-- QUÊTES / STATS / RÉGLAGES
---------------------------------------------------------------------
do
	local _, body = makePanel("Quetes", "📜 Quêtes", Col.Gold)
	local list = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12, Parent = body }, { new("UIListLayout", { Padding = UDim.new(0, 10) }) })
	local rows = {}
	for i = 1, 5 do
		local row = new("Frame", { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 72), BackgroundColor3 = Col.NavyLight, ZIndex = 12, Parent = list }, {
			corner(0.3),
			borderStroke(3, Color3.fromRGB(15, 15, 35)),
		})
		local t = label("", { Size = UDim2.new(0.68, 0, 0.5, 0), Position = UDim2.fromScale(0.03, 0.25), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = row })
		local r = label("", { Size = UDim2.new(0.26, 0, 0.5, 0), Position = UDim2.fromScale(0.71, 0.25), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Col.Gold, ZIndex = 13, Parent = row })
		rows[i] = { Frame = row, Text = t, Reward = r }
	end
	onData(function()
		for i, row in rows do
			local q = Config.Quests[data.QuestIndex + i - 1]
			row.Frame.Visible = q ~= nil
			if q then
				local prog = math.min(data.Stats[q.Stat] or 0, q.Target)
				row.Text.Text = (if i == 1 then "▶ " else "") .. q.Text .. "  (" .. fmt(prog) .. "/" .. fmt(q.Target) .. ")"
				row.Reward.Text = "🎟️ " .. q.Tickets
				row.Frame.BackgroundColor3 = if i == 1 then Color3.fromRGB(70, 90, 160) else Col.NavyLight
			end
		end
	end)
end

do
	local _, body = makePanel("Stats", "📊 Statistiques", Col.Blue)
	local grid = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12, Parent = body }, {
		new("UIGridLayout", { CellSize = UDim2.new(0.5, -8, 0, 66), CellPadding = UDim2.fromOffset(12, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local stats = {
		{ "💰", "Pièces totales", function() return fmt(data.TotalCoins) end },
		{ "🪙", "Valeur d'une pièce", function() return fmt(Config.CoinValue(data, serverNow())) end },
		{ "✖️", "Multiplicateur", function() return "x" .. string.format("%.2f", Config.CoinMultiplier(data, serverNow())) end },
		{ "🍀", "Chance de jackpot", function() return string.format("%.1f%%", Config.JackpotChance(data) * 100) end },
		{ "💎", "Valeur jackpot", function() return "x" .. Config.JackpotMult(data) end },
		{ "⏳", "Délai des chutes", function() return string.format("%.2fs", Config.DropInterval(data)) end },
		{ "👊", "Dégâts par coup", function() return tostring(Config.Damage(data)) end },
		{ "🧲", "Portée de l'aimant", function() return math.floor(Config.MagnetRange(data)) .. " studs" end },
		{ "📦", "Pièces max au sol", function() return tostring(Config.CoinLimit(data)) end },
		{ "🎁", "Coffres ouverts", function() return fmt(data.Stats.ChestsOpened or 0) end },
	}
	local vals = {}
	for i, st in stats do
		local cell = new("Frame", { LayoutOrder = i, BackgroundColor3 = Col.NavyLight, ZIndex = 12, Parent = grid }, { corner(0.3) })
		label(st[1], { Size = UDim2.fromOffset(44, 44), Position = UDim2.fromOffset(10, 11), ZIndex = 13, Parent = cell })
		label(st[2], { Size = UDim2.new(0.5, 0, 0, 26), Position = UDim2.fromOffset(62, 20), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(190, 200, 240), ZIndex = 13, Parent = cell })
		vals[i] = label("", { Size = UDim2.new(0.34, 0, 0, 32), Position = UDim2.new(0.63, 0, 0, 17), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Col.Gold, ZIndex = 13, Parent = cell })
	end
	onData(function()
		if not panels.Stats.Visible then
			return
		end
		for i, st in stats do
			vals[i].Text = st[3]()
		end
	end)
	panels.Stats:GetPropertyChangedSignal("Visible"):Connect(function()
		if panels.Stats.Visible and data then
			for i, st in stats do
				vals[i].Text = st[3]()
			end
		end
	end)
end

local music = new("Sound", { Name = "MusiqueJazz", Volume = Config.MusicVolume, Looped = false, Parent = SoundService })
do
	local _, body = makePanel("Parametres", "⚙️ Réglages", Color3.fromRGB(110, 120, 160), Vector2.new(700, 500))
	local list = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12, Parent = body }, { new("UIListLayout", { Padding = UDim.new(0, 12) }) })
	local opts = {
		{ Key = "Music", Name = "🎷 Musique jazz" },
		{ Key = "Sound", Name = "🔊 Effets sonores" },
		{ Key = "DamageNumbers", Name = "💢 Chiffres de dégâts" },
		{ Key = "Particles", Name = "✨ Particules" },
	}
	for i, o in opts do
		local row = new("Frame", { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 76), BackgroundColor3 = Col.NavyLight, ZIndex = 12, Parent = list }, { corner(0.3) })
		label(o.Name, { Size = UDim2.new(0.6, 0, 0.5, 0), Position = UDim2.fromScale(0.04, 0.25), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = row })
		local b, txt
		b, txt = button("ON", Col.Green, { Size = UDim2.fromOffset(140, 56), Position = UDim2.new(1, -160, 0.5, -28), ZIndex = 13, Parent = row }, function()
			local s = settings :: any
			s[o.Key] = not s[o.Key]
			txt.Text = if s[o.Key] then "ON" else "OFF"
			setButtonColor(b, if s[o.Key] then Col.Green else Col.Red)
			if o.Key == "Music" then
				music.Volume = if s.Music then Config.MusicVolume else 0
			end
		end)
		txt.ZIndex = 14
	end
end

---------------------------------------------------------------------
-- PANNEAU ADMIN (visible seulement pour les admins)
---------------------------------------------------------------------
if isAdmin then
	local _, body = makePanel("Admin", "🛡️ Panneau admin", Col.Red, Vector2.new(900, 640))
	local function box(placeholder: string, x: number, w: number): TextBox
		return new("TextBox", {
			PlaceholderText = placeholder,
			Text = "",
			Font = FONT,
			TextSize = 22,
			TextColor3 = Color3.new(1, 1, 1),
			PlaceholderColor3 = Color3.fromRGB(150, 155, 200),
			BackgroundColor3 = Color3.fromRGB(18, 20, 46),
			ClearTextOnFocus = false,
			Position = UDim2.fromOffset(x, 0),
			Size = UDim2.fromOffset(w, 52),
			ZIndex = 12,
			Parent = body,
		}, { corner(0.3), borderStroke(3, Col.Purple) })
	end
	local targetBox = box("Joueur (vide = moi)", 0, 300)
	local valueBox = box("Valeur (ex : 1e6, 5, texte)", 316, 300)
	label("Écris une valeur puis clique sur une action.", {
		Position = UDim2.fromOffset(632, 12),
		Size = UDim2.fromOffset(210, 28),
		TextColor3 = Color3.fromRGB(190, 195, 240),
		ZIndex = 12,
		Parent = body,
	})
	local grid = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 68),
		Size = UDim2.new(1, 0, 1, -68),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 12,
		Parent = body,
	}, {
		new("UIGridLayout", { CellSize = UDim2.fromOffset(196, 56), CellPadding = UDim2.fromOffset(12, 12), SortOrder = Enum.SortOrder.LayoutOrder }),
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6) }),
	})
	local order = 0
	local function cmd(text: string, color: Color3, command: string, fixedValue: any?)
		order += 1
		local b, t = button(text, color, { ZIndex = 13, Parent = grid }, function()
			local v = if fixedValue ~= nil then fixedValue else valueBox.Text
			if act("Admin", command, targetBox.Text, v) then
				toast("✅ " .. text, Col.GreenDark)
			end
		end)
		b.LayoutOrder = order
		t.ZIndex = 14
	end
	cmd("💰 Donner pièces", Col.Gold, "Coins")
	cmd("🎟️ Donner tickets", Col.Pink, "Tickets")
	cmd("⬆️ Fixer prestige", Col.Orange, "Prestige")
	cmd("📈 Max améliorations", Col.Green, "MaxUpgrades")
	cmd("🌳 Max talents", Col.GreenDark, "MaxTalents")
	cmd("🔮 Runes mythiques", Col.Purple, "Mythic")
	cmd("🧪 Potion x2", Col.Blue, "Potion")
	cmd("☄️ Météore", Col.OrangeDark, "Meteor")
	cmd("📢 Annonce", Col.BlueDark, "Announce")
	cmd("🗑️ Reset données", Col.RedDark, "Reset")
	for _, e in Config.Events.List do
		cmd(e.Icon .. " " .. e.Name, e.Color, "Event", e.Id)
	end
	cmd("⏹️ Stop événement", GREY, "StopEvent", "")
end

---------------------------------------------------------------------
-- PANNEAUX 3D : améliorations ("Cliquez pour acheter")
---------------------------------------------------------------------
local function surface(boardName: string): SurfaceGui
	local part = Boards:WaitForChild(boardName):WaitForChild("Ecran") :: BasePart
	return new("SurfaceGui", {
		Name = boardName .. "Gui",
		Adornee = part,
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 40,
		LightInfluence = 0,
		Brightness = 1.3,
		MaxDistance = 200,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ResetOnSpawn = false,
		Parent = playerGui,
	})
end

local function buildUpgradeBoard(boardName: string, title: string)
	local gui = surface(boardName)
	label("🪙 " .. title .. " 🪙", { Size = UDim2.new(0.9, 0, 0.12, 0), Position = UDim2.fromScale(0.05, 0.03), TextColor3 = Col.Gold, Parent = gui })
	local holder = new("Frame", { Size = UDim2.fromScale(0.94, 0.76), Position = UDim2.fromScale(0.03, 0.21), BackgroundTransparency = 1, Parent = gui }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0.02, 0), HorizontalAlignment = Enum.HorizontalAlignment.Center }),
	})
	local cards = {}
	for _, u in Config.Upgrades do
		if u.Board == boardName then
			local card = new("Frame", { Size = UDim2.fromScale(0.31, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = holder }, {
				corner(0.08),
				borderStroke(5, Color3.fromRGB(80, 220, 255)),
				gradient(Color3.fromRGB(72, 76, 145), Color3.fromRGB(36, 38, 88)),
			})
			label(u.Name, { Size = UDim2.fromScale(0.92, 0.12), Position = UDim2.fromScale(0.04, 0.03), Parent = card })
			local lvl = label("0/" .. u.Max, { Size = UDim2.fromScale(0.5, 0.09), Position = UDim2.fromScale(0.25, 0.16), TextColor3 = Color3.fromRGB(200, 210, 255), Parent = card })
			label(u.Icon, { Size = UDim2.fromScale(0.5, 0.26), Position = UDim2.fromScale(0.25, 0.26), Parent = card })
			local val = label("", { Size = UDim2.fromScale(0.92, 0.1), Position = UDim2.fromScale(0.04, 0.54), Parent = card })
			local cost = label("", { Size = UDim2.fromScale(0.92, 0.1), Position = UDim2.fromScale(0.04, 0.65), TextColor3 = Col.Gold, Parent = card })
			local buy, buyTxt = button("Acheter", Col.Green, { Size = UDim2.fromScale(0.44, 0.16), Position = UDim2.fromScale(0.04, 0.8), Parent = card }, function()
				if act("BuyUpgrade", u.Id, "One") then
					play("Buy")
				end
			end)
			button("Maximum", Col.Blue, { Size = UDim2.fromScale(0.44, 0.16), Position = UDim2.fromScale(0.52, 0.8), Parent = card }, function()
				if act("BuyUpgrade", u.Id, "Max") then
					play("Buy", 0.9)
				end
			end)
			local hint = label("👆 Cliquez pour acheter", { AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromScale(1.1, 0.1), Position = UDim2.fromScale(0.5, -0.01), TextColor3 = Col.Gold, Visible = false, Parent = card })
			cards[u.Id] = { Level = lvl, Value = val, Cost = cost, Buy = buy, BuyTxt = buyTxt, Hint = hint, Upgrade = u, Stroke = card:FindFirstChildOfClass("UIStroke") }
		end
	end
	local t = 0
	RunService.RenderStepped:Connect(function(dt)
		t += dt
		for _, c in cards do
			if c.Hint.Visible then
				c.Hint.Position = UDim2.fromScale(0.5, -0.01 - math.abs(math.sin(t * 4)) * 0.03)
				c.Stroke.Color = Color3.fromRGB(80, 220, 255):Lerp(Col.Gold, (math.sin(t * 5) + 1) / 2)
			end
		end
	end)
	onData(function()
		for id, c in cards do
			local u = c.Upgrade
			local l = data.Upgrades[id] or 0
			c.Level.Text = l .. "/" .. u.Max
			if l >= u.Max then
				c.Value.Text = u.Format(u.Value(l))
				c.Cost.Text = "MAXIMUM"
				c.BuyTxt.Text = "MAX"
				setButtonColor(c.Buy, GREY)
				c.Hint.Visible = false
				c.Stroke.Color = Col.Gold
			else
				local cost = Config.UpgradeCost(u, l)
				c.Value.Text = u.Format(u.Value(l)) .. " → " .. u.Format(u.Value(l + 1))
				c.Cost.Text = fmt(cost) .. " pièces"
				c.BuyTxt.Text = "Acheter"
				local afford = data.Coins >= cost
				setButtonColor(c.Buy, if afford then Col.Green else GREY)
				c.Hint.Visible = afford
				if not afford then
					c.Stroke.Color = Color3.fromRGB(80, 220, 255)
				end
			end
		end
	end)
end

buildUpgradeBoard("Coffre", "Améliorations du coffre")
buildUpgradeBoard("Joueur", "Améliorations du joueur")

do
	local gui = surface("Prestige")
	label("⬆️ Prestige ⬆️", { Size = UDim2.fromScale(0.9, 0.14), Position = UDim2.fromScale(0.05, 0.03), TextColor3 = Col.Gold, Parent = gui })
	local cur = label("Prestige : 0", { Size = UDim2.fromScale(0.8, 0.1), Position = UDim2.fromScale(0.1, 0.18), Parent = gui })
	local box = new("Frame", { Size = UDim2.fromScale(0.9, 0.36), Position = UDim2.fromScale(0.05, 0.31), BackgroundColor3 = Color3.fromRGB(14, 15, 36), Parent = gui }, {
		corner(0.1),
		borderStroke(3, Col.Purple),
	})
	local nextTitle = label("Prestige 1", { Size = UDim2.fromScale(0.9, 0.22), Position = UDim2.fromScale(0.05, 0.05), Parent = box })
	local rewards = label("", { Size = UDim2.fromScale(0.9, 0.66), Position = UDim2.fromScale(0.05, 0.3), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(210, 215, 255), Parent = box })
	local bar = new("Frame", { Size = UDim2.fromScale(0.9, 0.08), Position = UDim2.fromScale(0.05, 0.7), BackgroundColor3 = Color3.fromRGB(14, 15, 36), Parent = gui }, {
		corner(0.5),
		borderStroke(3, Color3.new(0, 0, 0)),
	})
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = bar }, { corner(0.5), gradient(Color3.fromRGB(255, 200, 120), Col.Orange) })
	local barTxt = label("", { Size = UDim2.fromScale(1, 0.85), Position = UDim2.fromScale(0, 0.075), ZIndex = 2, Parent = bar })
	local confirmAt = 0
	local btn, btnTxt
	btn, btnTxt = button("Prestige", Col.Green, { Size = UDim2.fromScale(0.6, 0.12), Position = UDim2.fromScale(0.2, 0.83), Parent = gui }, function()
		if os.clock() - confirmAt > 3 then
			confirmAt = os.clock()
			btnTxt.Text = "Sûr ? Re-clique !"
			return
		end
		confirmAt = 0
		if act("Prestige") then
			play("Break", 0.7)
		end
	end)
	onData(function()
		local p = data.Prestige
		local cost = Config.PrestigeCost(p)
		cur.Text = "Prestige : " .. p
		nextTitle.Text = "Prestige " .. (p + 1)
		rewards.Text = "• x"
			.. Config.Prestige.MultPerPrestige
			.. " pièces (total x"
			.. string.format("%.2f", Config.PrestigeMult(p + 1))
			.. ")\n• +"
			.. (Config.PrestigeTickets(p) + Config.Talent(data, "TicketHunter"))
			.. " tickets de talent\n• +5 pièces max au sol\n⚠️ Remet pièces et améliorations à 0"
		local ratio = math.clamp(data.Coins / cost, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		barTxt.Text = fmt(data.Coins) .. " / " .. fmt(cost)
		if os.clock() - confirmAt > 3 then
			btnTxt.Text = "Prestige (" .. fmt(cost) .. ")"
		end
		setButtonColor(btn, if ratio >= 1 then Col.Green else GREY)
	end)
end

---------------------------------------------------------------------
-- Barre de vie du coffre
---------------------------------------------------------------------
local hpGui = new("BillboardGui", {
	Name = "CoffreHP",
	Adornee = Chest.PrimaryPart,
	Size = UDim2.fromOffset(300, 110),
	StudsOffset = Vector3.new(0, 11, 0),
	MaxDistance = 160,
	ResetOnSpawn = false,
	Parent = playerGui,
})
local groundLbl = label("0 pièces au sol", { Size = UDim2.new(1, 0, 0, 32), TextColor3 = Col.Gold, Parent = hpGui })
local hpBar = new("Frame", { Position = UDim2.fromOffset(20, 40), Size = UDim2.new(1, -40, 0, 50), BackgroundColor3 = Color3.fromRGB(70, 15, 20), Parent = hpGui }, {
	corner(0.4),
	borderStroke(4, Color3.fromRGB(30, 5, 10)),
})
local hpFill = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = hpBar }, { corner(0.4), gradient(Color3.fromRGB(255, 120, 100), Col.RedDark) })
local hpTxt = label("100/100", { Size = UDim2.fromScale(1, 0.8), Position = UDim2.fromScale(0, 0.1), ZIndex = 2, Parent = hpBar })

local function refreshHP()
	local r = math.clamp(chestInfo.HP / chestInfo.MaxHP, 0, 1)
	TweenService:Create(hpFill, TweenInfo.new(0.12), { Size = UDim2.fromScale(r, 1) }):Play()
	hpTxt.Text = math.max(0, math.floor(chestInfo.HP)) .. "/" .. chestInfo.MaxHP
	if data then
		groundLbl.Text = chestInfo.OnGround .. "/" .. Config.CoinLimit(data) .. " pièces au sol"
	end
end

---------------------------------------------------------------------
-- HUD : mise à jour
---------------------------------------------------------------------
local displayedCoins = 0
local gains: { { number } } = {}

onData(function()
	local p = data.Prestige
	local cost = Config.PrestigeCost(p)
	local ratio = math.clamp(data.Coins / cost, 0, 1)
	TweenService:Create(topFill, TweenInfo.new(0.2), { Size = UDim2.fromScale(math.max(ratio, 0.05), 1) }):Play()
	topText.Text = fmt(data.Coins) .. "/" .. fmt(cost) .. " Pièces"
	topSub.Text = if ratio >= 1 then "✨ Prestige " .. (p + 1) .. " disponible !" else "Progression vers le prestige " .. (p + 1)
	ticketText.Text = "🎟️ " .. data.Tickets
	multText.Text = "✖️ x" .. string.format("%.2f", Config.CoinMultiplier(data, serverNow())) .. " pièces"

	local q = Config.Quests[data.QuestIndex]
	if q then
		questCard.Visible = true
		local prog = math.min(data.Stats[q.Stat] or 0, q.Target)
		questTitle.Text = q.Text
		questProg.Text = fmt(prog) .. "/" .. fmt(q.Target)
		questFill.Size = UDim2.fromScale(math.max(prog / q.Target, 0.03), 1)
		local done = prog >= q.Target
		questReward.Text = if done then "✅ Clique pour réclamer " .. q.Tickets .. " tickets !" else "Récompense : " .. q.Tickets .. " tickets"
		questIcon.Text = if done then "🎁" else "⬆️"
		setBadge("Quetes", done)
	else
		questCard.Visible = false
		setBadge("Quetes", false)
	end
	refreshHP()
end)

local function fireListeners()
	for _, fn in listeners do
		local ok, err = pcall(fn)
		if not ok then
			warn("[CoffreInfini] UI :", err)
		end
	end
end

DataSync.OnClientEvent:Connect(function(newData, info)
	local first = data == nil
	if data and newData.Prestige ~= data.Prestige then
		for id, c in coins do
			c.Part:Destroy()
			coins[id] = nil
		end
	end
	data = newData
	chestInfo = info
	timeOffset = info.ServerTime - os.time()
	if first then
		displayedCoins = data.Coins
	end
	fireListeners()
end)

-- Événement serveur (attributs sur le dossier Remotes)
local function refreshEvent()
	local id = Remotes:GetAttribute("EventId")
	local eventId = if id and id ~= "" then id else nil
	if eventId ~= Config.CurrentEvent then
		Config.CurrentEvent = eventId
		if data then
			fireListeners()
		end
	end
end
Remotes:GetAttributeChangedSignal("EventId"):Connect(refreshEvent)
refreshEvent()

RunService.RenderStepped:Connect(function(dt)
	if not data then
		return
	end
	local target = data.Coins
	displayedCoins += (target - displayedCoins) * math.min(1, dt * 10)
	if displayedCoins ~= displayedCoins or math.abs(displayedCoins) == math.huge or math.abs(target - displayedCoins) < math.max(1, math.abs(target) * 1e-6) then
		displayedCoins = target
	end
	coinText.Text = fmt(displayedCoins)
	local now = serverNow()
	local left = data.PotionUntil - now
	boostText.Visible = left > 0
	if left > 0 then
		boostText.Text = "🧪 x2 Pièces " .. Config.FormatTime(left)
	end
	local g = eventBanner:FindFirstChildOfClass("UIGradient") :: UIGradient
	local ev = Config.CurrentEvent and Config.EventById[Config.CurrentEvent]
	if ev then
		local ends = Remotes:GetAttribute("EventEnds") or now
		eventText.Text = ev.Icon .. " " .. ev.Name .. " : " .. ev.Desc .. "  ⏱ " .. Config.FormatTime(ends - now)
		eventBanner.Size = UDim2.fromOffset(760, 42)
		g.Color = ColorSequence.new(lighter(ev.Color, 0.2), darker(ev.Color, 0.65))
		g.Rotation = 90 + math.sin(os.clock() * 2) * 20
	else
		local nextAt = Remotes:GetAttribute("NextEvent") or now
		eventText.Text = "🎉 Prochain événement dans " .. Config.FormatTime(nextAt - now)
		eventBanner.Size = UDim2.fromOffset(420, 34)
		g.Color = ColorSequence.new(Color3.fromRGB(80, 68, 140), Color3.fromRGB(40, 34, 80))
		g.Rotation = 90
	end
end)

---------------------------------------------------------------------
-- Musique jazz (liste de lecture aléatoire)
---------------------------------------------------------------------
task.spawn(function()
	local list = table.clone(Config.Music)
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
	local idx = 0
	local failures = 0
	while #list > 0 do
		idx = idx % #list + 1
		music.SoundId = list[idx]
		pcall(function()
			ContentProvider:PreloadAsync({ music })
		end)
		local t0 = os.clock()
		while not music.IsLoaded and os.clock() - t0 < 8 do
			task.wait(0.25)
		end
		if music.IsLoaded and music.TimeLength > 0 then
			failures = 0
			music:Play()
			music.Ended:Wait()
			task.wait(1.5)
		else
			failures += 1
			if failures >= #list then
				warn("[CoffreInfini] Aucune musique ne se charge : remplace les ID dans Config.Music")
				break
			end
		end
	end
end)

---------------------------------------------------------------------
-- Pièces physiques + aimant
---------------------------------------------------------------------
local coinFolder = new("Folder", { Name = "MesPieces", Parent = workspace })
local chestTop = Chest:GetPivot().Position + Vector3.new(0, 9, 0)
local plotCenter = Chest:GetPivot().Position
local popupGained = 0
local gainTimer = 0

local function makeCoin(id: string, value: number, golden: boolean, origin: Vector3?)
	local size = if golden then 3.4 else 2.4
	local p = new("Part", {
		Name = "Piece",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, size, size),
		Color = if golden then Color3.fromRGB(255, 240, 120) else Col.Gold,
		Material = if golden then Enum.Material.Neon else Enum.Material.Metal,
		Reflectance = 0.2,
		CanTouch = false,
		CanQuery = false,
		CFrame = CFrame.new(origin or chestTop),
		Parent = coinFolder,
	})
	local ang = math.random() * math.pi * 2
	local speed = math.random(14, 26)
	p.AssemblyLinearVelocity = Vector3.new(math.cos(ang) * speed, math.random(35, 50), math.sin(ang) * speed)
	p.AssemblyAngularVelocity = Vector3.new(math.random(-10, 10), math.random(-10, 10), math.random(-10, 10))
	if golden and settings.Particles then
		new("Sparkles", { SparkleColor = Color3.fromRGB(255, 230, 120), Parent = p })
	end
	coins[id] = { Id = id, Part = p, Value = value, Born = os.clock(), Pulling = false }
end

SpawnCoins.OnClientEvent:Connect(function(batch, origin)
	for _, c in batch do
		makeCoin(c[1], c[2], c[3], origin)
	end
end)

local collectQueue: { string } = {}

local function collectCoin(c: any)
	if c.Pulling then
		return
	end
	c.Pulling = true
	c.Part.Anchored = true
	c.Part.CanCollide = false
	local start = c.Part.Position
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local alpha = math.min(1, (os.clock() - t0) / 0.25)
		if not hrp or alpha >= 1 then
			conn:Disconnect()
			c.Part:Destroy()
			table.insert(collectQueue, c.Id)
			coins[c.Id] = nil
			popupGained += c.Value
			gainTimer = 1.2
			table.insert(gains, { os.clock(), c.Value })
			play("Coin")
			coinScale.Scale = 1.12
			TweenService:Create(coinScale, TweenInfo.new(0.2), { Scale = 1 }):Play()
			return
		end
		c.Part.Position = start:Lerp(hrp.Position, alpha * alpha) + Vector3.new(0, math.sin(alpha * math.pi) * 4, 0)
	end)
end

RunService.Heartbeat:Connect(function(dt)
	if not data then
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local range = Config.MagnetRange(data)
	local now = os.clock()
	for _, c in coins do
		if not c.Pulling then
			local p = c.Part
			if p.Position.Y < -20 or (p.Position - plotCenter).Magnitude > 64 then
				p.AssemblyLinearVelocity = Vector3.zero
				p.Position = chestTop
			end
			if now - c.Born > 1.6 and not p.Anchored and p.AssemblyLinearVelocity.Magnitude < 2 then
				p.Anchored = true
				p.CFrame = CFrame.new(p.Position.X, p.Size.Y / 2 + 0.5, p.Position.Z) * CFrame.Angles(0, math.random() * 6, 0)
			end
			if p.Anchored then
				p.CFrame = p.CFrame * CFrame.Angles(0, dt * 3, 0)
			end
			if hrp and now - c.Born > 0.5 and (p.Position - hrp.Position).Magnitude <= range then
				collectCoin(c)
			end
		end
	end
	if gainTimer > 0 then
		gainTimer -= dt
		gainLbl.Text = "+" .. fmt(popupGained)
		gainLbl.TextTransparency = if gainTimer < 0.3 then 1 - gainTimer / 0.3 else 0
		if gainTimer <= 0 then
			popupGained = 0
		end
	end
	local total = 0
	for i = #gains, 1, -1 do
		if now - gains[i][1] > 10 then
			table.remove(gains, i)
		else
			total += gains[i][2]
		end
	end
	perSecText.Text = "+" .. fmt(total / 10) .. "/s"
end)

task.spawn(function()
	while true do
		task.wait(0.2)
		if #collectQueue > 0 then
			local batch = collectQueue
			collectQueue = {}
			Collect:FireServer(batch)
		end
	end
end)

---------------------------------------------------------------------
-- Météores (événement)
---------------------------------------------------------------------
local meteorFolder = new("Folder", { Name = "MesMeteores", Parent = workspace })

SpawnMeteor.OnClientEvent:Connect(function(id: string, pos: Vector3, hits: number)
	toast("☄️ Un météore arrive sur ta parcelle !", Col.Orange)
	local rock = new("Part", {
		Name = "Meteore",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(6, 6, 6),
		Color = Color3.fromRGB(255, 120, 30),
		Material = Enum.Material.Neon,
		Anchored = true,
		CanCollide = false,
		CFrame = CFrame.new(pos + Vector3.new(60, 160, -40)),
		Parent = meteorFolder,
	})
	rock:SetAttribute("MeteorId", id)
	rock:SetAttribute("HitsLeft", hits)
	new("Fire", { Size = 10, Heat = 15, Color = Color3.fromRGB(255, 150, 40), SecondaryColor = Color3.fromRGB(255, 60, 20), Parent = rock })
	new("PointLight", { Color = Color3.fromRGB(255, 150, 60), Range = 30, Brightness = 3, Parent = rock })
	local tw = TweenService:Create(rock, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(pos) })
	tw:Play()
	tw.Completed:Wait()
	if not rock.Parent then
		return
	end
	play("Break", 0.6)
	rock.Material = Enum.Material.Slate
	rock.Color = Color3.fromRGB(90, 60, 50)
	local fire = rock:FindFirstChildOfClass("Fire")
	if fire then
		fire.Size = 5
	end
	new("Part", {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, 12, 12),
		CFrame = CFrame.new(pos.X, 0.45, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 140, 40),
		Material = Enum.Material.Neon,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		Transparency = 0.3,
		Parent = rock,
	})
	local bb = new("BillboardGui", { Size = UDim2.fromOffset(220, 50), StudsOffset = Vector3.new(0, 6, 0), AlwaysOnTop = true, Parent = rock })
	label("☄️ Frappe-moi ! " .. hits .. " coups", { TextColor3 = Col.Orange, Parent = bb })
	task.delay(38, function()
		if rock.Parent then
			rock:Destroy()
		end
	end)
end)

local function hitMeteor(rock: BasePart)
	local id = rock:GetAttribute("MeteorId")
	local left = (rock:GetAttribute("HitsLeft") or 1) - 1
	rock:SetAttribute("HitsLeft", left)
	HitMeteor:FireServer(id, rock.Position)
	play("Hit", 0.8)
	local bb = rock:FindFirstChildOfClass("BillboardGui")
	local lbl = bb and bb:FindFirstChildOfClass("TextLabel")
	if lbl then
		lbl.Text = "☄️ " .. math.max(0, left) .. " coups"
	end
	rock.Size = Vector3.new(7, 7, 7)
	TweenService:Create(rock, TweenInfo.new(0.15), { Size = Vector3.new(6, 6, 6) }):Play()
	if left <= 0 then
		play("Break", 1.2)
		rock:Destroy()
	end
end

---------------------------------------------------------------------
-- Frapper le coffre / les météores
---------------------------------------------------------------------
local chestBaseCF = Chest:GetPivot()
local lid = Chest:FindFirstChild("Couvercle") :: Model
local lidBaseCF = lid and lid:GetPivot()
local bounce = 0
local lidOpen = 0
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function tryHit(screenPos: Vector2)
	local ray = camera:ViewportPointToRay(screenPos.X, screenPos.Y)
	local ignore: { Instance } = { coinFolder }
	if player.Character then
		table.insert(ignore, player.Character)
	end
	rayParams.FilterDescendantsInstances = ignore
	local res = workspace:Raycast(ray.Origin, ray.Direction * 400, rayParams)
	if not res then
		return
	end
	local inst = res.Instance
	if inst:GetAttribute("MeteorId") then
		hitMeteor(inst :: BasePart)
	elseif inst:GetAttribute("IsChest") and inst:IsDescendantOf(Chest) then
		HitChest:FireServer()
		bounce = 1
		play("Hit")
	end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		tryHit(Vector2.new(input.Position.X, input.Position.Y))
	elseif input.UserInputType == Enum.UserInputType.Keyboard then
		local panel = keyMap[input.KeyCode]
		if panel then
			togglePanel(panel)
		elseif input.KeyCode == Enum.KeyCode.Escape and openPanel then
			togglePanel(openPanel)
		end
	end
end)

local function damageNumber(dmg: number, crit: boolean)
	if not settings.DamageNumbers then
		return
	end
	local att = new("Attachment", { WorldPosition = chestTop + Vector3.new(math.random(-4, 4), math.random(0, 2), math.random(-3, 3)), Parent = workspace.Terrain })
	local bb = new("BillboardGui", { Adornee = att, Size = UDim2.fromOffset(140, 54), AlwaysOnTop = true, Parent = att })
	local l = label((if crit then "CRIT -" else "-") .. dmg, { TextColor3 = if crit then Col.Orange else Color3.new(1, 1, 1), Parent = bb })
	TweenService:Create(bb, TweenInfo.new(0.8), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
	task.delay(0.85, function()
		att:Destroy()
	end)
end

local burstAtt = new("Attachment", { WorldPosition = chestTop, Parent = workspace.Terrain })
local burst = new("ParticleEmitter", {
	Texture = "rbxasset://textures/particles/sparkles_main.dds",
	Color = ColorSequence.new(Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 140, 40)),
	Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) }),
	Lifetime = NumberRange.new(0.6, 1.2),
	Speed = NumberRange.new(20, 40),
	SpreadAngle = Vector2.new(180, 180),
	LightEmission = 1,
	Rate = 0,
	Parent = burstAtt,
})
local confetti = new("ParticleEmitter", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Col.Pink),
		ColorSequenceKeypoint.new(0.33, Col.Gold),
		ColorSequenceKeypoint.new(0.66, Col.Blue),
		ColorSequenceKeypoint.new(1, Col.Green),
	}),
	Size = NumberSequence.new(0.5),
	Lifetime = NumberRange.new(1.5, 2.5),
	Speed = NumberRange.new(25, 40),
	SpreadAngle = Vector2.new(60, 60),
	EmissionDirection = Enum.NormalId.Top,
	Acceleration = Vector3.new(0, -30, 0),
	RotSpeed = NumberRange.new(-200, 200),
	Rotation = NumberRange.new(0, 360),
	Rate = 0,
	Parent = burstAtt,
})

ChestFx.OnClientEvent:Connect(function(dmg: number, crit: boolean, broke: boolean, isAuto: boolean)
	if isAuto then
		bounce = math.max(bounce, 0.6)
	end
	damageNumber(dmg, crit)
	if broke then
		lidOpen = 1
		play("Break")
		if settings.Particles then
			burst:Emit(60)
			confetti:Emit(80)
		end
	end
end)

local clock = 0
local crystal = Altar:FindFirstChild("Cristal") :: BasePart?
local crystalBase = crystal and crystal.CFrame
local socle = Plot:FindFirstChild("Socle")
local halo = socle and socle:FindFirstChild("Halo") :: BasePart?
RunService.RenderStepped:Connect(function(dt)
	clock += dt
	bounce = math.max(0, bounce - dt * 6)
	lidOpen = math.max(0, lidOpen - dt * 1.5)
	local squash = math.sin(bounce * math.pi)
	local idle = math.sin(clock * 2) * 0.15
	Chest:PivotTo(chestBaseCF * CFrame.new(0, idle + squash * 0.6, 0) * CFrame.Angles(squash * 0.04, 0, squash * 0.05 * math.sin(clock * 40)))
	if lid and lidBaseCF then
		local open = math.sin(math.min(lidOpen, 1) * math.pi / 2)
		local hinge = lidBaseCF * CFrame.new(0, -1, -4)
		local cf = hinge * CFrame.Angles(math.rad(-70) * open, 0, 0) * hinge:Inverse() * lidBaseCF
		lid:PivotTo(Chest:GetPivot() * chestBaseCF:Inverse() * cf)
	end
	if crystal and crystalBase then
		crystal.CFrame = crystalBase * CFrame.new(0, math.sin(clock * 1.5) * 0.8, 0) * CFrame.Angles(0, clock, 0)
	end
	if halo then
		halo.Transparency = 0.55 + math.sin(clock * 3) * 0.15
	end
end)

local prompt = Altar:WaitForChild("Cristal"):WaitForChild("OuvrirRunes") :: ProximityPrompt
prompt.Triggered:Connect(function()
	if openPanel ~= "Runes" then
		togglePanel("Runes")
	end
end)

-- on désactive les invites "Runes" des autres parcelles
for _, other in World:WaitForChild("Parcelles"):GetChildren() do
	if other ~= Plot then
		local pr = other:FindFirstChild("OuvrirRunes", true) :: ProximityPrompt?
		if pr then
			pr.Enabled = false
		end
	end
end

task.spawn(function()
	act("Ready")
end)

print("[CoffreInfini] Client prêt !")
