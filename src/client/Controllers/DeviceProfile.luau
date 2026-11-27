--!strict
-- Choix automatique 2D / 3D selon l'appareil. Aucun require ni API Roblox (testé sous Lune).
-- 1. Au départ : qualité graphique réglée bas par le joueur -> 2D.
-- 2. En 3D : on mesure les images par seconde quelques secondes ; trop lent -> 2D.
-- Un choix fait par le joueur dans les réglages n'est jamais remplacé.

export type ViewMode = "3d" | "2d"

local DeviceProfile = {}

DeviceProfile.LOW_QUALITY_MAX = 3 -- niveaux 1 à 3 (sur 10) : 2D d'office
DeviceProfile.MIN_FPS = 25
DeviceProfile.WARMUP_SECONDS = 2 -- ignorées (chargement de la scène)
DeviceProfile.SAMPLE_SECONDS = 4
DeviceProfile.MIN_SAMPLES = 30

-- qualityLevel : 1 à 10, ou nil si la qualité est en automatique.
function DeviceProfile.initialMode(qualityLevel: number?): ViewMode
	if qualityLevel ~= nil and qualityLevel <= DeviceProfile.LOW_QUALITY_MAX then
		return "2d"
	end
	return "3d"
end

-- Médiane des durées d'image (secondes) : résiste aux à-coups isolés.
function DeviceProfile.isTooSlow(frameTimes: { number }): boolean
	if #frameTimes < DeviceProfile.MIN_SAMPLES then
		return false
	end
	local sorted = table.clone(frameTimes)
	table.sort(sorted)
	local middle = #sorted // 2
	local median = if #sorted % 2 == 0 then (sorted[middle] + sorted[middle + 1]) / 2 else sorted[middle + 1]
	return median > 1 / DeviceProfile.MIN_FPS
end

return DeviceProfile
