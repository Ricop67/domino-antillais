--!strict
-- Écran de jeu, paysage, mobile d'abord. Interface 2D (état, panneaux, ma main, boutons, réglages)
-- par-dessus une table 2D (Board2D) ou 3D (Board3D), selon le réglage d'affichage.
-- N'affiche que le DisplayModel calculé par GameClient ; aucune règle ici.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Board2D = require(script.Parent.Board2D)
local Board3D = require(script.Parent.Board3D)
local ClientSettings = require(script.Parent.ClientSettings)
local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local DominoTile = require(script.Parent.DominoTile)
local Finisher = require(script.Parent.Finisher)
local GameClient = require(script.Parent.GameClient)
local HandUI = require(script.Parent.HandUI)

local PANEL_COLOR = Color3.fromRGB(12, 28, 20)
local TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local MUTED_TEXT = Color3.fromRGB(205, 222, 210)
local TURN_COLOR = Color3.fromRGB(255, 196, 0)
local PASS_COLOR = Color3.fromRGB(196, 58, 46)
local BUTTON_COLOR = Color3.fromRGB(32, 62, 46)
local LEFT_CHOICE = Color3.fromRGB(0, 186, 230)
local RIGHT_CHOICE = Color3.fromRGB(226, 70, 168)
local FONT = Font.fromEnum(Enum.Font.GothamBold)
local STATUS_REFRESH_SECONDS = 0.2
local TOAST_SECONDS = 5
local MAX_TEXT_SIZE = 32

-- En 3D, les dominos des adversaires sont debout sur la table : panneaux réduits au nom.
local SIDE_PANEL_SIZE = { full = UDim2.fromScale(0.14, 0.42), compact = UDim2.fromScale(0.14, 0.15) }
local TOP_PANEL_SIZE = { full = UDim2.fromScale(0.3, 0.17), compact = UDim2.fromScale(0.22, 0.09) }

local SHAKE_LABELS: { [ClientSettings.ShakeLevel]: string } = {
	strong = "forte",
	soft = "douce",
	off = "aucune",
}

export type Actions = {
	onTileTap: (tileId: number, power: number) -> (),
	onSideChoice: (side: GameClient.Side) -> (),
	onPass: () -> (),
	getStatusText: () -> string,
	onLeave: () -> (), -- quitter la table (retour au menu)
	getOwnedCloths: () -> { [string]: boolean }, -- nappes possédées (bouton « Nappe »)
}

export type Options = {
	settings: ClientSettings.Settings,
	onTileLanded: (isMine: boolean, power: number) -> (),
	-- coup final réussi : la table casse ; withSound = false quand la bande-son du coup final joue déjà
	onTableBreak: (isMine: boolean, withSound: boolean) -> (),
	playFinisherSound: (name: string) -> (),
	sendLook: (yaw: number, pitch: number) -> (), -- où je regarde (table 3D), envoyé au serveur
}

