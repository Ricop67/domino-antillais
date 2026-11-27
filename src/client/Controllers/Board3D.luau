--!strict
-- Table 3D construite par code (aucun modèle) : sol, table en bois, nappe madras, lampe chaude,
-- dominos en Parts, chaîne en serpentin (TableLayout3D), dominos debout des adversaires, caméra scriptée.
-- Pose : une main amène le domino et le claque ; la force fait trembler les dominos déjà posés.
-- Même interface que Board2D. Tout est créé côté client : rien n'est répliqué.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Board2D = require(script.Parent.Board2D)
local ChainLayout = require(script.Parent.ChainLayout)
local DominoTile = require(script.Parent.DominoTile)
local EffectsConfig = require(script.Parent.EffectsConfig)
local GameClient = require(script.Parent.GameClient)
local HandAnimator3D = require(script.Parent.HandAnimator3D)
local MadrasBackground = require(script.Parent.MadrasBackground)
local TableLayout3D = require(script.Parent.TableLayout3D)

local ORIGIN = Vector3.new(0, 80, 900) -- loin du lieu d'apparition des personnages
local WOOD = Color3.fromRGB(112, 68, 40)
local DARK_WOOD = Color3.fromRGB(64, 40, 26)
local FLOOR = Color3.fromRGB(46, 33, 26)
local MAT = Color3.fromRGB(14, 66, 42)
local GOLD = Color3.fromRGB(214, 172, 64)
local IVORY = Color3.fromRGB(244, 238, 222)
local BACK = Color3.fromRGB(150, 32, 44)
local DIVIDER = Color3.fromRGB(70, 58, 44)
local LAMP = Color3.fromRGB(255, 214, 170)
local LEFT_CHOICE = Color3.fromRGB(0, 186, 230)
local RIGHT_CHOICE = Color3.fromRGB(226, 70, 168)
local SKIN_DEFAULT = Color3.fromRGB(141, 85, 54) -- mains des adversaires (et la mienne sans avatar)

local CLOTH_PIXELS_PER_STUD = 40
local SHAKE_STUDS_PER_PIXEL = 0.012
local START_HEIGHT = 1.2 -- hauteur de départ du vol au-dessus du plateau
local SURFACE_Y = 0.06 -- dessus du tapis de jeu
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

