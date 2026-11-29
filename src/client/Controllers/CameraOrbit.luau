--!strict
-- Caméra qu'on fait tourner autour de la table en glissant le doigt (ou la souris).
-- Retour en douceur à sa place : quand c'est son tour, ou d'un double-tap.
-- Aucune API Roblox (testé sous Lune) : Board3D lui passe les déplacements et le temps écoulé.

export type CameraOrbit = {
	-- déplacement en pixels ; viewportHeight sert à garder la même sensibilité sur tous les écrans
	drag: (dx: number, dy: number, viewportHeight: number) -> (),
	recenter: () -> (),
	step: (deltaTime: number) -> (),
	getYaw: () -> number, -- radians, 0 = derrière mon siège
	getPitch: () -> number, -- radians, ajouté à l'inclinaison de départ
	isHome: () -> boolean,
}

local CameraOrbit = {}

CameraOrbit.RADIANS_PER_SCREEN = math.pi * 1.2 -- glisser sur toute la hauteur d'écran = un peu plus d'un demi-tour
CameraOrbit.MAX_YAW = math.rad(105) -- tourner la tête : jusqu'à ~105° de chaque côté (un vrai cou)
CameraOrbit.MIN_PITCH = math.rad(-34) -- plus bas : face aux joueurs
CameraOrbit.MAX_PITCH = math.rad(24) -- plus haut : vu de dessus
CameraOrbit.RETURN_RATE = 6 -- vitesse du retour (par seconde, décroissance exponentielle)
CameraOrbit.HOME_EPSILON = math.rad(0.5)
CameraOrbit.DRAG_THRESHOLD = 8 -- pixels avant de considérer que le doigt glisse (sinon c'est un tap)
CameraOrbit.DOUBLE_TAP_SECONDS = 0.35

-- Ramène un angle dans ]-pi, pi].
local function wrap(angle: number): number
	local turned = (angle + math.pi) % (2 * math.pi) - math.pi
	return if turned == -math.pi then math.pi else turned
end

function CameraOrbit.new(): CameraOrbit
	local yaw, pitch = 0, 0
	local returning = false

	local orbit = {} :: CameraOrbit

	function orbit.drag(dx: number, dy: number, viewportHeight: number)
		if viewportHeight <= 0 then
			return
		end
		returning = false
		local scale = CameraOrbit.RADIANS_PER_SCREEN / viewportHeight
		-- doigt vers la droite : la table tourne avec lui (la caméra part vers la gauche)
		yaw = math.clamp(wrap(yaw - dx * scale), -CameraOrbit.MAX_YAW, CameraOrbit.MAX_YAW)
		pitch = math.clamp(pitch + dy * scale, CameraOrbit.MIN_PITCH, CameraOrbit.MAX_PITCH)
	end

	function orbit.recenter()
		returning = true
	end

	function orbit.step(deltaTime: number)
		if not returning then
			return
		end
		local keep = math.exp(-CameraOrbit.RETURN_RATE * math.max(deltaTime, 0))
		yaw *= keep
		pitch *= keep
		if math.abs(yaw) < CameraOrbit.HOME_EPSILON and math.abs(pitch) < CameraOrbit.HOME_EPSILON then
			yaw, pitch = 0, 0
			returning = false
		end
	end

	function orbit.getYaw(): number
		return yaw
	end

	function orbit.getPitch(): number
		return pitch
	end

	function orbit.isHome(): boolean
		return yaw == 0 and pitch == 0
	end

	return orbit
end

-- Regard répliqué (tête qui tourne) ------------------------------------------------

CameraOrbit.LOOK_STEP_DEGREES = 3 -- on renvoie le regard quand il a bougé d'au moins 3°…
CameraOrbit.LOOK_MIN_INTERVAL = 0.15 -- …au plus ~6 fois par seconde (le serveur en accepte 8)
CameraOrbit.LOOK_SETTLE_SECONDS = 0.4 -- regard arrêté : la position exacte part quand même
CameraOrbit.NECK_YAW = 75 -- un cou tourne moins que le regard (les yeux font le reste)
CameraOrbit.NECK_PITCH = 30
CameraOrbit.NECK_REST_PITCH = -10 -- au repos, on regarde un peu vers la table
CameraOrbit.NECK_RATE = 10 -- vitesse de la tête des autres (décroissance exponentielle)

export type LookSender = {
	-- à chaque image : envoie le regard si nécessaire (now en secondes)
	update: (yaw: number, pitch: number, now: number) -> (),
}

-- Mon regard en degrés, arrondi : yaw > 0 vers la gauche, pitch > 0 vers le haut.
-- (glisser vers le bas monte orbit.pitch : la tête, elle, baisse)
function CameraOrbit.lookOf(orbit: CameraOrbit): (number, number)
	return math.round(math.deg(orbit.getYaw())), math.round(math.deg(-orbit.getPitch()))
end

function CameraOrbit.newLookSender(send: (yaw: number, pitch: number) -> ()): LookSender
	local sentYaw, sentPitch = 0, 0
	local sentAt = -math.huge
	local changedAt = -math.huge
	local lastYaw, lastPitch = 0, 0
	return {
		update = function(yaw: number, pitch: number, now: number)
			if yaw ~= lastYaw or pitch ~= lastPitch then
				lastYaw, lastPitch = yaw, pitch
				changedAt = now
			end
			if (yaw == sentYaw and pitch == sentPitch) or now - sentAt < CameraOrbit.LOOK_MIN_INTERVAL then
				return
			end
			local moved = math.max(math.abs(yaw - sentYaw), math.abs(pitch - sentPitch))
			local settled = now - changedAt >= CameraOrbit.LOOK_SETTLE_SECONDS
			if moved >= CameraOrbit.LOOK_STEP_DEGREES or settled then
				sentYaw, sentPitch, sentAt = yaw, pitch, now
				send(yaw, pitch)
			end
		end,
	}
end

-- Regard reçu (degrés) -> angles du cou d'un avatar (degrés, repère du torse : yaw vers sa gauche, pitch vers le haut).
function CameraOrbit.neck(yaw: number, pitch: number): (number, number)
	return math.clamp(yaw, -CameraOrbit.NECK_YAW, CameraOrbit.NECK_YAW),
		math.clamp(pitch + CameraOrbit.NECK_REST_PITCH, -CameraOrbit.NECK_PITCH, CameraOrbit.NECK_PITCH)
end

-- Rapproche en douceur un angle de sa cible (même vitesse quel que soit le nombre d'images par seconde).
function CameraOrbit.approach(current: number, target: number, deltaTime: number): number
	local keep = math.exp(-CameraOrbit.NECK_RATE * math.max(deltaTime, 0))
	local value = target + (current - target) * keep
	return if math.abs(value - target) < 0.05 then target else value
end

return CameraOrbit
