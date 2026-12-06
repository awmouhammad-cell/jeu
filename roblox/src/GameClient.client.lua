-- GameClient : toute l'interface, les effets et les pièces visuelles côté joueur.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local HitChest = Remotes:WaitForChild("HitChest")
local Collect = Remotes:WaitForChild("Collect")
local SpawnCoins = Remotes:WaitForChild("SpawnCoins")
local DataSync = Remotes:WaitForChild("DataSync")
local ChestFx = Remotes:WaitForChild("ChestFx")
local Notify = Remotes:WaitForChild("Notify")
local Action = Remotes:WaitForChild("Action")

local World = workspace:WaitForChild("Monde")
local Chest = World:WaitForChild("Coffre") :: Model
local Boards = World:WaitForChild("Panneaux")

local Col = Config.Colors
local FONT = Enum.Font.FredokaOne
local fmt = Config.Format

---------------------------------------------------------------------
-- État local
---------------------------------------------------------------------
local data: any = nil
local chestInfo = { HP = 100, MaxHP = 100, OnGround = 0, ServerTime = os.time() }
local timeOffset = 0
local settings = { Sound = true, DamageNumbers = true, Particles = true }
local listeners: { () -> () } = {}
local coins: { [string]: any } = {} -- pièces visibles au sol

local function onData(fn: () -> ())
	table.insert(listeners, fn)
end

---------------------------------------------------------------------
-- Petites fonctions utilitaires pour créer l'interface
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

local function stroke(thick: number?, color: Color3?): UIStroke
	return new("UIStroke", { Thickness = thick or 3, Color = color or Color3.new(0, 0, 0), ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual })
end

local function borderStroke(thick: number?, color: Color3?): UIStroke
	return new("UIStroke", { Thickness = thick or 3, Color = color or Color3.new(0, 0, 0), ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function gradient(top: Color3, bottom: Color3): UIGradient
	return new("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = 90 })
end

local function label(text: string, props: { [string]: any }?): TextLabel
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		Font = FONT,
		Text = text,
		TextScaled = true,
		TextColor3 = Color3.new(1, 1, 1),
		Size = UDim2.fromScale(1, 1),
	}, { stroke(2.5) })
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

-- Bouton "gros et rebondissant" style simulateur
local function button(text: string, color: Color3, props: { [string]: any }?, onClick: (() -> ())?): TextButton
	local b = new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Text = "",
		Size = UDim2.fromScale(1, 1),
	}, {
		corner(0.3),
		borderStroke(3, darker(color, 0.45)),
		gradient(color:Lerp(Color3.new(1, 1, 1), 0.25), color),
	})
	local txt = label(text, { Name = "Label", Size = UDim2.fromScale(0.9, 0.7), Position = UDim2.fromScale(0.05, 0.15), Parent = b })
	local scale = new("UIScale", { Parent = b })
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.06 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.15, Enum.EasingStyle.Back), { Scale = 1.04 }):Play()
	end)
	if onClick then
		b.Activated:Connect(onClick)
	end
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	return (b :: any), txt
end

local function setButtonColor(b: TextButton, color: Color3)
	local g = b:FindFirstChildOfClass("UIGradient")
	if g then
		g.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.25), color)
	end
	local s = b:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = darker(color, 0.45)
	end
end

---------------------------------------------------------------------
-- Sons
---------------------------------------------------------------------
local sounds: { [string]: Sound } = {}
for name, id in Config.Sounds do
	sounds[name] = new("Sound", { SoundId = id, Volume = 0.4, Parent = SoundService })
end
local function play(name: string, pitch: number?)
	if not settings.Sound then
		return
	end
	local s = sounds[name]
	if s then
		s.PlaybackSpeed = pitch or 1
		s.TimePosition = 0
		s:Play()
	end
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
	uiScale.Scale = math.clamp(math.min(vp.Y / 1000, vp.X / 1500), 0.5, 1.25)
end
updateScale()
camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)

-- Barre du haut (progression vers le prochain prestige)
local topBar = new("Frame", {
	Name = "TopBar",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 10),
	Size = UDim2.fromOffset(560, 52),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.5), borderStroke(4, Color3.fromRGB(110, 40, 10)), gradient(Color3.fromRGB(70, 35, 25), Color3.fromRGB(40, 20, 15)) })
local topFill = new("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = topBar,
}, { corner(0.5), gradient(Col.Orange:Lerp(Color3.new(1, 1, 1), 0.3), Col.OrangeDark) })
local topText = label("0/5k Pièces", { Size = UDim2.fromScale(0.94, 0.8), Position = UDim2.fromScale(0.03, 0.1), ZIndex = 2, Parent = topBar })
local topSub = label("Progression vers le prestige 1", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 66),
	Size = UDim2.fromOffset(500, 28),
	Parent = screen,
})
local boostText = label("", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 96),
	Size = UDim2.fromOffset(400, 24),
	TextColor3 = Col.Gold,
	Visible = false,
	Parent = screen,
})

-- Compteur de pièces à droite
local coinPill = new("Frame", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -12, 0.36, 0),
	Size = UDim2.fromOffset(250, 58),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.5), borderStroke(4, Col.GoldDark), gradient(Color3.fromRGB(255, 235, 110), Col.Gold) })
local coinIcon = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.02, 0.5),
	Size = UDim2.fromOffset(76, 76),
	BackgroundColor3 = Col.Gold,
	Parent = coinPill,
}, { corner(1), borderStroke(5, Col.GoldDark), gradient(Color3.fromRGB(255, 245, 150), Color3.fromRGB(255, 190, 0)) })
label("$", { Size = UDim2.fromScale(0.6, 0.6), Position = UDim2.fromScale(0.2, 0.2), TextColor3 = Color3.fromRGB(255, 250, 200), Parent = coinIcon })
local coinText = label("0", { Size = UDim2.fromScale(0.66, 0.74), Position = UDim2.fromScale(0.3, 0.13), TextXAlignment = Enum.TextXAlignment.Right, Parent = coinPill })
local coinScale = new("UIScale", { Parent = coinPill })
local ticketText = label("🎟️ 0", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0.36, 36),
	Size = UDim2.fromOffset(160, 34),
	TextXAlignment = Enum.TextXAlignment.Right,
	Parent = screen,
})

