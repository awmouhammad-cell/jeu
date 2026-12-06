-- MapBuilder : construit la map : un hub central + une parcelle par joueur
-- (chaque parcelle a son coffre, ses panneaux, son autel de runes et ses falaises).

local Lighting = game:GetService("Lighting")

local MapBuilder = {}

MapBuilder.PlotCount = 6
MapBuilder.PlotDistance = 215

local C = {
	Grass = Color3.fromRGB(80, 210, 80),
	GrassDark = Color3.fromRGB(50, 175, 65),
	GrassLight = Color3.fromRGB(110, 225, 95),
	Wall1 = Color3.fromRGB(125, 100, 235),
	Wall2 = Color3.fromRGB(100, 78, 210),
	Wall3 = Color3.fromRGB(82, 62, 185),
	WallLight = Color3.fromRGB(150, 128, 245),
	Tile1 = Color3.fromRGB(212, 203, 255),
	Tile2 = Color3.fromRGB(190, 178, 250),
	Wood = Color3.fromRGB(175, 60, 45),
	WoodDark = Color3.fromRGB(130, 42, 32),
	Metal = Color3.fromRGB(125, 105, 220),
	MetalDark = Color3.fromRGB(85, 70, 175),
	Gold = Color3.fromRGB(255, 205, 40),
	Trunk = Color3.fromRGB(150, 95, 55),
	Leaves = Color3.fromRGB(45, 185, 80),
	Board = Color3.fromRGB(26, 28, 66),
	Neon = Color3.fromRGB(150, 120, 255),
}

local rng = Random.new(1234)

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		if k ~= "Parent" then
			(p :: any)[k] = v
		end
	end
	p.Parent = parent
	return p
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

---------------------------------------------------------------------
-- Éclairage + ciel + nuages
---------------------------------------------------------------------
local function buildLighting()
	Lighting.ClockTime = 14.5
	Lighting.Brightness = 2.2
	Lighting.ExposureCompensation = -0.25
	Lighting.Ambient = Color3.fromRGB(110, 100, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(175, 165, 225)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.5
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3
	pcall(function()
		Lighting.Technology = Enum.Technology.Future
	end)
	for _, c in Lighting:GetChildren() do
		if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then
			c:Destroy()
		end
	end
	local atm = Instance.new("Atmosphere")
	atm.Density = 0.22
	atm.Offset = 0.15
	atm.Color = Color3.fromRGB(205, 190, 255)
	atm.Decay = Color3.fromRGB(130, 100, 225)
	atm.Glare = 0
	atm.Haze = 0.6
	atm.Parent = Lighting

	local sky = Instance.new("Sky")
	sky.SunAngularSize = 16
	sky.MoonAngularSize = 9
	sky.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.35
	bloom.Size = 20
	bloom.Threshold = 1.2
	bloom.Parent = Lighting

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.25
	cc.Contrast = 0.12
	cc.Brightness = 0
	cc.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.03
	rays.Spread = 0.7
	rays.Parent = Lighting

	local dof = Instance.new("DepthOfFieldEffect")
	dof.FarIntensity = 0.12
	dof.FocusDistance = 120
	dof.InFocusRadius = 120
	dof.NearIntensity = 0
	dof.Parent = Lighting

	pcall(function()
		local clouds = Instance.new("Clouds")
		clouds.Cover = 0.55
		clouds.Density = 0.6
		clouds.Color = Color3.fromRGB(255, 245, 255)
		clouds.Parent = workspace.Terrain
	end)
end

---------------------------------------------------------------------
-- Décor
---------------------------------------------------------------------
local function buildTree(parent: Instance, pos: Vector3, scale: number)
	local m = Instance.new("Model")
	m.Name = "Arbre"
	m.Parent = parent
	part(m, { Size = Vector3.new(2, 8, 2) * scale, CFrame = CFrame.new(pos + Vector3.new(0, 4 * scale, 0)), Color = C.Trunk })
	local leafCubes = {
		{ Vector3.new(0, 9, 0), Vector3.new(8, 5, 8), C.Leaves },
		{ Vector3.new(0, 12, 0), Vector3.new(5, 3, 5), C.GrassLight },
		{ Vector3.new(2.5, 8, 1), Vector3.new(4, 4, 4), C.GrassDark },
		{ Vector3.new(-2, 8.5, -1.5), Vector3.new(4, 3, 4), C.GrassDark },
	}
	for _, l in leafCubes do
		part(m, {
			Size = l[2] * scale,
			CFrame = CFrame.new(pos + l[1] * scale) * CFrame.Angles(0, math.rad(rng:NextNumber(-12, 12)), 0),
			Color = l[3],
		})
	end
end

local function buildFlower(parent: Instance, pos: Vector3)
	local colors = { Color3.fromRGB(255, 70, 70), Color3.fromRGB(80, 190, 255), Color3.fromRGB(255, 220, 60), Color3.fromRGB(255, 120, 220) }
	part(parent, { Size = Vector3.new(0.4, 1.4, 0.4), CFrame = CFrame.new(pos + Vector3.new(0, 0.7, 0)), Color = C.GrassDark, CanCollide = false, CastShadow = false })
	local col = colors[rng:NextInteger(1, #colors)]
	part(parent, { Size = Vector3.new(1.4, 0.5, 0.5), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)), Color = col, CanCollide = false, CastShadow = false })
	part(parent, { Size = Vector3.new(0.5, 0.5, 1.4), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)), Color = col, CanCollide = false, CastShadow = false })
