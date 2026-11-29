--!strict
-- Avatars assis autour de la table 3D : le vrai avatar Roblox de chaque joueur (copie locale de son
-- personnage) ou un avatar de bot (ReplicatedStorage.BotAvatars, fabriqué par le serveur).
-- Copies purement visuelles, sur ce client seulement : rien n'est répliqué, aucune physique.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AvatarActor = require(script.Parent.AvatarActor)
local CameraOrbit = require(script.Parent.CameraOrbit)
local JointPose = require(script.Parent.JointPose)
local TableLayout3D = require(script.Parent.TableLayout3D)

export type SeatInfo = {
	position: TableLayout3D.SeatPosition,
	seat: number, -- siège côté serveur (choix de l'avatar de bot)
	userId: number?, -- nil : bot
}

-- Bras de l'avatar pour poser un domino : HandAnimator3D dessine un bras qui part de l'épaule.
export type ArmRig = {
	shoulder: () -> Vector3, -- position actuelle de l'épaule (suit le corps penché)
	hand: () -> Vector3, -- main au repos (départ du domino des adversaires)
	sleeve: Color3, -- haut du bras
	parts: { upper: BasePart, lower: BasePart, hand: BasePart }?, -- vraies pièces du bras (copiées pour le geste)
	begin: () -> (), -- se penche, cache son vrai bras
	finish: () -> (), -- se redresse, rend son vrai bras
}

export type SeatAvatars = {
	-- à appeler à chaque rendu : ne reconstruit que les places qui changent
	sync: (seats: { SeatInfo }) -> (),
	-- couleur de peau de l'avatar assis à cette place (pour la main qui pose le domino)
	skinColor: (position: TableLayout3D.SeatPosition) -> Color3?,
	-- mon avatar gêne la vue de départ : il n'apparaît que quand on tourne la caméra
	setMineVisible: (visible: boolean) -> (),
	-- bras de l'avatar assis à cette place (nil s'il n'y a pas d'avatar R15 prêt)
	armRig: (position: TableLayout3D.SeatPosition) -> ArmRig?,
	-- tête et buste de l'avatar (gros plan de la cinématique du coup final)
	focus: (position: TableLayout3D.SeatPosition) -> (Vector3?, Vector3?),
	-- force l'affichage de mon avatar (cinématique), quelle que soit la caméra
	forceMineVisible: (forced: boolean) -> (),
	-- l'avatar assis à cette place, prêt à jouer un coup final (nil : pas d'avatar R15)
	actor: (position: TableLayout3D.SeatPosition) -> AvatarActor.Actor?,
	-- où regarde le joueur assis à cette place (degrés : yaw vers sa gauche, pitch vers le haut)
	setLook: (position: TableLayout3D.SeatPosition, yaw: number, pitch: number) -> (),
	-- à chaque image, hors coup final : la tête suit le regard en douceur
	step: (deltaTime: number) -> (),
	destroy: () -> (),
}

type Entry = {
	key: string,
	model: Model,
	neck: Instance?, -- articulation du cou (R15 : dans la tête ; R6 : dans le torse)
	stool: Part,
	skin: Color3?,
	fallback: boolean, -- avatar de bot en attendant le personnage du joueur
}

local SeatAvatars = {}

local STOOL_COLOR = Color3.fromRGB(96, 60, 36)
local HIP_DEGREES = 90
local KNEE_DEGREES = -90
local SHOULDER_DEGREES = 55
local ELBOW_DEGREES = 35
local LEAN_DEGREES = 28 -- se penche vers la table pour poser
local LEAN_SECONDS = 0.25
local ARM_PARTS = { "RightUpperArm", "RightLowerArm", "RightHand" }

-- Tourne une articulation vers l'avant autour de l'axe X de la pièce parente (R15 et R6).
-- (Motor6D ou AnimationConstraint : voir JointPose ; la position debout est mémorisée pour les coups finals)
local function bend(joint: Instance?, degrees: number)
	if joint and JointPose.isJoint(joint) then
		JointPose.set(joint, Vector3.new(degrees, 0, 0))
	end
end

local function jointIn(model: Model, partName: string, jointName: string): Instance?
	local part = model:FindFirstChild(partName)
	return if part then part:FindFirstChild(jointName) else nil
end

local function sitPose(model: Model)
	for _, side in { "Left", "Right" } do
		-- R15 : l'articulation est dans la pièce enfant
		bend(jointIn(model, `{side}UpperLeg`, `{side}Hip`), HIP_DEGREES)
		bend(jointIn(model, `{side}LowerLeg`, `{side}Knee`), KNEE_DEGREES)
		bend(jointIn(model, `{side}UpperArm`, `{side}Shoulder`), SHOULDER_DEGREES)
		bend(jointIn(model, `{side}LowerArm`, `{side}Elbow`), ELBOW_DEGREES)
		-- R6 : dans le torse
		bend(jointIn(model, "Torso", `{side} Hip`), HIP_DEGREES)
		bend(jointIn(model, "Torso", `{side} Shoulder`), SHOULDER_DEGREES + ELBOW_DEGREES)
	end
