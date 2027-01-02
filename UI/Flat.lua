-- The look of the summons window: plain dark surfaces, one accent color, the font
-- Inter and a few shapes of our own (Media). Nothing here is a template of the
-- game's, so everything a window needs is made here: texts, buttons, switches,
-- tabs, lists, boxes to type in, menus and tooltips.

local _, addon = ...

local MEDIA = "Interface\\AddOns\\RichSnobsAH\\Media\\"
local REGULAR, BOLD = MEDIA .. "Inter-Medium.ttf", MEDIA .. "Inter-SemiBold.ttf"
local WHEEL = 3             -- rows a turn of the wheel moves a list by
local REOPEN = 0.3          -- seconds in which a click on a menu's owner only closes it

local Flat = {}
addon.Flat = Flat

local function Hex(text)
    return { tonumber(text:sub(1, 2), 16) / 255, tonumber(text:sub(3, 4), 16) / 255, tonumber(text:sub(5, 6), 16) / 255 }
end

local COLORS = {
    back = Hex("101217"), card = Hex("171a21"), raised = Hex("20242d"), over = Hex("2a2f3a"), line = Hex("272c36"),
    text = Hex("e8eaee"), soft = Hex("a3abb9"), dim = Hex("6b7382"), white = { 1, 1, 1 }, black = { 0, 0, 0 },
    accent = Hex("4c8dff"), lit = Hex("6ba1ff"), good = Hex("3fc989"), bad = Hex("f2616a"), warn = Hex("f0b44c"), gold = Hex("f2c14e"),
}
Flat.colors = COLORS

-- "|cff...text|r"
function Flat.Paint(text, color)
    return ("|cff%02x%02x%02x%s|r"):format(color[1] * 255 + 0.5, color[2] * 255 + 0.5, color[3] * 255 + 0.5, text)
end

Flat.Money = addon.PlainMoney

--------------------------------------------------------------------------------
-- Surfaces and texts
--------------------------------------------------------------------------------

-- [name] = the pixels of its edge that keep their size when it is stretched.
local SLICES = { round8 = 10, ring8 = 10, round5 = 6, ring5 = 6, shadow = 48 }

-- A shape of Media in a color: "round8", "ring5", "dot", an icon ... Nil is a plain
-- rectangle.
function Flat.Shape(parent, name, color, alpha, layer)
    local shape = parent:CreateTexture(nil, layer or "BACKGROUND")
    if name then
        shape:SetTexture(MEDIA .. name)
        if SLICES[name] and shape.SetTextureSliceMargins then
            shape:SetTextureSliceMargins(SLICES[name], SLICES[name], SLICES[name], SLICES[name])
        end
        shape:SetVertexColor(color[1], color[2], color[3], alpha or 1)
    else
        shape:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    end
    return shape
end

local function Tint(shape, color, alpha) shape:SetVertexColor(color[1], color[2], color[3], alpha or 1) end
Flat.Tint = Tint

-- A frame with a rounded surface, as .back.
function Flat.Card(parent, color, name)
    local card = CreateFrame("Frame", nil, parent)
    card.back = Flat.Shape(card, name or "round8", color or COLORS.card)
    card.back:SetAllPoints()
    return card
end

local fonts = {}
local function Font(size, bold)
    local id = (bold and "Bold" or "") .. size
    if not fonts[id] then
        fonts[id] = CreateFont("RichSnobsAHFlat" .. id)
        fonts[id]:SetFont(bold and BOLD or REGULAR, size, "")
    end
    return fonts[id]
end

function Flat.Text(parent, size, color, justify, bold)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(Font(size or 12, bold))
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    text:SetTextColor(unpack(color or COLORS.text))
    return text
end

function Flat.Icon(parent, name, size, color)
    local icon = Flat.Shape(parent, name, color or COLORS.soft, 1, "ARTWORK")
    icon:SetSize(size, size)
    return icon
end

function Flat.Line(parent)
    local line = Flat.Shape(parent, nil, COLORS.line, 1, "ARTWORK")
    line:SetHeight(1)
    return line
end

--------------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------------

local TIP_ROW, TIP_WIDEST = 18, 280
local tip
local tipOwner, tipBuild

