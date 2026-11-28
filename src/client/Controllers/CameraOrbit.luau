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
		yaw = wrap(yaw - dx * scale)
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

return CameraOrbit
