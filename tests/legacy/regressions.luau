--!strict
local Core=require('../../src/monitor/DetectorCore')
local Adapter=require('../../src/monitor/DetectorAdapter')
local Probe=require('../../src/monitor/WallProbe')
local Ledger=require('../../src/monitor/CurrencyLedger')
local Resolver=require('../../src/monitor/MapResolver')
local Regression={}
function Regression.run(t: any)
    local test,check,equal=t.test,t.check,t.equal
    local V,object=t.vector,t.object
    local function wallFixture(): any
        local f:any={now=0,rays=0,budget=800,mode='solid',results={}}
        f.map=object('Arena','Model')
        f.wall=object('Wall','Part'); f.wall.Parent=f.map; f.wall.Anchored=true; f.wall.CanCollide=true; f.wall.Size=V(2,20,20)
        local cf:any={}
        function cf:PointToObjectSpace(v: any) return V(v.X,v.Y-3,v.Z) end
        function cf:VectorToObjectSpace(v: any) return v end
        f.wall.CFrame=cf
        function f:ray(origin: any,direction: any): any
            self.rays+=1
            if self.rays>self.budget then return nil,'budget' end
            if self.mode=='missing' or direction.X==0 then return nil end
            -- Independent slab intersection, with origins inside the solid excluded.
            if math.abs(origin.X)<1 then return nil end
            local plane=direction.X>0 and -1 or 1
            local fraction=(plane-origin.X)/direction.X
            if fraction<0 or fraction>1 then return nil end
            local y,z=origin.Y+direction.Y*fraction,origin.Z+direction.Z*fraction
            if math.abs(y-3)>10 or math.abs(z)>10 then return nil end
            if self.mode=='hole' and math.abs(y-3)<0.1 then return nil end
            return {Instance=self.wall,Position=V(plane,y,z),Normal=self.mode=='floor' and V(0,1,0) or V(direction.X>0 and -1 or 1,0,0),Distance=direction.Magnitude*fraction}
        end
        f.adapter={map=f.map,host={clock=function() return f.now end,vector=V}}
        function f.adapter:_ray(origin: any,direction: any): any return f:ray(origin,direction) end
        f.probe=Probe.new(f.adapter)
        function f:step(x: number,z: number?,dt: number?): any
            self.now+=(dt or .25)
            local result=self.probe:sample(2,1,{Position=V(x,3,z or 0)},true,'ordinary')
            table.insert(self.results,result)
            return result
        end
        function f:approach(z: number?) for _,x in ipairs({-20,-15,-10,-5,0,5}) do self:step(x,z) end end
        return f
    end
    test('W01','reciprocal barrier with coherent continuation produces one witness',function() local f=wallFixture(); f:approach(); equal(f:step(10).quality,'verified-crossing'); equal(f.probe.accepted,1) end)
    test('W02','a corner-turn chord is rejected by next-pose continuation',function() local f=wallFixture(); f:approach(); equal(f:step(5,5).quality,'verified-clear'); equal(f.probe.accepted,0) end)
    test('W03','sample gap invalidates pending wall proof',function() local f=wallFixture(); f:approach(); equal(f:step(10,0,1).quality,'unknown'); equal(f.probe.accepted,0) end)
    test('W04','dynamic barrier changes invalidate pending proof',function() local f=wallFixture(); f:approach(); f.wall.CFrame={}; f:step(10); equal(f.probe.accepted,0) end)
    test('W05','door ancestry is excluded',function() local f=wallFixture(); f.wall.Name='SecurityDoor'; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W06','noncollidable parts are excluded',function() local f=wallFixture(); f.wall.CanCollide=false; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W07','unanchored moving geometry is excluded',function() local f=wallFixture(); f.wall.Anchored=false; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W08','edge grazes do not become solid-wall evidence',function() local f=wallFixture(); f:approach(9.8); f:step(10,9.8); equal(f.probe.accepted,0) end)
    test('W09','one missing reciprocal body ray leaves the result unresolved',function() local f=wallFixture(); f.mode='hole'; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W10','an upward floor normal is not a vertical wall',function() local f=wallFixture(); f.mode='floor'; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W11','no hit is never interpreted as clipping',function() local f=wallFixture(); f.mode='missing'; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W12','budget exhaustion produces uncertainty',function() local f=wallFixture(); f.budget=1; f:approach(); f:step(10); equal(f.probe.accepted,0) end)
    test('W13','root observed inside a wall needs a complete passage',function() local f=wallFixture(); for _,x in ipairs({-20,-15,-10,-5,0}) do f:step(x) end equal(f.probe.accepted,0) end)
    test('W14','map reset discards pending wall witnesses',function() local f=wallFixture(); f:approach(); f.probe:reset(); f:step(10); equal(f.probe.accepted,0) end)
    local function pattern(_id: number,now: number): any
        local event=now%4==0
        return {geometry=t.ground,wall=event and {quality='verified-crossing',serial=now*4,key=1} or {quality='verified-clear'}}
    end
    test('W15','repeated independent crossings at ordinary speed reach review and decision',function() local h=t.harness(); t.feed(h,40,pattern); local d=h.core:decision(h.now); check(d~=nil); equal(d.subjects[1].family,'wall crossing') end)
    test('W16','duplicate crossing identifiers cannot manufacture repeated witnesses',function() local h=t.harness(); t.feed(h,40,{wall={quality='verified-crossing',serial=1,key=1}}); equal(h.core:decision(h.now),nil) end)
    test('W17','isolated crossing does not trigger a hop',function() local h=t.harness(); t.feed(h,6); t.step(h,{wall={quality='verified-crossing',serial=1,key=1}}); t.feed(h,20,{wall={quality='verified-clear'}}); equal(h.core:decision(h.now),nil) end)
    test('W18','old wall history cannot renew action freshness',function() local h=t.harness(); t.feed(h,40,pattern); t.feed(h,2,{wall={quality='verified-clear'}}); equal(h.core:decision(h.now),nil) end)
    test('W19','steady geometric under-map evidence survives airborne state',function() local h=t.harness(); t.feed(h,30,{context='airborne',geometry=t.under}); check(h.core:decision(h.now)~=nil) end)
    test('W20','fast vertical falling remains unqualified',function() local h=t.harness(); t.feed(h,30,function(_id: number,now: number) return {context='airborne',geometry=t.under,position={x=now*21,y=-now*40,z=0}} end); equal(h.core:decision(h.now),nil) end)
    test('W21','actual probe plus adapter plus reducer recognize repeated wall tween traces',function()
        local e=t.engine('ground'); e.adapter:Destroy()
        local f=wallFixture()
        e.core=Core.new(); e.host.wallProbe=Probe; e.host.mapResolver=Resolver
        local base=e.map:FindFirstChild('Base'); f.wall.Parent=e.map; table.insert(base.children,f.wall)
        function e.world:Raycast(origin: any,direction: any,_params: any)
            if math.abs(direction.X)>0.01 then return f:ray(origin,direction) end
            if direction.Y<0 then return {Instance=f.wall,Position=V(origin.X,0,origin.Z),Normal=V(0,1,0),Distance=origin.Y} end
            return nil
        end
        e.adapter=Adapter.new(e.core,e.host)
        local reachedDecision=false
        for tick=1,180 do
            e.now+=.25; f.now=e.now; f.rays=0
            local phase=(tick-1)%16
            local x=phase<=8 and -20+phase*5 or 20-(phase-8)*5
            e.root.Position=V(x,3,0)
            e.adapter:sample()
            if e.core:decision(e.now) then reachedDecision=true end
        end
        check(e.adapter.walls.accepted>=4,'expected multiple complete wall passages')
        check(e.core:view(2).wallCrossings>=3)
        check(reachedDecision,'wall witnesses must reach a real reducer decision')
        check(#e.core.history>0)
        e.adapter:Destroy()
    end)
    local function ledger(): any
        local stats={Coin=0,SnowToken=0,cycleGain={Coin=0,SnowToken=0}}
        return Ledger.new(stats,function() return 100 end),stats
    end
    test('C01','mid-round attachment establishes baseline rather than inventing past gains',function() local l,s=ledger(); l:hud('SnowToken','25',true); l:receipt('SnowToken',26,50); equal(s.SnowToken,1) end)
    test('C02','first receipt of new round counts even before HUD resets',function() local l,s=ledger(); l:hud('SnowToken','50',true); l:startRound(); l:receipt('SnowToken',1,50); equal(s.SnowToken,1) end)
    test('C03','hidden HUD does not discard an authoritative receipt',function() local l,s=ledger(); l:hud('SnowToken','0',false); l:receipt('SnowToken',5,50); equal(s.SnowToken,5) end)
    test('C04','HUD callback then identical receipt counts once',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:hud('SnowToken','1',true); l:receipt('SnowToken',1,50); equal(s.SnowToken,1) end)
    test('C05','receipt then identical HUD callback counts once',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:receipt('SnowToken',1,50); l:hud('SnowToken','1',true); equal(s.SnowToken,1) end)
    test('C06','rebuilding the widget at the same value retains cursor',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:hud('SnowToken','10',true); l:hud('SnowToken','10',true); equal(s.SnowToken,10) end)
    test('C07','HUD decrease and rebound cannot replay the same round gains',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:hud('SnowToken','10',true); l:hud('SnowToken','0',true); l:hud('SnowToken','10',true); equal(s.SnowToken,10) end)
    test('C08','cumulative batches count exact deltas',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:receipt('SnowToken',7,50); l:receipt('SnowToken',12,50); equal(s.SnowToken,12); equal(s.cycleGain.SnowToken,12) end)
    test('C09','duplicate or older receipts add nothing',function() local l,s=ledger(); l:hud('SnowToken','0',true); for _,n in ipairs({5,5,3,5,6}) do l:receipt('SnowToken',n,50) end equal(s.SnowToken,6) end)
    test('C10','currencies retain independent cursors',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:hud('Coin','0',true); l:receipt('SnowToken',3,50); l:receipt('Coin',7,50); equal(s.SnowToken,3); equal(s.Coin,7) end)
    test('C11','malformed, negative, fractional, infinite, over-cap receipts are rejected',function() local l,s=ledger(); l:hud('SnowToken','0',true); for _,n in ipairs({-1,1.5,math.huge,0/0,51}) do l:receipt('SnowToken',n,50) end l:receipt('Other',5,50); equal(s.SnowToken,0) end)
    test('C12','stale pre-round HUD value cannot inflate a new server count',function() local l,s=ledger(); l:hud('SnowToken','50',true); l:startRound(); l:hud('SnowToken','50',true); l:receipt('SnowToken',1,50); l:hud('SnowToken','50',true); equal(s.SnowToken,1) end)
    test('C13','new-round reset permits the next full bag to count once',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:receipt('SnowToken',50,50); l:startRound(); l:receipt('SnowToken',50,50); equal(s.SnowToken,100) end)
    test('C14','hot-reload cursor restores without replaying collected coins',function() local l,s=ledger(); l:hud('SnowToken','0',true); l:receipt('SnowToken',10,50); local n=Ledger.new(s,function()return 101 end); n:restore(l:export()); n:receipt('SnowToken',11,50); equal(s.SnowToken,11) end)
    test('C15','counter snapshots cannot mutate live cursors',function() local l,s=ledger(); l:hud('SnowToken','0',true); local snap=l:snapshot(); snap.rows.SnowToken.high=100; l:receipt('SnowToken',1,50); equal(s.SnowToken,1) end)
    test('C16','strict HUD number parser validates grouping',function() equal(Ledger.parse('1,234'),1234); equal(Ledger.parse('1,2,3'),nil); equal(Ledger.parse('50 / 50'),nil); equal(Ledger.parse('NaN'),nil) end)
    test('C17','inactive currency display does not create gains',function() local l,s=ledger(); l:hud('Coin','0',false); l:started({SnowToken={CollectionLimit=50}}); l:hud('Coin','10',true); equal(s.Coin,0) end)
    test('C18','destroyed ledger ignores further receipts',function() local l,s=ledger(); l:hud('Coin','0',true); l:Destroy(); l:receipt('Coin',10,50); equal(s.Coin,0) end)
    local function mapWorld(geometryName: string?,hasBin: boolean?): (any,any,any)
        local geometry=object(geometryName or 'Base','Model')
        local children={object('Spawns','Folder'),geometry}
        if hasBin then table.insert(children,object('CoinContainer','Model')) end
        local map=object('SkiVillage_RegularMode','Model',children)
        return object('Workspace','Workspace',{object('Lobby','Model',{object('Spawns','Model')}),map}),map,geometry
    end
    test('M01','event Map container is recognized without Base',function() local w,m,g=mapWorld('Map',true); local map,geo=Resolver.resolve(w); equal(map,m); equal(geo,g) end)
    test('M02','loaded map remains recognized without CoinContainer',function() local w,m=mapWorld('Base',false); local map,_,bin,n=Resolver.resolve(w); equal(map,m); equal(bin,nil); equal(n,1) end)
    test('M03','empty pickup container does not end round context',function() local w,m=mapWorld('Base',true); equal(Resolver.resolve(w),m) end)
    test('M04','Lobby is excluded from active-map candidates',function() local w=object('Workspace','Workspace',{object('Lobby','Model',{object('Spawns','Model'),object('Base','Model')})}); equal(Resolver.resolve(w),nil) end)
    test('M05','ambiguous loaded maps remain unresolved',function() local w=mapWorld('Base',true); table.insert(w.children,object('Second','Model',{object('Spawns','Model')})); local map,_,_,n=Resolver.resolve(w); equal(map,nil); equal(n,2) end)
    test('M06','map disappears only when its structural instance is removed',function() local w,m=mapWorld('Map',true); equal(Resolver.resolve(w),m); w.children={}; equal(Resolver.resolve(w),nil) end)
    local function bindingFixture(withRoundSignal: boolean): any
        local f:any={now=100,world={map=nil},events={},stats={Coin=0,SnowToken=0,cycles={}},connections={}}
        local gameplay=object('Gameplay','Folder')
        for _,name in ipairs({'RoundStart','CoinsStarted','CoinCollected'}) do
            if name~='RoundStart' or withRoundSignal then
                local listeners={}
                local sig:any={}
                function sig:Connect(fn: any)
                    local connection:any={Connected=true,fn=fn}
                    function connection:Disconnect() self.Connected=false end
                    table.insert(listeners,connection);table.insert(f.connections,connection)
                    return connection
                end
                function sig:Fire(...: any) for _,c in ipairs(listeners) do if c.Connected then c.fn(...) end end end
                local remote=object(name,'RemoteEvent');remote.OnClientEvent=sig;table.insert(gameplay.children,remote);f.events[name]=sig
            end
        end
        local replicated=object('ReplicatedStorage','Folder',{object('Remotes','Folder',{gameplay})})
        local host:any={stats=f.stats,state={},running=true,VALIDATION=true,env={},workspace=f.world,me=object('Me','Player'),
            CurrencyLedger=Ledger,CONFIG={RateCycles=15},os={clock=function()return f.now end,time=function()return f.now end},
            game={GetService=function()return replicated end},currentCap=function()return nil end,saveSession=function()end,
            MapResolver={resolve=function(w: any)return w.map,w.map,nil,w.map and 1 or 0 end}}
        host.descend=function(root: any,...: string)
            for i=1,select('#',...) do root=root and root:FindFirstChild(select(i,...)) end
            return root
        end
        f.binding=require('./session-binding-fixture')(host);f.host=host
        f.binding.trackRound()
        return f
    end
    test('S01','map loading before a real RoundStart cannot create a duplicate cycle',function()
        local f=bindingFixture(true);f.now=130;f.world.map={};f.binding.trackRound();equal(f.stats.cycleStart,nil)
        f.now=135;f.events.RoundStart:Fire();equal(f.stats.cycleStart,135);equal(f.host.state.GetCoinSnapshot().round,1)
        f.now=250;f.events.RoundStart:Fire();equal(#f.stats.cycles,1);equal(f.stats.cycles[1].d,115);f.binding.stop()
    end)
    test('S02','structural round fallback works when the event is unavailable',function()
        local f=bindingFixture(false);f.now=130;f.world.map={};f.binding.trackRound();equal(f.stats.cycleStart,130);equal(f.host.state.GetCoinSnapshot().round,1);f.binding.stop()
    end)
    test('S03','actual binding deduplicates cumulative server receipts with no HUD present',function()
        local f=bindingFixture(true);f.events.RoundStart:Fire();f.events.CoinsStarted:Fire({SnowToken={CollectionLimit=50}})
        for _,n in ipairs({1,1,2}) do f.events.CoinCollected:Fire('SnowToken',n,50) end
        equal(f.stats.SnowToken,2);equal(f.stats.cycleGain.SnowToken,2);f.binding.stop()
    end)
    test('S04','actual counter binding disconnects every owned remote listener',function()
        local f=bindingFixture(true);f.events.RoundStart:Fire();f.binding.stop();for _,c in ipairs(f.connections)do equal(c.Connected,false)end
        f.events.CoinCollected:Fire('SnowToken',2,50);equal(f.stats.SnowToken,0)
    end)

    -- Teleport farming: out-and-back relocations around one fixed spot.
    local function trips(period: number,dests: {any},dwell: number?,homeStep: number?): any
        local excursion=dwell or 0.5
        return function(_id: number,now: number): any
            local cycle=math.floor(now/period)
            local phase=now-cycle*period
            local home={x=(homeStep or 0)*cycle,y=0,z=0}
            local away=dests[cycle%#dests+1]
            if phase>=period*0.375 and phase<period*0.375+excursion then return {position=away} end
            return {position=home}
        end
    end
    local FOUR={{x=40,y=0,z=0},{x=0,y=0,z=45},{x=-50,y=0,z=0},{x=0,y=0,z=-55}}
    test('T01','teleport farming around one home is confirmed',function()
        local h=t.harness() t.feed(h,45,trips(2,FOUR))
        check(h.core:decision(h.now)~=nil,'expected a confirmed teleport-farming decision')
        equal(h.core:view(1).family,'teleport farming')
    end)
    test('T02','one destination only is not convicted',function()
        local h=t.harness() t.feed(h,45,trips(2,{FOUR[1]})) equal(h.core:decision(h.now),nil)
    end)
    test('T03','two destinations are not enough',function()
        local h=t.harness() t.feed(h,45,trips(2,{FOUR[1],FOUR[2]})) equal(h.core:decision(h.now),nil)
    end)
    test('T04','three trips and then idling is never convicted',function()
        local h=t.harness() t.feed(h,6,trips(2,FOUR)) t.feed(h,40,{position={x=0,y=0,z=0}}) equal(h.core:decision(h.now),nil)
    end)
    test('T05','long stays at the destination are not trips',function()
        local h=t.harness() t.feed(h,60,trips(10,FOUR,4)) equal(h.core:decision(h.now),nil)
    end)
    test('T06','a drifting home is not one fixed spot',function()
        local h=t.harness() t.feed(h,45,trips(2,FOUR,0.5,30)) equal(h.core:decision(h.now),nil)
    end)
    test('T07','large vertical relocations do not hide the pattern',function()
        local tall={{x=40,y=14,z=0},{x=0,y=-12,z=45},{x=-50,y=16,z=0},{x=0,y=-14,z=-55}}
        local h=t.harness() t.feed(h,45,trips(2,tall))
        check(h.core:decision(h.now)~=nil,'expected a decision despite impulse-sized vertical speed')
    end)
    test('T08','normal walking afterwards clears the finding',function()
        local h=t.harness() t.feed(h,45,trips(2,FOUR)) check(h.core:decision(h.now)~=nil)
        t.feed(h,30,{geometry=t.ground})
        equal(h.core:decision(h.now),nil)
        equal(h.core:view(1).family,nil)
    end)
    test('T09','teleporters used by another player do not leak into a new character',function()
        local h=t.harness() t.feed(h,30,trips(2,FOUR)) h.char=2 t.feed(h,6,{geometry=t.ground}) equal(h.core:decision(h.now),nil)
    end)
end
return Regression
