--!strict
-- Table 3D construite par code (aucun modèle) : sol, table en bois, nappe madras, lampe chaude,
-- dominos en Parts, chaîne en serpentin (TableLayout3D), dominos debout des adversaires, avatars assis
-- (SeatAvatars), caméra scriptée qu'on fait tourner du doigt (CameraOrbit).
-- Pose : une main amène le domino et le claque ; la force fait trembler les dominos déjà posés.
-- Même interface que Board2D. Tout est créé côté client : rien n'est répliqué.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Board2D = require(script.Parent.Board2D)
local CameraOrbit = require(script.Parent.CameraOrbit)
local ChainLayout = require(script.Parent.ChainLayout)
local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local DominoTile = require(script.Parent.DominoTile)
local EffectsConfig = require(script.Parent.EffectsConfig)
local FinisherEngine = require(script.Parent.FinisherEngine)
local GameClient = require(script.Parent.GameClient)
local HandAnimator3D = require(script.Parent.HandAnimator3D)
local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local JewelCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JewelCatalog"))
local LakouScene = require(script.Parent.LakouScene)
local MadrasBackground = require(script.Parent.MadrasBackground)
local SeatAvatars = require(script.Parent.SeatAvatars)
local TableBreak3D = require(script.Parent.TableBreak3D)
local TableLayout3D = require(script.Parent.TableLayout3D)

local ORIGIN = Vector3.new(0, 80, 900) -- loin du lieu d'apparition des personnages
local WOOD = Color3.fromRGB(204, 160, 112) -- plateau en bois clair
local DARK_WOOD = Color3.fromRGB(120, 78, 46) -- rebord, supports, pieds
local PAPER = Color3.fromRGB(246, 244, 236)
local INK = Color3.fromRGB(40, 50, 90)
local PENCIL = Color3.fromRGB(240, 190, 40)
local PLAYABLE = Color3.fromRGB(90, 230, 120)
local GOLD = Color3.fromRGB(214, 172, 64)
local IVORY = Color3.fromRGB(244, 238, 222)
local BACK = Color3.fromRGB(232, 226, 210) -- dos des dominos (ivoire un peu plus sombre)
local DIVIDER = Color3.fromRGB(70, 58, 44)
local LAMP = Color3.fromRGB(255, 214, 170)
local LEFT_CHOICE = Color3.fromRGB(0, 186, 230)
local RIGHT_CHOICE = Color3.fromRGB(226, 70, 168)
local SKIN_DEFAULT = Color3.fromRGB(141, 85, 54) -- mains des adversaires (et la mienne sans avatar)

local CLOTH_PIXELS_PER_STUD = 40
local SHAKE_STUDS_PER_PIXEL = 0.012
local START_HEIGHT = 1.2 -- hauteur de départ du vol au-dessus du plateau
local SURFACE_Y = 0.035 -- dessus du tapis madras (les dominos de la chaîne y sont posés)
local RENDER_STEP = "DominoCamera3D"

type TileEntry = {
	body: Part,
	signature: string,
	tween: Tween?,
	flying: boolean,
	isMine: boolean,
	power: number, -- force de frappe de la pose
	rest: CFrame, -- place sur la table
	cancelHand: (() -> ())?, -- arrête l'animation de la main en cours
	token: number, -- invalide les rappels d'une animation remplacée
}

local Board3D = {}

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(ORIGIN + Vector3.new(x, y, z))
end

local function newPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Petite pièce soudée au domino (moitié avec ses points, séparation).
local function attach(
	body: Part,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	transparency: number
): Part
	local piece = Instance.new("Part")
	piece.Name = name
	piece.Anchored = false
	piece.Massless = true
	piece.CanCollide = false
	piece.CanQuery = false
	piece.CanTouch = false
	piece.CastShadow = false
	piece.Size = size
	piece.CFrame = cframe
	piece.Color = color
	piece.Transparency = transparency
	piece.Material = Enum.Material.SmoothPlastic
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = piece
	weld.Parent = piece
	piece.Parent = body
	return piece
end

-- Motif madras peint sur une face d'une pièce de la nappe.
local function madrasSurface(part: Part, face: Enum.NormalId, cloth: ClothCatalog.Cloth): MadrasBackground.Madras
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Madras"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = CLOTH_PIXELS_PER_STUD
	gui.LightInfluence = 1
	gui.Parent = part
	local frame = Instance.new("Frame")
	frame.Name = "Pattern"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BorderSizePixel = 0
	frame.Parent = gui
	return MadrasBackground.build(frame, cloth)
end

