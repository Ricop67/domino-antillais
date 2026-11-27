--!strict
-- Écran de jeu : 2D, paysage, mobile d'abord.
-- Nappe madras, tapis central, chaîne en serpentin, pose animée, panneau de réglages.
-- N'affiche que le DisplayModel calculé par GameClient ; aucune règle ici.

local TweenService = game:GetService("TweenService")

local ChainLayout = require(script.Parent.ChainLayout)
local ClientSettings = require(script.Parent.ClientSettings)
local DominoTile = require(script.Parent.DominoTile)
local EffectsConfig = require(script.Parent.EffectsConfig)
local GameClient = require(script.Parent.GameClient)
local HandUI = require(script.Parent.HandUI)
local MadrasBackground = require(script.Parent.MadrasBackground)

local MAT_COLOR = Color3.fromRGB(14, 66, 42)
local MAT_BORDER = Color3.fromRGB(214, 172, 64)
local PANEL_COLOR = Color3.fromRGB(12, 28, 20)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local TURN_COLOR = Color3.fromRGB(255, 196, 0)
local PASS_COLOR = Color3.fromRGB(196, 58, 46)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local LEFT_CHOICE = Color3.fromRGB(0, 186, 230)
local RIGHT_CHOICE = Color3.fromRGB(226, 70, 168)
local TILE_BORDER = Color3.fromRGB(70, 58, 44)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local STATUS_REFRESH_SECONDS = 0.2
local MAX_TEXT_SIZE = 32

-- Tapis central : plus bas quand un adversaire est en face (4 joueurs).
local MAT_3P = { position = UDim2.fromScale(0.5, 0.4), size = UDim2.fromScale(0.68, 0.54) }
local MAT_4P = { position = UDim2.fromScale(0.5, 0.47), size = UDim2.fromScale(0.68, 0.4) }

local SHAKE_LABELS: { [ClientSettings.ShakeLevel]: string } = {
	strong = "forte",
	soft = "douce",
	off = "aucune",
}

export type Actions = {
	onTileTap: (tileId: number) -> (),
	onSideChoice: (side: GameClient.Side) -> (),
	onPass: () -> (),
	getStatusText: () -> string,
}

export type Options = {
	settings: ClientSettings.Settings,
	onTileLanded: (isMine: boolean) -> (),
}

export type TableView = {
	render: (model: GameClient.DisplayModel) -> (),
	shakeTarget: GuiObject,
}

type SeatPanel = {
	frame: Frame,
	name: TextLabel,
	info: TextLabel,
	backs: Frame,
	stroke: UIStroke,
}

type ChainEntry = {
	gui: DominoTile.TileGui,
	signature: string,
	tween: Tween?,
	flying: boolean,
	isMine: boolean,
}

local TableView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function styleText(object: TextLabel | TextButton)
	object.FontFace = FONT
	object.TextColor3 = TEXT_COLOR
	object.TextScaled = true
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = MAX_TEXT_SIZE
	constraint.Parent = object
end

local function newLabel(parent: Instance, name: string, position: UDim2, size: UDim2, anchor: Vector2?): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.AnchorPoint = anchor or Vector2.zero
	label.Position = position
	label.Size = size
	label.Text = ""
	styleText(label)
	label.Parent = parent
	return label
end

