-- GameServer : logique du jeu côté serveur (données, coffre, pièces, achats, prestige...)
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
-- Construction de la map
---------------------------------------------------------------------
local world, chestModel = MapBuilder.Build()
local chestPos = chestModel:GetPivot().Position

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
local Collect = remote("Collect")
local SpawnCoins = remote("SpawnCoins")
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
	return data
end

type Session = {
	Data: Config.Data,
	Loaded: boolean,
	HP: number,
	Pending: { [string]: number }, -- id -> valeur des pièces au sol
	PendingCount: number,
	DropTimer: number,
	AutoTimer: number,
	HitBucket: number,
	Dirty: boolean,
	SyncAt: number,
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
			return (store :: DataStore):GetAsync("p_" .. player.UserId)
		end)
		if ok then
			return reconcile(res)
		end
		task.wait(0.5)
	end
	warn("[CoffreInfini] Chargement impossible pour", player.Name)
	return defaultData()
end

local function saveData(player: Player)
	local s = sessions[player]
	if not s or not s.Loaded or not store then
		return
	end
	local data = s.Data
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
-- Synchronisation vers le client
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
	s.Data.Coins += amount
	s.Data.TotalCoins += amount
	addStat(s, "Collected", amount)
end

---------------------------------------------------------------------
-- Coffre & pièces
---------------------------------------------------------------------
local function dropCoins(player: Player, count: number, ignoreLimit: boolean?)
	local s = sessions[player]
	if not s or not s.Loaded then
		return
	end
	local data = s.Data
	local limit = Config.CoinLimit(data)
	if ignoreLimit then
		limit += count
	end
	local now = os.time()
	local value = Config.CoinValue(data, now)
	local jackpot = Config.JackpotChance(data)
	local batch = {}
	for _ = 1, count do
		if s.PendingCount >= limit then
			break
		end
		local id = HttpService:GenerateGUID(false):sub(1, 8)
		local golden = math.random() < jackpot
		local v = if golden then value * Config.Chest.JackpotMultiplier else value
		s.Pending[id] = v
		s.PendingCount += 1
		table.insert(batch, { id, v, golden })
	end
	if #batch > 0 then
		SpawnCoins:FireClient(player, batch)
		markDirty(player)
	end
end

local function hitChest(player: Player, isAuto: boolean)
	local s = sessions[player]
	if not s or not s.Loaded then
		return
	end
	local data = s.Data
	local dmg = Config.UpgradeValue(data, "Power")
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
	ChestFx:FireClient(player, dmg, crit, broke)
	markDirty(player)
end

HitChest.OnServerEvent:Connect(function(player: Player)
	local s = sessions[player]
	if not s or not s.Loaded then
		return
	end
	-- anti auto-clicker abusif
	if s.HitBucket < 1 then
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or (hrp.Position - chestPos).Magnitude > Config.Chest.MaxHitDistance then
		return
	end
	s.HitBucket -= 1
	hitChest(player, false)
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
		if n > 200 then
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
-- Actions du joueur (achats, prestige, talents, runes, quêtes)
---------------------------------------------------------------------
local Actions = {}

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
	if data.Coins < cost then
		return false, "Il te faut " .. Config.Format(cost) .. " pièces"
	end
	local tickets = Config.PrestigeTickets(data.Prestige)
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
		return false, "Débloque d'abord " .. Config.TalentById[t.Requires].Name
	end
	if data.Tickets < t.Cost then
		return false, "Pas assez de tickets"
	end
	data.Tickets -= t.Cost
	data.Talents[id] = lvl + 1
	return true
end

function Actions.RollRune(player: Player, s: Session)
	local data = s.Data
	local cost = Config.RuneRollCost(data.Prestige)
	if data.Coins < cost then
		return false, "Il te faut " .. Config.Format(cost) .. " pièces"
	end
	data.Coins -= cost
	local luck = Config.RuneLuck(data)
	local total = 0
	local weights = {}
	for i, r in Config.Rarities do
		local w = if i == 1 then r.Weight else r.Weight * luck
		weights[i] = w
		total += w
	end
	local roll = math.random() * total
	local picked = Config.Rarities[1]
	for i, r in Config.Rarities do
		roll -= weights[i]
		if roll <= 0 then
			picked = r
			break
		end
	end
	data.Runes[picked.Id] = (data.Runes[picked.Id] or 0) + 1
	addStat(s, "RunesRolled", 1)
	return true, picked.Id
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
		-- environ 10 minutes de gains : 1 pièce / seconde * 600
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

	local data = loadData(player)
	if not player.Parent then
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

	sessions[player] = {
		Data = data,
		Loaded = true,
		HP = Config.ChestMaxHP(data),
		Pending = {},
		PendingCount = 0,
		DropTimer = 0,
		AutoTimer = 0,
		HitBucket = Config.Chest.MaxHitsPerSecond,
		Dirty = true,
		SyncAt = 0,
		Leaderstat = coins,
		PrestigeStat = prest,
	}
	sync(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

Players.PlayerRemoving:Connect(function(player)
	saveData(player)
	sessions[player] = nil
end)

game:BindToClose(function()
	if RunService:IsStudio() then
		task.wait(1)
	end
	for _, p in Players:GetPlayers() do
		task.spawn(saveData, p)
	end
	task.wait(3)
end)

-- Le client demande une synchro complète quand il est prêt
function Actions.Ready(player: Player, s: Session)
	return true
end

---------------------------------------------------------------------
-- Boucle de jeu : chutes automatiques, frappes auto, synchro
---------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for player, s in sessions do
		if s.Loaded then
			-- recharge du seau anti-triche
			s.HitBucket = math.min(Config.Chest.MaxHitsPerSecond, s.HitBucket + dt * Config.Chest.MaxHitsPerSecond)

			-- chutes automatiques
			s.DropTimer += dt
			local interval = Config.UpgradeValue(s.Data, "Speed")
			if s.DropTimer >= interval then
				s.DropTimer = 0
				dropCoins(player, 1)
			end

			-- main fantôme (talent)
			local auto = Config.Talent(s.Data, "Auto")
			if auto > 0 then
				s.AutoTimer += dt
				if s.AutoTimer >= 1 / auto then
					s.AutoTimer = 0
					hitChest(player, true)
				end
			end

			if s.Dirty and now - s.SyncAt > 0.15 then
				sync(player)
			end
		end
	end
end)

-- Sauvegarde automatique toutes les 2 minutes
task.spawn(function()
	while true do
		task.wait(120)
		for _, p in Players:GetPlayers() do
			task.spawn(saveData, p)
		end
	end
end)

---------------------------------------------------------------------
-- Classement mondial (panneau "Classement")
---------------------------------------------------------------------
local boardPart = world:FindFirstChild("Panneaux"):FindFirstChild("Classement"):FindFirstChild("Ecran") :: BasePart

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
	title.Size = UDim2.new(1, 0, 0.13, 0)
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
	list.Size = UDim2.new(0.9, 0, 0.8, 0)
	list.Position = UDim2.new(0.05, 0, 0.17, 0)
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
			local pages = (topStore :: OrderedDataStore):GetSortedAsync(false, 10)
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
		-- Hors ligne / Studio sans API : classement du serveur actuel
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
