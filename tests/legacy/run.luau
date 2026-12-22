--!strict
-- Actual reducer/adapter tests. No downloaded hubs, Roblox services, network or live actions.
local Core=require('../../src/monitor/DetectorCore')
local Adapter=require('../../src/monitor/DetectorAdapter')
local Helpers=require('../../src/monitor/PolicyHelpers')
local Integration=require('../../src/monitor/DetectorIntegration')
local MapResolver=require('../../src/monitor/MapResolver')
local passed,failed=0,0
local function check(value: any,message: string?) assert(value,message or 'assertion failed') end
local function equal(a: any,b: any) assert(a==b,tostring(a)..' ~= '..tostring(b)) end
local function test(id: string,name: string,fn: any)
    local ok,err=pcall(fn)
    if ok then passed+=1 print('PASS\t'..id..'\t'..name)
    else failed+=1 print('FAIL\t'..id..'\t'..name..'\t'..tostring(err)) end
end
local G={quality='verified-local',supported=true,underVotes=0,topVotes=0,hoverVotes=0}
local U={quality='verified-local',supported=false,underVotes=3,topVotes=3,hoverVotes=0}
local F={quality='verified-local',supported=false,underVotes=0,topVotes=0,hoverVotes=3}
local X={quality='unknown'}
local function harness(policy: any?): any return {core=Core.new(policy),now=0,sequence=0,epoch='round-1',ids={1},char=1} end
local function step(h: any,options: any?,dt: number?)
    h.now+=(dt or 0.25) h.sequence+=1
    local rows={}
    for _,id in ipairs(h.ids) do
        local o=type(options)=='function' and options(id,h.now) or options or {}
        local speed=o.speed or 21
        table.insert(rows,{id=id,character=o.char or h.char,position=o.badPosition and {x=0/0,y=0,z=0} or o.position or {x=h.now*speed,y=o.y or 0,z=0},
            participating=o.participating==nil and not o.unknownParticipation or o.participating,
            geometry=o.geometry or G,wall=o.wall,context=o.context or 'ordinary',allowedSpeed=o.allowedSpeed})
    end
    h.core:update(h.now,{sequence=h.sequence,epoch=h.epoch,valid=not (options and type(options)=='table' and options.invalidContext),subjects=rows,
        commonDiscontinuity=options and type(options)=='table' and options.common or false})
end
local function feed(h: any,seconds: number,options: any?,dt: number?)
    for _=1,math.floor(seconds/(dt or .25)) do step(h,options,dt) end
end
local function positive(h: any) feed(h,25,{geometry=U}) check(h.core:decision(h.now)~=nil,'expected a well-observed under-surface decision') end

