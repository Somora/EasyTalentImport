-- Lua 5.1 compatible harness. The fixture encoder builds bit vectors independently.
local function encode(nodes,options)
    options=options or {}
    local bits={}
    local function field(width,value)
        for i=0,width-1 do bits[#bits+1]=math.floor(value/2^i)%2 end
    end
    field(8,options.version or 2)
    field(16,options.spec or 62)
    for i=1,16 do field(8, options.zero and 0 or (options.badHash and 99 or i)) end
    for _,n in ipairs(nodes) do
        if n=="none" then field(1,0) else
            field(1,1)
            if n=="grant" then field(1,0) else
                field(1,1); field(1,n.partial and 1 or 0)
                if n.partial then field(6,n.partial) end
                field(1,n.choice~=nil and 1 or 0)
                if n.choice~=nil then field(2,n.choice) end
            end
        end
    end
    local result={}
    local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i=1,#bits,6 do
        local x=0
        for j=0,5 do x=x+(bits[i+j] or 0)*2^j end
        result[#result+1]=alphabet:sub(x+1,x+1)
    end
    return table.concat(result)
end
local function copy(t)
    if type(t)~="table" then return t end
    local x={}; for k,v in pairs(t) do x[k]=copy(v) end; return x
end
local state, flags, calls
local ids={10,20,30,40,50,60}
local types={Single=0,Tiered=1,Selection=2,SubTreeSelection=3}
Enum={TraitNodeType=types,TraitConfigType={Combat=1},TraitConditionType={Granted=2}}
local function node(id,t,entries,max,granted,subtree)
    return {ID=id,type=t,entryIDs=entries,maxRanks=max,ranksPurchased=0,activeRank=granted or 0,
        isVisible=subtree==nil, subTreeID=subtree, conditionIDs=granted and {90} or {},
        nextEntry={entryID=entries[1]}}
end
local function resetFixture()
    calls={reset=0,rank=0,choice=0}
    flags={}
    state={
        [10]=node(10,types.Single,{101},2),
        [20]=node(20,types.Single,{201},1),
        [30]=node(30,types.Selection,{301,302},1),
        [40]=node(40,types.Single,{401},1,1),
        [50]=node(50,types.SubTreeSelection,{501,502},1),
        [60]=node(60,types.Single,{601},1,nil,92),
    }
end
local entries={
    [101]={maxRanks=2}, [201]={maxRanks=1},[301]={maxRanks=1},[302]={maxRanks=1},
    [401]={maxRanks=1},[501]={maxRanks=1,subTreeID=91},[502]={maxRanks=1,subTreeID=92},[601]={maxRanks=1}
}
InCombatLockdown=function() return flags.combat end
PlayerUtil={GetCurrentSpecID=function() return 62 end}
PlayerSpellsFrame={TalentsFrame={
    IsVisible=function() return not flags.hidden end,
    IsInspecting=function() return flags.inspect==true end,
    GetConfigID=function() return flags.otherFrame and 8 or 7 end,
}}
C_ClassTalents={
    CanEditTalents=function() return not flags.noedit end,
    GetStarterBuildActive=function() return flags.starter==true end,
    GetActiveConfigID=function() return 7 end,
    GetTraitTreeForSpec=function() return 123 end,
    CommitConfig=function() error("Unexpected commit") end,
    RequestNewConfig=function() error("Unexpected new config") end,
    ImportLoadout=function() error("Unexpected loadout import") end,
}
C_Traits={
    GetConfigInfo=function() return {ID=7,type=1,treeIDs={123}} end,
    ConfigHasStagedChanges=function() return flags.staged==true end,
    GetTreeHash=function() return {1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16} end,
    GetLoadoutSerializationVersion=function() return 2 end,
    GetTreeNodes=function() return ids end,
    GetNodeInfo=function(c,id) if flags.missingNode==id then return end; return copy(state[id]) end,
    GetEntryInfo=function(c,id)
        if flags.missingEntry==id then return end
        local e=copy(entries[id]); e.conditionIDs={}; return e
    end,
    GetConditionInfo=function(c,id) return {condID=id,type=2,ranksGranted=1,isMet=true} end,
    ResetTree=function()
        calls.reset=calls.reset+1
        flags.staged=true
        if flags.resetFail then return false end
        for id,n in pairs(state) do n.ranksPurchased=0; n.activeRank=id==40 and 1 or 0; n.activeEntry=nil end
        return true
    end,
    CanPurchaseRank=function(c,id,entry)
        if flags.blocked==id then return false end
        if id==10 then return state[20].ranksPurchased==1 end -- later prerequisite
        if id==60 then return state[50].activeEntry and state[50].activeEntry.entryID==502 or false end
        return true
    end,
    PurchaseRank=function(c,id)
        calls.rank=calls.rank+1
        if flags.falseProgress then return true end
        local n=state[id]
        n.ranksPurchased=n.ranksPurchased+1; n.activeRank=n.activeRank+1
        return true
    end,
    SetSelection=function(c,id,entry)
        calls.choice=calls.choice+1
        local n=state[id]
        n.ranksPurchased=1;n.activeRank=1;n.activeEntry={entryID=entry,rank=1}
        return true
    end
}
SlashCmdList={}
local addon={}
assert(loadfile("EasyTalentImport.lua"))("EasyTalentImport",addon)
assert(type(SlashCmdList.EASYTALENTIMPORT)=="function")
local baseline={{partial=1}, {}, {choice=1},"grant",{choice=1},{}}
local good=encode(baseline)
local passed=0
local function run(name,opts,input,expected,mutated,pattern,allow)
    resetFixture()
    if opts then opts(flags,state) end
    local ok,msg=addon.Stage(input or good,allow)
    assert(ok==expected,name..": "..msg)
    assert((calls.reset>0)==mutated,name..": incorrect reset count")
    assert(msg:find(pattern,1,true),name..": "..msg)
    passed=passed+1
end
run("prerequisite, choice, hero, granted, partial rank",nil,nil,true,true,"Build staged")
assert(state[10].ranksPurchased==1 and state[30].activeEntry.entryID==302 and state[60].ranksPurchased==1)
run("combat",function(f) f.combat=true end,nil,false,false,"combat")
run("inspect",function(f) f.inspect=true end,nil,false,false,"inspecting")
run("not editable",function(f) f.noedit=true end,nil,false,false,"edited")
run("frame hidden",function(f) f.hidden=true end,nil,false,false,"Open your own")
run("wrong frame config",function(f) f.otherFrame=true end,nil,false,false,"not showing")
run("pending edits",function(f) f.staged=true end,nil,false,false,"existing staged")
run("starter",function(f) f.starter=true end,nil,false,false,"Starter Build")
run("wrong version",nil,encode(baseline,{version=3}),false,false,"version")
run("wrong spec",nil,encode(baseline,{spec=63}),false,false,"specialization")
run("hash mismatch",nil,encode(baseline,{badHash=true}),false,false,"tree changed")
run("zero hash",nil,encode(baseline,{zero=true}),false,false,"no tree fingerprint")
run("zero hash explicitly permitted",nil,encode(baseline,{zero=true}),true,true,"Build staged",true)
run("opt-in cannot bypass real mismatch",nil,encode(baseline,{badHash=true}),false,false,"tree changed",true)
run("invalid alphabet",nil,good.."!",false,false,"valid talent")
run("truncation",nil,good:sub(1,-2),false,false,"truncated")
run("trailing data",nil,good.."A",false,false,"extra data")
run("missing metadata on unselected node",function(f) f.missingNode=40 end,nil,false,false,"metadata")
run("missing choice metadata",function(f) f.missingEntry=301 end,nil,false,false,"metadata")
local invalid=copy(baseline);invalid[1]={partial=0}
run("zero rank",nil,encode(invalid),false,false,"Invalid talent rank")
invalid=copy(baseline);invalid[1]={partial=2}
run("noncanonical full rank",nil,encode(invalid),false,false,"Invalid talent rank")
invalid=copy(baseline);invalid[3]={choice=3}
run("bad choice index",nil,encode(invalid),false,false,"Missing talent entry")
invalid=copy(baseline);invalid[3]={}
run("choice flag mismatch",nil,encode(invalid),false,false,"choice encoding")
invalid=copy(baseline);invalid[4]="none"
run("missing grant",nil,encode(invalid),false,false,"omits an already granted")
invalid=copy(baseline);invalid[4]="grant";invalid[1]="grant"
run("unexpected grant",nil,encode(invalid),false,false,"No verifiable grant")
invalid=copy(baseline);invalid[5]={choice=0}
run("wrong hero subtree",nil,encode(invalid),false,false,"does not belong")
run("blocked prerequisite",function(f) f.blocked=20 end,nil,false,true,"partial staged changes")
run("reset rejection",function(f) f.resetFail=true end,nil,false,true,"reset did not")
run("API false progress",function(f) f.falseProgress=true end,nil,false,true,"no expected progress")
print("Passed "..passed.." independent regression cases.")

-- Tiered entries must be verified, and successive rank purchases follow nextEntry.
entries[102]={maxRanks=1}
entries[101].maxRanks=1
local priorPurchase=C_Traits.PurchaseRank
C_Traits.PurchaseRank=function(c,id)
    local result=priorPurchase(c,id)
    if id==10 and state[id].type==types.Tiered then state[id].nextEntry={entryID=102} end
    return result
end
local allRanks=copy(baseline); allRanks[1]={}
run("tiered ranks",function(_,s)
    s[10].type=types.Tiered;s[10].entryIDs={101,102}
end,encode(allRanks),true,true,"Build staged")
assert(state[10].ranksPurchased==2)
run("tiered entry missing",function(f,s)
    s[10].type=types.Tiered;s[10].entryIDs={101,102};f.missingEntry=102
end,encode(allRanks),false,false,"entry metadata")

-- Test the actual slash/UI entry, including checkbox resetting on reopen and
-- combat closure. UI mocks provide only methods called by this addon.
local objects={}
local methods={}
local noop=function() end
for _,k in ipairs({"SetSize","SetPoint","SetFrameStrata","SetClampedToScreen","EnableMouse",
    "SetMovable","RegisterForDrag","StartMoving","StopMovingOrSizing","ClearFocus","SetWidth",
    "SetJustifyH","SetAutoFocus","SetMaxLetters","SetFocus","HighlightText","RegisterEvent",
    "SetMultiLine","SetFontObject","SetHeight","SetScrollChild","SetVerticalScroll"}) do
    methods[k]=noop
end
function methods:SetScript(event,fn) self.scripts[event]=fn end
function methods:SetText(text) self.text=text end
function methods:GetText() return self.text end
function methods:GetName() return self.name end
function methods:SetChecked(flag) self.checked=flag end
function methods:GetChecked() return self.checked end
function methods:Show() self.shown=true end
function methods:Hide()
    self.shown=false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
local function newObject(kind,name)
    local obj=setmetatable({kind=kind,name=name,scripts={},shown=false}, {__index=methods})
    objects[#objects+1]=obj
    return obj
end
function methods:CreateFontString() return newObject("font") end
function CreateFrame(kind,name)
    local obj=newObject(kind,name)
    if kind=="Frame" then obj.TitleText=newObject("title") end
    return obj
end
UISpecialFrames={}
UIParent={}
tinsert=table.insert
resetFixture()
SlashCmdList.EASYTALENTIMPORT()
local ui=objects[1]
assert(ui.shown and ui.allow:GetChecked()==false and UISpecialFrames[1]==ui:GetName())
ui.input:SetText(encode(baseline,{zero=true}))
local button = ui.stageButton
assert(button and ui.previewButton and ui.backupButton)
button.scripts.OnClick()
assert(calls.reset==0 and ui.shown and ui.status.text:find("no tree fingerprint",1,true))
ui.allow:SetChecked(true)
button.scripts.OnClick()
assert(calls.reset==0 and ui.shown and ui.status.text:find("Preview",1,true))
ui.previewButton.scripts.OnClick()
assert(calls.reset==0 and ui.output.text:find("ADD",1,true))
-- Changing live state after preview requires a fresh preview.
state[10].ranksPurchased=1;state[10].activeRank=1
button.scripts.OnClick()
assert(calls.reset==0 and ui.shown and ui.status.text:find("Preview",1,true))
ui.previewButton.scripts.OnClick()
assert(calls.reset==0)
button.scripts.OnClick()
assert(calls.reset==1 and not ui.shown)
SlashCmdList.EASYTALENTIMPORT()
assert(ui.shown and ui.allow:GetChecked()==false)
ui.scripts.OnEvent(ui,"PLAYER_REGEN_DISABLED")
assert(not ui.shown)
flags.combat=true
SlashCmdList.EASYTALENTIMPORT()
assert(not ui.shown)
print("Tiered and UI callback regressions passed; "..passed.." staging cases plus UI.")

run("oversize",nil,string.rep("A",16385),false,false,"too long")
run("unknown selected type",function(_,s) s[10].type=99 end,nil,false,false,"Unsupported selected")
run("unchanged build",function(_,s)
    s[10].ranksPurchased=1;s[10].activeRank=1
    s[20].ranksPurchased=1;s[20].activeRank=1
    s[30].ranksPurchased=1;s[30].activeRank=1;s[30].activeEntry={entryID=302}
    s[50].ranksPurchased=1;s[50].activeRank=1;s[50].activeEntry={entryID=502}
    s[60].ranksPurchased=1;s[60].activeRank=1
end,nil,true,false,"already matches")
local oldSelection=C_Traits.SetSelection
C_Traits.SetSelection=function(c,id,entry)
    local result=oldSelection(c,id,entry)
    if flags.heroGrant and id==50 and entry==502 then state[60].activeRank=1 end
    return result
end
local heroGrant=copy(baseline);heroGrant[6]="grant"
run("conditional hero grant",function(f,s)
    f.heroGrant=true;s[60].conditionIDs={90}
end,encode(heroGrant),true,true,"Build staged")
run("grant fails to materialize",function(f,s)
    s[60].conditionIDs={90}
end,encode(heroGrant),false,true,"partial staged changes")
print("Final total: "..passed.." staging cases plus UI callback test.")


-- Preview gives both sides of choice changes and rank changes; no mutating API
-- is called. Unknown spell names are represented by stable node/entry IDs.
resetFixture()
state[10].ranksPurchased=2; state[10].activeRank=2
state[30].ranksPurchased=1; state[30].activeRank=1; state[30].activeEntry={entryID=301}
local ok,message,key=addon.Preview(good,false)
assert(ok and message:find("REMOVE  Node 30 / entry 301",1,true)
    and message:find("ADD       Node 30 / entry 302",1,true)
    and message:find("REMOVE  Node 10 / entry 101 -1",1,true))
assert(type(key)=="string" and calls.reset==0 and calls.rank==0 and calls.choice==0)
assert(not addon.Preview(encode(baseline,{badHash=true}),true))
assert(not addon.Preview(encode(baseline,{zero=true}),false))
assert(calls.reset==0)
flags.inspect=true; assert(not addon.Preview(good,false)); flags.inspect=false
flags.staged=true; assert(not addon.Preview(good,false)); flags.staged=false

-- The copy button selects exactly Blizzard's existing export, never stages.
PlayerSpellsFrame.TalentsFrame.GetLoadoutExportString=function() return good end
local copiedOk,copied=addon.Backup()
assert(copiedOk and copied==good and calls.reset==0)
SlashCmdList.EASYTALENTIMPORT()
ui.input:SetText(good)
ui.previewButton.scripts.OnClick()
ui.backupButton.scripts.OnClick()
assert(ui.output.text==good and ui.reviewed==nil and calls.reset==0)
ui.stageButton.scripts.OnClick()
assert(calls.reset==0)
PlayerSpellsFrame.TalentsFrame.GetLoadoutExportString=function() return encode(baseline,{badHash=true}) end
assert(not addon.Backup())
flags.staged=true; assert(not addon.Backup())
flags.staged=false; flags.combat=true; assert(not addon.Backup())
print("Preview/backup regressions passed, including stale review and explicit stage requirement.")
