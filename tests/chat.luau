--!strict
-- Tests de la tchatche sous Lune : lune run tests/chat
-- Phrases prédéfinies, anti-spam serveur, diffusion aux seuls joueurs de la table.

local process = require("@lune/process")
local BotAI = require("../src/shared/Bot/BotAI")
local ChatService = require("../src/server/ChatService")
local EffectsConfig = require("../src/client/Controllers/EffectsConfig")
local GameService = require("../src/server/GameService")
local Lobby = require("../src/server/Lobby")
local QuickChat = require("../src/shared/QuickChat")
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

print("Phrases")

test("8 à 12 phrases, identifiants uniques et simples, textes remplis", function()
	local count = #QuickChat.PHRASES
	assert(count >= 8 and count <= 12, `nombre de phrases : {count}`)
	local seen: { [string]: boolean } = {}
	for _, phrase in QuickChat.PHRASES do
		assert(string.match(phrase.id, "^[a-z0-9]+$") ~= nil, `identifiant non ASCII simple : {phrase.id}`)
		assert(not seen[phrase.id], `identifiant en double : {phrase.id}`)
		seen[phrase.id] = true
		assert(#phrase.text > 0 and #phrase.meaning > 0, `texte vide : {phrase.id}`)
		expect(QuickChat.get(phrase.id), phrase, `retrouvée par son identifiant ({phrase.id})`)
	end
end)

test("garde-fou : aucun mot interdit (alcool, vulgarité connue)", function()
	-- liste à compléter si besoin ; vérifiée sur le créole et le français
	local forbidden = { "rhum", "punch", "ti-punch", "bière", "tchou", "bonda", "kouni", "manman'w", "salope" }
	for _, phrase in QuickChat.PHRASES do
		local all = string.lower(`{phrase.text} {phrase.meaning}`)
		for _, word in forbidden do
			assert(string.find(all, word, 1, true) == nil, `« {word} » dans la phrase {phrase.id}`)
		end
	end
end)

test("chaque phrase a son emplacement de voix, et chaque voix une phrase", function()
	for _, phrase in QuickChat.PHRASES do
		assert(EffectsConfig.CHAT_VOICE_IDS[phrase.id] ~= nil, `voix manquante : {phrase.id}`)
	end
	for id, soundId in EffectsConfig.CHAT_VOICE_IDS do
		assert(QuickChat.get(id) ~= nil, `voix sans phrase : {id}`)
		assert(soundId == "" or EffectsConfig.toAssetId(soundId) ~= nil, `SoundId invalide : {id}`)
	end
end)

test("identifiants inconnus ou mal formés : refusés", function()
	for _, value in { nil, 3, "", "BONJOU", "bonjou ", "insulte", {} } :: { any } do
		expect(QuickChat.get(value), nil, `valeur {tostring(value)}`)
	end
end)

print("Anti-spam serveur")

local function newChat(): (ChatService.ChatService, VirtualClock.Clock)
	local clock = VirtualClock.new()
	local chat = ChatService.new({
		now = clock.now,
		isKnownPhrase = function(id: string): boolean
			return QuickChat.get(id) ~= nil
		end,
	})
	return chat, clock
end

test("phrase connue acceptée ; requêtes invalides refusées", function()
	local chat, clock = newChat()
	expect(chat.handle(1, { phraseId = "bonjou" }), "bonjou", "acceptée")
	clock.advance(10)
	for _, payload in { nil, "bonjou", { phraseId = "inconnue" }, { phraseId = 5 }, { text = "libre" } } :: { any } do
		expect(chat.handle(1, payload), nil, `payload {tostring(payload)}`)
	end
	expect(chat.handle(1, { phraseId = string.rep("a", 5000) }), nil, "identifiant énorme")
end)

test("2,5 s minimum entre deux phrases d'un même joueur, pas entre joueurs différents", function()
	local chat, clock = newChat()
	expect(chat.handle(1, { phraseId = "misa" }), "misa", "première")
	clock.advance(ChatService.MIN_INTERVAL - 0.1)
	expect(chat.handle(1, { phraseId = "misa" }), nil, "trop tôt")
	expect(chat.handle(2, { phraseId = "misa" }), "misa", "autre joueur")
	clock.advance(0.2)
	expect(chat.handle(1, { phraseId = "misa" }), "misa", "après le délai")
end)

test("6 phrases au plus sur 30 s", function()
	local chat, clock = newChat()
	local accepted = 0
	for _ = 1, 10 do
		if chat.handle(1, { phraseId = "ayayay" }) then
			accepted += 1
		end
		clock.advance(ChatService.MIN_INTERVAL)
	end
	expect(accepted, ChatService.BURST_MAX, "plafonné")
	clock.advance(ChatService.BURST_WINDOW)
	expect(chat.handle(1, { phraseId = "ayayay" }), "ayayay", "de nouveau possible")
end)

print("Diffusion à la table")

test("la bulle va aux humains connectés de la table, pas aux autres tables ni aux absents", function()
	local clock = VirtualClock.new()
	local rng = makeRng(3)
	local lobby = Lobby.new({
		createTable = function(options)
			return GameService.new({
				tableId = options.tableId,
				config = RulesConfig.get("Martinique"),
				deck = TileDefs.createDeck(6),
				rulesEngine = RulesEngine,
				botAI = BotAI,
				botLevel = "normal",
				rng = rng,
				now = clock.now,
				schedule = clock.schedule,
				send = function() end,
				onClosed = options.onClosed,
				autoFill = not options.isPrivate,
			})
		end,
		send = function() end,
		rng = rng,
		now = clock.now,
		maxTables = 6,
	})
	for userId = 1, 4 do
		lobby.playerJoined({ userId = userId }, userId, `Joueur {userId}`)
		clock.advance(0.5)
		lobby.handleRequest(userId, { action = "play" })
	end
	clock.advance(2) -- distribution terminée à la table pleine
	lobby.playerLeft(3) -- absent : un bot joue pour lui

	local gameTable = assert(lobby.getTable(1), "table du joueur 1")
	local reached: { number } = {}
	gameTable.forEachHuman(function(player: any)
		table.insert(reached, player.userId)
	end)
	table.sort(reached)
	expect(table.concat(reached, ","), "1,2", "joueurs 1 et 2 seulement")
	expect(gameTable.getSeatOf(2) ~= nil, true, "siège de l'auteur connu")
	expect(lobby.getTable(4) ~= gameTable, true, "le joueur 4 est à une autre table")
end)

print("Regards (tête qui tourne)")

test("regard : validé, borné comme un cou, arrondi, 8 par seconde au plus, seulement pour un joueur assis", function()
	local clock = VirtualClock.new()
	local gameTable = GameService.new({
		tableId = "T1",
		config = RulesConfig.get("Martinique"),
		deck = TileDefs.createDeck(6),
		rulesEngine = RulesEngine,
		botAI = BotAI,
		botLevel = "normal",
		rng = makeRng(4),
		now = clock.now,
		schedule = clock.schedule,
		send = function() end,
	})
	gameTable.addPlayer({ userId = 1 }, 1, "Moi")
	local seat = assert(gameTable.getSeatOf(1), "assis")
	local update = assert(gameTable.handleLook(1, { yaw = 30.4, pitch = -12.6 }), "accepté")
	expect(update.seat, seat, "siège")
	expect(update.yaw, 30, "arrondi")
	expect(update.pitch, -13, "arrondi")
	local wild = assert(gameTable.handleLook(1, { yaw = 999, pitch = -999 }), "borné")
	expect(wild.yaw, GameService.LOOK_YAW_LIMIT, "pas plus loin qu'un cou")
	expect(wild.pitch, -GameService.LOOK_PITCH_LIMIT, "pas plus bas")
	for _, bad in
		{ nil, "haut", { yaw = 0 / 0, pitch = 0 }, { yaw = math.huge, pitch = 0 }, { yaw = "1", pitch = 2 } } :: { any }
	do
		expect(gameTable.handleLook(1, bad), nil, "refusé")
	end
	expect(gameTable.handleLook(99, { yaw = 1, pitch = 1 }), nil, "pas à cette table")
	local accepted = 2 -- déjà deux dans la même seconde
	for _ = 1, 20 do
		if gameTable.handleLook(1, { yaw = 5, pitch = 5 }) then
			accepted += 1
		end
	end
	expect(accepted, GameService.LOOK_MAX_PER_SECOND, "8 par seconde au plus")
	clock.advance(1.01)
	expect(gameTable.handleLook(1, { yaw = 5, pitch = 5 }) ~= nil, true, "de nouveau possible")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
