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

export type SeatPose = {
	x: number, -- centre du bassin de l'avatar
	z: number,
	yaw: number, -- radians autour de Y : l'avatar regarde le centre de la table
}

local TableLayout3D = {}

-- Dimensions (studs). Le plateau de jeu est la zone de la chaîne, à l'intérieur de la nappe.
-- Table carrée en bois (4 côtés : 3 joueurs + le cahier de marque, ou 4 joueurs en équipes plus tard).
TableLayout3D.TABLE = table.freeze({
	width = 10, -- bois, de gauche à droite
	depth = 10, -- bois, du fond vers moi
	clothWidth = 6.8, -- tapis madras au centre (la nappe choisie en boutique)
	clothDepth = 6.8,
	playWidth = 6.2, -- zone de la chaîne, sur le tapis
	playDepth = 6.2,
	thickness = 0.5,
	legHeight = 2.4, -- plateau à 2,9 studs du sol : hauteur d'une table pour un avatar R15 assis
})

-- Supports en bois (réglettes) devant chaque joueur : ses dominos tiennent debout derrière.
TableLayout3D.RACK = table.freeze({
	inset = 0.95, -- du bord du bois au milieu du support
	length = 4.6,
	height = 0.5,
	depth = 0.42,
})

-- Caméra qu'on fait tourner du doigt (radians).
TableLayout3D.ORBIT = table.freeze({
	recenterYaw = math.rad(40), -- au-delà, on vise le centre de la table
	minTilt = math.rad(22), -- assez bas pour voir les visages
	maxTilt = math.rad(80), -- presque vu de dessus
})

-- Avatars assis autour de la table (vrais avatars Roblox, ou avatars des bots).
TableLayout3D.SEATS = table.freeze({
	distance = 0.9, -- du bord du bois au centre du bassin de l'avatar (genoux sous la table)
	stoolSize = 1.3, -- tabouret en bois
})

TableLayout3D.PIXELS_PER_STUD = 100
TableLayout3D.TILE_THICKNESS_RATIO = 0.36
TableLayout3D.STANDING_UNIT = 0.48 -- dominos debout sur les supports
TableLayout3D.STANDING_GAP = 0.07
TableLayout3D.EDGE_INSET = 0.45 -- du bord du bois à la rangée debout (entre le support et le joueur)

