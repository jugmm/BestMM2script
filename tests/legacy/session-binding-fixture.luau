-- Generated from the actual application binding; no duplicated accounting logic.
return function(host)
    local function boot()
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

        return {trackRound=trackRound,stop=stopSession}
    end
    setfenv(boot,setmetatable(host,{__index=getfenv()}))
    return boot()
end
