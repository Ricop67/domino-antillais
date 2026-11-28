--!strict
-- Textures des effets des coups finals (générées : python tools/generate_vfx.py, dans assets/vfx/).
-- Après import dans Roblox, coller chaque identifiant ici ("1234567" ou "rbxassetid://1234567").
-- "" : l'effet simple d'avant est gardé (aucune erreur). Aucun require ni API Roblox (testable sous Lune).

export type TextureName = "impactBurst" | "impactBurstInverse" | "speedLines" | "smoke" | "flame" | "kira" | "confetti"

local VfxConfig = {}

VfxConfig.TEXTURES = table.freeze({
	impactBurst = "", -- impact_burst.png : image d'impact façon manga (traits noirs sur blanc)
	impactBurstInverse = "", -- impact_burst_inverse.png : la même en négatif
	speedLines = "", -- speed_lines.png : traits de vitesse (calque transparent)
	smoke = "", -- smoke_4x4.png : fumée animée (planche 4 x 4)
	flame = "", -- flame_4x4.png : flamme animée (planche 4 x 4) : auras, comète
	kira = "", -- kira.png : étincelle à quatre branches
	confetti = "", -- confetti.png
} :: { [TextureName]: string })

-- Identifiant utilisable par Roblox, ou nil si la texture n'est pas encore importée.
function VfxConfig.get(name: TextureName): string?
	local raw = VfxConfig.TEXTURES[name]
	if raw == nil or raw == "" then
		return nil
	end
	if string.match(raw, "^%d+$") then
		return `rbxassetid://{raw}`
	end
	if string.match(raw, "^rbxassetid://%d+$") then
		return raw
	end
	return nil
end

return VfxConfig
