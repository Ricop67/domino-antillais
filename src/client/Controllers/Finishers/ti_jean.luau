--!strict
-- Ti Jean l'Horizon : il se lève, regarde l'horizon, arme sa jambe… coup de pied : la table file
-- comme une comète jusqu'au ciel, devient une étoile (« DING ! »), puis retombe et rebondit. Clin d'œil.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local seconds = fx.timing.seconds
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end

	-- où part la table : loin devant le joueur, haut dans le ciel
	local far = fx.center + fx.winner.facing * 90 + Vector3.new(0, 55, 0)
	local flyEnd = if long then 3.8 else 1.4
	local fallStart = if long then 4.6 else 1.7
	local star: Part? = nil
	local rest: CFrame? = nil

	at(0, function()
		fx.placeFinalTile(0.35)
		fx.sky({ ClockTime = 17.4 }, 0.6) -- fin d'après-midi dorée
		if actor then
			actor.moveTo(Kit.standAt(fx, 0.6, 0), if long then 0.7 else 0.2)
			actor.pose(POSES.stand, if long then 0.7 else 0.2)
		end
	end)
	if long then
		at(0.9, function()
			if actor then
				actor.pose(POSES.lookFar, 0.4)
			end
		end)
		at(1.6, function()
			-- pointillés de la trajectoire, comme dans un manga
			for index = 1, 12 do
				local point = fx.center:Lerp(far, index / 14) + Vector3.new(0, math.sin(index / 14 * math.pi) * 6, 0)
				local dot = fx.part(Vector3.one * 0.35, CFrame.new(point), Color3.new(1, 1, 1), Enum.Material.Neon)
				dot.Shape = Enum.PartType.Ball
				fx.tween(dot, 0.8, { Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
			if actor then
				actor.moveTo(Kit.standAt(fx, 1.4, 0), 0.4)
				actor.pose(POSES.stand, 0.3)
			end
		end)
	end
	at(math.max(0.05, impact - 0.25), function()
		fx.speedLines(0.9)
		if actor then
			actor.pose(POSES.kickWindup, 0.15)
		end
	end)
	at(impact - 0.04, function()
		if actor then
			actor.pose(POSES.kick, 0.06)
		end
	end)
	at(impact, function()
		fx.speedLines(0)
		local proxy = fx.proxy()
		if proxy then
			rest = proxy:GetPivot()
			local root = proxy.PrimaryPart
			if root then
				-- traînée de comète et flammes
				local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
				a0.Position = Vector3.new(0, 0.4, 0)
				a1.Position = Vector3.new(0, -0.4, 0)
				a0.Parent = root
				a1.Parent = root
				local trail = Instance.new("Trail")
				trail.Attachment0 = a0
				trail.Attachment1 = a1
				trail.Color = ColorSequence.new(Color3.fromRGB(255, 200, 80), Color3.fromRGB(255, 90, 30))
				trail.LightEmission = 1
				trail.Lifetime = 0.5
				trail.WidthScale = NumberSequence.new(4, 0)
				trail.Parent = root
				local fire = Instance.new("ParticleEmitter")
				fire.Color = ColorSequence.new(Color3.fromRGB(255, 180, 60), Color3.fromRGB(255, 70, 20))
				fire.LightEmission = 1
				fire.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0) })
				fire.Lifetime = NumberRange.new(0.3, 0.5)
				fire.Rate = if fx.reduced then 20 else 50
				fire.Speed = NumberRange.new(1, 3)
				fire.Parent = root
			end
		end
		fx.sky({ ClockTime = 18.3 }, flyEnd - impact) -- le ciel passe au rose orangé
	end)
	at(flyEnd, function()
		star = fx.part(Vector3.one * 2.5, CFrame.new(far), Color3.fromRGB(255, 240, 180), Enum.Material.Neon)
		local current = star
		if current then
			current.Shape = Enum.PartType.Ball
			fx.tween(current, 0.25, { Size = Vector3.one * 6 }, Enum.EasingStyle.Back)
		end
		fx.word("DING !", Color3.fromRGB(255, 240, 160), 0.3)
		if long then
			fx.title("Ti Jean l'Horizon")
		end
		if actor then
			actor.pose(POSES.lookFar, 0.3)
		end
	end)
	at(fallStart, function()
		local current = star
		if current then
			fx.tween(current, 0.2, { Transparency = 1 })
		end
		if actor then
			actor.pose(POSES.wink, 0.3)
		end
	end)

	return {
		cues = cues,
		update = function(t: number)
			local proxy = fx.proxy()
			local start = rest
			if proxy == nil or start == nil or t < impact then
				return
			end
			if t < flyEnd then
				-- envol en courbe, qui tourne sur lui-même
				local alpha = Kit.ease(Kit.phase(t, impact, flyEnd))
				local position = start.Position:Lerp(far, alpha) + Vector3.new(0, math.sin(alpha * math.pi) * 10, 0)
				proxy:PivotTo(CFrame.new(position) * start.Rotation * CFrame.Angles(alpha * 9, alpha * 4, 0))
			elseif t < fallStart then
				proxy:PivotTo(CFrame.new(far + Vector3.new(0, 400, 0))) -- caché : c'est l'étoile qu'on voit
			else
				-- retombe du ciel avec un petit rebond
				local alpha = Kit.phase(t, fallStart, seconds - 0.2)
				local height = if alpha < 0.75
					then (1 - alpha / 0.75) * 40
					else math.sin((alpha - 0.75) / 0.25 * math.pi) * 1.2
				proxy:PivotTo(start + Vector3.new(0, height, 0))
			end
		end,
		camera = function(t: number): CFrame
			if long and t < 0.8 then
				return Kit.wide(fx, 14, 7, 0.1 * t)
			elseif long and t < 1.6 then
				return Kit.faceShot(fx, 3, Kit.phase(t, 0.8, 1.6))
			elseif t < impact then
				-- contre-jour : basse, derrière lui, vers la table et le soleil
				local torso = Kit.torso(fx)
				local eye = torso - fx.winner.facing * 4 + Vector3.new(0, -1.2, 0) + Kit.right(fx) * 1
				return CFrame.lookAt(eye, fx.center + Vector3.new(0, 1, 0))
			elseif t < flyEnd then
				-- poursuite : suit la table qui file
				local proxy = fx.proxy()
				local target = if proxy then proxy:GetPivot().Position else far
				local eye = Kit.torso(fx) - fx.winner.facing * 3 + Vector3.new(0, 2.5, 0)
				return CFrame.lookAt(eye, target)
			elseif t < fallStart then
				return CFrame.lookAt(Kit.torso(fx) - fx.winner.facing * 5 + Vector3.new(0, 1.5, 0), far)
			end
			return Kit.front(fx, 6)
		end,
	}
end
