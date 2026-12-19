-- World map altar pins for the 3.3.5 map (GetCurrentMapAreaID / SetMapZoom).
-- SetMapByID does not exist on a stock 3.3.5 client. The world map's OnShow
-- calls SetMapToCurrentZone, so the altar zone is applied only after the map
-- is shown. Pins are parented to WorldMapButton.

local ALTARS = COA_HighRiskCraft_Altars or {}

local PIN_SIZE = 18
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local QUALITY_COLOR = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 1, 1, 1 },
    [2] = { 0.12, 1, 0 },
    [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 },
    [5] = { 1, 0.5, 0 },
}
local pins = {}
local focusKey
local focusItem
local desiredArea
local applying = false
local scanUsed = false
local toggle
local productsByKey

local ZONE_ZOOM = {
    [202] = { 1, 23 }, -- Un'Goro Crater
    [262] = { 1, 15 }, -- Silithus
    [282] = { 1, 24 }, -- Winterspring
    [182] = { 1, 2 },  -- Azshara
    [183] = { 1, 10 }, -- Felwood
    [122] = { 1, 11 }, -- Feralas
    [322] = { 1, 14 }, -- Orgrimmar
    [24] = { 2, 9 },   -- Eastern Plaguelands
    [23] = { 2, 27 },  -- Western Plaguelands
    [20] = { 2, 4 },   -- Blasted Lands
    [30] = { 2, 5 },   -- Burning Steppes
    [302] = { 2, 21 }, -- Stormwind City
    [33] = { 2, 6 },   -- Deadwind Pass
    [25] = { 2, 13 },  -- Hillsbrad Foothills
}

local function DB()
    if type(COA_HighRiskCraftDB) ~= "table" then
        COA_HighRiskCraftDB = {}
    end
    if type(COA_HighRiskCraftDB.mapIndex) ~= "table" then
        COA_HighRiskCraftDB.mapIndex = {}
    end
    if COA_HighRiskCraftDB.showAltars == nil then
        COA_HighRiskCraftDB.showAltars = true
    end
    return COA_HighRiskCraftDB
end

local function FindAltar(key)
    local i
    for i = 1, #ALTARS do
        if ALTARS[i].key == key then
            return ALTARS[i]
        end
    end
    return nil
end

local function AltarsEnabled()
    return DB().showAltars and true or false
end

local function CurrentArea()
    if GetCurrentMapAreaID then
        return GetCurrentMapAreaID()
    end
    return nil
end

local function ProductsFor(key)
    if not productsByKey then
        productsByKey = {}
        local rows = COA_HighRiskCraft_Rows or {}
        local i
        for i = 1, #rows do
            local row = rows[i]
            if row.altarKey and row.final and row.final > 0 then
                local list = productsByKey[row.altarKey]
                if not list then
                    list = {}
                    productsByKey[row.altarKey] = list
                end
                local seen = false
                local j
                for j = 1, #list do
                    if list[j].item == row.final then
                        seen = true
                    end
                end
                if not seen then
                    list[#list + 1] = {
                        item = row.final,
                        name = row.finalName,
                        quality = row.finalQuality,
                        icon = row.finalIcon,
                    }
                end
            end
        end
    end
    return productsByKey[key] or {}
end

local function ItemIcon(itemId, iconName)
    if itemId then
        local texture = select(10, GetItemInfo(itemId))
        if texture then
            return texture
        end
    end
    if type(iconName) == "string" and iconName ~= "" then
        if string.find(iconName, "\\", 1, true) then
            return iconName
        end
        return "Interface\\Icons\\" .. iconName
    end
    return QUESTION
end

local iconWait = CreateFrame("Frame")
iconWait:Hide()
iconWait.elapsed = 0
iconWait.runs = 0
iconWait:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + elapsed
    if self.elapsed < 0.5 then
        return
    end
    self.elapsed = 0
    self.runs = self.runs + 1
    if COA_HighRiskCraft_RefreshMapIcons then
        COA_HighRiskCraft_RefreshMapIcons()
    end
    if self.runs >= 12 then
        self:Hide()
    end
end)

local function HidePins()
    local i
    for i = 1, #pins do
        pins[i]:Hide()
        pins[i].altar = nil
        pins[i].itemId = nil
    end
