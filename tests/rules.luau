--!strict
-- Tests unitaires des règles : lune run tests/rules

local process = require("@lune/process")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")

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

-- Hasard reproductible (Park-Miller).
local function makeRng(seed: number): RulesEngine.Rng
	local current = seed
	return function(min: number, max: number): number
		current = (current * 48271) % 2147483647
		return min + current % (max - min + 1)
	end
end

local DECK = TileDefs.createDeck(6)

local function tile(a: number, b: number): TileDefs.Tile
	return DECK[TileDefs.getId(a, b, 6)]
end

local function newMatch(seed: number, config: RulesEngine.Config?): RulesEngine.TableState
	return RulesEngine.newMatch(config or RulesConfig.get("Martinique"), DECK, makeRng(seed))
end

-- État fabriqué : mains imposées, chaîne vide ou réduite à un domino.
local function makeState(
	hands: { { TileDefs.Tile } },
	first: TileDefs.Tile?,
	config: RulesEngine.Config?
): RulesEngine.TableState
	local state = newMatch(1, config)
	state.hands = hands
	state.openingTileId = nil
	state.starter = 1
	state.currentPlayer = 1
	if first then
		state.chain = { { tileId = first.id, left = first.a, right = first.b } }
		state.leftEnd = first.a
		state.rightEnd = first.b
	end
	return state
end

local function play(t: TileDefs.Tile, side: RulesEngine.Side): RulesEngine.Move
	return { kind = "play", tileId = t.id, side = side }
end

local PASS: RulesEngine.Move = { kind = "pass" }

print("Dominos et distribution")

