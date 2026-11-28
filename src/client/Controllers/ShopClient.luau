--!strict
-- Boutique côté client : état des articles et réaction aux clics. Aucune API Roblox (testé sous Lune).
-- Le catalogue (shared/ClothCatalog.LIST) est injecté. Le client ne fait que DEMANDER :
-- le serveur vérifie le prix, le solde et la possession, puis renvoie les données à jour.

export type Price = { kind: string, amount: number, gamePassId: number }

export type CatalogCloth = {
	id: string,
	name: string,
	description: string,
	price: Price,
	badge: string?,
}

export type ItemState = "equipped" | "owned" | "buyCoins" | "tooPoor" | "buyRobux" | "soon"

export type ItemView = {
	id: string,
	name: string,
	description: string,
	badge: string?,
	state: ItemState,
	buttonText: string,
	featured: boolean, -- mis en avant (article pas cher qui attire)
}

export type ShopModel = {
	open: boolean,
	coinsText: string,
	items: { ItemView },
	message: string?,
}

export type PlayerData = {
	coins: number,
	ownedCloths: { [string]: boolean }?,
}

export type Deps = {
	catalog: { CatalogCloth },
	defaultId: string, -- nappe toujours possédée
	getEquipped: () -> string,
	equip: (clothId: string) -> (),
	sendBuy: (clothId: string) -> (),
	promptRobux: (gamePassId: number) -> (),
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: ShopModel) -> (),
}

export type ShopClient = {
	open: () -> (),
	close: () -> (),
	tap: (clothId: string) -> (),
	onPlayerData: (data: PlayerData) -> (),
	refresh: () -> (), -- après un changement de nappe fait ailleurs (réglages)
	getModel: () -> ShopModel,
}

local ShopClient = {}

ShopClient.FEATURED_BADGE = "Coup de cœur"
ShopClient.MESSAGE_SECONDS = 3.5
ShopClient.PENDING_SECONDS = 5 -- délai avant de pouvoir redemander le même achat
ShopClient.COINS_PER_MATCH_ESTIMATE = 25 -- moyenne prudente (partie jouée + manches + victoires)

local KIND_ORDER = { free = 1, coins = 2, robux = 3 }

local function coinsText(amount: number): string
	return `{amount} {if amount > 1 then "pièces" else "pièce"}`
end

-- Ordre d'affichage : l'article mis en avant d'abord, puis gratuit, pièces, Robux, du moins cher au plus cher.
function ShopClient.sorted(catalog: { CatalogCloth }): { CatalogCloth }
	local list = table.clone(catalog)
	table.sort(list, function(a: CatalogCloth, b: CatalogCloth): boolean
		local featuredA, featuredB = a.badge == ShopClient.FEATURED_BADGE, b.badge == ShopClient.FEATURED_BADGE
		if featuredA ~= featuredB then
			return featuredA
		end
		local kindA, kindB = KIND_ORDER[a.price.kind] or 9, KIND_ORDER[b.price.kind] or 9
		if kindA ~= kindB then
			return kindA < kindB
		end
		if a.price.amount ~= b.price.amount then
			return a.price.amount < b.price.amount
		end
		return a.id < b.id
	end)
	return list
end

function ShopClient.itemState(
	cloth: CatalogCloth,
	owned: { [string]: boolean },
	coins: number,
	equipped: string,
	defaultId: string
): ItemState
	if cloth.id == equipped then
		return "equipped"
	end
	if owned[cloth.id] or cloth.id == defaultId or cloth.price.kind == "free" then
		return "owned"
	end
	if cloth.price.kind == "coins" then
		return if coins >= cloth.price.amount then "buyCoins" else "tooPoor"
	end
	if cloth.price.kind == "robux" and cloth.price.gamePassId > 0 then
		return "buyRobux"
	end
	return "soon"
end

