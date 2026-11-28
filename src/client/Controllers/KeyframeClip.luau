--!strict
-- Animation par images clés, comme dans un logiciel d'animation : chaque articulation a sa propre piste
-- (instants et angles), interpolée par une courbe souple (Catmull-Rom) qui passe par toutes les poses,
-- avec anticipation et dépassement possibles (easing « back »), maintien (« hold »), et retard de certaines
-- parties du corps (la tête et les avant-bras suivent le mouvement : « overlapping action »).
-- Aucun require ni API Roblox (testé sous Lune) : angles en degrés { x, y, z }, déplacement en studs { x, y, z }.
-- Conventions (noms R15, convertis en R6 par AvatarActor) :
--   épaule / hanche : x > 0 = membre vers l'avant ; z > 0 = vers l'extérieur à droite (épaule/hanche droites)
--   coude : x > 0 = avant-bras qui se plie vers l'avant ; genou : x < 0 = jambe qui se plie vers l'arrière
--   taille (Waist) : x < 0 = penché en avant ; cou (Neck) : x > 0 = tête qui se lève
--   racine (root) : x à droite, y en haut, z < 0 = vers l'avant (vers la table)

export type Vec = { number } -- { x, y, z }
export type Ease = "smooth" | "linear" | "in" | "out" | "back" | "hold"

export type Key = {
	t: number,
	pose: { [string]: Vec }?, -- articulations à cette image (les autres gardent leur piste)
	root: Vec?, -- décalage de la racine (balancement, accroupi, élan)
	ease: Ease?, -- comment on ARRIVE à cette image (défaut : smooth)
}

export type Clip = {
	duration: number,
	keys: { Key },
	lag: { [string]: number }?, -- retard (secondes) de certaines articulations
}

type Point = { t: number, v: Vec, ease: Ease }
type Track = { Point }

export type Sample = { pose: { [string]: Vec }, root: Vec }

local KeyframeClip = {}

local ZERO: Vec = { 0, 0, 0 }

local function easeValue(ease: Ease, u: number): number
	if ease == "linear" or ease == "smooth" then
		return u
	elseif ease == "in" then
		return u * u * u
	elseif ease == "out" then
		return 1 - (1 - u) ^ 3
	elseif ease == "back" then
		-- dépasse un peu la cible puis revient (le « rebond » des animateurs)
		local s = 1.70158
		local w = u - 1
		return 1 + (s + 1) * w * w * w + s * w * w
	end
	return if u >= 1 then 1 else 0 -- hold : on garde la pose jusqu'à l'image suivante
end

-- Catmull-Rom : courbe qui passe exactement par chaque image et garde une vitesse continue.
local function catmull(p0: number, p1: number, p2: number, p3: number, u: number): number
	local u2, u3 = u * u, u * u * u
	return 0.5 * (2 * p1 + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u2 + (-p0 + 3 * p1 - 3 * p2 + p3) * u3)
end

local function sampleTrack(track: Track, time: number): Vec
	local count = #track
	if count == 0 then
		return ZERO
	end
	if time <= track[1].t then
		return track[1].v
	end
	if time >= track[count].t then
		return track[count].v
	end
	local index = 1
	while track[index + 1].t < time do
		index += 1
	end
	local a, b = track[index], track[index + 1]
	local u = (time - a.t) / (b.t - a.t)
	if b.ease == "smooth" then
		local before = track[index - 1] or a
		local after = track[index + 2] or b
		return {
			catmull(before.v[1], a.v[1], b.v[1], after.v[1], u),
			catmull(before.v[2], a.v[2], b.v[2], after.v[2], u),
			catmull(before.v[3], a.v[3], b.v[3], after.v[3], u),
		}
	end
	local k = easeValue(b.ease, u)
	return {
		a.v[1] + (b.v[1] - a.v[1]) * k,
		a.v[2] + (b.v[2] - a.v[2]) * k,
		a.v[3] + (b.v[3] - a.v[3]) * k,
	}
end

export type Compiled = {
	duration: number,
	tracks: { [string]: Track },
	root: Track,
	lag: { [string]: number },
}

-- Prépare un clip : une piste par articulation, triée dans le temps.
function KeyframeClip.compile(clip: Clip): Compiled
	local tracks: { [string]: Track } = {}
	local root: Track = {}
	local keys = table.clone(clip.keys)
	table.sort(keys, function(a, b)
		return a.t < b.t
	end)
	for _, key in keys do
		local ease: Ease = key.ease or "smooth"
		local pose = key.pose
		if pose then
			for joint, value in pose do
				local track = tracks[joint]
				if track == nil then
					track = {}
					tracks[joint] = track
				end
				table.insert(track, { t = key.t, v = value, ease = ease })
			end
		end
		local offset = key.root
		if offset then
			table.insert(root, { t = key.t, v = offset, ease = ease })
		end
	end
	return { duration = clip.duration, tracks = tracks, root = root, lag = clip.lag or {} }
end

-- Pose et décalage de la racine à l'instant `time` (secondes depuis le début du clip).
function KeyframeClip.sample(compiled: Compiled, time: number): Sample
	local pose: { [string]: Vec } = {}
	for joint, track in compiled.tracks do
		pose[joint] = sampleTrack(track, time - (compiled.lag[joint] or 0))
	end
	return { pose = pose, root = sampleTrack(compiled.root, time) }
end

-- Cycle de pas : `count` pas de durées données, chaque pas fabriqué par stepKeys(début, durée, n° du pas).
-- Sert aux marches et aux courses (les durées qui raccourcissent font accélérer le cycle).
function KeyframeClip.cycle(
	start: number,
	durations: { number },
	stepKeys: (t: number, duration: number, index: number) -> { Key }
): { Key }
	local keys: { Key } = {}
	local t = start
	for index, duration in durations do
		for _, key in stepKeys(t, duration, index) do
			table.insert(keys, key)
		end
		t += duration
	end
	return keys
end

-- Miroir gauche/droite d'une pose (un pas droit devient un pas gauche).
local MIRROR: { [string]: string } = {
	RightShoulder = "LeftShoulder",
	LeftShoulder = "RightShoulder",
	RightElbow = "LeftElbow",
	LeftElbow = "RightElbow",
	RightHip = "LeftHip",
	LeftHip = "RightHip",
	RightKnee = "LeftKnee",
	LeftKnee = "RightKnee",
}

function KeyframeClip.mirror(pose: { [string]: Vec }): { [string]: Vec }
	local out: { [string]: Vec } = {}
	for joint, v in pose do
		-- les rotations autour de Y et Z changent de sens de l'autre côté
		out[MIRROR[joint] or joint] = { v[1], -v[2], -v[3] }
	end
	return out
end

return KeyframeClip
