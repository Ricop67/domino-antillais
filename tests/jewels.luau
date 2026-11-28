--!strict
-- Tests des bijoux en or sous Lune : lune run tests/jewels
-- Catalogue, déblocage par les stats, bijou porté validé par le serveur, diffusion à la table
-- (GameService -> GameClient), et JewelClient (écran Bijoux) avec horloge virtuelle.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local ClothCatalog = require("../src/shared/ClothCatalog")
local GameClient = require("../src/client/Controllers/GameClient")
local GameService = require("../src/server/GameService")
local JewelCatalog = require("../src/shared/JewelCatalog")
local JewelClient = require("../src/client/Controllers/JewelClient")
local PlayerDataClient = require("../src/client/Controllers/PlayerDataClient")
local PlayerStats = require("../src/server/PlayerStats")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
local makeRng = require("./lib/Rng")

local passed, failed = 0, 0

local function test(name: string, body: () -> ())
	local ok, err = pcall(body)
	if ok then
		passed += 1
		print(`  ok     {name}`)
	else
		failed += 1
		print(`  ÉCHEC  {name}\n         {err}`)
	end
end

local function expect(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(`{label} : attendu {expected}, obtenu {actual}`, 2)
	end
end

local function statsWith(values: { [string]: number }): PlayerStats.Stats
	local stats = PlayerStats.template().stats
	for key, value in values do
		(stats :: any)[key] = value
	end
	return stats
end

local VALID_SETTINGS = {
	viewMode = "3d",
	viewModeChosen = false,
	effectsEnabled = true,
	shakeLevel = "soft",
	soundEnabled = true,
	tutorialSeen = true,
	cloth = "klasik",
}

local function withJewel(jewel: any): { [string]: any }
	local payload = table.clone(VALID_SETTINGS) :: { [string]: any }
	payload.jewel = jewel
	return payload
end

print("Catalogue")

test("bijoux : identifiants uniques, objectifs entiers positifs, stats sauvegardées existantes", function()
	local template = PlayerStats.template().stats :: any
	local seen = {}
	for _, jewel in JewelCatalog.LIST do
		assert(not seen[jewel.id], `{jewel.id} : unique`)
		seen[jewel.id] = true
		assert(jewel.id ~= JewelCatalog.NONE, "jamais l'identifiant « aucun »")
		assert(jewel.goal > 0 and jewel.goal == math.floor(jewel.goal), `{jewel.id} : objectif entier`)
		assert(typeof(template[jewel.stat]) == "number", `{jewel.id} : stat {jewel.stat} sauvegardée`)
		assert(jewel.rows >= 1 and jewel.rows <= 3, `{jewel.id} : 1 à 3 rangs (téléphones modestes)`)
		assert(#jewel.name > 0 and #jewel.condition > 0, `{jewel.id} : nom et condition`)
		expect(JewelCatalog.get(jewel.id), jewel, `{jewel.id} : retrouvé`)
	end
	assert(#JewelCatalog.LIST >= 4, "plusieurs récompenses")
	expect(JewelCatalog.get(JewelCatalog.NONE), nil, "aucun bijou")
	expect(JewelCatalog.get("rolex"), nil, "inconnu")
	expect(JewelCatalog.get(nil), nil, "nil")
end)

test("le premier bijou se gagne vite (quelques victoires)", function()
	local first = JewelCatalog.LIST[1]
	expect(first.stat, "matchesWon", "premier bijou : victoires")
	assert(first.goal <= 5, "atteignable dès la première séance")
end)

test("déblocage par les stats, avancement plafonné à l'objectif", function()
	local gourmette = JewelCatalog.BY_ID.gourmette
	local stats = statsWith({ matchesWon = 2 })
	expect(JewelCatalog.isUnlocked(gourmette, stats), false, "2 victoires")
	local current, goal = JewelCatalog.progress(gourmette, stats)
	expect(current, 2, "avancement")
	expect(goal, 3, "objectif")
	stats.matchesWon = 40
	expect(JewelCatalog.isUnlocked(gourmette, stats), true, "40 victoires")
	expect((JewelCatalog.progress(gourmette, stats)), 3, "plafonné")
	local set = JewelCatalog.unlockedSet(stats)
	expect(set.gourmette, true, "dans l'ensemble")
	expect(set.forsa, nil, "50 victoires pas encore")
end)

test("stats absentes ou abîmées : rien de débloqué, sans erreur", function()
	for _, bad in { nil, "texte", 12, {}, { matchesWon = "beaucoup" } } :: { any } do
		expect(next(JewelCatalog.unlockedSet(bad)), nil, `stats {bad}`)
	end
end)

test("bijoux nouveaux entre deux fins de partie", function()
	local before = statsWith({ matchesWon = 2, capots = 0 })
	local after = statsWith({ matchesWon = 3, capots = 1 })
	local fresh = JewelCatalog.newlyUnlocked(before, after)
	expect(#fresh, 2, "deux d'un coup")
	expect(fresh[1].id, "gourmette", "ordre du catalogue")
	expect(fresh[2].id, "kapo", "le capot")
	expect(#JewelCatalog.newlyUnlocked(after, after), 0, "rien de neuf")
end)

test("une vraie fin de partie (PlayerStats.recordMatch) débloque la gourmette à la 3e victoire", function()
	local data = PlayerStats.template()
	local win = { won = true, roundsWon = 3, isCochon = false, cochonsInflicted = 2, capot = false }
	for _ = 1, 2 do
		PlayerStats.recordMatch(data, win)
	end
	expect(JewelCatalog.unlockedSet(data.stats).gourmette, nil, "2 victoires")
	PlayerStats.recordMatch(data, win)
	expect(JewelCatalog.unlockedSet(data.stats).gourmette, true, "3 victoires")
end)

print("Serveur : bijou porté")

test("nouveau profil : aucun bijou", function()
	expect(PlayerStats.template().settings.jewel, JewelCatalog.NONE, "modèle")
	expect(ClientSettings.DEFAULTS.jewel, JewelCatalog.NONE, "client")
end)

test("réglages : seul un bijou débloqué peut être porté", function()
	local data = PlayerStats.template()
	local function validate(payload: any): PlayerStats.SavedSettings?
		return PlayerStats.validateSettings(payload, data.ownedCloths, JewelCatalog.unlockedSet(data.stats))
	end
	expect(validate(withJewel("gourmette")), nil, "pas encore gagnée")
	data.stats.matchesWon = 3
	local saved = assert(validate(withJewel("gourmette")), "gagnée")
	expect(saved.jewel, "gourmette", "sauvegardée")
	expect(assert(validate(withJewel("")), "enlever").jewel, "", "aucun bijou toujours permis")
	expect(assert(validate(VALID_SETTINGS), "sans champ").jewel, "", "champ absent = aucun")
	expect(validate(withJewel("forsa")), nil, "50 victoires pas atteintes")
	expect(validate(withJewel("rolex")), nil, "inconnu")
	expect(validate(withJewel(3)), nil, "pas du texte")
	expect(PlayerStats.validateSettings(withJewel("gourmette"), ClothCatalog.BY_ID), nil, "sans liste : refusé")
end)

print("Table : le bijou se voit chez les autres")

type Harness = {
	clock: VirtualClock.Clock,
	gameTable: GameService.GameTable,
	views: { [number]: GameService.ClientView }, -- dernier envoi par userId
	clientModel: GameClient.DisplayModel?,
}

local function noopHooks(): GameClient.Hooks
	return {
		onDeal = function() end,
		onTurnStart = function() end,
		onTilePlaced = function() end,
		onPass = function() end,
		onBoude = function() end,
		onInvalidTap = function() end,
		onRoundEnd = function() end,
		onMatchEnd = function() end,
	}
end

local function newTable(jewels: { [number]: string }): Harness
	local clock = VirtualClock.new()
	local h: Harness = { clock = clock, gameTable = nil :: any, views = {}, clientModel = nil }
	local client = GameClient.new({
		sendPlay = function() end,
		sendPass = function() end,
		schedule = clock.schedule,
		hooks = noopHooks(),
		onChanged = function(model: GameClient.DisplayModel)
			h.clientModel = model
		end,
	})
	h.gameTable = GameService.new({
		tableId = "T1",
		config = RulesConfig.get(),
		deck = TileDefs.createDeck(6),
		rulesEngine = RulesEngine,
		botAI = BotAI,
		botLevel = "normal",
		rng = makeRng(7),
		now = clock.now,
		schedule = clock.schedule,
		send = function(player: any, view: GameService.ClientView)
			h.views[player.userId] = view
			if player.userId == 1 then
				client.onGameState(view :: any)
			end
		end,
		getJewel = function(userId: number): string?
			return jewels[userId]
		end,
	})
	return h
end

test("vue de la table : bijou et avatar des humains, rien pour les bots", function()
	local h = newTable({ [1] = "gourmette", [2] = "kapo" })
	h.gameTable.addPlayer({ userId = 1 }, 1, "Moi")
	h.gameTable.addPlayer({ userId = 2 }, 2, "Cousine")
	h.clock.advance(15) -- le bot complète la table, distribution
	local view = assert(h.views[1], "vue reçue")
	local mySeat = assert(h.gameTable.getSeatOf(1), "assis")
	local herSeat = assert(h.gameTable.getSeatOf(2), "assise")
	expect(view.seats[mySeat].jewel, "gourmette", "mon bijou")
	expect(view.seats[herSeat].jewel, "kapo", "celui de la cousine, visible chez moi")
	expect(view.seats[herSeat].userId, 2, "son identifiant Roblox : pour asseoir son avatar")
	expect(view.seats[mySeat].userId, 1, "le mien")
	expect(view.winsToMatch, 3, "objectif de manches envoyé (coup final côté client)")
	for seat, info in view.seats do
		if info.status == "bot" then
			expect(info.jewel, nil, `bot au siège {seat}`)
			expect(info.userId, nil, `bot au siège {seat} : avatar de bot`)
		end
	end
end)

test("domino posé par un adversaire : son bijou part avec la main qui le claque", function()
	local h = newTable({ [2] = "kapo" })
	h.gameTable.addPlayer({ userId = 1 }, 1, "Moi")
	h.gameTable.addPlayer({ userId = 2 }, 2, "Cousine")
	local herSeat = assert(h.gameTable.getSeatOf(2), "assise")
	local sawHers, sawOther = false, false
	for _ = 1, 400 do
		if not h.clock.step() then
			break
		end
		local model = h.clientModel
		if model and model.lastPlacedSeat then
			if model.lastPlacedSeat == herSeat then
				expect(model.lastPlacedJewel, "kapo", "main de la cousine")
				sawHers = true
			else
				expect(model.lastPlacedJewel, nil, "main sans bijou")
				sawOther = true
			end
		end
		if sawHers and sawOther then
			break
		end
	end
	assert(sawHers and sawOther, "les deux cas vus pendant la partie")
end)

print("Client : écran Bijoux")

type JewelHarness = {
	clock: VirtualClock.Clock,
	client: JewelClient.JewelClient,
	stats: PlayerStats.Stats?,
	equipped: string,
	model: JewelClient.JewelModel?,
}

local function newJewels(stats: PlayerStats.Stats?): JewelHarness
	local h: JewelHarness =
		{ clock = VirtualClock.new(), client = nil :: any, stats = stats, equipped = "", model = nil }
	h.client = JewelClient.new({
		catalog = JewelCatalog,
		getStats = function(): any?
			return h.stats
		end,
		getEquipped = function(): string
			return h.equipped
		end,
		equip = function(id: string)
			h.equipped = id
		end,
		schedule = h.clock.schedule,
		onChanged = function(model: JewelClient.JewelModel)
			h.model = model
		end,
	})
	return h
end

local function itemOf(model: JewelClient.JewelModel, id: string): JewelClient.ItemView
	for _, item in model.items do
		if item.id == id then
			return item
		end
	end
	error(`{id} absent`)
end

test("états : porté, débloqué, verrouillé avec avancement", function()
	local h = newJewels(statsWith({ matchesWon = 4, matchesPlayed = 10 }))
	h.equipped = "gourmette"
	local model = h.client.getModel()
	expect(#model.items, #JewelCatalog.LIST, "tous les bijoux")
	expect(model.countText, `1 / {#JewelCatalog.LIST} bijoux`, "compteur")
	expect(itemOf(model, "gourmette").state, "worn", "porté")
	expect(itemOf(model, "gourmette").buttonText, "Enlever", "bouton")
	local grenn = itemOf(model, "grenn")
	expect(grenn.state, "locked", "verrouillé")
	expect(grenn.buttonText, "10 / 25", "avancement sur le bouton")
	expect(grenn.progress, 0.4, "barre")
	h.equipped = ""
	expect(itemOf(h.client.getModel(), "gourmette").buttonText, "Porter", "débloqué")
end)

test("toucher : porter, enlever, ou dire ce qui manque", function()
	local h = newJewels(statsWith({ matchesWon = 3, matchesPlayed = 22 }))
	h.client.open()
	h.client.tap("gourmette")
	expect(h.equipped, "gourmette", "portée")
	expect(h.model and h.model.message, "Gourmette en or au poignet !", "message")
	h.client.tap("gourmette")
	expect(h.equipped, JewelCatalog.NONE, "enlevée")
	h.client.tap("grenn")
	expect(h.equipped, JewelCatalog.NONE, "verrouillé : rien porté")
	expect(h.model and h.model.message, "Encore 3 : Jouer 25 parties", "ce qui manque")
	h.clock.advance(JewelClient.MESSAGE_SECONDS + 0.1)
	expect(h.model and h.model.message, nil, "message effacé")
	h.client.tap("inconnu")
	expect(h.equipped, JewelCatalog.NONE, "identifiant inconnu ignoré")
end)

test("avant le chargement des données : rien ne bouge", function()
	local h = newJewels(nil)
	h.client.tap("gourmette")
	expect(h.equipped, "", "rien porté")
	expect(itemOf(h.client.getModel(), "gourmette").state, "locked", "verrouillé")
end)

test("fin de partie : nouveau bijou annoncé, étiquette jusqu'à l'ouverture de l'écran", function()
	local h = newJewels(nil)
	local first = statsWith({ matchesWon = 2 })
	h.stats = first
	expect(#h.client.onStats(nil, first), 0, "premier chargement : rien de nouveau")
	expect(h.model and h.model.hasNew, false, "pas d'étiquette")
	local after = statsWith({ matchesWon = 3 })
	h.stats = after
	local names = h.client.onStats(first, after)
	expect(#names, 1, "un bijou")
	expect(names[1], "Gourmette en or", "son nom")
	expect(h.model and h.model.hasNew, true, "étiquette Nouveau")
	h.client.open()
	expect(h.model and h.model.hasNew, false, "vue")
end)

test("noms annoncés : « A », « A et B », « A, B et C »", function()
	expect(JewelClient.joinNames({ "A" }), "A", "un")
	expect(JewelClient.joinNames({ "A", "B" }), "A et B", "deux")
	expect(JewelClient.joinNames({ "A", "B", "C" }), "A, B et C", "trois")
	expect(JewelClient.joinNames({}), "", "aucun")
end)

test("données du joueur : bijou sauvegardé remis au chargement, puis renvoyé au serveur", function()
	local clock = VirtualClock.new()
	local settings = ClientSettings.new()
	local sent = {}
	local playerData = PlayerDataClient.new({
		settings = settings,
		sendSettings = function(values)
			table.insert(sent, values)
		end,
		schedule = clock.schedule,
		onSummary = function() end,
		onGain = function() end,
	})
	expect(playerData.getStats(), nil, "pas encore chargé")
	local data = PlayerStats.template()
	data.stats.capots = 1
	data.settings.jewel = "kapo"
	playerData.onPlayerData(PlayerStats.publicView(data) :: any)
	expect(settings.get().jewel, "kapo", "remis")
	local stats = assert(playerData.getStats(), "stats")
	expect(stats.capots, 1, "stats lues")
	stats.capots = 99
	expect((playerData.getStats() :: any).capots, 1, "copie")
	settings.setJewel("")
	clock.advance(PlayerDataClient.SAVE_DELAY_SECONDS + 0.1)
	expect(#sent, 1, "sauvegarde envoyée")
	local saved = PlayerStats.validateSettings(sent[1], data.ownedCloths, JewelCatalog.unlockedSet(data.stats))
	expect(saved and saved.jewel, "", "acceptée par le serveur")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
