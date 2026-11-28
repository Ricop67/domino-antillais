--!strict
-- Vaval, roi du Carnaval (évènement) : la nuit, une ombre immense ; le géant de carton se dresse derrière
-- la table, couronne dorée, yeux qui s'allument ; il lève un poing énorme… BWAM ! la table part en confettis
-- et en feux d'artifice ; il salue, puis rétrécit et disparaît en étincelles (« A l'anné pwochen ! »).
-- On n'enflamme pas Vaval à l'écran : clin d'œil respectueux à la tradition.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local JointPose = require(script.Parent.Parent.JointPose)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES
local GIANT_SCALE = 5
local GOLD = Color3.fromRGB(250, 200, 40)
local FIREWORKS = { Color3.fromRGB(230, 40, 40), GOLD, Color3.fromRGB(40, 200, 120), Color3.fromRGB(80, 140, 255) }

-- Copie inerte d'un avatar de bot, agrandie : le géant.
local function giant(fx: FinisherEngine.Fx): (Model?, AvatarActor.Actor?)
	local folder = ReplicatedStorage:FindFirstChild("BotAvatars")
	local source = if folder then folder:FindFirstChild("Bot1") else nil
	if source == nil or not source:IsA("Model") then
		return nil, nil
	end
	local wasArchivable = source.Archivable
	source.Archivable = true
	local model = source:Clone()
	source.Archivable = wasArchivable
	local root = model:FindFirstChild("HumanoidRootPart")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or humanoid == nil then
		model:Destroy()
		return nil, nil
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Massless = true
		elseif descendant:IsA("Accessory") then
			descendant:Destroy() -- remplacé par sa couronne
		end
	end
	JointPose.prepare(model) -- articulations animables (Motor6D ou AnimationConstraint)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Animator") then
			descendant:Destroy()
		end
	end
	humanoid.EvaluateStateMachine = false
	humanoid.PlatformStand = true
	root.Anchored = true
	root.Transparency = 1
	model.PrimaryPart = root
	model:ScaleTo(GIANT_SCALE)
	model.Parent = fx.stage
	return model, AvatarActor.new(model, fx.floorY)
