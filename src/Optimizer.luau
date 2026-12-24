local Optimizer={}
function Optimizer.new(h,Scope)
 local self={scope=Scope.new(),queue={},head=1,queued={},focused=true,animationAt=0,refreshAt=0,originalCap=nil,appliedCap=nil,last3D=nil,mascot=nil}
 local graphics=UserSettings():GetService('UserGameSettings')
 local scanFlags={NoLights=true,NoPost=true,NoParticles=true,NoTextures=true,Plastic=true,LowGraphics=true,SimplePlayers=true}
 local function add(object)if not self.queued[object]then self.queued[object]=true;self.queue[#self.queue+1]=object end end
 local function enqueueAll()for _,o in ipairs(h.world:GetDescendants())do add(o)end;for _,o in ipairs(h.Lighting:GetDescendants())do add(o)end end
 local function set(object,key,on,value)if on then self.scope:patch(object,key,value)else self.scope:restore(object,key)end end
 local function isOtherCharacter(o)
  local ancestor=o.Parent
  while ancestor and ancestor~=h.world do if ancestor:IsA('Model')then local p=h.Players:GetPlayerFromCharacter(ancestor);if p then return p~=h.me end end;ancestor=ancestor.Parent end
  return false
 end
 function self:applyObject(o)
  if not o.Parent then return end;local v=h.values;local other=v.SimplePlayers and isOtherCharacter(o)
  if o:IsA('BasePart')then
   set(o,'Material',v.Plastic or v.LowGraphics,Enum.Material.SmoothPlastic)
   set(o,'Reflectance',v.LowGraphics,0)
   set(o,'CastShadow',v.LowGraphics or v.SimplePlayers and other,false)
   set(o,'LocalTransparencyModifier',other and o.Parent:IsA('Accessory'),1)
  elseif o:IsA('Decal')or o:IsA('Texture')then set(o,'Transparency',v.NoTextures or v.LowGraphics or other,1)
  elseif o:IsA('ParticleEmitter')or o:IsA('Trail')or o:IsA('Beam')or o:IsA('Smoke')or o:IsA('Fire')or o:IsA('Sparkles')then set(o,'Enabled',v.NoParticles or v.LowGraphics,false)
  elseif o:IsA('Light')then set(o,'Enabled',v.NoLights,false)
  elseif o:IsA('PostEffect')and o.Name~='MM2HubAntiGlare'then set(o,'Enabled',v.NoPost or v.LowGraphics,false)end
 end
 h.scope:connect(h.world.DescendantAdded,add);h.scope:connect(h.Lighting.DescendantAdded,add)
 h.scope:connect(h.world.DescendantRemoving,function(o)
  local fields=self.scope.patches[o];if fields then for key in pairs(fields)do self.scope:restore(o,key)end end
 end)
 h.scope:connect(h.changed.Event,function(key)if scanFlags[key]then enqueueAll()end end)
 local glare=h.scope:own(Instance.new('ColorCorrectionEffect'));glare.Name='MM2HubAntiGlare';glare.Enabled=false;glare.Parent=h.Lighting
 local function cap()
  if type(getfpscap)~='function'then return nil end;local ok,n=pcall(getfpscap);return ok and type(n)=='number'and n or nil
 end
 h.setters.FPSUnlock=function(value)if value and(type(setfpscap)~='function'or cap()==nil)then return false,'FPS cap controls are unavailable in this runtime'end;return true end
 h.setters.BackgroundSaver=h.setters.FPSUnlock
 h.setters.No3D=function(value)
  local ok,err=pcall(h.RunService.Set3dRenderingEnabled,h.RunService,not value)
  if not ok then return false,'3D rendering control: '..tostring(err)end;self.last3D=not value;return true
 end
 h.setters.AntiAFK=function(value)
  if value and not self.virtual then
   local ok,service=pcall(game.GetService,game,'VirtualUser');if not ok then return false,'VirtualUser is unavailable'end;self.virtual=service
  end;return true
 end
 h.setters.AntiAFK(h.values.AntiAFK)
 h.scope:connect(h.me.Idled,function()
  if not h.values.AntiAFK or not self.virtual then return end
  pcall(function()self.virtual:CaptureController();self.virtual:ClickButton2(Vector2.new())end)
 end)
 h.scope:connect(h.UserInputService.WindowFocusReleased,function()self.focused=false end)
 h.scope:connect(h.UserInputService.WindowFocused,function()self.focused=true end)
 local cameraBinding='MM2HubStretch_'..h.me.UserId
 h.RunService:BindToRenderStep(cameraBinding,Enum.RenderPriority.Camera.Value+1,function()
  local camera=h.world.CurrentCamera;if not camera then return end
  if self.lastCamera==camera and self.stretched and camera.CFrame==self.stretched then camera.CFrame=self.cameraBase end
  local base=camera.CFrame;self.lastCamera=camera;self.cameraBase=base;self.stretched=nil
  if h.values.Stretch>0 then
   -- Stretched resolution: magnify the picture sideways and leave the vertical alone, so everything looks wider and the edges are cropped.
   -- The engine only honours axis scales below 1 (measured with WorldToViewportPoint), so instead of growing the right vector the up and
   -- look vectors are shrunk by the same factor: the sideways offset is divided by the shorter look vector, the vertical one cancels out.
   local amount=1/(1+h.values.Stretch/100*.5)
   local a,b,c,d,e,f,g,i,j,k,l,m=base:GetComponents()
   self.stretched=CFrame.new(a,b,c,d,e*amount,f*amount,g,i*amount,j*amount,k,l*amount,m*amount);camera.CFrame=self.stretched
  end
 end)
 -- The game's own screen GUI is stretched the same way as the world: each top-level object of a PlayerGui ScreenGui is widened about the
 -- screen's center. The mapping is linear, so it is exact for any anchor point, and children sized by scale follow their parent. Text and
 -- offset-sized children keep their pixel size. Objects the game moves or resizes (tweens) are picked up again and re-stretched.
 local gui={tracked={},factor=1}
 local function restretch(object,entry)
  local f=gui.factor;local p,s=entry.pos,entry.size
  entry.wpos=UDim2.new(.5+(p.X.Scale-.5)*f,p.X.Offset*f,p.Y.Scale,p.Y.Offset)
  entry.wsize=UDim2.new(s.X.Scale*f,s.X.Offset*f,s.Y.Scale,s.Y.Offset)
  object.Position=entry.wpos;object.Size=entry.wsize
 end
 local function trackGui(object)
  if gui.tracked[object]or not object:IsA('GuiObject')or object.AutomaticSize~=Enum.AutomaticSize.None or object:FindFirstChildWhichIsA('UIAspectRatioConstraint')then return end
  local entry={pos=object.Position,size=object.Size,conns={}};gui.tracked[object]=entry
  entry.conns[1]=object:GetPropertyChangedSignal('Position'):Connect(function()
   if object.Position~=entry.wpos then entry.pos=object.Position;restretch(object,entry)end
  end)
  entry.conns[2]=object:GetPropertyChangedSignal('Size'):Connect(function()
   if object.Size~=entry.wsize then entry.size=object.Size;restretch(object,entry)end
  end)
  restretch(object,entry)
 end
 local function releaseGui()
  for object,entry in pairs(gui.tracked)do
   for _,c in ipairs(entry.conns)do c:Disconnect()end
   if object.Parent then pcall(function()object.Position=entry.pos;object.Size=entry.size end)end
  end
  gui.tracked={};gui.factor=1
 end
 function self:stepGui(amount)
  if not amount then if next(gui.tracked)then releaseGui()end;return end
  local playerGui=h.me:FindFirstChildOfClass('PlayerGui');if not playerGui then return end
  local changed=amount~=gui.factor;gui.factor=amount
  for object,entry in pairs(gui.tracked)do
   if not object.Parent then for _,c in ipairs(entry.conns)do c:Disconnect()end;gui.tracked[object]=nil
   elseif changed then restretch(object,entry)end
  end
  for _,screen in ipairs(playerGui:GetChildren())do
   if screen:IsA('ScreenGui')and screen.Name:sub(1,3)~='MM2'then for _,object in ipairs(screen:GetChildren())do trackGui(object)end end
  end
 end
 local function destroyMascot()if self.mascot then self.mascot:Destroy();self.mascot=nil end end
 local function makeMascot()
  local model=Instance.new('Model');model.Name='MM2Monitor_Trolly'
  local pieces={}
  local function part(name,size,offset,color)
   local p=Instance.new('Part');p.Name=name;p.Size=size;p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false;p.Material=Enum.Material.SmoothPlastic;p.Color=color;p.Parent=model;pieces[#pieces+1]={part=p,offset=offset};return p
  end
  local red=Color3.fromRGB(225,73,103);local dark=Color3.fromRGB(37,40,52);local skin=Color3.fromRGB(240,221,194)
  local torso=part('Torso',Vector3.new(2,2,1),CFrame.new(0,0,0),red)
  local head=part('Head',Vector3.new(1.6,1.6,1.6),CFrame.new(0,1.8,0),skin)
  local face=Instance.new('Decal');face.Face=Enum.NormalId.Front;face.Texture='rbxasset://textures/face.png';face.Parent=head
  part('Left Arm',Vector3.new(.8,2,.8),CFrame.new(-1.5,0,0),red);part('Right Arm',Vector3.new(.8,2,.8),CFrame.new(1.5,0,0),red)
  part('Left Leg',Vector3.new(.9,2,.9),CFrame.new(-.5,-2,0),dark);part('Right Leg',Vector3.new(.9,2,.9),CFrame.new(.5,-2,0),dark)
  local tag=Instance.new('BillboardGui');tag.Size=UDim2.fromOffset(150,28);tag.StudsOffset=Vector3.new(0,2,0);tag.Adornee=head;tag.Parent=head
  local text=Instance.new('TextLabel');text.Size=UDim2.fromScale(1,1);text.BackgroundTransparency=1;text.Font=Enum.Font.GothamSemibold;text.TextSize=13;text.Text='Trolly | local guide';text.TextColor3=red;text.TextStrokeTransparency=.3;text.Parent=tag
  local sound=Instance.new('Sound');sound.Name='DanceSound';sound.SoundId='rbxasset://sounds/electronicpingshort.wav';sound.Volume=h.values.TrollyVolume/100;sound.Parent=torso
  model.PrimaryPart=torso;model.Parent=h.world;self.mascot=model;self.pieces=pieces;self.mascotSound=sound
  local _,root=h:avatar();self.mascotHome=root and(root.CFrame*CFrame.new(5,0,2))or CFrame.new(0,5,0)
 end
 function self:step(now)
  local v=h.values
  -- Process a bounded part of a settings rescan each heartbeat, never every object each frame.
  local last=math.min(#self.queue,self.head+99)
  for i=self.head,last do local o=self.queue[i];self.queued[o]=nil;self:applyObject(o)end;self.head=last+1
  if self.head>#self.queue then self.queue={};self.head=1 end
  if now<self.refreshAt then return end;self.refreshAt=now+.25
  self:stepGui(v.Stretch>0 and 1+v.Stretch/200 or nil)
  for track in pairs(self.animationSpeeds)do if not track.Parent then self.animationSpeeds[track]=nil end end
  set(h.Lighting,'GlobalShadows',v.NoShadows or v.LowGraphics,false)
  set(graphics,'SavedQualityLevel',v.LowGraphics,Enum.SavedQualitySetting.QualityLevel1)
  glare.Enabled=v.AntiGlare;glare.Brightness=-v.Darken/100*.65;glare.Contrast=-.08;glare.Saturation=-.08
  local current=cap();local desired=v.BackgroundSaver and not self.focused and 30 or v.FPSUnlock and 9999 or nil
  if current and type(setfpscap)=='function'then
   if desired then
    if self.originalCap==nil then self.originalCap=current end
    if current~=desired then local ok=pcall(setfpscap,desired);if ok then self.appliedCap=desired end end
   elseif self.originalCap then if current==self.appliedCap then pcall(setfpscap,self.originalCap)end;self.originalCap=nil;self.appliedCap=nil end
  end
  if v.StopAnimations then
   for _,p in ipairs(h.roster)do if p~=h.me then local char,_,hum=h:avatar(p);local animator=hum and hum:FindFirstChildOfClass('Animator')
    if char and animator then for _,track in ipairs(animator:GetPlayingAnimationTracks())do
     if self.animationSpeeds[track]==nil then self.animationSpeeds[track]=track.Speed end;track:AdjustSpeed(0)
    end end
   end end
  else
   -- AnimationTrack.Speed is read-only. Speeds are restored through AdjustSpeed below.
   for track,speed in pairs(self.animationSpeeds or{})do pcall(track.AdjustSpeed,track,speed)end;self.animationSpeeds={}
  end
  if v.Trolly then
   if not self.mascot or not self.mascot.Parent then makeMascot()end
   local dance=v.TrollyDance;local phase=dance and math.sin(now*5)or math.sin(now*1.5)*.1
   for _,piece in ipairs(self.pieces)do piece.part.CFrame=self.mascotHome*CFrame.new(0,math.abs(phase)*.35,0)*CFrame.Angles(0,dance and phase*.4 or 0,0)*piece.offset end
   self.mascotSound.Volume=v.TrollyVolume/100
   if dance and now>=(self.pingAt or 0)then self.pingAt=now+4;self.mascotSound:Play()end
  else destroyMascot()end
 end
 self.animationSpeeds={}
 h.cleanups[#h.cleanups+1]=function()
  releaseGui()
  h.RunService:UnbindFromRenderStep(cameraBinding)
  if self.lastCamera and self.lastCamera.Parent and self.stretched and self.lastCamera.CFrame==self.stretched then self.lastCamera.CFrame=self.cameraBase end
  for track,speed in pairs(self.animationSpeeds)do pcall(track.AdjustSpeed,track,speed)end
  self.scope:destroy();destroyMascot()
  if self.originalCap and cap()==self.appliedCap then pcall(setfpscap,self.originalCap)end
  if self.last3D==false then pcall(h.RunService.Set3dRenderingEnabled,h.RunService,true)end
 end
 return self
end
return Optimizer
