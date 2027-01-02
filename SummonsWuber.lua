-- Riders who use Wuber, and the drivers it shows you. Wuber was given up on
-- 31 December 2026 with version 4.2.0, so what its copies say to each other
-- stays as it is for as long as people keep them. None of its code is here.
--
-- Its messages are a letter, the number 1 and fields, with "~" between them,
-- under the game's prefix WUBER:
--
--   on its channels, where everybody hears them:
--     D  a driver's offer, see Offer below for the fields; said again whenever
--        it changes and every 5 minutes by Wuber, by you as often as you set
--     X  the driver stopped
--     Q  somebody asks who is there; field 8 is the question's number
--   whispered:
--     Q, D  the same between two
--     R  a rider wants a summon: number, place, price, tier, rides, version
--     A  yes: number, price, seconds until the invite
--     N  no: number, reason
--     P  number, place in line, seconds
--     S  number, how far the ride is
--     C  the rider calls it off: number
--     V  "nosummon", number: no summon arrived
--     L  number: they landed, see Landed below
--   both ways:
--     W  a rider wants to a place where no driver is: place, price, side,
--        minutes it lasts; price 0 calls it off
--
-- As a rider you send R and C yourself (Book), and hear A, N, P and S.
--
-- What the panel (Wuber.lua, WuberChannels.lua) reads of Wuber while that is
-- loaded it gets from here without it, see stand.
--
-- The channels are WuberRideA, WuberLiftA and so on, with H for the Horde. A
-- channel takes only so many players. Riders sit in the first two that let them
-- in, so being in more of them reaches more riders: you join all twelve, as far
-- as the game's 20 channels go. One that turned you away stays in the game's list
-- and takes a place until you log out, so each is tried once a login, those that
-- turned you away lately last. The others are kept until you log out as well,
-- also while you don't sell. A character that has sold before joins them by
-- itself after login, any other Warlock while the window is open.

local _, addon = ...
local Summons = addon.Summons
local Plain, Key, Person = Summons.Plain, Summons.Key, Summons.Person

local PREFIX = "WUBER"
local SPEAKS = "4.2.0"       -- the version whose messages these are
local WORDS = { "Ride", "Lift", "Road", "Trip", "Fare", "Route", "Wheel", "Lane", "Mile", "Path", "Hop", "Way" }
local MOST = 255             -- bytes of a message

local SETTLE = 10            -- seconds after login until the game's list of channels is right
local TRY_EVERY = 5          -- seconds between two tries to join a channel
local ANSWER = 4             -- seconds the game has to answer one
local SPARE = 1              -- of the game's 20 channels, left for you
local LATELY = 10800         -- seconds a channel that turned you away is tried after the others

local AGAIN = 300            -- seconds until the other drivers say theirs again
local GAP = 5                -- seconds between two offers on the same channel
local LOST = 10              -- seconds in which your own offer comes back; else it goes again, each time after twice as long
local CHANNEL_GAP = 2        -- seconds between two messages on any channel
local ECHO = 3               -- seconds after which an offer that hasn't come back is probably lost
local BURST, PER_SECOND = 8, 1 -- what the game lets one addon send; whispers don't count outside instances, and have
local WHISPERS = 3           -- a second of their own there, until the game refuses one
local SHARED = 600           -- seconds after that in which they count as well
local THROTTLED = 10         -- seconds without a message once the game refused one; for a single channel it took too much
                             -- on, twice as long each time, up to REST
local REST = 60
local TRIES = 3              -- how often a message that isn't an offer is tried while the game throttles it
local STALE = 15             -- seconds after which a rider has given up on your answer
local EMPTY = 4              -- free seats, as riders are told: always those of an empty group, and nobody in line
local SUMMON_TIME = 20       -- seconds a summon of yours takes, as riders are told; Wuber drops less
local MOST_SERVED = 99999    -- a higher count is no count to Wuber
local ASKED_AGAIN = 10       -- seconds in which a rider gets the same offer only once
local ASKED_LATELY = 330     -- seconds after a rider's question in which they hear of a change; they ask every 5 minutes at most
local TOLD_AGAIN = 10        -- seconds until the same rider hears of the next one
local NEW_RIDERS = 6         -- riders you answer in ANSWERS_IN seconds who ask a whole channel
local ANSWERS_IN = 60
local FEW = 3                -- drivers who answer such a question between them
local LOOK_AGAIN = 300       -- seconds until you ask a channel who is there once more
local GONE = 660             -- seconds without a word until riders forget a driver
local LOCKED = 2             -- seconds until a message goes again that the game took from no addon
local NOT_THERE = 10         -- seconds after a whisper in which the game may still say that nobody has that name
local UNREACHED = 600        -- seconds a rider your whispers didn't reach isn't answered on a channel
local BOOK_AGAIN = 8         -- seconds until you ask a driver once more who hasn't answered
local BOOK_LASTS = 20        -- seconds a driver has to answer
local BOOK_SILENT = 900      -- seconds without a word after which a booking is over

-- The kinds of server as one letter; drivers of another kind can't summon you.
local TYPES = { ["EU-PvE"] = "A", ["EU-PvP"] = "B", ["EU-RP"] = "C", ["EU-RPPvP"] = "D", ["EU-HC"] = "E",
    ["US-PvE"] = "F", ["US-PvP"] = "G", ["US-RP"] = "H", ["US-RPPvP"] = "I", ["US-HC"] = "J" }
local AGREE = 3              -- drivers of your server who have to name the same kind

