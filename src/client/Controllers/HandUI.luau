--!strict
-- Ma main : dominos cliquables dans l'ordre fourni par GameClient (déjà triés).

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

function HandUI.new(container: Frame, onTap: (tileId: number) -> ()): HandUI
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, PADDING)
	layout.Parent = container

	local tiles: { [number]: DominoTile.TileGui } = {}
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
				button.Activated:Connect(function()
					onTap(tileId)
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