---------------------------------------------------------------------
-- Panneaux (fenêtres)
---------------------------------------------------------------------
local panels: { [string]: Frame } = {}
local openPanel: string? = nil

local function makePanel(name: string, title: string, color: Color3): (Frame, Frame)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(820, 560),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Visible = false,
		ZIndex = 10,
		Parent = screen,
	}, { corner(0.06), borderStroke(5, Color3.fromRGB(15, 15, 35)), gradient(Color3.fromRGB(46, 50, 98), Color3.fromRGB(28, 30, 64)) })
	new("UIScale", { Parent = frame })
	local header = new("Frame", {
		Size = UDim2.new(1, 0, 0, 96),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 11,
		Parent = frame,
	}, { corner(0.4), gradient(color:Lerp(Color3.new(1, 1, 1), 0.3), color) })
	label(title, { Size = UDim2.new(0.7, 0, 0.75, 0), Position = UDim2.fromScale(0.04, 0.12), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12, Parent = header })
	local close = button("X", Col.Red, { Size = UDim2.fromOffset(64, 64), Position = UDim2.new(1, -80, 0, 16), ZIndex = 12, Parent = header })
	close.Label.ZIndex = 13
	close.Activated:Connect(function()
		frame.Visible = false
		openPanel = nil
	end)
	local body = new("Frame", {
		Name = "Body",
		Position = UDim2.new(0, 24, 0, 112),
		Size = UDim2.new(1, -48, 1, -132),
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
	play("Buy", 1.4)
end

-- Fonction générique pour lancer une action serveur avec message d'erreur
local toast: (string, Color3?) -> ()
local function act(name: string, ...: any): (boolean, any)
	local ok, res, extra = pcall(function(...)
		return Action:InvokeServer(name, ...)
	end, ...)
	if not ok then
		return false, nil
	end
	if not res and extra then
		toast(extra, Col.Red)
	end
	return res, extra
end

---------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------
local toastHolder = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 128),
	Size = UDim2.fromOffset(600, 300),
	BackgroundTransparency = 1,
	ZIndex = 50,
	Parent = screen,
}, { new("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center }) })

toast = function(text: string, color: Color3?)
	local f = new("Frame", {
		Size = UDim2.fromOffset(460, 48),
		BackgroundColor3 = color or Col.Purple,
		ZIndex = 50,
		Parent = toastHolder,
	}, { corner(0.4), borderStroke(3, darker(color or Col.Purple, 0.45)) })
	local l = label(text, { Size = UDim2.fromScale(0.92, 0.7), Position = UDim2.fromScale(0.04, 0.15), ZIndex = 51, Parent = f })
	local sc = new("UIScale", { Scale = 0.3, Parent = f })
	TweenService:Create(sc, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(2.6, function()
		TweenService:Create(f, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(l, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		local s = f:FindFirstChildOfClass("UIStroke")
		if s then
			TweenService:Create(s, TweenInfo.new(0.4), { Transparency = 1 }):Play()
		end
		task.wait(0.45)
		f:Destroy()
	end)
end

Notify.OnClientEvent:Connect(function(text: string, kind: string)
	local c = if kind == "prestige" then Col.Orange elseif kind == "reward" then Col.Green else Col.Purple
	toast(text, c)
	play("Buy", 1.2)
end)

---------------------------------------------------------------------
-- Boutons du menu de gauche (style simulateur : carré coloré + icône + nom)
---------------------------------------------------------------------
local menu = new("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 14, 0.52, 0),
	Size = UDim2.fromOffset(200, 420),
	BackgroundTransparency = 1,
	Parent = screen,
}, {
	new("UIGridLayout", { CellSize = UDim2.fromOffset(94, 94), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
})

local menuItems = {
	{ Panel = "Boutique", Icon = "🛒", Name = "Boutique", Key = Enum.KeyCode.P, Color = Col.Orange },
	{ Panel = "Talents", Icon = "🌳", Name = "Talents", Key = Enum.KeyCode.T, Color = Col.Green },
	{ Panel = "Runes", Icon = "🔮", Name = "Runes", Key = Enum.KeyCode.R, Color = Col.Purple },
	{ Panel = "Quetes", Icon = "📜", Name = "Quêtes", Key = Enum.KeyCode.Q, Color = Col.Gold },
	{ Panel = "Stats", Icon = "📊", Name = "Stats", Key = Enum.KeyCode.F, Color = Col.Blue },
	{ Panel = "Parametres", Icon = "⚙️", Name = "Réglages", Key = Enum.KeyCode.Z, Color = Color3.fromRGB(110, 120, 160) },
}
local keyMap: { [Enum.KeyCode]: string } = {}
local menuBadges: { [string]: Frame } = {}

for i, item in menuItems do
	local b = button("", item.Color, { LayoutOrder = i, Parent = menu }, function()
		togglePanel(item.Panel)
	end)
	b.Label:Destroy()
	label(item.Icon, { Size = UDim2.fromScale(0.6, 0.52), Position = UDim2.fromScale(0.2, 0.06), Parent = b })
	label(item.Name, { Size = UDim2.fromScale(0.94, 0.28), Position = UDim2.fromScale(0.03, 0.64), Parent = b })
	label("[" .. item.Key.Name .. "]", {
		Size = UDim2.fromOffset(34, 22),
		Position = UDim2.new(1, -30, 0, -6),
		TextColor3 = Col.Gold,
		Parent = b,
	})
	local badge = new("Frame", {
		Size = UDim2.fromOffset(22, 22),
		Position = UDim2.new(0, -6, 0, -6),
		BackgroundColor3 = Col.Red,
		Visible = false,
		Parent = b,
	}, { corner(1), borderStroke(2, Color3.new(1, 1, 1)) })
	label("!", { Parent = badge })
	menuBadges[item.Panel] = badge
	keyMap[item.Key] = item.Panel
end

---------------------------------------------------------------------
-- Carte de quête en bas de l'écran
---------------------------------------------------------------------
local questCard = new("TextButton", {
	AutoButtonColor = false,
	Text = "",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -40),
	Size = UDim2.fromOffset(560, 150),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = screen,
}, { corner(0.14), borderStroke(5, Color3.fromRGB(20, 30, 20)), gradient(Color3.fromRGB(150, 245, 230), Color3.fromRGB(215, 240, 160)) })
local questIcon = label("⬆️", { Size = UDim2.fromOffset(110, 110), Position = UDim2.fromOffset(18, 20), Parent = questCard })
local questTitle = label("Quête", { Size = UDim2.new(1, -170, 0, 46), Position = UDim2.fromOffset(150, 14), Parent = questCard })
local questBar = new("Frame", {
	Size = UDim2.new(1, -180, 0, 40),
	Position = UDim2.fromOffset(150, 72),
	BackgroundColor3 = Color3.fromRGB(30, 50, 40),
	Parent = questCard,
}, { corner(0.4), borderStroke(3, Color3.fromRGB(15, 25, 15)) })
local questFill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = questBar }, { corner(0.4), gradient(Color3.fromRGB(170, 255, 140), Col.Green) })
local questProg = label("0/0", { Size = UDim2.fromScale(1, 0.8), Position = UDim2.fromScale(0, 0.1), ZIndex = 2, Parent = questBar })
local questReward = label("Récompense : 1 ticket", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 1, 4),
	Size = UDim2.fromOffset(320, 26),
	TextColor3 = Col.Gold,
	Parent = questCard,
})
questCard.Activated:Connect(function()
	if act("ClaimQuest") then
		play("Buy", 1.3)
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
	}, { new("UIListLayout", { Padding = UDim.new(0, 14), HorizontalAlignment = Enum.HorizontalAlignment.Center }) })

	-- Carte VIP
	local vip = new("Frame", {
		Size = UDim2.new(1, -20, 0, 170),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 12,
		Parent = scroll,
	}, { corner(0.12), borderStroke(4, Col.GoldDark), gradient(Color3.fromRGB(255, 225, 110), Color3.fromRGB(255, 170, 30)) })
	label("👑 VIP", { Size = UDim2.fromOffset(260, 60), Position = UDim2.fromOffset(24, 14), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = vip })
	label("x1.5 pièces • x1.2 chance des runes • pour toujours", {
		Size = UDim2.new(0.62, 0, 0, 30),
		Position = UDim2.fromOffset(24, 82),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(255, 255, 230),
		ZIndex = 13,
		Parent = vip,
	})
	local vipBtn = button("Acheter", Col.Green, { Size = UDim2.fromOffset(200, 70), Position = UDim2.new(1, -224, 0.5, -35), ZIndex = 13, Parent = vip }, function()
		act("BuyProduct", "Vip")
	end)
	vipBtn.Label.ZIndex = 14
	onData(function()
		vipBtn.Label.Text = if data.Vip then "Possédé ✔" elseif Config.Shop.VipGamepassId == 0 then "Bientôt" else "Acheter"
	end)

	local cardColors = { Col.Pink, Col.Gold, Col.Blue }
	for i, p in Config.Shop.Products do
		local c = cardColors[(i - 1) % #cardColors + 1]
		local card = new("Frame", {
			Size = UDim2.new(1, -20, 0, 120),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 12,
			Parent = scroll,
		}, { corner(0.15), borderStroke(4, darker(c, 0.45)), gradient(c:Lerp(Color3.new(1, 1, 1), 0.3), c) })
		label(p.Icon, { Size = UDim2.fromOffset(90, 90), Position = UDim2.fromOffset(16, 15), ZIndex = 13, Parent = card })
		label(p.Name, { Size = UDim2.new(0.5, 0, 0, 48), Position = UDim2.fromOffset(120, 14), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = card })
		label(p.Desc, { Size = UDim2.new(0.5, 0, 0, 30), Position = UDim2.fromOffset(120, 68), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = card })
		local b = button(if p.ProductId == 0 then "Bientôt" else ("R$ " .. p.Price), Col.Green, {
			Size = UDim2.fromOffset(180, 66),
			Position = UDim2.new(1, -200, 0.5, -33),
			ZIndex = 13,
			Parent = card,
		}, function()
			act("BuyProduct", p.Key)
		end)
		b.Label.ZIndex = 14
	end
end

---------------------------------------------------------------------
-- TALENTS (arbre en nid d'abeille)
---------------------------------------------------------------------
do
	local _, body = makePanel("Talents", "🌳 Arbre de talents", Col.Green)
	local ticketsLbl = label("🎟️ 0 tickets", {
		Size = UDim2.fromOffset(260, 36),
		Position = UDim2.new(1, -270, 0, -4),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Col.Gold,
		ZIndex = 14,
		Parent = body,
	})
	local info = label("Clique sur un talent pour l'améliorer. Les talents restent après un prestige !", {
		Size = UDim2.new(1, 0, 0, 26),
		Position = UDim2.new(0, 0, 1, -26),
		ZIndex = 13,
		TextColor3 = Color3.fromRGB(200, 205, 240),
		Parent = body,
	})
	local _ = info
	local center = Vector2.new(386, 200)
	local hexSize = 70
	local function hexPos(q: number, r: number): Vector2
		local x = hexSize * (math.sqrt(3) * q + math.sqrt(3) / 2 * r)
		local y = hexSize * (1.5 * r)
		return center + Vector2.new(x, y)
	end

	-- Liens entre talents
	for _, t in Config.Talents do
		if t.Requires then
			local parent = Config.TalentById[t.Requires]
			local a, b = hexPos(t.Q, t.R), hexPos(parent.Q, parent.R)
			local mid = (a + b) / 2
			local d = b - a
			new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(mid.X, mid.Y),
				Size = UDim2.fromOffset(d.Magnitude, 12),
				Rotation = math.deg(math.atan2(d.Y, d.X)),
				BackgroundColor3 = Color3.fromRGB(80, 86, 140),
				BorderSizePixel = 0,
				ZIndex = 12,
				Parent = body,
			}, { corner(1) })
		end
	end

	local nodes = {}
	for _, t in Config.Talents do
		local p = hexPos(t.Q, t.R)
		local b = button("", t.Color, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(p.X, p.Y),
			Size = UDim2.fromOffset(104, 104),
			ZIndex = 13,
			Parent = body,
		})
		b.Label:Destroy()
		local cr = b:FindFirstChildOfClass("UICorner") :: UICorner
		cr.CornerRadius = UDim.new(0.35, 0)
		local lvl = label("0/1", { Size = UDim2.new(0.8, 0, 0, 22), Position = UDim2.new(0.1, 0, 0, 6), ZIndex = 14, Parent = b })
		local icon = label(t.Icon, { Size = UDim2.fromScale(0.5, 0.42), Position = UDim2.fromScale(0.25, 0.28), ZIndex = 14, Parent = b })
		local cost = label("🎟️" .. t.Cost, { Size = UDim2.new(0.8, 0, 0, 22), Position = UDim2.new(0.1, 0, 1, -28), ZIndex = 14, TextColor3 = Col.Gold, Parent = b })

		-- info-bulle au survol
		local tip = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 0, -8),
			Size = UDim2.fromOffset(250, 70),
			BackgroundColor3 = Color3.fromRGB(20, 22, 50),
			Visible = false,
			ZIndex = 30,
			Parent = b,
		}, { corner(0.2), borderStroke(3, t.Color) })
		label(t.Name, { Size = UDim2.new(0.92, 0, 0, 28), Position = UDim2.fromOffset(10, 4), ZIndex = 31, Parent = tip })
		label(t.Desc, { Size = UDim2.new(0.92, 0, 0, 26), Position = UDim2.fromOffset(10, 36), ZIndex = 31, TextColor3 = Color3.fromRGB(200, 210, 255), Parent = tip })
		b.MouseEnter:Connect(function()
			tip.Visible = true
		end)
		b.MouseLeave:Connect(function()
			tip.Visible = false
		end)
		b.Activated:Connect(function()
			if act("BuyTalent", t.Id) then
				play("Buy", 1.1)
			end
		end)
		nodes[t.Id] = { Button = b, Level = lvl, Icon = icon, Cost = cost, Talent = t }
	end

	onData(function()
		ticketsLbl.Text = "🎟️ " .. data.Tickets .. " tickets"
		local canBuyAny = false
		for id, n in nodes do
			local t = n.Talent
			local l = data.Talents[id] or 0
			local unlocked = t.Requires == nil or (data.Talents[t.Requires] or 0) > 0
			n.Level.Text = l .. "/" .. t.Max
			n.Icon.Text = if unlocked then t.Icon else "❓"
			n.Cost.Text = if l >= t.Max then "MAX" else "🎟️" .. t.Cost
			setButtonColor(n.Button, if unlocked then t.Color else Color3.fromRGB(70, 72, 100))
			if unlocked and l < t.Max and data.Tickets >= t.Cost then
				canBuyAny = true
			end
		end
		menuBadges.Talents.Visible = canBuyAny
	end)
