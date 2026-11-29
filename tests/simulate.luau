--!strict
-- Simulation du serveur sous Lune : lune run tests/simulate
-- GameService tourne avec une horloge virtuelle, de faux clients et les vrais modules de règles.
-- Les faux clients passent par handlePlay / handlePass, comme les RemoteEvents en jeu.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local GameService = require("../src/server/GameService")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
local makeRng = require("./lib/Rng")

type ClientView = GameService.ClientView
type Move = GameService.Move
type Rng = GameService.Rng
type Clock = VirtualClock.Clock

local SETTINGS = GameService.DEFAULT_SETTINGS
local DECK = TileDefs.createDeck(6)
local TOTAL_MATCHES = 10000
local MATCHES_PER_TABLE = 2
local FOUR_PLAYER_SHARE = 5 -- une table sur 5 à 4 joueurs

local stats = {
	tables = 0,
	matches = 0,
	matches4 = 0,
	matchesBotsOnly = 0,
	rounds = 0,
	roundsDomino = 0,
	roundsBlocked = 0,
	roundsVoid = 0,
	cochons = 0,
	views = 0,
	accepted = 0,
	staleRejected = 0,
	garbageRejected = 0,
	doubleRejected = 0,
	timeouts = 0,
	awayMoves = 0,
	disconnects = 0,
	reclaims = 0,
	rejoinNew = 0,
	expired = 0,
}

type FakeClient = {
	userId: number,
	name: string,
	last: ClientView?,
	views: number,
	away: boolean,
	onView: ((view: ClientView) -> ())?,
}

type Harness = {
	clock: Clock,
	game: GameService.GameTable,
	closed: boolean,
	matchEnds: { GameService.MatchResult },
	rounds: { GameService.RoundResult },
	clients: { FakeClient },
	serverTimers: number,
}

-- Cherche un domino d'une autre main n'importe où dans la vue.
local function scanForeign(value: { [any]: any }, foreign: { [number]: boolean })
	for key, child in value do
		if (key == "id" or key == "tileId") and foreign[child] then
			error(`fuite : le domino {child} d'un autre joueur apparaît dans la vue`)
		end
		if type(child) == "table" then
			scanForeign(child, foreign)
		end
	end
end

