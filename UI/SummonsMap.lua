-- The drivers on the world map: over each place a sign with the cheapest price and how
-- many drivers are there. None is ever hidden: signs that would touch share one when
-- their places are in the same zone, all others move apart, with a line to their
-- place. A sign's tooltip names the drivers, a click books one. The signs are frames
-- of our own on the map's canvas, none of the map's own code is touched, so the map
-- stays as it is for the game. With the addon OpenMap they stand on its stitched map.

local _, addon = ...
local Flat, Summons = addon.Flat, addon.Summons
local C = Flat.colors

local HEIGHT = 22
local LEVEL = 8700          -- over every icon of the game, Questie and OpenMap, under OpenMap's maps of dungeons
local LIFT = 11             -- how far over its place, so that an icon there stays in sight
local APART = 3             -- the least room between two signs
local STEP = 20             -- widths count in steps of this, so that a new price moves no other sign
local EARLY = 16            -- signs start to make room this far before they touch, so that none jumps
local ROUNDS = 200          -- the most tries to move them all apart
local MOST = 12             -- drivers in a sign's tooltip and menu
local LIT = 4               -- seconds a place you asked for is lit

local Map = {}
Summons.Map = Map

local signs = {}
local watcher
local dirty = true
local lit, litTill          -- the place you asked for, and until when it is lit
local leads = {}            -- [place] = true where a sign of several places stands; it stays there
local known = {}            -- the places, as Summons:Everywhere last gave them
local ruler                 -- a text that is never seen, to measure others
local widths = {}           -- [text] = its width

local Money = Flat.Money

local function Stitched()
    local api = OpenMapAPI
    if type(api) == "table" and api.major == 1 and api.IsStitched and api.IsStitched() then return api end
end

-- Where a point of one map is on the map shown, both from 0 to 1; nil when it isn't.
-- OpenMap's goes on past the edges of the map shown, so there it can be any number.
local function On(shown, map, x, y)
    local api = Stitched()
    if api then
        local u, v = api.WorldFromMap(map, x, y)
        if not u then return nil end
        return api.MapFromWorld(shown, u, v)
    end
    if shown == map then return x, y end
    local continent, world = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
    if not continent then return nil end
    -- A map of one continent has nothing of the other; the one of the world has both.
    local info = C_Map.GetMapInfo(shown)
    if not info or info.mapType > Enum.UIMapType.World then
        if C_Map.GetWorldPosFromMapPos(shown, CreateVector2D(0.5, 0.5)) ~= continent then return nil end
    end
    local on, at = C_Map.GetMapPosFromWorldPos(continent, world, shown)
    if on ~= shown or not at then return nil end
    x, y = at:GetXY()
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return x, y
end

-- What a sign says while nobody there is open.
local function Closed(place)
    for _, driver in ipairs(place.drivers) do
        if driver.state == "busy" then return "Busy" end
    end
    return "Paused"
end

local function SignTip(tip, sign)
    local left, more = MOST, 0
    for _, place in ipairs(sign.places) do
        if left > 0 then tip:Title(place.place) end
        for _, driver in ipairs(place.drivers) do
            if left > 0 then
                tip:Row(driver.name, Money(driver.price), driver.state == "open" and C.text or C.dim, C.lit)
            else
                more = more + 1
            end
            left = left - 1
        end
        if place.wanted and left > 0 then tip:Row("Riders waiting", tostring(place.wanted.count), C.warn) end
    end
    if more > 0 then tip:Line(("%d more"):format(more)) end
end

