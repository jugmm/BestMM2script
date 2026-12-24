-- A floating panel that shows one skin in 3D and turns it slowly; drag on the model to turn it by hand. The model is built from the skin's own
-- Roblox asset, so a skin whose asset the game will not return (Enma, Dragon Lore) shows a message instead of a model.
local SkinPreview={}

function SkinPreview.new(h,extras,SkinChanger,SKINS)
 local self={open=false}
 local UIS=h.UserInputService
 local gui,view,camera,title,subtitle,status,model,shownKey
 local cache={}
 local yaw,pitch,dragging,building=.6,.15,false,0
 local function currentSpec()
  local spec=extras:specOf(h.values.SkinPick)
  if spec then return spec end
  for _,kind in ipairs({'SkinGun','SkinKnife'})do
   for _,s in ipairs(SKINS)do if s.key==h.values[kind]or(s.t==(kind=='SkinGun'and'Gun'or'Knife')and s.nm==h.values[kind])then return s end end
  end
  return SKINS[1]
 end
 local function orbit()
  if not camera or not model then return end
  local cf,size=model:GetBoundingBox();local center=cf.Position
  local distance=math.max(size.X,size.Y,size.Z)*1.35+.5
  local rot=CFrame.Angles(0,yaw,0)*CFrame.Angles(pitch,0,0)
  camera.CFrame=CFrame.lookAt(center+rot:VectorToWorldSpace(Vector3.new(0,0,distance)),center)
 end
 local function destroy()
  building+=1
  if gui then gui:Destroy();gui=nil end;model=nil;shownKey=nil;self.open=false
 end
 local function show(spec)
  shownKey=spec.key;building+=1;local mine=building
  if model then model:Destroy();model=nil end
  local name,color,tag=extras:info(spec)
  title.Text=spec.nm;subtitle.Text=name..'  |  '..spec.t..(tag~=''and('  |  '..tag)or'');subtitle.TextColor3=color
  status.Text='Loading the model...';status.Visible=true
  task.spawn(function()
   local built,why=SkinChanger.preview(cache,spec)
   if mine~=building or not gui then if built then built:Destroy()end;return end
   if not built then status.Text='No model: '..tostring(why);return end
   status.Visible=false;model=built;model.Parent=view;orbit()
  end)
 end
 local function build()
  gui=Instance.new('ScreenGui');gui.Name='MM2HubSkinPreview';gui.ResetOnSpawn=false;gui.DisplayOrder=900002;gui.IgnoreGuiInset=true
  pcall(function()gui.Parent=game:GetService('CoreGui')end);if not gui.Parent then gui.Parent=h.me:FindFirstChildOfClass('PlayerGui')end
  local frame=Instance.new('Frame');frame.Size=UDim2.fromOffset(320,400);frame.Position=UDim2.new(0,30,.5,-200);frame.BackgroundColor3=Color3.fromRGB(24,24,30);frame.BorderSizePixel=0;frame.Parent=gui
  local bar=Instance.new('TextButton');bar.Size=UDim2.new(1,-30,0,24);bar.BackgroundColor3=Color3.fromRGB(40,40,52);bar.BorderSizePixel=0;bar.Text='Skin preview (drag the model to turn it)';bar.TextColor3=Color3.new(1,1,1);bar.TextSize=12;bar.Font=Enum.Font.Code;bar.AutoButtonColor=false;bar.Parent=frame
  local close=Instance.new('TextButton');close.Size=UDim2.fromOffset(30,24);close.Position=UDim2.new(1,-30,0,0);close.BackgroundColor3=Color3.fromRGB(110,40,50);close.BorderSizePixel=0;close.Text='X';close.TextColor3=Color3.new(1,1,1);close.Parent=frame
  close.MouseButton1Click:Connect(destroy)
  title=Instance.new('TextLabel');title.Size=UDim2.new(1,0,0,22);title.Position=UDim2.fromOffset(0,26);title.BackgroundTransparency=1;title.TextColor3=Color3.new(1,1,1);title.TextSize=16;title.Font=Enum.Font.GothamBold;title.Parent=frame
  subtitle=Instance.new('TextLabel');subtitle.Size=UDim2.new(1,0,0,18);subtitle.Position=UDim2.fromOffset(0,48);subtitle.BackgroundTransparency=1;subtitle.TextSize=12;subtitle.Font=Enum.Font.Code;subtitle.Parent=frame
  view=Instance.new('ViewportFrame');view.Size=UDim2.new(1,-16,1,-112);view.Position=UDim2.fromOffset(8,70);view.BackgroundColor3=Color3.fromRGB(32,34,44);view.BorderSizePixel=0;view.Ambient=Color3.fromRGB(150,150,150);view.LightColor=Color3.fromRGB(190,190,190);view.Parent=frame
  camera=Instance.new('Camera');camera.FieldOfView=45;camera.Parent=view;view.CurrentCamera=camera
  status=Instance.new('TextLabel');status.Size=UDim2.fromScale(1,1);status.BackgroundTransparency=1;status.TextColor3=Color3.fromRGB(200,200,210);status.TextSize=13;status.Font=Enum.Font.Code;status.TextWrapped=true;status.Parent=view
  local function button(text,x,callback)
   local b=Instance.new('TextButton');b.Size=UDim2.fromOffset(94,26);b.Position=UDim2.new(0,8+x,1,-34);b.BackgroundColor3=Color3.fromRGB(54,54,72);b.BorderSizePixel=0;b.Text=text;b.TextColor3=Color3.new(1,1,1);b.TextSize=13;b.Font=Enum.Font.Code;b.Parent=frame
   b.MouseButton1Click:Connect(callback)
  end
  local function cycle(step)
   local spec=currentSpec();local index=table.find(SKINS,spec)or 1
   local nextSpec=SKINS[(index-1+step)%#SKINS+1];h:set('SkinPick',extras:labelOf(nextSpec))
  end
  button('< Prev',0,function()cycle(-1)end);button('Equip',104,function()local s=currentSpec();h:set(s.t=='Knife'and'SkinKnife'or'SkinGun',s.key)end);button('Next >',208,function()cycle(1)end)
  view.InputBegan:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then dragging=true end end)
  UIS.InputEnded:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then dragging=false end end)
  UIS.InputChanged:Connect(function(input)
   if dragging and input.UserInputType==Enum.UserInputType.MouseMovement then yaw-=input.Delta.X*.012;pitch=math.clamp(pitch+input.Delta.Y*.01,-1.2,1.2);orbit()end
  end)
  local drag,origin,start
  bar.InputBegan:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=true;start=UIS:GetMouseLocation();origin=frame.Position end end)
  UIS.InputEnded:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=false end end)
  UIS.InputChanged:Connect(function(input)
   if drag and input.UserInputType==Enum.UserInputType.MouseMovement then local m=UIS:GetMouseLocation();frame.Position=UDim2.new(origin.X.Scale,origin.X.Offset+m.X-start.X,origin.Y.Scale,origin.Y.Offset+m.Y-start.Y)end
  end)
  self.open=true;show(currentSpec())
 end
 function self:toggle()if gui then destroy()else build()end end
 local lastVersion=-1
 function self:step(now)
  if not gui then return end
  local spec=currentSpec()
  if spec.key~=shownKey or extras.version~=lastVersion then lastVersion=extras.version;show(spec)end
  if model and not dragging then yaw+=.012;orbit()end
 end
 h.cleanups[#h.cleanups+1]=destroy
 return self
end
return SkinPreview
