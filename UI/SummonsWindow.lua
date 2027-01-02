-- The window you sell summons in. Its left half is what you need while selling: one
-- big button for the next step, what you offer, whether it gets through, your riders,
-- the channels and the other drivers here. The right half has the pages of
-- UI/SummonsPages.lua and can be folded away. What the big button does is worked out
-- in Summons.lua; the look comes from UI/Flat.lua.
--
-- The big button is one of the game's secure ones, so the window can't be shown,
-- hidden, moved or resized in a fight, and the button does nothing in one.
--
-- After you take a trade the game asks "are you sure" in the middle of the screen,
-- and no addon can answer that. The window first opens with the big button right over
-- the game's own Accept, so the way to it is straight down.

local _, addon = ...
local UI, Flat, Summons = addon.UI, addon.Flat, addon.Summons
local C = Flat.colors

local PAD = 16
local LEFT, RIGHT, HEIGHT = 332, 588, 656
local INNER = LEFT - 2 * PAD
local HEAD = 44
local BIG_TOP, BIG_HEIGHT = 48, 44
local OFFER_TOP, OFFER_HEIGHT = BIG_TOP + BIG_HEIGHT + 10, 78
local RIDERS_TOP = OFFER_TOP + OFFER_HEIGHT + 14
local RIDER_HEIGHT, RIDER_ROWS = 32, 4
local NAME_WIDTH = 138       -- of a rider
local CHANNELS_TOP = RIDERS_TOP + 24 + RIDER_HEIGHT * RIDER_ROWS + 12
local CHIP_WIDTH, CHIP_HEIGHT, CHIP_GAP, CHIP_COLUMNS = 46, 35, 4.8, 6 -- the channels
local DRIVERS_TOP = CHANNELS_TOP + 20 + 2 * CHIP_HEIGHT + CHIP_GAP + 14
local DRIVER_HEIGHT, DRIVER_ROWS = 22, 7
local PRICE_WIDTH = 60 -- of a driver's price, so that the rides beside it line up
local ACCEPT_X = -68 -- the middle of the game's Accept, from the middle of the screen
local DEBT_HEIGHT = 56 -- who didn't pay: over the first row of the channels
local FEW_SHARDS = 5
-- Seconds a rider has waited for a summon in your group: Wuber took its own driver for
-- gone after the second.
local LONG_WAIT, TOO_LONG = 180, 240
local SHARD_COLOR = { 0.78, 0.5, 1 }

local STATES = { asks = "Asking", queued = "In line", invited = "Invited", waiting = "To summon", casting = "Summoning",
    offered = "Summon sent", landed = "Not paid", paid = "Paid" }

local frame
local big       -- the big button
local shown     -- the step it shows, as Summons:Next gave it
local armed     -- the step of the click under way
local queued = false
local back = false -- the window comes back after the fight
local Draw

local Money = Flat.Money
local function First(name) return name:match("^%S+") end
local function Clock(seconds) return addon.Wuber.Clock(seconds) end

-- "2g50" is read as well as "2g 50s".
local function Price(text)
    return UI.ParseMoney((strtrim(text):lower():gsub("^(%d+)g%s*(%d%d?)$", "%1g %2s")))
end
Summons.ReadPrice = Price

--------------------------------------------------------------------------------
-- The big button
--------------------------------------------------------------------------------

local LABELS = { accept = "Accept %s", summon = "Summon %s", trade = "Trade %s", invite = "Invite %s", remove = "Remove %s",
    raid = "Convert to raid" }

local function Same(a, b) return a and b and a.kind == b.kind and a.ride == b.ride end

-- What the game itself does on the click, nothing for the other steps.
local function Arm(step)
    if InCombatLockdown() then return end
    local kind = step and (step.kind == "accept" and "click" or step.macro and "macro") or nil
    big:SetAttribute("type", kind)
    big:SetAttribute("macrotext", kind == "macro" and step.macro or nil)
    big:SetAttribute("clickbutton", kind == "click" and TradeFrameTradeButton or nil)
end

-- What to say while there is nothing to click.
local function Idle()
    if not Summons:IsOpen() and #Summons:Rides() == 0 then return "Not advertising" end
    local trade = Summons:Trade()
    if trade and trade.ride then
        if trade.giving then return "Requires empty trade side" end
        return ("%s of %s"):format(Money(trade.money), Money(Summons:Due(trade.ride)))
    end
    local ride = Summons:Casting()
    return ride and ride.state == "casting" and (ride.note or STATES.casting) or "Waiting"
end

local function DrawBig()
    shown = Summons:Next()
    if InCombatLockdown() then
        big:SetText("In combat")
        return
    end
    Arm(shown)
    big:SetEnabled(shown ~= nil)
    if shown then
        local what = shown.kind == "accept" and Money(Summons:Trade().money) or shown.ride and First(shown.ride.name)
        big:SetText(LABELS[shown.kind]:format(what))
    else
        big:SetText(Idle())
    end
end

