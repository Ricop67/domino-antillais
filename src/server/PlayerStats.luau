--!strict
-- Données sauvegardées d'un joueur : stats, pièces, réglages. Calculs purs (testés sous Lune).
-- Les pièces se gagnent en jouant et ne se misent JAMAIS sur une partie.
-- Aucune API Roblox ni require ; DataService (ProfileStore) s'occupe de charger et sauvegarder.

export type ViewMode = "3d" | "2d"
export type ShakeLevel = "strong" | "soft" | "off"

export type SavedSettings = {
	viewMode: ViewMode,
	viewModeChosen: boolean,
	effectsEnabled: boolean,
	shakeLevel: ShakeLevel,
	soundEnabled: boolean,
	tutorialSeen: boolean,
	cloth: string, -- nappe madras (identifiant de shared/ClothCatalog)
	jewel: string, -- bijou en or porté (identifiant de shared/JewelCatalog, "" = aucun)
}

export type Stats = {
	matchesPlayed: number,
	matchesWon: number,
	roundsWon: number,
	cochonsInflicted: number, -- adversaires laissés à 0 manche quand je gagne
	cochonsSuffered: number,
	capots: number,
}

export type ProfileData = {
	coins: number,
	stats: Stats,
	settings: SavedSettings,
	ownedCloths: { [string]: boolean }, -- nappes débloquées (boutique)
}

-- Ce qu'il faut savoir d'une nappe pour l'acheter (copie de ClothCatalog.Cloth, require impossible ici).
export type ShopItem = {
	id: string,
	price: { kind: string, amount: number, gamePassId: number },
}

export type BuyResult = "ok" | "unknown" | "owned" | "notForCoins" | "tooPoor"

-- Résultat d'une partie pour un joueur.
export type MatchInfo = {
	won: boolean,
	roundsWon: number,
	isCochon: boolean,
	cochonsInflicted: number,
	capot: boolean,
}

-- Copie de RulesEngine.MatchResult (require impossible ici).
export type MatchResult = {
	winner: number,
	cochons: { number },
	capot: boolean,
}

-- Ce que le client reçoit (ses propres données uniquement).
export type PublicData = {
	coins: number,
	stats: Stats,
	settings: SavedSettings,
	ownedCloths: { [string]: boolean },
	gained: number?, -- pièces gagnées à la dernière partie
}

local PlayerStats = {}

-- Nappe des nouveaux joueurs (= ClothCatalog.DEFAULT_ID, vérifié par les tests).
PlayerStats.DEFAULT_CLOTH = "klasik"

-- Pièces gagnées en jouant (jamais misées).
PlayerStats.REWARDS = table.freeze({
	matchPlayed = 10,
	matchWon = 40,
	roundWon = 5,
	capot = 30,
})

-- Nouvelle table à chaque appel (ProfileStore copie aussi le modèle).
function PlayerStats.template(): ProfileData
	return {
		coins = 0,
		stats = {
			matchesPlayed = 0,
			matchesWon = 0,
			roundsWon = 0,
			cochonsInflicted = 0,
			cochonsSuffered = 0,
			capots = 0,
		},
		settings = {
			viewMode = "3d",
			viewModeChosen = false,
			effectsEnabled = true,
			shakeLevel = "soft",
			soundEnabled = true,
			tutorialSeen = false,
			cloth = PlayerStats.DEFAULT_CLOTH,
			jewel = "",
		},
		ownedCloths = { [PlayerStats.DEFAULT_CLOTH] = true },
	}
end

-- Achat d'une nappe avec les pièces gagnées en jouant. item = nil si la nappe n'existe pas.
function PlayerStats.buyWithCoins(data: ProfileData, item: ShopItem?): BuyResult
	if item == nil then
		return "unknown"
	end
	if data.ownedCloths[item.id] then
		return "owned"
	end
	local price = item.price
	if price.kind ~= "coins" or price.amount <= 0 then
		return "notForCoins"
	end
	if data.coins < price.amount then
		return "tooPoor"
	end
	data.coins -= price.amount
	data.ownedCloths[item.id] = true
	return "ok"
end

-- Nappe donnée sans paiement en pièces (Game Pass acheté en Robux, vérifié par le serveur).
-- Renvoie true si elle vient d'être ajoutée.
function PlayerStats.grantCloth(data: ProfileData, clothId: string): boolean
	if data.ownedCloths[clothId] then
		return false
	end
	data.ownedCloths[clothId] = true
	return true
end

