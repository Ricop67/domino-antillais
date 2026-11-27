--!strict
-- RemoteEvents de la table de jeu. Le serveur les crée, le client les attend.
-- Contrat :
--   PlayMove   client -> serveur : { tileId: number, side: "left" | "right" }
--   Pass       client -> serveur : aucun argument (boudé)
--   GameState  serveur -> client : ClientView (voir server/GameService), SA main uniquement

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "GameRemotes"
local EVENT_NAMES = { "PlayMove", "Pass", "GameState" }

export type PlayRequest = {
	tileId: number,
	side: "left" | "right",
}

export type Remotes = {
	PlayMove: RemoteEvent,
	Pass: RemoteEvent,
	GameState: RemoteEvent,
}

local function createFolder(): Instance
	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for _, name in EVENT_NAMES do
		local event = Instance.new("RemoteEvent")
		event.Name = name
		event.Parent = folder
	end
	-- parenté en dernier : le client voit le dossier complet
	folder.Parent = ReplicatedStorage
	return folder
end

local folder = if RunService:IsServer() then createFolder() else ReplicatedStorage:WaitForChild(FOLDER_NAME)

local function getEvent(name: string): RemoteEvent
	return folder:WaitForChild(name) :: RemoteEvent
end

local remotes: Remotes = {
	PlayMove = getEvent("PlayMove"),
	Pass = getEvent("Pass"),
	GameState = getEvent("GameState"),
}

return remotes
