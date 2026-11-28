--!strict
-- Moteur commun des coups finals façon animé (voir la fiche « finishers en style anime ») :
-- barres de cinéma, lignes de vitesse, arrêt sur image, image d'impact, coup de FOV, flou, ralenti,
-- onomatopée, pose finale avec phrase, version longue puis courte, bouton « passer », « effets réduits ».
-- Chaque coup final est un petit script (Controllers/Finishers) qui place sa caméra et ses accessoires ;
-- l'impact (arrêt sur image, flash, FOV, onomatopée, casse de la table) est commun et donné par le catalogue.
-- Purement visuel, côté client : le serveur a déjà décidé de la victoire.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AvatarActor = require(script.Parent.AvatarActor)
local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local FinisherTimeline = require(script.Parent.FinisherTimeline)
local VfxConfig = require(script.Parent.VfxConfig)

export type Winner = {
	name: string,
	isMine: boolean,
	head: Vector3?,
	torso: Vector3?,
	seatPoint: Vector3, -- bord de la table devant lui
	facing: Vector3, -- direction (à plat) de sa place vers le centre de la table
	actor: AvatarActor.Actor?,
}

export type Params = {
	entry: FinisherCatalog.Finisher,
	long: boolean,
	reduced: boolean,
	screenGui: ScreenGui,
	folder: Instance,
	center: Vector3, -- centre du plateau (monde)
	floorY: number, -- sol (monde)
	tile: Vector3, -- place du domino final (monde)
	winner: Winner,
	dominoes: () -> { BasePart }, -- dominos posés (avant la casse)
	placeFinalTile: (seconds: number) -> (), -- le bras claque le domino final dans `seconds`
	breakTable: (style: FinisherCatalog.BreakStyle) -> Model?, -- renvoie la table d'un seul bloc (envol, eau…)
	rebuildTable: () -> (), -- reconstruction visible (fin de la scène)
	setCamera: (cframe: CFrame?) -> (), -- nil : caméra normale
	setFieldOfView: (fov: number?) -> (), -- nil : champ de vision normal
	playSound: (name: string) -> (),
	onImpact: () -> (), -- secousse (et son de casse pour Kout Tonnè)
	onFinished: (skipped: boolean) -> (),
}

export type Cue = { at: number, run: () -> () }

export type Script = {
	cues: { Cue },
	camera: ((t: number) -> CFrame)?, -- nil : plan large qui tourne doucement
	update: ((t: number, deltaTime: number) -> ())?,
}

export type Fx = {
	entry: FinisherCatalog.Finisher,
	long: boolean,
	reduced: boolean,
	timing: FinisherCatalog.Timing,
	center: Vector3,
	floorY: number,
	tile: Vector3,
	winner: Winner,
	actor: AvatarActor.Actor?,
	random: Random,
	stage: Folder, -- dossier de la scène (accessoires, détruit à la fin)
	dominoes: () -> { BasePart },
	proxy: () -> Model?, -- table d'un seul bloc, après l'impact (styles envol, eau, aspiration)
	placeFinalTile: (seconds: number) -> (),
	fov: (target: number, seconds: number) -> (),
	speedLines: (intensity: number) -> (),
	word: (text: string, color: Color3?, height: number?) -> (),
	title: (text: string) -> (),
	-- petit texte fixe (ex. compte à rebours) ; renvoie l'étiquette pour la mettre à jour
	label: (text: string, position: UDim2, size: UDim2) -> TextLabel,
	blur: (size: number, seconds: number) -> (),
	sky: (props: { [string]: any }, seconds: number) -> (), -- éclairage (rendu à la fin)
	flash: (color: Color3?) -> (),
	part: (size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?) -> Part,
	emitter: (at: Vector3, setup: (emitter: ParticleEmitter) -> ()) -> ParticleEmitter,
	tween: (
		instance: Instance,
		seconds: number,
		props: { [string]: any },
		style: Enum.EasingStyle?,
		direction: Enum.EasingDirection?
	) -> Tween,
	sound: (name: string) -> (),
	shake: (studs: number, seconds: number) -> (),
	-- joue la vraie animation de ce moment si elle est publiée (catalogue), sinon lance `fallback`
	-- (poses par code) ; renvoie la piste d'animation pour se caler sur ses repères
	animate: (moment: string, fallback: () -> (), speed: number?) -> AnimationTrack?,
	-- particules texturées (planches animées si les textures sont importées, sinon effet simple)
	smoke: (at: Vector3, amount: number, color: Color3?, size: number?) -> (),
	sparks: (at: Vector3, amount: number, color: Color3?) -> (),
	flames: (at: Vector3, color: Color3?) -> ParticleEmitter, -- aura de flammes (Rate à régler)
}