-- Vérifie chaque vue envoyée : bon destinataire, sa main exacte, rien des autres mains.
local function checkView(h: Harness, client: FakeClient, view: ClientView)
	stats.views += 1
	local raw = view :: any
	assert(raw.hands == nil and raw.deck == nil, "champ interdit dans la vue")
	local seat = h.game.getSeatOf(client.userId)
	assert(seat ~= nil and view.yourSeat == seat, "vue envoyée au mauvais siège")

	local state = h.game.getState()
	if state == nil then
		assert(#view.yourHand == 0, "main envoyée hors partie")
		return
	end

	local hand = state.hands[seat]
	assert(#view.yourHand == #hand, "taille de main incorrecte")
	local mine: { [number]: boolean } = {}
	for _, tile in hand do
		mine[tile.id] = true
	end
	for _, tile in view.yourHand do
		assert(mine[tile.id], "domino absent de la vraie main")
	end

	local foreign: { [number]: boolean } = {}
	for i, other in state.hands do
		assert(view.seats[i].handCount == #other, "nombre de dominos affiché faux")
		if i ~= seat then
			for _, tile in other do
				foreign[tile.id] = true
			end
		end
	end
	scanForeign(raw, foreign)

	-- chainAnchor désigne bien le domino d'ouverture
	if #view.chain == 0 then
		assert(view.chainAnchor == 0, "chainAnchor sans chaîne")
	else
		local openingId: number? = nil
		for _, entry in state.history do
			if entry.kind == "play" then
				openingId = entry.tileId
				break
			end
		end
		local anchored = view.chain[view.chainAnchor]
		assert(anchored ~= nil and anchored.tileId == openingId, "chainAnchor ne désigne pas l'ouverture")
	end

	if view.phase == "Playing" and view.currentSeat == seat then
		assert(#view.legalMoves > 0, "aucun coup proposé à son tour")
		local now = h.clock.now()
		local endsAt = view.turnEndsAt
		assert(endsAt ~= nil and endsAt >= now and endsAt <= now + SETTINGS.turnSeconds, "turnEndsAt incohérent")
	else
		assert(#view.legalMoves == 0, "coups proposés hors de son tour")
	end
end

local function newHarness(seed: number, config: GameService.Config?, botLevel: GameService.BotLevel?): Harness
	local clock = VirtualClock.new()
	local h: Harness = {
		clock = clock,
		game = nil :: any,
		closed = false,
		matchEnds = {},
		rounds = {},
		clients = {},
		serverTimers = 0,
	}

	-- moteur réel, observé pour compter les manches
	local engine: GameService.RulesEngineApi = {
		newMatch = RulesEngine.newMatch,
		nextRound = RulesEngine.nextRound,
		getLegalMoves = RulesEngine.getLegalMoves,
		isLegalMove = RulesEngine.isLegalMove,
		applyMove = function(state, move)
			local newState = RulesEngine.applyMove(state, move)
			if newState.roundResult and not state.roundResult then
				table.insert(h.rounds, newState.roundResult)
			end
			return newState
		end,
	}

	-- bot réel, observé pour compter les timeouts et les coups joués pour un absent
	local bot: GameService.BotApi = {
		chooseMove = function(view, level, rng)
			for _, client in h.clients do
				if h.game.getSeatOf(client.userId) == view.seat then
					if client.away then
						stats.awayMoves += 1
					else
						stats.timeouts += 1
					end
				end
			end
			return BotAI.chooseMove(view, level, rng)
		end,
	}

	-- compte les timers serveur actifs pour détecter les fuites
	local function schedule(seconds: number, callback: () -> ()): () -> ()
		h.serverTimers += 1
		local done = false
		local cancel = clock.schedule(seconds, function()
			done = true
			h.serverTimers -= 1
			callback()
		end)
		return function()
			if not done then
				done = true
				h.serverTimers -= 1
				cancel()
			end
		end
	end

	h.game = GameService.new({
		tableId = "SIM",
		config = config or RulesConfig.get("Martinique"),
		deck = DECK,
		rulesEngine = engine,
		botAI = bot,
		botLevel = botLevel or "easy",
		rng = makeRng(seed),
		now = clock.now,
		schedule = schedule,
		send = function(player, view)
			local client = player :: FakeClient
			checkView(h, client, view)
			client.last = view
			client.views += 1
			local onView = client.onView
			if onView then
				onView(view)
			end
		end,
		onMatchEnd = function(result)
			table.insert(h.matchEnds, result)
		end,
		onClosed = function()
			h.closed = true
		end,
	})
	return h
end

local function join(h: Harness, userId: number): FakeClient
	local client: FakeClient = {
		userId = userId,
		name = `Joueur {userId}`,
		last = nil,
		views = 0,
		away = false,
		onView = nil,
	}
	table.insert(h.clients, client)
	assert(h.game.addPlayer(client, userId, client.name), "addPlayer refusé")
	return client
end

local function submit(h: Harness, client: FakeClient, move: Move): boolean
	if move.kind == "pass" then
		return h.game.handlePass(client.userId, nil)
	end
	return h.game.handlePlay(client.userId, { tileId = move.tileId, side = move.side })
end

local function currentClient(h: Harness): FakeClient?
	local state = h.game.getState()
	if state == nil or h.game.getPhase() ~= "Playing" then
		return nil
	end
	for _, client in h.clients do
		if not client.away and h.game.getSeatOf(client.userId) == state.currentPlayer then
			return client
		end
	end
	return nil
end

local function lastView(client: FakeClient): ClientView
	return assert(client.last, "aucune vue reçue")
end

-- Table en phase Playing avec `humans` faux clients (ids 1..humans).
local function startedHarness(seed: number, humans: number, config: GameService.Config?): Harness
	local h = newHarness(seed, config)
	local playerCount = (config or RulesConfig.get("Martinique")).playerCount
	for userId = 1, humans do
		join(h, userId)
	end
	if humans < playerCount then
		h.clock.advance(SETTINGS.botFillSeconds)
	end
	h.clock.advance(SETTINGS.dealSeconds)
	assert(h.game.getPhase() == "Playing", `phase inattendue : {h.game.getPhase()}`)
	return h
end

-- Tous les faux clients jouent un coup légal après un court délai.
local function autoPlayAll(h: Harness)
	local rng = makeRng(99)
	for _, client in h.clients do
		client.onView = function(view)
			if #view.legalMoves == 0 then
				return
			end
			local move = view.legalMoves[rng(1, #view.legalMoves)]
			h.clock.schedule(0.5, function()
				submit(h, client, move)
			end)
		end
	end
end

local function runUntil(h: Harness, predicate: () -> boolean)
	for _ = 1, 100000 do
		if predicate() then
			return
		end
		assert(h.clock.step(), "plus aucun évènement : table bloquée")
	end
	error("condition jamais atteinte")
end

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

print("Attente et démarrage")

test("un humain seul : bots ajoutés après 10 s, puis distribution", function()
	local h = newHarness(1)
	local client = join(h, 1)
	expect(h.game.getPhase(), "Waiting", "phase")
	h.clock.advance(SETTINGS.botFillSeconds - 0.1)
	expect(h.game.getPhase(), "Waiting", "phase avant 10 s")
	h.clock.advance(0.2)
	expect(h.game.getPhase(), "Dealing", "phase après 10 s")
	local view = lastView(client)
	expect(view.seats[2].status, "bot", "siège 2")
	expect(view.seats[3].status, "bot", "siège 3")
	expect(#view.yourHand, 7, "main reçue")
	h.clock.advance(SETTINGS.dealSeconds)
	expect(h.game.getPhase(), "Playing", "phase")
end)

test("table complète : la partie démarre sans attendre", function()
	local h = newHarness(2)
	for userId = 1, 3 do
		join(h, userId)
	end
	expect(h.game.getPhase(), "Dealing", "phase")
	expect(h.game.isJoinable(), false, "table pleine")
end)

test("chaque client reçoit sa main et rien d'autre", function()
	local h = startedHarness(3, 3)
	local state = assert(h.game.getState(), "état absent")
	for _, client in h.clients do
		local view = lastView(client)
		local seat = assert(h.game.getSeatOf(client.userId), "siège")
		expect(#view.yourHand, 7, "taille de main")
		expect(view.yourHand[1].id, state.hands[seat][1].id, "main exacte")
		expect(#view.legalMoves > 0, seat == state.currentPlayer, "coups uniquement à son tour")
	end
end)

print("Validation des requêtes")

test("requêtes mal formées, hors tour ou illégales : refusées, état inchangé", function()
	local h = startedHarness(4, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local other = h.clients[if cur.userId == 1 then 2 else 1]
	local view = lastView(cur)
	local opening = view.legalMoves[1]
	local notOpening = 0
	for _, tile in view.yourHand do
		if tile.id ~= opening.tileId then
			notOpening = tile.id
			break
		end
	end
	local foreignTile = lastView(other).yourHand[1].id
	local before = h.game.getState()

	local attempts: { { name: string, call: () -> boolean } } = {
		{
			name = "nil",
			call = function()
				return h.game.handlePlay(cur.userId, nil)
			end,
		},
		{
			name = "texte",
			call = function()
				return h.game.handlePlay(cur.userId, "1")
			end,
		},
		{
			name = "nombre",
			call = function()
				return h.game.handlePlay(cur.userId, 5)
			end,
		},
		{
			name = "table vide",
			call = function()
				return h.game.handlePlay(cur.userId, {})
			end,
		},
		{
			name = "id texte",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = tostring(opening.tileId), side = "left" })
			end,
		},
		{
			name = "id décimal",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = 2.5, side = "left" })
			end,
		},
		{
			name = "id NaN",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = 0 / 0, side = "left" })
			end,
		},
		{
			name = "id infini",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = math.huge, side = "left" })
			end,
		},
		{
			name = "id hors jeu",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = 29, side = "left" })
			end,
		},
		{
			name = "côté inconnu",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = opening.tileId, side = "up" })
			end,
		},
		{
			name = "sans côté",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = opening.tileId })
			end,
		},
		{
			name = "domino d'un autre",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = foreignTile, side = "left" })
			end,
		},
		{
			name = "pas le double d'ouverture",
			call = function()
				return h.game.handlePlay(cur.userId, { tileId = notOpening, side = "left" })
			end,
		},
		{
			name = "hors de son tour",
			call = function()
				return h.game.handlePlay(other.userId, { tileId = foreignTile, side = "left" })
			end,
		},
		{
			name = "joueur non assis",
			call = function()
				return h.game.handlePlay(999, { tileId = opening.tileId, side = "left" })
			end,
		},
		{
			name = "passer alors qu'on peut jouer",
			call = function()
				return h.game.handlePass(cur.userId, nil)
			end,
		},
		{
			name = "passer avec argument",
			call = function()
				return h.game.handlePass(cur.userId, {})
			end,
		},
	}
	for _, attempt in attempts do
		h.clock.advance(0.25) -- reste sous le plafond de requêtes
		expect(attempt.call(), false, attempt.name)
		assert(h.game.getState() == before, `état modifié par : {attempt.name}`)
	end

	-- le coup valide passe (les refus ne venaient pas du plafond)
	h.clock.advance(1)
	expect(submit(h, cur, opening), true, "coup valide")
	local state = assert(h.game.getState(), "état")
	expect(#state.history, 1, "coup enregistré")
	assert(state.currentPlayer ~= h.game.getSeatOf(cur.userId), "le tour passe")
	expect(submit(h, cur, opening), false, "double envoi")
end)