local function TipLine()
    tip.used = tip.used + 1
    local line = tip.lines[tip.used]
    if not line then
        line = { left = Flat.Text(tip, 12), right = Flat.Text(tip, 12, nil, "RIGHT") }
        tip.lines[tip.used] = line
    end
    line.left:SetWordWrap(false)
    line.left:SetWidth(0)
    line.right:SetText("")
    line.left:Show()
    line.right:Show()
    return line
end

local function CreateTip()
    tip = Flat.Card(UIParent, COLORS.raised)
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    Flat.Shape(tip, "ring8", COLORS.over, 1, "BORDER"):SetAllPoints()
    tip.lines, tip.used = {}, 0

    function tip:Title(text, color)
        local line = TipLine()
        line.left:SetFontObject(Font(12, true))
        line.left:SetText(text)
        line.left:SetTextColor(unpack(color or COLORS.text))
    end
    function tip:Line(text, color)
        local line = TipLine()
        line.left:SetFontObject(Font(12))
        line.left:SetText(text)
        line.left:SetTextColor(unpack(color or COLORS.soft))
        if line.left:GetStringWidth() > TIP_WIDEST then
            line.left:SetWordWrap(true)
            line.left:SetWidth(TIP_WIDEST)
        end
    end
    function tip:Row(left, right, color, leftColor)
        local line = TipLine()
        line.left:SetFontObject(Font(12))
        line.left:SetText(left)
        line.left:SetTextColor(unpack(leftColor or COLORS.soft))
        line.right:SetText(right)
        line.right:SetTextColor(unpack(color or COLORS.text))
    end
end

local function DrawTip()
    tip.used = 0
    tipBuild(tip, tipOwner)
    if tip.used == 0 then return tip:Hide() end
    local wide, top = 0, 10
    for i, line in ipairs(tip.lines) do
        if i > tip.used then
            line.left:Hide()
            line.right:Hide()
        else
            local right = line.right:GetText()
            local both = line.left:GetStringWidth() + (right and right ~= "" and line.right:GetStringWidth() + 24 or 0)
            wide = math.max(wide, both)
            line.left:ClearAllPoints()
            line.left:SetPoint("TOPLEFT", 12, -top)
            line.right:ClearAllPoints()
            line.right:SetPoint("TOPRIGHT", -12, -top)
            top = top + math.max(TIP_ROW, math.ceil(line.left:GetStringHeight()) + 4)
        end
    end
    tip:SetSize(math.ceil(wide) + 24, top + 6)
    tip:Show()
end

-- build(tip, owner) fills it with tip:Title, tip:Line and tip:Row; with nothing
-- none shows.
function Flat.ShowTip(owner, build)
    if not tip then CreateTip() end
    tipOwner, tipBuild = owner, build
    tip:ClearAllPoints()
    tip:SetPoint("BOTTOMLEFT", owner, "TOPRIGHT", 2, 2)
    DrawTip()
end

function Flat.HideTip(owner)
    if tip and (not owner or owner == tipOwner) then
        tipOwner = nil
        tip:Hide()
    end
end

-- The numbers in it go on while it shows.
function Flat.RefreshTip()
    if not tip or not tipOwner then return end
    if tipOwner:IsVisible() then DrawTip() else Flat.HideTip() end
end

-- Shows a tooltip while the mouse is over a frame, beside its other scripts.
function Flat.Hover(frame, build)
    frame:EnableMouse(true)
    frame:HookScript("OnEnter", function(self) Flat.ShowTip(self, build) end)
    frame:HookScript("OnLeave", function(self) Flat.HideTip(self) end)
end

--------------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------------

-- The surface, the one under the mouse, and the text.
local KINDS = {
    primary = { COLORS.accent, COLORS.lit, COLORS.white },
    soft = { COLORS.raised, COLORS.over, COLORS.text },
    ghost = { COLORS.card, COLORS.raised, COLORS.soft },
}

local function PaintButton(button)
    local kind, on = KINDS[button.kind], button:IsEnabled()
    Tint(button.back, on and (button.hovered and kind[2] or kind[1]) or COLORS.raised, on and 1 or 0.6)
    local color = on and (button.ink or kind[3]) or COLORS.dim
    if button.label then button.label:SetTextColor(unpack(color)) end
    if button.icon then Tint(button.icon, color) end
