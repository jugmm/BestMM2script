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