end

---------------------------------------------------------------------
-- RUNES
---------------------------------------------------------------------
local rollRune: () -> ()
do
	local _, body = makePanel("Runes", "🔮 Runes", Col.Purple)
	local orb = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(170, 170),
		Size = UDim2.fromOffset(220, 220),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 12,
		Parent = body,
	}, { corner(1), borderStroke(6, Color3.fromRGB(30, 20, 60)), gradient(Color3.fromRGB(120, 230, 255), Col.PurpleDark) })
	local orbIcon = label("🔮", { Size = UDim2.fromScale(0.6, 0.6), Position = UDim2.fromScale(0.2, 0.15), ZIndex = 13, Parent = orb })
	local orbName = label("Aucune rune", { Size = UDim2.fromScale(0.9, 0.16), Position = UDim2.fromScale(0.05, 0.76), ZIndex = 13, Parent = orb })
	local bonusLbl = label("Bonus : x1", { Size = UDim2.fromOffset(300, 34), Position = UDim2.fromOffset(20, 300), ZIndex = 12, TextColor3 = Col.Gold, Parent = body })
	local rollBtn, rollTxt = button("Tirer (400)", Col.Green, { Size = UDim2.fromOffset(300, 70), Position = UDim2.fromOffset(20, 345), ZIndex = 12, Parent = body })
	rollTxt.ZIndex = 13

	local list = new("Frame", {
		Position = UDim2.fromOffset(360, 0),
		Size = UDim2.new(1, -360, 1, -10),
		BackgroundTransparency = 1,
		ZIndex = 12,
		Parent = body,
	}, { new("UIListLayout", { Padding = UDim.new(0, 10) }) })
	local rows = {}
	for i, r in Config.Rarities do
		local row = new("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 68),
			BackgroundColor3 = r.Color,
			ZIndex = 12,
			Parent = list,
		}, { corner(0.3), borderStroke(3, darker(r.Color, 0.45)) })
		label(r.Name, { Size = UDim2.new(0.4, 0, 0.6, 0), Position = UDim2.fromScale(0.04, 0.2), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = row })
		local chance = label("", { Size = UDim2.new(0.25, 0, 0.5, 0), Position = UDim2.fromScale(0.42, 0.25), ZIndex = 13, Parent = row })
		local owned = label("", { Size = UDim2.new(0.28, 0, 0.5, 0), Position = UDim2.fromScale(0.68, 0.25), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 13, Parent = row })
		rows[r.Id] = { Chance = chance, Owned = owned, Rarity = r }
	end

	local rolling = false
	rollRune = function()
		if rolling then
			return
		end
		rolling = true
		local ok, picked = act("RollRune")
		if ok and picked then
			-- petite animation de roulette
			for i = 1, 14 do
				local r = Config.Rarities[(i % #Config.Rarities) + 1]
				orb.BackgroundColor3 = r.Color
				orbName.Text = r.Name
				play("Hit", 1 + i * 0.05)
				task.wait(0.04 + i * 0.008)
			end
			local rar
			for _, r in Config.Rarities do
				if r.Id == picked then
					rar = r
				end
			end
			if rar then
				orbName.Text = rar.Name .. " !"
				local g = orb:FindFirstChildOfClass("UIGradient") :: UIGradient
				g.Color = ColorSequence.new(rar.Color:Lerp(Color3.new(1, 1, 1), 0.4), rar.Color)
				toast("🔮 Rune " .. rar.Name .. " obtenue !", rar.Color)
				local sc = orb:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = orb })
				sc.Scale = 1.3
				TweenService:Create(sc, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Scale = 1 }):Play()
			end
			play("Buy", 0.8)
		end
		rolling = false
	end
	rollBtn.Activated:Connect(rollRune)

	onData(function()
		local cost = Config.RuneRollCost(data.Prestige)
		rollTxt.Text = "Tirer (" .. fmt(cost) .. " 🪙)"
		setButtonColor(rollBtn, if data.Coins >= cost then Col.Green else Color3.fromRGB(110, 110, 130))
		local best = Config.BestRune(data)
		bonusLbl.Text = "Bonus actif : x" .. (if best then best.Mult else 1) .. " pièces"
		if best and not rolling then
			orbName.Text = best.Name
			local g = orb:FindFirstChildOfClass("UIGradient") :: UIGradient
			g.Color = ColorSequence.new(best.Color:Lerp(Color3.new(1, 1, 1), 0.4), best.Color)
		end
		local luck = Config.RuneLuck(data)
		local total = 0
		for i, r in Config.Rarities do
			total += if i == 1 then r.Weight else r.Weight * luck
		end
		for i, r in Config.Rarities do
			local w = if i == 1 then r.Weight else r.Weight * luck
			rows[r.Id].Chance.Text = string.format("%.1f%%", w / total * 100)
			rows[r.Id].Owned.Text = "x" .. (data.Runes[r.Id] or 0)
		end
		local _ = orbIcon
	end)
