--!strict
-- Carte du tutoriel : titre, texte, progression, « Suivant » et « Passer ».

local TutorialClient = require(script.Parent.TutorialClient)

local CARD = Color3.fromRGB(12, 28, 20)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local GOLD = Color3.fromRGB(240, 184, 30)
local DARK_TEXT = Color3.fromRGB(40, 24, 8)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local FONT = Font.fromEnum(Enum.Font.GothamBold)

export type Actions = {
	onNext: () -> (),
	onSkip: () -> (),
}

export type TutorialView = {
	render: (model: TutorialClient.TutorialModel) -> (),
}

local TutorialView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function newText(parent: Instance, position: UDim2, size: UDim2, color: Color3, maxSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.FontFace = FONT
	label.TextScaled = true
	label.TextWrapped = true
	label.TextColor3 = color
	label.Text = ""
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	label.Parent = parent
	return label
end

local function newButton(parent: Instance, text: string, color: Color3, textColor: Color3, position: UDim2): TextButton
	local button = Instance.new("TextButton")
	button.Position = position
	button.Size = UDim2.fromScale(0.36, 0.17)
	button.BackgroundColor3 = color
	button.BorderSizePixel = 0
	button.FontFace = FONT
	button.TextScaled = true
	button.TextColor3 = textColor
	button.Text = text
	addCorner(button, 0.25)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.2, 0)
	padding.PaddingBottom = UDim.new(0.2, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

function TutorialView.new(playerGui: PlayerGui, actions: Actions): TutorialView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoTutorial"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 6 -- au-dessus du menu (« Comment jouer ? »)
	gui.Enabled = false

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.42)
	card.Size = UDim2.fromScale(0.56, 0.42)
	card.BackgroundColor3 = CARD
	card.BackgroundTransparency = 0.04
	card.BorderSizePixel = 0
	addCorner(card, 0.07)
	local stroke = Instance.new("UIStroke")
	stroke.Color = GOLD
	stroke.Thickness = 2
	stroke.Parent = card
	card.Parent = gui

	local progress = newText(card, UDim2.fromScale(0.05, 0.05), UDim2.fromScale(0.9, 0.1), MUTED_TEXT, 22)
	local title = newText(card, UDim2.fromScale(0.05, 0.15), UDim2.fromScale(0.9, 0.16), GOLD, 36)
	local text = newText(card, UDim2.fromScale(0.06, 0.33), UDim2.fromScale(0.88, 0.38), TEXT_COLOR, 28)

	local skipButton = newButton(card, "Passer", BUTTON_COLOR, TEXT_COLOR, UDim2.fromScale(0.1, 0.77))
	local nextButton = newButton(card, "Suivant", GOLD, DARK_TEXT, UDim2.fromScale(0.54, 0.77))
	skipButton.Activated:Connect(actions.onSkip)
	nextButton.Activated:Connect(actions.onNext)

	gui.Parent = playerGui

	return {
		render = function(model: TutorialClient.TutorialModel)
			gui.Enabled = model.visible
			progress.Text = `Comment jouer · {model.index}/{model.total}`
			title.Text = model.title
			text.Text = model.text
			nextButton.Text = if model.isLast then "C'est parti !" else "Suivant"
		end,
	}
end

return TutorialView
