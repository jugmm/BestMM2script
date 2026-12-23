if game.GameId ~= 66654135 then return end -- MM2 only
-- MM2 public server hopper v5.2 | reviewed movement evidence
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
    warn("[MM2] Already running. Use " .. key .. ".Stop() before restarting.")
    return
end

local running = true
local arrivedAt = os.clock()
local connections = {}
local busy, pending, suspended = false, nil, false
local blockedNames, blockedIds = {}, {}
local visited = {}
local scanCursor, queued = nil, false
local rng = Random.new()
local state = { Status = "Starting",Version="5.2" }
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
setSaver(stats.saver)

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
        launch.Visible=not black.Visible
        -- Nothing in the 3D view shows behind the black screen, so skip drawing it.
        set3D(not CONFIG.Pause3D or not black.Visible or (specPanel~=nil and specPanel.Active))
    end
    local function toggle()
        black.Visible=not black.Visible
        apply()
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
            toast("review","Possible movement anomaly",name.."  ·  "..what..(state.ReviewDiagnostic and ". Diagnostic observation only." or ". Reviewing for "..CONFIG.CheatConfirm.." eligible s."),CONFIG.CheatConfirm)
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
    local settingsPanel=(function()
-- Settings presentation is separate from detection, accounting, and server discovery.
local Panel={}
function Panel.mount(h)
 local prefs=h.prefs
 local colors={bg=Color3.fromRGB(16,19,25),card=Color3.fromRGB(26,31,40),line=Color3.fromRGB(51,61,76),text=Color3.fromRGB(237,241,248),muted=Color3.fromRGB(161,175,194),accent=Color3.fromRGB(106,224,178)}
 local owned={}
 local function connect(signal,fn)local c=signal:Connect(fn);owned[#owned+1]=c;return c end
 local function make(kind,parent,props)
  local o=Instance.new(kind);for k,v in pairs(props or{})do o[k]=v end;o.Parent=parent;return o
 end
 local function frame(parent,name,pos,size,color)
  local o=make('Frame',parent,{Name=name,Position=pos,Size=size,BackgroundColor3=color or colors.card,BorderSizePixel=0})
  make('UICorner',o,{CornerRadius=UDim.new(0,10)});return o
 end
 local function text(parent,name,value,pos,size,fontSize,color)
  return make('TextLabel',parent,{Name=name,Text=value,Position=pos,Size=size,BackgroundTransparency=1,TextColor3=color or colors.text,
   TextSize=fontSize or 14,Font=Enum.Font.Gotham,TextXAlignment=Enum.TextXAlignment.Left,TextWrapped=true})
 end
 local function button(parent,name,value,pos,size,fn)
  local b=make('TextButton',parent,{Name=name,Text=value,Position=pos,Size=size,BackgroundColor3=colors.line,BorderSizePixel=0,
   TextColor3=colors.text,TextSize=13,Font=Enum.Font.GothamMedium,AutoButtonColor=true})
  make('UICorner',b,{CornerRadius=UDim.new(0,7)});connect(b.Activated,fn);return b
 end
 local overlay=make('Frame',h.gui,{Name='SettingsOverlay',Size=UDim2.fromScale(1,1),BackgroundColor3=Color3.new(),BackgroundTransparency=.25,Visible=false,Active=true,ZIndex=200})
 local window=frame(overlay,'Preferences',UDim2.fromScale(.5,.5),UDim2.fromOffset(820,600),colors.bg);window.AnchorPoint=Vector2.new(.5,.5)
 make('UIStroke',window,{Color=colors.line,Thickness=1})
 local scale=make('UIScale',window,{Scale=1})
 text(window,'Brand','MM2 MONITOR  /  PREFERENCES',UDim2.fromOffset(22,16),UDim2.new(1,-85,0,20),12,colors.accent)
 local heading=text(window,'Heading','Make it yours',UDim2.fromOffset(22,40),UDim2.new(1,-85,0,30),24)
 local subtitle=text(window,'Subtitle','Changes apply immediately. Preferences save to this account.',UDim2.fromOffset(22,76),UDim2.new(1,-44,0,32),13,colors.muted)
 local selected='Appearance';local query='';local tabButtons={};local refresh
 button(window,'CloseSettings','Ã—',UDim2.new(1,-54,0,18),UDim2.fromOffset(32,32),function()overlay.Visible=false end)
 local nav=make('ScrollingFrame',window,{Name='Categories',Position=UDim2.fromOffset(14,124),Size=UDim2.new(0,112,1,-184),BackgroundTransparency=1,BorderSizePixel=0,CanvasSize=UDim2.fromOffset(0,340),ScrollBarThickness=2,ScrollingDirection=Enum.ScrollingDirection.Y})
 local search=make('TextBox',window,{Name='SearchSettings',Position=UDim2.fromOffset(140,120),Size=UDim2.new(1,-158,0,34),BackgroundColor3=colors.card,BorderSizePixel=0,
  PlaceholderText='Search settings, descriptions, or optionsâ€¦',Text='',ClearTextOnFocus=false,TextSize=13,TextColor3=colors.text,PlaceholderColor3=colors.muted,Font=Enum.Font.Gotham,TextXAlignment=Enum.TextXAlignment.Left})
 make('UICorner',search,{CornerRadius=UDim.new(0,7)});make('UIPadding',search,{PaddingLeft=UDim.new(0,12),PaddingRight=UDim.new(0,12)})
 local list=make('ScrollingFrame',window,{Name='SettingsList',Position=UDim2.fromOffset(140,164),Size=UDim2.new(1,-158,1,-226),BackgroundTransparency=1,BorderSizePixel=0,
  CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollBarThickness=4,ScrollBarImageColor3=colors.accent,ScrollingDirection=Enum.ScrollingDirection.Y})
 local content=make('Frame',list,{Name='Content',Size=UDim2.new(1,-10,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1})
 make('UIListLayout',content,{Padding=UDim.new(0,10),SortOrder=Enum.SortOrder.LayoutOrder})
 local status=text(window,'SaveStatus','',UDim2.new(0,20,1,-52),UDim2.new(1,-40,0,36),12,colors.muted)
 local launcher=button(h.gui,'SettingsButton','Settings  F7',UDim2.new(1,-280,0,56),UDim2.fromOffset(146,30),function()overlay.Visible=not overlay.Visible;if refresh then refresh()end end);launcher.ZIndex=150
 local function card(name,height)
  local c=frame(content,name,UDim2.new(),UDim2.new(1,0,0,height),colors.card);return c
 end
 local function updateStatus(message)status.Text=message or prefs.status end
 local resetPending=false
 refresh=function()
  local oldScroll=list.CanvasPosition
  for _,o in ipairs(content:GetChildren())do if o:IsA('Frame')then o:Destroy()end end
  for i=#owned,1,-1 do if not owned[i].Connected then table.remove(owned,i)end end
  task.defer(function()if list.Parent then list.CanvasPosition=oldScroll end end)
  for tab,b in pairs(tabButtons)do b.BackgroundColor3=tab==selected and colors.line or colors.bg;b.TextColor3=tab==selected and colors.accent or colors.muted end
  heading.Text=selected=='Profiles'and 'Profiles & sharing' or selected=='About'and 'Your monitoring workspace' or selected
  local count=0
  for _,r in ipairs(h.schema)do
   local hay=string.lower(r.label..' '..r.help..' '..r.tab)
   if (query~=''and string.find(hay,query,1,true))or(query==''and r.tab==selected)then
    count+=1
    local row=card(r.key,132)
    text(row,'Label',r.label,UDim2.fromOffset(14,8),UDim2.new(1,-28,0,25),15)
    text(row,'Help',r.help,UDim2.fromOffset(14,36),UDim2.new(1,-28,0,48),12,colors.muted)
    if r.choices then
     button(row,'Choice',tostring(prefs.values[r.key])..'  â€º',UDim2.new(0,14,1,-39),UDim2.new(1,-28,0,28),function()
      local i=table.find(r.choices,prefs.values[r.key])or 1;prefs:set(r.key,r.choices[i%#r.choices+1]);refresh()
     end)
    elseif r.min then
     local function change(n)local ok,err=h.validate(r.key,n);if ok then prefs:set(r.key,n);refresh()else updateStatus(err)end end
     button(row,'Decrease','âˆ’',UDim2.new(0,14,1,-39),UDim2.fromOffset(32,28),function()change(math.max(r.min,prefs.values[r.key]-r.step))end)
     local field=make('TextBox',row,{Name='Value',Text=string.format('%.2f',prefs.values[r.key]):gsub('%.?0+$',''),Position=UDim2.new(0,54,1,-39),Size=UDim2.fromOffset(82,28),
      BackgroundColor3=colors.bg,TextColor3=colors.text,Font=Enum.Font.Gotham,TextSize=14,ClearTextOnFocus=false,BorderSizePixel=0})
     field.Text=tostring(prefs.values[r.key])
     connect(field.FocusLost,function()local n=tonumber(field.Text);if n then change(n)else field.Text=tostring(prefs.values[r.key]);updateStatus('Enter a number in the stated range.')end end)
     button(row,'Increase','+',UDim2.new(0,144,1,-39),UDim2.fromOffset(32,28),function()change(math.min(r.max,prefs.values[r.key]+r.step))end)
     text(row,'Range',tostring(r.min)..' â€“ '..tostring(r.max),UDim2.new(0,190,1,-39),UDim2.new(1,-204,0,28),12,colors.muted)
    else
     local b=button(row,'Toggle',prefs.values[r.key]and 'ON' or 'OFF',UDim2.new(0,14,1,-39),UDim2.fromOffset(100,28),function()prefs:set(r.key,not prefs.values[r.key]);refresh()end)
     b.TextColor3=prefs.values[r.key]and colors.accent or colors.muted
    end
   end
  end
  if query==''and selected=='Profiles'then
   for _,name in ipairs({'Personal','Streaming','Low power'})do
    local c=card(name,118);text(c,'Name',name,UDim2.fromOffset(14,10),UDim2.new(1,-28,0,24),15)
    text(c,'Description',prefs.profiles[name]and 'Saved configuration available.'or 'Empty slot. Save your current configuration here.',UDim2.fromOffset(14,37),UDim2.new(1,-28,0,25),12,colors.muted)
    button(c,'SaveProfile','Save current',UDim2.new(0,14,1,-39),UDim2.fromOffset(120,28),function()prefs:saveProfile(name);refresh()end)
    button(c,'LoadProfile','Load profile',UDim2.new(0,146,1,-39),UDim2.fromOffset(120,28),function()local ok,msg=prefs:loadProfile(name);refresh();updateStatus(msg)end)
   end
   local c=card('SharePreferences',220);text(c,'Title','Import / export preferences',UDim2.fromOffset(14,10),UDim2.new(1,-28,0,24),15)
   text(c,'Description','Only preferences are shared. Account IDs, session earnings, and server history are excluded.',UDim2.fromOffset(14,38),UDim2.new(1,-28,0,42),12,colors.muted)
   local editor=make('TextBox',c,{Name='ProfileJSON',Position=UDim2.fromOffset(14,86),Size=UDim2.new(1,-28,0,84),Text='',PlaceholderText='Paste preferences JSON here, or choose Export.',
    ClearTextOnFocus=false,MultiLine=true,TextWrapped=true,TextSize=12,Font=Enum.Font.Code,TextColor3=colors.text,BackgroundColor3=colors.bg,BorderSizePixel=0,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top})
   button(c,'Export','Export',UDim2.new(0,14,1,-38),UDim2.fromOffset(100,26),function()editor.Text=h.json:JSONEncode(prefs:export());editor:CaptureFocus();updateStatus('Exported into the text box. Select and copy to share.')end)
   button(c,'Import','Import',UDim2.new(0,128,1,-38),UDim2.fromOffset(100,26),function()
    if #editor.Text>32768 then updateStatus('Import is too large. Maximum 32 KB.');return end
    local ok,data=pcall(h.json.JSONDecode,h.json,editor.Text);if not ok then updateStatus('Invalid JSON. Your preferences were kept.');return end
    local valid,msg=prefs:import(data);refresh();updateStatus(msg)
   end)
   local reset=card('ResetDefaults',110);text(reset,'Title','Restore defaults',UDim2.fromOffset(14,10),UDim2.new(1,-28,0,24),15)
   text(reset,'Help','Saved profile slots, earnings, and server history are preserved.',UDim2.fromOffset(14,34),UDim2.new(1,-28,0,30),12,colors.muted)
   button(reset,'Reset',resetPending and 'Confirm reset' or 'Reset preferences',UDim2.new(0,14,1,-36),UDim2.fromOffset(180,26),function()if resetPending then prefs:reset();resetPending=false else resetPending=true end;refresh()end)
  elseif query==''and selected=='About'then
   local c=card('AboutMonitor',190)
   text(c,'Title','MM2 Monitor  Â·  5.2',UDim2.fromOffset(14,12),UDim2.new(1,-28,0,26),19,colors.accent)
   text(c,'Details','Movement reviews, server preferences, local currency accounting, and a live floor plan.\n\nF7 opens settings. Your dashboard shortcut is F8.\n\nPreferences are stored locally per account. Changes to the marker are visual only.',UDim2.fromOffset(14,46),UDim2.new(1,-28,0,132),13,colors.muted)
  elseif count==0 then local c=card('EmptySearch',80);text(c,'Empty','No matching settings. Try another word.',UDim2.fromOffset(14,12),UDim2.new(1,-28,0,50),14,colors.muted)end
  updateStatus()
 end
 for i,name in ipairs({'Appearance','Dashboard','Map','Alerts','Performance','Hopping','Profiles','About'})do
  tabButtons[name]=button(nav,name,name,UDim2.fromOffset(0,(i-1)*42),UDim2.new(1,0,0,34),function()selected=name;query='';search.Text='';resetPending=false;list.CanvasPosition=Vector2.new();refresh()end)
 end
 connect(search:GetPropertyChangedSignal('Text'),function()query=string.lower(search.Text);refresh()end)
 local function fit()
  local previousAccent=colors.accent;colors.accent=h.accent()
  for _,o in ipairs(overlay:GetDescendants())do if o:IsA('TextLabel')or o:IsA('TextButton')then if o.TextColor3==previousAccent then o.TextColor3=colors.accent end end end
  list.ScrollBarImageColor3=colors.accent
  local view=h.gui.AbsoluteSize;local s=prefs.values.SettingsScale
  local width=math.min(860,math.max(320,(view.X-24)/s));local height=math.min(660,math.max(300,(view.Y-24)/s))
  window.Size=UDim2.fromOffset(width,height);scale.Scale=math.min(s,(view.X-16)/width,(view.Y-16)/height)
 end
 connect(h.gui:GetPropertyChangedSignal('AbsoluteSize'),fit)
 connect(h.input.InputBegan,function(key,processed)if not processed and key.KeyCode==Enum.KeyCode.F7 and not h.input:GetFocusedTextBox()then overlay.Visible=not overlay.Visible;if overlay.Visible then refresh()end end end)
 local oldChanged=prefs.host.changed
 prefs.host.changed=function(v)if oldChanged then oldChanged(v)end;fit()end
 h.state.OpenSettings=function()overlay.Visible=true;refresh()end
 h.state.CloseSettings=function()overlay.Visible=false end
 h.state.GetPreferences=function()return table.clone(prefs.values)end
 h.state.SetPreference=function(k,v)local ok,msg=prefs:set(k,v);if overlay.Visible then refresh()end;return ok,msg end
 refresh();fit()
 return {Destroy=function()for _,c in ipairs(owned)do c:Disconnect()end;prefs.host.changed=nil;overlay:Destroy();launcher:Destroy();h.state.OpenSettings=nil;h.state.CloseSettings=nil;h.state.SetPreference=nil;h.state.GetPreferences=nil end}
end
return Panel

end)().mount({gui=gui,input=input,prefs=preferences,schema=PreferenceModel.schema,
        validate=PreferenceModel.validate,json=HttpService,state=state,accent=function()return accents[preferences.values.Accent]end})
    connections[#connections+1]={Disconnect=function()settingsPanel.Destroy()end}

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
