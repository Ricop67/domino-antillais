--!strict
-- Point d'entrée client : relie GameState, le contrôleur et l'écran de jeu (table 2D ou 3D).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local PackOdds = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PackOdds"))
local JewelCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JewelCatalog"))
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Controllers = script.Parent.Controllers
local ClientSettings = require(Controllers.ClientSettings)
local DeviceProfile = require(Controllers.DeviceProfile)
local Effects = require(Controllers.Effects)
local FinisherClient = require(Controllers.FinisherClient)
local FinisherView = require(Controllers.FinisherView)
local GameClient = require(Controllers.GameClient)
local PackClient = require(Controllers.PackClient)
local PackView = require(Controllers.PackView)
local JewelClient = require(Controllers.JewelClient)
local JewelView = require(Controllers.JewelView)
local LobbyClient = require(Controllers.LobbyClient)
local LobbyView = require(Controllers.LobbyView)
local PlayerDataClient = require(Controllers.PlayerDataClient)
local QuickChat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("QuickChat"))
local QuickChatWheel = require(Controllers.QuickChatWheel)
local ShopClient = require(Controllers.ShopClient)
local ShopView = require(Controllers.ShopView)
local TableView = require(Controllers.TableView)
local TutorialClient = require(Controllers.TutorialClient)
local TutorialView = require(Controllers.TutorialView)

-- mobile : pas de joystick ni d'inventaire par-dessus la main, écran en paysage
GuiService.TouchControlsEnabled = false
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local JEWEL_TOAST_DELAY = 2.5 -- secondes après « +N pièces »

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
local playerData: PlayerDataClient.PlayerDataClient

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
	getOwnedCloths = function(): { [string]: boolean }
		return if playerData then playerData.getOwnedCloths() else {}
	end,
}, {
	settings = settings,
	onTileLanded = effects.onTileLanded,
	onTableBreak = effects.onTableBreak,
	playFinisherSound = effects.playFinisher,
	sendLook = function(yaw: number, pitch: number)
		Remotes.Look:FireServer({ yaw = yaw, pitch = pitch })
	end,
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

-- Boutique : nappes en pièces (gagnées en jouant) ou en Robux (Game Pass) ; le serveur valide tout.
local shopView: ShopView.ShopView
local shop = ShopClient.new({
	catalog = ClothCatalog.LIST,
	defaultId = ClothCatalog.DEFAULT_ID,
	getEquipped = function(): string
		return ClothCatalog.get(settings.get().cloth).id
	end,
	equip = function(clothId: string)
		settings.setCloth(clothId)
	end,
	sendBuy = function(clothId: string)
		Remotes.ShopRequest:FireServer({ clothId = clothId })
	end,
	promptRobux = function(gamePassId: number)
		MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, gamePassId)
	end,
	schedule = schedule,
	onChanged = function(model: ShopClient.ShopModel)
		shopView.render(model)
	end,
})
shopView = ShopView.new(playerGui, {
	onTap = shop.tap,
	onClose = shop.close,
})
shopView.render(shop.getModel())
settings.onChanged(function()
	shop.refresh()
end)

-- Bijoux en or : récompenses d'exploits (stats sauvegardées), portés au poignet de la main 3D.
local jewelView: JewelView.JewelView
local jewels = JewelClient.new({
	catalog = JewelCatalog,
	getStats = function(): any?
		return if playerData then playerData.getStats() else nil
	end,
	getEquipped = function(): string
		return settings.get().jewel
	end,
	equip = function(jewelId: string)
		settings.setJewel(jewelId)
	end,
	schedule = schedule,
	onChanged = function(model: JewelClient.JewelModel)
		jewelView.render(model)
		if lobbyView then
			lobbyView.setJewelsNew(model.hasNew)
		end
	end,
})
jewelView = JewelView.new(playerGui, {
	onTap = jewels.tap,
	onClose = jewels.close,
})
jewelView.render(jewels.getModel())

-- Coups finals : choisir, acheter (pièces gagnées en jouant ou Game Pass), voir sur la table.
local finisherView: FinisherView.FinisherView
local finishers: FinisherClient.FinisherClient
finishers = FinisherClient.new({
	catalog = FinisherCatalog,
	now = os.time,
	getEquipped = function(): string
		return settings.get().finisher
	end,
	equip = function(finisherId: string)
		settings.setFinisher(finisherId)
	end,
	sendBuy = function(finisherId: string)
		Remotes.ShopRequest:FireServer({ finisherId = finisherId })
	end,
	promptRobux = function(gamePassId: number)
		MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, gamePassId)
	end,
	preview = function(finisherId: string): boolean
		local started = view.previewFinisher(finisherId, function()
			lobbyView.setSuppressed(false)
			finishers.open()
		end)
		if started then
			finishers.close()
			lobbyView.setSuppressed(true)
		end
		return started
	end,
	schedule = schedule,
	onChanged = function(model: FinisherClient.FinisherModel)
		finisherView.render(model)
	end,
})
finisherView = FinisherView.new(playerGui, {
	onTap = finishers.tap,
	onWatch = finishers.watch,
	onClose = finishers.close,
})
finisherView.render(finishers.getModel())
settings.onChanged(function()
	finishers.refresh()
end)

