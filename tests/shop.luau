--!strict
-- Tests de la boutique sous Lune : lune run tests/shop
-- Prix du catalogue, achats côté serveur (PlayerStats), réglages limités aux nappes possédées,
-- et ShopClient (états des articles, clics, confirmation du serveur), branché sur un faux serveur.

local process = require("@lune/process")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local ClothCatalog = require("../src/shared/ClothCatalog")
local PlayerStats = require("../src/server/PlayerStats")
local ShopClient = require("../src/client/Controllers/ShopClient")
local VirtualClock = require("./lib/VirtualClock")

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

local function priceOf(id: string): number
	return ClothCatalog.BY_ID[id].price.amount
end

print("Catalogue et prix")

test("prix cohérents : une nappe gratuite, des nappes en pièces, des nappes en Robux", function()
	local counts = { free = 0, coins = 0, robux = 0 }
	for _, cloth in ClothCatalog.LIST do
		local price = cloth.price
		counts[price.kind] += 1
		if price.kind == "free" then
			expect(price.amount, 0, `{cloth.id} : gratuite`)
		else
			assert(price.amount > 0 and price.amount == math.floor(price.amount), `{cloth.id} : prix entier positif`)
		end
		if price.kind ~= "robux" then
			expect(price.gamePassId, 0, `{cloth.id} : pas de Game Pass`)
		end
		assert(price.gamePassId >= 0, `{cloth.id} : identifiant de Game Pass`)
	end
	expect(ClothCatalog.BY_ID[ClothCatalog.DEFAULT_ID].price.kind, "free", "la nappe par défaut est gratuite")
	assert(counts.coins >= 2, "plusieurs nappes à gagner en jouant")
	assert(counts.robux >= 1, "au moins une nappe en Robux")
end)

test("stratégie : un article Robux pas cher mis en avant, une première nappe vite gagnée", function()
	local featured = {}
	local cheapestRobux = math.huge
	for _, cloth in ClothCatalog.LIST do
		if cloth.badge == ShopClient.FEATURED_BADGE then
			table.insert(featured, cloth)
		end
		if cloth.price.kind == "robux" then
			cheapestRobux = math.min(cheapestRobux, cloth.price.amount)
		end
	end
	expect(#featured, 1, "un seul article mis en avant")
	expect(featured[1].price.kind, "robux", "mis en avant : en Robux")
	expect(featured[1].price.amount, cheapestRobux, "mis en avant : le moins cher")
	assert(cheapestRobux <= 25, "article d'appel à petit prix")
	-- la première nappe en pièces s'obtient en quelques parties
	local cheapestCoins = math.huge
	for _, cloth in ClothCatalog.LIST do
		if cloth.price.kind == "coins" then
			cheapestCoins = math.min(cheapestCoins, cloth.price.amount)
		end
	end
	assert(cheapestCoins / ShopClient.COINS_PER_MATCH_ESTIMATE <= 5, "première nappe en 5 parties au plus")
end)

test("Game Pass : retrouve la nappe par son identifiant, jamais avec 0", function()
	expect(ClothCatalog.byGamePass(0), nil, "0 = pas créé")
	expect(ClothCatalog.byGamePass(-3), nil, "négatif")
	expect(ClothCatalog.byGamePass(123456789987), nil, "inconnu")
	for _, cloth in ClothCatalog.LIST do
		if cloth.price.kind == "robux" and cloth.price.gamePassId > 0 then
			expect(ClothCatalog.byGamePass(cloth.price.gamePassId), cloth, cloth.id)
		end
	end
end)

print("Achats côté serveur")

test("achat en pièces : débite le prix exact et débloque la nappe", function()
	local data = PlayerStats.template()
	data.coins = 500
	expect(PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID.soley), "ok", "achat")
	expect(data.coins, 500 - priceOf("soley"), "débité")
	expect(data.ownedCloths.soley, true, "débloquée")
	expect(PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID.soley), "owned", "pas deux fois")
	expect(data.coins, 500 - priceOf("soley"), "pas débité deux fois")
end)

test("achat refusé : pas assez de pièces, nappe Robux, gratuite, inconnue", function()
	local data = PlayerStats.template()
	data.coins = priceOf("flanbwayan") - 1
	expect(PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID.flanbwayan), "tooPoor", "pas assez")
	expect(PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID.lo), "notForCoins", "Robux")
	expect(PlayerStats.buyWithCoins(data, nil), "unknown", "inconnue")
	expect(PlayerStats.buyWithCoins(data, ClothCatalog.BY_ID.klasik), "owned", "déjà à moi")
	expect(data.coins, priceOf("flanbwayan") - 1, "rien débité")
	expect(data.ownedCloths.flanbwayan, nil, "pas débloquée")
end)

