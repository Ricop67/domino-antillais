--!strict
-- Outils communs aux scripts de coups finals : places autour de la table, plans de caméra,
-- accessoires tenus en main, onde de choc, feux d'artifice. Le moteur ignore ce module (pas un coup final).

local FinisherEngine = require(script.Parent.Parent.FinisherEngine)

type Fx = FinisherEngine.Fx

local Kit = {}

function Kit.cue(at: number, run: () -> ()): FinisherEngine.Cue
	return { at = at, run = run }
end

-- Avancement 0 à 1 de t entre deux instants.
function Kit.phase(t: number, start: number, finish: number): number
	if finish <= start then
		return if t >= finish then 1 else 0
	end
	return math.clamp((t - start) / (finish - start), 0, 1)
end

function Kit.ease(alpha: number): number
	return 1 - (1 - alpha) ^ 3
end

function Kit.right(fx: Fx): Vector3
	return fx.winner.facing:Cross(Vector3.yAxis)
end

-- Place de l'avatar (au sol, sous son bassin).
function Kit.seatBase(fx: Fx): Vector3
	local actor = fx.actor
	if actor then
		return actor.seated.Position
	end
	return fx.winner.seatPoint - fx.winner.facing * 1.5
end

-- Pivot debout : `back` studs en arrière de sa place, `side` sur le côté, tourné vers la table.
function Kit.standAt(fx: Fx, back: number, side: number, lift: number?): CFrame
	local base = Kit.seatBase(fx)
	local height = if fx.actor then fx.actor.standingHeight else fx.floorY + 3
	local position = Vector3.new(base.X, height + (lift or 0), base.Z) - fx.winner.facing * back + Kit.right(fx) * side
	return CFrame.lookAt(position, position + fx.winner.facing)
end

-- Pivot debout à un point donné (monde), tourné vers la table.
function Kit.standOn(fx: Fx, point: Vector3, lift: number?): CFrame
	local height = if fx.actor then fx.actor.standingHeight else fx.floorY + 3
	local position = Vector3.new(point.X, height + (lift or 0), point.Z)
	return CFrame.lookAt(position, position + fx.winner.facing)
end

