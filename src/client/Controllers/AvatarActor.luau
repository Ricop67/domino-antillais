--!strict
-- L'avatar du gagnant devient un acteur pour son coup final : il se lève, se déplace, prend des poses
-- (bras levés, accroupi, coup de pied…), puis se rassoit. Animation par code (articulations R15 ou R6), en
-- attendant de vraies animations publiées (FinisherCatalog.animationId). Copie locale : rien n'est répliqué.

local TweenService = game:GetService("TweenService")

local JointPose = require(script.Parent.JointPose)
local KeyframeClip = require(script.Parent.KeyframeClip)

-- Angles en degrés par articulation, comptés depuis la position debout :
-- X positif = vers l'avant (bras ou jambe qui monte devant), Y = rotation, Z = vers l'extérieur.
export type Pose = { [string]: Vector3 }

export type Actor = {
	model: Model,
	seated: CFrame, -- position assise d'origine (pivot du modèle)
	standingHeight: number, -- hauteur du pivot quand il est debout, au-dessus du sol (monde)
	pose: (pose: Pose, seconds: number, style: Enum.EasingStyle?) -> (),
	moveTo: (pivot: CFrame, seconds: number, style: Enum.EasingStyle?, direction: Enum.EasingDirection?) -> (),
	pivot: () -> CFrame,
	-- applique une animation par images clés à l'instant `time` (secondes) ; `base` : position de la racine
	-- (le décalage de racine du clip s'y ajoute : balancement, accroupi). Appelé à chaque image.
	applyClip: (clip: KeyframeClip.Compiled, time: number, base: CFrame) -> (),
	-- joue une vraie animation publiée (identifiant) ; nil si impossible. Arrête la précédente.
	play: (animationId: string, speed: number?, fade: number?) -> AnimationTrack?,
	restore: () -> (), -- rassis à sa place, pose assise
	destroy: () -> (),
}

local AvatarActor = {}

local function v(x: number, y: number?, z: number?): Vector3
	return Vector3.new(x, y or 0, z or 0)
end

-- Poses communes à tous les coups finals.
AvatarActor.POSES = table.freeze({
	stand = {} :: Pose,
	sit = {
		LeftHip = v(90),
		RightHip = v(90),
		LeftKnee = v(-90),
		RightKnee = v(-90),
		LeftShoulder = v(55),
		RightShoulder = v(55),
		LeftElbow = v(35),
		RightElbow = v(35),
	} :: Pose,
	armsUp = { LeftShoulder = v(170), RightShoulder = v(170), Waist = v(8) } :: Pose,
	rightArmUp = { RightShoulder = v(175), LeftShoulder = v(30, 0, -20), Waist = v(6) } :: Pose,
	slamDown = { RightShoulder = v(70), LeftShoulder = v(40, 0, -30), Waist = v(-30), Neck = v(-10) } :: Pose,
	bothSlam = { LeftShoulder = v(75), RightShoulder = v(75), Waist = v(-35), Neck = v(-10) } :: Pose,
	crouch = {
		LeftHip = v(95),
		RightHip = v(70),
		LeftKnee = v(-120),
		RightKnee = v(-110),
		Waist = v(-25),
		RightShoulder = v(50),
		RightElbow = v(10),
		LeftShoulder = v(-20, 0, -25),
		Neck = v(15),
	} :: Pose,
	runA = {
		LeftHip = v(45),
		LeftKnee = v(-30),
		RightHip = v(-30),
		RightKnee = v(-50),
		LeftShoulder = v(-40),
		RightShoulder = v(45),
		Waist = v(-12),
	} :: Pose,
	runB = {
		LeftHip = v(-30),
		LeftKnee = v(-50),
		RightHip = v(45),
		RightKnee = v(-30),
		LeftShoulder = v(45),
		RightShoulder = v(-40),
		Waist = v(-12),
	} :: Pose,
	jump = {
		LeftHip = v(40),
		LeftKnee = v(-70),
		RightHip = v(20),
		RightKnee = v(-40),
		RightShoulder = v(175),
		LeftShoulder = v(60, 0, -30),
	} :: Pose,
	kickWindup = { RightHip = v(-50), RightKnee = v(-70), LeftShoulder = v(40), RightShoulder = v(-30), Waist = v(10) } :: Pose,
	kick = { RightHip = v(100), RightKnee = v(0), LeftShoulder = v(-30), RightShoulder = v(30), Waist = v(-10) } :: Pose,
	lookFar = { RightShoulder = v(150, 0, -20), RightElbow = v(110), Neck = v(5) } :: Pose,
	wink = { RightShoulder = v(110, 0, -15), RightElbow = v(130), Neck = v(-5, 10) } :: Pose,
	heavyLift = { LeftShoulder = v(175), RightShoulder = v(175), LeftElbow = v(15), RightElbow = v(15), Waist = v(10) } :: Pose,
	drumReady = { LeftShoulder = v(55), RightShoulder = v(55), LeftElbow = v(40), RightElbow = v(40), Waist = v(-15) } :: Pose,
	drumLeft = { LeftShoulder = v(85), RightShoulder = v(45), LeftElbow = v(10), RightElbow = v(50), Waist = v(-20) } :: Pose,
	drumRight = { LeftShoulder = v(45), RightShoulder = v(85), LeftElbow = v(50), RightElbow = v(10), Waist = v(-20) } :: Pose,
	twistBack = { Waist = v(0, -55), RightShoulder = v(90, 0, 40), RightElbow = v(20), LeftShoulder = v(40) } :: Pose,
	throwFollow = { Waist = v(-10, 35), RightShoulder = v(100, 0, -20), LeftShoulder = v(-20) } :: Pose,
	pullRope = { LeftShoulder = v(40), RightShoulder = v(20), LeftElbow = v(90), RightElbow = v(100), Waist = v(15) } :: Pose,
	armsWide = { LeftShoulder = v(0, 0, -95), RightShoulder = v(0, 0, 95), Neck = v(10) } :: Pose,
	fistHeart = { RightShoulder = v(60, 0, -25), RightElbow = v(115), Neck = v(-5) } :: Pose,
	command = { RightShoulder = v(120, 0, 25), LeftShoulder = v(60), LeftElbow = v(70), Waist = v(15) } :: Pose,
	leanBack = { Waist = v(25), LeftShoulder = v(60), RightShoulder = v(60), LeftElbow = v(80), RightElbow = v(80) } :: Pose,
})

-- Les poses sont écrites en noms R15 ; un avatar R6 a d'autres articulations (bras et jambes d'un bloc).
local R6_JOINTS: { [string]: string } = {
	RightShoulder = "Right Shoulder",
	LeftShoulder = "Left Shoulder",
	RightHip = "Right Hip",
	LeftHip = "Left Hip",
	Waist = "RootJoint",
	Neck = "Neck",
}
-- coude et genou R6 : reportés en partie sur l'épaule ou la hanche (bras et jambes sans articulation)
local R6_FOLD: { [string]: { joint: string, share: number } } = {
	RightElbow = { joint = "Right Shoulder", share = 0.5 },
	LeftElbow = { joint = "Left Shoulder", share = 0.5 },
	RightKnee = { joint = "Right Hip", share = 0.3 },
	LeftKnee = { joint = "Left Hip", share = 0.3 },
}

