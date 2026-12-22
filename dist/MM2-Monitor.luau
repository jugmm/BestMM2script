--[=[
Bundled UI dependency license notices:
MIT License

Copyright (c) 2025 deividcomsono

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.


MIT License

Copyright (c) 2025 deividcomsono

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

]=]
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
    WallWindow=25, WallMinEvents=3, WallMaxAge=5, WallEventGap=0.75})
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
        under=family(),hover=family(),speed=family(),review=0,normal=0,unknown=0,
        snaps={},samples={},walls={},lastWallSerial=0,lastWall=-math.huge,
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
        t.review=0 t.activeFamily=nil t.under=family() t.hover=family() t.speed=family()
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
            t.under=family() t.hover=family() t.speed=family() t.inactive=true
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
        end
        while t.snaps[1] and now-t.snaps[1]>self.policy.SnapWindow do table.remove(t.snaps,1) end
        -- A single impact/ballistic discontinuity does not prove intentional speed abuse.
        if math.abs(vy)>30 and speed>100 then t.impulseUntil=now+3 end
        if t.impulseUntil and now<t.impulseUntil then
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
        local name=nil
        local strong=false
        if under==true and t.under.support>=self.policy.UnderDwell then name="under map" strong=true
        elseif hover==true and t.hover.support>=self.policy.HoverDwell then name="flying" strong=true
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
        elseif geometryKnown and under==false and hover==false and not speeding and not wallReady then
            t.unknown=0 t.qualified=false t.normal+=credit
            if t.normal>=self.policy.NormalSeconds then
                if t.activeFamily then self:_event(t,"cleared",t.activeFamily,now) end
                t.review=0 t.activeFamily=nil t.under=family() t.hover=family() t.speed=family()
                self:_state(t,"Observing","observed normal movement",now)
            elseif not t.activeFamily then self:_state(t,"Observing","observed normal movement",now) end
        elseif under==true or hover==true or speeding or wallReady then
            t.unknown=0 t.normal=0 t.qualified=false
            if not t.activeFamily then self:_state(t,"Suspected",under==true and "under map" or hover==true and "flying" or "speed",now) end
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
    local FLAG_TEXT={speed="unusual speed",flying="unsupported airborne movement",["under map"]="below-surface movement",["coin jumps"]="pickup-area relocation",["wall crossing"]="repeated solid-wall crossings"}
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
    state.OpenMap=function()black.Visible=true;apply()end
    state.CloseMap=function()black.Visible=false;apply()end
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
choice('Auto Farm','Coin farm','FarmMethod','Farm Method','Under Map',{'Under Map','Teleport','Fast'})
slider('Auto Farm','Coin farm','FarmSpeed','Farm Speed',21,8,22)
slider('Auto Farm','Coin farm','TeleportSpeed','Teleport Speed',25,10,26)
slider('Auto Farm','Coin farm','FastSpeed','Fast Speed',24,8,24)
toggle('Auto Farm','Coin farm','Farm','Auto Farm')
toggle('Auto Farm','Coin farm','Rejoin','Auto Rejoin on Kick')
for _,r in ipairs({{'FarmGun','Pick Up Gun'},{'FullShoot','Shoot Murderer on full bag'},{'FullRespawn','Auto-Respawn on full bag'},{'AvoidMurder','Avoid Murderer'},{'FullKill','Kill all on full bag (murder role)'}})do toggle('Auto Farm','Full bag and pickups',r[1],r[2])end
for _,r in ipairs({{'WinInnocent','Innocent Win Farm'},{'WinSheriff','Sheriff Win Farm'},{'WinMurder','Murderer Kill Farm'},{'FarmEXP','EXP Farm'},{'Prestige','Auto Prestige'}})do toggle('Auto Farm','Role farm',r[1],r[2])end
toggle('Auto Farm','Zombies','ZombieShoot','Zombies: shoot as Survivor')
toggle('Auto Farm','Zombies','ZombieKill','Zombies: Kill All as Zombie')
choice('Auto Farm','Boxes','BoxID','Box','Select a box',{'Select a box'})
choice('Auto Farm','Boxes','BoxCurrency','Pay With','Auto',{'Auto','Candies2026','HalloweenKey2026','Coins','Key','Gems'})
slider('Auto Farm','Boxes','BoxDelay','Open Delay (s)',1,.5,5,1)
toggle('Auto Farm','Boxes','BoxAnimation','Show Animation')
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
slider('Combat','Tracers','TracerWidth','Tracer Width',.08,.02,.3,2);slider('Combat','Tracers','TracerDuration','Tracer Duration',1.2,.3,4,1)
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
choice('Visuals','Boxes','BoxStyle','Frame Style','Corners',{'Corners','Full'})
slider('Visuals','Boxes','BoxThickness','Line Thickness',1,.5,5,1)
slider('Visuals','Boxes','CornerLength','Corner Length',22,8,50)
toggle('Visuals','Boxes','BoxFill','Filled Box');slider('Visuals','Boxes','FillAlpha','Fill Strength',8,0,100)
toggle('Visuals','Boxes','Outline','Dark Outline',true)
toggle('Visuals','Skeleton and health','Skeleton','Skeleton');slider('Visuals','Skeleton and health','BoneWidth','Bone Thickness',1.5,.5,4,1)
toggle('Visuals','Skeleton and health','Health','Health Bar');toggle('Visuals','Skeleton and health','HealthNumber','Health Number')
toggle('Visuals','Text','Names','Player Name',true);choice('Visuals','Text','NameMode','Name Mode','Display name',{'Display name','Username','Both'})
toggle('Visuals','Text','RoleText','Role Text',true);toggle('Visuals','Text','Distance','Distance');toggle('Visuals','Text','Weapons','Weapon Text')
slider('Visuals','Text','TextSize','Text Size',12,10,20)
toggle('Visuals','Chams and lines','Chams','Chams');toggle('Visuals','Chams and lines','ChamsThrough','Through Walls')
slider('Visuals','Chams and lines','ChamAlpha','Fill Strength',45,0,100);toggle('Visuals','Chams and lines','ChamOutline','Chams Outline',true)
toggle('Visuals','Chams and lines','Tracers','Tracers');choice('Visuals','Chams and lines','TracerFrom','Start from','Bottom',{'Top','Center','Bottom'})
slider('Visuals','Chams and lines','LineWidth','Tracer Thickness',1,1,4)
toggle('Visuals','Chams and lines','Offscreen','Offscreen Arrows')
toggle('Visuals','Objects','GunESP','Dropped Gun ESP');toggle('Visuals','Objects','CoinESP','Coin ESP')
slider('Visuals','Objects','CoinRange','Pickup range',200,20,500)
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','General','AntiAFK','Anti AFK',true);slider('Settings','General','Stretch','Screen Stretch',0,0,100)
toggle('Settings','General','Trolly','Trolly NPC');toggle('Settings','General','TrollyDance','Trolly Dances');slider('Settings','General','TrollyVolume','Trolly Volume',100,0,100)
local hints={
 FarmMethod='Under Map follows local floors, Teleport uses paced pickup visits, and Fast travels directly between pickups.',
 FarmSpeed='Travel speed for Under Map, in studs per second.',TeleportSpeed='Controls the delay between Teleport visits according to target distance.',FastSpeed='Direct travel speed for Fast, in studs per second.',
 Farm='Collect pickups in the active round. End stops coin farming. Fly and coin farming exclude each other.',
 Rejoin='Attempt to rejoin this place after a Roblox error message. No rejoin occurs while this is off.',
 FarmGun='Prioritize a dropped gun before choosing another coin.',FullShoot='Try to shoot the murderer after the verified active bag reaches its collection limit.',
 FullRespawn='Reset your character after the active bag has remained full for one second.',FullKill='Try a melee attack pass after the bag fills while you are murderer.',
 AvoidMurder='Skip pickups within 28 studs of the currently known murderer.',WinInnocent='Remain near a lobby spawn while the round identifies you as an innocent.',
 WinSheriff='Move toward a lobby spawn and try to shoot the murderer while sheriff or hero.',WinMurder='Attempt repeated melee attacks while the round identifies you as murderer.',
 FarmEXP='Use the corresponding murderer or sheriff role routine when that role is active.',Prestige='Prestige at level 100, up to prestige X, using replicated profile and level data.',
 ZombieShoot='While Survivor, select a living Zombie for the shooting routine.',ZombieKill='While Zombie, attempt melee attacks against living opponents.',
 BoxID='Choose an available box from the current replicated shop catalog. No Robux-priced boxes are included.',
 BoxCurrency='Auto selects the first supported currency with sufficient replicated balance. Choosing a currency restricts payment to that currency.',
 BoxDelay='Minimum interval between automatic box-open requests, in seconds. A previous request must finish first.',
 BoxAnimation='Request the local box-opening presentation after a successful server response.',AutoBox='Spend the selected game currency on the chosen box repeatedly. Explicitly select a box first.',
 InfJump='Accept jump requests while airborne.',NoClip='Disable character collisions locally while enabled; restore owned collision changes when disabled.',
 CameraClip='Use Invisicam for local camera obstruction handling.',AntiFling='Clamp exceptionally high linear and angular velocity on your character. This does not guarantee immunity.',
 Fly='Fly with W/A/S/D, Space, and Left Ctrl. Text input pauses these movement keys.',Speed='Override normal walking speed using the selected method.',
 SpeedMethod='WalkSpeed changes the humanoid speed. CFrame adds only the distance above the current normal walk speed.',
 Jump='Override jump power while enabled. Disabling restores the previous owned values.',Spin='Rotate your character around its vertical axis while walking.',Bhop='Request another jump when moving on a solid floor.',
 FlySpeed='Fly speed in studs per second.',SpinSpeed='Rotation speed in degrees per second.',Gravity='Local workspace gravity. The override applies only while Custom Gravity is on.',
 AimAssist='While holding the right mouse button, ease the camera toward a visible murderer inside the FOV.',AimResponse='Camera response time in seconds. Smaller values follow more quickly.',
 FOV='Draw the aim radius around the cursor.',FOVSize='Aim circle radius, in screen pixels.',FOVTransparency='Outline transparency: 0 is opaque and 100 is invisible.',
 FOVFilled='Add a faint fill inside the aim circle.',FOVFill='Opacity of the aim-circle fill, in percent.',BulletTracers='Draw a short local tracer for shots issued by this hub.',KnifeTracers='Draw a short local tracer for throws issued by this hub.',
 TracerWidth='World tracer thickness in studs.',TracerDuration='World tracer lifetime, in seconds.',
 AutoShoot='Attempt shots at a living murderer when a gun and supported shooting remote are available.',AutoGun='Try to collect a dropped gun within 10 studs of your character.',Wallbang='Allow this hub to request shots without a clear local line of sight. The server still decides whether a shot is valid.',
 ShotTiming='Accurate spaces attempts by 0.55 seconds. Instant uses a 0.15-second request interval; game cooldowns still apply.',
 AimType='Direct sends the target shot immediately. Flick Shot briefly turns the camera, then restores the requested amount if the camera has stayed unchanged.',
 SilentAim='Use supported WeaponService target functions for gun targeting. Unsupported game versions leave this control off.',Resolver='Prefer measured recent target displacement when it is available and within the movement bound.',
 Prediction='Gun prediction lead in milliseconds.',FlickSpeed='Controls the brief camera-flick interval.',FlickReturn='Percentage of the flick angle restored after the shot.',
 KillAura='Attempt melee contacts against living opponents inside the radius.',AuraRadius='Maximum aura distance, in studs.',KillAll='Attempt melee contacts against living opponents without the aura-distance filter.',KillGun='Restrict the repeated melee routine to known sheriff or hero players.',
 KnifeAim='Use supported WeaponService target functions for knife aiming. Requires a compatible module.',AutoThrow='Attempt a throw at the selected target when it is inside Auto Range.',
 KnifeMode='Nearest prefers world distance, Crosshair prefers on-screen cursor proximity, and Smart gives gun roles higher priority.',KnifeDistance='Maximum candidate distance in studs.',KnifeFOV='Full angular target cone, in degrees.',
 KnifeWall='Require a clear local line of sight for knife target selection.',KnifePredict='Lead the target using recent measured or replicated velocity.',KnifeLead='Scale the 120 ms base knife lead.',Sticky='Give the current valid target a selection preference. Invalid targets are still replaced.',TargetMarker='Show a small TARGET tag on the current knife target.',AutoRange='Maximum automatic-throw distance, in studs.',
 ESP='Draw local player overlays for the enabled roles. Drawings are reused between frames.',ESPRange='Cull player overlays beyond this distance in studs.',ESPHertz='Maximum overlay refresh rate. The actual rate is limited by the client frame rate.',
 Visibility='Check occlusion at most five times per second per displayed player.',DimHidden='With Visibility Check enabled, dim occluded players instead of hiding their overlays.',
 Boxes='Draw a full rectangle or corner frame around the projected character bounds.',BoxStyle='Corners uses eight short edge segments. Full uses a continuous rectangle.',BoxThickness='Box-line thickness in pixels.',CornerLength='Length of each corner segment as a percentage of its corresponding box edge.',
 BoxFill='Fill the projected character rectangle.',FillAlpha='Box fill opacity, in percent.',Outline='Add a dark stroke to box lines and text for contrast.',
 Skeleton='Draw cached R6 or R15 rig links. Missing or unstreamed limbs are skipped.',BoneWidth='Skeleton-line thickness in pixels.',Health='Draw the current health ratio beside the box.',HealthNumber='Show rounded current health next to the health bar position.',
 Names='Show the selected player name format above each box.',NameMode='Choose display name, username, or both.',RoleText='Show the current replicated role below the box.',Distance='Show camera-to-player distance in studs.',Weapons='Show an equipped Tool name when one is present.',TextSize='Overlay text size in pixels.',
 Chams='Highlight the character using its role color.',ChamsThrough='Allow highlights to remain visible through geometry.',ChamAlpha='Highlight fill opacity, in percent.',ChamOutline='Show a thin highlight outline.',
 Tracers='Draw a screen-space line from the selected screen origin to each player.',TracerFrom='Choose the screen-edge or screen-center line origin.',LineWidth='Screen tracer thickness in pixels.',Offscreen='Point toward players outside the viewport using a screen-clamped arrow.',
 GunESP='Label replicated dropped guns.',CoinESP='Label nearby pickups, capped at 150 simultaneous labels.',CoinRange='Maximum camera-to-pickup label distance, in studs.',
 NoShadows='Disable global shadows while enabled.',NoLights='Disable local Light instances in the map.',NoPost='Disable local post-processing effects, preserving the Anti-Glare control.',NoParticles='Disable emitters, trails, beams, smoke, fire, and sparkles locally.',NoTextures='Hide local decals and textures.',Plastic='Use SmoothPlastic for local parts.',AntiGlare='Apply a local color correction effect controlled by Darken.',Darken='Strength of the Anti-Glare darkening, in percent.',
 FPSUnlock='Request an FPS cap of 9999 if this runtime exposes FPS cap controls. It does not guarantee that frame rate.',LowGraphics='Lower saved graphics quality, simplify local materials, and suppress selected effects.',SimplePlayers='Hide other players\' accessory parts and decals and suppress their shadows.',StopAnimations='Pause currently playing animation tracks on other players. Restore recorded speeds when disabled.',
 BackgroundSaver='Request a 30 FPS cap while the Roblox window is unfocused. Restore the previous owned cap on focus or unload.',No3D='Disable 3D world rendering while keeping the 2D hub available. Disabling or unloading restores rendering.',
 AntiAFK='Send an idle-controller action when Roblox reports local inactivity, if the runtime supports it.',Stretch='Apply a local vertical camera-projection scale after the normal camera update.',Trolly='Show the original lightweight local guide mascot near the position where it was enabled.',TrollyDance='Animate the local mascot and play a short local sound periodically.',TrollyVolume='Local mascot sound volume, in percent.'
}
for _,r in ipairs(C.rows)do
 r.help=hints[r.key]or(r.key:match('Color$')and('Choose the '..r.label:lower()..'.'))or(r.key:match('^Show')and('Include '..r.label:sub(6)..' players in the ESP role filter.'))or('Configure '..r.label:lower()..'.')
 if r.kind=='slider'then r.help=r.help..' Range: '..r.min..' to '..r.max..'; default: '..r.default..'.'end
end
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
  local out={};for k,v in pairs(self.values)do out[k]=typeof(v)=='Color3'and{math.floor(v.R*255+.5),math.floor(v.G*255+.5),math.floor(v.B*255+.5)}or v end
  return {version=1,values=out}
 end
 function h:apply(document)
  if type(document)~='table'or document.version~=1 or type(document.values)~='table'then return false,'Invalid v1 configuration'end
  local nextValues={}
  for _,r in ipairs(Catalog.rows)do
   local v=document.values[r.key]
   if v~=nil then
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
 function self:trace(a,b,knife)
  if not(knife and h.values.KnifeTracers or not knife and h.values.BulletTracers)then return end
  local delta=b-a;if delta.Magnitude<.01 then return end
  local p=Instance.new('Part');p.Name='MM2HubTracer';p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false;p.Material=Enum.Material.Neon;p.Color=h.values.TracerColor
  p.Size=Vector3.new(h.values.TracerWidth,h.values.TracerWidth,delta.Magnitude);p.CFrame=CFrame.lookAt((a+b)/2,b);p.Parent=h.world;h.Debris:AddItem(p,h.values.TracerDuration)
  self.effects:own(p)
  -- Expired instances are removed from our ownership list; Debris still enforces a lifetime.
  if #self.effects.objects>100 then for i=#self.effects.objects,1,-1 do if not self.effects.objects[i].Parent then table.remove(self.effects.objects,i)end end end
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
  if not ok then h:fail('Gun',tostring(err));return false end;self:trace(origin,point,false);return true
 end
 function self:throw(player)
  local now=os.clock();if now<self.nextThrow then return false end
  player=player or self:selectKnife();if not player then return false end
  local knife=h:tool('Knife',true);local point=self:point(player,true);local events=knife and knife:FindFirstChild('Events');local remote=events and events:FindFirstChild('KnifeThrown');local handle=knife and knife:FindFirstChild('Handle')
  if not remote or not remote:IsA('RemoteEvent')or not handle or not point then return false end
  self.nextThrow=now+.8;local ok,err=pcall(remote.FireServer,remote,handle.CFrame,CFrame.new(point))
  if not ok then h:fail('Knife',tostring(err));return false end;self:trace(handle.Position,point,true);return true
 end
 function self:killPass(all,selected)
  local now=os.clock();if now<self.nextMelee then return end;self.nextMelee=now+.18
  local knife=h:tool('Knife',true);local _,own=h:avatar();local handle=knife and knife:FindFirstChild('Handle');if not knife or not handle or not own then return end
  local hits=0
  for _,p in ipairs(h.roster)do if p~=h.me and(not selected or p.Name==selected)then
   local role,alive=h:role(p);local char,root=h:avatar(p)
   local armed=role=='Sheriff'or role=='Hero'
   if alive and root and(role~='Murderer')and(all or(root.Position-own.Position).Magnitude<=h.values.AuraRadius)and(not h.values.KillGun or armed or h.values.KillAll or selected)then
    if type(firetouchinterest)=='function'then pcall(firetouchinterest,handle,root,0);pcall(firetouchinterest,handle,root,1)end;hits+=1
   end
  end end
  if hits>0 then pcall(knife.Activate,knife)end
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
  local drop=h.world:FindFirstChild('GunDrop');local part=drop and(drop:IsA('BasePart')and drop or drop:FindFirstChildWhichIsA('BasePart',true))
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
function Farm.new(h,movement,combat)
 local self={coins={},bin=nil,target=nil,phase='select',arrived=0,skip={},fullAt=nil,gunAt=0,progressAt=0,lastDistance=math.huge}
 local connections={}
 local function clear()
  for _,c in ipairs(connections)do c:Disconnect()end;connections={};self.coins={};self.skip={};self.target=nil;self.phase='select'
 end
 h.cleanups[#h.cleanups+1]=clear
 h.scope:connect(h.changed.Event,function(key)
  if key=='Farm'or key=='FarmMethod'then self.target=nil;self.phase='select';self.fullAt=nil;if not h.values.Fly then movement:stopMover()end end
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
  connections[#connections+1]=bin.ChildRemoved:Connect(function(o)self.coins[o]=nil;self.skip[o]=nil;if self.target==o then self.target=nil end end)
  for _,o in ipairs(bin:GetChildren())do add(o)end
 end
 function self:touch(part)
  if type(firetouchinterest)~='function'then return end
  local char,root=h:avatar();if not root or not part or not part.Parent then return end
  for _,name in ipairs({'HumanoidRootPart','LeftFoot','RightFoot','Left Leg','Right Leg'})do local limb=char:FindFirstChild(name);if limb then pcall(firetouchinterest,limb,part,0);pcall(firetouchinterest,limb,part,1)end end
 end
 function self:gun()
  local own=h:tool('Gun');if own then return nil end
  for _,o in ipairs(h.world:GetChildren())do if o.Name=='GunDrop'then return o:IsA('BasePart')and o or o:FindFirstChildWhichIsA('BasePart',true)end end
 end
 function self:pick(root,now)
  local best,score=nil,math.huge
  local murderer=combat:findRole('Murderer')
  local mr
  if murderer then local _,root=h:avatar(murderer);mr=root end
  for coin in pairs(self.coins)do
   if coin.Parent==self.bin and not coin:GetAttribute('Collected')and(self.skip[coin]or 0)<=now then
    local distance=(coin.Position-root.Position).Magnitude
    if not(h.values.AvoidMurder and mr and(coin.Position-mr.Position).Magnitude<28)and distance<score then best,score=coin,distance end
   end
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
 function self:step(dt,now)
  local map,geometry,bin=h:map();self:bind(bin)
  local char,root,hum=h:avatar();local role,alive=h:role(h.me);local v=h.values
  if not char or not alive or not map then h.farmStatus='Waiting for round';if not v.Fly then movement:stopMover()end;return end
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
  movement.farming=true
  local target=self.target
  if not target or not target.Parent or target:GetAttribute('Collected')then
   target=v.FarmGun and self:gun()or nil;target=target or self:pick(root,now)
   self.target=target;self.phase='go';self.progressAt=now;self.lastDistance=math.huge
  end
  if not target then h.farmStatus='Waiting for pickups';if movement.flight then movement.flight.velocity.Velocity=Vector3.zero end;return end
  h.farmStatus='Farming: '..v.FarmMethod
  local distance=(target.Position-root.Position).Magnitude
  if distance<self.lastDistance-.2 then self.progressAt=now;self.lastDistance=distance end
  if now-self.progressAt>5 then self.skip[target]=now+3;self.target=nil;self.phase='select';return end
  if v.FarmMethod=='Teleport'then
   movement:mover(root,hum).velocity.Velocity=Vector3.zero
   if self.phase=='go'then
    self.home=root.CFrame;self.arrived=now+math.max(.15,distance/v.TeleportSpeed);self.progressAt=self.arrived;self.phase='wait'
   elseif self.phase=='wait'and now>=self.arrived then root.CFrame=CFrame.new(target.Position);self:touch(target);self.arrived=now;self.phase='touch'
   elseif self.phase=='touch'then
    self:touch(target)
    if now-self.arrived>=.16 then if self.home then root.CFrame=self.home end;self.skip[target]=now+1;self.target=nil end
   end
  elseif v.FarmMethod=='Fast'then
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
function Boxes.new(h)
 local self={items={},busy=false,nextOpen=0,opened=0,status='Off',lastDrop='-',catalogAt=0}
 local currencies={'Candies2026','HalloweenKey2026','Coins','Key','Gems'}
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
  for _,name in ipairs(currencies)do
   local price=item.price[name]
   if (h.values.BoxCurrency=='Auto'or h.values.BoxCurrency==name)and type(price)=='number'and price>=0 and self:balance(name)>=price then currency=name;break end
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
local R6={{'Head','Torso'},{'Torso','Left Arm'},{'Torso','Right Arm'},{'Torso','Left Leg'},{'Torso','Right Leg'}}
local R15={{'Head','UpperTorso'},{'UpperTorso','LowerTorso'},{'UpperTorso','LeftUpperArm'},{'LeftUpperArm','LeftLowerArm'},{'LeftLowerArm','LeftHand'},
 {'UpperTorso','RightUpperArm'},{'RightUpperArm','RightLowerArm'},{'RightLowerArm','RightHand'},{'LowerTorso','LeftUpperLeg'},{'LeftUpperLeg','LeftLowerLeg'},
 {'LeftLowerLeg','LeftFoot'},{'LowerTorso','RightUpperLeg'},{'RightUpperLeg','RightLowerLeg'},{'RightLowerLeg','RightFoot'}}
function ESP.new(h)
 local self={h=h,pool={},drops={},coins={},elapsed=0,objectAt=0,frames=0,rays=0}
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local function frame(parent)
  local f=Instance.new('Frame');f.BackgroundTransparency=1;f.BorderSizePixel=0;f.Parent=parent;return f
 end
 local function line(parent)
  local f=frame(parent);f.BackgroundTransparency=0;f.AnchorPoint=Vector2.new(.5,.5)
  local outline=Instance.new('UIStroke');outline.Name='DarkOutline';outline.Color=Color3.new();outline.Thickness=1;outline.Enabled=false;outline.Parent=f
  return f
 end
 local function label(parent)
  local f=Instance.new('TextLabel');f.BackgroundTransparency=1;f.Font=Enum.Font.GothamMedium;f.TextStrokeTransparency=.25;f.TextWrapped=false;f.Parent=parent;return f
 end
 local function segment(f,a,b,color,width)
  local d=b-a;f.Position=UDim2.fromOffset((a.X+b.X)/2,(a.Y+b.Y)/2);f.Size=UDim2.fromOffset(d.Magnitude,width);f.Rotation=math.deg(math.atan2(d.Y,d.X));f.BackgroundColor3=color;f.Visible=true
 end
 local function build(player,char)
  local row={character=char,links={},visibleAt=0,visible=true}
  row.root=frame(gui);row.boxOutline=frame(row.root);row.outlineStroke=Instance.new('UIStroke');row.outlineStroke.Color=Color3.new();row.outlineStroke.Parent=row.boxOutline
  row.fill=frame(row.root);row.fill.BackgroundTransparency=1
  row.stroke=Instance.new('UIStroke');row.stroke.Parent=row.fill
  row.name=label(row.root);row.info=label(row.root);row.health=line(row.root);row.healthNumber=label(row.root)
  row.arrow=label(row.root);row.arrow.Text='^';row.arrow.TextSize=20;row.arrow.Size=UDim2.fromOffset(24,24);row.arrow.AnchorPoint=Vector2.new(.5,.5)
  row.lines={};row.bones={};for i=1,8 do row.lines[i]=line(row.root)end
  row.trace=line(row.root)
  for _,pair in ipairs(char:FindFirstChild('UpperTorso')and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2]);if a and b then row.links[#row.links+1]={a,b};row.bones[#row.bones+1]=line(row.root)end
  end
  row.highlight=Instance.new('Highlight');row.highlight.Name='MM2HubHighlight';row.highlight.Adornee=char;row.highlight.Enabled=false;row.highlight.Parent=gui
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
  row.fill.Visible=false;row.boxOutline.Visible=false;row.name.Visible=false;row.info.Visible=false;row.health.Visible=false;row.healthNumber.Visible=false;row.trace.Visible=false;row.arrow.Visible=false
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
  row.fill.Position=UDim2.fromOffset(x,y);row.fill.Size=UDim2.fromOffset(w,hh);row.fill.BackgroundColor3=c
  row.boxOutline.Position=row.fill.Position;row.boxOutline.Size=row.fill.Size;row.boxOutline.Visible=v.Outline and v.Boxes and v.BoxStyle=='Full';row.outlineStroke.Thickness=v.BoxThickness+2;row.outlineStroke.Transparency=alpha
  row.fill.BackgroundTransparency=v.BoxFill and 1-v.FillAlpha/100 or 1
  row.fill.Visible=v.Boxes or v.BoxFill
  row.stroke.Enabled=v.Boxes and v.BoxStyle=='Full';row.stroke.Color=c;row.stroke.Thickness=v.BoxThickness;row.stroke.Transparency=alpha
  local function drawLine(i,a,b)segment(row.lines[i],a,b,c,v.BoxThickness);row.lines[i].BackgroundTransparency=alpha;row.lines[i].DarkOutline.Enabled=v.Outline;row.lines[i].DarkOutline.Transparency=alpha end
  if v.Boxes and v.BoxStyle=='Corners'then
   local xx,yy=w*v.CornerLength/100,hh*v.CornerLength/100
   drawLine(1,minimum,minimum+Vector2.new(xx,0));drawLine(2,minimum,minimum+Vector2.new(0,yy))
   drawLine(3,Vector2.new(x+w,y),Vector2.new(x+w-xx,y));drawLine(4,Vector2.new(x+w,y),Vector2.new(x+w,y+yy))
   drawLine(5,Vector2.new(x,y+hh),Vector2.new(x+xx,y+hh));drawLine(6,Vector2.new(x,y+hh),Vector2.new(x,y+hh-yy))
   drawLine(7,maximum,maximum-Vector2.new(xx,0));drawLine(8,maximum,maximum-Vector2.new(0,yy))
  end
  for _,f in ipairs({row.name,row.info,row.healthNumber})do f.TextColor3=c;f.TextSize=v.TextSize;f.TextStrokeTransparency=v.Outline and .15 or 1;f.TextTransparency=alpha end
  row.name.Visible=v.Names;row.name.Position=UDim2.fromOffset(x+w/2-140,y-23);row.name.Size=UDim2.fromOffset(280,22)
  row.name.Text=v.NameMode=='Username'and player.Name or v.NameMode=='Both'and(player.DisplayName..' (@'..player.Name..')')or player.DisplayName
  local info={};if v.RoleText then info[#info+1]=role end;if v.Distance then info[#info+1]=math.floor(range)..' st'end
  if v.Weapons then local t=char:FindFirstChildOfClass('Tool');if t then info[#info+1]=t.Name end end
  row.info.Visible=#info>0;row.info.Text=table.concat(info,' | ');row.info.Position=UDim2.fromOffset(x+w/2-150,y+hh+2);row.info.Size=UDim2.fromOffset(300,20)
  if v.Health then
   local ratio=math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1)
   row.health.Visible=true;row.health.Position=UDim2.fromOffset(x-5,y+hh-hh*ratio/2);row.health.Size=UDim2.fromOffset(3,hh*ratio);row.health.BackgroundColor3=Color3.fromRGB(240,70,70):Lerp(Color3.fromRGB(80,225,115),ratio)
  end
  row.healthNumber.Visible=v.HealthNumber;row.healthNumber.Text=tostring(math.ceil(hum.Health));row.healthNumber.Position=UDim2.fromOffset(x-40,y);row.healthNumber.Size=UDim2.fromOffset(34,20)
  if v.Skeleton then
   for i,pair in ipairs(row.links)do if pair[1].Parent and pair[2].Parent then
    local a,va=camera:WorldToViewportPoint(pair[1].Position);local b,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then segment(row.bones[i],Vector2.new(a.X,a.Y),Vector2.new(b.X,b.Y),c,v.BoneWidth)end
   end end
  end
  if v.Tracers then local view=camera.ViewportSize;local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y);segment(row.trace,from,Vector2.new(x+w/2,y+hh),c,v.LineWidth)end
 end
 local function objectLabel(part,key,colorValue)
  local b=Instance.new('BillboardGui');b.Name='MM2HubObject';b.Adornee=part;b.Size=UDim2.fromOffset(90,24);b.AlwaysOnTop=true;b.StudsOffsetWorldSpace=Vector3.new(0,2,0);b.Parent=gui
  local l=label(b);l.Size=UDim2.fromScale(1,1);l.Text=key;l.TextColor3=colorValue;l.TextSize=12;return b
 end
 function self:objects(camera)
  local v=h.values
  for part,b in pairs(self.drops)do if not part.Parent or not v.GunESP then b:Destroy();self.drops[part]=nil end end
  if v.GunESP then for _,o in ipairs(h.world:GetChildren())do if o.Name=='GunDrop'then local p=o:IsA('BasePart')and o or o:FindFirstChildWhichIsA('BasePart',true);if p and not self.drops[p]then self.drops[p]=objectLabel(p,'GUN',Color3.fromRGB(255,220,80))end end end end
  local _,_,bin=h:map();local seen={};local count=0
  if v.CoinESP and bin then for _,coin in ipairs(bin:GetChildren())do
   if coin:IsA('BasePart')and not coin:GetAttribute('Collected')and(coin.Position-camera.CFrame.Position).Magnitude<=v.CoinRange then
    count+=1;if count>150 then break end;seen[coin]=true
    if not self.coins[coin]then self.coins[coin]=objectLabel(coin,'COIN',Color3.fromRGB(135,220,255))end
   end
  end end
  for coin,b in pairs(self.coins)do if not seen[coin]then b:Destroy();self.coins[coin]=nil end end
 end
 scope:connect(h.RunService.PreRender,function(dt)
  self.elapsed+=dt;if self.elapsed<1/h.values.ESPHertz then return end;self.elapsed=0
  local camera=h.world.CurrentCamera;if not camera then return end
  local now=os.clock();self.frames+=1
  for _,player in ipairs(h.roster)do if player~=h.me then self:draw(player,camera,now)end end
  if now>=self.objectAt then self.objectAt=now+.2;self:objects(camera)end
 end)
 h.cleanups[#h.cleanups+1]=function()for player in pairs(self.pool)do remove(player)end end
 return self
end
return ESP

end)()
modules.HubUI=(function()
local HubUI={}
function HubUI.new(h,Library,combat,farm,esp,boxes)
 local self={controls={},groups={},tabs={},syncing=false,nextStats=0,rosterKey=''}
 Library.ForceCheckbox=false
 Library.Scheme.BackgroundColor=Color3.fromRGB(14,17,23)
 Library.Scheme.MainColor=Color3.fromRGB(23,28,37)
 Library.Scheme.OutlineColor=Color3.fromRGB(47,56,70)
 Library.Scheme.AccentColor=Color3.fromRGB(229,73,103)
 Library.Scheme.FontColor=Color3.fromRGB(232,236,242)
 Library.Scheme.Font=Font.fromEnum(Enum.Font.Gotham)
 Library.TweenInfo=TweenInfo.new(.18,Enum.EasingStyle.Quint,Enum.EasingDirection.Out)
 Library.TabTransitionInfo=TweenInfo.new(.22,Enum.EasingStyle.Quart,Enum.EasingDirection.Out)
 for _,key in ipairs({'TabSwitch','Groupbox','Dropdown','ColorPicker','ToggleWindow'})do Library.Animations[key]=true end
 local window=Library:CreateWindow({Title='MM2 Monitor',Footer='v6 | Home: menu | F8: map | End: stop coin farm',Size=UDim2.fromOffset(920,660),Center=true,AutoShow=true,Resizable=true,ShowCustomCursor=false,NotifySide='Right',ToggleKeybind=Enum.KeyCode.Home})
 self.window=window
 local definitions={{'Auto Farm','coins'},{'Combat','crosshair'},{'Player','user'},{'Visuals','eye'},{'Murderer','swords'},{'Sheriff','shield'},{'Settings','settings'}}
 local groupCount={}
 for _,def in ipairs(definitions)do self.tabs[def[1]]=window:AddTab(def[1],def[2]);groupCount[def[1]]=0 end
 local icons={['Coin farm']='coins',['Full bag and pickups']='briefcase',['Role farm']='trophy',Movement='move',['Movement values']='sliders-horizontal',['World physics']='globe',['Aim assistance']='crosshair',Tracers='move-up-right',Shooting='target',Aim='focus',Melee='swords',Throwing='crosshair',['Player ESP']='users',Boxes='box',['Skeleton and health']='activity',Text='type',['Chams and lines']='scan',Objects='gem',['Role colors']='palette',Optimizer='zap',Performance='gauge',General='settings-2'}
 local descriptions={['Coin farm']='Three movement methods; speeds follow the source ranges.', ['Player ESP']='Pooled R6/R15 overlays with one render scheduler.',Optimizer='Changes are restored when disabled or unloaded.',Performance='Runtime support is checked before enabling controls.',General='Local client options and cosmetic guide.'}
 for _,row in ipairs(h.catalog.rows)do
  local groupKey=row.tab..'/'..row.group;local group=self.groups[groupKey]
  if not group then
   groupCount[row.tab]+=1;group=self.tabs[row.tab]:AddGroupbox({Side=groupCount[row.tab]%2==1 and'Left'or'Right',Name=row.group,Description=descriptions[row.group],IconName=icons[row.group]or'sliders-horizontal'});self.groups[groupKey]=group
  end
  local info={Text=row.label,Default=h.values[row.key],Tooltip=row.help}
  local control
  if row.kind=='toggle'then control=group:AddToggle(row.key,info)
  elseif row.kind=='slider'then info.Min=row.min;info.Max=row.max;info.Rounding=row.round;control=group:AddSlider(row.key,info)
  elseif row.kind=='dropdown'then info.Values=row.values;info.Searchable=#row.values>6;control=group:AddDropdown(row.key,info)
  elseif row.kind=='color'then group:AddLabel(row.label):AddColorPicker(row.key,{Default=h.values[row.key],Title=row.label});control=Library.Options[row.key]end
  self.controls[row.key]=control
  local function update(value)
   if self.syncing or h.dead then return end
   local ok,message=h:set(row.key,value)
   if not ok then
    self.syncing=true
    if row.kind=='color'then control:SetValueRGB(h.values[row.key])else control:SetValue(h.values[row.key])end
    self.syncing=false;h:notify(message)
   end
  end
  control:OnChanged(update)
 end
 local boxGroup=self.groups['Auto Farm/Boxes']
 self.boxLabel=boxGroup:AddLabel('Boxes: Off',true)
 boxGroup:AddButton({Text='Open once',Func=function()boxes:request();h:notify(boxes.status)end})
 h.scope:connect(h.changed.Event,function(key,value)
  local c=self.controls[key];if not c then return end
  self.syncing=true;if typeof(value)=='Color3' then c:SetValueRGB(value)else c:SetValue(value)end;self.syncing=false
 end)
 local session=self.tabs['Auto Farm']:AddGroupbox({Side='Right',Name='Session monitor',IconName='activity'})
 self.farmLabel=session:AddLabel('Farm: Off',true)
 self.roundLabel=session:AddLabel('Round: resolving...',true)
 self.currencyLabel=session:AddLabel('Currency: waiting for a verified counter',true)
 self.monitorLabel=session:AddLabel('Server monitor: connecting...',true)
 session:AddButton({Text='Open floor plan (F8)',Func=function()local m=h.monitor;if m and m.OpenMap then m.OpenMap()end end})
 session:AddButton({Text='Stop farming',Func=function()h:set('Farm',false);h:set('WinInnocent',false);h:set('WinSheriff',false);h:set('WinMurder',false);h:set('FarmEXP',false);h:notify('Farming stopped')end})
 local list=self.tabs.Player:AddGroupbox({Side='Right',Name='Player list',IconName='users',Description='Search by username. Actions use the selected player.'})
 local selected=list:AddDropdown('SelectedPlayer',{Text='Selected player',Values={},Searchable=true,AllowNull=true})
 selected:OnChanged(function(value)h.selected=value end);self.selected=selected
 self.playerLabel=list:AddLabel('Select a player to inspect.',true)
 local spectateScope=nil
 local function endSpectate()
  if spectateScope then spectateScope:destroy();spectateScope=nil end
 end
 list:AddButton({Text='Spectate selected',Func=function()
  endSpectate();local p=h.selected and h.Players:FindFirstChild(h.selected);local hum
  if p then local _,_,found=h:avatar(p);hum=found end
  local camera=h.world.CurrentCamera;if not hum or not camera then h:notify('Select a living player first');return end
  spectateScope=h.Scope.new();spectateScope:patch(camera,'CameraSubject',hum);h:notify('Spectating '..p.Name)
 end})
 list:AddButton({Text='Stop spectating',Func=endSpectate})
 list:AddButton({Text='Teleport to selected',Func=function()
  local p=h.selected and h.Players:FindFirstChild(h.selected);local _,own=h:avatar();local target
  if p then local _,r=h:avatar(p);target=r end
  if own and target then own.CFrame=target.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a living character')end
 end})
 list:AddButton({Text='Copy username',Func=function()if h.selected and type(setclipboard)=='function'then setclipboard(h.selected);h:notify('Username copied')end end})
 local murder=self.groups['Murderer/Melee']
 murder:AddButton({Text='Attack selected player',Func=function()if h.selected then combat:killPass(true,h.selected)else h:notify('Select a player in Player first')end end})
 self.groups['Murderer/Throwing']:AddButton({Text='Throw at current target',Func=function()if not combat:throw()then h:notify('No valid knife target or knife is not ready')end end})
 self.groups['Sheriff/Shooting']:AddButton({Text='Shoot murderer (Q)',Func=function()if not combat:shoot()then h:notify('No valid murderer target or gun is not ready')end end})
 local configs=self.tabs.Settings:AddGroupbox({Side='Left',Name='Configs',IconName='folder',Description='Explicit loading; gameplay toggles stay off on startup.'})
 local profileName='Default'
 configs:AddInput('ProfileName',{Text='Profile name',Default=profileName,ClearTextOnFocus=false,MaxLength=32,Callback=function(value)profileName=value end})
 local profiles=configs:AddDropdown('Profiles',{Text='Saved profiles',Values={},AllowNull=true,Searchable=true})
 local function refreshProfiles()local names={};for name in pairs(h.profiles)do if type(name)=='string'then names[#names+1]=name end end;table.sort(names);profiles:SetValues(names)end
 refreshProfiles()
 configs:AddButton({Text='Save profile',Func=function()local _,message=h:saveProfile(profileName);refreshProfiles();h:notify(message)end})
 configs:AddButton({Text='Load selected profile',Func=function()
  local data=h.profiles[profiles.Value];if not data then h:notify('Select a saved profile');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 configs:AddButton({Text='Reset controls',DoubleClick=true,Func=function()
  local defaults={version=1,values=h.catalog.values()};local _,message=h:apply(defaults);h:notify(message)
 end})
 configs:AddButton({Text='Copy config JSON',Func=function()
  if type(setclipboard)~='function'then h:notify('Clipboard API is unavailable');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Configuration copied')
 end})
 configs:AddInput('ImportJSON',{Text='Import config JSON',Default='',Placeholder='Paste JSON, then press Enter',Finished=true,ClearTextOnFocus=false,Callback=function(body)
  if body==''then return end;if #body>262144 then h:notify('Configuration exceeds 256 KB');return end
  local ok,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not ok then h:notify('Invalid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 local about=self.tabs.Settings:AddGroupbox({Side='Right',Name='About',IconName='info'})
 about:AddLabel('MM2 Monitor v6\nObsidian UI (MIT), with original feature adapters.\nVisual references: Coral, Sirocco, and the supplied Lua library.',true)
 self.healthLabel=about:AddLabel('Renderer diagnostics will appear here.',true)
 about:AddLabel('Home toggles the hub. F8 opens the retained floor plan. End stops coin farming. Q fires at the murderer when a gun is ready.',true)
 self.groups['Settings/General']:AddButton({Text='Unload hub',DoubleClick=true,Func=function()Library:Unload()end})
 Library:OnUnload(function()h:destroy()end)
 h.cleanups[#h.cleanups+1]=endSpectate
 h.notification=function(message)if not h.dead then Library:Notify({Title='MM2 Monitor',Description=message,Time=5})end end
 function self:step(now)
  if now<self.nextStats then return end;self.nextStats=now+.5
  self.farmLabel:SetText('Farm: '..h.farmStatus)
  local boxValues=h.catalog.byKey.BoxID.values;local boxKey=table.concat(boxValues,'\0')
  if boxKey~=self.boxKey then self.boxKey=boxKey;self.controls.BoxID:SetValues(boxValues)end
  self.boxLabel:SetText('Boxes: '..boxes.status..' | opened: '..boxes.opened..'\nLast drop: '..boxes.lastDrop)
  local map=h:map();local role,alive=h:role(h.me);self.roundLabel:SetText('Map: '..(map and map.Name or'Lobby / transitioning')..' | '..tostring(role or'Dead')..(alive and''or' | inactive'))
  local monitor=h.monitor;self.monitorLabel:SetText('Server monitor: '..tostring(monitor and monitor.Status or'Unavailable'))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..': '..tostring(row.value)..(row.limit and' / '..row.limit or'')..' ['..tostring(row.source)..']'end end end
  self.currencyLabel:SetText(#totals>0 and table.concat(totals,'\n')or'Currency: waiting for an active round counter')
  local names={};for _,p in ipairs(h.roster)do if p~=h.me then names[#names+1]=p.Name end end;table.sort(names)
  local key=table.concat(names,'\0');if key~=self.rosterKey then self.rosterKey=key;selected:SetValues(names)end
  local p=h.selected and h.Players:FindFirstChild(h.selected)
  if p then local r,a=h:role(p);self.playerLabel:SetText(p.DisplayName..' (@'..p.Name..')\n'..tostring(r or'Dead')..' | '..(a and'Alive'or'Inactive'))else self.playerLabel:SetText('Select a player to inspect.')end
  local count=0;for _ in pairs(esp.pool)do count+=1 end
  self.healthLabel:SetText('ESP pools: '..count..' | frames: '..esp.frames..'\nVisibility rays: '..esp.rays..' total\nCoin targets indexed: '..tostring(farm.bin and #farm.bin:GetChildren()or 0))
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
 h:notify('Ready. All gameplay automation starts off.')
 return result
end
return Runtime

end)()
 local Library=(function()
local cloneref = (cloneref or clonereference or function(instance: any)
    return instance
end)
local CoreGui: CoreGui = cloneref(game:GetService("CoreGui"))
local GuiService: GuiService = cloneref(game:GetService("GuiService"))
local Players: Players = cloneref(game:GetService("Players"))
local RunService: RunService = cloneref(game:GetService("RunService"))
local SoundService: SoundService = cloneref(game:GetService("SoundService"))
local UserInputService: UserInputService = cloneref(game:GetService("UserInputService"))
local TextService: TextService = cloneref(game:GetService("TextService"))
local Teams: Teams = cloneref(game:GetService("Teams"))
local TweenService: TweenService = cloneref(game:GetService("TweenService"))

local getgenv = getgenv or function()
    return shared
end
local setclipboard = setclipboard or nil
local protectgui = protectgui or (syn and syn.protect_gui) or function() end
local gethui = gethui or function()
    return CoreGui
end

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
local Mouse = cloneref(LocalPlayer:GetMouse())

local Labels = {}
local Buttons = {}
local Toggles = {}
local Options = {}
local Tooltips = {}

local BaseURL = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"
local CustomImageManager = {}
local CustomImageManagerAssets = {
    TransparencyTexture = {
        RobloxId = 139785960036434,
        Path = "Obsidian/assets/TransparencyTexture.png",
        URL = BaseURL .. "assets/TransparencyTexture.png",

        Id = nil,
    },

    SaturationMap = {
        RobloxId = 4155801252,
        Path = "Obsidian/assets/SaturationMap.png",
        URL = BaseURL .. "assets/SaturationMap.png",

        Id = nil,
    },

    LoadingIcon = {
        RobloxId = 97544096941083,
        Path = "Obsidian/assets/LoadingIcon.png",
        URL = BaseURL .. "assets/LoadingIcon.png",

        Id = nil,
    },

    CheckIcon = {
        RobloxId = 97682394690683,
        Path = "Obsidian/assets/CheckIcon.png",
        URL = BaseURL .. "assets/CheckIcon.png",

        Id = nil,
    },
}
do
    local function RecursiveCreatePath(Path: string, IsFile: boolean?)
        if not isfolder or not makefolder then
            return
        end

        local Segments = Path:split("/")
        local TraversedPath = ""

        if IsFile then
            table.remove(Segments, #Segments)
        end

        for _, Segment in ipairs(Segments) do
            if not isfolder(TraversedPath .. Segment) then
                makefolder(TraversedPath .. Segment)
            end

            TraversedPath = TraversedPath .. Segment .. "/"
        end

        return TraversedPath
    end

    function CustomImageManager.AddAsset(
        AssetName: string,
        RobloxAssetId: number,
        URL: string,
        ForceRedownload: boolean?
    )
        if CustomImageManagerAssets[AssetName] ~= nil then
            error(string.format("Asset %q already exists", AssetName))
        end

        assert(typeof(RobloxAssetId) == "number", "RobloxAssetId must be a number")

        CustomImageManagerAssets[AssetName] = {
            RobloxId = RobloxAssetId,
            Path = string.format("Obsidian/custom_assets/%s", AssetName),
            URL = URL,

            Id = nil,
        }

        CustomImageManager.DownloadAsset(AssetName, ForceRedownload)
    end

    function CustomImageManager.GetAsset(AssetName: string)
        if not CustomImageManagerAssets[AssetName] then
            return nil
        end

        local AssetData = CustomImageManagerAssets[AssetName]
        if AssetData.Id then
            return AssetData.Id
        end

        local AssetID = string.format("rbxassetid://%s", AssetData.RobloxId)

        if getcustomasset then
            local Success, NewID = pcall(getcustomasset, AssetData.Path)

            if Success and NewID then
                AssetID = NewID
            end
        end

        AssetData.Id = AssetID
        return AssetID
    end

    function CustomImageManager.DownloadAsset(AssetName: string, ForceRedownload: boolean?)
        if not getcustomasset or not writefile or not isfile then
            return false, "missing functions"
        end

        local AssetData = CustomImageManagerAssets[AssetName]

        RecursiveCreatePath(AssetData.Path, true)

        if ForceRedownload ~= true and isfile(AssetData.Path) then
            return true, nil
        end

        local success, errorMessage = pcall(function()
            writefile(AssetData.Path, game:HttpGet(AssetData.URL))
        end)

        return success, errorMessage
    end

    for AssetName, _ in CustomImageManagerAssets do
        CustomImageManager.DownloadAsset(AssetName)
    end
end

local Library = {
    LocalPlayer = LocalPlayer,
    IsRobloxFocused = true,

    --// Device \\--
    DevicePlatform = nil,
    IsMobile = false,

    --// Obsidian Windows \\--
    ScreenGui = nil,
    Floats = nil,
    Overlay = nil,

    Window = nil,
    WindowContainer = nil,

    --// Search \\--
    SearchText = "",
    Searching = false,
    GlobalSearch = false,
    LastSearchTab = nil,

    --// Tabs \\--
    ActiveTab = nil,
    PreviousTab = nil,
    Tabs = {},
    TabButtons = {},

    --// Dependency Boxes \\--
    DependencyBoxes = {},

    --// Keybinds Frame \\--
    KeybindFrame = nil,
    KeybindContainer = nil,
    KeybindToggles = {},
    KeybindMenu = nil,

    --// Notifications \\--
    Notifications = {},
    NotifySide = "Right",
    NotifyTweenInfo = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),

    --// Dialogues \\--
    Dialogues = {},
    ActiveDialog = nil,

    --// Loading Window \\--
    ActiveLoading = nil,

    --// Context Menu \\--
    ContextMenus = {},

    --// Corners \\--
    Corners = {},
    SpecificCorners = {},

    --// Animations \\--
    TweenInfo = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),

    TabTransitionInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    TabSwipeOffset = 26,
    TabSwipeFrom = "bottom",

    WindowAnimationInfo = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    DropdownTransitionInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    KeyPickerTransitionInfo = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    ColorPickerTransitionInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),

    GroupboxTweenInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    RotatingChevronTweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),

    Animations = {
        ToggleWindow = false,
        TabSwitch = false,
        Groupbox = false,
        Dropdown = false,
        KeyPicker = false,
        ColorPicker = false,
    },

    --// States \\--
    Toggled = false,
    Unloaded = false,

    --// Elements \\--
    Labels = Labels,
    Buttons = Buttons,
    Toggles = Toggles,
    Options = Options,

    --// Options \\--
    ToggleKeybind = Enum.KeyCode.RightControl,
    ShowToggleFrameInKeybinds = true,

    NotifyOnError = false,
    ShowCustomCursor = true,
    ForceCheckbox = false,

    CantDragForced = false,
    DraggableElements = {},

    --// Pop Out \\--
    PopOutSnapDistance = 80,
    PopOutDragThreshold = 8,
    PopOutHoldTime = 0.15,

    --// Signals \\--
    Signals = {},
    UnloadSignals = {},

    OriginalMinSize = Vector2.new(480, 360),
    MinSize = Vector2.new(480, 360),
    DPIScale = 1,
    CornerRadius = 4,

    --// Scheme \\--
    IsLightTheme = false,
    Scheme = {
        BackgroundColor = Color3.fromRGB(15, 15, 15),
        MainColor = Color3.fromRGB(25, 25, 25),
        AccentColor = Color3.fromRGB(125, 85, 255),
        OutlineColor = Color3.fromRGB(40, 40, 40),
        FontColor = Color3.new(1, 1, 1),
        Font = Font.fromEnum(Enum.Font.Code),

        RedColor = Color3.fromRGB(255, 50, 50),
        DestructiveColor = Color3.fromRGB(220, 38, 38),
        DarkColor = Color3.new(0, 0, 0),
        WhiteColor = Color3.new(1, 1, 1),

        BackgroundImage = ""
    },

    --// Registry \\--
    Registry = {},
    Scales = {},
    ScalesOffset = {},

    --// Mouse \\--
    OriginalMouseIconEnabled = UserInputService.MouseIconEnabled,
    ShowCursorBinding = string.sub(tostring({}), 10),

    --// Image Manager \\--
    ImageManager = CustomImageManager,

    --// Misc \\--
    Notify = nil, Toggle = nil -- we love luau lsp
}

if RunService:IsStudio() then
    if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
        Library.IsMobile = true
        Library.OriginalMinSize = Vector2.new(480, 240)
    else
        Library.IsMobile = false
        Library.OriginalMinSize = Vector2.new(480, 360)
    end
else
    pcall(function()
        Library.DevicePlatform = UserInputService:GetPlatform()
    end)

    Library.IsMobile = (Library.DevicePlatform == Enum.Platform.Android or Library.DevicePlatform == Enum.Platform.IOS)
    Library.OriginalMinSize = Library.IsMobile and Vector2.new(480, 240) or Vector2.new(480, 360)
end

local Templates = {
    --// UI \\--
    Frame = {
        BorderSizePixel = 0,
    },
    ImageLabel = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    },
    ImageButton = {
        AutoButtonColor = false,
        BorderSizePixel = 0,
    },
    ScrollingFrame = {
        BorderSizePixel = 0,
    },
    TextLabel = {
        BorderSizePixel = 0,
        FontFace = "Font",
        RichText = true,
        TextColor3 = "FontColor",
    },
    TextButton = {
        AutoButtonColor = false,
        BorderSizePixel = 0,
        FontFace = "Font",
        RichText = true,
        TextColor3 = "FontColor",
    },
    TextBox = {
        BorderSizePixel = 0,
        FontFace = "Font",
        PlaceholderColor3 = function()
            local H, S, V = Library.Scheme.FontColor:ToHSV()
            return Color3.fromHSV(H, S, V / 2)
        end,
        Text = "",
        TextColor3 = "FontColor",
    },
    UIListLayout = {
        SortOrder = Enum.SortOrder.LayoutOrder,
    },
    UIStroke = {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    },

    --// Library \\--
    Window = {
        Title = "No Title",
        Footer = "No Footer",

        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.fromOffset(720, 600),
        IconSize = UDim2.fromOffset(30, 30),

        AutoShow = true,
        Center = true,
        Resizable = true,
        AlwaysOnTop = false,

        --// Window Snapping \\--
        Snapping = false,
        SnapDistance = 28,
        SnapMargin = 8,
        SnapAvoidCoreGui = true,

        SearchbarSize = UDim2.fromScale(1, 1),
        GlobalSearch = false,

        CornerRadius = 4,
        NotifySide = "Right",
        ShowCustomCursor = true,

        Font = Enum.Font.Code,
        ToggleKeybind = Enum.KeyCode.RightControl,

        ShowMobileButtons = true,
        MobileButtonsSide = "Left",

        UnlockMouseWhileOpen = true,

        EnableSidebarResize = false,
        EnableCompacting = true,
        DisableCompactingSnap = false,
        SidebarCompacted = false,
        MinContainerWidth = 256,

        --// Snapping \\--
        MinSidebarWidth = 128,
        SidebarCompactWidth = 48,
        SidebarCollapseThreshold = 0.5,

        --// Dragging \\--
        CompactWidthActivation = 128,

        --// Background \\--
        BackgroundImage = "",

        --// Animations \\--
        Animations = {
            ToggleWindow = false,
            TabSwitch = false,
            Groupbox = false,
            Dropdown = false,
            KeyPicker = false,
            ColorPicker = false,
        },

        TabTransitionTime = 0.22,
        TabSwipeOffset = 26,
        TabSwipeFrom = "bottom",
        TabButtonsStyle = {
            Gap = 0,
            Padding = 0,
            CornerRadius = 0,
            Indicator = false,
            IndicatorWidth = 2,
            IndicatorHeight = 20,
        },
    },
    Groupbox = {
        Side = 1,
        Name = "Groupbox",
        IconName = nil,
        Description = nil,
        Visible = true,
        Collapsed = false,
        DisableCollapsing = false,
        MaxHeight = nil,
        PopOut = true,
        MaxPopOutHeight = nil,
        PopOutWidth = nil,
    },
    Tabbox = {
        Side = 1,
        Name = nil,
        MaxHeight = nil,
        PopOut = true,
        MaxPopOutHeight = nil,
        PopOutWidth = nil,
    },
    Settings = {
        Width = nil,
    },
    Dialog = {
        Title = "Dialog",
        Description = "Description",
        AutoDismiss = true,
        OutsideClickDismiss = true,
        FooterButtons = {}
    },
    Loading = {
        Title = "mspaint",
        Icon = 95816097006870,
        IconSize = UDim2.fromOffset(30, 30),

        LoadingIcon = CustomImageManager.GetAsset("LoadingIcon"),
        LoadingIconColor = nil,
        LoadingIconTweenTime = 1,

        CurrentStep = 0,
        TotalSteps = 10,

        ShowSidebar = false,
        AutoResizeHeight = false,
        AlwaysOnTop = true,

        WindowWidth = 450,
        WindowHeight = 275,

        ContentWidth = 450,
        SidebarWidth = 250,
    },
    Toggle = {
        Text = "Toggle",
        Default = false,

        Callback = function() end,
        Changed = function() end,

        Risky = false,
        Disabled = false,
        Visible = true,
    },
    Input = {
        Text = "Input",
        Default = "",
        Finished = false,
        Numeric = false,
        ClearTextOnFocus = true,
        ClearTextOnBlur = false,
        Placeholder = "",
        AllowEmpty = true,
        EmptyReset = "---",

        Callback = function() end,
        Changed = function() end,
        VerifyValue = nil,

        Disabled = false,
        Visible = true,
    },
    Slider = {
        Text = "Slider",
        Default = 0,
        Min = 0,
        Max = 100,
        Rounding = 0,

        Prefix = "",
        Suffix = "",

        Callback = function() end,
        Changed = function() end,

        Disabled = false,
        Visible = true,

        AllowRightClickInput = true
    },
    Dropdown = {
        Values = {},
        DisabledValues = {},
        ValueImages = {},

        Multi = false,
        DragSelect = false,
        MaxVisibleDropdownItems = 8,
        KeepDisabledValuePosition = false,
        AutoWidth = false,

        Callback = function() end,
        Changed = function() end,

        Disabled = false,
        Visible = true,
    },
    Viewport = {
        Object = nil,
        Camera = nil,
        Clone = true,
        AutoFocus = true,
        Interactive = false,
        Height = 200,
        Visible = true,
    },
    Image = {
        Image = "",
        Transparency = 0,
        BackgroundTransparency = 0,
        Color = Color3.new(1, 1, 1),
        RectOffset = Vector2.zero,
        RectSize = Vector2.zero,
        ScaleType = Enum.ScaleType.Fit,
        Height = 200,
        Visible = true,
    },
    Video = {
        Video = "",
        Looped = false,
        Playing = false,
        Volume = 1,
        Height = 200,
        Visible = true,
    },
    UIPassthrough = {
        Instance = nil,
        Height = 24,
        Visible = true,
    },

    --// Addons \\-
    KeyPicker = {
        Text = "KeyPicker",

        Default = "None",
        DefaultModifiers = {},

        Blacklisted = {},
        BlacklistedModifiers = {},
        Whitelisted = {},
        WhitelistedModifiers = {},

        Mode = "Toggle",
        Modes = { "Always", "Toggle", "Hold" },
        SyncToggleState = false,

        Callback = function() end,
        ChangedCallback = function() end,
        Changed = function() end,
        Clicked = function() end,
    },
    ColorPicker = {
        Default = Color3.new(1, 1, 1),

        Resizable = true,

        Callback = function() end,
        Changed = function() end,
    },
}

local Places = {
    Bottom = { 0, 1 },
    Right = { 1, 0 },
}
local Sizes = {
    Left = { 0.5, 1 },
    Right = { 0.5, 1 },
}
local SideIndex = {
    left = 1,
    right = 2,
}

--// Scheme Functions \\--
local SchemeReplaceAlias = {
    RedColor = "Red",
    WhiteColor = "White",
    DarkColor = "Dark"
}

local SchemeAlias = {
    Red = "RedColor",
    White = "WhiteColor",
    Dark = "DarkColor"
}

local function GetSchemeValue(Index)
    if not Index then
        return nil
    end

    local ReplaceAliasIndex = SchemeReplaceAlias[Index]
    if ReplaceAliasIndex and Library.Scheme[ReplaceAliasIndex] ~= nil then
        Library.Scheme[Index] = Library.Scheme[ReplaceAliasIndex]
        Library.Scheme[ReplaceAliasIndex] = nil

        return Library.Scheme[Index]
    end

    local AliasIndex = SchemeAlias[Index]
    if AliasIndex and Library.Scheme[AliasIndex] ~= nil then
        warn(string.format("Scheme Value %q is deprecated, please use %q instead.", Index, AliasIndex))
        return Library.Scheme[AliasIndex]
    end

    return Library.Scheme[Index]
end

local function GetTextStrokeColor(): Color3
    local Color = Library.Scheme.FontColor
    return (Color.R * 0.299 + Color.G * 0.587 + Color.B * 0.114) > 0.5 and Library.Scheme.DarkColor or Library.Scheme.WhiteColor
end

--// Basic Functions \\--
local function WaitForEvent(Event, Timeout, Condition)
    local Bindable = Instance.new("BindableEvent")
    local Connection = Event:Once(function(...)
        if not Condition or typeof(Condition) == "function" and Condition(...) then
            Bindable:Fire(true)
        else
            Bindable:Fire(false)
        end
    end)
    task.delay(Timeout, function()
        Connection:Disconnect()
        Bindable:Fire(false)
    end)

    local Result = Bindable.Event:Wait()
    Bindable:Destroy()

    return Result
end

local function IsMouseInput(Input: InputObject, IncludeM2: boolean?)
    return Input.UserInputType == Enum.UserInputType.MouseButton1
        or (IncludeM2 == true and Input.UserInputType == Enum.UserInputType.MouseButton2)
        or Input.UserInputType == Enum.UserInputType.Touch
end
local function IsClickInput(Input: InputObject, IncludeM2: boolean?)
    return IsMouseInput(Input, IncludeM2)
        and Input.UserInputState == Enum.UserInputState.Begin
        and Library.IsRobloxFocused
end
local function IsHoverInput(Input: InputObject)
    return (Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch)
        and Input.UserInputState == Enum.UserInputState.Change
end
local function IsDragInput(Input: InputObject, IncludeM2: boolean?)
    return IsMouseInput(Input, IncludeM2)
        and (Input.UserInputState == Enum.UserInputState.Begin or Input.UserInputState == Enum.UserInputState.Change)
        and Library.IsRobloxFocused
end
local function IsMouseClickInput(Input: InputObject)
    return Input.UserInputType == Enum.UserInputType.MouseButton1 or
        Input.UserInputType == Enum.UserInputType.MouseButton2 or
        Input.UserInputType == Enum.UserInputType.MouseButton3
end
local function IsMovementInput(Input: InputObject)
    return (Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch)
        and Library.IsRobloxFocused
end

local function GetTableSize(Table: { [any]: any })
    local Size = 0

    for _, _ in Table do
        Size += 1
    end

    return Size
end
local function IsSequentialArray(Table: { [any]: any })
    for Key in Table do
        if typeof(Key) ~= "number" or Key < 1 or Key % 1 ~= 0 then
            return false
        end
    end

    return true
end

local function IsDropdownDivider(Value: any): boolean
    return typeof(Value) == "table" and Value.DropdownDivider == true
end

function Library:DropdownDivider(Title: string?)
    return { DropdownDivider = true, Title = Title }
end

local function StopTween(Tween: TweenBase, Destroy: boolean?)
    if not Tween then
        return
    end

    if Tween.PlaybackState == Enum.PlaybackState.Playing then
        Tween:Cancel()
    end

    if Destroy == true then
        pcall(Tween.Destroy, Tween)
    end
end

local function Trim(Text: string)
    return Text:match("^%s*(.-)%s*$")
end
local function IsNumberPrefix(Text: string)
    return Text ~= "" and tonumber(Text .. "0") ~= nil
end
local function Round(Value, Rounding)
    assert(Rounding >= 0, "Invalid rounding number.")

    if Rounding == 0 then
        return math.floor(Value)
    end

    return tonumber(string.format("%." .. Rounding .. "f", Value))
end
local function ToUDim(Offset: number, ParentLength: number)
    local Whole = math.floor(Offset)
    if Offset == Whole or ParentLength <= 0 then
        return UDim.new(0, Whole)
    end

    return UDim.new((Offset - Whole) / ParentLength, Whole)
end

--// Fuzzy Search \\--
local function LowerText(Text: string): string
    return (Text:lower():gsub("[\195\206\208][\128-\191]", function(Char)
        local Code = utf8.codepoint(Char)
        if (Code >= 0xC0 and Code <= 0xDE and Code ~= 0xD7) or (Code >= 0x391 and Code <= 0x3AB) or (Code >= 0x410 and Code <= 0x42F) then
            return utf8.char(Code + 32)
        elseif Code >= 0x400 and Code <= 0x40F then
            return utf8.char(Code + 80)
        end

        return Char
    end))
end

local function FuzzyScore(Text: string, Search: string): (boolean, number)
    if Search == "" then
        return true, 0
    end
    if Text == "" then
        return false, 0
    end

    --// Fast path: literal substring match (also the best possible score) \\--
    local ExactIdx = Text:find(Search, 1, true)
    if ExactIdx then
        local PrevChar = ExactIdx > 1 and Text:sub(ExactIdx - 1, ExactIdx - 1) or ""
        local AtBoundary = ExactIdx == 1 or PrevChar:match("[%s%p_]") ~= nil

        return true, 1e5 - ExactIdx + (AtBoundary and 500 or 0) + (Search:len() * 5)
    end

    --// Fallback: fuzzy, in-order, non-consecutive character matching \\--
    local TextChars, SearchChars = {}, {}
    for Char in Text:gmatch(utf8.charpattern) do table.insert(TextChars, Char) end
    for Char in Search:gmatch(utf8.charpattern) do table.insert(SearchChars, Char) end

    local TextLen, SearchLen = #TextChars, #SearchChars
    if SearchLen > TextLen then
        return false, 0
    end

    local SearchIdx = 1
    local Score = 0
    local RunLength = 0
    local LastMatchIdx = 0

    for TextIdx = 1, TextLen do
        if SearchIdx > SearchLen then
            break
        end

        if TextChars[TextIdx] == SearchChars[SearchIdx] then
            local PrevChar = TextIdx > 1 and TextChars[TextIdx - 1] or ""
            local AtBoundary = TextIdx == 1 or PrevChar:match("[%s%p_]") ~= nil

            RunLength = (LastMatchIdx == TextIdx - 1) and (RunLength + 1) or 1
            Score += 1 + (AtBoundary and 6 or 0) + math.min(RunLength - 1, 5) * 3

            LastMatchIdx = TextIdx
            SearchIdx += 1
        end
    end

    if SearchIdx <= SearchLen then
        return false, 0 --// Not every Search character was found, in order
    end

    Score -= (LastMatchIdx - SearchLen) * 0.05 --// Slightly favour tighter matches
    return true, Score
end

local function NormalizeSearch(Search: string): string
    return (Search:gsub("%s+", ""))
end

local function TryFuzzyMatch(Text: any, Search: string): (boolean, number)
    if typeof(Text) ~= "string" or Text == "" then
        return false, 0
    end

    return FuzzyScore(LowerText(Text), Search)
end

local function FuzzyMatchScore(Text: any, Search: string): number
    if typeof(Text) ~= "string" or Text == "" then
        return 0
    end

    local Normalized = NormalizeSearch(LowerText(Text))
    local Matched, Score = FuzzyScore(Normalized, Search)
    if not Matched then
        return 0
    end

    if Normalized == Search then
        Score += 1000
    end

    return Score
end

local function MatchesSearch(ElementInfo, Search: string, ForceMatch: boolean?): boolean
    if not ElementInfo then
        return false
    end
    if ForceMatch then
        return true
    end

    if TryFuzzyMatch(ElementInfo.Text, Search) then
        return true
    end
    if TryFuzzyMatch(ElementInfo.Tooltip, Search) then
        return true
    end
    if TryFuzzyMatch(ElementInfo.DisabledTooltip, Search) then
        return true
    end

    --// Optional: search inside Dropdown value lists, so e.g. searching a specific option name reveals the Dropdown that contains it \\--
    if typeof(ElementInfo.Values) == "table" then
        local Checked = 0
        for Key, Value in ElementInfo.Values do
            Checked += 1
            if Checked > 200 then
                break
            end

            if IsDropdownDivider(Value) then
                continue
            end

            if TryFuzzyMatch(Value, Search) or (typeof(Value) ~= "string" and TryFuzzyMatch(tostring(Value), Search)) then
                return true
            end
            if typeof(Key) == "string" and TryFuzzyMatch(Key, Search) then
                return true
            end
        end
    end

    return false
end

local function GetPlayers(ExcludeLocalPlayer: boolean?)
    local PlayerList = Players:GetPlayers()

    if ExcludeLocalPlayer then
        local Idx = table.find(PlayerList, LocalPlayer)
        if Idx then
            table.remove(PlayerList, Idx)
        end
    end

    table.sort(PlayerList, function(Player1, Player2)
        return Player1.Name:lower() < Player2.Name:lower()
    end)

    return PlayerList
end
local function GetTeams()
    local TeamList = Teams:GetTeams()

    table.sort(TeamList, function(Team1, Team2)
        return Team1.Name:lower() < Team2.Name:lower()
    end)

    return TeamList
end

--// Deferred Layout \\--
local QueuedResizes = {}
local ResizeFlushQueued = false
local SearchUpdateQueued = false
local DependencyUpdateQueued = false

local function IsTabShown(Tab): boolean
    if Tab.ParentTab then
        return Tab.ParentTab.ActiveSubTab == Tab and Library.ActiveTab == Tab.ParentTab
    end

    return Library.ActiveTab == Tab
end

local function FlushResizes()
    ResizeFlushQueued = false

    local Boxes = QueuedResizes
    QueuedResizes = {}

    if Library.Unloaded then
        return
    end

    for Box in Boxes do
        if not Box.Destroyed then
            Box:Resize()
        end
    end
end

local function QueueResize(Box)
    if not Box or Box.Destroyed or not Box.Resize then
        return
    end

    local Tab = Box.Tab
    if not Box.PoppedOut and typeof(Tab) == "table" and Tab.Groupboxes and not IsTabShown(Tab) then
        Tab.DirtyBoxes = Tab.DirtyBoxes or {}
        Tab.DirtyBoxes[Box] = true
        return
    end

    QueuedResizes[Box] = true
    if ResizeFlushQueued then
        return
    end

    ResizeFlushQueued = true
    task.defer(FlushResizes)
end

local function FlushTabLayout(Tab)
    if not Tab then
        return
    end

    local Boxes = Tab.DirtyBoxes
    if Boxes then
        Tab.DirtyBoxes = nil

        for Box in Boxes do
            if not Box.Destroyed then
                Box:Resize(true)
            end
        end
    end

    if Tab.ActiveSubTab then
        FlushTabLayout(Tab.ActiveSubTab)
    end
end

local function QueueSearchUpdate()
    if SearchUpdateQueued then
        return
    end

    SearchUpdateQueued = true
    task.defer(function()
        SearchUpdateQueued = false

        if Library.Searching and not Library.Unloaded then
            Library:UpdateSearch(Library.SearchText)
        end
    end)
end

function Library:UpdateDependencyBoxes(Immediate: boolean?)
    if not Immediate then
        if DependencyUpdateQueued then
            return
        end

        DependencyUpdateQueued = true
        task.defer(Library.UpdateDependencyBoxes, Library, true)
        return
    end

    DependencyUpdateQueued = false
    if Library.Unloaded then
        return
    end

    for _, Depbox in Library.DependencyBoxes do
        Depbox:Update(true)
    end

    if Library.Searching then
        Library:UpdateSearch(Library.SearchText)
    end
end

function Library:UpdateAddons(Parent)
    if not Parent or not Parent.Addons then
        return
    end

    for _, Addon in Parent.Addons do
        Addon:Update()
    end
end

local function CheckDepbox(Box, Search, ForceVisible: boolean?)
    local VisibleElements = 0
    local BestScore = 0

    for _, ElementInfo in Box.Elements do
        if ElementInfo.Type == "Divider" then
            ElementInfo.Holder.Visible = false
            continue
        elseif ElementInfo.SubButton then
            --// Check if any of the Buttons Name matches with Search
            local Visible = false

            --// Check if Search matches Element's Name and if Element is Visible
            if MatchesSearch(ElementInfo, Search, ForceVisible) and ElementInfo.Visible then
                Visible = true
                BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.Text, Search))
            else
                ElementInfo.Base.Visible = false
            end
            if MatchesSearch(ElementInfo.SubButton, Search, ForceVisible) and ElementInfo.SubButton.Visible then
                Visible = true
                BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.SubButton.Text, Search))
            else
                ElementInfo.SubButton.Base.Visible = false
            end
            ElementInfo.Holder.Visible = Visible
            if Visible then
                VisibleElements += 1
            end

            continue
        end

        --// Check if Search matches Element's Name and if Element is Visible
        if ElementInfo.Text and MatchesSearch(ElementInfo, Search, ForceVisible) and ElementInfo.Visible then
            ElementInfo.Holder.Visible = true
            VisibleElements += 1
            BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.Text, Search))
        else
            ElementInfo.Holder.Visible = false
        end
    end

    for _, Depbox in Box.DependencyBoxes do
        if not Depbox.Visible then
            continue
        end

        local DepVisible, DepScore = CheckDepbox(Depbox, Search, ForceVisible)
        VisibleElements += DepVisible
        if DepScore > BestScore then
            BestScore = DepScore
        end
    end

    Box.Holder.Visible = VisibleElements > 0
    return VisibleElements, BestScore
end
local function RestoreDepbox(Box)
    for _, ElementInfo in Box.Elements do
        ElementInfo.Holder.Visible = ElementInfo.Visible ~= false

        if ElementInfo.SubButton then
            ElementInfo.Base.Visible = ElementInfo.Visible
            ElementInfo.SubButton.Base.Visible = ElementInfo.SubButton.Visible
        end
    end

    for _, Depbox in Box.DependencyBoxes do
        RestoreDepbox(Depbox)
    end

    Box.Holder.Visible = Box.Visible
    if Box.Visible then
        Box:Resize()
    end
end

--// Pop Out
function SyncPopOutVisibility(Box: any)
    if not Box.PopOutFloat then
        return
    end

    Box.PopOutFloat.Visible = Box.BoxHolder.Visible ~= false and Box.Visible ~= false
end

local function RegisterPopOutClone(Source: Instance, Clone: Instance)
    local SourceProps = Library.Registry[Source]
    if SourceProps then
        local CloneProps = {}
        for Property, Index in SourceProps do
            if Property ~= "FontFace" then
                CloneProps[Property] = Index
            end
        end
        if next(CloneProps) then
            Library.Registry[Clone] = CloneProps
        end
    end

    local SourceChildren = Source:GetChildren()
    local CloneChildren = Clone:GetChildren()
    for Index = 1, math.min(#SourceChildren, #CloneChildren) do
        RegisterPopOutClone(SourceChildren[Index], CloneChildren[Index])
    end
end

local function DimPopOutClone(Root: GuiObject)
    for _, Descendant in Root:QueryDescendants("TextLabel, TextButton, TextBox") do
        Descendant.TextTransparency = math.max(Descendant.TextTransparency, 0.45)
    end

    for _, Descendant in Root:QueryDescendants("ImageLabel, ImageButton") do
        Descendant.ImageTransparency = math.max(Descendant.ImageTransparency, 0.45)
    end

    for _, Descendant in Root:QueryDescendants("GuiButton") do
        Descendant.Active = false
        Descendant.AutoButtonColor = false
    end
end

local function IsScreenPointOutsideMain(Point: Vector2): boolean
    local MainFrame = Library.Window and Library.Window.MainFrame
    if not MainFrame or not Library.Toggled or not MainFrame.Visible then
        return true
    end

    return not Library:MouseIsOverFrame(MainFrame, Point)
end

local function GetTopFloatAt(Point: Vector2): GuiObject?
    local Best: GuiObject? = nil
    local BestOrder = -math.huge
    local Floats = Library.Floats

    for _, Surface in Library.DraggableElements do
        if not Surface or not Surface.Parent or not Surface.Visible then
            continue
        end
        if Floats and Surface.Parent ~= Floats then
            continue
        end
        if not Library:MouseIsOverFrame(Surface, Point) then
            continue
        end

        local SiblingIndex = tonumber(select(2, pcall(function() return Surface:GetSiblingIndex() end))) or 0
        local Order = Surface.ZIndex * 100000 + SiblingIndex
        if Order >= BestOrder then
            BestOrder = Order
            Best = Surface
        end
    end

    return Best
end

local function GetPopOutBodyMaxHeight(Box: any, Reserved: number): number
    local Float = Box.PopOutFloat
    local ScreenGui = Library.ScreenGui
    if not Float or not ScreenGui then
        return math.huge
    end

    local Gap = 12 * Library.DPIScale
    local MaxBottom = ScreenGui.AbsolutePosition.Y + ScreenGui.AbsoluteSize.Y - Gap
    local Available = math.min(MaxBottom - Float.AbsolutePosition.Y, ScreenGui.AbsoluteSize.Y * 0.9)
    local ScreenMax = math.max(0, Available / Library.DPIScale - Reserved)

    local CustomMax = Box.PopOutMaxHeight
    if typeof(CustomMax) == "number" then
        return math.min(ScreenMax, math.max(0, CustomMax))
    end

    return ScreenMax
end

--// Search
local function ApplySearchToTab(Tab, Search)
    if not Tab then
        return false, 0
    end

    local HasVisible = false
    local BestScore = 0

    --// If the Tab itself matches Search (by name/description), don't filter out its contents -- pull everything in the Tab along with it \\--
    local TabMatches = TryFuzzyMatch(Tab.Name, Search) or TryFuzzyMatch(Tab.Description, Search)
    BestScore = math.max(BestScore, FuzzyMatchScore(Tab.Name, Search), FuzzyMatchScore(Tab.Description, Search))

    for _, Groupbox in Tab.Groupboxes do
        if Groupbox.Visible == false then
            continue
        end

        --// Optional: matching the Groupbox's own name/description reveals every element inside it, without needing each one to match too
        local GroupboxMatches = TabMatches or (TryFuzzyMatch(Groupbox.Name, Search) or TryFuzzyMatch(Groupbox.Description, Search))
        BestScore = math.max(BestScore, FuzzyMatchScore(Groupbox.Name, Search), FuzzyMatchScore(Groupbox.Description, Search))

        local VisibleElements = 0
        for _, ElementInfo in Groupbox.Elements do
            if ElementInfo.Type == "Divider" then
                ElementInfo.Holder.Visible = false
                continue
            elseif ElementInfo.SubButton then
                --// Check if any of the Buttons Name matches with Search
                local Visible = false
                if MatchesSearch(ElementInfo, Search, GroupboxMatches) and ElementInfo.Visible then
                    Visible = true
                    BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.Text, Search))
                else
                    ElementInfo.Base.Visible = false
                end

                if MatchesSearch(ElementInfo.SubButton, Search, GroupboxMatches) and ElementInfo.SubButton.Visible then
                    Visible = true
                    BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.SubButton.Text, Search))
                else
                    ElementInfo.SubButton.Base.Visible = false
                end

                ElementInfo.Holder.Visible = Visible
                if Visible then
                    VisibleElements += 1
                end

                continue
            end

            --// Check if Search matches Element's Name and if Element is Visible
            if ElementInfo.Text and MatchesSearch(ElementInfo, Search, GroupboxMatches) and ElementInfo.Visible then
                ElementInfo.Holder.Visible = true
                VisibleElements += 1
                BestScore = math.max(BestScore, FuzzyMatchScore(ElementInfo.Text, Search))
            else
                ElementInfo.Holder.Visible = false
            end
        end

        for _, Depbox in Groupbox.DependencyBoxes do
            if not Depbox.Visible then
                continue
            end

            local DepVisible, DepScore = CheckDepbox(Depbox, Search, GroupboxMatches)
            VisibleElements += DepVisible
            if DepScore > BestScore then
                BestScore = DepScore
            end
        end

        --// Update Groupbox Size and Visibility if found any element
        if VisibleElements > 0 then
            QueueResize(Groupbox)
            HasVisible = true
        end
        Groupbox.BoxHolder.Visible = VisibleElements > 0
        SyncPopOutVisibility(Groupbox)
    end

    for _, Tabbox in Tab.Tabboxes do
        local VisibleTabs = 0
        local VisibleElements = {}
        local SubTabScores = {}

        for _, SubTab in Tabbox.Tabs do
            VisibleElements[SubTab] = 0

            --// Optional: matching a Tabbox sub-tab's own name reveals every element inside it, without needing each one to match too
            local SubTabMatches = TabMatches or TryFuzzyMatch(SubTab.Name, Search)
            local SubScore = FuzzyMatchScore(SubTab.Name, Search)
            BestScore = math.max(BestScore, SubScore)

            for _, ElementInfo in SubTab.Elements do
                if ElementInfo.Type == "Divider" then
                    ElementInfo.Holder.Visible = false
                    continue
                elseif ElementInfo.SubButton then
                    --// Check if any of the Buttons Name matches with Search
                    local Visible = false
                    if MatchesSearch(ElementInfo, Search, SubTabMatches) and ElementInfo.Visible then
                        Visible = true
                        local ElementScore = FuzzyMatchScore(ElementInfo.Text, Search)
                        SubScore = math.max(SubScore, ElementScore)
                        BestScore = math.max(BestScore, ElementScore)
                    else
                        ElementInfo.Base.Visible = false
                    end

                    if MatchesSearch(ElementInfo.SubButton, Search, SubTabMatches) and ElementInfo.SubButton.Visible then
                        Visible = true
                        local ElementScore = FuzzyMatchScore(ElementInfo.SubButton.Text, Search)
                        SubScore = math.max(SubScore, ElementScore)
                        BestScore = math.max(BestScore, ElementScore)
                    else
                        ElementInfo.SubButton.Base.Visible = false
                    end

                    ElementInfo.Holder.Visible = Visible
                    if Visible then
                        VisibleElements[SubTab] += 1
                    end

                    continue
                end

                --// Check if Search matches Element's Name and if Element is Visible
                if ElementInfo.Text and MatchesSearch(ElementInfo, Search, SubTabMatches) and ElementInfo.Visible then
                    ElementInfo.Holder.Visible = true
                    VisibleElements[SubTab] += 1
                    local ElementScore = FuzzyMatchScore(ElementInfo.Text, Search)
                    SubScore = math.max(SubScore, ElementScore)
                    BestScore = math.max(BestScore, ElementScore)
                else
                    ElementInfo.Holder.Visible = false
                end
            end

            for _, Depbox in SubTab.DependencyBoxes do
                if not Depbox.Visible then
                    continue
                end

                local DepVisible, DepScore = CheckDepbox(Depbox, Search, SubTabMatches)
                VisibleElements[SubTab] += DepVisible
                SubScore = math.max(SubScore, DepScore)
                BestScore = math.max(BestScore, DepScore)
            end

            SubTabScores[SubTab] = SubScore
        end

        local BestSubTab = nil
        local BestSubScore = -1

        for SubTab, Visible in VisibleElements do
            SubTab.ButtonHolder.Visible = Visible > 0
            if Visible > 0 then
                VisibleTabs += 1
                HasVisible = true

                local SubScore = SubTabScores[SubTab] or 0
                if SubScore > BestSubScore then
                    BestSubScore = SubScore
                    BestSubTab = SubTab
                end
            end
        end

        local ActiveSubTab = Tabbox.ActiveTab
        local ActiveSubVisible = ActiveSubTab and (VisibleElements[ActiveSubTab] or 0) > 0
        local ActiveSubScore = ActiveSubTab and (SubTabScores[ActiveSubTab] or -1) or -1

        if ActiveSubVisible and ActiveSubScore >= BestSubScore then
            ActiveSubTab:Resize()
        elseif BestSubTab then
            BestSubTab:Show()
        end

        --// Update Tabbox Visibility if any visible
        Tabbox.BoxHolder.Visible = VisibleTabs > 0
        SyncPopOutVisibility(Tabbox)
    end

    return HasVisible, BestScore
end

local function ResetTab(Tab)
    if not Tab then
        return
    end

    for _, Groupbox in Tab.Groupboxes do
        for _, ElementInfo in Groupbox.Elements do
            ElementInfo.Holder.Visible = ElementInfo.Visible ~= false

            if ElementInfo.SubButton then
                ElementInfo.Base.Visible = ElementInfo.Visible
                ElementInfo.SubButton.Base.Visible = ElementInfo.SubButton.Visible
            end
        end

        for _, Depbox in Groupbox.DependencyBoxes do
            RestoreDepbox(Depbox)
        end

        QueueResize(Groupbox)
        Groupbox.BoxHolder.Visible = Groupbox.Visible ~= false
        SyncPopOutVisibility(Groupbox)
    end

    for _, Tabbox in Tab.Tabboxes do
        for _, SubTab in Tabbox.Tabs do
            for _, ElementInfo in SubTab.Elements do
                ElementInfo.Holder.Visible = ElementInfo.Visible ~= false

                if ElementInfo.SubButton then
                    ElementInfo.Base.Visible = ElementInfo.Visible
                    ElementInfo.SubButton.Base.Visible = ElementInfo.SubButton.Visible
                end
            end

            for _, Depbox in SubTab.DependencyBoxes do
                RestoreDepbox(Depbox)
            end

            SubTab.ButtonHolder.Visible = true
        end

        if Tabbox.ActiveTab then
            Tabbox.ActiveTab:Resize()
        end
        Tabbox.BoxHolder.Visible = true
        SyncPopOutVisibility(Tabbox)
    end
end

function Library:UpdateSearch(SearchText)
    Library.SearchText = SearchText

    local TabsToSearch = {}
    for _, Tab in Library.Tabs do
        if typeof(Tab) == "table" and not Tab.IsKeyTab and not Tab.IsCustomTab and not Tab.HasSubTabs then
            table.insert(TabsToSearch, Tab)
        end
    end

    for _, Tab in TabsToSearch do
        ResetTab(Tab)
    end

    local Search = NormalizeSearch(LowerText(SearchText))
    if Trim(Search) == "" then
        Library.Searching = false
        Library.LastSearchTab = nil
        return
    end
    if not Library.GlobalSearch and Library.ActiveTab and Library.ActiveTab.IsKeyTab then
        Library.Searching = false
        Library.LastSearchTab = nil
        return
    end

    Library.Searching = true

    local BestTab = nil
    local BestScore = -1
    local ActiveScore = -1
    local ActiveHasVisible = false
    local CurrentTab = Library.ActiveTab and (Library.ActiveTab.ActiveSubTab or Library.ActiveTab)

    for _, Tab in TabsToSearch do
        local HasVisible, Score = ApplySearchToTab(Tab, Search)
        if not HasVisible then
            continue
        end

        if Tab == CurrentTab then
            ActiveHasVisible = true
            ActiveScore = Score
        end
        if Score > BestScore then
            BestScore = Score
            BestTab = Tab
        end
    end

    if not Library.GlobalSearch then
        for _, Tab in TabsToSearch do
            if Tab ~= BestTab then
                ResetTab(Tab)
            end
        end
    end

    local StayOnActive = ActiveHasVisible and ActiveScore >= BestScore
    if StayOnActive and Library.ActiveTab then
        Library.ActiveTab:RefreshSides()
    elseif BestTab then
        local SearchMarker = SearchText
        task.defer(function()
            if Library.SearchText ~= SearchMarker then
                return
            end

            local Current = Library.ActiveTab and (Library.ActiveTab.ActiveSubTab or Library.ActiveTab)
            if Current ~= BestTab then
                BestTab:Show()
            elseif Library.ActiveTab then
                Library.ActiveTab:RefreshSides()
            end
        end)
    end

    Library.LastSearchTab = nil
end

function Library:AddToRegistry(Instance, Properties)
    Library.Registry[Instance] = Properties
end

function Library:RemoveFromRegistry(Instance)
    Library.Registry[Instance] = nil
end

function Library:UpdateColorsUsingRegistry()
    for Instance, Properties in Library.Registry do
        for Property, Index in Properties do
            local SchemeValue = GetSchemeValue(Index)

            if SchemeValue or typeof(Index) == "function" then
                Instance[Property] = SchemeValue or Index()
            end
        end
    end
end

function Library:SetDPIScale(DPIScale: number)
    Library.DPIScale = DPIScale / 100
    Library.MinSize = Library.OriginalMinSize * Library.DPIScale

    for _, UIScale in Library.Scales do
        UIScale.Scale = Library.DPIScale - (tonumber(Library.ScalesOffset[UIScale]) or 0)
    end

    for _, Option in Options do
        if Option.Type == "Dropdown" then
            Option:RecalculateListSize()
            Option:RefreshPool()
        end
    end

    for _, Notification in Library.Notifications do
        Notification:Resize()
    end
end

function Library:GiveSignal(Connection: RBXScriptConnection | RBXScriptSignal)
    local ConnectionType = typeof(Connection)
    if Connection and (ConnectionType == "RBXScriptConnection" or ConnectionType == "RBXScriptSignal") then
        table.insert(Library.Signals, Connection)
    end

    return Connection
end

function IsValidCustomIcon(Icon: string)
    return typeof(Icon) == "string" and (Icon:match("^rbxasset://textures/") or Icon:match("roblox%.com/asset/%?id=") or Icon:match("rbxthumb://type="))
end

local function IsCustomAssetIcon(Icon: string, IncludeAssetId: boolean)
    return typeof(Icon) == "string" and (Icon:match("^content://") or (Icon:match("^rbxasset://%x+/") or Icon:match("^rbxasset://[^/]+/")) or (IncludeAssetId == true and Icon:match("^rbxassetid://")))
end

type Icon = {
    Url: string,
    Id: number,
    IconName: string,
    ImageRectOffset: Vector2,
    ImageRectSize: Vector2,
    FontFace: Font?,
    Text: string?,
    Custom: boolean?,
}

type IconModule = {
    Icons: { string },
    GetAsset: (Name: string) -> Icon?,
}

local FetchIcons = false
local Icons: IconModule | nil = nil

function Library:GetIcon(IconName: string): Icon?
    if not FetchIcons or not Icons then
        return nil
    end

    local Success, Icon = pcall(Icons.GetAsset, IconName)
    return if Success then Icon else nil
end

function Library:GetCustomIcon(IconName: string): any
    if not IconName then
        return nil
    end

    if tonumber(IconName) then
        IconName = string.format("rbxassetid://%s", tostring(IconName))
    end

    if IsCustomAssetIcon(IconName, true) then
        return {
            Url = IconName,
            ImageRectOffset = Vector2.zero,
            ImageRectSize = Vector2.zero,
        }
    elseif IsValidCustomIcon(IconName) then
        return {
            Url = IconName,
            ImageRectOffset = Vector2.zero,
            ImageRectSize = Vector2.zero,
            Custom = true,
        }
    end

    local LucideIcon = Library:GetIcon(IconName)
    if LucideIcon then
        return LucideIcon
    end

    return nil
end

function Library:Validate(Table: { [string]: any }, Template: { [string]: any }): { [string]: any }
    if typeof(Table) ~= "table" then
        return Template
    end

    for k, v in Template do
        if typeof(k) == "number" then
            continue
        end

        if typeof(v) == "table" then
            Table[k] = Library:Validate(Table[k], v)
        elseif Table[k] == nil then
            Table[k] = v
        end
    end

    return Table
end

--// Creator Functions \\--
local function FillInstance(Table: { [string]: any }, Instance: GuiObject)
    local ThemeProperties = Library.Registry[Instance] or {}

    for key, value in Table do
        if key == "Parent" then
            continue
        end

        if key ~= "Text" then
            local SchemeValue = GetSchemeValue(value)

            if SchemeValue or typeof(value) == "function" then
                ThemeProperties[key] = value
                value = SchemeValue or value()
            else
                ThemeProperties[key] = nil
            end
        end

        Instance[key] = value
    end

    if next(ThemeProperties) ~= nil then
        Library.Registry[Instance] = ThemeProperties
    end

    if Table.Parent ~= nil then
        Instance.Parent = Table.Parent
    end
end

local function New(ClassName: string, Properties: { [string]: any }): any
    local Instance = Instance.new(ClassName)

    if Templates[ClassName] then
        FillInstance(Templates[ClassName], Instance)
    end

    if Properties["Parent"] and not Properties["ZIndex"] then
        pcall(function()
            Instance.ZIndex = Properties.Parent.ZIndex
        end)
    end

    FillInstance(Properties, Instance)
    return Instance
end

--// Icon Instances \\--
local IconTextProperties = { ImageColor3 = "TextColor3", ImageTransparency = "TextTransparency" }
local IconSharedProperties = { "Name", "AnchorPoint", "Position", "Size", "SizeConstraint", "LayoutOrder", "ZIndex", "Visible", "Rotation", "ImageColor3", "ImageTransparency" }

local function IconProperties(ClassName: string, Properties: { [string]: any }): { [string]: any }
    if ClassName ~= "TextLabel" and ClassName ~= "TextButton" then
        return Properties
    end

    local Mapped: { [string]: any } = {}
    for Property, Value in Properties do
        Mapped[IconTextProperties[Property] or Property] = Value
    end

    return Mapped
end

local function IsFontIcon(Icon: Icon?): boolean
    return Icon ~= nil and Icon.FontFace ~= nil
end

local function ImageContent(Icon: Icon?): { [string]: any }
    return {
        Image = Icon and Icon.Url or "",
        ImageRectOffset = Icon and Icon.ImageRectOffset or Vector2.zero,
        ImageRectSize = Icon and Icon.ImageRectSize or Vector2.zero,
    }
end

local function SetIconProperties(Target: GuiObject, Properties: { [string]: any })
    FillInstance(IconProperties(Target.ClassName, Properties), Target)
end

local function TweenIcon(Target: GuiObject, Properties: { [string]: any }): Tween
    local Tween = TweenService:Create(Target, Library.TweenInfo, IconProperties(Target.ClassName, Properties))
    Tween:Play()

    return Tween
end

function Library:CreateIcon(Icon: Icon?, Properties: { [string]: any }?, IsButton: boolean?): GuiObject
    local IsFont = IsFontIcon(Icon)
    local ClassName = (if IsFont then "Text" else "Image") .. (if IsButton then "Button" else "Label")

    local Merged: { [string]: any } = {
        BackgroundTransparency = 1,
        ImageColor3 = Color3.new(1, 1, 1),
    }

    if not IsFont then
        Merged.ScaleType = Enum.ScaleType.Fit
    end

    if Properties then
        for Property, Value in Properties do
            Merged[Property] = Value
        end
    end

    return Library:ApplyIcon(New(ClassName, IconProperties(ClassName, Merged)), Icon)
end

function Library:ApplyIcon(Target: GuiObject, Icon: Icon?): GuiObject
    local IsFont = IsFontIcon(Icon)
    local IsText = Target:IsA("TextLabel") or Target:IsA("TextButton")

    if IsFont ~= IsText then
        local Theme = Library.Registry[Target] or {}
        local Properties: { [string]: any } = { Parent = Target.Parent }

        for _, Property in IconSharedProperties do
            local Source = if IsText then IconTextProperties[Property] or Property else Property
            Properties[Property] = if Theme[Source] ~= nil then Theme[Source] else (Target :: any)[Source]
        end

        local Replacement = Library:CreateIcon(Icon, Properties, Target:IsA("GuiButton"))
        Library:RemoveFromRegistry(Target)
        Target:Destroy()

        return Replacement
    end

    if IsFont and Icon then
        FillInstance({
            FontFace = Icon.FontFace,
            RichText = false,
            Text = Icon.Text,
            TextScaled = true,
        }, Target)

        if not Target:FindFirstChild("IconPadding") then
            New("UIPadding", {
                Name = "IconPadding",
                PaddingLeft = UDim.new(-0.5, -0.5),
                PaddingRight = UDim.new(-0.5, 0),
                Parent = Target,
            })
        end
    else
        FillInstance(ImageContent(Icon), Target)
    end

    return Target
end

--// DEPRECATED
function Library:ApplyLucideIcon(ImageGui: ImageLabel | ImageButton, Icon: Icon, Rotation: number?)
    warn("Obsidian:ApplyLucideIcon is deprecated, please use Obsidian:CreateIcon or Obsidian:ApplyIcon instead.")

    ImageGui.Rotation = Rotation or ImageGui.Rotation
    FillInstance(ImageContent(Icon), ImageGui)
end

--// Main Instances \\-
local function SafeParentUI(Instance: Instance, Parent: Instance | () -> Instance)
    local success, _error = pcall(function()
        if not Parent then
            Parent = CoreGui
        end

        local DestinationParent
        if typeof(Parent) == "function" then
            DestinationParent = Parent()
        else
            DestinationParent = Parent
        end

        Instance.Parent = DestinationParent
    end)

    if not (success and Instance.Parent) then
        Instance.Parent = Library.LocalPlayer:WaitForChild("PlayerGui", math.huge)
    end
end

local function ParentUI(UI: Instance, SkipHiddenUI: boolean?)
    if SkipHiddenUI then
        SafeParentUI(UI, CoreGui)
        return
    end

    pcall(protectgui, UI)
    SafeParentUI(UI, gethui)
end

local function SetAlwaysOnTop(Gui: ScreenGui, Enabled: boolean)
    if not Gui then
        return
    end

    pcall(function()
        if sethiddenproperty then
            sethiddenproperty(Gui, "OnTopOfCoreBlur", Enabled)
        elseif setscriptable then
            setscriptable(Gui, "OnTopOfCoreBlur", true)
            Gui.OnTopOfCoreBlur = Enabled
            setscriptable(Gui, "OnTopOfCoreBlur", false)
        end
    end)
end

local ScreenGui = New("ScreenGui", {
    Name = "Obsidian",
    DisplayOrder = 998,
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
ParentUI(ScreenGui)
Library.ScreenGui = ScreenGui

ScreenGui.DescendantRemoving:Connect(function(Instance)
    task.defer(function()
        if Instance.Parent and Instance:IsDescendantOf(ScreenGui) then
            return
        end

        Library:RemoveFromRegistry(Instance)
    end)
end)

local ModalElement = New("TextButton", {
    BackgroundTransparency = 1,
    Modal = false,
    Size = UDim2.fromScale(0, 0),
    AnchorPoint = Vector2.zero,
    Text = "",
    ZIndex = -999,
    Parent = ScreenGui,
})

--// Floats and Overlays
local Floats = New("Frame", {
    BackgroundTransparency = 1,
    Size = UDim2.fromScale(1, 1),
    ZIndex = 10,
    Active = false,
    Parent = ScreenGui,
})

local Overlay = New("Frame", {
    BackgroundTransparency = 1,
    Size = UDim2.fromScale(1, 1),
    ZIndex = 20,
    Active = false,
    Parent = ScreenGui,
})

Library.Floats = Floats
Library.Overlay = Overlay

--// Cursor
local Cursor
local CursorCross
local InnerCross = {}
local CursorCustomImage
do
    Cursor = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(1, 1),
        Visible = false,
        ZIndex = 11000,
        Parent = ScreenGui,
    })

    CursorCross = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(11, 11),
        Parent = Cursor,
    })

    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = "DarkColor",
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(1, 0, 0, 3),
        ZIndex = 1,
        Parent = CursorCross,
    })
    table.insert(InnerCross, New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = "WhiteColor",
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(1, -2, 0, 1),
        ZIndex = 2,
        Parent = CursorCross,
    }))

    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = "DarkColor",
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0, 3, 1, 0),
        ZIndex = 1,
        Parent = CursorCross,
    })
    table.insert(InnerCross, New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = "WhiteColor",
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0, 1, 1, -2),
        ZIndex = 2,
        Parent = CursorCross,
    }))

    CursorCustomImage = Library:CreateIcon(nil, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(20, 20),
        ZIndex = 3,
        Visible = false,
        Parent = Cursor,
    })
end

local function RestoreMouseIcon()
    pcall(function()
        RunService:UnbindFromRenderStep(Library.ShowCursorBinding)
        RunService.RenderStepped:Wait()
    end)

    UserInputService.MouseIconEnabled = Library.OriginalMouseIconEnabled
    if Cursor then Cursor.Visible = false end
end

--// Notification \\--
local NotificationArea
local NotifyOrder = {}
do
    NotificationArea = New("Frame", {
        AnchorPoint = Vector2.new(1, 0),
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -6, 0, 6),
        Size = UDim2.new(0, 300, 1, -6),
        ZIndex = 200,
        Parent = ScreenGui,
    })
    table.insert(
        Library.Scales,
        New("UIScale", {
            Parent = NotificationArea,
        })
    )
end

--// Icons \\--
local CheckIcon, ArrowIcon, ResizeIcon, KeyIcon, MoveIcon, PopOutIcon, CloseIcon, SettingsIcon
function Library:SetIconModule(module: IconModule)
    FetchIcons = true
    Icons = module

    CheckIcon = Library:GetIcon("check")
    ArrowIcon = Library:GetIcon("chevron-up")
    ResizeIcon = Library:GetIcon("move-diagonal-2")
    KeyIcon = Library:GetIcon("key")
    MoveIcon = Library:GetIcon("move")
    PopOutIcon = Library:GetIcon("square-arrow-down-left")
    CloseIcon = Library:GetIcon("x")
    SettingsIcon = Library:GetIcon("settings")
end

Library:SetIconModule((function()
local Lucide = {}

--// Helpers \\--
local function Check(...)
	for index = 1, select("#", ...) do
		if typeof((select(index, ...))) ~= "function" then return false end
	end
	return true
end

local function SafeMerge(original: { any }, additional: { any })
	for key, value in additional do
		if original[key] then
			continue
		end

		original[key] = value
	end

	return original
end

local AssetManager = {}
do
	local BASE_PATH = "lucide-icons"

	AssetManager.Supported = Check(isfile, isfolder, makefolder, readfile, writefile, getcustomasset)
	AssetManager.CanDelete = AssetManager.Supported and Check(listfiles, delfolder)

	function AssetManager.Path(relative: string?): string
		return if relative then `{BASE_PATH}/{relative}` else BASE_PATH
	end

	function AssetManager.EnsureFolder(relative: string?)
		local current = ""
		for _, part in string.split(AssetManager.Path(relative), "/") do
			current = if current == "" then part else `{current}/{part}`
			if not isfolder(current) then
				makefolder(current)
			end
		end
	end

	function AssetManager.IsFile(relative: string): boolean
		local success, result = pcall(isfile, AssetManager.Path(relative))
		return success and result == true
	end

	function AssetManager.IsFolder(relative: string): boolean
		local success, result = pcall(isfolder, AssetManager.Path(relative))
		return success and result == true
	end

	function AssetManager.Read(relative: string): string?
		return if AssetManager.IsFile(relative) then readfile(AssetManager.Path(relative)) else nil
	end

	function AssetManager.Write(relative: string, data: string)
		writefile(AssetManager.Path(relative), data)
	end

	function AssetManager.Download(relative: string, url: string, validate: ((string) -> boolean)?)
		if AssetManager.IsFile(relative) then return end

		local data = game:HttpGet(url)
		assert(not validate or validate(data), `Invalid download for {relative}`)
		AssetManager.Write(relative, data)
	end

	function AssetManager.ListNames(): { string }
		local names = {}
		for _, entry in listfiles(BASE_PATH) do
			local name = entry:gsub("\\", "/"):gsub("/$", ""):match("([^/]+)$")
			if name then
				table.insert(names, name)
			end
		end
		return names
	end

	function AssetManager.DeleteFolder(relative: string)
		if AssetManager.CanDelete and AssetManager.IsFolder(relative) then
			pcall(delfolder, AssetManager.Path(relative))
		end
	end

	function AssetManager.GetAsset(relative: string): string
		return getcustomasset(AssetManager.Path(relative))
	end
end

local CACHE_FOLDER_PATTERNS = {
	"^" .. string.rep("%x", 64) .. "$",

	-- Layouts from older builds
	"^font%-" .. string.rep("%x", 64) .. "$",
	"^sprites%-%d%d%d%d%-%d%d%-%d%dT%d+Z?$",
}

local function IsCacheFolder(name: string): boolean
	for _, pattern in CACHE_FOLDER_PATTERNS do
		if name:match(pattern) then return true end
	end
	return false
end

local function PruneCache(currentFolder: string)
	if not AssetManager.CanDelete then return end

	local markerFile = "cache.txt"
	local current = AssetManager.Path(currentFolder)
	local lines = string.split(AssetManager.Read(markerFile) or "", "\n")
	local previous = if lines[1] == current then lines[2] else lines[1]

	for _, name in AssetManager.ListNames() do
		local path = AssetManager.Path(name)
		if
			IsCacheFolder(name) and
			path ~= current and
			path ~= previous and
			not AssetManager.IsFile(path)
		then
			AssetManager.DeleteFolder(name)
		end
	end

	AssetManager.Write(markerFile, current .. "\n" .. (previous or ""))
end

--// Constants \\--
local ASSET_BASE_URL = "https://raw.githubusercontent.com/notpoiu/lucide-roblox-direct/d64d9e669ba2b9aad9491dbbf6a8443b3ffd173d/"
local ASSET_FOLDER = "0d0438b2b95b5b535f5727460999f674aeab313d8a5114052ed96deb2f8b7acd"

--// Sprites \\--
local USE_CUSTOM_SPRITES = false
if AssetManager.Supported then
	USE_CUSTOM_SPRITES = pcall(function()
		AssetManager.EnsureFolder(ASSET_FOLDER)
		for spritesheet = 1, 2 do
			AssetManager.Download(`{ASSET_FOLDER}/{spritesheet}.png`, `{ASSET_BASE_URL}spritesheets/{spritesheet}.png`, function(data)
				return data:sub(1, 8) == "\137PNG\r\n\26\n" -- PNG header
			end)
		end
		AssetManager.GetAsset(`{ASSET_FOLDER}/1.png`)
	end)
	if USE_CUSTOM_SPRITES then
		-- v6: leave other runtime caches intact
	end
end

local icons = {{"align-vertical-distribute-center","chevron-down","list-restart","table-cells-split","gavel","dna-off","refresh-ccw-dot","venus","bean","circle-question-mark","folder-code","bolt","heater","feather","align-horizontal-distribute-center","grip-vertical","pill-bottle","person-standing","badge-swiss-franc","between-horizontal-end","file-braces-corner","rotate-cw","house-plus","bus-front","shield-ellipsis","between-vertical-end","globe-lock","tags","concierge-bell","bookmark-minus","plant-pot","file-down","picture-in-picture","messages-square","scissors","file-check-corner","phone-call","anchor","hand-helping","text-wrap","birdhouse","wifi-off","cloud-alert","message-square","cloud-download","folder-plus","cctv-off","notebook-dot","mirror-round","user-round","pointer","between-horizontal-start","chevrons-up-down","brush","message-circle-more","parentheses","book-up-2","flame","chevrons-up","square-dashed","square-mouse-pointer","superscript","signal","wifi-cog","hexagon","navigation-2-off","eye-off","arrows-up-from-line","file-code-corner","square-centerline-dashed-horizontal","panels-right-bottom","scaling","hash","arrow-left-from-line","ship","ticket-percent","calendar-clock","x","non-binary","voicemail","presentation","tree-palm","badge","captions-off","align-vertical-justify-center","download","mouse-right","text-align-justify-start","lens-convex","shrimp-off","focus","diamond-percent","arrow-big-up","volume-x","mouse-pointer-click","face-slightly-smiling-plus","hard-drive","grid-2x2-x","package-minus","cloud","pipette","corner-left-down","badge-cent","cloud-lightning","user-round-pen","arrow-left-to-line","book-open-text","monitor-cloud","parking-meter","cat","heart-handshake","dam","trees","ham","circle-pause","chess-king","bean-off","clef-alto","separator-horizontal","ambulance","globe-code","citrus","phone-missed","calendar-off","chart-column","battery-medium","square-minus","star-check","decimals-arrow-left","folder-output","menu","bangladeshi-taka","image-down","terminal","building-complex-plus","circle-dot-dashed","medal","cake-slice","git-graph","armchair","tickets","qr-code","copy","goal","book-bookmark","trending-down","creative-commons","layers-arrow-down","ev-charger","user-star","road","nfc","align-center-horizontal","text-align-justify-end","car","notebook-tabs","ear","videotape","sun-moon","chart-scatter","podium","toolbox","calendar","calendar-cog","gallery-horizontal","clipboard-x","list-sort-ascending","book-open","circle-pile","rectangle-ellipsis","badge-plus","badge-info","file-headphone","bow-arrow","clipboard-pen-line","user-round-key","folder-search","utensils-crossed","arrow-up","arrow-up-from-dot","align-vertical-justify-start","layers-minus","pause","shrub","flag","biceps-flexed","align-horizontal-distribute-end","donut","calendar-plus-2","move-vertical","file-pen-line","badge-russian-ruble","radius","pilcrow","corner-left-up","georgian-lari","cable","book-user","square-arrow-down","circle-plus","view","cctv","circle-arrow-left","square-off","octagon-alert","panel-bottom-dashed","book-a","align-end-vertical","thumbs-up","globe","rabbit","layers-plus","door-stairwell","banknote-arrow-down","message-square-off","dice-4","message-circle-x","folder-x","message-circle-warning","map","move","zoom-out","zoom-in","arrow-up-left","award","zodiac-virgo","layout-panel-top","file-check","list-music","arrow-down-wide-narrow","unfold-horizontal","lens-concave","zodiac-pisces","stone","motorbike","music-4","wind-arrow-up","shield-x","file-volume","disc-3","file-signal","columns-4","archive-x","zodiac-libra","square-dashed-kanban","mouse-pointer-2","clock-arrow-up","clock-fading","pencil-sparkles","zodiac-leo","vegan","star-plus","zodiac-gemini","clef-bass","message-circle-plus","popsicle","credit-card-plus","square-chevron-left","fast-forward","user-pen","chess-knight","wifi-pen","files","send-to-back","alarm-clock","zodiac-aries","zodiac-aquarius","receipt","wifi","shopping-basket","send","x-line-top","solar-panel","shelving-unit","worm","workflow","wine-off","germ-off","brush-cleaning","skip-back","wine","book-audio","wind-arrow-down","file-scan","cupcake","midi-port","message-square-dashed","tic-tac-toe","euro","chevrons-left","wifi-sync","umbrella","skip-forward","clipboard-copy","map-pin-off","arrow-up-from-line","circle-chevron-up","magnet","wifi-high","circle-small","align-vertical-space-between","lamp-desk","circle-arrow-up","zap","beaker","sun-dim","whistle","wheat-off","paintbrush","wheat","broccoli","weight-tilde","weight","chevron-up","send-horizontal","flask-conical-off","pen-tool","database-check","webcam-off","form","pencil-ruler","dna","arrow-big-down-dash","chart-area","bug-off","webcam","waypoints","card-sim","waves-vertical","waves-ladder","map-pin-search","waves-horizontal","eye-dashed","save","ellipse","spell-check","waves-arrow-down","watch","popcorn","blocks","washing-machine","layer-arrow-up","microchip","heart","badge-minus","cloud-sun","circle","shield-alert","wand-sparkles","utensils","map-minus","wallpaper","wallet-minimal","separator-vertical","wallet-cards","wallet","scan-square","ampersands","vote","user-search","volume-off","fence","rows-3","square-user-round","volume-1","volume","sunrise","strikethrough","calendar-days","folder-bookmark","volleyball","banknote-arrow-up","layout-arrow-right","clock-arrow-right","dollar-sign","message-square-quote","virus","tag","video","list-minus","cloud-hail","package-plus","eye-closed","app-window-mac","vibrate","ellipsis","copy-check","venus-and-mars","satellite","bookmark-plus","pentagon","folder-key","coffee","circle-power","logs","hourglass","tickets-plane","folder-git","vector-polygon","bomb","layers-2","battery-full","vault","line-dot-bottom-vertical","chart-gantt","folder-tree","command","badge-dollar-sign","align-start-vertical","briefcase-conveyor-belt","message-circle-question-mark","badge-x","bluetooth-off","van","square-square","cannabis","equal-approximately-not","book","grip-horizontal","circle-minus","audio-waveform","moon-star","arrow-down-narrow-wide","maximize-2","database-backup","wand","receipt-turkish-lira","users-round","calendar-minus-2","copy-minus","users","folder-input","book-image","user-x","mouse-left","tag-plus","shirt","percent","server-off","move-up","user-round-x","user-round-search","plug-2","crosshair","chess-rook","brackets","calendar-heart","list-ordered","image-plus","star-x","mic-off","user-round-group","arrow-big-left","square-split-horizontal","user-round-cog","user-round-check","clover","sun-snow","sofa","user-round-arrow-left","computer","funnel-x","user-minus","clock-2","calendar-fold","fish-off","baby","database-x","fold-vertical","user-lock","hop","face-angry","user-key","cigarette","calendar-chevrons-right","user-group","user-cog","diamond-plus","server-cog","file-chart-column","triangle-dashed","git-pull-request-closed","badge-check","user","usb-c-port","layers-arrow-up","plug-zap","heading-4","chess-queen","graduation-cap","grid-3x2","zodiac-sagittarius","square-dashed-x-corner","square-dashed-bottom-code","clock-7","ethernet-port","scan-text","upload","shower-head","equal-not","unplug","move-down","clock-arrow-down","ticket-slash","ruler","locate","unlink","circle-user-round","university","ungroup","list-filter","map-pin-check","egg-off","unfold-vertical","cog","dog","ice-cream-bowl","swords","spotlight","panel-right-dashed","undo-2","paper-bag","truck-electric","undo","check-line","underline","bubbles","bot","chart-bar-increasing","umbrella-off","playing-card","air-vent","type-outline","dot","flask-round","mouth","armenian-dram","clipboard-paste","chevron-last","book-heart","paperclip","circle-parking","globe-check","cloud-check","panel-left","circle-chevron-right","case-lower","fan","squares-unite","arrow-down-up","git-fork","forward","brain-circuit","between-vertical-start","database","panel-right","fingerprint-pattern","turntable","turkish-lira","log-out","git-branch-plus","clipboard-minus","file-text","tube-lotion","truck","trophy","table-rows-split","milk-off","tv-minimal","cloud-upload","banknote","triangles-centerline-dashed-horizontal","message-circle-dashed-check","drumstick","folder-closed","calendar-search","triangle-alert","line-dot-top-vertical","bell-ring","circle-chevron-left","triangle","arrow-down","arrow-up-down","folder-dot","tree-deciduous","trending-up","whole-word","monitor","disc-2","trending-up-down","square-asterisk","user-shield","transgender","tv-minimal-play","circle-stop","align-vertical-space-around","chess-bishop","train-front-tunnel","train-front","arrow-big-down","circle-parking-off","calendar-x-2","user-plus","move-diagonal-2","bandage","gallery-horizontal-end","panel-top-dashed","traffic-cone","tractor","tram-front","tower-control","plug","touchpad-off","audio-lines","touchpad","torus","tornado","toothbrush-sparkles","rocket","toothbrush","ear-off","tool-case","save-check","toilet","squares-exclude","printer","megaphone-off","toggle-left","arrow-big-right","section","file-clock","timer-reset","toy-brick","square-chevron-down","dice-1","drill","app-window","robot-vacuum","hand-metal","timer","spell-check-2","timeline","ticket-x","list-plus","sport-shoe","rotate-ccw-key","ticket-minus","chart-pie","replace","message-circle-off","copy-slash","wind","move-down-left","layout-panel-left","thermometer-sun","circle-percent","thermometer-snowflake","circle-arrow-out-down-right","square-x","italic","chart-column-increasing","thermometer","step-forward","theater","a-arrow-down","broom-sparkles","sticker","lock-keyhole-open","text-quote","newspaper","text-cursor-input","text-cursor","heart-pulse","import","badge-turkish-lira","square-terminal","file-music","text-align-justify-center","beef","faucet","file-user","text-align-justify","square-radical","text-align-end","image-upscale","book-type","text-align-center","signpost-big","test-tubes","cloudy","test-tube-diagonal","rugby-ball","brick-wall-fire","navigation-off","arrow-left","car-taxi-front","square-scissors","mouth-off","chevrons-right-left","tent","telescope","house-wifi","tangent","saudi-riyal","leaf","square-dimensions","face-slightly-smiling","align-end-horizontal","layer-arrow-down","equal","megaphone","calendar-x","tally-3","table-of-contents","egg","tally-1","rotate-cw-clock","ship-cargo","circle-pound-sterling","video-off","japanese-yen","tablets","tablet-smartphone","refresh-cw-off","library","file-terminal","circle-chevron-down","accessibility","table-properties","square-library","amphora","hourglass-cog","tally-2","table-columns-split","table-cells-merge","building-complex","table-2","sheet","circle-check-big","table","syringe","map-pinned","corner-down-left","circuit-board","power-off","switch-camera","swiss-franc","shield-lock","folder-open-dot","book-dashed","sunset","sun-medium","bluetooth","tree-pine","receipt-indian-rupee","rotate-ccw-clock","mic-audio-lines","subscript","stretch-vertical","stretch-horizontal","can-soda","flask-conical","hotel","funnel","square-star","folder-sync","monitor-pc","zodiac-ophiuchus","headset","sticky-note-x","arrow-up-narrow-wide","fishing-hook","chart-no-axes-column-increasing","equal-approximately","gap-horizontal","frame","calendar-arrow-down","clock-12","star-minus","sticky-note-check","sticky-note","images","lollipop","book-text","stethoscope","lamp-floor","file-plus-corner","image","step-back","badge-euro","bike","angle","star-off","refrigerator","star","stamp","squirrel","file-video-camera","option","banknote-check","scroll-text","server-plus","squircle","search-alert","repeat","toggle-right","square-user","ferris-wheel","camera-off","square-text","case-sensitive","square-stack","square-split-vertical","soap-dispenser-droplet","group","square-slash","battery","rewind","tent-tree","square-round-corner","rectangle-horizontal","iv-bag","square-plus","square-play","bitcoin","square-pilcrow","battery-plus","database-search","square-pi","file-diff","square-percent","message-square-lock","square-pause","spline-pointer","ligature","axis-3d","square-parking","piano","binoculars","square-m","square-kanban","square-function","rose","land-plot","mail-minus","square-equal","square-dot","square-divide","nut-off","clipboard-pen","bottle-wine","alarm-clock-off","shield-question-mark","list","monitor-pause","square-arrow-right","dome","badge-pound-sterling","bookmark-check","sliders-horizontal","wrench-off","square-dashed-bottom","a-arrow-up","clock-check","square-code","square-chevron-up","vibrate-off","face-grinning","zodiac-cancer","ratio","file-code","sliders-vertical","carton-off","credit-card-reader","square-chart-gantt","cassette-tape","battery-low","square-centerline-dashed-vertical","square-bottom-dashed-scissors","signpost","square-bookmark","calendar-arrow-up","landmark","fish-symbol","trash-off","loader","bold","dice-2","file-type","clipboard-clock","beer","lectern","square-arrow-up-right","router","phone-incoming","binary","move-diagonal","square-arrow-right-exit","door-closed","square-arrow-right-enter","layout-template","square-arrow-out-up-right","square-arrow-out-up-left","monitor-off","bookmark-off","hand-heart","square-arrow-out-down-left","scan-qr-code","message-square-check","search-x","square-arrow-down-right","gamepad-directional","brain","monitor-up","square","sprout","key","clock-11","spray-can","ticket-plus","arrow-up-0-1","bell-electric","shield-keyhole","heading","book-open-check","panel-top-close","lasso-select","screen-share-off","caravan","speech","speaker","bus","sparkles","audio-lines-x","chart-no-axes-gantt","file-spreadsheet","sparkle","clipboard-list","spade","contact-round","file-play","keyboard-off","soup","file-badge","battery-warning","mail-question-mark","arrow-down-from-line","briefcase","biohazard","rectangle-circle","braces","scale-3d","panel-top-bottom-dashed","mail-x","square-dashed-mouse-pointer","square-sparkles","lock-open","snowflake","pizza","list-indent-decrease","arrow-up-wide-narrow","snail","clock-5","smartphone-nfc","rotate-ccw","align-horizontal-justify-center","chevrons-down","antenna","memory-stick","scan-eye","smartphone","square-check","heart-plus","door-closed-cog","map-pin-minus-inside","git-merge","gallery-vertical-end","square-dashed-plus","hand-coins","zodiac-capricorn","wifi-low","skull","clock","file-pen","git-compare-arrows","cloud-sun-rain","align-horizontal-justify-start","siren","signature","signal-zero","calendar-plus","signal-medium","arrow-down-z-a","bath","signal-low","unlink-2","sigma","shopping-cart-minus","folder-check","shuffle","book-key","ribbon","microwave","shrink","gallery-vertical","shrimp","hard-drive-download","square-dashed-text","map-pin-pen","move-up-left","shopping-cart-plus","folder-heart","orbit","shopping-bag","ship-wheel","arrow-up-a-z","shield-user","square-dashed-top-solid","shield-plus","shield-off","git-pull-request-create","swatch-book","receipt-cent","spool","folder-archive","folder-symlink","can","ban","message-square-x","paint-roller","shield-half","archive","shield-cog-corner","shield-cog","shield-check","circle-slash-2","shield-ban","cake","cloud-rain","chart-bar","shield","wrench","shell","gamepad","share","flag-triangle-right","shapes","settings-2","bell","settings","server-crash","music-3","chart-bar-big","user-check","proportions","server","plane","webhook-off","carrot","square-arrow-left","file-cog","circle-dashed","search-slash","search-code","dices","germ","squares-subtract","search","scroll","split","list-sort-descending","screen-share","forklift","lightbulb","alarm-clock-minus","heart-x","eraser","square-sigma","school","bluetooth-connected","rotate-ccw-square","chart-no-axes-column","cannabis-off","folder-kanban","scan-search","mars-stroke","phone-off","messages-circle","scan-face","file-box","scan-box","paint-bucket","glass-water","scan-barcode","glasses","piggy-bank","scan","cuboid","cloud-off","check-check","activity","axe","plane-takeoff","pin-off","cloud-rain-wind","save-plus","gem","copy-x","file-axis-3d","radical","chart-column-decreasing","save-off","bug-play","align-vertical-distribute-start","file-braces","waves-arrow-up","tally-5","satellite-dish","sandwich","salad","circle-divide","sailboat","rows-2","ruler-dimension-line","life-buoy","external-link","rows-4","volume-2","battery-charging","russian-ruble","square-arrow-up-left","brick-wall-shield","footprints","route-off","building","route","fire-extinguisher","rotate-cw-fading-clock","tag-x","book-alert","link-2","astroid","bell-minus","image-up","closed-caption","drum","arrow-up-z-a","sun","rotate-3d","roller-coaster","file-key","database-arrow-down","robot-arm","scissors-line-dashed","layers","reply","replace-all","ticket-check","combine","repeat-off","repeat-2","mountain","mars","picture-in-picture-2","radio-off","flower-2","repeat-1","squares-intersect","remove-formatting","regex","keyboard-music","star-half","playing-cards-fan","code-xml","pencil-line","mails","brain-cog","tablet","refresh-cw","pi","trash","book-down","hdmi-port","trailer","case-upper","circle-fading-arrow-up","pilcrow-left","croissant","redo","circle-arrow-right","barcode","rectangle-vertical","rectangle-goggles","bed","git-merge-conflict","divide","grape","receipt-swiss-franc","party-popper","file-chart-pie","receipt-russian-ruble","list-indent-increase","dice-6","receipt-japanese-yen","blender","receipt-euro","zap-off","square-check-big","rat","rainbow","octagon-pause","laptop-minimal","radio-receiver","radio","map-pin-minus","radiation","chart-spline","message-square-more","radar","chart-candlestick","quote","arrow-down-a-z","pyramid","puzzle","move-horizontal","file-sliders","projector","square-exclamation-point","cup-soda","printer-check","map-pin-plus","sword","power","pound-sterling","earth","slice","dice-3","milk","mouse-pointer-ban","crown","circle-slash","circle-star","rotate-cw-square","atom","package-x","bed-double","layout-dashboard","circle-dot","file-exclamation-point","hand-fist","message-circle-code","folder-git-2","message-square-code","plus","towel-rack","playing-cards","arrow-big-left-dash","play-off","dumbbell","play","plane-landing","houses","scale","pin","flashlight","panel-top-open","pill","mailbox","notebook","redo-2","pickaxe","square-menu","chevrons-left-right","monitor-smartphone","laptop","scan-line","clock-4","square-arrow-up","book-minus","file-question-mark","phone-forwarded","phone","save-pen","arrow-down-to-line","phi","refresh-ccw","venetian-mask","calendar-check-2","pencil-off","spline","banknote-x","git-pull-request-create-arrow","pen-off","circle-check","pen-line","hand","pc-case","paw-print","bed-single","parasol","timer-off","arrow-big-right-dash","calendar-minus","panels-left-bottom","panel-top","backpack","panel-right-open","panel-right-close","panel-left-right-dashed","panel-left-open","mic-signal","arrow-down-right","panel-left-dashed","letters","wifi-zero","eject","panel-bottom-close","panel-bottom","layout-grid-circles","image-off","panda","move-right","paintbrush-vertical","package-search","square-chevron-right","mail-search","package-open","bone-fracture","crop","package-2","package","origami","lambda","ampersand","ad","shopping-cart","align-vertical-justify-end","omega","alarm-smoke","dock","file-input","clock-8","hand-grab","cloud-cog","blend","hd","radio-tower","list-tree","droplet","octagon-minus","eye","cloud-sync","square-dashed-x","banana","gpu","nut","notepad-text-dashed","circle-equal","face-slightly-frowning","notepad-text","library-big","file-chart-column-increasing","text-initial","arrow-up-right","network","leafy-green","message-square-dot","file-chart-line","columns-3-cog","nepali-rupee","navigation-2","minimize-2","navigation","music-2","cone","engine","file-image","move-up-right","palette","barrel","gallery-thumbnails","move-left","cpu","move-down-right","thumbs-down","merge","hamburger","move-3d","hat-glasses","code","mail","mouse-pointer","mouse-off","list-clock","carton","circle-arrow-out-down-left","kanban","bone","apple","rocking-chair","bot-off","flower","mop","moon","circle-arrow-out-up-left","message-square-plus","cable-car","arrow-down-left","square-activity","monitor-stop","cigarette-off","monitor-speaker","message-circle","circle-arrow-out-up-right","car-battery","monitor-play","fold-horizontal","shovel","calendar-1","cloud-moon","square-arrow-out-down-right","lock-keyhole","clock-plus","circle-euro","cloud-snow","anvil","arrow-big-up-dash","monitor-dot","monitor-cog","monitor-check","link-2-off","minus","list-chevrons-up-down","chevrons-down-up","clipboard-plus","circle-x","list-end","milestone","microscope","chevrons-right","audio-lines-off","message-square-reply","corner-down-right","mic-vocal","summary","lamp-wall-down","mic","layout-arrow-down","ellipsis-vertical","globe-off","square-stop","arrow-up-1-0","align-horizontal-justify-end","scan-heart","align-vertical-distribute-end","heart-crack","airplay","message-square-warning","message-square-text","message-square-share","monitor-x","bell-check","database-minus","square-pen","message-square-heart","message-square-diff","dice-5","octagon","ticket","message-circle-heart","message-circle-dashed","briefcase-plus","bookmark","message-circle-check","utility-pole","maximize","chart-bar-decreasing","database-plus","calendar-sync","funnel-plus","store","circle-arrow-down","notebook-pen","egg-fried","map-pin-x-inside","map-pin-x","corner-right-up","hand-platter","printer-3d","user-round-plus","panel-left-close","map-pin","pilcrow-right","user-round-minus","bell-off","mail-pen","mail-plus","mail-clock","mail-check","mail-badge","mouse-pointer-2-off","drone","slash","credit-card-x","aperture","arrow-right-left","circle-alert","vector-square","circle-gauge","log-in","check","text-search","arrow-down-to-dot","monitor-down","lock","chef-hat","calculator","locate-fixed","file-archive","signal-high","inbox","loader-pinwheel","loader-circle","image-play","align-horizontal-space-between","corner-right-down","calendar-check","database-zap","droplets","list-video","broom","bird","layout-list","file-search","lamp-ceiling","alarm-clock-plus","circle-dollar-sign","usb","house","receipt-pound-sterling","house-plug","list-collapse","id-card","mouse","minimize","list-chevrons-down-up","list-checks","galaxy","list-check","book-x","mirror-rectangular","link","line-style","line-squiggle","headphone-off","asterisk","line-dot-right-horizontal","octagon-x","languages","lighthouse","alarm-clock-check","guitar","calendar-range","beer-off","scooter","square-parking-off","notebook-text","arrow-right-to-line","clef-treble","tally-4","zodiac-taurus","layout-grid","door-open","flag-triangle-left","grid-3x3","file","layout-freeform","pocket-knife","book-copy","castle","car-front","clock-alert","reply-all","cloud-moon-rain","clipboard-type","lasso","list-todo","printer-x","lamp-wall-up","list-start","lamp","a-large-small","keyboard","key-square","map-plus","kazakh-tenge","kayak","joystick","database-arrow-up","arrow-right-from-line","flame-kindling","square-power","iteration-cw","bring-to-front","iteration-ccw","inspection-panel","bell-plus","info","infinity","indian-rupee","folders","mail-warning","image-minus","id-card-lanyard","ice-cream-cone","bridge","chart-line","file-lock","cast","circle-fading-plus","clock-10","undo-dot","target","list-filter-plus","house-heart","drama","compass","baseline","martini","contrast","hospital","candy-off","heart-minus","book-check","highlighter","book-lock","helicopter","briefcase-medical","calendars","text-align-start","heart-off","hop-off","warehouse","sticky-notes","drafting-compass","save-all","heading-6","heading-5","heading-3","heading-2","heading-1","fishing-rod","book-headphones","credit-card","haze","hard-hat","hard-drive-upload","shredder","panel-bottom-open","door-closed-package","handbag","credit-card-check","balloon","map-pin-plus-inside","bookmark-x","badge-question-mark","pen","hammer","candy-cane","grip","file-symlink","gamepad-2","grid-2x2-check","grid-2x2","globe-x","git-pull-request-draft","shield-minus","circle-off","dessert","eclipse","church","columns-3","cylinder","badge-japanese-yen","file-x","receipt-text","git-compare","git-commit-vertical","git-commit-horizontal","circle-ellipsis","file-output","disc-album","git-branch","arrow-down-0-1","captions","gift","ghost","philippine-peso","badge-alert","gauge","folder-pen","cross","gap-vertical","chevron-right","sticky-note-minus","square-arrow-down-left","share-2","fullscreen","fuel","folder-up","folder-search-2","folder-root","folder-open","chess-pawn","folder-minus","briefcase-business","folder-lock","message-circle-reply","folder-cog","triangle-right","folder-clock","folder","mop-sparkles","type","webhook","flashlight-off","align-horizontal-distribute-start","flag-off","fish","pointer-off","turtle","camera","film","file-x-corner","git-pull-request","bluetooth-searching","arrow-up-to-line","squircle-dashed","clock-3","badge-percent","face-expressionless","file-up","file-type-corner","grid-2x2-plus","file-stack","box","file-search-corner","clock-1","file-heart","house-cog","space","file-minus-corner","file-minus","file-digit","corner-up-left","clock-6","zodiac-scorpio","key-round","headphones","tv","factory","face-neutral","rss","expand","at-sign","map-pin-check-inside","sticky-note-off","music","handshake","earth-lock","circle-user","copy-plus","droplet-off","virus-off","line-dot-left-horizontal","disc","diff","search-check","clipboard-check","columns-2","diamond-minus","clipboard","align-center-vertical","diameter","delete","club","cloud-fog","mosque","currency","map-pin-house","package-check","chevron-first","pencil","boxes","list-x","copyright","copyleft","corner-up-right","cookie","clock-arrow-left","container","contact","badge-indian-rupee","construction","redo-dot","component","align-start-horizontal","chart-column-stacked","file-plus","git-pull-request-arrow","coins","decimals-arrow-right","bell-dot","folder-down","cloud-drizzle","cloud-backup","align-horizontal-space-around","door-closed-locked","clock-9","diamond","blinds","clapperboard","circle-play","book-search","git-branch-minus","circle-dashed-check","recycle","mountain-snow","luggage","chevrons-left-right-ellipsis","bot-message-square","phone-outgoing","smartphone-charging","chevron-left","train-track","cherry","chart-bar-stacked","sticky-note-plus","chart-no-axes-column-decreasing","chart-network","chart-column-big","chart-no-axes-combined","metronome","triangles-centerline-dashed-vertical","arrow-down-1-0","credit-card-minus","candy","arrow-left-right","lightbulb-off","panels-top-left","beef-off","locate-off","bug","test-tube","brick-wall","cooking-pot","boom-box","book-up","book-plus","laptop-minimal-check","mail-open","park","baggage-claim","variable","arrow-right","archive-restore"},{if USE_CUSTOM_SPRITES then AssetManager.GetAsset(ASSET_FOLDER .. "/1.png") else "rbxassetid://136111683851629",if USE_CUSTOM_SPRITES then AssetManager.GetAsset(ASSET_FOLDER .. "/2.png") else "rbxassetid://135883070486325"},{[48]={{1,{24,24},{175,0}},{1,{24,24},{625,25}},{1,{24,24},{750,350}},{2,{24,24},{25,125}},{1,{24,24},{200,750}},{1,{24,24},{575,250}},{1,{24,24},{475,900}},{2,{24,24},{25,425}},{1,{24,24},{25,375}},{1,{24,24},{650,50}},{1,{24,24},{450,475}},{1,{24,24},{25,425}},{1,{24,24},{25,975}},{1,{24,24},{775,100}},{1,{24,24},{50,75}},{1,{24,24},{125,850}},{1,{24,24},{950,375}},{1,{24,24},{750,550}},{1,{24,24},{300,75}},{1,{24,24},{75,350}},{1,{24,24},{600,275}},{1,{24,24},{850,575}},{1,{24,24},{675,350}},{1,{24,24},{400,150}},{1,{24,24},{525,975}},{1,{24,24},{25,400}},{1,{24,24},{500,475}},{2,{24,24},{150,50}},{1,{24,24},{0,750}},{1,{24,24},{275,225}},{1,{24,24},{725,600}},{1,{24,24},{250,625}},{1,{24,24},{400,900}},{1,{24,24},{850,325}},{1,{24,24},{925,550}},{1,{24,24},{450,425}},{1,{24,24},{675,625}},{1,{24,24},{100,100}},{1,{24,24},{850,150}},{2,{24,24},{0,250}},{1,{24,24},{300,150}},{2,{24,24},{375,150}},{1,{24,24},{150,575}},{1,{24,24},{900,275}},{1,{24,24},{50,675}},{1,{24,24},{50,875}},{1,{24,24},{200,400}},{1,{24,24},{425,800}},{1,{24,24},{400,775}},{2,{24,24},{25,400}},{1,{24,24},{400,925}},{1,{24,24},{50,375}},{1,{24,24},{300,350}},{1,{24,24},{25,500}},{1,{24,24},{675,475}},{1,{24,24},{500,775}},{1,{24,24},{425,75}},{1,{24,24},{850,75}},{1,{24,24},{275,375}},{1,{24,24},{950,750}},{1,{24,24},{925,800}},{2,{24,24},{75,50}},{1,{24,24},{625,925}},{2,{24,24},{450,75}},{1,{24,24},{950,75}},{1,{24,24},{650,575}},{1,{24,24},{200,650}},{1,{24,24},{225,100}},{1,{24,24},{375,500}},{1,{24,24},{800,850}},{1,{24,24},{625,650}},{1,{24,24},{750,700}},{1,{24,24},{600,400}},{1,{24,24},{75,200}},{1,{24,24},{675,850}},{2,{24,24},{50,225}},{1,{24,24},{75,475}},{2,{24,24},{450,100}},{1,{24,24},{450,775}},{2,{24,24},{300,175}},{1,{24,24},{900,450}},{2,{24,24},{200,150}},{1,{24,24},{225,150}},{1,{24,24},{25,550}},{1,{24,24},{100,75}},{1,{24,24},{225,600}},{1,{24,24},{425,775}},{2,{24,24},{200,50}},{1,{24,24},{675,400}},{1,{24,24},{875,675}},{1,{24,24},{650,275}},{1,{24,24},{125,675}},{1,{24,24},{125,125}},{2,{24,24},{175,300}},{1,{24,24},{475,725}},{1,{24,24},{25,825}},{1,{24,24},{650,350}},{1,{24,24},{250,725}},{1,{24,24},{675,575}},{1,{24,24},{450,300}},{1,{24,24},{850,475}},{1,{24,24},{325,450}},{1,{24,24},{225,125}},{1,{24,24},{725,25}},{2,{24,24},{125,300}},{1,{24,24},{25,250}},{1,{24,24},{50,425}},{1,{24,24},{350,825}},{1,{24,24},{450,825}},{1,{24,24},{225,375}},{1,{24,24},{200,800}},{1,{24,24},{550,250}},{2,{24,24},{150,200}},{1,{24,24},{25,950}},{1,{24,24},{100,575}},{1,{24,24},{75,550}},{1,{24,24},{50,350}},{1,{24,24},{325,375}},{1,{24,24},{525,950}},{1,{24,24},{200,0}},{1,{24,24},{525,450}},{1,{24,24},{375,325}},{1,{24,24},{600,700}},{1,{24,24},{500,75}},{1,{24,24},{525,100}},{1,{24,24},{175,225}},{1,{24,24},{950,775}},{1,{24,24},{975,875}},{1,{24,24},{275,525}},{1,{24,24},{100,825}},{1,{24,24},{850,300}},{1,{24,24},{75,300}},{1,{24,24},{475,550}},{2,{24,24},{125,100}},{1,{24,24},{475,75}},{1,{24,24},{400,275}},{1,{24,24},{950,200}},{1,{24,24},{300,250}},{1,{24,24},{825,150}},{1,{24,24},{75,150}},{2,{24,24},{225,75}},{1,{24,24},{675,675}},{1,{24,24},{450,325}},{1,{24,24},{400,575}},{1,{24,24},{350,125}},{2,{24,24},{125,225}},{1,{24,24},{150,625}},{1,{24,24},{225,825}},{1,{24,24},{325,525}},{2,{24,24},{425,25}},{1,{24,24},{650,750}},{1,{24,24},{475,750}},{1,{24,24},{0,100}},{2,{24,24},{225,25}},{1,{24,24},{525,75}},{1,{24,24},{375,850}},{1,{24,24},{800,50}},{2,{24,24},{400,75}},{2,{24,24},{50,50}},{1,{24,24},{275,350}},{1,{24,24},{450,875}},{2,{24,24},{0,300}},{1,{24,24},{300,275}},{1,{24,24},{50,500}},{1,{24,24},{450,500}},{1,{24,24},{0,700}},{1,{24,24},{725,375}},{1,{24,24},{25,450}},{1,{24,24},{50,625}},{1,{24,24},{675,700}},{1,{24,24},{0,350}},{1,{24,24},{100,250}},{1,{24,24},{200,675}},{1,{24,24},{25,475}},{1,{24,24},{100,600}},{2,{24,24},{175,250}},{1,{24,24},{950,0}},{2,{24,24},{300,150}},{1,{24,24},{250,75}},{1,{24,24},{100,200}},{1,{24,24},{50,125}},{1,{24,24},{175,875}},{1,{24,24},{400,875}},{1,{24,24},{800,750}},{1,{24,24},{900,25}},{1,{24,24},{450,0}},{1,{24,24},{25,100}},{1,{24,24},{425,400}},{1,{24,24},{475,100}},{1,{24,24},{800,425}},{1,{24,24},{875,25}},{1,{24,24},{325,50}},{1,{24,24},{425,925}},{1,{24,24},{975,350}},{1,{24,24},{300,475}},{1,{24,24},{150,800}},{1,{24,24},{325,225}},{1,{24,24},{375,125}},{1,{24,24},{825,800}},{1,{24,24},{0,675}},{2,{24,24},{375,100}},{1,{24,24},{175,425}},{1,{24,24},{125,525}},{1,{24,24},{900,825}},{1,{24,24},{950,300}},{1,{24,24},{350,900}},{1,{24,24},{425,50}},{1,{24,24},{75,50}},{2,{24,24},{150,125}},{1,{24,24},{425,550}},{1,{24,24},{625,725}},{1,{24,24},{150,900}},{1,{24,24},{275,550}},{1,{24,24},{50,325}},{1,{24,24},{275,875}},{1,{24,24},{825,0}},{1,{24,24},{525,625}},{1,{24,24},{825,125}},{1,{24,24},{550,600}},{1,{24,24},{250,875}},{1,{24,24},{775,450}},{2,{24,24},{450,125}},{2,{24,24},{475,100}},{1,{24,24},{50,250}},{1,{24,24},{0,325}},{2,{24,24},{75,475}},{1,{24,24},{825,250}},{1,{24,24},{425,450}},{1,{24,24},{825,275}},{1,{24,24},{150,125}},{2,{24,24},{275,125}},{1,{24,24},{700,375}},{2,{24,24},{175,375}},{2,{24,24},{50,0}},{1,{24,24},{675,525}},{1,{24,24},{700,525}},{2,{24,24},{225,300}},{1,{24,24},{775,750}},{1,{24,24},{350,550}},{1,{24,24},{675,150}},{1,{24,24},{650,250}},{1,{24,24},{150,600}},{1,{24,24},{125,100}},{2,{24,24},{225,325}},{1,{24,24},{825,850}},{1,{24,24},{525,675}},{1,{24,24},{300,425}},{1,{24,24},{250,475}},{1,{24,24},{850,450}},{2,{24,24},{250,300}},{2,{24,24},{100,350}},{1,{24,24},{875,975}},{2,{24,24},{275,275}},{1,{24,24},{300,400}},{1,{24,24},{625,525}},{1,{24,24},{350,975}},{1,{24,24},{75,700}},{1,{24,24},{975,700}},{1,{24,24},{825,50}},{2,{24,24},{325,100}},{1,{24,24},{50,575}},{2,{24,24},{350,175}},{1,{24,24},{250,650}},{1,{24,24},{575,900}},{1,{24,24},{50,50}},{2,{24,24},{350,200}},{2,{24,24},{375,175}},{1,{24,24},{725,650}},{2,{24,24},{275,250}},{1,{24,24},{600,925}},{1,{24,24},{550,925}},{2,{24,24},{475,75}},{1,{24,24},{975,625}},{1,{24,24},{675,825}},{2,{24,24},{100,425}},{2,{24,24},{125,400}},{2,{24,24},{175,350}},{1,{24,24},{125,825}},{1,{24,24},{50,475}},{1,{24,24},{925,650}},{2,{24,24},{150,375}},{1,{24,24},{375,100}},{2,{24,24},{250,275}},{1,{24,24},{725,175}},{1,{24,24},{625,175}},{1,{24,24},{600,575}},{1,{24,24},{425,725}},{2,{24,24},{125,150}},{1,{24,24},{350,500}},{1,{24,24},{375,275}},{2,{24,24},{325,200}},{2,{24,24},{400,0}},{1,{24,24},{900,675}},{1,{24,24},{200,500}},{1,{24,24},{500,625}},{1,{24,24},{75,225}},{1,{24,24},{525,150}},{1,{24,24},{150,950}},{2,{24,24},{425,100}},{1,{24,24},{575,125}},{1,{24,24},{0,175}},{1,{24,24},{625,425}},{1,{24,24},{675,0}},{2,{24,24},{400,150}},{1,{24,24},{75,325}},{2,{24,24},{100,0}},{2,{24,24},{25,475}},{2,{24,24},{75,425}},{1,{24,24},{450,800}},{2,{24,24},{50,450}},{1,{24,24},{125,400}},{2,{24,24},{125,375}},{2,{24,24},{100,400}},{1,{24,24},{500,150}},{1,{24,24},{600,875}},{1,{24,24},{775,150}},{1,{24,24},{975,325}},{1,{24,24},{450,350}},{2,{24,24},{225,275}},{1,{24,24},{700,250}},{1,{24,24},{875,425}},{1,{24,24},{550,275}},{1,{24,24},{25,200}},{1,{24,24},{150,450}},{1,{24,24},{550,0}},{2,{24,24},{200,300}},{2,{24,24},{250,250}},{1,{24,24},{475,125}},{2,{24,24},{275,225}},{2,{24,24},{300,200}},{1,{24,24},{400,725}},{2,{24,24},{325,175}},{1,{24,24},{225,625}},{1,{24,24},{825,625}},{1,{24,24},{600,250}},{1,{24,24},{750,850}},{2,{24,24},{375,125}},{2,{24,24},{400,100}},{1,{24,24},{375,950}},{1,{24,24},{175,275}},{2,{24,24},{425,75}},{1,{24,24},{275,775}},{1,{24,24},{675,500}},{1,{24,24},{50,950}},{1,{24,24},{50,300}},{1,{24,24},{525,225}},{1,{24,24},{425,275}},{1,{24,24},{650,850}},{2,{24,24},{0,475}},{2,{24,24},{275,175}},{1,{24,24},{650,475}},{2,{24,24},{25,450}},{2,{24,24},{75,400}},{1,{24,24},{500,975}},{2,{24,24},{100,375}},{2,{24,24},{50,425}},{1,{24,24},{525,925}},{1,{24,24},{150,50}},{2,{24,24},{125,350}},{2,{24,24},{0,425}},{2,{24,24},{200,275}},{1,{24,24},{750,125}},{1,{24,24},{725,700}},{1,{24,24},{950,850}},{2,{24,24},{250,225}},{2,{24,24},{150,325}},{2,{24,24},{125,0}},{2,{24,24},{50,25}},{1,{24,24},{25,525}},{1,{24,24},{550,375}},{2,{24,24},{275,200}},{1,{24,24},{25,350}},{1,{24,24},{75,975}},{1,{24,24},{325,400}},{1,{24,24},{475,350}},{1,{24,24},{225,925}},{2,{24,24},{325,150}},{2,{24,24},{175,25}},{2,{24,24},{425,50}},{1,{24,24},{850,250}},{1,{24,24},{750,0}},{1,{24,24},{625,625}},{1,{24,24},{250,600}},{1,{24,24},{225,0}},{2,{24,24},{475,0}},{1,{24,24},{550,300}},{1,{24,24},{575,200}},{2,{24,24},{50,400}},{1,{24,24},{450,975}},{1,{24,24},{225,275}},{1,{24,24},{800,500}},{1,{24,24},{225,700}},{1,{24,24},{300,450}},{1,{24,24},{675,25}},{1,{24,24},{225,875}},{1,{24,24},{775,250}},{2,{24,24},{250,50}},{1,{24,24},{325,600}},{2,{24,24},{150,300}},{1,{24,24},{0,450}},{1,{24,24},{250,800}},{1,{24,24},{225,175}},{2,{24,24},{175,275}},{1,{24,24},{450,625}},{1,{24,24},{500,125}},{1,{24,24},{875,75}},{1,{24,24},{100,650}},{1,{24,24},{175,175}},{1,{24,24},{0,150}},{1,{24,24},{250,275}},{1,{24,24},{600,550}},{1,{24,24},{250,125}},{1,{24,24},{125,325}},{2,{24,24},{225,225}},{1,{24,24},{900,875}},{1,{24,24},{50,525}},{1,{24,24},{500,350}},{1,{24,24},{325,175}},{1,{24,24},{150,825}},{1,{24,24},{200,475}},{1,{24,24},{25,300}},{1,{24,24},{800,400}},{1,{24,24},{275,0}},{1,{24,24},{150,975}},{1,{24,24},{475,325}},{2,{24,24},{475,25}},{1,{24,24},{750,625}},{2,{24,24},{350,100}},{1,{24,24},{550,25}},{1,{24,24},{550,225}},{2,{24,24},{325,125}},{1,{24,24},{275,650}},{1,{24,24},{175,300}},{2,{24,24},{400,50}},{1,{24,24},{600,600}},{2,{24,24},{0,175}},{1,{24,24},{650,875}},{1,{24,24},{775,525}},{1,{24,24},{925,575}},{1,{24,24},{825,400}},{2,{24,24},{50,375}},{2,{24,24},{75,350}},{1,{24,24},{575,750}},{1,{24,24},{725,75}},{1,{24,24},{650,0}},{1,{24,24},{475,50}},{1,{24,24},{575,0}},{1,{24,24},{800,300}},{1,{24,24},{375,650}},{1,{24,24},{975,900}},{1,{24,24},{775,400}},{2,{24,24},{200,225}},{1,{24,24},{225,25}},{1,{24,24},{950,825}},{2,{24,24},{225,200}},{2,{24,24},{250,175}},{1,{24,24},{400,350}},{2,{24,24},{25,75}},{1,{24,24},{600,975}},{2,{24,24},{275,150}},{1,{24,24},{25,725}},{1,{24,24},{550,400}},{2,{24,24},{350,75}},{1,{24,24},{600,125}},{1,{24,24},{0,550}},{1,{24,24},{150,750}},{1,{24,24},{300,50}},{1,{24,24},{350,450}},{1,{24,24},{600,325}},{2,{24,24},{375,50}},{1,{24,24},{875,150}},{1,{24,24},{150,700}},{2,{24,24},{400,25}},{1,{24,24},{200,450}},{1,{24,24},{100,450}},{2,{24,24},{425,0}},{2,{24,24},{0,400}},{1,{24,24},{100,700}},{1,{24,24},{975,525}},{1,{24,24},{525,350}},{2,{24,24},{25,325}},{1,{24,24},{725,250}},{1,{24,24},{200,150}},{2,{24,24},{375,75}},{2,{24,24},{75,325}},{1,{24,24},{200,850}},{1,{24,24},{550,775}},{1,{24,24},{400,600}},{1,{24,24},{0,625}},{1,{24,24},{350,625}},{1,{24,24},{200,775}},{2,{24,24},{150,400}},{1,{24,24},{700,975}},{1,{24,24},{875,800}},{1,{24,24},{475,250}},{1,{24,24},{375,475}},{1,{24,24},{500,950}},{2,{24,24},{100,300}},{1,{24,24},{925,625}},{1,{24,24},{450,400}},{2,{24,24},{125,275}},{1,{24,24},{975,250}},{1,{24,24},{375,350}},{2,{24,24},{0,275}},{1,{24,24},{600,825}},{1,{24,24},{400,700}},{2,{24,24},{150,250}},{1,{24,24},{500,200}},{2,{24,24},{200,200}},{2,{24,24},{225,175}},{1,{24,24},{925,175}},{1,{24,24},{600,525}},{1,{24,24},{675,175}},{2,{24,24},{250,150}},{1,{24,24},{275,475}},{1,{24,24},{500,325}},{1,{24,24},{575,450}},{2,{24,24},{125,25}},{1,{24,24},{975,650}},{1,{24,24},{850,425}},{2,{24,24},{350,50}},{1,{24,24},{575,700}},{2,{24,24},{275,100}},{2,{24,24},{300,100}},{1,{24,24},{200,425}},{2,{24,24},{375,25}},{1,{24,24},{0,525}},{1,{24,24},{75,425}},{1,{24,24},{75,525}},{2,{24,24},{0,375}},{1,{24,24},{650,675}},{1,{24,24},{75,0}},{2,{24,24},{50,325}},{1,{24,24},{250,575}},{1,{24,24},{725,200}},{1,{24,24},{350,850}},{1,{24,24},{50,175}},{1,{24,24},{125,575}},{1,{24,24},{575,75}},{1,{24,24},{200,275}},{1,{24,24},{550,725}},{1,{24,24},{125,550}},{1,{24,24},{550,425}},{1,{24,24},{100,625}},{1,{24,24},{900,375}},{1,{24,24},{550,125}},{1,{24,24},{375,225}},{1,{24,24},{850,25}},{1,{24,24},{950,875}},{1,{24,24},{175,100}},{1,{24,24},{850,125}},{1,{24,24},{675,275}},{1,{24,24},{450,75}},{1,{24,24},{0,425}},{1,{24,24},{300,500}},{1,{24,24},{800,475}},{1,{24,24},{200,700}},{2,{24,24},{175,200}},{2,{24,24},{200,175}},{1,{24,24},{250,850}},{1,{24,24},{0,950}},{1,{24,24},{150,550}},{1,{24,24},{500,400}},{2,{24,24},{225,150}},{2,{24,24},{250,125}},{2,{24,24},{300,75}},{2,{24,24},{125,50}},{1,{24,24},{550,625}},{2,{24,24},{100,275}},{1,{24,24},{475,275}},{1,{24,24},{375,25}},{2,{24,24},{350,25}},{1,{24,24},{750,400}},{1,{24,24},{0,825}},{1,{24,24},{475,450}},{1,{24,24},{400,175}},{2,{24,24},{50,300}},{1,{24,24},{375,700}},{1,{24,24},{125,300}},{1,{24,24},{575,100}},{2,{24,24},{375,0}},{1,{24,24},{100,175}},{1,{24,24},{125,175}},{1,{24,24},{400,525}},{2,{24,24},{225,125}},{2,{24,24},{75,275}},{2,{24,24},{475,50}},{1,{24,24},{825,375}},{1,{24,24},{700,125}},{2,{24,24},{100,250}},{1,{24,24},{875,775}},{2,{24,24},{450,0}},{2,{24,24},{300,50}},{2,{24,24},{125,250}},{1,{24,24},{525,175}},{1,{24,24},{25,150}},{1,{24,24},{100,525}},{2,{24,24},{25,300}},{2,{24,24},{0,325}},{1,{24,24},{0,225}},{1,{24,24},{150,525}},{1,{24,24},{350,225}},{2,{24,24},{300,125}},{1,{24,24},{300,900}},{1,{24,24},{100,275}},{1,{24,24},{475,475}},{1,{24,24},{725,550}},{2,{24,24},{75,250}},{2,{24,24},{100,225}},{2,{24,24},{325,25}},{2,{24,24},{150,175}},{1,{24,24},{525,800}},{2,{24,24},{225,100}},{1,{24,24},{50,275}},{2,{24,24},{200,125}},{2,{24,24},{250,75}},{2,{24,24},{275,50}},{2,{24,24},{325,0}},{1,{24,24},{575,825}},{2,{24,24},{300,25}},{1,{24,24},{825,25}},{2,{24,24},{25,275}},{1,{24,24},{925,525}},{2,{24,24},{50,250}},{1,{24,24},{850,950}},{1,{24,24},{800,550}},{1,{24,24},{925,225}},{2,{24,24},{100,200}},{1,{24,24},{175,75}},{1,{24,24},{625,850}},{1,{24,24},{400,475}},{2,{24,24},{150,150}},{2,{24,24},{125,200}},{1,{24,24},{675,975}},{1,{24,24},{50,750}},{1,{24,24},{150,675}},{1,{24,24},{200,25}},{1,{24,24},{600,800}},{1,{24,24},{825,175}},{2,{24,24},{125,175}},{1,{24,24},{775,825}},{2,{24,24},{200,100}},{2,{24,24},{300,0}},{1,{24,24},{775,325}},{1,{24,24},{625,975}},{1,{24,24},{425,975}},{2,{24,24},{75,200}},{1,{24,24},{300,325}},{1,{24,24},{775,625}},{1,{24,24},{650,500}},{1,{24,24},{500,275}},{2,{24,24},{200,325}},{1,{24,24},{250,950}},{1,{24,24},{850,225}},{2,{24,24},{225,50}},{1,{24,24},{75,600}},{2,{24,24},{250,25}},{1,{24,24},{75,575}},{1,{24,24},{900,900}},{1,{24,24},{100,925}},{1,{24,24},{575,50}},{2,{24,24},{200,75}},{1,{24,24},{900,975}},{2,{24,24},{275,0}},{1,{24,24},{0,0}},{1,{24,24},{100,425}},{1,{24,24},{950,950}},{1,{24,24},{375,725}},{2,{24,24},{50,200}},{1,{24,24},{500,725}},{2,{24,24},{125,125}},{2,{24,24},{100,150}},{1,{24,24},{100,900}},{1,{24,24},{250,775}},{1,{24,24},{275,100}},{1,{24,24},{800,975}},{1,{24,24},{0,875}},{2,{24,24},{250,0}},{1,{24,24},{350,75}},{1,{24,24},{800,75}},{1,{24,24},{400,500}},{2,{24,24},{175,75}},{1,{24,24},{875,875}},{2,{24,24},{0,225}},{1,{24,24},{325,700}},{1,{24,24},{450,50}},{2,{24,24},{25,200}},{1,{24,24},{575,975}},{2,{24,24},{50,175}},{1,{24,24},{425,325}},{2,{24,24},{100,125}},{1,{24,24},{650,775}},{1,{24,24},{375,150}},{1,{24,24},{600,625}},{1,{24,24},{0,275}},{1,{24,24},{550,50}},{1,{24,24},{825,925}},{1,{24,24},{375,825}},{1,{24,24},{350,300}},{2,{24,24},{150,75}},{2,{24,24},{200,25}},{1,{24,24},{650,375}},{2,{24,24},{0,200}},{1,{24,24},{975,475}},{1,{24,24},{775,300}},{1,{24,24},{925,775}},{1,{24,24},{0,850}},{1,{24,24},{100,25}},{1,{24,24},{300,750}},{1,{24,24},{425,425}},{1,{24,24},{900,250}},{1,{24,24},{325,250}},{2,{24,24},{75,125}},{2,{24,24},{175,0}},{1,{24,24},{650,200}},{2,{24,24},{125,75}},{1,{24,24},{925,500}},{1,{24,24},{725,800}},{1,{24,24},{700,0}},{2,{24,24},{450,25}},{1,{24,24},{950,100}},{2,{24,24},{25,150}},{2,{24,24},{75,100}},{1,{24,24},{425,950}},{1,{24,24},{600,475}},{1,{24,24},{525,375}},{1,{24,24},{600,75}},{1,{24,24},{50,0}},{2,{24,24},{150,25}},{1,{24,24},{750,950}},{1,{24,24},{125,75}},{1,{24,24},{800,225}},{2,{24,24},{100,100}},{2,{24,24},{0,150}},{2,{24,24},{50,100}},{1,{24,24},{450,100}},{2,{24,24},{75,75}},{1,{24,24},{725,775}},{1,{24,24},{650,25}},{2,{24,24},{100,75}},{2,{24,24},{100,50}},{1,{24,24},{300,825}},{1,{24,24},{375,400}},{1,{24,24},{400,300}},{1,{24,24},{950,400}},{2,{24,24},{0,125}},{2,{24,24},{25,100}},{1,{24,24},{925,600}},{1,{24,24},{150,775}},{1,{24,24},{275,200}},{2,{24,24},{100,25}},{2,{24,24},{75,25}},{1,{24,24},{75,375}},{2,{24,24},{175,175}},{1,{24,24},{900,475}},{1,{24,24},{450,950}},{1,{24,24},{800,375}},{2,{24,24},{25,50}},{2,{24,24},{75,0}},{2,{24,24},{0,50}},{1,{24,24},{200,375}},{1,{24,24},{750,175}},{1,{24,24},{825,200}},{1,{24,24},{525,425}},{1,{24,24},{850,925}},{1,{24,24},{900,50}},{1,{24,24},{200,975}},{2,{24,24},{200,350}},{1,{24,24},{250,750}},{2,{24,24},{0,0}},{1,{24,24},{25,275}},{1,{24,24},{75,825}},{1,{24,24},{400,225}},{1,{24,24},{475,375}},{1,{24,24},{275,675}},{1,{24,24},{650,300}},{1,{24,24},{200,350}},{1,{24,24},{625,100}},{1,{24,24},{925,925}},{1,{24,24},{925,975}},{2,{24,24},{25,0}},{1,{24,24},{275,750}},{1,{24,24},{200,900}},{1,{24,24},{475,25}},{1,{24,24},{975,925}},{1,{24,24},{600,450}},{1,{24,24},{800,100}},{1,{24,24},{300,725}},{1,{24,24},{925,950}},{1,{24,24},{150,200}},{1,{24,24},{425,25}},{1,{24,24},{75,125}},{1,{24,24},{900,950}},{1,{24,24},{975,425}},{1,{24,24},{950,925}},{1,{24,24},{850,975}},{1,{24,24},{875,950}},{1,{24,24},{375,525}},{1,{24,24},{800,450}},{1,{24,24},{0,375}},{1,{24,24},{825,650}},{1,{24,24},{900,600}},{1,{24,24},{900,925}},{1,{24,24},{775,700}},{1,{24,24},{825,575}},{2,{24,24},{75,225}},{1,{24,24},{925,875}},{1,{24,24},{725,150}},{1,{24,24},{250,325}},{1,{24,24},{975,825}},{1,{24,24},{350,250}},{1,{24,24},{875,900}},{1,{24,24},{925,850}},{1,{24,24},{625,950}},{1,{24,24},{75,900}},{1,{24,24},{775,975}},{1,{24,24},{100,300}},{1,{24,24},{700,700}},{2,{24,24},{175,50}},{1,{24,24},{850,900}},{1,{24,24},{625,750}},{1,{24,24},{975,75}},{1,{24,24},{925,825}},{1,{24,24},{950,800}},{1,{24,24},{275,175}},{1,{24,24},{975,775}},{1,{24,24},{150,250}},{1,{24,24},{375,425}},{1,{24,24},{750,975}},{1,{24,24},{300,575}},{1,{24,24},{775,950}},{1,{24,24},{325,825}},{1,{24,24},{825,900}},{1,{24,24},{725,875}},{1,{24,24},{550,525}},{1,{24,24},{325,25}},{1,{24,24},{850,875}},{1,{24,24},{475,825}},{1,{24,24},{375,75}},{1,{24,24},{725,975}},{1,{24,24},{775,925}},{1,{24,24},{800,900}},{1,{24,24},{500,900}},{1,{24,24},{500,550}},{1,{24,24},{925,200}},{1,{24,24},{850,850}},{1,{24,24},{875,825}},{1,{24,24},{900,800}},{1,{24,24},{250,975}},{1,{24,24},{75,625}},{1,{24,24},{50,450}},{1,{24,24},{100,0}},{1,{24,24},{825,700}},{1,{24,24},{550,550}},{1,{24,24},{225,950}},{1,{24,24},{975,675}},{1,{24,24},{450,375}},{1,{24,24},{375,0}},{1,{24,24},{300,200}},{1,{24,24},{800,775}},{2,{24,24},{75,450}},{1,{24,24},{850,825}},{1,{24,24},{25,0}},{1,{24,24},{275,450}},{1,{24,24},{900,775}},{1,{24,24},{925,750}},{2,{24,24},{0,450}},{1,{24,24},{100,750}},{2,{24,24},{325,225}},{1,{24,24},{975,400}},{1,{24,24},{350,525}},{1,{24,24},{775,800}},{1,{24,24},{425,175}},{1,{24,24},{50,725}},{1,{24,24},{750,900}},{1,{24,24},{300,300}},{1,{24,24},{200,200}},{1,{24,24},{775,875}},{1,{24,24},{825,825}},{1,{24,24},{975,600}},{1,{24,24},{850,800}},{1,{24,24},{175,375}},{1,{24,24},{475,575}},{1,{24,24},{125,775}},{2,{24,24},{275,75}},{1,{24,24},{475,625}},{1,{24,24},{50,400}},{1,{24,24},{25,775}},{1,{24,24},{450,450}},{1,{24,24},{225,475}},{1,{24,24},{300,125}},{1,{24,24},{725,350}},{1,{24,24},{925,725}},{1,{24,24},{775,650}},{1,{24,24},{625,675}},{1,{24,24},{400,50}},{1,{24,24},{275,925}},{1,{24,24},{650,975}},{1,{24,24},{325,500}},{1,{24,24},{675,950}},{1,{24,24},{800,275}},{1,{24,24},{700,925}},{1,{24,24},{725,900}},{1,{24,24},{250,925}},{1,{24,24},{250,250}},{1,{24,24},{875,125}},{1,{24,24},{775,850}},{1,{24,24},{575,875}},{1,{24,24},{475,675}},{1,{24,24},{675,800}},{1,{24,24},{850,775}},{1,{24,24},{325,625}},{1,{24,24},{400,125}},{1,{24,24},{875,325}},{1,{24,24},{875,925}},{1,{24,24},{925,700}},{1,{24,24},{775,275}},{1,{24,24},{650,75}},{1,{24,24},{950,675}},{2,{24,24},{25,250}},{1,{24,24},{200,100}},{1,{24,24},{225,200}},{1,{24,24},{950,575}},{1,{24,24},{325,675}},{1,{24,24},{75,400}},{1,{24,24},{750,525}},{1,{24,24},{350,700}},{1,{24,24},{875,600}},{1,{24,24},{500,100}},{1,{24,24},{800,800}},{1,{24,24},{825,775}},{1,{24,24},{375,175}},{1,{24,24},{850,750}},{1,{24,24},{75,250}},{1,{24,24},{325,300}},{1,{24,24},{600,300}},{1,{24,24},{875,725}},{1,{24,24},{175,525}},{1,{24,24},{900,700}},{1,{24,24},{725,50}},{1,{24,24},{825,75}},{1,{24,24},{725,325}},{1,{24,24},{950,650}},{1,{24,24},{650,225}},{1,{24,24},{125,275}},{1,{24,24},{825,300}},{1,{24,24},{25,225}},{1,{24,24},{175,350}},{1,{24,24},{350,100}},{1,{24,24},{700,675}},{1,{24,24},{500,25}},{1,{24,24},{800,650}},{1,{24,24},{775,500}},{1,{24,24},{750,375}},{1,{24,24},{800,875}},{1,{24,24},{975,800}},{1,{24,24},{325,775}},{1,{24,24},{650,925}},{1,{24,24},{825,500}},{1,{24,24},{900,200}},{1,{24,24},{300,25}},{1,{24,24},{675,900}},{1,{24,24},{525,200}},{1,{24,24},{725,850}},{1,{24,24},{950,475}},{1,{24,24},{150,0}},{1,{24,24},{450,200}},{1,{24,24},{50,150}},{1,{24,24},{875,275}},{1,{24,24},{675,775}},{1,{24,24},{700,875}},{1,{24,24},{700,950}},{1,{24,24},{125,875}},{1,{24,24},{400,425}},{1,{24,24},{550,575}},{1,{24,24},{775,200}},{1,{24,24},{400,550}},{1,{24,24},{775,900}},{1,{24,24},{950,50}},{2,{24,24},{300,250}},{2,{24,24},{400,125}},{1,{24,24},{875,700}},{1,{24,24},{200,525}},{1,{24,24},{850,50}},{1,{24,24},{900,75}},{1,{24,24},{550,200}},{1,{24,24},{100,50}},{1,{24,24},{950,625}},{1,{24,24},{600,950}},{1,{24,24},{650,900}},{1,{24,24},{450,125}},{1,{24,24},{675,875}},{1,{24,24},{125,150}},{1,{24,24},{275,125}},{1,{24,24},{700,850}},{2,{24,24},{175,225}},{1,{24,24},{750,800}},{1,{24,24},{575,950}},{1,{24,24},{525,400}},{1,{24,24},{775,775}},{1,{24,24},{150,325}},{1,{24,24},{675,725}},{1,{24,24},{625,550}},{1,{24,24},{825,725}},{1,{24,24},{375,575}},{1,{24,24},{850,700}},{1,{24,24},{700,300}},{1,{24,24},{750,925}},{1,{24,24},{475,650}},{1,{24,24},{875,350}},{1,{24,24},{550,975}},{1,{24,24},{300,625}},{1,{24,24},{775,475}},{1,{24,24},{625,900}},{1,{24,24},{700,825}},{1,{24,24},{150,150}},{1,{24,24},{800,725}},{1,{24,24},{725,950}},{1,{24,24},{850,675}},{1,{24,24},{875,650}},{1,{24,24},{675,300}},{2,{24,24},{50,75}},{1,{24,24},{950,425}},{1,{24,24},{650,950}},{1,{24,24},{575,350}},{1,{24,24},{925,25}},{1,{24,24},{175,400}},{1,{24,24},{150,225}},{1,{24,24},{925,250}},{1,{24,24},{500,750}},{1,{24,24},{975,550}},{1,{24,24},{100,125}},{1,{24,24},{575,925}},{1,{24,24},{550,950}},{1,{24,24},{600,900}},{1,{24,24},{625,75}},{1,{24,24},{625,875}},{1,{24,24},{275,275}},{1,{24,24},{600,150}},{1,{24,24},{25,575}},{1,{24,24},{750,775}},{2,{24,24},{50,475}},{1,{24,24},{700,800}},{1,{24,24},{300,650}},{1,{24,24},{750,750}},{1,{24,24},{925,0}},{1,{24,24},{800,700}},{1,{24,24},{850,650}},{1,{24,24},{100,325}},{1,{24,24},{825,675}},{1,{24,24},{950,550}},{1,{24,24},{725,500}},{1,{24,24},{125,475}},{2,{24,24},{25,375}},{1,{24,24},{750,600}},{1,{24,24},{875,625}},{1,{24,24},{750,575}},{2,{24,24},{175,325}},{1,{24,24},{450,150}},{1,{24,24},{800,825}},{1,{24,24},{325,550}},{1,{24,24},{475,200}},{1,{24,24},{700,775}},{1,{24,24},{725,750}},{1,{24,24},{750,75}},{1,{24,24},{100,850}},{1,{24,24},{975,850}},{1,{24,24},{650,825}},{1,{24,24},{800,675}},{1,{24,24},{675,925}},{1,{24,24},{700,400}},{1,{24,24},{850,625}},{1,{24,24},{725,225}},{1,{24,24},{500,575}},{1,{24,24},{0,75}},{1,{24,24},{75,925}},{1,{24,24},{400,450}},{1,{24,24},{800,950}},{1,{24,24},{975,500}},{1,{24,24},{150,300}},{1,{24,24},{975,450}},{1,{24,24},{375,250}},{1,{24,24},{75,500}},{1,{24,24},{250,675}},{1,{24,24},{550,900}},{1,{24,24},{225,900}},{1,{24,24},{575,725}},{1,{24,24},{875,300}},{1,{24,24},{650,800}},{1,{24,24},{625,250}},{1,{24,24},{700,750}},{1,{24,24},{525,725}},{1,{24,24},{600,375}},{1,{24,24},{725,725}},{1,{24,24},{575,400}},{1,{24,24},{375,925}},{1,{24,24},{475,975}},{1,{24,24},{675,125}},{1,{24,24},{650,100}},{1,{24,24},{225,400}},{1,{24,24},{25,25}},{1,{24,24},{350,0}},{1,{24,24},{775,550}},{1,{24,24},{900,425}},{1,{24,24},{625,125}},{1,{24,24},{850,600}},{1,{24,24},{175,775}},{1,{24,24},{475,300}},{1,{24,24},{675,200}},{1,{24,24},{550,800}},{1,{24,24},{600,25}},{1,{24,24},{900,550}},{1,{24,24},{525,25}},{1,{24,24},{125,50}},{1,{24,24},{575,300}},{2,{24,24},{350,150}},{2,{24,24},{25,175}},{1,{24,24},{475,950}},{1,{24,24},{500,925}},{1,{24,24},{525,900}},{1,{24,24},{450,225}},{1,{24,24},{550,875}},{1,{24,24},{750,675}},{1,{24,24},{625,800}},{1,{24,24},{575,500}},{1,{24,24},{275,575}},{1,{24,24},{700,725}},{2,{24,24},{225,250}},{1,{24,24},{250,150}},{1,{24,24},{575,850}},{1,{24,24},{950,700}},{1,{24,24},{350,175}},{1,{24,24},{750,200}},{1,{24,24},{825,600}},{1,{24,24},{425,125}},{1,{24,24},{800,625}},{1,{24,24},{175,725}},{1,{24,24},{900,525}},{2,{24,24},{200,0}},{1,{24,24},{400,75}},{1,{24,24},{275,800}},{1,{24,24},{175,150}},{1,{24,24},{200,225}},{1,{24,24},{350,675}},{1,{24,24},{175,550}},{1,{24,24},{25,800}},{1,{24,24},{275,50}},{2,{24,24},{0,100}},{1,{24,24},{475,925}},{1,{24,24},{525,875}},{1,{24,24},{100,775}},{1,{24,24},{525,275}},{1,{24,24},{625,775}},{1,{24,24},{950,525}},{1,{24,24},{125,925}},{1,{24,24},{725,675}},{1,{24,24},{800,600}},{2,{24,24},{100,175}},{1,{24,24},{125,625}},{1,{24,24},{850,550}},{1,{24,24},{875,525}},{1,{24,24},{625,575}},{1,{24,24},{200,925}},{1,{24,24},{425,875}},{1,{24,24},{525,825}},{1,{24,24},{700,225}},{1,{24,24},{900,500}},{1,{24,24},{825,975}},{1,{24,24},{925,475}},{1,{24,24},{950,450}},{1,{24,24},{750,300}},{1,{24,24},{950,900}},{1,{24,24},{625,700}},{1,{24,24},{350,400}},{1,{24,24},{925,375}},{1,{24,24},{675,450}},{1,{24,24},{425,100}},{2,{24,24},{50,125}},{1,{24,24},{400,975}},{1,{24,24},{500,800}},{2,{24,24},{250,100}},{1,{24,24},{250,225}},{1,{24,24},{500,500}},{2,{24,24},{50,275}},{1,{24,24},{325,275}},{1,{24,24},{275,400}},{1,{24,24},{350,950}},{1,{24,24},{800,0}},{1,{24,24},{500,875}},{1,{24,24},{0,650}},{1,{24,24},{350,50}},{1,{24,24},{600,775}},{1,{24,24},{650,725}},{1,{24,24},{400,25}},{1,{24,24},{800,175}},{1,{24,24},{600,225}},{1,{24,24},{325,650}},{1,{24,24},{800,575}},{1,{24,24},{425,850}},{1,{24,24},{475,400}},{1,{24,24},{825,550}},{1,{24,24},{875,225}},{1,{24,24},{775,50}},{1,{24,24},{875,500}},{1,{24,24},{225,225}},{1,{24,24},{925,450}},{2,{24,24},{425,125}},{1,{24,24},{725,925}},{1,{24,24},{375,975}},{1,{24,24},{400,950}},{1,{24,24},{900,350}},{1,{24,24},{400,650}},{1,{24,24},{500,850}},{1,{24,24},{450,900}},{1,{24,24},{525,600}},{1,{24,24},{575,775}},{1,{24,24},{250,375}},{1,{24,24},{300,850}},{1,{24,24},{600,750}},{1,{24,24},{0,600}},{1,{24,24},{650,700}},{1,{24,24},{50,200}},{1,{24,24},{700,650}},{1,{24,24},{725,625}},{1,{24,24},{950,275}},{1,{24,24},{625,275}},{1,{24,24},{775,575}},{1,{24,24},{825,875}},{1,{24,24},{650,150}},{1,{24,24},{850,500}},{1,{24,24},{425,700}},{2,{24,24},{150,0}},{1,{24,24},{925,425}},{1,{24,24},{975,375}},{1,{24,24},{750,100}},{1,{24,24},{825,750}},{1,{24,24},{0,800}},{1,{24,24},{525,650}},{1,{24,24},{500,700}},{1,{24,24},{700,100}},{1,{24,24},{600,100}},{1,{24,24},{550,150}},{1,{24,24},{875,550}},{1,{24,24},{125,200}},{1,{24,24},{575,675}},{1,{24,24},{0,400}},{1,{24,24},{975,100}},{1,{24,24},{375,300}},{1,{24,24},{225,650}},{1,{24,24},{925,75}},{1,{24,24},{775,375}},{1,{24,24},{350,575}},{1,{24,24},{450,700}},{1,{24,24},{500,825}},{2,{24,24},{175,150}},{1,{24,24},{600,725}},{1,{24,24},{250,0}},{1,{24,24},{700,625}},{1,{24,24},{850,0}},{1,{24,24},{675,650}},{1,{24,24},{800,525}},{1,{24,24},{600,425}},{1,{24,24},{775,675}},{1,{24,24},{875,450}},{1,{24,24},{800,125}},{1,{24,24},{700,575}},{1,{24,24},{925,400}},{1,{24,24},{700,425}},{1,{24,24},{325,900}},{1,{24,24},{550,825}},{1,{24,24},{450,850}},{1,{24,24},{975,750}},{1,{24,24},{400,250}},{1,{24,24},{950,250}},{1,{24,24},{375,675}},{1,{24,24},{600,850}},{1,{24,24},{550,175}},{1,{24,24},{900,750}},{1,{24,24},{100,375}},{1,{24,24},{750,150}},{1,{24,24},{650,650}},{1,{24,24},{525,775}},{1,{24,24},{875,575}},{1,{24,24},{200,75}},{1,{24,24},{725,575}},{1,{24,24},{450,925}},{2,{24,24},{75,375}},{1,{24,24},{150,400}},{1,{24,24},{900,400}},{1,{24,24},{700,900}},{1,{24,24},{400,0}},{1,{24,24},{700,275}},{1,{24,24},{300,975}},{1,{24,24},{625,50}},{1,{24,24},{325,950}},{1,{24,24},{775,225}},{1,{24,24},{350,925}},{1,{24,24},{375,900}},{1,{24,24},{425,0}},{1,{24,24},{525,750}},{2,{24,24},{175,125}},{1,{24,24},{200,50}},{1,{24,24},{525,50}},{1,{24,24},{650,625}},{1,{24,24},{675,600}},{1,{24,24},{275,75}},{1,{24,24},{825,450}},{1,{24,24},{875,400}},{1,{24,24},{925,350}},{1,{24,24},{950,325}},{1,{24,24},{750,425}},{1,{24,24},{250,25}},{1,{24,24},{975,300}},{1,{24,24},{650,425}},{2,{24,24},{300,225}},{1,{24,24},{625,225}},{1,{24,24},{375,875}},{1,{24,24},{300,950}},{1,{24,24},{925,150}},{1,{24,24},{425,600}},{1,{24,24},{400,850}},{1,{24,24},{900,325}},{1,{24,24},{475,775}},{1,{24,24},{600,650}},{1,{24,24},{950,725}},{1,{24,24},{800,325}},{1,{24,24},{650,600}},{1,{24,24},{475,0}},{1,{24,24},{775,25}},{1,{24,24},{725,525}},{1,{24,24},{550,700}},{1,{24,24},{750,500}},{1,{24,24},{675,375}},{1,{24,24},{175,25}},{1,{24,24},{0,50}},{1,{24,24},{975,575}},{1,{24,24},{75,100}},{1,{24,24},{825,425}},{1,{24,24},{25,75}},{1,{24,24},{525,300}},{1,{24,24},{125,750}},{1,{24,24},{450,275}},{1,{24,24},{900,100}},{1,{24,24},{75,650}},{1,{24,24},{250,200}},{1,{24,24},{525,475}},{1,{24,24},{475,875}},{1,{24,24},{625,475}},{1,{24,24},{75,750}},{1,{24,24},{925,325}},{1,{24,24},{175,675}},{1,{24,24},{500,250}},{1,{24,24},{975,725}},{1,{24,24},{125,250}},{1,{24,24},{375,600}},{1,{24,24},{975,275}},{1,{24,24},{300,925}},{1,{24,24},{325,350}},{1,{24,24},{50,800}},{1,{24,24},{275,950}},{1,{24,24},{625,450}},{1,{24,24},{550,325}},{2,{24,24},{75,175}},{1,{24,24},{0,300}},{1,{24,24},{525,700}},{1,{24,24},{750,325}},{1,{24,24},{375,775}},{1,{24,24},{500,375}},{1,{24,24},{200,550}},{1,{24,24},{550,675}},{1,{24,24},{625,600}},{1,{24,24},{500,675}},{1,{24,24},{575,650}},{1,{24,24},{750,475}},{1,{24,24},{775,0}},{1,{24,24},{525,325}},{1,{24,24},{150,725}},{1,{24,24},{850,375}},{1,{24,24},{425,825}},{1,{24,24},{325,75}},{1,{24,24},{425,525}},{1,{24,24},{925,300}},{1,{24,24},{175,600}},{1,{24,24},{225,975}},{2,{24,24},{175,100}},{1,{24,24},{825,325}},{1,{24,24},{0,975}},{1,{24,24},{325,875}},{1,{24,24},{575,425}},{1,{24,24},{325,425}},{1,{24,24},{725,400}},{1,{24,24},{450,750}},{1,{24,24},{575,625}},{1,{24,24},{125,950}},{1,{24,24},{400,200}},{1,{24,24},{100,550}},{1,{24,24},{900,150}},{1,{24,24},{450,25}},{1,{24,24},{175,50}},{1,{24,24},{550,850}},{1,{24,24},{100,400}},{1,{24,24},{675,250}},{1,{24,24},{725,475}},{1,{24,24},{775,425}},{1,{24,24},{50,600}},{1,{24,24},{250,900}},{1,{24,24},{350,200}},{1,{24,24},{0,250}},{1,{24,24},{900,725}},{1,{24,24},{900,300}},{1,{24,24},{225,425}},{1,{24,24},{925,275}},{1,{24,24},{500,650}},{1,{24,24},{25,625}},{1,{24,24},{600,0}},{1,{24,24},{975,225}},{1,{24,24},{625,300}},{1,{24,24},{950,600}},{1,{24,24},{225,325}},{1,{24,24},{675,75}},{1,{24,24},{750,875}},{1,{24,24},{350,750}},{1,{24,24},{225,500}},{1,{24,24},{300,375}},{1,{24,24},{575,175}},{1,{24,24},{25,175}},{1,{24,24},{150,100}},{1,{24,24},{300,875}},{1,{24,24},{325,850}},{1,{24,24},{375,800}},{1,{24,24},{300,775}},{1,{24,24},{450,725}},{1,{24,24},{150,925}},{1,{24,24},{475,175}},{1,{24,24},{50,650}},{1,{24,24},{450,250}},{1,{24,24},{975,125}},{1,{24,24},{575,600}},{1,{24,24},{650,525}},{1,{24,24},{325,325}},{1,{24,24},{100,225}},{1,{24,24},{200,950}},{1,{24,24},{350,425}},{1,{24,24},{725,450}},{2,{24,24},{0,75}},{1,{24,24},{575,475}},{1,{24,24},{700,475}},{1,{24,24},{100,950}},{1,{24,24},{575,275}},{1,{24,24},{475,500}},{1,{24,24},{825,950}},{1,{24,24},{175,125}},{1,{24,24},{125,25}},{1,{24,24},{625,825}},{1,{24,24},{150,25}},{1,{24,24},{225,775}},{1,{24,24},{50,25}},{1,{24,24},{950,225}},{1,{24,24},{975,200}},{1,{24,24},{175,975}},{1,{24,24},{850,350}},{1,{24,24},{275,150}},{1,{24,24},{425,375}},{1,{24,24},{800,925}},{1,{24,24},{350,800}},{1,{24,24},{400,750}},{1,{24,24},{800,25}},{1,{24,24},{850,400}},{2,{24,24},{275,25}},{1,{24,24},{700,450}},{1,{24,24},{725,425}},{1,{24,24},{200,325}},{1,{24,24},{175,325}},{1,{24,24},{800,350}},{2,{24,24},{250,200}},{1,{24,24},{975,175}},{1,{24,24},{100,500}},{1,{24,24},{400,400}},{1,{24,24},{375,200}},{1,{24,24},{575,375}},{2,{24,24},{25,25}},{1,{24,24},{150,500}},{1,{24,24},{400,825}},{1,{24,24},{700,150}},{1,{24,24},{375,750}},{1,{24,24},{350,775}},{1,{24,24},{250,525}},{1,{24,24},{800,200}},{1,{24,24},{875,475}},{2,{24,24},{100,325}},{1,{24,24},{275,975}},{1,{24,24},{325,800}},{1,{24,24},{325,975}},{2,{24,24},{150,275}},{1,{24,24},{175,250}},{1,{24,24},{875,250}},{1,{24,24},{850,275}},{1,{24,24},{950,175}},{1,{24,24},{975,150}},{1,{24,24},{125,975}},{1,{24,24},{550,650}},{1,{24,24},{125,700}},{1,{24,24},{850,725}},{1,{24,24},{25,750}},{1,{24,24},{0,200}},{1,{24,24},{275,25}},{1,{24,24},{175,475}},{2,{24,24},{125,325}},{1,{24,24},{225,450}},{1,{24,24},{275,825}},{1,{24,24},{175,450}},{2,{24,24},{25,225}},{1,{24,24},{225,50}},{1,{24,24},{275,900}},{1,{24,24},{300,800}},{1,{24,24},{150,475}},{1,{24,24},{250,300}},{1,{24,24},{450,650}},{1,{24,24},{700,175}},{1,{24,24},{725,825}},{1,{24,24},{225,800}},{1,{24,24},{500,600}},{1,{24,24},{525,575}},{1,{24,24},{400,625}},{1,{24,24},{50,100}},{1,{24,24},{275,500}},{1,{24,24},{125,425}},{1,{24,24},{325,475}},{1,{24,24},{50,775}},{1,{24,24},{600,500}},{1,{24,24},{75,450}},{1,{24,24},{325,125}},{1,{24,24},{875,200}},{1,{24,24},{675,225}},{1,{24,24},{650,400}},{1,{24,24},{75,25}},{1,{24,24},{425,250}},{2,{24,24},{50,350}},{1,{24,24},{625,400}},{1,{24,24},{850,525}},{1,{24,24},{700,325}},{1,{24,24},{100,975}},{1,{24,24},{500,525}},{1,{24,24},{400,800}},{1,{24,24},{475,700}},{1,{24,24},{175,900}},{1,{24,24},{200,875}},{1,{24,24},{500,450}},{1,{24,24},{225,850}},{1,{24,24},{350,150}},{1,{24,24},{425,750}},{1,{24,24},{250,825}},{1,{24,24},{325,750}},{1,{24,24},{350,725}},{1,{24,24},{300,700}},{1,{24,24},{200,125}},{1,{24,24},{400,675}},{1,{24,24},{875,375}},{1,{24,24},{450,600}},{1,{24,24},{475,600}},{1,{24,24},{25,50}},{1,{24,24},{50,925}},{1,{24,24},{425,150}},{1,{24,24},{325,100}},{1,{24,24},{900,575}},{1,{24,24},{875,850}},{1,{24,24},{350,875}},{1,{24,24},{250,50}},{1,{24,24},{275,425}},{2,{24,24},{50,150}},{2,{24,24},{100,450}},{1,{24,24},{900,175}},{1,{24,24},{300,525}},{1,{24,24},{0,900}},{1,{24,24},{175,800}},{1,{24,24},{275,625}},{1,{24,24},{950,125}},{1,{24,24},{475,850}},{1,{24,24},{300,175}},{1,{24,24},{250,350}},{1,{24,24},{575,25}},{1,{24,24},{400,325}},{1,{24,24},{750,650}},{1,{24,24},{700,50}},{1,{24,24},{25,675}},{1,{24,24},{325,725}},{1,{24,24},{650,450}},{1,{24,24},{825,525}},{1,{24,24},{550,500}},{1,{24,24},{675,425}},{1,{24,24},{525,525}},{1,{24,24},{0,25}},{1,{24,24},{700,350}},{1,{24,24},{800,250}},{1,{24,24},{275,850}},{1,{24,24},{850,200}},{1,{24,24},{875,175}},{1,{24,24},{925,125}},{1,{24,24},{500,300}},{1,{24,24},{300,0}},{1,{24,24},{875,50}},{1,{24,24},{900,850}},{1,{24,24},{50,975}},{1,{24,24},{150,375}},{1,{24,24},{75,950}},{1,{24,24},{125,900}},{1,{24,24},{150,275}},{1,{24,24},{150,875}},{1,{24,24},{175,850}},{1,{24,24},{200,825}},{1,{24,24},{775,175}},{1,{24,24},{775,350}},{1,{24,24},{450,575}},{1,{24,24},{525,500}},{1,{24,24},{550,475}},{1,{24,24},{300,225}},{1,{24,24},{475,150}},{1,{24,24},{75,800}},{1,{24,24},{275,325}},{1,{24,24},{250,425}},{1,{24,24},{675,50}},{2,{24,24},{325,75}},{2,{24,24},{225,0}},{1,{24,24},{950,150}},{1,{24,24},{725,300}},{1,{24,24},{175,650}},{1,{24,24},{75,675}},{1,{24,24},{300,100}},{1,{24,24},{175,950}},{1,{24,24},{650,125}},{1,{24,24},{850,175}},{1,{24,24},{125,450}},{1,{24,24},{175,825}},{1,{24,24},{325,150}},{1,{24,24},{925,100}},{1,{24,24},{125,350}},{1,{24,24},{975,50}},{1,{24,24},{225,300}},{1,{24,24},{275,300}},{2,{24,24},{150,100}},{1,{24,24},{150,850}},{1,{24,24},{900,125}},{2,{24,24},{450,50}},{2,{24,24},{0,25}},{1,{24,24},{200,625}},{1,{24,24},{950,500}},{1,{24,24},{350,650}},{1,{24,24},{375,625}},{1,{24,24},{425,575}},{1,{24,24},{450,550}},{1,{24,24},{475,525}},{1,{24,24},{50,850}},{1,{24,24},{225,250}},{1,{24,24},{0,775}},{1,{24,24},{550,450}},{1,{24,24},{625,375}},{1,{24,24},{675,325}},{1,{24,24},{900,650}},{1,{24,24},{325,925}},{1,{24,24},{350,475}},{1,{24,24},{750,250}},{1,{24,24},{125,650}},{1,{24,24},{175,200}},{1,{24,24},{450,675}},{1,{24,24},{200,300}},{1,{24,24},{350,25}},{1,{24,24},{950,350}},{1,{24,24},{975,25}},{1,{24,24},{150,425}},{1,{24,24},{100,875}},{1,{24,24},{550,350}},{1,{24,24},{350,600}},{1,{24,24},{300,675}},{1,{24,24},{225,750}},{1,{24,24},{450,525}},{1,{24,24},{650,325}},{1,{24,24},{900,625}},{1,{24,24},{175,500}},{1,{24,24},{200,600}},{1,{24,24},{725,125}},{1,{24,24},{250,400}},{1,{24,24},{175,575}},{1,{24,24},{575,225}},{1,{24,24},{75,275}},{1,{24,24},{300,600}},{1,{24,24},{775,600}},{1,{24,24},{875,100}},{1,{24,24},{925,50}},{1,{24,24},{950,25}},{1,{24,24},{350,325}},{1,{24,24},{900,0}},{1,{24,24},{650,175}},{1,{24,24},{975,0}},{1,{24,24},{100,150}},{1,{24,24},{0,575}},{1,{24,24},{50,900}},{1,{24,24},{75,875}},{1,{24,24},{700,600}},{1,{24,24},{250,100}},{1,{24,24},{225,725}},{1,{24,24},{75,850}},{1,{24,24},{750,50}},{1,{24,24},{250,700}},{1,{24,24},{525,125}},{1,{24,24},{975,950}},{1,{24,24},{875,750}},{1,{24,24},{775,725}},{1,{24,24},{600,350}},{1,{24,24},{625,325}},{1,{24,24},{850,100}},{1,{24,24},{0,925}},{1,{24,24},{25,900}},{1,{24,24},{125,800}},{1,{24,24},{25,600}},{1,{24,24},{175,750}},{1,{24,24},{275,250}},{1,{24,24},{200,725}},{1,{24,24},{575,575}},{1,{24,24},{425,500}},{2,{24,24},{0,350}},{1,{24,24},{500,425}},{1,{24,24},{800,150}},{1,{24,24},{750,450}},{2,{24,24},{25,350}},{2,{24,24},{150,350}},{1,{24,24},{825,100}},{1,{24,24},{0,125}},{1,{24,24},{25,875}},{1,{24,24},{100,800}},{1,{24,24},{425,900}},{2,{24,24},{150,225}},{1,{24,24},{225,350}},{1,{24,24},{225,675}},{1,{24,24},{325,575}},{1,{24,24},{625,350}},{1,{24,24},{100,350}},{1,{24,24},{325,0}},{1,{24,24},{925,900}},{1,{24,24},{575,150}},{1,{24,24},{25,325}},{1,{24,24},{125,725}},{1,{24,24},{425,475}},{1,{24,24},{475,425}},{1,{24,24},{275,700}},{1,{24,24},{575,325}},{1,{24,24},{0,500}},{1,{24,24},{700,200}},{1,{24,24},{700,25}},{1,{24,24},{175,700}},{1,{24,24},{750,275}},{1,{24,24},{925,675}},{1,{24,24},{50,825}},{1,{24,24},{25,850}},{1,{24,24},{275,600}},{1,{24,24},{225,550}},{1,{24,24},{500,225}},{2,{24,24},{125,425}},{1,{24,24},{825,225}},{1,{24,24},{275,725}},{2,{24,24},{75,300}},{1,{24,24},{875,0}},{1,{24,24},{75,775}},{1,{24,24},{675,750}},{1,{24,24},{300,550}},{1,{24,24},{150,175}},{1,{24,24},{625,500}},{1,{24,24},{950,975}},{1,{24,24},{675,550}},{1,{24,24},{725,275}},{1,{24,24},{775,75}},{1,{24,24},{475,225}},{1,{24,24},{525,250}},{1,{24,24},{100,725}},{2,{24,24},{350,125}},{1,{24,24},{425,650}},{1,{24,24},{625,200}},{1,{24,24},{725,100}},{1,{24,24},{750,725}},{1,{24,24},{250,450}},{1,{24,24},{225,525}},{1,{24,24},{150,650}},{1,{24,24},{725,0}},{1,{24,24},{125,0}},{1,{24,24},{175,625}},{1,{24,24},{225,575}},{1,{24,24},{375,375}},{1,{24,24},{0,725}},{1,{24,24},{700,500}},{1,{24,24},{600,200}},{1,{24,24},{575,550}},{1,{24,24},{700,550}},{1,{24,24},{600,50}},{1,{24,24},{825,475}},{1,{24,24},{525,0}},{1,{24,24},{575,525}},{1,{24,24},{400,375}},{1,{24,24},{425,350}},{1,{24,24},{200,575}},{1,{24,24},{625,150}},{1,{24,24},{350,375}},{1,{24,24},{675,100}},{1,{24,24},{700,75}},{1,{24,24},{125,225}},{1,{24,24},{750,25}},{1,{24,24},{525,850}},{1,{24,24},{50,700}},{1,{24,24},{25,125}},{1,{24,24},{550,75}},{1,{24,24},{775,125}},{1,{24,24},{750,225}},{1,{24,24},{250,500}},{1,{24,24},{250,550}},{1,{24,24},{250,175}},{1,{24,24},{375,550}},{1,{24,24},{25,700}},{1,{24,24},{125,600}},{1,{24,24},{75,75}},{1,{24,24},{375,450}},{1,{24,24},{425,300}},{1,{24,24},{75,725}},{1,{24,24},{200,250}},{1,{24,24},{350,350}},{1,{24,24},{25,650}},{1,{24,24},{500,0}},{1,{24,24},{25,925}},{1,{24,24},{500,175}},{1,{24,24},{575,800}},{1,{24,24},{650,550}},{1,{24,24},{175,925}},{1,{24,24},{425,225}},{1,{24,24},{125,375}},{1,{24,24},{550,750}},{1,{24,24},{750,825}},{1,{24,24},{550,100}},{2,{24,24},{350,0}},{1,{24,24},{125,500}},{1,{24,24},{50,550}},{1,{24,24},{975,975}},{1,{24,24},{425,200}},{1,{24,24},{450,175}},{1,{24,24},{625,0}},{1,{24,24},{350,275}},{1,{24,24},{825,350}},{2,{24,24},{325,50}},{1,{24,24},{75,175}},{1,{24,24},{100,675}},{1,{24,24},{100,475}},{1,{24,24},{50,225}},{1,{24,24},{525,550}},{1,{24,24},{600,675}},{1,{24,24},{375,50}},{1,{24,24},{425,675}},{1,{24,24},{500,50}},{2,{24,24},{75,150}},{1,{24,24},{325,200}},{1,{24,24},{600,175}},{1,{24,24},{150,350}},{1,{24,24},{400,100}},{1,{24,24},{0,475}},{1,{24,24},{425,625}},{1,{24,24},{900,225}},{1,{24,24},{475,800}},{1,{24,24},{200,175}},{2,{24,24},{200,250}},{1,{24,24},{225,75}},{1,{24,24},{150,75}}}}}
local iconIndices: { string } = icons[1]
local idIndices: { string } = icons[2]
local iconRegistry: { [number]: { number | { number } } } = icons[3]

local fontCodepoints = {["align-vertical-distribute-center"]=57372,["chevron-down"]=57695,["list-restart"]=58320,["table-cells-split"]=58966,gavel=58113,["dna-off"]=57915,["refresh-ccw-dot"]=58661,venus=59123,bean=57493,["circle-question-mark"]=57752,["folder-code"]=58065,bolt=57531,heater=58200,feather=57976,["align-horizontal-distribute-center"]=57362,["grip-vertical"]=58157,["pill-bottle"]=58591,["person-standing"]=58571,["badge-swiss-franc"]=57467,["between-horizontal-end"]=57510,["file-braces-corner"]=57985,["rotate-cw"]=58689,["house-plus"]=58214,["bus-front"]=57603,["shield-ellipsis"]=58768,["between-vertical-end"]=57512,["globe-lock"]=58142,tags=58977,["concierge-bell"]=57838,["bookmark-minus"]=57563,["plant-pot"]=58599,["file-down"]=57998,["picture-in-picture"]=58584,["messages-square"]=58417,scissors=58730,["file-check-corner"]=57991,["phone-call"]=58575,anchor=57384,["hand-helping"]=58168,["text-wrap"]=59001,birdhouse=57520,["wifi-off"]=59170,["cloud-alert"]=57802,["message-square"]=58399,["cloud-download"]=57806,["folder-plus"]=58081,["cctv-off"]=57660,["notebook-dot"]=58498,["mirror-round"]=58435,["user-round"]=59096,pointer=58611,["between-horizontal-start"]=57511,["chevrons-up-down"]=57709,brush=57593,["message-circle-more"]=58392,parentheses=58553,["book-up-2"]=57558,flame=58047,["chevrons-up"]=57708,["square-dashed"]=58866,["square-mouse-pointer"]=58887,superscript=58956,signal=58796,["wifi-cog"]=59167,hexagon=58202,["navigation-2-off"]=58490,["eye-off"]=57964,["arrows-up-from-line"]=57438,["file-code-corner"]=57994,["square-centerline-dashed-horizontal"]=58856,["panels-right-bottom"]=58548,scaling=58717,hash=58177,["arrow-left-from-line"]=57418,ship=58778,["ticket-percent"]=59012,["calendar-clock"]=57616,x=59182,["non-binary"]=58496,voicemail=59133,presentation=58618,["tree-palm"]=59047,badge=57452,["captions-off"]=57642,["align-vertical-justify-center"]=57375,download=57927,["mouse-right"]=58467,["text-align-justify-start"]=59208,["lens-convex"]=58286,["shrimp-off"]=58791,focus=58056,["diamond-percent"]=57899,["arrow-big-up"]=57402,["volume-x"]=59139,["mouse-pointer-click"]=58466,["face-slightly-smiling-plus"]=57971,["hard-drive"]=58173,["grid-2x2-x"]=58152,["package-minus"]=58518,cloud=57801,pipette=58594,["corner-left-down"]=57857,["badge-cent"]=57454,["cloud-lightning"]=57810,["user-round-pen"]=59103,["arrow-left-to-line"]=57420,["book-open-text"]=57552,["monitor-cloud"]=58438,["parking-meter"]=58555,cat=57658,["heart-handshake"]=58194,dam=57881,trees=59049,ham=58160,["circle-pause"]=57745,["chess-king"]=57690,["bean-off"]=57494,["clef-alto"]=57764,["separator-horizontal"]=58747,ambulance=57380,["globe-code"]=58141,citrus=57762,["phone-missed"]=58578,["calendar-off"]=57623,["chart-column"]=57668,["battery-medium"]=57489,["square-minus"]=58886,["star-check"]=58925,["decimals-arrow-left"]=57892,["folder-output"]=58079,menu=58384,["bangladeshi-taka"]=57475,["image-down"]=58222,terminal=58988,["building-complex-plus"]=57601,["circle-dot-dashed"]=57734,medal=58380,["cake-slice"]=57607,["git-graph"]=58128,armchair=57395,tickets=59016,["qr-code"]=58627,copy=57847,goal=58145,["book-bookmark"]=57539,["trending-down"]=59050,["creative-commons"]=57864,["layers-arrow-down"]=58269,["ev-charger"]=57958,["user-star"]=59109,road=58677,nfc=58495,["align-center-horizontal"]=57358,["text-align-justify-end"]=59207,car=57643,["notebook-tabs"]=58500,ear=57938,videotape=59129,["sun-moon"]=58952,["chart-scatter"]=57682,podium=58610,toolbox=59026,calendar=57609,["calendar-cog"]=57617,["gallery-horizontal"]=58102,["clipboard-x"]=57778,["list-sort-ascending"]=58321,["book-open"]=57550,["circle-pile"]=57747,["rectangle-ellipsis"]=58652,["badge-plus"]=57463,["badge-info"]=57459,["file-headphone"]=58000,["bow-arrow"]=57572,["clipboard-pen-line"]=57775,["user-round-key"]=59101,["folder-search"]=58083,["utensils-crossed"]=59114,["arrow-up"]=57425,["arrow-up-from-dot"]=57430,["align-vertical-justify-start"]=57377,["layers-minus"]=58271,pause=58557,shrub=58793,flag=58043,["biceps-flexed"]=57514,["align-horizontal-distribute-end"]=57363,donut=57920,["calendar-plus-2"]=57625,["move-vertical"]=58483,["file-pen-line"]=58011,["badge-russian-ruble"]=57466,radius=58637,pilcrow=58587,["corner-left-up"]=57858,["georgian-lari"]=58115,cable=57604,["book-user"]=57559,["square-arrow-down"]=58839,["circle-plus"]=57749,view=59130,cctv=57659,["circle-arrow-left"]=57716,["square-off"]=58888,["octagon-alert"]=58507,["panel-bottom-dashed"]=58531,["book-a"]=57536,["align-end-vertical"]=57361,["thumbs-up"]=59007,globe=58139,rabbit=58629,["layers-plus"]=58272,["door-stairwell"]=57925,["banknote-arrow-down"]=57477,["message-square-off"]=58408,["dice-4"]=57904,["message-circle-x"]=58398,["folder-x"]=58089,["message-circle-warning"]=58397,map=58358,move=58470,["zoom-out"]=59200,["zoom-in"]=59199,["arrow-up-left"]=57432,award=57447,["zodiac-virgo"]=59198,["layout-panel-top"]=58280,["file-check"]=57990,["list-music"]=58317,["arrow-down-wide-narrow"]=57415,["unfold-horizontal"]=59077,["lens-concave"]=58285,["zodiac-pisces"]=59194,stone=58942,motorbike=58456,["music-4"]=58487,["wind-arrow-up"]=59209,["shield-x"]=58777,["file-volume"]=58031,["disc-3"]=57911,["file-signal"]=58019,["columns-4"]=57832,["archive-x"]=57394,["zodiac-libra"]=59192,["square-dashed-kanban"]=58869,["mouse-pointer-2"]=58463,["clock-arrow-up"]=57796,["clock-fading"]=57798,["pencil-sparkles"]=58568,["zodiac-leo"]=59191,vegan=59121,["star-plus"]=58929,["zodiac-gemini"]=59190,["clef-bass"]=57765,["message-circle-plus"]=58394,popsicle=58614,["credit-card-plus"]=57868,["square-chevron-left"]=58862,["fast-forward"]=57974,["user-pen"]=59094,["chess-knight"]=57691,["wifi-pen"]=59171,files=58034,["send-to-back"]=58746,["alarm-clock"]=57352,["zodiac-aries"]=59187,["zodiac-aquarius"]=59186,receipt=58641,wifi=59166,["shopping-basket"]=58783,send=58744,["x-line-top"]=59183,["solar-panel"]=58819,["shelving-unit"]=58761,worm=59179,workflow=59178,["wine-off"]=59177,["germ-off"]=58117,["brush-cleaning"]=57594,["skip-back"]=58805,wine=59176,["book-audio"]=57538,["wind-arrow-down"]=59175,["file-scan"]=58016,cupcake=57878,["midi-port"]=58427,["message-square-dashed"]=58402,["tic-tac-toe"]=59008,euro=57957,["chevrons-left"]=57703,["wifi-sync"]=59172,umbrella=59071,["skip-forward"]=58806,["clipboard-copy"]=57770,["map-pin-off"]=58366,["arrow-up-from-line"]=57431,["circle-chevron-up"]=57728,magnet=58343,["wifi-high"]=59168,["circle-small"]=57755,["align-vertical-space-between"]=57379,["lamp-desk"]=58253,["circle-arrow-up"]=57722,zap=59184,beaker=57492,["sun-dim"]=58950,whistle=59164,["wheat-off"]=59163,paintbrush=58525,wheat=59162,broccoli=57590,["weight-tilde"]=59161,weight=59160,["chevron-up"]=57700,["send-horizontal"]=58745,["flask-conical-off"]=58052,["pen-tool"]=58563,["database-check"]=57886,["webcam-off"]=59157,form=58093,["pencil-ruler"]=58567,dna=57914,["arrow-big-down-dash"]=57397,["chart-area"]=57661,["bug-off"]=57597,webcam=59156,waypoints=59155,["card-sim"]=57648,["waves-vertical"]=59154,["waves-ladder"]=59153,["map-pin-search"]=58370,["waves-horizontal"]=59152,["eye-dashed"]=57963,save=58709,ellipse=57947,["spell-check"]=58827,["waves-arrow-down"]=59150,watch=59149,popcorn=58613,blocks=57525,["washing-machine"]=59148,["layer-arrow-up"]=58266,microchip=58424,heart=58192,["badge-minus"]=57461,["cloud-sun"]=57817,circle=57713,["shield-alert"]=58763,["wand-sparkles"]=59146,utensils=59113,["map-minus"]=58359,wallpaper=59144,["wallet-minimal"]=59143,["separator-vertical"]=58748,["wallet-cards"]=59142,wallet=59141,["scan-square"]=58727,ampersands=57382,vote=59140,["user-search"]=59107,["volume-off"]=59138,fence=57977,["rows-3"]=58697,["square-user-round"]=58914,["volume-1"]=59136,volume=59135,sunrise=58954,strikethrough=58946,["calendar-days"]=57618,["folder-bookmark"]=58061,volleyball=59134,["banknote-arrow-up"]=57478,["layout-arrow-right"]=58274,["clock-arrow-right"]=57795,["dollar-sign"]=57918,["message-square-quote"]=58410,virus=59131,tag=58974,video=59127,["list-minus"]=58316,["cloud-hail"]=57809,["package-plus"]=58520,["eye-closed"]=57962,["app-window-mac"]=57390,vibrate=59125,ellipsis=57948,["copy-check"]=57848,["venus-and-mars"]=59124,satellite=58706,["bookmark-plus"]=57565,pentagon=58569,["folder-key"]=58074,coffee=57826,["circle-power"]=57751,logs=58340,hourglass=58208,["tickets-plane"]=59017,["folder-git"]=58069,["vector-polygon"]=59119,bomb=57532,["layers-2"]=58268,["battery-full"]=57487,vault=59118,["line-dot-bottom-vertical"]=58295,["chart-gantt"]=57673,["folder-tree"]=58087,command=57834,["badge-dollar-sign"]=57456,["align-start-vertical"]=57371,["briefcase-conveyor-belt"]=57586,["message-circle-question-mark"]=58395,["badge-x"]=57469,["bluetooth-off"]=57528,van=59116,["square-square"]=58907,cannabis=57639,["equal-approximately-not"]=57953,book=57535,["grip-horizontal"]=58156,["circle-minus"]=57741,["audio-waveform"]=57446,["moon-star"]=58452,["arrow-down-narrow-wide"]=57410,["maximize-2"]=58379,["database-backup"]=57885,wand=59145,["receipt-turkish-lira"]=58650,["users-round"]=59112,["calendar-minus-2"]=57622,["copy-minus"]=57849,users=59111,["folder-input"]=58072,["book-image"]=57546,["user-x"]=59110,["mouse-left"]=58460,["tag-plus"]=58975,shirt=58781,percent=58570,["server-off"]=58752,["move-up"]=58480,["user-round-x"]=59106,["user-round-search"]=59105,["plug-2"]=58606,crosshair=57874,["chess-rook"]=57694,brackets=57576,["calendar-heart"]=57620,["list-ordered"]=58318,["image-plus"]=58226,["star-x"]=58930,["mic-off"]=58421,["user-round-group"]=59100,["arrow-big-left"]=57398,["square-split-horizontal"]=58905,["user-round-cog"]=59099,["user-round-check"]=59098,clover=57822,["sun-snow"]=58953,sofa=58818,["user-round-arrow-left"]=59097,computer=57837,["funnel-x"]=58100,["user-minus"]=59093,["clock-2"]=57784,["calendar-fold"]=57619,["fish-off"]=58039,baby=57450,["database-x"]=57890,["fold-vertical"]=58058,["user-lock"]=59092,hop=58204,["face-angry"]=57965,["user-key"]=59091,cigarette=57711,["calendar-chevrons-right"]=57615,["user-group"]=59090,["user-cog"]=59089,["diamond-plus"]=57900,["server-cog"]=58750,["file-chart-column"]=57986,["triangle-dashed"]=59055,["git-pull-request-closed"]=58133,["badge-check"]=57455,user=59087,["usb-c-port"]=59086,["layers-arrow-up"]=58270,["plug-zap"]=58607,["heading-4"]=58186,["chess-queen"]=57693,["graduation-cap"]=58147,["grid-3x2"]=58153,["zodiac-sagittarius"]=59195,["square-dashed-x-corner"]=58875,["square-dashed-bottom-code"]=58868,["clock-7"]=57789,["ethernet-port"]=57956,["scan-text"]=58728,upload=59084,["shower-head"]=58788,["equal-not"]=57954,unplug=59083,["move-down"]=58474,["clock-arrow-down"]=57793,["ticket-slash"]=59014,ruler=58700,locate=58331,unlink=59081,["circle-user-round"]=57759,university=59080,ungroup=59079,["list-filter"]=58312,["map-pin-check"]=58361,["egg-off"]=57945,["unfold-vertical"]=59078,cog=57827,dog=57917,["ice-cream-bowl"]=58217,swords=58961,spotlight=58834,["panel-right-dashed"]=58540,["undo-2"]=59075,["paper-bag"]=58550,["truck-electric"]=59061,undo=59074,["check-line"]=57686,underline=59073,bubbles=57595,bot=57568,["chart-bar-increasing"]=57665,["umbrella-off"]=59072,["playing-card"]=58602,["air-vent"]=57350,["type-outline"]=59070,dot=57926,["flask-round"]=58053,mouth=58468,["armenian-dram"]=59201,["clipboard-paste"]=57773,["chevron-last"]=57697,["book-heart"]=57545,paperclip=58551,["circle-parking"]=57743,["globe-check"]=58140,["cloud-check"]=57804,["panel-left"]=58533,["circle-chevron-right"]=57727,["case-lower"]=57652,fan=57973,["squares-unite"]=58919,["arrow-down-up"]=57414,["git-fork"]=58127,forward=58094,["brain-circuit"]=57578,["between-vertical-start"]=57513,database=57882,["panel-right"]=58538,["fingerprint-pattern"]=58036,turntable=59064,["turkish-lira"]=59063,["log-out"]=58339,["git-branch-plus"]=58122,["clipboard-minus"]=57772,["file-text"]=58025,["tube-lotion"]=59062,truck=59060,trophy=59059,["table-rows-split"]=58970,["milk-off"]=58430,["tv-minimal"]=59067,["cloud-upload"]=57820,banknote=57476,["triangles-centerline-dashed-horizontal"]=59057,["message-circle-dashed-check"]=58390,drumstick=57936,["folder-closed"]=58064,["calendar-search"]=57627,["triangle-alert"]=59054,["line-dot-top-vertical"]=58298,["bell-ring"]=57509,["circle-chevron-left"]=57726,triangle=59053,["arrow-down"]=57404,["arrow-up-down"]=57429,["folder-dot"]=58067,["tree-deciduous"]=59046,["trending-up"]=59051,["whole-word"]=59165,monitor=58436,["disc-2"]=57910,["trending-up-down"]=59052,["square-asterisk"]=58853,["user-shield"]=59108,transgender=59043,["tv-minimal-play"]=59068,["circle-stop"]=57757,["align-vertical-space-around"]=57378,["chess-bishop"]=57689,["train-front-tunnel"]=59040,["train-front"]=59039,["arrow-big-down"]=57396,["circle-parking-off"]=57744,["calendar-x-2"]=57630,["user-plus"]=59095,["move-diagonal-2"]=58473,bandage=57474,["gallery-horizontal-end"]=58103,["panel-top-dashed"]=58545,["traffic-cone"]=59037,tractor=59036,["tram-front"]=59042,["tower-control"]=59034,plug=58605,["touchpad-off"]=59032,["audio-lines"]=57443,touchpad=59031,torus=59030,tornado=59029,["toothbrush-sparkles"]=59028,rocket=58680,toothbrush=59027,["ear-off"]=57939,["tool-case"]=59025,["save-check"]=58711,toilet=59024,["squares-exclude"]=58916,printer=58619,["megaphone-off"]=58382,["toggle-left"]=59022,["arrow-big-right"]=57400,section=58743,["file-clock"]=57992,["timer-reset"]=59021,["toy-brick"]=59035,["square-chevron-down"]=58861,["dice-1"]=57901,drill=57930,["app-window"]=57389,["robot-vacuum"]=58679,["hand-metal"]=58169,timer=59019,["spell-check-2"]=58828,timeline=59018,["ticket-x"]=59015,["list-plus"]=58319,["sport-shoe"]=58833,["rotate-ccw-key"]=58687,["ticket-minus"]=59011,["chart-pie"]=57681,replace=58671,["message-circle-off"]=58393,["copy-slash"]=57851,wind=59174,["move-down-left"]=58475,["layout-panel-left"]=58279,["thermometer-sun"]=59005,["circle-percent"]=57746,["thermometer-snowflake"]=59004,["circle-arrow-out-down-right"]=57718,["square-x"]=58915,italic=58236,["chart-column-increasing"]=57671,thermometer=59003,["step-forward"]=58932,theater=59002,["a-arrow-down"]=57344,["broom-sparkles"]=57592,sticker=58934,["lock-keyhole-open"]=58336,["text-quote"]=58999,newspaper=58494,["text-cursor-input"]=58997,["text-cursor"]=58996,["heart-pulse"]=58198,import=58230,["badge-turkish-lira"]=57468,["square-terminal"]=58911,["file-music"]=58008,["text-align-justify-center"]=59206,beef=57498,faucet=57975,["file-user"]=58029,["text-align-justify"]=58994,["square-radical"]=58899,["text-align-end"]=58993,["image-upscale"]=58228,["book-type"]=57556,["text-align-center"]=58992,["signpost-big"]=58803,["test-tubes"]=58991,cloudy=57821,["test-tube-diagonal"]=58990,["rugby-ball"]=59205,["brick-wall-fire"]=57581,["navigation-off"]=58491,["arrow-left"]=57417,["car-taxi-front"]=57646,["square-scissors"]=58901,["mouth-off"]=58469,["chevrons-right-left"]=57707,tent=58986,telescope=58985,["house-wifi"]=58215,tangent=58983,["saudi-riyal"]=58708,leaf=58282,["square-dimensions"]=58876,["face-slightly-smiling"]=57970,["align-end-horizontal"]=57360,["layer-arrow-down"]=58265,equal=57951,megaphone=58381,["calendar-x"]=57629,["tally-3"]=58980,["table-of-contents"]=58968,egg=57943,["tally-1"]=58978,["rotate-cw-clock"]=58690,["ship-cargo"]=58779,["circle-pound-sterling"]=57750,["video-off"]=59128,["japanese-yen"]=58240,tablets=58973,["tablet-smartphone"]=58972,["refresh-cw-off"]=58663,library=58288,["file-terminal"]=58024,["circle-chevron-down"]=57725,accessibility=57347,["table-properties"]=58969,["square-library"]=58883,amphora=57383,["hourglass-cog"]=58209,["tally-2"]=58979,["table-columns-split"]=58967,["table-cells-merge"]=58965,["building-complex"]=57600,["table-2"]=58964,sheet=58759,["circle-check-big"]=57724,table=58963,syringe=58962,["map-pinned"]=58373,["corner-down-left"]=57855,["circuit-board"]=57761,["power-off"]=58617,["switch-camera"]=58959,["swiss-franc"]=58958,["shield-lock"]=58771,["folder-open-dot"]=58078,["book-dashed"]=57542,sunset=58955,["sun-medium"]=58951,bluetooth=57526,["tree-pine"]=59048,["receipt-indian-rupee"]=58644,["rotate-ccw-clock"]=58686,["mic-audio-lines"]=58420,subscript=58947,["stretch-vertical"]=58945,["stretch-horizontal"]=58944,["can-soda"]=57635,["flask-conical"]=58051,hotel=58207,funnel=58098,["square-star"]=58909,["folder-sync"]=58086,["monitor-pc"]=58444,["zodiac-ophiuchus"]=59193,headset=58191,["sticky-note-x"]=58940,["arrow-up-narrow-wide"]=57433,["fishing-hook"]=58041,["chart-no-axes-column-increasing"]=57678,["equal-approximately"]=57952,["gap-horizontal"]=58110,frame=58095,["calendar-arrow-down"]=57611,["clock-12"]=57783,["star-minus"]=58927,["sticky-note-check"]=58936,["sticky-note"]=58935,images=58229,lollipop=58341,["book-text"]=57555,stethoscope=58933,["lamp-floor"]=58254,["file-plus-corner"]=58014,image=58221,["step-back"]=58931,["badge-euro"]=57457,bike=57515,angle=57385,["star-off"]=58928,refrigerator=58664,star=58924,stamp=58923,squirrel=58922,["file-video-camera"]=58030,option=58512,["banknote-check"]=57479,["scroll-text"]=58736,["server-plus"]=58753,squircle=58920,["search-alert"]=58738,["repeat"]=58667,["toggle-right"]=59023,["square-user"]=58913,["ferris-wheel"]=57978,["camera-off"]=57633,["square-text"]=58912,["case-sensitive"]=57653,["square-stack"]=58908,["square-split-vertical"]=58906,["soap-dispenser-droplet"]=58817,group=58158,["square-slash"]=58903,battery=57485,rewind=58675,["tent-tree"]=58987,["square-round-corner"]=58900,["rectangle-horizontal"]=58654,["iv-bag"]=58239,["square-plus"]=58897,["square-play"]=58896,bitcoin=57521,["square-pilcrow"]=58895,["battery-plus"]=57490,["database-search"]=57889,["square-pi"]=58894,["file-diff"]=57996,["square-percent"]=58893,["message-square-lock"]=58406,["square-pause"]=58891,["spline-pointer"]=58830,ligature=58291,["axis-3d"]=57449,["square-parking"]=58889,piano=58582,binoculars=57517,["square-m"]=58884,["square-kanban"]=58882,["square-function"]=58881,rose=58683,["land-plot"]=58257,["mail-minus"]=58348,["square-equal"]=58879,["square-dot"]=58878,["square-divide"]=58877,["nut-off"]=58505,["clipboard-pen"]=57774,["bottle-wine"]=57571,["alarm-clock-off"]=57355,["shield-question-mark"]=58775,list=58304,["monitor-pause"]=58443,["square-arrow-right"]=58847,dome=57919,["badge-pound-sterling"]=57464,["bookmark-check"]=57562,["sliders-horizontal"]=58810,["wrench-off"]=59181,["square-dashed-bottom"]=58867,["a-arrow-up"]=57345,["clock-check"]=57797,["square-code"]=58865,["square-chevron-up"]=58864,["vibrate-off"]=59126,["face-grinning"]=57967,["zodiac-cancer"]=59188,ratio=58640,["file-code"]=57993,["sliders-vertical"]=58811,["carton-off"]=57651,["credit-card-reader"]=57869,["square-chart-gantt"]=58858,["cassette-tape"]=57655,["battery-low"]=57488,["square-centerline-dashed-vertical"]=58857,["square-bottom-dashed-scissors"]=58855,signpost=58802,["square-bookmark"]=58854,["calendar-arrow-up"]=57612,landmark=58258,["fish-symbol"]=58040,["trash-off"]=59045,loader=58328,bold=57530,["dice-2"]=57902,["file-type"]=58026,["clipboard-clock"]=57769,beer=57500,lectern=58284,["square-arrow-up-right"]=58852,router=58695,["phone-incoming"]=58577,binary=57516,["move-diagonal"]=58472,["square-arrow-right-exit"]=58849,["door-closed"]=57921,["square-arrow-right-enter"]=58848,["layout-template"]=58281,["square-arrow-out-up-right"]=58846,["square-arrow-out-up-left"]=58845,["monitor-off"]=58442,["bookmark-off"]=57564,["hand-heart"]=58167,["square-arrow-out-down-left"]=58843,["scan-qr-code"]=58725,["message-square-check"]=58400,["search-x"]=58742,["square-arrow-down-right"]=58841,["gamepad-directional"]=58109,brain=57577,["monitor-up"]=58449,square=58837,sprout=58836,key=58244,["clock-11"]=57782,["spray-can"]=58835,["ticket-plus"]=59013,["arrow-up-0-1"]=57426,["bell-electric"]=57505,["shield-keyhole"]=58770,heading=58182,["book-open-check"]=57551,["panel-top-close"]=58544,["lasso-select"]=58264,["screen-share-off"]=58734,caravan=57647,speech=58826,speaker=58825,bus=57602,sparkles=58824,["audio-lines-x"]=57445,["chart-no-axes-gantt"]=57680,["file-spreadsheet"]=58021,sparkle=58823,["clipboard-list"]=57771,spade=58822,["contact-round"]=57842,["file-play"]=58012,["keyboard-off"]=58249,soup=58820,["file-badge"]=57982,["battery-warning"]=57491,["mail-question-mark"]=58352,["arrow-down-from-line"]=57408,briefcase=57584,biohazard=57518,["rectangle-circle"]=58651,braces=57575,["scale-3d"]=58716,["panel-top-bottom-dashed"]=58543,["mail-x"]=58355,["square-dashed-mouse-pointer"]=58870,["square-sparkles"]=58904,["lock-open"]=58337,snowflake=58816,pizza=58595,["list-indent-decrease"]=58314,["arrow-up-wide-narrow"]=57436,snail=58815,["clock-5"]=57787,["smartphone-nfc"]=58814,["rotate-ccw"]=58685,["align-horizontal-justify-center"]=57365,["chevrons-down"]=57701,antenna=57386,["memory-stick"]=58383,["scan-eye"]=58721,smartphone=58812,["square-check"]=58859,["heart-plus"]=58197,["door-closed-cog"]=59202,["map-pin-minus-inside"]=58365,["git-merge"]=58129,["gallery-vertical-end"]=58106,["square-dashed-plus"]=58871,["hand-coins"]=58164,["zodiac-capricorn"]=59189,["wifi-low"]=59169,skull=58807,clock=57779,["file-pen"]=58010,["git-compare-arrows"]=58126,["cloud-sun-rain"]=57818,["align-horizontal-justify-start"]=57367,siren=58804,signature=58801,["signal-zero"]=58800,["calendar-plus"]=57624,["signal-medium"]=58799,["arrow-down-z-a"]=57416,bath=57484,["signal-low"]=58798,["unlink-2"]=59082,sigma=58795,["shopping-cart-minus"]=58785,["folder-check"]=58062,shuffle=58794,["book-key"]=57547,ribbon=58676,microwave=58426,shrink=58792,["gallery-vertical"]=58105,shrimp=58790,["hard-drive-download"]=58174,["square-dashed-text"]=58872,["map-pin-pen"]=58367,["move-up-left"]=58481,["shopping-cart-plus"]=58786,["folder-heart"]=58071,orbit=58513,["shopping-bag"]=58782,["ship-wheel"]=58780,["arrow-up-a-z"]=57428,["shield-user"]=58776,["square-dashed-top-solid"]=58873,["shield-plus"]=58774,["shield-off"]=58773,["git-pull-request-create"]=58134,["swatch-book"]=58957,["receipt-cent"]=58642,spool=58832,["folder-archive"]=58060,["folder-symlink"]=58085,can=57634,ban=57472,["message-square-x"]=58415,["paint-roller"]=58524,["shield-half"]=58769,archive=57392,["shield-cog-corner"]=58767,["shield-cog"]=58766,["shield-check"]=58765,["circle-slash-2"]=57754,["shield-ban"]=58764,cake=57606,["cloud-rain"]=57814,["chart-bar"]=57662,shield=58762,wrench=59180,shell=58760,gamepad=58107,share=58757,["flag-triangle-right"]=58046,shapes=58756,["settings-2"]=58755,bell=57502,settings=58754,["server-crash"]=58751,["music-3"]=58486,["chart-bar-big"]=57663,["user-check"]=59088,proportions=58624,server=58749,plane=58596,["webhook-off"]=59159,carrot=57649,["square-arrow-left"]=58842,["file-cog"]=57995,["circle-dashed"]=57729,["search-slash"]=58741,["search-code"]=58740,dices=57907,germ=58116,["squares-subtract"]=58918,search=58737,scroll=58735,split=58831,["list-sort-descending"]=58322,["screen-share"]=58733,forklift=58092,lightbulb=58292,["alarm-clock-minus"]=57354,["heart-x"]=58199,eraser=57955,["square-sigma"]=58902,school=58729,["bluetooth-connected"]=57527,["rotate-ccw-square"]=58688,["chart-no-axes-column"]=57676,["cannabis-off"]=57640,["folder-kanban"]=58073,["scan-search"]=58726,["mars-stroke"]=58376,["phone-off"]=58579,["messages-circle"]=58416,["scan-face"]=58722,["file-box"]=57983,["scan-box"]=58720,["paint-bucket"]=58523,["glass-water"]=58137,["scan-barcode"]=58719,glasses=58138,["piggy-bank"]=58586,scan=58718,cuboid=57876,["cloud-off"]=57813,["check-check"]=57685,activity=57348,axe=57448,["plane-takeoff"]=58598,["pin-off"]=58593,["cloud-rain-wind"]=57815,["save-plus"]=58714,gem=58114,["copy-x"]=57852,["file-axis-3d"]=57981,radical=58632,["chart-column-decreasing"]=57670,["save-off"]=58712,["bug-play"]=57598,["align-vertical-distribute-start"]=57374,["file-braces"]=57984,["waves-arrow-up"]=59151,["tally-5"]=58982,["satellite-dish"]=58707,sandwich=58705,salad=58704,["circle-divide"]=57731,sailboat=58703,["rows-2"]=58696,["ruler-dimension-line"]=58701,["life-buoy"]=58290,["external-link"]=57960,["rows-4"]=58698,["volume-2"]=59137,["battery-charging"]=57486,["russian-ruble"]=58702,["square-arrow-up-left"]=58851,["brick-wall-shield"]=57582,footprints=58091,["route-off"]=58694,building=57599,route=58693,["fire-extinguisher"]=58037,["rotate-cw-fading-clock"]=58691,["tag-x"]=58976,["book-alert"]=57537,["link-2"]=58302,astroid=57440,["bell-minus"]=57506,["image-up"]=58227,["closed-caption"]=57800,drum=57935,["arrow-up-z-a"]=57437,sun=58949,["rotate-3d"]=58684,["roller-coaster"]=58682,["file-key"]=58004,["database-arrow-down"]=57883,["robot-arm"]=58678,["scissors-line-dashed"]=58731,layers=58267,reply=58673,["replace-all"]=58672,["ticket-check"]=59010,combine=57833,["repeat-off"]=58670,["repeat-2"]=58669,mountain=58457,mars=58375,["picture-in-picture-2"]=58585,["radio-off"]=58634,["flower-2"]=58055,["repeat-1"]=58668,["squares-intersect"]=58917,["remove-formatting"]=58666,regex=58665,["keyboard-music"]=58248,["star-half"]=58926,["playing-cards-fan"]=58604,["code-xml"]=57825,["pencil-line"]=58565,mails=58357,["brain-cog"]=57579,tablet=58971,["refresh-cw"]=58662,pi=58581,trash=59044,["book-down"]=57543,["hdmi-port"]=58181,trailer=59038,["case-upper"]=57654,["circle-fading-arrow-up"]=57738,["pilcrow-left"]=58588,croissant=57871,redo=58657,["circle-arrow-right"]=57721,barcode=57481,["rectangle-vertical"]=58655,["rectangle-goggles"]=58653,bed=57495,["git-merge-conflict"]=58130,divide=57913,grape=58148,["receipt-swiss-franc"]=58648,["party-popper"]=58556,["file-chart-pie"]=57989,["receipt-russian-ruble"]=58647,["list-indent-increase"]=58315,["dice-6"]=57906,["receipt-japanese-yen"]=58645,blender=57523,["receipt-euro"]=58643,["zap-off"]=59185,["square-check-big"]=58860,rat=58639,rainbow=58638,["octagon-pause"]=58509,["laptop-minimal"]=58261,["radio-receiver"]=58635,radio=58633,["map-pin-minus"]=58364,radiation=58631,["chart-spline"]=57683,["message-square-more"]=58407,radar=58630,["chart-candlestick"]=57667,quote=58628,["arrow-down-a-z"]=57407,pyramid=58626,puzzle=58625,["move-horizontal"]=58477,["file-sliders"]=58020,projector=58623,["square-exclamation-point"]=58880,["cup-soda"]=57877,["printer-check"]=58621,["map-pin-plus"]=58368,sword=58960,power=58616,["pound-sterling"]=58615,earth=57940,slice=58809,["dice-3"]=57903,milk=58429,["mouse-pointer-ban"]=58465,crown=57875,["circle-slash"]=57753,["circle-star"]=57756,["rotate-cw-square"]=58692,atom=57442,["package-x"]=58522,["bed-double"]=57496,["layout-dashboard"]=58275,["circle-dot"]=57733,["file-exclamation-point"]=57999,["hand-fist"]=58165,["message-circle-code"]=58388,["folder-git-2"]=58070,["message-square-code"]=58401,plus=58608,["towel-rack"]=59033,["playing-cards"]=58603,["arrow-big-left-dash"]=57399,["play-off"]=58601,dumbbell=57937,play=58600,["plane-landing"]=58597,houses=58216,scale=58715,pin=58592,flashlight=58049,["panel-top-open"]=58546,pill=58590,mailbox=58356,notebook=58497,["redo-2"]=58658,pickaxe=58583,["square-menu"]=58885,["chevrons-left-right"]=57704,["monitor-smartphone"]=58446,laptop=58260,["scan-line"]=58724,["clock-4"]=57786,["square-arrow-up"]=58850,["book-minus"]=57549,["file-question-mark"]=58015,["phone-forwarded"]=58576,phone=58574,["save-pen"]=58713,["arrow-down-to-line"]=57413,phi=58572,["refresh-ccw"]=58660,["venetian-mask"]=59122,["calendar-check-2"]=57614,["pencil-off"]=58566,spline=58829,["banknote-x"]=57480,["git-pull-request-create-arrow"]=58135,["pen-off"]=58562,["circle-check"]=57723,["pen-line"]=58561,hand=58163,["pc-case"]=58559,["paw-print"]=58558,["bed-single"]=57497,parasol=58552,["timer-off"]=59020,["arrow-big-right-dash"]=57401,["calendar-minus"]=57621,["panels-left-bottom"]=58547,["panel-top"]=58542,backpack=57451,["panel-right-open"]=58541,["panel-right-close"]=58539,["panel-left-right-dashed"]=58537,["panel-left-open"]=58536,["mic-signal"]=58422,["arrow-down-right"]=57411,["panel-left-dashed"]=58535,letters=58287,["wifi-zero"]=59173,eject=57946,["panel-bottom-close"]=58530,["panel-bottom"]=58529,["layout-grid-circles"]=59204,["image-off"]=58224,panda=58528,["move-right"]=58479,["paintbrush-vertical"]=58526,["package-search"]=58521,["square-chevron-right"]=58863,["mail-search"]=58353,["package-open"]=58519,["bone-fracture"]=57534,crop=57872,["package-2"]=58516,package=58515,origami=58514,lambda=58250,ampersand=57381,ad=57349,["shopping-cart"]=58784,["align-vertical-justify-end"]=57376,omega=58511,["alarm-smoke"]=57357,dock=57916,["file-input"]=58003,["clock-8"]=57790,["hand-grab"]=58166,["cloud-cog"]=57805,blend=57522,hd=58180,["radio-tower"]=58636,["list-tree"]=58325,droplet=57932,["octagon-minus"]=58508,eye=57961,["cloud-sync"]=57819,["square-dashed-x"]=58874,banana=57473,gpu=58146,nut=58504,["notepad-text-dashed"]=58503,["circle-equal"]=57736,["face-slightly-frowning"]=57969,["notepad-text"]=58502,["library-big"]=58289,["file-chart-column-increasing"]=57987,["text-initial"]=58998,["arrow-up-right"]=57434,network=58493,["leafy-green"]=58283,["message-square-dot"]=58404,["file-chart-line"]=57988,["columns-3-cog"]=57831,["nepali-rupee"]=58492,["navigation-2"]=58489,["minimize-2"]=58432,navigation=58488,["music-2"]=58485,cone=57839,engine=57950,["file-image"]=58002,["move-up-right"]=58482,palette=58527,barrel=57482,["gallery-thumbnails"]=58104,["move-left"]=58478,cpu=57863,["move-down-right"]=58476,["thumbs-down"]=59006,merge=58385,hamburger=58161,["move-3d"]=58471,["hat-glasses"]=58178,code=57824,mail=58344,["mouse-pointer"]=58462,["mouse-off"]=58461,["list-clock"]=58309,carton=57650,["circle-arrow-out-down-left"]=57717,kanban=58242,bone=57533,apple=57391,["rocking-chair"]=58681,["bot-off"]=57570,flower=58054,mop=58453,moon=58451,["circle-arrow-out-up-left"]=57719,["message-square-plus"]=58409,["cable-car"]=57605,["arrow-down-left"]=57409,["square-activity"]=58838,["monitor-stop"]=58448,["cigarette-off"]=57712,["monitor-speaker"]=58447,["message-circle"]=58386,["circle-arrow-out-up-right"]=57720,["car-battery"]=57644,["monitor-play"]=58445,["fold-horizontal"]=58057,shovel=58787,["calendar-1"]=57610,["cloud-moon"]=57811,["square-arrow-out-down-right"]=58844,["lock-keyhole"]=58335,["clock-plus"]=57799,["circle-euro"]=57737,["cloud-snow"]=57816,anvil=57387,["arrow-big-up-dash"]=57403,["monitor-dot"]=58440,["monitor-cog"]=58439,["monitor-check"]=58437,["link-2-off"]=58303,minus=58433,["list-chevrons-up-down"]=58308,["chevrons-down-up"]=57702,["clipboard-plus"]=57776,["circle-x"]=57760,["list-end"]=58311,milestone=58428,microscope=58425,["chevrons-right"]=57706,["audio-lines-off"]=57444,["message-square-reply"]=58411,["corner-down-right"]=57856,["mic-vocal"]=58423,summary=58948,["lamp-wall-down"]=58255,mic=58419,["layout-arrow-down"]=58273,["ellipsis-vertical"]=57949,["globe-off"]=58143,["square-stop"]=58910,["arrow-up-1-0"]=57427,["align-horizontal-justify-end"]=57366,["scan-heart"]=58723,["align-vertical-distribute-end"]=57373,["heart-crack"]=58193,airplay=57351,["message-square-warning"]=58414,["message-square-text"]=58413,["message-square-share"]=58412,["monitor-x"]=58450,["bell-check"]=57503,["database-minus"]=57887,["square-pen"]=58892,["message-square-heart"]=58405,["message-square-diff"]=58403,["dice-5"]=57905,octagon=58506,ticket=59009,["message-circle-heart"]=58391,["message-circle-dashed"]=58389,["briefcase-plus"]=57588,bookmark=57561,["message-circle-check"]=58387,["utility-pole"]=59115,maximize=58378,["chart-bar-decreasing"]=57664,["database-plus"]=57888,["calendar-sync"]=57628,["funnel-plus"]=58099,store=58943,["circle-arrow-down"]=57715,["notebook-pen"]=58499,["egg-fried"]=57944,["map-pin-x-inside"]=58372,["map-pin-x"]=58371,["corner-right-up"]=57860,["hand-platter"]=58170,["printer-3d"]=58620,["user-round-plus"]=59104,["panel-left-close"]=58534,["map-pin"]=58360,["pilcrow-right"]=58589,["user-round-minus"]=59102,["bell-off"]=57507,["mail-pen"]=58350,["mail-plus"]=58351,["mail-clock"]=58347,["mail-check"]=58346,["mail-badge"]=58345,["mouse-pointer-2-off"]=58464,drone=57931,slash=58808,["credit-card-x"]=57870,aperture=57388,["arrow-right-left"]=57423,["circle-alert"]=57714,["vector-square"]=59120,["circle-gauge"]=57740,["log-in"]=58338,check=57684,["text-search"]=59000,["arrow-down-to-dot"]=57412,["monitor-down"]=58441,lock=58334,["chef-hat"]=57687,calculator=57608,["locate-fixed"]=58332,["file-archive"]=57980,["signal-high"]=58797,inbox=58231,["loader-pinwheel"]=58330,["loader-circle"]=58329,["image-play"]=58225,["align-horizontal-space-between"]=57369,["corner-right-down"]=57859,["calendar-check"]=57613,["database-zap"]=57891,droplets=57934,["list-video"]=58326,broom=57591,bird=57519,["layout-list"]=58278,["file-search"]=58017,["lamp-ceiling"]=58252,["alarm-clock-plus"]=57356,["circle-dollar-sign"]=57732,usb=59085,house=58210,["receipt-pound-sterling"]=58646,["house-plug"]=58213,["list-collapse"]=58310,["id-card"]=58219,mouse=58459,minimize=58431,["list-chevrons-down-up"]=58307,["list-checks"]=58306,galaxy=58101,["list-check"]=58305,["book-x"]=57560,["mirror-rectangular"]=58434,link=58301,["line-style"]=58300,["line-squiggle"]=58299,["headphone-off"]=58189,asterisk=57439,["line-dot-right-horizontal"]=58297,["octagon-x"]=58510,languages=58259,lighthouse=58294,["alarm-clock-check"]=57353,guitar=58159,["calendar-range"]=57626,["beer-off"]=57501,scooter=58732,["square-parking-off"]=58890,["notebook-text"]=58501,["arrow-right-to-line"]=57424,["clef-treble"]=57766,["tally-4"]=58981,["zodiac-taurus"]=59197,["layout-grid"]=58277,["door-open"]=57924,["flag-triangle-left"]=58045,["grid-3x3"]=58154,file=57979,["layout-freeform"]=58276,["pocket-knife"]=58609,["book-copy"]=57541,castle=57657,["car-front"]=57645,["clock-alert"]=57792,["reply-all"]=58674,["cloud-moon-rain"]=57812,["clipboard-type"]=57777,lasso=58263,["list-todo"]=58324,["printer-x"]=58622,["lamp-wall-up"]=58256,["list-start"]=58323,lamp=58251,["a-large-small"]=57346,keyboard=58247,["key-square"]=58246,["map-plus"]=58374,["kazakh-tenge"]=59203,kayak=58243,joystick=58241,["database-arrow-up"]=57884,["arrow-right-from-line"]=57422,["flame-kindling"]=58048,["square-power"]=58898,["iteration-cw"]=58238,["bring-to-front"]=57589,["iteration-ccw"]=58237,["inspection-panel"]=58235,["bell-plus"]=57508,info=58234,infinity=58233,["indian-rupee"]=58232,folders=58090,["mail-warning"]=58354,["image-minus"]=58223,["id-card-lanyard"]=58220,["ice-cream-cone"]=58218,bridge=57583,["chart-line"]=57674,["file-lock"]=58005,cast=57656,["circle-fading-plus"]=57739,["clock-10"]=57781,["undo-dot"]=59076,target=58984,["list-filter-plus"]=58313,["house-heart"]=58212,drama=57929,compass=57835,baseline=57483,martini=58377,contrast=57844,hospital=58206,["candy-off"]=57638,["heart-minus"]=58195,["book-check"]=57540,highlighter=58203,["book-lock"]=57548,helicopter=58201,["briefcase-medical"]=57587,calendars=57631,["text-align-start"]=58995,["heart-off"]=58196,["hop-off"]=58205,warehouse=59147,["sticky-notes"]=58941,["drafting-compass"]=57928,["save-all"]=58710,["heading-6"]=58188,["heading-5"]=58187,["heading-3"]=58185,["heading-2"]=58184,["heading-1"]=58183,["fishing-rod"]=58042,["book-headphones"]=57544,["credit-card"]=57865,haze=58179,["hard-hat"]=58176,["hard-drive-upload"]=58175,shredder=58789,["panel-bottom-open"]=58532,["door-closed-package"]=57923,handbag=58171,["credit-card-check"]=57866,balloon=57471,["map-pin-plus-inside"]=58369,["bookmark-x"]=57566,["badge-question-mark"]=57465,pen=58560,hammer=58162,["candy-cane"]=57637,grip=58155,["file-symlink"]=58023,["gamepad-2"]=58108,["grid-2x2-check"]=58150,["grid-2x2"]=58149,["globe-x"]=58144,["git-pull-request-draft"]=58136,["shield-minus"]=58772,["circle-off"]=57742,dessert=57895,eclipse=57942,church=57710,["columns-3"]=57830,cylinder=57880,["badge-japanese-yen"]=57460,["file-x"]=58032,["receipt-text"]=58649,["git-compare"]=58125,["git-commit-vertical"]=58124,["git-commit-horizontal"]=58123,["circle-ellipsis"]=57735,["file-output"]=58009,["disc-album"]=57912,["git-branch"]=58120,["arrow-down-0-1"]=57405,captions=57641,gift=58119,ghost=58118,["philippine-peso"]=58573,["badge-alert"]=57453,gauge=58112,["folder-pen"]=58080,cross=57873,["gap-vertical"]=58111,["chevron-right"]=57699,["sticky-note-minus"]=58937,["square-arrow-down-left"]=58840,["share-2"]=58758,fullscreen=58097,fuel=58096,["folder-up"]=58088,["folder-search-2"]=58084,["folder-root"]=58082,["folder-open"]=58077,["chess-pawn"]=57692,["folder-minus"]=58076,["briefcase-business"]=57585,["folder-lock"]=58075,["message-circle-reply"]=58396,["folder-cog"]=58066,["triangle-right"]=59056,["folder-clock"]=58063,folder=58059,["mop-sparkles"]=58454,type=59069,webhook=59158,["flashlight-off"]=58050,["align-horizontal-distribute-start"]=57364,["flag-off"]=58044,fish=58038,["pointer-off"]=58612,turtle=59065,camera=57632,film=58035,["file-x-corner"]=58033,["git-pull-request"]=58131,["bluetooth-searching"]=57529,["arrow-up-to-line"]=57435,["squircle-dashed"]=58921,["clock-3"]=57785,["badge-percent"]=57462,["face-expressionless"]=57966,["file-up"]=58028,["file-type-corner"]=58027,["grid-2x2-plus"]=58151,["file-stack"]=58022,box=57573,["file-search-corner"]=58018,["clock-1"]=57780,["file-heart"]=58001,["house-cog"]=58211,space=58821,["file-minus-corner"]=58007,["file-minus"]=58006,["file-digit"]=57997,["corner-up-left"]=57861,["clock-6"]=57788,["zodiac-scorpio"]=59196,["key-round"]=58245,headphones=58190,tv=59066,factory=57972,["face-neutral"]=57968,rss=58699,expand=57959,["at-sign"]=57441,["map-pin-check-inside"]=58362,["sticky-note-off"]=58938,music=58484,handshake=58172,["earth-lock"]=57941,["circle-user"]=57758,["copy-plus"]=57850,["droplet-off"]=57933,["virus-off"]=59132,["line-dot-left-horizontal"]=58296,disc=57909,diff=57908,["search-check"]=58739,["clipboard-check"]=57768,["columns-2"]=57829,["diamond-minus"]=57898,clipboard=57767,["align-center-vertical"]=57359,diameter=57896,delete=57894,club=57823,["cloud-fog"]=57808,mosque=58455,currency=57879,["map-pin-house"]=58363,["package-check"]=58517,["chevron-first"]=57696,pencil=58564,boxes=57574,["list-x"]=58327,copyright=57854,copyleft=57853,["corner-up-right"]=57862,cookie=57845,["clock-arrow-left"]=57794,container=57843,contact=57841,["badge-indian-rupee"]=57458,construction=57840,["redo-dot"]=58659,component=57836,["align-start-horizontal"]=57370,["chart-column-stacked"]=57672,["file-plus"]=58013,["git-pull-request-arrow"]=58132,coins=57828,["decimals-arrow-right"]=57893,["bell-dot"]=57504,["folder-down"]=58068,["cloud-drizzle"]=57807,["cloud-backup"]=57803,["align-horizontal-space-around"]=57368,["door-closed-locked"]=57922,["clock-9"]=57791,diamond=57897,blinds=57524,clapperboard=57763,["circle-play"]=57748,["book-search"]=57554,["git-branch-minus"]=58121,["circle-dashed-check"]=57730,recycle=58656,["mountain-snow"]=58458,luggage=58342,["chevrons-left-right-ellipsis"]=57705,["bot-message-square"]=57569,["phone-outgoing"]=58580,["smartphone-charging"]=58813,["chevron-left"]=57698,["train-track"]=59041,cherry=57688,["chart-bar-stacked"]=57666,["sticky-note-plus"]=58939,["chart-no-axes-column-decreasing"]=57677,["chart-network"]=57675,["chart-column-big"]=57669,["chart-no-axes-combined"]=57679,metronome=58418,["triangles-centerline-dashed-vertical"]=59058,["arrow-down-1-0"]=57406,["credit-card-minus"]=57867,candy=57636,["arrow-left-right"]=57419,["lightbulb-off"]=58293,["panels-top-left"]=58549,["beef-off"]=57499,["locate-off"]=58333,bug=57596,["test-tube"]=58989,["brick-wall"]=57580,["cooking-pot"]=57846,["boom-box"]=57567,["book-up"]=57557,["book-plus"]=57553,["laptop-minimal-check"]=58262,["mail-open"]=58349,park=58554,["baggage-claim"]=57470,variable=59117,["arrow-right"]=57421,["archive-restore"]=57393}
local fontFace
do
	pcall(function()
		if not AssetManager.Supported then return end
		
		local ttfFile = `{ASSET_FOLDER}/lucide.ttf`
		local familyFile = `{ASSET_FOLDER}/lucide.font`

		AssetManager.EnsureFolder(ASSET_FOLDER)
		AssetManager.Download(ttfFile, `{ASSET_BASE_URL}fonts/lucide.ttf`, function(data)
			return data:sub(1, 4) == "\0\1\0\0" -- TrueType header
		end)
		AssetManager.Write(familyFile, game:GetService("HttpService"):JSONEncode({
			name = "Lucide",
			loadStrategy = "sameFamilyOnly",
			faces = {
				{ name = "Regular", weight = 400, style = "normal", assetId = AssetManager.GetAsset(ttfFile) },
			},
		}))

		fontFace = Font.new(AssetManager.GetAsset(familyFile))
	end)
end

Lucide.Icons = iconIndices
function Lucide.GetAsset(name: string)
	local size = 48

	local iconIndex = table.find(iconIndices, name)

	if not iconIndex then
		return nil
	end

	local currentDifference = math.huge
	local currentSize = size

	for registrySize, _ in iconRegistry do
		local diff = math.abs(size - registrySize)

		if diff < currentDifference then
			currentDifference = diff
			currentSize = registrySize
		end
	end

	local iconData = nil
	
	local icon = iconRegistry[currentSize][iconIndex]
	if icon then
		iconData = iconData or {}

		SafeMerge(iconData, {
			IconName = name,
			Url = idIndices[icon[1]],
			ImageRectSize = Vector2.new(icon[2][1], icon[2][2]),
			ImageRectOffset = Vector2.new(icon[3][1], icon[3][2]),
		})
	end

	local codepoint = fontCodepoints[name]
	if codepoint and fontFace then
		iconData = iconData or {}

		SafeMerge(iconData, {
			FontFace = fontFace,
			Text = name,
		})
	end

	return iconData
end

--// Font \\--
if fontFace then
	Lucide.GetFontAsset = Lucide.GetAsset
end

return Lucide

end)())

--// Lib Functions \\--
Library.Cursor = {}

function Library.Cursor:ResetCross()
    for _, Inner in InnerCross do
        Library.Registry[Inner].BackgroundColor3 = "WhiteColor"
        Inner.BackgroundColor3 = Library.Scheme.WhiteColor
    end
end

function Library.Cursor:ResetIcon()
    CursorCross.Visible = true
    CursorCustomImage.Visible = false
    CursorCustomImage.Size = UDim2.fromOffset(20, 20)
    SetIconProperties(CursorCustomImage, { ImageColor3 = Color3.new(1, 1, 1) })
end

function Library.Cursor:ResetCursor()
    Library.Cursor:ResetCross()
    Library.Cursor:ResetIcon()
end

function Library.Cursor:ChangeCrossColor(Color: Color3)
    assert(typeof(Color) == "Color3", "Color3 expected.")
    for _, Inner in InnerCross do
        Inner.BackgroundColor3 = Color
        Library.Registry[Inner].BackgroundColor3 = nil
    end
end

function Library.Cursor:ChangeIcon(ImageId: string)
    if not ImageId or ImageId == "" then
        Library.Cursor:ResetIcon()
        return
    end

    local Icon = Library:GetCustomIcon(ImageId)
    assert(Icon, "Image must be a valid Roblox asset or a valid URL or a valid lucide icon.")

    CursorCross.Visible = false
    CursorCustomImage = Library:ApplyIcon(CursorCustomImage, Icon)
    CursorCustomImage.Visible = true
end

function Library.Cursor:ChangeIconColor(Color: Color3)
    assert(typeof(Color) == "Color3", "Color3 expected.")
    SetIconProperties(CursorCustomImage, { ImageColor3 = Color })
end

function Library.Cursor:ChangeIconSize(Size: UDim2)
    assert(typeof(Size) == "UDim2", "UDim2 expected.")
    CursorCustomImage.Size = Size
end

--// DEPRECATED
function Library:ChangeCursorCrossColor(Color: Color3)
    warn("Obsidian:ChangeCursorCrossColor is deprecated, please use Obsidian.Cursor:ChangeCrossColor instead.")
    Library.Cursor:ChangeCrossColor(Color)
end

--// DEPRECATED
function Library:ResetCursorCross()
    warn("Obsidian:ResetCursorCross is deprecated, please use Obsidian.Cursor:ResetCross instead.")
    Library.Cursor:ResetCross()
end

--// DEPRECATED
function Library:ChangeCursorIcon(ImageId: string)
    warn("Obsidian:ChangeCursorIcon is deprecated, please use Obsidian.Cursor:ChangeIcon instead.")
    Library.Cursor:ChangeIcon(ImageId)
end

--// DEPRECATED
function Library:ChangeCursorIconColor(Color: Color3)
    warn("Obsidian:ChangeCursorIconColor is deprecated, please use Obsidian.Cursor:ChangeIconColor instead.")
    Library.Cursor:ChangeIconColor(Color)
end

--// DEPRECATED
function Library:ChangeCursorIconSize(Size: UDim2)
    warn("Obsidian:ChangeCursorIconSize is deprecated, please use Obsidian.Cursor:ChangeIconSize instead.")
    Library.Cursor:ChangeIconSize(Size)
end

--// DEPRECATED
function Library:ResetCursorIcon()
    warn("Obsidian:ResetCursorIcon is deprecated, please use Obsidian.Cursor:ResetIcon instead.")
    Library.Cursor:ResetIcon()
end

--// Colors \\--
function Library:GetBetterColor(Color: Color3, Add: number): Color3
    Add = Add * (Library.IsLightTheme and -4 or 2)
    return Color3.fromRGB(
        math.clamp(Color.R * 255 + Add, 0, 255),
        math.clamp(Color.G * 255 + Add, 0, 255),
        math.clamp(Color.B * 255 + Add, 0, 255)
    )
end

function Library:GetLighterColor(Color: Color3): Color3
    local H, S, V = Color:ToHSV()
    return Color3.fromHSV(H, math.max(0, S - 0.1), math.min(1, V + 0.1))
end

function Library:GetDarkerColor(Color: Color3): Color3
    local H, S, V = Color:ToHSV()
    return Color3.fromHSV(H, S, V / 2)
end

function Library:GetKeyString(KeyCode: Enum.KeyCode)
    if KeyCode.EnumType == Enum.KeyCode and KeyCode.Value > 33 and KeyCode.Value < 127 then
        return string.char(KeyCode.Value)
    end

    return KeyCode.Name
end

function Library:GetTextBounds(Text: string, Font: Font, Size: number, Width: number?): (number, number)
    local Scale = Library.DPIScale
    local Params = Instance.new("GetTextBoundsParams")
    Params.Text = Text
    Params.RichText = true
    Params.Font = Font
    Params.Size = Size * Scale
    if Width then
        Params.Width = Width * Scale
    else
        Params.Width = workspace.CurrentCamera.ViewportSize.X - 32
    end

    local Bounds = TextService:GetTextBoundsAsync(Params)
    return math.ceil(Bounds.X / Scale), math.ceil(Bounds.Y / Scale)
end

function Library:MouseIsOverFrame(Frame: GuiObject, Mouse: Vector2): boolean
    local AbsPos, AbsSize = Frame.AbsolutePosition, Frame.AbsoluteSize
    return Mouse.X >= AbsPos.X
        and Mouse.X <= AbsPos.X + AbsSize.X
        and Mouse.Y >= AbsPos.Y
        and Mouse.Y <= AbsPos.Y + AbsSize.Y
end

function Library:IsInsideFrame(ParentFrame: GuiObject, Frame: GuiObject)
    local GuiPos = Frame.AbsolutePosition
    local GuiSize = Frame.AbsoluteSize

    local FramePos = ParentFrame.AbsolutePosition
    local FrameSize = ParentFrame.AbsoluteSize

    return GuiPos.X >= FramePos.X
        and GuiPos.X + GuiSize.X <= FramePos.X + FrameSize.X
        and GuiPos.Y >= FramePos.Y
        and GuiPos.Y + GuiSize.Y <= FramePos.Y + FrameSize.Y
end

function Library:SafeCallback(Func: (...any) -> ...any, ...: any)
    if not (Func and typeof(Func) == "function") then
        return
    end

    local Result = table.pack(xpcall(Func, function(Error)
        task.defer(error, debug.traceback(Error, 2))
        if Library.NotifyOnError and Library.Notify then
            Library:Notify(Error)
        end

        return Error
    end, ...))

    if not Result[1] then
        return nil
    end

    return table.unpack(Result, 2, Result.n)
end

function GetOverlappingDraggable(UI: GuiObject, TargetPos: Vector2?)
    local Pos1 = TargetPos or UI.AbsolutePosition
    local Size1 = UI.AbsoluteSize

    for _, Other in ipairs(Library.DraggableElements) do
        if Other == UI or not Other.Visible or not Other.Parent then
            continue
        end

        local Pos2 = Other.AbsolutePosition
        local Size2 = Other.AbsoluteSize

        if Pos1.X < Pos2.X + Size2.X and
            Pos1.X + Size1.X > Pos2.X and
            Pos1.Y < Pos2.Y + Size2.Y and
            Pos1.Y + Size1.Y > Pos2.Y then
            return Other
        end
    end

    return nil
end

function GetNonOverlappingPosition(UI: GuiObject, StartPos: UDim2?)
    local ScreenSize = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)) - Vector2.new(100, 100)
    local Start = StartPos and Vector2.new(StartPos.X.Offset, StartPos.Y.Offset) or Vector2.new(6, 6)
    local Padding = 6

    local CurrentX = Start.X
    local CurrentY = Start.Y

    local Size = UI.AbsoluteSize
    if Size.X == 0 and Size.Y == 0 then
        RunService.RenderStepped:Wait()
        Size = UI.AbsoluteSize
    end

    if Size.X == 0 then Size = Vector2.new(150, 40) end

    local MaxXInColumn = Size.X

    while true do
        local Obstacle = GetOverlappingDraggable(UI, Vector2.new(CurrentX, CurrentY))
        if not Obstacle then
            break
        end

        if Obstacle.AbsoluteSize.X > MaxXInColumn then
            MaxXInColumn = Obstacle.AbsoluteSize.X
        end

        local NextY = Obstacle.AbsolutePosition.Y + Obstacle.AbsoluteSize.Y + Padding
        if NextY + Size.Y > ScreenSize.Y - Padding then
            local NextX = CurrentX + MaxXInColumn + Padding

            if NextX + Size.X > ScreenSize.X - Padding then
                break
            end

            CurrentY = Start.Y
            CurrentX = NextX
            MaxXInColumn = Size.X
        else
            CurrentY = NextY
        end
    end

    return UDim2.fromOffset(CurrentX, CurrentY)
end

function PositionDraggable(UI: GuiObject, StartPos: UDim2?)
    UI.Position = GetNonOverlappingPosition(UI, StartPos)
end

--// Window Snapping \\--
local function GetCoreGuiInset(): (Vector2, Vector2)
    local Success, TopLeft, BottomRight = pcall(function()
        return GuiService:GetGuiInset()
    end)

    if Success and TopLeft and BottomRight then
        return TopLeft, BottomRight
    end

    return Vector2.zero, Vector2.zero
end

local function GetSnapEdges(ElemSize: Vector2, ViewportSize: Vector2, Margin: number, AvoidCoreGui: boolean)
    local SafeMin, SafeMax = Vector2.zero, ViewportSize

    if AvoidCoreGui then
        local TopLeftInset, BottomRightInset = GetCoreGuiInset()
        SafeMin = TopLeftInset
        SafeMax = ViewportSize - BottomRightInset
    end

    local TargetsX = {
        LeftEdge = SafeMin.X + Margin,
        Center = SafeMin.X + (SafeMax.X - SafeMin.X - ElemSize.X) / 2,
        RightEdge = SafeMax.X - ElemSize.X - Margin,
    }
    local TargetsY = {
        TopEdge = SafeMin.Y + Margin,
        Center = SafeMin.Y + (SafeMax.Y - SafeMin.Y - ElemSize.Y) / 2,
        BottomEdge = SafeMax.Y - ElemSize.Y - Margin,
    }

    return TargetsX, TargetsY
end

local function GetClosestSnapTarget(Value: number, Targets: { [string]: number }, Distance: number): (number?, string?)
    local ClosestName, ClosestValue, ClosestDist = nil, nil, Distance

    for Name, Target in Targets do
        local Dist = math.abs(Value - Target)
        if Dist <= ClosestDist then
            ClosestDist = Dist
            ClosestName = Name
            ClosestValue = Target
        end
    end

    return ClosestValue, ClosestName
end

local function GetSnapGuideOffset(Name: string, SnappedValue: number, ElemDimension: number): number
    if Name == "RightEdge" or Name == "BottomEdge" then
        return SnappedValue + ElemDimension
    elseif Name == "Center" then
        return SnappedValue + ElemDimension / 2
    end

    return SnappedValue -- LeftEdge / TopEdge
end

function Library:MakeDraggable(
    UI: GuiObject,
    DragFrame: GuiObject,
    IgnoreToggled: boolean?,
    IsMainWindow: boolean?,
    SnapConfig: { Enabled: boolean, Distance: number?, Margin: number?, AvoidCoreGui: boolean? }?
)
    local StartPos
    local FramePos
    local Dragging = false
    local Changed
    local InputBegan
    local InputChanged

    local SnapGuideX, SnapGuideY

    local function GetSnapGuides()
        if not SnapGuideX then
            SnapGuideX = New("Frame", {
                BackgroundColor3 = "AccentColor",
                BackgroundTransparency = 0.25,
                BorderSizePixel = 0,
                AnchorPoint = Vector2.new(0.5, 0),
                Size = UDim2.new(0, 2, 1, 0),
                Visible = false,
                ZIndex = 10000,
                Parent = ScreenGui,
            })
        end

        if not SnapGuideY then
            SnapGuideY = New("Frame", {
                BackgroundColor3 = "AccentColor",
                BackgroundTransparency = 0.25,
                BorderSizePixel = 0,
                AnchorPoint = Vector2.new(0, 0.5),
                Size = UDim2.new(1, 0, 0, 2),
                Visible = false,
                ZIndex = 10000,
                Parent = ScreenGui,
            })
        end

        return SnapGuideX, SnapGuideY
    end

    local function HideSnapGuides()
        if SnapGuideX then
            SnapGuideX.Visible = false
        end
        if SnapGuideY then
            SnapGuideY.Visible = false
        end
    end

    InputBegan = DragFrame.InputBegan:Connect(function(Input: InputObject)
        if not IsClickInput(Input) or IsMainWindow and Library.CantDragForced then
            return
        end

        StartPos = Input.Position
        FramePos = UI.Position
        Dragging = true

        Changed = Input.Changed:Connect(function()
            if Input.UserInputState ~= Enum.UserInputState.End then
                return
            end

            Dragging = false
            HideSnapGuides()

            if Changed and Changed.Connected then
                Changed:Disconnect()
                Changed = nil
            end
        end)
    end)

    InputChanged = UserInputService.InputChanged:Connect(function(Input: InputObject)
        if
            (not IgnoreToggled and not Library.Toggled)
            or (IsMainWindow and Library.CantDragForced)
            or not (ScreenGui and ScreenGui.Parent)
        then
            Dragging = false
            HideSnapGuides()

            if Changed and Changed.Connected then
                Changed:Disconnect()
                Changed = nil
            end

            return
        end

        if Dragging and IsHoverInput(Input) then
            local Delta = Input.Position - StartPos
            local NewX = FramePos.X.Offset + Delta.X
            local NewY = FramePos.Y.Offset + Delta.Y

            if SnapConfig and SnapConfig.Enabled then
                local ViewportSize = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
                local Distance = SnapConfig.Distance or 28
                local Margin = SnapConfig.Margin or 8

                local AbsX = FramePos.X.Scale * ViewportSize.X + NewX
                local AbsY = FramePos.Y.Scale * ViewportSize.Y + NewY

                local ElemSize = UI.AbsoluteSize
                local TargetsX, TargetsY = GetSnapEdges(ElemSize, ViewportSize, Margin, SnapConfig.AvoidCoreGui ~= false)
                local SnappedX, SnappedXName = GetClosestSnapTarget(AbsX, TargetsX, Distance)
                local SnappedY, SnappedYName = GetClosestSnapTarget(AbsY, TargetsY, Distance)

                if SnappedX then
                    NewX = SnappedX - FramePos.X.Scale * ViewportSize.X
                end
                if SnappedY then
                    NewY = SnappedY - FramePos.Y.Scale * ViewportSize.Y
                end

                local GuideX, GuideY = GetSnapGuides()
                GuideX.Visible = SnappedX ~= nil
                if SnappedX then
                    GuideX.Position = UDim2.fromOffset(GetSnapGuideOffset(SnappedXName, SnappedX, ElemSize.X), 0)
                end

                GuideY.Visible = SnappedY ~= nil
                if SnappedY then
                    GuideY.Position = UDim2.fromOffset(0, GetSnapGuideOffset(SnappedYName, SnappedY, ElemSize.Y))
                end
            end

            UI.Position = UDim2.new(FramePos.X.Scale, NewX, FramePos.Y.Scale, NewY)
        end
    end)

    Library:GiveSignal(InputChanged)
    Library:GiveSignal(InputBegan)

    UI.Destroying:Once(function()
        if InputChanged and InputChanged.Connected then
            InputChanged:Disconnect()
        end

        if InputBegan and InputBegan.Connected then
            InputBegan:Disconnect()
        end

        if Changed and Changed.Connected then
            Changed:Disconnect()
        end

        if SnapGuideX then
            SnapGuideX:Destroy()
        end
        if SnapGuideY then
            SnapGuideY:Destroy()
        end

        local IdxChanged = table.find(Library.Signals, InputChanged)
        if IdxChanged then
            table.remove(Library.Signals, IdxChanged)
        end

        local IdxBegan = table.find(Library.Signals, InputBegan)
        if IdxBegan then
            table.remove(Library.Signals, IdxBegan)
        end
    end)
end

function Library:MakeResizable(UI: GuiObject, DragFrame: GuiObject, Callback: () -> ()?)
    local StartPos
    local FrameSize
    local Dragging = false
    local Changed
    local InputBegan
    local InputChanged

    InputBegan = DragFrame.InputBegan:Connect(function(Input: InputObject)
        if not IsClickInput(Input) then
            return
        end

        StartPos = Input.Position
        FrameSize = UI.Size
        Dragging = true

        Changed = Input.Changed:Connect(function()
            if Input.UserInputState ~= Enum.UserInputState.End then
                return
            end

            Dragging = false
            if Changed and Changed.Connected then
                Changed:Disconnect()
                Changed = nil
            end
        end)
    end)

    InputChanged = UserInputService.InputChanged:Connect(function(Input: InputObject)
        if not UI.Visible or not (ScreenGui and ScreenGui.Parent) then
            Dragging = false
            if Changed and Changed.Connected then
                Changed:Disconnect()
                Changed = nil
            end

            return
        end

        if Dragging and IsHoverInput(Input) then
            local Delta = Input.Position - StartPos
            UI.Size = UDim2.new(
                FrameSize.X.Scale,
                math.clamp(FrameSize.X.Offset + Delta.X, Library.MinSize.X, math.huge),
                FrameSize.Y.Scale,
                math.clamp(FrameSize.Y.Offset + Delta.Y, Library.MinSize.Y, math.huge)
            )
            if Callback then
                Library:SafeCallback(Callback)
            end
        end
    end)

    Library:GiveSignal(InputChanged)
    Library:GiveSignal(InputBegan)

    UI.Destroying:Once(function()
        if InputChanged and InputChanged.Connected then
            InputChanged:Disconnect()
        end

        if InputBegan and InputBegan.Connected then
            InputBegan:Disconnect()
        end

        if Changed and Changed.Connected then
            Changed:Disconnect()
        end

        local IdxChanged = table.find(Library.Signals, InputChanged)
        if IdxChanged then
            table.remove(Library.Signals, IdxChanged)
        end

        local IdxBegan = table.find(Library.Signals, InputBegan)
        if IdxBegan then
            table.remove(Library.Signals, IdxBegan)
        end
    end)
end

function Library:MakeCover(Holder: GuiObject, Place: string)
    local Pos = Places[Place] or { 0, 0 }
    local Size = Sizes[Place] or { 1, 0.5 }

    local Cover = New("Frame", {
        AnchorPoint = Vector2.new(Pos[1], Pos[2]),
        BackgroundColor3 = Holder.BackgroundColor3,
        Position = UDim2.fromScale(Pos[1], Pos[2]),
        Size = UDim2.fromScale(Size[1], Size[2]),
        Parent = Holder,
    })

    return Cover
end

function Library:MakeLine(Frame: GuiObject, Info)
    local Line = New("Frame", {
        AnchorPoint = Info.AnchorPoint or Vector2.zero,
        BackgroundColor3 = "OutlineColor",
        LayoutOrder = Info.LayoutOrder or 0,
        Position = Info.Position,
        Size = Info.Size,
        ZIndex = Info.ZIndex or Frame.ZIndex,
        Parent = Frame,
    })

    return Line
end

function Library:AddOutline(Frame: GuiObject)
    local OutlineStroke = New("UIStroke", {
        Color = "OutlineColor",
        Thickness = 1,
        ZIndex = 2,
        Parent = Frame,
    })
    local ShadowStroke = New("UIStroke", {
        Color = "DarkColor",
        Thickness = 1.5,
        ZIndex = 1,
        Parent = Frame,
    })
    return OutlineStroke, ShadowStroke
end

function Library:AddBlank(Frame: GuiObject, Size: UDim2)
    return New("Frame", {
        BackgroundTransparency = 1,
        Size = Size or UDim2.fromScale(0, 0),
        Parent = Frame,
    })
end

--// Animations \\--
local ActiveTabTweens = setmetatable({}, { __mode = "k" })

function Library:PlayTabAnimation(Tab, Showing: boolean, OnComplete: (() -> ())?, PreviousTab: any?)
    if type(Tab) ~= "table" or not Tab.Container then
        if OnComplete then
            OnComplete()
        end

        return
    end

    local TabContainer = Tab.Container :: Frame
    local Existing = ActiveTabTweens[TabContainer]
    if Existing then
        StopTween(Existing, true)
        ActiveTabTweens[TabContainer] = nil
    end

    local BaseZIndex = TabContainer.ZIndex
    if not (Library.Animations and Library.Animations.TabSwitch) then
        TabContainer.Visible = Showing
        TabContainer.Position = UDim2.fromScale(0, 0)
        TabContainer.ZIndex = BaseZIndex

        if OnComplete then
            OnComplete()
        end

        return
    end

    if Showing then
        local TweenInfo = Library.TabTransitionInfo or TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local Offset = Library.TabSwipeOffset or 26
        local SwipeFrom = string.lower(Library.TabSwipeFrom or "bottom")
        local StartPosition
        local StartingPositions = {
            Left = UDim2.fromOffset(-Offset, 0),
            Right = UDim2.fromOffset(Offset, 0),
            Top = UDim2.fromOffset(0, -Offset),
            Bottom = UDim2.fromOffset(0, Offset),
        }

        PreviousTab = PreviousTab or Library.PreviousTab
        if SwipeFrom == "auto" and PreviousTab then
            local CurrentOrder = Tab.Button.LayoutOrder
            local PreviousOrder = PreviousTab.Button.LayoutOrder
            if CurrentOrder and PreviousOrder and Tab.IsSubTab then
                StartPosition = CurrentOrder > PreviousOrder and StartingPositions.Right or StartingPositions.Left
            elseif CurrentOrder and PreviousOrder then -- this may be unnecessary but oh well
                StartPosition = CurrentOrder > PreviousOrder and StartingPositions.Top or StartingPositions.Bottom -- bigger order means its under the current button
            else
                StartPosition = StartingPositions.Bottom
            end
        elseif SwipeFrom == "left" then
            StartPosition = StartingPositions.Left
        elseif SwipeFrom == "top" then
            StartPosition = StartingPositions.Top
        elseif SwipeFrom == "right" then
            StartPosition = StartingPositions.Right
        else -- bottom (Default)
            StartPosition = StartingPositions.Bottom
        end

        TabContainer.ZIndex = BaseZIndex + 1
        TabContainer.Position = StartPosition
        TabContainer.Visible = true

        local Tween = TweenService:Create(TabContainer, TweenInfo, {
            Position = UDim2.fromScale(0, 0)
        })

        ActiveTabTweens[TabContainer] = Tween
        Tween:Play()

        local Connection; Connection = Tween.Completed:Connect(function(PlaybackState)
            if Connection then
                Connection:Disconnect()
            end

            if ActiveTabTweens[TabContainer] == Tween then
                ActiveTabTweens[TabContainer] = nil
            end

            if PlaybackState == Enum.PlaybackState.Cancelled then
                return
            end

            TabContainer.ZIndex = BaseZIndex
            if OnComplete then
                OnComplete()
            end
        end)
    else
        TabContainer.Visible = false
        TabContainer.Position = UDim2.fromScale(0, 0)
        TabContainer.ZIndex = BaseZIndex

        if OnComplete then
            OnComplete()
        end
    end
end

--// Pop Out \\--
function Library:MakeBoxPopOut(Box: any, Options: {
    Enabled: boolean?,
    Header: GuiObject?,
    Children: (() -> { GuiObject })?,
    Before: (() -> ())?,
    After: (() -> ())?,
    MaxPopOutHeight: number?,
    PopOutWidth: number?,
})
    Box.PoppedOut = false
    Box.PopOutEnabled = Options.Enabled ~= false
    Box.PopOutFloat = nil
    Box.PopOutPlaceholder = nil
    Box.PopOutMaxHeight = if typeof(Options.MaxPopOutHeight) == "number" then Options.MaxPopOutHeight else nil
    Box.PopOutWidth = if typeof(Options.PopOutWidth) == "number" then Options.PopOutWidth else nil

    if not Box.PopOutEnabled then
        function Box:SetPoppedOut(_Value: boolean, _SetPoppedOut: UDim2) end
        function Box:TogglePoppedOut() end
        function Box:RefreshPopOutPlaceholder() end
        function Box:SetMaxPopOutHeight(_Height: number?) end
        function Box:SetPopOutWidth(_Width: number?) end
        return
    end

    local BoxHolder = Box.BoxHolder
    local Holder = Box.Holder
    local Header = Options.Header

    local Placeholder
    local PlaceholderHeader
    local Float
    local FloatScale

    local HandledChildren: { GuiObject } = {}
    local OriginalParents: { [GuiObject]: Instance? } = {}
    local OriginalLayoutOrders: { [GuiObject]: number } = {}

    local DragState: "Idle" | "Holding" | "Dragging" = "Idle"
    local DragInput: InputObject?
    local PressMouse: Vector2?

    local DragStartPos: UDim2?
    local DragChanged: RBXScriptConnection?
    local DragDidMove = false

    --// UI Handler
    local function GetPopOutWidth(): number
        if typeof(Box.PopOutWidth) == "number" then
            return math.max(50, math.floor(Box.PopOutWidth + 0.5))
        end

        if typeof(Box.PopOutDockedWidth) == "number" then
            return math.max(50, math.floor(Box.PopOutDockedWidth + 0.5))
        end

        local Width = Holder.AbsoluteSize.X / Library.DPIScale
        if Width < 50 then
            Width = 200
        end

        return math.max(50, math.floor(Width + 0.5))
    end

    local function ApplyPopOutWidth()
        if not (Box.PoppedOut and Float) then
            return
        end

        Float.Size = UDim2.fromOffset(GetPopOutWidth(), Float.Size.Y.Offset)
        if Box.Resize then
            Box:Resize()
        end
    end

    local function RaiseFloat()
        if not Float or not Floats then
            return
        end

        local MaxZ = Float.ZIndex
        for _, Child in Floats:GetChildren() do
            if Child:IsA("GuiObject") and Child ~= Float then
                MaxZ = math.max(MaxZ, Child.ZIndex)
            end
        end

        Float.ZIndex = MaxZ + 1
        if Float.Parent == Floats then
            Float.Parent = Overlay
        end
        Float.Parent = Floats
    end

    local function CreatePlaceholder()
        local Frame = New("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = "BackgroundColor",
            BackgroundTransparency = 0.12,
            ClipsDescendants = true,
            Size = UDim2.new(1, 0, 0, 0),
            Parent = BoxHolder,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius),
                Parent = Frame,
            })
        )
        Library:AddOutline(Frame)

        PlaceholderHeader = Header:Clone()
        PlaceholderHeader.Parent = Frame
        RegisterPopOutClone(Header, PlaceholderHeader)
        DimPopOutClone(PlaceholderHeader)

        if PopOutIcon then
            local PlaceholderDockIcon = Library:CreateIcon(PopOutIcon, {
                AnchorPoint = Vector2.new(1, 0.5),
                ImageColor3 = "WhiteColor",
                Position = UDim2.new(1, -8, 0.5, 0),
                Size = UDim2.fromOffset(22, 22),
                ZIndex = PlaceholderHeader.ZIndex + 1,
                Parent = Frame,
            }, true)
            PlaceholderDockIcon.MouseButton1Click:Connect(function()
                Box:SetPoppedOut(false)
            end)
        end

        return Frame
    end

    function Box:RefreshPopOutPlaceholder()
        if not Box.PoppedOut or not Placeholder or not Header then
            return
        end

        if PlaceholderHeader then
            PlaceholderHeader:Destroy()
            PlaceholderHeader = nil
        end

        PlaceholderHeader = Header:Clone()
        PlaceholderHeader.Parent = Placeholder
        RegisterPopOutClone(Header, PlaceholderHeader)
        DimPopOutClone(PlaceholderHeader)
    end

    function Box:SetPoppedOut(Value: boolean, FloatPosition: UDim2?)
        if not Box.PopOutEnabled or Box.Destroyed then
            return
        end

        Value = Value == true
        if Box.PoppedOut == Value then
            if Value and FloatPosition and Float then
                Float.Position = FloatPosition
            end
            return
        end

        if Value then
            if Options.Before then
                Options.Before()
            end

            local BoxChildren = if Options.Children then Options.Children() else { Holder }
            HandledChildren = {}

            table.clear(OriginalParents)
            table.clear(OriginalLayoutOrders)

            for _, Child in BoxChildren do
                if not Child or not Child.Parent then
                    continue
                end

                table.insert(HandledChildren, Child)
                OriginalParents[Child] = Child.Parent
                OriginalLayoutOrders[Child] = Child.LayoutOrder
            end

            if #HandledChildren == 0 then
                return
            end

            local DockedWidth = Holder.AbsoluteSize.X / Library.DPIScale
            if DockedWidth < 50 then
                DockedWidth = 200
            end
            Box.PopOutDockedWidth = math.max(50, math.floor(DockedWidth + 0.5))

            local Width = GetPopOutWidth()

            local AbsolutePosition = Holder.AbsolutePosition
            Placeholder = CreatePlaceholder()
            Box.PopOutPlaceholder = Placeholder

            Float = New("Frame", {
                Active = true,
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Position = FloatPosition or UDim2.fromOffset(
                    AbsolutePosition.X / Library.DPIScale,
                    AbsolutePosition.Y / Library.DPIScale
                ),
                Size = UDim2.fromOffset(Width, 0),
                ZIndex = 1,
                Parent = Floats,
            })
            FloatScale = New("UIScale", {
                Parent = Float,
            })
            table.insert(Library.Scales, FloatScale)
            FloatScale.Scale = Library.DPIScale - (tonumber(Library.ScalesOffset[FloatScale]) or 0)

            New("UIListLayout", {
                Padding = UDim.new(0, 6),
                Parent = Float,
            })

            for _, Child in HandledChildren do
                Child.Parent = Float
            end

            if not table.find(Library.DraggableElements, Float) then
                table.insert(Library.DraggableElements, Float)
            end

            Box.PopOutFloat = Float
            Box.PoppedOut = true
            SyncPopOutVisibility(Box)
            RaiseFloat()

            Float:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
                Box:Resize()
            end)

            if Options.After then
                Options.After()
            end

            return
        end

        if Float then
            local DraggableIndex = table.find(Library.DraggableElements, Float)
            if DraggableIndex then
                table.remove(Library.DraggableElements, DraggableIndex)
            end
        end

        if FloatScale then
            local ScaleIndex = table.find(Library.Scales, FloatScale)
            if ScaleIndex then
                table.remove(Library.Scales, ScaleIndex)
            end

            FloatScale = nil
        end

        for _, Child in HandledChildren do
            if not Child or not Child.Parent then
                continue
            end

            Child.Parent = OriginalParents[Child] or BoxHolder
            Child.LayoutOrder = OriginalLayoutOrders[Child] or 0
        end

        if Placeholder then
            Placeholder:Destroy()
            Placeholder = nil
        end

        PlaceholderHeader = nil

        if Float then
            Float:Destroy()
            Float = nil
        end

        Box.PopOutFloat = nil
        Box.PopOutPlaceholder = nil
        Box.PopOutDockedWidth = nil
        Box.PoppedOut = false

        table.clear(HandledChildren)
        table.clear(OriginalParents)
        table.clear(OriginalLayoutOrders)

        if Options.After then
            Options.After()
        end
    end

    function Box:TogglePoppedOut()
        Box:SetPoppedOut(not Box.PoppedOut)
    end

    function Box:SetMaxPopOutHeight(Height: number?)
        if Height ~= nil then
            assert(typeof(Height) == "number", "Height must be a number or nil")
            assert(Height >= 0, "Height must be higher than 0")
        end

        Box.PopOutMaxHeight = Height
        if Box.PoppedOut and Box.Resize then
            Box:Resize()
        end
    end

    function Box:SetPopOutWidth(Width: number?)
        if Width ~= nil then
            assert(typeof(Width) == "number", "Width must be a number or nil")
            assert(Width >= 0, "Width must be higher than 0")
        end

        Box.PopOutWidth = Width
        ApplyPopOutWidth()
    end

    --// Drag Handler
    local function StopDrag()
        if DragState == "Idle" then
            return
        end

        local WasDragging = DragState == "Dragging"
        local DidMove = DragDidMove
        DragState = "Idle"
        DragInput = nil
        PressMouse = nil
        DragStartPos = nil
        DragDidMove = false

        if DragChanged and DragChanged.Connected then
            DragChanged:Disconnect()
            DragChanged = nil
        end

        if not WasDragging or not Box.PoppedOut or not Float then
            return
        end

        local FloatCenter = Float.AbsolutePosition + (Float.AbsoluteSize * 0.5)
        local NearPlaceholder = false
        if Library.Toggled and Placeholder and Placeholder.Parent then
            local PlaceholderCenter = Placeholder.AbsolutePosition + (Placeholder.AbsoluteSize * 0.5)
            NearPlaceholder = (FloatCenter - PlaceholderCenter).Magnitude <= Library.PopOutSnapDistance
        end

        if NearPlaceholder or (DidMove and not IsScreenPointOutsideMain(FloatCenter)) then
            Box:SetPoppedOut(false)
        end
    end

    local function BeginDrag(Input: InputObject)
        if DragState ~= "Idle" or Box.Destroyed or not (ScreenGui and ScreenGui.Parent) then
            return
        end

        local Point = Vector2.new(Input.Position.X, Input.Position.Y)
        local Top = GetTopFloatAt(Point)
        if Box.PoppedOut then
            if not Float or Top ~= Float then
                return
            end
        elseif Top ~= nil and not Header:IsDescendantOf(Top) then
            return
        end

        DragState = "Holding"
        DragInput = Input
        PressMouse = Vector2.new(Input.Position.X, Input.Position.Y)
        DragStartPos = nil
        DragDidMove = false

        if Box.PoppedOut and Float then
            RaiseFloat()
        end

        DragChanged = Input.Changed:Connect(function()
            if Input.UserInputState == Enum.UserInputState.End then
                StopDrag()
            end
        end)

        task.delay(Library.PopOutHoldTime, function()
            if (DragState :: any) ~= "Holding" or DragInput ~= Input then
                return
            end

            DragState = "Dragging"
            if Box.PoppedOut and Float then
                RaiseFloat()
                DragStartPos = Float.Position
            end
        end)
    end

    local function UpdateDrag(Input: InputObject)
        if DragState ~= "Dragging" or not PressMouse then
            return
        end
        if not (ScreenGui and ScreenGui.Parent) then
            StopDrag()
            return
        end

        local MousePosition = Vector2.new(Input.Position.X, Input.Position.Y)
        local Delta = MousePosition - PressMouse

        if not Box.PoppedOut then
            if Delta.Magnitude < Library.PopOutDragThreshold then
                return
            end

            Box:SetPoppedOut(true)
            if not Float then
                return
            end

            RaiseFloat()
            DragStartPos = Float.Position
            DragDidMove = true
        elseif Delta.Magnitude >= Library.PopOutDragThreshold then
            DragDidMove = true
        end

        if Float and DragStartPos then
            Float.Position = UDim2.new(
                DragStartPos.X.Scale,
                DragStartPos.X.Offset + Delta.X,
                DragStartPos.Y.Scale,
                DragStartPos.Y.Offset + Delta.Y
            )
        end
    end

    local function BindDragSource(Gui: GuiObject)
        Library:GiveSignal(Gui.InputBegan:Connect(function(Input: InputObject)
            if IsClickInput(Input) then
                BeginDrag(Input)
            end
        end))
    end

    BindDragSource(Header)
    for _, Descendant in Header:QueryDescendants("GuiObject:not(ImageButton)") do
        BindDragSource(Descendant)
    end

    Library:GiveSignal(Header.DescendantAdded:Connect(function(Descendant)
        if Descendant:IsA("GuiObject") and not Descendant:IsA("ImageButton") then
            BindDragSource(Descendant)
        end
    end))

    Library:GiveSignal(UserInputService.InputChanged:Connect(function(Input: InputObject)
        if IsHoverInput(Input) then
            UpdateDrag(Input)
        end
    end))
end

--// Deprecated \\--
function Library:MakeOutline(Frame: GuiObject, Corner: number?, ZIndex: number?)
    warn("Obsidian:MakeOutline is deprecated, please use Obsidian:AddOutline instead.")
    local Holder = New("Frame", {
        BackgroundColor3 = "DarkColor",
        Position = UDim2.fromOffset(-2, -2),
        Size = UDim2.new(1, 4, 1, 4),
        ZIndex = ZIndex,
        Parent = Frame,
    })

    local Outline = New("Frame", {
        BackgroundColor3 = "OutlineColor",
        Position = UDim2.fromOffset(1, 1),
        Size = UDim2.new(1, -2, 1, -2),
        ZIndex = ZIndex,
        Parent = Holder,
    })

    if Corner and Corner > 0 then
        New("UICorner", {
            CornerRadius = UDim.new(0, Corner + 1),
            Parent = Holder,
        })
        New("UICorner", {
            CornerRadius = UDim.new(0, Corner),
            Parent = Outline,
        })
    end

    return Holder, Outline
end

function Library:AddDraggableLabel(...)
    local Params = select(1, ...)
    local Text
    local Icon
    local IconPosition = "left"

    if typeof(Params) == "table" then
        Text = Params.Text
        Icon = Params.Icon
        IconPosition = Params.IconPosition or "left"
    elseif typeof(Params) == "string" then
        Text = Params
        Icon = select(2, ...)
        IconPosition = select(3, ...) or "left"
    end

    if typeof(IconPosition) ~= "string" then
        IconPosition = "left"
    end

    IconPosition = string.lower(IconPosition)
    assert(IconPosition == "left" or IconPosition == "right", "Icon Position needs to be either 'left' or 'right'.")

    local DraggableLabel = {
        Connections = {},
        Destroyed = false
    }

    local IconImage
    local Label = New("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.XY,
        BackgroundColor3 = "BackgroundColor",
        Size = UDim2.fromOffset(0, 0),
        Position = UDim2.fromOffset(6, 6),
        Text = Text,
        TextSize = 15,
        ZIndex = 1,
        Parent = Floats,
    })

    table.insert(
        Library.Corners,
        New("UICorner", {
            CornerRadius = UDim.new(0, Library.CornerRadius),
            Parent = Label,
        })
    )

    local Padding = New("UIPadding", {
        PaddingBottom = UDim.new(0, 6),
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 6),
        Parent = Label,
    })
    table.insert(
        Library.Scales,
        New("UIScale", {
            Parent = Label,
        })
    )

    Library:AddOutline(Label)
    Library:MakeDraggable(Label, Label, true)

    function DraggableLabel:SetText(Text: string)
        Label.Text = Text
    end

    function DraggableLabel:SetIcon(NewIcon: string)
        Icon = NewIcon

        local IsNotEmpty = Icon and Trim(tostring(Icon)) ~= ""
        if IsNotEmpty then
            local CustomIcon = Library:GetCustomIcon(Icon)
            assert(CustomIcon, "Icon must be a valid Roblox asset or a valid URL or a valid lucide icon.")

            IconImage = if IconImage then Library:ApplyIcon(IconImage, CustomIcon) else Library:CreateIcon(CustomIcon, {
                ImageColor3 = "FontColor",
                Size = UDim2.fromOffset(16, 16),
                ZIndex = 2,
                Parent = Label,
            })
        end

        if IconImage then IconImage.Visible = IsNotEmpty end
        DraggableLabel:SetIconPosition(IconPosition)
    end

    function DraggableLabel:SetIconPosition(NewPosition: string)
        IconPosition = string.lower(NewPosition)
        assert(IconPosition == "left" or IconPosition == "right", "Icon Position needs to be either 'left' or 'right'.")

        local IsNotEmpty = Icon and Trim(tostring(Icon)) ~= ""
        Padding.PaddingLeft = UDim.new(0, (IsNotEmpty and IconPosition == "left") and 34 or 12)
        Padding.PaddingRight = UDim.new(0, (IsNotEmpty and IconPosition == "right") and 34 or 12)

        if IconImage then
            if IconPosition == "left" then
                IconImage.AnchorPoint = Vector2.new(0, 0.5)
                IconImage.Position = UDim2.new(0, -22, 0.5, 0)
            else
                IconImage.AnchorPoint = Vector2.new(1, 0.5)
                IconImage.Position = UDim2.new(1, 22, 0.5, 0)
            end
        end
    end

    function DraggableLabel:SetVisible(Visible: boolean)
        Label.Visible = Visible
    end

    DraggableLabel:SetIcon(Icon)
    DraggableLabel.Label = Label

    if not table.find(Library.DraggableElements, Label) then
        table.insert(Library.DraggableElements, Label)
    end

    PositionDraggable(Label, Label.Position)

    function DraggableLabel:Destroy()
        DraggableLabel.Destroyed = true

        if DraggableLabel.Connections then
            for _, connection in DraggableLabel.Connections do
                connection:Disconnect()
            end
        end

        local ElemIdx = table.find(Library.DraggableElements, Label)
        if ElemIdx then
            table.remove(Library.DraggableElements, ElemIdx)
        end

        if Label then
            Label:Destroy()
        end
    end

    return DraggableLabel
end

function Library:AddDraggableButton(...)
    local Params = select(1, ...)

    local Text
    local Func
    local ExcludeScaling
    local ExcludeDragging

    if typeof(Params) == "table" then
        Text = Params.Text
        Func = Params.Callback or Params.Func
        ExcludeScaling = Params.ExcludeScaling
        ExcludeDragging = Params.ExcludeDragging
    elseif typeof(Params) == "string" then
        Text = Params
        Func = select(2, ...)
        ExcludeScaling = select(3, ...)
        ExcludeDragging = select(4, ...)
    end

    local DraggableButton = {
        Connections = {},
        Destroyed = false
    }

    local Button = New("TextButton", {
        BackgroundColor3 = "BackgroundColor",
        Position = UDim2.fromOffset(6, 6),
        TextSize = 16,
        ZIndex = 1,
        Parent = Floats,
    })
    table.insert(
        Library.Corners,
        New("UICorner", {
            CornerRadius = UDim.new(0, Library.CornerRadius),
            Parent = Button,
        })
    )
    if not ExcludeScaling then
        table.insert(
            Library.Scales,
            New("UIScale", {
                Parent = Button,
            })
        )
    end
    Library:AddOutline(Button)

    local PressPosition
    Button.InputBegan:Connect(function(Input: InputObject)
        if IsMouseInput(Input) then
            PressPosition = Button.AbsolutePosition
        end
    end)
    Button.Activated:Connect(function()
        if PressPosition and (Button.AbsolutePosition - PressPosition).Magnitude > 10 then
            return
        end

        Library:SafeCallback(Func, DraggableButton)
    end)

    function DraggableButton:SetText(Text: string)
        local X, Y = Library:GetTextBounds(Text, Library.Scheme.Font, 16)

        Button.Text = Text
        Button.Size = UDim2.fromOffset(X * 2, Y * 2)
    end

    if not ExcludeDragging then
        Library:MakeDraggable(Button, Button, true)
    end
    DraggableButton:SetText(Text)
    DraggableButton.Button = Button

    if not table.find(Library.DraggableElements, Button) then
        table.insert(Library.DraggableElements, Button)
    end

    PositionDraggable(Button, Button.Position)

    function DraggableButton:Destroy()
        DraggableButton.Destroyed = true

        if DraggableButton.Connections then
            for _, connection in DraggableButton.Connections do
                connection:Disconnect()
            end
        end

        local ElemIdx = table.find(Library.DraggableElements, Button)
        if ElemIdx then
            table.remove(Library.DraggableElements, ElemIdx)
        end

        if Button then
            Button:Destroy()
        end
    end

    return DraggableButton
end

function Library:AddDraggableMenu(Name: string)
    local Holder = New("Frame", {
        AutomaticSize = Enum.AutomaticSize.XY,
        BackgroundColor3 = "BackgroundColor",
        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.fromOffset(0, 0),
        ZIndex = 1,
        Parent = Floats,
    })
    table.insert(
        Library.Corners,
        New("UICorner", {
            CornerRadius = UDim.new(0, Library.CornerRadius),
            Parent = Holder,
        })
    )
    table.insert(
        Library.Scales,
        New("UIScale", {
            Parent = Holder,
        })
    )
    Library:AddOutline(Holder)

    local DividerLine = Library:MakeLine(Holder, {
        Position = UDim2.fromOffset(0, 34),
        Size = UDim2.new(1, 0, 0, 1),
    })

    local Label = New("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 34),
        Text = Name,
        TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = Holder,
    })
    local LabelPadding = New("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        Parent = Label,
    })

    local Container = New("Frame", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 35),
        Size = UDim2.new(1, 0, 1, -35),
        Parent = Holder,
    })
    New("UIListLayout", {
        Padding = UDim.new(0, 7),
        Parent = Container,
    })
    New("UIPadding", {
        PaddingBottom = UDim.new(0, 7),
        PaddingLeft = UDim.new(0, 7),
        PaddingRight = UDim.new(0, 7),
        PaddingTop = UDim.new(0, 7),
        Parent = Container,
    })

    Library:MakeDraggable(Holder, Label, true)

    if not table.find(Library.DraggableElements, Holder) then
        table.insert(Library.DraggableElements, Holder)
    end

    PositionDraggable(Holder, Holder.Position)

    return Holder, Container, Label, DividerLine, LabelPadding
end

function Library:AddDraggableImageButton(...)
    local Params = select(1, ...)

    local Icon
    local IconSize
    local Func
    local ExcludeScaling
    local ExcludeDragging

    if typeof(Params) == "table" then
        Icon = Params.Icon
        IconSize = Params.IconSize or 24
        Func = Params.Callback or Params.Func
        ExcludeScaling = Params.ExcludeScaling
        ExcludeDragging = Params.ExcludeDragging
    elseif typeof(Params) == "string" or typeof(Params) == "number" then
        Icon = Params
        IconSize = select(2, ...)
        Func = select(3, ...)
        ExcludeScaling = select(4, ...)
        ExcludeDragging = select(5, ...)
    end

    local DraggableImageButton = {}

    local Button = New("TextButton", {
        BackgroundColor3 = "BackgroundColor",
        Position = UDim2.fromOffset(6, 6),
        Size = UDim2.fromOffset(IconSize + 12, IconSize + 12),
        Text = "",
        ZIndex = 1,
        Parent = Floats,
    })

    local IconImage = Library:CreateIcon(nil, {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(IconSize, IconSize),
        ImageColor3 = "FontColor",
        ZIndex = 2,
        Parent = Button,
    })

    table.insert(
        Library.Corners,
        New("UICorner", {
            CornerRadius = UDim.new(0, Library.CornerRadius),
            Parent = Button,
        })
    )
    if not ExcludeScaling then
        table.insert(
            Library.Scales,
            New("UIScale", {
                Parent = Button,
            })
        )
    end
    Library:AddOutline(Button)

    local PressPosition
    Button.InputBegan:Connect(function(Input: InputObject)
        if IsMouseInput(Input) then
            PressPosition = Button.AbsolutePosition
        end
    end)
    Button.Activated:Connect(function()
        if PressPosition and (Button.AbsolutePosition - PressPosition).Magnitude > 10 then
            return
        end

        Library:SafeCallback(Func, DraggableImageButton)
    end)

    function DraggableImageButton:SetIcon(NewIcon: string)
        Icon = NewIcon or Icon

        local CustomIcon = Library:GetCustomIcon(Icon)
        assert(CustomIcon, "Icon must be a valid Roblox asset or a valid URL or a valid lucide icon.")

        IconImage = Library:ApplyIcon(IconImage, CustomIcon)
    end

    function DraggableImageButton:SetIconSize(NewSize: number)
        IconSize = NewSize
        IconImage.Size = UDim2.fromOffset(IconSize, IconSize)
        Button.Size = UDim2.fromOffset(IconSize + 12, IconSize + 12)
    end

    if not ExcludeDragging then
        Library:MakeDraggable(Button, Button, true)
    end
    DraggableImageButton:SetIcon(Icon)
    DraggableImageButton.Button = Button

    if not table.find(Library.DraggableElements, Button) then
        table.insert(Library.DraggableElements, Button)
    end

    PositionDraggable(Button, Button.Position)

    return DraggableImageButton
end

--// Watermark - Deprecated \\--
do
    local WatermarkLabel = Library:AddDraggableLabel("")
    WatermarkLabel:SetVisible(false)

    function Library:SetWatermark(Text: string)
        warn("Watermark is deprecated, please use Library:AddDraggableLabel instead.")
        WatermarkLabel:SetText(Text)
    end

    function Library:SetWatermarkVisibility(Visible: boolean)
        warn("Watermark is deprecated, please use Library:AddDraggableLabel instead.")
        WatermarkLabel:SetVisible(Visible)
    end
end

--// Context Menu \\--
local CurrentMenu

local function CloseMenus(Until: any?, ShouldClose: ((Menu: any) -> boolean)?)
    local Closed = {}

    while CurrentMenu and CurrentMenu ~= Until and not Closed[CurrentMenu] do
        local Menu = CurrentMenu
        if ShouldClose and not ShouldClose(Menu) then
            break
        end

        Closed[Menu] = true
        Menu:Close()
    end
end

function Library:AddContextMenu(
    Holder: GuiObject,
    Size: UDim2 | () -> (),
    Offset: { [number]: number } | () -> {},
    List: number?,
    ActiveCallback: (Active: boolean) -> ()?,
    IgnoreCornerRadius: boolean?,
    SpecificCornersOnly: ("top" | "bottom" | "no_left" | "no_top_left")?, -- stupid way of doing this
    AnimationType: ("Dropdown" | "KeyPicker" | "ColorPicker" | "none")?
)
    local Menu
    local HolderGui = Holder:FindFirstAncestorOfClass("ScreenGui")
    local ParentGui = Overlay
    if HolderGui and HolderGui ~= ScreenGui and Library.ActiveLoading and HolderGui == Library.ActiveLoading.ScreenGui then
        ParentGui = HolderGui
    end

    if List then
        Menu = New("ScrollingFrame", {
            AutomaticCanvasSize = Enum.AutomaticSize.None,
            AutomaticSize = List == 1 and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
            BackgroundColor3 = "BackgroundColor",
            BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
            CanvasSize = UDim2.fromOffset(0, 0),
            ScrollBarImageColor3 = "OutlineColor",
            ScrollBarThickness = List == 2 and 2 or 0,
            Size = typeof(Size) == "function" and UDim2.new() or Size,
            TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
            Visible = false,
            ZIndex = 1,
            Parent = ParentGui,
        })
    else
        Menu = New("Frame", {
            BackgroundColor3 = "BackgroundColor",
            Size = typeof(Size) == "function" and UDim2.new() or Size,
            Visible = false,
            ZIndex = 1,
            Parent = ParentGui,
        })
    end
    table.insert(
        Library.Scales,
        New("UIScale", {
            Parent = Menu,
        })
    )

    New("UIStroke", {
        Color = "OutlineColor",
        Parent = Menu,
    })

    local Corner;
    if IgnoreCornerRadius ~= true then
        if SpecificCornersOnly == "top" then
            Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, Library.CornerRadius / 2),
                TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomRightRadius = UDim.new(0, 0),
                BottomLeftRadius = UDim.new(0, 0),
                Parent = Menu,
            }); table.insert(Library.SpecificCorners, Corner)
        elseif SpecificCornersOnly == "bottom" then
            Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, 0),
                TopRightRadius = UDim.new(0, 0),
                BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Menu,
            }); table.insert(Library.SpecificCorners, Corner)
        elseif SpecificCornersOnly == "no_left" then
            Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, 0),
                TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomLeftRadius = UDim.new(0, 0),
                Parent = Menu,
            }); table.insert(Library.SpecificCorners, Corner)
        elseif SpecificCornersOnly == "no_top_left" then
            Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, 0),
                TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Menu,
            }); table.insert(Library.SpecificCorners, Corner)
        else
            Corner = New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Menu,
            }); table.insert(Library.Corners, Corner)
        end
    end

    local Table = {
        Connections = {},
        Destroyed = false,

        Active = false,
        ActiveCallback = ActiveCallback,

        Holder = Holder,
        Menu = Menu,
        Corner = Corner,

        List = nil,
        Signal = nil,
        SizeSignal = nil,

        Size = Size,
        Offset = Offset,
        AutoSizeY = List == 1,

        OpenCloseTween = nil,
        Animated = function()
            if not AnimationType or AnimationType == "none" then
                return false
            end

            if not (Library.Animations and Library.Animations[AnimationType] == true) then
                return false
            end

            return true, Library[string.format("%sTransitionInfo", AnimationType)] or TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
    }

    if List == 1 then
        Table.List = New("UIListLayout", {
            Parent = Menu,
        })
    end

    local function GetTargetSize()
        return typeof(Table.Size) == "function" and Table.Size() or Table.Size
    end

    local function SetPosition()
        local OffsetValue = typeof(Table.Offset) == "function" and Table.Offset() or Table.Offset

        Menu.Position = UDim2.fromOffset(
            math.floor(Holder.AbsolutePosition.X + OffsetValue[1]),
            math.floor(Holder.AbsolutePosition.Y + OffsetValue[2])
        )
    end

    function Table:Open()
        if CurrentMenu == Table then
            return
        end

        local NestedParent = nil
        local Check = CurrentMenu
        while Check do
            if Holder:IsDescendantOf(Check.Menu) then
                NestedParent = Check
                break
            end
            Check = Check.ParentMenu
        end

        CloseMenus(NestedParent)

        Table.ParentMenu = NestedParent
        CurrentMenu = Table
        Table.Active = true
        Menu.ZIndex = NestedParent and NestedParent.Menu.ZIndex + 1 or 1

        local TargetParent = if ParentGui == Overlay then Overlay else ParentGui
        Menu.Parent = nil
        Menu.Parent = TargetParent

        SetPosition()
        local TargetSize = GetTargetSize()

        if typeof(ActiveCallback) == "function" then
            Library:SafeCallback(ActiveCallback, true)
        end

        if Table.OpenCloseTween then
            StopTween(Table.OpenCloseTween, true)
            Table.OpenCloseTween = nil
        end

        local IsAnimated, TweenInfo = Table.Animated()
        if IsAnimated == true then
            local OpenSize = TargetSize
            if Table.AutoSizeY then
                local FullHeight = Menu.AbsoluteSize.Y / Library.DPIScale

                Menu.AutomaticSize = Enum.AutomaticSize.None
                OpenSize = UDim2.new(TargetSize.X.Scale, TargetSize.X.Offset, 0, FullHeight)
            end

            Menu.Size = UDim2.new(OpenSize.X.Scale, OpenSize.X.Offset, 0, 0)
            Menu.Visible = true

            local Tween = TweenService:Create(Menu, TweenInfo, { Size = OpenSize })
            Table.OpenCloseTween = Tween

            Tween.Completed:Once(function()
                if Table.OpenCloseTween == Tween then
                    StopTween(Table.OpenCloseTween, true)
                    Table.OpenCloseTween = nil

                    if Table.AutoSizeY then
                        Menu.AutomaticSize = Enum.AutomaticSize.Y
                    end
                end
            end)

            Tween:Play()
        else
            Menu.Size = TargetSize
            Menu.Visible = true
        end

        Table.SizeSignal = Holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
            if not Table.AutoSizeY and not Table.OpenCloseTween then
                Menu.Size = GetTargetSize()
            end
        end)

        Table.Signal = Holder:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
            SetPosition()

            local HolderAllowed = Table.ParentMenu ~= nil or Library:IsInsideFrame(Library.WindowContainer, Holder)
            if not HolderAllowed then
                for _, Surface in Library.DraggableElements do
                    if not (Surface and Library:IsInsideFrame(Surface, Holder)) then
                        continue
                    end

                    HolderAllowed = true
                    break
                end
            end

            if not HolderAllowed and Table.Active then
                Table:Close()
            end
        end)
    end

    function Table:Close()
        if CurrentMenu ~= Table then
            return
        end

        if Table.Signal then
            Table.Signal:Disconnect()
            Table.Signal = nil
        end

        if Table.SizeSignal then
            Table.SizeSignal:Disconnect()
            Table.SizeSignal = nil
        end

        Table.Active = false
        CurrentMenu = Table.ParentMenu
        Table.ParentMenu = nil

        if typeof(ActiveCallback) == "function" then
            Library:SafeCallback(ActiveCallback, false)
        end

        if Table.OpenCloseTween then
            StopTween(Table.OpenCloseTween, true)
            Table.OpenCloseTween = nil
        end

        local IsAnimated, TweenInfo = Table.Animated()
        if IsAnimated == true then
            if Table.AutoSizeY then
                Menu.AutomaticSize = Enum.AutomaticSize.None
            end

            local CurrentSize = Menu.Size
            local CollapsedSize = UDim2.new(CurrentSize.X.Scale, CurrentSize.X.Offset, 0, 0)

            local Tween = TweenService:Create(Menu, TweenInfo, { Size = CollapsedSize })
            Table.OpenCloseTween = Tween

            Tween.Completed:Once(function()
                if Table.OpenCloseTween == Tween then
                    StopTween(Table.OpenCloseTween, true)
                    Table.OpenCloseTween = nil

                    Menu.Visible = false
                    if Table.AutoSizeY then
                        Menu.AutomaticSize = Enum.AutomaticSize.Y
                    end
                end
            end)

            Tween:Play()
        else
            Menu.Visible = false
        end
    end

    function Table:Toggle()
        if Table.Active then
            Table:Close()
        else
            Table:Open()
        end
    end

    function Table:SetSize(Size)
        Table.Size = Size

        if typeof(Size) ~= "function" or Table.Active then
            Menu.Size = GetTargetSize()
        end
    end

    function Table:SetPosition(Offset)
        Table.Offset = Offset

        if Table.Active then
            SetPosition()
        end
    end

    function Table:Destroy()
        Table.Destroyed = true

        if Table.Connections then
            for _, Connection in Table.Connections do
                Connection:Disconnect()
            end
        end

        if Table.Active then
            CloseMenus(Table)
            Table:Close()
        end

        if Table.OpenCloseTween then
            StopTween(Table.OpenCloseTween, true)
            Table.OpenCloseTween = nil
        end

        local MenuIndex = table.find(Library.ContextMenus, Table)
        if MenuIndex then
            table.remove(Library.ContextMenus, MenuIndex)
        end

        if Menu then
            Menu:Destroy()
        end
    end

    table.insert(Library.ContextMenus, Table)
    return Table
end

Library:GiveSignal(UserInputService.InputBegan:Connect(function(Input: InputObject)
    if Library.Unloaded then
        return
    end

    if IsClickInput(Input, true) then
        local Location = Input.Position

        CloseMenus(nil, function(Menu)
            return not (Library:MouseIsOverFrame(Menu.Menu, Location) or Library:MouseIsOverFrame(Menu.Holder, Location))
        end)
    end
end))

--// Tooltip \\--
local TooltipLabel = New("TextLabel", {
    BackgroundColor3 = "BackgroundColor",
    TextSize = 14,
    TextWrapped = true,
    Visible = false,
    ZIndex = 30,
    Parent = ScreenGui,
})
New("UIPadding", {
    PaddingBottom = UDim.new(0, 2),
    PaddingLeft = UDim.new(0, 4),
    PaddingRight = UDim.new(0, 4),
    PaddingTop = UDim.new(0, 2),
    Parent = TooltipLabel,
})
table.insert(
    Library.Scales,
    New("UIScale", {
        Parent = TooltipLabel,
    })
)
New("UIStroke", {
    Color = "OutlineColor",
    Parent = TooltipLabel,
})
table.insert(
    Library.Corners,
    New("UICorner", {
        CornerRadius = UDim.new(0, Library.CornerRadius / 2),
        Parent = TooltipLabel,
    })
)

local TooltipMeasureId = 0
local LastTooltipText = ""
local LastTooltipMaxWidth = 0

local function UpdateTooltipSize(Force: boolean?)
    if Library.Unloaded or not TooltipLabel.Visible then
        return
    end

    local MaxWidth = math.max(
        40,
        (workspace.CurrentCamera.ViewportSize.X - TooltipLabel.AbsolutePosition.X - 8) / Library.DPIScale
    )

    if
        not Force
        and TooltipLabel.Text == LastTooltipText
        and math.abs(MaxWidth - LastTooltipMaxWidth) < 1
        and TooltipLabel.Size.X.Offset > 0
    then
        return
    end

    TooltipMeasureId += 1
    local MeasureId = TooltipMeasureId
    local Text = TooltipLabel.Text

    local X, Y = Library:GetTextBounds(Text, TooltipLabel.FontFace, TooltipLabel.TextSize, MaxWidth)
    if MeasureId ~= TooltipMeasureId or TooltipLabel.Text ~= Text then
        return
    end

    LastTooltipText = Text
    LastTooltipMaxWidth = MaxWidth
    TooltipLabel.Size = UDim2.fromOffset(X + 8, Y + 4)
end

TooltipLabel:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
    UpdateTooltipSize(false)
end)

local CurrentHoverInstance
function Library:AddTooltip(InfoStr: string, DisabledInfoStr: string, HoverInstance: GuiObject)
    local TooltipTable = {
        Disabled = false,
        Hovering = false,
        Signals = {},
    }

    local function DoHover()
        if
            CurrentHoverInstance == HoverInstance
            or Library.ActiveDialog
            or (CurrentMenu and not HoverInstance:IsDescendantOf(CurrentMenu.Menu) and Library:MouseIsOverFrame(CurrentMenu.Menu, Mouse))
            or (TooltipTable.Disabled and typeof(DisabledInfoStr) ~= "string")
            or (not TooltipTable.Disabled and typeof(InfoStr) ~= "string")
        then
            return
        end
        CurrentHoverInstance = HoverInstance

        local HolderGui = HoverInstance:FindFirstAncestorOfClass("ScreenGui")
        if HolderGui and HolderGui ~= ScreenGui and Library.ActiveLoading and HolderGui == Library.ActiveLoading.ScreenGui then
            TooltipLabel.Parent = HolderGui
        else
            TooltipLabel.Parent = ScreenGui
        end

        TooltipLabel.Text = TooltipTable.Disabled and DisabledInfoStr or InfoStr
        TooltipLabel.Position = UDim2.fromOffset(
            Mouse.X + (Library.ShowCustomCursor and 8 or 14),
            Mouse.Y + (Library.ShowCustomCursor and 8 or 12)
        )
        TooltipLabel.Visible = true
        UpdateTooltipSize(true)

        while
            (Library.Toggled or Library.ActiveLoading)
            and not Library.ActiveDialog
            and Library:MouseIsOverFrame(HoverInstance, Mouse)
            and not (CurrentMenu and not HoverInstance:IsDescendantOf(CurrentMenu.Menu) and Library:MouseIsOverFrame(CurrentMenu.Menu, Mouse))
        do
            TooltipLabel.Position = UDim2.fromOffset(
                Mouse.X + (Library.ShowCustomCursor and 8 or 14),
                Mouse.Y + (Library.ShowCustomCursor and 8 or 12)
            )

            RunService.RenderStepped:Wait()
        end

        TooltipLabel.Visible = false
        CurrentHoverInstance = nil
    end

    local function GiveSignal(Connection: RBXScriptConnection | RBXScriptSignal)
        local ConnectionType = typeof(Connection)
        if Connection and (ConnectionType == "RBXScriptConnection" or ConnectionType == "RBXScriptSignal") then
            table.insert(TooltipTable.Signals, Connection)
        end

        return Connection
    end

    GiveSignal(HoverInstance.MouseEnter:Connect(DoHover))
    GiveSignal(HoverInstance.MouseMoved:Connect(DoHover))
    GiveSignal(HoverInstance.MouseLeave:Connect(function()
        if CurrentHoverInstance ~= HoverInstance then
            return
        end

        TooltipLabel.Visible = false
        CurrentHoverInstance = nil
    end))

    function TooltipTable:Destroy()
        for Index = #TooltipTable.Signals, 1, -1 do
            local Connection = table.remove(TooltipTable.Signals, Index)
            if Connection and Connection.Connected then
                Connection:Disconnect()
            end
        end

        if CurrentHoverInstance == HoverInstance then
            if TooltipLabel then
                TooltipLabel.Visible = false
            end

            CurrentHoverInstance = nil
        end
    end

    table.insert(Tooltips, TooltipLabel)
    return TooltipTable
end

function Library:OnUnload(Callback)
    table.insert(Library.UnloadSignals, Callback)
end

local BaseAddons, BaseGroupbox = {}, {}
do
    local Funcs = {}

    function Funcs:AddKeyPicker(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.KeyPicker)

        local ParentObj = self
        local ToggleLabel = ParentObj.TextLabel

        if ParentObj.Type == "Button" or ParentObj.Type == "SubButton" then
            assert(Info.Mode == "Press", "KeyPicker on Buttons can only be applied with the 'Press' mode.")

            ToggleLabel = ParentObj.Base
        end

        local KeyPicker = {
            Connections = {},

            Text = Info.Text,
            Value = Info.Default, -- Key
            Modifiers = Info.DefaultModifiers, -- Modifiers
            DisplayValue = Info.Default, -- Picker Text

            Blacklisted = Info.Blacklisted,
            BlacklistedModifiers = Info.BlacklistedModifiers,
            Whitelisted = Info.Whitelisted,
            WhitelistedModifiers = Info.WhitelistedModifiers,

            Toggled = false,
            Mode = Info.Mode,
            SyncToggleState = Info.SyncToggleState,

            NoUI = Info.NoUI == true,
            MenuVisible = Info.NoUI ~= true,

            Callback = Info.Callback,
            ChangedCallback = Info.ChangedCallback,
            Changed = Info.Changed,
            Clicked = Info.Clicked,

            Type = "KeyPicker",
            Idx = Idx,
        }

        if KeyPicker.Mode == "Press" then
            assert(ParentObj.Type == "Label" or ParentObj.Type == "Button" or ParentObj.Type == "SubButton", "KeyPicker with the mode 'Press' can be only applied on Labels and Buttons.")

            KeyPicker.SyncToggleState = false
            Info.Modes = { "Press" }
            Info.Mode = "Press"
        end

        if KeyPicker.SyncToggleState then
            Info.Modes = { "Toggle", "Hold" }

            if not table.find(Info.Modes, Info.Mode) then
                Info.Mode = "Toggle"
            end
        end

        local Picking = false
        local IsForButton = ParentObj.Type == "Button" or ParentObj.Type == "SubButton"

        -- Special Keys
        local SpecialKeys = {
            ["MB1"] = Enum.UserInputType.MouseButton1,
            ["MB2"] = Enum.UserInputType.MouseButton2,
            ["MB3"] = Enum.UserInputType.MouseButton3,
        }

        local SpecialKeysInput = {
            [Enum.UserInputType.MouseButton1] = "MB1",
            [Enum.UserInputType.MouseButton2] = "MB2",
            [Enum.UserInputType.MouseButton3] = "MB3",
        }

        -- Modifiers
        local Modifiers = {
            ["LAlt"] = Enum.KeyCode.LeftAlt,
            ["RAlt"] = Enum.KeyCode.RightAlt,

            ["LCtrl"] = Enum.KeyCode.LeftControl,
            ["RCtrl"] = Enum.KeyCode.RightControl,

            ["LShift"] = Enum.KeyCode.LeftShift,
            ["RShift"] = Enum.KeyCode.RightShift,

            ["Tab"] = Enum.KeyCode.Tab,
            ["CapsLock"] = Enum.KeyCode.CapsLock,
        }

        local ModifiersInput = {
            [Enum.KeyCode.LeftAlt] = "LAlt",
            [Enum.KeyCode.RightAlt] = "RAlt",

            [Enum.KeyCode.LeftControl] = "LCtrl",
            [Enum.KeyCode.RightControl] = "RCtrl",

            [Enum.KeyCode.LeftShift] = "LShift",
            [Enum.KeyCode.RightShift] = "RShift",

            [Enum.KeyCode.Tab] = "Tab",
            [Enum.KeyCode.CapsLock] = "CapsLock",
        }

        local IsModifierInput = function(Input)
            return Input.UserInputType == Enum.UserInputType.Keyboard and ModifiersInput[Input.KeyCode] ~= nil
        end

        local GetActiveModifiers = function()
            local ActiveModifiers = {}

            for Name, Input in Modifiers do
                if table.find(ActiveModifiers, Name) then
                    continue
                end
                if not UserInputService:IsKeyDown(Input) then
                    continue
                end

                table.insert(ActiveModifiers, Name)
            end

            return ActiveModifiers
        end

        local AreModifiersHeld = function(Required)
            if not (typeof(Required) == "table" and GetTableSize(Required) > 0) then
                return true
            end

            local ActiveModifiers = GetActiveModifiers()
            local Holding = true

            for _, Name in Required do
                if table.find(ActiveModifiers, Name) then
                    continue
                end

                Holding = false
                break
            end

            return Holding
        end

        local IsInputDown = function(Input)
            if not Input then
                return false
            end

            if SpecialKeysInput[Input.UserInputType] ~= nil then
                return UserInputService:IsMouseButtonPressed(Input.UserInputType)
                    and not UserInputService:GetFocusedTextBox()
            elseif Input.UserInputType == Enum.UserInputType.Keyboard then
                return UserInputService:IsKeyDown(Input.KeyCode) and not UserInputService:GetFocusedTextBox()
            else
                return false
            end
        end

        local ConvertToInputModifiers = function(CurrentModifiers)
            local InputModifiers = {}

            for _, name in CurrentModifiers do
                table.insert(InputModifiers, Modifiers[name])
            end

            return InputModifiers
        end

        local VerifyModifiers = function(CurrentModifiers)
            if typeof(CurrentModifiers) ~= "table" then
                return {}
            end

            local ValidModifiers = {}

            for _, name in CurrentModifiers do
                if not Modifiers[name] then
                    continue
                end

                table.insert(ValidModifiers, name)
            end

            return ValidModifiers
        end

        KeyPicker.Modifiers = VerifyModifiers(KeyPicker.Modifiers)

        local SlideOverflow = true
        local LastDisplayText = nil
        local MaxPickerWidth = 85
        local SlidingLabel

        local SlideForwardTween
        local SlideBackTween
        local WipeTween
        local Hovering = false
        local KeyTransitioning = false
        local HandleForwardTween = function(State)
            if State ~= Enum.PlaybackState.Completed then
                return
            end

            task.wait(1.5)
            if SlideBackTween then
                SlideBackTween:Play()
            end
        end

        local HandleBackTween = function(State)
            if State ~= Enum.PlaybackState.Completed then
                return
            end

            task.wait(1.5)
            if SlideForwardTween then
                SlideForwardTween:Play()
            end
        end

        local SlideForwardConn, SlideBackConn
        local CancelSlidingTweens = function()
            if SlideForwardConn then
                SlideForwardConn:Disconnect()
                SlideForwardConn = nil
            end

            if SlideBackConn then
                SlideBackConn:Disconnect()
                SlideBackConn = nil
            end

            if SlideForwardTween then
                StopTween(SlideForwardTween, true)
                SlideForwardTween = nil
            end

            if SlideBackTween then
                StopTween(SlideBackTween, true)
                SlideBackTween = nil
            end

            RunService.RenderStepped:Wait()
        end

        local Picker = New("TextButton", {
            BackgroundColor3 = "MainColor",
            Size = UDim2.fromOffset(21, 21),
            Text = (IsForButton and SlideOverflow) and "" or KeyPicker.Value,
            TextSize = 14,
            TextTransparency = 0.4,
            Parent = ToggleLabel,
        })

        if IsForButton and SlideOverflow then
            Picker.ClipsDescendants = true

            SlidingLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 1, 0),
                Position = UDim2.new(0, 0, 0, 0),
                Text = KeyPicker.Value,
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Center,
                Parent = Picker,
            })
        end

        New("UIStroke", {
            Color = "OutlineColor",
            Parent = Picker,
        })

        local PickerCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            Parent = Picker,
        }); table.insert(Library.SpecificCorners, PickerCorner)

        local PickerHoverTween = nil

        local function ApplyPickerTextTransparency(Transparency: number)
            StopTween(PickerHoverTween)
            PickerHoverTween = nil

            Picker.TextTransparency = Transparency
            if SlidingLabel then
                SlidingLabel.TextTransparency = Transparency
            end
        end

        local function TweenPickerTextTransparency(Transparency: number)
            StopTween(PickerHoverTween)

            PickerHoverTween = TweenService:Create(Picker, Library.TweenInfo, {
                TextTransparency = Transparency,
            })
            PickerHoverTween:Play()

            if SlidingLabel then
                TweenService:Create(SlidingLabel, Library.TweenInfo, {
                    TextTransparency = Transparency,
                }):Play()
            end
        end

        table.insert(KeyPicker.Connections, Picker.MouseEnter:Connect(function()
            Hovering = true

            if ParentObj.Disabled or KeyTransitioning then
                return
            end

            TweenPickerTextTransparency(0)
        end))

        table.insert(KeyPicker.Connections, Picker.MouseLeave:Connect(function()
            Hovering = false

            if ParentObj.Disabled or KeyTransitioning then
                return
            end

            TweenPickerTextTransparency(0.4)
        end))

        if IsForButton then
            local Holder = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 21),
                Parent = ToggleLabel.Parent,
            })

            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                Padding = UDim.new(0, 6),
                Parent = Holder,
            })

            New("UIFlexItem", {
                FlexMode = Enum.UIFlexMode.Fill,
                Parent = ToggleLabel,
            })

            ToggleLabel.Parent = Holder
            Picker.Parent = Holder

            Picker.Size = UDim2.new(0, 18, 1, 0)
        end

        local KeybindsToggle = { Normal = KeyPicker.Mode ~= "Toggle" }
        do
            local Holder = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 16),
                Text = "",
                Visible = not Info.NoUI,
                Parent = Library.KeybindContainer,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Holder,
                })
            )
            local ButtonStroke = New("UIStroke", {
                Color = "OutlineColor",
                Enabled = false,
                Parent = Holder,
            })
            local ButtonPadding = New("UIPadding", {
                Parent = Holder,
            })

            local Label = New("TextLabel", {
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(0, 1),
                Text = "",
                TextSize = 14,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = Holder,
            })

            local Checkbox = New("Frame", {
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundColor3 = "MainColor",
                Position = UDim2.fromScale(0, 0.5),
                Size = UDim2.fromOffset(14, 14),
                SizeConstraint = Enum.SizeConstraint.RelativeYY,
                Parent = Holder,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Checkbox,
                })
            )
            New("UIStroke", {
                Color = "OutlineColor",
                Parent = Checkbox,
            })

            local CheckImage = Library:CreateIcon(CheckIcon, {
                ImageColor3 = "FontColor",
                ImageTransparency = 1,
                Position = UDim2.fromOffset(2, 2),
                Size = UDim2.new(1, -4, 1, -4),
                Parent = Checkbox,
            })

            function KeybindsToggle:Display(State)
                if KeyPicker.Mode == "Press" then
                    Label.TextTransparency = 0.4
                    SetIconProperties(CheckImage, { ImageTransparency = 1 })
                    return
                end

                Label.TextTransparency = State and 0 or 0.5
                SetIconProperties(CheckImage, { ImageTransparency = State and 0 or 1 })
            end

            function KeybindsToggle:SetText(Text)
                Label.Text = Text
            end

            function KeybindsToggle:SetVisibility(Visibility)
                Holder.Visible = Visibility
            end

            function KeybindsToggle:SetNormal(Normal)
                KeybindsToggle.Normal = Normal

                local IsPress = KeyPicker.Mode == "Press"
                Holder.Active = not Normal or IsPress
                Checkbox.Visible = not Normal
                ButtonStroke.Enabled = IsPress
                Holder.BackgroundTransparency = IsPress and 0 or 1
                Holder.AutomaticSize = IsPress and Enum.AutomaticSize.X or Enum.AutomaticSize.None
                Holder.Size = IsPress and UDim2.fromOffset(0, 20) or UDim2.new(1, 0, 0, 16)
                ButtonPadding.PaddingLeft = UDim.new(0, IsPress and 8 or 0)
                ButtonPadding.PaddingRight = UDim.new(0, IsPress and 8 or 0)

                Label.AutomaticSize = Enum.AutomaticSize.X
                Label.Size = UDim2.fromScale(0, 1)
                Label.TextXAlignment = Enum.TextXAlignment.Left
                Label.Position = (not IsPress and not Normal) and UDim2.fromOffset(22, 0) or UDim2.fromOffset(0, 0)
            end

            KeyPicker.DoClick = function(...) end --// make luau lsp shut up
            table.insert(KeyPicker.Connections, Holder.MouseButton1Click:Connect(function()
                if KeyPicker.Mode == "Press" then
                    KeyPicker:DoClick()
                    return
                end

                if KeybindsToggle.Normal then
                    return
                end

                KeyPicker.Toggled = not KeyPicker.Toggled
                KeyPicker:DoClick()
                KeyPicker:Update()
            end))
            table.insert(KeyPicker.Connections, Holder.MouseEnter:Connect(function()
                if KeyPicker.Mode == "Press" and not ParentObj.Disabled then
                    Label.TextTransparency = 0
                end
            end))
            table.insert(KeyPicker.Connections, Holder.MouseLeave:Connect(function()
                if KeyPicker.Mode == "Press" then
                    Label.TextTransparency = 0.4
                end
            end))

            KeybindsToggle.Holder = Holder
            KeybindsToggle.Label = Label
            KeybindsToggle.Checkbox = Checkbox
            KeybindsToggle.Loaded = true
            table.insert(Library.KeybindToggles, KeybindsToggle)
        end

        local ModeButtons = {}
        local ModeCorners = {}
        local TotalModeButtons = GetTableSize(Info.Modes) + 1
        local MenuCornersOnly = if TotalModeButtons == 1 then "no_left" else "no_top_left"

        local MenuTable
        MenuTable = Library:AddContextMenu(Picker, UDim2.fromOffset(62, 0), function()
            return { Picker.AbsoluteSize.X + 1.5, 0.5 }
        end, 1, function(Active: boolean)
            local Half = UDim.new(0, Library.CornerRadius / 2)
            local Zero = UDim.new(0, 0)

            PickerCorner.TopLeftRadius = Half
            PickerCorner.BottomLeftRadius = Half
            PickerCorner.TopRightRadius = Active and Zero or Half
            PickerCorner.BottomRightRadius = Active and Zero or Half

            local MenuCorner = MenuTable and MenuTable.Corner
            if MenuCorner then
                if MenuCornersOnly == "no_left" then
                    MenuCorner.TopLeftRadius = Zero
                    MenuCorner.BottomLeftRadius = Zero
                    MenuCorner.TopRightRadius = Half
                    MenuCorner.BottomRightRadius = Half
                else
                    MenuCorner.TopLeftRadius = Zero
                    MenuCorner.TopRightRadius = Half
                    MenuCorner.BottomRightRadius = Half
                    MenuCorner.BottomLeftRadius = Half
                end
            end

            for _, Entry in ModeCorners do
                local Corner = Entry.Corner
                if Entry.Style == "single" then
                    Corner.TopLeftRadius = Zero
                    Corner.BottomLeftRadius = Zero
                    Corner.TopRightRadius = Half
                    Corner.BottomRightRadius = Half
                elseif Entry.Style == "first" then
                    Corner.TopLeftRadius = Zero
                    Corner.TopRightRadius = Half
                    Corner.BottomLeftRadius = Zero
                    Corner.BottomRightRadius = Zero
                elseif Entry.Style == "last" then
                    Corner.TopLeftRadius = Zero
                    Corner.TopRightRadius = Zero
                    Corner.BottomLeftRadius = Half
                    Corner.BottomRightRadius = Half
                end
            end
        end, false, MenuCornersOnly, "KeyPicker")
        KeyPicker.Menu = MenuTable

        for Index, Mode in Info.Modes do
            local ModeButton = {}

            local Button = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, IsForButton and 21 or (TotalModeButtons == 1 and 18 or 19)),
                Text = Mode,
                TextSize = 14,
                TextTransparency = 0.5,
                Parent = MenuTable.Menu,
            })

            if Index == 1 and TotalModeButtons == 1 then
                local Corner = New("UICorner", {
                    TopLeftRadius = UDim.new(0, 0),
                    TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
                    BottomLeftRadius = UDim.new(0, 0),
                    BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Button,
                })
                table.insert(Library.SpecificCorners, Corner)
                table.insert(ModeCorners, { Corner = Corner, Style = "single" })
            elseif Index == 1 then
                local Corner = New("UICorner", {
                    TopLeftRadius = UDim.new(0, 0),
                    TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
                    BottomLeftRadius = UDim.new(0, 0),
                    BottomRightRadius = UDim.new(0, 0),
                    Parent = Button,
                })
                table.insert(Library.SpecificCorners, Corner)
                table.insert(ModeCorners, { Corner = Corner, Style = "first" })
            elseif Index == TotalModeButtons then
                local Corner = New("UICorner", {
                    TopLeftRadius = UDim.new(0, 0),
                    TopRightRadius = UDim.new(0, 0),
                    BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
                    BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Button,
                })
                table.insert(Library.SpecificCorners, Corner)
                table.insert(ModeCorners, { Corner = Corner, Style = "last" })
            end

            function ModeButton:Select()
                for _, Button in ModeButtons do
                    Button:Deselect()
                end

                KeyPicker.Mode = Mode

                Button.BackgroundTransparency = 0
                Button.TextTransparency = 0

                MenuTable:Close()
                if KeyPicker.Update then
                    KeyPicker:Update()
                end
            end

            function ModeButton:Deselect()
                KeyPicker.Mode = nil

                Button.BackgroundTransparency = 1
                Button.TextTransparency = 0.5
            end

            table.insert(KeyPicker.Connections, Button.MouseButton1Click:Connect(function()
                ModeButton:Select()
            end))

            table.insert(KeyPicker.Connections, Button.MouseEnter:Connect(function()
                if KeyPicker.Mode == Mode then
                    return
                end

                TweenService:Create(Button, Library.TweenInfo, {
                    BackgroundTransparency = 0.7,
                    TextTransparency = 0.1,
                }):Play()
            end))

            table.insert(KeyPicker.Connections, Button.MouseLeave:Connect(function()
                if KeyPicker.Mode == Mode then
                    return
                end

                TweenService:Create(Button, Library.TweenInfo, {
                    BackgroundTransparency = 1,
                    TextTransparency = 0.5,
                }):Play()
            end))

            if KeyPicker.Mode == Mode then
                ModeButton:Select()
            end

            ModeButtons[Mode] = ModeButton
        end

        do
            local RemoveButton = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                LayoutOrder = TotalModeButtons,
                Size = UDim2.new(1, 0, 0, IsForButton and 21 or 19),
                Text = "Remove",
                TextSize = 14,
                TextTransparency = 0.5,
                Parent = MenuTable.Menu,
            })

            local Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, 0),
                TopRightRadius = UDim.new(0, 0),
                BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
                BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = RemoveButton,
            })
            table.insert(Library.SpecificCorners, Corner)
            table.insert(ModeCorners, { Corner = Corner, Style = "last" })

            table.insert(KeyPicker.Connections, RemoveButton.MouseButton1Click:Connect(function()
                MenuTable:Close()
                KeyPicker:SetValue({ "None", KeyPicker.Mode, {} })
            end))

            table.insert(KeyPicker.Connections, RemoveButton.MouseEnter:Connect(function()
                TweenService:Create(RemoveButton, Library.TweenInfo, {
                    BackgroundTransparency = 0.7,
                    TextTransparency = 0.1,
                }):Play()
            end))

            table.insert(KeyPicker.Connections, RemoveButton.MouseLeave:Connect(function()
                TweenService:Create(RemoveButton, Library.TweenInfo, {
                    BackgroundTransparency = 1,
                    TextTransparency = 0.5,
                }):Play()
            end))
        end

        local SetPickingState = function(State, SkipUpdate: boolean?)
            Picking = State
            Library.IsPicking = State

            if ParentObj then
                ParentObj.AnyKeyPickerPicking = Picking
            end

            if IsForButton then
                ToggleLabel.Visible = not Picking
                LastDisplayText = nil
                RunService.RenderStepped:Wait()
            end

            if SkipUpdate ~= true then
                (KeyPicker :: any):Update()
            end
        end

        function KeyPicker:Display(PickerText)
            if Library.Unloaded then
                return
            end

            local DisplayText = PickerText or KeyPicker.DisplayValue
            if IsForButton and SlideOverflow then
                local X, _Y = Library:GetTextBounds(
                    DisplayText,
                    Picker.FontFace,
                    Picker.TextSize,
                    10000
                )

                local OffsetScale = X + 9
                local TextChanged = LastDisplayText ~= DisplayText
                local LabelWidth

                SlidingLabel.Text = DisplayText
                LastDisplayText = DisplayText

                if Picking then
                    Picker.Size = UDim2.new(1, 0, 1, 0)
                    RunService.RenderStepped:Wait()
                    LabelWidth = Picker.AbsoluteSize.X

                    if LabelWidth <= 0 then
                        LabelWidth = MaxPickerWidth
                    end
                else
                    LabelWidth = math.min(OffsetScale, MaxPickerWidth)
                    Picker.Size = UDim2.new(0, LabelWidth, 1, 0)
                end

                if OffsetScale > LabelWidth then
                    SlidingLabel.TextXAlignment = Enum.TextXAlignment.Left
                    SlidingLabel.Size = UDim2.new(0, OffsetScale, 1, 0)

                    local OverflowDistance = OffsetScale - LabelWidth - 4.5
                    if OverflowDistance > 0 then
                        if TextChanged or not SlideForwardTween then
                            SlidingLabel.Position = UDim2.fromOffset(4.5, 0)
                            CancelSlidingTweens()

                            local Duration = math.max(OverflowDistance / 25, 0.35)
                            local TweenInfo = TweenInfo.new(
                                Duration,
                                Enum.EasingStyle.Linear,
                                Enum.EasingDirection.InOut
                            )

                            SlideForwardTween = TweenService:Create(SlidingLabel, TweenInfo, {
                                Position = UDim2.fromOffset(-OverflowDistance, 0),
                            })

                            SlideBackTween = TweenService:Create(SlidingLabel, TweenInfo, {
                                Position = UDim2.fromOffset(4.5, 0),
                            })

                            SlideForwardTween:Play()

                            if SlideForwardConn then
                                SlideForwardConn:Disconnect()
                            end

                            if SlideBackConn then
                                SlideBackConn:Disconnect()
                            end

                            SlideForwardConn = SlideForwardTween.Completed:Connect(HandleForwardTween)
                            SlideBackConn = SlideBackTween.Completed:Connect(HandleBackTween)
                        end
                    else
                        CancelSlidingTweens()

                        SlidingLabel.TextXAlignment = Enum.TextXAlignment.Center
                        SlidingLabel.Size = UDim2.new(1, 0, 1, 0)
                        SlidingLabel.Position = UDim2.new(0, 0, 0, 0)
                    end
                else
                    CancelSlidingTweens()

                    SlidingLabel.TextXAlignment = Enum.TextXAlignment.Center
                    SlidingLabel.Size = UDim2.new(1, 0, 1, 0)
                    SlidingLabel.Position = UDim2.new(0, 0, 0, 0)
                end
            else
                local X, Y = Library:GetTextBounds(
                    DisplayText,
                    Picker.FontFace,
                    Picker.TextSize,
                    ToggleLabel.AbsoluteSize.X / Library.DPIScale
                )
                local PickerSize = IsForButton and UDim2.new(0, X + 9, 1, 0) or UDim2.fromOffset(X + 9, 21)
                local IsAnimated = Library.Animations and Library.Animations.KeyPicker == true and Picker.Text ~= DisplayText

                if WipeTween then
                    StopTween(WipeTween, true)
                    WipeTween = nil

                    if not IsAnimated then
                        Picker.TextTransparency = ParentObj.Disabled and 0.8 or (Hovering and 0 or 0.4)
                        KeyTransitioning = false
                    end
                end

                if not IsAnimated then
                    Picker.Text = DisplayText
                    Picker.Size = PickerSize
                    return
                end

                StopTween(PickerHoverTween)
                PickerHoverTween = nil
                KeyTransitioning = true

                local WipeInfo = Library.KeyPickerTransitionInfo or TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                local WipeOut = TweenService:Create(Picker, WipeInfo, { TextTransparency = 1 })
                WipeTween = WipeOut

                WipeOut.Completed:Once(function()
                    if WipeTween ~= WipeOut then
                        return
                    end

                    Picker.Text = DisplayText
                    Picker.Size = PickerSize

                    local WipeIn = TweenService:Create(Picker, WipeInfo, {
                        TextTransparency = ParentObj.Disabled and 0.8 or (Hovering and 0 or 0.4),
                    })
                    WipeTween = WipeIn

                    WipeIn.Completed:Once(function()
                        if WipeTween == WipeIn then
                            WipeTween = nil
                            KeyTransitioning = false
                        end
                    end)

                    WipeIn:Play()
                end)

                WipeOut:Play()
            end
        end

        function KeyPicker:Update()
            local Disabled = ParentObj.Disabled == true

            if Disabled and Picking then
                SetPickingState(false, true)
            end

            KeyPicker:Display()

            Picker.Active = not Disabled
            ApplyPickerTextTransparency(Disabled and 0.8 or 0.4)

            if Disabled then
                if MenuTable.Active then
                    MenuTable:Close()
                end
            end

            if KeyPicker.Mode == "Toggle" and ParentObj.Type == "Toggle" and ParentObj.Disabled then
                KeybindsToggle:SetVisibility(false)
                return
            end

            local State = KeyPicker:GetState()
            local ShowToggle = Library.ShowToggleFrameInKeybinds and KeyPicker.Mode == "Toggle"

            if KeyPicker.SyncToggleState and ParentObj.Value ~= State then
                ParentObj:SetValue(State)
                State = KeyPicker:GetState()
            end

            if Info.NoUI then
                return
            end

            if KeybindsToggle.Loaded then
                if ShowToggle then
                    KeybindsToggle:SetNormal(false)
                else
                    KeybindsToggle:SetNormal(true)
                end

                KeybindsToggle:SetText(("[%s] %s (%s)"):format(KeyPicker.DisplayValue, KeyPicker.Text, KeyPicker.Mode))
                KeybindsToggle:SetVisibility(KeyPicker.MenuVisible ~= false)
                KeybindsToggle:Display(State)
            end
        end

        function KeyPicker:GetState()
            if KeyPicker.Mode == "Always" then
                return true
            elseif KeyPicker.Mode == "Hold" then
                local Key = KeyPicker.Value
                if Key == "None" then
                    return false
                end

                if not AreModifiersHeld(KeyPicker.Modifiers) then
                    return false
                end

                if Picking then
                    return false
                end

                if SpecialKeys[Key] ~= nil then
                    if Library.Toggled then
                        return false
                    end

                    return UserInputService:IsMouseButtonPressed(SpecialKeys[Key])
                        and not UserInputService:GetFocusedTextBox()
                else
                    return UserInputService:IsKeyDown(Enum.KeyCode[Key] :: any) and not UserInputService:GetFocusedTextBox()
                end
            else
                return KeyPicker.Toggled
            end
        end

        function KeyPicker:OnChanged(Func)
            KeyPicker.Changed = Func
        end

        function KeyPicker:OnClick(Func)
            KeyPicker.Clicked = Func
        end

        function KeyPicker:DoClick()
            if Picking or ParentObj.Disabled then
                return
            end

            if KeyPicker.Mode == "Press" then
                if KeyPicker.Toggled and Info.WaitForCallback == true then
                    return
                end

                KeyPicker.Toggled = true
            end

            Library:SafeCallback(KeyPicker.Callback, KeyPicker.Toggled)
            Library:SafeCallback(KeyPicker.Clicked, KeyPicker.Toggled)

            if IsForButton then
                Library:SafeCallback(ParentObj.Func, KeyPicker.Toggled)
            end

            if Library.ToggleKeybind == KeyPicker and Library.Toggle then
                Library:Toggle()
            end

            if KeyPicker.Mode == "Press" then
                KeyPicker.Toggled = false
            end
        end

        function KeyPicker:RunChanged(IsKeyValid, KeyCode)
            if ParentObj.Disabled then
                return
            end

            if IsKeyValid == nil or KeyCode == nil then
                IsKeyValid, KeyCode = pcall(function()
                    if KeyPicker.Value == "None" then
                        return nil
                    end

                    if SpecialKeys[KeyPicker.Value] == nil then
                        return Enum.KeyCode[KeyPicker.Value]
                    end

                    return SpecialKeys[KeyPicker.Value]
                end)
            end

            local NewModifiers = ConvertToInputModifiers(KeyPicker.Modifiers)
            Library:SafeCallback(KeyPicker.ChangedCallback, KeyCode, NewModifiers)
            Library:SafeCallback(KeyPicker.Changed, KeyCode, NewModifiers)
        end

        function KeyPicker:SetValue(Data)
            local Key, Mode, Modifiers = Data[1], Data[2], Data[3]

            local IsKeyValid, KeyCode = pcall(function()
                if Key == "None" then
                    Key = nil
                    return nil
                end

                if SpecialKeys[Key] == nil then
                    return Enum.KeyCode[Key]
                end

                return SpecialKeys[Key]
            end)

            if Key == nil then
                KeyPicker.Value = "None"
            elseif IsKeyValid then
                KeyPicker.Value = Key
            else
                KeyPicker.Value = "Unknown"
            end

            KeyPicker.Modifiers =
                VerifyModifiers(if typeof(Modifiers) == "table" then Modifiers else KeyPicker.Modifiers)
            KeyPicker.DisplayValue = if GetTableSize(KeyPicker.Modifiers) > 0
                then (table.concat(KeyPicker.Modifiers, " + ") .. " + " .. KeyPicker.Value)
                else KeyPicker.Value

            if ModeButtons[Mode] then
                ModeButtons[Mode]:Select()
            end

            KeyPicker:Update()
            KeyPicker:RunChanged(IsKeyValid, KeyCode)
        end

        function KeyPicker:SetText(Text)
            KeyPicker.Text = Text
            KeybindsToggle:SetText(Text)
            KeyPicker:Update()

            local KeybindMenu = Library.KeybindMenu
            if KeybindMenu and KeybindMenu.SettingsOpen then
                KeybindMenu:RefreshSettings()
            end
        end

        function KeyPicker:SetMenuVisibility(Visible: boolean)
            assert(typeof(Visible) == "boolean", "Visible must be a boolean")

            KeyPicker.MenuVisible = Visible
            KeyPicker:Update()

            local KeybindMenu = Library.KeybindMenu
            if KeybindMenu and KeybindMenu.SettingsOpen then
                KeybindMenu:RefreshSettings()
            end
        end

        table.insert(KeyPicker.Connections, Picker.MouseButton1Click:Connect(function()
            if Picking or Library.IsPicking or ParentObj.Disabled then
                return
            end

            SetPickingState(true)

            KeyPicker:Display("...")

            -- Wait for any input --
            local ActiveModifiers = {}
            local CurrentInput = nil

            local IsValidInput = function(InputObj)
                if InputObj.KeyCode == Enum.KeyCode.Escape then
                    return true
                end

                local IsMod = IsModifierInput(InputObj)
                local KeyName
                if SpecialKeysInput[InputObj.UserInputType] ~= nil then
                    KeyName = SpecialKeysInput[InputObj.UserInputType]
                elseif InputObj.UserInputType == Enum.UserInputType.Keyboard then
                    if IsMod then
                        KeyName = ModifiersInput[InputObj.KeyCode]
                    else
                        KeyName = InputObj.KeyCode.Name
                    end
                end

                if KeyName then
                    if IsMod then
                        if KeyPicker.WhitelistedModifiers and #KeyPicker.WhitelistedModifiers > 0 and not table.find(KeyPicker.WhitelistedModifiers, KeyName) then
                            return false
                        end

                        if KeyPicker.BlacklistedModifiers and table.find(KeyPicker.BlacklistedModifiers, KeyName) then
                            return false
                        end
                    else
                        if KeyPicker.Whitelisted and #KeyPicker.Whitelisted > 0 and not table.find(KeyPicker.Whitelisted, KeyName) then
                            return false
                        end

                        if KeyPicker.Blacklisted and table.find(KeyPicker.Blacklisted, KeyName) then
                            return false
                        end
                    end
                end

                return true
            end

            -- Wait for the first valid InputBegan --
            while true do
                local InputObj = UserInputService.InputBegan:Wait()
                if UserInputService:GetFocusedTextBox() ~= nil then
                    SetPickingState(false)
                    return
                end

                if IsValidInput(InputObj) then
                    CurrentInput = InputObj
                    break
                end
            end

            -- If it's a modifier key, we wait for either its release or another input --
            while IsModifierInput(CurrentInput) do
                if CurrentInput.KeyCode == Enum.KeyCode.Escape then
                    break
                end

                -- Display the current state including the current modifier key --
                local ModName = ModifiersInput[CurrentInput.KeyCode]
                if ModName then
                    local text = if #ActiveModifiers > 0 then table.concat(ActiveModifiers, " + ") .. " + " .. ModName .. " + ..." else ModName .. " + ..."
                    KeyPicker:Display(text)
                end

                local NextInput = nil
                local Released = false

                local BeganConn
                local EndedConn

                BeganConn = UserInputService.InputBegan:Connect(function(InputObj)
                    if UserInputService:GetFocusedTextBox() ~= nil then
                        return
                    end
                    if IsValidInput(InputObj) then
                        NextInput = InputObj
                    end
                end)

                EndedConn = UserInputService.InputEnded:Connect(function(InputObj)
                    if InputObj.KeyCode == CurrentInput.KeyCode then
                        Released = true
                    end
                end)

                repeat
                    task.wait()
                until Released or NextInput or UserInputService:GetFocusedTextBox() ~= nil or Library.Unloaded

                if BeganConn then BeganConn:Disconnect() end
                if EndedConn then EndedConn:Disconnect() end

                if UserInputService:GetFocusedTextBox() ~= nil or Library.Unloaded then
                    SetPickingState(false)
                    return
                end

                if Released then
                    break -- Use modifier key as bind
                elseif NextInput then
                    -- Add another modifier or continue to normal key
                    local OldModName = ModifiersInput[CurrentInput.KeyCode]
                    if OldModName and not table.find(ActiveModifiers, OldModName) then
                        ActiveModifiers[#ActiveModifiers + 1] = OldModName
                    end

                    CurrentInput = NextInput
                    if CurrentInput.KeyCode == Enum.KeyCode.Escape then
                        break
                    end
                end
            end

            local Key = "Unknown"
            if SpecialKeysInput[CurrentInput.UserInputType] ~= nil then
                Key = SpecialKeysInput[CurrentInput.UserInputType]
            elseif CurrentInput.UserInputType == Enum.UserInputType.Keyboard then
                Key = CurrentInput.KeyCode == Enum.KeyCode.Escape and "None" or CurrentInput.KeyCode.Name
            end

            ActiveModifiers = if CurrentInput.KeyCode == Enum.KeyCode.Escape or Key == "Unknown" then {} else ActiveModifiers

            KeyPicker.Toggled = if ParentObj.Type == "Toggle" then ParentObj.Value else false
            KeyPicker:SetValue({ Key, KeyPicker.Mode, ActiveModifiers })

            repeat
                task.wait()
            until not IsInputDown(CurrentInput) or UserInputService:GetFocusedTextBox()

            SetPickingState(false)
        end))

        table.insert(KeyPicker.Connections, Picker.MouseButton2Click:Connect(function()
            if ParentObj.Disabled then
                return
            end

            MenuTable:Toggle()
        end))

        table.insert(KeyPicker.Connections, UserInputService.InputBegan:Connect(function(Input: InputObject)
            if Library.Unloaded then
                return
            end

            local IsMouse = IsMouseClickInput(Input)
            if
                ParentObj.Disabled
                or KeyPicker.Mode == "Always"
                or KeyPicker.Value == "Unknown"
                or KeyPicker.Value == "None"
                or Picking
                or Library.IsPicking
                or UserInputService:GetFocusedTextBox()
                or (IsMouse and Library.Toggled)
            then
                return
            end

            local Key = KeyPicker.Value
            local HoldingModifiers = AreModifiersHeld(KeyPicker.Modifiers)
            local HoldingKey = false

            if
                Key
                and HoldingModifiers == true
                and (
                    SpecialKeysInput[Input.UserInputType] == Key
                    or (Input.UserInputType == Enum.UserInputType.Keyboard and Input.KeyCode.Name == Key)
                )
            then
                HoldingKey = true
            end

            if HoldingKey then
                if KeyPicker.Mode == "Toggle" then
                    KeyPicker.Toggled = not KeyPicker.Toggled
                    KeyPicker:DoClick()
                elseif KeyPicker.Mode == "Press" then
                    KeyPicker:DoClick()
                elseif KeyPicker.Mode == "Hold" then
                    InputChanged = Input.Changed:Connect(function()
                        if KeyPicker:GetState() then
                            return
                        end

                        KeyPicker:Update()
                        if InputChanged and InputChanged.Connected then
                            InputChanged:Disconnect()
                            InputChanged = nil
                        end
                    end)
                end

                KeyPicker:Update()
            end
        end))

        KeyPicker:Update()

        if not ParentObj.Addons then
            ParentObj.Addons = {}
        end

        table.insert(ParentObj.Addons, KeyPicker)

        KeyPicker.Default = KeyPicker.Value
        KeyPicker.DefaultModifiers = table.clone(KeyPicker.Modifiers or {})

        function KeyPicker:Destroy()
            KeyPicker.Destroyed = true

            if SlideForwardConn then
                SlideForwardConn:Disconnect()
                SlideForwardConn = nil
            end

            if SlideBackConn then
                SlideBackConn:Disconnect()
                SlideBackConn = nil
            end

            if KeyPicker.Connections then
                for _, Connection in KeyPicker.Connections do
                    Connection:Disconnect()
                end
            end

            if KeybindsToggle and KeybindsToggle.Loaded then
                if KeybindsToggle.Holder then
                    KeybindsToggle.Holder:Destroy()
                end
                local KTIdx = table.find(Library.KeybindToggles, KeybindsToggle)
                if KTIdx then
                    table.remove(Library.KeybindToggles, KTIdx)
                end
            end

            if MenuTable then
                MenuTable:Destroy()
            end

            if IsForButton and SlideOverflow then
                if SlideForwardTween then
                    SlideForwardTween:Destroy()
                end

                if SlideBackTween then
                    SlideBackTween:Destroy()
                end
            end

            if Picker then
                Picker:Destroy()
            end

            if ParentObj and ParentObj.Addons then
                local AddonIdx = table.find(ParentObj.Addons, KeyPicker)

                if AddonIdx then
                    table.remove(ParentObj.Addons, AddonIdx)
                end
            end

            Options[Idx] = nil

            local KeybindMenu = Library.KeybindMenu
            if KeybindMenu and KeybindMenu.SettingsOpen then
                KeybindMenu:RefreshSettings()
            end
        end

        Options[Idx] = KeyPicker

        local KeybindMenu = Library.KeybindMenu
        if KeybindMenu and KeybindMenu.SettingsOpen then
            KeybindMenu:RefreshSettings()
        end

        return self
    end

    local HueSequenceTable = {}
    for Hue = 0, 1, 0.1 do
        table.insert(HueSequenceTable, ColorSequenceKeypoint.new(Hue, Color3.fromHSV(Hue, 1, 1)))
    end
    function Funcs:AddColorPicker(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.ColorPicker)

        local ParentObj = self
        local ToggleLabel = ParentObj.TextLabel

        local ColorPicker = {
            Connections = {},
            Destroyed = false,

            Value = Info.Default,

            Transparency = Info.Transparency or 0,
            Title = Info.Title,

            Callback = Info.Callback,
            Changed = Info.Changed,

            Type = "ColorPicker",
        }
        ColorPicker.Hue, ColorPicker.Sat, ColorPicker.Vib = ColorPicker.Value:ToHSV()

        local Holder = New("TextButton", {
            BackgroundColor3 = ColorPicker.Value,
            Size = UDim2.fromOffset(21, 21),
            Text = "",
            Parent = ToggleLabel,
        })

        local HolderStroke = New("UIStroke", {
            Color = Library:GetDarkerColor(ColorPicker.Value),
            Parent = Holder,
        })

        local ColorPickerCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            Parent = Holder,
        }); table.insert(Library.SpecificCorners, ColorPickerCorner)

        local HolderTransparency = New("ImageLabel", {
            Image = CustomImageManager.GetAsset("TransparencyTexture"),
            ImageTransparency = (1 - ColorPicker.Transparency),
            ScaleType = Enum.ScaleType.Tile,
            Position = UDim2.new(0, -1, 0, -1),
            Size = UDim2.new(1, 2, 1, 2),
            TileSize = UDim2.fromOffset(9, 9),
            Parent = Holder,
        })

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = HolderTransparency,
            })
        )

        --// Color Menu \\--
        local MapSize = Library.IsMobile and 140 or 200
        local BarWidth = 16
        local MenuWidth = MapSize + BarWidth + 6 + 12
        if Info.Transparency then
            MenuWidth += BarWidth + 6
        end

        local ColorMenu
        local FooterCorner
        ColorMenu = Library:AddContextMenu(
            Holder,
            UDim2.fromOffset(MenuWidth, 0),
            function()
                return { 0.5, Holder.AbsoluteSize.Y + 1.5 }
            end,
            1, function(Active: boolean)
                local Half = UDim.new(0, Library.CornerRadius / 2)
                local Zero = UDim.new(0, 0)

                ColorPickerCorner.TopLeftRadius = Half
                ColorPickerCorner.TopRightRadius = Half
                ColorPickerCorner.BottomRightRadius = Active and Zero or Half
                ColorPickerCorner.BottomLeftRadius = Active and Zero or Half

                local MenuCorner = ColorMenu and ColorMenu.Corner
                if MenuCorner then
                    MenuCorner.TopLeftRadius = Zero
                    MenuCorner.TopRightRadius = Half
                    MenuCorner.BottomRightRadius = Half
                    MenuCorner.BottomLeftRadius = Half
                end

                if FooterCorner then
                    FooterCorner.TopLeftRadius = Zero
                    FooterCorner.TopRightRadius = Zero
                    FooterCorner.BottomLeftRadius = Half
                    FooterCorner.BottomRightRadius = Half
                end
            end, false, "no_top_left", "ColorPicker")
        ColorMenu.List.Padding = UDim.new(0, 0)
        ColorPicker.ColorMenu = ColorMenu

        --// Content Holder \\--
        local ContentHolder = New("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            Parent = ColorMenu.Menu,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, 8),
            Parent = ContentHolder,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 6),
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, 6),
            PaddingTop = UDim.new(0, 6),
            Parent = ContentHolder,
        })

        --// Footer \\--
        local FooterHeight = Library.IsMobile and 30 or 22

        local FooterBackground = New("Frame", {
            BackgroundColor3 = function()
                return Library:GetBetterColor(Library.Scheme.BackgroundColor, 4)
            end,
            ClipsDescendants = true,
            Size = UDim2.new(1, 0, 0, FooterHeight),
            Parent = ColorMenu.Menu,
        })
        FooterCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, 0),
            TopRightRadius = UDim.new(0, 0),
            BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
            Parent = FooterBackground,
        })
        table.insert(Library.SpecificCorners, FooterCorner)
        Library:MakeLine(FooterBackground, {
            Position = UDim2.fromScale(0, 0),
            Size = UDim2.new(1, 0, 0, 1),
        })

        local FooterBar = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Parent = FooterBackground,
        })
        New("UIPadding", {
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, Info.Resizable and (FooterHeight + 4) or 6),
            Parent = FooterBar,
        })

        local FooterInfoLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Text = "",
            TextSize = 14,
            TextTransparency = 0.5,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Center,
            Parent = FooterBar,
        })

        local function RefreshFooterInfo()
            FooterInfoLabel.Text = string.format(
                "#%s • %d, %d, %d",
                ColorPicker.Value:ToHex(),
                math.floor(ColorPicker.Value.R * 255),
                math.floor(ColorPicker.Value.G * 255),
                math.floor(ColorPicker.Value.B * 255)
            )
        end
        RefreshFooterInfo()

        if typeof(ColorPicker.Title) == "string" then
            New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 8),
                Text = ColorPicker.Title,
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = ContentHolder,
            })
        end

        local ColorHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, MapSize),
            Parent = ContentHolder,
        })
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 6),
            Parent = ColorHolder,
        })

        --// Sat Map
        local SatVipMap = New("ImageButton", {
            BackgroundColor3 = ColorPicker.Value,
            Image = CustomImageManager.GetAsset("SaturationMap"),
            Size = UDim2.fromOffset(MapSize, MapSize),
            Parent = ColorHolder,
        })

        local SatVibCursor = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = "WhiteColor",
            Size = UDim2.fromOffset(6, 6),
            Parent = SatVipMap,
        })
        New("UICorner", {
            CornerRadius = UDim.new(1, 0),
            Parent = SatVibCursor,
        })
        New("UIStroke", {
            Color = "DarkColor",
            Parent = SatVibCursor,
        })

        --// Hue
        local HueSelector = New("TextButton", {
            Size = UDim2.fromOffset(BarWidth, MapSize),
            Text = "",
            Parent = ColorHolder,
        })
        New("UIGradient", {
            Color = ColorSequence.new(HueSequenceTable),
            Rotation = 90,
            Parent = HueSelector,
        })

        local HueCursor = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = "WhiteColor",
            BorderColor3 = "DarkColor",
            BorderSizePixel = 1,
            Position = UDim2.fromScale(0.5, ColorPicker.Hue),
            Size = UDim2.new(1, 2, 0, 1),
            Parent = HueSelector,
        })

        --// Alpha
        local TransparencySelector, TransparencyColor, TransparencyCursor
        if Info.Transparency then
            TransparencySelector = New("ImageButton", {
                Image = CustomImageManager.GetAsset("TransparencyTexture"),
                ScaleType = Enum.ScaleType.Tile,
                Size = UDim2.fromOffset(BarWidth, MapSize),
                TileSize = UDim2.fromOffset(8, 8),
                Parent = ColorHolder,
            })

            TransparencyColor = New("Frame", {
                BackgroundColor3 = ColorPicker.Value,
                Size = UDim2.fromScale(1, 1),
                Parent = TransparencySelector,
            })
            New("UIGradient", {
                Rotation = 90,
                Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0, 0),
                    NumberSequenceKeypoint.new(1, 1),
                }),
                Parent = TransparencyColor,
            })

            TransparencyCursor = New("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                BackgroundColor3 = "WhiteColor",
                BorderColor3 = "DarkColor",
                BorderSizePixel = 1,
                Position = UDim2.fromScale(0.5, ColorPicker.Transparency),
                Size = UDim2.new(1, 2, 0, 1),
                Parent = TransparencySelector,
            })
        end

        --// Resizing \\--
        local ResizeGrabber
        if Info.Resizable then
            local BaseMapSize = 200
            local BaseBarWidth = BarWidth
            local BasePadding = 6
            local MinMapSize = 140

            ColorPicker.MapWidth = MapSize
            ColorPicker.MapHeight = MapSize

            local function GetBarWidth(MapWidth)
                return math.clamp(math.floor((MapWidth / BaseMapSize) * BaseBarWidth + 0.5), 12, 24)
            end

            local function GetContentWidth(MapWidth)
                local CurrentBarWidth = GetBarWidth(MapWidth)
                local Width = MapWidth + CurrentBarWidth + BasePadding
                if Info.Transparency then
                    Width += (CurrentBarWidth + BasePadding)
                end

                return Width + 12
            end

            local FixedVerticalOverhead = 6 + 6 + 8 + 20 + 8 + 20 + FooterHeight
            if typeof(ColorPicker.Title) == "string" then
                FixedVerticalOverhead += 8 + 8
            end

            local function ClampToViewport(NewWidth, NewHeight)
                local Camera = workspace.CurrentCamera
                if not Camera then
                    return NewWidth, NewHeight
                end

                local ViewportSize = Camera.ViewportSize
                local ScreenMargin = 12

                local MaxWidth = (ViewportSize.X - ColorMenu.Menu.AbsolutePosition.X - ScreenMargin) / Library.DPIScale
                local MaxHeight = (ViewportSize.Y - ColorMenu.Menu.AbsolutePosition.Y - ScreenMargin) / Library.DPIScale - FixedVerticalOverhead

                while NewWidth > MinMapSize and GetContentWidth(NewWidth) > MaxWidth do
                    NewWidth -= 4
                end

                if NewHeight > MaxHeight then
                    NewHeight = math.max(MinMapSize, math.floor(MaxHeight))
                end

                return NewWidth, NewHeight
            end

            local function UpdateColorMenuSize(NewWidth, NewHeight)
                NewWidth = math.max(MinMapSize, math.floor(NewWidth + 0.5))
                NewHeight = math.max(MinMapSize, math.floor(NewHeight + 0.5))
                NewWidth, NewHeight = ClampToViewport(NewWidth, NewHeight)

                if NewWidth == ColorPicker.MapWidth and NewHeight == ColorPicker.MapHeight then
                    return
                end

                local CurrentBarWidth = GetBarWidth(NewWidth)
                local CursorSize = math.clamp(math.floor((math.min(NewWidth, NewHeight) / BaseMapSize) * 6 + 0.5), 4, 10)

                ColorHolder.Size = UDim2.new(1, 0, 0, NewHeight)
                SatVipMap.Size = UDim2.fromOffset(NewWidth, NewHeight)
                SatVibCursor.Size = UDim2.fromOffset(CursorSize, CursorSize)
                HueSelector.Size = UDim2.new(0, CurrentBarWidth, 0, NewHeight)

                if TransparencySelector then
                    TransparencySelector.Size = UDim2.new(0, CurrentBarWidth, 0, NewHeight)
                end

                ColorPicker.MapWidth = NewWidth
                ColorPicker.MapHeight = NewHeight
                ColorMenu:SetSize(UDim2.new(0, GetContentWidth(NewWidth), 0, 0))
            end

            ResizeGrabber = New("TextButton", {
                AnchorPoint = Vector2.new(1, 1),
                BackgroundTransparency = 1,
                Position = UDim2.new(1, -Library.CornerRadius / 4, 0.95, 0),
                Size = UDim2.fromScale(0.8, 0.8),
                SizeConstraint = Enum.SizeConstraint.RelativeYY,
                Text = "",
                Parent = FooterBackground,
            })
            Library:CreateIcon(ResizeIcon, {
                ImageColor3 = "FontColor",
                ImageTransparency = 0.5,
                Position = UDim2.fromOffset(2, 2),
                Size = UDim2.new(1, -4, 1, -4),
                Parent = ResizeGrabber,
            })

            table.insert(ColorPicker.Connections, ResizeGrabber.InputBegan:Connect(function(Input: InputObject)
                if not IsDragInput(Input) then
                    return
                end

                Library.CantDragForced = true
                local StartMouse = Vector2.new(Mouse.X, Mouse.Y)
                local StartWidth = ColorPicker.MapWidth
                local StartHeight = ColorPicker.MapHeight

                while IsDragInput(Input) and not ColorPicker.Destroyed do
                    local Delta = (Vector2.new(Mouse.X, Mouse.Y) - StartMouse) / Library.DPIScale
                    UpdateColorMenuSize(StartWidth + Delta.X, StartHeight + Delta.Y)

                    RunService.RenderStepped:Wait()
                end

                Library.CantDragForced = false
            end))
        end

        local InfoHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 20),
            Parent = ContentHolder,
        })
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalFlex = Enum.UIFlexAlignment.Fill,
            Padding = UDim.new(0, 8),
            Parent = InfoHolder,
        })

        local HueBox = New("TextBox", {
            BackgroundColor3 = "MainColor",
            ClearTextOnFocus = false,
            Size = UDim2.fromScale(1, 1),
            Text = "#??????",
            TextSize = 14,
            Parent = InfoHolder,
        })

        local HueBoxStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = HueBox,
        })

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = HueBox,
            })
        )

        local RgbBox = New("TextBox", {
            BackgroundColor3 = "MainColor",
            ClearTextOnFocus = false,
            Size = UDim2.fromScale(1, 1),
            Text = "?, ?, ?",
            TextSize = 14,
            Parent = InfoHolder,
        })

        local RgbBoxStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = RgbBox,
        })

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = RgbBox,
            })
        )

        --// Context Menu \\--
        local ContextMenu
        ContextMenu = Library:AddContextMenu(Holder, UDim2.fromOffset(93, 0), function()
            return { Holder.AbsoluteSize.X + 1.5, 0.5 }
        end, 1, function(Active: boolean)
            local Half = UDim.new(0, Library.CornerRadius / 2)
            local Zero = UDim.new(0, 0)

            ColorPickerCorner.TopLeftRadius = Half
            ColorPickerCorner.BottomLeftRadius = Half
            ColorPickerCorner.TopRightRadius = Active and Zero or Half
            ColorPickerCorner.BottomRightRadius = Active and Zero or Half

            local MenuCorner = ContextMenu and ContextMenu.Corner
            if MenuCorner then
                MenuCorner.TopLeftRadius = Zero
                MenuCorner.TopRightRadius = Half
                MenuCorner.BottomRightRadius = Half
                MenuCorner.BottomLeftRadius = Half
            end
        end, false, "no_top_left")
        ColorPicker.ContextMenu = ContextMenu
        ContextMenu.List.Padding = UDim.new(0, 6)
        do
            local function CreateButton(Text, Func)
                local Button = New("TextButton", {
                    BackgroundColor3 = "MainColor",
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 21),
                    Text = Text,
                    TextSize = 14,
                    Parent = ContextMenu.Menu,
                })

                table.insert(ColorPicker.Connections, Button.MouseButton1Click:Connect(function()
                    Library:SafeCallback(Func)
                    ContextMenu:Close()
                end))

                table.insert(ColorPicker.Connections, Button.MouseEnter:Connect(function()
                    TweenService:Create(Button, Library.TweenInfo, {
                        BackgroundTransparency = 0.7,
                    }):Play()
                end))

                table.insert(ColorPicker.Connections, Button.MouseLeave:Connect(function()
                    TweenService:Create(Button, Library.TweenInfo, {
                        BackgroundTransparency = 1,
                    }):Play()
                end))
            end

            CreateButton("Copy color", function()
                Library.CopiedColor = { ColorPicker.Value, ColorPicker.Transparency }
            end)

            ColorPicker.SetValueRGB = function(...) end --// make luau lsp shut up
            CreateButton("Paste color", function()
                if not Library.CopiedColor then
                    return
                end

                ColorPicker:SetValueRGB(Library.CopiedColor[1], Library.CopiedColor[2])
            end)

            if setclipboard then
                CreateButton("Copy Hex", function()
                    setclipboard(tostring(ColorPicker.Value:ToHex()))
                end)

                CreateButton("Copy RGB", function()
                    setclipboard(table.concat({
                        math.floor(ColorPicker.Value.R * 255),
                        math.floor(ColorPicker.Value.G * 255),
                        math.floor(ColorPicker.Value.B * 255),
                    }, ", "))
                end)
            end
        end

        --// Copy/Paste Buttons \\--
        local ActionHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 20),
            Parent = ContentHolder,
        })
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalFlex = Enum.UIFlexAlignment.Fill,
            Padding = UDim.new(0, 8),
            Parent = ActionHolder,
        })

        local CopyColorButton = New("TextButton", {
            BackgroundColor3 = "MainColor",
            Size = UDim2.fromScale(1, 1),
            Text = "Copy color",
            TextSize = 14,
            Parent = ActionHolder,
        })
        New("UIStroke", {
            Color = "OutlineColor",
            Parent = CopyColorButton,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = CopyColorButton,
            })
        )

        local PasteColorButton = New("TextButton", {
            BackgroundColor3 = "MainColor",
            Size = UDim2.fromScale(1, 1),
            Text = "Paste color",
            TextSize = 14,
            Parent = ActionHolder,
        })
        New("UIStroke", {
            Color = "OutlineColor",
            Parent = PasteColorButton,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = PasteColorButton,
            })
        )

        local CopyColorOriginalText = CopyColorButton.Text
        local PasteColorOriginalText = PasteColorButton.Text
        local CopyColorResetId = 0
        local PasteColorResetId = 0

        table.insert(ColorPicker.Connections, CopyColorButton.MouseEnter:Connect(function()
            TweenService:Create(CopyColorButton, Library.TweenInfo, {
                BackgroundColor3 = Library:GetBetterColor(Library.Scheme.MainColor, 10),
            }):Play()
        end))

        table.insert(ColorPicker.Connections, CopyColorButton.MouseLeave:Connect(function()
            TweenService:Create(CopyColorButton, Library.TweenInfo, {
                BackgroundColor3 = Library.Scheme.MainColor,
            }):Play()
        end))

        table.insert(ColorPicker.Connections, PasteColorButton.MouseEnter:Connect(function()
            TweenService:Create(PasteColorButton, Library.TweenInfo, {
                BackgroundColor3 = Library:GetBetterColor(Library.Scheme.MainColor, 10),
            }):Play()
        end))

        table.insert(ColorPicker.Connections, PasteColorButton.MouseLeave:Connect(function()
            TweenService:Create(PasteColorButton, Library.TweenInfo, {
                BackgroundColor3 = Library.Scheme.MainColor,
            }):Play()
        end))

        table.insert(ColorPicker.Connections, CopyColorButton.MouseButton1Click:Connect(function()
            Library.CopiedColor = { ColorPicker.Value, ColorPicker.Transparency }

            CopyColorResetId += 1
            local ThisResetId = CopyColorResetId
            CopyColorButton.Text = "Copied color"

            task.delay(1, function()
                if ColorPicker.Destroyed or ThisResetId ~= CopyColorResetId then
                    return
                end

                CopyColorButton.Text = CopyColorOriginalText
            end)
        end))

        table.insert(ColorPicker.Connections, PasteColorButton.MouseButton1Click:Connect(function()
            PasteColorResetId += 1
            local ThisResetId = PasteColorResetId

            if not Library.CopiedColor then
                PasteColorButton.Text = "Nothing to paste"
            else
                ColorPicker:SetValueRGB(Library.CopiedColor[1], Library.CopiedColor[2])
                PasteColorButton.Text = "Pasted color"
            end

            task.delay(1, function()
                if ColorPicker.Destroyed or ThisResetId ~= PasteColorResetId then
                    return
                end

                PasteColorButton.Text = PasteColorOriginalText
            end)
        end))

        --// End \\--
        function ColorPicker:SetHSVFromRGB(Color)
            ColorPicker.Hue, ColorPicker.Sat, ColorPicker.Vib = Color:ToHSV()
        end

        function ColorPicker:Display()
            if Library.Unloaded then
                return
            end

            ColorPicker.Value = Color3.fromHSV(ColorPicker.Hue, ColorPicker.Sat, ColorPicker.Vib)

            SatVipMap.BackgroundColor3 = Color3.fromHSV(ColorPicker.Hue, 1, 1)
            if TransparencyColor then
                TransparencyColor.BackgroundColor3 = ColorPicker.Value
            end

            SatVibCursor.Position = UDim2.fromScale(ColorPicker.Sat, 1 - ColorPicker.Vib)
            HueCursor.Position = UDim2.fromScale(0.5, ColorPicker.Hue)
            if TransparencyCursor then
                TransparencyCursor.Position = UDim2.fromScale(0.5, ColorPicker.Transparency)
            end

            HueBox.Text = "#" .. ColorPicker.Value:ToHex()
            RgbBox.Text = table.concat({
                math.floor(ColorPicker.Value.R * 255),
                math.floor(ColorPicker.Value.G * 255),
                math.floor(ColorPicker.Value.B * 255),
            }, ", ")

            RefreshFooterInfo()
        end

        local function ApplyHolderVisual(Disabled: boolean)
            Holder.Active = not Disabled
            HolderStroke.Transparency = Disabled and 0.5 or 0
            Holder.BackgroundTransparency = Disabled and 0.5 or 0

            if Disabled then
                Holder.BackgroundColor3 = ColorPicker.Value:Lerp(Library.Scheme.BackgroundColor, 0.5)
                HolderTransparency.ImageTransparency = math.clamp((1 - ColorPicker.Transparency) + 0.5, 0, 1)
            else
                Holder.BackgroundColor3 = ColorPicker.Value
                HolderStroke.Color = Library:GetDarkerColor(ColorPicker.Value)
                HolderTransparency.ImageTransparency = (1 - ColorPicker.Transparency)
            end
        end

        function ColorPicker:RunChanged()
            if ParentObj.Disabled then
                return
            end

            Library:SafeCallback(ColorPicker.Callback, ColorPicker.Value)
            Library:SafeCallback(ColorPicker.Changed, ColorPicker.Value)
        end

        function ColorPicker:Update()
            ColorPicker:Display()

            local Disabled = ParentObj.Disabled == true
            ApplyHolderVisual(Disabled)

            if Disabled then
                if ColorMenu.Active then
                    ColorMenu:Close()
                end

                if ContextMenu.Active then
                    ContextMenu:Close()
                end
            end

            ColorPicker:RunChanged()
        end

        function ColorPicker:OnChanged(Func)
            ColorPicker.Changed = Func
        end

        function ColorPicker:SetValue(HSV, Transparency)
            if typeof(HSV) == "Color3" then
                ColorPicker:SetValueRGB(HSV, Transparency)
                return
            end

            local Color = Color3.fromHSV(HSV[1], HSV[2], HSV[3])
            ColorPicker.Transparency = Info.Transparency and Transparency or 0
            ColorPicker:SetHSVFromRGB(Color)
            ColorPicker:Update()
        end

        function ColorPicker:SetValueRGB(Color, Transparency)
            ColorPicker.Transparency = Info.Transparency and Transparency or 0
            ColorPicker:SetHSVFromRGB(Color)
            ColorPicker:Update()
        end

        table.insert(ColorPicker.Connections, Holder.MouseButton1Click:Connect(function()
            if ParentObj.Disabled then
                return
            end

            ColorMenu:Toggle()
        end))

        table.insert(ColorPicker.Connections, Holder.MouseButton2Click:Connect(function()
            if ParentObj.Disabled then
                return
            end

            ContextMenu:Toggle()
        end))

        table.insert(ColorPicker.Connections, SatVipMap.InputBegan:Connect(function(Input: InputObject)
            while IsDragInput(Input) and not ColorPicker.Destroyed do
                local MinX = SatVipMap.AbsolutePosition.X
                local MaxX = MinX + SatVipMap.AbsoluteSize.X
                local LocationX = math.clamp(Mouse.X, MinX, MaxX)

                local MinY = SatVipMap.AbsolutePosition.Y
                local MaxY = MinY + SatVipMap.AbsoluteSize.Y
                local LocationY = math.clamp(Mouse.Y, MinY, MaxY)

                local OldSat = ColorPicker.Sat
                local OldVib = ColorPicker.Vib
                ColorPicker.Sat = (LocationX - MinX) / (MaxX - MinX)
                ColorPicker.Vib = 1 - ((LocationY - MinY) / (MaxY - MinY))

                if ColorPicker.Sat ~= OldSat or ColorPicker.Vib ~= OldVib then
                    ColorPicker:Update()
                end

                RunService.RenderStepped:Wait()
            end
        end))

        table.insert(ColorPicker.Connections, HueSelector.InputBegan:Connect(function(Input: InputObject)
            while IsDragInput(Input) and not ColorPicker.Destroyed do
                local Min = HueSelector.AbsolutePosition.Y
                local Max = Min + HueSelector.AbsoluteSize.Y
                local Location = math.clamp(Mouse.Y, Min, Max)

                local OldHue = ColorPicker.Hue
                ColorPicker.Hue = (Location - Min) / (Max - Min)

                if ColorPicker.Hue ~= OldHue then
                    ColorPicker:Update()
                end

                RunService.RenderStepped:Wait()
            end
        end))

        if TransparencySelector then
            table.insert(ColorPicker.Connections, TransparencySelector.InputBegan:Connect(function(Input: InputObject)
                while IsDragInput(Input) and not ColorPicker.Destroyed do
                    local Min = TransparencySelector.AbsolutePosition.Y
                    local Max = TransparencySelector.AbsolutePosition.Y + TransparencySelector.AbsoluteSize.Y
                    local Location = math.clamp(Mouse.Y, Min, Max)

                    local OldTransparency = ColorPicker.Transparency
                    ColorPicker.Transparency = (Location - Min) / (Max - Min)

                    if ColorPicker.Transparency ~= OldTransparency then
                        ColorPicker:Update()
                    end

                    RunService.RenderStepped:Wait()
                end
            end))
        end

        table.insert(ColorPicker.Connections, HueBox.FocusLost:Connect(function(Enter)
            if not Enter then
                return
            end

            local Success, Color = pcall(Color3.fromHex, HueBox.Text)
            if Success and typeof(Color) == "Color3" then
                ColorPicker.Hue, ColorPicker.Sat, ColorPicker.Vib = Color:ToHSV()
            end

            ColorPicker:Update()
        end))

        table.insert(ColorPicker.Connections, RgbBox.FocusLost:Connect(function(Enter)
            if not Enter then
                return
            end

            local R, G, B = RgbBox.Text:match("(%d+),%s*(%d+),%s*(%d+)")
            if R and G and B then
                ColorPicker:SetHSVFromRGB(Color3.fromRGB(R, G, B))
            end

            ColorPicker:Update()
        end))

        for _, BoxPair in {
            { HueBox, HueBoxStroke },
            { RgbBox, RgbBoxStroke }
        } do
            local TextBoxInstance, Stroke = BoxPair[1], BoxPair[2]

            table.insert(ColorPicker.Connections, TextBoxInstance.Focused:Connect(function()
                Library.Registry[Stroke].Color = "AccentColor"
                TweenService:Create(Stroke, Library.TweenInfo, {
                    Color = Library.Scheme.AccentColor,
                }):Play()
            end))

            table.insert(ColorPicker.Connections, TextBoxInstance.FocusLost:Connect(function()
                Library.Registry[Stroke].Color = "OutlineColor"
                TweenService:Create(Stroke, Library.TweenInfo, {
                    Color = Library.Scheme.OutlineColor,
                }):Play()
            end))
        end

        ColorPicker:Update()

        if not ParentObj.Addons then
            ParentObj.Addons = {}
        end

        table.insert(ParentObj.Addons, ColorPicker)

        ColorPicker.Default = ColorPicker.Value

        function ColorPicker:Destroy()
            ColorPicker.Destroyed = true

            if ColorPicker.Connections then
                for _, Connection in ColorPicker.Connections do
                    Connection:Disconnect()
                end
            end

            if ColorMenu then
                ColorMenu:Destroy()
            end

            if ResizeGrabber then
                ResizeGrabber:Destroy()
            end

            if ContextMenu then
                ContextMenu:Destroy()
            end

            if Holder then
                Holder:Destroy()
            end

            if ParentObj and ParentObj.Addons then
                local AddonIdx = table.find(ParentObj.Addons, ColorPicker)

                if AddonIdx then
                    table.remove(ParentObj.Addons, AddonIdx)
                end
            end

            Options[Idx] = nil
        end

        Options[Idx] = ColorPicker

        return self
    end

    function Funcs:AddSettings(Info)
        if self.Destroyed then return nil end

        local ParentObj = self
        if ParentObj.Settings and not ParentObj.Settings.Destroyed then
            return ParentObj.Settings
        end

        Info = Library:Validate(Info, Templates.Settings)

        local Settings = {
            Connections = {},
            Destroyed = false,

            Elements = {},
            DependencyBoxes = {},

            Width = Info.Width,

            Type = "Settings",
            Parent = ParentObj,
        }

        local IsForButton = ParentObj.Type == "Button" or ParentObj.Type == "SubButton"
        local IsForContainer = ParentObj.Type == "Input" or ParentObj.Type == "Dropdown"
        local ParentContainer = IsForContainer and ParentObj.Container or nil

        local Gear = New("TextButton", {
            BackgroundColor3 = "MainColor",
            Size = UDim2.fromOffset(18, 18),
            Text = "",
        })

        New("UIStroke", {
            Color = "OutlineColor",
            Parent = Gear,
        })

        local GearCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            Parent = Gear,
        }); table.insert(Library.SpecificCorners, GearCorner)

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 3),
            PaddingRight = UDim.new(0, 3),
            PaddingTop = UDim.new(0, 3),
            Parent = Gear,
        })

        local Icon = Library:CreateIcon(SettingsIcon, {
            ImageColor3 = "FontColor",
            ImageTransparency = 0.5,
            Size = UDim2.fromScale(1, 1),
            Parent = Gear,
        })

        if IsForButton then
            New("UIFlexItem", {
                FlexMode = Enum.UIFlexMode.None,
                Parent = Gear,
            })

            Gear.LayoutOrder = ParentObj.Base.LayoutOrder + 1
            Gear.Size = UDim2.new(0, 21, 1, 0)
            Gear.Parent = ParentObj.Base.Parent
        elseif IsForContainer then
            local Height = ParentContainer.Size.Y.Offset
            ParentContainer.Size = UDim2.new(1, -(Height + 6), 0, Height)

            Gear.AnchorPoint = Vector2.new(1, 1)
            Gear.Position = UDim2.fromScale(1, 1)
            Gear.Size = UDim2.fromOffset(Height, Height)
            Gear.Parent = ParentObj.Holder
        else
            Gear.Size = UDim2.fromOffset(21, 21)
            Gear.Parent = ParentObj.TextLabel
        end

        local function GetMenuSize()
            if typeof(Settings.Width) == "number" then
                return UDim2.fromOffset(Settings.Width, 0)
            end

            if not Library.WindowContainer then
                return UDim2.fromOffset(200, 0)
            end

            local Width = (Library.WindowContainer.AbsoluteSize.X / Library.DPIScale - 12) / 2 - 7
            return UDim2.fromOffset(math.floor(Width), 0)
        end

        local SettingsMenu; SettingsMenu = Library:AddContextMenu(Gear, GetMenuSize, function()
            return { 0.5, Gear.AbsoluteSize.Y + 1.5 }
        end, 1, function(Active: boolean)
            local Half = UDim.new(0, Library.CornerRadius / 2)
            local Zero = UDim.new(0, 0)

            GearCorner.TopLeftRadius = Half
            GearCorner.TopRightRadius = Half
            GearCorner.BottomRightRadius = Active and Zero or Half
            GearCorner.BottomLeftRadius = Active and Zero or Half

            local MenuCorner = SettingsMenu and SettingsMenu.Corner
            if MenuCorner then
                MenuCorner.TopLeftRadius = Zero
                MenuCorner.TopRightRadius = Half
                MenuCorner.BottomRightRadius = Half
                MenuCorner.BottomLeftRadius = Half
            end

            if ParentObj.Disabled then
                return
            end

            SetIconProperties(Icon, { ImageTransparency = Active and 0 or 0.5 })
        end, false, "no_top_left")
        Settings.Menu = SettingsMenu

        local Container = New("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            Parent = SettingsMenu.Menu,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, 8),
            Parent = Container,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 7),
            PaddingLeft = UDim.new(0, 7),
            PaddingRight = UDim.new(0, 7),
            PaddingTop = UDim.new(0, 7),
            Parent = Container,
        })

        Settings.Holder = Container
        Settings.Container = Container
        Settings.Gear = Gear

        function Settings:Resize() end

        function Settings:SetWidth(Width: number?)
            if Width ~= nil then
                assert(typeof(Width) == "number", "Width must be a number or nil")
                assert(Width >= 0, "Width must be higher than 0")
            end

            Settings.Width = Width
            SettingsMenu:SetSize(GetMenuSize)
        end

        function Settings:Open()
            if ParentObj.Disabled then
                return
            end

            SettingsMenu:Open()
        end

        function Settings:Close()
            if not SettingsMenu.Active then
                return
            end

            CloseMenus(SettingsMenu)

            SettingsMenu:Close()
        end

        function Settings:Toggle()
            if SettingsMenu.Active then
                Settings:Close()
            else
                Settings:Open()
            end
        end

        function Settings:Update()
            local Disabled = ParentObj.Disabled == true

            Gear.Active = not Disabled
            Gear.BackgroundColor3 = Disabled and Library.Scheme.BackgroundColor or Library.Scheme.MainColor
            Library.Registry[Gear].BackgroundColor3 = Disabled and "BackgroundColor" or "MainColor"
            SetIconProperties(Icon, { ImageTransparency = Disabled and 0.8 or (SettingsMenu.Active and 0 or 0.5) })

            if Disabled then
                Settings:Close()
            end
        end

        table.insert(Settings.Connections, Gear.MouseButton1Click:Connect(function()
            Settings:Toggle()
        end))

        table.insert(Settings.Connections, Gear.MouseEnter:Connect(function()
            if ParentObj.Disabled then
                return
            end

            TweenIcon(Icon, { ImageTransparency = 0 })
        end))

        table.insert(Settings.Connections, Gear.MouseLeave:Connect(function()
            if ParentObj.Disabled then
                return
            end

            TweenIcon(Icon, { ImageTransparency = SettingsMenu.Active and 0 or 0.5 })
        end))

        setmetatable(Settings, BaseGroupbox)

        function Settings:Destroy()
            Settings.Destroyed = true

            for _, Connection in Settings.Connections do
                Connection:Disconnect()
            end

            for Index = #Settings.Elements, 1, -1 do
                local Element = Settings.Elements[Index]
                if Element and Element.Destroy then
                    Element:Destroy()
                end
            end

            for Index = #Settings.DependencyBoxes, 1, -1 do
                local SubDepbox = Settings.DependencyBoxes[Index]
                if SubDepbox and SubDepbox.Destroy then
                    SubDepbox:Destroy()
                end
            end

            SettingsMenu:Destroy()

            if ParentContainer and ParentContainer.Parent then
                ParentContainer.Size = UDim2.new(1, 0, 0, ParentContainer.Size.Y.Offset)
            end

            if Gear then
                Gear:Destroy()
            end

            if ParentObj.Addons then
                local AddonIdx = table.find(ParentObj.Addons, Settings)
                if AddonIdx then
                    table.remove(ParentObj.Addons, AddonIdx)
                end
            end

            if ParentObj.Settings == Settings then
                ParentObj.Settings = nil
            end
        end

        if not ParentObj.Addons then
            ParentObj.Addons = {}
        end

        table.insert(ParentObj.Addons, Settings)
        ParentObj.Settings = Settings

        Settings:Update()

        return Settings
    end

    BaseAddons.__index = Funcs
    BaseAddons.__namecall = function(_, Key, ...)
        return Funcs[Key](...)
    end
end

do
    local Funcs = {}

    function Funcs:AddDivider(...)
        if self.Destroyed then return nil end

        local Params = select(1, ...)
        local Text
        local MarginTop = 0
        local MarginBottom = 0

        if typeof(Params) == "table" then
            Text = Params.Text
            MarginTop = Params.MarginTop or Params.Margin or 0
            MarginBottom = Params.MarginBottom or Params.Margin or 0
        elseif typeof(Params) == "string" then
            Text = Params
        end

        local Groupbox = self
        local Container = Groupbox.Container

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 6 + MarginTop + MarginBottom),
            Parent = Container,
        })

        local InnerHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 1, 0),
            Parent = Holder,
        })

        New("UIPadding", {
            PaddingTop = UDim.new(0, MarginTop),
            PaddingBottom = UDim.new(0, MarginBottom),
            Parent = Holder,
        })

        if Text then
            local TextLabel = New("TextLabel", {
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Text = Text,
                TextSize = 14,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Center,
                Parent = InnerHolder,
            })

            local X, _ = Library:GetTextBounds(Text, TextLabel.FontFace, TextLabel.TextSize, TextLabel.AbsoluteSize.X / Library.DPIScale)
            local SizeX = X // 2 + 10

            New("Frame", {
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundColor3 = "MainColor",
                BorderColor3 = "OutlineColor",
                BorderSizePixel = 1,
                Position = UDim2.fromScale(0, 0.5),
                Size = UDim2.new(0.5, -SizeX, 0, 2),
                Parent = InnerHolder,
            })
            New("Frame", {
                AnchorPoint = Vector2.new(1, 0.5),
                BackgroundColor3 = "MainColor",
                BorderColor3 = "OutlineColor",
                BorderSizePixel = 1,
                Position = UDim2.fromScale(1, 0.5),
                Size = UDim2.new(0.5, -SizeX, 0, 2),
                Parent = InnerHolder,
            })
        else
            New("Frame", {
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundColor3 = "MainColor",
                BorderColor3 = "OutlineColor",
                BorderSizePixel = 1,
                Position = UDim2.fromScale(0, 0.5),
                Size = UDim2.new(1, 0, 0, 2),
                Parent = InnerHolder,
            })
        end

        QueueResize(Groupbox)

        local Divider = {
            Connections = {},
            Destroyed = false,

            Holder = Holder,
            Text = Text,
            MarginTop = MarginTop,
            MarginBottom = MarginBottom,
            Type = "Divider",

            Parent = Groupbox,
        }

        function Divider:SetVisible(Value)
            Holder.Visible = Value == true
            QueueResize(Groupbox)
        end

        function Divider:Destroy()
            Divider.Destroyed = true

            if Divider.Connections then
                for _, Connection in Divider.Connections do
                    Connection:Disconnect()
                end
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Divider)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
        end

        table.insert(Groupbox.Elements, Divider)
        return Divider
    end

    function Funcs:AddLabel(...)
        if self.Destroyed then return nil end

        local Data = {}
        local Addons = {}

        local First = select(1, ...)
        local Second = select(2, ...)

        if typeof(First) == "table" or typeof(Second) == "table" then
            local Params = typeof(First) == "table" and First or Second

            Data.Text = Params.Text or ""
            Data.DoesWrap = Params.DoesWrap or false
            Data.Size = Params.Size or 14
            Data.Visible = if typeof(Params.Visible) == "boolean" then Params.Visible else true
            Data.Idx = typeof(Second) == "table" and First or nil
        else
            Data.Text = First or ""
            Data.DoesWrap = Second or false
            Data.Size = 14
            Data.Visible = true
            Data.Idx = select(3, ...) or nil
        end

        local Groupbox = self
        local Container = Groupbox.Container

        local Label = {
            Connections = {},
            Destroyed = false,

            Text = Data.Text,
            DoesWrap = Data.DoesWrap,

            Addons = Addons,

            Visible = Data.Visible,
            Type = "Label",

            Parent = Groupbox,
        }

        local TextLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            Text = Label.Text,
            TextSize = Data.Size,
            TextWrapped = Label.DoesWrap,
            TextXAlignment = Groupbox.IsKeyTab and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
            Visible = Label.Visible,
            Parent = Container,
        })

        function Label:Display()
            if not Label.DoesWrap then
                return
            end

            local Width = TextLabel.AbsoluteSize.X / Library.DPIScale
            if Width <= 0 then return end

            local _, Y = Library:GetTextBounds(Label.Text, TextLabel.FontFace, TextLabel.TextSize, Width)
            TextLabel.Size = UDim2.new(1, 0, 0, Y + 4)
        end

        function Label:SetVisible(Visible: boolean)
            Label.Visible = Visible

            TextLabel.Visible = Label.Visible
            QueueResize(Groupbox)
        end

        function Label:SetText(Text: string)
            Label.Text = Text
            TextLabel.Text = Text

            Label:Display()
            QueueResize(Groupbox)
        end

        if Label.DoesWrap then
            Label:Display()

            local Last = TextLabel.AbsoluteSize
            table.insert(Label.Connections, TextLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
                if TextLabel.AbsoluteSize == Last then
                    return
                end

                Label:Display()
                Last = TextLabel.AbsoluteSize

                QueueResize(Groupbox)
            end))
        else
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                HorizontalAlignment = Enum.HorizontalAlignment.Right,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Padding = UDim.new(0, 6),
                Parent = TextLabel,
            })
        end

        QueueResize(Groupbox)

        Label.TextLabel = TextLabel
        Label.Container = Container
        if not Data.DoesWrap then
            setmetatable(Label, BaseAddons)
        end

        Label.Holder = TextLabel
        table.insert(Groupbox.Elements, Label)

        if Data.Idx then
            Labels[Data.Idx] = Label
        else
            table.insert(Labels, Label)
        end

        function Label:Destroy()
            Label.Destroyed = true

            if Label.Connections then
                for _, Connection in Label.Connections do
                    Connection:Disconnect()
                end
            end

            if Label.Addons then
                for Index = #Label.Addons, 1, -1 do
                    local Addon = table.remove(Label.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            if TextLabel then
                TextLabel:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Label)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)

            if Data.Idx then
                Labels[Data.Idx] = nil
            else
                local LblIdx = table.find(Labels, Label)

                if LblIdx then
                    table.remove(Labels, LblIdx)
                end
            end
        end

        return Label
    end

    function Funcs:AddButton(...)
        if self.Destroyed then return nil end

        local function GetInfo(...)
            local Info = {}

            local First = select(1, ...)
            local Second = select(2, ...)

            if typeof(First) == "table" or typeof(Second) == "table" then
                local Params = typeof(First) == "table" and First or Second

                Info.Text = Params.Text or ""
                Info.Func = Params.Func or Params.Callback or function() end
                Info.DoubleClick = Params.DoubleClick
                Info.Icon = Params.Icon or Params.IconName

                Info.Tooltip = Params.Tooltip
                Info.DisabledTooltip = Params.DisabledTooltip

                Info.Risky = Params.Risky or false
                Info.Disabled = Params.Disabled or false
                Info.Visible = if typeof(Params.Visible) == "boolean" then Params.Visible else true
                Info.Idx = typeof(Second) == "table" and First or nil
            else
                Info.Text = First or ""
                Info.Func = Second or function() end
                Info.DoubleClick = false
                Info.Icon = nil

                Info.Tooltip = nil
                Info.DisabledTooltip = nil

                Info.Risky = false
                Info.Disabled = false
                Info.Visible = true
                Info.Idx = select(3, ...) or nil
            end

            return Info
        end
        local Info = GetInfo(...)

        local Groupbox = self
        local Container = Groupbox.Container

        local Button = {
            Connections = {},
            Destroyed = false,

            Text = Info.Text,
            Func = Info.Func,
            DoubleClick = Info.DoubleClick,
            Icon = Info.Icon,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Risky = Info.Risky,
            Disabled = Info.Disabled,
            Visible = Info.Visible,
            Locked = false,

            Base = nil,
            Stroke = nil,
            Content = nil,
            Label = nil,
            IconImage = nil,

            Addons = {},

            Tween = nil,
            Type = "Button",

            Parent = Groupbox,
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 21),
            Parent = Container,
        })

        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalFlex = Enum.UIFlexAlignment.Fill,
            Padding = UDim.new(0, 6),
            Parent = Holder,
        })

        local function ApplyButtonIcon(Button, IconName)
            local Content = Button.Content
            if not Content then
                return
            end

            local ParsedIcon = Library:GetCustomIcon(IconName)
            if ParsedIcon then
                Button.IconImage = if Button.IconImage then Library:ApplyIcon(Button.IconImage, ParsedIcon) else Library:CreateIcon(ParsedIcon, {
                    LayoutOrder = 0,
                    Size = UDim2.fromOffset(14, 14),
                    Parent = Content,
                })

                Button.IconImage.Visible = true
                SetIconProperties(Button.IconImage, {
                    ImageColor3 = if Button.Risky then "RedColor" elseif ParsedIcon.Custom then "WhiteColor" else "FontColor",
                    ImageTransparency = Button.Disabled and 0.8 or 0.4,
                })
            elseif Button.IconImage then
                Button.IconImage.Visible = false
            end
        end

        local function CreateButton(Button)
            local Base = New("TextButton", {
                Active = not Button.Disabled,
                BackgroundColor3 = Button.Disabled and "BackgroundColor" or "MainColor",
                LayoutOrder = Button.Type == "SubButton" and 2 or 0,
                Size = UDim2.fromScale(1, 1),
                Text = "",
                Visible = Button.Visible,
                Parent = Holder,
            })

            local Stroke = New("UIStroke", {
                Color = "OutlineColor",
                Transparency = Button.Disabled and 0.5 or 0,
                Parent = Base,
            })

            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Base,
                })
            )

            local Content = New("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Position = UDim2.fromScale(0.5, 0.5),
                Size = UDim2.fromOffset(0, 16),
                Parent = Base,
            })
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Padding = UDim.new(0, 6),
                Parent = Content,
            })
            New("UIPadding", {
                PaddingLeft = UDim.new(0, 8),
                PaddingRight = UDim.new(0, 8),
                Parent = Content,
            })

            Button.Content = Content
            Button.Label = New("TextLabel", {
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                LayoutOrder = 1,
                Size = UDim2.fromOffset(0, 16),
                Text = Button.Text,
                TextSize = 14,
                TextTransparency = Button.Disabled and 0.8 or 0.4,
                Visible = Button.Text ~= "",
                Parent = Content,
            })

            if Button.Risky then
                Button.Label.TextColor3 = Library.Scheme.RedColor
                Library.Registry[Button.Label].TextColor3 = "RedColor"
            end

            ApplyButtonIcon(Button, Button.Icon)

            return Base, Stroke
        end

        local function InitEvents(Button)
            table.insert(Button.Connections, Button.Base.MouseEnter:Connect(function()
                if Button.Disabled then
                    return
                end

                Button.Tween = TweenService:Create(Button.Label, Library.TweenInfo, {
                    TextTransparency = 0,
                })
                Button.Tween:Play()

                if Button.IconImage and Button.IconImage.Visible then
                    TweenIcon(Button.IconImage, { ImageTransparency = 0 })
                end
            end))
            table.insert(Button.Connections, Button.Base.MouseLeave:Connect(function()
                if Button.Disabled then
                    return
                end

                Button.Tween = TweenService:Create(Button.Label, Library.TweenInfo, {
                    TextTransparency = 0.4,
                })
                Button.Tween:Play()

                if Button.IconImage and Button.IconImage.Visible then
                    TweenIcon(Button.IconImage, { ImageTransparency = 0.4 })
                end
            end))

            table.insert(Button.Connections, Button.Base.MouseButton1Click:Connect(function()
                if Button.Disabled or Button.Locked then
                    return
                end

                if Button.DoubleClick then
                    Button.Locked = true

                    local IconWasVisible = false
                    if Button.IconImage then
                        IconWasVisible = Button.IconImage.Visible
                        Button.IconImage.Visible = false
                    end

                    Button.Label.Text = "Are you sure?"
                    Button.Label.Visible = true
                    Button.Label.TextColor3 = Library.Scheme.AccentColor
                    Library.Registry[Button.Label].TextColor3 = "AccentColor"

                    local Clicked = WaitForEvent(Button.Base.MouseButton1Click, 0.5)

                    Button.Label.Text = Button.Text
                    Button.Label.Visible = Button.Text ~= ""
                    Button.Label.TextColor3 = Button.Risky and Library.Scheme.RedColor or Library.Scheme.FontColor
                    Library.Registry[Button.Label].TextColor3 = Button.Risky and "RedColor" or "FontColor"

                    if Button.IconImage then
                        Button.IconImage.Visible = IconWasVisible
                    end

                    if Clicked then
                        Library:SafeCallback(Button.Func)
                    end

                    RunService.RenderStepped:Wait()
                    Button.Locked = false
                    return
                end

                Library:SafeCallback(Button.Func)
            end))
        end

        Button.Base, Button.Stroke = CreateButton(Button)
        InitEvents(Button)

        function Button:AddButton(...)
            local Info = GetInfo(...)

            local SubButton = {
                Connections = {},
                Destroyed = false,

                Text = Info.Text,
                Func = Info.Func,
                DoubleClick = Info.DoubleClick,
                Icon = Info.Icon,

                Tooltip = Info.Tooltip,
                DisabledTooltip = Info.DisabledTooltip,
                TooltipTable = nil,

                Risky = Info.Risky,
                Disabled = Info.Disabled,
                Visible = Info.Visible,
                Locked = false,

                Base = nil,
                Stroke = nil,
                Content = nil,
                Label = nil,
                IconImage = nil,

                Addons = {},

                Tween = nil,
                Type = "SubButton",
            }

            Button.SubButton = SubButton
            SubButton.Base, SubButton.Stroke = CreateButton(SubButton)
            InitEvents(SubButton)

            function SubButton:UpdateColors()
                if Library.Unloaded then
                    return
                end

                StopTween(SubButton.Tween)

                SubButton.Base.BackgroundColor3 = SubButton.Disabled and Library.Scheme.BackgroundColor or Library.Scheme.MainColor
                SubButton.Label.TextTransparency = SubButton.Disabled and 0.8 or 0.4
                SubButton.Stroke.Transparency = SubButton.Disabled and 0.5 or 0

                if SubButton.IconImage and SubButton.IconImage.Visible then
                    SetIconProperties(SubButton.IconImage, { ImageTransparency = SubButton.Disabled and 0.8 or 0.4 })
                end

                Library.Registry[SubButton.Base].BackgroundColor3 = SubButton.Disabled and "BackgroundColor"
                    or "MainColor"
            end

            function SubButton:SetDisabled(Disabled: boolean)
                SubButton.Disabled = Disabled

                if SubButton.TooltipTable then
                    SubButton.TooltipTable.Disabled = SubButton.Disabled
                end

                SubButton.Base.Active = not SubButton.Disabled
                SubButton:UpdateColors()
                Library:UpdateAddons(SubButton)
            end

            function SubButton:SetVisible(Visible: boolean)
                SubButton.Visible = Visible

                SubButton.Base.Visible = SubButton.Visible
                QueueResize(Groupbox)
            end

            function SubButton:SetText(Text: string)
                SubButton.Text = Text
                SubButton.Label.Text = Text
                SubButton.Label.Visible = Text ~= ""
            end

            function SubButton:SetIcon(Icon: string?)
                SubButton.Icon = Icon
                ApplyButtonIcon(SubButton, Icon)
            end

            if typeof(SubButton.Tooltip) == "string" or typeof(SubButton.DisabledTooltip) == "string" then
                SubButton.TooltipTable =
                    Library:AddTooltip(SubButton.Tooltip, SubButton.DisabledTooltip, SubButton.Base)
                SubButton.TooltipTable.Disabled = SubButton.Disabled
            end

            SubButton:UpdateColors()

            if Info.Idx then
                Buttons[Info.Idx] = SubButton
            else
                table.insert(Buttons, SubButton)
            end

            SubButton.AddKeyPicker = BaseAddons.__index.AddKeyPicker
            SubButton.AddSettings = BaseAddons.__index.AddSettings

            function SubButton:Destroy()
                SubButton.Destroyed = true

                if SubButton.Connections then
                    for _, Connection in SubButton.Connections do
                        Connection:Disconnect()
                    end
                end

                if SubButton.Addons then
                    for Index = #SubButton.Addons, 1, -1 do
                        local Addon = table.remove(SubButton.Addons, Index)
                        if Addon and Addon.Destroy then
                            Addon:Destroy()
                        end
                    end
                end

                if SubButton.TooltipTable then
                    SubButton.TooltipTable:Destroy()
                end

                if SubButton.Tween then
                    SubButton.Tween:Destroy()
                end

                if SubButton.Base then
                    SubButton.Base:Destroy()
                end

                if Info.Idx then
                    Buttons[Info.Idx] = nil
                else
                    local BIdx = table.find(Buttons, SubButton)

                    if BIdx then
                        table.remove(Buttons, BIdx)
                    end
                end
            end

            return SubButton
        end

        function Button:UpdateColors()
            if Library.Unloaded then
                return
            end

            StopTween(Button.Tween)

            Button.Base.BackgroundColor3 = Button.Disabled and Library.Scheme.BackgroundColor or Library.Scheme.MainColor
            Button.Label.TextTransparency = Button.Disabled and 0.8 or 0.4
            Button.Stroke.Transparency = Button.Disabled and 0.5 or 0

            if Button.IconImage and Button.IconImage.Visible then
                SetIconProperties(Button.IconImage, { ImageTransparency = Button.Disabled and 0.8 or 0.4 })
            end

            Library.Registry[Button.Base].BackgroundColor3 = Button.Disabled and "BackgroundColor" or "MainColor"
        end

        function Button:SetDisabled(Disabled: boolean)
            Button.Disabled = Disabled

            if Button.TooltipTable then
                Button.TooltipTable.Disabled = Button.Disabled
            end

            Button.Base.Active = not Button.Disabled
            Button:UpdateColors()
            Library:UpdateAddons(Button)
        end

        function Button:SetVisible(Visible: boolean)
            Button.Visible = Visible

            Holder.Visible = Button.Visible
            QueueResize(Groupbox)
        end

        function Button:SetText(Text: string)
            Button.Text = Text
            Button.Label.Text = Text
            Button.Label.Visible = Text ~= ""
        end

        function Button:SetIcon(Icon: string?)
            Button.Icon = Icon
            ApplyButtonIcon(Button, Icon)
        end

        if typeof(Button.Tooltip) == "string" or typeof(Button.DisabledTooltip) == "string" then
            Button.TooltipTable = Library:AddTooltip(Button.Tooltip, Button.DisabledTooltip, Button.Base)
            Button.TooltipTable.Disabled = Button.Disabled
        end

        Button:UpdateColors()
        QueueResize(Groupbox)

        Button.Holder = Holder
        table.insert(Groupbox.Elements, Button)

        if Info.Idx then
            Buttons[Info.Idx] = Button
        else
            table.insert(Buttons, Button)
        end

        Button.AddKeyPicker = BaseAddons.__index.AddKeyPicker
        Button.AddSettings = BaseAddons.__index.AddSettings

        function Button:Destroy()
            Button.Destroyed = true

            if Button.Connections then
                for _, Connection in Button.Connections do
                    Connection:Disconnect()
                end
            end

            if Button.Addons then
                for Index = #Button.Addons, 1, -1 do
                    local Addon = table.remove(Button.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            if Button.TooltipTable then
                Button.TooltipTable:Destroy()
            end

            if Button.Tween then
                Button.Tween:Destroy()
            end

            if Button.SubButton then
                Button.SubButton:Destroy()
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Button)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)

            if Info.Idx then
                Buttons[Info.Idx] = nil
            else
                local BIdx = table.find(Buttons, Button)

                if BIdx then
                    table.remove(Buttons, BIdx)
                end
            end
        end

        return Button
    end

    function Funcs:AddCheckbox(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Toggle)

        local Groupbox = self
        local Container = Groupbox.Container

        local Toggle = {
            Connections = {},
            Destroyed = false,

            Text = Info.Text,
            Value = Info.Default,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Callback = Info.Callback,
            Changed = Info.Changed,

            Risky = Info.Risky,
            Disabled = Info.Disabled,
            Visible = Info.Visible,

            Addons = {},
            AnyKeyPickerPicking = false,

            Variant = "Checkbox",
            Type = "Toggle",

            Parent = Groupbox,
        }

        local Button = New("TextButton", {
            Active = not Toggle.Disabled,
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            Text = "",
            Visible = Toggle.Visible,
            Parent = Container,
        })

        local Label = New("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(26, 0),
            Size = UDim2.new(1, -26, 1, 0),
            Text = Toggle.Text,
            TextSize = 14,
            TextTransparency = 0.4,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = Button,
        })

        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Right,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            Parent = Label,
        })

        local Checkbox = New("Frame", {
            BackgroundColor3 = "MainColor",
            Size = UDim2.fromScale(1, 1),
            SizeConstraint = Enum.SizeConstraint.RelativeYY,
            Parent = Button,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Checkbox,
            })
        )

        local CheckboxStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = Checkbox,
        })

        local CheckImage = Library:CreateIcon(CheckIcon, {
            ImageColor3 = "FontColor",
            ImageTransparency = 1,
            Position = UDim2.fromOffset(2, 2),
            Size = UDim2.new(1, -4, 1, -4),
            Parent = Checkbox,
        })

        function Toggle:UpdateColors()
            Toggle:Display()
        end

        function Toggle:Display()
            if Library.Unloaded then
                return
            end

            CheckboxStroke.Transparency = Toggle.Disabled and 0.5 or 0

            if Toggle.Disabled then
                Label.TextTransparency = 0.8
                SetIconProperties(CheckImage, { ImageTransparency = Toggle.Value and 0.8 or 1 })

                Checkbox.BackgroundColor3 = Library.Scheme.BackgroundColor
                Library.Registry[Checkbox].BackgroundColor3 = "BackgroundColor"

                return
            end

            TweenService:Create(Label, Library.TweenInfo, {
                TextTransparency = Toggle.Value and 0 or 0.4,
            }):Play()
            TweenIcon(CheckImage, { ImageTransparency = Toggle.Value and 0 or 1 })

            Checkbox.BackgroundColor3 = Library.Scheme.MainColor
            Library.Registry[Checkbox].BackgroundColor3 = "MainColor"
        end

        function Toggle:OnChanged(Func)
            Toggle.Changed = Func
        end

        function Toggle:RunChanged()
            if Toggle.Disabled then
                return
            end

            Library:SafeCallback(Toggle.Callback, Toggle.Value)
            Library:SafeCallback(Toggle.Changed, Toggle.Value)
        end

        function Toggle:SetValue(Value)
            Toggle.Value = Value
            Toggle:Display()

            for _, Addon in Toggle.Addons do
                if Addon.Type == "KeyPicker" and Addon.SyncToggleState then
                    Addon.Toggled = Toggle.Value
                    Addon:Update()
                end
            end

            if not Toggle.Disabled then
                Library:UpdateDependencyBoxes()
            end

            if not Toggle.AnyKeyPickerPicking then
                Toggle:RunChanged()
            end
        end

        function Toggle:SetDisabled(Disabled: boolean)
            Toggle.Disabled = Disabled

            if Toggle.TooltipTable then
                Toggle.TooltipTable.Disabled = Toggle.Disabled
            end

            Library:UpdateAddons(Toggle)

            Button.Active = not Toggle.Disabled
            Toggle:Display()

            Library:UpdateDependencyBoxes()
        end

        function Toggle:SetVisible(Visible: boolean)
            Toggle.Visible = Visible

            Button.Visible = Toggle.Visible
            QueueResize(Groupbox)
        end

        function Toggle:SetText(Text: string)
            Toggle.Text = Text
            Label.Text = Text
        end

        table.insert(Toggle.Connections, Button.MouseButton1Click:Connect(function()
            if Toggle.Disabled then
                return
            end

            Toggle:SetValue(not Toggle.Value)
        end))

        if typeof(Toggle.Tooltip) == "string" or typeof(Toggle.DisabledTooltip) == "string" then
            Toggle.TooltipTable = Library:AddTooltip(Toggle.Tooltip, Toggle.DisabledTooltip, Button)
            Toggle.TooltipTable.Disabled = Toggle.Disabled
        end

        if Toggle.Risky then
            Label.TextColor3 = Library.Scheme.RedColor
            Library.Registry[Label].TextColor3 = "RedColor"
        end

        Toggle:Display()
        QueueResize(Groupbox)

        Toggle.TextLabel = Label
        Toggle.Container = Container
        setmetatable(Toggle, BaseAddons)

        Toggle.Holder = Button
        table.insert(Groupbox.Elements, Toggle)

        Toggle.Default = Toggle.Value

        Toggles[Idx] = Toggle

        function Toggle:Destroy()
            Toggle.Destroyed = true

            if Toggle.Connections then
                for _, Connection in Toggle.Connections do
                    Connection:Disconnect()
                end
            end

            if Toggle.TooltipTable then
                Toggle.TooltipTable:Destroy()
            end

            if Button then
                Button:Destroy()
            end

            if Toggle.Addons then
                for Index = #Toggle.Addons, 1, -1 do
                    local Addon = table.remove(Toggle.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            local ElemIdx = table.find(Groupbox.Elements, Toggle)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Toggles[Idx] = nil
        end

        return Toggle
    end

    function Funcs:AddToggle(Idx, Info)
        if self.Destroyed then return nil end

        if Library.ForceCheckbox then
            return Funcs.AddCheckbox(self, Idx, Info)
        end

        Info = Library:Validate(Info, Templates.Toggle)

        local Groupbox = self
        local Container = Groupbox.Container

        local Toggle = {
            Connections = {},
            Destroyed = false,

            Text = Info.Text,
            Value = Info.Default,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Callback = Info.Callback,
            Changed = Info.Changed,

            Risky = Info.Risky,
            Disabled = Info.Disabled,
            Visible = Info.Visible,

            Addons = {},
            AnyKeyPickerPicking = false,

            Variant = "Switch",
            Type = "Toggle",

            Parent = Groupbox,
        }

        local Button = New("TextButton", {
            Active = not Toggle.Disabled,
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            Text = "",
            Visible = Toggle.Visible,
            Parent = Container,
        })

        local Label = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -38, 1, 0),
            Text = Toggle.Text,
            TextSize = 14,
            TextTransparency = 0.4,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = Button,
        })

        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Right,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            Parent = Label,
        })

        local Switch = New("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            BackgroundColor3 = "MainColor",
            Position = UDim2.fromScale(1, 0),
            Size = UDim2.fromOffset(32, 18),
            Parent = Button,
        })
        New("UICorner", {
            CornerRadius = UDim.new(1, 0),
            Parent = Switch,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 2),
            PaddingLeft = UDim.new(0, 2),
            PaddingRight = UDim.new(0, 2),
            PaddingTop = UDim.new(0, 2),
            Parent = Switch,
        })
        local SwitchStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = Switch,
        })

        local Ball = New("Frame", {
            BackgroundColor3 = "FontColor",
            Size = UDim2.fromScale(1, 1),
            SizeConstraint = Enum.SizeConstraint.RelativeYY,
            Parent = Switch,
        })
        New("UICorner", {
            CornerRadius = UDim.new(1, 0),
            Parent = Ball,
        })

        function Toggle:UpdateColors()
            Toggle:Display()
        end

        function Toggle:Display()
            if Library.Unloaded then
                return
            end

            local Offset = Toggle.Value and 1 or 0

            Switch.BackgroundTransparency = Toggle.Disabled and 0.75 or 0
            SwitchStroke.Transparency = Toggle.Disabled and 0.75 or 0

            Switch.BackgroundColor3 = Toggle.Value and Library.Scheme.AccentColor or Library.Scheme.MainColor
            SwitchStroke.Color = Toggle.Value and Library.Scheme.AccentColor or Library.Scheme.OutlineColor

            Library.Registry[Switch].BackgroundColor3 = Toggle.Value and "AccentColor" or "MainColor"
            Library.Registry[SwitchStroke].Color = Toggle.Value and "AccentColor" or "OutlineColor"

            if Toggle.Disabled then
                Label.TextTransparency = 0.8
                Ball.AnchorPoint = Vector2.new(Offset, 0)
                Ball.Position = UDim2.fromScale(Offset, 0)

                Ball.BackgroundColor3 = Library:GetDarkerColor(Library.Scheme.FontColor)
                Library.Registry[Ball].BackgroundColor3 = function()
                    return Library:GetDarkerColor(Library.Scheme.FontColor)
                end

                return
            end

            TweenService:Create(Label, Library.TweenInfo, {
                TextTransparency = Toggle.Value and 0 or 0.4,
            }):Play()
            TweenService:Create(Ball, Library.TweenInfo, {
                AnchorPoint = Vector2.new(Offset, 0),
                Position = UDim2.fromScale(Offset, 0),
            }):Play()

            Ball.BackgroundColor3 = Library.Scheme.FontColor
            Library.Registry[Ball].BackgroundColor3 = "FontColor"
        end

        function Toggle:OnChanged(Func)
            Toggle.Changed = Func
        end

        function Toggle:RunChanged()
            if Toggle.Disabled then
                return
            end

            Library:SafeCallback(Toggle.Callback, Toggle.Value)
            Library:SafeCallback(Toggle.Changed, Toggle.Value)
        end

        function Toggle:SetValue(Value)
            Toggle.Value = Value
            Toggle:Display()

            for _, Addon in Toggle.Addons do
                if Addon.Type == "KeyPicker" and Addon.SyncToggleState then
                    Addon.Toggled = Toggle.Value
                    Addon:Update()
                end
            end

            if not Toggle.Disabled then
                Library:UpdateDependencyBoxes()
            end

            if not Toggle.AnyKeyPickerPicking then
                Toggle:RunChanged()
            end
        end

        function Toggle:SetDisabled(Disabled: boolean)
            Toggle.Disabled = Disabled

            if Toggle.TooltipTable then
                Toggle.TooltipTable.Disabled = Toggle.Disabled
            end

            Library:UpdateAddons(Toggle)

            Button.Active = not Toggle.Disabled
            Toggle:Display()

            Library:UpdateDependencyBoxes()
        end

        function Toggle:SetVisible(Visible: boolean)
            Toggle.Visible = Visible

            Button.Visible = Toggle.Visible
            QueueResize(Groupbox)
        end

        function Toggle:SetText(Text: string)
            Toggle.Text = Text
            Label.Text = Text
        end

        table.insert(Toggle.Connections, Button.MouseButton1Click:Connect(function()
            if Toggle.Disabled then
                return
            end

            Toggle:SetValue(not Toggle.Value)
        end))

        if typeof(Toggle.Tooltip) == "string" or typeof(Toggle.DisabledTooltip) == "string" then
            Toggle.TooltipTable = Library:AddTooltip(Toggle.Tooltip, Toggle.DisabledTooltip, Button)
            Toggle.TooltipTable.Disabled = Toggle.Disabled
        end

        if Toggle.Risky then
            Label.TextColor3 = Library.Scheme.RedColor
            Library.Registry[Label].TextColor3 = "RedColor"
        end

        Toggle:Display()
        QueueResize(Groupbox)

        Toggle.TextLabel = Label
        Toggle.Container = Container
        setmetatable(Toggle, BaseAddons)

        Toggle.Holder = Button
        table.insert(Groupbox.Elements, Toggle)

        Toggle.Default = Toggle.Value

        Toggles[Idx] = Toggle

        function Toggle:Destroy()
            Toggle.Destroyed = true

            if Toggle.Connections then
                for _, Connection in Toggle.Connections do
                    Connection:Disconnect()
                end
            end

            if Toggle.TooltipTable then
                Toggle.TooltipTable:Destroy()
            end

            if Button then
                Button:Destroy()
            end

            if Toggle.Addons then
                for Index = #Toggle.Addons, 1, -1 do
                    local Addon = table.remove(Toggle.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            local ElemIdx = table.find(Groupbox.Elements, Toggle)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Toggles[Idx] = nil
        end

        return Toggle
    end

    function Funcs:AddInput(Idx, Info)
        if self.Destroyed then return nil end

        if typeof(Info) == "table" and (typeof(Info.VerifyValue) == "function" and Info.Finished ~= true) then
            Info.Finished = true
        end

        Info = Library:Validate(Info, Templates.Input)

        local Groupbox = self
        local Container = Groupbox.Container

        local Input = {
            Connections = {},
            Destroyed = false,

            Text = Info.Text,
            Value = Info.Default,

            Finished = Info.Finished,
            Numeric = Info.Numeric,
            ClearTextOnFocus = Info.ClearTextOnFocus,
            ClearTextOnBlur = Info.ClearTextOnBlur,
            Placeholder = Info.Placeholder,
            AllowEmpty = Info.AllowEmpty,
            EmptyReset = Info.EmptyReset,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Callback = Info.Callback,
            Changed = Info.Changed,
            VerifyValue = Info.VerifyValue,

            Disabled = Info.Disabled,
            Visible = Info.Visible,

            Addons = {},

            Holder = nil,
            Label = nil,
            Container = nil,

            Type = "Input",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 39),
            Visible = Input.Visible,
            Parent = Container,
        })

        local Label = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            Text = Input.Text,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = Holder,
        })

        local Box = New("TextBox", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            ClearTextOnFocus = not Input.Disabled and Input.ClearTextOnFocus,
            PlaceholderText = Input.Placeholder,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, 21),
            Text = Input.Value,
            TextEditable = not Input.Disabled,
            TextScaled = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = Holder,
        })

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 4),
            Parent = Box,
        })

        local BoxStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = Box,
        })

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Box,
            })
        )

        function Input:UpdateColors()
            if Library.Unloaded then
                return
            end

            Label.TextTransparency = Input.Disabled and 0.8 or 0
            Box.TextTransparency = Input.Disabled and 0.8 or 0
            BoxStroke.Transparency = Input.Disabled and 0.5 or 0

            Box.BackgroundColor3 = Input.Disabled and Library.Scheme.BackgroundColor or Library.Scheme.MainColor
            Library.Registry[Box].BackgroundColor3 = Input.Disabled and "BackgroundColor" or "MainColor"
        end

        function Input:OnChanged(Func)
            Input.Changed = Func
        end

        function Input:RunChanged()
            if Input.Disabled then
                return
            end

            Library:SafeCallback(Input.Callback, Input.Value)
            Library:SafeCallback(Input.Changed, Input.Value)
        end

        function Input:SetValue(Text)
            if not Input.AllowEmpty and Trim(Text) == "" then
                Text = Input.EmptyReset
            end

            if Info.MaxLength and #Text > Info.MaxLength then
                Text = Text:sub(1, Info.MaxLength)
            end

            if Input.Numeric then
                if #tostring(Text) > 0 and not tonumber(Text) then
                    Text = Input.Value
                end
            end

            if typeof(Info.VerifyValue) == "function" and (Text ~= Input.EmptyReset and Info.VerifyValue(Text) ~= true) then
                Text = Input.EmptyReset
            end

            Input.Value = Text
            Box.Text = Text

            Input:RunChanged()
        end

        function Input:SetDisabled(Disabled: boolean)
            Input.Disabled = Disabled

            if Input.TooltipTable then
                Input.TooltipTable.Disabled = Input.Disabled
            end

            Box.ClearTextOnFocus = not Input.Disabled and Input.ClearTextOnFocus
            Box.TextEditable = not Input.Disabled
            Input:UpdateColors()

            Library:UpdateAddons(Input)
        end

        function Input:SetVisible(Visible: boolean)
            Input.Visible = Visible

            Holder.Visible = Input.Visible
            QueueResize(Groupbox)
        end

        function Input:SetText(Text: string)
            Input.Text = Text
            Label.Text = Text
        end

        if Input.Finished then
            table.insert(Input.Connections, Box.FocusLost:Connect(function(Enter)
                if not Enter then
                    if Input.ClearTextOnBlur then
                        Box.Text = Input.Value
                    end

                    return
                end

                Input:SetValue(Box.Text)
            end))
        else
            table.insert(Input.Connections, Box:GetPropertyChangedSignal("Text"):Connect(function()
                if Box.Text == Input.Value then return end
                if Input.Numeric and not tonumber(Box.Text) and IsNumberPrefix(Box.Text) then return end

                Input:SetValue(Box.Text)
            end))
        end

        table.insert(Input.Connections, Box.Focused:Connect(function()
            if Input.Disabled then
                return
            end

            Library.Registry[BoxStroke].Color = "AccentColor"
            TweenService:Create(BoxStroke, Library.TweenInfo, {
                Color = Library.Scheme.AccentColor,
            }):Play()
        end))

        table.insert(Input.Connections, Box.FocusLost:Connect(function()
            if Input.Disabled then
                return
            end

            if not Input.Finished and Box.Text ~= Input.Value then
                Box.Text = Input.Value
            end

            Library.Registry[BoxStroke].Color = "OutlineColor"
            TweenService:Create(BoxStroke, Library.TweenInfo, {
                Color = Library.Scheme.OutlineColor,
            }):Play()
        end))

        if typeof(Input.Tooltip) == "string" or typeof(Input.DisabledTooltip) == "string" then
            Input.TooltipTable = Library:AddTooltip(Input.Tooltip, Input.DisabledTooltip, Box)
            Input.TooltipTable.Disabled = Input.Disabled
        end

        QueueResize(Groupbox)

        Input.Holder = Holder
        Input.Label = Label
        Input.Container = Box

        Input.AddSettings = BaseAddons.__index.AddSettings
        table.insert(Groupbox.Elements, Input)

        Input.Default = Input.Value
        if typeof(Info.VerifyValue) == "function" and (Input.Default ~= Input.EmptyReset and Info.VerifyValue(Input.Default) ~= true) then
            Input:SetValue(Input.EmptyReset)
            Input.Default = Input.EmptyReset
        end

        Input:UpdateColors()
        Options[Idx] = Input

        function Input:Destroy()
            Input.Destroyed = true

            if Input.Connections then
                for _, Connection in Input.Connections do
                    Connection:Disconnect()
                end
            end

            if Input.Addons then
                for Index = #Input.Addons, 1, -1 do
                    local Addon = table.remove(Input.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            if Input.TooltipTable then
                Input.TooltipTable:Destroy()
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Input)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Input
    end

    function Funcs:AddSlider(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Slider)

        local Groupbox = self
        local Container = Groupbox.Container

        local Slider = {
            Connections = {},
            Destroyed = false,

            Text = Info.Text,
            Value = Info.Default,

            Min = Info.Min,
            Max = Info.Max,

            Prefix = Info.Prefix,
            Suffix = Info.Suffix,
            Compact = Info.Compact,
            Rounding = Info.Rounding,
            HideMax = Info.HideMax,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Callback = Info.Callback,
            Changed = Info.Changed,

            Disabled = Info.Disabled,
            Visible = Info.Visible,

            AllowRightClickInput = Info.AllowRightClickInput,

            Type = "Slider",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Info.Compact and 15 or 33),
            Visible = Slider.Visible,
            Parent = Container,
        })

        local SliderLabel
        if not Info.Compact then
            SliderLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 14),
                Text = Slider.Text,
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = Holder,
            })
        end

        local Bar = New("TextButton", {
            Active = not Slider.Disabled,
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, 15),
            Text = "",
            Parent = Holder,
        })

        New("UIStroke", {
            Color = "OutlineColor",
            Parent = Bar,
        })

        local DisplayLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Text = "",
            TextSize = 14,
            ZIndex = Bar.ZIndex + 2,
            Parent = Bar,
        })
        New("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
            Color = GetTextStrokeColor,
            LineJoinMode = Enum.LineJoinMode.Miter,
            Parent = DisplayLabel,
        })

        local InputTextBox
        if Info.AllowRightClickInput then
            InputTextBox = New("TextBox", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Text = "",
                TextSize = 14,
                ZIndex = Bar.ZIndex + 3,
                Visible = false,
                ClearTextOnFocus = false,
                Parent = Bar,
            })
            New("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
                Color = GetTextStrokeColor,
                LineJoinMode = Enum.LineJoinMode.Miter,
                Parent = InputTextBox,
            })
        end

        local Fill = New("Frame", {
            BackgroundColor3 = "AccentColor",
            Size = UDim2.fromScale(0.5, 1),
            ZIndex = Bar.ZIndex + 1,
            Parent = Bar,
        })

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Bar,
            })
        )

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Fill,
            })
        )

        function Slider:UpdateColors()
            if Library.Unloaded then
                return
            end

            if SliderLabel then
                SliderLabel.TextTransparency = Slider.Disabled and 0.8 or 0
            end
            DisplayLabel.TextTransparency = Slider.Disabled and 0.8 or 0

            if Info.AllowRightClickInput then
                InputTextBox.TextTransparency = Slider.Disabled and 0.8 or 0
            end

            Fill.BackgroundColor3 = Slider.Disabled and Library.Scheme.OutlineColor or Library.Scheme.AccentColor
            Library.Registry[Fill].BackgroundColor3 = Slider.Disabled and "OutlineColor" or "AccentColor"
        end

        function Slider:Display()
            if Library.Unloaded then
                return
            end

            local CustomDisplayText = nil
            if Info.FormatDisplayValue then
                CustomDisplayText = Info.FormatDisplayValue(Slider, Slider.Value)
            end

            if CustomDisplayText then
                DisplayLabel.Text = tostring(CustomDisplayText)
            else
                if Info.Compact then
                    DisplayLabel.Text =
                        string.format("%s: %s%s%s", Slider.Text, Slider.Prefix, Slider.Value, Slider.Suffix)
                elseif Info.HideMax then
                    DisplayLabel.Text = string.format("%s%s%s", Slider.Prefix, Slider.Value, Slider.Suffix)
                else
                    DisplayLabel.Text = string.format(
                        "%s%s%s/%s%s%s",
                        Slider.Prefix,
                        Slider.Value,
                        Slider.Suffix,
                        Slider.Prefix,
                        Slider.Max,
                        Slider.Suffix
                    )
                end
            end

            local X = (Slider.Value - Slider.Min) / (Slider.Max - Slider.Min)
            Fill.Size = UDim2.fromScale(X, 1)
        end

        function Slider:OnChanged(Func)
            Slider.Changed = Func
        end

        function Slider:SetMax(Value)
            assert(Value > Slider.Min, "Max value cannot be less than the current min value.")

            Slider:SetValue(math.clamp(Slider.Value, Slider.Min, Value))
            Slider.Max = Value
            Slider:Display()
        end

        function Slider:SetMin(Value)
            assert(Value < Slider.Max, "Min value cannot be greater than the current max value.")

            Slider:SetValue(math.clamp(Slider.Value, Value, Slider.Max))
            Slider.Min = Value
            Slider:Display()
        end

        function Slider:RunChanged()
            if Slider.Disabled then
                return
            end

            Library:SafeCallback(Slider.Callback, Slider.Value)
            Library:SafeCallback(Slider.Changed, Slider.Value)
        end

        function Slider:SetValue(Str)
            local Num = tonumber(Str)
            if not Num or Num == Slider.Value then
                return
            end

            Num = math.clamp(Num, Slider.Min, Slider.Max)

            Slider.Value = Num
            Slider:Display()

            Slider:RunChanged()
        end

        function Slider:SetDisabled(Disabled: boolean)
            Slider.Disabled = Disabled

            if Slider.TooltipTable then
                Slider.TooltipTable.Disabled = Slider.Disabled
            end

            Bar.Active = not Slider.Disabled
            Slider:UpdateColors()
        end

        function Slider:SetVisible(Visible: boolean)
            Slider.Visible = Visible

            Holder.Visible = Slider.Visible
            QueueResize(Groupbox)
        end

        function Slider:SetText(Text: string)
            Slider.Text = Text
            if SliderLabel then
                SliderLabel.Text = Text
                return
            end
            Slider:Display()
        end

        function Slider:SetPrefix(Prefix: string)
            Slider.Prefix = Prefix
            Slider:Display()
        end

        function Slider:SetSuffix(Suffix: string)
            Slider.Suffix = Suffix
            Slider:Display()
        end

        if Info.AllowRightClickInput then
            local LastValidText = ""
            table.insert(Slider.Connections, InputTextBox:GetPropertyChangedSignal("Text"):Connect(function()
                local Text = InputTextBox.Text

                if #Text > 0 and not IsNumberPrefix(Text) then
                    InputTextBox.Text = LastValidText
                else
                    if Slider.Rounding == 0 and Text:find("%.") then
                        InputTextBox.Text = LastValidText
                        return
                    end

                    local Decimals = Text:match("%.(%d*)")
                    if Decimals and Slider.Rounding > 0 then
                        if #Decimals > Slider.Rounding then
                            InputTextBox.Text = LastValidText
                            return
                        end
                    end

                    LastValidText = Text
                end
            end))

            table.insert(Slider.Connections, InputTextBox.FocusLost:Connect(function()
                InputTextBox.Visible = false
                DisplayLabel.Visible = true

                local Num = tonumber(InputTextBox.Text)
                if not Num then
                    return
                end

                Num = Round(Num, Slider.Rounding)
                Slider:SetValue(Num)
            end))
        end

        local LastTap = 0
        table.insert(Slider.Connections, Bar.InputBegan:Connect(function(Input: InputObject)
            local ValidInput = IsClickInput(Input) or Input.UserInputType == Enum.UserInputType.MouseButton2
            if not ValidInput or Slider.Disabled then
                return
            end

            if Info.AllowRightClickInput then
                local IsRightClick = Input.UserInputType == Enum.UserInputType.MouseButton2
                local IsDoubleTap = false

                if Library.IsMobile and Input.UserInputType == Enum.UserInputType.Touch then
                    if tick() - LastTap < 0.3 then
                        IsDoubleTap = true
                    end

                    LastTap = tick()
                end

                if IsRightClick or IsDoubleTap then
                    InputTextBox.Text = tostring(Slider.Value)
                    InputTextBox.Visible = true
                    DisplayLabel.Visible = false

                    task.spawn(InputTextBox.CaptureFocus, InputTextBox)
                    return
                end
            end

            if not IsClickInput(Input) then
                return
            end

            if Library.ActiveTab then
                for _, Side in Library.ActiveTab.Sides do
                    Side.ScrollingEnabled = false
                end
            end

            if Library.ActiveLoading and Library.ActiveLoading.Sidebar then
                Library.ActiveLoading.Sidebar.Container.ScrollingEnabled = false
            end

            while IsDragInput(Input) and not Slider.Destroyed do
                local Location = Mouse.X
                local Scale = math.clamp((Location - Bar.AbsolutePosition.X) / Bar.AbsoluteSize.X, 0, 1)

                local OldValue = Slider.Value
                Slider.Value = Round(Slider.Min + ((Slider.Max - Slider.Min) * Scale), Slider.Rounding)

                Slider:Display()
                if Slider.Value ~= OldValue then
                    Slider:RunChanged()
                end

                RunService.RenderStepped:Wait()
            end

            if Library.ActiveTab then
                for _, Side in Library.ActiveTab.Sides do
                    Side.ScrollingEnabled = true
                end
            end

            if Library.ActiveLoading and Library.ActiveLoading.Sidebar then
                Library.ActiveLoading.Sidebar.Container.ScrollingEnabled = true
            end
        end))

        if typeof(Slider.Tooltip) == "string" or typeof(Slider.DisabledTooltip) == "string" then
            Slider.TooltipTable = Library:AddTooltip(Slider.Tooltip, Slider.DisabledTooltip, Bar)
            Slider.TooltipTable.Disabled = Slider.Disabled
        end

        Slider:UpdateColors()
        Slider:Display()
        QueueResize(Groupbox)

        Slider.Holder = Holder
        table.insert(Groupbox.Elements, Slider)

        Slider.Default = Slider.Value

        Options[Idx] = Slider

        function Slider:Destroy()
            Slider.Destroyed = true

            if Slider.Connections then
                for _, Connection in Slider.Connections do
                    Connection:Disconnect()
                end
            end

            if Slider.TooltipTable then
                Slider.TooltipTable:Destroy()
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Slider)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Slider
    end

    function Funcs:AddDropdown(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Dropdown)

        local Groupbox = self
        local Container = Groupbox.Container

        if Info.SpecialType == "Player" then
            Info.Values = GetPlayers(Info.ExcludeLocalPlayer)
            Info.AllowNull = true
        elseif Info.SpecialType == "Team" then
            Info.Values = GetTeams()
            Info.AllowNull = true
        end

        local Dropdown = {
            Connections = {},
            Destroyed = false,

            Text = typeof(Info.Text) == "string" and Info.Text or nil,

            Value = Info.Multi and {} or nil,
            Values = Info.Values,
            DisabledValues = Info.DisabledValues,
            ValueImages = Info.ValueImages,
            FormatValue = Info.FormatValue,
            FormatDisplayValue = Info.FormatDisplayValue,
            FormatListValue = Info.FormatListValue,

            Multi = Info.Multi,
            DragSelect = Info.Multi and not Library.IsMobile and Info.DragSelect == true,
            KeepDisabledValuePosition = Info.KeepDisabledValuePosition == true,

            SpecialType = Info.SpecialType,
            ExcludeLocalPlayer = Info.ExcludeLocalPlayer,
            EnablePlayerImages = Info.EnablePlayerImages,

            Tooltip = Info.Tooltip,
            DisabledTooltip = Info.DisabledTooltip,
            TooltipTable = nil,

            Callback = Info.Callback,
            Changed = Info.Changed,

            Disabled = Info.Disabled,
            Visible = Info.Visible,

            Addons = {},

            Holder = nil,
            Label = nil,
            Container = nil,

            Type = "Dropdown",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Dropdown.Text and 39 or 21),
            Visible = Dropdown.Visible,
            Parent = Container,
        })

        local Label = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            Text = Dropdown.Text,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            Visible = not not Info.Text,
            ZIndex = 3,
            Parent = Holder,
        })

        local DisplayContainer = New("TextButton", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, 21),
            Text = "",
            TextTransparency = 1,
            ZIndex = 2,
            Parent = Holder,
        })

        New("UIPadding", {
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 4),
            Parent = DisplayContainer,
        })

        local DisplayStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = DisplayContainer,
        })

        local DropdownCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            TopRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomRightRadius = UDim.new(0, Library.CornerRadius / 2),
            BottomLeftRadius = UDim.new(0, Library.CornerRadius / 2),
            Parent = DisplayContainer,
        }); table.insert(Library.SpecificCorners, DropdownCorner)

        local DisplayImage = Library:CreateIcon(nil, {
            Position = UDim2.fromOffset(-4, 3),
            Size = UDim2.fromOffset(16, 16),
            ImageTransparency = 1,
            ZIndex = 2,
            Parent = DisplayContainer,
        })

        local DisplayButton = New("TextButton", {
            Active = not Dropdown.Disabled,
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 21),
            Text = "---",
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 2,
            Parent = DisplayContainer,
        })

        local ArrowImage = Library:CreateIcon(ArrowIcon, {
            AnchorPoint = Vector2.new(1, 0.5),
            ImageColor3 = "FontColor",
            ImageTransparency = 0.5,
            Position = UDim2.fromScale(1, 0.5),
            Size = UDim2.fromOffset(16, 16),
            Parent = DisplayContainer,
        })

        local SearchBox
        if Info.Searchable then
            SearchBox = New("TextBox", {
                BackgroundTransparency = 1,
                PlaceholderText = "Search...",
                Position = UDim2.fromOffset(-8, 0),
                Size = UDim2.new(1, -12, 1, 0),
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                Visible = false,
                Parent = DisplayButton,
            })
            New("UIPadding", {
                PaddingLeft = UDim.new(0, 8),
                Parent = SearchBox,
            })

            table.insert(Dropdown.Connections, SearchBox.Focused:Connect(function()
                Library.Registry[DisplayStroke].Color = "AccentColor"
                TweenService:Create(DisplayStroke, Library.TweenInfo, {
                    Color = Library.Scheme.AccentColor,
                }):Play()
            end))

            table.insert(Dropdown.Connections, SearchBox.FocusLost:Connect(function()
                Library.Registry[DisplayStroke].Color = "OutlineColor"
                TweenService:Create(DisplayStroke, Library.TweenInfo, {
                    Color = Library.Scheme.OutlineColor,
                }):Play()
            end))
        end

        local GetValueImage = function(Value, RawValue)
            if not Value then
                return nil
            end

            local ValueImage = nil
            if Dropdown.SpecialType == "Player" and Dropdown.EnablePlayerImages == true then
                local PlayerValue = Value
                if typeof(PlayerValue) ~= "Instance" and RawValue ~= nil then
                    PlayerValue = RawValue
                end

                if typeof(PlayerValue) == "Instance" and PlayerValue:IsA("Player") then
                    ValueImage = { Url = string.format("rbxthumb://type=AvatarHeadShot&id=%s&w=48&h=48", tostring(PlayerValue.UserId)) }
                end
            end

            if Dropdown.ValueImages then
                local IconRef = Dropdown.ValueImages[Value]
                if IconRef == nil and RawValue ~= nil then
                    IconRef = Dropdown.ValueImages[RawValue]
                end

                if IconRef then
                    ValueImage = Library:GetCustomIcon(IconRef)
                end
            end

            return ValueImage
        end

        local function GetAlignedWidth()
            local Left = math.floor(DisplayContainer.AbsolutePosition.X + 0.5)
            local Right = math.floor(DisplayContainer.AbsolutePosition.X + DisplayContainer.AbsoluteSize.X + 0.5)

            return (Right - Left) / Library.DPIScale
        end

        local MenuTable
        MenuTable = Library:AddContextMenu(
            DisplayContainer,
            function()
                return UDim2.new(ToUDim(GetAlignedWidth(), MenuTable.Menu.Parent.AbsoluteSize.X), UDim.new())
            end,
            function()
                return { 0.5, DisplayContainer.AbsoluteSize.Y + 1.5 }
            end,
            2,
            function(Active: boolean)
                DisplayButton.TextTransparency = (Active and SearchBox) and 1 or 0

                SetIconProperties(ArrowImage, { ImageTransparency = Active and 0 or 0.5, Rotation = Active and 180 or 0 })

                if SearchBox then
                    SearchBox.Text = ""
                    SearchBox.Visible = Active
                end

                local Half = UDim.new(0, Library.CornerRadius / 2)
                local Zero = UDim.new(0, 0)

                DropdownCorner.TopLeftRadius = Half
                DropdownCorner.TopRightRadius = Half
                DropdownCorner.BottomRightRadius = Active and Zero or Half
                DropdownCorner.BottomLeftRadius = Active and Zero or Half

                local MenuCorner = MenuTable and MenuTable.Corner
                if MenuCorner then
                    MenuCorner.TopLeftRadius = Zero
                    MenuCorner.TopRightRadius = Zero
                    MenuCorner.BottomRightRadius = Half
                    MenuCorner.BottomLeftRadius = Half
                end
            end,
            false,
            "bottom",
            "Dropdown"
        )
        Dropdown.Menu = MenuTable

        local ItemHeight = 21
        local PoolSize = math.max(1, Info.MaxVisibleDropdownItems + 2)
        local Pool = {}
        local FilteredEntries = {}
        local TextWidths = {}

        local function GetListWidth()
            local Width = GetAlignedWidth()
            if not Info.AutoWidth then
                return Width
            end

            for _, Entry in FilteredEntries do
                local TextWidth = TextWidths[Entry.FormattedValue]
                if not TextWidth then
                    TextWidth = Library:GetTextBounds(Entry.FormattedValue, Library.Scheme.Font, 14)
                    TextWidths[Entry.FormattedValue] = TextWidth
                end

                local Extra = 16
                if Entry.ValueImage then
                    Extra += 18
                end

                if Entry.IsDivider and Entry.Title then
                    Extra += 40
                end

                Width = math.max(Width, math.ceil(TextWidth + Extra))
            end

            return Width
        end

        function Dropdown:RecalculateListSize(Count)
            local ItemCount = Count or #FilteredEntries
            local Y = math.clamp(ItemCount * ItemHeight, 0, Info.MaxVisibleDropdownItems * ItemHeight)

            MenuTable.Menu.CanvasSize = UDim2.fromOffset(0, ItemCount * ItemHeight)
            MenuTable.Menu.ScrollBarThickness = ItemCount * ItemHeight > Y and 2 or 0

            MenuTable:SetSize(function()
                return UDim2.new(ToUDim(GetListWidth(), MenuTable.Menu.Parent.AbsoluteSize.X), UDim.new(0, Y))
            end)
        end

        function Dropdown:UpdateColors()
            if Library.Unloaded then
                return
            end

            Label.TextTransparency = Dropdown.Disabled and 0.8 or 0
            DisplayButton.TextTransparency = Dropdown.Disabled and 0.8 or 0
            SetIconProperties(DisplayImage, { ImageTransparency = Dropdown.Disabled and 0.8 or 0 })
            SetIconProperties(ArrowImage, { ImageTransparency = Dropdown.Disabled and 0.8 or MenuTable.Active and 0 or 0.5 })
        end

        function Dropdown:Display()
            if Library.Unloaded then
                return
            end

            local Str = ""
            local ValueImage = nil
            local IsDictionary = not IsSequentialArray(Dropdown.Values)
            local FormatDisplayValue = Dropdown.FormatDisplayValue or Dropdown.FormatValue

            if Info.Multi then
                for Key, RawValue in Dropdown.Values do
                    local Value = IsDictionary and Key or RawValue

                    if not IsDropdownDivider(RawValue) and Dropdown.Value[Value] then
                        if not ValueImage then
                            ValueImage = GetValueImage(Value, RawValue)
                        end

                        Str = Str
                            .. (FormatDisplayValue and tostring(FormatDisplayValue(RawValue)) or tostring(RawValue))
                            .. ", "
                    end
                end

                Str = Str:sub(1, #Str - 2)
            else
                local DisplayValue = Dropdown.Value
                if IsDictionary and Dropdown.Value ~= nil then
                    DisplayValue = Dropdown.Values[Dropdown.Value]
                end

                ValueImage = GetValueImage(Dropdown.Value, DisplayValue)
                Str = DisplayValue and tostring(DisplayValue) or ""

                if Str ~= "" and FormatDisplayValue then
                    Str = tostring(FormatDisplayValue(Str))
                end
            end

            local PlainStr = Str:gsub("<[^>]*>", "")
            if utf8.len(PlainStr) and utf8.len(PlainStr) > 25 then
                Str = PlainStr:sub(1, utf8.offset(PlainStr, 23) - 1) .. "..."
            end

            DisplayButton.Text = (Str == "" and "---" or Str)

            DisplayImage = Library:ApplyIcon(DisplayImage, ValueImage)
            SetIconProperties(DisplayImage, { ImageTransparency = if ValueImage then 0 else 1 })

            DisplayButton.Size = ValueImage and UDim2.new(1, -8, 0, 21) or UDim2.new(1, 0, 0, 21)
            DisplayButton.Position = ValueImage and UDim2.fromOffset(14, 0) or UDim2.fromOffset(0, 0)
        end

        function Dropdown:OnChanged(Func)
            Dropdown.Changed = Func
        end

        function Dropdown:GetActiveValues(ReturnCount)
            local Table = {}

            if Info.Multi then
                for Value, _ in Dropdown.Value do
                    table.insert(Table, Value)
                end
            else
                if Dropdown.Value then
                    table.insert(Table, Dropdown.Value)
                end
            end

            return ReturnCount == true and GetTableSize(Table) or Table
        end

        local DragSelecting = false
        local DragStartIndex = nil
        local DragPrevMin = nil
        local DragPrevMax = nil
        local DragLastIndex = nil
        local DragInitialValues = {}
        local DragInputEndedConn = nil
        local DragInputChangedConn = nil

        local function RecomputeFilteredEntries()
            local Values = Dropdown.Values
            local DisabledValues = Dropdown.DisabledValues
            local IsDictionary = not IsSequentialArray(Values)
            local FormatListValue = Dropdown.FormatListValue or Dropdown.FormatValue

            --// Fuzzy-match dropdown values the same way the sidebar search
            --// does, so e.g. "clr" can find "Clear Inventory" in a list \\--
            local SearchQuery = SearchBox and NormalizeSearch(LowerText(SearchBox.Text)) or ""
            local IsSearching = SearchQuery ~= ""

            local Keys = {}
            for Key in Values do
                table.insert(Keys, Key)
            end

            if not IsDictionary then
                table.sort(Keys)
            end

            local Groups = { { Items = {} } }
            local Count = 0

            for _, Key in Keys do
                local RawValue = Values[Key]

                if IsDropdownDivider(RawValue) then
                    if not IsDictionary then
                        local Title = RawValue.Title and tostring(RawValue.Title) or nil

                        table.insert(Groups, {
                            Divider = {
                                IsDivider = true,
                                Title = Title,
                                FormattedValue = Title or "",
                            },
                            Items = {},
                        })
                    end

                    continue
                end

                local Value = IsDictionary and Key or RawValue
                local FormattedValue = tostring(FormatListValue and FormatListValue(RawValue) or RawValue)

                local MatchScore = 0
                if IsSearching then
                    local Matched, Score = FuzzyScore(LowerText((FormattedValue:gsub("<[^>]*>", ""))), SearchQuery)
                    if not Matched then
                        continue
                    end
                    MatchScore = Score
                end

                local IsDisabled = table.find(DisabledValues, Value) ~= nil
                    or (RawValue ~= nil and RawValue ~= Value and table.find(DisabledValues, RawValue) ~= nil)

                local Entry = {
                    Value = Value,
                    RawValue = RawValue,
                    FormattedValue = FormattedValue,
                    IsDisabled = IsDisabled,
                    ValueImage = GetValueImage(Value, RawValue),
                    MatchScore = MatchScore,
                    Order = Count + 1,
                }

                Count += 1
                table.insert(Groups[#Groups].Items, Entry)
            end

            table.clear(FilteredEntries)

            for _, Group in Groups do
                local Items = Group.Items
                if IsSearching then
                    if #Items == 0 then
                        continue
                    end

                    --// Best matches first; ties fall back to original order \\--
                    table.sort(Items, function(A, B)
                        if A.MatchScore ~= B.MatchScore then
                            return A.MatchScore > B.MatchScore
                        end
                        return A.Order < B.Order
                    end)
                end

                if Group.Divider then
                    table.insert(FilteredEntries, Group.Divider)
                end

                if Dropdown.KeepDisabledValuePosition then
                    for _, Entry in Items do
                        table.insert(FilteredEntries, Entry)
                    end

                    continue
                end

                for _, Entry in Items do
                    if not Entry.IsDisabled then
                        table.insert(FilteredEntries, Entry)
                    end
                end

                for _, Entry in Items do
                    if Entry.IsDisabled then
                        table.insert(FilteredEntries, Entry)
                    end
                end
            end
        end

        local function GetFirstVisibleIndex()
            local Total = #FilteredEntries
            if Total <= PoolSize then
                return 1
            end

            local MaxFirst = Total - PoolSize + 1
            local ScrollY = MenuTable.Menu.CanvasPosition.Y / Library.DPIScale
            local Index = math.floor(ScrollY / ItemHeight) + 1
            return math.clamp(Index, 1, MaxFirst)
        end

        function Dropdown:RefreshPool()
            local Total = #FilteredEntries
            local First = GetFirstVisibleIndex()

            for SlotIndex, Row in Pool do
                local DataIndex = First + SlotIndex - 1
                local Entry = FilteredEntries[DataIndex]

                Row.Entry = Entry
                Row.Index = Entry and DataIndex or nil

                if not Entry then
                    Row.Container.Visible = false
                    continue
                end

                Row.Container.Visible = true
                Row.Container.Position = UDim2.fromOffset(0, (DataIndex - 1) * ItemHeight)

                local IsLast = DataIndex == Total
                Row.Corner.BottomRightRadius = IsLast and UDim.new(0, Library.CornerRadius / 2) or UDim.new(0, 0)
                Row.Corner.BottomLeftRadius = IsLast and UDim.new(0, Library.CornerRadius / 2) or UDim.new(0, 0)

                Row.Button.Text = Entry.FormattedValue
                Row.Button.TextXAlignment = Entry.IsDivider and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
                Row.LeftLine.Visible = Entry.IsDivider == true
                Row.RightLine.Visible = Entry.IsDivider == true and Entry.Title ~= nil

                if Entry.IsDivider then
                    Row.Image.Visible = false
                    Row.Button.Size = UDim2.new(1, 0, 0, ItemHeight - 1)
                    Row.Button.Position = UDim2.fromOffset(0, 0)

                    if Entry.Title then
                        local TitleWidth = Library:GetTextBounds(Entry.Title, Library.Scheme.Font, 14)
                        local HalfWidth = TitleWidth // 2 + 10

                        Row.LeftLine.Size = UDim2.new(0.5, -7 - HalfWidth, 0, 2)
                        Row.RightLine.Size = UDim2.new(0.5, -7 - HalfWidth, 0, 2)
                    else
                        Row.LeftLine.Size = UDim2.new(1, -14, 0, 2)
                    end

                    Row:UpdateButton()
                    continue
                end

                if Entry.ValueImage then
                    Row.Image = Library:ApplyIcon(Row.Image, Entry.ValueImage)
                    Row.Image.Visible = true
                    Row.Button.Size = UDim2.new(1, -18, 0, ItemHeight)
                    Row.Button.Position = UDim2.fromOffset(18, 0)
                else
                    Row.Image.Visible = false
                    Row.Button.Size = UDim2.new(1, 0, 0, ItemHeight)
                    Row.Button.Position = UDim2.fromOffset(0, 0)
                end

                Row:UpdateButton()
            end
        end

        function Dropdown:RunChanged()
            if Dropdown.Disabled then
                return
            end

            Library:SafeCallback(Dropdown.Callback, Dropdown.Value)
            Library:SafeCallback(Dropdown.Changed, Dropdown.Value)
        end

        local function StopDragSelect()
            DragSelecting = false
            DragStartIndex = nil
            DragPrevMin = nil
            DragPrevMax = nil
            DragLastIndex = nil
            table.clear(DragInitialValues)

            if DragInputEndedConn then
                DragInputEndedConn:Disconnect()
                DragInputEndedConn = nil
            end

            if DragInputChangedConn then
                DragInputChangedConn:Disconnect()
                DragInputChangedConn = nil
            end
        end

        local DragActiveCount = 0

        local function ApplyDragIndex(Index, InRange)
            local Entry = FilteredEntries[Index]
            if not Entry or Entry.IsDisabled or Entry.IsDivider then
                return
            end

            local Try = DragInitialValues[Entry.Value]
            if InRange then
                Try = not Try
            end

            local WantActive = Try and true or false
            local IsActive = Dropdown.Value[Entry.Value] and true or false
            if WantActive == IsActive then
                return
            end

            if not WantActive and DragActiveCount == 1 and not Info.AllowNull then
                return
            end

            Dropdown.Value[Entry.Value] = WantActive and true or nil
            DragActiveCount += WantActive and 1 or -1
        end

        local function ApplyDragRange(From, To, InRange)
            for Index = From, To do
                ApplyDragIndex(Index, InRange)
            end
        end

        local function UpdateDrag(CurrentIndex)
            if CurrentIndex == nil or CurrentIndex == DragLastIndex then
                return
            end

            DragLastIndex = CurrentIndex

            local Min = math.min(DragStartIndex, CurrentIndex)
            local Max = math.max(DragStartIndex, CurrentIndex)
            DragActiveCount = Dropdown:GetActiveValues(true)

            if DragPrevMin == nil then
                ApplyDragRange(Min, Max, true)
            else
                if DragPrevMin < Min then
                    ApplyDragRange(DragPrevMin, Min - 1, false)
                end
                if DragPrevMax > Max then
                    ApplyDragRange(Max + 1, DragPrevMax, false)
                end
                if Min < DragPrevMin then
                    ApplyDragRange(Min, DragPrevMin - 1, true)
                end
                if Max > DragPrevMax then
                    ApplyDragRange(DragPrevMax + 1, Max, true)
                end
            end

            DragPrevMin = Min
            DragPrevMax = Max

            for _, OtherRow in Pool do
                OtherRow:UpdateButton()
            end
        end

        local function CreatePoolRow()
            local Row = {
                Entry = nil,
                Index = nil
            }

            local Container = New("Frame", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, ItemHeight),
                Visible = false,
                Parent = MenuTable.Menu,
            })

            local Corner = New("UICorner", {
                TopLeftRadius = UDim.new(0, 0),
                TopRightRadius = UDim.new(0, 0),
                BottomRightRadius = UDim.new(0, 0),
                BottomLeftRadius = UDim.new(0, 0),
                Parent = Container,
            }); table.insert(Library.SpecificCorners, Corner)

            local Image = Library:CreateIcon(nil, {
                ImageTransparency = 0.5,
                Size = UDim2.fromOffset(16, 16),
                Position = UDim2.fromOffset(4, 3),
                Visible = false,
                Parent = Container,
            })

            local Button = New("TextButton", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, ItemHeight),
                RichText = true,
                Text = "",
                TextSize = 14,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = Container,
            })
            New("UIPadding", {
                PaddingLeft = UDim.new(0, 7),
                PaddingRight = UDim.new(0, 7),
                Parent = Button,
            })

            local LeftLine = New("Frame", {
                BackgroundColor3 = "MainColor",
                BorderColor3 = "OutlineColor",
                BorderSizePixel = 1,
                Position = UDim2.fromOffset(7, (ItemHeight - 1) / 2 - 1),
                Visible = false,
                Parent = Container,
            })

            local RightLine = New("Frame", {
                AnchorPoint = Vector2.new(1, 0),
                BackgroundColor3 = "MainColor",
                BorderColor3 = "OutlineColor",
                BorderSizePixel = 1,
                Position = UDim2.new(1, -7, 0, (ItemHeight - 1) / 2 - 1),
                Visible = false,
                Parent = Container,
            })

            Row.Container = Container
            Row.Corner = Corner
            Row.Image = Image
            Row.Button = Button
            Row.LeftLine = LeftLine
            Row.RightLine = RightLine

            function Row:UpdateButton()
                local Entry = Row.Entry
                if not Entry then
                    return
                end

                if Entry.IsDivider then
                    Row.Selected = false
                    Container.BackgroundTransparency = 1
                    Button.TextTransparency = 0.5
                    return
                end

                local Selected
                if Info.Multi then
                    Selected = Dropdown.Value[Entry.Value]
                else
                    Selected = Dropdown.Value == Entry.Value
                end

                Row.Selected = Selected and true or false

                Container.BackgroundTransparency = Selected and 0 or 1
                Button.TextTransparency = Entry.IsDisabled and 0.8 or Selected and 0 or 0.5

                if Entry.ValueImage then
                    SetIconProperties(Row.Image, { ImageTransparency = Entry.IsDisabled and 0.8 or Selected and 0 or 0.5 })
                end
            end

            table.insert(Dropdown.Connections, Button.MouseButton1Click:Connect(function()
                local Entry = Row.Entry
                if not Entry or Entry.IsDisabled or Entry.IsDivider or DragSelecting then
                    return
                end

                local Selected
                if Info.Multi then
                    Selected = Dropdown.Value[Entry.Value]
                else
                    Selected = Dropdown.Value == Entry.Value
                end

                local Try = not Selected
                if not (Dropdown:GetActiveValues(true) == 1 and not Try and not Info.AllowNull) then
                    Selected = Try
                    if Info.Multi then
                        Dropdown.Value[Entry.Value] = Selected and true or nil
                    else
                        Dropdown.Value = Selected and Entry.Value or nil
                    end

                    for _, OtherRow in Pool do
                        OtherRow:UpdateButton()
                    end
                end

                Row:UpdateButton()
                Dropdown:Display()

                Library:UpdateDependencyBoxes()
                Dropdown:RunChanged()
            end))

            table.insert(Dropdown.Connections, Button.MouseEnter:Connect(function()
                local Entry = Row.Entry
                if not Entry or Entry.IsDisabled or Entry.IsDivider then
                    return
                end

                if Row.Selected then
                    return
                end

                TweenService:Create(Container, Library.TweenInfo, {
                    BackgroundTransparency = 0.85,
                }):Play()
                TweenService:Create(Button, Library.TweenInfo, {
                    TextTransparency = 0.25,
                }):Play()

                TweenIcon(Row.Image, { ImageTransparency = 0.25 })
            end))

            table.insert(Dropdown.Connections, Button.MouseLeave:Connect(function()
                local Entry = Row.Entry
                if not Entry or Entry.IsDisabled or Entry.IsDivider then
                    return
                end

                if Row.Selected then
                    return
                end

                TweenService:Create(Container, Library.TweenInfo, {
                    BackgroundTransparency = 1,
                }):Play()
                TweenService:Create(Button, Library.TweenInfo, {
                    TextTransparency = 0.5,
                }):Play()

                TweenIcon(Row.Image, { ImageTransparency = 0.5 })
            end))

            table.insert(Dropdown.Connections, Button.InputBegan:Connect(function(StartInput)
                if not (Info.Multi and Dropdown.DragSelect and not Library.IsMobile) then
                    return
                end

                local Entry = Row.Entry
                if not Entry or Entry.IsDisabled or Entry.IsDivider then
                    return
                end

                if not IsMouseInput(StartInput) then
                    return
                end

                DragSelecting = true
                DragStartIndex = Row.Index
                table.clear(DragInitialValues)

                for _, FilteredEntry in FilteredEntries do
                    if FilteredEntry.IsDivider then continue end
                    DragInitialValues[FilteredEntry.Value] = Dropdown.Value[FilteredEntry.Value]
                end

                UpdateDrag(Row.Index)

                if DragInputEndedConn then DragInputEndedConn:Disconnect() end
                if DragInputChangedConn then DragInputChangedConn:Disconnect() end

                DragInputChangedConn = Library:GiveSignal(UserInputService.InputChanged:Connect(function(ChangeInput)
                    if not IsMovementInput(ChangeInput) and ChangeInput ~= StartInput then
                        return
                    end

                    local Pos = ChangeInput.Position
                    for _, OtherRow in Pool do
                        if OtherRow.Entry and Library:MouseIsOverFrame(OtherRow.Button, Pos) then
                            UpdateDrag(OtherRow.Index)
                            break
                        end
                    end
                end))

                DragInputEndedConn = Library:GiveSignal(UserInputService.InputEnded:Connect(function(EndInput)
                    if EndInput ~= StartInput and not (IsMouseInput(EndInput) and EndInput.UserInputType == StartInput.UserInputType) then
                        return
                    end

                    Dropdown:Display()
                    Library:UpdateDependencyBoxes()
                    Dropdown:RunChanged()

                    StopDragSelect()
                end))

                table.insert(Dropdown.Connections, DragInputEndedConn)
                table.insert(Dropdown.Connections, DragInputChangedConn)
            end))

            return Row
        end

        function Dropdown:BuildDropdownList()
            StopDragSelect()

            RecomputeFilteredEntries()

            if MenuTable.Menu.CanvasPosition ~= Vector2.zero then
                MenuTable.Menu.CanvasPosition = Vector2.zero
            end

            Dropdown:RefreshPool()
            Dropdown:RecalculateListSize(#FilteredEntries)
        end

        local EnsurePool = function()
            if #Pool > 0 then
                return
            end

            for _ = 1, PoolSize do
                table.insert(Pool, CreatePoolRow())
            end

            Dropdown:RefreshPool()
        end

        table.insert(Dropdown.Connections, MenuTable.Menu:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
            Dropdown:RefreshPool()
        end))

        local function ValueExists(Val)
            if IsDropdownDivider(Val) then
                return false
            end

            if IsSequentialArray(Dropdown.Values) then
                for _, Existing in Dropdown.Values do
                    if Existing == Val then
                        return true
                    end
                end

                return false
            end

            return Dropdown.Values[Val] ~= nil
        end

        function Dropdown:SetValue(Value)
            if Info.Multi then
                if typeof(Value) == "string" then
                    Value = if Value == "" then {} else { [Value] = true }
                end

                local Table = {}

                for Val, Active in Value or {} do
                    if typeof(Active) ~= "boolean" then
                        Table[Active] = true
                    elseif Active and ValueExists(Val) then
                        Table[Val] = true
                    end
                end

                Dropdown.Value = Table
            else
                if ValueExists(Value) then
                    Dropdown.Value = Value
                elseif not Value then
                    Dropdown.Value = nil
                end
            end

            Dropdown:Display()
            for _, Row in Pool do
                Row:UpdateButton()
            end

            if not Dropdown.Disabled then
                Library:UpdateDependencyBoxes()
            end

            Dropdown:RunChanged()
        end

        function Dropdown:SetValues(Values)
            Dropdown.Values = Values

            local Changed = false
            if Info.Multi then
                for Val in Dropdown.Value do
                    if not ValueExists(Val) then
                        Dropdown.Value[Val] = nil
                        Changed = true
                    end
                end

            elseif Dropdown.Value ~= nil and not ValueExists(Dropdown.Value) then
                Dropdown.Value = nil
                Changed = true
            end

            Dropdown:BuildDropdownList()
            Dropdown:Display()

            if Changed and not Dropdown.Disabled then
                Library:UpdateDependencyBoxes()
            end

            if Changed then
                Dropdown:RunChanged()
            end
        end

        function Dropdown:AddValues(Values)
            if typeof(Values) ~= "table" and typeof(Values) ~= "string" then
                return
            end

            local IsDictionary = not IsSequentialArray(Dropdown.Values)
            if IsDictionary then
                if typeof(Values) == "string" then
                    Dropdown.Values[Values] = Values

                elseif IsSequentialArray(Values) then
                    for _, Val in Values do
                        Dropdown.Values[Val] = Val
                    end

                else
                    for Key, Val in Values do
                        Dropdown.Values[Key] = Val
                    end
                end
            else
                if typeof(Values) == "table" then
                    for _, Val in Values do
                        table.insert(Dropdown.Values, Val)
                    end
                else
                    table.insert(Dropdown.Values, Values)
                end
            end

            Dropdown:BuildDropdownList()
        end

        function Dropdown:SetDisabledValues(DisabledValues)
            Dropdown.DisabledValues = DisabledValues
            Dropdown:BuildDropdownList()
        end

        function Dropdown:AddDisabledValues(DisabledValues)
            if typeof(DisabledValues) == "table" then
                for _, val in DisabledValues do
                    table.insert(Dropdown.DisabledValues, val)
                end
            elseif typeof(DisabledValues) == "string" then
                table.insert(Dropdown.DisabledValues, DisabledValues)
            else
                return
            end

            Dropdown:BuildDropdownList()
        end

        function Dropdown:SetValueImages(ValueImages)
            if typeof(ValueImages) ~= "table" then
                return
            end

            Dropdown.ValueImages = ValueImages
            Dropdown:BuildDropdownList()
        end

        function Dropdown:AddValueImages(ValueImages)
            if typeof(ValueImages) ~= "table" then
                return
            end

            for key, val in ValueImages do
                Dropdown.ValueImages[key] = val
            end

            Dropdown:BuildDropdownList()
        end

        function Dropdown:SetDisabled(Disabled: boolean)
            Dropdown.Disabled = Disabled

            if Dropdown.TooltipTable then
                Dropdown.TooltipTable.Disabled = Dropdown.Disabled
            end

            MenuTable:Close()
            DisplayButton.Active = not Dropdown.Disabled
            Dropdown:UpdateColors()
            Library:UpdateAddons(Dropdown)

            Library:UpdateDependencyBoxes()
        end

        function Dropdown:SetVisible(Visible: boolean)
            Dropdown.Visible = Visible

            Holder.Visible = Dropdown.Visible
            QueueResize(Groupbox)
        end

        function Dropdown:SetText(Text: string)
            Dropdown.Text = Text
            Holder.Size = UDim2.new(1, 0, 0, Text and 39 or 21)

            Label.Text = Text and Text or ""
            Label.Visible = not not Text
        end

        function Dropdown:SetDragSelect(Value: boolean)
            if not Info.Multi or Library.IsMobile then
                Value = false
            end

            Dropdown.DragSelect = Value == true
            Dropdown:BuildDropdownList()
        end

        local ToggleDropdown = function()
            if Dropdown.Disabled then
                return
            end

            EnsurePool()
            MenuTable:Toggle()
        end

        table.insert(Dropdown.Connections, DisplayContainer.MouseButton1Click:Connect(ToggleDropdown))
        table.insert(Dropdown.Connections, DisplayButton.MouseButton1Click:Connect(ToggleDropdown))

        if SearchBox then
            table.insert(Dropdown.Connections, SearchBox:GetPropertyChangedSignal("Text"):Connect(Dropdown.BuildDropdownList))
        end

        local Defaults = (function()
            local Resolved = {}
            local Default = Info.Default
            if Default == nil then
                return Resolved
            end

            local IsDictionary = not IsSequentialArray(Dropdown.Values)
            local function ResolveOne(Candidate)
                if IsDictionary then
                    return Dropdown.Values[Candidate] ~= nil and Candidate or nil
                end

                for _, Existing in Dropdown.Values do
                    if Existing == Candidate then
                        return Existing
                    end
                end

                return nil
            end

            local DefaultType = typeof(Default)
            if DefaultType == "string" then
                local Value = ResolveOne(Default)
                if Value ~= nil then
                    table.insert(Resolved, Value)
                end

            elseif DefaultType == "table" then
                for _, Candidate in Default do
                    local Value = ResolveOne(Candidate)
                    if Value ~= nil then
                        table.insert(Resolved, Value)
                    end
                end

            elseif Dropdown.Values[Default] ~= nil and not IsDropdownDivider(Dropdown.Values[Default]) then
                table.insert(Resolved, IsDictionary and Default or Dropdown.Values[Default])
            end

            return Resolved
        end)()

        for _, SelectValue in Defaults do
            if Info.Multi then
                Dropdown.Value[SelectValue] = true
            else
                Dropdown.Value = SelectValue
                break
            end
        end

        if typeof(Dropdown.Tooltip) == "string" or typeof(Dropdown.DisabledTooltip) == "string" then
            Dropdown.TooltipTable = Library:AddTooltip(Dropdown.Tooltip, Dropdown.DisabledTooltip, DisplayContainer)
            Dropdown.TooltipTable.Disabled = Dropdown.Disabled
        end

        Dropdown:UpdateColors()
        Dropdown:Display()
        Dropdown:BuildDropdownList()
        QueueResize(Groupbox)

        Dropdown.Holder = Holder
        Dropdown.Label = Label
        Dropdown.Container = DisplayContainer

        Dropdown.AddSettings = BaseAddons.__index.AddSettings
        table.insert(Groupbox.Elements, Dropdown)

        Dropdown.Default = Defaults
        Dropdown.DefaultValues = Dropdown.Values

        Options[Idx] = Dropdown

        function Dropdown:Destroy()
            Dropdown.Destroyed = true

            StopDragSelect()

            if Dropdown.Connections then
                for _, Connection in Dropdown.Connections do
                    Connection:Disconnect()
                end
            end

            if Dropdown.Addons then
                for Index = #Dropdown.Addons, 1, -1 do
                    local Addon = table.remove(Dropdown.Addons, Index)
                    if Addon and Addon.Destroy then
                        Addon:Destroy()
                    end
                end
            end

            if Dropdown.TooltipTable then
                Dropdown.TooltipTable:Destroy()
            end

            if MenuTable then
                MenuTable:Destroy()
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Dropdown)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Dropdown
    end

    function Funcs:AddViewport(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Viewport)

        local Groupbox = self
        local Container = Groupbox.Container

        local Dragging, Pinching = false, false
        local LastMousePos, LastPinchDist = nil, 0

        local ViewportObject = Info.Object
        if Info.Clone and typeof(Info.Object) == "Instance" then
            if Info.Object.Archivable then
                ViewportObject = ViewportObject:Clone()
            else
                Info.Object.Archivable = true
                ViewportObject = ViewportObject:Clone()
                Info.Object.Archivable = false
            end
        end

        local Viewport = {
            Connections = {},
            Destroyed = false,

            Object = ViewportObject :: PVInstance,
            Camera = if not Info.Camera then Instance.new("Camera") else Info.Camera,
            Interactive = Info.Interactive,
            AutoFocus = Info.AutoFocus,
            Visible = Info.Visible,
            Type = "Viewport",
        }

        assert(
            typeof(Viewport.Object) == "Instance" and (Viewport.Object:IsA("BasePart") or Viewport.Object:IsA("Model")),
            "Instance must be a BasePart or Model."
        )

        assert(
            typeof(Viewport.Camera) == "Instance" and Viewport.Camera:IsA("Camera"),
            "Camera must be a valid Camera instance."
        )

        local function GetModelSize(model)
            if model:IsA("BasePart") then
                return model.Size
            end

            return select(2, model:GetBoundingBox())
        end

        local function FocusCamera()
            local ModelSize = GetModelSize(Viewport.Object)
            local MaxExtent = math.max(ModelSize.X, ModelSize.Y, ModelSize.Z)
            local CameraDistance = MaxExtent * 2
            local ModelPosition = (Viewport.Object :: PVInstance):GetPivot().Position

            Viewport.Camera.CFrame = CFrame.new(ModelPosition + Vector3.new(0, MaxExtent / 2, CameraDistance), ModelPosition)
        end

        local function GetPivotPosition()
            return (Viewport.Object :: PVInstance):GetPivot().Position
        end

        local function OrbitCamera(Yaw: number, Pitch: number)
            local Position = GetPivotPosition()
            local Camera = Viewport.Camera

            local RotationY = CFrame.fromAxisAngle(Vector3.new(0, 1, 0), Yaw)
            Camera.CFrame = CFrame.new(Position) * RotationY * CFrame.new(-Position) * Camera.CFrame

            local RotationX = CFrame.fromAxisAngle(Camera.CFrame.RightVector, Pitch)
            local PitchedCFrame = CFrame.new(Position) * RotationX * CFrame.new(-Position) * Camera.CFrame

            if PitchedCFrame.UpVector.Y > 0.1 then
                Camera.CFrame = PitchedCFrame
            end
        end

        local function ZoomCamera(Amount: number)
            Viewport.Camera.CFrame += Viewport.Camera.CFrame.LookVector * Amount
        end

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Info.Height),
            Visible = Viewport.Visible,
            Parent = Container,
        })

        local Box = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            BorderColor3 = "OutlineColor",
            BorderSizePixel = 1,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.fromScale(1, 1),
            Parent = Holder,
        })

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 4),
            Parent = Box,
        })

        local ViewportFrame = New("ViewportFrame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Parent = Box,
            CurrentCamera = Viewport.Camera,
            Active = Viewport.Interactive,
        })

        table.insert(Viewport.Connections, ViewportFrame.MouseEnter:Connect(function()
            if not Viewport.Interactive then
                return
            end

            for _, Side in Groupbox.Tab.Sides do
                Side.ScrollingEnabled = false
            end
        end))

        table.insert(Viewport.Connections, ViewportFrame.MouseLeave:Connect(function()
            if not Viewport.Interactive then
                return
            end

            for _, Side in Groupbox.Tab.Sides do
                Side.ScrollingEnabled = true
            end
        end))

        table.insert(Viewport.Connections, ViewportFrame.InputBegan:Connect(function(input)
            if not Viewport.Interactive then
                return
            end

            if input.UserInputType == Enum.UserInputType.MouseButton2 or (input.UserInputType == Enum.UserInputType.Touch and not Pinching) then
                Dragging = true
                LastMousePos = input.Position
            end
        end))

        table.insert(Viewport.Connections, UserInputService.InputEnded:Connect(function(input)
            if Library.Unloaded then
                return
            end

            if not Viewport.Interactive then
                return
            end

            if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.Touch then
                Dragging = false
            end
        end))

        table.insert(Viewport.Connections, UserInputService.InputChanged:Connect(function(input)
            if Library.Unloaded then
                return
            end

            if not Viewport.Interactive or not Dragging or Pinching then
                return
            end

            if
                input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch
            then
                local MouseDelta = input.Position - LastMousePos
                LastMousePos = input.Position

                OrbitCamera(-MouseDelta.X * 0.01, -MouseDelta.Y * 0.01)
            end
        end))

        table.insert(Viewport.Connections, ViewportFrame.InputChanged:Connect(function(input)
            if not Viewport.Interactive then
                return
            end

            if input.UserInputType == Enum.UserInputType.MouseWheel then
                ZoomCamera(input.Position.Z * 2)
            end
        end))

        table.insert(Viewport.Connections, UserInputService.TouchPinch:Connect(function(touchPositions, _, _, state)
            if Library.Unloaded then
                return
            end

            if not Viewport.Interactive or not Library:MouseIsOverFrame(ViewportFrame, touchPositions[1]) then
                return
            end

            if state == Enum.UserInputState.Begin then
                Pinching = true
                Dragging = false
                LastPinchDist = (touchPositions[1] - touchPositions[2]).Magnitude
            elseif state == Enum.UserInputState.Change then
                local currentDist = (touchPositions[1] - touchPositions[2]).Magnitude
                local delta = (currentDist - LastPinchDist) * 0.1
                LastPinchDist = currentDist
                ZoomCamera(delta)
            elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
                Pinching = false
            end
        end))

        ;(Viewport.Object :: PVInstance).Parent = ViewportFrame
        if Viewport.AutoFocus then
            FocusCamera()
        end

        function Viewport:SetObject(Object: Instance, Clone: boolean?)
            assert(Object, "Object cannot be nil.")

            if Clone then
                Object = Object:Clone()
            end

            if Viewport.Object then
                Viewport.Object:Destroy()
            end

            Viewport.Object = Object
            ;(Viewport.Object :: PVInstance).Parent = ViewportFrame

            QueueResize(Groupbox)
        end

        function Viewport:SetHeight(Height: number)
            assert(Height > 0, "Height must be greater than 0.")

            Holder.Size = UDim2.new(1, 0, 0, Height)
            QueueResize(Groupbox)
        end

        function Viewport:Focus()
            if not Viewport.Object then
                return
            end

            FocusCamera()
        end

        function Viewport:SetCamera(Camera: Instance)
            assert(
                Camera and typeof(Camera) == "Instance" and Camera:IsA("Camera"),
                "Camera must be a valid Camera instance."
            )

            Viewport.Camera = Camera
            ViewportFrame.CurrentCamera = Camera
        end

        function Viewport:SetCameraCFrame(NewCFrame: CFrame)
            assert(typeof(NewCFrame) == "CFrame", "CFrame must be a valid CFrame.")

            Viewport.Camera.CFrame = NewCFrame
        end

        function Viewport:GetCameraCFrame(): CFrame
            return Viewport.Camera.CFrame
        end

        function Viewport:Rotate(Yaw: number, Pitch: number?)
            if not Viewport.Object then
                return
            end

            OrbitCamera(math.rad(Yaw or 0), math.rad(Pitch or 0))
        end

        function Viewport:Zoom(Amount: number)
            assert(typeof(Amount) == "number", "Amount must be a number.")

            ZoomCamera(Amount)
        end

        function Viewport:LookAt(Target: Vector3?)
            if not Target and not Viewport.Object then
                return
            end

            Viewport.Camera.CFrame = CFrame.lookAt(Viewport.Camera.CFrame.Position, Target or GetPivotPosition())
        end

        function Viewport:SetDistance(Distance: number)
            assert(typeof(Distance) == "number" and Distance > 0, "Distance must be greater than 0.")
            if not Viewport.Object then
                return
            end

            local Position = GetPivotPosition()
            local Offset = Viewport.Camera.CFrame.Position - Position
            local Direction = Offset.Magnitude > 0 and Offset.Unit or -Viewport.Camera.CFrame.LookVector

            Viewport.Camera.CFrame = CFrame.lookAt(Position + Direction * Distance, Position)
        end

        function Viewport:GetDistance(): number
            if not Viewport.Object then
                return 0
            end

            return (Viewport.Camera.CFrame.Position - GetPivotPosition()).Magnitude
        end

        function Viewport:SetFieldOfView(FieldOfView: number)
            assert(typeof(FieldOfView) == "number", "FieldOfView must be a number.")

            Viewport.Camera.FieldOfView = math.clamp(FieldOfView, 1, 120)
        end

        function Viewport:SetInteractive(Interactive: boolean)
            Viewport.Interactive = Interactive
            ViewportFrame.Active = Interactive
        end

        function Viewport:SetVisible(Visible: boolean)
            Viewport.Visible = Visible

            Holder.Visible = Viewport.Visible
            QueueResize(Groupbox)
        end

        QueueResize(Groupbox)

        Viewport.Holder = Holder
        table.insert(Groupbox.Elements, Viewport)

        Options[Idx] = Viewport

        function Viewport:Destroy()
            Viewport.Destroyed = true

            if Viewport.Connections then
                for _, Connection in Viewport.Connections do
                    Connection:Disconnect()
                end
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Viewport)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Viewport
    end

    function Funcs:AddImage(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Image)

        local Groupbox = self
        local Container = Groupbox.Container

        local Image = {
            Connections = {},
            Destroyed = false,

            Image = Info.Image,
            Color = Info.Color,
            RectOffset = Info.RectOffset,
            RectSize = Info.RectSize,
            Height = Info.Height,
            ScaleType = Info.ScaleType,
            Transparency = Info.Transparency,
            BackgroundTransparency = Info.BackgroundTransparency,

            Visible = Info.Visible,
            Type = "Image",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Info.Height),
            Visible = Image.Visible,
            Parent = Container,
        })

        local Box = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            BackgroundTransparency = Image.BackgroundTransparency,
            ClipsDescendants = true,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.fromScale(1, 1),
            Parent = Holder,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                Parent = Box,
            })
        )
        New("UIStroke", {
            Color = "OutlineColor",
            Parent = Box,
        })

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 4),
            Parent = Box,
        })

        local Icon = Library:GetCustomIcon(Image.Image)
        assert(Icon, "Image must be a valid Roblox asset or a valid URL or a valid lucide icon.")

        local ImageLabel = New("ImageLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            ImageTransparency = Image.Transparency,
            ImageColor3 = Image.Color,
            ScaleType = Image.ScaleType,
            Parent = Box,
        })
        FillInstance(ImageContent(Icon), ImageLabel)

        function Image:SetHeight(Height: number)
            assert(Height > 0, "Height must be greater than 0.")

            Image.Height = Height
            Holder.Size = UDim2.new(1, 0, 0, Height)
            QueueResize(Groupbox)
        end

        function Image:SetImage(NewImage: string)
            assert(typeof(NewImage) == "string", "Image must be a string.")

            local Icon = Library:GetCustomIcon(NewImage)
            assert(Icon, "Image must be a valid Roblox asset or a valid URL or a valid lucide icon.")

            Image.RectOffset = Icon.ImageRectOffset
            Image.RectSize = Icon.ImageRectSize

            FillInstance(ImageContent(Icon), ImageLabel)
            Image.Image = Icon.Url
        end

        function Image:SetColor(Color: Color3)
            assert(typeof(Color) == "Color3", "Color must be a Color3 value.")

            ImageLabel.ImageColor3 = Color
            Image.Color = Color
        end

        function Image:SetRectOffset(RectOffset: Vector2)
            assert(typeof(RectOffset) == "Vector2", "RectOffset must be a Vector2 value.")

            ImageLabel.ImageRectOffset = RectOffset
            Image.RectOffset = RectOffset
        end

        function Image:SetRectSize(RectSize: Vector2)
            assert(typeof(RectSize) == "Vector2", "RectSize must be a Vector2 value.")

            ImageLabel.ImageRectSize = RectSize
            Image.RectSize = RectSize
        end

        function Image:SetScaleType(ScaleType: Enum.ScaleType)
            assert(
                typeof(ScaleType) == "EnumItem" and ScaleType:IsA("ScaleType"),
                "ScaleType must be a valid Enum.ScaleType."
            )

            ImageLabel.ScaleType = ScaleType
            Image.ScaleType = ScaleType
        end

        function Image:SetTransparency(Transparency: number)
            assert(typeof(Transparency) == "number", "Transparency must be a number between 0 and 1.")
            assert(Transparency >= 0 and Transparency <= 1, "Transparency must be between 0 and 1.")

            ImageLabel.ImageTransparency = Transparency
            Image.Transparency = Transparency
        end

        function Image:SetVisible(Visible: boolean)
            Image.Visible = Visible

            Holder.Visible = Image.Visible
            QueueResize(Groupbox)
        end

        QueueResize(Groupbox)

        Image.Holder = Holder
        table.insert(Groupbox.Elements, Image)

        Options[Idx] = Image

        function Image:Destroy()
            Image.Destroyed = true

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Image)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Image
    end

    function Funcs:AddVideo(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.Video)

        local Groupbox = self
        local Container = Groupbox.Container

        local Video = {
            Connections = {},
            Destroyed = false,

            Video = Info.Video,
            Looped = Info.Looped,
            Playing = Info.Playing,
            Volume = Info.Volume,
            Height = Info.Height,
            Visible = Info.Visible,

            Type = "Video",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Info.Height),
            Visible = Video.Visible,
            Parent = Container,
        })

        local Box = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = "MainColor",
            BorderColor3 = "OutlineColor",
            BorderSizePixel = 1,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.fromScale(1, 1),
            Parent = Holder,
        })

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 3),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 4),
            Parent = Box,
        })

        local VideoFrameInstance = New("VideoFrame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Video = Video.Video,
            Looped = Video.Looped,
            Volume = Video.Volume,
            Parent = Box,
        })

        VideoFrameInstance.Playing = Video.Playing

        function Video:SetHeight(Height: number)
            assert(Height > 0, "Height must be greater than 0.")

            Video.Height = Height
            Holder.Size = UDim2.new(1, 0, 0, Height)
            QueueResize(Groupbox)
        end

        function Video:SetVideo(NewVideo: string)
            assert(typeof(NewVideo) == "string", "Video must be a string.")

            VideoFrameInstance.Video = NewVideo
            Video.Video = NewVideo
        end

        function Video:SetLooped(Looped: boolean)
            assert(typeof(Looped) == "boolean", "Looped must be a boolean.")

            VideoFrameInstance.Looped = Looped
            Video.Looped = Looped
        end

        function Video:SetVolume(Volume: number)
            assert(typeof(Volume) == "number", "Volume must be a number between 0 and 10.")

            VideoFrameInstance.Volume = Volume
            Video.Volume = Volume
        end

        function Video:SetPlaying(Playing: boolean)
            assert(typeof(Playing) == "boolean", "Playing must be a boolean.")

            VideoFrameInstance.Playing = Playing
            Video.Playing = Playing
        end

        function Video:Play()
            VideoFrameInstance.Playing = true
            Video.Playing = true
        end

        function Video:Pause()
            VideoFrameInstance.Playing = false
            Video.Playing = false
        end

        function Video:SetVisible(Visible: boolean)
            Video.Visible = Visible

            Holder.Visible = Video.Visible
            QueueResize(Groupbox)
        end

        QueueResize(Groupbox)

        Video.Holder = Holder
        Video.VideoFrame = VideoFrameInstance
        table.insert(Groupbox.Elements, Video)

        Options[Idx] = Video

        function Video:Destroy()
            Video.Destroyed = true

            if Video.Connections then
                for _, Connection in Video.Connections do
                    Connection:Disconnect()
                end
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Video)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Video
    end

    function Funcs:AddUIPassthrough(Idx, Info)
        if self.Destroyed then return nil end

        Info = Library:Validate(Info, Templates.UIPassthrough)

        local Groupbox = self
        local Container = Groupbox.Container

        assert(Info.Instance, "Instance must be provided.")
        assert(
            typeof(Info.Instance) == "Instance" and Info.Instance:IsA("GuiBase2d"),
            "Instance must inherit from GuiBase2d."
        )
        assert(typeof(Info.Height) == "number" and Info.Height > 0, "Height must be a number greater than 0.")

        local Passthrough = {
            Connections = {},
            Destroyed = false,

            Instance = Info.Instance,
            Height = Info.Height,
            Visible = Info.Visible,

            Type = "UIPassthrough",
        }

        local Holder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, Info.Height),
            Visible = Passthrough.Visible,
            Parent = Container,
        })

        Passthrough.Instance.Parent = Holder

        QueueResize(Groupbox)

        function Passthrough:SetHeight(Height: number)
            assert(typeof(Height) == "number" and Height > 0, "Height must be a number greater than 0.")

            Passthrough.Height = Height
            Holder.Size = UDim2.new(1, 0, 0, Height)
            QueueResize(Groupbox)
        end

        function Passthrough:SetInstance(Instance: Instance)
            assert(Instance, "Instance must be provided.")
            assert(
                typeof(Instance) == "Instance" and Instance:IsA("GuiBase2d"),
                "Instance must inherit from GuiBase2d."
            )

            if Passthrough.Instance then
                Passthrough.Instance.Parent = nil
            end

            Passthrough.Instance = Instance
            Passthrough.Instance.Parent = Holder
        end

        function Passthrough:SetVisible(Visible: boolean)
            Passthrough.Visible = Visible

            Holder.Visible = Passthrough.Visible
            QueueResize(Groupbox)
        end

        Passthrough.Holder = Holder
        table.insert(Groupbox.Elements, Passthrough)

        Options[Idx] = Passthrough

        function Passthrough:Destroy()
            Passthrough.Destroyed = true

            if Passthrough.Connections then
                for _, Connection in Passthrough.Connections do
                    Connection:Disconnect()
                end
            end

            if Holder then
                Holder:Destroy()
            end

            local ElemIdx = table.find(Groupbox.Elements, Passthrough)
            if ElemIdx then
                table.remove(Groupbox.Elements, ElemIdx)
            end

            QueueResize(Groupbox)
            Options[Idx] = nil
        end

        return Passthrough
    end

    function Funcs:AddDependencyBox()
        if self.Destroyed then return nil end

        local Groupbox = self
        local Container = Groupbox.Container

        local DepboxContainer
        local DepboxList

        do
            DepboxContainer = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Visible = false,
                Parent = Container,
            })

            DepboxList = New("UIListLayout", {
                Padding = UDim.new(0, 8),
                Parent = DepboxContainer,
            })
        end

        local Depbox = {
            Connections = {},
            Destroyed = false,

            Visible = false,
            Dependencies = {},

            Holder = DepboxContainer,
            Container = DepboxContainer,

            Elements = {},
            DependencyBoxes = {}
        }

        function Depbox:Resize()
            DepboxContainer.Size = UDim2.new(1, 0, 0, DepboxList.AbsoluteContentSize.Y / Library.DPIScale)
            QueueResize(Groupbox)
        end

        function Depbox:Update(CancelSearch)
            for _, Dependency in Depbox.Dependencies do
                local Element = Dependency[1]
                local Value = Dependency[2]

                if Element.Disabled then
                    DepboxContainer.Visible = false
                    Depbox.Visible = false
                    return
                end

                if Element.Type == "Toggle" and Element.Value ~= Value then
                    DepboxContainer.Visible = false
                    Depbox.Visible = false
                    return
                elseif Element.Type == "Dropdown" then
                    if typeof(Element.Value) == "table" then
                        if not Element.Value[Value] then
                            DepboxContainer.Visible = false
                            Depbox.Visible = false
                            return
                        end
                    else
                        if Element.Value ~= Value then
                            DepboxContainer.Visible = false
                            Depbox.Visible = false
                            return
                        end
                    end
                end
            end

            Depbox.Visible = true
            DepboxContainer.Visible = true
            if not Library.Searching then
                QueueResize(Depbox)
            elseif not CancelSearch then
                QueueSearchUpdate()
            end
        end

        table.insert(Depbox.Connections, DepboxList:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            if not Depbox.Visible then
                return
            end

            QueueResize(Depbox)
        end))

        function Depbox:SetupDependencies(Dependencies)
            for _, Dependency in Dependencies do
                assert(typeof(Dependency) == "table", "Dependency should be a table.")
                assert(Dependency[1] ~= nil, "Dependency is missing element.")
                assert(Dependency[2] ~= nil, "Dependency is missing expected value.")
            end

            Depbox.Dependencies = Dependencies
            Depbox:Update()
        end

        table.insert(Depbox.Connections, DepboxContainer:GetPropertyChangedSignal("Visible"):Connect(function()
            QueueResize(Depbox)
        end))

        setmetatable(Depbox, BaseGroupbox)

        table.insert(Groupbox.DependencyBoxes, Depbox)
        table.insert(Library.DependencyBoxes, Depbox)

        function Depbox:Destroy()
            Depbox.Destroyed = true

            if Depbox.Connections then
                for _, Connection in Depbox.Connections do
                    Connection:Disconnect()
                end
            end

            for _, Element in Depbox.Elements do
                if Element.Destroy then
                    Element:Destroy()
                end
            end

            for _, SubDepbox in Depbox.DependencyBoxes do
                if SubDepbox.Destroy then
                    SubDepbox:Destroy()
                end
            end

            if DepboxContainer then
                DepboxContainer:Destroy()
            end

            local ElemIdx = table.find(Groupbox.DependencyBoxes, Depbox)
            if ElemIdx then
                table.remove(Groupbox.DependencyBoxes, ElemIdx)
            end

            local LibIdx = table.find(Library.DependencyBoxes, Depbox)
            if LibIdx then
                table.remove(Library.DependencyBoxes, LibIdx)
            end
        end

        return Depbox
    end

    function Funcs:AddDependencyGroupbox()
        if self.Destroyed then return nil end

        local Groupbox = self
        local Tab = Groupbox.Tab
        local BoxHolder = Groupbox.BoxHolder

        local DepGroupboxContainer
        local DepGroupboxList

        do
            DepGroupboxContainer = New("Frame", {
                BackgroundColor3 = "BackgroundColor",
                Size = UDim2.fromScale(1, 0),
                Visible = false,
                Parent = BoxHolder,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius),
                    Parent = DepGroupboxContainer,
                })
            )
            Library:AddOutline(DepGroupboxContainer)

            DepGroupboxList = New("UIListLayout", {
                Padding = UDim.new(0, 8),
                Parent = DepGroupboxContainer,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 7),
                PaddingLeft = UDim.new(0, 7),
                PaddingRight = UDim.new(0, 7),
                PaddingTop = UDim.new(0, 7),
                Parent = DepGroupboxContainer,
            })
        end

        local DepGroupbox = {
            Connections = {},
            Destroyed = false,

            Visible = false,
            Dependencies = {},

            BoxHolder = BoxHolder,
            Holder = DepGroupboxContainer,
            Container = DepGroupboxContainer,

            Tab = Tab,
            Elements = {},
            DependencyBoxes = {},
        }

        function DepGroupbox:Resize()
            DepGroupboxContainer.Size = UDim2.new(1, 0, 0, (DepGroupboxList.AbsoluteContentSize.Y / Library.DPIScale) + 18)
            if Groupbox.RefreshBoxHolderLayout then
                Groupbox.RefreshBoxHolderLayout()
            end
        end

        function DepGroupbox:Update(CancelSearch)
            for _, Dependency in DepGroupbox.Dependencies do
                local Element = Dependency[1]
                local Value = Dependency[2]

                if Element.Disabled then
                    DepGroupboxContainer.Visible = false
                    DepGroupbox.Visible = false
                    return
                end

                if Element.Type == "Toggle" and Element.Value ~= Value then
                    DepGroupboxContainer.Visible = false
                    DepGroupbox.Visible = false
                    return
                elseif Element.Type == "Dropdown" then
                    if typeof(Element.Value) == "table" then
                        if not Element.Value[Value] then
                            DepGroupboxContainer.Visible = false
                            DepGroupbox.Visible = false
                            return
                        end
                    else
                        if Element.Value ~= Value then
                            DepGroupboxContainer.Visible = false
                            DepGroupbox.Visible = false
                            return
                        end
                    end
                end
            end

            DepGroupbox.Visible = true
            if not Library.Searching then
                DepGroupboxContainer.Visible = true
                DepGroupbox:Resize()
            elseif not CancelSearch then
                QueueSearchUpdate()
            end
        end

        function DepGroupbox:SetupDependencies(Dependencies)
            for _, Dependency in Dependencies do
                assert(typeof(Dependency) == "table", "Dependency should be a table.")
                assert(Dependency[1] ~= nil, "Dependency is missing element.")
                assert(Dependency[2] ~= nil, "Dependency is missing expected value.")
            end

            DepGroupbox.Dependencies = Dependencies
            DepGroupbox:Update()
        end

        setmetatable(DepGroupbox, BaseGroupbox)

        table.insert(Tab.DependencyGroupboxes, DepGroupbox)
        table.insert(Library.DependencyBoxes, DepGroupbox :: any)

        function DepGroupbox:Destroy()
            DepGroupbox.Destroyed = true

            if DepGroupbox.Connections then
                for _, Connection in DepGroupbox.Connections do
                    Connection:Disconnect()
                end
            end

            for _, Element in DepGroupbox.Elements do
                if Element.Destroy then
                    Element:Destroy()
                end
            end

            for _, SubDepbox in DepGroupbox.DependencyBoxes do
                if SubDepbox.Destroy then
                    SubDepbox:Destroy()
                end
            end

            if DepGroupboxContainer then
                DepGroupboxContainer:Destroy()
            end

            local ElemIdx = table.find(Tab.DependencyGroupboxes, DepGroupbox)
            if ElemIdx then
                table.remove(Tab.DependencyGroupboxes, ElemIdx)
            end

            local LibIdx = table.find(Library.DependencyBoxes, DepGroupbox)
            if LibIdx then
                table.remove(Library.DependencyBoxes, LibIdx)
            end
        end

        return DepGroupbox
    end

    BaseGroupbox.__index = Funcs
    BaseGroupbox.__namecall = function(_, Key, ...)
        return Funcs[Key](...)
    end
end

function Library:SetFont(FontFace)
    if typeof(FontFace) == "EnumItem" then
        FontFace = Font.fromEnum(FontFace :: any)
    end

    Library.Scheme.Font = FontFace
    Library:UpdateColorsUsingRegistry()

    for _, Label in Labels do
        if Label.DoesWrap then
            Label:Display()
            Label.Parent:Resize()
        end
    end

    if Library.Window and Library.Window.RefreshTitleSize then
        Library.Window:RefreshTitleSize()
    end
end

function Library:SetBackgroundImage(Image: string | number)
    assert(typeof(Image) == "string" or typeof(Image) == "number", "Expected string/number got " .. typeof(Image))

    Library.Scheme.BackgroundImage = Image
    if Library.Window then
        Library.Window:SetBackgroundImage(Image)
    end

    Library:UpdateColorsUsingRegistry()
end

local function GetNotifySide(): (boolean, boolean)
    local Side = tostring(Library.NotifySide):lower()
    return Side:find("left") ~= nil, Side:find("bottom") ~= nil
end

function Library:UpdateNotificationPositions(Snap: boolean?)
    local IsLeft, IsBottom = GetNotifySide()
    local XScale, YScale, YSign = IsLeft and 0 or 1, IsBottom and 1 or 0, IsBottom and -1 or 1
    local RunningY = 0

    for _, FakeBackground in NotifyOrder do
        local Data = Library.Notifications[FakeBackground]
        if not (Data and FakeBackground.Parent) then continue end

        local Target = UDim2.new(XScale, 0, YScale, RunningY * YSign)
        if Snap or not Data.PositionInitialized then
            FakeBackground.Position = Target
            Data.PositionInitialized = true

        elseif FakeBackground.Position ~= Target then
            TweenService:Create(FakeBackground, Library.NotifyTweenInfo, {
                Position = Target,
            }):Play()
        end

        RunningY = RunningY + FakeBackground.AbsoluteSize.Y / Library.DPIScale + 8
    end
end

function Library:SetNotifySide(Side: "Left" | "Right" | "TopLeft" | "TopRight" | "BottomLeft" | "BottomRight" | string)
    Library.NotifySide = Side

    local IsLeft, IsBottom = GetNotifySide()
    local Anchor = Vector2.new(IsLeft and 0 or 1, IsBottom and 1 or 0)
    NotificationArea.AnchorPoint = Anchor
    NotificationArea.Position = UDim2.new(Anchor.X, IsLeft and 6 or -6, Anchor.Y, IsBottom and -6 or 6)

    for FakeBackground in Library.Notifications do
        if not (FakeBackground and FakeBackground.Parent) then continue end
        FakeBackground.AnchorPoint = Anchor
    end

    if Library.UpdateNotificationPositions then
        Library:UpdateNotificationPositions(true)
    end
end

function Library:Notify(...)
    local Data = {}
    local Info = select(1, ...)

    if typeof(Info) == "table" then
        Data.Title = tostring(Info.Title)
        Data.TitleColor = Info.TitleColor

        Data.Description = tostring(Info.Description)
        Data.DescriptionColor = Info.DescriptionColor

        Data.Time = Info.Time or 5
        Data.SoundId = Info.SoundId
        Data.Steps = Info.Steps
        Data.Persist = Info.Persist

        Data.Callback = typeof(Info.Callback) == "function" and Info.Callback or nil
        Data.Closable = Info.Closable == true

        Data.Icon = Info.Icon
        Data.BigIcon = Info.BigIcon
        Data.IconColor = Info.IconColor

        Data.Volume = tonumber(Info.Volume) or 3
    else
        Data.Description = tostring(Info)
        Data.Time = select(2, ...) or 5
        Data.SoundId = select(3, ...)
        Data.Volume = select(4, ...) or 3
    end
    Data.Destroyed = false

    local DeletedInstance = false
    local DeleteConnection = nil
    if typeof(Data.Time) == "Instance" then
        DeleteConnection = Data.Time.Destroying:Connect(function()
            DeletedInstance = true

            DeleteConnection:Disconnect()
            DeleteConnection = nil
        end)
    end

    local IsLeft, IsBottom = GetNotifySide()
    local FakeBackground = New("Frame", {
        AnchorPoint = Vector2.new(IsLeft and 0 or 1, IsBottom and 1 or 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(0, 0),
        Visible = false,
        Parent = NotificationArea,
    })

    local Holder = New("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = "MainColor",
        Position = IsLeft and UDim2.new(-1, -8, 0, 0) or UDim2.new(1, 8, 0, 0),
        Size = UDim2.new(1, 0, 0, 0),
        ZIndex = 5,
        Parent = FakeBackground,
    })
    table.insert(
        Library.Corners,
        New("UICorner", {
            CornerRadius = UDim.new(0, Library.CornerRadius),
            Parent = Holder,
        })
    )
    Library:AddOutline(Holder)

    local ContentHolder = New("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        Parent = Holder,
    })
    New("UIListLayout", {
        Padding = UDim.new(0, 4),
        Parent = ContentHolder,
    })
    New("UIPadding", {
        PaddingBottom = UDim.new(0, 8),
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8),
        Parent = ContentHolder,
    })

    local CloseButton
    if Data.Closable then
        CloseButton = Library:CreateIcon(CloseIcon, {
            AnchorPoint = Vector2.new(1, 0),
            ImageColor3 = "FontColor",
            ImageTransparency = 0.5,
            Position = UDim2.new(1, -8, 0, 8),
            Size = UDim2.fromOffset(14, 14),
            ZIndex = 6,
            Parent = Holder,
        }, true)

        CloseButton.MouseEnter:Connect(function()
            TweenIcon(CloseButton, { ImageTransparency = 0 })
        end)
        CloseButton.MouseLeave:Connect(function()
            TweenIcon(CloseButton, { ImageTransparency = 0.5 })
        end)
        CloseButton.MouseButton1Click:Connect(function()
            Data:Destroy("user")
        end)
    end

    local ContentContainer = New("Frame", {
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.XY,
        Size = UDim2.fromOffset(0, 0),
        Parent = ContentHolder,
    })

    if Data.BigIcon then
        New("UIListLayout", {
            Padding = UDim.new(0, 8),
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent = ContentContainer,
        })
    end

    local BigIconLabel
    if Data.BigIcon then
        local ParsedIcon = Library:GetCustomIcon(Data.BigIcon)
        if ParsedIcon then
            BigIconLabel = Library:CreateIcon(ParsedIcon, {
                Size = UDim2.fromOffset(24, 24),
                ImageColor3 = Data.IconColor or "AccentColor",
                Parent = ContentContainer,
            })
        end
    end

    local TextContainer = New("Frame", {
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.XY,
        Size = UDim2.fromOffset(0, 0),
        Parent = ContentContainer,
    })
    New("UIListLayout", {
        Padding = UDim.new(0, 4),
        Parent = TextContainer,
    })

    local TitleContainer
    if Data.Title then
        TitleContainer = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromOffset(0, 0),
            Parent = TextContainer,
        })
    end

    local IconLabel
    if Data.Icon and TitleContainer then
        local ParsedIcon = Library:GetCustomIcon(Data.Icon)
        if ParsedIcon then
            IconLabel = Library:CreateIcon(ParsedIcon, {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 0, 0.5, 1),
                Size = UDim2.fromOffset(15, 15),
                ImageColor3 = Data.IconColor or "FontColor",
                Parent = TitleContainer,
            })
        end
    end

    local Title
    local Desc
    local TitleX = 0
    local DescX = 0

    local TimerFill

    if Data.Title then
        Title = New("TextLabel", {
            AutomaticSize = Enum.AutomaticSize.None,
            BackgroundTransparency = 1,
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, (IconLabel and 21 or 0), 0.5, 0),
            Size = UDim2.fromScale(0, 0),
            Text = Data.Title,
            TextColor3 = Data.TitleColor or "FontColor",
            TextSize = 15,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextWrapped = true,
            Parent = TitleContainer,
        })
    end

    if Data.Description then
        Desc = New("TextLabel", {
            AutomaticSize = Enum.AutomaticSize.None,
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(0, 0),
            Text = Data.Description,
            TextColor3 = Data.DescriptionColor or "FontColor",
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
            Parent = TextContainer,
        })
    end

    function Data:Resize()
        local ExtraWidth = BigIconLabel and 32 or 0
        local IconWidth = IconLabel and 21 or 0
        local CloseWidth = Data.Closable and 20 or 0
        local MaxTextWidth = math.max(
            40,
            (NotificationArea.AbsoluteSize.X / Library.DPIScale) - 24 - ExtraWidth - CloseWidth
        )

        if Title then
            local X, Y = Library:GetTextBounds(Title.Text, Title.FontFace, Title.TextSize, MaxTextWidth - IconWidth)
            Title.Size = UDim2.fromOffset(X, Y)
            TitleX = X + IconWidth
            TitleContainer.Size = UDim2.fromOffset(TitleX, math.max(Y, IconLabel and 16 or 0))
        end

        if Desc then
            local X, Y = Library:GetTextBounds(Desc.Text, Desc.FontFace, Desc.TextSize, MaxTextWidth)
            Desc.Size = UDim2.fromOffset(X, Y)
            DescX = X
        end

        FakeBackground.Size = UDim2.fromOffset(math.max(TitleX, DescX) + 24 + ExtraWidth + CloseWidth, 0)

        if Library.Notifications[FakeBackground] then
            task.defer(function()
                if Data.Destroyed or not FakeBackground.Parent then
                    return
                end

                if FakeBackground.AbsoluteSize.Y <= 0 then
                    task.defer(function()
                        if Data.Destroyed or not FakeBackground.Parent then
                            return
                        end

                        Library:UpdateNotificationPositions(true)
                    end)
                    return
                end

                Library:UpdateNotificationPositions(true)
            end)
        end
    end

    function Data:ChangeTitle(Text)
        if Title then
            Data.Title = tostring(Text)
            Title.Text = Data.Title
            Data:Resize()
        end
    end

    function Data:ChangeDescription(Text)
        if Desc then
            Data.Description = tostring(Text)
            Desc.Text = Data.Description
            Data:Resize()
        end
    end

    function Data:ChangeStep(NewStep)
        if TimerFill and Data.Steps then
            NewStep = math.clamp(NewStep or 0, 0, Data.Steps)
            TimerFill.Size = UDim2.fromScale(NewStep / Data.Steps, 1)
        end
    end

    function Data:Destroy(Reason)
        if Data.Destroyed then
            return
        end

        Reason = Reason or "script"
        Data.Destroyed = true

        if Data.Callback then
            pcall(Data.Callback, Reason)
        end

        if typeof(Data.Time) == "Instance" then
            pcall(Data.Time.Destroy, Data.Time)
        end

        if DeleteConnection then
            DeleteConnection:Disconnect()
        end

        if FakeBackground then
            local Idx = table.find(NotifyOrder, FakeBackground)
            if Idx then
                table.remove(NotifyOrder, Idx)
            end
        end

        Library:UpdateNotificationPositions()

        TweenService
            :Create(Holder, Library.NotifyTweenInfo, {
                Position = GetNotifySide() and UDim2.new(-1, -8, 0, -2) or UDim2.new(1, 8, 0, -2),
            })
            :Play()

        task.delay(Library.NotifyTweenInfo.Time, function()
            Library.Notifications[FakeBackground] = nil
            FakeBackground:Destroy()
        end)
    end

    local TimerHolder = New("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 7),
        Visible = (Data.Persist ~= true and typeof(Data.Time) ~= "Instance") or typeof(Data.Steps) == "number",
        Parent = ContentHolder,
    })
    local TimerBar = New("Frame", {
        BackgroundColor3 = "BackgroundColor",
        BorderColor3 = "OutlineColor",
        BorderSizePixel = 1,
        Position = UDim2.fromOffset(0, 3),
        Size = UDim2.new(1, 0, 0, 2),
        Parent = TimerHolder,
    })
    TimerFill = New("Frame", {
        BackgroundColor3 = "AccentColor",
        Size = UDim2.fromScale(1, 1),
        Parent = TimerBar,
    })

    if typeof(Data.Time) == "Instance" then
        TimerFill.Size = UDim2.fromScale(0, 1)
    end
    if Data.SoundId then
        local SoundId = Data.SoundId
        if typeof(SoundId) == "number" then
            SoundId = string.format("rbxassetid://%d", SoundId)
        end

        New("Sound", {
            SoundId = SoundId,
            Volume = tonumber(Data.Volume) or 3,
            PlayOnRemove = true,
            Parent = SoundService,
        }):Destroy()
    end

    Data.Holder = Holder

    table.insert(NotifyOrder, FakeBackground)
    Library.Notifications[FakeBackground] = Data

    Data:Resize()

    FakeBackground.Visible = true
    TweenService:Create(Holder, Library.NotifyTweenInfo, {
        Position = UDim2.fromOffset(0, 0),
    }):Play()

    task.defer(function()
        if not Data.Destroyed then
            Library:UpdateNotificationPositions(true)
        end
    end)

    task.delay(Library.NotifyTweenInfo.Time, function()
        if Data.Persist then
            return
        elseif typeof(Data.Time) == "Instance" then
            repeat
                task.wait()
            until DeletedInstance or Data.Destroyed
        else
            TweenService
                :Create(TimerFill, TweenInfo.new(Data.Time, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut), {
                    Size = UDim2.fromScale(0, 1),
                })
                :Play()
            task.wait(Data.Time)
        end

        Data:Destroy("timer")
    end)

    return Data
end

function Library:CreateWindow(WindowInfo)
    WindowInfo = Library:Validate(WindowInfo, Templates.Window)
    local ViewportSize: Vector2 = workspace.CurrentCamera.ViewportSize
    if RunService:IsStudio() and ViewportSize.X <= 5 and ViewportSize.Y <= 5 then
        repeat
            ViewportSize = workspace.CurrentCamera.ViewportSize
            task.wait()
        until ViewportSize.X > 5 and ViewportSize.Y > 5
    end

    local MaxX = ViewportSize.X - 64
    local MaxY = ViewportSize.Y - 64

    Library.OriginalMinSize =
        Vector2.new(math.min(Library.OriginalMinSize.X, MaxX), math.min(Library.OriginalMinSize.Y, MaxY))
    Library.MinSize = Vector2.new(math.min(WindowInfo.MinContainerWidth, MaxX), Library.OriginalMinSize.Y)

    WindowInfo.Size = UDim2.fromOffset(
        math.clamp(WindowInfo.Size.X.Offset, Library.MinSize.X, MaxX),
        math.clamp(WindowInfo.Size.Y.Offset, Library.MinSize.Y, MaxY)
    )
    if typeof(WindowInfo.Font) == "EnumItem" then
        WindowInfo.Font = Font.fromEnum(WindowInfo.Font :: any)
    end
    WindowInfo.CornerRadius = math.min(WindowInfo.CornerRadius, 20)

    local TabButtonsStyle = WindowInfo.TabButtonsStyle

    --// Old Naming \\--
    if WindowInfo.Compact ~= nil then
        WindowInfo.SidebarCompacted = WindowInfo.Compact
    end
    if WindowInfo.SidebarMinWidth ~= nil then
        WindowInfo.MinSidebarWidth = WindowInfo.SidebarMinWidth
    end
    WindowInfo.MinSidebarWidth = math.max(64 + TabButtonsStyle.Padding * 2, WindowInfo.MinSidebarWidth)
    WindowInfo.SidebarCompactWidth = math.max(40 + TabButtonsStyle.Padding * 2, WindowInfo.SidebarCompactWidth)
    WindowInfo.SidebarCollapseThreshold = math.clamp(WindowInfo.SidebarCollapseThreshold, 0.1, 0.9)
    WindowInfo.CompactWidthActivation = math.max(40 + TabButtonsStyle.Padding * 2, WindowInfo.CompactWidthActivation)
    WindowInfo.SnapDistance = math.max(0, WindowInfo.SnapDistance)
    WindowInfo.SnapMargin = math.max(0, WindowInfo.SnapMargin)

    Library.CornerRadius = WindowInfo.CornerRadius
    Library:SetNotifySide(WindowInfo.NotifySide)
    Library.ShowCustomCursor = WindowInfo.ShowCustomCursor
    Library.Scheme.Font = WindowInfo.Font
    Library.ToggleKeybind = WindowInfo.ToggleKeybind
    Library.GlobalSearch = WindowInfo.GlobalSearch

    Library.Animations = WindowInfo.Animations
    Library.TabTransitionInfo = TweenInfo.new(
        math.max(0, WindowInfo.TabTransitionTime or 0.22),
        Enum.EasingStyle.Quad,
        Enum.EasingDirection.Out
    )
    Library.TabSwipeOffset = math.max(1, WindowInfo.TabSwipeOffset or 26)
    Library.TabSwipeFrom = WindowInfo.TabSwipeFrom or "right"

    local IsDefaultSearchbarSize = WindowInfo.SearchbarSize == UDim2.fromScale(1, 1)
    local MainFrame
    local DividerLine
    local TitleHolder
    local WindowTitle
    local WindowIcon
    local RightWrapper
    local SearchBox
    local CurrentTabInfo
    local CurrentTabLabel
    local CurrentTabDescription
    local ResizeButton
    local Tabs
    local Container
    local BackgroundImage
    local HasBackgroundImage = false
    local BottomBackground
    local BottomBackgroundCorner
    local FooterLabel
    local TopBar
    local WindowSnapConfig = {
        Enabled = WindowInfo.Snapping,
        Distance = WindowInfo.SnapDistance,
        Margin = WindowInfo.SnapMargin,
        AvoidCoreGui = WindowInfo.SnapAvoidCoreGui,
    }

    local InitialLeftWidth = math.ceil(WindowInfo.Size.X.Offset * 0.3)
    local IsCompact = WindowInfo.SidebarCompacted
    local LastExpandedWidth = InitialLeftWidth
    local RefreshWindowTitleSize

    do
        local KeybindFrame, KeybindContainer, _, KeybindDivider, KeybindLabelPadding = Library:AddDraggableMenu("Keybinds")
        KeybindFrame.AnchorPoint = Vector2.new(0, 0.5)
        KeybindFrame.Position = UDim2.new(0, 6, 0.5, 0)
        KeybindFrame.Visible = false
        KeybindLabelPadding.PaddingRight = UDim.new(0, 34)

        local HeaderButtons = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -8, 0, 17),
            Size = UDim2.fromOffset(0, 22),
            ZIndex = 2,
            Parent = KeybindFrame,
        })
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Right,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 4),
            Parent = HeaderButtons,
        })

        local SettingsButton = Library:CreateIcon(SettingsIcon, {
            ImageColor3 = "FontColor",
            LayoutOrder = 1,
            Size = UDim2.fromOffset(18, 18),
            Visible = false,
            ZIndex = 2,
            Parent = HeaderButtons,
        }, true)

        local CollapseButton = Library:CreateIcon(ArrowIcon, {
            ImageColor3 = "FontColor",
            LayoutOrder = 2,
            Rotation = 180,
            Size = UDim2.fromOffset(18, 18),
            ZIndex = 2,
            Parent = HeaderButtons,
        }, true)

        local SettingsFrame, SettingsContainer, _, _, SettingsLabelPadding = Library:AddDraggableMenu("Visible Keybinds")
        SettingsFrame.Visible = false
        SettingsLabelPadding.PaddingRight = UDim.new(0, 34)

        local CloseSettingsButton = Library:CreateIcon(CloseIcon, {
            AnchorPoint = Vector2.new(1, 0.5),
            ImageColor3 = "FontColor",
            Position = UDim2.new(1, -8, 0, 17),
            Size = UDim2.fromOffset(18, 18),
            ZIndex = 2,
            Parent = SettingsFrame,
        }, true)

        local KeybindMenu = {
            VisibilityControl = false,
            Collapsed = false,
            SettingsOpen = false,
            Frame = KeybindFrame,
            Container = KeybindContainer,
            SettingsFrame = SettingsFrame,
            SettingsContainer = SettingsContainer,
        }

        function KeybindMenu:RefreshSettings()
            for _, Child in SettingsContainer:GetChildren() do
                if Child:IsA("GuiObject") and not Child:IsA("UIListLayout") and not Child:IsA("UIPadding") then
                    Child:Destroy()
                end
            end

            for Idx, Option in Options do
                if Option.Type ~= "KeyPicker" or Option.NoUI == true then
                    continue
                end

                local Holder = New("TextButton", {
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 16),
                    Text = "",
                    Parent = SettingsContainer,
                })

                local Visible = Option.MenuVisible ~= false
                New("TextLabel", {
                    AutomaticSize = Enum.AutomaticSize.X,
                    BackgroundTransparency = 1,
                    Position = UDim2.fromOffset(22, 0),
                    Size = UDim2.fromScale(0, 1),
                    Text = ("[%s] %s (%s)"):format(
                        Option.DisplayValue or Option.Value or "None",
                        Option.Text or tostring(Idx),
                        Option.Mode or "Toggle"
                    ),
                    TextSize = 14,
                    TextTransparency = Visible and 0 or 0.5,
                    Parent = Holder,
                })

                local Checkbox = New("Frame", {
                    AnchorPoint = Vector2.new(0, 0.5),
                    BackgroundColor3 = "MainColor",
                    Position = UDim2.fromScale(0, 0.5),
                    Size = UDim2.fromOffset(14, 14),
                    Parent = Holder,
                })
                table.insert(
                    Library.Corners,
                    New("UICorner", {
                        CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                        Parent = Checkbox,
                    })
                )
                New("UIStroke", {
                    Color = "OutlineColor",
                    Parent = Checkbox,
                })

                Library:CreateIcon(CheckIcon, {
                    ImageColor3 = "FontColor",
                    ImageTransparency = Visible and 0 or 1,
                    Position = UDim2.fromOffset(2, 2),
                    Size = UDim2.new(1, -4, 1, -4),
                    Parent = Checkbox,
                })

                Holder.MouseButton1Click:Connect(function()
                    local Picker = Options[Idx]
                    if not (Picker and Picker.Type == "KeyPicker" and Picker.SetMenuVisibility) then
                        return
                    end

                    Picker:SetMenuVisibility(Picker.MenuVisible == false)
                end)
            end
        end

        function KeybindMenu:SetCollapsed(Collapsed: boolean)
            Collapsed = Collapsed == true
            KeybindMenu.Collapsed = Collapsed

            KeybindContainer.Visible = not Collapsed
            KeybindDivider.Visible = not Collapsed

            if Collapsed then
                local Width = math.max(160, KeybindFrame.AbsoluteSize.X / Library.DPIScale)
                KeybindFrame.AutomaticSize = Enum.AutomaticSize.None
                KeybindFrame.Size = UDim2.fromOffset(Width, 34)
                CollapseButton.Rotation = 0
            else
                KeybindFrame.AutomaticSize = Enum.AutomaticSize.XY
                KeybindFrame.Size = UDim2.fromOffset(0, 0)
                CollapseButton.Rotation = 180
            end
        end

        function KeybindMenu:ToggleCollapsed()
            KeybindMenu:SetCollapsed(not KeybindMenu.Collapsed)
        end

        function KeybindMenu:SetSettingsOpen(Open: boolean)
            Open = Open == true
            if Open and not KeybindMenu.VisibilityControl then
                return
            end

            KeybindMenu.SettingsOpen = Open
            SettingsFrame.Visible = Open

            if Open then
                KeybindMenu:RefreshSettings()

                local Bounds = Floats.AbsoluteSize
                local Pos = KeybindFrame.AbsolutePosition - Floats.AbsolutePosition
                local Size = KeybindFrame.AbsoluteSize
                local SettingsSize = SettingsFrame.AbsoluteSize

                local X = Pos.X + Size.X + 8
                if X + SettingsSize.X > Bounds.X then
                    X = Pos.X - SettingsSize.X - 8
                end

                SettingsFrame.Position = UDim2.fromOffset(
                    math.clamp(X, 0, math.max(0, Bounds.X - SettingsSize.X)),
                    math.clamp(Pos.Y, 0, math.max(0, Bounds.Y - SettingsSize.Y))
                )
            end
        end

        function KeybindMenu:ToggleSettings()
            KeybindMenu:SetSettingsOpen(not KeybindMenu.SettingsOpen)
        end

        function KeybindMenu:SetVisibilityControl(Enabled: boolean)
            Enabled = Enabled == true
            KeybindMenu.VisibilityControl = Enabled
            SettingsButton.Visible = Enabled
            KeybindLabelPadding.PaddingRight = UDim.new(0, Enabled and 56 or 34)

            if not Enabled then
                KeybindMenu:SetSettingsOpen(false)
            end
        end

        function KeybindMenu:Destroy()
            local DraggableIndex = table.find(Library.DraggableElements, SettingsFrame)
            if DraggableIndex then
                table.remove(Library.DraggableElements, DraggableIndex)
            end

            SettingsFrame:Destroy()
            KeybindMenu.SettingsFrame = nil
            KeybindMenu.SettingsContainer = nil
            KeybindMenu.SettingsOpen = false
            Library.KeybindMenu = nil
        end

        SettingsButton.MouseButton1Click:Connect(function()
            KeybindMenu:ToggleSettings()
        end)
        CollapseButton.MouseButton1Click:Connect(function()
            KeybindMenu:ToggleCollapsed()
        end)
        CloseSettingsButton.MouseButton1Click:Connect(function()
            KeybindMenu:SetSettingsOpen(false)
        end)

        Library.KeybindFrame = KeybindFrame
        Library.KeybindContainer = KeybindContainer
        Library.KeybindMenu = KeybindMenu

        MainFrame = New("TextButton", {
            BackgroundColor3 = function()
                return Library:GetBetterColor(Library.Scheme.BackgroundColor, -1)
            end,
            Name = "Main",
            Text = "",
            Position = WindowInfo.Position,
            Size = WindowInfo.Size,
            Visible = false,
            Parent = ScreenGui,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                Parent = MainFrame,
            })
        )
        table.insert(
            Library.Scales,
            New("UIScale", {
                Parent = MainFrame,
            })
        )
        Library:AddOutline(MainFrame)
        Library:MakeLine(MainFrame, {
            Position = UDim2.fromOffset(0, 48),
            Size = UDim2.new(1, 0, 0, 1),
        })

        DividerLine = New("Frame", {
            BackgroundColor3 = "OutlineColor",
            Position = UDim2.fromOffset(InitialLeftWidth, 0),
            Size = UDim2.new(0, 1, 1, -21),
            Parent = MainFrame,
            ZIndex = 2
        })

        local BackgroundIcon = Library:GetCustomIcon(WindowInfo.BackgroundImage)
        HasBackgroundImage = BackgroundIcon ~= nil
        BackgroundImage = New("ImageLabel", {
            Active = false,
            Position = UDim2.fromScale(0, 0),
            Size = UDim2.fromScale(1, 1),
            ScaleType = Enum.ScaleType.Stretch,
            ZIndex = Overlay.ZIndex + 1,
            BackgroundTransparency = 1,
            ImageTransparency = 0.75,
            Visible = false,
            Parent = ScreenGui,
        })
        FillInstance(ImageContent(BackgroundIcon), BackgroundImage)

        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                Parent = BackgroundImage,
            })
        )

        Library:GiveSignal(RunService.RenderStepped:Connect(function()
            if not (BackgroundImage and MainFrame) then
                return
            end

            local ShouldShow = HasBackgroundImage and MainFrame.Visible
            BackgroundImage.Visible = ShouldShow

            if not ShouldShow then
                return
            end

            BackgroundImage.Position = UDim2.fromOffset(
                MainFrame.AbsolutePosition.X,
                MainFrame.AbsolutePosition.Y
            )
            BackgroundImage.Size = UDim2.fromOffset(
                MainFrame.AbsoluteSize.X,
                MainFrame.AbsoluteSize.Y
            )
        end))

        if WindowInfo.Center then
            MainFrame.Position = UDim2.new(0.5, -MainFrame.Size.X.Offset / 2, 0.5, -MainFrame.Size.Y.Offset / 2)
        end

        --// Top Bar \\-
        TopBar = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 48),
            Parent = MainFrame,
        })
        Library:MakeDraggable(MainFrame, TopBar, false, true, WindowSnapConfig)

        --// Title \\--
        TitleHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0, InitialLeftWidth, 1, 0),
            Parent = TopBar,
        })
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            Parent = TitleHolder,
        })

        if WindowInfo.Icon then
            WindowIcon = Library:CreateIcon(Library:GetCustomIcon(WindowInfo.Icon), {
                Size = WindowInfo.IconSize,
                Parent = TitleHolder,
            })
        else
            WindowIcon = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = WindowInfo.IconSize,
                Text = WindowInfo.Title:sub(1, 1),
                TextScaled = true,
                Visible = false,
                Parent = TitleHolder,
            })
        end

        WindowTitle = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromOffset(0, 0),
            Text = WindowInfo.Title,
            TextSize = 20,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            Parent = TitleHolder,
        })

        RefreshWindowTitleSize = function()
            local IconWidth = 0
            if WindowIcon and WindowIcon.Visible then
                IconWidth = WindowIcon.Size.X.Offset + 6
            end

            local MaxWidth = math.max(0, (TitleHolder.AbsoluteSize.X / Library.DPIScale) - IconWidth - 12)
            local NaturalWidth = Library:GetTextBounds(WindowTitle.Text, Library.Scheme.Font, WindowTitle.TextSize)
            WindowTitle.Size = UDim2.new(0, math.min(NaturalWidth, MaxWidth), 1, 0)
        end
        RefreshWindowTitleSize()

        --// Top Right Bar \\--
        RightWrapper = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -49, 0.5, 0),
            Size = UDim2.new(1, -InitialLeftWidth - 57 - 1, 1, -16),
            Parent = TopBar,
        })

        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8),
            Parent = RightWrapper,
        })

        CurrentTabInfo = New("Frame", {
            Size = UDim2.fromScale(WindowInfo.DisableSearch and 1 or 0.5, 1),
            Visible = false,
            BackgroundTransparency = 1,
            Parent = RightWrapper,
        })

        New("UIFlexItem", {
            FlexMode = Enum.UIFlexMode.Grow,
            Parent = CurrentTabInfo,
        })

        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Vertical,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent = CurrentTabInfo,
        })

        New("UIPadding", {
            PaddingBottom = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 8),
            Parent = CurrentTabInfo,
        })

        CurrentTabLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = "",
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = CurrentTabInfo,
        })

        CurrentTabDescription = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = "",
            TextWrapped = true,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTransparency = 0.5,
            Parent = CurrentTabInfo,
        })

        SearchBox = New("TextBox", {
            BackgroundColor3 = "MainColor",
            PlaceholderText = "Search",
            Size = WindowInfo.SearchbarSize,
            TextScaled = true,
            Visible = not (WindowInfo.DisableSearch or false),
            Parent = RightWrapper,
        })
        New("UIFlexItem", {
            FlexMode = Enum.UIFlexMode.Shrink,
            Parent = SearchBox,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                Parent = SearchBox,
            })
        )
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 8),
            Parent = SearchBox,
        })
        local SearchBoxStroke = New("UIStroke", {
            Color = "OutlineColor",
            Parent = SearchBox,
        })

        Library:GiveSignal(SearchBox.Focused:Connect(function()
            Library.Registry[SearchBoxStroke].Color = "AccentColor"
            TweenService:Create(SearchBoxStroke, Library.TweenInfo, {
                Color = Library.Scheme.AccentColor,
            }):Play()
        end))

        Library:GiveSignal(SearchBox.FocusLost:Connect(function()
            Library.Registry[SearchBoxStroke].Color = "OutlineColor"
            TweenService:Create(SearchBoxStroke, Library.TweenInfo, {
                Color = Library.Scheme.OutlineColor,
            }):Play()
        end))

        local SearchIcon = Library:GetIcon("search")
        if SearchIcon then
            Library:CreateIcon(SearchIcon, {
                ImageColor3 = "FontColor",
                ImageTransparency = 0.5,
                Size = UDim2.fromScale(1, 1),
                SizeConstraint = Enum.SizeConstraint.RelativeYY,
                Parent = SearchBox,
            })
        end

        if MoveIcon then
            Library:CreateIcon(MoveIcon, {
                AnchorPoint = Vector2.new(1, 0.5),
                ImageColor3 = "OutlineColor",
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.fromOffset(28, 28),
                SizeConstraint = Enum.SizeConstraint.RelativeYY,
                Parent = TopBar,
            })
        end

        --// Bottom Bar \\--
        local BottomClip = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundTransparency = 1,
            ClipsDescendants = true,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, 20),
            ZIndex = 3,
            Parent = MainFrame,
        })

        BottomBackground = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundColor3 = function()
                return Library:GetBetterColor(Library.Scheme.BackgroundColor, 4)
            end,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, math.max(20, WindowInfo.CornerRadius * 2)),
            ZIndex = 3,
            Parent = BottomClip,
        })
        Library:MakeLine(MainFrame, {
            AnchorPoint = Vector2.new(0, 1),
            Position = UDim2.new(0, 0, 1, -20),
            Size = UDim2.new(1, 0, 0, 1),
            ZIndex = 3,
        })

        local BottomBar = New("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            BackgroundTransparency = 1,
            Position = UDim2.fromScale(0, 1),
            Size = UDim2.new(1, 0, 0, 20),
            ZIndex = 4,
            Parent = MainFrame,
        })
        BottomBackgroundCorner = New("UICorner", {
            TopLeftRadius = UDim.new(0, 0),
            TopRightRadius = UDim.new(0, 0),
            BottomLeftRadius = UDim.new(0, WindowInfo.CornerRadius),
            BottomRightRadius = UDim.new(0, WindowInfo.CornerRadius),
            Parent = BottomBackground,
        })

        --// Footer \\-
        FooterLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Text = WindowInfo.Footer,
            TextSize = 14,
            TextTransparency = 0.5,
            Parent = BottomBar,
        })

        --// Resize Button \\--
        if WindowInfo.Resizable then
            ResizeButton = New("TextButton", {
                AnchorPoint = Vector2.new(1, 0),
                BackgroundTransparency = 1,
                Position = UDim2.new(1, -WindowInfo.CornerRadius / 4, 0, 0),
                Size = UDim2.fromScale(1, 1),
                SizeConstraint = Enum.SizeConstraint.RelativeYY,
                Text = "",
                Parent = BottomBar,
            })

            Library:MakeResizable(MainFrame, ResizeButton, function()
                for _, Tab in Library.Tabs do
                    Tab:Resize(true)
                end
            end)
        end

        Library:CreateIcon(ResizeIcon, {
            ImageColor3 = "FontColor",
            ImageTransparency = 0.5,
            Position = UDim2.fromOffset(2, 2),
            Size = UDim2.new(1, -4, 1, -4),
            Parent = ResizeButton,
        })

        --// Tabs \\--
        Tabs = New("ScrollingFrame", {
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = "BackgroundColor",
            CanvasSize = UDim2.fromScale(0, 0),
            Position = UDim2.fromOffset(0, 49),
            ScrollBarImageTransparency = 1,
            ScrollBarThickness = 0,
            Size = UDim2.new(0, InitialLeftWidth, 1, -70),
            Parent = MainFrame,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, TabButtonsStyle.Gap),
            Parent = Tabs,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, TabButtonsStyle.Padding),
            PaddingLeft = UDim.new(0, TabButtonsStyle.Padding),
            PaddingRight = UDim.new(0, TabButtonsStyle.Padding),
            PaddingTop = UDim.new(0, TabButtonsStyle.Padding),
            Parent = Tabs,
        })

        --// Container \\--
        Container = New("Frame", {
            AnchorPoint = Vector2.new(1, 0),
            BackgroundColor3 = function()
                return Library:GetBetterColor(Library.Scheme.BackgroundColor, 1)
            end,
            ClipsDescendants = true,
            Name = "Container",
            Position = UDim2.new(1, 0, 0, 49),
            Size = UDim2.new(1, -InitialLeftWidth - 1, 1, -70),
            Parent = MainFrame,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 0),
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, 6),
            PaddingTop = UDim.new(0, 0),
            Parent = Container,
        })

        Library.WindowContainer = Container
    end

    --// Window Table \\--
    local Window = {}
    local Fading = false

    local function SetUICorner(UICorner, Corner, HalfValue)
        local Current = UICorner[Corner]
        if Current.Offset == 0 and Current.Scale == 0 then
            return
        end

        UICorner[Corner] = HalfValue
    end

    function Window:ChangeTitle(title)
        assert(typeof(title) == "string", "Expected string for title got: " .. typeof(title))

        WindowTitle.Text = title
        WindowInfo.Title = title
        RefreshWindowTitleSize()
    end

    function Window:RefreshTitleSize()
        RefreshWindowTitleSize()
    end

    function Window:SetBackgroundImage(Image: string)
        local ValidIcon = false

        if typeof(Image) == "string" then
            local BackgroundIcon = Library:GetCustomIcon(Image)

            if BackgroundIcon then
                ValidIcon = true

                FillInstance(ImageContent(BackgroundIcon), BackgroundImage)
            elseif Image:match("http://") or Image:match("https://") then
                local RawFileName = Image:match("(.+)%..+$")
                local _, Domain = Image:match("^(https?://)([^/]+)");

                if RawFileName and Domain then
                    local Extention = string.sub(Image, #RawFileName + 1, #Image)
                    local FileNamePos = RawFileName:gsub("\\", "/"):find("/[^/]*$")
                    local FileName = FileNamePos and Image:sub(FileNamePos + 1) or nil

                    if FileName then
                        ValidIcon = true

                        local AssetName = Domain .. FileName
                        if #AssetName > 255 then
                            local NewLength = 255 - #Domain - #Extention
                            if NewLength < 0 then
                                AssetName = Domain .. Extention
                            else
                                AssetName = Domain .. string.sub(FileName:sub(1, #FileName - #Extention), 1, NewLength) .. Extention
                            end
                        end

                        if CustomImageManagerAssets[FileName] == nil then
                            CustomImageManager.AddAsset(FileName, 0, Image)
                        else
                            CustomImageManager.DownloadAsset(FileName, true)
                        end

                        FillInstance(ImageContent({ Url = CustomImageManager.GetAsset(FileName) }), BackgroundImage)
                    end
                end
            end
        end

        if not ValidIcon then
            FillInstance(ImageContent(nil), BackgroundImage)
        end

        HasBackgroundImage = ValidIcon
        WindowInfo.BackgroundImage = Image
    end

    function Window:SetFooter(Footer: string)
        assert(typeof(Footer) == "string", "Expected string for footer got: " .. typeof(Footer))

        FooterLabel.Text = Footer
        WindowInfo.Footer = Footer
    end

    function Window:SetAlwaysOnTop(Enabled: boolean)
        WindowInfo.AlwaysOnTop = Enabled == true
        SetAlwaysOnTop(Library.ScreenGui, WindowInfo.AlwaysOnTop)
    end

    function Window:SetSnapping(Enabled: boolean, Distance: number?, Margin: number?, AvoidCoreGui: boolean?)
        WindowInfo.Snapping = Enabled == true
        WindowSnapConfig.Enabled = WindowInfo.Snapping

        if Distance then
            WindowInfo.SnapDistance = math.max(0, Distance)
            WindowSnapConfig.Distance = WindowInfo.SnapDistance
        end

        if Margin then
            WindowInfo.SnapMargin = math.max(0, Margin)
            WindowSnapConfig.Margin = WindowInfo.SnapMargin
        end

        if AvoidCoreGui ~= nil then
            WindowInfo.SnapAvoidCoreGui = AvoidCoreGui == true
            WindowSnapConfig.AvoidCoreGui = WindowInfo.SnapAvoidCoreGui
        end
    end

    function Window:SetCornerRadius(Radius: number)
        assert(typeof(Radius) == "number", "Expected number for Radius got: " .. typeof(Radius))
        Radius = math.min(Radius, 20)

        local RadiusHalf = UDim.new(0, Radius / 2)
        local RadiusUDim = UDim.new(0, Radius)
        local HalfCurrent = Library.CornerRadius / 2

        for _, UICorner in Library.Corners do
            if math.abs(UICorner.CornerRadius.Offset - HalfCurrent) < 0.001 then
                UICorner.CornerRadius = RadiusHalf
            else
                UICorner.CornerRadius = RadiusUDim
            end
        end

        for _, UICorner in Library.SpecificCorners do
            SetUICorner(UICorner, "TopRightRadius", RadiusHalf)
            SetUICorner(UICorner, "TopLeftRadius", RadiusHalf)
            SetUICorner(UICorner, "BottomRightRadius", RadiusHalf)
            SetUICorner(UICorner, "BottomLeftRadius", RadiusHalf)
        end

        Library.CornerRadius = Radius
        WindowInfo.CornerRadius = Radius

        if ResizeButton then
            ResizeButton.Position = UDim2.new(1, -Radius / 4, 0, 0)
        end
        if BottomBackgroundCorner then
            BottomBackground.Size = UDim2.new(1, 0, 0, math.max(20, Radius * 2))
            BottomBackgroundCorner.BottomLeftRadius = RadiusUDim
            BottomBackgroundCorner.BottomRightRadius = RadiusUDim
        end

        for _, Menu in Library.ContextMenus do
            if Menu.Destroyed then
                continue
            end

            if typeof(Menu.ActiveCallback) ~= "function" then
                continue
            end

            if not Menu.Active then
                local HolderActive = false
                for _, Other in Library.ContextMenus do
                    if Other == Menu then
                        continue
                    end

                    if Other.Active and Other.Holder == Menu.Holder then
                        HolderActive = true
                        break
                    end
                end

                if HolderActive then
                    continue
                end

                Menu.ActiveCallback(false)
                continue
            end

            Menu.ActiveCallback(true)
        end

        for _, Option in Options do
            if Option.Type == "Dropdown" and Option.RefreshPool then
                Option:RefreshPool()
            end
        end

        for _, Tab in Library.Tabs do
            if Tab.IsKeyTab then
                continue
            end

            for _, Tabbox in Tab.Tabboxes do
                Tabbox:UpdateCorners()
            end
        end
    end

    function Window:SetAnimations(Animations: { [string]: boolean }?, TabTransitionTime: number?, TabSwipeOffset: number?, TabSwipeFrom: ("left" | "right" | "top" | "bottom" | string)?)
        if typeof(Animations) == "table" then
            WindowInfo.Animations = Animations
            Library.Animations = Animations
        end

        if typeof(TabTransitionTime) == "number" then
            local TweenInfo = TweenInfo.new(
                math.max(0, TabTransitionTime or 0.22),
                Enum.EasingStyle.Quad,
                Enum.EasingDirection.Out
            )

            WindowInfo.TabTransitionInfo = TweenInfo
            Library.TabTransitionInfo = TweenInfo
        end

        if typeof(TabSwipeOffset) == "number" then
            TabSwipeOffset = math.max(1, TabSwipeOffset)

            WindowInfo.TabSwipeOffset = TabSwipeOffset
            Library.TabSwipeOffset = TabSwipeOffset
        end

        if typeof(TabSwipeFrom) == "string" then
            TabSwipeFrom = string.lower(TabSwipeFrom)

            WindowInfo.TabSwipeFrom = TabSwipeFrom
            Library.TabSwipeFrom = TabSwipeFrom
        end
    end

    local function ApplyCompact()
        IsCompact = Window:GetSidebarWidth() == WindowInfo.SidebarCompactWidth
        if WindowInfo.DisableCompactingSnap then
            IsCompact = Window:GetSidebarWidth() <= WindowInfo.CompactWidthActivation
        end

        WindowTitle.Visible = not IsCompact
        if not WindowInfo.Icon then
            WindowIcon.Visible = IsCompact
        end

        for _, Button in Library.TabButtons do
            if not Button.Icon then
                continue
            end

            Button.Label.Visible = not IsCompact
            Button.Padding.PaddingBottom = UDim.new(0, IsCompact and 6 or 11)
            Button.Padding.PaddingLeft = UDim.new(0, IsCompact and 6 or 12)
            Button.Padding.PaddingRight = UDim.new(0, IsCompact and 6 or 12)
            Button.Padding.PaddingTop = UDim.new(0, IsCompact and 6 or 11)
            Button.Icon.SizeConstraint = IsCompact and Enum.SizeConstraint.RelativeXY or Enum.SizeConstraint.RelativeYY
        end
    end

    function Window:IsSidebarCompacted()
        return IsCompact
    end

    function Window:SetCompact(State)
        Window:SetSidebarWidth(State and WindowInfo.SidebarCompactWidth or LastExpandedWidth)
    end

    function Window:GetSidebarWidth()
        return Tabs.Size.X.Offset
    end

    function Window:SetSidebarWidth(Width)
        Width = math.clamp(Width, 48, MainFrame.Size.X.Offset - WindowInfo.MinContainerWidth - 1)

        DividerLine.Position = UDim2.fromOffset(Width, 0)

        TitleHolder.Size = UDim2.new(0, Width, 1, 0)
        RightWrapper.Size = UDim2.new(1, -Width - 57 - 1, 1, -16)
        Tabs.Size = UDim2.new(0, Width, 1, -70)
        Container.Size = UDim2.new(1, -Width - 1, 1, -70)

        if WindowInfo.EnableCompacting then
            ApplyCompact()
        end

        RefreshWindowTitleSize()
        if not IsCompact then
            LastExpandedWidth = Width
        end
    end

    function Window:ShowTabInfo(Name, Description)
        CurrentTabLabel.Text = Name
        CurrentTabDescription.Text = Description or ""
        CurrentTabDescription.Visible = typeof(Description) == "string" and Description ~= ""

        if IsDefaultSearchbarSize then
            SearchBox.Size = UDim2.fromScale(0.5, 1)
        end
        CurrentTabInfo.Visible = true
    end

    function Window:HideTabInfo()
        CurrentTabInfo.Visible = false
        if IsDefaultSearchbarSize then
            SearchBox.Size = UDim2.fromScale(1, 1)
        end
    end

    local function CreateTab(ParentTab, ...)
        local Name = nil
        local Icon = nil
        local Description = nil
        local Tooltip = nil
        local Order = nil
        local HasSubTabs = false

        if select("#", ...) == 1 and typeof(...) == "table" then
            local Info = select(1, ...)
            Name = Info.Name or "Tab"
            Icon = Info.Icon
            Description = Info.Description
            Tooltip = Info.Tooltip
            Order = Info.Order
            HasSubTabs = Info.SubTabs == true and ParentTab == nil
        else
            Name = select(1, ...)
            Icon = select(2, ...)
            Description = select(3, ...)
            Order = select(4, ...)
        end

        if not tonumber(Order) then
            Order = if ParentTab then ParentTab.SubTabCount + 1 else #Tabs:GetChildren()
        end

        local TabKey = if ParentTab then ParentTab.Name .. "/" .. Name else Name

        local TabButton: TextButton
        local TabIndicator
        local TabStroke
        local TabLabel
        local TabIcon

        local TabContainer
        local TabLeft
        local TabRight

        local SubTabBar
        local SubTabHolder

        Icon = Library:GetCustomIcon(Icon)
        if ParentTab then
            TabButton = New("TextButton", {
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = "MainColor",
                LayoutOrder = Order,
                Size = UDim2.fromScale(0, 1),
                Text = "",
                Parent = ParentTab.SubTabBar,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = TabButton,
                })
            )

            TabStroke = New("UIStroke", {
                Color = "OutlineColor",
                Parent = TabButton,
            })
            Library:AddToRegistry(TabStroke, {
                Color = function()
                    return if ParentTab.ActiveSubTab and ParentTab.ActiveSubTab.Button == TabButton then Library.Scheme.AccentColor else Library.Scheme.OutlineColor
                end,
            })

            New("UIPadding", {
                PaddingLeft = UDim.new(0, 8),
                PaddingRight = UDim.new(0, 8),
                Parent = TabButton,
            })
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                Padding = UDim.new(0, 6),
                SortOrder = Enum.SortOrder.LayoutOrder,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Parent = TabButton,
            })

            if Icon then
                TabIcon = Library:CreateIcon(Icon, {
                    ImageColor3 = Icon.Custom and "WhiteColor" or "AccentColor",
                    ImageTransparency = 0.5,
                    LayoutOrder = 1,
                    Size = UDim2.fromOffset(16, 16),
                    Parent = TabButton,
                })
            end

            TabLabel = New("TextLabel", {
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                LayoutOrder = 2,
                Size = UDim2.fromOffset(0, 16),
                Text = Name,
                TextSize = 14,
                TextTransparency = 0.5,
                Parent = TabButton,
            })
        else
            TabButton = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                Text = "",
                LayoutOrder = Order,
                Parent = Tabs,
            })
            New("UICorner", {
                CornerRadius = UDim.new(0, TabButtonsStyle.CornerRadius),
                Parent = TabButton,
            })

            if TabButtonsStyle.Indicator then
                TabIndicator = New("Frame", {
                    AnchorPoint = Vector2.new(1, 0.5),
                    BackgroundColor3 = "AccentColor",
                    BackgroundTransparency = 1,
                    Position = UDim2.new(0, -2, 0.5, 0),
                    Size = UDim2.fromOffset(TabButtonsStyle.IndicatorWidth, TabButtonsStyle.IndicatorHeight),
                    Parent = TabButton,
                })

                New("UICorner", {
                    CornerRadius = UDim.new(1, 0),
                    Parent = TabIndicator,
                })
            end

            local ButtonHolder = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Parent = TabButton,
            })
            local ButtonPadding = New("UIPadding", {
                PaddingBottom = UDim.new(0, IsCompact and 6 or 11),
                PaddingLeft = UDim.new(0, IsCompact and 6 or 12),
                PaddingRight = UDim.new(0, IsCompact and 6 or 12),
                PaddingTop = UDim.new(0, IsCompact and 6 or 11),
                Parent = ButtonHolder,
            })
            TabLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.fromOffset(30, 0),
                Size = UDim2.new(1, -30, 1, 0),
                Text = Name,
                TextSize = 16,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Left,
                Visible = not IsCompact,
                Parent = ButtonHolder,
            })

            if Icon then
                TabIcon = Library:CreateIcon(Icon, {
                    ImageColor3 = Icon.Custom and "WhiteColor" or "AccentColor",
                    ImageTransparency = 0.5,
                    Size = UDim2.fromScale(1, 1),
                    SizeConstraint = IsCompact and Enum.SizeConstraint.RelativeXY or Enum.SizeConstraint.RelativeYY,
                    Parent = ButtonHolder,
                })
            end

            table.insert(Library.TabButtons, {
                Label = TabLabel,
                Padding = ButtonPadding,
                Icon = TabIcon,
            })
        end

        --// Tab Container \\--
        TabContainer = New("Frame", {
            BackgroundTransparency = 1,
            Position = UDim2.fromScale(0, 0),
            Size = UDim2.fromScale(1, 1),
            Visible = false,
            Parent = if ParentTab then ParentTab.SubTabHolder else Container,
        })

        if HasSubTabs then
            SubTabBar = New("ScrollingFrame", {
                AutomaticCanvasSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                CanvasSize = UDim2.fromScale(0, 0),
                Position = UDim2.fromOffset(2, 5),
                ScrollBarThickness = 0,
                ScrollingDirection = Enum.ScrollingDirection.X,
                Size = UDim2.new(1, -4, 0, 30),
                Parent = TabContainer,
            })
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                Padding = UDim.new(0, 8),
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = SubTabBar,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 3),
                PaddingLeft = UDim.new(0, 1),
                PaddingRight = UDim.new(0, 1),
                PaddingTop = UDim.new(0, 3),
                Parent = SubTabBar,
            })

            Library:MakeLine(TabContainer, {
                Position = UDim2.fromOffset(-6, 40),
                Size = UDim2.new(1, 12, 0, 1),
            })

            SubTabHolder = New("Frame", {
                BackgroundTransparency = 1,
                ClipsDescendants = true,
                Position = UDim2.fromOffset(0, 41),
                Size = UDim2.new(1, 0, 1, -41),
                Parent = TabContainer,
            })
        else
            TabLeft = New("ScrollingFrame", {
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                CanvasSize = UDim2.fromScale(0, 0),
                ScrollBarImageTransparency = 1,
                ScrollBarThickness = 0,
                Size = UDim2.new(0.5, -3, 1, 0),
                Parent = TabContainer,
            })
            New("UIListLayout", {
                Padding = UDim.new(0, 2),
                Parent = TabLeft,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 2),
                PaddingLeft = UDim.new(0, 2),
                PaddingRight = UDim.new(0, 2),
                PaddingTop = UDim.new(0, 2),
                Parent = TabLeft,
            })
            do
                New("Frame", {
                    BackgroundTransparency = 1,
                    LayoutOrder = -1,
                    Parent = TabLeft,
                })
                New("Frame", {
                    BackgroundTransparency = 1,
                    LayoutOrder = 1,
                    Parent = TabLeft,
                })
            end

            TabRight = New("ScrollingFrame", {
                AnchorPoint = Vector2.new(1, 0),
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                CanvasSize = UDim2.fromScale(0, 0),
                Position = UDim2.fromScale(1, 0),
                ScrollBarImageTransparency = 1,
                ScrollBarThickness = 0,
                Size = UDim2.new(0.5, -3, 1, 0),
                Parent = TabContainer,
            })
            New("UIListLayout", {
                Padding = UDim.new(0, 2),
                Parent = TabRight,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 2),
                PaddingLeft = UDim.new(0, 2),
                PaddingRight = UDim.new(0, 2),
                PaddingTop = UDim.new(0, 2),
                Parent = TabRight,
            })
            do
                New("Frame", {
                    BackgroundTransparency = 1,
                    LayoutOrder = -1,
                    Parent = TabRight,
                })
                New("Frame", {
                    BackgroundTransparency = 1,
                    LayoutOrder = 1,
                    Parent = TabRight,
                })
            end
        end

        --// Tab Table \\--
        local Tab = {
            Name = Name,
            Description = Description,

            Tooltip = Tooltip,
            TooltipTable = nil,

            Connections = {},
            Destroyed = false,

            Window = Window,
            ParentTab = ParentTab,
            IsSubTab = ParentTab ~= nil,

            Button = TabButton,
            Container = TabContainer,
            Sides = {
                TabLeft,
                TabRight,
            },
            WarningBox = {
                IsNormal = false,
                LockSize = false,
                Visible = false,
                Title = "WARNING",
                Text = "",
            },

            Groupboxes = {},
            Tabboxes = {},
            DependencyGroupboxes = {},

            --// Sub Tabs \\--
            HasSubTabs = HasSubTabs,
            SubTabBar = SubTabBar,
            SubTabHolder = SubTabHolder,

            SubTabs = {},
            SubTabCount = 0,
            ActiveSubTab = nil,
            PreviousSubTab = nil,
        }

        --// Warning Box \\--
        local WarningBoxHolder = New("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(0, 7),
            Size = UDim2.fromScale(1, 0),
            Visible = false,
            Parent = TabContainer,
        })

        local WarningBox
        local WarningBoxOutline
        local WarningBoxShadowOutline
        local WarningBoxScrollingFrame
        local WarningTitle
        local WarningStroke
        local WarningText
        do
            WarningBox = New("Frame", {
                BackgroundColor3 = Color3.fromRGB(127, 0, 0),
                Position = UDim2.fromOffset(2, 0),
                Size = UDim2.new(1, -5, 0, 0),
                Parent = WarningBoxHolder,
            })
            Library:AddToRegistry(WarningBox, {
                BackgroundColor3 = function()
                    return Tab.WarningBox.IsNormal == true and Library.Scheme.BackgroundColor or Color3.fromRGB(127, 0, 0)
                end
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                    Parent = WarningBox,
                })
            )
            WarningBoxOutline, WarningBoxShadowOutline = Library:AddOutline(WarningBox)
            Library:AddToRegistry(WarningBoxOutline, {
                Color = function()
                    return Tab.WarningBox.IsNormal == true and Library.Scheme.OutlineColor or Color3.fromRGB(255, 50, 50)
                end
            })
            Library:AddToRegistry(WarningBoxShadowOutline, {
                Color = function()
                    return Tab.WarningBox.IsNormal == true and Library.Scheme.DarkColor or Color3.fromRGB(85, 0, 0)
                end
            })

            WarningBoxScrollingFrame = New("ScrollingFrame", {
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Size = UDim2.fromScale(1, 1),
                CanvasSize = UDim2.new(0, 0, 0, 0),
                ScrollBarThickness = 3,
                ScrollingDirection = Enum.ScrollingDirection.Y,
                Parent = WarningBox,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 4),
                PaddingLeft = UDim.new(0, 6),
                PaddingRight = UDim.new(0, 6),
                PaddingTop = UDim.new(0, 4),
                Parent = WarningBoxScrollingFrame,
            })

            WarningTitle = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -4, 0, 14),
                Text = "",
                TextColor3 = Color3.fromRGB(255, 50, 50),
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = WarningBoxScrollingFrame,
            })
            Library:AddToRegistry(WarningTitle, {
                TextColor3 = function()
                    return Tab.WarningBox.IsNormal == true and Library.Scheme.FontColor or Color3.fromRGB(255, 50, 50)
                end
            })

            WarningStroke = New("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
                Color = Color3.fromRGB(169, 0, 0),
                LineJoinMode = Enum.LineJoinMode.Miter,
                Parent = WarningTitle,
            })
            Library:AddToRegistry(WarningStroke, {
                Color = function()
                    return Tab.WarningBox.IsNormal == true and Library.Scheme.OutlineColor or Color3.fromRGB(169, 0, 0)
                end
            })

            WarningText = New("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.fromOffset(0, 16),
                Size = UDim2.new(1, -4, 0, 0),
                Text = "",
                TextSize = 14,
                TextWrapped = true,
                Parent = WarningBoxScrollingFrame,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Top,
            })

            New("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
                Color = GetTextStrokeColor,
                LineJoinMode = Enum.LineJoinMode.Miter,
                Parent = WarningText,
            })
        end

        --// Tab Handlers \\--
        function Tab:UpdateWarningBox(Info)
            if HasSubTabs then
                error(string.format("Tab '%s' uses SubTabs, update the warning box of a subtab instead", Name))
            end

            if typeof(Info.IsNormal) == "boolean" then
                Tab.WarningBox.IsNormal = Info.IsNormal
            end
            if typeof(Info.LockSize) == "boolean" then
                Tab.WarningBox.LockSize = Info.LockSize
            end
            if typeof(Info.Visible) == "boolean" then
                Tab.WarningBox.Visible = Info.Visible
            end
            if typeof(Info.Title) == "string" then
                Tab.WarningBox.Title = Info.Title
            end
            if typeof(Info.Text) == "string" then
                Tab.WarningBox.Text = Info.Text
            end

            WarningBoxHolder.Visible = Tab.WarningBox.Visible
            WarningTitle.Text = Tab.WarningBox.Title
            WarningText.Text = Tab.WarningBox.Text
            Tab:Resize(true)

            WarningBox.BackgroundColor3 = Library.Registry[WarningBox].BackgroundColor3()
            WarningBoxShadowOutline.Color = Library.Registry[WarningBoxShadowOutline].Color()
            WarningBoxOutline.Color = Library.Registry[WarningBoxOutline].Color()
            WarningTitle.TextColor3 = Library.Registry[WarningTitle].TextColor3()
            WarningStroke.Color = Library.Registry[WarningStroke].Color()
        end

        function Tab:RefreshSides()
            if HasSubTabs then
                if Tab.ActiveSubTab then
                    Tab.ActiveSubTab:RefreshSides()
                end

                return
            end

            local Offset = WarningBoxHolder.Visible and WarningBox.Size.Y.Offset + 8 or 0
            local Width = TabContainer.AbsoluteSize.X / Library.DPIScale
            local LeftWidth = math.floor(Width / 2 - 3)

            TabLeft.Position = UDim2.fromOffset(0, Offset)
            TabLeft.Size = UDim2.new(0, LeftWidth, 1, -Offset)

            TabRight.Position = UDim2.new(1, 0, 0, Offset)
            TabRight.Size = UDim2.new(0, Width - LeftWidth - 6, 1, -Offset)
        end
        table.insert(Tab.Connections, TabContainer:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() Tab:RefreshSides() end))

        function Tab:Resize(ResizeWarningBox: boolean?)
            if ResizeWarningBox then
                local MaximumSize = math.floor((TabContainer.AbsoluteSize.Y / Library.DPIScale) / 3.25)
                local _, YText = Library:GetTextBounds(
                    WarningText.Text,
                    Library.Scheme.Font,
                    WarningText.TextSize,
                    WarningText.AbsoluteSize.X / Library.DPIScale
                )

                local YBox = 24 + YText
                if Tab.WarningBox.LockSize == true and YBox >= MaximumSize then
                    WarningBoxScrollingFrame.CanvasSize = UDim2.fromOffset(0, YBox)
                    YBox = MaximumSize
                else
                    WarningBoxScrollingFrame.CanvasSize = UDim2.fromOffset(0, 0)
                end

                WarningText.Size = UDim2.new(1, -4, 0, YText)
                WarningBox.Size = UDim2.new(1, -5, 0, YBox + 4)
            end

            Tab:RefreshSides()
        end

        local function AddTabbox(self, Info)
            Info = Library:Validate(Info, Templates.Tabbox)
            local ParentObj = self
            local IsNested = ParentObj.Type == "Groupbox" or ParentObj.Type == "SubTab"

            if typeof(Info.Side) == "string" then
                local lowerSide = string.lower(Info.Side)
                if not SideIndex[lowerSide] then
                    error(string.format("Invalid side: %s", Info.Side))
                end

                Info.Side = SideIndex[lowerSide]
            end

            local BoxHolder = New("Frame", {
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 0),
                Parent = if IsNested then ParentObj.Container else (Info.Side == 1 and TabLeft or TabRight),
            })
            New("UIListLayout", {
                Padding = UDim.new(0, 6),
                Parent = BoxHolder,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 4),
                PaddingTop = UDim.new(0, 4),
                Parent = BoxHolder,
            })

            local TabboxHolder
            local TabboxButtons

            do
                TabboxHolder = New("Frame", {
                    BackgroundColor3 = "BackgroundColor",
                    Size = UDim2.fromScale(1, 0),
                    Parent = BoxHolder,
                })
                table.insert(
                    Library.Corners,
                    New("UICorner", {
                        CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                        Parent = TabboxHolder,
                    })
                )
                Library:AddOutline(TabboxHolder)

                TabboxButtons = New("Frame", {
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, 0, 0, 34),
                    Parent = TabboxHolder,
                })
                New("UIListLayout", {
                    FillDirection = Enum.FillDirection.Horizontal,
                    HorizontalFlex = Enum.UIFlexAlignment.Fill,
                    Parent = TabboxButtons,
                })
            end

            local TotalTabs = 0
            local FirstTab
            local LastTab

            local Tabbox: any = {
                Type = "Tabbox",

                Connections = {},
                Destroyed = false,

                Visible = true,
                ActiveTab = nil,
                MaxHeight = Info.MaxHeight,

                BoxHolder = BoxHolder,
                Holder = TabboxHolder,
                Tabs = {},

                ParentBox = if IsNested then ParentObj else nil,
            }

            function Tabbox:UpdateCorners()
                for _, Tab in Tabbox.Tabs do
                    Tab:UpdateCorners()
                end
            end

            function Tabbox:Resize()
                if Tabbox.ActiveTab then
                    Tabbox.ActiveTab:Resize()
                end
            end

            function Tabbox:SetMaxHeight(MaxHeight: number?)
                if MaxHeight ~= nil then
                    assert(typeof(MaxHeight) == "number", "MaxHeight must be a number or nil")
                    assert(MaxHeight > 0, "MaxHeight must be higher than 0")
                end

                Tabbox.MaxHeight = MaxHeight
                Tabbox:Resize()
            end

            function Tabbox:AddTab(Name, IconName, MaxHeight)
                TotalTabs = TotalTabs + 1
                local TabIndex = TotalTabs

                LastTab = TabIndex
                if not FirstTab then
                    FirstTab = TabIndex
                end

                local IsNameEmpty = Name == nil or Trim(tostring(Name)) == ""
                local TabStoringIndex = IsNameEmpty and tostring(TabIndex) or Name

                local Button = New("TextButton", {
                    BackgroundColor3 = "MainColor",
                    BackgroundTransparency = 0,
                    Size = UDim2.fromOffset(0, 34),
                    Text = "",
                    Parent = TabboxButtons,
                })

                local ButtonCorner = New("UICorner", {
                    TopLeftRadius = UDim.new(0, WindowInfo.CornerRadius),
                    TopRightRadius = UDim.new(0, WindowInfo.CornerRadius),
                    BottomRightRadius = UDim.new(0, 0),
                    BottomLeftRadius = UDim.new(0, 0),
                    Parent = Button,
                }); table.insert(Library.SpecificCorners, ButtonCorner)

                local ButtonContent = New("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5),
                    AutomaticSize = Enum.AutomaticSize.X,
                    BackgroundTransparency = 1,
                    Position = UDim2.fromScale(0.5, 0.5),
                    Size = UDim2.fromOffset(0, 16),
                    Parent = Button,
                })
                New("UIListLayout", {
                    FillDirection = Enum.FillDirection.Horizontal,
                    HorizontalAlignment = Enum.HorizontalAlignment.Center,
                    VerticalAlignment = Enum.VerticalAlignment.Center,
                    Padding = UDim.new(0, 8),
                    Parent = ButtonContent,
                })

                local ButtonIcon
                local BoxIcon = Library:GetCustomIcon(IconName)
                if BoxIcon then
                    ButtonIcon = Library:CreateIcon(BoxIcon, {
                        ImageColor3 = BoxIcon.Custom and "WhiteColor" or "AccentColor",
                        ImageTransparency = 0.5,
                        Size = IsNameEmpty and UDim2.fromOffset(16, 16) or UDim2.fromOffset(18, 18),
                        Parent = ButtonContent,
                    })
                end

                local ButtonLabel
                if not IsNameEmpty then
                    ButtonLabel = New("TextLabel", {
                        AutomaticSize = Enum.AutomaticSize.X,
                        BackgroundTransparency = 1,
                        Size = UDim2.fromOffset(0, 16),
                        Text = Name,
                        TextSize = 15,
                        TextTransparency = 0.5,
                        Parent = ButtonContent,
                    })
                end

                local Line = Library:MakeLine(Button, {
                    AnchorPoint = Vector2.new(0, 1),
                    Position = UDim2.new(0, 0, 1, 1),
                    Size = UDim2.new(1, 0, 0, 1),
                })

                local Container = New("ScrollingFrame", {
                    AutomaticCanvasSize = Enum.AutomaticSize.None,
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    CanvasSize = UDim2.fromOffset(0, 0),
                    Position = UDim2.fromOffset(0, 35),
                    ScrollBarImageTransparency = 1,
                    ScrollBarThickness = 0,
                    ScrollingEnabled = false,
                    Size = UDim2.new(1, 0, 1, -35),
                    Visible = false,
                    Parent = TabboxHolder,
                })
                local List = New("UIListLayout", {
                    Padding = UDim.new(0, 8),
                    Parent = Container,
                })
                New("UIPadding", {
                    PaddingBottom = UDim.new(0, 7),
                    PaddingLeft = UDim.new(0, 7),
                    PaddingRight = UDim.new(0, 7),
                    PaddingTop = UDim.new(0, 7),
                    Parent = Container,
                })

                local Tab = {
                    Type = "SubTab",
                    Name = Name,
                    MaxHeight = MaxHeight,

                    Connections = {},
                    Destroyed = false,

                    ButtonHolder = Button,
                    Container = Container,
                    ButtonCorner = ButtonCorner,

                    Tab = Tab,
                    Tabbox = Tabbox,

                    Elements = {},
                    DependencyBoxes = {},
                }

                function Tab:Show()
                    if Tabbox.ActiveTab then
                        Tabbox.ActiveTab:Hide()
                    end

                    Button.BackgroundTransparency = 1

                    if ButtonLabel then
                        ButtonLabel.TextTransparency = 0
                    end
                    if ButtonIcon then
                        SetIconProperties(ButtonIcon, { ImageTransparency = 0 })
                    end

                    Line.Visible = false

                    Container.Visible = true

                    Tabbox.ActiveTab = Tab
                    Tab:Resize()
                    Tabbox:RefreshPopOutPlaceholder()
                end

                function Tab:Hide()
                    Button.BackgroundTransparency = 0

                    if ButtonLabel then
                        ButtonLabel.TextTransparency = 0.5
                    end
                    if ButtonIcon then
                        SetIconProperties(ButtonIcon, { ImageTransparency = 0.5 })
                    end
                    Line.Visible = true
                    Container.Visible = false

                    Tabbox.ActiveTab = nil
                end

                function Tab:Resize()
                    if Tabbox.ActiveTab ~= Tab then
                        return
                    end

                    local ContentSize = (List.AbsoluteContentSize.Y / Library.DPIScale) + 14
                    local FrameSize = ContentSize
                    local TabMaxHeight = Tab.MaxHeight or Tabbox.MaxHeight
                    if Tabbox.PoppedOut then
                        FrameSize = math.min(ContentSize, GetPopOutBodyMaxHeight(Tabbox, 35))
                    elseif typeof(TabMaxHeight) == "number" then
                        FrameSize = math.min(ContentSize, math.max(TabMaxHeight - 35, 0))
                    end

                    local NeedsScroll = ContentSize > FrameSize + 1
                    Container.CanvasSize = UDim2.fromOffset(0, if NeedsScroll then ContentSize else 0)
                    Container.ScrollingEnabled = NeedsScroll
                    TabboxHolder.Size = UDim2.new(1, 0, 0, FrameSize + 35)

                    if IsNested then
                        ParentObj:Resize()
                    end
                end

                function Tab:SetMaxHeight(NewMaxHeight: number?)
                    if NewMaxHeight ~= nil then
                        assert(typeof(NewMaxHeight) == "number", "MaxHeight must be a number or nil")
                        assert(NewMaxHeight > 0, "MaxHeight must be higher than 0")
                    end

                    Tab.MaxHeight = NewMaxHeight
                    Tab:Resize()
                end

                function Tab:UpdateCorners()
                    local Radius = WindowInfo.CornerRadius

                    ButtonCorner.TopLeftRadius = UDim.new(0, TabIndex == FirstTab and Radius or 0)
                    ButtonCorner.TopRightRadius = UDim.new(0, TabIndex == LastTab and Radius or 0)
                end

                function Tab:Destroy()
                    Tab.Destroyed = true

                    if Tab.Connections then
                        for _, Connection in Tab.Connections do
                            Connection:Disconnect()
                        end
                    end

                    for _, Element in Tab.Elements do
                        if Element.Destroy then
                            Element:Destroy()
                        end
                    end

                    for _, SubDepbox in Tab.DependencyBoxes do
                        if SubDepbox.Destroy then
                            SubDepbox:Destroy()
                        end
                    end

                    if Container then
                        Container:Destroy()
                    end

                    if Button then
                        Button:Destroy()
                    end
                end

                --// Execution \\--
                if not Tabbox.ActiveTab then
                    Tab:Show()
                end

                Button.MouseButton1Click:Connect(Tab.Show)

                Tab.AddTabbox = AddTabbox
                setmetatable(Tab, BaseGroupbox)

                Tabbox.Tabs[TabStoringIndex] = Tab
                Tabbox:UpdateCorners()

                return Tab, TabStoringIndex
            end

            Library:MakeBoxPopOut(Tabbox, {
                Enabled = Info.PopOut ~= false,
                MaxPopOutHeight = Info.MaxPopOutHeight,
                PopOutWidth = Info.PopOutWidth,

                Header = TabboxButtons,
                Children = function()
                    return { TabboxHolder }
                end,

                After = function()
                    if Tabbox.ActiveTab then
                        Tabbox.ActiveTab:Resize()
                    end
                    if IsNested then
                        ParentObj:Resize()
                    end
                end,
            })

            function Tabbox:Destroy()
                if Tabbox.PoppedOut then
                    Tabbox:SetPoppedOut(false)
                end

                Tabbox.Destroyed = true

                if Tabbox.Connections then
                    for _, Connection in Tabbox.Connections do
                        Connection:Disconnect()
                    end
                end

                for _, Tab in Tabbox.Tabs do
                    if Tab.Destroy then
                        Tab:Destroy()
                    end
                end

                if TabboxHolder then
                    TabboxHolder:Destroy()
                end

                if BoxHolder then
                    BoxHolder:Destroy()
                end
            end

            if Info.Name then
                Tab.Tabboxes[Info.Name] = Tabbox
            else
                table.insert(Tab.Tabboxes, Tabbox)
            end

            return Tabbox
        end

        Tab.AddTabbox = function(self, Info)
            if HasSubTabs then
                error(string.format("Tab '%s' uses SubTabs, add tabboxes to a subtab instead", Name))
            end

            return AddTabbox(self, Info)
        end

        --// Deprecated - Use Tab:AddTabbox instead.
        function Tab:AddLeftTabbox(Name)
            return Tab:AddTabbox({ Side = 1, Name = Name })
        end

        --// Deprecated - Use Tab:AddTabbox instead.
        function Tab:AddRightTabbox(Name)
            return Tab:AddTabbox({ Side = 2, Name = Name })
        end

        function Tab:AddGroupbox(Info)
            if HasSubTabs then
                error(string.format("Tab '%s' uses SubTabs, add groupboxes to a subtab instead", Name))
            end

            Info = Library:Validate(Info, Templates.Groupbox)

            if typeof(Info.Side) == "string" then
                local lowerSide = string.lower(Info.Side)
                if not SideIndex[lowerSide] then
                    error(string.format("Invalid side: %s", Info.Side))
                end

                Info.Side = SideIndex[lowerSide]
            end

            local BoxHolder = New("Frame", {
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 0),
                Parent = (Info.Side == 1) and TabLeft or TabRight,
            })
            local BoxHolderList = New("UIListLayout", {
                Padding = UDim.new(0, 6),
                Parent = BoxHolder,
            })
            New("UIPadding", {
                PaddingBottom = UDim.new(0, 4),
                PaddingTop = UDim.new(0, 4),
                Parent = BoxHolder,
            })

            local GroupboxHolder

            local GroupboxTop
            local GroupboxLabel
            local GroupboxDescription

            local GroupboxContainer
            local GroupboxList

            local GroupboxCollapseArrow
            local GroupboxLine

            do
                GroupboxHolder = New("Frame", {
                    BackgroundColor3 = "BackgroundColor",
                    Size = UDim2.fromScale(1, 0),
                    Parent = BoxHolder,
                })
                table.insert(
                    Library.Corners,
                    New("UICorner", {
                        CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                        Parent = GroupboxHolder,
                    })
                )
                New("UIListLayout", {
                    Parent = GroupboxHolder,
                })
                Library:AddOutline(GroupboxHolder)

                GroupboxTop = New("Frame", {
                    AutomaticSize = Enum.AutomaticSize.Y,
                    BackgroundTransparency = 1,
                    Size = UDim2.fromScale(1, 0),
                    Parent = GroupboxHolder,
                })
                New("UIPadding", {
                    PaddingBottom = UDim.new(0, 6),
                    PaddingLeft = UDim.new(0, 6),
                    PaddingRight = UDim.new(0, 6),
                    PaddingTop = UDim.new(0, 6),
                    Parent = GroupboxTop,
                })

                local BoxIcon = Library:GetCustomIcon(Info.IconName)
                if BoxIcon then
                    Library:CreateIcon(BoxIcon, {
                        AnchorPoint = Vector2.new(0, 0.5),
                        ImageColor3 = BoxIcon.Custom and "WhiteColor" or "AccentColor",
                        Position = UDim2.fromScale(0, 0.5),
                        Size = UDim2.fromOffset(22, 22),
                        Parent = GroupboxTop,
                    })
                end

                local RightInset = if Info.DisableCollapsing ~= true then 22 else 0
                local TextsFrame = New("Frame", {
                    AutomaticSize = Enum.AutomaticSize.Y,
                    BackgroundTransparency = 1,
                    Position = UDim2.fromOffset(BoxIcon and 24 or 0, 0),
                    Size = UDim2.new(1, -RightInset - (BoxIcon and 24 or 0), 0, 0),
                    Parent = GroupboxTop,
                })
                New("UIListLayout", {
                    Parent = TextsFrame,
                })
                New("UIPadding", {
                    PaddingBottom = UDim.new(0, 3),
                    PaddingLeft = UDim.new(0, 6),
                    PaddingRight = UDim.new(0, 6),
                    PaddingTop = UDim.new(0, 3),
                    Parent = TextsFrame,
                })

                GroupboxLabel = New("TextLabel", {
                    AutomaticSize = Enum.AutomaticSize.Y,
                    BackgroundTransparency = 1,
                    Size = UDim2.fromScale(1, 0),
                    Text = Info.Name,
                    TextSize = 15,
                    TextWrapped = true,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    Parent = TextsFrame,
                })
                New("UIPadding", {
                    PaddingBottom = UDim.new(0, 1),
                    Parent = GroupboxLabel,
                })

                GroupboxDescription = New("TextLabel", {
                    AutomaticSize = Enum.AutomaticSize.Y,
                    BackgroundTransparency = 1,
                    Size = UDim2.fromScale(1, 0),
                    Text = Info.Description or "",
                    TextSize = 14,
                    TextTransparency = 0.5,
                    TextWrapped = true,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    Visible = (Info.Description ~= nil),
                    Parent = TextsFrame,
                })

                GroupboxCollapseArrow = Library:CreateIcon(ArrowIcon, {
                    Visible = Info.DisableCollapsing ~= true,
                    AnchorPoint = Vector2.new(1, 0.5),
                    ImageColor3 = "WhiteColor",
                    Position = UDim2.fromScale(1, 0.5),
                    Rotation = 180,
                    Size = UDim2.fromOffset(22, 22),
                    Parent = GroupboxTop,
                }, true)

                GroupboxLine = Library:MakeLine(GroupboxHolder, {
                    LayoutOrder = 1,
                    Size = UDim2.new(1, 0, 0, 1),
                })

                GroupboxContainer = New("ScrollingFrame", {
                    AutomaticCanvasSize = Enum.AutomaticSize.None,
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    CanvasSize = UDim2.fromOffset(0, 0),
                    LayoutOrder = 2,
                    ScrollBarImageTransparency = 1,
                    ScrollBarThickness = 0,
                    ScrollingEnabled = false,
                    Size = UDim2.fromScale(1, 0),
                    Parent = GroupboxHolder,
                })

                GroupboxList = New("UIListLayout", {
                    Padding = UDim.new(0, 8),
                    Parent = GroupboxContainer,
                })
                New("UIPadding", {
                    PaddingBottom = UDim.new(0, 7),
                    PaddingLeft = UDim.new(0, 7),
                    PaddingRight = UDim.new(0, 7),
                    PaddingTop = UDim.new(0, 7),
                    Parent = GroupboxContainer,
                })
            end

            local Groupbox: any = {
                Type = "Groupbox",

                Name = Info.Name,
                Description = Info.Description,

                Connections = {},
                Destroyed = false,

                Visible = true,
                Collapsed = false,
                MaxHeight = Info.MaxHeight,

                BoxHolder = BoxHolder,
                Holder = GroupboxHolder,
                Container = GroupboxContainer,

                Tab = Tab,
                DependencyBoxes = {},
                Elements = {}
            }

            local ResizeTween
            local CollapseArrowTween

            local function RefreshBoxHolderLayout()
                BoxHolder.AutomaticSize = Enum.AutomaticSize.None
                BoxHolder.Size = UDim2.new(1, 0, 0, BoxHolderList.AbsoluteContentSize.Y / Library.DPIScale + 8)
                BoxHolder.AutomaticSize = Enum.AutomaticSize.Y
            end
            Groupbox.RefreshBoxHolderLayout = RefreshBoxHolderLayout

            function Groupbox:Resize(Instant: boolean?)
                if ResizeTween then
                    StopTween(ResizeTween, true)
                    ResizeTween = nil
                end

                local CanAnimate = not Instant and Groupbox.LaidOut and (Groupbox.PoppedOut or IsTabShown(Tab))
                Groupbox.LaidOut = true

                local TopSize = (GroupboxTop.AbsoluteSize.Y / Library.DPIScale)
                local ContentSize = (GroupboxList.AbsoluteContentSize.Y / Library.DPIScale) + 14
                local ContainerSize = ContentSize
                if Groupbox.PoppedOut then
                    ContainerSize = math.min(ContainerSize, GetPopOutBodyMaxHeight(Groupbox, TopSize + 1))
                elseif typeof(Groupbox.MaxHeight) == "number" then
                    ContainerSize = math.min(ContainerSize, math.max(Groupbox.MaxHeight - TopSize - 1, 0))
                end

                local NeedsScroll = ContentSize > ContainerSize + 1
                GroupboxContainer.CanvasSize = UDim2.fromOffset(0, if NeedsScroll then ContentSize else 0)
                GroupboxContainer.ScrollingEnabled = NeedsScroll

                local TargetSize = UDim2.new(1, 0, 0, if Groupbox.Collapsed then TopSize else (TopSize + 1 + ContainerSize))
                GroupboxContainer.Size = UDim2.new(1, 0, 0, ContainerSize)
                GroupboxLine.Visible = not Groupbox.Collapsed

                if CanAnimate and Library.Animations and Library.Animations.Groupbox and GroupboxHolder.Size ~= TargetSize then
                    local TweenInfo = Library.GroupboxTweenInfo or TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                    local Tween = TweenService:Create(GroupboxHolder, TweenInfo, { Size = TargetSize })
                    ResizeTween = Tween

                    Tween.Completed:Once(function()
                        if ResizeTween == Tween then
                            StopTween(ResizeTween, true)
                            ResizeTween = nil
                        end

                        RefreshBoxHolderLayout()
                    end)

                    Tween:Play()
                else
                    GroupboxHolder.Size = TargetSize
                    RefreshBoxHolderLayout()
                end
            end

            table.insert(Groupbox.Connections, GroupboxList:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                if Groupbox.Visible == false or Groupbox.Destroyed then
                    return
                end

                QueueResize(Groupbox)
            end))

            function Groupbox:SetDescription(Description: string | nil)
                Groupbox.Description = Description
                GroupboxDescription.Text = Description or ""
                GroupboxDescription.Visible = (Description ~= nil)

                QueueResize(Groupbox)
            end

            function Groupbox:SetCollapsed(Collapsed: boolean)
                if Info.DisableCollapsing == true then return end
                Groupbox.Collapsed = Collapsed

                if CollapseArrowTween then
                    StopTween(CollapseArrowTween, true)
                    CollapseArrowTween = nil
                end

                local TargetRotation = if Collapsed then 0 else 180

                GroupboxContainer.Visible = not Collapsed
                if Library.Animations and Library.Animations.Groupbox then
                    local TweenInfo = Library.GroupboxTweenInfo or TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
                    local Tween = TweenService:Create(GroupboxCollapseArrow, TweenInfo, { Rotation = TargetRotation })
                    CollapseArrowTween = Tween

                    Tween.Completed:Once(function()
                        if CollapseArrowTween == Tween then
                            StopTween(CollapseArrowTween, true)
                            CollapseArrowTween = nil
                        end
                    end)

                    Tween:Play()
                else
                    GroupboxCollapseArrow.Rotation = TargetRotation
                end

                QueueResize(Groupbox)
            end

            function Groupbox:ToggleCollapsed()
                if Info.DisableCollapsing == true then return end
                Groupbox:SetCollapsed(not Groupbox.Collapsed)
            end

            function Groupbox:SetMaxHeight(MaxHeight: number?)
                if MaxHeight ~= nil then
                    assert(typeof(MaxHeight) == "number", "MaxHeight must be a number or nil")
                    assert(MaxHeight > 0, "MaxHeight must be higher than 0")
                end

                Groupbox.MaxHeight = MaxHeight
                QueueResize(Groupbox)
            end

            Library:MakeBoxPopOut(Groupbox, {
                Enabled = Info.PopOut ~= false,
                MaxPopOutHeight = Info.MaxPopOutHeight,
                PopOutWidth = Info.PopOutWidth,

                Header = GroupboxTop,
                Children = function()
                    local Children = {}
                    for _, Child in BoxHolder:GetChildren() do
                        if Child:IsA("GuiObject") and Child ~= Groupbox.PopOutPlaceholder then
                            table.insert(Children, Child)
                        end
                    end
                    return Children
                end,

                Before = function()
                    GroupboxCollapseArrow.Visible = false
                end,
                After = function()
                    GroupboxCollapseArrow.Visible = Info.DisableCollapsing ~= true
                    QueueResize(Groupbox)
                end
            })

            function Groupbox:Destroy()
                if Groupbox.PoppedOut then
                    Groupbox:SetPoppedOut(false)
                end

                Groupbox.Destroyed = true

                if ResizeTween then
                    StopTween(ResizeTween, true)
                    ResizeTween = nil
                end

                if CollapseArrowTween then
                    StopTween(CollapseArrowTween, true)
                    CollapseArrowTween = nil
                end

                if Groupbox.Connections then
                    for _, Connection in Groupbox.Connections do
                        Connection:Disconnect()
                    end
                end

                for _, Element in Groupbox.Elements do
                    if Element.Destroy then
                        Element:Destroy()
                    end
                end
                table.clear(Groupbox.Elements)

                for _, SubDepbox in Groupbox.DependencyBoxes do
                    if SubDepbox.Destroy then
                        SubDepbox:Destroy()
                    end
                end
                table.clear(Groupbox.DependencyBoxes)

                if GroupboxHolder then
                    GroupboxHolder:Destroy()
                end

                if BoxHolder then
                    BoxHolder:Destroy()
                end
            end

            function Groupbox:SetVisible(Visible: boolean)
                Groupbox.Visible = Visible
                BoxHolder.Visible = Visible
                SyncPopOutVisibility(Groupbox)

                if Visible == true and Library.Searching then
                    QueueSearchUpdate()
                end
            end

            function Groupbox:Show()
                Groupbox:SetVisible(true)
            end

            function Groupbox:Hide()
                Groupbox:SetVisible(false)
            end

            if Info.DisableCollapsing ~= true then
                GroupboxCollapseArrow.MouseButton1Click:Connect(function()
                    Groupbox:ToggleCollapsed()
                end)
            end

            Groupbox.AddTabbox = AddTabbox
            setmetatable(Groupbox, BaseGroupbox)

            QueueResize(Groupbox)
            Tab.Groupboxes[Info.Name] = Groupbox

            if Info.Visible == false then
                Groupbox:Hide()
            end

            if Info.DisableCollapsing ~= true and Info.Collapsed == true then
                Groupbox:SetCollapsed(true)
            end

            return Groupbox
        end

        --// Deprecated - Use Tab:AddGroupbox instead.
        function Tab:AddLeftGroupbox(Name, IconName, Visible, Collapsed, DisableCollapsing)
            return Tab:AddGroupbox({ Side = 1, Name = Name, IconName = IconName, Visible = Visible, Collapsed = Collapsed, DisableCollapsing = DisableCollapsing })
        end

        --// Deprecated - Use Tab:AddGroupbox instead.
        function Tab:AddRightGroupbox(Name, IconName, Visible, Collapsed, DisableCollapsing)
            return Tab:AddGroupbox({ Side = 2, Name = Name, IconName = IconName, Visible = Visible, Collapsed = Collapsed, DisableCollapsing = DisableCollapsing })
        end

        local function IsActive()
            if ParentTab then
                return ParentTab.ActiveSubTab == Tab
            end

            return Library.ActiveTab == Tab
        end

        function Tab:Hover(Hovering)
            if IsActive() then
                return
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = Hovering and 0.25 or 0.5,
            }):Play()
            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = Hovering and 0.25 or 0.5 })
            end
        end

        function Tab:UpdateTabInfo()
            local SubTab = Tab.ActiveSubTab
            if SubTab then
                local Title = string.format('<font transparency="0.5">%s /</font> <b>%s</b>', Name, SubTab.Name)
                Window:ShowTabInfo(Title, SubTab.Description or Description)
            elseif Description then
                Window:ShowTabInfo(Name, Description)
            else
                Window:HideTabInfo()
            end
        end

        local function SetButtonActive(Active: boolean)
            if TabStroke then
                local StrokeTween = TweenService:Create(TabStroke, Library.TweenInfo, {
                    Color = Active and Library.Scheme.AccentColor or Library.Scheme.OutlineColor,
                })

                local Connection; Connection = StrokeTween.Completed:Connect(function(PlaybackState)
                    Connection:Disconnect()
                    if PlaybackState ~= Enum.PlaybackState.Completed or not Library.Registry[TabStroke] then
                        return
                    end

                    TabStroke.Color = Library.Registry[TabStroke].Color()
                end)

                StrokeTween:Play()
            else
                TweenService:Create(TabButton, Library.TweenInfo, {
                    BackgroundTransparency = Active and 0 or 1,
                }):Play()
            end
            if TabIndicator then
                TweenService:Create(TabIndicator, Library.TweenInfo, {
                    BackgroundTransparency = Active and 0 or 1,
                }):Play()
            end
            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = Active and 0 or 0.5,
            }):Play()
            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = Active and 0 or 0.5 })
            end
        end

        function Tab:Show(KeepParent: boolean?)
            if ParentTab then
                if ParentTab.ActiveSubTab == Tab then
                    if not KeepParent and Library.ActiveTab ~= ParentTab then
                        ParentTab:Show()
                    end

                    return
                end

                local ParentActive = Library.ActiveTab == ParentTab
                if ParentTab.ActiveSubTab then
                    ParentTab.ActiveSubTab:Hide()
                end

                ParentTab.ActiveSubTab = Tab
                ParentTab.Sides = Tab.Sides
                SetButtonActive(true)

                if ParentActive then
                    FlushTabLayout(Tab)
                    Library:PlayTabAnimation(Tab, true, nil, ParentTab.PreviousSubTab)
                    Tab:RefreshSides()
                    ParentTab:UpdateTabInfo()

                    if Library.Searching then
                        Library:UpdateSearch(Library.SearchText)
                    end
                else
                    TabContainer.Position = UDim2.fromScale(0, 0)
                    TabContainer.Visible = true
                    Tab:RefreshSides()

                    if not KeepParent then
                        ParentTab:Show()
                    end
                end

                return
            end

            if Library.ActiveTab == Tab then
                return
            end

            if Library.ActiveTab then
                Library.ActiveTab:Hide()
            end

            SetButtonActive(true)
            Tab:UpdateTabInfo()

            Library.ActiveTab = Tab
            FlushTabLayout(Tab)

            Library:PlayTabAnimation(Tab, true)
            Tab:RefreshSides()

            if Library.Searching then
                Library:UpdateSearch(Library.SearchText)
            end
        end

        function Tab:Hide()
            SetButtonActive(false)

            if ParentTab then
                Library:PlayTabAnimation(Tab, false)

                ParentTab.PreviousSubTab = Tab
                if ParentTab.ActiveSubTab == Tab then
                    ParentTab.ActiveSubTab = nil
                    ParentTab.Sides = {}
                end

                return
            end

            Library:PlayTabAnimation(Tab, false)
            Window:HideTabInfo()

            Library.PreviousTab = Tab
            Library.ActiveTab = nil
        end

        function Tab:SetVisible(Visible: boolean)
            TabButton.Visible = Visible

            if Visible or not IsActive() then
                return
            end

            Tab:Hide()

            if ParentTab then
                for _, SubTab in ParentTab.SubTabs do
                    if SubTab ~= Tab and SubTab.Button.Visible then
                        SubTab:Show()
                        break
                    end
                end
            end
        end

        function Tab:AddSubTab(...)
            if not HasSubTabs then
                error(string.format("Tab '%s' was not created with SubTabs = true", Name))
            end

            local SubTab = CreateTab(Tab, ...)
            Tab.SubTabCount += 1
            table.insert(Tab.SubTabs, SubTab)

            if not Tab.ActiveSubTab then
                SubTab:Show(true)
            end

            return SubTab
        end

        function Tab:SetOrder(NewOrder: number)
            Order = NewOrder
            TabButton.LayoutOrder = Order
        end

        function Tab:SetTooltip(Text: string?)
            Tab.Tooltip = Text

            if Tab.TooltipTable then
                Tab.TooltipTable:Destroy()
                Tab.TooltipTable = nil
            end

            if typeof(Text) == "string" then
                Tab.TooltipTable = Library:AddTooltip(Text, nil, TabButton)
            end
        end

        function Tab:Destroy()
            Tab.Destroyed = true

            if Tab.Connections then
                for _, Connection in Tab.Connections do
                    Connection:Disconnect()
                end
            end

            if Tab.TooltipTable then
                Tab.TooltipTable:Destroy()
                Tab.TooltipTable = nil
            end

            for _, Groupbox in Tab.Groupboxes do
                if Groupbox.Destroy then
                    Groupbox:Destroy()
                end
            end
            table.clear(Tab.Groupboxes)

            for _, Tabbox in Tab.Tabboxes do
                if Tabbox.Destroy then
                    Tabbox:Destroy()
                end
            end
            table.clear(Tab.Tabboxes)

            for _, DepGroupbox in Tab.DependencyGroupboxes do
                if DepGroupbox.Destroy then
                    DepGroupbox:Destroy()
                end
            end

            for Index = #Tab.SubTabs, 1, -1 do
                local SubTab = Tab.SubTabs[Index]
                if SubTab and not SubTab.Destroyed then
                    SubTab:Destroy()
                end
            end
            table.clear(Tab.SubTabs)

            if ParentTab then
                local SubIndex = table.find(ParentTab.SubTabs, Tab)
                if SubIndex then
                    table.remove(ParentTab.SubTabs, SubIndex)
                end

                if ParentTab.ActiveSubTab == Tab then
                    ParentTab.ActiveSubTab = nil
                    ParentTab.Sides = {}

                    local NextSubTab = ParentTab.SubTabs[1]
                    if NextSubTab then
                        NextSubTab:Show(true)
                    end

                    if Library.ActiveTab == ParentTab then
                        ParentTab:UpdateTabInfo()
                    end
                end
            end

            if TabContainer then
                TabContainer:Destroy()
            end

            if TabButton then
                for Index, Entry in Library.TabButtons do
                    if typeof(Entry) == "table" and Entry.Button == TabButton then
                        table.remove(Library.TabButtons, Index)
                        break
                    end
                end

                TabButton:Destroy()
            end

            Library.Tabs[TabKey] = nil
        end

        --// Execution \\--
        if typeof(Tooltip) == "string" then
            Tab.TooltipTable = Library:AddTooltip(Tooltip, nil, TabButton)
        end

        if not ParentTab and not Library.ActiveTab then
            Tab:Show()
        end

        TabButton.MouseEnter:Connect(function()
            Tab:Hover(true)
        end)
        TabButton.MouseLeave:Connect(function()
            Tab:Hover(false)
        end)
        TabButton.MouseButton1Click:Connect(function()
            Tab:Show()
        end)

        Library.Tabs[TabKey] = Tab

        return Tab
    end

    function Window:AddTab(...)
        return CreateTab(nil, ...)
    end

    function Window:AddKeyTab(...)
        local Name = nil
        local Icon = nil
        local Description = nil
        local Tooltip = nil
        local Order = nil

        if select("#", ...) == 1 and typeof(...) == "table" then
            local Info = select(1, ...)
            Name = Info.Name or "Tab"
            Icon = Info.Icon
            Description = Info.Description
            Tooltip = Info.Tooltip
            Order = Info.Order
        else
            Name = select(1, ...) or "Tab"
            Icon = select(2, ...)
            Description = select(3, ...)
            Order = select(4, ...)
        end

        if not tonumber(Order) then
            Order = #Tabs:GetChildren()
        end

        Icon = Icon or "key"

        local TabButton: TextButton
        local TabIndicator
        local TabLabel
        local TabIcon

        local TabContainer

        Icon = if Icon == "key" then KeyIcon else Library:GetCustomIcon(Icon)
        do
            TabButton = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                Text = "",
                LayoutOrder = Order,
                Parent = Tabs,
            })
            New("UICorner", {
                CornerRadius = UDim.new(0, TabButtonsStyle.CornerRadius),
                Parent = TabButton,
            })

            if TabButtonsStyle.Indicator then
                TabIndicator = New("Frame", {
                    AnchorPoint = Vector2.new(1, 0.5),
                    BackgroundColor3 = "AccentColor",
                    BackgroundTransparency = 1,
                    Position = UDim2.new(0, -2, 0.5, 0),
                    Size = UDim2.fromOffset(TabButtonsStyle.IndicatorWidth, TabButtonsStyle.IndicatorHeight),
                    Parent = TabButton,
                })

                New("UICorner", {
                    CornerRadius = UDim.new(1, 0),
                    Parent = TabIndicator,
                })
            end

            local ButtonHolder = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Parent = TabButton,
            })
            local ButtonPadding = New("UIPadding", {
                PaddingBottom = UDim.new(0, IsCompact and 6 or 11),
                PaddingLeft = UDim.new(0, IsCompact and 6 or 12),
                PaddingRight = UDim.new(0, IsCompact and 6 or 12),
                PaddingTop = UDim.new(0, IsCompact and 6 or 11),
                Parent = ButtonHolder,
            })

            TabLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.fromOffset(30, 0),
                Size = UDim2.new(1, -30, 1, 0),
                Text = Name,
                TextSize = 16,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Left,
                Visible = not IsCompact,
                Parent = ButtonHolder,
            })

            if Icon then
                TabIcon = Library:CreateIcon(Icon, {
                    ImageColor3 = Icon.Custom and "WhiteColor" or "AccentColor",
                    ImageTransparency = 0.5,
                    Size = UDim2.fromScale(1, 1),
                    SizeConstraint = IsCompact and Enum.SizeConstraint.RelativeXY or Enum.SizeConstraint.RelativeYY,
                    Parent = ButtonHolder,
                })
            end

            table.insert(Library.TabButtons, {
                Label = TabLabel,
                Padding = ButtonPadding,
                Icon = TabIcon,
            })

            --// Tab Container \\--
            TabContainer = New("ScrollingFrame", {
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                CanvasSize = UDim2.fromScale(0, 0),
                ScrollBarThickness = 0,
                Position = UDim2.fromScale(0, 0),
                Size = UDim2.fromScale(1, 1),
                Visible = false,
                Parent = Container,
            })
            New("UIListLayout", {
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                Padding = UDim.new(0, 8),
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Parent = TabContainer,
            })
            New("UIPadding", {
                PaddingLeft = UDim.new(0, 1),
                PaddingRight = UDim.new(0, 1),
                Parent = TabContainer,
            })
        end

        --// Tab Table \\--
        local Tab = {
            Description = Description,
            IsKeyTab = true,

            Tooltip = Tooltip,
            TooltipTable = nil,

            Elements = {},

            Window = Window,
            Button = TabButton,
            Container = TabContainer
        }

        function Tab:AddKeyBox(Callback)
            assert(typeof(Callback) == "function", "Callback must be a function")

            local Holder = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.new(0.75, 0, 0, 21),
                Parent = TabContainer,
            })

            local Box = New("TextBox", {
                BackgroundColor3 = "MainColor",
                PlaceholderText = "Key",
                Size = UDim2.new(1, -71, 1, 0),
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = Holder,
            })
            New("UIPadding", {
                PaddingLeft = UDim.new(0, 8),
                PaddingRight = UDim.new(0, 8),
                Parent = Box,
            })
            local BoxStroke = New("UIStroke", {
                Color = "OutlineColor",
                Parent = Box,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Box,
                })
            )

            Box.Focused:Connect(function()
                Library.Registry[BoxStroke].Color = "AccentColor"
                TweenService:Create(BoxStroke, Library.TweenInfo, {
                    Color = Library.Scheme.AccentColor,
                }):Play()
            end)

            Box.FocusLost:Connect(function()
                Library.Registry[BoxStroke].Color = "OutlineColor"
                TweenService:Create(BoxStroke, Library.TweenInfo, {
                    Color = Library.Scheme.OutlineColor,
                }):Play()
            end)

            local Button = New("TextButton", {
                AnchorPoint = Vector2.new(1, 0),
                BackgroundColor3 = "MainColor",
                Position = UDim2.fromScale(1, 0),
                Size = UDim2.new(0, 63, 1, 0),
                Text = "Execute",
                TextSize = 14,
                TextTransparency = 0.4,
                Parent = Holder,
            })
            New("UIStroke", {
                Color = "OutlineColor",
                Parent = Button,
            })
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius / 2),
                    Parent = Button,
                })
            )

            Button.MouseEnter:Connect(function()
                TweenService:Create(Button, Library.TweenInfo, {
                    TextTransparency = 0,
                }):Play()
            end)

            Button.MouseLeave:Connect(function()
                TweenService:Create(Button, Library.TweenInfo, {
                    TextTransparency = 0.4,
                }):Play()
            end)

            Button.InputBegan:Connect(function(Input)
                if not IsClickInput(Input) then
                    return
                end

                if not Library:MouseIsOverFrame(Button, Input.Position) then
                    return
                end

                Callback(Box.Text)
            end)
        end

        function Tab:Destroy()
            if TabContainer then
                TabContainer:Destroy()
            end

            if TabButton then
                for Index, Entry in Library.TabButtons do
                    if typeof(Entry) == "table" and Entry.Button == TabButton then
                        table.remove(Library.TabButtons, Index)
                        break
                    end
                end

                TabButton:Destroy()
            end

            Library.Tabs[Name] = nil
        end

        function Tab:SetOrder(NewOrder: number)
            Order = NewOrder
            TabButton.LayoutOrder = Order
        end

        function Tab:RefreshSides() end
        function Tab:Resize() end
        function Tab:UpdateCorners() end

        function Tab:Hover(Hovering)
            if Library.ActiveTab == Tab then
                return
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = Hovering and 0.25 or 0.5,
            }):Play()
            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = Hovering and 0.25 or 0.5 })
            end
        end

        function Tab:Show()
            if Library.ActiveTab == Tab then
                return
            end

            if Library.ActiveTab then
                Library.ActiveTab:Hide()
            end

            TweenService:Create(TabButton, Library.TweenInfo, {
                BackgroundTransparency = 0,
            }):Play()

            if TabIndicator then
                TweenService:Create(TabIndicator, Library.TweenInfo, {
                    BackgroundTransparency = 0,
                }):Play()
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = 0,
            }):Play()

            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = 0 })
            end

            Library:PlayTabAnimation(Tab, true)

            if Description then
                Window:ShowTabInfo(Name, Description)
            end

            Tab:RefreshSides()

            Library.ActiveTab = Tab

            if Library.Searching then
                Library:UpdateSearch(Library.SearchText)
            end
        end

        function Tab:Hide()
            TweenService:Create(TabButton, Library.TweenInfo, {
                BackgroundTransparency = 1,
            }):Play()

            if TabIndicator then
                TweenService:Create(TabIndicator, Library.TweenInfo, {
                    BackgroundTransparency = 1,
                }):Play()
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = 0.5,
            }):Play()

            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = 0.5 })
            end

            Library:PlayTabAnimation(Tab, false)
            Window:HideTabInfo()

            Library.PreviousTab = Tab
            Library.ActiveTab = nil
        end

        function Tab:SetVisible(Visible: boolean)
            TabButton.Visible = Visible

            if not Visible and Library.ActiveTab == Tab then
                Tab:Hide()
            end
        end

        function Tab:SetTooltip(Text: string?)
            Tab.Tooltip = Text

            if Tab.TooltipTable then
                Tab.TooltipTable:Destroy()
                Tab.TooltipTable = nil
            end

            if typeof(Text) == "string" then
                Tab.TooltipTable = Library:AddTooltip(Text, nil, TabButton)
            end
        end

        --// Execution \\--
        if typeof(Tooltip) == "string" then
            Tab.TooltipTable = Library:AddTooltip(Tooltip, nil, TabButton)
        end

        if not Library.ActiveTab then
            Tab:Show()
        end

        TabButton.MouseEnter:Connect(function()
            Tab:Hover(true)
        end)
        TabButton.MouseLeave:Connect(function()
            Tab:Hover(false)
        end)
        TabButton.MouseButton1Click:Connect(Tab.Show)

        Tab.Container = TabContainer
        setmetatable(Tab, BaseGroupbox)

        Library.Tabs[Name] = Tab

        return Tab
    end

    function Window:AddCustomTab(...)
        local Name = nil
        local Icon = nil
        local Description = nil
        local Tooltip = nil
        local Order = nil

        if select("#", ...) == 1 and typeof(...) == "table" then
            local Info = select(1, ...)
            Name = Info.Name or "Tab"
            Icon = Info.Icon
            Description = Info.Description
            Tooltip = Info.Tooltip
            Order = Info.Order
        else
            Name = select(1, ...) or "Tab"
            Icon = select(2, ...)
            Description = select(3, ...)
            Order = select(4, ...)
        end

        if not tonumber(Order) then
            Order = #Tabs:GetChildren()
        end

        local TabButton: TextButton
        local TabIndicator
        local TabLabel
        local TabIcon

        local TabContainer

        Icon = Library:GetCustomIcon(Icon)
        do
            TabButton = New("TextButton", {
                BackgroundColor3 = "MainColor",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                Text = "",
                LayoutOrder = Order,
                Parent = Tabs,
            })
            New("UICorner", {
                CornerRadius = UDim.new(0, TabButtonsStyle.CornerRadius),
                Parent = TabButton,
            })

            if TabButtonsStyle.Indicator then
                TabIndicator = New("Frame", {
                    AnchorPoint = Vector2.new(1, 0.5),
                    BackgroundColor3 = "AccentColor",
                    BackgroundTransparency = 1,
                    Position = UDim2.new(0, -2, 0.5, 0),
                    Size = UDim2.fromOffset(TabButtonsStyle.IndicatorWidth, TabButtonsStyle.IndicatorHeight),
                    Parent = TabButton,
                })

                New("UICorner", {
                    CornerRadius = UDim.new(1, 0),
                    Parent = TabIndicator,
                })
            end

            local ButtonHolder = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Parent = TabButton,
            })
            local ButtonPadding = New("UIPadding", {
                PaddingBottom = UDim.new(0, IsCompact and 6 or 11),
                PaddingLeft = UDim.new(0, IsCompact and 6 or 12),
                PaddingRight = UDim.new(0, IsCompact and 6 or 12),
                PaddingTop = UDim.new(0, IsCompact and 6 or 11),
                Parent = ButtonHolder,
            })

            TabLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.fromOffset(30, 0),
                Size = UDim2.new(1, -30, 1, 0),
                Text = Name,
                TextSize = 16,
                TextTransparency = 0.5,
                TextXAlignment = Enum.TextXAlignment.Left,
                Visible = not IsCompact,
                Parent = ButtonHolder,
            })

            if Icon then
                TabIcon = Library:CreateIcon(Icon, {
                    ImageColor3 = Icon.Custom and "WhiteColor" or "AccentColor",
                    ImageTransparency = 0.5,
                    Size = UDim2.fromScale(1, 1),
                    SizeConstraint = IsCompact and Enum.SizeConstraint.RelativeXY or Enum.SizeConstraint.RelativeYY,
                    Parent = ButtonHolder,
                })
            end

            table.insert(Library.TabButtons, {
                Label = TabLabel,
                Padding = ButtonPadding,
                Icon = TabIcon,
            })

            --// Tab Container \\--
            TabContainer = New("Frame", {
                BackgroundTransparency = 1,
                Position = UDim2.fromScale(0, 0),
                Size = UDim2.fromScale(1, 1),
                Visible = false,
                Parent = Container,
            })
        end

        --// Tab Table \\--
        local Tab = {
            Name = Name,
            Description = Description,
            IsCustomTab = true,

            Tooltip = Tooltip,
            TooltipTable = nil,

            Connections = {},
            Destroyed = false,

            Window = Window,
            Button = TabButton,
            Container = TabContainer,
            Sides = {},

            Groupboxes = {},
            Tabboxes = {},
            DependencyGroupboxes = {},
        }

        function Tab:RefreshSides() end
        function Tab:Resize() end
        function Tab:UpdateCorners() end

        function Tab:Hover(Hovering)
            if Library.ActiveTab == Tab then
                return
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = Hovering and 0.25 or 0.5,
            }):Play()
            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = Hovering and 0.25 or 0.5 })
            end
        end

        function Tab:Show()
            if Library.ActiveTab == Tab then
                return
            end

            if Library.ActiveTab then
                Library.ActiveTab:Hide()
            end

            TweenService:Create(TabButton, Library.TweenInfo, {
                BackgroundTransparency = 0,
            }):Play()

            if TabIndicator then
                TweenService:Create(TabIndicator, Library.TweenInfo, {
                    BackgroundTransparency = 0,
                }):Play()
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = 0,
            }):Play()

            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = 0 })
            end

            Library:PlayTabAnimation(Tab, true)

            if Description then
                Window:ShowTabInfo(Name, Description)
            end

            Library.ActiveTab = Tab

            if Library.Searching then
                Library:UpdateSearch(Library.SearchText)
            end
        end

        function Tab:Hide()
            TweenService:Create(TabButton, Library.TweenInfo, {
                BackgroundTransparency = 1,
            }):Play()

            if TabIndicator then
                TweenService:Create(TabIndicator, Library.TweenInfo, {
                    BackgroundTransparency = 1,
                }):Play()
            end

            TweenService:Create(TabLabel, Library.TweenInfo, {
                TextTransparency = 0.5,
            }):Play()

            if TabIcon then
                TweenIcon(TabIcon, { ImageTransparency = 0.5 })
            end

            Library:PlayTabAnimation(Tab, false)
            Window:HideTabInfo()

            Library.PreviousTab = Tab
            Library.ActiveTab = nil
        end

        function Tab:SetVisible(Visible: boolean)
            TabButton.Visible = Visible

            if not Visible and Library.ActiveTab == Tab then
                Tab:Hide()
            end
        end

        function Tab:SetOrder(NewOrder: number)
            Order = NewOrder
            TabButton.LayoutOrder = Order
        end

        function Tab:SetTooltip(Text: string?)
            Tab.Tooltip = Text

            if Tab.TooltipTable then
                Tab.TooltipTable:Destroy()
                Tab.TooltipTable = nil
            end

            if typeof(Text) == "string" then
                Tab.TooltipTable = Library:AddTooltip(Text, nil, TabButton)
            end
        end

        function Tab:Destroy()
            Tab.Destroyed = true

            if Tab.Connections then
                for _, Connection in Tab.Connections do
                    Connection:Disconnect()
                end
            end

            if Tab.TooltipTable then
                Tab.TooltipTable:Destroy()
                Tab.TooltipTable = nil
            end

            if Library.ActiveTab == Tab then
                Tab:Hide()
            end

            if TabContainer then
                TabContainer:Destroy()
            end

            if TabButton then
                for Index, Entry in Library.TabButtons do
                    if typeof(Entry) == "table" and Entry.Button == TabButton then
                        table.remove(Library.TabButtons, Index)
                        break
                    end
                end

                TabButton:Destroy()
            end

            Library.Tabs[Name] = nil
        end

        --// Execution \\--
        if typeof(Tooltip) == "string" then
            Tab.TooltipTable = Library:AddTooltip(Tooltip, nil, TabButton)
        end

        if not Library.ActiveTab then
            Tab:Show()
        end

        table.insert(Tab.Connections, TabButton.MouseEnter:Connect(function()
            Tab:Hover(true)
        end))
        table.insert(Tab.Connections, TabButton.MouseLeave:Connect(function()
            Tab:Hover(false)
        end))
        table.insert(Tab.Connections, TabButton.MouseButton1Click:Connect(Tab.Show))

        Library.Tabs[Name] = Tab

        return TabContainer, Tab
    end

    function Window:AddDialog(Idx, Info)
        Info = Library:Validate(Info, Templates.Dialog)

        local DialogFrame
        local DialogOverlay
        local DialogContainer
        local ButtonsHolder
        local FooterButtonsList = {}

        DialogOverlay = New("TextButton", {
            AutoButtonColor = false,
            BackgroundColor3 = "DarkColor",
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 1),
            Text = "",
            Active = false,
            ZIndex = 9000,
            Visible = true,
            Parent = MainFrame,
        })
        TweenService:Create(DialogOverlay, Library.TweenInfo, {
            BackgroundTransparency = 0.5,
        }):Play()

        DialogFrame = New("TextButton", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = "BackgroundColor",
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(300, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 1,
            Parent = DialogOverlay,
        })
        table.insert(
            Library.Corners,
            New("UICorner", {
                CornerRadius = UDim.new(0, WindowInfo.CornerRadius),
                Parent = DialogFrame,
            })
        )
        Library:AddOutline(DialogFrame)

        local InnerContainer = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            ZIndex = 2,
            Parent = DialogFrame,
        })
        local DialogScale = New("UIScale", {
            Scale = 0.95,
            Parent = DialogFrame,
        })
        TweenService:Create(DialogScale, Library.TweenInfo, {
            Scale = 1
        }):Play()
        local _InnerPadding = New("UIPadding", {
            PaddingBottom = UDim.new(0, 15),
            PaddingLeft = UDim.new(0, 15),
            PaddingRight = UDim.new(0, 15),
            PaddingTop = UDim.new(0, 15),
            Parent = InnerContainer,
        })
        local _InnerLayout = New("UIListLayout", {
            Padding = UDim.new(0, 10),
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = InnerContainer,
        })

        local HeaderContainer = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder = 1,
            ZIndex = 2,
            Parent = InnerContainer,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = HeaderContainer,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 5),
            Parent = HeaderContainer,
        })

        local TitleRow = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 20),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder = 1,
            ZIndex = 2,
            Parent = HeaderContainer,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, 6),
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = TitleRow,
        })

        if Info.Icon then
            local ParsedIcon = Library:GetCustomIcon(Info.Icon)
            if ParsedIcon then
                Library:CreateIcon(ParsedIcon, {
                    Size = UDim2.fromOffset(16, 16),
                    ImageColor3 = Info.TitleColor or "FontColor",
                    LayoutOrder = 1,
                    ZIndex = 2,
                    Parent = TitleRow,
                })
            end
        end

        local TitleLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = Info.Title,
            TextSize = 18,
            TextColor3 = Info.TitleColor or "FontColor",
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2,
            ZIndex = 2,
            Parent = TitleRow,
        })

        local DescriptionLabel = New("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = Info.Description,
            TextSize = 14,
            TextTransparency = Info.DescriptionColor and 0 or 0.2,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextColor3 = Info.DescriptionColor or "FontColor",
            TextWrapped = true,
            LayoutOrder = 2,
            ZIndex = 2,
            Parent = HeaderContainer,
        })

        DialogContainer = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder = 4,
            ZIndex = 2,
            Parent = InnerContainer,
        })
        local _DialogContainerLayout = New("UIListLayout", {
            Padding = UDim.new(0, 8),
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = DialogContainer,
        })
        New("UIPadding", {
            PaddingBottom = UDim.new(0, 5),
            Parent = DialogContainer,
        })

        local _Sep2 = New("Frame", {
            BackgroundColor3 = "OutlineColor",
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 1),
            LayoutOrder = 5,
            ZIndex = 2,
            Parent = InnerContainer,
        })

        ButtonsHolder = New("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder = 6,
            ZIndex = 2,
            Parent = InnerContainer,
        })
        New("UIListLayout", {
            Padding = UDim.new(0, 8),
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Right,
            Wraps = true,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = ButtonsHolder,
        })
        New("UIPadding", {
            PaddingTop = UDim.new(0, 5),
            Parent = ButtonsHolder,
        })

        local Dialog = {
            Destroyed = false,
            Elements = {},
            Container = DialogContainer,
            OutsideClickDismiss = Info.OutsideClickDismiss,
        }

        function Dialog:Resize()
            local MaxWidth = (MainFrame.AbsoluteSize.X / Library.DPIScale) * 0.75
            local MinWidth = 400

            local TotalButtonWidth = 0
            local ButtonCount = 0
            local HasButtons = false

            for _, BtnWrap in FooterButtonsList do
                HasButtons = true
                ButtonCount = ButtonCount + 1
                TotalButtonWidth = TotalButtonWidth + BtnWrap.Container.Size.X.Offset
            end

            local TargetWidth = MinWidth
            if HasButtons then
                local RequiredWidth = TotalButtonWidth + ((ButtonCount - 1) * 8) + 30
                TargetWidth = math.max(MinWidth, math.min(RequiredWidth, MaxWidth))
            end

            DialogFrame.Size = UDim2.fromOffset(TargetWidth, 0)

            local _DescX, DescY = Library:GetTextBounds(DescriptionLabel.Text, Library.Scheme.Font, 14, TargetWidth - 30)
            DescriptionLabel.Size = UDim2.new(1, 0, 0, DescY)

            local HasElements = false
            for _, v in DialogContainer:GetChildren() do
                if not v:IsA("UIListLayout") and not v:IsA("UIPadding") then
                    HasElements = true
                    break
                end
            end
            DialogContainer.Visible = HasElements

            ButtonsHolder.Visible = HasButtons
            _Sep2.Visible = HasButtons
        end

        function Dialog:SetTitle(Title)
            TitleLabel.Text = Title
            Dialog:Resize()
        end

        function Dialog:SetDescription(Description)
            DescriptionLabel.Text = Description
            Dialog:Resize()
        end

        function Dialog:Dismiss()
            if Dialog.Destroyed then
                return
            end

            Dialog.Destroyed = true

            if Library.ActiveDialog == Dialog then
                Library.ActiveDialog = nil
            end

            for Index = #Dialog.Elements, 1, -1 do
                local Element = Dialog.Elements[Index]
                if Element and Element.Destroy then
                    Element:Destroy()
                end
            end
            table.clear(Dialog.Elements)

            local CloseTween = TweenService:Create(DialogScale, Library.TweenInfo, { Scale = 0.95 })
            TweenService:Create(DialogOverlay, Library.TweenInfo, { BackgroundTransparency = 1 }):Play()
            CloseTween:Play()

            task.delay(Library.TweenInfo.Time, function()
                DialogOverlay:Destroy()
            end)
            Library.Dialogues[Idx] = nil
        end

        DialogOverlay.MouseButton1Click:Connect(function()
            if Info.OutsideClickDismiss then
                Dialog:Dismiss()
            end
        end)

        function Dialog:RemoveFooterButton(ButtonIdx)
            if FooterButtonsList[ButtonIdx] then
                FooterButtonsList[ButtonIdx].Container:Destroy()
                FooterButtonsList[ButtonIdx] = nil
            end
        end

        function Dialog:SetButtonDisabled(ButtonIdx, Disabled)
            if FooterButtonsList[ButtonIdx] and type(FooterButtonsList[ButtonIdx].SetDisabled) == "function" then
                FooterButtonsList[ButtonIdx]:SetDisabled(Disabled)
            end
        end

        function Dialog:SetButtonOrder(ButtonIdx, Order)
            if FooterButtonsList[ButtonIdx] and FooterButtonsList[ButtonIdx].Container then
                FooterButtonsList[ButtonIdx].Container.LayoutOrder = Order
            end
        end

        function Dialog:AddFooterButton(ButtonIdx, ButtonInfo)
            Dialog:RemoveFooterButton(ButtonIdx)

            local WaitTime = ButtonInfo.WaitTime or 0

            local ButtonContainer = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromOffset(0, 26),
                LayoutOrder = ButtonInfo.Order or 0,
                ZIndex = 2,
                Parent = ButtonsHolder,
            })

            local BtnColor = "MainColor"
            local BtnOutline = "OutlineColor"
            local Variant = ButtonInfo.Variant or "Primary"

            if Variant == "Primary" then
                BtnColor = "FontColor"
                BtnOutline = "FontColor"
            elseif Variant == "Secondary" then
                BtnColor = "MainColor"
                BtnOutline = "OutlineColor"
            elseif Variant == "Destructive" then
                BtnColor = "DestructiveColor"
                BtnOutline = "DestructiveColor"
            elseif Variant == "Ghost" then
                BtnColor = "BackgroundColor"
                BtnOutline = "BackgroundColor"
            end

            local TextBtn = New("TextButton", {
                BackgroundColor3 = BtnColor,
                BorderColor3 = BtnOutline,
                BackgroundTransparency = WaitTime > 0 and 0.5 or 0,
                Size = UDim2.fromOffset(0, 26),
                Text = "",
                AutoButtonColor = false,
                ZIndex = 2,
                Parent = ButtonContainer,
            })
            Library:AddOutline(TextBtn)
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius),
                    Parent = TextBtn
                })
            )

            local _BtnPadding = New("UIPadding", {
                PaddingLeft = UDim.new(0, 15),
                PaddingRight = UDim.new(0, 15),
                Parent = TextBtn,
            })

            local TextColor = Library.Scheme.FontColor
            if Variant == "Primary" then
                TextColor = Library.Scheme.BackgroundColor
            elseif Variant == "Destructive" then
                TextColor = Color3.new(1, 1, 1)
            end

            local BtnLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Text = ButtonInfo.Title or ButtonIdx,
                TextColor3 = TextColor,
                TextTransparency = WaitTime > 0 and 0.5 or 0,
                TextSize = 14,
                ZIndex = 2,
                Parent = TextBtn,
            })

            local LabelX, _ = Library:GetTextBounds(BtnLabel.Text, Library.Scheme.Font, 14, 250)
            ButtonContainer.Size = UDim2.fromOffset(LabelX + 30, 26)
            TextBtn.Size = UDim2.fromOffset(LabelX + 30, 26)

            local ProgressBar
            if WaitTime > 0 then
                ProgressBar = New("Frame", {
                    BackgroundColor3 = "AccentColor",
                    BorderSizePixel = 0,
                    Position = UDim2.new(0, 0, 1, -2),
                    Size = UDim2.new(0, 0, 0, 2),
                    ZIndex = 2,
                    Parent = TextBtn,
                })
                table.insert(
                    Library.Corners,
                    New("UICorner", {
                        CornerRadius = UDim.new(0, Library.CornerRadius),
                        Parent = ProgressBar
                    })
                )
            end

            local IsActive = WaitTime <= 0

            local ButtonWrap = {
                Container = ButtonContainer,
                SetDisabled = function(self, Disabled)
                    IsActive = not Disabled
                    if Disabled then
                        TweenService:Create(TextBtn, Library.TweenInfo, { BackgroundTransparency = 0.5 }):Play()
                        TweenService:Create(BtnLabel, Library.TweenInfo, { TextTransparency = 0.5 }):Play()
                    else
                        TweenService:Create(TextBtn, Library.TweenInfo, { BackgroundTransparency = 0 }):Play()
                        TweenService:Create(BtnLabel, Library.TweenInfo, { TextTransparency = 0 }):Play()
                    end
                end
            }

            local ActiveColor = typeof(BtnColor) == "Color3" and BtnColor or Library.Scheme[BtnColor]
            local HoverColor = Variant == "Ghost" and Library.Scheme.MainColor or Library:GetBetterColor(ActiveColor, 10)

            TextBtn.MouseEnter:Connect(function()
                if not IsActive then return end
                TweenService:Create(TextBtn, Library.TweenInfo, {
                    BackgroundColor3 = HoverColor
                }):Play()
            end)
            TextBtn.MouseLeave:Connect(function()
                if not IsActive then return end
                TweenService:Create(TextBtn, Library.TweenInfo, {
                    BackgroundColor3 = ActiveColor
                }):Play()
            end)

            TextBtn.MouseButton1Click:Connect(function()
                if not IsActive then return end
                if ButtonInfo.Callback then
                    ButtonInfo.Callback(Dialog)
                end
                if Info.AutoDismiss then
                    Dialog:Dismiss()
                end
            end)

            if WaitTime > 0 then
                TweenService:Create(ProgressBar, TweenInfo.new(WaitTime, Enum.EasingStyle.Linear), {
                    Size = UDim2.new(1, 0, 0, 2)
                }):Play()

                task.delay(WaitTime, function()
                    ButtonWrap:SetDisabled(false)
                    if ProgressBar then
                        TweenService:Create(ProgressBar, Library.TweenInfo, {
                            BackgroundTransparency = 1
                        }):Play()
                    end
                end)
            end

            FooterButtonsList[ButtonIdx] = ButtonWrap
        end

        for BIdx, BInfo in Info.FooterButtons do
            if type(BIdx) == "number" and BInfo.Id then BIdx = BInfo.Id end
            Dialog:AddFooterButton(BIdx, BInfo)
        end

        setmetatable(Dialog, BaseGroupbox)
        Library.Dialogues[Idx] = Dialog

        Dialog:Resize()

        Library.ActiveDialog = Dialog
        return Dialog
    end

    function Window:Toggle(Value: boolean?)
        if Fading then
            return
        end

        if Library.ActiveLoading then
            if Value == true then
                return
            end

            if not Library.Toggled then
                return
            end
        end

        if typeof(Value) == "boolean" then
            Library.Toggled = Value
        else
            Library.Toggled = not Library.Toggled
        end

        if Library.Animations and Library.Animations.ToggleWindow == true then
            local Toggled = Library.Toggled
            Fading = true

            local FadeGroup = New("CanvasGroup", {
                BackgroundTransparency = 1,
                GroupTransparency = Toggled and 1 or 0,
                Name = "MainFade",
                Size = UDim2.fromScale(1, 1),
                ZIndex = MainFrame.ZIndex,
                Parent = ScreenGui,
            })

            MainFrame.Visible = true
            MainFrame.Parent = FadeGroup

            task.spawn(function()
                RunService.Heartbeat:Wait()
                RunService.Heartbeat:Wait()

                TweenService:Create(FadeGroup, Library.WindowAnimationInfo, { GroupTransparency = Toggled and 0 or 1 }):Play()
                task.wait(Library.WindowAnimationInfo.Time)

                Fading = false
                if Library.Unloaded then
                    return
                end

                MainFrame.Visible = Library.Toggled
                MainFrame.Parent = ScreenGui
                FadeGroup:Destroy()
            end)
        else
            MainFrame.Visible = Library.Toggled
        end

        if WindowInfo.UnlockMouseWhileOpen then
            ModalElement.Modal = Library.Toggled
        end

        if Library.Toggled and not Library.IsMobile then
            local ShowCursorBinding = Library.ShowCursorBinding
            Library.OriginalMouseIconEnabled = UserInputService.MouseIconEnabled

            pcall(function() RunService:UnbindFromRenderStep(ShowCursorBinding) end)
            RunService:BindToRenderStep(ShowCursorBinding, Enum.RenderPriority.Last.Value, function()
                UserInputService.MouseIconEnabled = not Library.ShowCustomCursor

                Cursor.Position = UDim2.fromOffset(Mouse.X, Mouse.Y)
                Cursor.Visible = Library.ShowCustomCursor

                if Library.Unloaded == true or not (Library.Toggled and ScreenGui and ScreenGui.Parent) then
                    RestoreMouseIcon()
                end
            end)
        elseif not Library.Toggled then
            RestoreMouseIcon()
            TooltipLabel.Visible = false

            CloseMenus()
        end
    end

    function Library:Toggle(Value: boolean?)
        return Window:Toggle(Value)
    end

    if WindowInfo.EnableSidebarResize then
        local Threshold = (WindowInfo.MinSidebarWidth + WindowInfo.SidebarCompactWidth) * WindowInfo.SidebarCollapseThreshold
        local StartPos, StartWidth
        local Dragging = false
        local Changed

        local SidebarGrabber = New("TextButton", {
            AnchorPoint = Vector2.new(0.5, 0),
            BackgroundTransparency = 1,
            Position = UDim2.fromScale(0.5, 0),
            Size = UDim2.new(0, 8, 1, 0),
            Text = "",
            Parent = DividerLine,
        })
        SidebarGrabber.MouseEnter:Connect(function()
            TweenService:Create(DividerLine, Library.TweenInfo, {
                BackgroundColor3 = Library:GetLighterColor(Library.Scheme.OutlineColor),
            }):Play()
        end)
        SidebarGrabber.MouseLeave:Connect(function()
            if Dragging then
                return
            end
            TweenService:Create(DividerLine, Library.TweenInfo, {
                BackgroundColor3 = Library.Scheme.OutlineColor,
            }):Play()
        end)

        SidebarGrabber.InputBegan:Connect(function(Input: InputObject)
            if not IsClickInput(Input) then
                return
            end

            Library.CantDragForced = true

            StartPos = Input.Position
            StartWidth = Window:GetSidebarWidth()
            Dragging = true

            Changed = Input.Changed:Connect(function()
                if Input.UserInputState ~= Enum.UserInputState.End then
                    return
                end

                Library.CantDragForced = false
                TweenService:Create(DividerLine, Library.TweenInfo, {
                    BackgroundColor3 = Library.Scheme.OutlineColor,
                }):Play()

                Dragging = false
                if Changed and Changed.Connected then
                    Changed:Disconnect()
                    Changed = nil
                end
            end)
        end)

        Library:GiveSignal(UserInputService.InputChanged:Connect(function(Input: InputObject)
            if not Library.Toggled or not (ScreenGui and ScreenGui.Parent) then
                Dragging = false
                if Changed and Changed.Connected then
                    Changed:Disconnect()
                    Changed = nil
                end

                return
            end

            if Dragging and IsHoverInput(Input) then
                local Delta = Input.Position - StartPos
                local Width = StartWidth + Delta.X

                if WindowInfo.DisableCompactingSnap then
                    Window:SetSidebarWidth(Width)
                    return
                end

                if Width > Threshold then
                    Window:SetSidebarWidth(math.max(Width, WindowInfo.MinSidebarWidth))
                else
                    Window:SetSidebarWidth(WindowInfo.SidebarCompactWidth)
                end
            end
        end))
    end

    Window:SetAlwaysOnTop(WindowInfo.AlwaysOnTop)
    if WindowInfo.EnableCompacting and WindowInfo.SidebarCompacted then
        Window:SetSidebarWidth(WindowInfo.SidebarCompactWidth)
    end
    if WindowInfo.AutoShow and not Library.ActiveLoading then
        task.spawn(Library.Toggle)
    end

    if Library.IsMobile then
        local ToggleButton = Library:AddDraggableButton("Toggle", function()
            Library:Toggle()
        end, true)

        local LockButton = Library:AddDraggableButton("Lock", function(self)
            Library.CantDragForced = not Library.CantDragForced
            self:SetText(Library.CantDragForced and "Unlock" or "Lock")
        end, true)

        if WindowInfo.MobileButtonsSide == "Right" then
            ToggleButton.Button.AnchorPoint = Vector2.new(1, 0)
            ToggleButton.Button.Position = UDim2.new(1, -6, 0, 6)

            LockButton.Button.AnchorPoint = Vector2.new(1, 0)
            LockButton.Button.Position = UDim2.new(1, -(ToggleButton.Button.Size.X.Offset + 12), 0, 6)
        else
            ToggleButton.Button.AnchorPoint = Vector2.new(0, 0)
            ToggleButton.Button.Position = UDim2.fromOffset(6, 6)

            LockButton.Button.AnchorPoint = Vector2.new(0, 0)
            LockButton.Button.Position = UDim2.fromOffset(ToggleButton.Button.Size.X.Offset + 12, 6)
        end

        if WindowInfo.ShowMobileButtons == false then
            ToggleButton.Button.Visible = false
            LockButton.Button.Visible = false
        end
    end

    --// Execution \\--
    Library:GiveSignal(SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        Library:UpdateSearch(SearchBox.Text)
    end))

    Library:GiveSignal(UserInputService.InputBegan:Connect(function(Input: InputObject)
        if Library.Unloaded then
            return
        end

        if Input.KeyCode == Enum.KeyCode.Escape then
            -- Releasing focus from a text input takes priority and never toggles the window --
            local FocusedBox = UserInputService:GetFocusedTextBox()
            if FocusedBox then
                FocusedBox:ReleaseFocus()
                return
            end

            -- Dismiss the topmost dialog before closing any open menu --
            if Library.ActiveDialog and Library.ActiveDialog.OutsideClickDismiss ~= false then
                Library.ActiveDialog:Dismiss()
                return
            end

            if CurrentMenu then
                CurrentMenu:Close()
                return
            end

            return
        end

        if UserInputService:GetFocusedTextBox() then
            return
        end

        if Input.KeyCode == Library.ToggleKeybind then
            Library:Toggle()
        end
    end))

    Library:GiveSignal(UserInputService.WindowFocused:Connect(function()
        Library.IsRobloxFocused = true
    end))
    Library:GiveSignal(UserInputService.WindowFocusReleased:Connect(function()
        Library.IsRobloxFocused = false
    end))

    Window.MainFrame = MainFrame
    Library.Window = Window

    return Window
end

function Library:CreateLoading(LoadingInfo)
    if Library.ActiveLoading then
        warn("Loading GUI already exists, you cannot create multiple Loading GUIs.")
        return Library.ActiveLoading
    end

    LoadingInfo = Library:Validate(LoadingInfo, Templates.Loading)

    local Loading = {
        CurrentStep = LoadingInfo.CurrentStep,
        TotalSteps = LoadingInfo.TotalSteps,

        ShowSidebar = LoadingInfo.ShowSidebar,
        AutoResizeHeight = LoadingInfo.AutoResizeHeight,
        AlwaysOnTop = LoadingInfo.AlwaysOnTop,

        IsError = false,
        Destroyed = false,

        WindowWidth = LoadingInfo.WindowWidth,
        WindowHeight = LoadingInfo.WindowHeight,
        BaseWindowHeight = LoadingInfo.WindowHeight,
        WindowErrorHeight = LoadingInfo.WindowHeight,

        ContentWidth = LoadingInfo.ContentWidth,
        SidebarWidth = LoadingInfo.SidebarWidth,
    }

    --// ScreenGui \\--
    local ScreenGui = New("ScreenGui", {
        Name = "ObsidianLoading",
        DisplayOrder = 999,
        ResetOnSpawn = false
    })
    ParentUI(ScreenGui)
    Loading.ScreenGui = ScreenGui
    SetAlwaysOnTop(ScreenGui, LoadingInfo.AlwaysOnTop)

    ScreenGui.DescendantRemoving:Connect(function(Instance)
        task.defer(function()
            if Instance.Parent and Instance:IsDescendantOf(ScreenGui) then
                return
            end

            Library:RemoveFromRegistry(Instance)
        end)
    end)

    --// Main Frame \\--
    local MainFrame = New("TextButton", {
        Name = "Main",
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = function()
            return Library:GetBetterColor(Library.Scheme.BackgroundColor, -1)
        end,
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(Loading.ShowSidebar and (Loading.ContentWidth + Loading.SidebarWidth) or Loading.WindowWidth, Loading.WindowHeight),
        ClipsDescendants = true,
        Text = "",
        AutoButtonColor = false,
        Parent = ScreenGui,
    })
    Library:AddOutline(MainFrame)
    table.insert(Library.Corners, New("UICorner", { CornerRadius = UDim.new(0, Library.CornerRadius), Parent = MainFrame }))

    local MainScale = New("UIScale", {
        Scale = Library.IsMobile and 0.8 or 1,
        Parent = MainFrame
    })
    table.insert(Library.Scales, MainScale)
    Library.ScalesOffset[MainScale] = Library.IsMobile and 0.2 or 0

    --// Layout Containers \\--
    local Container = New("Frame", {
        Name = "Content",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, Loading.ContentWidth, 1, 0),
        Parent = MainFrame,
    })

    local SideBar = New("Frame", {
        Name = "SideBar",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(Loading.ContentWidth, 0),
        Size = UDim2.new(0, Loading.ShowSidebar and Loading.SidebarWidth or 0, 1, 0),
        ClipsDescendants = true,
        Visible = Loading.ShowSidebar,
        Parent = MainFrame,
    })
    local SidebarCorner = New("UICorner", { CornerRadius = UDim.new(0, Library.CornerRadius), Parent = SideBar })
    table.insert(Library.Corners, SidebarCorner)

    Library:AddOutline(SideBar)

    local SidebarDivider = New("Frame", {
        BackgroundColor3 = "OutlineColor",
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(0, 1, 1, 0),
        Visible = Loading.ShowSidebar,
        Parent = SideBar,
    })

    --// Top Bar \\--
    local TopBar = New("Frame", {
        Name = "TopBar",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 48),
        ZIndex = 2,
        Parent = Container,
    })
    Library:MakeDraggable(MainFrame, TopBar, true, true)

    local TitleHolder = New("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        Parent = TopBar,
    })
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 6),
        Parent = TitleHolder,
    })
    New("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        Parent = TitleHolder,
    })

    if LoadingInfo.Icon then
        Library:CreateIcon(Library:GetCustomIcon(LoadingInfo.Icon), {
            Size = LoadingInfo.IconSize,
            Parent = TitleHolder,
        })
    else
        New("TextLabel", {
            BackgroundTransparency = 1,
            Size = LoadingInfo.IconSize,
            Text = LoadingInfo.Title:sub(1, 1),
            TextScaled = true,
            Visible = false,
            Parent = TitleHolder,
        })
    end

    local LoadingIconWidth = LoadingInfo.Icon and (LoadingInfo.IconSize.X.Offset + 6) or 0
    local LoadingMaxWidth = math.max(0, (TitleHolder.AbsoluteSize.X / Library.DPIScale) - LoadingIconWidth - 12)
    local LoadingTitleWidth = math.min(
        Library:GetTextBounds(LoadingInfo.Title, Library.Scheme.Font, 20),
        LoadingMaxWidth
    )
    local _WindowTitle = New("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(0, LoadingTitleWidth, 1, 0),
        Text = LoadingInfo.Title,
        TextSize = 20,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        Parent = TitleHolder,
    })

    Library:MakeLine(Container, {
        Position = UDim2.fromOffset(0, 48),
        Size = UDim2.new(1, 0, 0, 1),
    })

    --// Loading Content Elements \\--
    local InnerContent = New("Frame", {
        Name = "InnerContent",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 49),
        Size = UDim2.new(1, 0, 1, -49),
        Parent = Container,
    })

    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 12),
        Parent = InnerContent,
    })

    local IconHolder = New("Frame", {
        Name = "IconHolder",
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(64, 64),
        Parent = InnerContent,
    })

    local LoadingIcon = Library:CreateIcon(Library:GetCustomIcon(LoadingInfo.LoadingIcon), {
        Name = "LoaderIcon",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1),
        ImageColor3 = LoadingInfo.LoadingIconColor or ((LoadingInfo.LoadingIcon == Templates.Loading.LoadingIcon) and "AccentColor" or "WhiteColor"),
        Parent = IconHolder,
    })

    local RotationTween
    if LoadingInfo.LoadingIconTweenTime > 0 then
        RotationTween = TweenService:Create(
            LoadingIcon,
            TweenInfo.new(LoadingInfo.LoadingIconTweenTime, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1),
            { Rotation = 360 }
        )
        RotationTween:Play()
    end

    local MessageLabel = New("TextLabel", {
        BackgroundTransparency = 1,
        AutomaticSize = Loading.AutoResizeHeight and Enum.AutomaticSize.Y or Enum.AutomaticSize.XY,
        Size = Loading.AutoResizeHeight and UDim2.new(1, -60, 0, 0) or UDim2.fromOffset(0, 0),
        Text = "",
        TextSize = 18,
        TextWrapped = Loading.AutoResizeHeight,
        Parent = InnerContent,
    })

    local DescriptionLabel = New("TextLabel", {
        BackgroundTransparency = 1,
        AutomaticSize = Loading.AutoResizeHeight and Enum.AutomaticSize.Y or Enum.AutomaticSize.XY,
        Size = Loading.AutoResizeHeight and UDim2.new(1, -60, 0, 0) or UDim2.fromOffset(0, 0),
        Text = "",
        TextSize = 14,
        TextTransparency = 0.5,
        TextWrapped = Loading.AutoResizeHeight,
        Parent = InnerContent,
    })

    --// Progress Bar \\--
    local SliderBar = New("Frame", {
        BackgroundColor3 = "MainColor",
        Size = UDim2.new(0.7, 0, 0, 15),
        Parent = InnerContent,
    })
    Library:AddOutline(SliderBar)
    table.insert(Library.Corners, New("UICorner", { CornerRadius = UDim.new(0, Library.CornerRadius / 2), Parent = SliderBar }))

    local SliderFill = New("Frame", {
        BackgroundColor3 = "AccentColor",
        BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1),
        Parent = SliderBar,
    })
    table.insert(Library.Corners, New("UICorner", { CornerRadius = UDim.new(0, Library.CornerRadius / 2), Parent = SliderFill }))

    local ProgressLabel = New("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1),
        Text = "",
        TextSize = 14,
        ZIndex = 2,
        Parent = SliderBar,
    })
    New("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
        Color = GetTextStrokeColor,
        LineJoinMode = Enum.LineJoinMode.Miter,
        Parent = ProgressLabel,
    })

    --// Sidebar Object \\--
    local SidebarScrolling = New("ScrollingFrame", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        Size = UDim2.fromScale(1, 1),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = "OutlineColor",
        Parent = SideBar,
    })
    local SidebarList = New("UIListLayout", {
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = SidebarScrolling,
    })
    New("UIPadding", {
        PaddingBottom = UDim.new(0, 12),
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 12),
        Parent = SidebarScrolling,
    })

    local SidebarObject = {
        Elements = {},
        DependencyBoxes = {},
        Tabboxes = {},

        BoxHolder = SidebarScrolling,
        Container = SidebarScrolling,

        Resize = function(self)
            SidebarScrolling.CanvasSize = UDim2.fromOffset(0, SidebarList.AbsoluteContentSize.Y + 24)
        end,
        Tab = {
            Elements = {},
            DependencyBoxes = {},
            DependencyGroupboxes = {},
            Tabboxes = {},
        },
    }

    SidebarList:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        SidebarObject:Resize()
    end)

    setmetatable(SidebarObject, BaseGroupbox)
    Loading.Sidebar = SidebarObject

    --// Error Frame \\--
    local ErrorFrame = New("Frame", {
        Name = "Error",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 49),
        Size = UDim2.new(1, 0, 1, -49),
        ClipsDescendants = true,
        Visible = false,
        Parent = Container,
    })

    local _ErrorTitle = New("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(15, 15),
        Size = UDim2.new(1, -30, 0, 18),
        Text = "Error",
        TextColor3 = "RedColor",
        TextSize = 18,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = ErrorFrame,
    })

    local ErrorLabel = New("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(15, 39),
        Size = UDim2.new(1, -30, 1, -90),
        Text = "Error Message",
        TextSize = 14,
        TextTransparency = 0.2,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Parent = ErrorFrame,
    })

    local ErrorButtonsDivider = New("Frame", {
        BackgroundColor3 = "OutlineColor",
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 1, -48),
        Size = UDim2.new(1, -30, 0, 1),
        Visible = false,
        Parent = ErrorFrame,
    })

    local ErrorButtonsHolder = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 1),
        BackgroundTransparency = 1,
        Position = UDim2.new(0.5, 0, 1, 0),
        Size = UDim2.new(1, 0, 0, 42),
        Visible = false,
        Parent = ErrorFrame,
    })
    New("UIListLayout", {
        Padding = UDim.new(0, 8),
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = ErrorButtonsHolder,
    })
    New("UIPadding", {
        PaddingTop = UDim.new(0, 5),
        PaddingBottom = UDim.new(0, 15),
        PaddingRight = UDim.new(0, 15),
        Parent = ErrorButtonsHolder,
    })

    function Loading:UpdateLayout()
        if Loading.IsError then
            Loading:RecalculateErrorHeight()
        end

        local ShowSidebar = Loading.ShowSidebar
        local FinalWidth = ShowSidebar and (Loading.ContentWidth + Loading.SidebarWidth) or Loading.WindowWidth
        local FinalHeight = Loading.IsError and Loading.WindowErrorHeight or Loading.WindowHeight

        if ShowSidebar then
            SideBar.Visible = true
            SidebarDivider.Visible = true
        end

        TweenService:Create(MainFrame, Library.TweenInfo, { Size = UDim2.fromOffset(FinalWidth, FinalHeight) }):Play()
        TweenService:Create(SideBar, Library.TweenInfo, { Position = UDim2.fromOffset(Loading.ContentWidth, 0), Size = UDim2.new(0, ShowSidebar and Loading.SidebarWidth or 0, 1, 0) }):Play()
        TweenService:Create(Container, Library.TweenInfo, { Size = UDim2.new(0, ShowSidebar and Loading.ContentWidth or Loading.WindowWidth, 1, 0) }):Play()

        if not ShowSidebar then
            task.delay(Library.TweenInfo.Time, function()
                if not Loading.ShowSidebar then
                    SideBar.Visible = false
                    SidebarDivider.Visible = false
                end
            end)
        end
    end

    --// Content Page \\--
    function Loading:RecalculateLoadingHeight()
        if not Loading.AutoResizeHeight then
            return
        end

        local RequiredHeight =
              49 -- TopBar
            + 48 -- Padding
            + InnerContent.UIListLayout.AbsoluteContentSize.Y

        Loading.WindowHeight = math.max(Loading.BaseWindowHeight, RequiredHeight)
    end

    function Loading:SetMessage(Text)
        MessageLabel.Text = Text

        if Loading.AutoResizeHeight then
            Loading:RecalculateLoadingHeight()
            Loading:UpdateLayout()
        end
    end

    function Loading:SetDescription(Text)
        DescriptionLabel.Text = Text

        if Loading.AutoResizeHeight then
            Loading:RecalculateLoadingHeight()
            Loading:UpdateLayout()
        end
    end

    function Loading:SetLoadingIcon(Icon)
        local IconData = Library:GetCustomIcon(Icon)
        assert(IconData, "Image must be a valid Roblox asset or a valid URL or a valid lucide icon.")

        local Replacement = Library:ApplyIcon(LoadingIcon, IconData)
        if Replacement ~= LoadingIcon then
            LoadingIcon = Replacement
            Loading:SetLoadingIconTweenTime(LoadingInfo.LoadingIconTweenTime)
        end
    end

    function Loading:SetLoadingIconTweenTime(TweenTime)
        LoadingInfo.LoadingIconTweenTime = TweenTime

        if RotationTween then
            StopTween(RotationTween, true)
            RotationTween = nil
        end

        if TweenTime > 0 then
            RotationTween = TweenService:Create(
                LoadingIcon,
                TweenInfo.new(TweenTime, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1),
                { Rotation = 360 }
            )
            RotationTween:Play()
        else
            LoadingIcon.Rotation = 0
        end
    end

    function Loading:SetLoadingIconColor(Color)
        SetIconProperties(LoadingIcon, { ImageColor3 = Color })
    end

    function Loading:SetCurrentStep(Step)
        Loading.CurrentStep = math.clamp(Step, 0, Loading.TotalSteps)

        local Progress = Loading.CurrentStep / Loading.TotalSteps
        TweenService:Create(SliderFill, Library.TweenInfo, { Size = UDim2.fromScale(Progress, 1) }):Play()

        ProgressLabel.Text = string.format("%d/%d", Loading.CurrentStep, Loading.TotalSteps)
    end

    function Loading:SetTotalSteps(Steps)
        Loading.TotalSteps = Steps
        Loading:SetCurrentStep(Loading.CurrentStep)
    end

    --// Size \\--
    function Loading:SetWindowHeight(Height)
        Loading.WindowHeight = Height
        Loading:UpdateLayout()
    end

    function Loading:SetWindowWidth(Width)
        Loading.WindowWidth = Width
        Loading:UpdateLayout()
    end

    function Loading:SetContentWidth(Width)
        Loading.ContentWidth = Width
        Loading:UpdateLayout()
    end

    function Loading:SetSidebarWidth(Width)
        Loading.SidebarWidth = Width
        Loading:UpdateLayout()
    end

    --// Sidebar \\--
    function Loading:ShowSidebarPage(Bool)
        Loading.ShowSidebar = Bool
        Loading:UpdateLayout()
    end

    --// Error Page \\--
    function Loading:ShowErrorPage(Enabled)
        Loading.IsError = Enabled
        InnerContent.Visible = not Enabled
        ErrorFrame.Visible = Enabled

        if Loading.ShowSidebar then
            Loading:ShowSidebarPage(not Enabled)
        else
            Loading:UpdateLayout()
        end
    end

    function Loading:RecalculateErrorHeight()
        local TargetWidth = (Loading.ShowSidebar and Loading.ContentWidth or Loading.WindowWidth) - 30
        local _, ErrorY = Library:GetTextBounds(ErrorLabel.Text, Library.Scheme.Font, 14, TargetWidth)

        ErrorLabel.Size = UDim2.new(1, -30, 0, ErrorY)

        local HasButtons = ErrorButtonsHolder.Visible
        local RequiredHeight =
              49                        -- TopBar
            + 15                        -- Padding Top
            + 18                        -- Title Height
            + 6                         -- Padding between Title and Label
            + ErrorY                    -- Label Height
            + 15                        -- Padding between Label and Buttons
            + (HasButtons and 48 or 0)  -- Buttons Area

        Loading.WindowErrorHeight = RequiredHeight -- math.max(Loading.WindowHeight, RequiredHeight)
    end

    function Loading:SetErrorMessage(Text)
        ErrorLabel.Text = Text
        Loading:UpdateLayout()
    end

    function Loading:SetErrorButtons(Buttons)
        assert(typeof(Buttons) == "table", "Buttons must be a table")

        for _, button in ErrorButtonsHolder:GetChildren() do
            if button:IsA("Frame") then
                button:Destroy()
            end
        end

        local HasButtons = GetTableSize(Buttons) > 0
        ErrorButtonsHolder.Visible = HasButtons
        ErrorButtonsDivider.Visible = HasButtons

        for Idx, ButtonInfo in Buttons do
            local ButtonContainer = New("Frame", {
                BackgroundTransparency = 1,
                Size = UDim2.fromOffset(0, 26),
                Parent = ErrorButtonsHolder,
            })

            local BtnColor = "MainColor"
            local BtnOutline = "OutlineColor"
            local Variant = ButtonInfo.Variant or "Primary"

            if Variant == "Primary" then
                BtnColor = "FontColor"
                BtnOutline = "FontColor"
            elseif Variant == "Secondary" then
                BtnColor = "MainColor"
                BtnOutline = "OutlineColor"
            elseif Variant == "Destructive" then
                BtnColor = "DestructiveColor"
                BtnOutline = "DestructiveColor"
            elseif Variant == "Ghost" then
                BtnColor = "BackgroundColor"
                BtnOutline = "BackgroundColor"
            end

            local TextBtn = New("TextButton", {
                BackgroundColor3 = BtnColor,
                BorderColor3 = BtnOutline,
                Size = UDim2.fromOffset(0, 26),
                Text = "",
                AutoButtonColor = false,
                Parent = ButtonContainer,
            })
            Library:AddOutline(TextBtn)
            table.insert(
                Library.Corners,
                New("UICorner", {
                    CornerRadius = UDim.new(0, Library.CornerRadius),
                    Parent = TextBtn
                })
            )

            New("UIPadding", {
                PaddingLeft = UDim.new(0, 15),
                PaddingRight = UDim.new(0, 15),
                Parent = TextBtn,
            })

            local TextColor = Library.Scheme.FontColor
            if Variant == "Primary" then
                TextColor = Library.Scheme.BackgroundColor
            elseif Variant == "Destructive" then
                TextColor = Color3.new(1, 1, 1)
            end

            local BtnLabel = New("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.fromScale(1, 1),
                Text = ButtonInfo.Title or Idx,
                TextColor3 = TextColor,
                TextSize = 14,
                Parent = TextBtn,
            })

            local LabelX, _ = Library:GetTextBounds(BtnLabel.Text, Library.Scheme.Font, 14, 250)
            ButtonContainer.Size = UDim2.fromOffset(LabelX + 30, 26)
            TextBtn.Size = UDim2.fromOffset(LabelX + 30, 26)

            local ActiveColor = typeof(BtnColor) == "Color3" and BtnColor or Library.Scheme[BtnColor]
            local HoverColor = Variant == "Ghost" and Library.Scheme.MainColor or Library:GetBetterColor(ActiveColor, 10)

            TextBtn.MouseEnter:Connect(function()
                TweenService:Create(TextBtn, Library.TweenInfo, {
                    BackgroundColor3 = HoverColor
                }):Play()
            end)
            TextBtn.MouseLeave:Connect(function()
                TweenService:Create(TextBtn, Library.TweenInfo, {
                    BackgroundColor3 = ActiveColor
                }):Play()
            end)

            TextBtn.MouseButton1Click:Connect(function()
                if ButtonInfo.Callback then
                    ButtonInfo.Callback(Loading)
                end
            end)
        end

        Loading:UpdateLayout()
    end

    --// Destroy/Continue \\--
    function Loading:Destroy()
        if RotationTween then
            StopTween(RotationTween, true)
            RotationTween = nil
        end

        ScreenGui:Destroy()
        Loading.Destroyed = true
        Library.ActiveLoading = nil

        if Library.Toggle and Library.Toggled == false and Library.Unloaded ~= true then
            Library:Toggle(true)
        end
    end

    Loading.Continue = Loading.Destroy;

    if Library.Toggle and Library.Toggled and Library.Unloaded ~= true then
        Library:Toggle(false)
    end

    Loading:SetCurrentStep(Loading.CurrentStep)

    Library.ActiveLoading = Loading
    return Loading
end

local function OnPlayerChange()
    if Library.Unloaded then
        return
    end

    local PlayerList, ExcludedPlayerList = GetPlayers(), GetPlayers(true)
    for _, Dropdown in Options do
        if Dropdown.Type == "Dropdown" and Dropdown.SpecialType == "Player" then
            Dropdown:SetValues(Dropdown.ExcludeLocalPlayer and ExcludedPlayerList or PlayerList)
        end
    end
end

local function OnTeamChange()
    if Library.Unloaded then
        return
    end

    local TeamList = GetTeams()
    for _, Dropdown in Options do
        if Dropdown.Type == "Dropdown" and Dropdown.SpecialType == "Team" then
            Dropdown:SetValues(TeamList)
        end
    end
end

Library:GiveSignal(Players.PlayerAdded:Connect(OnPlayerChange))
Library:GiveSignal(Players.PlayerRemoving:Connect(OnPlayerChange))

Library:GiveSignal(Teams.ChildAdded:Connect(OnTeamChange))
Library:GiveSignal(Teams.ChildRemoved:Connect(OnTeamChange))

function Library:Unload()
    Library.Unloaded = true

    --// Disconnect connections
    for Index = #Library.Signals, 1, -1 do
        local Connection = table.remove(Library.Signals, Index)

        if Connection and Connection.Connected then
            Connection:Disconnect()
        end
    end

    --// Run Unload Callbacks
    for _ = 1, #Library.UnloadSignals do
        local Callback = table.remove(Library.UnloadSignals, 1)

        if Callback then
            Library:SafeCallback(Callback)
        end
    end

    --// Destroy elements
    for Index = #Library.Tabs, 1, -1 do
        local Tab = table.remove(Library.Tabs, Index)

        if Tab and Tab.Destroy then
            Library:SafeCallback(Tab.Destroy, Tab)
        end
    end

    for Index = #Tooltips, 1, -1 do
        local Tooltip = table.remove(Tooltips, Index)

        if Tooltip and Tooltip.Destroy then
            Library:SafeCallback(Tooltip.Destroy, Tooltip)
        end
    end

    if Library.ActiveLoading then
        Library.ActiveLoading:Destroy()
    end

    if Library.KeybindMenu then
        Library.KeybindMenu:Destroy()
    end

    if ScreenGui then
        ScreenGui:Destroy()
    end

    --// Clear tables
    table.clear(Library.Registry)

    table.clear(Options)
    table.clear(Toggles)
    table.clear(Buttons)
    table.clear(Labels)
    table.clear(Tooltips)

    table.clear(Library.Tabs)
    table.clear(Library.TabButtons)

    table.clear(Library.Scales)
    table.clear(Library.ScalesOffset)

    table.clear(Library.Corners)
    table.clear(Library.SpecificCorners)
    table.clear(Library.ContextMenus)

    table.clear(Library.Notifications)
    table.clear(Library.Dialogues)
    table.clear(Library.DraggableElements)
    table.clear(Library.KeybindToggles)
    table.clear(Library.DependencyBoxes)

    table.clear(ActiveTabTweens)

    Library.Toggle = function(...) end
    Library.ScreenGui = nil
    Library.Floats = nil
    Library.Overlay = nil
    Library.WindowContainer = nil
    Library.KeybindFrame = nil
    Library.KeybindContainer = nil
    Library.KeybindMenu = nil

    getgenv().Library = nil
end

getgenv().Library = Library
return Library

end)()
 return modules.Runtime.start(modules,Library,state)
end
if not VALIDATION then
 local ok,result=xpcall(startHub,debug.traceback)
 if not ok then warn("[MM2 v6] Hub initialization failed: "..tostring(result));state.HubError=tostring(result)end
end