-- Cadrage : part de l'écran laissée à la table (entre les panneaux, au-dessus de ma main).
-- Caméra à hauteur des yeux, assis à ma place, juste derrière mon support.
TableLayout3D.CAMERA = table.freeze({
	-- réglé par balayage (tests/table3d) : toute la zone de jeu au-dessus de ma main, mon support et les
	-- têtes des adversaires visibles sur tous les formats ; la zone de jeu prend ~43 % de la hauteur d'écran
	eyeHeight = 5.4, -- au-dessus du plateau : juste au-dessus de ma tête, assis
	eyeBack = 0.6, -- derrière le bord de la table, de mon côté
	targetZ = 1.2, -- point visé sur le plateau (un peu en deçà du centre)
	horizontalShare = 0.84, -- part de la largeur d'écran que peut prendre la zone de jeu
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

-- Milieu du support devant un siège (départ des dominos posés par ce joueur).
function TableLayout3D.seatAnchor(position: SeatPosition): (number, number)
	local table3d = TableLayout3D.TABLE
	local inset = TableLayout3D.RACK.inset
	if position == "top" then
		return 0, -table3d.depth / 2 + inset
	elseif position == "left" then
		return -table3d.width / 2 + inset, 0
	elseif position == "right" then
		return table3d.width / 2 - inset, 0
	end
	return 0, table3d.depth / 2 - inset
end

-- Support en bois devant un siège : centre et taille (repère de la table, posé sur le plateau).
function TableLayout3D.rack(position: SeatPosition): StandingTile
	local rack = TableLayout3D.RACK
	local x, z = TableLayout3D.seatAnchor(position)
	local alongX = position == "top" or position == "bottom"
	return {
		x = x,
		z = z,
		sizeX = if alongX then rack.length else rack.depth,
		sizeY = rack.height,
		sizeZ = if alongX then rack.depth else rack.length,
	}
end

-- Dominos debout derrière le support d'un joueur (face vers lui, dos vers le centre).
function TableLayout3D.seatRow(position: SeatPosition, count: number): { StandingTile }
	local unit = TableLayout3D.STANDING_UNIT
	local gap = TableLayout3D.STANDING_GAP
	local thickness = unit * TableLayout3D.TILE_THICKNESS_RATIO
	-- entre le support et le joueur : chez les adversaires, le support cache le bas de leurs dominos
	local table3d = TableLayout3D.TABLE
	local inset = TableLayout3D.EDGE_INSET
	local centerX, centerZ = 0, table3d.depth / 2 - inset
	if position == "top" then
		centerZ = -table3d.depth / 2 + inset
	elseif position == "left" then
		centerX, centerZ = -table3d.width / 2 + inset, 0
	elseif position == "right" then
		centerX, centerZ = table3d.width / 2 - inset, 0
	end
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

-- Place d'un avatar assis devant son bord de table, tourné vers le centre.
-- yaw : rotation de CFrame.Angles(0, yaw, 0) ; un modèle Roblox regarde vers -Z sans rotation.
function TableLayout3D.seatPose(position: SeatPosition): SeatPose
	local table3d = TableLayout3D.TABLE
	local distance = TableLayout3D.SEATS.distance
	if position == "top" then
		return { x = 0, z = -table3d.depth / 2 - distance, yaw = math.pi }
	elseif position == "left" then
		return { x = -table3d.width / 2 - distance, z = 0, yaw = -math.pi / 2 }
	elseif position == "right" then
		return { x = table3d.width / 2 + distance, z = 0, yaw = math.pi / 2 }
	end
	return { x = 0, z = table3d.depth / 2 + distance, yaw = 0 }
end

-- Caméra tournée autour de la table : yaw (radians) autour de l'axe vertical du centre de la table,
-- pitch (radians) ajouté à l'inclinaison de départ. yaw = pitch = 0 : exactement le plan de départ.
-- La cible glisse vers le centre de la table quand on tourne (sinon on viserait toujours mon bord).
function TableLayout3D.orbit(plan: CameraPlan, yaw: number, pitch: number): CameraPlan
	local start = plan.target
	local turn = math.min(1, math.abs(yaw) / TableLayout3D.ORBIT.recenterYaw)
	local target: Vec3 = { x = start.x * (1 - turn), y = start.y, z = start.z * (1 - turn) }

	-- position de l'œil autour du centre de la table (pivot), en coordonnées polaires
	local dx, dy, dz = plan.eye.x, plan.eye.y - start.y, plan.eye.z
	local horizontal = math.sqrt(dx * dx + dz * dz)
	local distance = math.sqrt(horizontal * horizontal + dy * dy)
	local tilt =
		math.clamp(math.atan2(dy, horizontal) + pitch, TableLayout3D.ORBIT.minTilt, TableLayout3D.ORBIT.maxTilt)
	local heading = math.atan2(dx, dz) + yaw
	local flat = math.cos(tilt) * distance
	return {
		eye = {
			x = math.sin(heading) * flat,
			y = start.y + math.sin(tilt) * distance,
			z = math.cos(heading) * flat,
		},
		target = target,
	}
end

-- Tourner la tête : l'œil reste à ma place, le regard pivote (yaw > 0 : vers la gauche ; pitch > 0 : vers
-- le haut), en radians, depuis le regard de départ vers la table.
function TableLayout3D.look(plan: CameraPlan, yaw: number, pitch: number): CameraPlan
	local eye = plan.eye
	local dx, dy, dz = plan.target.x - eye.x, plan.target.y - eye.y, plan.target.z - eye.z
	local flat = math.sqrt(dx * dx + dz * dz)
	local length = math.sqrt(flat * flat + dy * dy)
	local heading = math.atan2(-dx, -dz) + yaw -- 0 = vers -Z (le centre de la table depuis ma place)
	local tilt = math.clamp(math.atan2(dy, flat) + pitch, -math.rad(85), math.rad(85))
	local horizontal = math.cos(tilt) * length
	return {
		eye = eye,
		target = {
			x = eye.x - math.sin(heading) * horizontal,
			y = eye.y + math.sin(tilt) * length,
			z = eye.z - math.cos(heading) * horizontal,
		},
	}
end

-- Caméra à hauteur des yeux, assis à ma place derrière mon support, qui regarde la table.
-- Sur un écran étroit (tablette 4:3), elle recule un peu pour garder toute la zone de jeu en largeur.
-- aspect = largeur / hauteur de l'écran ; verticalFov en degrés (Camera.FieldOfView).
function TableLayout3D.camera(aspect: number, verticalFov: number): CameraPlan
	local table3d = TableLayout3D.TABLE
	local settings = TableLayout3D.CAMERA
	local target: Vec3 = { x = 0, y = 0, z = settings.targetZ }
	local eye: Vec3 = { x = 0, y = settings.eyeHeight, z = table3d.depth / 2 + settings.eyeBack }
	-- la zone de jeu doit tenir dans sa part de largeur : sinon on recule le long de l'axe de visée
	local tanH = math.tan(math.rad(verticalFov) / 2) * aspect
	local dz, dy = eye.z - target.z, eye.y - target.y
	local distance = math.sqrt(dz * dz + dy * dy)
	local needed = (table3d.playWidth / 2) / (settings.horizontalShare * tanH)
	if needed > distance then
		local grow = needed / distance
		eye = { x = 0, y = target.y + dy * grow, z = target.z + dz * grow }
	end
	return { eye = eye, target = target }
end

return TableLayout3D
