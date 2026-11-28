--!strict
-- Main 3D qui pose et claque un domino : elle l'amène au-dessus de sa place, prend de l'élan,
-- frappe (plus vite et plus haut quand la force est grande), puis se retire en s'effaçant.
-- Avec un avatar : copies de SON vrai bras et de SA vraie main (étirés depuis l'épaule).
-- Sans avatar : main dessinée par code. Bijou en or au poignet. Effet visuel seul, côté client.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local EffectsConfig = require(script.Parent.EffectsConfig)
local JewelCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JewelCatalog"))

export type PlaceParams = {
	parent: Instance,
	body: Part, -- le domino (ancré)
	from: Vector3, -- départ (main du joueur ou bord de l'adversaire)
	rest: CFrame, -- place finale du domino
	power: number, -- force de frappe, 0 à 1
	color: Color3, -- couleur de peau
	unit: number, -- petit côté du domino (taille de la main en proportion)
	jewel: JewelCatalog.Jewel?, -- bijou en or au poignet (nil : aucun)
	onImpact: () -> (), -- contact avec la table : son, secousse, tremblement
	timeScale: number?, -- > 1 : ralenti (coup final), 1 par défaut
	-- bras de l'avatar assis (SeatAvatars.armRig) : le bras part de son épaule et s'allonge jusqu'à la main.
	-- nil : avant-bras court, sans corps (pas d'avatar à cette place)
	arm: ArmRig?,
}

export type ArmRig = {
	shoulder: () -> Vector3,
	sleeve: Color3,
	-- vraies pièces du bras de l'avatar, copiées pour le geste (nil : bras dessiné)
	parts: { upper: BasePart, lower: BasePart, hand: BasePart }?,
	begin: () -> (),
	finish: () -> (),
}

local HandAnimator3D = {}

local WITHDRAW_SECONDS = 0.3
local ELBOW_LIFT = 0.35 -- le coude remonte un peu : le bras forme un arc (× longueur)
local LINKS_PER_ROW = 9 -- peu de pièces : téléphones d'entrée de gamme
local BEADS_PER_ROW = 11
local ARM_RADIUS = 0.25 -- rayon de l'avant-bras (× scale)
local WRIST_Z = 0.72 -- poignet, en arrière de la paume (× scale)
local ROW_SPACING = 0.13
local DOMINO_DOT = Color3.fromRGB(40, 28, 10)

local function newPiece(parent: Instance, size: Vector3, cframe: CFrame, color: Color3, anchored: boolean): Part
	local piece = Instance.new("Part")
	piece.Anchored = anchored
	piece.CanCollide = false
	piece.CanQuery = false
	piece.CanTouch = false
	piece.Massless = true
	piece.CastShadow = true
	piece.Material = Enum.Material.SmoothPlastic
	piece.Color = color
	piece.Size = size
	piece.CFrame = cframe
	piece.TopSurface = Enum.SurfaceType.Smooth
	piece.BottomSurface = Enum.SurfaceType.Smooth
	piece.Parent = parent
	return piece
end

local function weld(root: Part, piece: Part)
	local constraint = Instance.new("WeldConstraint")
	constraint.Part0 = root
	constraint.Part1 = piece
	constraint.Parent = piece
end

local function jewelPiece(
	parent: Instance,
	palm: Part,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	shape: Enum.PartType?
): Part
	local piece = newPiece(parent, size, cframe, color, false)
	if shape then
		piece.Shape = shape
	end
	piece.Name = "Jewel"
	piece.Material = Enum.Material.Metal
	piece.Reflectance = 0.15
	piece.CastShadow = false
	weld(palm, piece)
	return piece
end

-- Bijou autour de l'avant-bras (axe local Z de la paume), juste derrière la paume.
local function buildJewel(
	parent: Instance,
	palm: Part,
	jewel: JewelCatalog.Jewel,
	scale: number,
	armRadius: number?,
	wristOffset: number?,
	wristHeight: number?
)
	local rgb = jewel.color
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	-- base : au poignet ; les rangs partent de là vers le coude
	local base = palm.CFrame
		* CFrame.new(0, wristHeight or 0.04 * scale, (wristOffset or WRIST_Z * scale) - WRIST_Z * scale)
	local radius = (armRadius or ARM_RADIUS * scale) + 0.025 * scale
	for row = 1, jewel.rows do
		local wrist = base * CFrame.new(0, 0, (WRIST_Z + (row - 1) * ROW_SPACING) * scale)
		if jewel.style == "bangle" then
			-- jonc : cylindre à peine plus large que le bras, même axe
			jewelPiece(
				parent,
				palm,
				Vector3.new(0.08 * scale, radius * 2.15, radius * 2.15),
				wrist * CFrame.Angles(0, math.rad(90), 0),
				color,
				Enum.PartType.Cylinder
			)
		elseif jewel.style == "beads" then
			for index = 1, BEADS_PER_ROW do
				local angle = index / BEADS_PER_ROW * math.pi * 2
				jewelPiece(
					parent,
					palm,
					Vector3.one * 0.11 * scale,
					wrist * CFrame.Angles(0, 0, angle) * CFrame.new(radius + 0.02 * scale, 0, 0),
					color,
					Enum.PartType.Ball
				)
			end
		else
			-- maillons alternés à plat / debout, comme une maille forçat
			for index = 1, LINKS_PER_ROW do
				local angle = index / LINKS_PER_ROW * math.pi * 2
				local flat = index % 2 == 0
				local size = if flat then Vector3.new(0.05, 0.2, 0.11) * scale else Vector3.new(0.09, 0.2, 0.05) * scale
				jewelPiece(parent, palm, size, wrist * CFrame.Angles(0, 0, angle) * CFrame.new(radius, 0, 0), color)
			end
		end
	end
	if jewel.charm then
		-- petit domino en or sur le côté extérieur du poignet, bien visible
		local charm = base
			* CFrame.new(0, 0, WRIST_Z * scale)
			* CFrame.Angles(0, 0, math.rad(-25))
			* CFrame.new(radius + 0.09 * scale, 0, 0)
		jewelPiece(parent, palm, Vector3.new(0.05, 0.13, 0.24) * scale, charm, color)
		for _, z in { -0.055, 0.055 } do
			local dot = newPiece(
				parent,
				Vector3.new(0.02, 0.04, 0.04) * scale,
				charm * CFrame.new(0.03 * scale, 0, z * scale),
				DOMINO_DOT,
				false
			)
			dot.CastShadow = false
			weld(palm, dot)
		end
	end
end

-- Lance l'animation ; renvoie une fonction qui l'arrête net (domino posé à sa place, main retirée).
function HandAnimator3D.place(params: PlaceParams): () -> ()
	local slam = EffectsConfig.slam(params.power)
	local body = params.body
	local scale = math.clamp(params.unit * 1.5, 0.45, 1.1)

	-- la main avance du point de départ vers la place, doigts devant
	local flat = (params.rest.Position - params.from) * Vector3.new(1, 0, 1)
	local direction = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
	local palmHeight = 0.28 * scale
	local palmLift = body.Size.Y / 2 + palmHeight / 2 + 0.01

	local function handAt(tileCFrame: CFrame): CFrame
		local position = tileCFrame.Position + Vector3.new(0, palmLift, 0)
		return CFrame.lookAt(position, position + direction)
	end

	local model = Instance.new("Model")
	model.Name = "Hand"
	local startTile = CFrame.new(params.from)
	body.CFrame = startTile
	local palmCFrame = handAt(startTile)
	local palm = newPiece(model, Vector3.new(0.95, 0.28, 1.0) * scale, palmCFrame, params.color, true)
	palm.Name = "Palm"
	model.PrimaryPart = palm

	local rig = params.arm
	local realParts = if rig then rig.parts else nil
	local armConnection: RBXScriptConnection? = nil
	local jewelRadius: number? = nil
	local jewelWrist: number? = nil
	local jewelHeight: number? = nil

	-- copie inerte d'une vraie pièce du bras (maillage et couleur de l'avatar)
	local function copyOf(part: BasePart): BasePart
		local copy = part:Clone()
		for _, child in copy:GetChildren() do
			if not (child:IsA("SpecialMesh") or child:IsA("SurfaceAppearance") or child:IsA("Decal")) then
				child:Destroy() -- articulations, attaches, accessoires
			end
		end
		copy.Anchored = true
		copy.CanCollide = false
		copy.CanQuery = false
		copy.CanTouch = false
		copy.Transparency = 0
		copy.CastShadow = true
		copy.Parent = model
		return copy
	end

	-- pièce étirée entre deux points, son axe Y pointant vers `top` (épaule ou coude)
	local function span(part: BasePart, bottom: Vector3, top: Vector3, thickness: Vector3)
		local length = math.max((top - bottom).Magnitude, 0.05)
		part.Size = Vector3.new(thickness.X, length, thickness.Z)
		part.CFrame = CFrame.lookAt((bottom + top) / 2, top) * CFrame.Angles(-math.pi / 2, 0, 0)
	end

	if rig and realParts then
		-- la vraie main de l'avatar : doigts vers l'avant, paume vers la table ; la paume dessinée guide en invisible
		palm.Transparency = 1
		local hand = copyOf(realParts.hand)
		local upper = copyOf(realParts.upper)
		local lower = copyOf(realParts.lower)
		local handSize = realParts.hand.Size
		local upperSize = realParts.upper.Size
		local lowerSize = realParts.lower.Size
		-- axes de la main dans le repère de la paume : Y (vers le poignet) = +Z, X = +Y
		local handTurn = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 1, 0), Vector3.new(0, 0, 1))
		local handOffset = CFrame.new(0, handSize.X / 2 - palmHeight / 2, 0)
		jewelRadius = math.max(lowerSize.X, lowerSize.Z) / 2
		jewelWrist = handSize.Y / 2 + 0.05
		jewelHeight = handSize.X / 2 - palmHeight / 2
		local function follow()
			local handCFrame = palm.CFrame * handOffset * handTurn
			hand.CFrame = handCFrame
			local wrist = (handCFrame * CFrame.new(0, handSize.Y / 2, 0)).Position
			local shoulder = rig.shoulder()
			local length = (wrist - shoulder).Magnitude
			local elbow = (shoulder + wrist) / 2 + Vector3.new(0, length * ELBOW_LIFT * 0.5, 0)
			span(upper, elbow, shoulder, upperSize)
			span(lower, wrist, elbow, lowerSize)
		end
		rig.begin()
		follow()
		armConnection = RunService.RenderStepped:Connect(follow)
	else
		-- main dessinée : doigts (vers l'avant : -Z local), pouce sur le côté
		for index = 1, 4 do
			local length = (0.5 - math.abs(index - 2.5) * 0.07) * scale
			local x = (-0.36 + (index - 1) * 0.24) * scale
			local finger = newPiece(
				model,
				Vector3.new(0.2 * scale, 0.2 * scale, length),
				palmCFrame * CFrame.new(x, -0.02 * scale, -(0.5 * scale + length / 2)),
				params.color,
				false
			)
			weld(palm, finger)
		end
		local thumb = newPiece(
			model,
			Vector3.new(0.22, 0.2, 0.42) * scale,
			palmCFrame * CFrame.new(0.56 * scale, -0.03 * scale, -0.12 * scale) * CFrame.Angles(0, math.rad(-35), 0),
			params.color,
			false
		)
		weld(palm, thumb)
		if rig then
			-- avatar sans pièces de bras lisibles : bras dessiné qui part quand même de son épaule
			local radius = 0.25 * scale
			local upper = newPiece(model, Vector3.new(radius * 2.2, 1, radius * 2.2), palmCFrame, rig.sleeve, true)
			local lower = newPiece(model, Vector3.new(radius * 2, 1, radius * 2), palmCFrame, params.color, true)
			local function follow()
				local shoulder = rig.shoulder()
				local wrist = (palm.CFrame * CFrame.new(0, 0.04 * scale, 0.55 * scale)).Position
				local length = (wrist - shoulder).Magnitude
				local elbow = (shoulder + wrist) / 2 + Vector3.new(0, length * ELBOW_LIFT * 0.5, 0)
				span(upper, elbow, shoulder, upper.Size)
				span(lower, wrist, elbow, lower.Size)
			end
			rig.begin()
			follow()
			armConnection = RunService.RenderStepped:Connect(follow)
		else
			local arm = newPiece(
				model,
				Vector3.new(2.2, 0.5, 0.5) * scale,
				palmCFrame * CFrame.new(0, 0.04 * scale, 1.6 * scale) * CFrame.Angles(0, math.rad(90), 0),
				params.color,
				false
			)
			arm.Shape = Enum.PartType.Cylinder
			weld(palm, arm)
		end
	end
	local jewel = params.jewel
	if jewel then
		buildJewel(model, palm, jewel, scale, jewelRadius, jewelWrist, jewelHeight)
	end
	model.Parent = params.parent

	local tweens: { Tween } = {}
	local finished = false

	local function cleanup()
		if finished then
			return
		end
		finished = true
		local connection = armConnection
		if connection then
			connection:Disconnect()
		end
		if rig then
			rig.finish()
		end
		model:Destroy()
	end

	-- domino et main bougent ensemble (deux tweens identiques)
	local function move(info: TweenInfo, tileTarget: CFrame, onDone: () -> ())
		local tileTween = TweenService:Create(body, info, { CFrame = tileTarget })
		local handTween = TweenService:Create(palm, info, { CFrame = handAt(tileTarget) })
		tweens = { tileTween, handTween }
		tileTween.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed and not finished then
				onDone()
			end
		end)
		tileTween:Play()
		handTween:Play()
	end

	local function withdraw()
		local info = TweenInfo.new(WITHDRAW_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local away = palm.CFrame - direction * 2.5 + Vector3.new(0, 1.2, 0)
		local handTween = TweenService:Create(palm, info, { CFrame = away })
		tweens = { handTween }
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				TweenService:Create(descendant, info, { Transparency = 1 }):Play()
			end
		end
		handTween.Completed:Connect(cleanup)
		handTween:Play()
	end

	local hover = params.rest + Vector3.new(0, slam.lift, 0)
	local timeScale = params.timeScale or 1
	local flyInfo =
		TweenInfo.new(EffectsConfig.FLY_SECONDS * timeScale, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	move(flyInfo, hover, function()
		local slamInfo = TweenInfo.new(slam.slamSeconds * timeScale, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		move(slamInfo, params.rest, function()
			params.onImpact()
			withdraw()
		end)
	end)

	return function()
		if finished then
			return
		end
		for _, tween in tweens do
			tween:Cancel()
		end
		body.CFrame = params.rest
		cleanup()
	end
end

return HandAnimator3D
