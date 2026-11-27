--!strict
-- Projection perspective simple (comme une caméra Roblox) pour vérifier un cadrage sous Lune.

export type Vec3 = { x: number, y: number, z: number }

local function sub(a: Vec3, b: Vec3): Vec3
	return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }
end

local function dot(a: Vec3, b: Vec3): number
	return a.x * b.x + a.y * b.y + a.z * b.z
end

local function cross(a: Vec3, b: Vec3): Vec3
	return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x }
end

local function normalize(a: Vec3): Vec3
	local length = math.sqrt(dot(a, a))
	return { x = a.x / length, y = a.y / length, z = a.z / length }
end

-- Renvoie la position à l'écran (0..1, origine en haut à gauche) et la profondeur.
local function project(
	eye: Vec3,
	target: Vec3,
	aspect: number,
	verticalFov: number,
	point: Vec3
): (number, number, number)
	local forward = normalize(sub(target, eye))
	local right = normalize(cross(forward, { x = 0, y = 1, z = 0 }))
	local up = cross(right, forward)
	local relative = sub(point, eye)
	local depth = dot(relative, forward)
	local tanV = math.tan(math.rad(verticalFov) / 2)
	local tanH = tanV * aspect
	local ndcX = dot(relative, right) / (depth * tanH)
	local ndcY = dot(relative, up) / (depth * tanV)
	return (ndcX + 1) / 2, (1 - ndcY) / 2, depth
end

return { project = project }
