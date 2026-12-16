GearDumpDB = GearDumpDB or {}

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
f:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
f:RegisterEvent("UNIT_STATS")
f:RegisterEvent("PLAYER_LOGOUT")

local slots = {
    {1, "Head"}, {2, "Neck"}, {3, "Shoulder"}, {15, "Back"},
    {5, "Chest"}, {9, "Wrist"}, {10, "Hands"}, {6, "Waist"},
    {7, "Legs"}, {8, "Feet"}, {11, "Finger1"}, {12, "Finger2"},
    {13, "Trinket1"}, {14, "Trinket2"}, {16, "MainHand"}, {17, "OffHand"}
}

-- 今週の週次リセット日時（メンテナンス明け基準）のキーを生成（例: "2026-12-09"）
local function GetWeeklyResetKey()
    local secUntilReset = C_DateAndTime.GetSecondsUntilWeeklyReset()
    if not secUntilReset or secUntilReset <= 0 then
        return date("%Y-%m-%d")
    end
    local nextReset = GetServerTime() + secUntilReset
    local currentWeekStart = nextReset - (7 * 86400)
    return date("%Y-%m-%d", currentWeekStart)
end

-- ツールチップからエンチャント名テキストを抽出
local function GetEnchantText(slotId)
    local info = C_TooltipInfo.GetInventoryItem("player", slotId)
    if not info or not info.lines then return "None" end
    local pattern = "^" .. ENCHANTED_TOOLTIP_LINE:gsub("%%s", "(.+)")
    for _, line in ipairs(info.lines) do
        if line.leftText then
            local enchantName = line.leftText:match(pattern)
            if enchantName then
                enchantName = enchantName:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", ""):gsub("|T.-|t", "")
                return strtrim(enchantName)
            end
        end
    end
    return "None"
end

-- アイテムリンクからID・装着済み宝石を解析
local function ParseLink(link)
    local itemString = link:match("item:([%-?%d:]+)")
    if not itemString then return 0, {} end
    local parts = { strsplit(":", itemString) }
    local itemId = tonumber(parts[1]) or 0
    local gems = {}
    for i = 3, 6 do
        local gId = tonumber(parts[i])
        if gId and gId > 0 then
            local gName = C_Item.GetItemInfo(gId) or tostring(gId)
            table.insert(gems, gName)
        end
    end
    return itemId, gems
end

-- 総ソケット数を取得
local function GetTotalSockets(link)
    local stats = C_Item.GetItemStats(link)
    if not stats then return 0 end
    local count = 0
    for k, v in pairs(stats) do
        if k:find("^EMPTY_SOCKET_") then
            count = count + v
        end
    end
    return count
end

-- ステータス値を取得
local function safeNumber(val)
    if issecretvalue(val) then return 0 end
    return val or 0
end

local function round2(val)
    return math.floor(safeNumber(val) * 100) / 100
end

local function GetCharacterStats()
    return {
        strength = safeNumber(select(2, UnitStat("player", 1))),
        agility = safeNumber(select(2, UnitStat("player", 2))),
        stamina = safeNumber(select(2, UnitStat("player", 3))),
        intellect = safeNumber(select(2, UnitStat("player", 4))),
        critRating = safeNumber(GetCombatRating(CR_CRIT_SPELL)),
        critPct = round2(GetSpellCritChance(2)),
        hasteRating = safeNumber(GetCombatRating(CR_HASTE_SPELL)),
        hastePct = round2(GetHaste()),
        masteryRating = safeNumber(GetCombatRating(CR_MASTERY)),
        masteryPct = round2(GetMasteryEffect()),
        versRating = safeNumber(GetCombatRating(CR_VERSATILITY_DAMAGE_DONE)),
        versPct = round2(safeNumber(GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE)) + safeNumber(GetVersatilityBonus(CR_VERSATILITY_DAMAGE_DONE)))
    }
end