-- Sacs madras : gratuits, gagnés en jouant ; le serveur tire au sort, les chances sont affichées.
local packView: PackView.PackView
local packs = PackClient.new({
	odds = PackOdds.LIST,
	nameOf = function(kind: string, id: string): string
		return if kind == "cloth" then ClothCatalog.get(id).name else FinisherCatalog.get(id).name
	end,
	sendOpen = function()
		Remotes.PackRequest:FireServer()
	end,
	schedule = schedule,
	onChanged = function(model: PackClient.PackModel)
		packView.render(model)
		if lobbyView then
			lobbyView.setPacks(model.packs)
		end
	end,
})
packView = PackView.new(playerGui, {
	onOpen = packs.tapOpen,
	onClose = packs.close,
})
packView.render(packs.getModel())
Remotes.PackResult.OnClientEvent:Connect(packs.onResult)

lobbyView = LobbyView.new(playerGui, {
	onHowToPlay = tutorial.start,
	onShop = shop.open,
	onJewels = jewels.open,
	onFinishers = finishers.open,
	onPacks = packs.open,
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
playerData = PlayerDataClient.new({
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
Remotes.PlayerData.OnClientEvent:Connect(function(data: PlayerDataClient.PublicData)
	local statsBefore = playerData.getStats()
	playerData.onPlayerData(data)
	shop.onPlayerData(data)
	finishers.onPlayerData(data :: any)
	packs.onPlayerData(data.packs)
	local unlocked = jewels.onStats(statsBefore, data.stats)
	if #unlocked > 0 then
		-- après le toast des pièces gagnées
		task.delay(JEWEL_TOAST_DELAY, function()
			view.showToast(`Nouveau bijou en or : {JewelClient.joinNames(unlocked)} ! (menu › Bijoux en or)`)
		end)
	end
end)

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

-- Tête qui tourne : où regardent les autres joueurs de ma table (le serveur a validé et borné).
Remotes.LookState.OnClientEvent:Connect(function(message: any)
	if typeof(message) ~= "table" then
		return
	end
	local seat, yaw, pitch = message.seat, message.yaw, message.pitch
	if typeof(seat) == "number" and typeof(yaw) == "number" and typeof(pitch) == "number" then
		view.applyLook(seat, yaw, pitch)
	end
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

-- Raccourcis de test, UNIQUEMENT dans Roblox Studio (le serveur ne les écoute pas ailleurs) :
-- F2 = tous les bijoux + 1000 pièces ; F3 = coup final (un seul domino, qui fait gagner la partie).
if RunService:IsStudio() then
	local STUDIO_MESSAGES = {
		boost = {
			ok = "Studio : tous les bijoux débloqués, +1000 pièces",
			fail = "Studio : données pas encore chargées",
		},
		finisher = {
			ok = "Studio : coup final prêt ! Touche ton domino dans l'or",
			fail = "Studio : F3 marche en pleine partie, après le premier domino posé",
		},
	}
	local galleryIndex = 0
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.F2 then
			Remotes.StudioDebug:FireServer({ action = "boost" })
		elseif input.KeyCode == Enum.KeyCode.F3 then
			Remotes.StudioDebug:FireServer({ action = "finisher" })
		elseif input.KeyCode == Enum.KeyCode.F4 then
			-- galerie : chaque appui joue le coup final suivant sur la table (hors partie en cours)
			galleryIndex = galleryIndex % #FinisherCatalog.LIST + 1
			local entry = FinisherCatalog.LIST[galleryIndex]
			if view.previewFinisher(entry.id, function() end) then
				print(`[Studio] Galerie : {entry.name}`)
			else
				view.showToast("Studio : F4 marche en 3D, hors partie en cours (menu ou fin de partie)")
			end
		end
	end)
	Remotes.StudioDebugResult.OnClientEvent:Connect(function(result: any)
		local messages = if typeof(result) == "table" then STUDIO_MESSAGES[result.action] else nil
		if messages then
			view.showToast(if result.ok then messages.ok else messages.fail)
		end
	end)
	view.showToast("Studio : F2 = tout débloquer, F3 = coup final, F4 = galerie des coups finals")
end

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
