local Movement={}
function Movement.new(h,Scope)
 local self={h=h,parts={},character=nil,flight=nil,motion=Scope.new(),savedPos=nil}
 h.cleanups[#h.cleanups+1]=function()self:stopMover();self.motion:destroy()end
 function self:stopMover()
  self.farming=false
  if self.flight then self.flight.velocity:Destroy();self.flight.gyro:Destroy();self.flight=nil end
  if not h.values.NoClip and not h.values.Fly then for part in pairs(self.parts)do self.motion:restore(part,'CanCollide')end end
  local c,_,hum=h:avatar();if hum then self.motion:restore(hum,'PlatformStand');self.motion:restore(hum,'AutoRotate')end
 end
 function self:mover(root,hum)
  if self.flight and self.flight.root~=root then self:stopMover()end
  if not self.flight then
   local velocity=Instance.new('BodyVelocity');velocity.Name='MM2HubMotion';velocity.MaxForce=Vector3.new(1e7,1e7,1e7);velocity.P=15000;velocity.Velocity=Vector3.zero;velocity.Parent=root
   local gyro=Instance.new('BodyGyro');gyro.Name='MM2HubOrientation';gyro.MaxTorque=Vector3.new(1e7,1e7,1e7);gyro.P=15000;gyro.D=600;gyro.CFrame=root.CFrame;gyro.Parent=root
   self.flight={root=root,velocity=velocity,gyro=gyro}
  end
  self.motion:patch(hum,'PlatformStand',true);self.motion:patch(hum,'AutoRotate',false)
  return self.flight
 end
 function self:move(destination,speed,dt)
  local _,root,hum=h:avatar();if not root then return false end
  local mover=self:mover(root,hum);local delta=destination-root.Position;local distance=delta.Magnitude
  mover.velocity.Velocity=distance>.05 and delta.Unit*math.min(speed,distance/math.max(dt,1/120))or Vector3.zero
  local flat=Vector3.new(delta.X,0,delta.Z);if flat.Magnitude>.1 then mover.gyro.CFrame=CFrame.lookAt(root.Position,root.Position+flat.Unit)end
  return distance<1.3
 end
 function self:partsFor(character)
  if self.character==character then return end
  self:stopMover();self.motion:restoreAll();self.character=character;self.parts={}
  if self.charAdded then self.charAdded:Disconnect();self.charAdded=nil end
  if not character then return end
  local function add(o)if o:IsA('BasePart')then self.parts[o]=true end end
  for _,o in ipairs(character:GetDescendants())do add(o)end
  self.charAdded=h.scope:connect(character.DescendantAdded,add)
 end
 h.scope:connect(h.UserInputService.JumpRequest,function()if h.values.InfJump then local _,_,hum=h:avatar();if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping)end end end)
 function self:step(dt)
  local v=h.values;local char,root,hum=h:avatar();self:partsFor(char);if not char then return end
  local noclip=v.NoClip or v.Fly or self.farming
  -- Only parts that still collide are touched while noclip is on, and nothing is touched while it is off.
  if noclip then
   for part in pairs(self.parts)do
    if not part.Parent then self.parts[part]=nil elseif part.CanCollide then self.motion:patch(part,'CanCollide',false)end
   end
  elseif self.noclipWas then
   for part in pairs(self.parts)do self.motion:restore(part,'CanCollide')end
  end
  self.noclipWas=noclip
  if v.Speed and v.SpeedMethod=='WalkSpeed'then self.motion:patch(hum,'WalkSpeed',v.WalkSpeed)else self.motion:restore(hum,'WalkSpeed')end
  if v.Speed and v.SpeedMethod=='CFrame'and not v.Fly and not self.farming then root.CFrame+=hum.MoveDirection*math.max(0,v.WalkSpeed-hum.WalkSpeed)*math.min(dt,.05)end
  if v.Jump then self.motion:patch(hum,'UseJumpPower',true);self.motion:patch(hum,'JumpPower',v.JumpPower)else self.motion:restore(hum,'JumpPower');self.motion:restore(hum,'UseJumpPower')end
  if v.CameraClip then self.motion:patch(h.me,'DevCameraOcclusionMode',Enum.DevCameraOcclusionMode.Invisicam)else self.motion:restore(h.me,'DevCameraOcclusionMode')end
  if v.CustomGravity then self.motion:patch(h.world,'Gravity',v.Gravity)else self.motion:restore(h.world,'Gravity')end
  if v.AntiFling and not self.farming and not v.Fly and(root.AssemblyLinearVelocity.Magnitude>160 or root.AssemblyAngularVelocity.Magnitude>150)then root.AssemblyLinearVelocity=Vector3.zero;root.AssemblyAngularVelocity=Vector3.zero end
  if v.Bhop and hum.MoveDirection.Magnitude>.1 and hum.FloorMaterial~=Enum.Material.Air then hum.Jump=true end
  if v.Spin and not self.farming and not v.Fly then root.CFrame*=CFrame.Angles(0,math.rad(v.SpinSpeed)*dt,0)end
  if v.Fly then
   local camera=h.world.CurrentCamera;if not camera then return end
   local direction=Vector3.zero
   if not h.UserInputService:GetFocusedTextBox()then
    local input=h.UserInputService
    if input:IsKeyDown(Enum.KeyCode.W)then direction+=camera.CFrame.LookVector end
    if input:IsKeyDown(Enum.KeyCode.S)then direction-=camera.CFrame.LookVector end
    if input:IsKeyDown(Enum.KeyCode.A)then direction-=camera.CFrame.RightVector end
    if input:IsKeyDown(Enum.KeyCode.D)then direction+=camera.CFrame.RightVector end
    if input:IsKeyDown(Enum.KeyCode.Space)then direction+=Vector3.yAxis end
    if input:IsKeyDown(Enum.KeyCode.LeftControl)then direction-=Vector3.yAxis end
   end
   local mover=self:mover(root,hum);mover.velocity.Velocity=direction.Magnitude>.01 and direction.Unit*v.FlySpeed or Vector3.zero;mover.gyro.CFrame=camera.CFrame
  elseif not self.farming and self.flight then self:stopMover()end
 end
 return self
end
return Movement