-- 週次断面（snapshots[resetKey][charKey]）に自動保存
local function SaveGear()
    local name = UnitName("player")
    if not name then return end
    local charKey = name .. "-" .. GetRealmName()
    local resetKey = GetWeeklyResetKey()

    GearDumpDB.snapshots = GearDumpDB.snapshots or {}
    GearDumpDB.snapshots[resetKey] = GearDumpDB.snapshots[resetKey] or {}

    local className = UnitClass("player") or "Unknown"
    local specIndex = GetSpecialization()
    local specName = specIndex and select(2, GetSpecializationInfo(specIndex)) or "None"
    local _, equippedIlvl = GetAverageItemLevel()

    local data = {
        updated = date("%Y-%m-%d %H:%M"),
        class = className,
        spec = specName,
        avgIlvl = round2(equippedIlvl),
        stats = GetCharacterStats(),
        items = {}
    }

    for _, slot in ipairs(slots) do
        local slotId, slotName = slot[1], slot[2]
        local link = GetInventoryItemLink("player", slotId)
        if link then
            local itemName = C_Item.GetItemInfo(link) or "Unknown"
            local ilvl = C_Item.GetDetailedItemLevelInfo(link) or 0
            local upg = C_Item.GetItemUpgradeInfo(link)
            local track = "None"
            if upg and upg.trackString then
                track = upg.trackString .. " " .. upg.currentLevel .. "/" .. upg.maxLevel
            end

            local itemId, gems = ParseLink(link)
            local enchant = GetEnchantText(slotId)
            local totalSockets = GetTotalSockets(link)
            local gemStatus = "None"
            if totalSockets > 0 or #gems > 0 then
                gemStatus = string.format("%d/%d", #gems, math.max(totalSockets, #gems))
                if #gems > 0 then
                    gemStatus = gemStatus .. " (" .. table.concat(gems, ", ") .. ")"
                end
            end

            data.items[slotName] = {
                id = itemId, name = itemName, ilvl = ilvl, track = track, enchant = enchant, gems = gemStatus
            }
        else
            data.items[slotName] = {
                id = 0, name = "None", ilvl = 0, track = "None", enchant = "None", gems = "None"
            }
        end
    end
    GearDumpDB.snapshots[resetKey][charKey] = data
end

f:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_STATS" and unit ~= "player" then return end
    SaveGear()
end)

local function esc(s)
    return tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"')
end

-- 選択された断面のJSON生成
local function BuildJSON(selectedKeys)
    local weekBlocks = {}
    for _, rKey in ipairs(selectedKeys) do
        local charsData = GearDumpDB.snapshots[rKey]
        if charsData then
            local chars = {}
            for char, data in pairs(charsData) do
                local st = data.stats or {}
                local statJson = string.format(
                    '{ "str": %d, "agi": %d, "sta": %d, "int": %d, "crit": { "rating": %d, "pct": %.2f }, "haste": { "rating": %d, "pct": %.2f }, "mastery": { "rating": %d, "pct": %.2f }, "versatility": { "rating": %d, "pct": %.2f } }',
                    st.strength or 0, st.agility or 0, st.stamina or 0, st.intellect or 0,
                    st.critRating or 0, st.critPct or 0,
                    st.hasteRating or 0, st.hastePct or 0,
                    st.masteryRating or 0, st.masteryPct or 0,
                    st.versRating or 0, st.versPct or 0
                )
                local itemLines = {}
                for _, slot in ipairs(slots) do
                    local sName = slot[2]
                    local it = data.items[sName] or { id = 0, name = "None", ilvl = 0, track = "None", enchant = "None", gems = "None" }
                    table.insert(itemLines, string.format(
                        '        "%s": { "id": %d, "name": "%s", "ilvl": %d, "track": "%s", "enchant": "%s", "gems": "%s" }',
                        sName, it.id, esc(it.name), it.ilvl, esc(it.track), esc(it.enchant), esc(it.gems)
                    ))
                end
                table.insert(chars, string.format(
                    '    "%s": {\n      "updated": "%s",\n      "class": "%s",\n      "spec": "%s",\n      "avgIlvl": %.2f,\n      "stats": %s,\n      "items": {\n%s\n      }\n    }',
                    esc(char), esc(data.updated), esc(data.class), esc(data.spec), data.avgIlvl or 0, statJson, table.concat(itemLines, ",\n")
                ))
            end
            table.insert(weekBlocks, string.format('  "%s": {\n%s\n  }', esc(rKey), table.concat(chars, ",\n")))
        end
    end
    return "{\n" .. table.concat(weekBlocks, ",\n") .. "\n}"
end