-- "Book to" takes the first driver of the place, the cheapest who is open; the others
-- have a line of their own under it.
local function OnSignClick(sign)
    local items, free = Summons.BookMenu(sign, OnSignClick)
    local left = MOST
    for _, place in ipairs(sign.places) do
        local first = true
        for _, driver in ipairs(place.stand and {} or place.drivers) do
            if left > 0 and driver.state ~= "paused" then
                items[#items + 1] = { text = ("%s  %s"):format(first and "Book to " .. place.place or driver.name, Money(driver.price)),
                    color = first and C.accent or nil, off = not free, click = function() Summons:Book(driver) end }
                first, left = false, left - 1
            end
        end
        if first and left > 0 then
            items[#items + 1] = { text = place.place .. ": " .. (place.stand and "here" or "paused") }
        end
    end
    Flat.Menu(sign, items)
end

local function Sign(i, canvas)
    local sign = signs[i]
    if not sign then
        sign = CreateFrame("Button", nil, canvas)
        sign:SetHeight(HEIGHT)
        sign.back = Flat.Shape(sign, "round8", C.back, 0.94)
        sign.back:SetAllPoints()
        sign.ring = Flat.Shape(sign, "ring8", C.accent, 1, "BORDER")
        sign.ring:SetAllPoints()
        sign.mark = CreateFrame("Frame", nil, canvas)
        sign.mark:SetFrameLevel(LEVEL - 1)
        sign.mark:SetSize(5, 5)
        sign.dot = Flat.Icon(sign.mark, "dot", 5)
        sign.dot:SetPoint("CENTER")
        sign.line = Flat.Shape(sign.mark, nil, C.accent, 1, "BORDER")
        sign.line:SetWidth(1.5)
        sign.price = Flat.Text(sign, 12, nil, "LEFT", true)
        sign.price:SetPoint("LEFT", 8, 0)
        sign.count = Flat.Text(sign, 11, C.soft)
        sign.count:SetPoint("LEFT", sign.price, "RIGHT", 5, 0)
        sign:RegisterForClicks("LeftButtonUp")
        sign:SetScript("OnClick", OnSignClick)
        Flat.Hover(sign, SignTip)
        signs[i] = sign
    end
    return sign
end

-- The zone of a place. A driver's map can be a floor of it or the whole continent.
local function Zone(place)
    if place.zone then return place.zone end
    local id = place.map
    local info = C_Map.GetMapInfo(id)
    while info and (info.mapType or 0) > Enum.UIMapType.Zone and info.parentMapID and info.parentMapID > 0 do
        id = info.parentMapID
        info = C_Map.GetMapInfo(id)
    end
    if info and (info.mapType or 0) < Enum.UIMapType.Zone and id == place.map then
        local ok, there = pcall(C_Map.GetMapInfoAtPosition, id, place.x, place.y)
        if ok and there and there.mapID then id = there.mapID end
    end
    place.zone = id
    return id
end

local function Width(text, size, bold)
    if text == "" then return 0 end
    local key = size .. text
    if not widths[key] then
        ruler = ruler or {}
        ruler[size] = ruler[size] or Flat.Text(watcher, size, nil, "LEFT", bold)
        ruler[size]:Hide()
        ruler[size]:SetText(text)
        widths[key] = ruler[size]:GetStringWidth()
    end
    return widths[key]
end

-- A sign is { places, spots = { [place] = { x, y } }, x, y, wide, ... }, x and y being
-- its place in our pixels from the canvas' top left. Of several places it stands at
-- the one it stood at before, or where most of the drivers are.
local function Fill(group)
    local lead, low, count = nil, nil, 0
    group.here, group.lit = false, false
    for _, place in ipairs(group.places) do
        local stood = leads[place.place] or false
        if not lead or stood and not leads[lead.place] or stood == (leads[lead.place] or false) and place.count > lead.count then
            lead = place
        end
        if place.low then low = math.min(low or place.low, place.low) end
        count = count + place.count
        group.here = group.here or place.here
        group.lit = group.lit or lit == place.place and GetTime() < litTill
    end
    group.lead, group.x, group.y = lead, group.spots[lead][1], group.spots[lead][2]
    group.open, group.price, group.count = low ~= nil, low and Money(low) or Closed(lead), "×" .. count
    group.wide = math.ceil(Width(group.price, 12, true) + Width(group.count, 11) + 5) + 16
    group.room = math.ceil(group.wide / STEP) * STEP + APART
end

-- One that took another in may stand somewhere else and touch the next.
local function Join(groups)
    local i = 1
    while i <= #groups do
        local group, joined = groups[i], false
        for j = #groups, i + 1, -1 do
            local other = groups[j]
            if Zone(group.lead) == Zone(other.lead) and math.abs(group.x - other.x) < (group.room + other.room) / 2
                and math.abs(group.y - other.y) < HEIGHT + APART then
                table.remove(groups, j)
                for _, place in ipairs(other.places) do
                    group.places[#group.places + 1], group.spots[place] = place, other.spots[place]
                end
                joined = true
            end
        end
        if joined then
            Fill(group)
            i = 1
        else
            i = i + 1
        end
    end
end

-- Moves signs up and down until none covers another, .at being where they end up.
-- Their order from north to south stays, and it is the same at every zoom, so they
-- glide and never swap. first and last: how far they may go, nil without an end.
local function Part(groups, first, last)
    table.sort(groups, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.lead.place < b.lead.place
    end)
    local close = {}
    for i, group in ipairs(groups) do
        group.at = group.y
        for j = 1, i - 1 do
            local gap = math.abs(group.x - groups[j].x) - (group.room + groups[j].room) / 2
            if gap < EARLY then
                close[#close + 1] = { groups[j], group, (HEIGHT + APART) * math.min(1, (EARLY - gap) / EARLY) }
            end
        end
    end
    for _ = 1, ROUNDS do
        local worst = 0
        for _, pair in ipairs(close) do
            local upper, lower = pair[1], pair[2]
            local short = pair[3] - (lower.at - upper.at)
            if short > 0 then
                worst = math.max(worst, short)
                upper.at, lower.at = upper.at - short / 2, lower.at + short / 2
            end
        end
        if first then
            for _, group in ipairs(groups) do group.at = math.max(first, math.min(last, group.at)) end
        end
        if worst < 0.3 then break end
    end
end

local function Write(sign, group)
    local color = group.lit and C.warn or group.here and C.good or C.accent
    sign.places = group.places
    sign.price:SetText(group.price)
    sign.price:SetTextColor(unpack(group.open and C.text or C.dim))
    sign.count:SetText(group.count)
    sign:SetWidth(group.wide)
    sign:SetFrameLevel(LEVEL + (group.lit and 5 or 0))
    Flat.Tint(sign.ring, color)
    -- The line from the place to the edge of a sign that had to move away from it.
    local over = group.y - (group.at - LIFT)
    local under = group.at - LIFT - HEIGHT - group.y
    local moved = over > LIFT + 2 or under > 2
    sign.mark:SetShown(moved)
    if moved then
        Flat.Tint(sign.dot, color)
        sign.line:SetColorTexture(color[1], color[2], color[3], 0.8)
        sign.line:SetHeight(math.max(over, under))
        sign.line:ClearAllPoints()
        sign.line:SetPoint(over > 0 and "BOTTOM" or "TOP", sign.mark, "CENTER")
    end
end

local function Layout()
    if dirty then known = Summons:Everywhere() end
    dirty = false
    local canvas, shown = WorldMapFrame.ScrollContainer.Child, WorldMapFrame:GetMapID()
    local groups, scale, whole = {}, UIParent:GetEffectiveScale() / canvas:GetEffectiveScale(), Stitched() ~= nil
    local wide, tall = canvas:GetWidth() / scale, canvas:GetHeight() / scale
    if shown and not addon.db.summons.noPins then
        for _, place in ipairs(known) do
            local ok, x, y
            if place.map and place.count > 0 then ok, x, y = pcall(On, shown, place.map, place.x, place.y) end
            if ok and x and y then
                local group = { places = { place }, spots = { [place] = { x * wide, y * tall } } }
                Fill(group)
                groups[#groups + 1] = group
            end
        end
    end
    Join(groups)
    -- A map with edges would cut off what goes past them.
    if whole then Part(groups) else Part(groups, HEIGHT + LIFT, tall + LIFT) end
    for i, group in ipairs(groups) do
        local sign = Sign(i, canvas)
        if #group.places > 1 then
            for _, place in ipairs(group.places) do leads[place.place] = place == group.lead or nil end
        end
        for _, part in ipairs({ sign, sign.mark }) do
            part:SetScale(scale)
            part:ClearAllPoints()
        end
        sign:SetPoint("BOTTOM", canvas, "TOPLEFT", group.x, -group.at + LIFT)
        sign.mark:SetPoint("CENTER", canvas, "TOPLEFT", group.x, -group.y)
        Write(sign, group)
        sign:Show()
    end
    for i = #groups + 1, #signs do
        signs[i]:Hide()
        signs[i].mark:Hide()
    end
end

-- The canvas grows and shrinks with the zoom, the signs shouldn't.
local function Watch(self)
    local canvas = WorldMapFrame.ScrollContainer.Child
    local scale, map, stitched = canvas:GetEffectiveScale(), WorldMapFrame:GetMapID(), Stitched() ~= nil
    if litTill and GetTime() > litTill then lit, litTill, dirty = nil, nil, true end
    if dirty or scale ~= self.scale or map ~= self.map or stitched ~= self.stitched then
        self.scale, self.map, self.stitched = scale, map, stitched
        Layout()
    end
end

local function Start()
    if watcher or not (WorldMapFrame and WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child) then return end
    watcher = CreateFrame("Frame", nil, WorldMapFrame)
    watcher:SetScript("OnUpdate", Watch)
    watcher:SetScript("OnShow", function() dirty = true end)
    watcher:SetScript("OnHide", function() Flat.CloseAll() end)
    -- OpenMap changes the map underneath while you drag it: at once, or the signs
    -- would stand wrong for a moment.
    if WorldMapFrame.OnMapChanged then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
            if watcher:IsVisible() then Layout() end
        end)
    end
end

function Map:Refresh() dirty = true end

-- Opens the map where this place is.
function Map:Open(name, place)
    if not place.map then return end
    if InCombatLockdown() then return addon:Print("Unavailable in combat") end
    if C_Map.OpenWorldMap then C_Map.OpenWorldMap(place.map) end
    lit, litTill, dirty = name, GetTime() + LIT, true
    local api = Stitched()
    if api and api.ShowWorld then
        local u, v = api.WorldFromMap(place.map, place.x, place.y)
        if u then api.ShowWorld(u, v) end
    end
end

addon:Listen("LOGIN", Start)
addon:On("ADDON_LOADED", function(name)
    if name == "Blizzard_WorldMap" then Start() end
end)
addon:Listen("SUMMONS", function() dirty = true end)
addon:Listen("WUBER", function() dirty = true end)
