-- Independently authored; see PROVENANCE.md for API and format references.
local _, addon = ...
local LIMIT = 16384
local function requireThat(ok, message)
    if not ok then error(message, 0) end
end
local function integer(x, minimum, maximum)
    return type(x) == "number" and x == math.floor(x) and x >= minimum and x <= maximum
end
local function listSize(t, max)
    requireThat(type(t) == "table", "Missing list data.")
    local count = 0
    for k in pairs(t) do
        requireThat(integer(k, 1, max), "Invalid list data.")
        count = count + 1
    end
    for i = 1, count do requireThat(t[i] ~= nil, "Incomplete list data.") end
    return count
end

-- Bit fields are little-endian across six-bit characters, not RFC4648 bytes.
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local digits = {}
for i = 1, #alphabet do digits[alphabet:sub(i,i)] = i-1 end
local function reader(text)
    requireThat(type(text) == "string" and #text <= LIMIT, "Import text is too long or missing.")
    text = text:match("^%s*(.-)%s*$")
    requireThat(#text >= 26 and not text:find("[^A-Za-z0-9+/]"), "Paste a valid talent export string.")
    local pos, size = 0, #text * 6
    local function take(n)
        requireThat(pos+n <= size, "The talent string is truncated.")
        local value = 0
        for j = 0, n-1 do
            local digit = digits[text:sub(math.floor(pos/6)+1, math.floor(pos/6)+1)]
            value = value + math.floor(digit / 2^(pos%6)) % 2 * 2^j
            pos = pos + 1
        end
        return value
    end
    local function finish()
        requireThat(size-pos < 6 and take(size-pos) == 0, "Unexpected extra data or nonzero padding.")
    end
    return take, finish
end

local function context(expected, initial)
    requireThat(not InCombatLockdown(), "Cannot import in combat.")
    local frame = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    requireThat(frame and frame:IsVisible(), "Open your own Talent panel first.")
    requireThat(frame:IsInspecting() == false, "Cannot import while inspecting.")
    requireThat(C_ClassTalents.CanEditTalents() == true, "Talents cannot be edited right now.")
    requireThat(C_ClassTalents.GetStarterBuildActive() == false, "Select a custom loadout instead of Starter Build.")
    local config = C_ClassTalents.GetActiveConfigID()
    local spec = PlayerUtil.GetCurrentSpecID()
    requireThat(integer(config, 1, 2147483647) and integer(spec, 1, 65535), "Active talent data is missing.")
    requireThat(frame:GetConfigID() == config, "The Talent panel is not showing your active loadout.")
    local tree = C_ClassTalents.GetTraitTreeForSpec(spec)
    local info = C_Traits.GetConfigInfo(config)
    requireThat(integer(tree, 1, 2147483647) and info and info.ID == config
        and info.type == Enum.TraitConfigType.Combat and listSize(info.treeIDs, 16) == 1
        and info.treeIDs[1] == tree, "Active talent tree is unavailable or unsupported.")
    if initial then
        requireThat(C_Traits.ConfigHasStagedChanges(config) == false,
            "Apply or undo your existing staged changes first.")
    end
    if expected then
        requireThat(config == expected.config and spec == expected.spec and tree == expected.tree,
            "The active talent loadout changed.")
    end
    return {config=config, spec=spec, tree=tree}
end

local function nodeInfo(config, id)
    local n = C_Traits.GetNodeInfo(config, id)
    requireThat(n and n.ID == id and integer(n.ranksPurchased, 0, 1000)
        and integer(n.activeRank, n.ranksPurchased, 1000)
        and integer(n.maxRanks, 0, 1000), "Incomplete talent metadata at node "..id..".")
    return n
end

local function validGrant(config, node, entry)
    if node.activeRank - node.ranksPurchased == 1 then return true end
    local function inspectConditions(ids)
        local found = false
        for i=1,listSize(ids, 512) do
            local id = ids[i]
            requireThat(integer(id, 1, 2147483647), "Invalid talent condition ID.")
            local c = C_Traits.GetConditionInfo(config, id)
            requireThat(c and c.condID == id, "Missing talent grant condition.")
            if c.type == Enum.TraitConditionType.Granted and c.ranksGranted == 1 then
                -- A different hero subtree may only activate this condition after selection.
                if c.isMet == true or node.subTreeID then found = true end
            end
        end
        return found
    end
    local a = inspectConditions(node.conditionIDs)
    local b = inspectConditions(entry.conditionIDs)
    return a or b
end

local function parse(text, ctx, allowUnverified)
    local read, finish = reader(text)
    requireThat(read(8) == C_Traits.GetLoadoutSerializationVersion(), "Unsupported talent string version.")
    requireThat(read(16) == ctx.spec, "The talent string is for another specialization.")
    local hash = C_Traits.GetTreeHash(ctx.tree)
    requireThat(listSize(hash,16) == 16, "Talent tree fingerprint is missing.")
    local nonzero, match = false, true
    for i=1,16 do
        local byte = read(8)
        requireThat(integer(hash[i],0,255), "Invalid tree fingerprint metadata.")
        if byte ~= 0 then nonzero = true end
        if byte ~= hash[i] then match = false end
    end
    requireThat(nonzero or allowUnverified == true, "This string has no tree fingerprint. Enable unverified imports to continue.")
    requireThat(not nonzero or match, "The talent tree changed. Re-export this build.")
    local nodes = C_Traits.GetTreeNodes(ctx.tree)
    local count = listSize(nodes, 4096)
    requireThat(count > 0, "No talent nodes are available.")
    local plan, total, heroTarget, lastID = {}, 0, nil, 0
    local types = Enum.TraitNodeType
    for i=1,count do
        local id = nodes[i]
        requireThat(integer(id,lastID+1,2147483647), "Invalid talent tree node order.")
        lastID = id
        local n = nodeInfo(ctx.config,id)
        local goal = {id=id, ranks=0, grant=false, subtree=n.subTreeID, priorGranted=n.activeRank-n.ranksPurchased}
        plan[i] = goal
        if read(1) == 1 then
            local isChoice = n.type == types.Selection or n.type == types.SubTreeSelection
            requireThat(isChoice or n.type == types.Single or n.type == types.Tiered, "Unsupported selected talent type.")
            requireThat(n.maxRanks > 0, "A selected talent has no ranks.")
            local purchased = read(1) == 1
            local chosen = 1
            if purchased then
                local partial = read(1) == 1
                goal.ranks = partial and read(6) or n.maxRanks
                requireThat(integer(goal.ranks,1,n.maxRanks) and (not partial or goal.ranks < n.maxRanks), "Invalid talent rank.")
                local choiceFlag = read(1) == 1
                requireThat(choiceFlag == isChoice, "Talent choice encoding does not match the tree.")
                if choiceFlag then chosen = read(2)+1 end
            else
                goal.grant = true
                requireThat(not isChoice, "A granted choice cannot be verified from this format.")
            end
            local entries = listSize(n.entryIDs,64)
            requireThat(entries >= chosen and entries > 0, "Missing talent entry.")
            requireThat(n.type ~= types.Single or entries == 1, "Ambiguous single talent metadata.")
            local entry, capacity, seen = nil, 0, {}
            for j=1,entries do
                local entryID = n.entryIDs[j]
                requireThat(integer(entryID,1,2147483647) and not seen[entryID], "Invalid talent entry ID.")
                seen[entryID] = true
                local info = C_Traits.GetEntryInfo(ctx.config,entryID)
                requireThat(info and integer(info.maxRanks,0,1000), "Missing talent entry metadata.")
                capacity = capacity + info.maxRanks
                if j == chosen then entry = info end
            end
            if n.type == types.Tiered then
                requireThat(capacity >= n.maxRanks, "Incomplete tiered talent rank data.")
            else
                requireThat(entry.maxRanks >= math.max(1,goal.ranks), "Talent entry rank exceeds metadata.")
            end
            if isChoice then
                goal.entry = n.entryIDs[chosen]
                requireThat(goal.ranks == 1, "Multi-rank choices are not supported.")
                if n.type == types.SubTreeSelection then
                    requireThat(integer(entry.subTreeID,1,2147483647) and not heroTarget, "Invalid hero specialization choice.")
                    heroTarget = entry.subTreeID
                end
            end
            if goal.grant then
                requireThat(validGrant(ctx.config,n,entry), "No verifiable grant at talent node "..id..".")
            end
            goal.visible = n.isVisible
            total = total + goal.ranks
            requireThat(total <= 4096, "Excessive number of requested ranks.")
        end
    end
    finish()
    for _,g in ipairs(plan) do
        if g.ranks == 0 and not g.grant and g.priorGranted > 0 and (not g.subtree or g.subtree == heroTarget) then
            error("The import omits an already granted talent at node "..g.id..".",0)
        end
        if g.ranks > 0 or g.grant then
            requireThat((g.subtree and g.subtree == heroTarget) or (not g.subtree and g.visible == true),
                "A selected talent does not belong to the requested tree/subtree.")
        end
    end
    ctx.plan, ctx.total = plan,total
    return ctx
end

local function matches(n,g)
    if n.ranksPurchased ~= g.ranks then return false end
    local granted = n.activeRank - n.ranksPurchased
    if g.grant then return granted == 1 end
    if g.ranks == 0 then return granted == 0 end
    -- Format records purchased ranks, not a simultaneous separate granted rank.
    if g.entry then return n.activeEntry and n.activeEntry.entryID == g.entry end
    return true
end

-- Read-only view. Any unknown spell names have a stable node/entry fallback.
local function safeName(config, node, entryID)
    if not entryID or not C_Traits.GetDefinitionInfo or not C_Spell or not C_Spell.GetSpellName then
        return "Node "..node.ID..(entryID and (" / entry "..entryID) or "")
    end
    local ok, name = pcall(function()
        local entry = C_Traits.GetEntryInfo(config, entryID)
        local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
        return def and def.spellID and C_Spell.GetSpellName(def.spellID)
    end)
    if ok and (not issecretvalue or not issecretvalue(name)) and type(name) == "string" and name ~= "" then
        return name.." (node "..node.ID..")"
    end
    return "Node "..node.ID.." / entry "..entryID
end

local function describeNode(config,n,entry)
    return safeName(config,n,entry or (n.entryIDs and #n.entryIDs == 1 and n.entryIDs[1]))
end

local function preview(text,allowUnverified)
    local ok,result,key = pcall(function()
        local ctx = parse(text,context(nil,true),allowUnverified)
        local lines, signature = {}, {ctx.config,ctx.spec,ctx.tree}
        for _,g in ipairs(ctx.plan) do
            local n = nodeInfo(ctx.config,g.id)
            local beforeRank = n.ranksPurchased
            local beforeGrant = n.activeRank - beforeRank
            local beforeEntry = n.activeEntry and n.activeEntry.entryID
            requireThat(not beforeEntry or integer(beforeEntry,1,2147483647),"Unreadable active choice.")
            signature[#signature+1] = table.concat({g.id,beforeRank,beforeGrant,beforeEntry or 0,g.ranks,g.grant and 1 or 0,g.entry or 0},":")
            if not matches(n,g) then
                local oldName = describeNode(ctx.config,n,beforeEntry)
                local newName = describeNode(ctx.config,n,g.entry)
                if g.entry and beforeEntry ~= g.entry and beforeRank > 0 then
                    lines[#lines+1] = "REMOVE  "..oldName.." x"..beforeRank
                    lines[#lines+1] = "ADD       "..newName.." x"..g.ranks
                elseif g.ranks > beforeRank then
                    lines[#lines+1] = "ADD       "..newName.." +"..(g.ranks-beforeRank).." rank(s)"
                elseif g.ranks < beforeRank then
                    lines[#lines+1] = "REMOVE  "..oldName.." -"..(beforeRank-g.ranks).." rank(s)"
                end
                -- Grants depend on active hero subtree and the live client.
                if (beforeGrant == 1) ~= g.grant and (g.ranks == 0 or beforeRank == 0) then
                    lines[#lines+1] = (g.grant and "EXPECTED GRANT  " or "GRANT REMOVED  ")..(g.grant and newName or oldName)
                end
            end
        end
        context(ctx,true)
        local header = #lines==0 and "No talent changes detected." or (#lines.." requested changes (ranks/choices/grants):")
        return header.."\n"..table.concat(lines,"\n"), table.concat(signature,";")
    end)
    if ok then return true,result,key end
    return false,"Preview unavailable. Nothing was changed. "..tostring(result)
end

local function backup()
    local ok,result = pcall(function()
        local ctx = context(nil,true)
        local frame = PlayerSpellsFrame.TalentsFrame
        requireThat(type(frame.GetLoadoutExportString) == "function","Blizzard's export function is unavailable.")
        local text = frame:GetLoadoutExportString()
        requireThat(type(text) == "string" and #text >= 26 and #text <= LIMIT and not text:find("[^A-Za-z0-9+/]"),"No readable Blizzard export was returned.")
        -- Verify the export describes the intended current specialization and contains
        -- a nonzero matching fingerprint; never synthesize an export.
        local read = reader(text)
        requireThat(read(8)==C_Traits.GetLoadoutSerializationVersion() and read(16)==ctx.spec,"Unexpected export header.")
        local hash = C_Traits.GetTreeHash(ctx.tree)
        requireThat(listSize(hash,16)==16,"Tree fingerprint missing.")
        local nonzero=false
        for i=1,16 do
            local b=read(8); requireThat(b==hash[i],"Export tree changed.")
            nonzero=nonzero or b~=0
        end
        requireThat(nonzero,"Export tree fingerprint missing.")
        context(ctx,true)
        return text
    end)
    if ok then return true,result end
    return false,"Backup unavailable. "..tostring(result)
end

addon.Preview = preview
addon.Backup = backup

local function stage(text, allowUnverified)
    local mutation = false
    local ok, result = pcall(function()
        local ctx = parse(text,context(nil,true),allowUnverified)
        local already = true
        for _,g in ipairs(ctx.plan) do
            if not matches(nodeInfo(ctx.config,g.id),g) then already=false; break end
        end
        if already then return "This build already matches your active talents." end
        context(ctx,true)
        mutation = true -- even a failed mutating call may have affected state
        requireThat(C_Traits.ResetTree(ctx.config,ctx.tree) == true, "Talent reset did not succeed.")
        -- Multiple passes let the game resolve prerequisites, hero trees and tiered nodes.
        -- Every successful action must advance observed ranks to permit another pass.
        for pass=1,ctx.total+1 do
            local progress = false
            for _,g in ipairs(ctx.plan) do
                if g.ranks > 0 then
                    local n = nodeInfo(ctx.config,g.id)
                    requireThat(n.ranksPurchased <= g.ranks, "Unexpected rank after reset.")
                    if n.ranksPurchased < g.ranks then
                        local entryID = g.entry or (n.nextEntry and n.nextEntry.entryID) or (n.entryIDs and #n.entryIDs == 1 and n.entryIDs[1])
                        if entryID and C_Traits.CanPurchaseRank(ctx.config,g.id,entryID) == true then
                            context(ctx,false)
                            local before = n.ranksPurchased
                            local changed
                            if g.entry then changed = C_Traits.SetSelection(ctx.config,g.id,g.entry)
                            else changed = C_Traits.PurchaseRank(ctx.config,g.id) end
                            local now = nodeInfo(ctx.config,g.id)
                            requireThat(changed == true and now.ranksPurchased > before
                                and now.ranksPurchased <= g.ranks, "Talent purchase made no expected progress at node "..g.id..".")
                            progress = true
                        end
                    end
                end
            end
            local complete = true
            for _,g in ipairs(ctx.plan) do
                if not matches(nodeInfo(ctx.config,g.id),g) then complete=false; break end
            end
            if complete then
                context(ctx,false)
                requireThat(C_Traits.ConfigHasStagedChanges(ctx.config) == true, "No staged changes were detected.")
                return "Build staged. Review your talents, then press Blizzard's Apply Changes."
            end
            requireThat(progress, "Some talents could not be staged (prerequisites, points or grants).")
        end
        error("Talent import exceeded its progress limit.",0)
    end)
    if ok then return true,result end
    if mutation then
        return false,"Import stopped; partial staged changes may remain. Do not apply. Use Blizzard's Undo Changes. "..tostring(result)
    end
    return false,"Nothing was changed. "..tostring(result)
end

-- Kept private to this addon's namespace; mock tests exercise the production entry.
addon.Stage = stage

local panel
local function showPanel()
    if InCombatLockdown() then
        print("EasyTalentImport: Cannot import in combat.")
        return
    end
    if not panel then
        panel = CreateFrame("Frame","EasyTalentImportDialog",UIParent,"BasicFrameTemplateWithInset")
        panel:SetSize(550,520)
        panel:SetPoint("CENTER")
        panel:SetFrameStrata("DIALOG")
        panel:SetClampedToScreen(true)
        panel.TitleText:SetText("EasyTalentImport")
        panel:EnableMouse(true)
        panel:SetMovable(true)
        panel:RegisterForDrag("LeftButton")
        panel:SetScript("OnDragStart",panel.StartMoving)
        panel:SetScript("OnDragStop",panel.StopMovingOrSizing)
        panel:SetScript("OnHide",function(self) self.input:ClearFocus(); if self.output then self.output:ClearFocus() end; self:StopMovingOrSizing(); self.reviewed=nil end)
        tinsert(UISpecialFrames,panel:GetName())

        local label = panel:CreateFontString(nil,"ARTWORK","GameFontHighlight")
        label:SetPoint("TOPLEFT",18,-34)
        label:SetWidth(514)
        label:SetJustifyH("LEFT")
        label:SetText("Paste a talent export from your current specialization. Preview changes, copy your current build, then stage in the active loadout without applying it.")

        local input = CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
        input:SetPoint("TOPLEFT",24,-82)
        input:SetSize(500,28)
        input:SetAutoFocus(false)
        input:SetMaxLetters(LIMIT+1)
        input:SetScript("OnEscapePressed",function() panel:Hide() end)
        panel.input = input

        local allow = CreateFrame("CheckButton",nil,panel,"UICheckButtonTemplate")
        allow:SetPoint("TOPLEFT",18,-115)
        local warning = panel:CreateFontString(nil,"ARTWORK","GameFontHighlightSmall")
        warning:SetPoint("LEFT",allow,"RIGHT",4,0)
        warning:SetWidth(470)
        warning:SetJustifyH("LEFT")
        warning:SetText("Allow guide-site strings with no tree fingerprint. The tree mapping cannot be verified; review before applying.")
        panel.allow = allow

        local status = panel:CreateFontString(nil,"ARTWORK","GameFontNormalSmall")
        status:SetPoint("TOPLEFT",18,-157)
        status:SetWidth(514)
        status:SetJustifyH("LEFT")
        panel.status = status

        local scroll = CreateFrame("ScrollFrame",nil,panel,"UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT",24,-220)
        scroll:SetSize(480,244)
        local output = CreateFrame("EditBox",nil,scroll)
        output:SetMultiLine(true)
        output:SetFontObject(GameFontHighlightSmall)
        output:SetWidth(480)
        output:SetHeight(244)
        output:SetAutoFocus(false)
        output:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        -- Output is local display/copy text, never used as import input.
        output:SetScript("OnTextChanged",function(self,userInput)
            if userInput then self:SetText(panel.outputValue or "") end
        end)
        scroll:SetScrollChild(output)
        panel.output = output
        local function setOutput(value)
            panel.outputValue=value
            output:SetText(value)
            local _,newlines=value:gsub("\n","\n")
            output:SetHeight(math.max(244,(newlines + math.ceil(#value/55)+1)*16))
            scroll:SetVerticalScroll(0)
        end
        local previewButton = CreateFrame("Button",nil,panel,"UIPanelButtonTemplate")
        previewButton:SetPoint("BOTTOMLEFT",18,14)
        previewButton:SetSize(140,24)
        previewButton:SetText("Preview changes")
        panel.previewButton=previewButton
        previewButton:SetScript("OnClick",function()
            input:ClearFocus()
            panel.reviewed=nil
            local text, opt = input:GetText(), allow:GetChecked() == true
            local ok,message,key=preview(text,opt)
            setOutput(ok and message or "")
            status:SetText(ok and "Review the requested changes below. The game still validates prerequisites." or message)
            if ok then panel.reviewed={text=text,opt=opt,key=key} end
        end)
        local backupButton = CreateFrame("Button",nil,panel,"UIPanelButtonTemplate")
        backupButton:SetPoint("LEFT",previewButton,"RIGHT",8,0)
        backupButton:SetSize(172,24)
        backupButton:SetText("Copy current build")
        panel.backupButton=backupButton
        backupButton:SetScript("OnClick",function()
            panel.reviewed=nil
            local ok,message=backup()
            if ok then
                setOutput(message); output:SetFocus(); output:HighlightText()
                status:SetText("Current build selected. Press Ctrl+C to copy it; preview changes again before staging.")
            else
                setOutput(""); status:SetText(message)
            end
        end)
        panel.setOutput=setOutput
        local button = CreateFrame("Button",nil,panel,"UIPanelButtonTemplate")
        button:SetPoint("BOTTOMRIGHT",-18,14)
        button:SetSize(140,24)
        button:SetText("Stage talents")
        panel.stageButton=button
        button:SetScript("OnClick",function()
            input:ClearFocus()
            local text,opt=input:GetText(),allow:GetChecked()==true
            local ok,message,key=preview(text,opt)
            if not ok then
                panel.reviewed=nil; status:SetText(message); setOutput(""); return
            end
            local reviewed=panel.reviewed
            if not reviewed or reviewed.text~=text or reviewed.opt~=opt or reviewed.key~=key then
                panel.reviewed=nil
                status:SetText("Preview the current changes first; nothing was staged.")
                setOutput("")
                return
            end
            panel.reviewed=nil
            ok,message = stage(text,opt)
            status:SetText(message)
            if ok then
                panel:Hide()
                print("|cff80c0ffEasyTalentImport:|r "..message)
            end
        end)
        panel:RegisterEvent("PLAYER_REGEN_DISABLED")
        panel:SetScript("OnEvent",function(self) self:Hide() end)
    end
    panel.reviewed=nil
    panel.setOutput("")
    panel.allow:SetChecked(false)
    panel.status:SetText("Open your own Talent panel before staging. You must manually apply changes.")
    panel:Show()
    panel.input:SetFocus()
    panel.input:HighlightText()
end

SLASH_EASYTALENTIMPORT1 = "/eti"
SlashCmdList.EASYTALENTIMPORT = showPanel
