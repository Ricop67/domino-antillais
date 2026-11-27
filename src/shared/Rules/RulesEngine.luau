--!strict
-- Moteur de règles. Module pur : aucun require, aucune API Roblox.
-- La config, le jeu de dominos et le hasard sont passés en paramètre.

-- Types recopiés de TileDefs et RulesConfig (require interdit ici).
export type Tile = {
	id: number,
	a: number,
	b: number,
}

export type Hand = { Tile }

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

export type Side = "left" | "right"

export type Move = {
	kind: "play" | "pass",
	tileId: number?, -- requis si kind == "play"
	side: Side?, -- requis si kind == "play"
}

-- Domino posé, orienté de gauche à droite.
export type PlacedTile = {
	tileId: number,
	left: number,
	right: number,
}

-- Information publique : sert aux bots à compter et à déduire les boudés.
export type HistoryEntry = {
	player: number,
	kind: "play" | "pass",
	tileId: number?,
	side: Side?,
	leftEnd: number?, -- bouts de la chaîne AVANT le coup
	rightEnd: number?,
}

export type RoundResult = {
	reason: "domino" | "blocked",
	winner: number?, -- nil = manche nulle
	pipTotals: { number },
}

export type MatchResult = {
	winner: number,
	cochons: { number },
	capot: boolean, -- aucun autre joueur n'a gagné de manche (si capotEnabled)
}

export type Phase = "Playing" | "RoundEnd" | "MatchEnd"

-- Contient toutes les mains : ne JAMAIS répliquer cet état aux clients.
export type TableState = {
	config: Config,
	deck: { Tile },
	phase: Phase,
	roundNumber: number,
	hands: { Hand },
	chain: { PlacedTile },
	leftEnd: number?,
	rightEnd: number?,
	starter: number,
	currentPlayer: number,
	openingTileId: number?, -- domino imposé au premier coup
	consecutivePasses: number,
	history: { HistoryEntry },
	scores: { number },
	roundResult: RoundResult?,
	matchResult: MatchResult?,
}

export type Rng = (min: number, max: number) -> number

local RulesEngine = {}

