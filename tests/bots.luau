--!strict
-- Tests des bots sous Lune : lune run tests/bots
-- Légalité, aucune triche (vue piégée), choix attendus, tournoi pour mesurer la force.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local makeRng = require("./lib/Rng")

type BotView = BotAI.BotView
type BotLevel = BotAI.BotLevel
type Move = BotAI.Move
type Tile = BotAI.Tile

local LEVELS: { BotLevel } = { "easy", "normal", "tonton" }
local DECK = TileDefs.createDeck(6)
local TOURNAMENT_MATCHES = 1800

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
	return DECK[TileDefs.getId(a, b, 6)]
end

-- Vue du bot construite comme le serveur (GameService.playForSeat).
local function botView(state: RulesEngine.TableState, seat: number): BotView
	local handCounts: { number } = {}
	for index, hand in state.hands do
		handCounts[index] = #hand
	end
	return {
		seat = seat,
		playerCount = #state.hands,
		maxPip = state.config.maxPip,
		hand = table.clone(state.hands[seat]),
		legalMoves = RulesEngine.getLegalMoves(state),
		leftEnd = state.leftEnd,
		rightEnd = state.rightEnd,
		chain = table.clone(state.chain),
		history = table.clone(state.history),
		handCounts = handCounts,
	}
end

-- Vue piégée : lire un champ inconnu ou modifier quoi que ce soit lève une erreur.
local ALLOWED: { [string]: boolean } = {
	seat = true,
	playerCount = true,
	maxPip = true,
	hand = true,
	legalMoves = true,
	leftEnd = true,
	rightEnd = true,
	chain = true,
	history = true,
	handCounts = true,
}

local function trappedView(view: BotView): BotView
	local frozen: { [string]: any } = {}
	for key, value in view :: any do
		frozen[key] = if type(value) == "table" then table.freeze(table.clone(value)) else value
	end
	local proxy = setmetatable({}, {
		__index = function(_, key)
			if not ALLOWED[key] then
				error(`le bot lit un champ interdit : {key}`)
			end
			return frozen[key]
		end,
		__newindex = function(_, key)
			error(`le bot modifie sa vue : {key}`)
		end,
	})
	return proxy :: any
end

local function isLegal(move: Move, legal: { Move }): boolean
	for _, candidate in legal do
		if candidate.kind == move.kind and candidate.tileId == move.tileId and candidate.side == move.side then
			return true
		end
	end
	return false
end

-- Coups légaux d'une situation écrite à la main (calcul simple, pour les tests).
local function legalFor(hand: { Tile }, leftEnd: number, rightEnd: number): { Move }
	local moves: { Move } = {}
	for _, t in hand do
		if t.a == leftEnd or t.b == leftEnd then
			table.insert(moves, { kind = "play", tileId = t.id, side = "left" })
		end
		if t.a == rightEnd or t.b == rightEnd then
			table.insert(moves, { kind = "play", tileId = t.id, side = "right" })
		end
	end
	return moves
end

local function placed(t: Tile, left: number, right: number): BotAI.PlacedTile
	return { tileId = t.id, left = left, right = right }
end

print("Légalité et triche")

test("les trois niveaux jouent toujours un coup légal et ne lisent que leur vue", function()
	local rng = makeRng(11)
	local checked = 0
	for match = 1, 150 do
		local config = RulesConfig.get()
		config.playerCount = if match % 3 == 0 then 4 else 3
		local state = RulesEngine.newMatch(config, DECK, rng)
		while state.phase ~= "MatchEnd" do
			if state.phase == "RoundEnd" then
				state = RulesEngine.nextRound(state, rng)
			else
				local view = botView(state, state.currentPlayer)
				local chosen: Move? = nil
				for _, level in LEVELS do
					local move = BotAI.chooseMove(trappedView(view), level, rng)
					assert(isLegal(move, view.legalMoves), `coup illégal du niveau {level}`)
					checked += 1
					if level == LEVELS[(match + state.currentPlayer) % 3 + 1] then
						chosen = move
					end
				end
				state = RulesEngine.applyMove(state, assert(chosen, "coup choisi"))
			end
		end
	end
	assert(checked > 10000, `trop peu de coups vérifiés ({checked})`)
end)

