--!strict
-- Sauvegarde des joueurs avec ProfileStore (verrou de session : un seul serveur à la fois par joueur).
-- Les calculs (stats, pièces, réglages) sont dans PlayerStats, testé sous Lune.
-- Sans accès aux DataStores (Studio non configuré), ProfileStore utilise tout seul un stockage simulé.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local JewelCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JewelCatalog"))
local PlayerStats = require(script.Parent.Parent.PlayerStats)
local ProfileStore = require(script.Parent.Parent.Packages.ProfileStore)

local STORE_NAME = "PlayerData_v1"
local SETTINGS_MIN_INTERVAL = 0.5 -- secondes entre deux sauvegardes de réglages d'un même joueur
local SHOP_MIN_INTERVAL = 0.5 -- secondes entre deux achats d'un même joueur
local PACK_MIN_INTERVAL = 1 -- secondes entre deux ouvertures de sac

export type OnData = (player: Player, data: PlayerStats.PublicData) -> ()

local DataService = {}

local store = ProfileStore.New(STORE_NAME, PlayerStats.template())
local profiles: { [Player]: any } = {}
local lastSettingsSave: { [Player]: number } = {}
local lastShopRequest: { [Player]: number } = {}
local lastPackRequest: { [Player]: number } = {}
local random = Random.new()
local onData: OnData = function(_player: Player, _data: PlayerStats.PublicData) end

local function profileKey(userId: number): string
	return `Player_{userId}`
end

local function loadProfile(player: Player)
	local profile = store:StartSessionAsync(profileKey(player.UserId), {
		Cancel = function(): boolean
			return player.Parent ~= Players
		end,
	})
	if profile == nil then
		-- serveur en difficulté ou session impossible : mieux vaut réessayer que jouer sans sauvegarde
		if player.Parent == Players then
			player:Kick("Impossible de charger tes données. Reviens dans un instant.")
		end
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile()
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		lastSettingsSave[player] = nil
		lastShopRequest[player] = nil
		lastPackRequest[player] = nil
		if player.Parent == Players then
			player:Kick("Ta partie a été ouverte sur un autre serveur. Reconnecte-toi.")
		end
	end)

	if player.Parent == Players then
		profiles[player] = profile
		onData(player, PlayerStats.publicView(profile.Data))
	else
		profile:EndSession()
	end
end

local function activeData(player: Player): PlayerStats.ProfileData?
	local profile = profiles[player]
	if profile and profile:IsActive() then
		return profile.Data
	end
	return nil
end

-- À appeler une fois au démarrage du serveur.
function DataService.start(callback: OnData)
	onData = callback
	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(loadProfile, player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		local profile = profiles[player]
		if profile then
			profile:EndSession()
		end
	end)
	for _, player in Players:GetPlayers() do
		if profiles[player] == nil then
			task.spawn(loadProfile, player)
		end
	end
end

-- Fin de partie (GameService.onMatchEnd) : stats et pièces des joueurs encore présents.
function DataService.recordMatch(result: PlayerStats.MatchResult, seatUserIds: { [number]: number }, scores: { number })
	for userId, info in PlayerStats.matchInfos(result, seatUserIds, scores) do
		local player = Players:GetPlayerByUserId(userId)
		local data = if player then activeData(player) else nil
		if player and data then
			local gained = PlayerStats.recordMatch(data, info)
			onData(player, PlayerStats.publicView(data, gained))
		end
	end
end

-- Réglages envoyés par le client : validés, et pas plus d'une sauvegarde par demi-seconde.
function DataService.saveSettings(player: Player, payload: any): boolean
	local data = activeData(player)
	if data == nil then
		return false
	end
	local now = os.clock()
	local last = lastSettingsSave[player]
	if last and now - last < SETTINGS_MIN_INTERVAL then
		return false
	end
	local settings = PlayerStats.validateSettings(
		payload,
		data.ownedCloths,
		JewelCatalog.unlockedSet(data.stats),
		data.ownedFinishers
	)
	if settings == nil then
		return false
	end
	lastSettingsSave[player] = now
	data.settings = settings
	return true
end

