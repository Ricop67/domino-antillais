--!strict
-- Catalogue des coups finals (cinématiques façon animé quand le dernier domino fait gagner la partie).
-- Purement cosmétiques : aucun ne donne d'avantage. Pur : aucun require ni API Roblox (client et serveur).
-- Minutage repris des storyboards : version longue la première fois, courte ensuite, impact = casse.
-- Textes créoles (phrases, onomatopées) À FAIRE VALIDER par un locuteur avant la sortie.

export type Rgb = { number }

export type PriceKind = "free" | "coins" | "robux"

export type Price = {
	kind: PriceKind,
	amount: number,
	gamePassId: number, -- Robux : 0 tant que le Game Pass n'est pas créé
}

-- Comment la table part : morceaux, deux moitiés, fleur, étoile, envol, eau, confettis, aspiration.
export type BreakStyle = "grid" | "halves" | "petals" | "star" | "launch" | "sink" | "confetti" | "vacuum" | "explode"

export type Timing = {
	seconds: number, -- durée totale (sans les arrêts sur image)
	impact: number, -- instant de l'impact : la table part
}

export type Finisher = {
	id: string,
	name: string,
	character: string, -- qui le joue (affiché sur la carte)
	description: string,
	phrase: string?, -- bulle de la pose finale
	words: { string }, -- onomatopées, dans l'ordre (la première à l'impact)
	color: Rgb, -- couleur des titres
	breakStyle: BreakStyle,
	long: Timing,
	short: Timing,
	price: Price,
	event: string?, -- nil : toujours en vente ; sinon seulement pendant cet évènement (EVENTS)
	-- vraies animations publiées sur Roblox, par moment du coup final (« dunk » -> "1234567") ;
	-- un moment absent ou "" : pose animée par code en attendant
	animations: { [string]: string },
}

export type EventWindow = {
	id: string,
	name: string,
	startsAt: number, -- secondes Unix (UTC)
	endsAt: number,
}

local FinisherCatalog = {}

FinisherCatalog.DEFAULT_ID = "kout_tonne"

-- Identifiants des Game Passes des coups finals en Robux (0 = pas encore créé : « Bientôt »).
FinisherCatalog.GAME_PASS_IDS = table.freeze({
	tonton_dunk = 0,
	capitaine_yole = 0,
	vaval = 0,
	soucougnan = 0,
} :: { [string]: number })

-- Jours civils -> secondes Unix (algorithme de Howard Hinnant, sans API de date).
function FinisherCatalog.unixTime(year: number, month: number, day: number, hour: number?): number
	local y = if month <= 2 then year - 1 else year
	local era = (if y >= 0 then y else y - 399) // 400
	local yearOfEra = y - era * 400
	local monthIndex = (month + 9) % 12
	local dayOfYear = (153 * monthIndex + 2) // 5 + day - 1
	local dayOfEra = yearOfEra * 365 + yearOfEra // 4 - yearOfEra // 100 + dayOfYear
	local days = era * 146097 + dayOfEra - 719468
	return days * 86400 + (hour or 0) * 3600
end

local MARTINIQUE_TO_UTC = 4 -- la Martinique est à UTC-4 toute l'année

-- Évènements (heure de la Martinique). Carnaval 2027 : jusqu'au mercredi des Cendres inclus (10 févr.).
FinisherCatalog.EVENTS = table.freeze({
	carnaval = table.freeze({
		id = "carnaval",
		name = "Carnaval",
		startsAt = FinisherCatalog.unixTime(2027, 1, 11, MARTINIQUE_TO_UTC),
		endsAt = FinisherCatalog.unixTime(2027, 2, 11, MARTINIQUE_TO_UTC),
	}),
} :: { [string]: EventWindow })

local function price(kind: PriceKind, amount: number, id: string?): Price
	return table.freeze({
		kind = kind,
		amount = amount,
		gamePassId = if kind == "robux" and id then FinisherCatalog.GAME_PASS_IDS[id] or 0 else 0,
	})
end

local function timing(seconds: number, impact: number): Timing
	return table.freeze({ seconds = seconds, impact = impact })
end

local function finisher(entry: Finisher): Finisher
	table.freeze(entry.animations)
	table.freeze(entry.words)
	table.freeze(entry.color)
	return table.freeze(entry)
end