test("même hasard, même coup : les bots sont reproductibles", function()
	local state = RulesEngine.newMatch(RulesConfig.get(), DECK, makeRng(5))
	state = RulesEngine.applyMove(state, RulesEngine.getLegalMoves(state)[1])
	local view = botView(state, state.currentPlayer)
	for _, level in LEVELS do
		local first = BotAI.chooseMove(view, level, makeRng(77))
		local second = BotAI.chooseMove(view, level, makeRng(77))
		expect(first.tileId, second.tileId, `domino ({level})`)
		expect(first.side, second.side, `côté ({level})`)
	end
end)

print("Choix attendus")

test("normal : pose le domino lourd plutôt que le léger", function()
	-- bouts 6 et 1 ; 6|5 (11 points) ou 1|0 (1 point)
	local hand = { tile(5, 6), tile(0, 1), tile(3, 3) }
	local view: BotView = {
		seat = 1,
		playerCount = 3,
		maxPip = 6,
		hand = hand,
		legalMoves = legalFor(hand, 6, 1),
		leftEnd = 6,
		rightEnd = 1,
		chain = { placed(tile(1, 6), 6, 1) },
		history = {},
		handCounts = { 3, 6, 6 },
	}
	local move = BotAI.chooseMove(view, "normal", makeRng(1))
	expect(move.tileId, tile(5, 6).id, "domino lourd")
end)

test("tonton : boude le joueur suivant ; normal préfère le domino lourd", function()
	-- le joueur 2 a boudé sur 3 et 4 : il n'a plus de 3.
	-- 2|3 à droite donne les bouts 3 et 3 : il est encore boudé. 3|6 à gauche est plus lourd.
	local hand = { tile(2, 3), tile(3, 6), tile(0, 0) }
	local view: BotView = {
		seat = 1,
		playerCount = 3,
		maxPip = 6,
		hand = hand,
		legalMoves = legalFor(hand, 3, 2),
		leftEnd = 3,
		rightEnd = 2,
		chain = { placed(tile(3, 5), 3, 5), placed(tile(4, 5), 5, 4), placed(tile(2, 4), 4, 2) },
		history = {
			{ player = 3, kind = "play", tileId = tile(3, 5).id, side = "left" },
			{ player = 1, kind = "play", tileId = tile(4, 5).id, side = "right", leftEnd = 3, rightEnd = 5 },
			{ player = 2, kind = "pass", leftEnd = 3, rightEnd = 4 },
			{ player = 3, kind = "play", tileId = tile(2, 4).id, side = "right", leftEnd = 3, rightEnd = 4 },
		},
		handCounts = { 3, 6, 5 },
	}
	local normal = BotAI.chooseMove(view, "normal", makeRng(1))
	expect(normal.tileId, tile(3, 6).id, "normal : domino lourd")
	local tonton = BotAI.chooseMove(view, "tonton", makeRng(1))
	expect(tonton.tileId, tile(2, 3).id, "tonton : bloque le suivant")
	expect(tonton.side, "right", "tonton : du bon côté")
end)

test("un seul coup possible (ou boudé) : il est joué tel quel", function()
	local view: BotView = {
		seat = 1,
		playerCount = 3,
		maxPip = 6,
		hand = { tile(0, 0) },
		legalMoves = { { kind = "pass" } },
		leftEnd = 5,
		rightEnd = 6,
		chain = { placed(tile(5, 6), 5, 6) },
		history = {},
		handCounts = { 1, 6, 6 },
	}
	for _, level in LEVELS do
		expect(BotAI.chooseMove(view, level, makeRng(3)).kind, "pass", level)
	end
end)

