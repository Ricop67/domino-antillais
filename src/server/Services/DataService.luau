--!strict
-- Sauvegarde des joueurs avec ProfileStore (verrou de session : un seul serveur à la fois par joueur).
-- Les calculs (stats, pièces, réglages) sont dans PlayerStats, testé sous Lune.
-- Sans accès aux DataStores (Studio non configuré), ProfileStore utilise tout seul un stockage simulé.

local Players = game:GetService("Players")

local PlayerStats = require(script.Parent.Parent.PlayerStats)
local ProfileStore = require(script.Parent.Parent.Packages.ProfileStore)

local STORE_NAME = "PlayerData_v1"
local SETTINGS_MIN_INTERVAL = 0.5 -- secondes entre deux sauvegardes de réglages d'un même joueur

export type OnData = (player: Player, data: PlayerStats.PublicData) -> ()

local DataService = {}

local store = ProfileStore.New(STORE_NAME, PlayerStats.template())
local profiles: { [Player]: any } = {}
local lastSettingsSave: { [Player]: number } = {}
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
	local settings = PlayerStats.validateSettings(payload)
	if settings == nil then
		return false
	end
	lastSettingsSave[player] = now
	data.settings = settings
	return true
end

return DataService