test("Game Pass acheté : nappe ajoutée une seule fois, sans toucher aux pièces", function()
	local data = PlayerStats.template()
	data.coins = 42
	expect(PlayerStats.grantCloth(data, "lo"), true, "ajoutée")
	expect(PlayerStats.grantCloth(data, "lo"), false, "déjà là")
	expect(data.coins, 42, "pièces intactes")
	expect(PlayerStats.publicView(data).ownedCloths.lo, true, "envoyée au client")
end)

test("réglages : on ne peut poser que ses propres nappes", function()
	local data = PlayerStats.template()
	local payload = table.clone(ClientSettings.DEFAULTS) :: any
	payload.cloth = "wayal"
	expect(PlayerStats.validateSettings(payload, data.ownedCloths), nil, "nappe pas achetée")
	PlayerStats.grantCloth(data, "wayal")
	local saved = assert(PlayerStats.validateSettings(payload, data.ownedCloths), "après achat")
	expect(saved.cloth, "wayal", "posée")
	payload.cloth = ClothCatalog.DEFAULT_ID
	assert(PlayerStats.validateSettings(payload, PlayerStats.template().ownedCloths), "défaut toujours permis")
end)

test("vue client : la liste des nappes est une copie", function()
	local data = PlayerStats.template()
	local public = PlayerStats.publicView(data)
	public.ownedCloths.wayal = true
	expect(data.ownedCloths.wayal, nil, "sauvegarde intacte")
end)

print("Boutique côté client")

type Harness = {
	clock: VirtualClock.Clock,
	shop: ShopClient.ShopClient,
	equipped: string,
	bought: { string },
	prompted: { number },
	model: ShopClient.ShopModel?,
	-- faux serveur : même logique que DataService.buyCloth
	server: PlayerStats.ProfileData,
}

local function newHarness(coins: number, catalog: { ShopClient.CatalogCloth }?): Harness
	local clock = VirtualClock.new()
	local h: Harness = {
		clock = clock,
		shop = nil :: any,
		equipped = ClothCatalog.DEFAULT_ID,
		bought = {},
		prompted = {},
		model = nil,
		server = PlayerStats.template(),
	}
	h.server.coins = coins
	h.shop = ShopClient.new({
		catalog = catalog or ClothCatalog.LIST :: any,
		defaultId = ClothCatalog.DEFAULT_ID,
		getEquipped = function()
			return h.equipped
		end,
		equip = function(clothId)
			h.equipped = clothId
		end,
		sendBuy = function(clothId)
			table.insert(h.bought, clothId)
		end,
		promptRobux = function(gamePassId)
			table.insert(h.prompted, gamePassId)
		end,
		schedule = clock.schedule,
		onChanged = function(model)
			h.model = model
		end,
	})
	h.shop.onPlayerData(PlayerStats.publicView(h.server) :: any)
	return h
end

