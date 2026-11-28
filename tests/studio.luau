--!strict
-- Tests des raccourcis de test Studio sous Lune : lune run tests/studio
-- F2 : stats jusqu'à tous les bijoux + pièces ; F3 : coup final préparé sur une vraie table,
-- qui se joue et casse la table avec la jauge réussie.

local fs = require("@lune/fs")
local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local GameClient = require("../src/client/Controllers/GameClient")
local GameService = require("../src/server/GameService")
local Finisher = require("../src/client/Controllers/Finisher")
local JewelCatalog = require("../src/shared/JewelCatalog")
local PlayerStats = require("../src/server/PlayerStats")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
local makeRng = require("./lib/Rng")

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

print("Remotes")

test("chaque RemoteEvent créé est exposé (type et table), sinon le serveur plante au démarrage", function()
	local source = fs.readFile("src/shared/Remotes.luau")
	local namesBlock = assert(string.match(source, "local EVENT_NAMES = (%b{})"), "EVENT_NAMES")
	local typeBlock = assert(string.match(source, "export type Remotes = (%b{})"), "type Remotes")
	local tableBlock = assert(string.match(source, "local remotes: Remotes = (%b{})"), "table remotes")
	local count = 0
	for name in string.gmatch(namesBlock, '"(%w+)"') do
		count += 1
		assert(string.find(typeBlock, `%f[%w]{name}: RemoteEvent`), `{name} absent du type Remotes`)
		assert(string.find(tableBlock, `{name} = getEvent%("{name}"%)`), `{name} absent de la table renvoyée`)
	end
	assert(count >= 12, `seulement {count} évènements lus`)
end)

print("F2 : tout débloquer")

test("stats montées jusqu'à tous les bijoux, pièces ajoutées, rien ne baisse", function()
	local data = PlayerStats.template()
	data.stats.matchesPlayed = 400
	data.coins = 30
	local goals: { [string]: number } = {}
	for _, jewel in JewelCatalog.LIST do
		goals[jewel.stat] = math.max(goals[jewel.stat] or 0, jewel.goal)
	end
	PlayerStats.studioBoost(data, goals, 1000)
	for _, jewel in JewelCatalog.LIST do
		expect(JewelCatalog.isUnlocked(jewel, data.stats), true, jewel.id)
	end
	expect(data.stats.matchesPlayed, 400, "une stat plus haute n'est pas baissée")
	expect(data.coins, 1030, "pièces ajoutées")
	PlayerStats.studioBoost(data, { inconnue = 5 }, 0)
	expect((data.stats :: any).inconnue, nil, "stat inconnue ignorée")
end)

print("F3 : coup final")

type Harness = {
	clock: VirtualClock.Clock,
	gameTable: GameService.GameTable,
	model: GameClient.DisplayModel?,
	client: GameClient.GameClient,
}

local function newTable(plan: ((string?, { number }) -> (string, number))?): Harness
	local clock = VirtualClock.new()
	local h: Harness = { clock = clock, gameTable = nil :: any, model = nil, client = nil :: any }
	h.client = GameClient.new({
		sendPlay = function(payload)
			h.gameTable.handlePlay(1, payload)
		end,
		sendPass = function()
			h.gameTable.handlePass(1, nil)
		end,
		schedule = clock.schedule,
		hooks = {
			onDeal = function() end,
			onTurnStart = function() end,
			onTilePlaced = function() end,
			onPass = function() end,
			onBoude = function() end,
			onInvalidTap = function() end,
			onRoundEnd = function() end,
			onMatchEnd = function() end,
		},
		onChanged = function(model)
			h.model = model
		end,
	})
	h.gameTable = GameService.new({
		tableId = "T1",
		config = RulesConfig.get(),
		deck = TileDefs.createDeck(6),
		rulesEngine = RulesEngine,
		botAI = BotAI,
		botLevel = "normal",
		rng = makeRng(11),
		now = clock.now,
		schedule = clock.schedule,
		send = function(player: any, view: GameService.ClientView)
			if player.userId == 1 then
				h.client.onGameState(view :: any)
			end
		end,
		getFinisher = function(): string?
			return "tonton_dunk"
		end,
		finisherPlan = plan,
	})
	h.gameTable.addPlayer({ userId = 1 }, 1, "Moi")
	return h
end

