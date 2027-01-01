-- Riders without any addon: they whisper you, and you post what you sell in a
-- chat channel. The game lets addons post there only by a click, so that is a
-- button's (UI/SummonsWindow.lua).

local _, addon = ...
local Summons = addon.Summons
local Plain, Key, Person = Summons.Plain, Summons.Key, Summons.Person

local POST_AGAIN = 30        -- seconds until you can post once more
local MOST = 255             -- letters of a line
local GROUPED_AGAIN = 60     -- seconds until they hear once more that they're in a group

-- A whisper of nothing but one of these is a request for sure, and so is one with
-- a word of the second list, unless a word of the third says it is about something
-- else, or they name a lower price. Then you decide.
local SURE = {}
for word in ("inv invite summon summ sum port tp + 123"):gmatch("%S+") do
    SURE[word], SURE[word .. " pls"], SURE[word .. " please"] = true, true, true
end
local WORDS = {}
for word in ("inv invite summon summons summ sum port portal tp lift ride"):gmatch("%S+") do WORDS[word] = true end
local ELSE = {}
for word in ("how much cost price where when who why boost quest dungeon raid tank heal healer dps guild not dont don't no later wait there already got"):gmatch("%S+") do
    ELSE[word] = true
end
local ENOUGH = {}
for text in ("nvm,nevermind,never mind,cancel,no thanks,no ty,found one,got one"):gmatch("[^,]+") do ENOUGH[text] = true end

local net = {}
local postedAt = -POST_AGAIN

-- Whether these words may ask for a summon; second, whether they do for sure.
local function Asks(text)
    local asks, clear = false, true
    -- Their thanks, or somebody who sells as well.
    if text:find("^ty%f[%A]") or text:find("^thx") or text:find("^thank") or text:find("wts") or text:find("sell") then
        return false, false
    end
    for word in text:gmatch("[%a%+']+") do
        if WORDS[word] then asks = true elseif ELSE[word] then clear = false end
    end
    local gold, silver = text:match("(%d+)%s*g%s*(%d*)")
    local offer = gold and tonumber(gold) * 10000 + (tonumber(silver) or 0) * 100
    return asks, clear and (not offer or offer >= addon.db.summons.price)
end

-- The place they name: "wtb summon to everlook for 1g 50s" is what riders' Wuber
-- whispers, "summon everlook" what this addon does.
local function PlaceIn(words)
    local place = words:match("summon to (.+)") or words:match("^summon (.+)")
    return place and strtrim((place:gsub(" for %d.*", ""):gsub(" from .*", ""):gsub(" pl[sz]$", ""):gsub(" please$", "")))
end

addon:On("CHAT_MSG_WHISPER", function(text, sender)
    if not Summons:IsOpen() and not Summons:Late() then return end
    text, sender = Plain(text), Plain(sender)
    local key = Key(sender)
    if type(text) ~= "string" or not key then return end
    local words = strtrim(text:lower():gsub("[%.!%?]+", ""))
    local asks, sure = Asks(words)
    if ENOUGH[words] then
        Summons:Cancelled(net, key)
    elseif SURE[words] or asks or sure and Summons:IsAway(key) then
        -- Whoever had to leave a group first may say anything ("ok left"), and
        -- whoever is in yours already only talks.
        local ride = Summons:Ride(key)
        if ride and ride.state ~= "paid" and ride.state ~= "asks" and ride.state ~= "invited" then
            ride.said = text
            addon:Fire("SUMMONS")
            return
        end
        Summons:Request(net, { key = key, name = Person(sender), address = sender, said = text, place = PlaceIn(words),
            sure = SURE[words] or sure or Summons:IsAway(key) })
    end
end)

local function Whisper(ride, text)
    if not InCombatLockdown() then pcall(C_ChatInfo.SendChatMessage, text, "WHISPER", nil, ride.address) end
end

function net:Grouped(ride)
    if GetTime() - (ride.grouped or -GROUPED_AGAIN) < GROUPED_AGAIN then return end
    ride.grouped = GetTime()
    Whisper(ride, "you're in a group, leave it and i'll invite you")
end

function net:Queue(ride, position)
    if ride.told then return end
    ride.told = true
    Whisper(ride, ("full right now, you're number %d, i'll invite you"):format(position))
end

--------------------------------------------------------------------------------
-- Posting
--------------------------------------------------------------------------------

-- The chat channels you can post in: { number, name }, without those addons use.
function net:Channels()
    local out, list = {}, { GetChannelList() }
    for i = 1, #list, 3 do
        local number, name, off = Plain(list[i]), Plain(list[i + 1]), Plain(list[i + 2])
        if type(name) == "string" and not off and not name:lower():find("^wuber") then
            out[#out + 1] = { number = number, name = name, short = name:match("^(.-) %- ") or name }
        end
    end
    return out
end

-- The one you picked, by its name without the zone.
function net:Channel()
    local pick = addon.db.summons.post
    for _, channel in ipairs(self:Channels()) do
        if channel.short == pick then return channel end
    end
end

function net:PostWait() return math.max(0, math.ceil(postedAt + POST_AGAIN - GetTime())) end

-- Only from a click.
function net:Post()
    local channel = self:Channel()
    if not channel or self:PostWait() > 0 then return end
    local text = Summons:Fill(addon.db.summons.texts.advert):sub(1, MOST)
    if text == "" then return end
    postedAt = GetTime()
    pcall(C_ChatInfo.SendChatMessage, text, "CHANNEL", nil, channel.number)
end

Summons:AddNet("chat", net)
Summons.Chat = net
