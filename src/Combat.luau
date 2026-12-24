local Combat={}
function Combat.new(h,Scope)
 local self={cooldown=3.2,nextShot=0,nextThrow=0,nextMelee=0,targets={},history={},hooks={},effects=Scope.new()}
 local gui=h.scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubAim';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900001;gui.Parent=h.me:WaitForChild('PlayerGui')
 -- The aim circle and the target marker are Drawing objects, in the same style as the menu and the ESP.
 local DrawingLib=type(getgenv)=='function'and getgenv().Drawing or nil
 local drawn={}
 local function drawing(kind,props)
  if not DrawingLib or not DrawingLib.new then return nil end
  local ok,object=pcall(DrawingLib.new,kind);if not ok or not object then return nil end
  for key,value in pairs(props)do pcall(function()object[key]=value end)end
  drawn[#drawn+1]=object;return object
 end
 local BLACK=Color3.new(0,0,0)
 local fovBack=drawing('Circle',{NumSides=64,Thickness=3,Color=BLACK,Filled=false,Visible=false})
 local fovFill=drawing('Circle',{NumSides=64,Thickness=1,Filled=true,Visible=false})
 local fovRing=drawing('Circle',{NumSides=64,Thickness=1,Filled=false,Visible=false})
 local markerText=drawing('Text',{Text='TARGET',Size=13,Center=true,Outline=true,OutlineColor=BLACK,Font=2,Color=Color3.fromRGB(240,95,115),Visible=false})
 local markerRoot,fovOn,markerOn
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
  local part=h.values.AimPart=='Head'and char:FindFirstChild('Head')or root;local velocity=root.AssemblyLinearVelocity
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
 -- Tracers follow the game's own signals, so manual shots, auto shots and other players' shots all draw:
 -- WeaponService.GunFired(handle, origin, endPoint, hit) for bullets, the 'ThrowingKnife' tag for knives.
 local function anchorPoint(position)
  local part=Instance.new('Part');part.Name='MM2HubTracer';part.Anchored=true;part.CanCollide=false;part.CanQuery=false;part.CanTouch=false;part.Transparency=1;part.Size=Vector3.one*.2
  part.CFrame=CFrame.new(position);Instance.new('Attachment',part);part.Parent=h.world;return part
 end
 local function mineHandle(handle)
  local character=h.me.Character;return typeof(handle)=='Instance'and character~=nil and handle:IsDescendantOf(character)
 end
 local function startBeam(a,b)
  local v=h.values;local first,second=anchorPoint(a),anchorPoint(b)
  local beam=Instance.new('Beam');beam.Attachment0=first.Attachment;beam.Attachment1=second.Attachment;beam.FaceCamera=true;beam.LightEmission=1;beam.LightInfluence=0;beam.Segments=1
  beam.Color=ColorSequence.new(v.TracerColor);beam.Width0=v.TracerWidth;beam.Width1=v.TracerWidth;beam.Parent=first
  self.effects:own(first);self.effects:own(second)
  if #self.effects.objects>120 then for i=#self.effects.objects,1,-1 do if not self.effects.objects[i].Parent then table.remove(self.effects.objects,i)end end end
  return beam,first,second
 end
 local function fadeBeam(beam,first,second)
  local duration=h.values.TracerDuration
  h.TweenService:Create(beam,TweenInfo.new(duration,Enum.EasingStyle.Linear),{Width0=0,Width1=0}):Play()
  h.Debris:AddItem(first,duration+.2);h.Debris:AddItem(second,duration+.2)
 end
 local lastGun=setmetatable({},{__mode='k'})
 -- The gun fires about every 3 s (the server drops anything sooner). An echo from our own gun is the proof a shot was accepted:
 -- the next shot waits one cooldown after it, and two echoes in a row teach the real gap.
 function self:echoed(now)
  local previous=self.lastEcho;self.shotPending=nil
  if previous then
   local gap=now-previous
   if gap>2.4 and gap<self.cooldown+.25 then self.cooldown=math.clamp(math.min(self.cooldown,gap)-.04,2.6,5.5)end
  end
  self.lastEcho=now;self.nextShot=math.max(self.nextShot,now+self.cooldown+.05)
 end
 function self:gunShot(handle,from,to)
  if h.dead then return end
  if mineHandle(handle)then self:echoed(os.clock())end
  if not h.values.BulletTracers then return end
  if typeof(from)=='Instance'then from=from:IsA('BasePart')and from.Position or from:IsA('Attachment')and from.WorldPosition or nil end
  if typeof(from)~='Vector3'or typeof(to)~='Vector3'then return end
  if not h.values.TracerOthers and not mineHandle(handle)then return end
  if typeof(handle)=='Instance'then lastGun[handle]=os.clock()end
  fadeBeam(startBeam(from,to))
 end
 self.flights={}
 function self:knifeThrown(model)
  if h.dead or not h.values.KnifeTracers then return end
  local blade=model:WaitForChild('BladePosition',5);if not blade or h.dead or not model.Parent then return end
  local direction=model:GetAttribute('Direction');local speed=tonumber(model:GetAttribute('ThrowSpeed'))or 96
  if typeof(direction)~='Vector3'or direction.Magnitude<.01 then return end
  local origin=blade.Position;local link=model:FindFirstChild('HandleLink');local _,root=h:avatar()
  local mine=(link and mineHandle(link.Value))or(root~=nil and(root.Position-origin).Magnitude<12)
  if not h.values.TracerOthers and not mine then return end
  local beam,first,second=startBeam(origin,origin)
  self.flights[model]={beam=beam,first=first,second=second,origin=origin,direction=direction.Unit,speed=speed,started=os.clock(),last=origin}
 end
 function self:stepFlights()
  local now=os.clock()
  for model,f in pairs(self.flights)do
   if not f.second.Parent then self.flights[model]=nil
   elseif not model.Parent or now-f.started>8 then fadeBeam(f.beam,f.first,f.second);self.flights[model]=nil
   else
    local visual=model:FindFirstChild('KnifeVisual')
    f.last=visual and visual:IsA('BasePart')and visual.Position or f.origin+f.direction*f.speed*(now-f.started)
    f.second.CFrame=CFrame.new(f.last)
   end
  end
 end
 do
  local services=h.ReplicatedStorage:FindFirstChild('ClientServices');local module=services and services:FindFirstChild('WeaponService')
  local ok,weapon=false,nil;if module then ok,weapon=pcall(require,module)end
  local fired=ok and type(weapon)=='table'and weapon.GunFired
  if fired and fired:IsA('RemoteEvent')then h.scope:connect(fired.OnClientEvent,function(handle,from,to)self:gunShot(handle,from,to)end)
  else h:fail('Tracers','WeaponService.GunFired is unavailable; bullet tracers are off')end
  -- Older servers send WeaponEvents.GunBeam(handle, endPoint) instead; skip it when GunFired already drew the same shot.
  local events=h.ReplicatedStorage:FindFirstChild('WeaponEvents');local beamEvent=events and events:FindFirstChild('GunBeam')
  if beamEvent and beamEvent:IsA('RemoteEvent')then h.scope:connect(beamEvent.OnClientEvent,function(handle,to)
   if typeof(handle)~='Instance'or not handle:IsA('BasePart')or os.clock()-(lastGun[handle]or 0)<.15 then return end
   self:gunShot(handle,handle.Position,to)
  end)end
  local collection=game:GetService('CollectionService')
  h.scope:connect(collection:GetInstanceAddedSignal('ThrowingKnife'),function(model)task.spawn(self.knifeThrown,self,model)end)
 end
 -- Shots start at the muzzle the server uses (the root's GunRaycastAttachment, else the head), not at the gun in the hand.
 function self:muzzle()
  local character=h.me.Character;local root=character and character:FindFirstChild('HumanoidRootPart')
  local attachment=root and root:FindFirstChild('GunRaycastAttachment');if attachment then return attachment.WorldPosition end
  local head=character and character:FindFirstChild('Head');return head and head.Position or root and root.Position
 end
 local weaponRay=RaycastParams.new();weaponRay.FilterType=Enum.RaycastFilterType.Exclude;weaponRay.IgnoreWater=true
 local collection=game:GetService('CollectionService')
 -- The server ray is blind to nothing but our own body, the target and WeaponPassthrough parts; invisible barriers such as GlitchProof
 -- stop it even though they do not collide, so CanCollide is deliberately not respected here.
 function self:clearShot(player,origin,point)
  local ignored={}
  if h.me.Character then ignored[#ignored+1]=h.me.Character end
  if player.Character then ignored[#ignored+1]=player.Character end
  local ok,tagged=pcall(collection.GetTagged,collection,'WeaponPassthrough');if ok then for _,object in ipairs(tagged)do ignored[#ignored+1]=object end end
  weaponRay.FilterDescendantsInstances=ignored
  return h.world:Raycast(origin,point-origin,weaponRay)==nil
 end
 -- Wallbang: the server traces from the origin the client sends, so a shot blocked at the muzzle starts further along the line, at the first
 -- point (2 stud hops, 80 studs at most) that sees the target. Whether the server accepts such an origin is unverified.
 function self:wallOrigin(player,origin,point)
  local delta=point-origin;local distance=delta.Magnitude;if distance<3 then return nil end
  local direction=delta/distance
  for step=2,math.min(distance-1,80),2 do
   local candidate=origin+direction*step
   if self:clearShot(player,candidate,point)then return candidate end
  end
  -- Fallback from the supplied reference: an origin far along the target's own line of travel, at least 80 studs out, on either side.
  local root=player.Character and player.Character:FindFirstChild('HumanoidRootPart');local velocity=root and root.AssemblyLinearVelocity
  if velocity and velocity.Magnitude>=1 then
   local reach=math.clamp(velocity.Magnitude*.1,80,9000)
   for _,sign in ipairs({1,-1})do
    local candidate=point+velocity.Unit*reach*sign
    if self:clearShot(player,candidate,point)then return candidate end
   end
  end
  return nil
 end
 function self:shoot(player)
  local now=os.clock();if now<self.nextShot then return false end
  if self.shotPending and now-self.shotPending>.8 then
   -- No echo: the server dropped that shot, so we fired too early. Widen the gap and wait for it.
   self.shotPending=nil;self.cooldown=math.min(self.cooldown+.15,5.5)
   self.nextShot=math.max(now+.25,(self.lastEcho or-math.huge)+self.cooldown+.05)
   if now<self.nextShot then return false end
  end
  player=player or self:findRole('Murderer');if not player then return false end
  local gun=h:tool('Gun',true);local origin=self:muzzle();local point=self:point(player,false)
  if not gun or not origin or not point then return false end
  if h.values.ShotTiming=='Accurate'and(point-origin).Magnitude>150 then return false end
  if not self:clearShot(player,origin,point)then
   if not h.values.Wallbang then return false end
   origin=self:wallOrigin(player,origin,point);if not origin then return false end
  end
  local remote=gun:FindFirstChild('Shoot');if not remote or not remote:IsA('RemoteEvent')then h:fail('Gun','Shoot remote is unavailable');return false end
  self.nextShot=now+self.cooldown+.05;self.shotPending=now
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
  if not ok then self.shotPending=nil;h:fail('Gun',tostring(err));return false end;return true
 end
 -- The Shoot Murderer button and Q. One shoot() call fails whenever the shot is blocked or the gun is cooling down at that instant,
 -- while Auto Shoot simply keeps calling it. So a press does the same: it keeps trying until a shot goes out, for a short window
 -- (long enough to cover the gun's cooldown, plus .6s for a moving target to clear), then stops. Returns false only when there is
 -- nothing to shoot at: no murderer or no gun.
 function self:press(seconds)
  if self:shoot()then return true end
  if self.pressing then return true end
  if not self:findRole('Murderer')or not h:tool('Gun')then return false end
  self.pressing=true
  local deadline=os.clock()+(seconds or math.clamp(self.nextShot-os.clock(),0,3.5)+.6)
  task.spawn(function()
   while os.clock()<deadline and not h.dead do
    h.RunService.Heartbeat:Wait()
    if self:shoot()then break end
   end
   self.pressing=false
  end)
  return true
 end
 function self:throw(player)
  local now=os.clock();if now<self.nextThrow then return false end
  player=player or self:selectKnife();if not player then return false end
  local knife=h:tool('Knife',true);local point=self:point(player,true);local events=knife and knife:FindFirstChild('Events');local remote=events and events:FindFirstChild('KnifeThrown');local handle=knife and knife:FindFirstChild('Handle')
  if not remote or not remote:IsA('RemoteEvent')or not handle or not point then return false end
  self.nextThrow=now+.8;local ok,err=pcall(remote.FireServer,remote,handle.CFrame,CFrame.new(point))
  if not ok then h:fail('Knife',tostring(err));return false end;return true
 end
 -- The knife only reports hits inside the window KnifeStabbed opens (its own client waits 0.85 s between stabs),
 -- so stab first and report each victim's root through HandleTouched, which is what its Handle.Touched handler sends.
 function self:killPass(all,selected)
  local now=os.clock();if now<self.nextMelee then return end
  local knife=h:tool('Knife',true);local _,own=h:avatar()
  local events=knife and knife:FindFirstChild('Events');local stabbed=events and events:FindFirstChild('KnifeStabbed');local touched=events and events:FindFirstChild('HandleTouched')
  if not own or not stabbed or not touched or knife:GetAttribute('Disabled')==true then return end
  local victims={}
  for _,p in ipairs(h.roster)do if p~=h.me and(not selected or p.Name==selected)then
   local role,alive=h:role(p);local _,root=h:avatar(p)
   local armed=role=='Sheriff'or role=='Hero'
   if alive and root and role~='Murderer'and(all or(root.Position-own.Position).Magnitude<=h.values.AuraRadius)and(not h.values.KillGun or armed or h.values.KillAll or selected)then victims[#victims+1]=root end
  end end
  if #victims==0 then return end
  self.nextMelee=now+.9
  pcall(stabbed.FireServer,stabbed)
  for _,root in ipairs(victims)do pcall(touched.FireServer,touched,root)end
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
 -- Touching the drop is enough, so this works from any distance and does not move the character. Only a living innocent can take the gun.
 self.grabFull=0
 function self:grabGun(force)
  if type(firetouchinterest)~='function'or h:tool('Gun')then return false end
  local role,alive=h:role(h.me)
  if not alive or role=='Murderer'or role=='Sheriff'or role=='Hero'then return false end
  local character,root=h:avatar();local _,part=h:gunDrop();if not root or not part then return false end
  local limit=h.values.AutoGunDistance
  if not force and limit<1000 and(root.Position-part.Position).Magnitude>limit then return false end
  local function fire(first)pcall(firetouchinterest,first,part,0);pcall(firetouchinterest,first,part,1)end
  fire(root)
  local now=os.clock()
  if now-self.grabFull>.12 then
   self.grabFull=now
   for _,child in ipairs(character:GetChildren())do if child:IsA('BasePart')and child~=root then fire(child)end end
  end
  return true
 end
 function self:pickup()self:grabGun(false)end
 h.setters.GrabGun=function(value)
  if value then task.spawn(function()
   local started=os.clock()
   while not h.dead and os.clock()-started<2 and not h:tool('Gun')do self:grabGun(true);h.RunService.Heartbeat:Wait()end
   if not h.dead then h:set('GrabGun',false)end
  end)end
  return true
 end
 function self:step(now)
  local v=h.values
  if not v.KnifeAim and not v.SilentAim and #self.hooks>0 then self:restoreHooks()end
  if v.KnifeAim or v.AutoThrow then self:selectKnife()else self.knifeTarget=nil end
  local point,root
  if self.knifeTarget then point,root=self:point(self.knifeTarget,true)end
  markerRoot=v.TargetMarker and(v.KnifeAim or v.AutoThrow)and root or nil
  if v.AutoThrow and root then local _,own=h:avatar();if own and(root.Position-own.Position).Magnitude<=v.AutoRange then self:throw(self.knifeTarget)end end
  if v.AutoShoot then self:shoot()end
  if v.AutoGun then self:pickup()end
  if v.KillAura or v.KillAll or v.KillGun then self:killPass(v.KillAll or v.KillGun)end
  for _,p in ipairs(h.roster)do local _,r=h:avatar(p);if r then self.history[p]={time=now,position=r.Position}else self.history[p]=nil end end
 end
 h.scope:connect(h.Players.PlayerRemoving,function(p)self.history[p]=nil end)
 h.scope:connect(h.RunService.PreRender,function(dt)
  local started=h.profile and os.clock()
  self:stepFlights()
  local v=h.values;local camera=h.world.CurrentCamera;if not camera then return end
  local mouse=(v.FOV or v.AimAssist)and h.UserInputService:GetMouseLocation()or nil
  if fovRing and(v.FOV or fovOn)then
   fovOn=v.FOV
   local center=Vector2.new(mouse and mouse.X or 0,mouse and mouse.Y or 0);local radius=v.FOVSize;local ringAlpha=1-v.FOVTransparency/100
   fovBack.Visible=v.FOV;fovRing.Visible=v.FOV;fovFill.Visible=v.FOV and v.FOVFilled
   for _,ring in ipairs({fovBack,fovRing,fovFill})do ring.Position=center;ring.Radius=radius end
   fovBack.Transparency=ringAlpha;fovRing.Color=v.FOVColor;fovRing.Transparency=ringAlpha
   fovFill.Color=v.FOVColor;fovFill.Transparency=v.FOVFill/100
  end
  if markerText and(markerRoot or markerOn)then
   local on=false
   if markerRoot and markerRoot.Parent then
    local point,visible=camera:WorldToViewportPoint(markerRoot.Position+Vector3.new(0,3.5,0))
    if visible and point.Z>0 then on=true;markerText.Position=Vector2.new(point.X,point.Y) end
   end
   markerText.Visible=on;markerOn=on
  end
  if v.AimAssist and h.UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)and not h.UserInputService:GetFocusedTextBox()then
   local target=self:findRole('Murderer');local point=target and self:point(target,false)
   if point then local screen,visible=camera:WorldToViewportPoint(point)
    if visible and(Vector2.new(screen.X,screen.Y)-mouse).Magnitude<=v.FOVSize and self:visible(target,point)then camera.CFrame=camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position,point),1-math.exp(-math.min(dt,.1)/v.AimResponse))end
   end
  end
  if started then h:prof('Combat frame',started)end
 end)
 h.scope:connect(h.UserInputService.InputBegan,function(input,processed)if not processed and not h.UserInputService:GetFocusedTextBox()and input.KeyCode==Enum.KeyCode.Q then self:press()end end)
 h.cleanups[#h.cleanups+1]=function()self:restoreHooks();self.effects:destroy();for _,object in ipairs(drawn)do pcall(function()object:Remove()end)end;drawn={}end
 return self
end
return Combat
