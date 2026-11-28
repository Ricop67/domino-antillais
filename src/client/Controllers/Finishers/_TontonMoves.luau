--!strict
-- Feuille d'animation de Tonton Dunk : chaque mouvement décortiqué en images clés (KeyframeClip).
-- Pur : le module KeyframeClip est passé en paramètre (testé sous Lune : tests/animation.luau).
-- Conventions d'angles : voir KeyframeClip. Temps en secondes de la scène (version longue 16,5 s,
-- impact à 12,5 ; version courte 3 s, impact à 1,2 — FinisherCatalog).
--
-- Principes appliqués : anticipation (on se ramasse avant d'agir), dépassement (on va un peu trop loin puis
-- on revient), décalage (la tête et les avant-bras suivent avec retard), appuis et passages dans les pas,
-- cambrure et bras armé avant la frappe, réception amortie.
--
-- Version longue : il se lève, regarde sous son bakoua, recule de dix pas, fait tourner le double-six,
-- se transforme (aura), pointe la table, se ramasse… et S'ENVOLE depuis là : salto au ralenti très haut
-- au-dessus de la table, puis il plonge et l'explose. Version courte : il bondit sur la table puis dunk.

export type Vec = { number }
export type Pose = { [string]: Vec }
export type Key = { t: number, pose: Pose?, root: Vec?, ease: string? }
export type Clip = { duration: number, keys: { Key }, lag: { [string]: number }? }

export type ClipApi = {
	cycle: (start: number, durations: { number }, stepKeys: (number, number, number) -> { any }) -> { any },
	mirror: (pose: Pose) -> Pose,
}

local TontonMoves = {}

