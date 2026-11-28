--!strict
-- Soucougnan (version mignonne) : la nuit tombe, une petite boule de lumière aux grands yeux surgit en
-- zigzag, tourne autour de la table, s'arrête… clin d'œil, FWIIIP ! elle aspire tous les dominos en spirale,
-- la table se replie en étoile, elle gonfle, rougit… POP ! feu d'artifice. Jamais effrayant.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local Kit = require(script.Parent._Kit)

local BALL = Color3.fromRGB(255, 200, 90)
local PINK = Color3.fromRGB(255, 130, 170)

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local enterAt = if long then 1.0 else 0
	local orbitAt = if long then 1.8 else 0
	local stopAt = if long then 2.6 else impact - 0.1
	local swellAt = if long then 4.2 else 1.2
	local popAt = if long then 5.0 else 1.5
	local ball: Part? = nil
	local eyes: { Part } = {}
	local sucked: { { part: BasePart, from: CFrame } } = {}
	local proxyRest: CFrame? = nil
	local entry = fx.center + fx.winner.facing * 30 + Vector3.new(0, 8, 0) -- au loin, derrière la table

	local function ballPosition(t: number): Vector3
		if t < orbitAt then
			-- arrive en zigzag
			local alpha = Kit.phase(t, enterAt, orbitAt)
			local zig = math.sin(alpha * math.pi * 5) * 2
			return entry:Lerp(fx.center + Vector3.new(6, 2, 0), alpha) + Kit.right(fx) * zig
		elseif t < stopAt then
			-- orbite autour de la table, de plus en plus serrée et rapide
			local alpha = Kit.phase(t, orbitAt, stopAt)
			local radius = 6 - 3 * alpha
			local angle = alpha * alpha * math.pi * 4
			return fx.center + Vector3.new(math.cos(angle) * radius, 2, math.sin(angle) * radius)
		end
		-- face à la caméra, au-dessus de la table, puis descend vers le centre
		local alpha = Kit.phase(t, stopAt, impact + 0.3)
		return (fx.center + Vector3.new(0, 2.4, 0) - fx.winner.facing * 1.5):Lerp(
			fx.center + Vector3.new(0, 1.6, 0),
			alpha
		)
	end

	at(0, function()
		fx.placeFinalTile(0.25)
		fx.sky({ ClockTime = 0.5, Brightness = 0.6 }, if long then 1.0 else 0.2) -- nuit étoilée
		local orb = fx.part(Vector3.one * 1, CFrame.new(ballPosition(0)), BALL, Enum.Material.Neon)
		orb.Shape = Enum.PartType.Ball
		local light = Instance.new("PointLight")
		light.Color = BALL
		light.Range = 12
		light.Brightness = 2
		light.Parent = orb
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0.3, 0)
		a1.Position = Vector3.new(0, -0.3, 0)
		a0.Parent = orb
		a1.Parent = orb
		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Color = ColorSequence.new(Color3.fromRGB(255, 230, 140))
		trail.LightEmission = 1
		trail.Lifetime = 0.4
		trail.Parent = orb
		ball = orb
		for _, side in { -1, 1 } do
			local eye = fx.part(
				Vector3.new(0.22, 0.32, 0.1),
				orb.CFrame,
				Color3.fromRGB(20, 20, 30),
				Enum.Material.SmoothPlastic
			)
			table.insert(eyes, eye)
			eye:SetAttribute("Side", side)
		end
		orb.Transparency = if long then 1 else 0
	end)
	if long then
		at(enterAt, function()
			local orb = ball
			if orb then
				orb.Transparency = 0
			end
		end)
	end
	at(stopAt, function()
		fx.speedLines(0) -- elle s'arrête net, clin d'œil
		local eye = eyes[2]
		if eye then
			fx.tween(eye, 0.1, { Size = Vector3.new(0.22, 0.05, 0.1) })
			task.delay(0.15, function()
				if eye.Parent then
					eye.Size = Vector3.new(0.22, 0.32, 0.1)
				end
			end)
		end
	end)
	at(impact, function()
		local proxy = fx.proxy()
		if proxy then
			proxyRest = proxy:GetPivot()
			for _, part in proxy:GetChildren() do
				if part:IsA("BasePart") and string.sub(part.Name, 1, 6) == "Domino" then
					part.Parent = proxy.Parent -- hors du bloc : la table rétrécit, pas les dominos
					table.insert(sucked, { part = part, from = part.CFrame })
				end
			end
		end
	end)
	at(swellAt, function()
		local orb = ball
		if orb then
			fx.tween(orb, popAt - swellAt, { Size = Vector3.one * 3, Color = PINK })
		end
	end)
	at(popAt, function()
		local orb = ball
		if orb then
			orb.Transparency = 1
			Kit.fireworks(fx, orb.Position, BALL, 60)
			Kit.fireworks(fx, orb.Position, PINK, 40)
			Kit.fireworks(fx, orb.Position + Vector3.new(0, 3, 0), Color3.fromRGB(120, 200, 255), 40)
		end
		for _, eye in eyes do
			eye.Transparency = 1
		end
		fx.word("POP !", PINK, 0.3)
	end)

	return {
		cues = cues,
		update = function(t: number)
			local orb = ball
			if orb == nil then
				return
			end
			if t < popAt then
				local position = ballPosition(t)
				local look = CFrame.lookAt(position, position - fx.winner.facing) -- regarde vers le gagnant
				orb.CFrame = look
				for _, eye in eyes do
					local side = eye:GetAttribute("Side") :: number
					eye.CFrame = look * CFrame.new(side * 0.2, 0.12, -orb.Size.Z / 2)
				end
			end
			if t >= impact and t < swellAt then
				-- aspiration en spirale ; la table se replie en étoile
				local alpha = Kit.phase(t, impact, swellAt)
				for index, item in sucked do
					local angle = alpha * math.pi * 3 + index
					local target = orb.Position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (1 - alpha) * 2
					item.part.CFrame = CFrame.new(item.from.Position:Lerp(target, alpha * alpha))
						* CFrame.Angles(angle, angle, 0)
					item.part.Transparency = if alpha > 0.95 then 1 else 0
				end
				local proxy = fx.proxy()
				local rest = proxyRest
				if proxy and rest then
					proxy:PivotTo(rest * CFrame.Angles(0, alpha * math.pi * 2, 0) + Vector3.new(0, alpha * 1.5, 0))
					proxy:ScaleTo(math.max(0.02, 1 - alpha))
				end
			end
		end,
		camera = function(t: number): CFrame
			local orb = ball
			local position = if orb then orb.Position else fx.center
			if long and t < enterAt then
				return Kit.wide(fx, 14, 5, 0)
			elseif t < stopAt then
				-- suit la boule en orbite
				local eye = fx.center + (position - fx.center).Unit * 11 + Vector3.new(0, 5, 0)
				return CFrame.lookAt(eye, position)
			elseif t < impact + 0.1 then
				return CFrame.lookAt(position - fx.winner.facing * 3.5 + Vector3.new(0, 0.3, 0), position) -- face à elle
			elseif t < popAt then
				return Kit.topDown(fx, 13, Kit.phase(t, impact, popAt) * 0.6)
			end
			return Kit.wide(fx, 14, 6, 0.1 * (t - popAt))
		end,
	}
end
