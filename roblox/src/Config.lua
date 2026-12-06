-- Config : toutes les valeurs d'équilibrage du jeu, partagées entre serveur et client.
-- Modifie les chiffres ici pour rééquilibrer le jeu.

local Config = {}

Config.GameName = "Coffre Infini"

---------------------------------------------------------------------
-- Couleurs du thème (utilisées par la map et l'interface)
---------------------------------------------------------------------
Config.Colors = {
	Gold = Color3.fromRGB(255, 214, 10),
	GoldDark = Color3.fromRGB(214, 150, 0),
	Orange = Color3.fromRGB(255, 120, 40),
	OrangeDark = Color3.fromRGB(214, 70, 20),
	Green = Color3.fromRGB(60, 220, 90),
	GreenDark = Color3.fromRGB(20, 150, 50),
	Blue = Color3.fromRGB(60, 150, 255),
	BlueDark = Color3.fromRGB(25, 90, 210),
	Red = Color3.fromRGB(240, 60, 70),
	RedDark = Color3.fromRGB(170, 25, 40),
	Purple = Color3.fromRGB(140, 90, 255),
	PurpleDark = Color3.fromRGB(90, 50, 200),
	Pink = Color3.fromRGB(255, 80, 200),
	Navy = Color3.fromRGB(24, 26, 58),
	NavyLight = Color3.fromRGB(40, 44, 92),
	White = Color3.fromRGB(255, 255, 255),
}

---------------------------------------------------------------------
-- Coffre
---------------------------------------------------------------------
Config.Chest = {
	BaseHP = 100, -- PV du coffre au prestige 0
	HPPerPrestige = 40, -- PV en plus par prestige
	CoinsPerHit = 1, -- pièces lâchées à chaque coup
	BreakBurst = 8, -- pièces lâchées quand le coffre s'ouvre
	JackpotMultiplier = 10, -- valeur d'une pièce dorée (jackpot)
	MaxHitsPerSecond = 14, -- anti-triche
	MaxHitDistance = 90,
}

---------------------------------------------------------------------
-- Améliorations (achetées avec des pièces, remises à zéro au prestige)
-- value(level) renvoie la valeur de l'effet au niveau donné
---------------------------------------------------------------------
export type Upgrade = {
	Id: string,
	Name: string,
	Board: string,
	Icon: string,
	Max: number,
	BaseCost: number,
	CostMult: number,
	Value: (number) -> number,
	Format: (number) -> string,
}

local function pct(v: number): string
	return string.format("%g%%", math.floor(v * 1000 + 0.5) / 10)
end

Config.Upgrades = {
	{
		Id = "Value",
		Name = "Plus de pièces",
		Board = "Coffre",
		Icon = "🪙",
		Max = 25,
		BaseCost = 20,
		CostMult = 1.32,
		Value = function(l: number) return 5 + 5 * l end,
		Format = function(v: number) return "+" .. tostring(v) end,
	},
	{
		Id = "Luck",
		Name = "Chance du coffre",
		Board = "Coffre",
		Icon = "🍀",
		Max = 10,
		BaseCost = 150,
		CostMult = 1.6,
		Value = function(l: number) return 0.02 + 0.005 * l end,
		Format = pct,
	},
	{
		Id = "Speed",
		Name = "Chutes plus rapides",
		Board = "Coffre",
		Icon = "⏳",
		Max = 8,
		BaseCost = 80,
		CostMult = 1.75,
		Value = function(l: number) return math.max(0.6, 3 - 0.3 * l) end,
		Format = function(v: number) return string.format("%.1fs", v) end,
	},
	{
		Id = "Power",
		Name = "Force de frappe",
		Board = "Joueur",
		Icon = "👊",
		Max = 20,
		BaseCost = 40,
		CostMult = 1.42,
		Value = function(l: number) return 10 + 5 * l end,
		Format = function(v: number) return tostring(v) .. " dégâts" end,
	},
	{
		Id = "Magnet",
		Name = "Aimant",
		Board = "Joueur",
		Icon = "🧲",
		Max = 10,
		BaseCost = 60,
		CostMult = 1.55,
		Value = function(l: number) return 10 + 3 * l end,
		Format = function(v: number) return tostring(v) .. " studs" end,
	},
	{
		Id = "Limit",
		Name = "Limite de pièces",
		Board = "Joueur",
		Icon = "📦",
		Max = 15,
		BaseCost = 100,
		CostMult = 1.5,
		Value = function(l: number) return 20 + 4 * l end,
		Format = function(v: number) return tostring(v) .. " max" end,
	},
} :: { Upgrade }

Config.UpgradeById = {} :: { [string]: Upgrade }
for _, u in Config.Upgrades do
	Config.UpgradeById[u.Id] = u
end

function Config.UpgradeCost(u: Upgrade, level: number): number
	return math.floor(u.BaseCost * u.CostMult ^ level)
end

---------------------------------------------------------------------
-- Prestige
---------------------------------------------------------------------
Config.Prestige = {
	BaseCost = 5000,
	CostMult = 7,
	MultPerPrestige = 1.75, -- multiplicateur de pièces cumulé : 1.75^prestige
	TicketsPerPrestige = 2, -- tickets gagnés (+1 par prestige déjà atteint)
}

function Config.PrestigeCost(p: number): number
	p = math.clamp(p, 0, Config.MaxPrestige)
	return math.floor(Config.Prestige.BaseCost * Config.Prestige.CostMult ^ p)
end

function Config.PrestigeMult(p: number): number
	return Config.Prestige.MultPerPrestige ^ math.clamp(p, 0, Config.MaxPrestige)
end

function Config.PrestigeTickets(p: number): number
	return Config.Prestige.TicketsPerPrestige + p
end

---------------------------------------------------------------------
-- Talents (arbre en nid d'abeille, payés en tickets, gardés au prestige)
-- Q,R = coordonnées hexagonales (axiales). Requires = talent parent.
-- Coût d'un niveau = Cost + niveau actuel * CostStep
---------------------------------------------------------------------
export type Talent = {
	Id: string,
	Name: string,
	Desc: string,
	Icon: string,
	Max: number,
	Cost: number,
	CostStep: number,
	Requires: string?,
	Q: number,
	R: number,
	Color: Color3,
	Effect: (number) -> string,
}

local function plusPct(per: number): (number) -> string
	return function(l: number)
		return "+" .. tostring(per * l) .. "%"
	end
end

Config.Talents = {
	{ Id = "Root", Name = "Racines", Desc = "Le début de tout : plus de pièces.", Icon = "🌳", Max = 1, Cost = 1, CostStep = 0, Requires = nil, Q = 0, R = 0, Color = Color3.fromRGB(70, 200, 90), Effect = plusPct(15) },
	-- Branche Pièces (haut)
	{ Id = "Clover", Name = "Trèfle", Desc = "Plus de pièces à chaque niveau.", Icon = "☘️", Max = 5, Cost = 1, CostStep = 1, Requires = "Root", Q = 0, R = -1, Color = Color3.fromRGB(60, 200, 80), Effect = plusPct(10) },
	{ Id = "Legacy", Name = "Héritage", Desc = "+5% de pièces par prestige atteint, par niveau.", Icon = "👑", Max = 3, Cost = 3, CostStep = 2, Requires = "Clover", Q = 0, R = -2, Color = Color3.fromRGB(255, 190, 40), Effect = function(l) return "+" .. 5 * l .. "% / prestige" end },
	{ Id = "TicketHunter", Name = "Chasseur de tickets", Desc = "Tickets en plus à chaque prestige.", Icon = "🎟️", Max = 3, Cost = 2, CostStep = 2, Requires = "Clover", Q = -1, R = -1, Color = Color3.fromRGB(255, 110, 160), Effect = function(l) return "+" .. l .. " ticket(s)" end },
	-- Branche Aimant (haut droite)
	{ Id = "SuperMagnet", Name = "Super aimant", Desc = "Attire les pièces de plus loin.", Icon = "🧲", Max = 3, Cost = 1, CostStep = 1, Requires = "Root", Q = 1, R = -1, Color = Color3.fromRGB(60, 160, 255), Effect = plusPct(25) },
	{ Id = "BigLimit", Name = "Grand trésor", Desc = "Plus de pièces peuvent rester au sol.", Icon = "💰", Max = 4, Cost = 1, CostStep = 1, Requires = "SuperMagnet", Q = 2, R = -2, Color = Color3.fromRGB(255, 170, 40), Effect = function(l) return "+" .. 6 * l .. " pièces max" end },
	-- Branche Force (droite)
	{ Id = "Crit", Name = "Coup critique", Desc = "Chance d'infliger double dégât.", Icon = "💥", Max = 4, Cost = 1, CostStep = 1, Requires = "Root", Q = 1, R = 0, Color = Color3.fromRGB(240, 90, 60), Effect = plusPct(5) },
	{ Id = "Burst", Name = "Explosion", Desc = "Plus de pièces quand le coffre s'ouvre.", Icon = "🎆", Max = 5, Cost = 1, CostStep = 1, Requires = "Crit", Q = 2, R = -1, Color = Color3.fromRGB(255, 90, 170), Effect = function(l) return "+" .. 4 * l .. " pièces" end },
	{ Id = "Auto", Name = "Main fantôme", Desc = "Frappe le coffre toute seule.", Icon = "👻", Max = 3, Cost = 2, CostStep = 2, Requires = "Crit", Q = 2, R = 0, Color = Color3.fromRGB(160, 120, 255), Effect = function(l) return l .. " coup(s)/s" end },
	-- Branche Vitesse (bas droite)
	{ Id = "Rapid", Name = "Pluie d'or", Desc = "Les pièces tombent plus vite.", Icon = "⚡", Max = 5, Cost = 1, CostStep = 1, Requires = "Root", Q = 0, R = 1, Color = Color3.fromRGB(255, 220, 50), Effect = function(l) return "-" .. 8 * l .. "% de délai" end },
	{ Id = "Double", Name = "Pièces jumelles", Desc = "Chance qu'une pièce tombe en double.", Icon = "🪙", Max = 4, Cost = 2, CostStep = 1, Requires = "Rapid", Q = 1, R = 1, Color = Color3.fromRGB(255, 200, 80), Effect = plusPct(5) },
	-- Branche Chance (gauche)
	{ Id = "Golden", Name = "Trèfle doré", Desc = "Plus de chance de pièce dorée (jackpot).", Icon = "🌟", Max = 3, Cost = 1, CostStep = 1, Requires = "Root", Q = -1, R = 0, Color = Color3.fromRGB(240, 200, 30), Effect = plusPct(1) },
	{ Id = "Fortune", Name = "Fortune", Desc = "Les pièces dorées valent plus.", Icon = "💎", Max = 3, Cost = 2, CostStep = 2, Requires = "Golden", Q = -2, R = 0, Color = Color3.fromRGB(90, 220, 255), Effect = function(l) return "jackpot x" .. 10 + 5 * l end },
	-- Branche Runes (bas gauche)
	{ Id = "RuneLuck", Name = "Chance des runes", Desc = "Runes rares plus fréquentes.", Icon = "🔮", Max = 5, Cost = 1, CostStep = 1, Requires = "Root", Q = -1, R = 1, Color = Color3.fromRGB(80, 220, 230), Effect = plusPct(15) },
	{ Id = "RuneSlot", Name = "Emplacement de rune", Desc = "Équipe une rune de plus.", Icon = "💠", Max = 2, Cost = 3, CostStep = 3, Requires = "RuneLuck", Q = -2, R = 2, Color = Color3.fromRGB(170, 90, 255), Effect = function(l) return "+" .. l .. " emplacement(s)" end },
} :: { Talent }

Config.TalentById = {} :: { [string]: Talent }
for _, t in Config.Talents do
	Config.TalentById[t.Id] = t
end

function Config.TalentCost(t: Talent, level: number): number
	return t.Cost + level * t.CostStep
end

---------------------------------------------------------------------
-- Runes : tirées avec des pièces, gardées au prestige.
-- Chaque rune a un TYPE (effet) et une RARETÉ (puissance).
-- On les équipe dans des emplacements ; 5 runes identiques = 1 de la rareté au-dessus.
---------------------------------------------------------------------
export type Rarity = { Id: string, Name: string, Weight: number, Color: Color3 }

Config.Rarities = {
	{ Id = "Common", Name = "Commune", Weight = 60, Color = Color3.fromRGB(190, 195, 215) },
	{ Id = "Rare", Name = "Rare", Weight = 25, Color = Color3.fromRGB(70, 160, 255) },
	{ Id = "Epic", Name = "Épique", Weight = 10, Color = Color3.fromRGB(170, 90, 255) },
	{ Id = "Legendary", Name = "Légendaire", Weight = 4, Color = Color3.fromRGB(255, 190, 30) },
	{ Id = "Mythic", Name = "Mythique", Weight = 1, Color = Color3.fromRGB(255, 60, 120) },
} :: { Rarity }

export type RuneType = { Id: string, Name: string, Icon: string, Values: { number }, Format: (number) -> string }

Config.RuneTypes = {
	{ Id = "Coins", Name = "Rune de richesse", Icon = "🪙", Values = { 1.1, 1.25, 1.5, 2, 3 }, Format = function(v) return "x" .. v .. " pièces" end },
	{ Id = "Luck", Name = "Rune de chance", Icon = "🍀", Values = { 0.005, 0.01, 0.02, 0.035, 0.06 }, Format = function(v) return "+" .. v * 100 .. "% jackpot" end },
	{ Id = "Speed", Name = "Rune du vent", Icon = "🌪️", Values = { 0.04, 0.08, 0.12, 0.18, 0.25 }, Format = function(v) return "-" .. v * 100 .. "% délai" end },
	{ Id = "Magnet", Name = "Rune d'attraction", Icon = "🧲", Values = { 0.1, 0.2, 0.35, 0.55, 0.8 }, Format = function(v) return "+" .. v * 100 .. "% aimant" end },
	{ Id = "Power", Name = "Rune de force", Icon = "🔥", Values = { 0.1, 0.25, 0.5, 1, 2 }, Format = function(v) return "+" .. v * 100 .. "% dégâts" end },
} :: { RuneType }

Config.RuneTypeById = {} :: { [string]: RuneType }
for _, r in Config.RuneTypes do
	Config.RuneTypeById[r.Id] = r
end

Config.RuneRollBaseCost = 400
Config.RuneFuseAmount = 5

function Config.RuneRollCost(prestige: number): number
	prestige = math.clamp(prestige, 0, Config.MaxPrestige)
	return math.floor(Config.RuneRollBaseCost * 4 ^ prestige * Config.EventMod("RuneCost"))
end

-- clé d'une rune : "Type_Tier" (ex : "Coins_3" = rune de richesse épique)
function Config.RuneKey(typeId: string, tier: number): string
	return typeId .. "_" .. tier
end

function Config.ParseRune(key: string): (RuneType?, number)
	local t, tier = string.match(key, "^(%a+)_(%d)$")
	if not t then
		return nil, 0
	end
	return Config.RuneTypeById[t], tonumber(tier) or 0
end

---------------------------------------------------------------------
-- Quêtes (affichées en bas de l'écran)
---------------------------------------------------------------------
export type Quest = { Stat: string, Target: number, Text: string, Tickets: number }

Config.Quests = {
	{ Stat = "Clicks", Target = 25, Text = "Frappe le coffre 25 fois", Tickets = 1 },
	{ Stat = "UpgradesBought", Target = 3, Text = "Achète 3 améliorations", Tickets = 1 },
	{ Stat = "Collected", Target = 2000, Text = "Ramasse 2k pièces", Tickets = 1 },
	{ Stat = "Prestige", Target = 1, Text = "Atteins le prestige 1", Tickets = 2 },
	{ Stat = "RunesRolled", Target = 3, Text = "Tire 3 runes", Tickets = 1 },
	{ Stat = "TalentsBought", Target = 3, Text = "Améliore 3 talents", Tickets = 2 },
	{ Stat = "RunesFused", Target = 1, Text = "Fusionne une rune", Tickets = 2 },
	{ Stat = "ChestsOpened", Target = 50, Text = "Ouvre 50 coffres", Tickets = 2 },
	{ Stat = "Prestige", Target = 2, Text = "Atteins le prestige 2", Tickets = 3 },
	{ Stat = "Collected", Target = 1e6, Text = "Ramasse 1M pièces", Tickets = 3 },
	{ Stat = "Prestige", Target = 3, Text = "Atteins le prestige 3", Tickets = 3 },
	{ Stat = "Prestige", Target = 5, Text = "Atteins le prestige 5", Tickets = 5 },
} :: { Quest }

---------------------------------------------------------------------
-- Boutique Robux
-- Crée tes produits sur create.roblox.com puis colle les ID ici.
-- Tant qu'un ID vaut 0, le bouton affiche "Bientôt".
---------------------------------------------------------------------
Config.Shop = {
	VipGamepassId = 0, -- Game Pass : x1.5 pièces pour toujours
	Products = {
		{ Key = "Potion", Name = "Potion x2", Desc = "x2 pièces pendant 15 min", Icon = "🧪", ProductId = 0, Price = 25 },
		{ Key = "CoinPack", Name = "Sac de pièces", Desc = "10 min de gains instantanés", Icon = "💰", ProductId = 0, Price = 49 },
		{ Key = "Tickets", Name = "5 Tickets", Desc = "Pour l'arbre de talents", Icon = "🎟️", ProductId = 0, Price = 99 },
	},
	PotionDuration = 15 * 60,
}

---------------------------------------------------------------------
-- Musique de fond (jazz). Liste de lecture aléatoire : si un ID ne marche pas,
-- le jeu passe au suivant. Remplace-les par tes musiques préférées
-- (Creator Store > Audio > "jazz").
---------------------------------------------------------------------
Config.Music = {
	"rbxassetid://1845767723", -- Swing Is In
	"rbxassetid://1839224708", -- Give Me A Dream
	"rbxassetid://1838888359", -- Rio De Janeiro
	"rbxassetid://1846395257", -- Exotique
	"rbxassetid://1839217721", -- Gonna Be A Trumpet
	"rbxassetid://70652843116502", -- Fresh Brew Jazz
	"rbxassetid://138070778335004", -- Coffee Shop Music
	"rbxassetid://118638936958413", -- Midnight Chill Jazz
}
Config.MusicVolume = 0.3

---------------------------------------------------------------------
-- Effets sonores (doux). Remplace par tes propres ID si tu veux.
---------------------------------------------------------------------
Config.Sounds = {
	Hit = { Id = "rbxasset://sounds/action_footsteps_plastic.mp3", Volume = 0.55, Pitch = 1.25 },
	Coin = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.12, Pitch = 1.8 },
	Buy = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.25, Pitch = 1.1 },
	UI = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.1, Pitch = 2.2 },
	Break = { Id = "rbxasset://sounds/action_jump.mp3", Volume = 0.6, Pitch = 0.8 },
}