local function BigTip(tip)
    if not shown or not shown.ride then return end
    tip:Title(shown.ride.name)
    local leaving = {}
    for _, ride in ipairs(shown.leaving or {}) do leaving[#leaving + 1] = First(ride.name) end
    if #leaving > (shown.kind == "remove" and 1 or 0) then tip:Row("Removes", table.concat(leaving, ", ")) end
end

-- Your hotkey clicks it while it shows; the rest of the time the key does what it
-- always does. Bindings can't change in a fight, when the window is closed anyway.
local function FreeKey()
    if not InCombatLockdown() then ClearOverrideBindings(big) end
end

function Summons.BindKey()
    if not big or InCombatLockdown() then return end
    FreeKey()
    local key = addon.db.summons.key
    if key and big:IsVisible() then SetOverrideBindingClick(big, true, key, big:GetName()) end
end

local function CreateBig()
    big = CreateFrame("Button", "RichSnobsAHSummonButton", frame, "SecureActionButtonTemplate")
    big:SetSize(INNER, BIG_HEIGHT)
    big:SetPoint("TOPLEFT", PAD, -BIG_TOP)
    Flat.Dress(big, "primary", 15, "round8")
    big:RegisterForClicks("LeftButtonUp")
    big:SetAttribute("useOnKeyDown", false)
    -- What it says may be a moment old: a click only does what was on it.
    big:SetScript("PreClick", function()
        armed = nil
        if InCombatLockdown() then return end
        local step = Summons:Next()
        if Same(step, shown) then armed = step end
        Arm(armed)
    end)
    big:SetScript("PostClick", function()
        local step = armed
        armed = nil
        if step and step.leaving then Summons:Removed(step) end
        if step and step.kind == "summon" then Summons:Clicked(step.ride) end
        if step and step.kind == "invite" then Summons:Accept(step.ride) end
        if step and step.kind == "trade" then Summons:OpenTrade(step.ride) end
        Summons:MakeRaid(true)
        Draw()
    end)
    Flat.Hover(big, BigTip)
    big:HookScript("OnShow", Summons.BindKey)
    big:HookScript("OnHide", FreeKey)
end

-- The last moment to change it: in a fight a click must do nothing, and the window
-- is out of the way until it ends.
addon:On("PLAYER_REGEN_DISABLED", function()
    if not big then return end
    if frame.moving then frame:Drop() end
    Arm(nil)
    big:Disable()
    big:SetText("In combat")
    back = frame:IsShown()
    frame:Hide()
end)
addon:On("PLAYER_REGEN_ENABLED", function() Draw() end)

--------------------------------------------------------------------------------
-- What you offer, and whether it gets through
--------------------------------------------------------------------------------

local function OnPlaceClick(self)
    local own, items = addon.db.summons.place, {}
    items[1] = { text = ("Here (%s)"):format(Summons:Here()), on = own == nil, click = function() Summons:SetPlace(nil) end }
    if own then items[2] = { text = own, on = true, click = function() end } end
    items[#items + 1] = { text = "Other place", on = false, click = function()
        Flat.Ask(self, "Place", Summons:Place(), function(text) Summons:SetPlace(text) end)
    end }
    Flat.Menu(self, items)
end

local function OnPrice(text)
    local price = Price(text)
    if price and price < Summons.LOWEST then
        Summons:Note("Lowest price: " .. Money(Summons.LOWEST), "bad")
        price = Summons.LOWEST
    end
    if not price then return end
    Summons:SetPrice(price)
    if addon.Wuber:AutoPrice() then addon.Wuber:FollowNow() end
end

local function LiveTip(tip)
    local avoid = Summons:IsOpen() and addon.Wuber.returns
    if avoid then
        tip:Title("Avoid for " .. Clock(math.max(0, addon.Wuber.returnsUntil - GetTime())))
        for _, name in ipairs(avoid) do tip:Line(name) end
    end
    tip:Title("Active players")
    for _, channel in ipairs(addon.Wuber:Channels() or {}) do
        if channel.state == "speaking" or channel.state == "in" then
            tip:Row(channel.word, tostring(channel.players), channel.echoed and C.good or C.warn)
        end
    end
    if not Summons:IsOpen() then return end
    local live, asked, served = Summons.Wuber:Live(), Summons:Asked()
    tip:Title("This session")
    tip:Row("Riders looking", tostring(live.looking))
    tip:Row("Requests", tostring(asked))
    tip:Row("Rides", tostring(served))
end

-- What proves that you advertise: your own offer coming back from the channels.
local function DrawLive()
    local offer, open = frame.offer, Summons:IsOpen()
    offer.switch:SetOn(open)
    offer.switch:SetEnabled(not Summons:Blocked())
    frame.busy:SetShown(open)
    frame.busy:SetInk(Summons:IsBusy() and C.bad or nil)
    local text, color = "Off", C.dim
    if Summons:Blocked() then
        text = "Requires Wuber off"
    elseif open then
        local live, mine = Summons.Wuber:Live(), addon.Wuber.mine
        if mine and mine.roaming then
            local left = mine.roaming - GetTime()
            text, color = left > 0 and "Paused " .. Clock(left) or "Paused", C.bad
        elseif Summons:IsBusy() then
            text, color = "Busy", C.bad
        elseif live.joined == 0 then
            text, color = "Joining", C.warn
        elseif live.live == 0 then
            text, color = "Sending", C.warn
        else
            text, color = ("Live on %d %s"):format(live.live, live.live == 1 and "channel" or "channels"), C.good
        end
    elseif Summons:Late() then
        text = "Off · late riders"
    end
    offer.live:SetText(text)
    offer.live:SetTextColor(unpack(color))
    Flat.Tint(offer.dot, color)
    if open and offer.pulse and not offer.pulse:IsPlaying() then offer.pulse:Play() end
    if not open and offer.pulse then offer.pulse:Stop() end
end

local function CreateOffer()
    local offer = Flat.Card(frame, C.card)
    frame.offer = offer
    offer:SetSize(INNER, OFFER_HEIGHT)
    offer:SetPoint("TOPLEFT", PAD, -OFFER_TOP)

    offer.place = Flat.Button(offer, "", INNER - 96 - 22, 30, "soft", OnPlaceClick)
    offer.place:SetPoint("TOPLEFT", 8, -8)
    offer.place.label:SetJustifyH("LEFT")
    offer.place.label:ClearAllPoints()
    offer.place.label:SetPoint("LEFT", 28, 0)
    offer.place.label:SetPoint("RIGHT", -24, 0)
    local pin = Flat.Icon(offer.place, "pin", 14)
    pin:SetPoint("LEFT", 9, 0)
    local down = Flat.Icon(offer.place, "down", 12)
    down:SetPoint("RIGHT", -8, 0)

    offer.price = Flat.Input(offer, 96, 30, OnPrice, false, 12)
    offer.price:SetPoint("TOPRIGHT", -8, -8)
    offer.price:SetJustifyH("CENTER")
    function offer.price:Reset() self:SetText(UI.PlainMoney(addon.db.summons.price)) end

    offer.switch = Flat.Switch(offer, "Advertising", function(on)
        if on then Summons:Open() else Summons:Close() end
        addon.Wuber:Update()
    end)
    offer.switch:SetPoint("TOPLEFT", 10, -49)
    offer.live = Flat.Text(offer, 12, nil, "RIGHT", true)
    offer.live:SetPoint("TOPRIGHT", -10, -51)
    offer.dot = Flat.Icon(offer, "dot", 8)
    offer.dot:SetPoint("RIGHT", offer.live, "LEFT", -6, 0)
    if offer.dot.CreateAnimationGroup then
        offer.pulse = offer.dot:CreateAnimationGroup()
        local fade = offer.pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.3)
        fade:SetDuration(0.9)
        offer.pulse:SetLooping("BOUNCE")
    end
    local hover = CreateFrame("Frame", nil, offer)
    hover:SetPoint("TOPLEFT", offer.live, "TOPLEFT", -14, 4)
    hover:SetPoint("BOTTOMRIGHT", offer.live, "BOTTOMRIGHT", 0, -4)
    Flat.Hover(hover, LiveTip)
