--!strict
-- Réglages du joueur (affichage, effets, secousse, sons). Aucun require ni API Roblox (testé sous Lune).
-- Sauvegardés par PlayerDataClient (DataService côté serveur).

export type ShakeLevel = "strong" | "soft" | "off"

export type ViewMode = "3d" | "2d"

export type Values = {
	viewMode: ViewMode,
	viewModeChosen: boolean, -- true si le joueur a choisi lui-même (la détection auto ne change plus rien)
	effectsEnabled: boolean, -- animations de pose et secousse
	shakeLevel: ShakeLevel,
	soundEnabled: boolean,
	tutorialSeen: boolean, -- tutoriel de 30 s déjà vu (sauvegardé avec les réglages)
	cloth: string, -- nappe madras choisie (identifiant de shared/ClothCatalog)
	jewel: string, -- bijou en or porté (identifiant de shared/JewelCatalog, "" = aucun)
	finisher: string, -- coup final choisi (identifiant de shared/FinisherCatalog)
}

export type Settings = {
	get: () -> Values,
	-- byPlayer = true depuis le bouton des réglages, false pour la détection automatique
	setViewMode: (mode: ViewMode, byPlayer: boolean) -> (),
	setEffectsEnabled: (enabled: boolean) -> (),
	setShakeLevel: (level: ShakeLevel) -> (),
	setSoundEnabled: (enabled: boolean) -> (),
	setTutorialSeen: (seen: boolean) -> (),
	setCloth: (clothId: string) -> (),
	setJewel: (jewelId: string) -> (),
	setFinisher: (finisherId: string) -> (),
	-- renvoie une fonction pour se désabonner
	onChanged: (callback: (values: Values) -> ()) -> () -> (),
}

local ClientSettings = {}

ClientSettings.DEFAULTS = table.freeze({
	viewMode = "3d",
	viewModeChosen = false,
	effectsEnabled = true,
	shakeLevel = "soft",
	soundEnabled = true,
	tutorialSeen = false,
	cloth = "klasik", -- ClothCatalog.DEFAULT_ID (vérifié par les tests)
	jewel = "", -- JewelCatalog.NONE
	finisher = "kout_tonne", -- FinisherCatalog.DEFAULT_ID (vérifié par les tests)
} :: Values)

local SHAKE_CYCLE: { ShakeLevel } = { "strong", "soft", "off" }

-- Niveau suivant pour un bouton qui fait défiler les choix.
function ClientSettings.nextShakeLevel(level: ShakeLevel): ShakeLevel
	local index = table.find(SHAKE_CYCLE, level) or 0
	return SHAKE_CYCLE[index % #SHAKE_CYCLE + 1]
end

function ClientSettings.new(initial: Values?): Settings
	local base = initial or ClientSettings.DEFAULTS
	local values: Values = {
		viewMode = base.viewMode,
		viewModeChosen = base.viewModeChosen,
		effectsEnabled = base.effectsEnabled,
		shakeLevel = base.shakeLevel,
		soundEnabled = base.soundEnabled,
		tutorialSeen = base.tutorialSeen,
		cloth = base.cloth,
		jewel = base.jewel,
		finisher = base.finisher,
	}
	local listeners: { (values: Values) -> () } = {}

	local function snapshot(): Values
		return table.freeze(table.clone(values))
	end

	local function changed()
		local current = snapshot()
		for _, listener in table.clone(listeners) do
			listener(current)
		end
	end

	return {
		get = snapshot,
		setViewMode = function(mode: ViewMode, byPlayer: boolean)
			-- la détection automatique ne revient jamais sur un choix du joueur
			if not byPlayer and values.viewModeChosen then
				return
			end
			local chosen = values.viewModeChosen or byPlayer
			if values.viewMode ~= mode or values.viewModeChosen ~= chosen then
				values.viewMode = mode
				values.viewModeChosen = chosen
				changed()
			end
		end,
		setEffectsEnabled = function(enabled: boolean)
			if values.effectsEnabled ~= enabled then
				values.effectsEnabled = enabled
				changed()
			end
		end,
		setShakeLevel = function(level: ShakeLevel)
			if values.shakeLevel ~= level then
				values.shakeLevel = level
				changed()
			end
		end,
		setSoundEnabled = function(enabled: boolean)
			if values.soundEnabled ~= enabled then
				values.soundEnabled = enabled
				changed()
			end
		end,
		setTutorialSeen = function(seen: boolean)
			if values.tutorialSeen ~= seen then
				values.tutorialSeen = seen
				changed()
			end
		end,
		setCloth = function(clothId: string)
			if values.cloth ~= clothId then
				values.cloth = clothId
				changed()
			end
		end,
		setJewel = function(jewelId: string)
			if values.jewel ~= jewelId then
				values.jewel = jewelId
				changed()
			end
		end,
		setFinisher = function(finisherId: string)
			if values.finisher ~= finisherId then
				values.finisher = finisherId
				changed()
			end
		end,
		onChanged = function(callback: (values: Values) -> ()): () -> ()
			table.insert(listeners, callback)
			return function()
				local index = table.find(listeners, callback)
				if index then
					table.remove(listeners, index)
				end
			end
		end,
	}
end

return ClientSettings