end

---------------------------------------------------------------------
-- QUÊTES (liste) / STATS / RÉGLAGES
---------------------------------------------------------------------
do
	local _, body = makePanel("Quetes", "📜 Quêtes", Col.Gold)
	local list = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12, Parent = body }, {
		new("UIListLayout", { Padding = UDim.new(0, 10) }),
	})
	local rows = {}
	for i = 1, 5 do
		local row = new("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 70),
			BackgroundColor3 = Col.NavyLight,
			ZIndex = 12,
			Parent = list,
		}, { corner(0.3), borderStroke(3, Color3.fromRGB(15, 15, 35)) })
		local t = label("", { Size = UDim2.new(0.66, 0, 0.5, 0), Position = UDim2.fromScale(0.03, 0.25), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = row })
		local r = label("", { Size = UDim2.new(0.3, 0, 0.5, 0), Position = UDim2.fromScale(0.67, 0.25), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Col.Gold, ZIndex = 13, Parent = row })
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
	local txt = label("", {
		Size = UDim2.fromScale(1, 1),
		TextScaled = false,
		TextSize = 30,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 12,
		Parent = body,
	})
	txt.RichText = true
	onData(function()
		local now = os.time() + timeOffset
		local lines = {
			"💰 Pièces totales : <font color='#FFD60A'>" .. fmt(data.TotalCoins) .. "</font>",
			"🪙 Valeur d'une pièce : " .. fmt(Config.CoinValue(data, now)),
			"✖️ Multiplicateur total : x" .. string.format("%.2f", Config.CoinMultiplier(data, now)),
			"🍀 Chance de jackpot : " .. string.format("%.1f%%", Config.JackpotChance(data) * 100),
			"🧲 Portée de l'aimant : " .. math.floor(Config.MagnetRange(data)) .. " studs",
			"📦 Pièces max au sol : " .. Config.CoinLimit(data),
			"👊 Coups donnés : " .. fmt(data.Stats.Clicks or 0),
			"🎁 Coffres ouverts : " .. fmt(data.Stats.ChestsOpened or 0),
			"⬆️ Prestige : " .. data.Prestige,
		}
		txt.Text = table.concat(lines, "\n")
	end)
