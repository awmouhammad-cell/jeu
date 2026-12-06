-- MapBuilder : construit toute la map (sol, murs en blocs, arbres, coffre, panneaux, éclairage)
-- Appelé une seule fois par le serveur au démarrage.

local Lighting = game:GetService("Lighting")

local MapBuilder = {}

local C = {
	Grass = Color3.fromRGB(70, 205, 75),
	GrassDark = Color3.fromRGB(45, 170, 60),
	Wall = Color3.fromRGB(120, 95, 225),
	WallDark = Color3.fromRGB(95, 72, 200),
	WallLight = Color3.fromRGB(145, 120, 240),
	Tile1 = Color3.fromRGB(205, 195, 255),
	Tile2 = Color3.fromRGB(185, 172, 248),
	Path = Color3.fromRGB(220, 212, 255),
	Wood = Color3.fromRGB(160, 72, 40),
	WoodDark = Color3.fromRGB(120, 50, 28),
	Metal = Color3.fromRGB(125, 105, 215),
	MetalDark = Color3.fromRGB(85, 70, 170),
	Gold = Color3.fromRGB(255, 205, 40),
	Trunk = Color3.fromRGB(150, 95, 55),
	Leaves = Color3.fromRGB(40, 175, 75),
	Board = Color3.fromRGB(26, 28, 66),
}

local rng = Random.new(1234)

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

---------------------------------------------------------------------
-- Éclairage stylé (lumineux, saturé, légère brume violette)
---------------------------------------------------------------------
local function buildLighting()
	Lighting.ClockTime = 14.5
	Lighting.Brightness = 3
	Lighting.Ambient = Color3.fromRGB(110, 100, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(170, 160, 220)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25
	pcall(function()
		Lighting.Technology = Enum.Technology.Future
	end)

	for _, c in Lighting:GetChildren() do
		if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then
			c:Destroy()
		end
	end

	local atm = Instance.new("Atmosphere")
	atm.Density = 0.28
	atm.Offset = 0.1
	atm.Color = Color3.fromRGB(200, 185, 255)
	atm.Decay = Color3.fromRGB(120, 95, 220)
	atm.Glare = 0.2
	atm.Haze = 1.2
	atm.Parent = Lighting

	local sky = Instance.new("Sky")
	sky.SunAngularSize = 14
	sky.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.7
	bloom.Size = 28
	bloom.Threshold = 0.92
	bloom.Parent = Lighting

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.28
	cc.Contrast = 0.08
	cc.Brightness = 0.02
	cc.TintColor = Color3.fromRGB(255, 250, 255)
	cc.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.6
	rays.Parent = Lighting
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
		{ Vector3.new(0, 9, 0), Vector3.new(8, 5, 8) },
		{ Vector3.new(0, 12, 0), Vector3.new(5, 3, 5) },
		{ Vector3.new(2.5, 8, 1), Vector3.new(4, 4, 4) },
		{ Vector3.new(-2, 8.5, -1.5), Vector3.new(4, 3, 4) },
	}
	for i, l in leafCubes do
		part(m, {
			Size = l[2] * scale,
			CFrame = CFrame.new(pos + l[1] * scale) * CFrame.Angles(0, math.rad(rng:NextNumber(-12, 12)), 0),
			Color = if i % 2 == 0 then C.Leaves else C.GrassDark,
		})
	end
end

local function buildFlower(parent: Instance, pos: Vector3)
	local colors = { Color3.fromRGB(255, 70, 70), Color3.fromRGB(80, 190, 255), Color3.fromRGB(255, 220, 60), Color3.fromRGB(255, 120, 220) }
	part(parent, { Size = Vector3.new(0.4, 1.4, 0.4), CFrame = CFrame.new(pos + Vector3.new(0, 0.7, 0)), Color = C.GrassDark, CanCollide = false })
	local col = colors[rng:NextInteger(1, #colors)]
	part(parent, { Size = Vector3.new(1.4, 0.5, 0.5), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)), Color = col, CanCollide = false })
	part(parent, { Size = Vector3.new(0.5, 0.5, 1.4), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)), Color = col, CanCollide = false })
