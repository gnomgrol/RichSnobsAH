-- The Wuber panel, docked to the side of Wuber's window and shown with it.
-- Without Wuber the summons window has all of it (UI/SummonsPages.lua), which takes
-- some of the words and colors from here. The panel shows the
-- drivers at your place in the order riders get them, with the riders each has,
-- the channel they were heard on, the rides they do an hour and what they ask;
-- whether you share riders with the cheapest, until when an older price counts,
-- which places not to go back to, how long your last ride is ago (red when
-- chance hardly explains so long a wait, the tooltip has more on that), and the
-- time until you're AFK. The big button sets your price to the cheapest other
-- driver's, up or down. A click on a driver opens a menu to take their price,
-- or to whisper them to come up to yours. The row's tooltip has the rest of
-- what their Wuber says. Under the list everyone in your group who isn't of
-- your crew has a tag in their class color, with the channel their request came
-- from. Then come all rides an hour at your place and how many are yours. The
-- button at the top, or /rsah places, opens a window with every place: the last
-- hour, or all kept from the last days or ever, with each hour of the day
-- colored by the column sorted by. Then come Wuber's channels
-- (WuberChannels.lua), green where you speak, gold where you're only in, red
-- where you were turned away, with a white border during a try. Their tooltips
-- have the other drivers at your place who are on them, with prices. The box beside
-- them has how many of the game's 20 channels are taken; a click on it lists
-- them all, to leave some and make room. Then come the rides an hour with extra
-- channels on and off. The button beside the alerts marks you as busy, which
-- Wuber does by itself only with the box under it ticked. The X hides the
-- panel; a button at the top of Wuber's selling page or of the summons window
-- then brings it back, as /rsah wuber does.

local _, addon = ...
local UI = addon.UI
local Wuber = addon.Wuber

local WIDTH, HEIGHT = 406, 576
local GAP = 12 -- past the phone Wuber draws around its window
local BELOW = 27 -- the same under it, where the phone is thicker
local ROW_HEIGHT = 20

local NOTICE_TOP = 50
local HEADS_TOP = 54
local LIST_TOP = 70

local TAG_HEIGHT = 24
local TAG_GAP = 6
local TAG_ROWS = 4 -- enough for a full party, however long the names are
local TAGS_BOTTOM = 252

local CHIP_WIDTH, CHIP_HEIGHT = 38, 18
local CHIP_GAP = 2
local CHIPS_IN_ROW = 6
local CHIPS_TOP = 174 -- of the upper row, from the panel's bottom

local CHAT_WIDTH, CHAT_ROW = 250, 20

local OLD = 20 -- seconds a channel may take to tell riders something new

local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GRAY = { 0.5, 0.5, 0.5 }
local GREEN = { 0.25, 0.9, 0.25 }
local RED = { 1, 0.3, 0.3 }

local panel

-- The window the panel is at, nil before it is made and without Wuber.
local function Host() return not Wuber.stand and WuberFrame or nil end

-- "3:05"
local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function Line(left, right)
    GameTooltip:AddDoubleLine(left, right, 1, 0.82, 0, 1, 1, 1)
end

-- "4.2" or "16", and "?" while too little was heard to tell.
local function Rate(perHour)
    return perHour and (perHour > 0 and perHour < 9.95 and "%.1f" or "%.0f"):format(perHour) or "?"
end

local function OnRowEnter(row)
    local data = row.data
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.name)
    Line("Price", addon.Money(data.price, true))
    if data.order > data.price then
        local wait = data.settles and (" for " .. Clock(data.settles - GetTime())) or ""
        Line("Some riders rank at", addon.Money(data.order, true) .. wait)
    end
    if data.was then
        Line("Before", ("%s, until %s ago"):format(addon.Money(data.was, true), addon.Age(GetTime() - data.changed)))
    end
    if data.hour then Line("WUBER HOUR", "listed first") end
    if data.state == "open" or data.state == "busy" then
        Line("Riders ahead or in line", data.told and "unknown" or tostring(data.riders))
        if data.seats then Line("Free seats", tostring(data.seats)) end
    end
    if data.summon then Line("Usual summon", data.summon .. " s") end
    if data.rides and data.seconds >= 60 then
        Line("Rides here", ("%d in %d min"):format(data.rides, math.floor(data.seconds / 60)))
    end
    if data.summons then Line("Total rides", BreakUpLargeNumbers(data.summons)) end
    if #data.channels > 1 then Line("Channels", table.concat(data.channels, ", ")) end
    if data.heard then Line("Last heard", addon.Age(GetTime() - data.heard) .. " ago") end
    if data.version then Line("Wuber", data.version) end
    if data.note then GameTooltip:AddLine(data.note, 1, 1, 1, true) end
    if data.told then GameTooltip:AddLine("Known from other players only", 0.7, 0.7, 0.7, true) end
    if data.shares then GameTooltip:AddLine("Shares riders evenly", 0.25, 0.9, 0.25) end
    if not data.mine then
        GameTooltip:AddLine(Wuber:AskBlock(data) and "Click to match them" or "Click to match them or ask them to go up",
            0.6, 0.8, 1)
    end
    GameTooltip:Show()
end

-- The menu belongs to the panel, as the rows are rebuilt every few seconds.
local function OnRowClick(row)
    local data = row.data
    if not data or data.mine then return end
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(panel, function(_, root)
        root:CreateTitle(data.name)
        local mine, price = Wuber.mine, data.price
        local differs = mine ~= nil and mine.price ~= price
        root:CreateButton(differs
            and ("%s your price to %s"):format(price < mine.price and "Lower" or "Raise", addon.Money(price, true))
            or mine and "Match: you ask the same" or "Match: your price isn't known", function()
            Wuber:Match(price)
        end):SetEnabled(differs)
        local why = Wuber:AskBlock(data)
        local ask = root:CreateButton(why and ("Ask to go up: %s"):format(why)
            or ("Ask to go up to %s"):format(addon.Money(Wuber.mine.price, true)), function()
            Wuber:AskUp(data.key)
        end)
        ask:SetEnabled(not why)
        if not why then
            ask:SetTooltip(function(tooltip)
                tooltip:AddLine("Whispers them:")
                tooltip:AddLine(Wuber:AskText(data), 1, 1, 1, true)
            end)
        end
    end)
end

local function InitRow(row)
    if row.initialized then return end
    row.initialized = true
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.price = UI.Text(row, nil, "RIGHT")
    row.price:SetWidth(96)
    row.price:SetPoint("RIGHT", -4, 0)
    row.perHour = UI.Text(row, nil, "RIGHT")
    row.perHour:SetWidth(46)
    row.perHour:SetPoint("RIGHT", row.price, "LEFT", -4, 0)
    row.channel = UI.Text(row, nil, "RIGHT")
    row.channel:SetWidth(58)
    row.channel:SetPoint("RIGHT", row.perHour, "LEFT", -4, 0)
    row.riders = UI.Text(row, nil, "RIGHT")
    row.riders:SetWidth(46)
    row.riders:SetPoint("RIGHT", row.channel, "LEFT", -4, 0)
    row.name = UI.Text(row)
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row.riders, "LEFT", -4, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", OnRowEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

