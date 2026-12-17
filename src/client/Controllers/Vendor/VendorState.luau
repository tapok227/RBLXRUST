--!strict
-- Общее состояние VendorController: активный торговец, предложения, ссылки на UI.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type VendorId = Types.VendorId
type VendorOffer = Types.VendorOffer
type OfferCardUI = {
	Offer: VendorOffer,
	OwnedLabel: TextLabel,
	BuyOneButton: TextButton,
	BuyFiveButton: TextButton?,
	CardStroke: UIStroke,
}

export type VendorControllerApi = {
	SetOpen: (open: boolean) -> (),
}

local VendorState = {}

local COLOR_BUY_PILL = Color3.fromRGB(55, 130, 210)
VendorState.COLOR_BUY_PILL = COLOR_BUY_PILL
local COLOR_SELL_PILL = Color3.fromRGB(210, 140, 50)
VendorState.COLOR_SELL_PILL = COLOR_SELL_PILL
local COLOR_AFFORD = Color3.fromRGB(115, 225, 130)
VendorState.COLOR_AFFORD = COLOR_AFFORD
local COLOR_MISSING = Color3.fromRGB(235, 105, 105)
VendorState.COLOR_MISSING = COLOR_MISSING
local COLOR_BTN_READY = Color3.fromRGB(58, 135, 78)
VendorState.COLOR_BTN_READY = COLOR_BTN_READY
local COLOR_BTN_DISABLED = Color3.fromRGB(58, 60, 70)
VendorState.COLOR_BTN_DISABLED = COLOR_BTN_DISABLED
local COLOR_FEEDBACK_OK = Color3.fromRGB(40, 115, 62)
VendorState.COLOR_FEEDBACK_OK = COLOR_FEEDBACK_OK
VendorState.mainFrame = nil :: Frame?
VendorState.accentBar = nil :: Frame?
VendorState.titleLabel = nil :: TextLabel?
VendorState.roleLabel = nil :: TextLabel?
VendorState.scrapLabel = nil :: TextLabel?
VendorState.offerListFrame = nil :: ScrollingFrame?
VendorState.starterKitCard = nil :: Frame?
VendorState.starterKitStatusLabel = nil :: TextLabel?
VendorState.starterKitClaimBtn = nil :: TextButton?
VendorState.starterKitStroke = nil :: UIStroke?
VendorState.feedbackBanner = nil :: Frame?
VendorState.feedbackLabel = nil :: TextLabel?
local offerCards: { OfferCardUI } = {}
VendorState.offerCards = offerCards
VendorState.activeVendorId = nil :: VendorId?

return VendorState
