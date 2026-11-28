--!strict
-- Placement de la chaîne en serpentin dans une zone rectangulaire.
-- Aucun require ni API Roblox (testé sous Lune).
-- Le domino d'ouverture est au centre ; le bras droit part à droite puis descend en serpentin,
-- le bras gauche part à gauche puis monte. Les doubles sont posés en travers.

export type PlacedTile = {
	tileId: number,
	left: number,
	right: number,
}

export type LaidTile = {
	index: number,
	tileId: number,
	x: number, -- centre, en pixels depuis le coin haut-gauche de la zone
	y: number,
	width: number,
	height: number,
	vertical: boolean,
	first: number, -- valeur affichée en haut (vertical) ou à gauche (horizontal)
	second: number,
}

export type Layout = {
	unit: number, -- petit côté d'un domino, en pixels
	fits: boolean,
	tiles: { LaidTile },
}

local ChainLayout = {}

ChainLayout.MIN_UNIT = 6
local GAP_RATIO = 0.08
-- espace de plus devant un double posé juste après un virage (sinon il est collé au domino du coin)
local DOUBLE_AFTER_TURN_RATIO = 0.35
local MARGIN_RATIO = 0.25
local MAX_UNIT_HEIGHT_RATIO = 0.2
local MAX_UNIT_WIDTH_RATIO = 1 / 9

type Bounds = { minY: number, maxY: number }

local function place(chain: { PlacedTile }, anchor: number, unit: number, areaWidth: number): ({ LaidTile }, Bounds)
	local tiles: { LaidTile } = {}
	local gap = math.max(1, unit * GAP_RATIO)
	local centerX = areaWidth / 2
	local maxHalf = areaWidth / 2 - unit * MARGIN_RATIO
	local bounds: Bounds = { minY = math.huge, maxY = -math.huge }

	local function add(tile: LaidTile)
		table.insert(tiles, tile)
		bounds.minY = math.min(bounds.minY, tile.y - tile.height / 2)
		bounds.maxY = math.max(bounds.maxY, tile.y + tile.height / 2)
	end

	local opening = chain[anchor]
	local openingDouble = opening.left == opening.right
	local openingLength = if openingDouble then unit else 2 * unit
	add({
		index = anchor,
		tileId = opening.tileId,
		x = centerX,
		y = 0,
		width = openingLength,
		height = if openingDouble then 2 * unit else unit,
		vertical = openingDouble,
		first = opening.left,
		second = opening.right,
	})

	-- step : +1 bras droit (descend), -1 bras gauche (monte)
	local function arm(step: number)
		local vertSign = step
		local dirX = step
		local rowY = 0
		local edge = centerX + dirX * openingLength / 2 -- bord extérieur du dernier domino
		local lastHalfHeight = if openingDouble then unit else unit / 2
		local index = anchor + step
		local afterTurn = false

		while index >= 1 and index <= #chain do
			local placed = chain[index]
			-- inner : valeur tournée vers l'ouverture ; outer : vers le bout
			local inner = if step == 1 then placed.left else placed.right
			local outer = if step == 1 then placed.right else placed.left
			local double = placed.left == placed.right
			local length = if double then unit else 2 * unit
			local spacing = if double and afterTurn then gap + unit * DOUBLE_AFTER_TURN_RATIO else gap
			local nextEdge = edge + dirX * (spacing + length)

			if math.abs(nextEdge - centerX) > maxHalf then
				-- virage : domino vertical contre le bout, puis demi-tour sur la rangée suivante
				local x0 = if dirX == 1 then edge - unit else edge
				local near = rowY + vertSign * (lastHalfHeight + gap)
				add({
					index = index,
					tileId = placed.tileId,
					x = x0 + unit / 2,
					y = near + vertSign * unit,
					width = unit,
					height = 2 * unit,
					vertical = true,
					first = if vertSign == 1 then inner else outer,
					second = if vertSign == 1 then outer else inner,
				})
				rowY = near + vertSign * 1.5 * unit
				dirX = -dirX
				edge = if dirX == -1 then x0 else x0 + unit
				lastHalfHeight = unit / 2
				afterTurn = true
			else
				local centerOffset = spacing + length / 2
				add({
					index = index,
					tileId = placed.tileId,
					x = edge + dirX * centerOffset,
					y = rowY,
					width = length,
					height = if double then 2 * unit else unit,
					vertical = double,
					first = if double or dirX == 1 then inner else outer,
					second = if double or dirX == 1 then outer else inner,
				})
				edge = nextEdge
				lastHalfHeight = if double then unit else unit / 2
				afterTurn = false
			end
			index += step
		end
	end

	arm(1)
	arm(-1)
	return tiles, bounds
end

-- Cherche la plus grande taille de domino qui fait tenir toute la chaîne dans la zone.
function ChainLayout.layout(chain: { PlacedTile }, anchor: number, areaWidth: number, areaHeight: number): Layout
	if #chain == 0 or anchor < 1 or anchor > #chain then
		return { unit = 0, fits = true, tiles = {} }
	end

	local maxUnit = math.floor(math.min(areaHeight * MAX_UNIT_HEIGHT_RATIO, areaWidth * MAX_UNIT_WIDTH_RATIO))
	maxUnit = math.max(maxUnit, ChainLayout.MIN_UNIT)

	local tiles: { LaidTile } = {}
	local bounds: Bounds = { minY = 0, maxY = 0 }
	local chosen = ChainLayout.MIN_UNIT
	local fits = false
	for unit = maxUnit, ChainLayout.MIN_UNIT, -1 do
		tiles, bounds = place(chain, anchor, unit, areaWidth)
		chosen = unit
		if bounds.maxY - bounds.minY <= areaHeight then
			fits = true
			break
		end
	end

	-- centre verticalement l'ensemble
	local offsetY = areaHeight / 2 - (bounds.minY + bounds.maxY) / 2
	for _, tile in tiles do
		tile.y += offsetY
	end
	table.sort(tiles, function(a, b)
		return a.index < b.index
	end)
	return { unit = chosen, fits = fits, tiles = tiles }
end

return ChainLayout
