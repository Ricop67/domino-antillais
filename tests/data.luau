--!strict
-- Tests des données joueur sous Lune : lune run tests/data
-- PlayerStats (stats, pièces, validation des réglages) et PlayerDataClient (réglages sauvegardés, résumé).

local process = require("@lune/process")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local ClothCatalog = require("../src/shared/ClothCatalog")
local PlayerDataClient = require("../src/client/Controllers/PlayerDataClient")
local PlayerStats = require("../src/server/PlayerStats")
local VirtualClock = require("./lib/VirtualClock")

local REWARDS = PlayerStats.REWARDS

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

print("Stats et pièces")

test("profil neuf : tout à zéro, réglages par défaut, une nouvelle table à chaque fois", function()
	local data = PlayerStats.template()
	expect(data.coins, 0, "pièces")
	for key, value in data.stats do
		expect(value, 0, key)
	end
	expect(data.settings.viewMode, "3d", "affichage")
	expect(data.settings.viewModeChosen, false, "choix du joueur")
	data.coins = 99
	expect(PlayerStats.template().coins, 0, "modèle non partagé")
end)

test("résultat par joueur : gagnant, cochons, manches, capot", function()
	-- siège 1 gagne 3-0-0 (capot), sièges 2 et 3 cochons ; seul le siège 3 est un bot
	local infos = PlayerStats.matchInfos(
		{ winner = 1, cochons = { 2, 3 }, capot = true },
		{ [1] = 101, [2] = 102 },
		{ 3, 0, 0 }
	)
	local winner = assert(infos[101], "gagnant")
	expect(winner.won, true, "gagné")
	expect(winner.roundsWon, 3, "manches")
	expect(winner.cochonsInflicted, 2, "cochons infligés")
	expect(winner.capot, true, "capot")
	local loser = assert(infos[102], "perdant")
	expect(loser.won, false, "perdu")
	expect(loser.isCochon, true, "cochon")
	expect(loser.capot, false, "le capot n'est qu'au gagnant")
	local count = 0
	for _ in infos do
		count += 1
	end
	expect(count, 2, "les bots ne comptent pas")
end)

test("victoire avec capot : stats et pièces", function()
	local data = PlayerStats.template()
	local gained = PlayerStats.recordMatch(
		data,
		{ won = true, roundsWon = 3, isCochon = false, cochonsInflicted = 2, capot = true }
	)
	local expected = REWARDS.matchPlayed + 3 * REWARDS.roundWon + REWARDS.matchWon + REWARDS.capot
	expect(gained, expected, "pièces gagnées")
	expect(data.coins, expected, "solde")
	expect(data.stats.matchesPlayed, 1, "parties jouées")
	expect(data.stats.matchesWon, 1, "victoires")
	expect(data.stats.roundsWon, 3, "manches")
	expect(data.stats.cochonsInflicted, 2, "cochons infligés")
	expect(data.stats.capots, 1, "capots")
	expect(data.stats.cochonsSuffered, 0, "cochons subis")
end)

test("défaite en cochon : on gagne quand même un peu en jouant", function()
	local data = PlayerStats.template()
	data.coins = 50
	local gained = PlayerStats.recordMatch(
		data,
		{ won = false, roundsWon = 0, isCochon = true, cochonsInflicted = 0, capot = false }
	)
	expect(gained, REWARDS.matchPlayed, "pièces de participation")
	expect(data.coins, 50 + REWARDS.matchPlayed, "les pièces ne baissent jamais")
	expect(data.stats.cochonsSuffered, 1, "cochon subi")
	expect(data.stats.matchesWon, 0, "pas de victoire")
end)

test("toutes les récompenses sont positives (rien ne se perd, rien ne se mise)", function()
	for name, amount in REWARDS do
		assert(type(amount) == "number" and amount > 0, `récompense {name}`)
	end
end)

print("Réglages envoyés par le client")

local VALID = {
	viewMode = "2d",
	viewModeChosen = true,
	effectsEnabled = false,
	shakeLevel = "off",
	soundEnabled = true,
	tutorialSeen = true,
	cloth = "lanme",
}

test("réglages valides : recopiés tels quels", function()
	local settings = assert(PlayerStats.validateSettings(VALID, ClothCatalog.BY_ID), "valides")
	for key, value in VALID do
		expect((settings :: any)[key], value, key)
	end
end)

