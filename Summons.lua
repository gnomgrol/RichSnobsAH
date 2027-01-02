-- Selling summons without another addon: what you offer, the riders you have,
-- and what your next click does. The way of a ride:
--
--   asks     they want a summon and wait for your yes
--   queued   you said yes, but your group is full
--   invited  the invite is out
--   waiting  in your group, to be summoned
--   casting  the ritual runs; your clickers have to click the portal
--   offered  the summon is up, they have to take it
--   landed   they stand beside you and pay by trade
--   paid     thanked, and out of the group with the next click; with over set
--            nothing was paid, for they said no or you did
--
-- How riders find you is not known here. Each way is a net of its own: riders
-- with Wuber (SummonsWuber.lua) and whispers (SummonsChat.lua), and the next
-- addon people use goes beside them. A net has these functions, all but the
-- first two optional:
--
--   Open(), Close()           you start or stop selling
--   Changed()                 your price or place are others, or you are busy or no longer
--   Accept(ride, seconds)     you take them, with the invite about then
--   Refuse(ride, reason)      "price", "full", "closed", "busy"
--   Queue(ride, position)     their place in line
--   Grouped(ride)             they have to leave their group first
--   Stage(ride, stage)        "invited", "summoning", "portal", "arrived",
--                             "paid", "done", "failed"
--   Tick(now)                 once a second
--   Book(driver), Unbook()    you want a summon of another driver, or no longer
--
-- and calls Request, Cancelled, NoSummon, Driver, DriverGone, PortNews and Note
-- below.
--
-- The game wants a real click for the cast, for taking a trade and for
-- removing somebody, so those three are the big button's (UI/SummonsWindow.lua),
-- by Next. Inviting, opening the trade and the thanks go by themselves.
-- Blizzard's own "are you sure" after a trade is out of reach for addons.
--
-- Whoever asks for a summon is invited at once while you advertise. For a while
-- after you stopped they still get on the list, and your click takes them.
--
-- Your clickers are kept by name for each place, so one click invites those of
-- the place you're at. They never count as riders.

local addonName, addon = ...

local Summons = {}
addon.Summons = Summons

local RITUAL = 698           -- Ritual of Summoning
local SHARD = 6265           -- Soul Shard
local TRADE_DISTANCE = 2     -- for CheckInteractDistance

local INVITE_LASTS = 60      -- seconds an invite may stay without an answer
local OFFER_LASTS = 125      -- the same for a summon; the game's own box lasts 2 minutes
local RAN_OUT = 115          -- seconds after which a no is that box closing by itself
local NOT_CAST = 1.5         -- seconds after your click in which the cast has to start
local ANNOUNCED = 60         -- seconds in which your group hears of the same summon only once
local NO_CAST = "Not cast"   -- what stands at a rider then
local PROOF = 1.5            -- seconds after the ritual in which the shard goes or the summon shows
local SOUL_BAG = 4           -- the bit of bags that take nothing but Soul Shards
local AT_A_TIME = 24         -- shards moved to or from the bank at once, the next when they are there
local SETTLED = 0.3          -- seconds until those that didn't move were refused
local LOST_MOVE = 5          -- seconds without an answer after which moving them ends
local TRADE_AFTER = 1        -- seconds after they land until the trade opens
local TRADE_AGAIN = 20       -- seconds until it is opened once more
local TRADE_TRIES = 2        -- times it opens by itself
local UNPAID = 60            -- seconds beside you without paying until you hear of it
local TRADE_DONE = 3         -- seconds in which "Trade complete" belongs to the trade that closed
local OLD_PRICE = 360        -- seconds a price you asked before still counts
local GONE = 660             -- seconds without a word until a driver is off the list
local ASK_AGAIN = 60         -- seconds until the same driver can be asked for a port again
local RELOAD = 120           -- seconds in which a login counts as a /reload
local RIDING = 600           -- the same for riders who were in your group: a lost connection takes longer
local GROUP_BACK = 10        -- seconds in which the game may not know your group yet, after a login say
local RAID_AGAIN = 30        -- seconds until a full party that stayed one is converted again
local REFUSED = 1            -- seconds in which the game says that it refused something
local KICKED = 3             -- seconds the game has to remove them before the big button offers it
local ASKS_LAST = 600        -- seconds until somebody you never invited is off the list
local NEW_ANSWER = 15        -- seconds in which the game may still show their answer to an earlier summon
local BESIDE = 0.05          -- of a map's width and height: closer drivers are at your place, whatever they call it
local EVERYONE = 40          -- riders at most, in line included
local LATE = 1800            -- seconds after you stopped in which somebody who asks still gets on the list
local LATE_ANSWER = 15       -- seconds one of those waits before their addon hears that you stopped
local INVITE_SHOWN = 60      -- seconds a clicker counts as invited
local NOTES = 80             -- lines kept of what happened
local SAME_NOTE = 45         -- seconds in which the same line is only counted up
local ANSWERED = 3           -- seconds in which the game says whether an invite got through
local AGAIN = { 4, 8, 15, 30, 30, 30 } -- seconds until somebody in another group is invited once more
local PORT_OVER = 25         -- seconds the end of a booking stays to be read
local STRAYS = 20            -- kept of those who asked for a place you weren't at
Summons.LOWEST = 10000       -- riders with Wuber don't see a driver who asks less
local HIGHEST = 99999999     -- more than the game lets anybody own is no offer

local rides = {}             -- in the order they asked
local BEFORE = { asks = true, queued = true, invited = true } -- the states of those who aren't in your group yet
local lifts = {}             -- your clickers you want to summon: like a ride, but nobody pays or leaves
local nets = {}              -- [name] = net
local members = {}           -- [key] = { unit, name, class, online }: your group without you
local nameless = false       -- whether somebody is in it whose name the game doesn't know yet
local inRaid = false         -- whether it was a raid when the game last spoke of it
local turned = -math.huge    -- when that changed
local tried = {}             -- [ConvertToRaid or UninviteUnit] = the last try: { at, click }
local noRaid = false         -- the game refuses it even on a click
local drivers = {}           -- [key] = the other sellers: { key, name, address, net, place, map, x, y, price, state,
                             -- riders, channel, heard }
local prices = {}            -- [a price you asked before] = until when it still counts
local portAsked = {}         -- [driver key] = when you asked them for a port
local open = false
local busy = false           -- riders who only want any driver go to the others first
local IN_GROUP = "In another group"
local cast                   -- the ritual under way: { ride, clicked, shards, started, channel, ended, broken }
local trade                  -- the open trade: { key, ride, money, giving, mine, theirs, purse }
local lastTrade              -- the one before: the same, with closed = when
local notes = {}             -- what happened, the latest first: { at, text, kind, count }
local called = {}            -- [clicker key] = when you invited them
local asked, served = 0, 0   -- how many asked and paid since you opened
local port                   -- the summon you booked: { key, name, address, place, price, net, state, note, at }

--------------------------------------------------------------------------------
-- Names, places and texts
--------------------------------------------------------------------------------

-- Values the game keeps secret from addons read as nil.
local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- "Ana Smith" of "Ana Smith-Everlook". A surname comes after a space.
local function Person(name)
    name = Plain(name)
    if type(name) ~= "string" or name == "" then return nil end
    return name:match("^(%S+ %S+)%-.+$") or name:match("^(.-)%-[^%-]+$") or name
end

local function Key(name)
    local person = Person(name)
    return person and person:lower()
end

-- The game gives the surname as a second value.
local function NameOf(unit)
    local first, surname = UnitName(unit)
    first, surname = Plain(first), Plain(surname)
    if not first or first == "" or first == UNKNOWNOBJECT then return nil end
    return surname and surname ~= "" and first .. " " .. surname or first
end

local function Settings() return addon.db.summons end

-- The place you sell for; Here, where you stand, is in SummonsWuber.lua.
function Summons:Place() return Settings().place or self:Here() end

-- Where you stand: the map, and how far along and down it, from 0 to 1.
function Summons:Position()
    local map = Plain(C_Map.GetBestMapForUnit("player"))
    local at = map and C_Map.GetPlayerMapPosition(map, "player")
    if not at then return map end
    local x, y = at:GetXY()
    return map, Plain(x), Plain(y)