end

local function buildLamp(parent: Instance, pos: Vector3, color: Color3)
	part(parent, { Size = Vector3.new(1, 9, 1), CFrame = CFrame.new(pos + Vector3.new(0, 4.5, 0)), Color = C.MetalDark })
	local bulb = part(parent, { Size = Vector3.new(2.2, 2.2, 2.2), CFrame = CFrame.new(pos + Vector3.new(0, 10, 0)), Color = color, Material = Enum.Material.Neon, CanCollide = false })
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = 16
	l.Brightness = 1.2
	l.Parent = bulb
end

-- Anneau de falaises CONTINU (les blocs se chevauchent, pas de trous)
-- gapAngle : angle (radians, repère local) où laisser une ouverture ; gapWidth : demi-largeur
local function buildCliffRing(parent: Instance, origin: CFrame, radius: number, gapAngle: number?, gapWidth: number?)
	local stepDeg = 5
	local thick = 12
	local rings = {
		{ r = radius, h = 9, color = C.Wall1 },
		{ r = radius + thick, h = 18, color = C.Wall2 },
		{ r = radius + thick * 2, h = 28, color = C.Wall3 },
	}
	local seed = rng:NextNumber(0, 100)
	for ri, ring in rings do
		local outer = ring.r + thick / 2
		local width = 2 * outer * math.tan(math.rad(stepDeg) / 2) + 0.6
		for a = 0, 359, stepDeg do
			local ang = math.rad(a)
			local skip = false
			if gapAngle then
				local diff = math.abs(math.atan2(math.sin(ang - gapAngle), math.cos(ang - gapAngle)))
				skip = diff < (gapWidth or 0.3)
			end
			if not skip then
				-- hauteur douce (vagues) pour un relief naturel mais sans trous
				local h = ring.h + math.floor(math.sin(ang * 3 + seed + ri) * 2.5 + math.sin(ang * 7 + seed) * 1.5 + 0.5) * 1
				local localPos = Vector3.new(math.cos(ang) * ring.r, h / 2, math.sin(ang) * ring.r)
				local world = origin * CFrame.new(localPos)
				local cf = CFrame.lookAt(world.Position, (origin * CFrame.new(0, h / 2, 0)).Position)
				local shade = ring.color:Lerp(C.WallLight, (math.sin(ang * 5 + seed) + 1) * 0.06)
				part(parent, { Size = Vector3.new(width, h, thick), CFrame = cf, Color = shade })
				part(parent, { Size = Vector3.new(width + 0.05, 1.6, thick + 0.4), CFrame = cf + Vector3.new(0, h / 2 + 0.8, 0), Color = if ri % 2 == 0 then C.GrassDark else C.Grass })
			end
		end
	end
end