test("réglages invalides : refusés en entier", function()
	local function with(key: string, value: any): any
		local copy = table.clone(VALID) :: any
		copy[key] = value
		return copy
	end
	local bad: { any } = {
		with("viewMode", "4d"),
		with("viewMode", 3),
		with("shakeLevel", "max"),
		with("effectsEnabled", "oui"),
		with("soundEnabled", 1),
		with("viewModeChosen", nil),
		with("tutorialSeen", "oui"),
		with("cloth", "nappe-inconnue"),
		with("cloth", 7),
		with("cloth", nil),
	}
	for index, payload in bad do
		expect(PlayerStats.validateSettings(payload, ClothCatalog.BY_ID), nil, `cas {index}`)
	end
	expect(PlayerStats.validateSettings(nil, ClothCatalog.BY_ID), nil, "nil")
	expect(PlayerStats.validateSettings("3d", ClothCatalog.BY_ID), nil, "texte")
end)

test("champs en trop ignorés, jamais recopiés dans la sauvegarde", function()
	local payload = table.clone(VALID) :: any
	payload.coins = 1000000
	local settings = assert(PlayerStats.validateSettings(payload, ClothCatalog.BY_ID), "valides")
	expect((settings :: any).coins, nil, "pièces ignorées")
end)

test("vue envoyée au client : une copie, pas la sauvegarde", function()
	local data = PlayerStats.template()
	local public = PlayerStats.publicView(data, 15)
	public.stats.matchesWon = 99
	public.settings.viewMode = "2d"
	expect(data.stats.matchesWon, 0, "stats intactes")
	expect(data.settings.viewMode, "3d", "réglages intacts")
	expect(public.gained, 15, "pièces gagnées")
end)

print("Nappes madras")

