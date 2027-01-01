-- Wuber's hidden chat channels, on which drivers and riders find each other.
-- A channel takes only so many players. Wuber speaks on the first of its list
-- that lets you in and stays in the one after it. With extra channels turned
-- on, further ones that let you in are joined here, those Wuber would leave are
-- kept, and all of them hear what your Wuber says, as far as the game's 20
-- channels go. A channel before Wuber's is given to it, which then moves there
-- by itself.
--
-- The more drivers speak on its channel, the longer Wuber holds back what is
-- new about you there, up to 9 minutes. The usual case is that you're free
-- again: until riders hear it, they get every free driver before you. So the
-- others don't wait for Wuber's channel. Each hears what is new at once while
-- there is room on it, by the rule Wuber has for its own.
--
-- A channel that turned you away stays in the game's list, switched off, and
-- takes one of the 20 places until you log out. Nothing gets it out: joining it
-- where it stands and leaving it by its name or its number, every 45 seconds or
-- with 75 seconds of quiet, were tried six times each on 30 December 2026, and
-- none worked once. So a full channel gets one try a login, and those that
-- turned you away lately come last, as every try can cost a place. For the same
-- reason those that let you in are kept until you log out, also while you're
-- closed, unless extra channels are turned off.
--
-- Wuber leaves any channel of its list that it didn't join, and never holds
-- more than two. So some of its functions are replaced for as long as you're
-- logged in, none of its files: they deny Wuber the channels held here, keep
-- it from giving up places, and stop its own tries at the full ones, for each
-- of which it leaves the channel after yours. Which channel a rider was last
-- heard on tells where their request came from.
--
-- Whether riders are told you're busy is up to you here as well, not to Wuber:
-- see Told. Written for Wuber 3.0.2 and checked with 4.2.0, its
-- Net/Channels.lua, Net/ChannelSlots.lua, Net/Base.lua, Drive/Net.lua and
-- Drive/AutoReply.lua.
--
-- Without Wuber nothing is joined, replaced or said here: SummonsWuber.lua does
-- that. What is kept of the channels, riders and rides for the panel is the
-- same, with Wuber.stand (Wuber.lua) in the place of Wuber.

local _, addon = ...
local Wuber = addon.Wuber
local Ask, Plain, Reloaded, Source = Wuber.Ask, Wuber.Plain, Wuber.Reloaded, Wuber.Source

local TRY_EVERY = 5    -- seconds between two tries to join a channel
local TRY_AFTER = 300  -- the same for one channel
local ANSWER = 4       -- seconds the game has to answer a join
local LEAVE_AGAIN = 120 -- seconds until a channel the game didn't let go is left again
local REFUSED = 10800  -- seconds a channel that turned you away is tried after the others
local NO_USE = 1800    -- seconds a channel is left alone that is locked or lets nothing through
local SETTLE = 10      -- seconds after login until the game's list of channels is right
local QUIET = 30       -- seconds without a try after a loading screen
local START = 60       -- seconds after opening that Wuber gets for joining its own
local STOPS_LEAST = 1  -- meeting places, channels with random numbers, that Wuber always keeps
local SPARE = 2        -- places of the game's 20 beyond those Wuber uses
local SEND_EVERY = 3   -- seconds between two messages, as Wuber's own share the game's limit
local THROTTLED = 60   -- seconds without one once the game refused one
local STALE = 600      -- seconds until what your Wuber said is too old to repeat
local ECHO = 30        -- seconds your own message has to come back in
local BREAK = 110      -- seconds closed after which opening counts as anew
local ORIGIN = 7200    -- seconds a rider heard on a channel is taken to come from there: they stay until they log out
local ALSO = 1800      -- seconds between two channels a rider was heard on, if they are on both
local ASKED = 6        -- seconds a click in the list of chat channels has to work
local HEARD = 600      -- seconds a player or a question heard on a channel counts there
local LISTED = 660     -- seconds Wuber lists a driver it heard on a channel
local SPOKEN = 300     -- seconds since your last message came back that count as speaking there
local CALM = 5         -- seconds something new about you has to last before it is told
local RENEW = 240      -- seconds a channel isn't told again what it knows, though Wuber's own is
local REMIND = 480     -- seconds after which it is in any case: riders forget a driver after 11 minutes
local LIVELY = 25      -- seconds since someone was heard that prove you're in
local SHOWN = 12       -- channels the panel lists
local MOST_LINES = 100 -- messages remembered of a channel, far more than Wuber lets a minute have
local WAITS = 20       -- waits for a rider the next one is compared with
local LEAST_WAITS = 5  -- fewer say nothing
local MEANT = 30       -- seconds a message that says busy may be older than the end of its reason
local RARE = 5 * 3600  -- a wait is unusual when chance brings one as long less often than that, in seconds open

local STOP = "wuberstop" -- all meeting places count as one channel

-- Why Wuber leaves a channel whose place is worth keeping.
local KEEP_PLACE = {
    ["an-earlier-name-works-again"] = true,
    ["to-join-it-anew"] = true,
    ["passed-over-before"] = true,
}

-- Why it leaves its own once you close.
local CLOSING = {
    ["wuber-is-not-in-use"] = true,
    ["not-in-the-plan-now"] = true,
    ["another-name-comes-first-now"] = true,
}

