-- GameServer : logique du jeu côté serveur (données, parcelles, coffres, pièces,
-- achats, prestige, talents, runes, événements, admin).
-- Le serveur fait foi : le client ne fait qu'afficher et demander.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local MapBuilder = require(script:WaitForChild("MapBuilder"))

---------------------------------------------------------------------
-- Map
---------------------------------------------------------------------
local world, plotList = MapBuilder.Build()
local plotOwner: { [Model]: Player } = {}

---------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local function remote(name: string, isFunction: boolean?): any
	local r = Instance.new(if isFunction then "RemoteFunction" else "RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end
local HitChest = remote("HitChest")
local HitMeteor = remote("HitMeteor")
local Collect = remote("Collect")
local SpawnCoins = remote("SpawnCoins")
local SpawnMeteor = remote("SpawnMeteor")
local DataSync = remote("DataSync")
local ChestFx = remote("ChestFx")
local Notify = remote("Notify")
local Action = remote("Action", true)
remotes.Parent = ReplicatedStorage

---------------------------------------------------------------------
-- Données joueurs (DataStore)
---------------------------------------------------------------------
local DATA_KEY = "CoffreInfini_v1"
local store: DataStore? = nil
local topStore: OrderedDataStore? = nil
pcall(function()
	store = DataStoreService:GetDataStore(DATA_KEY)
	topStore = DataStoreService:GetOrderedDataStore(DATA_KEY .. "_Top")
end)

local function defaultData(): Config.Data
	return {
		Coins = 0,
		TotalCoins = 0,
		Prestige = 0,
		Tickets = 0,
		Upgrades = {},
		Talents = {},
		Runes = {},
		Equipped = {},
		Stats = {},
		QuestIndex = 1,
		PotionUntil = 0,
		Vip = false,
	}
end

local function reconcile(data: any): Config.Data
	local def = defaultData() :: any
	if type(data) ~= "table" then
		return def
	end
	for k, v in def do
		if data[k] == nil or type(data[k]) ~= type(v) then
			data[k] = v
		end
	end
	-- migration : anciennes runes stockées par rareté seule ("Epic" -> "Coins_3")
	local migrated = {}
	for key, count in data.Runes do
		if string.find(key, "_") then
			migrated[key] = (migrated[key] or 0) + count
		else
			for i, r in Config.Rarities do
				if r.Id == key then
					local k = Config.RuneKey("Coins", i)
					migrated[k] = (migrated[k] or 0) + count
				end
			end
		end
	end
	data.Runes = migrated
	-- réparation des données cassées (nombres infinis / trop grands)
	data.Coins = Config.Safe(data.Coins)
	data.TotalCoins = Config.Safe(data.TotalCoins)
	data.Prestige = math.clamp(math.floor(Config.Safe(data.Prestige)), 0, Config.MaxPrestige)
	data.Tickets = math.clamp(math.floor(Config.Safe(data.Tickets)), 0, 1e9)
	for k, v in data.Stats do
		data.Stats[k] = Config.Safe(v)
	end
	return data
end

type Meteor = { Hits: number, Expires: number }

type Session = {
	Data: Config.Data,
	Loaded: boolean,
	Plot: Model?,
	HP: number,
	Pending: { [string]: number },
	PendingCount: number,
	DropTimer: number,
	AutoTimer: number,
	MeteorTimer: number,
	Meteors: { [string]: Meteor },
	HitBucket: number,
	Dirty: boolean,
	SyncAt: number,
	PlayStart: number,
	Leaderstat: NumberValue?,
	PrestigeStat: IntValue?,
}

local sessions: { [Player]: Session } = {}

local function loadData(player: Player): Config.Data
	if not store then
		return defaultData()
	end
	for _ = 1, 2 do
		local ok, res = pcall(function()
			local ds = store :: DataStore
			return ds:GetAsync("p_" .. player.UserId)
		end)
		if ok then
			return reconcile(res)
		end
		task.wait(0.5)
	end
	warn("[CoffreInfini] Chargement impossible pour", player.Name, "(active l'accès API dans Studio pour sauvegarder)")
	return defaultData()
end

local function saveData(player: Player)
	local s = sessions[player]
	if not s or not s.Loaded or not store then
		return
	end
	local data = reconcile(s.Data) -- jamais de nombre infini dans la sauvegarde
	s.Data = data
	pcall(function()
		local ds = store :: DataStore
		ds:SetAsync("p_" .. player.UserId, data)
	end)
	if topStore then
		pcall(function()
			-- les OrderedDataStore n'acceptent que des entiers : on stocke log10 * 1000
			local score = math.floor(math.log10(math.max(1, data.TotalCoins)) * 1000)
			local ts = topStore :: OrderedDataStore
			ts:SetAsync(tostring(player.UserId), score)
		end)
	end
end

---------------------------------------------------------------------
-- Admins
---------------------------------------------------------------------
local function isAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	if game.CreatorType == Enum.CreatorType.Group then
		local ok, rank = pcall(function()
			return player:GetRankInGroup(game.CreatorId)
		end)
		if ok and rank >= 254 then
			return true
		end
	end
	for _, name in Config.Admins do
		if string.lower(name) == string.lower(player.Name) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------
-- Synchronisation
---------------------------------------------------------------------
local function markDirty(player: Player)
	local s = sessions[player]
	if s then
		s.Dirty = true
	end
end

local function sync(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	s.Dirty = false
	s.SyncAt = os.clock()
	DataSync:FireClient(player, s.Data, {
		HP = s.HP,
		MaxHP = Config.ChestMaxHP(s.Data),
		OnGround = s.PendingCount,
		ServerTime = os.time(),
	})
	if s.Leaderstat then
		s.Leaderstat.Value = s.Data.Coins
	end
	if s.PrestigeStat then
		s.PrestigeStat.Value = s.Data.Prestige
	end
end

local function notify(player: Player, text: string, kind: string?)
	Notify:FireClient(player, text, kind or "info")
end

local function addStat(s: Session, stat: string, amount: number)
	s.Data.Stats[stat] = (s.Data.Stats[stat] or 0) + amount
end

local function addCoins(s: Session, amount: number)
	amount = Config.Safe(amount)
	s.Data.Coins = Config.Safe(s.Data.Coins + amount)
	s.Data.TotalCoins = Config.Safe(s.Data.TotalCoins + amount)
	s.Data.Stats.Collected = Config.Safe((s.Data.Stats.Collected or 0) + amount)
end

local function plotChestPos(s: Session): Vector3?
	local plot = s.Plot
	local chest = plot and plot:FindFirstChild("Coffre") :: Model?
	return chest and chest:GetPivot().Position
end

---------------------------------------------------------------------
-- Pièces
---------------------------------------------------------------------
-- origin : position de départ (nil = le coffre) ; forceGolden : pièces dorées garanties
local function dropCoins(player: Player, count: number, ignoreLimit: boolean?, origin: Vector3?, forceGolden: boolean?)
	local s = sessions[player]
	if not s or not s.Loaded or not s.Plot then
		return
	end
	local data = s.Data
	local limit = Config.CoinLimit(data)
	if ignoreLimit then
		limit = s.PendingCount + count
	end
	local now = os.time()
	local value = Config.CoinValue(data, now)
	local jackpot = Config.JackpotChance(data)
	local jackpotMult = Config.JackpotMult(data)
	local double = 0.05 * Config.Talent(data, "Double")
	local batch = {}
	local n = count
	if not ignoreLimit and math.random() < double then
		n += 1
	end
	for _ = 1, n do
		if s.PendingCount >= limit then
			break
		end
		local id = HttpService:GenerateGUID(false):sub(1, 10)
		local golden = forceGolden or math.random() < jackpot
		local v = if golden then value * jackpotMult else value
		s.Pending[id] = v
		s.PendingCount += 1
		table.insert(batch, { id, v, golden })
	end
	if #batch > 0 then
		SpawnCoins:FireClient(player, batch, origin)
		markDirty(player)
	end
end

local function hitChest(player: Player, isAuto: boolean)
	local s = sessions[player]
	if not s or not s.Loaded or not s.Plot then
		return
	end
	local data = s.Data
	local dmg = Config.Damage(data)
	local crit = math.random() < 0.05 * Config.Talent(data, "Crit")
	if crit then
		dmg *= 2
	end
	s.HP -= dmg
	if not isAuto then
		addStat(s, "Clicks", 1)
	end
	dropCoins(player, Config.Chest.CoinsPerHit)
	local broke = false
	if s.HP <= 0 then
		broke = true
		s.HP = Config.ChestMaxHP(data)
		addStat(s, "ChestsOpened", 1)
		dropCoins(player, Config.Chest.BreakBurst + 4 * Config.Talent(data, "Burst"), true)
	end
	ChestFx:FireClient(player, dmg, crit, broke, isAuto)
	markDirty(player)
end

local function canHit(player: Player, s: Session, pos: Vector3?): boolean
	if s.HitBucket < 1 or not pos then
		return false
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or (hrp.Position - pos).Magnitude > Config.Chest.MaxHitDistance then
		return false
	end
	s.HitBucket -= 1
	return true
end

HitChest.OnServerEvent:Connect(function(player: Player)
	local s = sessions[player]
	if s and s.Loaded and canHit(player, s, plotChestPos(s)) then
		hitChest(player, false)
	end
end)

Collect.OnServerEvent:Connect(function(player: Player, ids: any)
	local s = sessions[player]
	if not s or not s.Loaded or type(ids) ~= "table" then
		return
	end
	local total = 0
	local n = 0
	for _, id in ids do
		n += 1
		if n > 300 then
			break
		end
		if type(id) == "string" then
			local v = s.Pending[id]
			if v then
				s.Pending[id] = nil
				s.PendingCount -= 1
				total += v
			end
		end
	end
	if total > 0 then
		addCoins(s, total)
		markDirty(player)
	end
end)

---------------------------------------------------------------------
-- Météores (événement "Pluie de météores")
---------------------------------------------------------------------
local METEOR_HITS = 6

local function spawnMeteor(player: Player)
	local s = sessions[player]
	if not s or not s.Plot then
		return
	end
	local origin = (s.Plot :: Model):FindFirstChild("SpawnPoint") :: BasePart
	local center = (s.Plot :: Model):FindFirstChild("Coffre") :: Model
	if not origin or not center then
		return
	end
	local a = math.random() * math.pi * 2
	local r = math.random(16, 36)
	local pos = center:GetPivot().Position * Vector3.new(1, 0, 1) + Vector3.new(math.cos(a) * r, 2.5, math.sin(a) * r)
	local id = HttpService:GenerateGUID(false):sub(1, 8)
	s.Meteors[id] = { Hits = 0, Expires = os.clock() + 40 }
	SpawnMeteor:FireClient(player, id, pos, METEOR_HITS)
end

HitMeteor.OnServerEvent:Connect(function(player: Player, id: any, pos: any)
	local s = sessions[player]
	if not s or not s.Loaded or type(id) ~= "string" or typeof(pos) ~= "Vector3" then
		return
	end
	local m = s.Meteors[id]
	if not m or os.clock() > m.Expires then
		return
	end
	if not canHit(player, s, pos) then
		return
	end
	m.Hits += 1
	if m.Hits >= METEOR_HITS then
		s.Meteors[id] = nil
		dropCoins(player, 12 + 2 * s.Data.Prestige, true, pos, true)
		notify(player, "☄️ Météore brisé : pluie de pièces dorées !", "reward")
	end
end)

---------------------------------------------------------------------
-- Événements toutes les heures
---------------------------------------------------------------------
local function setEvent(id: string?, duration: number?)
	Config.CurrentEvent = id
	local now = os.time()
	remotes:SetAttribute("EventId", id or "")
	remotes:SetAttribute("EventEnds", if id then now + (duration or Config.Events.Duration) else 0)
	if id then
		local e = Config.EventById[id]
		for _, p in Players:GetPlayers() do
			notify(p, e.Icon .. " ÉVÉNEMENT : " .. e.Name .. " ! " .. e.Desc, "event")
		end
	end
	for p in sessions do
		markDirty(p)
	end
end

remotes:SetAttribute("EventId", "")
remotes:SetAttribute("EventEnds", 0)
remotes:SetAttribute("NextEvent", os.time() + Config.Events.FirstDelay)

task.spawn(function()
	local lastId: string? = nil
	while true do
		task.wait(1)
		local now = os.time()
		local ends = remotes:GetAttribute("EventEnds") or 0
		if Config.CurrentEvent and now >= ends then
			setEvent(nil)
			for _, p in Players:GetPlayers() do
				notify(p, "L'événement est terminé. Prochain dans " .. math.floor(((remotes:GetAttribute("NextEvent") or now) - now) / 60) .. " min", "info")
			end
		end
		local nextAt = remotes:GetAttribute("NextEvent") or 0
		if now >= nextAt then
			remotes:SetAttribute("NextEvent", now + Config.Events.Interval)
			-- évite de tirer deux fois le même événement à la suite
			local pool = {}
			for _, e in Config.Events.List do
				if e.Id ~= lastId then
					table.insert(pool, e.Id)
				end
			end
			lastId = pool[math.random(1, #pool)]
			setEvent(lastId)
		end
	end
end)

---------------------------------------------------------------------
-- Runes
---------------------------------------------------------------------
local function countEquipped(data: Config.Data, key: string): number
	local n = 0
	for _, k in data.Equipped do
		if k == key then
			n += 1
		end
	end
	return n
end

local function runeScore(key: string): number
	local rt, tier = Config.ParseRune(key)
	if not rt then
		return 0
	end
	return tier * 10 + (if rt.Id == "Coins" then 5 else 0)
end

local function equipBest(data: Config.Data)
	local pool = {}
	for key, count in data.Runes do
		for _ = 1, count do
			table.insert(pool, key)
		end
	end
	table.sort(pool, function(a, b)
		return runeScore(a) > runeScore(b)
	end)
	data.Equipped = {}
	for i = 1, math.min(#pool, Config.RuneSlots(data)) do
		table.insert(data.Equipped, pool[i])
	end
end

local function cleanEquipped(data: Config.Data)
	local slots = Config.RuneSlots(data)
	local kept = {}
	local used: { [string]: number } = {}
	for _, key in data.Equipped do
		used[key] = (used[key] or 0) + 1
		if #kept < slots and used[key] <= (data.Runes[key] or 0) then
			table.insert(kept, key)
		end
	end
	data.Equipped = kept
end

local function rollOne(data: Config.Data): string
	local weights, total = Config.RarityWeights(data)
	local roll = math.random() * total
	local tier = 1
	for i in Config.Rarities do
		roll -= weights[i]
		if roll <= 0 then
			tier = i
			break
		end
	end
	local rt = Config.RuneTypes[math.random(1, #Config.RuneTypes)]
	return Config.RuneKey(rt.Id, tier)
end

---------------------------------------------------------------------
-- Actions du joueur
---------------------------------------------------------------------
local Actions = {}

function Actions.Ready(player: Player, s: Session)
	return true
end

function Actions.BuyUpgrade(player: Player, s: Session, id: any, mode: any)
	local u = Config.UpgradeById[id]
	if not u then
		return false
	end
	local data = s.Data
	local bought = 0
	local maxBuys = if mode == "Max" then 1000 else 1
	while bought < maxBuys do
		local lvl = data.Upgrades[id] or 0
		if lvl >= u.Max then
			break
		end
		local cost = Config.UpgradeCost(u, lvl)
		if data.Coins < cost then
			break
		end
		data.Coins -= cost
		data.Upgrades[id] = lvl + 1
		bought += 1
	end
	if bought > 0 then
		addStat(s, "UpgradesBought", bought)
		return true
	end
	return false, "Pas assez de pièces"
end

function Actions.Prestige(player: Player, s: Session)
	local data = s.Data
	local cost = Config.PrestigeCost(data.Prestige)
	if data.Prestige >= Config.MaxPrestige then
		return false, "Prestige maximum atteint !"
	end
	if data.Coins < cost then
		return false, "Il te faut " .. Config.Format(cost) .. " pièces"
	end
	local tickets = Config.PrestigeTickets(data.Prestige) + Config.Talent(data, "TicketHunter")
	data.Prestige += 1
	data.Tickets += tickets
	data.Coins = 0
	data.Upgrades = {}
	data.Stats.Prestige = data.Prestige
	s.Pending = {}
	s.PendingCount = 0
	s.HP = Config.ChestMaxHP(data)
	notify(player, "✨ Prestige " .. data.Prestige .. " ! +" .. tickets .. " tickets", "prestige")
	return true
end

function Actions.BuyTalent(player: Player, s: Session, id: any)
	local t = Config.TalentById[id]
	if not t then
		return false
	end
	local data = s.Data
	local lvl = data.Talents[id] or 0
	if lvl >= t.Max then
		return false, "Niveau maximum"
	end
	if t.Requires and (data.Talents[t.Requires] or 0) < 1 then
		return false, "Débloque d'abord : " .. Config.TalentById[t.Requires].Name
	end
	local cost = Config.TalentCost(t, lvl)
	if data.Tickets < cost then
		return false, "Il te faut " .. cost .. " tickets"
	end
	data.Tickets -= cost
	data.Talents[id] = lvl + 1
	addStat(s, "TalentsBought", 1)
	return true
end

function Actions.RollRune(player: Player, s: Session, amount: any)
	local data = s.Data
	local n = if amount == 5 then 5 else 1
	local cost = Config.RuneRollCost(data.Prestige) * n
	if data.Coins < cost then
		return false, "Il te faut " .. Config.Format(cost) .. " pièces"
	end
	data.Coins -= cost
	local results = {}
	local hadAny = next(data.Runes) ~= nil
	for _ = 1, n do
		local key = rollOne(data)
		data.Runes[key] = (data.Runes[key] or 0) + 1
		table.insert(results, key)
	end
	addStat(s, "RunesRolled", n)
	-- on équipe automatiquement si des emplacements sont libres
	if not hadAny or #data.Equipped < Config.RuneSlots(data) then
		for _, key in results do
			if #data.Equipped < Config.RuneSlots(data) then
				table.insert(data.Equipped, key)
			end
		end
	end
	return true, results
end

function Actions.EquipRune(player: Player, s: Session, key: any)
	local data = s.Data
	if type(key) ~= "string" or not data.Runes[key] then
		return false
	end
	local eq = countEquipped(data, key)
	if eq < data.Runes[key] and #data.Equipped < Config.RuneSlots(data) then
		table.insert(data.Equipped, key)
		return true
	end
	if eq > 0 then
		local i = table.find(data.Equipped, key)
		if i then
			table.remove(data.Equipped, i)
		end
		return true
	end
	return false, "Plus d'emplacement libre"
end

function Actions.UnequipSlot(player: Player, s: Session, index: any)
	local data = s.Data
	if type(index) == "number" and data.Equipped[index] then
		table.remove(data.Equipped, index)
		return true
	end
	return false
end

function Actions.EquipBest(player: Player, s: Session)
	equipBest(s.Data)
	return true
end

function Actions.FuseRune(player: Player, s: Session, key: any)
	local data = s.Data
	if type(key) ~= "string" then
		return false
	end
	local rt, tier = Config.ParseRune(key)
	if not rt or tier >= #Config.Rarities then
		return false, "Impossible de fusionner"
	end
	if (data.Runes[key] or 0) < Config.RuneFuseAmount then
		return false, "Il te faut " .. Config.RuneFuseAmount .. " runes identiques"
	end
	data.Runes[key] -= Config.RuneFuseAmount
	if data.Runes[key] <= 0 then
		data.Runes[key] = nil
	end
	local newKey = Config.RuneKey(rt.Id, tier + 1)
	data.Runes[newKey] = (data.Runes[newKey] or 0) + 1
	cleanEquipped(data)
	addStat(s, "RunesFused", 1)
	notify(player, "✨ Fusion réussie : " .. rt.Name .. " " .. Config.Rarities[tier + 1].Name .. " !", "reward")
	return true, newKey
end

function Actions.ClaimQuest(player: Player, s: Session)
	local data = s.Data
	local q = Config.Quests[data.QuestIndex]
	if not q then
		return false
	end
	if (data.Stats[q.Stat] or 0) < q.Target then
		return false, "Quête pas encore terminée"
	end
	data.QuestIndex += 1
	data.Tickets += q.Tickets
	notify(player, "🎟️ +" .. q.Tickets .. " tickets !", "reward")
	return true
end

function Actions.BuyProduct(player: Player, s: Session, key: any)
	if key == "Vip" then
		if Config.Shop.VipGamepassId == 0 then
			return false, "Game Pass pas encore configuré"
		end
		MarketplaceService:PromptGamePassPurchase(player, Config.Shop.VipGamepassId)
		return true
	end
	for _, p in Config.Shop.Products do
		if p.Key == key then
			if p.ProductId == 0 then
				return false, "Produit pas encore configuré"
			end
			MarketplaceService:PromptProductPurchase(player, p.ProductId)
			return true
		end
	end
	return false
end

-- Panneau admin
function Actions.Admin(player: Player, s: Session, cmd: any, targetName: any, value: any)
	if not isAdmin(player) then
		return false, "Tu n'es pas admin"
	end
	local target = player
	if type(targetName) == "string" and targetName ~= "" then
		target = nil :: any
		for _, p in Players:GetPlayers() do
			if string.lower(p.Name):sub(1, #targetName) == string.lower(targetName) or string.lower(p.DisplayName):sub(1, #targetName) == string.lower(targetName) then
				target = p
				break
			end
		end
		if not target then
			return false, "Joueur introuvable"
		end
	end
	local ts = sessions[target]
	if not ts then
		return false, "Données pas chargées"
	end
	local data = ts.Data
	local v = tonumber(value) or 0
	v = Config.Safe(v)
	if cmd == "Coins" then
		addCoins(ts, v)
	elseif cmd == "Tickets" then
		data.Tickets = math.clamp(data.Tickets + math.floor(v), 0, 1e9)
	elseif cmd == "Prestige" then
		data.Prestige = math.clamp(math.floor(v), 0, Config.MaxPrestige)
		data.Stats.Prestige = data.Prestige
		ts.HP = Config.ChestMaxHP(data)
	elseif cmd == "MaxUpgrades" then
		for _, u in Config.Upgrades do
			data.Upgrades[u.Id] = u.Max
		end
	elseif cmd == "MaxTalents" then
		for _, t in Config.Talents do
			data.Talents[t.Id] = t.Max
		end
	elseif cmd == "Mythic" then
		for _, rt in Config.RuneTypes do
			local k = Config.RuneKey(rt.Id, #Config.Rarities)
			data.Runes[k] = (data.Runes[k] or 0) + 1
		end
		equipBest(data)
	elseif cmd == "Potion" then
		data.PotionUntil = math.max(data.PotionUntil, os.time()) + Config.Shop.PotionDuration
	elseif cmd == "Reset" then
		ts.Data = defaultData()
		ts.Pending = {}
		ts.PendingCount = 0
		ts.HP = Config.ChestMaxHP(ts.Data)
	elseif cmd == "Event" then
		if type(value) == "string" and Config.EventById[value] then
			setEvent(value)
		else
			return false, "Événement inconnu"
		end
	elseif cmd == "StopEvent" then
		setEvent(nil)
	elseif cmd == "Meteor" then
		spawnMeteor(target)
	elseif cmd == "Announce" then
		for _, p in Players:GetPlayers() do
			notify(p, "📢 " .. tostring(value):sub(1, 120), "event")
		end
	else
		return false, "Commande inconnue"
	end
	sync(target)
	if target ~= player then
		notify(target, "Un admin a modifié tes données (" .. tostring(cmd) .. ")", "info")
	end
	return true
end

Action.OnServerInvoke = function(player: Player, name: any, ...: any)
	local s = sessions[player]
	if not s or not s.Loaded or type(name) ~= "string" then
		return false
	end
	local fn = (Actions :: any)[name]
	if not fn then
		return false
	end
	local ok, res, extra = pcall(fn, player, s, ...)
	if not ok then
		warn("[CoffreInfini] Action", name, res)
		return false
	end
	if res then
		sync(player)
	end
	return res, extra
end

---------------------------------------------------------------------
-- Achats Robux
---------------------------------------------------------------------
local function grantProduct(player: Player, key: string)
	local s = sessions[player]
	if not s or not s.Loaded then
		return false
	end
	local data = s.Data
	local now = os.time()
	if key == "Potion" then
		data.PotionUntil = math.max(data.PotionUntil, now) + Config.Shop.PotionDuration
		notify(player, "🧪 Potion x2 activée !", "reward")
	elseif key == "CoinPack" then
		local amount = Config.CoinValue(data, now) * 600
		addCoins(s, amount)
		notify(player, "💰 +" .. Config.Format(amount) .. " pièces !", "reward")
	elseif key == "Tickets" then
		data.Tickets += 5
		notify(player, "🎟️ +5 tickets !", "reward")
	else
		return false
	end
	sync(player)
	saveData(player)
	return true
end

MarketplaceService.ProcessReceipt = function(info)
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	for _, p in Config.Shop.Products do
		if p.ProductId == info.ProductId and p.ProductId ~= 0 then
			if grantProduct(player, p.Key) then
				return Enum.ProductPurchaseDecision.PurchaseGranted
			end
		end
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	if purchased and passId == Config.Shop.VipGamepassId then
		local s = sessions[player]
		if s then
			s.Data.Vip = true
			notify(player, "👑 VIP activé !", "reward")
			sync(player)
		end
	end
end)

---------------------------------------------------------------------
-- Parcelles
---------------------------------------------------------------------
local function setPlotSign(plot: Model, text: string)
	local sign = plot:FindFirstChild("Enseigne")
	local bb = sign and sign:FindFirstChild("Nom")
	local lbl = bb and bb:FindFirstChild("Texte") :: TextLabel?
	if lbl then
		lbl.Text = text
	end
end

local function assignPlot(player: Player): Model?
	for _, plot in plotList do
		if not plotOwner[plot] then
			plotOwner[plot] = player
			plot:SetAttribute("Owner", player.UserId)
			setPlotSign(plot, "Coffre de " .. player.DisplayName)
			player:SetAttribute("Plot", plot.Name)
			return plot
		end
	end
	return nil
end

local function releasePlot(player: Player)
	for plot, owner in plotOwner do
		if owner == player then
			plotOwner[plot] = nil
			plot:SetAttribute("Owner", 0)
			setPlotSign(plot, "Parcelle libre")
		end
	end
end

local function placeCharacter(player: Player)
	local s = sessions[player]
	local char = player.Character
	if not s or not s.Plot or not char then
		return
	end
	local sp = (s.Plot :: Model):FindFirstChild("SpawnPoint") :: BasePart?
	if sp then
		-- regarde vers le coffre
		local chest = (s.Plot :: Model):FindFirstChild("Coffre") :: Model
		local pos = sp.Position + Vector3.new(0, 4, 0)
		local look = chest:GetPivot().Position
		char:PivotTo(CFrame.lookAt(pos, Vector3.new(look.X, pos.Y, look.Z)))
	end
end

---------------------------------------------------------------------
-- Connexion / déconnexion
---------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local coins = Instance.new("NumberValue")
	coins.Name = "Pièces"
	coins.Parent = ls
	local prest = Instance.new("IntValue")
	prest.Name = "Prestige"
	prest.Parent = ls
	ls.Parent = player

	player:SetAttribute("IsAdmin", isAdmin(player))
	local plot = assignPlot(player)
	if not plot then
		notify(player, "Le serveur est plein, plus de parcelle libre :(", "info")
	end

	local data = loadData(player)
	if not player.Parent then
		releasePlot(player)
		return
	end
	if Config.Shop.VipGamepassId ~= 0 then
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, Config.Shop.VipGamepassId)
		end)
		if ok and owns then
			data.Vip = true
		end
	end
	data.Stats.Prestige = data.Prestige
	if #data.Equipped == 0 and next(data.Runes) then
		equipBest(data)
	end
	cleanEquipped(data)

	sessions[player] = {
		Data = data,
		Loaded = true,
		Plot = plot,
		HP = Config.ChestMaxHP(data),
		Pending = {},
		PendingCount = 0,
		DropTimer = 0,
		AutoTimer = 0,
		MeteorTimer = 0,
		Meteors = {},
		HitBucket = Config.Chest.MaxHitsPerSecond,
		Dirty = true,
		SyncAt = 0,
		PlayStart = os.time(),
		Leaderstat = coins,
		PrestigeStat = prest,
	}
	player.CharacterAdded:Connect(function()
		task.wait(0.1)
		placeCharacter(player)
	end)
	placeCharacter(player)
	sync(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

Players.PlayerRemoving:Connect(function(player)
	saveData(player)
	releasePlot(player)
	sessions[player] = nil
end)

game:BindToClose(function()
	for _, p in Players:GetPlayers() do
		task.spawn(saveData, p)
	end
	task.wait(3)
end)

---------------------------------------------------------------------
-- Boucle de jeu
---------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	local meteorsOn = Config.CurrentEvent ~= nil and Config.EventById[Config.CurrentEvent].Meteors == true
	for player, s in sessions do
		if s.Loaded and s.Plot then
			s.HitBucket = math.min(Config.Chest.MaxHitsPerSecond, s.HitBucket + dt * Config.Chest.MaxHitsPerSecond)

			s.DropTimer += dt
			if s.DropTimer >= Config.DropInterval(s.Data) then
				s.DropTimer = 0
				dropCoins(player, 1)
			end

			local auto = Config.Talent(s.Data, "Auto")
			if auto > 0 then
				s.AutoTimer += dt
				if s.AutoTimer >= 1 / auto then
					s.AutoTimer = 0
					hitChest(player, true)
				end
			end

			if meteorsOn then
				s.MeteorTimer += dt
				if s.MeteorTimer >= 25 then
					s.MeteorTimer = 0
					spawnMeteor(player)
				end
			end

			if s.Dirty and now - s.SyncAt > 0.15 then
				sync(player)
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(120)
		for _, p in Players:GetPlayers() do
			task.spawn(saveData, p)
		end
	end
end)

---------------------------------------------------------------------
-- Classement mondial (panneau du hub)
---------------------------------------------------------------------
local boardPart = world:FindFirstChild("Hub"):FindFirstChild("Classement"):FindFirstChild("Classement"):FindFirstChild("Ecran") :: BasePart

local function buildLeaderboardGui()
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ClassementGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.Parent = boardPart

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0.12, 0)
	title.Position = UDim2.new(0, 0, 0.02, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.Text = "🏆 Pièces les plus élevées"
	title.TextScaled = true
	title.TextColor3 = Config.Colors.Gold
	title.Parent = gui
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.Parent = title

	local list = Instance.new("Frame")
	list.Name = "Liste"
	list.Size = UDim2.new(0.9, 0, 0.82, 0)
	list.Position = UDim2.new(0.05, 0, 0.16, 0)
	list.BackgroundTransparency = 1
	list.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.012, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	return list
end

local lbList = buildLeaderboardGui()
local rankColors = { Config.Colors.Gold, Color3.fromRGB(200, 210, 230), Color3.fromRGB(230, 140, 70) }
local nameCache: { [number]: string } = {}

local function renderLeaderboard(entries: { { name: string, value: number } })
	for _, c in lbList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i, e in entries do
		if i > 10 then
			break
		end
		local row = Instance.new("Frame")
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0.088, 0)
		row.BackgroundColor3 = rankColors[i] or Config.Colors.NavyLight
		row.BackgroundTransparency = if i <= 3 then 0.15 else 0.3
		row.Parent = lbList
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.3, 0)
		corner.Parent = row
		local function lbl(text: string, x: number, w: number, align: Enum.TextXAlignment)
			local t = Instance.new("TextLabel")
			t.BackgroundTransparency = 1
			t.Size = UDim2.new(w, 0, 0.8, 0)
			t.Position = UDim2.new(x, 0, 0.1, 0)
			t.Font = Enum.Font.FredokaOne
			t.TextScaled = true
			t.TextColor3 = Color3.new(1, 1, 1)
			t.TextXAlignment = align
			t.Text = text
			t.Parent = row
			local s = Instance.new("UIStroke")
			s.Thickness = 2
			s.Parent = t
		end
		lbl("#" .. i, 0.02, 0.12, Enum.TextXAlignment.Left)
		lbl(e.name, 0.15, 0.5, Enum.TextXAlignment.Left)
		lbl(Config.Format(e.value), 0.65, 0.33, Enum.TextXAlignment.Right)
	end
end

local function refreshLeaderboard()
	local entries = {}
	local ok = false
	if topStore then
		ok = pcall(function()
			local ts = topStore :: OrderedDataStore
			local pages = ts:GetSortedAsync(false, 10)
			for _, item in pages:GetCurrentPage() do
				local userId = tonumber(item.key) or 0
				local name = nameCache[userId]
				if not name then
					local okName, n = pcall(function()
						return Players:GetNameFromUserIdAsync(userId)
					end)
					name = if okName then n else "???"
					nameCache[userId] = name
				end
				table.insert(entries, { name = name :: string, value = 10 ^ (item.value / 1000) })
			end
		end)
	end
	if not ok or #entries == 0 then
		entries = {}
		for p, s in sessions do
			table.insert(entries, { name = p.DisplayName, value = s.Data.TotalCoins })
		end
		table.sort(entries, function(a, b)
			return a.value > b.value
		end)
	end
	renderLeaderboard(entries)
end

task.spawn(function()
	task.wait(5)
	while true do
		refreshLeaderboard()
		task.wait(60)
	end
end)

print("[CoffreInfini] Serveur prêt !")
