--!strict
-- IA des bots. Module pur : aucun require, aucune API Roblox.
-- Le bot ne reçoit que ce qu'un humain verrait : sa main, la table, l'historique public.
-- Les coups légaux sont calculés par le serveur (ils ne dépendent que de la main et des bouts).
--
-- easy   : coup légal au hasard.
-- normal : pose lourd, se débarrasse des doubles, garde des numéros variés et de quoi rejouer.
-- tonton : en plus, lit l'historique (un joueur qui a boudé n'a plus ces numéros, pas de pioche),
--          compte les numéros sortis, bloque le joueur suivant, ne provoque un blocage
--          que s'il pense avoir le plus petit total.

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

export type BotLevel = "easy" | "normal" | "tonton"

export type BotView = {
	seat: number,
	playerCount: number,
	maxPip: number, -- plus grand numéro du jeu (config), pour compter les numéros sortis
	hand: { Tile },
	legalMoves: { Move },
	leftEnd: number?,
	rightEnd: number?,
	chain: { PlacedTile },
	history: { HistoryEntry },
	handCounts: { number },
}

export type Rng = (min: number, max: number) -> number

local BotAI = {}

-- Poids des critères (réglage du style de jeu, pas des règles).
BotAI.WEIGHTS = table.freeze({
	pips = 1, -- points posés
	double = 3, -- double posé (difficile à placer plus tard)
	variety = 1.5, -- numéros différents gardés en main
	follow = 1.2, -- dominos gardés qui se posent sur les nouveaux bouts
	blockNext = 10, -- tonton : × probabilité que le joueur suivant soit boudé
	ownedDeadEnd = 3, -- tonton : bout que moi seul peux encore servir
	lockWin = 12, -- tonton : blocage provoqué en pensant gagner
	lockLose = -12, -- tonton : blocage provoqué en pensant perdre
})

local function findTile(hand: { Tile }, tileId: number): Tile?
	for _, tile in hand do
		if tile.id == tileId then
			return tile
		end
	end
	return nil
end

local function without(hand: { Tile }, tileId: number): { Tile }
	local rest: { Tile } = {}
	for _, tile in hand do
		if tile.id ~= tileId then
			table.insert(rest, tile)
		end
	end
	return rest
end

-- Bouts de la chaîne après le coup.
local function endsAfter(view: BotView, tile: Tile, side: Side): (number, number)
	local leftEnd, rightEnd = view.leftEnd, view.rightEnd
	if leftEnd == nil or rightEnd == nil then
		return tile.a, tile.b
	end
	if side == "left" then
		return if tile.a == leftEnd then tile.b else tile.a, rightEnd
	end
	return leftEnd, if tile.a == rightEnd then tile.b else tile.a
end

local function distinctValues(hand: { Tile }): number
	local seen: { [number]: boolean } = {}
	local count = 0
	for _, tile in hand do
		for _, value in { tile.a, tile.b } do
			if not seen[value] then
				seen[value] = true
				count += 1
			end
		end
	end
	return count
end

local function hasValue(tile: Tile, value: number): boolean
	return tile.a == value or tile.b == value
end

local function countMatching(hand: { Tile }, left: number, right: number): number
	local count = 0
	for _, tile in hand do
		if hasValue(tile, left) or hasValue(tile, right) then
			count += 1
		end
	end
	return count
end

local function pipTotal(hand: { Tile }): number
	local total = 0
	for _, tile in hand do
		total += tile.a + tile.b
	end
	return total
end

-- Numéros qu'un joueur n'a plus : il a boudé alors qu'ils étaient aux bouts.
local function lackedValues(view: BotView, seat: number): { [number]: boolean }
	local lacks: { [number]: boolean } = {}
	for _, entry in view.history do
		if entry.player == seat and entry.kind == "pass" then
			if entry.leftEnd then
				lacks[entry.leftEnd] = true
			end
			if entry.rightEnd then
				lacks[entry.rightEnd] = true
			end
		end
	end
	return lacks
end

-- Ce que je sais après le coup : dominos visibles (chaîne + ma main), et les autres.
type Knowledge = {
	unknownByValue: { [number]: number }, -- dominos encore cachés portant ce numéro
	unknownPips: number,
	unknownCount: number,
	unknownTiles: { { a: number, b: number } },
}