end

function COA_HighRiskCraft_MapTooltip()
    local tip = COAHighRiskCraftAltarTip
    local parent = WorldMapFrame or UIParent
    if not tip then
        tip = CreateFrame("GameTooltip", "COAHighRiskCraftAltarTip", parent, "GameTooltipTemplate")
        tip:SetClampedToScreen(true)
    end
    if tip:GetParent() ~= parent then
        tip:SetParent(parent)
    end
    tip:SetFrameStrata("TOOLTIP")
    tip:SetFrameLevel(400)
    return tip
end

local function EnsurePin(index)
    local pin = pins[index]
    if pin then
        return pin
    end
    pin = CreateFrame("Button", nil, WorldMapButton)
    pin:SetSize(PIN_SIZE, PIN_SIZE)
    pin:EnableMouse(true)
    pin:RegisterForClicks("LeftButtonUp")
    pin:SetFrameStrata("FULLSCREEN_DIALOG")
    pin:SetFrameLevel(30)
    pin:SetHitRectInsets(-6, -6, -6, -6)
    -- The minimap highlight is a bright ring on an opaque black square.
    -- ADD blending drops the black; the ring stays behind the item icon.
    pin.ring = pin:CreateTexture(nil, "BACKGROUND")
    pin.ring:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    pin.ring:SetBlendMode("ADD")
    pin.ring:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin.ring:SetSize(PIN_SIZE + 12, PIN_SIZE + 12)
    pin.ring:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.ring:SetAlpha(0.9)
    pin.ring:Hide()
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetSize(PIN_SIZE - 2, PIN_SIZE - 2)
    pin.icon:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin.icon:SetBlendMode("BLEND")
    pin:SetScript("OnEnter", function(self)
        local altar = self.altar
        if not altar then
            return
        end
        local tip = COA_HighRiskCraft_MapTooltip()
        tip:SetOwner(self, "ANCHOR_RIGHT")
        tip:ClearLines()
        local linked = false
        if self.itemId then
            local _, link = GetItemInfo(self.itemId)
            if not link then
                link = "item:" .. self.itemId .. ":0:0:0:0:0:0:0"
            end
            linked = pcall(tip.SetHyperlink, tip, link)
        end
        if not linked then
            local color = QUALITY_COLOR[self.itemQuality or 1] or QUALITY_COLOR[1]
            tip:SetText(self.itemName or altar.name or "Unknown item", color[1], color[2], color[3])
            if self.itemId then
                tip:AddLine("Item information is still loading.", 0.7, 0.7, 0.7, true)
            end
        end
        tip:AddLine(altar.name or "", 1, 0.82, 0.2, true)
        tip:AddLine(altar.zone or "", 0.6, 0.8, 1, true)
        tip:AddLine(altar.where or "", 0.9, 0.9, 0.9, true)
        tip:SetFrameStrata("TOOLTIP")
        tip:Show()
    end)
    pin:SetScript("OnLeave", function()
        local tip = COAHighRiskCraftAltarTip
        if tip then
            tip:Hide()
        end
    end)
    pin:SetScript("OnClick", function(self)
        if self.altar and COA_HighRiskCraft_SelectAltar then
            COA_HighRiskCraft_SelectAltar(self.altar.key, self.itemId)
        end
    end)
    pins[index] = pin
    return pin
end