local FinisherEngine = {}

FinisherEngine.BASE_FOV = 70
FinisherEngine.IMPACT_FOV = 50
local LETTERBOX = 0.12
local SPEED_LINES = 26
local FONT = Font.fromEnum(Enum.Font.LuckiestGuy)
local INK = Color3.fromRGB(20, 12, 6)

local SCRIPTS: { [string]: ModuleScript } = {}
local finishersFolder = script.Parent:FindFirstChild("Finishers")
if finishersFolder then
	for _, child in finishersFolder:GetChildren() do
		if child:IsA("ModuleScript") then
			SCRIPTS[child.Name] = child
		end
	end
end

local function colorOf(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function flat(vector: Vector3): Vector3
	local v = Vector3.new(vector.X, 0, vector.Z)
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.new(0, 0, -1)
end

FinisherEngine.flat = flat

-- Texte d'animé qui arrive en écrasant l'écran.
local function slamText(parent: Instance, text: string, color: Color3, position: UDim2, size: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.ZIndex = 72
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = 4
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Scale = 3
	scale.Parent = label
	label.Rotation = -10
	label.TextTransparency = 1
	label.Parent = parent
	local info = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(scale, info, { Scale = 1 }):Play()
	TweenService:Create(label, info, { Rotation = -4, TextTransparency = 0 }):Play()
	return label
end

-- Lance le coup final ; renvoie la fonction qui l'arrête net (tout est nettoyé, caméra rendue).
function FinisherEngine.play(params: Params): () -> ()
	local entry = params.entry
	local timing = FinisherCatalog.timingFor(entry, not params.long)
	local timeline = FinisherTimeline.new(timing.seconds, params.reduced)
	local random = Random.new()
	local winner = params.winner

	local stage = Instance.new("Folder")
	stage.Name = "Finisher"
	stage.Parent = params.folder

	local overlay = Instance.new("Frame")
	overlay.Name = "FinisherOverlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundTransparency = 1
	overlay.ZIndex = 70
	overlay.Parent = params.screenGui

	-- barres de cinéma
	local bars: { Frame } = {}
	for _, anchor in { 0, 1 } do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0, anchor)
		bar.Position = UDim2.fromScale(0, anchor)
		bar.Size = UDim2.fromScale(1, 0)
		bar.BackgroundColor3 = Color3.new(0, 0, 0)
		bar.BorderSizePixel = 0
		bar.ZIndex = 71
		bar.Parent = overlay
		table.insert(bars, bar)
		TweenService:Create(bar, TweenInfo.new(0.3), { Size = UDim2.fromScale(1, LETTERBOX) }):Play()
	end

	-- lignes de vitesse (scintillent ; plus de lignes = plus intense)
	local lines: { Frame } = {}
	for index = 1, SPEED_LINES do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0, 0.5)
		line.Position = UDim2.fromScale(0.5, 0.5)
		line.Size = UDim2.new(0.75, 0, 0, random:NextInteger(2, 5))
		line.Rotation = index / SPEED_LINES * 360 + random:NextNumber(-4, 4)
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.BorderSizePixel = 0
		line.ZIndex = 70
		line.Visible = false
		local gradient = Instance.new("UIGradient")
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.45, 1),
			NumberSequenceKeypoint.new(1, 0.1),
		})
		gradient.Parent = line
		line.Parent = overlay
		table.insert(lines, line)
	end
	local lineIntensity = 0
	-- version texturée : un grand calque de traits qui tourne et scintille
	local linesTexture = VfxConfig.get("speedLines")
	local lineImage: ImageLabel? = nil
	if linesTexture then
		local image = Instance.new("ImageLabel")
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.Position = UDim2.fromScale(0.5, 0.5)
		image.Size = UDim2.fromScale(1.6, 1.6)
		image.SizeConstraint = Enum.SizeConstraint.RelativeXX
		image.BackgroundTransparency = 1
		image.Image = linesTexture
		image.ImageTransparency = 1
		image.ZIndex = 70
		image.Parent = overlay
		lineImage = image
	end

	-- bouton « passer », toujours visible
	local skipButton = Instance.new("TextButton")
	skipButton.Name = "Skip"
	skipButton.AnchorPoint = Vector2.new(1, 1)
	skipButton.Position = UDim2.fromScale(0.98, 0.97)
	skipButton.Size = UDim2.fromScale(0.13, 0.07)
	skipButton.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	skipButton.BackgroundTransparency = 0.3
	skipButton.TextColor3 = Color3.new(1, 1, 1)
	skipButton.FontFace = Font.fromEnum(Enum.Font.GothamBold)
	skipButton.TextScaled = true
	skipButton.Text = "Passer ›"
	skipButton.ZIndex = 75
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = skipButton
	skipButton.Parent = overlay

	-- éclairage et effets d'image, rendus à la fin
	local savedLighting: { [string]: any } = {}
	local blurEffect = Instance.new("BlurEffect")
	blurEffect.Size = 0
	blurEffect.Parent = Lighting
	local proxyModel: Model? = nil
	local shakeUntil, shakeStuds = 0, 0
	local currentFov = FinisherEngine.BASE_FOV

	local fx = {
		entry = entry,
		long = params.long,
		reduced = params.reduced,
		timing = timing,
		center = params.center,
		floorY = params.floorY,
		tile = params.tile,
		winner = winner,
		actor = winner.actor,
		random = random,
		stage = stage,
		dominoes = params.dominoes,
		placeFinalTile = params.placeFinalTile,
	} :: Fx

	function fx.proxy(): Model?
		return proxyModel
	end

	function fx.tween(
		instance: Instance,
		seconds: number,
		props: { [string]: any },
		style: Enum.EasingStyle?,
		direction: Enum.EasingDirection?
	): Tween
		local tween = TweenService:Create(
			instance,
			TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
			props
		)
		tween:Play()
		return tween
	end

	function fx.fov(target: number, seconds: number)
		local value = Instance.new("NumberValue")
		value.Value = currentFov
		value.Parent = stage
		value.Changed:Connect(function(fov: number)
			currentFov = fov
			params.setFieldOfView(fov)
		end)
		fx.tween(value, seconds, { Value = target })
	end

	function fx.speedLines(intensity: number)
		lineIntensity = math.clamp(intensity, 0, 1)
	end

	function fx.word(text: string, color: Color3?, height: number?)
		local label = slamText(
			overlay,
			text,
			color or colorOf(entry.color),
			UDim2.fromScale(0.5, height or 0.42),
			UDim2.fromScale(0.75, 0.24)
		)
		task.delay(1.1, function()
			if label.Parent then
				TweenService:Create(label, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
			end
		end)
	end

	function fx.title(text: string)
		local label =
			slamText(overlay, text, Color3.new(1, 1, 1), UDim2.fromScale(0.5, 0.78), UDim2.fromScale(0.6, 0.09))
		task.delay(1.6, function()
			if label.Parent then
				TweenService:Create(label, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
			end
		end)
	end

	function fx.label(text: string, position: UDim2, size: UDim2): TextLabel
		local label = Instance.new("TextLabel")
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = position
		label.Size = size
		label.BackgroundTransparency = 1
		label.FontFace = FONT
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextScaled = true
		label.Text = text
		label.ZIndex = 72
		local stroke = Instance.new("UIStroke")
		stroke.Color = INK
		stroke.Thickness = 2
		stroke.Parent = label
		label.Parent = overlay
		return label
	end

	function fx.blur(size: number, seconds: number)
		fx.tween(blurEffect, seconds, { Size = if params.reduced then math.min(size, 6) else size })
	end

	function fx.sky(props: { [string]: any }, seconds: number)
		for key in props do
			if savedLighting[key] == nil then
				savedLighting[key] = (Lighting :: any)[key]
			end
		end
		fx.tween(Lighting, seconds, props)
	end

	function fx.flash(color: Color3?)
		if not timeline.requestFlash() then
			return
		end
		local frame = Instance.new("Frame")
		frame.Size = UDim2.fromScale(1, 1)
		frame.BackgroundColor3 = color or Color3.new(1, 1, 1)
		frame.BorderSizePixel = 0
		frame.ZIndex = 74
		frame.Parent = overlay
		task.delay(FinisherTimeline.FLASH_SECONDS, function()
			frame:Destroy()
		end)
	end

	function fx.part(size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Size = size
		part.CFrame = cframe
		part.Color = color
		part.Material = material or Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = stage
		return part
	end

	function fx.emitter(at: Vector3, setup: (emitter: ParticleEmitter) -> ()): ParticleEmitter
		local holder = fx.part(Vector3.one, CFrame.new(at), Color3.new(), Enum.Material.SmoothPlastic)
		holder.Transparency = 1
		local emitter = Instance.new("ParticleEmitter")
		emitter.Rate = 0
		emitter.LightEmission = 0.4
		setup(emitter)
		emitter.Parent = holder
		return emitter
	end

	local smokeTexture = VfxConfig.get("smoke")
	local flameTexture = VfxConfig.get("flame")
	local kiraTexture = VfxConfig.get("kira")

	function fx.smoke(at: Vector3, amount: number, color: Color3?, size: number?)
		local base = size or 3
		local emitter = fx.emitter(at, function(e: ParticleEmitter)
			e.Color = ColorSequence.new(color or Color3.fromRGB(190, 170, 150))
			e.LightEmission = 0
			e.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, base * 0.5),
				NumberSequenceKeypoint.new(1, base * 1.6),
			})
			e.Lifetime = NumberRange.new(1, 1.8)
			e.Speed = NumberRange.new(4, 10)
			e.SpreadAngle = Vector2.new(180, 60)
			e.Drag = 4
			e.Rotation = NumberRange.new(0, 360)
			e.RotSpeed = NumberRange.new(-40, 40)
			if smokeTexture then
				e.Texture = smokeTexture
				e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
				e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
			else
				e.Transparency =
					NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
			end
		end)
		emitter:Emit(if params.reduced then math.ceil(amount / 2) else amount)
	end

	function fx.sparks(at: Vector3, amount: number, color: Color3?)
		local emitter = fx.emitter(at, function(e: ParticleEmitter)
			e.Color = ColorSequence.new(color or Color3.fromRGB(255, 230, 150), Color3.new(1, 1, 1))
			e.LightEmission = 1
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
			e.Lifetime = NumberRange.new(0.4, 0.9)
			e.Speed = NumberRange.new(8, 20)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Drag = 3
			e.Rotation = NumberRange.new(0, 90)
			if kiraTexture then
				e.Texture = kiraTexture
			end
		end)
		emitter:Emit(if params.reduced then math.ceil(amount / 2) else amount)
	end

	function fx.flames(at: Vector3, color: Color3?): ParticleEmitter
		return fx.emitter(at, function(e: ParticleEmitter)
			e.Color = ColorSequence.new(color or Color3.fromRGB(255, 190, 60), Color3.fromRGB(255, 90, 20))
			e.LightEmission = 1
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 0.6) })
			e.Lifetime = NumberRange.new(0.45, 0.7)
			e.Speed = NumberRange.new(2, 4)
			e.Acceleration = Vector3.new(0, 8, 0)
			e.SpreadAngle = Vector2.new(25, 25)
			e.Rate = if params.reduced then 12 else 30
			if flameTexture then
				e.Texture = flameTexture
				e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
				e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
			end
		end)
	end

	function fx.animate(moment: string, fallback: () -> (), speed: number?): AnimationTrack?
		local actor = winner.actor
		local id = entry.animations[moment]
		if actor and id and id ~= "" then
			local track = actor.play(id, speed)
			if track then
				return track
			end
		end
		fallback()
		return nil
	end

	function fx.sound(name: string)
		params.playSound(name)
	end

	function fx.shake(studs: number, seconds: number)
		if params.reduced then
			return
		end
		shakeStuds = studs
		shakeUntil = os.clock() + seconds
	end

	-- script du coup final (Controllers/Finishers/<id>)
	local script: Script = { cues = {} }
	local module = SCRIPTS[entry.id]
	if module then
		local ok, result = pcall(function(): Script
			return (require(module) :: any)(fx)
		end)
		if ok then
			script = result
		else
			warn(`[Finisher] {entry.id} : {result}`)
		end
	end
	table.sort(script.cues, function(a, b)
		return a.at < b.at
	end)

	-- impact commun : arrêt sur image, image d'impact, coup de FOV, onomatopée, casse
	local impacted = false
	local function impact(silent: boolean)
		if impacted then
			return
		end
		impacted = true
		proxyModel = params.breakTable(entry.breakStyle)
		if silent then
			return
		end
		timeline.hitStop(FinisherTimeline.HIT_STOP_SECONDS)
		local burst, burstInverse = VfxConfig.get("impactBurst"), VfxConfig.get("impactBurstInverse")
		if timeline.requestFlash() then
			if burst and burstInverse then
				-- deux images d'impact façon manga : traits noirs sur blanc, puis en négatif
				local frame = Instance.new("ImageLabel")
				frame.Size = UDim2.fromScale(1, 1)
				frame.BackgroundTransparency = 1
				frame.ScaleType = Enum.ScaleType.Crop
				frame.Image = burst
				frame.ZIndex = 74
				frame.Parent = overlay
				task.delay(FinisherTimeline.FLASH_SECONDS, function()
					frame.Image = burstInverse
				end)
				task.delay(FinisherTimeline.FLASH_SECONDS * 2, function()
					frame:Destroy()
				end)
			else
				local effect = Instance.new("ColorCorrectionEffect")
				effect.Saturation = -1
				effect.Contrast = 1.4
				effect.Brightness = 0.12
				effect.Parent = Lighting
				task.delay(FinisherTimeline.FLASH_SECONDS * 2, function()
					effect:Destroy()
				end)
			end
		end
		fx.smoke(params.center + Vector3.new(0, 0.6, 0), 14, nil, 4)
		fx.sparks(params.center + Vector3.new(0, 1, 0), 24)
		currentFov = FinisherEngine.IMPACT_FOV
		params.setFieldOfView(FinisherEngine.IMPACT_FOV)
		task.delay(0.1, function()
			fx.fov(FinisherEngine.BASE_FOV, 0.45)
		end)
		fx.word(entry.words[1])
		params.onImpact()
	end

	local nextCue = 1
	local letterboxOut = false
	local phraseShown = false
	local finished = false
	local connection: RBXScriptConnection

	local function cleanup(skipped: boolean)
		if finished then
			return
		end
		finished = true
		connection:Disconnect()
		impact(true) -- passé avant l'impact : la table part quand même, sans effets
		overlay:Destroy()
		stage:Destroy()
		blurEffect:Destroy()
		for key, value in savedLighting do
			(Lighting :: any)[key] = value
		end
		local actor = winner.actor
		if actor then
			actor.restore()
		end
		params.setFieldOfView(nil)
		params.setCamera(nil)
		params.rebuildTable()
		params.onFinished(skipped)
	end

	skipButton.Activated:Connect(function()
		timeline.skip()
		cleanup(true)
	end)

	-- plan par défaut : large, tourne doucement autour de la table
	local function defaultCamera(t: number): CFrame
		local angle = t * 0.25
		local back = -winner.facing
		local offset = (CFrame.Angles(0, angle, 0) * CFrame.new(back * 12)).Position
		return CFrame.lookAt(params.center + offset + Vector3.new(0, 9, 0), params.center)
	end

	connection = RunService.RenderStepped:Connect(function(deltaTime: number)
		local t = timeline.advance(deltaTime)
		while nextCue <= #script.cues and script.cues[nextCue].at <= t do
			local cue = script.cues[nextCue]
			nextCue += 1
			local ok, err = pcall(cue.run)
			if not ok then
				warn(`[Finisher] {entry.id} à {cue.at} s : {err}`)
			end
		end
		if not impacted and t >= timing.impact then
			impact(false)
		end
		local update = script.update
		if update then
			local ok, err = pcall(update, t, deltaTime)
			if not ok then
				warn(`[Finisher] {entry.id} : {err}`)
				script.update = nil
			end
		end
		-- pose finale : la phrase du personnage
		local phrase = entry.phrase
		if not phraseShown and phrase and t >= timing.seconds - 1.1 then
			phraseShown = true
			slamText(
				overlay,
				`« {phrase} »`,
				Color3.new(1, 1, 1),
				UDim2.fromScale(0.5, 0.8),
				UDim2.fromScale(0.7, 0.1)
			)
		end
		if not letterboxOut and t >= timing.seconds - 0.3 then
			letterboxOut = true
			for _, bar in bars do
				TweenService:Create(bar, TweenInfo.new(0.3), { Size = UDim2.fromScale(1, 0) }):Play()
			end
		end
		local image = lineImage
		if image then
			image.ImageTransparency = if lineIntensity > 0 then 1 - lineIntensity * random:NextNumber(0.6, 1) else 1
			image.Rotation = random:NextNumber(0, 360)
		else
			for _, line in lines do
				line.Visible = lineIntensity > 0 and random:NextNumber() < lineIntensity
			end
		end
		local frame = (script.camera or defaultCamera)(t)
		if os.clock() < shakeUntil then
			frame *= CFrame.new(random:NextNumber(-1, 1) * shakeStuds, random:NextNumber(-1, 1) * shakeStuds, 0)
		end
		params.setCamera(frame)
		if timeline.isFinished() then
			cleanup(timeline.wasSkipped())
		end
	end)

	params.setFieldOfView(FinisherEngine.BASE_FOV)
	-- bande-son du coup final (musique + bruitages, calés sur la version jouée)
	params.playSound(`{entry.id}_{if params.long then "long" else "short"}`)
	return function()
		cleanup(true)
	end
end

return FinisherEngine
