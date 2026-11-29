--!strict
-- Table 2D : nappe madras plein écran, tapis central, chaîne en serpentin, pose animée.
-- Même interface que Board3D ; TableView choisit l'une ou l'autre selon le réglage d'affichage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ChainLayout = require(script.Parent.ChainLayout)
local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local ClientSettings = require(script.Parent.ClientSettings)
local DominoTile = require(script.Parent.DominoTile)
local EffectsConfig = require(script.Parent.EffectsConfig)
local GameClient = require(script.Parent.GameClient)
local MadrasBackground = require(script.Parent.MadrasBackground)

local MAT_COLOR = Color3.fromRGB(14, 66, 42)
local MAT_BORDER = Color3.fromRGB(214, 172, 64)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local LEFT_CHOICE = Color3.fromRGB(0, 186, 230)
local RIGHT_CHOICE = Color3.fromRGB(226, 70, 168)
local TILE_BORDER = Color3.fromRGB(70, 58, 44)
local FONT = Font.fromEnum(Enum.Font.GothamBold)

-- Tapis central : plus bas quand un adversaire est en face (4 joueurs).
local MAT_3P = { position = UDim2.fromScale(0.5, 0.4), size = UDim2.fromScale(0.68, 0.54) }
local MAT_4P = { position = UDim2.fromScale(0.5, 0.47), size = UDim2.fromScale(0.68, 0.4) }

-- D'où part le domino tout juste posé.
export type PlacementSource = {
	screenPoint: Vector2?, -- centre à l'écran (AbsolutePosition), ex. le domino dans ma main
	seatPosition: GameClient.SeatPosition?, -- siège de l'adversaire qui l'a posé
	isMine: boolean,
	power: number, -- force de frappe (0 à 1)
	jewel: string?, -- bijou porté par l'adversaire qui l'a posé (le mien vient des réglages)
}

export type BoardOptions = {
	settings: ClientSettings.Settings,
	onTileLanded: (isMine: boolean, power: number) -> (),
	-- centre à l'écran du panneau d'un adversaire (départ du vol en 2D)
	getSeatPoint: (position: GameClient.SeatPosition) -> Vector2?,
	-- coup final (3D) : début, impact (secousse), fin de la cinématique
	onFinisher: ((event: "start" | "impact" | "end", isMine: boolean) -> ())?,
	playFinisherSound: ((name: string) -> ())?, -- bande-son d'un coup final (« <id>_long » ou « <id>_short »)
	sendLook: ((yaw: number, pitch: number) -> ())?, -- 3D : où je regarde (degrés), pour les autres joueurs
}