-- Your row is gold, and a price that shares riders is green. Riders shows how
-- many an open driver has (? when known from other players only), else that
-- they take none. Of several channels the first shows, and how many more.
local function UpdateRow(row, data)
    InitRow(row)
    row.data = data
    local open = data.state == "open"
    row.name:SetText(data.name)
    row.name:SetTextColor(unpack(data.mine and GOLD or open and WHITE or GRAY))
    row.riders:SetText(open and (data.told and "?" or data.riders > 0 and data.riders or "-") or data.state or "...")
    row.riders:SetTextColor(unpack(open and WHITE or GRAY))
    local more = #data.channels - 1
    row.channel:SetText((data.channels[1] or "?") .. (more > 0 and (" |cff808080+%d|r"):format(more) or ""))
    row.channel:SetTextColor(unpack(open and WHITE or GRAY))
    row.perHour:SetText(Rate(data.perHour))
    row.perHour:SetTextColor(unpack(data.perHour and open and WHITE or GRAY))
    row.price:SetText(addon.Money(data.price, true))
    row.price:SetTextColor(unpack(data.shares and GREEN or open and WHITE or GRAY))
end

-- What riders see of you, and its color.
local function StateText()
    local mine = Wuber.mine
    if not mine then return "Not set up in Wuber on this character", GRAY end
    if mine.state == "closed" then return "Not advertising", GRAY end
    if mine.state == "paused" then
        if mine.manual then return "You're paused: nobody can book you", RED end
        if mine.roaming then
            local left = mine.roaming - GetTime()
            return "Paused for roaming: " .. (left > 0 and Clock(left) .. " left" or "ends soon"), RED
        end
        if Wuber:PausedAFK() then return "Paused by Wuber: you're AFK", RED end
        return "Paused by Wuber: away, or crew or shards short", RED
    end
    if mine.state == "busy" then
        if mine.lastRide then return "Closing: no new riders", RED end
        return "Busy: direct requests only", RED
    end
    if mine.state ~= "open" then
        return Wuber.stand and "No channel joined" or "Not listed: crew short or no summoning spot", RED
    end
    if mine.shares then
        local others = Wuber.sharing - 1
        if Wuber.ahead then
            local rest = others > 0 and (" and %d %s"):format(others, others == 1 and "other" or "others") or ""
            return "WUBER HOUR goes first, then you" .. rest, WHITE
        end
        if others == 0 then return "Riders get you first", GREEN end
        return ("You share riders evenly with %d %s"):format(others, others == 1 and "other" or "others"), GREEN
    end
    if mine.seats == 0 then return "Group full: other drivers go first", WHITE end
    if mine.riders > 0 then return "Free drivers go first while you have riders", WHITE end
    if Wuber.limit and mine.price > Wuber.limit then
        local on, of = Wuber:SharedOn()
        if on > 0 then return ("You share riders on %s channels"):format(on < of and ("%d of %d"):format(on, of) or "all"), WHITE end
        return ("Lower to %s to share riders"):format(addon.PlainMoney(Wuber.share)), RED
    end
    return "Open", WHITE
end

-- While the price you had before keeps you from sharing some of the riders; nil if not.
local function OldPriceText()
    local mine, limit = Wuber.mine, Wuber.limit
    if not mine or mine.state ~= "open" or not mine.settles or not limit then return nil end
    if mine.price > limit or mine.order <= limit then return nil end
    return ("Some riders rank you at %s for %s"):format(addon.PlainMoney(mine.order), Clock(mine.settles - GetTime()))
end

local function UpdateState()
    local text, color = StateText()
    panel.state:SetText(text)
    panel.state:SetTextColor(unpack(color))
end