local net            -- Wuber's modules: channels, slots, base; nil until they're changed
local raw = {}       -- its own functions, under the ones that replace them
local held = {}      -- [a channel's name in lower case] = the name: those you're in and keep
local leaving = {}   -- [the same] = { name, at }: those to leave or that turned you away, and when a leave was last asked
local try            -- the join the game hasn't answered: key, name, at
local lastTry = 0
local channels = {}  -- [the same] = what is known of it, see Info
local word           -- what your Wuber last said on its channel: text, closed, at
local due = {}       -- [the same] = true: those that get a message in any case
local nextWord = 0
-- What riders are to know of you now: gist, at (since when), sure (it is of this
-- moment), and what HasRoom says of the channels.
local news
local numbers = {}   -- [the number of a message sent from here] = when
local speaking = false -- a message from here is being sent
local requests = {}  -- [rider] = { id, at, key, extra, standing }: their last request, the channel it came from and Wuber.standing then
local throttles = 0  -- how often the game had throttled Wuber at the last look
local canBusy = false -- what riders are told of you can be changed
local busy = false   -- you marked yourself as busy
local wubers         -- your state as Wuber alone would tell it
local reason, reasonAt -- why you were last to be told busy, and when that was still so
local loadedAt, openAt, closedAt = GetTime(), nil, nil

-- tries, tried (when it was last joined), last (the last try of any kind), full, wait (no try before that), players ([name] =
-- when last heard), asks (the same of riders who asked), asked (the last one), unheard
-- (since when your messages don't come back), spoke, copied (when last from
-- here, on a channel of Wuber's), echoed, gist and all (what riders there know
-- of you, see Gist), oldAt (since when that is over, while it is), word (the
-- last of your Wuber's that is through with here), drivers ([name] = when last
-- heard), lines (their messages of the last minute as { who, at }, and yours).
local function Info(key)
    channels[key] = channels[key] or { tries = 0, asks = {}, players = {}, drivers = {}, lines = {} }
    return channels[key]
end

-- Without Wuber there is no channel of its own that others could be extra to.
local function Extra() return Wuber.stand ~= nil or addon.db.wuber.extra end

-- Its list of channels: Name(i), indexOf(name) and refuses(name).
local function Walk() return net and net.channels or Wuber.stand and Wuber.stand.channels end

--------------------------------------------------------------------------------
-- What Wuber gets to see
--------------------------------------------------------------------------------

local asking = false -- Wuber's functions get its own answers
local plan = {}      -- names of the channels Wuber wants, worked out once a frame
local forStops       -- Wuber looks after its meeting places now
local only           -- the places in the list Wuber may look at now, and those before `before`

local function InPlan(key)
    local live, now = _G.Wuber.CHANNEL, GetTime()
    if plan.at ~= now or plan.live ~= live then
        plan = { at = now, live = live, names = {} }
        if net.slots.role() == "driver" then
            for _, entry in ipairs((net.slots.plan())) do plan.names[entry.name:lower()] = entry.name end
        end
    end
    return plan.names[key] ~= nil
end

local function InUse(key)
    if key == _G.Wuber.CHANNEL:lower() or InPlan(key) then return true end
    for _, name in ipairs(net.channels.holds()) do
        if name == key then return true end
    end
    return false
end

-- Calls fn while Wuber's functions see every channel, and gives what it returned.
local function Unhidden(fn, ...)
    local before = asking
    asking = true
    local ok, result = pcall(fn, ...)
    asking = before
    return ok, result
end

-- Whether Wuber speaks on this channel, wants it or tests it now.
local function IsWubers(key)
    if not net then return true end
    local ok, wubers = Unhidden(InUse, key)
    return not ok or wubers
end

-- Whether this channel is one Wuber must not know of.
local function IsOurs(name)
    if asking or type(name) ~= "string" then return false end
    local key = name:lower()
    return (held[key] or leaving[key] or try and try.key == key) and not IsWubers(key) or false
end

-- Whether Wuber stays in this one beside the one it speaks on.
local function IsNext(key)
    local ok, name = Unhidden(net.channels.nextAfter, _G.Wuber.CHANNEL)
    return ok and name ~= nil and name:lower() == key
end

-- [a channel's name in lower case] = whether you're in it: a full one stays in
-- the game's list, switched off, until you log out. Second, how many there are.
local function Read(...)
    local list, count = {}, 0
    for i = 1, select("#", ...), 3 do
        local _, name, off = select(i, ...)
        name = Plain(name)
        if type(name) == "string" then
            list[name:lower()] = Plain(off) ~= true
            count = count + 1
        end
    end
    return list, count
end

local function List() return Read(GetChannelList()) end

local function Stops(list)
    local stops = 0
    for key in pairs(list) do
        if key:find("^" .. STOP) then stops = stops + 1 end
    end
    return stops
end

-- How many of them are only there for a moment, as far as places are free.
local function Passing(list)
    local count = try and list[try.key] ~= nil and 1 or 0
    for key, entry in pairs(leaving) do
        if list[key] and GetTime() - (entry.at or GetTime()) < SETTLE then count = count + 1 end
    end
    return math.min(count, SPARE)
end

-- Wuber's look at an earlier channel, which moves it there: at the first one
-- held here that others are heard on, as Wuber leaves and joins a silent one
-- anew. Else at those it passes over for another reason than being full.
local function LookDown(first)
    local here = net.channels.indexOf(_G.Wuber.CHANNEL)
    if not here then return raw.lookDown(first) end
    local list = List()
    local better, others
    for i = 1, here - 1 do
        local name = raw.Name(i)
        local key = name:lower()
        local heard = held[key] and list[key] and Info(key).heard
        if heard and GetTime() - heard <= LIVELY then
            better = better or i
        elseif not held[key] and net.channels.skipped(name) and not net.channels.refuses(name) then
            others = others or {}
            others[i] = true
        end
    end
    if better then
        Unhidden(net.channels.heard, raw.Name(better))
        others = { [better] = true }
    end
    if not others then return false end
    others.before = here
    only = others
    local ok, started = pcall(function() return better and raw.lookDown(true) or raw.lookDown(first) end)
    only = nil
    return ok and started
end

--------------------------------------------------------------------------------
-- What riders hear of you
--------------------------------------------------------------------------------

-- The fields of a message of Wuber's that riders choose by: place, map, price,
-- service, state, team, badge, listed, summoner, danger, passphrase, on call,
-- guild rides and WUBER HOUR. Free seats, rides done and the like go along with
-- the next message, as with Wuber.
local COUNTS = { 1, 2, 5, 6, 7, 8, 12, 16, 17, 18, 19, 24, 31, 33 }
local STATE, QUEUE, AHEAD = 7, 13, 28 -- open or busy, riders in line, and riders before the next one

-- What a message tells riders, in short: with only whether you have riders, as
-- those get every free driver first then, however many it is; second, with how
-- many as well.
local function Gist(text)
    local fields, parts = { strsplit("~", text) }, {}
    -- The kind and the protocol come first. A danger is told with the seconds
    -- it has lasted, which don't count.
    for i, field in ipairs(COUNTS) do parts[i] = (fields[field + 2] or ""):match("^[^:]*") end
    local queue, ahead = tonumber(fields[QUEUE + 2]) or 0, tonumber(fields[AHEAD + 2]) or 0
    parts[#parts + 1] = queue + ahead > 0 and "taken" or "free"
    local gist = table.concat(parts, "~")
    return gist, ("%s~%d~%d"):format(gist, queue, ahead)
end

-- What your Wuber would tell riders at this moment: false for nothing, nil when
-- it can't be asked.
local function Current()
    if not net.beacons then return nil end
    local ok, text = pcall(function()
        local listing = net.beacons.beaconFor(nil)
        return listing and _G.Wuber.Encode("D", net.beacons.beaconArgs(listing, "")) or false
    end)
    if ok then return text end
end

-- The same with a number of its own: riders pass over what is older than the
-- last they heard, and your Wuber takes an unknown one for a namesake's.
local function Numbered(text)
    local now = GetTime()
    for number, at in pairs(numbers) do
        if now - at > ECHO then numbers[number] = nil end
    end
    local ok, numbered, _, number = pcall(net.order.text, { chan = "CHANNEL", kind = "D", text = text })
    if not ok or type(numbered) ~= "string" or type(number) ~= "number" then return nil end
    numbers[number] = now
    return numbered
end

-- Whether something new may go to a channel yet: by Wuber's rule for its own,
-- at once while few speak there, and the later the more do. It goes by the
-- messages of the last minute, two of a player at most, and the drivers of the
-- last half hour, you included. news.room holds the channels that may have it,
-- news.look when to look at the others again, news.tries how often that was.
local function HasRoom(key, now)
    if news.room[key] then return true end
    if now < (news.look[key] or 0) then return false end
    local data, limits = Info(key), net.scale.K
    local count, by, drivers = 0, {}, 1
    for i = #data.lines, 1, -1 do
        local line = data.lines[i]
        if now - line.at >= limits.RATE_WINDOW then
            table.remove(data.lines, i)
        else
            by[line.who] = (by[line.who] or 0) + 1
            if by[line.who] <= limits.PER_SENDER then count = count + 1 end
        end
    end
    for driver, at in pairs(data.drivers) do
        if now - at > limits.DRIVERS_WINDOW then data.drivers[driver] = nil else drivers = drivers + 1 end
    end
    local tries = news.tries[key] or 0
    local wait = net.scale.decide(count, true, math.random(), drivers, math.random(), tries)
    news.room[key], news.tries[key], news.look[key] = wait <= 0, tries + 1, now + wait
    return news.room[key]
end

-- [a module of Wuber's] = what is needed of it to tell riders something it
-- hasn't said itself. Without them the channels get its words repeated.
local TELLS = {
    beacons = { "Net.Beacons", { "beaconFor", "beaconArgs", "OwnEcho" } },
    transport = { "Net.Transport", {} },
    scale = { "Net.ChannelScale", { "decide" } },
}

local function FindTells()
    local found = {}
    for key, needs in pairs(TELLS) do
        local module = _G.Wuber.modules[needs[1]] and Ask("Mod", needs[1])
        if type(module) ~= "table" then return end
        for _, name in ipairs(needs[2]) do
            if type(module[name]) ~= "function" then return end
        end
        found[key] = module
    end
    local order, limits = found.transport.ORDER, found.scale.K
    if type(order) ~= "table" or type(order.text) ~= "function" or type(limits) ~= "table"
        or type(_G.Wuber.Encode) ~= "function" then return end
    for _, name in ipairs({ "RATE_WINDOW", "PER_SENDER", "DRIVERS_WINDOW" }) do
        if type(limits[name]) ~= "number" then return end
    end
    return found.beacons, order, found.scale
end

local function Replace(module, name, fn)
    raw[name] = module[name]
    module[name] = fn
end

-- Wuber calls you busy from three riders waiting for their summon on, and with
-- one or two it says how many are before the next. Either way riders get every
-- free driver first. Unless you leave that to Wuber, you're open however many
-- you have, and busy only by your own button. Wuber still says when you take
-- your last ride or your clickers are offline, and how many seats are free.
-- Riders in line are told only while there is none: with one free, a rider is
-- in line for no longer than the second until your invite.
local function Told(listing)
    wubers = type(listing) == "table" and listing.state or nil
    if type(listing) ~= "table" or listing.state == "paused" then return listing end
    if not addon.db.wuber.autoBusy then
        if listing.state == "busy" and not Ask("Drive.LastRide") and not Ask("Drive.CrewParked") then
            listing.state = "open"
        end
        if listing.state == "open" then
            listing.ahead = nil
            if (listing.seats or 0) > 0 then listing.queue = 0 end
        end
    end
    if busy then listing.state, listing.ahead = "busy", nil end
    return listing
end

-- Why riders may be told now that you're busy, nil when they shouldn't be.
local function WhyBusy()
    return busy and "button" or Ask("Drive.LastRide") and "lastRide" or Ask("Drive.CrewParked") and "clickers"
        or addon.db.wuber.autoBusy and "auto" or nil
end

local function NoteReason()
    local why = WhyBusy()
    if why then reason, reasonAt = why, GetTime() end
end

-- Counts what riders are really told, by the messages the game is given, on any
-- way to them. So it also shows a busy that got past Told.
local function CountSent(prefix, text, kind)
    if prefix ~= _G.Wuber.PREFIX or type(text) ~= "string" or not text:find("^D~") then return end
    local state, sent = select(STATE + 2, strsplit("~", text)), addon.db.wuber.sent
    if state == "open" then
        sent.open = sent.open + 1
        if wubers == "busy" then sent.held = sent.held + 1 end
    elseif state == "busy" then
        NoteReason()
        local why = reasonAt and GetTime() - reasonAt < MEANT and reason or "unwanted"
        sent[why] = (sent[why] or 0) + 1
        if why == "unwanted" then sent.last = { at = time(), kind = kind, text = text } end
    end
end

local function InstallBusy()
    local drive = type(_G.Wuber) == "table" and _G.Wuber.Drive
    if canBusy or not addon.db or type(drive) ~= "table" or type(drive.NetBeacon) ~= "function" then return end
    canBusy = true
    Replace(drive, "NetBeacon", function(...)
        NoteReason()
        return Told(raw.NetBeacon(...))
    end)
    -- No whisper offers a summon to people who ask in chat meanwhile, as during
    -- a ride. One who was just invited is still told why.
    if type(drive.CanReply) == "function" then
        Replace(drive, "CanReply", function(sender, isPortal, justRequested)
            if busy and not justRequested then return false, "a ride is in progress" end
            return raw.CanReply(sender, isPortal, justRequested)
        end)
    end
    busy = Reloaded(addon.db.wuber.busy) and true or false
    addon.db.wuber.busy = nil
    if not Reloaded(addon.db.wuber.sent) then
        addon.db.wuber.sent = { guid = UnitGUID("player"), at = 0, open = 0, held = 0, unwanted = 0 }
    end
    hooksecurefunc(C_ChatInfo, "SendAddonMessage", CountSent)
end

-- Whether you're marked as busy by your own button; nil when that can't be done.
function Wuber:Busy()
    if self.stand then return addon.Summons:IsBusy() end
    if canBusy then return busy end
end

-- What riders were told since you logged in, in messages: open, held (of these,
-- how often Wuber alone would have said busy), and busy by its reason.
function Wuber:Sent()
    if canBusy then return addon.db.wuber.sent end
end

local function TellBusy()
    Ask("Drive.NetCheck")
    Wuber:Update()
end

function Wuber:SetBusy(on)
    if self.stand then
        addon.Summons:SetBusy(on)
        self:Update()
        return
    end
    busy = canBusy and on
    TellBusy()
end

-- Whether Wuber says by itself that you're busy or how many riders you have.
function Wuber:SetAutoBusy(on)
    addon.db.wuber.autoBusy = on
    TellBusy()
end

-- Who was heard on which channel, and the riders' last requests, for the next
-- /reload: { channels = { [channel] = { players, drivers } }, requests }, with
-- time() for when.
local function Heard()
    local shift, now, out = time() - GetTime(), GetTime(), { channels = {}, requests = {} }
    for key, data in pairs(channels) do
        local saved = { players = {}, drivers = {} }
        for _, list in ipairs({ "players", "drivers" }) do
            for who, at in pairs(data[list]) do
                if now - at <= ORIGIN then saved[list][who] = math.floor(at + shift) end
            end
        end
        if next(saved.players) then out.channels[key] = saved end
    end
    for rider, request in pairs(requests) do
        if now - request.at <= ORIGIN then
            out.requests[rider] = { id = request.id, at = math.floor(request.at + shift), key = request.key,
                extra = request.extra, standing = request.standing }
        end
    end
    return out
end

local function HearAgain(kept)
    local shift = GetTime() - time()
    for key, saved in pairs(kept.channels) do
        local data = Info(key)
        for _, list in ipairs({ "players", "drivers" }) do
            for who, at in pairs(saved[list]) do data[list][who] = at + shift end
        end
    end
    for rider, request in pairs(kept.requests) do
        request.at = request.at + shift
        requests[rider] = request
    end
end

local function Install()
    if net or not addon.db or type(_G.Wuber) ~= "table" or type(_G.Wuber.modules) ~= "table" then return end
    local found = {}
    for key, name in pairs({ channels = "Net.Channels", slots = "Net.ChannelSlots", base = "Net.Base",
        spread = "Net.ChannelSpread" }) do
        found[key] = _G.Wuber.modules[name] and Ask("Mod", name)
        if not found[key] then return end
    end
    for key, names in pairs({
        channels = { "isName", "isCopy", "Name", "lookDown", "heard", "holds", "tester", "off", "resting", "indexOf",
            "nextAfter", "limit", "skipped", "refuses", "doubting" },
        slots = { "role", "plan" },
        spread = { "tick" },
        base = { "leaveOurs", "joinAsked", "joinAnswered", "waitingJoin", "turnedAway",
            "holdGameNumbers" },
    }) do
        for _, name in ipairs(names) do
            if type(found[key][name]) ~= "function" then return end
        end
    end
    net = found

    Replace(net.channels, "isName", function(name) return not IsOurs(name) and raw.isName(name) end)
    -- Wuber gives up meeting places when the game's limit comes near. It has to
    -- until it is in the channel it speaks on, which gets no place otherwise.
    -- With none of them left that one may have a spare place as well. The last
    -- one stays however full the list is: at two more than there are channels
    -- Wuber neither gives one up nor joins another.
    Replace(net.channels, "limit", function()
        local list, count = List()
        local stops, there = Stops(list), list[_G.Wuber.CHANNEL:lower()]
        if forStops and Extra() and there and stops <= STOPS_LEAST then
            return stops < STOPS_LEAST and raw.limit() + 2 * SPARE or count + 2
        end
        return raw.limit() + math.min(SPARE, Passing(list) + (Extra() and (there or stops == 0) and SPARE or 0))
    end)
    Replace(net.spread, "tick", function()
        forStops = true
        local ok, problem = pcall(raw.tick)
        forStops = false
        if not ok then error(problem, 0) end
    end)
    -- Your own words coming back from another channel say nothing about Wuber's.
    Replace(net.channels, "isCopy", function(name, kind)
        local key = type(name) == "string" and name:lower()
        local copied = key and channels[key] and channels[key].copied
        if copied and GetTime() - copied <= ECHO and key ~= _G.Wuber.CHANNEL:lower() and not net.channels.doubting() then
            return true
        end
        return IsOurs(name) or raw.isCopy(name, kind)
    end)
    -- A name without a side is one Wuber never uses.
    Replace(net.channels, "Name", function(i, side)
        if only and i < only.before and not only[i] then side = "X" end
        return raw.Name(i, side)
    end)
    Replace(net.channels, "lookDown", function(first)
        local ok, started = pcall(LookDown, first)
        if ok then return started end
        return raw.lookDown(first)
    end)
    Replace(net.base, "leaveOurs", function(name, why)
        local key = type(name) == "string" and name:lower()
        if key and CLOSING[why] and held[key] and Extra() and not net.channels.tester() then return true end
        if key and KEEP_PLACE[why] and (held[key] or IsNext(key)) and not net.base.turnedAway(key) then return true end
        if key and held[key] then
            held[key] = nil
            Info(key).wait = GetTime() + TRY_AFTER
        end
        return raw.leaveOurs(name, why)
    end)

    local AddFilter = ChatFrame_AddMessageEventFilter or ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter
    if AddFilter then
        for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" }) do
            AddFilter(event, function(_, _, _, _, _, _, _, _, _, _, base) return IsOurs(Plain(base)) end)
        end
    end

    net.beacons, net.order, net.scale = FindTells()
    -- Wuber takes your last words that came back for what the other drivers
    -- know of you, and those go by its own channel.
    if net.beacons then
        Replace(net.beacons, "OwnEcho", function(fields)
            if not numbers[type(fields) == "table" and tonumber(fields[26])] then return raw.OwnEcho(fields) end
        end)
    end

    -- What Wuber says on its channel goes to the others. It speaks on the one
    -- after its own as well at times.
    hooksecurefunc(C_ChatInfo, "SendAddonMessage", function(prefix, text, kind, target)
        if speaking or prefix ~= _G.Wuber.PREFIX or kind ~= "CHANNEL" or type(text) ~= "string" then return end
        local what = text:match("^([DX])~")
        local _, name = GetChannelName(tonumber(target) or 0)
        name = Plain(name)
        if not what or type(name) ~= "string" then return end
        local key, data = name:lower(), Info(name:lower())
        data.gist, data.all = nil, nil
        if what == "D" then data.gist, data.all = Gist(text) end
        if key == _G.Wuber.CHANNEL:lower() then
            if not word or word.text ~= text then word = { text = text, closed = what == "X", at = GetTime() } end
        else
            data.spoke = what == "D" and GetTime() or nil
        end
    end)

    -- Through a /reload the game keeps you in them.
    local kept = addon.db.wuber.held
    if Reloaded(kept) then
        for _, name in ipairs(kept) do held[name:lower()] = name end
    end
    addon.db.wuber.held = nil
end

--------------------------------------------------------------------------------
-- Joining and leaving
--------------------------------------------------------------------------------

-- The game refuses to let go of a channel in combat and in instances.
local function CanLeave()
    if InCombatLockdown() then return false end
    if not net then return not IsInInstance() end
    return not (net.base.leaveShut and net.base.leaveShut())
end

local function Drop(key)
    leaving[key] = { name = held[key] }
    held[key], due[key] = nil, nil
end

local function Tried(key)
    local data = Info(key)
    data.tries, data.last = data.tries + 1, GetTime()
end

local function Join(key, name)
    try, lastTry = { key = key, name = name, at = GetTime() }, GetTime()
    Tried(key)
    net.base.joinAsked(name)
    JoinTemporaryChannel(name)
    C_Timer.After(1, function() Ask("HideChannel", name) end)
end

local function LeaveDropped(list, count)
    -- After a loading screen the list fills up again bit by bit.
    if count == 0 or GetTime() - loadedAt < SETTLE then return end
    -- Wuber mustn't see those that turned it away: after six of them it speaks
    -- on none at all, while the next one would let it in.
    for key, on in pairs(list) do
        if not on and not leaving[key] and not (try and try.key == key) and raw.isName(key)
            and not net.base.waitingJoin(key) and not IsWubers(key) then
            leaving[key] = { name = key }
        end
    end
    for key, entry in pairs(leaving) do
        if list[key] == nil or IsWubers(key) then
            leaving[key] = nil
        elseif list[key] and CanLeave() and GetTime() - (entry.at or -LEAVE_AGAIN) >= LEAVE_AGAIN then
            entry.at = GetTime()
            LeaveChannelByName(entry.name)
        end
    end
end

local function Refused(key)
    local data = Info(key)
    data.full, data.tried, data.last = true, GetTime(), GetTime()
    addon.db.wuber.refused[key] = time()
end

-- When it last turned you away on any of your logins, by the clock; 0 for never.
local function RefusedAt(key)
    local state = net and Ask("Mod", "Net.Channels").state
    state = type(state) == "function" and state()
    local wubers = type(state) == "table" and type(state.refused) == "table" and tonumber(state.refused[key]) or 0
    return math.max(addon.db.wuber.refused[key] or 0, wubers)
end

local function RefusedLately(key) return time() - RefusedAt(key) < REFUSED end

-- kind: "in", "full" or "locked".
local function Answer(kind)
    local key, name = try.key, try.name
    local data = Info(key)
    try = nil
    net.base.joinAnswered(name, kind ~= "in")
    if kind == "in" then
        held[key], due[key], leaving[key] = name, true, nil
        data.full, data.unheard, data.spoke, data.echoed, data.gist, data.all = nil, nil, nil, nil, nil, nil
        return
    end
    Refused(key)
    if kind == "locked" then data.wait = GetTime() + NO_USE end
    leaving[key] = leaving[key] or { name = name }
end

addon:On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, text, _, _, _, index, base)
    if not net then return end
    local name = Plain(base)
    if not name or name == "" then name = (Plain(text) or ""):gsub("^%d+%.%s*", "") end
    local key = name:lower()
    if not raw.isName(key) then return end
    kind = Plain(kind)
    local ours = try and try.key == key
    if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
        if Plain(index) == 0 then return end
        addon.db.wuber.refused[key] = nil
        if ours then Answer("in") else Info(key).full = nil end
    elseif kind == "NOT_ALLOWED_IN_CHANNEL" or kind == "BANNED" then
        if ours then
            Answer("full")
        else
            Tried(key)
            Refused(key)
        end
    elseif kind == "WRONG_PASSWORD" and ours then
        Answer("locked")
    end
end)

local function CanTry(now)
    return now - loadedAt >= QUIET and CanLeave() and openAt and not net.channels.off() and not net.channels.resting()
        and Ask("OnNetwork") and not Ask("InBattleground") and #net.channels.holds() == 0
        and not net.base.holdGameNumbers()
end

-- The channel to try now: those that didn't turn you away lately come first,
-- then those before Wuber's, which it has tried, then the rest.
local function ToTry(list, now)
    local here = net.channels.indexOf(_G.Wuber.CHANNEL)
    if not here or now - openAt < START then return end
    local best, bestRank
    for i = 1, Extra() and math.max(here, SHOWN) or here do
        local name = net.channels.Name(i)
        local key = name:lower()
        local data = Info(key)
        if i ~= here and list[key] == nil and not IsWubers(key) and now >= (data.wait or 0)
            and now - (data.tried or -TRY_AFTER) >= TRY_AFTER
            and (net.channels.refuses(name) or not net.channels.skipped(name)) then
            local rank = (i < here and 200 or (data.full or RefusedLately(key)) and 300 or 100) + i
            if not best or rank < bestRank then best, bestRank = name, rank end
        end
    end
    return best
end

-- A try may have any place but that of the last meeting place: Wuber gives up
-- the others when it gets full. None takes the place of a channel you're in, as
-- it may be full by the time you want it back.
local function Try(list, count, now)
    local name = ToTry(list, now)
    local room = raw.limit() + SPARE - count - math.max(0, STOPS_LEAST - Stops(list))
    if name and room >= 1 then Join(name:lower(), name) end
end

-- What is held against what the game says, and against what is wanted now.
local function CheckHeld(list, now)
    if now - loadedAt < SETTLE then return end
    local here = net.channels.indexOf(_G.Wuber.CHANNEL)
    for key, name in pairs(held) do
        local data = Info(key)
        if not list[key] then
            held[key], due[key] = nil, nil
        elseif data.unheard and now - data.unheard > ECHO and not IsWubers(key) then
            data.wait = now + NO_USE
            Drop(key)
        elseif not Extra() and (not openAt or here and net.channels.indexOf(name) >= here) then
            if IsWubers(key) then
                -- It asked to leave this one and thinks it did.
                held[key] = nil
                if net.channels.forgetLeave then net.channels.forgetLeave(name) end
            else
                Drop(key)
            end
        end
    end
    -- So that Wuber's own stay when it moves on.
    if openAt and Extra() then
        IsWubers("")
        for key, name in pairs(plan.names) do
            if list[key] then held[key] = held[key] or name end
        end
    end
end

--------------------------------------------------------------------------------
-- Speaking and listening
--------------------------------------------------------------------------------

local function LastOf(...) return (select(select("#", ...), ...)) end

-- Whether a channel gets a message now. gist and all: what riders are to know,
-- nil once you closed, which only those hear that you spoke on.
local function Wants(key, gist, all, now)
    local data = Info(key)
    if not gist then
        due[key] = nil
        return data.spoke ~= nil
    end
    if due[key] then return true end
    if data.word ~= word then -- your Wuber has spoken since
        if data.all ~= all or not news.sure or not data.spoke or now - data.spoke >= RENEW then return true end
        data.word = word
    end
    if not news.sure then return false end
    if data.spoke and now - data.spoke >= REMIND then return true end
    return data.gist ~= gist and now - news.at >= CALM and HasRoom(key, now)
end

-- Tells one more channel what riders are to know of you, first where one asked.
local function Speak(now)
    local count = _G.Wuber.net and _G.Wuber.net.chanThrottled or 0
    if count ~= throttles then throttles, nextWord = count, now + THROTTLED end
    if not word then return end
    local text, gist, all = word.text, nil, nil
    if not word.closed then
        local current = Current()
        if current == false then return end -- you closed, which Wuber says next
        text = current or text
        gist, all = Gist(text)
        if not news or news.gist ~= gist then news = { gist = gist, at = now, room = {}, look = {}, tries = {} } end
        news.sure = current ~= nil
        for _, data in pairs(channels) do
            data.oldAt = data.gist and data.gist ~= gist and (data.oldAt or now) or nil
        end
    end
    -- Wuber may have no room on its channel for longer than that, but what is
    -- made here is of this moment.
    if now < nextWord or now - word.at > STALE and not (gist and news.sure) then return end
    if C_ChatInfo.InChatMessagingLockdown and Plain(C_ChatInfo.InChatMessagingLockdown()) then return end
    local best, bestAt
    for key, name in pairs(held) do
        local wubers = IsWubers(key)
        if key == _G.Wuber.CHANNEL:lower() or wubers and not Extra() then
            due[key] = nil
        -- What comes back on a channel Wuber tests has to be Wuber's own.
        elseif (not wubers or not net.channels.doubting() and #net.channels.holds() == 0) and Wants(key, gist, all, now) then
            local data = Info(key)
            local rank = (data.asked and now - data.asked < ECHO and 0 or 1000) + (net.channels.indexOf(name) or 0)
            if not best or rank < bestAt then best, bestAt = key, rank end
        end
    end
    local index = best and GetChannelName(held[best])
    if not index or index == 0 then return end
    if gist and news.sure then
        text = Numbered(text)
        if not text then -- from now on Wuber's words are repeated
            net.beacons = nil
            return
        end
    end
    nextWord = now + SEND_EVERY
    speaking = true
    local ok, result = pcall(function()
        return LastOf(C_ChatInfo.SendAddonMessage(_G.Wuber.PREFIX, text, "CHANNEL", index))
    end)
    speaking = false
    if not ok then error(result, 0) end
    if result == 3 or result == 8 or result == 11 then -- too many, or none taken now
        nextWord = now + (result == 11 and SEND_EVERY or THROTTLED)
        return
    end
    due[best] = nil
    local data = Info(best)
    data.unheard = data.unheard or now
    data.spoke = not word.closed and now or nil
    data.gist, data.all, data.word = gist, all, word
    data.copied = IsWubers(best) and now or nil
end

-- The channel a rider was heard on, and whether you're there only for the extra
-- channels. Of several one of Wuber's own counts, as they'd have come anyway.
local function Origin(rider, now)
    local best, bestOwn, bestAt
    for key, data in pairs(channels) do
        local at = data.players[rider]
        if at and now - at <= ORIGIN then
            local own = key == STOP or IsWubers(key)
            if not best or own and not bestOwn or own == bestOwn and at > bestAt then
                best, bestOwn, bestAt = key, own, at
            end
        end
    end
    return best, best ~= nil and not bestOwn
end

local function From(key)
    local from = addon.db.wuber.from
    from[key] = from[key] or { requests = 0, rides = 0 }
    return from[key]
end

addon:On("CHAT_MSG_ADDON", function(prefix, text, kind, sender, _, _, index, name)
    local channelsOf = Walk()
    if not channelsOf or Plain(prefix) ~= Source().PREFIX then return end
    kind, text, sender, name = Plain(kind), Plain(text), Plain(sender), Plain(name)
    if not text or not sender then return end
    local who, now = Ask("Key", sender), GetTime()
    if not who then return end
    if kind == "WHISPER" then
        -- A request, sent once more when it stays without an answer.
        local id = text:match("^R~[^~]*~([^~]+)")
        if not id or requests[who] and requests[who].id == id then return end
        local key, extra = Origin(who, now)
        requests[who] = { id = id, at = now, key = key, extra = extra, standing = Wuber.standing }
        if key then From(key).requests = From(key).requests + 1 end
        return
    end
    if kind ~= "CHANNEL" then return end
    if not name or name == "" then name = select(2, GetChannelName(Plain(index) or 0)) end
    local key = name and name:lower() or ""
    if key:find("^" .. STOP) then
        key = STOP
    elseif not (net and raw.isName(key) or not net and channelsOf.indexOf(key)) then
        return
    end
    local data = Info(key)
    if text:find("^[DX]~") then
        data.lines[#data.lines + 1] = { who = who, at = now }
        if #data.lines > MOST_LINES then table.remove(data.lines, 1) end
    end
    if who == Wuber.Me() then
        data.unheard, data.echoed = nil, now
        return
    end
    data.players[who], data.heard = now, now
    if text:find("^D~") then data.drivers[who] = now end
    if text:find("^Q~") then
        local drivers = Source().drivers
        if not (type(drivers) == "table" and drivers[who]) then data.asks[who] = now end
        data.asked = now
        if held[key] and word and not word.closed then due[key] = true end
    end
end)

-- The channel this rider's last request came from, as a word; nil when unknown.
function Wuber:From(rider)
    local request = requests[rider]
    if not request or not request.key then return nil end
    return self.ChannelWord(request.key), request.extra
end

-- The channels a rider was heard on lately, as words: first the one their request
-- counts for. Empty for somebody who only whispered.
function Wuber:ChannelsOfRider(rider)
    local walk, found, out, now = Walk(), {}, {}, GetTime()
    if not walk then return out end
    local request = requests[rider]
    local own = request and request.key or Origin(rider, now)
    local latest = 0
    for _, data in pairs(channels) do latest = math.max(latest, data.players[rider] or 0) end
    for key, data in pairs(channels) do
        local at = data.players[rider]
        if key ~= own and at and now - at <= ORIGIN and latest - at <= ALSO then
            found[#found + 1] = { key = key, at = key ~= STOP and walk.indexOf(key) or math.huge }
        end
    end
    table.sort(found, function(a, b) return a.at < b.at end)
    if own then table.insert(found, 1, { key = own }) end
    for i, channel in ipairs(found) do out[i] = Wuber.ChannelWord(channel.key) or "Stop" end
    return out
end

--------------------------------------------------------------------------------
-- Riders with and without extra channels
--------------------------------------------------------------------------------

local rides, paidAt -- how many were in Wuber's log at the last look, and when the last was paid

-- One more rider paid; nil for one whose name isn't known.
local function CountRide(key)
    local tally, waits = addon.db.wuber.tally[Extra() and "with" or "without"], addon.db.wuber.waits
    local standings = addon.db.wuber.standings
    tally.riders = tally.riders + 1
    waits[#waits + 1], waits.now = waits.now, 0
    if #waits > WAITS then table.remove(waits, 1) end
    local request = key and requests[key]
    local standing = standings[request and request.standing or Wuber.standing]
    if standing then standing.riders = standing.riders + 1 end
    if request and request.key then
        From(request.key).rides = From(request.key).rides + 1
        local origin = addon.db.wuber.origin
        origin.own = origin.own + (request.extra and 0 or 1)
        origin.extra = origin.extra + (request.extra and 1 or 0)
    end
end

-- One more second in which riders could book you.
local function CountTime()
    local state, waits = Wuber.mine and Wuber.mine.state, addon.db.wuber.waits
    if Wuber:Busy() or state ~= "open" and state ~= "busy" then return end
    local tally = addon.db.wuber.tally[Extra() and "with" or "without"]
    tally.seconds, waits.now = tally.seconds + 1, waits.now + 1
    local standing = addon.db.wuber.standings[Wuber.standing]
    if standing then standing.seconds = standing.seconds + 1 end
end

local function Tally()
    local drive = type(WuberDB) == "table" and WuberDB.drive
    local log = type(drive) == "table" and type(drive.log) == "table" and drive.log.rides
    local count = type(log) == "table" and #log or 0
    local first, last = rides and rides + 1 or count + 1, count > 0 and tonumber(tostring(log[count]):match("^%d+")) or 0
    -- A log that is full loses its first line for every new one.
    if rides == count and last > (paidAt or last) then first = count end
    for i = first, count do
        -- When, copper, the rider and more.
        local rider = tostring(log[i]):match("^%d+,%d+,([^,]+)")
        CountRide(rider and Ask("Key", rider))
    end
    rides, paidAt = count, last
    CountTime()
end

addon:Listen("SUMMONS_PAID", function(ride) CountRide(ride.key) end)

--------------------------------------------------------------------------------
-- For the panel
--------------------------------------------------------------------------------

-- "Ride" of WuberRideA, "Ride2" of WuberRideA2.
function Wuber.ChannelWord(name)
    local word, round = name:match("^[Ww]uber(%a-)[AaHhXx](%d*)$")
    if name:lower():find("^" .. STOP) or not word or word == "" then return nil end
    return word:sub(1, 1):upper() .. word:sub(2) .. round
end

-- For how long riders on a channel have been going by something that is over, in
-- seconds; nil when they don't.
local function OldFor(key, now)
    local since = Info(key).oldAt
    return since and not (word and word.closed) and now - since or nil
end

-- The channels around the one you speak on, or without Wuber the first of its
-- list: { name, word, state, stuck, trying,
-- tries, tried, old, echoed, players, asks, requests, rides }, state being "speaking",
-- "in", "full" or "out", old see OldFor, echoed how long ago your words came back from there. A stuck one can't be tried again before
-- you log in anew. Nil when Wuber's channels can't be changed. Second, how many
-- players are active on those you're in, each counted once.
function Wuber:Channels()
    local walk, stand, now = Walk(), self.stand, GetTime()
    if not walk then return nil end
    local here = net and walk.indexOf(_G.Wuber.CHANNEL) or 1
    local list, out = List(), {}
    local everyone, active = {}, 0
    local first = math.max(1, here + 2 - SHOWN)
    for i = first, first + SHOWN - 1 do
        local name = walk.Name(i)
        local key = name:lower()
        local data = Info(key)
        local players, asks = 0, 0
        for player, at in pairs(data.players) do
            if now - at > ORIGIN then
                data.players[player] = nil
            elseif now - at <= HEARD then
                players = players + 1
                if list[key] and not everyone[player] then everyone[player], active = true, active + 1 end
            end
        end
        for player, at in pairs(data.asks) do
            if now - at > HEARD then data.asks[player] = nil else asks = asks + 1 end
        end
        local state = "out"
        if list[key] then
            local speaks = i == here or data.echoed and now - data.echoed < SPOKEN
            if stand then speaks = walk.Speaks(i) end
            state = not closedAt and speaks and "speaking" or "in"
        elseif list[key] == false or data.full or walk.refuses(name) then
            state = "full"
        end
        local counts, refusedAt, post = addon.db.wuber.from[key], RefusedAt(key), stand and list[key] and walk.Post(i) or nil
        local from, till
        if stand and list[key] then from, till = walk.Next(i) end
        out[#out + 1] = {
            name = name,
            word = Wuber.ChannelWord(name) or name,
            state = state,
            stuck = list[key] == false,
            trying = try ~= nil and try.key == key or stand ~= nil and walk.Trying(i),
            tries = data.tries,
            tried = data.last or refusedAt > 0 and now - (time() - refusedAt) or nil,
            old = state == "speaking" and OldFor(key, now) or nil,
            echoed = list[key] and data.echoed and now - data.echoed or nil,
            posted = post and post.at and now - post.at or nil, -- seconds since an offer of yours went out there ...
            failed = post and post.failed and now - post.failed or nil, -- ... and since one failed
            why = post and post.why or nil,
            from = from, till = till, -- when your last offer went out there, and when the next one does
            players = players,
            asks = asks,
            requests = counts and counts.requests or 0,
            rides = counts and counts.rides or 0,
        }
    end
    return out, active
end

-- The channels a driver was heard on in the last minutes, as words in Wuber's
-- order, and the one their own Wuber names as theirs, which it also does in a
-- whisper and for a channel you aren't in. All Stops are one.
function Wuber:ChannelsOf(key)
    local walk, found, out, now = Walk(), {}, {}, GetTime()
    if not walk then return out end
    for name, data in pairs(channels) do
        local at = key == Wuber.Me() and data.echoed or data.drivers[key]
        if at and now - at < LISTED then
            local place = name ~= STOP and walk.indexOf(name)
            found[#found + 1] = { word = Wuber.ChannelWord(name) or "Stop", at = place or math.huge }
        end
    end
    local driver = key ~= Wuber.Me() and Source().drivers[key]
    local own = driver and not driver.told and tonumber(driver.speaksOn)
    local word = own and Wuber.ChannelWord(walk.Name(own) or "")
    for _, channel in ipairs(found) do
        if channel.at == own then word = nil end
    end
    if word then found[#found + 1] = { word = word, at = own } end
    table.sort(found, function(a, b) return a.at < b.at end)
    for i, channel in ipairs(found) do out[i] = channel.word end
    return out
end

-- The other drivers at your place on a channel, by its word, in the list's order.
function Wuber:DriversOn(word)
    local out = {}
    for _, row in ipairs(self.rows or {}) do
        for _, channel in ipairs(not row.mine and row.channels or {}) do
            if channel == word then out[#out + 1] = row end
        end
    end
    return out
end

-- How many of the game's channels you're in, and how many it allows.
function Wuber:ChannelCount()
    return (select(2, List())), (net and raw.limit() or 18) + 2
end

-- "Trade" of "Trade - City", and a community's own name.
local function Label(name)
    if name:lower():find("^community:") then
        local Resolve = ChatFrame_ResolveChannelName or ChatFrameUtil and ChatFrameUtil.ResolveChannelName
        local ok, club = pcall(Resolve or tostring, name)
        return ok and type(club) == "string" and club ~= name and club or "Community"
    end
    return (name:gsub("%s+%-%s.*$", ""))
end

-- [the first word of a channel of the game's own, in lower case] = true. The
-- game names only those there are where you stand, hence the English ones.
local games = { general = true, trade = true, tradelocal = true, services = true, localdefense = true,
    worlddefense = true, lookingforgroup = true, guildrecruitment = true }

local function IsGames(name)
    for _, own in ipairs(EnumerateServerChannels and { EnumerateServerChannels() } or {}) do
        games[own:lower():match("^%S+") or ""] = true
    end
    return games[name:lower():match("^%S+") or ""] == true
end

-- All in the game's list as { index, name, label, kind, word, off, full }, kind
-- being "wuber", "stop", "community" or "chat". off: it is switched off, its
-- number is no good then. Trade is so outside of cities; one that isn't the
-- game's own has turned you away (full) and can't be left.
local function ReadChat(...)
    local out = {}
    for i = 1, select("#", ...), 3 do
        local index, name, off = select(i, ...)
        index, name = Plain(index), Plain(name)
        if type(name) == "string" and type(index) == "number" then
            local key, off = name:lower(), Plain(off) == true
            out[#out + 1] = {
                index = index,
                name = name,
                label = Label(name),
                kind = key:find("^" .. STOP) and "stop" or key:find("^wuber") and "wuber"
                    or key:find("^community:") and "community" or "chat",
                word = Wuber.ChannelWord(name),
                off = off,
                full = off and not IsGames(name),
            }
        end
    end
    return out
end

local function FindChat(label)
    for _, channel in ipairs(ReadChat(GetChannelList())) do
        if channel.label == label and channel.kind == "chat" then return channel end
    end
end

local asked = {} -- [label] = { join, at, byName }: what a click asked of the game and it hasn't done
local stuck = {} -- [label] = true: switched off, and the game didn't let go of it

-- The same, and those you left here with away = true. busy: a click on it isn't
-- through yet; stuck: it can't be left while it is switched off.
function Wuber:ChatChannels()
    local out, there = ReadChat(GetChannelList()), {}
    for _, channel in ipairs(out) do
        channel.busy, channel.stuck = asked[channel.label] ~= nil, stuck[channel.label]
        there[channel.label] = true
    end
    for label in pairs(addon.db.wuber.left) do
        if not there[label] then
            out[#out + 1] = { label = label, kind = "chat", away = true, busy = asked[label] ~= nil }
        end
    end
    return out
end

-- Whether the game lets you leave a channel now; if not, "combat" or "instance".
function Wuber:CanLeaveChannels()
    if InCombatLockdown() then return false, "combat" end
    if Walk() and not CanLeave() then return false, "instance" end
    return true
end

-- By its number, as /leave does, and if that changes nothing by its name.
function Wuber:LeaveChannel(channel)
    local now = FindChat(channel.label)
    if not now or asked[now.label] or not self:CanLeaveChannels() then return end
    asked[now.label] = { at = GetTime() }
    LeaveChannelByName(tostring(now.index))
end

function Wuber:RejoinChannel(channel)
    if asked[channel.label] then return end
    asked[channel.label] = { at = GetTime(), join = true }
    JoinPermanentChannel(channel.label, nil, DEFAULT_CHAT_FRAME:GetID())
    local Show = ChatFrame_AddChannel or DEFAULT_CHAT_FRAME.AddChannel
    if Show then pcall(Show, DEFAULT_CHAT_FRAME, channel.label) end
end

-- What came of the clicks.
local function CheckAsked(now)
    local left = addon.db.wuber.left
    for label, ask in pairs(asked) do
        local channel = FindChat(label)
        if ask.join and channel then
            asked[label], left[label] = nil, nil
        elseif not ask.join and not channel then
            asked[label], left[label] = nil, true
        elseif now - ask.at >= ASKED then
            asked[label] = nil
            if channel and channel.off then stuck[label] = true end
            UIErrorsFrame:AddMessage((ask.join and "Can't join %s" or "Can't leave %s"):format(label), 1, 0.3, 0.3)
        elseif channel and not ask.byName and now - ask.at >= ASKED / 2 and CanLeave() then
            ask.byName = true
            LeaveChannelByName(channel.name)
        end
    end
    -- The game may let go of it later, or switch it on again.
    for label in pairs(stuck) do
        local channel = FindChat(label)
        if not channel then left[label] = true end
        if not channel or not channel.off then stuck[label] = nil end
    end
    for label in pairs(left) do
        if not asked[label] and FindChat(label) then left[label] = nil end
    end
end

function Wuber:SetExtra(on) addon.db.wuber.extra = on end

-- The riders who paid and the seconds you were open, with extra channels turned
-- on or off.
function Wuber:Rides(with)
    local tally = addon.db.wuber.tally[with and "with" or "without"]
    return tally.riders, tally.seconds
end

-- The same while your price stood like that against the others', see Standing in
-- Wuber.lua. A rider counts to how it stood when they asked.
function Wuber:RidesWhile(standing)
    local tally = addon.db.wuber.standings[standing]
    return tally.riders, tally.seconds
end

-- The seconds you've been open since the last rider who paid, how long it took on
-- average between the last ones, how often chance alone brings a wait as long as
-- this one, and whether that is so seldom that something else may be behind it.
-- Only the first until enough riders came. Riders come independently of each
-- other, so the waits are spread like those for the next raindrop.
function Wuber:Wait()
    if not Walk() then return nil end
    local waits, sum = addon.db.wuber.waits, 0
    for _, wait in ipairs(waits) do sum = sum + wait end
    if #waits < LEAST_WAITS or sum == 0 then return waits.now end
    local average = sum / #waits
    -- The average of a few waits isn't exact, which this makes up for.
    local every = average * (1 + waits.now / sum) ^ #waits
    return waits.now, average, every, every > RARE
end

-- The rides that came through extra channels, and all whose channel is known.
function Wuber:RidesFromExtra()
    local origin = addon.db.wuber.origin
    return origin.extra, origin.extra + origin.own
end

--------------------------------------------------------------------------------
-- Every second
--------------------------------------------------------------------------------

local function Tick()
    local now = GetTime()
    if net.channels.tester() then
        openAt, closedAt = openAt or now, nil
    else
        closedAt = closedAt or now
        if now - closedAt >= BREAK then openAt = nil end
    end
    Tally()
    local list, count = List()
    CheckHeld(list, now)
    if count > 0 and now - loadedAt >= SETTLE then CheckAsked(now) end
    local canTry = not closedAt and now - lastTry >= TRY_EVERY and CanTry(now) and true or false
    LeaveDropped(list, count)
    Speak(now)
    if try then
        if now - try.at >= ANSWER then Answer(list[try.key] and "in" or "full") end
    elseif canTry then
        Try(list, count, now)
    end
end

local function TickAlone()
    if select(2, List()) > 0 and GetTime() - loadedAt >= SETTLE then CheckAsked(GetTime()) end
    CountTime()
end

-- Closing ends a busy of your own, so one you forgot costs no riders the next time.
local function EndBusy()
    if busy and GetTime() - loadedAt >= SETTLE and not Ask("Drive.Selling") then Wuber:SetBusy(false) end
end

addon:Listen("DB_READY", function()
    InstallBusy()
    Install()
end)
addon:On("PLAYER_ENTERING_WORLD", function() loadedAt = GetTime() end)
addon:Listen("LOGIN", function()
    InstallBusy()
    Install()
    if canBusy then C_Timer.NewTicker(1, EndBusy) end
    if net then C_Timer.NewTicker(1, Tick) elseif not addon.Summons:Blocked() then C_Timer.NewTicker(1, TickAlone) end
    if Reloaded(addon.db.wuber.onChannels) then HearAgain(addon.db.wuber.onChannels) end
    addon.db.wuber.onChannels = nil
end)
addon:On("PLAYER_LOGOUT", function()
    addon.db.wuber.busy = busy and { guid = UnitGUID("player"), at = time() } or nil
    if canBusy then addon.db.wuber.sent.at = time() end
    if Walk() then
        local heard = Heard()
        heard.guid, heard.at = UnitGUID("player"), time()
        addon.db.wuber.onChannels = heard
    end
    if not next(held) then return end
    local kept = { guid = UnitGUID("player"), at = time() }
    for _, name in pairs(held) do kept[#kept + 1] = name end
    addon.db.wuber.held = kept
end)