-- Pièces R15 et leur équivalent R6 (bras et torse d'un bloc).
local R6_PARTS: { [string]: string } = {
	RightHand = "Right Arm",
	LeftHand = "Left Arm",
	RightLowerArm = "Right Arm",
	UpperTorso = "Torso",
	LowerTorso = "Torso",
}

function Kit.bodyPart(fx: Fx, name: string): BasePart?
	local actor = fx.actor
	if actor == nil then
		return nil
	end
	local part = actor.model:FindFirstChild(name) or (R6_PARTS[name] and actor.model:FindFirstChild(R6_PARTS[name]))
	return if part and part:IsA("BasePart") then part else nil
end

-- Tête actuelle (suit l'avatar quand il bouge).
function Kit.head(fx: Fx): Vector3
	local head = Kit.bodyPart(fx, "Head")
	if head then
		return head.Position
	end
	return fx.winner.head or (fx.winner.seatPoint + Vector3.new(0, 2.5, 0))
end

function Kit.torso(fx: Fx): Vector3
	local torso = Kit.bodyPart(fx, "UpperTorso")
	if torso then
		return torso.Position
	end
	return fx.winner.torso or (fx.winner.seatPoint + Vector3.new(0, 1.5, 0))
end

-- Gros plan sur le visage, depuis le côté de la table ; `push` de 0 à 1 rapproche la caméra.
function Kit.faceShot(fx: Fx, distance: number, push: number, low: number?): CFrame
	local head = Kit.head(fx)
	local eye = head
		+ fx.winner.facing * (distance * (1 - 0.25 * push))
		+ Kit.right(fx) * 0.6
		- Vector3.new(0, low or 0.2, 0)
	return CFrame.lookAt(eye, head)
end

-- Contre-plongée : caméra basse devant le personnage, qui le regarde de bas en haut.
function Kit.lowAngle(fx: Fx, distance: number, roll: number?): CFrame
	local torso = Kit.torso(fx)
	local eye = Vector3.new(torso.X, fx.floorY + 0.6, torso.Z) + fx.winner.facing * distance + Kit.right(fx) * 1.2
	return CFrame.lookAt(eye, torso + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, math.rad(roll or 0))
end

-- Plan large depuis l'arrière du gagnant, qui tourne de `turn` radians.
function Kit.wide(fx: Fx, distance: number, height: number, turn: number): CFrame
	local back = -fx.winner.facing
	local offset = (CFrame.Angles(0, turn, 0) * CFrame.new(back * distance)).Position
	return CFrame.lookAt(fx.center + offset + Vector3.new(0, height, 0), fx.center)
end

-- Vue du dessus qui tourne lentement.
function Kit.topDown(fx: Fx, height: number, turn: number): CFrame
	local forward = (CFrame.Angles(0, turn, 0) * CFrame.new(fx.winner.facing)).Position
	return CFrame.lookAt(fx.center + Vector3.new(0, height, 0) - forward * 0.01, fx.center) * CFrame.Angles(0, 0, turn)
end

-- Plan de face, à hauteur d'yeux, sur le personnage.
function Kit.front(fx: Fx, distance: number): CFrame
	local torso = Kit.torso(fx)
	local eye = torso + fx.winner.facing * distance + Vector3.new(0, 0.8, 0) + Kit.right(fx) * 0.8
	return CFrame.lookAt(eye, torso + Vector3.new(0, 0.6, 0))
end

-- Accessoire tenu en main ou porté : soudé à une partie du corps (suit les poses).
function Kit.attach(fx: Fx, part: BasePart, bodyName: string, offset: CFrame): boolean
	local body = Kit.bodyPart(fx, bodyName)
	if body == nil then
		return false
	end
	if (bodyName == "RightHand" or bodyName == "LeftHand") and body.Name ~= bodyName then
		offset = CFrame.new(0, -0.9, 0) * offset -- R6 : la main est au bout du bras
	end
	part.CFrame = body.CFrame * offset
	part.Anchored = false
	part.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = part
	weld.Parent = part
	return true
end

-- Anneau qui s'agrandit et s'efface (onde de choc, onde de tambour).
function Kit.ring(fx: Fx, center: Vector3, radius: number, color: Color3, seconds: number)
	local ring = fx.part(
		Vector3.new(0.08, 1, 1),
		CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		Enum.Material.Neon
	)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.25
	fx.tween(ring, seconds, { Size = Vector3.new(0.08, radius * 2, radius * 2), Transparency = 1 })
end

-- Feu d'artifice : gerbe de particules lumineuses.
function Kit.fireworks(fx: Fx, at: Vector3, color: Color3, amount: number)
	fx.sparks(at, math.ceil(amount / 3), color)
	local emitter = fx.emitter(at, function(e: ParticleEmitter)
		e.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
		e.LightEmission = 1
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
		e.Lifetime = NumberRange.new(0.8, 1.4)
		e.Speed = NumberRange.new(10, 18)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Acceleration = Vector3.new(0, -10, 0)
		e.Drag = 2
	end)
	emitter:Emit(if fx.reduced then math.floor(amount / 2) else amount)
end

-- Aura dorée qui monte autour du personnage : flammes d'animé (texture) + étincelles.
function Kit.aura(fx: Fx, color: Color3): ParticleEmitter
	local flames = fx.flames(Kit.torso(fx) - Vector3.new(0, 1.5, 0), color)
	local body = Kit.bodyPart(fx, "UpperTorso")
	local holder = flames.Parent
	if body and holder and holder:IsA("BasePart") then
		-- les flammes suivent le personnage quand il bouge
		holder.Size = Vector3.new(2.4, 3.5, 1.6)
		Kit.attach(fx, holder, "UpperTorso", CFrame.new(0, -0.6, 0))
	end
	-- étincelles qui montent, sur le même support : éteindre l'aura éteint tout
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Color = ColorSequence.new(color, Color3.fromRGB(255, 120, 20))
	sparkles.LightEmission = 1
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Lifetime = NumberRange.new(0.5, 0.9)
	sparkles.Speed = NumberRange.new(2, 5)
	sparkles.Acceleration = Vector3.new(0, 9, 0)
	sparkles.SpreadAngle = Vector2.new(40, 40)
	sparkles.Rate = if fx.reduced then 25 else 60
	sparkles.Parent = holder
	flames:GetPropertyChangedSignal("Enabled"):Connect(function()
		sparkles.Enabled = flames.Enabled
	end)
	return flames
end

-- Les dominos posés sautillent sur la table (la puissance fait trembler le plateau).
function Kit.hopDominoes(fx: Fx, height: number, seconds: number)
	for _, domino in fx.dominoes() do
		if domino.Parent and domino.Anchored then
			local rest = domino.CFrame
			local up = rest + Vector3.new(0, height * fx.random:NextNumber(0.6, 1.2), 0)
			local tilt = up * CFrame.Angles(fx.random:NextNumber(-0.3, 0.3), 0, fx.random:NextNumber(-0.3, 0.3))
			fx.tween(domino, seconds / 2, { CFrame = tilt }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			task.delay(seconds / 2, function()
				if domino.Parent and domino.Anchored then
					fx.tween(domino, seconds / 2, { CFrame = rest }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				end
			end)
		end
	end
end

export type Power = { stop: () -> () }

-- Transformation façon Saiyan : grande aura de flammes, éclairs autour du corps, cailloux qui lévitent,
-- lumière qui pulse, sol qui tremble, dominos qui sautillent. stop() éteint tout (les cailloux retombent).
function Kit.powerUp(fx: Fx, color: Color3): Power
	local alive = true
	local flames = Kit.aura(fx, color)
	flames.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 1.2) })
	flames.Rate = if fx.reduced then 25 else 70
	flames.Lifetime = NumberRange.new(0.5, 0.8)
	local holder = flames.Parent
	-- traînées de lumière qui montent, étirées (squash)
	local streaks = Instance.new("ParticleEmitter")
	streaks.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	streaks.LightEmission = 1
	streaks.Size = NumberSequence.new(0.35)
	streaks.Squash = NumberSequence.new(-2.5)
	streaks.Lifetime = NumberRange.new(0.3, 0.5)
	streaks.Speed = NumberRange.new(10, 16)
	streaks.SpreadAngle = Vector2.new(15, 15)
	streaks.Rate = if fx.reduced then 15 else 45
	streaks.Parent = holder
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 16
	light.Brightness = 4
	light.Parent = holder

	-- cailloux qui se soulèvent du sol autour de lui
	local rocks: { Part } = {}
	local torso = Kit.torso(fx)
	for index = 1, (if fx.reduced then 6 else 12) do
		local angle = index / 12 * math.pi * 2 + fx.random:NextNumber(-0.2, 0.2)
		local distance = fx.random:NextNumber(1.8, 3.5)
		local base =
			Vector3.new(torso.X + math.cos(angle) * distance, fx.floorY + 0.15, torso.Z + math.sin(angle) * distance)
		local rock = fx.part(
			Vector3.new(1, 1, 1) * fx.random:NextNumber(0.25, 0.6),
			CFrame.new(base) * CFrame.Angles(fx.random:NextNumber(0, 3), fx.random:NextNumber(0, 3), 0),
			Color3.fromRGB(120, 110, 100),
			Enum.Material.Slate
		)
		fx.tween(
			rock,
			fx.random:NextNumber(1.2, 2.0),
			{ CFrame = rock.CFrame * CFrame.Angles(1.5, 1, 0) + Vector3.new(0, fx.random:NextNumber(1.5, 4), 0) },
			Enum.EasingStyle.Sine
		)
		table.insert(rocks, rock)
	end
	Kit.ring(fx, Vector3.new(torso.X, fx.floorY + 0.2, torso.Z), 8, color, 0.8)
	fx.smoke(Vector3.new(torso.X, fx.floorY + 0.3, torso.Z), 10, Color3.fromRGB(170, 150, 120), 2.5)

	-- éclairs électriques autour du corps, qui clignotent
	task.spawn(function()
		local pulse = 0
		while alive and fx.stage.Parent ~= nil do -- s'arrête aussi si la scène est passée
			pulse += 1
			light.Brightness = 3 + (pulse % 2) * 2
			if not fx.reduced then
				local center = Kit.torso(fx)
				local from = center
					+ Vector3.new(
						fx.random:NextNumber(-1.5, 1.5),
						fx.random:NextNumber(-2, 2),
						fx.random:NextNumber(-1.5, 1.5)
					)
				for _ = 1, 3 do
					local to = from
						+ Vector3.new(
							fx.random:NextNumber(-0.9, 0.9),
							fx.random:NextNumber(-0.9, 0.9),
							fx.random:NextNumber(-0.9, 0.9)
						)
					local bolt = fx.part(
						Vector3.new(0.07, 0.07, (to - from).Magnitude),
						CFrame.lookAt((from + to) / 2, to),
						Color3.fromRGB(170, 230, 255),
						Enum.Material.Neon
					)
					task.delay(0.08, function()
						bolt:Destroy()
					end)
					from = to
				end
			end
			if pulse % 4 == 0 then
				Kit.hopDominoes(fx, 0.25, 0.25)
			end
			task.wait(0.11)
		end
	end)
	fx.shake(0.05, 1.5)

	return {
		stop = function()
			if not alive then
				return
			end
			alive = false
			flames.Enabled = false
			streaks.Enabled = false
			light.Enabled = false
			for _, rock in rocks do
				rock.Anchored = false
				rock.CanCollide = false
				rock.AssemblyLinearVelocity =
					Vector3.new(fx.random:NextNumber(-6, 6), fx.random:NextNumber(4, 10), fx.random:NextNumber(-6, 6))
			end
		end,
	}
end

return Kit
