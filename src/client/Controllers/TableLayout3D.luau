--!strict
-- Coordonnées de la table 3D, en studs, dans le repère de la table :
-- X vers la droite de l'écran, Z vers moi (mon siège est en bas), Y vers le haut, origine au centre du plateau.
-- Aucun require ni API Roblox (testé sous Lune) : ChainLayout est passé en paramètre.
-- La chaîne reprend ChainLayout, calculée dans un espace virtuel en pixels puis convertie en studs.

export type PlacedTile = {
	tileId: number,
	left: number,
	right: number,
}

export type LaidTile = {
	index: number,
	tileId: number,
	x: number,
	y: number,
	width: number,
	height: number,
	vertical: boolean,
	first: number,
	second: number,
}

export type Layout = {
	unit: number,
	fits: boolean,
	tiles: { LaidTile },
}

export type LayoutChain = (chain: { PlacedTile }, anchor: number, areaWidth: number, areaHeight: number) -> Layout

export type Half = {
	x: number,
	z: number,
	value: number,
}

export type Tile3D = {
	index: number,
	tileId: number,
	x: number, -- centre
	z: number,
	sizeX: number,
	sizeZ: number,
	thickness: number,
	halves: { Half }, -- [1] = first, [2] = second
}

export type Chain3D = {
	unit: number, -- petit côté d'un domino, en studs
	fits: boolean,
	tiles: { Tile3D },
}

export type SeatPosition = "left" | "top" | "right" | "bottom"

export type StandingTile = {
	x: number,
	z: number,
	sizeX: number,
	sizeY: number,
	sizeZ: number,
}

export type Vec3 = { x: number, y: number, z: number }

export type CameraPlan = {
	eye: Vec3,
	target: Vec3,
}

local TableLayout3D = {}

-- Dimensions (studs). Le plateau de jeu est la zone de la chaîne, à l'intérieur de la nappe.
TableLayout3D.TABLE = table.freeze({
	width = 14, -- bois, de gauche à droite
	depth = 7.6, -- bois, du fond vers moi
	clothWidth = 13.2,
	clothDepth = 6.8,
	playWidth = 10.6, -- zone de la chaîne
	playDepth = 4.8,
	thickness = 0.6,
	legHeight = 3.2,
})

TableLayout3D.PIXELS_PER_STUD = 100
TableLayout3D.TILE_THICKNESS_RATIO = 0.36
TableLayout3D.STANDING_UNIT = 0.42 -- dominos debout des adversaires
TableLayout3D.STANDING_GAP = 0.06
TableLayout3D.EDGE_INSET = 0.55 -- distance entre le bord de la nappe et la rangée debout

-- Cadrage : part de l'écran laissée à la table (entre les panneaux, au-dessus de ma main).
TableLayout3D.CAMERA = table.freeze({
	tiltDegrees = 56, -- angle de vue par rapport au plateau
	horizontalShare = 0.68,
	verticalShare = 0.62,
	targetShift = 0.2, -- part de la profondeur dont on vise vers moi (remonte la table à l'écran)
})

function TableLayout3D.chain(layoutChain: LayoutChain, chain: { PlacedTile }, anchor: number): Chain3D
	local table3d = TableLayout3D.TABLE
	local pps = TableLayout3D.PIXELS_PER_STUD
	local areaWidth, areaHeight = table3d.playWidth * pps, table3d.playDepth * pps
	local layout = layoutChain(chain, anchor, areaWidth, areaHeight)
	local unit = layout.unit / pps

	local tiles: { Tile3D } = {}
	for _, laid in layout.tiles do
		local x = (laid.x - areaWidth / 2) / pps
		local z = (laid.y - areaHeight / 2) / pps
		local sizeX, sizeZ = laid.width / pps, laid.height / pps
		local halves: { Half }
		if laid.vertical then
			halves = {
				{ x = x, z = z - sizeZ / 4, value = laid.first },
				{ x = x, z = z + sizeZ / 4, value = laid.second },
			}
		else
			halves = {
				{ x = x - sizeX / 4, z = z, value = laid.first },
				{ x = x + sizeX / 4, z = z, value = laid.second },
			}
		end
		table.insert(tiles, {
			index = laid.index,
			tileId = laid.tileId,
			x = x,
			z = z,
			sizeX = sizeX,
			sizeZ = sizeZ,
			thickness = unit * TableLayout3D.TILE_THICKNESS_RATIO,
			halves = halves,
		})
	end
	return { unit = unit, fits = layout.fits, tiles = tiles }
end

-- Point du bord de la nappe devant un siège (départ des dominos posés par ce joueur).
function TableLayout3D.seatAnchor(position: SeatPosition): (number, number)
	local table3d = TableLayout3D.TABLE
	local inset = TableLayout3D.EDGE_INSET
	if position == "top" then
		return 0, -table3d.clothDepth / 2 + inset
	elseif position == "left" then
		return -table3d.clothWidth / 2 + inset, 0
	elseif position == "right" then
		return table3d.clothWidth / 2 - inset, 0
	end
	return 0, table3d.clothDepth / 2 - inset
end

-- Dominos debout le long du bord, devant un adversaire (face cachée vers le centre).
function TableLayout3D.seatRow(position: SeatPosition, count: number): { StandingTile }
	local unit = TableLayout3D.STANDING_UNIT
	local gap = TableLayout3D.STANDING_GAP
	local thickness = unit * TableLayout3D.TILE_THICKNESS_RATIO
	local centerX, centerZ = TableLayout3D.seatAnchor(position)
	local length = count * unit + math.max(0, count - 1) * gap
	local alongX = position == "top" or position == "bottom"

	local tiles: { StandingTile } = {}
	for index = 1, count do
		local offset = -length / 2 + unit / 2 + (index - 1) * (unit + gap)
		table.insert(tiles, {
			x = if alongX then centerX + offset else centerX,
			z = if alongX then centerZ else centerZ + offset,
			sizeX = if alongX then unit else thickness,
			sizeY = 2 * unit,
			sizeZ = if alongX then thickness else unit,
		})
	end
	return tiles
end

-- Caméra derrière mon siège, inclinée vers la table, recadrée selon l'écran.
-- aspect = largeur / hauteur de l'écran ; verticalFov en degrés (Camera.FieldOfView).
function TableLayout3D.camera(aspect: number, verticalFov: number): CameraPlan
	local table3d = TableLayout3D.TABLE
	local settings = TableLayout3D.CAMERA
	local tilt = math.rad(settings.tiltDegrees)
	local tanV = math.tan(math.rad(verticalFov) / 2)
	local tanH = tanV * aspect

	-- assez loin pour que la largeur et la profondeur tiennent dans leur part d'écran
	local byWidth = (table3d.width / 2) / (settings.horizontalShare * tanH)
	local byDepth = (table3d.depth * math.sin(tilt) / 2) / (settings.verticalShare * tanV)
	local distance = math.max(byWidth, byDepth)

	local target: Vec3 = { x = 0, y = 0, z = table3d.depth * settings.targetShift }
	local eye: Vec3 = {
		x = 0,
		y = target.y + math.sin(tilt) * distance,
		z = target.z + math.cos(tilt) * distance,
	}
	return { eye = eye, target = target }
end

return TableLayout3D
