-- A floating panel with a rotatable 3D copy of your character and a mock ESP drawn from the same Style.layout the real ESP uses.
-- Drag an element and drop it: it is saved as an anchor and an offset for the role and element being edited. Drag the model to turn it.
local EspPreview={}
local FONT_ENUM={[0]=Enum.Font.SourceSans,[1]=Enum.Font.Arial,[2]=Enum.Font.Code,[3]=Enum.Font.RobotoMono}

function EspPreview.new(h,esp,Style)
 local self={open=false}
 local style=esp.style
 local TextService=game:GetService('TextService');local UIS=h.UserInputService
 local gui,viewport,camera,model,boxFrame
 local yaw,pitch,dragging=.5,.1,false
 local BOX={x=95,y=70,w=110,h=200}
 local labels={}
 local function destroy()
  if gui then gui:Destroy();gui=nil end;labels={};self.open=false
 end
 local function rigFor()
  local char=h.me.Character
  if char then
   char.Archivable=true;local ok,copy=pcall(function()return char:Clone()end)
   if ok and copy then
    for _,d in ipairs(copy:GetDescendants())do if d:IsA('BaseScript')or d:IsA('Sound')then d:Destroy()end end
    local hum=copy:FindFirstChildOfClass('Humanoid');if hum then hum.DisplayDistanceType=Enum.HumanoidDisplayDistanceType.None end
    return copy
   end
  end
  -- plain stand-in when there is no character to copy
  local m=Instance.new('Model');local function part(n,s,p)local x=Instance.new('Part');x.Name=n;x.Size=s;x.Position=p;x.Anchored=true;x.Parent=m;return x end
  part('Torso',Vector3.new(2,2,1),Vector3.new(0,3,0));part('Head',Vector3.new(1.2,1.2,1.2),Vector3.new(0,4.6,0))
  part('Left Arm',Vector3.new(1,2,1),Vector3.new(-1.5,3,0));part('Right Arm',Vector3.new(1,2,1),Vector3.new(1.5,3,0))
  part('Left Leg',Vector3.new(1,2,1),Vector3.new(-.5,1,0));part('Right Leg',Vector3.new(1,2,1),Vector3.new(.5,1,0))
  m.PrimaryPart=m:FindFirstChild('Torso');return m
 end
 local function orbit()
  if not camera or not model then return end
  local cf,size=model:GetBoundingBox();local center=cf.Position
  camera.CFrame=CFrame.new(center)*CFrame.Angles(0,yaw,0)*CFrame.Angles(pitch,0,0)*CFrame.new(0,0,math.max(size.X,size.Y,size.Z)*1.6+2)
  camera.CFrame=CFrame.lookAt(camera.CFrame.Position,center)
 end
 local function render()
  if not gui then return end
  local v=h.values;local role=v.StyleRole=='All Roles'and'Innocent'or v.StyleRole
  local function P(element,name,default)local value=style:get(role,element,name);if value==nil then return default end;return value end
  local function on(element,default)return P(element,'show',default)end
  local texts={name='PlayerName',role=role=='Local'and'Innocent'or role,distance='42st',weapon='Knife',health='100'}
  local shown={name=v.Names,role=v.RoleText,distance=v.Distance,weapon=v.Weapons,health=v.HealthNumber}
  local defaults=Style.DEFAULT_LAYOUT
  local items,bigs={}, {}
  for _,e in ipairs(Style.TEXT)do
   if on(e,shown[e])then
    local size=P(e,'size',v.TextSize+2);local font=FONT_ENUM[math.floor(P(e,'font',2))]or Enum.Font.Code
    local bounds=TextService:GetTextSize(texts[e],size,font,Vector2.new(1000,1000))
    items[#items+1]={id=e,w=bounds.X,h=bounds.Y,slot=P(e,'slot',defaults[e].slot),order=P(e,'order',defaults[e].order),anchor=P(e,'anchor','TopCenter'),dx=P(e,'dx',0),dy=P(e,'dy',0)}
    bigs[e]={size=size,font=font}
   end
  end
  local barOn=on('healthBar',v.Health);local barSide=P('healthBar','slot','Left')
  local rects=Style.layout(BOX,items,{gapAbove=v.EspGapAbove,gapBelow=v.EspGapBelow,gapSide=v.EspGapSide,leftInset=barOn and barSide~='Right'and 8 or 0,rightInset=barOn and barSide=='Right'and 8 or 0})
  local c=P('box','color',role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or v.InnocentColor)
  boxFrame.Visible=on('box',v.Boxes);boxFrame.BackgroundColor3=c;boxFrame.BackgroundTransparency=P('box','fill',v.BoxFill)and P('box','fillTransparency',1-v.FillAlpha/100)or 1
  boxFrame.Position=UDim2.fromOffset(BOX.x,BOX.y);boxFrame.Size=UDim2.fromOffset(BOX.w,BOX.h)
  local stroke=boxFrame:FindFirstChildOfClass('UIStroke');stroke.Color=c;stroke.Thickness=P('box','thickness',v.BoxThickness)
  for e,label in pairs(labels)do label.Visible=false end
  for _,e in ipairs(Style.TEXT)do
   local rect=rects[e];local label=labels[e]
   if rect and label then
    label.Visible=true;label.Text=texts[e];label.TextSize=bigs[e].size;label.Font=bigs[e].font
    label.TextColor3=P(e,'color',e=='role'and c or Color3.new(1,1,1));label.TextTransparency=P(e,'transparency',0)
    label.Position=UDim2.fromOffset(rect.x,rect.y);label.Size=UDim2.fromOffset(rect.w,rect.h)
    label.BackgroundTransparency=P(e,'bg',false)and P(e,'bgTransparency',.5)or 1;label.BackgroundColor3=P(e,'bgColor',Color3.new(0,0,0))
    label:SetAttribute('rx',rect.x);label:SetAttribute('ry',rect.y)
   end
  end
 end
 local function build()
  gui=Instance.new('ScreenGui');gui.Name='MM2HubPreview';gui.ResetOnSpawn=false;gui.DisplayOrder=900001;gui.IgnoreGuiInset=true
  pcall(function()gui.Parent=game:GetService('CoreGui')end);if not gui.Parent then gui.Parent=h.me:FindFirstChildOfClass('PlayerGui')end
  local frame=Instance.new('Frame');frame.Size=UDim2.fromOffset(300,340);frame.Position=UDim2.new(1,-330,.5,-170);frame.BackgroundColor3=Color3.fromRGB(24,24,30);frame.BorderSizePixel=0;frame.Parent=gui
  local title=Instance.new('TextButton');title.Size=UDim2.new(1,-30,0,24);title.BackgroundColor3=Color3.fromRGB(40,40,52);title.BorderSizePixel=0;title.Text='ESP preview (drag text to move it)';title.TextColor3=Color3.new(1,1,1);title.TextSize=12;title.Font=Enum.Font.Code;title.AutoButtonColor=false;title.Parent=frame
  local close=Instance.new('TextButton');close.Size=UDim2.fromOffset(30,24);close.Position=UDim2.new(1,-30,0,0);close.BackgroundColor3=Color3.fromRGB(110,40,50);close.BorderSizePixel=0;close.Text='X';close.TextColor3=Color3.new(1,1,1);close.Parent=frame
  close.MouseButton1Click:Connect(destroy)
  viewport=Instance.new('ViewportFrame');viewport.Size=UDim2.new(1,0,1,-24);viewport.Position=UDim2.fromOffset(0,24);viewport.BackgroundColor3=Color3.fromRGB(32,34,44);viewport.BorderSizePixel=0;viewport.Parent=frame
  camera=Instance.new('Camera');camera.FieldOfView=50;camera.Parent=viewport;viewport.CurrentCamera=camera
  model=rigFor();model.Parent=viewport;orbit()
  boxFrame=Instance.new('Frame');boxFrame.BorderSizePixel=0;boxFrame.Parent=viewport
  local stroke=Instance.new('UIStroke');stroke.Parent=boxFrame
  for _,e in ipairs(Style.TEXT)do
   local label=Instance.new('TextLabel');label.Name=e;label.BackgroundTransparency=1;label.BorderSizePixel=0;label.Visible=false;label.Parent=viewport;labels[e]=label
   label.InputBegan:Connect(function(input)
    if input.UserInputType~=Enum.UserInputType.MouseButton1 and input.UserInputType~=Enum.UserInputType.Touch then return end
    local startMouse=UIS:GetMouseLocation();local startX,startY=label.Position.X.Offset,label.Position.Y.Offset;local moved=false
    local move,release
    move=UIS.InputChanged:Connect(function(i)
     if i.UserInputType==Enum.UserInputType.MouseMovement or i.UserInputType==Enum.UserInputType.Touch then
      local m=UIS:GetMouseLocation();moved=true;label.Position=UDim2.fromOffset(startX+m.X-startMouse.X,startY+m.Y-startMouse.Y)
     end
    end)
    release=UIS.InputEnded:Connect(function(i)
     if i.UserInputType~=Enum.UserInputType.MouseButton1 and i.UserInputType~=Enum.UserInputType.Touch then return end
     move:Disconnect();release:Disconnect()
     if moved then
      local rect={x=label.Position.X.Offset,y=label.Position.Y.Offset,w=label.Size.X.Offset,h=label.Size.Y.Offset}
      local anchor,dx,dy=Style.anchorFor(BOX,rect)
      local role=h.values.StyleRole=='All Roles'and'All'or h.values.StyleRole
      style:set(role,e,'slot','Anchor');style:set(role,e,'anchor',anchor);style:set(role,e,'dx',math.clamp(math.floor(dx+.5),-400,400));style:set(role,e,'dy',math.clamp(math.floor(dy+.5),-400,400))
     end
    end)
   end)
  end
  -- turn the model by dragging on the empty part of the viewport
  viewport.InputBegan:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then dragging=true end end)
  UIS.InputEnded:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then dragging=false end end)
  UIS.InputChanged:Connect(function(input)
   if dragging and input.UserInputType==Enum.UserInputType.MouseMovement then yaw-=input.Delta.X*.01;pitch=math.clamp(pitch+input.Delta.Y*.01,-1.2,1.2);orbit()end
  end)
  local drag,origin,start
  title.InputBegan:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=true;start=UIS:GetMouseLocation();origin=frame.Position end end)
  UIS.InputEnded:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=false end end)
  UIS.InputChanged:Connect(function(input)
   if drag and input.UserInputType==Enum.UserInputType.MouseMovement then local m=UIS:GetMouseLocation();frame.Position=UDim2.new(origin.X.Scale,origin.X.Offset+m.X-start.X,origin.Y.Scale,origin.Y.Offset+m.Y-start.Y)end
  end)
  self.open=true;render()
 end
 function self:toggle()if gui then destroy()else build()end end
 style.listeners[#style.listeners+1]=function()if gui then pcall(render)end end
 local lastKey=''
 function self:step(now)
  if not gui then return end
  if now<(self.nextAt or 0)then return end;self.nextAt=now+.3
  local key=h.values.StyleRole..'|'..h.values.StyleElement..'|'..h.values.TextSize..'|'..tostring(h.values.Names)..tostring(h.values.RoleText)..tostring(h.values.Distance)..tostring(h.values.Weapons)
  if key~=lastKey then lastKey=key;pcall(render)end
 end
 h.cleanups[#h.cleanups+1]=destroy
 return self
end
return EspPreview