-- Table carrée en bois clair avec un rebord, quatre pieds, et le tapis madras au centre (la nappe
-- choisie en boutique). Renvoie la surface madras (pour changer de nappe sans tout reconstruire).
-- Les supports en bois et le cahier de marque dépendent des joueurs : posés par le rendu.
local function buildScene(folder: Folder, cloth: ClothCatalog.Cloth): { MadrasBackground.Madras }
	local size = TableLayout3D.TABLE
	newPart(
		folder,
		"TableTop",
		Vector3.new(size.width, size.thickness, size.depth),
		at(0, -size.thickness / 2, 0),
		WOOD,
		Enum.Material.Wood
	)
	-- rebord en bois plus sombre tout autour (les dominos ne tombent pas)
	local rim = 0.22
	for _, side in { -1, 1 } do
		newPart(
			folder,
			"Rim",
			Vector3.new(size.width + rim, 0.16, rim),
			at(0, 0.08, side * (size.depth / 2)),
			DARK_WOOD,
			Enum.Material.Wood
		)
		newPart(
			folder,
			"Rim",
			Vector3.new(rim, 0.16, size.depth + rim),
			at(side * (size.width / 2), 0.08, 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			newPart(
				folder,
				"Leg",
				Vector3.new(0.55, size.legHeight, 0.55),
				at(sx * (size.width / 2 - 0.6), -size.thickness - size.legHeight / 2, sz * (size.depth / 2 - 0.6)),
				DARK_WOOD,
				Enum.Material.Wood
			)
		end
	end
	-- tapis madras au centre, bordé d'un liseré doré
	newPart(
		folder,
		"MatBorder",
		Vector3.new(size.clothWidth + 0.22, 0.015, size.clothDepth + 0.22),
		at(0, 0.008, 0),
		GOLD,
		Enum.Material.SmoothPlastic
	)
	local mat = newPart(
		folder,
		"Cloth",
		Vector3.new(size.clothWidth, 0.03, size.clothDepth),
		at(0, 0.015, 0),
		Color3.new(1, 1, 1),
		Enum.Material.Fabric
	)
	mat.CastShadow = false

	-- lampe chaude au-dessus de la table
	local lamp = newPart(folder, "Lamp", Vector3.new(0.4, 0.4, 0.4), at(0, 9, 1), LAMP, Enum.Material.Neon)
	lamp.Transparency = 1
	lamp.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = LAMP
	light.Range = 18
	light.Brightness = 1.5 -- plus doux : les dominos ivoire ne « brillent » plus
	light.Shadows = true
	light.Parent = lamp

	return { madrasSurface(mat, Enum.NormalId.Top, cloth) }
end

local function restCFrame(tile: TableLayout3D.Tile3D): CFrame
	return at(tile.x, SURFACE_Y + tile.thickness / 2, tile.z)
end

local function signatureOf(tile: TableLayout3D.Tile3D): string
	local first, second = tile.halves[1], tile.halves[2]
	return string.format("%.3f:%.3f:%d:%d", tile.sizeX, tile.sizeZ, first.value, second.value)
end

function Board3D.new(screenGui: ScreenGui, options: Board2D.BoardOptions): Board2D.Board
	local settings = options.settings
	local camera = workspace.CurrentCamera

	local folder = Instance.new("Folder")
	folder.Name = "DominoTable3D"
	local clothSurfaces = buildScene(folder, ClothCatalog.get(settings.get().cloth))
	local stopClothSync = settings.onChanged(function(values)
		local cloth = ClothCatalog.get(values.cloth)
		for _, surface in clothSurfaces do
			surface.setCloth(cloth)
		end
	end)
	local tilesFolder = Instance.new("Folder")
	tilesFolder.Name = "Chain"
	tilesFolder.Parent = folder
	local rowsFolder = Instance.new("Folder")
	rowsFolder.Name = "Opponents"
	rowsFolder.Parent = folder
	folder.Parent = workspace

	-- contours des deux bouts pendant le choix du côté
	local function newHighlight(color: Color3): Highlight
		local highlight = Instance.new("Highlight")
		highlight.FillTransparency = 1
		highlight.OutlineColor = color
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Enabled = false
		highlight.Parent = folder
		return highlight
	end
	local leftHighlight = newHighlight(LEFT_CHOICE)
	local rightHighlight = newHighlight(RIGHT_CHOICE)

	local tiles: { [number]: TileEntry } = {}
	local rows: { [string]: { Part } } = {}
	local standingRest: { [BasePart]: CFrame } = {} -- place des dominos debout (pour le tremblement)
	local random = Random.new()
	local connections: { RBXScriptConnection } = {}

	-- Décor du lakou (sol, case, guirlande, arbres, lumière du soir) et avatars assis.
	local size = TableLayout3D.TABLE
	local floorY = -size.thickness - size.legHeight
	local lakou = LakouScene.build(folder, at, floorY)
	local avatars = SeatAvatars.new(folder, at, floorY)

	-- Caméra : mes yeux, à ma place, recadrée quand l'écran change ; glisser tourne la tête (vers les autres).
	local basePlan: TableLayout3D.CameraPlan? = nil
	local shakeOffset = CFrame.new()
	local cinematicCamera: CFrame? = nil -- coup final : la cinématique tient la caméra
	local finisherState: "playing" | "done" | nil = nil -- coup final : la cinématique tient les avatars
	local orbit = CameraOrbit.new()
	local inGame = false -- assis à une vraie partie : mon regard est envoyé aux autres
	local seatPositions: { [number]: TableLayout3D.SeatPosition } = {} -- siège serveur -> place à l'écran
	local sendLook = options.sendLook
	local lookSender = if sendLook then CameraOrbit.newLookSender(sendLook) else nil
	local function updateCamera()
		local viewport = camera.ViewportSize
		if viewport.X <= 0 or viewport.Y <= 0 then
			return
		end
		basePlan = TableLayout3D.camera(viewport.X / viewport.Y, camera.FieldOfView)
	end
	updateCamera()
	table.insert(connections, camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateCamera))
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function(deltaTime: number)
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		local plan = basePlan
		if plan == nil then
			return
		end
		local cinematic = cinematicCamera
		if cinematic then
			camera.CFrame = cinematic * shakeOffset
			return
		end
		orbit.step(deltaTime)
		-- tourner la tête : l'œil reste à ma place (glisser vers le bas monte orbit.pitch : on baisse les yeux)
		local view = TableLayout3D.look(plan, orbit.getYaw(), -orbit.getPitch())
		camera.CFrame = CFrame.lookAt(
			ORIGIN + Vector3.new(view.eye.x, view.eye.y, view.eye.z),
			ORIGIN + Vector3.new(view.target.x, view.target.y, view.target.z)
		) * shakeOffset
		avatars.setMineVisible(false) -- mes yeux sont dans sa tête : il cacherait tout
		if finisherState == nil then
			avatars.step(deltaTime)
		end
		if lookSender and inGame then
			local yaw, pitch = CameraOrbit.lookOf(orbit)
			lookSender.update(yaw, pitch, os.clock())
		end
	end)

	-- Glisser sur la table (hors interface) fait tourner la caméra ; double-tap : retour à ma place.
	local dragInput: InputObject? = nil
	local dragStart = Vector2.zero
	local dragging = false
	local lastTapAt = -math.huge
	local function isPointer(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
	end
	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed or dragInput ~= nil or not isPointer(input) then
				return
			end
			dragInput = input
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			dragging = false
		end)
	)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			local current = dragInput
			if current == nil then
				return
			end
			local sameTouch = input == current
			local mouseMove = current.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			if not (sameTouch or mouseMove) then
				return
			end
			local position = Vector2.new(input.Position.X, input.Position.Y)
			if not dragging and (position - dragStart).Magnitude >= CameraOrbit.DRAG_THRESHOLD then
				dragging = true
			end
			if dragging then
				orbit.drag(input.Delta.X, input.Delta.Y, camera.ViewportSize.Y)
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input ~= dragInput then
				return
			end
			dragInput = nil
			if dragging then
				return
			end
			local now = os.clock()
			if now - lastTapAt <= CameraOrbit.DOUBLE_TAP_SECONDS then
				orbit.recenter()
				lastTapAt = -math.huge
			else
				lastTapAt = now
			end
		end)
	)
	local wasMyTurn = false

	local function effectsOn(): boolean
		return settings.get().effectsEnabled
	end

	local function buildTile(tile: TableLayout3D.Tile3D): Part
		local unit = math.min(tile.sizeX, tile.sizeZ)
		local rest = restCFrame(tile)
		local body = newPart(
			tilesFolder,
			`Domino{tile.tileId}`,
			Vector3.new(tile.sizeX * 0.96, tile.thickness, tile.sizeZ * 0.96),
			rest,
			IVORY,
			Enum.Material.SmoothPlastic
		)
		local top = SURFACE_Y + tile.thickness + 0.011
		for index, half in tile.halves do
			-- plaque carrée invisible portant les points : le sens de la SurfaceGui n'a pas d'importance
			local face = attach(
				body,
				`Half{index}`,
				Vector3.new(unit * 0.9, 0.02, unit * 0.9),
				at(half.x, top, half.z),
				IVORY,
				1
			)
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Top
			gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
			gui.CanvasSize = Vector2.new(100, 100)
			gui.LightInfluence = 1
			gui.Parent = face
			DominoTile.createPips(half.value).Parent = gui
		end
		local horizontal = tile.sizeX > tile.sizeZ
		attach(
			body,
			"Divider",
			if horizontal then Vector3.new(0.025, 0.021, unit * 0.8) else Vector3.new(unit * 0.8, 0.021, 0.025),
			at(tile.x, top, tile.z),
			DIVIDER,
			0
		)
		return body
	end

	-- Couleur de la main : la peau de l'avatar assis à cette place (le mien : mon personnage).
	local function skinColor(isMine: boolean, seatPosition: GameClient.SeatPosition?): Color3
		local seated = avatars.skinColor(if isMine then "bottom" else seatPosition or "top")
		if seated then
			return seated
		end
		if isMine then
			local character = Players.LocalPlayer.Character
			local bodyColors = if character then character:FindFirstChildOfClass("BodyColors") else nil
			if bodyColors then
				return bodyColors.RightArmColor3
			end
		end
		return SKIN_DEFAULT
	end

	-- Décale un peu une pièce puis la ramène à sa place en vibrant.
	local function jiggle(part: BasePart, rest: CFrame, slam: EffectsConfig.Slam): Tween
		local offset = slam.trembleStuds
		local angle = math.rad(slam.trembleDegrees)
		part.CFrame = rest
			* CFrame.new(random:NextNumber(-offset, offset), 0, random:NextNumber(-offset, offset))
			* CFrame.Angles(0, random:NextNumber(-angle, angle), 0)
		local tween = TweenService:Create(
			part,
			TweenInfo.new(slam.trembleSeconds, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out),
			{ CFrame = rest }
		)
		tween:Play()
		return tween
	end

	-- Le claquement fait trembler les dominos déjà posés et ceux des adversaires, selon la force.
	local function tremble(except: TileEntry)
		if not effectsOn() then
			return
		end
		local slam = EffectsConfig.slam(except.power)
		for _, entry in tiles do
			if entry ~= except and not entry.flying and entry.tween == nil and entry.cancelHand == nil then
				local tween = jiggle(entry.body, entry.rest, slam)
				entry.tween = tween
				tween.Completed:Connect(function()
					if entry.tween == tween then
						entry.tween = nil
					end
				end)
			end
		end
		for part, rest in standingRest do
			jiggle(part, rest, slam)
		end
	end

	-- Contact avec la table : son + secousse (via Effects), tremblement.
	local function land(entry: TileEntry)
		entry.flying = false
		options.onTileLanded(entry.isMine, entry.power)
		tremble(entry)
	end

	local function stopTween(entry: TileEntry)
		entry.token += 1
		local tween = entry.tween
		entry.tween = nil
		if tween then
			tween:Cancel()
		end
		local cancelHand = entry.cancelHand
		entry.cancelHand = nil
		if cancelHand then
			cancelHand()
		end
		if entry.flying then
			land(entry)
		end
	end

	local function moveTile(entry: TileEntry, rest: CFrame)
		entry.rest = rest
		if (entry.body.Position - rest.Position).Magnitude < 0.001 and not entry.flying then
			return
		end
		stopTween(entry)
		if effectsOn() then
			local tween = TweenService:Create(
				entry.body,
				TweenInfo.new(EffectsConfig.RELAYOUT_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = rest }
			)
			entry.tween = tween
			tween:Play()
		else
			entry.body.CFrame = rest
		end
	end

	-- La main amène le domino de la main du joueur (ou du bord de l'adversaire) et le claque.
	local function placeWithHand(
		entry: TileEntry,
		from: Vector3,
		unit: number,
		jewel: JewelCatalog.Jewel?,
		skin: Color3,
		arm: SeatAvatars.ArmRig?
	)
		entry.flying = true
		entry.token += 1
		local token = entry.token
		entry.cancelHand = HandAnimator3D.place({
			parent = folder,
			body = entry.body,
			from = from,
			rest = entry.rest,
			power = entry.power,
			color = skin,
			arm = arm,
			jewel = jewel,
			unit = unit,
			onImpact = function()
				if entry.token == token and entry.flying then
					land(entry)
				end
			end,
		})
	end

	-- Point de départ du vol, dans le monde.
	local mineStart: Vector3? = nil -- position de mon domino debout sur mon support, avant qu'il parte

	local function worldStart(source: Board2D.PlacementSource): Vector3
		local fromRack = mineStart
		if source.isMine and fromRack then
			return fromRack -- il part de mon support, là où il était debout
		end
		local screenPoint = source.screenPoint
		if source.isMine and screenPoint then
			-- AbsolutePosition est relatif à la zone sûre de la ScreenGui ; le rayon part du coin de l'écran
			local point = screenPoint + screenGui.AbsolutePosition
			local ray = camera:ViewportPointToRay(point.X, point.Y)
			local planeY = ORIGIN.Y + START_HEIGHT
			if math.abs(ray.Direction.Y) > 1e-3 then
				local distance = (planeY - ray.Origin.Y) / ray.Direction.Y
				if distance > 0 then
					return ray.Origin + ray.Direction * distance
				end
			end
		end
		-- adversaire : le domino part de la main de son avatar (sinon du bord de table devant lui)
		local position = source.seatPosition or "bottom"
		local rig = if source.isMine then nil else avatars.armRig(position)
		if rig then
			local hand = rig.hand()
			return Vector3.new(hand.X, math.max(hand.Y, ORIGIN.Y + START_HEIGHT * 0.5), hand.Z)
		end
		local x, z = TableLayout3D.seatAnchor(position)
		return ORIGIN + Vector3.new(x, START_HEIGHT, z)
	end

	-- Supports en bois et cahier de marque (posés selon les places occupées).
	local racks: { [string]: Part } = {}
	local notebook: Part? = nil
	local notebookText: TextLabel? = nil
	local mineSignature = ""
	local mineTiles: { [number]: Part } = {} -- mes dominos debout, par identifiant (départ du geste)

	local function ensureRack(position: TableLayout3D.SeatPosition)
		if racks[position] then
			return
		end
		local rack = TableLayout3D.rack(position)
		racks[position] = newPart(
			folder,
			"Rack",
			Vector3.new(rack.sizeX, rack.sizeY, rack.sizeZ),
			at(rack.x, SURFACE_Y + rack.sizeY / 2, rack.z),
			DARK_WOOD,
			Enum.Material.Wood
		)
	end

	-- Le cahier de marque sur le côté libre : les manches de chacun en bâtons, au stylo bleu.
	local function renderNotebook(model: GameClient.DisplayModel)
		local used: { [string]: boolean } = { bottom = true }
		for _, opponent in model.opponents do
			used[opponent.position] = true
		end
		local free: TableLayout3D.SeatPosition? = nil
		for _, position in { "top", "left", "right" } :: { TableLayout3D.SeatPosition } do
			if not used[position] then
				free = position
				break
			end
		end
		if free == nil or model.mySeat <= 0 then
			if notebook then
				notebook.Transparency = 1
			end
			return
		end
		if notebook == nil then
			local x, z = TableLayout3D.seatAnchor(free)
			local page = newPart(
				folder,
				"Notebook",
				Vector3.new(1.8, 0.04, 2.3),
				at(x + 0.6, SURFACE_Y + 0.02, z) * CFrame.Angles(0, math.rad(-14), 0),
				PAPER,
				Enum.Material.SmoothPlastic
			)
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Top
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 60
			gui.LightInfluence = 1
			gui.Parent = page
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.TextColor3 = INK
			label.Font = Enum.Font.IndieFlower
			label.TextScaled = true
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextYAlignment = Enum.TextYAlignment.Top
			label.Rotation = 180 -- se lit depuis ma place
			label.Parent = gui
			local pencil = newPart(
				folder,
				"Pencil",
				Vector3.new(1.4, 0.08, 0.08),
				at(x - 0.6, SURFACE_Y + 0.05, z + 0.3) * CFrame.Angles(0, math.rad(30), 0),
				PENCIL,
				Enum.Material.SmoothPlastic
			)
			pencil.Shape = Enum.PartType.Cylinder
			notebook = page
			notebookText = label
		end
		local page = notebook
		if page then
			page.Transparency = 0
		end
		local label = notebookText
		if label then
			local lines: { string } = { `Toi : {string.rep("I", model.myScore)}` }
			for _, opponent in model.opponents do
				table.insert(lines, `{opponent.name} : {string.rep("I", opponent.score)}`)
			end
			label.Text = table.concat(lines, "\n")
		end
	end

	-- Mes dominos debout sur mon support, face à moi (les jouables soulignés en vert quand c'est mon tour).
	local function renderMine(model: GameClient.DisplayModel)
		local parts = {}
		for _, tile in model.hand do
			table.insert(parts, `{tile.id}:{if model.isMyTurn and tile.playable then 1 else 0}`)
		end
		local signature = table.concat(parts, ",")
		if signature == mineSignature then
			return
		end
		mineSignature = signature
		for _, part in rows.bottom or {} do
			standingRest[part] = nil
			part:Destroy()
		end
		table.clear(mineTiles)
		local built: { Part } = {}
		for index, standing in TableLayout3D.seatRow("bottom", #model.hand) do
			local tile = model.hand[index]
			local rest = at(standing.x, SURFACE_Y + standing.sizeY / 2, standing.z)
			local body = newPart(
				rowsFolder,
				`Mine{tile.id}`,
				Vector3.new(standing.sizeX, standing.sizeY, standing.sizeZ),
				rest,
				IVORY,
				Enum.Material.SmoothPlastic
			)
			local unit = standing.sizeX
			local front = standing.z + standing.sizeZ / 2 + 0.011
			for half, value in { tile.a, tile.b } do
				local y = SURFACE_Y + standing.sizeY / 2 + (if half == 1 then unit / 2 else -unit / 2)
				local plate = attach(
					body,
					`Half{half}`,
					Vector3.new(unit * 0.9, unit * 0.9, 0.02),
					at(standing.x, y, front),
					IVORY,
					1
				)
				local gui = Instance.new("SurfaceGui")
				gui.Face = Enum.NormalId.Back -- tournée vers moi
				gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
				gui.CanvasSize = Vector2.new(100, 100)
				gui.LightInfluence = 1
				gui.Parent = plate
				DominoTile.createPips(value).Parent = gui
			end
			attach(
				body,
				"Divider",
				Vector3.new(unit * 0.8, 0.025, 0.021),
				at(standing.x, SURFACE_Y + standing.sizeY / 2, front),
				DIVIDER,
				0
			)
			if model.isMyTurn and tile.playable then
				attach(
					body,
					"Playable",
					Vector3.new(unit * 1.05, 0.05, standing.sizeZ * 1.3),
					at(standing.x, SURFACE_Y + 0.025, standing.z),
					PLAYABLE,
					0
				).Material =
					Enum.Material.Neon
			end
			standingRest[body] = rest
			mineTiles[tile.id] = body
			table.insert(built, body)
		end
		rows.bottom = built
	end

	local function renderRows(model: GameClient.DisplayModel)
		local wanted: { [string]: number } = {}
		for _, opponent in model.opponents do
			wanted[opponent.position] = opponent.handCount
			ensureRack(opponent.position)
		end
		if model.mySeat > 0 then
			ensureRack("bottom")
			renderMine(model)
		end
		renderNotebook(model)
		for _, position in { "left", "top", "right" } :: { GameClient.SeatPosition } do
			local count = wanted[position] or 0
			local parts = rows[position] or {}
			if #parts ~= count then
				for _, part in parts do
					standingRest[part] = nil
					part:Destroy()
				end
				parts = {}
				for _, standing in TableLayout3D.seatRow(position, count) do
					local rest = at(standing.x, SURFACE_Y + standing.sizeY / 2, standing.z)
					local part = newPart(
						rowsFolder,
						"Back",
						Vector3.new(standing.sizeX, standing.sizeY, standing.sizeZ),
						rest,
						BACK,
						Enum.Material.SmoothPlastic
					)
					standingRest[part] = rest
					table.insert(parts, part)
				end
				rows[position] = parts
			end
		end
	end

	-- Coup final (FinisherEngine) : la cinématique du coup final choisi par le gagnant, la casse selon
	-- son style, puis la reconstruction ; la table reste ainsi jusqu'à la partie suivante.
	local stopFinisher: (() -> ())? = nil
	local broken: TableBreak3D.Broken? = nil
	local destroyed = false
	local baseFov = camera.FieldOfView
	local SCENE_HIDDEN = { TableTop = true, Cloth = true, MatBorder = true }
	local SCENE_DROPPED = { Leg = true, Rim = true, Rack = true, Notebook = true, Pencil = true }

	local function breakTable(style: FinisherCatalog.BreakStyle): Model?
		local hidden: { BasePart } = {}
		local dropped: { BasePart } = {}
		for _, child in folder:GetChildren() do
			if child:IsA("BasePart") then
				if SCENE_HIDDEN[child.Name] then
					table.insert(hidden, child)
				elseif SCENE_DROPPED[child.Name] then
					table.insert(dropped, child)
				end
			end
		end
		local thrown: { BasePart } = {}
		for tileId, entry in tiles do
			entry.flying = false
			stopTween(entry)
			table.insert(thrown, entry.body)
			tiles[tileId] = nil
		end
		for position, parts in rows do
			for _, part in parts do
				standingRest[part] = nil
				table.insert(thrown, part)
			end
			rows[position] = nil
		end
		leftHighlight.Enabled = false
		rightHighlight.Enabled = false
		local base = ClothCatalog.get(settings.get().cloth).base
		local result = TableBreak3D.run({
			style = style,
			folder = folder,
			at = at,
			tableSize = Vector3.new(size.width, size.thickness, size.depth),
			wood = WOOD,
			cloth = WOOD, -- dessus des morceaux : le bois
			mat = Color3.fromRGB(base[1], base[2], base[3]), -- le tapis madras, sur les morceaux du centre
			matRect = { x = 0, z = 0, width = size.clothWidth, depth = size.clothDepth },
			hidden = hidden,
			dropped = dropped,
			thrown = thrown,
		})
		broken = result
		return result.proxy
	end

	local function rebuildTable(animated: boolean)
		local current = broken
		broken = nil
		if current then
			current.restore(animated)
		end
	end

	local function positionOfSeat(model: GameClient.DisplayModel, seat: number?): TableLayout3D.SeatPosition
		if seat == model.mySeat then
			return "bottom"
		end
		for _, opponent in model.opponents do
			if opponent.seat == seat then
				return opponent.position
			end
		end
		return "top"
	end

	local lastModel: GameClient.DisplayModel? = nil
	local previewDone: (() -> ())? = nil
	local renderLatest: () -> () = function() end

	local function playFinisher(
		model: GameClient.DisplayModel,
		entry: TileEntry?,
		source: Board2D.PlacementSource?,
		unit: number,
		isPreview: boolean?
	)
		finisherState = "playing"
		local finisher = FinisherCatalog.get(model.breakFinisher)
		local position = positionOfSeat(model, model.breakSeat)
		local isMine = position == "bottom"
		local winnerName = "TOI"
		for _, opponent in model.opponents do
			if opponent.seat == model.breakSeat then
				winnerName = string.upper(opponent.name)
			end
		end
		avatars.forceMineVisible(true)
		local head, torso = avatars.focus(position)
		local anchorX, anchorZ = TableLayout3D.seatAnchor(position)
		local seatPoint = at(anchorX, 0, anchorZ).Position
		local center = at(0, 0, 0).Position
		local from = if source then worldStart(source) else nil
		if entry and from then
			entry.body.CFrame = CFrame.new(from) -- dans la main, jusqu'au geste
		end
		local onFinisher = options.onFinisher
		if onFinisher then
			onFinisher("start", isMine)
		end
		stopFinisher = FinisherEngine.play({
			entry = finisher,
			long = isPreview == true or model.breakLong, -- version choisie par le serveur (aperçu : longue)
			reduced = not effectsOn(),
			screenGui = screenGui,
			folder = folder,
			center = center,
			floorY = at(0, floorY, 0).Position.Y,
			tile = if entry then entry.rest.Position else center,
			winner = {
				name = winnerName,
				isMine = isMine,
				head = head,
				torso = torso,
				seatPoint = seatPoint,
				facing = FinisherEngine.flat(center - seatPoint),
				actor = avatars.actor(position),
			},
			dominoes = function(): { BasePart }
				local list: { BasePart } = {}
				for _, tile in tiles do
					table.insert(list, tile.body)
				end
				return list
			end,
			placeFinalTile = function(seconds: number)
				if entry == nil or source == nil or from == nil or destroyed or entry.body.Parent == nil then
					return
				end
				local natural = EffectsConfig.FLY_SECONDS + EffectsConfig.slam(entry.power).slamSeconds
				local jewelId = if source.isMine then settings.get().jewel else source.jewel
				entry.flying = true
				entry.token += 1
				local token = entry.token
				entry.cancelHand = HandAnimator3D.place({
					parent = folder,
					body = entry.body,
					from = from,
					rest = entry.rest,
					power = entry.power,
					color = skinColor(source.isMine, source.seatPosition),
					unit = unit,
					jewel = JewelCatalog.get(jewelId),
					arm = avatars.armRig(position),
					timeScale = math.max(seconds, 0.05) / natural,
					onImpact = function()
						if entry.token == token and entry.flying then
							land(entry)
						end
					end,
				})
			end,
			breakTable = breakTable,
			rebuildTable = function()
				rebuildTable(true)
			end,
			setCamera = function(cframe: CFrame?)
				cinematicCamera = cframe
			end,
			setFieldOfView = function(fov: number?)
				camera.FieldOfView = fov or baseFov
			end,
			playSound = function(name: string)
				local play = options.playFinisherSound
				if play then
					play(name)
				end
			end,
			onImpact = function()
				if onFinisher then
					onFinisher("impact", isMine)
				end
			end,
			onFinished = function(_skipped: boolean)
				stopFinisher = nil
				avatars.forceMineVisible(false)
				if onFinisher then
					onFinisher("end", isMine)
				end
				if isPreview then
					-- aperçu : la table et la partie reprennent exactement comme avant
					finisherState = nil
					local done = previewDone
					previewDone = nil
					renderLatest()
					if done then
						done()
					end
				else
					finisherState = "done"
				end
			end,
		})
	end

	local function render(model: GameClient.DisplayModel, source: Board2D.PlacementSource?)
		lastModel = model
		-- mon domino qui part : on retient sa place sur le support avant de refaire la rangée
		mineStart = nil
		local leaving = model.lastPlacedTileId
		if source and source.isMine and leaving then
			local standing = mineTiles[leaving]
			if standing then
				mineStart = standing.Position
			end
		end
		if model.tableBreak then
			if finisherState ~= nil then
				return -- coup final en cours ou joué : la table reste ainsi jusqu'à la partie suivante
			end
		elseif finisherState ~= nil then
			local stop = stopFinisher
			stopFinisher = nil
			if stop then
				stop()
			end
			rebuildTable(false)
			finisherState = nil
		end

		renderRows(model)

		-- avatars autour de la table (moi en bas, caché tant que la caméra est derrière moi)
		inGame = model.mySeat > 0
		table.clear(seatPositions)
		if model.mySeat > 0 then
			local seats: { SeatAvatars.SeatInfo } = {
				{ position = "bottom", seat = model.mySeat, userId = Players.LocalPlayer.UserId },
			}
			for _, opponent in model.opponents do
				table.insert(seats, { position = opponent.position, seat = opponent.seat, userId = opponent.userId })
				seatPositions[opponent.seat] = opponent.position
			end
			avatars.sync(seats)
		end
		-- mon tour : la caméra revient à ma place
		if model.isMyTurn and not wasMyTurn then
			orbit.recenter()
		end
		wasMyTurn = model.isMyTurn
		local chain3d = TableLayout3D.chain(ChainLayout.layout, model.chain, model.chainAnchor)

		local newIds: { number } = {}
		for _, tile in chain3d.tiles do
			if tiles[tile.tileId] == nil then
				table.insert(newIds, tile.tileId)
			end
		end
		local placedId = if source and #newIds == 1 and newIds[1] == model.lastPlacedTileId then newIds[1] else nil
		local isMine = source ~= nil and source.isMine

		local keep: { [number]: boolean } = {}
		for _, tile in chain3d.tiles do
			keep[tile.tileId] = true
			local rest = restCFrame(tile)
			local signature = signatureOf(tile)
			local entry = tiles[tile.tileId]
			if entry and entry.signature ~= signature then
				-- taille ou sens changés : on reconstruit à sa nouvelle place
				stopTween(entry)
				entry.body:Destroy()
				tiles[tile.tileId] = {
					body = buildTile(tile),
					signature = signature,
					tween = nil,
					flying = false,
					isMine = false,
					power = 0,
					rest = rest,
					cancelHand = nil,
					token = 0,
				}
			elseif entry then
				moveTile(entry, rest)
			else
				local created: TileEntry = {
					body = buildTile(tile),
					signature = signature,
					tween = nil,
					flying = false,
					isMine = tile.tileId == placedId and isMine,
					power = if source then source.power else 0,
					rest = rest,
					cancelHand = nil,
					token = 0,
				}
				tiles[tile.tileId] = created
				if tile.tileId == placedId and source and model.tableBreak then
					playFinisher(model, created, source, chain3d.unit)
				elseif tile.tileId == placedId and source then
					if effectsOn() then
						-- mon bijou : celui des réglages (tout de suite) ; adversaire : celui envoyé par le serveur
						local jewelId = if source.isMine then settings.get().jewel else source.jewel
						placeWithHand(
							created,
							worldStart(source),
							chain3d.unit,
							JewelCatalog.get(jewelId),
							skinColor(source.isMine, source.seatPosition),
							avatars.armRig(if source.isMine then "bottom" else source.seatPosition or "top")
						)
					else
						options.onTileLanded(isMine, source.power)
					end
				end
			end
		end

		for tileId, entry in tiles do
			if not keep[tileId] then
				entry.flying = false
				stopTween(entry)
				entry.body:Destroy()
				tiles[tileId] = nil
			end
		end

		-- reprise en pleine fin de partie (sans domino qui arrive) : le coup final se joue quand même
		if model.tableBreak and finisherState == nil then
			playFinisher(model, nil, nil, chain3d.unit)
			return
		end

		-- choix du côté : contours sur les deux bouts de la chaîne
		local choosing = model.sideChoice ~= nil and #model.chain > 1
		local first, last = model.chain[1], model.chain[#model.chain]
		local leftEntry = if choosing and first then tiles[first.tileId] else nil
		local rightEntry = if choosing and last then tiles[last.tileId] else nil
		leftHighlight.Adornee = if leftEntry then leftEntry.body else nil
		leftHighlight.Enabled = leftEntry ~= nil
		rightHighlight.Adornee = if rightEntry then rightEntry.body else nil
		rightHighlight.Enabled = rightEntry ~= nil
	end

	renderLatest = function()
		local model = lastModel
		if model and not destroyed then
			if model.mySeat <= 0 then
				avatars.sync({}) -- aperçu depuis le menu : mon avatar repart
			end
			render(model, nil)
		end
	end

	-- Aperçu d'un coup final (bouton « Voir », galerie F4 dans Studio) : jamais en pleine partie.
	local function preview(finisherId: string, onDone: () -> ()): boolean
		local model = lastModel
		if finisherState ~= nil or destroyed or (model ~= nil and model.phase == "Playing") then
			return false
		end
		local fake: GameClient.DisplayModel = if model then table.clone(model) else { opponents = {} } :: any
		if (fake.mySeat or 0) <= 0 then
			fake.mySeat = 1
			avatars.sync({ { position = "bottom", seat = 1, userId = Players.LocalPlayer.UserId } })
		end
		fake.breakSeat = fake.mySeat
		fake.breakFinisher = finisherId
		fake.tableBreak = true
		previewDone = onDone
		finisherState = "playing"
		task.spawn(function()
			RunService.Heartbeat:Wait() -- l'avatar a le temps de s'asseoir
			RunService.Heartbeat:Wait()
			if not destroyed then
				playFinisher(fake, nil, nil, 0.5, true)
			end
		end)
		return true
	end

	local function destroy()
		RunService:UnbindFromRenderStep(RENDER_STEP)
		stopClothSync()
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, entry in tiles do
			entry.flying = false
			stopTween(entry)
		end
		destroyed = true
		local stop = stopFinisher
		stopFinisher = nil
		if stop then
			stop()
		end
		rebuildTable(false)
		camera.FieldOfView = baseFov
		avatars.destroy()
		lakou.destroy()
		folder:Destroy()
		camera.CameraType = Enum.CameraType.Custom
	end

	return {
		render = render,
		preview = preview,
		-- un autre joueur de la table tourne la tête (siège serveur, degrés)
		applyLook = function(seat: number, yaw: number, pitch: number)
			local position = seatPositions[seat]
			if position then
				avatars.setLook(position, yaw, pitch)
			end
		end,
		-- en 3D, c'est la caméra qui tremble
		applyShake = function(dx: number, dy: number)
			shakeOffset = CFrame.new(dx * SHAKE_STUDS_PER_PIXEL, -dy * SHAKE_STUDS_PER_PIXEL, 0)
		end,
		destroy = destroy,
	}
end

return Board3D
