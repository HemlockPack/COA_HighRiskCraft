-- High Risk crafting list. English UI. 3.3.5 (no C_Timer, no BackdropTemplate).

local ADDON = "COA_HighRiskCraft"
local PREFIX = "|cffd4a017High Risk|r"
local ROW_H = 54
local ROWS = COA_HighRiskCraft_Rows or {}
local ICON_ITEM = 1303752
local mapGuard

local QUALITY = {
    [0] = "9d9d9d",
    [1] = "ffffff",
    [2] = "1eff00",
    [3] = "0070dd",
    [4] = "a335ee",
    [5] = "ff8000",
}

local HOW = {
    drop = "Drop",
    mine = "Mining",
    herb = "Herbalism",
    skin = "Skinning",
    de = "Disenchanting",
}

local frame
local listChild
local detailChild
local listScroll
local detailScroll
local searchBox
local filter = "all"
local selected
local rowButtons = {}
local detailLines = {}
local minimapButton
local prime
local StartPrime
local DetachForMap
local AttachToUIParent

local function Say(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. ": " .. msg)
end

local function DB()
    if type(COA_HighRiskCraftDB) ~= "table" then
        COA_HighRiskCraftDB = {}
    end
    return COA_HighRiskCraftDB
end

local function ColorName(name, quality)
    return "|cff" .. (QUALITY[quality] or "ffffff") .. (name or "") .. "|r"
end

local function ItemLink(id, name, quality)
    local _, link = GetItemInfo(id)
    if link then
        return link
    end
    return string.format("|cff%s|Hitem:%d:0:0:0:0:0:0:0|h[%s]|h|r", QUALITY[quality] or "ffffff", id, name or "item")
end

local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function IconFile(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if string.find(name, "\\", 1, true) then
        return name
    end
    return "Interface\\Icons\\" .. name
end

local function ItemTexture(id, iconName)
    if id and id > 0 then
        local texture = select(10, GetItemInfo(id))
        if texture then
            return texture
        end
    end
    return IconFile(iconName) or QUESTION_ICON
end

local function LiveQuality(id, fallback)
    if id and id > 0 then
        local quality = select(3, GetItemInfo(id))
        if quality then
            return quality
        end
    end
    if fallback and fallback > 0 then
        return fallback
    end
    return 1
end

local function ShowItemTip(owner, id)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. id)
    GameTooltip:Show()
end

local function InsertItem(id, name, quality)
    local link = ItemLink(id, name, quality)
    if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then
        return
    end
    if ChatFrameEditBox and ChatFrameEditBox:IsShown() then
        ChatFrameEditBox:Insert(link)
    end
end

local function RankLabel(rank)
    if rank == 1 then
        return "elite"
    end
    if rank == 2 then
        return "rare elite"
    end
    if rank == 3 then
        return "boss"
    end
    if rank == 4 then
        return "rare"
    end
    return nil
end

