--!strict
-- Une table de jeu (3 ou 4 joueurs selon la config) : sièges, machine à états,
-- tours et timer, bots de remplacement, déconnexion et reprise, validation des requêtes.
-- Aucune API Roblox et aucun require : tout est injecté
-- (Main.server.luau en jeu, tests/simulate.luau sous Lune).

-- Types recopiés de RulesEngine et BotAI (require impossible sous Lune).
export type Tile = {
	id: number,
	a: number,
	b: number,
}

export type Side = "left" | "right"

export type Move = {
	kind: "play" | "pass",
	tileId: number?,
	side: Side?,
}

export type PlacedTile = {
	tileId: number,
	left: number,
	right: number,
}

export type HistoryEntry = {
	player: number,
	kind: "play" | "pass",
	tileId: number?,
	side: Side?,
	leftEnd: number?,
	rightEnd: number?,
}

export type RoundResult = {
	reason: "domino" | "blocked",
	winner: number?,
	pipTotals: { number },
}

export type MatchResult = {
	winner: number,
	cochons: { number },
	capot: boolean,
}

export type Config = {
	name: string,
	maxPip: number,
	playerCount: number,
	handSize: number,
	openingRule: "highestDouble",
	noDoubleFallback: "heaviestTile",
	mustPlayOpeningTile: boolean,
	nextRoundStarter: "previousWinner" | "openingRule",
	voidRoundStarter: "openingRule" | "samePlayer",
	blockRule: "lowestPipsWins" | "void",
	blockTieRule: "void",
	winsToMatch: number,
	cochonMaxScore: number,
	capotEnabled: boolean,
	teamsEnabled: boolean,
}

export type TableState = {
	config: Config,
	deck: { Tile },
	phase: "Playing" | "RoundEnd" | "MatchEnd",
	roundNumber: number,
	hands: { { Tile } },
	chain: { PlacedTile },
	leftEnd: number?,
	rightEnd: number?,
	starter: number,
	currentPlayer: number,
	openingTileId: number?,
	consecutivePasses: number,
	history: { HistoryEntry },
	scores: { number },
	roundResult: RoundResult?,
	matchResult: MatchResult?,
}

export type Rng = (min: number, max: number) -> number

export type BotLevel = "easy" | "normal" | "tonton"

export type BotView = {
	seat: number,
	playerCount: number,
	maxPip: number,
	hand: { Tile },
	legalMoves: { Move },
	leftEnd: number?,
	rightEnd: number?,
	chain: { PlacedTile },
	history: { HistoryEntry },
	handCounts: { number },
}

export type RulesEngineApi = {
	newMatch: (config: Config, deck: { Tile }, rng: Rng) -> TableState,
	nextRound: (state: TableState, rng: Rng) -> TableState,
	getLegalMoves: (state: TableState) -> { Move },
	isLegalMove: (state: TableState, move: Move) -> boolean,
	applyMove: (state: TableState, move: Move) -> TableState,
}

export type BotApi = {
	chooseMove: (view: BotView, level: BotLevel, rng: Rng) -> Move,
}

-- Phase de la table (différente de la phase du moteur).
export type TablePhase = "Waiting" | "Dealing" | "Playing" | "RoundEnd" | "MatchEnd" | "Closed"

-- Réglages de rythme (pas des règles du jeu, celles-ci sont dans RulesConfig).
export type Settings = {
	turnSeconds: number,
	botFillSeconds: number,
	reconnectSeconds: number,
	botMinDelay: number,
	botMaxDelay: number,
	dealSeconds: number,
	roundEndSeconds: number,
	matchEndSeconds: number,
	maxRequestsPerSecond: number,
}

-- "away" : joueur déconnecté, un bot joue pour lui en attendant sa reprise.
export type SeatStatus = "empty" | "human" | "bot" | "away"

export type SeatView = {
	status: SeatStatus,
	name: string,
	handCount: number,
	score: number,
	jewel: string?, -- bijou en or porté (public, purement visuel)
	userId: number?, -- humain : pour afficher son avatar Roblox (public) ; nil pour un bot
	finisher: string?, -- coup final choisi (public, purement visuel) ; nil pour un bot
}