end

do
	local _, body = makePanel("Parametres", "⚙️ Réglages", Color3.fromRGB(110, 120, 160))
	local list = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12, Parent = body }, {
		new("UIListLayout", { Padding = UDim.new(0, 14) }),
	})
	local opts = {
		{ Key = "Sound", Name = "🔊 Sons" },
		{ Key = "DamageNumbers", Name = "💢 Chiffres de dégâts" },
		{ Key = "Particles", Name = "✨ Particules" },
	}
	for i, o in opts do
		local row = new("Frame", { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 80), BackgroundColor3 = Col.NavyLight, ZIndex = 12, Parent = list }, {
			corner(0.3),
		})
		label(o.Name, { Size = UDim2.new(0.6, 0, 0.55, 0), Position = UDim2.fromScale(0.04, 0.22), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = row })
		local b: TextButton
		local txt: TextLabel
		b, txt = button("ON", Col.Green, { Size = UDim2.fromOffset(150, 60), Position = UDim2.new(1, -170, 0.5, -30), ZIndex = 13, Parent = row }, function()
			(settings :: any)[o.Key] = not (settings :: any)[o.Key]
			local on = (settings :: any)[o.Key]
			txt.Text = if on then "ON" else "OFF"
			setButtonColor(b, if on then Col.Green else Col.Red)
		end)
		txt.ZIndex = 14
	end
