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
