--!strict
-- Chaînes réelles pour les tests de mise en page : chaque étape de parties jouées au hasard par le moteur.

local RulesConfig = require("../../src/shared/Rules/RulesConfig")
local RulesEngine = require("../../src/shared/Rules/RulesEngine")
local TileDefs = require("../../src/shared/Rules/TileDefs")
local makeRng = require("./Rng")

export type Sample = {
	chain: { RulesEngine.PlacedTile },
	anchor: number, -- index du domino d'ouverture (comme chainAnchor envoyé par le serveur)
}

local function generate(count: number, seed: number?): { Sample }
	local samples: { Sample } = {}
	local rng = makeRng(seed or 2024)
	local deck = TileDefs.createDeck(6)
	while #samples < count do
		local config = RulesConfig.get()
		config.playerCount = if #samples % 3 == 0 then 4 else 3
		local state = RulesEngine.newMatch(config, deck, rng)
		while state.phase == "Playing" and #samples < count do
			local moves = RulesEngine.getLegalMoves(state)
			state = RulesEngine.applyMove(state, moves[rng(1, #moves)])
			local openingId: number? = nil
			for _, entry in state.history do
				if entry.kind == "play" then
					openingId = entry.tileId
					break
				end
			end
			for index, placed in state.chain do
				if placed.tileId == openingId then
					table.insert(samples, { chain = table.clone(state.chain), anchor = index })
				end
			end
		end
	end
	return samples
end

return { generate = generate }