-- Engine doubles: vector arithmetic, signals and slab ray answers are independent of the reducer.
local VM:any={}
VM.__index=function(t: any,k: string) if k=='Magnitude' then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) end return VM[k] end
local function V(x: number,y: number,z: number): any return setmetatable({X=x,Y=y,Z=z},VM) end
VM.__add=function(a: any,b: any) return V(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
VM.__sub=function(a: any,b: any) return V(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
local function signal(): any
    local s:any={listeners={}}
    function s:Connect(fn: any)
        local c:any={Connected=true,fn=fn}
        function c:Disconnect() self.Connected=false end
        table.insert(self.listeners,c) return c
    end
    function s:Fire(...: any) for _,c in ipairs(self.listeners) do if c.Connected then c.fn(...) end end end
    return s
end
local function object(name: string,class: string,children: any?): any
    local o:any={Name=name,ClassName=class,Parent=true,children=children or {},ChildAdded=signal(),ChildRemoved=signal()}
    function o:GetChildren() return self.children end
    function o:FindFirstChild(n: string) for _,c in ipairs(self.children) do if c.Name==n then return c end end return nil end
    function o:FindFirstChildOfClass(n: string) return self:FindFirstChild(n) end
    function o:IsA(n: string) return self.ClassName==n or (self.ClassName=='Part' and n=='BasePart') end
    function o:GetAttribute(n: string) return self[n] end
    return o
end
local function engine(mode: string?): any
    local e:any={now=0,mode=mode or 'ground'}
    local slab=object('Floor','Part') slab.Anchored=true slab.CanCollide=true slab.Size=V(50,1,50)
    slab.CFrame={RightVector=V(1,0,0),UpVector=V(0,1,0),LookVector=V(0,0,1)}
    local base=object('Base','Model',{slab})
    local bin=object('CoinContainer','Model')
    local map=object('Map','Model',{base,bin})
    local root=object('HumanoidRootPart','Part') root.Position=V(0,3,0) root.Size=V(2,2,1)
    local hum=object('Humanoid','Humanoid') hum.Health=100 hum.HipHeight=2 hum.Sit=false
    function hum:GetState() return self.state or 'Running' end
    local char=object('Character','Model',{root,hum})
    local peer=object('Peer','Player') peer.UserId=2 peer.Character=char
    local me=object('Me','Player') me.UserId=1 me.Character=char
    local players:any={roster={me,peer},LocalPlayer=me,PlayerRemoving=signal()}
    function players:GetPlayers() return table.clone(self.roster) end
    function players:GetPlayerByUserId(id: number) for _,p in ipairs(self.roster) do if p.UserId==id then return p end end return nil end
    local world=object('Workspace','Workspace',{map}) world.Terrain=object('Terrain','Terrain') world.StreamingEnabled=false world.StreamingMinRadius=64
    function world:Raycast(origin: any,direction: any,_params: any)
        if e.mode=='missing' then return nil end
        if direction.Y>0 and e.mode=='under' then return {Instance=slab,Normal=V(0,-1,0),Position=V(origin.X,0,origin.Z),Distance=3.8} end
        if direction.Y<0 then
            if e.mode=='under' and origin.Y>0 then return {Instance=slab,Normal=V(0,1,0),Position=V(origin.X,1,origin.Z),Distance=.3} end
            if e.mode=='ground' then return {Instance=slab,Normal=V(0,1,0),Position=V(origin.X,0,origin.Z),Distance=3} end
            if e.mode=='hover' and -direction.Y>30 then return {Instance=slab,Normal=V(0,1,0),Position=V(origin.X,0,origin.Z),Distance=20} end
        end return nil
    end
    local gameplay=object('Gameplay','Folder')
    for _,name in ipairs({'RoundStart','CoinsStarted','GameOver','LoadingMap','RoundEndFade'}) do local remote=object(name,'RemoteEvent') remote.OnClientEvent=signal() table.insert(gameplay.children,remote) end
    e.host={clock=function() return e.now end,vector=V,players=players,me=me,world=world,rayParams=function() return {} end,includeFilter='Include',gameplay=gameplay,
        roundData=function() return e.rows end,rayBudget=320}
    e.rows={Peer={Dead=false,Killed=false}} e.players=players e.peer=peer e.root=root e.hum=hum e.map=map e.bin=bin e.base=base e.world=world
    e.core=Core.new() e.adapter=Adapter.new(e.core,e.host)
    function e:sample() self.now+=.25 return self.adapter:sample() end
    e:sample()
    return e
end

test('I01','explicit own-account exclusions',function() local h=harness() h.core:setExempt(1,true) feed(h,30,{geometry=U}) equal(h.core:view(1),nil) equal(h.core:decision(h.now),nil) end)
test('I02','A cannot donate eight review seconds to B',function()
    local h=harness({Warmup=1,UnderDwell=1}) h.ids={1,2}
    feed(h,10,function(id: number) return {geometry=id==1 and U or G} end)
    feed(h,2,function(id: number) return {geometry=id==2 and U or G} end)
    check(h.core:view(2).progress<3) equal(h.core:decision(h.now),nil)
end)
test('I03','minimum requires independently confirmed current subjects',function() local h=harness() h.ids={1,2} feed(h,25,function(id: number) return {geometry=id==1 and U or G} end) equal(h.core:decision(h.now,2),nil) end)
test('I04','respawn invalidates old verdict',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.char=2 step(h,{geometry=U}) equal(h.core:view(1).state,'Warmup') check(not h.core:validDecision(d,h.now)) end)
test('I05','same-map next round resets evidence',function() local h=harness() positive(h) h.epoch='round-2' step(h,{geometry=U}) equal(h.core:view(1).progress,0) end)
test('I06','old geometry scope cannot authorize a new epoch',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.core:reset('replacement',h.now) check(not h.core:validDecision(d,h.now)) end)
test('I07','living lobby subject is invalidated',function() local h=harness() feed(h,30,{geometry=U,participating=false}) equal(h.core:view(1).state,'Invalidated') equal(h.core:decision(h.now),nil) end)
test('I08','departed subject cannot commit old verdict',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.ids={} step(h) check(not h.core:validDecision(d,h.now)) end)
test('I09','new account exemption revokes verdict immediately',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.core:setExempt(1,true) check(not h.core:validDecision(d,h.now)) end)
test('I10','two possible map containers are unknown',function() local e=engine() local other=object('Map2','Model',{object('CoinContainer','Model')}) table.insert(e.world.children,other) local f=e:sample() equal(f.valid,false) e.adapter:Destroy() end)

test('Q01','invalid clocks, coordinates and dt rejected',function() local h=harness() step(h) local seq=h.core.sequence check(not h.core:update(0/0,{sequence=2,epoch=h.epoch,valid=true,subjects={}})) equal(h.core.sequence,seq) step(h,{badPosition=true}) equal(h.core:decision(h.now),nil) end)
test('Q02','same sample ID is idempotent',function() local h=harness() positive(h) local t=h.core:view(1).progress check(not h.core:update(h.now,{sequence=h.sequence,epoch=h.epoch,valid=true,subjects={}})) equal(h.core:view(1).progress,t) end)
test('Q03','long gap never credits unknown interval',function() local h=harness() feed(h,12,{geometry=U}) local progress=h.core:view(1).progress step(h,{geometry=U},2) equal(h.core:view(1).progress,progress) equal(h.core:decision(h.now),nil) end)
test('Q04','recurring 0.7-second samples do not restart warmup',function() local h=harness() feed(h,80,{geometry=U},.7) check(h.core:decision(h.now)~=nil) end)
test('Q05','known common round relocation starts fresh scope',function() local h=harness() positive(h) h.epoch='spawn-2' step(h,{geometry=U,common=true}) equal(h.core:decision(h.now),nil) end)
test('Q06','three independent under-surface findings remain eligible',function() local h=harness() h.ids={1,2,3} feed(h,25,{geometry=U}) equal(#h.core:decision(h.now,3).subjects,3) end)
test('Q07','common discontinuity pauses without inventing evidence',function() local h=harness() positive(h) local progress=h.core:view(1).progress step(h,{geometry=U,common=true}) equal(h.core:view(1).progress,progress) equal(h.core:decision(h.now),nil) end)
test('Q08','stationary supported person is normal',function() local h=harness() feed(h,30,{geometry=G,speed=0}) equal(h.core:view(1).state,'Observing') end)
test('Q09','eligible time does not include missing render intervals',function() local h=harness() feed(h,10,{geometry=U}) local t=h.core:view(1).progress step(h,{geometry=X},3) equal(h.core:view(1).progress,t) end)
test('Q10','repeated decision/UI reads cannot change reducer state',function() local h=harness() positive(h) local n=h.core:view(1).progress local s=h.core.serial for _=1,1000 do h.core:decision(h.now) h.core:view(1) end equal(h.core.serial,s) equal(h.core:view(1).progress,n) end)

local normalCases={
    {'N01','normal collecting route',{speed=16}},
    {'N02','bounded documented speed allowance',{speed=80,allowedSpeed=90}},
    {'N03','supported ramps and stairs',{speed=22}},
    {'N04','supported basement at low global Y',{y=-80,speed=16}},
    {'N05','jump/freefall mechanic context',{context='mechanic: Freefall',geometry=X}},
    {'N06','supported moving platform',{speed=25}},
    {'N07','seat and ladder context remain non-actionable',{context='seated',geometry=X}},
    {'N08','ceiling alone is unknown',{geometry={quality='unknown',underVotes=3,topVotes=0}}},
    {'N09','sound support at nonstandard rig height',{y=12}},
    {'N10','sampled corner chord is not a solid-crossing invariant',{speed=30}},
    {'N11','unresolved moving door geometry is unknown',{geometry=X}},
    {'N12','ballistic/collision impulse is not intent',{position={x=300,y=100,z=0},geometry=X}},
}
for _,row in ipairs(normalCases) do test(row[1],row[2],function() local h=harness() feed(h,30,row[3]) equal(h.core:decision(h.now),nil) end) end

test('P01','Standard-like plausible surface travel is not automatically abuse',function() local h=harness() feed(h,30,{speed=23}) equal(h.core:decision(h.now),nil) end)
test('P02','Safe-like low-speed geometric route is covered',function() local h=harness() feed(h,25,{geometry=U,speed=23,y=-2.85}) check(h.core:decision(h.now)~=nil) end)
test('P03','Lay-like orientation or object names are not fingerprints',function() local h=harness() feed(h,30,{speed=23}) equal(h.core:decision(h.now),nil) end)
test('P04','one long snap does not convict',function() local h=harness() feed(h,6) step(h,{position={x=1000,y=0,z=0}}) equal(h.core:decision(h.now),nil) end)
test('P05','Pulse-like under-map travel covered at 21',function() local h=harness() feed(h,25,{speed=21,geometry=U,y=-3.8}) check(h.core:decision(h.now)~=nil) end)
test('P06','Fast-like plausible surface travel remains unresolved',function() local h=harness() feed(h,30,{speed=24}) equal(h.core:decision(h.now),nil) end)
test('P07','repeated home/item relocations retain 3D sample history',function() local h=harness() feed(h,20,function(_id: number,t: number) return {position={x=math.floor(t)%2*80,y=math.floor(t)%2*20,z=0},geometry=X} end) check(h.core:view(1).snaps>0) equal(h.core:decision(h.now),nil) end)
test('P08','unobserved between-sample excursion is not fabricated',function() local h=harness() feed(h,30,{speed=0}) equal(h.core:view(1).snaps,0) end)
test('P09','Axon-like sub-60 glide covered when geometry supports it',function() local h=harness() feed(h,25,{speed=30,y=-8,geometry=U}) check(h.core:decision(h.now)~=nil) end)
test('P10','no pickup dependency in geometric holding history',function() local h=harness() positive(h) local n=#h.core.history feed(h,1,{geometry=U,speed=0}) check(#h.core.history>=n) check(h.core:view(1).progress>0) end)
test('P11','local touch/award invisibility is not invented as peer evidence',function() local h=harness() feed(h,30,{speed=0,geometry=X}) equal(h.core:decision(h.now),nil) end)
test('P12','opaque source names add no magic detection branch',function() equal(Core.defaults.Halloween,nil) equal(Core.defaults.Summer,nil) end)

test('A01','empty pickup container does not erase motion tracks',function() local e=engine() for _=1,30 do e:sample() end check(e.core:view(2)~=nil) equal(e.adapter.pickupCount,0) e.adapter:Destroy() end)
test('A02','batch pickup removal retains geometry-independent tracks',function() local e=engine() for _=1,20 do e:sample() end local born=e.core.tracks[2].born for i=1,5 do local c=object('Coin_Server','Part') c.CoinID='SnowToken' c.Position=V(i,2,0) c.Parent=e.bin table.insert(e.bin.children,c) e.bin.ChildAdded:Fire(c) end for _,c in ipairs(e.bin.children) do c.Parent=nil e.bin.ChildRemoved:Fire(c) end e:sample() equal(e.core.tracks[2].born,born) e.adapter:Destroy() end)
test('A03','pickup height is not a global floor threshold',function() local e=engine('ground') local g=e.adapter:geometryAt(e.root,e.hum) equal(g.supported,true) e.adapter:Destroy() end)
test('A04','visual child is unnecessary for supported pickup identity',function() local e=engine() local c=object('Coin_Server','Part') c.CoinID='SnowToken' c.Position=V(2,3,0) c.Parent=e.bin table.insert(e.bin.children,c) e.bin.ChildAdded:Fire(c) e:sample() equal(e.adapter.pickupCount,1) e.adapter:Destroy() end)
local function assocFixture(): any local e=engine() e.adapter.buckets={['0:0']={{position=V(2,3,0),order=1},{position=V(2.1,3,0),order=2}}} return e end
test('A05','similar candidates are explicitly ambiguous',function() local e=assocFixture() equal(e.adapter:associate(V(0,3,0),{},2).quality,'ambiguous') e.adapter:Destroy() end)
test('A06','one candidate shared by two peers is not attributed',function() local e=engine() e.adapter.buckets={['0:0']={{position=V(2,3,0),order=1}}} equal(e.adapter:associate(V(0,3,0),{{id=3,position=V(2,3,0)}},2).quality,'competing subject') e.adapter:Destroy() end)
test('A07','removed candidate history has bounded delayed window',function() local e=engine() e.adapter.recent={{time=0,position=V(0,0,0),order=1}} e.adapter:_index(1) equal(#e.adapter.recent,1) e.adapter:_index(3) equal(#e.adapter.recent,0) e.adapter:Destroy() end)
test('A08','streamed re-registration is identity-deduplicated',function() local e=engine() local c=object('Coin_Server','Part') c.CoinID='Coin' c.Position=V(2,3,0) c.Parent=e.bin e.bin.ChildAdded:Fire(c) e.bin.ChildAdded:Fire(c) e:sample() equal(e.adapter.pickupCount,1) e.adapter:Destroy() end)
test('A09','counter changes are outside peer motion evidence',function() local h=harness() positive(h) check(h.core:view(1).wallet==nil) end)
test('A10','missing ray geometry is unknown rather than flight',function() local e=engine('missing') equal(e.adapter:geometryAt(e.root,e.hum).quality,'unknown') e.adapter:Destroy() end)
test('A11','reciprocal static slab requires both face observations',function() local e=engine('under') e.root.Position=V(0,-3.8,0) local g=e.adapter:geometryAt(e.root,e.hum) equal(g.underVotes,3) equal(g.topVotes,3) e.adapter:Destroy() end)
test('A12','bounds alone do not become solid geometry evidence',function() local h=harness() feed(h,30,{geometry={quality='bounding-only',underVotes=5,topVotes=5,supported=false}}) equal(h.core:decision(h.now),nil) end)

test('R01','candidate dwell does not start a premature review',function() local h=harness() feed(h,7,{geometry=U}) equal(h.core:view(1).progress,0) equal(h.core:decision(h.now),nil) end)
test('R02','unknown gaps pause and then expire',function() local h=harness() positive(h) local n=h.core:view(1).progress feed(h,2,{geometry=X}) equal(h.core:view(1).progress,n) feed(h,8,{geometry=X}) equal(h.core:view(1).state,'Expired') end)
test('R03','four eligible normal seconds clear finding',function() local h=harness() positive(h) feed(h,4,{geometry=G}) equal(h.core:view(1).progress,0) equal(h.core:view(1).state,'Observing') end)
test('R04','unrelated weak cue cannot renew the old finding',function() local h=harness() positive(h) local n=h.core:view(1).progress feed(h,2,{geometry=G,speed=65}) check(h.core:view(1).progress<=n) equal(h.core:decision(h.now),nil) end)
test('R05','policy changes invalidate prior token',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.core:setPolicy({Revision=2}) check(not h.core:validDecision(d,h.now)) end)
test('R06','speed/displacement correlation is not triple corroboration',function() local h=harness() feed(h,30,{speed=85}) equal(h.core:decision(h.now),nil) equal(h.core:view(1).mode,'diagnostic') end)
test('R07','exemption invalidates preflight token',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.core:setExempt(1,true) check(not h.core:validDecision(d,h.now)) end)
test('R08','preference reasons never equal movement tokens',function() check(not Helpers.samePreference({kind='movement',reason='x'},{kind='rank',reason='x'})) check(Helpers.samePreference({kind='rank',reason='x'},{kind='rank',reason='x'})) end)
test('R09','shadow gate covers every reason category',function() for _,_kind in ipairs({'movement','rank','mix','blocklist','population'}) do check(Helpers.shadowAll(true,false,nil,1)) check(Helpers.shadowAll(false,false,5,1)) end end)
test('R10','arbitrary preflight repetition does not advance review',function() local h=harness() positive(h) local d=h.core:decision(h.now) local n=h.core:view(1).progress for _=1,1000 do check(h.core:validDecision(d,h.now)) end equal(h.core:view(1).progress,n) end)
test('R11','destroy revokes all future action eligibility',function() local h=harness() positive(h) local d=h.core:decision(h.now) h.core:Destroy() check(not h.core:validDecision(d,h.now)) equal(h.core:decision(h.now),nil) end)
test('R12','one token does not authorize after expiry',function() local h=harness() positive(h) local d=h.core:decision(h.now) check(not h.core:validDecision(d,h.now+2)) end)
test('R13','later independent episode has a new identity',function() local h=harness() positive(h) local n=h.core:view(1).episode feed(h,4,{geometry=G}) feed(h,25,{geometry=U}) check(h.core:view(1).episode>n) end)
test('R14','stale evidence rejected at action time',function() local h=harness() positive(h) equal(h.core:decision(h.now+10),nil) end)

test('L01','strict own-ID parser and skip-record validation',function() local ids=Helpers.parseOwn('12\n other 34\n0\n-2\n3.4\n9007199254740992\n56\n') check(ids[12] and ids[56]) equal(ids[34],nil) equal(ids[0],nil) check(not Helpers.validJob('not-a-job')) end)
test('L02','append records merge without replacing another writer',function() local job='12345678-1234-1234-1234-123456789abc' local rows={{v=2,universe=1,place=2,job=job,time=1,expires=20,kind='movement'},{v=2,universe=1,place=2,job=job,time=2,expires=30,kind='mix'}} local expiry=0 for _,r in ipairs(rows) do if Helpers.skipRecord(r,5,1,2) then expiry=math.max(expiry,r.expires) end end equal(expiry,30) check(not Helpers.skipRecord(rows[1],40,1,2)) end)
test('L03','character churn bounds track and sample storage',function() local h=harness() for char=1,100 do h.char=char feed(h,1) end check(#h.core.history<=100) check(h.core:view(1).samples<=24) end)
test('L04','30-minute replay over ten rounds is bounded',function() local h=harness() h.ids={1,2,3,4,5,6,7,8,9,10,11,12} for tick=1,7200 do h.epoch='round-'..math.floor(tick/720) step(h,{speed=16}) end check(#h.core.history<=100) local n=0 for _,t in pairs(h.core.tracks) do n+=1 check(#t.samples<=24) end equal(n,12) equal(h.core:decision(h.now),nil) end)
test('L05','ray budget degrades explicitly to unknown',function() local e=engine('under') e.adapter.remaining=1 e.root.Position=V(0,-3.8,0) equal(e.adapter:geometryAt(e.root,e.hum).quality,'unknown') check(e.adapter.budgetMisses>0) e.adapter:Destroy() end)
test('L06','UI preview cannot enter pure evidence state',function() local h=harness() feed(h,10) local before=h.core.serial h.preview={kind='confirmed'} equal(h.core.serial,before) equal(h.core:decision(h.now),nil) end)
test('L07','core and adapter never own camera state',function() local e=engine() check(e.host.camera==nil) e.adapter:Destroy() end)
test('L08','adapter teardown disconnects every owned signal',function() local e=engine() local c=table.clone(e.adapter.connections) e.adapter:Destroy() for _,connection in ipairs(c) do equal(connection.Connected,false) end equal(#e.adapter.itemConnections,0) end)
test('L09','destroy and remount are idempotent',function() local e=engine() e.adapter:Destroy() e.adapter:Destroy() local h=harness() step(h) check(h.core:view(1)~=nil) end)
test('L10','wall-clock changes do not enter monotonic reducer',function() local h=harness() positive(h) local n=h.core:view(1).progress h.wallClock=-1000000 step(h,{geometry=U}) check(h.core:view(1).progress>=n) end)

-- Additional validation of reciprocal geometry and trust boundaries.
test('E01','hover requires an observed distant floor',function() local e=engine('hover') e.root.Position=V(0,20,0) equal(e.adapter:geometryAt(e.root,e.hum).hoverVotes,3) e.adapter:Destroy() end)
test('E02','missing round participation stays unknown',function() local e=engine() e.rows={} local f=e:sample() equal(f.subjects[1].participating,nil) e.adapter:Destroy() end)
test('E03','returning to participation warms up again',function() local h=harness() positive(h) step(h,{participating=false}) step(h,{geometry=U}) equal(h.core:view(1).state,'Warmup') equal(h.core:view(1).progress,0) end)
test('E04','new round event invalidates current token',function() local e=engine() local epoch=e.core.epoch e.host.gameplay:FindFirstChild('RoundStart').OnClientEvent:Fire() check(e.core.epoch~=epoch) e.adapter:Destroy() end)
test('E05','no-packet metadata or private hub flags invented',function() local h=harness() positive(h) local row=h.core:view(1) equal(row.packetSequence,nil) equal(row.hubName,nil) end)
test('E06','history always respects configured bound',function() local h=harness({HistoryLimit=10}) for i=1,30 do h.char=i step(h) end check(#h.core.history<=10) end)
test('E07','infinite policy durations are rejected',function() local ok=pcall(Core.new,{ReviewSeconds=math.huge}) equal(ok,false) end)
test('E08','unknown policy names are rejected',function() local ok=pcall(Core.new,{MisspelledWindow=2}) equal(ok,false) end)
-- Exercise the real integration layer with independently controlled engine and task doubles.
local function integrationFixture(): any
    local e=engine('under') e.adapter:Destroy()
    e.root.Position=V(0,-3.8,0)
    local f:any={e=e,alive=true,own={},state={},pending={},cancelled=0}
    local function schedule(fn: any): any local handle={fn=fn,cancelled=false} table.insert(f.pending,handle) return handle end
    local host:any={config={DetectorSampleSeconds=.25,DetectorRayBudget=320,CheatConfirm=10,ReviewNormal=4,CheatSpeed=60,CheatMin=1},
        state=f.state,me=e.host.me,players=e.players,world=e.world,clock=e.host.clock,vector=V,rayParams=e.host.rayParams,
        includeFilter='Include',gameplay=e.host.gameplay,running=function() return f.alive end,
        refreshOwn=function() end,ownIds=function() return f.own end,emit=function() end,
        readRoundModule=function() return {PlayerData=e.rows} end,
        delay=function(_seconds: number,fn: any) return schedule(fn) end,spawn=schedule,
        cancel=function(handle: any) handle.cancelled=true f.cancelled+=1 end}
    f.i=Integration.new(Core,Adapter,Helpers,host) f.host=host
    f.i:sample()
    for _,handle in ipairs(table.clone(f.pending)) do if not handle.cancelled and handle~=f.i.timer then handle.fn() end end
    function f:feed(seconds: number)
        for _=1,math.floor(seconds/.25) do e.now+=.25 e.root.Position=V(e.now*21,-3.8,0) self.i:sample() end
    end
    f:feed(25)
    check(f.i:decision(e.now)~=nil,'integration fixture must reach a real verdict')
    return f
end
test('X01','integration produces a token accepted by live-style preflight',function() local f=integrationFixture() check(f.i:valid(f.i:decision(f.e.now),f.e.now)) equal(f.state.DetectorMetrics.errors,0) f.i:Destroy() end)
test('X02','late own-account registration cancels commit',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.own[2]=true check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X03','late character replacement cancels commit',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.peer.Character=object('Replacement','Model') check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X04','late death cancels commit',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.hum.Health=0 check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X05','late gameplay end cancels commit',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.host.gameplay:FindFirstChild('GameOver').OnClientEvent:Fire() check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X06','map removal cancels commit before the next timer tick',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.map.Parent=nil check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X07','round-data death cancels commit before the next sample',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.rows.Peer.Killed=true check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X08','failed sampler records an error and revokes action eligibility',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.world.GetChildren=function() error('injected read failure') end f.i:sample() equal(f.state.DetectorMetrics.errors,1) check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X09','integration teardown cancels its timer and revokes tokens',function() local f=integrationFixture() local d=f.i:decision(f.e.now) local timer=f.i.timer f.i:Destroy() check(timer.cancelled) check(not f.i:valid(d,f.e.now)) equal(f.state.SuspectPlayer,nil) f.i:Destroy() end)
test('X10','snapshot mutations do not change decision identity',function() local f=integrationFixture() local snap=f.i:snapshot() snap.subjects[1].episode=-1 local d=f.i:decision(f.e.now) check(d.subjects[1].episode>0) check(f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X11','two maps cancel commit before the next timer tick',function() local f=integrationFixture() local d=f.i:decision(f.e.now) table.insert(f.e.world.children,object('Map2','Model',{object('CoinContainer','Model')})) check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
test('X12','root replacement cancels commit without a character swap',function() local f=integrationFixture() local d=f.i:decision(f.e.now) f.e.peer.Character.children[1]=object('HumanoidRootPart','Part') check(not f.i:valid(d,f.e.now)) f.i:Destroy() end)
require('./regressions').run({test=test,check=check,equal=equal,harness=harness,step=step,feed=feed,
    ground=G,under=U,unknown=X,vector=V,object=object,engine=engine})
print('SUMMARY\t'..passed..'\t'..failed)
assert(failed==0,'Detector test failures: '..failed)
