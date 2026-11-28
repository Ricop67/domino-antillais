--!strict
-- Contrôleur client : reçoit GameState, prépare l'affichage, transforme les clics en requêtes.
-- Aucune règle du jeu ici : seuls les coups légaux envoyés par le serveur sont proposés.
-- Aucun require ni API Roblox : tout est injecté (Main.client.luau en jeu, tests/client.luau sous Lune).

-- Types recopiés de server/GameService (ClientView).
export type Side = "left" | "right"

export type Move = {
	kind: "play" | "pass",
	tileId: number?,
	side: Side?,
}

export type Tile = {
	id: number,
	a: number,
	b: number,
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

export type TablePhase = "Waiting" | "Dealing" | "Playing" | "RoundEnd" | "MatchEnd" | "Closed"

export type SeatStatus = "empty" | "human" | "bot" | "away"

export type SeatView = {
	status: SeatStatus,
	name: string,
	handCount: number,
	score: number,
	jewel: string?, -- bijou en or porté (visuel)
	userId: number?, -- humain : son avatar Roblox ; nil pour un bot
	finisher: string?, -- coup final choisi (visuel)
}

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
	turnEndsAt: number?,
	legalMoves: { Move },
	lastAction: HistoryEntry?,
	lastPower: number?, -- force de frappe du dernier domino posé (0 à 1)
	winsToMatch: number?, -- manches pour gagner la partie
	finisherVersion: string?, -- coup final : « long » ou « short » (choisi par le serveur)
	roundNumber: number,
	roundResult: RoundResult?,
	matchResult: MatchResult?,
}

-- Points d'accroche pour les sons et effets (voir Effects.luau).
export type Hooks = {
	onDeal: (roundNumber: number) -> (),
	onTurnStart: (seat: number, isMine: boolean) -> (),
	onTilePlaced: (seat: number, tileId: number, side: Side?, isMine: boolean) -> (),
	onPass: (seat: number, isMine: boolean) -> (),
	onBoude: () -> (),
	onInvalidTap: (tileId: number) -> (),
	onRoundEnd: (result: RoundResult, iWon: boolean) -> (),
	onMatchEnd: (result: MatchResult, iWon: boolean, iAmCochon: boolean) -> (),
}

export type HandTileModel = {
	id: number,
	a: number,
	b: number,
	playable: boolean,
	selected: boolean,
}

export type SeatPosition = "left" | "top" | "right"

export type OpponentModel = {
	seat: number,
	position: SeatPosition,
	name: string,
	status: SeatStatus,
	handCount: number,
	score: number,
	isCurrent: boolean,
	userId: number?, -- avatar à asseoir à sa place (nil : bot)
}

export type SideChoice = {
	tileId: number,
	leftEnd: number,
	rightEnd: number,
}

-- Écran de fin de partie.
export type MatchSummaryRow = {
	name: string,
	score: number, -- manches gagnées
	isMe: boolean,
	isWinner: boolean,
	isCochon: boolean,
}

export type MatchSummary = {
	title: string,
	capot: boolean,
	iWon: boolean,
	iAmCochon: boolean,
	rows: { MatchSummaryRow }, -- du meilleur score au plus faible
}