print(`\n{passed} réussis, {failed} échoués`)

-- Tournoi : un bot de chaque niveau à la même table, places tournantes, plusieurs tirages.
local TOURNAMENT_SEEDS = { 2026, 7, 99 }
local TOTAL_MATCHES = TOURNAMENT_MATCHES * #TOURNAMENT_SEEDS
print(`\nTournoi : {TOTAL_MATCHES} parties à 3 (easy, normal, tonton), places tournantes`)
local PERMUTATIONS: { { BotLevel } } = {
	{ "easy", "normal", "tonton" },
	{ "easy", "tonton", "normal" },
	{ "normal", "easy", "tonton" },
	{ "normal", "tonton", "easy" },
	{ "tonton", "easy", "normal" },
	{ "tonton", "normal", "easy" },
}
local wins: { [string]: number } = { easy = 0, normal = 0, tonton = 0 }
local roundWins: { [string]: number } = { easy = 0, normal = 0, tonton = 0 }
local cochons: { [string]: number } = { easy = 0, normal = 0, tonton = 0 }
local started = os.clock()
for _, seed in TOURNAMENT_SEEDS do
	local rng = makeRng(seed)
	local seedWins: { [string]: number } = { easy = 0, normal = 0, tonton = 0 }
	for match = 1, TOURNAMENT_MATCHES do
		local levels = PERMUTATIONS[match % #PERMUTATIONS + 1]
		local state = RulesEngine.newMatch(RulesConfig.get(), DECK, rng)
		while state.phase ~= "MatchEnd" do
			if state.phase == "RoundEnd" then
				local winner = (assert(state.roundResult, "résultat")).winner
				if winner then
					roundWins[levels[winner]] += 1
				end
				state = RulesEngine.nextRound(state, rng)
			else
				local seat = state.currentPlayer
				state = RulesEngine.applyMove(state, BotAI.chooseMove(botView(state, seat), levels[seat], rng))
			end
		end
		local result = assert(state.matchResult, "résultat")
		wins[levels[result.winner]] += 1
		seedWins[levels[result.winner]] += 1
		roundWins[levels[result.winner]] += 1
		for _, seat in result.cochons do
			cochons[levels[seat]] += 1
		end
	end
	local gap = (seedWins.tonton - seedWins.normal) / TOURNAMENT_MATCHES * 100
	print(`  tirage {seed} : tonton - normal = {string.format("%+.1f", gap)} points`)
end

local function percent(count: number, total: number): string
	return string.format("%.1f %%", count / total * 100)
end
local totalRounds = roundWins.easy + roundWins.normal + roundWins.tonton
for _, level in LEVELS do
	print(
		`  {string.format("%-7s", level)} parties gagnées {percent(wins[level], TOTAL_MATCHES)}`
			.. `  manches {percent(roundWins[level], totalRounds)}  cochon {cochons[level]} fois`
	)
end
print(`  durée {string.format("%.1f", os.clock() - started)} s`)

-- Le hasard pur gagne 1 partie sur 3 : chaque niveau doit faire mieux que le précédent,
-- sur l'ensemble des tirages (écart type de la différence : environ 1 point ; écart mesuré : 12 à 15 points).
local NORMAL_MARGIN = 0.1
local TONTON_MARGIN = 0.06
local rate = function(level: string): number
	return wins[level] / TOTAL_MATCHES
end
local strengthOk = rate("normal") > rate("easy") + NORMAL_MARGIN and rate("tonton") > rate("normal") + TONTON_MARGIN
if not strengthOk then
	print(
		`  ÉCHEC : il faut normal > easy + {NORMAL_MARGIN * 100} points et tonton > normal + {TONTON_MARGIN * 100} points`
	)
end

if failed > 0 or not strengthOk then
	process.exit(1)
end
