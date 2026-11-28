--!strict
-- Catalogue des nappes madras (motifs générés par code, aucune image). Pur : aucun require ni API Roblox.
-- Partagé : le client dessine la nappe, le serveur valide le choix sauvegardé.
-- Couleurs en { r, g, b } (0-255) ; chaque motif est répété dans les deux sens, ses bandes se croisent
-- et leurs transparences créent les carreaux mélangés du madras.
-- Boutique : chaque nappe a un prix (gratuite, en pièces gagnées en jouant, ou en Robux via un Game Pass).
-- Le serveur vérifie toujours la possession ; les pièces ne s'achètent jamais avec des Robux.

export type Rgb = { number }

export type Band = {
	offset: number, -- position dans le motif (pixels)
	width: number,
	color: Rgb,
	transparency: number,
}

export type PriceKind = "free" | "coins" | "robux"

export type Price = {
	kind: PriceKind,
	amount: number, -- pièces ou Robux (0 si gratuite)
	gamePassId: number, -- Robux uniquement : 0 tant que le Game Pass n'est pas créé
}

export type Cloth = {
	id: string,
	name: string, -- affiché au joueur
	description: string, -- d'où vient le nom
	base: Rgb, -- couleur du fond
	repeatPixels: number, -- taille d'un motif
	bands: { Band },
	price: Price,
	sheen: boolean, -- reflet brillant par-dessus le motif (nappes Robux)
	badge: string?, -- petite étiquette dans la boutique
}

local ClothCatalog = {}

ClothCatalog.DEFAULT_ID = "klasik"

-- Identifiants des Game Passes, à créer sur create.roblox.com (Monétisation > Passes) puis à coller ici.
-- 0 = pas encore créé : la nappe s'affiche « Bientôt » dans la boutique et ne peut pas être achetée.
ClothCatalog.GAME_PASS_IDS = table.freeze({
	lo = 0,
	lannuit = 0,
	wayal = 0,
} :: { [string]: number })

local function free(): Price
	return table.freeze({ kind = "free" :: PriceKind, amount = 0, gamePassId = 0 })
end

local function coins(amount: number): Price
	return table.freeze({ kind = "coins" :: PriceKind, amount = amount, gamePassId = 0 })
end

local function robux(id: string, amount: number): Price
	return table.freeze({
		kind = "robux" :: PriceKind,
		amount = amount,
		gamePassId = ClothCatalog.GAME_PASS_IDS[id] or 0,
	})
end

local function band(offset: number, width: number, color: Rgb, transparency: number): Band
	-- les couleurs partagées entre bandes ne sont gelées qu'une fois
	local frozen = if table.isfrozen(color) then color else table.freeze(color)
	return table.freeze({ offset = offset, width = width, color = frozen, transparency = transparency })
end

-- Couleurs reprises par plusieurs nappes
local RED = { 196, 28, 40 }
local DEEP_RED = { 120, 16, 30 }
local GREEN = { 18, 118, 62 }
local YELLOW = { 244, 196, 40 }
local ORANGE = { 236, 120, 24 }
local WHITE = { 255, 250, 235 }
local PURPLE = { 92, 36, 110 }
local BLUE = { 24, 70, 150 }
local TURQUOISE = { 30, 170, 170 }

