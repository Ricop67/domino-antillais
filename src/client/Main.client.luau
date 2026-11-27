--!strict
-- Point d'entrée client. Pas encore d'UI : en debug, affiche l'état reçu dans la sortie.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local DEBUG = true

Remotes.GameState.OnClientEvent:Connect(function(view: any)
	if not DEBUG then
		return
	end
	local hand = {}
	for _, tile in view.yourHand do
		table.insert(hand, `{tile.a}|{tile.b}`)
	end
	print(
		`[Domino] {view.phase} manche {view.roundNumber} siège {view.yourSeat}`
			.. ` tour {view.currentSeat or "-"} coups {#view.legalMoves} main [{table.concat(hand, " ")}]`
	)
end)
