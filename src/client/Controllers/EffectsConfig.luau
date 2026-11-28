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
	| "chatPop"
	| "tableBreak"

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
	chatPop = "", -- bulle de tchatche (joué quand la phrase n'a pas de voix)
	tableBreak = "", -- coup final réussi : la table casse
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

-- Son d'une bulle de tchatche : la voix de la phrase si elle existe, sinon le petit « pop ».
function EffectsConfig.chatSound(phraseId: string): "voice" | "pop"
	local id = EffectsConfig.CHAT_VOICE_IDS[phraseId]
	return if id and EffectsConfig.toAssetId(id) then "voice" else "pop"
end

-- Secousse de l'interface au claquer (pixels au départ, puis amortie).
EffectsConfig.SHAKE_PIXELS = table.freeze({
	strong = 9,
	soft = 4,
	off = 0,
})
-- Bandes-son des coups finals (générées : python tools/generate_sounds.py), une par version.
-- Clés : « <id du coup final>_long » et « <id>_short » (FinisherCatalog). "" : rien n'est joué.
EffectsConfig.FINISHER_SOUND_IDS = table.freeze({
	kout_tonne_long = "",
	kout_tonne_short = "",
	ti_jean_long = "",
	ti_jean_short = "",
	tantie_pilon_long = "",
	tantie_pilon_short = "",
	la_ka_long = "",
	la_ka_short = "",
	pecheur_long = "",
	pecheur_short = "",
	tonton_dunk_long = "",
	tonton_dunk_short = "",
	capitaine_yole_long = "",
	capitaine_yole_short = "",
	soucougnan_long = "",
	soucougnan_short = "",
	vaval_long = "",
	vaval_short = "",
} :: { [string]: string })

EffectsConfig.SHAKE_SECONDS = 0.18
EffectsConfig.BREAK_SHAKE_SCALE = 4 -- casse de table : secousse bien plus forte...
EffectsConfig.BREAK_SHAKE_SECONDS = 1.1 -- ... et bien plus longue

-- Animation de pose.
EffectsConfig.FLY_SECONDS = 0.24 -- trajet main -> table
EffectsConfig.LIFT_SCALE = 1.15 -- domino soulevé pendant le trajet
EffectsConfig.LAND_SCALE = 0.9 -- écrasé au contact
EffectsConfig.BOUNCE_SECONDS = 0.28 -- rebond vers la taille normale
EffectsConfig.RELAYOUT_SECONDS = 0.2 -- quand la chaîne se réorganise

-- Tout ce qui dépend de la force de frappe (0 = posé doux, 1 = gros claquement).
export type Slam = {
	lift: number, -- 3D : hauteur de l'élan au-dessus de la place (studs)
	slamSeconds: number, -- durée de la frappe (plus courte = plus fort)
	landScale: number, -- 2D : écrasement au contact
	trembleStuds: number, -- 3D : déplacement des dominos déjà posés
	trembleDegrees: number, -- rotation des dominos déjà posés
	trembleSeconds: number,
	shakeScale: number, -- multiplie l'amplitude de la secousse réglée
	volume: number, -- multiplie le volume du claquement
	pitch: number, -- vitesse de lecture : plus grave quand ça frappe fort
}

function EffectsConfig.slam(power: number): Slam
	local p = if power ~= power then 0.5 else math.clamp(power, 0, 1)
	return {
		lift = 0.4 + 1.1 * p,
		slamSeconds = 0.22 - 0.12 * p,
		landScale = 0.95 - 0.12 * p,
		trembleStuds = 0.01 + 0.06 * p,
		trembleDegrees = 1 + 7 * p,
		trembleSeconds = 0.35 + 0.25 * p,
		shakeScale = 0.35 + 0.95 * p,
		volume = 0.45 + 0.55 * p,
		pitch = 1.08 - 0.15 * p,
	}
end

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
