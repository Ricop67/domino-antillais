--!strict
-- Tests du contrôleur client sous Lune : lune run tests/client
-- 1. Faux serveur : états GameState écrits à la main.
-- 2. Intégration : vrai GameService <-> vrais GameClient, réseau simulé avec latence.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local ChainLayout = require("../src/client/Controllers/ChainLayout")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local EffectsConfig = require("../src/client/Controllers/EffectsConfig")
local Finisher = require("../src/client/Controllers/Finisher")
local QuickChat = require("../src/shared/QuickChat")
local GameClient = require("../src/client/Controllers/GameClient")
local GameService = require("../src/server/GameService")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
local RealChains = require("./lib/RealChains")
local TutorialClient = require("../src/client/Controllers/TutorialClient")
local makeRng = require("./lib/Rng")

type ClientView = GameClient.ClientView
type Move = GameClient.Move
type Tile = GameClient.Tile

local AUTO_PASS = GameClient.AUTO_PASS_SECONDS
local REQUEST_TIMEOUT = GameClient.REQUEST_TIMEOUT_SECONDS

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

local function tile(a: number, b: number): Tile
	return { id = TileDefs.getId(a, b, 6), a = a, b = b }
end

local function play(t: Tile, side: GameClient.Side): Move
	return { kind = "play", tileId = t.id, side = side }
end

local PASS: Move = { kind = "pass" }

local function handTile(model: GameClient.DisplayModel, a: number, b: number): GameClient.HandTileModel
	local id = tile(a, b).id
	for _, entry in model.hand do
		if entry.id == id then
			return entry
		end
	end
	error(`domino {a}|{b} absent de la main`, 2)
end

-- Faux serveur ------------------------------------------------------------

type Sent = { kind: string, tileId: number?, side: string?, power: number? }

type ClientHarness = {
	clock: VirtualClock.Clock,
	client: GameClient.GameClient,
	sent: { Sent },
	hooks: { string },
	model: GameClient.DisplayModel?,
}

local function newClientHarness(): ClientHarness
	local clock = VirtualClock.new()
	local h: ClientHarness = { clock = clock, client = nil :: any, sent = {}, hooks = {}, model = nil }
	local function log(text: string)
		table.insert(h.hooks, text)
	end
	local hooks: GameClient.Hooks = {
		onDeal = function(roundNumber)
			log(`deal:{roundNumber}`)
		end,
		onTurnStart = function(seat, isMine)
			log(`turn:{seat}:{isMine}`)
		end,
		onTilePlaced = function(seat, tileId, side, isMine)
			log(`placed:{seat}:{tileId}:{side}:{isMine}`)
		end,
		onPass = function(seat, isMine)
			log(`pass:{seat}:{isMine}`)
		end,
		onBoude = function()
			log("boude")
		end,
		onInvalidTap = function(tileId)
			log(`invalid:{tileId}`)
		end,
		onRoundEnd = function(result, iWon)
			log(`roundEnd:{result.winner}:{iWon}`)
		end,
		onMatchEnd = function(result, iWon, iAmCochon)
			log(`matchEnd:{result.winner}:{iWon}:{iAmCochon}`)
		end,
	}
	h.client = GameClient.new({
		sendPlay = function(payload)
			table.insert(h.sent, { kind = "play", tileId = payload.tileId, side = payload.side, power = payload.power })
		end,
		sendPass = function()
			table.insert(h.sent, { kind = "pass" })
		end,
		schedule = clock.schedule,
		hooks = hooks,
		onChanged = function(model)
			h.model = model
		end,
	})
	return h
end

local function hasHook(h: ClientHarness, text: string): number
	local count = 0
	for _, entry in h.hooks do
		if entry == text then
			count += 1
		end
	end
	return count
end

type ViewOptions = {
	phase: GameClient.TablePhase?,
	playerCount: number?,
	yourSeat: number?,
	hand: { Tile }?,
	chain: { GameClient.PlacedTile }?,
	chainAnchor: number?,
	leftEnd: number?,
	rightEnd: number?,
	currentSeat: number?,
	turnEndsAt: number?,
	legalMoves: { Move }?,
	lastAction: GameClient.HistoryEntry?,
	roundNumber: number?,
	roundResult: GameClient.RoundResult?,
	matchResult: GameClient.MatchResult?,
	statuses: { GameClient.SeatStatus }?,
	scores: { number }?,
}

local NAMES = { "Ana", "Bèl", "Chabin", "Doudou" }

local function makeView(options: ViewOptions): ClientView
	local playerCount = options.playerCount or 3
	local seats: { GameClient.SeatView } = {}
	for seat = 1, playerCount do
		table.insert(seats, {
			status = if options.statuses then options.statuses[seat] else "human",
			name = NAMES[seat],
			handCount = 7 - seat, -- valeurs distinctes pour vérifier l'affichage
			score = if options.scores then options.scores[seat] else 0,
		})
	end
	return {
		tableId = "T1",
		phase = options.phase or "Playing",
		playerCount = playerCount,
		yourSeat = options.yourSeat or 1,
		seats = seats,
		yourHand = options.hand or { tile(2, 6), tile(5, 5), tile(0, 1) },
		chain = options.chain or { { tileId = tile(2, 5).id, left = 2, right = 5 } },
		chainAnchor = options.chainAnchor or (if options.chain and #options.chain == 0 then 0 else 1),
		leftEnd = if options.chain then options.leftEnd else 2,
		rightEnd = if options.chain then options.rightEnd else 5,
		currentSeat = options.currentSeat,
		turnEndsAt = options.turnEndsAt,
		legalMoves = options.legalMoves or {},
		lastAction = options.lastAction,
		roundNumber = options.roundNumber or 1,
		roundResult = options.roundResult,
		matchResult = options.matchResult,
	}
end

-- mon tour avec 2|6 à gauche et 5|5 à droite jouables
local function myTurnView(): ClientView
	return makeView({
		currentSeat = 1,
		turnEndsAt = 115,
		legalMoves = { play(tile(2, 6), "left"), play(tile(5, 5), "right") },
	})
end

local function boudeView(currentAction: GameClient.HistoryEntry?): ClientView
	return makeView({ currentSeat = 1, turnEndsAt = 115, legalMoves = { PASS }, lastAction = currentAction })
end

print("Affichage")

test("avant tout état : écran de connexion", function()
	local h = newClientHarness()
	local model = h.client.getModel()
	expect(model.phase, "Connecting", "phase")
	expect(model.banner, "Connexion…", "bandeau")
	expect(h.client.tapTile(1), "ignored", "clic")
end)

test("attente : bandeau, rien de jouable", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ phase = "Waiting", hand = {}, chain = {} }))
	local model = assert(h.model, "modèle")
	expect(model.banner, "En attente de joueurs…", "bandeau")
	expect(#model.hand, 0, "main")
	expect(h.client.getStatusText(0), "En attente de joueurs…", "statut")
end)