end

local function buildGround(world: Instance)
	-- Grand sol d'herbe
	part(world, { Name = "Herbe", Size = Vector3.new(400, 4, 400), CFrame = CFrame.new(0, -2, 0), Color = C.Grass, Material = Enum.Material.SmoothPlastic })

	-- Place centrale en damier lavande
	local tiles = Instance.new("Folder")
	tiles.Name = "Damier"
	tiles.Parent = world
	local tile = 8
	for x = -5, 5 do
		for z = -5, 5 do
			local dist = math.sqrt(x * x + z * z)
			if dist <= 5.4 then
				part(tiles, {
					Size = Vector3.new(tile, 0.4, tile),
					CFrame = CFrame.new(x * tile, 0.2, z * tile),
					Color = if (x + z) % 2 == 0 then C.Tile1 else C.Tile2,
				})
			end
		end
	end
	-- Chemin vers le spawn
	for i = 6, 12 do
		for x = -1, 1 do
			part(tiles, {
				Size = Vector3.new(tile, 0.4, tile),
				CFrame = CFrame.new(x * tile, 0.2, i * tile),
				Color = if (x + i) % 2 == 0 then C.Tile1 else C.Tile2,
			})
		end
	end
end

local function buildWalls(world: Instance)
	local walls = Instance.new("Folder")
	walls.Name = "Falaises"
	walls.Parent = world
	-- Anneau de colonnes violettes en escalier, chapeautées d'herbe (style voxel)
	local block = 10
	for a = 0, 359, 7 do
		local ang = math.rad(a)
		for ring = 0, 2 do
			local radius = 92 + ring * block
			local h = 6 + ring * 9 + rng:NextInteger(0, 6)
			-- laisse une ouverture derrière le spawn
			local isGap = ring == 0 and math.abs(a - 90) < 10
			if not isGap then
				local pos = Vector3.new(math.cos(ang) * radius, h / 2, math.sin(ang) * radius)
				local cf = CFrame.lookAt(pos, Vector3.new(0, h / 2, 0))
				part(walls, { Size = Vector3.new(block + 2, h, block), CFrame = cf, Color = if (a // 7) % 2 == 0 then C.Wall else C.WallDark })
				part(walls, { Size = Vector3.new(block + 2.2, 1.6, block + 0.2), CFrame = cf + Vector3.new(0, h / 2 + 0.8, 0), Color = C.Grass })
			end
		end
	end
	-- Petits blocs décoratifs dispersés
	for _ = 1, 26 do
		local ang = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(55, 85)
		local s = rng:NextNumber(4, 9)
		local pos = Vector3.new(math.cos(ang) * r, s / 2, math.sin(ang) * r)
		part(walls, { Size = Vector3.new(s * 1.6, s, s), CFrame = CFrame.new(pos) * CFrame.Angles(0, ang, 0), Color = C.WallLight })
		part(walls, { Size = Vector3.new(s * 1.6 + 0.2, 0.8, s + 0.2), CFrame = CFrame.new(pos + Vector3.new(0, s / 2 + 0.4, 0)) * CFrame.Angles(0, ang, 0), Color = C.Grass })
	end
	-- Arbres et fleurs
	for _ = 1, 14 do
		local ang = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(58, 86)
		buildTree(world, Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r), rng:NextNumber(0.9, 1.4))
	end
	local flowers = Instance.new("Folder")
	flowers.Name = "Fleurs"
	flowers.Parent = world
	for _ = 1, 60 do
		local ang = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(46, 88)
		buildFlower(flowers, Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r))
	end
end

---------------------------------------------------------------------
-- Le coffre (modèle en blocs : bois rouge + armatures violettes + or)
---------------------------------------------------------------------
local function buildChest(world: Instance): Model
	local pedestal = Instance.new("Model")
	pedestal.Name = "Socle"
	pedestal.Parent = world
	part(pedestal, { Size = Vector3.new(22, 1.2, 22), CFrame = CFrame.new(0, 0.6, 0), Color = C.Metal })
	part(pedestal, { Size = Vector3.new(17, 1.2, 17), CFrame = CFrame.new(0, 1.8, 0), Color = C.Tile1 })
	part(pedestal, { Size = Vector3.new(14.5, 0.3, 14.5), CFrame = CFrame.new(0, 2.5, 0), Color = Color3.fromRGB(170, 140, 255), Material = Enum.Material.Neon, Transparency = 0.35, CanCollide = false })

	local chest = Instance.new("Model")
	chest.Name = "Coffre"
	chest.Parent = world
	local y0 = 2.4
	local root = part(chest, { Name = "Root", Size = Vector3.new(12, 6, 8), CFrame = CFrame.new(0, y0 + 3, 0), Color = C.Wood })
	chest.PrimaryPart = root
	-- Planches
	for i = -1, 1 do
		part(chest, { Size = Vector3.new(12.1, 0.25, 8.1), CFrame = CFrame.new(0, y0 + 3 + i * 1.8, 0), Color = C.WoodDark })
	end
	-- Coins métalliques
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(chest, { Size = Vector3.new(1.2, 6.2, 1.2), CFrame = CFrame.new(sx * 5.6, y0 + 3, sz * 3.6), Color = C.Metal })
		end
	end
	part(chest, { Size = Vector3.new(12.4, 0.9, 8.4), CFrame = CFrame.new(0, y0 + 0.45, 0), Color = C.MetalDark })

	-- Couvercle bombé
	local lid = Instance.new("Model")
	lid.Name = "Couvercle"
	lid.Parent = chest
	local lidBase = part(lid, { Name = "LidRoot", Size = Vector3.new(12.2, 2.2, 8.2), CFrame = CFrame.new(0, y0 + 7.1, 0), Color = C.Wood })
	lid.PrimaryPart = lidBase
	part(lid, { Size = Vector3.new(12.2, 1.4, 6), CFrame = CFrame.new(0, y0 + 8.8, 0), Color = C.Wood })
	part(lid, { Size = Vector3.new(12.2, 0.9, 3.4), CFrame = CFrame.new(0, y0 + 9.9, 0), Color = C.Wood })
	for _, sx in { -1, 1 } do
		part(lid, { Size = Vector3.new(1.3, 2.4, 8.5), CFrame = CFrame.new(sx * 5.6, y0 + 7.1, 0), Color = C.Metal })
		part(lid, { Size = Vector3.new(1.3, 1.6, 6.3), CFrame = CFrame.new(sx * 5.6, y0 + 8.8, 0), Color = C.Metal })
		part(lid, { Size = Vector3.new(1.3, 1.1, 3.7), CFrame = CFrame.new(sx * 5.6, y0 + 9.9, 0), Color = C.Metal })
	end
	part(lid, { Size = Vector3.new(12.5, 0.5, 8.5), CFrame = CFrame.new(0, y0 + 6.1, 0), Color = C.MetalDark })

	-- Serrure dorée (face au spawn, côté +Z)
	part(chest, { Name = "Serrure", Size = Vector3.new(2.2, 2.6, 0.6), CFrame = CFrame.new(0, y0 + 5.8, 4.3), Color = C.Gold, Material = Enum.Material.Metal, Reflectance = 0.1 })
	part(chest, { Size = Vector3.new(0.7, 1, 0.7), CFrame = CFrame.new(0, y0 + 5.5, 4.55), Color = Color3.fromRGB(60, 40, 20) })

	-- Lumière dorée sous le coffre
	local att = Instance.new("Attachment")
	att.Position = Vector3.new(0, 2, 0)
	att.Parent = root
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 90)
	light.Range = 18
	light.Brightness = 1.4
	light.Parent = root

	-- Particules d'étincelles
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

	-- Tous les morceaux du coffre sont cliquables
	for _, d in chest:GetDescendants() do
		if d:IsA("BasePart") then
			d:SetAttribute("IsChest", true)
		end
	end
	return chest