-- Ce qu'un client reçoit : SA main uniquement, le reste est public.
export type ClientView = {
	tableId: string,
	phase: TablePhase,
	playerCount: number,
	yourSeat: number,
	seats: { SeatView },
	yourHand: { Tile },
	chain: { PlacedTile },
	chainAnchor: number, -- index du domino d'ouverture dans chain (0 si vide)
	leftEnd: number?,
	rightEnd: number?,
	currentSeat: number?,
	turnEndsAt: number?, -- horloge serveur (workspace:GetServerTimeNow côté client)
	legalMoves: { Move }, -- vide si ce n'est pas ton tour
	lastAction: HistoryEntry?,
	lastPower: number?, -- force de frappe du dernier domino posé (0 à 1), purement visuelle
	winsToMatch: number, -- manches pour gagner la partie (coup final côté client)
	-- coup final joué (table cassée) : "long" si quelqu'un à la table le voit pour la 1re fois, sinon "short"
	finisherVersion: string?,
	roundNumber: number,
	roundResult: RoundResult?,
	matchResult: MatchResult?,
}

-- Objet Player de Roblox (table quelconque sous Lune).
export type PlayerHandle = any

export type Deps = {
	tableId: string,
	config: Config,
	deck: { Tile },
	rulesEngine: RulesEngineApi,
	botAI: BotApi,
	botLevel: BotLevel,
	rng: Rng,
	now: () -> number,
	-- Doit appeler callback plus tard (jamais immédiatement) ; renvoie une fonction d'annulation.
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	send: (player: PlayerHandle, view: ClientView) -> (),
	settings: Settings?,
	-- siège -> userId des humains encore assis (pour les stats)
	-- scores = manches gagnées par siège
	onMatchEnd: ((result: MatchResult, seatUserIds: { [number]: number }, scores: { number }) -> ())?,
	onClosed: (() -> ())?,
	-- false pour une table privée : pas de bots automatiques, le créateur lance la partie (startNow)
	autoFill: boolean?,
	-- bijou porté par un humain (userId), validé par DataService ; purement visuel
	getJewel: ((userId: number) -> string?)?,
	-- coup final choisi par un humain, validé par DataService ; purement visuel
	getFinisher: ((userId: number) -> string?)?,
	-- coup final joué : version (« long » / « short ») et durée de sa cinématique, selon qui le voit déjà
	-- (viewers = humains de la table) ; la fin de partie attend la fin de la cinématique
	finisherPlan: ((finisherId: string?, viewers: { number }) -> (string, number))?,
}

-- Regard d'un joueur (tête qui tourne), en degrés, à renvoyer aux autres joueurs de la table.
export type LookUpdate = { seat: number, yaw: number, pitch: number }

export type GameTable = {
	addPlayer: (player: PlayerHandle, userId: number, name: string) -> boolean,
	-- permanent = départ volontaire : un bot prend la place sans la réserver
	removePlayer: (userId: number, permanent: boolean?) -> (),
	-- lance la partie tout de suite, places vides complétées par des bots (en attente uniquement)
	startNow: () -> boolean,
	hasReservedSeat: (userId: number) -> boolean,
	isJoinable: () -> boolean,
	-- payload vient du client : non fiable
	handlePlay: (userId: number, payload: any) -> boolean,
	handlePass: (userId: number, payload: any) -> boolean,
	getPhase: () -> TablePhase,
	getSeatOf: (userId: number) -> number?,
	-- chaque humain connecté et son siège (ex. diffuser une bulle de tchatche à la table)
	forEachHuman: (callback: (player: PlayerHandle, seat: number) -> ()) -> (),
	-- serveur et tests uniquement : contient toutes les mains
	getState: () -> TableState?,
	-- regard envoyé par un client (non fiable) : validé, borné, limité ; nil si refusé
	handleLook: (userId: number, payload: any) -> LookUpdate?,
	-- STUDIO UNIQUEMENT (Main.server ne le branche que si RunService:IsStudio()) :
	-- donne au joueur un seul domino jouable et le score qui fait gagner la partie, et lui passe la main
	debugFinisher: (userId: number) -> boolean,
	close: () -> (),
}

type Seat = {
	occupant: "empty" | "human" | "bot",
	player: PlayerHandle?,
	userId: number?,
	name: string,
	connected: boolean,
}

