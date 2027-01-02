-- Wuber, the addon that sells summons, seen from the outside: the other
-- drivers at your place with their prices, a match to one of them, an
-- alert when someone goes under you, a whisper that asks the cheaper ones to
-- go up, who in your group isn't of your crew, and how long until the game
-- marks you AFK, which makes Wuber show you as paused. It also works out
-- when a price you lowered counts, and when moving between places would get
-- you paused, and counts how many rides the drivers do, here and at all other
-- places. The panel for it docks to Wuber's own window (UI\WuberPanel.lua).
--
-- Without Wuber all of it goes on: SummonsWuber.lua hears the drivers itself
-- and puts a table in Wuber.stand that has what is read here under Wuber's own
-- names. The panel is then at the summons window.
--
-- Nothing of Wuber's is changed here, only in WuberChannels.lua. It is read
-- through its one global table (drivers, places and your own listing) and its
-- saved settings (WuberDB), and the price is set with its /wuber price
-- command. The rules copied here are those of Wuber 3.0.2: what riders
-- remember of you from its Net/Beacons.lua, ShareLimit from its
-- Net/DriverList.lua, ListedAFK from its Drive/Service.lua. A Wuber update can
-- change them.

local _, addon = ...

local Wuber = {
    rows = {},      -- the drivers at your place and you, in the order riders get them
    place = nil,    -- the place's name
    mine = nil,     -- your own row, nil without Wuber settings for this character
    lowest = nil,   -- the cheapest other driver's row, which Match goes to; never a paused one
    limit = nil,    -- the highest price that still shares riders with the cheapest
    standing = nil, -- how your price stands against the others', see Standing
    sharing = 0,    -- how many free drivers share them, you included
    ahead = nil,    -- a driver in WUBER HOUR, whom riders get before you at any price
    waiting = 0,    -- riders ahead or in line with the others here
    elsewhere = 0,  -- how many drivers Wuber knows at other places
    returns = nil,  -- names of places where being open again gets you shown as paused
    returnsUntil = nil, -- when that ends
    stand = nil,    -- what stands in for Wuber when it isn't loaded (SummonsWuber.lua)
}
addon.Wuber = Wuber

local SETTLE = 600       -- seconds until a lowered price counts in Wuber's order
local UPDATE_EVERY = 3   -- seconds between two looks at the drivers
local AFK_AFTER = 300    -- seconds without input until AFK, until yours is measured
local AFK_WARNING = 60   -- seconds before it that the alert plays
local ASK_AGAIN = 1800   -- seconds until the same driver can be asked to go up again
local RELOAD = 110       -- the longest a /reload takes
local STATE_ORDER = { open = 1, busy = 2 } -- the rest, paused or closed, come after
local UNDERCUT_SOUND = SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN or 5274
local AFK_SOUND = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959

-- The rides of all drivers.
local SLOT = 300          -- they are counted by such stretches of time, in seconds
local SLOTS = 12          -- how many of these count
local ENOUGH = 600        -- seconds from which on a rate says something
local SILENCE = 900       -- seconds after which a driver's count starts anew, longer than Wuber ever keeps silent
local LANDING = 30        -- seconds the fastest crew needs for a summon
local COUNT = 22          -- the field of a driver's message with their count of summons
local AT_ONCE = 5         -- rides let through on top of that, as some were under way before

-- What riders remember of you.
local PRICE_SLIP = 60     -- seconds within which a raised price can be lowered again without a wait
local PRICE_KEEP = 720    -- seconds without a word of yours until your prices are forgotten
local PLACE_FAR = 3500    -- yards between two places from which on going there is a move
local PLACE_ZONE = 3000   -- how far a zone reaches whose map isn't known
local PLACE_WINDOW = 1800 -- seconds a move counts
local PLACE_MOVES = 24    -- moves remembered
local PLACE_RETURNS = 3   -- moves back to an earlier place that are too many
local PLACE_PAUSE = 900   -- seconds the pause lasts from your last move on
local FEWEST_MOVES = 9    -- fewer never get you paused

local said           -- what your Wuber tells riders now: dest, price, state, queue, ahead, seats, wuberHour; nil unlisted
local prices = {}    -- [driver key] = { price, was, at }: their price, the one before and when it changed
local told           -- the lowest price under yours you were told of; nil starts anew
local toldFor        -- your prices then

local HEARD = 300         -- seconds after the last word from any driver in which you still count as listening

local traffic        -- the rides counted, see Count; nil until login
local hour           -- the present one of those kept for good, see Keep
local heardAt        -- when any driver was last heard
local counts = {}    -- [driver key] = the count they last told, until the next look

-- Values the game keeps secret from addons read as nil.
local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- Wuber's global table, or what stands in for it.
local function Source() return Wuber.stand or _G.Wuber end

-- Wuber's key for you: your whole name in lower case. The game gives the
-- surname as a second value: UnitName("player") is "Ana", "Smith".
local function Me()
    local source = Source()
    local key = type(source) == "table" and source.myKey
    if type(key) == "string" and key ~= "?" then return key end
    local first, surname = UnitName("player")
    first, surname = Plain(first) or "", Plain(surname) or ""
    return (surname ~= "" and first .. " " .. surname or first):lower()
end

local function Settings()
    if Wuber.stand then return Wuber.stand.Settings() end
    local chars = type(WuberDB) == "table" and WuberDB.chars
    return type(chars) == "table" and chars[Me()] or nil
end

local function Alert(text, sound)
    UIErrorsFrame:AddMessage(text, 1, 0.82, 0)
    PlaySound(sound, "Master")
end

local function Results(ok, ...)
    if ok then return ... end
end

-- Calls a function of Wuber's by its path, as in Ask("Drive.NetBeacon").
-- Nil when Wuber isn't there, has no such function or it fails.
local function Ask(path, ...)
    local at = Source()
    for part in path:gmatch("[^.]+") do
        if type(at) ~= "table" then return nil end
        at = at[part]
    end
    if type(at) ~= "function" then return nil end
    return Results(pcall(at, ...))
end

-- Whether this was kept by this character through a /reload just now.
local function Reloaded(kept) return kept and kept.guid == UnitGUID("player") and time() - kept.at < RELOAD end

-- For WuberChannels.lua.
Wuber.Plain, Wuber.Me, Wuber.Ask, Wuber.Reloaded, Wuber.Source = Plain, Me, Ask, Reloaded, Source

--------------------------------------------------------------------------------
-- What riders remember of you
--------------------------------------------------------------------------------

-- Riders' copies of Wuber keep the prices you asked and your moves from place
-- to place: they sort you at the old price for a while after you lower it,
-- and show you as paused once you go back and forth too much. Both are worked
-- out here as they do it and saved, as riders remember them through your
-- /reload. StandsAt and SayPrice, IsRound and NotePlace are the functions of
-- nearly the same names in Wuber's Net/Beacons.lua.
--
-- That is what a rider knows who heard all you said. One who came online later
-- knows less, so to them you may not be paused; nor are you to riders who have
-- you as a favourite, a raincheck of yours or a ride with you.

-- { key, price, places } of the character you're on.
local function Record()
    local db, key = addon.db.wuber, Me()
    if not db.heard or db.heard.key ~= key then db.heard = { key = key } end
    return db.heard
end

-- The price a record is sorted at, and when its own price counts at last; nil
-- when it does already.
local function StandsAt(r, now)
    local top, till = r.price, nil
    for _, old in ipairs(r) do
        if old.price > r.price and now - old.till < SETTLE and not (r.free and old.till <= r.free) then
            top, till = math.max(top, old.price), math.max(till or 0, old.till + SETTLE)
        end
    end
    return top, till