-- STUDIO UNIQUEMENT (DataService.debugBoost) : stats montées jusqu'aux objectifs donnés
-- (stat -> valeur minimale, ex. tous les bijoux) et pièces ajoutées, pour tester sans jouer des heures.
function PlayerStats.studioBoost(data: ProfileData, goals: { [string]: number }, coins: number)
	local stats = data.stats :: any
	for key, goal in goals do
		if typeof(stats[key]) == "number" then
			stats[key] = math.max(stats[key], goal)
		end
	end
	data.coins += coins
end

-- Résultat par joueur humain encore assis (siège -> userId), scores = manches gagnées par siège.
function PlayerStats.matchInfos(
	result: MatchResult,
	seatUserIds: { [number]: number },
	scores: { number }
): { [number]: MatchInfo }
	local infos: { [number]: MatchInfo } = {}
	for seat, userId in seatUserIds do
		local won = seat == result.winner
		infos[userId] = {
			won = won,
			roundsWon = scores[seat] or 0,
			isCochon = table.find(result.cochons, seat) ~= nil,
			cochonsInflicted = if won then #result.cochons else 0,
			capot = won and result.capot,
		}
	end
	return infos
end

-- Met à jour les stats et les pièces ; renvoie les pièces gagnées.
function PlayerStats.recordMatch(data: ProfileData, info: MatchInfo): number
	local stats = data.stats
	local rewards = PlayerStats.REWARDS
	local gained = rewards.matchPlayed + rewards.roundWon * info.roundsWon

	stats.matchesPlayed += 1
	stats.roundsWon += info.roundsWon
	if info.won then
		stats.matchesWon += 1
		stats.cochonsInflicted += info.cochonsInflicted
		gained += rewards.matchWon
		if info.capot then
			stats.capots += 1
			gained += rewards.capot
		end
	end
	if info.isCochon then
		stats.cochonsSuffered += 1
	end
	data.coins += gained
	return gained
end

local VIEW_MODES: { [string]: boolean } = { ["3d"] = true, ["2d"] = true }
local SHAKE_LEVELS: { [string]: boolean } = { strong = true, soft = true, off = true }

-- Réglages envoyés par le client : non fiables. Renvoie nil si quoi que ce soit est invalide.
-- allowedCloths : nappes que le joueur possède (ProfileData.ownedCloths) ; une autre nappe est refusée.
-- allowedJewels : bijoux débloqués (JewelCatalog.unlockedSet) ; "" (aucun bijou) est toujours permis.
function PlayerStats.validateSettings(
	payload: any,
	allowedCloths: { [string]: any },
	allowedJewels: { [string]: any }?
): SavedSettings?
	if typeof(payload) ~= "table" then
		return nil
	end
	local viewMode = rawget(payload, "viewMode")
	local viewModeChosen = rawget(payload, "viewModeChosen")
	local effectsEnabled = rawget(payload, "effectsEnabled")
	local shakeLevel = rawget(payload, "shakeLevel")
	local soundEnabled = rawget(payload, "soundEnabled")
	local tutorialSeen = rawget(payload, "tutorialSeen")
	local cloth = rawget(payload, "cloth")
	local jewel = rawget(payload, "jewel")
	if jewel == nil then
		jewel = "" -- client sans bijou
	end
	if typeof(jewel) ~= "string" or (jewel ~= "" and not (allowedJewels and allowedJewels[jewel])) then
		return nil
	end
	if typeof(viewMode) ~= "string" or not VIEW_MODES[viewMode] then
		return nil
	end
	if typeof(shakeLevel) ~= "string" or not SHAKE_LEVELS[shakeLevel] then
		return nil
	end
	if typeof(cloth) ~= "string" or not allowedCloths[cloth] then
		return nil
	end
	if
		typeof(viewModeChosen) ~= "boolean"
		or typeof(effectsEnabled) ~= "boolean"
		or typeof(soundEnabled) ~= "boolean"
		or typeof(tutorialSeen) ~= "boolean"
	then
		return nil
	end
	return {
		viewMode = viewMode,
		viewModeChosen = viewModeChosen,
		effectsEnabled = effectsEnabled,
		shakeLevel = shakeLevel,
		soundEnabled = soundEnabled,
		tutorialSeen = tutorialSeen,
		cloth = cloth,
		jewel = jewel,
	}
end

-- Copie envoyée au client (jamais la table sauvegardée elle-même).
function PlayerStats.publicView(data: ProfileData, gained: number?): PublicData
	return {
		coins = data.coins,
		stats = table.clone(data.stats),
		settings = table.clone(data.settings),
		ownedCloths = table.clone(data.ownedCloths),
		gained = gained,
	}
end

return PlayerStats