end

-- Copie inerte : sans scripts, sans collisions, sans nom au-dessus de la tête.
local function prepare(source: Model): Model?
	local wasArchivable = source.Archivable
	source.Archivable = true
	local ok, copy = pcall(function(): Model
		return source:Clone()
	end)
	source.Archivable = wasArchivable
	if not ok or copy == nil then
		return nil
	end
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	local root = copy:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or not root:IsA("BasePart") then
		copy:Destroy()
		return nil
	end
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("BaseScript") or descendant:IsA("ForceField") or descendant:IsA("Sound") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Massless = true
		end
	end
	-- articulations prêtes à être animées par code (anciennes Motor6D ou nouvelles AnimationConstraint)
	local counts = JointPose.prepare(copy)
	if RunService:IsStudio() then
		print(`[Avatars] {source.Name} : {counts.motors} Motor6D, {counts.constraints} AnimationConstraint`)
	end
	if counts.constraints > 0 then
		-- nouvelles articulations : l'animateur de Roblox réécrirait leur Transform à chaque image
		for _, descendant in copy:GetDescendants() do
			if descendant:IsA("Animator") then
				descendant:Destroy()
			end
		end
	end
	if counts.motors + counts.constraints == 0 then
		warn(`[Avatars] {source.Name} : aucune articulation trouvée, l'avatar ne pourra pas bouger`)
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.EvaluateStateMachine = false
	humanoid.PlatformStand = true
	root.Anchored = true
	root.Transparency = 1
	copy.PrimaryPart = root
	return copy
end

-- Boîte englobante verticale d'une pièce tournée (bas et haut, en Y monde).
local function verticalExtent(part: BasePart): (number, number)
	local cframe, half = part.CFrame, part.Size / 2
	local reach = math.abs(cframe.RightVector.Y) * half.X
		+ math.abs(cframe.UpVector.Y) * half.Y
		+ math.abs(cframe.LookVector.Y) * half.Z
	return cframe.Position.Y - reach, cframe.Position.Y + reach
end

