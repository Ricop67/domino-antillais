--!strict
-- Points d'accroche pour les sons et les effets. Vides en v1 : à remplir à l'étape effets
-- (sons, claquement, tremblement de caméra), avec une option pour les désactiver.

local GameClient = require(script.Parent.GameClient)

local Effects: GameClient.Hooks = {
	-- TODO : bruit de mélange des dominos
	onDeal = function(_roundNumber: number) end,
	-- TODO : petit signal quand c'est mon tour
	onTurnStart = function(_seat: number, _isMine: boolean) end,
	-- TODO : claquement du domino + tremblement de caméra
	onTilePlaced = function(_seat: number, _tileId: number, _side: GameClient.Side?, _isMine: boolean) end,
	-- TODO : toc toc sur la table
	onPass = function(_seat: number, _isMine: boolean) end,
	-- TODO : annonce « boudé » avant le passage automatique
	onBoude = function() end,
	-- TODO : léger refus visuel sur le domino
	onInvalidTap = function(_tileId: number) end,
	-- TODO : son de fin de manche
	onRoundEnd = function(_result: GameClient.RoundResult, _iWon: boolean) end,
	-- TODO : fin de partie, cochon
	onMatchEnd = function(_result: GameClient.MatchResult, _iWon: boolean, _iAmCochon: boolean) end,
}

return Effects
