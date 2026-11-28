--!strict
-- Horloge d'une cinématique de coup final : temps de la scène (figé pendant les arrêts sur image),
-- bouton « passer », et garde-fou des flashs (3 par seconde au plus, aucun en « effets réduits »).
-- Aucun require ni API Roblox (testé sous Lune) ; FinisherEngine lui donne le temps écoulé à chaque image.

export type Timeline = {
	-- temps réel écoulé depuis la dernière image ; renvoie le temps de la scène
	advance: (deltaTime: number) -> number,
	hitStop: (seconds: number) -> (), -- fige la scène (la caméra et les particules continuent)
	requestFlash: () -> boolean, -- true si un flash est permis maintenant
	skip: () -> (),
	sceneTime: () -> number,
	isFinished: () -> boolean,
	wasSkipped: () -> boolean,
	reduced: boolean,
}

local FinisherTimeline = {}

FinisherTimeline.HIT_STOP_SECONDS = 0.12
FinisherTimeline.FLASH_SECONDS = 0.05 -- durée d'un flash ou d'une image d'impact
FinisherTimeline.MAX_FLASHES_PER_SECOND = 3

-- seconds : durée de la scène (sans les arrêts sur image) ; reduced : réglage « effets réduits ».
function FinisherTimeline.new(seconds: number, reduced: boolean): Timeline
	local scene = 0
	local real = 0
	local frozenUntil = 0 -- temps réel jusqu'auquel la scène est figée
	local skipped = false
	local flashes: { number } = {} -- instants réels des derniers flashs

	local timeline = { reduced = reduced } :: Timeline

	function timeline.advance(deltaTime: number): number
		if deltaTime ~= deltaTime or deltaTime < 0 then
			deltaTime = 0
		end
		local before = real
		real += deltaTime
		-- la part de cette image qui tombe après la fin de l'arrêt sur image fait avancer la scène
		local running = real - math.max(before, frozenUntil)
		if running > 0 then
			scene = math.min(seconds, scene + running)
		end
		return scene
	end

	function timeline.hitStop(duration: number)
		if duration > 0 then
			frozenUntil = math.max(frozenUntil, real) + duration
		end
	end

	function timeline.requestFlash(): boolean
		if reduced then
			return false
		end
		local recent = 0
		for _, at in flashes do
			if real - at < 1 then
				recent += 1
			end
		end
		if recent >= FinisherTimeline.MAX_FLASHES_PER_SECOND then
			return false
		end
		table.insert(flashes, real)
		return true
	end

	function timeline.skip()
		skipped = true
		scene = seconds
	end

	function timeline.sceneTime(): number
		return scene
	end

	function timeline.isFinished(): boolean
		return scene >= seconds
	end

	function timeline.wasSkipped(): boolean
		return skipped
	end

	return timeline
end

return FinisherTimeline