local function skinOf(model: Model): Color3?
	for _, name in { "RightHand", "RightLowerArm", "Right Arm", "Head" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part.Color
		end
	end
	return nil
end

local function neckOf(model: Model): Instance?
	local joint = jointIn(model, "Head", "Neck") or jointIn(model, "Torso", "Neck")
	return if joint and JointPose.isJoint(joint) then joint else nil
end

-- regard d'une place : cible reçue, angle actuel du cou, modèle sur lequel il est appliqué
type Look = { yaw: number, pitch: number, currentYaw: number, currentPitch: number, applied: Model? }

local function botSource(seat: number): Model?
	local folder = ReplicatedStorage:FindFirstChild("BotAvatars")
	if folder == nil then
		return nil
	end
	local models = folder:GetChildren()
	if #models == 0 then
		return nil
	end
	table.sort(models, function(a, b)
		return a.Name < b.Name
	end)
	local chosen = models[(seat - 1) % #models + 1]
	return if chosen:IsA("Model") then chosen else nil
end

local function playerSource(userId: number): Model?
	local player = Players:GetPlayerByUserId(userId)
	local character = if player then player.Character else nil
	if character and character:FindFirstChildOfClass("Humanoid") and character:FindFirstChild("HumanoidRootPart") then
		return character
	end
	return nil
end

-- at(x, y, z) : CFrame dans le repère de la table (Board3D) ; floorY : dessus du sol, même repère.
function SeatAvatars.new(parent: Instance, at: (x: number, y: number, z: number) -> CFrame, floorY: number): SeatAvatars
	local folder = Instance.new("Folder")
	folder.Name = "Avatars"
	folder.Parent = parent
	local entries: { [TableLayout3D.SeatPosition]: Entry } = {}
	local looks: { [TableLayout3D.SeatPosition]: Look } = {}
	local mineVisible = false
	local alive = true

	local function remove(position: TableLayout3D.SeatPosition)
		local entry = entries[position]
		if entry then
			entry.model:Destroy()
			entry.stool:Destroy()
			entries[position] = nil
		end
	end

	-- Pose l'avatar à sa place, pieds au sol, puis glisse le tabouret sous lui.
	local function seat(position: TableLayout3D.SeatPosition, model: Model, stool: Part)
		local pose = TableLayout3D.seatPose(position)
		local root = model.PrimaryPart :: BasePart
		local base = at(pose.x, 0, pose.z) * CFrame.Angles(0, pose.yaw, 0)
		model:PivotTo(base)
		-- les articulations se recalculent au pas de simulation suivant
		RunService.Heartbeat:Wait()
		if not alive or model.Parent == nil then
			return
		end
		local origin = at(0, 0, 0).Position.Y
		local lowest, thighBottom = math.huge, math.huge
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and part ~= root then
				local bottom = verticalExtent(part)
				lowest = math.min(lowest, bottom)
				if string.find(part.Name, "UpperLeg") or string.find(part.Name, " Leg") then
					thighBottom = math.min(thighBottom, bottom)
				end
			end
		end
		if lowest == math.huge then
			return
		end
		local shift = (origin + floorY) - lowest
		model:PivotTo(base + Vector3.new(0, shift, 0))
		local seatTop = (if thighBottom == math.huge then lowest + 1.6 else thighBottom + shift) - origin
		local height = math.max(seatTop - floorY, 0.4)
		stool.Size = Vector3.new(TableLayout3D.SEATS.stoolSize, height, TableLayout3D.SEATS.stoolSize)
		stool.CFrame = at(pose.x, floorY + height / 2, pose.z) * CFrame.Angles(0, pose.yaw, 0)
		stool.Transparency = 0
	end

	local function build(info: SeatInfo)
		local userId = info.userId
		local source = if userId then playerSource(userId) else nil
		local fallback = source == nil
		if source == nil then
			source = botSource(info.seat)
		end
		local key = if userId then `player:{userId}` else `bot:{info.seat}`
		if source == nil then
			return -- avatars des bots pas encore prêts : réessayé au prochain rendu
		end
		local model = prepare(source)
		if model == nil then
			return
		end
		local stool = Instance.new("Part")
		stool.Name = "Stool"
		stool.Anchored = true
		stool.CanCollide = false
		stool.CanQuery = false
		stool.CanTouch = false
		stool.Material = Enum.Material.Wood
		stool.Color = STOOL_COLOR
		stool.Transparency = 1 -- montré une fois l'avatar posé
		stool.Parent = folder
		sitPose(model)
		model.Parent = folder -- dans le monde le temps de le poser (articulations calculées)
		local entry: Entry = {
			key = key,
			model = model,
			neck = neckOf(model),
			stool = stool,
			skin = skinOf(model),
			fallback = fallback and userId ~= nil,
		}
		entries[info.position] = entry
		task.spawn(function()
			seat(info.position, model, stool)
			if info.position == "bottom" and entries.bottom == entry then
				-- le mien : caché tant que la caméra est derrière moi
				model.Parent = if mineVisible then folder else nil
				stool.Transparency = if mineVisible then 0 else 1
			end
		end)
	end

	local avatars = {} :: SeatAvatars

	function avatars.sync(seats: { SeatInfo })
		local wanted: { [TableLayout3D.SeatPosition]: SeatInfo } = {}
		for _, info in seats do
			wanted[info.position] = info
		end
		for position, entry in entries do
			local info = wanted[position]
			local key = if info == nil then nil elseif info.userId then `player:{info.userId}` else `bot:{info.seat}`
			-- personnage du joueur enfin chargé : on remplace l'avatar provisoire
			local upgrade = entry.fallback and info ~= nil and info.userId ~= nil and playerSource(info.userId) ~= nil
			if key ~= entry.key or upgrade then
				if key ~= entry.key then
					looks[position] = nil -- quelqu'un d'autre s'assoit : il regarde la table
				end
				remove(position)
			end
		end
		for position, info in wanted do
			if entries[position] == nil then
				build(info)
			end
		end
	end

	function avatars.skinColor(position: TableLayout3D.SeatPosition): Color3?
		local entry = entries[position]
		return if entry then entry.skin else nil
	end

	function avatars.setMineVisible(visible: boolean)
		if visible == mineVisible then
			return
		end
		mineVisible = visible
		local entry = entries.bottom
		if entry then
			entry.model.Parent = if visible then folder else nil
			entry.stool.Transparency = if visible then 0 else 1
		end
	end

	function avatars.armRig(position: TableLayout3D.SeatPosition): ArmRig?
		local entry = entries[position]
		if entry == nil then
			return nil
		end
		local model = entry.model
		local upperTorso = model:FindFirstChild("UpperTorso")
		local upperArm = model:FindFirstChild("RightUpperArm")
		local handPart = model:FindFirstChild("RightHand")
		local lowerArm = model:FindFirstChild("RightLowerArm")
		local shoulderJoint = if upperArm then upperArm:FindFirstChild("RightShoulder") else nil
		local waist = if upperTorso then upperTorso:FindFirstChild("Waist") else nil
		if
			upperTorso == nil
			or not upperTorso:IsA("BasePart")
			or upperArm == nil
			or not upperArm:IsA("BasePart")
			or handPart == nil
			or not handPart:IsA("BasePart")
			or shoulderJoint == nil
			or not JointPose.isJoint(shoulderJoint)
		then
			return nil -- avatar R6 ou incomplet : la main seule fera l'affaire
		end
		local torso: BasePart = upperTorso
		local hand: BasePart = handPart
		local joint: Instance = shoulderJoint
		local waistJoint: Instance? = if waist and JointPose.isJoint(waist) then waist else nil
		local lean = Instance.new("NumberValue")
		local leanConnection: RBXScriptConnection? = nil
		local saved: { [BasePart]: number } = {}

		local function leanTo(target: number)
			local current = waistJoint
			if current == nil then
				return
			end
			if leanConnection == nil then
				leanConnection = lean.Changed:Connect(function(value: number)
					JointPose.set(current, Vector3.new(value, 0, 0))
				end)
			end
			TweenService:Create(lean, TweenInfo.new(LEAN_SECONDS, Enum.EasingStyle.Quad), { Value = target }):Play()
		end

		return {
			shoulder = function(): Vector3
				return JointPose.pivot(joint) or torso.Position
			end,
			hand = function(): Vector3
				return hand.Position
			end,
			sleeve = upperArm.Color,
			parts = if lowerArm and lowerArm:IsA("BasePart")
				then { upper = upperArm, lower = lowerArm, hand = hand }
				else nil,
			begin = function()
				for _, name in ARM_PARTS do
					local part = model:FindFirstChild(name)
					if part and part:IsA("BasePart") and saved[part] == nil then
						saved[part] = part.Transparency
						part.Transparency = 1
					end
				end
				leanTo(-LEAN_DEGREES)
			end,
			finish = function()
				for part, transparency in saved do
					part.Transparency = transparency
				end
				table.clear(saved)
				leanTo(0)
			end,
		}
	end

	function avatars.focus(position: TableLayout3D.SeatPosition): (Vector3?, Vector3?)
		local entry = entries[position]
		if entry == nil then
			return nil, nil
		end
		local head = entry.model:FindFirstChild("Head")
		local torso = entry.model:FindFirstChild("UpperTorso") or entry.model:FindFirstChild("Torso")
		return if head and head:IsA("BasePart") then head.Position else nil,
			if torso and torso:IsA("BasePart") then torso.Position else nil
	end

	local forced = false
	function avatars.forceMineVisible(value: boolean)
		forced = value
		local entry = entries.bottom
		if entry then
			local visible = forced or mineVisible
			entry.model.Parent = if visible then folder else nil
			entry.stool.Transparency = if visible then 0 else 1
		end
	end

	function avatars.actor(position: TableLayout3D.SeatPosition): AvatarActor.Actor?
		local entry = entries[position]
		if entry == nil or entry.model.Parent == nil then
			return nil
		end
		-- le coup final va bouger le cou : on le réappliquera ensuite
		for _, look in looks do
			look.applied = nil
		end
		return AvatarActor.new(entry.model, at(0, floorY, 0).Position.Y)
	end

	function avatars.setLook(position: TableLayout3D.SeatPosition, yaw: number, pitch: number)
		local neckYaw, neckPitch = CameraOrbit.neck(yaw, pitch)
		local look = looks[position]
		if look == nil then
			local restYaw, restPitch = CameraOrbit.neck(0, 0)
			looks[position] =
				{ yaw = neckYaw, pitch = neckPitch, currentYaw = restYaw, currentPitch = restPitch, applied = nil }
		else
			look.yaw, look.pitch = neckYaw, neckPitch
		end
	end

	function avatars.step(deltaTime: number)
		for position, look in looks do
			local entry = entries[position]
			local neck = if entry then entry.neck else nil
			if entry == nil or neck == nil then
				continue
			end
			local yaw = CameraOrbit.approach(look.currentYaw, look.yaw, deltaTime)
			local pitch = CameraOrbit.approach(look.currentPitch, look.pitch, deltaTime)
			if yaw ~= look.currentYaw or pitch ~= look.currentPitch or look.applied ~= entry.model then
				look.currentYaw, look.currentPitch, look.applied = yaw, pitch, entry.model
				JointPose.set(neck, Vector3.new(pitch, yaw, 0))
			end
		end
	end

	function avatars.destroy()
		alive = false
		for position in entries do
			remove(position)
		end
		folder:Destroy()
	end

	return avatars
end

return SeatAvatars
