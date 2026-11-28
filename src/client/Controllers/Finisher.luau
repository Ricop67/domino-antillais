--!strict
-- Coup final : jauge du dernier domino qui fait gagner la partie, et seuil de la casse de table.
-- Purement visuel : la force ne change jamais le résultat (le serveur ne s'en sert que pour l'affichage).
-- Aucun require ni API Roblox (testé sous Lune).

local Finisher = {}

Finisher.PERIOD = 1.2 -- secondes pour un aller-retour du curseur
Finisher.ZONE_MIN = 0.8 -- zone dorée en haut de la jauge
Finisher.ZONE_MAX = 0.94
Finisher.PERFECT_POWER = 1 -- jauge réussie : seule façon d'atteindre la casse
Finisher.MISSED_MAX_POWER = 0.85 -- jauge ratée : gros claquement, mais la table tient
Finisher.BREAK_POWER = 0.95 -- à partir de là, la table casse (voir GameClient.BREAK_POWER)
-- La cinématique elle-même (minutage, styles) : shared/FinisherCatalog et FinisherEngine.

-- Position du curseur (0 en bas, 1 en haut) après `elapsed` secondes : aller-retour régulier.
function Finisher.value(elapsed: number): number
	if elapsed ~= elapsed or elapsed < 0 then
		return 0
	end
	local phase = (elapsed / Finisher.PERIOD) % 1
	return if phase < 0.5 then phase * 2 else 2 - phase * 2
end

function Finisher.isPerfect(value: number): boolean
	return value >= Finisher.ZONE_MIN and value <= Finisher.ZONE_MAX
end

-- Force envoyée au serveur selon l'endroit où le joueur a arrêté le curseur.
function Finisher.powerFor(value: number): number
	if Finisher.isPerfect(value) then
		return Finisher.PERFECT_POWER
	end
	return math.clamp(value, 0.2, Finisher.MISSED_MAX_POWER)
end

return Finisher
