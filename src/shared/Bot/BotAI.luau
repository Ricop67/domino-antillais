--!strict
-- IA des bots. Module pur : aucun require, aucune API Roblox.
-- Le bot ne reçoit que ce qu'un humain verrait : sa main, la table, l'historique public.
-- Les coups légaux sont calculés par le serveur (ils ne dépendent que de la main et des bouts).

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

-- TODO (étape bots) : niveaux normal et tonton. Pour l'instant, tous jouent comme easy.
function BotAI.chooseMove(view: BotView, _level: BotLevel, rng: Rng): Move
	local moves = view.legalMoves
	assert(#moves > 0, "Aucun coup légal fourni au bot")
	local move = moves[rng(1, #moves)]
	return { kind = move.kind, tileId = move.tileId, side = move.side }
end

return BotAI
