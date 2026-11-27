--!strict
-- Main 3D qui pose et claque un domino : elle l'amène au-dessus de sa place, prend de l'élan,
-- frappe (plus vite et plus haut quand la force est grande), puis se retire en s'effaçant.
-- Construite par code (paume, doigts, pouce, avant-bras). Effet visuel seul, côté client.

local TweenService = game:GetService("TweenService")

local EffectsConfig = require(script.Parent.EffectsConfig)

export type PlaceParams = {
	parent: Instance,
	body: Part, -- le domino (ancré)
	from: Vector3, -- départ (main du joueur ou bord de l'adversaire)
	rest: CFrame, -- place finale du domino
	power: number, -- force de frappe, 0 à 1
	color: Color3, -- couleur de peau
	unit: number, -- petit côté du domino (taille de la main en proportion)
	onImpact: () -> (), -- contact avec la table : son, secousse, tremblement
}

local HandAnimator3D = {}

local WITHDRAW_SECONDS = 0.3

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

	-- doigts (vers l'avant : -Z local), pouce sur le côté, avant-bras vers l'arrière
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
	local arm = newPiece(
		model,
		Vector3.new(2.2, 0.5, 0.5) * scale,
		palmCFrame * CFrame.new(0, 0.04 * scale, 1.6 * scale) * CFrame.Angles(0, math.rad(90), 0),
		params.color,
		false
	)
	arm.Shape = Enum.PartType.Cylinder
	weld(palm, arm)
	model.Parent = params.parent

	local tweens: { Tween } = {}
	local finished = false

	local function cleanup()
		finished = true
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
	move(TweenInfo.new(EffectsConfig.FLY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), hover, function()
		move(TweenInfo.new(slam.slamSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), params.rest, function()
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
