--!strict
-- Le Pêcheur d'Épervier : la table devient une mare calme à l'aube. Il plie son filet, tourne le buste…
-- FLOOUCH ! L'épervier s'ouvre en cercle parfait, plombs brillants, recouvre la table ; il tire d'un coup sec,
-- la table part sous l'eau dans un tourbillon de bulles, puis rejaillit en gerbe et en poissons dorés.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES
local WATER = Color3.fromRGB(40, 140, 190)
local NET = Color3.fromRGB(235, 240, 245)
local LEAD = Color3.fromRGB(200, 210, 220)
local FISH = Color3.fromRGB(255, 200, 60)

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local netOpen = if long then 4.2 else 1.4
	local pullAt = if long then 4.3 else 1.5
	local splashAt = if long then 5.5 else 2.0
	local net: Part? = nil
	local leads: { Part } = {}
	local rest: CFrame? = nil

	local function splash(amount: number)
		local emitter = fx.emitter(fx.center + Vector3.new(0, 0.5, 0), function(e: ParticleEmitter)
			e.Color = ColorSequence.new(Color3.fromRGB(200, 235, 255), WATER)
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0.1) })
			e.Lifetime = NumberRange.new(0.8, 1.4)
			e.Speed = NumberRange.new(10, 20)
			e.SpreadAngle = Vector2.new(35, 35)
			e.Acceleration = Vector3.new(0, -25, 0)
			e.EmissionDirection = Enum.NormalId.Top
		end)
		emitter:Emit(amount)
	end

	at(0, function()
		fx.placeFinalTile(0.3)
		fx.sky({ ClockTime = 6.4 }, 0.5) -- aube
		-- la mare : une eau calme posée sur la table
		local water = fx.part(
			Vector3.new(15, 0.08, 9),
			CFrame.new(fx.center + Vector3.new(0, 0.12, 0)),
			WATER,
			Enum.Material.Glass
		)
		water.Transparency = 1
		fx.tween(water, if long then 0.8 else 0.2, { Transparency = 0.35 })
		local fish = fx.emitter(fx.center + Vector3.new(0, 0.2, 0), function(e: ParticleEmitter)
			e.Color = ColorSequence.new(FISH)
			e.Size = NumberSequence.new(0.25)
			e.Lifetime = NumberRange.new(1, 1.6)
			e.Speed = NumberRange.new(1, 2)
			e.SpreadAngle = Vector2.new(180, 0)
			e.Rate = 6
		end)
		task.delay(impact, function()
			fish.Enabled = false
		end)
		if actor then
			actor.moveTo(Kit.standAt(fx, 0.5, 0), if long then 0.8 else 0.1)
			actor.pose(POSES.stand, if long then 0.8 else 0.1)
		end
	end)
	at(if long then 2.0 else 0.1, function()
		fx.speedLines(0.4)
		if actor then
			actor.pose(POSES.twistBack, if long then 0.7 else 0.5, Enum.EasingStyle.Sine)
		end
	end)
	if long then
		at(2.8, function()
			fx.speedLines(0)
		end)
	end
	at(impact - 0.05, function()
		if actor then
			actor.pose(POSES.throwFollow, 0.08)
		end
	end)
	at(impact, function()
		-- le filet s'ouvre en cercle parfait au-dessus de la table, plombs brillants sur le bord
		local start = CFrame.new(Kit.torso(fx) + fx.winner.facing * 1.5) * CFrame.Angles(0, 0, math.rad(90))
		local disc = fx.part(Vector3.new(0.05, 1, 1), start, NET, Enum.Material.ForceField)
		disc.Shape = Enum.PartType.Cylinder
		disc.Transparency = 0.2
		net = disc
		local above = CFrame.new(fx.center + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
		fx.tween(disc, netOpen - impact, { CFrame = above, Size = Vector3.new(0.05, 15, 15) }, Enum.EasingStyle.Quad)
		for index = 1, 16 do
			local angle = index / 16 * math.pi * 2
			local lead = fx.part(Vector3.one * 0.3, start, LEAD, Enum.Material.Neon)
			lead.Shape = Enum.PartType.Ball
			local edge = fx.center + Vector3.new(math.cos(angle) * 7.5, 1.1, math.sin(angle) * 7.5)
			fx.tween(lead, netOpen - impact, { CFrame = CFrame.new(edge) }, Enum.EasingStyle.Quad)
			table.insert(leads, lead)
		end
		local proxy = fx.proxy()
		if proxy then
			rest = proxy:GetPivot()
		end
	end)
	at(pullAt, function()
		if actor then
			actor.pose(POSES.pullRope, 0.12)
		end
		local bubbles = fx.emitter(fx.center, function(e: ParticleEmitter)
			e.Color = ColorSequence.new(Color3.fromRGB(220, 245, 255))
			e.Transparency = NumberSequence.new(0.4)
			e.Size = NumberSequence.new(0.3)
			e.Lifetime = NumberRange.new(0.6, 1)
			e.Speed = NumberRange.new(4, 8)
			e.SpreadAngle = Vector2.new(30, 30)
			e.EmissionDirection = Enum.NormalId.Top
			e.Rate = if fx.reduced then 15 else 40
		end)
		task.delay(splashAt - pullAt, function()
			bubbles.Enabled = false
		end)
	end)
	at(splashAt, function()
		splash(if fx.reduced then 40 else 90)
		local current = net
		if current then
			fx.tween(current, 0.3, { Transparency = 1 })
		end
		for _, lead in leads do
			fx.tween(lead, 0.3, { Transparency = 1 })
		end
		if actor then
			actor.pose(POSES.stand, 0.4)
		end
	end)

	return {
		cues = cues,
		update = function(t: number)
			local proxy = fx.proxy()
			local start = rest
			if proxy == nil or start == nil then
				return
			end
			if t < pullAt then
				return
			end
			-- emportée sous l'eau en tournoyant, puis cachée jusqu'à la reconstruction
			local alpha = Kit.phase(t, pullAt, splashAt)
			proxy:PivotTo(start * CFrame.new(0, -6 * alpha * alpha, 0) * CFrame.Angles(0, alpha * math.pi * 2, 0))
			local current = net
			if current and t < splashAt then
				current.CFrame = CFrame.new(fx.center + Vector3.new(0, 1.2 - 5 * alpha * alpha, 0))
					* CFrame.Angles(0, 0, math.rad(90))
			end
		end,
		camera = function(t: number): CFrame
			if long and t < 1.0 then
				return Kit.wide(fx, 13, 5, 0) -- la mare à l'aube, il est de dos
			elseif long and t < 2.0 then
				return Kit.faceShot(fx, 2.8, Kit.phase(t, 1.0, 2.0))
			elseif t < impact then
				return Kit.lowAngle(fx, 3.5, 0)
			elseif t < pullAt then
				return Kit.topDown(fx, 10 + 4 * Kit.phase(t, impact, pullAt), 0)
			elseif t < splashAt then
				local alpha = Kit.phase(t, pullAt, splashAt)
				return Kit.topDown(fx, 14 - 6 * alpha, alpha * 0.8)
			end
			return Kit.front(fx, 6)
		end,
	}
end
