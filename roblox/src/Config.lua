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
	return math.floor(Config.Prestige.BaseCost * Config.Prestige.CostMult ^ p)
end

function Config.PrestigeMult(p: number): number
	return Config.Prestige.MultPerPrestige ^ p
end

function Config.PrestigeTickets(p: number): number
	return Config.Prestige.TicketsPerPrestige + p
end

---------------------------------------------------------------------
-- Talents (arbre hexagonal, payés en tickets, gardés au prestige)
-- Q,R = coordonnées hexagonales pour l'affichage
---------------------------------------------------------------------
export type Talent = {
	Id: string,
	Name: string,
	Desc: string,
	Icon: string,
	Max: number,
	Cost: number,
	Requires: string?,
	Q: number,
	R: number,
	Color: Color3,
}

Config.Talents = {
	{ Id = "Root", Name = "Racines", Desc = "+15% de pièces", Icon = "🌳", Max = 1, Cost = 1, Requires = nil, Q = 0, R = 0, Color = Color3.fromRGB(70, 200, 90) },
	{ Id = "Clover", Name = "Trèfle", Desc = "+10% de pièces par niveau", Icon = "☘️", Max = 5, Cost = 1, Requires = "Root", Q = 1, R = -1, Color = Color3.fromRGB(60, 200, 80) },
	{ Id = "Golden", Name = "Trèfle doré", Desc = "+1% de chance de jackpot par niveau", Icon = "🌟", Max = 3, Cost = 1, Requires = "Root", Q = -1, R = 0, Color = Color3.fromRGB(240, 200, 30) },
	{ Id = "Crit", Name = "Coup critique", Desc = "+5% de chance de double dégât", Icon = "💥", Max = 4, Cost = 1, Requires = "Root", Q = 0, R = 1, Color = Color3.fromRGB(240, 90, 60) },
	{ Id = "Auto", Name = "Main fantôme", Desc = "Frappe auto : +1 coup/s par niveau", Icon = "👻", Max = 3, Cost = 2, Requires = "Golden", Q = -2, R = 0, Color = Color3.fromRGB(160, 120, 255) },
	{ Id = "SuperMagnet", Name = "Super aimant", Desc = "+25% de portée d'aimant", Icon = "🧲", Max = 3, Cost = 1, Requires = "Clover", Q = 1, R = -2, Color = Color3.fromRGB(60, 160, 255) },
	{ Id = "BigLimit", Name = "Grand trésor", Desc = "+6 pièces max au sol", Icon = "💰", Max = 4, Cost = 1, Requires = "SuperMagnet", Q = 2, R = -2, Color = Color3.fromRGB(255, 170, 40) },
	{ Id = "Burst", Name = "Explosion", Desc = "+4 pièces quand le coffre s'ouvre", Icon = "🎆", Max = 5, Cost = 1, Requires = "Crit", Q = -1, R = 2, Color = Color3.fromRGB(255, 90, 170) },
	{ Id = "RuneLuck", Name = "Chance des runes", Desc = "+15% de chance de rune rare", Icon = "🔮", Max = 5, Cost = 2, Requires = "Crit", Q = 1, R = 1, Color = Color3.fromRGB(80, 220, 230) },
} :: { Talent }

Config.TalentById = {} :: { [string]: Talent }
for _, t in Config.Talents do
	Config.TalentById[t.Id] = t
end

---------------------------------------------------------------------
-- Runes (tirage aléatoire avec des pièces, gardées au prestige)
---------------------------------------------------------------------
export type Rarity = { Id: string, Name: string, Weight: number, Mult: number, Color: Color3 }

Config.Rarities = {
	{ Id = "Common", Name = "Commune", Weight = 60, Mult = 1.1, Color = Color3.fromRGB(190, 190, 205) },
	{ Id = "Rare", Name = "Rare", Weight = 25, Mult = 1.25, Color = Color3.fromRGB(70, 160, 255) },
	{ Id = "Epic", Name = "Épique", Weight = 10, Mult = 1.5, Color = Color3.fromRGB(170, 90, 255) },
	{ Id = "Legendary", Name = "Légendaire", Weight = 4, Mult = 2, Color = Color3.fromRGB(255, 190, 30) },
	{ Id = "Mythic", Name = "Mythique", Weight = 1, Mult = 3, Color = Color3.fromRGB(255, 60, 120) },
} :: { Rarity }

Config.RuneRollBaseCost = 400

function Config.RuneRollCost(prestige: number): number
	return math.floor(Config.RuneRollBaseCost * 4 ^ prestige)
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
-- Sons (remplace par tes propres ID rbxassetid:// si tu veux)
---------------------------------------------------------------------
Config.Sounds = {
	Hit = "rbxasset://sounds/clickfast.wav",
	Coin = "rbxasset://sounds/electronicpingshort.wav",
	Buy = "rbxasset://sounds/electronicpingshort.wav",
	Break = "rbxasset://sounds/collide.wav",
}

---------------------------------------------------------------------
-- Formatage des grands nombres : 1.2k, 3.4M, 5.6B ...
---------------------------------------------------------------------
local SUFFIXES = { "", "k", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function Config.Format(n: number): string
	if n ~= n then
		return "0"
	end
	local neg = n < 0
	n = math.abs(n)
	if n < 1000 then
		local s = tostring(math.floor(n))
		return if neg then "-" .. s else s
	end
	local i = 1
	while n >= 1000 and i < #SUFFIXES do
		n /= 1000
		i += 1
	end
	local s
	if n >= 100 then
		s = string.format("%d", math.floor(n))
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

function Config.BestRune(data: Data): Rarity?
	local best: Rarity? = nil
	for _, r in Config.Rarities do
		if (data.Runes[r.Id] or 0) > 0 then
			best = r
		end
	end
	return best
end

function Config.CoinMultiplier(data: Data, now: number): number
	local m = Config.PrestigeMult(data.Prestige)
	local talentBonus = 0.15 * Config.Talent(data, "Root") + 0.10 * Config.Talent(data, "Clover")
	m *= 1 + talentBonus
	local rune = Config.BestRune(data)
	if rune then
		m *= rune.Mult
	end
	if data.PotionUntil > now then
		m *= 2
	end
	if data.Vip then
		m *= 1.5
	end
	return m
end

function Config.CoinValue(data: Data, now: number): number
	return Config.UpgradeValue(data, "Value") * Config.CoinMultiplier(data, now)
end

function Config.JackpotChance(data: Data): number
	return Config.UpgradeValue(data, "Luck") + 0.01 * Config.Talent(data, "Golden")
end

function Config.MagnetRange(data: Data): number
	return Config.UpgradeValue(data, "Magnet") * (1 + 0.25 * Config.Talent(data, "SuperMagnet"))
end

function Config.CoinLimit(data: Data): number
	return Config.UpgradeValue(data, "Limit") + 6 * Config.Talent(data, "BigLimit") + 5 * data.Prestige
end

function Config.ChestMaxHP(data: Data): number
	return Config.Chest.BaseHP + Config.Chest.HPPerPrestige * data.Prestige
end

function Config.RuneLuck(data: Data): number
	return 1 + 0.15 * Config.Talent(data, "RuneLuck") + (if data.Vip then 0.2 else 0)
end

return Config
