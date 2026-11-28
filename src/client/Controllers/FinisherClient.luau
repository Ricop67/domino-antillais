--!strict
-- Écran « Coups finals » côté client : état des cartes, achat, choix, aperçu. Aucune API Roblox (testé sous Lune).
-- Le catalogue (shared/FinisherCatalog) est injecté. Le client ne fait que DEMANDER : le serveur vérifie
-- le prix, le solde, la possession et les dates d'évènement, puis renvoie les données à jour.

export type CatalogApi = {
	LIST: { any },
	EVENTS: { [string]: any },
	DEFAULT_ID: string,
	isOnSale: (entry: any, now: number) -> boolean,
}

export type ItemState = "equipped" | "owned" | "buyCoins" | "tooPoor" | "buyRobux" | "soon" | "eventOnly"

export type ItemView = {
	id: string,
	name: string,
	character: string,
	description: string,
	state: ItemState,
	buttonText: string,
	eventText: string?, -- « Carnaval » : seulement pendant l'évènement
}

export type FinisherModel = {
	open: boolean,
	coinsText: string,
	items: { ItemView },
	message: string?,
}

export type PlayerData = {
	coins: number,
	ownedFinishers: { [string]: boolean }?,
}

export type Deps = {
	catalog: CatalogApi,
	now: () -> number, -- secondes Unix (os.time)
	getEquipped: () -> string,
	equip: (finisherId: string) -> (),
	sendBuy: (finisherId: string) -> (),
	promptRobux: (gamePassId: number) -> (),
	preview: (finisherId: string) -> boolean, -- false : aperçu impossible maintenant
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: FinisherModel) -> (),
}

export type FinisherClient = {
	open: () -> (),
	close: () -> (),
	tap: (finisherId: string) -> (),
	watch: (finisherId: string) -> (), -- bouton « Voir »
	onPlayerData: (data: PlayerData) -> (),
	refresh: () -> (),
	getModel: () -> FinisherModel,
}

local FinisherClient = {}

FinisherClient.MESSAGE_SECONDS = 3.5
FinisherClient.PENDING_SECONDS = 5
FinisherClient.COINS_PER_MATCH_ESTIMATE = 25

local function coinsText(amount: number): string
	return `{amount} {if amount > 1 then "pièces" else "pièce"}`
end

function FinisherClient.new(deps: Deps): FinisherClient
	local catalog = deps.catalog
	local isOpen = false
	local coins = 0
	local owned: { [string]: boolean } = { [catalog.DEFAULT_ID] = true }
	local pending: { [string]: boolean } = {}
	local message: string? = nil
	local cancelMessage: (() -> ())? = nil

	local function find(id: string): any?
		for _, entry in catalog.LIST do
			if entry.id == id then
				return entry
			end
		end
		return nil
	end

	local function stateOf(entry: any): ItemState
		if deps.getEquipped() == entry.id then
			return "equipped"
		elseif owned[entry.id] then
			return "owned"
		elseif not catalog.isOnSale(entry, deps.now()) then
			return "eventOnly"
		elseif entry.price.kind == "robux" then
			return if entry.price.gamePassId > 0 then "buyRobux" else "soon"
		elseif entry.price.kind == "coins" then
			return if coins >= entry.price.amount then "buyCoins" else "tooPoor"
		end
		return "owned" -- gratuit
	end

	local function buttonOf(entry: any, state: ItemState): string
		if state == "equipped" then
			return "Choisi"
		elseif state == "owned" then
			return "Choisir"
		elseif state == "buyRobux" then
			return `R$ {entry.price.amount}`
		elseif state == "soon" then
			return "Bientôt"
		elseif state == "eventOnly" then
			local window = catalog.EVENTS[entry.event]
			return if window then window.name else "Évènement"
		end
		return coinsText(entry.price.amount)
	end

	local function buildModel(): FinisherModel
		local items: { ItemView } = {}
		for _, entry in catalog.LIST do
			local state = stateOf(entry)
			local window = if entry.event then catalog.EVENTS[entry.event] else nil
			table.insert(items, {
				id = entry.id,
				name = entry.name,
				character = entry.character,
				description = entry.description,
				state = state,
				buttonText = buttonOf(entry, state),
				eventText = if window then window.name else nil,
			})
		end
		return { open = isOpen, coinsText = coinsText(coins), items = items, message = message }
	end

	local function notify()
		deps.onChanged(buildModel())
	end

	local function say(text: string)
		local cancel = cancelMessage
		if cancel then
			cancel()
		end
		message = text
		cancelMessage = deps.schedule(FinisherClient.MESSAGE_SECONDS, function()
			cancelMessage = nil
			message = nil
			notify()
		end)
	end

	local client = {} :: FinisherClient

	function client.open()
		isOpen = true
		notify()
	end

	function client.close()
		isOpen = false
		notify()
	end

	function client.tap(id: string)
		local entry = find(id)
		if entry == nil then
			return
		end
		local state = stateOf(entry)
		if state == "owned" then
			deps.equip(id)
			say(`{entry.name} : ton coup final !`)
		elseif state == "buyCoins" then
			if not pending[id] then
				pending[id] = true
				deps.sendBuy(id)
				deps.schedule(FinisherClient.PENDING_SECONDS, function()
					pending[id] = nil
				end)
			end
		elseif state == "tooPoor" then
			local missing = entry.price.amount - coins
			local matches = math.ceil(missing / FinisherClient.COINS_PER_MATCH_ESTIMATE)
			say(`Il te manque {missing} pièces : encore {matches} parties environ !`)
		elseif state == "buyRobux" then
			pending[id] = true
			deps.promptRobux(entry.price.gamePassId)
		elseif state == "soon" then
			say("Bientôt dans la boutique !")
		elseif state == "eventOnly" then
			local window = catalog.EVENTS[entry.event]
			say(`En vente seulement pendant le {if window then window.name else "prochain évènement"} !`)
		end
		notify()
	end

	function client.watch(id: string)
		if find(id) == nil then
			return
		end
		if not deps.preview(id) then
			say("Assieds-toi à une table en affichage 3D pour voir le coup final")
			notify()
		end
	end

	function client.onPlayerData(data: PlayerData)
		coins = data.coins
		local newOwned = data.ownedFinishers
		if newOwned then
			for id in newOwned do
				if pending[id] and not owned[id] then
					-- achat confirmé par le serveur : on le choisit tout de suite
					pending[id] = nil
					deps.equip(id)
					local entry = find(id)
					say(`{if entry then entry.name else id} est à toi !`)
				end
			end
			owned = table.clone(newOwned)
			owned[catalog.DEFAULT_ID] = true
		end
		notify()
	end

	client.refresh = notify

	function client.getModel(): FinisherModel
		return buildModel()
	end

	return client
end

return FinisherClient
