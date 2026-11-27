--!strict
-- Point d'entrée serveur : salon (Jouer, tables privées), tables de jeu, branchement des RemoteEvents.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BotAI = require(Shared.Bot.BotAI)
local QuickChat = require(Shared.QuickChat)
local Remotes = require(Shared.Remotes)
local RulesConfig = require(Shared.Rules.RulesConfig)
local RulesEngine = require(Shared.Rules.RulesEngine)
local TileDefs = require(Shared.Rules.TileDefs)
local DataService = require(script.Parent.Services.DataService)
local GameService = require(script.Parent.GameService)
local ChatService = require(script.Parent.ChatService)
local Lobby = require(script.Parent.Lobby)
local PlayerStats = require(script.Parent.PlayerStats)

local BOT_LEVEL: GameService.BotLevel = "normal"
local MAX_TABLES = 6 -- 4 à 6 tables par serveur (16 à 24 joueurs)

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

local config = RulesConfig.get()
local deck = TileDefs.createDeck(config.maxPip)

local lobby = Lobby.new({
	createTable = function(options: Lobby.TableOptions): Lobby.GameTableApi
		return GameService.new({
			tableId = options.tableId,
			config = config,
			deck = deck,
			rulesEngine = RulesEngine,
			botAI = BotAI,
			botLevel = BOT_LEVEL,
			rng = rng,
			now = now,
			schedule = schedule,
			send = function(player: Player, view: GameService.ClientView)
				Remotes.GameState:FireClient(player, view)
			end,
			onClosed = options.onClosed,
			onMatchEnd = DataService.recordMatch,
			autoFill = not options.isPrivate,
		})
	end,
	send = function(player: Player, state: Lobby.LobbyState)
		Remotes.LobbyState:FireClient(player, state)
	end,
	rng = rng,
	now = now,
	maxTables = MAX_TABLES,
})

-- Tchatche : phrase prédéfinie validée et limitée, puis bulle chez les joueurs de la même table.
local chat = ChatService.new({
	now = now,
	isKnownPhrase = function(id: string): boolean
		return QuickChat.get(id) ~= nil
	end,
})

Remotes.QuickChat.OnServerEvent:Connect(function(player: Player, payload: any)
	local gameTable = lobby.getTable(player.UserId)
	local seat = if gameTable then gameTable.getSeatOf(player.UserId) else nil
	if gameTable == nil or seat == nil then
		return
	end
	local phraseId = chat.handle(player.UserId, payload)
	if phraseId == nil then
		return
	end
	gameTable.forEachHuman(function(member: Player)
		Remotes.ChatBubble:FireClient(member, { seat = seat, phraseId = phraseId })
	end)
end)

-- Sauvegarde : chaque joueur reçoit ses propres données (pièces, stats, réglages).
DataService.start(function(player: Player, data: PlayerStats.PublicData)
	Remotes.PlayerData:FireClient(player, data)
end)

Remotes.SaveSettings.OnServerEvent:Connect(function(player: Player, payload: any)
	DataService.saveSettings(player, payload)
end)

-- Requêtes invalides ignorées sans erreur (validation dans Lobby, GameService et DataService).
Remotes.LobbyRequest.OnServerEvent:Connect(function(player: Player, payload: any)
	lobby.handleRequest(player.UserId, payload)
end)

Remotes.PlayMove.OnServerEvent:Connect(function(player: Player, payload: any)
	local gameTable = lobby.getTable(player.UserId)
	if gameTable then
		gameTable.handlePlay(player.UserId, payload)
	end
end)

Remotes.Pass.OnServerEvent:Connect(function(player: Player, payload: any)
	local gameTable = lobby.getTable(player.UserId)
	if gameTable then
		gameTable.handlePass(player.UserId, payload)
	end
end)

local function onPlayerAdded(player: Player)
	lobby.playerJoined(player, player.UserId, player.DisplayName)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player: Player)
	lobby.playerLeft(player.UserId)
	chat.forget(player.UserId)
end)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end