-- Moments de la version longue (le script s'y cale pour le trajet, la caméra et les effets).
TontonMoves.LONG = table.freeze({
	rise = 0,
	gaze = 1.5,
	back = 3.0,
	stop = 6.5,
	power = 8.0,
	point = 9.0,
	coil = 9.55, -- il se ramasse, tout en bas
	launch = 9.75, -- détente : il s'envole depuis là
	apex = 10.8, -- au plus haut, au-dessus de la table
	flipStart = 10.3,
	flipEnd = 11.6, -- un salto avant au ralenti
	dive = 11.9, -- il plonge vers la table
	slam = 12.38,
	impact = 12.5,
	fall = 12.68,
	land = 13.4,
	rise2 = 14.6,
	cross = 15.7,
	duration = 16.5,
})

-- Les dix pas en arrière : de plus en plus courts (il accélère). Somme = 3,5 s.
TontonMoves.WALK_STEPS = table.freeze({ 0.5, 0.44, 0.4, 0.36, 0.33, 0.31, 0.3, 0.29, 0.29, 0.28 })

TontonMoves.SHORT = table.freeze({
	rise = 0,
	leap = 0.15,
	onTable = 0.5,
	spring = 0.62,
	apex = 0.98,
	slam = 1.08,
	impact = 1.2,
	fall = 1.3,
	land = 1.6,
	rise2 = 1.95,
	cross = 2.45,
	duration = 3.0,
})

local function v(x: number, y: number?, z: number?): Vec
	return { x, y or 0, z or 0 }
end

-- Poses de référence -----------------------------------------------------------------------------------
local SIT: Pose = {
	LeftHip = v(90),
	RightHip = v(90),
	LeftKnee = v(-90),
	RightKnee = v(-90),
	LeftShoulder = v(55),
	RightShoulder = v(55),
	LeftElbow = v(35),
	RightElbow = v(35),
	Waist = v(0),
	Neck = v(0),
}

local STAND: Pose = {
	LeftHip = v(0),
	RightHip = v(0),
	LeftKnee = v(0),
	RightKnee = v(0),
	LeftShoulder = v(3, 0, -3),
	RightShoulder = v(3, 0, 3),
	LeftElbow = v(10),
	RightElbow = v(10),
	Waist = v(2),
	Neck = v(0),
}

-- Accroupi sur la table, ramassé avant la détente (version courte).
local CROUCH_TABLE: Pose = {
	RightHip = v(95),
	LeftHip = v(95),
	RightKnee = v(-118),
	LeftKnee = v(-118),
	Waist = v(-32),
	Neck = v(18),
	RightShoulder = v(20),
	RightElbow = v(40),
	LeftShoulder = v(55, 0, -10),
	LeftElbow = v(20),
}

-- Réception de super-héros : genou presque au sol, poing au sol, tête baissée.
local HERO_LAND: Pose = {
	RightHip = v(100),
	RightKnee = v(-118), -- l'écrasement l'emmène vers -126 avant de revenir
	LeftHip = v(35),
	LeftKnee = v(-105),
	Waist = v(-36),
	Neck = v(-24),
	RightShoulder = v(72),
	RightElbow = v(6),
	LeftShoulder = v(-12, 0, -40),
	LeftElbow = v(25),
}

-- Bras croisés, menton levé : « Pa ni pwoblèm ».
local ARMS_CROSSED: Pose = {
	RightShoulder = v(62, 0, -38),
	LeftShoulder = v(58, 0, 38),
	RightElbow = v(118),
	LeftElbow = v(112),
	Waist = v(4),
	Neck = v(8, 10, 0),
	RightHip = v(0, 0, 6),
	LeftHip = v(0, 0, -6),
	RightKnee = v(0),
	LeftKnee = v(0),
}

-- Transformation : jambes écartées, accroupi, bras tendus vers le bas, poitrine en avant, tête en arrière.
local POWER_POSE: Pose = {
	RightHip = v(6, 0, 18),
	LeftHip = v(6, 0, -18),
	RightKnee = v(-30),
	LeftKnee = v(-30),
	RightShoulder = v(-16, 0, 22),
	LeftShoulder = v(-16, 0, -22),
	RightElbow = v(34),
	LeftElbow = v(34),
	Waist = v(12),
	Neck = v(28),
}
local POWER_ROOT: Vec = v(0, -0.3, 0)

local function merge(base: Pose, overrides: Pose): Pose
	local out = table.clone(base)
	for joint, value in overrides do
		out[joint] = value
	end
	return out
end

local function scale(pose: Pose, factor: number): Pose
	local out: Pose = {}
	for joint, value in pose do
		out[joint] = { value[1] * factor, value[2] * factor, value[3] * factor }
	end
	return out
end

local function append(keys: { Key }, more: { Key })
	for _, key in more do
		table.insert(keys, key)
	end
end

-- Marche arrière : appui (pied droit derrière) puis passage (la jambe avant passe derrière).
local function walkBackKeys(K: ClipApi): { Key }
	return K.cycle(TontonMoves.LONG.back, TontonMoves.WALK_STEPS, function(t: number, d: number, index: number)
		local k = 1 + index * 0.05 -- les pas prennent de l'ampleur quand il accélère
		local contact = scale({
			RightHip = v(-22),
			RightKnee = v(-8),
			LeftHip = v(15),
			LeftKnee = v(-5),
			RightShoulder = v(18, 0, 4),
			LeftShoulder = v(-16, 0, -4),
			RightElbow = v(22),
			LeftElbow = v(14),
			Waist = v(-6, 5, 0),
		}, k)
		local passing = scale({
			RightHip = v(-6),
			RightKnee = v(-8),
			LeftHip = v(-4),
			LeftKnee = v(-42),
			RightShoulder = v(4, 0, 4),
			LeftShoulder = v(-2, 0, -4),
			RightElbow = v(16),
			LeftElbow = v(16),
			Waist = v(-4, 0, 0),
		}, k)
		local odd = index % 2 == 1
		return {
			{ t = t, pose = if odd then contact else K.mirror(contact), root = v(0, -0.12 * k, 0) },
			{ t = t + d * 0.5, pose = if odd then passing else K.mirror(passing), root = v(0, 0.07 * k, 0) },
		}
	end)
end

-- Tremblement de puissance : petites secousses rapides du buste et des épaules.
local function trembleKeys(start: number, finish: number, base: Pose, rootY: number): { Key }
	local keys: { Key } = {}
	local t = start
	local flip = 1
	while t < finish do
		table.insert(keys, {
			t = t,
			pose = {
				Waist = v(base.Waist[1] + 2 * flip, flip * 1.5, 0),
				RightShoulder = v(base.RightShoulder[1], 0, base.RightShoulder[3] + 3 * flip),
				LeftShoulder = v(base.LeftShoulder[1], 0, base.LeftShoulder[3] - 3 * flip),
				Neck = v(base.Neck[1] + flip * 2, 0, 0),
			},
			root = v(0.03 * flip, rootY, 0),
			ease = "linear",
		})
		flip = -flip
		t += 0.06
	end
	return keys
end

-- La frappe : bras armé derrière la tête, puis fouet vers le bas, le buste suit (communs aux deux versions).
local function strikeKeys(m: any): { Key }
	return {
		{ t = m.slam, pose = { RightShoulder = v(198), RightElbow = v(50), Waist = v(18) }, ease = "out" },
		{
			t = m.impact - 0.02,
			pose = {
				RightShoulder = v(42),
				RightElbow = v(4),
				LeftShoulder = v(-22, 0, -30),
				Waist = v(-36),
				Neck = v(-12),
				RightHip = v(30),
				RightKnee = v(-20),
				LeftHip = v(24),
				LeftKnee = v(-18),
			},
			ease = "in",
		},
	}
end

-- Après l'impact : suspendu, retombée, réception de super-héros, il se relève, bras croisés.
local function finaleKeys(m: any): { Key }
	return {
		{
			t = m.fall,
			pose = { Waist = v(-30), RightHip = v(16), LeftHip = v(10), RightKnee = v(-25), LeftKnee = v(-22) },
		},
		-- les jambes cherchent le sol, les bras pour l'équilibre
		{
			t = m.land - 0.22,
			pose = {
				RightHip = v(22),
				LeftHip = v(18),
				RightKnee = v(-12),
				LeftKnee = v(-10),
				RightShoulder = v(70, 0, 40),
				LeftShoulder = v(70, 0, -40),
				RightElbow = v(10),
				LeftElbow = v(10),
				Waist = v(-10),
				Neck = v(-5),
			},
			root = v(0, 0.2, 0),
		},
		-- contact : les pieds touchent, les jambes commencent à plier
		{
			t = m.land,
			pose = {
				RightHip = v(55),
				LeftHip = v(30),
				RightKnee = v(-60),
				LeftKnee = v(-45),
				Waist = v(-22),
				Neck = v(-12),
				RightShoulder = v(70, 0, 20),
				LeftShoulder = v(30, 0, -40),
			},
			root = v(0, -0.35, 0),
		},
		-- écrasement : un peu plus bas que la pose finale (amorti), poing au sol
		{
			t = m.land + 0.14,
			pose = merge(HERO_LAND, { RightKnee = v(-126), Waist = v(-40), Neck = v(-28) }),
			root = v(0, -1.02, 0),
			ease = "out",
		},
		{ t = m.land + 0.32, pose = HERO_LAND, root = v(0, -0.95, 0) },
		{ t = m.rise2, pose = merge(HERO_LAND, { Neck = v(-20), Waist = v(-33) }), root = v(0, -0.92, 0) },
		-- la tête se relève avant le corps
		{ t = m.rise2 + (m.cross - m.rise2) * 0.35, pose = { Neck = v(6) } },
		{
			t = m.cross - (m.cross - m.rise2) * 0.15,
			pose = merge(STAND, { Neck = v(6), Waist = v(-2) }),
			root = v(0, 0.05, 0),
			ease = "out",
		},
		-- bras croisés, menton levé, petit hochement de tête
		{ t = m.cross + 0.25, pose = ARMS_CROSSED, root = v(0, 0, 0), ease = "back" },
		{ t = m.cross + 0.55, pose = { Neck = v(16, 10, 0) } },
		{ t = m.cross + 0.8, pose = { Neck = v(6, 10, 0) } },
		{ t = m.duration, pose = { Neck = v(8, 10, 0) } },
	}
end

-- Version longue : l'envol depuis la transformation, le salto, la plongée.
local function skyDunkKeys(L: any): { Key }
	return {
		-- il se ramasse tout en bas : anticipation maximale, bras jetés en arrière, regard sur la table
		{
			t = L.coil,
			pose = {
				RightHip = v(105, 0, 8),
				LeftHip = v(105, 0, -8),
				RightKnee = v(-125),
				LeftKnee = v(-125),
				Waist = v(-38),
				Neck = v(16),
				RightShoulder = v(-45, 0, 10),
				LeftShoulder = v(-45, 0, -10),
				RightElbow = v(30),
				LeftElbow = v(30),
			},
			root = v(0, -0.55, 0),
		},
		-- DÉTENTE : tout le corps se déplie d'un coup, les bras partent vers le ciel
		{
			t = L.launch,
			pose = {
				RightHip = v(-12),
				LeftHip = v(-8),
				RightKnee = v(0),
				LeftKnee = v(-6),
				Waist = v(8),
				Neck = v(20),
				RightShoulder = v(170),
				LeftShoulder = v(165),
				RightElbow = v(10),
				LeftElbow = v(12),
			},
			root = v(0, 0.12, 0),
		},
		-- il monte et commence à se replier
		{
			t = L.flipStart - 0.2,
			pose = {
				RightHip = v(60),
				LeftHip = v(55),
				RightKnee = v(-70),
				LeftKnee = v(-65),
				RightShoulder = v(150),
				LeftShoulder = v(140),
				Waist = v(-5),
				Neck = v(6),
			},
			root = v(0, 0, 0),
		},
		-- salto : en boule, les bras serrent les genoux
		{
			t = L.flipStart + 0.15,
			pose = {
				RightHip = v(110),
				LeftHip = v(110),
				RightKnee = v(-125),
				LeftKnee = v(-125),
				RightShoulder = v(60),
				LeftShoulder = v(60),
				RightElbow = v(95),
				LeftElbow = v(95),
				Waist = v(-40),
				Neck = v(-10),
			},
		},
		-- il reste en boule pendant tout le salto (sinon les jambes se déplieraient déjà)
		{
			t = L.flipEnd - 0.15,
			pose = {
				RightHip = v(112),
				LeftHip = v(108),
				RightKnee = v(-124),
				LeftKnee = v(-126),
				RightShoulder = v(62),
				LeftShoulder = v(58),
				RightElbow = v(92),
				LeftElbow = v(96),
				Waist = v(-38),
				Neck = v(-8),
			},
		},
		-- il se déplie, cambré, bras armé derrière la tête, face à la table
		{
			t = L.dive - 0.1,
			pose = {
				RightHip = v(10),
				LeftHip = v(20),
				RightKnee = v(-40),
				LeftKnee = v(-55),
				RightShoulder = v(195),
				RightElbow = v(45),
				LeftShoulder = v(80, 0, -35),
				LeftElbow = v(20),
				Waist = v(18),
				Neck = v(12),
			},
			ease = "out",
		},
		-- plongée : le corps s'allonge vers la table
		{
			t = L.slam - 0.1,
			pose = { RightHip = v(-5), LeftHip = v(5), RightKnee = v(-15), LeftKnee = v(-25), Neck = v(4) },
		},
	}
end

-- Version courte : il bondit de sa chaise sur la table, s'y ramasse, rebondit très haut.
local function tableHopKeys(m: any): { Key }
	local up = 0.65 -- en vol court, pas le temps de grands moulinets
	return {
		-- impulsion : les jambes se tendent, les bras partent vers le haut
		{
			t = m.leap + (m.onTable - m.leap) * 0.18,
			pose = {
				RightShoulder = v(125 * up),
				LeftShoulder = v(120 * up),
				RightElbow = v(20),
				LeftElbow = v(20),
				RightHip = v(-10),
				LeftHip = v(-6),
				RightKnee = v(0),
				LeftKnee = v(-4),
				Waist = v(6),
				Neck = v(6),
			},
			root = v(0, 0.1, 0),
		},
		-- genoux repliés au milieu du vol
		{
			t = m.leap + (m.onTable - m.leap) * 0.5,
			pose = {
				RightHip = v(72),
				LeftHip = v(68),
				RightKnee = v(-100),
				LeftKnee = v(-96),
				RightShoulder = v(140 * up),
				LeftShoulder = v(130 * up),
				Waist = v(-8),
			},
			root = v(0, 0, 0),
		},
		-- les bras redescendent devant pour l'équilibre
		{
			t = m.leap + (m.onTable - m.leap) * 0.72,
			pose = { RightShoulder = v(45), LeftShoulder = v(75 * up, 0, -10), RightElbow = v(30), LeftElbow = v(20) },
		},
		-- réception sur la table : jambes et buste amortis, bras en douceur
		{
			t = m.onTable,
			pose = {
				RightHip = CROUCH_TABLE.RightHip,
				LeftHip = CROUCH_TABLE.LeftHip,
				RightKnee = CROUCH_TABLE.RightKnee,
				LeftKnee = CROUCH_TABLE.LeftKnee,
				Waist = CROUCH_TABLE.Waist,
				Neck = CROUCH_TABLE.Neck,
			},
			root = v(0, -0.18, 0),
			ease = "back",
		},
		{
			t = m.onTable,
			pose = {
				RightShoulder = CROUCH_TABLE.RightShoulder,
				RightElbow = CROUCH_TABLE.RightElbow,
				LeftShoulder = CROUCH_TABLE.LeftShoulder,
				LeftElbow = CROUCH_TABLE.LeftElbow,
			},
		},
		{
			t = m.spring,
			pose = merge(
				CROUCH_TABLE,
				{ RightKnee = v(-126), LeftKnee = v(-126), Waist = v(-38), RightShoulder = v(10) }
			),
			root = v(0, -0.26, 0),
		},
		-- extension vers le ciel
		{
			t = m.spring + (m.apex - m.spring) * 0.4,
			pose = {
				RightHip = v(-6),
				LeftHip = v(-2),
				RightKnee = v(0),
				LeftKnee = v(-6),
				RightShoulder = v(175),
				RightElbow = v(8),
				LeftShoulder = v(50, 0, -30),
				LeftElbow = v(30),
				Waist = v(10),
				Neck = v(20),
			},
			root = v(0, 0.15, 0),
		},
		-- sommet : cambré, bras armé derrière la tête
		{
			t = m.apex,
			pose = {
				RightHip = v(36),
				RightKnee = v(-62),
				LeftHip = v(14),
				LeftKnee = v(-30),
				RightShoulder = v(195),
				RightElbow = v(45),
				LeftShoulder = v(70, 0, -38),
				LeftElbow = v(25),
				Waist = v(17),
				Neck = v(14),
			},
			root = v(0, 0, 0),
		},
	}
end

-- Version longue (16,5 s).
function TontonMoves.long(K: ClipApi): Clip
	local L = TontonMoves.LONG
	local keys: { Key } = {
		-- se lever : il se penche d'abord pour prendre appui, pousse, monte un peu trop, se pose
		{ t = 0, pose = SIT, root = v(0, 0, 0) },
		{
			t = 0.35,
			pose = {
				Waist = v(-28),
				Neck = v(12),
				RightShoulder = v(40),
				LeftShoulder = v(40),
				RightElbow = v(20),
				LeftElbow = v(20),
				RightHip = v(100),
				LeftHip = v(100),
				RightKnee = v(-96),
				LeftKnee = v(-96),
			},
			root = v(0, -0.05, 0),
		},
		{
			t = 0.9,
			pose = {
				RightHip = v(18),
				LeftHip = v(18),
				RightKnee = v(-14),
				LeftKnee = v(-14),
				Waist = v(-8),
				Neck = v(2),
				LeftShoulder = v(10),
				LeftElbow = v(15),
			},
			root = v(0, 0.08, 0),
			ease = "out",
		},
		{ t = 1.3, pose = merge(STAND, { RightShoulder = v(150, 0, -15), RightElbow = v(115) }), root = v(0, 0, 0) },
		-- la main droite ajuste le bakoua, puis redescend
		{ t = 1.45, pose = { RightShoulder = v(148, 0, -18), RightElbow = v(118) }, ease = "hold" },
		{ t = 1.75, pose = { RightShoulder = STAND.RightShoulder, RightElbow = STAND.RightElbow } },
		-- regard sous le bakoua : il respire, baisse les yeux puis les relève lentement
		{ t = L.gaze + 0.1, pose = { Neck = v(0), Waist = v(2) } },
		{
			t = 2.2,
			pose = { Neck = v(-7), Waist = v(4), RightShoulder = v(3, 0, 6), LeftShoulder = v(3, 0, -6) },
			root = v(0, 0.03, 0),
		},
		{ t = 2.75, pose = { Neck = v(7), Waist = v(2) }, root = v(0, -0.02, 0), ease = "out" },
		{ t = L.back - 0.05, pose = merge(STAND, { Neck = v(4) }), root = v(0, 0, 0) },
	}
	append(keys, walkBackKeys(K))
	append(keys, {
		-- arrêt net : petit contrecoup en arrière, puis il se stabilise
		{ t = L.stop, pose = merge(STAND, { Waist = v(7), Neck = v(-4) }), root = v(0, -0.1, 0), ease = "out" },
		{ t = L.stop + 0.25, pose = { Waist = v(-2), Neck = v(2) }, root = v(0, 0.02, 0) },
		-- le bras monte, l'index vers le ciel ; main gauche sur la hanche ; la tête suit le domino
		{ t = L.stop + 0.1, pose = { RightShoulder = v(40, 0, 6), RightElbow = v(30) } },
		{
			t = L.stop + 0.45,
			pose = {
				RightShoulder = v(150, 0, 10),
				RightElbow = v(75),
				LeftShoulder = v(-6, 0, -26),
				LeftElbow = v(82),
				Neck = v(14, -12, 0),
				Waist = v(0, 0, 4),
			},
			ease = "back",
		},
		-- hochements de tête au rythme, cool
		{ t = 7.1, pose = { Neck = v(9, -12, 0) }, root = v(0, -0.03, 0) },
		{ t = 7.35, pose = { Neck = v(16, -12, 0) }, root = v(0, 0.02, 0) },
		{ t = 7.6, pose = { Neck = v(9, -12, 0) }, root = v(0, -0.03, 0) },
		{ t = 7.85, pose = { Neck = v(15, -10, 0) }, root = v(0, 0, 0) },
		-- transformation
		{ t = L.power + 0.25, pose = POWER_POSE, root = POWER_ROOT, ease = "out" },
	})
	append(keys, trembleKeys(L.power + 0.31, L.point - 0.1, POWER_POSE, POWER_ROOT[2]))
	append(keys, {
		-- il pointe la table, bras tendu
		{
			t = L.point + 0.15,
			pose = {
				RightShoulder = v(86, 0, 4),
				RightElbow = v(0),
				LeftShoulder = v(-22, 0, -16),
				LeftElbow = v(32),
				Waist = v(-6),
				Neck = v(2),
				RightHip = v(4, 0, 12),
				LeftHip = v(4, 0, -12),
				RightKnee = v(-20),
				LeftKnee = v(-20),
			},
			root = v(0, -0.2, 0),
			ease = "back",
		},
	})
	append(keys, skyDunkKeys(L))
	append(keys, strikeKeys(L))
	append(keys, finaleKeys(L))
	return { duration = L.duration, keys = keys, lag = { Neck = 0.06, RightElbow = 0.04, LeftElbow = 0.04 } }
end

-- Version courte (3 s) : il bondit de sa chaise sur la table, dunk, réception, bras croisés.
function TontonMoves.short(_K: ClipApi): Clip
	local S = TontonMoves.SHORT
	local keys: { Key } = { { t = 0, pose = SIT, root = v(0, 0, 0) } }
	append(keys, tableHopKeys(S))
	append(keys, strikeKeys(S))
	append(keys, finaleKeys(S))
	return { duration = S.duration, keys = keys, lag = { Neck = 0.04, RightElbow = 0.03, LeftElbow = 0.03 } }
end

return TontonMoves
