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
    if state.HubNotify then pcall(state.HubNotify,"info","Server hop","Joining a public server with "..(candidate.maxPlayers-candidate.playing).." free slots") end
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
toggle('Auto Farm','Coin farm','Farm','Auto Farm')
toggle('Auto Farm','Coin farm','Rejoin','Auto Rejoin on Kick')
choice('Auto Farm','Coin farm','FarmMethod','Farm Method','Teleport',{'Under Map','Teleport','Fast'})
choice('Auto Farm','Coin farm','TeleportHome','Teleport Home','Lobby Spawn',{'Lobby Spawn','Map Spawn','Start Position'})
choice('Auto Farm','Coin farm','CoinFilter','Coin Filter','All',{'All','SnowToken','Coin'})
choice('Auto Farm','Coin farm','FarmOrder','Coin Order','Shortest Path',{'Shortest Path','Nearest','Densest Cluster'})
slider('Auto Farm','Coin farm','FarmSpeed','Farm Speed',21,8,22)
slider('Auto Farm','Coin farm','TeleportSpeed','Teleport Speed',25,10,26)
slider('Auto Farm','Coin farm','FastSpeed','Fast Speed',24,8,24)
slider('Auto Farm','Coin farm','MaxCoinDistance','Max Distance (0 = any)',0,0,500)
slider('Auto Farm','Coin farm','StuckTimeout','Stuck Timeout (s)',5,2,12)
for _,r in ipairs({{'FarmGun','Grab dropped gun first'},{'FullShoot','Shoot Murderer on full bag'},{'FullRespawn','Auto-Respawn on full bag'},{'AvoidMurder','Avoid Murderer'},{'FullKill','Kill all on full bag (murder role)'}})do toggle('Auto Farm','Full bag and pickups',r[1],r[2])end
for _,r in ipairs({{'WinInnocent','Innocent Win Farm'},{'WinSheriff','Sheriff Win Farm'},{'WinMurder','Murderer Kill Farm'},{'FarmEXP','EXP Farm'},{'Prestige','Auto Prestige'}})do toggle('Auto Farm','Role farm',r[1],r[2])end
toggle('Auto Farm','Zombies','ZombieShoot','Zombies: shoot as Survivor')
toggle('Auto Farm','Zombies','ZombieKill','Zombies: Kill All as Zombie')
choice('Auto Farm','Boxes','BoxID','Box','Select a box',{'Select a box'})
choice('Auto Farm','Boxes','BoxCurrency','Pay With','Auto',{'Auto'})
slider('Auto Farm','Boxes','BoxDelay','Open Delay (s)',1,.5,5,1)
toggle('Auto Farm','Boxes','BoxAnimation','Show Animation')
toggle('Auto Farm','Session monitor','FloorPlan','Floor Plan (F8)')
toggle('Auto Farm','Boxes','AutoBox','Auto Open')
for _,r in ipairs({{'Fly','Fly'},{'NoClip','No Clip'},{'CameraClip','No Clip Camera'},{'Speed','Walk Speed'},{'Jump','Jump Power'},{'InfJump','Infinite Jumps'},{'Bhop','Bunny Hop'},{'Spin','Spin'},{'AntiFling','Anti-Fling'}})do toggle('Player','Movement',r[1],r[2])end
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
toggle('Combat','Tracers','TracerOthers','Show Other Players\' Shots',true)
color('Combat','Tracers','TracerColor','Tracer Color',{110,210,255})
slider('Combat','Tracers','TracerWidth','Tracer Width',.15,.02,.5,2);slider('Combat','Tracers','TracerDuration','Tracer Duration',1.2,.3,4,1)
toggle('Sheriff','Shooting','AutoShoot','Auto Shoot Murder')
choice('Sheriff','Shooting','ShotTiming','Shot Timing','Accurate',{'Accurate','Instant'})
toggle('Sheriff','Shooting','Wallbang','Wallbang')
toggle('Sheriff','Shooting','AutoGun','Auto Pick Up Gun')
slider('Sheriff','Shooting','AutoGunDistance','Pickup Distance',1000,10,1000)
toggle('Sheriff','Shooting','GrabGun','Pick Up Gun Now')
toggle('Sheriff','Aim','SilentAim','Silent Aim');toggle('Sheriff','Aim','Resolver','Resolver',true)
choice('Sheriff','Aim','AimType','AimBot Type','Direct',{'Direct','Flick Shot'})
choice('Sheriff','Aim','AimPart','Aim Point','Torso',{'Torso','Head'})
slider('Sheriff','Aim','Prediction','Prediction (ms)',60,0,200)
slider('Sheriff','Aim','FlickSpeed','Flick Speed',5,1,10)
slider('Sheriff','Aim','FlickReturn','Flick Return %',100,0,100)
toggle('Murderer','Melee','KillAura','Kill Aura');slider('Murderer','Melee','AuraRadius','Aura Radius',20,5,200)
toggle('Murderer','Melee','KillAll','Kill All');toggle('Murderer','Melee','KillGun','Kill Gun Players')
toggle('Murderer','Throwing','KnifeAim','Knife Throw Aimbot');toggle('Murderer','Throwing','AutoThrow','Auto Throw')
slider('Murderer','Throwing','AutoRange','Auto Range',70,20,200)
choice('Murderer','Throwing','KnifeMode','Target Mode','Smart',{'Smart','Nearest','Crosshair'})
slider('Murderer','Throwing','KnifeDistance','Max Distance',250,30,400)
slider('Murderer','Throwing','KnifeFOV','Aim FOV',360,10,360)
toggle('Murderer','Throwing','KnifeWall','Wall Check',true);toggle('Murderer','Throwing','KnifePredict','Predict Movement',true)
slider('Murderer','Throwing','KnifeLead','Lead %',100,0,150)
toggle('Murderer','Throwing','Sticky','Sticky Target',true);toggle('Murderer','Throwing','TargetMarker','Target Marker',true)
toggle('Visuals','Player ESP','ESP','Enable ESP')
for _,role in ipairs({'Murderer','Sheriff','Hero','Innocent','No Role'})do toggle('Visuals','Player ESP','Show'..role:gsub(' ',''),'Show '..role,true)end
slider('Visuals','Player ESP','ESPRange','Max Distance',1000,50,2000)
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
slider('Visuals','Objects','CoinRange','Coin Distance',2000,20,2000)
choice('Visuals','Objects','CoinESPStyle','Coin Style','Highlight',{'Highlight','Marker','Both'})
choice('Visuals','Objects','CoinESPFilter','Coin Filter','All',{'All','SnowToken','Coin'})
toggle('Visuals','Objects','CoinESPWalls','Coin Through Walls',true)
slider('Visuals','Objects','CoinESPFill','Coin Fill Strength',35,0,100)
slider('Visuals','Objects','CoinESPOutline','Coin Outline Strength',100,0,100)
color('Visuals','Objects','CoinESPColor','Coin Color',{255,200,60})
color('Visuals','Objects','CoinEventColor','Event Coin Color',{110,210,255})
color('Visuals','Objects','GunESPColor','Gun Color',{80,230,110})
toggle('Visuals','Skin changer','SkinChanger','Skin Changer')
choice('Visuals','Skin changer','SkinKnife','Knife Skin','Real',{'Real','Oni Katana','Enma'})
choice('Visuals','Skin changer','SkinGun','Gun Skin','Real',{'Real','Pink Royale','Kawaii Pop','Dragon Lore','Hydra KRNL','Ejder Vandal','Bone Reaper'})
toggle('Visuals','Skin changer','SkinBelt','Knife On Belt')
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','Anticheat','GuardGunGrab','Detect gun grabbing',true);toggle('Settings','Anticheat','GuardLeave','Leave when someone cheats',true)
toggle('Settings','Server hopping','HopAlone','Hop when alone');toggle('Settings','Server hopping','HopRank','Hop for Elite and prestige servers');toggle('Settings','Server hopping','HopMix','Hop for low-level lobbies')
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
 AutoShoot='Shoots the murderer when you hold the gun.',AutoGun='Grabs a dropped gun by touching it, from any distance up to Pickup Distance. Only works while you are a living innocent.',AutoGunDistance='Farthest drop Auto Pick Up Gun will go for. The top of the slider means no limit.',GrabGun='Grabs the dropped gun now. Bind a key to it.',AimPoint='Torso is the biggest target. Head is smaller but can be worth more.',Wallbang='Shoots through walls.',
 ShotTiming='The gun can only fire about every 3 s, and the script learns the exact gap from the server. Accurate only shoots a murderer within 150 studs. Instant shoots as soon as the gun is ready.',AimType='Direct snaps to the target. Flick Shot turns the camera briefly, then back.',
 SilentAim='Aims through the weapon code in the game. Needs a compatible game version.',Resolver='Uses recent movement to work out where the target really is.',
 Prediction='How far ahead to aim, in milliseconds.',FlickSpeed='How quick the flick is.',FlickReturn='How much of the flick turns back, in percent.',
 KillAura='Attacks players inside the radius.',AuraRadius='Radius in studs.',KillAll='Attacks everyone at any distance.',KillGun='Targets players holding the gun.',
 KnifeAim='Aims knife throws through the weapon code in the game.',AutoThrow='Throws at the target when it is inside Auto Range.',
 KnifeMode='Smart favors players with guns. Nearest is closest to you. Crosshair is closest to your cursor.',KnifeDistance='Farthest target, in studs.',KnifeFOV='Widest angle a target can be at.',
 KnifeWall='Skips targets behind walls.',KnifePredict='Leads the target using its movement.',KnifeLead='Scales the lead. 100 is normal.',Sticky='Keeps the same target until it is gone.',
 TargetMarker='Marks the current target.',AutoRange='Auto Throw only fires inside this many studs.',
 ESP='Draws boxes and info on players. Redraws every frame.',ESPRange='Hides players farther away than this, in studs.',
 Visibility='Checks if each player is in line of sight.',DimHidden='Dims players behind walls instead of hiding them.',
 Boxes='Box around each player.',BoxGlow='Soft glow around full boxes.',BoxStyle='Corners draws the corners only. Full draws the whole box.',BoxThickness='Line width in pixels.',
 CornerLength='Corner size, in percent of the box.',BoxFill='Fills the box.',FillAlpha='Fill opacity, in percent.',Outline='Dark outline on text and bars.',
 Skeleton='Draws the bones.',BoneWidth='Bone width in pixels.',Health='Health bar on the left of the box.',HealthNumber='Health as a number.',
 Names='Name above the box.',NameMode='Display name, username or both.',RoleText='Role next to the box.',Distance='Distance under the box.',Weapons='Held tool under the distance.',TextSize='Text size in pixels.',
 Chams='Highlights the whole character.',ChamsThrough='Shows highlights through walls.',ChamAlpha='Fill opacity, in percent.',ChamOutline='Thin outline on the highlight.',
 Tracers='Line from the screen edge to each player.',TracerFrom='Where the lines start.',LineWidth='Line width in pixels.',Offscreen='Arrows for players who are off screen.',
 GunESP='Chams on the dropped gun, in the same style as the player chams.',GunESPColor='Color of the dropped gun chams.',CoinESP='Highlights the nearest coins. Roblox draws at most 31 highlights, so only the 31 nearest are lit.',CoinRange='Coins farther from the camera than this are not shown, in studs. The top of the slider means no limit.',CoinESPStyle='Highlight outlines the nearest coins (Roblox draws 31 highlights at most, shared with player chams). Marker draws a dot on every coin. Both does both.',
 CoinESPFilter='All lights every coin. SnowToken lights only the event coins. Coin lights only regular coins.',CoinESPWalls='Shows coin highlights through walls.',
 CoinESPFill='Fill opacity of the coin highlight, in percent.',CoinESPOutline='Outline opacity of the coin highlight, in percent.',CoinESPColor='Color of regular coins.',CoinEventColor='Color of event coins (the Snow Tokens now; whatever the event coin is called next). Any coin that is not a plain Coin uses it.',
 NoShadows='Turns off shadows.',NoLights='Turns off map lights.',NoPost='Turns off post-processing but keeps Anti-Glare.',NoParticles='Turns off particles and trails.',
 NoTextures='Strips textures.',Plastic='Swaps materials for plastic.',Darken='How dark Optimizer makes the world, in percent.',
 FPSUnlock='Raises the FPS cap to 9999 if your executor can.',LowGraphics='Drops graphics quality and simplifies materials.',SimplePlayers='Simplifies other players.',
 StopAnimations='Stops other players\' animations.',BackgroundSaver='Drops to 30 FPS while Roblox is in the background.',No3D='Stops 3D rendering. The menu stays up.',
 HopAlone='Leaves for another server after ten seconds alone in this one.',HopRank='Moves toward servers with Elite or high-prestige players when one has room.',HopMix='Moves toward servers with a mix of low-level players when one has room.',
 GuardGunGrab='Flags a player who takes the dropped gun from far away. A real pickup needs a touch, so that is a remote grab.',GuardLeave='Hops to another server when the monitor confirms someone is moving illegally or a gun grab is caught. Nobody can be kicked from here, only you can leave.',
 AntiAFK='Stops you being kicked for idling.',Stretch='Stretches the picture sideways, like a stretched resolution. Players, the map and the game menus look wider; the cheat menu does not.',SkinChanger='Shows the chosen knife and gun skins on you. Only you see them. Off puts your real weapons back.',SkinKnife='Knife skin to show. Real shows your own knife.',SkinGun='Gun skin to show. Real shows your own gun.',SkinBelt='Shows the knife skin on your belt while it is not in your hand.',Trolly='Shows the Trolly NPC.',TrollyDance='Lets Trolly dance.',TrollyVolume='Trolly volume, in percent.',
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
 local roleMemo=setmetatable({},{__mode='k'})
 function h:role(player)
  local now=os.clock();local memo=roleMemo[player]
  if memo and now-memo[1]<.1 then return memo[2],memo[3]end
  local role,alive=self:computeRole(player);roleMemo[player]={now,role,alive};return role,alive
 end
 function h:computeRole(player)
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
 -- The round map changes a few times an hour, so the child scan is done at most four times a second.
 function h:map()
  local now=os.clock();local memo=self.mapMemo
  if memo and now-memo[1]<.25 and(memo[2]==nil or memo[2].Parent)then return memo[2],memo[3],memo[4]end
  local found,geometry,bin=self:scanMap();self.mapMemo={now,found,geometry,bin};return found,geometry,bin
 end
 function h:scanMap()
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
 -- Optional profiler: set h.profile={} and read it back; costs one nil check per call otherwise.
 function h:prof(name,started)
  local p=self.profile;if not p then return end
  local e=p[name];if not e then e={t=0,n=0,max=0};p[name]=e end
  local d=os.clock()-started;e.t+=d;e.n+=1;if d>e.max then e.max=d end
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
  -- Only parts that still collide are touched while noclip is on, and nothing is touched while it is off.
  if noclip then
   for part in pairs(self.parts)do
    if not part.Parent then self.parts[part]=nil elseif part.CanCollide then self.motion:patch(part,'CanCollide',false)end
   end
  elseif self.noclipWas then
   for part in pairs(self.parts)do self.motion:restore(part,'CanCollide')end
  end
  self.noclipWas=noclip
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
 local self={cooldown=3.2,nextShot=0,nextThrow=0,nextMelee=0,targets={},history={},hooks={},effects=Scope.new()}
 local gui=h.scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubAim';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900001;gui.Parent=h.me:WaitForChild('PlayerGui')
 -- The aim circle and the target marker are Drawing objects, in the same style as the menu and the ESP.
 local DrawingLib=type(getgenv)=='function'and getgenv().Drawing or nil
 local drawn={}
 local function drawing(kind,props)
  if not DrawingLib or not DrawingLib.new then return nil end
  local ok,object=pcall(DrawingLib.new,kind);if not ok or not object then return nil end
  for key,value in pairs(props)do pcall(function()object[key]=value end)end
  drawn[#drawn+1]=object;return object
 end
 local BLACK=Color3.new(0,0,0)
 local fovBack=drawing('Circle',{NumSides=64,Thickness=3,Color=BLACK,Filled=false,Visible=false})
 local fovFill=drawing('Circle',{NumSides=64,Thickness=1,Filled=true,Visible=false})
 local fovRing=drawing('Circle',{NumSides=64,Thickness=1,Filled=false,Visible=false})
 local markerText=drawing('Text',{Text='TARGET',Size=13,Center=true,Outline=true,OutlineColor=BLACK,Font=2,Color=Color3.fromRGB(240,95,115),Visible=false})
 local markerRoot,fovOn,markerOn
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
  local part=h.values.AimPart=='Head'and char:FindFirstChild('Head')or root;local velocity=root.AssemblyLinearVelocity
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
 -- The gun fires about every 3 s (the server drops anything sooner). An echo from our own gun is the proof a shot was accepted:
 -- the next shot waits one cooldown after it, and two echoes in a row teach the real gap.
 function self:echoed(now)
  local previous=self.lastEcho;self.shotPending=nil
  if previous then
   local gap=now-previous
   if gap>2.4 and gap<self.cooldown+.25 then self.cooldown=math.clamp(math.min(self.cooldown,gap)-.04,2.6,5.5)end
  end
  self.lastEcho=now;self.nextShot=math.max(self.nextShot,now+self.cooldown+.05)
 end
 function self:gunShot(handle,from,to)
  if h.dead then return end
  if mineHandle(handle)then self:echoed(os.clock())end
  if not h.values.BulletTracers then return end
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
 -- Shots start at the muzzle the server uses (the root's GunRaycastAttachment, else the head), not at the gun in the hand.
 function self:muzzle()
  local character=h.me.Character;local root=character and character:FindFirstChild('HumanoidRootPart')
  local attachment=root and root:FindFirstChild('GunRaycastAttachment');if attachment then return attachment.WorldPosition end
  local head=character and character:FindFirstChild('Head');return head and head.Position or root and root.Position
 end
 local weaponRay=RaycastParams.new();weaponRay.FilterType=Enum.RaycastFilterType.Exclude;weaponRay.IgnoreWater=true
 local collection=game:GetService('CollectionService')
 -- The server ray is blind to nothing but our own body, the target and WeaponPassthrough parts; invisible barriers such as GlitchProof
 -- stop it even though they do not collide, so CanCollide is deliberately not respected here.
 function self:clearShot(player,origin,point)
  local ignored={}
  if h.me.Character then ignored[#ignored+1]=h.me.Character end
  if player.Character then ignored[#ignored+1]=player.Character end
  local ok,tagged=pcall(collection.GetTagged,collection,'WeaponPassthrough');if ok then for _,object in ipairs(tagged)do ignored[#ignored+1]=object end end
  weaponRay.FilterDescendantsInstances=ignored
  return h.world:Raycast(origin,point-origin,weaponRay)==nil
 end
 -- Wallbang: the server traces from the origin the client sends, so a shot blocked at the muzzle starts further along the line, at the first
 -- point (2 stud hops, 80 studs at most) that sees the target. Whether the server accepts such an origin is unverified.
 function self:wallOrigin(player,origin,point)
  local delta=point-origin;local distance=delta.Magnitude;if distance<3 then return nil end
  local direction=delta/distance
  for step=2,math.min(distance-1,80),2 do
   local candidate=origin+direction*step
   if self:clearShot(player,candidate,point)then return candidate end
  end
  -- Fallback from the supplied reference: an origin far along the target's own line of travel, at least 80 studs out, on either side.
  local root=player.Character and player.Character:FindFirstChild('HumanoidRootPart');local velocity=root and root.AssemblyLinearVelocity
  if velocity and velocity.Magnitude>=1 then
   local reach=math.clamp(velocity.Magnitude*.1,80,9000)
   for _,sign in ipairs({1,-1})do
    local candidate=point+velocity.Unit*reach*sign
    if self:clearShot(player,candidate,point)then return candidate end
   end
  end
  return nil
 end
 function self:shoot(player)
  local now=os.clock();if now<self.nextShot then return false end
  if self.shotPending and now-self.shotPending>.8 then
   -- No echo: the server dropped that shot, so we fired too early. Widen the gap and wait for it.
   self.shotPending=nil;self.cooldown=math.min(self.cooldown+.15,5.5)
   self.nextShot=math.max(now+.25,(self.lastEcho or-math.huge)+self.cooldown+.05)
   if now<self.nextShot then return false end
  end
  player=player or self:findRole('Murderer');if not player then return false end
  local gun=h:tool('Gun',true);local origin=self:muzzle();local point=self:point(player,false)
  if not gun or not origin or not point then return false end
  if h.values.ShotTiming=='Accurate'and(point-origin).Magnitude>150 then return false end
  if not self:clearShot(player,origin,point)then
   if not h.values.Wallbang then return false end
   origin=self:wallOrigin(player,origin,point);if not origin then return false end
  end
  local remote=gun:FindFirstChild('Shoot');if not remote or not remote:IsA('RemoteEvent')then h:fail('Gun','Shoot remote is unavailable');return false end
  self.nextShot=now+self.cooldown+.05;self.shotPending=now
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
  if not ok then self.shotPending=nil;h:fail('Gun',tostring(err));return false end;return true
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
 -- Touching the drop is enough, so this works from any distance and does not move the character. Only a living innocent can take the gun.
 self.grabFull=0
 function self:grabGun(force)
  if type(firetouchinterest)~='function'or h:tool('Gun')then return false end
  local role,alive=h:role(h.me)
  if not alive or role=='Murderer'or role=='Sheriff'or role=='Hero'then return false end
  local character,root=h:avatar();local _,part=h:gunDrop();if not root or not part then return false end
  local limit=h.values.AutoGunDistance
  if not force and limit<1000 and(root.Position-part.Position).Magnitude>limit then return false end
  local function fire(first)pcall(firetouchinterest,first,part,0);pcall(firetouchinterest,first,part,1)end
  fire(root)
  local now=os.clock()
  if now-self.grabFull>.12 then
   self.grabFull=now
   for _,child in ipairs(character:GetChildren())do if child:IsA('BasePart')and child~=root then fire(child)end end
  end
  return true
 end
 function self:pickup()self:grabGun(false)end
 h.setters.GrabGun=function(value)
  if value then task.spawn(function()
   local started=os.clock()
   while not h.dead and os.clock()-started<2 and not h:tool('Gun')do self:grabGun(true);h.RunService.Heartbeat:Wait()end
   if not h.dead then h:set('GrabGun',false)end
  end)end
  return true
 end
 function self:step(now)
  local v=h.values
  if not v.KnifeAim and not v.SilentAim and #self.hooks>0 then self:restoreHooks()end
  if v.KnifeAim or v.AutoThrow then self:selectKnife()else self.knifeTarget=nil end
  local point,root
  if self.knifeTarget then point,root=self:point(self.knifeTarget,true)end
  markerRoot=v.TargetMarker and(v.KnifeAim or v.AutoThrow)and root or nil
  if v.AutoThrow and root then local _,own=h:avatar();if own and(root.Position-own.Position).Magnitude<=v.AutoRange then self:throw(self.knifeTarget)end end
  if v.AutoShoot then self:shoot()end
  if v.AutoGun then self:pickup()end
  if v.KillAura or v.KillAll or v.KillGun then self:killPass(v.KillAll or v.KillGun)end
  for _,p in ipairs(h.roster)do local _,r=h:avatar(p);if r then self.history[p]={time=now,position=r.Position}else self.history[p]=nil end end
 end
 h.scope:connect(h.Players.PlayerRemoving,function(p)self.history[p]=nil end)
 h.scope:connect(h.RunService.PreRender,function(dt)
  local started=h.profile and os.clock()
  self:stepFlights()
  local v=h.values;local camera=h.world.CurrentCamera;if not camera then return end
  local mouse=(v.FOV or v.AimAssist)and h.UserInputService:GetMouseLocation()or nil
  if fovRing and(v.FOV or fovOn)then
   fovOn=v.FOV
   local center=Vector2.new(mouse and mouse.X or 0,mouse and mouse.Y or 0);local radius=v.FOVSize;local ringAlpha=1-v.FOVTransparency/100
   fovBack.Visible=v.FOV;fovRing.Visible=v.FOV;fovFill.Visible=v.FOV and v.FOVFilled
   for _,ring in ipairs({fovBack,fovRing,fovFill})do ring.Position=center;ring.Radius=radius end
   fovBack.Transparency=ringAlpha;fovRing.Color=v.FOVColor;fovRing.Transparency=ringAlpha
   fovFill.Color=v.FOVColor;fovFill.Transparency=v.FOVFill/100
  end
  if markerText and(markerRoot or markerOn)then
   local on=false
   if markerRoot and markerRoot.Parent then
    local point,visible=camera:WorldToViewportPoint(markerRoot.Position+Vector3.new(0,3.5,0))
    if visible and point.Z>0 then on=true;markerText.Position=Vector2.new(point.X,point.Y) end
   end
   markerText.Visible=on;markerOn=on
  end
  if v.AimAssist and h.UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)and not h.UserInputService:GetFocusedTextBox()then
   local target=self:findRole('Murderer');local point=target and self:point(target,false)
   if point then local screen,visible=camera:WorldToViewportPoint(point)
    if visible and(Vector2.new(screen.X,screen.Y)-mouse).Magnitude<=v.FOVSize and self:visible(target,point)then camera.CFrame=camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position,point),1-math.exp(-math.min(dt,.1)/v.AimResponse))end
   end
  end
  if started then h:prof('Combat frame',started)end
 end)
 h.scope:connect(h.UserInputService.InputBegan,function(input,processed)if not processed and not h.UserInputService:GetFocusedTextBox()and input.KeyCode==Enum.KeyCode.Q then self:shoot()end end)
 h.cleanups[#h.cleanups+1]=function()self:restoreHooks();self.effects:destroy();for _,object in ipairs(drawn)do pcall(function()object:Remove()end)end;drawn={}end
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
   -- Stretched resolution: magnify the picture sideways and leave the vertical alone, so everything looks wider and the edges are cropped.
   -- The engine only honours axis scales below 1 (measured with WorldToViewportPoint), so instead of growing the right vector the up and
   -- look vectors are shrunk by the same factor: the sideways offset is divided by the shorter look vector, the vertical one cancels out.
   local amount=1/(1+h.values.Stretch/100*.5)
   local a,b,c,d,e,f,g,i,j,k,l,m=base:GetComponents()
   self.stretched=CFrame.new(a,b,c,d,e*amount,f*amount,g,i*amount,j*amount,k,l*amount,m*amount);camera.CFrame=self.stretched
  end
 end)
 -- The game's own screen GUI is stretched the same way as the world: each top-level object of a PlayerGui ScreenGui is widened about the
 -- screen's center. The mapping is linear, so it is exact for any anchor point, and children sized by scale follow their parent. Text and
 -- offset-sized children keep their pixel size. Objects the game moves or resizes (tweens) are picked up again and re-stretched.
 local gui={tracked={},factor=1}
 local function restretch(object,entry)
  local f=gui.factor;local p,s=entry.pos,entry.size
  entry.wpos=UDim2.new(.5+(p.X.Scale-.5)*f,p.X.Offset*f,p.Y.Scale,p.Y.Offset)
  entry.wsize=UDim2.new(s.X.Scale*f,s.X.Offset*f,s.Y.Scale,s.Y.Offset)
  object.Position=entry.wpos;object.Size=entry.wsize
 end
 local function trackGui(object)
  if gui.tracked[object]or not object:IsA('GuiObject')or object.AutomaticSize~=Enum.AutomaticSize.None or object:FindFirstChildWhichIsA('UIAspectRatioConstraint')then return end
  local entry={pos=object.Position,size=object.Size,conns={}};gui.tracked[object]=entry
  entry.conns[1]=object:GetPropertyChangedSignal('Position'):Connect(function()
   if object.Position~=entry.wpos then entry.pos=object.Position;restretch(object,entry)end
  end)
  entry.conns[2]=object:GetPropertyChangedSignal('Size'):Connect(function()
   if object.Size~=entry.wsize then entry.size=object.Size;restretch(object,entry)end
  end)
  restretch(object,entry)
 end
 local function releaseGui()
  for object,entry in pairs(gui.tracked)do
   for _,c in ipairs(entry.conns)do c:Disconnect()end
   if object.Parent then pcall(function()object.Position=entry.pos;object.Size=entry.size end)end
  end
  gui.tracked={};gui.factor=1
 end
 function self:stepGui(amount)
  if not amount then if next(gui.tracked)then releaseGui()end;return end
  local playerGui=h.me:FindFirstChildOfClass('PlayerGui');if not playerGui then return end
  local changed=amount~=gui.factor;gui.factor=amount
  for object,entry in pairs(gui.tracked)do
   if not object.Parent then for _,c in ipairs(entry.conns)do c:Disconnect()end;gui.tracked[object]=nil
   elseif changed then restretch(object,entry)end
  end
  for _,screen in ipairs(playerGui:GetChildren())do
   if screen:IsA('ScreenGui')and screen.Name:sub(1,3)~='MM2'then for _,object in ipairs(screen:GetChildren())do trackGui(object)end end
  end
 end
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
  self:stepGui(v.Stretch>0 and 1+v.Stretch/200 or nil)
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
  releaseGui()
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
modules.Guard=(function()
-- Anticheat checks the retained movement monitor does not make.
-- Gun grab from range: a dropped gun is picked up by touching it, so whoever takes it has to be next to it. Someone who ends up holding
-- it after being far away fired the touch remotely (an auto-grab script). Only a client can see this, so it runs here.
local Guard={}
local REACH=18 -- studs a real pickup can start from, with room for network lag and a sprint
local WINDOW=.8 -- seconds of position history that count
local WAIT=2 -- seconds after the drop vanishes to see who is holding a gun
function Guard.new(h)
 local self={samples={},holders={},flagged={},nextAt=0}
 -- The retained monitor owns the hop reasons. Each menu switch drives one of its preferences, and the menu value is pushed once at load,
 -- so a machine that saved other preferences earlier still starts the way the menu says.
 local HOPS={GuardLeave='HopMovement',HopAlone='HopPopulation',HopRank='HopRank',HopMix='HopMix'}
 local monitor=h.monitor
 for key,preference in pairs(HOPS)do
  h.setters[key]=function(on)if monitor and monitor.SetPreference then monitor.SetPreference(preference,on)end;return true end
  if monitor and monitor.SetPreference then pcall(monitor.SetPreference,preference,h.values[key])end
 end

 local function holdsGun(player)local character=player.Character;return character~=nil and character:FindFirstChild('Gun')~=nil end
 local function alert(player,distance)
  local title='Gun taken from range'
  local body=player.Name..' picked up the dropped gun from '..math.floor(distance)..' studs away'
  local monitor=h.monitor
  if monitor and monitor.HubNotify and monitor.HubNotify('confirmed',title,body)then else h:notify(title..': '..body)end
  if h.values.GuardLeave then
   h:notify('Leaving the server')
   task.delay(1.5,function()if not h.dead and h.values.GuardLeave then pcall(h.TeleportService.Teleport,h.TeleportService,game.PlaceId,h.me)end end)
  end
 end

 function self:step(now)
  if now<self.nextAt then return end;self.nextAt=now+.1
  local active=h.values.GuardGunGrab
  if not active then self.pending=nil;self.drop=nil;return end
  local holders={}
  for _,player in ipairs(h.roster)do if player~=h.me then
   local _,root=h:avatar(player)
   if root then
    local list=self.samples[player];if not list then list={};self.samples[player]=list end
    list[#list+1]={t=now,position=root.Position}
    while #list>0 and now-list[1].t>WINDOW+.4 do table.remove(list,1)end
   else self.samples[player]=nil end
   holders[player]=holdsGun(player)
  end end
  local _,part=h:gunDrop()
  if part then self.drop=part.Position;self.pending=nil
  elseif self.drop and not self.pending then self.pending={position=self.drop,at=now,before=self.holders};self.drop=nil end
  local pending=self.pending
  if pending then
   if now-pending.at>WAIT then self.pending=nil
   else
    for player,holding in pairs(holders)do
     if holding and not pending.before[player]and not self.flagged[player]then
      -- closest this player was to the drop while the pickup could have been decided
      local nearest=math.huge
      for _,sample in ipairs(self.samples[player]or{})do
       if sample.t>=pending.at-WINDOW then nearest=math.min(nearest,(sample.position-pending.position).Magnitude)end
      end
      if nearest<math.huge then
       if nearest>REACH then self.flagged[player]=true;alert(player,nearest)end
       self.pending=nil;break
      end
     end
    end
   end
  end
  self.holders=holders
 end
 h.scope:connect(h.Players.PlayerRemoving,function(player)self.samples[player]=nil;self.flagged[player]=nil end)
 return self
end
return Guard

end)()
modules.SkinChanger=(function()
-- Local weapon skins for your own knife and gun, adapted from the supplied skin-changer source.
-- Kept: the eight built-in custom skins (loaded from their Roblox assets), the belt/hip display, the held tool, thrown knives, and the
-- inventory guards that keep the made-up items out of the real inventory and trade lists.
-- Left out: the skin database (the source loads it from __skinData, which was not supplied, so only the custom skins exist), the in-game
-- "Changer" inventory page, and sending your skin to other players.
-- Nothing here is checked against the live game beyond what the notes in docs/STATUS.md list.
local SkinChanger={}

local SKIN_EFFECT_CLASSES={'ParticleEmitter','Fire','Smoke','Sparkles','Light','Beam','Trail','Highlight'}
local SKIN_EFFECT_NAMES={ParticleEmitter=true,Fire=true,Smoke=true,Sparkles=true,PointLight=true,SpotLight=true,SurfaceLight=true}
local SKIN_REMOVED={'LuaSourceContainer','Sound','LayerCollector','Camera','Animation','RemoteEvent','RemoteFunction','BindableEvent','ValueBase','ClickDetector','ProximityPrompt','TouchTransmitter','Humanoid','SoundEffect','Configuration'}

local CUSTOM_SKINS={
	{key='Skin_Oni',nm='Oni Katana',t='Knife',asset=102752176236150,draw='iai',X={0,3.8633,0,0,0.9934,0.1145,0,-0.1145,0.9934,1,0,0},k=0.671,g={0.0034,-1.678,-0.15},trail={{0,-1.05,0},{0,2.15,0.3}},col={255,140,215},col2={255,255,255},glowOnly=true},
	{key='Skin_Enma',nm='Enma',t='Knife',asset=132111895049988,draw='twirl',X={86.827,15.1673,91.0098,1,0,0,0,0,1,0,-1,0},k=0.929,g={0,-1.542,0},trail={{0,-1,0},{0,2.1,0}},col={160,95,255},col2={60,20,140}},
	{key='Skin_PinkRoyale',nm='Pink Royale',t='Gun',asset=18930306534,draw='toss',X={-46.4803,1.0154,-6.947,0,0,1,0,1,0,-1,0,0},k=0.809,g={0,-0.186,0.68},a1={0,-0.526,0.25,1,0,0,0,0.6428,0.766,0,-0.766,0.6428},muzzle={0,0.3,-1.25},col={255,130,220},col2={255,235,250}},
	{key='Skin_KawaiiPop',nm='Kawaii Pop',t='Gun',asset=17241926751,draw='spin',X={81.924,5.4999,-7.502,-0.6225,0.756,-0.2027,0,0.259,0.966,0.7826,0.6013,-0.1612},k=1.45,g={0,-0.2,0.37},a1={0,-0.3,0.1,1,0,0,0,0.6428,0.766,0,-0.766,0.6428},muzzle={0,0.3,-0.75},col={150,215,255},col2={255,255,255}},
	{key='Skin_DragonLore',nm='Dragon Lore',t='Gun',asset=127059994564492,draw='raise',rig='sniper',X={-6.607,0.8748,6.5123,0,0,-1,0,1,0,1,0,0},k=0.39,g={0,-0.137,0.702},fore={0,-0.09,-0.02},muzzle={0,0.015,-1.66},col={255,190,80},col2={255,90,30},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_HydraKRNL',nm='Hydra KRNL',t='Gun',asset=13997931944,draw='sideroll',rig='rifle',X={204.1703,0.7481,-229.0393,1,0,0,0,1,0,0,0,1},k=0.57,g={0,-0.108,0.638},fore={0,-0.04,-0.06},muzzle={0,0.182,-1.454},col={110,255,120},col2={150,80,255},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_EjderVandal',nm='Ejder Vandal',t='Gun',asset=13889045485,draw='aktilt',rig='rifle',X={-345.7522,0.5501,-223.0126,0,0,-1,0,1,0,1,0,0},k=0.77,g={0,-0.131,0.308},fore={0,-0.06,-0.4},muzzle={0,0.208,-1.401},col={255,80,40},col2={255,210,60},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_BoneReaper',nm='Bone Reaper',t='Gun',asset=127237945887338,draw='heavy',rig='sniper',X={162.8976,5.0179,-2.2168,-0.5948,0,-0.8039,0,1,0,0.8039,0,-0.5948},k=0.37,g={0,-0.148,0.592},fore={0,-0.08,-0.12},muzzle={0,0.037,-1.665},col={235,225,175},col2={200,30,45},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
}
SkinChanger.SKINS=CUSTOM_SKINS

local SkinModel={}
function SkinModel.frame(environment,values)
	return environment.CFrame.new(table.unpack(values,1,12))
end

local CustomSkin={}

function CustomSkin.isAny(object,classes)
	for _,class in classes do if object:IsA(class) then return true end end
	return false
end

-- Puts the skins into the game's weapon table so the equip code treats them as real items. Returns the keys added, to take them out again.
function CustomSkin.register(state,database,sync)
	local environment=state.context.environment
	local byKey,items,added={}, {},{}
	for _,original in CUSTOM_SKINS do
		local spec=table.clone(original)
		spec.img="rbxthumb://type=Asset&w=150&h=150&id="..spec.asset
		byKey[spec.key]=spec
		table.insert(items,spec)
		local grip={table.unpack(spec.g)}
		for _,value in {1,0,0,0,1,0,0,0,1} do table.insert(grip,value) end
		database[spec.key]={t=spec.t,r="Custom",nm=spec.nm,img=spec.img,src="skin",d={c="Folder",n="SkinCX",p={},k={}},g=grip,a1=spec.a1,hold=spec.hold,cx=spec}
		if sync.Weapons[spec.key]==nil then
			sync.Weapons[spec.key]={ItemName=spec.nm,ItemType=spec.t,Rarity="Custom",Image=spec.img,Year=2026,ItemID=spec.asset,IsCustom=true}
			table.insert(added,spec.key)
		end
	end
	if type(sync.Rarities)=="table" and not sync.Rarities.Custom then sync.Rarities.Custom={Name="Custom",Hex="#2ef2ff",Sort=60,Color={r=46,g=242,b=255}} end
	if type(sync.Rarity)=="table" and not sync.Rarity.Custom then sync.Rarity.Custom=environment.Color3.fromRGB(46,242,255) end
	state.skin={context=state.context,templates={},loading={},ITEMS=items,byKey=byKey}
	return added
end

function CustomSkin.template(state,asset)
	if state.templates[asset]~=nil then return state.templates[asset] or nil end
	local environment=state.context.environment
	while state.loading[asset] do environment.task.wait() end
	if state.templates[asset]~=nil then return state.templates[asset] or nil end
	state.loading[asset]=true
	local result
	local ok,objects=pcall(function() return environment.game:GetObjects("rbxassetid://"..asset) end)
	if ok and type(objects)=="table" and #objects>0 then
		result=environment.Instance.new("Folder")
		for _,root in objects do
			for _,object in root:GetDescendants() do
				if object:IsA("LuaSourceContainer") then pcall(function() object.Disabled=true end) end
			end
			for _,object in root:GetDescendants() do
				if CustomSkin.isAny(object,SKIN_REMOVED) then pcall(function() object:Destroy() end) end
			end
			if root:IsA("LuaSourceContainer") then root:Destroy() else root.Parent=result end
		end
	end
	state.templates[asset],state.loading[asset]=result or false,nil
	return result
end

function CustomSkin.scaleSequence(environment,sequence,scale)
	local points={}
	for _,point in sequence.Keypoints do table.insert(points,environment.NumberSequenceKeypoint.new(point.Time,point.Value*scale,point.Envelope*scale)) end
	return environment.NumberSequence.new(points)
end

function CustomSkin.scaleEffect(environment,object,scale)
	pcall(function()
		if object:IsA("ParticleEmitter") then
			object.Size=CustomSkin.scaleSequence(environment,object.Size,scale)
			object.Speed=environment.NumberRange.new(object.Speed.Min*scale,object.Speed.Max*scale)
			object.Acceleration*=scale
			return
		end
		if object:IsA("Beam") then
			object.Width0,object.Width1=object.Width0*scale,object.Width1*scale
			object.CurveSize0,object.CurveSize1=object.CurveSize0*scale,object.CurveSize1*scale
			return
		end
		if object:IsA("Trail") then object.WidthScale=CustomSkin.scaleSequence(environment,object.WidthScale,1); return end
		if object:IsA("Light") then object.Range*=math.max(scale,0.5); return end
		if object:IsA("Fire") then object.Size*=scale end
	end)
end

function CustomSkin.build(state,skin)
	local spec=skin.cx
	local template=spec and CustomSkin.template(state,spec.asset)
	if not template then return nil end
	local environment,scale=state.context.environment,spec.k
	local origin=SkinModel.frame(environment,spec.X)
	local root=environment.Instance.new("Part")
	root.Name,root.Size,root.Transparency="SkinCX",environment.Vector3.new(0.2,0.2,0.2),1
	root.CanCollide,root.CanQuery,root.CanTouch,root.Massless,root.CastShadow=false,false,false,true,false
	local mesh=environment.Instance.new("BlockMesh")
	mesh.Scale,mesh.Parent=environment.Vector3.zero,root
	local copy=template:Clone()
	local parts={}
	for _,object in copy:GetDescendants() do if object:IsA("BasePart") then table.insert(parts,object) end end
	for _,part in parts do
		local visible=part.Transparency<0.999 and math.max(part.Size.X,part.Size.Y,part.Size.Z)<=30
		for _,child in part:GetChildren() do
			if child:IsA("DataModelMesh") and not (child:IsA("SpecialMesh") and child.MeshType==environment.Enum.MeshType.FileMesh) then
				local size=child.Scale
				if math.max(size.X,size.Y,size.Z)>20 then visible=false end
			end
		end
		if not visible then
			for _,object in part:GetDescendants() do if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then visible=true; break end end
		end
		if not visible then continue end
		local relative=origin:ToObjectSpace(part.CFrame)
		for _,child in part:GetChildren() do
			if CustomSkin.isAny(child,{"JointInstance","WeldConstraint","NoCollisionConstraint","RigidConstraint"}) then child:Destroy(); continue end
			if child:IsA("SpecialMesh") then
				if child.MeshType==environment.Enum.MeshType.FileMesh then child.Scale*=scale end
				child.Offset*=scale
				continue
			end
			if child:IsA("BlockMesh") or child:IsA("CylinderMesh") then child.Offset*=scale; continue end
			if child:IsA("Attachment") then child.Position*=scale end
		end
		part.Anchored,part.CanCollide,part.CanQuery,part.CanTouch,part.Massless,part.CastShadow=false,false,false,false,true,false
		pcall(function() part.AudioCanCollide=false end)
		part.Size*=scale
		local weld=environment.Instance.new("Weld")
		weld.Name,weld.Part0,weld.Part1,weld.C0,weld.Parent="PW",root,part,environment.CFrame.new(relative.Position*scale)*relative.Rotation,part
		part.Parent=root
	end
	copy:Destroy()
	for _,object in root:GetDescendants() do
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then CustomSkin.scaleEffect(environment,object,scale) end
		if spec.glowOnly and CustomSkin.isAny(object,{"ParticleEmitter","Fire","Smoke","Sparkles"}) then object:Destroy(); continue end
	end
	root:SetAttribute("SkinCX",true)
	return root
end

local SKIN_RIGS={
	sniper={grip={0.4,0.3,-1.05},pitch=0,left={0.45,-0.05,-0.55},right={-0.05,0,-0.12}},
	rifle={grip={0.4,-0.02,-0.92},pitch=-7,left={0.45,-0.1,-0.5},right={-0.05,-0.05,-0.1}},
}

function CustomSkin.vector(environment,values)
	return environment.Vector3.new(values[1],values[2],values[3])
end

function CustomSkin.joint(character,name)
	local motor
	for _,object in character:GetDescendants() do
		if object.Name~=name then continue end
		if object:IsA("AnimationConstraint") and object.Enabled and object.Attachment0 and object.Attachment1 then
			return {joint=object,c0=object.Attachment0.CFrame,c1=object.Attachment1.CFrame}
		end
		if object:IsA("Motor6D") and object.Enabled and object.Part0 and object.Part1 then
			motor={joint=object,c0=object.C0,c1=object.C1}
		end
	end
	return motor
end

function CustomSkin.rotationBetween(environment,from,to)
	local dot=math.clamp(from:Dot(to),-1,1)
	local axis=from:Cross(to)
	if axis.Magnitude>=1e-6 then return environment.CFrame.fromAxisAngle(axis.Unit,math.acos(dot)) end
	if dot>0 then return environment.CFrame.identity end
	local fallback=math.abs(from.X)<0.9 and environment.Vector3.xAxis or environment.Vector3.yAxis
	return environment.CFrame.fromAxisAngle(from:Cross(fallback).Unit,math.pi)
end

function CustomSkin.solveArm(environment,arm,torso,shift,target,bend)
	local shoulder,elbow,wrist=arm.shoulder,arm.elbow,arm.wrist
	local initial=torso*shoulder.c0*shoulder.c1:Inverse()+torso:VectorToWorldSpace(shift)
	local shoulderPosition=(initial*shoulder.c1).Position
	local upperLength=(elbow.c0.Position-shoulder.c1.Position).Magnitude
	local lowerLength=(wrist.c0.Position-elbow.c1.Position).Magnitude
	local direction=(target*wrist.c1).Position-shoulderPosition
	local distance=math.clamp(direction.Magnitude,math.abs(upperLength-lowerLength)+0.02,upperLength+lowerLength-0.002)
	local axis=direction.Magnitude>1e-4 and direction.Unit or environment.Vector3.new(0,-1,0)
	local wristPosition=shoulderPosition+axis*distance
	local along=(upperLength^2-lowerLength^2+distance^2)/(2*distance)
	local height=math.sqrt(math.max(upperLength^2-along^2,0))
	local perpendicular=bend-axis*bend:Dot(axis)
	perpendicular=perpendicular.Magnitude>1e-4 and perpendicular.Unit or environment.Vector3.new(0,-1,0)
	local elbowPosition=shoulderPosition+axis*along+perpendicular*height
	local currentElbow=(initial*elbow.c0).Position
	local cframe=environment.CFrame
	local upper=cframe.new(shoulderPosition)*CustomSkin.rotationBetween(environment,(currentElbow-shoulderPosition).Unit,(elbowPosition-shoulderPosition).Unit)*cframe.new(-shoulderPosition)*initial
	local lowerBase=upper*elbow.c0*elbow.c1:Inverse()
	local elbowOrigin,currentWrist=(lowerBase*elbow.c1).Position,(lowerBase*wrist.c0).Position
	local lower=cframe.new(elbowOrigin)*CustomSkin.rotationBetween(environment,(currentWrist-elbowOrigin).Unit,(wristPosition-elbowOrigin).Unit)*cframe.new(-elbowOrigin)*lowerBase
	local handOrigin=(lower*wrist.c0).Position
	local hand=cframe.new(handOrigin-target:VectorToWorldSpace(wrist.c1.Position))*target.Rotation
	shoulder.joint.Transform=shoulder.c0:Inverse()*torso:Inverse()*upper*shoulder.c1
	elbow.joint.Transform=elbow.c0:Inverse()*upper:Inverse()*lower*elbow.c1
	wrist.joint.Transform=wrist.c0:Inverse()*lower:Inverse()*hand*wrist.c1
end

function CustomSkin.arm(character,side)
	local arm={shoulder=CustomSkin.joint(character,side.."Shoulder"),elbow=CustomSkin.joint(character,side.."Elbow"),wrist=CustomSkin.joint(character,side.."Wrist")}
	if not arm.shoulder or not arm.elbow or not arm.wrist then return nil end
	return arm
end

function CustomSkin.hold(state,tool,entry,spec,weld)
	local rig=SKIN_RIGS[spec.rig]
	local character=state.context.player.Character
	local torso=character and character:FindFirstChild("UpperTorso")
	if not rig or not torso then return nil end

	local environment=state.context.environment
	local vector,cframe=environment.Vector3,environment.CFrame
	local grip=rig.grip
	local base=cframe.new(vector.new(grip[1]*torso.Size.X/1.4,grip[2]*torso.Size.Y/1.65,grip[3]*torso.Size.X/1.4))
		*cframe.Angles(math.rad(rig.pitch),0,0)*cframe.new(-CustomSkin.vector(environment,spec.g))
	weld.Part0,weld.C0=torso,base

	local step
	local function stop()
		if step then step:Disconnect(); step=nil end
	end
	local function start()
		stop()
		local current=state.context.player.Character
		local upper=current and current:FindFirstChild("UpperTorso")
		local hand=current and current:FindFirstChild("RightHand")
		local attachment=hand and hand:FindFirstChild("RightGripAttachment")
		if not upper or not attachment then return end
		local right,left=CustomSkin.arm(current,"Right"),CustomSkin.arm(current,"Left")
		if not right or not left then return end
		local gripFrame=cframe.new(CustomSkin.vector(environment,spec.g))
		local fore=spec.fore or {spec.g[1],spec.g[2]+0.05,spec.g[3]-0.7}
		local forward=-vector.new(0.45,0.35,-0.82).Unit
		local up=(vector.yAxis-forward*vector.yAxis:Dot(forward)).Unit
		local foreFrame=cframe.fromMatrix(CustomSkin.vector(environment,fore),up,forward)
		local handFrame=attachment.CFrame:Inverse()
		step=state.context.connect(state.context.runService.Stepped,function()
			if not weld.Parent or weld.Part0~=upper or not upper.Parent or tool.Parent~=current then return end
			local torsoFrame=upper.CFrame
			local visualFrame=torsoFrame*weld.C0
			pcall(CustomSkin.solveArm,environment,right,torsoFrame,CustomSkin.vector(environment,rig.right),visualFrame*gripFrame*handFrame,torsoFrame:VectorToWorldSpace(vector.new(0.7,-1,0.6)))
			pcall(CustomSkin.solveArm,environment,left,torsoFrame,CustomSkin.vector(environment,rig.left),visualFrame*foreFrame,torsoFrame:VectorToWorldSpace(vector.new(-0.7,-1,0.3)))
		end)
		table.insert(entry.connections,step)
	end
	table.insert(entry.connections,state.context.connect(tool.Equipped,start))
	table.insert(entry.connections,state.context.connect(tool.Unequipped,stop))
	if tool.Parent==character then start() end
	return base
end

function CustomSkin.easeBack(value)
	return 1+2.70158*(value-1)^3+1.70158*(value-1)^2
end

function CustomSkin.easeOut(value)
	return 1-(1-value)^3
end

local SKIN_DRAWS={
	iai={0.42,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(math.rad(-20)*remaining,math.rad(-150)*remaining,math.rad(-70)*remaining)*pivot:Inverse()
	end},
	twirl={0.62,function(cf,value,pivot)
		local remaining,back=1-CustomSkin.easeOut(value),1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(math.rad(-50)*back,0,0)*cf.Angles(0,-4*math.pi*remaining,0)*pivot:Inverse()
	end},
	toss={0.58,function(cf,value,pivot)
		return cf.new(0,4.6*value*(1-value),0)*pivot*cf.Angles(-2*math.pi*(1-CustomSkin.easeOut(value)),0,0)*pivot:Inverse()
	end},
	spin={0.6,function(cf,value,pivot)
		local shifted=pivot*cf.new(0,0.12,-0.12)
		return shifted*cf.Angles(4*math.pi*(1-CustomSkin.easeOut(value)),0,0)*shifted:Inverse()
	end},
	raise={0.7,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(math.min(value/0.7,1))
		local settle=value>0.72 and value<0.95 and math.sin((value-0.72)/0.23*math.pi) or 0
		return cf.new(0,-0.5*remaining,0.12*settle)*pivot*cf.Angles(math.rad(-55)*remaining,math.rad(20)*remaining,0)*pivot:Inverse()
	end},
	sideroll={0.5,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(0,math.rad(35)*remaining,math.rad(-90)*remaining)*pivot:Inverse()
	end},
	aktilt={0.7,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeOut(math.min(value/0.62,1))
		local settle=value>0.62 and math.sin((value-0.62)/0.38*math.pi*3)*(1-value)*2.2 or 0
		return pivot*cf.Angles(math.rad(20)*remaining+math.rad(5)*settle,0,math.rad(75)*remaining)*pivot:Inverse()
	end},
	heavy={0.8,function(cf,value,pivot)
		local eased=value<0.5 and 4*value^3 or 1-(-2*value+2)^3/2
		local remaining=1-CustomSkin.easeBack(eased)
		return cf.new(0,-0.9*remaining,0.3*remaining)*pivot*cf.Angles(math.rad(-75)*remaining,0,math.rad(15)*remaining)*pivot:Inverse()
	end},
}

function CustomSkin.effects(environment,visual,skin)
	local spec=skin.cx
	local first,second=environment.Color3.fromRGB(table.unpack(spec.col)),environment.Color3.fromRGB(table.unpack(spec.col2))
	local function attachment(name,position)
		local result=environment.Instance.new("Attachment")
		result.Name,result.Position,result.Parent=name,CustomSkin.vector(environment,position),visual
		return result
	end
	local function sequence(a,b)
		return environment.NumberSequence.new({environment.NumberSequenceKeypoint.new(0,a),environment.NumberSequenceKeypoint.new(1,b)})
	end
	if skin.t=="Knife" then
		local trail=environment.Instance.new("Trail")
		trail.Name,trail.Attachment0,trail.Attachment1="SkinSlash",attachment("SkinT0",spec.trail[1]),attachment("SkinT1",spec.trail[2])
		trail.Lifetime,trail.MinLength,trail.LightEmission,trail.LightInfluence=0.24,0.02,1,0
		trail.Color,trail.Transparency,trail.WidthScale=environment.ColorSequence.new(first,second),sequence(0.1,1),sequence(1,0.25)
		trail.Enabled,trail.Parent=false,visual
		return trail
	end
	local muzzle=attachment("SkinMuzzle",spec.muzzle)
	local flash=environment.Instance.new("ParticleEmitter")
	flash.Name,flash.Texture,flash.Color="SkinFlash","rbxasset://textures/particles/sparkles_main.dds",environment.ColorSequence.new(second,first)
	flash.LightEmission,flash.LightInfluence,flash.Rate=1,0,0
	flash.Lifetime,flash.Speed,flash.SpreadAngle=environment.NumberRange.new(0.08,0.18),environment.NumberRange.new(6,14),environment.Vector2.new(22,22)
	flash.EmissionDirection,flash.Size,flash.Enabled,flash.Parent=environment.Enum.NormalId.Front,sequence(0.7,0),false,muzzle
	local light=environment.Instance.new("PointLight")
	light.Name,light.Color,light.Range,light.Brightness,light.Shadows,light.Parent="SkinMuzzleLight",first,9,0,false,muzzle
	return nil,flash,light
end

function CustomSkin.animate(state,tool,handle,visual,entry,skin)
	local context,environment=state.context,state.context.environment
	local spec,weld=skin.cx,visual:FindFirstChild("SkinGrip")
	if not spec or not weld then return end
	local base=CustomSkin.hold(state,tool,entry,spec,weld) or weld.C0
	local pivot=environment.CFrame.new(CustomSkin.vector(environment,spec.g))
	local trail,flash,light=CustomSkin.effects(environment,visual,skin)
	local parts={}
	for _,object in visual:GetDescendants() do if object:IsA("BasePart") then table.insert(parts,object) end end
	local animation,slash=0,0
	local function set(frame)
		if weld.Parent then weld.C0=frame end
	end
	local function play(duration,update,complete)
		animation+=1
		local token,start=animation,environment.os.clock()
		local connection
		connection=context.connect(context.runService.RenderStepped,function()
			if token~=animation or not weld.Parent then connection:Disconnect(); return end
			local progress=math.clamp((environment.os.clock()-start)/duration,0,1)
			update(progress)
			if progress<1 then return end
			connection:Disconnect()
			set(base)
			if complete then complete(token) end
		end)
		table.insert(entry.connections,connection)
	end
	local draw=SKIN_DRAWS[spec.draw] or SKIN_DRAWS[skin.t=="Knife" and "iai" or "toss"]
	local function drawWeapon()
		if skin.t=="Knife" then
			pcall(function()
				local sound=environment.Instance.new("Sound")
				sound.SoundId,sound.Volume,sound.PlaybackSpeed="rbxasset://sounds/unsheath.wav",0.4,spec.draw=="twirl" and 0.9 or 1.05
				sound.Parent=handle
				sound:Play()
				environment.game:GetService("Debris"):AddItem(sound,2)
			end)
		end
		if trail and spec.draw=="iai" then trail.Enabled=true end
		play(draw[1],function(progress)
			set(base*draw[2](environment.CFrame,progress,pivot))
			local transparency=1-math.clamp(progress/0.15,0,1)
			for _,part in parts do if part.Parent then part.LocalTransparencyModifier=transparency end end
		end,function(token)
			for _,part in parts do if part.Parent then part.LocalTransparencyModifier=0 end end
			if trail then environment.task.delay(0.15,function() if animation==token and slash==0 then trail.Enabled=false end end) end
		end)
	end
	local function activate()
		if trail then
			slash+=1
			local token=slash
			trail.Enabled=true
			environment.task.delay(0.42,function() if slash==token then slash=0; trail.Enabled=false end end)
			return
		end
		pcall(function() flash:Emit(12) end)
		environment.task.spawn(function()
			local start=environment.os.clock()
			while light.Parent and environment.os.clock()-start<0.14 do
				light.Brightness=5*(1-(environment.os.clock()-start)/0.14)
				context.runService.RenderStepped:Wait()
			end
			light.Brightness=0
		end)
		local angle,distance=spec.rig and 7 or 16,spec.rig and 0.14 or 0.2
		play(0.24,function(progress)
			local amount=math.sin(math.min(progress*4,1)*math.pi/2)*(1-progress)^1.5
			set(base*pivot*environment.CFrame.Angles(math.rad(angle)*amount,0,0)*pivot:Inverse()*environment.CFrame.new(0,0,distance*amount))
		end)
	end
	table.insert(entry.connections,context.connect(tool.Equipped,function() environment.task.defer(drawWeapon) end))
	table.insert(entry.connections,context.connect(tool.Activated,activate))
	if tool.Parent==context.player.Character then environment.task.defer(drawWeapon) end
end

local WeaponSkins={}

function WeaponSkins.toolType(state,tool)
	if not tool:IsA("Tool") then return nil end
	if tool.Name=="Gun" or state.context.collection:HasTag(tool,"Weapon_Gun") then return "Gun" end
	if tool.Name=="Knife" or state.context.collection:HasTag(tool,"Weapon_Knife") then return "Knife" end
	return nil
end

function WeaponSkins.disconnect(entry)
	for _,connection in entry.connections do pcall(function() connection:Disconnect() end) end
	if entry.track then pcall(function() entry.track:Stop(0) end) end
	if entry.visual then pcall(function() entry.visual:Destroy() end) end
	for _,saved in entry.restore do
		pcall(function()
			if saved[4] then saved[1]:SetAttribute(saved[2],saved[3]); return end
			saved[1][saved[2]]=saved[3]
		end)
	end
end

function WeaponSkins.updateBackpack(state,oldImage,newImage,name)
	local playerGui=state.context.player:FindFirstChild("PlayerGui")
	local backpack=playerGui and playerGui:FindFirstChild("BackpackUI")
	local frame=backpack and backpack:FindFirstChild("BackpackFrame")
	if not frame then return end
	for _,item in frame:GetChildren() do
		local container=item:FindFirstChild("Container")
		local icon=container and container:FindFirstChild("ToolIcon")
		local label=container and container:FindFirstChild("NameLabel")
		if not icon or not label or icon.Image~=oldImage then continue end
		if oldImage=="" and label.Text~=name then continue end
		icon.Image,label.Text=newImage,""
	end
end

function WeaponSkins.clearTool(state,tool)
	local entry=state.tools[tool]
	if not entry then return end
	state.tools[tool]=nil
	WeaponSkins.disconnect(entry)
	if entry.handle then pcall(function() entry.handle.LocalTransparencyModifier=0 end) end
	if tool.Parent and entry.oldTexture~=nil then
		pcall(function() tool.TextureId=entry.oldTexture end)
		WeaponSkins.updateBackpack(state,entry.newTexture,entry.oldTexture,tool.Name)
	end
end

function WeaponSkins.clearDisplay(state,kind)
	state.displayTokens[kind]=(state.displayTokens[kind] or 0)+1
	local entry=state.displays[kind]
	if not entry then return end
	state.displays[kind]=nil
	WeaponSkins.disconnect(entry)
end

function WeaponSkins.hide(state,entry,object,keepHidden)
	local function set(property,value)
		table.insert(entry.restore,{object,property,object[property]})
		object[property]=value
	end
	if object:IsA("BasePart") then
		set("LocalTransparencyModifier",1)
		if keepHidden then
			table.insert(entry.connections,state.context.connect(object:GetPropertyChangedSignal("LocalTransparencyModifier"),function()
				if object.LocalTransparencyModifier~=1 then object.LocalTransparencyModifier=1 end
			end))
		end
	end
	if object:IsA("Decal") or object:IsA("Texture") then set("Transparency",1) end
	if (object:IsA("ParticleEmitter") or object:IsA("Fire") or object:IsA("Smoke") or object:IsA("Sparkles")
		or object:IsA("Light") or object:IsA("Trail") or object:IsA("Highlight")) and not object:IsA("Beam") then set("Enabled",false) end
end

function WeaponSkins.copyEffects(state,from,to,realName)
	local existing={}
	for _,child in from:GetChildren() do
		if not SKIN_EFFECT_NAMES[child.ClassName] or existing[child.ClassName.."|"..child.Name] then continue end
		if child:GetAttribute("SkinFx") or child:GetAttribute("SkinFX") then continue end
		local copy=child:Clone()
		copy:SetAttribute("SkinFx",true)
		copy.Parent=to
	end
end

function WeaponSkins.restoreVisual(visual)
	local objects=visual:GetDescendants()
	table.insert(objects,visual)
	for _,object in objects do
		local transparency,enabled=object:GetAttribute("SkinBase"),object:GetAttribute("SkinOn")
		if transparency~=nil then object.Transparency=transparency end
		if enabled~=nil then object.Enabled=enabled end
	end
end

function WeaponSkins.attachDual(state,entry,dual)
	if not dual:IsA("BasePart") or dual:GetAttribute("SkinDual") or not entry.visual then return end
	dual:SetAttribute("SkinDual",true)
	local visual=entry.visual:Clone()
	local weld=visual:FindFirstChild("SkinGrip")
	if weld then weld.Part0=dual end
	WeaponSkins.restoreVisual(visual)
	visual.CFrame=dual.CFrame*(weld and weld.C0 or state.context.environment.CFrame.identity)
	WeaponSkins.hide(state,entry,dual,true)
	for _,object in dual:GetDescendants() do WeaponSkins.hide(state,entry,object,object:IsA("BasePart")) end
	visual.Parent=dual
	table.insert(entry.restore,{visual,"Parent",nil})
	table.insert(entry.restore,{dual,"SkinDual",nil,true})
end

function WeaponSkins.hideLinked(state,entry,part)
	if not part:IsA("BasePart") or part.Name~="Handle" then return end
	local constraint=part:FindFirstChild("VisualConstraint")
	if not constraint or not constraint:IsA("RigidConstraint") or not constraint.Attachment0 or constraint.Attachment0.Parent~=entry.handle then return end
	part.LocalTransparencyModifier=1
	table.insert(entry.connections,state.context.connect(part:GetPropertyChangedSignal("LocalTransparencyModifier"),function()
		if part.LocalTransparencyModifier~=1 then part.LocalTransparencyModifier=1 end
	end))
	for _,object in part:GetDescendants() do
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then
			table.insert(entry.restore,{object,"Enabled",object.Enabled})
			object.Enabled=false
			continue
		end
		if object:IsA("Decal") or object:IsA("Texture") then object.LocalTransparencyModifier=1 end
	end
end

function WeaponSkins.mountFrame(state,kind)
	local character=state.context.player.Character
	local reference=character and character:FindFirstChild("DisplayRef"..kind)
	local display=reference and reference.Value
	local rigid=display and display:FindFirstChildWhichIsA("RigidConstraint")
	return rigid and rigid.Attachment1 and rigid.Attachment1.CFrame or nil
end

function WeaponSkins.applyDetails(state,entry,tool)
	local skin=state.DB[entry.name]
	if skin and skin.img and skin.img~="" then
		entry.oldTexture,entry.newTexture=tool.TextureId,skin.img
		tool.TextureId=skin.img
		WeaponSkins.updateBackpack(state,entry.oldTexture,entry.newTexture,tool.Name)
		state.context.environment.task.delay(0.5,function()
			if state.tools[tool]==entry then WeaponSkins.updateBackpack(state,entry.oldTexture,entry.newTexture,tool.Name) end
		end)
	end
	local item=state.weapons and state.weapons[entry.name]
	if not item then return end
	for _,property in {"ItemName","Image","Rarity"} do
		local value=tool:GetAttribute(property)
		if value==nil or item[property]==nil then continue end
		table.insert(entry.restore,{tool,property,value,true})
		pcall(tool.SetAttribute,tool,property,item[property])
	end
end

function WeaponSkins.animator(state)
	local character=state.context.player.Character
	local humanoid=character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid:FindFirstChildOfClass("Animator")
end

function WeaponSkins.stopOriginalHold(state,entry,tool,skin)
	local hold=tool:FindFirstChild("CustomHold")
	if not hold or not hold:IsA("Animation") or hold.AnimationId==skin.hold then return end
	local originalId=hold.AnimationId
	local function stop()
		local animator=WeaponSkins.animator(state)
		if not animator then return end
		for _,track in animator:GetPlayingAnimationTracks() do
			if track.Animation and track.Animation.AnimationId==originalId then track:Stop(0) end
		end
	end
	local environment=state.context.environment
	table.insert(entry.connections,state.context.connect(tool.Equipped,function()
		environment.task.delay(0.05,stop)
		environment.task.delay(0.3,stop)
	end))
	if tool.Parent==state.context.player.Character then stop() end
end

function WeaponSkins.playHold(state,entry,tool,animationId)
	local animation=state.context.environment.Instance.new("Animation")
	animation.AnimationId=animationId
	local function play()
		local animator=WeaponSkins.animator(state)
		if not animator then return end
		if not entry.track then
			local ok,track=pcall(animator.LoadAnimation,animator,animation)
			if ok then entry.track=track end
		end
		if entry.track then entry.track:Play() end
	end
	table.insert(entry.connections,state.context.connect(tool.Equipped,play))
	table.insert(entry.connections,state.context.connect(tool.Unequipped,function() if entry.track then entry.track:Stop() end end))
	if tool.Parent==state.context.player.Character then play() end
end

function WeaponSkins.applyHold(state,entry,tool,skin)
	WeaponSkins.stopOriginalHold(state,entry,tool,skin)
	if skin.hold then WeaponSkins.playHold(state,entry,tool,skin.hold) end
end

function WeaponSkins.watchTool(state,entry,tool)
	table.insert(entry.connections,state.context.connect(tool.AncestryChanged,function()
		if not tool.Parent then WeaponSkins.clearTool(state,tool) end
	end))
end

function WeaponSkins.applyTool(state,tool)
	local kind=WeaponSkins.toolType(state,tool)
	if not kind then return end
	local equipped=state.profile.Weapons.Equipped[kind]
	local existing=state.tools[tool]
	if existing and existing.name==equipped then
		if not existing.visual or existing.visual.Parent and existing.visual:IsDescendantOf(tool) then return end
	end
	WeaponSkins.clearTool(state,tool)
	local skin=equipped and state.DB[equipped]
	local real=tool:GetAttribute("ItemID") or state.realName[kind]
	if not state.enabled or not skin or equipped==real then return end

	local context,environment=state.context,state.context.environment
	local handle=tool:FindFirstChild("Handle") or tool:WaitForChild("Handle",5)
	if not handle or not tool.Parent or not state.enabled then return end
	if state.profile.Weapons.Equipped[kind]~=equipped then return end
	local entry={name=equipped,handle=handle,connections={},restore={}}
	state.tools[tool]=entry
	local visual=skin.cx and CustomSkin.build(state.skin,skin)
	if state.tools[tool]~=entry then if visual then visual:Destroy() end; return end
	if not visual then
		WeaponSkins.applyDetails(state,entry,tool); WeaponSkins.applyHold(state,entry,tool,skin)
		WeaponSkins.watchTool(state,entry,tool)
		return
	end

	WeaponSkins.copyEffects(state,handle,visual,state.realName[kind])
	visual.Name="VH"
	local offset=environment.CFrame.identity
	if skin.g then offset=tool.Grip*SkinModel.frame(environment,skin.g):Inverse() end
	if not skin.g then
		local mount=WeaponSkins.mountFrame(state,kind) or environment.CFrame.identity
		offset=mount*(skin.a1 and SkinModel.frame(environment,skin.a1) or environment.CFrame.identity):Inverse()
	end
	local weld=environment.Instance.new("Weld")
	weld.Name,weld.Part0,weld.Part1,weld.C0,weld.Parent="SkinGrip",handle,visual,offset,visual
	visual.CFrame,visual.Parent,entry.visual=handle.CFrame*offset,handle,visual

	local appearance,effects={}, {}
	local function capture(object)
		if object:IsA("BasePart") or object:IsA("Decal") or object:IsA("Texture") then
			appearance[object]=object.Transparency
			object:SetAttribute("SkinBase",object.Transparency)
			return
		end
		if (object:IsA("ParticleEmitter") or object:IsA("Fire") or object:IsA("Smoke") or object:IsA("Sparkles")
			or object:IsA("Light") or object:IsA("Trail") or object:IsA("Highlight")) and not object:IsA("Beam") then
			effects[object]=object.Enabled
			object:SetAttribute("SkinOn",object.Enabled)
		end
	end
	capture(visual)
	for _,object in visual:GetDescendants() do capture(object) end
	if skin.cx then pcall(CustomSkin.animate,state,tool,handle,visual,entry,skin) end
	local function updateVisibility()
		local hidden=handle.Transparency>=0.99
		for object,transparency in appearance do if object.Parent then object.Transparency=hidden and 1 or transparency end end
		for object,enabled in effects do if object.Parent then object.Enabled=enabled and not hidden end end
	end
	updateVisibility()
	table.insert(entry.connections,context.connect(handle:GetPropertyChangedSignal("Transparency"),updateVisibility))
	WeaponSkins.hide(state,entry,handle,true)
	for _,object in handle:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		WeaponSkins.hide(state,entry,object,object:IsA("BasePart"))
		if object:IsA("BasePart") and object.Name=="VH" and object.Parent==handle then
			table.insert(entry.restore,{object,"Name",object.Name})
			object.Name="VHOff"
		end
	end
	for _,child in tool:GetChildren() do
		if child.Name=="Dual" then WeaponSkins.attachDual(state,entry,child) end
	end
	table.insert(entry.connections,context.connect(tool.ChildAdded,function(child)
		if child.Name=="Dual" then environment.task.defer(function() if state.tools[tool]==entry then WeaponSkins.attachDual(state,entry,child) end end) end
	end))
	for _,child in context.workspace:GetChildren() do WeaponSkins.hideLinked(state,entry,child) end
	table.insert(entry.connections,context.connect(context.workspace.ChildAdded,function(child)
		if child.Name~="Handle" then return end
		environment.task.defer(function() if state.tools[tool]==entry then WeaponSkins.hideLinked(state,entry,child) end end)
	end))
	WeaponSkins.applyDetails(state,entry,tool); WeaponSkins.applyHold(state,entry,tool,skin)
	WeaponSkins.watchTool(state,entry,tool)
end

function WeaponSkins.hideDisplay(entry,object)
	if object:IsA("BasePart") or object:IsA("Decal") then
		table.insert(entry.restore,{object,"Transparency",object.Transparency})
		object.Transparency=1
	end
	if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then
		table.insert(entry.restore,{object,"Enabled",object.Enabled})
		object.Enabled=false
	end
	if object:IsA("BasePart") then
		table.insert(entry.restore,{object,"LocalTransparencyModifier",object.LocalTransparencyModifier})
		object.LocalTransparencyModifier=1
	end
end

function WeaponSkins.enforceHidden(entry)
	for _,saved in entry.restore do
		local object,property=saved[1],saved[2]
		if not object.Parent then continue end
		if property=="Enabled" then object.Enabled=false; continue end
		if property=="Transparency" or property=="LocalTransparencyModifier" then object[property]=1 end
	end
end

function WeaponSkins.firstPerson(state)
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	local head=character and character:FindFirstChild("Head")
	local camera=context.workspace.CurrentCamera
	if context.player.CameraMode==environment.Enum.CameraMode.LockFirstPerson then return 1 end
	if camera and head and (camera.CFrame.Position-head.Position).Magnitude<1.4 then return 1 end
	return 0
end

function WeaponSkins.renderDisplays(state)
	local transparency=WeaponSkins.firstPerson(state)
	for _,entry in state.displays do
		if entry.ltm~=transparency then
			entry.ltm=transparency
			for _,part in entry.parts do if part.Parent then part.LocalTransparencyModifier=transparency end end
			if entry.visual and entry.visual.Parent then
				for _,object in entry.visual:GetDescendants() do
					if not CustomSkin.isAny(object,{"Beam","Trail","ParticleEmitter","Light","Fire","Smoke","Sparkles"}) then continue end
					local original=object:GetAttribute("SkinFpOff")
					if transparency>=1 then
						if original==nil then object:SetAttribute("SkinFpOff",object.Enabled) end
						object.Enabled=false
						continue
					end
					if original~=nil then object.Enabled=original; object:SetAttribute("SkinFpOff",nil) end
				end
			end
		end
		WeaponSkins.enforceHidden(entry)
	end
end

function WeaponSkins.waitMount(state,kind,display,token)
	local task=state.context.environment.task
	for _=1,60 do
		if not display.Parent or state.displayTokens[kind]~=token or not state.enabled then return nil end
		local rigid=display:FindFirstChildWhichIsA("RigidConstraint")
		if rigid and rigid.Attachment0 and rigid.Attachment1 then return rigid end
		task.wait(0.1)
	end
	return nil
end

function WeaponSkins.claimDisplay(state,kind,display)
	local parent=display.Parent or state.context.workspace
	local newer=false
	for _,object in parent:GetChildren() do
		if object.Name~="CustomSkin"..kind or object:GetAttribute("SkinOwner")==state.owner then continue end
		if (object:GetAttribute("SkinBirth") or 0)>state.birth then
			newer=true
			continue
		end
		pcall(function() object:Destroy() end)
	end
	return not newer
end

function WeaponSkins.applyDisplay(state,kind)
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	local reference=character and character:FindFirstChild("DisplayRef"..kind)
	local display=reference and reference.Value
	local equipped=state.profile.Weapons.Equipped[kind]
	local existing=state.displays[kind]
	if existing and existing.name==equipped and existing.display==display and existing.visual and existing.visual.Parent then return end
	WeaponSkins.clearDisplay(state,kind)
	local token=state.displayTokens[kind]
	local skin=state.DB[equipped]
	if not state.enabled or not skin or not display or not display.Parent then return end
	if equipped==state.realName[kind] and not (kind=="Knife" and state.knifeBelt) then return end
	local rigid=WeaponSkins.waitMount(state,kind,display,token)
	if not rigid or not WeaponSkins.claimDisplay(state,kind,display) then return end

	local visual=skin.cx and CustomSkin.build(state.skin,skin)
	if not visual then return end
	if token~=state.displayTokens[kind] or not state.enabled or not display.Parent or context.player.Character~=character
		or state.profile.Weapons.Equipped[kind]~=equipped then visual:Destroy(); return end
	WeaponSkins.copyEffects(state,display,visual,state.realName[kind])
	visual.Name="CustomSkin"..kind
	visual:SetAttribute("SkinOwner",state.owner)
	visual:SetAttribute("SkinBirth",state.birth)
	local attachment=skin.a1 and SkinModel.frame(environment,skin.a1) or environment.CFrame.identity
	local offset,mount,anchor=rigid.Attachment1.CFrame*attachment:Inverse(),display,nil
	local torso=kind=="Knife" and state.knifeBelt and character:FindFirstChild("LowerTorso")
	local belt=torso and torso:FindFirstChild("KnifeBelt")
	if belt and belt:IsA("Attachment") then
		offset,mount,anchor=belt.CFrame*attachment:Inverse(),torso,belt.Name
	end
	visual.CFrame=mount.CFrame*offset
	local weld=environment.Instance.new("Weld")
	weld.Name,weld.Part0,weld.Part1,weld.C0="SkinMount",mount,visual,offset
	if anchor then weld:SetAttribute("SkinAnchor",anchor) end
	weld.Parent,visual.Parent=visual,display.Parent or context.workspace
	local parts={visual}
	for _,object in visual:GetDescendants() do if object:IsA("BasePart") or object:IsA("Decal") then table.insert(parts,object) end end
	local entry={name=equipped,display=display,visual=visual,mount=mount,parts=parts,ltm=-1,connections={},restore={}}
	state.displays[kind]=entry
	WeaponSkins.hideDisplay(entry,display)
	for _,object in display:GetDescendants() do WeaponSkins.hideDisplay(entry,object) end
	table.insert(entry.connections,context.connect(display.DescendantAdded,function(object)
		environment.task.defer(function() if state.displays[kind]==entry then pcall(WeaponSkins.hideDisplay,entry,object) end end)
	end))
	table.insert(entry.connections,context.connect(display.AncestryChanged,function()
		if not display.Parent then environment.task.defer(function() pcall(WeaponSkins.applyDisplay,state,kind) end) end
	end))
end

function WeaponSkins.refreshTools(state)
	local player=state.context.player
	for _,container in {player:FindFirstChildOfClass("Backpack"),player.Character} do
		if not container then continue end
		for _,tool in container:GetChildren() do
			if WeaponSkins.toolType(state,tool) then state.context.environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,tool) end) end
		end
	end
end

function WeaponSkins.repairDisplays(state)
	if not state.enabled or not state.ready then return end
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	for _,kind in {"Knife","Gun"} do
		local equipped=state.profile.Weapons.Equipped[kind]
		local reference=character and character:FindFirstChild("DisplayRef"..kind)
		local display=reference and reference.Value
		local wanted=equipped and state.DB[equipped] and (equipped~=state.realName[kind] or kind=="Knife" and state.knifeBelt)
		if not wanted or not display or not display.Parent then continue end
		if not WeaponSkins.claimDisplay(state,kind,display) then WeaponSkins.clearDisplay(state,kind); continue end
		if state.repairing[kind] then continue end
		local entry=state.displays[kind]
		local visual=entry and entry.visual
		local weld=visual and visual:FindFirstChild("SkinMount")
		local valid=entry and entry.name==equipped and entry.display==display and visual and visual.Parent and weld
			and (weld.Part0==display or entry.mount and weld.Part0==entry.mount and entry.mount.Parent)
			and weld.Part1==visual and weld.Enabled and (visual.Position-display.Position).Magnitude<8
		if valid then continue end
		state.repairing[kind]=true
		environment.task.spawn(function()
			pcall(WeaponSkins.clearDisplay,state,kind)
			pcall(WeaponSkins.applyDisplay,state,kind)
			state.repairing[kind]=nil
		end)
	end
	for tool,entry in state.tools do
		if not tool.Parent or entry.visual and (not entry.visual.Parent or not entry.visual:IsDescendantOf(tool)) then
			WeaponSkins.clearTool(state,tool)
		end
	end
	WeaponSkins.refreshTools(state)
end

function WeaponSkins.refresh(state)
	if not state.ready then return end
	for _,kind in {"Knife","Gun"} do
		state.context.environment.task.spawn(function() pcall(WeaponSkins.applyDisplay,state,kind) end)
	end
	WeaponSkins.refreshTools(state)
end

function WeaponSkins.spawn(state,key,amount)
	local owned=state.profile.Weapons.Owned
	amount=amount or 1
	owned[key]=(owned[key] or 0)+amount
	local globals=state.context.environment.getgenv()
	globals.__skinSpawned=type(globals.__skinSpawned)=="table" and globals.__skinSpawned or {}
	globals.__skinSpawned[key]=(globals.__skinSpawned[key] or 0)+amount
	pcall(function() state.inventoryChanged:Fire("Weapons",key,owned[key]) end)
end

function WeaponSkins.equip(state,key)
	if not state.ready then return end
	local item=state.weapons[key]
	if not item or item.ItemType~="Knife" and item.ItemType~="Gun" then return end
	local owned=state.profile.Weapons.Owned
	if not owned[key] or owned[key]<1 then WeaponSkins.spawn(state,key,1) end
	state.profile.Weapons.Equipped[item.ItemType]=key
	pcall(function() state.equipService.EquippedChanged:Fire(item.ItemType,key) end)
	WeaponSkins.refresh(state)
end

function WeaponSkins.resetSlot(state,kind)
	local original=state.realName[kind]
	if not original or not state.ready then return end
	state.profile.Weapons.Equipped[kind]=original
	pcall(function() state.equipService.EquippedChanged:Fire(kind,original) end)
	WeaponSkins.refresh(state)
end

function WeaponSkins.setEnabled(state,enabled)
	state.enabled=not not enabled
	if not state.enabled then
		for kind in state.displays do WeaponSkins.clearDisplay(state,kind) end
		for tool in state.tools do WeaponSkins.clearTool(state,tool) end
		return
	end
	WeaponSkins.refresh(state)
end

function WeaponSkins.watchCharacter(state,character)
	if not character then return end
	local context,environment=state.context,state.context.environment
	context.connect(character.ChildAdded,function(child)
		if WeaponSkins.toolType(state,child) then environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,child) end) end
		if child:IsA("ObjectValue") and child.Name:find("^DisplayRef") then
			environment.task.spawn(function() WeaponSkins.readRealInventory(state) end)
			local kind=child.Name:sub(11)
			environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end)
			context.connect(child.Changed,function() environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end) end)
		end
	end)
	for _,kind in {"Knife","Gun"} do
		local reference=character:FindFirstChild("DisplayRef"..kind)
		if reference then
			context.connect(reference.Changed,function() environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end) end)
		end
	end
	WeaponSkins.refresh(state)
end

-- Thrown knives: the flying knife and the one stuck in the wall get the skin too.
local ThrownSkins={}

function ThrownSkins.signature(part)
	if part:IsA("MeshPart") then return part.MeshId.."|"..part.TextureID end
	local mesh=part:FindFirstChildWhichIsA("SpecialMesh")
	return mesh and mesh.MeshId.."|"..mesh.TextureId or ""
end

function ThrownSkins.cloneVisual(state,part,source)
	local visual=source:Clone()
	local weld=visual:FindFirstChild("SkinGrip")
	local offset=weld and weld.C0 or state.context.environment.CFrame.identity
	if weld then weld.Part0,weld.Part1=part,visual end
	WeaponSkins.restoreVisual(visual)
	local objects=visual:GetDescendants()
	table.insert(objects,visual)
	for _,object in objects do
		if object:IsA("BasePart") or object:IsA("Decal") then pcall(function() object.LocalTransparencyModifier=0 end) end
	end
	visual.CFrame,visual.Parent=part.CFrame*offset,part
	return visual
end

function ThrownSkins.hide(part,visual)
	part.LocalTransparencyModifier=1
	part:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
		if part.LocalTransparencyModifier~=1 then part.LocalTransparencyModifier=1 end
	end)
	for _,object in part:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then object.Enabled=false; continue end
		if object:IsA("Decal") or object:IsA("Texture") then object.LocalTransparencyModifier=1 end
	end
end

function ThrownSkins.capture(state,projectile)
	local context,environment=state.context,state.context.environment
	local link=projectile:WaitForChild("HandleLink",3)
	local handle=link and link.Value
	if not handle or state.alive==false then return end

	local character=context.player.Character
	local backpack=context.player:FindFirstChildOfClass("Backpack")
	if character and handle:IsDescendantOf(character) or backpack and handle:IsDescendantOf(backpack) then
		state.lastThrow=environment.os.clock()
	end
	local entry
	for _,tool in state.tools do if tool.handle==handle then entry=tool end end
	if not entry or not entry.visual then return end

	local blade=projectile:FindFirstChild("BladePosition")
	local directionValue=projectile:FindFirstChild("ThrowDirection")
	local direction=directionValue and directionValue:IsA("Vector3Value") and directionValue.Value or nil
	local attribute=projectile:GetAttribute("Direction")
	if environment.typeof(attribute)=="Vector3" and attribute.Magnitude>0 then direction=attribute end
	table.insert(state.throws,{time=environment.os.clock(),origin=blade and blade:IsA("BasePart") and blade.Position or handle.Position,
		direction=direction and direction.Magnitude>0 and direction.Unit or nil,signature=ThrownSkins.signature(handle),template=entry.visual:Clone()})

	local knife=projectile:WaitForChild("KnifeVisual",3)
	if not knife or state.alive==false then return end
	local visual=knife:FindFirstChild("VH") or ThrownSkins.cloneVisual(state,knife,entry.visual)
	WeaponSkins.restoreVisual(visual)
	knife.Transparency=1
	pcall(function() knife.LocalTransparencyModifier=1 end)
	for _,object in knife:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		if object:IsA("Decal") or object:IsA("Texture") then pcall(function() object.LocalTransparencyModifier=1 end) end
	end
end

function ThrownSkins.match(state,part)
	local now=state.context.environment.os.clock()
	local signature=ThrownSkins.signature(part)
	local best,bestThrow
	for index=#state.throws,1,-1 do
		local throw=state.throws[index]
		if now-throw.time>6 then
			throw.template:Destroy()
			table.remove(state.throws,index)
			continue
		end
		if throw.signature~=signature then continue end
		local displacement=part.Position-throw.origin
		local distance=displacement.Magnitude*0.05
		if throw.direction then
			local along=displacement:Dot(throw.direction)
			distance=along>-3 and (displacement-throw.direction*along).Magnitude or math.huge
		end
		if distance<5 and (not best or distance<best) then best,bestThrow=distance,throw end
	end
	if not bestThrow then return false end
	table.remove(state.throws,table.find(state.throws,bestThrow))
	local template=bestThrow.template
	local visual=ThrownSkins.cloneVisual(state,part,template)
	template:Destroy()
	ThrownSkins.hide(part,visual)
	return true
end

function ThrownSkins.applyStuck(state,part)
	if part:FindFirstChild("VH") or ThrownSkins.match(state,part) then return true end
	if state.context.environment.os.clock()-state.lastThrow>=4 then return false end
	for tool,entry in state.tools do
		if WeaponSkins.toolType(state,tool)~="Knife" or not entry.visual or not entry.visual.Parent or not entry.handle then continue end
		if ThrownSkins.signature(part)~=ThrownSkins.signature(entry.handle) then continue end
		ThrownSkins.hide(part,ThrownSkins.cloneVisual(state,part,entry.visual))
		return true
	end
	return false
end

function ThrownSkins.install(state)
	local context,environment=state.context,state.context.environment
	state.throws,state.pendingThrows,state.lastThrow={}, {},0
	context.connect(context.collection:GetInstanceAddedSignal("ThrowingKnife"),function(projectile)
		environment.task.spawn(function() pcall(ThrownSkins.capture,state,projectile) end)
	end)
	context.connect(context.workspace.ChildAdded,function(part)
		if state.enabled and part.Name=="StuckKnife" and part:IsA("BasePart") then
			table.insert(state.pendingThrows,{part=part,time=environment.os.clock()})
		end
	end)
	environment.task.spawn(function()
		while state.alive and context.isAlive() do
			local now=environment.os.clock()
			for index=#state.pendingThrows,1,-1 do
				local pending=state.pendingThrows[index]
				if not pending.part.Parent or now-pending.time>3 then table.remove(state.pendingThrows,index); continue end
				local ok,applied=pcall(ThrownSkins.applyStuck,state,pending.part)
				if ok and applied then table.remove(state.pendingThrows,index) end
			end
			environment.task.wait(0.05)
		end
		for _,throw in state.throws do pcall(function() throw.template:Destroy() end) end
	end)
end

-- The real inventory is what the server says you own. Made-up items are hidden from the game's own inventory and trade lists while they are built.
function WeaponSkins.updateRealInventory(state,full)
	if type(full)~="table" or type(full.Weapons)~="table" or type(full.Weapons.Equipped)~="table" then return end
	state.realName.Knife,state.realName.Gun=full.Weapons.Equipped.Knife,full.Weapons.Equipped.Gun
	local owned={}
	for key,value in type(full.Weapons.Owned)=="table" and full.Weapons.Owned or {} do
		if type(key)=="string" then owned[key]=true; continue end
		if type(value)=="string" then owned[value]=true end
	end
	for _,unique in type(full.Uniques)=="table" and full.Uniques or {} do
		if type(unique)=="table" and unique.BaseItem then owned[unique.BaseItem]=true end
	end
	state.realOwned=owned
end

function WeaponSkins.readRealInventory(state)
	local ok,full=pcall(state.fullInventory.InvokeServer,state.fullInventory,state.context.player)
	if not ok or not state.alive or not state.context.isAlive() then return end
	WeaponSkins.updateRealInventory(state,full)
end

function WeaponSkins.withRealOwned(state,callback,...)
	local globals=state.context.environment.getgenv()
	local spawned=globals.__skinSpawned
	local owned=state.profile.Weapons and state.profile.Weapons.Owned
	local saved={}
	if type(owned)=="table" and type(spawned)=="table" then
		for key,amount in spawned do
			local current=owned[key]
			if type(current)~="number" then continue end
			saved[key]=current
			local real=current-amount
			owned[key]=real>0 and real or nil
		end
	end
	local result=table.pack(pcall(callback,...))
	if type(owned)=="table" then for key,amount in saved do owned[key]=amount end end
	if not result[1] then error(result[2],0) end
	return table.unpack(result,2,result.n)
end

function WeaponSkins.scrubTrade(state)
	local inventory=state.tradeModule and state.tradeModule.TradeInventory
	local groups=type(inventory)=="table" and type(inventory.Data)=="table" and inventory.Data.Weapons
	if type(groups)~="table" then return end
	local spawned=state.context.environment.getgenv().__skinSpawned or {}
	local owned=state.profile.Weapons and state.profile.Weapons.Owned or {}
	for _,group in groups do
		if type(group)~="table" then continue end
		for key,item in group do
			if not spawned[key] then continue end
			local amount=type(owned[key])=="number" and owned[key]-spawned[key] or nil
			if not amount or amount<=0 then
				if type(item)=="table" and item.Frame then pcall(function() item.Frame:Destroy() end) end
				group[key]=nil
				continue
			end
			if type(item)=="table" then item.Amount=amount end
		end
	end
end

function WeaponSkins.installInventory(state)
	local environment=state.context.environment
	local modules=state.context.storage:WaitForChild("Modules")
	local inventoryModule=modules:WaitForChild("InventoryModule",10)
	if not inventoryModule then return end
	local inventoryOk,inventory=pcall(environment.require,inventoryModule)
	if not state.alive or not inventoryOk or type(inventory)~="table" then return end
	local tradeModule=modules:FindFirstChild("TradeModule")
	if tradeModule then
		local ok,trade=pcall(environment.require,tradeModule)
		if ok and type(trade)=="table" then state.tradeModule=trade end
	end
	local globals=environment.getgenv()
	local originals=globals.__skinInvOrig
	if type(originals)~="table" or originals.mod~=inventory then
		originals={mod=inventory,gi=inventory.GenerateInventory,ui=inventory.UpdateInventory}
		globals.__skinInvOrig=originals
	end
	local wrappers={}
	if type(originals.gi)=="function" then
		wrappers.GenerateInventory=function(...)
			if state.alive then return WeaponSkins.withRealOwned(state,originals.gi,...) end
			return originals.gi(...)
		end
		inventory.GenerateInventory=wrappers.GenerateInventory
	end
	if type(originals.ui)=="function" then
		wrappers.UpdateInventory=function(owner,target,...)
			local trade=state.tradeModule and state.tradeModule.TradeInventory
			if state.alive and target~=nil and (target==trade or target==inventory.MyInventory) then
				return WeaponSkins.withRealOwned(state,originals.ui,owner,target,...)
			end
			return originals.ui(owner,target,...)
		end
		inventory.UpdateInventory=wrappers.UpdateInventory
	end
	state.stopInventory=function()
		if inventory.GenerateInventory==wrappers.GenerateInventory then inventory.GenerateInventory=originals.gi end
		if inventory.UpdateInventory==wrappers.UpdateInventory then inventory.UpdateInventory=originals.ui end
	end
	pcall(WeaponSkins.scrubTrade,state)
end

function WeaponSkins.load(state)
	local context,environment=state.context,state.context.environment
	local database={}
	local storage=context.storage
	local sync=environment.require(storage:WaitForChild("Database"):WaitForChild("Sync"))
	local profile=environment.require(storage:WaitForChild("Modules"):WaitForChild("ProfileData"))
	local equip=environment.require(storage:WaitForChild("ClientServices"):WaitForChild("EquipService"))
	local remotes=storage:WaitForChild("Remotes")
	local inventory=remotes:WaitForChild("Inventory"):WaitForChild("InventoryDataChanged")
	local fullInventory=remotes:WaitForChild("Extras"):WaitForChild("GetFullInventory")
	if not state.alive or not context.isAlive() then return end

	state.addedKeys=CustomSkin.register(state,database,sync)
	state.sync=sync
	state.DB,state.weapons,state.profile,state.equipService,state.inventoryChanged=database,sync.Weapons,profile,equip,inventory
	state.fullInventory=fullInventory
	WeaponSkins.readRealInventory(state)
	if not state.alive or not context.isAlive() then return end
	state.ready=true
	environment.task.spawn(function() pcall(WeaponSkins.installInventory,state) end)
	ThrownSkins.install(state)
	pcall(function()
		context.connect(equip.EquippedChanged.Event,function(kind)
			if kind~="Knife" and kind~="Gun" then return end
			environment.task.defer(function() WeaponSkins.refresh(state) end)
		end)
	end)
	local backpack=context.player:FindFirstChildOfClass("Backpack") or context.player:WaitForChild("Backpack",10)
	if backpack then context.connect(backpack.ChildAdded,function(tool)
		if WeaponSkins.toolType(state,tool) then environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,tool) end) end
	end) end
	context.connect(context.player.CharacterAdded,function(character)
		environment.task.wait(0.5)
		WeaponSkins.watchCharacter(state,character)
	end)
	if context.player.Character then WeaponSkins.watchCharacter(state,context.player.Character) end
	WeaponSkins.refresh(state)
	environment.task.spawn(function()
		while state.alive and context.isAlive() do
			environment.task.wait(1)
			if state.alive and context.isAlive() then pcall(WeaponSkins.repairDisplays,state) end
		end
	end)
end

function WeaponSkins.install(context)
	local environment,globals=context.environment,context.environment.getgenv()
	local previous=globals.__skinChangerWeapons
	if previous and previous.destroy then pcall(previous.destroy); globals.__skinChangerWeapons=nil end
	local connections,originalConnect={},context.connect
	context=table.clone(context)
	context.connect=function(signal,callback)
		local connection=originalConnect(signal,callback)
		table.insert(connections,connection)
		return connection
	end
	local state={context=context,DB={},realName={},displays={},displayTokens={},tools={},conns=connections,repairing={},
		enabled=true,alive=true,ready=false,knifeBelt=false}
	state.owner=context.http:GenerateGUID(false)
	state.birth=context.workspace:GetServerTimeNow()
	context.connect(context.runService.RenderStepped,function()
		if next(state.displays) then pcall(WeaponSkins.renderDisplays,state) end
	end)
	state.equip=function(key) WeaponSkins.equip(state,key) end
	state.resetSlot=function(kind) WeaponSkins.resetSlot(state,kind) end
	state.setKnifeBelt=function(value)
		state.knifeBelt=not not value
		WeaponSkins.clearDisplay(state,"Knife")
		if state.ready then environment.task.spawn(function() pcall(WeaponSkins.applyDisplay,state,"Knife") end) end
	end
	state.equipped=function(kind) return state.ready and state.profile.Weapons.Equipped[kind] or nil end
	state.destroy=function()
		state.alive=false
		for _,connection in state.conns do pcall(function() connection:Disconnect() end) end
		WeaponSkins.setEnabled(state,false)
		if state.stopInventory then pcall(state.stopInventory) end
		if state.sync and state.addedKeys then for _,key in state.addedKeys do state.sync.Weapons[key]=nil end end
		if state.skin then
			for _,template in state.skin.templates do if template then pcall(function() template:Destroy() end) end end
		end
	end
	globals.__skinChangerWeapons=state
	environment.task.spawn(function()
		local ok,raised=pcall(WeaponSkins.load,state)
		if not ok then state.lastError=tostring(raised) end
	end)
	return state
end

-- The hub side: three menu choices (on/off, knife, gun) and a belt switch drive the state above.
function SkinChanger.new(h)
	local self={}
	local environment={
		getgenv=getgenv,task=task,os=os,game=game,Instance=Instance,Vector3=Vector3,Vector2=Vector2,Color3=Color3,CFrame=CFrame,UDim2=UDim2,
		Enum=Enum,NumberRange=NumberRange,NumberSequence=NumberSequence,NumberSequenceKeypoint=NumberSequenceKeypoint,ColorSequence=ColorSequence,
		ColorSequenceKeypoint=ColorSequenceKeypoint,typeof=typeof,require=require,
	}
	local SLOTS={Knife='SkinKnife',Gun='SkinGun'}
	local function skinKey(kind,label)
		for _,spec in ipairs(CUSTOM_SKINS)do if spec.t==kind and spec.nm==label then return spec.key end end
	end
	local function use(kind,label)
		local state=self.state;if not state or not state.ready then return end
		local key=skinKey(kind,label)
		if key then if state.equipped(kind)~=key then state.equip(key)end
		elseif state.equipped(kind)~=state.realName[kind] then state.resetSlot(kind)end
	end
	local function start()
		if self.state then return end
		local state=WeaponSkins.install({
			environment=environment,connect=function(signal,callback)return signal:Connect(callback)end,
			player=h.me,players=h.Players,workspace=h.world,runService=h.RunService,collection=game:GetService('CollectionService'),
			http=h.HttpService,insertService=game:GetService('InsertService'),storage=h.ReplicatedStorage,isAlive=function()return not h.dead end,
		})
		self.state=state
		task.spawn(function()
			for _=1,300 do if state.ready or self.state~=state or h.dead then break end;task.wait(.1)end
			if self.state~=state then return end
			if not state.ready then h:fail('Skins',state.lastError or'the game modules did not load');return end
			state.setKnifeBelt(h.values.SkinBelt)
			for kind,setting in pairs(SLOTS)do use(kind,h.values[setting])end
		end)
	end
	local function stop()
		local state=self.state;if not state then return end
		self.state=nil
		if state.ready then state.resetSlot('Knife');state.resetSlot('Gun')end
		state.destroy()
	end
	h.setters.SkinChanger=function(on)if on then start()else stop()end;return true end
	h.setters.SkinKnife=function(label)use('Knife',label);return true end
	h.setters.SkinGun=function(label)use('Gun',label);return true end
	h.setters.SkinBelt=function(on)if self.state and self.state.ready then self.state.setKnifeBelt(on)end;return true end
	function self.reset()h:set('SkinKnife','Real');h:set('SkinGun','Real')end
	h.cleanups[#h.cleanups+1]=stop
	return self
end

return SkinChanger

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
 local self={h=h,pool={},objectAt=0,frames=0,rays=0}
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local CoreGui=game:GetService('CoreGui')
 local function place(instance,fallback)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=fallback or h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 -- Everything on screen for a player is a Drawing object in the same style as the menu: black outlined boxes, a health bar on the left,
 -- Plex text with a black outline, thin skeleton lines and filled arrows. Objects are created once per player and reused.
 local DrawingLib=type(getgenv)=='function'and getgenv().Drawing or nil
 local drawn={}
 local function drawing(kind,props)
  if not DrawingLib or not DrawingLib.new then return nil end
  local ok,object=pcall(DrawingLib.new,kind);if not ok or not object then return nil end
  for key,value in pairs(props)do pcall(function()object[key]=value end)end
  drawn[#drawn+1]=object;return object
 end
 local BLACK,WHITE,RED,GREEN=Color3.new(0,0,0),Color3.new(1,1,1),Color3.fromRGB(255,0,0),Color3.fromRGB(0,255,0)
 local function text(centered)return drawing('Text',{Size=13,Center=centered~=false,Outline=true,OutlineColor=BLACK,Font=2,Color=WHITE,Visible=false})end
 local function build(player,char)
  local row={character=char,links={},bones={},all={},on={},mark={},frame=0,visibleAt=0,partsAt=0,visible=true,cornerBack={},corner={}}
  local function mk(object)row.all[#row.all+1]=object;return object end
  row.fill=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  row.outer=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  row.box=mk(drawing('Square',{Filled=false,Thickness=1,Visible=false}))
  row.inner=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  for i=1,8 do
   row.cornerBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}));row.corner[i]=mk(drawing('Line',{Thickness=1,Visible=false}))
  end
  row.barBack=mk(drawing('Square',{Filled=true,Thickness=0,Color=BLACK,Visible=false}))
  row.bar=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  row.name,row.dist,row.tool,row.hp=mk(text()),mk(text()),mk(text()),mk(text());row.flag=mk(text(false))
  row.trace=mk(drawing('Line',{Thickness=1,Visible=false}))
  row.arrowBack=mk(drawing('Triangle',{Filled=false,Thickness=2,Color=BLACK,Visible=false}))
  row.arrow=mk(drawing('Triangle',{Filled=true,Thickness=1,Visible=false}))
  for _,pair in ipairs(char:FindFirstChild('UpperTorso')and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2])
   if a and b then row.links[#row.links+1]={a,b}end
  end
  -- Every dark backing line is made before any colored bone, so no backing can cover a neighbouring bone.
  row.boneBack={}
  for i=1,#row.links do row.boneBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}))end
  for i=1,#row.links do row.bones[i]=mk(drawing('Line',{Thickness=1,Visible=false}))end
  row.highlight=Instance.new('Highlight');row.highlight.Name='MM2HubHighlight';row.highlight.Adornee=char;row.highlight.Enabled=false;place(row.highlight,gui)
  self.pool[player]=row;return row
 end
 -- A frame marks what it uses; finish() hides the rest. Visible is only written when it changes.
 local function begin(row)row.frame+=1 end
 local function use(row,object)
  row.mark[object]=row.frame
  if not row.on[object]then row.on[object]=true;object.Visible=true end
  return object
 end
 local function finish(row)
  for _,object in ipairs(row.all)do if row.on[object]and row.mark[object]~=row.frame then row.on[object]=false;object.Visible=false end end
 end
 local function remove(player)
  local r=self.pool[player];if not r then return end
  r.highlight:Destroy()
  for _,object in ipairs(r.all)do pcall(function()object:Remove()end)end
  self.pool[player]=nil
 end
 scope:connect(h.Players.PlayerRemoving,remove)
 local function color(role)
  local v=h.values;return role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or role=='Hero'and v.HeroColor or role=='Innocent'and v.InnocentColor or v.UnknownColor
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true

 -- The box is built from the body parts themselves: each part's center is projected and padded by its own projected radius. At the same instant
 -- this stays within a few percent of projecting every part corner (measured at 1.7% in height, 8% narrow before the 5% pad), where a box measured in the root's space came out 7% to 22% too wide.
 local function bodyParts(char,root)
  local list={}
  for _,part in ipairs(char:GetChildren())do
   if part:IsA('BasePart')and part~=root then list[#list+1]={part=part,radius=math.max(part.Size.X,part.Size.Y,part.Size.Z)/2*1.05}end
  end
  return list
 end
 function self:draw(player,camera,now)
  if not DrawingLib then h:fail('ESP','This executor has no Drawing API');return end
  local v=h.values;local char,root,hum=h:avatar(player);local role,alive=h:role(player)
  local row=self.pool[player]
  if row and row.character~=char then remove(player);row=nil end
  local range=root and(root.Position-camera.CFrame.Position).Magnitude or math.huge
  if not char or not alive or not v.ESP or range>v.ESPRange or not v['Show'..tostring(role):gsub(' ','')]then
   if row then begin(row);finish(row);row.highlight.Enabled=false end;return
  end
  row=row or build(player,char);begin(row)
  local c=color(role)
  if v.Visibility and now>=row.visibleAt then
   row.visibleAt=now+.2;ray.FilterDescendantsInstances={h.me.Character}
   local target=char:FindFirstChild('Head')or root
   local hit=h.world:Raycast(camera.CFrame.Position,target.Position-camera.CFrame.Position,ray);self.rays+=1
   row.visible=not hit or hit.Instance:IsDescendantOf(char)
  elseif not v.Visibility then row.visible=true end
  if v.Visibility and not v.DimHidden and not row.visible then finish(row);row.highlight.Enabled=false;return end
  local dim=not row.visible and v.DimHidden
  if dim then c=c:Lerp(Color3.fromRGB(120,125,140),.4)end
  local opacity=dim and .45 or 1
  row.highlight.Enabled=v.Chams
  row.highlight.FillColor=c;row.highlight.OutlineColor=c
  row.highlight.FillTransparency=1-v.ChamAlpha/100
  row.highlight.OutlineTransparency=v.ChamOutline and .1 or 1
  row.highlight.DepthMode=v.ChamsThrough and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  local p,onscreen=camera:WorldToViewportPoint(root.Position)
  if not onscreen or p.Z<=0 then
   if v.Offscreen then
    local view=camera.ViewportSize;local middle=Vector2.new(view.X/2,view.Y/2);local delta=Vector2.new(p.X,p.Y)-middle;if p.Z<=0 then delta=-delta end
    if delta.Magnitude>.01 then
     local u=delta.Unit;local center=middle+u*math.max(40,math.min(view.X,view.Y)/2-50);local side=Vector2.new(-u.Y,u.X)
     local tip,left,right=center+u*13,center-u*7+side*10,center-u*7-side*10
     for _,object in ipairs({row.arrowBack,row.arrow})do
      use(row,object);object.PointA=tip;object.PointB=left;object.PointC=right;object.Transparency=opacity
     end
     row.arrow.Color=c
    end
   end
   finish(row);return
  end
  -- A bounding box around the visible body parts, tracked every frame so it follows crouching, jumping and tilting.
  if not row.parts or now>=row.partsAt then row.partsAt=now+1;row.parts=bodyParts(char,root)end
  local scale=camera.ViewportSize.Y/(2*math.tan(math.rad(camera.FieldOfView)/2))
  -- Screen Stretch widens the picture sideways (see Optimizer), so a body part's width grows with it while its height does not.
  local sideways=v.Stretch>0 and 1+v.Stretch/200 or 1
  local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
  for _,entry in ipairs(row.parts)do
   local part=entry.part
   if part.Parent then
    local projected=camera:WorldToViewportPoint(part.Position)
    if projected.Z>.1 then
     local radius=entry.radius*scale/projected.Z;local across=radius*sideways
     if projected.X-across<minX then minX=projected.X-across end;if projected.X+across>maxX then maxX=projected.X+across end
     if projected.Y-radius<minY then minY=projected.Y-radius end;if projected.Y+radius>maxY then maxY=projected.Y+radius end
    end
   end
  end
  if minX==math.huge then finish(row);return end
  local x,y=math.floor(minX),math.floor(minY);local w,hh=math.floor(maxX-minX),math.floor(maxY-minY)
  if hh<=0 or w<=0 then finish(row);return end
  local outline=v.Outline
  if v.BoxFill then
   local fill=use(row,row.fill);fill.Position=Vector2.new(x,y);fill.Size=Vector2.new(w,hh);fill.Color=c;fill.Transparency=v.FillAlpha/100*opacity
  end
  if v.Boxes and v.BoxStyle=='Full'then
   if outline then
    local outer,inner=use(row,row.outer),use(row,row.inner)
    outer.Position=Vector2.new(x-1,y-1);outer.Size=Vector2.new(w+2,hh+2);outer.Transparency=opacity
    inner.Position=Vector2.new(x+1,y+1);inner.Size=Vector2.new(w-2,hh-2);inner.Transparency=opacity
   end
   local box=use(row,row.box);box.Position=Vector2.new(x,y);box.Size=Vector2.new(w,hh);box.Color=c;box.Thickness=v.BoxThickness;box.Transparency=opacity
  elseif v.Boxes then
   local xx,yy=w*v.CornerLength/100,hh*v.CornerLength/100
   local segments={{x,y,x+xx,y},{x,y,x,y+yy},{x+w,y,x+w-xx,y},{x+w,y,x+w,y+yy},{x,y+hh,x+xx,y+hh},{x,y+hh,x,y+hh-yy},{x+w,y+hh,x+w-xx,y+hh},{x+w,y+hh,x+w,y+hh-yy}}
   for i,seg in ipairs(segments)do
    if outline then local back=use(row,row.cornerBack[i]);back.From=Vector2.new(seg[1],seg[2]);back.To=Vector2.new(seg[3],seg[4]);back.Thickness=v.BoxThickness+2;back.Transparency=opacity end
    local line=use(row,row.corner[i]);line.From=Vector2.new(seg[1],seg[2]);line.To=Vector2.new(seg[3],seg[4]);line.Color=c;line.Thickness=v.BoxThickness;line.Transparency=opacity
   end
  end
  local size=v.TextSize+2
  local function put(object,value,px,py,tint)
   use(row,object);object.Text=value;object.Size=size;object.Position=Vector2.new(px,py);object.Color=tint or WHITE;object.Outline=outline;object.Transparency=opacity
  end
  if v.Names then
   put(row.name,v.NameMode=='Username'and player.Name or v.NameMode=='Both'and(player.DisplayName..' (@'..player.Name..')')or player.DisplayName,x+w/2,y-size-3)
  end
  -- The role tag sits against the box's right edge, level with its top edge, so it reads as part of the box.
  if v.RoleText then put(row.flag,tostring(role),x+w+(outline and 3 or 2),y,c)end
  local below=y+hh+2
  if v.Distance then put(row.dist,math.floor(range)..'st',x+w/2,below);below+=size end
  if v.Weapons then local tool=char:FindFirstChildOfClass('Tool');put(row.tool,tool and tool.Name or'none',x+w/2,below)end
  if v.Health or v.HealthNumber then
   local ratio=math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1);local fillHeight=math.max(1,math.floor(hh*ratio));local top=y+hh-fillHeight
   if v.Health then
    if outline then local back=use(row,row.barBack);back.Position=Vector2.new(x-8,y-1);back.Size=Vector2.new(5,hh+2);back.Transparency=opacity end
    local bar=use(row,row.bar);bar.Position=Vector2.new(x-7,top);bar.Size=Vector2.new(3,fillHeight);bar.Color=RED:Lerp(GREEN,ratio);bar.Transparency=opacity
   end
   if v.HealthNumber then
    local object=use(row,row.hp);object.Text=tostring(math.ceil(hum.Health));object.Size=math.max(8,size-3);object.Position=Vector2.new(x-(v.Health and 18 or 10),top-6)
    object.Color=WHITE;object.Outline=outline;object.Transparency=opacity
   end
  end
  if v.Skeleton then
   for i,pair in ipairs(row.links)do if pair[1].Parent and pair[2].Parent then
    local a,va=camera:WorldToViewportPoint(pair[1].Position);local b,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then
     if outline then local back=use(row,row.boneBack[i]);back.From=Vector2.new(a.X,a.Y);back.To=Vector2.new(b.X,b.Y);back.Thickness=v.BoneWidth+2;back.Transparency=opacity end
     local bone=use(row,row.bones[i]);bone.From=Vector2.new(a.X,a.Y);bone.To=Vector2.new(b.X,b.Y);bone.Color=c;bone.Thickness=v.BoneWidth;bone.Transparency=opacity
    end
   end end
  end
  if v.Tracers then
   local view=camera.ViewportSize;local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y)
   local trace=use(row,row.trace);trace.From=from;trace.To=Vector2.new(x+w/2,y+hh);trace.Color=c;trace.Thickness=v.LineWidth;trace.Transparency=opacity
  end
  finish(row)
 end
 -- Dropped gun and coin overlays. Highlights and billboards sit in CoreGui (PlayerGui as fallback). Roblox draws at most 31
 -- Highlights at once, shared with the player chams, so the coin pool only gets what chams and the gun leave free.
 -- Screen-space Drawing markers do not depend on any of that and are always on top.
 local CollectionService=game:GetService('CollectionService')
 local gunHighlight,gunPart
 local function clearGun()
  gunPart=nil
  if gunHighlight then pcall(function()gunHighlight:Destroy()end);gunHighlight=nil end
 end
 function self:gunOverlay()
  if not h.values.GunESP then clearGun();return end
  local _,part=h:gunDrop()
  if not part or not part.Parent then clearGun();return end
  gunPart=part
  local v=h.values;local tint=v.GunESPColor
  if not gunHighlight or not gunHighlight.Parent then
   gunHighlight=Instance.new('Highlight');gunHighlight.Name='MM2HubGunHighlight'
   if not place(gunHighlight)then gunHighlight:Destroy();gunHighlight=nil end
  end
  if gunHighlight then
   -- same look as the player chams
   gunHighlight.FillColor=tint;gunHighlight.OutlineColor=tint;gunHighlight.FillTransparency=1-v.ChamAlpha/100;gunHighlight.OutlineTransparency=v.ChamOutline and .1 or 1
   gunHighlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
   if gunHighlight.Adornee~=part then gunHighlight.Adornee=part end
  end
 end

 local pool,containers,containersAt,shown={},{},0,0
 self.coinList={}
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
  shown=0;self.coinList={}
 end
 local function coinHighlight(index)
  local existing=pool[index];if existing and existing.Parent then return existing end
  local hl=Instance.new('Highlight');hl.Name='MM2HubCoinESP';hl.Enabled=false
  if not place(hl)then hl:Destroy();return nil end
  pool[index]=hl;return hl
 end
 function self:coinOverlay(now)
  local v=h.values
  if not v.CoinESP then if shown>0 or #self.coinList>0 then clearCoins()end;return end
  -- Measured from the camera, so coins still show while you are dead, spectating or waiting in the lobby.
  local camera=h.world.CurrentCamera;if not camera then clearCoins();return end
  local origin=camera.CFrame.Position;local limit=v.CoinRange>=2000 and math.huge or v.CoinRange
  -- Distance first (one property read per coin), liveness only for the coins that can make the cut.
  local entries={}
  for _,bin in ipairs(coinContainers(now))do if bin.Parent then
   for _,coin in ipairs(bin:GetChildren())do
    if coin:IsA('BasePart')then
     local d=(coin.Position-origin).Magnitude
     -- NaN fails the comparison below, and would otherwise poison the sort
     if d==d and d<=limit then entries[#entries+1]={part=coin,distance=d}end
    end
   end
  end end
  table.sort(entries,function(a,b)return a.distance<b.distance end)
  local list=table.create(60)
  for _,entry in ipairs(entries)do
   if liveCoin(entry.part)and ESP.matchesFilter(coinId(entry.part),v.CoinESPFilter)then list[#list+1]=entry;if #list>=60 then break end end
  end
  self.coinList=list
  local style=v.CoinESPStyle;local useHighlights=style~='Marker'
  local used=gunHighlight and 1 or 0
  for _,row in pairs(self.pool)do if row.highlight.Enabled then used+=1 end end
  local budget=useHighlights and math.max(0,ESP.MAX_HIGHLIGHTS-used)or 0
  local fill=1-v.CoinESPFill/100;local outline=1-v.CoinESPOutline/100
  local depth=v.CoinESPWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  shown=0
  for index=1,ESP.MAX_HIGHLIGHTS do
   local entry=index<=budget and self.coinList[index]or nil
   if entry then
    local hl=coinHighlight(index)
    if hl then
     -- event coins carry another CoinID than 'Coin'
     local id=coinId(entry.part);local color=id~=nil and id~='Coin'and v.CoinEventColor or v.CoinESPColor
     hl.FillColor=color;hl.OutlineColor=color;hl.FillTransparency=fill;hl.OutlineTransparency=outline;hl.DepthMode=depth
     local visual=entry.part:FindFirstChild('CoinVisual');local target=visual and visual:IsA('BasePart')and visual or entry.part
     if hl.Adornee~=target then hl.Adornee=target end
     hl.Enabled=true;shown+=1
    end
   else
    local hl=pool[index];if hl and hl.Parent and hl.Enabled then hl.Enabled=false;hl.Adornee=nil end
   end
  end
 end

 local markers={}
 function self:drawMarkers()
  local camera=h.world.CurrentCamera;local v=h.values
  local wantMarkers=v.CoinESP and v.CoinESPStyle~='Highlight'and camera~=nil
  local count=0
  if wantMarkers then
   for _,entry in ipairs(self.coinList)do
    local part=entry.part;if not part.Parent then continue end
    local point=camera:WorldToViewportPoint(part.Position)
    if point.Z>0 then
     count+=1;local dot=markers[count]
     if not dot then dot=drawing('Circle',{Radius=5,Filled=true,NumSides=16,Thickness=1});markers[count]=dot end
     if dot then dot.Position=Vector2.new(point.X,point.Y);local id=coinId(part);dot.Color=id~=nil and id~='Coin'and v.CoinEventColor or v.CoinESPColor;dot.Transparency=math.max(.25,v.CoinESPFill/100);dot.Visible=true end
    end
   end
  end
  for index=count+1,#markers do if markers[index]then markers[index].Visible=false end end
 end
 function self:objects(now)
  local ok,err=pcall(self.gunOverlay,self);if not ok then h:fail('Gun ESP',err)end
  if now>=(self.coinAt or 0)then self.coinAt=now+.2;ok,err=pcall(self.coinOverlay,self,now);if not ok then h:fail('Coin ESP',err)end end
 end
 -- Own connections: an error while drawing players must never stop the gun and coin overlays.
 scope:connect(h.RunService.Heartbeat,function()
  local now=os.clock();if now<self.objectAt then return end
  self.objectAt=now+.1;self:objects(now);if h.profile then h:prof('ESP objects',now)end
 end)
 scope:connect(h.RunService.PreRender,function()
  local ok,err=pcall(self.drawMarkers,self);if not ok then h:fail('ESP markers',err)end
 end)
 scope:connect(h.RunService.PreRender,function()
  local camera=h.world.CurrentCamera;if not camera then return end
  if not h.values.ESP then
   if self.drawing then self.drawing=false;for _,row in pairs(self.pool)do begin(row);finish(row);row.highlight.Enabled=false end end
   return
  end
  self.drawing=true
  local now=os.clock();self.frames+=1
  for _,player in ipairs(h.roster)do if player~=h.me then self:draw(player,camera,now)end end
  if h.profile then h:prof('ESP draw',now)end
 end)
 h.cleanups[#h.cleanups+1]=function()
  for player in pairs(self.pool)do remove(player)end
  clearGun();for i,hl in pairs(pool)do pcall(function()hl:Destroy()end);pool[i]=nil end
  for _,object in ipairs(drawn)do pcall(function()object:Remove()end)end;drawn={}
 end
 return self
end
return ESP

end)()
modules.HubUI=(function()
-- Builds the menu on Snowfall UI (Drawing based). Every catalog row becomes one option; a poll keeps the menu and h.values in step,
-- so config loads, key presses and code that calls h:set all end up on screen and the other way round.
local HubUI={}
local COLUMN=635 -- usable height of one column, in pixels, with the 720 px window
local HEADER=250 -- width available for the tab names of one tabbed box
local TABS={'Auto Farm','Combat','Player','Visuals','Murderer','Sheriff','Settings'}
local SHORT={['Skeleton and health']='Skeleton',['Chams and lines']='Chams',['Player ESP']='Players',['Role colors']='Colors',['Aim assistance']='Aim assist',
 ['Session monitor']='Session',['Movement values']='Values',['World physics']='World',['Full bag and pickup']='Full bag'}
local NO_LIMIT={CoinRange={[2000]='No limit'},AutoGunDistance={[1000]='No limit'},MaxCoinDistance={[0]='Any'}}
-- Toggles that get a key chip: the key flips the control.
local KEYED={GrabGun=true,Farm=true,Fly=true,NoClip=true,Speed=true,Jump=true,ESP=true,KillAura=true,AutoShoot=true,AimAssist=true,Chams=true}

-- Presets. The panels are derived from one body color the same way the default palette is, so each theme is just an accent and a body.
local function shade(c,f)return Color3.new(math.clamp(c.R*f,0,1),math.clamp(c.G*f,0,1),math.clamp(c.B*f,0,1))end
local function preset(accent,body,snow)
 local base=Color3.fromRGB(body[1],body[2],body[3]);local white=Color3.new(1,1,1)
 return {accent=accent,accentDim={math.floor(accent[1]*.5),math.floor(accent[2]*.5),math.floor(accent[3]*.5)},
  panelTop=shade(base,1.9),panelMid=shade(base,1.65),panelBody=base,panelDeep=shade(base,.65),outline=shade(base,.25),
  textDim=base:Lerp(white,.45),text=base:Lerp(white,.78),textBright=base:Lerp(white,.95),
  snow={on=snow==true,count=72,speed=15,sway=8}}
end
local THEME_ORDER={'Christmas','BitchBot','Halloween','Summer','Midnight','Ocean','Emerald','Mint','Amethyst','Rose','Crimson','Blood Moon','Sunset','Gold','Graphite'}
local THEMES={
 Christmas=preset({86,186,255},{24,31,44},true),Halloween=preset({255,122,24},{22,14,28}),Summer=preset({255,205,64},{14,44,60}),Midnight=preset({125,130,255},{18,18,34}),Ocean=preset({45,205,200},{16,32,36}),
 Emerald=preset({60,220,130},{17,32,24}),Mint=preset({150,240,200},{22,34,32}),Amethyst=preset({175,105,255},{28,20,40}),
 Rose=preset({255,110,175},{36,20,32}),Crimson=preset({235,65,85},{32,18,22}),['Blood Moon']=preset({210,30,50},{14,10,12}),
 Sunset=preset({255,145,60},{36,24,20}),Gold=preset({240,200,70},{30,27,20}),Graphite=preset({210,214,224},{30,30,34}),
}
-- The library's original palette, before the Christmas recolor: neutral greys and a purple accent.
THEMES.BitchBot={accent={127,72,163},accentDim={87,32,123},panelTop=Color3.fromRGB(50,50,50),panelMid=Color3.fromRGB(45,45,45),panelBody=Color3.fromRGB(35,35,35),
 panelDeep=Color3.fromRGB(30,30,30),outline=Color3.fromRGB(20,20,20),textDim=Color3.fromRGB(90,90,90),text=Color3.fromRGB(170,170,170),textBright=Color3.fromRGB(225,225,225),
 snow={on=false,count=72,speed=15,sway=8}}
local THEME_FILE='MM2Hub/theme.txt'
local function savedTheme()
 local ok,raw=pcall(function()return isfile and isfile(THEME_FILE)and readfile(THEME_FILE)end)
 if ok and type(raw)=='string'then raw=raw:match('^%s*(.-)%s*$');if raw=='Snowfall'then return'Christmas'end;if THEMES[raw]then return raw end end
 return'Christmas'
end
local function saveTheme(name)pcall(function()if writefile then if makefolder and isfolder and not isfolder('MM2Hub')then makefolder('MM2Hub')end;writefile(THEME_FILE,name)end end)end

local function wrap(text,width)
 if not text then return nil end
 local lines,line={},''
 for word in tostring(text):gmatch('%S+')do
  if #line+#word+1>width and #line>0 then lines[#lines+1]=line;line=word else line=#line>0 and line..' '..word or word end
 end
 if #line>0 then lines[#lines+1]=line end
 return table.concat(lines,'\n')
end
local function heightOf(option)
 local kind=option.type
 if kind=='slider'then return 30 elseif kind=='dropbox'or kind=='combobox'then return 40
 elseif kind=='button'or kind=='textbox'then return 28 elseif kind=='list'then return 22+22*option.size end
 return 18
end
local function fit(text,limit)text=tostring(text);return #text>limit and text:sub(1,limit-1)..'~'or text end

-- Packs the groups of one tab into two columns. A group that no longer fits becomes another tab of a tabbed box,
-- so nothing can run off the bottom of the window. Returns the menu table entries and how many groups overflowed anyway.
function HubUI.layout(groups)
 for _,g in ipairs(groups)do
  local sum=0;for _,o in ipairs(g.options)do sum+=heightOf(o)end
  g.plain=24+sum+2;g.multi=28+sum+2
 end
 local columns={{h=0,boxes={}},{h=0,boxes={}}}
 local function push(col,box)col.boxes[#col.boxes+1]=box;col.h+=box.h+6 end
 local function header(box,extra)local w=extra and #extra*7+10 or 0;for _,g in ipairs(box.groups)do w+=#g.name*7+10 end;return w end
 local overflow=0
 for _,g in ipairs(groups)do
  local col=columns[1].h<=columns[2].h and columns[1]or columns[2]
  if col.h+g.plain<=COLUMN then push(col,{groups={g},h=g.plain})
  else
   local best,bestCol,bestH,bestTotal
   for _,c in ipairs(columns)do for _,box in ipairs(c.boxes)do
    local newH=g.multi;for _,m in ipairs(box.groups)do newH=math.max(newH,m.multi)end
    local total=c.h-box.h+newH
    if header(box,g.name)<=HEADER and total<=COLUMN+6 and(not bestTotal or total<bestTotal)then best,bestCol,bestH,bestTotal=box,c,newH,total end
   end end
   if best then best.groups[#best.groups+1]=g;bestCol.h+=bestH-best.h;best.h=bestH
   else overflow+=1;push(col,{groups={g},h=g.plain})end
  end
 end
 local entries={}
 for index,col in ipairs(columns)do
  local side=index==1 and'left'or'right'
  for _,box in ipairs(col.boxes)do
   if #box.groups==1 then entries[#entries+1]={name=box.groups[1].name,autopos=side,content=box.groups[1].options}
   else
    local names,entry={},{autopos=side,size=box.h}
    for i,g in ipairs(box.groups)do names[i]=g.name;entry[i]={content=g.options}end
    entry.name=names;entries[#entries+1]=entry
   end
  end
 end
 return entries,overflow
end

function HubUI.new(h,Snowfall,combat,farm,esp,boxes)
 local self={bindings={},byKey={},last={},actions={},nextPoll=0,nextStats=0,nextRoster=0,rosterKey=''}
 local themeName=savedTheme()
 self.themeIndex=table.find(THEME_ORDER,themeName)or 1
 local rgb=Color3.fromRGB
 local tabs={}
 for _,name in ipairs(TABS)do tabs[name]={order={},byName={}}end
 local function group(tab,catalogName)
  local t=tabs[tab];local g=t.byName[catalogName]
  if not g then g={name=SHORT[catalogName]or catalogName,catalog=catalogName,options={},used={}};t.byName[catalogName]=g;t.order[#t.order+1]=g end
  return g
 end
 local function add(tab,catalogName,option)
  local g=group(tab,catalogName)
  while g.used[option.name]do option.name=option.name..' 'end
  g.used[option.name]=true;g.options[#g.options+1]=option;return option
 end
 local function action(tab,catalogName,name,callback)
  local option=add(tab,catalogName,{type='button',name=name})
  self.actions[tab..'|'..group(tab,catalogName).name..'|'..option.name]=callback
  return option
 end

 for _,row in ipairs(h.catalog.rows)do
  local value=h.values[row.key];local option
  if row.kind=='toggle'then
   option={type='toggle',name=row.label,value=value==true,tooltip=wrap(row.help,46)}
   if KEYED[row.key]then option.extra={type='keybind',toggletype=2}end
  elseif row.kind=='slider'then
   local places=row.round or 0
   option={type='slider',name=row.label,value=value,minvalue=row.min,maxvalue=row.max,decimal=places>0 and 10^-places or nil,custom=NO_LIMIT[row.key]}
  elseif row.kind=='dropdown'then
   option={type='dropbox',name=row.label,value=table.find(row.values,value)or 1,values=row.values}
  elseif row.kind=='color'then
   -- Colors only exist as an extra on a toggle in this library; the toggle itself does nothing.
   option={type='toggle',name=row.label,value=true,extra={type='single colorpicker',name=row.label,color={math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}}}
  end
  add(row.tab,row.group,option)
  local binding={key=row.key,tab=row.tab,group=group(row.tab,row.group).name,name=option.name,kind=row.kind,row=row,def=option}
  self.bindings[#self.bindings+1]=binding;self.byKey[row.key]=binding
 end

 -- Live readouts. They are buttons whose text is rewritten, because this library has no label element.
 action('Auto Farm','Boxes','Open once',function()boxes:request();h:notify(boxes.status)end)
 add('Auto Farm','Boxes',{type='button',name='Boxes'})
 for _,name in ipairs({'Farm','Stats','Round','Currency','Monitor'})do add('Auto Farm','Session monitor',{type='button',name=name})end
 action('Auto Farm','Session monitor','Stop farming',function()for _,key in ipairs({'Farm','WinInnocent','WinSheriff','WinMurder','FarmEXP'})do h:set(key,false)end;h:notify('Farming stopped')end)
 action('Auto Farm','Session monitor','Reset stats',function()farm:resetStats()end)

 -- Player list. Actions use the selected player.
 local spectate
 local function endSpectate()if spectate then spectate:destroy();spectate=nil end end
 add('Player','Players',{type='list',name='Players',multiname={'Player'},size=6,columns=1})
 local function selected()
  local name=self.menu and self.menu.options.Player.Players.Players[1]
  local player=name and h.Players:FindFirstChild(name)
  if not player or player==h.me then h:notify('Pick another player in the list');return nil end
  return player
 end
 action('Player','Players','Spectate',function()
  local player=selected();if not player then return end
  endSpectate();local _,_,hum=h:avatar(player);local camera=h.world.CurrentCamera
  if not hum or not camera then h:notify('That player has no character');return end
  spectate=h.Scope.new();spectate:patch(camera,'CameraSubject',hum);h:notify('Spectating '..player.Name)
 end)
 action('Player','Players','Stop spectating',endSpectate)
 action('Player','Players','Teleport to',function()
  local player=selected();if not player then return end
  local _,own=h:avatar();local _,theirs=h:avatar(player)
  if own and theirs then own.CFrame=theirs.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a character')end
 end)
 action('Player','Players','Copy name',function()
  local player=selected();if not player then return end
  if type(setclipboard)=='function'then setclipboard(player.Name);h:notify('Copied '..player.Name)else h:notify('No clipboard here')end
 end)
 h.cleanups[#h.cleanups+1]=endSpectate

 action('Visuals','Skin changer','Reset skins',function()if h.skins then h.skins.reset()end end)
 action('Murderer','Melee','Attack selected player',function()local player=selected();if player then combat:killPass(true,player.Name)end end)
 action('Murderer','Throwing','Throw at target',function()if not combat:throw()then h:notify('No target, or the knife is not ready')end end)
 action('Sheriff','Shooting','Shoot murderer (Q)',function()if not combat:shoot()then h:notify('No target, or the gun is not ready')end end)

 -- Config backup. The menu's own Configuration group saves and loads files.
 action('Settings','Backup','Copy config JSON',function()
  if type(setclipboard)~='function'then h:notify('No clipboard here');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Config copied')
 end)
 action('Settings','Backup','Paste config JSON',function()
  if type(getclipboard)~='function'then h:notify('No clipboard here');return end
  local ok,body=pcall(getclipboard);if not ok or type(body)~='string'or body==''then h:notify('Clipboard is empty');return end
  if #body>262144 then h:notify('Config is over 256 KB');return end
  local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not parsed then h:notify('That is not valid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end)
 local reset=action('Settings','Backup','Reset all settings',function()local _,message=h:apply({version=1,values=h.catalog.values()});h:notify(message)end)
 reset.doubleclick=true
 add('Settings','Backup',{type='button',name='Diagnostics'})

 -- Floor plan: the toggle drives the monitor, and F8 on the monitor side flips the toggle back.
 h.setters.FloorPlan=function(on)
  local m=h.monitor;if not m then return false,'Floor plan is not available'end
  if m.IsMapOpen and m.IsMapOpen()==on then return true end
  if on and m.OpenMap then m.OpenMap()elseif not on and m.CloseMap then m.CloseMap()end
  return true
 end

 -- Entries the library looks up by name.
 add('Visuals','Keybinds',{type='toggle',name='Log Keybinds',value=false,tooltip='Notify when a key flips a control.'})
 local themeDef=add('Settings','Cheat Settings',{type='dropbox',name='Theme',value=self.themeIndex,values=THEME_ORDER})
 local accentDef=add('Settings','Cheat Settings',{type='toggle',name='Menu Accent',value=false,extra={type='single colorpicker',name='Accent Color',color=table.clone(THEMES[themeName].accent)}})
 add('Settings','Cheat Settings',{type='toggle',name='Watermark',value=false})
 add('Settings','Cheat Settings',{type='toggle',name='Custom Menu Name',value=false})
 add('Settings','Cheat Settings',{type='textbox',name='MenuName',text='bitchbot.cc'})
 add('Settings','Cheat Settings',{type='button',name='Set Clipboard Game ID'})
 add('Settings','Cheat Settings',{type='button',name='Unload Cheat',doubleclick=true})
 add('Settings','Cheat Settings',{type='toggle',name='Allow Unsafe Features',value=false})
 add('Settings','Configuration',{type='textbox',name='ConfigName',file=true,text=''})
 add('Settings','Configuration',{type='dropbox',name='Configs',value=1,values={'Default'}})
 add('Settings','Configuration',{type='button',name='Load Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Save Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Delete Config',doubleclick=true})

 -- Group order per tab. Groups not listed keep their catalog order after the listed ones.
 local GROUP_ORDER={
  Settings={'Cheat Settings','Configuration','Anticheat','Server hopping','General','Optimizer','Performance','Backup'},
 }
 for tabName,wanted in pairs(GROUP_ORDER)do
  local rank={};for i,name in ipairs(wanted)do rank[name]=i end
  local order=tabs[tabName].order
  for i,g in ipairs(order)do g.position=i end
  table.sort(order,function(a,b)
   local ra,rb=rank[a.name]or 100+a.position,rank[b.name]or 100+b.position
   return ra<rb
  end)
 end
 local menutable,overflow={},0
 for _,name in ipairs(TABS)do
  local entries,over=HubUI.layout(tabs[name].order);overflow+=over
  menutable[#menutable+1]={name=name,content=entries}
 end
 self.overflow=overflow
 local menu
 -- Hooks that belong to one menu instance; run again whenever the menu is rebuilt for a new theme.
 local function attach()
  for _,binding in ipairs(self.bindings)do self.last[binding.key]=h.values[binding.key]end
  for key in pairs(KEYED)do
   local binding=self.byKey[key]
   if binding then
    local keybind=menu.options[binding.tab][binding.group][binding.name][5]
    -- only a key that is actually bound may flip a control
    keybind.event:connect(function()if not h.dead and keybind[1]~=nil then h:set(key,not h.values[key])end end)
   end
  end
  menu.ButtonPressed:connect(function(tab,groupName,name)
   if h.dead then return end
   if name=='Unload Cheat'then self.libraryUnload=true;h:destroy();return end
   local callback=self.actions[tab..'|'..groupName..'|'..name]
   if callback then local ok,message=pcall(callback);if not ok then h:fail('Menu',message)end end
  end)
 end
 menu=Snowfall(menutable,THEMES[themeName]);self.menu=menu;attach()
 if overflow>0 then h:notify(overflow..' menu group(s) are taller than the window')end

 -- Notifications for modules switched on or off. A config load can flip dozens at once, so those are merged into one card.
 self.flips={}
 h.scope:connect(h.changed.Event,function(key,value)
  local binding=self.byKey[key]
  if binding and binding.kind=='toggle'and key~='GrabGun'then self.flips[#self.flips+1]={(binding.row.label:gsub('^Enable ','')),value==true}end
 end)
 function self:flushFlips()
  local flips=self.flips;if #flips==0 then return end;self.flips={}
  if #flips>3 then pcall(menu.notify,#flips..' settings changed');return end
  for _,flip in ipairs(flips)do pcall(menu.notify,flip[1]..(flip[2]and' enabled'or' disabled'))end
 end

 if h.monitor then
  h.monitor.MapToggled=function(open)if not h.dead then h:set('FloorPlan',open)end end
  h.monitor.HubNotify=function(kind,title,body)
   if h.dead then return false end
   pcall(menu.notify,tostring(title)..': '..tostring(body));return true
  end
  h.cleanups[#h.cleanups+1]=function()if h.monitor then h.monitor.MapToggled=nil;h.monitor.HubNotify=nil end end
 end
 h.notification=function(message)
  if h.dead then return end
  pcall(menu.notify,message)
 end

 local function read(binding,option)
  local kind,row=binding.kind,binding.row
  if kind=='toggle'then return option[1]
  elseif kind=='slider'then
   local v=option[1];if row.round and row.round>0 then local m=10^row.round;v=math.floor(v*m+.5)/m end
   return math.clamp(v,row.min,row.max)
  elseif kind=='dropdown'then return option[6][option[1]]
  elseif kind=='color'then local c=option[5][1];return rgb(c[1],c[2],c[3])end
 end
 local function write(binding,option,value)
  local kind=binding.kind
  if kind=='toggle'or kind=='slider'then option[1]=value
  elseif kind=='dropdown'then option[1]=table.find(option[6],value)or 1
  elseif kind=='color'then local c=option[5][1];c[1],c[2],c[3]=math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)end
  menu:refresh_option(binding.tab,binding.group,binding.name)
 end

 function self:poll()
  for _,binding in ipairs(self.bindings)do
   local option=menu.options[binding.tab][binding.group][binding.name]
   -- the box and currency lists are replaced while the game runs
   if binding.kind=='dropdown'and option[6]~=binding.row.values then
    option[6]=binding.row.values;option[1]=table.find(option[6],h.values[binding.key])or 1;menu:refresh_option(binding.tab,binding.group,binding.name)
   end
   local ui,last,live=read(binding,option),self.last[binding.key],h.values[binding.key]
   if ui~=nil then
    if ui~=last then
     self.last[binding.key]=ui
     if ui~=live then
      local ok,message=h:set(binding.key,ui)
      if not ok then write(binding,option,h.values[binding.key]);self.last[binding.key]=h.values[binding.key];if message then h:notify(message)end end
     end
    elseif live~=ui then write(binding,option,live);self.last[binding.key]=live end
   end
  end
 end

 local function text(tab,groupName,name,value)
  local option=menu.options[tab][groupName][name]
  if option and option[4]and option[4].text then option[4].text.Text=fit(value,36)end
 end
 function self:refreshRoster(now)
  local names={};for _,player in ipairs(h.roster)do if player~=h.me then names[#names+1]=player.Name end end
  table.sort(names);local key=table.concat(names,'\0')
  if key==self.rosterKey then return end
  self.rosterKey=key
  local list=menu.options.Player.Players.Players;menu.list.removeall(list)
  for _,name in ipairs(names)do menu.list.addval(list,{{name,Color3.new(1,1,1)}})end
  if list[1]and not table.find(names,list[1])then list[1]=nil end
 end

 -- A theme changes colors the library bakes into every drawing, so the menu is rebuilt from the current values with the new palette.
 function self:rebuild(name)
  if self.rebuilding or not THEMES[name]then return end
  self.rebuilding=true
  for _,binding in ipairs(self.bindings)do
   local def,option=binding.def,menu.options[binding.tab][binding.group][binding.name]
   local value=h.values[binding.key]
   if binding.kind=='toggle'then def.value=value==true
   elseif binding.kind=='slider'then def.value=value
   elseif binding.kind=='dropdown'then def.value=table.find(binding.row.values,value)or 1
   elseif binding.kind=='color'then def.extra.color={math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}end
   if def.extra and def.extra.type=='keybind'then def.extra.key=option[5][1]end
  end
  themeName=name;saveTheme(name)
  themeDef.value=table.find(THEME_ORDER,name)or 1;self.themeIndex=themeDef.value;accentDef.extra.color=table.clone(THEMES[name].accent)
  local where={x=menu.x,y=menu.y,tab=menu.activetab}
  pcall(menu.unload,menu)
  local ok,message=pcall(function()menu=Snowfall(menutable,THEMES[name],where);self.menu=menu;attach()end)
  self.rebuilding=false
  if not ok then h:fail('Theme',message)end
 end
 function self:step(now)
  if self.rebuilding then return end
  local picker=menu.options.Settings['Cheat Settings'].Theme
  if picker and picker[1]~=self.themeIndex then
   self.themeIndex=picker[1]
   local name=THEME_ORDER[picker[1]];if name then task.spawn(self.rebuild,self,name);return end
  end
  if now>=self.nextPoll then self.nextPoll=now+.1;local t=h.profile and os.clock();self:poll();self:flushFlips();if t then h:prof('UI poll',t)end end
  if now<self.nextStats then return end;self.nextStats=now+.5
  local statsStart=h.profile and os.clock()
  local rate=farm.activeTime>5 and farm.collected/(farm.activeTime/60)or 0
  text('Auto Farm','Session','Farm','Farm: '..string.lower(h.farmStatus))
  text('Auto Farm','Session','Stats',string.format('%d coins | %.1f/min | %dm%02ds',farm.collected,rate,math.floor(farm.activeTime/60),math.floor(farm.activeTime%60)))
  local map=h:map();local role,alive=h:role(h.me)
  text('Auto Farm','Session','Round',(map and map.Name or'Lobby')..' | '..tostring(role or'dead')..(alive and''or' (inactive)'))
  local monitor=h.monitor;text('Auto Farm','Session','Monitor','Monitor: '..string.lower(tostring(monitor and monitor.Status or'unavailable')))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..' '..tostring(row.value)..(row.limit and'/'..row.limit or'')end end end
  text('Auto Farm','Session','Currency',#totals>0 and table.concat(totals,' | ')or'Waiting for a round counter')
  text('Auto Farm','Boxes','Boxes',boxes.status..' | opened '..boxes.opened..' | '..boxes.lastDrop)
  local count=0;for _ in pairs(esp.pool)do count+=1 end
  text('Settings','Backup','Diagnostics','ESP: '..count..' players | '..#esp.coinList..' coins')
  self:refreshRoster(now)
  if statsStart then h:prof('UI status',statsStart)end
 end

 function self:unload()
  if self.libraryUnload or menu.unloaded then return end
  pcall(menu.unload,menu)
 end
 h.cleanups[#h.cleanups+1]=function()self:unload()end
 return self
end
return HubUI

end)()
modules.Runtime=(function()
-- The builder supplies local module factories and the retained monitor backend.
local Runtime={}
function Runtime.start(modules,Library,monitor)
 local h=modules.Context.new(modules.Scope,modules.Catalog);h.Scope=modules.Scope;h.monitor=monitor
 local env=type(getgenv)=='function'and getgenv()or _G
 local previous=env.MM2_MONITOR_HUB;if previous and previous.Destroy then previous.Destroy()end
 local oldStop=monitor and monitor.Stop
 h.cleanups[#h.cleanups+1]=function()
  if env.MM2_MONITOR_HUB and env.MM2_MONITOR_HUB.Context==h then env.MM2_MONITOR_HUB=nil end
  if oldStop then oldStop()end
 end
 local ui
 local ok,result=xpcall(function()
  local movement=modules.Movement.new(h,modules.Scope)
  local combat=modules.Combat.new(h,modules.Scope)
  local farm=modules.Farm.new(h,movement,combat)
  local boxes=modules.Boxes.new(h)
  local optimizer=modules.Optimizer.new(h,modules.Scope)
  local guard=modules.Guard.new(h)
  h.skins=modules.SkinChanger.new(h)
  local esp=modules.ESP.new(h)
  ui=modules.HubUI.new(h,Library,combat,farm,esp,boxes)
  local nextRoles,nextCombat=0,0
  local function guarded(name,fn,...)
   local t=h.profile and os.clock();local success,message=pcall(fn,...);if t then h:prof(name,t)end;if not success then h:fail(name,tostring(message))end
  end
  h.scope:connect(h.RunService.Heartbeat,function(dt)
   local now=os.clock();dt=math.min(dt,.1)
   if now>=nextRoles then nextRoles=now+.2;guarded('Roles',h.stepRoles,h)end
   guarded('Movement',movement.step,movement,dt)
   guarded('Farm',farm.step,farm,dt,now)
   guarded('Optimizer',optimizer.step,optimizer,now)
   guarded('Guard',guard.step,guard,now)
   guarded('Boxes',boxes.step,boxes,now)
   if now>=nextCombat then nextCombat=now+.1;guarded('Combat',combat.step,combat,now)end
   guarded('UI',ui.step,ui,now)
  end)
  return {Context=h,UI=ui,Guard=guard,Destroy=function()if ui then ui:unload()end;h:destroy()end,Set=function(key,value)return h:set(key,value)end,Get=function()return h:pack()end}
 end,debug.traceback)
 if not ok then pcall(function()if ui then ui:unload()end end);h:destroy();error(result,0)end
 env.MM2_MONITOR_HUB=result
 if monitor then monitor.Stop=result.Destroy end
 h:notify('Loaded. Modules start off; Anti AFK and the anticheat are on.')
 return result
end
return Runtime

end)()
 local Library=(function()
-- Snowfall UI (Drawing based), adapted for MM2 Monitor. The library is unchanged except for: folder names, the
-- Home-key overlay and the demo button branch removed, menu size, and the hooks at the bottom of this function.
-- Build with: local menu = require(Snowfall)(menutable)
return function(menutable_in, theme_in, state_in)
local menu
local MenuName = isfile("MM2Hub/menuname.txt") and readfile("MM2Hub/menuname.txt") or nil
local loadstart = tick()

-- ---------------------------------------------------------------------------
-- MM2 Christmas event theme -- "Snowfall".
-- Cold end of the event: Snow Tokens, the snowed-in lobby, ice over gingerbread.
-- Ice-blue accent on deep blue-grey panels, snow-white text, and soft falling
-- snow inside the window. Every colour the menu chrome draws comes from this one
-- table -- nothing else in the file holds a menu colour, so this is the only
-- block to touch.
--   accent    127,72,163  -> 86,186,255     panelTop   50,50,50 -> 40,50,66
--   panelMid  45,45,45    -> 34,43,58       panelBody  35,35,35 -> 25,32,45
--   panelDeep 30,30,30    -> 18,24,35       outline    20,20,20 -> 8,11,18
--   textDim   90,90,90    -> 104,118,140    text     170,170,170 -> 198,212,232
--   textBright 225,225,225 -> 242,248,255
-- Not touched: the in-game feature colours (chams, tracers, ESP highlights) under
-- Visuals. Those decide what the cheat paints on players, not how the menu looks.
-- THEME.snow.on = false turns the snow off; count/speed/sway tune it.
-- ---------------------------------------------------------------------------
local THEME = {
	name = "bitchbot.cc",
	accent = { 86, 186, 255 },
	accentDim = { 44, 104, 156 },
	ice = { 222, 238, 253 },
	panelTop = Color3.fromRGB(46, 58, 76),
	panelMid = Color3.fromRGB(40, 50, 66),
	panelBody = Color3.fromRGB(24, 31, 44),
	panelDeep = Color3.fromRGB(16, 21, 31),
	outline = Color3.fromRGB(6, 9, 15),
	textDim = Color3.fromRGB(122, 136, 158),
	text = Color3.fromRGB(208, 221, 238),
	textBright = Color3.fromRGB(242, 248, 255),
	snow = { on = true, count = 72, speed = 15, sway = 8 },
	-- Touch devices: an on-screen button to open the menu (there is no
	-- RightShift on a phone) and half the snow, because they are drawing it on
	-- a much smaller GPU. buttonSize is the tap target in pixels.
	mobile = { toggleButton = true, buttonSize = 58, halveSnow = true },
	-- Cursor motion. smoothing is how much the drawn shard trails the real
	-- pointer: 0 is locked to it exactly, 0.6 is a visible glide. Keep it low --
	-- hit tests use the REAL pointer, so anything you can see lagging is the
	-- drawn cursor lying to you about where a click will land.
	cursor = {
		smoothing = 0.35,
		fill = "accent", -- or { 0, 0, 0 } to match the reference exactly
		stroke = { 255, 255, 255 }, -- the thick outline, as in the reference
		-- the cursor dips while a button is held, like a real press
		pressScale = 0.86,
		pressSpeed = 0.45,
	},
}
if theme_in then
	for key, value in pairs(theme_in) do
		THEME[key] = value
	end
end
THEME.accentC = Color3.fromRGB(THEME.accent[1], THEME.accent[2], THEME.accent[3])

-- Accent as the {r, g, b[, a]} array the Draw helpers take.
local function A(alpha)
	local accent = THEME.accent
	if alpha then
		return { accent[1], accent[2], accent[3], alpha }
	end
	return { accent[1], accent[2], accent[3] }
end

local function map(X, A, B, C, D)
	return (X - A) / (B - A) * (D - C) + C
end

local clearNotes
do
	local notes = {}
	local function DrawingObject(t, col)
		local d = Drawing.new(t)

		d.Visible = true
		d.Transparency = 1
		d.Color = col

		return d
	end

	local function Rectangle(sizex, sizey, fill, col)
		local s = DrawingObject("Square", col)

		s.Filled = fill
		s.Thickness = 1
		s.Position = Vector2.new()
		s.Size = Vector2.new(sizex, sizey)

		return s
	end

	local function Text(text)
		local s = DrawingObject("Text", Color3.new(1, 1, 1))

		s.Text = text
		s.Size = 13
		s.Center = false
		s.Outline = true
		s.Position = Vector2.new()
		s.Font = 2

		return s
	end

	function CreateNotification(t, customcolor) -- TODO i want some kind of prioritized message to the notification list, like a warning or something. warnings have icons too maybe? idk??
		local gap = 25
		local width = 18

		local alpha = 255
		local time = 0
		local estep = 0
		local eestep = 0.02

		local insety = 0

		local Note = {

			enabled = true,

			targetPos = Vector2.new(50, 33),

			size = Vector2.new(200, width),

			drawings = {
				outline = Rectangle(202, width + 2, false, Color3.new(0, 0, 0)),
				fade = Rectangle(202, width + 2, false, Color3.new(0, 0, 0)),
			},

			Remove = function(self, d)
				if d.Position.x < d.Size.x then
					for k, drawing in pairs(self.drawings) do
						drawing:Remove()
						drawing = false
					end
					self.enabled = false
				end
			end,

			Update = function(self, num, listLength, dt)
				local pos = self.targetPos

				local indexOffset = (listLength - num) * gap
				if insety < indexOffset then
					insety -= (insety - indexOffset) * 0.2
				else
					insety = indexOffset
				end
				local size = self.size

				local tpos = Vector2.new(pos.x - size.x / time - map(alpha, 0, 255, size.x, 0), pos.y + insety)
				self.pos = tpos

				local locRect = {
					x = math.ceil(tpos.x),
					y = math.ceil(tpos.y),
					w = math.floor(size.x - map(255 - alpha, 0, 255, 0, 70)),
					h = size.y,
				}
				--pos.set(-size.x / fc - map(alpha, 0, 255, size.x, 0), pos.y)

				local fade = math.min(time * 12, alpha)
				fade = fade > 255 and 255 or fade < 0 and 0 or fade

				if self.enabled then
					local linenum = 1
					for i, drawing in pairs(self.drawings) do
						drawing.Transparency = fade / 255

						if type(i) == "number" then
							drawing.Position = Vector2.new(locRect.x + 1, locRect.y + i)
							drawing.Size = Vector2.new(locRect.w - 2, 1)
						elseif i == "text" then
							drawing.Position = tpos + Vector2.new(6, 2)
						elseif i == "outline" then
							drawing.Position = Vector2.new(locRect.x, locRect.y)
							drawing.Size = Vector2.new(locRect.w, locRect.h)
						elseif i == "fade" then
							drawing.Position = Vector2.new(locRect.x - 1, locRect.y - 1)
							drawing.Size = Vector2.new(locRect.w + 2, locRect.h + 2)
							local t = (200 - fade) / 255 / 3
							drawing.Transparency = t < 0.4 and 0.4 or t
						elseif i:find("line") then
							drawing.Position = Vector2.new(locRect.x + linenum, locRect.y + 1)
							if menu then
								local mencol = customcolor or (menu.mc and Color3.fromRGB(menu.mc[1], menu.mc[2], menu.mc[3]) or THEME.accentC)
								local color = linenum == 1 and mencol or Color3.fromRGB(mencol.R * 255 - 40, mencol.G * 255 - 40, mencol.B * 255 - 40) -- super shit
								if drawing.Color ~= color then
									drawing.Color = color
								end
							end
							linenum += 1
						end
					end

					time += estep * dt * 128 -- TODO need to do the duration
					estep += eestep * dt * 64
				end
			end,

			Fade = function(self, num, len, dt)
				if self.pos.x > self.targetPos.x - 0.2 * len or self.fading then
					if not self.fading then
						estep = 0
					end
					self.fading = true
					alpha -= estep / 4 * len * dt * 50
					eestep += 0.01 * dt * 100
				end
				if alpha <= 0 then
					self:Remove(self.drawings[1])
				end
			end,
		}

		for i = 1, Note.size.y - 2 do
			local c = 0.28 - i / 80
			Note.drawings[i] = Rectangle(200, 1, true, Color3.new(c, c, c))
		end
		local color =  THEME.accentC

		Note.drawings.text = Text(t)
		if Note.drawings.text.TextBounds.x + 7 > Note.size.x then -- expand the note size to fit if it's less than the default size
			Note.size = Vector2.new(Note.drawings.text.TextBounds.x + 7, Note.size.y)
		end
		Note.drawings.line = Rectangle(1, Note.size.y - 2, true, color)
		Note.drawings.line1 = Rectangle(1, Note.size.y - 2, true, color)

		notes[#notes + 1] = Note
	end

	clearNotes = function()
		for i = #notes, 1, -1 do
			for _, drawing in pairs(notes[i].drawings) do
				pcall(function() drawing:Remove() end)
			end
			notes[i].enabled = false
			table.remove(notes, i)
		end
	end

	renderStepped = game.RunService.RenderStepped:Connect(function(dt)
		Camera = workspace.CurrentCamera
		local smallest = math.huge
		for k = 1, #notes do
			local v = notes[k]
			if v and v.enabled then
				smallest = k < smallest and k or smallest
			else
				table.remove(notes, k)
			end
		end
		local length = #notes
		for k = 1, #notes do
			local note = notes[k]
			note:Update(k, length, dt)
			if k <= math.ceil(length / 10) or note.fading then
				note:Fade(k, length, dt)
			end
		end
	end)
	--ANCHOR how to create notification
	--CreateNotification("Loading...")
end

--!SECTION

local function labelWidth(option)
	local width = option.labelWidth
	if not width then
		width = option[4][5].TextBounds.x
		option.labelWidth = width
	end
	return width
end

local menuWidth, menuHeight = 560, 720
menu = { -- this is for menu stuffs n shi
	w = menuWidth,
	h = menuHeight,
	x = 0,
	y = 0,
	columns = {
		width = (menuWidth - 40) / 2,
		left = 17,
		right = (menuWidth - 20) / 2 + 13,
	},
	activetab = 1,
	open = true,
	fadestart = 0,
	fading = false,
	mousedown = false,
	postable = {},
	options = {},
	clrs = {
		norm = {},
		dark = {},
		togz = {},
		-- lit facets: the accent pulled toward white, for the cursor crystal
		bright = {},
	},
	mc = A(),
	watermark = {},
	connections = {},
	list = {},
	unloaded = false,
	copied_clr = nil,
	game = "uni",
	tabnames = {}, -- its used to change the tab num to the string (did it like this so its dynamic if u add or remove tabs or whatever :D)
	friends = {},
	priority = {},
	muted = {},
	spectating = false,
	stat_menu = false,
	load_time = 0,
	log_multi = nil,
	mgrouptabz = {},
	backspaceheld = false,
	backspacetime = -1,
	backspaceflags = 0,
	selectall = false,
	modkeys = {
		alt = {
			direction = nil,
		},
		shift = {
			direction = nil,
		},
	},
	modkeydown = function(self, key, direction)
		local keydata = self.modkeys[key]
		return keydata.direction and keydata.direction == direction or false
	end,
	keybinds = {},
	values = {}
}

local function round(num, numDecimalPlaces)
	local mult = 10 ^ (numDecimalPlaces or 0)
	return math.floor(num * mult + 0.5) / mult
end

local function average(t)
	local sum = 0
	for _, v in pairs(t) do -- Get the sum of all numbers in t
		sum = sum + v
	end
	return sum / #t
end

local function clamp(a, lowerNum, higher) -- DONT REMOVE this clamp is better then roblox's because it doesnt error when its not lower or heigher
	if a > higher then
		return higher
	elseif a < lowerNum then
		return lowerNum
	else
		return a
	end
end

local function CreateThread(func, ...) -- improved... yay.
	local thread = coroutine.create(func)
	coroutine.resume(thread, ...)
	return thread
end

local function MultiThreadList(obj, ...)
	local n = #obj
	if n > 0 then
		for i = 1, n do
			local t = obj[i]
			if type(t) == "table" then
				local d = #t
				assert(d ~= 0, "table inserted was not an array or was empty")
				assert(d < 3, ("invalid number of arguments (%d)"):format(d))
				local thetype = type(t[1])
				assert(
					thetype == "function",
					("invalid argument #1: expected 'function', got '%s'"):format(tostring(thetype))
				)

				CreateThread(t[1], unpack(t[2]))
			else
				CreateThread(t, ...)
			end
		end
	else
		for i, v in pairs(obj) do
			CreateThread(v, ...)
		end
	end
end

local DeepRestoreTableFunctions, DeepCleanupTable

DeepRestoreTableFunctions = function(tbl)
	for k, v in next, tbl do
		if type(v) == "function" and is_synapse_function(v) then
			for k1, v1 in next, getupvalues(v) do
				if type(v1) == "function" and islclosure(v1) and not is_synapse_function(v1) then
					tbl[k] = v1
				end
			end
		end

		if type(v) == "table" then
			DeepRestoreTableFunctions(v)
		end
	end
end

DeepCleanupTable = function(tbl)
	local numTable = #tbl
	local isTableArray = numTable > 0
	if isTableArray then
		for i = 1, numTable do
			local entry = tbl[i]
			local entryType = type(entry)

			if entryType == "table" then
				DeepCleanupTable(tbl)
			end

			tbl[i] = nil
			entry = nil
			entryType = nil
		end
	else
		for k, v in next, tbl do
			if type(v) == "table" then
				DeepCleanupTable(tbl)
			end
		end

		tbl[k] = nil
	end

	numTable = nil
	isTableArray = nil
end

local event = {}

local allevent = {}

function event.new(eventname, eventtable, requirename) -- fyi you can put in a table of choice to make the table you want an "event" pretty cool its like doing & in c lol!
	if eventname then
		assert(
			allevent[eventname] == nil,
			("the event '%s' already exists in the event table"):format(eventname)
		)
	end
	local newevent = eventtable or {}
	local funcs = {}
	local disconnectlist = {}
	function newevent:fire(...)
		allevent[eventname].fire(...)
	end
	function newevent:connect(func)
		funcs[#funcs + 1] = func
		local disconnected = false
		local function disconnect()
			if not disconnected then
				disconnected = true
				disconnectlist[func] = true
			end
		end
		return disconnect
	end

	local function fire(...)
		local n = #funcs
		local j = 0
		for i = 1, n do
			local func = funcs[i]
			if disconnectlist[func] then
				disconnectlist[func] = nil
			else
				j = j + 1
				funcs[j] = func
			end
		end
		for i = j + 1, n do
			funcs[i] = nil
		end
		for i = 1, j do
			CreateThread(function(...)
				pcall(funcs[i], ...)
			end, ...)
		end
	end

	if eventname then
		allevent[eventname] = {
			event = newevent,
			fire = fire,
		}
	end

	return newevent, fire
end

local function FireEvent(eventname, ...)
	if allevent[eventname] then
		return allevent[eventname].fire(...)
	else
		--warn(("Event %s does not exist!"):format(eventname))
	end
end

local function GetEvent(eventname)
	return allevent[eventname]
end

-- ---------------------------------------------------------------------------
-- Colour picker artwork.
--
-- The picker used to fetch five PNGs from imgur at load. Those links are dead --
-- they answer with 0 bytes -- so the saturation square rendered as a flat block
-- of the current hue, the hue strip rendered as nothing, and the alpha swatches
-- lost their chequerboard. Nothing errored, because an empty image just draws
-- nothing.
--
-- The four the picker needs are now generated and embedded, so the picker works
-- with no network at all:
--   1  156x156  white->clear left to right, clear->black top to bottom, over the
--               solid hue square. Matches the drag handler, which reads
--               s = x/156 and v = 1 - y/156.
--   2  159x10   chequerboard behind the alpha slider
--   3  10x156   hue ramp; the handler is h = 1 - y/155, so hue 1 at the top
--   4  71x36    chequerboard behind the New/Old colour swatches
-- Images 5 and 6 are still fetched and still dead; 5 is a menu icon whose
-- original artwork is gone, and 6 is never drawn.
-- ---------------------------------------------------------------------------
local BBOT_EMBEDDED = {
	[1] = "iVBORw0KGgoAAAANSUhEUgAAAJwAAACcCAYAAACKuMJNAAAb0ElEQVR42u2deascRRfG58wgiiiKKKKIIobEkKiJmqgJMSFRE9GI+Ief5/p9/AiKC4q8Ioq4b8GFuO/7OvXevpme1FSf5TmnqnOT9zUwTHdVdfV096+f55zTMzeU1v9NJpP5+qt/l5at/tbb/bvv/7F9E9Gc/vnnn9Ropy0PoHpsdiOdseNZ32XV8Sjbu8Zyx162LbYfzNUv9/3p1L+V5f69+9cvrHO0sfr333/P//rrr/mff/6Zfv/99/lPP/2Uvvrqq/kbb7wxf+yxxxKtD0jOCzg2eLUXxNWfn3jP9h64irFwPwJOuX3en1+zHBoGrB6kAWA9VCVgC8hSB1r33oO2/kp//PHH/Ndff53//PPP6bvvvpt/9tlnqQPu8ccfn1NHYoM7uxVYERgigLJtzP4s0FxwcZ9HaYMh4oASVGoJFgdZ9r4C2/z0v1SAtrG8AG1D1TrY1pUt/fLLL/Mff/xx/u2336Z14ObvvvtueuaZZ+bUdQYvKnrRXPN5IUEgcCh1CBqnGqnzGUCJtiepV94mgSXZZKlmJWydOy6ULa3D1gG3AVunbuvApQVw888//zydOHFi/vLLLyf67bffUuVFbAbemQTHmkNSbe64NEXijssCSVI1ww5XwCpirkFbbpUZYCu85bFZDlsP2uLVw9arW2enad1OO4XbsNQvvvhi/vHHH6e33nprTh2JCEiA8nitNjS/ABEEotQHqJY4vwCTplgiXEKbGnMxwJlWWShaLmQlbIOEoI/Xeth6K+3VbQHcRvy2njDM14HbSBpOnjw5/+CDDxJ1WYRHuSpBCs+pKKYKorSdYXcaYOLxIX0IVFzcVY7n4jAuk+TgkmDj3vs4LU8OMivN7XQDtt5SO4Xr2Pr+++/n33zzTVq31flHH32UqJM94SJBdmqB0GIM0IfAo9khApipaBpMRmCflHIEDBeXCEiQ5UqWUbeiaPl7B1lppzlshcJtJA2dwv3www+pi+O+/PLL1KkcrROYDOXwqJNnjGaDHoUylc6CxlIyyRYtiFBrRIDjIFOSgUFsVkpaCVn2PoCtV7Zc4fLMlFO4DroOuC5x6Gz166+/3kgeqFsx4qIWUHlUKgQbUHJInngrEH+ZqqUE+kmwTA6wZEDGAZe4hKAseXAJAmqnucJ1iWincH0c14naQuXm1PkrCg1iuRq8iirBcwGwmdZZA5alYJZqGbGY2C5V+xVVS4KyifEap2ycwvWw5dCtZ6jLGtw6cMtMtYNu3VaXKkfrGYQXLFTNWsRbUdiQkkXyAAVYpVbVVy3UAg1QNwQ0y0oHsHUreezWv/d22kPXl0Q66HqF66DrKiB9eaRLHroiMHXBnGWpjVTrTMFVq2pi/QuIvVINaEAyEFU1EzahuMvaaZ8wlDFcr3B94tAXgPvkoavJURfI/a/B1Uq9PGCdYUVLSKwmgZavl3EbB1yZoXawMVnqQOVy4PoSCX366aepwhZD7UbpIYHliVFhK95NwBrFaAhgSSvgcvDVqltRDkmZwq2oHBfH5UXgzlrp5MmTaSSQwurFABGCz2hPI9hmFXBFf9hGOdAW7yZsksL1SUMH2CKO22jrYOPiuBy6PmPtSiT0ySefpErAIvboUbwByAEFq8kwa1QtErMl4dknAp4Ys0nZaQ9ZmSzkmamlcGWmyiUPi0Jwou5xw4iAhSAELNITe3lg88Bl1tRK8LzAWbYK2qhqqQVwrJ0ySQOrcKWtZrHcUuXoww8/TA0tEoEGsUXEMhGl0+wQit2A4B+xzSYWCjwTTWBmqsZvPXyawvXQlQXgXuGyWG5F5ejEiROWpUJqFwQsqmJQjKYAFYVMy0IR+4wCJ9qqUv3I1U5LGBL37HQB2krBt3i0tZKpFtCtJA85dPT++++ngLK5IQKUC4IVVa8xINOSBEvNSmtlxqgZaZkgaI+tjNiNUzfxCQOqcJmtLq01Tx56a6X33nsvocpmWKcrwEeVywMWBwgQm6GJgqZgaNzmjd3YxECptYnqVtTetCyVi9846PKMtcxWl89WO6XrYOsf6tM777wTBsgCB1Ar1zhrW60NANC0ScU6TQhzWABl8wLHgmapm5Sllo+1cnvlEgdO4fInDx2AvcrR22+/nRzW6IYFUCY0IYCtU7PdiMoJbTWqBitbCdXQTVU7RRMGNn6TYrle4XLY+jJJ/u2RRSy3Es/Rm2++mYB4y8okrTKHCLSiWpaCwcrlAEuEEVUyJlaz7BN9msBSJmSnXAzHQpdnpUzRV1U46alDbq1ZXW4jpqPXX389AYG9R9k86gWpHwIQoGaefstKVVu1sk8kWSgtVLFVNoYTni6IllrGb+U3fZlYbvBcVUoecpWj1157zaVWGjwOxTIBFkCKqplloyqEiqINwFKyUUThLCu1nipIMZzHUnOlExOHxWMuKWNdieN6tdtQuFdffTVZagXaIqKI6jLYj0DlSQZU+zTUTYzPgpB5EgbVTg11M6HjbJVTuDxj5R53ldZKr7zySgJjL9hCWywb9TbIFr3tQHLgVbcwfKWyIaBxiQMHYFEWyb+iNMhUmaSBha601qwYvGKt1P0augVYgIJ54apSOE87mCSUy974LbScQ1aCqDzSkjLVcpm1UjBbVZMHJmvdUDl66aWXPJbaUs3coCnjQ+AJKseOa6BuYcgYeVOhA0BjoeOSBo+tcta6yFqXsRy9+OKLlkpVK5iiThEVQ4GKWKc3btNKICVIrCJy1pkE+jg1Y5RNesowAC1XNC1TzdRtBbxS7Ra2WkK3onL0n//8h7NUNKaDAVQy0BagoTEa1Gcsa4AhpQ9L4VArRZMGVd3A8kheIllZVh53lda6AR698MILnKWagARUTrPNVqCpihdUNs0+NTs1+4REQbNYUdkkOwWy1YGlZpANMtcMuiVozLdIBirX2ys9//zzSKzmAdBjoVBcBsRmkLV64TIKuwOIEDtFFY4DkFM5BDohptMsdSVDVb6ylLjHXRJ4G8A999xziFVaAKqqZ1ioBZpH0dh1sA+GT0sIQEXzxG2iyhlPGkTIpHXOVku1K+M5yVql2hw9++yzEaBMaDz9Hggj64C9mvAh65r6oeuBDNVSORg64alDma2WGWuZtaoqR08//XQSyiEu6CL9mhq2XDfs1UoKrKzUyka5fkjVpAQBUDkEOiuWKx9xpezvxLHglQpXZK6ngHvqqadqbNSEEt1GKWeoiqiAZsVuLHxGwsBlpWKmaqlhwZhqowxwZZY6WGeggyy1UDfIWjNb5TLXJXz05JNPehQNsU7ETk1lsiBCFEsbE4GPWbeKu6idmoonlEUQZSvrcqraKbY6AC/7kc2KyuXw9WWSHjx64oknTHgsxQIVCYnb2O1A8ET7DKia9RhLstYmwAlxHFd74+I5rhAMWWqRtXJJBPdgX8pcWZWbrk/UnalJ964tZ23E9FO/bLUV21I+XzYm3FbMR8y4aNvG8vrJHLRx44w21yvbJ/eaMuOm2jilbbp+/pZti3M5aOvWFy/KXhtt6zfesm19ebp40eI1nVqgMdCI0CFti21VeEoYmW2bQlV8phBEBhTIa8rM4wKnOD9TDqh8bA5KPi5rm/Zzlm0FeFMGvJW2Hr4poG4k9JOmfkXboJ1TQANGjzpS8fkHoAHwehWrWsm8cEowlfAU632bBBlJCtcD1LfloC0AW1G5TOGWSjcNqBukfowdSxbLwuhoJweoBKifF8CxIZx625njnGrtkrrl5zZTt1z1VlQus9Ne4UxLNWFB1K9UGQSw7CA4FSNu/nIuDqjsuCCghPGbrWwsXKUiaRbbKxMDmKhuJWSGla6AtlC4gdJNHepFShJRXvgBkFZ8hqobs50Ek1e5NKC4eI+U9iiInApxc6MKqKngYF8lSJyNFjEcC1+vZoXSkWmpYDaaQyQCyfUpoMB9ghqLcV9pwYqikdZnADUZU+U4a8zjrGIMl2V6oCyTDFXhCotdsVMzS3WAqAJZKheTLEhZaQmtpXyc0sIKqCUhWslFUr0ojIrKTY2xWr9kmxpArPJJkBWADTLU7jV79NFH17oLc6p2uVG9nCwKmWXbpGhLTFv+GszBjSnWuddgjDYP04f0t/osyBzWi/rl/qYp1vsLObhptXClcKnBzVXsf0Xluf0LTjERgF7uYxpUMqkEIimLOEZIFqTamzSXFPxL/cQkQppyTAx7VZWLUQUoLjM+09SI8aZldsrANOUSBkX9OIUrSyIDpVtJGrQaG1gCIQ1SpWY2AQN8Cy6p4EzWnIaloeNE2CywEPg06ITyBfc+KHWUGSwD1lS4UcRx+VMGIZ5Ts1QIuvKRkpAccLGYpmoTJfMTyzBKmWMAq7A8AWI0Mh6haRCZKogomFTuMKDjSh1TBjwWGqE80kM2FVSuVDqaPfLII2tcnJbHJFzco8RlfYinjvHEUca+VuJF6/OWsaoVH2rHB8SW4VcZr3FxHbNcQoYU70vYB7FjsS/i4jgppiwB3QDOSA7EJAIBwkogrHcODOSzoAG9Bip684GwpUrwUOik7J6sbbikoVC/ifI5uGSiVMzJVLIpJgFArFW0RyCekmx4YhU/tQRGqcFpc06A+h4Up2UXmrQXYLVT7hFVqTZILFfaqpbYWHW2cjl7ukDl8kZZ5OGHH15D7UhTPGQ753vUXsVXoJwC27TSV6NsltWayiW9lzZpQAd/ViZmXLXUDjjAUseK2aCL7IAsWTYZsFIoritjylaxnARfGScJCmdCh0BeZqASTEr7cq7ZQw89tBYALKpqKRjDhdRGgqoxbMlzk0njlIsNgyclEZaVW4qmHZtQnBYTjdnx48fXIoB5AKnJ5qKfywAvWTBFoG6dtWoQghd64lU5JN5EwBUttQfOC5jHAqVtIyoXzFBdygaWRiZjl0YC1qrCBsZg1cejzTd78MEHqy21ZcLAPVesUTnkhLWAzbufGnWzQJMURikGh15IXFf2zx544IG1GttUxtDYiUKLuG1x0sLJwpiWykCG2plb5RqHQ7Kl9sChJ7Z4p4ZlEBQyqlG5iuSBWlsqkECowbyhcpAFa/Fb8Wx0sB4po8zuv/9+r6VSJKMEtiGP2jlUjkbMWmkkpRMvHFrSsLJFxQKhYxCun6nAs2PHjqGWSpFYTfu+V6XaEVo7PEOWSlHAOIhRC1RUzF3AVQTGVDpUrZfAKReZKuI5qrBSqnnCUKlsVFEioZrYpyKpKNUEeW4qwplBZcXILpudHT16dA1VETCwJ289DVU9DiinylHAUinw1IEChWAKZKxsouDZzoI8/3zFr+oJUPVh0nDfffdJlkqRYB4tdzhVjxwxHbWwVAEscqqex2YpGuN5H32hSYNkmcz5k+x2MPcSuBblDwsaD1ygQlLjxIEaZ6zkjd1Q2wWeQqAKJqqdIEIDhUPivn7s7J577uG+LUKeJMK4e6k2XnMkCYRABWal5AVPUznkHLWI8aTvrikqpsWirMoFbPa0pXbABQqsiFoRkq1GttfsMwJgJXgE1OSogbqZEJW/svIqHmeHzE2vAShZ7Ok63JEjR9Y85Qag8EooRAHIyBu/SeA0Bo/QjFn5+k8UNjFpsGp6mtoJKsddD81iB3Hd7PDhw2uOgioFbZEq4jbyKC1inUZMp6kiIQlFwFot1YG+eu4AbQUiSaGU0EbqZ5Uth3cDOPAZqgso4GSGANVOhGWt1ja14BllJAqURCigeloGi0DICYkEWalwWnx3ylIPHTq0VvnNEHJmpW7LNWIKj7WqEKFwGSUSF4xB5aMaCDnLlB5VCc6x7NPULd9H3z87ePDgGmBR5IznPLCFIQMTBHIARs74jpwxHSEJgxZmNGqXniJIdTfWZiV1E8avAhf4LpwJCgos+CgNHUuOpAGC0XjmSo5yCXnBArNZcsRwWtlicBPn553JVAeQlepWWvHs7rvvXkMyvwgUygkl8OkDDJRgo1CbQ+0IzWA9bY7Hg+SATYSKKdBKRdsJY42qwlngzQ4cOOD+TYMjg6WgpZIHKMD+CbRgAmAiMJ4jr6UaSYR7nBPKAWSlNebwoJCVbUvgHIVVAjJYCsZvBGbHBKgeYqFRtSMwnqOIpXKqA9buSAr8AaWzLJaN7RDIclud7d+/v/Y3DYRYqBc+IWmggOpBcEagAyyXgDiOAhaLqB0LMlfysMYUbStQecGb7du3z/ObBoo+4kJOngPQiMJZUMHQOZQPieNIAweJ28BzPLBLDb7szzMMwMuvbT4GsNrTwI0Ux52RdQeI1MBiyal80LriEGSpHaqGFlhcLMconKZ6FniT2V133bWmXRzNmpCLG1yHFa4FiEY/RQCMrFsuIsHksFVzfZL9E+xWUj3S1peW2gHX4E86kFE2aQJX5U0AW2hj6Ky4Tls31c/qA9eJW8/YU0Er1Uxbn91xxx1rwFe0CayFWfCF4WIel6BWC/dVQEeO5EGL8zx2C/VxcOUWWixzwEvbsokDF9/lajfbu3fvWjA7Rb7XptqBVwGdAGu2qsVy1BpAT58GkVK/M2FTEgW2FMJAKX3OQQyoqd8GcJ5f3GtfUTKsUspctRoegfZJXlsdAToVQDDJIG8sZ2SoJMVjiiKS1lfCVCgj17cSy8327Nmz5vmdgmVzFXCYJw7ZHrDOWui0LBVeBvoISQ6Um5fAZEKyV8162ay2BI2z2Nntt9++BvxwAv4zC0b8RxXt4e1bQMfN1WBZhcdSQU31NOsswXEo3mDZgrNUxSVw3r+AiVxM7mQ2hnAM6AjIcmst14QRAU7JaMV2CzBE1Yxl0ix2duutt8KPtjx/6wO5cJsEYXPoGikeeW0WtVgh+2QBY8awCsfZJzJmtnv3bvhvi2gxFfhj6BbwjA5dALQWIFYDp8R9HghLSFglM+CVkovTwEV+fe8BEsxmWThGgpGQGyEAomm9EvgO4DzxHZK1khXTMeCRsiyOne3atWvN+1ceHUAS+nWhIGzN+zWAUaV0wOcBjoySi6l+RoJhJRaltXoBPGWpt9xyy1qDHxe7wQrCMhgHqFZ4P05LNuGztpGU1Wm9sNVyc3KASapV7hOBbgkcWtoIgDUJ2KsKm2GhJqgV29TAh1q1GetpQGlgCpaqtpXJgGSboOpNZjfddNOaNzuNFIQ9F2sk2FBLRWNDb1sNcJAda+MEGAfjtbbyc3IKxqjiatKwc+dOTx0O/uUTqIKI/WmwjQKdYa0wVDUQCsCFxnN9DDxqbMeAJWW0K1+4LKA7DZznD8EYv4Zivz6uXVzkwqOqUwmde7uWfZbSguBplgslGwiczGMrBLrJbMeOHWvGH3kxSyHOHyZLCqIpmxseECwYsJEgrAUuqoYlWIMbXwKKSxIE++WThg445C9EGiASYKEkFYcrLzZiua3gC8PkBc6K3xB1Q8dosEpAcZkpB11a/e8rJ7Pt27erj7aMmERUMC5eE+I7AkofLWCrmh/4vDXbIMDBMWFQCYkrNxnqZ9XdhnW4G2+80Xy0hagakrVKqqJ9eVO7sB5lGkHdXOqJzGH0QXMi4HHAaIrmgU6J6SYrwAWhm6By77RkL2xIMgK9N7JlrxoiJRkveFVgSucEhE5UvNm2bdvWHFBNFIuESiooPFG1QsCoULEz8o4ocAQ8y34tuBzQrZRC8jiOjh8/nk6zc+r/z11ZOU0X288MdfW3GKeNR7ZDtt+Md2Sod3trnKcfbc/XZ1u3bl2rUTKv6nHxmrOttRJSo/iPez9TygdZuDCePA4UVcClpW7ZssWsw1UC6I5BUKtsCZkHkrMFwPJRUgRW9FxocHne6dixY7BlCu0uWy0Guy1c26nDJmssOGTX0raBd3g4sq3DkiGbFvqXy3T06FEvaC4YAzGgJ47zwOaBLBI7hsBrDGkIYC90IHwskHTvvfe2BM01RhnbGlAXZPrwJuC1Aq0ZsMhYbQyqhnTkyBH2oiMXFLRVeDvryjhhq1VIWDWRvgiU2mcbA0LP3MExEzp8+LAEWhSYKGDNgDZgjULWBDwAiqhamTGrZ64I0AjkdOjQoc0CzWvJ7n2C4Hph9qpqC/Xzqp1Xeb1KacZ30lx08OBBTzzGWe8ZAzL6Oa19RPZb2eYFGk7UQfhqoKtSUDpw4EAKwtVayaxtq+fxzOdIeFq1jQ5fC5gqtj0F3P79+01LBS5sRPkicDaf0wNypL9mG0AxzV2BAaIZilSCulygffv2aaBF4IKgAKGqBawa4OBYuD8IpKU6Vhxowe3Z3gJwZZXuvPPOwSdFL6J2woyLz4LQAKoobB6wPRfbKXx+OJ0qGLXcKICDjWjv3r1JUSA3GA5AQ3M0AncUuKPzOeCLgtgabLdy9kNoz549qD3WwBVSP5SQRoDVgB+9SapABKDcFAA1a6XbbrstecGKXvwoXK1hawlHlYSOB2j1vlGovdvS7t27UxCsZuqnnawW4IwJz2jyOp5CjgIjCiHt2rUrGTBE1C+ihi64xlBL9CYAb4im+2kMpsuOKyx/aKk333xzQq6LF6wgTC0gbg14I37bjmsA4Oj74uagnTt3Ju3COxWvOUwVtu66sNqFaNBnnoda8IOqGQUyPCft2LEjARdycEBBkDwgtwLbY8lR+w6NbQFnEEg3MA2gPGWp27dvFy0VuYgBcAbrFfDUwB4+hkqF9oQKLWE1D9Ph82HVpm3btiUGoJX1ADRhgAWgx1TOFvcMrCYN4G5yY7SAMgDihLZu3ZpQyKJQIZCAYGwKTBWKOwrQIwAeOs7IZ6ItW7akFgBFoWoEdgSUFiobmWOzIN4sMFct9YYbbkhRoCoAgiGKXrwoOC1vJnCb6jHei98AZhecK0nD9ddfn1rAUwNLDTAj3BwhKz8btovcTCPAqX4uuu6665ITnBAoHjBaw1GhqKO0NT4084IjcDrV1QVtvk7XXntt8gDSAhK5GT/JFTdGs5toM+cMtoUBdbaJx0nXXHNNsihwXPTQhfdeqKCyeu7oqpuvdmztMQehrwZXQihvpKuvvjq1ACNywYMqWq2650p7i2MKwO8F3QUwXXXVVSkKReTEBpQ0Op3Y7lDm6DbqXJu5D0/7GGJAV155ZUKvbOBkjdEn3X3anRZR6SZ9I88XUZ3WN5eKTdlBV1xxRQIPwDoprhMKqqqmrLXbuvtqtq3sa3r+wL4xboIJXX755anFyUb6AQUdu3+Td1/VXzV35Y5rb8LTlnrZZZelyOdT5BUdo90hLcdYqtx8jqA7ND9ea46K/jAjdOmllybr5KEnGTnRqN16xrWcC7HkET/X6PtDrk9wDHRT0SWXXJK8B++x0OBYaJxn7CbPCQ89F44HvZbcOLr44otThZ2dreMR+zonxm/y3OHx0li66KKLEhIvgPJcs91Zs6/GnzGyr7Pm80XOu7YNXXjhhVVZZysbHWn78La122/msZ8F+xa3pwsuuACOQxwkn4tzJefdumlznY3nHZ2Hzj///OTcce2dM8r8Y859lsx/Lp/35fx03nnnjSKdY/87S/b//7rv8P5pNpuN/cHHvnP+/ezn0Gen6XR6Lp/UTbvTN/WAz2Gg6f/xgv37b/P+/Rc9tQLU56i9YgAAAABJRU5ErkJggg==",
	[2] = "iVBORw0KGgoAAAANSUhEUgAAAJ8AAAAKCAYAAACqsIwQAAAATUlEQVR42u3WsQ3AIAxFQZNpvP8MHsJDsAP01FGQorsS/fIJGFW14pCZ51F0d9jZvbl7Ai4RH+JDfPCZMedcPsd2N3ZuPjy7iA/Ex/9t2xdkIVYgnUkAAAAASUVORK5CYII=",
	[3] = "iVBORw0KGgoAAAANSUhEUgAAAAoAAACcCAYAAABGDTrjAAABoElEQVR42tXZwWeCYRwH8OdtjMaIDjFih4gdxhgdIjqMiA4jdojoPxtjhzFih4gOER0ixg4RHSKiwxiNkXfvf7BPLLPX+3tOH8/D9/D8nvd5oziE5P35ieKQVphVmFdYVHilsKzwRmFD4Z3CDsFUCCdB6p/AdJBK4nnUHLsK+wpHCqcKZwqXCjcKtwZ3ITb4oXCtcKHwTeFE4VBhT+GzwgeEqW0ySB0AfiaD1O8vHbU1x6bCusKqwpLCS4UFhWcKMwqPFYYjhacKcwrPFV4ovFZYUVhTeKuwhTsFduEEWhfeZ8Y/g1G41xyfFL4oHCgcK3xVOFe4Uviu8Eth/KXwXeFK4Vzhq8KxwoHCF4VPCu/1o8Ia8T+Bdk5J4mlpjrcKaworCq8VXig8V5hTeKrwCA8fMd5TZBSeKSwovFRYUlhVWFfYVNhGmMIufAiIh5QDLB09aI7PCnsKhwonCt8ULhSuFX4o3CmMtwo3CpcKZwqnCkcK+wq7Ch9xA8AunEC8Ldhjxj+DUdzRHO8UNhTeKCwrvFJYVJhXmFWY5j8VBr8B5fjekjot/SUAAAAASUVORK5CYII=",
	[4] = "iVBORw0KGgoAAAANSUhEUgAAAEcAAAAkCAYAAADb0CfrAAAAdElEQVR42u3WsQnAMAxEUTnTaP8ZPISG0A5Ob5IuBELeleaqj0/8MedcsSUz96eoqvhb7wi5DTjggPN4Rncvx/e65+eYFTjgvHqQGTJDNitwwGHIDNmswAFHGDJDNitwwGHIDNmswAFHGDJDNitwwGHIn+2dODrEeRDGHZgAAAAASUVORK5CYII=",
}

local function DecodeBase64(data)
	-- executors ship this natively and it is far quicker on the 7KB one
	local native = (crypt and crypt.base64decode)
		or (crypt and crypt.base64 and crypt.base64.decode)
		or base64_decode
		or base64decode
	if native then
		local ok, out = pcall(native, data)
		if ok and type(out) == "string" and #out > 0 then
			return out
		end
	end

	local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local lookup = {}
	for i = 1, 64 do
		lookup[chars:sub(i, i)] = i - 1
	end

	local out, bits, count = {}, 0, 0
	for i = 1, #data do
		local c = data:sub(i, i)
		local v = lookup[c]
		if v then
			bits = bits * 64 + v
			count = count + 6
			if count >= 8 then
				count = count - 8
				local byte = math.floor(bits / 2 ^ count)
				bits = bits - byte * 2 ^ count
				out[#out + 1] = string.char(byte)
			end
		end
	end
	return table.concat(out)
end

local BBOT_IMAGES = {}
MultiThreadList({
	function()
		BBOT_IMAGES[1] = DecodeBase64(BBOT_EMBEDDED[1])
	end,
	function()
		BBOT_IMAGES[2] = DecodeBase64(BBOT_EMBEDDED[2])
	end,
	function()
		BBOT_IMAGES[3] = DecodeBase64(BBOT_EMBEDDED[3])
	end,
	function()
		BBOT_IMAGES[4] = DecodeBase64(BBOT_EMBEDDED[4])
	end,
	function()
		BBOT_IMAGES[5] = ""
	end,
	function()
		BBOT_IMAGES[6] = ""
	end,
})

-- MULTITHREAD DAT LOADING SO FAST!!!!
local loaded = {}
do
	local function Loopy_Image_Checky()
		for i = 1, 6 do
			local v = BBOT_IMAGES[i]
			if v == nil then
				return true
			elseif not loaded[i] then
				loaded[i] = true
			end
		end
		return false
	end
	while Loopy_Image_Checky() do
		wait(0)
	end
end

loadstart = tick()

-- nate i miss u D:
-- im back
local NETWORK = game:service("NetworkClient")
local NETWORK_SETTINGS = settings().Network
NETWORK:SetOutgoingKBPSLimit(0)

setfpscap(maxfps or 144)

if not isfolder("MM2Hub") then
	makefolder("MM2Hub")
	if not isfile("MM2Hub/relations.bb") then
		writefile("MM2Hub/relations.bb", "bb:{{friends:}{priority:}")
	end
else
	if not isfile("MM2Hub/relations.bb") then
		writefile("MM2Hub/relations.bb", "bb:{{friends:}{priority:}")
	end
	writefile("MM2Hub/debuglog.bb", "")
end

if not isfolder("MM2Hub/" .. menu.game) then
	makefolder("MM2Hub/" .. menu.game)
end

local configs = {}

local function GetConfigs()
	local result = {}
	local directory = "MM2Hub\\" .. menu.game
	for k, v in pairs(listfiles(directory)) do
		local clipped = v:sub(#directory + 2)
		if clipped:sub(#clipped - 2) == ".bb" then
			clipped = clipped:sub(0, #clipped - 3)
			result[k] = clipped
			configs[k] = v
		end
	end
	if #result <= 0 then
		writefile("MM2Hub/" .. menu.game .. "/Default.bb", "")
	end
	return result
end

local Players = game:GetService("Players")
local stats = game:GetService("Stats")

local function UnpackRelations()
	local str = isfile("MM2Hub/relations.bb") and readfile("MM2Hub/relations.bb") or nil
	local final = {
		friends = {},
		priority = {},
	}
	if str then
		if str:find("bb:{{") then
			writefile("MM2Hub/relations.bb", "friends:\npriority:")
			return
		end

		local friends, frend = str:find("friends:")
		local priority, priend = str:find("\npriority:")
		local friendslist = str:sub(frend + 1, priority - 1)
		local prioritylist = str:sub(priend + 1)
		for i in friendslist:gmatch("[^,]+") do
			if not table.find(final.friends, i) then
				table.insert(final.friends, i)
			end
		end
		for i in prioritylist:gmatch("[^,]+") do
			if not table.find(final.priority, i) then
				table.insert(final.priority, i)
			end
		end
	end
	if not menu then
		repeat
			game.RunService.Heartbeat:Wait()
		until menu
	end
	menu.friends = final.friends
	if not table.find(menu.friends, Players.LocalPlayer.Name) then
		table.insert(menu.friends, Players.LocalPlayer.Name)
	end
	menu.priority = final.priority
end

local function WriteRelations()
	local str = "friends:"

	for k, v in next, menu.friends do
		local playerobj
		local userid
		local pass, ret = pcall(function()
			playerobj = Players[v]
		end)

		if not pass then
			local newpass, newret = pcall(function()
				userid = v
			end)
		end

		if userid then
			str ..= tostring(userid) .. ","
		else
			str ..= tostring(playerobj.Name) .. ","
		end
	end

	str ..= "\npriority:"

	for k, v in next, menu.priority do
		local playerobj
		local userid
		local pass, ret = pcall(function()
			playerobj = Players[v]
		end)

		if not pass then
			local newpass, newret = pcall(function()
				userid = v
			end)
		end

		if userid then
			str ..= tostring(userid) .. ","
		else
			str ..= tostring(playerobj.Name) .. ","
		end
	end

	writefile("MM2Hub/relations.bb", str)
end
CreateThread(function()
	if (not menu or not menu.GetVal) then
		repeat
			game.RunService.Heartbeat:Wait()
		until (menu and menu.GetVal)
	end
	wait(2)
	UnpackRelations()
	WriteRelations()
end)

local LOCAL_PLAYER = Players.LocalPlayer
local REAL_MOUSE = LOCAL_PLAYER:GetMouse()
local TEAMS = game:GetService("Teams")
local INPUT_SERVICE = game:GetService("UserInputService")
local GUI_SERVICE = game:GetService("GuiService")

-- --------------------------------------------------------------------------
-- Pointer. Fixes the cursor sitting away from the real one.
--
-- This whole file works in "screen space minus 36": every hit test and the
-- drawn cursor add a literal 36 back to get screen coordinates. 36 is the GUI
-- inset at 100% display scale and nowhere else -- GetGuiInset reports 58 on a
-- scaled display, so the drawn cursor floated 22px above the pointer and every
-- button hit a box 22px off. Rather than chase the literal through 33 call
-- sites, the pointer itself now reports GetMouseLocation (true screen space)
-- minus that same 36, so every existing "+ 36" lands exactly right at any
-- inset, scale or resolution. GetMouseLocation also follows touch, so this is
-- what makes the menu usable with a finger.
-- --------------------------------------------------------------------------
local MENU_SPACE_OFFSET = 36

local mouseCache -- one engine read per frame (and per input event), not one per hit test
local function mouseLocation()
	local location = mouseCache
	if not location then
		location = INPUT_SERVICE:GetMouseLocation()
		mouseCache = location
	end
	return location
end

local LOCAL_MOUSE = setmetatable({}, {
	__index = function(_, key)
		if key == "x" or key == "X" then
			return mouseLocation().X
		elseif key == "y" or key == "Y" then
			return mouseLocation().Y - MENU_SPACE_OFFSET
		end
		return REAL_MOUSE[key]
	end,
	__newindex = function(_, key, value)
		REAL_MOUSE[key] = value
	end,
})

-- Platform. Re-read live rather than cached once: a tablet can gain a mouse and
-- a laptop can gain a touchscreen without the script reloading.
local Platform = {}

function Platform.hasMouse()
	return INPUT_SERVICE.MouseEnabled
end
local GAME_SETTINGS = UserSettings():GetService("UserGameSettings")
local CACHED_VEC3 = Vector3.new()
local Camera = workspace.CurrentCamera
local SCREEN_SIZE = Camera.ViewportSize
local ButtonPressed = event.new("bb_buttonpressed")
local TogglePressed = event.new("bb_togglepressed")
local MouseMoved = event.new("bb_mousemoved")

menu.x = math.floor((SCREEN_SIZE.x / 2) - (menu.w / 2))
menu.y = math.floor((SCREEN_SIZE.y / 2) - (menu.h / 2))
if state_in then
	menu.x, menu.y, menu.activetab = state_in.x, state_in.y, state_in.tab
end

local Lerp = function(delta, from, to) -- wtf why were these globals thats so exploitable!
	if (delta > 1) then
		return to
	end
	if (delta < 0) then
		return from
	end
	return from + (to - from) * delta
end

local ColorRange = function(value, ranges) -- ty tony for dis function u a homie
	if value <= ranges[1].start then
		return ranges[1].color
	end
	if value >= ranges[#ranges].start then
		return ranges[#ranges].color
	end

	local selected = #ranges
	for i = 1, #ranges - 1 do
		if value < ranges[i + 1].start then
			selected = i
			break
		end
	end
	local minColor = ranges[selected]
	local maxColor = ranges[selected + 1]
	local lerpValue = (value - minColor.start) / (maxColor.start - minColor.start)
	return Color3.new(
		Lerp(lerpValue, minColor.color.r, maxColor.color.r),
		Lerp(lerpValue, minColor.color.g, maxColor.color.g),
		Lerp(lerpValue, minColor.color.b, maxColor.color.b)
	)
end

local bVector2 = {}
do -- vector functions
	function bVector2:getRotate(Vec, Rads)
		local vec = Vec.Unit
		--x2 = cos β x1 − sin β y1
		--y2 = sin β x1 + cos β y1
		local sin = math.sin(Rads)
		local cos = math.cos(Rads)
		local x = (cos * vec.x) - (sin * vec.y)
		local y = (sin * vec.x) + (cos * vec.y)

		return Vector2.new(x, y).Unit * Vec.Magnitude
	end
end
local bColor = {}
do -- color functions
	function bColor:Mult(col, mult)
		return Color3.new(col.R * mult, col.G * mult, col.B * mult)
	end
	function bColor:Add(col, num)
		return Color3.new(col.R + num, col.G + num, col.B + num)
	end
end
local function string_cut(s1, num)
	return num == 0 and s1 or string.sub(s1, 1, num)
end

local textBoxLetters = {
	"A",
	"B",
	"C",
	"D",
	"E",
	"F",
	"G",
	"H",
	"I",
	"J",
	"K",
	"L",
	"M",
	"N",
	"O",
	"P",
	"Q",
	"R",
	"S",
	"T",
	"U",
	"V",
	"W",
	"X",
	"Y",
	"Z",
}

local keyNames = {
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
	Zero = "0",
	LeftBracket = "[",
	RightBracket = "]",
	Semicolon = ";",
	BackSlash = "\\",
	Slash = "/",
	Minus = "-",
	Equals = "=",
	Return = "Enter",
	Backquote = "`",
	CapsLock = "Caps",
	LeftShift = "LShift",
	RightShift = "RShift",
	LeftControl = "LCtrl",
	RightControl = "RCtrl",
	LeftAlt = "LAlt",
	RightAlt = "RAlt",
	Backspace = "Back",
	Plus = "+",
	Multiply = "x",
	PageUp = "PgUp",
	PageDown = "PgDown",
	Delete = "Del",
	Insert = "Ins",
	NumLock = "NumL",
	Comma = ",",
	Period = ".",
}
local colemak = {
	E = "F",
	R = "P",
	T = "G",
	Y = "J",
	U = "L",
	I = "U",
	O = "Y",
	P = ";",
	S = "R",
	D = "S",
	F = "T",
	G = "D",
	J = "N",
	K = "E",
	L = "I",
	[";"] = "O",
	N = "K",
}

local keymodifiernames = {
	["`"] = "~",
	["1"] = "!",
	["2"] = "@",
	["3"] = "#",
	["4"] = "$",
	["5"] = "%",
	["6"] = "^",
	["7"] = "&",
	["8"] = "*",
	["9"] = "(",
	["0"] = ")",
	["-"] = "_",
	["="] = "+",
	["["] = "{",
	["]"] = "}",
	["\\"] = "|",
	[";"] = ":",
	["'"] = '"',
	[","] = "<",
	["."] = ".",
	["/"] = "?",
}

local function KeyEnumToName(key) -- did this all in a function cuz why not
	if key == nil then
		return "None"
	end
	local _key = tostring(key) .. "."
	local _key = _key:gsub("%.", ",")
	local keyname = nil
	local looptime = 0
	for w in _key:gmatch("(.-),") do
		looptime = looptime + 1
		if looptime == 3 then
			keyname = w
		end
	end
	if string.match(keyname, "Keypad") then
		keyname = string.gsub(keyname, "Keypad", "")
	end

	if keyname == "Unknown" or key.Value == 27 then
		return "None"
	end

	if keyNames[keyname] then
		keyname = keyNames[keyname]
	end
	if Nate then
		return colemak[keyname] or keyname
	else
		return keyname
	end
end

local invalidfilekeys = {
	["\\"] = true,
	["/"] = true,
	[":"] = true,
	["*"] = true,
	["?"] = true,
	['"'] = true,
	["<"] = true,
	[">"] = true,
	["|"] = true,
}

local function KeyModifierToName(key, filename)
	if keymodifiernames[key] ~= nil then
		if filename then
			if invalidfilekeys[keymodifiernames[key]] then
				return ""
			else
				return keymodifiernames[key]
			end
		else
			return keymodifiernames[key]
		end
	else
		return ""
	end
end

local allrender = {}

local RGB = Color3.fromRGB
local Draw = {}

do
	function Draw:UnRender()
		for k, v in pairs(allrender) do
			for k1, v1 in pairs(v) do
				--warn(k1, v1)
				-- ANCHOR WHAT THE FUCK IS GOING ON WITH THIS WHY IS THIS ERRORING BECAUSE OF NUMBER
				if v1 and type(v1) ~= "number" and v1.__OBJECT_EXISTS then
					v1:Remove()
				else
					--rconsolewarn(tostring(k),tostring(v),tostring(k1),tostring(v1)) -- idfk why but this shit doesn't print anything out. might as well have it commented out though -nata april 1 21
				end
			end
		end
	end

	function Draw:OutlinedRect(visible, pos_x, pos_y, width, height, clr, tablename)
		local temptable = Drawing.new("Square")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Filled = false
		temptable.Thickness = 0
		temptable.Transparency = clr[4] / 255
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:FilledRect(visible, pos_x, pos_y, width, height, clr, tablename)
		local temptable = Drawing.new("Square")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Filled = true
		temptable.Thickness = 0
		temptable.Transparency = clr[4] / 255
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:Line(visible, thickness, start_x, start_y, end_x, end_y, clr, tablename)
		temptable = Drawing.new("Line")
		temptable.Visible = visible
		temptable.Thickness = thickness
		temptable.From = Vector2.new(start_x, start_y)
		temptable.To = Vector2.new(end_x, end_y)
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Transparency = clr[4] / 255
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:Image(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		local temptable = Drawing.new("Image")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Transparency = transparency
		temptable.Data = imagedata or placeholderImage
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:Text(text, font, visible, pos_x, pos_y, size, centered, clr, tablename)
		local temptable = Drawing.new("Text")
		temptable.Text = text
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = size
		temptable.Center = centered
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Transparency = clr[4] / 255
		temptable.Outline = false
		temptable.Font = font
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:OutlinedText(text, font, visible, pos_x, pos_y, size, centered, clr, clr2, tablename)
		local temptable = Drawing.new("Text")
		temptable.Text = text
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = size
		temptable.Center = centered
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Transparency = clr[4] / 255
		temptable.Outline = true
		temptable.OutlineColor = RGB(clr2[1], clr2[2], clr2[3])
		temptable.Font = font
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
		if tablename then
			table.insert(tablename, temptable)
		end
		return temptable
	end

	function Draw:Triangle(visible, filled, pa, pb, pc, clr, tablename)
		clr = clr or { 255, 255, 255, 1 }
		local temptable = Drawing.new("Triangle")
		temptable.Visible = visible
		temptable.Transparency = clr[4] or 1
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Thickness = 4.1
		if pa and pb and pc then
			temptable.PointA = Vector2.new(pa[1], pa[2])
			temptable.PointB = Vector2.new(pb[1], pb[2])
			temptable.PointC = Vector2.new(pc[1], pc[2])
		end
		temptable.Filled = filled
		table.insert(tablename, temptable)
		if tablename and not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:Circle(visible, pos_x, pos_y, size, thickness, sides, clr, tablename)
		local temptable = Drawing.new("Circle")
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Visible = visible
		temptable.Radius = size
		temptable.Thickness = thickness
		temptable.NumSides = sides
		temptable.Transparency = clr[4]
		temptable.Filled = false
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:FilledCircle(visible, pos_x, pos_y, size, thickness, sides, clr, tablename)
		local temptable = Drawing.new("Circle")
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Visible = visible
		temptable.Radius = size
		temptable.Thickness = thickness
		temptable.NumSides = sides
		temptable.Transparency = clr[4]
		temptable.Filled = true
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	--ANCHOR MENU ELEMENTS

	function Draw:MenuOutlinedRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:OutlinedRect(visible, pos_x + menu.x, pos_y + menu.y, width, height, clr, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

		if menu.log_multi ~= nil then
			table.insert(menu.mgrouptabz[menu.log_multi[1]][menu.log_multi[2]], tablename[#tablename])
		end
	end

	function Draw:MenuFilledRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:FilledRect(visible, pos_x + menu.x, pos_y + menu.y, width, height, clr, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

		if menu.log_multi ~= nil then
			table.insert(menu.mgrouptabz[menu.log_multi[1]][menu.log_multi[2]], tablename[#tablename])
		end
	end

	function Draw:MenuImage(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		Draw:Image(visible, imagedata, pos_x + menu.x, pos_y + menu.y, width, height, transparency, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

		if menu.log_multi ~= nil then
			table.insert(menu.mgrouptabz[menu.log_multi[1]][menu.log_multi[2]], tablename[#tablename])
		end
	end

	function Draw:MenuBigText(text, visible, centered, pos_x, pos_y, tablename)
		local text = Draw:OutlinedText(
			text,
			2,
			visible,
			pos_x + menu.x,
			pos_y + menu.y,
			13,
			centered,
			{ 255, 255, 255, 255 },
			{ 0, 0, 0 },
			tablename
		)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

		if menu.log_multi ~= nil then
			table.insert(menu.mgrouptabz[menu.log_multi[1]][menu.log_multi[2]], tablename[#tablename])
		end

		return text
	end

	function Draw:CoolBox(name, x, y, width, height, tab)
		Draw:MenuOutlinedRect(true, x, y, width, height, { 0, 0, 0, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, width - 2, height - 2, { 20, 20, 20, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 2, y + 2, width - 3, 1, A(255), tab)
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 3, width - 3, 1, { 87, 32, 123, 255 }, tab)
		table.insert(menu.clrs.dark, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 4, width - 3, 1, { 20, 20, 20, 255 }, tab)

		for i = 0, 7 do
			Draw:MenuFilledRect(true, x + 2, y + 5 + (i * 2), width - 4, 2, { 45, 45, 45, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelMid }, [2] = { start = 7, color = THEME.panelBody } }
			)
		end

		Draw:MenuBigText(name, true, false, x + 6, y + 5, tab)
	end

	function Draw:CoolMultiBox(names, x, y, width, height, tab)
		Draw:MenuOutlinedRect(true, x, y, width, height, { 0, 0, 0, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, width - 2, height - 2, { 20, 20, 20, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 2, y + 2, width - 3, 1, A(255), tab)
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 3, width - 3, 1, { 87, 32, 123, 255 }, tab)
		table.insert(menu.clrs.dark, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 4, width - 3, 1, { 20, 20, 20, 255 }, tab)

		--{35, 35, 35, 255}

		Draw:MenuFilledRect(true, x + 2, y + 5, width - 4, 18, { 30, 30, 30, 255 }, tab)
		Draw:MenuFilledRect(true, x + 2, y + 21, width - 4, 2, { 20, 20, 20, 255 }, tab)

		local selected = {}
		for i = 0, 8 do
			Draw:MenuFilledRect(true, x + 2, y + 5 + (i * 2), width - 159, 2, { 45, 45, 45, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 8, color = THEME.panelBody } }
			)
			table.insert(selected, { postable = #menu.postable, drawn = tab[#tab] })
		end

		local length = 2
		local selected_pos = {}
		local click_pos = {}
		local nametext = {}
		for i, v in ipairs(names) do
			Draw:MenuBigText(v, true, false, x + 4 + length, y + 5, tab)
			if i == 1 then
				tab[#tab].Color = RGB(255, 255, 255)
			else
				tab[#tab].Color = THEME.text
			end
			table.insert(nametext, tab[#tab])

			Draw:MenuFilledRect(true, x + length + tab[#tab].TextBounds.X + 8, y + 5, 2, 16, { 20, 20, 20, 255 }, tab)
			table.insert(selected_pos, { pos = x + length, length = tab[#tab - 1].TextBounds.X + 8 })
			table.insert(click_pos, {
				x = x + length,
				y = y + 5,
				width = tab[#tab - 1].TextBounds.X + 8,
				height = 18,
				name = v,
				num = i,
			})
			length += tab[#tab - 1].TextBounds.X + 10
		end

		local settab = 1
		for k, v in pairs(selected) do
			menu.postable[v.postable][2] = selected_pos[settab].pos
			v.drawn.Size = Vector2.new(selected_pos[settab].length, 2)
		end

		return { bar = selected, barpos = selected_pos, click_pos = click_pos, nametext = nametext }

		--Draw:MenuBigText(str, true, false, x + 6, y + 5, tab)
	end

	function Draw:Toggle(name, value, unsafe, x, y, tab)
		Draw:MenuOutlinedRect(true, x, y, 12, 12, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, 10, 10, { 0, 0, 0, 255 }, tab)

		local temptable = {}
		for i = 0, 3 do
			Draw:MenuFilledRect(true, x + 2, y + 2 + (i * 2), 8, 2, { 0, 0, 0, 255 }, tab)
			table.insert(temptable, tab[#tab])
			if value then
				tab[#tab].Color = ColorRange(i, {
					[1] = { start = 0, color = RGB(menu.mc[1], menu.mc[2], menu.mc[3]) },
					[2] = { start = 3, color = RGB(menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40) },
				})
			else
				tab[#tab].Color = ColorRange(i, {
					[1] = { start = 0, color = THEME.panelTop },
					[2] = { start = 3, color = THEME.panelDeep },
				})
			end
		end

		Draw:MenuBigText(name, true, false, x + 16, y - 1, tab)
		if unsafe == true then
			tab[#tab].Color = THEME.textDim
		end
		table.insert(temptable, tab[#tab])
		return temptable
	end

	function Draw:Keybind(key, x, y, tab)
		local temptable = {}
		Draw:MenuFilledRect(true, x, y, 44, 16, { 25, 25, 25, 255 }, tab)
		Draw:MenuBigText(KeyEnumToName(key), true, true, x + 22, y + 1, tab)
		table.insert(temptable, tab[#tab])
		Draw:MenuOutlinedRect(true, x, y, 44, 16, { 30, 30, 30, 255 }, tab)
		table.insert(temptable, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 1, y + 1, 42, 14, { 0, 0, 0, 255 }, tab)

		return temptable
	end

	function Draw:ColorPicker(color, x, y, tab)
		local temptable = {}

		Draw:MenuOutlinedRect(true, x, y, 28, 14, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, 26, 12, { 0, 0, 0, 255 }, tab)

		Draw:MenuFilledRect(true, x + 2, y + 2, 24, 10, { color[1], color[2], color[3], 255 }, tab)
		table.insert(temptable, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 2, 24, 10, { color[1] - 40, color[2] - 40, color[3] - 40, 255 }, tab)
		table.insert(temptable, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 3, y + 3, 22, 8, { color[1] - 40, color[2] - 40, color[3] - 40, 255 }, tab)
		table.insert(temptable, tab[#tab])

		return temptable
	end

	function Draw:Slider(name, stradd, value, minvalue, maxvalue, customvals, rounded, x, y, length, tab)
		Draw:MenuBigText(name, true, false, x, y - 3, tab)

		for i = 0, 3 do
			Draw:MenuFilledRect(true, x + 2, y + 14 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 3, color = THEME.panelDeep } }
			)
		end

		local temptable = {}
		for i = 0, 3 do
			Draw:MenuFilledRect(
				true,
				x + 2,
				y + 14 + (i * 2),
				(length - 4) * ((value - minvalue) / (maxvalue - minvalue)),
				2,
				{ 0, 0, 0, 255 },
				tab
			)
			table.insert(temptable, tab[#tab])
			tab[#tab].Color = ColorRange(i, {
				[1] = { start = 0, color = RGB(menu.mc[1], menu.mc[2], menu.mc[3]) },
				[2] = { start = 3, color = RGB(menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40) },
			})
		end
		Draw:MenuOutlinedRect(true, x, y + 12, length, 12, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 13, length - 2, 10, { 0, 0, 0, 255 }, tab)

		local textstr = ""

		if stradd == nil then
			stradd = ""
		end

		local decplaces = rounded and string.rep("0", math.log(1 / rounded) / math.log(10)) or 1
		if rounded and value == math.floor(value * decplaces) then
			textstr = tostring(value) .. "." .. decplaces .. stradd
		else
			textstr = tostring(value) .. stradd
		end

		Draw:MenuBigText(customvals[value] or textstr, true, true, x + (length * 0.5), y + 11, tab)
		table.insert(temptable, tab[#tab])
		table.insert(temptable, stradd)
		return temptable
	end

	function Draw:Dropbox(name, value, values, x, y, length, tab)
		local temptable = {}
		Draw:MenuBigText(name, true, false, x, y - 3, tab)

		for i = 0, 7 do
			Draw:MenuFilledRect(true, x + 2, y + 14 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 7, color = THEME.panelBody } }
			)
		end

		Draw:MenuOutlinedRect(true, x, y + 12, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 13, length - 2, 20, { 0, 0, 0, 255 }, tab)

		Draw:MenuBigText(tostring(values[value]), true, false, x + 6, y + 16, tab)
		table.insert(temptable, tab[#tab])

		Draw:MenuBigText("-", true, false, x - 17 + length, y + 16, tab)
		table.insert(temptable, tab[#tab])

		return temptable
	end

	function Draw:Combobox(name, values, x, y, length, tab)
		local temptable = {}
		Draw:MenuBigText(name, true, false, x, y - 3, tab)

		for i = 0, 7 do
			Draw:MenuFilledRect(true, x + 2, y + 14 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 7, color = THEME.panelBody } }
			)
		end

		Draw:MenuOutlinedRect(true, x, y + 12, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 13, length - 2, 20, { 0, 0, 0, 255 }, tab)
		local textthing = ""
		for k, v in pairs(values) do
			if v[2] then
				if textthing == "" then
					textthing = v[1]
				else
					textthing ..= ", " .. v[1]
				end
			end
		end
		if string.len(textthing) > 25 then
			textthing = string_cut(textthing, 25)
		end
		textthing = textthing ~= "" and textthing or "None"
		Draw:MenuBigText(textthing, true, false, x + 6, y + 16, tab)
		table.insert(temptable, tab[#tab])

		Draw:MenuBigText("...", true, false, x - 27 + length, y + 16, tab)
		table.insert(temptable, tab[#tab])

		return temptable
	end

	function Draw:Button(name, x, y, length, tab)
		local temptable = {}

		for i = 0, 8 do
			Draw:MenuFilledRect(true, x + 2, y + 2 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 8, color = THEME.panelBody } }
			)
			table.insert(temptable, tab[#tab])
		end

		Draw:MenuOutlinedRect(true, x, y, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, length - 2, 20, { 0, 0, 0, 255 }, tab)
		temptable.text = Draw:MenuBigText(name, true, true, x + math.floor(length * 0.5), y + 4, tab)

		return temptable
	end

	function Draw:List(name, x, y, length, maxamount, columns, tab)
		local temptable = { uparrow = {}, downarrow = {}, liststuff = { rows = {}, words = {} } }

		for i, v in ipairs(name) do
			Draw:MenuBigText(
				v,
				true,
				false,
				(math.floor(length / columns) * i) - math.floor(length / columns) + 30,
				y - 3,
				tab
			)
		end

		Draw:MenuOutlinedRect(true, x, y + 12, length, 22 * maxamount + 4, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 13, length - 2, 22 * maxamount + 2, { 0, 0, 0, 255 }, tab)

		Draw:MenuFilledRect(true, x + length - 7, y + 16, 1, 1, { menu.mc[1], menu.mc[2], menu.mc[3], 255 }, tab)
		table.insert(temptable.uparrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuFilledRect(true, x + length - 8, y + 17, 3, 1, { menu.mc[1], menu.mc[2], menu.mc[3], 255 }, tab)
		table.insert(temptable.uparrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuFilledRect(true, x + length - 9, y + 18, 5, 1, { menu.mc[1], menu.mc[2], menu.mc[3], 255 }, tab)
		table.insert(temptable.uparrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])

		Draw:MenuFilledRect(
			true,
			x + length - 7,
			y + 16 + (22 * maxamount + 4) - 9,
			1,
			1,
			{ menu.mc[1], menu.mc[2], menu.mc[3], 255 },
			tab
		)
		table.insert(temptable.downarrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuFilledRect(
			true,
			x + length - 8,
			y + 16 + (22 * maxamount + 4) - 10,
			3,
			1,
			{ menu.mc[1], menu.mc[2], menu.mc[3], 255 },
			tab
		)
		table.insert(temptable.downarrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuFilledRect(
			true,
			x + length - 9,
			y + 16 + (22 * maxamount + 4) - 11,
			5,
			1,
			{ menu.mc[1], menu.mc[2], menu.mc[3], 255 },
			tab
		)
		table.insert(temptable.downarrow, tab[#tab])
		table.insert(menu.clrs.norm, tab[#tab])

		for i = 1, maxamount do
			temptable.liststuff.rows[i] = {}
			if i ~= maxamount then
				Draw:MenuOutlinedRect(true, x + 4, (y + 13) + (22 * i), length - 8, 2, { 20, 20, 20, 255 }, tab)
				table.insert(temptable.liststuff.rows[i], tab[#tab])
			end

			if columns ~= nil then
				for i1 = 1, columns - 1 do
					Draw:MenuOutlinedRect(
						true,
						x + math.floor(length / columns) * i1,
						(y + 13) + (22 * i) - 18,
						2,
						16,
						{ 20, 20, 20, 255 },
						tab
					)
					table.insert(temptable.liststuff.rows[i], tab[#tab])
				end
			end

			temptable.liststuff.words[i] = {}
			if columns ~= nil then
				for i1 = 1, columns do
					Draw:MenuBigText(
						"",
						true,
						false,
						(x + math.floor(length / columns) * i1) - math.floor(length / columns) + 5,
						(y + 13) + (22 * i) - 16,
						tab
					)
					table.insert(temptable.liststuff.words[i], tab[#tab])
				end
			else
				Draw:MenuBigText("", true, false, x + 5, (y + 13) + (22 * i) - 16, tab)
				table.insert(temptable.liststuff.words[i], tab[#tab])
			end
		end

		return temptable
	end

	function Draw:ImageWithText(size, image, text, x, y, tab)
		local temptable = {}
		Draw:MenuOutlinedRect(true, x, y, size + 4, size + 4, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, size + 2, size + 2, { 0, 0, 0, 255 }, tab)
		Draw:MenuFilledRect(true, x + 2, y + 2, size, size, { 40, 40, 40, 255 }, tab)

		Draw:MenuBigText(text, true, false, x + size + 8, y, tab)
		table.insert(temptable, tab[#tab])

		Draw:MenuImage(true, BBOT_IMAGES[5], x + 2, y + 2, size, size, 1, tab)
		table.insert(temptable, tab[#tab])

		return temptable
	end

	function Draw:TextBox(name, text, x, y, length, tab)
		for i = 0, 8 do
			Draw:MenuFilledRect(true, x + 2, y + 2 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 8, color = THEME.panelBody } }
			)
		end

		Draw:MenuOutlinedRect(true, x, y, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, length - 2, 20, { 0, 0, 0, 255 }, tab)
		Draw:MenuBigText(text, true, false, x + 6, y + 4, tab)

		return tab[#tab]
	end
end

-- finish

local loadingthing = Draw:OutlinedText(
	"Loading...",
	2,
	true,
	math.floor(SCREEN_SIZE.x / 16),
	math.floor(SCREEN_SIZE.y / 16),
	13,
	true,
	{ 255, 50, 200, 255 },
	{ 0, 0, 0 }
)

function menu.Initialize(menutable)
	local bbmenu = {} -- this one is for the rendering n shi
	do
		Draw:MenuOutlinedRect(true, 0, 0, menu.w, menu.h, { 0, 0, 0, 255 }, bbmenu) -- first gradent or whatever
		Draw:MenuOutlinedRect(true, 1, 1, menu.w - 2, menu.h - 2, { 20, 20, 20, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 2, 2, menu.w - 3, 1, A(255), bbmenu)
		table.insert(menu.clrs.norm, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 2, 3, menu.w - 3, 1, { 87, 32, 123, 255 }, bbmenu)
		table.insert(menu.clrs.dark, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 2, 4, menu.w - 3, 1, { 20, 20, 20, 255 }, bbmenu)

		for i = 0, 19 do
			Draw:MenuFilledRect(true, 2, 5 + i, menu.w - 4, 1, { 20, 20, 20, 255 }, bbmenu)
			bbmenu[6 + i].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 20, color = THEME.panelBody } }
			)
		end
		Draw:MenuFilledRect(true, 2, 25, menu.w - 4, menu.h - 27, { 35, 35, 35, 255 }, bbmenu)

		Draw:MenuBigText(MenuName or THEME.name, true, false, 6, 6, bbmenu)

		Draw:MenuOutlinedRect(true, 8, 22, menu.w - 16, menu.h - 30, { 0, 0, 0, 255 }, bbmenu) -- all this shit does the 2nd gradent
		Draw:MenuOutlinedRect(true, 9, 23, menu.w - 18, menu.h - 32, { 20, 20, 20, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 10, 24, menu.w - 19, 1, A(255), bbmenu)
		table.insert(menu.clrs.norm, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 10, 25, menu.w - 19, 1, { 87, 32, 123, 255 }, bbmenu)
		table.insert(menu.clrs.dark, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 10, 26, menu.w - 19, 1, { 20, 20, 20, 255 }, bbmenu)

		for i = 0, 14 do
			Draw:MenuFilledRect(true, 10, 27 + (i * 2), menu.w - 20, 2, { 45, 45, 45, 255 }, bbmenu)
			bbmenu[#bbmenu].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = THEME.panelTop }, [2] = { start = 15, color = THEME.panelBody } }
			)
		end
		Draw:MenuFilledRect(true, 10, 57, menu.w - 20, menu.h - 67, { 35, 35, 35, 255 }, bbmenu)
	end
	-- ok now the cool part :D
	--ANCHOR menu stuffz

	local tabz = {}
	for i = 1, #menutable do
		tabz[i] = {}
	end

	local tabs = {} -- i like tabby catz 🐱🐱🐱

	menu.multigroups = {}

	for k, v in pairs(menutable) do
		Draw:MenuFilledRect(
			true,
			10 + ((k - 1) * ((menu.w - 20) / #menutable)),
			27,
			((menu.w - 20) / #menutable),
			32,
			{ 30, 30, 30, 255 },
			bbmenu
		)
		Draw:MenuOutlinedRect(
			true,
			10 + ((k - 1) * ((menu.w - 20) / #menutable)),
			27,
			((menu.w - 20) / #menutable),
			32,
			{ 20, 20, 20, 255 },
			bbmenu
		)
		Draw:MenuBigText(
			v.name,
			true,
			true,
			math.floor(10 + ((k - 1) * ((menu.w - 20) / #menutable)) + (((menu.w - 20) / #menutable) * 0.5)),
			35,
			bbmenu
		)
		table.insert(tabs, { bbmenu[#bbmenu - 2], bbmenu[#bbmenu - 1], bbmenu[#bbmenu] })
		table.insert(menu.tabnames, v.name)

		menu.options[v.name] = {}
		menu.multigroups[v.name] = {}
		menu.mgrouptabz[v.name] = {}

		local y_offies = { left = 66, right = 66 }
		if v.content ~= nil then
			for k1, v1 in pairs(v.content) do
				if v1.autopos ~= nil then
					v1.width = menu.columns.width
					if v1.autopos == "left" then
						v1.x = menu.columns.left
						v1.y = y_offies.left
					elseif v1.autopos == "right" then
						v1.x = menu.columns.right
						v1.y = y_offies.right
					end
				end

				local groups = {}

				if type(v1.name) == "table" then
					groups = v1.name
				else
					table.insert(groups, v1.name)
				end

				local y_pos = 24

				for g_ind, g_name in ipairs(groups) do
					menu.options[v.name][g_name] = {}
					if type(v1.name) == "table" then
						menu.mgrouptabz[v.name][g_name] = {}
						menu.log_multi = { v.name, g_name }
					end

					local content = nil
					if type(v1.name) == "table" then
						y_pos = 28
						content = v1[g_ind].content
					else
						y_pos = 24
						content = v1.content
					end

					if content ~= nil then
						for k2, v2 in pairs(content) do
							if v2.type == "toggle" then
								menu.options[v.name][g_name][v2.name] = {}
								local unsafe = false
								if v2.unsafe then
									unsafe = true
								end
								menu.options[v.name][g_name][v2.name][4] = Draw:Toggle(v2.name, v2.value, unsafe, v1.x + 8, v1.y + y_pos, tabz[k])
								menu.options[v.name][g_name][v2.name][1] = v2.value
								menu.options[v.name][g_name][v2.name][7] = v2.value
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1 }
								menu.options[v.name][g_name][v2.name][6] = unsafe
								menu.options[v.name][g_name][v2.name].tooltip = v2.tooltip or nil
								if v2.extra ~= nil then
									if v2.extra.type == "keybind" then
										menu.options[v.name][g_name][v2.name][5] = {}
										menu.options[v.name][g_name][v2.name][5][4] = Draw:Keybind(
											v2.extra.key,
											v1.x + v1.width - 52,
											y_pos + v1.y - 2,
											tabz[k]
										)
										menu.options[v.name][g_name][v2.name][5][1] = v2.extra.key
										menu.options[v.name][g_name][v2.name][5][2] = v2.extra.type
										menu.options[v.name][g_name][v2.name][5][3] = { v1.x + v1.width - 52, y_pos + v1.y - 2 }
										menu.options[v.name][g_name][v2.name][5][5] = false
										menu.options[v.name][g_name][v2.name][5].toggletype = v2.extra.toggletype == nil and 1 or v2.extra.toggletype
										menu.options[v.name][g_name][v2.name][5].relvalue = false
										menu.options[v.name][g_name][v2.name][5].lastvalue = false
										local event = event.new(("%s %s %s"):format(v.name, g_name, v2.name))
										event:connect(function(newval) 
											if menu:GetVal("Visuals", "Keybinds" ,"Log Keybinds") then 
												CreateNotification(("%s %s %s has been set to %s"):format(v.name, g_name, v2.name, newval and "true" or "false")) 
											end 
										end)
										menu.options[v.name][g_name][v2.name][5].event = event
										menu.options[v.name][g_name][v2.name][5].bind = table.insert(menu.keybinds, {
												menu.options[v.name][g_name][v2.name],
												tostring(v2.name),
												tostring(g_name),
												tostring(v.name),
											})
									elseif v2.extra.type == "single colorpicker" then
										menu.options[v.name][g_name][v2.name][5] = {}
										menu.options[v.name][g_name][v2.name][5][4] = Draw:ColorPicker(
											v2.extra.color,
											v1.x + v1.width - 38,
											y_pos + v1.y - 1,
											tabz[k]
										)
										menu.options[v.name][g_name][v2.name][5][1] = v2.extra.color
										menu.options[v.name][g_name][v2.name][5][2] = v2.extra.type
										menu.options[v.name][g_name][v2.name][5][3] = { v1.x + v1.width - 38, y_pos + v1.y - 1 }
										menu.options[v.name][g_name][v2.name][5][5] = false
										menu.options[v.name][g_name][v2.name][5][6] = v2.extra.name
									elseif v2.extra.type == "double colorpicker" then
										menu.options[v.name][g_name][v2.name][5] = {}
										menu.options[v.name][g_name][v2.name][5][1] = {}
										menu.options[v.name][g_name][v2.name][5][1][1] = {}
										menu.options[v.name][g_name][v2.name][5][1][2] = {}
										menu.options[v.name][g_name][v2.name][5][2] = v2.extra.type
										for i = 1, 2 do
											menu.options[v.name][g_name][v2.name][5][1][i][4] = Draw:ColorPicker(
												v2.extra.color[i],
												v1.x + v1.width - 38 - ((i - 1) * 34),
												y_pos + v1.y - 1,
												tabz[k]
											)
											menu.options[v.name][g_name][v2.name][5][1][i][1] = v2.extra.color[i]
											menu.options[v.name][g_name][v2.name][5][1][i][3] = { v1.x + v1.width - 38 - ((i - 1) * 34), y_pos + v1.y - 1 }
											menu.options[v.name][g_name][v2.name][5][1][i][5] = false
											menu.options[v.name][g_name][v2.name][5][1][i][6] = v2.extra.name[i]
										end
									end
								end
								y_pos += 18
							elseif v2.type == "slider" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][4] = Draw:Slider(
									v2.name,
									v2.stradd,
									v2.value,
									v2.minvalue,
									v2.maxvalue,
									v2.custom or {},
									v2.decimal,
									v1.x + 8,
									v1.y + y_pos,
									v1.width - 16,
									tabz[k]
								)
								menu.options[v.name][g_name][v2.name][1] = v2.value
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1, v1.width - 16 }
								menu.options[v.name][g_name][v2.name][5] = false
								menu.options[v.name][g_name][v2.name][6] = { v2.minvalue, v2.maxvalue }
								menu.options[v.name][g_name][v2.name][7] = { v1.x + 7 + v1.width - 38, v1.y + y_pos - 1 }
								menu.options[v.name][g_name][v2.name].decimal = v2.decimal == nil and nil or v2.decimal
								menu.options[v.name][g_name][v2.name].stepsize = v2.stepsize
								menu.options[v.name][g_name][v2.name].custom = v2.custom or {}

								y_pos += 30
							elseif v2.type == "dropbox" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][1] = v2.value
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][5] = false
								menu.options[v.name][g_name][v2.name][6] = v2.values

								if v2.x == nil then
									menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1, v1.width - 16 }
									menu.options[v.name][g_name][v2.name][4] = Draw:Dropbox(
										v2.name,
										v2.value,
										v2.values,
										v1.x + 8,
										v1.y + y_pos,
										v1.width - 16,
										tabz[k]
									)
									y_pos += 40
								else
									menu.options[v.name][g_name][v2.name][3] = { v2.x + 7, v2.y - 1, v2.w }
									menu.options[v.name][g_name][v2.name][4] = Draw:Dropbox(v2.name, v2.value, v2.values, v2.x + 8, v2.y, v2.w, tabz[k])
								end
							elseif v2.type == "combobox" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][4] = Draw:Combobox(
										v2.name,
										v2.values,
										v1.x + 8,
										v1.y + y_pos,
										v1.width - 16,
										tabz[k]
									)
								menu.options[v.name][g_name][v2.name][1] = v2.values
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1, v1.width - 16 }
								menu.options[v.name][g_name][v2.name][5] = false
								y_pos += 40
							elseif v2.type == "button" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][1] = false
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name].name = v2.name
								menu.options[v.name][g_name][v2.name].groupbox = g_name
								menu.options[v.name][g_name][v2.name].tab = v.name -- why is it all v, v1, v2 so ugly
								menu.options[v.name][g_name][v2.name].doubleclick = v2.doubleclick

								if v2.x == nil then
									menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1, v1.width - 16 }
									menu.options[v.name][g_name][v2.name][4] = Draw:Button(v2.name, v1.x + 8, v1.y + y_pos, v1.width - 16, tabz[k])
									y_pos += 28
								else
									menu.options[v.name][g_name][v2.name][3] = { v2.x + 7, v2.y - 1, v2.w }
									menu.options[v.name][g_name][v2.name][4] = Draw:Button(v2.name, v2.x + 8, v2.y, v2.w, tabz[k])
								end
							elseif v2.type == "textbox" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][4] = Draw:TextBox(v2.name, v2.text, v1.x + 8, v1.y + y_pos, v1.width - 16, tabz[k])
								menu.options[v.name][g_name][v2.name][1] = v2.text
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][3] = { v1.x + 7, v1.y + y_pos - 1, v1.width - 16 }
								menu.options[v.name][g_name][v2.name][5] = false
								menu.options[v.name][g_name][v2.name][6] = v2.file and true or false
								y_pos += 28
							elseif v2.type == "list" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][4] = Draw:List(
									v2.multiname,
									v1.x + 8,
									v1.y + y_pos,
									v1.width - 16,
									v2.size,
									v2.columns,
									tabz[k]
								)
								menu.options[v.name][g_name][v2.name][1] = nil
								menu.options[v.name][g_name][v2.name][2] = v2.type
								menu.options[v.name][g_name][v2.name][3] = 1
								menu.options[v.name][g_name][v2.name][5] = {}
								menu.options[v.name][g_name][v2.name][6] = v2.size
								menu.options[v.name][g_name][v2.name][7] = v2.columns
								menu.options[v.name][g_name][v2.name][8] = { v1.x + 8, v1.y + y_pos, v1.width - 16 }
								y_pos += 22 + (22 * v2.size)
							elseif v2.type == "image" then
								menu.options[v.name][g_name][v2.name] = {}
								menu.options[v.name][g_name][v2.name][1] = Draw:ImageWithText(v2.size, nil, v2.text, v1.x + 8, v1.y + y_pos, tabz[k])
								menu.options[v.name][g_name][v2.name][2] = v2.type
							end
						end
					end

					menu.log_multi = nil
				end

				y_pos += 2

				if type(v1.name) ~= "table" then
					if v1.autopos == nil then
						Draw:CoolBox(v1.name, v1.x, v1.y, v1.width, v1.height, tabz[k])
					else
						if v1.autofill then
							y_pos = (menu.h - 17) - v1.y
						elseif v1.size ~= nil then
							y_pos = v1.size
						end
						Draw:CoolBox(v1.name, v1.x, v1.y, v1.width, y_pos, tabz[k])
						y_offies[v1.autopos] += y_pos + 6
					end
				else
					if v1.autofill then
						y_pos = (menu.h - 17) - v1.y
						y_offies[v1.autopos] += y_pos + 6
					elseif v1.size ~= nil then
						y_pos = v1.size
						y_offies[v1.autopos] += y_pos + 6
					end

					local drawn

					if v1.autopos == nil then
						drawn = Draw:CoolMultiBox(v1.name, v1.x, v1.y, v1.width, v1.height, tabz[k])
					else
						drawn = Draw:CoolMultiBox(v1.name, v1.x, v1.y, v1.width, y_pos, tabz[k])
					end

					local group_vals = {}

					for _i, _v in ipairs(v1.name) do
						if _i == 1 then
							group_vals[_v] = true
						else
							group_vals[_v] = false
						end
					end
					table.insert(menu.multigroups[v.name], { vals = group_vals, drawn = drawn })
				end
			end
		end
	end

	menu.list.addval = function(list, option)
		table.insert(list[5], option)
	end

	menu.list.removeval = function(list, optionnum)
		if list[1] == optionnum then
			list[1] = nil
		end
		table.remove(list[5], optionnum)
	end

	menu.list.removeall = function(list)
		list[5] = {}
		for k, v in pairs(list[4].liststuff) do
			for i, v1 in ipairs(v) do
				for i1, v2 in ipairs(v1) do
					v2.Visible = false
				end
			end
		end
	end

	menu.list.setval = function(list, value)
		list[1] = value
	end

	Draw:MenuOutlinedRect(true, 10, 59, menu.w - 20, menu.h - 69, { 20, 20, 20, 255 }, bbmenu)

	Draw:MenuOutlinedRect(true, 11, 58, ((menu.w - 20) / #menutable) - 2, 2, { 35, 35, 35, 255 }, bbmenu)
	local barguy = { bbmenu[#bbmenu], menu.postable[#menu.postable] }

	local function setActiveTab(slot)
		barguy[1].Position = Vector2.new(
			(menu.x + 11 + ((((menu.w - 20) / #menutable) - 2) * (slot - 1))) + ((slot - 1) * 2),
			menu.y + 58
		)
		barguy[2][2] = (11 + ((((menu.w - 20) / #menutable) - 2) * (slot - 1))) + ((slot - 1) * 2)
		barguy[2][3] = 58

		for k, v in pairs(tabs) do
			if k == slot then
				v[1].Visible = false
				v[3].Color = RGB(255, 255, 255)
			else
				v[3].Color = THEME.text
				v[1].Visible = true
			end
		end

		for k, v in pairs(tabz) do
			if k == slot then
				for k1, v1 in pairs(v) do
					v1.Visible = true
				end
			else
				for k1, v1 in pairs(v) do
					v1.Visible = false
				end
			end
		end

		for k, v in pairs(menu.multigroups) do
			if menu.tabnames[menu.activetab] == k then
				for k1, v1 in pairs(v) do
					for k2, v2 in pairs(v1.vals) do
						for k3, v3 in pairs(menu.mgrouptabz[k][k2]) do
							v3.Visible = v2
						end
					end
				end
			end
		end
	end

	setActiveTab(menu.activetab)

	local plusminus = {}

	Draw:OutlinedText("_", 1, false, 10, 10, 14, false, { 225, 225, 225, 255 }, { 20, 20, 20 }, plusminus)
	Draw:OutlinedText("+", 1, false, 10, 10, 14, false, { 225, 225, 225, 255 }, { 20, 20, 20 }, plusminus)

	local function set_plusminus(value, x, y)
		for i, v in ipairs(plusminus) do
			if value == 0 then
				v.Visible = false
			else
				v.Visible = true
			end
		end

		if value ~= 0 then
			plusminus[1].Position = Vector2.new(x + 3 + menu.x, y - 5 + menu.y)
			plusminus[2].Position = Vector2.new(x + 13 + menu.x, y - 1 + menu.y)

			if value == 1 then
				for i, v in ipairs(plusminus) do
					v.Color = THEME.textBright
					v.OutlineColor = THEME.outline
				end
			else
				for i, v in ipairs(plusminus) do
					if i + 1 == value then
						v.Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
					else
						v.Color = RGB(255, 255, 255)
					end
					v.OutlineColor = RGB(0, 0, 0)
				end
			end
		end
	end

	set_plusminus(0, 20, 20)

	--DROP BOX THINGY
	local dropboxthingy = {}
	local dropboxtexty = {}

	Draw:OutlinedRect(false, 20, 20, 100, 22, { 20, 20, 20, 255 }, dropboxthingy)
	Draw:OutlinedRect(false, 21, 21, 98, 20, { 0, 0, 0, 255 }, dropboxthingy)
	Draw:FilledRect(false, 22, 22, 96, 18, { 45, 45, 45, 255 }, dropboxthingy)

	for i = 1, 30 do
		Draw:OutlinedText("", 2, false, 20, 20, 13, false, { 255, 255, 255, 255 }, { 0, 0, 0 }, dropboxtexty)
	end

	local function set_dropboxthingy(visible, x, y, length, value, values)
		for k, v in pairs(dropboxthingy) do
			v.Visible = visible
		end

		dropboxthingy[1].Position = Vector2.new(x, y)
		dropboxthingy[2].Position = Vector2.new(x + 1, y + 1)
		dropboxthingy[3].Position = Vector2.new(x + 2, y + 22)

		dropboxthingy[1].Size = Vector2.new(length, 21 * (#values + 1) + 3)
		dropboxthingy[2].Size = Vector2.new(length - 2, (21 * (#values + 1)) + 1)
		dropboxthingy[3].Size = Vector2.new(length - 4, (21 * #values) + 1 - 1)

		if visible then
			for i = 1, #values do
				dropboxtexty[i].Position = Vector2.new(x + 6, y + 26 + ((i - 1) * 21))
				dropboxtexty[i].Visible = true
				dropboxtexty[i].Text = values[i]
				if i == value then
					dropboxtexty[i].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
				else
					dropboxtexty[i].Color = RGB(255, 255, 255)
				end
			end
		else
			for k, v in pairs(dropboxtexty) do
				v.Visible = false
			end
		end
	end

	local function set_comboboxthingy(visible, x, y, length, values)
		for k, v in pairs(dropboxthingy) do
			v.Visible = visible
		end

		dropboxthingy[1].Position = Vector2.new(x, y)
		dropboxthingy[2].Position = Vector2.new(x + 1, y + 1)
		dropboxthingy[3].Position = Vector2.new(x + 2, y + 22)

		dropboxthingy[1].Size = Vector2.new(length, 22 * (#values + 1) + 2)
		dropboxthingy[2].Size = Vector2.new(length - 2, (22 * (#values + 1)))
		dropboxthingy[3].Size = Vector2.new(length - 4, (22 * #values))

		if visible then
			for i = 1, #values do
				dropboxtexty[i].Position = Vector2.new(x + 6, y + 26 + ((i - 1) * 22))
				dropboxtexty[i].Visible = true
				dropboxtexty[i].Text = values[i][1]
				if values[i][2] then
					dropboxtexty[i].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
				else
					dropboxtexty[i].Color = RGB(255, 255, 255)
				end
			end
		else
			for k, v in pairs(dropboxtexty) do
				v.Visible = false
			end
		end
	end

	set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })

	--MODE SELECT THING
	local modeselect = {}

	Draw:OutlinedRect(false, 20, 20, 100, 22, { 20, 20, 20, 255 }, modeselect)
	Draw:OutlinedRect(false, 21, 21, 98, 20, { 0, 0, 0, 255 }, modeselect)
	Draw:FilledRect(false, 22, 22, 96, 18, { 45, 45, 45, 255 }, modeselect)

	local modeselecttext = { "Hold", "Toggle", "Hold Off", "Always" }
	for i = 1, 4 do
		Draw:OutlinedText(
			modeselecttext[i],
			2,
			false,
			20,
			20,
			13,
			false,
			{ 255, 255, 255, 255 },
			{ 0, 0, 0 },
			modeselect
		)
	end

	local function set_modeselect(visible, x, y, value)
		for k, v in pairs(modeselect) do
			v.Visible = visible
		end

		if visible then
			modeselect[1].Position = Vector2.new(x, y)
			modeselect[2].Position = Vector2.new(x + 1, y + 1)
			modeselect[3].Position = Vector2.new(x + 2, y + 2)

			modeselect[1].Size = Vector2.new(70, 22 * 4 - 1)
			modeselect[2].Size = Vector2.new(70 - 2, 22 * 4 - 3)
			modeselect[3].Size = Vector2.new(70 - 4, 22 * 4 - 5)

			for i = 1, 4 do
				modeselect[i + 3].Position = Vector2.new(x + 6, y + 4 + ((i - 1) * 21))
				if value == i then
					modeselect[i + 3].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
				else
					modeselect[i + 3].Color = RGB(255, 255, 255)
				end
			end
		end
	end

	set_modeselect(false, 200, 400, 1)

	--COLOR PICKER
	local cp = {
		x = 400,
		y = 40,
		w = 280,
		h = 211,
		alpha = false,
		dragging_m = false,
		dragging_r = false,
		dragging_b = false,
		hsv = {
			h = 0,
			s = 0,
			v = 0,
			a = 0,
		},
		postable = {},
		drawings = {},
	}

	local function ColorpickerOutline(visible, pos_x, pos_y, width, height, clr, tablename) -- doing all this shit to make it easier for me to make this beat look nice and shit ya fell dog :dog_head:
		Draw:OutlinedRect(visible, pos_x + cp.x, pos_y + cp.y, width, height, clr, tablename)
		table.insert(cp.postable, { tablename[#tablename], pos_x, pos_y })
	end

	local function ColorpickerRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:FilledRect(visible, pos_x + cp.x, pos_y + cp.y, width, height, clr, tablename)
		table.insert(cp.postable, { tablename[#tablename], pos_x, pos_y })
	end

	local function ColorpickerImage(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		Draw:Image(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		table.insert(cp.postable, { tablename[#tablename], pos_x, pos_y })
	end

	local function ColorpickerText(text, visible, centered, pos_x, pos_y, tablename)
		Draw:OutlinedText(
			text,
			2,
			visible,
			pos_x + cp.x,
			pos_y + cp.y,
			13,
			centered,
			{ 255, 255, 255, 255 },
			{ 0, 0, 0 },
			tablename
		)
		table.insert(cp.postable, { tablename[#tablename], pos_x, pos_y })
	end

	ColorpickerRect(false, 1, 1, cp.w, cp.h, { 35, 35, 35, 255 }, cp.drawings)
	ColorpickerOutline(false, 1, 1, cp.w, cp.h, { 0, 0, 0, 255 }, cp.drawings)
	ColorpickerOutline(false, 2, 2, cp.w - 2, cp.h - 2, { 20, 20, 20, 255 }, cp.drawings)
	ColorpickerOutline(false, 3, 3, cp.w - 3, 1, A(255), cp.drawings)
	table.insert(menu.clrs.norm, cp.drawings[#cp.drawings])
	ColorpickerOutline(false, 3, 4, cp.w - 3, 1, { 87, 32, 123, 255 }, cp.drawings)
	table.insert(menu.clrs.dark, cp.drawings[#cp.drawings])
	ColorpickerOutline(false, 3, 5, cp.w - 3, 1, { 20, 20, 20, 255 }, cp.drawings)
	ColorpickerText("color picker :D", false, false, 7, 6, cp.drawings)

	ColorpickerText("x", false, false, 268, 4, cp.drawings)

	ColorpickerOutline(false, 10, 23, 160, 160, { 30, 30, 30, 255 }, cp.drawings)
	ColorpickerOutline(false, 11, 24, 158, 158, { 0, 0, 0, 255 }, cp.drawings)
	ColorpickerRect(false, 12, 25, 156, 156, { 0, 0, 0, 255 }, cp.drawings)
	local maincolor = cp.drawings[#cp.drawings]
	ColorpickerImage(false, BBOT_IMAGES[1], 12, 25, 156, 156, 1, cp.drawings)

	--https://i.imgur.com/jG3NjxN.png
	local alphabar = {}
	ColorpickerOutline(false, 10, 189, 160, 14, { 30, 30, 30, 255 }, cp.drawings)
	table.insert(alphabar, cp.drawings[#cp.drawings])
	ColorpickerOutline(false, 11, 190, 158, 12, { 0, 0, 0, 255 }, cp.drawings)
	table.insert(alphabar, cp.drawings[#cp.drawings])
	ColorpickerImage(false, BBOT_IMAGES[2], 12, 191, 159, 10, 1, cp.drawings)
	table.insert(alphabar, cp.drawings[#cp.drawings])

	ColorpickerOutline(false, 176, 23, 14, 160, { 30, 30, 30, 255 }, cp.drawings)
	ColorpickerOutline(false, 177, 24, 12, 158, { 0, 0, 0, 255 }, cp.drawings)
	--https://i.imgur.com/2Ty4u2O.png
	ColorpickerImage(false, BBOT_IMAGES[3], 178, 25, 10, 156, 1, cp.drawings)

	ColorpickerText("New Color", false, false, 198, 23, cp.drawings)
	ColorpickerOutline(false, 197, 37, 75, 40, { 30, 30, 30, 255 }, cp.drawings)
	ColorpickerOutline(false, 198, 38, 73, 38, { 0, 0, 0, 255 }, cp.drawings)
	ColorpickerImage(false, BBOT_IMAGES[4], 199, 39, 71, 36, 1, cp.drawings)

	ColorpickerRect(false, 199, 39, 71, 36, { 255, 0, 0, 255 }, cp.drawings)
	local newcolor = cp.drawings[#cp.drawings]

	ColorpickerText("copy", false, true, 198 + 36, 41, cp.drawings)
	ColorpickerText("paste", false, true, 198 + 37, 56, cp.drawings)
	local newcopy = { cp.drawings[#cp.drawings - 1], cp.drawings[#cp.drawings] }

	ColorpickerText("Old Color", false, false, 198, 77, cp.drawings)
	ColorpickerOutline(false, 197, 91, 75, 40, { 30, 30, 30, 255 }, cp.drawings)
	ColorpickerOutline(false, 198, 92, 73, 38, { 0, 0, 0, 255 }, cp.drawings)
	ColorpickerImage(false, BBOT_IMAGES[4], 199, 93, 71, 36, 1, cp.drawings)

	ColorpickerRect(false, 199, 93, 71, 36, { 255, 0, 0, 255 }, cp.drawings)
	local oldcolor = cp.drawings[#cp.drawings]

	ColorpickerText("copy", false, true, 198 + 36, 103, cp.drawings)
	local oldcopy = { cp.drawings[#cp.drawings] }

	--ColorpickerRect(false, 197, cp.h - 25, 75, 20, {30, 30, 30, 255}, cp.drawings)
	ColorpickerText("[ Apply ]", false, true, 235, cp.h - 23, cp.drawings)
	local applytext = cp.drawings[#cp.drawings]

	local function set_newcolor(r, g, b, a)
		newcolor.Color = RGB(r, g, b)
		if a ~= nil then
			newcolor.Transparency = a / 255
		else
			newcolor.Transparency = 1
		end
	end

	local function set_oldcolor(r, g, b, a)
		oldcolor.Color = RGB(r, g, b)
		if a ~= nil then
			oldcolor.Transparency = a / 255
		else
			oldcolor.Transparency = 1
		end
	end
	-- all this color picker shit is disgusting, why can't it be in it's own fucking scope. these are all global
	local dragbar_r = {}
	Draw:OutlinedRect(true, 30, 30, 16, 5, { 0, 0, 0, 255 }, cp.drawings)
	table.insert(dragbar_r, cp.drawings[#cp.drawings])
	Draw:OutlinedRect(true, 31, 31, 14, 3, { 255, 255, 255, 255 }, cp.drawings)
	table.insert(dragbar_r, cp.drawings[#cp.drawings])

	local dragbar_b = {}
	Draw:OutlinedRect(true, 30, 30, 5, 16, { 0, 0, 0, 255 }, cp.drawings)
	table.insert(dragbar_b, cp.drawings[#cp.drawings])
	table.insert(alphabar, cp.drawings[#cp.drawings])
	Draw:OutlinedRect(true, 31, 31, 3, 14, { 255, 255, 255, 255 }, cp.drawings)
	table.insert(dragbar_b, cp.drawings[#cp.drawings])
	table.insert(alphabar, cp.drawings[#cp.drawings])

	local dragbar_m = {}
	Draw:OutlinedRect(true, 30, 30, 5, 5, { 0, 0, 0, 255 }, cp.drawings)
	table.insert(dragbar_m, cp.drawings[#cp.drawings])
	Draw:OutlinedRect(true, 31, 31, 3, 3, { 255, 255, 255, 255 }, cp.drawings)
	table.insert(dragbar_m, cp.drawings[#cp.drawings])

	local function set_dragbar_r(x, y)
		dragbar_r[1].Position = Vector2.new(x, y)
		dragbar_r[2].Position = Vector2.new(x + 1, y + 1)
	end

	local function set_dragbar_b(x, y)
		dragbar_b[1].Position = Vector2.new(x, y)
		dragbar_b[2].Position = Vector2.new(x + 1, y + 1)
	end

	local function set_dragbar_m(x, y)
		dragbar_m[1].Position = Vector2.new(x, y)
		dragbar_m[2].Position = Vector2.new(x + 1, y + 1)
	end

	local function set_colorpicker(visible, color, value, alpha, text, x, y)
		for k, v in pairs(cp.drawings) do
			v.Visible = visible
		end

		if visible then
			cp.x = clamp(x, 0, SCREEN_SIZE.x - cp.w)
			cp.y = clamp(y, 0, SCREEN_SIZE.y - cp.h)
			for k, v in pairs(cp.postable) do
				v[1].Position = Vector2.new(cp.x + v[2], cp.y + v[3])
			end

			local tempclr = RGB(color[1], color[2], color[3])
			local h, s, v = tempclr:ToHSV()
			cp.hsv.h = h
			cp.hsv.s = s
			cp.hsv.v = v

			set_dragbar_r(cp.x + 175, cp.y + 23 + math.floor((1 - h) * 156))
			set_dragbar_m(cp.x + 9 + math.floor(s * 156), cp.y + 23 + math.floor((1 - v) * 156))
			if not alpha then
				set_newcolor(color[1], color[2], color[3])
				set_oldcolor(color[1], color[2], color[3])
				cp.alpha = false
				for k, v in pairs(alphabar) do
					v.Visible = false
				end
				cp.h = 191
				for i = 1, 2 do
					cp.drawings[i].Size = Vector2.new(cp.w, cp.h)
				end
				cp.drawings[3].Size = Vector2.new(cp.w - 2, cp.h - 2)
			else
				cp.hsv.a = color[4]
				cp.alpha = true
				set_newcolor(color[1], color[2], color[3], color[4])
				set_oldcolor(color[1], color[2], color[3], color[4])
				cp.h = 211
				for i = 1, 2 do
					cp.drawings[i].Size = Vector2.new(cp.w, cp.h)
				end
				cp.drawings[3].Size = Vector2.new(cp.w - 2, cp.h - 2)
				set_dragbar_b(cp.x + 12 + math.floor(156 * (color[4] / 255)), cp.y + 188)
			end

			applytext.Position = Vector2.new(235 + cp.x, cp.y + cp.h - 23)
			maincolor.Color = Color3.fromHSV(h, 1, 1)
			cp.drawings[7].Text = text
		end
	end

	set_colorpicker(false, { 255, 0, 0 }, nil, false, "", 0, 0)

	--TOOL TIP
	local tooltip = {
		x = 0,
		y = 0,
		time = 0,
		active = false,
		text = "This does this and that i guess\npooping 24/7",
		drawings = {},
		postable = {},
	}

	local function ttOutline(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:OutlinedRect(visible, pos_x + tooltip.x, pos_y + tooltip.y, width, height, clr, tablename)
		table.insert(tooltip.postable, { tablename[#tablename], pos_x, pos_y })
	end

	local function ttRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:FilledRect(visible, pos_x + tooltip.x, pos_y + tooltip.y, width, height, clr, tablename)
		table.insert(tooltip.postable, { tablename[#tablename], pos_x, pos_y })
	end

	local function ttText(text, visible, centered, pos_x, pos_y, tablename)
		Draw:OutlinedText(
			text,
			2,
			visible,
			pos_x + tooltip.x,
			pos_y + tooltip.y,
			13,
			centered,
			{ 255, 255, 255, 255 },
			{ 0, 0, 0 },
			tablename
		)
		table.insert(tooltip.postable, { tablename[#tablename], pos_x, pos_y })
	end

	ttRect(
		false,
		tooltip.x + 1,
		tooltip.y + 1,
		1,
		28,
		{ menu.mc[1], menu.mc[2], menu.mc[3], 255 },
		tooltip.drawings
	)
	ttRect(
		false,
		tooltip.x + 2,
		tooltip.y + 1,
		1,
		28,
		{ menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40, 255 },
		tooltip.drawings
	)
	ttOutline(false, tooltip.x, tooltip.y, 4, 30, { 20, 20, 20, 255 }, tooltip.drawings)
	ttRect(false, tooltip.x + 4, tooltip.y, 100, 30, { 40, 40, 40, 255 }, tooltip.drawings)
	ttOutline(false, tooltip.x - 1, tooltip.y - 1, 102, 32, { 0, 0, 0, 255 }, tooltip.drawings)
	ttOutline(false, tooltip.x + 3, tooltip.y, 102, 30, { 20, 20, 20, 255 }, tooltip.drawings)
	ttText(tooltip.text, false, false, tooltip.x + 7, tooltip.y + 1, tooltip.drawings)

	local function set_tooltip(x, y, text, visible, dt)
		if tooltip.settled and not visible and not text then
			return
		end
		tooltip.settled = false
		dt = dt or 0
		x = x or tooltip.x
		y = y or tooltip.y
		tooltip.x = x
		tooltip.y = y
		if tooltip.time < 1 and visible then
			if tooltip.time < -2 then
				tooltip.time = -2
			end
			tooltip.time += dt
		else
			tooltip.time -= dt
			if tooltip.time < -1 then
				tooltip.time = -1
			end
		end
		if tooltip.time > 1 then
			tooltip.time = 1
		end
		for k, v in ipairs(tooltip.drawings) do
			v.Visible = tooltip.time > 0
		end

		tooltip.active = visible
		if text then
			tooltip.drawings[7].Text = text
		end
		for k, v in pairs(tooltip.postable) do
			v[1].Position = Vector2.new(x + v[2], y + v[3])
			v[1].Transparency = (0.3 + tooltip.time) ^ 3 - 1
			if not menu.open then
				v[1].Transparency = 0
			end
		end
		tooltip.drawings[1].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
		tooltip.drawings[2].Color = RGB(menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40)

		local tb = tooltip.drawings[7].TextBounds

		tooltip.drawings[1].Size = Vector2.new(1, tb.Y + 3)
		tooltip.drawings[2].Size = Vector2.new(1, tb.Y + 3)
		tooltip.drawings[3].Size = Vector2.new(4, tb.Y + 5)
		tooltip.drawings[4].Size = Vector2.new(tb.X + 6, tb.Y + 5)
		tooltip.drawings[5].Size = Vector2.new(tb.X + 12, tb.Y + 7)
		tooltip.drawings[6].Size = Vector2.new(tb.X + 7, tb.Y + 5)
		tooltip.settled = not visible and tooltip.time <= -1
	end

	set_tooltip(500, 500, "", false)

	-- mouse shiz
	-- Cursor, as a generated image rather than triangles.
	--
	-- Silhouette traced from the 1024px reference: three rounded lobes -- the
	-- tip at top-left, one out to the right, one hanging below -- joined by a
	-- CONCAVE waist between the right and bottom lobes. That inward curve is the
	-- whole character of the shape. The earlier version had a fat stroked lobe at
	-- the apex joined to the body by a thin waist, which at 20px read as a blob
	-- detached from the cursor: the "drop on the left".
	--
	-- Every previous attempt drew the cursor as Drawing triangles, and that is why
	-- it kept looking crude no matter how the silhouette was tuned: polygon edges
	-- are hard-aliased, and at ~20px across the jaggies ARE the shape. The
	-- reference is a smooth vector with a thick stroke, which triangles cannot
	-- reproduce at that size.
	--
	-- So the shape is rasterised properly -- supersampled 4x4 into two 22x29
	-- coverage masks, one for the fill and one for the stroke -- and those masks
	-- are embedded below. At runtime they are composed into an RGBA PNG and handed
	-- to a single Drawing Image. One object, real anti-aliasing.
	--
	-- Composing in Lua rather than embedding a finished PNG is what keeps the
	-- cursor themeable: the masks carry shape only, so the colours are chosen at
	-- build time and the whole thing is simply rebuilt when Menu Accent changes.
	-- The PNG uses stored (uncompressed) deflate blocks -- no compressor needed,
	-- and at 2.6KB the size is irrelevant.
	local bbmouse = {}
	local cursorParts = {}
	local CURSOR_W, CURSOR_H = 32, 34
	local CURSOR_HOTSPOT = { 5.0, 6.0 } -- where the drawn tip sits inside the image
	local CURSOR_FILL_MASK = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMMD//+CAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADw////////wGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAkP////////////CgQAAAAAAAAAAAAAAAAAAAAAAAAADA////////////////4IAgAAAAAAAAAAAAAAAAAAAAALD////////////////////AAAAAAAAAAAAAAAAAAAAAcP////////////////////9wAAAAAAAAAAAAAAAAAAAg/////////////////////4AAAAAAAAAAAAAAAAAAAADg///////////////////gAAAAAAAAAAAAAAAAAAAAAJD////////////////wgAAAAAAAAAAAAAAAAAAAAAAAUP//////////////oAAAAAAAAAAAAAAAAAAAAAAAAAAA////////////0DAAAAAAAAAAAAAAAAAAAAAAAAAAAADA/////////9AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAHD////////wIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMP///////3AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA4P/////QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACg/////0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAFD///+gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMD/0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
	local CURSOR_STROKE_MASK = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA9/3///758/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPz//////////ffx8AAAAAAAAAAAAAAAAAAAAAAAAAAL//zz8AAB9/3////79fDwAAAAAAAAAAAAAAAAAAAABP/+8PAAAAAAAAP5/v///vn08AAAAAAAAAAAAAAAAAAJ//bwAAAAAAAAAAAA9fv////99/AAAAAAAAAAAAAAAAv/8/AAAAAAAAAAAAAAAAH3/f//+fAAAAAAAAAAAAAAC//08AAAAAAAAAAAAAAAAAAAA/7/8/AAAAAAAAAAAAAH//jwAAAAAAAAAAAAAAAAAAAACP/38AAAAAAAAAAAAAL//fAAAAAAAAAAAAAAAAAAAAAH//fwAAAAAAAAAAAAAA7/8fAAAAAAAAAAAAAAAAAAAf7/9PAAAAAAAAAAAAAACf/28AAAAAAAAAAAAAAAAPf///vwAAAAAAAAAAAAAAAF//rwAAAAAAAAAAAAAAX+///58PAAAAAAAAAAAAAAAAD///AAAAAAAAAAAAL8///78/AAAAAAAAAAAAAAAAAAAAz/8/AAAAAAAAAC/v/99fAAAAAAAAAAAAAAAAAAAAAACP/48AAAAAAAAP3/+fDwAAAAAAAAAAAAAAAAAAAAAAAD//zwAAAAAAAI//zwAAAAAAAAAAAAAAAAAAAAAAAAAAAO//HwAAAAAv//8fAAAAAAAAAAAAAAAAAAAAAAAAAAAAr/9fAAAAAL//jwAAAAAAAAAAAAAAAAAAAAAAAAAAAABv/68AAABf/+8PAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB///z8AL+//XwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAI///////78AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH/v//+PDwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

	local cursorImage
	do
		local fillMask = DecodeBase64(CURSOR_FILL_MASK)
		local strokeMask = DecodeBase64(CURSOR_STROKE_MASK)

		local CRC_TABLE
		local function crc32(data)
			if not CRC_TABLE then
				CRC_TABLE = {}
				for i = 0, 255 do
					local c = i
					for _ = 1, 8 do
						if c % 2 == 1 then
							c = bit32.bxor(0xEDB88320, bit32.rshift(c, 1))
						else
							c = bit32.rshift(c, 1)
						end
					end
					CRC_TABLE[i] = c
				end
			end
			local crc = 0xFFFFFFFF
			for i = 1, #data do
				crc = bit32.bxor(CRC_TABLE[bit32.band(bit32.bxor(crc, data:byte(i)), 0xFF)], bit32.rshift(crc, 8))
			end
			return bit32.bxor(crc, 0xFFFFFFFF)
		end

		local function be32(n)
			return string.char(
				bit32.band(bit32.rshift(n, 24), 0xFF),
				bit32.band(bit32.rshift(n, 16), 0xFF),
				bit32.band(bit32.rshift(n, 8), 0xFF),
				bit32.band(n, 0xFF)
			)
		end

		local function adler32(data)
			local a, b = 1, 0
			for i = 1, #data do
				a = (a + data:byte(i)) % 65521
				b = (b + a) % 65521
			end
			return b * 65536 + a
		end

		local function makePNG(w, h, raw)
			local function chunk(typ, data)
				return be32(#data) .. typ .. data .. be32(crc32(typ .. data))
			end
			local ihdr = be32(w) .. be32(h) .. string.char(8, 6, 0, 0, 0)
			local parts = { "\120\001" }
			local pos = 1
			while pos <= #raw do
				local take = math.min(65535, #raw - pos + 1)
				local final = (pos + take > #raw) and 1 or 0
				parts[#parts + 1] = string.char(final)
					.. string.char(take % 256, math.floor(take / 256))
					.. string.char(255 - take % 256, 255 - math.floor(take / 256))
					.. raw:sub(pos, pos + take - 1)
				pos = pos + take
			end
			parts[#parts + 1] = be32(adler32(raw))
			return "\137PNG\r\n\26\n"
				.. chunk("IHDR", ihdr)
				.. chunk("IDAT", table.concat(parts))
				.. chunk("IEND", "")
		end

		local function compose(fillColor, strokeColor)
			local rows, index = {}, 1
			for _ = 1, CURSOR_H do
				local row = { "\0" } -- filter byte: none
				for _ = 1, CURSOR_W do
					local fa = fillMask:byte(index) or 0
					local sa = strokeMask:byte(index) or 0
					index = index + 1
					local a = math.min(fa + sa, 255)
					if a == 0 then
						row[#row + 1] = "\0\0\0\0"
					else
						row[#row + 1] = string.char(
							math.floor((fillColor[1] * fa + strokeColor[1] * sa) / (fa + sa)),
							math.floor((fillColor[2] * fa + strokeColor[2] * sa) / (fa + sa)),
							math.floor((fillColor[3] * fa + strokeColor[3] * sa) / (fa + sa)),
							a
						)
					end
				end
				rows[#rows + 1] = table.concat(row)
			end
			return makePNG(CURSOR_W, CURSOR_H, table.concat(rows))
		end

		cursorImage = Drawing.new("Image")
		cursorImage.Size = Vector2.new(CURSOR_W, CURSOR_H)
		cursorImage.Transparency = 1
		-- created visible, exactly as the triangles were, so the menu's own
		-- set_menu_visibility keeps owning whether the cursor shows
		cursorImage.Visible = true
		bbmouse[#bbmouse + 1] = cursorImage

		-- rebuilt whenever the accent moves, so the cursor follows the theme
		function menu:rebuild_cursor(r, g, b)
			local fill = THEME.cursor.fill
			if fill == "accent" then
				fill = { r or THEME.accent[1], g or THEME.accent[2], b or THEME.accent[3] }
			end
			local ok, png = pcall(compose, fill, THEME.cursor.stroke)
			if ok and png then
				cursorImage.Data = png
			end
		end

		menu:rebuild_cursor(THEME.accent[1], THEME.accent[2], THEME.accent[3])
	end

	-- Where the cursor is drawn, as opposed to where the pointer actually is.
	local drawnX, drawnY = nil, nil
	-- How far into the press the cursor currently is: 1 is at rest, pressScale
	-- is fully pushed. Eased rather than snapped, so a click reads as a dip and
	-- a spring back rather than a flicker.
	local cursorScale = 1

	-- Hand the cursor back exactly as we found it. Never restores LockCenter: a
	-- saved LockCenter is residue from the bug above, and anything that genuinely
	-- wants the cursor locked re-asserts it itself.
	function menu:release_cursor()
		if not menu.tookCursor then
			return
		end
		menu.tookCursor = false
		local behavior = menu.prevMouseBehavior
		if behavior == nil or behavior == Enum.MouseBehavior.LockCenter then
			behavior = Enum.MouseBehavior.Default
		end
		pcall(function()
			INPUT_SERVICE.MouseBehavior = behavior
			INPUT_SERVICE.MouseIconEnabled = menu.prevMouseIcon ~= false
		end)
		menu.prevMouseBehavior, menu.prevMouseIcon = nil, nil
	end

	local lastMousePos = Vector2.new()
	function menu:set_mouse_pos(x, y)
		local clock = os.clock()
		if clock - (menu.mouseEventAt or 0) > 0.1 then
			menu.mouseEventAt = clock
			FireEvent("bb_mousemoved", lastMousePos ~= Vector2.new(x, y))
		end
		if not menu.open and not menu.fading then
			drawnX, drawnY = nil, nil
			return
		end
		-- No pointer to draw on a touch-only device: a finger is already the cursor.
		if not Platform.hasMouse() then
			for k = 1, #bbmouse do
				bbmouse[k].Visible = false
			end
			return
		end
		local targetY = y + MENU_SPACE_OFFSET
		local smoothing = THEME.cursor.smoothing
		if drawnX == nil or smoothing <= 0 then
			drawnX, drawnY = x, targetY
		else
			-- frame-rate independent: the same glide at 30fps and 240fps
			local step = 1 - (1 - math.min(smoothing, 0.95)) ^ math.max((menu.dt or 1 / 60) * 60, 0.001)
			drawnX = drawnX + (x - drawnX) * step
			drawnY = drawnY + (targetY - drawnY) * step
			if math.abs(x - drawnX) < 0.35 and math.abs(targetY - drawnY) < 0.35 then
				drawnX, drawnY = x, targetY
			end
		end

		-- Push-down on click. The whole cursor scales toward pressScale while a
		-- button is held and springs back on release. It scales about the hotspot,
		-- not the image centre, so the tip stays exactly on the pointer while it
		-- dips -- a press that moved the tip would be worse than no press at all.
		local pressTarget = menu.mousedown and THEME.cursor.pressScale or 1
		local pressStep = 1 - (1 - THEME.cursor.pressSpeed) ^ math.max((menu.dt or 1 / 60) * 60, 0.001)
		cursorScale = cursorScale + (pressTarget - cursorScale) * pressStep
		if math.abs(pressTarget - cursorScale) < 0.004 then
			cursorScale = pressTarget
		end

		cursorImage.Size = Vector2.new(CURSOR_W * cursorScale, CURSOR_H * cursorScale)
		cursorImage.Position = Vector2.new(
			drawnX - CURSOR_HOTSPOT[1] * cursorScale,
			drawnY - CURSOR_HOTSPOT[2] * cursorScale
		)
		lastMousePos = Vector2.new(x, y)
	end

	function menu:set_menu_clr(r, g, b)
		menu.watermark.rect[1].Color = RGB(r - 40, g - 40, b - 40)
		menu.watermark.rect[2].Color = RGB(r, g, b)

		for k, v in pairs(menu.clrs.norm) do
			v.Color = RGB(r, g, b)
		end
		for k, v in pairs(menu.clrs.dark) do
			v.Color = RGB(r - 40, g - 40, b - 40)
		end
		for k, v in pairs(menu.clrs.bright) do
			v.Color = RGB(r + (255 - r) * 0.58, g + (255 - g) * 0.58, b + (255 - b) * 0.58)
		end
		if menu.rebuild_cursor then
			menu:rebuild_cursor(r, g, b)
		end
		local menucolor = { r, g, b }
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "toggle" then
						if not v2[1] then
							for i = 0, 3 do
								v2[4][i + 1].Color = ColorRange(i, {
									[1] = { start = 0, color = THEME.panelTop },
									[2] = { start = 3, color = THEME.panelDeep },
								})
							end
						else
							for i = 0, 3 do
								v2[4][i + 1].Color = ColorRange(i, {
									[1] = { start = 0, color = RGB(menucolor[1], menucolor[2], menucolor[3]) },
									[2] = {
										start = 3,
										color = RGB(menucolor[1] - 40, menucolor[2] - 40, menucolor[3] - 40),
									},
								})
							end
						end
					elseif v2[2] == "slider" then
						for i = 0, 3 do
							v2[4][i + 1].Color = ColorRange(i, {
								[1] = { start = 0, color = RGB(menucolor[1], menucolor[2], menucolor[3]) },
								[2] = {
									start = 3,
									color = RGB(menucolor[1] - 40, menucolor[2] - 40, menucolor[3] - 40),
								},
							})
						end
					end
				end
			end
		end
	end

	local function UpdateConfigs()
		local configthing = menu.options["Settings"]["Configuration"]["Configs"]

		configthing[6] = GetConfigs()
		if configthing[1] > #configthing[6] then
			configthing[1] = #configthing[6]
		end
		configthing[4][1].Text = configthing[6][configthing[1]]
	end

	menu.keybind_open = nil

	menu.dropbox_open = nil

	menu.colorpicker_open = false

	menu.textboxopen = nil

	function menu:InputBeganMenu(key) --ANCHOR menu input
		if key.KeyCode == Enum.KeyCode.RightShift and not loadingthing.Visible then
			cp.dragging_m = false
			cp.dragging_r = false
			cp.dragging_b = false

			UpdateConfigs()
			if menu.open and not menu.fading then
				for k = 1, #menu.options do
					local v = menu.options[k]
					for k1, v1 in pairs(v) do
						for k2, v2 in pairs(v1) do
							if v2[2] == "slider" and v2[5] then
								v2[5] = false
							elseif v2[2] == "dropbox" and v2[5] then
								v2[5] = false
							elseif v2[2] == "combobox" and v2[5] then
								v2[5] = false
							elseif v2[2] == "toggle" then
								if v2[5] ~= nil then
									if v2[5][2] == "keybind" and v2[5][5] then
										v2[5][4][2].Color = THEME.panelDeep
										v2[5][5] = false
									elseif v2[5][2] == "single colorpicker" and v2[5][5] then
										v2[5][5] = false
									end
								end
							elseif v2[2] == "button" then
								if v2[1] then
									for i = 0, 8 do
										v2[4][i + 1].Color = ColorRange(i, {
											[1] = { start = 0, color = THEME.panelTop },
											[2] = { start = 8, color = THEME.panelBody },
										})
									end
									v2[1] = false
								end
							end
						end
					end
				end
				menu.keybind_open = nil
				set_modeselect(false, 20, 20, 1)
				menu.dropbox_open = nil
				set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
				menu.colorpicker_open = nil
				set_tooltip(nil, nil, nil, false)
				set_colorpicker(false, { 255, 0, 0 }, nil, false, "hahaha", 400, 200)
			end
			if not menu.fading then
				menu.fading = true
				menu.fadestart = tick()
			end
		end

		if menu == nil then
			return
		end

		if menu.textboxopen then
			if key.KeyCode == Enum.KeyCode.RightShift or key.KeyCode == Enum.KeyCode.Return then
				for k, v in pairs(menu.options) do
					for k1, v1 in pairs(v) do
						for k2, v2 in pairs(v1) do
							if v2[2] == "textbox" then
								if v2[5] then
									v2[5] = false
									v2[4].Color = RGB(255, 255, 255)
									menu.textboxopen = false
									v2[4].Text = v2[1]
								end
							end
						end
					end
				end
			end
		end

		if menu.open and not menu.fading then
			for k, v in pairs(menu.options) do
				for k1, v1 in pairs(v) do
					for k2, v2 in pairs(v1) do
						if v2[2] == "toggle" then
							if v2[5] ~= nil then
								if v2[5][2] == "keybind" and v2[5][5] and key.KeyCode.Value ~= 0 then
									v2[5][4][2].Color = THEME.panelDeep
									v2[5][4][1].Text = KeyEnumToName(key.KeyCode)
									if KeyEnumToName(key.KeyCode) == "None" then
										v2[5][1] = nil
									else
										v2[5][1] = key.KeyCode
									end
									v2[5][5] = false
								end
							end
						elseif v2[2] == "textbox" then --ANCHOR TEXTBOXES
							if v2[5] then
								if not INPUT_SERVICE:IsKeyDown(Enum.KeyCode.LeftControl) then
									if string.len(v2[1]) <= 28 then
										if table.find(textBoxLetters, KeyEnumToName(key.KeyCode)) then
											if INPUT_SERVICE:IsKeyDown(Enum.KeyCode.LeftShift) then
												v2[1] ..= string.upper(KeyEnumToName(key.KeyCode))
											else
												v2[1] ..= string.lower(KeyEnumToName(key.KeyCode))
											end
										elseif KeyEnumToName(key.KeyCode) == "Space" then
											v2[1] ..= " "
										elseif keymodifiernames[KeyEnumToName(key.KeyCode)] ~= nil then
											if INPUT_SERVICE:IsKeyDown(Enum.KeyCode.LeftShift) then
												v2[1] ..= KeyModifierToName(KeyEnumToName(key.KeyCode), v2[6])
											else
												v2[1] ..= KeyEnumToName(key.KeyCode)
											end
										elseif KeyEnumToName(key.KeyCode) == "Back" and v2[1] ~= "" then
											v2[1] = string.sub(v2[1], 0, #v2[1] - 1)
										end
									end
									v2[4].Text = v2[1] .. "|"
								end
							end
						end
					end
				end
			end
		end
	end

	function menu:InputBeganKeybinds(key) -- this is super shit because once we add mouse we need to change all this shit to be the contextaction stuff
		if INPUT_SERVICE:GetFocusedTextBox() or menu.textboxopen then
			return
		end
		for i = 1, #self.keybinds do
			local value = self.keybinds[i][1]
			if key.KeyCode == value[5][1] then
				value[5].lastvalue = value[5].relvalue
				if value[5].toggletype == 2 then
					value[5].relvalue = not value[5].relvalue
				elseif value[5].toggletype == 1 then
					value[5].relvalue = true
				elseif value[5].toggletype == 3 then
					value[5].relvalue = false
				end
			elseif value[5].toggletype == 4 then
				value[5].relvalue = true
			end
			if value[5].lastvalue ~= value[5].relvalue then
				value[5].event:fire(value[5].relvalue)
			end
		end
	end

	function menu:InputEndedKeybinds(key)
		for i = 1, #self.keybinds do
			local value = self.keybinds[i][1]
			value[5].lastvalue = value[5].relvalue
			if key.KeyCode == value[5][1] then
				if value[5].toggletype == 1 then
					value[5].relvalue = false
				elseif value[5].toggletype == 3 then
					value[5].relvalue = true
				end
			end
			if value[5].lastvalue ~= value[5].relvalue then
				value[5].event:fire(value[5].relvalue)
			end
		end
	end

	function menu:SetMenuPos(x, y)
		for k, v in pairs(menu.postable) do
			if v[1].Visible then
				v[1].Position = Vector2.new(x + v[2], y + v[3])
			end
		end
	end

	function menu:MouseInArea(x, y, width, height)
		return LOCAL_MOUSE.x > x and LOCAL_MOUSE.x < x + width and LOCAL_MOUSE.y > 36 + y and LOCAL_MOUSE.y < 36 + y + height
	end

	function menu:MouseInMenu(x, y, width, height)
		return LOCAL_MOUSE.x > menu.x + x and LOCAL_MOUSE.x < menu.x + x + width and LOCAL_MOUSE.y > menu.y - 36 + y and LOCAL_MOUSE.y < menu.y - 36 + y + height
	end

	function menu:MouseInColorPicker(x, y, width, height)
		return LOCAL_MOUSE.x > cp.x + x and LOCAL_MOUSE.x < cp.x + x + width and LOCAL_MOUSE.y > cp.y - 36 + y and LOCAL_MOUSE.y < cp.y - 36 + y + height
	end

	local keyz = {}
	for k, v in pairs(Enum.KeyCode:GetEnumItems()) do
		keyz[v.Value] = v
	end

	function menu:GetVal(tab, groupbox, name, ...)
		local args = { ... }

		local option = menu.options[tab][groupbox][name]

		if args[1] == nil then
			if option[2] == "toggle" then
				local lastval = option[7]
				option[7] = option[1]
				return option[1], lastval
			elseif option[2] ~= "combobox" then
				return option[1]
			else
				local temptable = {}
				for k, v in ipairs(option[1]) do
					table.insert(temptable, v[2])
				end
				return temptable
			end
		else
			if args[1] == "keybind" or args[1] == "color" then
				if args[2] then
					return RGB(option[5][1][1], option[5][1][2], option[5][1][3])
				else
					return option[5][1]
				end
			elseif args[1] == "color1" then
				if args[2] then
					return RGB(option[5][1][1][1][1], option[5][1][1][1][2], option[5][1][1][1][3])
				else
					return option[5][1][1][1]
				end
			elseif args[1] == "color2" then
				if args[2] then
					return RGB(option[5][1][2][1][1], option[5][1][2][1][2], option[5][1][2][1][3])
				else
					return option[5][1][2][1]
				end
			end
		end
	end

	function menu:GetKey(tab, groupbox, name)
		local option = self.options[tab][groupbox][name][5]
		if self:GetVal(tab, groupbox, name) then
			if option.toggletype ~= 0 then
				if option.lastvalue == nil then
					option.lastvalue = option.relvalue
				end
				return option.relvalue, option.lastvalue, option.event
			else
				return false
			end
		end
	end

	function menu:SetKey(tab, groupbox, name, val)
		val = val or false
		local option = menu.options[tab][groupbox][name][5]
		if option.toggletype ~= 0 then
			option.lastvalue = option.relvalue
			option.relvalue = val
			if option.lastvalue ~= option.relvalue then
				option.event:fire(option.relvalue)
			end
		end
	end

	local menuElementTypes = { "toggle", "slider", "dropbox", "textbox" }
	local doubleclickDelay = 4
	local buttonsInQue = {}

	local function SaveCurSettings() --ANCHOR figgies
		local figgy = "BitchBot v2\nmade with <3 by nata and bitch\n\n" -- screw zarzel XD (and json and classy)

		for k, v in next, menuElementTypes do
			figgy ..= v .. "s {\n"
			for k1, v1 in pairs(menu.options) do
				for k2, v2 in pairs(v1) do
					for k3, v3 in pairs(v2) do
						if v3[2] == tostring(v) and k3 ~= "Configs" and k3 ~= "Player Status" and k3 ~= "ConfigName"
						then
							figgy ..= k1 .. "|" .. k2 .. "|" .. k3 .. "|" .. tostring(v3[1]) .. "\n"
						end
					end
				end
			end
			figgy = figgy .. "}\n"
		end
		figgy = figgy .. "comboboxes {\n"
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "combobox" then
						local boolz = ""
						for k3, v3 in pairs(v2[1]) do
							boolz = boolz .. tostring(v3[2]) .. ", "
						end
						figgy = figgy .. k .. "|" .. k1 .. "|" .. k2 .. "|" .. boolz .. "\n"
					end
				end
			end
		end
		figgy = figgy .. "}\n"
		figgy = figgy .. "keybinds {\n"
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "toggle" then
						if v2[5] ~= nil then
							if v2[5][2] == "keybind" then
								local toggletype = "|" .. tostring(v2[5].toggletype)

								if v2[5][1] == nil then
									figgy = figgy
										.. k
										.. "|"
										.. k1
										.. "|"
										.. k2
										.. "|nil"
										.. "|"
										.. tostring(v2[5].toggletype)
										.. "\n"
								else
									figgy = figgy
										.. k
										.. "|"
										.. k1
										.. "|"
										.. k2
										.. "|"
										.. tostring(v2[5][1].Value)
										.. "|"
										.. tostring(v2[5].toggletype)
										.. "\n"
								end
							end
						end
					end
				end
			end
		end
		figgy = figgy .. "}\n"
		figgy = figgy .. "colorpickers {\n"
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "toggle" then
						if v2[5] ~= nil then
							if v2[5][2] == "single colorpicker" then
								local clrz = ""
								for k3, v3 in pairs(v2[5][1]) do
									clrz = clrz .. tostring(v3) .. ", "
								end
								figgy = figgy .. k .. "|" .. k1 .. "|" .. k2 .. "|" .. clrz .. "\n"
							end
						end
					end
				end
			end
		end
		figgy = figgy .. "}\n"
		figgy = figgy .. "double colorpickers {\n"
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "toggle" then
						if v2[5] ~= nil then
							if v2[5][2] == "double colorpicker" then
								local clrz1 = ""
								for k3, v3 in pairs(v2[5][1][1][1]) do
									clrz1 = clrz1 .. tostring(v3) .. ", "
								end
								local clrz2 = ""
								for k3, v3 in pairs(v2[5][1][2][1]) do
									clrz2 = clrz2 .. tostring(v3) .. ", "
								end
								figgy = figgy .. k .. "|" .. k1 .. "|" .. k2 .. "|" .. clrz1 .. "|" .. clrz2 .. "\n"
							end
						end
					end
				end
			end
		end
		figgy = figgy .. "}\n"

		return figgy
	end

	local function LoadConfig(loadedcfg)
		local lines = {}

		for s in loadedcfg:gmatch("[^\r\n]+") do
			table.insert(lines, s)
		end

		if lines[1] == "BitchBot v2" then
			local start = nil
			for i, v in next, lines do
				if v == "toggles {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")

				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					if tt[4] == "true" then
						menu.options[tt[1]][tt[2]][tt[3]][1] = true
					else
						menu.options[tt[1]][tt[2]][tt[3]][1] = false
					end
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "sliders {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")
				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					menu.options[tt[1]][tt[2]][tt[3]][1] = tonumber(tt[4])
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "dropboxs {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")

				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					local num = tonumber(tt[4])
					if num > #menu.options[tt[1]][tt[2]][tt[3]][6] then
						num = #menu.options[tt[1]][tt[2]][tt[3]][6]
					elseif num < 0 then
						num = 1
					end
					menu.options[tt[1]][tt[2]][tt[3]][1] = num
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "textboxs {" then
					start = i
					break
				end
			end
			if start ~= nil then
				local end_ = nil
				for i, v in next, lines do
					if i > start and v == "}" then
						end_ = i
						break
					end
				end
				for i = 1, end_ - start - 1 do
					local tt = string.split(lines[i + start], "|")
					if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
					then
						menu.options[tt[1]][tt[2]][tt[3]][1] = tostring(tt[4])
					end
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "comboboxes {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")
				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					local subs = string.split(tt[4], ",")

					for i, v in ipairs(subs) do
						local opt = string.gsub(v, " ", "")
						if opt == "true" then
							menu.options[tt[1]][tt[2]][tt[3]][1][i][2] = true
						else
							menu.options[tt[1]][tt[2]][tt[3]][1][i][2] = false
						end
						if i == #subs - 1 then
							break
						end
					end
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "keybinds {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")
				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]][5] ~= nil
				then
					if tt[5] ~= nil then
						local toggletype = clamp(tonumber(tt[5]), 1, 4)
						if menu.options[tt[1]][tt[2]][tt[3]][5].toggletype ~= 0 then
							menu.options[tt[1]][tt[2]][tt[3]][5].toggletype = toggletype
						end
					end

					if tt[4] == "nil" then
						menu.options[tt[1]][tt[2]][tt[3]][5][1] = nil
					else
						menu.options[tt[1]][tt[2]][tt[3]][5][1] = keyz[tonumber(tt[4])]
					end
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "colorpickers {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")
				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					local subs = string.split(tt[4], ",")

					for i, v in ipairs(subs) do
						if menu.options[tt[1]][tt[2]][tt[3]][5][1][i] == nil then
							break
						end
						local opt = string.gsub(v, " ", "")
						menu.options[tt[1]][tt[2]][tt[3]][5][1][i] = tonumber(opt)
						if i == #subs - 1 then
							break
						end
					end
				end
			end

			local start = nil
			for i, v in next, lines do
				if v == "double colorpickers {" then
					start = i
					break
				end
			end
			local end_ = nil
			for i, v in next, lines do
				if i > start and v == "}" then
					end_ = i
					break
				end
			end
			for i = 1, end_ - start - 1 do
				local tt = string.split(lines[i + start], "|")
				if menu.options[tt[1]] ~= nil and menu.options[tt[1]][tt[2]] ~= nil and menu.options[tt[1]][tt[2]][tt[3]] ~= nil
				then
					local subs = { string.split(tt[4], ","), string.split(tt[5], ",") }

					for i, v in ipairs(subs) do
						for i1, v1 in ipairs(v) do
							if menu.options[tt[1]][tt[2]][tt[3]][5][1][i][1][i1] == nil then
								break
							end
							local opt = string.gsub(v1, " ", "")
							menu.options[tt[1]][tt[2]][tt[3]][5][1][i][1][i1] = tonumber(opt)
							if i1 == #v - 1 then
								break
							end
						end
					end
				end
			end

			for k, v in pairs(menu.options) do
				for k1, v1 in pairs(v) do
					for k2, v2 in pairs(v1) do
						if v2[2] == "toggle" then
							if not v2[1] then
								for i = 0, 3 do
									v2[4][i + 1].Color = ColorRange(i, {
										[1] = { start = 0, color = THEME.panelTop },
										[2] = { start = 3, color = THEME.panelDeep },
									})
								end
							else
								for i = 0, 3 do
									v2[4][i + 1].Color = ColorRange(i, {
										[1] = { start = 0, color = RGB(menu.mc[1], menu.mc[2], menu.mc[3]) },
										[2] = {
											start = 3,
											color = RGB(menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40),
										},
									})
								end
							end
							if v2[5] ~= nil then
								if v2[5][2] == "keybind" then
									v2[5][4][2].Color = THEME.panelDeep
									v2[5][4][1].Text = KeyEnumToName(v2[5][1])
								elseif v2[5][2] == "single colorpicker" then
									v2[5][4][1].Color = RGB(v2[5][1][1], v2[5][1][2], v2[5][1][3])
									for i = 2, 3 do
										v2[5][4][i].Color = RGB(v2[5][1][1] - 40, v2[5][1][2] - 40, v2[5][1][3] - 40)
									end
								elseif v2[5][2] == "double colorpicker" then
									for i, v3 in ipairs(v2[5][1]) do
										v3[4][1].Color = RGB(v3[1][1], v3[1][2], v3[1][3])
										for i1 = 2, 3 do
											v3[4][i1].Color = RGB(v3[1][1] - 40, v3[1][2] - 40, v3[1][3] - 40)
										end
									end
								end
							end
						elseif v2[2] == "slider" then
							if v2[1] < v2[6][1] then
								v2[1] = v2[6][1]
							elseif v2[1] > v2[6][2] then
								v2[1] = v2[6][2]
							end

							local decplaces = v2.decimal and string.rep("0", math.log(1 / v2.decimal) / math.log(10))
							if decplaces and math.abs(v2[1]) < v2.decimal then
								v2[1] = 0
							end
							v2[4][5].Text = v2.custom[v2[1]] or (v2[1] == math.floor(v2[1]) and v2.decimal) and tostring(v2[1]) .. "." .. decplaces .. v2[4][6] or tostring(v2[1]) .. v2[4][6]
							-- v2[4][5].Text = tostring(v2[1]).. v2[4][6]

							for i = 1, 4 do
								v2[4][i].Size = Vector2.new((v2[3][3] - 4) * ((v2[1] - v2[6][1]) / (v2[6][2] - v2[6][1])), 2)
							end
						elseif v2[2] == "dropbox" then
							if v2[6][v2[1]] == nil then
								v2[1] = 1
							end
							v2[4][1].Text = v2[6][v2[1]]
						elseif v2[2] == "combobox" then
							local textthing = ""
							for k3, v3 in pairs(v2[1]) do
								if v3[2] then
									if textthing == "" then
										textthing = v3[1]
									else
										textthing = textthing .. ", " .. v3[1]
									end
								end
							end
							textthing = textthing ~= "" and textthing or "None"
							if string.len(textthing) > 25 then
								textthing = string_cut(textthing, 25)
							end
							v2[4][1].Text = textthing
						elseif v2[2] == "textbox" then
							v2[4].Text = v2[1]
						end
					end
				end
			end
		end
	end

	function menu.saveconfig()
		local figgy = SaveCurSettings()
		writefile(
			"MM2Hub/"
				.. menu.game
				.. "/"
				.. menu.options["Settings"]["Configuration"]["ConfigName"][1]
				.. ".bb",
			figgy
		)
		CreateNotification('Saved "' .. menu.options["Settings"]["Configuration"]["ConfigName"][1] .. '.bb"!')
		UpdateConfigs()
	end
	
	function menu.loadconfig()
		local configname = "MM2Hub/"
			.. menu.game
			.. "/"
			.. menu.options["Settings"]["Configuration"]["ConfigName"][1]
			.. ".bb"
		if not isfile(configname) then
			CreateNotification(
				'"'
					.. menu.options["Settings"]["Configuration"]["ConfigName"][1]
					.. '.bb" is not a valid config.'
			)
			return
		end
	
		local curcfg = SaveCurSettings()
		local loadedcfg = readfile(configname)
	
		if pcall(LoadConfig, loadedcfg) then
			CreateNotification('Loaded "' .. menu.options["Settings"]["Configuration"]["ConfigName"][1] .. '.bb"!')
		else
			LoadConfig(curcfg)
			CreateNotification(
				'There was an issue loading "'
					.. menu.options["Settings"]["Configuration"]["ConfigName"][1]
					.. '.bb"'
			)
		end
	end

	local function buttonpressed(bp)
		if bp.doubleclick then
			if buttonsInQue[bp] and tick() - buttonsInQue[bp] < doubleclickDelay then
				buttonsInQue[bp] = 0
			else
				for button, time in next, buttonsInQue do
					buttonsInQue[button] = 0
				end
				buttonsInQue[bp] = tick()
				return
			end
		end
		FireEvent("bb_buttonpressed", bp.tab, bp.groupbox, bp.name)
		--ButtonPressed:Fire(bp.tab, bp.groupbox, bp.name)
		if bp == menu.options["Settings"]["Cheat Settings"]["Unload Cheat"] then
			menu.fading = true
			wait()
			menu:unload()
		elseif bp == menu.options["Settings"]["Cheat Settings"]["Set Clipboard Game ID"] then
			setclipboard(game.JobId)
		elseif bp == menu.options["Settings"]["Configuration"]["Save Config"] then
			menu.saveconfig()
		elseif bp == menu.options["Settings"]["Configuration"]["Delete Config"] then
			delfile(
				"MM2Hub/"
					.. menu.game
					.. "/"
					.. menu.options["Settings"]["Configuration"]["ConfigName"][1]
					.. ".bb"
			)
			CreateNotification('Deleted "' .. menu.options["Settings"]["Configuration"]["ConfigName"][1] .. '.bb"!')
			UpdateConfigs()
		elseif bp == menu.options["Settings"]["Configuration"]["Load Config"] then
			menu.loadconfig()
		end
	end

	local function mousebutton2downfunc()
		if menu.colorpicker_open or menu.dropbox_open then
			return
		end

		for k, v in pairs(menu.options) do
			if menu.tabnames[menu.activetab] == k then
				for k1, v1 in pairs(v) do
					local pass = true
					for k3, v3 in pairs(menu.multigroups) do
						if k == k3 then
							for k4, v4 in pairs(v3) do
								for k5, v5 in pairs(v4.vals) do
									if k1 == k5 then
										pass = v5
									end
								end
							end
						end
					end

					if pass then
						for k2, v2 in pairs(v1) do --ANCHOR more menu bs
							if v2[2] == "toggle" then
								if v2[5] ~= nil then
									if v2[5][2] == "keybind" then
										if menu:MouseInMenu(v2[5][3][1], v2[5][3][2], 44, 16) then
											if menu.keybind_open ~= v2 and v2[5].toggletype ~= 0 then
												menu.keybind_open = v2
												set_modeselect(
													true,
													v2[5][3][1] + menu.x,
													v2[5][3][2] + 16 + menu.y,
													v2[5].toggletype
												)
											else
												menu.keybind_open = nil
												set_modeselect(false, 20, 20, 1)
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	local function mousebutton1downfunc() --ANCHOR menu mouse down func
		menu.dropbox_open = nil
		menu.textboxopen = false

		set_modeselect(false, 20, 20, 1)
		if menu.keybind_open then
			local key = menu.keybind_open
			local foundkey = false
			for i = 1, 4 do
				if menu:MouseInMenu(key[5][3][1], key[5][3][2] + 16 + ((i - 1) * 21), 70, 21) then
					foundkey = true
					menu.keybind_open[5].toggletype = i
					menu.keybind_open[5].relvalue = false
				end
			end
			menu.keybind_open = nil
			if foundkey then
				return
			end
		end

		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "dropbox" and v2[5] then
						if not menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 24 * (#v2[6] + 1) + 3) then
							set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
							v2[5] = false
						else
							menu.dropbox_open = v2
						end
					end
					if v2[2] == "combobox" and v2[5] then
						if not menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 24 * (#v2[1] + 1) + 3) then
							set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
							v2[5] = false
						else
							menu.dropbox_open = v2
						end
					end
					if v2[2] == "toggle" then
						if v2[5] ~= nil then
							if v2[5][2] == "keybind" then
								if v2[5][5] == true then
									v2[5][4][2].Color = THEME.panelDeep
									v2[5][5] = false
								end
							elseif v2[5][2] == "single colorpicker" then
								if v2[5][5] == true then
									if not menu:MouseInColorPicker(0, 0, cp.w, cp.h) then
										set_colorpicker(false, { 255, 0, 0 }, nil, false, "hahaha", 400, 200)
										v2[5][5] = false
										menu.colorpicker_open = nil
										menu.colorpicker_open = nil
									end
								end
							elseif v2[5][2] == "double colorpicker" then
								for k3, v3 in pairs(v2[5][1]) do
									if v3[5] == true then
										if not menu:MouseInColorPicker(0, 0, cp.w, cp.h) then
											set_colorpicker(false, { 255, 0, 0 }, nil, false, "hahaha", 400, 200)
											v3[5] = false
											menu.colorpicker_open = nil
											menu.colorpicker_open = nil
										end
									end
								end
							end
						end
					end
					if v2[2] == "textbox" and v2[5] then
						v2[4].Color = RGB(255, 255, 255)
						v2[5] = false
						v2[4].Text = v2[1]
					end
				end
			end
		end
		for i = 1, #menutable do
			if menu:MouseInMenu(
					10 + ((i - 1) * math.floor((menu.w - 20) / #menutable)),
					27,
					math.floor((menu.w - 20) / #menutable),
					32
				)
			then
				menu.activetab = i
				setActiveTab(menu.activetab)
				menu:SetMenuPos(menu.x, menu.y)
				set_tooltip(nil, nil, nil, false)
			end
		end
		if menu.colorpicker_open then
			if menu:MouseInColorPicker(197, cp.h - 25, 75, 20) then
				local tempclr = Color3.fromHSV(cp.hsv.h, cp.hsv.s, cp.hsv.v)
				menu.colorpicker_open[4][1].Color = tempclr
				for i = 2, 3 do
					menu.colorpicker_open[4][i].Color = RGB(
						math.floor(tempclr.R * 255) - 40,
						math.floor(tempclr.G * 255) - 40,
						math.floor(tempclr.B * 255) - 40
					)
				end
				if cp.alpha then
					menu.colorpicker_open[1] = {
						math.floor(tempclr.R * 255),
						math.floor(tempclr.G * 255),
						math.floor(tempclr.B * 255),
						cp.hsv.a,
					}
				else
					menu.colorpicker_open[1] = {
						math.floor(tempclr.R * 255),
						math.floor(tempclr.G * 255),
						math.floor(tempclr.B * 255),
					}
				end
				menu.colorpicker_open = nil
				menu.colorpicker_open = nil
				set_colorpicker(false, { 255, 0, 0 }, nil, false, "hahaha", 400, 200)
			end
			if menu:MouseInColorPicker(264, 2, 14, 14) then
				menu.colorpicker_open = nil
				menu.colorpicker_open = nil
				set_colorpicker(false, { 255, 0, 0 }, nil, false, "hahaha", 400, 200)
			end
			if menu:MouseInColorPicker(10, 23, 160, 160) then
				cp.dragging_m = true
			elseif menu:MouseInColorPicker(176, 23, 14, 160) then
				cp.dragging_r = true
			elseif menu:MouseInColorPicker(10, 189, 160, 14) and cp.alpha then
				cp.dragging_b = true
			end

			if menu:MouseInColorPicker(197, 37, 75, 20) then
				menu.copied_clr = newcolor.Color
			elseif menu:MouseInColorPicker(197, 57, 75, 20) then
				if menu.copied_clr ~= nil then
					local cpa = false
					local clrtable = { menu.copied_clr.R * 255, menu.copied_clr.G * 255, menu.copied_clr.B * 255 }
					if menu.colorpicker_open[1][4] ~= nil then
						cpa = true
						table.insert(clrtable, menu.colorpicker_open[1][4])
					end

					set_colorpicker(true, clrtable, menu.colorpicker_open, cpa, menu.colorpicker_open[6], cp.x, cp.y)
					local oldclr = menu.colorpicker_open[4][1].Color
					if menu.colorpicker_open[1][4] ~= nil then
						set_oldcolor(oldclr.R * 255, oldclr.G * 255, oldclr.B * 255, menu.colorpicker_open[1][4])
					else
						set_oldcolor(oldclr.R * 255, oldclr.G * 255, oldclr.B * 255)
					end
				end
			end

			if menu:MouseInColorPicker(197, 91, 75, 40) then
				menu.copied_clr = oldcolor.Color
			end
		else
			for k, v in pairs(menu.multigroups) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						local c_pos = v1.drawn.click_pos
						--local selected = v1.drawn.bar
						local selected_pos = v1.drawn.barpos

						for k2, v2 in pairs(v1.drawn.click_pos) do
							if menu:MouseInMenu(v2.x, v2.y, v2.width, v2.height) then
								for _k, _v in pairs(v1.vals) do
									if _k == v2.name then
										v1.vals[_k] = true
									else
										v1.vals[_k] = false
									end
								end

								local settab = v2.num
								for _k, _v in pairs(v1.drawn.bar) do
									menu.postable[_v.postable][2] = selected_pos[settab].pos
									_v.drawn.Size = Vector2.new(selected_pos[settab].length, 2)
								end

								for i, v in pairs(v1.drawn.nametext) do
									if i == v2.num then
										v.Color = RGB(255, 255, 255)
									else
										v.Color = THEME.text
									end
								end

								menu:set_menu_visibility(true)
								setActiveTab(menu.activetab)
								menu:SetMenuPos(menu.x, menu.y)
							end
						end
					end
				end
			end
			local newdropbox_open
			for k, v in pairs(menu.options) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						local pass = true
						for k3, v3 in pairs(menu.multigroups) do
							if k == k3 then
								for k4, v4 in pairs(v3) do
									for k5, v5 in pairs(v4.vals) do
										if k1 == k5 then
											pass = v5
										end
									end
								end
							end
						end

						if pass then
							for k2, v2 in pairs(v1) do
								if v2[2] == "toggle" and not menu.dropbox_open then
									if menu:MouseInMenu(v2[3][1], v2[3][2], 30 + labelWidth(v2), 16) then
										if v2[6] then
											if menu:GetVal(
													"Settings",
													"Cheat Settings",
													"Allow Unsafe Features"
												) and v2[1] == false
											then
												v2[1] = true
											else
												v2[1] = false
											end
										else
											v2[1] = not v2[1]
										end
										if not v2[1] then
											for i = 0, 3 do
												v2[4][i + 1].Color = ColorRange(i, {
													[1] = { start = 0, color = THEME.panelTop },
													[2] = { start = 3, color = THEME.panelDeep },
												})
											end
										else
											for i = 0, 3 do
												v2[4][i + 1].Color = ColorRange(i, {
													[1] = {
														start = 0,
														color = RGB(menu.mc[1], menu.mc[2], menu.mc[3]),
													},
													[2] = {
														start = 3,
														color = RGB(
															menu.mc[1] - 40,
															menu.mc[2] - 40,
															menu.mc[3] - 40
														),
													},
												})
											end
										end
										--TogglePressed:Fire(k1, k2, v2)
										FireEvent("bb_togglepressed", k1, k2, v2)
									end
									if v2[5] ~= nil then
										if v2[5][2] == "keybind" then
											if menu:MouseInMenu(v2[5][3][1], v2[5][3][2], 44, 16) then
												v2[5][4][2].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
												v2[5][5] = true
											end
										elseif v2[5][2] == "single colorpicker" then
											if menu:MouseInMenu(v2[5][3][1], v2[5][3][2], 28, 14) then
												v2[5][5] = true
												menu.colorpicker_open = v2[5]
												menu.colorpicker_open = v2[5]
												if v2[5][1][4] ~= nil then
													set_colorpicker(
														true,
														v2[5][1],
														v2[5],
														true,
														v2[5][6],
														LOCAL_MOUSE.x,
														LOCAL_MOUSE.y + 36
													)
												else
													set_colorpicker(
														true,
														v2[5][1],
														v2[5],
														false,
														v2[5][6],
														LOCAL_MOUSE.x,
														LOCAL_MOUSE.y + 36
													)
												end
											end
										elseif v2[5][2] == "double colorpicker" then
											for k3, v3 in pairs(v2[5][1]) do
												if menu:MouseInMenu(v3[3][1], v3[3][2], 28, 14) then
													v3[5] = true
													menu.colorpicker_open = v3
													menu.colorpicker_open = v3
													if v3[1][4] ~= nil then
														set_colorpicker(
															true,
															v3[1],
															v3,
															true,
															v3[6],
															LOCAL_MOUSE.x,
															LOCAL_MOUSE.y + 36
														)
													else
														set_colorpicker(
															true,
															v3[1],
															v3,
															false,
															v3[6],
															LOCAL_MOUSE.x,
															LOCAL_MOUSE.y + 36
														)
													end
												end
											end
										end
									end
								elseif v2[2] == "slider" and not menu.dropbox_open then
									if menu:MouseInMenu(v2[7][1], v2[7][2], 22, 13) then
										local stepval = 1
										if v2.stepsize then
											stepval = v2.stepsize
										end
										if menu:modkeydown("shift", "left") then
											stepval = 0.1
										end
										if menu:MouseInMenu(v2[7][1], v2[7][2], 11, 13) then
											v2[1] -= stepval
										elseif menu:MouseInMenu(v2[7][1] + 11, v2[7][2], 11, 13) then
											v2[1] += stepval
										end

										if v2[1] < v2[6][1] then
											v2[1] = v2[6][1]
										elseif v2[1] > v2[6][2] then
											v2[1] = v2[6][2]
										end
										local decplaces = v2.decimal and string.rep("0", math.log(1 / v2.decimal) / math.log(10))
										if decplaces and math.abs(v2[1]) < v2.decimal then
											v2[1] = 0
										end
										v2[4][5].Text = v2.custom[v2[1]] or (v2[1] == math.floor(v2[1]) and v2.decimal) and tostring(v2[1]) .. "." .. decplaces .. v2[4][6] or tostring(v2[1]) .. v2[4][6]

										for i = 1, 4 do
											v2[4][i].Size = Vector2.new(
												(v2[3][3] - 4) * ((v2[1] - v2[6][1]) / (v2[6][2] - v2[6][1])),
												2
											)
										end
									elseif menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 28) then
										v2[5] = true
									end
								elseif v2[2] == "dropbox" then
									if menu.dropbox_open then
										if v2 ~= menu.dropbox_open then
											continue
										end
									end
									if menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 36) then
										if not v2[5] then
											set_dropboxthingy(
												true,
												v2[3][1] + menu.x + 1,
												v2[3][2] + menu.y + 13,
												v2[3][3],
												v2[1],
												v2[6]
											)
											v2[5] = true
											newdropbox_open = v2
										else
											set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
											v2[5] = false
											newdropbox_open = nil
										end
									elseif menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 24 * (#v2[6] + 1) + 3) and v2[5]
									then
										for i = 1, #v2[6] do
											if menu:MouseInMenu(
													v2[3][1],
													v2[3][2] + 36 + ((i - 1) * 21),
													v2[3][3],
													21
												)
											then
												v2[4][1].Text = v2[6][i]
												v2[1] = i
												set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
												v2[5] = false
												newdropbox_open = nil
											end
										end

										if v2 == menu.options["Settings"]["Configuration"]["Configs"] then
											local textbox = menu.options["Settings"]["Configuration"]["ConfigName"]
											local relconfigs = GetConfigs()
											textbox[1] = relconfigs[menu.options["Settings"]["Configuration"]["Configs"][1]]
											textbox[4].Text = textbox[1]
										end
									end
								elseif v2[2] == "combobox" then
									if menu.dropbox_open then
										if v2 ~= menu.dropbox_open then
											continue
										end
									end
									if menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 36) then
										if not v2[5] then
											set_comboboxthingy(
												true,
												v2[3][1] + menu.x + 1,
												v2[3][2] + menu.y + 13,
												v2[3][3],
												v2[1],
												v2[6]
											)
											v2[5] = true
											newdropbox_open = v2
										else
											set_dropboxthingy(false, 400, 200, 160, 1, { "HI q", "HI q", "HI q" })
											v2[5] = false
											newdropbox_open = nil
										end
									elseif menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 24 * (#v2[1] + 1) + 3) and v2[5]
									then
										for i = 1, #v2[1] do
											if menu:MouseInMenu(
													v2[3][1],
													v2[3][2] + 36 + ((i - 1) * 22),
													v2[3][3],
													23
												)
											then
												v2[1][i][2] = not v2[1][i][2]
												local textthing = ""
												for k, v in pairs(v2[1]) do
													if v[2] then
														if textthing == "" then
															textthing = v[1]
														else
															textthing = textthing .. ", " .. v[1]
														end
													end
												end
												textthing = textthing ~= "" and textthing or "None"
												if string.len(textthing) > 25 then
													textthing = string_cut(textthing, 25)
												end
												v2[4][1].Text = textthing
												set_comboboxthingy(
													true,
													v2[3][1] + menu.x + 1,
													v2[3][2] + menu.y + 13,
													v2[3][3],
													v2[1],
													v2[6]
												)
											end
										end
									end
								elseif v2[2] == "button" and not menu.dropbox_open then
									if menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 22) then
										if not v2[1] then
											buttonpressed(v2)
											if k2 == "Unload Cheat" then
												return
											end
											for i = 0, 8 do
												v2[4][i + 1].Color = ColorRange(i, {
													[1] = { start = 0, color = THEME.panelBody },
													[2] = { start = 8, color = THEME.panelTop },
												})
											end
											v2[1] = true
										end
									end
								elseif v2[2] == "textbox" and not menu.dropbox_open then
									if menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 22) then
										if not v2[5] then
											menu.textboxopen = v2

											v2[4].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
											v2[5] = true
										end
									end
								elseif v2[2] == "list" then
									--[[
									menu.options[v.name][v1.name][v2.name] = {}
									menu.options[v.name][v1.name][v2.name][4] = Draw:List(v2.name, v1.x + 8, v1.y + y_pos, v1.width - 16, v2.size, v2.columns, tabz[k])
									menu.options[v.name][v1.name][v2.name][1] = nil
									menu.options[v.name][v1.name][v2.name][2] = v2.type
									menu.options[v.name][v1.name][v2.name][3] = 1
									menu.options[v.name][v1.name][v2.name][5] = {}
									menu.options[v.name][v1.name][v2.name][6] = v2.size
									menu.options[v.name][v1.name][v2.name][7] = v2.columns
									menu.options[v.name][v1.name][v2.name][8] = {v1.x + 8, v1.y + y_pos, v1.width - 16}
									]]
									--
									if #v2[5] > v2[6] then
										for i = 1, v2[6] do
											if menu:MouseInMenu(v2[8][1], v2[8][2] + (i * 22) - 5, v2[8][3], 22)
											then
												if v2[1] == tostring(v2[5][i + v2[3] - 1][1][1]) then
													v2[1] = nil
												else
													v2[1] = tostring(v2[5][i + v2[3] - 1][1][1])
												end
											end
										end
									else
										for i = 1, #v2[5] do
											if menu:MouseInMenu(v2[8][1], v2[8][2] + (i * 22) - 5, v2[8][3], 22)
											then
												if v2[1] == tostring(v2[5][i + v2[3] - 1][1][1]) then
													v2[1] = nil
												else
													v2[1] = tostring(v2[5][i + v2[3] - 1][1][1])
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
			menu.dropbox_open = newdropbox_open
		end
		for k, v in pairs(menu.options) do
			for k1, v1 in pairs(v) do
				for k2, v2 in pairs(v1) do
					if v2[2] == "toggle" then
						if v2[6] then
							if not menu:GetVal("Settings", "Cheat Settings", "Allow Unsafe Features") then
								v2[1] = false
								for i = 0, 3 do
									v2[4][i + 1].Color = ColorRange(i, {
										[1] = { start = 0, color = THEME.panelTop },
										[2] = { start = 3, color = THEME.panelDeep },
									})
								end
							end
						end
					end
				end
			end
		end
		if menu.open then
			if menu.options["Settings"]["Cheat Settings"]["Menu Accent"][1] then
				local clr = menu.options["Settings"]["Cheat Settings"]["Menu Accent"][5][1]
				menu.mc = { clr[1], clr[2], clr[3] }
			else
				menu.mc = A()
			end
			menu:set_menu_clr(menu.mc[1], menu.mc[2], menu.mc[3])

			local wme = menu:GetVal("Settings", "Cheat Settings", "Watermark")
			for k, v in pairs(menu.watermark.rect) do
				v.Visible = wme
			end
			menu.watermark.text[1].Visible = wme
		end
	end

	local function mousebutton1upfunc()
		cp.dragging_m = false
		cp.dragging_r = false
		cp.dragging_b = false
		for k, v in pairs(menu.options) do
			if menu.tabnames[menu.activetab] == k then
				for k1, v1 in pairs(v) do
					for k2, v2 in pairs(v1) do
						if v2[2] == "slider" and v2[5] then
							v2[5] = false
						end
						if v2[2] == "button" and v2[1] then
							for i = 0, 8 do
								v2[4][i + 1].Color = ColorRange(i, {
									[1] = { start = 0, color = THEME.panelTop },
									[2] = { start = 8, color = THEME.panelBody },
								})
							end
							v2[1] = false
						end
					end
				end
			end
		end
	end

	local clickspot_x, clickspot_y, original_menu_x, original_menu_y = 0, 0, 0, 0

	menu.connections.mwf = LOCAL_MOUSE.WheelForward:Connect(function()
		if menu.open then
			for k, v in pairs(menu.options) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						for k2, v2 in pairs(v1) do
							if v2[2] == "list" then
								if v2[3] > 1 then
									v2[3] -= 1
								end
							end
						end
					end
				end
			end
		end
	end)

	menu.connections.mwb = LOCAL_MOUSE.WheelBackward:Connect(function()
		if menu.open then
			for k, v in pairs(menu.options) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						for k2, v2 in pairs(v1) do
							if v2[2] == "list" then
								if v2[5][v2[3] + v2[6]] ~= nil then
									v2[3] += 1
								end
							end
						end
					end
				end
			end
		end
	end)

	function menu:set_menu_alphaparency(transparency)
		for k, v in pairs(bbmouse) do
			v.Transparency = transparency / 255
		end
		for k, v in pairs(bbmenu) do
			v.Transparency = transparency / 255
		end
		for k, v in pairs(tabz[menu.activetab]) do
			v.Transparency = transparency / 255
		end
	end

	function menu:set_menu_visibility(visible)
		for k, v in pairs(bbmouse) do
			v.Visible = visible
		end
		for k, v in pairs(bbmenu) do
			v.Visible = visible
		end
		for k, v in pairs(tabz[menu.activetab]) do
			v.Visible = visible
		end

		if visible then
			for k, v in pairs(menu.multigroups) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						for k2, v2 in pairs(v1.vals) do
							for k3, v3 in pairs(menu.mgrouptabz[k][k2]) do
								v3.Visible = v2
							end
						end
					end
				end
			end
		end
	end

	menu:set_menu_alphaparency(0)
	menu:set_menu_visibility(false)
	menu.lastActive = true
	menu.open = false
	menu.windowactive = true
	menu.connections.mousemoved = MouseMoved:connect(function(b)
		menu.windowactive = iswindowactive() or b
	end)

	-- Soft falling snow, drawn inside the menu rect.
	-- Circles with NumSides 12, varying radius and alpha -- round anti-aliased dots
	-- that drift sideways, not square pixel flakes. Positions are kept in menu space
	-- and added to menu.x/menu.y each frame, so the snow follows the window when you
	-- drag it and hides when the menu closes. Note Drawing transparency is inverted
	-- here, same as the rest of this file: 1 is opaque, 0 is invisible.
	local Snow = {}
	do
		local flakes, elapsed, hidden = {}, 0, false

		function Snow.destroy()
			for i = #flakes, 1, -1 do
				pcall(function() flakes[i].d:Remove() end)
				flakes[i] = nil
			end
		end

		function Snow.build()
			Snow.destroy()
			if not THEME.snow.on then
				return
			end
			local ice = THEME.ice
			local count = THEME.snow.count
			if THEME.mobile.halveSnow and INPUT_SERVICE.TouchEnabled then
				count = math.floor(count / 2)
			end
			for i = 1, count do
				local depth = math.random() -- 0 far and faint, 1 near and quick
				local flake = Drawing.new("Circle")
				flake.Filled = true
				flake.NumSides = 12
				flake.Thickness = 1
				flake.Visible = false
				flake.Radius = 0.8 + depth * 1.9
				flake.Transparency = 0.42 + depth * 0.5
				flake.Color = Color3.fromRGB(
					clamp(ice[1] + math.random(-14, 6), 0, 255),
					clamp(ice[2] + math.random(-8, 6), 0, 255),
					clamp(ice[3] + math.random(-4, 4), 0, 255)
				)
				flakes[i] = {
					d = flake,
					x = math.random() * menu.w,
					y = math.random() * menu.h,
					fall = THEME.snow.speed * (0.45 + depth),
					sway = THEME.snow.sway * (0.3 + depth),
					rate = 0.6 + math.random() * 1.1,
					phase = math.random() * 6.2831853,
				}
			end
		end

		function Snow.step(dt)
			local count = #flakes
			if count == 0 then
				return
			end
			if menu.open and not menu.fading and not menu.unloaded then
				elapsed = elapsed + dt
				hidden = false
				for i = 1, count do
					local f = flakes[i]
					f.y = f.y + f.fall * dt
					if f.y > menu.h - 2 then
						f.y = -2
						f.x = math.random() * menu.w
					end
					local x = clamp(f.x + math.sin(elapsed * f.rate + f.phase) * f.sway, 2, menu.w - 2)
					f.d.Position = Vector2.new(menu.x + x, menu.y + f.y)
					f.d.Visible = true
				end
			elseif not hidden then
				hidden = true
				for i = 1, count do
					flakes[i].d.Visible = false
				end
			end
		end
	end

	Snow.build()

	-- Touch toggle. There is no RightShift on a phone, so without this the menu
	-- cannot be opened at all on mobile. A round button that can be dragged out of
	-- the way; a press that travels more than 8px is a drag, not a tap. This is the
	-- only Instance the library creates -- everything else is Drawing -- so if the
	-- executor will not give us a GUI parent it fails quietly and desktop is
	-- unaffected.
	local MobileButton = {}
	do
		local gui, conns = nil, {}

		function MobileButton.destroy()
			for i = #conns, 1, -1 do
				pcall(function() conns[i]:Disconnect() end)
				conns[i] = nil
			end
			if gui then
				pcall(function() gui:Destroy() end)
				gui = nil
			end
		end

		function MobileButton.build()
			MobileButton.destroy()
			if not THEME.mobile.toggleButton or not INPUT_SERVICE.TouchEnabled then
				return
			end

			local ok = pcall(function()
				local size = THEME.mobile.buttonSize
				gui = Instance.new("ScreenGui")
				gui.Name = "snowfall"
				gui.ResetOnSpawn = false
				gui.IgnoreGuiInset = true
				gui.DisplayOrder = 10
				gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
				gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")

				local button = Instance.new("TextButton")
				button.Size = UDim2.fromOffset(size, size)
				button.Position = UDim2.new(0, 18, 0.5, -size / 2)
				button.BackgroundColor3 = THEME.panelBody
				button.BackgroundTransparency = 0.12
				button.BorderSizePixel = 0
				button.AutoButtonColor = false
				button.Text = "\u{2744}"
				button.TextColor3 = THEME.accentC
				button.TextSize = math.floor(size * 0.5)
				button.Font = Enum.Font.GothamBold
				button.Parent = gui

				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(1, 0)
				corner.Parent = button

				local stroke = Instance.new("UIStroke")
				stroke.Color = THEME.accentC
				stroke.Thickness = 2
				stroke.Transparency = 0.3
				stroke.Parent = button

				local held, startInput, startPos, travelled

				conns[#conns + 1] = button.InputBegan:Connect(function(input)
					if
						input.UserInputType == Enum.UserInputType.Touch
						or input.UserInputType == Enum.UserInputType.MouseButton1
					then
						held, startInput, startPos, travelled = input, input.Position, button.Position, 0
						stroke.Transparency = 0
					end
				end)

				conns[#conns + 1] = INPUT_SERVICE.InputChanged:Connect(function(input)
					if not held then
						return
					end
					if input == held or input.UserInputType == Enum.UserInputType.MouseMovement then
						local delta = input.Position - startInput
						travelled = math.max(travelled, math.abs(delta.X) + math.abs(delta.Y))
						button.Position = UDim2.new(
							startPos.X.Scale,
							startPos.X.Offset + delta.X,
							startPos.Y.Scale,
							startPos.Y.Offset + delta.Y
						)
					end
				end)

				conns[#conns + 1] = INPUT_SERVICE.InputEnded:Connect(function(input)
					if not held or input ~= held then
						return
					end
					stroke.Transparency = 0.3
					if travelled < 8 and not menu.fading and not menu.unloaded then
						-- same path RightShift takes: the render loop resolves the fade
						menu.fading = true
						menu.fadestart = tick()
					end
					held = nil
				end)
			end)

			if not ok then
				MobileButton.destroy()
			end
		end
	end

	MobileButton.build()

	local function renderSteppedMenu(fdt)
		mouseCache = nil
		menu.dt = fdt
		if menu.unloaded then
			return
		end
		Snow.step(fdt)
		SCREEN_SIZE = Camera.ViewportSize
		-- i pasted the old menu working ingame shit from the old source nate pls fix ty
		-- this is the really shitty alive check that we've been using since day one
		-- removed it :DDD
		-- im keepin all of our comments they're fun to look at
		-- i wish it showed comment dates that would be cool
		-- nah that would suck fk u (comment made on 3/4/2021 3:35 pm est by bitch)

		if menu.lastActive ~= menu.windowactive then
			setfpscap(menu.windowactive and (maxfps or 144) or 15)
		end

		menu.lastActive = menu.windowactive
		for button, time in next, buttonsInQue do
			if time and tick() - time < doubleclickDelay then
				button[4].text.Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
				button[4].text.Text = "Confirm?"
			else
				button[4].text.Color = Color3.new(1, 1, 1)
				button[4].text.Text = button.name
			end
		end
		-- Cursor ownership, one block, one owner.
		--
		-- This used to be a single line asserting MouseBehavior every frame: Default
		-- while the menu was open, LockCenter while it was closed. Closing the menu
		-- therefore pinned the cursor to the centre of the screen and re-pinned it
		-- every frame, so nothing could free it -- that is the cursor lock. LockCenter
		-- is a first-person assumption and wrong for this game regardless.
		--
		-- Now the menu borrows the cursor while it is up and hands it back when it
		-- goes away, and writes nothing at all in between. Only where a mouse exists:
		-- a touch device has no pointer to borrow.
		if Platform.hasMouse() then
			if menu.open or menu.fading then
				if not menu.tookCursor then
					menu.tookCursor = true
					menu.prevMouseBehavior = INPUT_SERVICE.MouseBehavior
					menu.prevMouseIcon = INPUT_SERVICE.MouseIconEnabled
				end
				-- re-asserted, because the game competes for both while we hold them
				if INPUT_SERVICE.MouseBehavior ~= Enum.MouseBehavior.Default then
					INPUT_SERVICE.MouseBehavior = Enum.MouseBehavior.Default
				end
				if INPUT_SERVICE.MouseIconEnabled then
					INPUT_SERVICE.MouseIconEnabled = false
				end
			elseif menu.tookCursor then
				menu:release_cursor()
			end
		end
        --[[ if menu.open then
			if client.char.alive then
				INPUT_SERVICE.MouseBehavior = Enum.MouseBehavior.Default
			else
				INPUT_SERVICE.MouseIconEnabled = false
			end
		else
			if client.char.alive then
				INPUT_SERVICE.MouseBehavior = Enum.MouseBehavior.LockCenter
				INPUT_SERVICE.MouseIconEnabled = false
			else
				INPUT_SERVICE.MouseBehavior = Enum.MouseBehavior.Default
				INPUT_SERVICE.MouseIconEnabled = true
			end
		end ]]
		if menu.open then
			if menu.backspaceheld then
				local dt = tick() - menu.backspacetime
				if dt > 0.4 then
					menu.backspaceflags += 1
					if menu.backspaceflags % 5 == 0 then
						local textbox = menu.textboxopen
						textbox[1] = string.sub(textbox[1], 0, #textbox[1] - 1)
						textbox[4].Text = textbox[1] .. "|"
					end
				end
			end
		end
		if menu.fading then
			if menu.open then
				local timesincefade = tick() - menu.fadestart
				local fade_amount = 255 - math.floor((timesincefade * 10) * 255)
				set_plusminus(0, 20, 20)
				menu:set_menu_alphaparency(fade_amount)
				if fade_amount <= 0 then
					menu.open = false
					menu.fading = false
					menu:set_menu_alphaparency(0)
					menu:set_menu_visibility(false)
				else
					menu:set_menu_alphaparency(fade_amount)
				end
			else
				menu:set_menu_visibility(true)
				setActiveTab(menu.activetab)
				local timesincefade = tick() - menu.fadestart
				local fade_amount = math.floor((timesincefade * 10) * 255)
				menu.fadeamount = fade_amount
				menu:set_menu_alphaparency(fade_amount)
				if fade_amount >= 255 then
					menu.open = true
					menu.fading = false
					menu:set_menu_alphaparency(255)
				else
					menu:set_menu_alphaparency(fade_amount)
				end
			end
		end
		menu:set_mouse_pos(LOCAL_MOUSE.x, LOCAL_MOUSE.y)
		set_tooltip(nil, nil, nil, false, fdt)
		if menu.open or menu.fading then
			set_plusminus(0, 20, 20)
			for k, v in pairs(menu.options) do
				if menu.tabnames[menu.activetab] == k then
					for k1, v1 in pairs(v) do
						local pass = true
						for k3, v3 in pairs(menu.multigroups) do
							if k == k3 then
								for k4, v4 in pairs(v3) do
									for k5, v5 in pairs(v4.vals) do
										if k1 == k5 then
											pass = v5
										end
									end
								end
							end
						end

						if pass then
							for k2, v2 in pairs(v1) do
								if v2[2] == "toggle" then
									if not menu.dropbox_open and not menu.colorpicker_open then
										if menu.open and menu:MouseInMenu(v2[3][1], v2[3][2], 30 + labelWidth(v2), 16)
										then
											if v2.tooltip then
												set_tooltip(
													menu.x + v2[3][1],
													menu.y + v2[3][2] + 18,
													v2.tooltip,
													true,
													fdt * 2--[[this is really fucking stupid]]
												)
											end
										end
									end
								elseif v2[2] == "slider" then
									if v2[5] then
										local new_val = (v2[6][2] - v2[6][1])  * (
												(
													LOCAL_MOUSE.x
													- menu.x
													- v2[3][1]
												) / v2[3][3]
											)
										v2[1] = (
												not v2.decimal and math.floor(new_val) or math.floor(new_val / v2.decimal) * v2.decimal
											) + v2[6][1]
										if v2[1] < v2[6][1] then
											v2[1] = v2[6][1]
										elseif v2[1] > v2[6][2] then
											v2[1] = v2[6][2]
										end
										local decplaces = v2.decimal and string.rep("0", math.log(1 / v2.decimal) / math.log(10))
										if decplaces and math.abs(v2[1]) < v2.decimal then
											v2[1] = 0
										end

										v2[4][5].Text = v2.custom[v2[1]] or (v2[1] == math.floor(v2[1]) and v2.decimal) and tostring(v2[1]) .. "." .. decplaces .. v2[4][6] or tostring(v2[1]) .. v2[4][6]
										for i = 1, 4 do
											v2[4][i].Size = Vector2.new(
												(v2[3][3] - 4) * ((v2[1] - v2[6][1]) / (v2[6][2] - v2[6][1])),
												2
											)
										end
										set_plusminus(1, v2[7][1], v2[7][2])
									else
										if not menu.dropbox_open then
											if menu:MouseInMenu(v2[3][1], v2[3][2], v2[3][3], 28) then
												if menu:MouseInMenu(v2[7][1], v2[7][2], 22, 13) then
													if menu:MouseInMenu(v2[7][1], v2[7][2], 11, 13) then
														set_plusminus(2, v2[7][1], v2[7][2])
													elseif menu:MouseInMenu(v2[7][1] + 11, v2[7][2], 11, 13) then
														set_plusminus(3, v2[7][1], v2[7][2])
													end
												else
													set_plusminus(1, v2[7][1], v2[7][2])
												end
											end
										end
									end
								elseif v2[2] == "list" then
									for k3, v3 in pairs(v2[4].liststuff) do
										for i, v4 in ipairs(v3) do
											for i1, v5 in ipairs(v4) do
												v5.Visible = false
											end
										end
									end
									for i = 1, v2[6] do
										if v2[5][i + v2[3] - 1] ~= nil then
											for i1 = 1, v2[7] do
												v2[4].liststuff.words[i][i1].Text = v2[5][i + v2[3] - 1][i1][1]
												v2[4].liststuff.words[i][i1].Visible = true

												if v2[5][i + v2[3] - 1][i1][1] == v2[1] and i1 == 1 then
													if menu.options["Settings"]["Cheat Settings"]["Menu Accent"][1]
													then
														local clr = menu.options["Settings"]["Cheat Settings"]["Menu Accent"][5][1]
														v2[4].liststuff.words[i][i1].Color = RGB(clr[1], clr[2], clr[3])
													else
														v2[4].liststuff.words[i][i1].Color = RGB(menu.mc[1], menu.mc[2], menu.mc[3])
													end
												else
													v2[4].liststuff.words[i][i1].Color = v2[5][i + v2[3] - 1][i1][2]
												end
											end
											for k3, v3 in pairs(v2[4].liststuff.rows[i]) do
												v3.Visible = true
											end
										elseif v2[3] > 1 then
											v2[3] -= 1
										end
									end
									if v2[3] == 1 then
										for k3, v3 in pairs(v2[4].uparrow) do
											if v3.Visible then
												v3.Visible = false
											end
										end
									else
										for k3, v3 in pairs(v2[4].uparrow) do
											if not v3.Visible then
												v3.Visible = true
												menu:SetMenuPos(menu.x, menu.y)
											end
										end
									end
									if v2[5][v2[3] + v2[6]] == nil then
										for k3, v3 in pairs(v2[4].downarrow) do
											if v3.Visible then
												v3.Visible = false
											end
										end
									else
										for k3, v3 in pairs(v2[4].downarrow) do
											if not v3.Visible then
												v3.Visible = true
												menu:SetMenuPos(menu.x, menu.y)
											end
										end
									end
								end
							end
						end
					end
				end
			end
			menu.inmenu = LOCAL_MOUSE.x > menu.x and LOCAL_MOUSE.x < menu.x + menu.w and LOCAL_MOUSE.y > menu.y - 32 and LOCAL_MOUSE.y < menu.y + menu.h
			menu.inmiddlemenu = LOCAL_MOUSE.x > menu.x + 9 and LOCAL_MOUSE.x < menu.x + menu.w - 9 and LOCAL_MOUSE.y > menu.y - 9 and LOCAL_MOUSE.y < menu.y + menu.h - 47
			if (
					--[[(
						LOCAL_MOUSE.x > menu.x and LOCAL_MOUSE.x < menu.x + menu.w and LOCAL_MOUSE.y > menu.y - 32 and LOCAL_MOUSE.y < menu.y - 11
					)]]
					(
						menu.inmenu and 
						not menu.inmiddlemenu
					) or menu.dragging
				) and not menu.dontdrag
			then
				if menu.mousedown then
					if not menu.dragging then
						clickspot_x = LOCAL_MOUSE.x
						clickspot_y = LOCAL_MOUSE.y - 36 original_menu_X = menu.x original_menu_y = menu.y
						menu.dragging = true
					end
					menu.x = (original_menu_X - clickspot_x) + LOCAL_MOUSE.x
					menu.y = (original_menu_y - clickspot_y) + LOCAL_MOUSE.y - 36
					if menu.y < 0 then
						menu.y = 0
					end
					if menu.x < -menu.w / 4 * 3 then
						menu.x = -menu.w / 4 * 3
					end
					if menu.x + menu.w / 4 > SCREEN_SIZE.x then
						menu.x = SCREEN_SIZE.x - menu.w / 4
					end
					if menu.y > SCREEN_SIZE.y - 20 then
						menu.y = SCREEN_SIZE.y - 20
					end
					menu:SetMenuPos(menu.x, menu.y)
				else
					menu.dragging = false
				end
			elseif menu.mousedown then
				menu.dontdrag = true
			elseif not menu.mousedown then
				menu.dontdrag = false
			end
			if menu.colorpicker_open then
				if cp.dragging_m then
					set_dragbar_m(
						clamp(LOCAL_MOUSE.x, cp.x + 12, cp.x + 167) - 2,
						clamp(LOCAL_MOUSE.y + 36, cp.y + 25, cp.y + 180) - 2
					)

					cp.hsv.s = (clamp(LOCAL_MOUSE.x, cp.x + 12, cp.x + 167) - cp.x - 12) / 155
					cp.hsv.v = 1 - ((clamp(LOCAL_MOUSE.y + 36, cp.y + 23, cp.y + 178) - cp.y - 23) / 155)
					newcolor.Color = Color3.fromHSV(cp.hsv.h, cp.hsv.s, cp.hsv.v)
				elseif cp.dragging_r then
					set_dragbar_r(cp.x + 175, clamp(LOCAL_MOUSE.y + 36, cp.y + 23, cp.y + 178))

					maincolor.Color = Color3.fromHSV(
							1 - ((clamp(LOCAL_MOUSE.y + 36, cp.y + 23, cp.y + 178) - cp.y - 23) / 155),
							1,
							1
						)

					cp.hsv.h = 1 - ((clamp(LOCAL_MOUSE.y + 36, cp.y + 23, cp.y + 178) - cp.y - 23) / 155)
					newcolor.Color = Color3.fromHSV(cp.hsv.h, cp.hsv.s, cp.hsv.v)
				elseif cp.dragging_b then
					set_dragbar_b(clamp(LOCAL_MOUSE.x, cp.x + 10, cp.x + 168), cp.y + 188)
					newcolor.Transparency = (clamp(LOCAL_MOUSE.x, cp.x + 10, cp.x + 168) - cp.x - 10) / 158
					cp.hsv.a = math.floor(((clamp(LOCAL_MOUSE.x, cp.x + 10, cp.x + 168) - cp.x - 10) / 158) * 255)
				else
					local setvisnew = menu:MouseInColorPicker(197, 37, 75, 40)
					for i, v in ipairs(newcopy) do
						v.Visible = setvisnew
					end

					local setvisold = menu:MouseInColorPicker(197, 91, 75, 40)
					for i, v in ipairs(oldcopy) do
						v.Visible = setvisold
					end
				end
			end
		else
			menu.dragging = false
		end
	end

	menu.connections.inputstart = INPUT_SERVICE.InputBegan:Connect(function(input)
		mouseCache = nil
		if menu then
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				menu.mousedown = true
				if menu.open and not menu.fading then
					mousebutton1downfunc()
				end
			elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
				if menu.open and not menu.fading then
					mousebutton2downfunc()
				end
			end

			if input.UserInputType == Enum.UserInputType.Keyboard then
				if input.KeyCode.Name:match("Shift") then
					local kcn = input.KeyCode.Name
					local direction = kcn:split("Shift")[1]
					menu.modkeys.shift.direction = direction:lower()
				end
				if input.KeyCode.Name:match("Alt") then
					local kcn = input.KeyCode.Name
					local direction = kcn:split("Alt")[1]
					menu.modkeys.alt.direction = direction:lower()
				end
			end
			if not menu then
				return
			end -- this fixed shit with unload
			menu:InputBeganMenu(input)
			menu:InputBeganKeybinds(input)
			if menu.open then
				if menu.tabnames[menu.activetab] == "Settings" then
					bbmenu[27].Text = menu:GetVal("Settings", "Cheat Settings", "Custom Menu Name") and menu:GetVal("Settings", "Cheat Settings", "MenuName") or THEME.name

					menu.watermark.text[1].Text = menu.options["Settings"]["Cheat Settings"]["MenuName"][1]
						.. menu.watermark.textString

					for i, v in ipairs(menu.watermark.rect) do
						local len = #menu.watermark.text[1].Text * 7 + 10
						if i == #menu.watermark.rect then
							len += 2
						end
						v.Size = Vector2.new(len, v.Size.y)
					end
				end
			end
		end
	end)

	menu.connections.inputended = INPUT_SERVICE.InputEnded:Connect(function(input)
		mouseCache = nil
		menu:InputEndedKeybinds(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			menu.mousedown = false
			if menu.open and not menu.fading then
				mousebutton1upfunc()
			end
		end
		if input.UserInputType == Enum.UserInputType.Keyboard then
			if input.KeyCode.Name:match("Shift") then
				menu.modkeys.shift.direction = nil
			end
			if input.KeyCode.Name:match("Alt") then
				menu.modkeys.alt.direction = nil
			end
		end
	end)

	menu.connections.renderstepped = game.RunService.RenderStepped:Connect(function(fdt)
		local started = menu.prof and os.clock()
		renderSteppedMenu(fdt)
		if started then menu.prof(os.clock() - started) end
	end) -- fucking asshole 🖕🖕🖕

	function menu:unload()
		getgenv().v2 = nil
		self.unloaded = true
		Snow.destroy()
		MobileButton.destroy()
		menu:release_cursor()
		for _, object in pairs(bbmouse) do
			pcall(function() object:Remove() end)
		end
		pcall(function() loadingthing:Remove() end)

		for k, conn in next, self.connections do
			if not getrawmetatable(conn) then
				conn()
			else
				conn:Disconnect()
			end
			self.connections[k] = nil
		end

		game:service("ContextActionService"):UnbindAction("BB Keycheck")
		pcall(clearNotes)
		pcall(function() renderStepped:Disconnect() end)
		--[[ if self.game == "pf" then
			game:service("ContextActionService"):UnbindAction("BB PF check")
		elseif self.game == "uni" then
			game:service("ContextActionService"):UnbindAction("BB UNI check")
		end ]]

		local mt = getrawmetatable(game)

		setreadonly(mt, false)

		local oldmt = menu.oldmt

		if oldmt then
			for k, v in next, mt do
				if oldmt[k] then
					mt[k] = oldmt[k]
				end
			end
		else
			--TODO nate do this please
			-- remember to store any "game" metatable hooks PLEASE PLEASE because this will ensure it replaces the meta so that it UNLOADS properly
			--rconsoleerr("fatal error: no old game meta found! (UNLOAD PROBABLY WON'T WORK AS EXPECTED)")
		end

		setreadonly(mt, true)

		if menu.game == "pf" or menu.pfunload then
			menu:pfunload()
		end

		Draw:UnRender()
		CreateNotification = nil
		allrender = nil
		menu = nil
		Draw = nil
		self.unloaded = true
	end
end

local StatMenuRendered = event.new("StatMenuRendered")
menu.connections.heartbeatmenu = game.RunService.Heartbeat:Connect(function() --ANCHOR MENU HEARTBEAT
	if menu.y < 0 then
		menu.y = 0
		menu:SetMenuPos(menu.x, 0)
	end
	if menu.x < -menu.w / 4 * 3 then
		menu.x = -menu.w / 4 * 3
		menu:SetMenuPos(-menu.w / 4 * 3, menu.y)
	end
	if menu.x + menu.w / 4 > SCREEN_SIZE.x then
		menu.x = SCREEN_SIZE.x - menu.w / 4
		menu:SetMenuPos(SCREEN_SIZE.x - menu.w / 4, menu.y)
	end
	if menu.y > SCREEN_SIZE.y - 20 then
		menu.y = SCREEN_SIZE.y - 20
		menu:SetMenuPos(menu.x, SCREEN_SIZE.y - 20)
	end
	if menu.stat_menu == false then
		return
	end
end)

local function keycheck(actionName, inputState, inputObject)
	if actionName == "BB Keycheck" then
		if menu.open then
			if menu.textboxopen then
				if inputObject.KeyCode == Enum.KeyCode.Backspace then
					if menu.selectall then
						menu.textboxopen[1] = ""
						menu.textboxopen[4].Text = "|"
						menu.textboxopen[4].Color = RGB(unpack(menu.mc))
						menu.selectall = false
					end
					local on = inputState == Enum.UserInputState.Begin
					menu.backspaceheld = on
					menu.backspacetime = on and tick() or -1
					if not on then
						menu.backspaceflags = 0
					end
				end

				if inputObject.KeyCode ~= Enum.KeyCode.A and (not inputObject.KeyCode.Name:match("^Left") and not inputObject.KeyCode.Name:match("^Right")) and inputObject.KeyCode ~= Enum.KeyCode.RightShift
				then
					if menu.selectall then
						menu.textboxopen[4].Color = RGB(unpack(menu.mc))
						menu.selectall = false
					end
				end

				if inputObject.KeyCode == Enum.KeyCode.A then
					if inputState == Enum.UserInputState.Begin and INPUT_SERVICE:IsKeyDown(Enum.KeyCode.LeftControl)
					then
						menu.selectall = true
						local textbox = menu.textboxopen
						textbox[4].Color = RGB(menu.mc[3], menu.mc[2], menu.mc[1])
					end
				end

				return Enum.ContextActionResult.Sink
			end
		end

		return Enum.ContextActionResult.Pass
	end
end

game:service("ContextActionService"):BindAction("BB Keycheck", keycheck, false, Enum.UserInputType.Keyboard)


menu.Initialize(menutable_in)



do
	local wm = menu.watermark
	wm.textString = " | " .. "user" .. " | " .. os.date("%b. %d, %Y")
	wm.pos = Vector2.new(50, 9)
	wm.text = {}
	local fulltext = menu.options["Settings"]["Cheat Settings"]["MenuName"][1] .. wm.textString
	wm.width = #fulltext * 7 + 10
	wm.height = 19
	wm.rect = {}

	Draw:FilledRect(
		false,
		wm.pos.x,
		wm.pos.y + 1,
		wm.width,
		2,
		{ menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40, 255 },
		wm.rect
	)
	Draw:FilledRect(false, wm.pos.x, wm.pos.y, wm.width, 2, { menu.mc[1], menu.mc[2], menu.mc[3], 255 }, wm.rect)
	Draw:FilledRect(false, wm.pos.x, wm.pos.y + 3, wm.width, wm.height - 5, { 50, 50, 50, 255 }, wm.rect)
	for i = 0, wm.height - 4 do
		Draw:FilledRect(
			false,
			wm.pos.x,
			wm.pos.y + 3 + i,
			wm.width,
			1,
			{ 50 - i * 1.7, 50 - i * 1.7, 50 - i * 1.7, 255 },
			wm.rect
		)
	end
	Draw:OutlinedRect(false, wm.pos.x, wm.pos.y, wm.width, wm.height, { 0, 0, 0, 255 }, wm.rect)
	Draw:OutlinedRect(false, wm.pos.x - 1, wm.pos.y - 1, wm.width + 2, wm.height + 2, { 0, 0, 0, 255 * 0.4 }, wm.rect)
	Draw:OutlinedText(
		fulltext,
		2,
		false,
		wm.pos.x + 5,
		wm.pos.y + 3,
		13,
		false,
		{ 255, 255, 255, 255 },
		{ 0, 0, 0, 255 },
		wm.text
	)
end

--ANCHOR watermak
for k, v in pairs(menu.watermark.rect) do
	v.Visible = false
end

menu.watermark.text[1].Visible = false

local textbox = menu.options["Settings"]["Configuration"]["ConfigName"]
local relconfigs = GetConfigs()
textbox[1] = relconfigs[menu.options["Settings"]["Configuration"]["Configs"][1]]
textbox[4].Text = textbox[1]

menu.load_time = math.floor((tick() - loadstart) * 1000)

loadingthing.Visible = false -- i do it this way because otherwise it would fuck up the Draw:UnRender function, it doesnt cause any lag sooooo
if not menu.open then
	menu.fading = true
	menu.fadestart = tick()
end



-- ------------------------------------------------------------------ hub hooks
-- Redraw one option after its stored value was changed from code (the file's own config loader does the same loop).
function menu:refresh_option(tab, group, name)
	local v2 = menu.options[tab] and menu.options[tab][group] and menu.options[tab][group][name]
	if not v2 then return end
	local kind = v2[2]
	if kind == "toggle" then
		for i = 0, 3 do
			v2[4][i + 1].Color = v2[1]
				and ColorRange(i, {
					[1] = { start = 0, color = RGB(menu.mc[1], menu.mc[2], menu.mc[3]) },
					[2] = { start = 3, color = RGB(menu.mc[1] - 40, menu.mc[2] - 40, menu.mc[3] - 40) },
				})
				or ColorRange(i, {
					[1] = { start = 0, color = THEME.panelTop },
					[2] = { start = 3, color = THEME.panelDeep },
				})
		end
		local extra = v2[5]
		if extra ~= nil and extra[2] == "single colorpicker" then
			extra[4][1].Color = RGB(extra[1][1], extra[1][2], extra[1][3])
			for i = 2, 3 do
				extra[4][i].Color = RGB(extra[1][1] - 40, extra[1][2] - 40, extra[1][3] - 40)
			end
		elseif extra ~= nil and extra[2] == "keybind" then
			extra[4][1].Text = KeyEnumToName(extra[1])
		end
	elseif kind == "slider" then
		v2[1] = clamp(v2[1], v2[6][1], v2[6][2])
		local decplaces = v2.decimal and string.rep("0", math.log(1 / v2.decimal) / math.log(10))
		v2[4][5].Text = v2.custom[v2[1]] or (v2[1] == math.floor(v2[1]) and v2.decimal) and tostring(v2[1]) .. "." .. decplaces .. v2[4][6] or tostring(v2[1]) .. v2[4][6]
		for i = 1, 4 do
			v2[4][i].Size = Vector2.new((v2[3][3] - 4) * ((v2[1] - v2[6][1]) / (v2[6][2] - v2[6][1])), 2)
		end
	elseif kind == "dropbox" then
		if v2[6][v2[1]] == nil then v2[1] = 1 end
		v2[4][1].Text = tostring(v2[6][v2[1]])
	elseif kind == "textbox" then
		v2[4].Text = v2[1]
	end
end

menu.ButtonPressed = ButtonPressed
menu.Draw = Draw
menu.notify = CreateNotification
menu.RGB = RGB
menu.THEME = THEME
return menu
end

end)()
 return modules.Runtime.start(modules,Library,state)
end
if not VALIDATION then
 local ok,result=xpcall(startHub,debug.traceback)
 if not ok then warn("[MM2 v6] Hub initialization failed: "..tostring(result));state.HubError=tostring(result)end
end
