--!strict
-- Bijoux en or créoles, portés au poignet de la main 3D qui pose les dominos.
-- Récompenses d'exploits uniquement : débloqués par les stats sauvegardées, jamais vendus.
-- Pur : aucun require ni API Roblox. Partagé : le client dessine, le serveur valide le bijou porté.

export type Rgb = { number }

-- Statistique sauvegardée qui débloque le bijou (champ de PlayerStats.Stats).
export type StatKey = "matchesPlayed" | "matchesWon" | "roundsWon" | "cochonsInflicted" | "capots"

-- links : maillons (alternés comme une maille forçat) ; beads : grains ronds ; bangle : jonc plein.
export type JewelStyle = "links" | "beads" | "bangle"

export type Jewel = {
	id: string,
	name: string,
	description: string,
	condition: string, -- ce qu'il faut faire, affiché tel quel
	stat: StatKey,
	goal: number,
	style: JewelStyle,
	rows: number, -- rangs côte à côte au poignet
	charm: boolean, -- petit domino en or accroché
	color: Rgb,
}

local JewelCatalog = {}

JewelCatalog.NONE = "" -- aucun bijou porté

local GOLD = table.freeze({ 222, 178, 60 })
local PALE_GOLD = table.freeze({ 236, 204, 112 })
local DEEP_GOLD = table.freeze({ 198, 146, 40 })

local function jewel(entry: Jewel): Jewel
	return table.freeze(entry)
end

-- Du plus facile au plus dur.
JewelCatalog.LIST = table.freeze({
	jewel({
		id = "gourmette",
		name = "Gourmette en or",
		description = "Le premier bijou, celui qu'on reçoit en famille.",
		condition = "Gagner 3 parties",
		stat = "matchesWon",
		goal = 3,
		style = "links",
		rows = 1,
		charm = false,
		color = GOLD,
	}),
	jewel({
		id = "grenn",
		name = "Bracelet grains d'or",
		description = "Des grains d'or ronds, comme le collier des grandes occasions.",
		condition = "Jouer 25 parties",
		stat = "matchesPlayed",
		goal = 25,
		style = "beads",
		rows = 1,
		charm = false,
		color = PALE_GOLD,
	}),
	jewel({
		id = "jonc",
		name = "Jonc créole",
		description = "Un jonc plein qui sonne sur la table à chaque domino.",
		condition = "Faire 10 cochons",
		stat = "cochonsInflicted",
		goal = 10,
		style = "bangle",
		rows = 2,
		charm = false,
		color = GOLD,
	}),
	jewel({
		id = "kapo",
		name = "Bracelet du capot",
		description = "Un petit domino en or pour se souvenir du 3-0.",
		condition = "Réussir un capot",
		stat = "capots",
		goal = 1,
		style = "links",
		rows = 1,
		charm = true,
		color = DEEP_GOLD,
	}),
	jewel({
		id = "forsa",
		name = "Chaîne forçat",
		description = "La grosse maille forçat, double rang.",
		condition = "Gagner 50 parties",
		stat = "matchesWon",
		goal = 50,
		style = "links",
		rows = 2,
		charm = false,
		color = GOLD,
	}),
	jewel({
		id = "tonton",
		name = "Chaîne du Tonton",
		description = "Trois rangs et le domino d'or : tout le quartier sait qui tu es.",
		condition = "Gagner 150 manches",
		stat = "roundsWon",
		goal = 150,
		style = "links",
		rows = 3,
		charm = true,
		color = DEEP_GOLD,
	}),
} :: { Jewel })

local BY_ID: { [string]: Jewel } = {}
for _, entry in JewelCatalog.LIST do
	BY_ID[entry.id] = entry
end
JewelCatalog.BY_ID = table.freeze(BY_ID)

-- nil pour « aucun bijou » ou un identifiant inconnu.
function JewelCatalog.get(id: string?): Jewel?
	if id == nil then
		return nil
	end
	return BY_ID[id]
end

-- Valeur d'une stat (données venues du réseau ou d'un vieux profil : on vérifie le type).
local function statValue(stats: any, key: StatKey): number
	if typeof(stats) ~= "table" then
		return 0
	end
	local value = stats[key]
	return if typeof(value) == "number" then value else 0
end

-- Avancement vers le bijou : (valeur actuelle plafonnée à l'objectif, objectif).
function JewelCatalog.progress(entry: Jewel, stats: any): (number, number)
	return math.min(statValue(stats, entry.stat), entry.goal), entry.goal
end

function JewelCatalog.isUnlocked(entry: Jewel, stats: any): boolean
	return statValue(stats, entry.stat) >= entry.goal
end

-- Ensemble des bijoux débloqués (sert aussi à valider le bijou porté côté serveur).
function JewelCatalog.unlockedSet(stats: any): { [string]: boolean }
	local set: { [string]: boolean } = {}
	for _, entry in JewelCatalog.LIST do
		if JewelCatalog.isUnlocked(entry, stats) then
			set[entry.id] = true
		end
	end
	return set
end

-- Bijoux débloqués entre deux états des stats (fin de partie), dans l'ordre du catalogue.
function JewelCatalog.newlyUnlocked(before: any, after: any): { Jewel }
	local fresh: { Jewel } = {}
	for _, entry in JewelCatalog.LIST do
		if JewelCatalog.isUnlocked(entry, after) and not JewelCatalog.isUnlocked(entry, before) then
			table.insert(fresh, entry)
		end
	end
	return fresh
end

return JewelCatalog
