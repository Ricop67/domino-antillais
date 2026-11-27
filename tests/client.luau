--!strict
-- Tests du contrôleur client sous Lune : lune run tests/client
-- 1. Faux serveur : états GameState écrits à la main.
-- 2. Intégration : vrai GameService <-> vrais GameClient, réseau simulé avec latence.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local GameClient = require("../src/client/Controllers/GameClient")
local GameService = require("../src/server/GameService")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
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

-- Faux serveur ------------------------------------------------------------

type Sent = { kind: string, tileId: number?, side: string? }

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
			table.insert(h.sent, { kind = "play", tileId = payload.tileId, side = payload.side })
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
	expect(model.hand[1].playable, true, "2|6")
	expect(model.hand[2].playable, true, "5|5")
	expect(model.hand[3].playable, false, "0|1")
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
	expect((assert(h.model, "modèle")).hand[3].playable, true, "0|1 jouable")
	expect(h.client.tapTile(tile(2, 6).id), "invalid", "2|6 refusé")
	expect(h.client.tapTile(tile(0, 1).id), "sent", "0|1 envoyé")
	expect(h.sent[1].side, "right", "côté du serveur")
end)

test("verrou : un envoi par tour, levé par la vue suivante ou après 2 s", function()
	local h = newClientHarness()
	h.client.onGameState(myTurnView())
	expect(h.client.tapTile(tile(2, 6).id), "sent", "premier clic")
	expect((assert(h.model, "modèle")).waitingForServer, true, "attente serveur")
	expect((assert(h.model, "modèle")).hand[2].playable, false, "plus rien de jouable")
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
	expect((assert(h.model, "modèle")).hand[1].selected, true, "domino sélectionné")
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
		matchResult = { winner = 2, cochons = { 1, 3 } },
	}))
	local model = assert(h.model, "modèle")
	expect(model.banner, "Bèl gagne la partie !\nCochons : toi, Chabin", "bandeau partie")
	expect(hasHook(h, "matchEnd:2:false:true"), 1, "accroche partie (je suis cochon)")
	expect(hasHook(h, "roundEnd:2:false"), 2, "dernière manche signalée aussi")
	expect(model.opponents[1].score, 3, "score affiché")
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