local function DrawPins()
    if not WorldMapFrame or not WorldMapFrame:IsShown() or not WorldMapButton or not WorldMapDetailFrame then
        HidePins()
        return
    end
    if not AltarsEnabled() then
        HidePins()
        return
    end
    local width = WorldMapDetailFrame:GetWidth()
    local height = WorldMapDetailFrame:GetHeight()
    local left = WorldMapDetailFrame:GetLeft()
    local top = WorldMapDetailFrame:GetTop()
    local parentLeft = WorldMapButton:GetLeft()
    local parentTop = WorldMapButton:GetTop()
    local area = CurrentArea()
    if not area or not width or width == 0 or not left or not parentLeft then
        HidePins()
        return
    end
    local offsetX = left - parentLeft
    local offsetY = top - parentTop
    local count = 0
    local missing = false
    local a, s, p
    for a = 1, #ALTARS do
        local altar = ALTARS[a]
        local products = ProductsFor(altar.key)
        local productCount = #products
        if productCount < 1 then
            productCount = 1
        end
        for s = 1, #altar.spots do
            local spot = altar.spots[s]
            local px, py = spot.x, spot.y
            if spot.area == area and px and py then
                if px < 0 then
                    px = 0.02
                elseif px > 1 then
                    px = 0.98
                end
                if py < 0 then
                    py = 0.02
                elseif py > 1 then
                    py = 0.98
                end
                for p = 1, productCount do
                    local product = products[p]
                    count = count + 1
                    local pin = EnsurePin(count)
                    pin:EnableMouse(true)
                    pin:SetFrameStrata("FULLSCREEN_DIALOG")
                    pin:SetFrameLevel(30)
                    pin.altar = altar
                    pin.itemId = product and product.item or nil
                    pin.itemName = product and product.name or nil
                    pin.itemQuality = product and product.quality or nil
                    pin.iconName = product and product.icon or nil
                    if pin.itemId then
                        GetItemInfo(pin.itemId)
                    end
                    local texture = ItemIcon(pin.itemId, pin.iconName)
                    if texture == QUESTION and pin.itemId then
                        missing = true
                    end
                    pin.icon:SetTexture(texture)
                    pin.icon:SetVertexColor(1, 1, 1)
                    local dx = (p - (productCount + 1) / 2) * (PIN_SIZE + 2)
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT", offsetX + px * width + dx, offsetY - py * height)
                    local focused = focusKey == altar.key and (not focusItem or pin.itemId == focusItem)
                    pin.focused = focused
                    if focused then
                        pin.ring:Show()
                    else
                        pin.ring:Hide()
                    end
                    pin:Show()
                end
            end
        end
    end
    local i
    for i = count + 1, #pins do
        pins[i]:Hide()
        pins[i].altar = nil
        pins[i].itemId = nil
    end
    if missing then
        if not iconWait:IsShown() then
            iconWait.runs = 0
            iconWait.elapsed = 0
            iconWait:Show()
        end
    else
        iconWait:Hide()
    end
end

function COA_HighRiskCraft_RefreshMapIcons()
    DrawPins()
end

local function Remember(area, continent, zone)
    DB().mapIndex[area] = continent * 1000 + zone
end

local function TryZoom(area, continent, zone)
    if not continent or not zone then
        return false
    end
    SetMapZoom(continent, zone)
    if CurrentArea() == area then
        Remember(area, continent, zone)
        return true
    end
    return false
end

local function ScanZoom(area)
    if scanUsed then
        return false
    end
    scanUsed = true
    local c, z
    for c = 1, 2 do
        local count = select("#", GetMapZones(c))
        for z = 1, count do
            SetMapZoom(c, z)
            if CurrentArea() == area then
                Remember(area, c, z)
                return true
            end
        end
    end
    return false
end

local function OpenArea(area)
    if not area then
        return false
    end
    if SetMapByID then
        SetMapByID(area)
        if CurrentArea() == area or not GetCurrentMapAreaID then
            return true
        end
    end
    local packed = DB().mapIndex[area]
    local pair = ZONE_ZOOM[area]
    if packed then
        if TryZoom(area, math.floor(packed / 1000), packed % 1000) then
            return true
        end
    end
    if pair and TryZoom(area, pair[1], pair[2]) then
        return true
    end
    return ScanZoom(area)
end

local function ShowWorldMap()
    if not WorldMapFrame then
        return
    end
    if COA_HighRiskCraft_PrepareMapOpen then
        COA_HighRiskCraft_PrepareMapOpen()
    end
    if not WorldMapFrame:IsShown() then
        if ShowUIPanel then
            ShowUIPanel(WorldMapFrame)
        else
            WorldMapFrame:Show()
        end
    end
    if COA_HighRiskCraft_RestoreWindow then
        COA_HighRiskCraft_RestoreWindow()
    end
end

function COA_HighRiskCraft_AltarsShown()
    return AltarsEnabled()
end

