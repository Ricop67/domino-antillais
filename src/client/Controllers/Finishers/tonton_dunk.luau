--!strict
-- Tonton Dunk. Le corps est animé image par image par la feuille d'animation (_TontonMoves, KeyframeClip) ;
-- ce script calcule le TRAJET dans la scène et place les effets aux mêmes instants.
-- Version longue : il se lève, recule de dix pas (compte à rebours, poussière, la table tremble), fait tourner
-- le double-six, se transforme (aura Saiyan), pointe la table, se ramasse… et S'ENVOLE depuis là (cratère,
-- onde de choc) : salto au ralenti très haut au-dessus de la table, sous un panier de lumière, puis il plonge
-- et la table EXPLOSE avec tous les dominos. Réception de super-héros, bras croisés.
-- Version courte : il bondit de sa chaise sur la table, rebondit très haut, dunk.

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)
local KeyframeClip = require(script.Parent.Parent.KeyframeClip)
local Kit = require(script.Parent._Kit)
local Moves = require(script.Parent._TontonMoves)

local STRAW = Color3.fromRGB(222, 192, 128)
local IVORY = Color3.fromRGB(244, 238, 222)
local HOOP = Color3.fromRGB(255, 150, 40)
local GOLD = Color3.fromRGB(255, 200, 40)
local DUST = Color3.fromRGB(180, 150, 115)
local COLORS = { Color3.fromRGB(230, 40, 40), Color3.fromRGB(250, 200, 40), Color3.fromRGB(30, 150, 70) }

local function smooth(alpha: number): number
	return alpha * alpha * (3 - 2 * alpha)
end

