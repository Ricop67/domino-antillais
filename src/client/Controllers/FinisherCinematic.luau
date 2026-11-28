--!strict
-- Cinématique du coup final, façon animé : bandes noires, gros plan sur le gagnant (aura dorée,
-- lignes de vitesse, « KOUT FINAL ! »), ralenti sur le bras, image d'impact en noir et blanc
-- (« BLAM ! »), puis la caméra recule sur la table en morceaux. Purement visuel, côté client.
-- Le minutage vient de Finisher (testé sous Lune) ; Board3D lance le geste et la casse aux mêmes instants.

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Finisher = require(script.Parent.Finisher)

export type Params = {
	screenGui: ScreenGui,
	folder: Instance,
	winnerName: string,
	head: Vector3?, -- tête du gagnant (nil : pas d'avatar, on vise sa place)
	torso: Vector3?,
	seatPoint: Vector3, -- bord de table devant le gagnant
	tile: Vector3, -- place du domino final
	center: Vector3, -- centre de la table
	setCamera: (cframe: CFrame?) -> (), -- nil : la caméra normale reprend
}

local FinisherCinematic = {}

local GOLD = Color3.fromRGB(255, 200, 40)
local INK = Color3.fromRGB(20, 12, 6)
local SPEED_LINES = 28
local LETTERBOX = 0.12
local FONT = Font.fromEnum(Enum.Font.LuckiestGuy)

local function flat(vector: Vector3): Vector3
	local v = Vector3.new(vector.X, 0, vector.Z)
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.new(0, 0, -1)
end

local function bigText(
	parent: Instance,
	text: string,
	color: Color3,
	position: UDim2,
	size: UDim2
): (TextLabel, UIScale)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.ZIndex = 62
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = 4
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Parent = label
	label.Parent = parent
	return label, scale
end

-- Texte qui arrive en écrasant l'écran (grand -> taille normale, petit tremblement de rotation).
local function slamIn(label: TextLabel, scale: UIScale, rotation: number)
	scale.Scale = 3
	label.Rotation = rotation * 2
	label.TextTransparency = 1
	local info = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(scale, info, { Scale = 1 }):Play()
	TweenService:Create(label, info, { Rotation = rotation, TextTransparency = 0 }):Play()
end

-- Lance la cinématique ; renvoie la fonction qui l'arrête et nettoie tout (caméra rendue).
function FinisherCinematic.play(params: Params): () -> ()
	local overlay = Instance.new("Frame")
	overlay.Name = "FinisherCinematic"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundTransparency = 1
	overlay.ZIndex = 60
	overlay.Parent = params.screenGui

	-- bandes noires de cinéma
	local bars: { Frame } = {}
	for index, anchor in { 0, 1 } do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0, anchor)
		bar.Position = UDim2.fromScale(0, anchor)
		bar.Size = UDim2.fromScale(1, 0)
		bar.BackgroundColor3 = Color3.new(0, 0, 0)
		bar.BorderSizePixel = 0
		bar.ZIndex = 61
		bar.Parent = overlay
		bars[index] = bar
		TweenService:Create(bar, TweenInfo.new(0.25), { Size = UDim2.fromScale(1, LETTERBOX) }):Play()
	end

	-- lignes de vitesse qui convergent vers le centre de l'écran
	local lines: { Frame } = {}
	local random = Random.new()
	for index = 1, SPEED_LINES do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0, 0.5)
		line.Position = UDim2.fromScale(0.5, 0.5)
		line.Size = UDim2.new(0.75, 0, 0, random:NextInteger(2, 5))
		line.Rotation = index / SPEED_LINES * 360 + random:NextNumber(-4, 4)
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.BorderSizePixel = 0
		line.ZIndex = 60
		local gradient = Instance.new("UIGradient") -- transparent au centre, visible au bord
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.45, 1),
			NumberSequenceKeypoint.new(1, 0.1),
		})
		gradient.Parent = line
		line.Parent = overlay
		table.insert(lines, line)
	end

	local title, titleScale =
		bigText(overlay, "KOUT FINAL !", GOLD, UDim2.fromScale(0.5, 0.42), UDim2.fromScale(0.8, 0.22))
	local subtitle, subtitleScale =
		bigText(overlay, params.winnerName, Color3.new(1, 1, 1), UDim2.fromScale(0.5, 0.6), UDim2.fromScale(0.5, 0.1))
	title.Visible = false
	subtitle.Visible = false
	local impactText, impactScale =
		bigText(overlay, "BLAM !", Color3.fromRGB(255, 70, 50), UDim2.fromScale(0.5, 0.45), UDim2.fromScale(0.7, 0.3))
	impactText.Visible = false

	-- aura dorée autour du gagnant
	local auraPart = Instance.new("Part")
	auraPart.Anchored = true
	auraPart.CanCollide = false
	auraPart.CanQuery = false
	auraPart.CanTouch = false
	auraPart.Transparency = 1
	auraPart.Size = Vector3.new(2.5, 3, 2.5)
	auraPart.Position = params.torso or params.seatPoint
	auraPart.Parent = params.folder
	local aura = Instance.new("ParticleEmitter")
	aura.Color = ColorSequence.new(GOLD, Color3.fromRGB(255, 120, 20))
	aura.LightEmission = 1
	aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	aura.Lifetime = NumberRange.new(0.5, 0.9)
	aura.Speed = NumberRange.new(2, 5)
	aura.Acceleration = Vector3.new(0, 9, 0)
	aura.SpreadAngle = Vector2.new(40, 40)
	aura.Rate = 70
	aura.Parent = auraPart
	local auraLight = Instance.new("PointLight")
	auraLight.Color = GOLD
	auraLight.Range = 10
	auraLight.Brightness = 3
	auraLight.Parent = auraPart

	local impactEffect: ColorCorrectionEffect? = nil

	-- plans de caméra
	local head = params.head or (params.seatPoint + Vector3.new(0, 2, 0))
	local toCenter = flat(params.center - head)
	local side = toCenter:Cross(Vector3.yAxis).Unit
	local toTile = flat(params.tile - params.seatPoint)
	local slamSide = toTile:Cross(Vector3.yAxis).Unit

	local function closeUp(t: number): CFrame
		local distance = 3.6 - 0.9 * t -- lente poussée vers le visage
		local eye = head + toCenter * distance + side * 0.6 + Vector3.new(0, -0.2, 0)
		return CFrame.lookAt(eye, head + Vector3.new(0, 0.1, 0))
	end
	local function slamShot(t: number): CFrame
		local eye = params.tile + slamSide * (4.2 - 1.2 * t) - toTile * 1.5 + Vector3.new(0, 1.1 - 0.3 * t, 0)
		return CFrame.lookAt(eye, params.tile + Vector3.new(0, 0.35, 0))
	end
	local function aftermath(t: number): CFrame
		local eased = 1 - (1 - t) ^ 3
		local back = -toCenter
		local eye = params.center + back * (6 + 10 * eased) + side * (2 * eased) + Vector3.new(0, 4 + 10 * eased, 0)
		return CFrame.lookAt(eye, params.center)
	end

	local elapsed = 0
	local stage = 0
	local stopped = false
	local connection: RBXScriptConnection

	local function stop()
		if stopped then
			return
		end
		stopped = true
		connection:Disconnect()
		params.setCamera(nil)
		local effect = impactEffect
		if effect then
			effect:Destroy()
		end
		overlay:Destroy()
		auraPart:Destroy()
	end

	connection = RunService.RenderStepped:Connect(function(deltaTime: number)
		elapsed += deltaTime
		local closeEnd = Finisher.CLOSEUP_SECONDS
		local impactAt = Finisher.BREAK_DELAY
		local total = Finisher.BREAK_SECONDS

		-- lignes de vitesse qui scintillent (plus fortes pendant le ralenti)
		local intensity = if elapsed < impactAt then (if elapsed < closeEnd then 0.55 else 0.8) else 0
		for _, line in lines do
			line.Visible = intensity > 0 and random:NextNumber() < intensity
		end

		if stage == 0 and elapsed >= 0.15 then
			stage = 1
			title.Visible = true
			subtitle.Visible = true
			slamIn(title, titleScale, -6)
			slamIn(subtitle, subtitleScale, 3)
		end
		if stage == 1 and elapsed >= closeEnd then
			stage = 2
			-- le titre remonte et rapetisse pendant le ralenti
			local info = TweenInfo.new(0.3, Enum.EasingStyle.Quad)
			TweenService:Create(title, info, { Position = UDim2.fromScale(0.5, 0.2) }):Play()
			TweenService:Create(titleScale, info, { Scale = 0.6 }):Play()
			subtitle.Visible = false
		end
		if stage == 2 and elapsed >= impactAt then
			stage = 3
			title.Visible = false
			-- image d'impact : noir et blanc très contrasté, une fraction de seconde
			local effect = Instance.new("ColorCorrectionEffect")
			effect.Saturation = -1
			effect.Contrast = 1.2
			effect.Brightness = 0.15
			effect.Parent = Lighting
			impactEffect = effect
			task.delay(0.18, function()
				if impactEffect == effect then
					effect:Destroy()
					impactEffect = nil
				end
			end)
			impactText.Visible = true
			slamIn(impactText, impactScale, 8)
			aura.Enabled = false
			auraLight.Enabled = false
		end
		if stage == 3 and elapsed >= impactAt + 0.9 then
			stage = 4
			TweenService:Create(impactText, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		end
		if elapsed >= total - 0.3 and stage < 5 then
			stage = 5
			for _, bar in bars do
				TweenService:Create(bar, TweenInfo.new(0.3), { Size = UDim2.fromScale(1, 0) }):Play()
			end
		end
		if elapsed >= total then
			stop()
			return
		end

		if elapsed < closeEnd then
			params.setCamera(closeUp(elapsed / closeEnd))
		elseif elapsed < impactAt then
			params.setCamera(slamShot((elapsed - closeEnd) / (impactAt - closeEnd)))
		else
			params.setCamera(aftermath(math.min(1, (elapsed - impactAt) / (total - impactAt))))
		end
	end)

	return stop
end

return FinisherCinematic