-- Le faux serveur traite le dernier achat demandé puis renvoie les données, comme DataService.
local function serverAnswers(h: Harness)
	local clothId = h.bought[#h.bought]
	if clothId and PlayerStats.buyWithCoins(h.server, ClothCatalog.BY_ID[clothId]) == "ok" then
		h.shop.onPlayerData(PlayerStats.publicView(h.server) :: any)
	end
end

local function itemOf(h: Harness, id: string): ShopClient.ItemView
	for _, item in (assert(h.model, "modèle")).items do
		if item.id == id then
			return item
		end
	end
	error(`article absent : {id}`)
end

test("ordre : l'article Coup de cœur d'abord, puis gratuit, pièces et Robux du moins cher au plus cher", function()
	local h = newHarness(0)
	local items = (assert(h.model, "modèle")).items
	expect(#items, #ClothCatalog.LIST, "toutes les nappes")
	expect(items[1].featured, true, "mis en avant en premier")
	expect(items[1].badge, ShopClient.FEATURED_BADGE, "badge")
	expect(items[2].id, ClothCatalog.DEFAULT_ID, "puis la nappe gratuite")
	local lastKind, lastAmount = 0, -1
	local order = { free = 1, coins = 2, robux = 3 }
	for index = 2, #items do
		local price = ClothCatalog.BY_ID[items[index].id].price
		local kind = order[price.kind]
		assert(kind >= lastKind, `ordre des types à la place {index}`)
		if kind == lastKind then
			assert(price.amount >= lastAmount, `prix croissants à la place {index}`)
		else
			lastAmount = -1
		end
		lastKind, lastAmount = kind, price.amount
	end
end)

test("états : posée, possédée, achetable, trop chère, Robux bientôt (Game Pass pas créé)", function()
	local h = newHarness(priceOf("soley"))
	expect(itemOf(h, ClothCatalog.DEFAULT_ID).state, "equipped", "nappe posée")
	expect(itemOf(h, ClothCatalog.DEFAULT_ID).buttonText, "Sur la table", "texte posée")
	expect(itemOf(h, "soley").state, "buyCoins", "juste assez")
	expect(itemOf(h, "soley").buttonText, `{priceOf("soley")} pièces`, "prix affiché")
	expect(itemOf(h, "flanbwayan").state, "tooPoor", "trop chère")
	local lo = ClothCatalog.BY_ID.lo
	expect(itemOf(h, "lo").state, if lo.price.gamePassId > 0 then "buyRobux" else "soon", "Robux")
	expect((assert(h.model, "modèle")).coinsText, `{priceOf("soley")} pièces`, "solde")
end)

test("achat en pièces : demande au serveur, puis nappe posée dès la confirmation", function()
	local h = newHarness(1000)
	h.shop.tap("jaden")
	expect(#h.bought, 1, "demande envoyée")
	expect(h.bought[1], "jaden", "bonne nappe")
	expect(h.equipped, ClothCatalog.DEFAULT_ID, "rien posé avant la réponse du serveur")
	h.shop.tap("jaden")
	expect(#h.bought, 1, "pas de double demande")
	serverAnswers(h)
	expect(h.equipped, "jaden", "posée après confirmation")
	expect(itemOf(h, "jaden").state, "equipped", "état à jour")
	expect((assert(h.model, "modèle")).coinsText, `{1000 - priceOf("jaden")} pièces`, "solde à jour")
	assert(string.find((assert(h.model, "modèle")).message or "", "débloquée"), "message de réussite")
end)

test("sans réponse du serveur, on peut redemander après quelques secondes", function()
	local h = newHarness(1000)
	h.shop.tap("lanme")
	h.clock.advance(ShopClient.PENDING_SECONDS + 0.1)
	h.shop.tap("lanme")
	expect(#h.bought, 2, "nouvelle demande")
end)

test("trop cher : rien envoyé, message qui dit combien de parties il reste", function()
	local h = newHarness(10)
	h.shop.tap("flanbwayan")
	expect(#h.bought, 0, "rien envoyé")
	local message = (assert(h.model, "modèle")).message or ""
	assert(string.find(message, `{priceOf("flanbwayan") - 10} pièces`, 1, true), `manque affiché : {message}`)
	assert(string.find(message, "parties"), "nombre de parties")
	h.clock.advance(ShopClient.MESSAGE_SECONDS + 0.1)
	expect((assert(h.model, "modèle")).message, nil, "message effacé")
end)

test("nappe possédée : la toucher la pose, sans achat", function()
	local h = newHarness(0)
	PlayerStats.grantCloth(h.server, "soley")
	h.shop.onPlayerData(PlayerStats.publicView(h.server) :: any)
	expect(itemOf(h, "soley").state, "owned", "possédée")
	h.shop.tap("soley")
	expect(h.equipped, "soley", "posée")
	expect(#h.bought, 0, "rien acheté")
end)

test("Robux : ouvre l'achat Roblox du bon Game Pass, puis pose la nappe une fois confirmée", function()
	-- catalogue de test avec un Game Pass créé (les vrais identifiants sont à 0 tant qu'ils n'existent pas)
	local catalog = {
		ClothCatalog.BY_ID.klasik,
		{
			id = "lo",
			name = "Madras Lò",
			description = "test",
			price = { kind = "robux", amount = 25, gamePassId = 777 },
		},
	}
	local h = newHarness(0, catalog :: any)
	expect(itemOf(h, "lo").state, "buyRobux", "achetable")
	expect(itemOf(h, "lo").buttonText, "R$ 25", "prix en Robux")
	h.shop.tap("lo")
	expect(h.prompted[1], 777, "Game Pass demandé à Roblox")
	expect(h.equipped, ClothCatalog.DEFAULT_ID, "pas posée tant que le serveur n'a pas confirmé")
	PlayerStats.grantCloth(h.server, "lo") -- ShopService : achat vérifié côté serveur
	h.shop.onPlayerData(PlayerStats.publicView(h.server) :: any)
	expect(h.equipped, "lo", "posée")
end)

test("Robux sans Game Pass créé : « Bientôt », rien n'est ouvert", function()
	local catalog = {
		ClothCatalog.BY_ID.klasik,
		{ id = "x", name = "X", description = "test", price = { kind = "robux", amount = 25, gamePassId = 0 } },
	}
	local h = newHarness(0, catalog :: any)
	expect(itemOf(h, "x").state, "soon", "bientôt")
	h.shop.tap("x")
	expect(#h.prompted, 0, "aucun achat Roblox")
end)

test("bouton Nappe des réglages : seulement les nappes possédées", function()
	local owned = { klasik = true, jaden = true }
	expect(ClothCatalog.nextId("klasik", owned), "jaden", "vers la nappe achetée")
	expect(ClothCatalog.nextId("jaden", owned), "klasik", "retour au début")
	expect(ClothCatalog.nextId("klasik", {}), "klasik", "rien d'acheté : reste sur la nappe gratuite")
	expect(ClothCatalog.nextId("wayal", owned), ClothCatalog.DEFAULT_ID, "nappe non possédée -> défaut")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