test("pas mon tour : rien de jouable, clic ignoré, compte à rebours de l'autre", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ currentSeat = 2, turnEndsAt = 112 }))
	local model = assert(h.model, "modèle")
	expect(model.isMyTurn, false, "mon tour")
	for _, t in model.hand do
		expect(t.playable, false, "jouable")
	end
	expect(h.client.tapTile(tile(2, 6).id), "ignored", "clic")
	expect(#h.sent, 0, "rien envoyé")
	expect(h.client.getStatusText(100.2), "Tour de Bèl · 12 s", "statut")
	expect(model.opponents[1].isCurrent, true, "adversaire en jeu mis en avant")
end)

test("mon tour : seuls les coups envoyés par le serveur sont jouables", function()
	local h = newClientHarness()
	h.client.onGameState(myTurnView())
	local model = assert(h.model, "modèle")
	expect(model.isMyTurn, true, "mon tour")
	expect(handTile(model, 2, 6).playable, true, "2|6")
	expect(handTile(model, 5, 5).playable, true, "5|5")
	expect(handTile(model, 0, 1).playable, false, "0|1")
	expect(model.canPass, false, "pas de bouton Passer")
	expect(h.client.getStatusText(100), "À toi de jouer · 15 s", "statut")
	expect(h.client.tapTile(tile(0, 1).id), "invalid", "domino injouable")
	expect(hasHook(h, `invalid:{tile(0, 1).id}`), 1, "accroche refus")
	expect(#h.sent, 0, "rien envoyé")
	expect(h.client.tapTile(tile(2, 6).id), "sent", "domino jouable")
	expect(#h.sent, 1, "un envoi")
	expect(h.sent[1].kind, "play", "type")
	expect(h.sent[1].tileId, tile(2, 6).id, "domino envoyé")
	expect(h.sent[1].side, "left", "côté envoyé")
end)

test("aucune règle côté client : il suit legalMoves, même inattendu", function()
	local h = newClientHarness()
	-- 0|1 ne correspond à aucun bout, mais le serveur décide
	h.client.onGameState(makeView({ currentSeat = 1, legalMoves = { play(tile(0, 1), "right") } }))
	expect(handTile(assert(h.model, "modèle"), 0, 1).playable, true, "0|1 jouable")
	expect(h.client.tapTile(tile(2, 6).id), "invalid", "2|6 refusé")
	expect(h.client.tapTile(tile(0, 1).id), "sent", "0|1 envoyé")
	expect(h.sent[1].side, "right", "côté du serveur")
end)

test("verrou : un envoi par tour, levé par la vue suivante ou après 2 s", function()
	local h = newClientHarness()
	h.client.onGameState(myTurnView())
	expect(h.client.tapTile(tile(2, 6).id), "sent", "premier clic")
	expect((assert(h.model, "modèle")).waitingForServer, true, "attente serveur")
	expect(handTile(assert(h.model, "modèle"), 5, 5).playable, false, "plus rien de jouable")
	expect(h.client.tapTile(tile(5, 5).id), "ignored", "second clic")
	h.clock.advance(REQUEST_TIMEOUT + 0.1) -- le serveur n'a pas répondu
	expect(h.client.tapTile(tile(5, 5).id), "sent", "après le délai")
	expect(#h.sent, 2, "deux envois")
	h.client.onGameState(makeView({
		currentSeat = 2,
		lastAction = { player = 1, kind = "play", tileId = tile(5, 5).id, side = "right" },
	}))
	expect((assert(h.model, "modèle")).waitingForServer, false, "verrou levé")
end)

test("domino posable aux deux bouts : choix du côté", function()
	local h = newClientHarness()
	local t = tile(2, 5)
	h.client.onGameState(makeView({
		currentSeat = 1,
		hand = { t, tile(0, 0) },
		chain = { { tileId = tile(2, 2).id, left = 2, right = 2 }, { tileId = tile(2, 5).id + 1, left = 2, right = 5 } },
		leftEnd = 2,
		rightEnd = 5,
		legalMoves = { play(t, "left"), play(t, "right") },
	}))
	expect(h.client.tapTile(t.id), "choose", "choix demandé")
	local choice = assert((assert(h.model, "modèle")).sideChoice, "choix affiché")
	expect(choice.leftEnd, 2, "bout gauche")
	expect(choice.rightEnd, 5, "bout droit")
	expect(handTile(assert(h.model, "modèle"), 2, 5).selected, true, "domino sélectionné")
	expect(#h.sent, 0, "rien envoyé")
	expect(h.client.tapTile(t.id), "cancelled", "second clic annule")
	expect(h.client.tapTile(t.id), "choose", "nouveau choix")
	expect(h.client.chooseSide("right"), true, "côté choisi")
	expect(h.sent[1].side, "right", "côté envoyé")
	expect((assert(h.model, "modèle")).sideChoice, nil, "choix fermé")
end)

test("deux bouts identiques : envoi direct, sans choix", function()
	local h = newClientHarness()
	local t = tile(3, 4)
	h.client.onGameState(makeView({
		currentSeat = 1,
		hand = { t },
		chain = { { tileId = tile(3, 3).id, left = 3, right = 3 } },
		leftEnd = 3,
		rightEnd = 3,
		legalMoves = { play(t, "left"), play(t, "right") },
	}))
	expect(h.client.tapTile(t.id), "sent", "envoi direct")
end)

print("Boudé")

test("boudé : accroche immédiate, passage automatique à 1,5 s, une seule fois", function()
	local h = newClientHarness()
	h.client.onGameState(boudeView())
	local model = assert(h.model, "modèle")
	expect(model.isBoude, true, "boudé")
	expect(model.canPass, true, "bouton Passer")
	expect(hasHook(h, "boude"), 1, "accroche boudé")
	expect(h.client.getStatusText(100), "Boudé ! Tu passes…", "statut")
	h.clock.advance(AUTO_PASS - 0.1)
	expect(#h.sent, 0, "rien avant 1,5 s")
	h.clock.advance(0.2)
	expect(#h.sent, 1, "passage automatique")
	expect(h.sent[1].kind, "pass", "type")
	h.client.onGameState(boudeView()) -- même état renvoyé
	h.clock.advance(5)
	expect(#h.sent, 1, "pas de second passage")
	expect(hasHook(h, "boude"), 1, "accroche une seule fois")
end)

test("bouton Passer : immédiat, annule le passage automatique", function()
	local h = newClientHarness()
	h.client.onGameState(boudeView())
	expect(h.client.pressPass(), true, "passer")
	h.clock.advance(3)
	expect(#h.sent, 1, "un seul passage")
end)

test("Passer refusé quand je peux jouer ou hors de mon tour", function()
	local h = newClientHarness()
	h.client.onGameState(myTurnView())
	expect(h.client.pressPass(), false, "je peux jouer")
	h.client.onGameState(makeView({ currentSeat = 2 }))
	expect(h.client.pressPass(), false, "pas mon tour")
	expect(#h.sent, 0, "rien envoyé")
end)

test("boudé puis le tour change avant 1,5 s : rien n'est envoyé", function()
	local h = newClientHarness()
	h.client.onGameState(boudeView())
	h.clock.advance(1)
	h.client.onGameState(makeView({ currentSeat = 2, lastAction = { player = 1, kind = "pass" } }))
	h.clock.advance(2)
	expect(#h.sent, 0, "passage annulé")
end)

test("boudé deux tours de suite : un passage par tour", function()
	local h = newClientHarness()
	h.client.onGameState(boudeView())
	h.clock.advance(AUTO_PASS + 0.1)
	h.client.onGameState(makeView({ currentSeat = 2, lastAction = { player = 1, kind = "pass" } }))
	h.client.onGameState(boudeView({ player = 3, kind = "pass" }))
	h.clock.advance(AUTO_PASS + 0.1)
	expect(#h.sent, 2, "deux passages")
	expect(hasHook(h, "boude"), 2, "deux accroches boudé")
end)

print("Adversaires et accroches")

test("adversaires placés autour de moi, dos = nombre de dominos", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ yourSeat = 2, currentSeat = 3, statuses = { "human", "human", "away" } }))
	local model = assert(h.model, "modèle")
	expect(#model.opponents, 2, "deux adversaires")
	expect(model.opponents[1].seat, 3, "suivant")
	expect(model.opponents[1].position, "right", "suivant à droite")
	expect(model.opponents[1].status, "away", "absent")
	expect(model.opponents[1].handCount, 4, "dominos du siège 3")
	expect(model.opponents[2].seat, 1, "précédent")
	expect(model.opponents[2].position, "left", "précédent à gauche")

	h.client.onGameState(makeView({ playerCount = 4, yourSeat = 4, statuses = { "bot", "human", "human", "human" } }))
	model = assert(h.model, "modèle")
	expect(model.opponents[1].seat, 1, "4 joueurs : suivant")
	expect(model.opponents[1].position, "right", "droite")
	expect(model.opponents[1].status, "bot", "bot")
	expect(model.opponents[2].position, "top", "en face")
	expect(model.opponents[3].position, "left", "gauche")
end)

test("accroches : une fois par action, rien quand l'état est renvoyé à l'identique", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ currentSeat = 2 }))
	expect(hasHook(h, "turn:2:false"), 1, "tour de 2")
	local placed = makeView({
		currentSeat = 3,
		chain = { { tileId = tile(2, 5).id, left = 2, right = 5 }, { tileId = tile(5, 6).id, left = 5, right = 6 } },
		leftEnd = 2,
		rightEnd = 6,
		lastAction = { player = 2, kind = "play", tileId = tile(5, 6).id, side = "right" },
	})
	h.client.onGameState(placed)
	h.client.onGameState(placed) -- renvoi (ex. un joueur se déconnecte)
	expect(hasHook(h, `placed:2:{tile(5, 6).id}:right:false`), 1, "domino posé une fois")
	expect(hasHook(h, "turn:3:false"), 1, "tour de 3 une fois")
	expect((assert(h.model, "modèle")).lastPlacedSide, "right", "côté du dernier coup")
	h.client.onGameState(makeView({
		currentSeat = 1,
		legalMoves = { play(tile(2, 6), "left") },
		chain = placed.chain,
		leftEnd = 2,
		rightEnd = 6,
		lastAction = { player = 3, kind = "pass" },
	}))
	expect(hasHook(h, "pass:3:false"), 1, "toc toc du joueur 3")
	expect(hasHook(h, "turn:1:true"), 1, "mon tour")
end)

test("distribution : accroche à chaque manche", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ phase = "Dealing", roundNumber = 1 }))
	h.client.onGameState(makeView({ phase = "Dealing", roundNumber = 1 }))
	h.client.onGameState(makeView({ phase = "Playing", roundNumber = 1, currentSeat = 2 }))
	h.client.onGameState(makeView({ phase = "Dealing", roundNumber = 2 }))
	expect(hasHook(h, "deal:1"), 1, "manche 1")
	expect(hasHook(h, "deal:2"), 1, "manche 2")
end)

test("fin de manche, manche nulle, fin de partie : bandeaux et accroches", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ currentSeat = 2 }))
	h.client.onGameState(makeView({
		phase = "RoundEnd",
		roundResult = { reason = "domino", winner = 2, pipTotals = { 9, 0, 4 } },
	}))
	expect((assert(h.model, "modèle")).banner, "Bèl gagne la manche (plus de dominos)", "bandeau manche")
	expect(hasHook(h, "roundEnd:2:false"), 1, "accroche manche")

	h.client.onGameState(makeView({ phase = "Dealing", roundNumber = 2 }))
	h.client.onGameState(makeView({
		phase = "RoundEnd",
		roundNumber = 2,
		roundResult = { reason = "blocked", winner = nil, pipTotals = { 4, 4, 9 } },
	}))
	expect((assert(h.model, "modèle")).banner, "Partie bloquée : manche nulle", "bandeau nulle")

	h.client.onGameState(makeView({ phase = "Dealing", roundNumber = 3 }))
	h.client.onGameState(makeView({
		phase = "MatchEnd",
		roundNumber = 3,
		scores = { 0, 3, 0 },
		roundResult = { reason = "blocked", winner = 2, pipTotals = { 9, 1, 4 } },
		matchResult = { winner = 2, cochons = { 1, 3 }, capot = true },
	}))
	local model = assert(h.model, "modèle")
	expect(model.banner, "Bèl gagne la partie ! Capot !\nCochons : toi, Chabin", "bandeau partie")
	expect(hasHook(h, "matchEnd:2:false:true"), 1, "accroche partie (je suis cochon)")
	expect(hasHook(h, "roundEnd:2:false"), 2, "dernière manche signalée aussi")
	expect(model.opponents[1].score, 3, "score affiché")
end)

