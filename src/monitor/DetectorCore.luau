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
