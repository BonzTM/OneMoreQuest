local addonName, ns = ...

-- Auctionator: auction prices for what quests give and drop, through its public API, as a "prices" provider
-- (Prices.lua). Registered through OneMoreQuest's public API, as Auctionator itself could (docs/API.md).
ns.PublicAPI.getOwnInterface().RegisterIntegration({
    id = "Auctionator",
    by = addonName,
    addon = "Auctionator",
    label = "Auctionator",
    about = "Auction prices for rewards and drops, in the quests' worth (the Use auction prices setting).",
    detect = function()
        local auctionator = _G.Auctionator
        return type(auctionator) == "table"
            and type(auctionator.API) == "table"
            and type(auctionator.API.v1) == "table"
            and type(auctionator.API.v1.GetAuctionPriceByItemID) == "function"
    end,
    providers = {
        prices = {
            getPrice = function(itemId)
                return _G.Auctionator.API.v1.GetAuctionPriceByItemID(addonName, itemId)
            end,
        },
    },
})