print("Habillage")

test("main triée : jouables d'abord, puis du plus lourd au plus léger", function()
	local h = newClientHarness()
	local hand = { tile(0, 1), tile(2, 6), tile(5, 5), tile(1, 1), tile(3, 5), tile(0, 0) }
	local function order(): string
		local names: { string } = {}
		for _, entry in (assert(h.model, "modèle")).hand do
			table.insert(names, `{entry.a}|{entry.b}`)
		end
		return table.concat(names, " ")
	end
	h.client.onGameState(makeView({ hand = hand, currentSeat = 2 }))
	expect(order(), "5|5 2|6 3|5 1|1 0|1 0|0", "hors de mon tour")
	h.client.onGameState(makeView({
		hand = hand,
		currentSeat = 1,
		legalMoves = { play(tile(0, 1), "right"), play(tile(1, 1), "left") },
	}))
	expect(order(), "1|1 0|1 5|5 2|6 3|5 0|0", "à mon tour")
end)

test("dernier domino posé et ancre de la chaîne transmis à l'affichage", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({
		currentSeat = 1,
		chain = { { tileId = tile(1, 2).id, left = 1, right = 2 }, { tileId = tile(2, 5).id, left = 2, right = 5 } },
		chainAnchor = 2,
		leftEnd = 1,
		rightEnd = 5,
		lastAction = { player = 3, kind = "play", tileId = tile(1, 2).id, side = "left" },
	}))
	local model = assert(h.model, "modèle")
	expect(model.chainAnchor, 2, "ancre")
	expect(model.lastPlacedTileId, tile(1, 2).id, "domino posé")
	expect(model.lastPlacedSeat, 3, "posé par")
	expect(model.lastPlacedSide, "left", "côté")
	h.client.onGameState(makeView({ currentSeat = 2, lastAction = { player = 1, kind = "pass" } }))
	expect((assert(h.model, "modèle")).lastPlacedTileId, nil, "rien de posé après un passage")