-- floorY : hauteur du sol dans le monde (debout, les pieds y touchent). R15 et R6.
function AvatarActor.new(model: Model, floorY: number): Actor?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model.PrimaryPart
	local isR6 = model:FindFirstChild("UpperTorso") == nil and model:FindFirstChild("Torso") ~= nil
	if humanoid == nil or root == nil or (model:FindFirstChild("UpperTorso") == nil and not isR6) then
		return nil -- avatar incomplet : pas d'acteur
	end
	-- articulations : anciennes Motor6D ou nouvelles AnimationConstraint (mise à jour des articulations)
	local joints: { [string]: Instance } = {}
	local current: { [string]: Vector3 } = {}
	for _, descendant in model:GetDescendants() do
		if JointPose.isJoint(descendant) and joints[descendant.Name] == nil then
			joints[descendant.Name] = descendant
			JointPose.rest(descendant)
			current[descendant.Name] = Vector3.zero
		end
	end
	if next(joints) == nil then
		warn(`[AvatarActor] {model.Name} : aucune articulation, il ne pourra pas bouger`)
		return nil
	end

	-- pose en noms R15 -> angles par articulation réelle de cet avatar (R15 ou R6)
	local function resolve(target: Pose): { [string]: Vector3 }
		local goal: { [string]: Vector3 } = {}
		for name, angles in target do
			if joints[name] then
				goal[name] = (goal[name] or Vector3.zero) + angles
			elseif R6_JOINTS[name] and joints[R6_JOINTS[name]] then
				local real = R6_JOINTS[name]
				goal[real] = (goal[real] or Vector3.zero) + angles
			elseif R6_FOLD[name] and joints[R6_FOLD[name].joint] then
				local fold = R6_FOLD[name]
				goal[fold.joint] = (goal[fold.joint] or Vector3.zero) + Vector3.new(angles.X * fold.share, 0, 0)
			end
		end
		for name in joints do
			goal[name] = goal[name] or Vector3.zero
		end
		return goal
	end

	-- angles actuels : on part de la pose assise (appliquée par SeatAvatars)
	for name, angles in resolve(AvatarActor.POSES.sit) do
		current[name] = angles
	end

	local function apply(name: string, angles: Vector3)
		local joint = joints[name]
		if joint then
			JointPose.set(joint, angles)
			current[name] = angles
		end
	end

	local seated = model:GetPivot()
	local tweens: { Tween } = {}
	local values: { Instance } = {}
	local alive = true

	local actor = {
		model = model,
		seated = seated,
		-- R6 : jambes de 2 studs sous un torse de 2 (hauteur de hanche 0 chez Roblox)
		standingHeight = if isR6 or humanoid.HipHeight <= 0
			then floorY + 3
			else floorY + humanoid.HipHeight + root.Size.Y / 2,
	} :: Actor

	local poseTween: Tween? = nil
	local moveTween: Tween? = nil

	function actor.pose(target: Pose, seconds: number, style: Enum.EasingStyle?)
		-- une nouvelle pose interrompt la précédente (sinon les deux se battent et l'avatar reste figé)
		local previous = poseTween
		if previous then
			previous:Cancel()
			poseTween = nil
		end
		local from = table.clone(current)
		local goal = resolve(target)
		if seconds <= 0 then
			for name, angles in goal do
				apply(name, angles)
			end
			return
		end
		local alpha = Instance.new("NumberValue")
		table.insert(values, alpha)
		alpha.Changed:Connect(function(value: number)
			if not alive then
				return
			end
			for name, angles in goal do
				apply(name, (from[name] or Vector3.zero):Lerp(angles, value))
			end
		end)
		local tween = TweenService:Create(alpha, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad), { Value = 1 })
		table.insert(tweens, tween)
		poseTween = tween
		tween:Play()
	end

	function actor.moveTo(pivot: CFrame, seconds: number, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
		local previous = moveTween
		if previous then
			previous:Cancel()
			moveTween = nil
		end
		if seconds <= 0 then
			model:PivotTo(pivot)
			return
		end
		local value = Instance.new("CFrameValue")
		value.Value = model:GetPivot()
		table.insert(values, value)
		value.Changed:Connect(function(cframe: CFrame)
			if alive then
				model:PivotTo(cframe)
			end
		end)
		local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
		local tween = TweenService:Create(value, info, { Value = pivot })
		table.insert(tweens, tween)
		moveTween = tween
		tween:Play()
	end

	function actor.pivot(): CFrame
		return model:GetPivot()
	end

	function actor.applyClip(clip: KeyframeClip.Compiled, time: number, base: CFrame)
		-- les transitions par code s'effacent devant le clip
		local pose = poseTween
		if pose then
			pose:Cancel()
			poseTween = nil
		end
		local move = moveTween
		if move then
			move:Cancel()
			moveTween = nil
		end
		local sample = KeyframeClip.sample(clip, time)
		local target: Pose = {}
		for joint, angles in sample.pose do
			target[joint] = Vector3.new(angles[1], angles[2], angles[3])
		end
		for name, angles in resolve(target) do
			apply(name, angles)
		end
		local offset = sample.root
		model:PivotTo(base * CFrame.new(offset[1], offset[2], offset[3]))
	end

	local currentTrack: AnimationTrack? = nil
	function actor.play(animationId: string, speed: number?, fade: number?): AnimationTrack?
		local id = if string.match(animationId, "^%d+$") then `rbxassetid://{animationId}` else animationId
		if not string.match(id, "^rbxassetid://%d+$") then
			return nil
		end
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator == nil then
			local created = Instance.new("Animator")
			created.Parent = humanoid
			animator = created
		end
		local previous = currentTrack
		if previous then
			previous:Stop(fade or 0.15)
		end
		-- l'animation se joue depuis la position debout (les poses par code sont remises à zéro)
		for name in joints do
			apply(name, Vector3.zero)
		end
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		local ok, track = pcall(function(): AnimationTrack
			return (animator :: Animator):LoadAnimation(animation)
		end)
		if not ok then
			warn(`[AvatarActor] animation {id} : {track}`)
			return nil
		end
		track.Looped = false
		track:Play(fade or 0.15, 1, speed or 1)
		currentTrack = track
		return track
	end

	function actor.restore()
		local track = currentTrack
		currentTrack = nil
		if track then
			track:Stop(0)
		end
		for _, tween in tweens do
			tween:Cancel()
		end
		table.clear(tweens)
		for _, value in values do
			value:Destroy()
		end
		table.clear(values)
		for name, angles in resolve(AvatarActor.POSES.sit) do
			apply(name, angles)
		end
		model:PivotTo(seated)
	end

	function actor.destroy()
		actor.restore()
		alive = false
	end

	return actor
end

return AvatarActor
