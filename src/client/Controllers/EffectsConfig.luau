--!strict
-- Réglages des sons et effets. Aucun require ni API Roblox (testé sous Lune).
-- Sons : laisser "" tant qu'aucun son n'est choisi (aucune erreur, rien n'est joué).
-- Accepte un numéro ("1234567") ou un identifiant complet ("rbxassetid://1234567").
-- Uniquement des sons de la bibliothèque Roblox ou des créations originales (pas de musique commerciale).

export type SoundName =
	"clack"
	| "tocToc"
	| "deal"
	| "myTurn"
	| "invalid"
	| "roundWin"
	| "roundLose"
	| "matchWin"
	| "cochon"

local EffectsConfig = {}

EffectsConfig.SOUND_IDS = table.freeze({
	clack = "", -- domino claqué sur la table
	tocToc = "", -- boudé : toc toc sur la table
	deal = "", -- mélange / distribution
	myTurn = "", -- c'est à moi
	invalid = "", -- domino injouable touché
	roundWin = "",
	roundLose = "",
	matchWin = "",
	cochon = "",
} :: { [SoundName]: string })

-- Voix de la tchatche, une par phrase (identifiants de shared/QuickChat). "" = pas de voix.
EffectsConfig.CHAT_VOICE_IDS = table.freeze({
	bonjou = "",
	dormi = "",
	soley = "",
	lekol = "",
	lou = "",
	leson = "",
	kochon = "",
	ayayay = "",
	misa = "",
	ayen = "",
	anko = "",
	mesi = "",
} :: { [string]: string })

EffectsConfig.SOUND_VOLUME = 0.7

-- Secousse de l'interface au claquer (pixels au départ, puis amortie).
EffectsConfig.SHAKE_PIXELS = table.freeze({
	strong = 9,
	soft = 4,
	off = 0,
})
EffectsConfig.SHAKE_SECONDS = 0.18

-- Animation de pose.
EffectsConfig.FLY_SECONDS = 0.24 -- trajet main -> table
EffectsConfig.LIFT_SCALE = 1.15 -- domino soulevé pendant le trajet
EffectsConfig.LAND_SCALE = 0.9 -- écrasé au contact
EffectsConfig.BOUNCE_SECONDS = 0.28 -- rebond vers la taille normale
EffectsConfig.RELAYOUT_SECONDS = 0.2 -- quand la chaîne se réorganise

-- Renvoie l'identifiant Roblox complet, ou nil si vide ou invalide.
function EffectsConfig.toAssetId(value: string): string?
	local trimmed = string.match(value, "^%s*(.-)%s*$") or ""
	if trimmed == "" then
		return nil
	end
	if string.match(trimmed, "^%d+$") then
		return `rbxassetid://{trimmed}`
	end
	if string.match(trimmed, "^rbxassetid://%d+$") then
		return trimmed
	end
	return nil
end

return EffectsConfig