end

---------------------------------------------------------------------
-- PANNEAUX 3D : améliorations ("Cliquez pour acheter")
---------------------------------------------------------------------
local function surface(boardName: string, ppsOverride: number?): SurfaceGui
	local part = Boards:WaitForChild(boardName):WaitForChild("Ecran") :: BasePart
	return new("SurfaceGui", {
		Name = boardName .. "Gui",
		Adornee = part,
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = ppsOverride or 40,
		LightInfluence = 0,
		Brightness = 1.3,
		MaxDistance = 220,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ResetOnSpawn = false,
		Parent = playerGui,
	})
end

local function buildUpgradeBoard(boardName: string, title: string)
	local gui = surface(boardName)
	local titleLbl = label("🪙 " .. title .. " 🪙", {
		Size = UDim2.new(0.9, 0, 0.13, 0),
		Position = UDim2.fromScale(0.05, 0.03),
		TextColor3 = Col.Gold,
		Parent = gui,
	})
	local _ = titleLbl
	local holder = new("Frame", {
		Size = UDim2.fromScale(0.94, 0.78),
		Position = UDim2.fromScale(0.03, 0.19),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0.02, 0),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
		}),
	})
	local cards = {}
	for _, u in Config.Upgrades do
		if u.Board == boardName then
			local card = new("Frame", {
				Size = UDim2.fromScale(0.31, 1),
				BackgroundColor3 = Color3.new(1, 1, 1),
				Parent = holder,
			}, { corner(0.08), borderStroke(5, Color3.fromRGB(80, 220, 255)), gradient(Color3.fromRGB(70, 74, 140), Color3.fromRGB(38, 40, 90)) })
			label(u.Name, { Size = UDim2.fromScale(0.92, 0.12), Position = UDim2.fromScale(0.04, 0.03), Parent = card })
			local lvl = label("0/" .. u.Max, { Size = UDim2.fromScale(0.5, 0.09), Position = UDim2.fromScale(0.25, 0.16), TextColor3 = Color3.fromRGB(200, 210, 255), Parent = card })
			local icon = label(u.Icon, { Size = UDim2.fromScale(0.5, 0.26), Position = UDim2.fromScale(0.25, 0.26), Parent = card })
			new("UIStroke", { Thickness = 0, Parent = icon })
			local val = label("", { Size = UDim2.fromScale(0.92, 0.1), Position = UDim2.fromScale(0.04, 0.54), Parent = card })
			local cost = label("", { Size = UDim2.fromScale(0.92, 0.1), Position = UDim2.fromScale(0.04, 0.65), TextColor3 = Col.Gold, Parent = card })
			local buy, buyTxt = button("Acheter", Col.Green, { Size = UDim2.fromScale(0.44, 0.16), Position = UDim2.fromScale(0.04, 0.8), Parent = card }, function()
				if act("BuyUpgrade", u.Id, "One") then
					play("Buy", 1)
				end
			end)
			local max, maxTxt = button("Maximum", Col.Blue, { Size = UDim2.fromScale(0.44, 0.16), Position = UDim2.fromScale(0.52, 0.8), Parent = card }, function()
				if act("BuyUpgrade", u.Id, "Max") then
					play("Buy", 0.9)
				end
			end)
			local _ = maxTxt
			-- main qui pointe "Cliquez pour acheter" quand c'est abordable
			local hint = label("👆 Cliquez pour acheter", {
				AnchorPoint = Vector2.new(0.5, 1),
				Size = UDim2.fromScale(1.1, 0.1),
				Position = UDim2.fromScale(0.5, -0.01),
				TextColor3 = Col.Gold,
				Visible = false,
				Parent = card,
			})
			cards[u.Id] = { Card = card, Level = lvl, Value = val, Cost = cost, Buy = buy, BuyTxt = buyTxt, Max = max, Hint = hint, Upgrade = u }
		end
	end

	local t = 0
	RunService.RenderStepped:Connect(function(dt)
		t += dt
		for _, c in cards do
			if c.Hint.Visible then
				c.Hint.Position = UDim2.fromScale(0.5, -0.01 - math.abs(math.sin(t * 4)) * 0.03)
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
				setButtonColor(c.Buy, Color3.fromRGB(110, 110, 130))
				c.Hint.Visible = false
			else
				local cost = Config.UpgradeCost(u, l)
				c.Value.Text = u.Format(u.Value(l)) .. " → " .. u.Format(u.Value(l + 1))
				c.Cost.Text = fmt(cost) .. " pièces"
				c.BuyTxt.Text = "Acheter"
				local afford = data.Coins >= cost
				setButtonColor(c.Buy, if afford then Col.Green else Color3.fromRGB(110, 110, 130))
				c.Hint.Visible = afford
			end
		end
	end)
end

buildUpgradeBoard("Coffre", "Améliorations du coffre")
buildUpgradeBoard("Joueur", "Améliorations du joueur")