FinisherCatalog.LIST = table.freeze({
	finisher({
		id = "kout_tonne",
		name = "Kout Tonnè",
		character = "Toi",
		description = "Ta main claque, la foudre tombe : le coup final de tout le monde.",
		phrase = "Domino !",
		words = { "BLAM !" },
		color = { 255, 200, 40 },
		breakStyle = "grid",
		long = timing(4.7, 2.1),
		short = timing(2.5, 0.9),
		price = price("free", 0),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "ti_jean",
		name = "Ti Jean l'Horizon",
		character = "Ti Jean",
		description = "D'un coup de pied, la table file jusqu'à l'horizon… et devient une étoile.",
		phrase = "Ti Jan pa ka pè !",
		words = { "PAF !", "DING !" },
		color = { 255, 214, 60 },
		breakStyle = "launch",
		long = timing(5.5, 2.6),
		short = timing(2.2, 0.6),
		price = price("coins", 300),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "tantie_pilon",
		name = "Tantie Pilon",
		character = "Tantie",
		description = "Une grand-mère toute douce… et un pilon géant. Le plateau s'ouvre comme une fleur.",
		phrase = "Pa fè mwen kolè !",
		words = { "PAM !", "KRAAK !" },
		color = { 255, 255, 255 },
		breakStyle = "petals",
		long = timing(6.2, 2.8),
		short = timing(2.5, 0.5),
		price = price("coins", 800),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "la_ka",
		name = "La Ka",
		character = "Le tanbouyé",
		description = "La table devient un ka : sept coups, puis l'onde qui fend tout.",
		phrase = "Tanbou pa ka mantiw !",
		words = { "DOUM !", "BA-DOUM !" },
		color = { 230, 60, 40 },
		breakStyle = "star",
		long = timing(6.0, 3.7),
		short = timing(2.5, 0.8),
		price = price("coins", 1200),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "pecheur",
		name = "Le Pêcheur d'Épervier",
		character = "Le pêcheur",
		description = "L'épervier s'ouvre en cercle parfait et emporte la table sous l'eau.",
		phrase = "Lanmè ka bay !",
		words = { "FLOOUCH !" },
		color = { 150, 220, 255 },
		breakStyle = "sink",
		long = timing(6.5, 3.0),
		short = timing(2.5, 0.8),
		price = price("coins", 1500),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "tonton_dunk",
		name = "Tonton Dunk",
		character = "Tonton",
		description = "Dix pas en arrière, l'aura s'allume… il s'envole, salto, et plonge : la table explose.",
		phrase = "Pa ni pwoblèm !",
		words = { "BWOUM !" },
		color = { 255, 220, 40 },
		breakStyle = "explode", -- le plongeon fait exploser la table
		long = timing(16.5, 12.5),
		short = timing(3.0, 1.2),
		price = price("robux", 99, "tonton_dunk"),
		event = nil,
		animations = {
			standUp = "", -- se lève de sa chaise, calme
			walkBack = "", -- dix pas en arrière, de plus en plus vite
			spinBall = "", -- arrêt net, fait tourner le domino sur un doigt
			taunt = "", -- pointe la table, sourire en coin
			run = "", -- course vers la table, bras en arrière
			jump = "", -- grand saut, bras levé
			dunk = "", -- claque vers le bas
			land = "", -- retombe accroupi, poing au sol, relève la tête
		},
	}),
	finisher({
		id = "capitaine_yole",
		name = "Capitaine Yole",
		character = "Le capitaine",
		description = "La table devient une yole couchée sur l'eau… un coup de vent, et elle fend la vague.",
		phrase = "Nou pass !",
		words = { "SHHHWAK !" },
		color = { 200, 235, 255 },
		breakStyle = "grid",
		long = timing(7.0, 3.4),
		short = timing(3.0, 0.8),
		price = price("robux", 149, "capitaine_yole"),
		event = nil,
		animations = {},
	}),
	finisher({
		id = "soucougnan",
		name = "Soucougnan",
		character = "Le petit Soucougnan",
		description = "Une petite boule de lumière farceuse aspire les dominos… et les recrache en feu d'artifice.",
		phrase = "Coucou !",
		words = { "FWIIIP !", "POP !" },
		color = { 255, 200, 90 },
		breakStyle = "vacuum",
		long = timing(5.5, 2.8),
		short = timing(2.2, 0.5),
		price = price("robux", 129, "soucougnan"),
		event = "carnaval",
		animations = {},
	}),
	finisher({
		id = "vaval",
		name = "Vaval",
		character = "Vaval, roi du Carnaval",
		description = "Le géant de carton se dresse et écrase la table : confettis et feux d'artifice.",
		phrase = "Vaval la !",
		words = { "BWAM !" },
		color = { 230, 40, 40 },
		breakStyle = "confetti",
		long = timing(7.0, 3.2),
		short = timing(3.0, 0.6),
		price = price("robux", 199, "vaval"),
		event = "carnaval",
		animations = {},
	}),
} :: { Finisher })

local BY_ID: { [string]: Finisher } = {}
for _, entry in FinisherCatalog.LIST do
	BY_ID[entry.id] = entry
end
FinisherCatalog.BY_ID = table.freeze(BY_ID)

-- Coup final connu, sinon celui par défaut.
function FinisherCatalog.get(id: string?): Finisher
	return (if id then BY_ID[id] else nil) or BY_ID[FinisherCatalog.DEFAULT_ID]
end

function FinisherCatalog.isValid(id: any): boolean
	return typeof(id) == "string" and BY_ID[id] ~= nil
end

-- En vente maintenant ? (les coups finals d'évènement ne s'achètent que pendant l'évènement ;
-- une fois obtenus, ils restent à vie)
function FinisherCatalog.isOnSale(entry: Finisher, now: number): boolean
	local eventId = entry.event
	if eventId == nil then
		return true
	end
	local window = FinisherCatalog.EVENTS[eventId]
	return window ~= nil and now >= window.startsAt and now < window.endsAt
end

-- Coup final acheté avec ce Game Pass (nil si inconnu ou identifiant 0).
function FinisherCatalog.byGamePass(gamePassId: number): Finisher?
	if gamePassId <= 0 then
		return nil
	end
	for _, entry in FinisherCatalog.LIST do
		if entry.price.kind == "robux" and entry.price.gamePassId == gamePassId then
			return entry
		end
	end
	return nil
end

-- Version jouée : longue la première fois que ce joueur voit ce coup final, courte ensuite.
function FinisherCatalog.timingFor(entry: Finisher, seenBefore: boolean): Timing
	return if seenBefore then entry.short else entry.long
end

return FinisherCatalog
