--!strict
-- Ma main : dominos cliquables dans l'ordre fourni par GameClient (déjà triés).
-- Appui long sur un domino jouable : une jauge monte, relâcher plus tard = claquer plus fort.

local TweenService = game:GetService("TweenService")

local DominoTile = require(script.Parent.DominoTile)
local GameClient = require(script.Parent.GameClient)

local PLAYABLE = Color3.fromRGB(255, 196, 0)
local SELECTED = Color3.fromRGB(0, 200, 255)
local BORDER = Color3.fromRGB(70, 58, 44)
local PADDING = 8
local MIN_SLOTS = 7 -- taille fixe des dominos, même quand la main se vide

export type HandUI = {
	render: (hand: { GameClient.HandTileModel }, isMyTurn: boolean) -> (),
	-- centre à l'écran d'un domino encore affiché (départ de l'animation de pose)
	getTileCenter: (tileId: number) -> Vector2?,
}

local HandUI = {}

-- onTap reçoit la force de frappe (GameClient.powerFromHold).
function HandUI.new(container: Frame, onTap: (tileId: number, power: number) -> ()): HandUI
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, PADDING)
	layout.Parent = container

	local tiles: { [number]: DominoTile.TileGui } = {}
	local playable: { [number]: boolean } = {}
	local lastHand: { GameClient.HandTileModel } = {}
	local lastTurn = false

	-- Dominos verticaux (1:2) aussi grands que possible : cibles tactiles larges.
	local function tileSize(count: number): UDim2
		local size = container.AbsoluteSize
		local slots = math.max(count, MIN_SLOTS)
		local width = math.min(size.Y * 0.92 / 2, (size.X - PADDING * (slots - 1)) / slots)
		width = math.max(8, math.floor(width))
		return UDim2.fromOffset(width, width * 2)
	end

	local function render(hand: { GameClient.HandTileModel }, isMyTurn: boolean)
		lastHand = hand
		lastTurn = isMyTurn
		local size = tileSize(#hand)
		local keep: { [number]: boolean } = {}

		for index, model in hand do
			keep[model.id] = true
			local tile = tiles[model.id]
			if tile == nil then
				local created = DominoTile.create(model.a, model.b, true, true)
				local tileId = model.id
				local button = created.root :: TextButton

				-- jauge de force, en bas du domino
				local gauge = Instance.new("Frame")
				gauge.Name = "PowerGauge"
				gauge.AnchorPoint = Vector2.new(0, 1)
				gauge.Position = UDim2.fromScale(0.08, 0.96)
				gauge.Size = UDim2.fromScale(0, 0.05)
				gauge.BackgroundColor3 = PLAYABLE
				gauge.BorderSizePixel = 0
				gauge.ZIndex = 5
				gauge.Parent = created.face

				local holdStart: number? = nil
				local gaugeTween: Tween? = nil
				local function resetGauge()
					if gaugeTween then
						gaugeTween:Cancel()
						gaugeTween = nil
					end
					gauge.Size = UDim2.fromScale(0, 0.05)
					created.scale.Scale = 1
				end
				button.InputBegan:Connect(function(input: InputObject)
					local kind = input.UserInputType
					if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
						return
					end
					if not playable[tileId] then
						return
					end
					holdStart = os.clock()
					resetGauge()
					created.scale.Scale = 1.06
					gaugeTween = TweenService:Create(
						gauge,
						TweenInfo.new(GameClient.HOLD_FOR_FULL_POWER, Enum.EasingStyle.Linear),
						{ Size = UDim2.fromScale(0.84, 0.05) }
					);
					(gaugeTween :: Tween):Play()
				end)
				button.InputEnded:Connect(function(input: InputObject)
					local kind = input.UserInputType
					if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
						resetGauge()
					end
				end)
				button.Activated:Connect(function()
					local held = if holdStart then os.clock() - holdStart else 0
					holdStart = nil
					resetGauge()
					onTap(tileId, GameClient.powerFromHold(held))
				end)
				created.root.Parent = container
				tiles[tileId] = created
				tile = created
			end
			local gui = tile :: DominoTile.TileGui
			gui.root.LayoutOrder = index
			gui.root.Size = size
			if model.selected then
				gui.stroke.Color = SELECTED
				gui.stroke.Thickness = 4
			elseif model.playable then
				gui.stroke.Color = PLAYABLE
				gui.stroke.Thickness = 3
			else
				gui.stroke.Color = BORDER
				gui.stroke.Thickness = 1
			end
			gui.dim.Visible = isMyTurn and not model.playable and not model.selected
			playable[model.id] = model.playable or model.selected
		end

		for tileId, tile in tiles do
			if not keep[tileId] then
				tile.root:Destroy()
				tiles[tileId] = nil
			end
		end
	end

	local function getTileCenter(tileId: number): Vector2?
		local tile = tiles[tileId]
		if tile == nil then
			return nil
		end
		return tile.root.AbsolutePosition + tile.root.AbsoluteSize / 2
	end

	container:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		render(lastHand, lastTurn)
	end)

	return { render = render, getTileCenter = getTileCenter }
end

return HandUI