-- 選択された断面のCSV生成
local function BuildCSV(selectedKeys)
    local lines = { "ResetWeek,Character,Class,Spec,AvgIlvl,Str,Agi,Sta,Int,CritRating,CritPct,HasteRating,HastePct,MasteryRating,MasteryPct,VersRating,VersPct,Updated,Slot,ItemID,ItemName,iLevel,Track,Enchant,Gems" }
    for _, rKey in ipairs(selectedKeys) do
        local charsData = GearDumpDB.snapshots[rKey]
        if charsData then
            for char, data in pairs(charsData) do
                local st = data.stats or {}
                for _, slot in ipairs(slots) do
                    local sName = slot[2]
                    local it = data.items[sName] or { id = 0, name = "None", ilvl = 0, track = "None", enchant = "None", gems = "None" }
                    table.insert(lines, string.format(
                        '"%s","%s","%s","%s",%.2f,%d,%d,%d,%d,%d,%.2f,%d,%.2f,%d,%.2f,%d,%.2f,"%s","%s",%d,"%s",%d,"%s","%s","%s"',
                        esc(rKey), esc(char), esc(data.class), esc(data.spec), data.avgIlvl or 0,
                        st.strength or 0, st.agility or 0, st.stamina or 0, st.intellect or 0,
                        st.critRating or 0, st.critPct or 0,
                        st.hasteRating or 0, st.hastePct or 0,
                        st.masteryRating or 0, st.masteryPct or 0,
                        st.versRating or 0, st.versPct or 0,
                        esc(data.updated), sName, it.id, esc(it.name), it.ilvl, esc(it.track), esc(it.enchant), esc(it.gems)
                    ))
                end
            end
        end
    end
    return table.concat(lines, "\n")
end

-- ================= UI 構築 =================
local selectedWeeks = {}
local checkRows = {}

local ui = CreateFrame("Frame", "GearDumpFrame", UIParent, "BasicFrameTemplateWithInset")
ui:SetSize(960, 540)
ui:SetPoint("CENTER")
ui:SetFrameStrata("DIALOG")
ui:SetToplevel(true)
ui:SetMovable(true)
ui:EnableMouse(true)
ui:RegisterForDrag("LeftButton")
ui:SetScript("OnDragStart", ui.StartMoving)
ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
ui:Hide()

ui.TitleText:SetText("GearDump - Weekly Snapshots")

-- 左ペイン：週次断面リスト
local leftBg = CreateFrame("Frame", nil, ui, "InsetFrameTemplate")
leftBg:SetPoint("TOPLEFT", 12, -32)
leftBg:SetPoint("BOTTOMLEFT", 12, 42)
leftBg:SetWidth(280)

local leftScroll = CreateFrame("ScrollFrame", nil, leftBg, "UIPanelScrollFrameTemplate")
leftScroll:SetPoint("TOPLEFT", 6, -6)
leftScroll:SetPoint("BOTTOMRIGHT", -26, 6)

local leftContent = CreateFrame("Frame", nil, leftScroll)
leftContent:SetSize(240, 400)
leftScroll:SetScrollChild(leftContent)

-- 右ペイン：出力テキストエリア
local rightBg = CreateFrame("Frame", nil, ui, "InsetFrameTemplate")
rightBg:SetPoint("TOPLEFT", leftBg, "TOPRIGHT", 8, 0)
rightBg:SetPoint("BOTTOMRIGHT", -12, 42)

local rightScroll = CreateFrame("ScrollFrame", nil, rightBg, "UIPanelScrollFrameTemplate")
rightScroll:SetPoint("TOPLEFT", 8, -8)
rightScroll:SetPoint("BOTTOMRIGHT", -28, 8)

local eb = CreateFrame("EditBox", nil, rightScroll)
eb:SetMultiLine(true)
eb:SetFontObject(ChatFontNormal)
eb:SetWidth(610)
eb:SetAutoFocus(false)
eb:SetScript("OnEscapePressed", function() ui:Hide() end)
rightScroll:SetScrollChild(eb)

local function GetSortedWeeks()
    local keys = {}
    if GearDumpDB.snapshots then
        for k in pairs(GearDumpDB.snapshots) do
            table.insert(keys, k)
        end
    end
    table.sort(keys, function(a, b) return a > b end)
    return keys
end

local function GetSelectedKeys()
    local result = {}
    for _, k in ipairs(GetSortedWeeks()) do
        if selectedWeeks[k] then
            table.insert(result, k)
        end
    end
    return result
end

local function ExportData(format)
    local keys = GetSelectedKeys()
    if #keys == 0 then
        eb:SetText("-- Select one or more weekly snapshots from the list on the left --")
        return
    end
    if format == "csv" then
        eb:SetText(BuildCSV(keys))
    else
        eb:SetText(BuildJSON(keys))
    end
    eb:SetFocus()
    eb:HighlightText()
end