test("catalogue des nappes : identifiants uniques, noms, couleurs et bandes valides", function()
	assert(#ClothCatalog.LIST >= 2, "au moins deux nappes au choix")
	local seen = {}
	local function validColor(rgb: { number }, label: string)
		expect(#rgb, 3, `{label} : r, g, b`)
		for _, value in rgb do
			assert(value >= 0 and value <= 255 and value == math.floor(value), `{label} : composante {value}`)
		end
	end
	for _, cloth in ClothCatalog.LIST do
		assert(not seen[cloth.id], `identifiant en double : {cloth.id}`)
		seen[cloth.id] = true
		assert(#cloth.id > 0 and #cloth.id <= 32, `identifiant trop long : {cloth.id}`)
		assert(#cloth.name > 0 and #cloth.description > 0, `nom ou description vide : {cloth.id}`)
		assert(ClothCatalog.BY_ID[cloth.id] == cloth, `index : {cloth.id}`)
		validColor(cloth.base, cloth.id)
		assert(#cloth.bands >= 3, `{cloth.id} : trop peu de bandes pour un madras`)
		for index, band in cloth.bands do
			local label = `{cloth.id} bande {index}`
			validColor(band.color, label)
			assert(band.width > 0, `{label} : largeur`)
			assert(band.offset >= 0 and band.offset + band.width <= cloth.repeatPixels, `{label} : sort du motif`)
			assert(band.transparency >= 0 and band.transparency < 1, `{label} : transparence`)
		end
	end
end)

test("nappe par défaut identique partout ; inconnue = défaut ; le bouton fait le tour de toutes", function()
	expect(ClothCatalog.isValid(ClothCatalog.DEFAULT_ID), true, "défaut existe")
	expect(PlayerStats.DEFAULT_CLOTH, ClothCatalog.DEFAULT_ID, "serveur")
	expect(PlayerStats.template().settings.cloth, ClothCatalog.DEFAULT_ID, "nouveau joueur")
	expect(ClientSettings.DEFAULTS.cloth, ClothCatalog.DEFAULT_ID, "client")
	expect(ClothCatalog.get("nappe-inconnue").id, ClothCatalog.DEFAULT_ID, "inconnue")
	expect(ClothCatalog.get(nil).id, ClothCatalog.DEFAULT_ID, "nil")
	expect(ClothCatalog.isValid(42), false, "nombre")
	local visited = {}
	local id = ClothCatalog.DEFAULT_ID
	for _ = 1, #ClothCatalog.LIST do
		visited[id] = true
		id = ClothCatalog.nextId(id)
	end
	expect(id, ClothCatalog.DEFAULT_ID, "revient au début")
	for _, cloth in ClothCatalog.LIST do
		assert(visited[cloth.id], `jamais proposée : {cloth.id}`)
	end
	expect(ClothCatalog.nextId("nappe-inconnue"), ClothCatalog.DEFAULT_ID, "inconnue -> défaut")
end)

print("Client")

type ClientHarness = {
	clock: VirtualClock.Clock,
	settings: ClientSettings.Settings,
	client: PlayerDataClient.PlayerDataClient,
	sent: { PlayerDataClient.SettingsValues },
	summaries: { string },
	gains: { number },
}

local function newClient(initialMode: ClientSettings.ViewMode?): ClientHarness
	local clock = VirtualClock.new()
	local initial = table.clone(ClientSettings.DEFAULTS)
	initial.viewMode = initialMode or "3d"
	local settings = ClientSettings.new(initial)
	local h: ClientHarness = {
		clock = clock,
		settings = settings,
		client = nil :: any,
		sent = {},
		summaries = {},
		gains = {},
	}
	h.client = PlayerDataClient.new({
		settings = settings :: any,
		sendSettings = function(values)
			table.insert(h.sent, values)
		end,
		schedule = clock.schedule,
		onSummary = function(text)
			table.insert(h.summaries, text)
		end,
		onGain = function(coins)
			table.insert(h.gains, coins)
		end,
	})
	return h
end

test("réglages sauvegardés appliqués au chargement, sans renvoi au serveur", function()
	local data = PlayerStats.publicView(PlayerStats.template()) :: any
	data.settings = {
		viewMode = "2d",
		viewModeChosen = true,
		effectsEnabled = false,
		shakeLevel = "strong",
		soundEnabled = false,
		tutorialSeen = true,
		cloth = "soley",
	}
	local fresh = newClient()
	fresh.client.onPlayerData(data)
	local values = fresh.settings.get()
	expect(values.viewMode, "2d", "affichage choisi par le joueur")
	expect(values.viewModeChosen, true, "choix conservé")
	expect(values.effectsEnabled, false, "animations")
	expect(values.shakeLevel, "strong", "secousse")
	expect(values.soundEnabled, false, "sons")
	expect(values.tutorialSeen, true, "tutoriel déjà vu")
	expect(values.cloth, "soley", "nappe")
	fresh.clock.advance(5)
	expect(#fresh.sent, 0, "rien renvoyé au chargement")
end)

test("affichage non choisi par le joueur : la détection de l'appareil garde la main", function()
	local h = newClient("2d") -- l'appareil a démarré en 2D
	local data = PlayerStats.publicView(PlayerStats.template()) :: any
	data.settings.viewMode = "3d"
	data.settings.viewModeChosen = false
	h.client.onPlayerData(data)
	expect(h.settings.get().viewMode, "2d", "reste en 2D")
end)

test("changement de réglage : une seule sauvegarde après 1,5 s, même après plusieurs clics", function()
	local h = newClient()
	h.settings.setSoundEnabled(false) -- avant le chargement : jamais sauvegardé
	h.clock.advance(5)
	expect(#h.sent, 0, "pas de sauvegarde avant chargement")
	h.client.onPlayerData(PlayerStats.publicView(PlayerStats.template()) :: any)
	h.settings.setShakeLevel("strong")
	h.clock.advance(0.5)
	h.settings.setShakeLevel("off")
	h.clock.advance(0.5)
	h.settings.setEffectsEnabled(false)
	h.clock.advance(PlayerDataClient.SAVE_DELAY_SECONDS - 0.1)
	expect(#h.sent, 0, "pas encore")
	h.clock.advance(0.2)
	expect(#h.sent, 1, "une sauvegarde")
	expect(h.sent[1].shakeLevel, "off", "dernier choix")
	expect(h.sent[1].effectsEnabled, false, "animations")
	expect(PlayerStats.validateSettings(h.sent[1], ClothCatalog.BY_ID) ~= nil, true, "accepté par le serveur")
end)

test("résumé du menu et pièces gagnées", function()
	local h = newClient()
	expect(h.client.getSummary(), "Chargement de tes données…", "avant chargement")
	local data = PlayerStats.template()
	data.coins = 1
	data.stats.matchesWon = 2
	h.client.onPlayerData(PlayerStats.publicView(data) :: any)
	expect(h.summaries[#h.summaries], "1 pièce · 2 victoires · 0 capot", "singulier et pluriel")
	expect(#h.gains, 0, "rien gagné au chargement")
	local gained = PlayerStats.recordMatch(
		data,
		{ won = true, roundsWon = 3, isCochon = false, cochonsInflicted = 2, capot = true }
	)
	h.client.onPlayerData(PlayerStats.publicView(data, gained) :: any)
	expect(h.gains[1], gained, "pièces annoncées")
end)

test("changer de nappe : sauvegardé et accepté par le serveur", function()
	local h = newClient()
	h.client.onPlayerData(PlayerStats.publicView(PlayerStats.template()) :: any)
	h.settings.setCloth("flanbwayan")
	h.clock.advance(PlayerDataClient.SAVE_DELAY_SECONDS + 0.1)
	expect(#h.sent, 1, "une sauvegarde")
	expect(h.sent[1].cloth, "flanbwayan", "nappe envoyée")
	local saved = assert(PlayerStats.validateSettings(h.sent[1], ClothCatalog.BY_ID), "accepté")
	expect(saved.cloth, "flanbwayan", "nappe sauvegardée")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
