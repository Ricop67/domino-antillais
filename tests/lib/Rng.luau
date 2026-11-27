--!strict
-- Hasard reproductible pour les tests Lune (Park-Miller).

export type Rng = (min: number, max: number) -> number

local function makeRng(seed: number): Rng
	local current = seed % 2147483646 + 1
	return function(min: number, max: number): number
		current = (current * 48271) % 2147483647
		return min + current % (max - min + 1)
	end
end

return makeRng
