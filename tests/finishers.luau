--!strict
-- Tests des coups finals sous Lune : lune run tests/finishers
-- Catalogue (prix, évènements, minutage), horloge des cinématiques (arrêts sur image, passer, flashs).

local fs = require("@lune/fs")
local process = require("@lune/process")
local FinisherCatalog = require("../src/shared/FinisherCatalog")
local FinisherClient = require("../src/client/Controllers/FinisherClient")
local PackClient = require("../src/client/Controllers/PackClient")
local PackOdds = require("../src/shared/PackOdds")
local VirtualClock = require("./lib/VirtualClock")
local makeRng = require("./lib/Rng")
local FinisherTimeline = require("../src/client/Controllers/FinisherTimeline")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local GameClient = require("../src/client/Controllers/GameClient")
local GameService = require("../src/server/GameService")
local PlayerStats = require("../src/server/PlayerStats")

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

local function near(actual: number, expected: number, label: string)
	if math.abs(actual - expected) > 1e-6 then
		error(`{label} : attendu {expected}, obtenu {actual}`, 2)
	end
end

print("Catalogue")

test("les 9 coups finals des storyboards, identifiants uniques, défaut gratuit", function()
	local seen = {}
	for _, entry in FinisherCatalog.LIST do
		assert(not seen[entry.id], `{entry.id} : unique`)
		seen[entry.id] = true
		assert(#entry.words >= 1, `{entry.id} : onomatopée`)
		assert(#entry.name > 0 and #entry.description > 0, `{entry.id} : textes`)
	end
	for _, id in
		{
			"kout_tonne",
			"tonton_dunk",
			"tantie_pilon",
			"ti_jean",
			"vaval",
			"la_ka",
			"pecheur",
			"capitaine_yole",
			"soucougnan",
		}
	do
		assert(seen[id], `{id} présent`)
	end
	expect(FinisherCatalog.get(nil).id, FinisherCatalog.DEFAULT_ID, "défaut")
	expect(FinisherCatalog.get("inconnu").id, FinisherCatalog.DEFAULT_ID, "inconnu -> défaut")
	expect(FinisherCatalog.BY_ID[FinisherCatalog.DEFAULT_ID].price.kind, "free", "défaut gratuit")
	expect(FinisherCatalog.isValid("vaval"), true, "valide")
	expect(FinisherCatalog.isValid(3), false, "pas du texte")
end)

test("minutage : impact avant la fin, version courte vraiment courte, longue jusqu'à 17 s", function()
	-- la fin de partie attend la cinématique (serveur) : l'écran de fin garde toujours sa durée
	assert(GameService.DEFAULT_SETTINGS.matchEndSeconds >= 6, "écran de fin lisible")
	for _, entry in FinisherCatalog.LIST do
		for _, version in { entry.long, entry.short } do
			assert(version.impact > 0 and version.impact < version.seconds, `{entry.id} : impact dans la scène`)
		end
		assert(entry.short.seconds <= 3.5, `{entry.id} : version courte de {entry.short.seconds} s`)
		assert(entry.long.seconds <= 17, `{entry.id} : version longue de {entry.long.seconds} s`)
	end
	local entry = FinisherCatalog.get("vaval")
	expect(FinisherCatalog.timingFor(entry, false), entry.long, "première fois : longue")
	expect(FinisherCatalog.timingFor(entry, true), entry.short, "ensuite : courte")
end)

test("prix : gratuits, en pièces gagnées en jouant, ou Game Pass ; jamais de hasard", function()
	local kinds = { free = 0, coins = 0, robux = 0 }
	for _, entry in FinisherCatalog.LIST do
		kinds[entry.price.kind] += 1
		if entry.price.kind ~= "robux" then
			expect(entry.price.gamePassId, 0, `{entry.id} : pas de Game Pass`)
		end
		if entry.price.kind ~= "free" then
			assert(entry.price.amount > 0, `{entry.id} : prix positif`)
		end
	end
	assert(kinds.coins >= 3, "plusieurs coups finals à gagner en jouant")
	assert(kinds.robux >= 1, "au moins un en Robux")
	expect(FinisherCatalog.byGamePass(0), nil, "Game Pass pas créé")
end)

test("dates : conversion sans API, Carnaval 2027 jusqu'au mercredi des Cendres (heure de la Martinique)", function()
	expect(FinisherCatalog.unixTime(2026, 1, 1), 1767225600, "1er janvier 2026")
	expect(FinisherCatalog.unixTime(1970, 1, 1), 0, "origine")
	expect(FinisherCatalog.unixTime(2024, 3, 1) - FinisherCatalog.unixTime(2024, 2, 28), 2 * 86400, "année bissextile")
	local carnaval = FinisherCatalog.EVENTS.carnaval
	expect(carnaval.startsAt, FinisherCatalog.unixTime(2027, 1, 11, 4), "début")
	expect(
		carnaval.endsAt,
		FinisherCatalog.unixTime(2027, 2, 11, 4),
		"fin : après le 10 février à minuit, Martinique"
	)
end)

test("évènements : Vaval en vente seulement pendant le Carnaval, les autres toujours", function()
	local vaval = FinisherCatalog.get("vaval")
	local carnaval = FinisherCatalog.EVENTS.carnaval
	expect(FinisherCatalog.isOnSale(vaval, carnaval.startsAt - 1), false, "avant")
	expect(FinisherCatalog.isOnSale(vaval, carnaval.startsAt), true, "premier jour")
	expect(FinisherCatalog.isOnSale(vaval, carnaval.endsAt - 1), true, "dernier instant")
	expect(FinisherCatalog.isOnSale(vaval, carnaval.endsAt), false, "après")
	expect(FinisherCatalog.isOnSale(FinisherCatalog.get("ti_jean"), 0), true, "hors évènement : toujours")
end)

test("bandes-son : le générateur suit le même minutage que le catalogue (impact calé)", function()
	local source = fs.readFile("tools/finisher_sounds.py")
	local hit = tonumber(string.match(source, "HIT_STOP = ([%d%.]+)"))
	expect(hit, FinisherTimeline.HIT_STOP_SECONDS, "arrêt sur image")
	for _, entry in FinisherCatalog.LIST do
		local pattern = `"{entry.id}": %(%(([%d%.]+), ([%d%.]+)%), %(([%d%.]+), ([%d%.]+)%)%)`
		local ls, li, ss, si = string.match(source, pattern)
		assert(ls, `{entry.id} absent du générateur de sons`)
		near(tonumber(ls) :: number, entry.long.seconds, `{entry.id} : durée longue`)
		near(tonumber(li) :: number, entry.long.impact, `{entry.id} : impact long`)
		near(tonumber(ss) :: number, entry.short.seconds, `{entry.id} : durée courte`)
		near(tonumber(si) :: number, entry.short.impact, `{entry.id} : impact court`)
		for _, version in { "long", "short" } do
			local path = `assets/sounds/finishers/{entry.id}_{version}.wav`
			assert(fs.isFile(path), `{path} : lancer python tools/generate_sounds.py`)
		end
	end
end)

print("Horloge des cinématiques")

test("le temps de la scène suit le temps réel, s'arrête à la fin", function()
	local timeline = FinisherTimeline.new(2, false)
	near(timeline.advance(0.5), 0.5, "0,5 s")
	near(timeline.advance(1), 1.5, "1,5 s")
	expect(timeline.isFinished(), false, "pas fini")
	near(timeline.advance(5), 2, "plafonné")
	expect(timeline.isFinished(), true, "fini")
	near(FinisherTimeline.new(2, false).advance(-1), 0, "temps négatif ignoré")
end)

test("arrêt sur image : la scène se fige puis repart, même au milieu d'une image", function()
	local timeline = FinisherTimeline.new(5, false)
	timeline.advance(1)
	timeline.hitStop(0.12)
	near(timeline.advance(0.1), 1, "figée")
	near(timeline.advance(0.1), 1.08, "repart pour la fin de l'image (0,08 s)")
	timeline.hitStop(0.1)
	timeline.hitStop(0.1) -- deux arrêts d'affilée s'ajoutent
	near(timeline.advance(0.15), 1.08, "toujours figée")
	near(timeline.advance(0.1), 1.13, "repart")
end)

test("passer : la scène saute à la fin", function()
	local timeline = FinisherTimeline.new(6, false)
	timeline.advance(1)
	timeline.skip()
	expect(timeline.isFinished(), true, "fini")
	expect(timeline.wasSkipped(), true, "noté comme passé")
end)

test("flashs : 3 par seconde au plus, aucun en effets réduits", function()
	local timeline = FinisherTimeline.new(6, false)
	for index = 1, 3 do
		expect(timeline.requestFlash(), true, `flash {index}`)
	end
	expect(timeline.requestFlash(), false, "4e flash dans la même seconde")
	timeline.advance(1.01)
	expect(timeline.requestFlash(), true, "une seconde plus tard")
	local reduced = FinisherTimeline.new(6, true)
	expect(reduced.requestFlash(), false, "effets réduits")
end)

test("chaque coup final a ses deux bandes-son dans EffectsConfig", function()
	local EffectsConfig = require("../src/client/Controllers/EffectsConfig")
	for _, entry in FinisherCatalog.LIST do
		for _, version in { "long", "short" } do
			assert(EffectsConfig.FINISHER_SOUND_IDS[`{entry.id}_{version}`] ~= nil, `{entry.id}_{version}`)
		end
	end
end)

print("Possession et choix")

local VALID = {
	viewMode = "3d",
	viewModeChosen = false,
	effectsEnabled = true,
	shakeLevel = "soft",
	soundEnabled = true,
	tutorialSeen = true,
	cloth = "klasik",
}

local function withFinisher(id: any): { [string]: any }
	local payload = table.clone(VALID) :: { [string]: any }
	payload.finisher = id
	return payload
end

test("nouveau profil : Kout Tonnè possédé et choisi, partout le même défaut", function()
	local data = PlayerStats.template()
	expect(PlayerStats.DEFAULT_FINISHER, FinisherCatalog.DEFAULT_ID, "serveur")
	expect(ClientSettings.DEFAULTS.finisher, FinisherCatalog.DEFAULT_ID, "client")
	expect(data.settings.finisher, FinisherCatalog.DEFAULT_ID, "choisi")
	expect(data.ownedFinishers[FinisherCatalog.DEFAULT_ID], true, "possédé")
end)

test("achat en pièces : prix exact, refusé si trop cher, en Robux, déjà possédé ou hors évènement", function()
	local data = PlayerStats.template()
	data.coins = 1000
	local tiJean = FinisherCatalog.get("ti_jean")
	expect(PlayerStats.buyFinisher(data, tiJean, true), "ok", "achat")
	expect(data.coins, 1000 - tiJean.price.amount, "débité")
	expect(data.ownedFinishers.ti_jean, true, "possédé")
	expect(PlayerStats.buyFinisher(data, tiJean, true), "owned", "déjà possédé")
	expect(PlayerStats.buyFinisher(data, FinisherCatalog.get("la_ka"), true), "tooPoor", "trop cher")
	expect(PlayerStats.buyFinisher(data, FinisherCatalog.get("tonton_dunk"), true), "notForCoins", "Robux")
	expect(PlayerStats.buyFinisher(data, FinisherCatalog.get("vaval"), false), "notOnSale", "hors Carnaval")
	expect(PlayerStats.buyFinisher(data, nil, true), "unknown", "inconnu")
	expect(data.ownedCloths.ti_jean, nil, "pas mélangé avec les nappes")
end)

test("Game Pass ou sac : coup final donné une seule fois, sans toucher aux pièces", function()
	local data = PlayerStats.template()
	expect(PlayerStats.grantFinisher(data, "vaval"), true, "donné")
	expect(PlayerStats.grantFinisher(data, "vaval"), false, "une seule fois")
	expect(data.coins, 0, "pièces intactes")
	local view = PlayerStats.publicView(data)
	view.ownedFinishers.tonton_dunk = true
	expect(data.ownedFinishers.tonton_dunk, nil, "le client reçoit une copie")
end)

test("réglages : seulement un coup final possédé ; champ absent = celui par défaut", function()
	local data = PlayerStats.template()
	local function validate(payload: any): PlayerStats.SavedSettings?
		return PlayerStats.validateSettings(payload, data.ownedCloths, nil, data.ownedFinishers)
	end
	expect(validate(withFinisher("vaval")), nil, "pas possédé")
	data.ownedFinishers.vaval = true
	expect((assert(validate(withFinisher("vaval")), "possédé")).finisher, "vaval", "choisi")
	expect((assert(validate(VALID), "absent")).finisher, FinisherCatalog.DEFAULT_ID, "défaut")
	expect(validate(withFinisher(7)), nil, "pas du texte")
end)

test("table : le coup final du gagnant est transmis, celui qui a cassé la table le joue chez tout le monde", function()
	local view = {
		tableId = "T1",
		phase = "MatchEnd",
		playerCount = 3,
		yourSeat = 2,
		seats = {
			{ status = "human", name = "Ana", handCount = 0, score = 3, finisher = "tantie_pilon" },
			{ status = "human", name = "Moi", handCount = 2, score = 1, finisher = "ti_jean" },
			{ status = "bot", name = "Bot", handCount = 3, score = 0 },
		},
		yourHand = {},
		chain = {},
		chainAnchor = 0,
		legalMoves = {},
		lastAction = { player = 1, kind = "play", tileId = 5, side = "right" },
		lastPower = 1,
		winsToMatch = 3,
		roundNumber = 4,
		matchResult = { winner = 1, cochons = { 3 }, capot = false },
	}
	local model: GameClient.DisplayModel? = nil
	local client = GameClient.new({
		sendPlay = function() end,
		sendPass = function() end,
		schedule = function()
			return function() end
		end,
		hooks = {
			onDeal = function() end,
			onTurnStart = function() end,
			onTilePlaced = function() end,
			onPass = function() end,
			onBoude = function() end,
			onInvalidTap = function() end,
			onRoundEnd = function() end,
			onMatchEnd = function() end,
		},
		onChanged = function(m)
			model = m
		end,
	})
	client.onGameState(view :: any)
	local shown = assert(model, "modèle")
	expect(shown.tableBreak, true, "casse")
	expect(shown.breakFinisher, "tantie_pilon", "le coup final d'Ana, pas le mien")
end)

print("Écran Coups finals")

type ClientHarness = {
	clock: VirtualClock.Clock,
	client: FinisherClient.FinisherClient,
	equipped: string,
	bought: { string },
	prompted: { number },
	previews: { string },
	previewOk: boolean,
	now: number,
	model: FinisherClient.FinisherModel?,
}

local function newScreen(catalog: any?): ClientHarness
	local h: ClientHarness = {
		clock = VirtualClock.new(),
		client = nil :: any,
		equipped = FinisherCatalog.DEFAULT_ID,
		bought = {},
		prompted = {},
		previews = {},
		previewOk = true,
		now = FinisherCatalog.unixTime(2026, 12, 13),
		model = nil,
	}
	h.client = FinisherClient.new({
		catalog = catalog or FinisherCatalog,
		now = function()
			return h.now
		end,
		getEquipped = function()
			return h.equipped
		end,
		equip = function(id)
			h.equipped = id
		end,
		sendBuy = function(id)
			table.insert(h.bought, id)
		end,
		promptRobux = function(passId)
			table.insert(h.prompted, passId)
		end,
		preview = function(id)
			table.insert(h.previews, id)
			return h.previewOk
		end,
		schedule = h.clock.schedule,
		onChanged = function(model)
			h.model = model
		end,
	})
	return h
end

local function stateOf(h: ClientHarness, id: string): string
	for _, item in h.client.getModel().items do
		if item.id == id then
			return item.state
		end
	end
	error(`{id} absent`)
end

test("états : choisi, à acheter, trop cher, Robux bientôt, Carnaval pas encore", function()
	local h = newScreen()
	h.client.onPlayerData({ coins = 500, ownedFinishers = { kout_tonne = true } })
	expect(stateOf(h, "kout_tonne"), "equipped", "choisi")
	expect(stateOf(h, "ti_jean"), "buyCoins", "300 pièces : achetable")
	expect(stateOf(h, "tantie_pilon"), "tooPoor", "800 pièces : trop cher")
	expect(stateOf(h, "tonton_dunk"), "soon", "Game Pass pas encore créé")
	expect(stateOf(h, "vaval"), "eventOnly", "le 13 décembre : pas encore le Carnaval")
	h.now = FinisherCatalog.EVENTS.carnaval.startsAt
	expect(stateOf(h, "vaval"), "soon", "pendant le Carnaval : en vente (Game Pass à créer)")
end)

test("achat en pièces : demandé au serveur une fois, choisi dès la confirmation", function()
	local h = newScreen()
	h.client.onPlayerData({ coins = 500, ownedFinishers = { kout_tonne = true } })
	h.client.tap("ti_jean")
	h.client.tap("ti_jean")
	expect(#h.bought, 1, "une seule demande")
	h.client.onPlayerData({ coins = 200, ownedFinishers = { kout_tonne = true, ti_jean = true } })
	expect(h.equipped, "ti_jean", "choisi automatiquement")
	expect(h.model and h.model.message, "Ti Jean l'Horizon est à toi !", "message")
	h.client.tap("kout_tonne")
	expect(h.equipped, "kout_tonne", "on peut revenir au gratuit")
end)

test("trop cher : rien d'envoyé, le nombre de parties à jouer est annoncé", function()
	local h = newScreen()
	h.client.onPlayerData({ coins = 100, ownedFinishers = {} })
	h.client.tap("tantie_pilon")
	expect(#h.bought, 0, "rien d'envoyé")
	expect(h.model and h.model.message, "Il te manque 700 pièces : encore 28 parties environ !", "message")
	h.clock.advance(FinisherClient.MESSAGE_SECONDS + 0.1)
	expect(h.model and h.model.message, nil, "message effacé")
end)

test("Robux : ouvre l'achat du bon Game Pass ; Carnaval : message hors évènement", function()
	local catalog = table.clone(FinisherCatalog) :: any
	local list = {}
	for _, entry in FinisherCatalog.LIST do
		local copy = table.clone(entry) :: any
		if copy.id == "tonton_dunk" then
			copy.price = { kind = "robux", amount = 99, gamePassId = 777 }
		end
		table.insert(list, copy)
	end
	catalog.LIST = list
	local h = newScreen(catalog)
	h.client.onPlayerData({ coins = 0, ownedFinishers = {} })
	h.client.tap("tonton_dunk")
	expect(h.prompted[1], 777, "Game Pass ouvert")
	h.client.onPlayerData({ coins = 0, ownedFinishers = { tonton_dunk = true } })
	expect(h.equipped, "tonton_dunk", "choisi après l'achat")
	h.client.tap("vaval")
	expect(h.model and h.model.message, "En vente seulement pendant le Carnaval !", "hors évènement")
end)

test("Voir : aperçu demandé ; impossible maintenant -> message", function()
	local h = newScreen()
	h.client.watch("la_ka")
	expect(h.previews[1], "la_ka", "aperçu")
	h.previewOk = false
	h.client.watch("vaval")
	expect(h.model and h.model.message, "Assieds-toi à une table en affichage 3D pour voir le coup final", "message")
	h.client.watch("inconnu")
	expect(#h.previews, 2, "inconnu ignoré")
end)

print("Sacs madras (booster gratuit)")

local POOL = { cloths = { "soley", "jaden" }, finishers = { "ti_jean", "tantie_pilon" } }

-- hasard scripté : renvoie les valeurs dans l'ordre (puis le minimum)
local function scripted(values: { number }): (number, number) -> number
	local index = 0
	return function(min: number, max: number): number
		index += 1
		local value = values[index]
		return if value then math.clamp(value, min, max) else min
	end
end

test("probabilités affichées : 4 raretés qui font 100 %, du commun au légendaire", function()
	local total = 0
	for _, odds in PlayerStats.PACK_ODDS do
		total += odds.percent
	end
	expect(total, 100, "total")
	expect(PlayerStats.PACK_ODDS[1].rarity, "common", "le plus fréquent d'abord")
	expect(PlayerStats.PACK_ODDS[4].rarity, "legendary", "le plus rare à la fin")
end)

test("sacs gagnés en jouant : un de bienvenue, puis un toutes les 3 parties", function()
	local data = PlayerStats.template()
	expect(data.packs, 1, "bienvenue")
	local lose = { won = false, roundsWon = 0, isCochon = false, cochonsInflicted = 0, capot = false }
	PlayerStats.recordMatch(data, lose)
	PlayerStats.recordMatch(data, lose)
	expect(data.packs, 1, "2 parties")
	PlayerStats.recordMatch(data, lose)
	expect(data.packs, 2, "3 parties")
	expect(PlayerStats.publicView(data).packs, 2, "visible par le joueur")
end)

test("ouverture : 3 récompenses, un sac en moins ; plus de sac -> rien", function()
	local data = PlayerStats.template()
	local rewards = assert(PlayerStats.openPack(data, POOL, scripted({ 1, 20, 1, 20, 1, 20 })), "ouvert")
	expect(#rewards, 3, "trois dominos")
	expect(data.packs, 0, "sac consommé")
	expect(data.coins, 60, "3 x 20 pièces (communs)")
	expect(PlayerStats.openPack(data, POOL, scripted({})), nil, "plus de sac")
end)

test("épique : une nappe pas encore possédée ; légendaire : un coup final ; sinon des pièces", function()
	local data = PlayerStats.template()
	data.packs = 3
	-- tirage 95 = épique, puis choix du 1er candidat ; 100 = légendaire
	local rewards = assert(PlayerStats.openPack(data, POOL, scripted({ 95, 200, 1, 100, 500, 1, 50, 30 })), "ouvert")
	expect(rewards[1].kind, "cloth", "épique : nappe")
	expect(data.ownedCloths[rewards[1].id :: string], true, "nappe donnée")
	expect(rewards[2].kind, "finisher", "légendaire : coup final")
	expect(data.ownedFinishers[rewards[2].id :: string], true, "coup final donné")
	expect(rewards[3].kind, "coins", "commun")
	data.ownedCloths.soley, data.ownedCloths.jaden = true, true
	local again = assert(PlayerStats.openPack(data, POOL, scripted({ 95, 200 })), "ouvert")
	expect(again[1].kind, "coins", "toutes les nappes possédées : des pièces")
	expect(again[1].amount, 200, "200 pièces")
end)

test("jamais d'objet vendu en Robux dans un sac ; 30 000 tirages proches des chances affichées", function()
	for _, id in POOL.finishers do
		expect(FinisherCatalog.get(id).price.kind, "coins", `{id} : en pièces`)
	end
	local rng = makeRng(99)
	local counts = { common = 0, rare = 0, epic = 0, legendary = 0 }
	for _ = 1, 10000 do
		local data = PlayerStats.template()
		for _, reward in assert(PlayerStats.openPack(data, POOL, rng), "ouvert") do
			counts[reward.rarity] += 1
		end
	end
	for _, odds in PlayerStats.PACK_ODDS do
		local measured = counts[odds.rarity] / 30000 * 100
		assert(math.abs(measured - odds.percent) < 1.5, `{odds.rarity} : {measured} % au lieu de {odds.percent} %`)
	end
end)

test("chances affichées au joueur = chances du tirage au serveur", function()
	expect(#PackOdds.LIST, #PlayerStats.PACK_ODDS, "nombre de raretés")
	for index, odds in PackOdds.LIST do
		expect(odds.rarity, PlayerStats.PACK_ODDS[index].rarity, `rareté {index}`)
		expect(odds.percent, PlayerStats.PACK_ODDS[index].percent, `chance {index}`)
	end
	expect(PackOdds.EVERY_MATCHES, PlayerStats.PACK_EVERY_MATCHES, "un sac toutes les N parties")
	expect(
		PackClient.oddsText(PackOdds.LIST),
		"Chances : Commun 70 % · Rare 22 % · Épique 7 % · Légendaire 1 %",
		"texte affiché"
	)
end)

test("écran des sacs : ouverture demandée une fois, révélation longue puis courte, réponse vérifiée", function()
	local clock = VirtualClock.new()
	local sent = 0
	local model: PackClient.PackModel? = nil
	local packs = PackClient.new({
		odds = PackOdds.LIST,
		nameOf = function(kind, id)
			return `{kind}:{id}`
		end,
		sendOpen = function()
			sent += 1
		end,
		schedule = clock.schedule,
		onChanged = function(m)
			model = m
		end,
	})
	packs.tapOpen()
	expect(sent, 0, "pas de sac : rien d'envoyé")
	packs.onPlayerData(2)
	packs.open()
	packs.tapOpen()
	packs.tapOpen()
	expect(sent, 1, "une seule demande à la fois")
	packs.onResult({
		rewards = {
			{ rarity = "rare", kind = "coins", amount = 60 },
			{ rarity = "epic", kind = "cloth", id = "jaden", amount = 0 },
			{ rarity = "triche", kind = "coins", amount = 9999 },
		},
	})
	local shown = assert(model, "modèle")
	expect(shown.stage, "revealing", "révélation")
	expect(shown.long, true, "première fois : longue")
	expect(#shown.rewards, 2, "rareté inconnue écartée")
	expect(shown.rewards[1].title, "+60 pièces", "pièces")
	expect(shown.rewards[2].title, "cloth:jaden", "nappe")
	clock.advance(PackClient.LONG_REVEAL_SECONDS + 0.1)
	expect((assert(model, "modèle")).stage, "done", "fini")
	packs.tapOpen()
	packs.onResult({ rewards = { { rarity = "common", kind = "coins", amount = 12 } } })
	expect((assert(model, "modèle")).long, false, "ensuite : courte")
	packs.onResult({ rewards = {} })
	expect(#(assert(model, "modèle")).rewards, 1, "réponse sans demande ignorée")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
