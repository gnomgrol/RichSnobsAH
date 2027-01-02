-- The pages in the right half of the summons window (UI/SummonsWindow.lua): the
-- drivers at your place, those everywhere, the channels, all places by the hour, what
-- you earned, what happened, and your texts and alerts. Each has a name, Create(frame)
-- for the first time it shows, Draw() whenever something changed, and ticks when it
-- counts seconds.

local _, addon = ...
local UI, Flat, Summons, Wuber = addon.UI, addon.Flat, addon.Summons, addon.Wuber
local C = Flat.colors
local Rate, Clock = Wuber.Rate, Wuber.Clock

local WIDTH = 556
local ROW = 28

local Pages = {}
Summons.Pages = Pages

local TONES = {} -- [a color of Wuber.StateText] = ours
for name, color in pairs(Wuber.TONES) do TONES[color] = C[name] end

local Money = Flat.Money
local function Same(a, b) return a:lower() == b:lower() end

-- A box at the top left that filters a page's list while you type; page.find is
-- what stands in it, in lower case.
local function Search(page, frame, width, hint)
    page.find = ""
    page.search = Flat.Input(frame, width, 28, function(text)
        page.find = strtrim(text):lower()
        Summons.Draw()
    end, true)
    page.search:SetPoint("TOPLEFT")
    page.search:SetTextInsets(28, 10, 0, 0)
    page.search.hint:SetPoint("LEFT", 28, 0)
    page.search.hint:SetText(hint)
    local icon = Flat.Icon(page.search, "search", 14, C.dim)
    icon:SetPoint("LEFT", 9, 0)
end

