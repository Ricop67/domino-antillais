--!strict
-- RemoteEvents du jeu. Le serveur les crée, le client les attend.
-- Contrat :
--   PlayMove      client -> serveur : { tileId: number, side: "left" | "right" }
--   Pass          client -> serveur : aucun argument (boudé)
--   GameState     serveur -> client : ClientView (voir server/GameService), SA main uniquement
--   LobbyRequest  client -> serveur : { action: "play" | "createPrivate" | "start" | "leave" }
--                                     ou { action: "joinPrivate", code: string }
--   LobbyState    serveur -> client : LobbyState (voir server/Lobby) : menu ou assis, code privé, erreur
--   PlayerData    serveur -> client : PublicData (voir server/PlayerStats) : SES pièces, stats et réglages
--   SaveSettings  client -> serveur : réglages { viewMode, viewModeChosen, effectsEnabled, shakeLevel, soundEnabled, cloth, ... }
--   QuickChat     client -> serveur : { phraseId: string } (phrase prédéfinie, voir shared/QuickChat)
--   ChatBubble    serveur -> client : { seat: number, phraseId: string } (joueurs de la même table)
--   ShopRequest   client -> serveur : { clothId: string } ou { finisherId: string } (achat en pièces ;
--                                     Robux = Game Pass, vu par le serveur)
--   Look          client -> serveur : { yaw: number, pitch: number } (degrés : où je regarde, tête qui tourne)
--   LookState     serveur -> client : { seat: number, yaw: number, pitch: number } (les autres de la table)
--   PackRequest   client -> serveur : aucun argument (ouvrir un sac madras gagné en jouant)
--   PackResult    serveur -> client : { rewards: { { rarity, kind, id?, amount } } } (tirage du serveur)
--   StudioDebug   client -> serveur : { action: "boost" | "finisher" } ; écouté UNIQUEMENT dans Studio
--   StudioDebugResult serveur -> client : { action: string, ok: boolean } (message de confirmation)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "GameRemotes"
local EVENT_NAMES = {
	"PlayMove",
	"Pass",
	"GameState",
	"LobbyRequest",
	"LobbyState",
	"PlayerData",
	"SaveSettings",
	"QuickChat",
	"ChatBubble",
	"ShopRequest",
	"StudioDebug",
	"StudioDebugResult",
	"PackRequest",
	"PackResult",
	"Look",
	"LookState",
}

export type PlayRequest = {
	tileId: number,
	side: "left" | "right",
}

export type Remotes = {
	PlayMove: RemoteEvent,
	Pass: RemoteEvent,
	GameState: RemoteEvent,
	LobbyRequest: RemoteEvent,
	LobbyState: RemoteEvent,
	PlayerData: RemoteEvent,
	SaveSettings: RemoteEvent,
	QuickChat: RemoteEvent,
	ChatBubble: RemoteEvent,
	ShopRequest: RemoteEvent,
	StudioDebug: RemoteEvent,
	StudioDebugResult: RemoteEvent,
	PackRequest: RemoteEvent,
	PackResult: RemoteEvent,
	Look: RemoteEvent,
	LookState: RemoteEvent,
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
	LobbyRequest = getEvent("LobbyRequest"),
	LobbyState = getEvent("LobbyState"),
	PlayerData = getEvent("PlayerData"),
	SaveSettings = getEvent("SaveSettings"),
	QuickChat = getEvent("QuickChat"),
	ChatBubble = getEvent("ChatBubble"),
	ShopRequest = getEvent("ShopRequest"),
	StudioDebug = getEvent("StudioDebug"),
	StudioDebugResult = getEvent("StudioDebugResult"),
	PackRequest = getEvent("PackRequest"),
	PackResult = getEvent("PackResult"),
	Look = getEvent("Look"),
	LookState = getEvent("LookState"),
}

return remotes