return function(fx: FinisherEngine.Fx): FinisherEngine.Script
	local long = fx.long
	local M: any = if long then Moves.LONG else Moves.SHORT
	local sheet = if long then Moves.long(KeyframeClip :: any) else Moves.short(KeyframeClip :: any)
	local clip = KeyframeClip.compile(sheet :: any)
	local actor = fx.actor
	local cues: { FinisherEngine.Cue } = {}
	local function at(t: number, run: () -> ())
		table.insert(cues, Kit.cue(t, run))
	end

	-- Points du trajet (repère du monde, toujours tourné vers la table) ---------------------------------
	local onTable = fx.center.Y - fx.floorY -- hauteur du plateau au-dessus du sol
	local seated = if actor then actor.seated else Kit.standAt(fx, 0, 0)
	local atSeat = Kit.standAt(fx, if long then 0.6 else 0.3, 0)
	local walked = Kit.standAt(fx, 9, 0)
	local above = Kit.standOn(fx, fx.center, onTable + 9) -- là où il plane avant de plonger
	local peak = walked:Lerp(above, 0.7) + Vector3.new(0, 4, 0) -- sommet de l'envol
	local edge = Kit.standOn(fx, fx.winner.seatPoint + fx.winner.facing * 1.4, onTable)
	local hopApex = Kit.standOn(fx, fx.center, onTable + 6)
	local strike = Kit.standOn(fx, fx.center, onTable - 0.2)
	local ground = Kit.standOn(fx, fx.center)
	local right = Kit.right(fx)

	-- où se trouve Tonton à l'instant t (le clip ajoute ses balancements et son accroupi par-dessus)
	local function path(t: number): CFrame
		if long then
			if t < 1.3 then
				return seated:Lerp(atSeat, smooth(Kit.phase(t, 0.25, 1.3)))
			elseif t < M.back then
				return atSeat
			elseif t < M.stop then
				-- marche arrière pas à pas : il recule pendant chaque pas, pied posé entre deux pas
				local done, start = 0, M.back
				for index, duration in Moves.WALK_STEPS do
					if t < start + duration then
						return atSeat:Lerp(walked, (done + smooth((t - start) / duration)) / #Moves.WALK_STEPS)
					end
					done = index
					start += duration
				end
				return walked
			elseif t < M.launch then
				return walked
			elseif t < M.apex then
				-- l'envol : il part comme une fusée puis ralentit en montant
				local alpha = Kit.phase(t, M.launch, M.apex)
				local position = walked.Position:Lerp(peak.Position, 1 - (1 - alpha) ^ 2)
				local height = walked.Y + (peak.Y - walked.Y) * (1 - (1 - alpha) ^ 2.4)
				return CFrame.new(position.X, height, position.Z) * walked.Rotation
			elseif t < M.dive then
				-- il plane au-dessus de la table ; salto avant au ralenti (rotation autour de l'axe des épaules)
				local base = peak:Lerp(above, smooth(Kit.phase(t, M.apex, M.dive)))
				local turn = smooth(Kit.phase(t, M.flipStart, M.flipEnd)) * math.pi * 2
				return base * CFrame.fromAxisAngle(Vector3.xAxis, -turn)
			elseif t < M.impact then
				local alpha = Kit.phase(t, M.dive, M.impact)
				return above:Lerp(strike, alpha * alpha) -- il plonge en accélérant
			end
		else
			if t < M.leap then
				return seated:Lerp(atSeat, smooth(Kit.phase(t, 0, M.leap)))
			elseif t < M.onTable then
				-- bond en arc jusqu'au bord de la table
				local alpha = Kit.phase(t, M.leap, M.onTable)
				return atSeat:Lerp(edge, alpha) + Vector3.new(0, 4 * 2.2 * alpha * (1 - alpha), 0)
			elseif t < M.spring then
				return edge
			elseif t < M.apex then
				local alpha = Kit.phase(t, M.spring, M.apex)
				return edge:Lerp(hopApex, 1 - (1 - alpha) ^ 2) -- monte en ralentissant
			elseif t < M.slam then
				return hopApex + Vector3.new(0, 0.2 * Kit.phase(t, M.apex, M.slam), 0)
			elseif t < M.impact then
				local alpha = Kit.phase(t, M.slam, M.impact)
				return (hopApex + Vector3.new(0, 0.2, 0)):Lerp(strike, alpha * alpha)
			end
		end
		if t < M.fall then
			return strike -- suspendu au-dessus de la table qui explose
		elseif t < M.land then
			local alpha = Kit.phase(t, M.fall, M.land)
			return strike:Lerp(ground, alpha * alpha) -- retombe (gravité)
		end
		return ground
	end

	-- Accessoires ------------------------------------------------------------------------------------
	local hat: { Part } = {}
	local ball: Part? = nil
	local counter: TextLabel? = nil
	local power: Kit.Power? = nil
	local spin = 0
	local hoopCenter = fx.center + Vector3.new(0, 7.5, 0)

	local function feetSmoke(amount: number, size: number?)
		local torso = Kit.torso(fx)
		fx.smoke(Vector3.new(torso.X, fx.floorY + 0.3, torso.Z), amount, DUST, size or 1.6)
	end

	local function putHat()
		local brim = fx.part(Vector3.new(0.1, 2.2, 2.2), CFrame.new(Kit.head(fx)), STRAW, Enum.Material.Fabric)
		brim.Shape = Enum.PartType.Cylinder
		Kit.attach(fx, brim, "Head", CFrame.new(0, 0.55, 0) * CFrame.Angles(0, 0, math.rad(90)))
		local crown = fx.part(Vector3.new(0.7, 0.9, 0.9), brim.CFrame, STRAW, Enum.Material.Fabric)
		crown.Shape = Enum.PartType.Cylinder
		Kit.attach(fx, crown, "Head", CFrame.new(0, 0.85, 0) * CFrame.Angles(0, 0, math.rad(90)))
		hat = { brim, crown }
	end

	-- le double-six : assez grand pour être vu, avec ses deux six en points noirs
	local function holdBall()
		local domino =
			fx.part(Vector3.new(0.7, 1.4, 0.3), CFrame.new(Kit.torso(fx)), IVORY, Enum.Material.SmoothPlastic)
		for _, y in { -0.35, 0.35 } do
			for _, x in { -0.18, 0.18 } do
				for _, dy in { -0.18, 0, 0.18 } do
					local pip = fx.part(Vector3.new(0.09, 0.09, 0.02), domino.CFrame, Color3.fromRGB(20, 20, 20))
					pip.CFrame = domino.CFrame * CFrame.new(x, y + dy * 0.6, -0.16)
					pip.Anchored = false
					pip.Massless = true
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = domino
					weld.Part1 = pip
					weld.Parent = pip
				end
			end
		end
		Kit.attach(fx, domino, "RightHand", CFrame.new(0, -0.6, 0))
		ball = domino
	end

	local function hoop()
		for index = 1, 16 do
			local angle = index / 16 * math.pi * 2
			local point = hoopCenter + Vector3.new(math.cos(angle) * 1.8, 0, math.sin(angle) * 1.8)
			local link = fx.part(Vector3.new(0.2, 0.2, 0.6), CFrame.lookAt(point, hoopCenter), HOOP, Enum.Material.Neon)
			link.Transparency = 1
			fx.tween(link, 0.4, { Transparency = 0 })
			local net = fx.part(
				Vector3.new(0.05, 1.8, 0.05),
				CFrame.new(hoopCenter + Vector3.new(math.cos(angle) * 1.3, -0.9, math.sin(angle) * 1.3)),
				Color3.new(1, 1, 1),
				Enum.Material.Neon
			)
			net.Transparency = 1
			fx.tween(net, 0.5, { Transparency = 0.35 })
		end
		fx.sparks(hoopCenter, 30, HOOP)
	end

	local function hatFlies()
		for _, piece in hat do
			for _, child in piece:GetChildren() do
				if child:IsA("WeldConstraint") then
					child:Destroy()
				end
			end
			piece.Anchored = true
			local target = piece.CFrame * CFrame.Angles(0.6, 0, 0) + Vector3.new(0, 6, 0)
			fx.tween(piece, 0.9, { CFrame = target }, Enum.EasingStyle.Sine)
		end
	end

	local function hatBack()
		local head = Kit.head(fx)
		local facing = CFrame.lookAt(head, head + fx.winner.facing)
		for index, piece in hat do
			local offset = if index == 1 then 0.55 else 0.85
			local target = facing * CFrame.new(0, offset, 0) * CFrame.Angles(0, 0, math.rad(90))
			fx.tween(piece, 0.7, { CFrame = target }, Enum.EasingStyle.Bounce)
		end
	end

	-- Effets, calés sur la feuille d'animation ------------------------------------------------------------
	at(0, function()
		fx.placeFinalTile(0.35)
		putHat()
		if not long then
			holdBall()
		end
	end)

	if long then
		at(M.gaze, function()
			fx.blur(3, 0.6)
			local leaves = fx.emitter(Kit.torso(fx) - fx.winner.facing * 6, function(e: ParticleEmitter)
				e.Color = ColorSequence.new(Color3.fromRGB(60, 140, 60))
				e.Size = NumberSequence.new(0.25)
				e.Lifetime = NumberRange.new(1.5, 2.2)
				e.Speed = NumberRange.new(8, 12)
				e.SpreadAngle = Vector2.new(20, 20)
				e.RotSpeed = NumberRange.new(-200, 200)
				e.Rate = if fx.reduced then 6 else 14
			end)
			task.delay(M.back - M.gaze + 1, function()
				leaves.Enabled = false
			end)
		end)
		at(M.back, function()
			fx.blur(0, 0.3)
			counter = fx.label("10", UDim2.fromScale(0.9, 0.2), UDim2.fromScale(0.08, 0.1))
		end)
		local stepAt = M.back
		for index, duration in Moves.WALK_STEPS do
			at(stepAt, function()
				local label = counter
				if label then
					label.Text = tostring(11 - index)
					label.TextColor3 = if index >= 8 then Color3.fromRGB(255, 90, 60) else Color3.new(1, 1, 1)
				end
				feetSmoke(3)
				fx.shake(0.02 + index * 0.004, 0.1) -- la table tremble à chaque pas
				Kit.hopDominoes(fx, 0.06 + index * 0.012, 0.16)
			end)
			stepAt += duration
		end
		at(M.stop, function()
			local label = counter
			if label then
				label:Destroy()
			end
			holdBall()
			fx.blur(6, 0.3)
		end)
		at(M.stop + 0.5, function()
			local held = ball
			if held then
				fx.sparks(held.Position, 12, GOLD)
			end
		end)
		at(M.power, function()
			fx.blur(0, 0.3)
			local held = ball
			if held then
				held.Anchored = false
				Kit.attach(fx, held, "RightHand", CFrame.new(0, -0.6, 0)) -- le domino revient dans sa main
			end
			power = Kit.powerUp(fx, GOLD)
			fx.fov(62, 1.0)
		end)
		at(M.point, function()
			fx.fov(70, 0.4)
		end)
		-- il se ramasse : le sol se fissure sous ses pieds
		at(M.coil, function()
			local torso = Kit.torso(fx)
			Kit.ring(fx, Vector3.new(torso.X, fx.floorY + 0.15, torso.Z), 5, GOLD, 0.35)
			fx.shake(0.08, 0.25)
			feetSmoke(6)
		end)
		-- DÉTENTE : cratère, onde de choc, poussière, la table tremble, les dominos décollent
		at(M.launch, function()
			local torso = Kit.torso(fx)
			local feet = Vector3.new(torso.X, fx.floorY + 0.2, torso.Z)
			Kit.ring(fx, feet, 16, GOLD, 0.7)
			Kit.ring(fx, feet + Vector3.new(0, 0.1, 0), 10, Color3.new(1, 1, 1), 0.45)
			fx.smoke(feet, if fx.reduced then 10 else 22, DUST, 3.5)
			fx.sparks(feet + Vector3.new(0, 0.5, 0), 40, GOLD)
			fx.shake(0.3, 0.5)
			fx.speedLines(1)
			fx.fov(92, 0.3)
			Kit.hopDominoes(fx, 1.0, 0.32)
			hatFlies()
		end)
		at(M.apex, function()
			fx.speedLines(0.25)
			fx.fov(75, 0.8)
			hoop()
		end)
		at(M.dive, function()
			fx.speedLines(0.95)
			fx.fov(58, M.impact - M.dive) -- il fonce vers nous
		end)
	else
		at(0.05, function()
			fx.speedLines(0.8)
			fx.fov(85, M.leap - 0.05)
		end)
		at(M.leap, function()
			feetSmoke(8)
		end)
		at(M.onTable, function()
			-- il atterrit sur la table : elle encaisse, les dominos sautent
			fx.shake(0.14, 0.25)
			Kit.hopDominoes(fx, 0.8, 0.28)
			fx.smoke(fx.center + Vector3.new(0, 0.3, 0), 8, DUST, 1.8)
		end)
		at(M.spring, function()
			fx.speedLines(0.35)
			hoop()
			hatFlies()
		end)
	end

	at(M.slam, function()
		local current = power
		if current then
			current.stop()
			power = nil
		end
		Kit.hopDominoes(fx, 1.6, 0.24) -- les dominos décollent juste avant le coup
	end)
	at(M.impact, function()
		fx.speedLines(0)
		fx.shake(if long then 0.5 else 0.35, 0.7)
		fx.smoke(fx.center + Vector3.new(0, 0.5, 0), if fx.reduced then 12 else 26, DUST, 4.5)
		Kit.ring(fx, fx.center + Vector3.new(0, 0.3, 0), 22, Color3.new(1, 1, 1), 0.6)
		for index, color in COLORS do
			Kit.fireworks(fx, fx.center + Vector3.new((index - 2) * 2.5, 1.5, 0), color, 36)
		end
		local held = ball
		if held then
			held.Transparency = 1
		end
	end)
	at(M.land, function()
		feetSmoke(if long then 12 else 6)
		Kit.ring(fx, Vector3.new(fx.center.X, fx.floorY + 0.2, fx.center.Z), 9, Color3.fromRGB(230, 210, 170), 0.6)
		fx.shake(0.12, 0.25)
	end)
	at(M.cross - 0.3, hatBack)

	return {
		cues = cues,
		update = function(t: number, deltaTime: number)
			if actor then
				actor.applyClip(clip, t, path(t))
			end
			-- le double-six tourne au bout de son doigt (axe -Y de la main = vers les doigts)
			local held = ball
			if held and long and t >= M.stop + 0.45 and t < M.power then
				spin += deltaTime * 14
				local hand = Kit.bodyPart(fx, "RightHand")
				if hand then
					for _, child in held:GetChildren() do
						if child:IsA("WeldConstraint") and child.Part0 == hand then
							child:Destroy()
						end
					end
					held.Anchored = true
					held.CFrame = hand.CFrame * CFrame.new(0, -(hand.Size.Y / 2 + 0.8), 0) * CFrame.Angles(0, spin, 0)
				end
			end
		end,
		camera = function(t: number): CFrame
			local torso = Kit.torso(fx)
			if long then
				if t < M.gaze then
					return Kit.wide(fx, 13, 5, 0.05 * t) -- plan fixe, il se lève sans un mot
				elseif t < M.back then
					return Kit.faceShot(fx, 2.3, Kit.phase(t, M.gaze, M.back), 0.05) -- les yeux sous le bakoua
				elseif t < M.stop then
					-- travelling arrière, au ras du sol, de trois quarts
					local eye = Vector3.new(torso.X, fx.floorY + 0.9, torso.Z) + fx.winner.facing * 4.5 + right * 2.5
					return CFrame.lookAt(eye, torso + Vector3.new(0, 0.8, 0)) * CFrame.Angles(0, 0, math.rad(5))
				elseif t < M.power then
					-- gros plan sur la main et le domino qui tourne
					local hand = Kit.bodyPart(fx, "RightHand")
					local target = if hand then hand.Position + Vector3.new(0, 0.9, 0) else Kit.head(fx)
					return CFrame.lookAt(target + fx.winner.facing * 2.6 + right + Vector3.new(0, 0.1, 0), target)
				elseif t < M.point then
					-- transformation : contre-plongée qui tourne lentement autour de lui
					local alpha = Kit.phase(t, M.power, M.point)
					local around = (CFrame.Angles(0, -0.6 + alpha * 1.2, 0) * CFrame.new(fx.winner.facing * 5.5)).Position
					return CFrame.lookAt(
						Vector3.new(torso.X, fx.floorY + 0.7, torso.Z) + around,
						torso + Vector3.new(0, 1.4, 0)
					)
				elseif t < M.coil then
					return Kit.lowAngle(fx, 4, 10) -- plan de héros : il pointe la table
				elseif t < M.launch + 0.25 then
					-- caméra au sol tout près de ses pieds : il s'arrache du sol vers le ciel
					local base = walked.Position
					local eye = Vector3.new(base.X, fx.floorY + 0.4, base.Z) + fx.winner.facing * 2.4 + right * 1.4
					return CFrame.lookAt(eye, torso + Vector3.new(0, 1.2, 0))
				elseif t < M.apex then
					-- on le suit d'en dessous, derrière lui : il file vers la table
					return CFrame.lookAt(torso - fx.winner.facing * 7 + right * 2 + Vector3.new(0, -2.5, 0), torso)
				elseif t < M.dive then
					-- dans le ciel : la caméra tourne lentement autour du salto
					local alpha = Kit.phase(t, M.apex, M.dive)
					local around = (CFrame.Angles(0, 0.4 + alpha * math.pi * 0.9, 0) * CFrame.new(right * 8)).Position
					return CFrame.lookAt(torso + around + Vector3.new(0, 1.5, 0), torso)
				elseif t < M.impact then
					-- depuis la table : il plonge droit sur nous
					return CFrame.lookAt(
						fx.center + Vector3.new(0, 1.3, 0) - fx.winner.facing * 3.5 + right * 1.5,
						torso
					)
				end
			else
				if t < M.leap then
					return CFrame.lookAt(torso + right * 7.5 + Vector3.new(0, 1, 0), torso) -- travelling latéral
				elseif t < M.spring then
					return CFrame.lookAt(fx.center + right * 10 + Vector3.new(0, 2.5, 0), torso) -- le bond sur la table
				elseif t < M.impact then
					local eye = fx.center - fx.winner.facing * 4 + Vector3.new(0, 1.2, 0)
					return CFrame.lookAt(eye, torso + Vector3.new(0, 1, 0)) -- contre-plongée, le panier au-dessus
				end
			end
			if t < M.cross then
				-- « bullet time » : la caméra tourne autour de lui
				local alpha = Kit.phase(t, M.impact, M.cross)
				local offset = (CFrame.Angles(0, alpha * math.pi, 0) * CFrame.new(fx.winner.facing * 7)).Position
				return CFrame.lookAt(torso + offset + Vector3.new(0, 2, 0), torso)
			end
			return Kit.front(fx, 5)
		end,
	}
end