test("le jeu double-six compte 28 dominos uniques, identifiants cohérents", function()
	expect(#DECK, 28, "taille du jeu")
	local seen: { [string]: boolean } = {}
	for index, t in DECK do
		expect(t.id, index, "identifiant")
		expect(TileDefs.getId(t.b, t.a, 6), index, "getId symétrique")
		assert(not seen[`{t.a}|{t.b}`], "domino en double")
		seen[`{t.a}|{t.b}`] = true
	end
end)

test("3 mains de 7 sans doublon, 7 dominos inutilisés", function()
	for seed = 1, 200 do
		local state = newMatch(seed)
		expect(#state.hands, 3, "nombre de mains")
		local seen: { [number]: boolean } = {}
		local total = 0
		for _, hand in state.hands do
			expect(#hand, 7, "taille de main")
			for _, t in hand do
				assert(not seen[t.id], "domino distribué deux fois")
				seen[t.id] = true
				total += 1
			end
		end
		expect(total, 21, "dominos distribués")
	end
	expect(#DECK, 28, "jeu d'origine intact")
	expect(DECK[1].id, 1, "jeu d'origine non mélangé")
end)

test("règle par défaut (Martinique à 4) : 4 mains de 7, les 28 dominos en jeu, le double-six ouvre", function()
	local config = RulesConfig.get()
	expect(config.playerCount, 4, "4 joueurs")
	for seed = 1, 200 do
		local state = RulesEngine.newMatch(config, DECK, makeRng(seed))
		expect(#state.hands, 4, "nombre de mains")
		local seen: { [number]: boolean } = {}
		local total = 0
		for _, hand in state.hands do
			expect(#hand, 7, "taille de main")
			for _, t in hand do
				assert(not seen[t.id], "domino distribué deux fois")
				seen[t.id] = true
				total += 1
			end
		end
		expect(total, 28, "tous les dominos distribués")
		local opener = state.hands[state.currentPlayer]
		local hasDoubleSix = false
		for _, t in opener do
			hasDoubleSix = hasDoubleSix or (t.a == 6 and t.b == 6)
		end
		assert(hasDoubleSix, "celui qui a le double-six ouvre")
	end
end)

test("même seed = même distribution, seeds différentes = distributions différentes", function()
	local function signature(seed: number): string
		local ids = {}
		for _, hand in newMatch(seed).hands do
			for _, t in hand do
				table.insert(ids, t.id)
			end
		end
		return table.concat(ids, ",")
	end
	expect(signature(42), signature(42), "reproductible")
	assert(signature(42) ~= signature(43), "distributions identiques")
end)

test("le plus haut double ouvre et doit être posé", function()
	for seed = 1, 100 do
		local state = newMatch(seed)
		local starter, opening = RulesEngine.findOpening(state.hands)
		expect(state.currentPlayer, starter, "joueur d'ouverture")
		expect(state.openingTileId, opening.id, "domino imposé")
		local moves = RulesEngine.getLegalMoves(state)
		expect(#moves, 1, "un seul coup d'ouverture")
		expect(moves[1].tileId, opening.id, "coup d'ouverture")
	end
end)

test("findOpening : double prioritaire, sinon domino le plus lourd", function()
	local player, opening = RulesEngine.findOpening({ { tile(5, 6) }, { tile(1, 1) }, { tile(4, 4) } })
	expect(player, 3, "joueur avec le plus haut double")
	expect(opening.id, tile(4, 4).id, "double")
	player, opening = RulesEngine.findOpening({ { tile(3, 4) }, { tile(1, 6) }, { tile(0, 2) } })
	expect(player, 2, "égalité au total : plus grand côté")
	expect(opening.id, tile(1, 6).id, "domino le plus lourd")
end)

print("Coups légaux")

test("seuls les dominos qui correspondent à un bout sont jouables", function()
	local state = makeState({ { tile(2, 6), tile(5, 5), tile(0, 1) }, {}, {} }, tile(2, 5))
	local moves = RulesEngine.getLegalMoves(state)
	expect(#moves, 2, "nombre de coups")
	assert(RulesEngine.isLegalMove(state, play(tile(2, 6), "left")), "2-6 à gauche")
	assert(RulesEngine.isLegalMove(state, play(tile(5, 5), "right")), "5-5 à droite")
	assert(not RulesEngine.isLegalMove(state, play(tile(2, 6), "right")), "mauvais côté")
	assert(not RulesEngine.isLegalMove(state, play(tile(0, 1), "left")), "ne correspond pas")
	assert(not RulesEngine.isLegalMove(state, play(tile(2, 3), "left")), "pas dans la main")
	assert(not RulesEngine.isLegalMove(state, PASS), "interdit de passer si on peut jouer")
end)

test("les requêtes mal formées sont refusées sans erreur", function()
	local state = makeState({ { tile(2, 6) }, {}, {} }, tile(2, 5))
	assert(not RulesEngine.isLegalMove(state, { kind = "play" }), "sans domino")
	assert(not RulesEngine.isLegalMove(state, { kind = "play", tileId = tile(2, 6).id }), "sans côté")
	assert(not RulesEngine.isLegalMove(state, { kind = "play", tileId = 999, side = "left" }), "inconnu")
end)

test("la chaîne s'oriente correctement des deux côtés", function()
	local state = makeState({ { tile(2, 6), tile(0, 0) }, { tile(4, 5), tile(0, 0) }, {} }, tile(2, 5))
	state = RulesEngine.applyMove(state, play(tile(2, 6), "left"))
	state = RulesEngine.applyMove(state, play(tile(4, 5), "right"))
	expect(state.leftEnd, 6, "bout gauche")
	expect(state.rightEnd, 4, "bout droit")
	for i = 2, #state.chain do
		expect(state.chain[i - 1].right, state.chain[i].left, "raccord")
	end
end)

test("applyMove ne modifie pas l'état reçu", function()
	local before = makeState({ { tile(2, 6), tile(0, 0) }, {}, {} }, tile(2, 5))
	local after = RulesEngine.applyMove(before, play(tile(2, 6), "left"))
	expect(#before.hands[1], 2, "main d'origine")
	expect(#before.chain, 1, "chaîne d'origine")
	expect(#before.history, 0, "historique d'origine")
	expect(before.leftEnd, 2, "bout d'origine")
	expect(before.currentPlayer, 1, "tour d'origine")
	expect(#after.hands[1], 1, "nouvelle main")
	expect(after.currentPlayer, 2, "joueur suivant")
end)

test("applyMove refuse un coup illégal", function()
	local state = makeState({ { tile(0, 1) }, {}, {} }, tile(2, 5))
	local ok = pcall(RulesEngine.applyMove, state, play(tile(0, 1), "left"))
	expect(ok, false, "erreur attendue")
end)

print("Boudé et blocage")

test("boudé : seul coup possible, passer, sans pioche", function()
	local state = makeState({ { tile(0, 1) }, { tile(2, 2) }, { tile(3, 3) } }, tile(2, 5))
	assert(RulesEngine.isBoude(state), "joueur 1 boudé")
	state = RulesEngine.applyMove(state, PASS)
	expect(state.currentPlayer, 2, "tour suivant")
	expect(state.consecutivePasses, 1, "compteur")
	expect(#state.hands[1], 1, "pas de pioche")
	expect(state.history[1].kind, "pass", "historique")
	expect(state.history[1].leftEnd, 2, "bouts mémorisés")
	state = RulesEngine.applyMove(state, play(tile(2, 2), "left"))
	expect(state.consecutivePasses, 0, "compteur remis à zéro")
end)

local function blockRound(hands: { { TileDefs.Tile } }, config: RulesEngine.Config?): RulesEngine.TableState
	local state = makeState(hands, tile(6, 6), config)
	for _ = 1, 3 do
		expect(state.phase, "Playing", "phase avant blocage")
		state = RulesEngine.applyMove(state, PASS)
	end
	return state
end

test("blocage : le plus petit total gagne la manche", function()
	local state = blockRound({ { tile(4, 5) }, { tile(0, 1) }, { tile(2, 3) } })
	expect(state.phase, "RoundEnd", "phase")
	local result = assert(state.roundResult, "résultat absent")
	expect(result.reason, "blocked", "raison")
	expect(result.winner, 2, "gagnant")
	expect(result.pipTotals[1], 9, "total joueur 1")
	expect(state.scores[2], 1, "score")
	expect(#RulesEngine.getLegalMoves(state), 0, "plus aucun coup")
end)

test("blocage avec égalité au plus petit total : manche nulle", function()
	local state = blockRound({ { tile(0, 3) }, { tile(1, 2) }, { tile(4, 5) } })
	local result = assert(state.roundResult, "résultat absent")
	expect(result.winner, nil, "pas de gagnant")
	expect(state.scores[1] + state.scores[2] + state.scores[3], 0, "aucun point")
end)

test("blockRule = void : manche nulle", function()
	local config = RulesConfig.get("Martinique")
	config.blockRule = "void"
	local state = blockRound({ { tile(4, 5) }, { tile(0, 1) }, { tile(2, 3) } }, config)
	local result = assert(state.roundResult, "résultat absent")
	expect(result.winner, nil, "pas de gagnant")
end)

print("Fin de manche et cochon")

test("poser son dernier domino gagne la manche", function()
	local state = makeState({ { tile(2, 6) }, { tile(0, 0) }, { tile(1, 1) } }, tile(2, 5))
	state = RulesEngine.applyMove(state, play(tile(2, 6), "left"))
	expect(state.phase, "RoundEnd", "phase")
	local result = assert(state.roundResult, "résultat absent")
	expect(result.reason, "domino", "raison")
	expect(result.winner, 1, "gagnant")
	expect(state.scores[1], 1, "score")
end)

test("le gagnant ouvre la manche suivante avec le domino de son choix", function()
	local state = makeState({ { tile(0, 0) }, { tile(2, 6) }, { tile(1, 1) } }, tile(2, 5))
	state.currentPlayer = 2
	state = RulesEngine.applyMove(state, play(tile(2, 6), "left"))
	local nextState = RulesEngine.nextRound(state, makeRng(7))
	expect(nextState.phase, "Playing", "phase")
	expect(nextState.roundNumber, 2, "numéro de manche")
	expect(nextState.currentPlayer, 2, "le gagnant commence")
	expect(nextState.openingTileId, nil, "domino libre")
	expect(#RulesEngine.getLegalMoves(nextState), 7, "7 ouvertures possibles")
	expect(nextState.scores[2], 1, "scores conservés")
	expect(#nextState.chain, 0, "chaîne vide")
end)

test("après une manche nulle, la règle d'ouverture s'applique", function()
	local state = blockRound({ { tile(0, 3) }, { tile(1, 2) }, { tile(4, 5) } })
	local nextState = RulesEngine.nextRound(state, makeRng(7))
	local starter, opening = RulesEngine.findOpening(nextState.hands)
	expect(nextState.currentPlayer, starter, "joueur d'ouverture")
	expect(nextState.openingTileId, opening.id, "domino imposé")
end)

local function winWithScores(scores: { number }): RulesEngine.TableState
	local state = makeState({ { tile(2, 6) }, { tile(0, 0) }, { tile(1, 1) } }, tile(2, 5))
	state.scores = scores
	return RulesEngine.applyMove(state, play(tile(2, 6), "left"))
end

test("3 manches gagnent la partie, les joueurs à 0 sont cochons", function()
	local state = winWithScores({ 2, 0, 0 })
	expect(state.phase, "MatchEnd", "phase")
	local result = assert(state.matchResult, "résultat absent")
	expect(result.winner, 1, "gagnant")
	expect(#result.cochons, 2, "deux cochons")
	expect(result.cochons[1], 2, "premier cochon")
	expect(result.cochons[2], 3, "second cochon")
	expect(pcall(RulesEngine.nextRound, state, makeRng(1)), false, "pas de manche après la fin")
end)

test("un joueur qui a gagné une manche n'est pas cochon", function()
	local result = assert(winWithScores({ 2, 1, 0 }).matchResult, "résultat absent")
	expect(#result.cochons, 1, "un seul cochon")
	expect(result.cochons[1], 3, "cochon")
	local none = assert(winWithScores({ 2, 1, 2 }).matchResult, "résultat absent")
	expect(#none.cochons, 0, "aucun cochon")
end)

print("Configuration et parties complètes")

test("capot : gagner 3-0 sans que personne d'autre n'ait gagné de manche", function()
	local capot = assert(winWithScores({ 2, 0, 0 }).matchResult, "résultat absent")
	expect(capot.capot, true, "3-0-0")
	local notCapot = assert(winWithScores({ 2, 1, 0 }).matchResult, "résultat absent")
	expect(notCapot.capot, false, "un adversaire a gagné une manche")
	expect(#notCapot.cochons, 1, "mais il reste un cochon")
end)

test("capot désactivé dans la config : jamais annoncé", function()
	local config = RulesConfig.get("Martinique")
	config.capotEnabled = false
	local state = makeState({ { tile(2, 6) }, { tile(0, 0) }, { tile(1, 1) } }, tile(2, 5), config)
	state.scores = { 2, 0, 0 }
	state = RulesEngine.applyMove(state, play(tile(2, 6), "left"))
	expect((assert(state.matchResult, "résultat absent")).capot, false, "pas de capot")
end)

test("les options non implémentées sont refusées", function()
	local teams = RulesConfig.get("Martinique")
	teams.teamsEnabled = true
	expect(pcall(newMatch, 1, teams), false, "équipes")
end)

test("500 parties au hasard se terminent avec des invariants respectés", function()
	for seed = 1, 500 do
		local rng = makeRng(seed)
		local state = RulesEngine.newMatch(RulesConfig.get("Martinique"), DECK, rng)
		local steps = 0
		while state.phase ~= "MatchEnd" do
			steps += 1
			assert(steps < 5000, `partie sans fin (seed {seed})`)
			if state.phase == "RoundEnd" then
				state = RulesEngine.nextRound(state, rng)
			else
				local moves = RulesEngine.getLegalMoves(state)
				state = RulesEngine.applyMove(state, moves[rng(1, #moves)])
				local count = #state.chain
				for _, hand in state.hands do
					count += #hand
				end
				expect(count, 21, `dominos conservés (seed {seed})`)
				for i = 2, #state.chain do
					expect(state.chain[i - 1].right, state.chain[i].left, `raccord (seed {seed})`)
				end
			end
		end
		local result = assert(state.matchResult, "résultat absent")
		expect(state.scores[result.winner], 3, "score du gagnant")
	end
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