local function newPanel(
	parent: Instance,
	name: string,
	position: UDim2,
	size: UDim2,
	anchor: Vector2?,
	transparency: number?
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = anchor or Vector2.zero
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = PANEL_COLOR
	frame.BackgroundTransparency = transparency or 0.2
	frame.BorderSizePixel = 0
	addCorner(frame, 0.08)
	frame.Parent = parent
	return frame
end

local function newButton(
	parent: Instance,
	name: string,
	text: string,
	color: Color3,
	position: UDim2,
	size: UDim2,
	anchor: Vector2?
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = anchor or Vector2.zero
	button.Position = position
	button.Size = size
	button.BackgroundColor3 = color
	button.BorderSizePixel = 0
	button.Text = text
	styleText(button)
	addCorner(button, 0.2)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0.06, 0)
	padding.PaddingRight = UDim.new(0.06, 0)
	padding.PaddingTop = UDim.new(0.15, 0)
	padding.PaddingBottom = UDim.new(0.15, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

local function newSeatPanel(parent: Instance, position: UDim2, size: UDim2, anchor: Vector2, cell: UDim2): SeatPanel
	local frame = newPanel(parent, "Seat", position, size, anchor)
	local name = newLabel(frame, "Name", UDim2.fromScale(0.05, 0.03), UDim2.fromScale(0.9, 0.22))
	local info = newLabel(frame, "Info", UDim2.fromScale(0.05, 0.25), UDim2.fromScale(0.9, 0.15))
	info.TextColor3 = MUTED_TEXT

	local backs = Instance.new("Frame")
	backs.Name = "Backs"
	backs.BackgroundTransparency = 1
	backs.Position = UDim2.fromScale(0.05, 0.44)
	backs.Size = UDim2.fromScale(0.9, 0.53)
	backs.Parent = frame
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = cell
	grid.CellPadding = UDim2.fromOffset(3, 3)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.Parent = backs

	local stroke = Instance.new("UIStroke")
	stroke.Color = TURN_COLOR
	stroke.Thickness = 3
	stroke.Enabled = false
	stroke.Parent = frame

	return { frame = frame, name = name, info = info, backs = backs, stroke = stroke }
end

local function roundsText(count: number): string
	return if count > 1 then `{count} manches` else `{count} manche`
end

local function statusPrefix(status: GameClient.SeatStatus): string
	if status == "bot" then
		return "Bot · "
	elseif status == "away" then
		return "Absent (bot) · "
	end
	return ""
end

local function setBackCount(backs: Frame, count: number)
	local current: { Instance } = {}
	for _, child in backs:GetChildren() do
		if child:IsA("Frame") then
			table.insert(current, child)
		end
	end
	for _ = #current + 1, count do
		DominoTile.createBack().Parent = backs
	end
	for index = count + 1, #current do
		current[index]:Destroy()
	end
end

local function centerOf(object: GuiObject): Vector2
	return object.AbsolutePosition + object.AbsoluteSize / 2
end

function TableView.new(playerGui: PlayerGui, actions: Actions, options: Options): TableView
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
	MadrasBackground.build(cloth)

	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoTable"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 1

	-- tout le contenu dans un cadre : c'est lui qui tremble au claquer
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.Parent = gui

	local statusPanel =
		newPanel(content, "StatusPanel", UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.46, 0.08), Vector2.new(0.5, 0))
	local status = newLabel(statusPanel, "Status", UDim2.fromScale(0.04, 0.1), UDim2.fromScale(0.92, 0.8))

	local panels: { [GameClient.SeatPosition]: SeatPanel } = {
		left = newSeatPanel(
			content,
			UDim2.fromScale(0.01, 0.12),
			UDim2.fromScale(0.14, 0.42),
			Vector2.zero,
			UDim2.fromScale(0.22, 0.45)
		),
		right = newSeatPanel(
			content,
			UDim2.fromScale(0.99, 0.12),
			UDim2.fromScale(0.14, 0.42),
			Vector2.new(1, 0),
			UDim2.fromScale(0.22, 0.45)
		),
		top = newSeatPanel(
			content,
			UDim2.fromScale(0.5, 0.1),
			UDim2.fromScale(0.3, 0.17),
			Vector2.new(0.5, 0),
			UDim2.fromScale(0.12, 0.9)
		),
	}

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

	local ends = newLabel(mat, "Ends", UDim2.fromScale(0.02, 0.02), UDim2.fromScale(0.3, 0.09))
	ends.TextXAlignment = Enum.TextXAlignment.Left
	ends.TextColor3 = MUTED_TEXT

	-- zone de la chaîne : dominos placés en pixels par ChainLayout
	local chainArea = Instance.new("Frame")
	chainArea.Name = "Chain"
	chainArea.AnchorPoint = Vector2.new(0.5, 0.5)
	chainArea.Position = UDim2.fromScale(0.5, 0.53)
	chainArea.Size = UDim2.fromScale(0.96, 0.84)
	chainArea.BackgroundTransparency = 1
	chainArea.Parent = mat

	-- ma main
	local handStrip = newPanel(
		content,
		"HandStrip",
		UDim2.fromScale(0.45, 0.99),
		UDim2.fromScale(0.74, 0.3),
		Vector2.new(0.5, 1),
		0.3
	)
	local handFrame = Instance.new("Frame")
	handFrame.Name = "Hand"
	handFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	handFrame.Position = UDim2.fromScale(0.5, 0.5)
	handFrame.Size = UDim2.fromScale(0.97, 0.9)
	handFrame.BackgroundTransparency = 1
	handFrame.Parent = handStrip
	local hand = HandUI.new(handFrame, actions.onTileTap)

	local mePanel =
		newPanel(content, "MePanel", UDim2.fromScale(0.985, 0.795), UDim2.fromScale(0.15, 0.07), Vector2.new(1, 1))
	local me = newLabel(mePanel, "Me", UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8))

	local passButton = newButton(
		content,
		"Pass",
		"Passer",
		PASS_COLOR,
		UDim2.fromScale(0.985, 0.97),
		UDim2.fromScale(0.15, 0.15),
		Vector2.new(1, 1)
	)
	passButton.Visible = false
	passButton.Activated:Connect(actions.onPass)

	-- choix du côté : couleurs reprises sur les deux bouts de la chaîne
	local choice = Instance.new("Frame")
	choice.Name = "SideChoice"
	choice.AnchorPoint = Vector2.new(0.5, 1)
	choice.Position = UDim2.fromScale(0.45, 0.685)
	choice.Size = UDim2.fromScale(0.42, 0.09)
	choice.BackgroundTransparency = 1
	choice.Visible = false
	choice.ZIndex = 3
	choice.Parent = content
	local leftChoice =
		newButton(choice, "Left", "", LEFT_CHOICE, UDim2.fromScale(0, 0), UDim2.fromScale(0.48, 1), Vector2.zero)
	local rightChoice =
		newButton(choice, "Right", "", RIGHT_CHOICE, UDim2.fromScale(1, 0), UDim2.fromScale(0.48, 1), Vector2.new(1, 0))
	leftChoice.Activated:Connect(function()
		actions.onSideChoice("left")
	end)
	rightChoice.Activated:Connect(function()
		actions.onSideChoice("right")
	end)

	-- bandeau central (attente, fin de manche, fin de partie)
	local banner =
		newPanel(content, "Banner", UDim2.fromScale(0.5, 0.4), UDim2.fromScale(0.56, 0.24), Vector2.new(0.5, 0.5), 0.1)
	banner.ZIndex = 5
	banner.Visible = false
	local bannerText = newLabel(banner, "Text", UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8))

	-- réglages
	local settingsButton = newButton(
		content,
		"SettingsButton",
		"Réglages",
		BUTTON_COLOR,
		UDim2.fromScale(0.99, 0.01),
		UDim2.fromScale(0.13, 0.08),
		Vector2.new(1, 0)
	)
	local settingsPanel = newPanel(
		content,
		"Settings",
		UDim2.fromScale(0.5, 0.45),
		UDim2.fromScale(0.42, 0.6),
		Vector2.new(0.5, 0.5),
		0.05
	)
	settingsPanel.ZIndex = 6
	settingsPanel.Visible = false
	local title =
		newLabel(settingsPanel, "Title", UDim2.fromScale(0.5, 0.04), UDim2.fromScale(0.8, 0.13), Vector2.new(0.5, 0))
	title.Text = "Réglages"
	local function settingRow(name: string, y: number): TextButton
		return newButton(
			settingsPanel,
			name,
			"",
			BUTTON_COLOR,
			UDim2.fromScale(0.5, y),
			UDim2.fromScale(0.86, 0.16),
			Vector2.new(0.5, 0)
		)
	end
	local effectsToggle = settingRow("Effects", 0.21)
	local shakeToggle = settingRow("Shake", 0.4)
	local soundToggle = settingRow("Sound", 0.59)
	local closeButton = newButton(
		settingsPanel,
		"Close",
		"Fermer",
		PASS_COLOR,
		UDim2.fromScale(0.5, 0.8),
		UDim2.fromScale(0.5, 0.14),
		Vector2.new(0.5, 0)
	)

	local function refreshSettings(values: ClientSettings.Values)
		effectsToggle.Text = `Animations : {if values.effectsEnabled then "oui" else "non"}`
		shakeToggle.Text = `Secousse : {SHAKE_LABELS[values.shakeLevel]}`
		-- la secousse fait partie des animations
		shakeToggle.TextTransparency = if values.effectsEnabled then 0 else 0.5
		soundToggle.Text = `Sons : {if values.soundEnabled then "oui" else "non"}`
	end
	settings.onChanged(refreshSettings)
	refreshSettings(settings.get())

	settingsButton.Activated:Connect(function()
		settingsPanel.Visible = not settingsPanel.Visible
	end)
	closeButton.Activated:Connect(function()
		settingsPanel.Visible = false
	end)
	effectsToggle.Activated:Connect(function()
		settings.setEffectsEnabled(not settings.get().effectsEnabled)
	end)
	shakeToggle.Activated:Connect(function()
		settings.setShakeLevel(ClientSettings.nextShakeLevel(settings.get().shakeLevel))
	end)
	soundToggle.Activated:Connect(function()
		settings.setSoundEnabled(not settings.get().soundEnabled)
	end)

	gui.Parent = playerGui

	-- Chaîne ------------------------------------------------------------

	local chainTiles: { [number]: ChainEntry } = {}
	local lastModel: GameClient.DisplayModel? = nil

	local function effectsOn(): boolean
		return settings.get().effectsEnabled
	end

	-- Contact avec la table : son + secousse (via Effects), puis petit rebond.
	local function land(entry: ChainEntry)
		entry.flying = false
		entry.gui.root.ZIndex = 1
		options.onTileLanded(entry.isMine)
		if effectsOn() then
			entry.gui.scale.Scale = EffectsConfig.LAND_SCALE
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
		return { gui = tileGui, signature = signature, tween = nil, flying = false, isMine = isMine }
	end

	-- source : centre à l'écran d'où part le domino tout juste posé (nil = pas d'animation)
	local function renderChain(model: GameClient.DisplayModel, source: Vector2?)
		local areaSize = chainArea.AbsoluteSize
		local layout = ChainLayout.layout(model.chain, model.chainAnchor, areaSize.X, areaSize.Y)

		-- un seul nouveau domino, et c'est le dernier posé : on l'anime
		local newIds: { number } = {}
		for _, laid in layout.tiles do
			if chainTiles[laid.tileId] == nil then
				table.insert(newIds, laid.tileId)
			end
		end
		local placedId = if #newIds == 1 and newIds[1] == model.lastPlacedTileId then newIds[1] else nil
		local isMine = model.lastPlacedSeat == model.mySeat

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
				chainTiles[laid.tileId] = created
				if laid.tileId == placedId and source and effectsOn() then
					fly(created, source - chainArea.AbsolutePosition, position, size)
				else
					created.gui.root.Position = position
					created.gui.root.Size = size
					if laid.tileId == placedId then
						options.onTileLanded(isMine)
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

	chainArea:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local model = lastModel
		if model then
			renderChain(model, nil)
		end
	end)

	-- Rendu complet --------------------------------------------------------

	local function render(model: GameClient.DisplayModel)
		lastModel = model

		-- départ de l'animation, lu avant que la main ne retire le domino
		local source: Vector2? = nil
		local placedId = model.lastPlacedTileId
		if placedId and chainTiles[placedId] == nil then
			if model.lastPlacedSeat == model.mySeat then
				source = hand.getTileCenter(placedId)
			else
				for _, opponent in model.opponents do
					if opponent.seat == model.lastPlacedSeat then
						source = centerOf(panels[opponent.position].frame)
					end
				end
			end
		end

		local hasTop = false
		for _, panel in panels do
			panel.frame.Visible = false
		end
		for _, opponent in model.opponents do
			local panel = panels[opponent.position]
			hasTop = hasTop or opponent.position == "top"
			panel.frame.Visible = true
			panel.name.Text = opponent.name
			panel.info.Text = `{statusPrefix(opponent.status)}{roundsText(opponent.score)}`
			panel.stroke.Enabled = opponent.isCurrent
			setBackCount(panel.backs, opponent.handCount)
		end
		local matLayout = if hasTop then MAT_4P else MAT_3P
		mat.Position = matLayout.position
		mat.Size = matLayout.size

		me.Text = `Toi · {roundsText(model.myScore)}`
		me.TextColor3 = if model.isMyTurn then TURN_COLOR else TEXT_COLOR

		renderChain(model, source)
		local leftEnd, rightEnd = model.leftEnd, model.rightEnd
		ends.Text = if leftEnd and rightEnd then `Bouts : {leftEnd} · {rightEnd}` else ""

		hand.render(model.hand, model.isMyTurn)
		passButton.Visible = model.canPass

		local sideChoice = model.sideChoice
		choice.Visible = sideChoice ~= nil
		if sideChoice then
			leftChoice.Text = `Bout {sideChoice.leftEnd}`
			rightChoice.Text = `Bout {sideChoice.rightEnd}`
		end

		banner.Visible = model.banner ~= nil
		bannerText.Text = model.banner or ""
		status.Text = actions.getStatusText()
	end

	-- compte à rebours du tour
	task.spawn(function()
		while gui.Parent do
			status.Text = actions.getStatusText()
			task.wait(STATUS_REFRESH_SECONDS)
		end
	end)

	return { render = render, shakeTarget = content }
end

return TableView