local GameService = {}

GameService.DEFAULT_SETTINGS = table.freeze({
	turnSeconds = 15,
	botFillSeconds = 10,
	reconnectSeconds = 60,
	botMinDelay = 0.8,
	botMaxDelay = 1.6,
	dealSeconds = 1.5,
	roundEndSeconds = 4,
	matchEndSeconds = 8, -- écran de fin ; + la durée de la cinématique quand la table casse
	maxRequestsPerSecond = 5,
} :: Settings)

local function emptySeat(): Seat
	return { occupant = "empty", player = nil, userId = nil, name = "", connected = false }
end

-- Force de frappe : purement visuelle (animation, son, secousse), jamais utilisée par les règles.
GameService.DEFAULT_POWER = 0.5
GameService.BOT_MAX_POWER = 0.9
GameService.LOOK_MAX_PER_SECOND = 8
GameService.LOOK_YAW_LIMIT = 105 -- degrés, comme la caméra (CameraOrbit.MAX_YAW)
GameService.LOOK_PITCH_LIMIT = 40
GameService.BREAK_POWER = 0.95 -- = GameClient.BREAK_POWER : coup final réussi, la table casse

local function clampPower(value: any): number
	if typeof(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return GameService.DEFAULT_POWER
	end
	return math.clamp(value, 0, 1)
end

-- Force choisie pour un bot : plus fort sur un double et sur son dernier domino.
local function botPower(hand: { Tile }, move: Move): number
	local power = 0.35
	for _, tile in hand do
		if tile.id == move.tileId and tile.a == tile.b then
			power += 0.3
		end
	end
	if #hand == 1 then
		power += 0.35
	end
	-- jamais la casse de table : elle est réservée au coup final réussi d'un humain
	return math.clamp(power, 0, GameService.BOT_MAX_POWER)
end

-- Valide { tileId, side, power? } envoyé par un client. Renvoie nil si mal formé.
-- Une force invalide ne bloque pas le coup : elle est remplacée par la force par défaut.
local function parsePlay(payload: any, deckSize: number): (number?, Side?, number)
	if typeof(payload) ~= "table" then
		return nil, nil, GameService.DEFAULT_POWER
	end
	local tileId = rawget(payload, "tileId")
	local side = rawget(payload, "side")
	local power = clampPower(rawget(payload, "power"))
	if typeof(tileId) ~= "number" or tileId ~= tileId or tileId % 1 ~= 0 then
		return nil, nil, power -- pas un entier (NaN et infini compris)
	end
	if tileId < 1 or tileId > deckSize then
		return nil, nil, power
	end
	if side ~= "left" and side ~= "right" then
		return nil, nil, power
	end
	return tileId, side, power
end

local function copyMove(move: Move): Move
	return { kind = move.kind, tileId = move.tileId, side = move.side }
end

-- Index du domino d'ouverture : 1 + nombre de dominos posés à gauche après lui.
local function chainAnchorOf(state: TableState): number
	if #state.chain == 0 then
		return 0
	end
	local anchor = 1
	local first = true
	for _, entry in state.history do
		if entry.kind == "play" then
			if not first and entry.side == "left" then
				anchor += 1
			end
			first = false
		end
	end
	return anchor
end

function GameService.new(deps: Deps): GameTable
	local settings: Settings = deps.settings or GameService.DEFAULT_SETTINGS
	local engine = deps.rulesEngine
	local playerCount = deps.config.playerCount

	local phase: TablePhase = "Waiting"
	local state: TableState? = nil
	local lastPower: number? = nil
	local finisherVersion: string? = nil
	local turnEndsAt: number? = nil
	local seats: { Seat } = {}
	for i = 1, playerCount do
		seats[i] = emptySeat()
	end
	local timers: { [string]: () -> () } = {}
	local requestLog: { [number]: { number } } = {}
	local lookLog: { [number]: { number } } = {}
	local botCounter = 0

	-- Timers nommés : en relancer un annule le précédent.
	local function clearTimer(key: string)
		local cancel = timers[key]
		if cancel then
			timers[key] = nil
			cancel()
		end
	end

	local function setTimer(key: string, seconds: number, callback: () -> ())
		clearTimer(key)
		local cancel: () -> ()
		cancel = deps.schedule(seconds, function()
			-- libère la clé avant d'agir : on n'annule jamais le timer en cours
			if timers[key] == cancel then
				timers[key] = nil
			end
			callback()
		end)
		timers[key] = cancel
	end

	local function seatOf(userId: number): number?
		for index, seat in seats do
			if seat.occupant == "human" and seat.userId == userId then
				return index
			end
		end
		return nil
	end

	local function isHumanControlled(index: number): boolean
		local seat = seats[index]
		return seat.occupant == "human" and seat.connected
	end

	local function countHumans(): number
		local count = 0
		for _, seat in seats do
			if seat.occupant == "human" then
				count += 1
			end
		end
		return count
	end

	local function newBotName(): string
		botCounter += 1
		return `Bot {botCounter}`
	end

	local function makeBot(index: number)
		seats[index] = { occupant = "bot", player = nil, userId = nil, name = newBotName(), connected = true }
	end

	local function buildView(index: number): ClientView
		local s = state
		local seatViews: { SeatView } = {}
		for i, seat in seats do
			local status: SeatStatus = seat.occupant
			if seat.occupant == "human" and not seat.connected then
				status = "away"
			end
			table.insert(seatViews, {
				status = status,
				name = seat.name,
				handCount = if s then #s.hands[i] else 0,
				score = if s then s.scores[i] else 0,
				userId = if seat.occupant == "human" then seat.userId else nil,
				finisher = if seat.occupant == "human"
						and seat.userId
						and deps.getFinisher
					then deps.getFinisher(seat.userId)
					else nil,
				jewel = if seat.occupant == "human"
						and seat.userId
						and deps.getJewel
					then deps.getJewel(seat.userId)
					else nil,
			})
		end

		local yourHand: { Tile } = {}
		local chain: { PlacedTile } = {}
		local legalMoves: { Move } = {}
		local lastAction: HistoryEntry? = nil
		if s then
			for _, tile in s.hands[index] do
				table.insert(yourHand, { id = tile.id, a = tile.a, b = tile.b })
			end
			for _, placed in s.chain do
				table.insert(chain, { tileId = placed.tileId, left = placed.left, right = placed.right })
			end
			if phase == "Playing" and s.currentPlayer == index and isHumanControlled(index) then
				for _, move in engine.getLegalMoves(s) do
					table.insert(legalMoves, copyMove(move))
				end
			end
			local last = s.history[#s.history]
			if last then
				lastAction = table.clone(last)
			end
		end

		return {
			tableId = deps.tableId,
			phase = phase,
			playerCount = playerCount,
			yourSeat = index,
			seats = seatViews,
			yourHand = yourHand,
			chain = chain,
			chainAnchor = if s then chainAnchorOf(s) else 0,
			leftEnd = if s then s.leftEnd else nil,
			rightEnd = if s then s.rightEnd else nil,
			currentSeat = if s and phase == "Playing" then s.currentPlayer else nil,
			turnEndsAt = turnEndsAt,
			legalMoves = legalMoves,
			lastAction = lastAction,
			lastPower = if lastAction and lastAction.kind == "play" then lastPower else nil,
			winsToMatch = deps.config.winsToMatch,
			finisherVersion = if phase == "MatchEnd" then finisherVersion else nil,
			roundNumber = if s then s.roundNumber else 0,
			roundResult = if s and s.roundResult then table.clone(s.roundResult) else nil,
			matchResult = if s and s.matchResult then table.clone(s.matchResult) else nil,
		}
	end

	-- Chaque humain connecté reçoit sa propre vue.
	local function broadcast()
		for index, seat in seats do
			if isHumanControlled(index) and seat.player ~= nil then
				deps.send(seat.player, buildView(index))
			end
		end
	end

	local function botDelay(): number
		local t = deps.rng(0, 1000) / 1000
		return settings.botMinDelay + t * (settings.botMaxDelay - settings.botMinDelay)
	end

	-- Plafond de requêtes par joueur sur une fenêtre glissante d'une seconde.
	local function allowRequest(userId: number): boolean
		local now = deps.now()
		local recent: { number } = {}
		for _, t in requestLog[userId] or {} do
			if now - t < 1 then
				table.insert(recent, t)
			end
		end
		local allowed = #recent < settings.maxRequestsPerSecond
		if allowed then
			table.insert(recent, now)
		end
		requestLog[userId] = recent
		return allowed
	end

	local close: () -> ()
	local performMove: (move: Move, power: number?) -> ()
	local beginTurn: () -> ()

	-- Coup joué par le serveur : bot, joueur absent ou timeout.
	local function playForSeat(index: number)
		local s = state
		if phase ~= "Playing" or s == nil or s.currentPlayer ~= index then
			return
		end
		local handCounts: { number } = {}
		for i, hand in s.hands do
			handCounts[i] = #hand
		end
		local view: BotView = {
			seat = index,
			playerCount = playerCount,
			maxPip = deps.config.maxPip,
			hand = table.clone(s.hands[index]),
			legalMoves = engine.getLegalMoves(s),
			leftEnd = s.leftEnd,
			rightEnd = s.rightEnd,
			chain = table.clone(s.chain),
			history = table.clone(s.history),
			handCounts = handCounts,
		}
		local move = deps.botAI.chooseMove(view, deps.botLevel, deps.rng)
		if not engine.isLegalMove(s, move) then
			move = view.legalMoves[1]
		end
		performMove(move, botPower(view.hand, move))
	end

	beginTurn = function()
		local s = state :: TableState
		local index = s.currentPlayer
		local delay: number
		if isHumanControlled(index) then
			delay = settings.turnSeconds
			turnEndsAt = deps.now() + delay
		else
			delay = botDelay()
			turnEndsAt = nil
		end
		setTimer("turn", delay, function()
			-- ignore un timer devenu obsolète
			if state == s then
				playForSeat(index)
			end
		end)
		broadcast()
	end

	local function enterDealing(newState: TableState)
		clearTimer("turn")
		state = newState
		phase = "Dealing"
		turnEndsAt = nil
		broadcast()
		setTimer("phase", settings.dealSeconds, function()
			phase = "Playing"
			beginTurn()
		end)
	end

	local function startMatch()
		clearTimer("fill")
		for index, seat in seats do
			if seat.occupant == "empty" then
				makeBot(index)
			end
		end
		enterDealing(engine.newMatch(deps.config, deps.deck, deps.rng))
	end

	local function updateWaiting()
		if phase ~= "Waiting" then
			return
		end
		local humans = countHumans()
		if humans == 0 then
			close()
		elseif humans == playerCount then
			startMatch()
		else
			if deps.autoFill ~= false and timers.fill == nil then
				setTimer("fill", settings.botFillSeconds, startMatch)
			end
			broadcast()
		end
	end

	-- Fin de partie : bots et absents libèrent leur place, retour en attente.
	local function finishMatch()
		for index, seat in seats do
			if seat.occupant == "bot" or (seat.occupant == "human" and not seat.connected) then
				clearTimer(`reconnect{index}`)
				seats[index] = emptySeat()
			end
		end
		state = nil
		turnEndsAt = nil
		phase = "Waiting"
		updateWaiting()
	end

	local function seatUserIds(): { [number]: number }
		local ids: { [number]: number } = {}
		for index, seat in seats do
			if seat.occupant == "human" and seat.userId then
				ids[index] = seat.userId
			end
		end
		return ids
	end

	performMove = function(move: Move, power: number?)
		local mover = (state :: TableState).currentPlayer
		local newState = engine.applyMove(state :: TableState, move)
		state = newState
		lastPower = if move.kind == "play" then power or GameService.DEFAULT_POWER else nil
		clearTimer("turn")
		turnEndsAt = nil

		if newState.phase == "Playing" then
			beginTurn()
		elseif newState.phase == "RoundEnd" then
			phase = "RoundEnd"
			broadcast()
			setTimer("phase", settings.roundEndSeconds, function()
				enterDealing(engine.nextRound(state :: TableState, deps.rng))
			end)
		else
			phase = "MatchEnd"
			-- coup final réussi par le gagnant : sa cinématique se joue, la fin de partie l'attend
			local extra = 0
			finisherVersion = nil
			local result = newState.matchResult
			local winnerSeat = seats[mover]
			if
				move.kind == "play"
				and (lastPower or 0) >= GameService.BREAK_POWER
				and result
				and result.winner == mover
				and winnerSeat.occupant == "human"
				and winnerSeat.userId
			then
				local viewers: { number } = {}
				for _, seat in seats do
					if seat.occupant == "human" and seat.connected and seat.userId then
						table.insert(viewers, seat.userId)
					end
				end
				local finisherId = if deps.getFinisher then deps.getFinisher(winnerSeat.userId) else nil
				local plan = deps.finisherPlan
				if plan then
					local version, seconds = plan(finisherId, viewers)
					finisherVersion = version
					extra = seconds
				else
					finisherVersion = "short"
				end
			end
			broadcast()
			local onMatchEnd = deps.onMatchEnd
			if onMatchEnd and newState.matchResult then
				onMatchEnd(newState.matchResult, seatUserIds(), table.clone(newState.scores))
			end
			setTimer("phase", settings.matchEndSeconds + extra, finishMatch)
		end
	end

	close = function()
		if phase == "Closed" then
			return
		end
		phase = "Closed"
		for key in timers do
			clearTimer(key)
		end
		state = nil
		turnEndsAt = nil
		local onClosed = deps.onClosed
		if onClosed then
			onClosed()
		end
	end

	local gameTable: GameTable = {} :: any

	function gameTable.addPlayer(player: PlayerHandle, userId: number, name: string): boolean
		if phase == "Closed" then
			return false
		end

		local index = seatOf(userId)
		if index then
			local seat = seats[index]
			if seat.connected then
				return true
			end
			-- reprise de la place : on lui renvoie sa main
			seat.player = player
			seat.name = name
			seat.connected = true
			clearTimer(`reconnect{index}`)
			if phase == "Playing" and state and state.currentPlayer == index then
				beginTurn()
			else
				broadcast()
			end
			return true
		end

		if phase ~= "Waiting" then
			return false
		end
		for i, seat in seats do
			if seat.occupant == "empty" then
				seats[i] = { occupant = "human", player = player, userId = userId, name = name, connected = true }
				updateWaiting()
				return true
			end
		end
		return false
	end

	function gameTable.removePlayer(userId: number, permanent: boolean?)
		local index = seatOf(userId)
		if index == nil then
			return
		end
		requestLog[userId] = nil
		local seat = seats[index]

		if phase == "Waiting" then
			seats[index] = emptySeat()
			updateWaiting()
			return
		end
		if permanent then
			-- départ volontaire : la place devient un bot tout de suite
			clearTimer(`reconnect{index}`)
			makeBot(index)
			if countHumans() == 0 then
				close()
			elseif phase == "Playing" and state and state.currentPlayer == index then
				beginTurn()
			else
				broadcast()
			end
			return
		end
		if not seat.connected then
			return
		end

		-- un bot joue à sa place ; la place lui reste réservée un moment
		seat.connected = false
		seat.player = nil
		setTimer(`reconnect{index}`, settings.reconnectSeconds, function()
			makeBot(index)
			if countHumans() == 0 then
				close()
			else
				broadcast()
			end
		end)

		if phase == "Playing" and state and state.currentPlayer == index then
			beginTurn()
		else
			broadcast()
		end
	end

	function gameTable.hasReservedSeat(userId: number): boolean
		local index = seatOf(userId)
		return index ~= nil and not seats[index].connected
	end

	function gameTable.isJoinable(): boolean
		if phase ~= "Waiting" then
			return false
		end
		for _, seat in seats do
			if seat.occupant == "empty" then
				return true
			end
		end
		return false
	end

	-- Joueur autorisé : assis, connecté, et c'est son tour.
	local function currentHumanSeat(userId: number): number?
		local index = seatOf(userId)
		local s = state
		if index == nil or s == nil or phase ~= "Playing" then
			return nil
		end
		if not isHumanControlled(index) or s.currentPlayer ~= index then
			return nil
		end
		return index
	end

	function gameTable.handlePlay(userId: number, payload: any): boolean
		if not allowRequest(userId) then
			return false
		end
		local tileId, side, power = parsePlay(payload, #deps.deck)
		if tileId == nil or currentHumanSeat(userId) == nil then
			return false
		end
		-- coup reconstruit : rien du payload client n'atteint le moteur directement
		local move: Move = { kind = "play", tileId = tileId, side = side }
		if not engine.isLegalMove(state :: TableState, move) then
			return false
		end
		performMove(move, power)
		return true
	end

	function gameTable.handleLook(userId: number, payload: any): LookUpdate?
		local seat = seatOf(userId)
		if seat == nil or typeof(payload) ~= "table" then
			return nil
		end
		local yaw, pitch = rawget(payload, "yaw"), rawget(payload, "pitch")
		local function finite(value: any): boolean
			return typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
		end
		if not finite(yaw) or not finite(pitch) then
			return nil
		end
		local now = deps.now()
		local recent: { number } = {}
		for _, t in lookLog[userId] or {} do
			if now - t < 1 then
				table.insert(recent, t)
			end
		end
		if #recent >= GameService.LOOK_MAX_PER_SECOND then
			lookLog[userId] = recent
			return nil
		end
		table.insert(recent, now)
		lookLog[userId] = recent
		return {
			seat = seat,
			yaw = math.round(math.clamp(yaw, -GameService.LOOK_YAW_LIMIT, GameService.LOOK_YAW_LIMIT)),
			pitch = math.round(math.clamp(pitch, -GameService.LOOK_PITCH_LIMIT, GameService.LOOK_PITCH_LIMIT)),
		}
	end

	function gameTable.handlePass(userId: number, payload: any): boolean
		if not allowRequest(userId) then
			return false
		end
		if payload ~= nil or currentHumanSeat(userId) == nil then
			return false
		end
		local move: Move = { kind = "pass" }
		if not engine.isLegalMove(state :: TableState, move) then
			return false
		end
		performMove(move)
		return true
	end

	function gameTable.getPhase(): TablePhase
		return phase
	end

	function gameTable.forEachHuman(callback: (player: PlayerHandle, seat: number) -> ())
		for index, seat in seats do
			if isHumanControlled(index) and seat.player ~= nil then
				callback(seat.player, index)
			end
		end
	end

	function gameTable.getSeatOf(userId: number): number?
		return seatOf(userId)
	end

	function gameTable.getState(): TableState?
		return state
	end

	function gameTable.debugFinisher(userId: number): boolean
		local index = seatOf(userId)
		local s = state
		if index == nil or s == nil or phase ~= "Playing" or not isHumanControlled(index) then
			return false
		end
		local leftEnd, rightEnd = s.leftEnd, s.rightEnd
		if leftEnd == nil or rightEnd == nil then
			return false -- attendre le premier domino (règles d'ouverture)
		end
		local function fits(tile: Tile): boolean
			return tile.a == leftEnd or tile.b == leftEnd or tile.a == rightEnd or tile.b == rightEnd
		end
		-- un domino de sa main qui va, sinon un des dominos jamais distribués
		local chosen: Tile? = nil
		for _, tile in s.hands[index] do
			if fits(tile) then
				chosen = tile
				break
			end
		end
		if chosen == nil then
			local used: { [number]: boolean } = {}
			for _, hand in s.hands do
				for _, tile in hand do
					used[tile.id] = true
				end
			end
			for _, placed in s.chain do
				used[placed.tileId] = true
			end
			for _, tile in deps.deck do
				if not used[tile.id] and fits(tile) then
					chosen = tile
					break
				end
			end
		end
		if chosen == nil then
			return false
		end
		local hands = table.clone(s.hands)
		hands[index] = { { id = chosen.id, a = chosen.a, b = chosen.b } }
		local scores = table.clone(s.scores)
		scores[index] = math.max(0, deps.config.winsToMatch - 1)
		local newState = table.clone(s)
		newState.hands = hands
		newState.scores = scores
		newState.currentPlayer = index
		newState.consecutivePasses = 0
		state = newState
		lastPower = nil
		clearTimer("turn")
		beginTurn()
		return true
	end

	function gameTable.startNow(): boolean
		if phase ~= "Waiting" or countHumans() == 0 then
			return false
		end
		startMatch()
		return true
	end

	gameTable.close = close

	return gameTable
end

return GameService
