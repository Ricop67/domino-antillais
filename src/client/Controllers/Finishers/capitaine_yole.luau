--!strict
-- Capitaine Yole : la mer turquoise monte sur le lakou, la table devient une yole à voile rayée.
-- « Boré ! » : l'équipage se penche, la yole se couche presque sur l'eau… un coup de vent (SHHHWAK !)
-- la propulse, elle file et fend une grande vague en éclats colorés. « Nou pass ! ». Symbole martiniquais :
-- coque ronde, voile à rayures.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES
local SEA = Color3.fromRGB(30, 170, 190)
local HULL = Color3.fromRGB(245, 245, 240)
local STRIPES = {
	Color3.fromRGB(230, 40, 40),
	Color3.fromRGB(250, 200, 40),
	Color3.fromRGB(30, 150, 70),
	Color3.fromRGB(40, 90, 200),
	Color3.fromRGB(250, 250, 250),
}

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local seconds = fx.timing.seconds
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local tiltStart = if long then 2.0 else 0
	local crashAt = if long then 5.2 else 1.8
	local forward = fx.winner.facing
	local seaLevel = fx.center.Y + 0.2
	local start = CFrame.lookAt(
		Vector3.new(fx.center.X, seaLevel + 0.4, fx.center.Z),
		Vector3.new(fx.center.X, seaLevel + 0.4, fx.center.Z) + forward
	)
	local yole: { BasePart } = {}
	local hull: Part? = nil
	local offsets: { [BasePart]: CFrame } = {}
	local roll = 0
	local travel = 0

	local function add(part: Part, offset: CFrame)
		part.CFrame = start * offset
		offsets[part] = offset
		table.insert(yole, part)
	end

	at(0, function()
		fx.placeFinalTile(0.25)
		fx.sky({ ClockTime = 13 }, 0.4) -- plein soleil
		local sea =
			fx.part(Vector3.new(90, 0.1, 90), CFrame.new(fx.center.X, seaLevel, fx.center.Z), SEA, Enum.Material.Glass)
		sea.Transparency = 1
		fx.tween(sea, if long then 0.8 else 0.15, { Transparency = 0.05 })
		-- la yole : coque ronde, mât, voile à rayures, deux équipiers
		local body = fx.part(Vector3.new(3, 0.8, 9), start, HULL, Enum.Material.SmoothPlastic)
		hull = body
		add(body, CFrame.new())
		local bow = fx.part(Vector3.new(3, 0.8, 2), start, HULL, Enum.Material.SmoothPlastic)
		bow.Shape = Enum.PartType.Cylinder
		add(bow, CFrame.new(0, 0, -4.5) * CFrame.Angles(0, 0, math.rad(90)))
		local mast = fx.part(Vector3.new(0.25, 7, 0.25), start, Color3.fromRGB(120, 80, 50), Enum.Material.Wood)
		add(mast, CFrame.new(0, 3.9, -1))
		for index, color in STRIPES do
			local stripe = fx.part(Vector3.new(0.05, 1.1, 3.6), start, color, Enum.Material.Fabric)
			add(stripe, CFrame.new(0.15, 1.2 + index * 1.1, 0.9))
		end
		for _, z in { -2.2, 0.4 } do
			local crew =
				fx.part(Vector3.new(0.9, 1.4, 0.6), start, Color3.fromRGB(40, 40, 50), Enum.Material.SmoothPlastic)
			add(crew, CFrame.new(1.4, 1.1, z))
		end
		for _, part in yole do
			local target = part.Transparency
			part.Transparency = 1
			fx.tween(part, if long then 0.7 else 0.15, { Transparency = target })
		end
		if actor then
			actor.pose(POSES.command, 0.3)
		end
	end)
	if long then
		at(1.0, function()
			fx.speedLines(0.4)
		end)
	end
	at(tiltStart, function()
		fx.speedLines(0.6)
		fx.fov(90, impact - tiltStart)
		if actor then
			actor.pose(POSES.leanBack, 0.3)
		end
	end)
	at(impact, function()
		fx.speedLines(0.9)
		if actor then
			actor.pose(POSES.armsUp, 0.2)
		end
	end)
	at(crashAt, function()
		fx.speedLines(0)
		-- la vague : la yole éclate en planches colorées
		local crash = start.Position + forward * 30
		local wave = fx.part(Vector3.new(14, 6, 3), CFrame.lookAt(crash, crash - forward), SEA, Enum.Material.Glass)
		wave.Transparency = 0.2
		fx.tween(wave, 0.8, { Size = Vector3.new(18, 9, 3), Transparency = 1 })
		for _, part in yole do
			part.Anchored = false
			part.CanCollide = false
			part.AssemblyLinearVelocity = forward * fx.random:NextNumber(-4, 8)
				+ Vector3.new(fx.random:NextNumber(-8, 8), fx.random:NextNumber(10, 20), 0)
			part.AssemblyAngularVelocity = Vector3.new(fx.random:NextNumber(-8, 8), fx.random:NextNumber(-8, 8), 0)
		end
		local spray = fx.emitter(crash, function(e: ParticleEmitter)
			e.Color = ColorSequence.new(Color3.fromRGB(230, 250, 255))
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0.2) })
			e.Lifetime = NumberRange.new(0.8, 1.4)
			e.Speed = NumberRange.new(10, 22)
			e.SpreadAngle = Vector2.new(60, 60)
			e.Acceleration = Vector3.new(0, -25, 0)
			e.EmissionDirection = Enum.NormalId.Top
		end)
		spray:Emit(if fx.reduced then 50 else 120)
		if actor then
			actor.moveTo(Kit.standAt(fx, 0.8, 0), 0.6) -- il revient au bord, bras en l'air
			actor.pose(POSES.armsWide, 0.4)
		end
	end)

	return {
		cues = cues,
		update = function(t: number)
			local body = hull
			if body == nil or t >= crashAt then
				return
			end
			-- la yole se couche (roulis), puis file après le coup de vent
			roll = if t < tiltStart
				then 0
				else math.rad(55) * math.sin(math.min(1, Kit.phase(t, tiltStart, impact) * 1.2) * math.pi / 2)
			if t >= impact then
				roll *= 1 - Kit.phase(t, impact, impact + 0.4)
				travel = 30 * Kit.phase(t, impact, crashAt) ^ 1.6
			end
			local frame = start * CFrame.new(0, 0, -travel) * CFrame.Angles(0, 0, roll)
			for part, offset in offsets do
				part.CFrame = frame * offset
			end
			if actor then
				-- le capitaine debout à l'arrière de la yole
				local feet = frame * CFrame.new(0, 0.4, 3.2)
				actor.model:PivotTo(feet + Vector3.new(0, actor.standingHeight - fx.floorY, 0))
			end
		end,
		camera = function(t: number): CFrame
			local body = hull
			local position = if body then body.Position else fx.center
			if long and t < 1.0 then
				return Kit.wide(fx, 16, 7, 0.1 * t)
			elseif long and t < tiltStart then
				return Kit.faceShot(fx, 3, 0.4)
			elseif t < impact then
				-- caméra penchée, au ras de l'eau
				local eye = position + Kit.right(fx) * 9 + Vector3.new(0, 1.2, 0)
				return CFrame.lookAt(eye, position + Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.rad(20))
			elseif t < crashAt then
				-- poursuite latérale
				local eye = position + Kit.right(fx) * 10 + forward * 2 + Vector3.new(0, 2.5, 0)
				return CFrame.lookAt(eye, position + Vector3.new(0, 1.5, 0))
			elseif t < seconds - 0.8 then
				return Kit.topDown(fx, 22, 0.2)
			end
			return Kit.front(fx, 6)
		end,
	}
end