local function ZoneSummary(row)
    if row.how == "mine" then
        return "Ore veins in the 8 endgame zones"
    end
    if row.how == "herb" then
        return "Herb nodes in the 8 endgame zones"
    end
    if row.how == "skin" then
        return "Skinnable beasts in the 8 endgame zones"
    end
    if row.how == "de" then
        return "Disenchant rare or epic Bloodforged gear"
    end
    local counts = {}
    local order = {}
    local i
    for i = 1, #row.mobs do
        local zone = row.mobs[i].zone or "Unknown zone"
        if not counts[zone] then
            counts[zone] = 0
            order[#order + 1] = zone
        end
        counts[zone] = counts[zone] + 1
    end
    table.sort(order, function(a, b)
        return counts[a] > counts[b]
    end)
    local parts = {}
    local shown = math.min(3, #order)
    for i = 1, shown do
        parts[#parts + 1] = order[i] .. " (" .. counts[order[i]] .. ")"
    end
    if #order > shown then
        parts[#parts + 1] = "+" .. (#order - shown) .. " zones"
    end
    local text = table.concat(parts, ", ")
    if row.dropTotal and row.dropTotal > #row.mobs then
        text = text .. " · " .. row.dropTotal .. " total"
    end
    if text == "" then
        return "No listed source"
    end
    return text
end

local function HasCombine(row)
    return row.step and row.step > 0 and row.count and row.count > 0
end

local function MobKey(mob)
    return tostring(mob.id or mob.name or "")
end

local function SameMobs(a, b)
    if not a or not b or #a == 0 or #a ~= #b then
        return false
    end
    local seen = {}
    local i
    for i = 1, #a do
        seen[MobKey(a[i])] = true
    end
    for i = 1, #b do
        if not seen[MobKey(b[i])] then
            return false
        end
    end
    return true
end

local function MobLine(mob)
    local extra = {}
    if mob.min and mob.min > 0 and mob.max and mob.max > mob.min then
        extra[#extra + 1] = "level " .. mob.min .. "-" .. mob.max
    elseif mob.min and mob.min > 0 then
        extra[#extra + 1] = "level " .. mob.min
    end
    local rank = RankLabel(mob.rank)
    if rank then
        extra[#extra + 1] = rank
    end
    local chance = (mob.chance or 0) >= 99 and "100%" or string.format("%.0f%%", mob.chance or 0)
    extra[#extra + 1] = chance
    return "|cffd4a017" .. (mob.zone or "Unknown zone") .. "|r — " .. (mob.name or "?") .. "  |cffaaaaaa" .. table.concat(extra, " · ") .. "|r"
end

local function StepLine(row)
    local bits = {}
    if row.party then
        bits[#bits + 1] = "party loot"
    end
    if row.hr then
        bits[#bits + 1] = "refine in High Risk"
    end
    bits[#bits + 1] = HOW[row.how] or row.how or ""
    return table.concat(bits, " · ")
end

local function Matches(row, query)
    if filter == "drop" and row.how ~= "drop" then
        return false
    end
    if filter == "gather" and row.how == "drop" then
        return false
    end
    if filter == "sanguine" and not row.sanguine then
        return false
    end
    if query == "" then
        return true
    end
    local blob = string.lower(table.concat({
        row.name or "",
        row.stepName or "",
        row.finalName or "",
        row.altar or "",
        row.altarZone or "",
        row.where or "",
        row.gather or "",
        ZoneSummary(row),
    }, " "))
    if string.find(blob, query, 1, true) then
        return true
    end
    local i
    for i = 1, #row.mobs do
        local mob = row.mobs[i]
        local hay = string.lower((mob.name or "") .. " " .. (mob.zone or ""))
        if string.find(hay, query, 1, true) then
            return true
        end
    end
    return false
end

local function VisibleRows()
    local query = ""
    if searchBox then
        query = string.lower(searchBox:GetText() or "")
    end
    local list = {}
    local i
    for i = 1, #ROWS do
        if Matches(ROWS[i], query) then
            list[#list + 1] = ROWS[i]
        end
    end
    table.sort(list, function(a, b)
        local left = string.lower(a.finalName or "")
        local right = string.lower(b.finalName or "")
        if left == right then
            return string.lower(a.name or "") < string.lower(b.name or "")
        end
        return left < right
    end)
    return list
end

local function FillDetail(row)
    local i
    for i = 1, #detailLines do
        detailLines[i]:Hide()
    end
    if not detailChild then
        return
    end
    if not row then
        detailChild:SetHeight(20)
        return
    end
    local lines = {}
    local stepQuality = LiveQuality(row.step, row.stepQuality)
    local rawQuality = LiveQuality(row.item, row.quality)
    local stepMobs = row.stepMobs or {}
    local sharedMobs = HasCombine(row) and (#stepMobs == 0 or SameMobs(row.mobs, stepMobs))
    if row.how == "drop" then
        if row.dropTotal and row.dropTotal > #row.mobs then
            lines[#lines + 1] = "|cffffd100" .. row.dropTotal .. " creatures|r drop this. " .. #row.mobs .. " are listed."
        end
        if sharedMobs then
            lines[#lines + 1] = ColorName(row.name, rawQuality)
                .. " and "
                .. ColorName(row.stepName, stepQuality)
                .. " come from the same creatures. Combine "
                .. row.count
                .. "x into "
                .. (row.stepName or "the combined item")
                .. "."
        elseif HasCombine(row) then
            lines[#lines + 1] = ColorName(row.name, rawQuality) .. " drops from these creatures."
        end
        for i = 1, #row.mobs do
            lines[#lines + 1] = MobLine(row.mobs[i])
        end
        if #row.mobs == 0 then
            lines[#lines + 1] = "No creature is listed for this item."
        end
        if HasCombine(row) and not sharedMobs then
            lines[#lines + 1] = ColorName(row.stepName, stepQuality) .. " drops from these creatures. Combine " .. row.count .. "x into it."
            if #stepMobs == 0 then
                lines[#lines + 1] = "No separate creature list is published for the combined item."
            end
            for i = 1, #stepMobs do
                lines[#lines + 1] = MobLine(stepMobs[i])
            end
        end
    else
        lines[#lines + 1] = row.gather or ""
        if HasCombine(row) then
            lines[#lines + 1] = "Combine " .. row.count .. "x into " .. ColorName(row.stepName, stepQuality) .. ", then refine that at the altar."
        end
    end
    lines[#lines + 1] = "|cffd4a017Altar|r — " .. (row.altar or "") .. ". " .. (row.where or "")
    lines[#lines + 1] = "|cffaaaaaaClick the altar name in the row to open this station on the world map.|r"
    local y = -2
    for i = 1, #lines do
        local fs = detailLines[i]
        if not fs then
            fs = detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetJustifyH("LEFT")
            fs:SetJustifyV("TOP")
            fs:SetWordWrap(true)
            fs:SetWidth(1100)
            detailLines[i] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 6, y)
        fs:SetText(lines[i])
        fs:Show()
        local height = fs:GetStringHeight()
        if not height or height < 12 then
            height = 14
        end
        y = y - height - 2
    end
    detailChild:SetHeight(math.max(20, -y + 6))
    if detailScroll then
        detailScroll:SetVerticalScroll(0)
    end
end

local function BindItem(button, id, name, quality)
    button.itemId = id
    button.itemName = name
    button.itemQuality = quality
end

local function PaintRow(button, row, isSelected)
    button.row = row
    BindItem(button.iconButton, row.item, row.name, row.quality)
    BindItem(button.finalButton, row.final, row.finalName, row.finalQuality)
    button.icon:SetTexture(ItemTexture(row.item, row.icon))
    button.name:SetText(ColorName(GetItemInfo(row.item) or row.name, LiveQuality(row.item, row.quality)))
    button.step:SetText(StepLine(row))
    button.source:SetText(ZoneSummary(row))
    if HasCombine(row) then
        local combineQuality = LiveQuality(row.step, row.stepQuality)
        BindItem(button.combineButton, row.step, row.stepName, combineQuality)
        button.combineIcon:SetTexture(ItemTexture(row.step, row.stepIcon))
        button.combine:SetText(ColorName(GetItemInfo(row.step) or row.stepName, combineQuality))
        button.combineButton:Show()
        button.combine:Show()
    else
        BindItem(button.combineButton, nil, nil, nil)
        button.combine:SetText("")
        button.combineButton:Hide()
        button.combine:Hide()
    end
    button.altarName:SetText(row.altar or "")
    button.altarZone:SetText(row.altarZone or "")
    button.altarButton.altarKey = row.altarKey
    button.altarButton.finalItem = row.final
    button.finalIcon:SetTexture(ItemTexture(row.final, row.finalIcon))
    button.final:SetText(ColorName(GetItemInfo(row.final) or row.finalName, LiveQuality(row.final, row.finalQuality)))
    if isSelected then
        button.highlight:Show()
    else
        button.highlight:Hide()
    end
    button:Show()
end

local function SelectRow(row, resetScroll)
    selected = row
    local list = VisibleRows()
    local i
    local found = false
    for i = 1, #list do
        if list[i] == selected then
            found = true
            break
        end
    end
    if not found then
        selected = list[1]
    end
    for i = 1, #rowButtons do
        local button = rowButtons[i]
        local entry = list[i]
        if entry then
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, -((i - 1) * ROW_H))
            PaintRow(button, entry, entry == selected)
        else
            button:Hide()
            button.row = nil
        end
    end
    if listChild then
        listChild:SetHeight(math.max(#list * ROW_H, 1))
    end
    if resetScroll and listScroll then
        listScroll:SetVerticalScroll(0)
    end
    FillDetail(selected)
end

local function MakeItemButton(parent, size)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    button:SetBackdropColor(0.12, 0.13, 0.15, 0.94)
    button:SetBackdropBorderColor(0.55, 0.48, 0.28, 1)
    local inset = 5
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(size - inset * 2, size - inset * 2)
    button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetScript("OnEnter", function(self)
        if self.itemId then
            ShowItemTip(self, self.itemId)
        end
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(self)
        if self.itemId and IsModifiedClick("CHATLINK") then
            InsertItem(self.itemId, self.itemName, self.itemQuality)
        end
    end)
    return button
end

local function CreateRow(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(1160, ROW_H - 4)
    button.highlight = button:CreateTexture(nil, "BORDER")
    button.highlight:SetAllPoints()
    button.highlight:SetTexture(1, 0.82, 0.2, 0.16)
    button.highlight:Hide()
    button.separator = button:CreateTexture(nil, "ARTWORK")
    button.separator:SetHeight(1)
    button.separator:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 0)
    button.separator:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 0)
    button.separator:SetTexture(1, 1, 1, 0.12)

    button.iconButton = MakeItemButton(button, 32)
    button.iconButton:SetPoint("LEFT", 6, 0)
    button.icon = button.iconButton.icon

    button.name = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    button.name:SetPoint("TOPLEFT", button.iconButton, "TOPRIGHT", 8, 2)
    button.name:SetWidth(188)
    button.name:SetHeight(18)
    button.name:SetJustifyH("LEFT")
    button.name:SetJustifyV("TOP")
    button.name:SetWordWrap(false)

    button.step = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.step:SetPoint("TOPLEFT", button.name, "BOTTOMLEFT", 0, -1)
    button.step:SetWidth(188)
    button.step:SetHeight(28)
    button.step:SetJustifyH("LEFT")
    button.step:SetJustifyV("TOP")
    button.step:SetWordWrap(true)
    button.step:SetTextColor(0.78, 0.74, 0.64)

    button.source = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.source:SetPoint("LEFT", button, "LEFT", 240, 0)
    button.source:SetWidth(188)
    button.source:SetHeight(46)
    button.source:SetJustifyH("LEFT")
    button.source:SetJustifyV("MIDDLE")
    button.source:SetWordWrap(true)

    button.combineButton = MakeItemButton(button, 32)
    button.combineButton:SetPoint("LEFT", button, "LEFT", 440, 0)
    button.combineIcon = button.combineButton.icon
    button.combine = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.combine:SetPoint("LEFT", button.combineButton, "RIGHT", 6, 0)
    button.combine:SetWidth(156)
    button.combine:SetHeight(46)
    button.combine:SetJustifyH("LEFT")
    button.combine:SetJustifyV("MIDDLE")
    button.combine:SetWordWrap(true)

    button.altarButton = CreateFrame("Button", nil, button)
    button.altarButton:SetPoint("LEFT", button, "LEFT", 640, 0)
    button.altarButton:SetSize(200, ROW_H - 4)
    button.altarName = button.altarButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.altarName:SetPoint("BOTTOMLEFT", button.altarButton, "LEFT", 0, 1)
    button.altarName:SetWidth(190)
    button.altarName:SetHeight(26)
    button.altarName:SetJustifyH("LEFT")
    button.altarName:SetJustifyV("MIDDLE")
    button.altarName:SetWordWrap(true)
    button.altarName:SetTextColor(1, 0.82, 0.2)
    button.altarZone = button.altarButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.altarZone:SetPoint("TOPLEFT", button.altarButton, "LEFT", 0, -1)
    button.altarZone:SetWidth(190)
    button.altarZone:SetHeight(16)
    button.altarZone:SetJustifyH("LEFT")
    button.altarZone:SetJustifyV("MIDDLE")
    button.altarZone:SetTextColor(0.82, 0.78, 0.7)
    button.altarButton:SetScript("OnClick", function(self)
        if button.row then
            SelectRow(button.row, false)
        end
        if self.altarKey and COA_HighRiskCraft_ShowAltar then
            COA_HighRiskCraft_ShowAltar(self.altarKey, self.finalItem)
        end
    end)
    button.altarButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show on the world map", 1, 0.82, 0.2)
        GameTooltip:AddLine("Opens the zone and highlights this station.", 1, 1, 1, true)
        GameTooltip:Show()
        if button.row ~= selected then
            button.highlight:SetTexture(1, 1, 1, 0.06)
            button.highlight:Show()
        end
    end)
    button.altarButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
        if button.row ~= selected then
            button.highlight:Hide()
        else
            button.highlight:SetTexture(1, 0.82, 0.2, 0.16)
        end
    end)

    button.finalButton = MakeItemButton(button, 32)
    button.finalButton:SetPoint("LEFT", button, "LEFT", 852, 0)
    button.finalIcon = button.finalButton.icon
    button.final = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    button.final:SetPoint("LEFT", button.finalButton, "RIGHT", 6, 0)
    button.final:SetWidth(210)
    button.final:SetHeight(40)
    button.final:SetJustifyH("LEFT")
    button.final:SetJustifyV("MIDDLE")
    button.final:SetWordWrap(true)

    button:SetScript("OnClick", function(self)
        SelectRow(self.row, false)
    end)
    button:SetScript("OnEnter", function(self)
        if self.row ~= selected then
            self.highlight:SetTexture(1, 1, 1, 0.06)
            self.highlight:Show()
        end
    end)
    button:SetScript("OnLeave", function(self)
        if self.row ~= selected then
            self.highlight:Hide()
        else
            self.highlight:SetTexture(1, 0.82, 0.2, 0.16)
        end
    end)
    return button
end

local function Header(parent, text, x, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("LEFT", parent, "LEFT", x, 0)
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    fs:SetText("|cffd4a017" .. text .. "|r")
    return fs
end

local function Wheel(self, delta, step)
    local child = self:GetScrollChild()
    local maxScroll = 0
    if child then
        maxScroll = child:GetHeight() - self:GetHeight()
    end
    if maxScroll < 0 then
        maxScroll = 0
    end
    local nextScroll = self:GetVerticalScroll() - delta * step
    if nextScroll < 0 then
        nextScroll = 0
    end
    if nextScroll > maxScroll then
        nextScroll = maxScroll
    end
    self:SetVerticalScroll(nextScroll)
end

local function ApplyFilter(id, resetScroll)
    if id ~= "all" and id ~= "drop" and id ~= "gather" and id ~= "sanguine" then
        id = "all"
    end
    filter = id
    DB().filter = id
    local i
    if frame and frame.filters then
        for i = 1, #frame.filters do
            local button = frame.filters[i]
            if button.filterId == id then
                button:LockHighlight()
            else
                button:UnlockHighlight()
            end
        end
    end
    SelectRow(selected, resetScroll)
end

local function ItemsPending()
    local i
    for i = 1, #ROWS do
        local row = ROWS[i]
        if row.item and row.item > 0 and not GetItemInfo(row.item) then
            return true
        end
        if row.final and row.final > 0 and not GetItemInfo(row.final) then
            return true
        end
        if row.step and row.step > 0 and not GetItemInfo(row.step) then
            return true
        end
    end
    return false
end

local function PrimeItems()
    local i
    for i = 1, #ROWS do
        local row = ROWS[i]
        GetItemInfo(row.item)
        GetItemInfo(row.final)
        if row.step and row.step > 0 then
            GetItemInfo(row.step)
        end
    end
    GetItemInfo(ICON_ITEM)
end

local function RefreshIcons()
    if COA_HighRiskCraft_RefreshMapIcons then
        COA_HighRiskCraft_RefreshMapIcons()
    end
    if not frame or not frame:IsShown() then
        return
    end
    local i
    for i = 1, #rowButtons do
        local button = rowButtons[i]
        local row = button.row
        if button:IsShown() and row then
            button.icon:SetTexture(ItemTexture(row.item, row.icon))
            button.finalIcon:SetTexture(ItemTexture(row.final, row.finalIcon))
            button.name:SetText(ColorName(GetItemInfo(row.item) or row.name, LiveQuality(row.item, row.quality)))
            button.final:SetText(ColorName(GetItemInfo(row.final) or row.finalName, LiveQuality(row.final, row.finalQuality)))
            if HasCombine(row) then
                local combineQuality = LiveQuality(row.step, row.stepQuality)
                button.combineButton.itemQuality = combineQuality
                button.combineIcon:SetTexture(ItemTexture(row.step, row.stepIcon))
                button.combine:SetText(ColorName(GetItemInfo(row.step) or row.stepName, combineQuality))
            end
        end
    end
    if minimapButton and minimapButton.icon then
        local texture = select(10, GetItemInfo(ICON_ITEM))
        if texture then
            minimapButton.icon:SetTexture(texture)
        end
    end
end

local function PlaceMinimap(angle)
    if not minimapButton then
        return
    end
    local radius = (Minimap:GetWidth() / 2) + 8
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function CreateMinimapButton()
    local button = CreateFrame("Button", "COAHighRiskCraftMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetMovable(true)
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)

    button.icon = button:CreateTexture(nil, "BACKGROUND")
    button.icon:SetSize(20, 20)
    button.icon:SetPoint("CENTER", -1, 1)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon:SetTexture("Interface\\Icons\\homicite_ore_aura_64x64")
    local texture = select(10, GetItemInfo(ICON_ITEM))
    if texture then
        button.icon:SetTexture(texture)
    end

    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            if COA_HighRiskCraft_SetAltarsShown then
                local enabled = not COA_HighRiskCraft_AltarsShown()
                COA_HighRiskCraft_SetAltarsShown(enabled)
                if enabled then
                    Say("world map altar pins are on.")
                else
                    Say("world map altar pins are off.")
                end
            end
            return
        end
        COA_HighRiskCraft_Toggle()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("High Risk Craft", 1, 0.82, 0.2)
        GameTooltip:AddLine("Left-click: open or close the list.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: show or hide altar pins on the world map.", 1, 1, 1, true)
        GameTooltip:AddLine("Drag: move this button.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:SetScript("OnUpdate", function(drag)
            if not drag.dragging then
                return
            end
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = UIParent:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            local angle = math.atan2(cy - my, cx - mx)
            drag.angle = angle
            PlaceMinimap(angle)
        end)
    end)
    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", nil)
        DB().minimapAngle = self.angle
    end)

    minimapButton = button
    local angle = DB().minimapAngle
    if not angle then
        angle = math.rad(200)
    end
    button.angle = angle
    PlaceMinimap(angle)
end

local function BuildFrame()
    frame = CreateFrame("Frame", "COAHighRiskCraftFrame", UIParent)
    frame:SetSize(1240, 680)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(40)
    frame:SetToplevel(false)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    frame:SetBackdropColor(0.09, 0.10, 0.12, 0.96)
    frame:SetBackdropBorderColor(0.7, 0.62, 0.4, 1)
    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(0.09, 0.10, 0.12, 0.96)
    fill:SetPoint("TOPLEFT", 12, -12)
    fill:SetPoint("BOTTOMRIGHT", -12, 12)
    frame:SetScript("OnMouseDown", function(self, mouse)
        if mouse == "LeftButton" then
            self:StartMoving()
        end
    end)
    frame:SetScript("OnMouseUp", function(self)
        self:StopMovingOrSizing()
        local scale = self:GetEffectiveScale()
        local ui = UIParent:GetEffectiveScale()
        if not scale or scale == 0 or not ui or ui == 0 or not self:GetLeft() then
            return
        end
        local db = DB()
        db.point, db.rel = "BOTTOMLEFT", "BOTTOMLEFT"
        db.x = self:GetLeft() * scale / ui
        db.y = self:GetBottom() * scale / ui
    end)
    frame:SetScript("OnHide", function()
        if frame.coaReparenting then
            return
        end
        if COA_HighRiskCraft_UserClose then
            COA_HighRiskCraft_UserClose = false
            COA_HighRiskCraft_WindowWasOpen = false
            COA_HighRiskCraft_KeepWindow = false
            return
        end
        if COA_HighRiskCraft_KeepWindow or (WorldMapFrame and WorldMapFrame:IsShown()) then
            COA_HighRiskCraft_WindowWasOpen = true
            if mapGuard then
                mapGuard:Show()
            end
        end
    end)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function()
        COA_HighRiskCraft_UserClose = true
        COA_HighRiskCraft_WindowWasOpen = false
        COA_HighRiskCraft_KeepWindow = false
        frame:Hide()
    end)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 20, -16)
    title:SetText("High Risk Crafting Components")

    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    hint:SetPoint("RIGHT", frame, "RIGHT", -24, 0)
    hint:SetJustifyH("LEFT")
    hint:SetHeight(16)
    hint:SetWordWrap(false)
    hint:SetText("Click an altar name to open its zone on the world map.")

    local searchLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchLabel:SetPoint("TOPLEFT", 18, -76)
    searchLabel:SetSize(52, 16)
    searchLabel:SetJustifyH("RIGHT")
    searchLabel:SetJustifyV("MIDDLE")
    searchLabel:SetWordWrap(false)
    searchLabel:SetText("Search")
    searchBox = CreateFrame("EditBox", "COAHighRiskCraftSearch", frame, "InputBoxTemplate")
    searchBox:SetSize(168, 20)
    searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function()
        SelectRow(selected, true)
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    frame.filters = {}
    local filters = {
        { "all", "All", 52 },
        { "drop", "Drops", 64 },
        { "gather", "Gathering", 86 },
        { "sanguine", "Sanguine Bench", 120 },
    }
    local fx = 270
    local i
    for i = 1, #filters do
        local spec = filters[i]
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(spec[3], 22)
        button:SetPoint("TOPLEFT", fx, -70)
        button:SetText(spec[2])
        button.filterId = spec[1]
        button:SetScript("OnClick", function(self)
            ApplyFilter(self.filterId, true)
        end)
        frame.filters[#frame.filters + 1] = button
        fx = fx + spec[3] + 6
    end

    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 20, -100)
    header:SetPoint("TOPRIGHT", -36, -100)
    header:SetHeight(18)
    Header(header, "Component", 44, 190)
    Header(header, "Creatures or gathering", 238, 188)
    Header(header, "Combined (5x)", 438, 190)
    Header(header, "Altar", 638, 190)
    Header(header, "Final material", 850, 200)

    local listBack = CreateFrame("Frame", nil, frame)
    listBack:SetPoint("TOPLEFT", 16, -120)
    listBack:SetPoint("BOTTOMRIGHT", -28, 188)
    listBack:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    listBack:SetBackdropColor(0, 0, 0, 0)
    listBack:SetBackdropBorderColor(0.55, 0.48, 0.28, 1)

    listScroll = CreateFrame("ScrollFrame", "COAHighRiskCraftListScroll", listBack, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 6, -6)
    listScroll:SetPoint("BOTTOMRIGHT", -28, 6)
    listChild = CreateFrame("Frame", nil, listScroll)
    listChild:SetSize(1160, 1)
    listScroll:SetScrollChild(listChild)
    listScroll:EnableMouseWheel(true)
    listScroll:SetScript("OnMouseWheel", function(self, delta)
        Wheel(self, delta, ROW_H)
    end)

    for i = 1, #ROWS do
        rowButtons[i] = CreateRow(listChild)
    end
    local function FitRows()
        local width = listScroll:GetWidth()
        if not width or width < 200 then
            return
        end
        listChild:SetWidth(width)
        local r
        for r = 1, #rowButtons do
            rowButtons[r]:SetWidth(width)
        end
    end
    frame:SetScript("OnShow", FitRows)
    FitRows()

    local detailBack = CreateFrame("Frame", nil, frame)
    detailBack:SetPoint("BOTTOMLEFT", 16, 14)
    detailBack:SetPoint("BOTTOMRIGHT", -28, 14)
    detailBack:SetHeight(166)
    detailBack:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    detailBack:SetBackdropColor(0, 0, 0, 0)
    detailBack:SetBackdropBorderColor(0.55, 0.48, 0.28, 1)

    local detailTitle = detailBack:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detailTitle:SetPoint("TOPLEFT", 10, -8)
    detailTitle:SetText("|cffd4a017Creatures and altar|r")

    detailScroll = CreateFrame("ScrollFrame", "COAHighRiskCraftDetailScroll", detailBack, "UIPanelScrollFrameTemplate")
    detailScroll:SetPoint("TOPLEFT", 6, -24)
    detailScroll:SetPoint("BOTTOMRIGHT", -28, 6)
    detailChild = CreateFrame("Frame", nil, detailScroll)
    detailChild:SetSize(1140, 20)
    detailScroll:SetScrollChild(detailChild)
    detailScroll:EnableMouseWheel(true)
    detailScroll:SetScript("OnMouseWheel", function(self, delta)
        Wheel(self, delta, 18)
    end)

    local db = DB()
    if db.point then
        frame:ClearAllPoints()
        frame:SetPoint(db.point, UIParent, db.rel or "CENTER", db.x or 0, db.y or 0)
    end
    ApplyFilter(db.filter or "all", true)
end

function COA_HighRiskCraft_SelectAltar(key, itemId)
    local i
    local fallback
    for i = 1, #ROWS do
        if ROWS[i].altarKey == key then
            if not fallback then
                fallback = i
            end
            if itemId and ROWS[i].final == itemId then
                fallback = i
                break
            end
        end
    end
    if not fallback then
        return
    end
    if not frame then
        BuildFrame()
    end
    if searchBox then
        searchBox:SetText("")
    end
    ApplyFilter("all", false)
    COA_HighRiskCraft_UserClose = false
    COA_HighRiskCraft_WindowWasOpen = true
    frame:Show()
    if WorldMapFrame and WorldMapFrame:IsShown() and DetachForMap then
        COA_HighRiskCraft_KeepWindow = true
        DetachForMap()
        if mapGuard then
            mapGuard:Show()
        end
    end
    SelectRow(ROWS[fallback], true)
    StartPrime()
end

StartPrime = function()
    if not prime or not frame then
        return
    end
    frame.prime = prime
    prime.runs = 0
    prime.elapsed = 0
    prime:Show()
end

function COA_HighRiskCraft_Toggle()
    if not frame then
        BuildFrame()
    end
    if frame:IsShown() then
        COA_HighRiskCraft_UserClose = true
        COA_HighRiskCraft_WindowWasOpen = false
        COA_HighRiskCraft_KeepWindow = false
        frame:Hide()
        return
    end
    PrimeItems()
    COA_HighRiskCraft_UserClose = false
    COA_HighRiskCraft_WindowWasOpen = true
    frame:Show()
    if WorldMapFrame and WorldMapFrame:IsShown() and DetachForMap then
        COA_HighRiskCraft_KeepWindow = true
        DetachForMap()
        if mapGuard then
            mapGuard:Show()
        end
    end
    SelectRow(selected, false)
    StartPrime()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
pcall(loader.RegisterEvent, loader, "GET_ITEM_INFO_RECEIVED")
loader:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= ADDON then
        return
    end
    if event == "ADDON_LOADED" then
        local db = DB()
        if not db.welcomed then
            db.welcomed = true
            Say("type /hrcraft to open the component list.")
        end
        CreateMinimapButton()
    end
    if event == "PLAYER_LOGIN" or event == "GET_ITEM_INFO_RECEIVED" then
        PrimeItems()
        RefreshIcons()
    end
end)

local function DropSpecialFrame()
    if type(UISpecialFrames) ~= "table" then
        return
    end
    local i = 1
    while UISpecialFrames[i] do
        if UISpecialFrames[i] == "COAHighRiskCraftFrame" then
            table.remove(UISpecialFrames, i)
        else
            i = i + 1
        end
    end
end

local function StrataBehindMap()
    local strata = "MEDIUM"
    if WorldMapFrame and WorldMapFrame.GetFrameStrata then
        strata = WorldMapFrame:GetFrameStrata() or "MEDIUM"
    end
    if strata == "BACKGROUND" or strata == "LOW" then
        return "BACKGROUND"
    end
    if strata == "MEDIUM" then
        return "LOW"
    end
    return "MEDIUM"
end

local function ScreenOrigin(target)
    local scale = target:GetEffectiveScale()
    if not scale or scale == 0 then
        scale = 1
    end
    return (target:GetLeft() or 0) * scale, (target:GetBottom() or 0) * scale
end

DetachForMap = function()
    if not frame or COA_HighRiskCraft_UserClose or not COA_HighRiskCraft_WindowWasOpen then
        return
    end
    local root = WorldFrame or UIParent
    if frame.coaMapParent and frame:GetParent() == root then
        frame:SetFrameStrata(StrataBehindMap())
        frame:SetFrameLevel(1)
        frame:SetToplevel(false)
        if not frame:IsShown() then
            frame:Show()
        end
        return
    end
    local sx, sy
    if frame:GetLeft() then
        sx, sy = ScreenOrigin(frame)
    else
        local db = DB()
        local ui = UIParent:GetEffectiveScale() or 1
        sx = (db.x or 80) * ui
        sy = (db.y or 80) * ui
    end
    frame.coaReparenting = true
    frame:SetParent(root)
    frame:SetScale(UIParent:GetScale() or 1)
    frame:SetFrameStrata(StrataBehindMap())
    frame:SetFrameLevel(1)
    frame:SetToplevel(false)
    frame:ClearAllPoints()
    local scale = frame:GetScale()
    if not scale or scale == 0 then
        scale = 1
    end
    frame:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", sx / scale, sy / scale)
    frame.coaMapParent = true
    frame:Show()
    frame.coaReparenting = false
    DropSpecialFrame()
end

AttachToUIParent = function()
    if not frame then
        return
    end
    if frame:GetParent() == UIParent and not frame.coaMapParent then
        frame:SetFrameStrata("DIALOG")
        return
    end
    local sx, sy
    if frame:GetLeft() then
        sx, sy = ScreenOrigin(frame)
    end
    frame.coaReparenting = true
    frame:SetParent(UIParent)
    frame:SetScale(1)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(40)
    frame:SetToplevel(false)
    frame:ClearAllPoints()
    local ui = UIParent:GetEffectiveScale() or 1
    if sx then
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", sx / ui, sy / ui)
        local db = DB()
        db.point, db.rel, db.x, db.y = "BOTTOMLEFT", "BOTTOMLEFT", sx / ui, sy / ui
    else
        local db = DB()
        if db.point then
            frame:SetPoint(db.point, UIParent, db.rel or "CENTER", db.x or 0, db.y or 0)
        else
            frame:SetPoint("CENTER")
        end
    end
    frame.coaMapParent = false
    if COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose then
        frame:Show()
    end
    frame.coaReparenting = false
    DropSpecialFrame()
end

function COA_HighRiskCraft_PrepareMapOpen()
    if frame and (frame:IsShown() or frame:IsVisible()) and not COA_HighRiskCraft_UserClose then
        COA_HighRiskCraft_WindowWasOpen = true
        COA_HighRiskCraft_KeepWindow = true
        DetachForMap()
    end
end

mapGuard = CreateFrame("Frame")
mapGuard:Hide()
mapGuard:SetScript("OnUpdate", function(self)
    local mapOpen = WorldMapFrame and WorldMapFrame:IsShown()
    if mapOpen and COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose and frame then
        DetachForMap()
    elseif not mapOpen then
        COA_HighRiskCraft_KeepWindow = false
        AttachToUIParent()
        self:Hide()
    end
end)

function COA_HighRiskCraft_RestoreWindow()
    if COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose then
        DetachForMap()
        mapGuard:Show()
    end
end

local originalShowUIPanel = ShowUIPanel
function ShowUIPanel(which, force)
    if which == WorldMapFrame and frame and frame:IsShown() and not COA_HighRiskCraft_UserClose then
        COA_HighRiskCraft_WindowWasOpen = true
        COA_HighRiskCraft_KeepWindow = true
        DetachForMap()
        mapGuard:Show()
    end
    originalShowUIPanel(which, force)
    if which == WorldMapFrame and COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose then
        DetachForMap()
        mapGuard:Show()
    end
end

if WorldMapFrame then
    local originalMapShow = WorldMapFrame.Show
    WorldMapFrame.Show = function(self, ...)
        if frame and (frame:IsShown() or frame:IsVisible()) and not COA_HighRiskCraft_UserClose then
            COA_HighRiskCraft_WindowWasOpen = true
            COA_HighRiskCraft_KeepWindow = true
            DetachForMap()
            mapGuard:Show()
        end
        originalMapShow(self, ...)
        if COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose then
            DetachForMap()
            mapGuard:Show()
        end
    end
    if WorldMapFrame.HookScript then
        WorldMapFrame:HookScript("OnShow", function()
            if COA_HighRiskCraft_WindowWasOpen and not COA_HighRiskCraft_UserClose then
                DetachForMap()
                mapGuard:Show()
            end
        end)
        WorldMapFrame:HookScript("OnHide", function()
            COA_HighRiskCraft_KeepWindow = false
            AttachToUIParent()
        end)
    end
end

prime = CreateFrame("Frame")
prime:Hide()
prime.elapsed = 0
prime.runs = 0
prime:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + elapsed
    if self.elapsed < 0.5 then
        return
    end
    self.elapsed = 0
    self.runs = self.runs + 1
    PrimeItems()
    RefreshIcons()
    if self.runs >= 40 or not ItemsPending() then
        self:Hide()
    end
end)
if frame then
    frame.prime = prime
end

local function AttachPrime()
    if frame then
        frame.prime = prime
    end
end

SLASH_COAHIGHRISK1 = "/hrcraft"
SLASH_COAHIGHRISK2 = "/highrisk"
SLASH_COAHIGHRISK3 = "/hrc"
SlashCmdList.COAHIGHRISK = function(msg)
    msg = string.lower(msg or "")
    if msg == "reset" then
        if frame then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER")
        end
        local db = DB()
        db.point, db.rel, db.x, db.y = nil, nil, nil, nil
        db.minimapAngle = math.rad(200)
        if minimapButton then
            minimapButton.angle = db.minimapAngle
            PlaceMinimap(db.minimapAngle)
        end
        Say("window and minimap button reset.")
        return
    end
    COA_HighRiskCraft_Toggle()
    AttachPrime()
end
