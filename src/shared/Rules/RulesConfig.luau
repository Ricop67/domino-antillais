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

-- Choix du propriétaire (29 nov.) : tables à 4 chaises, 4 joueurs chacun pour soi, les 28 dominos distribués.
RulesConfig.DEFAULT_PRESET = "Martinique4"

-- Chaque appel renvoie une nouvelle table.
local function martinique(): Config
	return {
		name = "Martinique",
		maxPip = 6,
		playerCount = 3,
		handSize = 7, -- les 7 dominos restants ne servent pas (pas de pioche)

		-- Confirmé : 1re manche ouverte par le plus haut double (à poser), sinon le domino le plus lourd ;
		-- ensuite le gagnant de la manche précédente ouvre avec le domino de son choix.
		openingRule = "highestDouble",
		noDoubleFallback = "heaviestTile",
		mustPlayOpeningTile = true,
		nextRoundStarter = "previousWinner",
		voidRoundStarter = "openingRule",
		-- Confirmé : blocage, la main au plus petit total gagne ; égalité, manche nulle.
		blockRule = "lowestPipsWins",
		blockTieRule = "void",

		winsToMatch = 3,
		cochonMaxScore = 0,

		-- Confirmé : capot = gagner la partie sans qu'aucun autre joueur n'ait gagné une manche (3-0).
		-- Pas de bonus : annoncé en fin de partie et compté dans les stats.
		capotEnabled = true,
		-- Hors MVP : mode 4 joueurs en équipes, non implémenté
		teamsEnabled = false,
	}
end

local PRESETS: { [string]: () -> Config } = {
	Martinique = martinique,
	-- Même règle à 4 joueurs, chacun pour soi : 4 x 7 = les 28 dominos en jeu (rien ne dort).
	Martinique4 = function(): Config
		local config = martinique()
		config.name = "Martinique à 4"
		config.playerCount = 4
		config.handSize = 7
		return config
	end,
}

function RulesConfig.get(presetName: string?): Config
	local name = presetName or RulesConfig.DEFAULT_PRESET
	local preset = PRESETS[name]
	assert(preset ~= nil, `Préréglage inconnu : {name}`)
	return preset()
end

return RulesConfig
