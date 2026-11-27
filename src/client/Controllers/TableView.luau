--!strict
-- Écran de jeu v1 : 2D, paysage, mobile d'abord, sans effets.
-- N'affiche que le DisplayModel calculé par GameClient ; aucune règle ici.

local DominoTile = require(script.Parent.DominoTile)
local GameClient = require(script.Parent.GameClient)
local HandUI = require(script.Parent.HandUI)

local TABLE_COLOR = Color3.fromRGB(20, 98, 60)
local PANEL_COLOR = Color3.fromRGB(8, 40, 24)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local TURN_COLOR = Color3.fromRGB(255, 196, 0)
local PASS_COLOR = Color3.fromRGB(196, 58, 46)
local CHOICE_COLOR = Color3.fromRGB(0, 130, 190)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local STATUS_REFRESH_SECONDS = 0.2
local MAX_TEXT_SIZE = 32

export type Actions = {
	onTileTap: (tileId: number) -> (),
	onSideChoice: (side: GameClient.Side) -> (),
	onPass: () -> (),
	getStatusText: () -> string,
}

export type TableView = {
	render: (model: GameClient.DisplayModel) -> (),
}

type SeatPanel = {
	frame: Frame,
	name: TextLabel,
	info: TextLabel,
	backs: Frame,
	stroke: UIStroke,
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

local function newPanel(parent: Instance, name: string, position: UDim2, size: UDim2, anchor: Vector2?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = anchor or Vector2.zero
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = PANEL_COLOR
	frame.BackgroundTransparency = 0.35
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
	padding.PaddingLeft = UDim.new(0.08, 0)
	padding.PaddingRight = UDim.new(0.08, 0)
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
	info.TextColor3 = Color3.fromRGB(200, 220, 205)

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
	local existing = backs:GetChildren()
	local current: { Instance } = {}
	for _, child in existing do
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

function TableView.new(playerGui: PlayerGui, actions: Actions): TableView
	-- fond plein écran (sous les encoches), contenu dans la zone sûre
	local background = Instance.new("ScreenGui")
	background.Name = "DominoBackground"
	background.ResetOnSpawn = false
	background.ScreenInsets = Enum.ScreenInsets.None
	background.DisplayOrder = 0
	local felt = Instance.new("Frame")
	felt.Name = "Felt"
	felt.Size = UDim2.fromScale(1, 1)
	felt.BackgroundColor3 = TABLE_COLOR
	felt.BorderSizePixel = 0
	felt.Parent = background
	background.Parent = playerGui

	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoTable"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 1

	local status =
		newLabel(gui, "Status", UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.46, 0.075), Vector2.new(0.5, 0))

	local panels: { [GameClient.SeatPosition]: SeatPanel } = {
		left = newSeatPanel(
			gui,
			UDim2.fromScale(0.01, 0.12),
			UDim2.fromScale(0.14, 0.42),
			Vector2.zero,
			UDim2.fromScale(0.22, 0.45)
		),
		right = newSeatPanel(
			gui,
			UDim2.fromScale(0.99, 0.12),
			UDim2.fromScale(0.14, 0.42),
			Vector2.new(1, 0),
			UDim2.fromScale(0.22, 0.45)
		),
		top = newSeatPanel(
			gui,
			UDim2.fromScale(0.5, 0.1),
			UDim2.fromScale(0.3, 0.17),
			Vector2.new(0.5, 0),
			UDim2.fromScale(0.12, 0.9)
		),
	}

	-- chaîne posée, défilement horizontal
	local chainFrame = Instance.new("ScrollingFrame")
	chainFrame.Name = "Chain"
	chainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	chainFrame.Position = UDim2.fromScale(0.5, 0.43)
	chainFrame.Size = UDim2.fromScale(0.6, 0.27)
	chainFrame.BackgroundTransparency = 1
	chainFrame.BorderSizePixel = 0
	chainFrame.ScrollingDirection = Enum.ScrollingDirection.X
	chainFrame.AutomaticCanvasSize = Enum.AutomaticSize.X
	chainFrame.CanvasSize = UDim2.new()
	chainFrame.ScrollBarThickness = 6
	chainFrame.Parent = gui
	local chainLayout = Instance.new("UIListLayout")
	chainLayout.FillDirection = Enum.FillDirection.Horizontal
	chainLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	chainLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	chainLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chainLayout.Padding = UDim.new(0, 2)
	chainLayout.Parent = chainFrame

	local leftEnd =
		newLabel(gui, "LeftEnd", UDim2.fromScale(0.195, 0.43), UDim2.fromScale(0.04, 0.1), Vector2.new(1, 0.5))
	local rightEnd =
		newLabel(gui, "RightEnd", UDim2.fromScale(0.805, 0.43), UDim2.fromScale(0.04, 0.1), Vector2.new(0, 0.5))
	leftEnd.TextColor3 = TURN_COLOR
	rightEnd.TextColor3 = TURN_COLOR

	-- ma main et mes infos
	local handFrame = Instance.new("Frame")
	handFrame.Name = "Hand"
	handFrame.AnchorPoint = Vector2.new(0.5, 1)
	handFrame.Position = UDim2.fromScale(0.45, 0.98)
	handFrame.Size = UDim2.fromScale(0.7, 0.29)
	handFrame.BackgroundTransparency = 1
	handFrame.Parent = gui
	local hand = HandUI.new(handFrame, actions.onTileTap)

	local me = newLabel(gui, "Me", UDim2.fromScale(0.985, 0.79), UDim2.fromScale(0.15, 0.06), Vector2.new(1, 1))

	local passButton = newButton(
		gui,
		"Pass",
		"Passer",
		PASS_COLOR,
		UDim2.fromScale(0.985, 0.95),
		UDim2.fromScale(0.15, 0.14),
		Vector2.new(1, 1)
	)
	passButton.Visible = false
	passButton.Activated:Connect(actions.onPass)

	-- choix du côté quand un domino se pose aux deux bouts
	local choice = Instance.new("Frame")
	choice.Name = "SideChoice"
	choice.AnchorPoint = Vector2.new(0.5, 1)
	choice.Position = UDim2.fromScale(0.45, 0.68)
	choice.Size = UDim2.fromScale(0.42, 0.09)
	choice.BackgroundTransparency = 1
	choice.Visible = false
	choice.Parent = gui
	local leftChoice =
		newButton(choice, "Left", "", CHOICE_COLOR, UDim2.fromScale(0, 0), UDim2.fromScale(0.48, 1), Vector2.zero)
	local rightChoice =
		newButton(choice, "Right", "", CHOICE_COLOR, UDim2.fromScale(1, 0), UDim2.fromScale(0.48, 1), Vector2.new(1, 0))
	leftChoice.Activated:Connect(function()
		actions.onSideChoice("left")
	end)
	rightChoice.Activated:Connect(function()
		actions.onSideChoice("right")
	end)

	-- bandeau central (attente, fin de manche, fin de partie)
	local banner =
		newPanel(gui, "Banner", UDim2.fromScale(0.5, 0.43), UDim2.fromScale(0.56, 0.24), Vector2.new(0.5, 0.5))
	banner.ZIndex = 5
	banner.BackgroundTransparency = 0.15
	banner.Visible = false
	local bannerText = newLabel(banner, "Text", UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8))
	bannerText.ZIndex = 5

	gui.Parent = playerGui

	local chainTiles: { [string]: GuiObject } = {}
	local lastChain: { GameClient.PlacedTile } = {}

	local function renderChain(chain: { GameClient.PlacedTile }, lastSide: GameClient.Side?)
		lastChain = chain
		local h = math.max(8, math.floor(chainFrame.AbsoluteSize.Y * 0.42))
		local keep: { [string]: boolean } = {}
		for index, placed in chain do
			local key = `{placed.tileId}:{placed.left}:{placed.right}`
			keep[key] = true
			local isDouble = placed.left == placed.right
			local tile = chainTiles[key]
			if tile == nil then
				local created = DominoTile.create(placed.left, placed.right, isDouble, false).root
				created.Parent = chainFrame
				chainTiles[key] = created
				tile = created
			end
			local placedGui = tile :: GuiObject
			placedGui.LayoutOrder = index
			placedGui.Size = if isDouble then UDim2.fromOffset(h, h * 2) else UDim2.fromOffset(h * 2, h)
		end
		for key, tile in chainTiles do
			if not keep[key] then
				tile:Destroy()
				chainTiles[key] = nil
			end
		end
		-- garde visible le bout où l'on vient de jouer
		if lastSide then
			task.defer(function()
				local maxX = math.max(0, chainFrame.AbsoluteCanvasSize.X - chainFrame.AbsoluteWindowSize.X)
				chainFrame.CanvasPosition = Vector2.new(if lastSide == "left" then 0 else maxX, 0)
			end)
		end
	end

	chainFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		renderChain(lastChain, nil)
	end)

	local function render(model: GameClient.DisplayModel)
		for _, panel in panels do
			panel.frame.Visible = false
		end
		for _, opponent in model.opponents do
			local panel = panels[opponent.position]
			panel.frame.Visible = true
			panel.name.Text = opponent.name
			panel.info.Text = `{statusPrefix(opponent.status)}{roundsText(opponent.score)}`
			panel.stroke.Enabled = opponent.isCurrent
			setBackCount(panel.backs, opponent.handCount)
		end

		me.Text = `Toi · {roundsText(model.myScore)}`
		me.TextColor3 = if model.isMyTurn then TURN_COLOR else TEXT_COLOR

		renderChain(model.chain, model.lastPlacedSide)
		leftEnd.Text = if model.leftEnd then tostring(model.leftEnd) else ""
		rightEnd.Text = if model.rightEnd then tostring(model.rightEnd) else ""

		hand.render(model.hand, model.isMyTurn)
		passButton.Visible = model.canPass

		local sideChoice = model.sideChoice
		choice.Visible = sideChoice ~= nil
		if sideChoice then
			leftChoice.Text = `◀ sur le {sideChoice.leftEnd}`
			rightChoice.Text = `sur le {sideChoice.rightEnd} ▶`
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

	return { render = render }
end

return TableView
