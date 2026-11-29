--!strict
-- Tests du salon sous Lune : lune run tests/lobby
-- Lobby avec de vraies tables (GameService) et une horloge virtuelle.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local GameService = require("../src/server/GameService")
local Lobby = require("../src/server/Lobby")
local LobbyClient = require("../src/client/Controllers/LobbyClient")
local RulesConfig = require("../src/shared/Rules/RulesConfig")
local RulesEngine = require("../src/shared/Rules/RulesEngine")
local TileDefs = require("../src/shared/Rules/TileDefs")
local VirtualClock = require("./lib/VirtualClock")
local makeRng = require("./lib/Rng")

local SETTINGS = GameService.DEFAULT_SETTINGS
local DECK = TileDefs.createDeck(6)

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

type Player = {
	userId: number,
	lobbyStates: { Lobby.LobbyState },
	views: number,
}

type Harness = {
	clock: VirtualClock.Clock,
	lobby: Lobby.Lobby,
	tables: { [string]: GameService.GameTable },
	players: { [number]: Player },
}

local function newHarness(maxTables: number?, preset: string?): Harness
	local clock = VirtualClock.new()
	local rng = makeRng(42)
	local h: Harness = { clock = clock, lobby = nil :: any, tables = {}, players = {} }
	h.lobby = Lobby.new({
		createTable = function(options)
			local gameTable = GameService.new({
				tableId = options.tableId,
				config = RulesConfig.get(preset or "Martinique"),
				deck = DECK,
				rulesEngine = RulesEngine,
				botAI = BotAI,
				botLevel = "normal",
				rng = rng,
				now = clock.now,
				schedule = clock.schedule,
				send = function(player)
					(player :: Player).views += 1
				end,
				onClosed = function()
					h.tables[options.tableId] = nil
					options.onClosed()
				end,
				autoFill = not options.isPrivate,
			})
			h.tables[options.tableId] = gameTable
			return gameTable
		end,
		send = function(player, state)
			table.insert((player :: Player).lobbyStates, state)
		end,
		rng = rng,
		now = clock.now,
		maxTables = maxTables or 6,
	})
	return h
end

local function join(h: Harness, userId: number): Player
	local player: Player = { userId = userId, lobbyStates = {}, views = 0 }
	h.players[userId] = player
	h.lobby.playerJoined(player, userId, `Joueur {userId}`)
	return player
end