local function RefreshList()
    for _, row in ipairs(checkRows) do
        row:Hide()
    end

    local weeks = GetSortedWeeks()
    local currentWeek = GetWeeklyResetKey()

    for i, wKey in ipairs(weeks) do
        local row = checkRows[i]
        if not row then
            row = CreateFrame("Frame", nil, leftContent)
            row:SetSize(245, 28)

            row.cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
            row.cb:SetSize(24, 24)
            row.cb:SetPoint("LEFT", 2, 0)

            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            row.label:SetPoint("LEFT", row.cb, "RIGHT", 4, 0)
            row.label:SetJustifyH("LEFT")

            row.del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            row.del:SetSize(24, 20)
            row.del:SetPoint("RIGHT", -2, 0)
            row.del:SetText("X")

            checkRows[i] = row
        end

        row:SetPoint("TOPLEFT", 0, -(i - 1) * 30)

        local charCount = 0
        for _ in pairs(GearDumpDB.snapshots[wKey] or {}) do charCount = charCount + 1 end
        local suffix = (wKey == currentWeek) and " [Current Week]" or ""
        row.label:SetText(string.format("%s ( x %d )%s", wKey, charCount, suffix))

        row.cb:SetChecked(selectedWeeks[wKey] == true)
        row.cb:SetScript("OnClick", function(self)
            selectedWeeks[wKey] = self:GetChecked()
        end)

        row.del:SetScript("OnClick", function()
            GearDumpDB.snapshots[wKey] = nil
            selectedWeeks[wKey] = nil
            RefreshList()
            eb:SetText("")
        end)

        row:Show()
    end
    leftContent:SetHeight(math.max(400, #weeks * 30))
end

-- 下部コントロールボタン群
local btnSelectAll = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
btnSelectAll:SetSize(130, 24)
btnSelectAll:SetPoint("BOTTOMLEFT", 12, 12)
btnSelectAll:SetText("Select All")
btnSelectAll:SetScript("OnClick", function()
    for _, k in ipairs(GetSortedWeeks()) do selectedWeeks[k] = true end
    RefreshList()
end)

local btnClearSel = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
btnClearSel:SetSize(130, 24)
btnClearSel:SetPoint("LEFT", btnSelectAll, "RIGHT", 6, 0)
btnClearSel:SetText("Clear Selection")
btnClearSel:SetScript("OnClick", function()
    selectedWeeks = {}
    RefreshList()
end)

local btnExportJSON = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
btnExportJSON:SetSize(130, 24)
btnExportJSON:SetPoint("BOTTOMRIGHT", -150, 12)
btnExportJSON:SetText("JSON Export")
btnExportJSON:SetScript("OnClick", function() ExportData("json") end)

local btnExportCSV = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
btnExportCSV:SetSize(130, 24)
btnExportCSV:SetPoint("BOTTOMRIGHT", -12, 12)
btnExportCSV:SetText("CSV Export")
btnExportCSV:SetScript("OnClick", function() ExportData("csv") end)

local function OpenGearDump(msg)
    SaveGear()
    local currentWeek = GetWeeklyResetKey()
    if next(selectedWeeks) == nil then
        selectedWeeks[currentWeek] = true
    end
    RefreshList()
    ui:Show()
    local mode = strtrim(msg or ""):lower()
    ExportData(mode == "csv" and "csv" or "json")
end

SLASH_GEARDUMP1 = "/geardump"
SlashCmdList["GEARDUMP"] = OpenGearDump

local LibStub = LibStub
local LDB = LibStub("LibDataBroker-1.1")
local LibDBIcon = LibStub("LibDBIcon-1.0")
local minimapDB = type(GearDumpDB.minimap) == "table" and GearDumpDB.minimap or {}
GearDumpDB.minimap = minimapDB
if minimapDB.minimapPos == nil then
    minimapDB.minimapPos = tonumber(GearDumpDB.minimapAngle) or 220
end
if minimapDB.hide == nil then
    minimapDB.hide = false
end

local launcher = LDB:NewDataObject("GearDump", {
    type = "launcher",
    text = "GearDump",
    icon = "Interface\\Icons\\INV_Misc_Gear_01",
    OnClick = function(_, mouseButton)
        if mouseButton == "LeftButton" then
            OpenGearDump("")
        end
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine("GearDump")
        tooltip:AddLine("Click to open weekly gear snapshots.", 1, 1, 1)
        tooltip:AddLine("Drag to move this button.", 1, 1, 1)
    end
})

LibDBIcon:Register("GearDump", launcher, minimapDB)
