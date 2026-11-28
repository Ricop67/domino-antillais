--!strict
-- Écran « Bijoux » côté client : récompenses d'exploits, avancement et bijou porté.
-- Aucune API Roblox (testé sous Lune) : le catalogue (shared/JewelCatalog) et les stats sont injectés.
-- Le serveur revérifie le bijou porté (débloqué par les stats sauvegardées) avant de le montrer à la table.

export type Jewel = {
	id: string,
	name: string,
	description: string,
	condition: string,
	goal: number,
}

export type JewelApi = {
	NONE: string,
	LIST: { any },
	progress: (entry: any, stats: any) -> (number, number),
	isUnlocked: (entry: any, stats: any) -> boolean,
	newlyUnlocked: (before: any, after: any) -> { any },
}

export type ItemState = "worn" | "unlocked" | "locked"

export type ItemView = {
	id: string,
	name: string,
	description: string,
	condition: string,
	progress: number, -- 0 à 1
	progressText: string,
	state: ItemState,
	buttonText: string,
}

export type JewelModel = {
	open: boolean,
	countText: string,
	items: { ItemView },
	message: string?,
	hasNew: boolean, -- bijou débloqué pas encore vu (étiquette sur le bouton du menu)
}

export type Deps = {
	catalog: JewelApi,
	getStats: () -> any?, -- nil avant le chargement des données
	getEquipped: () -> string,
	equip: (jewelId: string) -> (),
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: JewelModel) -> (),
}

export type JewelClient = {
	open: () -> (),
	close: () -> (),
	tap: (jewelId: string) -> (),
	-- après de nouvelles données : renvoie les noms des bijoux qui viennent d'être débloqués
	onStats: (before: any?, after: any) -> { string },
	refresh: () -> (),
	getModel: () -> JewelModel,
}

local JewelClient = {}

JewelClient.MESSAGE_SECONDS = 3.5

-- « Gourmette en or », « Gourmette en or et Jonc créole », « A, B et C ».
function JewelClient.joinNames(names: { string }): string
	if #names <= 1 then
		return names[1] or ""
	end
	return `{table.concat(names, ", ", 1, #names - 1)} et {names[#names]}`
end

function JewelClient.new(deps: Deps): JewelClient
	local catalog = deps.catalog
	local isOpen = false
	local hasNew = false
	local message: string? = nil
	local cancelMessage: (() -> ())? = nil

	local function find(jewelId: string): any?
		for _, entry in catalog.LIST do
			if entry.id == jewelId then
				return entry
			end
		end
		return nil
	end

	local function buildModel(): JewelModel
		local stats = deps.getStats()
		local equipped = deps.getEquipped()
		local items: { ItemView } = {}
		local unlockedCount = 0
		for _, entry in catalog.LIST do
			local current, goal = catalog.progress(entry, stats)
			local unlocked = catalog.isUnlocked(entry, stats)
			local state: ItemState = if not unlocked
				then "locked"
				elseif equipped == entry.id then "worn"
				else "unlocked"
			if unlocked then
				unlockedCount += 1
			end
			table.insert(items, {
				id = entry.id,
				name = entry.name,
				description = entry.description,
				condition = entry.condition,
				progress = if goal > 0 then current / goal else 1,
				progressText = `{current} / {goal}`,
				state = state,
				buttonText = if state == "worn"
					then "Enlever"
					elseif state == "unlocked" then "Porter"
					else `{current} / {goal}`,
			})
		end
		return {
			open = isOpen,
			countText = `{unlockedCount} / {#catalog.LIST} bijoux`,
			items = items,
			message = message,
			hasNew = hasNew,
		}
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
		cancelMessage = deps.schedule(JewelClient.MESSAGE_SECONDS, function()
			cancelMessage = nil
			message = nil
			notify()
		end)
	end

	local client = {} :: JewelClient

	function client.open()
		isOpen = true
		hasNew = false
		notify()
	end

	function client.close()
		isOpen = false
		notify()
	end

	function client.tap(jewelId: string)
		local entry = find(jewelId)
		local stats = deps.getStats()
		if entry == nil or stats == nil then
			return
		end
		if not catalog.isUnlocked(entry, stats) then
			local current, goal = catalog.progress(entry, stats)
			say(`Encore {goal - current} : {entry.condition}`)
		elseif deps.getEquipped() == jewelId then
			deps.equip(catalog.NONE)
			say("Bijou enlevé")
		else
			deps.equip(jewelId)
			say(`{entry.name} au poignet !`)
		end
		notify()
	end

	function client.onStats(before: any?, after: any): { string }
		local names: { string } = {}
		if before ~= nil then -- premier chargement : rien de « nouveau »
			for _, entry in catalog.newlyUnlocked(before, after) do
				table.insert(names, entry.name)
			end
		end
		if #names > 0 and not isOpen then
			hasNew = true
		end
		notify()
		return names
	end

	client.refresh = notify

	function client.getModel(): JewelModel
		return buildModel()
	end

	return client
end

return JewelClient
