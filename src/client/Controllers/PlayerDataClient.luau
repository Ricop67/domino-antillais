--!strict
-- Données du joueur côté client : pièces et stats à afficher, réglages sauvegardés.
-- Aucun require ni API Roblox (testé sous Lune) : les réglages et l'envoi sont injectés.

-- Types recopiés de server/PlayerStats et client/ClientSettings.
export type ViewMode = "3d" | "2d"
export type ShakeLevel = "strong" | "soft" | "off"

export type SettingsValues = {
	viewMode: ViewMode,
	viewModeChosen: boolean,
	effectsEnabled: boolean,
	shakeLevel: ShakeLevel,
	soundEnabled: boolean,
	tutorialSeen: boolean,
	cloth: string,
	jewel: string,
	finisher: string,
}

export type Stats = {
	matchesPlayed: number,
	matchesWon: number,
	roundsWon: number,
	cochonsInflicted: number,
	cochonsSuffered: number,
	capots: number,
}

export type PublicData = {
	coins: number,
	stats: Stats,
	settings: SettingsValues,
	ownedCloths: { [string]: boolean }?, -- nappes débloquées (absent sur un vieux serveur)
	ownedFinishers: { [string]: boolean }?, -- coups finals débloqués
	packs: number?, -- sacs madras à ouvrir
	gained: number?,
}

export type SettingsApi = {
	get: () -> SettingsValues,
	setViewMode: (mode: ViewMode, byPlayer: boolean) -> (),
	setEffectsEnabled: (enabled: boolean) -> (),
	setShakeLevel: (level: ShakeLevel) -> (),
	setSoundEnabled: (enabled: boolean) -> (),
	setTutorialSeen: (seen: boolean) -> (),
	setCloth: (clothId: string) -> (),
	setJewel: (jewelId: string) -> (),
	setFinisher: (finisherId: string) -> (),
	onChanged: (callback: (values: SettingsValues) -> ()) -> () -> (),
}

export type Deps = {
	settings: SettingsApi,
	sendSettings: (values: SettingsValues) -> (),
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onSummary: (text: string) -> (), -- ligne affichée dans le menu
	onGain: (coins: number) -> (), -- pièces gagnées à la fin d'une partie
}

export type PlayerDataClient = {
	onPlayerData: (data: PublicData) -> (),
	getSummary: () -> string,
	isLoaded: () -> boolean,
	getOwnedCloths: () -> { [string]: boolean },
	getStats: () -> Stats?, -- nil avant le chargement
	getOwnedFinishers: () -> { [string]: boolean },
}

local PlayerDataClient = {}

PlayerDataClient.SAVE_DELAY_SECONDS = 1.5 -- regroupe les clics successifs dans les réglages

local function plural(count: number, singular: string, pluralForm: string): string
	return `{count} {if count > 1 then pluralForm else singular}`
end

function PlayerDataClient.summaryOf(data: PublicData?): string
	if data == nil then
		return "Chargement de tes données…"
	end
	local stats = data.stats
	return `{plural(data.coins, "pièce", "pièces")} · {plural(stats.matchesWon, "victoire", "victoires")} · {plural(
		stats.capots,
		"capot",
		"capots"
	)}`
end

function PlayerDataClient.new(deps: Deps): PlayerDataClient
	local settings = deps.settings
	local data: PublicData? = nil
	local applying = false
	local cancelSave: (() -> ())? = nil

	local function scheduleSave()
		local cancel = cancelSave
		if cancel then
			cancel()
		end
		cancelSave = deps.schedule(PlayerDataClient.SAVE_DELAY_SECONDS, function()
			cancelSave = nil
			deps.sendSettings(settings.get())
		end)
	end

	-- Sauvegarde seulement après le chargement (sinon on écraserait les vrais réglages par ceux par défaut).
	settings.onChanged(function()
		if data ~= nil and not applying then
			scheduleSave()
		end
	end)

	local client = {} :: PlayerDataClient

	function client.onPlayerData(newData: PublicData)
		local firstLoad = data == nil
		data = newData
		if firstLoad then
			applying = true
			local saved = newData.settings
			-- 2D/3D : seulement si le joueur l'avait choisi lui-même (sinon la détection de l'appareil décide)
			if saved.viewModeChosen then
				settings.setViewMode(saved.viewMode, true)
			end
			settings.setEffectsEnabled(saved.effectsEnabled)
			settings.setShakeLevel(saved.shakeLevel)
			settings.setSoundEnabled(saved.soundEnabled)
			settings.setTutorialSeen(saved.tutorialSeen == true)
			if typeof(saved.cloth) == "string" then
				settings.setCloth(saved.cloth)
			end
			if typeof(saved.jewel) == "string" then
				settings.setJewel(saved.jewel)
			end
			if typeof(saved.finisher) == "string" then
				settings.setFinisher(saved.finisher)
			end
			applying = false
		end
		local gained = newData.gained
		if gained and gained > 0 then
			deps.onGain(gained)
		end
		deps.onSummary(PlayerDataClient.summaryOf(newData))
	end

	function client.isLoaded(): boolean
		return data ~= nil
	end

	-- Nappes possédées (copie) ; vide avant le chargement.
	function client.getOwnedCloths(): { [string]: boolean }
		local owned = if data then data.ownedCloths else nil
		return if owned then table.clone(owned) else {}
	end

	-- Coups finals possédés (copie) ; vide avant le chargement.
	function client.getOwnedFinishers(): { [string]: boolean }
		local owned = if data then data.ownedFinishers else nil
		return if owned then table.clone(owned) else {}
	end

	function client.getStats(): Stats?
		return if data then table.clone(data.stats) else nil
	end

	function client.getSummary(): string
		return PlayerDataClient.summaryOf(data)
	end

	return client
end

return PlayerDataClient