local function knowledgeAfter(view: BotView, played: Tile, rest: { Tile }): Knowledge
	local visible: { [string]: boolean } = {}
	local function mark(a: number, b: number)
		visible[`{math.min(a, b)}|{math.max(a, b)}`] = true
	end
	for _, placed in view.chain do
		mark(placed.left, placed.right)
	end
	mark(played.a, played.b)
	for _, tile in rest do
		mark(tile.a, tile.b)
	end

	local knowledge: Knowledge = { unknownByValue = {}, unknownPips = 0, unknownCount = 0, unknownTiles = {} }
	for value = 0, view.maxPip do
		knowledge.unknownByValue[value] = 0
	end
	for a = 0, view.maxPip do
		for b = a, view.maxPip do
			if not visible[`{a}|{b}`] then
				table.insert(knowledge.unknownTiles, { a = a, b = b })
				knowledge.unknownCount += 1
				knowledge.unknownPips += a + b
				knowledge.unknownByValue[a] += 1
				if b ~= a then
					knowledge.unknownByValue[b] += 1
				end
			end
		end
	end
	return knowledge
end

-- Total le plus faible qu'un adversaire aurait en moyenne (estimation sur les dominos cachés).
local function lowestOpponentEstimate(view: BotView, knowledge: Knowledge): number
	if knowledge.unknownCount == 0 then
		return 0
	end
	local average = knowledge.unknownPips / knowledge.unknownCount
	local lowest = math.huge
	for seat, count in view.handCounts do
		if seat ~= view.seat then
			lowest = math.min(lowest, average * count)
		end
	end
	return if lowest == math.huge then 0 else lowest
end

-- Probabilité qu'un joueur n'ait aucun domino pour les bouts (left, right).
-- Sa main est tirée parmi les dominos cachés, sauf ceux portant un numéro sur lequel il a boudé.
local function chanceCannotPlay(view: BotView, knowledge: Knowledge, seat: number, left: number, right: number): number
	local lacks = lackedValues(view, seat)
	local pool, matching = 0, 0
	for _, hidden in knowledge.unknownTiles do
		if not (lacks[hidden.a] or lacks[hidden.b]) then
			pool += 1
			if hidden.a == left or hidden.b == left or hidden.a == right or hidden.b == right then
				matching += 1
			end
		end
	end
	local handCount = math.min(view.handCounts[seat] or 0, pool)
	if matching == 0 or handCount == 0 then
		return 1
	end
	-- loi hypergéométrique : aucun des dominos tirés ne correspond
	local chance = 1
	for drawn = 0, handCount - 1 do
		local remaining = pool - drawn
		local safe = pool - matching - drawn
		if safe <= 0 then
			return 0
		end
		chance *= safe / remaining
	end
	return chance
end

local function scorePlay(view: BotView, move: Move, level: BotLevel): number
	local tile = findTile(view.hand, move.tileId :: number)
	if tile == nil then
		return -math.huge
	end
	local weights = BotAI.WEIGHTS
	local rest = without(view.hand, tile.id)
	if #rest == 0 then
		return math.huge -- dernier domino : la manche est gagnée
	end
	local left, right = endsAfter(view, tile, move.side :: Side)

	local score = weights.pips * (tile.a + tile.b)
		+ (if tile.a == tile.b then weights.double else 0)
		+ weights.variety * distinctValues(rest)
		+ weights.follow * countMatching(rest, left, right)

	if level ~= "tonton" then
		return score
	end

	local knowledge = knowledgeAfter(view, tile, rest)
	local function nobodyElseHas(value: number): boolean
		return knowledge.unknownByValue[value] == 0
	end

	-- chances que le joueur suivant soit boudé
	local nextSeat = view.seat % view.playerCount + 1
	score += weights.blockNext * chanceCannotPlay(view, knowledge, nextSeat, left, right)

	-- bouts que moi seul peux encore servir
	for _, value in (if left == right then { left } else { left, right }) do
		if nobodyElseHas(value) then
			for _, kept in rest do
				if hasValue(kept, value) then
					score += weights.ownedDeadEnd
					break
				end
			end
		end
	end

	-- personne ne pourra plus jouer : blocage, le plus petit total gagne
	if nobodyElseHas(left) and nobodyElseHas(right) and countMatching(rest, left, right) == 0 then
		local mine = pipTotal(rest)
		score += if mine < lowestOpponentEstimate(view, knowledge) then weights.lockWin else weights.lockLose
	end
	return score
end

local function copyMove(move: Move): Move
	return { kind = move.kind, tileId = move.tileId, side = move.side }
end

function BotAI.chooseMove(view: BotView, level: BotLevel, rng: Rng): Move
	local moves = view.legalMoves
	assert(#moves > 0, "Aucun coup légal fourni au bot")
	if level == "easy" or #moves == 1 then
		return copyMove(moves[rng(1, #moves)])
	end

	-- meilleur score, égalités départagées au hasard
	local best: { Move } = {}
	local bestScore = -math.huge
	for _, move in moves do
		local score = if move.kind == "pass" then 0 else scorePlay(view, move, level)
		if score > bestScore then
			bestScore = score
			best = { move }
		elseif score == bestScore then
			table.insert(best, move)
		end
	end
	return copyMove(best[rng(1, #best)])
end

return BotAI
