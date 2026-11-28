--!strict
-- Écran « Coups finals » (paysage, mobile d'abord) : une carte par coup final, avec son personnage,
-- son prix ou « Choisir », et un bouton « Voir » qui le joue sur la table. N'affiche que le FinisherModel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local FinisherClient = require(script.Parent.FinisherClient)

local BACKDROP = Color3.fromRGB(6, 18, 12)
local PANEL = Color3.fromRGB(12, 28, 20)
local CARD = Color3.fromRGB(22, 44, 32)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local GOLD = Color3.fromRGB(214, 172, 64)
local COIN_COLOR = Color3.fromRGB(240, 184, 30)
local COIN_TEXT = Color3.fromRGB(40, 24, 8)
local ROBUX_COLOR = Color3.fromRGB(0, 166, 102)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local DISABLED_COLOR = Color3.fromRGB(70, 78, 72)
local EVENT_COLOR = Color3.fromRGB(150, 50, 170)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local TITLE_FONT = Font.fromEnum(Enum.Font.LuckiestGuy)
local MAX_TEXT_SIZE = 34

export type Actions = {
	onTap: (finisherId: string) -> (),
	onWatch: (finisherId: string) -> (),
	onClose: () -> (),
}

export type FinisherView = {
	render: (model: FinisherClient.FinisherModel) -> (),
}

type Card = { button: TextButton, stroke: UIStroke }

local FinisherView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function newText(parent: Instance, text: string, color: Color3, position: UDim2, size: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = true
	label.Text = text
	label.Position = position
	label.Size = size
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = MAX_TEXT_SIZE
	constraint.Parent = label
	label.Parent = parent
	return label
end

local function newButton(parent: Instance, text: string, position: UDim2, size: UDim2): TextButton
	local button = Instance.new("TextButton")
	button.Position = position
	button.Size = size
	button.BorderSizePixel = 0
	button.FontFace = FONT
	button.TextScaled = true
	button.Text = text
	button.BackgroundColor3 = BUTTON_COLOR
	button.TextColor3 = TEXT_COLOR
	addCorner(button, 0.25)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.18, 0)
	padding.PaddingBottom = UDim.new(0.18, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

function FinisherView.new(playerGui: PlayerGui, actions: Actions): FinisherView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoFinishers"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 7 -- comme la boutique et les bijoux
	gui.Enabled = false

	local backdrop = Instance.new("TextButton") -- bloque les clics vers le menu en dessous
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = BACKDROP
	backdrop.BackgroundTransparency = 0.25
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui

	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.94, 0.9)
	panel.BackgroundColor3 = PANEL
	panel.BorderSizePixel = 0
	addCorner(panel, 0.04)
	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = GOLD
	panelStroke.Thickness = 2
	panelStroke.Parent = panel
	panel.Parent = gui

	local title = newText(panel, "Coups finals", COIN_COLOR, UDim2.fromScale(0.03, 0.03), UDim2.fromScale(0.5, 0.1))
	title.FontFace = TITLE_FONT
	title.TextXAlignment = Enum.TextXAlignment.Left
	local coinsLabel = newText(panel, "", GOLD, UDim2.fromScale(0.55, 0.04), UDim2.fromScale(0.28, 0.08))
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Right
	local closeButton = newButton(panel, "Fermer", UDim2.fromScale(0.875, 0.025), UDim2.fromScale(0.11, 0.1))
	closeButton.Activated:Connect(actions.onClose)
	local messageLabel = newText(panel, "", TEXT_COLOR, UDim2.fromScale(0.05, 0.9), UDim2.fromScale(0.9, 0.08))

	local scroller = Instance.new("ScrollingFrame")
	scroller.Position = UDim2.fromScale(0.02, 0.15)
	scroller.Size = UDim2.fromScale(0.96, 0.74)
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.X
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.X
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = 6
	scroller.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0.015, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = scroller

	local cards: { [string]: Card } = {}

	local function buildCard(item: FinisherClient.ItemView, order: number): Card
		local entry = FinisherCatalog.get(item.id)
		local rgb = entry.color
		local accent = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		local card = Instance.new("Frame")
		card.Name = item.id
		card.LayoutOrder = order
		card.Size = UDim2.fromScale(0.25, 0.96)
		card.BackgroundColor3 = CARD
		card.BorderSizePixel = 0
		addCorner(card, 0.06)
		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Parent = card
		card.Parent = scroller

		-- en-tête : onomatopée géante dans la couleur du coup final
		local banner = Instance.new("Frame")
		banner.Position = UDim2.fromScale(0.06, 0.04)
		banner.Size = UDim2.fromScale(0.88, 0.26)
		banner.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
		banner.BorderSizePixel = 0
		addCorner(banner, 0.1)
		banner.Parent = card
		local word = newText(banner, entry.words[1], accent, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8))
		word.FontFace = TITLE_FONT
		word.Rotation = -4
		local wordStroke = Instance.new("UIStroke")
		wordStroke.Color = Color3.fromRGB(20, 12, 6)
		wordStroke.Thickness = 2
		wordStroke.Parent = word
		local eventText = item.eventText
		if eventText then
			local tag = newText(card, eventText, TEXT_COLOR, UDim2.fromScale(0.55, 0.02), UDim2.fromScale(0.42, 0.07))
			tag.BackgroundColor3 = EVENT_COLOR
			tag.BackgroundTransparency = 0
			tag.ZIndex = 3
			addCorner(tag, 0.3)
		end

		newText(card, item.name, TEXT_COLOR, UDim2.fromScale(0.05, 0.32), UDim2.fromScale(0.9, 0.09))
		newText(card, item.character, GOLD, UDim2.fromScale(0.05, 0.41), UDim2.fromScale(0.9, 0.06))
		local description =
			newText(card, item.description, MUTED_TEXT, UDim2.fromScale(0.06, 0.48), UDim2.fromScale(0.88, 0.2))
		description.FontFace = Font.fromEnum(Enum.Font.Gotham)

		local watch = newButton(card, "Voir ▶", UDim2.fromScale(0.08, 0.7), UDim2.fromScale(0.84, 0.11))
		watch.Activated:Connect(function()
			actions.onWatch(item.id)
		end)
		local button = newButton(card, "", UDim2.fromScale(0.08, 0.83), UDim2.fromScale(0.84, 0.13))
		button.Activated:Connect(function()
			actions.onTap(item.id)
		end)
		return { button = button, stroke = stroke }
	end

	local function render(model: FinisherClient.FinisherModel)
		gui.Enabled = model.open
		coinsLabel.Text = model.coinsText
		messageLabel.Text = model.message or ""
		for order, item in model.items do
			local card = cards[item.id]
			if card == nil then
				card = buildCard(item, order)
				cards[item.id] = card
			end
			card.button.Text = item.buttonText
			card.stroke.Thickness = if item.state == "equipped" then 3 else 1
			local color, textColor = DISABLED_COLOR, MUTED_TEXT
			if item.state == "owned" then
				color, textColor = BUTTON_COLOR, TEXT_COLOR
			elseif item.state == "buyCoins" then
				color, textColor = COIN_COLOR, COIN_TEXT
			elseif item.state == "buyRobux" then
				color, textColor = ROBUX_COLOR, TEXT_COLOR
			elseif item.state == "eventOnly" then
				color, textColor = EVENT_COLOR, TEXT_COLOR
			end
			card.button.BackgroundColor3 = color
			card.button.TextColor3 = textColor
		end
	end

	gui.Parent = playerGui
	return { render = render }
end

return FinisherView
