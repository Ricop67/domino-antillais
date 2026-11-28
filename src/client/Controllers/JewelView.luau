--!strict
-- Écran « Bijoux » (paysage, mobile d'abord) : une carte par bijou en or, avec son avancement.
-- N'affiche que le JewelModel de JewelClient ; les clics repartent vers JewelClient.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JewelCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("JewelCatalog"))
local JewelClient = require(script.Parent.JewelClient)

local BACKDROP = Color3.fromRGB(6, 18, 12)
local PANEL = Color3.fromRGB(12, 28, 20)
local CARD = Color3.fromRGB(22, 44, 32)
local PREVIEW_BACK = Color3.fromRGB(16, 32, 24)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local GOLD = Color3.fromRGB(214, 172, 64)
local GOLD_BRIGHT = Color3.fromRGB(240, 184, 30)
local GOLD_TEXT = Color3.fromRGB(40, 24, 8)
local LOCKED = Color3.fromRGB(90, 98, 92)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local BAR_BACK = Color3.fromRGB(40, 56, 46)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local MAX_TEXT_SIZE = 34
local BEAD_COUNT = 12

export type Actions = {
	onTap: (jewelId: string) -> (),
	onClose: () -> (),
}

export type JewelView = {
	render: (model: JewelClient.JewelModel) -> (),
}

type Card = {
	stroke: UIStroke,
	button: TextButton,
	fill: Frame,
	gold: { GuiObject | UIStroke }, -- éléments dorés de l'aperçu (gris tant que verrouillé)
	color: Color3,
}

local JewelView = {}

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

-- Aperçu stylisé du bijou : anneau, grains ou jonc, et le petit domino s'il y en a un.
local function buildPreview(parent: Instance, jewel: JewelCatalog.Jewel): { GuiObject | UIStroke }
	local gold: { GuiObject | UIStroke } = {}
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.7, 0.7)
	ring.BackgroundTransparency = 1
	addCorner(ring, 0.5)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.Parent = ring
	ring.Parent = parent

	if jewel.style == "beads" then
		for index = 1, BEAD_COUNT do
			local angle = index / BEAD_COUNT * math.pi * 2
			local bead = Instance.new("Frame")
			bead.AnchorPoint = Vector2.new(0.5, 0.5)
			bead.Position = UDim2.fromScale(0.5 + 0.45 * math.cos(angle), 0.5 + 0.45 * math.sin(angle))
			bead.Size = UDim2.fromScale(0.17, 0.17)
			bead.BorderSizePixel = 0
			addCorner(bead, 0.5)
			bead.Parent = ring
			table.insert(gold, bead)
		end
	else
		-- jonc : anneaux épais ; maillons : un trait par rang
		for row = 1, jewel.rows do
			local band = Instance.new("Frame")
			band.AnchorPoint = Vector2.new(0.5, 0.5)
			band.Position = UDim2.fromScale(0.5, 0.5)
			local shrink = 1 - (row - 1) * 0.16
			band.Size = UDim2.fromScale(shrink, shrink)
			band.BackgroundTransparency = 1
			addCorner(band, 0.5)
			local stroke = Instance.new("UIStroke")
			stroke.Thickness = if jewel.style == "bangle" then 9 else 5
			stroke.Parent = band
			band.Parent = ring
			table.insert(gold, stroke)
		end
	end

	if jewel.charm then
		local charm = Instance.new("Frame")
		charm.Name = "Charm"
		charm.AnchorPoint = Vector2.new(0.5, 0)
		charm.Position = UDim2.fromScale(0.5, 0.92)
		charm.Size = UDim2.fromScale(0.16, 0.3)
		charm.BorderSizePixel = 0
		addCorner(charm, 0.2)
		charm.Parent = ring
		table.insert(gold, charm)
	end
	return gold
end

local function paint(gold: { GuiObject | UIStroke }, color: Color3)
	for _, element in gold do
		if element:IsA("UIStroke") then
			element.Color = color
		elseif element:IsA("GuiObject") then
			element.BackgroundColor3 = color
		end
	end
end