-- What is only there at times, between that and the list, which makes room.
local function UpdateNotice()
    local mine, lines = Wuber.mine, {}
    if mine and mine.state ~= "closed" then
        if Wuber.returns then
            lines[1] = ("|cffff4d4dDon't go back to %s for %s, or Wuber pauses you|r"):format(
                table.concat(Wuber.returns, " or "), Clock(Wuber.returnsUntil - GetTime()))
        end
        lines[#lines + 1] = OldPriceText()
    end
    panel.notice:SetText(table.concat(lines, "\n"))
    local height = #lines > 0 and math.ceil(panel.notice:GetStringHeight()) + 6 or 0
    if panel.noticeHeight == height then return end
    panel.noticeHeight = height
    for _, head in ipairs(panel.heads) do head:SetPoint(head.point, head.x, -HEADS_TOP - height) end
    panel.scrollBox:SetPoint("TOPLEFT", 4, -LIST_TOP - height)
end

local function UpdateTimer()
    if not panel or not panel:IsVisible() then return end
    local left, bar = Wuber:UntilAFK(), panel.afk
    bar:SetValue(left / Wuber:AFKAfter())
    if Wuber:IsAFK() then
        bar.text:SetText("AFK")
        bar:SetValue(0)
    elseif left > 0 then
        bar.text:SetText("AFK in " .. Clock(left))
    else
        bar.text:SetText("AFK any moment")
    end
    bar:SetStatusBarColor(unpack(left > 60 and { 0.2, 0.55, 0.2 } or { 0.75, 0.2, 0.2 }))
end

local function UpdateMatch()
    local button, low, mine = panel.match, Wuber.lowest, Wuber.mine
    local differs = low and mine and low.price ~= mine.price
    if not low then
        local others = #Wuber.rows - (mine and 1 or 0)
        button:SetText(others > 0 and "Only paused or WUBER HOUR" or "Nobody to match")
    elseif not mine then
        button:SetText("Your price isn't known")
    elseif not differs then
        button:SetText("Matched")
    else
        button:SetText(("%s to %s"):format(low.price < mine.price and "Lower" or "Raise", addon.Money(low.price, true)))
    end
    button:SetEnabled(differs and true or false)
end

local function Box(height, kind)
    local box = CreateFrame(kind or "Frame", nil, panel, "BackdropTemplate")
    box:SetHeight(height)
    box:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    return box
end

local function Tag(i)
    local tag = panel.tags[i]
    if not tag then
        tag = Box(TAG_HEIGHT)
        tag.name = UI.Text(tag, "GameFontHighlight")
        tag.name:SetPoint("LEFT", 8, 0)
        panel.tags[i] = tag
    end
    return tag
end

-- A tag per customer, side by side while they fit. The driver list ends where
-- the tags begin, so it is taller without customers.
local function UpdateGroup()
    local customers = Wuber:Customers()
    local room, x, row, shown = WIDTH - 24, 0, 1, 0
    for i, customer in ipairs(customers) do
        local tag = Tag(i)
        local color = RAID_CLASS_COLORS[customer.class]
        local r, g, b = 1, 1, 1
        if color then r, g, b = color.r, color.g, color.b end
        tag.name:SetText(customer.name .. (customer.paid and "  |cff40e640paid|r" or "")
            .. (customer.from and ("  |cff%s[%s]|r"):format(customer.extra and "66ccff" or "ffc0c0", customer.from) or ""))
        tag.name:SetTextColor(r, g, b)
        tag:SetBackdropColor(r, g, b, 0.15)
        tag:SetBackdropBorderColor(r, g, b, 0.8)
        local width = math.min(room, math.ceil(tag.name:GetStringWidth()) + 16)
        if x > 0 and x + width > room then x, row = 0, row + 1 end
        if row > TAG_ROWS then break end
        tag:SetWidth(width)
        tag.x, tag.row = x, row
        x, shown = x + width + TAG_GAP, i
    end
    local rows = shown > 0 and math.min(row, TAG_ROWS) or 0
    for i, tag in ipairs(panel.tags) do
        tag:SetShown(i <= shown)
        if i <= shown then
            tag:ClearAllPoints()
            tag:SetPoint("BOTTOMLEFT", 12 + tag.x, TAGS_BOTTOM + (rows - tag.row) * (TAG_HEIGHT + TAG_GAP))
        end
    end

    local text = #customers > 0 and ("Customers in group: %d"):format(#customers) or "No customers in group"
    if shown < #customers then text = ("%s (%d not shown)"):format(text, #customers - shown) end
    panel.group:SetText(text)
    panel.group:SetTextColor(unpack(#customers > 0 and GOLD or GRAY))
    if panel.tagRows ~= rows then
        panel.tagRows = rows
        local top = TAGS_BOTTOM + rows * (TAG_HEIGHT + TAG_GAP)
        panel.group:SetPoint("BOTTOMLEFT", 12, top)
        panel.scrollBox:SetPoint("BOTTOMRIGHT", -26, top + 22)
    end
end

local CHANNEL_STATES = {
    speaking = { "Advertising", GREEN },
    ["in"] = { "Joined", GOLD },
    full = { "Full", RED },
    out = { "Not joined", GRAY },
}

local function OnChipEnter(chip)
    local data = chip.data
    local state = CHANNEL_STATES[data.state]
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.word .. " channel")
    GameTooltip:AddLine(data.trying and "Joining" or state[1], unpack(data.trying and WHITE or state[2]))
    if data.players > 0 then Line("Active players", tostring(data.players)) end
    if data.asks > 0 then Line("Riders looking", tostring(data.asks)) end
    if data.old and data.old >= OLD then Line("Your status outdated", Clock(data.old)) end
    if data.requests > 0 then Line("Requests received", tostring(data.requests)) end
    if data.rides > 0 then Line("Rides done", tostring(data.rides)) end
    if data.tried and not data.trying and data.state ~= "speaking" and data.state ~= "in" then
        local ago = GetTime() - data.tried
        Line("Last try", (ago < 60 and math.floor(ago) .. " s" or addon.Age(ago)) .. " ago")
        if data.tries > 0 then Line("Tries", tostring(data.tries)) end
    end
    if data.stuck then GameTooltip:AddLine("No retries this session", 0.7, 0.7, 0.7) end
    local drivers = Wuber:DriversOn(data.word)
    if #drivers > 0 then
        GameTooltip:AddLine(" ")
        for _, driver in ipairs(drivers) do
            local r, g, b = unpack(driver.state == "open" and WHITE or GRAY)
            GameTooltip:AddDoubleLine(driver.name, addon.Money(driver.price, true), r, g, b, r, g, b)
        end
    elseif data.state == "speaking" or data.state == "in" then
        GameTooltip:AddLine("No other local drivers heard", 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end

local function Chip(i)
    local chip = panel.chips[i]
    if not chip then
        chip = Box(CHIP_HEIGHT)
        chip:SetWidth(CHIP_WIDTH)
        local column, row = (i - 1) % CHIPS_IN_ROW, math.floor((i - 1) / CHIPS_IN_ROW)
        chip:SetPoint("BOTTOMLEFT", 12 + column * (CHIP_WIDTH + CHIP_GAP), CHIPS_TOP - row * (CHIP_HEIGHT + CHIP_GAP))
        chip.name = UI.Text(chip, nil, "CENTER")
        chip.name:SetPoint("LEFT", 1, 0)
        chip.name:SetPoint("RIGHT", -1, 0)
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", OnChipEnter)
        chip:SetScript("OnLeave", GameTooltip_Hide)
        panel.chips[i] = chip
    end
    return chip
end

local UpdateChat

local function ChatRow(i)
    local popup = panel.chat
    local row = popup.rows[i]
    if not row then
        row = CreateFrame("Frame", nil, popup)
        row:SetHeight(CHAT_ROW)
        row:SetPoint("TOPLEFT", 10, -30 - (i - 1) * CHAT_ROW)
        row:SetPoint("RIGHT", -10, 0)
        row.index = UI.Text(row, nil, "RIGHT")
        row.index:SetPoint("LEFT")
        row.index:SetWidth(18)
        row.index:SetTextColor(unpack(GRAY))
        row.button = UI.Button(row, "", 58, 18)
        row.button:SetPoint("RIGHT")
        row.button:SetScript("OnClick", function()
            if row.data.away then Wuber:RejoinChannel(row.data) else Wuber:LeaveChannel(row.data) end
            UpdateChat()
        end)
        row.button:SetMotionScriptsWhileDisabled(true)
        row.button:SetScript("OnEnter", function(self)
            local can, why = Wuber:CanLeaveChannels()
            if row.data.away or row.data.busy or can and not row.data.off then return end
            UI.Tooltip(self, can and "Channel inactive" or why == "combat" and "Unavailable in combat"
                or "Unavailable in instances")
        end)
        row.button:SetScript("OnLeave", GameTooltip_Hide)
        row.state = UI.Text(row, nil, "RIGHT")
        row.state:SetPoint("RIGHT", -2, 0)
        row.name = UI.Text(row)
        row.name:SetPoint("LEFT", row.index, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.button, "LEFT", -4, 0)
        popup.rows[i] = row
    end
    return row
end

-- The game's channels first, with a button to leave or, once left, to join them
-- again; then Wuber's, which it joins and leaves itself. Only a number that can
-- be typed is shown, and a channel that is switched off is gray.
function UpdateChat()
    local popup = panel.chat
    if not popup:IsShown() then return end
    local rows, wubers, stops = {}, {}, 0
    for _, channel in ipairs(Wuber:ChatChannels()) do
        if channel.kind == "stop" then
            stops = stops + 1
        elseif channel.kind == "wuber" then
            wubers[#wubers + 1] = channel
        else
            rows[#rows + 1] = channel
        end
    end
    for _, channel in ipairs(wubers) do rows[#rows + 1] = channel end
    if stops > 0 then rows[#rows + 1] = { kind = "stop", count = stops } end

    local canLeave = Wuber:CanLeaveChannels()
    for i, data in ipairs(rows) do
        local row = ChatRow(i)
        row.data = data
        row.index:SetText(data.kind ~= "wuber" and not data.off and data.index or "")
        row.name:SetText(data.kind == "stop" and "Wuber Stops" or data.kind == "wuber"
            and "Wuber " .. (data.word or "") or data.label)
        row.name:SetTextColor(unpack((data.away or data.off) and GRAY or WHITE))
        row.state:SetText(data.count and tostring(data.count) or data.full and "Full" or "")
        row.state:SetTextColor(unpack(data.full and RED or WHITE))
        row.button:SetShown(data.kind == "chat" and not data.full)
        row.button:SetText(data.away and (data.busy and "Joining" or "Join") or data.busy and "Leaving" or "Leave")
        row.button:SetEnabled(not data.busy and (data.away or canLeave and not data.stuck) or false)
        row:Show()
    end
    for i = #rows + 1, #popup.rows do popup.rows[i]:Hide() end
    popup:SetHeight(40 + #rows * CHAT_ROW)
end

local function CreateChat()
    local popup = CreateFrame("Frame", "RichSnobsAHChannels", panel, "BackdropTemplate")
    popup:Hide()
    popup:SetWidth(CHAT_WIDTH)
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    popup:SetBackdropColor(0.05, 0.05, 0.09, 1)
    popup:SetBackdropBorderColor(0.4, 0.4, 0.5)
    popup.title = UI.Text(popup, "GameFontNormal")
    popup.title:SetPoint("TOPLEFT", 12, -10)
    popup.title:SetText("Chat channels")
    local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    popup:SetPoint("BOTTOMRIGHT", panel.places, "TOPRIGHT", 0, 6)
    popup.rows = {}
    popup:SetScript("OnShow", function()
        popup:SetFrameStrata("DIALOG") -- Wuber may have changed it with its window's
        UpdateChat()
    end)
    return popup
end

--------------------------------------------------------------------------------
-- The window with all places
--------------------------------------------------------------------------------

-- A window of its own, as Wuber sets the layer of everything that hangs on its
-- window, and what lay over that got mixed with it. It opens beside both, or
-- where you last moved it.

local PERIODS = { { "Last hour" }, { "7 days", 7 }, { "All" } } -- the second: days, for Wuber:Past
local PLACES_ROWS = 16
local PLACES_WIDTH, HOURS_WIDTH = 456, 324
local HOURS_LEFT, HOUR_WIDTH = 418, 13

-- The columns: the head, what a click on it sorts by, the left edge and the width.
local PLACE_COLUMNS = {
    { "Place", "name", 4, 138 },
    { "Drivers", "drivers", 146, 46 },
    { "Rides/h", "perHour", 196, 50 },
    { "Price", "price", 250, 86 },
    { "Your g/h", "yours", 340, 66 },
}

-- From few to many: one hue, from near the window's own dark to light.
local SHADES = {}
for shade in ("0e3d7e 0f4a96 1757ac 1b64be 2370cd 257de0 338ced 519ced 6aabf1 84b9f3 9dc8f7 b6d5f8 cce3fd"):gmatch("%x+") do
    SHADES[#SHADES + 1] = {
        tonumber(shade:sub(1, 2), 16) / 255, tonumber(shade:sub(3, 4), 16) / 255, tonumber(shade:sub(5, 6), 16) / 255,
    }
end

local places -- the window
local sortBy = "perHour"

local function BeforePlace(a, b)
    if sortBy ~= "name" and (a[sortBy] or -1) ~= (b[sortBy] or -1) then return (a[sortBy] or -1) > (b[sortBy] or -1) end
    return a.name < b.name
end

-- Whole gold.
local function Gold(copper) return copper and addon.Money(math.floor(copper / 10000 + 0.5) * 10000) or "?" end

-- An average price, to the silver.
local function Price(copper) return copper and addon.Money(math.floor(copper / 100 + 0.5) * 100, true) or "-" end

local function Listened(seconds)
    return (seconds < 3600 and "%d min" or "%.1f h"):format(seconds < 3600 and math.floor(seconds / 60) or seconds / 3600)
end

-- A number of a place or of one hour there, as text.
local FORMATS = { drivers = Rate, perHour = Rate, price = Price, yours = Gold }

-- What the hours are colored by: the column sorted by.
local function Colored() return FORMATS[sortBy] and sortBy or "yours" end

local function OnPlaceEnter(row)
    local data = row.data
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.name)
    if data.hours then
        Line("Rides", ("%d in %s"):format(data.rides, Listened(data.seconds)))
        if data.mine > 0 then Line("Your rides", tostring(data.mine)) end
    else
        Line("Open drivers", tostring(data.open))
        if data.busy > 0 then Line("Busy drivers", tostring(data.busy)) end
        Line("Riders waiting", tostring(data.waiting))
        if data.wanted > 0 then Line("Unserved riders", tostring(data.wanted)) end
        if data.low and data.low < data.high then
            Line("Prices", ("%s - %s"):format(addon.Money(data.low, true), addon.Money(data.high, true)))
        end
        if data.seconds then Line("Rides", ("%d in %s"):format(data.rides, Listened(data.seconds))) end
    end
    if data.yours then Line("Your g/h", Gold(data.yours)) end
    GameTooltip:Show()
end

local function OnHourEnter(cell)
    local data = cell:GetParent().data
    local hour = data.hours and data.hours[cell.hour]
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:SetText(("%s, %d:00"):format(data.name, cell.hour))
    if hour then
        for i = 2, #PLACE_COLUMNS do
            local key = PLACE_COLUMNS[i][2]
            Line(PLACE_COLUMNS[i][1], FORMATS[key](hour[key]))
        end
        Line("Rides", ("%d in %s"):format(hour.rides, Listened(hour.seconds)))
    else
        GameTooltip:AddLine("No data", unpack(GRAY))
    end
    GameTooltip:Show()
end

local function HourCell(row, hour)
    local cell = CreateFrame("Frame", nil, row)
    cell:SetSize(HOUR_WIDTH, ROW_HEIGHT)
    cell:SetPoint("LEFT", HOURS_LEFT + hour * HOUR_WIDTH, 0)
    cell.hour = hour
    cell.color = cell:CreateTexture(nil, "ARTWORK")
    cell.color:SetPoint("TOPLEFT", 0, -1)
    cell.color:SetPoint("BOTTOMRIGHT", -1, 1)
    cell:EnableMouse(true)
    cell:SetScript("OnEnter", OnHourEnter)
    cell:SetScript("OnLeave", GameTooltip_Hide)
    return cell
end

local function UpdatePlace(row, data)
    if not row.initialized then
        row.initialized = true
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.cells, row.hours = {}, {}
        for i, column in ipairs(PLACE_COLUMNS) do
            local cell = UI.Text(row, nil, i > 1 and "RIGHT" or "LEFT")
            cell:SetPoint("LEFT", column[3], 0)
            cell:SetWidth(column[4])
            row.cells[i] = cell
        end
        for hour = 0, 23 do row.hours[hour] = HourCell(row, hour) end
        row:SetScript("OnEnter", OnPlaceEnter)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.data = data
    local nobody = not data.hours and data.drivers == 0 and data.rides == 0
    local texts = {
        data.name, data.hours and Rate(data.drivers) or tostring(data.drivers), nobody and "-" or Rate(data.perHour),
        Price(data.price), nobody and "-" or Gold(data.yours),
    }
    for i, cell in ipairs(row.cells) do
        cell:SetText(texts[i])
        cell:SetTextColor(unpack(data.here and GOLD or texts[i] == "?" and GRAY or WHITE))
    end
    for hour = 0, 23 do
        local cell, one = row.hours[hour], data.hours and data.hours[hour]
        local value = one and one[Colored()]
        cell:SetShown(data.hours ~= nil)
        if value then
            local shade = math.min(#SHADES, 1 + math.floor(value / places.most * (#SHADES - 1) + 0.5))
            cell.color:SetColorTexture(unpack(SHADES[shade]))
        else
            cell.color:SetColorTexture(1, 1, 1, 0.04)
        end
    end
end

-- What gets the lightest color, by the column of that key: only one of ten hours
-- has more, so a single odd one doesn't leave all others dark.
local function Most(rows, key)
    local values = {}
    for _, row in ipairs(rows) do
        for _, hour in pairs(row.hours) do
            local value = hour[key]
            if value and value > 0 then values[#values + 1] = value end
        end
    end
    table.sort(values)
    return values[math.ceil(#values * 0.9)]
end

local function UpdatePlaces()
    if not places or not places:IsShown() then return end
    local days, past, rows = PERIODS[places.period][2], places.period > 1, nil
    if past then rows = Wuber:Past(days) else rows = Wuber:Places() end
    if past and rows == places.rows and sortBy == places.sorted then return end
    places.rows, places.sorted = rows, sortBy
    local list = {}
    for i, row in ipairs(rows) do list[i] = row end
    table.sort(list, BeforePlace)
    for _, head in ipairs(places.heads) do head.text:SetTextColor(unpack(head.key == sortBy and WHITE or GOLD)) end
    places.message:SetShown(#list == 0)

    local most = past and Most(list, Colored()) or nil
    places.most = most or 1
    places.scale:SetShown(most ~= nil)
    if most then
        for _, column in ipairs(PLACE_COLUMNS) do
            if column[2] == Colored() then places.scale.name:SetText(column[1]) end
        end
        places.scale.most:SetText(FORMATS[Colored()](most) .. "+")
    end
    places.clock:SetShown(past)
    local now = tonumber(date("%H"))
    for hour, text in pairs(places.clock.texts) do text:SetTextColor(unpack(hour == now and WHITE or GOLD)) end
    places.now:SetPoint("BOTTOMLEFT", places.clock, "BOTTOMLEFT", now * HOUR_WIDTH, 0)
    places.scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
end

-- Beside Wuber's window and the panel, where there is room for its full width.
local function PlacePlaces()
    places:ClearAllPoints()
    local saved = addon.db.wuber.places
    if saved then
        places:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved.x, saved.y)
        return
    end
    local left, right, top
    for _, window in ipairs({ Host() or false, panel or false }) do
        if window and window:IsVisible() and window:GetLeft() then
            local scale = window:GetEffectiveScale() / places:GetEffectiveScale()
            left = math.min(left or math.huge, window:GetLeft() * scale)
            right, top = math.max(right or 0, window:GetRight() * scale), math.max(top or 0, window:GetTop() * scale)
        end
    end
    local width = PLACES_WIDTH + HOURS_WIDTH + GAP
    if left and UIParent:GetWidth() - right >= width then
        places:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right + GAP, top)
    elseif left and left >= width then
        places:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - GAP, top)
    else
        places:SetPoint("CENTER")
    end
end

local function CreatePlaces()
    places = CreateFrame("Frame", "RichSnobsAHPlaces", UIParent, "ButtonFrameTemplate")
    places:Hide()
    ButtonFrameTemplate_HidePortrait(places)
    ButtonFrameTemplate_HideButtonBar(places)
    places.Inset:Hide()
    places:SetTitle("Places")
    places:SetSize(PLACES_WIDTH, 108 + PLACES_ROWS * ROW_HEIGHT)
    places:SetFrameStrata("DIALOG")
    places:SetToplevel(true)
    places:EnableMouse(true)
    places:SetMovable(true)
    places:SetClampedToScreen(true)
    if places.SetDontSavePosition then places:SetDontSavePosition(true) end
    places:RegisterForDrag("LeftButton")
    places:SetScript("OnDragStart", places.StartMoving)
    places:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        addon.db.wuber.places = { x = self:GetLeft(), y = self:GetTop() }
        PlacePlaces()
    end)
    tinsert(UISpecialFrames, places:GetName())

    local names = {}
    for i, period in ipairs(PERIODS) do names[i] = period[1] end
    local tabBar = CreateFrame("Frame", nil, places)
    tabBar:SetSize(200, 24)
    tabBar:SetPoint("TOPLEFT", 6, -26)
    places.tabs = UI.Tabs(tabBar, names, function(index)
        places.period = index
        places:SetWidth(PLACES_WIDTH + (index > 1 and HOURS_WIDTH or 0))
        UpdatePlaces()
    end)

    local inset = CreateFrame("Frame", nil, places, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", 8, -54)
    inset:SetPoint("BOTTOMRIGHT", -8, 28)
    places.heads = {}
    for i, column in ipairs(PLACE_COLUMNS) do
        local head = CreateFrame("Button", nil, inset)
        head:SetSize(column[4], 16)
        head:SetPoint("TOPLEFT", 4 + column[3], -4)
        head.key = column[2]
        head.text = UI.Text(head, "GameFontNormalSmall", i > 1 and "RIGHT" or "LEFT")
        head.text:SetAllPoints()
        head.text:SetText(column[1])
        head:SetScript("OnClick", function()
            sortBy = head.key
            UpdatePlaces()
        end)
        places.heads[i] = head
    end
    places.clock = CreateFrame("Frame", nil, inset)
    places.clock:SetSize(24 * HOUR_WIDTH, 16)
    places.clock:SetPoint("TOPLEFT", 4 + HOURS_LEFT, -4)
    places.clock.texts = {}
    for hour = 0, 21, 3 do
        local text = UI.Text(places.clock, "GameFontNormalSmall")
        text:SetPoint("LEFT", hour * HOUR_WIDTH, 0)
        text:SetText(tostring(hour))
        places.clock.texts[hour] = text
    end
    -- Over the present hour.
    places.now = places.clock:CreateTexture(nil, "ARTWORK")
    places.now:SetSize(HOUR_WIDTH - 1, 2)
    places.now:SetColorTexture(1, 1, 1, 0.9)

    places.scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    places.scrollBar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    UI.PlaceScrollList(places.scrollBox, places.scrollBar, -22, 4)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", UpdatePlace)
    ScrollUtil.InitScrollBoxListWithScrollBar(places.scrollBox, places.scrollBar, view)
    places.message = UI.Text(inset, "GameFontDisable", "CENTER")
    places.message:SetPoint("CENTER")
    places.message:SetText("No data")

    -- What the colors mean.
    places.scale = CreateFrame("Frame", nil, places)
    places.scale:SetSize(#SHADES * 8, 10)
    places.scale:SetPoint("BOTTOMRIGHT", -84, 10)
    for i, shade in ipairs(SHADES) do
        local color = places.scale:CreateTexture(nil, "ARTWORK")
        color:SetSize(8, 10)
        color:SetPoint("LEFT", (i - 1) * 8, 0)
        color:SetColorTexture(unpack(shade))
    end
    local zero = UI.Text(places.scale)
    zero:SetPoint("RIGHT", places.scale, "LEFT", -4, 0)
    zero:SetText("0")
    places.scale.name = UI.Text(places.scale, "GameFontNormalSmall")
    places.scale.name:SetPoint("RIGHT", zero, "LEFT", -8, 0)
    places.scale.most = UI.Text(places.scale)
    places.scale.most:SetPoint("LEFT", places.scale, "RIGHT", 4, 0)
    places.period = 1
end

function addon:ToggleWuberPlaces()
    if Wuber.stand then return self:ShowSummonsPage("Places") end
    if not Wuber:Available() then
        self:Print("Wuber isn't loaded.")
        return
    end
    if not places then CreatePlaces() end
    if places:IsShown() then
        places:Hide()
        return
    end
    PlacePlaces()
    places:Show()
    places:Raise()
    places.tabs:Select(places.period)
end

-- Closes in a fight, like the main window.
addon:On("PLAYER_REGEN_DISABLED", function()
    if places then places:Hide() end
end)

-- All rides at your place, and which part of them is yours.
local function UpdateShare()
    local perHour, mine, rides
    if Wuber.RidesHere then perHour, mine, rides = Wuber:RidesHere() end
    panel.share:SetText(("Total rides/h: %s"):format(Rate(perHour)) .. (perHour and rides > 0
        and ("     Your share: %d%%"):format(math.floor(mine / rides * 100 + 0.5)) or ""))
end

local STANDINGS = {
    { "alone", "Alone" }, { "cheapest", "Cheapest" }, { "shared", "Undercut, shared" }, { "undercut", "Undercut, not shared" },
}

-- Your rides an hour by how your price stood against the others'.
local function OnShareEnter(frame)
    if not Wuber.RidesWhile then return end
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:SetText("Your rides")
    for _, standing in ipairs(STANDINGS) do
        local rides, seconds = Wuber:RidesWhile(standing[1])
        Line(standing[2], seconds < 600 and "?" or Rate(rides * 3600 / seconds) .. (seconds < 3600
            and "/h (%d min)" or "/h (%.1f h)"):format(seconds < 3600 and math.floor(seconds / 60) or seconds / 3600))
    end
    GameTooltip:Show()
end

local function PerHour(with)
    local rides, seconds = Wuber:Rides(with)
    return Rate(seconds >= 600 and rides * 3600 / seconds or nil)
end

local function OnExtraEnter(box)
    GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
    GameTooltip:SetText("Rides")
    for _, with in ipairs({ true, false }) do
        local rides, seconds = Wuber:Rides(with)
        Line(with and "Extra channels on" or "Extra channels off", seconds < 60 and "?" or seconds < 3600
            and ("%d in %d min"):format(rides, math.floor(seconds / 60)) or ("%d in %.1f h"):format(rides, seconds / 3600))
    end
    local extra, known = Wuber:RidesFromExtra()
    if known > 0 then
        Line("From extra channels", known < 5 and "?" or ("%d%%"):format(math.floor(extra / known * 100 + 0.5)))
    end
    GameTooltip:Show()
end

-- Whether the wait for the next rider is a usual one.
local function OnWaitEnter(frame)
    local now, average, every, rare
    if Wuber.Wait then now, average, every, rare = Wuber:Wait() end
    if not now then return end
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:SetText("Wait time")
    Line("Open since last ride", Clock(now))
    if average then
        Line("Average", Clock(average))
        if rare then
            GameTooltip:AddLine("Unusually long", unpack(RED))
        else
            local minutes = math.max(1, math.floor(every / 60 + 0.5))
            Line("Waits this long", minutes < 60 and ("every %d min"):format(minutes)
                or ("every %d h"):format(math.floor(minutes / 60 + 0.5)))
        end
    end
    local old = {}
    for _, channel in ipairs(Wuber:Channels() or {}) do
        if channel.old and channel.old >= OLD then old[#old + 1] = channel.word end
    end
    if #old > 0 then Line("Your status outdated", table.concat(old, ", ")) end
    GameTooltip:Show()
end

local function UpdateWait()
    local since, open = Wuber:SinceLastRide(), Wuber.mine and Wuber.mine.state ~= "closed"
    local last = since and "Last ride: " .. addon.Age(since) .. " ago" or ""
    if open and Wuber.Wait and select(4, Wuber:Wait()) then last = "|cffff4d4d" .. last .. "|r" end
    panel.riders:SetText(("Riders with others: %d     %s"):format(Wuber.waiting, last))
    if GameTooltip:IsOwned(panel.wait) then OnWaitEnter(panel.wait) end
end

-- Nothing of it shows while Wuber's channels can't be reached: right after an
-- update that brought WuberChannels.lua, until the game restarts, and with a
-- Wuber that has changed too much.
local function UpdateChannels()
    local channels = Wuber.Channels and Wuber:Channels()
    for i, data in ipairs(channels or {}) do
        local chip = Chip(i)
        local color = CHANNEL_STATES[data.state][2]
        local r, g, b = unpack(color)
        chip.data = data
        chip.name:SetText(data.word)
        chip.name:SetTextColor(r, g, b)
        chip:SetBackdropColor(r, g, b, data.state == "out" and 0.05 or 0.15)
        if data.trying then
            chip:SetBackdropBorderColor(1, 1, 1, 1)
        else
            chip:SetBackdropBorderColor(r, g, b, data.state == "out" and 0.3 or 0.8)
        end
        if GameTooltip:IsOwned(chip) then OnChipEnter(chip) end
    end
    for i, chip in ipairs(panel.chips) do chip:SetShown(channels ~= nil and channels[i] ~= nil) end

    local extra, choice = addon.db.wuber.extra, channels ~= nil and not Wuber.stand
    panel.extra:SetShown(choice)
    panel.extra.label:SetShown(choice)
    panel.perHour:SetShown(channels ~= nil)
    panel.places:SetShown(channels ~= nil)
    if not channels then
        panel.chat:Hide()
        return
    end
    local count, limit = Wuber:ChannelCount()
    panel.places.text:SetText(("%d/%d"):format(count, limit))
    UpdateChat()
    if not choice then
        panel.perHour:SetText("Rides/h: " .. PerHour(true))
        return
    end
    panel.extra:SetChecked(extra)
    panel.perHour:SetText(("Rides/h: %s%s on|r, %s%s off|r"):format(extra and "|cffffffff" or "|cff808080", PerHour(true),
        extra and "|cff808080" or "|cffffffff", PerHour(false)))
end

-- Right of the window, or left of it when only that side has room.
local function Dock()
    local window, gap = Host(), GAP
    local scale = window:GetEffectiveScale()
    local left, right = window:GetLeft(), window:GetRight()
    if not left then return end
    local roomRight = UIParent:GetRight() * UIParent:GetEffectiveScale() - right * scale
    local toLeft = roomRight < (gap + WIDTH) * scale and left * scale > roomRight
    if panel.toLeft == toLeft then return end
    panel.toLeft = toLeft
    panel:ClearAllPoints()
    if toLeft then
        panel:SetPoint("TOPRIGHT", window, "TOPLEFT", -gap, 0)
    else
        panel:SetPoint("TOPLEFT", window, "TOPRIGHT", gap, 0)
    end
end

-- The button that brings the panel back, while it is hidden and has a spot.
local function PlaceOpener()
    if not panel or not panel.opener then return end
    local opener, spot = panel.opener, Wuber:ButtonSpot()
    opener:SetShown(addon.db.wuber.hidden and spot ~= nil)
    if not spot or opener.spot == spot then return end
    opener.spot = spot
    opener:ClearAllPoints()
    if spot == "below" then
        opener:SetPoint("TOP", WuberFrame, "BOTTOM", 0, -BELOW)
    else
        opener:SetFrameLevel(spot:GetFrameLevel())
        opener:SetPoint("RIGHT", spot, "LEFT", -8, 0)
    end
end

local function ShowPanel()
    panel:SetShown(not addon.db.wuber.hidden)
    PlaceOpener()
end

local function OnBusyEnter(button)
    UI.Tooltip(button, "Busy", "Direct requests only")
end

-- Why busy was sent on purpose, as Wuber:Sent has it.
local BUSY_REASONS = {
    { "button", "Busy: manual" }, { "lastRide", "Busy: last ride" },
    { "clickers", "Busy: clickers offline" }, { "auto", "Busy: auto" },
}

-- With what riders were really told, to see whether a busy gets out that shouldn't.
local function OnAutoBusyEnter(box)
    UI.Tooltip(box, "Auto busy", "Queue visible to riders", "Busy at 3+ in queue")
    local sent = Wuber.Sent and Wuber:Sent()
    if not sent then return end
    GameTooltip:AddLine(" ")
    Line("Open status sent", tostring(sent.open))
    Line("Auto busy blocked", tostring(sent.held))
    for _, why in ipairs(BUSY_REASONS) do
        if sent[why[1]] then Line(why[2], tostring(sent[why[1]])) end
    end
    local r, g, b = unpack(sent.unwanted > 0 and RED or GREEN)
    GameTooltip:AddDoubleLine("Unwanted busy", tostring(sent.unwanted), 1, 0.82, 0, r, g, b)
    GameTooltip:Show()
end

-- Without the button when Wuber's word on you can't be changed, or while
-- WuberChannels.lua isn't loaded.
local function UpdateBusy()
    local busy, mine = Wuber.Busy and Wuber:Busy(), Wuber.mine
    panel.busy:SetShown(busy ~= nil)
    for _, part in ipairs({ panel.autoBusy, panel.autoBusy.label }) do part:SetShown(busy ~= nil and not Wuber.stand) end
    panel.busy:SetEnabled(busy or mine ~= nil and mine.state ~= "closed")
    if busy then panel.busy:LockHighlight() else panel.busy:UnlockHighlight() end
    panel.autoBusy:SetChecked(addon.db.wuber.autoBusy)
end

local function Refresh()
    if not panel or not Host():IsVisible() then return end
    PlaceOpener()
    if not panel:IsVisible() then return end
    Dock()
    panel.title:SetText(Wuber.place ~= "" and Wuber.place or "Drivers here")
    UpdateState()
    UpdateNotice()
    panel.scrollBox:SetDataProvider(CreateDataProvider(Wuber.rows), ScrollBoxConstants.RetainScrollPosition)

    local others = #Wuber.rows - (Wuber.mine and 1 or 0)
    panel.message:SetShown(others == 0)
    panel.message:SetText(("No other driver here\n%d elsewhere"):format(Wuber.elsewhere))
    panel.limit:SetText(Wuber.limit and ("Prices up to %s share riders evenly"):format(addon.Money(Wuber.limit, true)) or "")
    UpdateShare()
    UpdateWait()
    panel.alert:SetChecked(addon.db.wuber.alert)
    panel.afkAlert:SetChecked(addon.db.wuber.afkAlert)
    UpdateBusy()
    UpdateMatch()
    UpdateGroup()
    UpdateChannels()
    UpdateTimer()
end

local function Create()
    panel = CreateFrame("Frame", "RichSnobsAHWuberPanel", Host(), "BackdropTemplate")
    panel:Hide()
    panel:SetSize(WIDTH, HEIGHT)
    panel:EnableMouse(true)
    panel:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    panel:SetBackdropColor(0.05, 0.05, 0.09, 0.95)
    panel:SetBackdropBorderColor(0.4, 0.4, 0.5)

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() addon:ToggleWuberPanel() end)

    panel.title = UI.Text(panel, "GameFontNormalLarge")
    panel.title:SetPoint("TOPLEFT", 12, -12)
    panel.placesButton = UI.Button(panel, "Places", 70, 20)
    panel.placesButton:SetPoint("RIGHT", close, "LEFT", -2, 0)
    panel.title:SetPoint("RIGHT", panel.placesButton, "LEFT", -4, 0)
    panel.placesButton:SetScript("OnClick", function() addon:ToggleWuberPlaces() end)
    panel.state = UI.Text(panel)
    panel.state:SetPoint("TOPLEFT", 12, -34)
    panel.state:SetPoint("RIGHT", -12, 0)
    panel.notice = UI.Text(panel)
    panel.notice:SetWordWrap(true)
    panel.notice:SetPoint("TOPLEFT", 12, -NOTICE_TOP)
    panel.notice:SetPoint("TOPRIGHT", -12, -NOTICE_TOP)

    -- The heads sit over the list's columns, which end at its scroll bar.
    panel.heads = {}
    local function Head(text, right)
        local head = UI.Text(panel, "GameFontNormalSmall", right and "RIGHT" or "LEFT")
        head:SetText(text)
        head.point, head.x = right and "TOPRIGHT" or "TOPLEFT", right and -26 - right or 8
        head:SetPoint(head.point, head.x, -HEADS_TOP)
        panel.heads[#panel.heads + 1] = head
    end
    Head("Driver")
    Head("Riders", 216)
    Head("Channel", 154)
    Head("Rides/h", 104)
    Head("Price", 4)

    panel.scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    panel.scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    UI.PlaceScrollList(panel.scrollBox, panel.scrollBar, -LIST_TOP, TAGS_BOTTOM + 22)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", UpdateRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(panel.scrollBox, panel.scrollBar, view)
    panel.message = UI.Text(panel, "GameFontDisableSmall", "CENTER")
    panel.message:SetPoint("TOP", 0, -120)

    panel.group = UI.Text(panel, "GameFontNormal")
    panel.tags = {}

    panel.share = UI.Text(panel)
    panel.share:SetPoint("BOTTOMLEFT", 12, 230)
    panel.share:SetPoint("RIGHT", -12, 0)
    panel.standings = CreateFrame("Frame", nil, panel)
    panel.standings:SetPoint("BOTTOMLEFT", 12, 228)
    panel.standings:SetPoint("RIGHT", -12, 0)
    panel.standings:SetHeight(16)
    panel.standings:EnableMouse(true)
    panel.standings:SetScript("OnEnter", OnShareEnter)
    panel.standings:SetScript("OnLeave", GameTooltip_Hide)
    panel.limit = UI.Text(panel)
    panel.limit:SetPoint("BOTTOMLEFT", 12, 214)
    panel.limit:SetPoint("RIGHT", -12, 0)
    panel.riders = UI.Text(panel)
    panel.riders:SetPoint("BOTTOMLEFT", 12, 198)
    panel.riders:SetPoint("RIGHT", -12, 0)
    panel.wait = CreateFrame("Frame", nil, panel)
    panel.wait:SetPoint("BOTTOMLEFT", 12, 196)
    panel.wait:SetPoint("RIGHT", -12, 0)
    panel.wait:SetHeight(16)
    panel.wait:EnableMouse(true)
    panel.wait:SetScript("OnEnter", OnWaitEnter)
    panel.wait:SetScript("OnLeave", GameTooltip_Hide)
    panel.chips = {}
    panel.places = Box(2 * CHIP_HEIGHT + CHIP_GAP, "Button")
    panel.places:SetPoint("BOTTOMLEFT", 12 + CHIPS_IN_ROW * (CHIP_WIDTH + CHIP_GAP), CHIPS_TOP - CHIP_HEIGHT - CHIP_GAP)
    panel.places:SetPoint("RIGHT", -12, 0)
    panel.places:SetBackdropColor(0.15, 0.15, 0.2, 1)
    panel.places:SetBackdropBorderColor(0.6, 0.6, 0.7)
    panel.places.text = UI.Text(panel.places, nil, "CENTER")
    panel.places.text:SetPoint("CENTER")
    panel.chat = CreateChat()
    panel.places:SetScript("OnClick", function() panel.chat:SetShown(not panel.chat:IsShown()) end)
    panel.places:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(1, 1, 1)
        UI.Tooltip(self, "Chat channels")
    end)
    panel.places:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.6, 0.6, 0.7)
        GameTooltip_Hide()
    end)

    panel.afk = CreateFrame("StatusBar", nil, panel)
    panel.afk:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    panel.afk:SetMinMaxValues(0, 1)
    panel.afk:SetHeight(16)
    panel.afk:SetPoint("BOTTOMLEFT", 12, 108)
    panel.afk:SetPoint("RIGHT", -12, 0)
    local background = panel.afk:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 0.5)
    panel.afk.text = UI.Text(panel.afk, nil, "CENTER")
    panel.afk.text:SetPoint("CENTER")

    panel.alert = UI.Check(panel, "Alert when undercut", function(on) addon.db.wuber.alert = on end)
    panel.alert:SetPoint("BOTTOMLEFT", 10, 78)
    panel.afkAlert = UI.Check(panel, "Alert 1 min before AFK", function(on) addon.db.wuber.afkAlert = on end)
    panel.afkAlert:SetPoint("BOTTOMLEFT", 10, 54)
    panel.busy = UI.Button(panel, "Busy", 102, 22)
    panel.busy:SetPoint("BOTTOMRIGHT", -12, 79)
    panel.busy:SetScript("OnClick", function() Wuber:SetBusy(not Wuber:Busy()) end)
    panel.busy:SetScript("OnEnter", OnBusyEnter)
    panel.busy:SetScript("OnLeave", GameTooltip_Hide)
    panel.busy:SetMotionScriptsWhileDisabled(true)
    panel.autoBusy = UI.Check(panel, "Auto busy", function(on) Wuber:SetAutoBusy(on) end)
    panel.autoBusy:SetPoint("BOTTOMLEFT", WIDTH - 116, 54)
    panel.autoBusy:SetScript("OnEnter", OnAutoBusyEnter)
    panel.autoBusy:SetScript("OnLeave", GameTooltip_Hide)
    panel.extra = UI.Check(panel, "Extra channels", function(on)
        Wuber:SetExtra(on)
        UpdateChannels()
    end)
    panel.extra:SetPoint("BOTTOMLEFT", 10, 127)
    panel.extra:SetScript("OnEnter", OnExtraEnter)
    panel.extra:SetScript("OnLeave", GameTooltip_Hide)
    panel.perHour = UI.Text(panel, nil, "RIGHT")
    panel.perHour:SetPoint("BOTTOMRIGHT", -12, 134)

    panel.match = UI.Button(panel, "", 120, 36)
    panel.match:SetPoint("BOTTOMLEFT", 10, 12)
    panel.match:SetPoint("RIGHT", -10, 0)
    panel.match:SetScript("OnClick", function() Wuber:Match() end)
    panel.match:SetScript("OnEnter", function(self)
        UI.Tooltip(self, "Match the cheapest")
    end)
    panel.match:SetScript("OnLeave", GameTooltip_Hide)
    panel.match:SetMotionScriptsWhileDisabled(true)

    panel.opener = Wuber:MakeButton("Drivers", "Drivers here")
        or UI.Button(WuberFrame, "Drivers", 84, 24)
    panel.opener:SetScript("OnClick", function() addon:ToggleWuberPanel() end)
    Wuber:OnPage(PlaceOpener)

    panel:SetScript("OnShow", function() Wuber:Update() end)
    Dock()
    ShowPanel()
end

-- Wuber makes its window at login, so the first look at the drivers finds it.
addon:Listen("WUBER", function()
    if not panel and Host() and not InCombatLockdown() then Create() end
    Refresh()
    UpdatePlaces()
end)
addon:Listen("WUBER_TICK", function()
    if panel and panel:IsVisible() then
        UpdateState()
        UpdateNotice()
        UpdateChannels()
    end
    UpdateTimer()
    PlaceOpener()
end)

function addon:ToggleWuberPanel()
    local settings = self.db.wuber
    if Wuber.stand then return self:ShowSummonsPage("Here") end
    if not panel then
        if not Wuber:Available() then self:Print("Wuber isn't loaded.") end
        return
    end
    settings.hidden = not settings.hidden
    ShowPanel()
end

-- For the summons window.
Wuber.StateText, Wuber.Rate, Wuber.Clock, Wuber.STANDINGS = StateText, Rate, Clock, STANDINGS
Wuber.OldPriceText = OldPriceText
Wuber.TONES = { good = GREEN, bad = RED, dim = GRAY, text = WHITE } -- the colors StateText gives
Wuber.PLACE_VIEW = { SHADES = SHADES, FORMATS = FORMATS, Most = Most, Listened = Listened }
