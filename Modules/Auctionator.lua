local _, ns = ...

-- Optional Auctionator Shopping tab hook: Stats right of Add To List, non-matching result rows faded.
if not Auctionator then return end

-- Auctionator builds its frames on or shortly after the first Auction House visit, so retry setup briefly.
local RETRY_SECONDS, RETRY_LIMIT = 0.5, 20

local dropdown, fading

local function ensure()
    local shopping = AuctionatorShoppingFrame
    if not shopping then return false end

    local searchOptions = shopping.SearchOptions
    if not dropdown and searchOptions and searchOptions.AddToListButton then
        -- 4 px gap matches Auctionator's button row and keeps the reset X inside AuctionHouseFrame's right edge.
        dropdown = ns.Filter.CreateDropdown(searchOptions, searchOptions.AddToListButton, "RIGHT", HelpTip.Alignment.Right, 4)
    end
    local listing = shopping.ResultsListing
    if not fading and listing and listing.ScrollArea and listing.ScrollArea.ScrollBox then
        ns.Fade.Attach(listing, listing.ScrollArea.ScrollBox)
        fading = true
    end
    return dropdown ~= nil and fading == true
end

local function ensureLater(attempt)
    if ensure() or attempt >= RETRY_LIMIT then return end
    C_Timer.After(RETRY_SECONDS, function() ensureLater(attempt + 1) end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function(self)
    if ensure() then
        self:UnregisterEvent("AUCTION_HOUSE_SHOW")
    else
        ensureLater(1)
    end
end)
