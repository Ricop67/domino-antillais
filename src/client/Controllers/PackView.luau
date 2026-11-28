--!strict
-- Ouverture d'un sac madras (booster gratuit, version A de la fiche) : le sac tremble, s'illumine, s'ouvre
-- (arrêt sur image, éclat), trois dominos jaillissent en tournant ; la couleur annonce la rareté
-- (blanc, bleu, violet, or), puis chaque domino se retourne et montre sa récompense.
-- Longue la première fois, courte ensuite. Jamais de révélation retardée pour pousser à racheter.

local TweenService = game:GetService("TweenService")

local MadrasBackground = require(script.Parent.MadrasBackground)
local PackClient = require(script.Parent.PackClient)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))

local BACKDROP = Color3.fromRGB(8, 8, 12)
local GOLD = Color3.fromRGB(240, 184, 30)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local TITLE_FONT = Font.fromEnum(Enum.Font.LuckiestGuy)
local RARITY_COLORS: { [string]: Color3 } = {
	common = Color3.fromRGB(235, 235, 235),
	rare = Color3.fromRGB(70, 150, 255),
	epic = Color3.fromRGB(170, 80, 230),
	legendary = Color3.fromRGB(255, 196, 40),
}

export type Actions = {
	onOpen: () -> (),
	onClose: () -> (),
}

export type PackView = {
	render: (model: PackClient.PackModel) -> (),
}

local PackView = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function newText(parent: Instance, text: string, color: Color3, position: UDim2, size: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = true
	label.Text = text
	label.Position = position
	label.Size = size
	label.Parent = parent
	return label
end

local function tween(instance: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?)
	TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad), props):Play()
end