export type TableView = {
	render: (model: GameClient.DisplayModel) -> (),
	applyShake: (dx: number, dy: number) -> (),
	showToast: (text: string) -> (),
	-- bulle de tchatche à côté du joueur qui parle (seat = siège côté serveur)
	showChatBubble: (seat: number, text: string, seconds: number) -> (),
	hud: Frame, -- cadre de l'interface de jeu (pour y ajouter des boutons)
	-- joue un coup final en aperçu sur la table 3D ; false si impossible (2D, partie en cours…)
	previewFinisher: (finisherId: string, onDone: () -> ()) -> boolean,
	-- un autre joueur de la table tourne la tête (siège côté serveur, degrés)
	applyLook: (seat: number, yaw: number, pitch: number) -> (),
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

-- Panneau réduit (3D) : nom et infos occupent tout le cadre.
local function setPanelCompact(panel: SeatPanel, compact: boolean, sizes: { full: UDim2, compact: UDim2 })
	panel.frame.Size = if compact then sizes.compact else sizes.full
	panel.backs.Visible = not compact
	panel.name.Position = UDim2.fromScale(0.05, if compact then 0.06 else 0.03)
	panel.name.Size = UDim2.fromScale(0.9, if compact then 0.5 else 0.22)
	panel.info.Position = UDim2.fromScale(0.05, if compact then 0.56 else 0.25)
	panel.info.Size = UDim2.fromScale(0.9, if compact then 0.38 else 0.15)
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

	local gui = Instance.new("ScreenGui")
	gui.Name = "DominoTable"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 1

	-- tout le contenu dans un cadre : en 2D, c'est lui qui tremble au claquer
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.Parent = gui

	local statusPanel =
		newPanel(content, "StatusPanel", UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.46, 0.08), Vector2.new(0.5, 0))
	local status = newLabel(statusPanel, "Status", UDim2.fromScale(0.04, 0.1), UDim2.fromScale(0.92, 0.8))

	-- bouts de la chaîne en 3D, au-dessus de ma main à gauche (en 2D, ils sont écrits sur le tapis)
	local ends = newLabel(content, "Ends", UDim2.fromScale(0.09, 0.685), UDim2.fromScale(0.14, 0.05), Vector2.new(0, 1))
	ends.TextXAlignment = Enum.TextXAlignment.Left
	ends.TextColor3 = MUTED_TEXT
	ends.TextStrokeTransparency = 0.4

	local panels: { [GameClient.SeatPosition]: SeatPanel } = {
		left = newSeatPanel(
			content,
			UDim2.fromScale(0.01, 0.12),
			SIDE_PANEL_SIZE.full,
			Vector2.zero,
			UDim2.fromScale(0.22, 0.45)
		),
		right = newSeatPanel(
			content,
			UDim2.fromScale(0.99, 0.12),
			SIDE_PANEL_SIZE.full,
			Vector2.new(1, 0),
			UDim2.fromScale(0.22, 0.45)
		),
		top = newSeatPanel(
			content,
			UDim2.fromScale(0.5, 0.1),
			TOP_PANEL_SIZE.full,
			Vector2.new(0.5, 0),
			UDim2.fromScale(0.12, 0.9)
		),
	}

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
	-- Coup final : jauge au-dessus de ma main ; toucher son dernier domino arrête le curseur.
	local gauge = newPanel(
		content,
		"FinisherGauge",
		UDim2.fromScale(0.45, 0.675),
		UDim2.fromScale(0.5, 0.11),
		Vector2.new(0.5, 1),
		0.15
	)
	gauge.ZIndex = 3
	gauge.Visible = false
	local gaugeStroke = Instance.new("UIStroke")
	gaugeStroke.Color = TURN_COLOR
	gaugeStroke.Thickness = 2
	gaugeStroke.Parent = gauge
	local gaugeTitle = newLabel(gauge, "Title", UDim2.fromScale(0.03, 0.04), UDim2.fromScale(0.94, 0.42))
	gaugeTitle.Text = "COUP FINAL ! Touche ton domino dans l'or"
	gaugeTitle.TextColor3 = TURN_COLOR
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromScale(0.04, 0.55)
	track.Size = UDim2.fromScale(0.92, 0.32)
	track.BackgroundColor3 = Color3.fromRGB(40, 30, 24)
	track.BorderSizePixel = 0
	addCorner(track, 0.5)
	track.Parent = gauge
	local goldZone = Instance.new("Frame")
	goldZone.Name = "Gold"
	goldZone.Position = UDim2.fromScale(Finisher.ZONE_MIN, 0)
	goldZone.Size = UDim2.fromScale(Finisher.ZONE_MAX - Finisher.ZONE_MIN, 1)
	goldZone.BackgroundColor3 = Color3.fromRGB(240, 184, 30)
	goldZone.BorderSizePixel = 0
	goldZone.Parent = track
	local cursor = Instance.new("Frame")
	cursor.Name = "Cursor"
	cursor.AnchorPoint = Vector2.new(0.5, 0.5)
	cursor.Position = UDim2.fromScale(0, 0.5)
	cursor.Size = UDim2.fromScale(0.025, 1.6)
	cursor.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	cursor.BorderSizePixel = 0
	addCorner(cursor, 0.4)
	cursor.Parent = track
	local gaugeStart: number? = nil
	local gaugeConnection: RBXScriptConnection? = nil

	local function setGauge(active: boolean)
		if active == (gaugeStart ~= nil) then
			return
		end
		gauge.Visible = active
		local connection = gaugeConnection
		if connection then
			connection:Disconnect()
			gaugeConnection = nil
		end
		if active then
			local started = os.clock()
			gaugeStart = started
			gaugeConnection = RunService.RenderStepped:Connect(function()
				cursor.Position = UDim2.fromScale(Finisher.value(os.clock() - started), 0.5)
			end)
		else
			gaugeStart = nil
		end
	end

	local hand = HandUI.new(handFrame, function(tileId: number, power: number)
		local started = gaugeStart
		if started then
			-- la force vient de la jauge (seule une jauge réussie casse la table)
			power = Finisher.powerFor(Finisher.value(os.clock() - started))
			setGauge(false)
		end
		actions.onTileTap(tileId, power)
	end)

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

	-- Fin de partie : gagnant, capot, manches de chacun, cochons, Rejouer / Menu.
	local endPanel = newPanel(
		content,
		"MatchEnd",
		UDim2.fromScale(0.5, 0.42),
		UDim2.fromScale(0.52, 0.62),
		Vector2.new(0.5, 0.5),
		0.04
	)
	endPanel.ZIndex = 6
	endPanel.Visible = false
	local endStroke = Instance.new("UIStroke")
	endStroke.Color = TURN_COLOR
	endStroke.Thickness = 2
	endStroke.Parent = endPanel
	local endTitle =
		newLabel(endPanel, "Title", UDim2.fromScale(0.5, 0.04), UDim2.fromScale(0.9, 0.13), Vector2.new(0.5, 0))
	local capotLabel =
		newLabel(endPanel, "Capot", UDim2.fromScale(0.5, 0.17), UDim2.fromScale(0.6, 0.12), Vector2.new(0.5, 0))
	capotLabel.Text = "CAPOT !"
	capotLabel.TextColor3 = TURN_COLOR
	type EndRow = { frame: Frame, name: TextLabel, score: TextLabel, tag: TextLabel }
	local endRows: { EndRow } = {}
	for index = 1, 4 do
		local row = Instance.new("Frame")
		row.Name = `Row{index}`
		row.Position = UDim2.fromScale(0.06, 0.3 + (index - 1) * 0.11)
		row.Size = UDim2.fromScale(0.88, 0.1)
		row.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		row.BackgroundTransparency = 0.92
		row.BorderSizePixel = 0
		addCorner(row, 0.25)
		row.Parent = endPanel
		local name = newLabel(row, "Name", UDim2.fromScale(0.03, 0.1), UDim2.fromScale(0.42, 0.8))
		name.TextXAlignment = Enum.TextXAlignment.Left
		local score = newLabel(row, "Score", UDim2.fromScale(0.45, 0.1), UDim2.fromScale(0.25, 0.8))
		local tag = newLabel(row, "Tag", UDim2.fromScale(0.72, 0.1), UDim2.fromScale(0.25, 0.8))
		table.insert(endRows, { frame = row, name = name, score = score, tag = tag })
	end
	local endFooter =
		newLabel(endPanel, "Footer", UDim2.fromScale(0.5, 0.75), UDim2.fromScale(0.9, 0.07), Vector2.new(0.5, 0))
	endFooter.TextColor3 = MUTED_TEXT
	local replayButton = newButton(
		endPanel,
		"Replay",
		"Rejouer",
		TURN_COLOR,
		UDim2.fromScale(0.27, 0.85),
		UDim2.fromScale(0.38, 0.11),
		Vector2.new(0.5, 0)
	)
	replayButton.TextColor3 = Color3.fromRGB(40, 24, 8)
	local menuButton = newButton(
		endPanel,
		"Menu",
		"Menu",
		BUTTON_COLOR,
		UDim2.fromScale(0.73, 0.85),
		UDim2.fromScale(0.38, 0.11),
		Vector2.new(0.5, 0)
	)
	local endDismissed = false
	-- Rejouer : on reste à la table, la partie suivante démarre toute seule
	replayButton.Activated:Connect(function()
		endDismissed = true
		endPanel.Visible = false
	end)
	menuButton.Activated:Connect(function()
		endDismissed = true
		endPanel.Visible = false
		actions.onLeave()
	end)

	-- hold : la table est en train de casser, l'écran de fin attend la fin de l'animation
	local function renderMatchEnd(summary: GameClient.MatchSummary?, hold: boolean): boolean
		if summary == nil then
			endDismissed = false
			endPanel.Visible = false
			return false
		end
		if hold then
			endPanel.Visible = false
			return false
		end
		endPanel.Visible = not endDismissed
		endTitle.Text = summary.title
		endTitle.TextColor3 = if summary.iWon then TURN_COLOR else TEXT_COLOR
		capotLabel.Visible = summary.capot
		for index, row in endRows do
			local data = summary.rows[index]
			row.frame.Visible = data ~= nil
			if data then
				row.name.Text = data.name
				row.name.TextColor3 = if data.isMe then TURN_COLOR else TEXT_COLOR
				row.score.Text = roundsText(data.score)
				row.tag.Text = if data.isWinner then "Gagnant" elseif data.isCochon then "Cochon" else ""
				row.tag.TextColor3 = if data.isWinner then TURN_COLOR else Color3.fromRGB(255, 150, 170)
			end
		end
		endFooter.Text = if summary.iWon
			then "Bravo, la table est à toi !"
			elseif summary.iAmCochon then "Cochon ! Prends ta revanche."
			else "La prochaine sera la bonne."
		return endPanel.Visible
	end

	-- message temporaire (ex. passage automatique en 2D)
	local toast =
		newPanel(content, "Toast", UDim2.fromScale(0.5, 0.62), UDim2.fromScale(0.5, 0.07), Vector2.new(0.5, 1), 0.1)
	toast.ZIndex = 5
	toast.Visible = false
	local toastText = newLabel(toast, "Text", UDim2.fromScale(0.04, 0.1), UDim2.fromScale(0.92, 0.8))
	local toastToken = 0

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
		UDim2.fromScale(0.42, 0.86),
		Vector2.new(0.5, 0.5),
		0.05
	)
	settingsPanel.ZIndex = 6
	settingsPanel.Visible = false
	local title =
		newLabel(settingsPanel, "Title", UDim2.fromScale(0.5, 0.03), UDim2.fromScale(0.8, 0.1), Vector2.new(0.5, 0))
	title.Text = "Réglages"
	local function settingRow(name: string, y: number): TextButton
		return newButton(
			settingsPanel,
			name,
			"",
			BUTTON_COLOR,
			UDim2.fromScale(0.5, y),
			UDim2.fromScale(0.86, 0.095),
			Vector2.new(0.5, 0)
		)
	end
	local viewToggle = settingRow("View", 0.13)
	local clothToggle = settingRow("Cloth", 0.24)
	local effectsToggle = settingRow("Effects", 0.35)
	local shakeToggle = settingRow("Shake", 0.46)
	local soundToggle = settingRow("Sound", 0.57)
	local leaveButton = settingRow("Leave", 0.70)
	leaveButton.Text = "Quitter la table"
	leaveButton.BackgroundColor3 = PASS_COLOR
	local closeButton = newButton(
		settingsPanel,
		"Close",
		"Fermer",
		BUTTON_COLOR,
		UDim2.fromScale(0.5, 0.84),
		UDim2.fromScale(0.5, 0.1),
		Vector2.new(0.5, 0)
	)

	local function refreshSettings(values: ClientSettings.Values)
		viewToggle.Text = `Affichage : {if values.viewMode == "3d" then "3D" else "2D"}`
		clothToggle.Text = `Nappe : {ClothCatalog.get(values.cloth).name}`
		effectsToggle.Text = `Animations : {if values.effectsEnabled then "oui" else "non"}`
		shakeToggle.Text = `Secousse : {SHAKE_LABELS[values.shakeLevel]}`
		-- la secousse fait partie des animations
		shakeToggle.TextTransparency = if values.effectsEnabled then 0 else 0.5
		soundToggle.Text = `Sons : {if values.soundEnabled then "oui" else "non"}`
	end

	settingsButton.Activated:Connect(function()
		settingsPanel.Visible = not settingsPanel.Visible
	end)
	closeButton.Activated:Connect(function()
		settingsPanel.Visible = false
	end)
	viewToggle.Activated:Connect(function()
		settings.setViewMode(if settings.get().viewMode == "3d" then "2d" else "3d", true)
	end)
	clothToggle.Activated:Connect(function()
		settings.setCloth(ClothCatalog.nextId(ClothCatalog.get(settings.get().cloth).id, actions.getOwnedCloths()))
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
	leaveButton.Activated:Connect(function()
		settingsPanel.Visible = false
		actions.onLeave()
	end)

	gui.Parent = playerGui

	-- Table (2D ou 3D) ---------------------------------------------------

	-- coup final en 3D : l'interface s'efface pendant la cinématique, l'écran de fin attend sa fin
	local finisherActive = false
	local rerender: () -> () = function() end
	local boardOptions: Board2D.BoardOptions = {
		settings = settings,
		onTileLanded = options.onTileLanded,
		playFinisherSound = options.playFinisherSound,
		sendLook = options.sendLook,
		onFinisher = function(event: "start" | "impact" | "end", isMine: boolean)
			if event == "start" then
				finisherActive = true
				rerender()
			elseif event == "impact" then
				options.onTableBreak(isMine, false)
			else
				finisherActive = false
				rerender()
			end
		end,
		getSeatPoint = function(position: GameClient.SeatPosition): Vector2?
			local panel = panels[position]
			return if panel and panel.frame.Visible then centerOf(panel.frame) else nil
		end,
	}

	local board: Board2D.Board
	local boardMode: ClientSettings.ViewMode
	local lastModel: GameClient.DisplayModel? = nil

	local function applyPanelStyle()
		local compact = boardMode == "3d"
		setPanelCompact(panels.left, compact, SIDE_PANEL_SIZE)
		setPanelCompact(panels.right, compact, SIDE_PANEL_SIZE)
		setPanelCompact(panels.top, compact, TOP_PANEL_SIZE)
		ends.Visible = compact
	end

	local function createBoard(mode: ClientSettings.ViewMode)
		boardMode = mode
		board = if mode == "3d" then Board3D.new(gui, boardOptions) else Board2D.new(playerGui, content, boardOptions)
		applyPanelStyle()
		local model = lastModel
		if model then
			board.render(model, nil) -- reprise à l'identique, sans animation ni son
		end
	end

	createBoard(settings.get().viewMode)

	settings.onChanged(function(values: ClientSettings.Values)
		refreshSettings(values)
		if values.viewMode ~= boardMode then
			board.destroy()
			createBoard(values.viewMode)
		end
	end)
	refreshSettings(settings.get())

	-- Rendu complet --------------------------------------------------------

	local breakStarted = false
	local breakHoldUntil = 0
	local FLAT_BREAK_HOLD = 1.5 -- en 2D : un temps pour le son et la secousse avant l'écran de fin
	local render: (model: GameClient.DisplayModel) -> ()
	function render(model: GameClient.DisplayModel)
		lastModel = model

		-- départ de l'animation, lu avant que la main ne retire le domino
		local source: Board2D.PlacementSource? = nil
		local placedId = model.lastPlacedTileId
		if placedId then
			local isMine = model.lastPlacedSeat == model.mySeat
			local seatPosition: GameClient.SeatPosition? = nil
			for _, opponent in model.opponents do
				if opponent.seat == model.lastPlacedSeat then
					seatPosition = opponent.position
				end
			end
			source = {
				screenPoint = if isMine then hand.getTileCenter(placedId) else nil,
				seatPosition = seatPosition,
				isMine = isMine,
				power = model.lastPlacedPower or 0.5,
				jewel = model.lastPlacedJewel,
			}
		end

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

		board.render(model, source)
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

		-- casse de table : en 3D, la cinématique prévient (début, impact, fin) ; en 2D, son et secousse tout de suite
		setGauge(model.finisher)
		if model.tableBreak and not breakStarted then
			breakStarted = true
			if boardMode ~= "3d" then
				breakHoldUntil = os.clock() + FLAT_BREAK_HOLD
				options.onTableBreak(model.breakSeat == model.mySeat, true)
				task.delay(FLAT_BREAK_HOLD, rerender)
			end
		elseif not model.tableBreak then
			breakStarted = false
			breakHoldUntil = 0
		end
		local breaking = finisherActive or os.clock() < breakHoldUntil
		content.Visible = not finisherActive
		local endShown = renderMatchEnd(model.matchSummary, breaking)
		banner.Visible = model.banner ~= nil and not endShown
		bannerText.Text = model.banner or ""
		status.Text = actions.getStatusText()
	end

	rerender = function()
		local latest = lastModel
		if latest then
			render(latest)
		end
	end

	-- Bulles de tchatche : une par place, à côté de son panneau.
	local BUBBLE_SPOTS: { [string]: { position: UDim2, anchor: Vector2 } } = {
		left = { position = UDim2.fromScale(0.16, 0.13), anchor = Vector2.new(0, 0) },
		right = { position = UDim2.fromScale(0.84, 0.13), anchor = Vector2.new(1, 0) },
		top = { position = UDim2.fromScale(0.5, 0.28), anchor = Vector2.new(0.5, 0) },
		me = { position = UDim2.fromScale(0.83, 0.72), anchor = Vector2.new(1, 1) },
	}
	local bubbles: { [string]: { frame: Frame, label: TextLabel, token: number } } = {}

	local function bubbleFor(spot: string): { frame: Frame, label: TextLabel, token: number }
		local existing = bubbles[spot]
		if existing then
			return existing
		end
		local placement = BUBBLE_SPOTS[spot]
		local frame = Instance.new("Frame")
		frame.Name = `Bubble_{spot}`
		frame.AnchorPoint = placement.anchor
		frame.Position = placement.position
		frame.Size = UDim2.fromScale(0.26, 0.085)
		frame.BackgroundColor3 = Color3.fromRGB(255, 252, 240)
		frame.BorderSizePixel = 0
		frame.ZIndex = 4
		frame.Visible = false
		addCorner(frame, 0.3)
		local stroke = Instance.new("UIStroke")
		stroke.Color = TURN_COLOR
		stroke.Thickness = 2
		stroke.Parent = frame
		local label = newLabel(frame, "Text", UDim2.fromScale(0.05, 0.12), UDim2.fromScale(0.9, 0.76))
		label.TextColor3 = Color3.fromRGB(40, 28, 16)
		frame.Parent = content
		local bubble = { frame = frame, label = label, token = 0 }
		bubbles[spot] = bubble
		return bubble
	end

	local function showChatBubble(seat: number, text: string, seconds: number)
		local model = lastModel
		if model == nil then
			return
		end
		local spot: string? = if seat == model.mySeat then "me" else nil
		for _, opponent in model.opponents do
			if opponent.seat == seat then
				spot = opponent.position
			end
		end
		if spot == nil then
			return
		end
		local bubble = bubbleFor(spot)
		bubble.token += 1
		local token = bubble.token
		bubble.label.Text = text
		bubble.frame.Visible = true
		task.delay(seconds, function()
			if bubble.token == token then
				bubble.frame.Visible = false
			end
		end)
	end

	local function showToast(text: string)
		toastToken += 1
		local token = toastToken
		toastText.Text = text
		toast.Visible = true
		task.delay(TOAST_SECONDS, function()
			if toastToken == token then
				toast.Visible = false
			end
		end)
	end

	-- compte à rebours du tour
	task.spawn(function()
		while gui.Parent do
			status.Text = actions.getStatusText()
			task.wait(STATUS_REFRESH_SECONDS)
		end
	end)

	return {
		render = render,
		applyShake = function(dx: number, dy: number)
			board.applyShake(dx, dy)
		end,
		showToast = showToast,
		previewFinisher = function(finisherId: string, onDone: () -> ()): boolean
			local play = board.preview
			if boardMode ~= "3d" or play == nil then
				return false
			end
			return play(finisherId, onDone)
		end,
		applyLook = function(seat: number, yaw: number, pitch: number)
			local apply = board.applyLook
			if apply then
				apply(seat, yaw, pitch)
			end
		end,
		showChatBubble = showChatBubble,
		hud = content,
	}
end

return TableView