---------------------------------------------------------------------
-- Coffre
---------------------------------------------------------------------
local function buildChest(parent: Instance, base: CFrame): Model
	local pedestal = Instance.new("Model")
	pedestal.Name = "Socle"
	pedestal.Parent = parent
	part(pedestal, { Size = Vector3.new(22, 1.2, 22), CFrame = base * CFrame.new(0, 0.6, 0), Color = C.Metal })
	part(pedestal, { Size = Vector3.new(17, 1.2, 17), CFrame = base * CFrame.new(0, 1.8, 0), Color = C.Tile1 })
	local ring = part(pedestal, {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, 26, 26),
		CFrame = base * CFrame.new(0, 0.45, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = C.Neon,
		Material = Enum.Material.Neon,
		Transparency = 0.55,
		CanCollide = false,
	})
	ring.Name = "Halo"

	local chest = Instance.new("Model")
	chest.Name = "Coffre"
	chest.Parent = parent
	local y0 = 2.4
	local function at(x: number, y: number, z: number): CFrame
		return base * CFrame.new(x, y, z)
	end
	local root = part(chest, { Name = "Root", Size = Vector3.new(12, 6, 8), CFrame = at(0, y0 + 3, 0), Color = C.Wood })
	chest.PrimaryPart = root
	for i = -1, 1 do
		part(chest, { Size = Vector3.new(12.1, 0.25, 8.1), CFrame = at(0, y0 + 3 + i * 1.8, 0), Color = C.WoodDark })
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(chest, { Size = Vector3.new(1.2, 6.2, 1.2), CFrame = at(sx * 5.6, y0 + 3, sz * 3.6), Color = C.Metal })
		end
	end
	part(chest, { Size = Vector3.new(12.4, 0.9, 8.4), CFrame = at(0, y0 + 0.45, 0), Color = C.MetalDark })

	local lid = Instance.new("Model")
	lid.Name = "Couvercle"
	lid.Parent = chest
	local lidBase = part(lid, { Name = "LidRoot", Size = Vector3.new(12.2, 2.2, 8.2), CFrame = at(0, y0 + 7.1, 0), Color = C.Wood })
	lid.PrimaryPart = lidBase
	part(lid, { Size = Vector3.new(12.2, 1.4, 6), CFrame = at(0, y0 + 8.8, 0), Color = C.Wood })
	part(lid, { Size = Vector3.new(12.2, 0.9, 3.4), CFrame = at(0, y0 + 9.9, 0), Color = C.Wood })
	for _, sx in { -1, 1 } do
		part(lid, { Size = Vector3.new(1.3, 2.4, 8.5), CFrame = at(sx * 5.6, y0 + 7.1, 0), Color = C.Metal })
		part(lid, { Size = Vector3.new(1.3, 1.6, 6.3), CFrame = at(sx * 5.6, y0 + 8.8, 0), Color = C.Metal })
		part(lid, { Size = Vector3.new(1.3, 1.1, 3.7), CFrame = at(sx * 5.6, y0 + 9.9, 0), Color = C.Metal })
	end
	part(lid, { Size = Vector3.new(12.5, 0.5, 8.5), CFrame = at(0, y0 + 6.1, 0), Color = C.MetalDark })
	-- serrure dorée côté +Z (vers l'entrée de la parcelle)
	part(chest, { Name = "Serrure", Size = Vector3.new(2.2, 2.6, 0.6), CFrame = at(0, y0 + 5.8, 4.3), Color = C.Gold, Material = Enum.Material.Metal })
	part(chest, { Size = Vector3.new(0.7, 1, 0.7), CFrame = at(0, y0 + 5.5, 4.55), Color = Color3.fromRGB(60, 40, 20) })

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 90)
	light.Range = 20
	light.Brightness = 1.5
	light.Parent = root

	local att = Instance.new("Attachment")
	att.Position = Vector3.new(0, 2, 0)
	att.Parent = root
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "Etincelles"
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120))
	sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	sparkle.Lifetime = NumberRange.new(1, 2)
	sparkle.Rate = 6
	sparkle.Speed = NumberRange.new(1, 3)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.LightEmission = 1
	sparkle.Parent = att

	for _, d in chest:GetDescendants() do
		if d:IsA("BasePart") then
			d:SetAttribute("IsChest", true)
		end
	end
	return chest
end

---------------------------------------------------------------------
-- Panneau (le client y attache des SurfaceGui interactifs)
---------------------------------------------------------------------
local function buildBoard(parent: Instance, name: string, cf: CFrame, size: Vector2): Part
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	local board = part(model, { Name = "Ecran", Size = Vector3.new(size.X, size.Y, 0.8), CFrame = cf, Color = C.Board })
	part(model, {
		Size = Vector3.new(size.X + 1, size.Y + 1, 0.6),
		CFrame = cf * CFrame.new(0, 0, 0.35),
		Color = C.Neon,
		Material = Enum.Material.Neon,
	})
	for _, sx in { -1, 1 } do
		local foot = (cf * CFrame.new(sx * (size.X / 2 - 2), -size.Y / 2, 0.6)).Position
		local h = math.max(0.5, foot.Y) -- le sol est à y = 0
		part(model, { Size = Vector3.new(1.4, h, 1.4), CFrame = CFrame.new(foot.X, h / 2, foot.Z), Color = C.MetalDark })
	end
	return board
