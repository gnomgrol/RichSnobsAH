-- What you earned with summons: every paid ride and the time you advertised, kept
-- in db.summons.log and db.summons.hours. While Wuber is loaded, the rides and
-- hours it kept are taken over.

local _, addon = ...
local Summons = addon.Summons

local MOST = 20000           -- rides kept
local DAYS = 180             -- days the hours are kept
local HOUR, DAY = 3600, 86400
local ENOUGH = 600           -- seconds of advertising from which on gold an hour says something
local SETTLE = 10            -- seconds after login until Wuber has its log ready

local Income = {}
Summons.Income = Income

local rides                  -- the log read, the oldest first: { at, paid, price, place, name }
local version = 0            -- another number whenever something was added
local riders                 -- [their key] = when each of their rides was paid, the oldest first; asOf = its version

local function Settings() return addon.db.summons end

-- Commas are what a line is split by.
local function Line(ride)
    return ("%d,%d,%d,%s,%s"):format(ride.at, ride.paid, ride.price, (ride.place:gsub(",", "")), (ride.name:gsub(",", "")))
end

local function Read(line)
    local at, paid, price, place, name = line:match("^(%d+),(%d+),(%d+),([^,]*),(.*)$")
    return at and { at = tonumber(at), paid = tonumber(paid), price = tonumber(price), place = place, name = name }
end