local function lastState(player: Player): Lobby.LobbyState
	return assert(player.lobbyStates[#player.lobbyStates], "aucun état de salon reçu")
end

-- Envoie une requête en laissant passer le plafond de requêtes.
local function request(h: Harness, userId: number, payload: any): boolean
	h.clock.advance(0.4)
	return h.lobby.handleRequest(userId, payload)
end

local function phaseOf(h: Harness, userId: number): string?
	local gameTable = h.lobby.getTable(userId) :: any
	return if gameTable then gameTable.getPhase() else nil
end

print("Bouton Jouer")

test("à l'arrivée : menu, aucune table", function()
	local h = newHarness()
	local player = join(h, 1)
	expect(lastState(player).status, "menu", "statut")
	expect(h.lobby.getTableCount(), 0, "tables")
end)

test("Jouer : assis tout de suite, puis les suivants rejoignent la même table", function()
	local h = newHarness()
	for userId = 1, 3 do
		join(h, userId)
		expect(request(h, userId, { action = "play" }), true, `joueur {userId}`)
		expect(lastState(h.players[userId]).status, "seated", "assis")
		expect(lastState(h.players[userId]).isPrivate, false, "table publique")
	end
	expect(h.lobby.getTableCount(), 1, "une seule table")
	expect(phaseOf(h, 1), "Dealing", "table pleine : la partie démarre")
	join(h, 4)
	expect(request(h, 4, { action = "play" }), true, "quatrième joueur")
	expect(h.lobby.getTableCount(), 2, "nouvelle table pour le 4e")
end)

test("règle par défaut, tables à 4 chaises : 4 humains à la même table, le 5e sur une nouvelle", function()
	local h = newHarness(nil, RulesConfig.DEFAULT_PRESET)
	for userId = 1, 4 do
		join(h, userId)
		expect(request(h, userId, { action = "play" }), true, `joueur {userId}`)
	end
	expect(h.lobby.getTableCount(), 1, "une seule table")
	expect(phaseOf(h, 1), "Dealing", "4 joueurs : la partie démarre")
	join(h, 5)
	expect(request(h, 5, { action = "play" }), true, "cinquième joueur")
	expect(h.lobby.getTableCount(), 2, "nouvelle table pour le 5e")
end)

test("Jouer seul : bots ajoutés après 10 s", function()
	local h = newHarness()
	join(h, 1)
	request(h, 1, { action = "play" })
	h.clock.advance(SETTINGS.botFillSeconds - 0.5)
	expect(phaseOf(h, 1), "Waiting", "avant 10 s")
	h.clock.advance(1)
	expect(phaseOf(h, 1), "Dealing", "après 10 s")
end)

test("serveur plein : erreur claire, pas de table en trop", function()
	local h = newHarness(1)
	for userId = 1, 3 do
		join(h, userId)
		request(h, userId, { action = "play" })
	end
	join(h, 4)
	expect(request(h, 4, { action = "play" }), false, "refusé")
	expect(lastState(h.players[4]).error, "server_full", "erreur")
	expect(lastState(h.players[4]).status, "menu", "reste au menu")
	expect(h.lobby.getTableCount(), 1, "toujours une table")
end)

test("déjà assis : Jouer ou créer une table est refusé", function()
	local h = newHarness()
	join(h, 1)
	request(h, 1, { action = "play" })
	expect(request(h, 1, { action = "play" }), false, "Jouer deux fois")
	expect(request(h, 1, { action = "createPrivate" }), false, "créer une table")
	expect(h.lobby.getTableCount(), 1, "une table")
end)

print("Tables privées")

test("créer : code de 4 caractères lisibles, créateur assis, pas de bots automatiques", function()
	local h = newHarness()
	local owner = join(h, 1)
	expect(request(h, 1, { action = "createPrivate" }), true, "créée")
	local state = lastState(owner)
	expect(state.status, "seated", "assis")
	expect(state.isPrivate, true, "privée")
	expect(state.isOwner, true, "créateur")
	local code = assert(state.code, "code")
	expect(Lobby.normalizeCode(code), code, "code valide")
	h.clock.advance(SETTINGS.botFillSeconds * 3)
	expect(phaseOf(h, 1), "Waiting", "attend les amis, sans bots")
end)

test("Jouer ne mène jamais à une table privée", function()
	local h = newHarness()
	join(h, 1)
	request(h, 1, { action = "createPrivate" })
	join(h, 2)
	request(h, 2, { action = "play" })
	expect(h.lobby.getTable(2) ~= h.lobby.getTable(1), true, "tables différentes")
	expect(lastState(h.players[2]).isPrivate, false, "table publique")
end)

test("rejoindre avec le code : minuscules et espaces acceptés", function()
	local h = newHarness()
	local owner = join(h, 1)
	request(h, 1, { action = "createPrivate" })
	local code = assert(lastState(owner).code, "code")
	local friend = join(h, 2)
	local typed = ` {string.lower(string.sub(code, 1, 2))} {string.sub(code, 3)} `
	expect(request(h, 2, { action = "joinPrivate", code = typed }), true, "rejoint")
	expect(h.lobby.getTable(2), h.lobby.getTable(1), "même table")
	expect(lastState(friend).code, code, "voit le code")
	expect(lastState(friend).isOwner, false, "pas créateur")
end)

test("codes faux : erreurs claires, rien ne casse", function()
	local h = newHarness()
	local player = join(h, 1)
	expect(request(h, 1, { action = "joinPrivate", code = "AB" }), false, "trop court")
	expect(lastState(player).error, "invalid_code", "invalide")
	expect(request(h, 1, { action = "joinPrivate", code = "O0I1" }), false, "caractères exclus")
	expect(lastState(player).error, "invalid_code", "invalide")
	expect(request(h, 1, { action = "joinPrivate", code = "ZZZZ" }), false, "inconnu")
	expect(lastState(player).error, "code_not_found", "introuvable")
	expect(request(h, 1, { action = "joinPrivate", code = 1234 }), false, "nombre")
	expect(request(h, 1, { action = "joinPrivate", code = string.rep("A", 5000) }), false, "énorme")
	expect(lastState(player).status, "menu", "reste au menu")
end)

test("table privée pleine ou partie lancée : refusée", function()
	local h = newHarness()
	local owner = join(h, 1)
	request(h, 1, { action = "createPrivate" })
	local code = assert(lastState(owner).code, "code")
	for userId = 2, 3 do
		join(h, userId)
		request(h, userId, { action = "joinPrivate", code = code })
	end
	expect(phaseOf(h, 1), "Dealing", "pleine : démarre")
	local late = join(h, 4)
	expect(request(h, 4, { action = "joinPrivate", code = code }), false, "refusé")
	expect(lastState(late).error, "table_unavailable", "erreur")
end)

test("lancer avec des bots : réservé au créateur", function()
	local h = newHarness()
	local owner = join(h, 1)
	request(h, 1, { action = "createPrivate" })
	local code = assert(lastState(owner).code, "code")
	join(h, 2)
	request(h, 2, { action = "joinPrivate", code = code })
	expect(request(h, 2, { action = "start" }), false, "un invité ne lance pas")
	expect(phaseOf(h, 1), "Waiting", "toujours en attente")
	expect(request(h, 1, { action = "start" }), true, "le créateur lance")
	expect(phaseOf(h, 1), "Dealing", "partie lancée, place vide prise par un bot")
	expect(request(h, 1, { action = "start" }), false, "déjà lancée")
end)

test("lancer une table publique : refusé (les bots arrivent seuls)", function()
	local h = newHarness()
	join(h, 1)
	request(h, 1, { action = "play" })
	expect(request(h, 1, { action = "start" }), false, "refusé")
end)

test("le créateur part : un autre joueur peut lancer", function()
	local h = newHarness()
	local owner = join(h, 1)
	request(h, 1, { action = "createPrivate" })
	local code = assert(lastState(owner).code, "code")
	local friend = join(h, 2)
	request(h, 2, { action = "joinPrivate", code = code })
	request(h, 1, { action = "leave" })
	expect(lastState(friend).isOwner, true, "nouveau créateur")
	expect(request(h, 2, { action = "start" }), true, "il peut lancer")
end)

test("table privée vide : fermée, son code ne marche plus", function()
	local h = newHarness()
	local owner = join(h, 1)
	request(h, 1, { action = "createPrivate" })
	local code = assert(lastState(owner).code, "code")
	request(h, 1, { action = "leave" })
	expect(h.lobby.getTableCount(), 0, "table fermée")
	join(h, 2)
	expect(request(h, 2, { action = "joinPrivate", code = code }), false, "code libéré")
	expect(lastState(h.players[2]).error, "code_not_found", "introuvable")
end)

test("cent tables privées successives : codes tous différents tant qu'elles existent", function()
	local h = newHarness(100)
	local seen: { [string]: boolean } = {}
	for userId = 1, 100 do
		local player = join(h, userId)
		request(h, userId, { action = "createPrivate" })
		local code = assert(lastState(player).code, "code")
		assert(not seen[code], `code en double : {code}`)
		seen[code] = true
	end
end)

print("Quitter, déconnexion, requêtes invalides")

test("quitter en partie : retour au menu, un bot prend la place sans la garder", function()
	local h = newHarness()
	for userId = 1, 3 do
		join(h, userId)
		request(h, userId, { action = "play" })
	end
	local gameTable = h.lobby.getTable(1) :: any
	h.clock.advance(SETTINGS.dealSeconds)
	expect(request(h, 1, { action = "leave" }), true, "quitte")
	expect(lastState(h.players[1]).status, "menu", "au menu")
	expect(gameTable.hasReservedSeat(1), false, "place non réservée")
	expect(gameTable.getPhase(), "Playing", "la partie continue")
	expect(request(h, 1, { action = "play" }), true, "peut rejouer ailleurs")
	expect(h.lobby.getTable(1) ~= gameTable, true, "autre table")
end)

test("déconnexion puis retour avant 60 s : reprise de sa place", function()
	local h = newHarness()
	for userId = 1, 3 do
		join(h, userId)
		request(h, userId, { action = "play" })
	end
	local gameTable = h.lobby.getTable(2)
	h.clock.advance(SETTINGS.dealSeconds)
	h.lobby.playerLeft(2)
	h.clock.advance(20)
	local back = join(h, 2)
	expect(lastState(back).status, "seated", "assis directement")
	expect(h.lobby.getTable(2), gameTable, "même table")
end)

test("requêtes invalides : ignorées sans erreur", function()
	local h = newHarness()
	join(h, 1)
	for _, payload in
		{ nil, "play", 5, true, {}, { action = "jouer" }, { action = 1 }, { action = "start" } } :: { any }
	do
		expect(request(h, 1, payload), false, `payload {tostring(payload)}`)
	end
	expect(request(h, 99, { action = "play" }), false, "joueur inconnu")
	expect(request(h, 1, { action = "leave" }), false, "quitter sans être assis")
	expect(h.lobby.getTableCount(), 0, "aucune table créée")
end)

test("plafond de requêtes : 3 par seconde", function()
	local h = newHarness()
	local player = join(h, 1)
	h.clock.advance(1)
	for _ = 1, Lobby.MAX_REQUESTS_PER_SECOND do
		h.lobby.handleRequest(1, { action = "joinPrivate", code = "ZZZZ" })
	end
	local before = #player.lobbyStates
	expect(h.lobby.handleRequest(1, { action = "play" }), false, "4e requête dans la seconde")
	expect(#player.lobbyStates, before, "aucune réponse")
	h.clock.advance(1)
	expect(h.lobby.handleRequest(1, { action = "play" }), true, "après une seconde")
end)

print("Client du salon")

type ClientHarness = {
	clock: VirtualClock.Clock,
	client: LobbyClient.LobbyClient,
	sent: { LobbyClient.LobbyPayload },
	model: LobbyClient.LobbyModel?,
}

local function newClient(): ClientHarness
	local clock = VirtualClock.new()
	local h: ClientHarness = { clock = clock, client = nil :: any, sent = {}, model = nil }
	h.client = LobbyClient.new({
		send = function(payload)
			table.insert(h.sent, payload)
		end,
		schedule = clock.schedule,
		onChanged = function(model)
			h.model = model
		end,
	})
	return h
end

local SEATED_PRIVATE_OWNER: LobbyClient.LobbyState =
	{ status = "seated", isPrivate = true, code = "K7PX", isOwner = true, error = nil }

test("menu au départ ; Jouer envoie une seule requête jusqu'à la réponse", function()
	local h = newClient()
	expect(h.client.getModel().screen, "menu", "menu")
	expect(h.client.play(), true, "Jouer")
	expect(h.sent[1].action, "play", "requête")
	expect((assert(h.model, "modèle")).busy, true, "en attente")
	expect(h.client.play(), false, "double clic")
	expect(#h.sent, 1, "une seule requête")
	h.client.onLobbyState({ status = "seated", isPrivate = false, code = nil, isOwner = false, error = nil })
	local model = assert(h.model, "modèle")
	expect(model.screen, "table", "à table")
	expect(model.busy, false, "débloqué")
	expect(model.isPrivate, false, "publique")
end)

test("sans réponse du serveur : boutons débloqués après 3 s", function()
	local h = newClient()
	h.client.createPrivate()
	h.clock.advance(LobbyClient.BUSY_TIMEOUT_SECONDS + 0.1)
	expect((assert(h.model, "modèle")).busy, false, "débloqué")
	expect(h.client.createPrivate(), true, "nouvel essai possible")
end)

test("code tapé : nettoyé avant envoi ; longueur fausse refusée sur place", function()
	local h = newClient()
	expect(h.client.joinPrivate(" k7 px "), true, "envoyé")
	expect(h.sent[1].action, "joinPrivate", "action")
	expect(h.sent[1].code, "K7PX", "code nettoyé")
	h.client.onLobbyState({ status = "menu", isPrivate = false, code = nil, isOwner = false, error = "code_not_found" })
	expect((assert(h.model, "modèle")).errorText, LobbyClient.ERROR_TEXTS.code_not_found, "erreur serveur affichée")
	expect(h.client.joinPrivate("AB"), false, "trop court")
	expect(#h.sent, 1, "rien envoyé")
	expect((assert(h.model, "modèle")).errorText, LobbyClient.ERROR_TEXTS.invalid_code, "erreur locale")
end)

test("toutes les erreurs du serveur ont un texte en français", function()
	for _, err in { "server_full", "invalid_code", "code_not_found", "table_unavailable" } :: { LobbyClient.LobbyError } do
		local text = LobbyClient.ERROR_TEXTS[err]
		assert(type(text) == "string" and #text > 10, `texte manquant pour {err}`)
	end
end)

test("table privée : code affiché, Lancer seulement pour le créateur et en attente", function()
	local h = newClient()
	h.client.onLobbyState(SEATED_PRIVATE_OWNER)
	local model = assert(h.model, "modèle")
	expect(model.code, "K7PX", "code affiché")
	expect(model.canStart, true, "peut lancer")
	expect(h.client.start(), true, "Lancer")
	expect(h.sent[1].action, "start", "requête")
	h.client.onTablePhase("Dealing")
	model = assert(h.model, "modèle")
	expect(model.canStart, false, "partie lancée")
	expect(model.busy, false, "débloqué par le début de partie")
	expect(h.client.start(), false, "plus de Lancer")

	local guest = newClient()
	guest.client.onLobbyState({ status = "seated", isPrivate = true, code = "K7PX", isOwner = false, error = nil })
	expect((assert(guest.model, "modèle")).canStart, false, "un invité ne lance pas")
	expect(guest.client.start(), false, "refusé")
end)

test("quitter : seulement assis ; retour au menu à la réponse", function()
	local h = newClient()
	expect(h.client.leave(), false, "pas assis")
	h.client.onLobbyState(SEATED_PRIVATE_OWNER)
	expect(h.client.leave(), true, "quitte")
	expect(h.sent[1].action, "leave", "requête")
	h.client.onLobbyState({ status = "menu", isPrivate = false, code = nil, isOwner = false, error = nil })
	local model = assert(h.model, "modèle")
	expect(model.screen, "menu", "menu")
	expect(model.code, nil, "plus de code")
	expect(h.client.play(), true, "peut rejouer")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