test("plafond de 5 requêtes par seconde", function()
	local h = startedHarness(5, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local move = lastView(cur).legalMoves[1]
	for _ = 1, SETTINGS.maxRequestsPerSecond do
		h.game.handlePlay(cur.userId, nil)
	end
	expect(submit(h, cur, move), false, "6e requête dans la seconde")
	h.clock.advance(1)
	expect(submit(h, cur, move), true, "après une seconde")
end)

print("Timer de tour")

test("timeout à 15 s : le bot joue à la place du joueur", function()
	local h = startedHarness(6, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local start = h.clock.now()
	expect(lastView(cur).turnEndsAt, start + SETTINGS.turnSeconds, "turnEndsAt")
	h.clock.advance(SETTINGS.turnSeconds - 0.1)
	expect(#(assert(h.game.getState(), "état")).history, 0, "rien avant 15 s")
	h.clock.advance(0.2)
	local state = assert(h.game.getState(), "état")
	expect(#state.history, 1, "coup joué au timeout")
	expect(state.history[1].player, h.game.getSeatOf(cur.userId), "joué pour le bon siège")
end)

test("au tour d'un bot, il joue en 0,8 à 1,6 s", function()
	local h = startedHarness(7, 1)
	local state = assert(h.game.getState(), "état")
	local guard = 0
	-- laisse le timeout humain jouer jusqu'à tomber sur un bot
	while state.currentPlayer == 1 do
		h.clock.advance(SETTINGS.turnSeconds + 0.01)
		state = assert(h.game.getState(), "état")
		guard += 1
		assert(guard < 5, "le bot ne joue jamais")
	end
	local count = #state.history
	h.clock.advance(SETTINGS.botMinDelay - 0.01)
	expect(#(assert(h.game.getState(), "état")).history, count, "trop rapide")
	h.clock.advance(SETTINGS.botMaxDelay - SETTINGS.botMinDelay + 0.02)
	assert(#(assert(h.game.getState(), "état")).history > count, "le bot n'a pas joué")
end)

print("Déconnexion et reprise")

test("déconnexion pendant son tour : un bot joue tout de suite à sa place", function()
	local h = startedHarness(8, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local seat = h.game.getSeatOf(cur.userId) :: number
	h.game.removePlayer(cur.userId)
	cur.away = true
	h.clock.advance(SETTINGS.botMaxDelay + 0.01)
	local state = assert(h.game.getState(), "état")
	expect(#state.history, 1, "coup joué pour l'absent")
	local witness = h.clients[if cur.userId == 1 then 2 else 1]
	expect(lastView(witness).seats[seat].status, "away", "statut vu par les autres")
	expect(h.game.hasReservedSeat(cur.userId), true, "place réservée")
end)

test("reprise avant 60 s : même siège, main renvoyée", function()
	local h = startedHarness(9, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local seat = h.game.getSeatOf(cur.userId)
	h.game.removePlayer(cur.userId)
	cur.away = true
	h.clock.advance(30)
	local views = cur.views
	expect(h.game.addPlayer(cur, cur.userId, cur.name), true, "reprise")
	cur.away = false
	expect(h.game.getSeatOf(cur.userId), seat, "même siège")
	assert(cur.views > views, "vue renvoyée")
	local view = lastView(cur)
	expect(view.seats[seat :: number].status, "human", "statut")
	expect(#view.yourHand, #(assert(h.game.getState(), "état")).hands[seat :: number], "main renvoyée")
end)

test("reprise pendant son tour : le timer humain repart, le bot ne joue pas", function()
	local h = startedHarness(10, 3)
	local cur = assert(currentClient(h), "joueur courant")
	h.game.removePlayer(cur.userId)
	h.clock.advance(0.5) -- avant le coup du bot
	expect(h.game.addPlayer(cur, cur.userId, cur.name), true, "reprise")
	expect(lastView(cur).turnEndsAt, h.clock.now() + SETTINGS.turnSeconds, "nouveau délai")
	assert(#lastView(cur).legalMoves > 0, "coups proposés")
	h.clock.advance(SETTINGS.botMaxDelay + 1)
	expect(#(assert(h.game.getState(), "état")).history, 0, "le bot n'a pas joué")
end)

test("reprise après 60 s : la place est définitivement à un bot", function()
	local h = startedHarness(11, 3)
	local leaver = h.clients[3]
	local seat = h.game.getSeatOf(leaver.userId) :: number
	h.game.removePlayer(leaver.userId)
	leaver.away = true
	h.clock.advance(SETTINGS.reconnectSeconds + 0.1)
	expect(h.game.hasReservedSeat(leaver.userId), false, "réservation expirée")
	expect(h.game.addPlayer(leaver, leaver.userId, leaver.name), false, "pas de reprise")
	expect(lastView(h.clients[1]).seats[seat].status, "bot", "siège devenu bot")
end)

test("tout le monde part en attente : la table se ferme", function()
	local h = newHarness(12)
	join(h, 1)
	h.game.removePlayer(1)
	expect(h.closed, true, "fermée")
	expect(h.serverTimers, 0, "aucun timer restant")
end)

test("tout le monde part en partie : fermeture après 60 s", function()
	local h = startedHarness(13, 3)
	for _, client in h.clients do
		h.game.removePlayer(client.userId)
		client.away = true
	end
	h.clock.advance(30)
	expect(h.closed, false, "encore ouverte à 30 s")
	h.clock.advance(SETTINGS.reconnectSeconds - 30 + 0.1)
	expect(h.closed, true, "fermée après 60 s")
	expect(h.serverTimers, 0, "aucun timer restant")
end)

print("Parties complètes")

test("partie à 4 joueurs : 28 dominos distribués, partie terminée", function()
	local config = RulesConfig.get("Martinique")
	config.playerCount = 4
	local h = startedHarness(14, 4, config)
	local state = assert(h.game.getState(), "état")
	for _, hand in state.hands do
		expect(#hand, 7, "main")
	end
	autoPlayAll(h)
	-- relance le tour courant pour que le premier joueur réagisse
	h.game.removePlayer(h.clients[1].userId)
	expect(h.game.addPlayer(h.clients[1], 1, "Joueur 1"), true, "reprise")
	runUntil(h, function()
		return #h.matchEnds == 1
	end)
	expect(h.game.getPhase(), "MatchEnd", "phase")
end)

test("après la fin de partie : retour en attente puis nouvelle partie", function()
	local h = startedHarness(15, 1)
	autoPlayAll(h)
	runUntil(h, function()
		return #h.matchEnds == 1
	end)
	local result = h.matchEnds[1]
	expect(lastView(h.clients[1]).matchResult ~= nil, true, "résultat envoyé")
	expect((assert(h.game.getState(), "état")).scores[result.winner], 3, "score du gagnant")
	h.clock.advance(SETTINGS.matchEndSeconds)
	expect(h.game.getPhase(), "Waiting", "retour en attente")
	expect(lastView(h.clients[1]).seats[2].status, "empty", "bots partis")
	expect(h.game.isJoinable(), true, "places libres")
	h.clock.advance(SETTINGS.botFillSeconds)
	expect(h.game.getPhase(), "Dealing", "nouvelle partie")
end)

print("Force de frappe")

test("force envoyée par le client : bornée, transmise à toute la table, invalide = défaut", function()
	local h = startedHarness(16, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local opening = lastView(cur).legalMoves[1]
	expect(
		h.game.handlePlay(cur.userId, { tileId = opening.tileId, side = opening.side, power = 7 }),
		true,
		"coup accepté"
	)
	for _, client in h.clients do
		expect(lastView(client).lastPower, 1, "force bornée, vue par tous")
	end

	local h2 = startedHarness(17, 3)
	local cur2 = assert(currentClient(h2), "joueur courant")
	local move2 = lastView(cur2).legalMoves[1]
	expect(
		h2.game.handlePlay(cur2.userId, { tileId = move2.tileId, side = move2.side, power = "fort" }),
		true,
		"une force invalide ne bloque pas le coup"
	)
	expect(lastView(cur2).lastPower, GameService.DEFAULT_POWER, "force par défaut")
end)

test("force des bots : toujours transmise, entre 0 et 1", function()
	local h = startedHarness(18, 1)
	local seen = 0
	for _ = 1, 60 do
		h.clock.advance(SETTINGS.turnSeconds + 0.1)
		local view = h.clients[1].last
		local state = h.game.getState()
		if view and state and view.lastAction and view.lastAction.kind == "play" then
			local power = assert(view.lastPower, "force transmise")
			assert(power >= 0 and power <= 1, "force bornée")
			seen += 1
		end
		if h.game.getPhase() ~= "Playing" then
			break
		end
	end
	assert(seen > 0, "aucun coup observé")
end)

test("un passage n'a pas de force", function()
	local h = startedHarness(19, 3)
	local cur = assert(currentClient(h), "joueur courant")
	local opening = lastView(cur).legalMoves[1]
	h.game.handlePlay(cur.userId, { tileId = opening.tileId, side = opening.side, power = 0.9 })
	-- fait jouer le serveur jusqu'à un passage
	for _ = 1, 200 do
		local last = lastView(h.clients[1]).lastAction
		if last and last.kind == "pass" then
			expect(lastView(h.clients[1]).lastPower, nil, "pas de force sur un passage")
			return
		end
		h.clock.advance(SETTINGS.turnSeconds + 0.1)
		if h.game.getPhase() ~= "Playing" then
			return -- manche finie sans passage : rien à vérifier
		end
	end
end)

print(`\n{passed} réussis, {failed} échoués`)

-- Simulation massive -------------------------------------------------------

local GARBAGE: { (h: Harness, client: FakeClient, view: ClientView) -> boolean } = {
	function(h, client)
		return h.game.handlePlay(client.userId, nil)
	end,
	function(h, client)
		return h.game.handlePlay(client.userId, "6|6")
	end,
	function(h, client)
		return h.game.handlePlay(client.userId, { tileId = "3", side = "left" })
	end,
	function(h, client)
		return h.game.handlePlay(client.userId, { tileId = 0 / 0, side = "right" })
	end,
	function(h, client)
		return h.game.handlePlay(client.userId, { tileId = 1.5, side = "left" })
	end,
	function(h, client)
		return h.game.handlePlay(client.userId, { tileId = -1, side = "left" })
	end,
	function(h, client, view)
		return h.game.handlePlay(client.userId, { tileId = view.yourHand[1].id, side = "middle" })
	end,
	function(h, client)
		return h.game.handlePass(client.userId, true)
	end,
	-- domino d'une autre main
	function(h, client)
		local state = assert(h.game.getState(), "état")
		local seat = h.game.getSeatOf(client.userId) :: number
		local otherSeat = seat % #state.hands + 1
		local tile = state.hands[otherSeat][1]
		if tile == nil then
			return false
		end
		return h.game.handlePlay(client.userId, { tileId = tile.id, side = "left" })
	end,
	-- passer alors qu'on peut jouer
	function(h, client, view)
		if view.legalMoves[1].kind ~= "play" then
			return false
		end
		return h.game.handlePass(client.userId, nil)
	end,
	-- domino de sa main qui ne se pose pas
	function(h, client, view)
		for _, tile in view.yourHand do
			local legal = false
			for _, move in view.legalMoves do
				legal = legal or move.tileId == tile.id
			end
			if not legal then
				return h.game.handlePlay(client.userId, { tileId = tile.id, side = "left" })
			end
		end
		return false
	end,
	-- un autre joueur essaie de jouer hors de son tour
	function(h, client)
		for _, other in h.clients do
			local otherView = other.last
			if other ~= client and not other.away and otherView and #otherView.yourHand > 0 then
				return h.game.handlePlay(other.userId, { tileId = otherView.yourHand[1].id, side = "left" })
			end
		end
		return false
	end,
}

-- Comportement d'un faux client (probabilités sur 1000).
local function addRandomClient(h: Harness, userId: number, anchor: boolean, rng: Rng)
	local client = join(h, userId)
	local slow = rng(1, 1000) <= 200
	local maxDelay = if slow then 12 else 3

	local function disconnect()
		if h.closed or client.away then
			return
		end
		local seat = h.game.getSeatOf(client.userId)
		local matchesBefore = #h.matchEnds
		h.game.removePlayer(client.userId)
		client.away = true
		stats.disconnects += 1
		local delay = rng(3, 90)
		h.clock.schedule(delay, function()
			if h.closed then
				return
			end
			local reserved = h.game.hasReservedSeat(client.userId)
			local ok = h.game.addPlayer(client, client.userId, client.name)
			if reserved then
				assert(ok, "reprise refusée")
				assert(delay < SETTINGS.reconnectSeconds, "reprise acceptée après 60 s")
				assert(h.game.getSeatOf(client.userId) == seat, "reprise sur un autre siège")
				stats.reclaims += 1
			else
				-- sans réservation avant 60 s, seule une fin de partie l'explique
				assert(delay >= SETTINGS.reconnectSeconds or #h.matchEnds > matchesBefore, "réservation perdue")
				if ok then
					stats.rejoinNew += 1
				else
					stats.expired += 1
				end
			end
			client.away = not ok
		end)
	end

	client.onView = function(view)
		if #view.legalMoves == 0 then
			return
		end
		local roll = rng(1, 1000)
		if roll <= 60 then
			return -- ne répond pas : le timeout jouera
		end
		if not anchor and roll <= 75 then
			h.clock.schedule(rng(1, 50) / 10, disconnect)
			return
		end
		local move = view.legalMoves[rng(1, #view.legalMoves)]
		local delay = 0.2 + rng(0, 1000) / 1000 * maxDelay
		h.clock.schedule(delay, function()
			if h.closed then
				return
			end
			if rng(1, 1000) <= 50 then
				local before = h.game.getState()
				local liveView = client.last
				if liveView and #liveView.legalMoves > 0 and not client.away then
					local attack = GARBAGE[rng(1, #GARBAGE)]
					assert(not attack(h, client, liveView), "requête invalide acceptée")
					assert(h.game.getState() == before, "état modifié par une requête invalide")
					stats.garbageRejected += 1
				end
			end
			if submit(h, client, move) then
				stats.accepted += 1
				if rng(1, 1000) <= 30 then
					assert(not submit(h, client, move), "double envoi accepté")
					stats.doubleRejected += 1
				end
			else
				stats.staleRejected += 1
			end
		end)
	end
end

local function simulateTable(seed: number, playerCount: number)
	local config = RulesConfig.get("Martinique")
	config.playerCount = playerCount
	local levels: { GameService.BotLevel } = { "easy", "normal", "tonton" }
	local h = newHarness(seed, config, levels[seed % #levels + 1])
	local rng = makeRng(seed * 7919 + 13)
	local humans = rng(1, playerCount)
	for userId = 1, humans do
		addRandomClient(h, userId, userId == 1, rng)
	end

	local steps = 0
	while #h.matchEnds < MATCHES_PER_TABLE do
		assert(not h.closed, "table fermée avant la fin")
		assert(h.clock.step(), "plus aucun évènement : table bloquée")
		steps += 1
		assert(steps < 200000, "partie sans fin")
	end

	-- tout le monde part : la table doit se fermer sans laisser de timer
	local matchesWithHumans = #h.matchEnds
	for _, client in h.clients do
		h.game.removePlayer(client.userId)
		client.away = true
	end
	while not h.closed do
		assert(h.clock.step(), "table jamais fermée")
	end
	assert(h.serverTimers == 0, `{h.serverTimers} timer(s) serveur oubliés`)

	stats.tables += 1
	stats.matches += matchesWithHumans
	stats.matchesBotsOnly += #h.matchEnds - matchesWithHumans
	if playerCount == 4 then
		stats.matches4 += matchesWithHumans
	end
	for _, result in h.matchEnds do
		stats.cochons += #result.cochons
	end
	for _, round in h.rounds do
		stats.rounds += 1
		if round.reason == "domino" then
			stats.roundsDomino += 1
		elseif round.winner then
			stats.roundsBlocked += 1
		else
			stats.roundsVoid += 1
		end
	end
end

print(`\nSimulation : {TOTAL_MATCHES} parties ({MATCHES_PER_TABLE} par table)`)
local started = os.clock()
local failures: { string } = {}
local tableCount = TOTAL_MATCHES // MATCHES_PER_TABLE
for seed = 1, tableCount do
	local playerCount = if seed % FOUR_PLAYER_SHARE == 0 then 4 else 3
	local ok, err = pcall(simulateTable, seed, playerCount)
	if not ok then
		table.insert(failures, `seed {seed} ({playerCount} joueurs) : {err}`)
	end
end
local elapsed = os.clock() - started

print(`  tables terminées      {stats.tables} / {tableCount}`)
print(`  parties               {stats.matches} (dont {stats.matches4} à 4 joueurs)`)
print(`  + finies par les bots  {stats.matchesBotsOnly} (après le départ des humains, pendant les 60 s)`)
print(
	`  manches               {stats.rounds} (domino {stats.roundsDomino}, bloquées gagnées {stats.roundsBlocked}, nulles {stats.roundsVoid})`
)
print(`  cochons               {stats.cochons}`)
print(`  vues vérifiées        {stats.views} (0 fuite de main)`)
print(`  coups clients acceptés {stats.accepted}`)
print(
	`  requêtes refusées     invalides {stats.garbageRejected}, doubles {stats.doubleRejected}, périmées {stats.staleRejected}`
)
print(`  timeouts (bot joue)   {stats.timeouts}`)
print(`  déconnexions          {stats.disconnects} (coups pour absents {stats.awayMoves})`)
print(
	`  reprises < 60 s       {stats.reclaims}, expirées {stats.expired}, revenus en nouvelle place {stats.rejoinNew}`
)
print(`  durée                 {string.format("%.1f", elapsed)} s`)
print(`  échecs                {#failures}`)
for index = 1, math.min(#failures, 5) do
	print(`    {failures[index]}`)
end

if failed > 0 or #failures > 0 then
	process.exit(1)
end