---------------------------------------------------------------------
-- Événements serveur : un événement aléatoire toutes les heures
---------------------------------------------------------------------
export type GameEvent = {
	Id: string,
	Name: string,
	Desc: string,
	Icon: string,
	Color: Color3,
	Coins: number?, -- multiplicateur de pièces
	DropSpeed: number?, -- multiplicateur de vitesse des chutes
	Jackpot: number?, -- multiplicateur de chance de jackpot
	RuneLuck: number?, -- multiplicateur de chance des runes
	RuneCost: number?, -- multiplicateur du prix des runes
	Damage: number?, -- multiplicateur de dégâts
	Meteors: boolean?, -- des météores dorés tombent sur les parcelles
}

Config.Events = {
	Interval = 60 * 60, -- un événement toutes les heures
	Duration = 10 * 60, -- qui dure 10 minutes
	FirstDelay = 5 * 60, -- premier événement 5 min après l'ouverture du serveur
	List = {
		{ Id = "GoldRain", Name = "Pluie d'or", Desc = "x2 pièces pour tout le monde !", Icon = "🌧️", Color = Color3.fromRGB(255, 200, 30), Coins = 2 },
		{ Id = "Frenzy", Name = "Coffre en furie", Desc = "Les pièces tombent 2x plus vite et tes coups font x2 dégâts !", Icon = "🔥", Color = Color3.fromRGB(255, 90, 50), DropSpeed = 2, Damage = 2 },
		{ Id = "LuckyHour", Name = "Heure de chance", Desc = "x3 chance de pièces dorées !", Icon = "🍀", Color = Color3.fromRGB(60, 220, 90), Jackpot = 3 },
		{ Id = "RuneMoon", Name = "Lune des runes", Desc = "x3 chance de runes rares et runes à -50% !", Icon = "🌙", Color = Color3.fromRGB(170, 90, 255), RuneLuck = 3, RuneCost = 0.5 },
		{ Id = "Meteor", Name = "Pluie de météores", Desc = "Des météores dorés s'écrasent sur ta parcelle : frappe-les !", Icon = "☄️", Color = Color3.fromRGB(255, 140, 40), Meteors = true, Coins = 1.5 },
	} :: { GameEvent },
}