-- Achat en pièces : { clothId: string } ou { finisherId: string }.
-- Requête invalide ou trop rapprochée ignorée sans erreur.
function DataService.buyCloth(player: Player, payload: any): PlayerStats.BuyResult?
	local data = activeData(player)
	if data == nil or typeof(payload) ~= "table" then
		return nil
	end
	local clothId = rawget(payload, "clothId")
	local finisherId = rawget(payload, "finisherId")
	if typeof(clothId) ~= "string" and typeof(finisherId) ~= "string" then
		return nil
	end
	local now = os.clock()
	local last = lastShopRequest[player]
	if last and now - last < SHOP_MIN_INTERVAL then
		return nil
	end
	lastShopRequest[player] = now
	local result: PlayerStats.BuyResult
	if typeof(finisherId) == "string" then
		local entry = FinisherCatalog.BY_ID[finisherId]
		local onSale = entry ~= nil and FinisherCatalog.isOnSale(entry, os.time())
		result = PlayerStats.buyFinisher(data, entry, onSale)
	else
		result = PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID[clothId])
	end
	if result == "ok" then
		onData(player, PlayerStats.publicView(data))
	end
	return result
end

-- Nappe achetée en Robux (Game Pass vérifié par ShopService). Renvoie true si le profil est chargé.
function DataService.grantCloth(player: Player, clothId: string): boolean
	local data = activeData(player)
	if data == nil or not ClothCatalog.isValid(clothId) then
		return false
	end
	if PlayerStats.grantCloth(data, clothId) then
		onData(player, PlayerStats.publicView(data))
	end
	return true
end

-- Ouvre un sac madras (gratuit, gagné en jouant) ; le tirage se fait ici, jamais chez le client.
function DataService.openPack(player: Player): { PlayerStats.PackReward }?
	local data = activeData(player)
	if data == nil then
		return nil
	end
	local now = os.clock()
	local last = lastPackRequest[player]
	if last and now - last < PACK_MIN_INTERVAL then
		return nil
	end
	lastPackRequest[player] = now
	local pool: PlayerStats.PackPool = { cloths = {}, finishers = {} }
	for _, cloth in ClothCatalog.LIST do
		if cloth.price.kind == "coins" then
			table.insert(pool.cloths, cloth.id)
		end
	end
	for _, entry in FinisherCatalog.LIST do
		if entry.price.kind == "coins" then
			table.insert(pool.finishers, entry.id)
		end
	end
	local rewards = PlayerStats.openPack(data, pool, function(min: number, max: number): number
		return random:NextInteger(min, max)
	end)
	if rewards then
		onData(player, PlayerStats.publicView(data))
	end
	return rewards
end

-- STUDIO UNIQUEMENT (branché par Main.server si RunService:IsStudio()) : tous les bijoux et des pièces.
DataService.STUDIO_COINS = 1000
function DataService.debugBoost(player: Player): boolean
	local data = activeData(player)
	if data == nil then
		return false
	end
	local goals: { [string]: number } = {}
	for _, jewel in JewelCatalog.LIST do
		goals[jewel.stat] = math.max(goals[jewel.stat] or 0, jewel.goal)
	end
	PlayerStats.studioBoost(data, goals, DataService.STUDIO_COINS)
	onData(player, PlayerStats.publicView(data))
	return true
end

-- Coup final acheté en Robux (Game Pass vérifié par ShopService). Renvoie true si le profil est chargé.
function DataService.grantFinisher(player: Player, finisherId: string): boolean
	local data = activeData(player)
	if data == nil or not FinisherCatalog.isValid(finisherId) then
		return false
	end
	if PlayerStats.grantFinisher(data, finisherId) then
		onData(player, PlayerStats.publicView(data))
	end
	return true
end

-- Coup final choisi par un joueur (vu par toute la table) ; celui par défaut s'il n'est plus valide.
function DataService.getFinisher(userId: number): string?
	local player = Players:GetPlayerByUserId(userId)
	local data = if player then activeData(player) else nil
	if data == nil then
		return nil
	end
	local id = data.settings.finisher
	if FinisherCatalog.isValid(id) and data.ownedFinishers[id] then
		return id
	end
	return FinisherCatalog.DEFAULT_ID
end

-- Bijou porté par un joueur (vu par toute la table) ; nil si aucun ou s'il n'est plus valide.
function DataService.getJewel(userId: number): string?
	local player = Players:GetPlayerByUserId(userId)
	local data = if player then activeData(player) else nil
	if data == nil then
		return nil
	end
	local entry = JewelCatalog.get(data.settings.jewel)
	if entry == nil or not JewelCatalog.isUnlocked(entry, data.stats) then
		return nil
	end
	return entry.id
end

return DataService
