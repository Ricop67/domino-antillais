--!strict
-- Point d'entrée client : relie GameState, le contrôleur et l'écran de jeu.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Controllers = script.Parent.Controllers
local ClientSettings = require(Controllers.ClientSettings)
local Effects = require(Controllers.Effects)
local GameClient = require(Controllers.GameClient)
local TableView = require(Controllers.TableView)

-- mobile : pas de joystick ni d'inventaire par-dessus la main, écran en paysage
GuiService.TouchControlsEnabled = false
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local settings = ClientSettings.new()
local effects = Effects.new(settings)
local view: TableView.TableView

local client = GameClient.new({
	sendPlay = function(payload: GameClient.PlayPayload)
		Remotes.PlayMove:FireServer(payload)
	end,
	sendPass = function()
		Remotes.Pass:FireServer()
	end,
	schedule = function(seconds: number, callback: () -> ()): () -> ()
		local thread = task.delay(seconds, callback)
		return function()
			if coroutine.status(thread) == "suspended" then
				task.cancel(thread)
			end
		end
	end,
	hooks = effects.hooks,
	onChanged = function(model: GameClient.DisplayModel)
		view.render(model)
	end,
})

view = TableView.new(playerGui, {
	onTileTap = function(tileId: number)
		client.tapTile(tileId)
	end,
	onSideChoice = function(side: GameClient.Side)
		client.chooseSide(side)
	end,
	onPass = function()
		client.pressPass()
	end,
	getStatusText = function(): string
		return client.getStatusText(serverNow())
	end,
}, {
	settings = settings,
	onTileLanded = effects.onTileLanded,
})
effects.setShakeTarget(view.shakeTarget)

view.render(client.getModel())
Remotes.GameState.OnClientEvent:Connect(client.onGameState)