local function Page(name, ticks)
    local page = { name = name, ticks = ticks }
    Pages[#Pages + 1] = page
    return page
end

-- The names over a list's columns: { text, right edge } or { text, left edge, true }.
local function Heads(parent, top, columns)
    for _, column in ipairs(columns) do
        local head = Flat.Text(parent, 11, C.dim, column[3] and "LEFT" or "RIGHT")
        head:SetText(column[1])
        if column[3] then
            head:SetPoint("TOPLEFT", column[2], -top)
        else
            head:SetPoint("TOPRIGHT", parent, "TOPLEFT", column[2], -top)
        end
    end
end

-- A text of a row that ends at x, or with left starts there and is so wide.
local function Cell(row, x, width, left, size, bold)
    local cell = Flat.Text(row, size or 12, nil, left and "LEFT" or "RIGHT", bold)
    cell:SetWidth(width)
    cell:SetPoint("LEFT", left and x or x - width, 0)
    return cell
end

-- A number with its name under it.
local function Tile(parent, i, of, top, name)
    local gap = 8
    local width = (WIDTH - (of - 1) * gap) / of
    local tile = Flat.Card(parent)
    tile:SetSize(width, 54)
    tile:SetPoint("TOPLEFT", (i - 1) * (width + gap), -top)
    tile.value = Flat.Text(tile, 16, nil, "LEFT", true)
    tile.value:SetPoint("TOPLEFT", 12, -9)
    tile.name = Flat.Text(tile, 11, C.soft)
    tile.name:SetPoint("BOTTOMLEFT", 12, 9)
    tile.name:SetText(name)
    return tile
end

--------------------------------------------------------------------------------
-- The drivers at your place
--------------------------------------------------------------------------------

local here = Page("Here", true)

-- What a driver asks; for you that of all channels you're in.
function Summons.PriceText(data)
    if not data.asks then return Money(data.price) end
    return data.asks == data.most and Money(data.asks) or Money(data.asks) .. " - " .. Money(data.most)
end

-- Whether your prices follow the others by themselves, and which way.
local MODES = { { text = "Off" }, { text = "Undercut", mode = "undercut" }, { text = "Match", mode = "match" },
    { text = "Max", mode = "max" } }
local MODE_TEXTS = { mixed = "Mixed" }
for _, way in ipairs(MODES) do MODE_TEXTS[way.mode or "off"] = way.text end

local function ModeText(mode) return MODE_TEXTS[mode or "off"] end

local function AutoMenu(owner)
    local items, now = { { text = "Auto price" } }, Wuber:AutoPrice()
    for _, way in ipairs(MODES) do
        items[#items + 1] = { text = way.text, on = way.mode == now, click = function()
            Wuber:SetAutoPrice(way.mode)
            Summons.Draw()
        end }
    end
    Flat.Menu(owner, items)
end

local AUTO_TITLES = { undercut = "1s below cheapest", match = "Cheapest other price", max = "Highest shared price",
    mixed = "Auto price" }

-- Your price on every channel, and the next one where it is about to change.
local function AutoTip(tip)
    local all = Wuber:AutoPrice()
    tip:Title(AUTO_TITLES[all])
    for _, channel in ipairs(Wuber:Channels()) do
        local word = channel.word
        if Wuber.live[word] then
            local price, left = Wuber:AimOn(word)
            local mode = Wuber:AutoOn(word)
            tip:Row(word, (all == "mixed" and Flat.Paint((mode and ModeText(mode) or "Manual") .. "  ", C.soft) or "")
                .. Money((Summons:PriceOn(word)))
                .. (price and Flat.Paint((", then %s in %s"):format(Money(price), Clock(left)), C.soft) or ""))
        end
    end
end

local function DriverTip(tip, row)
    local data = row.data
    tip:Title(data.name)
    if data.order > data.price then
        tip:Row("Some riders rank at", Money(data.order) .. (data.settles and " for " .. Clock(data.settles - GetTime()) or ""))
    end
    if data.was then tip:Row("Old price", ("%s, %s ago"):format(Money(data.was), addon.Age(GetTime() - data.changed))) end
    if data.hour then tip:Row("WUBER HOUR", "Listed first") end
    if data.seats then tip:Row("Free seats", tostring(data.seats)) end
    if data.summon then tip:Row("Summon time", data.summon .. " s") end
    if data.rides and data.seconds >= 60 then
        tip:Row("Rides here", ("%d in %d min"):format(data.rides, math.floor(data.seconds / 60)))
    end
    if data.summons then tip:Row("Total rides", BreakUpLargeNumbers(data.summons)) end
    if #data.channels > 0 then tip:Row("Channels", table.concat(data.channels, ", ")) end
    if data.heard then tip:Row("Last heard", addon.Age(GetTime() - data.heard) .. " ago") end
    if data.shares then tip:Line("Shares riders evenly", C.good) end
end
Summons.DriverTip = DriverTip

-- Whether your price follows on a channel a driver is on too.
local function Follows(data)
    local both = false
    for _, word in ipairs(data.channels) do
        if Wuber.live[word] then
            if Wuber:AutoOn(word) then return true end
            both = true
        end
    end
    return not both and Wuber:AutoPrice() ~= nil
end

-- A driver at your place: match them, ask them to go up, whisper.
local function DriverMenu(row)
    local data = row.data
    if data.mine then return end
    local mine, why = Wuber.mine, Wuber:AskBlock(data)
    local price = mine and Wuber.Against(data)
    local differs, auto = mine ~= nil and price ~= data.price, Follows(data)
    Flat.Menu(row, {
        { text = differs and ("%s to %s"):format(data.price < price and "Lower" or "Raise", Money(data.price))
            .. (auto and " · Requires auto price off" or "") or "Same price",
            off = not differs or auto, click = function() Wuber:Match(data.price, data) end },
        { text = why and "Ask to go up: " .. why or "Ask to go up", off = why ~= nil,
            click = function() Wuber:AskUp(data.key) end },
        { text = "Whisper", click = function() Summons.Tell(data.address) end },
    })
end
Summons.DriverMenu = DriverMenu

-- Sets your price, after a menu when your channels call for different ones.
local function PickPrice(button)
    if Wuber:AutoPrice() then return AutoMenu(button) end
    Wuber:Update() -- theirs may have changed a moment ago
    local all, on = Wuber:PricesTo(button.least)
    if not all or not Wuber.mine then return end
    local own, same, low, high = false, true, math.huge, 0
    for word in pairs(Wuber.live) do
        local price, special = Summons:PriceOn(word)
        own = own or special
        same = same and price == (on and on[word] or Wuber.mine.price)
    end
    local function Everywhere()
        Wuber:SetOwnPrices({})
        Wuber:Match(all)
    end
    if not on then return Everywhere() end
    for _, price in pairs(on) do low, high = math.min(low, price), math.max(high, price) end
    Flat.Menu(button, {
        { text = Money(all) .. " everywhere", on = not own and all == Wuber.mine.price, click = Everywhere },
        { text = "Per channel, " .. (low < high and Money(low) or "up") .. " to " .. Money(high), on = same,
            click = function() Wuber:SetOwnPrices(on) end },
    })
end

-- Two buttons that set your price: to the cheapest other driver's, and to the highest
-- that still shares riders with them. While it follows them by itself, one that says so.
function Summons.PriceButtons(parent, width, height, kind)
    local match = Flat.Button(parent, "", width, height, kind, PickPrice)
    local share = Flat.Button(parent, "", width, height, kind, PickPrice)
    match.least = true
    for _, button in ipairs({ match, share }) do
        button.more = Flat.Icon(button, "down", 10, C.text)
        button.more:SetPoint("RIGHT", -7, 0)
    end
    share:SetPoint("RIGHT", match, "LEFT", -6, 0)
    Flat.Hover(match, function(tip)
        if Wuber:AutoPrice() then AutoTip(tip) else tip:Title("Cheapest other price") end
    end)
    Flat.Hover(share, function(tip) tip:Title("Highest shared price") end)
    local function Set(button, word)
        local mine = Wuber.mine
        local price, several = Wuber:PricesTo(button.least)
        local own = false
        for word in pairs(Wuber.live or {}) do own = own or select(2, Summons:PriceOn(word)) end
        button:SetShown(price ~= nil and mine ~= nil)
        if not price or not mine then return end
        button:SetText(word .. " " .. Money(price))
        button.more:SetShown(several ~= nil)
        button.label:SetPoint("RIGHT", several and -18 or -6, 0)
        button:Fit(width, several and 12 or 0)
        button:SetEnabled(several ~= nil or (own or price ~= mine.price) and price >= Summons.LOWEST)
    end
    return match, function()
        local auto = Wuber:AutoPrice()
        if not auto then
            Set(match, "Match")
            Set(share, "Max")
            return
        end
        share:Hide()
        match:Show()
        match:SetText("Auto " .. ModeText(auto):lower())
        match.more:Show()
        match.label:SetPoint("RIGHT", -18, 0)
        match:Fit(width, 12)
        match:SetEnabled(true)
    end, share
end

local function MakeHere(row)
    row.name = Cell(row, 10, 190, true, 12, true)
    row.riders = Cell(row, 270, 64)
    row.channel = Cell(row, 352, 90)
    row.rate = Cell(row, 420, 60)
    row.price = Cell(row, 536, 110, false, 12, true)
    row:SetScript("OnClick", DriverMenu)
    Flat.Hover(row, DriverTip)
end

local HERE_STATES = { busy = "Busy", paused = "Paused", closed = "Closed" }

-- Your row is blue, and a price that shares riders is green.
local function DrawHere(row, data)
    local open = data.state == "open"
    local color = data.mine and C.accent or open and C.text or C.dim
    row.name:SetText(data.name)
    row.name:SetTextColor(unpack(color))
    row.riders:SetText(open and (data.riders > 0 and tostring(data.riders) or "-") or HERE_STATES[data.state] or "...")
    row.riders:SetTextColor(unpack(open and C.text or C.dim))
    local more = #data.channels - 1
    row.channel:SetText((data.channels[1] or "?") .. (more > 0 and Flat.Paint(" +" .. more, C.dim) or ""))
    row.channel:SetTextColor(unpack(open and C.soft or C.dim))
    row.rate:SetText(Rate(data.perHour))
    row.rate:SetTextColor(unpack(data.perHour and open and C.text or C.dim))
    row.price:SetText(Summons.PriceText(data))
    row.price:SetTextColor(unpack((data.shares or data.even) and C.good or open and C.text or C.dim))
end

local function StandingsTip(tip)
    tip:Title("Your rides/h")
    for _, standing in ipairs(Wuber.STANDINGS) do
        local rides, seconds = Wuber:RidesWhile(standing[1])
        tip:Row(standing[2], seconds < 600 and "?" or Rate(rides * 3600 / seconds))
    end
end

local function WaitTip(tip)
    local now, average, _, rare = Wuber:Wait()
    tip:Title("Wait time")
    if not now then return end
    tip:Row("Open since last ride", Clock(now))
    if average then tip:Row("Average", Clock(average)) end
    if rare then tip:Line("Unusually long", C.bad) end
end

function here:Create(frame)
    self.title = Flat.Text(frame, 18, nil, "LEFT", true)
    self.title:SetPoint("TOPLEFT", 0, -2)
    self.state = Flat.Text(frame, 12)
    self.state:SetPoint("TOPLEFT", 0, -28)
    self.notice = Flat.Text(frame, 12, C.warn)
    self.notice:SetPoint("TOPLEFT", 0, -46)
    self.match, self.DrawPrices, self.share = Summons.PriceButtons(frame, 118, 34, "primary")
    self.match:SetPoint("TOPRIGHT", 0, -4)
    self.title:SetPoint("RIGHT", self.share, "LEFT", -10, 0)
    self.tiles = {}
    for i, name in ipairs({ "Rides/h here", "Your share", "Shared up to", "Last ride" }) do
        self.tiles[i] = Tile(frame, i, 4, 70, name)
    end
    Flat.Hover(self.tiles[2], StandingsTip)
    Flat.Hover(self.tiles[4], WaitTip)
    Heads(frame, 138, { { "Driver", 10, true }, { "Riders", 270 }, { "Channel", 352 }, { "Rides/h", 420 }, { "Price", 536 } })
    self.list = Flat.List(frame, ROW, MakeHere, DrawHere)
    self.list:SetPoint("TOPLEFT", 0, -156)
    self.list:SetPoint("BOTTOMRIGHT")
end

function here:Draw()
    self.title:SetText(Wuber.place and Wuber.place ~= "" and Wuber.place or Summons:Place())
    local text, color = Wuber.StateText()
    self.state:SetText(text)
    self.state:SetTextColor(unpack(TONES[color] or C.text))
    self.notice:SetText(Wuber.OldPriceText() or "")

    self.DrawPrices()

    local perHour, yours, rides = Wuber:RidesHere()
    self.tiles[1].value:SetText(Rate(perHour))
    self.tiles[2].value:SetText(perHour and rides > 0 and ("%d%%"):format(math.floor(yours / rides * 100 + 0.5)) or "-")
    self.tiles[3].value:SetText(Wuber.share and Money(Wuber.share) or "-")
    local since = Wuber:SinceLastRide()
    self.tiles[4].value:SetText(since and addon.Age(since) or "-")
    self.tiles[4].value:SetTextColor(unpack(Summons:IsOpen() and select(4, Wuber:Wait()) and C.bad or C.text))
    self.list:SetData(Wuber.rows, "No drivers here")
end

--------------------------------------------------------------------------------
-- The drivers everywhere
--------------------------------------------------------------------------------

local everywhere = Page("Drivers", true)
local ORDERS = { "Place", "Price", "Drivers" }

local PORT = { asked = "Asked", taken = "Accepted", queued = "In line", invited = "Invited", casting = "Summoning",
    portal = "Summon sent", here = "Arrived" }

-- What there is to say of a driver who isn't simply free.
local function Riding(driver)
    if driver.state ~= "open" then return driver.state == "busy" and "Busy" or "Paused" end
    return driver.riders > 0 and ("%d in line"):format(driver.riders) or "Open"
end

-- Your chat with the request in it, for those whose addon doesn't answer a booking.
local function AskFor(driver) Summons.Tell(driver.address, "summon " .. driver.place) end

local leaving -- { owner, Open, at }: the menu that comes back once you left your group

-- The first lines of a menu to book from: what stands in the way, and the way out of it.
-- Second, whether nothing does. Open(owner) opens that menu once more.
function Summons.BookMenu(owner, Open)
    local port = Summons:Port()
    if port and not port.over then
        return { { text = "Cancel booking", color = C.bad, click = function()
            Summons:Unbook()
            Open(owner)
        end } }, false
    elseif IsInGroup() then
        return { { text = "Requires no group", color = C.warn }, { text = "Leave group", click = function()
            leaving = { owner = owner, Open = Open, at = GetTime() }
            Summons:LeaveGroup()
        end } }, false
    end
    return {}, true
end

addon:On("GROUP_ROSTER_UPDATE", function()
    local menu = leaving
    if not menu or IsInGroup() then return end
    leaving = nil
    if GetTime() - menu.at < 5 and menu.owner:IsVisible() then menu.Open(menu.owner) end
end)

local function OnDriverClick(row)
    local driver = row.data.driver
    if not driver then return Summons.Map:Open(row.data.place, row.data) end
    local items, free = {}, false
    if not row.data.here then items, free = Summons.BookMenu(row, OnDriverClick) end
    items[#items + 1] = { text = "Book", off = not free or row.data.here or driver.state == "paused",
        click = function() Summons:Book(driver) end }
    items[#items + 1] = { text = "Whisper", click = function()
        if row.data.here then Summons.Tell(driver.address) else AskFor(driver) end
    end }
    Flat.Menu(row, items)
end

local function DriverTip(tip, row)
    local driver = row.data.driver
    if not driver then return end
    tip:Title(driver.name)
    tip:Row("Price", Money(driver.price))
    tip:Row("Status", Riding(driver))
    if driver.channel then tip:Row("Channel", driver.channel) end
    if driver.heard then tip:Row("Last heard", addon.Age(GetTime() - driver.heard) .. " ago") end
    if not row.data.here and IsInGroup() then tip:Line("Requires no group", C.warn) end
end

local function MakeDriver(row)
    row.card = Flat.Shape(row, "round5", C.card)
    row.card:SetPoint("TOPLEFT", 0, -2)
    row.card:SetPoint("BOTTOMRIGHT", 0, 2)
    row.name = Cell(row, 10, 210, true)
    row.state = Cell(row, 230, 90, true, 11)
    row.channel = Cell(row, 366, 60, false, 11)
    row.price = Cell(row, 456, 86, false, 12, true)
    row.book = Flat.Button(row, "Book", 60, 22, "soft", function() Summons:Book(row.data.driver) end)
    row.book:SetPoint("RIGHT", -4, 0)
    row.map = Flat.IconButton(row, "pin", 22, function() Summons.Map:Open(row.data.place, row.data) end, "Show on map")
    row.map:SetPoint("RIGHT", -4, 0)
    row:SetScript("OnClick", OnDriverClick)
    Flat.Hover(row, DriverTip)
end

local function DrawDriver(row, data)
    local driver = data.driver
    row.card:SetShown(not driver)
    row.book:SetShown(driver ~= nil and not data.here)
    row.map:SetShown(not driver and data.map ~= nil)
    row.name:SetPoint("LEFT", driver and 22 or 10, 0)
    if not driver then
        row.name:SetText(data.place)
        row.name:SetTextColor(unpack(data.here and C.accent or C.text))
        row.state:SetText(data.count == 0 and "No drivers" or data.count == 1 and "1 driver" or data.count .. " drivers")
        row.state:SetTextColor(unpack(C.soft))
        row.channel:SetText("")
        row.price:SetText(data.wanted and Flat.Paint(("%d waiting"):format(data.wanted.count), C.warn)
            or data.low and Flat.Paint("from ", C.dim) .. Money(data.low) or "")
        row.price:SetTextColor(unpack(C.text))
        return
    end
    local open = driver.state == "open"
    row.name:SetText(driver.name)
    row.name:SetTextColor(unpack(open and C.text or C.dim))
    row.state:SetText(Riding(driver))
    row.state:SetTextColor(unpack(open and driver.riders == 0 and C.good or C.dim))
    row.channel:SetText(driver.channel or "")
    row.channel:SetTextColor(unpack(C.dim))
    row.price:SetText(Money(driver.price))
    row.price:SetTextColor(unpack(open and C.text or C.dim))
    row.book:SetEnabled(data.free)
end

-- The places with what the map needs as well: { place, here, stand, drivers, count,
-- low, wanted, map, x, y }, here being the one you sell for, stand the one you stand
-- at, and wanted the riders who wait for a driver there.
local NEAR = 0.04 -- of a map's width: drivers this close stand at the same spot
local spots = {}  -- [place in lower case] = { map, x, y }

-- Where a place is. Every driver sends where they stand, so it is where the most of
-- them do, and it stays there until twice as many stand somewhere else.
local function Spot(place)
    local function Count(map, x, y)
        local count = 0
        for _, driver in ipairs(place.drivers) do
            if driver.map == map and driver.x and driver.y and math.abs(driver.x - x) < NEAR and math.abs(driver.y - y) < NEAR then
                count = count + 1
            end
        end
        return count
    end
    local key, best, most = place.place:lower(), nil, 0
    for _, driver in ipairs(place.drivers) do
        if driver.map and driver.x and driver.y and (driver.x > 0 or driver.y > 0) then
            local count = Count(driver.map, driver.x, driver.y)
            if count > most or count == most and driver.key < best.key then best, most = driver, count end
        end
    end
    local was = spots[key]
    if best and (not was or Count(was.map, was.x, was.y) * 2 <= most) then
        spots[key] = { map = best.map, x = best.x, y = best.y }
    end
    was = best and spots[key]
    if was then place.map, place.x, place.y = was.map, was.x, was.y end
end

function Summons:Everywhere()
    local out, by = {}, {}
    local function At(place)
        local key = place:lower()
        if not by[key] then
            by[key] = { place = place, here = Same(place, self:Place()), drivers = {}, count = 0 }
            out[#out + 1] = by[key]
        end
        return by[key]
    end
    for _, driver in ipairs(self:Drivers(true)) do
        local at = At(driver.place)
        at.drivers[#at.drivers + 1], at.count = driver, at.count + 1
        if driver.state == "open" then at.low = math.min(at.low or driver.price, driver.price) end
    end
    for _, place in ipairs(out) do
        Spot(place)
        place.stand = Same(place.place, self:Here()) or self:Beside(place.map, place.x, place.y)
    end
    for _, wish in pairs(self.Wuber:Wishes()) do At(wish.place).wanted = wish end
    return out
end

local function Before(order)
    return function(a, b)
        if a.here ~= b.here then return a.here end
        if order == 2 and a.low ~= b.low then return (a.low or math.huge) < (b.low or math.huge) end
        if order == 3 and a.count ~= b.count then return a.count > b.count end
        return a.place < b.place
    end
end

function everywhere:Create(frame)
    Search(self, frame, 190, "Place or driver")
    self.order = Flat.Choice(frame, ORDERS, function(index)
        addon.db.summons.order = index
        Summons.Draw()
    end)
    self.order:SetPoint("LEFT", self.search, "RIGHT", 10, 0)
    self.order:Mark(addon.db.summons.order or 1)
    self.pins = Flat.Switch(frame, "Map pins", function(on)
        addon.db.summons.noPins = not on
        Summons.Map:Refresh()
    end)
    self.pins:SetPoint("TOPRIGHT", -62, -5)
    self.port = Flat.Card(frame)
    Flat.Shape(self.port, "ring8", C.accent, 0.6, "BORDER"):SetAllPoints()
    self.port:SetPoint("TOPLEFT", 0, -38)
    self.port:SetPoint("RIGHT")
    self.port:SetHeight(36)
    self.port.text = Flat.Text(self.port, 12)
    self.port.text:SetPoint("LEFT", 12, 0)
    self.port.cancel = Flat.Button(self.port, "Cancel", 66, 24, "soft", function() Summons:Unbook() end)
    self.port.cancel:SetPoint("RIGHT", -6, 0)
    self.port.whisper = Flat.Button(self.port, "Whisper", 72, 24, "primary", function()
        AskFor(self.port.data)
    end)
    self.port.whisper:SetPoint("RIGHT", -6, 0)
    self.list = Flat.List(frame, ROW, MakeDriver, DrawDriver)
    self.list:SetPoint("BOTTOMRIGHT")
end

function everywhere:Draw()
    local port, find = Summons:Port(), self.find
    self.pins:SetOn(not addon.db.summons.noPins)
    self.port:SetShown(port ~= nil)
    self.list:SetPoint("TOPLEFT", 0, port and -82 or -38)
    if port then
        self.port.data = port
        local state = port.over and (port.note or "Over") or PORT[port.state] .. (port.note and ", " .. port.note:lower() or "")
        self.port.text:SetText(("%s  ·  %s  ·  %s  ·  %s"):format(port.name, port.place, Money(port.price),
            Flat.Paint(state, port.over and port.note ~= "Done" and C.bad or C.good)))
        self.port.cancel:SetShown(not port.over)
        self.port.whisper:SetShown(port.over == true and port.note == "No answer")
    end
    local places, rows = Summons:Everywhere(), {}
    table.sort(places, Before(addon.db.summons.order or 1))
    local alone = not IsInGroup() and not (port and not port.over)
    for _, place in ipairs(places) do
        local whole, found = place.place:lower():find(find, 1, true) ~= nil, {}
        for _, driver in ipairs(place.drivers) do
            if whole or driver.name:lower():find(find, 1, true) then
                found[#found + 1] = { driver = driver, here = place.stand, free = alone and not place.stand and driver.state ~= "paused" }
            end
        end
        if whole or #found > 0 then
            rows[#rows + 1] = place
            for _, row in ipairs(found) do rows[#rows + 1] = row end
        end
    end
    self.list:SetData(rows, find ~= "" and "Nothing found" or "No drivers yet")
end

--------------------------------------------------------------------------------
-- The channels
--------------------------------------------------------------------------------

local channels = Page("Channels", true)
local CHANNEL_STATES = { speaking = { "Advertising", C.good }, ["in"] = { "Joined", C.accent }, full = { "Full", C.bad },
    out = { "Not joined", C.dim } }

local function Ago(seconds) return (seconds < 600 and Clock(seconds) or addon.Age(seconds)) .. " ago" end

-- [how your price stands on a channel you're in] = the color of its frame
local STANDS = { cheapest = C.good, shared = C.warn, undercut = C.bad }

local JOINED = { speaking = true, ["in"] = true }

-- The cheapest other price on a channel, and that color.
local function PriceOn(data)
    local low, stands = Wuber:PriceOn(data.word)
    return low, JOINED[data.state] and STANDS[stands] or nil
end

-- Your price on the channel of a card: how it follows the others, or one you set.
local function ChannelMenu(card)
    local data = card.data
    if not Wuber.stand or not JOINED[data.state] then return end
    Wuber:Update()
    local word, items = data.word, { { text = "Auto" } }
    local mode, low, usual = Wuber:AutoOn(word), Wuber:PriceOn(word), addon.db.summons.price
    local price, listed = Summons:PriceOn(word), false
    for _, way in ipairs(MODES) do
        if way.mode then
            items[#items + 1] = { text = way.text, on = way.mode == mode, click = function()
                Wuber:SetAutoPrice(way.mode, word)
                Summons.Draw()
            end }
        end
    end
    items[#items + 1] = { text = "Manual" }
    local function Set(to)
        if Wuber:AutoOn(word) then Wuber:SetAutoPrice(nil, word) end
        Summons:SetPriceOn(word, math.max(to, Summons.LOWEST))
        Wuber:Update()
    end
    local function Item(text, to)
        local on = not mode and not listed and price == to
        listed = listed or on
        items[#items + 1] = { text = text .. " " .. Money(to), on = on, click = function() Set(to) end }
    end
    if low then
        Item("Match", low)
        if Wuber.MaxPrice(low) ~= low then Item("Max", Wuber.MaxPrice(low)) end
    end
    if usual ~= low and not (low and usual == Wuber.MaxPrice(low)) then Item("Usual price", usual) end
    items[#items + 1] = { text = "Other price", on = not mode and not listed, click = function()
        Flat.Ask(card, word, UI.PlainMoney(price), function(text)
            local to = Summons.ReadPrice(text)
            if to then Set(to) end
        end)
    end }
    Flat.Menu(card, items)
end

-- A thin bar that fills until your next offer on the channel of a card.
local function OfferBar(card, left, right, bottom)
    local bar = CreateFrame("Frame", nil, card)
    bar:SetHeight(2)
    bar:SetPoint("BOTTOMLEFT", left, bottom)
    bar:SetPoint("BOTTOMRIGHT", -right, bottom)
    Flat.Shape(bar, nil, C.over):SetAllPoints()
    local fill = Flat.Shape(bar, nil, C.soft, 1, "ARTWORK")
    fill:SetPoint("TOPLEFT")
    fill:SetPoint("BOTTOMLEFT")
    bar:SetScript("OnUpdate", function()
        local from, till = card.data.from, card.data.till
        if not from then return end
        local part = till > from and math.min(1, (GetTime() - from) / (till - from)) or 1
        fill:SetWidth(math.max(0.1, part * bar:GetWidth()))
    end)
    return bar
end

-- [how your price follows] = the strokes of its sign: -, = and +, as left, top, width, height.
local STROKES = { undercut = { { 0, 3, 8, 2 } }, match = { { 0, 1, 8, 2 }, { 0, 5, 8, 2 } },
    max = { { 0, 3, 8, 2 }, { 3, 0, 2, 8 } } }

-- How your price is set on a channel: one of these, or a dot for one you set there.
local function Sign(card)
    local sign = CreateFrame("Frame", nil, card)
    sign:SetSize(8, 8)
    sign.dot = Flat.Icon(sign, "dot", 6, C.accent)
    sign.dot:SetPoint("CENTER")
    sign.strokes = {}
    for i = 1, 2 do sign.strokes[i] = Flat.Shape(sign, nil, C.accent, 1, "ARTWORK") end
    function sign:Mark(what)
        local strokes = STROKES[what]
        self.what = what
        self.dot:SetShown(what == "own")
        for i, line in ipairs(self.strokes) do
            local place = strokes and strokes[i]
            line:SetShown(place ~= nil)
            if place then
                line:SetPoint("TOPLEFT", place[1], -place[2])
                line:SetSize(place[3], place[4])
            end
        end
    end
    return sign
end

-- Makes the card of a channel show how your price stands there and change it: a frame,
-- and the sign of how it is set. left, right, bottom: the bar's margins.
function Summons.DressChannel(card, left, right, bottom)
    card.bar = OfferBar(card, left, right, bottom)
    card.sign = Sign(card)
    card:EnableMouse(true)
    card:SetScript("OnMouseUp", ChannelMenu)
end

-- Draws these. Returns the cheapest other price and its color.
function Summons.MarkChannel(card, data)
    local low, color = PriceOn(data)
    card.ring:SetShown(color ~= nil)
    if color then Flat.Tint(card.ring, color) end
    card.bar:SetShown(data.from ~= nil)
    card.sign:Mark(JOINED[data.state] and (Wuber:AutoOn(data.word) or select(2, Summons:PriceOn(data.word)) and "own") or nil)
    return low, color
end

local function ChannelTip(tip, card)
    local data = card.data
    tip:Title(data.word)
    local last, back = data.posted or data.echoed, data.echoed
    if last then
        -- It comes back within a second once it is there.
        tip:Row("Last offer", Ago(last), back and back <= last + 1 and C.good or C.warn)
    end
    if data.till then
        local left = data.till - GetTime()
        tip:Row("Next offer", left < 1 and "Now" or Clock(left), C.soft)
    end
    if data.failed then
        tip:Row("Failed: " .. data.why, Ago(data.failed), C.bad)
    end
    if data.players > 0 then tip:Row("Active players", tostring(data.players)) end
    if data.asks > 0 then tip:Row("Riders looking", tostring(data.asks)) end
    if data.requests > 0 then tip:Row("Requests", tostring(data.requests)) end
    if data.rides > 0 then tip:Row("Rides done", tostring(data.rides)) end
    if data.tried and data.state ~= "speaking" and data.state ~= "in" then
        tip:Row("Last try", addon.Age(GetTime() - data.tried) .. " ago")
    end
    local _, color = PriceOn(data)
    local price, own = Summons:PriceOn(data.word)
    local mode = JOINED[data.state] and Wuber:AutoOn(data.word)
    if mode then
        local to, left = Wuber:AimOn(data.word)
        tip:Row("Auto price", ModeText(mode) .. (to and (", then %s in %s"):format(Money(to), Clock(left)) or ""), C.soft)
    end
    if color or (own or mode) and JOINED[data.state] then tip:Row("You", Money(price), color or C.text, C.accent) end
    for _, driver in ipairs(Wuber:DriversOn(data.word)) do
        tip:Row(driver.name, Money(Wuber.Theirs(driver, data.word)), driver.state == "open" and C.text or C.dim, C.lit)
    end
end
Summons.ChannelTip = ChannelTip

local function ChannelCard(page, i)
    local card = page.cards[i]
    if not card then
        local column, row = (i - 1) % 4, math.floor((i - 1) / 4)
        card = Flat.Card(page.frame)
        card:SetSize(133, 62)
        card:SetPoint("TOPLEFT", column * 141, -row * 70)
        card.ring = Flat.Shape(card, "ring8", C.line, 1, "ARTWORK")
        card.ring:SetAllPoints()
        card.dot = Flat.Icon(card, "dot", 8)
        card.dot:SetPoint("TOPLEFT", 10, -14)
        card.word = Flat.Text(card, 12, nil, "LEFT", true)
        card.word:SetPoint("LEFT", card.dot, "RIGHT", 5, 0)
        card.state = Flat.Text(card, 11, nil, "RIGHT")
        card.state:SetPoint("TOPRIGHT", -8, -12)
        card.players = Flat.Text(card, 11, C.soft)
        card.players:SetPoint("BOTTOMLEFT", 10, 11)
        card.price = Flat.Text(card, 11, nil, "RIGHT")
        card.price:SetPoint("BOTTOMRIGHT", -8, 11)
        Flat.Hover(card, ChannelTip)
        Summons.DressChannel(card, 10, 8, 5)
        card.sign:SetPoint("RIGHT", card.price, "LEFT", -6, 0)
        page.cards[i] = card
    end
    return card
end

local function MakeChat(row)
    row.index = Cell(row, 26, 18, false, 11)
    row.index:SetTextColor(unpack(C.dim))
    row.name = Cell(row, 38, 340, true)
    row.state = Cell(row, 536, 80, false, 11)
    row.button = Flat.Button(row, "", 70, 20, "soft", function()
        if row.data.away then Wuber:RejoinChannel(row.data) else Wuber:LeaveChannel(row.data) end
        Summons.Draw()
    end)
    row.button:SetPoint("RIGHT", -4, 0)
    Flat.Hover(row.button, function(tip)
        local can, why = Wuber:CanLeaveChannels()
        if row.data.away or can then return end
        tip:Line(why == "combat" and "Unavailable in combat" or "Unavailable in instances")
    end)
end

local function DrawChat(row, data)
    row.index:SetText(not data.off and data.index and tostring(data.index) or "")
    row.name:SetText(data.label)
    row.name:SetTextColor(unpack((data.away or data.off) and C.dim or C.text))
    row.state:SetText(data.full and "Full" or "")
    row.state:SetTextColor(unpack(C.bad))
    row.button:SetShown(not data.full)
    row.button:SetText(data.away and (data.busy and "Joining" or "Join") or data.busy and "Leaving" or "Leave")
    row.button:SetEnabled(not data.busy and (data.away or Wuber:CanLeaveChannels() and not data.stuck) or false)
end

function channels:Create(frame)
    self.frame, self.cards = frame, {}
    local head = Flat.Text(frame, 12, C.soft, "LEFT", true)
    head:SetPoint("TOPLEFT", 0, -222)
    head:SetText("Chat channels")
    self.count = Flat.Text(frame, 12, C.dim)
    self.count:SetPoint("LEFT", head, "RIGHT", 6, 0)
    self.list = Flat.List(frame, 26, MakeChat, DrawChat)
    self.list:SetPoint("TOPLEFT", 0, -244)
    self.list:SetPoint("BOTTOMRIGHT")
end

function channels:Draw()
    local known = Wuber:Channels() or {}
    for i, data in ipairs(known) do
        local card, state = ChannelCard(self, i), CHANNEL_STATES[data.state]
        card.data = data
        card.word:SetText(data.word)
        card.word:SetTextColor(unpack((data.state == "speaking" or data.state == "in") and C.text or C.dim))
        Flat.Tint(card.dot, data.trying and C.warn or state[2])
        card.state:SetText(data.trying and "Joining" or data.state == "speaking"
            and (data.echoed and "Live " .. Clock(data.echoed) or "Sending") or state[1])
        card.state:SetTextColor(unpack(data.trying and C.warn or data.state == "speaking" and not data.echoed and C.warn or state[2]))
        card.players:SetText(data.players > 0 and ("%d active"):format(data.players) or "")
        local low, color = Summons.MarkChannel(card, data)
        card.price:SetText(low and Money(low) or "")
        card.price:SetTextColor(unpack(color or C.text))
        -- A price with copper leaves no room for the word.
        if low and card.players:GetStringWidth() + card.price:GetStringWidth() > card:GetWidth() - (card.sign.what and 44 or 24) then
            card.players:SetText(tostring(data.players))
        end
    end
    for i, card in ipairs(self.cards) do card:SetShown(known[i] ~= nil) end
    local rows = {}
    for _, channel in ipairs(Wuber:ChatChannels()) do
        if channel.kind == "chat" then rows[#rows + 1] = channel end
    end
    self.count:SetText(("%d/%d"):format(Wuber:ChannelCount()))
    self.list:SetData(rows, "None")
end

--------------------------------------------------------------------------------
-- All places by the hour
--------------------------------------------------------------------------------

local places = Page("Places")
local PERIODS = { { "Last hour" }, { "7 days", 7 }, { "All" } } -- the second: days, for Wuber:Past
local VIEW = Wuber.PLACE_VIEW -- its colors and how the numbers are written
local HOURS_LEFT, HOUR, NAME = 332, 9, 138 -- the hours end where the scroll bar has its room
-- The head, what it sorts by, its right edge beside the hours and without them, or
-- for the names the left one and twice how wide they are.
local COLUMNS = { { "Place", "name", 10, NAME, 210 }, { "Drivers", "drivers", 168, 280 }, { "Rides/h", "perHour", 217, 365 },
    { "Price", "price", 271, 450 }, { "Your g/h", "yours", 325, 536 } }
local HEAD = 52 -- how wide a head is, but for the names

local function Short(copper) return copper and Money(math.floor(copper / 100 + 0.5) * 100) or "-" end
local function Whole(copper) return copper and math.floor(copper / 10000 + 0.5) .. "g" or "?" end

local function PlaceTip(tip, row)
    local data = row.data
    -- Over an hour's cell the numbers are of that hour.
    local x = GetCursorPosition() / row:GetEffectiveScale() - row:GetLeft() - HOURS_LEFT
    local clock = data.hours and math.floor(x / HOUR)
    if clock and (clock < 0 or clock > 23) then clock = nil end
    tip:Title(clock and ("%s, %d:00"):format(data.name, clock) or data.name)
    local from = data
    if clock then from = data.hours[clock] end
    if not from then return tip:Line("No data") end
    if from.seconds then tip:Row("Rides", ("%d in %s"):format(from.rides, VIEW.Listened(from.seconds))) end
    if from.mine and from.mine > 0 then tip:Row("Your rides", tostring(from.mine)) end
    tip:Row("Rides/h", Rate(from.perHour))
    if from.drivers then tip:Row("Drivers", data.hours and Rate(from.drivers) or tostring(from.drivers)) end
    if from.price then tip:Row("Price", Money(math.floor(from.price / 100 + 0.5) * 100)) end
    if from.yours then tip:Row("Your g/h", Whole(from.yours)) end
    if data.wanted and data.wanted > 0 then tip:Row("Riders waiting", tostring(data.wanted), C.warn) end
end

local function MakePlace(row)
    row.cells, row.hours = {}, {}
    for i, column in ipairs(COLUMNS) do
        row.cells[i] = Cell(row, column[3], 50, i == 1)
    end
    for hour = 0, 23 do
        local cell = Flat.Shape(row, nil, C.white, 0.04, "ARTWORK")
        cell:SetSize(HOUR - 1, ROW - 6)
        cell:SetPoint("LEFT", HOURS_LEFT + hour * HOUR, 0)
        row.hours[hour] = cell
    end
    Flat.Hover(row, PlaceTip)
    -- From one hour to the next.
    row:SetScript("OnUpdate", function(self)
        local x = GetCursorPosition()
        if self.over:IsShown() and x ~= self.x then
            self.x = x
            Flat.RefreshTip()
        end
    end)
end

local function DrawPlace(row, data)
    local texts = { data.name, data.hours and Rate(data.drivers) or tostring(data.drivers), Rate(data.perHour),
        Short(data.price), Whole(data.yours) }
    for i, cell in ipairs(row.cells) do
        local column = COLUMNS[i]
        if i == 1 then
            cell:SetWidth(data.hours and column[4] or column[5])
        else
            cell:SetPoint("LEFT", (data.hours and column[3] or column[4]) - 50, 0)
        end
        cell:SetText(texts[i])
        cell:SetTextColor(unpack(data.here and C.accent or (texts[i] == "?" or texts[i] == "-") and C.dim or C.text))
    end
    for hour = 0, 23 do
        local cell, one = row.hours[hour], data.hours and data.hours[hour]
        local value = one and one[places.colored]
        cell:SetShown(data.hours ~= nil)
        if value then
            local shade = math.min(#VIEW.SHADES, 1 + math.floor(value / places.most * (#VIEW.SHADES - 1) + 0.5))
            cell:SetColorTexture(unpack(VIEW.SHADES[shade]))
        else
            cell:SetColorTexture(1, 1, 1, 0.04)
        end
    end
end

function places:Create(frame)
    self.sort, self.period = "yours", 1
    Search(self, frame, 150, "Place")
    self.choice = Flat.Choice(frame, { "Last hour", "7 days", "All" }, function(index)
        self.period = index
        Summons.Draw()
    end)
    self.choice:SetPoint("LEFT", self.search, "RIGHT", 10, 0)
    self.choice:Mark(1)
    self.heads = {}
    for i, column in ipairs(COLUMNS) do
        local head = CreateFrame("Button", nil, frame)
        head:SetSize(i == 1 and 108 or HEAD, 16)
        head.text = Flat.Text(head, 11, nil, i == 1 and "LEFT" or "RIGHT")
        head.text:SetAllPoints()
        head.text:SetText(column[1])
        head:SetScript("OnClick", function()
            self.sort = column[2]
            Summons.Draw()
        end)
        self.heads[i] = head
    end
    self.clock = CreateFrame("Frame", nil, frame)
    self.clock:SetSize(24 * HOUR, 16)
    self.clock:SetPoint("TOPLEFT", HOURS_LEFT, -38)
    for hour = 0, 21, 3 do
        local text = Flat.Text(self.clock, 10, C.dim)
        text:SetPoint("LEFT", hour * HOUR, 0)
        text:SetText(tostring(hour))
    end
    -- What the colors mean.
    self.scale = CreateFrame("Frame", nil, frame)
    self.scale:SetSize(#VIEW.SHADES * 8, 10)
    self.scale:SetPoint("TOPRIGHT", -44, -8)
    for i, shade in ipairs(VIEW.SHADES) do
        local color = Flat.Shape(self.scale, nil, shade, 1, "ARTWORK")
        color:SetSize(8, 10)
        color:SetPoint("LEFT", (i - 1) * 8, 0)
    end
    self.scale.name = Flat.Text(self.scale, 11, C.soft, "RIGHT")
    self.scale.name:SetPoint("RIGHT", self.scale, "LEFT", -8, 0)
    self.scale.most = Flat.Text(self.scale, 11, C.soft)
    self.scale.most:SetPoint("LEFT", self.scale, "RIGHT", 6, 0)
    self.list = Flat.List(frame, ROW, MakePlace, DrawPlace)
    self.list:SetPoint("TOPLEFT", 0, -58)
    self.list:SetPoint("BOTTOMRIGHT")
end

function places:Draw()
    local past, days = self.period > 1, PERIODS[self.period][2]
    local rows, list = nil, {}
    if past then rows = Wuber:Past(days) else rows = Wuber:Places() end
    for _, row in ipairs(rows) do
        if row.name:lower():find(self.find, 1, true) then list[#list + 1] = row end
    end
    local sort = self.sort
    table.sort(list, function(a, b)
        if sort ~= "name" and (a[sort] or -1) ~= (b[sort] or -1) then return (a[sort] or -1) > (b[sort] or -1) end
        return a.name < b.name
    end)
    self.colored = VIEW.FORMATS[sort] and sort or "yours"
    -- Of all places, so that a search changes no color.
    local most = past and VIEW.Most(rows, self.colored) or nil
    self.most = most or 1
    self.clock:SetShown(past)
    self.scale:SetShown(most ~= nil)
    for i, head in ipairs(self.heads) do
        head:SetPoint("TOPLEFT", i == 1 and COLUMNS[i][3] or (past and COLUMNS[i][3] or COLUMNS[i][4]) - HEAD, -38)
        head.text:SetTextColor(unpack(COLUMNS[i][2] == sort and C.text or C.dim))
        if COLUMNS[i][2] == self.colored then self.scale.name:SetText(COLUMNS[i][1]) end
    end
    if most then
        self.scale.most:SetText((self.colored == "price" and Short(most) or self.colored == "yours" and Whole(most) or Rate(most)) .. "+")
    end
    self.list:SetData(list, #rows > 0 and "Nothing found" or "No data")
end

--------------------------------------------------------------------------------
-- What you earned
--------------------------------------------------------------------------------

local income = Page("Income")
local SPANS = { { "Today", 1 }, { "7 days", 7 }, { "30 days", 30 } }
local CHART_HEIGHT, BARS_HEIGHT, FOOT = 190, 118, 26

local function BarTip(tip, hit)
    local bar = hit.data
    if not bar then return end
    tip:Title(hit.hourly and date("%H:00", bar.at) or date("%a, %b %d", bar.at))
    tip:Row("Gold", Money(bar.gold))
    tip:Row("Rides", tostring(bar.rides))
    if bar.seconds >= 60 then tip:Row("Advertised", VIEW.Listened(bar.seconds)) end
end

local function Bar(chart, i)
    local bar = chart.bars[i]
    if not bar then
        bar = CreateFrame("Frame", nil, chart)
        bar.fill = Flat.Shape(bar, "round5", C.accent, 1, "ARTWORK")
        bar.fill:SetPoint("BOTTOM")
        -- Only the top is round.
        bar.foot = Flat.Shape(bar, nil, C.accent, 1, "ARTWORK")
        bar.foot:SetPoint("BOTTOM")
        bar.label = Flat.Text(chart, 10, C.dim, "CENTER")
        bar.label:SetPoint("TOP", bar, "BOTTOM", 0, -5)
        Flat.Hover(bar, BarTip)
        local function Color(color)
            Flat.Tint(bar.fill, color)
            bar.foot:SetColorTexture(unpack(color))
        end
        bar:HookScript("OnEnter", function() Color(C.lit) end)
        bar:HookScript("OnLeave", function() Color(C.accent) end)
        chart.bars[i] = bar
    end
    return bar
end

local function BarLabel(days, i, count, at)
    if days == 1 then return (i - 1) % 4 == 0 and date("%H", at) or "" end
    if days == 7 then return date("%a", at) end
    return (count - i) % 5 == 0 and date("%d", at) or ""
end

local function DrawChart(chart, days, bars)
    local most = 0
    for _, bar in ipairs(bars) do most = math.max(most, bar.gold) end
    local step = (WIDTH - 24) / #bars
    for i, data in ipairs(bars) do
        local bar = Bar(chart, i)
        bar.data, bar.hourly = data, days == 1
        bar:SetSize(step, BARS_HEIGHT)
        bar:SetPoint("BOTTOMLEFT", 12 + (i - 1) * step, FOOT)
        local tall = most > 0 and data.gold > 0 and math.max(3, data.gold / most * BARS_HEIGHT) or 0
        local width = math.min(28, step - 2)
        bar.fill:SetShown(tall >= 12)
        bar.fill:SetSize(width, math.max(1, tall))
        bar.foot:SetShown(tall > 0)
        bar.foot:SetSize(width, math.max(1, tall >= 12 and tall - 6 or tall))
        bar.label:SetText(BarLabel(days, i, #bars, data.at))
        bar:Show()
        bar.label:Show()
    end
    for i = #bars + 1, #chart.bars do
        chart.bars[i]:Hide()
        chart.bars[i].label:Hide()
    end
    chart.most:SetText(most > 0 and Money(most) or "")
    chart.top:SetShown(most > 0)
    chart.none:SetShown(most == 0)
end

local function MakeEarned(row)
    row.name = Cell(row, 10, 240, true)
    row.rides = Cell(row, 330, 70)
    row.average = Cell(row, 430, 90)
    row.gold = Cell(row, 536, 100, false, 12, true)
end

local function DrawEarned(row, data)
    row.name:SetText(data.name)
    row.rides:SetText(tostring(data.rides))
    row.average:SetText(Money(math.floor(data.gold / data.rides / 100 + 0.5) * 100))
    row.gold:SetText(Money(data.gold))
end

function income:Create(frame)
    self.span = addon.db.summons.span or 1
    self.choice = Flat.Choice(frame, { "Today", "7 days", "30 days" }, function(index)
        self.span, addon.db.summons.span = index, index
        Summons.Draw()
    end)
    self.choice:SetPoint("TOPLEFT")
    self.choice:Mark(self.span)
    self.total = Flat.Text(frame, 12, C.soft, "RIGHT")
    self.total:SetPoint("TOPRIGHT", 0, -5)
    self.tiles = {}
    for i, name in ipairs({ "Gold", "Rides", "Gold/h", "Tips" }) do self.tiles[i] = Tile(frame, i, 4, 34, name) end
    self.chart = Flat.Card(frame)
    self.chart:SetPoint("TOPLEFT", 0, -98)
    self.chart:SetSize(WIDTH, CHART_HEIGHT)
    self.chart.bars = {}
    local name = Flat.Text(self.chart, 11, C.soft)
    name:SetPoint("TOPLEFT", 12, -12)
    name:SetText("Gold")
    self.chart.top = Flat.Line(self.chart)
    self.chart.top:SetPoint("BOTTOMLEFT", 12, FOOT + BARS_HEIGHT)
    self.chart.top:SetPoint("BOTTOMRIGHT", -12, FOOT + BARS_HEIGHT)
    self.chart.most = Flat.Text(self.chart, 11, C.dim, "RIGHT")
    self.chart.most:SetPoint("BOTTOMRIGHT", self.chart.top, "TOPRIGHT", 0, 4)
    self.chart.none = Flat.Text(self.chart, 12, C.dim, "CENTER")
    self.chart.none:SetPoint("CENTER")
    self.chart.none:SetText("No rides")
    local base = Flat.Line(self.chart)
    base:SetPoint("BOTTOMLEFT", 12, FOOT - 1)
    base:SetPoint("BOTTOMRIGHT", -12, FOOT - 1)
    Heads(frame, 300, { { "Place", 10, true }, { "Rides", 330 }, { "Average", 430 }, { "Gold", 536 } })
    self.list = Flat.List(frame, 26, MakeEarned, DrawEarned)
    self.list:SetPoint("TOPLEFT", 0, -318)
    self.list:SetPoint("BOTTOMRIGHT")
end

function income:Draw()
    local days, settings = SPANS[self.span][2], addon.db.summons
    local sum = Summons.Income:Sum(days)
    self.tiles[1].value:SetText(sum.gold > 0 and Money(math.floor(sum.gold / 100 + 0.5) * 100) or "-")
    self.tiles[2].value:SetText(sum.rides > 0 and tostring(sum.rides) or "-")
    self.tiles[3].value:SetText(sum.perHour and Money(math.floor(sum.perHour / 100 + 0.5) * 100) or "-")
    self.tiles[4].value:SetText(sum.tips > 0 and Money(sum.tips) or "-")
    self.total:SetText(("All time: %s rides, %s"):format(BreakUpLargeNumbers(settings.rides), Money(math.floor(settings.gold / 10000) * 10000)))
    DrawChart(self.chart, days, sum.bars)
    self.list:SetData(sum.places, "")
end

--------------------------------------------------------------------------------
-- What happened
--------------------------------------------------------------------------------

local activity = Page("Activity")
local NOTE_COLORS = { good = C.good, bad = C.bad, money = C.gold }

function activity:Create(frame)
    self.list = Flat.List(frame, 24, function(row)
        row.time = Cell(row, 10, 44, true, 11)
        row.time:SetTextColor(unpack(C.dim))
        row.dot = Flat.Icon(row, "dot", 6)
        row.dot:SetPoint("LEFT", 58, 0)
        row.text = Cell(row, 74, 460, true)
    end, function(row, note)
        row.time:SetText(date("%H:%M", note.at))
        Flat.Tint(row.dot, NOTE_COLORS[note.kind] or C.dim)
        row.text:SetText(note.text .. (note.count > 1 and Flat.Paint(" ×" .. note.count, C.dim) or ""))
    end)
    self.list:SetAllPoints()
end

function activity:Draw() self.list:SetData(Summons:Notes(), "Nothing yet") end

--------------------------------------------------------------------------------
-- Your texts and alerts
--------------------------------------------------------------------------------

local settings = Page("Settings", true)
-- What riders read, and when; the third: has a switch.
local MESSAGES = { { "greet", "Whisper on cast" }, { "group", "Group chat on cast", true },
    { "thanks", "Whisper after payment" }, { "tip", "Whisper after tip" } }
local LONGEST = 200            -- letters of a text of yours
local CONTROL, BETWEEN = 28, 6 -- the height of a field or button, and the gap to the next row
local INSET = 10               -- from a group's edge to what is in it
local LABELS = 160             -- the column of names before the fields
local SHORT = 78               -- a field or dropdown at the right end, wide enough for "12g 50s"

local function OnPostChannel(self)
    local items = { { text = "Post in" } }
    for _, channel in ipairs(Summons.Chat:Channels()) do
        items[#items + 1] = { text = channel.short, on = addon.db.summons.post == channel.short, click = function()
            addon.db.summons.post = channel.short
            Summons.Draw()
        end }
    end
    Flat.Menu(self, items)
end

local function PaceText(seconds) return seconds < 60 and seconds .. " s" or seconds / 60 .. " min" end

-- What riders of an unknown channel are told.
local UNKNOWN = { { text = "Usual price" }, { text = "Cheapest channel", which = "lowest" } }

local function OnUnknown(self)
    local items = {}
    for _, way in ipairs(UNKNOWN) do
        items[#items + 1] = { text = way.text, on = way.which == addon.db.summons.unknown,
            click = function() Summons:SetUnknown(way.which) end }
    end
    Flat.Menu(self, items)
end

-- A menu of times, with a check at the one that is set.
local function PickTime(button, times, now, Set)
    local items = {}
    for _, seconds in ipairs(times) do
        items[#items + 1] = { text = PaceText(seconds), on = seconds == now, click = function()
            Set(seconds)
            Summons.Draw()
        end }
    end
    Flat.Menu(button, items)
end

local function OnPace(self)
    local net = Summons.Wuber
    PickTime(self, net.PACES, net:Pace(), function(seconds) net:SetPace(seconds) end)
end

local function OnRaise(self)
    PickTime(self, Wuber.RAISES, Wuber:RaiseAfter(), function(seconds) Wuber:SetRaiseAfter(seconds) end)
end

-- Whom you ignore, the latest first, some at a time.
local IGNORED_ROWS = 12
local function OnIgnored(self, from)
    local names, items = Summons:Ignored(), {}
    from = from or #names
    for i = from, math.max(1, from - IGNORED_ROWS + 1), -1 do
        local name = names[i]
        items[#items + 1] = { text = name, click = function()
            Flat.Menu(self, { { text = "Delete", color = C.bad, click = function() Summons:Unignore(name) end } })
        end }
    end
    if from > IGNORED_ROWS then
        items[#items + 1] = { text = "More", color = C.accent, click = function() OnIgnored(self, from - IGNORED_ROWS) end }
    end
    items[#items + 1] = { text = "Add name", color = C.accent, click = function()
        Flat.Ask(self, "Ignore", "", function(text) Summons:Ignore(text) end)
    end }
    Flat.Menu(self, items)
end

-- How high a group of so many rows is.
local function Rows(count) return 2 * INSET + count * CONTROL + (count - 1) * BETWEEN end

-- A card under its name; note is the small text at the right end of that line.
local function Group(frame, name, left, top, width, rows)
    local head = Flat.Text(frame, 12, C.soft, "LEFT", true)
    head:SetPoint("TOPLEFT", left, -top)
    head:SetText(name)
    local card = Flat.Card(frame)
    card:SetPoint("TOPLEFT", left, -top - 20)
    card:SetSize(width, Rows(rows))
    card.note = Flat.Text(frame, 11, C.dim, "RIGHT")
    card.note:SetPoint("BOTTOMRIGHT", card, "TOPRIGHT", 0, 6)
    return card
end

local function Label(card, text)
    local label = Flat.Text(card, 12, C.soft)
    label:SetText(text)
    return label
end

-- A button that opens a menu; what is picked stands at the left, as in a field.
local function Dropdown(card, width, OnClick)
    local button = Flat.Button(card, "", width, CONTROL, "soft", OnClick)
    button.label:SetJustifyH("LEFT")
    button.label:SetPoint("LEFT", 10, 0)
    button.label:SetPoint("RIGHT", -22, 0)
    Flat.Icon(button, "down", 12):SetPoint("RIGHT", -8, 0)
    return button
end

-- A field for one of your texts.
function settings:TextField(card, key, width)
    local input = Flat.Input(card, width, CONTROL, function(text) addon.db.summons.texts[key] = text end, false, LONGEST)
    input.hint:SetText("Off")
    function input:Reset() self:SetText(addon.db.summons.texts[key]) end
    self.inputs[#self.inputs + 1] = input
    return input
end

function settings:CreatePost(card)
    card.note:SetText("{place} {price}")
    self.post = Flat.Button(card, "", 64, CONTROL, "soft", function()
        Summons.Chat:Post()
        Summons.Draw()
    end)
    self.post:SetPoint("TOPRIGHT", -INSET, -INSET)
    Flat.Hover(self.post, function(tip) tip:Line(Summons:Fill(addon.db.summons.texts.advert), C.text) end)
    self.channel = Dropdown(card, 140, OnPostChannel)
    self.channel:SetPoint("RIGHT", self.post, "LEFT", -BETWEEN, 0)
    self:TextField(card, "advert", WIDTH - 2 * INSET - 64 - 140 - 2 * BETWEEN):SetPoint("TOPLEFT", INSET, -INSET)
end

function settings:CreateMessages(card)
    card.note:SetText("{place} {price} {name}")
    local wide = WIDTH - 2 * INSET - LABELS
    for i, entry in ipairs(MESSAGES) do
        local key, switched = entry[1], entry[3]
        local input = self:TextField(card, key, switched and wide - 44 or wide)
        input:SetPoint("TOPLEFT", INSET + LABELS, -INSET - (i - 1) * (CONTROL + BETWEEN))
        Label(card, entry[2]):SetPoint("LEFT", input, "LEFT", -LABELS, 0)
        if switched then
            self.group = input
            self.announce = Flat.Switch(card, "", function(on)
                addon.db.summons.announce = on
                Summons.Draw()
            end)
            self.announce:SetPoint("LEFT", input, "RIGHT", 10, 0)
        end
    end
end

-- What riders and other drivers get to see of you, with the prices that follow the
-- others in the two rows in the middle.
function settings:CreateOffer(card)
    self.blocked = card.note
    self.blocked:SetTextColor(unpack(C.warn))
    local function Top(row) return -INSET - (row - 1) * (CONTROL + BETWEEN) end
    -- The first thing of a row, and what stands at its right end.
    local function First(row, text, control)
        control:SetPoint("TOPLEFT", INSET + LABELS, Top(row))
        local label = Label(card, text)
        label:SetPoint("LEFT", control, "LEFT", -LABELS, 0)
        return control, label
    end
    local function Last(row, text, control)
        control:SetPoint("TOPRIGHT", -INSET, Top(row))
        local label = Label(card, text)
        label:SetPoint("RIGHT", control, "LEFT", -10, 0)
        return control, label
    end

    local rides
    self.served, rides = Last(1, "Total rides", Flat.Input(card, SHORT, CONTROL, function(text)
        if tonumber(text) then Summons.Wuber:SetServed(tonumber(text)) end
    end, false, 5))
    self.served:SetNumeric(true)
    function self.served:Reset() self:SetText(tostring(Summons.Wuber:Served())) end
    self.title = First(1, "Your name", Flat.Input(card, SHORT, CONTROL, function(text)
        local blocked = Summons.Wuber:SetName(text)
        self.blocked:SetText(blocked and "Blocked: " .. blocked or "")
    end, false, 24))
    self.title:SetPoint("RIGHT", rides, "LEFT", -20, 0)
    self.title.hint:SetText(Summons.NameOf("player") or "")
    self.title:HookScript("OnEditFocusGained", function() self.blocked:SetText("") end)
    function self.title:Reset() self:SetText(Summons.Wuber:Name()) end

    local function Limit(key)
        local input = Flat.Input(card, SHORT, CONTROL, function(text)
            local price = Summons.ReadPrice(text)
            if price then Wuber:SetAutoRange(key == "least" and price or nil, key == "most" and price or nil) end
        end, false, 8)
        function input:Reset() self:SetText(Money(addon.db.summons.follow[key])) end
        return input
    end
    self.auto = First(2, "Auto price", Dropdown(card, 100, AutoMenu))
    local after, lowest, highest
    self.raise, after = Last(2, "Raise after", Dropdown(card, SHORT, OnRaise))
    local least, most = Limit("least"), Limit("most")
    least, lowest = First(3, "Lowest", least)
    most, highest = Last(3, "Highest", most)
    self.followed = { self.raise, after, least, lowest, most, highest }

    self.unknown = First(4, "If channel unknown", Dropdown(card, 160, OnUnknown))
    self.pace = Last(4, "Send every", Dropdown(card, SHORT, OnPace))
    for _, input in ipairs({ self.title, self.served, least, most }) do self.inputs[#self.inputs + 1] = input end
end

function settings:CreateAlerts(card)
    self.undercut = Flat.Switch(card, "Undercut", function(on) addon.db.wuber.alert = on end)
    self.undercut:SetPoint("LEFT", INSET, 0)
    self.afk = Flat.Switch(card, "AFK", function(on) addon.db.wuber.afkAlert = on end)
    self.afk:SetPoint("LEFT", self.undercut.label, "RIGHT", 24, 0)
    self.joined = Flat.Switch(card, "New rider sound", function(on) addon.db.summons.joinSound = on end)
    self.joined:SetPoint("LEFT", self.afk.label, "RIGHT", 24, 0)
end

function settings:CreateHotkey(card)
    self.key = Flat.Button(card, "", 176, CONTROL, "soft")
    self.key:SetPoint("LEFT", INSET, 0)
    self.key:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp", "Button4Up", "Button5Up")
    local function SetKey(key)
        addon.db.summons.key = key
        Summons.BindKey()
    end
    local function ShowKey(waiting)
        local key = addon.db.summons.key
        self.key:SetText(waiting and "Press a key" or key and GetBindingText(key) or "Not bound")
        self.unbind:SetShown(key ~= nil and not waiting)
    end
    self.unbind = Flat.IconButton(card, "close", 24, function()
        SetKey(nil)
        ShowKey(false)
    end)
    self.unbind:SetPoint("LEFT", self.key, "RIGHT", 4, 0)
    addon.UI.SetsHotkey(self.key, SetKey, ShowKey)
end

-- All your shards to the bank or back.
function settings:CreateShards(card)
    self.shards = card
    self.toBank = Flat.Button(card, "", 143, CONTROL, "soft", function() Summons:MoveShards(true) end)
    self.toBank:SetPoint("LEFT", INSET, 0)
    self.toBags = Flat.Button(card, "", 143, CONTROL, "soft", function() Summons:MoveShards(false) end)
    self.toBags:SetPoint("LEFT", self.toBank, "RIGHT", BETWEEN, 0)
    self.moved = card.note
end

function settings:DrawShards()
    local inBags = Summons:Shards()
    if not inBags then return end
    local now = Summons:ShardMove()
    local ready = now.open and not now.moving and not Summons:Casting() and not InCombatLockdown()
    self.toBank:SetText("To bank " .. inBags)
    self.toBank:SetEnabled(ready and inBags > 0)
    self.toBags:SetText("To bags" .. (now.bank and " " .. now.bank or ""))
    self.toBags:SetEnabled(ready and now.bank > 0)
    self.moved:SetText(now.moving and ("Moving %d of %d"):format(now.moved, now.all) or now.last or not now.open and "Open your bank" or "")
    self.moved:SetTextColor(unpack(not now.moving and now.bad and C.warn or C.dim))
end

function settings:Create(frame)
    self.inputs = {}
    self:CreatePost(Group(frame, "Chat post", 0, 0, WIDTH, 1))
    self:CreateMessages(Group(frame, "Messages", 0, 79, WIDTH, #MESSAGES))
    self:CreateOffer(Group(frame, "Offer", 0, 260, WIDTH, 4))
    self:CreateAlerts(Group(frame, "Alerts", 0, 441, 452, 1))
    self:CreateHotkey(Group(frame, "Hotkey", 0, 520, 228, 1))
    local ignored = Group(frame, "Ignored", 464, 441, WIDTH - 464, 1)
    self.ignored = Dropdown(ignored, WIDTH - 464 - 2 * INSET, function(button) OnIgnored(button) end)
    self.ignored:SetPoint("LEFT", INSET, 0)
    -- Your class never changes, so others don't even get the group.
    if select(2, UnitClass("player")) == "WARLOCK" then
        self:CreateShards(Group(frame, "Soul Shards", 240, 520, WIDTH - 240, 1))
    end
end

function settings:Draw()
    for _, input in ipairs(self.inputs) do
        if not input:HasFocus() then
            input:Reset()
            input:SetCursorPosition(0)
        end
    end
    if self.shards then self:DrawShards() end
    self.announce:SetOn(addon.db.summons.announce)
    self.group:SetAlpha(addon.db.summons.announce and 1 or 0.4)
    self.undercut:SetOn(addon.db.wuber.alert)
    self.afk:SetOn(addon.db.wuber.afkAlert)
    self.joined:SetOn(addon.db.summons.joinSound)
    self.pace:SetText(PaceText(Summons.Wuber:Pace()))
    self.auto:SetText(ModeText(Wuber:AutoPrice()))
    self.unknown:SetText(UNKNOWN[addon.db.summons.unknown == "lowest" and 2 or 1].text)
    self.raise:SetText(PaceText(Wuber:RaiseAfter()))
    for _, part in ipairs(self.followed) do part:SetAlpha(Wuber:AutoPrice() and 1 or 0.4) end
    self.ignored:SetText(tostring(#Summons:Ignored()))
    local channel, wait = Summons.Chat:Channel(), Summons.Chat:PostWait()
    self.post:SetText(wait > 0 and wait .. " s" or "Post")
    self.post:SetEnabled(channel ~= nil and wait == 0 and addon.db.summons.texts.advert ~= "")
    self.channel:SetText(channel and channel.short or "Channel")
end