function COA_HighRiskCraft_SetAltarsShown(enabled)
    DB().showAltars = enabled and true or false
    if toggle then
        toggle:SetChecked(AltarsEnabled())
    end
    DrawPins()
end

local reapply = CreateFrame("Frame")
reapply:Hide()
reapply.left = 0
reapply:SetScript("OnUpdate", function(self)
    self.left = self.left - 1
    if desiredArea and CurrentArea() ~= desiredArea then
        applying = true
        OpenArea(desiredArea)
        applying = false
    end
    DrawPins()
    if self.left <= 0 or CurrentArea() == desiredArea then
        self:Hide()
    end
end)

function COA_HighRiskCraft_ShowAltar(key, itemId)
    local altar = FindAltar(key)
    if not altar then
        return
    end
    focusKey = key
    if itemId and itemId > 0 then
        focusItem = itemId
    else
        focusItem = nil
    end
    local area = altar.area
    if not area and altar.spots[1] then
        area = altar.spots[1].area
    end
    desiredArea = area
    scanUsed = false
    DB().showAltars = true
    if toggle then
        toggle:SetChecked(true)
    end
    -- ShowUIPanel runs WorldMapFrame OnShow, which calls SetMapToCurrentZone.
    -- Set the altar continent and zone only after that reset.
    applying = true
    ShowWorldMap()
    if area then
        OpenArea(area)
    end
    applying = false
    DrawPins()
    reapply.left = 12
    reapply:Show()
end

local function EnsureToggle()
    if toggle or not WorldMapFrame then
        return
    end
    toggle = CreateFrame("CheckButton", "COAHighRiskCraftMapToggle", WorldMapFrame, "OptionsCheckButtonTemplate")
    local anchor = WorldMapFrameCloseButton or WorldMapFrame
    if anchor == WorldMapFrame then
        toggle:SetPoint("TOPRIGHT", WorldMapFrame, "TOPRIGHT", -180, -8)
    else
        toggle:SetPoint("RIGHT", anchor, "LEFT", -150, 0)
    end
    local label = _G[toggle:GetName() .. "Text"]
    if label then
        label:SetText("High Risk altars")
    end
    toggle:SetChecked(AltarsEnabled())
    toggle:SetScript("OnClick", function(self)
        COA_HighRiskCraft_SetAltarsShown(self:GetChecked())
    end)
    toggle:SetScript("OnEnter", function(self)
        local tip = COA_HighRiskCraft_MapTooltip()
        tip:SetOwner(self, "ANCHOR_RIGHT")
        tip:SetText("High Risk altars")
        tip:AddLine("Show or hide refining stations on this map.", 1, 1, 1, true)
        tip:SetFrameStrata("TOOLTIP")
        tip:Show()
    end)
    toggle:SetScript("OnLeave", function()
        if COAHighRiskCraftAltarTip then
            COAHighRiskCraftAltarTip:Hide()
        end
    end)
end

local pulse = CreateFrame("Frame")
pulse.elapsed = 0
pulse:SetScript("OnUpdate", function(self, elapsed)
    if not focusKey or not WorldMapFrame or not WorldMapFrame:IsShown() then
        return
    end
    self.elapsed = self.elapsed + elapsed
    local alpha = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(self.elapsed * 5))
    local i
    for i = 1, #pins do
        local pin = pins[i]
        if pin:IsShown() and pin.focused and pin.ring then
            pin.ring:SetAlpha(alpha)
        end
    end
end)

local layoutWait = CreateFrame("Frame")
layoutWait:Hide()
layoutWait.left = 0
layoutWait:SetScript("OnUpdate", function(self)
    self.left = self.left - 1
    if WorldMapFrame and WorldMapFrame:IsShown() then
        DrawPins()
    end
    if self.left <= 0 then
        self:Hide()
    end
end)

local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("WORLD_MAP_UPDATE")
driver:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "COA_HighRiskCraft" then
        return
    end
    if applying then
        return
    end
    EnsureToggle()
    if desiredArea and WorldMapFrame and WorldMapFrame:IsShown() and reapply:IsShown() and CurrentArea() ~= desiredArea then
        applying = true
        OpenArea(desiredArea)
        applying = false
    end
    DrawPins()
    layoutWait.left = 10
    layoutWait:Show()
end)