-- Panneau de prestige
do
	local gui = surface("Prestige")
	label("⬆️ Prestige ⬆️", { Size = UDim2.fromScale(0.9, 0.14), Position = UDim2.fromScale(0.05, 0.03), TextColor3 = Col.Gold, Parent = gui })
	local cur = label("Prestige : 0", { Size = UDim2.fromScale(0.8, 0.1), Position = UDim2.fromScale(0.1, 0.18), Parent = gui })
	local box = new("Frame", {
		Size = UDim2.fromScale(0.9, 0.36),
		Position = UDim2.fromScale(0.05, 0.31),
		BackgroundColor3 = Color3.fromRGB(14, 15, 36),
		Parent = gui,
	}, { corner(0.1), borderStroke(3, Col.Purple) })
	local nextTitle = label("Prestige 1", { Size = UDim2.fromScale(0.9, 0.22), Position = UDim2.fromScale(0.05, 0.05), Parent = box })
	local rewards = label("", {
		Size = UDim2.fromScale(0.9, 0.66),
		Position = UDim2.fromScale(0.05, 0.3),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(210, 215, 255),
		Parent = box,
	})
	local bar = new("Frame", {
		Size = UDim2.fromScale(0.9, 0.08),
		Position = UDim2.fromScale(0.05, 0.7),
		BackgroundColor3 = Color3.fromRGB(14, 15, 36),
		Parent = gui,
	}, { corner(0.5), borderStroke(3, Color3.new(0, 0, 0)) })
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = bar }, { corner(0.5), gradient(Color3.fromRGB(255, 200, 120), Col.Orange) })
	local barTxt = label("", { Size = UDim2.fromScale(1, 0.85), Position = UDim2.fromScale(0, 0.075), ZIndex = 2, Parent = bar })
	local btn, btnTxt = button("Prestige", Col.Green, { Size = UDim2.fromScale(0.6, 0.12), Position = UDim2.fromScale(0.2, 0.83) }, nil)
	btn.Parent = gui
	local confirmAt = 0
	btn.Activated:Connect(function()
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
		rewards.Text = "• x" .. Config.Prestige.MultPerPrestige .. " pièces (total x" .. string.format("%.2f", Config.PrestigeMult(p + 1)) .. ")\n• +"
			.. Config.PrestigeTickets(p) .. " tickets de talent\n• +5 limite de pièces au sol\n⚠️ Remet pièces et améliorations à 0"
		local ratio = math.clamp(data.Coins / cost, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		barTxt.Text = fmt(data.Coins) .. " / " .. fmt(cost)
		if os.clock() - confirmAt > 3 then
			btnTxt.Text = "Prestige (" .. fmt(cost) .. ")"
		end
		setButtonColor(btn, if ratio >= 1 then Col.Green else Color3.fromRGB(110, 110, 130))
	end)
end

---------------------------------------------------------------------
-- Barre de vie du coffre (au-dessus du coffre)
---------------------------------------------------------------------
local hpGui = new("BillboardGui", {
	Name = "CoffreHP",
	Adornee = Chest.PrimaryPart,
	Size = UDim2.fromOffset(300, 110),
	StudsOffset = Vector3.new(0, 11, 0),
	AlwaysOnTop = false,
	MaxDistance = 160,
	ResetOnSpawn = false,
	Parent = playerGui,
})
local groundLbl = label("0 pièces au sol", { Size = UDim2.new(1, 0, 0, 32), TextColor3 = Col.Gold, Parent = hpGui })
local hpBar = new("Frame", {
	Position = UDim2.fromOffset(20, 40),
	Size = UDim2.new(1, -40, 0, 50),
	BackgroundColor3 = Color3.fromRGB(70, 15, 20),
	Parent = hpGui,
}, { corner(0.4), borderStroke(4, Color3.fromRGB(30, 5, 10)) })
local hpFill = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), Parent = hpBar }, {
	corner(0.4),
	gradient(Color3.fromRGB(255, 120, 100), Col.RedDark),
})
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
-- Mise à jour du HUD
---------------------------------------------------------------------
local displayedCoins = 0

onData(function()
	local p = data.Prestige
	local cost = Config.PrestigeCost(p)
	local ratio = math.clamp(data.Coins / cost, 0, 1)
	TweenService:Create(topFill, TweenInfo.new(0.2), { Size = UDim2.fromScale(math.max(ratio, 0.04), 1) }):Play()
	topText.Text = fmt(data.Coins) .. "/" .. fmt(cost) .. " Pièces"
	topSub.Text = if ratio >= 1 then "✨ Prestige " .. (p + 1) .. " disponible !" else "Progression vers le prestige " .. (p + 1)
	ticketText.Text = "🎟️ " .. data.Tickets

	-- quête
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
		menuBadges.Quetes.Visible = done
	else
		questCard.Visible = false
		menuBadges.Quetes.Visible = false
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
		-- prestige : on nettoie les pièces au sol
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

-- compteur de pièces qui "défile" + minuteur de potion
RunService.RenderStepped:Connect(function(dt)
	if not data then
		return
	end
	local target = data.Coins
	displayedCoins += (target - displayedCoins) * math.min(1, dt * 10)
	if math.abs(target - displayedCoins) < 1 then
		displayedCoins = target
	end
	coinText.Text = fmt(displayedCoins)
	local left = data.PotionUntil - (os.time() + timeOffset)
	boostText.Visible = left > 0
	if left > 0 then
		boostText.Text = "🧪 x2 Pièces " .. Config.FormatTime(left)
	end
end)

---------------------------------------------------------------------
-- Pièces physiques + aimant
---------------------------------------------------------------------
local coinFolder = new("Folder", { Name = "MesPieces", Parent = workspace })
type CoinObj = { Id: string, Part: BasePart, Value: number, Born: number, Pulling: boolean }
local collectQueue: { string } = {}
local chestTop = Chest:GetPivot().Position + Vector3.new(0, 9, 0)
local popupGained = 0

local function makeCoin(id: string, value: number, golden: boolean)
	local size = if golden then 3.4 else 2.4
	local p = new("Part", {
		Name = "Piece",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, size, size),
		Color = if golden then Color3.fromRGB(255, 240, 120) else Col.Gold,
		Material = if golden then Enum.Material.Neon else Enum.Material.SmoothPlastic,
		Reflectance = 0.15,
		CanTouch = false,
		CanQuery = false,
		CastShadow = true,
		CFrame = CFrame.new(chestTop) * CFrame.Angles(0, 0, math.rad(90)),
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

SpawnCoins.OnClientEvent:Connect(function(batch)
	for _, c in batch do
		makeCoin(c[1], c[2], c[3])
	end
end)

-- popup "+123" près du compteur
local gainLbl = label("", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -20, 0.36, -56),
	Size = UDim2.fromOffset(220, 40),
	TextColor3 = Col.Gold,
	TextTransparency = 1,
	Parent = screen,
})
local gainTimer = 0

