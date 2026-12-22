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
