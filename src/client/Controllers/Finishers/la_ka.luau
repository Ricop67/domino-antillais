--!strict
-- La Ka : la table devient un grand tambour ka. Trois coups lents, quatre rapides, puis de plus en plus
-- vite, une onde de lumière à chaque coup ; mains levées, silence… DOUM ! L'onde fend la table en étoile,
-- les dominos s'envolent en cercle ; poing sur le cœur (« BA-DOUM ! »). Instrument présenté avec respect.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local AvatarActor = require(script.Parent.Parent.AvatarActor)
local Kit = require(script.Parent._Kit)

local POSES = AvatarActor.POSES
local DRUM_WOOD = Color3.fromRGB(110, 62, 34)
local SKIN = Color3.fromRGB(226, 204, 160)
local RED = Color3.fromRGB(230, 60, 40)
local GOLD = Color3.fromRGB(250, 200, 60)

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local impact = fx.timing.impact
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end
	local drum: { Part } = {}
	local drumTop = fx.center + Vector3.new(0, 1.3, 0)

	at(0, function()
		fx.placeFinalTile(0.3)
		-- le tambour apparaît par-dessus la table (fondu)
		local body = fx.part(
			Vector3.new(1.2, 6.4, 6.4),
			CFrame.new(fx.center + Vector3.new(0, 0.65, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			DRUM_WOOD,
			Enum.Material.Wood
		)
		body.Shape = Enum.PartType.Cylinder
		local top = fx.part(
			Vector3.new(0.06, 6.2, 6.2),
			CFrame.new(drumTop) * CFrame.Angles(0, 0, math.rad(90)),
			SKIN,
			Enum.Material.Fabric
		)
		top.Shape = Enum.PartType.Cylinder
		for index = 1, 3 do -- cercles de cordage rouges
			local band = fx.part(
				Vector3.new(0.08, 6.55, 6.55),
				CFrame.new(fx.center + Vector3.new(0, 0.2 + index * 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				RED,
				Enum.Material.Fabric
			)
			band.Shape = Enum.PartType.Cylinder
			table.insert(drum, band)
		end
		table.insert(drum, body)
		table.insert(drum, top)
		for _, part in drum do
			local target = part.Transparency
			part.Transparency = 1
			fx.tween(part, if long then 0.6 else 0.15, { Transparency = target })
		end
		if actor then
			actor.moveTo(Kit.standAt(fx, 0.2, 0), if long then 0.6 else 0.1)
			actor.pose(POSES.drumReady, if long then 0.6 else 0.1)
		end
	end)

	-- coups de tambour : une onde par coup, mains en alternance
	local beats: { number } = if long
		then { 0.9, 1.3, 1.7, 2.0, 2.2, 2.4, 2.6, 2.8, 2.95, 3.1, 3.25, 3.35 }
		else { 0.15, 0.3, 0.45 }
	for index, beat in beats do
		at(beat, function()
			if actor then
				actor.pose(if index % 2 == 0 then POSES.drumLeft else POSES.drumRight, 0.07)
			end
			Kit.ring(fx, drumTop + Vector3.new(0, 0.1, 0), 4 + index * 0.4, if index % 2 == 0 then RED else GOLD, 0.5)
			fx.speedLines(math.min(0.9, index / #beats))
		end)
	end
	at(impact - (if long then 0.2 else 0.15), function()
		fx.speedLines(0) -- mains en l'air, tout se fige
		if actor then
			actor.pose(POSES.armsUp, 0.08)
		end
	end)
	at(impact - 0.05, function()
		if actor then
			actor.pose(POSES.bothSlam, 0.05)
		end
	end)
	at(impact, function()
		Kit.ring(fx, drumTop, 18, RED, 0.9)
		-- le tambour éclate avec la table
		for _, part in drum do
			part.Anchored = false
			part.CanCollide = true
			part.AssemblyLinearVelocity =
				Vector3.new(fx.random:NextNumber(-8, 8), fx.random:NextNumber(12, 20), fx.random:NextNumber(-8, 8))
			part.AssemblyAngularVelocity = Vector3.new(fx.random:NextNumber(-6, 6), 0, fx.random:NextNumber(-6, 6))
		end
	end)
	at(fx.timing.seconds - 1.0, function()
		fx.word("BA-DOUM !", GOLD, 0.3)
		if actor then
			actor.pose(POSES.fistHeart, 0.3)
		end
	end)

	local orbitStart = if long then 2.2 else 0.1
	return {
		cues = cues,
		camera = function(t: number): CFrame
			if long and t < 0.8 then
				return Kit.wide(fx, 12, 6, 0)
			elseif long and t < orbitStart then
				-- gros plans alternés : mains, visage
				return if math.floor(t * 2.5) % 2 == 0 then Kit.faceShot(fx, 2.8, 0.5) else Kit.lowAngle(fx, 3, 0)
			elseif t < impact then
				-- caméra qui tourne autour de lui, de plus en plus vite
				local alpha = Kit.phase(t, orbitStart, impact)
				local angle = alpha * alpha * math.pi * 1.4
				local torso = Kit.torso(fx)
				local offset = (CFrame.Angles(0, angle, 0) * CFrame.new(fx.winner.facing * 4.5)).Position
				return CFrame.lookAt(torso + offset + Vector3.new(0, 0.6, 0), torso)
			elseif t < fx.timing.seconds - 1.0 then
				return Kit.topDown(fx, 16, 0.3 * Kit.phase(t, impact, fx.timing.seconds))
			end
			return Kit.front(fx, 5)
		end,
	}
end
