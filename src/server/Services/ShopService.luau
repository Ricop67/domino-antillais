--!strict
-- Achats en Robux : nappes et coups finals vendus en Game Pass. La possession est TOUJOURS vérifiée par le serveur
-- auprès de Roblox (jamais sur la parole du client), puis enregistrée dans le profil (DataService).
-- Aucune boîte au hasard, aucune mise, aucune pièce vendue contre des Robux.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))
local FinisherCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FinisherCatalog"))
local DataService = require(script.Parent.DataService)

local ShopService = {}

local synced: { [Player]: boolean } = {}

-- Vérifie les Game Passes déjà achetés (à appeler une fois, quand le profil du joueur est chargé).
function ShopService.syncPasses(player: Player)
	if synced[player] then
		return
	end
	synced[player] = true
	for _, cloth in ClothCatalog.LIST do
		local passId = cloth.price.gamePassId
		if cloth.price.kind == "robux" and passId > 0 then
			local ok, owns = pcall(function(): boolean
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok and owns then
				DataService.grantCloth(player, cloth.id)
			end
		end
	end
	for _, entry in FinisherCatalog.LIST do
		local passId = entry.price.gamePassId
		if entry.price.kind == "robux" and passId > 0 then
			local ok, owns = pcall(function(): boolean
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok and owns then
				DataService.grantFinisher(player, entry.id)
			end
		end
	end
end

function ShopService.start()
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, gamePassId: number, purchased: boolean)
			if not purchased then
				return
			end
			local cloth = ClothCatalog.byGamePass(gamePassId)
			if cloth then
				DataService.grantCloth(player, cloth.id)
			end
			local finisher = FinisherCatalog.byGamePass(gamePassId)
			if finisher then
				DataService.grantFinisher(player, finisher.id)
			end
		end
	)
	Players.PlayerRemoving:Connect(function(player: Player)
		synced[player] = nil
	end)
end

return ShopService
