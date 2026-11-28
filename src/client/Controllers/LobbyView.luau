--!strict
-- Écran du salon : menu (Jouer, table privée) par-dessus la table, code de la table privée,
-- bouton « Lancer avec des bots » pour le créateur. N'affiche que le LobbyModel de LobbyClient.

local LobbyClient = require(script.Parent.LobbyClient)

local BACKDROP = Color3.fromRGB(6, 18, 12)
local CARD = Color3.fromRGB(12, 28, 20)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local PLAY_COLOR = Color3.fromRGB(240, 184, 30)
local PLAY_TEXT = Color3.fromRGB(40, 24, 8)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local ERROR_COLOR = Color3.fromRGB(255, 140, 120)
local GOLD = Color3.fromRGB(214, 172, 64)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local MAX_TEXT_SIZE = 40

export type Actions = {
	onPlay: () -> (),
	onCreatePrivate: () -> (),
	onJoinPrivate: (typed: string) -> (),
	onStart: () -> (),
	onHowToPlay: () -> (),
	onShop: () -> (),
	onJewels: () -> (),
	onFinishers: () -> (),
	onPacks: () -> (),
}

export type LobbyView = {
	render: (model: LobbyClient.LobbyModel) -> (),
	setProfileText: (text: string) -> (),
	setJewelsNew: (isNew: boolean) -> (), -- étiquette « Nouveau ! » sur le bouton Bijoux
	setSuppressed: (hidden: boolean) -> (), -- cache le menu (aperçu d'un coup final sur la table)
	setPacks: (count: number) -> (), -- sacs madras à ouvrir (étiquette sur le bouton)
}

local LobbyView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function styleText(object: TextLabel | TextButton | TextBox, color: Color3?)
	object.FontFace = FONT
	object.TextColor3 = color or TEXT_COLOR
	object.TextScaled = true
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = MAX_TEXT_SIZE
	constraint.Parent = object
end

local function newLabel(parent: Instance, text: string, position: UDim2, size: UDim2, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = position
	label.Size = size
	label.Text = text
	styleText(label, color)
	label.Parent = parent
	return label
end

local function newButton(
	parent: Instance,
	text: string,
	color: Color3,
	position: UDim2,
	size: UDim2,
	textColor: Color3?
): TextButton
	local button = Instance.new("TextButton")
	button.AnchorPoint = Vector2.new(0.5, 0)
	button.Position = position
	button.Size = size
	button.BackgroundColor3 = color
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Text = text
	styleText(button, textColor)
	addCorner(button, 0.2)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.18, 0)
	padding.PaddingBottom = UDim.new(0.18, 0)
	padding.PaddingLeft = UDim.new(0.05, 0)
	padding.PaddingRight = UDim.new(0.05, 0)
	padding.Parent = button
	button.Parent = parent
	return button
end

function LobbyView.new(playerGui: PlayerGui, actions: Actions): LobbyView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoLobby"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 5

	-- Menu ---------------------------------------------------------------
	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.Size = UDim2.fromScale(1, 1)
	menu.BackgroundColor3 = BACKDROP
	menu.BackgroundTransparency = 0.3
	menu.BorderSizePixel = 0
	menu.Parent = gui

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(0.5, 0.86)
	card.BackgroundColor3 = CARD
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	addCorner(card, 0.06)
	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = GOLD
	cardStroke.Thickness = 2
	cardStroke.Parent = card
	card.Parent = menu

	newLabel(card, "Domino Antillais", UDim2.fromScale(0.5, 0.04), UDim2.fromScale(0.9, 0.13), PLAY_COLOR)
	newLabel(
		card,
		"Martinique · 3 joueurs · premier à 3 manches",
		UDim2.fromScale(0.5, 0.17),
		UDim2.fromScale(0.9, 0.06),
		MUTED_TEXT
	)

	local playButton =
		newButton(card, "Jouer", PLAY_COLOR, UDim2.fromScale(0.5, 0.25), UDim2.fromScale(0.7, 0.15), PLAY_TEXT)
	playButton.Activated:Connect(actions.onPlay)

	local howToButton = Instance.new("TextButton")
	howToButton.Name = "HowToPlay"
	howToButton.Position = UDim2.fromScale(0.02, 0.03)
	howToButton.Size = UDim2.fromScale(0.18, 0.08)
	howToButton.BackgroundColor3 = BUTTON_COLOR
	howToButton.BorderSizePixel = 0
	howToButton.Text = "Comment jouer ?"
	styleText(howToButton, MUTED_TEXT)
	addCorner(howToButton, 0.3)
	howToButton.Parent = menu
	howToButton.Activated:Connect(actions.onHowToPlay)

	-- boutique : en haut à droite, en or pour attirer l'œil, avec une petite étiquette
	local shopButton = Instance.new("TextButton")
	shopButton.Name = "Shop"
	shopButton.AnchorPoint = Vector2.new(1, 0)
	shopButton.Position = UDim2.fromScale(0.98, 0.03)
	shopButton.Size = UDim2.fromScale(0.18, 0.08)
	shopButton.BackgroundColor3 = PLAY_COLOR
	shopButton.BorderSizePixel = 0
	shopButton.Text = "Boutique"
	styleText(shopButton, PLAY_TEXT)
	addCorner(shopButton, 0.3)
	shopButton.Parent = menu
	shopButton.Activated:Connect(actions.onShop)
	local shopTag = Instance.new("TextLabel")
	shopTag.Name = "Tag"
	shopTag.AnchorPoint = Vector2.new(0.5, 0.5)
	shopTag.Position = UDim2.fromScale(0.92, 0.05)
	shopTag.Size = UDim2.fromScale(0.5, 0.55)
	shopTag.Rotation = 8
	shopTag.BackgroundColor3 = Color3.fromRGB(196, 28, 40)
	shopTag.BorderSizePixel = 0
	shopTag.Text = "Nouveau !"
	styleText(shopTag)
	addCorner(shopTag, 0.4)
	shopTag.Parent = shopButton

	-- bijoux en or (récompenses d'exploits) : sous la boutique
	local jewelsButton = Instance.new("TextButton")
	jewelsButton.Name = "Jewels"
	jewelsButton.AnchorPoint = Vector2.new(1, 0)
	jewelsButton.Position = UDim2.fromScale(0.98, 0.13)
	jewelsButton.Size = UDim2.fromScale(0.18, 0.08)
	jewelsButton.BackgroundColor3 = BUTTON_COLOR
	jewelsButton.BorderSizePixel = 0
	jewelsButton.Text = "Bijoux en or"
	styleText(jewelsButton, PLAY_COLOR)
	addCorner(jewelsButton, 0.3)
	local jewelsStroke = Instance.new("UIStroke")
	jewelsStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	jewelsStroke.Color = GOLD
	jewelsStroke.Thickness = 2
	jewelsStroke.Parent = jewelsButton
	jewelsButton.Parent = menu
	jewelsButton.Activated:Connect(actions.onJewels)
	-- coups finals : sous les bijoux
	local finishersButton = jewelsButton:Clone()
	finishersButton.Name = "Finishers"
	finishersButton.Position = UDim2.fromScale(0.98, 0.23)
	finishersButton.Text = "Coups finals"
	finishersButton.Parent = menu
	finishersButton.Activated:Connect(actions.onFinishers)
	-- sacs madras (gratuits) : sous les coups finals, avec le nombre de sacs à ouvrir
	local packsButton = jewelsButton:Clone()
	packsButton.Name = "Packs"
	packsButton.Position = UDim2.fromScale(0.98, 0.33)
	packsButton.Text = "Sacs madras"
	packsButton.Parent = menu
	packsButton.Activated:Connect(actions.onPacks)
	local packsTag = shopTag:Clone()
	packsTag.Visible = false
	packsTag.Parent = packsButton
	local jewelsTag = shopTag:Clone()
	jewelsTag.Visible = false
	jewelsTag.Parent = jewelsButton

	-- pièces et victoires (données sauvegardées)
	local profileLabel = newLabel(card, "", UDim2.fromScale(0.5, 0.415), UDim2.fromScale(0.9, 0.06), GOLD)

	newLabel(card, "Table privée entre amis", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.9, 0.06), MUTED_TEXT)
	local createButton =
		newButton(card, "Créer une table", BUTTON_COLOR, UDim2.fromScale(0.5, 0.58), UDim2.fromScale(0.7, 0.11))
	createButton.Activated:Connect(actions.onCreatePrivate)

	local codeBox = Instance.new("TextBox")
	codeBox.Name = "Code"
	codeBox.AnchorPoint = Vector2.new(0, 0)
	codeBox.Position = UDim2.fromScale(0.15, 0.73)
	codeBox.Size = UDim2.fromScale(0.33, 0.11)
	codeBox.BackgroundColor3 = Color3.fromRGB(245, 240, 225)
	codeBox.BorderSizePixel = 0
	codeBox.ClearTextOnFocus = false
	codeBox.PlaceholderText = "CODE"
	codeBox.PlaceholderColor3 = Color3.fromRGB(140, 130, 110)
	codeBox.Text = ""
	styleText(codeBox, Color3.fromRGB(30, 30, 30))
	addCorner(codeBox, 0.2)
	codeBox.Parent = card

	local joinButton =
		newButton(card, "Rejoindre", BUTTON_COLOR, UDim2.fromScale(0.68, 0.73), UDim2.fromScale(0.34, 0.11))
	joinButton.Activated:Connect(function()
		actions.onJoinPrivate(codeBox.Text)
	end)
	codeBox.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			actions.onJoinPrivate(codeBox.Text)
		end
	end)

	local errorLabel = newLabel(card, "", UDim2.fromScale(0.5, 0.87), UDim2.fromScale(0.9, 0.08), ERROR_COLOR)

	-- Table privée : code à partager et lancement ----------------------
	local badge = Instance.new("Frame")
	badge.Name = "PrivateBadge"
	badge.Position = UDim2.fromScale(0.01, 0.01)
	badge.Size = UDim2.fromScale(0.24, 0.08)
	badge.BackgroundColor3 = CARD
	badge.BackgroundTransparency = 0.15
	badge.BorderSizePixel = 0
	badge.Visible = false
	addCorner(badge, 0.2)
	badge.Parent = gui
	local badgeText = newLabel(badge, "", UDim2.fromScale(0.5, 0.1), UDim2.fromScale(0.92, 0.8), GOLD)

	local startButton = newButton(
		gui,
		"Lancer avec des bots",
		PLAY_COLOR,
		UDim2.fromScale(0.5, 0.56),
		UDim2.fromScale(0.32, 0.1),
		PLAY_TEXT
	)
	startButton.Visible = false
	startButton.Activated:Connect(actions.onStart)

	gui.Parent = playerGui

	local function render(model: LobbyClient.LobbyModel)
		menu.Visible = model.screen == "menu"
		for _, button in { playButton, createButton, joinButton, startButton } do
			button.Active = not model.busy
			button.AutoButtonColor = not model.busy
			button.TextTransparency = if model.busy then 0.5 else 0
		end
		errorLabel.Text = model.errorText or ""

		local code = model.code
		badge.Visible = model.isPrivate and code ~= nil
		badgeText.Text = if code then `Table privée · Code {code}` else ""
		startButton.Visible = model.canStart
	end

	return {
		render = render,
		setProfileText = function(text: string)
			profileLabel.Text = text
		end,
		setJewelsNew = function(isNew: boolean)
			jewelsTag.Visible = isNew
		end,
		setSuppressed = function(hidden: boolean)
			gui.Enabled = not hidden
		end,
		setPacks = function(count: number)
			packsTag.Visible = count > 0
			packsTag.Text = `{count} à ouvrir`
		end,
	}
end

return LobbyView