local function Load()
    if rides then return end
    rides = {}
    for _, line in ipairs(Settings().log) do rides[#rides + 1] = Read(line) end
end

function Income:Rides()
    Load()
    return rides, version
end

-- How often a rider has paid, by any name of theirs, and when last. paid: the last
-- of these is the ride they are on and doesn't count.
function Income:Past(name, paid)
    Load()
    if not riders or riders.asOf ~= version then
        riders = { asOf = version, by = {} }
        for _, ride in ipairs(rides) do
            local key = Summons.Key(ride.name) or ""
            riders.by[key] = riders.by[key] or {}
            table.insert(riders.by[key], ride.at)
        end
    end
    local times = riders.by[Summons.Key(name)] or {}
    local count = #times - (paid and 1 or 0)
    return math.max(0, count), times[count]
end

local function Add(ride)
    Load()
    rides[#rides + 1] = ride
    table.insert(Settings().log, Line(ride))
    if #rides > MOST then
        table.remove(rides, 1)
        table.remove(Settings().log, 1)
    end
    version = version + 1
end

addon:Listen("SUMMONS_PAID", function(ride)
    Add({ at = time(), paid = ride.paid, price = ride.price, place = Summons:Place(), name = ride.name })
end)

-- One more second you advertised.
addon:Listen("SUMMONS_TICK", function()
    if not Summons:IsOpen() then return end
    local hours, hour = Settings().hours, math.floor(time() / HOUR)
    hours[hour] = (hours[hour] or 0) + 1
end)

-- The rides paid in the last 60 minutes: how many, their gold and the tips in it, copper.
function Income:LastHour()
    Load()
    local from, count, gold, tips = time() - HOUR, 0, 0, 0
    for i = #rides, 1, -1 do
        local ride = rides[i]
        if ride.at <= from then break end
        count, gold, tips = count + 1, gold + ride.paid, tips + math.max(0, ride.paid - ride.price)
    end
    return count, gold, tips
end

local function DayStart(at)
    local day = date("*t", at)
    return time({ year = day.year, month = day.month, day = day.day, hour = 0 })
end

-- The last days, today included, or everything without a number: { rides, gold,
-- tips, seconds, perHour, average, bars, places, last }. perHour is gold an hour
-- of advertising, nil while that was too short. bars are the hours of today or the
-- days, the oldest first: { at, rides, gold, seconds }; places by gold: { name,
-- rides, gold }.
function Income:Sum(days)
    Load()
    local now = time()
    local from = DayStart(now)
    -- Noon of an earlier day is never off by the hour the clocks change.
    if days and days > 1 then from = DayStart(from + DAY / 2 - (days - 1) * DAY) end
    if not days then from = 0 end
    local out = { rides = 0, gold = 0, tips = 0, seconds = 0, bars = {}, places = {} }
    local by, bars = {}, {}
    if days == 1 then
        for hour = 0, 23 do
            out.bars[hour + 1] = { at = from + hour * HOUR, rides = 0, gold = 0, seconds = 0 }
        end
    else
        local first = days or 30
        for i = first - 1, 0, -1 do
            local at = DayStart(DayStart(now) + DAY / 2 - i * DAY)
            out.bars[#out.bars + 1] = { at = at, rides = 0, gold = 0, seconds = 0 }
            bars[at] = out.bars[#out.bars]
        end
    end
    local function Bar(at)
        if days == 1 then return out.bars[tonumber(date("%H", at)) + 1] end
        return bars[DayStart(at)]
    end
    for i = #rides, 1, -1 do
        local ride = rides[i]
        if ride.at >= from then
            out.rides, out.gold = out.rides + 1, out.gold + ride.paid
            out.tips = out.tips + math.max(0, ride.paid - ride.price)
            local bar, place = Bar(ride.at), by[ride.place]
            if bar then bar.rides, bar.gold = bar.rides + 1, bar.gold + ride.paid end
            if not place then
                place = { name = ride.place, rides = 0, gold = 0 }
                by[ride.place], out.places[#out.places + 1] = place, place
            end
            place.rides, place.gold = place.rides + 1, place.gold + ride.paid
        end
    end
    for hour, seconds in pairs(Settings().hours) do
        local at = hour * HOUR
        if at >= from then
            out.seconds = out.seconds + seconds
            local bar = Bar(at)
            if bar then bar.seconds = bar.seconds + seconds end
        end
    end
    table.sort(out.places, function(a, b)
        if a.gold ~= b.gold then return a.gold > b.gold end
        return a.name < b.name
    end)
    out.average = out.rides > 0 and out.gold / out.rides or nil
    out.perHour = out.seconds >= ENOUGH and out.gold * HOUR / out.seconds or nil
    return out
end

-- Takes over what Wuber kept: rides as "when,copper,rider,place,t,price,1" and
-- [year, month, day and hour in a row] = the minutes you were open.
local function Import()
    local drive = type(WuberDB) == "table" and WuberDB.drive
    local log = type(drive) == "table" and drive.log
    if type(log) ~= "table" then return end
    Load()
    local known, new = {}, {}
    for _, ride in ipairs(rides) do known[ride.at .. ride.name:lower()] = true end
    for _, line in ipairs(type(log.rides) == "table" and log.rides or {}) do
        local at, paid, name, place, _, price = strsplit(",", tostring(line))
        at, paid = tonumber(at), tonumber(paid)
        if at and paid and name and place and not known[at .. name:lower()] then
            known[at .. name:lower()] = true
            new[#new + 1] = { at = at, paid = paid, price = tonumber(price) or paid, place = place, name = name }
        end
    end
    local settings = Settings()
    if #new > 0 then
        for _, ride in ipairs(new) do
            rides[#rides + 1] = ride
            settings.rides, settings.gold = settings.rides + 1, settings.gold + ride.paid
        end
        table.sort(rides, function(a, b) return a.at < b.at end)
        while #rides > MOST do table.remove(rides, 1) end
        wipe(settings.log)
        for i, ride in ipairs(rides) do settings.log[i] = Line(ride) end
        version = version + 1
    end
    for key, minutes in pairs(type(log.open) == "table" and log.open or {}) do
        local year, month, day, hour = tostring(key):match("^(%d%d%d%d)(%d%d)(%d%d)(%d%d)$")
        if year and tonumber(minutes) then
            local at = math.floor(time({ year = tonumber(year), month = tonumber(month), day = tonumber(day),
                hour = tonumber(hour) }) / HOUR)
            settings.hours[at] = math.max(settings.hours[at] or 0, tonumber(minutes) * 60)
        end
    end
end

addon:Listen("LOGIN", function()
    local oldest = math.floor(time() / HOUR) - DAYS * 24
    for hour in pairs(Settings().hours) do
        if hour < oldest then Settings().hours[hour] = nil end
    end
    if Summons:Blocked() then C_Timer.After(SETTLE, Import) end
end)
addon:On("PLAYER_LOGOUT", function()
    if Summons:Blocked() then Import() end
end)
