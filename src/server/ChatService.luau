--!strict
-- Tchatche côté serveur : valide la phrase demandée et limite la fréquence (anti-spam).
-- Aucune API Roblox ni require : la liste des phrases et l'horloge sont injectées (testé sous Lune).

export type Deps = {
	now: () -> number,
	isKnownPhrase: (id: string) -> boolean,
}

export type ChatService = {
	-- payload vient du client : { phraseId: string }. Renvoie l'identifiant accepté, ou nil.
	handle: (userId: number, payload: any) -> string?,
	forget: (userId: number) -> (),
}

local ChatService = {}

ChatService.MIN_INTERVAL = 2.5 -- secondes entre deux phrases d'un même joueur
ChatService.BURST_WINDOW = 30 -- secondes
ChatService.BURST_MAX = 6 -- phrases au plus sur cette fenêtre
local MAX_ID_LENGTH = 32

function ChatService.new(deps: Deps): ChatService
	local history: { [number]: { number } } = {}

	local function handle(userId: number, payload: any): string?
		if typeof(payload) ~= "table" then
			return nil
		end
		local phraseId = rawget(payload, "phraseId")
		if typeof(phraseId) ~= "string" or #phraseId > MAX_ID_LENGTH or not deps.isKnownPhrase(phraseId) then
			return nil
		end

		local now = deps.now()
		local recent: { number } = {}
		for _, t in history[userId] or {} do
			if now - t < ChatService.BURST_WINDOW then
				table.insert(recent, t)
			end
		end
		history[userId] = recent
		local last = recent[#recent]
		if last and now - last < ChatService.MIN_INTERVAL then
			return nil
		end
		if #recent >= ChatService.BURST_MAX then
			return nil
		end
		table.insert(recent, now)
		return phraseId
	end

	return {
		handle = handle,
		forget = function(userId: number)
			history[userId] = nil
		end,
	}
end

return ChatService