end

local function buildRuneAltar(parent: Instance, base: CFrame)
	local m = Instance.new("Model")
	m.Name = "AutelRunes"
	m.Parent = parent
	part(m, { Size = Vector3.new(10, 1.5, 10), CFrame = base * CFrame.new(0, 0.75, 0), Color = C.Metal })
	part(m, { Size = Vector3.new(7, 1.5, 7), CFrame = base * CFrame.new(0, 2.25, 0), Color = C.Tile1 })
	for i = 0, 3 do
		local a = i * math.pi / 2 + math.pi / 4
		part(m, {
			Size = Vector3.new(1.2, 5, 1.2),
			CFrame = base * CFrame.new(math.cos(a) * 4.2, 5, math.sin(a) * 4.2),
			Color = Color3.fromRGB(90, 220, 255),
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
	end
	local crystal = part(m, {
		Name = "Cristal",
		Size = Vector3.new(3, 5, 3),
		CFrame = base * CFrame.new(0, 7, 0) * CFrame.Angles(0, math.rad(45), math.rad(15)),
		Color = Color3.fromRGB(90, 220, 255),
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(90, 220, 255)
	light.Range = 18
	light.Brightness = 2
	light.Parent = crystal
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OuvrirRunes"
	prompt.ActionText = "Runes"
	prompt.ObjectText = "Autel des runes"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = crystal
	return m
end

---------------------------------------------------------------------
-- Une parcelle (repère local : +Z = côté du hub / entrée)
---------------------------------------------------------------------
local function buildPlot(parent: Instance, index: number, origin: CFrame): Model
	local plot = Instance.new("Model")
	plot.Name = "Parcelle" .. index
	plot.Parent = parent
	plot:SetAttribute("Owner", 0)

	-- sol en damier
	local tiles = folder(plot, "Damier")
	local tile = 10
	for x = -5, 5 do
		for z = -5, 5 do
			if math.sqrt(x * x + z * z) <= 5.2 then
				part(tiles, {
					Size = Vector3.new(tile, 0.4, tile),
					CFrame = origin * CFrame.new(x * tile, 0.2, z * tile),
					Color = if (x + z) % 2 == 0 then C.Tile1 else C.Tile2,
					CastShadow = false,
				})
			end
		end
	end
	-- chemin vers le hub
	for i = 6, 16 do
		for x = -1, 1 do
			part(tiles, {
				Size = Vector3.new(tile, 0.4, tile),
				CFrame = origin * CFrame.new(x * tile, 0.2, i * tile),
				Color = if (x + i) % 2 == 0 then C.Tile1 else C.Tile2,
				CastShadow = false,
			})
		end
	end

	buildCliffRing(folder(plot, "Falaises"), origin, 70, math.rad(90), math.rad(16))
	buildChest(plot, origin)

	local boards = folder(plot, "Panneaux")
	local function boardCF(x: number, y: number, z: number): CFrame
		local pos = (origin * CFrame.new(x, y, z)).Position
		local look = (origin * CFrame.new(0, y, 6)).Position
		return CFrame.lookAt(pos, look)
	end
	buildBoard(boards, "Coffre", boardCF(-21, 12, -30), Vector2.new(30, 15))
	buildBoard(boards, "Joueur", boardCF(21, 12, -30), Vector2.new(30, 15))
	buildBoard(boards, "Prestige", boardCF(-40, 10, 6), Vector2.new(18, 14))
	buildRuneAltar(plot, origin * CFrame.new(40, 0, 8))

	-- décor de la parcelle
	local deco = folder(plot, "Deco")
	for i = 1, 6 do
		local a = math.rad(i * 60 + 30)
		buildLamp(deco, (origin * CFrame.new(math.cos(a) * 52, 0, math.sin(a) * 52)).Position, if i % 2 == 0 then Color3.fromRGB(255, 200, 120) else Color3.fromRGB(150, 220, 255))
	end
	for _ = 1, 5 do
		local a = rng:NextNumber(0, math.pi * 2)
		local diff = math.abs(math.atan2(math.sin(a - math.pi / 2), math.cos(a - math.pi / 2)))
		if diff > 0.5 then
			buildTree(deco, (origin * CFrame.new(math.cos(a) * 60, 0, math.sin(a) * 60)).Position, rng:NextNumber(0.9, 1.3))
		end
	end
	for _ = 1, 22 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(54, 66)
		buildFlower(deco, (origin * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)).Position)
	end

	-- point d'apparition du propriétaire
	local spawnPart = part(plot, {
		Name = "SpawnPoint",
		Size = Vector3.new(8, 0.5, 8),
		CFrame = origin * CFrame.new(0, 0.5, 34),
		Color = C.Tile2,
		Transparency = 1,
		CanCollide = false,
	})
	spawnPart:SetAttribute("IsSpawn", true)

	-- panneau "Parcelle de ..."
	local signPart = part(plot, {
		Name = "Enseigne",
		Size = Vector3.new(1, 1, 1),
		CFrame = origin * CFrame.new(0, 24, 0),
		Transparency = 1,
		CanCollide = false,
	})
	local bb = Instance.new("BillboardGui")
	bb.Name = "Nom"
	bb.Size = UDim2.fromOffset(400, 60)
	bb.MaxDistance = 250
	bb.LightInfluence = 0
	bb.Parent = signPart
	local t = Instance.new("TextLabel")
	t.Name = "Texte"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.Text = "Parcelle libre"
	t.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.Parent = t

	plot.PrimaryPart = spawnPart
	return plot
end

---------------------------------------------------------------------
-- Hub central : classement, fontaine, chemins
---------------------------------------------------------------------
local function buildHub(parent: Instance)
	local hub = folder(parent, "Hub")
	local tile = 10
	for x = -4, 4 do
		for z = -4, 4 do
			if math.sqrt(x * x + z * z) <= 4.3 then
				part(hub, {
					Size = Vector3.new(tile, 0.4, tile),
					CFrame = CFrame.new(x * tile, 0.2, z * tile),
					Color = if (x + z) % 2 == 0 then C.Tile1 else C.Tile2,
					CastShadow = false,
				})
			end
		end
	end
	-- fontaine
	part(hub, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 22, 22), CFrame = CFrame.new(0, 1, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = C.Metal })
	part(hub, {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 19, 19),
		CFrame = CFrame.new(0, 1.7, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(90, 200, 255),
		Material = Enum.Material.Glass,
		Transparency = 0.3,
	})
	part(hub, { Size = Vector3.new(3, 8, 3), CFrame = CFrame.new(0, 4, 0), Color = C.Tile1 })
	local top = part(hub, {
		Size = Vector3.new(5, 1.2, 5),
		CFrame = CFrame.new(0, 8.4, 0),
		Color = Color3.fromRGB(255, 210, 60),
		Material = Enum.Material.Neon,
	})
	local water = Instance.new("ParticleEmitter")
	water.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	water.Color = ColorSequence.new(Color3.fromRGB(150, 220, 255))
	water.Size = NumberSequence.new(0.6, 0)
	water.Lifetime = NumberRange.new(1.2, 1.8)
	water.Rate = 40
	water.Speed = NumberRange.new(10, 14)
	water.SpreadAngle = Vector2.new(25, 25)
	water.Acceleration = Vector3.new(0, -20, 0)
	water.EmissionDirection = Enum.NormalId.Top
	water.LightEmission = 0.6
	water.Parent = top

	-- classement (face au sud)
	local lb = folder(hub, "Classement")
	buildBoard(lb, "Classement", CFrame.lookAt(Vector3.new(0, 11, -34), Vector3.new(0, 11, 0)), Vector2.new(22, 18))

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "SpawnHub"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 0.6, 10)
	spawn.CFrame = CFrame.new(0, 0.5, 26)
	spawn.Color = C.Tile2
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Parent = hub
	local d = spawn:FindFirstChildOfClass("Decal")
	if d then
		d:Destroy()
	end

	for i = 1, 8 do
		local a = math.rad(i * 45 + 22.5)
		buildLamp(hub, Vector3.new(math.cos(a) * 44, 0, math.sin(a) * 44), Color3.fromRGB(255, 210, 140))
	end
	return hub
end

---------------------------------------------------------------------
-- Streaming : la parcelle et le classement sont toujours envoyés en entier aux joueurs
-- (sinon, avec StreamingEnabled, un morceau du coffre pourrait manquer chez le client)
local function setupStreaming(world: Instance)
	pcall(function()
		for _, plot in world:WaitForChild("Parcelles"):GetChildren() do
			if plot:IsA("Model") then
				plot.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
			end
		end
		for _, m in world:GetDescendants() do
			if m:IsA("Model") and m.ModelStreamingMode == Enum.ModelStreamingMode.Default then
				m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			end
		end
	end)
end

function MapBuilder.Build()
	-- Si une map "Monde" a déjà été collée dans Workspace (pour la modifier à la main
	-- dans Studio), on la garde au lieu de la reconstruire.
	local existing = workspace:FindFirstChild("Monde")
	local existingPlots = existing and existing:FindFirstChild("Parcelles")
	if existing and existingPlots and #existingPlots:GetChildren() > 0 then
		if not Lighting:FindFirstChildOfClass("Atmosphere") then
			buildLighting()
		end
		local list = {}
		for i = 1, #existingPlots:GetChildren() do
			local plot = existingPlots:FindFirstChild("Parcelle" .. i)
			if plot then
				plot:SetAttribute("Owner", 0)
				table.insert(list, plot)
			end
		end
		setupStreaming(existing)
		return existing, list
	end
	if existing then
		existing:Destroy()
	end
	local world = Instance.new("Folder")
	world.Name = "Monde"
	world.Parent = workspace
	for _, s in workspace:GetChildren() do
		if s:IsA("SpawnLocation") or s.Name == "Baseplate" then
			s:Destroy()
		end
	end

	buildLighting()

	-- grand sol d'herbe en grandes dalles (2 verts) pour donner du relief
	local ground = folder(world, "Sol")
	local size = 100
	for x = -5, 5 do
		for z = -5, 5 do
			part(ground, {
				Size = Vector3.new(size, 4, size),
				CFrame = CFrame.new(x * size, -2, z * size),
				Color = if (x + z) % 2 == 0 then C.Grass else C.Grass:Lerp(C.GrassDark, 0.25),
				CastShadow = false,
			})
		end
	end

	buildHub(world)

	local plots = folder(world, "Parcelles")
	local list = {}
	for i = 1, MapBuilder.PlotCount do
		local a = (i - 1) / MapBuilder.PlotCount * math.pi * 2
		local pos = Vector3.new(math.cos(a) * MapBuilder.PlotDistance, 0, math.sin(a) * MapBuilder.PlotDistance)
		-- +Z local de la parcelle pointe vers le hub
		local origin = CFrame.lookAt(pos, pos - (Vector3.zero - pos).Unit)
		table.insert(list, buildPlot(plots, i, origin))
	end

	-- arbres et blocs entre les parcelles
	local deco = folder(world, "DecoExterieure")
	for i = 1, MapBuilder.PlotCount do
		local a = (i - 0.5) / MapBuilder.PlotCount * math.pi * 2
		for k = 1, 4 do
			local r = 150 + k * 28 + rng:NextNumber(-8, 8)
			local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
			if k % 2 == 0 then
				buildTree(deco, p, rng:NextNumber(1.1, 1.6))
			else
				local s = rng:NextNumber(5, 9)
				part(deco, { Size = Vector3.new(s * 1.5, s, s), CFrame = CFrame.new(p + Vector3.new(0, s / 2, 0)) * CFrame.Angles(0, a, 0), Color = C.WallLight })
				part(deco, { Size = Vector3.new(s * 1.5 + 0.2, 0.8, s + 0.2), CFrame = CFrame.new(p + Vector3.new(0, s + 0.4, 0)) * CFrame.Angles(0, a, 0), Color = C.Grass })
			end
		end
	end
	-- nuages en blocs
	for _ = 1, 18 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(80, 420)
		local p = Vector3.new(math.cos(a) * r, rng:NextNumber(110, 160), math.sin(a) * r)
		for k = 1, 3 do
			part(deco, {
				Size = Vector3.new(rng:NextNumber(18, 34), rng:NextNumber(5, 9), rng:NextNumber(12, 22)),
				CFrame = CFrame.new(p + Vector3.new(k * 9 - 18, rng:NextNumber(-2, 2), rng:NextNumber(-5, 5))),
				Color = Color3.fromRGB(255, 255, 255),
				Transparency = 0.1,
				CanCollide = false,
				CastShadow = false,
			})
		end
	end

	setupStreaming(world)
	return world, list
end

return MapBuilder