end

-- Gives any button the look; the big secure one is made elsewhere. ink: another
-- color for its text, nil for the usual one.
function Flat.Dress(button, kind, size, shape)
    button.kind = kind or "soft"
    button.back = Flat.Shape(button, shape or "round5", COLORS.raised)
    button.back:SetAllPoints()
    button.label = Flat.Text(button, size or 12, nil, "CENTER", kind == "primary")
    button.label:SetPoint("LEFT", 6, 0)
    button.label:SetPoint("RIGHT", -6, 0)
    button:SetMotionScriptsWhileDisabled(true)
    function button:SetText(text) self.label:SetText(text) end
    function button:GetText() return self.label:GetText() end
    -- As wide as its text, and more beside it, but not below this.
    function button:Fit(least, more)
        self:SetWidth(math.max(least, math.ceil(self.label:GetUnboundedStringWidth()) + 16 + (more or 0)))
    end
    function button:SetKind(new)
        self.kind = new
        PaintButton(self)
    end
    function button:SetInk(color)
        self.ink = color
        PaintButton(self)
    end
    button:HookScript("OnEnter", function(self)
        self.hovered = true
        PaintButton(self)
    end)
    button:HookScript("OnLeave", function(self)
        self.hovered = false
        PaintButton(self)
    end)
    button:HookScript("OnEnable", PaintButton)
    button:HookScript("OnDisable", PaintButton)
    PaintButton(button)
end

