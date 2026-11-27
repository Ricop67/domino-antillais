--!strict
-- Roue de tchatche : bouton « Tchatche », puis 12 phrases créoles prédéfinies disposées en cercle.
-- Le serveur valide et limite ; ici, un délai entre deux phrases évite seulement les clics inutiles.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuickChat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("QuickChat"))

local BUTTON_COLOR = Color3.fromRGB(245, 238, 220)
local BUTTON_TEXT = Color3.fromRGB(40, 28, 16)
local MEANING_TEXT = Color3.fromRGB(110, 90, 70)
local OPEN_COLOR = Color3.fromRGB(240, 184, 30)
local BACKDROP = Color3.fromRGB(0, 0, 0)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local COOLDOWN_SECONDS = 2.5 -- comme le serveur (ChatService.MIN_INTERVAL)
local RADIUS_X, RADIUS_Y = 0.38, 0.36
local BUTTON_SIZE = UDim2.fromScale(0.17, 0.09)

export type QuickChatWheel = {
	setVisible: (visible: boolean) -> (),
}

local QuickChatWheel = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function newText(parent: Instance, text: string, position: UDim2, size: UDim2, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.FontFace = FONT
	label.TextScaled = true
	label.TextColor3 = color
	label.Text = text
	label.Parent = parent
	return label
end

-- hud : cadre de l'interface de jeu (le bouton y est placé) ; onPick reçoit l'identifiant de la phrase.
function QuickChatWheel.new(playerGui: PlayerGui, hud: Frame, onPick: (phraseId: string) -> ()): QuickChatWheel
	local openButton = Instance.new("TextButton")
	openButton.Name = "ChatButton"
	openButton.AnchorPoint = Vector2.new(1, 1)
	openButton.Position = UDim2.fromScale(0.985, 0.7)
	openButton.Size = UDim2.fromScale(0.15, 0.11)
	openButton.BackgroundColor3 = OPEN_COLOR
	openButton.BorderSizePixel = 0
	openButton.FontFace = FONT
	openButton.TextScaled = true
	openButton.TextColor3 = BUTTON_TEXT
	openButton.Text = "Tchatche"
	addCorner(openButton, 0.25)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.2, 0)
	padding.PaddingBottom = UDim.new(0.2, 0)
	padding.Parent = openButton
	openButton.Parent = hud

	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoQuickChat"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 3
	gui.Enabled = false

	local backdrop = Instance.new("TextButton") -- toucher à côté de la roue la ferme
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = BACKDROP
	backdrop.BackgroundTransparency = 0.45
	backdrop.BorderSizePixel = 0
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Parent = gui

	local cooldownUntil = 0
	local function close()
		gui.Enabled = false
	end

	local phrases = QuickChat.PHRASES
	for index, phrase in phrases do
		-- 12 boutons sur une ellipse, décalés d'un demi-pas pour être symétriques
		local angle = math.rad(90 + 15 - (index - 1) * (360 / #phrases))
		local button = Instance.new("TextButton")
		button.Name = phrase.id
		button.AnchorPoint = Vector2.new(0.5, 0.5)
		button.Position = UDim2.fromScale(0.5 + RADIUS_X * math.cos(angle), 0.45 - RADIUS_Y * math.sin(angle))
		button.Size = BUTTON_SIZE
		button.BackgroundColor3 = BUTTON_COLOR
		button.BorderSizePixel = 0
		button.Text = ""
		addCorner(button, 0.25)
		newText(button, phrase.text, UDim2.fromScale(0.05, 0.06), UDim2.fromScale(0.9, 0.55), BUTTON_TEXT)
		newText(button, phrase.meaning, UDim2.fromScale(0.05, 0.62), UDim2.fromScale(0.9, 0.32), MEANING_TEXT)
		button.Parent = gui
		button.Activated:Connect(function()
			if os.clock() < cooldownUntil then
				return
			end
			cooldownUntil = os.clock() + COOLDOWN_SECONDS
			close()
			onPick(phrase.id)
		end)
	end

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(0.5, 0.5)
	closeButton.Position = UDim2.fromScale(0.5, 0.45)
	closeButton.Size = UDim2.fromScale(0.12, 0.09)
	closeButton.BackgroundColor3 = OPEN_COLOR
	closeButton.BorderSizePixel = 0
	closeButton.FontFace = FONT
	closeButton.TextScaled = true
	closeButton.TextColor3 = BUTTON_TEXT
	closeButton.Text = "Fermer"
	addCorner(closeButton, 0.25)
	closeButton.Parent = gui

	backdrop.Activated:Connect(close)
	closeButton.Activated:Connect(close)
	openButton.Activated:Connect(function()
		gui.Enabled = not gui.Enabled
	end)

	gui.Parent = playerGui

	return {
		setVisible = function(visible: boolean)
			openButton.Visible = visible
			if not visible then
				close()
			end
		end,
	}
end

return QuickChatWheel