end

--------------------------------------------------------------------------------
-- Your riders
--------------------------------------------------------------------------------

-- Opens your chat for a whisper; text: what already stands in it, to send with Enter.
local function Tell(address, text)
    local Send = ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
    if not Send then return end
    Send(address)
    -- The game fills in the name a moment later and would wipe it.
    if text then C_Timer.After(0.1, function()
        local Active = ChatFrameUtil and ChatFrameUtil.GetActiveWindow or ChatEdit_GetActiveWindow
        local box = Active and Active()
        if box then box:Insert(text) end
    end) end
end
Summons.Tell = Tell

local function OnRiderClick(row)
    local data = row.data
    local ride, items = data.ride, {}
    local function Item(text, click, color) items[#items + 1] = { text = text, click = click, color = color } end
    if not ride then
        Item("Summon", function() Summons:AddMember(data.key) end)
    elseif ride.state == "asks" then
        Item("Invite", function() Summons:Accept(ride) end)
    elseif ride.over then
        Item("Summon again", function() Summons:Again(ride) end)
    elseif ride.inGroup and ride.state ~= "paid" then
        if ride.state ~= "waiting" or ride.walked then Item("Summon again", function() Summons:Again(ride) end) end
        Item("Open trade", function() Summons:OpenTrade(ride) end)
        Item("Mark paid", function() Summons:MarkPaid(ride) end)
    end
    Item("Add as clicker", function() Summons:AddClicker(data.name) end)
    Item("Whisper", function() Tell(ride and ride.address or data.name) end)
    local paid, inside = ride and ride.state == "paid", not ride or ride.inGroup
    if inside and not Summons:CanRemove() and (paid or not ride) then
        items[#items + 1] = { text = "Remove · Requires lead", click = function() end, off = true }
    elseif not ride then
        Item("Remove", function() Summons:RemoveMember(data.key) end, C.bad)
    else
        Item((paid or inside and Summons:CanRemove()) and "Remove" or "Decline", function() Summons:Refuse(ride) end, C.bad)
    end
    if ride then Item("Ignore", function() Summons:Ignore(ride.name) end, C.bad) end
    Flat.Menu(row, items)
end

local function ChannelsOf(ride) return addon.Wuber.ChannelsOfRider and addon.Wuber:ChannelsOfRider(ride.key) or {} end

-- Their earlier rides: how many, and when the last one was.
local function Past(data)
    return Summons.Income:Past(data.name, data.ride and data.ride.state == "paid")
end

local function RiderTip(tip, row)
    local ride = row.data.ride
    local past, last = Past(row.data)
    if not ride and past == 0 then return end
    tip:Title(row.data.name)
    if past > 0 then
        tip:Row("Earlier rides", tostring(past))
        tip:Row("Last ride", addon.Age(time() - last) .. " ago")
    end
    if not ride then return end
    if ride.said then tip:Line('"' .. ride.said .. '"') end
    if ride.fails > 0 then tip:Row("Failed summons", tostring(ride.fails)) end
    tip:Row(ride.over and ride.note or STATES[ride.state], addon.Age(GetTime() - ride.at), C.soft)
    local channels = ChannelsOf(ride)
    if channels[1] then tip:Row(channels[2] and "Channels" or "Channel", table.concat(channels, ", ")) end
end

local function MakeRider(row)
    row.name = Flat.Text(row, 12, nil, "LEFT", true)
    row.name:SetPoint("LEFT", 8, 0)
    row.past = Flat.Text(row, 10, C.soft)
    row.price = Flat.Text(row, 12, nil, "RIGHT")
    row.price:SetPoint("RIGHT", -8, 0)
    row.state = Flat.Text(row, 11)
    row.state:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.channel = Flat.Text(row, 10, C.dim)
    row.channel:SetPoint("LEFT", 152, -7)
    row.wait = Flat.Text(row, 10, nil, "RIGHT")
    row.wait:SetPoint("RIGHT", -8, -7)
    row.go = Flat.Button(row, "", 66, 22, "primary", function()
        local data = row.data
        if data.ride then Summons:Accept(data.ride) else Summons:AddMember(data.key) end
    end)
    row.go:SetPoint("RIGHT", -4, 0)
    row:SetScript("OnClick", OnRiderClick)
    Flat.Hover(row, RiderTip)
end

-- How long they have been waiting, under the price, which has the middle without it.
local function DrawWait(row)
    local ride = row.data.ride
    local waits, inside
    if ride then waits, inside = Summons:Waits(ride) end
    row.wait:SetText(waits and Clock(waits) or "")
    row.wait:SetTextColor(unpack(inside and (waits >= TOO_LONG and C.bad or waits >= LONG_WAIT and C.warn) or C.dim))
    local up, left = waits and 6 or 0, ride and (row.channel:GetText() or "") ~= "" and 6 or 0
    row.price:SetPoint("RIGHT", -8, up)
    row.state:SetPoint("LEFT", 152, left)
    row.state:SetPoint("RIGHT", row.price, "LEFT", -6, left - up)
end

local function DrawRider(row, data)
    local ride, color = data.ride, data.class and RAID_CLASS_COLORS[data.class]
    row.name:SetText(data.name)
    if color then row.name:SetTextColor(color.r, color.g, color.b) else row.name:SetTextColor(unpack(C.text)) end
    -- A small number behind the name of those who were here before.
    local past = Past(data)
    row.past:SetText(past > 0 and tostring(past) or "")
    local room = NAME_WIDTH - (past > 0 and row.past:GetStringWidth() + 5 or 0)
    row.name:SetPoint("RIGHT", row, "LEFT", 8 + room, 0)
    row.past:SetPoint("LEFT", 13 + math.min(room, row.name:GetUnboundedStringWidth()), 0)
    local asks = not ride or ride.state == "asks"
    row.go:SetShown(asks)
    row.go:SetText(ride and "Invite" or "Summon")
    row.go:SetKind(ride and "primary" or "soft")
    row.price:SetText((asks or ride.over) and "" or Money(ride.price))
    -- The channel stands under the state, which has the middle without one.
    local channels = ride and ChannelsOf(ride) or {}
    row.channel:SetText((channels[1] or "") .. (channels[2] and " +" .. #channels - 1 or ""))
    DrawWait(row)
    if not ride then
        row.state:SetText("In group")
        row.state:SetTextColor(unpack(C.dim))
        return
    end
    local paid = ride.state == "paid" and not ride.over
    row.state:SetText(not paid and (ride.note or ride.walked and "Arrived") or STATES[ride.state]
        .. (ride.state == "queued" and ride.position and (" #%d"):format(ride.position) or ""))
    row.state:SetTextColor(unpack(paid and C.good or ride.note and ride.state ~= "casting" and C.bad
        or ride.state == "asks" and C.warn or C.soft))
end

--------------------------------------------------------------------------------
-- Who didn't pay
--------------------------------------------------------------------------------

local function CreateDebt()
    local card = Flat.Card(frame, C.raised)
    card:Hide()
    card:SetFrameLevel(frame:GetFrameLevel() + 20)
    card:EnableMouse(true)
    card:SetSize(INNER, DEBT_HEIGHT)
    card:SetPoint("TOPLEFT", PAD, -CHANNELS_TOP + 4)
    Flat.Shape(card, "ring8", C.over, 1, "BORDER"):SetAllPoints()
    card.close = Flat.IconButton(card, "close", 24, function() Summons:CloseDebt() end)
    card.close:SetPoint("RIGHT", -8, 0)
    card.ignore = Flat.Button(card, "Ignore", 66, 26, "soft", function() Summons:Ignore(Summons:Debt().name) end)
    card.ignore:SetPoint("RIGHT", card.close, "LEFT", -6, 0)
    card.name = Flat.Text(card, 12, nil, "LEFT", true)
    card.name:SetPoint("TOPLEFT", 12, -12)
    card.name:SetPoint("RIGHT", card.ignore, "LEFT", -8, 0)
    card.owed = Flat.Text(card, 11, C.bad)
    card.owed:SetPoint("BOTTOMLEFT", 12, 12)
    frame.debt = card
end

local function DrawDebt()
    local debt = Summons:Debt()
    frame.debt:SetShown(debt ~= nil)
    if not debt then return end
    frame.debt.name:SetText(debt.name)
    frame.debt.owed:SetText(STATES.landed .. " " .. Money(debt.owed))
end

--------------------------------------------------------------------------------
-- Your clickers at this place
--------------------------------------------------------------------------------

-- Those in your group and those of other places are offered, a name can be typed.
local function OnAddClicker(self)
    local items, have = { { text = "Add clicker" } }, {}
    for _, clicker in ipairs(Summons:Clickers()) do have[clicker.key] = true end
    local function Offer(name)
        if have[name:lower()] or #items > 12 then return end
        have[name:lower()] = true
        items[#items + 1] = { text = name, click = function() Summons:AddClicker(name) end }
    end
    for _, helper in ipairs(Summons:Helpers()) do Offer(helper.name) end
    for _, names in pairs(addon.db.summons.clickers) do
        for _, name in ipairs(names) do Offer(name) end
    end
    for _, ride in ipairs(Summons:Rides()) do
        if ride.inGroup then Offer(ride.name) end
    end
    local function Type()
        Flat.Ask(self, "Clicker name", "", function(text) Summons:AddClicker(text) end)
    end
    if #items == 1 then return Type() end
    items[#items + 1] = { text = "Other name", click = Type, color = C.accent }
    Flat.Menu(self, items)
end

-- One click invites all that aren't there. A tick is one in your group.
local function OnClickers(self)
    local items, missing = { { text = Summons:Place() } }, 0
    for _, clicker in ipairs(Summons:Clickers()) do
        if clicker.state ~= "here" and clicker.state ~= "off" then missing = missing + 1 end
        items[#items + 1] = { text = clicker.name, on = clicker.state == "here", color = clicker.state == "off" and C.bad
            or clicker.state == "invited" and C.warn or nil, click = function()
            Flat.Menu(self, {
                { text = "Summon", off = clicker.state ~= "here", on = Summons:Lift(clicker.key) ~= nil,
                    click = function() Summons:LiftClicker(clicker.key) end },
                { text = "Whisper", click = function() Tell(clicker.name) end },
                { text = "Delete", color = C.bad, click = function() Summons:RemoveClicker(clicker.key) end } })
        end }
    end
    if #items > 1 then
        table.insert(items, 2, { text = missing > 0 and ("Invite %d"):format(missing) or "Invite", off = missing == 0,
            color = C.accent, click = function() Summons:InviteClickers() end })
    end
    items[#items + 1] = { text = "Add clicker", color = C.accent, click = function() OnAddClicker(self) end }
    Flat.Menu(self, items)
end

--------------------------------------------------------------------------------
-- The channels and the other drivers here, in short
--------------------------------------------------------------------------------

local CHIP_COLORS = { speaking = C.good, ["in"] = C.accent }

local function Chip(i)
    local chip = frame.chips[i]
    if not chip then
        chip = Flat.Card(frame, C.card, "round5")
        chip:SetSize(CHIP_WIDTH, CHIP_HEIGHT)
        chip:SetPoint("TOPLEFT", PAD + (i - 1) % CHIP_COLUMNS * (CHIP_WIDTH + CHIP_GAP),
            -CHANNELS_TOP - 20 - math.floor((i - 1) / CHIP_COLUMNS) * (CHIP_HEIGHT + CHIP_GAP))
        chip.ring = Flat.Shape(chip, "ring5", C.line, 1, "ARTWORK")
        chip.ring:SetAllPoints()
        chip.word = Flat.Text(chip, 11, nil, "CENTER", true)
        chip.word:SetPoint("TOP", 0, -4)
        chip.players = Flat.Text(chip, 10, C.soft, "CENTER")
        chip.players:SetPoint("BOTTOM", 0, 7)
        Flat.Hover(chip, Summons.ChannelTip)
        Summons.DressChannel(chip, 6, 6, 3)
        chip.sign:SetPoint("BOTTOMRIGHT", -5, 9)
        frame.chips[i] = chip
    end
    return chip
end

local function DrawChannels()
    local channels, active
    if addon.Wuber.Channels then channels, active = addon.Wuber:Channels() end
    channels = channels or {}
    local any = false
    for i, channel in ipairs(channels) do
        local chip = Chip(i)
        local joined = channel.state == "speaking" or channel.state == "in"
        any = any or joined
        chip.data = channel
        chip.word:SetText(channel.word)
        chip.word:SetTextColor(unpack(CHIP_COLORS[channel.state] or C.dim))
        chip.players:SetText(joined and tostring(channel.players) or channel.state == "full" and "Full" or "-")
        chip.players:SetTextColor(unpack(joined and C.text or C.dim))
        Summons.MarkChannel(chip, channel)
        chip:Show()
    end
    for i = #channels + 1, #frame.chips do frame.chips[i]:Hide() end
    frame.active:SetText(any and ("%d active"):format(active) or "")
end

local function MakeDriver(row)
    row.price = Flat.Text(row, 12, nil, "RIGHT", true)
    row.price:SetPoint("RIGHT", -8, 0)
    row.rate = Flat.Text(row, 12, nil, "RIGHT")
    row.name = Flat.Text(row, 12)
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetPoint("RIGHT", row.rate, "LEFT", -8, 0)
    row:SetScript("OnClick", Summons.DriverMenu)
    Flat.Hover(row, Summons.DriverTip)
end

-- A price that shares riders is green, as on the page Here.
local function DrawDriver(row, data)
    local color = data.mine and C.accent or data.state == "open" and C.text or C.dim
    row.name:SetText(data.name)
    row.name:SetTextColor(unpack(color))
    row.price:SetText(Summons.PriceText(data))
    row.price:SetTextColor(unpack((data.shares or data.even) and C.good or color))
    row.rate:SetPoint("RIGHT", -8 - math.max(PRICE_WIDTH, math.ceil(row.price:GetStringWidth()) + 10), 0)
    row.rate:SetText(data.perHour and addon.Wuber.Rate(data.perHour) .. "/h" or "")
    row.rate:SetTextColor(unpack(data.perHour and data.perHour > 0 and data.state == "open" and C.soft or C.dim))
end

-- The cheapest first, you among them while you advertise.
local function DrawDrivers()
    local list, others = {}, 0
    for _, row in ipairs(addon.Wuber.rows or {}) do
        if not row.mine or row.state ~= "closed" then list[#list + 1] = row end
        if not row.mine then others = others + 1 end
    end
    frame.drivers:SetData(list, "No drivers here")
    frame.others:SetText(others > 0 and tostring(others) or "")
    frame.DrawPrices()
    -- Prices with copper leave no room for it.
    local buttons = frame.share:IsShown() and frame.match:GetWidth() + 6 + frame.share:GetWidth() + 6 or 0
    frame.others:SetShown(frame.head:GetStringWidth() + 6 + frame.others:GetStringWidth() + buttons <= INNER)
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local function SwitchWuber(on)
    addon:Confirm(on and "Switch Wuber on and reload?" or "Switch Wuber off and reload?", function()
        if on then C_AddOns.EnableAddOn("Wuber") else C_AddOns.DisableAddOn("Wuber") end
        ReloadUI()
    end)
end
Summons.SwitchWuber = SwitchWuber

-- What the last 60 minutes brought.
local function DrawHour()
    local hour = frame.hour
    local rides, gold = Summons.Income:LastHour()
    hour.gold:SetText(math.floor(gold / 10000 + 0.5) .. "g/h")
    hour.gold:SetTextColor(unpack(gold > 0 and C.gold or C.dim))
    hour.rides:SetText(rides .. " rides/h")
    hour:SetWidth(math.ceil(hour.gold:GetStringWidth() + 10 + hour.rides:GetStringWidth()))
end

local function HourTip(tip)
    local rides, gold, tips = Summons.Income:LastHour()
    tip:Title("Last hour")
    tip:Row("Gold", Money(gold), C.gold)
    if tips > 0 then tip:Row("Tips", Money(tips), C.gold) end
    tip:Row("Rides", tostring(rides))
end

local function DrawShards()
    local count = Summons:Shards()
    frame.shard:SetShown(count ~= nil)
    frame.shards:SetText(count or "")
    frame.shards:SetTextColor(unpack(count == 0 and C.bad or count and count <= FEW_SHARDS and C.warn or C.dim))
end

local function DrawPage()
    if addon.db.summons.small then return end
    Summons.Pages[frame.tabs.selected]:Draw()
end

local function DrawNow()
    queued = false
    if not frame or not frame:IsShown() then return end
    local blocked = Summons:Blocked()
    frame.offer.place:SetText(Summons:Place())
    if not frame.offer.price:HasFocus() then frame.offer.price:Reset() end
    if not InCombatLockdown() then
        big:SetShown(not blocked)
        frame.wuber:SetShown(blocked ~= nil)
    end
    DrawBig()
    DrawDebt()
    DrawLive()
    DrawHour()
    DrawShards()
    DrawChannels()
    DrawDrivers()

    local list = {}
    for _, ride in ipairs(Summons:Rides()) do
        list[#list + 1] = { key = ride.key, name = ride.name, class = Summons:ClassOf(ride.key), ride = ride }
    end
    local riders = #list
    for _, helper in ipairs(Summons:Helpers()) do list[#list + 1] = helper end
    frame.riders:SetData(list, "No riders")
    frame.count:SetText(riders > 0 and tostring(riders) or "")
    DrawPage()
    Flat.RefreshTip()
end

-- Several things often change in one frame.
function Draw()
    if queued then return end
    queued = true
    C_Timer.After(0, DrawNow)
end
Summons.Draw = function() Draw() end

local function Place()
    frame:ClearAllPoints()
    local spot = addon.db.summons.spot
    if spot then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", spot.x, spot.y)
    else
        frame:SetPoint("TOPLEFT", UIParent, "CENTER", ACCEPT_X - LEFT / 2, HEIGHT / 2)
    end
end

-- Folds the right half away or back.
local function Fold(small)
    if InCombatLockdown() then return end
    addon.db.summons.small = small
    frame:SetWidth(small and LEFT or LEFT + RIGHT)
    frame.right:SetShown(not small)
    frame.fold:SetPoint("TOPLEFT", LEFT - PAD - (small and 48 or 24), -10)
    Flat.Tint(frame.fold.icon, C.soft)
    frame.fold.icon:SetTexture("Interface\\AddOns\\RichSnobsAH\\Media\\" .. (small and "right" or "left"))
    Draw()
end

local function CreateRight()
    local right = CreateFrame("Frame", nil, frame)
    frame.right = right
    right:SetPoint("TOPLEFT", LEFT, 0)
    right:SetSize(RIGHT, HEIGHT)
    local edge = Flat.Shape(right, nil, C.line, 1, "ARTWORK")
    edge:SetWidth(1)
    edge:SetPoint("TOPLEFT", 0, -PAD)
    edge:SetPoint("BOTTOMLEFT", 0, PAD)
    local bar = CreateFrame("Frame", nil, right)
    bar:SetPoint("TOPLEFT", 8, -8)
    bar:SetSize(RIGHT - 50, 30)
    local names = {}
    for i, page in ipairs(Summons.Pages) do names[i] = page.name end
    frame.tabs = Flat.Tabs(bar, names, function(index)
        addon.db.summons.tab = index
        for i, page in ipairs(Summons.Pages) do
            if i == index and not page.frame then
                page.frame = CreateFrame("Frame", nil, right)
                page.frame:SetPoint("TOPLEFT", PAD, -HEAD - 8)
                page.frame:SetPoint("BOTTOMRIGHT", -PAD, PAD)
                page:Create(page.frame)
            end
            if page.frame then page.frame:SetShown(i == index) end
        end
        Flat.HideTip()
        Draw()
    end)
end

local function Create()
    frame = CreateFrame("Frame", "RichSnobsAHSummons", UIParent)
    frame:Hide()
    frame:SetSize(LEFT + RIGHT, HEIGHT)
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
    local shadow = Flat.Shape(frame, "shadow", C.black, 0.55, "BACKGROUND")
    shadow:SetPoint("TOPLEFT", -32, 28)
    shadow:SetPoint("BOTTOMRIGHT", 32, -36)
    local back = Flat.Shape(frame, "round8", C.back, 0.98, "BORDER")
    back:SetAllPoints()
    local ring = Flat.Shape(frame, "ring8", C.line, 1, "ARTWORK")
    ring:SetAllPoints()
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        self.moving = true
        self:StartMoving()
    end)
    function frame:Drop()
        self.moving = false
        self:StopMovingOrSizing()
        addon.db.summons.spot = { x = self:GetLeft(), y = self:GetTop() }
        Place()
    end
    frame:SetScript("OnDragStop", function(self)
        if self.moving then self:Drop() end
    end)

    local title = Flat.Text(frame, 15, nil, "LEFT", true)
    title:SetPoint("TOPLEFT", PAD, -15)
    title:SetText("Summons")
    frame.shard = Flat.Icon(frame, "shard", 14, { 1, 1, 1 })
    -- The game doesn't know a new picture before its next start: a diamond until then.
    if not frame.shard:GetTextureFileID() then
        frame.shard:Hide()
        frame.shard = Flat.Text(frame, 12, SHARD_COLOR)
        frame.shard:SetText("◆")
    end
    frame.shard:SetPoint("LEFT", title, "RIGHT", 9, 0)
    frame.shards = Flat.Text(frame, 11, C.dim)
    frame.shards:SetPoint("LEFT", title, "RIGHT", 27, 0)
    frame.close = Flat.IconButton(frame, "close", 24, function() addon:ToggleSummons() end)
    frame.close:SetPoint("TOPRIGHT", -10, -10)
    frame.fold = Flat.IconButton(frame, "left", 24, function() Fold(not addon.db.summons.small) end)
    frame.fold:SetPoint("TOPLEFT", LEFT - PAD - 24, -10)
    frame.hour = CreateFrame("Frame", nil, frame)
    frame.hour:SetSize(10, 24)
    frame.hour:SetPoint("RIGHT", frame.fold, "LEFT", -8, 0)
    frame.hour.rides = Flat.Text(frame.hour, 11, C.soft, "RIGHT")
    frame.hour.rides:SetPoint("RIGHT")
    frame.hour.gold = Flat.Text(frame.hour, 11, C.gold, "RIGHT")
    frame.hour.gold:SetPoint("RIGHT", frame.hour.rides, "LEFT", -10, 0)
    Flat.Hover(frame.hour, HourTip)
    frame.hour:SetMouseClickEnabled(false) -- so that the window can still be dragged by it

    CreateOffer()
    CreateBig()
    frame.wuber = Flat.Button(frame, "Switch Wuber off", INNER, BIG_HEIGHT, "primary", function() SwitchWuber(false) end)
    frame.wuber:SetPoint("TOPLEFT", PAD, -BIG_TOP)

    local riders = Flat.Text(frame, 12, C.soft, "LEFT", true)
    riders:SetPoint("TOPLEFT", PAD, -RIDERS_TOP)
    riders:SetText("Riders")
    frame.count = Flat.Text(frame, 12, C.dim)
    frame.count:SetPoint("LEFT", riders, "RIGHT", 6, 0)
    frame.riders = Flat.List(frame, RIDER_HEIGHT, MakeRider, DrawRider)
    frame.riders:SetPoint("TOPLEFT", PAD - 6, -RIDERS_TOP - 22)
    frame.riders:SetSize(INNER + 14, RIDER_ROWS * RIDER_HEIGHT)

    frame.busy = Flat.Button(frame, "Busy", 54, 22, "soft", function() Summons:SetBusy(not Summons:IsBusy()) end)
    Flat.Hover(frame.busy, function(tip) tip:Title("Direct requests only") end)
    frame.clickers = Flat.Button(frame, "Clickers", 72, 22, "soft", OnClickers)
    frame.clickers:SetPoint("TOPRIGHT", frame, "TOPLEFT", LEFT - PAD, -RIDERS_TOP + 4)
    frame.busy:SetPoint("RIGHT", frame.clickers, "LEFT", -6, 0)

    frame.chips = {}
    local channels = Flat.Text(frame, 12, C.soft, "LEFT", true)
    channels:SetPoint("TOPLEFT", PAD, -CHANNELS_TOP)
    channels:SetText("Channels")
    frame.active = Flat.Text(frame, 12, C.dim, "RIGHT")
    frame.active:SetPoint("TOPRIGHT", frame, "TOPLEFT", LEFT - PAD, -CHANNELS_TOP)
    local drivers = Flat.Text(frame, 12, C.soft, "LEFT", true)
    drivers:SetPoint("TOPLEFT", PAD, -DRIVERS_TOP)
    drivers:SetText("Drivers")
    frame.head = drivers
    frame.others = Flat.Text(frame, 12, C.dim)
    frame.others:SetPoint("LEFT", drivers, "RIGHT", 6, 0)
    frame.match, frame.DrawPrices, frame.share = Summons.PriceButtons(frame, 92, 22, "soft")
    frame.match:SetPoint("TOPRIGHT", frame, "TOPLEFT", LEFT - PAD, -DRIVERS_TOP + 4)
    frame.drivers = Flat.List(frame, DRIVER_HEIGHT, MakeDriver, DrawDriver)
    frame.drivers:SetPoint("TOPLEFT", PAD - 8, -DRIVERS_TOP - 24)
    frame.drivers:SetSize(INNER + 16, DRIVER_ROWS * DRIVER_HEIGHT)

    CreateDebt()
    CreateRight()
    frame:SetScript("OnShow", function()
        Summons.looking = true
        Draw()
    end)
    frame:SetScript("OnHide", function()
        Summons.looking = false
        Flat.CloseAll()
    end)
    Place()
    frame.tabs:Select(math.min(addon.db.summons.tab or 1, #Summons.Pages))
    Fold(addon.db.summons.small)
end

local function Show(on)
    if InCombatLockdown() then
        addon:Print("Unavailable in combat")
        return false
    end
    if not frame then Create() end
    frame:SetShown(on)
    addon.db.summons.shown = on
    if on then addon.Wuber:Update() end
    return true
end

function addon:ToggleSummons() Show(not (frame and frame:IsShown())) end

-- Opens the window at a page by its name; closes it when it is there already.
function addon:ShowSummonsPage(name)
    for i, page in ipairs(Summons.Pages) do
        if page.name == name then
            if frame and frame:IsShown() and frame.tabs.selected == i and not self.db.summons.small then return Show(false) end
            if not Show(true) then return end
            Fold(false)
            frame.tabs:Select(i)
        end
    end
end

addon:Listen("SUMMONS", function() Draw() end)
addon:Listen("WUBER", function() Draw() end)
addon:Listen("SUMMONS_TICK", function()
    if not frame or not frame:IsShown() then return end
    DrawLive()
    DrawHour()
    DrawShards()
    DrawChannels()
    for _, row in ipairs(frame.riders.rows) do
        if row:IsShown() and row.data then DrawWait(row) end
    end
    if not addon.db.summons.small and Summons.Pages[frame.tabs.selected].ticks then DrawPage() end
    Flat.RefreshTip()
end)

local function Call(sound)
    if sound then PlaySound(sound, "Master") end
    if FlashClientIcon then FlashClientIcon() end
end
-- A new customer is in your group; without the sound the game still flashes in the taskbar.
addon:Listen("SUMMONS_JOINED", function()
    Call(addon.db.summons.joinSound and (SOUNDKIT and SOUNDKIT.READY_CHECK or 8960))
end)
addon:Listen("SUMMONS_UNPAID", function(ride)
    UIErrorsFrame:AddMessage(ride.name .. ": not paid", 1, 0.82, 0)
    Call(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
end)

-- Selling goes on over a /reload, and then the window is there as well, after the
-- fight if you were in one.
local function Return()
    if addon.db.summons.shown or Summons:IsOpen() then Show(true) end
end
addon:Listen("LOGIN", function()
    if InCombatLockdown() then back = true else Return() end
end)
addon:On("PLAYER_REGEN_ENABLED", function()
    if back then Return() end
    back = false
end)
