--!strict
-- Écran de la boutique (paysage, mobile d'abord) : une carte par nappe avec son aperçu madras.
-- N'affiche que le ShopModel de ShopClient ; les clics repartent vers ShopClient.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local MadrasBackground = require(script.Parent.MadrasBackground)
local ShopClient = require(script.Parent.ShopClient)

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
local BADGE_COLOR = Color3.fromRGB(196, 28, 40)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local MAX_TEXT_SIZE = 34

export type Actions = {
	onTap: (clothId: string) -> (),
	onClose: () -> (),
}

export type ShopView = {
	render: (model: ShopClient.ShopModel) -> (),
}

type Card = {
	button: TextButton,
	stroke: UIStroke,
}

local ShopView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function newText(parent: Instance, name: string, text: string, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = true
	label.Text = text
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = MAX_TEXT_SIZE
	constraint.Parent = label
	label.Parent = parent
	return label
end

local function styleButton(button: TextButton, color: Color3, textColor: Color3)
	button.BackgroundColor3 = color
	button.TextColor3 = textColor
end

function ShopView.new(playerGui: PlayerGui, actions: Actions): ShopView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoShop"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 7 -- au-dessus du menu (5) et du tutoriel (6)
	gui.Enabled = false

	local backdrop = Instance.new("TextButton") -- bloque les clics vers le menu en dessous
	backdrop.Name = "Backdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = BACKDROP
	backdrop.BackgroundTransparency = 0.25
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.92, 0.88)
	panel.BackgroundColor3 = PANEL
	panel.BorderSizePixel = 0
	addCorner(panel, 0.04)
	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = GOLD
	panelStroke.Thickness = 2
	panelStroke.Parent = panel
	panel.Parent = gui

	local title = newText(panel, "Title", "Boutique · Nappes madras", COIN_COLOR)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Position = UDim2.fromScale(0.03, 0.03)
	title.Size = UDim2.fromScale(0.55, 0.1)

	local coinsLabel = newText(panel, "Coins", "", GOLD)
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Right
	coinsLabel.Position = UDim2.fromScale(0.55, 0.04)
	coinsLabel.Size = UDim2.fromScale(0.28, 0.08)

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.fromScale(0.985, 0.025)
	closeButton.Size = UDim2.fromScale(0.11, 0.1)
	closeButton.BorderSizePixel = 0
	closeButton.FontFace = FONT
	closeButton.TextScaled = true
	closeButton.Text = "Fermer"
	styleButton(closeButton, BUTTON_COLOR, TEXT_COLOR)
	addCorner(closeButton, 0.25)
	closeButton.Parent = panel
	closeButton.Activated:Connect(actions.onClose)

	local messageLabel = newText(panel, "Message", "", TEXT_COLOR)
	messageLabel.Position = UDim2.fromScale(0.05, 0.89)
	messageLabel.Size = UDim2.fromScale(0.9, 0.08)

	-- cartes en ligne, défilement horizontal (doigt sur mobile)
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Items"
	scroller.Position = UDim2.fromScale(0.02, 0.15)
	scroller.Size = UDim2.fromScale(0.96, 0.72)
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

	local function buildCard(item: ShopClient.ItemView, order: number): Card
		local card = Instance.new("Frame")
		card.Name = item.id
		card.LayoutOrder = order
		card.Size = UDim2.fromScale(0.27, 0.96)
		card.BackgroundColor3 = CARD
		card.BorderSizePixel = 0
		addCorner(card, 0.06)
		local stroke = Instance.new("UIStroke")
		stroke.Color = GOLD
		stroke.Thickness = if item.featured then 3 else 1
		stroke.Transparency = if item.featured then 0 else 0.6
		stroke.Parent = card
		card.Parent = scroller

		local preview = Instance.new("Frame")
		preview.Name = "Preview"
		preview.Position = UDim2.fromScale(0.06, 0.05)
		preview.Size = UDim2.fromScale(0.88, 0.42)
		preview.BorderSizePixel = 0
		addCorner(preview, 0.08)
		preview.Parent = card
		MadrasBackground.build(preview, ClothCatalog.get(item.id))

		local badge = item.badge
		if badge then
			local badgeLabel = newText(card, "Badge", badge, TEXT_COLOR)
			badgeLabel.BackgroundColor3 = if item.featured then BADGE_COLOR else BUTTON_COLOR
			badgeLabel.BackgroundTransparency = 0
			badgeLabel.Position = UDim2.fromScale(0.03, 0.02)
			badgeLabel.Size = UDim2.fromScale(0.6, 0.09)
			badgeLabel.ZIndex = 3
			addCorner(badgeLabel, 0.3)
		end

		local name = newText(card, "Name", item.name, TEXT_COLOR)
		name.Position = UDim2.fromScale(0.05, 0.5)
		name.Size = UDim2.fromScale(0.9, 0.1)

		local description = newText(card, "Description", item.description, MUTED_TEXT)
		description.Position = UDim2.fromScale(0.06, 0.61)
		description.Size = UDim2.fromScale(0.88, 0.17)
		description.FontFace = Font.fromEnum(Enum.Font.Gotham)

		local button = Instance.new("TextButton")
		button.Name = "Buy"
		button.Position = UDim2.fromScale(0.08, 0.81)
		button.Size = UDim2.fromScale(0.84, 0.14)
		button.BorderSizePixel = 0
		button.FontFace = FONT
		button.TextScaled = true
		addCorner(button, 0.25)
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0.18, 0)
		padding.PaddingBottom = UDim.new(0.18, 0)
		padding.Parent = button
		button.Parent = card
		button.Activated:Connect(function()
			actions.onTap(item.id)
		end)

		return { button = button, stroke = stroke }
	end

	local function render(model: ShopClient.ShopModel)
		gui.Enabled = model.open
		coinsLabel.Text = model.coinsText
		messageLabel.Text = model.message or ""
		for order, item in model.items do
			local card = cards[item.id]
			if card == nil then
				card = buildCard(item, order)
				cards[item.id] = card
			end
			local button = card.button
			button.Text = item.buttonText
			if item.state == "owned" then
				styleButton(button, BUTTON_COLOR, TEXT_COLOR)
			elseif item.state == "buyCoins" then
				styleButton(button, COIN_COLOR, COIN_TEXT)
			elseif item.state == "buyRobux" then
				styleButton(button, ROBUX_COLOR, TEXT_COLOR)
			else -- déjà posée, pas assez de pièces, ou bientôt
				styleButton(button, DISABLED_COLOR, MUTED_TEXT)
			end
		end
	end

	gui.Parent = playerGui

	return { render = render }
end

return ShopView
