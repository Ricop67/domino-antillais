--!strict
-- Définition des dominos. Module pur : aucun require, aucune API Roblox.

export type Tile = {
	id: number,
	a: number, -- toujours a <= b
	b: number,
}

local TileDefs = {}

-- Identifiant stable : [0|0]=1, [0|1]=2, ..., [6|6]=28 en double-six.
function TileDefs.getId(a: number, b: number, maxPip: number): number
	local low, high = math.min(a, b), math.max(a, b)
	-- nombre de dominos dont le plus petit côté est inférieur à low
	local before = low * (maxPip + 1) - low * (low - 1) // 2
	return before + (high - low) + 1
end

-- Jeu complet, non mélangé, trié par identifiant.
function TileDefs.createDeck(maxPip: number): { Tile }
	local deck: { Tile } = {}
	for a = 0, maxPip do
		for b = a, maxPip do
			table.insert(deck, table.freeze({ id = #deck + 1, a = a, b = b }))
		end
	end
	return deck
end

function TileDefs.isDouble(tile: Tile): boolean
	return tile.a == tile.b
end

function TileDefs.pips(tile: Tile): number
	return tile.a + tile.b
end

return TileDefs