local function buildScene(folder: Folder)
	local size = TableLayout3D.TABLE

	newPart(
		folder,
		"Floor",
		Vector3.new(140, 1, 140),
		at(0, -size.thickness - size.legHeight - 0.5, 0),
		FLOOR,
		Enum.Material.WoodPlanks
	)
	newPart(
		folder,
		"TableTop",
		Vector3.new(size.width, size.thickness, size.depth),
		at(0, -size.thickness / 2, 0),
		WOOD,
		Enum.Material.Wood
	)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			newPart(
				folder,
				"Leg",
				Vector3.new(0.6, size.legHeight, 0.6),
				at(sx * (size.width / 2 - 0.7), -size.thickness - size.legHeight / 2, sz * (size.depth / 2 - 0.7)),
				DARK_WOOD,
				Enum.Material.Wood
			)
		end
	end

	-- nappe madras : le motif 2D peint sur le dessus
	local cloth = newPart(
		folder,
		"Cloth",
		Vector3.new(size.clothWidth, 0.04, size.clothDepth),
		at(0, 0.02, 0),
		Color3.new(1, 1, 1),
		Enum.Material.Fabric
	)
	local clothGui = Instance.new("SurfaceGui")
	clothGui.Name = "Madras"
	clothGui.Face = Enum.NormalId.Top
	clothGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	clothGui.PixelsPerStud = CLOTH_PIXELS_PER_STUD
	clothGui.LightInfluence = 1
	clothGui.Parent = cloth
	local pattern = Instance.new("Frame")
	pattern.Name = "Pattern"
	pattern.Size = UDim2.fromScale(1, 1)
	pattern.BorderSizePixel = 0
	pattern.Parent = clothGui
	MadrasBackground.build(pattern)

	-- tapis de jeu foncé bordé d'or : contraste pour les dominos
	newPart(
		folder,
		"MatBorder",
		Vector3.new(size.playWidth + 0.42, 0.015, size.playDepth + 0.42),
		at(0, 0.045, 0),
		GOLD,
		Enum.Material.SmoothPlastic
	)
	newPart(
		folder,
		"Mat",
		Vector3.new(size.playWidth + 0.3, 0.02, size.playDepth + 0.3),
		at(0, SURFACE_Y - 0.01, 0),
		MAT,
		Enum.Material.Fabric
	)

	-- lampe chaude au-dessus de la table
	local lamp = newPart(folder, "Lamp", Vector3.new(0.4, 0.4, 0.4), at(0, 9, 1), LAMP, Enum.Material.Neon)
	lamp.Transparency = 1
	lamp.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = LAMP
	light.Range = 22
	light.Brightness = 2.2
	light.Shadows = true
	light.Parent = lamp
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
	buildScene(folder)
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

	-- Caméra : derrière mon siège, recadrée quand l'écran change (rotation, fenêtre).
	local baseCFrame = CFrame.new()
	local shakeOffset = CFrame.new()
	local function updateCamera()
		local viewport = camera.ViewportSize
		if viewport.X <= 0 or viewport.Y <= 0 then
			return
		end
		local plan = TableLayout3D.camera(viewport.X / viewport.Y, camera.FieldOfView)
		baseCFrame = CFrame.lookAt(
			ORIGIN + Vector3.new(plan.eye.x, plan.eye.y, plan.eye.z),
			ORIGIN + Vector3.new(plan.target.x, plan.target.y, plan.target.z)
		)
	end
	updateCamera()
	table.insert(connections, camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateCamera))
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		camera.CFrame = baseCFrame * shakeOffset
	end)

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

	local function skinColor(isMine: boolean): Color3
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
	local function placeWithHand(entry: TileEntry, from: Vector3, unit: number)
		entry.flying = true
		entry.token += 1
		local token = entry.token
		entry.cancelHand = HandAnimator3D.place({
			parent = folder,
			body = entry.body,
			from = from,
			rest = entry.rest,
			power = entry.power,
			color = skinColor(entry.isMine),
			unit = unit,
			onImpact = function()
				if entry.token == token and entry.flying then
					land(entry)
				end
			end,
		})
	end

	-- Point de départ du vol, dans le monde.
	local function worldStart(source: Board2D.PlacementSource): Vector3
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
		local x, z = TableLayout3D.seatAnchor(source.seatPosition or "bottom")
		return ORIGIN + Vector3.new(x, START_HEIGHT, z)
	end

	local function renderRows(model: GameClient.DisplayModel)
		local wanted: { [string]: number } = {}
		for _, opponent in model.opponents do
			wanted[opponent.position] = opponent.handCount
		end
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

	local function render(model: GameClient.DisplayModel, source: Board2D.PlacementSource?)
		renderRows(model)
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
				if tile.tileId == placedId and source then
					if effectsOn() then
						placeWithHand(created, worldStart(source), chain3d.unit)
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

	local function destroy()
		RunService:UnbindFromRenderStep(RENDER_STEP)
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, entry in tiles do
			entry.flying = false
			stopTween(entry)
		end
		folder:Destroy()
		camera.CameraType = Enum.CameraType.Custom
	end

	return {
		render = render,
		-- en 3D, c'est la caméra qui tremble
		applyShake = function(dx: number, dy: number)
			shakeOffset = CFrame.new(dx * SHAKE_STUDS_PER_PIXEL, -dy * SHAKE_STUDS_PER_PIXEL, 0)
		end,
		destroy = destroy,
	}
end

return Board3D
