--!strict
-- Tantie Pilon : la grand-mère toute douce se lève, attrape un pilon énorme, le lève en tremblant…
-- PAM ! L'onde de choc fait sauter les dominos qui restent suspendus, le plateau s'ouvre comme une fleur
-- (« KRAAK ! »), puis elle essuie son pilon en souriant.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES
local WOOD = Color3.fromRGB(150, 104, 62)
local GOLD = Color3.fromRGB(255, 200, 60)

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local liftAt = if long then 1.8 else 0.05
	local aura: ParticleEmitter? = nil

	-- le pilon : un long manche et deux têtes arrondies, tenu à deux mains
	local function pilon()
		local handle = fx.part(Vector3.new(0.45, 4.2, 0.45), CFrame.new(Kit.torso(fx)), WOOD, Enum.Material.Wood)
		handle.Shape = Enum.PartType.Cylinder
		handle.Size = Vector3.new(4.2, 0.45, 0.45)
		for _, offset in { -2.1, 2.1 } do
			local head = fx.part(Vector3.one * 1.1, handle.CFrame * CFrame.new(offset, 0, 0), WOOD, Enum.Material.Wood)
			head.Shape = Enum.PartType.Ball
			head.Anchored = false
			head.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = head
			weld.Parent = head
		end
		-- tenu verticalement dans la main droite, la grosse tête vers le bas
		Kit.attach(fx, handle, "RightHand", CFrame.new(0, -0.4, 0) * CFrame.Angles(0, 0, math.rad(90)))
	end

	at(0, function()
		fx.placeFinalTile(0.35)
		if actor then
			actor.moveTo(Kit.standAt(fx, 0.8, 0), if long then 0.8 else 0.1)
			actor.pose(POSES.stand, if long then 0.8 else 0.1)
		end
		if not long then
			pilon()
		end
	end)
	if long then
		at(1.0, function()
			pilon()
			fx.shake(0.05, 0.4) -- le sol craque sous le poids
		end)
	end
	at(liftAt, function()
		aura = Kit.aura(fx, GOLD)
		fx.speedLines(0.5)
		if actor then
			actor.pose(POSES.heavyLift, if long then 0.7 else 0.35, Enum.EasingStyle.Sine)
		end
	end)
	if long then
		at(2.6, function()
			fx.speedLines(0) -- tout se fige
			fx.blur(4, 0.15)
		end)
	end
	at(impact - 0.06, function()
		fx.blur(0, 0.1)
		if actor then
			actor.pose(POSES.bothSlam, 0.06)
		end
	end)
	at(impact, function()
		local current = aura
		if current then
			current.Enabled = false
		end
		Kit.ring(fx, fx.center + Vector3.new(0, 0.3, 0), 16, Color3.fromRGB(255, 240, 200), 0.9)
		Kit.ring(fx, fx.center + Vector3.new(0, 0.5, 0), 10, GOLD, 0.6)
	end)
	at(impact + 0.3, function()
		fx.word("KRAAK !", Color3.fromRGB(255, 90, 70), 0.3)
	end)
	at(fx.timing.seconds - 1.0, function()
		if actor then
			actor.pose(POSES.stand, 0.5)
		end
	end)

	local pullback = if long then 4.2 else impact + 0.9
	return {
		cues = cues,
		camera = function(t: number): CFrame
			if long and t < 1.0 then
				return Kit.front(fx, 5)
			elseif long and t < 1.8 then
				-- panoramique du sol vers le haut
				local alpha = Kit.phase(t, 1.0, 1.8)
				local torso = Kit.torso(fx)
				local eye = torso + fx.winner.facing * 4 + Vector3.new(0, -1.5 + alpha, 0)
				return CFrame.lookAt(eye, torso + Vector3.new(0, -1 + 2.5 * alpha, 0))
			elseif t < impact then
				return Kit.lowAngle(fx, 3.5, 8) -- contre-plongée extrême
			elseif t < pullback then
				local alpha = Kit.ease(Kit.phase(t, impact, pullback))
				return Kit.topDown(fx, 12 + 6 * alpha, 0.4 * alpha)
			end
			return Kit.front(fx, 5)
		end,
	}
end