function Flat.Button(parent, text, width, height, kind, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    Flat.Dress(button, kind)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

-- One with nothing but an icon.
function Flat.IconButton(parent, name, size, onClick, word)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.kind = "ghost"
    button.back = Flat.Shape(button, "round5", COLORS.card)
    button.back:SetAllPoints()
    button.icon = Flat.Icon(button, name, size - 8)
    button.icon:SetPoint("CENTER")
    button:SetScript("OnEnter", function(self)
        self.hovered = true
        PaintButton(self)
    end)
    button:SetScript("OnLeave", function(self)
        self.hovered = false
        PaintButton(self)
    end)
    button:SetScript("OnClick", onClick)
    if word then Flat.Hover(button, function(t) t:Title(word) end) end
    PaintButton(button)
    return button
end

-- An on/off switch with its label left of it or right of it.
function Flat.Switch(parent, label, onChange)
    local switch = CreateFrame("Button", nil, parent)
    switch:SetSize(34, 18)
    switch.track = Flat.Shape(switch, "round8", COLORS.over)
    switch.track:SetAllPoints()
    switch.knob = Flat.Shape(switch, "dot", COLORS.text, 1, "ARTWORK")
    switch.knob:SetSize(14, 14)
    switch.label = Flat.Text(switch, 12)
    switch.label:SetPoint("LEFT", switch, "RIGHT", 8, 0)
    switch.label:SetText(label)
    switch:SetHitRectInsets(0, -(switch.label:GetStringWidth() + 10), 0, 0)
    function switch:SetOn(on)
        self.on = on and true or false
        self.knob:ClearAllPoints()
        self.knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
        Tint(self.track, on and COLORS.accent or COLORS.over)
        Tint(self.knob, on and COLORS.white or COLORS.soft)
    end
    switch:SetScript("OnClick", function(self)
        self:SetOn(not self.on)
        onChange(self.on)
    end)
    switch:SetOn(false)
    return switch
end

-- Names in a row, the open one underlined.
function Flat.Tabs(parent, names, onSelect)
    local tabs, before = { buttons = {} }, nil
    for i, name in ipairs(names) do
        local tab = CreateFrame("Button", nil, parent)
        tab.label = Flat.Text(tab, 12, COLORS.soft, "CENTER", true)
        tab.label:SetPoint("CENTER")
        tab.label:SetText(name)
        tab:SetSize(math.ceil(tab.label:GetStringWidth()) + 20, 30)
        tab.under = Flat.Shape(tab, nil, COLORS.accent, 1, "ARTWORK")
        tab.under:SetHeight(2)
        tab.under:SetPoint("BOTTOMLEFT", 10, 0)
        tab.under:SetPoint("BOTTOMRIGHT", -10, 0)
        if before then tab:SetPoint("LEFT", before, "RIGHT") else tab:SetPoint("BOTTOMLEFT") end
        before = tab
        local function Color(over) tab.label:SetTextColor(unpack((over or tabs.selected == i) and COLORS.text or COLORS.soft)) end
        tab:SetScript("OnEnter", function() Color(true) end)
        tab:SetScript("OnLeave", function() Color(false) end)
        tab:SetScript("OnClick", function() tabs:Select(i) end)
        tab.Color = Color
        tabs.buttons[i] = tab
    end
    function tabs:Select(index)
        self.selected = index
        for i, tab in ipairs(self.buttons) do
            tab.under:SetShown(i == index)
            tab.Color(false)
        end
        onSelect(index)
    end
    return tabs
end

-- A few words of which one is picked, on one surface.
function Flat.Choice(parent, names, onSelect)
    local choice, at = Flat.Card(parent, COLORS.raised, "round5"), 2
    choice.buttons = {}
    for i, name in ipairs(names) do
        local button = CreateFrame("Button", nil, choice)
        button.back = Flat.Shape(button, "round5", COLORS.over)
        button.back:SetAllPoints()
        button.label = Flat.Text(button, 11, nil, "CENTER")
        button.label:SetPoint("CENTER")
        button.label:SetText(name)
        local width = math.ceil(button.label:GetStringWidth()) + 16
        button:SetSize(width, 20)
        button:SetPoint("LEFT", at, 0)
        at = at + width
        button:SetScript("OnClick", function() choice:Select(i) end)
        choice.buttons[i] = button
    end
    choice:SetSize(at + 2, 24)
    function choice:Mark(index)
        self.selected = index
        for i, button in ipairs(self.buttons) do
            button.back:SetShown(i == index)
            button.label:SetTextColor(unpack(i == index and COLORS.text or COLORS.soft))
        end
    end
    function choice:Select(index)
        self:Mark(index)
        onSelect(index)
    end
    return choice
end

--------------------------------------------------------------------------------
-- Typing
--------------------------------------------------------------------------------

local typing -- the box that has the keyboard; the game leaves it there on a click elsewhere

addon:On("GLOBAL_MOUSE_DOWN", function()
    if typing and not typing:IsMouseOver() then typing:ClearFocus() end
end)

-- onEnter(text) runs when you're through, and with every letter when live.
function Flat.Input(parent, width, height, onEnter, live, letters)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, height)
    box:SetAutoFocus(false)
    box:SetFontObject(Font(12))
    box:SetTextColor(unpack(COLORS.text))
    box:SetTextInsets(10, 10, 0, 0)
    box:SetMaxLetters(letters or 64)
    box.back = Flat.Shape(box, "round5", COLORS.raised)
    box.back:SetAllPoints()
    box.ring = Flat.Shape(box, "ring5", COLORS.accent, 1, "BORDER")
    box.ring:SetAllPoints()
    box.ring:Hide()
    box.hint = Flat.Text(box, 12, COLORS.dim)
    box.hint:SetPoint("LEFT", 10, 0)
    box:SetScript("OnEditFocusGained", function(self)
        typing = self
        self.ring:Show()
        self:HighlightText()
    end)
    -- A click somewhere else takes what was typed, Escape doesn't.
    box:SetScript("OnEditFocusLost", function(self)
        typing = nil
        self.ring:Hide()
        if not live and not self.dropped then onEnter(strtrim(self:GetText())) end
        self.dropped = nil
        self:HighlightText(0, 0)
        if self.Reset then self:Reset() end
        self:SetCursorPosition(0) -- or the start of a long text stays out of sight
    end)
    box:SetScript("OnTextChanged", function(self)
        self.hint:SetShown(self:GetText() == "")
        if live then onEnter(self:GetText()) end
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        if live then self:SetText("") end
        self.dropped = true
        self:ClearFocus()
    end)
    return box
end

--------------------------------------------------------------------------------
-- Lists
--------------------------------------------------------------------------------