local function validate(config: Config, deck: { Tile })
	assert(config.playerCount >= 2, "Il faut au moins 2 joueurs")
	assert(config.playerCount * config.handSize <= #deck, "Pas assez de dominos pour distribuer")
	assert(config.winsToMatch >= 1, "winsToMatch doit être positif")
	assert(not config.teamsEnabled, "Mode équipes non implémenté")
end

-- Mélange de Fisher-Yates sur une copie, puis distribution.
function RulesEngine.deal(config: Config, deck: { Tile }, rng: Rng): { Hand }
	local shuffled = table.clone(deck)
	for i = #shuffled, 2, -1 do
		local j = rng(1, i)
		shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
	end

	local hands: { Hand } = {}
	local nextIndex = 1
	for player = 1, config.playerCount do
		local hand: Hand = {}
		for _ = 1, config.handSize do
			table.insert(hand, shuffled[nextIndex])
			nextIndex += 1
		end
		hands[player] = hand
	end
	return hands
end

-- Ordre de force pour l'ouverture : total, puis plus grand côté.
local function isHeavier(tile: Tile, other: Tile): boolean
	local total, otherTotal = tile.a + tile.b, other.a + other.b
	if total ~= otherTotal then
		return total > otherTotal
	end
	return math.max(tile.a, tile.b) > math.max(other.a, other.b)
end

-- Joueur et domino d'ouverture : plus haut double, sinon domino le plus lourd.
function RulesEngine.findOpening(hands: { Hand }): (number, Tile)
	local bestPlayer = 0
	local bestTile: Tile? = nil
	local bestIsDouble = false

	for player, hand in hands do
		for _, tile in hand do
			local isDouble = tile.a == tile.b
			local better = bestTile == nil
				or (isDouble and not bestIsDouble)
				or (isDouble == bestIsDouble and isHeavier(tile, bestTile))
			if better then
				bestPlayer, bestTile, bestIsDouble = player, tile, isDouble
			end
		end
	end

	assert(bestTile ~= nil, "Mains vides")
	return bestPlayer, bestTile
end

local function startRound(
	config: Config,
	deck: { Tile },
	rng: Rng,
	roundNumber: number,
	scores: { number },
	forcedStarter: number?
): TableState
	local hands = RulesEngine.deal(config, deck, rng)
	local starter: number
	local openingTileId: number? = nil

	if forcedStarter ~= nil then
		starter = forcedStarter
	else
		local player, tile = RulesEngine.findOpening(hands)
		starter = player
		if config.mustPlayOpeningTile then
			openingTileId = tile.id
		end
	end

	return {
		config = config,
		deck = deck,
		phase = "Playing",
		roundNumber = roundNumber,
		hands = hands,
		chain = {},
		leftEnd = nil,
		rightEnd = nil,
		starter = starter,
		currentPlayer = starter,
		openingTileId = openingTileId,
		consecutivePasses = 0,
		history = {},
		scores = scores,
		roundResult = nil,
		matchResult = nil,
	}
end

-- Nouvelle partie : scores à zéro, première manche distribuée.
function RulesEngine.newMatch(config: Config, deck: { Tile }, rng: Rng): TableState
	validate(config, deck)
	local scores = table.create(config.playerCount, 0)
	return startRound(config, deck, rng, 1, scores, nil)
end

-- Manche suivante, uniquement depuis RoundEnd.
function RulesEngine.nextRound(state: TableState, rng: Rng): TableState
	assert(state.phase == "RoundEnd", "La manche n'est pas terminée")
	local config = state.config
	local result = state.roundResult
	assert(result ~= nil, "Résultat de manche absent")

	local forcedStarter: number? = nil
	if result.winner == nil then
		if config.voidRoundStarter == "samePlayer" then
			forcedStarter = state.starter
		end
	elseif config.nextRoundStarter == "previousWinner" then
		forcedStarter = result.winner
	end

	return startRound(config, state.deck, rng, state.roundNumber + 1, table.clone(state.scores), forcedStarter)
end

local function findTile(hand: Hand, tileId: number): (Tile?, number?)
	for index, tile in hand do
		if tile.id == tileId then
			return tile, index
		end
	end
	return nil, nil
end

local function fits(tile: Tile, value: number): boolean
	return tile.a == value or tile.b == value
end

-- Coups légaux du joueur courant. Boudé = un seul coup : "pass".
function RulesEngine.getLegalMoves(state: TableState): { Move }
	local moves: { Move } = {}
	if state.phase ~= "Playing" then
		return moves
	end

	local leftEnd, rightEnd = state.leftEnd, state.rightEnd
	for _, tile in state.hands[state.currentPlayer] do
		if leftEnd == nil or rightEnd == nil then
			-- chaîne vide : un seul côté proposé
			if state.openingTileId == nil or state.openingTileId == tile.id then
				table.insert(moves, { kind = "play", tileId = tile.id, side = "left" })
			end
		else
			if fits(tile, leftEnd) then
				table.insert(moves, { kind = "play", tileId = tile.id, side = "left" })
			end
			if fits(tile, rightEnd) then
				table.insert(moves, { kind = "play", tileId = tile.id, side = "right" })
			end
		end
	end

	if #moves == 0 then
		table.insert(moves, { kind = "pass" })
	end
	return moves
end

-- Boudé : le joueur courant ne peut rien poser.
function RulesEngine.isBoude(state: TableState): boolean
	local moves = RulesEngine.getLegalMoves(state)
	return #moves == 1 and moves[1].kind == "pass"
end

function RulesEngine.isLegalMove(state: TableState, move: Move): boolean
	local isOpening = #state.chain == 0
	for _, legal in RulesEngine.getLegalMoves(state) do
		if legal.kind ~= move.kind then
			continue
		end
		if legal.kind == "pass" then
			return true
		end
		if legal.tileId == move.tileId then
			-- sur une chaîne vide, les deux côtés sont acceptés
			if legal.side == move.side or (isOpening and (move.side == "left" or move.side == "right")) then
				return true
			end
		end
	end
	return false
end

function RulesEngine.pipTotals(hands: { Hand }): { number }
	local totals: { number } = {}
	for player, hand in hands do
		local total = 0
		for _, tile in hand do
			total += tile.a + tile.b
		end
		totals[player] = total
	end
	return totals
end

-- Gagnant d'une manche bloquée, nil si manche nulle.
local function blockedWinner(config: Config, totals: { number }): number?
	if config.blockRule == "void" then
		return nil
	end

	local winner: number? = nil
	local best = math.huge
	for player, total in totals do
		if total < best then
			winner, best = player, total
		elseif total == best then
			winner = nil -- blockTieRule == "void"
		end
	end
	return winner
end

-- Modifie uniquement la copie en cours de construction.
local function endRound(state: TableState, reason: "domino" | "blocked", winner: number?)
	state.roundResult = {
		reason = reason,
		winner = winner,
		pipTotals = RulesEngine.pipTotals(state.hands),
	}
	state.phase = "RoundEnd"

	if winner == nil then
		return
	end

	local scores = table.clone(state.scores)
	scores[winner] += 1
	state.scores = scores

	if scores[winner] >= state.config.winsToMatch then
		local cochons: { number } = {}
		local othersScored = false
		for player, score in scores do
			if player ~= winner then
				if score <= state.config.cochonMaxScore then
					table.insert(cochons, player)
				end
				othersScored = othersScored or score > 0
			end
		end
		local capot = state.config.capotEnabled and not othersScored
		state.matchResult = { winner = winner, cochons = cochons, capot = capot }
		state.phase = "MatchEnd"
	end
end

-- Renvoie un nouvel état ; l'état reçu n'est pas modifié.
-- Erreur si le coup est illégal : tester isLegalMove avant pour une requête client.
function RulesEngine.applyMove(state: TableState, move: Move): TableState
	assert(RulesEngine.isLegalMove(state, move), "Coup illégal")

	local player = state.currentPlayer
	local newState = table.clone(state)
	local history = table.clone(state.history)
	newState.history = history

	if move.kind == "pass" then
		table.insert(history, {
			player = player,
			kind = "pass",
			leftEnd = state.leftEnd,
			rightEnd = state.rightEnd,
		})
		newState.consecutivePasses += 1

		if newState.consecutivePasses >= state.config.playerCount then
			endRound(newState, "blocked", blockedWinner(state.config, RulesEngine.pipTotals(state.hands)))
			return newState
		end
	else
		local tileId = move.tileId :: number
		local side = move.side :: Side
		local hand = table.clone(state.hands[player])
		local tile, index = findTile(hand, tileId)
		assert(tile ~= nil and index ~= nil, "Domino absent de la main")
		table.remove(hand, index)

		local hands = table.clone(state.hands)
		hands[player] = hand
		newState.hands = hands

		local chain = table.clone(state.chain)
		newState.chain = chain

		if state.leftEnd == nil or state.rightEnd == nil then
			table.insert(chain, { tileId = tileId, left = tile.a, right = tile.b })
			newState.leftEnd = tile.a
			newState.rightEnd = tile.b
		elseif side == "left" then
			local outer = if tile.a == state.leftEnd then tile.b else tile.a
			table.insert(chain, 1, { tileId = tileId, left = outer, right = state.leftEnd })
			newState.leftEnd = outer
		else
			local outer = if tile.a == state.rightEnd then tile.b else tile.a
			table.insert(chain, { tileId = tileId, left = state.rightEnd, right = outer })
			newState.rightEnd = outer
		end

		table.insert(history, {
			player = player,
			kind = "play",
			tileId = tileId,
			side = side,
			leftEnd = state.leftEnd,
			rightEnd = state.rightEnd,
		})
		newState.openingTileId = nil
		newState.consecutivePasses = 0

		if #hand == 0 then
			endRound(newState, "domino", player)
			return newState
		end
	end

	newState.currentPlayer = player % state.config.playerCount + 1
	return newState
end

return RulesEngine