export type Board = {
	-- source = nil : simple remise à jour (pas d'animation ni de son)
	render: (model: GameClient.DisplayModel, source: PlacementSource?) -> (),
	applyShake: (dx: number, dy: number) -> (),
	-- 3D seulement : joue un coup final en aperçu (bouton « Voir », galerie Studio) ; false si impossible
	preview: ((finisherId: string, onDone: () -> ()) -> boolean)?,
	-- 3D seulement : un autre joueur tourne la tête (siège côté serveur, degrés)
	applyLook: ((seat: number, yaw: number, pitch: number) -> ())?,
	destroy: () -> (),
}

type ChainEntry = {
	gui: DominoTile.TileGui,
	signature: string,
	tween: Tween?,
	flying: boolean,
	isMine: boolean,
	power: number,
}

local Board2D = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

function Board2D.new(playerGui: PlayerGui, content: Frame, options: BoardOptions): Board
	local settings = options.settings

	-- nappe madras plein écran (sous les encoches)
	local background = Instance.new("ScreenGui")
	background.Name = "DominoBackground"
	background.ResetOnSpawn = false
	background.ScreenInsets = Enum.ScreenInsets.None
	background.DisplayOrder = 0
	local cloth = Instance.new("Frame")
	cloth.Name = "Cloth"
	cloth.Size = UDim2.fromScale(1, 1)
	cloth.BorderSizePixel = 0
	cloth.Parent = background
	background.Parent = playerGui
	local madras = MadrasBackground.build(cloth, ClothCatalog.get(settings.get().cloth))
	local stopClothSync = settings.onChanged(function(values)
		madras.setCloth(ClothCatalog.get(values.cloth))
	end)

	-- tapis central : contraste pour les dominos clairs
	local mat = Instance.new("Frame")
	mat.Name = "Mat"
	mat.AnchorPoint = Vector2.new(0.5, 0.5)
	mat.Position = MAT_3P.position
	mat.Size = MAT_3P.size
	mat.BackgroundColor3 = MAT_COLOR
	mat.BackgroundTransparency = 0.06
	mat.BorderSizePixel = 0
	mat.ZIndex = 2
	addCorner(mat, 0.05)
	local matStroke = Instance.new("UIStroke")
	matStroke.Color = MAT_BORDER
	matStroke.Thickness = 2
	matStroke.Parent = mat
	mat.Parent = content

	local ends = Instance.new("TextLabel")
	ends.Name = "Ends"
	ends.BackgroundTransparency = 1
	ends.Position = UDim2.fromScale(0.02, 0.02)
	ends.Size = UDim2.fromScale(0.3, 0.09)
	ends.FontFace = FONT
	ends.TextScaled = true
	ends.TextColor3 = MUTED_TEXT
	ends.TextXAlignment = Enum.TextXAlignment.Left
	ends.Text = ""
	ends.Parent = mat

	-- zone de la chaîne : dominos placés en pixels par ChainLayout
	local chainArea = Instance.new("Frame")
	chainArea.Name = "Chain"
	chainArea.AnchorPoint = Vector2.new(0.5, 0.5)
	chainArea.Position = UDim2.fromScale(0.5, 0.53)
	chainArea.Size = UDim2.fromScale(0.96, 0.84)
	chainArea.BackgroundTransparency = 1
	chainArea.Parent = mat

	local chainTiles: { [number]: ChainEntry } = {}
	local lastModel: GameClient.DisplayModel? = nil
	local connections: { RBXScriptConnection } = {}

	local function effectsOn(): boolean
		return settings.get().effectsEnabled
	end

	-- Le claquement fait trembler les dominos déjà posés, selon la force.
	local function tremble(except: ChainEntry)
		local slam = EffectsConfig.slam(except.power)
		for _, entry in chainTiles do
			if entry ~= except and not entry.flying then
				local root = entry.gui.root
				root.Rotation = (math.random() * 2 - 1) * slam.trembleDegrees
				TweenService:Create(
					root,
					TweenInfo.new(slam.trembleSeconds, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out),
					{ Rotation = 0 }
				):Play()
			end
		end
	end

	-- Contact avec la table : son + secousse (via Effects), écrasement, rebond et tremblement.
	local function land(entry: ChainEntry)
		entry.flying = false
		entry.gui.root.ZIndex = 1
		options.onTileLanded(entry.isMine, entry.power)
		if effectsOn() then
			tremble(entry)
			entry.gui.scale.Scale = EffectsConfig.slam(entry.power).landScale
			TweenService:Create(
				entry.gui.scale,
				TweenInfo.new(EffectsConfig.BOUNCE_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			):Play()
		else
			entry.gui.scale.Scale = 1
		end
	end

	local function stopTween(entry: ChainEntry)
		local tween = entry.tween
		entry.tween = nil
		if tween then
			tween:Cancel()
		end
		-- un vol interrompu atterrit tout de suite (le claquement n'est jamais perdu)
		if entry.flying then
			land(entry)
		end
	end

	local function moveTile(entry: ChainEntry, position: UDim2, size: UDim2)
		local root = entry.gui.root
		if root.Position == position and root.Size == size then
			return
		end
		stopTween(entry)
		if effectsOn() then
			local tween = TweenService:Create(
				root,
				TweenInfo.new(EffectsConfig.RELAYOUT_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = position, Size = size }
			)
			entry.tween = tween
			tween:Play()
		else
			root.Position = position
			root.Size = size
		end
	end

	-- Vol depuis la main (ou le panneau de l'adversaire) jusqu'à sa place, en accélérant.
	local function fly(entry: ChainEntry, from: Vector2, position: UDim2, size: UDim2)
		local root = entry.gui.root
		root.Position = UDim2.fromOffset(from.X, from.Y)
		root.Size = size
		root.ZIndex = 4
		entry.gui.scale.Scale = EffectsConfig.LIFT_SCALE
		entry.flying = true
		local tween = TweenService:Create(
			root,
			TweenInfo.new(EffectsConfig.FLY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = position }
		)
		entry.tween = tween
		tween.Completed:Connect(function(state: Enum.PlaybackState)
			if entry.tween == tween then
				entry.tween = nil
			end
			if state == Enum.PlaybackState.Completed and entry.flying then
				land(entry)
			end
		end)
		tween:Play()
	end

	local function createEntry(laid: ChainLayout.LaidTile, signature: string, isMine: boolean): ChainEntry
		local tileGui = DominoTile.create(laid.first, laid.second, laid.vertical, false)
		tileGui.root.AnchorPoint = Vector2.new(0.5, 0.5)
		tileGui.root.ZIndex = 1
		tileGui.root.Parent = chainArea
		return { gui = tileGui, signature = signature, tween = nil, flying = false, isMine = isMine, power = 0 }
	end

	local function startPoint(source: PlacementSource): Vector2?
		if source.screenPoint then
			return source.screenPoint
		end
		local position = source.seatPosition
		return if position then options.getSeatPoint(position) else nil
	end

	local function renderChain(model: GameClient.DisplayModel, source: PlacementSource?)
		local areaSize = chainArea.AbsoluteSize
		local layout = ChainLayout.layout(model.chain, model.chainAnchor, areaSize.X, areaSize.Y)

		-- un seul nouveau domino, et c'est le dernier posé : on l'anime
		local newIds: { number } = {}
		for _, laid in layout.tiles do
			if chainTiles[laid.tileId] == nil then
				table.insert(newIds, laid.tileId)
			end
		end
		local placedId = if source and #newIds == 1 and newIds[1] == model.lastPlacedTileId then newIds[1] else nil
		local isMine = source ~= nil and source.isMine

		local keep: { [number]: boolean } = {}
		for _, laid in layout.tiles do
			keep[laid.tileId] = true
			local position = UDim2.fromOffset(laid.x, laid.y)
			local size = UDim2.fromOffset(laid.width, laid.height)
			local signature = `{laid.first}:{laid.second}:{laid.vertical}`
			local entry = chainTiles[laid.tileId]

			if entry and entry.signature ~= signature then
				-- orientation changée (virage déplacé) : on redessine à la même place
				stopTween(entry)
				local replacement = createEntry(laid, signature, entry.isMine)
				replacement.gui.root.Position = entry.gui.root.Position
				replacement.gui.root.Size = entry.gui.root.Size
				entry.gui.root:Destroy()
				chainTiles[laid.tileId] = replacement
				moveTile(replacement, position, size)
			elseif entry then
				moveTile(entry, position, size)
			else
				local created = createEntry(laid, signature, laid.tileId == placedId and isMine)
				created.power = if source then source.power else 0
				chainTiles[laid.tileId] = created
				local from = if laid.tileId == placedId and source then startPoint(source) else nil
				if from and effectsOn() then
					fly(created, from - chainArea.AbsolutePosition, position, size)
				else
					created.gui.root.Position = position
					created.gui.root.Size = size
					if laid.tileId == placedId then
						options.onTileLanded(isMine, created.power)
					end
				end
			end
		end

		for tileId, entry in chainTiles do
			if not keep[tileId] then
				entry.flying = false
				stopTween(entry)
				entry.gui.root:Destroy()
				chainTiles[tileId] = nil
			end
		end

		-- choix du côté : les deux bouts prennent la couleur de leur bouton
		local first = model.chain[1]
		local last = model.chain[#model.chain]
		local highlight = model.sideChoice ~= nil and #model.chain > 1
		for tileId, entry in chainTiles do
			local stroke = entry.gui.stroke
			if highlight and first and tileId == first.tileId then
				stroke.Color = LEFT_CHOICE
				stroke.Thickness = 3
			elseif highlight and last and tileId == last.tileId then
				stroke.Color = RIGHT_CHOICE
				stroke.Thickness = 3
			else
				stroke.Color = TILE_BORDER
				stroke.Thickness = 1
			end
		end
	end

	table.insert(
		connections,
		chainArea:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			local model = lastModel
			if model then
				renderChain(model, nil)
			end
		end)
	)

	local function render(model: GameClient.DisplayModel, source: PlacementSource?)
		lastModel = model
		local hasTop = false
		for _, opponent in model.opponents do
			hasTop = hasTop or opponent.position == "top"
		end
		local matLayout = if hasTop then MAT_4P else MAT_3P
		mat.Position = matLayout.position
		mat.Size = matLayout.size

		renderChain(model, source)
		local leftEnd, rightEnd = model.leftEnd, model.rightEnd
		ends.Text = if leftEnd and rightEnd then `Bouts : {leftEnd} · {rightEnd}` else ""
	end

	local function destroy()
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, entry in chainTiles do
			entry.flying = false
			stopTween(entry)
		end
		stopClothSync()
		content.Position = UDim2.new()
		mat:Destroy()
		background:Destroy()
	end

	return {
		render = render,
		-- en 2D, toute l'interface tremble
		applyShake = function(dx: number, dy: number)
			content.Position = UDim2.fromOffset(dx, dy)
		end,
		destroy = destroy,
	}
end

return Board2D