local net = {}
-- Seconds until your offer is said again on a channel, a tenth more or less, to choose
-- from. Riders ask whom they heard themselves before all they only know from others,
-- but their Wuber drops whoever sends 40 messages a minute on all channels together.
net.PACES = { 30, 60, 120, 300 }
local side                   -- "A" or "H"
local warlock = false        -- whether you are one
local names = {}             -- [i] = the channel's name
local index = {}             -- [the name in lower case] = i
local said = {}              -- [i] = { at, what, wait, lost }: your last offer there, lost = the seconds it has to come back in
local heard = {}             -- [i] = { [driver key] = when they said they're open there }
local refused = {}           -- [i] = true: turned you away since you logged in
local try                    -- the channel being joined: { i, at }
local lastTry, loadedAt = -TRY_EVERY, 0
local outbox = {}            -- messages to go: { text, kind, to, about, rank, at }
local tokens, whispers, tokensAt = BURST, BURST, 0
local sharedTill = 0
local quietTill, lastOnChannel = 0, -CHANNEL_GAP
local answered = {}          -- [rider key] = { address, asked, at, what, stands, gone }: riders who asked you by whisper,
                             -- your last offer to them, and what they believe of you, see Stands
local whispered = {}         -- [their key] = when your last hidden whisper to them went out
local unreached = {}         -- [their key] = when the game said that they aren't there
local newRiders = {}         -- when you answered riders who asked a whole channel
local looked = {}            -- [i] = when you asked this channel who is there
local server                 -- your server's number
local kinds = {}             -- [driver key] = the kind they say your server is
local seen = {}              -- [i] = when your own offer last came back from there, since you opened
local echo                   -- { dest, state, at }: what it said, the last one from any channel
local rests = {}             -- [i] = { till, long }: the game took too much from you there
local posts = {}             -- [i] = { at, failed, why }: when an offer last went out there, and when and why one didn't
local counts = { sent = 0, looking = 0 } -- since you opened: offers sent, riders who asked who is there
local lookers = {}           -- [their key] = true; a rider's Wuber asks again and again
local minute                 -- the minute being recorded, see Record
local wishes = {}            -- [rider key] = { place, price, till }
local stand = { PREFIX = PREFIX, drivers = {}, Drive = {}, DriverList = {}, channels = {} }

--------------------------------------------------------------------------------
-- Where you stand, by Wuber's name for it: riders look for that one
--------------------------------------------------------------------------------

local NEAR = 0.08          -- how much of a zone's map counts as being at a spot
local TOWN = 250           -- yards around a flight master that count as the town

local CITIES = { [1458] = "Undercity", [1454] = "Orgrimmar", [1456] = "Thunder Bluff", [1453] = "Stormwind",
    [1455] = "Ironforge", [1457] = "Darnassus" }

-- By map: a name, then where it is, along and down in thousandths of the map. A
-- third number is for an entrance that counts for so many yards only.
local SPOTS = {
    [1413] = "Ratchet 627 370;Crossroads 517 300;Razorfen Kraul 420 900;Razorfen Downs 490 940;Wailing Caverns 460 360",
    [1416] = "City of Dalaran 88 596 250",
    [1417] = "Hammerfall 735 330",
    [1418] = "Kargath 40 470;Uldaman 440 120, 665 440 150, 352 110 150",
    [1420] = "Scarlet Monastery 825 330;Ruins of Lordaeron 632 675 40",
    [1421] = "Shadowfang Keep 450 680;City of Dalaran 694 457 250",
    [1422] = "Scholomance 690 730",
    [1423] = "Light's Hope Chapel 711 486;Stratholme 266 105, 416 165 250",
    [1424] = "Tarren Mill 620 200;Southshore 505 570",
    [1425] = "Revantusk Village 780 810",
    [1426] = "Gnomeregan 240 390",
    [1427] = "Thorium Point 380 270;Blackrock Mountain 348 853 160, 321 947 160, 268 726 80, 408 956 160",
    [1428] = "Blackrock Mountain 300 300, 294 383 250, 284 173 150, 223 76 150",
    [1434] = "Booty Bay 270 770;Grom'gol 325 290;Zul'Gurub 530 170;The Drowned City 216 277 150",
    [1435] = "Stonard 460 550;Sunken Temple 700 540",
    [1436] = "The Deadmines 419 728 200",
    [1437] = "Menethil Harbor 100 600;Excavation Site: Wetlands 507 611 200",
    [1439] = "Auberdine 370 440",
    [1440] = "Splintertree Post 735 610;Blackfathom Deeps 140 140",
    [1441] = "Freewind Post 455 505",
    [1442] = "Sun Rock Retreat 475 615",
    [1443] = "Shadowprey Village 255 715;Maraudon 290 620",
    [1444] = "Camp Mojache 745 430;Feathermoon Stronghold 310 430;Dire Maul 590 450, 648 301 250, 603 301 250, 626 249 250",
    [1445] = "Brackenwall Village 360 310;Theramore 665 490;Onyxia's Lair 520 760;Alcaz Prison 754 139 150",
    [1446] = "Gadgetzan 515 285;Zul'Farrak 390 200",
    [1447] = "Valormok 220 510;Blackmaw Hold 386 332 200, 350 235 200",
    [1449] = "Marshal's Refuge 435 80;The Shaper's Terrace 482 55 60",
    [1450] = "Nighthaven 520 400",
    [1451] = "Cenarion Hold 505 345;Ahn'Qiraj 290 920",
    [1452] = "Everlook 615 385;Barrow Deeps: Winterspring 498 472 200",
    [1453] = "Stormwind Stockade 508 670 25, 524 700 25",
    [1454] = "Ragefire Chasm 526 490 25",
    [1455] = "The Hall of Thanes 283 476 25",
    [1458] = "Ruins of Lordaeron 725 115 40",
    [2482] = "The Barrow Deeps 689 625 200;Hyjal Summit 898 327 200",
    [2521] = "Valanaar 622 726 250",
    [2548] = "Krol'dok Stronghold 375 382 150",
}

-- The flight masters by continent: yards north and west, and the side if not both.
local TOWNS = {
    [0] = [[
Sentinel Hill -10629 1037 A;Lakeshire -9429 -2231 A;Menethil Harbor -3792 -783 A;Thelsamar -5422 -2930 A;
The Sepulcher 479 1537 H;Darkshire -10515 -1262 A;Tarren Mill 0 -860 H;Southshore -711 -515 A;
Refuge Pointe -1240 -2515 A;Hammerfall -916 -3497 H;Booty Bay -14444 510, -14473 464;Grom'gol -12414 146 H;
Kargath -6634 -2180 H;Aerie Peak 284 -2003 A;Nethergarde Keep -11112 -3436 A;Stonard -10457 -3279 H;
Chillwind Camp 931 -1430 A;Light's Hope Chapel 2271 -5341, 2327 -5287;Flame Crest -7504 -2187 H;
Morgan's Vigil -8365 -2738 A;Thorium Point -6553 -1168, -6555 -1100;Revantusk Village -635 -4720 H;
Rog'mar -7924 -4783 H;Tidegear Coast -4376 865 A;Powderfuse Port -8157 -5725, -8180 -5616;Farholde Keep -9104 -4830 A]],
    [1] = [[
Crossroads -442 -2596 H;Auberdine 6341 558 A;Rut'theran Village 8644 841 A;Astranaar 2827 -289 A;
Sun Rock Retreat 967 1040 H;Freewind Post -5408 -2414 H;Thalanaar -4492 -776 A;Theramore -3825 -4517 A;
Stonetalon Peak 2681 1462 A;Nijel's Point 139 1326 A;Shadowprey Village -1768 3264 H;
Gadgetzan -7224 -3735, -7049 -3780;Feathermoon Stronghold -4374 3339 A;Camp Mojache -4420 199 H;Valormok 3662 -4390 H;
Bloodvenom Post 5068 -337 H;Nighthaven 7459 -2487, 7470 -2123;Everlook 6799 -4742, 6813 -4611;
Brackenwall Village -3147 -2842 H;Zoram'gar Outpost 3375 997 H;Splintertree Post 2302 -2525 H;
Talrendis Point 2722 -3881 A;Talonbranch Glade 6206 -1950 A;Cenarion Hold -6811 837, -6762 772;
Camp Taurajo -2381 -1883 H;Marshal's Refuge -6114 -1143;Ratchet -895 -3773;Summit of Eternity 5283 -3307;
Tainted Foothills 4394 -2836]],
}

-- The dungeons by the numbers the game has for their insides.
local DUNGEONS = [[
Shadowfang Keep 33;Stormwind Stockade 34;The Deadmines 36;Wailing Caverns 43;Razorfen Kraul 47;Blackfathom Deeps 48;
Uldaman 70;Gnomeregan 90;Sunken Temple 109;Razorfen Downs 129;Scarlet Monastery 189;Zul'Farrak 209;
Blackrock Mountain 229 230 409 469;Onyxia's Lair 249;Scholomance 289;Zul'Gurub 309;Stratholme 329;Maraudon 349;
Ragefire Chasm 389;Dire Maul 429;Ahn'Qiraj 509 531;City of Dalaran 2959;The Drowned City 2970;Blackmaw Hold 2974;
Hyjal Summit 2981;Alcaz Prison 2994;Excavation Site: Wetlands 2998;Ruins of Lordaeron 2999;The Shaper's Terrace 3001;
Krol'dok Stronghold 3039;The Barrow Deeps 3052;The Hall of Thanes 3065]]

-- What the game calls some of them.
local ALSO = [[
Stormwind City=Stormwind;Moonglade=Nighthaven;Theramore Isle=Theramore;Grom'gol Base Camp=Grom'gol;
Temple of Atal'Hakkar=Sunken Temple;Caverns of Time=Tanaris;Blackrock Depths=Blackrock Mountain;
Blackrock Spire=Blackrock Mountain;Molten Core=Blackrock Mountain;Blackwing Lair=Blackrock Mountain;
Ruins of Ahn'Qiraj=Ahn'Qiraj;Temple of Ahn'Qiraj=Ahn'Qiraj;Ahn'Qiraj Temple=Ahn'Qiraj]]

local ZONES, CONTINENTS = { 1411, 1458 }, { [1414] = true, [1415] = true } -- the first and the last map, and two between

-- What Wuber says at two entrances, which are right beside another place.
local BESIDES = { ["The Shaper's Terrace"] = "Marshal's Refuge", ["Ruins of Lordaeron"] = "Undercity" }

local spots, entrances, towns, dungeons, named = {}, {}, { [0] = {}, [1] = {} }, {}, {}
local unsaid = {}            -- [name] = true: a town for which Wuber says the zone
local mains = {}             -- [name] = { x, y, map or continent, entrance }: its first spot, on a map or in yards
local found, foundAt         -- where you stand, and when you did

local function Bare(name) return (name:lower():gsub("^the ", "")) end

for map, text in pairs(SPOTS) do
    spots[map], entrances[map] = {}, {}
    for name, points in text:gmatch("([^;%d]+) ([%d ,]+)") do
        for x, y, yards in points:gmatch("(%d+) (%d+) ?(%d*)") do
            local list = yards == "" and spots[map] or entrances[map]
            list[#list + 1] = { name = name, x = tonumber(x) / 1000, y = tonumber(y) / 1000,
                reach = tonumber(yards) or NEAR }
            if yards == "" then named[Bare(name)] = name end
            -- The one Wuber has for it: no entrance if there is another, else on the first map.
            local point, entrance = mains[name], yards ~= ""
            if not point or point.entrance and (not entrance or map < point.map) then
                mains[name] = { map = map, x = tonumber(x) / 1000, y = tonumber(y) / 1000, entrance = entrance }
            end
        end
    end
end
for continent, text in pairs(TOWNS) do
    for name, points in text:gmatch("%s*([^;%d%-]+) (%-?%d[^;]*)") do
        for x, y, side in points:gmatch("(%-?%d+) (%-?%d+) ?(%a*)") do
            local list = towns[continent]
            list[#list + 1] = { name = name, x = tonumber(x), y = tonumber(y), reach = TOWN,
                side = side ~= "" and side or nil }
            mains[name] = mains[name] or { continent = continent, x = tonumber(x), y = tonumber(y) }
        end
        if not named[Bare(name)] then named[Bare(name)], unsaid[name] = name, true end
    end
end
for name, numbers in DUNGEONS:gmatch("%s*([^;%d]+) ([%d ]+)") do
    for number in numbers:gmatch("%d+") do dungeons[tonumber(number)] = name end
end
for _, name in pairs(CITIES) do named[Bare(name)] = name end
for theirs, name in ALSO:gmatch("%s*([^;=]+)=([^;]+)") do named[Bare(theirs)] = name end

-- The nearest of these that reaches there; yours, when they have sides.
local function Nearest(list, x, y, yours)
    local best, least
    for _, spot in ipairs(list or {}) do
        local away = math.sqrt((spot.x - x) ^ 2 + (spot.y - y) ^ 2)
        if away <= spot.reach and (not least or away < least) and (not spot.side or spot.side == yours) then
            best, least = spot.name, away
        end
    end
    return best
end

-- A point of a map in the world: the continent, and the yards north and west.
local function World(map, x, y)
    local continent, at = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
    if at then return continent, at:GetXY() end
end

local function EntranceAt(map, x, y)
    local list = entrances[map]
    if not list or #list == 0 then return nil end
    local _, north, west = World(map, x, y)
    if not north then return nil end
    for _, spot in ipairs(list) do
        if not spot.world then
            _, spot.x, spot.y = World(map, spot.x, spot.y)
            spot.world = true
        end
    end
    return Nearest(list, north, west)
end

local function TownAt(map, x, y)
    local continent, north, west = World(map, x, y)
    return north and Nearest(towns[continent], north, west, UnitFactionGroup("player") == "Horde" and "H" or "A")
end

local function Find()
    local map, x, y = Summons:Position()
    local area, zone = Plain(GetSubZoneText()) or "", Plain(GetRealZoneText()) or ""
    local entrance = y and EntranceAt(map, x, y)
    -- Below these ruins is the city.
    if entrance == "Ruins of Lordaeron" and CITIES[map] and area ~= entrance and IsIndoors() then entrance = nil end
    return entrance or dungeons[Plain((select(8, GetInstanceInfo())))] or named[Bare(area)] or CITIES[map]
        or y and (Nearest(spots[map], x, y) or TownAt(map, x, y)) or named[Bare(zone)] or (zone ~= "" and zone or area)
end

-- Every driver in a list asks, so it is found once a frame.
function Summons:Here()
    if foundAt ~= GetTime() then found, foundAt = Find(), GetTime() end
    return found
end

-- The place a driver there means. At an entrance, and at a town older copies
-- don't know, Wuber only says the zone.
function Summons.Meant(place, map, x, y)
    place = named[Bare(place)] or place
    local info = map and C_Map.GetMapInfo(map)
    local zone = info and info.name
    if not zone then return place end
    zone = CITIES[map] or named[Bare(zone)] or zone
    if place == "Unknown" then place = Nearest(spots[map], x, y) or zone end
    local entrance = EntranceAt(map, x, y)
    if entrance and (place == zone or place == BESIDES[entrance]) then return entrance end
    local town = place == zone and TownAt(map, x, y)
    return town and unsaid[town] and town or place
end

local places                 -- [name in lower case] = { name, maps = { [map] = true }, zone = whether it is one }

local function Known(name)
    if not places then
        places = {}
        local function Add(place, map, zone)
            place = named[Bare(place)] or place
            local entry = places[Bare(place)] or { name = place, maps = {} }
            places[Bare(place)], entry.zone = entry, entry.zone or zone
            if map then entry.maps[map] = true end
        end
        local function AddMap(map)
            local info = C_Map.GetMapInfo(map)
            if info and info.name then Add(CITIES[map] or info.name, map, true) end
        end
        for map = ZONES[1], ZONES[2] do
            if not CONTINENTS[map] then AddMap(map) end
        end
        for map in pairs(SPOTS) do
            AddMap(map)
            for _, spot in ipairs(spots[map]) do Add(spot.name, map) end
            for _, spot in ipairs(entrances[map]) do Add(spot.name, map) end
        end
        for _, place in pairs(named) do Add(place) end
    end
    return places[Bare(named[Bare(name)] or name)]
end

-- What Wuber.lua measures your moves with, as riders' Wuber does: a zone counts
-- with all its land, a city or a spot as one point.
function stand.ExactPlace(name)
    local known = Known(name)
    if not known then return nil end
    local map = next(known.maps)
    return { name = known.name, point = mains[known.name], mapID = map,
        kind = not mains[known.name] and not CITIES[map] and "zone" or nil }
end

stand.WorldPos = World

function stand.PlaceWorld(place)
    local point = place.point
    if point and point.continent then return point.continent, point.x, point.y end
    if point then return World(point.map, point.x, point.y) end
    if place.mapID then return World(place.mapID, 0.5, 0.5) end
end

-- Whether whoever asks for a summon there wants to another place than yours: its
-- name then, nil for yours and for names unknown here. A zone and a spot in it are
-- the same, for it depends on their copy which of the two they see.
function Summons:Elsewhere(name)
    local there, mine = Known(name), Known(self:Place()) or Known(self:Here())
    if not there or not mine or there == mine then return nil end
    if BESIDES[there.name] == mine.name or BESIDES[mine.name] == there.name then return nil end
    for map in pairs(there.maps) do
        if mine.maps[map] and (there.zone or mine.zone) then return nil end
    end
    if Known(self:Here()) == mine and Known(Plain(GetRealZoneText()) or "") == there then return nil end
    return there.name
end

--------------------------------------------------------------------------------
-- Sending
--------------------------------------------------------------------------------

local function Clean(value)
    return (tostring(value == nil and "" or value):gsub("[~|%c]", ""))
end

local function Message(kind, ...)
    local parts = { kind, "1" }
    for i = 1, select("#", ...) do parts[#parts + 1] = Clean((select(i, ...))) end
    return table.concat(parts, "~"):sub(1, MOST)
end

local STOPPED = Message("X")

-- What goes first when more waits than the game lets through: your offers, one in a
-- while, then your riders, the channels, and last the answers to all who only look.
local OFFERS, RIDERS, CHANNELS, ANSWERS = 1, 2, 3, 4

-- about: a message still waiting with the same word is replaced by this one.
local function Send(text, kind, to, about, rank)
    local now = GetTime()
    for _, other in ipairs(outbox) do
        if about and other.about == about then
            other.text, other.at = text, now
            return
        end
    end
    rank = rank or kind == "CHANNEL" and CHANNELS or RIDERS
    local at = 1
    -- Of the answers the latest goes first: who asked just now still waits for it.
    while outbox[at] and (outbox[at].rank < rank or outbox[at].rank == rank and rank ~= ANSWERS) do at = at + 1 end
    table.insert(outbox, at, { text = text, kind = kind, to = to, about = about, rank = rank, at = now,
        offer = rank == OFFERS })
end

local function Whisper(address, about, ...)
    Send(Message(...), "WHISPER", address, about and about .. ":" .. (Key(address) or ""))
end

-- [i] = the number the game gave the channel, while you're in it.
local function Joined()
    local out, count = {}, 0
    local list = { GetChannelList() }
    local listed = {}
    for at = 1, #list, 3 do
        local name, off = Plain(list[at + 1]), Plain(list[at + 2])
        count = count + 1
        local i = type(name) == "string" and index[name:lower()]
        if i then
            listed[i] = true
            if not off then out[i] = Plain(list[at]) end
        end
    end
    return out, count, listed
end

-- What the game says to a message it doesn't take.
local REFUSALS = { [3] = "Throttled", [7] = "Not in channel", [8] = "Throttled", [11] = "Blocked by the game" }

local function Posted(message, now, refusal)
    if not message.offer then return end
    local post = posts[message.to] or {}
    posts[message.to] = post
    if refusal then post.failed, post.why = now, REFUSALS[refusal] or refusal and "Error " .. refusal or "Error" else post.at = now end
end

local function Flush(now)
    tokens = math.min(BURST, tokens + (now - tokensAt) * PER_SECOND)
    whispers = math.min(BURST, whispers + (now - tokensAt) * WHISPERS)
    tokensAt = now
    if now < quietTill then return end
    local joined
    local shared = now < sharedTill or IsInInstance()
    local i = 1
    while outbox[i] do
        local message = outbox[i]
        local free = message.kind == "WHISPER" and not shared
        local to, wait = message.to, (free and whispers or tokens) < 1
        if message.kind == "CHANNEL" then
            joined = joined or Joined()
            to = joined[message.to]
            local rest = rests[message.to]
            wait = to ~= nil and (wait or now - lastOnChannel < CHANNEL_GAP or rest ~= nil and now < rest.till)
        end
        if message.rank == ANSWERS and now - message.at > STALE then
            table.remove(outbox, i)
            if minute then minute.dropped = minute.dropped + 1 end
        elseif wait then
            i = i + 1
        else
            table.remove(outbox, i)
            if to then
                local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, message.text, message.kind, tostring(to))
                result = ok and Plain(result)
                local refusal = (result == false or type(result) == "number" and result ~= 0) and result
                if refusal and minute then minute.refused = tostring(refusal) end
                Posted(message, now, refusal)
                if result == 8 and message.kind == "CHANNEL" then
                    -- Only this channel: the others and the whispers go on.
                    local rest = rests[message.to]
                    local long = rest and math.min(rest.long * 2, REST) or THROTTLED
                    rests[message.to] = { till = now + long, long = long }
                    message.tries = (message.tries or 0) + 1
                    if message.offer then
                        if said[message.to] then said[message.to].at = -math.huge end
                    elseif message.tries < TRIES then
                        table.insert(outbox, i, message)
                    end
                    return
                end
                if result == 3 or result == 8 or result == 11 then
                    -- Too many at once, or none in this fight: it goes again later.
                    if result ~= 11 then message.tries = (message.tries or 0) + 1 end
                    if message.offer or (message.tries or 0) < TRIES then table.insert(outbox, i, message) end
                    if free and result ~= 11 then sharedTill = now + SHARED end
                    quietTill = now + (result == 11 and LOCKED or THROTTLED)
                    return
                end
                if free then whispers = whispers - 1 else tokens = tokens - 1 end
                if message.kind == "WHISPER" then whispered[Key(to) or ""] = now end
                if message.kind == "CHANNEL" then
                    lastOnChannel = now
                    if message.offer and said[message.to] then said[message.to].at = now end
                    if not refusal then
                        rests[message.to] = nil
                        if message.about then counts.sent = counts.sent + 1 end
                        if minute and message.offer then minute.sent = minute.sent + 1 end
                    end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Your offer
--------------------------------------------------------------------------------

-- The kind of your server as a letter, once Wuber told it or enough drivers of
-- the same server did.
local function Kind()
    local known = server and addon.db.summons.kinds[server]
    if known then return known end
    local count, pick = {}, nil
    for _, kind in pairs(kinds) do
        count[kind] = (count[kind] or 0) + 1
        if not pick or count[kind] > count[pick] then pick = kind end
    end
    if not pick or count[pick] < AGREE then return nil end
    for kind, much in pairs(count) do
        if kind ~= pick and much * 2 >= count[pick] then return nil end
    end
    return pick
end

-- The first of its channels you're in: riders take it for your own one.
local function Home()
    local joined = Joined()
    for i = 1, #WORDS do
        if joined[i] then return i end
    end
end

-- Your summons, counted as Wuber does: one when the rider's own Wuber says that
-- they landed by it, each rider once a day. Before the first, the rides that paid.
local function Served()
    local all, guid = addon.db.summons.served, UnitGUID("player")
    if not all[guid] then all[guid] = { count = next(all) and 0 or addon.db.summons.rides, seen = {} } end
    return all[guid]
end

function net:Served() return Served().count end
function net:SetServed(count) Served().count = math.max(0, math.min(MOST_SERVED, math.floor(count))) end

local function Landed(key, id)
    local ride, served = Summons:Ride(key), Served()
    if not ride or not ride.id or ride.id ~= id or not ride.tried or ride.walked then return end
    local today = tonumber(date("%Y%m%d", GetServerTime()))
    for rider, day in pairs(served.seen) do
        if day ~= today then served.seen[rider] = nil end
    end
    if served.seen[key] then return end
    served.seen[key] = today
    net:SetServed(served.count + 1)
end

-- The fields: 1 place, 2 to 4 where on the map, 5 price, 6 what, 7 state,
-- 8 how many clickers, 9 free seats, 10 side, 11 version, 13 riders in line,
-- 14 whether you hear others, 15 realm, 16 whether you may be passed on, 21 how
-- long a summon takes, 22 your summons, 27 your own channel, 29 and 32 the kind of server, alone and with its
-- number. Second: what makes it another offer.
-- Words riders' Wuber shows no name with. They see your character's name then.
local BLOCKED = {}
for word in ("gold g0ld wts wtb www http https com net org cheap cheapest sell selling seller buy buying discount "
    .. "boost boosting usd eur dot paypal powerlevel powerleveling"):gmatch("%S+") do BLOCKED[word] = true end
local NAME_LETTERS, NAME_BYTES = 24, 32 -- what they show of it

local function BlockedIn(text)
    local low, alone = text:lower(), 0
    local piece = low:match("www") or low:match("http") or low:match("%d%d%d%d+")
    if piece then return piece end
    for word in low:gmatch("[^%s'%-]+") do
        if BLOCKED[word] or #word > 3 and BLOCKED[word:match("^(.*)s$") or ""] then return word end
        if #word == 1 then alone = alone + 1 end
    end
    -- "g o l d"
    if alone > 1 or BLOCKED[(low:gsub("[%s'%-]", ""))] then return text end
end

-- The name riders see instead of your character's, "" for none.
function net:Name() return addon.db.summons.name or "" end

-- Returns what is blocked in it, and keeps the old one then.
function net:SetName(text)
    local out, count = "", 0
    text = strtrim((text:gsub("[^%w '%-\128-\255]", ""):gsub("%s+", " ")))
    for letter in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if count == NAME_LETTERS or #out + #letter > NAME_BYTES then break end
        out, count = out .. letter, count + 1
    end
    out = strtrim(out)
    local blocked = BlockedIn(out)
    if not blocked then addon.db.summons.name = out end
    return blocked
end

local function Offer(price)
    local place = Summons:Place()
    local map, x, y = Summons:Position()
    local kind, state = Kind(), Summons:IsBusy() and "busy" or "open"
    local text = Message("D", place, map, x and math.floor(x * 1000 + 0.5), y and math.floor(y * 1000 + 0.5), price,
        net:Name(), state, 3, EMPTY, side, SPEAKS, "", 0, "1", (Plain(GetRealmName()) or ""):gsub("[^%w ]", ""), "1",
        "", "", "", "", SUMMON_TIME, net:Served() > 0 and net:Served() or "", "", "", "", "", Home(),
        "", kind, "", "", kind and kind .. server)
    return text, table.concat({ place, price, state, net:Name() }, "~")
end

function net:Pace() return addon.db.summons.pace end

function net:SetPace(seconds)
    addon.db.summons.pace = seconds
    for _, last in pairs(said) do last.wait = math.min(last.wait, seconds) end
end

local function Spread() return net:Pace() * (0.9 + math.random() * 0.2) end

-- Seconds since your offer came back from a channel until it no longer counts as live there.
local function Fades() return net:Pace() * 2 + 60 end

-- Says your offer where it is due: new, lost on the way, or long ago. Questions to
-- the other drivers wait for it.
local function Advertise(now)
    if now - lastOnChannel < CHANNEL_GAP then return end
    for _, message in ipairs(outbox) do
        if message.offer then return end
    end
    local due, oldest, text, what
    local function Unheard(i) return said[i] ~= nil and (seen[i] or 0) < said[i].at end
    for i in pairs((Joined())) do
        local last, rest = said[i], rests[i]
        local since = last and now - last.at or math.huge
        local there, offer = Offer((Summons:PriceOn(WORDS[i])))
        if (not rest or now >= rest.till) and since >= GAP and (not last or last.what ~= offer or since >= last.wait
            or since >= last.lost and Unheard(i)) and (not oldest or since > oldest
            or since == oldest and i < due) then
            due, oldest, text, what = i, since, there, offer
        end
    end
    if due then
        if Unheard(due) and posts[due] and posts[due].at == said[due].at then posts[due].failed, posts[due].why = said[due].at, "Not delivered" end
        said[due] = { at = now, what = what, wait = Spread(), lost = Unheard(due) and math.min(said[due].lost * 2, net:Pace()) or LOST }
        Send(text, "CHANNEL", due, "D" .. due, OFFERS)
    end
end

-- When your last offer went out on a channel and when the next one is due; nil for
-- one without any.
local function Next(i)
    local last, rest, now = said[i], rests[i], GetTime()
    if not last or not Summons:IsOpen() then return nil end
    local from, till = last.at, last.at + last.wait
    if (seen[i] or 0) < from and now - from > ECHO then till = math.min(till, from + last.lost) end
    if rest and now < rest.till and rest.till > till then from, till = math.max(from, rest.till - rest.long), rest.till end
    if from == -math.huge then return now, now end
    return from, till
end

-- What of your offer gets through: the channels you're in, live = those your
-- offer came back from lately, sent, looking, seen = when the last one came back,
-- next = seconds until the next one goes out.
function net:Live()
    local now, out = GetTime(), { joined = 0, live = 0, sent = counts.sent, looking = counts.looking }
    for i in pairs((Joined())) do
        out.joined = out.joined + 1
        local at, last = seen[i], said[i]
        if at and now - at < Fades() then
            out.live, out.seen = out.live + 1, math.max(out.seen or 0, at)
        end
        local wait = last and math.max(0, last.wait - (now - last.at)) or 0
        out.next = math.min(out.next or wait, wait)
    end
    return out
end

-- Riders waiting for a driver: [place in lower case] = { place, count, price },
-- price being the most one of them pays.
function net:Wishes()
    local out, now = {}, GetTime()
    for key, wish in pairs(wishes) do
        if now > wish.till then
            wishes[key] = nil
        else
            local at = wish.place:lower()
            local place = out[at] or { place = wish.place, count = 0, price = 0 }
            out[at], place.count, place.price = place, place.count + 1, math.max(place.price, wish.price)
        end
    end
    return out
end

-- What a rider has to know of you to ask for the right thing.
local function Stands(key) return Summons:IsOpen() and Summons:Place() .. "~" .. Summons:PriceTold(key) or "closed" end

-- D, or X while you don't sell.
local function TellRider(key, rider, now)
    local text, what
    if Summons:IsOpen() then text, what = Offer(Summons:PriceTold(key)) end
    rider.at, rider.what, rider.stands = now, what, Stands(key)
    Send(text or STOPPED, "WHISPER", rider.address, "D:" .. key, ANSWERS)
end

local function Answer(address)
    local key, now = Key(address), GetTime()
    if not key or not Summons:IsOpen() or Summons:IsIgnored(key) then return end
    local last = answered[key]
    if last and last.what == select(2, Offer(Summons:PriceTold(key))) and now - last.at < ASKED_AGAIN then
        last.asked = now
        return
    end
    answered[key] = { address = address, asked = now }
    TellRider(key, answered[key], now)
end

-- A rider who is on none of your channels only knows what you whispered them. They
-- hear of another place or price and that you stopped, one a second and only when
-- nothing else waits; before, they came for the old place for minutes.
local function TellChange(now)
    if outbox[1] then return end
    local next
    for key, rider in pairs(answered) do
        local stands = Stands(key)
        if now - rider.asked > ASKED_LATELY then
            answered[key] = nil
        elseif rider.stands ~= stands and not rider.gone and not Summons:Ride(key)
            and (stands == "closed" or now - rider.at >= TOLD_AGAIN)
            and (not next or rider.asked > answered[next].asked) then
            next = key
        end
    end
    if next then TellRider(next, answered[next], now) end
end

-- A rider asks everybody on a channel. Three drivers are enough for them, so
-- with more on it chance decides who answers.
local function AskedByAll(address, i)
    local now, others = GetTime(), 0
    local missed = unreached[Key(address) or ""]
    if missed and now - missed < UNREACHED then return end
    while newRiders[1] and now - newRiders[1] >= ANSWERS_IN do table.remove(newRiders, 1) end
    if #newRiders >= NEW_RIDERS then return end
    for _, at in pairs(heard[i] or {}) do
        if now - at < AGAIN * 2 then others = others + 1 end
    end
    if others >= FEW and math.random() > FEW / (others + 1) then return end
    newRiders[#newRiders + 1] = now
    Answer(address)
end

-- Riders on other kinds of servers ask on the same channels, but no whisper gets
-- to them, nor to who just logged out. The game says so in the chat each time,
-- which is of no use to you when the whisper was a hidden one. Returns who it is
-- about then.
local NOBODY = type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" and "^"
    .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"

local function Missed(text)
    text = Plain(text)
    local key = NOBODY and type(text) == "string" and Key(text:match(NOBODY))
    local at = key and whispered[key]
    return at and GetTime() - at < NOT_THERE and key or nil
end

addon:On("CHAT_MSG_SYSTEM", function(text)
    local key = Missed(text)
    if key then unreached[key] = GetTime() end
end)

--------------------------------------------------------------------------------
-- The channels
--------------------------------------------------------------------------------

local function JoinNext(now)
    if try and now - try.at > ANSWER then
        refused[try.i] = not Joined()[try.i] or nil
        try = nil
    end
    if try or now - lastTry < TRY_EVERY or now - loadedAt < SETTLE or InCombatLockdown() then return end
    local _, count, listed = Joined()
    if count == 0 or count >= 20 - SPARE then return end
    local lately, pick = addon.db.wuber.refused, nil
    for i = 1, #WORDS do
        if not listed[i] and not refused[i] then
            if time() - (lately[names[i]:lower()] or 0) > LATELY then
                pick = i
                break
            end
            pick = pick or i
        end
    end
    if not pick then return end
    try, lastTry = { i = pick, at = now }, now
    JoinTemporaryChannel(names[pick])
    local name = names[pick]
    C_Timer.After(1, function()
        if ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, DEFAULT_CHAT_FRAME, name) end
    end)
end

addon:On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, text, _, _, _, _, base)
    local name = Plain(base)
    if type(name) ~= "string" or name == "" then name = (Plain(text) or ""):gsub("^%d+%.%s*", "") end
    local i = index[name:lower()]
    if not i then return end
    kind = Plain(kind)
    if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
        refused[i], addon.db.wuber.refused[name:lower()] = nil, nil
    elseif kind == "NOT_ALLOWED_IN_CHANNEL" or kind == "BANNED" or kind == "WRONG_PASSWORD" then
        refused[i], addon.db.wuber.refused[name:lower()] = true, time()
    elseif kind ~= "YOU_LEFT" then
        return
    end
    if try and try.i == i then try = nil end
    said[i] = nil
    addon:Fire("SUMMONS")
end)

-- Your place in its channels: how many you're in, how many turned you away.
function net:Channels()
    local count, full = 0, 0
    local joined, _, listed = Joined()
    for i = 1, #WORDS do
        if joined[i] then count = count + 1 elseif listed[i] or refused[i] then full = full + 1 end
    end
    return count, full
end

--------------------------------------------------------------------------------
-- Hearing
--------------------------------------------------------------------------------

local STATES = { open = true, busy = true, paused = true }

local function Whole(text) return tonumber(((text or ""):match("^%d%d?%d?%d?%d?$"))) end

-- A driver may ask different prices on different channels, and the lowest counts.
-- Returns it, and what they said where: [a channel's word] = { price, at }.
local ONE_PRICE = 180

local function PricesOf(before, price, i)
    local on, now = {}, GetTime()
    for word, said in pairs(before and before.on or {}) do
        if now - said.at < ONE_PRICE then on[word] = said end
    end
    if i then on[WORDS[i]] = { price = price, at = now } end
    for _, said in pairs(on) do price = math.min(price, said.price) end
    return price, on
end

local function HeardOffer(address, key, fields, i)
    local price, hour = tonumber(fields[5]) or 0, fields[33] == "1"
    local kind, number = (fields[32] or ""):match("^(%u)(%d+)$")
    local here = number and tonumber(number) == server
    if here then kinds[key] = kind end
    local mine, theirs = Kind(), fields[29] or ""
    if mine and theirs ~= "" and theirs ~= mine and not here then return end
    if (fields[10] == "A" or fields[10] == "H") and fields[10] ~= side
        or price < (hour and 1 or Summons.LOWEST) or (fields[1] or "") == "" then
        return
    end
    local state = STATES[fields[7]] and fields[7] or "paused"
    if i then
        heard[i] = heard[i] or {}
        heard[i][key] = state == "open" and GetTime() or nil
    end
    local map, x, y = Whole(fields[2]), (Whole(fields[3]) or 0) / 1000, (Whole(fields[4]) or 0) / 1000
    local name, place, before = Person(address), Summons.Meant(fields[1], map, x, y), stand.drivers[key]
    local queue, ahead = tonumber(fields[13]) or 0, tonumber(fields[28]) or 0
    local on
    price, on = PricesOf(before, price, i)
    stand.drivers[key] = { key = key, name = name, addr = address, dest = place, map = map, x = x, y = y, price = price, on = on,
        state = state, queue = queue, ahead = ahead, seats = tonumber(fields[9]), wuberHour = hour, heard = GetTime(),
        avgSummon = tonumber(fields[21]), rank = tonumber(fields[22]), speaksOn = tonumber(fields[27]),
        ver = fields[11] ~= "" and fields[11] or nil,
        prices = addon.Wuber.Remember(before and before.prices, { price = price, dest = place, wuberHour = hour }) }
    Summons:Driver(net, { key = key, name = name, address = address, place = place, said = fields[1],
        price = price, state = state, map = map, x = x, y = y, riders = queue + ahead, channel = WORDS[tonumber(fields[27]) or i or 0] })
end

-- A rider waits for a driver to a place. One at yours hears your offer.
local function HeardWish(address, key, fields)
    local place, price = fields[1] or "", tonumber(fields[2]) or 0
    if place == "" or fields[3] ~= side then return end
    if price <= 0 then
        wishes[key] = nil
        return
    end
    local minutes = math.max(1, math.min(30, tonumber(fields[4]) or 1))
    wishes[key] = { place = place, price = price, till = GetTime() + minutes * 60 }
    if Summons:IsHere(place) then Answer(address) end
end

local NO = { busy = "Busy", full = "Full", closed = "Closed", price = "Price changed", hold = "Try again soon",
    group = "Requires no group" }
local STEPS = { invited = "invited", summoning = "casting", portal = "portal", waiting = "portal", arrived = "here" }

-- What the driver you booked says.
local function HeardBooking(kind, fields, address)
    local port = Summons:Port()
    if kind == "A" then
        local price = tonumber(fields[2]) or port.price
        if price > port.price then
            Whisper(address, nil, "C", port.id)
            return Summons:PortNews("over", "Now " .. addon.PlainMoney(price))
        end
        port.price = price
        if port.state == "asked" or port.state == "queued" then Summons:PortNews("taken") end
    elseif kind == "N" then
        if port.state == "asked" or port.state == "taken" or port.state == "queued" or port.state == "invited" then
            Summons:PortNews("over", NO[fields[2]] or "Declined")
        end
    elseif kind == "P" then
        Summons:PortNews("queued", "#" .. (tonumber(fields[2]) or 1))
    elseif fields[2] == "paid" or fields[2] == "done" then
        Summons:PortNews("over", "Done")
    elseif fields[2] == "failed" then
        Summons:PortNews("invited", "Summon failed")
    elseif STEPS[fields[2]] then
        Summons:PortNews(STEPS[fields[2]])
    end
end

local function Heard(kind, fields, address, key, i)
    if kind == "D" then
        HeardOffer(address, key, fields, i)
    elseif kind == "X" then
        for _, there in pairs(heard) do there[key] = nil end
        stand.drivers[key] = nil
        Summons:DriverGone(key)
    elseif kind == "Q" then
        if i then
            -- Drivers ask as well, but they hear you on the channel.
            if not heard[i] or not heard[i][key] then
                if Summons:IsOpen() and not lookers[key] then
                    lookers[key], counts.looking = true, counts.looking + 1
                    Summons:Note("Rider looking")
                end
                AskedByAll(address, i)
            end
        else
            Answer(address)
        end
    elseif kind == "W" then
        HeardWish(address, key, fields)
    elseif i then
        return
    elseif kind == "A" or kind == "N" or kind == "P" or kind == "S" then
        local port = Summons:Port()
        if port and not port.over and port.key == key and port.id == fields[1] then HeardBooking(kind, fields, address) end
    elseif kind == "R" then
        if not (fields[1] or ""):match("^%a%a%a%a%a%a$") then return end
        -- "g": they sit in another group and ask again once they left it.
        local grouped = fields[9] == "g"
        if grouped and not Summons:Ride(key) then return end
        Summons:Request(net, { key = key, name = Person(address), address = address, id = fields[1], place = fields[2],
            price = tonumber(fields[3]), sure = true, grouped = grouped })
    elseif kind == "C" then
        Summons:Cancelled(net, key, fields[1], fields[2] == "n" and "declined" or fields[2] == "t" and "late" or nil)
    elseif kind == "V" and fields[1] == "nosummon" then
        Summons:NoSummon(key)
    elseif kind == "L" then
        Landed(key, fields[1])
    end
end

addon:On("CHAT_MSG_ADDON", function(prefix, text, way, sender, _, _, _, channel)
    if Plain(prefix) ~= PREFIX or not side or Summons:Blocked() then return end
    text, way, sender = Plain(text), Plain(way), Plain(sender)
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    local key = Key(sender)
    if not key then return end
    local i
    if way == "CHANNEL" then
        channel = Plain(channel)
        i = type(channel) == "string" and index[channel:lower()]
        if not i then return end
    elseif way ~= "WHISPER" then
        return
    end
    if key == Key(Summons.NameOf("player")) then
        -- What you say on a channel comes back to you, which proves that it got there.
        if i and Summons:IsOpen() and text:sub(1, 4) == "D~1~" then
            -- Each one's would fill the page.
            if GetTime() - (seen[i] or -math.huge) >= Fades() then Summons:Note("Offer live on", nil, WORDS[i]) end
            seen[i] = GetTime()
            local _, _, place, map, x, y, _, _, state = strsplit("~", text)
            map, x, y = tonumber(map), tonumber(x), tonumber(y)
            if map and x and y then place = Summons.Meant(place, map, x / 1000, y / 1000) end
            echo = { dest = place, state = state, at = seen[i] }
            if minute then minute.back = minute.back + 1 end
        end
        return
    end
    if way == "WHISPER" then unreached[key] = nil end
    local fields = { strsplit("~", text) }
    local kind, version = fields[1], tonumber(fields[2])
    if version ~= 1 then return end
    table.remove(fields, 1)
    table.remove(fields, 1)
    local what = kind == "R" and "requests" or kind == "Q" and (i and "looking" or "asked")
    if minute and what then minute[what] = minute[what] + 1 end
    Heard(kind, fields, sender, key, i)
end)

--------------------------------------------------------------------------------
-- What came of each minute you advertised, to see why riders stay away
--------------------------------------------------------------------------------

local MINUTES = 1440         -- of them are kept

local function Write(line)
    local record = addon.db.summons.record
    record[#record + 1] = line
    while #record > MINUTES do table.remove(record, 1) end
end

-- One line a minute: when, the seconds you were AFK, busy or not, channels live and
-- joined, offers sent and come back, requests, riders who asked you and who asked a
-- whole channel, drivers open here, your price, what the game last said to a
-- message it didn't take, and answers that came too late to be sent.
local function Record()
    if not Summons:IsOpen() then
        minute = nil
        return
    end
    minute = minute or { seconds = 0, afk = 0, sent = 0, back = 0, requests = 0, asked = 0, looking = 0, refused = "", dropped = 0 }
    minute.seconds = minute.seconds + 1
    if addon.Wuber:IsAFK() then minute.afk = minute.afk + 1 end
    if minute.seconds < 60 then return end
    local live, here = net:Live(), 0
    for _, row in ipairs(addon.Wuber.rows or {}) do
        if not row.mine and row.state == "open" then here = here + 1 end
    end
    Write(table.concat({ time(), minute.afk, Summons:IsBusy() and "busy" or "open", live.live, live.joined, minute.sent,
        minute.back, minute.requests, minute.asked, minute.looking, here, addon.db.summons.price, minute.refused,
        minute.dropped }, ","))
    minute = nil
end

--------------------------------------------------------------------------------
-- What Summons.lua calls
--------------------------------------------------------------------------------

-- Asks who is there, on each channel once in a while; the answers come by
-- whisper. While you look at the drivers without selling, two channels do.
function net:Look()
    local now = GetTime()
    for i in pairs((Joined())) do
        if now - (looked[i] or -LOOK_AGAIN) >= LOOK_AGAIN then
            looked[i] = now
            Send(Message("Q", "", "", "", "", "", "", SPEAKS, ("%04x"):format(math.random(0, 65535))), "CHANNEL", i, "Q" .. i)
        end
    end
end

function net:Open()
    addon.db.summons.sells[UnitGUID("player")] = true
    -- Where nobody heard yet that you stopped, the offer says enough.
    for i = #outbox, 1, -1 do
        if outbox[i].text == STOPPED then table.remove(outbox, i) end
    end
    wipe(said)
    wipe(seen)
    counts.sent, counts.looking, lookers = 0, 0, {}
end

function net:Close()
    for i = #outbox, 1, -1 do
        if outbox[i].kind == "CHANNEL" then table.remove(outbox, i) end
    end
    for i in pairs((Joined())) do
        if said[i] then Send(STOPPED, "CHANNEL", i) end
    end
    wipe(said)
    wipe(seen)
end

-- You as a rider. The number is six letters, the tier and rides those of one who
-- hasn't used Wuber.
function net:Book(port)
    port.id = ""
    for _ = 1, 6 do port.id = port.id .. string.char(math.random(97, 122)) end
    port.askedAt = GetTime()
    Whisper(port.address, nil, "R", port.id, port.said, port.price, 0, 0, SPEAKS)
end

function net:Unbook(port) Whisper(port.address, nil, "C", port.id) end

local function LookAtBooking(now)
    local port = Summons:Port()
    if not port or port.over or port.net ~= net then return end
    local age = now - port.at
    if port.state == "asked" and age > BOOK_LASTS then
        Whisper(port.address, nil, "C", port.id)
        Summons:PortNews("over", "No answer")
    elseif port.state == "asked" and not port.again and age > BOOK_AGAIN then
        port.again = true
        Whisper(port.address, nil, "R", port.id, port.said, port.price, 0, 0, SPEAKS)
    elseif age > BOOK_SILENT then
        Summons:PortNews("over", "No answer")
    end
end

function net:Accept(ride, seconds)
    if ride.id then Whisper(ride.address, "A", "A", ride.id, ride.price, seconds) end
end

-- To whoever hears "closed" you were open, or at another place, so how it is goes
-- with it.
function net:Refuse(ride, reason)
    if not ride.id then return end
    Whisper(ride.address, "N", "N", ride.id, reason)
    if reason == "closed" then
        local now = GetTime()
        answered[ride.key] = { address = ride.address, asked = now, at = now - TOLD_AGAIN }
    end
end

function net:Queue(ride, position)
    if ride.id then Whisper(ride.address, "P", "P", ride.id, position, position * 60) end
end

function net:Stage(ride, stage)
    if ride.id then Whisper(ride.address, "S", "S", ride.id, stage) end
end

function net:Tick(now)
    if not side or Summons:Blocked() then return end
    if addon.db.summons.sells[UnitGUID("player")] or Summons.looking and (warlock or self:Channels() < 2) then
        JoinNext(now)
    end
    if Summons.looking then self:Look() end
    if Summons:IsOpen() then Advertise(now) end
    LookAtBooking(now)
    TellChange(now)
    Flush(now)
    Record()
    for key, at in pairs(whispered) do
        if now - at > NOT_THERE then whispered[key] = nil end
    end
    for key, at in pairs(unreached) do
        if now - at > UNREACHED then unreached[key] = nil end
    end
end

--------------------------------------------------------------------------------
-- What the panel reads, by Wuber's names
--------------------------------------------------------------------------------

stand.Key = Key

function stand.Settings()
    local settings = addon.db.summons
    return { drive = Summons:IsOpen(), price = settings.price, dest = settings.place }
end

function stand.DestHere() return Summons:Here() end

-- What riders heard of you last.
function stand.Mod(name)
    if name == "Net.Beacons" then return { LastSaid = function() return echo end } end
end

-- One spelling for a place; the rides counted so far are kept under it.
function stand.NormPlace(name)
    return strtrim((name:lower():gsub("['`\226\128\153]", ""):gsub("%W+", " ")))
end

function stand.StandsHere(driver) return Summons:IsHere(driver.dest, driver.map, driver.x, driver.y) end

function stand.DriversSorted()
    local out, now = {}, GetTime()
    for key, driver in pairs(stand.drivers) do
        if now - driver.heard > GONE then
            stand.drivers[key] = nil
        else
            -- Riders sort a driver who went down at the old price for a while.
            driver.orderPrice = not driver.wuberHour and driver.prices and addon.Wuber.SortedAt(driver.prices) or nil
            out[#out + 1] = driver
        end
    end
    return out
end

-- Your offer as riders hear it.
function stand.Drive.NetBeacon()
    if not Summons:IsOpen() or net:Channels() == 0 then return nil end
    return { dest = Summons:Place(), price = addon.db.summons.price, state = Summons:IsBusy() and "busy" or "open",
        queue = 0, ahead = 0 }
end

function stand.Drive.RankCount() return net:Served() end
function stand.Drive.IsCrewKey(key) return Summons:IsHelper(key) end
function stand.Drive.Find(name) return Summons:Ride(Key(name)) end

function stand.Drive.Roster()
    local out = {}
    for _, ride in ipairs(Summons:Rides()) do
        if ride.inGroup then out[#out + 1] = { key = ride.key, name = ride.name, class = Summons:ClassOf(ride.key) } end
    end
    return out
end

function stand.DriverList.PlaceSummary()
    local out, by = {}, {}
    local function Add(name, state)
        local key = stand.NormPlace(name)
        local place = by[key]
        if not place then
            place = { place = name, drivers = 0, open = 0, busy = 0, waiting = 0, bountyRiders = 0, prices = {} }
            by[key], out[#out + 1] = place, place
        end
        place.drivers = place.drivers + 1
        if state ~= "paused" then place[state] = place[state] + 1 end
        return place
    end
    for _, driver in ipairs(stand.DriversSorted()) do
        local place = Add(driver.dest, driver.state)
        place.waiting = place.waiting + driver.queue + driver.ahead
        if driver.state ~= "paused" and not driver.wuberHour then place.prices[#place.prices + 1] = driver.price end
    end
    local mine = stand.Drive.NetBeacon()
    if mine then Add(mine.dest, mine.state).mine = true end
    for _, wish in pairs(net:Wishes()) do
        local key = stand.NormPlace(wish.place)
        if not by[key] then
            by[key] = { place = wish.place, drivers = 0, open = 0, busy = 0, waiting = 0, bountyRiders = 0, prices = {} }
            out[#out + 1] = by[key]
        end
        by[key].bountyRiders = by[key].bountyRiders + wish.count
    end
    for _, place in ipairs(out) do
        local prices = place.prices
        table.sort(prices)
        place.lo, place.mid, place.hi = prices[1], prices[math.ceil(#prices / 2)], prices[#prices]
    end
    return out
end

-- WuberRideA2 comes after WuberWayA, the last of the twelve.
function stand.channels.Name(i)
    local round = math.floor((i - 1) / #WORDS)
    return "Wuber" .. WORDS[(i - 1) % #WORDS + 1] .. side .. (round > 0 and round + 1 or "")
end

function stand.channels.indexOf(name) return index[name:lower()] end
function stand.channels.refuses(name) return refused[index[name:lower()]] == true end
function stand.channels.Speaks(i) return Summons:IsOpen() and said[i] ~= nil end
function stand.channels.Post(i) return posts[i] end
function stand.channels.Next(i) return Next(i) end
function stand.channels.Trying(i) return try ~= nil and try.i == i end

--------------------------------------------------------------------------------

-- While Wuber is on, what you set there is taken over: your price, your texts,
-- whether you sell, your summons and the kind of your server.
local function Import()
    local settings, wuber = addon.db.summons, _G.Wuber
    local saved = type(WuberDB) == "table" and WuberDB or {}
    local known, kind = pcall(function() return wuber.RulesetSure() end)
    if known and TYPES[kind] and server then settings.kinds[server] = TYPES[kind] end
    local char = type(saved.chars) == "table" and saved.chars[Key(Summons.NameOf("player")) or ""]
    if type(char) == "table" and (tonumber(char.price) or 0) >= Summons.LOWEST then settings.price = char.price end
    if type(char) == "table" and char.drive then settings.sells[UnitGUID("player")] = true end
    if type(char) == "table" and type(char.service) == "string" and net:Name() == "" then net:SetName(char.service) end
    local rank = type(char) == "table" and type(char.rank) == "table" and tonumber(char.rank.n)
    if rank and rank > net:Served() then net:SetServed(rank) end
    local texts = type(saved.drive) == "table" and saved.drive.templates
    for _, name in ipairs({ "greet", "thanks", "tip" }) do
        local text = type(texts) == "table" and texts[name]
        if type(text) == "string" and text ~= "" then settings.texts[name] = text end
    end
end

addon:Listen("LOGIN", function()
    server = tonumber((Plain(UnitGUID("player")) or ""):match("^Player%-(%d+)%-"))
    if Summons:Blocked() then
        C_Timer.After(SETTLE, Import)
        return
    end
    side = UnitFactionGroup("player") == "Horde" and "H" or "A"
    warlock = select(2, UnitClass("player")) == "WARLOCK"
    for i, word in ipairs(WORDS) do
        names[i] = "Wuber" .. word .. side
        index[names[i]:lower()] = i
    end
    loadedAt, tokensAt = GetTime(), GetTime()
    Write(time() .. ",loaded")
    addon.Wuber.stand = stand
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    -- The chat says nothing of joining and leaving them.
    local AddFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    if AddFilter then
        AddFilter("CHAT_MSG_CHANNEL_NOTICE", function(_, _, _, _, _, _, _, _, _, _, base)
            base = Plain(base)
            return type(base) == "string" and index[base:lower()] ~= nil
        end)
        -- Nor that a rider logged out before they heard of a change.
        local nobody = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("%p", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
        AddFilter("CHAT_MSG_SYSTEM", function(_, _, text)
            text = Plain(text)
            local rider = type(text) == "string" and answered[Key(text:match(nobody)) or ""]
            if not rider or GetTime() - rider.at > TOLD_AGAIN then return false end
            rider.gone = true
            return true
        end)
        AddFilter("CHAT_MSG_SYSTEM", function(_, _, text) return Missed(text) ~= nil end)
    end
end)

Summons:AddNet("wuber", net)
Summons.Wuber = net