end

-- r: price, place, since (when it came), changed (the last change), calm (no
-- change for a while before it), hop and free (the last change of place, and
-- up to when it made riders forget), at (last heard), and the older prices as
-- { price, from, till }.
local function SayPrice(r, price, place, now)
    local moved = place ~= r.place and not Ask("SamePlace", place, r.place)
    local fresh = moved and not (r.hop and now - r.hop < SETTLE)
    if price ~= r.price or fresh then
        local slip = price < r.price and not moved and r.calm and now - r.since <= PRICE_SLIP
        if not slip then
            local last = r[#r]
            if last and now - last.from < 60 and not (r.free and last.from <= r.free) then
                last.price, last.till = math.max(last.price, r.price), now
            else
                while r[1] and now - r[1].till >= SETTLE do table.remove(r, 1) end
                r[#r + 1] = { price = r.price, from = now, till = now }
            end
        end
        r.calm = fresh or not (r.changed and now - r.changed < SETTLE)
        if price ~= r.price then r.changed = now end
        r.price, r.since = price, now
    end
    if moved then r.hop, r.free = now, fresh and now or nil end
    r.place, r.at = place, now
end

-- What riders remember of a driver's prices, r, after one more message; nil for
-- the first. WUBER HOUR's price is kept apart from the usual one, which waits
-- until the hour is over.
function Wuber.Remember(r, said)
    local now = time()
    if r and now - r.at > PRICE_KEEP then r = nil end
    if said.wuberHour then
        if r then r.at = now end
    elseif r then
        SayPrice(r, said.price, said.dest, now)
    else
        r = { price = said.price, place = said.dest, since = now, at = now, calm = true }
    end
    return r
end

-- The price they sort such a driver at now.
function Wuber.SortedAt(r) return (StandsAt(r, time())) end

-- said: your listing as Wuber tells it to riders.
function Wuber:HearPrice(said)
    local record = Record()
    record.price = Wuber.Remember(record.price, said)
end

-- The price riders sort you at when you ask this one, and when this one counts.
function Wuber:OrderPrice(price)
    local r, now = Record().price, time()
    if not r or now - r.at > PRICE_KEEP then return price end
    local top, till = StandsAt(r, now)
    if not till or top <= price then return price end
    return top, till - now + GetTime()
end

local spots = {} -- [a place's name] = { name, continent, x, y, reach }, once known

-- Where a place is and how far it reaches; nil when Wuber doesn't know it.
local function Spot(name)
    local place = Ask("ExactPlace", name or "")
    if not place then return nil end
    if spots[place.name] then return spots[place.name] end
    local continent, x, y = Ask("PlaceWorld", place)
    local reach = 0
    if place.kind == "zone" then
        local _, cornerX, cornerY = Ask("WorldPos", place.mapID, 0, 0)
        reach = continent and cornerX and math.sqrt((cornerX - x) ^ 2 + (cornerY - y) ^ 2) or PLACE_ZONE
        for _, town in ipairs(continent and {} or Source().PLACES or {}) do
            if town.zone == place.name and not continent then continent, x, y = Ask("PlaceWorld", town) end
        end
    end
    if continent then
        spots[place.name] = { name = place.name, continent = continent, x = x, y = y, reach = reach }
    end
    return spots[place.name]
end

local function FarApart(nameA, nameB)
    local a, b = Spot(nameA), Spot(nameB)
    if not a or not b then return false end
    return a.continent ~= b.continent
        or math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) - a.reach - b.reach >= PLACE_FAR
end

-- Whether these moves are too many: whichever one place is taken for your
-- base, enough returns don't touch it, and not all between the same two.
local function IsRound(r)
    local nodes, named, returns = { [r[1].from] = true }, {}, {}
    for _, move in ipairs(r) do
        named[move.left] = true
        if named[move.named] then returns[#returns + 1] = move end
        named[move.named], nodes[move.to] = true, true
    end
    for base in pairs(nodes) do
        local count, first, other = 0, nil, false
        for _, move in ipairs(returns) do
            if move.from ~= base and move.to ~= base then
                count, first = count + 1, first or move
                other = other or not (move.from == first.from and move.to == first.to
                    or move.from == first.to and move.to == first.from)
            end
        end
        if count < PLACE_RETURNS or not other then return false end
    end
    return true
end

-- You're open at dest now. r: dest, named (its place), spot (where this stay
-- began), node (the same among the moves, where places near each other are
-- one), at, movedAt, roams (paused for it), and the moves as { t, from, to,
-- left, named }. Returns r, a new one at your first word.
local function NotePlace(r, dest, now)
    if r then r.at = now end
    local spot = not (r and r.dest == dest) and Spot(dest)
    if not spot then return r end
    local name = spot.name
    if not r then return { dest = dest, named = name, spot = name, node = name, at = now } end
    local left = r.named
    r.dest, r.named = dest, name
    if not FarApart(r.spot, name) then return r end
    while r[1] and (now - r[1].t >= PLACE_WINDOW or #r >= PLACE_MOVES) do table.remove(r, 1) end
    if not r[1] then r.roams = nil end
    local node
    for i = #r, 1, -1 do
        node = node or not FarApart(r[i].from, name) and r[i].from or not FarApart(r[i].to, name) and r[i].to or nil
    end
    r[#r + 1] = { t = now, from = r.node, to = node or name, left = left, named = name }
    r.spot, r.node, r.movedAt = name, node or name, now
    if IsRound(r) then r.roams = true end
    return r
end

-- What riders last heard of you, with the time of it: your own words as they
-- came back on Wuber's channel, or without one what it would tell them now.
local function LastHeard(said)
    local beacons = Ask("Mod", "Net.Beacons")
    local LastSaid = type(beacons) == "table" and beacons.LastSaid
    if type(LastSaid) == "function" then
        local ok, echo = pcall(LastSaid)
        if ok and type(echo) == "table" and echo.at then return echo, echo.at - GetTime() + time() end
    end
    return said, time()
end

function Wuber:HearPlace(said)
    local record = Record()
    local heard, at = LastHeard(said)
    local r = record.places
    if heard.state == "open" then r = NotePlace(r, heard.dest, at) end
    if r and r.roams and at - r.movedAt >= PLACE_PAUSE then
        for i = #r, 1, -1 do r[i] = nil end
        r.roams, r.told = nil, nil
    end
    record.places = r
end

-- When the pause for your moves ends, nil without one. Riders end it at the
-- first they hear of you after that: Wuber speaks up every 5 minutes.
function Wuber:RoamingUntil()
    local r = Record().places
    return r and r.roams and r.movedAt + PLACE_PAUSE - time() + GetTime() or nil
end

-- The places where being open again would get you paused, the last one you
-- were at first, and until when; nil without any.
function Wuber:Returns()
    local r, now = Record().places, time()
    if not r or r.roams or #r + 1 < FEWEST_MOVES then return nil end
    local function Pauses(name, at)
        local copy = { dest = r.dest, named = r.named, spot = r.spot, node = r.node }
        for i, move in ipairs(r) do copy[i] = move end
        return NotePlace(copy, name, at).roams == true
    end
    local names, seen, till = {}, { [r.named] = true }, now
    local function Look(name)
        if seen[name] then return end
        seen[name] = true
        if not Pauses(name, now) then return end
        names[#names + 1] = name
        for _, move in ipairs(r) do -- it ends as one of the moves stops counting
            local at = move.t + PLACE_WINDOW
            if at > now and not Pauses(name, at) then
                till = math.max(till, at)
                break
            end
        end
    end
    -- A stay can begin at one place and end at another near it.
    for i = #r, 1, -1 do
        Look(r[i].named)
        Look(r[i].left)
    end
    if #names > 0 then return names, till - now + GetTime() end
end

-- Whether there is news of the pause since this was last asked: "paused" once
-- you are, "returns" once per place from which going back would do it.
function Wuber:RoamingNews()
    local r = Record().places
    local news = r and (r.roams and "paused" or self:Returns() and r.movedAt) or nil
    if not news or news == r.told then return nil end
    r.told = news
    return news == "paused" and "paused" or "returns"
end

--------------------------------------------------------------------------------
-- What riders hear of you
--------------------------------------------------------------------------------

local function Listen()
    local new = Ask("Drive.NetBeacon")
    said = type(new) == "table" and new or nil
    if said then
        Wuber:HearPrice(said)
        Wuber:HearPlace(said)
    end
end

-- Open, busy, paused, closed, or unlisted when you drive and Wuber still
-- tells riders nothing. Second, when a pause for your moves ends: your own
-- Wuber doesn't know of it.
local function MyState(settings)
    if settings.drive ~= true then return "closed" end
    if settings.paused then return "paused" end
    if not said then return "unlisted" end
    local roaming = said.state ~= "paused" and Wuber:RoamingUntil()
    if roaming then return "paused", roaming end
    return said.state
end

-- Where you summon to: as riders hear it, else as set in Wuber, else where
-- you stand, by Wuber's name for it. The game's zone name is another one at
-- some places: Burning Steppes on the slopes of Blackrock Mountain.
local function Place(settings)
    if said and (said.dest or "") ~= "" then return said.dest end
    if settings and (settings.dest or "") ~= "" then return settings.dest end
    return Ask("DestHere") or Plain(GetRealZoneText()) or ""
end

--------------------------------------------------------------------------------
-- The rides of all drivers
--------------------------------------------------------------------------------

-- With all a driver tells riders goes how many summons they have done, as
-- confirmed by the riders' own Wuber: each rider once a day. What it grows by is
-- the rides they did since. It is read from the messages themselves, as Wuber
-- lets a count it doubts grow slowly, which would look like rides.
--
-- traffic.drivers[key] = { count, at, state, place, price, closed, slots }: what
-- they last told and when; closed once they stopped, until they are heard again;
-- slots are the rides at this place. traffic.places[place] = { name, slots }.
-- A slot is { rides, seconds, gold, mine }: seconds the drivers were open or
-- busy, gold what the rides brought, in copper, mine how many of them you did.

-- One key for all the names of a place.
local function PlaceKey(name)
    local known = Ask("ExactPlace", name)
    return Ask("NormPlace", type(known) == "table" and known.name or name) or name:lower()
end

local function Add(slots, rides, seconds, gold, mine)
    local i = math.floor(time() / SLOT)
    local slot = slots[i] or { rides = 0, seconds = 0, gold = 0, mine = 0 }
    slots[i] = slot
    slot.rides, slot.seconds = slot.rides + rides, slot.seconds + seconds
    slot.gold, slot.mine = slot.gold + gold, slot.mine + mine
end

-- Rides, seconds, gold and mine of the last hour. Older slots go.
local function Sum(slots)
    local first, rides, seconds, gold, mine = math.floor(time() / SLOT) - SLOTS + 1, 0, 0, 0, 0
    for i, slot in pairs(slots) do
        if i < first then
            slots[i] = nil
        else
            rides, seconds = rides + slot.rides, seconds + slot.seconds
            gold, mine = gold + slot.gold, mine + slot.mine
        end
    end
    return rides, seconds, gold, mine
end

-- How many seconds of that hour you have been listening.
local function Listened()
    local now = time()
    return now - math.max(traffic.since, (math.floor(now / SLOT) - SLOTS + 1) * SLOT)
end

-- The same is kept for good by the hour: history.hours[hours since 1970] =
-- "seconds you listened|place:rides:seconds:silver:mine;..." with the places as
-- numbers, history.ids[place's key] = its number and history.names[number].
-- The present hour is a table until it's over or you log out:
-- { at, heard, places = { [number] = { rides, seconds, silver, mine } } }.
local function Unpack(at, text)
    local heard, rest = text:match("^(%d+)|(.*)$")
    local out = { at = at, heard = tonumber(heard) or 0, places = {} }
    for id, rides, seconds, silver, mine in (rest or ""):gmatch("(%d+):(%d+):(%d+):(%d+):(%d+)") do
        out.places[tonumber(id)] = {
            rides = tonumber(rides), seconds = tonumber(seconds), silver = tonumber(silver), mine = tonumber(mine),
        }
    end
    return out
end

local function Pack()
    local out = {}
    for id, place in pairs(hour.places) do
        out[#out + 1] = ("%d:%d:%d:%d:%d"):format(id, place.rides, math.floor(place.seconds + 0.5),
            math.floor(place.silver + 0.5), place.mine)
    end
    if hour.heard > 0 or #out > 0 then
        addon.db.wuber.history.hours[hour.at] = ("%d|%s"):format(hour.heard, table.concat(out, ";"))
    end
end

local function Listening() return heardAt and GetTime() - heardAt < HEARD end

-- Every second: whether another hour began, and whether you listen.
local function TurnHour()
    local hours, at = addon.db.wuber.history.hours, math.floor(time() / 3600)
    if not hour or hour.at ~= at then
        if hour then Pack() end
        hour = Unpack(at, hours[at] or "")
        hours[at] = nil
    end
    if Listening() then hour.heard = hour.heard + 1 end
end

local function Keep(key, name, rides, seconds, gold, mine)
    if not hour or not Listening() then return end
    local history = addon.db.wuber.history
    local id = history.ids[key]
    if not id then
        id = #history.names + 1
        history.ids[key], history.names[id] = id, name
    end
    local place = hour.places[id] or { rides = 0, seconds = 0, silver = 0, mine = 0 }
    hour.places[id] = place
    place.rides, place.seconds = place.rides + rides, place.seconds + seconds
    place.silver, place.mine = place.silver + gold / 100, place.mine + mine
end

-- What a driver tells now. The rides since the last time belong to the place
-- and price of then.
local function Count(key, count, state, dest, price)
    local now, place, driver = time(), PlaceKey(dest), traffic.drivers[key]
    if driver and now - driver.at <= SILENCE then
        -- The copy of an older message, late on another channel.
        if count < driver.count and not driver.closed then return end
        local rides, seconds = math.max(0, count - driver.count), now - driver.at
        if rides <= AT_ONCE + seconds / LANDING then
            -- Whoever closes or pauses still brings those who wait.
            if driver.closed or driver.state ~= "open" and driver.state ~= "busy" then seconds = 0 end
            local gold, mine = rides * driver.price, key == Me() and rides or 0
            Add(driver.slots, rides, seconds, gold, mine)
            local at = traffic.places[driver.place]
            Add(at.slots, rides, seconds, gold, mine)
            Keep(driver.place, at.name, rides, seconds, gold, mine)
        end
    end
    if not driver or driver.place ~= place then
        driver = { slots = {} }
        traffic.drivers[key] = driver
    end
    traffic.places[place] = traffic.places[place] or { name = dest, slots = {} }
    driver.count, driver.at, driver.state, driver.place, driver.price = count, now, state, place, price
    driver.closed = nil
end

-- Once Wuber has read the same messages, so its list has the place and price.
local function CountHeard()
    local drivers = Source().drivers
    for key, count in pairs(counts) do
        local driver = type(drivers) == "table" and drivers[key]
        if driver and driver.price and (driver.dest or "") ~= "" and not Ask("Drive.IsCrewKey", key) then
            Count(key, count, driver.state, driver.dest, driver.price)
        end
        counts[key] = nil
    end
end

local function CountOwn()
    local me = Me()
    if said and said.price and (said.dest or "") ~= "" then
        Count(me, Ask("Drive.RankCount") or 0, said.state, said.dest, said.price)
    elseif traffic.drivers[me] then
        traffic.drivers[me].closed = true
    end
end

local function Forget()
    for key, driver in pairs(traffic.drivers) do
        Sum(driver.slots)
        if not next(driver.slots) and time() - driver.at > SILENCE then traffic.drivers[key] = nil end
    end
end

addon:On("CHAT_MSG_ADDON", function(prefix, text, _, sender, _, _, index, name)
    if not traffic or type(Source()) ~= "table" or Plain(prefix) ~= Source().PREFIX then return end
    text, sender, name = Plain(text), Plain(sender), Plain(name)
    local what = text and sender and text:match("^([DX])~")
    if not what then return end
    -- A community reaches other worlds, where somebody may have the same name.
    if not name or name == "" then name = Plain(select(2, GetChannelName(Plain(index) or 0))) end
    if type(name) == "string" and name:lower():find("^community:") then return end
    local key = Ask("Key", sender)
    if not key or key == Me() then return end
    if what == "D" then
        heardAt = GetTime()
        counts[key] = math.max(counts[key] or 0, tonumber((select(COUNT + 2, strsplit("~", text)))) or 0)
    else
        counts[key] = nil
        if traffic.drivers[key] then traffic.drivers[key].closed = true end
    end
end)

-- A driver's rides here in the last hour, and the seconds they took riders.
local function RidesOf(key)
    local driver = traffic and traffic.drivers[key]
    if driver then return Sum(driver.slots) end
end

local function PerHour(rides, seconds)
    return rides and seconds >= ENOUGH and rides * 3600 / seconds or nil
end

-- At your place in the last hour: rides an hour, nil before enough was heard,
-- how many of the rides are yours, and how many there were.
function Wuber:RidesHere()
    local place = traffic and self.place and traffic.places[PlaceKey(self.place)]
    if not place then return nil end
    local rides, _, _, mine = Sum(place.slots)
    return PerHour(rides, Listened()), mine, rides
end

-- All places with drivers, riders who want one, or rides in the last hour:
-- { name, here, drivers, open, busy, waiting, wanted, low, price, high, rides,
-- seconds, perHour, yours }, wanted being the riders no driver has served, price the
-- usual one, seconds how long the rides were counted, and yours what you would take
-- an hour: the gold of all of them in the last one, shared by those there now and
-- you. What a driver there took while being there says little: one ride in a short
-- visit is a lot an hour.
function Wuber:Places()
    local out, by, here = {}, {}, PlaceKey(self.place or "")
    local function Place(name)
        local key = PlaceKey(name)
        if not by[key] then
            by[key] = { name = name, here = key == here, drivers = 0, open = 0, busy = 0, waiting = 0, wanted = 0, rides = 0 }
            out[#out + 1] = by[key]
        end
        return by[key]
    end
    for _, known in ipairs(Ask("DriverList.PlaceSummary") or {}) do
        local row = Place(known.place)
        -- Whoever is paused takes nobody.
        row.drivers, row.open, row.busy, row.waiting = known.open + known.busy, known.open, known.busy, known.waiting
        row.wanted, row.low, row.price, row.high = known.bountyRiders, known.lo, known.mid, known.hi
        row.mine = known.mine
        -- Yours isn't among Wuber's prices.
        if known.mine and not row.price then row.price = self.mine and self.mine.price end
    end
    for _, place in pairs(traffic and traffic.places or {}) do
        local rides, taking, gold = Sum(place.slots)
        if rides > 0 or taking > 0 then
            local row = Place(place.name)
            row.rides, row.seconds = rides, Listened()
            row.perHour = PerHour(rides, row.seconds)
            local all = PerHour(gold, row.seconds)
            row.yours = all and all / math.max(1, row.open + row.busy + (row.mine and 0 or 1))
        end
    end
    return out
end

local past = {} -- [days] = { minute, rows, heard }: what Past worked out last

-- All places with drivers or rides in the last days, or ever without a number:
-- { name, here, drivers, rides, mine, seconds, perHour, price, yours, hours }, and
-- the seconds you listened. drivers is how many there were on average, price what a
-- ride brought, yours what you would take an hour as one more of them. hours[0 to 23, by your
-- clock] has the same for that hour of the day, each number nil while too little
-- was heard. The rows are the same ones for a minute.
function Wuber:Past(days)
    local minute, known = math.floor(time() / 60), past[days or 0]
    if not hour then return {}, 0 end
    if known and known.minute == minute then return known.rows, known.heard end
    local history, places, heard = addon.db.wuber.history, {}, { all = 0 }
    local function Sums() return { rides = 0, seconds = 0, silver = 0, mine = 0 } end
    local function Take(one)
        local clock = tonumber(date("%H", one.at * 3600))
        heard.all, heard[clock] = heard.all + one.heard, (heard[clock] or 0) + one.heard
        for id, more in pairs(one.places) do
            places[id] = places[id] or { all = Sums() }
            places[id][clock] = places[id][clock] or Sums()
            for _, sums in ipairs({ places[id].all, places[id][clock] }) do
                for what, value in pairs(more) do sums[what] = sums[what] + value end
            end
        end
    end
    for at, text in pairs(history.hours) do
        if not days or at > hour.at - days * 24 then Take(Unpack(at, text)) end
    end
    Take(hour)

    -- The numbers for some of these hours, from what was summed up in them.
    local function Rates(sums, listened)
        local enough = listened >= ENOUGH
        -- Your time there is among theirs. How long it was isn't kept: about your part of the rides.
        local own = sums.rides > 0 and math.min(listened, sums.seconds * sums.mine / sums.rides) or 0
        return {
            rides = sums.rides, mine = sums.mine, seconds = listened,
            drivers = enough and sums.seconds / listened or nil,
            perHour = PerHour(sums.rides, listened),
            price = sums.rides > 0 and sums.silver * 100 / sums.rides or nil,
            yours = enough and sums.silver * 100 * 3600 / (sums.seconds + listened - own) or nil,
        }
    end
    local rows, here = {}, PlaceKey(self.place or "")
    for key, id in pairs(history.ids) do
        local place = places[id]
        if place then
            local row = Rates(place.all, heard.all)
            row.name, row.here, row.hours = history.names[id], key == here, {}
            for clock = 0, 23 do
                if heard[clock] then row.hours[clock] = Rates(place[clock] or Sums(), heard[clock]) end
            end
            rows[#rows + 1] = row
        end
    end
    past[days or 0] = { minute = minute, rows = rows, heard = heard.all }
    return rows, heard.all
end

addon:On("PLAYER_LOGOUT", function()
    if hour then Pack() end
    if not traffic then return end
    traffic.guid, traffic.at = UnitGUID("player"), time()
    addon.db.wuber.traffic = traffic
end)

--------------------------------------------------------------------------------
-- The drivers here
--------------------------------------------------------------------------------

-- Keeps what a driver asked before, from one look to the next.
local function Track(driver)
    local known = prices[driver.key]
    if not known then
        known = { price = driver.price }
        prices[driver.key] = known
    elseif known.price ~= driver.price then
        known.was, known.price, known.at = known.price, driver.price, GetTime()
    end
    return known
end

local function Row(driver, known)
    local order = math.max(driver.price, driver.orderPrice or 0)
    return {
        key = driver.key,
        address = driver.addr or driver.name,
        name = driver.name or driver.key,
        price = driver.price,
        on = driver.on, -- what they ask on single channels
        order = order,
        settles = order > driver.price and known.was == order and known.at + SETTLE or nil,
        was = known.was,
        changed = known.at,
        state = driver.state,
        riders = (driver.queue or 0) + (driver.ahead or 0),
        seats = driver.seats,
        hour = driver.wuberHour == true,
        summon = driver.avgSummon,
        summons = driver.rank,
        note = driver.note,
        heard = driver.heard,
        version = driver.ver,
        told = driver.told == true, -- known from other players' lists only
    }
end

local function MyRow(settings)
    local price = settings.price or 0
    local heard = said or {}
    local order, settles = price, nil
    if not heard.wuberHour then order, settles = Wuber:OrderPrice(price) end
    local state, roaming = MyState(settings)
    return {
        mine = true,
        name = "You",
        price = price,
        order = order,
        settles = settles,
        state = state,
        manual = settings.paused, -- by your own Pause, not by Wuber's
        roaming = roaming, -- when the pause for your moves ends
        lastRide = Ask("Drive.LastRide") == true, -- you take no new riders, then close
        riders = said and (said.queue or 0) + (said.ahead or 0) or 0,
        seats = said and said.seats,
        hour = heard.wuberHour == true,
    }
end

-- Wuber's booking button counts fares close to the cheapest as equal, and
-- shares riders evenly among the free drivers asking them: up to 1g more, and
-- up to half as much again, with the cheapest rounded up to a full step.
local function ShareLimit(low)
    local step = low < 10000 and 1000 or 2500
    local from = math.ceil(low / step) * step
    return math.max(low, math.min(from + 10000, math.floor(from * 1.5)))
end

-- What you ask on a channel, by its word, and what somebody else does.
local function Mine(word) return Wuber.stand and word and addon.Summons:PriceOn(word) or Wuber.mine.price end
local function Theirs(row, word) return row.on and row.on[word] and row.on[word].price or row.price end

Wuber.Theirs = Theirs

-- Your price against another driver's: the highest on the channels both of you are on,
-- and your usual one without any.
function Wuber.Against(row)
    local price
    for _, word in ipairs(row.channels) do
        if Wuber.live[word] then price = math.max(price or 0, Mine(word)) end
    end
    return price or Wuber.mine.price
end

-- How your prices stand against the other drivers here, open or busy: "alone";
-- "cheapest", also with others at your price; "shared" when somebody asks less
-- but you still share riders; "undercut" when you don't. nil in WUBER HOUR, as
-- its price is a special one.
local function Standing(rows, mine)
    if not mine or mine.hour then return nil end
    local stands = "alone"
    for _, row in ipairs(rows) do
        if not row.mine and STATE_ORDER[row.state] then
            local price = Wuber.Against(row)
            if row.hour or price > ShareLimit(row.price) then return "undercut" end
            stands = (price > row.price or stands == "shared") and "shared" or "cheapest"
        end
    end
    return stands
end

-- The price of the cheapest open driver here on a channel, by its word, and how yours
-- stands against it: "cheapest" when nobody asks less, "shared" when somebody does but
-- you still share riders there, "undercut" when you don't. Nil when none is known.
function Wuber:PriceOn(word)
    local mine, low, first = self.mine, nil, false
    for _, row in ipairs(self:DriversOn(word)) do
        if row.state == "open" then
            local price = Theirs(row, word)
            low = math.min(low or price, price)
            first = first or row.hour
        end
    end
    if not low or not mine then return low end
    if first and not mine.hour then return low, "undercut" end
    local price = Mine(word)
    if price <= low or mine.hour and not first then return low, "cheapest" end
    return low, price > ShareLimit(low) and "undercut" or "shared"
end

-- The highest price that shares riders with one who asks low, in full steps of 5s.
function Wuber.MaxPrice(low) return math.floor(ShareLimit(low) / 500) * 500 end

-- On how many of the channels you're in you share riders, and of how many. Riders mostly
-- compare the drivers of their own channel: in a crowd their Wuber has no time to ask
-- those it only hears of from others, and a booking leaves them out.
function Wuber:SharedOn()
    local on, of = 0, 0
    for word in pairs(self.live) do
        local _, stands = self:PriceOn(word)
        of = of + 1
        if stands ~= "undercut" then on = on + 1 end
    end
    return on, of
end

-- What to ask so that riders are shared with the others here, or with least, so that
-- nobody is cheaper: the price that does it everywhere, and when channels allow another
-- one, those of all channels with other drivers: [a channel's word] = price.
function Wuber:PricesTo(least)
    local all, on, differs = self.share, {}, false
    if least then all = self.lowest and self.lowest.price end
    if not all or not self.stand or self.mine and self.mine.hour then return all end
    for word in pairs(self.live) do
        local low = self:PriceOn(word)
        if low then
            on[word] = least and low or Wuber.MaxPrice(low)
            differs = differs or on[word] ~= all
        end
    end
    return all, differs and on or nil
end

--------------------------------------------------------------------------------
-- Prices that follow the other drivers by themselves
--------------------------------------------------------------------------------

-- Riders rank you at the highest price they heard from you in the last 10 minutes. So
-- a raise you have to take back costs you riders for that long, while a cheaper driver
-- costs you some at once: yours goes down soon and up late, to the highest price that
-- was right all the time since.
local FOLLOW_DOWN = 15   -- seconds a cheaper driver has to be there: more than a slip of theirs lasts
local FOLLOW_UP = 300    -- seconds without one: more than a driver is busy for a moment
Wuber.RAISES = { 5, 15, 30, 60, 120, 180, 300, 600, 900 } -- what else you can have there
local LESS = 100         -- how far you go below the cheapest to undercut: 1s

local aims = {}          -- [a channel's word] = { down, at, price }: what yours is about to be, and since when
local aimsAt             -- the place they are for
local atOnce = false     -- you changed something yourself, true or the channel's word: no waiting

local function Auto() return addon.db.summons.follow end

-- The seconds your price waits before it goes up.
function Wuber:RaiseAfter() return Auto().raise or FOLLOW_UP end

function Wuber:SetRaiseAfter(seconds) Auto().raise = seconds end

-- How your price follows the others on a channel: "undercut", "match" or "max"; nil
-- where you set it yourself.
function Wuber:AutoOn(word)
    local auto = Auto()
    local mode = auto.on and auto.on[word] or auto.mode
    return self.stand and mode ~= "off" and mode or nil
end

-- The same of all channels you're in, "mixed" when they differ.
function Wuber:AutoPrice()
    if not self.stand then return nil end
    local all
    for word in pairs(self.live or {}) do
        local mode = self:AutoOn(word) or "off"
        if all and all ~= mode then return "mixed" end
        all = mode
    end
    all = all or Auto().mode
    return all ~= "off" and all or nil
end

-- What to ask on a channel: your usual price without an open driver there. Second,
-- whether there is one.
local function AimOn(word)
    local auto, mode, low = Auto(), Wuber:AutoOn(word), nil
    for _, row in ipairs(Wuber:DriversOn(word)) do
        if row.state == "open" and not row.hour then low = math.min(low or math.huge, Theirs(row, word)) end
    end
    if not low then return addon.db.summons.price, false end
    local price = mode == "max" and Wuber.MaxPrice(low) or mode == "undercut" and low - LESS or low
    return math.max(auto.least, math.min(auto.most, price)), true
end

local function FollowOn(word, soon, open, now)
    local Summons = addon.Summons
    local have = Summons:PriceOn(word)
    local want, others = AimOn(word)
    local down, aim = others and want < have, aims[word]
    if want == have then
        aims[word] = nil
        return
    end
    if not aim or aim.down ~= down then aim = { down = down, at = now, price = want } end
    aim.price = (down or soon) and want or math.min(aim.price, want)
    aims[word] = aim
    if not soon and now - aim.at < (down and FOLLOW_DOWN or Wuber:RaiseAfter()) then return end
    aims[word] = nil
    Summons:SetPriceOn(word, aim.price)
    if open then Summons:Note("Price " .. addon.PlainMoney(aim.price) .. " on", nil, word) end
end

local function Follow()
    if not Wuber:AutoPrice() then return end
    local Summons, now = addon.Summons, GetTime()
    local open, place = Summons:IsOpen(), Summons:Place()
    aimsAt = aimsAt or addon.db.summons.own.place
    -- Riders forget your prices when you go to another place, and hear none while closed.
    local all, one = atOnce == true or not open or aimsAt ~= place, atOnce
    if aimsAt ~= place then wipe(aims) end
    aimsAt, atOnce = place, false
    for word in pairs(Wuber.live) do
        if not Wuber:AutoOn(word) then aims[word] = nil else FollowOn(word, all or one == word, open, now) end
    end
end

-- What your price on a channel is about to be, and the seconds until then.
function Wuber:AimOn(word)
    local aim = self:AutoOn(word) and aims[word]
    if not aim then return nil end
    return aim.price, math.max(0, aim.at + (aim.down and FOLLOW_DOWN or self:RaiseAfter()) - GetTime())
end

-- Whether a cheaper driver costs you no riders: yours follows where they ask less.
local function Followed(row)
    if not Wuber:AutoPrice() or Auto().least > ShareLimit(row.price) then return false end
    for _, word in ipairs(row.channels) do
        if Wuber.live[word] and not Wuber:AutoOn(word) and Mine(word) > Theirs(row, word) then return false end
    end
    return true
end

-- After a change of yours, on one channel or on all of them.
function Wuber:FollowNow(word)
    atOnce = word or true
    self:Update()
    atOnce = false
end

-- mode: as in AutoOn, nil for off. For one channel, which keeps its price when it is off,
-- or for all of them: then your usual price comes back where yours followed.
function Wuber:SetAutoPrice(mode, word)
    local auto = Auto()
    if word then
        auto.on = auto.on or {}
        auto.on[word] = (mode or "off") ~= (auto.mode or "off") and (mode or "off") or nil
        aims[word] = nil
        return self:FollowNow(word)
    end
    if not mode then
        for own in pairs(addon.db.summons.own.on or {}) do
            if self:AutoOn(own) then addon.Summons:SetPriceOn(own) end
        end
    end
    auto.mode, auto.on = mode, nil
    wipe(aims)
    self:FollowNow()
end

-- The lowest and the highest price they go to; nil leaves one as it is.
function Wuber:SetAutoRange(least, most)
    local auto = Auto()
    if least then
        auto.least = math.max(addon.Summons.LOWEST, least)
        auto.most = math.max(auto.most, auto.least)
    end
    if most then
        auto.most = math.max(addon.Summons.LOWEST, most)
        auto.least = math.min(auto.least, auto.most)
    end
    self:FollowNow()
end

-- What you ask on the channels you're in: the lowest, the highest and whether it shares
-- riders on all of them; nil without a channel.
local function Asked()
    local low, high
    for word in pairs(Wuber.live) do
        local price = Mine(word)
        low, high = math.min(low or price, price), math.max(high or price, price)
    end
    local on, of = Wuber:SharedOn()
    return low, high, of > 0 and on == of
end

-- The order riders get drivers in. Those in WUBER HOUR go before the price is
-- looked at.
local function Before(a, b)
    local stateA, stateB = STATE_ORDER[a.state] or 3, STATE_ORDER[b.state] or 3
    if stateA ~= stateB then return stateA < stateB end
    if a.hour ~= b.hour then return a.hour end
    local priceA, priceB = a.asks or a.price, b.asks or b.price
    if priceA ~= priceB then return priceA < priceB end
    return a.name < b.name
end

-- Tells you when the cheapest price here falls under yours. What was so
-- before you opened, or before you changed your price, is no news.
local function CheckUndercut()
    local mine, low = Wuber.mine, nil
    if not mine or mine.state ~= "open" then
        told = nil
        return
    end
    local yours = mine.price .. "~" .. (addon.Summons.priced or 0)
    if toldFor ~= yours then told, toldFor = nil, yours end
    for _, row in ipairs(Wuber.rows) do
        if not row.mine and STATE_ORDER[row.state] and not row.hour and row.price < Wuber.Against(row) and not Followed(row)
            and (not low or row.price < low.price) then
            low = row
        end
    end
    local price = low and low.price or math.huge
    if told and price < told and addon.db.wuber.alert then
        local effect = "goes ahead of you"
        if Wuber.Against(low) <= ShareLimit(price) then
            effect = "you still share riders"
        end
        Alert(("%s undercut you: %s (%s)"):format(low.name, addon.Money(price, true), effect), UNDERCUT_SOUND)
    end
    told = price
end

local function WarnRoaming(text)
    Alert(text, AFK_SOUND)
    if Wuber.stand then addon.Summons:Note(text, "bad") end
end

-- Tells you when going back to a place would get you paused, and when you are.
local function CheckRoaming()
    Wuber.returns, Wuber.returnsUntil = Wuber:Returns()
    if not Wuber.mine or Wuber.mine.state == "closed" then return end
    local news = Wuber:RoamingNews()
    if news == "paused" then
        WarnRoaming(("Roaming: paused for %d min"):format(PLACE_PAUSE / 60))
    elseif news then
        WarnRoaming(("Roaming: avoid %s for %d min"):format(
            table.concat(Wuber.returns, ", "), math.ceil((Wuber.returnsUntil - GetTime()) / 60)))
    end
end

-- Whether Wuber is there to be read.
function Wuber:Available()
    return type(Source()) == "table" and type(Source().DriversSorted) == "function"
end

function Wuber:Update()
    if not self:Available() then return end
    local settings, me = Settings(), Me()
    Listen()
    local place = Place(settings)
    local here = { [place:lower()] = true } -- [a place's name] = whether it is this one
    local rows, lowest, waiting, elsewhere = {}, nil, 0, 0
    -- The list Wuber's map and booking screen draw.
    for _, driver in ipairs(Ask("DriversSorted") or {}) do
        if driver.key ~= me and driver.price and not Ask("Drive.IsCrewKey", driver.key) then
            local known = Track(driver)
            local dest = (driver.dest or ""):lower()
            if here[dest] == nil then here[dest] = Ask("GoesTo", driver.dest, place) == true end
            if here[dest] or Ask("StandsHere", driver) then
                local row = Row(driver, known)
                rows[#rows + 1] = row
                waiting = waiting + row.riders
                -- A busy driver is back within minutes, but a paused one can't be
                -- booked, and WUBER HOUR's price is a special one for that hour.
                if STATE_ORDER[row.state] and not row.hour and (not lowest or row.price < lowest.price) then
                    lowest = row
                end
            else
                elsewhere = elsewhere + 1
            end
        end
    end
    local mine = settings and MyRow(settings)
    if mine then rows[#rows + 1] = mine end
    table.sort(rows, Before)

    -- Prices are only compared among drivers in WUBER HOUR, or among the others. They
    -- count at once, except for riders who had their Wuber open at the older, higher
    -- one: those go by row.order until it settles.
    local hour, low, theirs = mine ~= nil and mine.hour, nil, nil
    for _, row in ipairs(rows) do
        if row.state == "open" and row.hour == hour then
            low = math.min(low or row.price, row.price)
            if not row.mine then theirs = math.min(theirs or row.price, row.price) end
        end
    end
    local limit, sharing, ahead = low and ShareLimit(low), 0, nil
    for _, row in ipairs(rows) do
        if row.state == "open" then
            row.shares = row.hour == hour and row.riders == 0 and row.seats ~= 0 and row.price <= limit
            if row.shares then sharing = sharing + 1 end
            if row.hour and not hour then ahead = ahead or row end
        end
    end

    if traffic then CountOwn() end
    local listened = traffic and Listened()
    for _, row in ipairs(rows) do
        local key = row.key or me
        row.rides, row.seconds = RidesOf(key)
        -- By the same time for everyone: by their own, whoever was only there for
        -- their best minutes looks far better than one who stayed.
        local known = row.rides and (row.rides > 0 or row.seconds >= ENOUGH)
        row.perHour = known and PerHour(row.rides, listened) or nil
        row.channels = self.ChannelsOf and self:ChannelsOf(key) or {}
    end

    self.live = {} -- [the word of a channel you're in] = true
    for _, channel in ipairs(self.Channels and self:Channels() or {}) do
        if channel.state == "speaking" or channel.state == "in" then self.live[channel.word] = true end
    end
    self.rows, self.place, self.mine, self.lowest = rows, place, mine, lowest
    self.limit, self.sharing, self.ahead = limit, sharing, ahead
    Follow()
    if mine and self.stand then
        mine.asks, mine.most, mine.even = Asked()
        table.sort(rows, Before)
    end
    -- What you can ask and still share riders with all of them.
    self.share = theirs and Wuber.MaxPrice(theirs) or nil
    self.waiting, self.elsewhere = waiting, elsewhere
    self.standing = Standing(rows, mine)
    CheckUndercut()
    CheckRoaming()
    addon:Fire("WUBER")
end

-- Gives the channels you're in their own prices, [a channel's word] = price, and all
-- others your usual one.
function Wuber:SetOwnPrices(on)
    for word in pairs(self.live) do addon.Summons:SetPriceOn(word, on[word]) end
    self:Update()
end

-- Sets your price, up or down: to this one, or to the cheapest other
-- driver's here. row: whose price that is, so that it counts on their channels too.
function Wuber:Match(price, row)
    self:Update()
    for _, word in ipairs(self.stand and row and row.channels or {}) do addon.Summons:SetPriceOn(word) end
    local settings = Settings()
    price = price or self.lowest and self.lowest.price
    if not settings or not price or price == settings.price then return end
    if self.stand then
        addon.Summons:SetPrice(price)
    else
        SlashCmdList.WUBER("price " .. addon.UI.PlainMoney(price):gsub(" ", ""))
        if settings.price ~= price then
            addon:Print("Wuber didn't take the price " .. addon.Money(price, true) .. ".")
        end
    end
    self:Update()
end

--------------------------------------------------------------------------------
-- Asking the others to go up
--------------------------------------------------------------------------------

local function Silver(price) return math.floor(price / 100 + 0.5) end

-- "2g50", "3g" or "90s", as players type a price; copper is rounded off.
local function Brief(price)
    local silver = Silver(price)
    local gold, rest = math.floor(silver / 100), silver % 100
    if gold == 0 then return rest .. "s" end
    return rest == 0 and gold .. "g" or ("%dg%02d"):format(gold, rest)
end

-- Drivers riders can book here at their normal price.
local function Sells(row) return STATE_ORDER[row.state] ~= nil and not row.hour end

-- Why this driver can't be asked to go up to your price now, or nil. The
-- game takes no whisper from an addon in a fight.
function Wuber:AskBlock(row)
    local mine = self.mine
    if not mine or not Sells(mine) then return "not advertising" end
    if row.hour then return "in WUBER HOUR" end
    if not Sells(row) then return "paused" end
    if Silver(row.price) >= Silver(Wuber.Against(row)) then return "not cheaper than you" end
    local wait = (addon.db.wuber.asked[row.key] or 0) + ASK_AGAIN - time()
    if wait > 0 then return ("asked, again in %d min"):format(math.ceil(wait / 60)) end
    if InCombatLockdown() or Ask("Restricted") then return "can't whisper right now" end
end

-- What a driver gets. The others' prices are a range when they differ, and
-- that Wuber shares the riders anyway is only said while your price is one
-- that does. The word "price" stays out: their Wuber reads whispers too, and
-- would list you as a customer who asks for theirs.
function Wuber:AskText(to)
    local mine = Wuber.Against(to)
    local low, high, others = mine, mine, 0
    for _, row in ipairs(self.rows) do
        if row ~= to and not row.mine and Sells(row) then
            low, high, others = math.min(low, row.price), math.max(high, row.price), others + 1
        end
    end
    local at = Brief(low)
    if Brief(high) ~= at then at = at .. "-" .. Brief(high) end
    local why = ""
    if self.limit and mine <= self.limit then
        why = ("wuber splits customers evenly up to %s anyway, "):format(Brief(self.limit))
    end
    if others == 0 then return ("hey, i have mine at %s. %scould you match me?"):format(at, why) end
    return ("hey, the other wubers all have theirs at %s. %scould you match us?"):format(at, why)
end

-- Whispers the driver of this key, going by the prices of this moment.
function Wuber:AskUp(key)
    self:Update()
    local asked = addon.db.wuber.asked
    for other, at in pairs(asked) do
        if time() - at >= ASK_AGAIN then asked[other] = nil end
    end
    for _, row in ipairs(self.rows) do
        if row.key == key and not row.mine and not self:AskBlock(row) then
            asked[key] = time()
            C_ChatInfo.SendChatMessage(self:AskText(row), "WHISPER", nil, row.address)
            return
        end
    end
end

--------------------------------------------------------------------------------
-- Your group and your rides
--------------------------------------------------------------------------------

-- Everyone in your group who isn't of your Wuber crew: { name, class, paid,
-- from, extra }, from being the word of the channel their request came from, as
-- far as known, and extra whether you're there only for the extra channels.
function Wuber:Customers()
    local out = {}
    for _, member in ipairs(Ask("Drive.Roster") or {}) do
        if not Ask("Drive.IsCrewKey", member.key) then
            local rider = Ask("Drive.Find", member.name)
            local from, extra = nil, nil
            if self.From then from, extra = self:From(member.key) end
            out[#out + 1] = {
                name = member.name,
                class = member.class,
                paid = type(rider) == "table" and rider.state == "paid",
                from = from,
                extra = extra,
            }
        end
    end
    return out
end

-- Seconds since your last paid ride, from Wuber's log; nil without one.
function Wuber:SinceLastRide()
    if self.stand then
        local paid = addon.db.summons.paid
        return paid and math.max(0, time() - paid)
    end
    local drive = type(WuberDB) == "table" and WuberDB.drive
    local rides = type(drive) == "table" and type(drive.log) == "table" and drive.log.rides
    local last = type(rides) == "table" and rides[#rides]
    local at = type(last) == "string" and tonumber(last:match("^%d+"))
    return at and math.max(0, time() - at)
end

--------------------------------------------------------------------------------
-- The button in Wuber's window
--------------------------------------------------------------------------------

-- A button made and explained as Wuber's own are, or nil when it can't.
function Wuber:MakeButton(text, title, line)
    local button = Ask("Theme.Pill", WuberFrame, text, "dark", 84, 32)
    if button then Ask("Theme.Tip", button, title, line, "ANCHOR_BOTTOM") end
    return button
end

-- Calls fn whenever Wuber shows another page.
function Wuber:OnPage(fn) Ask("Listen", "PAGE", fn) end

-- Where a button of ours fits: the round button of Wuber's to stand left of,
-- "below" its window, or nil. Only the selling page leaves the top row empty,
-- others have a title there. With Wuber kept narrow, even that page has its
-- Sell/Raid switch in the row.
function Wuber:ButtonSpot()
    local kit = Ask("Mod", "UI.Kit")
    local ui = type(kit) == "table" and kit.ui
    if type(ui) ~= "table" or ui.tab ~= "Drive" or ui.settingsOpen or Ask("Driver.CurrentScreen") ~= "console" then
        return nil
    end
    if (Ask("UI.HeadRoom") or 0) > 0 and (Ask("UI.HeadHit") or 0) > 0 then return "below" end
    local fold = type(ui.phone) == "table" and ui.phone.fold
    for _, button in ipairs({ fold or ui.close, ui.gear or ui.close, ui.close }) do
        if button:IsShown() then return button end
    end
end

--------------------------------------------------------------------------------
-- The time until AFK
--------------------------------------------------------------------------------

-- The game doesn't tell how long you've been idle, so your input is watched:
-- keys, clicks and moving. Keys typed into a chat box aren't seen, so the
-- timer can only be early. db.wuber.afkAfter is the shortest idle time the
-- game marked you AFK after, once measured. Whether moving the mouse alone
-- keeps you from it is found out as well: mouseCounts is true once it did,
-- and false for good once it didn't.
local lastInput, lastMouse = GetTime(), GetTime()
local cursorX, cursorY
local wasAFK, warned = false, false
local wasListed = false -- whether you were AFK and still listed

local function Input() lastInput = GetTime() end

addon:On("GLOBAL_MOUSE_DOWN", Input)
addon:On("GLOBAL_MOUSE_UP", Input)
addon:On("PLAYER_STARTED_MOVING", Input)
addon:On("PLAYER_STOPPED_MOVING", Input)

-- A frame with a key script takes every key unless it passes them on, and
-- that can't be set in combat. So the script comes last, and not at all when
-- passing on didn't take.
local keys
local function WatchKeys()
    if keys or InCombatLockdown() then return end
    keys = CreateFrame("Frame", nil, UIParent)
    if not keys.SetPropagateKeyboardInput then return end
    keys:SetPropagateKeyboardInput(true)
    local Passes = keys.DoesPropagateKeyboardInput or keys.GetPropagateKeyboardInput
    if Passes and not Passes(keys) then return end
    keys:SetScript("OnKeyDown", Input)
end

addon:Listen("LOGIN", WatchKeys)
addon:On("PLAYER_REGEN_ENABLED", WatchKeys)

function Wuber:IsAFK()
    return Plain(UnitIsAFK("player")) == true
end

local function Idle()
    return GetTime() - (addon.db.wuber.mouseCounts and math.max(lastInput, lastMouse) or lastInput)
end

function Wuber:AFKAfter()
    return addon.db.wuber.afkAfter or AFK_AFTER
end

-- Seconds until the game marks you AFK, 0 when it is due.
function Wuber:UntilAFK()
    return math.max(0, self:AFKAfter() - Idle())
end

-- Whether Wuber leaves you listed while you're AFK: with its pause for that
-- turned off, or while someone of your crew with Wuber is in the group and not
-- AFK, who is marked as your own account or a Warlock who can summon.
local function ListedAFK()
    if Wuber.stand then return false end
    local options = Ask("Drive.opts")
    if type(options) == "table" and options.autoPause == false then return true end
    local drive = _G.Wuber.Drive
    if type(drive) ~= "table" or type(drive.units) ~= "table" or type(drive.peers) ~= "table" then return false end
    for key, unit in pairs(drive.units) do
        if key ~= Me() and drive.peers[key] and Ask("Drive.TrustKey", key) and Ask("Drive.Online", unit) ~= false
            and (Ask("Drive.BookOwn", key)
                or Ask("Drive.UnitClassKey", key) == "WARLOCK" and not Ask("Drive.CantSummon", key))
            and Plain(UnitIsAFK(unit)) == false then
            return true
        end
    end
    return false
end

-- Whether Wuber has you paused for being AFK.
function Wuber:PausedAFK()
    return self:IsAFK() and Ask("Drive.AutoPauseReason") == "away"
end

local function CheckAFK()
    local db, now, afk = addon.db.wuber, GetTime(), Wuber:IsAFK()
    local x, y = GetCursorPosition()
    if x ~= cursorX or y ~= cursorY then cursorX, cursorY, lastMouse = x, y, now end

    if afk and not wasAFK then
        local idle = now - lastInput
        if db.mouseCounts ~= false and now - lastMouse < 200 and idle >= 200 then
            db.mouseCounts = false
        end
        -- Less than this was typed: /afk.
        if Idle() >= 200 then db.afkAfter = math.min(db.afkAfter or 600, math.floor(Idle())) end
    elseif not afk and db.mouseCounts == nil and now - lastInput > Wuber:AFKAfter() + 30
        and lastMouse - lastInput > 60 then
        db.mouseCounts = true
    end
    wasAFK = afk

    local settings = Settings()
    local alerts = db.afkAlert and settings and settings.drive and not settings.paused
    local paused = Wuber:PausedAFK()
    if alerts and paused and wasListed then Alert("Paused by Wuber: you're AFK", AFK_SOUND) end
    wasListed = afk and ListedAFK()

    local left = Wuber:UntilAFK()
    if left > AFK_WARNING then
        warned = false
    elseif alerts and not warned and not afk and not ListedAFK() then
        warned = true
        Alert(("AFK in %d s"):format(math.floor(left)), AFK_SOUND)
    end
end

addon:Listen("LOGIN", function()
    local sinceUpdate, kept = 0, addon.db.wuber.traffic
    traffic = Reloaded(kept) and kept or { since = time(), drivers = {}, places = {} }
    addon.db.wuber.traffic = nil
    C_Timer.NewTicker(SLOT, Forget)
    C_Timer.NewTicker(1, function()
        if not Wuber:Available() then return end
        CheckAFK()
        TurnHour()
        CountHeard()
        sinceUpdate = sinceUpdate + 1
        if sinceUpdate >= UPDATE_EVERY then
            sinceUpdate = 0
            Wuber:Update()
        else
            addon:Fire("WUBER_TICK")
        end
    end)
end)