end

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local seconds = fx.timing.seconds
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local riseEnd = if long then 2.0 else 0
	local raiseAt = if long then 2.0 else 0
	local saluteAt = if long then 4.8 else 1.9
	local shrinkAt = if long then 6.0 else 2.4
	local place = fx.center + fx.winner.facing * 11 -- derrière la table, vu depuis le gagnant
	local model: Model? = nil
	local actor: AvatarActor.Actor? = nil

	at(0, function()
		fx.placeFinalTile(0.25)
		fx.sky({ ClockTime = 21.5, Brightness = 0.8 }, if long then 0.8 else 0.2) -- nuit violette de carnaval
		local built, giantActor = giant(fx)
		model, actor = built, giantActor
		if built and giantActor then
			local height = giantActor.standingHeight - fx.floorY
			local up = CFrame.lookAt(
				Vector3.new(place.X, fx.floorY + height, place.Z),
				Vector3.new(fx.center.X, fx.floorY + height, fx.center.Z)
			)
			giantActor.pose(POSES.stand, 0)
			-- couronne dorée
			local head = built:FindFirstChild("Head")
			if head and head:IsA("BasePart") then
				for index = 1, 5 do
					local angle = index / 5 * math.pi * 2
					local point =
						fx.part(Vector3.new(0.6, 1.4, 0.6) * GIANT_SCALE / 3, head.CFrame, GOLD, Enum.Material.Neon)
					point.CFrame = head.CFrame
						* CFrame.new(math.cos(angle) * 1.4, head.Size.Y / 2 + 0.6, math.sin(angle) * 1.4)
					point.Anchored = false
					point.Massless = true
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = head
					weld.Part1 = point
					weld.Parent = point
				end
			end
			if long then
				built:PivotTo(up - Vector3.new(0, height * 1.6, 0)) -- sous le sol : il va se dresser
				giantActor.moveTo(up, riseEnd - 0.3, Enum.EasingStyle.Sine)
			else
				built:PivotTo(up)
			end
		end
		-- confettis qui tombent déjà doucement
		local drizzle = fx.emitter(fx.center + Vector3.new(0, 14, 0), function(e: ParticleEmitter)
			e.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, FIREWORKS[1]),
				ColorSequenceKeypoint.new(0.5, GOLD),
				ColorSequenceKeypoint.new(1, FIREWORKS[3]),
			})
			e.Size = NumberSequence.new(0.2)
			e.Lifetime = NumberRange.new(3, 4)
			e.Speed = NumberRange.new(0, 1)
			e.Acceleration = Vector3.new(0, -3, 0)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Rate = if fx.reduced then 8 else 20
		end)
		task.delay(impact, function()
			drizzle.Enabled = false
		end)
	end)
	at(raiseAt, function()
		fx.speedLines(0.6)
		fx.fov(100, if long then 0.9 else 0.4) -- perspective forcée : le poing remplit l'écran
		local current = actor
		if current then
			current.pose(POSES.rightArmUp, if long then 0.9 else 0.45, Enum.EasingStyle.Sine)
		end
	end)
	if long then
		at(3.0, function()
			fx.speedLines(0) -- tout se fige, un seul confetti dans la lumière
		end)
	end
	at(impact - 0.06, function()
		local current = actor
		if current then
			current.pose(POSES.slamDown, 0.06)
		end
	end)
	at(impact, function()
		for index, color in FIREWORKS do
			local angle = index / #FIREWORKS * math.pi * 2
			Kit.fireworks(fx, fx.center + Vector3.new(math.cos(angle) * 4, 6 + index, math.sin(angle) * 4), color, 50)
		end
		fx.shake(0.25, 0.5)
	end)
	at(impact + 0.8, function()
		Kit.fireworks(fx, fx.center + Vector3.new(0, 12, 0), GOLD, 60)
	end)
	at(saluteAt, function()
		local current = actor
		if current then
			current.pose(POSES.armsWide, 0.4)
		end
	end)
	at(shrinkAt, function()
		local built = model
		if built then
			-- rétrécit en petite marionnette et disparaît en étincelles dorées
			local scale = Instance.new("NumberValue")
			scale.Value = GIANT_SCALE
			scale.Parent = built
			scale.Changed:Connect(function(value: number)
				if built.Parent then
					built:ScaleTo(math.max(0.05, value))
				end
			end)
			fx.tween(scale, seconds - shrinkAt - 0.1, { Value = 0.3 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			Kit.fireworks(fx, built:GetPivot().Position, GOLD, 40)
		end
		fx.title("A l'anné pwochen !")
	end)

	return {
		cues = cues,
		camera = function(t: number): CFrame
			local built = model
			local giantPos = if built then built:GetPivot().Position else place + Vector3.new(0, 10, 0)
			if long and t < 1.0 then
				return Kit.wide(fx, 12, 5, 0) -- une ombre passe sur la table
			elseif t < riseEnd then
				-- panoramique vers le haut : vertige
				local alpha = Kit.phase(t, 1.0, riseEnd)
				local eye = fx.center - fx.winner.facing * 8 + Vector3.new(0, 2, 0)
				return CFrame.lookAt(eye, fx.center:Lerp(giantPos + Vector3.new(0, 8, 0), alpha))
			elseif t < impact then
				local eye = fx.center - fx.winner.facing * 7 + Vector3.new(0, 3, 0)
				return CFrame.lookAt(eye, giantPos + Vector3.new(0, 6, 0))
			elseif t < saluteAt then
				local alpha = Kit.phase(t, impact, saluteAt)
				return Kit.topDown(fx, 20, alpha * 1.2)
			end
			local eye = fx.center - fx.winner.facing * 16 + Vector3.new(0, 6, 0)
			return CFrame.lookAt(eye, giantPos + Vector3.new(0, 5, 0))
		end,
	}
end