-- Avance jusqu'à ce que le premier domino soit posé.
local function untilChainStarted(h: Harness)
	for _ = 1, 200 do
		local state = h.gameTable.getState()
		if state and #state.chain > 0 and h.gameTable.getPhase() == "Playing" then
			return
		end
		h.clock.step()
	end
	error("la partie n'a pas commencé")
end

test("refusé hors partie et pour un joueur absent de la table", function()
	local h = newTable()
	expect(h.gameTable.debugFinisher(1), false, "en attente de joueurs")
	expect(h.gameTable.debugFinisher(99), false, "pas à cette table")
end)

test("préparé : un seul domino jouable, score qui fait gagner, c'est mon tour, jauge à l'écran", function()
	local h = newTable()
	untilChainStarted(h)
	expect(h.gameTable.debugFinisher(1), true, "prêt")
	local state = assert(h.gameTable.getState(), "partie")
	local seat = assert(h.gameTable.getSeatOf(1), "assis")
	expect(#state.hands[seat], 1, "un seul domino")
	expect(state.scores[seat], state.config.winsToMatch - 1, "à une manche de gagner")
	expect(state.currentPlayer, seat, "mon tour")
	expect(#RulesEngine.getLegalMoves(state) > 0, true, "jouable")
	local model = assert(h.model, "modèle")
	expect(model.finisher, true, "jauge du coup final")
end)

test("jouer avec la jauge réussie : partie gagnée et table cassée chez moi", function()
	local h = newTable()
	untilChainStarted(h)
	assert(h.gameTable.debugFinisher(1), "prêt")
	local model = assert(h.model, "modèle")
	local tileId = model.hand[1].id
	h.client.tapTile(tileId, Finisher.powerFor((Finisher.ZONE_MIN + Finisher.ZONE_MAX) / 2))
	if (h.model :: GameClient.DisplayModel).sideChoice then
		h.client.chooseSide("right")
	end
	local after = assert(h.model, "modèle")
	expect(h.gameTable.getPhase(), "MatchEnd", "partie finie")
	expect(after.tableBreak, true, "table cassée")
	expect(after.breakSeat, assert(h.gameTable.getSeatOf(1), "assis"), "par moi")
end)

test("cinématique longue : le serveur l'annonce et la partie suivante attend qu'elle finisse", function()
	local asked: { number }? = nil
	local h = newTable(function(finisherId: string?, viewers: { number }): (string, number)
		expect(finisherId, "tonton_dunk", "le coup final du gagnant")
		asked = viewers
		return "long", 17
	end)
	untilChainStarted(h)
	assert(h.gameTable.debugFinisher(1), "prêt")
	h.client.tapTile((assert(h.model, "modèle")).hand[1].id, 1)
	if (h.model :: GameClient.DisplayModel).sideChoice then
		h.client.chooseSide("right")
	end
	local model = assert(h.model, "modèle")
	expect(model.breakLong, true, "version longue chez le client")
	expect(model.breakFinisher, "tonton_dunk", "le bon coup final")
	expect(#(assert(asked, "plan demandé")), 1, "un seul humain à la table")
	local base = GameService.DEFAULT_SETTINGS.matchEndSeconds
	h.clock.advance(base + 16)
	expect(h.gameTable.getPhase(), "MatchEnd", "toujours la fin de partie : la cinématique n'est pas finie")
	h.clock.advance(1.5)
	assert(h.gameTable.getPhase() ~= "MatchEnd", "puis la suite")
end)

test("sans coup final réussi : fin de partie normale, aucune version annoncée", function()
	local h = newTable(function(): (string, number)
		error("ne doit pas être appelé")
	end)
	untilChainStarted(h)
	assert(h.gameTable.debugFinisher(1), "prêt")
	h.client.tapTile((assert(h.model, "modèle")).hand[1].id, 0.5) -- jauge ratée
	if (h.model :: GameClient.DisplayModel).sideChoice then
		h.client.chooseSide("right")
	end
	local model = assert(h.model, "modèle")
	expect(model.tableBreak, false, "la table tient")
	expect(model.breakLong, false, "pas de version")
	h.clock.advance(GameService.DEFAULT_SETTINGS.matchEndSeconds + 0.5)
	assert(h.gameTable.getPhase() ~= "MatchEnd", "fin de partie à la durée normale")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
