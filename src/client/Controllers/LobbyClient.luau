--!strict
-- Contrôleur du salon : menu (Jouer, table privée), code à partager, lancer, quitter.
-- Aucun require ni API Roblox (testé sous Lune). Le serveur valide tout ; ici, seulement l'affichage et les envois.

-- Types recopiés de server/Lobby (LobbyState).
export type LobbyError = "server_full" | "invalid_code" | "code_not_found" | "table_unavailable"

export type LobbyState = {
	status: "menu" | "seated",
	isPrivate: boolean,
	code: string?,
	isOwner: boolean,
	error: LobbyError?,
}

export type LobbyPayload = {
	action: "play" | "createPrivate" | "joinPrivate" | "start" | "leave",
	code: string?,
}

export type LobbyModel = {
	screen: "menu" | "table",
	busy: boolean, -- requête envoyée, réponse attendue : boutons désactivés
	errorText: string?,
	isPrivate: boolean,
	code: string?, -- table privée : code à afficher
	canStart: boolean, -- créateur d'une table privée en attente
}

export type Deps = {
	send: (payload: LobbyPayload) -> (),
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: LobbyModel) -> (),
}

export type LobbyClient = {
	onLobbyState: (state: LobbyState) -> (),
	-- phase de la table reçue par GameState (le bouton Lancer n'a de sens qu'en attente)
	onTablePhase: (phase: string) -> (),
	play: () -> boolean,
	createPrivate: () -> boolean,
	joinPrivate: (typed: string) -> boolean,
	start: () -> boolean,
	leave: () -> boolean,
	getModel: () -> LobbyModel,
}

local LobbyClient = {}

LobbyClient.BUSY_TIMEOUT_SECONDS = 3
LobbyClient.CODE_LENGTH = 4

LobbyClient.ERROR_TEXTS = table.freeze({
	server_full = "Toutes les tables sont occupées, réessaie dans un instant.",
	invalid_code = "Code invalide : 4 lettres ou chiffres.",
	code_not_found = "Aucune table avec ce code.",
	table_unavailable = "Cette table est complète ou la partie a déjà commencé.",
} :: { [LobbyError]: string })

-- Mise en forme légère avant envoi (espaces retirés, majuscules) ; le serveur fait la vraie vérification.
function LobbyClient.cleanCode(typed: string): string
	return string.upper((string.gsub(typed, "%s", "")))
end

function LobbyClient.new(deps: Deps): LobbyClient
	local state: LobbyState = { status = "menu", isPrivate = false, code = nil, isOwner = false, error = nil }
	local tablePhase = "Waiting"
	local busy = false
	local localError: string? = nil
	local cancelBusy: (() -> ())? = nil

	local function buildModel(): LobbyModel
		local seated = state.status == "seated"
		local serverError = state.error
		return {
			screen = if seated then "table" else "menu",
			busy = busy,
			errorText = localError or (if serverError then LobbyClient.ERROR_TEXTS[serverError] else nil),
			isPrivate = seated and state.isPrivate,
			code = if seated then state.code else nil,
			canStart = seated and state.isPrivate and state.isOwner and tablePhase == "Waiting",
		}
	end

	local function notify()
		deps.onChanged(buildModel())
	end

	local function clearBusy()
		busy = false
		local cancel = cancelBusy
		cancelBusy = nil
		if cancel then
			cancel()
		end
	end

	-- Une requête à la fois ; débloqué par la réponse du serveur ou après un délai.
	local function sendRequest(payload: LobbyPayload): boolean
		if busy then
			return false
		end
		busy = true
		localError = nil
		cancelBusy = deps.schedule(LobbyClient.BUSY_TIMEOUT_SECONDS, function()
			cancelBusy = nil
			busy = false
			notify()
		end)
		deps.send(payload)
		notify()
		return true
	end

	local client = {} :: LobbyClient

	function client.onLobbyState(newState: LobbyState)
		state = newState
		if newState.status == "seated" then
			tablePhase = "Waiting"
		end
		clearBusy()
		notify()
	end

	function client.onTablePhase(phase: string)
		if phase ~= tablePhase then
			tablePhase = phase
			clearBusy() -- « Lancer » n'a pas d'autre réponse que le début de la partie
			notify()
		end
	end

	function client.play(): boolean
		return state.status == "menu" and sendRequest({ action = "play" })
	end

	function client.createPrivate(): boolean
		return state.status == "menu" and sendRequest({ action = "createPrivate" })
	end

	function client.joinPrivate(typed: string): boolean
		if state.status ~= "menu" then
			return false
		end
		local code = LobbyClient.cleanCode(typed)
		if #code ~= LobbyClient.CODE_LENGTH then
			localError = LobbyClient.ERROR_TEXTS.invalid_code
			notify()
			return false
		end
		return sendRequest({ action = "joinPrivate", code = code })
	end

	function client.start(): boolean
		return buildModel().canStart and sendRequest({ action = "start" })
	end

	function client.leave(): boolean
		return state.status == "seated" and sendRequest({ action = "leave" })
	end

	function client.getModel(): LobbyModel
		return buildModel()
	end

	return client
end

return LobbyClient
