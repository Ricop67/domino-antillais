--!strict
-- Articulations d'un avatar, quel que soit le système de Roblox :
--   - ancien système : Motor6D (on tourne C0 autour du point d'articulation) ;
--   - mise à jour des articulations d'avatar : AnimationConstraint (on règle Transform), avec des
--     contraintes de rotule (BallSocketConstraint) qui retiennent le corps : désactivées sur nos copies.
-- Les angles sont en degrés dans le repère de la pièce parente : x = vers l'avant (voir KeyframeClip).

local JointPose = {}

export type Counts = { motors: number, constraints: number }

function JointPose.isJoint(instance: Instance): boolean
	return instance:IsA("Motor6D") or instance:IsA("AnimationConstraint")
end

-- Position de repos (debout), mémorisée la première fois (avant qu'on assoie l'avatar).
function JointPose.rest(joint: Instance): CFrame
	local saved = joint:GetAttribute("RestPose")
	if typeof(saved) == "CFrame" then
		return saved
	end
	local current = CFrame.new()
	if joint:IsA("Motor6D") then
		current = joint.C0
	elseif joint:IsA("AnimationConstraint") then
		current = joint.Transform
	end
	joint:SetAttribute("RestPose", current)
	return current
end

-- Tourne l'articulation de `angles` (degrés) depuis sa position de repos.
function JointPose.set(joint: Instance, angles: Vector3)
	local rest = JointPose.rest(joint)
	local turn = CFrame.Angles(math.rad(angles.X), math.rad(angles.Y), math.rad(angles.Z))
	if joint:IsA("Motor6D") then
		joint.C0 = CFrame.new(rest.Position) * turn * rest.Rotation
	elseif joint:IsA("AnimationConstraint") then
		joint.Transform = turn * rest
	end
end

-- Point d'articulation dans le monde (ex. l'épaule, d'où part le bras qui pose le domino).
function JointPose.pivot(joint: Instance): Vector3?
	if joint:IsA("Motor6D") then
		local part0 = joint.Part0
		return if part0 then (part0.CFrame * joint.C0).Position else nil
	elseif joint:IsA("AnimationConstraint") then
		local attachment = joint.Attachment0
		return if attachment then attachment.WorldPosition else nil
	end
	return nil
end

-- Prépare une copie d'avatar pour être animée par code : articulations rigides, rotules physiques coupées.
function JointPose.prepare(model: Model): Counts
	local counts: Counts = { motors = 0, constraints = 0 }
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Motor6D") then
			counts.motors += 1
			JointPose.rest(descendant)
		elseif descendant:IsA("AnimationConstraint") then
			counts.constraints += 1
			JointPose.rest(descendant)
			pcall(function()
				(descendant :: any).IsKinematic = true -- suit exactement la pose, sans ressort
			end)
		elseif descendant:IsA("BallSocketConstraint") or descendant:IsA("HingeConstraint") then
			descendant.Enabled = false -- ces rotules retiendraient le corps contre nos poses
		end
	end
	return counts
end

return JointPose
