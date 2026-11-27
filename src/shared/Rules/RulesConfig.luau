--!strict
-- Préréglages de règles, un par île. Module pur : aucun require, aucune API Roblox.

export type Config = {
	name: string,
	maxPip: number,
	playerCount: number,
	handSize: number,
	-- Qui commence la première manche
	openingRule: "highestDouble",
	-- Si personne n'a de double en main
	noDoubleFallback: "heaviestTile",
	-- Le joueur désigné doit-il poser ce domino-là ?
	mustPlayOpeningTile: boolean,
	-- Qui commence les manches suivantes
	nextRoundStarter: "previousWinner" | "openingRule",
	-- Qui commence après une manche nulle
	voidRoundStarter: "openingRule" | "samePlayer",
	-- Tout le monde boudé
	blockRule: "lowestPipsWins" | "void",
	-- Égalité au plus petit total
	blockTieRule: "void",
	winsToMatch: number,
	-- Score maximal pour être déclaré cochon en fin de partie
	cochonMaxScore: number,
	capotEnabled: boolean,
	teamsEnabled: boolean,
}

local RulesConfig = {}

RulesConfig.DEFAULT_PRESET = "Martinique"

-- Chaque appel renvoie une nouvelle table.
local PRESETS: { [string]: () -> Config } = {
	Martinique = function(): Config
		return {
			name = "Martinique",
			maxPip = 6,
			playerCount = 3,
			handSize = 7, -- les 7 dominos restants ne servent pas (pas de pioche)

			-- TODO (propriétaire) : plus haut double ou gagnant précédent au premier coup
			openingRule = "highestDouble",
			-- TODO (propriétaire) : cas où les 7 doubles ne sont pas distribués / aucun double
			noDoubleFallback = "heaviestTile",
			-- TODO (propriétaire) : obligation de poser le double d'ouverture
			mustPlayOpeningTile = true,
			-- TODO (propriétaire) : le gagnant de la manche relance-t-il ?
			nextRoundStarter = "previousWinner",
			-- TODO (propriétaire) : qui commence après une manche nulle
			voidRoundStarter = "openingRule",
			-- TODO (propriétaire) : plus petit total gagne, ou manche nulle
			blockRule = "lowestPipsWins",
			-- TODO (propriétaire) : départage en cas d'égalité
			blockTieRule = "void",

			winsToMatch = 3,
			cochonMaxScore = 0,

			-- TODO (propriétaire) : capot (définition et bonus), non implémenté
			capotEnabled = false,
			-- TODO (propriétaire) : mode 4 joueurs en équipes, non implémenté
			teamsEnabled = false,
		}
	end,
}

function RulesConfig.get(presetName: string?): Config
	local name = presetName or RulesConfig.DEFAULT_PRESET
	local preset = PRESETS[name]
	assert(preset ~= nil, `Préréglage inconnu : {name}`)
	return preset()
end

return RulesConfig