local function buttonText(cloth: CatalogCloth, state: ItemState): string
	if state == "equipped" then
		return "Sur la table"
	elseif state == "owned" then
		return "Choisir"
	elseif state == "buyCoins" or state == "tooPoor" then
		return coinsText(cloth.price.amount)
	elseif state == "buyRobux" then
		return `R$ {cloth.price.amount}`
	end
	return "Bientôt"
end

function ShopClient.new(deps: Deps): ShopClient
	local isOpen = false
	local coins = 0
	local owned: { [string]: boolean } = {}
	local message: string? = nil
	local cancelMessage: (() -> ())? = nil
	local pending: { [string]: boolean } = {} -- achats demandés, en attente de la réponse du serveur
	local byId: { [string]: CatalogCloth } = {}
	for _, cloth in deps.catalog do
		byId[cloth.id] = cloth
	end
	local ordered = ShopClient.sorted(deps.catalog)

	local function buildModel(): ShopModel
		local equipped = deps.getEquipped()
		local items: { ItemView } = {}
		for _, cloth in ordered do
			local state = ShopClient.itemState(cloth, owned, coins, equipped, deps.defaultId)
			table.insert(items, {
				id = cloth.id,
				name = cloth.name,
				description = cloth.description,
				badge = cloth.badge,
				state = state,
				buttonText = buttonText(cloth, state),
				featured = cloth.badge == ShopClient.FEATURED_BADGE,
			})
		end
		return { open = isOpen, coinsText = coinsText(coins), items = items, message = message }
	end

	local function changed()
		deps.onChanged(buildModel())
	end

	local function say(text: string)
		local cancel = cancelMessage
		if cancel then
			cancel()
		end
		message = text
		cancelMessage = deps.schedule(ShopClient.MESSAGE_SECONDS, function()
			cancelMessage = nil
			message = nil
			changed()
		end)
	end

	local shop = {} :: ShopClient

	function shop.open()
		isOpen = true
		changed()
	end

	function shop.close()
		isOpen = false
		changed()
	end

	function shop.refresh()
		changed()
	end

	function shop.getModel(): ShopModel
		return buildModel()
	end

	function shop.tap(clothId: string)
		local cloth = byId[clothId]
		if cloth == nil then
			return
		end
		local state = ShopClient.itemState(cloth, owned, coins, deps.getEquipped(), deps.defaultId)
		if state == "owned" then
			deps.equip(cloth.id)
			say(`{cloth.name} est sur la table !`)
		elseif state == "buyCoins" then
			if pending[cloth.id] then
				return
			end
			pending[cloth.id] = true
			deps.sendBuy(cloth.id)
			say("Achat en cours…")
			-- sans réponse (requête refusée par le serveur), on peut réessayer
			deps.schedule(ShopClient.PENDING_SECONDS, function()
				pending[cloth.id] = nil
			end)
		elseif state == "tooPoor" then
			local missing = cloth.price.amount - coins
			local matches = math.max(1, math.ceil(missing / ShopClient.COINS_PER_MATCH_ESTIMATE))
			say(
				`Il te manque {coinsText(missing)} : encore {matches} {if matches > 1 then "parties" else "partie"} environ !`
			)
		elseif state == "buyRobux" then
			pending[cloth.id] = true
			deps.promptRobux(cloth.price.gamePassId)
		elseif state == "soon" then
			say("Bientôt disponible !")
		end
		changed()
	end

	function shop.onPlayerData(data: PlayerData)
		coins = data.coins
		owned = if data.ownedCloths then table.clone(data.ownedCloths) else {}
		-- un achat demandé vient d'être confirmé par le serveur : la nappe est posée tout de suite
		for clothId in table.clone(pending) do
			if owned[clothId] then
				pending[clothId] = nil
				local cloth = byId[clothId]
				deps.equip(clothId)
				if cloth then
					say(`{cloth.name} débloquée et posée sur la table !`)
				end
			end
		end
		changed()
	end

	return shop
end

return ShopClient