Config.EventById = {} :: { [string]: GameEvent }
for _, e in Config.Events.List do
	Config.EventById[e.Id] = e
end

-- Événement actif (mis à jour par le serveur, et copié chez le client)
Config.CurrentEvent = nil :: string?

function Config.EventMod(field: string): number
	local e = Config.CurrentEvent and Config.EventById[Config.CurrentEvent]
	if e then
		local v = (e :: any)[field]
		if type(v) == "number" then
			return v
		end
	end
	return 1
end

---------------------------------------------------------------------
-- Admins : noms Roblox qui ont accès au panneau admin.
-- Le créateur du jeu est toujours admin (et tout le monde dans Studio).
---------------------------------------------------------------------
Config.Admins = { "monopix55" }

---------------------------------------------------------------------
-- Formatage des grands nombres : 1.2k, 3.4M, 5.6B ...
---------------------------------------------------------------------
local SUFFIXES = { "", "k", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

-- Limites de sécurité (au-delà, les nombres deviennent "infinis" et cassent tout)
Config.MaxPrestige = 250
Config.MaxNumber = 1e300

-- Ramène n'importe quel nombre dans une plage sûre (jamais NaN ni infini)
function Config.Safe(n: any, max: number?): number
	if type(n) ~= "number" or n ~= n then
		return 0
	end
	local m = max or Config.MaxNumber
	return math.clamp(n, -m, m)
end

function Config.Format(n: number): string
	if type(n) ~= "number" or n ~= n then
		return "0"
	end
	if n == math.huge then
		return "∞"
	elseif n == -math.huge then
		return "-∞"
	end
	local neg = n < 0
	n = math.abs(n)
	local original = n
	if n < 1000 then
		local s = tostring(math.floor(n))
		return if neg then "-" .. s else s
	end
	local i = 1
	while n >= 1000 and i < #SUFFIXES do
		n /= 1000
		i += 1
	end
	if n >= 1000 then
		-- plus grand que le dernier suffixe : notation scientifique
		return (if neg then "-" else "") .. string.format("%.2e", original)
	end
	local s
	if n >= 100 then
		s = tostring(math.floor(n))
	elseif n >= 10 then
		s = string.format("%.1f", math.floor(n * 10) / 10)
	else
		s = string.format("%.2f", math.floor(n * 100) / 100)
	end
	if string.find(s, ".", 1, true) then
		s = (s:gsub("0+$", ""):gsub("%.$", ""))
	end
	return (if neg then "-" else "") .. s .. SUFFIXES[i]
end

function Config.FormatTime(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%02d:%02d", sec // 60, sec % 60)
end

---------------------------------------------------------------------
-- Calculs partagés (le serveur fait foi, le client affiche)
---------------------------------------------------------------------
export type Data = {
	Coins: number,
	TotalCoins: number,
	Prestige: number,
	Tickets: number,
	Upgrades: { [string]: number },
	Talents: { [string]: number },
	Runes: { [string]: number },
	Equipped: { string },
	Stats: { [string]: number },
	QuestIndex: number,
	PotionUntil: number,
	Vip: boolean,
}

function Config.UpgradeValue(data: Data, id: string): number
	local u = Config.UpgradeById[id]
	return u.Value(data.Upgrades[id] or 0)
end

function Config.Talent(data: Data, id: string): number
	return data.Talents[id] or 0
end

function Config.RuneSlots(data: Data): number
	return 2 + Config.Talent(data, "RuneSlot") + (if data.Prestige >= 3 then 1 else 0)
end

-- Somme (ou produit pour "Coins") des runes équipées d'un type
function Config.RuneStat(data: Data, typeId: string): number
	local total = if typeId == "Coins" then 1 else 0
	for _, key in data.Equipped do
		local rt, tier = Config.ParseRune(key)
		if rt and rt.Id == typeId and rt.Values[tier] then
			if typeId == "Coins" then
				total *= rt.Values[tier]
			else
				total += rt.Values[tier]
			end
		end
	end
	return total
end

function Config.CoinMultiplier(data: Data, now: number): number
	local m = Config.PrestigeMult(data.Prestige)
	local talentBonus = 0.15 * Config.Talent(data, "Root")
		+ 0.10 * Config.Talent(data, "Clover")
		+ 0.05 * Config.Talent(data, "Legacy") * data.Prestige
	m *= 1 + talentBonus
	m *= Config.RuneStat(data, "Coins")
	if data.PotionUntil > now then
		m *= 2
	end
	if data.Vip then
		m *= 1.5
	end
	return m * Config.EventMod("Coins")
end

function Config.CoinValue(data: Data, now: number): number
	return Config.UpgradeValue(data, "Value") * Config.CoinMultiplier(data, now)
end

function Config.JackpotChance(data: Data): number
	return (Config.UpgradeValue(data, "Luck") + 0.01 * Config.Talent(data, "Golden") + Config.RuneStat(data, "Luck")) * Config.EventMod("Jackpot")
end

function Config.JackpotMult(data: Data): number
	return Config.Chest.JackpotMultiplier + 5 * Config.Talent(data, "Fortune")
end

function Config.DropInterval(data: Data): number
	local reduce = 0.08 * Config.Talent(data, "Rapid") + Config.RuneStat(data, "Speed")
	return math.max(0.2, Config.UpgradeValue(data, "Speed") * math.max(0.3, 1 - reduce) / Config.EventMod("DropSpeed"))
end

function Config.Damage(data: Data): number
	return math.floor(Config.UpgradeValue(data, "Power") * (1 + Config.RuneStat(data, "Power")) * Config.EventMod("Damage"))
end

function Config.MagnetRange(data: Data): number
	return Config.UpgradeValue(data, "Magnet") * (1 + 0.25 * Config.Talent(data, "SuperMagnet") + Config.RuneStat(data, "Magnet"))
end

function Config.CoinLimit(data: Data): number
	return Config.UpgradeValue(data, "Limit") + 6 * Config.Talent(data, "BigLimit") + 5 * data.Prestige
end

function Config.ChestMaxHP(data: Data): number
	return Config.Chest.BaseHP + Config.Chest.HPPerPrestige * data.Prestige
end

function Config.RuneLuck(data: Data): number
	return (1 + 0.15 * Config.Talent(data, "RuneLuck") + (if data.Vip then 0.2 else 0)) * Config.EventMod("RuneLuck")
end

-- Probabilités de chaque rareté (la chance augmente toutes les raretés sauf Commune)
function Config.RarityWeights(data: Data): ({ number }, number)
	local luck = Config.RuneLuck(data)
	local w, total = {}, 0
	for i, r in Config.Rarities do
		w[i] = if i == 1 then r.Weight else r.Weight * luck
		total += w[i]
	end
	return w, total
end

return Config