function PackView.new(playerGui: PlayerGui, actions: Actions): PackView
	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoPacks"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 8
	gui.Enabled = false

	local backdrop = Instance.new("TextButton")
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = BACKDROP
	backdrop.BackgroundTransparency = 0.1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui

	local title = newText(gui, "Sac madras", GOLD, UDim2.fromScale(0.5, 0.08), UDim2.fromScale(0.5, 0.1))
	title.FontFace = TITLE_FONT
	local countLabel = newText(gui, "", MUTED_TEXT, UDim2.fromScale(0.5, 0.16), UDim2.fromScale(0.4, 0.05))
	local oddsLabel = newText(gui, "", MUTED_TEXT, UDim2.fromScale(0.5, 0.93), UDim2.fromScale(0.8, 0.045))
	local messageLabel = newText(gui, "", TEXT_COLOR, UDim2.fromScale(0.5, 0.86), UDim2.fromScale(0.8, 0.05))

	-- le sac : tissu madras noué d'une cordelette dorée
	local bag = Instance.new("Frame")
	bag.Name = "Bag"
	bag.AnchorPoint = Vector2.new(0.5, 0.5)
	bag.Position = UDim2.fromScale(0.5, 0.48)
	bag.Size = UDim2.fromScale(0.2, 0.36)
	bag.BorderSizePixel = 0
	addCorner(bag, 0.25)
	local glow = Instance.new("UIStroke")
	glow.Color = GOLD
	glow.Thickness = 2
	glow.Parent = bag
	bag.Parent = gui
	MadrasBackground.build(bag, ClothCatalog.get("soley"))
	local cord = Instance.new("Frame")
	cord.AnchorPoint = Vector2.new(0.5, 0.5)
	cord.Position = UDim2.fromScale(0.5, 0.2)
	cord.Size = UDim2.fromScale(0.8, 0.06)
	cord.BackgroundColor3 = GOLD
	cord.BorderSizePixel = 0
	cord.ZIndex = 3
	cord.Parent = bag

	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.ZIndex = 20
	flash.Parent = gui

	-- trois dominos : face cachée (couleur de rareté), puis la récompense
	type DominoCard = { frame: Frame, label: TextLabel, rarity: TextLabel, stroke: UIStroke }
	local dominoes: { DominoCard } = {}
	for index = 1, 3 do
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.48)
		frame.Size = UDim2.fromScale(0.15, 0.42)
		frame.BackgroundColor3 = Color3.fromRGB(244, 238, 222)
		frame.BorderSizePixel = 0
		frame.Visible = false
		frame.ZIndex = 5
		addCorner(frame, 0.1)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 4
		stroke.Parent = frame
		local rarity =
			newText(frame, "", Color3.fromRGB(40, 30, 20), UDim2.fromScale(0.5, 0.18), UDim2.fromScale(0.9, 0.14))
		rarity.ZIndex = 6
		local label =
			newText(frame, "", Color3.fromRGB(30, 24, 16), UDim2.fromScale(0.5, 0.6), UDim2.fromScale(0.9, 0.5))
		label.ZIndex = 6
		frame.Parent = gui
		dominoes[index] = { frame = frame, label = label, rarity = rarity, stroke = stroke }
	end

	local openButton = Instance.new("TextButton")
	openButton.AnchorPoint = Vector2.new(0.5, 0.5)
	openButton.Position = UDim2.fromScale(0.5, 0.78)
	openButton.Size = UDim2.fromScale(0.22, 0.09)
	openButton.BackgroundColor3 = GOLD
	openButton.TextColor3 = Color3.fromRGB(40, 24, 8)
	openButton.FontFace = FONT
	openButton.TextScaled = true
	openButton.BorderSizePixel = 0
	addCorner(openButton, 0.3)
	openButton.Parent = gui
	openButton.Activated:Connect(actions.onOpen)

	local closeButton = Instance.new("TextButton")
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.fromScale(0.98, 0.03)
	closeButton.Size = UDim2.fromScale(0.11, 0.08)
	closeButton.BackgroundColor3 = Color3.fromRGB(32, 62, 46)
	closeButton.TextColor3 = TEXT_COLOR
	closeButton.FontFace = FONT
	closeButton.TextScaled = true
	closeButton.Text = "Fermer"
	closeButton.BorderSizePixel = 0
	addCorner(closeButton, 0.3)
	closeButton.Parent = gui
	closeButton.Activated:Connect(actions.onClose)

	local token = 0
	local lastStage: PackClient.Stage = "idle"

	local function resetScene()
		bag.Visible = true
		bag.Rotation = 0
		bag.Size = UDim2.fromScale(0.2, 0.36)
		glow.Thickness = 2
		for _, domino in dominoes do
			domino.frame.Visible = false
		end
	end

	-- animation d'ouverture ; `long` : version complète (première fois)
	local function play(model: PackClient.PackModel)
		token += 1
		local current = token
		local scale = if model.long then 1 else 0.33
		local function wait(seconds: number): boolean
			task.wait(seconds * scale)
			return token == current
		end
		task.spawn(function()
			resetScene()
			-- le sac tremble de plus en plus, la lumière passe à travers le tissu
			for index = 1, 6 do
				tween(bag, 0.06, { Rotation = if index % 2 == 0 then 6 else -6 })
				tween(glow, 0.15, { Thickness = 2 + index * 1.5 })
				if not wait(0.15) then
					return
				end
			end
			tween(bag, 0.15, { Rotation = 0, Size = UDim2.fromScale(0.24, 0.42) }, Enum.EasingStyle.Back)
			if not wait(0.3) then
				return
			end
			-- il s'ouvre : éclat bref (0,05 s), gerbe de lumière
			flash.BackgroundTransparency = 0.2
			task.delay(0.05, function()
				flash.BackgroundTransparency = 1
			end)
			bag.Visible = false
			for index, domino in dominoes do
				local reward = model.rewards[index]
				local color = if reward then RARITY_COLORS[reward.rarity] else RARITY_COLORS.common
				domino.stroke.Color = color
				domino.frame.BackgroundColor3 = color
				domino.label.Text = ""
				domino.rarity.Text = ""
				domino.frame.Visible = true
				domino.frame.Position = UDim2.fromScale(0.5, 0.48)
				domino.frame.Rotation = 0
				tween(domino.frame, 0.4, {
					Position = UDim2.fromScale(0.5 + (index - 2) * 0.2, 0.46),
					Rotation = 360,
				}, Enum.EasingStyle.Back)
			end
			if not wait(1.0) then
				return
			end
			-- chaque domino se retourne (le meilleur au centre est révélé en dernier)
			for _, index in { 1, 3, 2 } do
				local domino = dominoes[index]
				local reward = model.rewards[index]
				tween(domino.frame, 0.12, { Size = UDim2.fromScale(0.01, 0.42) })
				if not wait(0.13) then
					return
				end
				domino.frame.BackgroundColor3 = Color3.fromRGB(244, 238, 222)
				if reward then
					domino.rarity.Text = PackClient.RARITY_NAMES[reward.rarity]
					domino.label.Text = reward.title
				end
				tween(domino.frame, 0.15, { Size = UDim2.fromScale(0.15, 0.42) }, Enum.EasingStyle.Back)
				if not wait(0.35) then
					return
				end
			end
		end)
	end

	local function render(model: PackClient.PackModel)
		gui.Enabled = model.open
		countLabel.Text = `Tu as {model.packsText} · un nouveau toutes les 3 parties`
		oddsLabel.Text = model.oddsText
		messageLabel.Text = model.message or ""
		openButton.Visible = model.stage ~= "revealing" and model.stage ~= "waiting"
		openButton.Text = if model.stage == "done" then "Ouvrir encore" else "Ouvrir"
		openButton.AutoButtonColor = model.canOpen
		openButton.BackgroundTransparency = if model.canOpen then 0 else 0.5
		if model.stage == "revealing" and lastStage ~= "revealing" then
			play(model)
		elseif model.stage == "idle" and lastStage ~= "idle" then
			token += 1
			resetScene()
		end
		lastStage = model.stage
	end

	gui.Parent = playerGui
	return { render = render }
end

return PackView
