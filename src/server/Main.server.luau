--!strict
-- Point d'entrée serveur : crée les tables, place les joueurs, relie les RemoteEvents.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BotAI = require(Shared.Bot.BotAI)
local Remotes = require(Shared.Remotes)
local RulesConfig = require(Shared.Rules.RulesConfig)
local RulesEngine = require(Shared.Rules.RulesEngine)
local TileDefs = require(Shared.Rules.TileDefs)
local GameService = require(script.Parent.GameService)

-- TODO (étape matchmaking) : niveau choisi par table (ex. tonton en table privée)
local BOT_LEVEL: GameService.BotLevel = "normal"

local random = Random.new()

local function rng(min: number, max: number): number
	return random:NextInteger(min, max)
end

local function now(): number
	return workspace:GetServerTimeNow()
end

local function schedule(seconds: number, callback: () -> ()): () -> ()
	local thread = task.delay(seconds, callback)
	return function()
		-- n'annule que s'il attend encore (jamais le thread en cours)
		if coroutine.status(thread) == "suspended" then
			task.cancel(thread)
		end
	end
end

local function send(player: Player, view: GameService.ClientView)
	Remotes.GameState:FireClient(player, view)
end

local config = RulesConfig.get()
local deck = TileDefs.createDeck(config.maxPip)

local tables: { GameService.GameTable } = {}
local tableOfUser: { [number]: GameService.GameTable } = {}
local tableCounter = 0

local function createTable(): GameService.GameTable
	tableCounter += 1
	local gameTable: GameService.GameTable
	gameTable = GameService.new({
		tableId = `T{tableCounter}`,
		config = config,
		deck = deck,
		rulesEngine = RulesEngine,
		botAI = BotAI,
		botLevel = BOT_LEVEL,
		rng = rng,
		now = now,
		schedule = schedule,
		send = send,
		onClosed = function()
			local index = table.find(tables, gameTable)
			if index then
				table.remove(tables, index)
			end
		end,
	})
	table.insert(tables, gameTable)
	return gameTable
end

local function seatPlayer(player: Player)
	local userId = player.UserId
	local name = player.DisplayName

	-- reprise d'une place après déconnexion
	for _, gameTable in tables do
		if gameTable.hasReservedSeat(userId) and gameTable.addPlayer(player, userId, name) then
			tableOfUser[userId] = gameTable
			return
		end
	end

	-- TODO (étape UI) : remplacer par le bouton « Jouer » et les tables privées
	for _, gameTable in tables do
		if gameTable.isJoinable() and gameTable.addPlayer(player, userId, name) then
			tableOfUser[userId] = gameTable
			return
		end
	end

	local gameTable = createTable()
	if gameTable.addPlayer(player, userId, name) then
		tableOfUser[userId] = gameTable
	end
end

local function onPlayerRemoving(player: Player)
	local gameTable = tableOfUser[player.UserId]
	tableOfUser[player.UserId] = nil
	if gameTable then
		gameTable.removePlayer(player.UserId)
	end
end

-- Requêtes invalides ignorées sans erreur (validation dans GameService).
Remotes.PlayMove.OnServerEvent:Connect(function(player: Player, payload: any)
	local gameTable = tableOfUser[player.UserId]
	if gameTable then
		gameTable.handlePlay(player.UserId, payload)
	end
end)

Remotes.Pass.OnServerEvent:Connect(function(player: Player, payload: any)
	local gameTable = tableOfUser[player.UserId]
	if gameTable then
		gameTable.handlePass(player.UserId, payload)
	end
end)

Players.PlayerAdded:Connect(seatPlayer)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	seatPlayer(player)
end
