--!strict
-- Kout Tonnè (gratuit) : gros plan sur le gagnant et son aura, ralenti sur le bras qui claque
-- le domino final, la foudre tombe sur la table, la caméra recule sur les morceaux.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local Kit = require(script.Parent._Kit)

local LIGHTNING = Color3.fromRGB(205, 225, 255)
local GOLD = Color3.fromRGB(255, 200, 40)

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local impact = fx.timing.impact
	local closeEnd = if fx.long then 1.2 else 0
	local cues: { FinisherEngine.Cue } = {}
	local aura: ParticleEmitter? = nil

	local function bolt()
		local previous = fx.center + Vector3.new(fx.random:NextNumber(-4, 4), 34, fx.random:NextNumber(-5, -2))
		local target = fx.center + Vector3.new(0, 0.3, 0)
		for index = 1, 8 do
			local point = previous:Lerp(target, 1 / (8 - index + 1))
			if index < 8 then
				point += Vector3.new(fx.random:NextNumber(-1.6, 1.6), 0, fx.random:NextNumber(-1.6, 1.6)) * (1 - index / 8)
			end
			local segment = fx.part(
				Vector3.new(0.28, 0.28, (point - previous).Magnitude),
				CFrame.lookAt((previous + point) / 2, point),
				LIGHTNING,
				Enum.Material.Neon
			)
			fx.tween(segment, 0.45, { Transparency = 1 })
			previous = point
		end
		local glow = fx.part(Vector3.one, CFrame.new(target + Vector3.new(0, 2, 0)), LIGHTNING)
		glow.Transparency = 1
		local light = Instance.new("PointLight")
		light.Color = LIGHTNING
		light.Range = 40
		light.Brightness = if fx.reduced then 2 else 8
		light.Parent = glow
		fx.tween(light, 0.6, { Brightness = 0 })
		Kit.ring(fx, fx.center + Vector3.new(0, 0.2, 0), 17, Color3.fromRGB(255, 214, 140), 0.7)
	end

	if fx.long then
		table.insert(
			cues,
			Kit.cue(0, function()
				aura = Kit.aura(fx, GOLD)
				fx.speedLines(0.55)
			end)
		)
		table.insert(
			cues,
			Kit.cue(0.15, function()
				fx.word("KOUT FINAL !", GOLD, 0.4)
				fx.title(fx.winner.name)
			end)
		)
	end
	table.insert(
		cues,
		Kit.cue(closeEnd, function()
			fx.speedLines(0.8)
			fx.placeFinalTile(impact - closeEnd) -- le bras claque pile à l'impact
		end)
	)
	table.insert(
		cues,
		Kit.cue(impact, function()
			fx.speedLines(0)
			local current = aura
			if current then
				current.Enabled = false
			end
			bolt()
		end)
	)

	local toTile = FinisherEngine.flat(fx.tile - fx.winner.seatPoint)
	local slamSide = toTile:Cross(Vector3.yAxis)
	return {
		cues = cues,
		camera = function(t: number): CFrame
			if t < closeEnd then
				return Kit.faceShot(fx, 3.6, Kit.phase(t, 0, closeEnd))
			elseif t < impact then
				local alpha = Kit.phase(t, closeEnd, impact)
				local eye = fx.tile
					+ slamSide * (4.2 - 1.2 * alpha)
					- toTile * 1.5
					+ Vector3.new(0, 1.1 - 0.3 * alpha, 0)
				return CFrame.lookAt(eye, fx.tile + Vector3.new(0, 0.35, 0))
			end
			local alpha = Kit.ease(Kit.phase(t, impact, fx.timing.seconds))
			return Kit.wide(fx, 6 + 10 * alpha, 4 + 10 * alpha, 0.2 * alpha)
		end,
	}
end