end)

-- Chaînes réelles : chaque étape de parties jouées au hasard par le moteur.
type ChainSample = RealChains.Sample
local realChains = RealChains.generate

type Half = { x: number, y: number, value: number }

-- Points de contact d'un domino : ses deux moitiés, ou son centre pour un double
-- (posé en travers, ses deux moitiés sont à égale distance du voisin).
local function halvesOf(laid: ChainLayout.LaidTile): { Half }
	if laid.first == laid.second then
		return { { x = laid.x, y = laid.y, value = laid.first } }
	end
	if laid.vertical then
		return {
			{ x = laid.x, y = laid.y - laid.height / 4, value = laid.first },
			{ x = laid.x, y = laid.y + laid.height / 4, value = laid.second },
		}
	end
	return {
		{ x = laid.x - laid.width / 4, y = laid.y, value = laid.first },
		{ x = laid.x + laid.width / 4, y = laid.y, value = laid.second },
	}
end

local EPSILON = 0.01
-- zone de chaîne d'un téléphone en paysage, d'une tablette, d'un PC
local FITTING_AREAS = { { 509, 168 }, { 700, 260 }, { 1100, 420 } }
local TINY_AREA = { 300, 100 }

local function checkLayout(sample: ChainSample, width: number, height: number, mustFit: boolean): boolean
	local chain = sample.chain
	local layout = ChainLayout.layout(chain, sample.anchor, width, height)
	expect(#layout.tiles, #chain, "nombre de dominos")
	if mustFit then
		assert(layout.fits, `chaîne de {#chain} dominos trop grande pour {width}x{height}`)
	end

	for index, laid in layout.tiles do
		local placed = chain[index]
		expect(laid.tileId, placed.tileId, "ordre")
		local sameValues = (laid.first == placed.left and laid.second == placed.right)
			or (laid.first == placed.right and laid.second == placed.left)
		assert(sameValues, "valeurs affichées différentes du domino")
		if layout.fits then
			assert(
				laid.x - laid.width / 2 >= -EPSILON and laid.x + laid.width / 2 <= width + EPSILON,
				"sort en largeur"
			)
			assert(
				laid.y - laid.height / 2 >= -EPSILON and laid.y + laid.height / 2 <= height + EPSILON,
				"sort en hauteur"
			)
		end
	end

	-- aucun chevauchement
	for i = 1, #layout.tiles do
		local a = layout.tiles[i]
		for j = i + 1, #layout.tiles do
			local b = layout.tiles[j]
			local overlapX = math.min(a.x + a.width / 2, b.x + b.width / 2)
				- math.max(a.x - a.width / 2, b.x - b.width / 2)
			local overlapY = math.min(a.y + a.height / 2, b.y + b.height / 2)
				- math.max(a.y - a.height / 2, b.y - b.height / 2)
			assert(overlapX <= EPSILON or overlapY <= EPSILON, `dominos {i} et {j} se chevauchent`)
		end
	end

	-- dominos voisins : les moitiés qui se touchent portent la même valeur
	for i = 1, #chain - 1 do
		local shared = chain[i].right
		local best = math.huge
		local bestA: Half? = nil
		local bestB: Half? = nil
		for _, halfA in halvesOf(layout.tiles[i]) do
			for _, halfB in halvesOf(layout.tiles[i + 1]) do
				local distance = math.sqrt((halfA.x - halfB.x) ^ 2 + (halfA.y - halfB.y) ^ 2)
				if distance < best then
					best, bestA, bestB = distance, halfA, halfB
				end
			end
		end
		local touchA, touchB = assert(bestA, "moitié"), assert(bestB, "moitié")
		assert(
			touchA.value == shared and touchB.value == shared,
			`raccord {i}-{i + 1} : {touchA.value} contre {touchB.value}, attendu {shared}`
		)
		assert(best <= layout.unit * 1.75 + EPSILON, `dominos {i} et {i + 1} trop éloignés`)
	end
	return layout.fits
end

test("chaîne vide ou ouverture seule : au centre", function()
	expect(#ChainLayout.layout({}, 0, 500, 200).tiles, 0, "chaîne vide")
	local single = ChainLayout.layout({ { tileId = 7, left = 3, right = 4 } }, 1, 500, 200)
	expect(single.tiles[1].x, 250, "centre x")
	expect(single.tiles[1].y, 100, "centre y")
	expect(single.tiles[1].vertical, false, "à l'horizontale")
	local double = ChainLayout.layout({ { tileId = 8, left = 6, right = 6 } }, 1, 500, 200)
	expect(double.tiles[1].vertical, true, "double en travers")
end)

local SAMPLES = realChains(2500)

test("serpentin : 2500 chaînes réelles, tout tient, rien ne se chevauche, raccords justes", function()
	local longest = 0
	local smallestUnit = math.huge
	for _, sample in SAMPLES do
		longest = math.max(longest, #sample.chain)
		for _, area in FITTING_AREAS do
			checkLayout(sample, area[1], area[2], true)
		end
		local phone = FITTING_AREAS[1]
		smallestUnit = math.min(smallestUnit, ChainLayout.layout(sample.chain, sample.anchor, phone[1], phone[2]).unit)
	end
	assert(longest >= 20, `chaînes trop courtes pour le test ({longest})`)
	print(
		`         (chaîne la plus longue : {longest} dominos ; sur téléphone, plus petit domino : {smallestUnit * 2}x{smallestUnit} px)`
	)
end)

test("zone minuscule : pas d'erreur, raccords toujours justes", function()
	local overflow = 0
	for _, sample in SAMPLES do
		if not checkLayout(sample, TINY_AREA[1], TINY_AREA[2], false) then
			overflow += 1
		end
	end
	print(`         ({overflow} chaînes sur {#SAMPLES} débordent d'une zone de 300x100)`)
end)

test("double juste après un virage : en travers, avec de l'air contre le domino du coin", function()
	local seen = 0
	for _, sample in SAMPLES do
		local layout = ChainLayout.layout(sample.chain, sample.anchor, 509, 168)
		local byIndex: { [number]: any } = {}
		for _, laid in layout.tiles do
			byIndex[laid.index] = laid
		end
		for index, laid in byIndex do
			local placed = sample.chain[index]
			if placed.left == placed.right and index ~= sample.anchor then
				expect(laid.vertical, true, "double en travers")
				local step = if index > sample.anchor then -1 else 1
				local previous = byIndex[index + step]
				local beforePrevious = byIndex[index + 2 * step]
				-- coin = domino vertical qui n'est pas un double, à côté d'un domino horizontal
				local prevPlaced = sample.chain[index + step]
				local isCorner = previous
					and previous.vertical
					and prevPlaced.left ~= prevPlaced.right
					and index + step ~= sample.anchor
				if isCorner and beforePrevious then
					local spaceX = math.abs(laid.x - previous.x) - (laid.width + previous.width) / 2
					assert(spaceX >= layout.unit * 0.3, `double {index} collé au coin ({spaceX} px)`)
					seen += 1
				end
			end
		end
	end
	assert(seen > 0, "aucun double après un virage dans les échantillons")
	print(`         ({seen} doubles juste après un virage vérifiés)`)
end)

test("la chaîne tourne : une chaîne longue occupe plusieurs rangées", function()
	local sample: ChainSample? = nil
	for _, candidate in SAMPLES do
		if #candidate.chain >= 18 then
			sample = candidate
			break
		end
	end
	local chosen = assert(sample, "chaîne longue")
	local layout = ChainLayout.layout(chosen.chain, chosen.anchor, 509, 168)
	local rows: { [number]: boolean } = {}
	local count = 0
	for _, laid in layout.tiles do
		local key = math.floor(laid.y + 0.5)
		if not rows[key] then
			rows[key] = true
			count += 1
		end
	end
	assert(count >= 3, `une seule rangée pour {#chosen.chain} dominos`)
end)

print("Réglages et sons")

test("réglages : valeurs par défaut, changements notifiés une fois, désabonnement", function()
	local settings = ClientSettings.new()
	expect(settings.get().effectsEnabled, true, "effets par défaut")
	expect(settings.get().shakeLevel, "soft", "secousse par défaut")
	expect(settings.get().soundEnabled, true, "sons par défaut")
	local calls = 0
	local unsubscribe = settings.onChanged(function()
		calls += 1
	end)
	settings.setEffectsEnabled(false)
	settings.setEffectsEnabled(false)
	expect(calls, 1, "une notification")
	expect(settings.get().effectsEnabled, false, "effets coupés")
	settings.setShakeLevel("off")
	settings.setSoundEnabled(false)
	expect(calls, 3, "trois notifications")
	unsubscribe()
	settings.setSoundEnabled(true)
	expect(calls, 3, "plus de notification")
	local frozen = pcall(function()
		(settings.get() :: any).soundEnabled = false
	end)
	expect(frozen, false, "copie en lecture seule")
end)

test("secousse : forte -> douce -> aucune -> forte", function()
	expect(ClientSettings.nextShakeLevel("strong"), "soft", "forte")
	expect(ClientSettings.nextShakeLevel("soft"), "off", "douce")
	expect(ClientSettings.nextShakeLevel("off"), "strong", "aucune")
	for _, level in { "strong", "soft", "off" } do
		assert((EffectsConfig.SHAKE_PIXELS :: any)[level] ~= nil, `amplitude manquante pour {level}`)
	end
end)

test("SoundIds : vides ignorés, numéros acceptés, le reste refusé", function()
	expect(EffectsConfig.toAssetId(""), nil, "vide")
	expect(EffectsConfig.toAssetId("   "), nil, "espaces")
	expect(EffectsConfig.toAssetId("123456"), "rbxassetid://123456", "numéro")
	expect(EffectsConfig.toAssetId(" 42 "), "rbxassetid://42", "numéro avec espaces")
	expect(EffectsConfig.toAssetId("rbxassetid://987"), "rbxassetid://987", "identifiant complet")
	expect(EffectsConfig.toAssetId("abc"), nil, "texte")
	expect(EffectsConfig.toAssetId("http://example.com/son.mp3"), nil, "lien externe")
end)

test("config des sons : chaque valeur est vide ou un identifiant valide", function()
	for name, id in EffectsConfig.SOUND_IDS do
		assert(id == "" or EffectsConfig.toAssetId(id) ~= nil, `SoundId invalide pour {name} : {id}`)
	end
end)

test("tchatche : chaque phrase a une place pour sa voix, sinon le « pop » de la bulle", function()
	for _, phrase in QuickChat.PHRASES do
		local id = EffectsConfig.CHAT_VOICE_IDS[phrase.id]
		assert(id ~= nil, `place de voix manquante pour {phrase.id}`)
		assert(id == "" or EffectsConfig.toAssetId(id) ~= nil, `voix invalide pour {phrase.id} : {id}`)
		local expected = if id == "" then "pop" else "voice"
		expect(EffectsConfig.chatSound(phrase.id), expected, `son de {phrase.id}`)
	end
	expect(EffectsConfig.chatSound("inconnue"), "pop", "phrase inconnue")
	assert(EffectsConfig.SOUND_IDS.chatPop ~= nil, "son chatPop déclaré")
end)

print("Fin de partie et tutoriel")

test("écran de fin : titre, capot, classement, gagnant et cochons", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({ currentSeat = 2 }))
	h.client.onGameState(makeView({
		phase = "MatchEnd",
		roundNumber = 3,
		scores = { 0, 3, 0 },
		roundResult = { reason = "domino", winner = 2, pipTotals = { 9, 0, 4 } },
		matchResult = { winner = 2, cochons = { 1, 3 }, capot = true },
	}))
	local summary = assert((assert(h.model, "modèle")).matchSummary, "résumé")
	expect(summary.title, "Bèl gagne la partie !", "titre")
	expect(summary.capot, true, "capot")
	expect(summary.iWon, false, "pas gagné")
	expect(summary.iAmCochon, true, "je suis cochon")
	expect(#summary.rows, 3, "trois joueurs")
	expect(summary.rows[1].name, "Bèl", "le gagnant en tête")
	expect(summary.rows[1].isWinner, true, "étiquette gagnant")
	expect(summary.rows[2].name, "Toi", "à égalité, moi avant les autres")
	expect(summary.rows[2].isCochon, true, "étiquette cochon")
	h.client.onGameState(makeView({ phase = "Waiting" }))
	expect((assert(h.model, "modèle")).matchSummary, nil, "disparaît après la fin de partie")
end)

test("écran de fin : victoire sans capot", function()
	local h = newClientHarness()
	h.client.onGameState(makeView({
		phase = "MatchEnd",
		scores = { 3, 1, 0 },
		matchResult = { winner = 1, cochons = { 3 }, capot = false },
	}))
	local summary = assert((assert(h.model, "modèle")).matchSummary, "résumé")
	expect(summary.title, "Tu gagnes la partie !", "titre")
	expect(summary.iWon, true, "gagné")
	expect(summary.capot, false, "pas de capot")
	expect(summary.rows[1].isMe, true, "moi en tête")
end)

type TutorialHarness = {
	clock: VirtualClock.Clock,
	tutorial: TutorialClient.TutorialClient,
	model: TutorialClient.TutorialModel?,
	seenCount: number,
}

local function newTutorial(): TutorialHarness
	local clock = VirtualClock.new()
	local h: TutorialHarness = { clock = clock, tutorial = nil :: any, model = nil, seenCount = 0 }
	h.tutorial = TutorialClient.new({
		schedule = clock.schedule,
		onChanged = function(model)
			h.model = model
		end,
		markSeen = function()
			h.seenCount += 1
		end,
	})
	return h
end

test("tutoriel : 5 cartes de 6 s, soit 30 s en tout, puis marqué comme vu", function()
	expect(#TutorialClient.STEPS * TutorialClient.STEP_SECONDS, 30, "durée totale")
	local h = newTutorial()
	expect(h.tutorial.onSeated(false, true), true, "démarre à la première table")
	expect((assert(h.model, "modèle")).index, 1, "première carte")
	h.clock.advance(TutorialClient.STEP_SECONDS * 2 + 0.1)
	expect((assert(h.model, "modèle")).index, 3, "avance toute seule")
	h.clock.advance(TutorialClient.STEP_SECONDS * 3)
	expect((assert(h.model, "modèle")).visible, false, "fermé à la fin")
	expect(h.seenCount, 1, "marqué comme vu")
end)

test("tutoriel : pas relancé si déjà vu ou données pas encore chargées", function()
	local h = newTutorial()
	expect(h.tutorial.onSeated(true, true), false, "déjà vu")
	expect(h.tutorial.onSeated(false, false), false, "données pas chargées")
	expect(h.tutorial.getModel().visible, false, "fermé")
end)

test("tutoriel : Suivant, Passer, et revu à la demande", function()
	local h = newTutorial()
	h.tutorial.start()
	h.tutorial.next()
	expect((assert(h.model, "modèle")).index, 2, "Suivant")
	h.clock.advance(TutorialClient.STEP_SECONDS - 0.5)
	expect((assert(h.model, "modèle")).index, 2, "le délai repart après Suivant")
	h.tutorial.skip()
	expect((assert(h.model, "modèle")).visible, false, "Passer ferme")
	expect(h.seenCount, 1, "vu")
	h.clock.advance(60)
	expect((assert(h.model, "modèle")).visible, false, "ne se rouvre pas tout seul")
	h.tutorial.start()
	for _ = 1, #TutorialClient.STEPS - 1 do
		h.tutorial.next()
	end
	expect((assert(h.model, "modèle")).isLast, true, "dernière carte")
	h.tutorial.next()
	expect((assert(h.model, "modèle")).visible, false, "terminé")
end)

test("tutoriel : textes courts et sans règle oubliée", function()
	local all = ""
	for _, step in TutorialClient.STEPS do
		assert(#step.text <= 160, `carte trop longue : {step.title}`)
		all ..= string.lower(step.text)
	end
	for _, word in { "boudé", "cochon", "capot", "plus petit total", "3 manches" } do
		assert(string.find(all, word, 1, true) ~= nil, `le tutoriel ne parle pas de « {word} »`)
	end
end)

print("Force de frappe")

test("appui court = posé doux, appui long = claquement, borné sous la casse de table", function()
	expect(GameClient.powerFromHold(0), GameClient.TAP_POWER, "toucher")
	expect(GameClient.powerFromHold(GameClient.QUICK_TAP_SECONDS), GameClient.TAP_POWER, "toucher rapide")
	expect(GameClient.powerFromHold(GameClient.HOLD_FOR_FULL_POWER), GameClient.HOLD_MAX_POWER, "appui complet")
	expect(GameClient.powerFromHold(5), GameClient.HOLD_MAX_POWER, "appui très long")
	assert(GameClient.HOLD_MAX_POWER < GameClient.BREAK_POWER, "un appui long ne casse jamais la table")
	expect(GameClient.powerFromHold(0 / 0), GameClient.TAP_POWER, "valeur invalide")
	local previous = 0
	for step = 0, 20 do
		local power = GameClient.powerFromHold(step * 0.05)
		assert(power >= previous, "la force ne baisse jamais quand on appuie plus longtemps")
		previous = power
	end
end)

test("la force part avec le coup, et reste gardée pendant le choix du côté", function()
	local h = newClientHarness()
	h.client.onGameState(myTurnView())
	h.client.tapTile(tile(2, 6).id, 0.9)
	expect(h.sent[1].power, 0.9, "force envoyée")

	local both = newClientHarness()
	local t = tile(2, 5)
	both.client.onGameState(makeView({
		currentSeat = 1,
		hand = { t },
		chain = { { tileId = tile(2, 2).id, left = 2, right = 2 }, { tileId = tile(2, 5).id + 1, left = 2, right = 5 } },
		leftEnd = 2,
		rightEnd = 5,
		legalMoves = { play(t, "left"), play(t, "right") },
	}))
	expect(both.client.tapTile(t.id, 0.75), "choose", "choix du côté")
	both.client.chooseSide("left")
	expect(both.sent[1].power, 0.75, "force du premier appui")

	local plain = newClientHarness()
	plain.client.onGameState(myTurnView())
	plain.client.tapTile(tile(2, 6).id)
	expect(plain.sent[1].power, GameClient.TAP_POWER, "sans appui : posé doux")
end)

test("force du dernier domino posé transmise à l'affichage", function()
	local h = newClientHarness()
	local view = makeView({
		currentSeat = 3,
		lastAction = { player = 2, kind = "play", tileId = tile(2, 5).id, side = "left" },
	}) :: any
	view.lastPower = 0.8
	h.client.onGameState(view)
	expect((assert(h.model, "modèle")).lastPlacedPower, 0.8, "force")
end)

print("Coup final et casse de table")

-- mon tour, un seul domino jouable ; scores donnés
local function lastTileView(scores: { number }): any
	local view = makeView({
		currentSeat = 1,
		turnEndsAt = 115,
		hand = { tile(5, 6) },
		legalMoves = { play(tile(5, 6), "right") },
		scores = scores,
	}) :: any
	view.winsToMatch = 3
	return view
end

test("jauge : aller-retour régulier, zone dorée en haut", function()
	expect(Finisher.value(0), 0, "départ en bas")
	expect(Finisher.value(Finisher.PERIOD / 2), 1, "en haut à mi-période")
	expect(Finisher.value(Finisher.PERIOD), 0, "revenu en bas")
	expect(Finisher.value(-1), 0, "temps négatif")
	expect(Finisher.value(0 / 0), 0, "NaN")
	for step = 0, 40 do
		local value = Finisher.value(step * 0.137)
		assert(value >= 0 and value <= 1, "entre 0 et 1")
	end
	expect(Finisher.isPerfect((Finisher.ZONE_MIN + Finisher.ZONE_MAX) / 2), true, "dans la zone")
	expect(Finisher.isPerfect(0.5), false, "hors zone")
end)

test("jauge réussie : seule façon de casser la table ; ratée : gros claquement qui ne casse rien", function()
	expect(Finisher.BREAK_POWER, GameClient.BREAK_POWER, "même seuil client et jauge")
	assert(Finisher.powerFor(Finisher.ZONE_MIN) >= GameClient.BREAK_POWER, "réussie : casse")
	for _, value in { 0, 0.3, 0.79, 0.95, 1 } do
		assert(Finisher.powerFor(value) < GameClient.BREAK_POWER, `ratée ({value}) : pas de casse`)
	end
	assert(GameService.BOT_MAX_POWER < GameClient.BREAK_POWER, "un bot ne casse jamais la table")
end)

test(
	"cinématique : impact après gros plan et ralenti, écran de fin encore lisible avant la partie suivante",
	function()
		expect(Finisher.BREAK_DELAY, Finisher.CLOSEUP_SECONDS + Finisher.SLAM_SECONDS, "impact")
		assert(Finisher.BREAK_SECONDS > Finisher.BREAK_DELAY + 1, "on voit la table en morceaux")
		local remaining = GameService.DEFAULT_SETTINGS.matchEndSeconds - Finisher.BREAK_SECONDS
		assert(remaining >= 4, `écran de fin visible seulement {remaining} s`)
		local natural = EffectsConfig.FLY_SECONDS + EffectsConfig.slam(1).slamSeconds
		assert(math.abs(natural * Finisher.slowMotion(natural) - Finisher.SLAM_SECONDS) < 1e-9, "ralenti exact")
		assert(Finisher.slowMotion(natural) > 1, "c'est bien un ralenti")
		expect(Finisher.slowMotion(0), 1, "durée nulle")
	end
)

test("coup final : seulement mon dernier domino qui me fait gagner la partie", function()
	local h = newClientHarness()
	h.client.onGameState(lastTileView({ 2, 0, 1 }))
	expect((assert(h.model, "modèle")).finisher, true, "2 manches, dernier domino jouable")
	h.client.onGameState(lastTileView({ 1, 0, 2 }))
	expect((assert(h.model, "modèle")).finisher, false, "gagner la manche ne finit pas la partie")
	local twoTiles = lastTileView({ 2, 0, 0 })
	twoTiles.yourHand = { tile(5, 6), tile(0, 0) }
	h.client.onGameState(twoTiles)
	expect((assert(h.model, "modèle")).finisher, false, "encore deux dominos")
	local blocked = lastTileView({ 2, 0, 0 })
	blocked.legalMoves = {}
	h.client.onGameState(blocked)
	expect((assert(h.model, "modèle")).finisher, false, "dernier domino pas jouable")
	local notMine = lastTileView({ 2, 0, 0 })
	notMine.currentSeat = 2
	notMine.legalMoves = {}
	h.client.onGameState(notMine)
	expect((assert(h.model, "modèle")).finisher, false, "pas mon tour")
end)

test("casse de table : fin de partie sur un coup final réussi du gagnant, vue par toute la table", function()
	local function endView(power: number, player: number, winner: number): any
		local view = makeView({
			phase = "MatchEnd",
			yourSeat = 3, -- je regarde, c'est un autre qui casse
			hand = {},
			lastAction = { player = player, kind = "play", tileId = tile(5, 6).id, side = "right" },
			matchResult = { winner = winner, cochons = {}, capot = false },
			scores = { 3, 1, 1 },
		}) :: any
		view.lastPower = power
		view.winsToMatch = 3
		return view
	end
	local h = newClientHarness()
	h.client.onGameState(endView(1, 1, 1))
	local model = assert(h.model, "modèle")
	expect(model.tableBreak, true, "coup final réussi")
	expect(model.breakSeat, 1, "cassée par le gagnant")
	h.client.onGameState(endView(0.85, 1, 1))
	expect((assert(h.model, "modèle")).tableBreak, false, "jauge ratée")
	h.client.onGameState(endView(1, 2, 1))
	expect((assert(h.model, "modèle")).tableBreak, false, "le dernier coup n'est pas celui du gagnant")
	local playing = endView(1, 1, 1)
	playing.phase = "Playing"
	playing.matchResult = nil
	h.client.onGameState(playing)
	expect((assert(h.model, "modèle")).tableBreak, false, "partie pas finie")
end)

test("effets : plus on frappe fort, plus ça secoue, plus c'est fort et rapide", function()
	local soft = EffectsConfig.slam(0)
	local hard = EffectsConfig.slam(1)
	assert(hard.lift > soft.lift, "élan plus haut")
	assert(hard.slamSeconds < soft.slamSeconds and hard.slamSeconds > 0, "frappe plus rapide")
	assert(hard.trembleStuds > soft.trembleStuds, "tremblement plus grand")
	assert(hard.shakeScale > soft.shakeScale, "secousse plus forte")
	assert(hard.volume > soft.volume and hard.volume <= 1, "son plus fort")
	assert(hard.pitch < soft.pitch, "son plus grave")
	expect(EffectsConfig.slam(7).lift, hard.lift, "force bornée à 1")
	expect(EffectsConfig.slam(0 / 0).lift, EffectsConfig.slam(0.5).lift, "valeur invalide = moyenne")
end)

print(`\n{passed} réussis, {failed} échoués`)

-- Intégration : vrai serveur, vrais clients ---------------------------------

local LATENCY = 0.05
local MATCHES = 300

local istats = {
	matches = 0,
	requests = 0,
	accepted = 0,
	rejected = 0,
	timeouts = 0,
	autoPasses = 0,
	buttonPasses = 0,
	invalidTaps = 0,
	sideChoices = 0,
	views = 0,
}

local function runIntegration(seed: number, playerCount: number)
	local config = RulesConfig.get()
	config.playerCount = playerCount
	local clock = VirtualClock.new()
	local rng = makeRng(seed * 31 + 7)
	local closed = false
	local matchEnds = 0
	local game: GameService.GameTable
	local seatOwners: { [number]: number } = {}

	-- bot observé : un coup serveur pour un humain connecté = timeout
	local bot: GameService.BotApi = {
		chooseMove = function(view, level, botRng)
			if seatOwners[view.seat] ~= nil then
				istats.timeouts += 1
			end
			return BotAI.chooseMove(view, level, botRng)
		end,
	}

	game = GameService.new({
		tableId = "INT",
		config = config,
		deck = TileDefs.createDeck(6),
		rulesEngine = RulesEngine,
		botAI = bot,
		botLevel = "easy",
		rng = makeRng(seed),
		now = clock.now,
		schedule = clock.schedule,
		send = function(player, view)
			local client = (player :: any).client :: GameClient.GameClient
			istats.views += 1
			clock.schedule(LATENCY, function()
				client.onGameState(view :: any)
			end)
		end,
		onMatchEnd = function()
			matchEnds += 1
		end,
		onClosed = function()
			closed = true
		end,
	})

	local humans = rng(1, playerCount)
	for userId = 1, humans do
		local user = {} :: any
		local thinking = false
		local pressedPass = false

		local function onRequest(accepted: boolean)
			istats.requests += 1
			if accepted then
				istats.accepted += 1
			else
				istats.rejected += 1
			end
		end

		local client: GameClient.GameClient
		local function think()
			thinking = false
			local model = client.getModel()
			if not model.isMyTurn or model.waitingForServer or model.isBoude then
				return
			end
			if model.sideChoice then
				istats.sideChoices += 1
				client.chooseSide(if rng(1, 2) == 1 then "left" else "right")
				return
			end
			-- parfois un clic sur un domino injouable
			local pick = model.hand[rng(1, #model.hand)]
			local result = client.tapTile(pick.id)
			if result == "invalid" then
				istats.invalidTaps += 1
			end
			if result ~= "sent" then
				thinking = true
				clock.schedule(0.3, think)
			end
		end

		client = GameClient.new({
			sendPlay = function(payload)
				clock.schedule(LATENCY, function()
					onRequest(game.handlePlay(userId, payload))
				end)
			end,
			sendPass = function()
				if pressedPass then
					istats.buttonPasses += 1
				else
					istats.autoPasses += 1
				end
				pressedPass = false
				clock.schedule(LATENCY, function()
					onRequest(game.handlePass(userId, nil))
				end)
			end,
			schedule = clock.schedule,
			hooks = {
				onDeal = function() end,
				onTurnStart = function() end,
				onTilePlaced = function() end,
				onPass = function() end,
				onBoude = function()
					-- un joueur sur trois appuie sur Passer avant le passage auto
					if rng(1, 3) == 1 then
						clock.schedule(0.5, function()
							pressedPass = true
							if not client.pressPass() then
								pressedPass = false
							end
						end)
					end
				end,
				onInvalidTap = function() end,
				onRoundEnd = function() end,
				onMatchEnd = function() end,
			},
			onChanged = function(model)
				if model.isMyTurn and not model.waitingForServer and not model.isBoude and not thinking then
					thinking = true
					clock.schedule(0.3 + rng(0, 2700) / 1000, think)
				end
			end,
		})
		user.client = client
		user.userId = userId
		assert(game.addPlayer(user, userId, `Joueur {userId}`), "addPlayer refusé")
		seatOwners[assert(game.getSeatOf(userId), "siège")] = userId
	end

	local steps = 0
	while matchEnds < 1 do
		assert(not closed, "table fermée")
		assert(clock.step(), "table bloquée")
		steps += 1
		assert(steps < 100000, "partie sans fin")
	end
	istats.matches += 1
end

print(`\nIntégration : {MATCHES} parties, vrai GameService, latence {LATENCY * 1000} ms`)
local started = os.clock()
local failures: { string } = {}
for seed = 1, MATCHES do
	local playerCount = if seed % 4 == 0 then 4 else 3
	local ok, err = pcall(runIntegration, seed, playerCount)
	if not ok then
		table.insert(failures, `seed {seed} : {err}`)
	end
end
print(`  parties terminées      {istats.matches} / {MATCHES}`)
print(`  vues reçues            {istats.views}`)
print(`  requêtes envoyées      {istats.requests} (acceptées {istats.accepted}, refusées {istats.rejected})`)
print(`  timeouts humains       {istats.timeouts}`)
print(`  boudé : auto {istats.autoPasses}, bouton {istats.buttonPasses}`)
print(`  clics injouables       {istats.invalidTaps} (jamais envoyés), choix de côté {istats.sideChoices}`)
print(`  durée                  {string.format("%.1f", os.clock() - started)} s`)
print(`  échecs                 {#failures}`)
for index = 1, math.min(#failures, 5) do
	print(`    {failures[index]}`)
end

local integrationOk = #failures == 0 and istats.rejected == 0 and istats.timeouts == 0
if not integrationOk then
	print("  ÉCHEC : une requête client refusée ou un timeout humain est une anomalie")
end

if failed > 0 or not integrationOk then
	process.exit(1)
end