end

---------------------------------------------------------------------
-- Panneaux (le client y attache des SurfaceGui interactifs)
---------------------------------------------------------------------
local function buildBoard(world: Instance, name: string, pos: Vector3, size: Vector2, lookAt: Vector3): Part
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = world
	local cf = CFrame.lookAt(pos, Vector3.new(lookAt.X, pos.Y, lookAt.Z))
	local board = part(model, {
		Name = "Ecran",
		Size = Vector3.new(size.X, size.Y, 0.8),
		CFrame = cf,
		Color = C.Board,
		Material = Enum.Material.SmoothPlastic,
	})
	-- Cadre néon
	local frame = part(model, {
		Size = Vector3.new(size.X + 1, size.Y + 1, 0.6),
		CFrame = cf * CFrame.new(0, 0, 0.35),
		Color = Color3.fromRGB(110, 90, 230),
		Material = Enum.Material.Neon,
	})
	frame.Transparency = 0.1
	-- Pieds
	for _, sx in { -1, 1 } do
		local legX = sx * (size.X / 2 - 2)
		local footPos = (cf * CFrame.new(legX, -size.Y / 2, 0.5)).Position
		part(model, {
			Size = Vector3.new(1.4, footPos.Y, 1.4),
			CFrame = CFrame.new(footPos.X, footPos.Y / 2, footPos.Z),
			Color = C.MetalDark,
		})
	end
	return board