end

-- "2g50", "3g" or "90s", as players type a price; copper is rounded off.
function Summons.Brief(price)
    local silver = math.floor(price / 100 + 0.5)
    local gold, rest = math.floor(silver / 100), silver % 100
    if gold == 0 then return rest .. "s" end
    return rest == 0 and gold .. "g" or ("%dg%02d"):format(gold, rest)
end

-- Your text with "{place}", "{price}" and "{name}" filled in; "{dest}" is
-- Wuber's word for the place. full: the name with the surname.
function Summons:Fill(text, ride, full)
    local words = { place = self:Place(), dest = self:Place(), price = Summons.Brief(ride and ride.price or Settings().price),
        name = ride and (full and ride.name or ride.name:match("^%S+")) or "" }
    return (text:gsub("{(%a+)}", words))
end

-- The game takes no whisper from an addon in a fight; this one waits for its end
-- if later is still good.
local waiting = {}
local function Whisper(address, text, later)
    if text == "" then return false end
    if InCombatLockdown() then
        if later then waiting[#waiting + 1] = { address = address, text = text } end
        return false
    end
    return (pcall(C_ChatInfo.SendChatMessage, text, "WHISPER", nil, address))
end

addon:On("PLAYER_REGEN_ENABLED", function()
    local held = waiting
    waiting = {}
    for _, line in ipairs(held) do Whisper(line.address, line.text) end
end)

Summons.Plain, Summons.Key, Summons.Person, Summons.NameOf = Plain, Key, Person, NameOf

-- The list, the button or both are to be drawn anew.
local function Draw() addon:Fire("SUMMONS") end

-- kind: "good", "bad", "money" or nil. A line said again within a while is only
-- counted up. add: a word that joins the line's end instead, as with channels.
function Summons:Note(text, kind, add)
    local now, last = time(), notes[1]
    if last and last.base == text and now - last.at < SAME_NOTE then
        last.at = now
        if not add then
            last.count = last.count + 1
        elseif not last.text:find(add, 1, true) then
            last.text = last.text .. ", " .. add
        end
    else
        table.insert(notes, 1, { at = now, base = text, text = add and text .. " " .. add or text, kind = kind, count = 1 })
        notes[NOTES + 1] = nil
    end
    Draw()
end

function Summons:Notes() return notes end

--------------------------------------------------------------------------------
-- Your group
--------------------------------------------------------------------------------

local function Units()
    local out = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do out[#out + 1] = "raid" .. i end
    else
        for i = 1, 4 do out[#out + 1] = "party" .. i end
    end
    return out
end

local function ReadGroup()
    wipe(members)
    nameless = false
    for _, unit in ipairs(Units()) do
        local there = UnitExists(unit) and not UnitIsUnit(unit, "player")
        local name = there and NameOf(unit)
        if there and not name then nameless = true end
        if name then
            local _, class = UnitClass(unit)
            members[name:lower()] = { unit = unit, name = name, class = Plain(class),
                online = Plain(UnitIsConnected(unit)) ~= false }
        end
    end
end

local function Leads() return not IsInGroup() or UnitIsGroupLeader("player") end

-- Whether a rider who was in your group isn't found in it.
local function Missing(ride) return not members[ride.key] and (ride.inGroup or not BEFORE[ride.state]) end

-- How many more fit into the group, those invited or missing counted as in it.
function Summons:Seats()
    local taken = 1
    for _ in pairs(members) do taken = taken + 1 end
    for _, ride in ipairs(rides) do
        if ride.state == "invited" and not members[ride.key] or Missing(ride) then taken = taken + 1 end
    end
    return math.max(0, (IsInRaid() and 40 or 5) - taken)
end

-- Whether your party is to become a raid: you advertise and it is full, or the last
-- seat waits for an answer while somebody is in line.
local function WantsRaid()
    if not open or noRaid or not IsInGroup() or IsInRaid() or not Leads() or InCombatLockdown() or IsInInstance() then
        return false
    end
    if tried.ConvertToRaid and GetTime() - tried.ConvertToRaid.at < RAID_AGAIN then return false end
    if GetNumGroupMembers() >= 5 then return true end
    if Summons:Seats() > 0 then return false end
    for _, ride in ipairs(rides) do
        if ride.state == "queued" then return true end
    end
    return false
end

-- What the game may only allow on a click is tried without one. Once it refuses,
-- that is kept for this version of the game, and the big button does it.
local NEEDS_CLICK = { ConvertToRaid = "raidClick", UninviteUnit = "kickClick" }
local BUILD = GetBuildInfo and select(2, GetBuildInfo()) or "?"

local function NeedsClick(call) return Settings()[NEEDS_CLICK[call]] == BUILD end

local function Try(call, click, ...)
    tried[call] = { at = GetTime(), click = click }
    return pcall(C_PartyInfo[call], ...)
end

local function Refused(name, what)
    if Plain(name) ~= addonName then return end
    what = tostring(Plain(what))
    local call
    for other, last in pairs(tried) do
        if GetTime() - last.at <= REFUSED then
            if what:find(other, 1, true) then
                call = other
                break
            end
            if not call or last.at > tried[call].at then call = other end
        end
    end
    if not call then return end
    if not tried[call].click then
        Settings()[NEEDS_CLICK[call]] = BUILD
    elseif call == "ConvertToRaid" then
        noRaid = true
    end
    tried[call] = nil
    Draw()
end
addon:On("ADDON_ACTION_BLOCKED", Refused)
addon:On("ADDON_ACTION_FORBIDDEN", Refused)

function Summons:MakeRaid(click)
    if WantsRaid() and (click or not NeedsClick("ConvertToRaid")) then Try("ConvertToRaid", click) end
end

-- Those who paid, and whom you want out, each tried once. Not during a ritual, they
-- may be clicking its portal.
local function RemovePaid()
    if NeedsClick("UninviteUnit") or cast or not IsInGroup() or not Leads() or InCombatLockdown() then return end
    for _, ride in ipairs(rides) do
        local member = ride.state == "paid" and members[ride.key]
        if member and not ride.kicked then
            ride.kicked = GetTime()
            C_Timer.After(KICKED, Draw)
            if not Try("UninviteUnit", nil, member.name) then
                Settings().kickClick = BUILD
                Draw()
            end
            if NeedsClick("UninviteUnit") then return end
        end
    end
end

-- Whether they are about to be gone without your click.
local function Leaves(ride)
    return not NeedsClick("UninviteUnit") and GetTime() - (ride.kicked or GetTime()) < KICKED
end

local function Near(unit)
    if InCombatLockdown() then return false end
    return Plain(CheckInteractDistance(unit, TRADE_DISTANCE)) == true
end

-- What the game says of a summon at them: "up", "taken", "refused" or nil.
local function Answered(unit)
    local Status = C_IncomingSummon and C_IncomingSummon.IncomingSummonStatus
    local ok, status = pcall(Status or tostring, unit)
    status = ok and Plain(status)
    return status == 1 and "up" or status == 2 and "taken" or status == 3 and "refused" or nil
end

--------------------------------------------------------------------------------
-- What you offer
--------------------------------------------------------------------------------

function Summons:AddNet(name, net)
    net.name = name
    nets[name] = net
end

local function Tell(what, ...)
    for _, net in pairs(nets) do
        if net[what] then net[what](net, ...) end
    end
end

local function TellRide(ride, what, ...)
    local net = nets[ride.net]
    if net and net[what] then net[what](net, ride, ...) end
end

local function Changed()
    if open then Tell("Changed") end
    Draw()
end

-- Wuber speaks under your name as well, and two of them confuse riders.
function Summons:Blocked()
    return C_AddOns.IsAddOnLoaded("Wuber") and "Wuber" or nil
end

function Summons:IsOpen() return open end

-- How many asked for a summon since you opened, and how many paid.
function Summons:Asked() return asked, served end

-- Whether you stopped only a while ago.
function Summons:Late()
    local closed = Settings().closed
    return not open and closed ~= nil and time() - closed < LATE and not self:Blocked()
end

function Summons:Open()
    if open or self:Blocked() then return end
    open, asked, served = true, 0, 0
    self:Note("Advertising on", "good")
    ReadGroup()
    Tell("Open")
    Draw()
end

-- Riders in your group or invited stay, and so does who whispered you. Those
-- whose addon waits for an answer are told.
function Summons:Close()
    if not open then return end
    open, busy = false, false
    Settings().closed = time()
    self:Note("Advertising off")
    for i = #rides, 1, -1 do
        local ride = rides[i]
        if ride.id and (ride.state == "asks" or ride.state == "queued") then
            TellRide(ride, "Refuse", "closed")
            table.remove(rides, i)
        end
    end
    Tell("Close")
    Draw()
end

function Summons:IsBusy() return busy end

function Summons:SetBusy(on)
    busy = open and on or false
    Changed()
end

function Summons:SetPrice(price)
    local settings = Settings()
    if not price or price < Summons.LOWEST or price == settings.price then return end
    prices[settings.price] = GetTime() + OLD_PRICE
    settings.price = price
    self.priced = (self.priced or 0) + 1
    Changed()
end

-- Your prices on single channels of the riders' addon: [a channel's word] = price.
-- They count at the place you set them for.
local function OwnPrices()
    local own = Settings().own
    return own.place == Summons:Place() and own.on or {}
end

-- What you ask on a channel, and whether that is a price of its own.
function Summons:PriceOn(word)
    local own = word and OwnPrices()[word]
    return own or Settings().price, own ~= nil and own ~= Settings().price
end

-- price: nil for the one you ask everywhere else.
function Summons:SetPriceOn(word, price)
    local settings = Settings()
    if price and price < Summons.LOWEST then return end
    if price == settings.price then price = nil end
    local before = OwnPrices()[word]
    if price == before then return end
    if settings.own.place ~= self:Place() then settings.own = { place = self:Place(), on = {} } end
    prices[before or settings.price] = GetTime() + OLD_PRICE
    settings.own.on[word] = price
    self.priced = (self.priced or 0) + 1
    Changed()
end

-- What a rider hears: the lowest of the channels they were heard on.
function Summons:PriceFor(key, word)
    local price = word and self:PriceOn(word)
    if next(OwnPrices()) and addon.Wuber.ChannelsOfRider then
        for _, on in ipairs(addon.Wuber:ChannelsOfRider(key)) do
            local there = self:PriceOn(on)
            price = math.min(price or there, there)
        end
    end
    return price or Settings().price
end

-- What you answer a rider who asks. One of an unknown channel hears your usual price,
-- or the lowest of all channels if you want that: more riders, for less.
function Summons:PriceTold(key)
    local Wuber, lowest = addon.Wuber, nil
    if Settings().unknown ~= "lowest" or Wuber:ChannelsOfRider(key)[1] then return self:PriceFor(key) end
    for word in pairs(Wuber.live or {}) do
        local price = self:PriceOn(word)
        lowest = math.min(lowest or price, price)
    end
    return lowest or Settings().price
end

-- which: "lowest", or nil for your usual price.
function Summons:SetUnknown(which)
    Settings().unknown = which
    Changed()
end

-- nil for the place you're at.
function Summons:SetPlace(place)
    Settings().place = place
    Changed()
end

--------------------------------------------------------------------------------
-- Riders
--------------------------------------------------------------------------------

function Summons:Rides() return rides end

function Summons:Ride(key)
    for _, ride in ipairs(rides) do
        if ride.key == key then return ride end
    end
end

-- The others in your group, without your clickers: { key, name, class }.
function Summons:Helpers()
    local out = {}
    for key, member in pairs(members) do
        if not self:Ride(key) and not self:IsClicker(key) then out[#out + 1] = { key = key, name = member.name, class = member.class } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- "Ana Smith" of "ana  smith".
local function Proper(name)
    name = strtrim(name):gsub("%s+", " ")
    return (name:gsub("(%S)(%S*)", function(first, rest) return first:upper() .. rest end))
end

local function ClickersAt(place, make)
    local all, key = Settings().clickers, place:lower()
    if make and not all[key] then all[key] = {} end
    return all[key] or {}
end

-- Your clickers for the place you summon to: { key, name, state }, the state being
-- "here", "off" (in the group, not online), "invited" or nil.
function Summons:Clickers()
    local out = {}
    for _, name in ipairs(ClickersAt(self:Place())) do
        local key = name:lower()
        local member, at = members[key], called[key]
        out[#out + 1] = { key = key, name = name, state = member and (member.online and "here" or "off")
            or at and GetTime() - at < INVITE_SHOWN and "invited" or nil }
    end
    return out
end

function Summons:IsClicker(key)
    for _, names in pairs(Settings().clickers) do
        for _, name in ipairs(names) do
            if name:lower() == key then return true end
        end
    end
    return false
end

-- A name of a letter or none is no name.
function Summons:AddClicker(name)
    name = Proper(name)
    if #name < 2 then return end
    local names = ClickersAt(self:Place(), true)
    for _, other in ipairs(names) do
        if other:lower() == name:lower() then return end
    end
    names[#names + 1] = name
    self:NoRider(name:lower())
    Draw()
end

function Summons:RemoveClicker(key)
    local names = ClickersAt(self:Place())
    for i, name in ipairs(names) do
        if name:lower() == key then table.remove(names, i) break end
    end
    if #names == 0 then Settings().clickers[self:Place():lower()] = nil end
    Draw()
end

local function Call(name)
    if not Leads() or Summons:Seats() == 0 then return end
    if pcall(C_PartyInfo.InviteUnit, name) then called[Key(name)] = GetTime() end
end

-- Invites those who aren't in your group yet.
function Summons:InviteClickers()
    for _, clicker in ipairs(self:Clickers()) do
        if not members[clicker.key] then Call(clicker.name) end
    end
    Draw()
end

-- Whether they are in your group for another reason than a summon.
function Summons:IsHelper(key) return members[key] ~= nil and not self:Ride(key) end

function Summons:ClassOf(key) return members[key] and members[key].class end

local function Drop(ride)
    for _, list in ipairs({ rides, lifts }) do
        for i, other in ipairs(list) do
            if other == ride then table.remove(list, i) break end
        end
    end
    if cast and cast.ride == ride then cast = nil end
end

local function Set(ride, state, note)
    ride.state, ride.at, ride.note = state, GetTime(), note
    Changed()
end

-- Tells everybody in line their place, once it is another.
local function TellQueue()
    local position = 0
    for _, ride in ipairs(rides) do
        if ride.state == "queued" then
            position = position + 1
            if ride.position ~= position then
                ride.position = position
                TellRide(ride, "Queue", position)
            end
        end
    end
end

-- again: one more try for somebody in another group. turned: how often it failed.
local function Invite(ride, again)
    ride.retry, ride.turned = nil, again and ride.turned or 0
    local ok = pcall(C_PartyInfo.InviteUnit, ride.address)
    if not ok then return Set(ride, "asks", "Invite failed") end
    Set(ride, "invited")
    if again then return end
    Summons:Note(("%s invited"):format(ride.name))
    TellRide(ride, "Stage", "invited")
end

local function Joined(ride)
    ride.inGroup, ride.came = true, GetTime()
    Set(ride, "waiting")
    Summons:Note(("%s joined"):format(ride.name), "good")
    addon:Fire("SUMMONS_JOINED", ride)
end

-- Riders found in your group have joined, also when the game named them late or
-- you were offline meanwhile.
local function Seen()
    for _, ride in ipairs(rides) do
        if members[ride.key] then
            if BEFORE[ride.state] then Joined(ride) end
            if ride.unseen then Draw() end
            ride.inGroup, ride.unseen = true, nil
        end
    end
end

function Summons:Accept(ride)
    if ride.state ~= "asks" then return end
    if members[ride.key] then
        TellRide(ride, "Accept", 0)
        return Joined(ride)
    end
    if not Leads() then return Set(ride, "asks", "Requires lead") end
    if self:Seats() > 0 then
        TellRide(ride, "Accept", 3)
        return Invite(ride)
    end
    local before = 0
    for _, other in ipairs(rides) do
        if other.state == "queued" then before = before + 1 end
    end
    TellRide(ride, "Accept", 60 * (before + 1))
    Set(ride, "queued")
    TellQueue()
end

-- Whether your invite failed because they are in another group.
function Summons:IsAway(key)
    local ride = self:Ride(key)
    return ride ~= nil and ride.state == "asks" and ride.note == IN_GROUP
end

-- Takes a rider off the list; one in your group is then to be removed from it.
local function TellNo(ride, reason)
    if ride.state == "asks" or ride.state == "queued" or ride.state == "invited" then
        TellRide(ride, "Refuse", reason or "busy")
    elseif ride.state ~= "paid" then
        TellRide(ride, "Stage", "done")
    end
end

-- Nothing is owed: out of the group with your next click. up: the summon is still
-- there for them to take, and then they owe it.
local function End(ride, note, up)
    ride.over, ride.up = true, up
    Set(ride, "paid", note)
end

-- Whoever is a clicker from now on stays in the group and is no rider any more.
function Summons:NoRider(key)
    local ride = self:Ride(key)
    if not ride then return end
    TellNo(ride)
    local running = cast and cast.ride == ride and cast
    Drop(ride)
    if trade and trade.ride == ride then trade.ride = nil end
    if running then
        cast, ride.clicker, ride.greeted = running, true, true
        lifts[#lifts + 1] = ride
    end
    TellQueue()
    Changed()
end

-- Your click takes them out of the group, before it does anything else.
function Summons:Refuse(ride, reason)
    TellNo(ride, reason)
    ReadGroup()
    if members[ride.key] and Leads() then
        ride.out = true
        if ride.state == "paid" then Draw() else End(ride, "To remove") end
    else
        Drop(ride)
        TellQueue()
        Changed()
    end
end

--------------------------------------------------------------------------------
-- Who didn't pay, and whom you don't want again
--------------------------------------------------------------------------------

local debts = {} -- { key, name, owed }, until they pay or you have seen it

local function Settled(key)
    for i, debt in ipairs(debts) do
        if debt.key == key then table.remove(debts, i) return end
    end
end

-- You hear of it once a ride, and see it again when they leave.
local function Owes(ride)
    local known
    for _, debt in ipairs(debts) do known = known or debt.key == ride.key and debt end
    if not known then
        known = { key = ride.key, name = ride.name }
        debts[#debts + 1] = known
    end
    known.owed = Summons:Due(ride)
    if not ride.alerted then
        ride.alerted = true
        addon:Fire("SUMMONS_UNPAID", ride)
    end
    Draw()
end

function Summons:Debt() return debts[1] end

function Summons:CloseDebt()
    table.remove(debts, 1)
    Draw()
end

-- The names, the latest last.
function Summons:Ignored() return Settings().ignored end

function Summons:IsIgnored(key)
    for i, name in ipairs(Settings().ignored) do
        if Key(name) == key then return i end
    end
end

function Summons:Ignore(name)
    name = Proper(name)
    local key = Key(name)
    if not key then return end
    if not self:IsIgnored(key) then table.insert(Settings().ignored, name) end
    Settled(key)
    local ride = self:Ride(key)
    if ride and (ride.state ~= "paid" or ride.over) then
        TellNo(ride)
        if members[key] then End(ride, "Ignored") else
            Drop(ride)
            TellQueue()
        end
    end
    Changed()
end

function Summons:Unignore(name)
    local i = self:IsIgnored(Key(name))
    if i then table.remove(Settings().ignored, i) end
    Draw()
end

-- What a rider's request is to cost: what they offer, if that is your price or more, for
-- they may have seen a higher one before; or less, if they saw that a moment ago or on
-- another channel. Nil when they offer less than either, your price when they name none.
local function Fare(key, offered)
    local price = Summons:PriceFor(key)
    if not offered or offered > HIGHEST then return price end
    if offered >= math.min(price, Settings().price) then return offered end
    for _, own in pairs(OwnPrices()) do
        if offered == own then return offered end
    end
    local till = prices[offered]
    return till and GetTime() < till and offered or nil
end

-- Whether that is enough.
function Summons:Takes(key, offered) return Fare(key, offered) ~= nil end

-- Somebody who wants to a place you aren't at, for their addon still has you there
-- or they mistook you. What they asked is kept, to see where that comes from.
local function Stray(net, who, elsewhere)
    local settings = Settings()
    table.insert(settings.strays, 1, { at = time(), name = who.name, net = net.name, asked = who.place, price = who.price,
        said = who.said, place = Summons:Place(), fixed = settings.place ~= nil })
    settings.strays[STRAYS + 1] = nil
    if net.Refuse then net:Refuse(who, "closed") end
    Summons:Note(("%s asks for %s"):format(who.name, elsewhere), "bad")
end

-- who: { key, name, address, id, price, place, channel, sure, said, grouped }.
-- sure: it can be nothing but a request; said: their words; grouped: they're in
-- another group and will ask again. Without a price they take yours or keep to what
-- they offered before, without a place they come to yours.
function Summons:Request(net, who)
    if self:IsClicker(who.key) then
        -- One of yours says "inv".
        if not members[who.key] then Call(who.address) end
        return
    end
    local ride = self:Ride(who.key)
    if not ride and self:IsIgnored(who.key) then
        if net.Refuse then net:Refuse(who, "busy") end
        return self:Note(("%s ignored"):format(who.name), "bad")
    end
    who.net = net.name
    if ride and ride.state == "paid" then
        Drop(ride)
        ride = nil
    end
    local fare = Fare(who.key, who.price)
    if ride then
        -- Asked again, or by a second way, which may hear more of the ride.
        if who.id then ride.net, ride.id, ride.address = who.net, who.id, who.address end
        ride.channel, ride.said = who.channel or ride.channel, who.said or ride.said
        if who.price and fare and ride.state ~= "landed" then ride.price, ride.offer = fare, fare end
        if who.grouped then
            if ride.state == "invited" or ride.state == "asks" then
                ride.retry = nil
                Set(ride, "asks", IN_GROUP)
            end
        elseif ride.state == "asks" then
            -- Whoever had to leave a group has been taken before.
            local back = self:IsAway(who.key)
            ride.retry = nil
            if not fare then return TellRide(ride, "Refuse", "price") end
            ride.price = who.price and fare or math.max(fare, ride.offer or 0)
            Set(ride, "asks")
            if (open or back) and who.sure then self:Accept(ride) end
        elseif ride.state == "invited" and who.sure and GetTime() - ride.at >= ANSWERED then
            -- Nobody asks again with your invite in front of them, so it never got there.
            ride.state = "asks"
            self:Accept(ride)
        elseif who.id then
            TellRide(ride, "Accept", ride.state == "queued" and 60 * (ride.position or 1) or 0)
            if ride.state ~= "queued" then TellRide(ride, "Stage", "invited") end
        end
        return
    end
    local late = self:Late()
    if not open and not late then
        if net.Refuse then net:Refuse(who, "closed") end
        return
    end
    local elsewhere = who.place and self:Elsewhere(who.place)
    if elsewhere then return Stray(net, who, elsewhere) end
    if not fare or #rides >= EVERYONE then
        if net.Refuse then net:Refuse(who, fare and "full" or "price") end
        return
    end
    ride = { said = who.said, key = who.key, name = who.name, address = who.address, id = who.id, net = who.net,
        channel = who.channel, place = who.place, price = fare, offer = who.price and fare, paid = 0, fails = 0, trades = 0,
        state = "asks", at = GetTime(), late = late or nil }
    table.insert(rides, ride)
    asked = asked + 1
    self:Note(("%s asks"):format(ride.name), "good")
    if open and who.sure then self:Accept(ride) end
    Changed()
end

local function BadNote(ride, why) Summons:Note(("%s: %s"):format(ride.name, why:lower()), "bad") end

-- quiet: their addon knows.
local function Failed(ride, why, quiet)
    -- Called off during the ritual, and then it brought nobody.
    if ride.over then return End(ride, "Cancelled") end
    ride.fails = ride.fails + 1
    Set(ride, "waiting", why)
    BadNote(ride, why)
    if not quiet then TellRide(ride, "Stage", "failed") end
end

-- The summon was up and didn't bring them. Others go before them from now on.
local function Missed(ride, why, quiet)
    ride.missed = (ride.missed or 0) + 1
    Failed(ride, why, quiet)
end

local function Declined(ride)
    End(ride, "Declined")
    BadNote(ride, "declined")
end

-- They called it off. why: "declined", they said no to the summon; "late", their
-- addon gave up on it and they said nothing.
function Summons:Cancelled(net, key, id, why)
    local ride, member = self:Ride(key), members[key]
    if not ride or ride.net ~= net.name or ride.id ~= id or ride.state == "paid" then return end
    if not member then
        Drop(ride)
        TellQueue()
        return Changed()
    end
    -- Whoever took the summon still owes it.
    if ride.state == "landed" or ride.state == "offered" and Answered(member.unit) == "taken" then return end
    if why == "late" then
        if ride.state == "offered" then Missed(ride, "Summon expired", true) end
    elseif why == "declined" then
        Declined(ride)
    else
        End(ride, "Cancelled", ride.state == "offered" or nil)
        BadNote(ride, "cancelled")
    end
end

-- Their game shows no summon although you saw it go out.
function Summons:NoSummon(key)
    local ride = self:Ride(key)
    if ride and ride.state == "offered" then Missed(ride, "No summon arrived") end
end

-- Somebody of your group you want to summon, without a request.
function Summons:AddMember(key)
    local member = members[key]
    if not member or self:Ride(key) then return end
    rides[#rides + 1] = { key = key, name = member.name, address = member.name, net = "hand",
        price = Settings().price, paid = 0, fails = 0, trades = 0, state = "waiting", at = GetTime(), inGroup = true }
    Changed()
end

-- The same for somebody who never asked. Only the leader can.
function Summons:CanRemove() return Leads() end

function Summons:RemoveMember(key)
    self:AddMember(key)
    local ride = self:Ride(key)
    if ride then self:Refuse(ride) end
end

function Summons:Lift(key)
    for _, lift in ipairs(lifts) do
        if lift.key == key then return lift end
    end
end

-- Puts a clicker of your group next in line for a summon, or takes that back.
function Summons:LiftClicker(key)
    local member, lift = members[key], self:Lift(key)
    if lift then
        if lift.state ~= "casting" then Drop(lift) end
    elseif member then
        lifts[#lifts + 1] = { key = key, name = member.name, address = member.name, net = "hand", clicker = true, greeted = true,
            price = 0, paid = 0, fails = 0, trades = 0, state = "waiting", at = GetTime(), inGroup = true }
    end
    Draw()
end

-- One more summon for somebody who has had one, or came by themselves.
function Summons:Again(ride)
    if ride.over then ride.came = GetTime() end
    ride.anyway, ride.walked, ride.over, ride.alerted, ride.out, ride.kicked = true, nil, nil, nil, nil, nil
    Settled(ride.key)
    Set(ride, "waiting")
end

-- For how long a rider has been waiting for a summon, in seconds, and whether in your
-- group already; nil when they don't.
function Summons:Waits(ride)
    if ride.state == "queued" then return GetTime() - ride.at, false end
    if ride.state ~= "waiting" and ride.state ~= "casting" or ride.walked then return nil end
    return GetTime() - (ride.came or ride.at), true
end

function Summons:MarkPaid(ride)
    ride.paid = ride.price
    self:Thank(ride)
end

--------------------------------------------------------------------------------
-- Soul Shards to the bank and back
--------------------------------------------------------------------------------

local bankOpen = false
local move                   -- those on their way: { toBank, moved, all, at, pairs }
local moved                  -- how the last move ended: { text, bad }

-- Your bags or the tabs of your own bank.
local function Containers(inBank)
    local out = {}
    if inBank then
        for i = 1, 9 do out[#out + 1] = Enum.BagIndex["CharacterBankTab_" .. i] end
    else
        for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do out[#out + 1] = bag end
    end
    return out
end

-- The slots with a shard there, soul bags last, and the empty ones that take one, soul
-- bags first: { bag, slot } each. Shards don't stack.
local function ShardSlots(inBank)
    local full, empty = { [true] = {}, [false] = {} }, { [true] = {}, [false] = {} }
    local kind = bit.bor(SOUL_BAG, C_Item.GetItemFamily(SHARD) or 0)
    for _, bag in ipairs(Containers(inBank)) do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        family = family or 0
        local soul = bit.band(family, kind) ~= 0
        -- A reagent bag takes none, though it says it is like any other.
        local takes = soul or family == 0 and bag ~= Enum.BagIndex.ReagentBag
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local list = info and info.itemID == SHARD and full or not info and takes and empty
            if list then table.insert(list[soul], { bag = bag, slot = slot }) end
        end
    end
    for _, at in ipairs(full[true]) do table.insert(full[false], at) end
    for _, at in ipairs(empty[false]) do table.insert(empty[true], at) end
    return full[false], empty[true]
end

local function EndMove(why)
    local text = ("%d %s to %s"):format(move.moved, move.moved == 1 and "shard" or "shards", move.toBank and "bank" or "bags")
    moved = { text = why and text .. ", " .. why or text, bad = why ~= nil }
    Summons:Note(moved.text, why and "bad" or nil)
    move = nil
    Draw()
end

-- Whether all that were sent are there or back; counts those that are there.
local function Arrived()
    local there, open = 0, false
    for _, pair in ipairs(move.pairs) do
        local from = C_Container.GetContainerItemInfo(pair.from.bag, pair.from.slot)
        local to = C_Container.GetContainerItemInfo(pair.to.bag, pair.to.slot)
        if to and to.itemID == SHARD and not to.isLocked then
            there = there + 1
        elseif not from or from.isLocked or GetTime() - move.at < SETTLED then
            open = true
        end
    end
    return not open, there
end

local function MoveOn(this)
    if move ~= this then return end
    local function Again(seconds) C_Timer.After(seconds, function() MoveOn(this) end) end
    if move.pairs then
        local done, there = Arrived()
        if not done and GetTime() - move.at < LOST_MOVE then return Again(0.1) end
        move.moved, move.pairs = move.moved + there, nil
        if not done or there == 0 then return EndMove("refused by the game") end
        Draw()
    end
    if InCombatLockdown() then return EndMove("you are in combat") end
    -- A ritual is judged by your shards, and what you hold would end up in the bank.
    if cast or GetCursorInfo() then return Again(0.5) end
    local from, to = (ShardSlots(not move.toBank)), select(2, ShardSlots(move.toBank))
    if not from[1] then return EndMove() end
    if not to[1] then return EndMove(("no room for %d"):format(#from)) end
    move.pairs, move.at = {}, GetTime()
    for i = 1, math.min(AT_A_TIME, #from, #to) do
        C_Container.PickupContainerItem(from[i].bag, from[i].slot)
        C_Container.PickupContainerItem(to[i].bag, to[i].slot)
        ClearCursor()
        move.pairs[i] = { from = from[i], to = to[i] }
    end
    Again(0.1)
end

-- All of them, or as many as there is room for.
function Summons:MoveShards(toBank)
    if move or not bankOpen or cast or InCombatLockdown() then return end
    moved = nil
    move = { toBank = toBank, moved = 0, all = math.min(#ShardSlots(not toBank), #select(2, ShardSlots(toBank))) }
    MoveOn(move)
    Draw()
end

-- { open, bank, moving, moved, all, last, bad }: whether your bank is open, the shards in
-- it then, and how the move goes or the last one went.
function Summons:ShardMove()
    return { open = bankOpen, bank = bankOpen and #ShardSlots(true) or nil, moving = move ~= nil,
        moved = move and move.moved, all = move and move.all, last = moved and moved.text, bad = moved and moved.bad }
end

addon:On("BANKFRAME_OPENED", function()
    bankOpen, moved = true, nil
    Draw()
end)
addon:On("BANKFRAME_CLOSED", function()
    bankOpen = false
    if move then
        if move.pairs then move.moved = move.moved + select(2, Arrived()) end
        EndMove("bank closed")
    end
    Draw()
end)

--------------------------------------------------------------------------------
-- The ritual
--------------------------------------------------------------------------------

local function Shards()
    local ok, count = pcall(C_Item.GetItemCount, SHARD)
    return ok and Plain(count) or nil
end

-- Those a ritual starts with; nil while some are on their way to the bank or back, as
-- then fewer of them prove nothing.
local function ShardsBefore() return not move and Shards() or nil end

-- How many summons your Soul Shards last for; nil if you are no Warlock.
function Summons:Shards() return select(2, UnitClass("player")) == "WARLOCK" and Shards() or nil end

function Summons:Casting() return cast and cast.ride end

local function IsRitual(unit, spell) return Plain(unit) == "player" and Plain(spell) == RITUAL end

local function Went(ride)
    cast, ride.up = nil, nil
    Set(ride, "offered")
    Summons:Note(("%s summoned"):format(ride.name))
    TellRide(ride, "Stage", "portal")
end

local function Broke(why)
    local ride = cast.ride
    cast = nil
    if ride then Failed(ride, why) end
end

-- The ritual is over: a shard that is gone or a summon at the rider proves that
-- it worked. Without either nobody clicked the portal, or you moved.
local function Judge(last)
    local ride = cast.ride
    if not ride then cast = nil return end
    local shards = Shards()
    local member = members[ride.key]
    local answer = member and Answered(member.unit)
    if shards and cast.shards and shards < cast.shards or (answer == "up" or answer == "taken") and answer ~= cast.answer then
        Went(ride)
    elseif last then
        Broke("No portal clicks")
    end
end

-- The big button has removed who was leaving. One the game keeps in your group all
-- the same must not stop the others.
function Summons:Removed(step)
    for _, ride in ipairs(step.leaving) do ride.out = nil end
end

-- The big button is about to cast at them.
function Summons:Clicked(ride)
    local member = members[ride.key]
    cast = { ride = ride, clicked = GetTime(), shards = ShardsBefore(), answer = member and Answered(member.unit) }
    local this = cast
    C_Timer.After(NOT_CAST, function()
        if cast == this and not this.started then Broke(NO_CAST) end
    end)
end

-- Tells your group whom you summon, so that those who wait see that it goes on.
local function Announce(ride)
    local settings, now = Settings(), GetTime()
    if not settings.announce or settings.texts.group == "" or not IsInGroup() or InCombatLockdown()
        or ride.announced and now - ride.announced < ANNOUNCED then
        return
    end
    ride.announced = now
    pcall(C_ChatInfo.SendChatMessage, Summons:Fill(settings.texts.group, ride, true), IsInRaid() and "RAID" or "PARTY")
end

local function Started()
    local ride = cast.ride
    if cast.started then return end
    cast.started = true
    if ride then
        -- It only goes at somebody in your group, whether or not you saw them join.
        ride.tried, ride.inGroup = true, true
        Set(ride, "casting")
        TellRide(ride, "Stage", "summoning")
        Announce(ride)
        -- Once a ride: a second try after a failed one is no news to them.
        if not ride.greeted then
            ride.greeted = true
            Whisper(ride.address, Summons:Fill(Settings().texts.greet, ride), true)
        end
    end
end

addon:On("UNIT_SPELLCAST_START", function(unit, id, spell)
    if not IsRitual(unit, spell) then return end
    -- Cast from an action bar: at whoever is targeted.
    if not cast or cast.started then
        cast = { ride = UnitExists("target") and Summons:Ride(Key(NameOf("target"))) or nil,
            clicked = GetTime(), shards = ShardsBefore() }
    end
    cast.id = Plain(id)
    Started()
end)

addon:On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spell)
    if not IsRitual(unit, spell) or not cast then return end
    Started()
    cast.channel = true
    if cast.ride then Set(cast.ride, "casting", "Portal open") end
end)

local function Stopped(unit, _, spell)
    if not cast or cast.ended or not IsRitual(unit, spell) then return end
    if cast.channel then cast.broken = true else Broke(NO_CAST) end
end
addon:On("UNIT_SPELLCAST_FAILED", function(unit, id, spell)
    -- A second press during the ritual fails as well and means nothing.
    if cast and not cast.channel and (not cast.id or cast.id == Plain(id)) then Stopped(unit, id, spell) end
end)
addon:On("UNIT_SPELLCAST_INTERRUPTED", Stopped)

addon:On("UNIT_SPELLCAST_CHANNEL_STOP", function(unit, _, spell)
    if not cast or cast.ended or not IsRitual(unit, spell) then return end
    cast.ended = GetTime()
    if cast.broken then return Broke("Interrupted") end
    local this = cast
    Judge()
    C_Timer.After(PROOF, function()
        if cast == this then Judge(true) end
    end)
end)

addon:On("BAG_UPDATE_DELAYED", function()
    if cast and cast.ended then Judge() end
end)

--------------------------------------------------------------------------------
-- The trade
--------------------------------------------------------------------------------

local function Count(fn)
    local ok, value = pcall(fn)
    return ok and tonumber(Plain(value)) or 0
end

-- Whether you put gold or an item in yourself: then it is no plain payment.
local function Giving()
    if Count(GetPlayerTradeMoney) > 0 then return true end
    for i = 1, MAX_TRADABLE_ITEMS or 6 do
        local name = GetTradePlayerItemInfo(i)
        if name ~= nil then return true end
    end
    return false
end

local function ReadTrade()
    if trade then trade.money, trade.giving = Count(GetTargetTradeMoney), Giving() end
end
local function TradeChanged()
    ReadTrade()
    Draw()
end

function Summons:Trade() return trade end

local function Arrived(ride)
    ride.over, ride.landed = nil, GetTime()
    Set(ride, "landed")
    TellRide(ride, "Stage", "arrived")
end

function Summons:Due(ride) return math.max(0, ride.price - ride.paid) end

addon:On("TRADE_SHOW", function()
    local name = NameOf("NPC")
    if not name then return end
    trade = { key = name:lower(), ride = Summons:Ride(name:lower()), money = 0, mine = false,
        purse = Count(GetMoney) }
    -- Here all the same, however they came.
    local ride = trade.ride
    if ride and (ride.state == "waiting" or ride.state == "offered") then Arrived(ride) end
    if ride then ride.trades = math.max(ride.trades, 1) end
    TradeChanged()
end)
for _, event in ipairs({ "TRADE_MONEY_CHANGED", "PLAYER_TRADE_MONEY", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_UPDATE" }) do
    addon:On(event, TradeChanged)
end
addon:On("TRADE_ACCEPT_UPDATE", function(mine, theirs)
    if not trade then return end
    trade.mine, trade.theirs = Plain(mine) == 1, Plain(theirs) == 1
    TradeChanged()
end)

-- The game says "Trade complete" before or after the window closes.
local function Complete()
    local done = trade or lastTrade
    if not done or done.complete or done.closed and GetTime() - done.closed > TRADE_DONE then return end
    done.complete = true
    local ride = done.ride
    local money = done.money > 0 and done.money or Count(GetMoney) - done.purse
    if not ride or money <= 0 then return end
    ride.paid = ride.paid + money
    if ride.paid >= ride.price then
        Summons:Thank(ride)
    else
        Set(ride, ride.state, addon.PlainMoney(ride.paid) .. " of " .. addon.PlainMoney(ride.price))
    end
end

addon:On("TRADE_CLOSED", function()
    if not trade then return end
    trade.closed = GetTime()
    lastTrade, trade = trade, nil
    -- That line may not come. Then both had accepted, and you have more gold.
    local this = lastTrade
    if this.mine and this.theirs then
        C_Timer.After(1, function()
            if this == lastTrade and Count(GetMoney) > this.purse then Complete() end
        end)
    end
    if lastTrade.ride then lastTrade.ride.traded = GetTime() end
    Draw()
end)
addon:On("UI_INFO_MESSAGE", function(_, text)
    if Plain(text) == ERR_TRADE_COMPLETE then Complete() end
end)

-- A click opens it again, once it no longer opens by itself.
function Summons:OpenTrade(ride)
    local member = members[ride.key]
    if not member or trade or InCombatLockdown() or not Near(member.unit) then return end
    ride.trades, ride.traded = ride.trades + 1, GetTime()
    pcall(InitiateTrade, member.unit)
end

function Summons:Thank(ride)
    local settings = Settings()
    ride.over = nil
    Settled(ride.key)
    settings.rides, settings.gold, settings.paid = settings.rides + 1, settings.gold + ride.paid, time()
    served = served + 1
    self:Note(("%s paid %s"):format(ride.name, addon.PlainMoney(ride.paid)), "money")
    addon:Fire("SUMMONS_PAID", ride)
    TellRide(ride, "Stage", "paid")
    local tipped = ride.paid > ride.price and settings.texts.tip ~= ""
    Whisper(ride.address, self:Fill(tipped and settings.texts.tip or settings.texts.thanks, ride), true)
    if members[ride.key] then Set(ride, "paid") else
        Drop(ride)
        Changed()
    end
end

--------------------------------------------------------------------------------
-- What the next click does
--------------------------------------------------------------------------------

local function CanCast(ride)
    local member = members[ride.key]
    return ride.state == "waiting" and member and member.online and not ride.walked
end

-- Who of them is summoned next: the first in the list, those who missed one last. With
-- money to take not one at whom the cast didn't even start, or it may never end.
local function NextOf(list, ready)
    local best
    for _, ride in ipairs(list) do
        if CanCast(ride) and not (ready and ride.note == NO_CAST) and (not best or (ride.missed or 0) < (best.missed or 0)) then
            best = ride
        end
    end
    return best
end

-- { kind, ride, macro, leaving }: "summon" and "remove" are macros, "accept" takes
-- the trade, "trade", "invite" and "raid" (without a ride) are plain clicks. Nil when
-- there is nothing to do.
-- A summon goes before everything else, and nothing waits for whoever is slow to
-- trade: the ritual leaves the time for it. Those who paid leave with the next
-- summon, by its macro.
function Summons:Next()
    ReadTrade()
    local busy = trade and trade.ride
    local ready = busy and (busy.state ~= "paid" or busy.over) and not trade.giving and not trade.mine
        and trade.money > 0 and trade.money >= self:Due(busy)
    local leaving, lines, out, stays = {}, {}, nil, nil
    if Leads() then
        for _, ride in ipairs(rides) do
            local member = ride.state == "paid" and (ride ~= busy or ride.out) and members[ride.key]
            local line = member and "/uninvite " .. member.name
            if line and #table.concat(lines, "\n") + #line < 180 then
                lines[#lines + 1] = line
                leaving[#leaving + 1] = ride
                out = out or ride.out and not Leaves(ride) and ride
                stays = stays or not Leaves(ride) and ride
            end
        end
    end
    -- Clickers go first, for the others need them at the portal.
    for _, list in ipairs(cast and {} or { lifts, rides }) do
        local ride = NextOf(list, ready)
        if ride then
            lines[#lines + 1] = "/target [@" .. members[ride.key].unit .. "]"
            lines[#lines + 1] = "/cast " .. (C_Spell.GetSpellName(RITUAL) or "Ritual of Summoning")
            return { kind = "summon", ride = ride, macro = table.concat(lines, "\n"), leaving = leaving }
        end
    end
    if ready then return { kind = "accept", ride = busy } end
    if out then return { kind = "remove", ride = out, macro = table.concat(lines, "\n"), leaving = leaving } end
    for _, ride in ipairs(trade and {} or rides) do
        if ride.state == "landed" and members[ride.key] and ride.trades >= TRADE_TRIES and Near(members[ride.key].unit) then
            return { kind = "trade", ride = ride }
        end
    end
    -- One who couldn't be invited is only asked again by your click in the list.
    for _, ride in ipairs(rides) do
        if ride.state == "asks" and not ride.note then return { kind = "invite", ride = ride } end
    end
    if stays then
        return { kind = "remove", ride = stays, macro = table.concat(lines, "\n"), leaving = leaving }
    end
    if NeedsClick("ConvertToRaid") and WantsRaid() then return { kind = "raid" } end
end

--------------------------------------------------------------------------------
-- Once a second, and when the group changes
--------------------------------------------------------------------------------

local function Left(ride)
    if ride.state == "paid" then
        if not ride.over then TellRide(ride, "Stage", "done") end
    elseif ride.state == "landed" then
        Summons:Note(ride.name .. " left without paying", "bad")
        Owes(ride)
    end
    Drop(ride)
end

addon:On("GROUP_ROSTER_UPDATE", function()
    if (IsInRaid() and true or false) ~= inRaid then
        inRaid, turned = not inRaid, GetTime()
        if inRaid and tried.ConvertToRaid then Summons:Note("Converted to raid") end
        tried.ConvertToRaid = nil
    end
    ReadGroup()
    Seen()
    -- Nobody has left a party that just became a raid, even if the game is slow to
    -- name them all.
    local moving = IsInGroup() and GetTime() - turned < GROUP_BACK
    for i = #rides, 1, -1 do
        local ride = rides[i]
        if Missing(ride) and not ride.unseen and not nameless then
            if moving then ride.unseen = GROUP_BACK else Left(ride) end
        end
    end
    for i = #lifts, 1, -1 do
        if not members[lifts[i].key] and not moving then Drop(lifts[i]) end
    end
    if port and members[port.key] then
        port.joined = true
    elseif port and port.joined and not IsInGroup() then
        Summons:PortNews("over", port.state == "here" and "Done" or "Left group")
    end
    Changed()
end)

addon:On("UNIT_CONNECTION", function()
    ReadGroup()
    Seen()
    Draw()
end)
addon:On("UNIT_NAME_UPDATE", function(unit)
    unit = Plain(unit)
    if type(unit) ~= "string" or not (unit:match("^party%d") or unit:match("^raid%d")) then return end
    ReadGroup()
    Seen()
    Draw()
end)

-- The game doesn't always say who joined or left, least of all around a login. So
-- while you have riders the group is read again, and whoever stays missing has left.
local function LookForGroup()
    if not rides[1] and not nameless then return end
    ReadGroup()
    Seen()
    for i = #rides, 1, -1 do
        local ride = rides[i]
        if Missing(ride) then
            ride.unseen = (ride.unseen or GROUP_BACK) - 1
            if ride.unseen <= 0 then
                Left(ride)
                Changed()
            end
        end
    end
end

-- What the game says about an invite.
local ANSWERS = {}
for name, note in pairs({ ERR_DECLINE_GROUP_S = "Declined", ERR_ALREADY_IN_GROUP_S = IN_GROUP,
    ERR_BAD_PLAYER_NAME_S = "Not online" }) do
    local text = _G[name]
    if type(text) == "string" then
        ANSWERS[#ANSWERS + 1] = { note = note,
            pattern = "^" .. text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$" }
    end
end

ANSWERS[#ANSWERS + 1] = { note = IN_GROUP, pattern = "^(.+) has already been invited" }

-- The invited rider the game means, which may leave out the surname.
local function Invited(key)
    local ride, found = Summons:Ride(key), nil
    if ride then return ride.state == "invited" and ride or nil end
    for _, other in ipairs(rides) do
        if other.state == "invited" and (other.key .. " "):sub(1, #key + 1) == key .. " " then
            if found then return nil end
            found = other
        end
    end
    return found
end

-- The game says the same while somebody else's invite is open at them, so they
-- only hear of it when the next one fails as well.
local function TurnedAway(ride)
    ride.turned = (ride.turned or 0) + 1
    ride.retry = AGAIN[ride.turned]
    if ride.turned == 1 then BadNote(ride, IN_GROUP) end
    if ride.turned == 2 then TellRide(ride, "Grouped") end
    Set(ride, "asks", IN_GROUP)
end

addon:On("CHAT_MSG_SYSTEM", function(text)
    text = Plain(text)
    if type(text) ~= "string" then return end
    for _, answer in ipairs(ANSWERS) do
        local key = Key(text:match(answer.pattern))
        local ride = key and Invited(key)
        if ride then
            if answer.note == IN_GROUP then return TurnedAway(ride) end
            TellRide(ride, "Refuse", answer.note == "Declined" and "invite" or "busy")
            BadNote(ride, answer.note)
            return Set(ride, "asks", answer.note)
        elseif key and called[key] then
            called[key] = nil
            return Draw()
        end
    end
end)

local function LookAt(ride, now)
    local member, age = members[ride.key], now - ride.at
    if ride.state == "invited" and age > INVITE_LASTS then
        TellRide(ride, "Refuse", "busy")
        Set(ride, "asks", "No answer")
    elseif ride.state == "asks" and age > ASKS_LAST then
        Drop(ride)
        Draw()
    elseif ride.state == "asks" and ride.retry and age >= ride.retry and Leads() then
        if Summons:Seats() > 0 then
            Invite(ride, true)
        elseif ride.turned == 1 then
            -- Full, but they can leave their group meanwhile.
            ride.turned = 2
            TellRide(ride, "Grouped")
        end
    elseif ride.state == "asks" and ride.late and ride.id and not ride.told and not ride.note and not open
        and age > LATE_ANSWER then
        -- Their addon gives up on it. An invite of yours still reaches them.
        ride.told = true
        TellRide(ride, "Refuse", "closed")
        ride.id = nil
    elseif not member then
        return
    elseif ride.clicker and ride.state ~= "casting" and Near(member.unit) then
        Drop(ride)
        Draw()
    elseif ride.state == "waiting" then
        -- Somebody who walked, or a summon of another Warlock's.
        local walked = not ride.anyway and ride.fails == 0 and Near(member.unit) or nil
        if walked ~= ride.walked then
            ride.walked = walked
            Draw()
        end
    elseif ride.state == "offered" then
        local answer = Answered(member.unit)
        if answer == "up" or answer == "taken" then ride.up = true end
        if Near(member.unit) then
            Arrived(ride)
        elseif age > OFFER_LASTS or answer == "refused" and age > RAN_OUT then
            Missed(ride, "Summon expired")
        elseif answer == "refused" and (ride.up or age > NEW_ANSWER) then
            -- Whoever paid before gets another one.
            if ride.paid > 0 then Missed(ride, "Declined") else Declined(ride) end
        end
    elseif ride.state == "paid" and ride.over and ride.up and Answered(member.unit) == "taken" then
        -- Called off while the summon was up, and then taken.
        ride.over = nil
        Set(ride, "offered")
    elseif ride.state == "landed" then
        if not ride.alerted and now - (ride.landed or ride.at) >= UNPAID and not (trade and trade.ride == ride) then
            Owes(ride)
        end
        if ride.trades < TRADE_TRIES and age >= TRADE_AFTER and now - (ride.traded or -TRADE_AGAIN) >= TRADE_AGAIN then
            Summons:OpenTrade(ride)
        end
    end
end

-- Those in line move up; one you had to invite again waits for your click.
local function FillSeats()
    if not Leads() then return end
    for _, ride in ipairs(rides) do
        if ride.state == "queued" and Summons:Seats() > 0 then
            Invite(ride)
            TellQueue()
        end
    end
end

local function Tick()
    C_Timer.After(1, Tick) -- first, or one error would stop it until the next /reload
    if addon.db then
        local now = GetTime()
        LookForGroup()
        for i = #rides, 1, -1 do
            if rides[i] then LookAt(rides[i], now) end
        end
        for i = #lifts, 1, -1 do
            if lifts[i] then LookAt(lifts[i], now) end
        end
        FillSeats()
        Summons:MakeRaid()
        RemovePaid()
        if port and port.over and now - port.at > PORT_OVER then
            port = nil
            Draw()
        end
        Tell("Tick", now)
        addon:Fire("SUMMONS_TICK")
        for key, driver in pairs(drivers) do
            if now - driver.heard > GONE then drivers[key] = nil end
        end
    end
end

--------------------------------------------------------------------------------
-- The others who sell
--------------------------------------------------------------------------------

function Summons:Driver(net, driver)
    driver.net, driver.heard = net.name, GetTime()
    local known = drivers[driver.key]
    -- Two nets may hear the same person; the last word counts.
    drivers[driver.key] = driver
    if not known or known.price ~= driver.price or known.state ~= driver.state or known.place ~= driver.place then
        Draw()
    end
end

function Summons:DriverGone(key)
    if drivers[key] then
        drivers[key] = nil
        Draw()
    end
end

-- Whether a driver at this place, and there on the map, is at yours. One right
-- beside you may call it by the zone and you by the spot.
function Summons:IsHere(place, map, x, y)
    if place:lower() == self:Place():lower() then return true end
    return not Settings().place and self:Beside(map, x, y)
end

-- Whether you stand there yourself, whatever place you sell for.
function Summons:Beside(map, x, y)
    if not x or not y then return false end
    local myMap, myX, myY = self:Position()
    return myX ~= nil and myMap == map and math.abs(myX - x) < BESIDE and math.abs(myY - y) < BESIDE
end

-- Those at other places, or with all everybody, by place: the open ones first,
-- then the cheapest.
function Summons:Drivers(all)
    local out = {}
    for _, driver in pairs(drivers) do
        if all or not self:IsHere(driver.place, driver.map, driver.x, driver.y) then out[#out + 1] = driver end
    end
    table.sort(out, function(a, b)
        if a.place ~= b.place then return a.place < b.place end
        if (a.state == "open") ~= (b.state == "open") then return a.state == "open" end
        if a.price ~= b.price then return a.price < b.price end
        return a.name < b.name
    end)
    return out
end

-- Asks a driver by a whisper that addons take for a request and people do too.
function Summons:PortWait(driver)
    return math.max(0, math.ceil((portAsked[driver.key] or -ASK_AGAIN) + ASK_AGAIN - GetTime()))
end

function Summons:WhisperPort(driver)
    if self:PortWait(driver) > 0 then return end
    if Whisper(driver.address, "summon " .. driver.place) then portAsked[driver.key] = GetTime() end
end

-- Books a summon to where a driver stands, through the addon they use.
function Summons:Book(driver)
    if port and not port.over or IsInGroup() then return end
    local net = nets[driver.net]
    if not (net and net.Book) then return self:WhisperPort(driver) end
    port = { key = driver.key, name = driver.name, address = driver.address, place = driver.place,
        said = driver.said, price = driver.price, net = net, state = "asked", at = GetTime() }
    net:Book(port)
    Draw()
end

function Summons:Unbook()
    if not port or port.over then return end
    if port.net.Unbook then port.net:Unbook(port) end
    self:PortNews("over", "Cancelled")
end

-- state: "asked", "taken", "queued", "invited", "casting", "portal", "here" or
-- "over"; note: what else to say.
function Summons:PortNews(state, note)
    if not port or port.over then return end
    port.state, port.note, port.at, port.over = state, note, GetTime(), state == "over" or nil
    Draw()
end

function Summons:Port() return port end

function Summons:LeaveGroup() pcall(C_PartyInfo.LeaveParty) end

-- The driver you booked invites you.
addon:On("PARTY_INVITE_REQUEST", function(name)
    if not port or port.over or Key(name) ~= port.key or IsInGroup() then return end
    if pcall(AcceptGroup) then
        pcall(StaticPopup_Hide, "PARTY_INVITE")
        Summons:PortNews("invited", "Joined")
    end
end)

--------------------------------------------------------------------------------
-- Over a /reload
--------------------------------------------------------------------------------

addon:On("PLAYER_LOGOUT", function()
    Settings().kept = (open or #rides > 0)
        and { guid = UnitGUID("player"), at = time(), open = open, busy = busy, rides = rides } or nil
end)

addon:Listen("LOGIN", function()
    local kept = Settings().kept
    Settings().kept, Settings().auto = nil, nil
    Settings().price = math.max(Settings().price, Summons.LOWEST)
    C_Timer.After(1, Tick)
    if not kept or kept.guid ~= UnitGUID("player") or Summons:Blocked() then return end
    local age = time() - kept.at
    ReadGroup()
    for _, ride in ipairs(kept.rides or {}) do
        -- A ritual doesn't outlast it, and the game's clock runs on.
        if ride.state == "casting" then ride.state = "waiting" end
        ride.at, ride.out, ride.kicked = math.min(ride.at, GetTime()), nil, nil
        ride.came = ride.came and math.min(ride.came, GetTime())
        -- Whoever was in your group stays until it is known who still is.
        local riding = ride.inGroup or not BEFORE[ride.state]
        ride.unseen = riding and GROUP_BACK or nil
        if age <= (riding and RIDING or RELOAD) and not Summons:IsClicker(ride.key) then rides[#rides + 1] = ride end
    end
    if kept.open and age <= RELOAD then Summons:Open() end
    if kept.busy then Summons:SetBusy(true) end
    Seen()
    Draw()
end)
