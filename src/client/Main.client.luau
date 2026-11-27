--!strict
-- Point d'entrée client : relie GameState, le contrôleur et l'écran de jeu (table 2D ou 3D).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Controllers = script.Parent.Controllers
local ClientSettings = require(Controllers.ClientSettings)
local DeviceProfile = require(Controllers.DeviceProfile)
local Effects = require(Controllers.Effects)
local GameClient = require(Controllers.GameClient)
local LobbyClient = require(Controllers.LobbyClient)
local LobbyView = require(Controllers.LobbyView)
local PlayerDataClient = require(Controllers.PlayerDataClient)
local QuickChat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("QuickChat"))
local QuickChatWheel = require(Controllers.QuickChatWheel)
local TableView = require(Controllers.TableView)
local TutorialClient = require(Controllers.TutorialClient)
local TutorialView = require(Controllers.TutorialView)

-- mobile : pas de joystick ni d'inventaire par-dessus la main, écran en paysage
GuiService.TouchControlsEnabled = false
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function schedule(seconds: number, callback: () -> ()): () -> ()
	local thread = task.delay(seconds, callback)
	return function()
		if coroutine.status(thread) == "suspended" then
			task.cancel(thread)
		end
	end
end

-- Qualité graphique choisie par le joueur (1 à 10), nil si automatique ou illisible.
local function savedQualityLevel(): number?
	local ok, level = pcall(function(): number?
		local quality = UserSettings():GetService("UserGameSettings").SavedQualityLevel
		if quality == Enum.SavedQualitySetting.Automatic then
			return nil
		end
		return quality.Value
	end)
	return if ok then level else nil
end

local initial = table.clone(ClientSettings.DEFAULTS)
initial.viewMode = DeviceProfile.initialMode(savedQualityLevel())
local settings = ClientSettings.new(initial)
local effects = Effects.new(settings)
local view: TableView.TableView
local lobbyView: LobbyView.LobbyView

-- Salon : menu au démarrage, puis la table une fois assis.
local lobby = LobbyClient.new({
	send = function(payload: LobbyClient.LobbyPayload)
		Remotes.LobbyRequest:FireServer(payload)
	end,
	schedule = schedule,
	onChanged = function(model: LobbyClient.LobbyModel)
		lobbyView.render(model)
	end,
})

local client = GameClient.new({
	sendPlay = function(payload: GameClient.PlayPayload)
		Remotes.PlayMove:FireServer(payload)
	end,
	sendPass = function()
		Remotes.Pass:FireServer()
	end,
	schedule = schedule,
	hooks = effects.hooks,
	onChanged = function(model: GameClient.DisplayModel)
		view.render(model)
	end,
})

view = TableView.new(playerGui, {
	onTileTap = function(tileId: number, power: number)
		client.tapTile(tileId, power)
	end,
	onSideChoice = function(side: GameClient.Side)
		client.chooseSide(side)
	end,
	onPass = function()
		client.pressPass()
	end,
	getStatusText = function(): string
		return client.getStatusText(serverNow())
	end,
	onLeave = function()
		lobby.leave()
	end,
}, {
	settings = settings,
	onTileLanded = effects.onTileLanded,
})
effects.setShakeApplier(view.applyShake)

view.render(client.getModel())

-- Tutoriel de 30 s : à la première table, ou depuis « Comment jouer ? » dans le menu.
local tutorialView: TutorialView.TutorialView
local tutorial = TutorialClient.new({
	schedule = schedule,
	onChanged = function(model: TutorialClient.TutorialModel)
		tutorialView.render(model)
	end,
	markSeen = function()
		settings.setTutorialSeen(true)
	end,
})
tutorialView = TutorialView.new(playerGui, {
	onNext = tutorial.next,
	onSkip = tutorial.skip,
})

lobbyView = LobbyView.new(playerGui, {
	onHowToPlay = tutorial.start,
	onPlay = function()
		lobby.play()
	end,
	onCreatePrivate = function()
		lobby.createPrivate()
	end,
	onJoinPrivate = function(typed: string)
		lobby.joinPrivate(typed)
	end,
	onStart = function()
		lobby.start()
	end,
})
lobbyView.render(lobby.getModel())

-- Données sauvegardées : réglages appliqués au chargement, pièces et victoires dans le menu.
local playerData = PlayerDataClient.new({
	settings = settings,
	sendSettings = function(values: PlayerDataClient.SettingsValues)
		Remotes.SaveSettings:FireServer(values)
	end,
	schedule = schedule,
	onSummary = lobbyView.setProfileText,
	onGain = function(coins: number)
		view.showToast(`+{coins} pièces`)
	end,
})
lobbyView.setProfileText(playerData.getSummary())
Remotes.PlayerData.OnClientEvent:Connect(playerData.onPlayerData)

-- Tchatche : la roue envoie l'identifiant d'une phrase ; le serveur renvoie la bulle à toute la table.
QuickChatWheel.new(playerGui, view.hud, function(phraseId: string)
	Remotes.QuickChat:FireServer({ phraseId = phraseId })
end)
Remotes.ChatBubble.OnClientEvent:Connect(function(message: any)
	if typeof(message) ~= "table" then
		return
	end
	local phrase = QuickChat.get(message.phraseId)
	local seat = message.seat
	if phrase == nil or typeof(seat) ~= "number" then
		return
	end
	view.showChatBubble(seat, phrase.text, QuickChat.BUBBLE_SECONDS)
	effects.onChat(phrase.id, seat == client.getModel().mySeat)
end)

Remotes.LobbyState.OnClientEvent:Connect(function(state: LobbyClient.LobbyState)
	lobby.onLobbyState(state)
	if state.status == "seated" then
		tutorial.onSeated(settings.get().tutorialSeen, playerData.isLoaded())
	end
end)
Remotes.GameState.OnClientEvent:Connect(function(gameView: GameClient.ClientView)
	lobby.onTablePhase(gameView.phase)
	client.onGameState(gameView)
end)

-- Détection des appareils lents : en 3D, on mesure quelques secondes ; trop lent -> 2D.
-- Ne remplace jamais un choix fait dans les réglages.
if settings.get().viewMode == "3d" then
	local frameTimes: { number } = {}
	local elapsed = 0
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function(deltaTime: number)
		elapsed += deltaTime
		if elapsed < DeviceProfile.WARMUP_SECONDS then
			return
		end
		table.insert(frameTimes, deltaTime)
		if elapsed < DeviceProfile.WARMUP_SECONDS + DeviceProfile.SAMPLE_SECONDS then
			return
		end
		connection:Disconnect()
		local values = settings.get()
		if values.viewMode == "3d" and not values.viewModeChosen and DeviceProfile.isTooSlow(frameTimes) then
			settings.setViewMode("2d", false)
			view.showToast("Affichage 2D activé pour la fluidité (modifiable dans Réglages)")
		end
	end)
end