local function collectCoin(c: CoinObj)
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
			play("Coin", 1 + math.random() * 0.3)
			coinScale.Scale = 1.12
			TweenService:Create(coinScale, TweenInfo.new(0.2), { Scale = 1 }):Play()
			return
		end
		local target = hrp.Position
		local arc = Vector3.new(0, math.sin(alpha * math.pi) * 4, 0)
		c.Part.Position = start:Lerp(target, alpha * alpha) + arc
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
			-- les pièces qui tombent trop loin ou sous la map sont ramenées
			if p.Position.Y < -20 or p.Position.Magnitude > 120 then
				p.AssemblyLinearVelocity = Vector3.zero
				p.Position = chestTop
			end
			-- une fois posées, elles tournent sur elles-mêmes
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
end)

-- envoi groupé des pièces ramassées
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
-- Frapper le coffre (clic / toucher)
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
	local res = workspace:Raycast(ray.Origin, ray.Direction * 300, rayParams)
	if res and res.Instance:GetAttribute("IsChest") then
		HitChest:FireServer()
		bounce = 1
		play("Hit", 0.9 + math.random() * 0.3)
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

-- chiffres de dégâts flottants
local function damageNumber(dmg: number, crit: boolean)
	if not settings.DamageNumbers then
		return
	end
	local att = new("Attachment", {
		WorldPosition = chestTop + Vector3.new(math.random(-4, 4), math.random(0, 2), math.random(-3, 3)),
		Parent = workspace.Terrain,
	})
	local bb = new("BillboardGui", { Adornee = att, Size = UDim2.fromOffset(120, 50), AlwaysOnTop = true, Parent = att })
	local l = label((if crit then "CRIT -" else "-") .. dmg, { TextColor3 = if crit then Col.Orange else Color3.new(1, 1, 1), Parent = bb })
	TweenService:Create(bb, TweenInfo.new(0.8), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
	task.delay(0.85, function()
		att:Destroy()
	end)
end

local burst = new("ParticleEmitter", {
	Texture = "rbxasset://textures/particles/sparkles_main.dds",
	Color = ColorSequence.new(Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 140, 40)),
	Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) }),
	Lifetime = NumberRange.new(0.6, 1.2),
	Speed = NumberRange.new(20, 40),
	SpreadAngle = Vector2.new(180, 180),
	LightEmission = 1,
	Rate = 0,
	Enabled = true,
	Parent = new("Attachment", { WorldPosition = chestTop, Parent = workspace.Terrain }),
})

ChestFx.OnClientEvent:Connect(function(dmg: number, crit: boolean, broke: boolean)
	damageNumber(dmg, crit)
	if broke then
		lidOpen = 1
		play("Break", 1)
		if settings.Particles then
			burst:Emit(60)
		end
	end
end)

-- animation du coffre (rebond + couvercle qui s'ouvre)
local clock = 0
RunService.RenderStepped:Connect(function(dt)
	clock += dt
	bounce = math.max(0, bounce - dt * 6)
	lidOpen = math.max(0, lidOpen - dt * 1.5)
	local squash = math.sin(bounce * math.pi)
	local idle = math.sin(clock * 2) * 0.15
	Chest:PivotTo(chestBaseCF * CFrame.new(0, idle + squash * 0.6, 0) * CFrame.Angles(squash * 0.04, 0, squash * 0.05 * math.sin(clock * 40)))
	if lid and lidBaseCF then
		local open = math.sin(math.min(lidOpen, 1) * math.pi / 2)
		-- charnière à l'arrière du couvercle
		local hinge = lidBaseCF * CFrame.new(0, -1, -4)
		local cf = hinge * CFrame.Angles(math.rad(-70) * open, 0, 0) * hinge:Inverse() * lidBaseCF
		lid:PivotTo(Chest:GetPivot() * chestBaseCF:Inverse() * cf)
	end
	-- cristal des runes qui tourne
	local altar = World:FindFirstChild("AutelRunes")
	local crystal = altar and altar:FindFirstChild("Cristal") :: BasePart?
	if crystal then
		crystal.CFrame = CFrame.new(crystal.Position.X, 7 + math.sin(clock * 1.5) * 0.8, crystal.Position.Z) * CFrame.Angles(0, clock, math.rad(15))
	end
end)

-- coffre (Prompt de l'autel des runes => ouvre le panneau)
local altar = World:WaitForChild("AutelRunes")
local prompt = altar:WaitForChild("Cristal"):WaitForChild("OuvrirRunes") :: ProximityPrompt
prompt.Triggered:Connect(function()
	if openPanel ~= "Runes" then
		togglePanel("Runes")
	end
end)

-- Demande la première synchro
task.spawn(function()
	act("Ready")
end)

print("[CoffreInfini] Client prêt !")
