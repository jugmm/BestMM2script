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
 function self:gunShot(handle,from,to)
  if h.dead or not h.values.BulletTracers then return end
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
  if not ok then h:fail('Gun',tostring(err));return false end;return true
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
 function self:pickup()
  if h:tool('Gun')then return end
  local char,root=h:avatar();if not root then return end
  local _,part=h:gunDrop()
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
  self:stepFlights()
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