function JewelView.new(playerGui: PlayerGui, actions: Actions): JewelView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoJewels"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 7 -- au-dessus du menu (5) et du tutoriel (6), comme la boutique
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

	local title = newText(panel, "Title", "Bijoux en or · Récompenses", GOLD_BRIGHT)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Position = UDim2.fromScale(0.03, 0.03)
	title.Size = UDim2.fromScale(0.55, 0.1)

	local countLabel = newText(panel, "Count", "", GOLD)
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Position = UDim2.fromScale(0.55, 0.04)
	countLabel.Size = UDim2.fromScale(0.28, 0.08)

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.fromScale(0.985, 0.025)
	closeButton.Size = UDim2.fromScale(0.11, 0.1)
	closeButton.BorderSizePixel = 0
	closeButton.FontFace = FONT
	closeButton.TextScaled = true
	closeButton.Text = "Fermer"
	closeButton.BackgroundColor3 = BUTTON_COLOR
	closeButton.TextColor3 = TEXT_COLOR
	addCorner(closeButton, 0.25)
	closeButton.Parent = panel
	closeButton.Activated:Connect(actions.onClose)

	local messageLabel = newText(panel, "Message", "", TEXT_COLOR)
	messageLabel.Position = UDim2.fromScale(0.05, 0.89)
	messageLabel.Size = UDim2.fromScale(0.9, 0.08)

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

	local function buildCard(item: JewelClient.ItemView, order: number): Card?
		local jewel = JewelCatalog.get(item.id)
		if jewel == nil then
			return nil
		end
		local card = Instance.new("Frame")
		card.Name = item.id
		card.LayoutOrder = order
		card.Size = UDim2.fromScale(0.24, 0.96)
		card.BackgroundColor3 = CARD
		card.BorderSizePixel = 0
		addCorner(card, 0.06)
		local stroke = Instance.new("UIStroke")
		stroke.Color = GOLD
		stroke.Parent = card
		card.Parent = scroller

		local preview = Instance.new("Frame")
		preview.Name = "Preview"
		preview.Position = UDim2.fromScale(0.06, 0.04)
		preview.Size = UDim2.fromScale(0.88, 0.34)
		preview.BackgroundColor3 = PREVIEW_BACK
		preview.BorderSizePixel = 0
		addCorner(preview, 0.08)
		preview.Parent = card
		local rgb = jewel.color

		local name = newText(card, "Name", item.name, TEXT_COLOR)
		name.Position = UDim2.fromScale(0.05, 0.4)
		name.Size = UDim2.fromScale(0.9, 0.09)

		local condition = newText(card, "Condition", item.condition, GOLD)
		condition.Position = UDim2.fromScale(0.06, 0.5)
		condition.Size = UDim2.fromScale(0.88, 0.07)

		local description = newText(card, "Description", item.description, MUTED_TEXT)
		description.Position = UDim2.fromScale(0.06, 0.58)
		description.Size = UDim2.fromScale(0.88, 0.13)
		description.FontFace = Font.fromEnum(Enum.Font.Gotham)

		-- barre d'avancement
		local bar = Instance.new("Frame")
		bar.Name = "Progress"
		bar.Position = UDim2.fromScale(0.08, 0.73)
		bar.Size = UDim2.fromScale(0.84, 0.045)
		bar.BackgroundColor3 = BAR_BACK
		bar.BorderSizePixel = 0
		addCorner(bar, 0.5)
		bar.Parent = card
		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.BackgroundColor3 = GOLD_BRIGHT
		fill.BorderSizePixel = 0
		addCorner(fill, 0.5)
		fill.Parent = bar

		local button = Instance.new("TextButton")
		button.Name = "Wear"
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

		return {
			stroke = stroke,
			button = button,
			fill = fill,
			gold = buildPreview(preview, jewel),
			color = Color3.fromRGB(rgb[1], rgb[2], rgb[3]),
		}
	end

	local function render(model: JewelClient.JewelModel)
		gui.Enabled = model.open
		countLabel.Text = model.countText
		messageLabel.Text = model.message or ""
		for order, item in model.items do
			local card = cards[item.id]
			if card == nil then
				card = buildCard(item, order)
				if card == nil then
					continue
				end
				cards[item.id] = card
			end
			local locked = item.state == "locked"
			local worn = item.state == "worn"
			paint(card.gold, if locked then LOCKED else card.color)
			card.stroke.Thickness = if worn then 3 else 1
			card.stroke.Transparency = if worn then 0 else 0.6
			card.fill.Size = UDim2.fromScale(math.clamp(item.progress, 0, 1), 1)
			card.fill.Visible = item.progress > 0
			card.button.Text = item.buttonText
			if locked then
				card.button.BackgroundColor3 = LOCKED
				card.button.TextColor3 = MUTED_TEXT
			elseif worn then
				card.button.BackgroundColor3 = BUTTON_COLOR
				card.button.TextColor3 = TEXT_COLOR
			else
				card.button.BackgroundColor3 = GOLD_BRIGHT
				card.button.TextColor3 = GOLD_TEXT
			end
		end
	end

	gui.Parent = playerGui

	return { render = render }
end

return JewelView