-- Rows of one height, scrolled with the wheel or the bar. make(row) builds a row
-- once, draw(row, data) fills it. Rows are buttons; what they do on a click is
-- up to make.
function Flat.List(parent, height, make, draw)
    local list = CreateFrame("Frame", nil, parent)
    list.rows, list.data, list.top = {}, {}, 0
    list.message = Flat.Text(list, 12, COLORS.dim, "CENTER")
    list.message:SetPoint("CENTER")
    list.thumb = CreateFrame("Frame", nil, list)
    list.thumb:SetWidth(4)
    list.thumb.back = Flat.Shape(list.thumb, "round5", COLORS.over, 1, "ARTWORK")
    list.thumb.back:SetAllPoints()
    list.thumb:EnableMouse(true)
    list.thumb:SetHitRectInsets(-4, -4, 0, 0)

    local function Fit() return math.max(1, math.floor(list:GetHeight() / height + 0.01)) end

    local function Row(i)
        local row = list.rows[i]
        if not row then
            row = CreateFrame("Button", nil, list)
            row:SetHeight(height)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * height)
            row:SetPoint("RIGHT", list, "RIGHT", -8, 0)
            row.over = Flat.Shape(row, "round5", COLORS.white, 0.05)
            row.over:SetAllPoints()
            row.over:Hide()
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetScript("OnEnter", function(self) self.over:SetShown(not self.data.plain) end)
            row:SetScript("OnLeave", function(self) self.over:Hide() end)
            make(row)
            list.rows[i] = row
        end
        return row
    end

    function list:Draw()
        local fit, count = Fit(), #self.data
        self.top = math.max(0, math.min(self.top, count - fit))
        for i = 1, math.max(fit, #self.rows) do
            local data = i <= fit and self.data[self.top + i] or nil
            local row = data and Row(i) or self.rows[i]
            if data then
                row.data = data
                draw(row, data)
            end
            if row then row:SetShown(data ~= nil) end
        end
        self.thumb:SetShown(count > fit)
        if count > fit then
            local tall = self:GetHeight()
            local size = math.max(20, tall * fit / count)
            self.thumb:SetHeight(size)
            self.thumb:SetPoint("TOPRIGHT", 0, -(tall - size) * self.top / (count - fit))
        end
    end

    -- empty: what to say without any.
    function list:SetData(data, empty)
        self.data = data
        self.message:SetText(#data == 0 and empty or "")
        self:Draw()
    end

    function list:Scroll(by)
        self.top = self.top + by
        self:Draw()
        Flat.HideTip()
    end

    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, turn) self:Scroll(-turn * WHEEL) end)
    list:SetScript("OnSizeChanged", function(self) self:Draw() end)
    list.thumb:SetScript("OnMouseDown", function(self)
        local from, top = select(2, GetCursorPosition()), list.top
        self:SetScript("OnUpdate", function()
            local moved = (from - select(2, GetCursorPosition())) / list:GetEffectiveScale()
            local room = list:GetHeight() - self:GetHeight()
            local want = room > 0 and math.floor(top + moved / room * (#list.data - Fit()) + 0.5) or 0
            if want ~= list.top then
                list.top = want
                list:Draw()
            end
        end)
    end)
    list.thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    list.thumb:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    return list
end

--------------------------------------------------------------------------------
-- Menus
--------------------------------------------------------------------------------

local MENU_ROW = 26
local menu
local closed = {} -- { owner, at }: the menu that went last

local function CloseMenu()
    if menu and menu:IsShown() then menu:Hide() end
end
Flat.CloseMenu = CloseMenu

local function MenuRow(i)
    local row = menu.rows[i]
    if not row then
        row = CreateFrame("Button", nil, menu)
        row:SetHeight(MENU_ROW)
        row.over = Flat.Shape(row, "round5", COLORS.over)
        row.over:SetAllPoints()
        row.over:Hide()
        row.check = Flat.Icon(row, "check", 14, COLORS.accent)
        row.check:SetPoint("RIGHT", -8, 0)
        row.label = Flat.Text(row, 12)
        row.label:SetPoint("LEFT", 10, 0)
        row:SetScript("OnEnter", function(self) self.over:SetShown(self:IsEnabled()) end)
        row:SetScript("OnLeave", function(self) self.over:Hide() end)
        row:SetScript("OnClick", function(self)
            CloseMenu()
            closed.owner = nil -- it may open another
            self.item.click()
        end)
        menu.rows[i] = row
    end
    return row
end

-- items: { text, click, off, on, color }, off for one that can't be clicked, on for
-- a tick; without click it is a heading. A list of nothing opens nothing.
function Flat.Menu(owner, items)
    if closed.owner == owner and GetTime() - closed.at < REOPEN then
        closed.owner = nil
        return
    end
    if #items == 0 then return end
    if not menu then
        menu = Flat.Card(UIParent, COLORS.raised)
        menu:Hide()
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        Flat.Shape(menu, "ring8", COLORS.over, 1, "BORDER"):SetAllPoints()
        menu.rows = {}
        menu:SetScript("OnHide", function() closed = { owner = menu.owner, at = GetTime() } end)
        addon:On("GLOBAL_MOUSE_DOWN", function()
            if menu:IsShown() and not menu:IsMouseOver() then CloseMenu() end
        end)
        tinsert(UISpecialFrames, "RichSnobsAHMenu")
        _G.RichSnobsAHMenu = menu
    end
    Flat.HideTip()
    menu.owner, menu.items = owner, items
    local wide = 0
    for i, item in ipairs(items) do
        local row = MenuRow(i)
        row.item = item
        row.label:SetFontObject(Font(item.click and 12 or 10))
        row.label:SetText(item.text)
        row.label:SetTextColor(unpack(item.off and COLORS.dim or item.color or item.click and COLORS.text or COLORS.dim))
        row.check:SetShown(item.on == true)
        row.over:Hide()
        row:SetEnabled(item.click ~= nil and not item.off)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * MENU_ROW)
        row:SetPoint("RIGHT", -4, 0)
        row:Show()
        wide = math.max(wide, row.label:GetStringWidth() + (item.on ~= nil and 24 or 0))
    end
    for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(math.ceil(math.max(110, wide + 28)), 8 + #items * MENU_ROW)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
    menu:Show()
end

--------------------------------------------------------------------------------
-- A small question
--------------------------------------------------------------------------------

local ask

-- Asks for a line of text under its owner.
function Flat.Ask(owner, title, default, onAccept, letters)
    if not ask then
        ask = Flat.Card(UIParent, COLORS.raised)
        ask:Hide()
        ask:SetSize(250, 74)
        ask:SetFrameStrata("FULLSCREEN_DIALOG")
        ask:SetClampedToScreen(true)
        ask:EnableMouse(true)
        Flat.Shape(ask, "ring8", COLORS.over, 1, "BORDER"):SetAllPoints()
        ask.title = Flat.Text(ask, 12, COLORS.soft)
        ask.title:SetPoint("TOPLEFT", 12, -10)
        ask.box = Flat.Input(ask, 170, 28, function() end)
        local function Accept()
            local accept, text = ask.accept, strtrim(ask.box:GetText())
            ask:Hide()
            if text ~= "" then accept(text) end
        end
        ask.box:SetScript("OnEnterPressed", Accept)
        ask.box.back:SetVertexColor(unpack(COLORS.back))
        ask.box:SetPoint("BOTTOMLEFT", 10, 10)
        ask.box:HookScript("OnEscapePressed", function() ask:Hide() end)
        ask.ok = Flat.Button(ask, "OK", 52, 28, "primary", Accept)
        ask.ok:SetPoint("LEFT", ask.box, "RIGHT", 6, 0)
        addon:On("GLOBAL_MOUSE_DOWN", function()
            if ask:IsShown() and not ask:IsMouseOver() then ask:Hide() end
        end)
    end
    ask.accept = onAccept
    ask.title:SetText(title)
    ask.box:SetMaxLetters(letters or 64)
    ask.box:SetText(default or "")
    ask:ClearAllPoints()
    ask:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
    ask:Show()
    ask.box:SetFocus()
    ask.box:HighlightText()
end

function Flat.CloseAll()
    CloseMenu()
    Flat.HideTip()
    if ask then ask:Hide() end
end