-- Tout ce que l'écran affiche, déjà calculé.
export type DisplayModel = {
	phase: TablePhase | "Connecting",
	mySeat: number,
	myScore: number,
	isMyTurn: boolean,
	isBoude: boolean,
	canPass: boolean,
	waitingForServer: boolean,
	hand: { HandTileModel },
	opponents: { OpponentModel },
	chain: { PlacedTile },
	chainAnchor: number,
	leftEnd: number?,
	rightEnd: number?,
	-- dernier domino posé (pour l'animation de pose)
	lastPlacedSide: Side?,
	lastPlacedTileId: number?,
	lastPlacedSeat: number?,
	lastPlacedPower: number?,
	lastPlacedJewel: string?, -- bijou au poignet de la main qui l'a posé
	sideChoice: SideChoice?,
	banner: string?,
	matchSummary: MatchSummary?, -- fin de partie uniquement
	roundNumber: number,
	-- coup final : mon dernier domino, et le poser me fait gagner la partie (jauge à l'écran)
	finisher: boolean,
	-- la partie s'est finie sur un coup final réussi : la table casse (animation chez tout le monde)
	tableBreak: boolean,
	breakSeat: number?, -- qui l'a cassée
	breakFinisher: string?, -- son coup final (FinisherCatalog) ; nil : celui par défaut
	breakLong: boolean, -- version longue (quelqu'un le voit pour la 1re fois), choisie par le serveur
}

export type PlayPayload = {
	tileId: number,
	side: Side,
	power: number, -- force de frappe (0 à 1), purement visuelle
}

export type Deps = {
	sendPlay: (payload: PlayPayload) -> (),
	sendPass: () -> (),
	-- Doit appeler callback plus tard ; renvoie une fonction d'annulation.
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	hooks: Hooks,
	onChanged: (model: DisplayModel) -> (),
	autoPassSeconds: number?,
	requestTimeoutSeconds: number?,
}

export type TapResult = "sent" | "choose" | "cancelled" | "invalid" | "ignored"

export type GameClient = {
	onGameState: (view: ClientView) -> (),
	-- power : force de frappe (appui long), voir GameClient.powerFromHold
	tapTile: (tileId: number, power: number?) -> TapResult,
	chooseSide: (side: Side) -> boolean,
	cancelChoice: () -> (),
	pressPass: () -> boolean,
	getModel: () -> DisplayModel,
	getStatusText: (serverNow: number) -> string,
}

local GameClient = {}

GameClient.AUTO_PASS_SECONDS = 1.5
-- Sans réponse du serveur dans ce délai, on peut renvoyer une requête.
GameClient.REQUEST_TIMEOUT_SECONDS = 2

-- Force de frappe selon la durée d'appui sur le domino : toucher vite = posé doux,
-- garder le doigt jusqu'à HOLD_FOR_FULL_POWER = gros claquement.
GameClient.HOLD_FOR_FULL_POWER = 0.8
GameClient.HOLD_MAX_POWER = 0.9 -- l'appui long ne casse jamais la table (réservé au coup final)
GameClient.BREAK_POWER = 0.95 -- = Finisher.BREAK_POWER (vérifié par les tests)
GameClient.TAP_POWER = 0.2
GameClient.QUICK_TAP_SECONDS = 0.12

function GameClient.powerFromHold(seconds: number): number
	if seconds ~= seconds or seconds <= GameClient.QUICK_TAP_SECONDS then
		return GameClient.TAP_POWER
	end
	local progress = (seconds - GameClient.QUICK_TAP_SECONDS)
		/ (GameClient.HOLD_FOR_FULL_POWER - GameClient.QUICK_TAP_SECONDS)
	if progress >= 1 then
		return GameClient.HOLD_MAX_POWER
	end
	local span = GameClient.HOLD_MAX_POWER - GameClient.TAP_POWER
	return math.clamp(GameClient.TAP_POWER + progress * span, GameClient.TAP_POWER, GameClient.HOLD_MAX_POWER)
end

-- Place des adversaires selon leur écart avec moi (sens du jeu : vers la droite).
local POSITIONS: { [number]: { SeatPosition } } = {
	[2] = { "top" },
	[3] = { "right", "left" },
	[4] = { "right", "top", "left" },
}

local function isMyTurn(view: ClientView): boolean
	return view.phase == "Playing" and view.currentSeat == view.yourSeat and #view.legalMoves > 0
end

local function hasPass(view: ClientView): boolean
	for _, move in view.legalMoves do
		if move.kind == "pass" then
			return true
		end
	end
	return false
end

local function movesFor(view: ClientView, tileId: number): { Move }
	local moves: { Move } = {}
	for _, move in view.legalMoves do
		if move.kind == "play" and move.tileId == tileId then
			table.insert(moves, move)
		end
	end
	return moves
end

local function nameOf(view: ClientView, seat: number): string
	local info = view.seats[seat]
	return if info then info.name else `Joueur {seat}`
end

-- Identifie la dernière action (aucune action ne se répète deux fois de suite).
local function actionKeyOf(view: ClientView): string
	local action = view.lastAction
	if action == nil then
		return `{view.roundNumber}:none`
	end
	return `{view.roundNumber}:{#view.chain}:{action.player}:{action.kind}:{action.tileId or 0}`
end

-- Identifie le tour en cours : change à chaque coup, manche ou phase.
local function turnKeyOf(view: ClientView): string
	if view.phase ~= "Playing" then
		return `{view.phase}:{view.roundNumber}`
	end
	return `Playing:{view.currentSeat}:{actionKeyOf(view)}`
end

local function summaryOf(view: ClientView): MatchSummary?
	local result = view.matchResult
	if view.phase ~= "MatchEnd" or result == nil then
		return nil
	end
	local mySeat = view.yourSeat
	local rows: { MatchSummaryRow } = {}
	for seat, info in view.seats do
		table.insert(rows, {
			name = if seat == mySeat then "Toi" else info.name,
			score = info.score,
			isMe = seat == mySeat,
			isWinner = seat == result.winner,
			isCochon = table.find(result.cochons, seat) ~= nil,
		})
	end
	table.sort(rows, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.isMe and not b.isMe
	end)
	local iWon = result.winner == mySeat
	return {
		title = if iWon then "Tu gagnes la partie !" else `{nameOf(view, result.winner)} gagne la partie !`,
		capot = result.capot,
		iWon = iWon,
		iAmCochon = table.find(result.cochons, mySeat) ~= nil,
		rows = rows,
	}
end

local function cochonNames(view: ClientView, result: MatchResult): string
	local names: { string } = {}
	for _, seat in result.cochons do
		table.insert(names, if seat == view.yourSeat then "toi" else nameOf(view, seat))
	end
	return table.concat(names, ", ")
end

local function bannerOf(view: ClientView): string?
	local mySeat = view.yourSeat
	if view.phase == "Waiting" then
		return "En attente de joueurs…"
	elseif view.phase == "Closed" then
		return "Table fermée"
	elseif view.phase == "RoundEnd" then
		local result = view.roundResult
		if result == nil then
			return nil
		end
		local winner = result.winner
		if winner == nil then
			return "Partie bloquée : manche nulle"
		end
		local who = if winner == mySeat then "Tu gagnes la manche" else `{nameOf(view, winner)} gagne la manche`
		local why = if result.reason == "domino" then "plus de dominos" else "partie bloquée, plus petit total"
		return `{who} ({why})`
	elseif view.phase == "MatchEnd" then
		local result = view.matchResult
		if result == nil then
			return nil
		end
		local text = if result.winner == mySeat
			then "Tu gagnes la partie !"
			else `{nameOf(view, result.winner)} gagne la partie !`
		if result.capot then
			text ..= " Capot !"
		end
		if #result.cochons == 1 then
			text ..= `\nCochon : {cochonNames(view, result)}`
		elseif #result.cochons > 1 then
			text ..= `\nCochons : {cochonNames(view, result)}`
		end
		return text
	end
	return nil
end

local function emptyModel(): DisplayModel
	return {
		phase = "Connecting",
		mySeat = 0,
		myScore = 0,
		isMyTurn = false,
		isBoude = false,
		canPass = false,
		waitingForServer = false,
		hand = {},
		opponents = {},
		chain = {},
		chainAnchor = 0,
		leftEnd = nil,
		rightEnd = nil,
		lastPlacedSide = nil,
		lastPlacedTileId = nil,
		lastPlacedSeat = nil,
		lastPlacedPower = nil,
		lastPlacedJewel = nil,
		sideChoice = nil,
		banner = "Connexion…",
		matchSummary = nil,
		roundNumber = 0,
		finisher = false,
		tableBreak = false,
		breakSeat = nil,
		breakFinisher = nil,
		breakLong = false,
	}
end

-- Main triée : jouables d'abord, puis du plus lourd au plus léger.
local function sortHand(hand: { HandTileModel })
	table.sort(hand, function(x, y)
		if x.playable ~= y.playable then
			return x.playable
		end
		local totalX, totalY = x.a + x.b, y.a + y.b
		if totalX ~= totalY then
			return totalX > totalY
		end
		local highX, highY = math.max(x.a, x.b), math.max(y.a, y.b)
		if highX ~= highY then
			return highX > highY
		end
		return x.id < y.id
	end)
end

function GameClient.new(deps: Deps): GameClient
	local hooks = deps.hooks
	local autoPassSeconds = deps.autoPassSeconds or GameClient.AUTO_PASS_SECONDS
	local requestTimeout = deps.requestTimeoutSeconds or GameClient.REQUEST_TIMEOUT_SECONDS

	local view: ClientView? = nil
	local turnKey = ""
	local actionKey = ""
	local waiting = false -- requête envoyée, en attente du serveur
	local sideChoice: number? = nil
	local pendingPower = GameClient.TAP_POWER -- force gardée pendant le choix du côté
	local cancelAutoPass: (() -> ())? = nil
	local cancelRequestTimer: (() -> ())? = nil

	local function buildModel(): DisplayModel
		local v = view
		if v == nil then
			return emptyModel()
		end
		local myTurn = isMyTurn(v)
		local active = myTurn and not waiting

		local hand: { HandTileModel } = {}
		for _, tile in v.yourHand do
			table.insert(hand, {
				id = tile.id,
				a = tile.a,
				b = tile.b,
				playable = active and #movesFor(v, tile.id) > 0,
				selected = sideChoice == tile.id,
			})
		end
		sortHand(hand)

		local opponents: { OpponentModel } = {}
		local positions = POSITIONS[v.playerCount] or {}
		for offset = 1, v.playerCount - 1 do
			local seat = (v.yourSeat - 1 + offset) % v.playerCount + 1
			local info = v.seats[seat]
			table.insert(opponents, {
				seat = seat,
				position = positions[offset] or "top",
				name = info.name,
				status = info.status,
				handCount = info.handCount,
				score = info.score,
				isCurrent = v.phase == "Playing" and v.currentSeat == seat,
				userId = info.userId,
			})
		end

		local choice: SideChoice? = nil
		if sideChoice and v.leftEnd and v.rightEnd then
			choice = { tileId = sideChoice, leftEnd = v.leftEnd, rightEnd = v.rightEnd }
		end

		local last = v.lastAction
		local me = v.seats[v.yourSeat]
		local myScore = if me then me.score else 0
		local target = v.winsToMatch
		local finisher = myTurn and #hand == 1 and hand[1].playable and target ~= nil and myScore == target - 1
		local result = v.matchResult
		local breakSeat = if v.phase == "MatchEnd"
				and result
				and last
				and last.kind == "play"
				and last.player == result.winner
				and (v.lastPower or 0) >= GameClient.BREAK_POWER
			then last.player
			else nil
		return {
			phase = v.phase,
			mySeat = v.yourSeat,
			myScore = if me then me.score else 0,
			isMyTurn = myTurn,
			isBoude = myTurn and hasPass(v),
			canPass = active and hasPass(v),
			waitingForServer = waiting,
			hand = hand,
			opponents = opponents,
			chain = v.chain,
			chainAnchor = v.chainAnchor,
			leftEnd = v.leftEnd,
			rightEnd = v.rightEnd,
			lastPlacedSide = if last and last.kind == "play" then last.side else nil,
			lastPlacedTileId = if last and last.kind == "play" then last.tileId else nil,
			lastPlacedSeat = if last and last.kind == "play" then last.player else nil,
			lastPlacedPower = if last and last.kind == "play" then v.lastPower else nil,
			lastPlacedJewel = if last
					and last.kind == "play"
					and v.seats[last.player]
				then v.seats[last.player].jewel
				else nil,
			sideChoice = choice,
			banner = bannerOf(v),
			matchSummary = summaryOf(v),
			roundNumber = v.roundNumber,
			finisher = finisher,
			tableBreak = breakSeat ~= nil,
			breakSeat = breakSeat,
			breakFinisher = if breakSeat and v.seats[breakSeat] then v.seats[breakSeat].finisher else nil,
			breakLong = breakSeat ~= nil and v.finisherVersion == "long",
		}
	end

	local function notify()
		deps.onChanged(buildModel())
	end

	local function stopAutoPass()
		local cancel = cancelAutoPass
		cancelAutoPass = nil
		if cancel then
			cancel()
		end
	end

	local function clearRequest()
		waiting = false
		local cancel = cancelRequestTimer
		cancelRequestTimer = nil
		if cancel then
			cancel()
		end
	end

	-- Une seule requête à la fois ; verrou levé par la vue suivante ou après le délai.
	local function sendMove(move: Move, power: number?)
		clearRequest()
		stopAutoPass()
		sideChoice = nil
		waiting = true
		cancelRequestTimer = deps.schedule(requestTimeout, function()
			cancelRequestTimer = nil
			waiting = false
			notify()
		end)
		if move.kind == "pass" then
			deps.sendPass()
		else
			deps.sendPlay({
				tileId = move.tileId :: number,
				side = move.side :: Side,
				power = math.clamp(power or GameClient.TAP_POWER, 0, 1),
			})
		end
		notify()
	end

	local client = {} :: GameClient

	function client.onGameState(newView: ClientView)
		local previous = view
		view = newView
		local mySeat = newView.yourSeat

		if
			newView.phase == "Dealing"
			and (previous == nil or previous.phase ~= "Dealing" or previous.roundNumber ~= newView.roundNumber)
		then
			hooks.onDeal(newView.roundNumber)
		end

		-- nouvelle action sur la table (pas au premier état reçu)
		local newActionKey = actionKeyOf(newView)
		if newActionKey ~= actionKey then
			actionKey = newActionKey
			local action = newView.lastAction
			if action and previous ~= nil then
				if action.kind == "play" then
					hooks.onTilePlaced(action.player, action.tileId :: number, action.side, action.player == mySeat)
				else
					hooks.onPass(action.player, action.player == mySeat)
				end
			end
		end

		-- nouveau tour : verrous levés, boudé détecté
		local newTurnKey = turnKeyOf(newView)
		if newTurnKey ~= turnKey then
			turnKey = newTurnKey
			clearRequest()
			stopAutoPass()
			sideChoice = nil
			local current = newView.currentSeat
			if newView.phase == "Playing" and current then
				hooks.onTurnStart(current, current == mySeat)
			end
			if isMyTurn(newView) and hasPass(newView) then
				hooks.onBoude()
				local key = newTurnKey
				cancelAutoPass = deps.schedule(autoPassSeconds, function()
					cancelAutoPass = nil
					local v = view
					if turnKey == key and not waiting and v and isMyTurn(v) and hasPass(v) then
						sendMove({ kind = "pass" })
					end
				end)
			end
		end

		if previous ~= nil and newView.phase ~= previous.phase then
			local roundResult = newView.roundResult
			local matchResult = newView.matchResult
			if (newView.phase == "RoundEnd" or newView.phase == "MatchEnd") and roundResult then
				hooks.onRoundEnd(roundResult, roundResult.winner == mySeat)
			end
			if newView.phase == "MatchEnd" and matchResult then
				hooks.onMatchEnd(
					matchResult,
					matchResult.winner == mySeat,
					table.find(matchResult.cochons, mySeat) ~= nil
				)
			end
		end

		notify()
	end

	function client.tapTile(tileId: number, power: number?): TapResult
		local v = view
		if v == nil or not isMyTurn(v) or waiting then
			return "ignored"
		end
		if sideChoice == tileId then
			sideChoice = nil
			notify()
			return "cancelled"
		end
		local moves = movesFor(v, tileId)
		if #moves == 0 then
			hooks.onInvalidTap(tileId)
			return "invalid"
		end
		-- deux côtés possibles : on demande, sauf si les deux bouts sont identiques
		if #moves == 1 or v.leftEnd == v.rightEnd then
			sendMove(moves[1], power)
			return "sent"
		end
		pendingPower = power or GameClient.TAP_POWER
		sideChoice = tileId
		notify()
		return "choose"
	end

	function client.chooseSide(side: Side): boolean
		local v = view
		local tileId = sideChoice
		if v == nil or tileId == nil or waiting or not isMyTurn(v) then
			return false
		end
		for _, move in movesFor(v, tileId) do
			if move.side == side then
				sendMove(move, pendingPower)
				return true
			end
		end
		return false
	end

	function client.cancelChoice()
		if sideChoice ~= nil then
			sideChoice = nil
			notify()
		end
	end

	function client.pressPass(): boolean
		local v = view
		if v == nil or waiting or not isMyTurn(v) or not hasPass(v) then
			return false
		end
		sendMove({ kind = "pass" })
		return true
	end

	function client.getModel(): DisplayModel
		return buildModel()
	end

	-- Texte du bandeau du haut, avec le compte à rebours (horloge serveur).
	function client.getStatusText(serverNow: number): string
		local v = view
		if v == nil then
			return "Connexion…"
		end
		if v.phase == "Waiting" then
			return "En attente de joueurs…"
		elseif v.phase == "Dealing" then
			return `Manche {v.roundNumber} : distribution…`
		elseif v.phase == "RoundEnd" then
			return "Fin de la manche"
		elseif v.phase == "MatchEnd" then
			return "Fin de la partie"
		elseif v.phase == "Closed" then
			return "Table fermée"
		end

		local endsAt = v.turnEndsAt
		local suffix = if endsAt then ` · {math.max(0, math.ceil(endsAt - serverNow))} s` else ""
		if isMyTurn(v) then
			if hasPass(v) then
				return "Boudé ! Tu passes…"
			end
			return `À toi de jouer{suffix}`
		end
		local current = v.currentSeat
		if current == nil then
			return ""
		end
		return `Tour de {nameOf(v, current)}{suffix}`
	end

	return client
end

return GameClient