end

---------------------------------------------------------------------
-- Autel des runes (cristal flottant)
---------------------------------------------------------------------
local function buildRuneAltar(world: Instance, pos: Vector3)
	local m = Instance.new("Model")
	m.Name = "AutelRunes"
	m.Parent = world
	part(m, { Size = Vector3.new(10, 1.5, 10), CFrame = CFrame.new(pos + Vector3.new(0, 0.75, 0)), Color = C.Metal })
	part(m, { Size = Vector3.new(7, 1.5, 7), CFrame = CFrame.new(pos + Vector3.new(0, 2.25, 0)), Color = C.Tile1 })
	local crystal = part(m, {
		Name = "Cristal",
		Size = Vector3.new(3, 5, 3),
		CFrame = CFrame.new(pos + Vector3.new(0, 7, 0)) * CFrame.Angles(0, math.rad(45), math.rad(15)),
		Color = Color3.fromRGB(90, 220, 255),
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	crystal:SetAttribute("Spin", true)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(90, 220, 255)
	light.Range = 16
	light.Brightness = 2
	light.Parent = crystal
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OuvrirRunes"
	prompt.ActionText = "Tirer une rune"
	prompt.ObjectText = "Autel des runes"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = crystal
	return m
end

---------------------------------------------------------------------
function MapBuilder.Build()
	local old = workspace:FindFirstChild("Monde")
	if old then
		old:Destroy()
	end
	local world = Instance.new("Folder")
	world.Name = "Monde"
	world.Parent = workspace

	-- Supprime la Baseplate par défaut si elle existe
	local bp = workspace:FindFirstChild("Baseplate")
	if bp then
		bp:Destroy()
	end
	for _, s in workspace:GetChildren() do
		if s:IsA("SpawnLocation") then
			s:Destroy()
		end
	end

	buildLighting()
	buildGround(world)
	buildWalls(world)
	local chest = buildChest(world)

	local center = Vector3.new(0, 0, 0)
	local boards = Instance.new("Folder")
	boards.Name = "Panneaux"
	boards.Parent = world
	buildBoard(boards, "Coffre", Vector3.new(-22, 12, -26), Vector2.new(30, 15), center)
	buildBoard(boards, "Joueur", Vector3.new(22, 12, -26), Vector2.new(30, 15), center)
	buildBoard(boards, "Prestige", Vector3.new(-36, 10, 12), Vector2.new(18, 14), center)
	buildBoard(boards, "Classement", Vector3.new(36, 10, 12), Vector2.new(18, 16), center)
	buildRuneAltar(world, Vector3.new(0, 0, -44))

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 0.6, 10)
	spawn.CFrame = CFrame.new(0, 0.5, 62)
	spawn.Color = C.Tile2
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Transparency = 0
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = world
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end

	return world, chest
end

return MapBuilder
