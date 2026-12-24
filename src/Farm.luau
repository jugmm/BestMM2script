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