ClothCatalog.LIST = table.freeze({
	table.freeze({
		id = "klasik",
		name = "Madras klasik",
		description = "Le jaune, le rouge et le vert de la nappe des dimanches.",
		base = table.freeze({ 240, 184, 30 }),
		repeatPixels = 150,
		bands = table.freeze({
			band(0, 38, RED, 0.35),
			band(44, 4, WHITE, 0.45),
			band(54, 24, GREEN, 0.35),
			band(84, 3, DEEP_RED, 0.4),
			band(96, 14, RED, 0.5),
			band(118, 4, GREEN, 0.45),
			band(132, 2, WHITE, 0.5),
		}),
		price = free(),
		sheen = false,
	}),
	table.freeze({
		id = "soley",
		name = "Solèy",
		description = "Orange et rouge, comme le soleil qui se couche sur la mer.",
		base = table.freeze(table.clone(ORANGE)),
		repeatPixels = 140,
		bands = table.freeze({
			band(0, 34, RED, 0.35),
			band(40, 3, WHITE, 0.4),
			band(50, 20, YELLOW, 0.3),
			band(76, 4, PURPLE, 0.45),
			band(90, 16, DEEP_RED, 0.45),
			band(114, 3, YELLOW, 0.4),
			band(124, 6, RED, 0.5),
		}),
		price = coins(100),
		badge = "Première nappe",
		sheen = false,
	}),
	table.freeze({
		id = "lanme",
		name = "Lanmè",
		description = "Bleu et turquoise, la couleur de la mer des Caraïbes.",
		base = table.freeze(table.clone(TURQUOISE)),
		repeatPixels = 150,
		bands = table.freeze({
			band(0, 36, BLUE, 0.35),
			band(42, 4, WHITE, 0.35),
			band(54, 18, YELLOW, 0.45),
			band(80, 3, WHITE, 0.45),
			band(92, 22, BLUE, 0.5),
			band(122, 4, { 10, 40, 90 }, 0.4),
			band(134, 2, YELLOW, 0.45),
		}),
		price = coins(400),
		sheen = false,
	}),
	table.freeze({
		id = "flanbwayan",
		name = "Flanbwayan",
		description = "Rouge vif, comme le flamboyant en fleur.",
		base = table.freeze(table.clone(RED)),
		repeatPixels = 140,
		bands = table.freeze({
			band(0, 30, ORANGE, 0.35),
			band(36, 4, YELLOW, 0.35),
			band(48, 22, DEEP_RED, 0.35),
			band(76, 3, GREEN, 0.4),
			band(88, 14, YELLOW, 0.5),
			band(110, 4, WHITE, 0.5),
			band(122, 8, ORANGE, 0.45),
		}),
		price = coins(600),
		sheen = false,
	}),
	table.freeze({
		id = "jaden",
		name = "Jaden",
		description = "Vert, jaune et orange, comme un jardin créole.",
		base = table.freeze(table.clone(GREEN)),
		repeatPixels = 150,
		bands = table.freeze({
			band(0, 34, YELLOW, 0.35),
			band(40, 4, WHITE, 0.45),
			band(52, 22, ORANGE, 0.4),
			band(80, 3, DEEP_RED, 0.4),
			band(92, 16, YELLOW, 0.5),
			band(116, 4, RED, 0.45),
			band(130, 2, WHITE, 0.5),
		}),
		price = coins(250),
		sheen = false,
	}),
	table.freeze({
		id = "lo",
		name = "Madras Lò",
		description = "Or et noir, avec un reflet brillant. La nappe des champions.",
		base = table.freeze({ 222, 168, 38 }),
		repeatPixels = 140,
		bands = table.freeze({
			band(0, 30, { 30, 22, 14 }, 0.35),
			band(36, 4, { 255, 236, 160 }, 0.3),
			band(48, 20, { 160, 108, 20 }, 0.3),
			band(74, 3, { 30, 22, 14 }, 0.4),
			band(86, 16, { 250, 214, 90 }, 0.35),
			band(108, 4, { 30, 22, 14 }, 0.45),
			band(120, 8, { 160, 108, 20 }, 0.45),
		}),
		price = robux("lo", 25),
		sheen = true,
		badge = "Coup de cœur",
	}),
	table.freeze({
		id = "lannuit",
		name = "Lannuit",
		description = "Bleu nuit, violet et argent, comme une veillée sous les étoiles.",
		base = table.freeze({ 20, 26, 70 }),
		repeatPixels = 150,
		bands = table.freeze({
			band(0, 34, PURPLE, 0.35),
			band(40, 3, { 220, 226, 240 }, 0.3),
			band(52, 22, { 40, 60, 140 }, 0.35),
			band(80, 4, { 220, 226, 240 }, 0.4),
			band(94, 16, { 130, 60, 150 }, 0.45),
			band(118, 3, { 180, 190, 220 }, 0.4),
			band(130, 6, PURPLE, 0.5),
		}),
		price = robux("lannuit", 79),
		sheen = true,
	}),
	table.freeze({
		id = "wayal",
		name = "Madras Wayal",
		description = "Pourpre, or et rouge : la nappe royale des grandes occasions.",
		base = table.freeze({ 110, 20, 60 }),
		repeatPixels = 150,
		bands = table.freeze({
			band(0, 32, { 214, 172, 64 }, 0.3),
			band(38, 4, WHITE, 0.35),
			band(50, 22, RED, 0.35),
			band(78, 3, { 214, 172, 64 }, 0.3),
			band(90, 18, PURPLE, 0.4),
			band(114, 4, { 214, 172, 64 }, 0.35),
			band(126, 8, DEEP_RED, 0.45),
		}),
		price = robux("wayal", 149),
		sheen = true,
		badge = "Prestige",
	}),
} :: { Cloth })

local byId: { [string]: Cloth } = {}
for _, cloth in ClothCatalog.LIST do
	byId[cloth.id] = cloth
end
ClothCatalog.BY_ID = table.freeze(byId)

-- Nappe demandée, ou la nappe par défaut si l'identifiant est inconnu.
function ClothCatalog.get(id: any): Cloth
	return if typeof(id) == "string" and byId[id] then byId[id] else byId[ClothCatalog.DEFAULT_ID]
end

function ClothCatalog.isValid(id: any): boolean
	return typeof(id) == "string" and byId[id] ~= nil
end

-- Nappe suivante parmi celles possédées (toutes si owned est nil), pour le bouton des réglages.
function ClothCatalog.nextId(id: string, owned: { [string]: boolean }?): string
	local choices: { string } = {}
	for _, cloth in ClothCatalog.LIST do
		if owned == nil or owned[cloth.id] or cloth.id == ClothCatalog.DEFAULT_ID then
			table.insert(choices, cloth.id)
		end
	end
	local index = table.find(choices, id)
	if index == nil then
		return ClothCatalog.DEFAULT_ID
	end
	return choices[index % #choices + 1]
end

-- Nappe trouvée par l'identifiant de son Game Pass (achat en Robux).
function ClothCatalog.byGamePass(gamePassId: number): Cloth?
	if gamePassId <= 0 then
		return nil
	end
	for _, cloth in ClothCatalog.LIST do
		if cloth.price.kind == "robux" and cloth.price.gamePassId == gamePassId then
			return cloth
		end
	end
	return nil
end

return ClothCatalog
