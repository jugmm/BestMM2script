if game.GameId ~= 66654135 then return end -- MM2 only
-- MM2 public server hopper v6.0 | reviewed movement evidence
local VALIDATION=type(getgenv)=="function" and getgenv().MM2_HOPPER_VALIDATION==true
local CONFIG = {
    MinPlayers = 4,
    LowPopulationMax = 1, -- hop for low population only when you are alone
    MinFreeSlots = 2, -- preferred; a 1-slot server is used only when a page has nothing roomier
    RankGrace = 25,
    ConfirmedGrace = 5,
    ArrivalGrace = 20, -- seconds after joining before the rank rule may hop (badges load late)
    LowLevel = 12,
    SaverFPS = 30,
    RateCycles = 15, -- finished round cycles used for the /hr and /day estimate
    ResumeSeconds = 900, -- a saved session this recent continues after a hop, rejoin or crash
    LowMin = 6,
    LowPercent = 70,
    MixGrace = 10,
    CheatMin = 1, -- flagged players (not yours) needed to hop
    CheatConfirm = 10, -- seconds a flag must hold before hopping
    CheatSpeed = 60, -- candidate speed; speed alone is diagnostic by default
    DetectorSampleSeconds = 0.25,
    DetectorRayBudget = 800, -- hard raycast budget per observer-second
    DetectorShadow = false, -- true logs movement verdicts without movement-triggered hops
    AllowSpeedOnlyHops = false, -- requires independent calibration before enabling
    MovementSkipSeconds = 1800,
    MixSkipSeconds = 900,
    ReviewNormal = 4, -- seconds of normal movement that clear a flagged player
    Spectate = true, -- show a live view of a flagged player during the review
    AntiIdle = true,
    Pause3D = true, -- stop drawing the 3D world while the dashboard covers it
    Places = { [142823291]=true, [80469437126309]=true },
    MaxPages = 5,
    MaxScansPerEpisode = 4,
    MaxTeleportAttempts = 3,
    RequestSpacing = 15,
    PageTTL = 18,
    ScanCooldown = 20,
    TeleportTimeout = 35,
    VisitedSeconds = 3600,
    Debug = true,
    DryRun = false, -- true observes all hop reasons without starting searches or teleporting
    PersistVisited = true,
    AutoResume = false, -- opt in only after saving this exact file locally
    LocalScriptFile = "MM2_ServerHopper.lua",
    VisitedFile = "MM2_NA_Visited.json",
}

local DetectorHelpers=(function()
--!strict
local Helpers={}
function Helpers.finite(n: any): boolean return type(n)=="number" and n==n and math.abs(n)<math.huge end
function Helpers.parseOwn(body: any): {[number]: boolean}
    local ids: {[number]: boolean}={}
    if type(body)~="string" or #body>262144 then return ids end
    for line in (body.."\n"):gmatch("([^\n]*)\n") do
        local text=line:match("^%s*(%d+)%s*$")
        if text and #text<=16 then
            local id=tonumber(text)
            if id and Helpers.finite(id) and id>0 and id<9007199254740992 and id%1==0 then ids[id]=true end
        end
    end
    return ids
end
function Helpers.validJob(id: any): boolean
    if type(id)~="string" or #id~=36 then return false end
    local parts=string.split(id,"-")
    if #parts~=5 then return false end
    local lengths={8,4,4,4,12}
    for i,part in ipairs(parts) do if #part~=lengths[i] or not string.match(part,"^%x+$") then return false end end
    return true
end
function Helpers.skipRecord(row: any,now: number,universe: number,place: number): boolean
    return type(row)=="table" and row.v==2 and row.universe==universe and row.place==place and Helpers.validJob(row.job)
        and Helpers.finite(row.time) and Helpers.finite(row.expires) and row.time<=now+30 and row.expires>now and row.expires>row.time
        and row.expires-row.time<=86400 and (row.kind=="movement" or row.kind=="mix" or row.kind=="legacy")
end
function Helpers.samePreference(a: any,b: any): boolean
    return type(a)=="table" and type(b)=="table" and a.kind~="movement" and a.kind==b.kind and a.reason==b.reason
end
function Helpers.shadowAll(testMode: any,configDryRun: any,dryRunUntil: any,now: number): boolean
    return testMode==true or configDryRun==true or (type(dryRunUntil)=="number" and now<dryRunUntil)
end
return Helpers

end)()

local MapResolver=(function()
--!strict
-- Shared structural discovery: several event maps use Map instead of Base.
local Resolver={}
function Resolver.resolve(world: any): (any,any,any,number)
    local candidates: {any}={}
    for _,map in ipairs(world:GetChildren()) do
        if map.Name~="Lobby" and (map:IsA("Model") or map:IsA("Folder")) then
            local bin=map:FindFirstChild("CoinContainer")
            local spawns=map:FindFirstChild("Spawns") or map:FindFirstChild("SpawnPoints")
            local geometry=map:FindFirstChild("Base") or map:FindFirstChild("Map")
            if spawns or bin then
                table.insert(candidates,{map=map,geometry=geometry or map,bin=bin})
            end
        end
    end
    if #candidates~=1 then return nil,nil,nil,#candidates end
    local row=candidates[1]
    return row.map,row.geometry,row.bin,1
end
return Resolver

end)()
local CurrencyLedger=(function()
--!strict
-- Cumulative local bag receipts and HUD reconciliation share one round high-water mark.
local Ledger={}
Ledger.__index=Ledger
local kinds={Coin=true,SnowToken=true}
local function amount(n: any): boolean
    return type(n)=="number" and n==n and n>=0 and n<=1000000000 and n%1==0
end
function Ledger.parse(text: any): number?
    if type(text)~="string" or #text>32 then return nil end
    local trimmed=string.match(text :: string,"^%s*(.-)%s*$") or ""
    if string.find(trimmed,",",1,true) then
        local groups=string.split(trimmed,",")
        if #groups[1]<1 or #groups[1]>3 then return nil end
        for i,group in ipairs(groups) do
            if not string.match(group,"^%d+$") or (i>1 and #group~=3) then return nil end
        end
    end
    local cleaned=string.gsub(trimmed,",", "")
    local digits=string.match(cleaned,"^%d+$")
    local n=digits and tonumber(digits)
    return amount(n) and n or nil
end
local function row(): any
    return {value=0,high=0,initialized=false,authoritative=false,armed=false,active=nil,limit=nil,lastHud=nil,source="baseline"}
end
function Ledger.new(stats: any,clock: any): any
    stats.verifiedGains=stats.verifiedGains or {Coin=0,SnowToken=0}
    return setmetatable({stats=stats,clock=clock,rows={Coin=row(),SnowToken=row()},round=0,
        receipts=0,hudGains=0,duplicates=0,rejected=0,disagreements=0,destroyed=false},Ledger)
end
function Ledger._credit(self: any,kind: string,n: number,source: string): number
    local r=self.rows[kind]
    local gain=math.max(0,n-r.high)
    r.high=math.max(r.high,n)
    r.value=n
    r.source=source
    if gain>0 then
        self.stats[kind]=(self.stats[kind] or 0)+gain
        self.stats.verifiedGains[kind]=(self.stats.verifiedGains[kind] or 0)+gain
        if self.stats.cycleGain then self.stats.cycleGain[kind]=(self.stats.cycleGain[kind] or 0)+gain end
    end
    return gain
end
function Ledger.startRound(self: any)
    if self.destroyed then return end
    self.round+=1
    for kind,old in pairs(self.rows :: {[string]: any}) do
        local nextRow=row()
        nextRow.initialized=true
        nextRow.armed=true
        nextRow.lastHud=old.lastHud
        self.rows[kind]=nextRow
    end
end
function Ledger.started(self: any,info: any)
    if self.destroyed or type(info)~="table" then return end
    for kind,r in pairs(self.rows :: {[string]: any}) do
        local config=info[kind]
        r.active=type(config)=="table"
        if r.active and amount(config.CollectionLimit) and config.CollectionLimit>0 then r.limit=config.CollectionLimit end
    end
end
function Ledger.receipt(self: any,kind: any,n: any,limit: any): number
    if self.destroyed or not kinds[kind] or not amount(n) or (amount(limit) and n>limit) then
        self.rejected+=1
        return 0
    end
    local r=self.rows[kind]
    if not r.initialized then r.high=n; r.value=n; r.initialized=true end
    if amount(limit) and limit>0 then r.limit=limit end
    if r.limit and n>r.limit then self.rejected+=1; return 0 end
    r.authoritative=true
    r.armed=false
    r.active=true
    r.lastReceipt=self.clock()
    self.receipts+=1
    if n<=r.high then self.duplicates+=1 end
    -- Lower/out-of-order values never reduce the high-water mark or add a second gain.
    if n<r.value then return 0 end
    return self:_credit(kind,n,"server cumulative")
end
function Ledger.hud(self: any,kind: string,text: any,visible: boolean): number
    if self.destroyed or not kinds[kind] then return 0 end
    local n=Ledger.parse(text)
    if n==nil then self.rejected+=1; return 0 end
    local r=self.rows[kind]
    if not r.initialized then
        r.high=n; r.value=n; r.lastHud=n; r.initialized=true
        return 0
    end
    if r.authoritative then
        if n~=r.value and n~=r.lastHud and self.clock()-(r.lastReceipt or 0)>1 then self.disagreements+=1 end
        r.lastHud=n
        return 0
    end
    if r.armed then
        if n==0 or (r.lastHud~=nil and n<r.lastHud) or r.lastHud==0 then r.armed=false
        else r.lastHud=n; return 0 end
    end
    r.lastHud=n
    if not visible or r.active==false or (r.limit and n>r.limit) then return 0 end
    -- A HUD reset alone is insufficient to declare a new round and replay its gains.
    if n<r.high then return 0 end
    local gain=self:_credit(kind,n,"HUD cumulative")
    self.hudGains+=gain
    return gain
end
function Ledger.current(self: any,kind: string): number?
    local r=self.rows[kind]
    return r and r.initialized and r.value or nil
end
function Ledger.export(self: any): any
    local rows={}
    for kind,r in pairs(self.rows :: {[string]: any}) do rows[kind]=table.clone(r) end
    return {round=self.round,rows=rows}
end
function Ledger.restore(self: any,data: any)
    if type(data)~="table" or type(data.rows)~="table" then return end
    for kind,r in pairs(data.rows :: {[string]: any}) do
        if kinds[kind] and type(r)=="table" and amount(r.high) and amount(r.value) and r.value<=r.high then
            self.rows[kind]=table.clone(r)
        end
    end
    self.round=type(data.round)=="number" and data.round or 0
end
function Ledger.snapshot(self: any): any
    return {round=self.round,rows=self:export().rows,receipts=self.receipts,hudGains=self.hudGains,
        duplicates=self.duplicates,rejected=self.rejected,disagreements=self.disagreements}
end
function Ledger.Destroy(self: any)
    self.destroyed=true
end
Ledger.validAmount=amount
return Ledger

end)()

local PreferenceModel=(function()
--!strict
local P={}
P.schema={
 {key='Theme',tab='Appearance',label='Interface theme',help='Colors for the dashboard and map. Status colors retain their meaning.',choices={'Graphite','Midnight','Ocean','Plum'},default='Graphite'},
 {key='Accent',tab='Appearance',label='Accent color',help='Selection, focus, and the player ring.',choices={'Mint','Sky','Violet','Amber','Rose'},default='Mint'},
 {key='SettingsScale',tab='Appearance',label='Settings text and panel scale',help='The panel also shrinks to fit smaller windows.',min=.85,max=1.25,step=.05,default=1},
 {key='Clock24',tab='Appearance',label='24-hour clock',help='Switch between 24-hour and 12-hour time.',default=true},
 {key='ShowClock',tab='Dashboard',label='Show clock',help='Keep the time visible in the top bar.',default=true},
 {key='ShowSession',tab='Dashboard',label='Show session totals',help='Recorded snow tokens and elapsed session time.',default=true},
 {key='ShowEstimates',tab='Dashboard',label='Show earnings estimates',help='Projected hourly and daily earnings from completed cycles.',default=true},
 {key='ShowBasis',tab='Dashboard',label='Show estimate explanation',help='Keep the sample size and per-round average visible.',default=true},
 {key='ShowPickups',tab='Map',label='Show pickup markers',help='Display uncollected pickups on the floor plan.',default=true},
 {key='ShowOutdoor',tab='Map',label='Show outdoor ground',help='Display the supplemental outdoor layer.',default=true},
 {key='ShowHeading',tab='Map',label='Show player heading',help='Display the direction tick around your avatar.',default=true},
 {key='ShowOffMap',tab='Map',label='Show off-map label',help='Explain when the marker is parked at its last map position.',default=true},
 {key='MarkerEasing',tab='Map',label='Smooth player marker',help='Ease the map marker between observed positions. Character movement is unchanged.',default=true},
 {key='MarkerSmoothness',tab='Map',label='Marker response time',help='Seconds to cover about 63% of the remaining distance. Lower feels faster.',min=.05,max=.6,step=.05,default=.15},
 {key='Notifications',tab='Alerts',label='Movement notifications',help='Show review, cleared, and confirmed notification cards.',default=true},
 {key='ToastSeconds',tab='Alerts',label='Notification duration',help='Seconds for each notification card.',min=3,max=12,step=1,default=5},
 {key='Spectate',tab='Alerts',label='Review camera',help='Show the existing live review view while the dashboard is open.',default=true,config=true},
 {key='Pause3D',tab='Performance',label='Pause covered 3D rendering',help='Pause rendering while the full dashboard covers the game.',default=true,config=true},
 {key='SaverFPS',tab='Performance',label='Saver frame limit',help='Applied through the existing FPS saver. Support depends on the runtime.',min=15,max=120,step=5,default=30,config=true},
 {key='AntiIdle',tab='Performance',label='Idle input handler',help='Enable the existing idle handler when supported.',default=true,config=true},
 {key='Debug',tab='Performance',label='Console diagnostics',help='Show hopper status messages in the console.',default=true,config=true},
 {key='HopPopulation',tab='Hopping',label='Low-population hopping',help='Leave when the player count stays at or below your threshold for ten seconds.',default=true},
 {key='LowPopulationMax',tab='Hopping',label='Low-population threshold',help='Total players, including you. Default 1 means only when alone.',min=1,max=3,step=1,default=1,config=true},
 {key='HopMovement',tab='Hopping',label='Movement-anomaly hopping',help='Allow freshly reviewed movement findings to request a server hop.',default=true},
 {key='HopRank',tab='Hopping',label='Rank-preference hopping',help='Enable the existing Elite / prestige preference.',default=true},
 {key='HopMix',tab='Hopping',label='Lobby-mix hopping',help='Enable the existing low-level lobby preference.',default=true},
 {key='MinFreeSlots',tab='Hopping',label='Preferred destination free slots',help='The original one-slot fallback is retained.',min=1,max=4,step=1,default=2,config=true},
 {key='DetectorShadow',tab='Hopping',label='Observe movement without hopping',help='Movement findings stay visible. Other enabled hop reasons remain active.',default=false,config=true},
 {key='DryRun',tab='Hopping',label='Observe all hop reasons',help='Suppress server searches and teleports for every hop reason.',default=false,config=true},
}
local index={}
for _,row in ipairs(P.schema) do index[row.key]=row end
function P.defaults(): any local out={} for _,r in ipairs(P.schema)do out[r.key]=r.default end return out end
function P.validate(key: string,value: any): (boolean,any)
 local r=index[key];if not r then return false,'Unknown setting' end
 if r.choices then for _,v in ipairs(r.choices)do if value==v then return true,value end end;return false,'Choose a listed value' end
 if r.min then
  if type(value)~='number' or value~=value or math.abs(value)==math.huge or value<r.min or value>r.max then return false,'Outside allowed range' end
  return true,math.clamp(math.floor((value-r.min)/r.step+.5)*r.step+r.min,r.min,r.max)
 end
 if type(value)~='boolean' then return false,'Expected on or off' end
 return true,value
end
function P.clean(raw: any): any
 local out=P.defaults();if type(raw)~='table'then return out end
 for k,v in pairs(raw)do local ok,n=P.validate(k,v);if ok then out[k]=n end end
 return out
end
function P.new(host: any): any
 local self:any={values=P.defaults(),profiles={},status='Preferences are local to this account.',host=host,dead=false}
 function self:apply(raw: any)
  self.values=P.clean(raw)
  for _,r in ipairs(P.schema)do if r.config then host.config[r.key]=self.values[r.key] end end
  if host.changed then host.changed(self.values) end
 end
 function self:save()
  if host.validation then return false,'Storage disabled in validation' end
  local ok,err=host.write({v=1,values=self.values,profiles=self.profiles})
  self.status=ok and 'Saved locally.' or 'Could not save: '..tostring(err)
  return ok,self.status
 end
 function self:set(key: string,value: any)
  local ok,n=P.validate(key,value);if not ok then return false,n end
  local nextValues=table.clone(self.values);nextValues[key]=n;self:apply(nextValues);return self:save()
 end
 function self:saveProfile(name: string)
  if name~='Personal'and name~='Streaming'and name~='Low power'then return false,'Unknown profile slot' end
  self.profiles[name]=table.clone(self.values);return self:save()
 end
 function self:loadProfile(name: string)
  if not self.profiles[name]then return false,'This profile slot is empty' end
  self:apply(self.profiles[name]);return self:save()
 end
 function self:reset()self:apply(P.defaults());return self:save()end
 function self:import(raw: any)
  if type(raw)~='table'or raw.v~=1 or type(raw.values)~='table'then return false,'Expected a version 1 preferences document' end
  self:apply(raw.values);return self:save()
 end
 function self:export()return {v=1,values=table.clone(self.values)}end
 local ok,data=host.read()
 if ok and type(data)=='table'and data.v==1 then
  if type(data.profiles)=='table'then for _,name in ipairs({'Personal','Streaming','Low power'})do if type(data.profiles[name])=='table'then self.profiles[name]=P.clean(data.profiles[name])end end end
  self:apply(data.values)
 else self:apply(self.values) end
 return self
end
return P

end)()
local NAMES = {} -- Optional personal blocklist.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
print("[MM2] Starting v5.2")
local deadlineReady=os.clock()+30
while (not game:IsLoaded() or not Players.LocalPlayer or game.JobId=="") and os.clock()<deadlineReady do task.wait(0.25) end
local me = Players.LocalPlayer
if not game:IsLoaded() or not me or not CONFIG.Places[game.PlaceId] or game.JobId == "" then
    warn("[MM2] Not in a live MM2 server; stopping.")
    return
end

local requestFn = request or http_request or (syn and syn.request) or (http and http.request)
if type(requestFn) ~= "function" then
    warn("[MM2] HTTP request support is unavailable; no teleport attempted.")
    return
end
local env = type(getgenv) == "function" and getgenv() or _G
local key = VALIDATION and "MM2_HOPPER_V5_VALIDATION" or "MM2_NA_HOPPER_V2"
if env[key] and type(env[key].Stop) == "function" then
    env[key].Stop() -- release owned resources before a deliberate rerun
end

local running = true
local arrivedAt = os.clock()
local connections = {}
local busy, pending, suspended = false, nil, false
local blockedNames, blockedIds = {}, {}
local visited = {}
local scanCursor, queued = nil, false
local rng = Random.new()
local state = { Status = "Starting",Version="6.0" }
env[key] = state
for _, name in ipairs(NAMES) do blockedNames[name:lower()] = true end

local function log(message)
    if CONFIG.Debug then warn("[MM2 "..me.Name.."] " .. tostring(message)) end
end
local function status(value)
    state.Status = value
    log(value)
end
local gui,renderPanel
local detector
state.ValidationMode=VALIDATION
state.DetectorShadow=CONFIG.DetectorShadow
-- 3D rendering is paused only while the full-screen dashboard hides the world.
local rendering3D=true
local function set3D(on)
    local hub=env.MM2_MONITOR_HUB
    if hub and hub.Context.values.No3D then on=false end
    if VALIDATION then return end
    if rendering3D==on then return end
    local ok=pcall(function() game:GetService("RunService"):Set3dRenderingEnabled(on) end)
    if ok then rendering3D=on end
    if state then state.Paused3D=not rendering3D end
end
local preferencePath="MM2Monitor_Settings_"..me.UserId..".json"
local preferences=PreferenceModel.new({config=CONFIG,validation=VALIDATION,
 read=function()
  if type(readfile)~="function" then return false end
  local ok,body=pcall(readfile,preferencePath)
  if not ok or type(body)~="string" or #body>131072 then return false end
  return pcall(HttpService.JSONDecode,HttpService,body)
 end,
 write=function(data)
  if type(writefile)~="function"then return false,"File storage is unavailable; changes still apply for this run."end
  return pcall(writefile,preferencePath,HttpService:JSONEncode(data))
 end})
local idleStatus=CONFIG.AntiIdle and "armed" or "off"
-- Session estimates are based on increases in the local round HUD only.
-- A new client can resume its own session after a short reconnect.
local rateFile="MM2_Session_"..tostring(me.UserId)..".json"
local stats={start=os.time(),Coin=0,SnowToken=0,saver=true,cycles={},accountingVersion=2,verifiedSince=os.time()}
local lastSave,dirty=0,false
local function loadSession()
    if type(readfile)~="function" then return end
    local ok,data=pcall(function() return HttpService:JSONDecode(readfile(rateFile)) end)
    if not ok or type(data)~="table" then return end
    if type(data.saver)=="boolean" then stats.saver=data.saver end
    if not DetectorHelpers.finite(data.saved) or not DetectorHelpers.finite(data.start) then return end
    local age=os.time()-data.saved
    if age<0 or age>CONFIG.ResumeSeconds or data.start<0 or data.start>data.saved then return end
    stats.start=data.start
    stats.Coin=CurrencyLedger.validAmount(data.Coin) and data.Coin or 0
    stats.SnowToken=CurrencyLedger.validAmount(data.SnowToken) and data.SnowToken or 0
    stats.originalCap=DetectorHelpers.finite(data.originalCap) and math.max(0,data.originalCap) or nil
    stats.accountingVersion=2
    stats.verifiedSince=DetectorHelpers.finite(data.verifiedSince) and data.verifiedSince or os.time()
    stats.legacyBaseline=type(data.legacyBaseline)=="table" and data.legacyBaseline or
        (data.accountingVersion~=2 and {Coin=stats.Coin,SnowToken=stats.SnowToken} or nil)
    local verified=type(data.verifiedGains)=="table" and data.verifiedGains or {}
    stats.verifiedGains={Coin=CurrencyLedger.validAmount(verified.Coin) and verified.Coin or 0,
        SnowToken=CurrencyLedger.validAmount(verified.SnowToken) and verified.SnowToken or 0}
    if type(data.cycles)=="table" then
        local list={}
        for _,c in ipairs(data.cycles) do
            if type(c)=="table" and DetectorHelpers.finite(c.d) and c.d>0 and c.d<=86400
                and CurrencyLedger.validAmount(c.Coin) and CurrencyLedger.validAmount(c.SnowToken) then
                list[#list+1]={d=c.d,Coin=c.Coin,SnowToken=c.SnowToken}
                if #list>40 then table.remove(list,1) end
            end
        end
        stats.cycles=list
    end
    if DetectorHelpers.finite(data.cycleStart) and data.cycleStart>0 and data.cycleStart<=os.time() then
        stats.cycleStart=data.cycleStart
        local g=type(data.cycleGain)=="table" and data.cycleGain or {}
        stats.cycleGain={Coin=CurrencyLedger.validAmount(g.Coin) and g.Coin or 0,
            SnowToken=CurrencyLedger.validAmount(g.SnowToken) and g.SnowToken or 0}
    end
    if data.accountingVersion~=2 then
        -- Keep the old totals as a labeled baseline, but rebuild rate estimates from new complete cycles.
        stats.legacyRateCycles=stats.cycles
        stats.cycles={}
        stats.cycleStart=nil
        stats.cycleGain=nil
    end
end

local function saveSession()
    if VALIDATION then return end
    if type(writefile)~="function" then return end
    stats.saved=os.time()
    lastSave=stats.saved
    dirty=false
    local ok=pcall(function() writefile(rateFile,HttpService:JSONEncode(stats)) end)
    if not ok then state.SaveFailed=true; dirty=true else state.SaveFailed=false end
end
loadSession()
state.Session=stats
local function currentCap()
    if type(getfpscap)~="function" or type(setfpscap)~="function" then return end
    local ok,value=pcall(getfpscap)
    if ok and type(value)=="number" and value>=0 then return value end
end
local appliedCap
local function setSaver(on)
    local hub=env.MM2_MONITOR_HUB
    if hub and hub.Set then hub.Set("BackgroundSaver",on);return end
    if VALIDATION then return end
    local cap=currentCap()
    if not cap then state.Cap=nil; return end
    local target=cap
    if on then
        if cap~=CONFIG.SaverFPS or not stats.originalCap then stats.originalCap=cap end
        if cap==0 or cap>CONFIG.SaverFPS then target=CONFIG.SaverFPS end
    elseif stats.originalCap and cap==appliedCap then
        target=stats.originalCap
    end
    if target~=cap and not pcall(setfpscap,target) then state.Cap=nil; return end
    stats.saver=on
    state.Cap=currentCap() or target
    appliedCap=on and state.Cap or nil
    if not on then stats.originalCap=nil end
    dirty=true
end
setSaver(false) -- v6 hub owns the FPS cap

local function descend(root,...)
    for i=1,select("#",...) do
        local name=select(i,...)
        root=root and root:FindFirstChild(name)
    end
    return root
end
-- Embedded in the application scope by build.py; owns only counter observations.
local ledger=CurrencyLedger.new(stats,os.clock)
local bags={}
local roundMap,roundBin
local trackedOnce=false
local lastRoundEvent=-math.huge
local counterConnections={}
local gameplay=descend(game:GetService("ReplicatedStorage"),"Remotes","Gameplay")
local function counterSnapshot()
    state.CoinCounters=ledger:snapshot()
    state.CounterSource=ledger.receipts>0 and "server cumulative" or "HUD baseline/fallback"
end
local function reflectBag(kind)
    local rec=bags[kind]
    if rec then rec.last=ledger:current(kind) end
end
local function countBag(kind,bag,label)
    if ledger:hud(kind,label.Text,bag.Visible)>0 then dirty=true end
    reflectBag(kind)
    counterSnapshot()
end
local function bindBags()
    local container=descend(me,"PlayerGui","MainGUI","Game","CoinBags","Container")
    local found=0
    for _,kind in ipairs({"Coin","SnowToken"}) do
        local bag=descend(container,kind)
        local label=descend(bag,"CurrencyFrame","Icon","Coins")
        local previous=bags[kind]
        if previous and previous.label~=label then
            previous.connection:Disconnect()
            bags[kind]=nil
        end
        if label then
            found+=1
            if not bags[kind] then
                local rec={label=label}
                bags[kind]=rec
                rec.connection=label:GetPropertyChangedSignal("Text"):Connect(function()
                    if running and bags[kind]==rec then countBag(kind,bag,label) end
                end)
            end
            countBag(kind,bag,label)
        end
    end
    state.BagsReady=found>0
end
local function startCounterRound()
    if os.clock()-lastRoundEvent<2 then return end
    lastRoundEvent=os.clock()
    local now=os.time()
    if stats.cycleStart and now>stats.cycleStart then
        local gain=stats.cycleGain or {}
        table.insert(stats.cycles,{d=now-stats.cycleStart,Coin=gain.Coin or 0,SnowToken=gain.SnowToken or 0})
        while #stats.cycles>40 do table.remove(stats.cycles,1) end
        state.LastCycle=stats.cycles[#stats.cycles]
    end
    stats.cycleStart=now
    stats.cycleGain={Coin=0,SnowToken=0}
    ledger:startRound()
    dirty=true
    counterSnapshot()
end
local function counterOn(name,callback)
    local remote=gameplay and gameplay:FindFirstChild(name)
    if remote and remote:IsA("RemoteEvent") then
        counterConnections[#counterConnections+1]=remote.OnClientEvent:Connect(function(...)
            if running then
                local ok,err=pcall(callback,...)
                if not ok then state.CounterError=tostring(err) end
            end
        end)
        return true
    end
    return false
end
local hasRoundSignal=counterOn("RoundStart",startCounterRound)
counterOn("CoinsStarted",function(info)
    ledger:started(info)
    counterSnapshot()
end)
counterOn("CoinCollected",function(kind,cumulative,limit)
    if ledger:receipt(kind,cumulative,limit)>0 then dirty=true end
    if kind=="Coin" or kind=="SnowToken" then reflectBag(kind) end
    counterSnapshot()
end)
local initialMap,_,initialBin=MapResolver.resolve(workspace)
local handoff=not VALIDATION and env.MM2_CURRENCY_HANDOFF
if handoff and handoff.job==game.JobId and handoff.map==initialMap and handoff.bin==initialBin
    and os.clock()-handoff.time<10 then ledger:restore(handoff.snapshot) end
if not VALIDATION then env.MM2_CURRENCY_HANDOFF=nil end
-- Subscribe first, then read the live HUD: both feed the same high-water mark.
pcall(bindBags)
counterSnapshot()
state.GetCoinSnapshot=function() return ledger:snapshot() end
local function trackRound()
    local map,_,bin=MapResolver.resolve(workspace)
    state.InRound=map~=nil
    if not trackedOnce then
        trackedOnce=true
        roundMap,roundBin=map,bin
        return
    end
    -- Real round events handle map reuse. Structural changes are a fallback for missed starts.
    if not hasRoundSignal and map and map~=roundMap and os.clock()-lastRoundEvent>20 then startCounterRound() end
    roundMap,roundBin=map,bin
end
local function earnings()
    local list=stats.cycles
    local first=math.max(1,#list-CONFIG.RateCycles+1)
    local n,secs,coin,snow=0,0,0,0
    for i=first,#list do
        local c=list[i]
        n+=1; secs+=c.d; coin+=c.Coin; snow+=c.SnowToken
    end
    if n==0 or secs<60 then return nil end
    return {rounds=n,seconds=secs,perRound=snow/n,roundsPerHour=n*3600/secs,
        Coin=coin*3600/secs,SnowToken=snow*3600/secs}
end
local function stopSession()
    -- Reconcile the latest display before detaching; authoritative receipts retain priority.
    pcall(bindBags)
    for _,rec in pairs(bags) do rec.connection:Disconnect() end
    for _,connection in ipairs(counterConnections) do connection:Disconnect() end
    if not VALIDATION then
        local map,_,bin=MapResolver.resolve(workspace)
        env.MM2_CURRENCY_HANDOFF={job=game.JobId,map=map,bin=bin,time=os.clock(),snapshot=ledger:export()}
    end
    ledger:Destroy()
    if appliedCap and currentCap()==appliedCap and stats.originalCap then pcall(setfpscap,stats.originalCap) end
    saveSession()
end

task.spawn(function()
    while running do
        local ok=pcall(bindBags)
        if not ok then state.BagsReady=false end
        pcall(trackRound)
        local elapsed=os.time()-lastSave
        if elapsed>=15 or (elapsed>=1 and dirty) then saveSession() end
        task.wait(1)
    end
end)

local function stop()
    set3D(true)
    if gui then gui:Destroy() end
    running = false
    if detector then detector:Destroy() end
    stopSession()
    for _, connection in ipairs(connections) do connection:Disconnect() end
    state.Status = "Stopped"
    if env[key] == state then env[key] = nil end
    -- An already-issued Roblox teleport cannot be canceled here.
end
state.Stop = stop

local function readVisited()
    if not CONFIG.PersistVisited or type(readfile) ~= "function" then return end
    local ok, result = pcall(function() return HttpService:JSONDecode(readfile(CONFIG.VisitedFile)) end)
    if ok and type(result) == "table" then
        for id, stamp in pairs(result) do
            if type(id)=="string" and type(stamp)=="number" and stamp <= os.time()
                and os.time()-stamp < CONFIG.VisitedSeconds then visited[id] = stamp end
        end
    end
end
local function markVisited(id)
    if VALIDATION then return end
    visited[id] = os.time()
    for serverId, stamp in pairs(visited) do
        if os.time()-stamp >= CONFIG.VisitedSeconds then visited[serverId] = nil end
    end
    if CONFIG.PersistVisited and type(writefile)=="function" then
        local ok = pcall(function() writefile(CONFIG.VisitedFile, HttpService:JSONEncode(visited)) end)
        if not ok then log("Visited file unavailable; using memory cache.") end
    end
end
local function isVisited(id)
    return visited[id] ~= nil and os.time()-visited[id] < CONFIG.VisitedSeconds
end
readVisited()
markVisited(game.JobId)

-- Versioned, append-only, reasoned skip history. Legacy file remains untouched.
local skipPath="MM2_Skipped_"..game.PlaceId..".txt"
local skipV2="MM2_Skipped_v2_"..game.PlaceId..".jsonl"
local skipped,skipSeen={},{}
local function refreshSkipped()
    local now=os.time()
    for id,expiry in pairs(skipped) do if expiry<=now then skipped[id]=nil end end
    if type(readfile)~="function" then return end
    local ok,body=pcall(readfile,skipV2)
    if ok and type(body)=="string" and #body<=1048576 then
        for line in body:gmatch("[^\r\n]+") do
            local valid,row=pcall(HttpService.JSONDecode,HttpService,line)
            if valid and type(row)=="table" and row.kind=="legacy" and row.universe==game.GameId and row.place==game.PlaceId and DetectorHelpers.validJob(row.job) then skipSeen[row.job]=true end
            if valid and DetectorHelpers.skipRecord(row,now,game.GameId,game.PlaceId) then skipped[row.job]=math.max(skipped[row.job] or 0,row.expires) end
        end
    end
    local read,legacy=pcall(readfile,skipPath)
    if read and type(legacy)=="string" and #legacy<=1048576 then
        for line in legacy:gmatch("[^\r\n]+") do
            local id=line:match("^%s*([%x%-]+)%s*$")
            if DetectorHelpers.validJob(id) and not skipSeen[id] then
                skipSeen[id]=true skipped[id]=now+CONFIG.VisitedSeconds
                if not VALIDATION and type(appendfile)=="function" then
                    pcall(appendfile,skipV2,HttpService:JSONEncode({v=2,universe=game.GameId,place=game.PlaceId,job=id,time=now,expires=now+CONFIG.VisitedSeconds,kind="legacy"}).."\n")
                end
            end
        end
    end
end
local function skipCurrent(decision)
    if VALIDATION or DetectorHelpers.shadowAll(false,CONFIG.DryRun,state.DryRunUntil,os.clock()) then return end
    if not decision or (decision.kind~="movement" and decision.kind~="mix") then return end
    local now=os.time()
    local ttl=decision.kind=="movement" and CONFIG.MovementSkipSeconds or CONFIG.MixSkipSeconds
    skipped[game.JobId]=now+ttl
    if type(appendfile)~="function" then log("Skip saved in memory; append-only storage unavailable") return end
    if type(readfile)=="function" then local ok,data=pcall(readfile,skipV2) if ok and type(data)=="string" and #data>1048576 then state.SkipStorageFull=true return end end
    local row={v=2,universe=game.GameId,place=game.PlaceId,job=game.JobId,time=now,expires=now+ttl,kind=decision.kind}
    local ok=pcall(appendfile,skipV2,HttpService:JSONEncode(row).."\n")
    if not ok then state.SkipStorageError=true end
end
refreshSkipped()

local lowSince
local function avatarLoaded(p)
    local c=p.Character
    return c and c.Parent and c:FindFirstChild("Head") and c:FindFirstChildOfClass("Humanoid")
        and (c:FindFirstChildOfClass("Accessory") or c:FindFirstChildOfClass("Shirt")
        or c:FindFirstChildOfClass("Pants") or c:FindFirstChildOfClass("ShirtGraphic"))
end
-- Explicit account exemptions: validated numeric lines, never arbitrary digit substrings.
local ownPath="MM2_Own_Accounts.txt"
local ownIds={[me.UserId]=true}
local function refreshOwn()
    local nextIds={[me.UserId]=true}
    if type(readfile)=="function" then
        local ok,body=pcall(readfile,ownPath)
        if ok and type(body)=="string" then for id in pairs(DetectorHelpers.parseOwn(body)) do nextIds[id]=true end
        elseif not ok then for id in pairs(ownIds) do nextIds[id]=true end end
    end
    ownIds=nextIds
end
refreshOwn()
-- Preserve cross-client registration even though this client's own ID is always exempt.
if not VALIDATION and type(appendfile)=="function" then
    local present=false
    if type(readfile)=="function" then local ok,body=pcall(readfile,ownPath) if ok then present=DetectorHelpers.parseOwn(body)[me.UserId]==true end end
    if not present then pcall(appendfile,ownPath,me.UserId.."\n") end
end
local cheatHandler
local sentEvents,eventKeys={},{}
local function cheatEvent(kind,player,flagName,episode)
    if not running or not player then return end
    local id=kind..":"..player.UserId..":"..tostring(flagName)..":"..tostring(episode or "preview")
    if sentEvents[id] then return end
    sentEvents[id]=true eventKeys[#eventKeys+1]=id
    if #eventKeys>100 then sentEvents[table.remove(eventKeys,1)]=nil end
    if cheatHandler then task.spawn(function() if running then cheatHandler(kind,player,flagName) end end) end
end
do
    local Core=(function()
--!strict
-- Pure observation reducer. No Roblox services, mutation of characters, HTTP or filesystem.
local Core = {}
Core.__index = Core
export type Point = {x: number, y: number, z: number}
export type Geometry = {quality: string, supported: boolean?, underVotes: number?, topVotes: number?, hoverVotes: number?, revision: number?}
export type Observation = {id: number, character: number, position: Point?, participating: boolean?, geometry: Geometry?, wall: any?, context: string?, allowedSpeed: number?}
export type Frame = {sequence: number, epoch: string, valid: boolean, subjects: {Observation}, commonDiscontinuity: boolean?}
local defaults = table.freeze({Revision=2, Warmup=4, MaxGap=1, MaxCredit=0.35, FreshSeconds=1.25,
    UnderDwell=6, HoverDwell=8, SpeedDwell=4, ReviewSeconds=10, NormalSeconds=4, UnknownExpiry=8,
    SpeedLimit=60, SpeedOnlyHop=false, MinTravel=3, VerticalTolerance=8, SnapDistance=18, SnapSpeed=60,
    SnapWindow=20, SnapCount=4, HistoryLimit=100, TrackLimit=64, IdleExpiry=60,
    WallWindow=25, WallMinEvents=3, WallMaxAge=5, WallEventGap=0.75,
    TripWindow=25, TripCount=4, TripMaxExcursion=1.5, TripHomeRadius=8, TripBackRadius=6, TripDestinations=3, TripDestGap=10, TripDwell=3})
local function finite(n: any): boolean
    return type(n)=="number" and n==n and math.abs(n)<math.huge
end
local function validPoint(p: any): boolean
    return type(p)=="table" and finite(p.x) and finite(p.y) and finite(p.z)
end
local function family(): any
    return {support=0, normal=0, lastSupport=-math.huge}
end
function Core.new(overrides: any?): any
    local p: {[string]: any}={}
    for k,v in pairs(defaults :: any) do p[tostring(k)]=v end
    for k,v in pairs((overrides or {}) :: {[string]: any}) do
        assert(p[k]~=nil,"Unknown detector policy: "..tostring(k))
        if type(p[k])=="number" then assert(type(v)=="number" and finite(v) and v>0,"Invalid detector policy: "..k)
        else assert(type(v)==type(p[k]),"Invalid detector policy type: "..k) end
        p[k]=v
    end
    return setmetatable({policy=p, tracks={}, exempt={}, history={}, epoch="", sequence=-1, now=0,
        serial=0, events={}, destroyed=false, lastFrame=-math.huge, contextValid=false, work=0},Core)
end
function Core._event(self: any,t: any,kind: string,reason: string,now: number)
    self.serial+=1
    local e={id=self.serial,userId=t.id,character=t.character,epoch=self.epoch,policy=self.policy.Revision,
        episode=t.episode,kind=kind,reason=reason,time=now}
    table.insert(self.history,e)
    if #self.history>self.policy.HistoryLimit then table.remove(self.history,1) end
    table.insert(self.events,e)
    t.evidenceId=e.id
end
function Core._state(self: any,t: any,status: string,reason: string,now: number)
    if t.state==status and t.reason==reason then return end
    t.state=status
    t.reason=reason
    self:_event(t,string.lower(status),reason,now)
end
function Core.reset(self: any,epoch: string,now: number)
    if self.destroyed then return end
    for _,t in pairs(self.tracks) do self:_event(t,"invalidated","round/map context changed",now) end
    self.tracks={}
    self.epoch=epoch
    self.contextValid=false
end
function Core.setExempt(self: any,id: number,value: boolean)
    assert(finite(id) and id>0 and id%1==0,"Invalid UserId")
    self.exempt[id]=value or nil
    local t=self.tracks[id]
    if value and t then self:_event(t,"exempt","explicit account exemption",self.now) self.tracks[id]=nil end
end
function Core._new(self: any,o: Observation,now: number): any
    local old=self.tracks[o.id]
    if old then self:_event(old,"invalidated","character changed",now) end
    local t={id=o.id,character=o.character,born=now,last=now,lastSeen=now,lastSupport=-math.huge,
        position=o.position,state="Warmup",reason="character warmup",episode=(old and old.episode or 0)+1,
        under=family(),hover=family(),speed=family(),tele=family(),review=0,normal=0,unknown=0,
        snaps={},snapLog={},samples={},walls={},lastWallSerial=0,lastWall=-math.huge,
        qualified=false,activeFamily=nil,evidenceId=0,supportedTravelUntil=-math.huge}
    self.tracks[o.id]=t
    self:_event(t,"warmup","new character context",now)
    return t
end
function Core._unknown(self: any,t: any,now: number,elapsed: number,reason: string)
    t.unknown+=math.max(0,elapsed)
    t.qualified=false
    t.normal=0
    if t.unknown>=self.policy.UnknownExpiry then
        t.review=0 t.activeFamily=nil t.under=family() t.hover=family() t.speed=family() t.tele=family()
        t.walls={}
        self:_state(t,"Expired",reason,now)
    else
        self:_state(t,"Unknown",reason,now)
    end
end
local function updateFamily(f: any,cue: boolean?,credit: number,now: number)
    if cue==true then f.support+=credit f.normal=0 f.lastSupport=now
    elseif cue==false then f.normal+=credit f.support=math.max(0,f.support-credit*0.5) end
end
-- Out-and-back relocations: a jump of SnapDistance or more away from a spot, then straight back to that spot within
-- TripMaxExcursion seconds. True needs TripCount such trips in TripWindow around one home (TripHomeRadius), reaching
-- at least TripDestinations places TripDestGap apart. One spot, few trips or a drifting home stays nil, so rubber-banding,
-- a single teleporter or a lag spike can never qualify on their own.
function Core._trips(self: any,t: any): boolean?
    local log=t.snapLog
    if #log==0 then return false end
    local p=self.policy
    local function gap(a: Point,b: Point): number
        local dx,dy,dz=a.x-b.x,a.y-b.y,a.z-b.z
        return math.sqrt(dx*dx+dy*dy+dz*dz)
    end
    local trips: {any}={}
    local i=1
    while i<#log do
        local a,b=log[i],log[i+1]
        if b.time-a.time<=p.TripMaxExcursion and gap(a.to,b.from)<=p.TripBackRadius and gap(a.from,b.to)<=p.TripBackRadius then
            table.insert(trips,{home=a.from,dest=a.to})
            i+=2
        else
            i+=1
        end
    end
    if #trips<p.TripCount then return nil end
    local ref=trips[#trips].home
    local count=0
    local dests: {any}={}
    for _,trip in ipairs(trips) do
        if gap(trip.home,ref)<=p.TripHomeRadius then
            count+=1
            local fresh=true
            for _,d in ipairs(dests) do
                if gap(d,trip.dest)<p.TripDestGap then fresh=false break end
            end
            if fresh then table.insert(dests,trip.dest) end
        end
    end
    if count>=p.TripCount and #dests>=p.TripDestinations then return true end
    return nil
end
function Core.update(self: any,now: number,frame: Frame): boolean
    if self.destroyed or not finite(now) or now<self.now or not finite(frame.sequence) or frame.sequence<=self.sequence then return false end
    local elapsed=self.lastFrame>-math.huge and now-self.lastFrame or 0
    self.now=now self.sequence=frame.sequence self.lastFrame=now self.events={}
    if frame.epoch~=self.epoch then self:reset(frame.epoch,now) end
    self.contextValid=frame.valid==true
    local seen={}
    for _,o in ipairs(frame.subjects) do
        self.work+=1
        if not finite(o.id) or o.id<=0 or o.id%1~=0 or self.exempt[o.id] then continue end
        if seen[o.id] then continue end
        seen[o.id]=true
        local t=self.tracks[o.id]
        if not t or t.character~=o.character then t=self:_new(o,now) end
        t.lastSeen=now
        local dt=now-t.last
        if o.participating==false then
            t.qualified=false t.review=0 t.activeFamily=nil
            t.under=family() t.hover=family() t.speed=family() t.tele=family() t.snapLog={} t.snaps={} t.inactive=true
            t.walls={}
            self:_state(t,"Invalidated","not a living round participant",now)
            t.last=now t.position=o.position
            continue
        end
        if o.participating==true and t.inactive then
            t=self:_new(o,now)
            dt=0
        end
        if not self.contextValid or o.participating~=true or not validPoint(o.position) or frame.commonDiscontinuity then
            self:_unknown(t,now,math.max(dt,elapsed),not self.contextValid and "round/map unobservable" or frame.commonDiscontinuity and "common observer discontinuity" or "participation/pose unavailable")
            t.last=now t.position=validPoint(o.position) and o.position or nil
            continue
        end
        if dt<=0 then continue end
        if not t.position or dt>self.policy.MaxGap then
            self:_unknown(t,now,dt,"sample continuity gap")
            t.position=o.position t.last=now
            continue
        end
        local pos=o.position :: Point
        local prev=t.position
        local dx,dy,dz=pos.x-t.position.x,pos.y-t.position.y,pos.z-t.position.z
        local horizontal=math.sqrt(dx*dx+dz*dz)
        local speed=horizontal/dt
        local vy=dy/dt
        t.last=now t.position=table.clone(pos)
        local credit=math.min(dt,self.policy.MaxCredit)
        table.insert(t.samples,{time=now,speed=speed,vy=vy})
        if #t.samples>24 then table.remove(t.samples,1) end
        if now-t.born<self.policy.Warmup then
            self:_state(t,"Warmup","character warmup",now)
            continue
        end
        local g=o.geometry
        local geometryKnown=g~=nil and g.quality=="verified-local"
        local special=o.context~=nil and o.context~="ordinary" and o.context~="airborne"
        if special then
            self:_unknown(t,now,dt,"mechanic context: "..tostring(o.context))
            continue
        end
        -- Retain relocation history even when the current sample is suppressed as an impulse.
        if horizontal>=self.policy.SnapDistance and speed>self.policy.SnapSpeed then
            table.insert(t.snaps,now)
            table.insert(t.snapLog,{time=now,from=prev,to=table.clone(pos)})
            if #t.snapLog>32 then table.remove(t.snapLog,1) end
        end
        while t.snaps[1] and now-t.snaps[1]>self.policy.SnapWindow do table.remove(t.snaps,1) end
        while t.snapLog[1] and now-t.snapLog[1].time>self.policy.TripWindow do table.remove(t.snapLog,1) end
        -- Repeated out-and-back relocations around one fixed spot are a different thing from a single impulse.
        local tele=self:_trips(t)
        -- A single impact/ballistic discontinuity does not prove intentional speed abuse.
        if math.abs(vy)>30 and speed>100 and tele~=true then t.impulseUntil=now+3 end
        if t.impulseUntil and now<t.impulseUntil and tele~=true then
            self:_unknown(t,now,dt,"collision/ballistic discontinuity")
            continue
        end
        local wall=o.wall
        if wall and wall.quality=="verified-crossing" and finite(wall.serial) and finite(wall.key)
            and wall.serial>t.lastWallSerial and now-t.lastWall>=self.policy.WallEventGap then
            t.lastWallSerial=wall.serial
            t.lastWall=now
            table.insert(t.walls,{time=now,key=wall.key})
            if #t.walls>32 then table.remove(t.walls,1) end
            self:_event(t,"wall-crossing","reciprocal static barrier crossing",now)
        end
        while t.walls[1] and now-t.walls[1].time>self.policy.WallWindow do table.remove(t.walls,1) end
        local wallKnown=wall and (wall.quality=="verified-crossing" or wall.quality=="verified-clear")
        local wallReady=wallKnown and #t.walls>=self.policy.WallMinEvents and now-t.lastWall<=self.policy.WallMaxAge
        local under: boolean?=nil
        local hover: boolean?=nil
        local grounded=false
        if geometryKnown and g then
            grounded=g.supported==true
            under=g.supported==false and (g.underVotes or 0)>=3 and (g.topVotes or 0)>=3 and math.abs(vy)<self.policy.VerticalTolerance
            hover=g.supported==false and (g.hoverVotes or 0)>=3 and math.abs(vy)<2
        end
        local continuous=speed>=self.policy.MinTravel and speed<=self.policy.SpeedLimit
        if continuous then t.supportedTravelUntil=now+2 end
        -- Geometry and coherent travel are separate requirements; a bare upward hit cannot qualify.
        local moving=continuous or now<t.supportedTravelUntil or #t.snaps>=self.policy.SnapCount
        if under==true and not moving then under=nil end
        if hover==true and not moving then hover=nil end
        local limit=self.policy.SpeedLimit
        if finite(o.allowedSpeed) then limit=math.max(limit,math.min(o.allowedSpeed :: number,90)) end
        local speeding=speed>limit and math.abs(vy)<10 and grounded
        updateFamily(t.under,under,credit,now)
        updateFamily(t.hover,hover,credit,now)
        updateFamily(t.speed,speeding,credit,now)
        updateFamily(t.tele,tele,credit,now)
        local name=nil
        local strong=false
        if under==true and t.under.support>=self.policy.UnderDwell then name="under map" strong=true
        elseif hover==true and t.hover.support>=self.policy.HoverDwell then name="flying" strong=true
        elseif tele==true and t.tele.support>=self.policy.TripDwell then name="teleport farming" strong=true
        elseif wallReady then name="wall crossing" strong=now-t.lastWall<=self.policy.FreshSeconds
        elseif speeding and t.speed.support>=self.policy.SpeedDwell then name="speed" strong=self.policy.SpeedOnlyHop end
        if name then
            t.unknown=0 t.normal=0 t.lastSupport=name=="wall crossing" and t.lastWall or now
            if t.activeFamily~=name then
                t.activeFamily=name t.review=0 t.episode+=1
                self:_event(t,"review",name,now)
            end
            t.review+=credit t.qualified=strong
            self:_state(t,t.review>=self.policy.ReviewSeconds and strong and "Confirmed" or "Reviewing",name,now)
        elseif geometryKnown and under==false and hover==false and not speeding and not wallReady and tele~=true then
            t.unknown=0 t.qualified=false t.normal+=credit
            if t.normal>=self.policy.NormalSeconds then
                if t.activeFamily then self:_event(t,"cleared",t.activeFamily,now) end
                t.review=0 t.activeFamily=nil t.under=family() t.hover=family() t.speed=family() t.tele=family()
                self:_state(t,"Observing","observed normal movement",now)
            elseif not t.activeFamily then self:_state(t,"Observing","observed normal movement",now) end
        elseif under==true or hover==true or speeding or wallReady or tele==true then
            t.unknown=0 t.normal=0 t.qualified=false
            if not t.activeFamily then self:_state(t,"Suspected",under==true and "under map" or hover==true and "flying" or tele==true and "teleport farming" or "speed",now) end
        else
            self:_unknown(t,now,dt,"geometry or support insufficient")
        end
    end
    for id,t in pairs(self.tracks :: {[number]: any}) do
        if not seen[id] then self:_unknown(t,now,elapsed,"subject not observed") end
        if now-t.lastSeen>self.policy.IdleExpiry then self.tracks[id]=nil end
    end
    local ids: {number}={}
    for id in pairs(self.tracks :: {[number]: any}) do table.insert(ids,id) end
    if #ids>self.policy.TrackLimit then
        table.sort(ids,function(a: number,b: number) return self.tracks[a].lastSeen<self.tracks[b].lastSeen end)
        for i=1,#ids-self.policy.TrackLimit do self.tracks[ids[i]]=nil end
    end
    return true
end
function Core.view(self: any,id: number): any
    local t=self.tracks[id]
    if not t then return nil end
    return {userId=t.id,character=t.character,epoch=self.epoch,policy=self.policy.Revision,episode=t.episode,
        state=t.state,reason=t.reason,family=t.activeFamily,mode=t.activeFamily=="speed" and not self.policy.SpeedOnlyHop and "diagnostic" or "review",
        progress=t.review,normal=t.normal,unknown=t.unknown,qualified=t.qualified,
        lastSeen=t.lastSeen,lastSupport=t.lastSupport,evidenceId=t.evidenceId,samples=#t.samples,snaps=#t.snaps,
        wallCrossings=#t.walls,lastWall=finite(t.lastWall) and t.lastWall or nil}
end
function Core.decision(self: any,now: number,minimum: number?): any
    if self.destroyed or not finite(now) or not self.contextValid or now-self.lastFrame>self.policy.FreshSeconds then return nil end
    local subjects: {any}={}
    for id,t in pairs(self.tracks :: {[number]: any}) do
        if not self.exempt[id] and t.qualified and t.state=="Confirmed" and now-t.lastSupport<=self.policy.FreshSeconds and now-t.lastSeen<=self.policy.FreshSeconds then
            local row: any=self:view(id)
            subjects[#subjects+1]=row
        end
    end
    table.sort(subjects,function(a: any,b: any) return a.userId<b.userId end)
    if #subjects<(minimum or 1) then return nil end
    return {kind="movement",epoch=self.epoch,policy=self.policy.Revision,created=now,subjects=subjects}
end
function Core.validDecision(self: any,d: any,now: number): boolean
    if type(d)~="table" or d.epoch~=self.epoch or d.policy~=self.policy.Revision or not self.contextValid or self.destroyed then return false end
    for _,s in ipairs((d.subjects or {}) :: {any}) do
        local t=self.tracks[s.userId]
        if not t or self.exempt[s.userId] or t.character~=s.character or t.episode~=s.episode or not t.qualified or t.state~="Confirmed" or now-t.lastSupport>self.policy.FreshSeconds or now-t.lastSeen>self.policy.FreshSeconds then return false end
    end
    return type(d.subjects)=="table" and #d.subjects>0
end
function Core.drainEvents(self: any): {any}
    local events=self.events self.events={} return events
end
function Core.setPolicy(self: any,overrides: any)
    local nextPolicy=Core.new(overrides).policy
    self:reset(self.epoch,self.now)
    self.policy=nextPolicy
end
function Core.Destroy(self: any)
    if self.destroyed then return end
    self.destroyed=true self.tracks={} self.events={} self.contextValid=false
end
Core.finite=finite
Core.validPoint=validPoint
Core.defaults=defaults
return Core

end)()
    local Adapter=(function()
--!strict
-- Engine access is injected. The XML export is evidence, never an executable dependency.
local Adapter={}
Adapter.__index=Adapter
local function point(v: any): any return {x=v.X,y=v.Y,z=v.Z} end
local function distance(a: any,b: any): number return (a-b).Magnitude end
function Adapter.new(core: any,host: any): any
    local self:any=setmetatable({core=core,host=host,connections={},itemConnections={},pickups={},recent={},
        generation=0,epoch="initial",sequence=0,characters={},characterSerial=0,registration=0,roundActive=nil,
        budget=host.rayBudget or 320,budgetAt=host.clock(),remaining=host.rayBudget or 320,queries=0,
        cursor=0,dead=false,geometryRevision=0,sampleSeconds=0,lastError=nil},Adapter)
    local g=host.gameplay
    local function listen(name: string,fn: any)
        local remote=g and g:FindFirstChild(name)
        if remote then self:_connect(remote.OnClientEvent,fn) end
    end
    listen("RoundStart",function() self.generation+=1 self.roundActive=true self:_invalidate("round start") end)
    listen("CoinsStarted",function() self.roundActive=true end)
    for _,name in ipairs({"GameOver","LoadingMap","RoundEndFade"}) do
        listen(name,function() self.roundActive=false self:_invalidate(name) end)
    end
    self:_connect(host.players.PlayerRemoving,function(p: any)
        self.core.tracks[p.UserId]=nil self.characters[p.UserId]=nil
        if self.walls then self.walls:forget(p.UserId) end
    end)
    if host.wallProbe then self.walls=host.wallProbe.new(self) end
    return self
end
function Adapter._connect(self: any,signal: any,fn: any): any
    local c=signal:Connect(function(...) if not self.dead then fn(...) end end)
    table.insert(self.connections,c)
    return c
end
function Adapter._invalidate(self: any,reason: string)
    self.epoch=tostring(self.generation)..":"..tostring(self.mapSerial or 0)
    self.core:reset(self.epoch,self.host.clock())
    if self.walls then self.walls:reset() end
    self.lastTransition=reason
end
function Adapter._unbindItems(self: any)
    for _,c in ipairs(self.itemConnections) do c:Disconnect() end
    self.itemConnections={} self.pickups={} self.recent={} self.buckets={}
end
function Adapter.bind(self: any,map: any,bin: any)
    if self.map==map and self.bin==bin then return end
    self:_unbindItems()
    self.map=map self.bin=bin self.mapSerial=(self.mapSerial or 0)+1 self.geometryRevision+=1
    self:_invalidate("map binding changed")
    if not map then return end
    self.geometry=map:FindFirstChild("Base") or map:FindFirstChild("Map") or map
    self.ray=self.host.rayParams()
    self.ray.FilterType=self.host.includeFilter
    self.ray.FilterDescendantsInstances={self.geometry,self.host.world.Terrain}
    self.ray.IgnoreWater=false
    pcall(function() self.ray.RespectCanCollide=true end)
    if not bin then return end
    local function add(o: any)
        if self.pickups[o] or o.Name~="Coin_Server" or not o:IsA("BasePart") then return end
        self.registration+=1 self.pickups[o]={order=self.registration,instance=o}
    end
    local function remove(o: any)
        local r=self.pickups[o]
        if r then
            if r.position then table.insert(self.recent,{position=r.position,time=self.host.clock(),order=r.order,kind="membership removal"}) end
            self.pickups[o]=nil
        end
    end
    local added: any=bin.ChildAdded:Connect(add)
    local removed: any=bin.ChildRemoved:Connect(remove)
    self.itemConnections[#self.itemConnections+1]=added
    self.itemConnections[#self.itemConnections+1]=removed
    -- Subscribe before the snapshot; identity deduplication resolves the race.
    for _,o in ipairs(bin:GetChildren()) do add(o) end
end
function Adapter._ray(self: any,origin: any,direction: any): any
    local now=self.host.clock()
    if now-self.budgetAt>=1 then self.budgetAt=now self.remaining=self.budget end
    if self.remaining<=0 then self.budgetMisses=(self.budgetMisses or 0)+1 return nil,"budget" end
    self.remaining-=1 self.queries+=1
    local ok,hit=pcall(self.host.world.Raycast,self.host.world,origin,direction,self.ray)
    if not ok then self.lastError="raycast failed" return nil,"query" end
    return hit,nil
end
function Adapter.geometryAt(self: any,root: any,humanoid: any): any
    local unknown={quality="unknown",revision=self.geometryRevision}
    if not self.geometry or not self.geometry.Parent then return unknown end
    local V=self.host.vector
    local p=root.Position
    local owner=self.host.me.Character
    local ownerRoot=owner and owner:FindFirstChild("HumanoidRootPart")
    if self.host.world.StreamingEnabled then
        local radius=self.host.world.StreamingMinRadius or 64
        if not ownerRoot or distance(ownerRoot.Position,p)>math.max(8,radius-8) then return unknown end
    end
    local feet=math.clamp((tonumber(humanoid.HipHeight) or 2)+root.Size.Y/2+1.25,2,10)
    local offsets={V(0,0,0),V(0.8,0,0),V(0,0,0.8)}
    local supported,under,top,hover=0,0,0,0
    for _,offset in ipairs(offsets) do
        local hit,err=self:_ray(p+offset,V(0,-feet,0))
        if err then return unknown end
        if hit and hit.Normal.Y>=0.6 then supported+=1 end
    end
    if supported>0 then return {quality="verified-local",supported=true,underVotes=0,topVotes=0,hoverVotes=0,revision=self.geometryRevision} end
    for _,offset in ipairs(offsets) do
        local hit,err=self:_ray(p+offset,V(0,24,0))
        if err then return unknown end
        if hit and hit.Instance and hit.Instance:IsA("BasePart") and hit.Instance.Anchored and hit.Instance.CanCollide and hit.Normal.Y<=-0.6 then
            local part=hit.Instance
            local extent=math.abs(part.CFrame.RightVector.Y)*part.Size.X+math.abs(part.CFrame.UpVector.Y)*part.Size.Y+math.abs(part.CFrame.LookVector.Y)*part.Size.Z
            if extent<=24 then
                local above=hit.Position+V(0,extent+0.3,0)
                local surface,fail=self:_ray(above,V(0,-extent-0.6,0))
                if fail then return unknown end
                if surface and surface.Instance==part and surface.Normal.Y>=0.6 then under+=1 top+=1 end
            end
        end
    end
    if under<3 then
        for _,offset in ipairs(offsets) do
            local floor,err=self:_ray(p+offset,V(0,-64,0))
            if err then return unknown end
            if floor and floor.Normal.Y>=0.6 and floor.Distance>=math.max(12,feet+6) then hover+=1 end
        end
    end
    -- Positive reciprocal slab observations establish the limited local claim. No hit does not.
    if under==3 or hover==3 then
        return {quality="verified-local",supported=false,underVotes=under,topVotes=top,hoverVotes=hover,revision=self.geometryRevision}
    end
    return unknown
end
function Adapter._index(self: any,now: number)
    local V=self.host.vector
    local buckets={}
    local count=0
    for o,r in pairs(self.pickups) do
        if o.Parent==self.bin and not o:GetAttribute("Collected") then
            local id=o:GetAttribute("CoinID")
            if type(id)=="string" and id~="" then
                local p=o.Position
                if self.core.finite(p.X) and self.core.finite(p.Y) and self.core.finite(p.Z) then
                    r.position=p
                    local key=tostring(math.floor(p.X/12))..":"..tostring(math.floor(p.Z/12))
                    buckets[key]=buckets[key] or {} table.insert(buckets[key],r) count+=1
                end
            end
        end
    end
    while self.recent[1] and (now-self.recent[1].time>2 or #self.recent>128) do table.remove(self.recent,1) end
    self.buckets=buckets self.pickupCount=count
end
function Adapter.associate(self: any,p: any,others: {any},subjectId: number?): any
    local best: any=nil
    local second=math.huge
    local bestScore=math.huge
    for x=-1,1 do for z=-1,1 do
        local key=tostring(math.floor(p.X/12)+x)..":"..tostring(math.floor(p.Z/12)+z)
        for _,r in ipairs((self.buckets[key] or {}) :: {any}) do
            local d=r.position-p
            if math.abs(d.Y)>8 then continue end
            local score=d.X*d.X+d.Z*d.Z+0.25*d.Y*d.Y
            if score<bestScore or (score==bestScore and best and r.order<best.order) then second=bestScore bestScore=score best=r
            elseif score<second then second=score end
        end
    end end
    if not best or bestScore>36 then return {quality="none"} end
    if second-bestScore<2.25 then return {quality="ambiguous"} end
    for _,other in ipairs(others) do
        if other.id~=subjectId and distance(other.position,best.position)<5 then return {quality="competing subject"} end
    end
    return {quality="proximity only",pickup=best.order,distance=math.sqrt(bestScore)}
end
function Adapter.resolveMap(self: any): (any,any,any,number)
    if self.host.mapResolver then return self.host.mapResolver.resolve(self.host.world) end
    local maps={}
    for _,m in ipairs(self.host.world:GetChildren() :: {any}) do
        local bin=m:FindFirstChild("CoinContainer")
        if bin then table.insert(maps,{map=m,bin=bin}) end
    end
    if #maps==1 then return maps[1].map,maps[1].map:FindFirstChild("Base") or maps[1].map,maps[1].bin,1 end
    return nil,nil,nil,#maps
end
function Adapter.sample(self: any): any
    local began=self.host.clock()
    local map,_geometry,bin,mapCount=self:resolveMap()
    if mapCount==1 then self:bind(map,bin)
    elseif mapCount==0 then
        -- Keep the previous scope during a transient container outage. Its observations are unknown.
        if self.map and not self.map.Parent then self:bind(nil,nil) end
    end
    local rows=self.host.roundData()
    local valid=mapCount==1 and type(rows)=="table" and self.roundActive~=false
    self:_index(began)
    local roster=self.host.players:GetPlayers()
    table.sort(roster,function(a: any,b: any) return a.UserId<b.UserId end)
    local observations: {any}={} local poses: {any}={}
    for _,p in ipairs(roster) do
        local char=p.Character local root=char and char:FindFirstChild("HumanoidRootPart")
        local h=char and char:FindFirstChildOfClass("Humanoid")
        if p~=self.host.me and root and h then
            local c=self.characters[p.UserId]
            if not c or c.instance~=char or c.root~=root then self.characterSerial+=1 c={instance=char,root=root,generation=self.characterSerial} self.characters[p.UserId]=c end
            local role=rows and rows[p.Name]
            local participates: boolean?=nil
            if h.Health<=0 then participates=false elseif role then participates=role.Dead==false and role.Killed~=true end
            local context="ordinary"
            local st=tostring(h:GetState())
            if h.Sit then context="seated"
            elseif st:find("Freefall") then context="airborne"
            elseif st:find("Jumping") or st:find("Climbing") or st:find("Swimming") or st:find("Ragdoll") then context="mechanic: "..st end
            table.insert(poses,{id=p.UserId,position=root.Position})
            table.insert(observations,{id=p.UserId,character=c.generation,position=point(root.Position),participating=participates,context=context,_root=root,_humanoid=h})
        end
    end
    -- Rotate priority under budget pressure; no subject is permanently skipped.
    self.cursor=#observations>0 and (self.cursor%#observations)+1 or 1
    for offset=0,#observations-1 do
        local o=observations[(self.cursor+offset-1)%#observations+1]
        if self.ray then
            local group=o._root.CollisionGroup or "Default"
            local usable=pcall(function() self.ray.CollisionGroup=group end)
            if not usable then o.context="collision group unavailable" end
        end
        if valid and o.participating and not self.core.exempt[o.id] then o.geometry=self:geometryAt(o._root,o._humanoid) end
        if self.walls then
            o.wall=self.walls:sample(o.id,o.character,o._root,valid and o.participating==true and not self.core.exempt[o.id],o.context)
        end
        o.association=self:associate(o._root.Position,poses,o.id)
        o._root=nil o._humanoid=nil
    end
    self.sequence+=1
    local frame={sequence=self.sequence,epoch=self.epoch,valid=valid,subjects=observations}
    self.core:update(self.host.clock(),frame)
    self.sampleSeconds=self.host.clock()-began self.lastFrame=frame
    return frame
end
function Adapter.Destroy(self: any)
    if self.dead then return end
    self.dead=true self:_unbindItems()
    for _,c in ipairs(self.connections :: {any}) do c:Disconnect() end
    self.connections={} self.characters={} self.map=nil self.geometry=nil self.core:Destroy()
    if self.walls then self.walls:reset() end
end
return Adapter

end)()
    local Integration=(function()
--!strict
local Integration={}
Integration.__index=Integration
function Integration.new(Core: any,Adapter: any,Helpers: any,host: any): any
    assert(Core.finite(host.config.DetectorSampleSeconds) and host.config.DetectorSampleSeconds>=0.05 and host.config.DetectorSampleSeconds<=2,"DetectorSampleSeconds must be 0.05–2 seconds")
    assert(Core.finite(host.config.DetectorRayBudget) and host.config.DetectorRayBudget>=12 and host.config.DetectorRayBudget<=2000,"DetectorRayBudget must be 12–2000 per second")
    local self:any=setmetatable({host=host,dead=false,timer=nil,roundService=nil,bindBusy=false,bindAt=0,
        ownAt=0,elapsed=0,samples=0,maxSampleSeconds=0,errorCount=0},Integration)
    self.core=Core.new({ReviewSeconds=host.config.CheatConfirm,NormalSeconds=host.config.ReviewNormal,
        SpeedLimit=host.config.CheatSpeed,SpeedOnlyHop=host.config.AllowSpeedOnlyHops==true})
    self.core:setExempt(host.me.UserId,true)
    self.adapter=Adapter.new(self.core,{clock=host.clock,players=host.players,me=host.me,world=host.world,
        vector=host.vector,rayParams=host.rayParams,includeFilter=host.includeFilter,gameplay=host.gameplay,
        rayBudget=host.config.DetectorRayBudget,wallProbe=host.wallProbe,mapResolver=host.mapResolver,
        roundData=function() return self.roundService and self.roundService.PlayerData end})
    local function step()
        self.timer=nil
        if self.dead or not host.running() then return end
        self:sample()
        self.timer=host.delay(host.config.DetectorSampleSeconds,step)
    end
    self.timer=host.delay(0,step)
    return self
end
function Integration.sample(self: any)
    if self.dead then return end
    local now=self.host.clock()
    if not self.roundService and now>=self.bindAt and not self.bindBusy then
        self.bindAt=now+5 self.bindBusy=true
        self.bindTask=self.host.spawn(function()
            local ok,value=pcall(self.host.readRoundModule)
            self.bindBusy=false
            if self.dead then return end
            if ok and type(value)=="table" and type(value.PlayerData)=="table" then self.roundService=value
            else self.lastError="CurrentRoundClient binding unavailable" end
        end)
    end
    if now>=self.ownAt then
        self.ownAt=now+30 self.host.refreshOwn()
        local own=self.host.ownIds()
        for id in pairs(self.core.exempt :: {[number]:boolean}) do if id~=self.host.me.UserId and not own[id] then self.core:setExempt(id,false) end end
        for id in pairs(own) do self.core:setExempt(id,true) end
    end
    local ok,err=pcall(self.adapter.sample,self.adapter)
    if not ok then self.errorCount+=1 self.lastError=tostring(err) self.core.contextValid=false end
    if ok and self.roundService then self.lastError=nil end
    self.samples+=1 self.maxSampleSeconds=math.max(self.maxSampleSeconds,self.adapter.sampleSeconds)
    local state=self.host.state
    state.MotionReady=ok and self.roundService~=nil
    state.CoinsVisible=(self.adapter.pickupCount or 0)>0
    state.DetectorError=self.lastError or self.adapter.lastError
    state.DetectorMetrics={samples=self.samples,rays=self.adapter.queries,budgetMisses=self.adapter.budgetMisses or 0,
        lastSeconds=self.adapter.sampleSeconds,maxSeconds=self.maxSampleSeconds,errors=self.errorCount,
        history=#self.core.history,historyLimit=self.core.policy.HistoryLimit}
    if self.adapter.walls then
        state.DetectorMetrics.wallCandidates=self.adapter.walls.candidates
        state.DetectorMetrics.wallCrossings=self.adapter.walls.accepted
        state.DetectorMetrics.wallRejected=self.adapter.walls.rejected
    end
    local reviews: {any}={}
    local count=0
    for id in pairs(self.core.tracks :: {[number]:any}) do
        local row=self.core:view(id)
        if row and (row.state=="Confirmed" or row.state=="Reviewing" or (row.state=="Unknown" and row.progress>0)) then
            reviews[#reviews+1]=row
            if row.state~="Unknown" then count+=1 end
        end
    end
    table.sort(reviews,function(a: any,b: any)
        if a.qualified~=b.qualified then return a.qualified end
        if a.progress~=b.progress then return a.progress>b.progress end
        return a.userId<b.userId
    end)
    local review=reviews[1]
    state.Motion=count
    state.SuspectPlayer=review and self.host.players:GetPlayerByUserId(review.userId) or nil
    state.SuspectFlag=review and (review.family or review.reason) or nil
    state.Suspect=state.SuspectPlayer and (state.SuspectPlayer.Name.." ("..tostring(state.SuspectFlag)..")") or nil
    state.ReviewDiagnostic=review and review.mode=="diagnostic" or false
    state.ReviewRemaining=review and review.mode~="diagnostic" and math.max(0,self.core.policy.ReviewSeconds-review.progress) or nil
    state.DetectorObservationState=review and review.state or (state.MotionReady and "Observing" or "Unknown")
    state.DetectorReviews=reviews
    state.DetectorHistory=self.core.history
    for _,event in ipairs(self.core:drainEvents() :: {any}) do
        local p=self.host.players:GetPlayerByUserId(event.userId)
        if p and (event.kind=="review" or event.kind=="cleared" or event.kind=="confirmed") then
            self.host.emit(event.kind,p,event.reason,tostring(event.epoch)..":"..event.character..":"..event.episode)
        end
    end
end
function Integration.decision(self: any,now: number): any
    if self.dead then return nil end
    return self.core:decision(now,self.host.config.CheatMin)
end
function Integration.valid(self: any,token: any,now: number): boolean
    if self.dead or not self.host.running() then return false end
    if not self.core:validDecision(token,now) then return false end
    self.host.refreshOwn()
    if not self.adapter.map or not self.adapter.map.Parent or self.adapter.roundActive==false then return false end
    local readable,activeMap,_geometry,activeBin,count=pcall(self.adapter.resolveMap,self.adapter)
    if not readable then return false end
    if count~=1 or activeMap~=self.adapter.map or activeBin~=self.adapter.bin then return false end
    for _,s in ipairs((token and token.subjects or {}) :: {any}) do
        local player=self.host.players:GetPlayerByUserId(s.userId)
        local track=self.adapter.characters[s.userId]
        if not player or not track or track.instance~=player.Character or self.host.ownIds()[s.userId] then return false end
        if player.Character:FindFirstChild("HumanoidRootPart")~=track.root then return false end
        local humanoid=player.Character:FindFirstChildOfClass("Humanoid")
        local row=self.roundService and self.roundService.PlayerData[player.Name]
        if not humanoid or humanoid.Health<=0 or not row or row.Dead~=false or row.Killed==true then return false end
    end
    return self.core:validDecision(token,now)
end
function Integration.snapshot(self: any): any
    local rows: {any}={}
    for id in pairs(self.core.tracks :: {[number]:any}) do rows[#rows+1]=self.core:view(id) end
    table.sort(rows,function(a: any,b: any) return a.userId<b.userId end)
    return {epoch=self.core.epoch,valid=self.core.contextValid,subjects=rows,metrics=self.host.state.DetectorMetrics}
end
function Integration.Destroy(self: any)
    if self.dead then return end self.dead=true
    if self.timer then self.host.cancel(self.timer) self.timer=nil end
    if self.bindTask then self.host.cancel(self.bindTask) self.bindTask=nil end
    self.adapter:Destroy()
    self.host.state.Motion=0 self.host.state.SuspectPlayer=nil self.host.state.SuspectFlag=nil self.host.state.Suspect=nil
end
return Integration

end)()
    detector=Integration.new(Core,Adapter,DetectorHelpers,{
        config=CONFIG,state=state,me=me,players=Players,world=workspace,clock=os.clock,
        vector=Vector3.new,rayParams=RaycastParams.new,includeFilter=Enum.RaycastFilterType.Include,
        mapResolver=MapResolver,wallProbe=(function()
--!strict
-- Positive, reciprocal barrier observations. Missing queries never prove clipping.
local WallProbe = {}
WallProbe.__index = WallProbe

function WallProbe.new(adapter: any): any
    return setmetatable({adapter=adapter, tracks={}, parts={}, partCount=0, serial=0,
        accepted=0, rejected=0, candidates=0}, WallProbe)
end

function WallProbe.reset(self: any)
    for _,row in pairs(self.parts :: {[any]: any}) do if row.connection then row.connection:Disconnect() end end
    self.tracks = {}
    self.parts = {}
    self.partCount = 0
end

function WallProbe.forget(self: any, id: number)
    self.tracks[id] = nil
end

local function dot(a: any, b: any): number
    return a.X*b.X + a.Y*b.Y + a.Z*b.Z
end

function WallProbe._eligible(self: any, part: any): boolean
    if not part or not part:IsA("BasePart") or not part.Parent or not part.Anchored or not part.CanCollide then return false end
    local cursor = part
    for _=1,10 do
        if not cursor or cursor==self.adapter.map then break end
        local name = string.lower(cursor.Name):gsub("outdoor", "outside")
        if name:find("door") or name:find("gate") or name:find("elevator") or name:find("hatch") or name:find("teleport") then return false end
        if cursor:GetAttribute("DetectorIgnore")==true or cursor:GetAttribute("IsMovingPlatform")==true then return false end
        cursor = cursor.Parent
    end
    return true
end

function WallProbe._observe(self: any, part: any, now: number): any
    if not self:_eligible(part) then return nil end
    local row = self.parts[part]
    if not row then
        if self.partCount>=128 then
            local oldest, time = nil, math.huge
            for key,value in pairs(self.parts :: {[any]: any}) do
                if value.touched<time then oldest,time=key,value.touched end
            end
            if oldest then
                if self.parts[oldest].connection then self.parts[oldest].connection:Disconnect() end
                self.parts[oldest]=nil; self.partCount-=1
            end
        end
        self.serial+=1
        row={id=self.serial,first=now,frame=part.CFrame,size=part.Size,parent=part.Parent,touched=now}
        self.parts[part]=row
        self.partCount+=1
        if part.Changed then
            row.connection=part.Changed:Connect(function(property: string)
                if self.parts[part]~=row then return end
                if property=="CFrame" or property=="Position" or property=="Orientation" or property=="Size"
                    or property=="Parent" or property=="CanCollide" or property=="Anchored" or property=="CollisionGroup" then
                    row.first=self.adapter.host.clock()
                    row.frame=part.CFrame; row.size=part.Size; row.parent=part.Parent
                end
            end)
        end
    elseif row.frame~=part.CFrame or row.size~=part.Size or row.parent~=part.Parent then
        row.first=now; row.frame=part.CFrame; row.size=part.Size; row.parent=part.Parent
    end
    row.touched=now
    return row
end

function WallProbe._stable(self: any, proof: any): boolean
    local p=proof.part
    local row=self.parts[p]
    return (row and row.first==proof.stableSince and self:_eligible(p)
        and p.CFrame==proof.frame and p.Size==proof.size and p.Parent==proof.parent)==true
end

-- Reject edge grazes. Actual reciprocal rays, rather than the bounding box, establish solidity.
local function interior(part: any, hit: any): boolean
    local p=part.CFrame:PointToObjectSpace(hit.Position)
    local n=part.CFrame:VectorToObjectSpace(hit.Normal)
    local values={p.X,p.Y,p.Z}
    local normals={math.abs(n.X),math.abs(n.Y),math.abs(n.Z)}
    local sizes={part.Size.X,part.Size.Y,part.Size.Z}
    local face=1
    for i=2,3 do if normals[i]>normals[face] then face=i end end
    for i=1,3 do
        if i~=face and sizes[i]/2-math.abs(values[i])<0.45 then return false end
    end
    return true
end

function WallProbe._pair(self: any, start: any, finish: any, part: any, startTime: number, now: number): any
    local row=self:_observe(part,now)
    if not row or row.first>startTime or now-row.first<0.2 then return nil end
    local delta=finish-start
    local length=delta.Magnitude
    if length<1 or length>48 then return nil end
    local V=self.adapter.host.vector
    local unit=V(delta.X/length,delta.Y/length,delta.Z/length)
    for _,height in ipairs({-0.5,0,0.5}) do
        local offset=V(0,height,0)
        local enter,err=self.adapter:_ray(start+offset,delta)
        if err then return nil end
        local exit,backErr=self.adapter:_ray(finish+offset,V(-delta.X,-delta.Y,-delta.Z))
        if backErr then return nil end
        if not enter or not exit or enter.Instance~=part or exit.Instance~=part then return nil end
        local thickness=dot(exit.Position-enter.Position,unit)
        if thickness<0.25 or enter.Distance<0.4 or exit.Distance<0.4 then return nil end
        if math.abs(enter.Normal.Y)>0.25 or math.abs(exit.Normal.Y)>0.25 then return nil end
        if dot(enter.Normal,unit)>-0.8 or dot(exit.Normal,unit)<0.8 then return nil end
        if not interior(part,enter) or not interior(part,exit) then return nil end
    end
    return {part=part,key=row.id,frame=part.CFrame,size=part.Size,parent=part.Parent,stableSince=row.first,
        direction=unit,time=now,finish=finish,start=start}
end

function WallProbe.sample(self: any, id: number, character: number, root: any, valid: boolean, context: string): any
    local now=self.adapter.host.clock()
    local V=self.adapter.host.vector
    local p=root.Position
    local unknown={quality="unknown"}
    if not valid or (context~="ordinary" and context~="airborne") then self:forget(id); return unknown end
    local previous=self.tracks[id]
    if not previous or previous.character~=character or previous.group~=root.CollisionGroup then
        self.tracks[id]={character=character,position=p,time=now,group=root.CollisionGroup}
        return unknown
    end
    local dt=now-previous.time
    local delta=p-previous.position
    local travel=delta.Magnitude
    local current={character=character,position=p,time=now,group=root.CollisionGroup}
    self.tracks[id]=current
    if dt<0.04 or dt>0.5 or travel>30 or math.abs(delta.Y)/dt>12 then return unknown end
    if travel<0.3 then
        -- Stop/start is not proof of a curved path; require a later coherent continuation.
        if previous.pending and now-previous.pending.time<0.5 then current.pending=previous.pending end
        return unknown
    end
    local direction=V(delta.X/travel,delta.Y/travel,delta.Z/travel)
    current.direction=direction
    local result={quality="verified-clear"}
    local pending=previous.pending
    if pending and now-pending.time<=0.5 and self:_stable(pending) and dot(direction,pending.direction)>=0.94 then
        self.serial+=1; self.accepted+=1
        result={quality="verified-crossing",key=pending.key,serial=self.serial,time=now}
    elseif pending then self.rejected+=1 end
    -- Cache the actual barrier before approaching it; a newly streamed wall is not a stable historical witness.
    local ahead=math.min(32,math.max(12,travel*2))
    local look,lookError=self.adapter:_ray(p,V(direction.X*ahead,direction.Y*ahead,direction.Z*ahead))
    if lookError then return result.quality=="verified-crossing" and result or unknown end
    if look then self:_observe(look.Instance,now) end
    local attempt=previous.attempt
    if attempt and (now-attempt.time>2 or not self:_stable(attempt) or dot(direction,attempt.direction)<0.94) then attempt=nil end
    local forward,err=self.adapter:_ray(previous.position,delta)
    if err then return result.quality=="verified-crossing" and result or unknown end
    if not attempt and forward and self:_eligible(forward.Instance) and previous.direction and dot(previous.direction,direction)>=0.94 then
        local row=self:_observe(forward.Instance,now)
        if row and row.first<=previous.time then
            attempt={part=forward.Instance,frame=forward.Instance.CFrame,size=forward.Instance.Size,parent=forward.Instance.Parent,
                stableSince=row.first,start=previous.position,time=previous.time,direction=direction}
            self.candidates+=1
        end
    end
    if attempt then
        local proof=self:_pair(attempt.start,p,attempt.part,attempt.time,now)
        if proof then current.pending=proof else current.attempt=attempt end
    end
    return result
end

return WallProbe

end)(),
        gameplay=descend(game:GetService("ReplicatedStorage"),"Remotes","Gameplay"),
        readRoundModule=function()
            local module=descend(game:GetService("ReplicatedStorage"),"Modules","CurrentRoundClient")
            assert(module,"CurrentRoundClient missing")
            return require(module)
        end,
        running=function() return running end,refreshOwn=refreshOwn,ownIds=function() return ownIds end,
        emit=cheatEvent,delay=task.delay,spawn=task.defer,cancel=function(thread) pcall(task.cancel,thread) end,
    })
end
state.GetDetectorSnapshot=function() return detector:snapshot() end
state.SetDetectorShadow=function(value)
    assert(type(value)=="boolean","Expected boolean")
    CONFIG.DetectorShadow=value state.DetectorShadow=value state.HopDecision=nil
end

-- Resolve catalog prices outside the check loop, only for low-level peers.
-- A paid listing is a preference, not proof that its wearer bought it.
local prices,wearers={},{}
local function wornIds(char)
    local hum=char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local d=hum:GetAppliedDescription()
    local ids={}
    local function add(id)
        if type(id)=="number" and id>0 then ids[id]=true end
    end
    for _,item in ipairs(d:GetAccessories(true)) do add(item.AssetId) end
    for _,keyName in ipairs({"Shirt","Pants","GraphicTShirt","Face","Head","Torso","LeftArm","RightArm","LeftLeg","RightLeg"}) do
        add(d[keyName])
    end
    d:Destroy()
    return ids
end
local function needsCheck(p)
    local entry=wearers[p]
    if not entry then
        entry={since=os.clock()}
        wearers[p]=entry
    end
    if p.Character and p.Character~=entry.char and entry.char then
        entry.paid,entry.ready,entry.since=false,false,os.clock()
    end
    if entry.paid then return "paid" end
    if not entry.ready and os.clock()-entry.since<20 then return "pending" end
    return "count"
end
local function scanOutfits()
    if VALIDATION then return end
    local ids,chosen={},{}
    local now=os.clock()
    for p,e in pairs(wearers) do
        if p.Parent~=Players then
            wearers[p]=nil
        elseif not e.paid and p.Character then
            if p.Character~=e.char or now>=(e.again or 0) then
                local ok,list=pcall(wornIds,p.Character)
                if e.ids then
                    for id in pairs(e.ids) do
                        if prices[id]=="unknown" then prices[id]=nil end
                    end
                end
                e.char=p.Character
                e.ids=ok and list or nil
                e.again=now+(e.ids and next(e.ids) and 45 or 4)
                e.ready=false
            end
            for id in pairs(e.ids or {}) do
                if prices[id]==nil and not chosen[id] and #ids<40 then
                    ids[#ids+1]=id
                    chosen[id]=true
                end
            end
        end
    end
    if #ids>0 then
        local ok,items=pcall(function()
            return game:GetService("AvatarEditorService"):GetBatchItemDetailsAsync(ids,Enum.AvatarItemType.Asset)
        end)
        if not running then return end
        if not ok or type(items)~="table" then
            state.CatalogError=true
            return
        end
        state.CatalogError=false
        for _,item in ipairs(items) do
            if chosen[item.Id] then prices[item.Id]=(tonumber(item.Price) or 0)>0 end
        end
        -- Missing listings get another chance on the next outfit refresh.
        for _,id in ipairs(ids) do if prices[id]==nil then prices[id]="unknown" end end
    end
    for _,e in pairs(wearers) do
        if e.ids and not e.paid then
            e.ready=next(e.ids)~=nil
            for id in pairs(e.ids) do
                if prices[id]==true then e.paid=true; break end
                if prices[id]==nil or prices[id]=="unknown" then e.ready=false end
            end
        end
    end
end
task.spawn(function()
    while running do
        local ok=pcall(scanOutfits)
        if not ok then state.CatalogError=true end
        task.wait(state.CatalogError and 15 or 2)
    end
end)

local rankSince,lastIssue,mixSince
local function rankIssue(roster)
    local board=me
    for _,keyName in ipairs({"PlayerGui","MainGUI","Game","Leaderboard","Container"}) do
        board=board and board:FindFirstChild(keyName)
    end
    local peers,known,qualified,low=0,0,0,0
    local exempt,checking=0,0
    for _,p in ipairs(roster) do
        if p~=me then
            peers=peers+1
            local row=board and board:FindFirstChild(p.Name)
            local badge=row and row:FindFirstChild("PlayerLabel")
            local box=row and row:FindFirstChild("Level")
            local prestige=box and box:FindFirstChild("Prestige")
            local level=box and box:FindFirstChild("Level")
            local number=level and tonumber(level.Text)
            local elite=badge and badge.Text:match("^%[ELITE%]%s")
            local ranked=prestige and prestige.Text:match("^%s*[IVXLCDM]+%s*$")
            if elite or ranked then
                qualified=qualified+1
                known=known+1
            elseif number and number>0 and prestige and badge then
                known=known+1
                if number<=CONFIG.LowLevel then
                    local result=needsCheck(p)
                    if result=="paid" then exempt=exempt+1
                    elseif result=="pending" then checking=checking+1
                    else low=low+1 end
                end
            end
        end
    end
    state.Exempt,state.PricePending=exempt,checking
    state.Qualified,state.Low,state.Known=qualified,low,known
    state.Ranks=("%d Elite/prestige | %d low | %d/%d read"):format(qualified,low,known,peers)
    if peers<CONFIG.MinPlayers-1 then return end
    if qualified==0 then
        if known<peers then return "rank data incomplete" end
        return "Rank rule: no Elite / prestige"
    end
end
-- Preview-only compatibility hook. It cannot manufacture real peer evidence.
state.TestFlag=function(player,flagName,holdSeconds,dryRun)
    if dryRun~=true then return "Preview requires dryRun=true" end
    state.DryRunUntil=os.clock()+math.clamp(tonumber(holdSeconds) or 0,0,120)+CONFIG.CheatConfirm+20
    if state.PreviewAlert then state.PreviewAlert("review",player,flagName or "speed") end
    return "preview only; all hop actions are isolated during this window"
end

local function trigger()
    local roster=Players:GetPlayers()
    local count=#roster
    if count>CONFIG.LowPopulationMax or count==0 then
        lowSince=nil
    elseif not lowSince then
        lowSince=os.clock()
    end
    local avatars=0
    for _,p in ipairs(roster) do
        if p~=me and avatarLoaded(p) then avatars=avatars+1 end
    end
    state.Count,state.Avatars=count,avatars
    local issue=rankIssue(roster)
    local movement=detector:decision(os.clock())
    local unusual=state.Motion or 0
    local suspect=state.Suspect
    local suspectPlayer,suspectFlag=state.SuspectPlayer,state.SuspectFlag
    local now=os.clock()
    if issue~=lastIssue then
        rankSince=issue and now or nil
        lastIssue=issue
    end
    -- Lobby preference, independent of the movement detector. Unknown ranks
    -- stay in the denominator and never add to the low-level count.
    local peers=count-1
    local mix
    if state.Low>=CONFIG.LowMin and state.Low*100>=peers*CONFIG.LowPercent then
        mixSince=mixSince or now
        mix=("Lobby mix: %d/%d low"):format(state.Low,peers)
    else
        mixSince=nil
    end
    state.Issue=issue or (suspect and ("Movement review: "..suspect..(state.ReviewDiagnostic and " | diagnostic only" or " | "..math.ceil(state.ReviewRemaining or 0).." eligible s remaining")) or nil)
    if mix and not issue then
        state.Issue=mix.." | "..math.max(0,math.ceil(CONFIG.MixGrace-(now-mixSince))).."s"
    end
    state.HopDecision=nil
    for _, p in ipairs(roster) do
        if p~=me and (blockedNames[p.Name:lower()] or blockedIds[p.UserId]) then state.HopDecision={kind="blocklist",reason=p.Name}; return p.Name end
    end
    -- Let the roster settle after loading or a brief departure.
    if preferences.values.HopPopulation and lowSince and os.clock()-lowSince>=10 then
        local reason="low population ("..count.."/"..Players.MaxPlayers..")"
        state.HopDecision={kind="population",reason=reason}
        return reason
    end
    if movement and preferences.values.HopMovement then
        state.WouldHopMovement=movement
        if not CONFIG.DetectorShadow then
            state.HopDecision=movement
            return "Movement anomaly: "..tostring(suspect or movement.subjects[1].userId)
        end
    else state.WouldHopMovement=nil end
    local grace=issue=="rank data incomplete" and CONFIG.RankGrace or CONFIG.ConfirmedGrace
    -- Elite badges and prestige ranks can fill in after the rows appear on join.
    if preferences.values.HopRank and rankSince and now-rankSince>=grace and now-arrivedAt>=CONFIG.ArrivalGrace then state.HopDecision={kind="rank",reason=issue}; return issue end
    if preferences.values.HopMix and mixSince and now-mixSince>=CONFIG.MixGrace then state.HopDecision={kind="mix",reason=mix}; return mix end
end
local retryAt,rateUntil,episodes=0,os.clock()+(tonumber(env.MM2ReloadDelay) or 0),0
env.MM2ReloadDelay=nil
local function waitRunning(seconds, background)
    local untilTime = os.clock()+seconds
    while running and os.clock()<untilTime do
        if not background and not trigger() then return false end
        task.wait(math.min(0.25, math.max(0,untilTime-os.clock()))) end
    return running and (background or trigger()~=nil)
end
local function header(headers, name)
    if type(headers)~="table" then return nil end
    for k,v in pairs(headers) do if tostring(k):lower()==name then return v end end
end
-- Coordinate the public list across clients sharing a workspace. Only public
-- server IDs, counts, cursors and timing are persisted; never raw responses.
local cacheFile="MM2_Public_"..game.PlaceId.."_v1.json"
local shared=type(readfile)=="function" and type(writefile)=="function"
local owner=HttpService:GenerateGUID(false)
local localCache={}
local function storeCache(data)
    localCache=data
    if shared then
        local ok=pcall(function() writefile(cacheFile,HttpService:JSONEncode(data)) end)
        if not ok then shared=false; log("Shared cache unavailable; local pacing only") end
    end
end
local function readCache()
    if shared then
        local ok,data=pcall(function() return HttpService:JSONDecode(readfile(cacheFile)) end)
        if ok and type(data)=="table" then return data end
    end
    return localCache
end
local function retrySeconds(value)
    if tonumber(value) then return math.max(0,math.ceil(tonumber(value))) end
    if type(value)~="string" then return 0 end
    local d,m,y,h,n,s=value:match("(%d+) (%a+) (%d+) (%d+):(%d+):(%d+) GMT")
    if not d then return 0 end
    local month=({Jan=1,Feb=2,Mar=3,Apr=4,May=5,Jun=6,Jul=7,Aug=8,Sep=9,Oct=10,Nov=11,Dec=12})[m]
    if not month then return 0 end
    local ok,stamp=pcall(function()
        return DateTime.fromUniversalTime(tonumber(y),month,tonumber(d),tonumber(h),tonumber(n),tonumber(s)).UnixTimestamp
    end)
    return ok and math.max(0,stamp-os.time()) or 0
end
local function limited(untilTime)
    rateUntil=math.max(rateUntil,os.clock()+math.max(0,untilTime-os.time())+rng:NextNumber(1,5))
    return nil,"Roblox cooldown (429)","rate"
end
local function claimPage(cursor)
    local started=os.clock()
    while running and trigger() and os.clock()-started<40 do
        local cache=readCache()
        local now=os.time()
        local page=cache.page
        if type(page)=="table" and page.cursor==(cursor or "") and type(page.data)=="table"
            and type(page.stamp)=="number" and now>=page.stamp and now-page.stamp<CONFIG.PageTTL then
            log("Reusing recent public list")
            return nil,page
        end
        local blocked=tonumber(cache.blocked) or 0
        if blocked>now then return nil,nil,"rate",blocked end
        local available=math.max(tonumber(cache.lease) or 0,tonumber(cache.nextAt) or 0)
        if available<=now then
            cache.owner=owner
            cache.lease=now+25
            storeCache(cache)
            -- Recheck after competing writers have had time to settle.
            if not waitRunning(rng:NextNumber(0.35,0.8)) then break end
            local current=readCache()
            if current.owner==owner and current.lease==cache.lease then return current end
        else
            state.Status="Waiting for shared list"
            if not waitRunning(rng:NextNumber(0.8,1.5)) then break end
        end
    end
    return nil,nil,"wait"
end
local function publicPage(url,cursor)
    local cache,page,why,deadline=claimPage(cursor)
    if page then return page end
    if why=="rate" then return limited(deadline) end
    if not cache then return nil,"List busy or cancelled" end
    local ok,res=pcall(requestFn,{Url=url,Method="GET",Headers={Accept="application/json"}})
    local code=ok and type(res)=="table" and tonumber(res.StatusCode or res.Status) or nil
    log("Public servers HTTP "..tostring(code or "transport failure"))
    local now=os.time()
    local current=readCache()
    local owns=current.owner==owner and current.lease==cache.lease
    if owns then
        current.lease,current.owner=nil,nil
        current.nextAt=now+CONFIG.RequestSpacing
    end
    if code==429 then
        local strikes=math.min(4,(tonumber(current.strikes) or 0)+1)
        local seconds=retrySeconds(header(res.Headers,"retry-after"))
        current.strikes=strikes
        current.blocked=math.max(tonumber(current.blocked) or 0,now+math.max(seconds,30*2^(strikes-1)))
        storeCache(current)
        return limited(current.blocked)
    end
    if code==200 then
        local parsed,body=pcall(function() return HttpService:JSONDecode(res.Body) end)
        if parsed and type(body)=="table" and type(body.data)=="table" then
            local data={}
            for _,row in ipairs(body.data) do
                if type(row)=="table" and type(row.id)=="string" and type(row.playing)=="number"
                    and type(row.maxPlayers)=="number" then
                    data[#data+1]={id=row.id,playing=row.playing,maxPlayers=row.maxPlayers}
                end
            end
            page={data=data,stamp=now,cursor=cursor or "",nextPageCursor=body.nextPageCursor}
            if owns then
                current.page=page
                if (tonumber(current.blocked) or 0)<=now then current.strikes,current.blocked=nil,nil end
                storeCache(current)
            end
            return page
        end
    end
    if owns then storeCache(current) end
    if code==401 or code==403 then return nil,"HTTP "..code,"auth" end
    return nil,code==200 and "Invalid server list" or ("List HTTP "..tostring(code or "unavailable"))
end

local function validServer(s)
    return type(s)=="table" and type(s.id)=="string" and s.id~="" and s.id~=game.JobId
        and type(s.playing)=="number" and type(s.maxPlayers)=="number"
        and s.playing>=CONFIG.MinPlayers and s.maxPlayers>s.playing and not (skipped[s.id] and skipped[s.id]>os.time()) and not isVisited(s.id)
end
local function findServer()
    local pages=0
    local seenIds,seenCursors={},{}
    local cursor=scanCursor
    repeat
        if not running or not trigger() then return nil,"Trigger left","cancel" end
        pages=pages+1
        local url=("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&excludeFullGames=true&limit=100"):format(game.PlaceId)
        if cursor then url=url.."&cursor="..HttpService:UrlEncode(cursor) end
        local data,why,category=publicPage(url,cursor)
        if not data then return nil,why,category end
        if type(data.data)~="table" then return nil,"Invalid public server response" end
        log("Public page "..pages..": "..#data.data.." servers")
        refreshSkipped()
        -- Prefer the fullest server with MinFreeSlots open; most public MM2 servers
        -- sit at 11/12, so fall back to the fullest 1-slot server on this page
        -- instead of paging further (each page costs a spaced request).
        local candidates,highest,roomy={},-1,false
        for _, s in ipairs(data.data) do
            if validServer(s) and not seenIds[s.id] then
                seenIds[s.id]=true
                local isRoomy=s.maxPlayers-s.playing>=CONFIG.MinFreeSlots
                if (isRoomy and not roomy) or (isRoomy==roomy and s.playing>highest) then
                    roomy,highest,candidates=isRoomy,s.playing,{}
                end
                if isRoomy==roomy and s.playing==highest then candidates[#candidates+1]=s end
            end
        end
        if #candidates>0 then scanCursor=nil; return candidates[rng:NextInteger(1,#candidates)] end
        local nextCursor=data.nextPageCursor
        if type(nextCursor)~="string" or nextCursor=="" or nextCursor==cursor or seenCursors[nextCursor] then nextCursor=nil end
        if cursor then seenCursors[cursor]=true end
        cursor=nextCursor
        scanCursor=cursor
    until not cursor or pages>=CONFIG.MaxPages
    return nil,"No eligible public server found"
end

local function queueResume()
    if not CONFIG.AutoResume or queued then return end
    local queue=queue_on_teleport or (syn and syn.queue_on_teleport)
    if type(queue)~="function" or type(readfile)~="function" then log("Auto-resume unavailable."); return end
    local exists,source=pcall(readfile,CONFIG.LocalScriptFile)
    if not exists or type(source)~="string" or #source==0 then log("Auto-resume file missing."); return end
    local payload=("if not game:IsLoaded() then game.Loaded:Wait() end; local f,e=loadstring(readfile(%q)); if f then f() else warn(e) end"):format(CONFIG.LocalScriptFile)
    local ok=pcall(queue,payload)
    if ok then queued=true else log("Auto-resume queue failed.") end
end

connections[#connections+1]=TeleportService.TeleportInitFailed:Connect(function(player,result,message,placeId,options)
    if player~=me or not pending or placeId~=game.PlaceId then return end
    local ok,id=pcall(function() return options.ServerInstanceId end)
    if ok and type(id)=="string" and id~="" and id~=pending.id then return end
    pending.failure="Teleport failed: "..tostring(result)
end)
connections[#connections+1]=me.OnTeleport:Connect(function(teleportState)
    if pending and teleportState==Enum.TeleportState.Failed then pending.failure=pending.failure or "Teleport failed" end
end)

local function decisionStillValid(token)
    if not running or not token then return false end
    trigger()
    if token.kind=="movement" then return preferences.values.HopMovement and not CONFIG.DetectorShadow and detector:valid(token,os.clock()) end
    return DetectorHelpers.samePreference(token,state.HopDecision)
end
local function teleport(candidate,decision)
    if DetectorHelpers.shadowAll(VALIDATION,CONFIG.DryRun,state.DryRunUntil,os.clock()) then return "dryrun" end
    if not decisionStillValid(decision) then return "cancel" end
    if not running or not trigger() then return "cancel" end
    refreshSkipped()
    if not validServer(candidate) then return "rejected" end
    status("Selected public server with "..(candidate.maxPlayers-candidate.playing).." free slots")
    if CONFIG.DryRun then return "dryrun" end
    markVisited(candidate.id)
    queueResume()
    if not decisionStillValid(decision) then return "cancel" end
    local now=os.clock()
    skipCurrent(decision)
    saveSession()
    local attempt={id=candidate.id}
    pending=attempt
    local ok,err=pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId,candidate.id,me) end)
    if not ok then attempt.failure="Teleport call raised an error" end
    local deadline=os.clock()+CONFIG.TeleportTimeout
    while running and not attempt.failure and os.clock()<deadline do task.wait(0.25) end
    if attempt.failure then pending=nil end
    if not running then return "cancel" end
    if attempt.failure then log(attempt.failure); return "failed" end
    -- Timeout is ambiguous: never fire a second teleport over a potentially active one.
    return "timeout"
end

local function runEpisode()
    local attempts=0
    local decision=state.HopDecision
    for scan=1,CONFIG.MaxScansPerEpisode do
        if not decisionStillValid(decision) then return "cancel" end
        local reason=trigger()
        if not running or not reason then return "cancel" end
        log("Detected "..reason.." | scan "..scan)
        state.Status=reason.." ("..scan.."/"..CONFIG.MaxScansPerEpisode..")"
        local candidate,err,kind=findServer()
        if kind=="cancel" then return "cancel" end
        if kind=="auth" or kind=="rate" then return tostring(err),kind end
        if candidate then
            attempts=attempts+1
            local result=teleport(candidate,decision)
            if result=="cancel" or result=="dryrun" or result=="timeout" then return result end
            if attempts>=CONFIG.MaxTeleportAttempts then return "Teleport attempt limit reached" end
        else log(err or "No eligible candidate") end
        if scan<CONFIG.MaxScansPerEpisode and not waitRunning(CONFIG.ScanCooldown) then return "cancel" end
    end
    return "Scan limit reached; no teleport pending"
end
local function check()
    if not running then return end
    if pending and not busy then
        if not pending.failure then return end
        log(pending.failure)
        pending=nil
        retryAt=os.clock()+10
        status("Late teleport failure, retrying")
    end
    local active=trigger()
    state.Active=active~=nil
    if not active then
        if not busy then suspended=false; episodes=0; retryAt=0; state.Status="Monitoring" end
        return
    end
    if suspended and os.clock()>=retryAt and not CONFIG.DryRun then suspended=false end
    if DetectorHelpers.shadowAll(VALIDATION,CONFIG.DryRun,state.DryRunUntil,os.clock()) then
        state.ShadowDecision=state.HopDecision
        if state.HopDecision and state.HopDecision.kind=="movement" then state.DryRunConfirmed=state.Suspect end
        return
    end
    if busy or pending or suspended or os.clock()<math.max(retryAt,rateUntil) then return end
    episodes=episodes+1
    busy=true
    task.spawn(function()
        local ok,outcome,kind=pcall(runEpisode)
        busy=false
        if not running then return end
        if not ok then outcome="Unexpected scan error" end
        if outcome=="timeout" then
            status("Waiting for teleport confirmation")
            return
        end
        if not trigger() or outcome=="cancel" then
            episodes=0
            status("Monitoring")
        elseif kind=="rate" then
            retryAt=rateUntil
            status(outcome)
        elseif kind=="auth" or outcome=="dryrun" or pending then
            suspended=true
            retryAt=os.clock()+300
            status(outcome.." | paused")
        else
            retryAt=math.max(rateUntil,os.clock()+30*2^math.min(episodes-1,3))
            status(outcome.." | retry in "..math.ceil(retryAt-os.clock()).."s")
        end
    end)
end
connections[#connections+1]=Players.PlayerAdded:Connect(check)
connections[#connections+1]=Players.PlayerRemoving:Connect(function() task.defer(check) end)
-- Resolve names in the background; exact names remain active if a lookup fails.
task.spawn(function()
    if VALIDATION then return end
    for _,name in ipairs(NAMES) do
        if not running then return end
        local ok,id=pcall(function() return Players:GetUserIdFromNameAsync(name) end)
        if running and ok and type(id)=="number" and id>0 then blockedIds[id]=true; check() end
        if not waitRunning(0.3,true) then return end
    end
end)
if not VALIDATION then
    connections[#connections+1]=me.Idled:Connect(function()
        if not running or not CONFIG.AntiIdle then return end
        local ok=pcall(function()
            local user=game:GetService("VirtualUser")
            user:CaptureController()
            user:ClickButton2(Vector2.new(0,0),workspace.CurrentCamera.CFrame)
        end)
        idleStatus=ok and "input sent" or "unavailable"
        log("Idle handler: "..idleStatus)
    end)
end

task.spawn(function()
    if VALIDATION then return end
    local parent=me:WaitForChild("PlayerGui",15)
    if not parent or not running then return end
    gui=Instance.new("ScreenGui")
    gui.Name="MM2Monitor"
    gui.ResetOnSpawn=false
    gui.ScreenInsets=Enum.ScreenInsets.None
    gui.DisplayOrder=1000000
    gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
    local input=game:GetService("UserInputService")
    local guiService=game:GetService("GuiService")
    local rgb=Color3.fromRGB
    -- Black screen, greys for structure, colour only where it means something.
    local C={
        black=rgb(0,0,0), text=rgb(232,232,235), dim=rgb(138,138,145), faint=rgb(82,82,88),
        floor=rgb(36,37,42), yard=rgb(21,22,25), stair=rgb(54,56,63), wall=rgb(146,150,160), outline=rgb(216,218,225),
        ring=rgb(245,245,247),
        amber=rgb(240,184,90), red=rgb(236,104,98),
    }
    -- The game's own HUD icons (MainGUI.Game.CoinBags), already loaded on every client.
    local ICON={SnowToken="rbxassetid://4521639303",Coin="rbxassetid://3150319038"}
    local function face(weight)
        local ok,f=pcall(Font.new,"rbxasset://fonts/families/BuilderSans.json",weight)
        if ok and f then return f end
        return Font.fromEnum(Enum.Font.Gotham)
    end
    local F={reg=face(Enum.FontWeight.Regular),med=face(Enum.FontWeight.Medium),bold=face(Enum.FontWeight.Bold)}
    local RIGHT,CENTER=Enum.TextXAlignment.Right,Enum.TextXAlignment.Center
    local function box(p,name,x,y,w,h,color,radius,kind)
        local o=Instance.new(kind or "Frame")
        o.Name=name
        o.Position=UDim2.fromOffset(x,y)
        o.Size=UDim2.fromOffset(w,h)
        o.BackgroundColor3=color or C.black
        o.BorderSizePixel=0
        if radius then
            local corner=Instance.new("UICorner")
            corner.CornerRadius=UDim.new(0,radius)
            corner.Parent=o
        end
        o.Parent=p
        return o
    end
    local function text(p,name,value,x,y,w,h,size,color,font,align)
        local l=box(p,name,x,y,w,h,nil,nil,"TextLabel")
        l.BackgroundTransparency=1
        l.FontFace=font or F.reg
        l.TextSize=size
        l.TextColor3=color or C.text
        l.TextXAlignment=align or Enum.TextXAlignment.Left
        l.TextTruncate=Enum.TextTruncate.AtEnd
        l.Text=value
        return l
    end
    local function link(p,name,value,w)
        local b=box(p,name,0,0,w,30,nil,nil,"TextButton")
        b.BackgroundTransparency=1
        b.AutoButtonColor=false
        b.FontFace=F.med
        b.TextSize=14
        b.TextColor3=C.dim
        b.Text=value
        return b
    end
    local function icon(p,name,img,size)
        local i=box(p,name,0,0,size,size,nil,nil,"ImageLabel")
        i.BackgroundTransparency=1
        i.Image=img
        i.ScaleType=Enum.ScaleType.Fit
        return i
    end
    local function group(n)
        local s=tostring(math.floor(n+.5))
        local out=s:reverse():gsub("(%d%d%d)","%1,"):reverse()
        return (out:gsub("^,",""))
    end

    local black=box(gui,"Blackout",0,0,0,0)
    black.Size=UDim2.fromScale(1,1)
    black.Active=true
    -- The black screen is four panels around an optional "window". With no window
    -- the first panel covers everything; during a review the window lets the live
    -- 3D view of the flagged player show through in one corner only.
    black.BackgroundTransparency=1
    local masks={}
    for i=1,4 do masks[i]=box(black,"Mask"..i,0,0,0,0,C.black) end
    local function setHole(x,y,w,h)
        if not x then
            masks[1].Position,masks[1].Size=UDim2.new(),UDim2.fromScale(1,1)
            for i=2,4 do masks[i].Size=UDim2.new() end
            return
        end
        masks[1].Position,masks[1].Size=UDim2.new(),UDim2.new(1,0,0,y)
        masks[2].Position,masks[2].Size=UDim2.fromOffset(0,y+h),UDim2.new(1,0,1,-(y+h))
        masks[3].Position,masks[3].Size=UDim2.fromOffset(0,y),UDim2.fromOffset(x,h)
        masks[4].Position,masks[4].Size=UDim2.fromOffset(x+w,y),UDim2.new(1,-(x+w),0,h)
    end
    setHole()
    -- Top band, beside the Roblox buttons: map name and level on the left,
    -- status, clock and Hide on the right.
    local head=box(black,"Header",0,0,0,0)
    head.BackgroundTransparency=1
    local title=text(head,"MapName","Lobby",0,0,260,30,17,C.text,F.bold)
    local floorButton=link(head,"Floor","All floors",110)
    floorButton.TextXAlignment=Enum.TextXAlignment.Left
    local statusLine=text(head,"Status","",0,0,300,30,14,C.dim,F.med,RIGHT)
    local roundLine=text(head,"Round","",0,0,320,30,14,C.text,F.med)
    local clock=text(head,"Time","",0,0,70,30,14,C.dim,F.med,RIGHT)
    local close=link(head,"Hide","Hide  F8",72)

    local chart=box(black,"Chart",0,0,0,0)
    chart.BackgroundTransparency=1
    chart.ClipsDescendants=true
    -- Outdoor ground under tokens that lie outside the building; sits below the plan.
    local yard=box(chart,"Outdoor",0,0,0,0)
    yard.BackgroundTransparency=1
    yard.Size=UDim2.fromScale(1,1)
    local lines=box(chart,"Architecture",0,0,0,0)
    lines.BackgroundTransparency=1
    lines.Size=UDim2.fromScale(1,1)
    local dots=box(chart,"Pickups",0,0,0,0)
    dots.BackgroundTransparency=1
    dots.Size=UDim2.fromScale(1,1)
    -- You: avatar headshot in a white ring; only the heading tick turns.
    local marker=box(chart,"Player",0,0,30,30)
    marker.BackgroundTransparency=1
    marker.AnchorPoint=Vector2.new(.5,.5)
    marker.Visible=false
    local heading=box(marker,"Heading",0,0,30,30)
    heading.BackgroundTransparency=1
    box(heading,"Tick",13,-7,4,10,C.ring,2)
    local avatar=box(marker,"Avatar",2,2,26,26,rgb(30,30,33),13,"ImageLabel")
    avatar.Image="rbxthumb://type=AvatarHeadShot&id="..me.UserId.."&w=48&h=48"
    avatar.ScaleType=Enum.ScaleType.Crop
    local ring=Instance.new("UIStroke")
    ring.Color=C.ring
    ring.Thickness=2
    ring.Parent=avatar
    -- Off the map (parked above or below it, or outside it): the marker stays at your
    -- last spot on the map, dimmed, with a small label.
    local offTag=text(marker,"OffMap","Off map",-25,33,80,14,11,C.dim,F.med,CENTER)
    offTag.Visible=false
    local lastSpot,markerOff=nil,false
    local waitTitle=text(chart,"Waiting","Between rounds",0,0,400,28,20,C.dim,F.bold,CENTER)
    waitTitle.AnchorPoint=Vector2.new(.5,1)
    local waitNote=text(chart,"WaitingNote","",0,0,400,22,14,C.faint,F.med,CENTER)
    waitNote.AnchorPoint=Vector2.new(.5,0)

    -- Bottom band: earnings per currency, then how the estimate was formed.
    local foot=box(black,"Earnings",0,0,0,0)
    foot.BackgroundTransparency=1
    local rows={}
    for i,kind in ipairs({"SnowToken"}) do
        local r={}
        r.icon=icon(foot,kind.."Icon",ICON[kind],22)
        r.hour=text(foot,kind.."Hour","--",0,0,120,26,20,C.text,F.bold)
        r.hourUnit=text(foot,kind.."HourUnit","/ hr",0,0,40,26,14,C.dim,F.med)
        r.day=text(foot,kind.."Day","--",0,0,120,26,20,C.text,F.bold)
        r.dayUnit=text(foot,kind.."DayUnit","/ day",0,0,44,26,14,C.dim,F.med)
        rows[i]=r
    end
    local basis=text(foot,"Basis","",0,0,400,22,13,C.faint,F.med,RIGHT)
    local session=text(foot,"Session","",0,0,400,22,13,C.faint,F.med,RIGHT)

    local launch=box(gui,"Open",0,0,96,30,C.black,8,"TextButton")
    launch.FontFace=F.med
    launch.TextSize=14
    launch.TextColor3=C.text
    launch.Text="Map  F8"
    launch.Visible=false

    local CW,CH=600,360
    local specW=0 -- width taken by the spectate window, so the plan never sits under it
    local toastHolder,specPanel
    local redraw
    local function layout()
        local size=black.AbsoluteSize
        local top,left,right=0,0,size.X
        local ok,rect=pcall(function() return guiService.TopbarInset end)
        if ok and typeof(rect)=="Rect" and rect.Height>0 then
            top,left,right=rect.Max.Y,rect.Min.X,math.max(rect.Max.X,rect.Min.X+200)
        else
            local got,inset=pcall(function() return guiService:GetGuiInset() end)
            top=got and inset and inset.Y or 0
        end
        top=math.max(top,44)
        local hw=right-left-16
        local y=math.floor((top-30)/2)
        head.Position=UDim2.fromOffset(left+8,0)
        head.Size=UDim2.fromOffset(hw,top)
        title.Position=UDim2.fromOffset(4,y)
        title.Size=UDim2.fromOffset(260,30) -- measure at full width, then trim
        local tw=math.min(260,title.TextBounds.X+4)
        title.Size=UDim2.fromOffset(tw,30)
        floorButton.Position=UDim2.fromOffset(4+tw+12,y)
        close.Position=UDim2.fromOffset(hw-72,y)
        clock.Position=UDim2.fromOffset(hw-72-8-70,y)
        local sx=4+tw+12+(floorButton.Visible and 120 or 0)
        local room=math.max(0,hw-72-8-70-12-sx)
        local rw=math.min(340,math.floor(room*.6))
        roundLine.Position=UDim2.fromOffset(sx,y)
        roundLine.Size=UDim2.fromOffset(rw,30)
        statusLine.Position=UDim2.fromOffset(sx+rw+12,y)
        statusLine.Size=UDim2.fromOffset(math.max(0,room-rw-12),30)
        local footH=64
        local w,h=size.X-32-specW,size.Y-top-footH-8
        chart.Position=UDim2.fromOffset(16,top+4)
        chart.Size=UDim2.fromOffset(w,h)
        waitTitle.Position=UDim2.fromOffset(w/2,h/2)
        waitNote.Position=UDim2.fromOffset(w/2,h/2+6)
        foot.Position=UDim2.fromOffset(20,size.Y-footH)
        foot.Size=UDim2.fromOffset(size.X-40,footH-10)
        local x=0
        for i,r in ipairs(rows) do
            local ry=(i-1)*27+13 -- one row, centred against the two caption lines
            r.icon.Position=UDim2.fromOffset(0,ry+2)
            r.hour.Position=UDim2.fromOffset(30,ry)
            r.hour.Size=UDim2.fromOffset(200,26) -- measure untrimmed, then fit
            r.hour.Size=UDim2.fromOffset(r.hour.TextBounds.X+2,26)
            r.hourUnit.Position=UDim2.fromOffset(30+r.hour.TextBounds.X+6,ry+2)
            r.day.Position=UDim2.fromOffset(30+r.hour.TextBounds.X+60,ry)
            r.day.Size=UDim2.fromOffset(200,26)
            r.day.Size=UDim2.fromOffset(r.day.TextBounds.X+2,26)
            r.dayUnit.Position=UDim2.fromOffset(30+r.hour.TextBounds.X+60+r.day.TextBounds.X+6,ry+2)
            x=math.max(x,30+r.hour.TextBounds.X+60+r.day.TextBounds.X+54)
        end
        local bw=math.max(0,size.X-40-x-16)
        basis.Position=UDim2.fromOffset(size.X-40-bw,4)
        basis.Size=UDim2.fromOffset(bw,22)
        session.Position=UDim2.fromOffset(size.X-40-bw,28)
        session.Size=UDim2.fromOffset(bw,22)
        launch.Position=UDim2.fromOffset(size.X-108,top+8)
        if toastHolder then
            toastHolder.Position=UDim2.fromOffset(size.X-16,top+8)
            toastHolder.Size=UDim2.fromOffset(300,math.max(0,size.Y-top-90))
        end
        if specPanel then specPanel.Target=Vector2.new(size.X-16-specPanel.W,size.Y-footH-6-specPanel.H) end
        if w~=CW or h~=CH then
            CW,CH=w,h
            if redraw then redraw() end
        end
    end
    gui.Parent=parent
    black:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    pcall(function()
        connections[#connections+1]=guiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout)
    end)

    local function apply()
        launch.Visible=false -- v6: the hub Floor Plan option replaces this button
        -- Nothing in the 3D view shows behind the black screen, so skip drawing it.
        set3D(not CONFIG.Pause3D or not black.Visible or (specPanel~=nil and specPanel.Active))
    end
    local function toggle()
        black.Visible=not black.Visible
        apply()
        if state.MapToggled then pcall(state.MapToggled,black.Visible) end
    end
    close.Activated:Connect(toggle)
    launch.Activated:Connect(toggle)
    connections[#connections+1]=input.InputBegan:Connect(function(e)
        if e.KeyCode==Enum.KeyCode.F8 and not input:GetFocusedTextBox() then toggle() end
    end)

    -- Line work is cached per round; pickups and the marker move separately.
    local current,base,partsChanged,rebuilt=nil,nil,0,0
    local levels,selected={},nil
    local cx,cz,zoom,drawn,turn=0,0,1,0,false
    local function project(v)
        local dx,dz=(v.X-cx)*zoom,(v.Z-cz)*zoom
        -- A tall map is turned a quarter clockwise to fill a wide window.
        if turn then return CW/2-dz,CH/2+dx end
        return CW/2+dx,CH/2+dz
    end
    local function onFloor(y)
        if not selected then return true end
        local nearest=levels[1]
        for _,h in ipairs(levels) do
            if math.abs(y-h)<math.abs(y-nearest) then nearest=h end
        end
        return nearest==selected
    end
    local function addLevel(y)
        for _,h in ipairs(levels) do if math.abs(h-y)<9 then return false end end
        if #levels>=7 then return false end
        levels[#levels+1]=y
        table.sort(levels)
        return true
    end
    -- The plan is built in the background over several frames into a detached folder,
    -- then swapped in at once: no hitch at round start, no half-drawn frames. A newer
    -- request (map change, resize, floor toggle) supersedes one still being built.
    local drawGen,afterCommit=0,nil
    local planGrid=nil -- the committed plan's footprint grid, for the outdoor layer
    local function commit(a,b,c,d) cx,cz,zoom,turn=a,b,c,d end
    local function build(gen)
        local CW,CH=CW,CH
        local sheet=Instance.new("Folder")
        sheet.Name="Sheet"
        local work,spent=os.clock(),0
        local function breathe()
            spent=spent+(os.clock()-work)
            task.wait()
            work=os.clock()
            if gen~=drawGen or not running then sheet:Destroy(); return false end
            return true
        end
        local function empty()
            sheet:Destroy()
            if gen~=drawGen then return end
            lines:ClearAllChildren()
            zoom,drawn,planGrid=0,0,nil
            if afterCommit then afterCommit() end
        end
        if not base then return empty() end
        local walls,floors={},{}
        local left,right,top,bottom=math.huge,-math.huge,math.huge,-math.huge
        -- Playable volume from the map's own spawns and pickups. Exterior scenery,
        -- roofs, catwalks and boundary walls fall outside it and are not drawn.
        local px0,px1,pz0,pz1,py0,py1=math.huge,-math.huge,math.huge,-math.huge,math.huge,-math.huge
        local function grow(v)
            px0,px1=math.min(px0,v.X),math.max(px1,v.X)
            pz0,pz1=math.min(pz0,v.Z),math.max(pz1,v.Z)
            py0,py1=math.min(py0,v.Y),math.max(py1,v.Y)
        end
        for _,folder in ipairs({current and current:FindFirstChild("Spawns"),current and current:FindFirstChild("CoinContainer")}) do
            for _,p in ipairs(folder and folder:GetDescendants() or {}) do
                if p:IsA("BasePart") then grow(p.Position) end
            end
        end
        local bounded=px0<=px1
        -- Real floor heights: cast down from every spawn and pickup onto the map.
        -- A flat piece counts as floor when its top sits on one of these heights,
        -- however thick it is; desk and crate tops sit higher and are left out.
        local floorTops={}
        do
            local ray=RaycastParams.new()
            ray.FilterType=Enum.RaycastFilterType.Include
            ray.FilterDescendantsInstances={base}
            local samples=0
            for _,folder in ipairs({current and current:FindFirstChild("Spawns"),current and current:FindFirstChild("CoinContainer")}) do
                for _,p in ipairs(folder and folder:GetDescendants() or {}) do
                    if p:IsA("BasePart") and samples<120 then
                        samples=samples+1
                        local hit=workspace:Raycast(p.Position+Vector3.new(0,1,0),Vector3.new(0,-14,0),ray)
                        if hit and math.abs(hit.Normal.Y)>.9 then
                            local y,known=hit.Position.Y,false
                            for _,f in ipairs(floorTops) do if math.abs(f-y)<1 then known=true break end end
                            if not known then floorTops[#floorTops+1]=y end
                        end
                    end
                end
            end
        end
        local function onFloorTop(y)
            for _,f in ipairs(floorTops) do if math.abs(f-y)<=1.2 then return true end end
            return false
        end
        local reach=bounded and math.max(px1-px0,pz1-pz0)*1.15+40 or math.huge
        local list=base:GetDescendants()
        if base:IsA("BasePart") then table.insert(list,base) end
        for idx,p in ipairs(list) do
            if idx%2000==0 and not breathe() then return end
            local inside=p:IsA("BasePart") and p.CanCollide and p.Transparency<0.97
                and not p:IsA("WedgePart") and not p:IsA("CornerWedgePart")
            if inside and bounded then
                local v=p.Position
                inside=v.X>=px0-20 and v.X<=px1+20 and v.Z>=pz0-20 and v.Z<=pz1+20
                    and v.Y>=py0-30 and v.Y<=py1+20
            end
            if inside then
                local c,z=p.CFrame,p.Size
                local a,b,u=c.RightVector*z.X,c.LookVector*z.Z,c.UpVector*z.Y
                if math.abs(c.RightVector.Y)>.92 then a,u=u,a
                elseif math.abs(c.LookVector.Y)>.92 then b,u=u,b end
                if a.Magnitude<b.Magnitude then a,b=b,a end
                local w,h,height=a.Magnitude,b.Magnitude,math.abs(u.Y)
                local wall=height>=5 and w>=5 and h<=7 -- shorter pieces are crates and shelves
                local ground
                if #floorTops>0 then
                    ground=w>=4 and h>=3 and onFloorTop(p.Position.Y+height/2)
                else
                    ground=height<=3 and w>=7 and h>=5 -- fallback before anything has spawned
                end
                if ground then wall=false end
                local pos=p.Position
                if bounded then
                    -- Floors: top surface within the levels people stand on (spawns and
                    -- pickups sit about 3 studs above it). Walls: must cross that band.
                    local topY,bottomY=pos.Y+height/2,pos.Y-height/2
                    if ground and (topY<py0-10 or topY>py1+2) then ground=false end
                    if wall and (bottomY>py1+4 or topY<py0-4) then wall=false end
                    if w>reach then wall,ground=false,false end
                end
                if (wall or ground) and w<=380 and h<=320 and math.abs(a.Y)<2 then
                    local g=wall and walls or floors
                    g[#g+1]={p=pos,w=w,h=h,rot=math.deg(math.atan2(a.Z,a.X)),
                        dx=(math.abs(a.X)+math.abs(b.X))/2,dz=(math.abs(a.Z)+math.abs(b.Z))/2,
                        sel=not selected or (wall and math.abs(pos.Y-selected)<=height/2+2) or (ground and math.abs(pos.Y+height/2-selected)<=6)}
                end
            end
        end
        list=nil
        -- Stairs: a run of four or more short, parallel pieces stepping side by side.
        -- Each run is drawn as one shaded block instead of a stack of lines.
        local stairs={}
        do
            local used={}
            local function parallel(r1,r2)
                local d=math.abs((r1-r2)%180)
                return d<=4 or d>=176
            end
            for i,q in ipairs(walls) do
                if not used[i] and q.w<=26 then
                    local r=math.rad(q.rot)
                    local ax,az=math.cos(r),math.sin(r)
                    local run,k={i},1
                    used[i]=true
                    while k<=#run do
                        local s=walls[run[k]]
                        for j,o in ipairs(walls) do
                            if not used[j] and parallel(o.rot,q.rot) and math.abs(o.w-q.w)<=math.max(q.w*.35,2) then
                                local ex,ez=o.p.X-s.p.X,o.p.Z-s.p.Z
                                local along,across=ex*ax+ez*az,-ex*az+ez*ax
                                if math.abs(across)<=4.5 and math.abs(along)<=q.w*.35 and math.abs(o.p.Y-s.p.Y)<=6 then
                                    used[j]=true
                                    run[#run+1]=j
                                end
                            end
                        end
                        k=k+1
                    end
                    if #run>=4 then
                        local a0,a1,c0,c1,ys,sel=math.huge,-math.huge,math.huge,-math.huge,0,false
                        for _,j in ipairs(run) do
                            local o=walls[j]
                            local along,across=o.p.X*ax+o.p.Z*az,-o.p.X*az+o.p.Z*ax
                            a0,a1=math.min(a0,along-o.w/2),math.max(a1,along+o.w/2)
                            c0,c1=math.min(c0,across-o.h/2),math.max(c1,across+o.h/2)
                            ys=ys+o.p.Y
                            sel=sel or o.sel
                            walls[j]=false
                        end
                        local ma,mc=(a0+a1)/2,(c0+c1)/2
                        local w,h=a1-a0,c1-c0
                        stairs[#stairs+1]={p=Vector3.new(ma*ax-mc*az,ys/#run,ma*az+mc*ax),w=w,h=h,rot=q.rot,
                            dx=(math.abs(ax)*w+math.abs(az)*h)/2,dz=(math.abs(az)*w+math.abs(ax)*h)/2,sel=sel}
                    else
                        for n=2,#run do used[run[n]]=nil end
                    end
                end
            end
            local kept={}
            for _,q in ipairs(walls) do if q then kept[#kept+1]=q end end
            walls=kept
        end
        -- Stray lines: a wall whose middle is not over any floor is a railing, fence or
        -- outside trim. Skipped when floors were not found well enough to judge by.
        if #floors>=8 then
            local function overFloor(q)
                for _,f in ipairs(floors) do
                    local r=math.rad(f.rot)
                    local ex,ez=q.p.X-f.p.X,q.p.Z-f.p.Z
                    if math.abs(ex*math.cos(r)+ez*math.sin(r))<=f.w/2+3
                        and math.abs(-ex*math.sin(r)+ez*math.cos(r))<=f.h/2+3 then return true end
                end
                return false
            end
            local kept={}
            for _,q in ipairs(walls) do if overFloor(q) then kept[#kept+1]=q end end
            if #kept>=#walls*.65 then walls=kept end
        end
        for _,g in ipairs({floors,stairs,walls}) do
            for _,q in ipairs(g) do
                left,right=math.min(left,q.p.X-q.dx),math.max(right,q.p.X+q.dx)
                top,bottom=math.min(top,q.p.Z-q.dz),math.max(bottom,q.p.Z+q.dz)
            end
        end
        local function only(g)
            local out={}
            for _,q in ipairs(g) do if q.sel then out[#out+1]=q end end
            return out
        end
        floors,stairs,walls=only(floors),only(stairs),only(walls)
        if right<=left or bottom<=top or CW<40 or CH<40 then return empty() end
        -- The new view is kept local until the finished plan is swapped in, so icons and
        -- the marker keep using the old one meanwhile.
        local cx,cz=(left+right)/2,(top+bottom)/2
        local spanX,spanZ=right-left,bottom-top
        local flat=math.min((CW-40)/spanX,(CH-40)/spanZ)
        local turned=math.min((CW-40)/spanZ,(CH-40)/spanX)
        local turn=turned>flat*1.15
        local zoom=turn and turned or flat
        local function project(v)
            local dx,dz=(v.X-cx)*zoom,(v.Z-cz)*zoom
            if turn then return CW/2-dz,CH/2+dx end
            return CW/2+dx,CH/2+dz
        end
        -- The plan is drawn like an architect's sheet: one filled footprint with a single
        -- clean outline, interior walls trimmed to it, stairs as blocks, no furniture.
        -- The footprint is worked out on a screen-pixel grid so every edge is pixel-sharp.
        -- The grid covers only the map's own area (plus a margin), not the whole window.
        local sx0,sy0=project(Vector3.new(left,0,top))
        local sx1,sy1=project(Vector3.new(right,0,bottom))
        local mapW,mapH=math.abs(sx1-sx0),math.abs(sy1-sy0)
        local ppc=math.max(3,math.ceil(math.sqrt(mapW*mapH/70000)))
        local OX=math.floor(math.min(sx0,sx1))-8*ppc
        local OY=math.floor(math.min(sy0,sy1))-8*ppc
        local GW,GH=math.ceil(mapW/ppc)+17,math.ceil(mapH/ppc)+17
        local N=GW*GH
        local function grid() return table.create(N,0) end
        -- Positions inside this function are grid-local: screen minus (OX,OY).
        local function frame(q)
            local x,y=project(q.p)
            local r=math.rad(q.rot+(turn and 90 or 0))
            return x-OX,y-OY,math.cos(r),math.sin(r)
        end
        local function stamp(m,q,grow)
            local x,y,ax,ay=frame(q)
            local hw,hh=q.w*zoom/2+grow,q.h*zoom/2+grow
            local ex,ey=math.abs(ax)*hw+math.abs(ay)*hh,math.abs(ay)*hw+math.abs(ax)*hh
            local i0,i1=math.max(0,math.floor((x-ex)/ppc)),math.min(GW-1,math.ceil((x+ex)/ppc))
            local j0,j1=math.max(0,math.floor((y-ey)/ppc)),math.min(GH-1,math.ceil((y+ey)/ppc))
            for j=j0,j1 do
                local dy,row=(j+.5)*ppc-y,j*GW+1
                for i=i0,i1 do
                    local dx=(i+.5)*ppc-x
                    if math.abs(dx*ax+dy*ay)<=hw and math.abs(dy*ax-dx*ay)<=hh then m[row+i]=1 end
                end
            end
        end
        -- val=1 grows filled cells by r (dilate); val=0 grows empty cells (erode).
        local function spread(src,r,val)
            if r<=0 then return src end
            local tmp,out,other=grid(),grid(),1-val
            for j=0,GH-1 do
                local row=j*GW+1
                for i=0,GW-1 do
                    local v=other
                    for k=math.max(0,i-r),math.min(GW-1,i+r) do
                        if src[row+k]==val then v=val break end
                    end
                    tmp[row+i]=v
                end
            end
            for j=0,GH-1 do
                local row=j*GW+1
                for i=0,GW-1 do
                    local v=other
                    for k=math.max(0,j-r),math.min(GH-1,j+r) do
                        if tmp[k*GW+1+i]==val then v=val break end
                    end
                    out[row+i]=v
                end
            end
            return out
        end
        -- Flood from the edge of the sheet through empty cells: whatever it cannot
        -- reach is inside the building, enclosed rooms and courtyards included.
        local function outside(block)
            local ext,q,h=grid(),{},1
            local function push(k)
                if block[k]==0 and ext[k]==0 then ext[k]=1; q[#q+1]=k end
            end
            for i=0,GW-1 do push(i+1); push((GH-1)*GW+i+1) end
            for j=0,GH-1 do push(j*GW+1); push(j*GW+GW) end
            while h<=#q do
                local k=q[h]; h=h+1
                local i=(k-1)%GW
                if i>0 then push(k-1) end
                if i<GW-1 then push(k+1) end
                if k>GW then push(k-GW) end
                if k<=N-GW then push(k+GW) end
            end
            return ext
        end
        -- Drop specks: pieces under 3% of the main building.
        local function dropSpecks(m)
            local label,sizes,big=grid(),{},0
            for s=1,N do
                if m[s]==1 and label[s]==0 then
                    local n=#sizes+1
                    local q,h={s},1
                    label[s]=n
                    while h<=#q do
                        local k=q[h]; h=h+1
                        local i=(k-1)%GW
                        local a,b,c,d=i>0 and k-1,i<GW-1 and k+1,k>GW and k-GW,k<=N-GW and k+GW
                        if a and m[a]==1 and label[a]==0 then label[a]=n; q[#q+1]=a end
                        if b and m[b]==1 and label[b]==0 then label[b]=n; q[#q+1]=b end
                        if c and m[c]==1 and label[c]==0 then label[c]=n; q[#q+1]=c end
                        if d and m[d]==1 and label[d]==0 then label[d]=n; q[#q+1]=d end
                    end
                    sizes[n]=#q
                    big=math.max(big,#q)
                end
            end
            for s=1,N do
                local n=label[s]
                if n>0 and sizes[n]<big*.03 then m[s]=0 end
            end
        end
        local rc=math.max(1,math.ceil(2*zoom/ppc))                       -- joins floor pieces up to ~4 studs apart
        local ro=math.clamp(math.ceil((1.5*zoom+ppc)/(2*ppc)),1,2)        -- strips railings and wall ends poking out
        local re=math.max(1,math.ceil(2*zoom/ppc))                       -- band along the outline that it already draws
        local block=grid()
        for _,q in ipairs(floors) do stamp(block,q,0) end
        for _,q in ipairs(stairs) do stamp(block,q,0) end
        block=spread(spread(block,rc,1),rc,0)
        if not breathe() then return end
        for _,q in ipairs(walls) do stamp(block,q,ppc*.5) end
        local ext=outside(block)
        if not breathe() then return end
        block=nil
        local foot=grid()
        for k=1,N do foot[k]=1-ext[k] end
        ext=nil
        foot=spread(spread(foot,ro,0),ro,1)
        if not breathe() then return end
        -- Smooth small nicks and bumps out of the outline.
        foot=spread(spread(foot,2,1),2,0)
        if not breathe() then return end
        foot=spread(spread(foot,2,0),2,1)
        if not breathe() then return end
        -- Smoothing can pinch off a pocket inside the building: fill holes once more.
        do
            local ext2=outside(foot)
            for k=1,N do foot[k]=1-ext2[k] end
        end
        dropSpecks(foot)
        local inner=spread(foot,re,0)
        if not breathe() then return end
        local function at(m,x,y)
            local i,j=math.floor(x/ppc),math.floor(y/ppc)
            if i<0 or j<0 or i>=GW or j>=GH then return 0 end
            return m[j*GW+1+i]
        end
        local made=0
        -- Layers by ZIndex: 1 floor fill, 2 stairs, 3 walls, 4 outline.
        -- 1. Footprint fill: identical runs on consecutive rows merge into one rectangle.
        -- It is painted from the finished outline (step 4) so the two always agree.
        local function fillFrom(mask)
            local open={}
            for j=0,GH do
                local runs={}
                if j<GH then
                    local i,row=0,j*GW+1
                    while i<GW do
                        if mask[row+i]==1 then
                            local s=i
                            while i<GW and mask[row+i]==1 do i=i+1 end
                            runs[s*65536+i]={s,i}
                        else
                            i=i+1
                        end
                    end
                end
                for key,o in pairs(open) do
                    if not runs[key] then
                        local f=box(sheet,"Floor",OX+o[1]*ppc,OY+o[3]*ppc,(o[2]-o[1])*ppc,(j-o[3])*ppc,C.floor)
                        f.ZIndex=1
                        made=made+1
                        open[key]=nil
                    end
                end
                for key,r in pairs(runs) do
                    if not open[key] then open[key]={r[1],r[2],j} end
                end
            end
        end
        -- 2. Stairs: a shade lighter than the floor, hairline edge.
        for _,q in ipairs(stairs) do
            local x,y=project(q.p)
            if at(foot,x-OX,y-OY)==1 then
                local o=box(sheet,"Stair",math.floor(x+.5),math.floor(y+.5),math.floor(q.w*zoom+.5),math.floor(q.h*zoom+.5),C.stair)
                o.AnchorPoint=Vector2.new(.5,.5)
                o.Rotation=q.rot+(turn and 90 or 0)
                o.ZIndex=2
                local edge=Instance.new("UIStroke")
                edge.Color=C.wall
                edge.Transparency=.6
                edge.Thickness=1
                edge.Parent=o
                made=made+1
            end
        end
        -- 3. Interior walls: trimmed so they end exactly on the outline; walls that run
        -- along the outline are left to it. Doors, furniture and loose stubs are dropped.
        local segs={}
        for _,q in ipairs(walls) do
            local x,y,ax,ay=frame(q)
            local L=q.w*zoom
            local n=math.max(2,math.floor(L/(ppc*.5)))
            local first,last,deep=nil,nil,0
            for s=0,n do
                local t=-L/2+L*s/n
                local px,py=x+ax*t,y+ay*t
                if at(foot,px,py)==1 then first=first or t; last=t end
                if at(inner,px,py)==1 then deep=deep+1 end
            end
            if first and deep>=(n+1)*.35 then
                local pad=L/n/2
                local t0,t1=math.max(-L/2,first-pad),math.min(L/2,last+pad)
                local len=(t1-t0)/zoom
                local d=q.rot%90
                local skew=math.min(d,90-d)
                if len>=8 and not (skew>8 and len<40) then
                    local rot,mt=q.rot,(t0+t1)/2
                    local mx,my=x+ax*mt,y+ay*mt
                    if skew<=8 then
                        -- Near-straight walls are drawn dead straight.
                        rot=math.floor(q.rot/90+.5)*90
                        local r=math.rad(rot+(turn and 90 or 0))
                        ax,ay=math.floor(math.cos(r)+.5),math.floor(math.sin(r)+.5)
                    end
                    local h=(t1-t0)/2
                    segs[#segs+1]={x0=mx-ax*h,y0=my-ay*h,x1=mx+ax*h,y1=my+ay*h,len=len,rot=rot,ax=ax,ay=ay}
                end
            end
        end
        local function parallel(a,b)
            local d=math.abs((a.rot-b.rot)%180)
            return math.min(d,180-d)<=4
        end
        -- Offset of b's ends from a's line, and how much of b lies alongside a.
        local function beside(a,b)
            local o0=math.abs((b.x0-a.x0)*-a.ay+(b.y0-a.y0)*a.ax)
            local o1=math.abs((b.x1-a.x0)*-a.ay+(b.y1-a.y0)*a.ax)
            local L=a.len*zoom
            local u0=(b.x0-a.x0)*a.ax+(b.y0-a.y0)*a.ay
            local u1=(b.x1-a.x0)*a.ax+(b.y1-a.y0)*a.ay
            local lap=math.max(0,math.min(L,math.max(u0,u1))-math.max(0,math.min(u0,u1)))
            return math.max(o0,o1),lap/math.max(b.len*zoom,1e-6)
        end
        -- A wall built from two faces draws as one line: drop a piece lying along a longer one.
        table.sort(segs,function(a,b) return a.len>b.len end)
        do
            local out={}
            for _,s in ipairs(segs) do
                local dup=false
                for _,k in ipairs(out) do
                    if parallel(k,s) then
                        local off,lap=beside(k,s)
                        if off<=3*zoom and lap>=.6 then dup=true break end
                    end
                end
                if not dup then out[#out+1]=s end
            end
            segs=out
        end
        -- Interior walls are finished like a drafted plan: pieces on one line are joined,
        -- every end is carried to the wall or outline it nearly meets (no gaps short of a
        -- corner, no tails past one), and short pieces left floating are dropped.
        -- Straight walls are kept as H (horizontal) and V (vertical) runs: c is the line,
        -- a..b the extent, ja/jb whether each end is joined to something.
        local tol=2.5*zoom
        local H,V,diag={},{},{}
        for _,s in ipairs(segs) do
            if s.ay==0 and (s.ax==1 or s.ax==-1) then
                H[#H+1]={c=(s.y0+s.y1)/2,a=math.min(s.x0,s.x1),b=math.max(s.x0,s.x1)}
            elseif s.ax==0 and (s.ay==1 or s.ay==-1) then
                V[#V+1]={c=(s.x0+s.x1)/2,a=math.min(s.y0,s.y1),b=math.max(s.y0,s.y1)}
            else
                diag[#diag+1]=s
            end
        end
        -- 3a. Pieces on the same line with a gap under 2 studs become one wall.
        -- Doorways are wider than that and stay open.
        local function merge(L)
            local again=true
            while again do
                again=false
                for i=1,#L do
                    local p=L[i]
                    if p then
                        for j=i+1,#L do
                            local q=L[j]
                            if q and math.abs(p.c-q.c)<=zoom and q.a<=p.b+2*zoom and p.a<=q.b+2*zoom then
                                local lp,lq=p.b-p.a,q.b-q.a
                                p.c=(p.c*lp+q.c*lq)/math.max(lp+lq,1e-6)
                                p.a,p.b=math.min(p.a,q.a),math.max(p.b,q.b)
                                L[j]=false
                                again=true
                            end
                        end
                    end
                end
            end
            local out={}
            for _,p in ipairs(L) do if p then out[#out+1]=p end end
            return out
        end
        H,V=merge(H),merge(V)
        -- 3b. Ends that nearly meet a crossing wall land exactly on it; the crossing
        -- wall is lengthened too if it stopped just short.
        local function snap(L,M)
            for _,p in ipairs(L) do
                for _,e in ipairs({"a","b"}) do
                    local best,bd=nil,tol
                    for _,m in ipairs(M) do
                        if p.c>=m.a-tol and p.c<=m.b+tol then
                            local d=math.abs(m.c-p[e])
                            if d<=bd then best,bd=m,d end
                        end
                    end
                    if best then
                        p[e]=best.c
                        p["j"..e]=true
                        if p.c<best.a then best.a=p.c; best.ja=true
                        elseif p.c>best.b then best.b=p.c; best.jb=true end
                    end
                end
            end
        end
        snap(H,V)
        snap(V,H)
        -- 3c. Ends that stop just short of the outline are carried out to it.
        local function toOutline(p,horizontal)
            for _,e in ipairs({"a","b"}) do
                if not p["j"..e] then
                    local dir=e=="a" and -1 or 1
                    local step=ppc*.5
                    for k=0,math.ceil(tol/step) do
                        local v=p[e]+dir*k*step
                        local x,y=horizontal and v or p.c,horizontal and p.c or v
                        if at(foot,x,y)==0 then
                            p[e]=v-dir*step*.5
                            p["j"..e]=true
                            break
                        end
                    end
                end
            end
        end
        for _,p in ipairs(H) do toOutline(p,true) end
        for _,p in ipairs(V) do toOutline(p,false) end
        -- 3d. Draw. A joined end runs one pixel on so corners close; loose short pieces go.
        local kept=0
        local function lay(p,horizontal)
            local len=(p.b-p.a)/zoom
            if len<8 or (not p.ja and not p.jb and len<24) then return end
            local a0=math.floor(p.a+.5)-(p.ja and 1 or 0)
            local a1=math.floor(p.b+.5)+(p.jb and 1 or 0)
            local c=math.floor(p.c+.5)-1
            local o
            if horizontal then
                o=box(sheet,"Wall",OX+a0,OY+c,a1-a0,2,C.wall)
            else
                o=box(sheet,"Wall",OX+c,OY+a0,2,a1-a0,C.wall)
            end
            o.ZIndex=3
            made=made+1
            kept=kept+1
        end
        for _,p in ipairs(H) do lay(p,true) end
        for _,p in ipairs(V) do lay(p,false) end
        for _,s in ipairs(diag) do
            local mx,my=OX+(s.x0+s.x1)/2,OY+(s.y0+s.y1)/2
            local o=box(sheet,"Wall",math.floor(mx+.5),math.floor(my+.5),math.floor(s.len*zoom+.5),2,C.wall)
            o.ZIndex=3
            o.AnchorPoint=Vector2.new(.5,.5)
            o.Rotation=s.rot+(turn and 90 or 0)
            made=made+1
            kept=kept+1
        end
        if not breathe() then return end
        -- 4. Outline: the footprint's boundary traced as closed loops, then simplified.
        -- Angled and curved walls become one straight line instead of a pixel staircase;
        -- real steps in a straight wall stay square.
        local function cell(i,j)
            if i<0 or j<0 or i>=GW or j>=GH then return 0 end
            return foot[j*GW+1+i]
        end
        local VW=GW+1
        local outs={} -- corner -> list of next corners, walking with the footprint on the right
        local function link(i0,j0,i1,j1)
            local k=j0*VW+i0
            local l=outs[k]
            if not l then l={}; outs[k]=l end
            l[#l+1]=j1*VW+i1
        end
        for j=0,GH do
            for i=0,GW-1 do
                local below,above=cell(i,j),cell(i,j-1)
                if below==1 and above==0 then link(i,j,i+1,j)
                elseif above==1 and below==0 then link(i+1,j,i,j) end
            end
        end
        for i=0,GW do
            for j=0,GH-1 do
                local right,left=cell(i,j),cell(i-1,j)
                if left==1 and right==0 then link(i,j,i,j+1)
                elseif right==1 and left==0 then link(i,j+1,i,j) end
            end
        end
        local loops={}
        for start,l in pairs(outs) do
            while #l>0 do
                local pts={}
                local at0,dx,dy=start,nil,nil
                local guard=0
                repeat
                    local list=outs[at0]
                    if not list or #list==0 then break end
                    local pick=1
                    if #list>1 and dx then
                        -- At a corner where two loops touch, turn right to keep them apart.
                        local best=-1
                        for n,nk in ipairs(list) do
                            local ndx,ndy=nk%VW-at0%VW,math.floor(nk/VW)-math.floor(at0/VW)
                            local score=(ndx==-dy and ndy==dx) and 3 or (ndx==dx and ndy==dy) and 2 or 1
                            if score>best then best,pick=score,n end
                        end
                    end
                    local nk=table.remove(list,pick)
                    local ndx,ndy=nk%VW-at0%VW,math.floor(nk/VW)-math.floor(at0/VW)
                    if ndx~=dx or ndy~=dy then pts[#pts+1]={at0%VW,math.floor(at0/VW)} end
                    dx,dy,at0=ndx,ndy,nk
                    guard=guard+1
                until at0==start or guard>N*4
                if #pts>=3 then loops[#loops+1]=pts end
            end
        end
        local eps=1.1
        local function simplify(P)
            local n=#P
            local Q=table.clone(P)
            Q[n+1]=P[1]
            local keep={[1]=true,[n+1]=true}
            local far,fd=1,-1
            for k=2,n do
                local d=(Q[k][1]-Q[1][1])^2+(Q[k][2]-Q[1][2])^2
                if d>fd then far,fd=k,d end
            end
            keep[far]=true
            local function dp(a,b)
                if b-a<2 then return end
                local ax,ay,bx,by=Q[a][1],Q[a][2],Q[b][1],Q[b][2]
                local vx,vy=bx-ax,by-ay
                local L=math.sqrt(vx*vx+vy*vy)
                local worst,wi=-1,nil
                for k=a+1,b-1 do
                    local d=L>0 and math.abs((Q[k][1]-ax)*vy-(Q[k][2]-ay)*vx)/L
                        or math.sqrt((Q[k][1]-ax)^2+(Q[k][2]-ay)^2)
                    if d>worst then worst,wi=d,k end
                end
                if worst>eps then
                    keep[wi]=true
                    dp(a,wi); dp(wi,b)
                end
            end
            dp(1,far); dp(far,n+1)
            local out,prev={},1
            for k=2,n+1 do
                if keep[k] then
                    local vx,vy=Q[k][1]-Q[prev][1],Q[k][2]-Q[prev][2]
                    local ang=math.deg(math.atan2(math.abs(vy),math.abs(vx)))
                    local skew=math.min(ang,90-ang)
                    if k-prev>1 and skew>.5 and skew<20 then
                        -- A shallow slant would only be a straight wall with a step in it.
                        for m=prev,k-1 do out[#out+1]=Q[m] end
                    else
                        out[#out+1]=Q[prev]
                    end
                    prev=k
                end
            end
            return out
        end
        -- A jog of one or two cells between two edges running the same way is a
        -- rasterising step, not architecture: the shorter edge is slid into line.
        local function sgn(v) return v>0 and 1 or v<0 and -1 or 0 end
        local function straight(a,b) return a[1]==b[1] or a[2]==b[2] end
        local function cleanSteps(V)
            for _=1,400 do
                local n=#V
                if n<=4 then break end
                local fixed=false
                for k=1,n do
                    local iP,iA,iB,iQ=(k-2)%n+1,k,k%n+1,(k+1)%n+1
                    local P,A,B,Q=V[iP],V[iA],V[iB],V[iQ]
                    local jx,jy=B[1]-A[1],B[2]-A[2]
                    if math.abs(jx)+math.abs(jy)<=2 and straight(P,A) and straight(A,B) and straight(B,Q) then
                        local d1x,d1y=A[1]-P[1],A[2]-P[2]
                        local d2x,d2y=Q[1]-B[1],Q[2]-B[2]
                        if sgn(d1x)==sgn(d2x) and sgn(d1y)==sgn(d2y) then
                            if math.abs(d2x)+math.abs(d2y)<=math.abs(d1x)+math.abs(d1y) then
                                V[iQ]={Q[1]-jx,Q[2]-jy}
                            else
                                V[iP]={P[1]+jx,P[2]+jy}
                            end
                            table.remove(V,math.max(iA,iB))
                            table.remove(V,math.min(iA,iB))
                            fixed=true
                            break
                        end
                    end
                end
                if not fixed then break end
            end
            return V
        end
        if not breathe() then return end
        local polys={}
        for _,P in ipairs(loops) do polys[#polys+1]=cleanSteps(simplify(P)) end
        -- Paint the fill from the finished outline: a cell is floor when its centre is
        -- inside the polygons (even-odd), found row by row from the edge crossings.
        do
            local mask=grid()
            for j=0,GH-1 do
                local y=j+.5
                local xs={}
                for _,V in ipairs(polys) do
                    local n=#V
                    for k=1,n do
                        local a,b=V[k],V[k%n+1]
                        if (a[2]<=y)~=(b[2]<=y) then
                            xs[#xs+1]=a[1]+(y-a[2])*(b[1]-a[1])/(b[2]-a[2])
                        end
                    end
                end
                table.sort(xs)
                local row=j*GW+1
                for k=1,#xs-1,2 do
                    for i=math.max(0,math.ceil(xs[k]-.5)),math.min(GW-1,math.floor(xs[k+1]-.5)) do
                        mask[row+i]=1
                    end
                end
            end
            fillFrom(mask)
        end
        local T=2
        local edges=0
        for _,V in ipairs(polys) do
            for k=1,#V do
                local a,b=V[k],V[k%#V+1]
                local x0,y0,x1,y1=OX+a[1]*ppc,OY+a[2]*ppc,OX+b[1]*ppc,OY+b[2]*ppc
                local L=math.sqrt((x1-x0)^2+(y1-y0)^2)
                if L>0 then
                    local o=box(sheet,"Edge",(x0+x1)/2,(y0+y1)/2,L+T,T,C.outline)
                    o.ZIndex=4
                    o.AnchorPoint=Vector2.new(.5,.5)
                    o.Rotation=math.deg(math.atan2(y1-y0,x1-x0))
                    made=made+1
                    edges=edges+1
                end
            end
        end
        state.PlanEdges=edges
        local keptFoot=foot
        foot,inner=nil,nil
        spent=spent+(os.clock()-work)
        if gen~=drawGen or not running then sheet:Destroy(); return end
        lines:ClearAllChildren()
        sheet.Parent=lines
        commit(cx,cz,zoom,turn)
        planGrid={foot=keptFoot,GW=GW,GH=GH,ppc=ppc,OX=OX,OY=OY}
        drawn=made
        state.PlanParts=kept
        state.PlanStairs=#stairs
        state.PlanMs=math.floor(spent*1000)
        state.PlanItems=made
        rebuilt=os.clock()
        if afterCommit then afterCommit() end
    end
    local function draw()
        drawGen=drawGen+1
        rebuilt=os.clock() -- a build is under way; do not queue another for the same parts
        task.spawn(build,drawGen)
    end
    redraw=draw
    -- The lobby is a decorative set piece, not a floor plan: it is not drawn.
    local function activeMap()
        local map,geometry=MapResolver.resolve(workspace)
        return map,geometry
    end

    -- The bag the HUD shows names the round's currency. It hides while you are
    -- dead or between rounds, so keep the last one seen rather than guessing.
    local lastKind="SnowToken" -- snow tokens only
    local function activeKind()
        local container=descend(me,"PlayerGui","MainGUI","Game","CoinBags","Container")
        for _,kind in ipairs({"SnowToken"}) do
            local bag=container and container:FindFirstChild(kind)
            if bag and bag.Visible then lastKind=kind; break end
        end
        return lastKind
    end
    -- Outdoor ground. Tokens that land outside the building (Ski Lodge's snow, yards,
    -- paths) are remembered per map in MM2_Outdoor_v1.json. Around each one the real
    -- ground is found by raycasting the map and terrain on a ~2.5-stud lattice, and
    -- drawn as a faint surface under the plan. A revisited map shows it at once.
    local OUTDOOR_FILE="MM2_Outdoor_v1.json"
    local outdoor={}
    pcall(function()
        if isfile and isfile(OUTDOOR_FILE) then
            local t=HttpService:JSONDecode(readfile(OUTDOOR_FILE))
            if type(t)=="table" then outdoor=t end
        end
    end)
    local yardGen,yardDue=0,nil
    local function anchorsFor()
        local k=state.Map
        if not k or k=="Lobby" then return {} end
        outdoor[k]=outdoor[k] or {}
        return outdoor[k]
    end
    -- Outside the footprint by at least two cells.
    local function outsideFoot(v)
        local g=planGrid
        if not g then return false end
        local x,y=project(v)
        local i,j=math.floor((x-g.OX)/g.ppc),math.floor((y-g.OY)/g.ppc)
        for dj=-2,2 do
            for di=-2,2 do
                local ii,jj=i+di,j+dj
                if ii>=0 and jj>=0 and ii<g.GW and jj<g.GH and g.foot[jj*g.GW+1+ii]==1 then return false end
            end
        end
        return true
    end
    local function unproject(sx,sy)
        if turn then return cx+(sy-CH/2)/zoom,cz-(sx-CW/2)/zoom end
        return cx+(sx-CW/2)/zoom,cz+(sy-CH/2)/zoom
    end
    local function buildYard()
        yardGen=yardGen+1
        local gen=yardGen
        local g=planGrid
        if not g or zoom==0 or not base then yard:ClearAllChildren(); return end
        local pts={}
        for _,a in ipairs(anchorsFor()) do
            local v=Vector3.new(a[1],a[2],a[3])
            if onFloor(v.Y) and outsideFoot(v) then pts[#pts+1]=v end
        end
        if #pts==0 then yard:ClearAllChildren(); return end
        local ray=RaycastParams.new()
        ray.FilterType=Enum.RaycastFilterType.Include
        ray.FilterDescendantsInstances={base,workspace.Terrain}
        local GW,GH,ppc,OX,OY,foot=g.GW,g.GH,g.ppc,g.OX,g.OY,g.foot
        -- One ray per grid cell keeps the edge as fine as the plan's own grid.
        local s=1
        local R=18*zoom
        local mask=table.create(GW*GH,0)
        local seen,rays={},0
        for _,v in ipairs(pts) do
            local ax,ay=project(v)
            ax,ay=ax-OX,ay-OY
            local i0,i1=math.floor((ax-R)/ppc/s)*s,math.ceil((ax+R)/ppc)
            local j0,j1=math.floor((ay-R)/ppc/s)*s,math.ceil((ay+R)/ppc)
            for j=math.max(0,j0),math.min(GH-1,j1),s do
                for i=math.max(0,i0),math.min(GW-1,i1),s do
                    local key=j*GW+i
                    local px,py=(i+s/2)*ppc,(j+s/2)*ppc
                    if not seen[key] and rays<12000 and (px-ax)^2+(py-ay)^2<=R*R then
                        seen[key]=true
                        local wx,wz=unproject(OX+px,OY+py)
                        local hit=workspace:Raycast(Vector3.new(wx,v.Y+20,wz),Vector3.new(0,-60,0),ray)
                        if hit and hit.Normal.Y>.6 and hit.Position.Y>=v.Y-14 and hit.Position.Y<=v.Y+2 then
                            for jj=j,math.min(GH-1,j+s-1) do
                                for ii=i,math.min(GW-1,i+s-1) do
                                    local k=jj*GW+1+ii
                                    if foot[k]==0 then mask[k]=1 end
                                end
                            end
                        end
                        rays=rays+1
                        if rays%300==0 then
                            task.wait()
                            if gen~=yardGen or planGrid~=g then return end
                        end
                    end
                end
            end
        end
        if gen~=yardGen or planGrid~=g then return end
        -- Fill single-cell gaps, then drop specks smaller than about 6 x 6 studs.
        local fill={}
        for j=1,GH-2 do
            for i=1,GW-2 do
                local k=j*GW+1+i
                if mask[k]==0 and foot[k]==0 then
                    local n=mask[k-1]+mask[k+1]+mask[k-GW]+mask[k+GW]
                    if n>=3 then fill[#fill+1]=k end
                end
            end
        end
        for _,k in ipairs(fill) do mask[k]=1 end
        local minCells=math.max(12,(6*zoom/ppc)^2)
        local seenC={}
        for k0=1,GW*GH do
            if mask[k0]==1 and not seenC[k0] then
                local stack,comp={k0},{}
                seenC[k0]=true
                while #stack>0 do
                    local k=table.remove(stack)
                    comp[#comp+1]=k
                    local i=(k-1)%GW
                    for _,nk in ipairs({i>0 and k-1 or 0,i<GW-1 and k+1 or 0,k-GW,k+GW}) do
                        if nk>=1 and nk<=GW*GH and mask[nk]==1 and not seenC[nk] then
                            seenC[nk]=true
                            stack[#stack+1]=nk
                        end
                    end
                end
                if #comp<minCells then for _,k in ipairs(comp) do mask[k]=0 end end
            end
        end
        -- Same run merging as the floor fill.
        yard:ClearAllChildren()
        local open,made={},0
        for j=0,GH do
            local runs={}
            if j<GH then
                local i,row=0,j*GW+1
                while i<GW do
                    if mask[row+i]==1 then
                        local st=i
                        while i<GW and mask[row+i]==1 do i=i+1 end
                        runs[st*65536+i]={st,i}
                    else
                        i=i+1
                    end
                end
            end
            for key,o in pairs(open) do
                if not runs[key] then
                    box(yard,"Ground",OX+o[1]*ppc,OY+o[3]*ppc,(o[2]-o[1])*ppc,(j-o[3])*ppc,C.yard)
                    made=made+1
                    open[key]=nil
                end
            end
            for key,r in pairs(runs) do
                if not open[key] then open[key]={r[1],r[2],j} end
            end
        end
        state.PlanOutdoor=made
        state.PlanOutdoorRays=rays
    end
    local function noteOutdoor(v)
        if not planGrid or not outsideFoot(v) then return end
        local list=anchorsFor()
        if state.Map=="Lobby" or #list>=300 then return end
        for _,a in ipairs(list) do
            if (a[1]-v.X)^2+(a[3]-v.Z)^2<36 and math.abs(a[2]-v.Y)<6 then return end
        end
        list[#list+1]={math.floor(v.X+.5),math.floor(v.Y*10+.5)/10,math.floor(v.Z+.5)}
        yardDue=os.clock()+1.5
    end
    local function yardTick()
        if yardDue and os.clock()>=yardDue then
            yardDue=nil
            task.spawn(buildYard)
            pcall(function() writefile(OUTDOOR_FILE,HttpService:JSONEncode(outdoor)) end)
        end
    end
    -- Pickups are event-driven. The game sets the Collected attribute the moment a
    -- token is taken and only then plays its own slow fade on the model, so the
    -- icon leaves on that attribute, with a short fade of its own.
    local TweenService=game:GetService("TweenService")
    local icons,coinConns,watchedBin={}, {}, nil
    local fadeInfo=TweenInfo.new(.28,Enum.EasingStyle.Quad,Enum.EasingDirection.Out)
    local function live(coin)
        return coin:IsA("BasePart") and coin.Name=="Coin_Server" and coin:FindFirstChild("CoinVisual")~=nil
            and not coin:GetAttribute("Collected")
    end
    local function placeIcon(coin,d)
        local v=coin.Position
        local x,y=project(v)
        d.Position=UDim2.fromOffset(x,y)
        d.Visible=zoom>0 and onFloor(v.Y) and x>=6 and x<=CW-6 and y>=6 and y<=CH-6
    end
    local function fadeOut(coin)
        local d=icons[coin]
        if not d then return end
        icons[coin]=nil
        if not d.Visible or not black.Visible then d:Destroy(); return end
        local tween=TweenService:Create(d,fadeInfo,{ImageTransparency=1,Size=UDim2.fromOffset(28,28)})
        tween.Completed:Connect(function() d:Destroy() end)
        tween:Play()
    end
    local function addIcon(coin)
        if not running or icons[coin] or not live(coin) then return end
        addLevel(coin.Position.Y)
        pcall(noteOutdoor,coin.Position)
        local d=icon(dots,"Pickup",ICON.SnowToken,16)
        d.AnchorPoint=Vector2.new(.5,.5)
        icons[coin]=d
        placeIcon(coin,d)
        coinConns[#coinConns+1]=coin.AttributeChanged:Connect(function(name)
            if name=="Collected" and coin:GetAttribute("Collected") then fadeOut(coin) end
        end)
        coinConns[#coinConns+1]=coin.ChildRemoved:Connect(function(c)
            if c.Name=="CoinVisual" then fadeOut(coin) end
        end)
    end
    local function watchBin(bin)
        if bin==watchedBin then return end
        for _,c in ipairs(coinConns) do c:Disconnect() end
        table.clear(coinConns)
        for _,d in pairs(icons) do d:Destroy() end
        table.clear(icons)
        watchedBin=bin
        if not bin then return end
        for _,coin in ipairs(bin:GetChildren()) do addIcon(coin) end
        coinConns[#coinConns+1]=bin.ChildAdded:Connect(function(c) task.defer(addIcon,c) end)
        coinConns[#coinConns+1]=bin.ChildRemoved:Connect(fadeOut)
    end
    local function placeAll()
        for coin,d in pairs(icons) do placeIcon(coin,d) end
    end
    redraw=function() draw(); placeAll() end
    afterCommit=function()
        placeAll()
        -- Tokens that arrived before this plan existed are checked now.
        for coin in pairs(icons) do pcall(noteOutdoor,coin.Position) end
        task.spawn(buildYard)
        local waiting=not base or zoom==0 or drawn==0
        waitTitle.Visible,waitNote.Visible=waiting,waiting
        dots.Visible=not waiting and preferences.values.ShowPickups
    end
    local function updateMap()
        local m,b=activeMap()
        local change=m~=current or b~=base
        if change then
            -- The old map's plan goes at once; the new one appears when it is built.
            lines:ClearAllChildren()
            yard:ClearAllChildren()
            drawn,planGrid,yardGen=0,nil,yardGen+1
            lastSpot=nil
            current,base,levels,selected=m,b,{},nil
            state.PlanParts=0
            partsChanged=os.clock()
            if m and m:FindFirstChild("Spawns") then
                for _,p in ipairs(m.Spawns:GetDescendants()) do
                    if p:IsA("BasePart") then addLevel(p.Position.Y) end
                end
            end
            local name=m and m.Name:gsub("(%l)(%u)","%1 %2"):gsub("(%a)(%d)","%1 %2"):gsub("_"," ") or "Lobby"
            title.Text=name
            state.Map=name
        end
        local bin=m and m:FindFirstChild("CoinContainer")
        watchBin(bin)
        -- Safety sweep for anything an event missed (e.g. a visual added late).
        if bin then
            for _,coin in ipairs(bin:GetChildren()) do
                if not icons[coin] then addIcon(coin) end
            end
            for coin in pairs(icons) do
                if coin.Parent~=bin or not live(coin) then fadeOut(coin) end
            end
        end
        if change or (base and rebuilt<partsChanged+4 and os.clock()>partsChanged+4) then draw(); placeAll() end
        local floorIndex=selected and table.find(levels,selected)
        local wasVisible=floorButton.Visible
        floorButton.Text=floorIndex and ("Level "..floorIndex.." of "..#levels) or "All floors"
        floorButton.Visible=#levels>1
        if change or wasVisible~=floorButton.Visible then layout() end
        local waiting=not base or zoom==0 or drawn==0
        waitTitle.Visible,waitNote.Visible=waiting,waiting
        waitTitle.Text=base and "Preparing map layout" or (state.InRound and "Waiting for map geometry" or "Between rounds")
        dots.Visible=not waiting and preferences.values.ShowPickups
        local n=0
        for _,d in pairs(icons) do if d.Visible then n=n+1 end end
        state.MapPickups=n
        yardTick()
    end
    -- The marker follows the character every rendered frame (one projection).
    local easedMarker,markerMap,markerCharacter,markerZoom,markerFloor
    local function moveMarker(x,y,dt)
        local target=Vector2.new(x,y)
        local char=me.Character
        if not preferences.values.MarkerEasing or not marker.Visible or markerMap~=current
            or markerCharacter~=char or markerZoom~=zoom or markerFloor~=selected then easedMarker=target
        else easedMarker=(easedMarker or target):Lerp(target,1-math.exp(-math.min(dt or .016,.2)/preferences.values.MarkerSmoothness)) end
        markerMap,markerCharacter,markerZoom,markerFloor=current,char,zoom,selected
        marker.Position=UDim2.fromOffset(easedMarker.X,easedMarker.Y)
    end
    local function placeMarker(dt)
        local root=me.Character and me.Character:FindFirstChild("HumanoidRootPart")
        local show,off=false,false
        -- Dead or not in this round: no marker at all.
        if root and not waitTitle.Visible and me:GetAttribute("Alive")~=false then
            local pos=root.Position
            local x,y=project(pos)
            local inView=x>0 and x<CW and y>0 and y<CH
            local inRange=#levels==0 or (pos.Y>=levels[1]-12 and pos.Y<=levels[#levels]+14)
            if inView and inRange then
                -- On the map. With one floor picked, show only when on that floor.
                if onFloor(pos.Y) then
                    local look=root.CFrame.LookVector
                    moveMarker(x,y,dt)
                    heading.Rotation=math.deg(math.atan2(look.X,-look.Z))+(turn and 90 or 0)
                    lastSpot=pos
                    show=true
                end
            elseif lastSpot and onFloor(lastSpot.Y) then
                local lx,ly=project(lastSpot)
                moveMarker(lx,ly,dt)
                show,off=true,true
            end
        end
        if off~=markerOff then
            markerOff=off
            avatar.ImageTransparency=off and .55 or 0
            ring.Transparency=off and .65 or 0
            heading.Visible=not off
            offTag.Visible=off
        end
        heading.Visible=preferences.values.ShowHeading and not markerOff
        offTag.Visible=preferences.values.ShowOffMap and markerOff
        if marker.Visible~=show then marker.Visible=show end
    end
    connections[#connections+1]=game:GetService("RunService").Heartbeat:Connect(function(dt)
        if running and black.Visible then pcall(placeMarker,dt) end
    end)
    floorButton.Activated:Connect(function()
        local i=selected and table.find(levels,selected) or 0
        selected=levels[i+1]
        draw()
        placeAll()
    end)
    layout()
    apply()
    task.spawn(function()
        while running do
            if black.Visible then
                local ok=pcall(updateMap)
                if not ok then waitTitle.Text="Layout unavailable"; waitTitle.Visible=true end
            end
            task.wait(.4)
        end
    end)
    local function clockText(s)
        return ("%d:%02d"):format(math.floor(s/60),s%60)
    end
    -- Round phase from the game's own events to this client. Only your own role
    -- is used; the round data tables also list other players and are ignored.
    local round={phase="intermission",limit=nil,ends=nil,result=nil}
    local gameplay=descend(game:GetService("ReplicatedStorage"),"Remotes","Gameplay")
    local function on(name,fn)
        local r=gameplay and gameplay:FindFirstChild(name)
        if r and r:IsA("RemoteEvent") then
            connections[#connections+1]=r.OnClientEvent:Connect(function(...)
                if running then pcall(fn,...) end
            end)
        end
    end
    on("LoadingMap",function() round.phase,round.result,round.ends="loading",nil,nil end)
    on("Fade",function() if round.phase~="playing" then round.phase="role" end end)
    on("RoleSelect",function() round.phase="role" end)
    on("RoundStart",function(seconds)
        round.phase="playing"
        round.ends=tonumber(seconds) and os.clock()+tonumber(seconds) or nil
    end)
    on("CoinsStarted",function(info)
        local bag=type(info)=="table" and info.SnowToken
        round.limit=type(bag)=="table" and tonumber(bag.CollectionLimit) or round.limit
    end)
    on("VictoryScreen",function(_,_,reason)
        local mine=tostring(me:GetAttribute("Role") or "")
        local murdererWon=reason=="MurdererWin"
        local won=(mine=="Murderer")==murdererWon
        round.phase="ended"
        round.result={won=won,reason=murdererWon and "murderer won" or reason=="MurdererDied" and "murderer died"
            or tostring(reason or ""):gsub("(%l)(%u)","%1 %2"):lower()}
    end)
    on("RoundEndFade",function() if round.phase~="ended" then round.phase="ended" end; round.ends=nil end)
    -- Joined mid-round: pick the phase up from your own attributes.
    if activeMap() and (me:GetAttribute("Role") or me:GetAttribute("Alive")==true) then round.phase="playing" end
    local ROLE={Innocent="Innocent",Sheriff="Sheriff",Murderer="Murderer",Hero="Hero"}
    local function roundText()
        local phase=round.phase
        if (phase=="intermission" or phase=="loading" or phase=="role") and activeMap()
            and me:GetAttribute("Alive")==true and me:GetAttribute("Role") then
            phase="playing"
            round.phase=phase
        end
        if phase=="playing" and not activeMap() then phase="ended" end
        if phase=="loading" then return "Loading map",C.dim end
        if phase=="role" then return "Getting role",C.dim end
        if phase=="ended" then
            local r=round.result
            if r then return (r.won and "Won" or "Lost").."  ·  "..r.reason,r.won and rgb(112,212,158) or C.red end
            return "Round over",C.dim
        end
        if phase=="playing" then
            local role=ROLE[tostring(me:GetAttribute("Role"))] or "In round"
            local left=round.ends and math.max(0,math.ceil(round.ends-os.clock()))
            local timeText=left and (clockText(left).." left") or nil
            if me:GetAttribute("Alive")==false then
                return "Dead  ·  waiting for round end"..(timeText and ("  ·  "..timeText) or ""),C.dim
            end
            local bag=bags.SnowToken and bags.SnowToken.last
            if bag and round.limit and bag>=round.limit then
                return role.."  ·  bag full  ·  waiting for round end"..(timeText and ("  ·  "..timeText) or ""),C.text
            end
            local parts={role}
            if timeText then parts[#parts+1]=timeText end
            if bag and round.limit then parts[#parts+1]=bag.." / "..round.limit end
            return table.concat(parts,"  ·  "),C.text
        end
        return "Intermission",C.dim
    end
    ---------------------------------------------------------------------------
    -- Toasts. Modelled on Mercury's notification card (300 px, 11 px padding,
    -- 10 px corners, sliced soft shadow, title over body, draining progress bar,
    -- close button) with LinoriaLib's 3 px accent bar; stacked top right,
    -- newest first, with Quint easing instead of Mercury's 0.2 s linear fade.
    ---------------------------------------------------------------------------
    local TS=game:GetService("TweenService")
    local EASE_IN=TweenInfo.new(.42,Enum.EasingStyle.Quint,Enum.EasingDirection.Out)
    local EASE_OUT=TweenInfo.new(.26,Enum.EasingStyle.Quint,Enum.EasingDirection.In)
    local EASE_COLLAPSE=TweenInfo.new(.22,Enum.EasingStyle.Quint,Enum.EasingDirection.Out)
    local ACCENT={review=C.amber,cleared=rgb(112,212,158),confirmed=C.red}
    toastHolder=box(gui,"Toasts",0,0,300,400)
    toastHolder.BackgroundTransparency=1
    toastHolder.AnchorPoint=Vector2.new(1,0)
    do
        local stack=Instance.new("UIListLayout")
        stack.Padding=UDim.new(0,8)
        stack.SortOrder=Enum.SortOrder.LayoutOrder
        stack.HorizontalAlignment=Enum.HorizontalAlignment.Right
        stack.Parent=toastHolder
    end
    local toastCount,liveToasts=0,{}
    local TOAST_W,TOAST_H=300,76
    local function dismiss(t)
        if t.closing then return end
        t.closing=true
        TS:Create(t.card,EASE_OUT,{Position=UDim2.fromOffset(44,0),GroupTransparency=1}):Play()
        TS:Create(t.shadow,EASE_OUT,{ImageTransparency=1}):Play()
        task.delay(.26,function()
            local c=TS:Create(t.slot,EASE_COLLAPSE,{Size=UDim2.fromOffset(TOAST_W,0)})
            c.Completed:Connect(function() t.slot:Destroy() end)
            c:Play()
        end)
        for i,x in ipairs(liveToasts) do if x==t then table.remove(liveToasts,i) break end end
    end
    local function toast(kind,title,body,duration)
        if not preferences.values.Notifications then return end
        if state.HubNotify and state.HubNotify(kind,title,body)then return end -- v6: the hub draws these
        duration=preferences.values.ToastSeconds
        toastCount=toastCount+1
        local accent=ACCENT[kind] or C.text
        local slot=box(toastHolder,"Toast",0,0,TOAST_W,TOAST_H)
        slot.BackgroundTransparency=1
        slot.LayoutOrder=-toastCount
        -- Mercury's sliced drop shadow, outside the card so the card can clip.
        local shadow=box(slot,"Shadow",-35,-35,TOAST_W+70,TOAST_H+70,nil,nil,"ImageLabel")
        shadow.BackgroundTransparency=1
        shadow.Image="rbxassetid://6014261993"
        shadow.ImageColor3=C.black
        shadow.ScaleType=Enum.ScaleType.Slice
        shadow.SliceCenter=Rect.new(49,49,450,450)
        shadow.ImageTransparency=1
        local card=box(slot,"Card",44,0,TOAST_W,TOAST_H,rgb(17,17,19),10,"CanvasGroup")
        card.GroupTransparency=1
        local edge=Instance.new("UIStroke")
        edge.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
        edge.Color=rgb(44,44,49)
        edge.Parent=card
        box(card,"Accent",0,0,3,TOAST_H,accent)
        text(card,"Title",title,16,11,TOAST_W-52,20,15,C.text,F.bold)
        local bodyLabel=text(card,"Body",body,16,32,TOAST_W-34,32,13,C.dim,F.med)
        bodyLabel.TextWrapped=true
        bodyLabel.TextYAlignment=Enum.TextYAlignment.Top
        bodyLabel.TextTruncate=Enum.TextTruncate.AtEnd
        local close=box(card,"Close",TOAST_W-30,8,22,22,nil,nil,"TextButton")
        close.BackgroundTransparency=1
        close.Text="×"
        close.FontFace=F.med
        close.TextSize=18
        close.TextColor3=C.faint
        local track=box(card,"Track",0,TOAST_H-2,TOAST_W,2,rgb(32,32,36))
        local fill=box(track,"Fill",0,0,TOAST_W,2,accent)
        local t={slot=slot,card=card,shadow=shadow}
        close.Activated:Connect(function() dismiss(t) end)
        table.insert(liveToasts,1,t)
        while #liveToasts>4 do dismiss(liveToasts[#liveToasts]) end
        TS:Create(card,EASE_IN,{Position=UDim2.fromOffset(0,0),GroupTransparency=0}):Play()
        TS:Create(shadow,EASE_IN,{ImageTransparency=.55}):Play()
        TS:Create(fill,TweenInfo.new(duration,Enum.EasingStyle.Linear),{Size=UDim2.fromOffset(0,2)}):Play()
        task.delay(duration,function() dismiss(t) end)
    end

    ---------------------------------------------------------------------------
    -- Spectate window: a live view of the flagged player during the review.
    -- The camera eases (exponential smoothing) to a point behind the player and
    -- is aimed so the player sits in the middle of the window, not the screen.
    ---------------------------------------------------------------------------
    local SW,SH=340,192
    specPanel={W=SW,H=SH+34,Active=false,Target=Vector2.new(0,0)}
    local panel=box(black,"Spectate",0,0,SW,SH+34)
    panel.BackgroundTransparency=1
    panel.Visible=false
    local dot=box(panel,"Dot",2,11,8,8,C.amber,4)
    local specTitle=text(panel,"Title","",16,0,SW-120,30,14,C.text,F.bold)
    local specState=text(panel,"State","",SW-140,0,140,30,13,C.dim,F.med,RIGHT)
    local view=box(panel,"View",0,34,SW,SH)
    view.BackgroundTransparency=1
    local frameEdge=Instance.new("UIStroke")
    frameEdge.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
    frameEdge.Color=rgb(62,62,68)
    frameEdge.Thickness=1
    frameEdge.Parent=view
    local cam=workspace.CurrentCamera
    local RS=game:GetService("RunService")
    local spec={target=nil,saved=nil,current=nil,offX=0,closing=false}
    local FLAG_TEXT={["teleport farming"]="teleporting out and back around one spot",speed="unusual speed",flying="unsupported airborne movement",["under map"]="below-surface movement",["coin jumps"]="pickup-area relocation",["wall crossing"]="repeated solid-wall crossings"}
    local function cameraGoal(root)
        local look=root.CFrame.LookVector
        local flat=Vector3.new(look.X,0,look.Z)
        flat=flat.Magnitude>.1 and flat.Unit or Vector3.new(0,0,-1)
        local focus=root.Position+Vector3.new(0,1.5,0)
        local base=CFrame.lookAt(focus-flat*15+Vector3.new(0,6,0),focus)
        local vp=cam.ViewportSize
        local inset=guiService:GetGuiInset()
        local cx=view.AbsolutePosition.X+view.AbsoluteSize.X/2
        local cy=view.AbsolutePosition.Y+inset.Y+view.AbsoluteSize.Y/2
        local tanV=math.tan(math.rad(cam.FieldOfView/2))
        local tanH=tanV*vp.X/math.max(1,vp.Y)
        local nx=(cx-vp.X/2)/(vp.X/2)
        local ny=(vp.Y/2-cy)/(vp.Y/2)
        return base*CFrame.Angles(0,math.atan(nx*tanH),0)*CFrame.Angles(-math.atan(ny*tanV),0,0)
    end
    -- The game's own screen overlays (trade panel, XP popups, HUD) would show
    -- through the window, so they are switched off during a review and restored.
    local hiddenGuis={}
    local function hideGameGuis()
        for _,g in ipairs(me.PlayerGui:GetChildren()) do
            if g:IsA("ScreenGui") and g~=gui and g.Enabled then
                g.Enabled=false
                hiddenGuis[#hiddenGuis+1]=g
            end
        end
    end
    local function showGameGuis()
        for _,g in ipairs(hiddenGuis) do
            if g.Parent then pcall(function() g.Enabled=true end) end
        end
        table.clear(hiddenGuis)
    end
    connections[#connections+1]={Disconnect=showGameGuis} -- restored on Stop() too
    local function restoreCamera()
        showGameGuis()
        pcall(function() RS:UnbindFromRenderStep("MM2Spectate") end)
        local s=spec.saved
        spec.saved=nil
        if s and spec.lastWritten and cam.CameraType==Enum.CameraType.Scriptable and cam.CFrame==spec.lastWritten then
            pcall(function()
                cam.CameraType=s.type
                local hum=me.Character and me.Character:FindFirstChildOfClass("Humanoid")
                cam.CameraSubject=(s.subject and s.subject.Parent) and s.subject or hum
            end)
        end
    end
    connections[#connections+1]={Disconnect=restoreCamera}
    local function stopSpectate(note,color)
        if not specPanel.Active or spec.closing then return end
        spec.closing=true
        if note then specState.Text=note; specState.TextColor3=color or C.dim; dot.BackgroundColor3=color or C.dim end
        task.delay(note and 1.2 or 0,function()
            local out=TS:Create(panel,EASE_OUT,{Position=UDim2.fromOffset(specPanel.Target.X+SW+40,specPanel.Target.Y)})
            out:Play()
            out.Completed:Wait()
            panel.Visible=false
            setHole()
            restoreCamera()
            specPanel.Active,spec.target,spec.closing=false,nil,false
            specW=0
            layout()
            apply()
        end)
    end
    local function startSpectate(player,flagName)
        if not CONFIG.Spectate or not black.Visible then return end
        local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        if not root then return end
        spec.target,spec.flag,spec.closing,spec.confirmed=player,flagName,false,false
        specTitle.Text="Reviewing  "..player.DisplayName
        specState.Text=FLAG_TEXT[flagName] or tostring(flagName)
        specState.TextColor3,dot.BackgroundColor3=C.amber,C.amber
        if specPanel.Active then return end
        specPanel.Active=true
        specW=SW+16
        layout()
        apply()
        spec.saved={type=cam.CameraType,subject=cam.CameraSubject}
        spec.current=nil
        hideGameGuis()
        panel.Position=UDim2.fromOffset(specPanel.Target.X+SW+40,specPanel.Target.Y)
        panel.Visible=true
        TS:Create(panel,EASE_IN,{Position=UDim2.fromOffset(specPanel.Target.X,specPanel.Target.Y)}):Play()
        RS:BindToRenderStep("MM2Spectate",Enum.RenderPriority.Camera.Value+1,function(dt)
            if not running or not specPanel.Active then restoreCamera(); setHole(); return end
            local p=spec.target
            local r=p and p.Parent and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            -- Cut the window to the view frame's current (animated) position.
            local o=black.AbsolutePosition
            local a,s=view.AbsolutePosition,view.AbsoluteSize
            setHole(a.X-o.X,a.Y-o.Y,s.X,s.Y)
            if not r then return end
            local goal=cameraGoal(r)
            spec.current=spec.current and spec.current:Lerp(goal,1-math.exp(-dt*5)) or goal*CFrame.new(0,4,10)
            cam.CameraType=Enum.CameraType.Scriptable
            cam.CFrame=spec.current
            spec.lastWritten=cam.CFrame
        end)
    end
    -- Keep the window honest: close it if the player leaves, the review ends
    -- without a verdict, or the dashboard is hidden.
    task.spawn(function()
        while running do
            if specPanel.Active and not spec.closing then
                local p=spec.target
                if not black.Visible or not p or p.Parent~=Players then
                    stopSpectate()
                elseif spec.previewUntil then
                    local left=math.max(0,math.ceil(spec.previewUntil-os.clock()))
                    specState.Text=(FLAG_TEXT[spec.flag] or spec.flag).."  ·  preview  ·  "..left.." s"
                    if left==0 then spec.previewUntil=nil; stopSpectate("preview ended",C.dim) end
                elseif state.SuspectPlayer~=p then
                    stopSpectate("review ended",C.dim)
                elseif spec.confirmed and state.DetectorObservationState=="Confirmed" then
                    -- The verdict stays on screen until the hop takes over.
                    specState.Text=(CONFIG.DetectorShadow or (state.DryRunUntil and os.clock()<state.DryRunUntil)) and "reviewed · observation only" or "reviewed · hop eligible"
                else
                    local left=state.ReviewRemaining and math.ceil(state.ReviewRemaining)
                    specState.Text=(FLAG_TEXT[spec.flag] or spec.flag)..(left and ("  ·  "..left.." eligible s"..(state.DetectorObservationState=="Unknown" and " · paused" or "")) or "")
                end
            end
            task.wait(.25)
        end
    end)
    cheatHandler=function(kind,player,flagName)
        local name=player.DisplayName~=player.Name and (player.DisplayName.." (@"..player.Name..")") or player.Name
        local what=FLAG_TEXT[flagName] or tostring(flagName)
        if kind=="review" then
            toast("review","Possible movement anomaly",name.."  ·  "..what..(state.ReviewDiagnostic and ". Diagnostic observation only." or ". Reviewing for "..CONFIG.CheatConfirm.." more eligible seconds."),CONFIG.CheatConfirm)
            startSpectate(player,flagName)
        elseif kind=="cleared" then
            toast("cleared","Cleared",name.." is moving normally again. Staying in this server.",4)
            if spec.target==player then stopSpectate("moving normally",ACCENT.cleared) end
        elseif kind=="confirmed" then
            local dry=CONFIG.DetectorShadow or (state.DryRunUntil and os.clock()<state.DryRunUntil)
            toast("confirmed","Movement anomaly reviewed",name.."  ·  "..what..(dry and ". Observation only." or ". Eligible for a server hop."),5)
            if spec.target==player then
                spec.confirmed=true
                specState.Text,specState.TextColor3,dot.BackgroundColor3=(dry and "reviewed · observation only" or "reviewed · hop eligible"),C.red,C.red
            end
        end
    end
    -- Preview hook for testing the alert and window without a real cheater.
    state.PreviewAlert=function(kind,player,flagName)
        if not (cheatHandler and player) then return end
        spec.previewUntil=kind=="review" and os.clock()+CONFIG.CheatConfirm or nil
        cheatHandler(kind,player,flagName or "speed")
    end
    layout()

    renderPanel=function(summary)
        -- Hidden dashboard: skip all text and layout work.
        if not black.Visible then return end
        clock.Text=os.date(preferences.values.Clock24 and "%H:%M" or "%I:%M %p")
        clock.Visible=preferences.values.ShowClock
        local calm=summary=="Monitoring"
        statusLine.Text=calm and "" or summary
        local rt,rc=roundText()
        roundLine.Text,roundLine.TextColor3=rt,rc
        statusLine.TextColor3=summary=="Check failed" and C.red or C.amber
        local est=earnings()
        for i,kind in ipairs({"SnowToken"}) do
            local r=rows[i]
            r.hour.Text=est and group(est[kind]) or "--"
            r.day.Text=est and group(est[kind]*24) or "--"
            local zero=est and est[kind]<0.5
            local tint=zero and C.faint or C.text
            r.hour.TextColor3,r.day.TextColor3=tint,tint
            r.icon.ImageTransparency=zero and .6 or 0
        end
        if est then
            basis.Text=("Last %d rounds  ·  %s per round  ·  %.1f rounds / hr"):format(est.rounds,group(est.perRound),est.roundsPerHour)
        elseif stats.cycleStart then
            basis.Text="Estimate starts after the first full round"
        else
            basis.Text="Waiting for a round to start"
        end
        local secs=math.max(0,os.time()-stats.start)
        session.Text=("Session %dh %02dm  ·  +%s snow tokens"):format(math.floor(secs/3600),math.floor(secs/60)%60,group(stats.SnowToken))
        local last=state.LastCycle
        waitNote.Text=last and ("Last round  +"..group(last.SnowToken).."  in  "..clockText(last.d)) or ""
        layout()
    end

    local accents={Mint=rgb(106,224,178),Sky=rgb(111,188,255),Violet=rgb(183,151,255),Amber=rgb(255,199,111),Rose=rgb(255,150,182)}
    local themes={Graphite={black=rgb(0,0,0),floor=rgb(36,37,42),yard=rgb(21,22,25)},
        Midnight={black=rgb(8,12,22),floor=rgb(28,39,60),yard=rgb(16,23,38)},
        Ocean={black=rgb(6,19,23),floor=rgb(24,57,66),yard=rgb(12,35,42)},
        Plum={black=rgb(19,10,25),floor=rgb(52,32,63),yard=rgb(33,19,42)}}
    local function applyPreferences(v)
        CONFIG.Pause3D=false -- the full-screen dashboard is optional in v6
        CONFIG.AntiIdle=false -- one owned anti-idle connection in the new hub
        local changes={}
        for key,color in pairs(themes[v.Theme]) do changes[C[key]]=color;C[key]=color end
        for _,o in ipairs(black:GetDescendants())do
            if o:IsA("GuiObject") and changes[o.BackgroundColor3]then o.BackgroundColor3=changes[o.BackgroundColor3]end
        end
        ring.Color=accents[v.Accent]
        clock.Visible=v.ShowClock;session.Visible=v.ShowSession;basis.Visible=v.ShowBasis;yard.Visible=v.ShowOutdoor
        for _,r in ipairs(rows)do for _,o in pairs(r)do if typeof(o)=="Instance"and o:IsA("GuiObject")then o.Visible=v.ShowEstimates end end end
        dots.Visible=v.ShowPickups and not waitTitle.Visible
        heading.Visible=v.ShowHeading and not markerOff;offTag.Visible=v.ShowOffMap and markerOff
        state.DetectorShadow=CONFIG.DetectorShadow
        if state.Cap and stats.saver and state.Cap~=CONFIG.SaverFPS then setSaver(false);setSaver(true)end
        if not v.Spectate and specPanel.Active then stopSpectate()end
        apply()
    end
    preferences.host.changed=applyPreferences
    applyPreferences(preferences.values)
    state.OpenMap=function()black.Visible=true;apply();if state.MapToggled then pcall(state.MapToggled,true)end end
    state.CloseMap=function()black.Visible=false;apply();if state.MapToggled then pcall(state.MapToggled,false)end end
    state.IsMapOpen=function()return black.Visible end
    state.SetPreference=function(k,v)return preferences:set(k,v)end
    state.GetPreferences=function()return table.clone(preferences.values)end
    black.Visible=false;apply()


end)
status("Monitoring")
-- Check locally once per wall-clock second. HTTP requests stay on their own cooldown.
local lastSecond
local function refresh()
    local second=os.time()
    if second==lastSecond or not running then return end
    lastSecond=second
    local ok=pcall(check)
    if not ok then log("Check failed, retrying next second") end
    state.LastCheck=second
    if renderPanel then
        local left=math.ceil(math.max(rateUntil,retryAt)-os.clock())
        local summary=state.Status:gsub(" | retry in %d+s","")
        if summary=="Monitoring" and state.Issue then summary=state.Issue end
        if left>0 and state.Active then
            if rateUntil>os.clock() then summary="Roblox cooldown (429)" end
            summary=summary.." ("..left.."s)"
        end
        if not ok then summary="Check failed" end
        pcall(renderPanel,summary)
    end
end
connections[#connections+1]=game:GetService("RunService").Heartbeat:Connect(refresh)
refresh()

-- v6 owned hub, original adapters; archived references are never loaded here.
local function startHub()
 local modules={}
modules.Scope=(function()
local Scope={}
Scope.__index=Scope
function Scope.new()return setmetatable({connections={},objects={},patches={},dead=false},Scope)end
function Scope:connect(signal,callback)
 local c=signal:Connect(function(...)if not self.dead then callback(...)end end)
 self.connections[#self.connections+1]=c;return c
end
function Scope:own(object)self.objects[#self.objects+1]=object;return object end
function Scope:patch(object,key,value)
 if not object then return end
 local fields=self.patches[object];if not fields then fields={};self.patches[object]=fields end
 local entry=fields[key]
 if not entry then local ok,old=pcall(function()return object[key]end);if not ok then return end;entry={old=old};fields[key]=entry end
 local ok=pcall(function()object[key]=value end);if ok then entry.written=value end
end
function Scope:restore(object,key)
 local fields=self.patches[object];local entry=fields and fields[key];if not entry then return end
 pcall(function()if object[key]==entry.written then object[key]=entry.old end end)
 fields[key]=nil;if not next(fields)then self.patches[object]=nil end
end
function Scope:restoreAll()
 for o,fields in pairs(self.patches)do for key in pairs(fields)do self:restore(o,key)end end
end
function Scope:destroy()
 if self.dead then return end;self.dead=true
 for _,c in ipairs(self.connections)do pcall(function()c:Disconnect()end)end
 self:restoreAll()
 for i=#self.objects,1,-1 do pcall(function()self.objects[i]:Destroy()end)end
 self.connections={};self.objects={}
end
return Scope

end)()
modules.Catalog=(function()
-- Behavioral names and ranges were checked against the supplied Pulse source.
-- No Interface or Behavior settings page is created.
local C={rows={},defaults={}}
local function add(tab,group,key,label,default,kind,more)
 local r={tab=tab,group=group,key=key,label=label,default=default,kind=kind or'toggle'}
 for k,v in pairs(more or{})do r[k]=v end
 C.rows[#C.rows+1]=r;C.defaults[key]=default;return r
end
local function toggle(t,g,k,l,d)return add(t,g,k,l,d or false)end
local function slider(t,g,k,l,d,a,b,round)return add(t,g,k,l,d,'slider',{min=a,max=b,round=round or 0})end
local function choice(t,g,k,l,d,values)return add(t,g,k,l,d,'dropdown',{values=values})end
local function color(t,g,k,l,rgb)return add(t,g,k,l,rgb,'color')end
choice('Auto Farm','Coin farm','FarmMethod','Farm Method','Teleport',{'Under Map','Teleport','Fast'})
slider('Auto Farm','Coin farm','FarmSpeed','Farm Speed',21,8,22)
slider('Auto Farm','Coin farm','TeleportSpeed','Teleport Speed',25,10,26)
slider('Auto Farm','Coin farm','FastSpeed','Fast Speed',24,8,24)
choice('Auto Farm','Coin farm','TeleportHome','Teleport Home','Lobby Spawn',{'Lobby Spawn','Map Spawn','Start Position'})
choice('Auto Farm','Coin farm','CoinFilter','Coin Filter','All',{'All','SnowToken','Coin'})
choice('Auto Farm','Coin farm','FarmOrder','Coin Order','Shortest Path',{'Shortest Path','Nearest','Densest Cluster'})
slider('Auto Farm','Coin farm','MaxCoinDistance','Max Distance (0 = any)',0,0,500)
slider('Auto Farm','Coin farm','StuckTimeout','Stuck Timeout (s)',5,2,12)
toggle('Auto Farm','Coin farm','Farm','Auto Farm')
toggle('Auto Farm','Coin farm','Rejoin','Auto Rejoin on Kick')
for _,r in ipairs({{'FarmGun','Pick Up Gun'},{'FullShoot','Shoot Murderer on full bag'},{'FullRespawn','Auto-Respawn on full bag'},{'AvoidMurder','Avoid Murderer'},{'FullKill','Kill all on full bag (murder role)'}})do toggle('Auto Farm','Full bag and pickups',r[1],r[2])end
for _,r in ipairs({{'WinInnocent','Innocent Win Farm'},{'WinSheriff','Sheriff Win Farm'},{'WinMurder','Murderer Kill Farm'},{'FarmEXP','EXP Farm'},{'Prestige','Auto Prestige'}})do toggle('Auto Farm','Role farm',r[1],r[2])end
toggle('Auto Farm','Zombies','ZombieShoot','Zombies: shoot as Survivor')
toggle('Auto Farm','Zombies','ZombieKill','Zombies: Kill All as Zombie')
choice('Auto Farm','Boxes','BoxID','Box','Select a box',{'Select a box'})
choice('Auto Farm','Boxes','BoxCurrency','Pay With','Auto',{'Auto'})
slider('Auto Farm','Boxes','BoxDelay','Open Delay (s)',1,.5,5,1)
toggle('Auto Farm','Boxes','BoxAnimation','Show Animation')
toggle('Auto Farm','Session monitor','FloorPlan','Floor Plan (F8)')
toggle('Auto Farm','Boxes','AutoBox','Auto Open')
for _,r in ipairs({{'InfJump','Infinite Jumps'},{'NoClip','No Clip'},{'CameraClip','No Clip Camera'},{'AntiFling','Anti-Fling'},{'Fly','Fly'},{'Speed','Walk Speed'},{'Jump','Jump Power'},{'Spin','Spin'},{'Bhop','Bunny Hop'}})do toggle('Player','Movement',r[1],r[2])end
slider('Player','Movement values','WalkSpeed','Walk Speed Value',16,16,100)
choice('Player','Movement values','SpeedMethod','Speed Method','WalkSpeed',{'WalkSpeed','CFrame'})
slider('Player','Movement values','JumpPower','Jump Power Value',50,50,200)
slider('Player','Movement values','FlySpeed','Fly Speed',40,10,150)
slider('Player','Movement values','SpinSpeed','Spin Speed',90,0,720)
toggle('Player','World physics','CustomGravity','Custom Gravity');slider('Player','World physics','Gravity','Gravity',196.2,0,250,1)
toggle('Combat','Aim assistance','AimAssist','Aim Assist')
slider('Combat','Aim assistance','AimResponse','Aim response time',.12,.02,.5,2)
toggle('Combat','Aim assistance','FOV','Show Aim FOV')
slider('Combat','Aim assistance','FOVSize','FOV Size',220,40,1500)
color('Combat','Aim assistance','FOVColor','FOV Color',{120,220,255})
slider('Combat','Aim assistance','FOVTransparency','FOV Transparency',20,0,100)
toggle('Combat','Aim assistance','FOVFilled','Filled FOV');slider('Combat','Aim assistance','FOVFill','Fill Strength',12,1,60)
toggle('Combat','Tracers','BulletTracers','Bullet Tracers');toggle('Combat','Tracers','KnifeTracers','Knife Tracers')
color('Combat','Tracers','TracerColor','Tracer Color',{110,210,255})
toggle('Combat','Tracers','TracerOthers','Show Other Players\' Shots',true)
slider('Combat','Tracers','TracerWidth','Tracer Width',.15,.02,.5,2);slider('Combat','Tracers','TracerDuration','Tracer Duration',1.2,.3,4,1)
toggle('Sheriff','Shooting','AutoShoot','Auto Shoot Murder');toggle('Sheriff','Shooting','AutoGun','Auto Pick Up Gun');toggle('Sheriff','Shooting','Wallbang','Wallbang')
choice('Sheriff','Shooting','ShotTiming','Shot Timing','Accurate',{'Accurate','Instant'})
choice('Sheriff','Aim','AimType','AimBot Type','Direct',{'Direct','Flick Shot'})
toggle('Sheriff','Aim','SilentAim','Silent Aim');toggle('Sheriff','Aim','Resolver','Resolver',true)
slider('Sheriff','Aim','Prediction','Prediction (ms)',60,0,200)
slider('Sheriff','Aim','FlickSpeed','Flick Speed',5,1,10)
slider('Sheriff','Aim','FlickReturn','Flick Return %',100,0,100)
toggle('Murderer','Melee','KillAura','Kill Aura');slider('Murderer','Melee','AuraRadius','Aura Radius',20,5,200)
toggle('Murderer','Melee','KillAll','Kill All');toggle('Murderer','Melee','KillGun','Kill Gun Players')
toggle('Murderer','Throwing','KnifeAim','Knife Throw Aimbot');toggle('Murderer','Throwing','AutoThrow','Auto Throw')
choice('Murderer','Throwing','KnifeMode','Target Mode','Smart',{'Smart','Nearest','Crosshair'})
slider('Murderer','Throwing','KnifeDistance','Max Distance',250,30,400)
slider('Murderer','Throwing','KnifeFOV','Aim FOV',360,10,360)
toggle('Murderer','Throwing','KnifeWall','Wall Check',true);toggle('Murderer','Throwing','KnifePredict','Predict Movement',true)
slider('Murderer','Throwing','KnifeLead','Lead %',100,0,150)
toggle('Murderer','Throwing','Sticky','Sticky Target',true);toggle('Murderer','Throwing','TargetMarker','Target Marker',true)
slider('Murderer','Throwing','AutoRange','Auto Range',70,20,200)
toggle('Visuals','Player ESP','ESP','Enable ESP')
for _,role in ipairs({'Murderer','Sheriff','Hero','Innocent','No Role'})do toggle('Visuals','Player ESP','Show'..role:gsub(' ',''),'Show '..role,true)end
slider('Visuals','Player ESP','ESPRange','Max Distance',1000,50,2000)
slider('Visuals','Player ESP','ESPHertz','ESP refresh rate',60,15,120)
toggle('Visuals','Player ESP','Visibility','Visibility Check');toggle('Visuals','Player ESP','DimHidden','Dim Hidden',true)
toggle('Visuals','Boxes','Boxes','Player Box',true)
toggle('Visuals','Boxes','BoxGlow','Box Glow',true)
choice('Visuals','Boxes','BoxStyle','Frame Style','Corners',{'Corners','Full'})
slider('Visuals','Boxes','BoxThickness','Line Thickness',1,.5,5,1)
slider('Visuals','Boxes','CornerLength','Corner Length',22,8,50)
toggle('Visuals','Boxes','BoxFill','Filled Box');slider('Visuals','Boxes','FillAlpha','Fill Strength',8,0,100)
toggle('Visuals','Boxes','Outline','Dark Outline',true)
toggle('Visuals','Skeleton and health','Skeleton','Skeleton');slider('Visuals','Skeleton and health','BoneWidth','Bone Thickness',1.5,.5,4,1)
toggle('Visuals','Skeleton and health','Health','Health Bar');toggle('Visuals','Skeleton and health','HealthNumber','Health Number')
toggle('Visuals','Text','Names','Player Name',true);choice('Visuals','Text','NameMode','Name Mode','Display name',{'Display name','Username','Both'})
toggle('Visuals','Text','RoleText','Role Text',true);toggle('Visuals','Text','Distance','Distance');toggle('Visuals','Text','Weapons','Weapon Text')
slider('Visuals','Text','TextSize','Text Size',11,8,18)
toggle('Visuals','Chams and lines','Chams','Chams');toggle('Visuals','Chams and lines','ChamsThrough','Through Walls')
slider('Visuals','Chams and lines','ChamAlpha','Fill Strength',45,0,100);toggle('Visuals','Chams and lines','ChamOutline','Chams Outline',true)
toggle('Visuals','Chams and lines','Tracers','Tracers');choice('Visuals','Chams and lines','TracerFrom','Start from','Bottom',{'Top','Center','Bottom'})
slider('Visuals','Chams and lines','LineWidth','Tracer Thickness',1,1,4)
toggle('Visuals','Chams and lines','Offscreen','Offscreen Arrows')
toggle('Visuals','Objects','GunESP','Dropped Gun ESP');toggle('Visuals','Objects','CoinESP','Coin ESP')
slider('Visuals','Objects','CoinRange','Coin Distance',300,20,2000)
choice('Visuals','Objects','CoinESPFilter','Coin Filter','All',{'All','SnowToken','Coin'})
toggle('Visuals','Objects','CoinESPWalls','Coin Through Walls',true)
slider('Visuals','Objects','CoinESPFill','Coin Fill Strength',35,0,100)
slider('Visuals','Objects','CoinESPOutline','Coin Outline Strength',100,0,100)
color('Visuals','Objects','CoinESPColor','Coin Color',{255,200,60})
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','General','AntiAFK','Anti AFK',true);slider('Settings','General','Stretch','Screen Stretch',0,0,100)
toggle('Settings','General','Trolly','Trolly NPC');toggle('Settings','General','TrollyDance','Trolly Dances');slider('Settings','General','TrollyVolume','Trolly Volume',100,0,100)
local hints={
 FarmMethod='Teleport waits at home and hops out to one coin at a time, pacing itself by TeleportSpeed. Under Map moves beneath the floor. Fast flies straight at each coin.',
 FarmSpeed='Under Map speed, in studs per second.',TeleportSpeed='Teleport speed, in studs per second.',FastSpeed='Fast speed, in studs per second.',
 TeleportHome='Where Teleport waits and returns after each coin. Lobby Spawn is the middle of the lobby spawns. Map Spawn is the closest spawn on the round map. Start Position is wherever you were when farming began.',
 CoinFilter='All takes every coin. SnowToken takes only the event coins. Coin takes only regular coins.',
 FarmOrder='Shortest Path avoids backtracking. Nearest takes the closest coin. Densest Cluster heads for piles of coins.',
 MaxCoinDistance='Skips coins farther away than this. 0 means no limit.',StuckTimeout='Seconds without getting closer before a coin is skipped.',
 Farm='Collects coins for you. The End key stops it.',Rejoin='Rejoins the game if you get kicked.',
 FarmGun='Grabs the dropped gun before going for coins.',FullShoot='Shoots the murderer once your bag is full.',FullRespawn='Resets your character once your bag is full.',
 AvoidMurder='Ignores coins within 28 studs of the murderer.',FullKill='Kills everyone once your bag is full, if you are the murderer.',
 WinInnocent='Waits at the lobby spawn while you are innocent.',WinSheriff='Goes to the lobby spawn and shoots the murderer as sheriff or hero.',
 WinMurder='Keeps attacking as murderer.',FarmEXP='Runs the sheriff or murderer routine for whichever role you get.',Prestige='Prestiges at level 100, up to prestige 10.',
 ZombieShoot='Shoots zombies while you are a survivor.',ZombieKill='Attacks everyone while you are a zombie.',
 BoxID='The box to open.',BoxCurrency='What to pay with. Auto tries the event currency first, then Coins, Gems and Key. The list comes from the box prices.',BoxDelay='Seconds between opens.',
 BoxAnimation='Plays the opening animation.',AutoBox='Keeps opening the selected box.',FloorPlan='Full-screen floor plan. F8 does the same.',
 InfJump='Jump again while in the air.',NoClip='Walk through walls.',CameraClip='Camera no longer gets blocked by walls.',AntiFling='Caps your velocity so you cannot be flung.',
 Fly='W/A/S/D to move, Space up, Left Ctrl down.',Speed='Overrides your walk speed.',SpeedMethod='WalkSpeed edits the humanoid. CFrame adds extra distance on top.',
 Jump='Overrides your jump power.',Spin='Spins your character.',Bhop='Jumps again on landing while you move.',
 FlySpeed='Studs per second.',SpinSpeed='Degrees per second.',Gravity='Only applies while Custom Gravity is on.',
 AimAssist='Hold right mouse to pull the camera toward the murderer.',AimResponse='How fast the camera follows. Lower is faster.',
 FOV='Shows the aim circle.',FOVSize='Circle radius in pixels.',FOVTransparency='0 is solid, 100 is invisible.',FOVFilled='Fills the aim circle.',FOVFill='Fill opacity, in percent.',
 BulletTracers='Draws a line for every confirmed gun shot.',KnifeTracers='Draws a line that follows each thrown knife.',TracerOthers='Also draws other players\' shots and throws, not only yours.',TracerWidth='Line width in studs.',TracerDuration='Seconds the line takes to fade.',
 AutoShoot='Shoots the murderer when you hold the gun.',AutoGun='Picks up a dropped gun within 10 studs.',Wallbang='Shoots through walls.',
 ShotTiming='Accurate waits 0.55 s between shots. Instant waits 0.15 s.',AimType='Direct snaps to the target. Flick Shot turns the camera briefly, then back.',
 SilentAim='Aims through the weapon code in the game. Needs a compatible game version.',Resolver='Uses recent movement to work out where the target really is.',
 Prediction='How far ahead to aim, in milliseconds.',FlickSpeed='How quick the flick is.',FlickReturn='How much of the flick turns back, in percent.',
 KillAura='Attacks players inside the radius.',AuraRadius='Radius in studs.',KillAll='Attacks everyone at any distance.',KillGun='Targets players holding the gun.',
 KnifeAim='Aims knife throws through the weapon code in the game.',AutoThrow='Throws at the target when it is inside Auto Range.',
 KnifeMode='Smart favors players with guns. Nearest is closest to you. Crosshair is closest to your cursor.',KnifeDistance='Farthest target, in studs.',KnifeFOV='Widest angle a target can be at.',
 KnifeWall='Skips targets behind walls.',KnifePredict='Leads the target using its movement.',KnifeLead='Scales the lead. 100 is normal.',Sticky='Keeps the same target until it is gone.',
 TargetMarker='Marks the current target.',AutoRange='Auto Throw only fires inside this many studs.',
 ESP='Draws boxes and info on players. The preview window shows the layout.',ESPRange='Hides players farther away than this, in studs.',ESPHertz='Updates per second.',
 Visibility='Checks if each player is in line of sight.',DimHidden='Dims players behind walls instead of hiding them.',
 Boxes='Box around each player.',BoxGlow='Soft glow around full boxes.',BoxStyle='Corners draws the corners only. Full draws the whole box.',BoxThickness='Line width in pixels.',
 CornerLength='Corner size, in percent of the box.',BoxFill='Fills the box.',FillAlpha='Fill opacity, in percent.',Outline='Dark outline on text and bars.',
 Skeleton='Draws the bones.',BoneWidth='Bone width in pixels.',Health='Health bar on the left of the box.',HealthNumber='Health as a number.',
 Names='Name above the box.',NameMode='Display name, username or both.',RoleText='Role next to the box.',Distance='Distance under the box.',Weapons='Held tool under the distance.',TextSize='Text size in pixels.',
 Chams='Highlights the whole character.',ChamsThrough='Shows highlights through walls.',ChamAlpha='Fill opacity, in percent.',ChamOutline='Thin outline on the highlight.',
 Tracers='Line from the screen edge to each player.',TracerFrom='Where the lines start.',LineWidth='Line width in pixels.',Offscreen='Arrows for players who are off screen.',
 GunESP='Highlights and labels the dropped gun.',CoinESP='Highlights the nearest coins. Roblox draws at most 31 highlights, so only the 31 nearest are lit.',CoinRange='Coins farther from the camera than this are not highlighted, in studs. The top of the slider means no limit.',
 CoinESPFilter='All lights every coin. SnowToken lights only the event coins. Coin lights only regular coins.',CoinESPWalls='Shows coin highlights through walls.',
 CoinESPFill='Fill opacity of the coin highlight, in percent.',CoinESPOutline='Outline opacity of the coin highlight, in percent.',CoinESPColor='Color of the coin highlight.',
 NoShadows='Turns off shadows.',NoLights='Turns off map lights.',NoPost='Turns off post-processing but keeps Anti-Glare.',NoParticles='Turns off particles and trails.',
 NoTextures='Strips textures.',Plastic='Swaps materials for plastic.',Darken='How dark Optimizer makes the world, in percent.',
 FPSUnlock='Raises the FPS cap to 9999 if your executor can.',LowGraphics='Drops graphics quality and simplifies materials.',SimplePlayers='Simplifies other players.',
 StopAnimations='Stops other players\' animations.',BackgroundSaver='Drops to 30 FPS while Roblox is in the background.',No3D='Stops 3D rendering. The menu stays up.',
 AntiAFK='Stops you being kicked for idling.',Stretch='Stretches the camera vertically.',Trolly='Shows the Trolly NPC.',TrollyDance='Lets Trolly dance.',TrollyVolume='Trolly volume, in percent.',
}
for _,r in ipairs(C.rows)do r.help=hints[r.key]end
local map={};for _,r in ipairs(C.rows)do map[r.key]=r end;C.byKey=map
function C.valid(key,value)
 local r=map[key];if not r then return false end
 if r.kind=='toggle'then return type(value)=='boolean' end
 if r.kind=='slider'then return type(value)=='number'and value==value and value>=r.min and value<=r.max end
 if r.kind=='dropdown'then return table.find(r.values,value)~=nil end
 if r.kind=='color'then return typeof(value)=='Color3'end
 return false
end
function C.values()
 local out={};for _,r in ipairs(C.rows)do out[r.key]=r.kind=='color'and Color3.fromRGB(table.unpack(r.default))or r.default end;return out
end
return C

end)()
modules.Context=(function()
local Context={}
function Context.new(Scope,Catalog)
 local h={scope=Scope.new(),catalog=Catalog,values=Catalog.values(),dead=false,roles={},roster={},errors={},status='Ready',farmStatus='Off'}
 for _,name in ipairs({'Players','RunService','UserInputService','ReplicatedStorage','TweenService','Lighting','TeleportService','HttpService','Debris','SoundService'})do h[name]=game:GetService(name)end
 h.me=h.Players.LocalPlayer;h.world=workspace
 h.changed=h.scope:own(Instance.new('BindableEvent'))
 h.cleanups={};h.setters={};h.profilePath='MM2Hub_v6_'..h.me.UserId..'.json';h.profiles={}
 function h:notify(message)
  self.status=tostring(message)
  if self.notification then self.notification(self.status)end
 end
 function h:fail(key,message)
  if self.errors[key]==message then return end;self.errors[key]=tostring(message);self:notify(key..': '..tostring(message))
 end
 function h:avatar(player)
  local c=(player or self.me).Character;local root=c and c:FindFirstChild('HumanoidRootPart');local hum=c and c:FindFirstChildOfClass('Humanoid')
  if not root or not hum or hum.Health<=0 then return nil,nil,nil end;return c,root,hum
 end
 function h:role(player)
  local row=self.roles[player.Name]
  if row and(row.Dead==true or row.Killed==true)then return nil,false end
  local c,r,hum=self:avatar(player);if not c then return nil,false end
  local name=row and row.Role or player:GetAttribute('Role')
  if player:GetAttribute('Alive')==false then return nil,false end
  if name=='Innocent'then local backpack=player:FindFirstChildOfClass('Backpack');if c:FindFirstChild('Gun')or backpack and backpack:FindFirstChild('Gun')then name='Hero'end end
  return name or 'No Role',true
 end
 function h:tool(name,equip)
  local c,_,hum=self:avatar();if not c then return nil end
  local t=c:FindFirstChild(name);if not t then local bp=self.me:FindFirstChildOfClass('Backpack');t=bp and bp:FindFirstChild(name);if t and equip then hum:EquipTool(t)end end
  return t
 end
 function h:map()
  local found,geometry,bin
  for _,m in ipairs(self.world:GetChildren())do
   if m.Name~='Lobby'and(m:IsA('Model')or m:IsA('Folder'))and(m:FindFirstChild('Spawns')or m:FindFirstChild('CoinContainer'))then
    if found then return nil end;found=m;geometry=m:FindFirstChild('Base')or m:FindFirstChild('Map')or m;bin=m:FindFirstChild('CoinContainer')
   end
  end
  return found,geometry,bin
 end
 -- The dropped gun is not always a direct child of workspace, so every GunDrop is tracked as it appears.
 local drops,watching=setmetatable({},{__mode='k'}),false
 local function remember(o)if o.Name=='GunDrop'then drops[o]=true end end
 local function dropPart(o)return o:IsA('BasePart')and o or o:FindFirstChildWhichIsA('BasePart',true)end
 function h:gunDrop()
  if not watching then
   watching=true;self.scope:connect(self.world.DescendantAdded,remember)
   for _,o in ipairs(self.world:GetDescendants())do remember(o)end
  end
  for o in pairs(drops)do
   local part=o.Parent and o:IsDescendantOf(self.world)and dropPart(o)
   if part then return o,part end
   if not o.Parent then drops[o]=nil end
  end
  for _,o in ipairs(self.world:GetChildren())do
   if o:IsA('Tool')and(o.Name=='Gun'or o:FindFirstChild('Shoot'))then
    local part=o:FindFirstChild('Handle')or o:FindFirstChildWhichIsA('BasePart');if part then return o,part end
   end
  end
 end
 function h:set(key,value)
  if not Catalog.valid(key,value)then return false,'Invalid setting: '..tostring(key)end
  if self.values[key]==value then return true end
  if self.setters[key]then
   local ran,ok,message=pcall(self.setters[key],value)
   if not ran then return false,tostring(ok)end
   if ok==false then return false,message end
  end
  if key=='Farm'and value then self:set('Fly',false)elseif key=='Fly'and value then self:set('Farm',false)end
  self.values[key]=value;self.changed:Fire(key,value)
  return true
 end
 function h:pack()
  local out={};for k,v in pairs(self.values)do if k~='FloorPlan'then out[k]=typeof(v)=='Color3'and{math.floor(v.R*255+.5),math.floor(v.G*255+.5),math.floor(v.B*255+.5)}or v end end
  return {version=1,values=out}
 end
 function h:apply(document)
  if type(document)~='table'or document.version~=1 or type(document.values)~='table'then return false,'Invalid v1 configuration'end
  local nextValues={}
  for _,r in ipairs(Catalog.rows)do
   local v=document.values[r.key]
   if v~=nil and r.key~='FloorPlan'then
    if r.kind=='color'and type(v)=='table'and #v==3 then
     for _,n in ipairs(v)do if type(n)~='number'or n~=n or n<0 or n>255 then return false,'Invalid color: '..r.key end end
     v=Color3.fromRGB(v[1],v[2],v[3])
    end
    if not Catalog.valid(r.key,v)then return false,'Invalid value: '..r.key end;nextValues[r.key]=v
   end
  end
  local effectiveFarm=nextValues.Farm;if effectiveFarm==nil then effectiveFarm=self.values.Farm end
  local effectiveFly=nextValues.Fly;if effectiveFly==nil then effectiveFly=self.values.Fly end
  if effectiveFarm and effectiveFly then return false,'Coin farm and Fly are mutually exclusive'end
  local before=table.clone(self.values)
  for _,r in ipairs(Catalog.rows)do if nextValues[r.key]~=nil then
   local ok,message=self:set(r.key,nextValues[r.key])
   if not ok then
    for _,previous in ipairs(Catalog.rows)do
     local key=previous.key
     if self.values[key]~=before[key]then
      if self.setters[key]then pcall(self.setters[key],before[key])end
      self.values[key]=before[key];self.changed:Fire(key,before[key])
     end
    end
    return false,'Configuration rolled back: '..tostring(message)
   end
  end end
  return true,'Configuration applied'
 end
 function h:saveProfile(name)
  if type(name)~='string'or not name:match('^[%w _%-]+$')or #name>32 then return false,'Use 1-32 letters, numbers, spaces, - or _'end
  self.profiles[name]=self:pack()
  if type(writefile)~='function'then return false,'Saved for this run; file storage is unavailable'end
  local ok,err=pcall(writefile,self.profilePath,self.HttpService:JSONEncode({version=1,profiles=self.profiles}));return ok,ok and 'Profile saved'or tostring(err)
 end
 if type(readfile)=='function'then
  local ok,body=pcall(readfile,h.profilePath)
  if ok and type(body)=='string'and #body<=262144 then local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if parsed and type(data)=='table'and data.version==1 and type(data.profiles)=='table'then h.profiles=data.profiles end end
 end
 local module=h.ReplicatedStorage:FindFirstChild('Modules');module=module and module:FindFirstChild('CurrentRoundClient')
 if module then local ok,round=pcall(require,module);if ok then h.round=round end end
 local function roster()h.roster=h.Players:GetPlayers()end
 roster();h.scope:connect(h.Players.PlayerAdded,roster);h.scope:connect(h.Players.PlayerRemoving,function(p)
  local nextRoster={};for _,player in ipairs(h.roster)do if player~=p then nextRoster[#nextRoster+1]=player end end;h.roster=nextRoster
  h.roles[p.Name]=nil;if h.selected==p.Name then h.selected=nil end
 end)
 function h:stepRoles()self.roles=self.round and self.round.PlayerData or{}end
 h:stepRoles()
 function h:destroy()
  if self.dead then return end;self.dead=true
  for i=#self.cleanups,1,-1 do pcall(self.cleanups[i])end
  self.scope:destroy()
 end
 return h
end
return Context

end)()
modules.Movement=(function()
local Movement={}
function Movement.new(h,Scope)
 local self={h=h,parts={},character=nil,flight=nil,motion=Scope.new(),savedPos=nil}
 h.cleanups[#h.cleanups+1]=function()self:stopMover();self.motion:destroy()end
 function self:stopMover()
  self.farming=false
  if self.flight then self.flight.velocity:Destroy();self.flight.gyro:Destroy();self.flight=nil end
  if not h.values.NoClip and not h.values.Fly then for part in pairs(self.parts)do self.motion:restore(part,'CanCollide')end end
  local c,_,hum=h:avatar();if hum then self.motion:restore(hum,'PlatformStand');self.motion:restore(hum,'AutoRotate')end
 end
 function self:mover(root,hum)
  if self.flight and self.flight.root~=root then self:stopMover()end
  if not self.flight then
   local velocity=Instance.new('BodyVelocity');velocity.Name='MM2HubMotion';velocity.MaxForce=Vector3.new(1e7,1e7,1e7);velocity.P=15000;velocity.Velocity=Vector3.zero;velocity.Parent=root
   local gyro=Instance.new('BodyGyro');gyro.Name='MM2HubOrientation';gyro.MaxTorque=Vector3.new(1e7,1e7,1e7);gyro.P=15000;gyro.D=600;gyro.CFrame=root.CFrame;gyro.Parent=root
   self.flight={root=root,velocity=velocity,gyro=gyro}
  end
  self.motion:patch(hum,'PlatformStand',true);self.motion:patch(hum,'AutoRotate',false)
  return self.flight
 end
 function self:move(destination,speed,dt)
  local _,root,hum=h:avatar();if not root then return false end
  local mover=self:mover(root,hum);local delta=destination-root.Position;local distance=delta.Magnitude
  mover.velocity.Velocity=distance>.05 and delta.Unit*math.min(speed,distance/math.max(dt,1/120))or Vector3.zero
  local flat=Vector3.new(delta.X,0,delta.Z);if flat.Magnitude>.1 then mover.gyro.CFrame=CFrame.lookAt(root.Position,root.Position+flat.Unit)end
  return distance<1.3
 end
 function self:partsFor(character)
  if self.character==character then return end
  self:stopMover();self.motion:restoreAll();self.character=character;self.parts={}
  if self.charAdded then self.charAdded:Disconnect();self.charAdded=nil end
  if not character then return end
  local function add(o)if o:IsA('BasePart')then self.parts[o]=true end end
  for _,o in ipairs(character:GetDescendants())do add(o)end
  self.charAdded=h.scope:connect(character.DescendantAdded,add)
 end
 h.scope:connect(h.UserInputService.JumpRequest,function()if h.values.InfJump then local _,_,hum=h:avatar();if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping)end end end)
 function self:step(dt)
  local v=h.values;local char,root,hum=h:avatar();self:partsFor(char);if not char then return end
  local noclip=v.NoClip or v.Fly or self.farming
  for part in pairs(self.parts)do
   if not part.Parent then self.parts[part]=nil
   elseif noclip then self.motion:patch(part,'CanCollide',false)else self.motion:restore(part,'CanCollide')end
  end
  if v.Speed and v.SpeedMethod=='WalkSpeed'then self.motion:patch(hum,'WalkSpeed',v.WalkSpeed)else self.motion:restore(hum,'WalkSpeed')end
  if v.Speed and v.SpeedMethod=='CFrame'and not v.Fly and not self.farming then root.CFrame+=hum.MoveDirection*math.max(0,v.WalkSpeed-hum.WalkSpeed)*math.min(dt,.05)end
  if v.Jump then self.motion:patch(hum,'UseJumpPower',true);self.motion:patch(hum,'JumpPower',v.JumpPower)else self.motion:restore(hum,'JumpPower');self.motion:restore(hum,'UseJumpPower')end
  if v.CameraClip then self.motion:patch(h.me,'DevCameraOcclusionMode',Enum.DevCameraOcclusionMode.Invisicam)else self.motion:restore(h.me,'DevCameraOcclusionMode')end
  if v.CustomGravity then self.motion:patch(h.world,'Gravity',v.Gravity)else self.motion:restore(h.world,'Gravity')end
  if v.AntiFling and not self.farming and not v.Fly and(root.AssemblyLinearVelocity.Magnitude>160 or root.AssemblyAngularVelocity.Magnitude>150)then root.AssemblyLinearVelocity=Vector3.zero;root.AssemblyAngularVelocity=Vector3.zero end
  if v.Bhop and hum.MoveDirection.Magnitude>.1 and hum.FloorMaterial~=Enum.Material.Air then hum.Jump=true end
  if v.Spin and not self.farming and not v.Fly then root.CFrame*=CFrame.Angles(0,math.rad(v.SpinSpeed)*dt,0)end
  if v.Fly then
   local camera=h.world.CurrentCamera;if not camera then return end
   local direction=Vector3.zero
   if not h.UserInputService:GetFocusedTextBox()then
    local input=h.UserInputService
    if input:IsKeyDown(Enum.KeyCode.W)then direction+=camera.CFrame.LookVector end
    if input:IsKeyDown(Enum.KeyCode.S)then direction-=camera.CFrame.LookVector end
    if input:IsKeyDown(Enum.KeyCode.A)then direction-=camera.CFrame.RightVector end
    if input:IsKeyDown(Enum.KeyCode.D)then direction+=camera.CFrame.RightVector end
    if input:IsKeyDown(Enum.KeyCode.Space)then direction+=Vector3.yAxis end
    if input:IsKeyDown(Enum.KeyCode.LeftControl)then direction-=Vector3.yAxis end
   end
   local mover=self:mover(root,hum);mover.velocity.Velocity=direction.Magnitude>.01 and direction.Unit*v.FlySpeed or Vector3.zero;mover.gyro.CFrame=camera.CFrame
  elseif not self.farming and self.flight then self:stopMover()end
 end
 return self
end
return Movement

end)()
modules.Combat=(function()
local Combat={}
function Combat.new(h,Scope)
 local self={nextShot=0,nextThrow=0,nextMelee=0,targets={},history={},hooks={},effects=Scope.new()}
 local gui=h.scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubAim';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900001;gui.Parent=h.me:WaitForChild('PlayerGui')
 local circle=Instance.new('Frame');circle.AnchorPoint=Vector2.new(.5,.5);circle.BorderSizePixel=0;circle.Parent=gui
 local corner=Instance.new('UICorner');corner.CornerRadius=UDim.new(1,0);corner.Parent=circle
 local stroke=Instance.new('UIStroke');stroke.Thickness=1;stroke.Parent=circle
 local marker=Instance.new('BillboardGui');marker.Size=UDim2.fromOffset(100,24);marker.AlwaysOnTop=true;marker.StudsOffsetWorldSpace=Vector3.new(0,3.5,0);marker.Enabled=false;marker.Parent=gui
 local label=Instance.new('TextLabel');label.Size=UDim2.fromScale(1,1);label.BackgroundTransparency=1;label.Text='TARGET';label.Font=Enum.Font.GothamBold;label.TextSize=12;label.TextColor3=Color3.fromRGB(240,95,115);label.TextStrokeTransparency=.3;label.Parent=marker
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true
 function self:findRole(name)
  for _,p in ipairs(h.roster)do if p~=h.me then local role,alive=h:role(p);if alive and role==name then return p end end end
 end
 function self:visible(player,point)
  local camera=h.world.CurrentCamera;if not camera then return false end
  ray.FilterDescendantsInstances={h.me.Character,gui};local hit=h.world:Raycast(camera.CFrame.Position,point-camera.CFrame.Position,ray)
  return not hit or hit.Instance:IsDescendantOf(player.Character)
 end
 function self:point(player,knife)
  local char,root=h:avatar(player);if not char then return nil end
  local part=char:FindFirstChild('Head')or root;local velocity=root.AssemblyLinearVelocity
  local old=self.history[player];local now=os.clock()
  if h.values.Resolver and old and now-old.time>.025 and now-old.time<.5 then
   local measured=(root.Position-old.position)/(now-old.time)
   if measured.Magnitude<100 then velocity=measured end
  end
  if velocity.Magnitude>100 then velocity=velocity.Unit*100 end
  local delay=knife and(h.values.KnifePredict and h.values.KnifeLead/100*.12 or 0)or h.values.Prediction/1000
  return part.Position+velocity*delay,root
 end
 function self:selectKnife()
  local camera=h.world.CurrentCamera;local _,own=h:avatar();if not camera or not own then return nil end
  local v=h.values;local best,score=nil,math.huge
  for _,player in ipairs(h.roster)do
   if player~=h.me then
    local role,alive=h:role(player);local point,root=self:point(player,true)
    if alive and point and role~='Murderer'then
     local distance=(root.Position-own.Position).Magnitude;local screen,onscreen=camera:WorldToViewportPoint(point)
     local direction=point-camera.CFrame.Position
     local angle=direction.Magnitude>.01 and math.deg(math.acos(math.clamp(camera.CFrame.LookVector:Dot(direction.Unit),-1,1)))or 0
     if distance<=v.KnifeDistance and angle<=v.KnifeFOV/2 and(not v.KnifeWall or self:visible(player,point))then
      local value=distance
      if v.KnifeMode=='Crosshair'then value=onscreen and(Vector2.new(screen.X,screen.Y)-camera.ViewportSize/2).Magnitude or math.huge
      elseif v.KnifeMode=='Smart'then value=distance*((role=='Sheriff'or role=='Hero')and .45 or 1)end
      if v.Sticky and self.knifeTarget==player then value*=.7 end
      if value<score then best,score=player,value end
     end
    end
   end
  end
  self.knifeTarget=best;return best
 end
 -- Tracers follow the game's own signals, so manual shots, auto shots and other players' shots all draw:
 -- WeaponService.GunFired(handle, origin, endPoint, hit) for bullets, the 'ThrowingKnife' tag for knives.
 local function anchorPoint(position)
  local part=Instance.new('Part');part.Name='MM2HubTracer';part.Anchored=true;part.CanCollide=false;part.CanQuery=false;part.CanTouch=false;part.Transparency=1;part.Size=Vector3.one*.2
  part.CFrame=CFrame.new(position);Instance.new('Attachment',part);part.Parent=h.world;return part
 end
 local function mineHandle(handle)
  local character=h.me.Character;return typeof(handle)=='Instance'and character~=nil and handle:IsDescendantOf(character)
 end
 local function startBeam(a,b)
  local v=h.values;local first,second=anchorPoint(a),anchorPoint(b)
  local beam=Instance.new('Beam');beam.Attachment0=first.Attachment;beam.Attachment1=second.Attachment;beam.FaceCamera=true;beam.LightEmission=1;beam.LightInfluence=0;beam.Segments=1
  beam.Color=ColorSequence.new(v.TracerColor);beam.Width0=v.TracerWidth;beam.Width1=v.TracerWidth;beam.Parent=first
  self.effects:own(first);self.effects:own(second)
  if #self.effects.objects>120 then for i=#self.effects.objects,1,-1 do if not self.effects.objects[i].Parent then table.remove(self.effects.objects,i)end end end
  return beam,first,second
 end
 local function fadeBeam(beam,first,second)
  local duration=h.values.TracerDuration
  h.TweenService:Create(beam,TweenInfo.new(duration,Enum.EasingStyle.Linear),{Width0=0,Width1=0}):Play()
  h.Debris:AddItem(first,duration+.2);h.Debris:AddItem(second,duration+.2)
 end
 local lastGun=setmetatable({},{__mode='k'})
 function self:gunShot(handle,from,to)
  if h.dead or not h.values.BulletTracers then return end
  if typeof(from)=='Instance'then from=from:IsA('BasePart')and from.Position or from:IsA('Attachment')and from.WorldPosition or nil end
  if typeof(from)~='Vector3'or typeof(to)~='Vector3'then return end
  if not h.values.TracerOthers and not mineHandle(handle)then return end
  if typeof(handle)=='Instance'then lastGun[handle]=os.clock()end
  fadeBeam(startBeam(from,to))
 end
 self.flights={}
 function self:knifeThrown(model)
  if h.dead or not h.values.KnifeTracers then return end
  local blade=model:WaitForChild('BladePosition',5);if not blade or h.dead or not model.Parent then return end
  local direction=model:GetAttribute('Direction');local speed=tonumber(model:GetAttribute('ThrowSpeed'))or 96
  if typeof(direction)~='Vector3'or direction.Magnitude<.01 then return end
  local origin=blade.Position;local link=model:FindFirstChild('HandleLink');local _,root=h:avatar()
  local mine=(link and mineHandle(link.Value))or(root~=nil and(root.Position-origin).Magnitude<12)
  if not h.values.TracerOthers and not mine then return end
  local beam,first,second=startBeam(origin,origin)
  self.flights[model]={beam=beam,first=first,second=second,origin=origin,direction=direction.Unit,speed=speed,started=os.clock(),last=origin}
 end
 function self:stepFlights()
  local now=os.clock()
  for model,f in pairs(self.flights)do
   if not f.second.Parent then self.flights[model]=nil
   elseif not model.Parent or now-f.started>8 then fadeBeam(f.beam,f.first,f.second);self.flights[model]=nil
   else
    local visual=model:FindFirstChild('KnifeVisual')
    f.last=visual and visual:IsA('BasePart')and visual.Position or f.origin+f.direction*f.speed*(now-f.started)
    f.second.CFrame=CFrame.new(f.last)
   end
  end
 end
 do
  local services=h.ReplicatedStorage:FindFirstChild('ClientServices');local module=services and services:FindFirstChild('WeaponService')
  local ok,weapon=false,nil;if module then ok,weapon=pcall(require,module)end
  local fired=ok and type(weapon)=='table'and weapon.GunFired
  if fired and fired:IsA('RemoteEvent')then h.scope:connect(fired.OnClientEvent,function(handle,from,to)self:gunShot(handle,from,to)end)
  else h:fail('Tracers','WeaponService.GunFired is unavailable; bullet tracers are off')end
  -- Older servers send WeaponEvents.GunBeam(handle, endPoint) instead; skip it when GunFired already drew the same shot.
  local events=h.ReplicatedStorage:FindFirstChild('WeaponEvents');local beamEvent=events and events:FindFirstChild('GunBeam')
  if beamEvent and beamEvent:IsA('RemoteEvent')then h.scope:connect(beamEvent.OnClientEvent,function(handle,to)
   if typeof(handle)~='Instance'or not handle:IsA('BasePart')or os.clock()-(lastGun[handle]or 0)<.15 then return end
   self:gunShot(handle,handle.Position,to)
  end)end
  local collection=game:GetService('CollectionService')
  h.scope:connect(collection:GetInstanceAddedSignal('ThrowingKnife'),function(model)task.spawn(self.knifeThrown,self,model)end)
 end
 function self:shoot(player)
  local now=os.clock();if now<self.nextShot then return false end
  player=player or self:findRole('Murderer');if not player then return false end
  local gun=h:tool('Gun',true);local _,own=h:avatar();local point=self:point(player,false)
  if not gun or not own or not point then return false end
  if not h.values.Wallbang and not self:visible(player,point)then return false end
  local remote=gun:FindFirstChild('Shoot');if not remote or not remote:IsA('RemoteEvent')then h:fail('Gun','Shoot remote is unavailable');return false end
  self.nextShot=now+(h.values.ShotTiming=='Instant'and .15 or .55)
  local handle=gun:FindFirstChild('Handle');local origin=handle and handle.Position or own.Position
  if h.values.AimType=='Flick Shot'then
   local camera=h.world.CurrentCamera
   if camera then
    local before=camera.CFrame;local flick=CFrame.lookAt(before.Position,point);camera.CFrame=flick
    task.delay(.02+(10-h.values.FlickSpeed)*.007,function()
     if not h.dead and camera==h.world.CurrentCamera and camera.CFrame==flick then camera.CFrame=flick:Lerp(before,h.values.FlickReturn/100)end
    end)
   end
  end
  local ok,err=pcall(remote.FireServer,remote,CFrame.lookAt(origin,point),CFrame.new(point))
  if not ok then h:fail('Gun',tostring(err));return false end;return true
 end
 function self:throw(player)
  local now=os.clock();if now<self.nextThrow then return false end
  player=player or self:selectKnife();if not player then return false end
  local knife=h:tool('Knife',true);local point=self:point(player,true);local events=knife and knife:FindFirstChild('Events');local remote=events and events:FindFirstChild('KnifeThrown');local handle=knife and knife:FindFirstChild('Handle')
  if not remote or not remote:IsA('RemoteEvent')or not handle or not point then return false end
  self.nextThrow=now+.8;local ok,err=pcall(remote.FireServer,remote,handle.CFrame,CFrame.new(point))
  if not ok then h:fail('Knife',tostring(err));return false end;return true
 end
 -- The knife only reports hits inside the window KnifeStabbed opens (its own client waits 0.85 s between stabs),
 -- so stab first and report each victim's root through HandleTouched, which is what its Handle.Touched handler sends.
 function self:killPass(all,selected)
  local now=os.clock();if now<self.nextMelee then return end
  local knife=h:tool('Knife',true);local _,own=h:avatar()
  local events=knife and knife:FindFirstChild('Events');local stabbed=events and events:FindFirstChild('KnifeStabbed');local touched=events and events:FindFirstChild('HandleTouched')
  if not own or not stabbed or not touched or knife:GetAttribute('Disabled')==true then return end
  local victims={}
  for _,p in ipairs(h.roster)do if p~=h.me and(not selected or p.Name==selected)then
   local role,alive=h:role(p);local _,root=h:avatar(p)
   local armed=role=='Sheriff'or role=='Hero'
   if alive and root and role~='Murderer'and(all or(root.Position-own.Position).Magnitude<=h.values.AuraRadius)and(not h.values.KillGun or armed or h.values.KillAll or selected)then victims[#victims+1]=root end
  end end
  if #victims==0 then return end
  self.nextMelee=now+.9
  pcall(stabbed.FireServer,stabbed)
  for _,root in ipairs(victims)do pcall(touched.FireServer,touched,root)end
 end
 function self:restoreHooks()
  for _,entry in ipairs(self.hooks)do if entry.module[entry.key]==entry.wrapper then entry.module[entry.key]=entry.original end end;self.hooks={}
 end
 function self:installHooks()
  if #self.hooks>0 then return true end
  local services=h.ReplicatedStorage:FindFirstChild('ClientServices');local module=services and services:FindFirstChild('WeaponService')
  if not module then return false,'WeaponService module is unavailable in this version'end
  local ok,weapon=pcall(require,module);if not ok or type(weapon)~='table'then return false,'WeaponService did not return a table'end
  for _,key in ipairs({'GetMouseTargetCFrame','GetTargetPosition'})do
   if type(weapon[key])=='function'then
    local original=weapon[key]
    local function wrapper(...)
     if not h.dead then
      local knife=h:tool('Knife')and h.values.KnifeAim
      local target=knife and self.knifeTarget or h.values.SilentAim and self:findRole('Murderer')or nil
      local point=target and self:point(target,knife)
      if point and(not knife or not h.values.KnifeWall or self:visible(target,point))then return CFrame.new(point)end
     end
     return original(...)
    end
    local installed=pcall(function()weapon[key]=wrapper end)
    if installed then self.hooks[#self.hooks+1]={module=weapon,key=key,original=original,wrapper=wrapper}end
   end
  end
  return #self.hooks>0,'This WeaponService has no supported aim functions'
 end
 for _,key in ipairs({'SilentAim','KnifeAim'})do h.setters[key]=function(value)if value then return self:installHooks()end;return true end end
 function self:pickup()
  if h:tool('Gun')then return end
  local char,root=h:avatar();if not root then return end
  local _,part=h:gunDrop()
  if part and(root.Position-part.Position).Magnitude<10 and type(firetouchinterest)=='function'then pcall(firetouchinterest,root,part,0);pcall(firetouchinterest,root,part,1)end
 end
 function self:step(now)
  local v=h.values
  if not v.KnifeAim and not v.SilentAim and #self.hooks>0 then self:restoreHooks()end
  if v.KnifeAim or v.AutoThrow then self:selectKnife()else self.knifeTarget=nil end
  local point,root
  if self.knifeTarget then point,root=self:point(self.knifeTarget,true)end
  marker.Enabled=v.TargetMarker and(v.KnifeAim or v.AutoThrow)and root~=nil;marker.Adornee=root
  if v.AutoThrow and root then local _,own=h:avatar();if own and(root.Position-own.Position).Magnitude<=v.AutoRange then self:throw(self.knifeTarget)end end
  if v.AutoShoot then self:shoot()end
  if v.AutoGun then self:pickup()end
  if v.KillAura or v.KillAll or v.KillGun then self:killPass(v.KillAll or v.KillGun)end
  for _,p in ipairs(h.roster)do local _,r=h:avatar(p);if r then self.history[p]={time=now,position=r.Position}else self.history[p]=nil end end
 end
 h.scope:connect(h.Players.PlayerRemoving,function(p)self.history[p]=nil end)
 h.scope:connect(h.RunService.PreRender,function(dt)
  self:stepFlights()
  local v=h.values;local camera=h.world.CurrentCamera;if not camera then return end
  local mouse=h.UserInputService:GetMouseLocation()
  circle.Visible=v.FOV;circle.Position=UDim2.fromOffset(mouse.X,mouse.Y);circle.Size=UDim2.fromOffset(v.FOVSize*2,v.FOVSize*2);circle.BackgroundColor3=v.FOVColor;circle.BackgroundTransparency=v.FOVFilled and 1-v.FOVFill/100 or 1;stroke.Color=v.FOVColor;stroke.Transparency=v.FOVTransparency/100
  if v.AimAssist and h.UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)and not h.UserInputService:GetFocusedTextBox()then
   local target=self:findRole('Murderer');local point=target and self:point(target,false)
   if point then local screen,visible=camera:WorldToViewportPoint(point)
    if visible and(Vector2.new(screen.X,screen.Y)-mouse).Magnitude<=v.FOVSize and self:visible(target,point)then camera.CFrame=camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position,point),1-math.exp(-math.min(dt,.1)/v.AimResponse))end
   end
  end
 end)
 h.scope:connect(h.UserInputService.InputBegan,function(input,processed)if not processed and not h.UserInputService:GetFocusedTextBox()and input.KeyCode==Enum.KeyCode.Q then self:shoot()end end)
 h.cleanups[#h.cleanups+1]=function()self:restoreHooks();self.effects:destroy()end
 return self
end
return Combat

end)()
modules.Farm=(function()
local Farm={}
local MAP_REACH=1500 -- shortcut: fixed reach in studs; coins farther than this mean we are not in the map, add a setting if a map ever needs more
local TELEPORT_DEPTH=2.8 -- studs below the coin; unverified in a live round, raise it if the server still ignores the touch
function Farm.new(h,movement,combat)
 local self={tp={},blocked={},collected=0,activeTime=0,stuck=0,coins={},bin=nil,target=nil,phase='select',arrived=0,skip={},fullAt=nil,gunAt=0,progressAt=0,lastDistance=math.huge}
 local connections={}
 local function clear()
  for _,c in ipairs(connections)do c:Disconnect()end;connections={};self:unblock();self.coins={};self.skip={};self.target=nil;self.phase='select'
 end
 h.cleanups[#h.cleanups+1]=clear
 h.scope:connect(h.changed.Event,function(key)
  if key=='Farm'or key=='FarmMethod'or key=='TeleportHome'then self:unblock();self.tp={};self.home=nil;self.target=nil;self.phase='select';self.fullAt=nil;if not h.values.Fly then movement:stopMover()end end
 end)
 h.setters.Prestige=function(enabled)
  if not enabled then return true end
  local modules=h.ReplicatedStorage:FindFirstChild('Modules');local profile=modules and modules:FindFirstChild('ProfileData');local level=modules and modules:FindFirstChild('LevelModule')
  if not profile or not level then return false,'ProfileData / LevelModule unavailable'end
  local ok,p=pcall(require,profile);local valid,l=pcall(require,level)
  if not ok or not valid or type(p)~='table'or type(l)~='table'or type(l.GetLevel)~='function'then return false,'Prestige data is unavailable'end
  self.profile=p;self.levelModule=l;return true
 end
 function self:bind(bin)
  if bin==self.bin then return end;clear();self.bin=bin
  if not bin then return end
  local function add(o)if o:IsA('BasePart')and o.Name=='Coin_Server'then self.coins[o]=true end end
  connections[#connections+1]=bin.ChildAdded:Connect(add)
  connections[#connections+1]=bin.ChildRemoved:Connect(function(o)
   self.coins[o]=nil;self.skip[o]=nil
   if self.target==o then self.target=nil;if h.values.Farm then self.collected+=1;self.stuck=0 end end
  end)
  for _,o in ipairs(bin:GetChildren())do add(o)end
 end
 -- Teleport mode waits at one fixed spot (a map spawn, nearest to where we are) and goes back to it after every coin.
 function self:spawnPoint(folder,root)
  local best,distance
  if not folder then return nil end
  if folder then for _,spawn in ipairs(folder:GetDescendants())do if spawn:IsA('BasePart')then
   local d=(spawn.Position-root.Position).Magnitude;if not distance or d<distance then best,distance=spawn,d end
  end end end
  return best and CFrame.new(best.Position+Vector3.new(0,4,0))or nil
 end
 -- Where Teleport waits: the lobby (centre of its spawns), the nearest spawn on the round map, or where we started.
 function self:homePoint(map,root,mode)
  if mode=='Start Position'then return root.CFrame,true end
  if mode=='Lobby Spawn'then
   local lobby=h.world:FindFirstChild('RegularLobby')or h.world:FindFirstChild('Lobby')
   local folder=lobby and lobby:FindFirstChild('Spawns')
   local sum,count=Vector3.zero,0
   if folder then for _,part in ipairs(folder:GetDescendants())do if part:IsA('BasePart')then sum+=part.Position;count+=1 end end end
   if count>0 then return CFrame.new(sum/count+Vector3.new(0,4,0)),true end
   return root.CFrame,false
  end
  local point=self:spawnPoint(map:FindFirstChild('Spawns'),root)
  return point or root.CFrame,point~=nil
 end
 -- Only the coin being collected stays touchable, so passing others cannot be collected out of pace.
 function self:blockOthers(target)
  for coin in pairs(self.blocked)do
   if coin==target or not coin.Parent then if coin.Parent then pcall(function()coin.CanTouch=true end)end;self.blocked[coin]=nil end
  end
  for coin in pairs(self.coins)do
   if coin~=target and not self.blocked[coin]and coin.Parent and coin.CanTouch then self.blocked[coin]=true;pcall(function()coin.CanTouch=false end)end
  end
 end
 function self:unblock()
  for coin in pairs(self.blocked)do if coin.Parent and not coin:GetAttribute('Collected')then pcall(function()coin.CanTouch=true end)end end
  self.blocked={}
 end
 h.cleanups[#h.cleanups+1]=function()self:unblock()end
 function self:resetStats()self.collected=0;self.activeTime=0;self.stuck=0 end
 function self:touch(part)
  if type(firetouchinterest)~='function'then return end
  local char,root=h:avatar();if not root or not part or not part.Parent then return end
  local parts={}
  local head=char:FindFirstChild('Head');if head then parts[#parts+1]=head end
  for _,child in ipairs(char:GetChildren())do if child:IsA('Accessory')then local handle=child:FindFirstChild('Handle');if handle then parts[#parts+1]=handle end end end
  for _,name in ipairs({'UpperTorso','Torso','HumanoidRootPart','LowerTorso'})do local limb=char:FindFirstChild(name);if limb then parts[#parts+1]=limb end end
  for _,limb in ipairs(parts)do pcall(firetouchinterest,limb,part,0);pcall(firetouchinterest,limb,part,1)end
 end
 function self:gun()
  local own=h:tool('Gun');if own then return nil end
  local _,part=h:gunDrop();return part
 end
 -- A coin counts only while the server still treats it as live: not collected, still touchable, and passing the coin filter.
 function self:okCoin(coin)
  if not coin or not coin.Parent or coin:GetAttribute('Collected')or coin:GetAttribute('Delete')or coin:GetAttribute('RoundEnd')then return false end
  if not coin:FindFirstChild('TouchInterest')then return false end
  local visual=coin:FindFirstChild('CoinVisual')
  local id=coin:GetAttribute('CoinID');if id==nil and visual then id=visual:GetAttribute('CoinID')end
  local filter=h.values.CoinFilter
  return filter=='All'or id==nil or tostring(id)==filter
 end
 function self:pick(root,now,from)
  local v=h.values;local limit=v.MaxCoinDistance;local origin=from or root.Position
  local murderer=combat:findRole('Murderer');local mr
  if murderer then local _,mroot=h:avatar(murderer);mr=mroot end
  local list={}
  for coin in pairs(self.coins)do
   if coin.Parent==self.bin and self:okCoin(coin)and(self.skip[coin]or 0)<=now then
    local d=(coin.Position-origin).Magnitude
    if(limit==0 or d<=limit)and not(v.AvoidMurder and mr and(coin.Position-mr.Position).Magnitude<28)then list[#list+1]={coin=coin,d=d}end
   end
  end
  if #list==0 then return nil end
  table.sort(list,function(a,b)return a.d<b.d end)
  if v.FarmOrder=='Nearest'or #list==1 then return list[1].coin end
  -- Only the ten nearest are scored, each against at most 24 neighbours, so a big map stays cheap.
  local best,score=nil,math.huge
  for i=1,math.min(#list,10)do
   local c=list[i];local near,count=math.huge,0
   for k=1,math.min(#list,24)do if k~=i then
    local gap=(list[k].coin.Position-c.coin.Position).Magnitude
    if gap<near then near=gap end;if gap<20 then count+=1 end
   end end
   local s=v.FarmOrder=='Densest Cluster'and c.d-5*count or c.d+(near<math.huge and near*.6 or 0)
   if s<score then best,score=c.coin,s end
  end
  return best
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Include;ray.RespectCanCollide=true
 function self:below(coin,geometry)
  ray.FilterDescendantsInstances={geometry}
  local hit=h.world:Raycast(coin.Position+Vector3.new(0,1,0),Vector3.new(0,-14,0),ray)
  return Vector3.new(coin.Position.X,(hit and hit.Position.Y or coin.Position.Y)-3.8,coin.Position.Z)
 end
 function self:isFull()
  local monitor=h.monitor;local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot()
  if snapshot then for _,row in pairs(snapshot.rows)do if row.active and row.limit and row.value>=row.limit then return true end end end
  return false
 end
 function self:lobby(root)
  local lobby=h.world:FindFirstChild('Lobby');local spawns=lobby and lobby:FindFirstChild('Spawns');local spot=spawns and spawns:FindFirstChildWhichIsA('BasePart',true)
  if spot and(root.Position-spot.Position).Magnitude>30 then root.CFrame=spot.CFrame+Vector3.new(0,4,0)end
 end
 -- Teleport: wait at home, jump to one coin at a time, touch it until the server takes it, go home again.
 -- The server expects travel time between pickups, so the next jump waits TeleportSpeed studs per second from the last coin.
 function self:teleportStep(root,hum,now,dt)
  local v=h.values;local t=self.tp
  movement:mover(root,hum).velocity.Velocity=Vector3.zero
  local function home(force)
   if force or(root.Position-self.home.Position).Magnitude>6 then root.CFrame=self.home end
   root.AssemblyLinearVelocity=Vector3.zero
  end
  local coin=t.coin
  if coin then
   local live=t.gun and coin.Parent~=nil and not h:tool('Gun')or not t.gun and self:okCoin(coin)
   if not live then
    if t.touching and not t.gun then self.collected+=1;self.stuck=0;t.lastAt=now;t.lastPos=coin.Position end
    t.coin,t.touching,t.gun=nil,false,false;home(true);return
   end
   if t.touching and now-t.touchAt>.9 or now-t.since>20 then
    self.skip[coin]=now+10;self.stuck+=1;t.coin,t.touching,t.gun=nil,false,false;home(true);return
   end
  end
  if not t.coin then
   local gun=v.FarmGun and self:gun()or nil
   local target=gun or self:pick(root,now,t.lastPos)
   if not target then self:unblock();h.farmStatus='Waiting for pickups';home(false);return end
   t.coin,t.gun,t.touching,t.since=target,gun~=nil,false,now
   if not t.gun then self:blockOthers(target)end
   coin=target
  elseif now-(t.blockAt or 0)>.5 and not t.gun then t.blockAt=now;self:blockOthers(coin)end
  h.farmStatus='Farming: Teleport ('..v.TeleportHome..')';self.activeTime+=dt
  local ready=now
  if not t.gun and t.lastPos then
   local gap=(coin.Position-t.lastPos).Magnitude
   if gap<1000 then ready=t.lastAt+gap/v.TeleportSpeed end
  end
  if not t.touching and now<ready-.1 then home(false);return end
  -- Same offset the Under Map method touches from; the gun drop is picked up from where it lies.
  root.CFrame=CFrame.new(t.gun and coin.Position or coin.Position-Vector3.new(0,TELEPORT_DEPTH,0));root.AssemblyLinearVelocity=Vector3.zero
  if not t.touching then t.touching,t.touchAt=true,now end
  self:touch(coin)
 end
 function self:step(dt,now)
  local map,geometry,bin=h:map();self:bind(bin)
  local char,root,hum=h:avatar();local role,alive=h:role(h.me);local v=h.values
  if not char or not alive or not map then h.farmStatus='Waiting for round';if not v.Fly then movement:stopMover()end;return end
  -- 'No Role' means the server has not put us in this round (lobby, spectating, joined late). Never move in that state.
  if role=='No Role'then h.farmStatus='Waiting: not in this round';self.target=nil;if not v.Fly then movement:stopMover()end;return end
  if v.Prestige and now>=(self.prestigeAt or 0)then
   self.prestigeAt=now+2
   local ok,level=pcall(self.levelModule.GetLevel,self.profile.NewXP)
   local rem=h.ReplicatedStorage:FindFirstChild('Remotes');rem=rem and rem:FindFirstChild('Inventory');rem=rem and rem:FindFirstChild('Prestige')
   if ok and tonumber(level)and level>=100 and(tonumber(self.profile.Prestige)or 0)<10 and now>=(self.lastPrestige or 0)then
    if rem and rem:IsA('RemoteEvent')then self.lastPrestige=now+15;rem:FireServer()end
   end
  end
  if v.ZombieShoot and role=='Survivor'then
   movement:stopMover();local zombie=combat:findRole('Zombie');if zombie then combat:shoot(zombie)end;h.farmStatus='Zombies: shooting';return
  end
  if v.ZombieKill and role=='Zombie'then movement:stopMover();combat:killPass(true);h.farmStatus='Zombies: attacking';return end
  if (v.WinMurder or v.FarmEXP)and(role=='Murderer'or role=='Zombie')then movement:stopMover();combat:killPass(true);h.farmStatus='Role farm: attacking';return end
  if (v.WinSheriff or v.FarmEXP)and(role=='Sheriff'or role=='Hero'or role=='Survivor')then movement:stopMover();self:lobby(root);combat:shoot();h.farmStatus='Role farm: shooting';return end
  if v.WinInnocent and role=='Innocent'then movement:stopMover();self:lobby(root);h.farmStatus='Role farm: surviving';return end
  if not v.Farm then h.farmStatus='Off';self.fullAt=nil;if not v.Fly then movement:stopMover()end;return end
  if self:isFull()then
   h.farmStatus='Full bag';movement:stopMover()
   if not self.fullAt then self.fullAt=now end
   if v.FullShoot then combat:shoot()end
   if v.FullKill and role=='Murderer'then combat:killPass(true)end
   if v.FullRespawn and now-self.fullAt>1 then hum.Health=0 end
   return
  end
  self.fullAt=nil
  if self.recoverAt and now<self.recoverAt then h.farmStatus='Recovering';return end
  movement.farming=true
  if v.FarmMethod=='Teleport'then
   if not self.home or self.homeMap~=map then
    local point,found=self:homePoint(map,root,v.TeleportHome);self.home,self.homeMap=point,map
    if not found then h:notify('No '..string.lower(v.TeleportHome)..' found. Waiting where you are.')end
   end
   return self:teleportStep(root,hum,now,dt)
  end
  local target=self.target
  if not target or not target.Parent or target:GetAttribute('Collected')then
   target=v.FarmGun and self:gun()or nil;target=target or self:pick(root,now)
   self.target=target;self.phase='go';self.progressAt=now;self.lastDistance=math.huge
  end
  if target and(target.Position-root.Position).Magnitude>MAP_REACH then
   h.farmStatus='Waiting: not in the map area';self.target=nil;if not v.Fly then movement:stopMover()end;return
  end
  if not target then
   h.farmStatus='Waiting for pickups';if movement.flight then movement.flight.velocity.Velocity=Vector3.zero end;return end
  h.farmStatus='Farming: '..v.FarmMethod..(v.FarmMethod=='Teleport'and' ('..v.TeleportHome..')'or'');self.activeTime+=dt
  local distance=(target.Position-root.Position).Magnitude
  if distance<self.lastDistance-.2 then self.progressAt=now;self.lastDistance=distance end
  if now-self.progressAt>v.StuckTimeout then
   self.skip[target]=now+3;self.target=nil;self.phase='select';self.stuck+=1
   if self.stuck>=3 then self.stuck=0;movement:stopMover();self.recoverAt=now+.5 end
   return
  end
  if v.FarmMethod=='Fast'then
   if movement:move(target.Position,v.FastSpeed,dt)then self:touch(target);self.skip[target]=now+1;self.target=nil end
  else
   if self.phase=='go'then
    local destination=self:below(target,geometry)
    if movement:move(destination,v.FarmSpeed,dt)then self.phase='touch';self.arrived=now end
   else
    movement:move(target.Position+Vector3.new(0,-2.8,0),v.FarmSpeed,dt);self:touch(target)
    if now-self.arrived>.45 then self.skip[target]=now+1;self.target=nil end
   end
  end
 end
 h.scope:connect(h.UserInputService.InputBegan,function(input,processed)
  if not processed and input.KeyCode==Enum.KeyCode.End and h.values.Farm then h:set('Farm',false);movement:stopMover();h:notify('Auto Farm stopped')end
 end)
 local errGui=game:GetService('GuiService')
 local hasSignal,signal=pcall(function()return errGui.ErrorMessageChanged end)
 if hasSignal and typeof(signal)=='RBXScriptSignal'then h.scope:connect(signal,function()
  if not h.values.Rejoin or self.rejoining then return end;self.rejoining=true
  task.delay(3,function()if not h.dead and h.values.Rejoin then pcall(h.TeleportService.Teleport,h.TeleportService,game.PlaceId,h.me)end end)
 end)end
 return self
end
return Farm

end)()
modules.Boxes=(function()
local Boxes={}
local STANDARD={Coins=true,Key=true,Gems=true}
-- Currencies a box accepts, event currencies first, then Coins, Gems, Key. Whatever the box lists is accepted,
-- so a new event never needs a code change.
function Boxes.rank(price)
 local names={}
 for name,cost in pairs(price)do if type(name)=='string'and type(cost)=='number'and cost>=0 then names[#names+1]=name end end
 table.sort(names,function(a,b)
  local sa,sb=STANDARD[a]==true,STANDARD[b]==true
  if sa~=sb then return not sa end
  return a<b
 end)
 return names
end
function Boxes.new(h)
 local self={items={},busy=false,nextOpen=0,opened=0,status='Off',lastDrop='-',catalogAt=0}
 local function load(parent,name)
  local object=parent and parent:FindFirstChild(name);if not object then return nil end
  local ok,value=pcall(require,object);return ok and type(value)=='table'and value or nil
 end
 function self:refresh()
  self.database=self.database or load(h.ReplicatedStorage:FindFirstChild('Database'),'Sync')
  self.profile=self.profile or load(h.ReplicatedStorage:FindFirstChild('Modules'),'ProfileData')
  local db=self.database;if not db then return end
  local items={}
  local function add(id,item)
   if type(id)~='string'or type(item)~='table'or type(item.Price)~='table'or item.Price.Robux~=nil or not next(item.Price)then return end
   local description=db.MysteryBox and db.MysteryBox[id];if not description then return end
   items[#items+1]={id=id,name=tostring(description.ItemName or description.Name or id),price=item.Price,order=tonumber(item.LayoutOrder)or 999}
  end
  for id,item in pairs(db.NewShop or{})do if type(item)=='table'and item.Type=='MysteryBox'then add(id,item)end end
  if #items==0 then for id,item in pairs(db.Shop and db.Shop.Weapons or{})do add(id,item)end end
  table.sort(items,function(a,b)if a.order==b.order then return a.name<b.name end;return a.order<b.order end)
  self.items=items
  local values={'Select a box'};self.display={}
  for _,item in ipairs(items)do values[#values+1]=item.id;self.display[item.id]=item.name end
  h.catalog.byKey.BoxID.values=values
  -- Pay With lists every currency any shown box accepts.
  local pay,seen={'Auto'},{}
  for _,item in ipairs(items)do for _,name in ipairs(Boxes.rank(item.price))do if not seen[name]then seen[name]=true;pay[#pay+1]=name end end end
  h.catalog.byKey.BoxCurrency.values=pay
 end
 function self:balance(currency)
  local p=self.profile;if not p then return 0 end
  local value=p[currency]
  if type(value)~='number'then value=p.Materials and p.Materials.Owned and p.Materials.Owned[currency]end
  if type(value)~='number'then value=p.Weapons and p.Weapons.Owned and p.Weapons.Owned[currency]end
  return type(value)=='number'and value or 0
 end
 function self:request()
  if self.busy or h.dead or os.clock()<self.nextOpen then return end
  local item;for _,candidate in ipairs(self.items)do if candidate.id==h.values.BoxID then item=candidate;break end end
  if not item then self.status='Select an available box';return end
  local currency
  for _,name in ipairs(Boxes.rank(item.price))do
   if (h.values.BoxCurrency=='Auto'or h.values.BoxCurrency==name)and self:balance(name)>=item.price[name]then currency=name;break end
  end
  if not currency then self.status='Insufficient selected currency';return end
  local remotes=h.ReplicatedStorage:FindFirstChild('Remotes');local shop=remotes and remotes:FindFirstChild('Shop');local remote=shop and shop:FindFirstChild('OpenCrate')
  if not remote or not remote:IsA('RemoteFunction')then self.status='OpenCrate unavailable';return end
  self.busy=true;self.status='Opening';self.nextOpen=os.clock()+h.values.BoxDelay
  task.spawn(function()
   local ok,reward=pcall(remote.InvokeServer,remote,item.id,'MysteryBox',currency)
   self.busy=false;if h.dead then return end
   if not ok or not reward then self.status='Server rejected the open';self.nextOpen=os.clock()+math.max(2,h.values.BoxDelay);return end
   self.opened+=1;local weapon=self.database.Weapons and self.database.Weapons[reward]
   self.lastDrop=tostring(weapon and(weapon.ItemName or weapon.Name)or reward);self.status='Opened'
   if h.values.BoxAnimation then local event=shop:FindFirstChild('BoxController');if event and event:IsA('BindableEvent')then event:Fire({{MysteryBoxId=item.id,RewardedItemId=reward}})end end
  end)
 end
 h.setters.AutoBox=function(value)
  if not value then return true end
  if h.values.BoxID=='Select a box'then return false,'Select an available box before enabling Auto Open'end
  return true
 end
 function self:step(now)
  if now>=self.catalogAt then self.catalogAt=now+10;self:refresh()end
  if h.values.AutoBox then self:request()end
 end
 self:refresh();return self
end
return Boxes

end)()
modules.Optimizer=(function()
local Optimizer={}
function Optimizer.new(h,Scope)
 local self={scope=Scope.new(),queue={},head=1,queued={},focused=true,animationAt=0,refreshAt=0,originalCap=nil,appliedCap=nil,last3D=nil,mascot=nil}
 local graphics=UserSettings():GetService('UserGameSettings')
 local scanFlags={NoLights=true,NoPost=true,NoParticles=true,NoTextures=true,Plastic=true,LowGraphics=true,SimplePlayers=true}
 local function add(object)if not self.queued[object]then self.queued[object]=true;self.queue[#self.queue+1]=object end end
 local function enqueueAll()for _,o in ipairs(h.world:GetDescendants())do add(o)end;for _,o in ipairs(h.Lighting:GetDescendants())do add(o)end end
 local function set(object,key,on,value)if on then self.scope:patch(object,key,value)else self.scope:restore(object,key)end end
 local function isOtherCharacter(o)
  local ancestor=o.Parent
  while ancestor and ancestor~=h.world do if ancestor:IsA('Model')then local p=h.Players:GetPlayerFromCharacter(ancestor);if p then return p~=h.me end end;ancestor=ancestor.Parent end
  return false
 end
 function self:applyObject(o)
  if not o.Parent then return end;local v=h.values;local other=v.SimplePlayers and isOtherCharacter(o)
  if o:IsA('BasePart')then
   set(o,'Material',v.Plastic or v.LowGraphics,Enum.Material.SmoothPlastic)
   set(o,'Reflectance',v.LowGraphics,0)
   set(o,'CastShadow',v.LowGraphics or v.SimplePlayers and other,false)
   set(o,'LocalTransparencyModifier',other and o.Parent:IsA('Accessory'),1)
  elseif o:IsA('Decal')or o:IsA('Texture')then set(o,'Transparency',v.NoTextures or v.LowGraphics or other,1)
  elseif o:IsA('ParticleEmitter')or o:IsA('Trail')or o:IsA('Beam')or o:IsA('Smoke')or o:IsA('Fire')or o:IsA('Sparkles')then set(o,'Enabled',v.NoParticles or v.LowGraphics,false)
  elseif o:IsA('Light')then set(o,'Enabled',v.NoLights,false)
  elseif o:IsA('PostEffect')and o.Name~='MM2HubAntiGlare'then set(o,'Enabled',v.NoPost or v.LowGraphics,false)end
 end
 h.scope:connect(h.world.DescendantAdded,add);h.scope:connect(h.Lighting.DescendantAdded,add)
 h.scope:connect(h.world.DescendantRemoving,function(o)
  local fields=self.scope.patches[o];if fields then for key in pairs(fields)do self.scope:restore(o,key)end end
 end)
 h.scope:connect(h.changed.Event,function(key)if scanFlags[key]then enqueueAll()end end)
 local glare=h.scope:own(Instance.new('ColorCorrectionEffect'));glare.Name='MM2HubAntiGlare';glare.Enabled=false;glare.Parent=h.Lighting
 local function cap()
  if type(getfpscap)~='function'then return nil end;local ok,n=pcall(getfpscap);return ok and type(n)=='number'and n or nil
 end
 h.setters.FPSUnlock=function(value)if value and(type(setfpscap)~='function'or cap()==nil)then return false,'FPS cap controls are unavailable in this runtime'end;return true end
 h.setters.BackgroundSaver=h.setters.FPSUnlock
 h.setters.No3D=function(value)
  local ok,err=pcall(h.RunService.Set3dRenderingEnabled,h.RunService,not value)
  if not ok then return false,'3D rendering control: '..tostring(err)end;self.last3D=not value;return true
 end
 h.setters.AntiAFK=function(value)
  if value and not self.virtual then
   local ok,service=pcall(game.GetService,game,'VirtualUser');if not ok then return false,'VirtualUser is unavailable'end;self.virtual=service
  end;return true
 end
 h.setters.AntiAFK(h.values.AntiAFK)
 h.scope:connect(h.me.Idled,function()
  if not h.values.AntiAFK or not self.virtual then return end
  pcall(function()self.virtual:CaptureController();self.virtual:ClickButton2(Vector2.new())end)
 end)
 h.scope:connect(h.UserInputService.WindowFocusReleased,function()self.focused=false end)
 h.scope:connect(h.UserInputService.WindowFocused,function()self.focused=true end)
 local cameraBinding='MM2HubStretch_'..h.me.UserId
 h.RunService:BindToRenderStep(cameraBinding,Enum.RenderPriority.Camera.Value+1,function()
  local camera=h.world.CurrentCamera;if not camera then return end
  if self.lastCamera==camera and self.stretched and camera.CFrame==self.stretched then camera.CFrame=self.cameraBase end
  local base=camera.CFrame;self.lastCamera=camera;self.cameraBase=base;self.stretched=nil
  if h.values.Stretch>0 then
   local amount=1-h.values.Stretch/100*.6
   local a,b,c,d,e,f,g,i,j,k,l,m=base:GetComponents()
   self.stretched=CFrame.new(a,b,c,d,e*amount,f,g,i*amount,j,k,l*amount,m);camera.CFrame=self.stretched
  end
 end)
 local function destroyMascot()if self.mascot then self.mascot:Destroy();self.mascot=nil end end
 local function makeMascot()
  local model=Instance.new('Model');model.Name='MM2Monitor_Trolly'
  local pieces={}
  local function part(name,size,offset,color)
   local p=Instance.new('Part');p.Name=name;p.Size=size;p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false;p.Material=Enum.Material.SmoothPlastic;p.Color=color;p.Parent=model;pieces[#pieces+1]={part=p,offset=offset};return p
  end
  local red=Color3.fromRGB(225,73,103);local dark=Color3.fromRGB(37,40,52);local skin=Color3.fromRGB(240,221,194)
  local torso=part('Torso',Vector3.new(2,2,1),CFrame.new(0,0,0),red)
  local head=part('Head',Vector3.new(1.6,1.6,1.6),CFrame.new(0,1.8,0),skin)
  local face=Instance.new('Decal');face.Face=Enum.NormalId.Front;face.Texture='rbxasset://textures/face.png';face.Parent=head
  part('Left Arm',Vector3.new(.8,2,.8),CFrame.new(-1.5,0,0),red);part('Right Arm',Vector3.new(.8,2,.8),CFrame.new(1.5,0,0),red)
  part('Left Leg',Vector3.new(.9,2,.9),CFrame.new(-.5,-2,0),dark);part('Right Leg',Vector3.new(.9,2,.9),CFrame.new(.5,-2,0),dark)
  local tag=Instance.new('BillboardGui');tag.Size=UDim2.fromOffset(150,28);tag.StudsOffset=Vector3.new(0,2,0);tag.Adornee=head;tag.Parent=head
  local text=Instance.new('TextLabel');text.Size=UDim2.fromScale(1,1);text.BackgroundTransparency=1;text.Font=Enum.Font.GothamSemibold;text.TextSize=13;text.Text='Trolly | local guide';text.TextColor3=red;text.TextStrokeTransparency=.3;text.Parent=tag
  local sound=Instance.new('Sound');sound.Name='DanceSound';sound.SoundId='rbxasset://sounds/electronicpingshort.wav';sound.Volume=h.values.TrollyVolume/100;sound.Parent=torso
  model.PrimaryPart=torso;model.Parent=h.world;self.mascot=model;self.pieces=pieces;self.mascotSound=sound
  local _,root=h:avatar();self.mascotHome=root and(root.CFrame*CFrame.new(5,0,2))or CFrame.new(0,5,0)
 end
 function self:step(now)
  local v=h.values
  -- Process a bounded part of a settings rescan each heartbeat, never every object each frame.
  local last=math.min(#self.queue,self.head+99)
  for i=self.head,last do local o=self.queue[i];self.queued[o]=nil;self:applyObject(o)end;self.head=last+1
  if self.head>#self.queue then self.queue={};self.head=1 end
  if now<self.refreshAt then return end;self.refreshAt=now+.25
  for track in pairs(self.animationSpeeds)do if not track.Parent then self.animationSpeeds[track]=nil end end
  set(h.Lighting,'GlobalShadows',v.NoShadows or v.LowGraphics,false)
  set(graphics,'SavedQualityLevel',v.LowGraphics,Enum.SavedQualitySetting.QualityLevel1)
  glare.Enabled=v.AntiGlare;glare.Brightness=-v.Darken/100*.65;glare.Contrast=-.08;glare.Saturation=-.08
  local current=cap();local desired=v.BackgroundSaver and not self.focused and 30 or v.FPSUnlock and 9999 or nil
  if current and type(setfpscap)=='function'then
   if desired then
    if self.originalCap==nil then self.originalCap=current end
    if current~=desired then local ok=pcall(setfpscap,desired);if ok then self.appliedCap=desired end end
   elseif self.originalCap then if current==self.appliedCap then pcall(setfpscap,self.originalCap)end;self.originalCap=nil;self.appliedCap=nil end
  end
  if v.StopAnimations then
   for _,p in ipairs(h.roster)do if p~=h.me then local char,_,hum=h:avatar(p);local animator=hum and hum:FindFirstChildOfClass('Animator')
    if char and animator then for _,track in ipairs(animator:GetPlayingAnimationTracks())do
     if self.animationSpeeds[track]==nil then self.animationSpeeds[track]=track.Speed end;track:AdjustSpeed(0)
    end end
   end end
  else
   -- AnimationTrack.Speed is read-only. Speeds are restored through AdjustSpeed below.
   for track,speed in pairs(self.animationSpeeds or{})do pcall(track.AdjustSpeed,track,speed)end;self.animationSpeeds={}
  end
  if v.Trolly then
   if not self.mascot or not self.mascot.Parent then makeMascot()end
   local dance=v.TrollyDance;local phase=dance and math.sin(now*5)or math.sin(now*1.5)*.1
   for _,piece in ipairs(self.pieces)do piece.part.CFrame=self.mascotHome*CFrame.new(0,math.abs(phase)*.35,0)*CFrame.Angles(0,dance and phase*.4 or 0,0)*piece.offset end
   self.mascotSound.Volume=v.TrollyVolume/100
   if dance and now>=(self.pingAt or 0)then self.pingAt=now+4;self.mascotSound:Play()end
  else destroyMascot()end
 end
 self.animationSpeeds={}
 h.cleanups[#h.cleanups+1]=function()
  h.RunService:UnbindFromRenderStep(cameraBinding)
  if self.lastCamera and self.lastCamera.Parent and self.stretched and self.lastCamera.CFrame==self.stretched then self.lastCamera.CFrame=self.cameraBase end
  for track,speed in pairs(self.animationSpeeds)do pcall(track.AdjustSpeed,track,speed)end
  self.scope:destroy();destroyMascot()
  if self.originalCap and cap()==self.appliedCap then pcall(setfpscap,self.originalCap)end
  if self.last3D==false then pcall(h.RunService.Set3dRenderingEnabled,h.RunService,true)end
 end
 return self
end
return Optimizer

end)()
modules.ESP=(function()
-- One render scheduler, pooled drawings, cached rig links, and throttled visibility rays.
local ESP={}
ESP.MAX_HIGHLIGHTS=31

-- Pure. A coin without a CoinID passes every filter, the same rule the farm uses.
function ESP.matchesFilter(id,filter)
 if filter==nil or filter=='All'or id==nil then return true end
 return tostring(id)==filter
end
-- Pure. The `limit` entries with the smallest .distance, nearest first; the input is not changed.
function ESP.nearest(entries,limit)
 local sorted=table.clone(entries);table.sort(sorted,function(a,b)return a.distance<b.distance end)
 if #sorted<=limit then return sorted end
 return table.move(sorted,1,limit,1,{})
end
local R6={{'Head','Torso'},{'Torso','Left Arm'},{'Torso','Right Arm'},{'Torso','Left Leg'},{'Torso','Right Leg'}}
local R15={{'Head','UpperTorso'},{'UpperTorso','LowerTorso'},{'UpperTorso','LeftUpperArm'},{'LeftUpperArm','LeftLowerArm'},{'LeftLowerArm','LeftHand'},
 {'UpperTorso','RightUpperArm'},{'RightUpperArm','RightLowerArm'},{'RightLowerArm','RightHand'},{'LowerTorso','LeftUpperLeg'},{'LeftUpperLeg','LeftLowerLeg'},
 {'LeftLowerLeg','LeftFoot'},{'LowerTorso','RightUpperLeg'},{'RightUpperLeg','RightLowerLeg'},{'RightLowerLeg','RightFoot'}}
function ESP.new(h)
 local self={h=h,pool={},elapsed=0,objectAt=0,frames=0,rays=0}
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local CoreGui=game:GetService('CoreGui')
 local function place(instance,fallback)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=fallback or h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 local function frame(parent)
  local f=Instance.new('Frame');f.BackgroundTransparency=1;f.BorderSizePixel=0;f.Parent=parent;return f
 end
 local function line(parent)
  local f=frame(parent);f.BackgroundTransparency=0;f.AnchorPoint=Vector2.new(.5,.5)
  local outline=Instance.new('UIStroke');outline.Name='DarkOutline';outline.Color=Color3.new();outline.Thickness=1;outline.Enabled=false;outline.Parent=f
  return f
 end
 local function label(parent,align)
  local f=Instance.new('TextLabel');f.BackgroundTransparency=1;f.TextWrapped=false;f.TextXAlignment=align or Enum.TextXAlignment.Left
  if h.font then f.FontFace=h.font.Regular else f.Font=Enum.Font.GothamMedium end
  f.Parent=parent;return f
 end
 local function segment(f,a,b,color,width)
  local d=b-a;f.Position=UDim2.fromOffset((a.X+b.X)/2,(a.Y+b.Y)/2);f.Size=UDim2.fromOffset(d.Magnitude,width);f.Rotation=math.deg(math.atan2(d.Y,d.X));f.BackgroundColor3=color;f.Visible=true
 end
 local function build(player,char)
  local row={character=char,links={},visibleAt=0,visible=true}
  row.root=frame(gui)
  row.fill=frame(row.root);row.fill.BackgroundTransparency=1
  row.stroke=Instance.new('UIStroke');row.stroke.Parent=row.fill
  row.glow=Instance.new('UIShadow');row.glow.BlurRadius=UDim.new(0,18);row.glow.Parent=row.fill
  local middle=Enum.TextXAlignment.Center
  row.name=label(row.root,middle);row.flags=label(row.root);row.dist=label(row.root,middle);row.tool=label(row.root,middle)
  row.healthNumber=label(row.root,Enum.TextXAlignment.Right)
  row.healthTrack=frame(row.root);row.healthTrack.BackgroundTransparency=.4;row.healthTrack.BackgroundColor3=Color3.new()
  local trackStroke=Instance.new('UIStroke');trackStroke.Color=Color3.new();trackStroke.Parent=row.healthTrack
  row.healthClip=frame(row.root);row.healthClip.AnchorPoint=Vector2.new(0,1);row.healthClip.ClipsDescendants=true
  row.healthFill=frame(row.healthClip);row.healthFill.AnchorPoint=Vector2.new(0,1);row.healthFill.Position=UDim2.fromScale(0,1);row.healthFill.BackgroundTransparency=0;row.healthFill.BackgroundColor3=Color3.new(1,1,1)
  local ramp=Instance.new('UIGradient');ramp.Rotation=90
  ramp.Color=ColorSequence.new({ColorSequenceKeypoint.new(0,Color3.fromRGB(0,255,0)),ColorSequenceKeypoint.new(.5,Color3.fromRGB(255,165,0)),ColorSequenceKeypoint.new(1,Color3.fromRGB(255,0,0))});ramp.Parent=row.healthFill
  row.arrow=label(row.root);row.arrow.Text='^';row.arrow.TextSize=20;row.arrow.Size=UDim2.fromOffset(24,24);row.arrow.AnchorPoint=Vector2.new(.5,.5)
  row.lines={};row.bones={};for i=1,8 do row.lines[i]=line(row.root)end
  row.trace=line(row.root)
  for _,pair in ipairs(char:FindFirstChild('UpperTorso')and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2]);if a and b then row.links[#row.links+1]={a,b};row.bones[#row.bones+1]=line(row.root)end
  end
  row.highlight=Instance.new('Highlight');row.highlight.Name='MM2HubHighlight';row.highlight.Adornee=char;row.highlight.Enabled=false;place(row.highlight,gui)
  self.pool[player]=row;return row
 end
 local function remove(player)
  local r=self.pool[player];if r then r.highlight:Destroy();r.root:Destroy();self.pool[player]=nil end
 end
 scope:connect(h.Players.PlayerRemoving,remove)
 local function color(role)
  local v=h.values;return role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or role=='Hero'and v.HeroColor or role=='Innocent'and v.InnocentColor or v.UnknownColor
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true
 local corners={Vector3.new(-1,-1,-1),Vector3.new(-1,-1,1),Vector3.new(-1,1,-1),Vector3.new(-1,1,1),Vector3.new(1,-1,-1),Vector3.new(1,-1,1),Vector3.new(1,1,-1),Vector3.new(1,1,1)}
 function self:draw(player,camera,now)
  local v=h.values;local char,root,hum=h:avatar(player);local role,alive=h:role(player)
  local row=self.pool[player]
  if row and row.character~=char then remove(player);row=nil end
  local range=root and(root.Position-camera.CFrame.Position).Magnitude or math.huge
  if not char or not alive or not v.ESP or range>v.ESPRange or not v['Show'..tostring(role):gsub(' ','')]then
   if row then row.root.Visible=false;row.highlight.Enabled=false end;return
  end
  row=row or build(player,char);row.root.Visible=true
  local c=color(role)
  if v.Visibility and now>=row.visibleAt then
   row.visibleAt=now+.2;ray.FilterDescendantsInstances={h.me.Character,gui}
   local target=char:FindFirstChild('Head')or root
   local hit=h.world:Raycast(camera.CFrame.Position,target.Position-camera.CFrame.Position,ray);self.rays+=1
   row.visible=not hit or hit.Instance:IsDescendantOf(char)
  elseif not v.Visibility then row.visible=true end
  if v.Visibility and not v.DimHidden and not row.visible then row.root.Visible=false;row.highlight.Enabled=false;return end
  local alpha=not row.visible and v.DimHidden and .55 or 0
  if alpha>0 then c=c:Lerp(Color3.fromRGB(120,125,140),.4)end
  row.highlight.Enabled=v.Chams
  row.highlight.FillColor=c;row.highlight.OutlineColor=c
  row.highlight.FillTransparency=1-v.ChamAlpha/100
  row.highlight.OutlineTransparency=v.ChamOutline and .1 or 1
  row.highlight.DepthMode=v.ChamsThrough and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  local p,onscreen=camera:WorldToViewportPoint(root.Position)
  for _,f in ipairs(row.lines)do f.Visible=false end
  for _,f in ipairs(row.bones)do f.Visible=false end
  row.fill.Visible=false;row.name.Visible=false;row.flags.Visible=false;row.dist.Visible=false;row.tool.Visible=false;row.healthTrack.Visible=false;row.healthClip.Visible=false;row.healthNumber.Visible=false;row.trace.Visible=false;row.arrow.Visible=false
  if not onscreen or p.Z<=0 then
   if v.Offscreen then
    local view=camera.ViewportSize;local delta=Vector2.new(p.X-view.X/2,p.Y-view.Y/2);if p.Z<=0 then delta=-delta end
    if delta.Magnitude>.01 then local unit=delta.Unit;local radius=math.max(20,math.min(view.X,view.Y)/2-40);row.arrow.Position=UDim2.fromOffset(view.X/2+unit.X*radius,view.Y/2+unit.Y*radius);row.arrow.Rotation=math.deg(math.atan2(unit.Y,unit.X))+90;row.arrow.TextColor3=c;row.arrow.Visible=true end
   end;return
  end
  local height=math.clamp(hum.HipHeight*2+root.Size.Y+2,5,10)
  local minimum,maximum=Vector2.new(math.huge,math.huge),Vector2.new(-math.huge,-math.huge)
  for _,offset in ipairs(corners)do
   local point=root.CFrame:PointToWorldSpace(Vector3.new(offset.X*2,offset.Y*height/2,offset.Z*1.5));local projected=camera:WorldToViewportPoint(point)
   if projected.Z<=.1 then return end
   minimum=Vector2.new(math.min(minimum.X,projected.X),math.min(minimum.Y,projected.Y));maximum=Vector2.new(math.max(maximum.X,projected.X),math.max(maximum.Y,projected.Y))
  end
  local x,y,w,hh=minimum.X,minimum.Y,maximum.X-minimum.X,maximum.Y-minimum.Y
  local full=v.Boxes and v.BoxStyle=='Full'
  row.fill.Position=UDim2.fromOffset(x,y);row.fill.Size=UDim2.fromOffset(w,hh);row.fill.BackgroundColor3=c
  row.fill.BackgroundTransparency=v.BoxFill and 1-v.FillAlpha/100 or 1
  row.fill.Visible=v.Boxes or v.BoxFill
  row.stroke.Enabled=full;row.stroke.Color=c;row.stroke.Thickness=v.BoxThickness;row.stroke.Transparency=alpha
  row.glow.Color=c;row.glow.Transparency=(full and v.BoxGlow)and .75+alpha*.25 or 1
  local function drawLine(i,a,b)segment(row.lines[i],a,b,c,v.BoxThickness);row.lines[i].BackgroundTransparency=alpha;row.lines[i].DarkOutline.Enabled=v.Outline;row.lines[i].DarkOutline.Transparency=alpha end
  if v.Boxes and v.BoxStyle=='Corners'then
   local xx,yy=w*v.CornerLength/100,hh*v.CornerLength/100
   drawLine(1,minimum,minimum+Vector2.new(xx,0));drawLine(2,minimum,minimum+Vector2.new(0,yy))
   drawLine(3,Vector2.new(x+w,y),Vector2.new(x+w-xx,y));drawLine(4,Vector2.new(x+w,y),Vector2.new(x+w,y+yy))
   drawLine(5,Vector2.new(x,y+hh),Vector2.new(x+xx,y+hh));drawLine(6,Vector2.new(x,y+hh),Vector2.new(x,y+hh-yy))
   drawLine(7,maximum,maximum-Vector2.new(xx,0));drawLine(8,maximum,maximum-Vector2.new(0,yy))
  end
  -- Same layout as the menu preview: name above, role flag to the right, distance and tool underneath, health bar on the left.
  for _,f in ipairs({row.name,row.flags,row.dist,row.tool,row.healthNumber})do f.TextSize=v.TextSize;f.TextStrokeTransparency=v.Outline and 0 or 1;f.TextTransparency=alpha end
  row.name.TextColor3=c;row.flags.TextColor3=c;row.dist.TextColor3=Color3.new(1,1,1);row.tool.TextColor3=Color3.new(1,1,1);row.healthNumber.TextColor3=Color3.new(1,1,1)
  row.name.Visible=v.Names;row.name.Position=UDim2.fromOffset(x+w/2-140,y-17);row.name.Size=UDim2.fromOffset(280,12)
  row.name.Text=v.NameMode=='Username'and player.Name or v.NameMode=='Both'and(player.DisplayName..' (@'..player.Name..')')or player.DisplayName
  row.flags.Visible=v.RoleText;row.flags.Text=tostring(role);row.flags.Position=UDim2.fromOffset(x+w+6,y-2);row.flags.Size=UDim2.fromOffset(90,12)
  local below=y+hh+4
  row.dist.Visible=v.Distance;row.dist.Text=math.floor(range)..'st';row.dist.Position=UDim2.fromOffset(x+w/2-70,below);row.dist.Size=UDim2.fromOffset(140,12)
  if v.Distance then below+=15 end
  local tool=v.Weapons and char:FindFirstChildOfClass('Tool')
  row.tool.Visible=v.Weapons==true;row.tool.Text=tool and tool.Name or'none';row.tool.Position=UDim2.fromOffset(x+w/2-70,below);row.tool.Size=UDim2.fromOffset(140,12)
  if v.Health then
   local ratio=math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1)
   row.healthTrack.Visible=true;row.healthTrack.Position=UDim2.fromOffset(x-7,y);row.healthTrack.Size=UDim2.fromOffset(2,hh);row.healthTrack.BackgroundTransparency=.4+alpha*.6
   row.healthClip.Visible=ratio>0;row.healthClip.Position=UDim2.fromOffset(x-7,y+hh);row.healthClip.Size=UDim2.fromOffset(2,math.max(1,hh*ratio));row.healthFill.Size=UDim2.new(1,0,0,hh)
  end
  row.healthNumber.Visible=v.HealthNumber;row.healthNumber.Text=tostring(math.ceil(hum.Health));row.healthNumber.Position=UDim2.fromOffset(x-48,y-2);row.healthNumber.Size=UDim2.fromOffset(34,12)
  if v.Skeleton then
   for i,pair in ipairs(row.links)do if pair[1].Parent and pair[2].Parent then
    local a,va=camera:WorldToViewportPoint(pair[1].Position);local b,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then segment(row.bones[i],Vector2.new(a.X,a.Y),Vector2.new(b.X,b.Y),c,v.BoneWidth)end
   end end
  end
  if v.Tracers then local view=camera.ViewportSize;local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y);segment(row.trace,from,Vector2.new(x+w/2,y+hh),c,v.LineWidth)end
 end
 -- Dropped gun and coin overlays, parented to CoreGui with PlayerGui as the fallback, as in the working reference version.
 local CollectionService=game:GetService('CollectionService')
 local gunBillboard,gunHighlight
 local function clearGun()
  if gunBillboard then pcall(function()gunBillboard:Destroy()end);gunBillboard=nil end
  if gunHighlight then pcall(function()gunHighlight:Destroy()end);gunHighlight=nil end
 end
 function self:gunOverlay()
  if not h.values.GunESP then clearGun();return end
  local _,part=h:gunDrop()
  if not part or not part.Parent then clearGun();return end
  local gold=Color3.fromRGB(255,210,60)
  if not gunBillboard or not gunBillboard.Parent then
   gunBillboard=Instance.new('BillboardGui');gunBillboard.Name='MM2HubGunESP';gunBillboard.Size=UDim2.fromOffset(120,28);gunBillboard.StudsOffsetWorldSpace=Vector3.new(0,2,0);gunBillboard.AlwaysOnTop=true
   local text=label(gunBillboard,Enum.TextXAlignment.Center);text.Size=UDim2.fromScale(1,1);text.Text='GUN';text.TextSize=14;text.TextColor3=gold;text.TextStrokeTransparency=.4
   if not place(gunBillboard)then gunBillboard:Destroy();gunBillboard=nil;return end
  end
  gunBillboard.Adornee=part
  if not gunHighlight or not gunHighlight.Parent then
   gunHighlight=Instance.new('Highlight');gunHighlight.Name='MM2HubGunHighlight';gunHighlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
   gunHighlight.FillColor=gold;gunHighlight.OutlineColor=gold;gunHighlight.FillTransparency=.4;gunHighlight.OutlineTransparency=0
   if not place(gunHighlight)then gunHighlight:Destroy();gunHighlight=nil;return end
  end
  if gunHighlight.Adornee~=part then gunHighlight.Adornee=part end
 end

 -- Roblox draws at most 31 Highlights, so the 31 nearest coins get one each. Adornee follows its part, so no per-frame work.
 local pool,containers,containersAt,shown={},{},0,0
 local function coinId(coin)
  local id=coin:GetAttribute('CoinID');if id~=nil then return id end
  local visual=coin:FindFirstChild('CoinVisual');return visual and visual:GetAttribute('CoinID')or nil
 end
 local function liveCoin(coin)
  if not coin or not coin.Parent or not coin:IsA('BasePart')or not coin:FindFirstChild('TouchInterest')then return false end
  if coin:GetAttribute('Collected')or coin:GetAttribute('Delete')or coin:GetAttribute('RoundEnd')then return false end
  local visual=coin:FindFirstChild('CoinVisual')
  return not(visual and(visual:GetAttribute('Collected')or visual:GetAttribute('Delete')or visual:GetAttribute('RoundEnd')))
 end
 local function coinContainers(now)
  if now-containersAt<.5 then return containers end
  containersAt=now;local found,seen={},{}
  for _,o in ipairs(h.world:GetChildren())do
   local bin=o:FindFirstChild('CoinContainer');if bin and not seen[bin]then seen[bin]=true;found[#found+1]=bin end
  end
  local ok,tagged=pcall(CollectionService.GetTagged,CollectionService,'ServerCoinPart')
  if ok and type(tagged)=='table'then for _,coin in ipairs(tagged)do
   local bin=coin.Parent
   if bin and not seen[bin]and bin~=h.world and bin:IsDescendantOf(h.world)then seen[bin]=true;found[#found+1]=bin end
  end end
  containers=found;return found
 end
 local function clearCoins()
  for _,hl in pairs(pool)do if hl.Parent then hl.Enabled=false;hl.Adornee=nil end end
  shown=0
 end
 local function coinHighlight(index)
  local existing=pool[index];if existing and existing.Parent then return existing end
  local hl=Instance.new('Highlight');hl.Name='MM2HubCoinESP';hl.Enabled=false
  if not place(hl)then hl:Destroy();return nil end
  pool[index]=hl;return hl
 end
 function self:coinOverlay(now)
  local v=h.values
  if not v.CoinESP then if shown>0 then clearCoins()end;return end
  -- Measured from the camera, so coins still show while you are dead, spectating or waiting in the lobby.
  local camera=h.world.CurrentCamera;if not camera then clearCoins();return end
  local origin=camera.CFrame.Position;local limit=v.CoinRange>=2000 and math.huge or v.CoinRange
  local entries={}
  for _,bin in ipairs(coinContainers(now))do if bin.Parent then
   for _,coin in ipairs(bin:GetChildren())do
    if liveCoin(coin)and ESP.matchesFilter(coinId(coin),v.CoinESPFilter)then
     local d=(coin.Position-origin).Magnitude
     -- NaN fails the comparison below, and would otherwise poison the sort
     if d==d and d<=limit then entries[#entries+1]={part=coin,distance=d}end
    end
   end
  end end
  local coins=ESP.nearest(entries,ESP.MAX_HIGHLIGHTS);shown=#coins
  local color=v.CoinESPColor;local fill=1-v.CoinESPFill/100;local outline=1-v.CoinESPOutline/100
  local depth=v.CoinESPWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  for index=1,ESP.MAX_HIGHLIGHTS do
   local entry=coins[index]
   if entry then
    local hl=coinHighlight(index)
    if hl then
     hl.FillColor=color;hl.OutlineColor=color;hl.FillTransparency=fill;hl.OutlineTransparency=outline;hl.DepthMode=depth
     if hl.Adornee~=entry.part then hl.Adornee=entry.part end
     hl.Enabled=true
    end
   else
    local hl=pool[index];if hl and hl.Parent and hl.Enabled then hl.Enabled=false;hl.Adornee=nil end
   end
  end
 end
 function self:objects(now)self:gunOverlay();self:coinOverlay(now)end
 scope:connect(h.RunService.PreRender,function(dt)
  self.elapsed+=dt;if self.elapsed<1/h.values.ESPHertz then return end;self.elapsed=0
  local camera=h.world.CurrentCamera;if not camera then return end
  local now=os.clock();self.frames+=1
  for _,player in ipairs(h.roster)do if player~=h.me then self:draw(player,camera,now)end end
  if now>=self.objectAt then self.objectAt=now+.1;self:objects(now)end
 end)
 h.cleanups[#h.cleanups+1]=function()
  for player in pairs(self.pool)do remove(player)end
  clearGun();for i,hl in pairs(pool)do pcall(function()hl:Destroy()end);pool[i]=nil end
 end
 return self
end
return ESP

end)()
modules.HubUI=(function()
-- Builds the menu on Quartz. Every catalog row becomes one element whose flag is the row key.
local HubUI={}
function HubUI.new(h,Library,combat,farm,esp,boxes)
 local self={controls={},groups={},tabs={},syncing=false,nextStats=0}
 local rgb=Color3.fromRGB
 -- Colors are Quartz theme keys. Christmas is the default while the event runs; Classic is Quartz's own palette.
 local THEMES={
  ['Teal Glass']={Accent=rgb(84,222,204),Background=rgb(20,68,68),PageHolder=rgb(14,54,56),PageBackground=rgb(22,76,76),ElementBackground=rgb(17,62,62),
   Outline=rgb(70,160,152),SelectedText=rgb(255,255,255),UnselectedText=rgb(176,214,208),UpperGradient=rgb(24,80,80),LowerGradient=rgb(16,58,58)},
  Christmas={Accent=rgb(230,66,78),Background=rgb(17,23,36),PageHolder=rgb(11,15,25),PageBackground=rgb(17,24,38),ElementBackground=rgb(13,18,30),
   Outline=rgb(36,52,80),SelectedText=rgb(255,255,255),UnselectedText=rgb(176,194,218),UpperGradient=rgb(17,24,38),LowerGradient=rgb(13,18,30)},
  Classic={Accent=rgb(197,199,255),Background=rgb(22,21,28),PageHolder=rgb(16,15,22),PageBackground=rgb(22,21,28),ElementBackground=rgb(18,17,24),
   Outline=rgb(32,31,38),SelectedText=rgb(255,255,255),UnselectedText=rgb(180,180,184),UpperGradient=rgb(22,21,28),LowerGradient=rgb(18,17,24)},
 }
 for key,color in pairs(THEMES['Teal Glass'])do Library.Theme[key]=color end
 local window=Library:CreateWindow({Title='MM2 Monitor',Size=Vector2.new(601,802),ToggleKey='Home',ConfigFolder='MM2 Monitor'})
 self.window=window
 local names={'Auto Farm','Combat','Player','Visuals','Murderer','Sheriff','Settings'}
 local sides={}
 for _,name in ipairs(names)do self.tabs[name]=window:AddTab(name);sides[name]=0 end
 -- Toggles that get a key chip. Everything else is menu-only.
 local keyed={Farm=true,Fly=true,NoClip=true,Speed=true,Jump=true,ESP=true,KillAura=true,AutoShoot=true,AimAssist=true,Chams=true}
 for _,row in ipairs(h.catalog.rows)do
  local groupKey=row.tab..'/'..row.group;local group=self.groups[groupKey]
  if not group then
   sides[row.tab]+=1
   group=sides[row.tab]%2==1 and self.tabs[row.tab]:AddLeftGroupbox(row.group)or self.tabs[row.tab]:AddRightGroupbox(row.group)
   self.groups[groupKey]=group
  end
  local info={Text=row.label,Default=h.values[row.key],Tooltip=row.help}
  local control
  if row.kind=='toggle'then
   control=group:AddToggle(row.key,info)
   if keyed[row.key]then control:AddKeybind(row.key..'Key',{Text=row.label,Default='None',Mode='Toggle'})end
  elseif row.kind=='slider'then info.Min=row.min;info.Max=row.max;info.Increment=10^-(row.round or 0);control=group:AddSlider(row.key,info)
  elseif row.kind=='dropdown'then info.Values=row.values;info.Search=#row.values>8;control=group:AddDropdown(row.key,info)
  elseif row.kind=='color'then control=group:AddColorPicker(row.key,info)end
  self.controls[row.key]=control
  control:OnChanged(function(value)
   if self.syncing or h.dead or value==nil then return end
   local ok,message=h:set(row.key,value)
   if not ok then
    self.syncing=true;control:Set(h.values[row.key]);self.syncing=false;h:notify(message)
   end
  end)
 end
 h.scope:connect(h.changed.Event,function(key,value)
  local c=self.controls[key];if not c then return end
  self.syncing=true;c:Set(value);self.syncing=false
 end)

 -- Floor plan: the toggle drives the monitor, and F8 on the monitor side flips the toggle back.
 h.setters.FloorPlan=function(on)
  local m=h.monitor;if not m then return false,'Floor plan is not available'end
  if m.IsMapOpen and m.IsMapOpen()==on then return true end
  if on and m.OpenMap then m.OpenMap()elseif not on and m.CloseMap then m.CloseMap()end
  return true
 end
 if h.monitor then
  h.monitor.MapToggled=function(open)if not h.dead then h:set('FloorPlan',open)end end
  local kinds={review='Danger',confirmed='Danger',cleared='Info'}
  h.monitor.HubNotify=function(kind,title,body)
   if h.dead then return false end
   Library:Notify({Title=title,Content=body,Type=kinds[kind]or'Info',Duration=kind=='review'and 7 or 5});return true
  end
  h.cleanups[#h.cleanups+1]=function()if h.monitor then h.monitor.MapToggled=nil;h.monitor.HubNotify=nil end end
 end

 -- ESP preview window: follows the ESP toggles and the innocent role color.
 local preview=window:AddPreview({Title='ESP Preview'})
 local partFor={Boxes='Box',Names='Name',Health='Health',Distance='Distance',Weapons='Tool',RoleText='Flags'}
 local function syncPreview(key,value)
  if partFor[key]then preview:Set(partFor[key],value==true)
  elseif key=='InnocentColor'and typeof(value)=='Color3'then for _,part in ipairs({'Box','Name','Flags'})do preview:SetColor(part,value)end end
 end
 for key in pairs(partFor)do syncPreview(key,h.values[key])end
 syncPreview('InnocentColor',h.values.InnocentColor)
 h.scope:connect(h.changed.Event,syncPreview)

 -- Boxes and session groups
 local boxGroup=self.groups['Auto Farm/Boxes']
 self.boxLabel=boxGroup:AddLabel('Boxes: off')
 boxGroup:AddButton({Text='Open once',Callback=function()boxes:request();h:notify(boxes.status)end})
 local session=self.groups['Auto Farm/Session monitor']
 self.farmLabel=session:AddLabel('Farm: off')
 self.statsLabel=session:AddLabel('Farmed: 0 coins | 0.0/min')
 self.roundLabel=session:AddLabel('Round: resolving...')
 self.currencyLabel=session:AddLabel('Currency: waiting for a counter')
 self.monitorLabel=session:AddLabel('Server monitor: connecting...')
 session:AddButtons({
  {Text='Stop farming',Callback=function()for _,key in ipairs({'Farm','WinInnocent','WinSheriff','WinMurder','FarmEXP'})do h:set(key,false)end;h:notify('Farming stopped')end},
  {Text='Reset stats',Callback=function()farm:resetStats()end},
 })

 -- Player list window. Actions use the selected player.
 local spectate
 local function endSpectate()if spectate then spectate:destroy();spectate=nil end end
 local function target(player)
  if player==h.me then h:notify('Pick another player');return nil end
  return player
 end
 window:AddPlayerList({
  Title='Players',
  OnSelect=function(player)h.selected=player~=h.me and player.Name or nil end,
  Buttons={
   {Text='Spectate',Callback=function(player)
    if not target(player)then return end
    endSpectate();local _,_,hum=h:avatar(player);local camera=h.world.CurrentCamera
    if not hum or not camera then h:notify('That player has no character');return end
    spectate=h.Scope.new();spectate:patch(camera,'CameraSubject',hum);h:notify('Spectating '..player.Name)
   end},
   {Text='Stop spectating',Callback=endSpectate},
   {Text='Teleport to',Callback=function(player)
    if not target(player)then return end
    local _,own=h:avatar();local _,theirs=h:avatar(player)
    if own and theirs then own.CFrame=theirs.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a character')end
   end},
   {Text='Copy name',Callback=function(player)if type(setclipboard)=='function'then setclipboard(player.Name);h:notify('Copied '..player.Name)else h:notify('No clipboard here')end end},
  },
 })
 h.cleanups[#h.cleanups+1]=endSpectate

 self.groups['Murderer/Melee']:AddButton({Text='Attack selected player',Callback=function()if h.selected then combat:killPass(true,h.selected)else h:notify('Pick a player in the player list first')end end})
 self.groups['Murderer/Throwing']:AddButton({Text='Throw at target',Callback=function()if not combat:throw()then h:notify('No target, or the knife is not ready')end end})
 self.groups['Sheriff/Shooting']:AddButton({Text='Shoot murderer (Q)',Callback=function()if not combat:shoot()then h:notify('No target, or the gun is not ready')end end})

 -- Config backup. Saving and loading configs lives on the Menu tab.
 local backup=self.tabs.Settings:AddRightGroupbox('Backup')
 backup:AddButton({Text='Copy config JSON',Callback=function()
  if type(setclipboard)~='function'then h:notify('No clipboard here');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Config copied')
 end})
 backup:AddInput('ImportJSON',{Text='Import config JSON',Placeholder='Paste JSON, then click away',NoSave=true,Callback=function(body)
  if body==''then return end
  if #body>262144 then h:notify('Config is over 256 KB');return end
  local ok,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not ok then h:notify('That is not valid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 backup:AddButton({Text='Reset all settings',Confirm=true,Callback=function()
  local _,message=h:apply({version=1,values=h.catalog.values()});h:notify(message)
 end})
 self.healthLabel=backup:AddLabel('ESP diagnostics will show here.')
 -- Season: theme switch and a light snowfall inside the window.
 local season=self.tabs.Settings:AddLeftGroupbox('Season')
 local snowOn=true
 season:AddDropdown('ThemePreset',{Text='Theme',Values={'Teal Glass','Christmas','Classic'},Default='Teal Glass',Callback=function(name)
  for key,color in pairs(THEMES[name]or{})do Library:SetColor(key,color)end
 end})
 -- Glass: translucent panels with rounded corners. The amount is the window's transparency; inner panels scale from it.
 local glassFactor={}
 local theme=Library.Theme
 local function round(inst,radius)local c=Instance.new('UICorner');c.CornerRadius=UDim.new(0,radius);c.Parent=inst end
 local frame0=window.Window.Frame
 local glassAmount=22
 local function collect()
 glassFactor[frame0]=1;round(frame0,12)
 for _,d in ipairs(frame0:GetDescendants())do
  if d:IsA('Frame')then
   if d.BackgroundColor3==theme.PageHolder then glassFactor[d]=1.2;round(d,10)
   elseif d.BackgroundColor3==theme.PageBackground and d.Name~='Decor'then glassFactor[d]=1.4;round(d,8)
   elseif d.BackgroundColor3==theme.ElementBackground then glassFactor[d]=1.8;round(d,8)
   elseif d.BackgroundColor3==Color3.new(1,1,1)and d:FindFirstChildOfClass('UIGradient')and d:FindFirstChildOfClass('UIStroke')then glassFactor[d]=1.4;round(d,5)end
  end
 end
 end
 local function applyGlass(percent)
  glassAmount=percent
  for inst,factor in pairs(glassFactor)do if inst.Parent then inst.BackgroundTransparency=math.clamp(percent/100*factor,0,.92)end end
 end
 season:AddSlider('GlassAmount',{Text='Glass',Min=0,Max=60,Default=22,Suffix='%',Tooltip='How see-through the menu is. 0 is solid.',Callback=applyGlass})
 season:AddToggle('Snowfall',{Text='Decorations',Default=true,Tooltip='Snow, string lights and a tree on the menu.',Callback=function(on)snowOn=on end})
 local frame=window.Window.Frame
 local snow=Instance.new('Frame');snow.Name='Snow';snow.BackgroundTransparency=1;snow.Size=UDim2.fromScale(1,1);snow.ClipsDescendants=true;snow.ZIndex=30;snow.Active=false;snow.Parent=frame
 local flakes={}
 for i=1,30 do
  local size=math.random(2,3)
  local flake=Instance.new('Frame');flake.BorderSizePixel=0;flake.BackgroundColor3=Color3.new(1,1,1);flake.BackgroundTransparency=math.random(25,60)/100
  flake.Size=UDim2.fromOffset(size,size);flake.Active=false;flake.Parent=snow
  flakes[i]={frame=flake,x=math.random(),y=math.random(),speed=math.random(18,42),sway=math.random(4,12),phase=math.random()*6.28}
 end
 -- Decorations: a string of blinking lights along the top edge and a small pixel tree beside the title.
 local decor=Instance.new('Frame');decor.Name='Decor';decor.BackgroundTransparency=1;decor.Size=UDim2.fromScale(1,1);decor.ZIndex=31;decor.Active=false;decor.Parent=frame
 local wire=Instance.new('Frame');wire.BorderSizePixel=0;wire.BackgroundColor3=Color3.fromRGB(70,86,118);wire.Position=UDim2.fromOffset(0,2);wire.Size=UDim2.new(1,0,0,1);wire.Active=false;wire.Parent=decor
 local bulbColors={rgb(232,64,76),rgb(70,205,115),rgb(250,202,72),rgb(120,190,255)}
 local bulbs,bulbCount={},0
 local function rebuildLights(width)
  for _,b in ipairs(bulbs)do b:Destroy()end;bulbs={};bulbCount=math.floor(width/16)
  for i=1,bulbCount do
   local bulb=Instance.new('Frame');bulb.BorderSizePixel=0;bulb.BackgroundColor3=bulbColors[(i-1)%#bulbColors+1];bulb.Active=false
   bulb.Size=UDim2.fromOffset(4,5);bulb.Position=UDim2.fromOffset(math.floor((i-.5)*width/bulbCount)-2,3);bulb.Parent=decor;bulbs[i]=bulb
  end
 end
 local TREE={'....y....','...ggg...','..gggrg..','...ggg...','..grgggg.','.ggggbggg','...ggg...','.gbgggrgg','ggggggggg','....t....','....t....'}
 local treeColors={y=rgb(250,214,86),g=rgb(52,160,86),r=rgb(232,64,76),b=rgb(120,190,255),t=rgb(130,88,52)}
 local tree=Instance.new('Frame');tree.Name='Tree';tree.BackgroundTransparency=1;tree.Size=UDim2.fromOffset(18,22);tree.AnchorPoint=Vector2.new(1,0);tree.Position=UDim2.new(1,-10,0,6);tree.Active=false;tree.Parent=decor
 for y,row in ipairs(TREE)do for x=1,#row do
  local color=treeColors[row:sub(x,x)]
  if color then local px=Instance.new('Frame');px.BorderSizePixel=0;px.BackgroundColor3=color;px.Active=false;px.Size=UDim2.fromOffset(2,2);px.Position=UDim2.fromOffset((x-1)*2,(y-1)*2);px.Parent=tree end
 end end
 h.scope:connect(h.RunService.Heartbeat,function(dt)
  decor.Visible=snowOn and frame.Visible
  snow.Visible=snowOn and frame.Visible
  if not snow.Visible then return end
  local area=snow.AbsoluteSize;if area.Y<=0 then return end
  local t=os.clock()
  if math.floor(area.X/16)~=bulbCount then rebuildLights(area.X)end
  for i,b in ipairs(bulbs)do b.BackgroundTransparency=.5+.5*math.sin(t*2.2+i*1.3)*.9 end
  for _,f in ipairs(flakes)do
   f.y+=f.speed*dt/area.Y
   if f.y>1.02 then f.y=-.02;f.x=math.random()end
   f.frame.Position=UDim2.fromOffset(math.floor(f.x*area.X+math.sin(t+f.phase)*f.sway),math.floor(f.y*area.Y))
  end
 end)
 window:AddSettingsTab('Menu')
 -- Quartz's opening fade restores the original opacities when it ends, so glass is applied after it.
 task.delay(.7,function()if not h.dead then collect();applyGlass(glassAmount)end end)
 Library:OnUnload(function()h:destroy()end)

 local function classify(message)
  local m=string.lower(message)
  if m:find('invalid')or m:find('not available')or m:find('failed')or m:find('rolled back')or m:find('over 256')or m:find('no target')or m:find('not valid')then return'Danger'end
  return'Info'
 end
 h.notification=function(message)
  if not h.dead then Library:Notify({Content=message,Type=classify(message),Duration=4})end
 end

 function self:step(now)
  if now<self.nextStats then return end;self.nextStats=now+.5
  self.farmLabel:SetText('Farm: '..string.lower(h.farmStatus))
  local rate=farm.activeTime>5 and farm.collected/(farm.activeTime/60)or 0
  self.statsLabel:SetText(string.format('Farmed: %d coins | %.1f/min | %dm %02ds',farm.collected,rate,math.floor(farm.activeTime/60),math.floor(farm.activeTime%60)))
  local boxValues=h.catalog.byKey.BoxID.values;local boxKey=table.concat(boxValues,'\0')
  if boxKey~=self.boxKey then self.boxKey=boxKey;self.controls.BoxID:SetValues(boxValues)end
  local payValues=h.catalog.byKey.BoxCurrency.values;local payKey=table.concat(payValues,'\0')
  if payKey~=self.payKey then self.payKey=payKey;self.controls.BoxCurrency:SetValues(payValues)end
  self.boxLabel:SetText('Boxes: '..boxes.status..' | opened '..boxes.opened..'\nLast drop: '..boxes.lastDrop)
  local map=h:map();local role,alive=h:role(h.me)
  self.roundLabel:SetText('Map: '..(map and map.Name or'lobby')..' | '..tostring(role or'dead')..(alive and''or' | inactive'))
  local monitor=h.monitor;self.monitorLabel:SetText('Server monitor: '..string.lower(tostring(monitor and monitor.Status or'unavailable')))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..': '..tostring(row.value)..(row.limit and' / '..row.limit or'')end end end
  self.currencyLabel:SetText(#totals>0 and table.concat(totals,'\n')or'Currency: waiting for a round counter')
  local count=0;for _ in pairs(esp.pool)do count+=1 end
  self.healthLabel:SetText('ESP: '..count..' players | '..esp.frames..' frames | '..esp.rays..' rays\nCoins tracked: '..tostring(farm.bin and #farm.bin:GetChildren()or 0))
 end
 return self
end
return HubUI

end)()
modules.Runtime=(function()
-- The builder supplies local module factories and the retained monitor backend.
local Runtime={}
function Runtime.start(modules,Library,monitor)
 local h=modules.Context.new(modules.Scope,modules.Catalog);h.Scope=modules.Scope;h.monitor=monitor
 h.font=Library and Library.Font
 local env=type(getgenv)=='function'and getgenv()or _G
 local previous=env.MM2_MONITOR_HUB;if previous and previous.Destroy then previous.Destroy()end
 local oldStop=monitor and monitor.Stop
 h.cleanups[#h.cleanups+1]=function()
  if env.MM2_MONITOR_HUB and env.MM2_MONITOR_HUB.Context==h then env.MM2_MONITOR_HUB=nil end
  if oldStop then oldStop()end
 end
 local ok,result=xpcall(function()
  local movement=modules.Movement.new(h,modules.Scope)
  local combat=modules.Combat.new(h,modules.Scope)
  local farm=modules.Farm.new(h,movement,combat)
  local boxes=modules.Boxes.new(h)
  local optimizer=modules.Optimizer.new(h,modules.Scope)
  local esp=modules.ESP.new(h)
  local ui=modules.HubUI.new(h,Library,combat,farm,esp,boxes)
  local nextRoles,nextCombat=0,0
  local function guarded(name,fn,...)
   local success,message=pcall(fn,...);if not success then h:fail(name,tostring(message))end
  end
  h.scope:connect(h.RunService.Heartbeat,function(dt)
   local now=os.clock();dt=math.min(dt,.1)
   if now>=nextRoles then nextRoles=now+.2;guarded('Roles',h.stepRoles,h)end
   guarded('Movement',movement.step,movement,dt)
   guarded('Farm',farm.step,farm,dt,now)
   guarded('Optimizer',optimizer.step,optimizer,now)
   guarded('Boxes',boxes.step,boxes,now)
   if now>=nextCombat then nextCombat=now+.1;guarded('Combat',combat.step,combat,now)end
   guarded('UI',ui.step,ui,now)
  end)
  return {Context=h,Destroy=function()Library:Unload();h:destroy()end,Set=function(key,value)return h:set(key,value)end,Get=function()return h:pack()end}
 end,debug.traceback)
 if not ok then pcall(Library.Unload,Library);h:destroy();error(result,0)end
 env.MM2_MONITOR_HUB=result
 if monitor then monitor.Stop=result.Destroy end
 h:notify('Loaded. Everything starts off.')
 return result
end
return Runtime

end)()
 local Library=(function()
-- Quartz: a UI library for Roblox Luau. See README.md for the API.

local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local rgb = Color3.fromRGB
local Library = {
	Flags = {},
	ToggleKey = "RightShift",
	Visible = true,
	Unloaded = false,
	EasingStyle = "Exponential",
	EasingDirection = "Out",
	TweenSpeed = 0.3,
	Theme = {
		Accent = rgb(197, 199, 255),
		Background = rgb(22, 21, 28),
		PageHolder = rgb(16, 15, 22),
		PageBackground = rgb(22, 21, 28),
		ElementBackground = rgb(18, 17, 24),
		Outline = rgb(32, 31, 38),
		SelectedText = rgb(255, 255, 255),
		UnselectedText = rgb(180, 180, 184),
		UpperGradient = rgb(22, 21, 28),
		LowerGradient = rgb(18, 17, 24),
	},
}
local theme = Library.Theme

-- Executor functions; all nil in Studio, where saving and the pixel font are turned off.
local env = {
	writefile = writefile, readfile = readfile, isfile = isfile, isfolder = isfolder,
	makefolder = makefolder, listfiles = listfiles, delfile = delfile, getcustomasset = getcustomasset,
}
local hasFiles = env.writefile and env.readfile and env.isfile and env.isfolder and env.makefolder and env.listfiles and env.delfile and true or false

local connections, elements, keybinds, windows, unloadCallbacks, popups, animated = {}, {}, {}, {}, {}, {}, {}
local gui, layer, overlay, main, tooltip, notifyHolder, dock, openButton, hud
local drag, capture

local function bind(signal, fn)
	table.insert(connections, signal:Connect(fn))
end

----------------------------------------------------------------------
-- Pixel font, generated and embedded by build_font.py
----------------------------------------------------------------------

local FONT_ID = "e3c72994"
local REGULAR_TTF = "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"
local BOLD_TTF = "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"

local function decode64(text)
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local value = {}
	for i = 1, 64 do
		value[string.byte(alphabet, i)] = i - 1
	end
	local out = {}
	for i = 1, #text, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local n = value[a] * 262144 + value[b] * 4096 + (value[c] or 0) * 64 + (value[d] or 0)
		local bytes = string.char(n // 65536, n // 256 % 256, n % 256)
		table.insert(out, c == 61 and string.sub(bytes, 1, 1) or d == 61 and string.sub(bytes, 1, 2) or bytes)
	end
	return table.concat(out)
end

local function ensureFolder(path)
	local built = ""
	for part in string.gmatch(path, "[^/]+") do
		built ..= part
		if not env.isfolder(built) then
			env.makefolder(built)
		end
		built ..= "/"
	end
end

local function loadFont()
	if not (hasFiles and env.getcustomasset) then
		return nil
	end
	local ok, result = pcall(function()
		ensureFolder("Quartz/fonts")
		-- The id changes with the font, so an old cached file is never reused.
		local stem = "Quartz/fonts/pixel-" .. FONT_ID
		local family = stem .. ".json"
		if not env.isfile(family) then
			env.writefile(stem .. "-regular.ttf", decode64(REGULAR_TTF))
			env.writefile(stem .. "-bold.ttf", decode64(BOLD_TTF))
			env.writefile(family, HttpService:JSONEncode({ name = "Quartz Pixel", faces = {
				{ name = "Regular", weight = 400, style = "normal", assetId = env.getcustomasset(stem .. "-regular.ttf") },
				{ name = "Bold", weight = 700, style = "normal", assetId = env.getcustomasset(stem .. "-bold.ttf") },
			} }))
		end
		return env.getcustomasset(family)
	end)
	return ok and result or nil
end

local pixelFont = loadFont()
local family = pixelFont or "rbxasset://fonts/families/RobotoMono.json"
local REGULAR = Font.new(family, Enum.FontWeight.Regular)
local BOLD = Font.new(family, Enum.FontWeight.Bold)
-- Exposed so overlays drawn outside the menu (ESP) can use the same face.
Library.Font = { Regular = REGULAR, Bold = BOLD }
-- Icons are glyphs in the pixel font, with plain letters as the fallback.
local ICONS = pixelFont and { home = "\u{2460}", players = "\u{2461}", brush = "\u{2462}", person = "\u{2463}", add = "\u{2464}", checker = "\u{2465}" }
	or { home = "H", players = "L", brush = "S", person = "P", add = "+", checker = "" }

----------------------------------------------------------------------
-- Theming and instance creation
----------------------------------------------------------------------

-- Strong keys on purpose: weak keys drop instances that only the DataModel still references.
local painted, gradients = {}, {}

local function tween(inst, props, seconds)
	local info = TweenInfo.new(seconds or Library.TweenSpeed, Enum.EasingStyle[Library.EasingStyle], Enum.EasingDirection[Library.EasingDirection])
	TweenService:Create(inst, info, props):Play()
end

-- Colors inst[prop] with a theme key and keeps it in sync when the theme changes.
local function paint(inst, prop, key, animate)
	if not painted[inst] then
		painted[inst] = {}
		inst.Destroying:Once(function()
			painted[inst] = nil
		end)
	end
	painted[inst][prop] = key
	if animate then
		tween(inst, { [prop] = theme[key] })
	else
		inst[prop] = theme[key]
	end
end

-- TextSize 11 on purpose: Roblox renders it on a 12 px em, the size the pixel font is drawn for.
local DEFAULTS = {
	Frame = { BorderSizePixel = 0 },
	TextLabel = {
		BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = REGULAR, TextSize = 11, TextColor3 = "SelectedText",
		TextStrokeTransparency = 0, TextXAlignment = Enum.TextXAlignment.Left, Text = "",
	},
	TextButton = { BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", FontFace = REGULAR, TextSize = 11, TextStrokeTransparency = 0, TextColor3 = "SelectedText" },
	TextBox = {
		BackgroundTransparency = 1, BorderSizePixel = 0, ClearTextOnFocus = false, Text = "", FontFace = REGULAR, TextSize = 11, TextStrokeTransparency = 0,
		TextColor3 = "SelectedText", PlaceholderColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Left,
	},
	ScrollingFrame = {
		BorderSizePixel = 0, BackgroundTransparency = 1, ScrollBarThickness = 2, ScrollBarImageColor3 = "Accent", CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png", BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
	},
	UIStroke = { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Miter, Color = "Outline" },
	UIListLayout = { SortOrder = Enum.SortOrder.LayoutOrder },
}

-- Color props given as strings are theme keys. Parent is set last.
local function new(class, props, children)
	local inst = Instance.new(class)
	local function apply(set)
		for prop, value in set do
			if prop == "Parent" then
				continue
			elseif type(value) == "string" and (prop == "Color" or string.find(prop, "Color3")) then
				paint(inst, prop, value)
			else
				if painted[inst] then
					painted[inst][prop] = nil -- a fixed color replaces a themed default
				end
				inst[prop] = value
			end
		end
	end
	apply(DEFAULTS[class] or {})
	apply(props)
	for _, child in children or {} do
		child.Parent = inst
	end
	inst.Parent = props.Parent
	return inst
end

local function pad(top, right, bottom, left)
	return new("UIPadding", {
		PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left),
	})
end

local function list(gap, props)
	props = props or {}
	props.Padding = UDim.new(0, gap)
	return new("UIListLayout", props)
end

local HORIZONTAL = Enum.FillDirection.Horizontal

-- Darkens a colored fill along a gradient. Stops are { position, brightness }.
local function shade(rotation, stops)
	local keys = {}
	for _, stop in stops do
		table.insert(keys, ColorSequenceKeypoint.new(stop[1], Color3.new(stop[2], stop[2], stop[2])))
	end
	return new("UIGradient", { Rotation = rotation, Color = ColorSequence.new(keys) })
end

local function glow()
	return new("UIShadow", { Color = "Accent", Transparency = 0.72, BlurRadius = UDim.new(0, 22) })
end

-- A bordered control background. Position and Size describe the fill; the border sits just outside.
-- Always a Frame: a UIGradient would also tint the text of a button or text box.
local function box(props, children)
	props.BackgroundColor3 = rgb(255, 255, 255)
	local frame = new("Frame", props, children)
	new("UIStroke", { Parent = frame })
	local gradient = new("UIGradient", { Rotation = 90, Color = ColorSequence.new(theme.UpperGradient, theme.LowerGradient), Parent = frame })
	gradients[gradient] = true
	gradient.Destroying:Once(function()
		gradients[gradient] = nil
	end)
	return frame
end

function Library:SetColor(key, color)
	assert(theme[key], "Quartz: unknown theme color '" .. tostring(key) .. "'")
	theme[key] = color
	for inst, props in painted do
		for prop, used in props do
			if used == key then
				tween(inst, { [prop] = color })
			end
		end
	end
	if key == "UpperGradient" or key == "LowerGradient" then
		for gradient in gradients do
			gradient.Color = ColorSequence.new(theme.UpperGradient, theme.LowerGradient)
		end
	end
end

----------------------------------------------------------------------
-- Fading whole panels in and out
----------------------------------------------------------------------

local FADES = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextBox = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ViewportFrame = { "BackgroundTransparency", "ImageTransparency" },
	ScrollingFrame = { "BackgroundTransparency", "ScrollBarImageTransparency" },
	UIStroke = { "Transparency" },
	UIShadow = { "Transparency" },
}
local originals, fadeTokens = {}, {}

local function fade(root, visible, done)
	local token = {}
	fadeTokens[root] = token
	local all = root:GetDescendants()
	table.insert(all, root)
	for _, inst in all do
		local props = FADES[inst.ClassName]
		if not props then
			continue
		end
		local saved = originals[inst]
		if not saved then
			saved = {}
			for _, prop in props do
				if inst[prop] < 1 then
					saved[prop] = inst[prop]
					if visible then
						inst[prop] = 1
					end
				end
			end
			originals[inst] = saved
		end
		if next(saved) then
			local goal = saved
			if not visible then
				goal = {}
				for prop in saved do
					goal[prop] = 1
				end
			end
			tween(inst, goal)
		end
	end
	if visible then
		root.Visible = true
	end
	task.delay(Library.TweenSpeed + 0.03, function()
		local current = fadeTokens[root] == token
		if current then
			fadeTokens[root] = nil
			if not visible then
				root.Visible = false
			end
			for _, inst in all do
				for prop, value in originals[inst] or {} do
					inst[prop] = value
				end
				originals[inst] = nil
			end
		end
		if done then
			done()
		end
	end)
end

----------------------------------------------------------------------
-- Input: dragging, popups, tooltips
----------------------------------------------------------------------

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function inside(inst, position)
	local p, s = inst.AbsolutePosition, inst.AbsoluteSize
	return position.X >= p.X and position.X <= p.X + s.X and position.Y >= p.Y and position.Y <= p.Y + s.Y
end

local function onDrag(inst, move, start)
	inst.InputBegan:Connect(function(input)
		if not isPress(input) then
			return
		end
		if start then
			start(input.Position)
		end
		-- Stops the page from scrolling under a touch drag.
		local page = inst:FindFirstAncestorWhichIsA("ScrollingFrame")
		if page then
			page.ScrollingEnabled = false
		end
		drag = { input = input, move = move, page = page }
		move(input.Position)
	end)
end

local function endDrag()
	if drag.page then
		drag.page.ScrollingEnabled = true
	end
	drag = nil
end

-- Lets handle move frame. Works on pixel offsets and keeps part of the frame on screen.
local function draggable(handle, frame)
	local origin, from
	onDrag(handle, function(position)
		local area = overlay.AbsoluteSize
		local x = from.X + position.X - origin.X
		local y = from.Y + position.Y - origin.Y
		frame.Position = UDim2.fromOffset(
			math.round(math.clamp(x, 40 - frame.AbsoluteSize.X, area.X - 40)),
			math.round(math.clamp(y, 0, area.Y - 24))
		)
	end, function(position)
		origin = position
		from = frame.AbsolutePosition - overlay.AbsolutePosition
	end)
end

local function closePopups(keep)
	for i = #popups, (keep or 0) + 1, -1 do
		local popup = table.remove(popups, i)
		if popup.onClose then
			popup.onClose()
		end
		fade(popup.frame, false, function()
			popup.frame:Destroy()
		end)
	end
end

local function popupFor(anchor)
	for i, popup in popups do
		if popup.anchor == anchor then
			return i
		end
	end
	return nil
end

-- Places frame under anchor, or above when there is no room below. Popups can nest.
local function openPopup(frame, anchor, width, height, onClose)
	local depth = 0
	for i, popup in popups do
		if anchor:IsDescendantOf(popup.frame) then
			depth = i
		end
	end
	closePopups(depth)
	local at, screen = anchor.AbsolutePosition - overlay.AbsolutePosition, overlay.AbsoluteSize
	local x = math.max(4, math.min(at.X, screen.X - width - 4))
	local y = at.Y + anchor.AbsoluteSize.Y + 8
	if y + height > screen.Y - 4 then
		y = math.max(4, at.Y - height - 8)
	end
	frame.Position = UDim2.fromOffset(math.round(x), math.round(y))
	frame.ZIndex = 10 + depth
	frame.Visible = false
	frame.Parent = overlay
	table.insert(popups, { frame = frame, anchor = anchor, onClose = onClose })
	fade(frame, true)
end

-- content is a string, or { Title, Text }
local function addTooltip(inst, content)
	local title = type(content) == "table" and content.Title or nil
	local message = type(content) == "table" and content.Text or content
	local token = 0
	inst.MouseEnter:Connect(function()
		token += 1
		local mine = token
		task.wait(0.35)
		if mine ~= token or Library.Unloaded or not Library.Visible then
			return
		end
		tooltip.Title.Text = title or ""
		tooltip.Title.Visible = title ~= nil
		tooltip.Message.Text = message
		local mouse = UIS:GetMouseLocation()
		tooltip.Position = UDim2.fromOffset(mouse.X + 12, mouse.Y + 14)
		fade(tooltip, true)
	end)
	inst.MouseLeave:Connect(function()
		token += 1
		if tooltip.Visible then
			fade(tooltip, false)
		end
	end)
end

-- Name used to store a key, or nil when the input cannot be bound.
local function keyName(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3 then
		return input.UserInputType.Name
	elseif input.KeyCode ~= Enum.KeyCode.Unknown then
		return input.KeyCode.Name
	end
	return nil
end

local function validKey(name)
	if name == "None" or name == "MouseButton2" or name == "MouseButton3" then
		return true
	end
	return type(name) == "string" and (pcall(function()
		return (Enum.KeyCode :: any)[name]
	end))
end

----------------------------------------------------------------------
-- Elements
----------------------------------------------------------------------

local Element = {}
Element.__index = Element

function Element:OnChanged(fn)
	table.insert(self._listeners, fn)
	return self
end

function Element:_fire(...)
	for _, fn in self._listeners do
		task.spawn(fn, ...)
	end
end

function Element:SetVisible(visible)
	self.Row.Visible = visible
	return self
end

function Element:SetDisabled(disabled)
	self.Disabled = disabled
	self._scrim.Visible = disabled
	return self
end

function Element:SetText(message)
	self._label.Text = message
	return self
end

-- Internal elements (inside popups) have no flag.
local function register(flag, el, options)
	if not options.Internal then
		assert(type(flag) == "string" and flag ~= "", "Quartz: every value element needs a flag name")
		assert(not Library.Flags[flag], "Quartz: duplicate flag '" .. flag .. "'")
		Library.Flags[flag] = el
		el.Flag = flag
		el.NoSave = options.NoSave
		table.insert(elements, el)
	end
	if options.Callback then
		el:OnChanged(options.Callback)
	end
end

local Group = {}
Group.__index = Group

-- Base row shared by all elements: a label on the left, `slot` for controls on the right.
local function makeElement(group, kind, options, height, labelColor)
	group._count += 1
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height), LayoutOrder = group._count, Visible = options.Visible ~= false })
	local label = new("TextLabel", {
		Text = options.Text or "", Size = UDim2.new(1, 0, 0, 12), Position = UDim2.fromOffset(0, 1), TextColor3 = labelColor or "SelectedText",
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
	})
	local slot = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 3, Parent = row,
	}, { list(8, { FillDirection = HORIZONTAL }) })
	local scrim = new("TextButton", {
		Size = UDim2.new(1, 4, 1, 4), Position = UDim2.fromOffset(-2, -2), BackgroundColor3 = "ElementBackground",
		BackgroundTransparency = 0.35, Visible = false, ZIndex = 20, Parent = row,
	})
	row.Parent = group._content
	local el = setmetatable({ Type = kind, Row = row, Disabled = false, _label = label, _slot = slot, _scrim = scrim, _listeners = {} }, Element)
	if options.Tooltip then
		addTooltip(row, options.Tooltip)
	end
	if options.Disabled then
		el:SetDisabled(true)
	end
	return el
end

-- An 18 px high field under the row's label.
local function field(el, parentProps)
	local props = { Position = UDim2.fromOffset(1, 17), Size = UDim2.new(1, -2, 0, 18), Parent = el.Row }
	for key, value in parentProps or {} do
		props[key] = value
	end
	return box(props)
end

function Group:AddLabel(message)
	local el = makeElement(self, "Label", { Text = message }, 0)
	el._slot:Destroy()
	el._scrim:Destroy()
	el.Row.AutomaticSize = Enum.AutomaticSize.Y
	el._label.AutomaticSize = Enum.AutomaticSize.Y
	el._label.TextWrapped = true
	el._label.TextTruncate = Enum.TextTruncate.None
	el._label.LineHeight = 1.4
	return el
end

function Group:AddDivider()
	local el = makeElement(self, "Divider", {}, 3)
	el._scrim:Destroy()
	new("Frame", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, 1), BackgroundColor3 = "Outline", Parent = el.Row })
	return el
end

local function makeButton(parent, options, props)
	props.Parent = parent
	local frame = box(props)
	local normal = options.Variant == "Primary" and "Accent" or "SelectedText"
	local label = new("TextLabel", {
		Text = options.Text or "", Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = normal,
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = frame,
	})
	local button = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = frame })
	button.MouseEnter:Connect(function() paint(label, "TextColor3", "Accent", true) end)
	button.MouseLeave:Connect(function() paint(label, "TextColor3", normal, true) end)

	local original, resetThread
	local function disarm()
		label.Text = original
		original = nil
	end
	button.MouseButton1Click:Connect(function()
		if options.Confirm and not original then
			original = label.Text
			label.Text = "Confirm?"
			resetThread = task.delay(2.5, disarm)
			return
		elseif original then
			task.cancel(resetThread)
			disarm()
		end
		local stroke = frame:FindFirstChildOfClass("UIStroke")
		stroke.Color = theme.Accent
		tween(stroke, { Color = theme.Outline })
		if options.Callback then
			task.spawn(options.Callback)
		end
	end)
	return label
end

-- Several buttons side by side. Each: Text, Callback, Confirm, Variant = "Primary"
function Group:AddButtons(buttons, options)
	local el = makeElement(self, "Button", options or {}, 20)
	el._label:Destroy()
	el._slot:Destroy()
	local count = #buttons
	for i, button in buttons do
		-- Whole-pixel edges with a 7 px gap between borders.
		el._label = makeButton(el.Row, button, {
			Position = UDim2.new((i - 1) / count, math.round((i - 1) * 7 / count) + 1, 0, 1),
			Size = UDim2.new(1 / count, -math.round((count - 1) * 7 / count) - 2, 0, 18),
		})
	end
	return el
end

function Group:AddButton(options)
	return self:AddButtons({ options }, options)
end

function Group:AddToggle(flag, options)
	local el = makeElement(self, "Toggle", options, 14, "UnselectedText")
	el.Value = options.Default == true
	el._label.Position = UDim2.fromOffset(22, 2)
	el._label.Size = UDim2.new(1, -22, 0, 12)
	el._slot.Position = UDim2.new(1, 0, 0, 1)
	local check = box({ Position = UDim2.fromOffset(1, 1), Size = UDim2.fromOffset(12, 12), Parent = el.Row })
	local fill = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = "Accent", BackgroundTransparency = 1, Parent = check }, {
		shade(45, { { 0, 0.82 }, { 1, 0.56 } }),
	})
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = el.Row })

	local function render(animate)
		local goal = { BackgroundTransparency = el.Value and 0 or 1 }
		tween(fill, goal, animate and Library.TweenSpeed or 0)
		paint(el._label, "TextColor3", el.Value and "SelectedText" or "UnselectedText", animate)
	end
	function el:Set(value)
		if type(value) ~= "boolean" or value == self.Value then
			return
		end
		self.Value = value
		render(true)
		self:_fire(value)
	end
	hit.MouseButton1Click:Connect(function()
		el:Set(not el.Value)
	end)
	render(false)
	register(flag, el, options)
	return el
end

-- options: Text, Min, Max, Increment, Default, Suffix, Callback
function Group:AddSlider(flag, options)
	local min, max, step = options.Min or 0, options.Max or 100, options.Increment or 1
	assert(max > min and step > 0, "Quartz: slider '" .. tostring(flag) .. "' needs Max > Min and Increment > 0")
	local suffix = options.Suffix or ""
	local el = makeElement(self, "Slider", options, 32)

	local function snap(value)
		value = min + math.round((value - min) / step) * step
		-- %.10g drops float noise such as 0.30000000000000004
		return math.clamp(tonumber(string.format("%.10g", value)) :: number, min, max)
	end
	el.Value = snap(options.Default or min)

	local track = box({ Position = UDim2.fromOffset(11, 17), Size = UDim2.new(1, -24, 0, 9), Parent = el.Row })
	-- Clipped because the Back easing style overshoots the end of the track.
	local clip = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, Parent = track })
	local fill = new("Frame", { BackgroundColor3 = "Accent", Parent = clip }, {
		shade(0, { { 0, 1 }, { 0.38, 0.86 }, { 1, 0.91 } }),
	})
	local value = new("TextBox", {
		AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, FontFace = BOLD,
		TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 4, Parent = track,
	})
	local hit = new("TextButton", { Position = UDim2.fromOffset(10, 13), Size = UDim2.new(1, -22, 0, 17), ZIndex = 2, Parent = el.Row })

	local function render(seconds)
		local alpha = (el.Value - min) / (max - min)
		value.Text = string.format("%.10g", el.Value) .. suffix
		tween(fill, { Size = UDim2.fromScale(alpha, 1) }, seconds)
		-- Keeps the number inside the track at both ends.
		local half, width = value.TextBounds.X / 2, track.AbsoluteSize.X
		local x = math.max(half, math.min(alpha * width, width - half))
		tween(value, { Position = UDim2.fromOffset(math.round(x), 4) }, seconds)
	end
	track:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() render(0) end)
	function el:Set(number)
		if type(number) ~= "number" or number ~= number then
			return
		end
		number = snap(number)
		if number == self.Value then
			return
		end
		self.Value = number
		render()
		self:_fire(number)
	end
	for _, side in { { "-", 0, UDim2.fromOffset(-1, 13), 1 }, { "+", 0, UDim2.new(1, -10, 0, 13), 2 } } do
		local direction = side[1] == "+" and 1 or -1
		local button = new("TextButton", {
			Text = side[1], TextColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Center, Position = side[3],
			Size = UDim2.fromOffset(10, 18), ZIndex = 3, Parent = el.Row,
		})
		button.MouseEnter:Connect(function() paint(button, "TextColor3", "Accent", true) end)
		button.MouseLeave:Connect(function() paint(button, "TextColor3", "UnselectedText", true) end)
		button.MouseButton1Click:Connect(function()
			el:Set(el.Value + step * direction)
		end)
	end
	onDrag(hit, function(position)
		local alpha = (position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)
		el:Set(min + math.clamp(alpha, 0, 1) * (max - min))
	end)
	value.FocusLost:Connect(function()
		el:Set(tonumber(string.match(value.Text, "%-?%d*%.?%d+")))
		render()
	end)
	render(0)
	register(flag, el, options)
	return el
end

-- options: Text, Default, Placeholder, Numeric, Callback. Fires when focus is lost.
function Group:AddInput(flag, options)
	local el = makeElement(self, "Input", options, 37, "UnselectedText")
	el.Value = options.Default or ""
	local textBox = new("TextBox", {
		Text = el.Value, PlaceholderText = options.Placeholder or "", Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0),
		ClipsDescendants = true, Parent = field(el),
	})
	function el:Set(value)
		value = tostring(value)
		if options.Numeric and value ~= "" and not tonumber(value) then
			textBox.Text = self.Value
			return
		end
		textBox.Text = value
		if value ~= self.Value then
			self.Value = value
			self:_fire(value)
		end
	end
	textBox.Focused:Connect(function() paint(el._label, "TextColor3", "Accent", true) end)
	textBox.FocusLost:Connect(function()
		paint(el._label, "TextColor3", "UnselectedText", true)
		el:Set(textBox.Text)
	end)
	register(flag, el, options)
	return el
end

-- Value handling shared by dropdowns and lists.
local function makeChoice(el, options, render)
	el.Values = options.Values or {}
	-- Keeps only known values. Accepts an array or a set for Multi.
	local function clean(value)
		if not options.Multi then
			return table.find(el.Values, value) and value or nil
		end
		local set = {}
		if type(value) == "table" then
			for key, item in value do
				local name = type(key) == "number" and item or item and key
				if table.find(el.Values, name) then
					set[name] = true
				end
			end
		end
		return set
	end
	el.Value = clean(options.Default)
	function el:Set(value)
		local cleaned = clean(value)
		if not options.Multi and (cleaned == self.Value or cleaned == nil and not (value == nil and options.AllowNull)) then
			return
		end
		self.Value = cleaned
		render()
		self:_fire(cleaned)
	end
	function el:SetValues(values)
		self.Values = values
		local before = self.Value
		self.Value = clean(before)
		render(true)
		if not options.Multi and before ~= self.Value then
			self:_fire(self.Value)
		end
	end
	function el:_isSelected(name)
		if options.Multi then
			return self.Value[name] == true
		end
		return self.Value == name
	end
	function el:_pick(name)
		if options.Multi then
			local set = table.clone(self.Value)
			set[name] = not set[name] or nil
			self:Set(set)
		elseif options.AllowNull and self.Value == name then
			self:Set(nil)
		else
			self:Set(name)
		end
	end
end

-- Fills scroll with the element's options. Returns functions to restyle and to filter them.
-- shortcut: one row per value, add row recycling if lists reach thousands
local function optionRows(el, scroll, onPick)
	local rows = {}
	local function mark(name, over)
		local selected = el:_isSelected(name)
		rows[name].FontFace = selected and BOLD or REGULAR
		paint(rows[name], "TextColor3", selected and "Accent" or over and "SelectedText" or "UnselectedText")
	end
	for order, name in el.Values do
		local item = new("TextButton", {
			Text = name, Size = UDim2.new(1, -4, 0, 24), LayoutOrder = order, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd, Parent = scroll,
		}, { pad(0, 4, 0, 6) })
		rows[name] = item
		mark(name)
		item.MouseEnter:Connect(function() mark(name, true) end)
		item.MouseLeave:Connect(function() mark(name) end)
		item.MouseButton1Click:Connect(function()
			el:_pick(name)
			if onPick then
				onPick()
			end
		end)
	end
	return function()
		for name in rows do
			mark(name)
		end
	end, function(query)
		query = string.lower(query)
		for name, item in rows do
			item.Visible = string.find(string.lower(name), query, 1, true) ~= nil
		end
	end
end

local function searchField(props, onChange)
	local frame = box(props)
	local textBox = new("TextBox", { PlaceholderText = "Search...", Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0), Parent = frame })
	textBox:GetPropertyChangedSignal("Text"):Connect(function()
		onChange(textBox.Text)
	end)
	return frame
end

-- options: Text, Values (strings), Default, Multi, AllowNull, Search, Placeholder, Callback
-- Value is a string or nil; with Multi it is a set: { [name] = true }.
function Group:AddDropdown(flag, options)
	local el = makeElement(self, "Dropdown", options, 37, "UnselectedText")
	local frame = field(el)
	local shown = new("TextLabel", { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = frame })
	for i = 0, 2 do
		new("Frame", {
			Position = UDim2.new(1, i * 4 - 15, 0, 8), Size = UDim2.fromOffset(2, 2), BackgroundColor3 = "UnselectedText",
			BackgroundTransparency = 0.35, Parent = frame,
		})
	end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = frame })
	local restyle

	makeChoice(el, options, function(rebuilt)
		if rebuilt then
			local index = popupFor(hit)
			if index then
				closePopups(index - 1)
			end
		end
		local text = el.Value
		if options.Multi then
			local names = {}
			for _, name in el.Values do
				if el.Value[name] then
					table.insert(names, name)
				end
			end
			text = #names > 0 and table.concat(names, ", ") or nil
		end
		shown.Text = text or options.Placeholder or ""
		paint(shown, "TextColor3", text and "SelectedText" or "UnselectedText")
		if restyle then
			restyle()
		end
	end)
	el:SetValues(el.Values)

	hit.MouseButton1Click:Connect(function()
		local index = popupFor(hit)
		if index then
			closePopups(index - 1)
			return
		end
		local searchable = options.Search or #el.Values > 12
		local top = searchable and 27 or 1
		local height = math.clamp(#el.Values, 1, 4) * 24 + 4
		local width = frame.AbsoluteSize.X
		local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(width, top + height), Active = true })
		local body = box({ Position = UDim2.fromOffset(0, top), Size = UDim2.new(1, 0, 0, height), Parent = holder })
		local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
		local filter
		restyle, filter = optionRows(el, scroll, function()
			if not options.Multi then
				closePopups((popupFor(hit) or 1) - 1)
			end
		end)
		if searchable then
			searchField({ Position = UDim2.fromOffset(0, 1), Size = UDim2.new(1, 0, 0, 18), Parent = holder }, filter)
		end
		paint(el._label, "TextColor3", "Accent", true)
		openPopup(holder, hit, width, top + height, function()
			restyle = nil
			paint(el._label, "TextColor3", "UnselectedText", true)
		end)
	end)
	register(flag, el, options)
	return el
end

-- An always-open list. Same options as a dropdown, plus Rows (visible rows, default 6).
function Group:AddList(flag, options)
	local searchTop = options.Search and 26 or 0
	local rows = options.Rows or 6
	local el = makeElement(self, "List", options, searchTop + 17 + rows * 24 + 5, "UnselectedText")
	el._label.Position = UDim2.fromOffset(0, searchTop + 1)
	local body = box({ Position = UDim2.fromOffset(1, searchTop + 17), Size = UDim2.new(1, -2, 0, rows * 24 + 4), Parent = el.Row })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
	local restyle, filter
	local function rebuild()
		for _, child in scroll:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		restyle, filter = optionRows(el, scroll)
	end
	makeChoice(el, options, function(rebuilt)
		if rebuilt then
			rebuild()
		else
			restyle()
		end
	end)
	rebuild()
	if options.Search then
		searchField({ Position = UDim2.fromOffset(1, 1), Size = UDim2.new(1, -2, 0, 18), Parent = el.Row }, function(query)
			filter(query)
		end)
	end
	register(flag, el, options)
	return el
end

----------------------------------------------------------------------
-- HUD boxes: watermark, dock, keybind list, spectators
----------------------------------------------------------------------

-- A small accent-framed box that grows with its content. Returns the outer frame and the body.
local function hudBox(parent, position, padding)
	local body = new("Frame", { BackgroundColor3 = "Background", AutomaticSize = Enum.AutomaticSize.XY }, { padding })
	local outer = new("Frame", { Position = position, BackgroundColor3 = "Outline", AutomaticSize = Enum.AutomaticSize.XY, Active = true, Parent = parent }, {
		pad(1, 1, 1, 1), glow(),
		new("Frame", { BackgroundColor3 = "Accent", AutomaticSize = Enum.AutomaticSize.XY }, { pad(1, 1, 1, 1), body }),
	})
	draggable(outer, outer)
	return outer, body
end

local function autoLabel(props)
	props.AutomaticSize = Enum.AutomaticSize.XY
	props.Size = UDim2.fromOffset(0, 12)
	return new("TextLabel", props)
end

local SHORT_KEYS = { MouseButton2 = "MB2", MouseButton3 = "MB3" }

local function refreshKeybindList()
	if not hud then
		return
	end
	for _, el in keybinds do
		if not el._listRow then
			local row = box({ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = #keybinds + 1, Visible = false, Parent = hud.keybindRows }, { pad(0, 6, 0, 5) })
			el._listLabel = new("TextLabel", { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), Parent = row })
			el._listRow = row
			el._listed = false
		end
		el._listLabel.Text = string.format("[%s] %s ~ (%s)", SHORT_KEYS[el.Value] or el.Value, el.Name, el.Mode)
		if el._listed ~= el.Active then
			el._listed = el.Active
			fade(el._listRow, el.Active)
		end
	end
end

----------------------------------------------------------------------
-- Keybinds
----------------------------------------------------------------------

local MODES = { "Toggle", "Hold", "Always", "Press" }

-- Builds the key text inside host's slot. `toggle` is set when the key drives a toggle.
local function attachKeybind(el, toggle, flag, options)
	el.Value = validKey(options.Default) and options.Default or "None"
	el.Active = false
	el.Mode = options.Mode or (toggle and "Toggle" or "Press")
	el.Name = options.Text or (toggle and toggle._label.Text) or flag
	assert(table.find(MODES, el.Mode), "Quartz: unknown keybind mode '" .. tostring(el.Mode) .. "'")
	local chip = new("TextButton", {
		Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, FontFace = BOLD, TextColor3 = "UnselectedText",
		LayoutOrder = 10, ZIndex = 3, Parent = el._slot,
	})

	local function render()
		chip.Text = "<" .. (SHORT_KEYS[el.Value] or el.Value) .. ">"
		paint(chip, "TextColor3", "UnselectedText")
		refreshKeybindList()
	end
	local function activate(active)
		el.Active = active
		if toggle then
			toggle:Set(active)
		end
		if options.Callback then
			task.spawn(options.Callback, active)
		end
		refreshKeybindList()
	end
	function el:Set(value)
		if validKey(value) and value ~= self.Value then
			self.Value = value
			self:_fire(value)
		end
		render()
	end
	function el:SetMode(mode)
		if not table.find(MODES, mode) or mode == self.Mode then
			return
		end
		self.Mode = mode
		if self.Active ~= (mode == "Always") then
			activate(mode == "Always")
		end
		refreshKeybindList()
	end
	-- Called by the global input handler.
	function el:_key(down)
		if self.Disabled or toggle and toggle.Disabled or self.Mode == "Always" then
			return
		elseif self.Mode == "Hold" then
			if self.Active ~= down then
				activate(down)
			end
		elseif not down then
			return
		elseif self.Mode == "Toggle" then
			activate(not (if toggle then toggle.Value else self.Active))
		elseif toggle then
			toggle:Set(not toggle.Value)
		elseif options.Callback then
			task.spawn(options.Callback, true)
		end
	end
	function el:_save()
		return { key = self.Value, mode = self.Mode }
	end
	function el:_load(saved)
		if type(saved) == "table" then
			self:Set(saved.key)
			self:SetMode(saved.mode)
		end
	end

	chip.MouseButton1Click:Connect(function()
		if capture then
			capture(nil)
		end
		chip.Text = "<...>"
		paint(chip, "TextColor3", "Accent")
		capture = function(name)
			capture = nil
			el:Set(name or el.Value)
		end
	end)
	-- Right click picks the mode.
	chip.MouseButton2Click:Connect(function()
		local choice = { Values = MODES, _isSelected = function(_, name) return name == el.Mode end, _pick = function(_, name) el:SetMode(name) end }
		local holder = box({ Size = UDim2.fromOffset(74, #MODES * 24 + 4), Active = true })
		local rows = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = holder }, { list(0) })
		optionRows(choice, rows, function()
			closePopups((popupFor(chip) or 1) - 1)
		end)
		openPopup(holder, chip, 74, #MODES * 24 + 4)
	end)
	if toggle then
		-- Clicking the toggle by hand keeps the list in step.
		toggle:OnChanged(function(value)
			if el.Mode == "Toggle" then
				el.Active = value and el.Value ~= "None"
				refreshKeybindList()
			end
		end)
		el.Active = el.Mode == "Toggle" and toggle.Value and el.Value ~= "None"
	end
	table.insert(keybinds, el)
	-- Callback means "key pressed" here, so it is kept out of the change listeners.
	register(flag, el, { NoSave = options.NoSave })
	render()
	if el.Mode == "Always" then
		activate(true)
	end
	return el
end

-- options: Text, Default (key name), Mode ("Press" | "Toggle" | "Hold" | "Always"), Callback(active)
function Group:AddKeybind(flag, options)
	return attachKeybind(makeElement(self, "Keybind", options, 11), nil, flag, options)
end

----------------------------------------------------------------------
-- Sections, tabs and window frames
----------------------------------------------------------------------

-- A titled section: accent line on top, broken by the title. props describe the fill.
local function makeSection(title, props, titleFont)
	props.BackgroundColor3 = "ElementBackground"
	local section = new("Frame", props, {
		new("UIStroke", {}),
		new("Frame", { Position = UDim2.fromOffset(-1, -1), Size = UDim2.new(1, 2, 0, 2), BackgroundColor3 = "Accent", ZIndex = 2 }),
		-- Cuts the line behind the title.
		new("Frame", { Position = UDim2.fromOffset(5, -1), Size = UDim2.fromOffset(0, 2), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = "PageBackground", ZIndex = 3 }, {
			pad(0, 4, 0, 5),
			new("TextLabel", { Text = title, FontFace = titleFont or BOLD, Position = UDim2.fromOffset(0, -6), Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X }),
		}),
	})
	return section
end

-- A bare element container, for places that need elements outside a section.
local function plainGroup(props)
	props.BackgroundTransparency = 1
	return setmetatable({ _content = new("Frame", props, { list(6) }), _count = 0 }, Group)
end

local Tab = {}
Tab.__index = Tab

local function addGroup(tab, column, title)
	local group = plainGroup({ Position = UDim2.fromOffset(6, 11), Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	tab._sections += 1
	local section = makeSection(title, { Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = tab._sections, Parent = column })
	new("UIPadding", { PaddingBottom = UDim.new(0, 7), Parent = section })
	group._content.Parent = section
	group.Frame = section
	return group
end

function Tab:AddLeftGroupbox(title)
	return addGroup(self, self._left, title)
end

function Tab:AddRightGroupbox(title)
	return addGroup(self, self._right, title)
end

function Tab:Select()
	local set = self._set
	if set.current == self then
		return
	end
	local depth = 0
	for i, popup in popups do
		if self._button:IsDescendantOf(popup.frame) then
			depth = i
		end
	end
	closePopups(depth)
	for _, tab in set.tabs do
		local on = tab == self
		tab._page.Visible = on
		tab._bar.Visible = on
		tab._button.BackgroundTransparency = on and 0 or 1
		tab._title.FontFace = on and BOLD or REGULAR
		tab._title.Position = UDim2.fromOffset(8, on and 5 or 4)
		paint(tab._title, "TextColor3", on and "SelectedText" or "UnselectedText")
	end
	set.current = self
	local at = self._page.Position
	self._page.Position = at + UDim2.fromOffset(0, 8)
	tween(self._page, { Position = at })
end

-- The outer frame shared by every window. Size and Position describe the fill.
local function makeWindow(title, size, titleFont)
	local frame = new("Frame", { Size = UDim2.fromOffset(size.X, size.Y), BackgroundColor3 = "Background", Active = true, Visible = false }, {
		new("UIStroke", { Color = "Accent" }), glow(),
		new("TextLabel", { Text = title, FontFace = titleFont or BOLD, Position = UDim2.fromOffset(9, 5), Size = UDim2.new(1, -18, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd }),
	})
	local holder = new("Frame", { Position = UDim2.fromOffset(10, 24), Size = UDim2.new(1, -20, 1, -34), BackgroundColor3 = "PageHolder", Parent = frame }, { new("UIStroke", {}) })
	return frame, holder
end

-- The page area inside a holder. top is where its fill starts.
local function makePage(holder, top)
	return new("Frame", { Position = UDim2.fromOffset(7, top), Size = UDim2.new(1, -14, 1, -top - 7), BackgroundColor3 = "PageBackground", Parent = holder }, { new("UIStroke", {}) })
end

local function makeTabSet(holder)
	return {
		tabs = {},
		page = makePage(holder, 27),
		row = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(7, 7), Size = UDim2.new(1, -14, 0, 20), ZIndex = 2, Parent = holder }, { list(0, { FillDirection = HORIZONTAL }) }),
	}
end

-- plain tabs get an empty frame instead of scrolling columns.
local function addTab(set, name, plain)
	local tab = setmetatable({ Name = name, _set = set, _sections = 0 }, Tab)
	tab._button = new("Frame", {
		Size = UDim2.fromOffset(0, 20), BackgroundColor3 = "PageBackground", BackgroundTransparency = 1,
		LayoutOrder = #set.tabs + 1, Parent = set.row,
	})
	tab._title = new("TextLabel", {
		Text = name, TextColor3 = "UnselectedText", Position = UDim2.fromOffset(8, 4), Size = UDim2.fromOffset(0, 12),
		AutomaticSize = Enum.AutomaticSize.X, Parent = tab._button,
	})
	local function fit()
		tab._button.Size = UDim2.fromOffset(math.ceil(tab._title.TextBounds.X) + 16, 20)
	end
	tab._title:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	fit()
	tab._bar = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = tab._button }, {
		new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = "Accent" }),
		new("Frame", { Position = UDim2.fromOffset(-1, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = "Outline" }),
		new("Frame", { Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = "Outline" }),
	})
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = tab._button })
	hit.MouseButton1Click:Connect(function()
		tab:Select()
	end)

	if plain then
		tab._page = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = set.page })
	else
		local columns = list(8, { FillDirection = HORIZONTAL })
		local page = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), ScrollBarThickness = 0, Visible = false, Parent = set.page }, { columns, pad(12, 5, 6, 6) })
		tab._page = page
		local function column(order)
			return new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order, Parent = page }, { list(10) })
		end
		tab._left, tab._right = column(1), column(2)
		-- Two columns side by side, stacked when the window is narrow.
		local function arrange()
			local narrow = page.AbsoluteSize.X < 400
			columns.FillDirection = narrow and Enum.FillDirection.Vertical or HORIZONTAL
			local size = narrow and UDim2.fromScale(1, 0) or UDim2.new(0.5, -4, 0, 0)
			tab._left.Size, tab._right.Size = size, size
		end
		page:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrange)
		page:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			closePopups()
		end)
		arrange()
	end
	table.insert(set.tabs, tab)
	if #set.tabs == 1 then
		tab:Select()
	end
	return tab
end

----------------------------------------------------------------------
-- Color picker
----------------------------------------------------------------------

local function toHex(color)
	return "#" .. string.upper(color:ToHex())
end

-- options: Default, Transparency, Animated (adds the Settings tab with fading and rainbow)
local function attachColorPicker(el, flag, options)
	el.Value = options.Default or rgb(255, 255, 255)
	el.Transparency = options.Transparency or 0
	el.Mode = "Solid"
	el.ColorA, el.ColorB, el.Speed = rgb(255, 255, 255), rgb(0, 0, 0), 50
	local hue, sat, val = el.Value:ToHSV()
	local swatch = new("TextButton", {
		Size = UDim2.fromOffset(30, 12), LayoutOrder = 20, ZIndex = 3, BackgroundTransparency = 0, BackgroundColor3 = el.Value, Parent = el._slot,
	}, { shade(24, { { 0, 1 }, { 1, 0.42 } }), new("UIStroke", {}) })
	local renderPopup

	local function change(color, transparency)
		if color == el.Value and transparency == el.Transparency then
			return
		end
		el.Value, el.Transparency = color, transparency
		swatch.BackgroundColor3 = color
		el:_fire(color, transparency)
	end
	function el:Set(color, transparency)
		if typeof(color) ~= "Color3" then
			return
		end
		hue, sat, val = color:ToHSV()
		change(color, math.clamp(transparency or self.Transparency, 0, 1))
		if renderPopup then
			renderPopup()
		end
	end
	function el:SetMode(mode)
		self.Mode = mode
		animated[self] = mode ~= "Solid" or nil
	end
	-- Called every frame while the mode is not Solid.
	function el:_animate(clock)
		if self.Mode == "Rainbow" then
			self:Set(Color3.fromHSV(clock * self.Speed / 250 % 1, 0.75, 1))
		else
			self:Set(self.ColorA:Lerp(self.ColorB, (math.sin(clock * self.Speed / 25) + 1) / 2))
		end
	end
	function el:_save()
		return {
			color = toHex(self.Value), alpha = self.Transparency, mode = self.Mode,
			a = toHex(self.ColorA), b = toHex(self.ColorB), speed = self.Speed,
		}
	end
	function el:_load(saved)
		if type(saved) ~= "table" then
			return
		end
		local function read(hex, fallback)
			local ok, color = pcall(Color3.fromHex, hex)
			return ok and color or fallback
		end
		self:Set(read(saved.color, self.Value), tonumber(saved.alpha))
		if options.Animated then
			self.ColorA, self.ColorB = read(saved.a, self.ColorA), read(saved.b, self.ColorB)
			self.Speed = tonumber(saved.speed) or self.Speed
			self:SetMode((saved.mode == "Fading" or saved.mode == "Rainbow") and saved.mode or "Solid")
		end
	end

	swatch.MouseButton1Click:Connect(function()
		local index = popupFor(swatch)
		if index then
			closePopups(index - 1)
			return
		end
		local frame, holder = makeWindow(options.Text or "Colorpicker", Vector2.new(285, 312), REGULAR)
		local set = makeTabSet(holder)
		local page = addTab(set, "Color", true)._page

		local square = new("Frame", { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(194, 182), Active = true, Parent = page })
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), Parent = square }, { new("UIGradient", { Transparency = NumberSequence.new(0, 1) }) })
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(0, 0, 0), ZIndex = 2, Parent = square }, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }) })
		local cursor = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(4, 4), ZIndex = 3, Parent = square }, { new("UIStroke", { Color = rgb(0, 0, 0) }) })

		local function strip(x)
			local bar = new("Frame", { Position = UDim2.fromOffset(x, 6), Size = UDim2.fromOffset(17, 182), BackgroundColor3 = rgb(255, 255, 255), ClipsDescendants = true, Active = true, Parent = page })
			local marker = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.new(1, 0, 0, 1), ZIndex = 4, BackgroundColor3 = rgb(255, 255, 255), Parent = bar }, { new("UIStroke", { Color = rgb(0, 0, 0) }) })
			return bar, marker
		end
		local alphaBar, alphaMarker = strip(207)
		for i = 0, 11 do
			for j = 0, 1 do
				new("TextLabel", {
					Text = ICONS.checker, TextColor3 = rgb(190, 190, 190), TextStrokeTransparency = 1,
					Position = UDim2.fromOffset(j * 16, i * 16), Size = UDim2.fromOffset(16, 12), Parent = alphaBar,
				})
			end
		end
		local alphaFill = new("Frame", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = alphaBar }, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0, 1) }) })
		local hueBar, hueMarker = strip(229)
		local stops = {}
		for i = 0, 6 do
			table.insert(stops, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6 % 1, 1, 1)))
		end
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), Parent = hueBar }, { new("UIGradient", { Rotation = 90, Color = ColorSequence.new(stops) }) })

		local function entry(y, parse)
			local textBox = new("TextBox", { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0), Parent = box({ Position = UDim2.fromOffset(6, y), Size = UDim2.fromOffset(239, 18), Parent = page }) })
			textBox.FocusLost:Connect(function()
				local ok, color = pcall(parse, textBox.Text)
				if ok and color then
					el:Set(color)
				end
				if renderPopup then
					renderPopup()
				end
			end)
			return textBox
		end
		local rgbBox = entry(195, function(text)
			local r, g, b = string.match(text, "(%d+)%D+(%d+)%D+(%d+)")
			return r and rgb(math.min(tonumber(r), 255), math.min(tonumber(g), 255), math.min(tonumber(b), 255))
		end)
		local hexBox = entry(220, Color3.fromHex)

		function renderPopup()
			square.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			alphaFill.BackgroundColor3 = el.Value
			cursor.BackgroundColor3 = el.Value
			cursor.Position = UDim2.fromScale(sat, 1 - val)
			alphaMarker.Position = UDim2.fromScale(0, el.Transparency)
			hueMarker.Position = UDim2.fromScale(0, hue)
			local c = el.Value
			rgbBox.Text = string.format("%d, %d, %d", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
			hexBox.Text = toHex(c)
		end
		-- hue/sat/val are kept apart from Value so dragging through grey or black keeps the hue.
		local function pick(transparency)
			change(Color3.fromHSV(hue, sat, val), transparency or el.Transparency)
			if renderPopup then
				renderPopup()
			end
		end
		local function along(bar, position)
			return math.clamp((position.Y - bar.AbsolutePosition.Y) / bar.AbsoluteSize.Y, 0, 1)
		end
		onDrag(square, function(position)
			sat = math.clamp((position.X - square.AbsolutePosition.X) / square.AbsoluteSize.X, 0, 1)
			val = 1 - along(square, position)
			pick()
		end)
		onDrag(hueBar, function(position)
			hue = along(hueBar, position)
			pick()
		end)
		onDrag(alphaBar, function(position)
			pick(along(alphaBar, position))
		end)

		if options.Animated then
			local group = plainGroup({ Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -12), Parent = addTab(set, "Settings", true)._page })
			group:AddDropdown(nil, { Internal = true, Text = "Mode", Values = { "Solid", "Fading", "Rainbow" }, Default = el.Mode, Callback = function(mode) el:SetMode(mode) end })
			group:AddColorPicker(nil, { Internal = true, Text = "Color", Default = el.ColorA, Callback = function(color) el.ColorA = color end })
			group:AddColorPicker(nil, { Internal = true, Text = "Color", Default = el.ColorB, Callback = function(color) el.ColorB = color end })
			group:AddSlider(nil, { Internal = true, Text = "Speed", Min = 1, Max = 100, Default = el.Speed, Suffix = "%", Callback = function(speed) el.Speed = speed end })
		end
		renderPopup()
		openPopup(frame, swatch, 285, 312, function()
			renderPopup = nil
		end)
	end)
	register(flag, el, options)
	return el
end

-- options: Text, Default (Color3), Transparency, Animated, Callback(color, transparency)
function Group:AddColorPicker(flag, options)
	return attachColorPicker(makeElement(self, "ColorPicker", options, 12, "UnselectedText"), flag, options)
end

-- An element that lives in a toggle's row.
local function addon(host, kind)
	assert(host.Type == "Toggle", "Quartz: Add" .. kind .. " on an element works for toggles only")
	return setmetatable({ Type = kind, Row = host.Row, _slot = host._slot, _label = host._label, _scrim = host._scrim, _listeners = {} }, Element)
end

function Element:AddKeybind(flag, options)
	attachKeybind(addon(self, "Keybind"), self, flag, options or {})
	return self
end

function Element:AddColorPicker(flag, options)
	attachColorPicker(addon(self, "ColorPicker"), flag, options or {})
	return self
end

----------------------------------------------------------------------
-- Library functions
----------------------------------------------------------------------

local topZ = 1

local function setOpen(win, open)
	if win.Open == open then
		return
	end
	win.Open = open
	if win._icon then
		paint(win._icon, "TextColor3", open and "Accent" or "UnselectedText", true)
	end
	if Library.Visible then
		fade(win.Frame, open)
	end
end

local function addWindow(frame, position, icon, open)
	frame.Position = UDim2.fromOffset(math.round(position.X), math.round(position.Y))
	frame.Parent = layer
	draggable(frame, frame)
	local win = { Frame = frame, Open = false, _home = frame.Position }
	table.insert(windows, win)
	if icon then
		local cell = box({ Size = UDim2.fromOffset(25, 26), LayoutOrder = #windows, Parent = dock.cells })
		win._icon = new("TextLabel", {
			Text = ICONS[icon] or icon, TextStrokeTransparency = 1, TextColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1), Parent = cell,
		})
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = cell })
		hit.MouseButton1Click:Connect(function()
			setOpen(win, not win.Open)
		end)
	end
	if open ~= false then
		setOpen(win, true)
	end
	return win
end

function Library:SetAccent(color)
	self:SetColor("Accent", color)
end

function Library:Toggle(visible)
	if visible == nil then
		visible = not self.Visible
	end
	if visible == self.Visible or not main then
		return
	end
	self.Visible = visible
	closePopups()
	if tooltip.Visible then
		fade(tooltip, false)
	end
	for _, win in windows do
		if win.Open then
			fade(win.Frame, visible)
		end
	end
	fade(dock.frame, visible)
	openButton.Visible = not visible and UIS.TouchEnabled
	hud.modal.Visible = visible
end

-- options: Title (optional, accent), Content, Duration (seconds), Type ("Info" | "Danger"). A string works too.
function Library:Notify(options)
	if self.Unloaded or not notifyHolder then
		return
	end
	if type(options) == "string" then
		options = { Content = options }
	end
	local duration = options.Duration or 5
	local color = options.Type == "Danger" and rgb(230, 80, 80) or "Accent"
	-- Without content the title is the message.
	local title, message = options.Title, options.Content
	if not message then
		title, message = nil, title or ""
	end
	local text = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY }, { list(3), pad(10, 8, 10, 10) })
	local function line(content, props)
		props.Text = content
		props.TextWrapped = true
		props.LineHeight = 1.4
		props.Parent = text
		new("UISizeConstraint", { MaxSize = Vector2.new(320, math.huge), Parent = autoLabel(props) })
	end
	if title then
		line(title, { FontFace = BOLD, TextColor3 = color, LayoutOrder = 1 })
	end
	line(message, { LayoutOrder = 2 })
	local holder = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Visible = false, Parent = notifyHolder })
	local card = box({ AutomaticSize = Enum.AutomaticSize.XY, Position = UDim2.fromOffset(-60, 0), Active = true, Parent = holder }, { text })
	local lines = new("Frame", { BackgroundTransparency = 1, Parent = card }, { new("Frame", { Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = color }) })
	-- Follows the text by hand: a scale size inside an automatic parent would stretch it.
	local function fit()
		lines.Size = UDim2.fromOffset(text.AbsoluteSize.X, text.AbsoluteSize.Y)
	end
	text:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	local progress = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = color, Parent = lines })

	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		tween(card, { Position = UDim2.fromOffset(-60, 0) })
		fade(holder, false, function()
			holder:Destroy()
		end)
	end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = lines })
	hit.MouseButton1Click:Connect(close)
	fade(holder, true)
	tween(card, { Position = UDim2.new() })
	TweenService:Create(progress, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(0, 2) }):Play()
	task.delay(duration, close)
end

function Library:SetWatermark(visible)
	hud.watermark.Visible = visible
end

function Library:SetKeybindList(visible)
	hud.keybinds.Visible = visible
end

function Library:SetSpectatorList(visible)
	hud.spectators.Visible = visible
end

-- names: array of strings to show under "Spectators".
function Library:SetSpectators(names)
	hud.spectatorNames.Text = table.concat(names, "\n")
	hud.spectatorNames.Visible = #names > 0
end

function Library:OnUnload(fn)
	table.insert(unloadCallbacks, fn)
end

function Library:Unload()
	if self.Unloaded then
		return
	end
	self.Unloaded = true
	for _, connection in connections do
		connection:Disconnect()
	end
	for _, fn in unloadCallbacks do
		task.spawn(fn)
	end
	if gui then
		gui:Destroy()
	end
end

----------------------------------------------------------------------
-- Screen setup and global input
----------------------------------------------------------------------

local function ensureGui(title)
	if gui then
		return
	end
	local parent = gethui and gethui() or Players.LocalPlayer:WaitForChild("PlayerGui")
	-- Running a script twice replaces its window. Destroying the old gui unloads the old library.
	local previous = parent:FindFirstChild("Quartz_" .. title)
	if previous then
		previous:Destroy()
	end
	gui = new("ScreenGui", {
		Name = "Quartz_" .. title, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = parent,
	})
	gui.Destroying:Once(function()
		Library:Unload()
	end)
	local function full(z)
		return new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z, Parent = gui })
	end
	local hudLayer
	hudLayer, layer, overlay = full(1), full(2), full(3)

	notifyHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(31, 81), Size = UDim2.fromOffset(330, 600), ZIndex = 20, Parent = overlay }, { list(7) })
	tooltip = box({ AutomaticSize = Enum.AutomaticSize.XY, Visible = false, ZIndex = 40, Parent = overlay }, { list(4), pad(8, 9, 8, 9) })
	autoLabel({ Name = "Title", FontFace = BOLD, TextColor3 = "Accent", LayoutOrder = 1, Parent = tooltip })
	new("UISizeConstraint", { MaxSize = Vector2.new(260, math.huge), Parent = autoLabel({ Name = "Message", TextWrapped = true, LineHeight = 1.4, LayoutOrder = 2, Parent = tooltip }) })

	hud = {}
	local body
	hud.watermark, body = hudBox(hudLayer, UDim2.fromOffset(60, 60), pad(8, 9, 8, 9))
	hud.watermark.Visible = false
	new("UIListLayout", { FillDirection = HORIZONTAL, SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	hud.watermarkTitle = autoLabel({ Text = title, FontFace = BOLD, TextColor3 = "Accent", LayoutOrder = 1, Parent = body })
	hud.watermarkText = autoLabel({ LayoutOrder = 2, Parent = body })

	hud.spectators, body = hudBox(hudLayer, UDim2.fromOffset(396, 116), pad(12, 12, 12, 12))
	hud.spectators.Visible = false
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), Parent = body })
	autoLabel({ Text = "Spectators", FontFace = BOLD, LayoutOrder = 1, Parent = body })
	hud.spectatorNames = autoLabel({ LineHeight = 1.4, Visible = false, LayoutOrder = 2, Parent = body })

	hud.keybinds = new("Frame", {
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Position = UDim2.new(0, 24, 0.45, 0), Active = true, Visible = false, Parent = hudLayer,
	}, { list(2) })
	new("Frame", { BackgroundColor3 = "Accent", AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 21), LayoutOrder = 1, Parent = hud.keybinds }, {
		shade(20, { { 0, 0.72 }, { 0.45, 0.86 }, { 0.6, 0.6 }, { 0.8, 0.84 }, { 1, 0.66 } }), glow(), pad(0, 7, 0, 5),
		new("TextLabel", { Text = "Keybinds", FontFace = BOLD, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0) }),
	})
	hud.keybindRows = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, LayoutOrder = 2, Parent = hud.keybinds }, { list(2) })
	draggable(hud.keybinds, hud.keybinds)
	-- Frees the mouse in first person while the menu is open.
	hud.modal = new("TextButton", { Modal = true, Size = UDim2.new(), Visible = false, Parent = gui })

	bind(RunService.Heartbeat, function()
		for el in animated do
			el:_animate(os.clock())
		end
	end)
	bind(UIS.InputBegan, function(input, processed)
		if capture then
			local name = keyName(input)
			if name == "Escape" or name == "Backspace" then
				capture("None")
			elseif name or isPress(input) then
				capture(name)
			end
			return
		end
		if isPress(input) then
			-- Close popups down to the one that was clicked.
			for i = #popups, 1, -1 do
				if inside(popups[i].frame, input.Position) or inside(popups[i].anchor, input.Position) then
					break
				end
				closePopups(i - 1)
			end
			-- Raise the clicked window, unless the click landed on a popup.
			local top
			for _, win in windows do
				if #popups == 0 and win.Frame.Visible and inside(win.Frame, input.Position) and (not top or win.Frame.ZIndex > top.Frame.ZIndex) then
					top = win
				end
			end
			if top then
				topZ += 1
				top.Frame.ZIndex = topZ
			end
		end
		local name = keyName(input)
		if not name or UIS:GetFocusedTextBox() then
			return
		elseif name == Library.ToggleKey then
			-- Ignores `processed`: games that bind this key would otherwise lock the menu shut.
			Library:Toggle()
			return
		elseif processed then
			return
		end
		for _, key in keybinds do
			if key.Value == name then
				key:_key(true)
			end
		end
	end)
	bind(UIS.InputEnded, function(input)
		if drag and (input == drag.input or input.UserInputType == Enum.UserInputType.MouseButton1 and isPress(drag.input)) then
			endDrag()
		end
		local name = keyName(input)
		for _, key in keybinds do
			if name and key.Value == name and key.Mode == "Hold" then
				key:_key(false)
			end
		end
	end)
	bind(UIS.InputChanged, function(input)
		if drag and (input == drag.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
			drag.move(input.Position)
		end
	end)
end

local function screenSize()
	return workspace.CurrentCamera.ViewportSize
end

----------------------------------------------------------------------
-- Loader
----------------------------------------------------------------------

-- options: Title, Products = { { Name, Updated, Status, StatusColor, Image } }, OnExecute(product), OnExit()
function Library:CreateLoader(options)
	ensureGui(options.Title or "Loader")
	local size, screen = Vector2.new(534, 308), screenSize()
	local frame, holder = makeWindow(options.Title or "Loader", size, REGULAR)
	frame.Position = UDim2.fromOffset(math.max(0, (screen.X - size.X) // 2), math.max(0, (screen.Y - size.Y) // 2))
	frame.Parent = layer
	draggable(frame, frame)
	local section = makeSection("Products", { Position = UDim2.fromOffset(6, 12), Size = UDim2.new(1, -12, 1, -18), Parent = makePage(holder, 7) }, REGULAR)
	local names, byName = {}, {}
	for _, product in options.Products do
		table.insert(names, product.Name)
		byName[product.Name] = product
	end

	local info = box({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 7, 1, -7), Size = UDim2.new(1, -14, 0, 72), Parent = section })
	local image = new("ImageLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(52, 52), Parent = info })
	local lines = {}
	for i = 1, 3 do
		lines[i] = new("TextLabel", { Position = UDim2.fromOffset(76, i * 15 - 1), Size = UDim2.new(1, -230, 0, 12), RichText = true, Parent = info })
	end
	local state = { _count = 0 }
	local function render()
		local product = byName[state.Value]
		image.Image = product.Image or ""
		lines[1].Text = "Game: " .. product.Name
		lines[2].Text = "Last Updated: " .. (product.Updated or "N/A")
		lines[3].Text = string.format('Status: <font color="%s">%s</font>', toHex(product.StatusColor or rgb(80, 220, 80)), product.Status or "Online")
	end
	local body = box({ Position = UDim2.fromOffset(7, 37), Size = UDim2.new(1, -14, 1, -124), Parent = section })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
	local restyle, filter
	makeChoice(state, { Values = names, Default = names[1] }, function()
		restyle()
		render()
	end)
	state._fire = function() end
	restyle, filter = optionRows(state, scroll)
	searchField({ Position = UDim2.fromOffset(7, 12), Size = UDim2.new(1, -14, 0, 18), Parent = section }, function(query)
		filter(query)
	end)
	render()

	local loader = {}
	function loader:Close(done)
		fade(frame, false, function()
			frame:Destroy()
			if done then
				done()
			end
		end)
	end
	local group = plainGroup({ Position = UDim2.new(1, -142, 0, 12), Size = UDim2.fromOffset(130, 46), Parent = info })
	group:AddButton({ Text = "Execute", Callback = function()
		loader:Close(function()
			options.OnExecute(byName[state.Value])
		end)
	end })
	group:AddButton({ Text = "Exit", Callback = function()
		loader:Close(function()
			if options.OnExit then
				options.OnExit()
			end
			if not main then
				self:Unload()
			end
		end)
	end })
	fade(frame, true)
	return loader
end

----------------------------------------------------------------------
-- Window and side panels
----------------------------------------------------------------------

local Window = {}
Window.__index = Window

function Window:AddTab(name)
	return addTab(self._set, name)
end

-- Where side panels sit around the main window; nil when the screen is too small to show them at start.
function Window:_place(slot, size)
	if self._wide then
		return self._slots[slot], true
	end
	local screen = screenSize()
	return Vector2.new(math.max(0, (screen.X - size.X) // 2), math.max(0, (screen.Y - size.Y) // 2)), false
end

-- An extra window with its own tabs. options: Title, Size (Vector2), Position (Vector2), Icon, Open
function Window:AddPanel(options)
	local size = options.Size or Vector2.new(400, 400)
	local frame, holder = makeWindow(options.Title, size)
	local position = options.Position or self:_place("none", size) or (screenSize() - size) / 2
	local panel = setmetatable({ _set = makeTabSet(holder) }, { __index = { AddTab = Window.AddTab } })
	panel.Window = addWindow(frame, position, options.Icon or string.sub(options.Title, 1, 1), options.Open)
	return panel
end

local PRIORITY_COLORS = { Client = rgb(118, 128, 205), Friendly = rgb(70, 200, 90), Enemy = rgb(230, 80, 80), Neutral = rgb(255, 255, 255) }

-- options: Title, OnSelect(player), OnPriority(player, priority), Buttons = { { Text, Callback(player) } }
function Window:AddPlayerList(options)
	options = options or {}
	local size = Vector2.new(535, 531)
	local frame, holder = makeWindow(options.Title or "Playerlist", size)
	local position, open = self:_place("players", size)
	local section = makeSection("Players", { Position = UDim2.fromOffset(6, 12), Size = UDim2.new(1, -12, 1, -18), Parent = makePage(holder, 7) }, REGULAR)
	local playerList = { Selected = Players.LocalPlayer }
	local priorities, rows = {}, {}
	local query = ""

	local footer = 58 + 26 * math.max(0, #(options.Buttons or {}))
	footer = math.max(footer, 84)
	local tableBox = box({ Position = UDim2.fromOffset(7, 38), Size = UDim2.new(1, -14, 1, -(38 + footer + 15)), Parent = section })
	local function cells(parent, texts, font)
		local labels = {}
		for i, text in texts do
			labels[i] = new("TextLabel", {
				Text = text, FontFace = font or REGULAR, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.new((i - 1) / 3, 4, 0, 0), Size = UDim2.new(1 / 3, -8, 1, 0), Parent = parent,
			})
		end
		return labels
	end
	cells(new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Parent = tableBox }), { "Name", "Team", "Priority" })
	new("Frame", { Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = "Outline", Parent = tableBox })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(1, 23), Size = UDim2.new(1, -2, 1, -24), Parent = tableBox }, { list(0) })

	local detail = box({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 7, 1, -7), Size = UDim2.new(1, -14, 0, footer), Parent = section })
	local avatar = new("ImageLabel", { BackgroundColor3 = "PageHolder", Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(62, 62), Parent = detail }, { new("UIStroke", {}) })
	local info = {}
	for i = 1, 3 do
		info[i] = new("TextLabel", { Position = UDim2.fromOffset(84, i * 15 - 4), Size = UDim2.new(1, -236, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd, Parent = detail })
	end
	local controls = plainGroup({ Position = UDim2.new(1, -142, 0, 10), Size = UDim2.new(0, 130, 1, -12), Parent = detail })
	local picker = controls:AddDropdown(nil, { Internal = true, Text = "Priority", Values = { "Neutral", "Friendly", "Enemy" }, Default = "Neutral" })
	for _, button in options.Buttons or {} do
		controls:AddButton({ Text = button.Text, Callback = function() button.Callback(playerList.Selected) end })
	end

	function playerList:GetPriority(player)
		return player == Players.LocalPlayer and "Client" or priorities[player.UserId] or "Neutral"
	end
	local function render()
		for player, row in rows do
			local selected, priority = player == playerList.Selected, playerList:GetPriority(player)
			row.frame.BackgroundTransparency = selected and 0 or 1
			row.labels[1].FontFace = selected and BOLD or REGULAR
			paint(row.labels[1], "TextColor3", selected and "Accent" or "SelectedText")
			row.labels[2].Text = player.Team and player.Team.Name or "None"
			row.labels[3].Text = priority
			row.labels[3].TextColor3 = PRIORITY_COLORS[priority]
			row.frame.Visible = query == "" or string.find(string.lower(player.Name .. " " .. player.DisplayName), query, 1, true) ~= nil
		end
		local player = playerList.Selected
		avatar.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", player.UserId)
		info[1].Text = string.format("Name: %s (%s)", player.DisplayName, player.Name)
		info[2].Text = "Priority: " .. playerList:GetPriority(player)
		info[3].Text = "Team: " .. (player.Team and player.Team.Name or "None")
	end
	local syncing = false
	function playerList:Select(player)
		self.Selected = player
		syncing = true
		picker:Set(priorities[player.UserId] or "Neutral")
		syncing = false
		picker:SetDisabled(player == Players.LocalPlayer)
		render()
		if options.OnSelect then
			task.spawn(options.OnSelect, player)
		end
	end
	function playerList:SetPriority(player, priority)
		assert(PRIORITY_COLORS[priority] and priority ~= "Client", "Quartz: unknown priority '" .. tostring(priority) .. "'")
		if player == Players.LocalPlayer then
			return
		end
		priorities[player.UserId] = priority
		if player == self.Selected then
			syncing = true
			picker:Set(priority)
			syncing = false
		end
		render()
		if options.OnPriority then
			task.spawn(options.OnPriority, player, priority)
		end
	end
	local function applyPicker(priority)
		if not syncing then
			playerList:SetPriority(playerList.Selected, priority)
		end
	end
	-- Runs in step with Set, unlike OnChanged listeners that may be resumed later.
	picker._fire = function(_, priority)
		applyPicker(priority)
	end

	local function add(player)
		local rowFrame = new("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = "Outline", LayoutOrder = player == Players.LocalPlayer and 0 or 1, Parent = scroll })
		local labels = cells(rowFrame, { player.DisplayName, "", "" })
		painted[labels[3]].TextColor3 = nil -- colored by priority, not by the theme
		for i = 1, 2 do
			new("Frame", { Position = UDim2.new(i / 3, 0, 0, 5), Size = UDim2.fromOffset(1, 12), BackgroundColor3 = "SelectedText", Parent = rowFrame })
		end
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = rowFrame })
		hit.MouseButton1Click:Connect(function()
			playerList:Select(player)
		end)
		rows[player] = { frame = rowFrame, labels = labels }
		bind(player:GetPropertyChangedSignal("Team"), function()
			if rows[player] then
				render()
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		add(player)
	end
	bind(Players.PlayerAdded, function(player)
		add(player)
		render()
	end)
	bind(Players.PlayerRemoving, function(player)
		if rows[player] then
			rows[player].frame:Destroy()
			rows[player] = nil
		end
		if playerList.Selected == player then
			playerList:Select(Players.LocalPlayer)
		end
	end)
	searchField({ Position = UDim2.fromOffset(7, 12), Size = UDim2.new(1, -14, 0, 18), Parent = section }, function(text)
		query = string.lower(text)
		render()
	end)
	playerList:Select(Players.LocalPlayer)
	playerList.Window = addWindow(frame, position, options.Icon or "players", open)
	return playerList
end

-- A grid of image cards. options: Title, Icon, OnAdd (shows an "Add" card)
function Window:AddGrid(options)
	local size = Vector2.new(582, 448)
	local frame, holder = makeWindow(options.Title, size)
	local position, open = self:_place("grid", size)
	local scroll = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), Parent = makePage(holder, 7) }, {
		pad(6, 6, 6, 6),
		new("UIGridLayout", { CellSize = UDim2.fromOffset(103, 103), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local grid, count = {}, 0
	local function card(text, color, callback)
		count += 1
		local cell = box({ LayoutOrder = count, Parent = scroll })
		local label = new("TextLabel", {
			Text = text, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.new(0, 4, 1, color == "SelectedText" and -24 or -38), Size = UDim2.new(1, -8, 0, 12), Parent = cell,
		})
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = cell })
		hit.MouseEnter:Connect(function() paint(label, "TextColor3", "Accent", true) end)
		hit.MouseLeave:Connect(function() paint(label, "TextColor3", color, true) end)
		hit.MouseButton1Click:Connect(function()
			if callback then
				task.spawn(callback)
			end
		end)
		return cell
	end
	-- options: Text, Image (asset id), Callback. Returns a function that removes the card.
	function grid:AddCard(cardOptions)
		local cell = card(cardOptions.Text, "SelectedText", cardOptions.Callback)
		local image = cardOptions.Image
		new("ImageLabel", {
			Image = type(image) == "number" and "rbxassetid://" .. image or image or "", BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 11), Size = UDim2.fromOffset(60, 60), Parent = cell,
		})
		return function()
			cell:Destroy()
		end
	end
	if options.OnAdd then
		new("TextLabel", {
			Text = ICONS.add, TextStrokeTransparency = 1, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 35),
			Size = UDim2.new(1, 0, 0, 12), Parent = card("Add", "UnselectedText", options.OnAdd),
		})
	end
	grid.Window = addWindow(frame, position, options.Icon or "brush", open)
	return grid
end

-- Shows your own character with a sample overlay. Set(part, visible) switches the parts:
-- Box, Name, Health, Distance, Tool, Flags. SetColor(part, color) recolors them.
function Window:AddPreview(options)
	options = options or {}
	local size = Vector2.new(330, 408)
	local frame, holder = makeWindow(options.Title or "Preview", size)
	local position, open = self:_place("preview", size)
	local page = makePage(holder, 7)
	local area = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(122, 182), BackgroundTransparency = 1, Parent = page })
	local view = new("ViewportFrame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(138, 138, 138), BorderSizePixel = 0, Ambient = rgb(170, 170, 170), LightColor = rgb(255, 255, 255), Parent = area })
	local camera = new("Camera", { FieldOfView = 40, Parent = view })
	view.CurrentCamera = camera

	local function text(content, props)
		props.Text = content
		props.Parent = area
		return new("TextLabel", props)
	end
	local CENTER = Enum.TextXAlignment.Center
	local parts = {
		Box = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = area }, {
			new("UIStroke", { Color = rgb(255, 255, 255) }), new("UIShadow", { Color = rgb(255, 255, 255), Transparency = 0.75, BlurRadius = UDim.new(0, 18) }),
		}),
		Name = text(Players.LocalPlayer.DisplayName, { Position = UDim2.new(-0.5, 0, 0, -17), Size = UDim2.new(2, 0, 0, 12), TextXAlignment = CENTER }),
		Flags = text("Flags", { Position = UDim2.new(1, 6, 0, -2), Size = UDim2.fromOffset(60, 12) }),
		Distance = text("100st", { Position = UDim2.new(0, 0, 1, 4), Size = UDim2.new(1, 0, 0, 12), TextXAlignment = CENTER }),
		Tool = text("none", { Position = UDim2.new(0, 0, 1, 19), Size = UDim2.new(1, 0, 0, 12), TextXAlignment = CENTER }),
		Health = new("Frame", { Position = UDim2.new(0, -7, 0, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = rgb(255, 255, 255), Parent = area }, {
			new("UIStroke", { Color = rgb(0, 0, 0) }),
			new("UIGradient", { Rotation = 90, Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, rgb(0, 255, 0)), ColorSequenceKeypoint.new(0.5, rgb(255, 165, 0)), ColorSequenceKeypoint.new(1, rgb(255, 0, 0)),
			}) }),
		}),
	}
	local model
	local function load(character)
		if model then
			model:Destroy()
		end
		local archivable = character.Archivable
		character.Archivable = true
		model = character:Clone()
		character.Archivable = archivable
		for _, inst in model:GetDescendants() do
			if inst:IsA("LuaSourceContainer") then
				inst:Destroy()
			end
		end
		model.Parent = view
		model:PivotTo(CFrame.new())
		camera.CFrame = CFrame.lookAt(Vector3.new(0, 0.2, -9.5), Vector3.new(0, -0.1, 0))
	end
	if Players.LocalPlayer.Character then
		load(Players.LocalPlayer.Character)
	end
	bind(Players.LocalPlayer.CharacterAppearanceLoaded, load)
	bind(RunService.Heartbeat, function()
		if model and frame.Visible then
			model:PivotTo(CFrame.Angles(0, os.clock() * 0.6 % (2 * math.pi), 0))
		end
	end)

	local preview = {}
	function preview:Set(part, visible)
		assert(parts[part], "Quartz: unknown preview part '" .. tostring(part) .. "'").Visible = visible
	end
	function preview:SetColor(part, color)
		local inst = assert(parts[part], "Quartz: unknown preview part '" .. tostring(part) .. "'")
		if inst:IsA("TextLabel") then
			painted[inst].TextColor3 = nil
			inst.TextColor3 = color
		elseif part == "Box" then
			inst:FindFirstChildOfClass("UIStroke").Color = color
			inst:FindFirstChildOfClass("UIShadow").Color = color
		else
			inst:FindFirstChildOfClass("UIGradient").Color = ColorSequence.new(color)
		end
	end
	preview.Window = addWindow(frame, position, options.Icon or "person", open)
	return preview
end

-- options: Title, Content, Buttons = { { Text, Variant, Callback } }
function Window:Dialog(options)
	closePopups()
	local shadeFrame = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(0, 0, 0), BackgroundTransparency = 0.5, ZIndex = 50, Visible = false, Parent = main })
	local frame, holder = makeWindow(options.Title or "", Vector2.new(320, 0))
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.Visible = true
	frame.Parent = shadeFrame
	holder.Size = UDim2.new(1, -20, 0, 0)
	holder.AutomaticSize = Enum.AutomaticSize.Y
	new("UIPadding", { PaddingBottom = UDim.new(0, 10), Parent = frame })
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), Parent = holder })
	local group = plainGroup({ Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = holder })
	group:AddLabel(options.Content or "")
	local buttons = {}
	for i, action in options.Buttons or { { Text = "OK" } } do
		buttons[i] = { Text = action.Text, Variant = action.Variant, Callback = function()
			fade(shadeFrame, false, function()
				shadeFrame:Destroy()
			end)
			if action.Callback then
				action.Callback()
			end
		end }
	end
	group:AddButtons(buttons)
	fade(shadeFrame, true)
end

----------------------------------------------------------------------
-- Configs
----------------------------------------------------------------------

local function configPath(folder, name)
	-- Letters, digits, space, - and _ only, so a name can never leave the folder.
	name = string.match(string.gsub(tostring(name or ""), "[^%w%-_ ]", ""), "^%s*(.-)%s*$")
	if name == "" then
		return nil
	end
	return folder .. "/" .. name .. ".json"
end

function Window:SaveConfig(name)
	if not hasFiles then
		return false, "File access is not available here"
	end
	local path = configPath(self._folder, name)
	if not path then
		return false, "Enter a config name"
	end
	local flags = {}
	for _, el in elements do
		if not el.NoSave then
			local value = el.Value
			if el._save then
				value = el:_save()
			elseif value == nil then
				value = { __none = true } -- JSON objects cannot hold nil
			end
			flags[el.Flag] = value
		end
	end
	local ok, err = pcall(function()
		ensureFolder(self._folder)
		env.writefile(path, HttpService:JSONEncode({ version = 2, flags = flags }))
	end)
	return ok, not ok and tostring(err) or nil
end

function Window:LoadConfig(name)
	local path = hasFiles and configPath(self._folder, name)
	if not path or not env.isfile(path) then
		return false, "Config not found"
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(env.readfile(path))
	end)
	if not ok or type(data) ~= "table" or type(data.flags) ~= "table" then
		return false, "Config file is damaged"
	end
	for _, el in elements do
		local value = data.flags[el.Flag]
		if value == nil or el.NoSave then
			continue
		elseif el._load then
			el:_load(value)
		elseif type(value) == "table" and value.__none then
			el:Set(nil)
		else
			el:Set(value)
		end
	end
	return true
end

function Window:DeleteConfig(name)
	local path = hasFiles and configPath(self._folder, name)
	if not path or not env.isfile(path) then
		return false, "Config not found"
	end
	return (pcall(env.delfile, path))
end

function Window:ListConfigs()
	local names = {}
	if hasFiles and env.isfolder(self._folder) then
		for _, path in env.listfiles(self._folder) do
			local name = string.match(path, "([^/\\]+)%.json$")
			if name then
				table.insert(names, name)
			end
		end
		table.sort(names)
	end
	return names
end

-- Pass nil to turn autoload off.
function Window:SetAutoload(name)
	if hasFiles and env.isfolder(self._folder) then
		env.writefile(self._folder .. "/autoload.txt", name or "")
	end
end

-- Call once, after every element has been created.
function Window:LoadAutoload()
	local path = self._folder .. "/autoload.txt"
	if hasFiles and env.isfile(path) then
		local name = env.readfile(path)
		if name ~= "" then
			return self:LoadConfig(name)
		end
	end
	return false
end

----------------------------------------------------------------------
-- Settings tab
----------------------------------------------------------------------

local THEME_LABELS = {
	{ "ElementBackground", "Element Background" }, { "SelectedText", "Selected Text" }, { "PageHolder", "Page Holder Background" },
	{ "UnselectedText", "Unselected Text" }, { "LowerGradient", "Lower Gradient" }, { "Outline", "Outline" },
	{ "PageBackground", "Page Background" }, { "Background", "Background" }, { "UpperGradient", "Upper Gradient" }, { "Accent", "Accent" },
}

-- Adds a ready-made tab: configs, menu behaviour, HUD and theme colors.
function Window:AddSettingsTab(name)
	local tab = self:AddTab(name or "Settings")

	local configs = tab:AddLeftGroupbox("Configuration")
	if hasFiles then
		local listing = configs:AddList("QuartzConfigList", { Text = "Configs", Values = self:ListConfigs(), Rows = 6, NoSave = true, AllowNull = true })
		local nameBox = configs:AddInput("QuartzConfigName", { Text = "Config Name:", Placeholder = "Type config name here...", NoSave = true })
		listing:OnChanged(function(value)
			nameBox:Set(value or "")
		end)
		local function report(message, ok, err)
			Library:Notify({ Content = ok and message or err or "Something went wrong", Type = ok and "Info" or "Danger", Duration = 3 })
			listing:SetValues(self:ListConfigs())
		end
		local function target()
			return nameBox.Value
		end
		configs:AddButtons({
			{ Text = "Save", Callback = function() report("Saved config " .. target(), self:SaveConfig(target())) end },
			{ Text = "Load", Callback = function() report("Loaded config " .. target(), self:LoadConfig(target())) end },
		})
		configs:AddButtons({
			{ Text = "Delete", Confirm = true, Callback = function() report("Deleted config " .. target(), self:DeleteConfig(target())) end },
			{ Text = "Refresh", Callback = function() listing:SetValues(self:ListConfigs()) end },
		})
		configs:AddButton({ Text = "Load Selected On Start", Callback = function()
			self:SetAutoload(listing.Value)
			Library:Notify({ Content = listing.Value and listing.Value .. " will load on start" or "Load on start is off", Duration = 3 })
		end })
	else
		configs:AddLabel("Saving needs file access, which is not available here.")
	end

	local menu = tab:AddLeftGroupbox("Menu")
	menu:AddDropdown("QuartzEasingStyle", {
		Text = "Easing Style", Values = { "Linear", "Cubic", "Quad", "Quart", "Quint", "Sine", "Exponential", "Back", "Circular" }, Default = Library.EasingStyle,
		Callback = function(value) Library.EasingStyle = value end,
	})
	menu:AddDropdown("QuartzEasingDirection", {
		Text = "Easing Direction", Values = { "In", "Out", "InOut" }, Default = Library.EasingDirection,
		Callback = function(value) Library.EasingDirection = value end,
	})
	menu:AddSlider("QuartzTweenSpeed", {
		Text = "Tweening Speed", Min = 0, Max = 1, Increment = 0.05, Default = Library.TweenSpeed, Suffix = "s",
		Callback = function(value) Library.TweenSpeed = value end,
	})
	local key = menu:AddKeybind("QuartzMenuKey", { Text = "Menu Bind", Default = Library.ToggleKey })
	key:OnChanged(function(value)
		if value == "None" then
			key:Set("RightShift") -- without a key the menu could not be reopened
			return
		end
		Library.ToggleKey = value
	end)
	menu:AddButton({ Text = "Reset Menu Positions", Callback = function()
		for _, win in windows do
			tween(win.Frame, { Position = win._home })
		end
	end })
	menu:AddButton({ Text = "Unload", Confirm = true, Callback = function() Library:Unload() end })

	local display = tab:AddRightGroupbox("HUD")
	display:AddToggle("QuartzWatermark", { Text = "Watermark", Default = true, Callback = function(value) Library:SetWatermark(value) end })
	display:AddDropdown("QuartzWatermarkParts", {
		Text = "Options", Values = { "Title", "Fps", "Ping" }, Default = { "Title", "Fps", "Ping" }, Multi = true,
		Callback = function(value) hud.parts = value end,
	})
	display:AddSlider("QuartzWatermarkRate", {
		Text = "Refresh Rate", Min = 0.1, Max = 5, Increment = 0.1, Default = hud.rate, Suffix = "s",
		Callback = function(value) hud.rate = value end,
	})
	display:AddToggle("QuartzKeybindList", { Text = "Keybind List", Default = true, Callback = function(value) Library:SetKeybindList(value) end })
	display:AddToggle("QuartzSpectatorList", { Text = "Spectator List", Default = true, Callback = function(value) Library:SetSpectatorList(value) end })

	local theming = tab:AddRightGroupbox("Theming")
	for _, entry in THEME_LABELS do
		theming:AddColorPicker("QuartzTheme" .. entry[1], {
			Text = entry[2], Default = theme[entry[1]],
			Callback = function(color) Library:SetColor(entry[1], color) end,
		})
	end
	return tab
end

----------------------------------------------------------------------
-- Main window
----------------------------------------------------------------------

-- options: Title, Size (Vector2), ToggleKey, ConfigFolder, Accent
function Library:CreateWindow(options)
	assert(not main, "Quartz: one window per loaded library")
	local title = options.Title or "Quartz"
	if options.ToggleKey then
		self.ToggleKey = options.ToggleKey
	end
	if options.Accent then
		theme.Accent = options.Accent
	end
	ensureGui(title)
	hud.watermarkTitle.Text = title

	local screen = screenSize()
	local size = options.Size or Vector2.new(601, 802)
	size = Vector2.new(math.min(size.X, screen.X - 24), math.min(size.Y, screen.Y - 90))

	-- The dock shows one button per window.
	local dockFrame, dockBody = hudBox(overlay, UDim2.new(0.5, 0, 0, 28), pad(7, 7, 7, 7))
	dockFrame.AnchorPoint = Vector2.new(0.5, 0)
	dockFrame.Visible = false
	new("UIListLayout", { FillDirection = HORIZONTAL, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1), Parent = dockBody })
	dock = { frame = dockFrame, cells = dockBody }

	local frame, holder = makeWindow(title, size)
	local window = setmetatable({ _set = makeTabSet(holder), _folder = "Quartz/" .. string.gsub(options.ConfigFolder or title, "[^%w%-_ ]", "") }, Window)
	-- Preview, main window, then player list with the grid under it, when there is room for all of them.
	local total = 332 + 10 + size.X + 10 + 584
	window._wide = screen.X >= total + 20 and screen.Y >= 1010
	local left, top = (screen.X - total) // 2, math.max(48, (screen.Y - 991) // 2)
	local x = window._wide and left + 342 or (screen.X - size.X) // 2
	window._slots = {
		preview = Vector2.new(left, top), players = Vector2.new(x + size.X + 10, top), grid = Vector2.new(x + size.X + 10, top + 541),
	}
	main = frame
	window.Window = addWindow(frame, Vector2.new(x, window._wide and top or math.max(80, (screen.Y - size.Y) // 2)), "home")
	fade(dockFrame, true)
	hud.modal.Visible = true

	local grip = new("TextButton", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(14, 14), ZIndex = 5, Parent = main })
	local startSize, startAt
	onDrag(grip, function(position)
		local width = math.max(320, startSize.X + position.X - startAt.X)
		local height = math.max(240, startSize.Y + position.Y - startAt.Y)
		main.Size = UDim2.fromOffset(math.round(width), math.round(height))
	end, function(position)
		closePopups()
		startAt, startSize = position, main.AbsoluteSize
	end)

	openButton = box({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(44, 44), Visible = false, Parent = overlay }, {
		new("TextLabel", { Text = string.upper(string.sub(title, 1, 1)), FontFace = BOLD, TextSize = 23, TextColor3 = "Accent", TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) }),
	})
	new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = openButton }).MouseButton1Click:Connect(function()
		self:Toggle(true)
	end)

	-- Watermark
	hud.parts, hud.rate = { Title = true, Fps = true, Ping = true }, 0.5
	local frames, since = 0, os.clock()
	bind(RunService.Heartbeat, function()
		frames += 1
		local elapsed = os.clock() - since
		if elapsed < hud.rate then
			return
		end
		local parts = {}
		if hud.parts.Fps then
			table.insert(parts, math.round(frames / elapsed) .. " fps")
		end
		if hud.parts.Ping then
			table.insert(parts, math.round(Players.LocalPlayer:GetNetworkPing() * 2000) .. " ping")
		end
		hud.watermarkTitle.Visible = hud.parts.Title == true
		hud.watermarkText.Text = (hud.parts.Title and #parts > 0 and " - " or "") .. table.concat(parts, " - ")
		frames, since = 0, os.clock()
	end)
	hud.watermark.Visible = true
	hud.keybinds.Visible = true
	hud.spectators.Visible = true
	refreshKeybindList()
	return window
end

return Library

end)()
 return modules.Runtime.start(modules,Library,state)
end
if not VALIDATION then
 local ok,result=xpcall(startHub,debug.traceback)
 if not ok then warn("[MM2 v6] Hub initialization failed: "..tostring(result));state.HubError=tostring(result)end
end
