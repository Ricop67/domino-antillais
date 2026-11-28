--!strict
-- Chances affichées au joueur pour les sacs madras (booster GRATUIT, gagné en jouant).
-- Copie de PlayerStats.PACK_ODDS (le serveur tire au sort) ; les tests vérifient que les deux sont identiques.
-- Pur : aucun require ni API Roblox.

export type Rarity = "common" | "rare" | "epic" | "legendary"
export type Odds = { rarity: Rarity, percent: number }

local PackOdds = {}

PackOdds.EVERY_MATCHES = 3 -- un sac toutes les 3 parties jouées
PackOdds.LIST = table.freeze({
	table.freeze({ rarity = "common" :: Rarity, percent = 70 }),
	table.freeze({ rarity = "rare" :: Rarity, percent = 22 }),
	table.freeze({ rarity = "epic" :: Rarity, percent = 7 }),
	table.freeze({ rarity = "legendary" :: Rarity, percent = 1 }),
} :: { Odds })

return PackOdds
