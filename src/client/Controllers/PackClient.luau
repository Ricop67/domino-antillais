--!strict
-- Sacs madras côté client (booster GRATUIT, gagné en jouant) : nombre de sacs, ouverture demandée au
-- serveur (qui tire au sort), révélation des 3 dominos, probabilités affichées. Aucune API Roblox (testé sous Lune).

export type Rarity = "common" | "rare" | "epic" | "legendary"

export type Reward = {
	rarity: Rarity,
	kind: "coins" | "cloth" | "finisher",
	id: string?,
	amount: number,
}

export type RewardView = { rarity: Rarity, title: string }

export type Stage = "idle" | "waiting" | "revealing" | "done"

export type PackModel = {
	open: boolean,
	packs: number,
	packsText: string,
	stage: Stage,
	long: boolean, -- animation longue (première ouverture) ou courte
	rewards: { RewardView },
	oddsText: string,
	canOpen: boolean,
	message: string?,
}

export type Odds = { rarity: Rarity, percent: number }

export type Deps = {
	odds: { Odds },
	nameOf: (kind: string, id: string) -> string, -- nom d'une nappe ou d'un coup final
	sendOpen: () -> (),
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: PackModel) -> (),
}

export type PackClient = {
	open: () -> (),
	close: () -> (),
	tapOpen: () -> (),
	onResult: (rewards: any) -> (), -- réponse du serveur (non fiable : vérifiée ici)
	onPlayerData: (packs: number?) -> (),
	getModel: () -> PackModel,
}

local PackClient = {}

PackClient.LONG_REVEAL_SECONDS = 4.6
PackClient.SHORT_REVEAL_SECONDS = 1.5
PackClient.WAIT_SECONDS = 5 -- sans réponse du serveur, on peut redemander
PackClient.RARITY_NAMES = table.freeze({
	common = "Commun",
	rare = "Rare",
	epic = "Épique",
	legendary = "Légendaire",
} :: { [Rarity]: string })

function PackClient.oddsText(odds: { Odds }): string
	local parts: { string } = {}
	for _, entry in odds do
		table.insert(parts, `{PackClient.RARITY_NAMES[entry.rarity]} {entry.percent} %`)
	end
	return `Chances : {table.concat(parts, " · ")}`
end

local VALID_RARITY: { [string]: boolean } = { common = true, rare = true, epic = true, legendary = true }

function PackClient.new(deps: Deps): PackClient
	local isOpen = false
	local packs = 0
	local stage: Stage = "idle"
	local opened = 0
	local rewards: { RewardView } = {}
	local message: string? = nil
	local cancelWait: (() -> ())? = nil

	local function buildModel(): PackModel
		return {
			open = isOpen,
			packs = packs,
			packsText = `{packs} {if packs > 1 then "sacs" else "sac"}`,
			stage = stage,
			long = opened <= 1,
			rewards = rewards,
			oddsText = PackClient.oddsText(deps.odds),
			canOpen = packs > 0 and (stage == "idle" or stage == "done"),
			message = message,
		}
	end

	local function notify()
		deps.onChanged(buildModel())
	end

	local client = {} :: PackClient

	function client.open()
		isOpen = true
		if stage == "done" then
			stage = "idle"
		end
		notify()
	end

	function client.close()
		isOpen = false
		notify()
	end

	function client.tapOpen()
		if packs <= 0 then
			message = "Plus de sac : joue des parties pour en gagner (un toutes les 3 parties) !"
			notify()
			return
		end
		if stage == "waiting" or stage == "revealing" then
			return
		end
		stage = "waiting"
		message = nil
		deps.sendOpen()
		cancelWait = deps.schedule(PackClient.WAIT_SECONDS, function()
			cancelWait = nil
			if stage == "waiting" then
				stage = "idle"
				notify()
			end
		end)
		notify()
	end

	function client.onResult(result: any)
		if stage ~= "waiting" or typeof(result) ~= "table" or typeof(result.rewards) ~= "table" then
			return
		end
		local cancel = cancelWait
		if cancel then
			cancel()
			cancelWait = nil
		end
		local views: { RewardView } = {}
		for _, reward in result.rewards do
			if typeof(reward) == "table" and VALID_RARITY[reward.rarity] then
				local title = if reward.kind == "coins"
					then `+{reward.amount} pièces`
					elseif typeof(reward.id) == "string" then deps.nameOf(reward.kind, reward.id)
					else "?"
				table.insert(views, { rarity = reward.rarity, title = title })
			end
		end
		rewards = views
		opened += 1
		stage = "revealing"
		local seconds = if opened <= 1 then PackClient.LONG_REVEAL_SECONDS else PackClient.SHORT_REVEAL_SECONDS
		deps.schedule(seconds, function()
			if stage == "revealing" then
				stage = "done"
				notify()
			end
		end)
		notify()
	end

	function client.onPlayerData(count: number?)
		if typeof(count) == "number" then
			packs = count
			notify()
		end
	end

	function client.getModel(): PackModel
		return buildModel()
	end

	return client
end

return PackClient
