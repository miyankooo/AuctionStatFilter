local _, ns = ...

-- Blizzard's own Auction House: the Stats button beside its Filter button, and browse rows that miss the chosen stats
-- faded
EventUtil.ContinueOnAddOnLoaded("Blizzard_AuctionHouseUI", function()
    local searchBar = AuctionHouseFrame.SearchBar
    ns.Filter.CreateDropdown(searchBar, searchBar.FilterButton, "LEFT")

    local browse = AuctionHouseFrame.BrowseResultsFrame
    ns.Fade.Attach(browse, browse.ItemList.ScrollBox)
end)
