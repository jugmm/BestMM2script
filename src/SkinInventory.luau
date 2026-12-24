-- A panel of cards, one per skin: picture, name, a rarity tag in its color and the nametag. Left click equips (or puts the real weapon back),
-- right click favourites. It is its own panel: the game's own inventory page is not touched.
local SkinInventory={}
local MAX_CARDS=120 -- more cards than this make the panel slow; the search and filters narrow the list

function SkinInventory.new(h,extras,SKINS)
 local self={open=false}
 local gui,scroll,lastKey
 local function destroy()if gui then gui:Destroy();gui=nil end;lastKey=nil;self.open=false end
 local function equippedName(spec)local v=h.values[spec.t=='Knife'and'SkinKnife'or'SkinGun'];return v==spec.key or v==spec.nm end
 local function rebuild()
  if not scroll then return end
  for _,child in ipairs(scroll:GetChildren())do if child:IsA('Frame')then child:Destroy()end end
  local order=0
  for pass=1,2 do -- favourites first
   for _,spec in ipairs(SKINS)do
    local fav=extras.favs[spec.key]==true
    if fav==(pass==1)and order<MAX_CARDS and extras:matches(spec)then
     order+=1
     local rarity,color,tag=extras:info(spec)
     local card=Instance.new('Frame');card.LayoutOrder=order;card.BackgroundColor3=Color3.fromRGB(34,36,46);card.BorderSizePixel=0;card.Parent=scroll
     local stroke=Instance.new('UIStroke');stroke.Color=equippedName(spec)and Color3.fromRGB(90,230,130)or color;stroke.Thickness=equippedName(spec)and 3 or 1;stroke.Parent=card
     local image=Instance.new('ImageLabel');image.Size=UDim2.new(1,-16,0,78);image.Position=UDim2.fromOffset(8,6);image.BackgroundColor3=Color3.fromRGB(24,24,30);image.BorderSizePixel=0;image.Image=spec.img or'';image.Parent=card
     local function label(text,y,size,tint,font)
      local l=Instance.new('TextLabel');l.Size=UDim2.new(1,-8,0,size+2);l.Position=UDim2.fromOffset(4,y);l.BackgroundTransparency=1;l.Text=text;l.TextSize=size;l.TextColor3=tint;l.Font=font or Enum.Font.Code;l.TextTruncate=Enum.TextTruncate.AtEnd;l.Parent=card;return l
     end
     label((fav and'* 'or'')..spec.nm,88,13,Color3.new(1,1,1),Enum.Font.GothamBold)
     label(rarity..'  '..spec.t,104,11,color)
     label(tag,119,11,Color3.fromRGB(190,190,200))
     local button=Instance.new('TextButton');button.Size=UDim2.fromScale(1,1);button.BackgroundTransparency=1;button.Text='';button.ZIndex=5;button.Parent=card
     button.MouseButton1Click:Connect(function()
      local slot=spec.t=='Knife'and'SkinKnife'or'SkinGun'
      h:set(slot,equippedName(spec)and'Real'or spec.key)
     end)
     button.MouseButton2Click:Connect(function()h:set('SkinPick',extras:labelOf(spec));extras:toggleFavourite()end)
    end
   end
  end
 end
 local function build()
  gui=Instance.new('ScreenGui');gui.Name='MM2HubSkinInventory';gui.ResetOnSpawn=false;gui.DisplayOrder=900002;gui.IgnoreGuiInset=true
  pcall(function()gui.Parent=game:GetService('CoreGui')end);if not gui.Parent then gui.Parent=h.me:FindFirstChildOfClass('PlayerGui')end
  local frame=Instance.new('Frame');frame.Size=UDim2.fromOffset(460,420);frame.Position=UDim2.new(.5,-230,.5,-210);frame.BackgroundColor3=Color3.fromRGB(24,24,30);frame.BorderSizePixel=0;frame.Parent=gui
  local bar=Instance.new('TextButton');bar.Size=UDim2.new(1,-30,0,24);bar.BackgroundColor3=Color3.fromRGB(40,40,52);bar.BorderSizePixel=0;bar.Text='Skin inventory (left click equips, right click favourites)';bar.TextColor3=Color3.new(1,1,1);bar.TextSize=12;bar.Font=Enum.Font.Code;bar.AutoButtonColor=false;bar.Parent=frame
  local close=Instance.new('TextButton');close.Size=UDim2.fromOffset(30,24);close.Position=UDim2.new(1,-30,0,0);close.BackgroundColor3=Color3.fromRGB(110,40,50);close.BorderSizePixel=0;close.Text='X';close.TextColor3=Color3.new(1,1,1);close.Parent=frame
  close.MouseButton1Click:Connect(destroy)
  scroll=Instance.new('ScrollingFrame');scroll.Size=UDim2.new(1,-16,1,-34);scroll.Position=UDim2.fromOffset(8,28);scroll.BackgroundTransparency=1;scroll.BorderSizePixel=0;scroll.ScrollBarThickness=6;scroll.AutomaticCanvasSize=Enum.AutomaticSize.Y;scroll.CanvasSize=UDim2.new();scroll.Parent=frame
  local grid=Instance.new('UIGridLayout');grid.CellSize=UDim2.fromOffset(104,138);grid.CellPadding=UDim2.fromOffset(8,8);grid.SortOrder=Enum.SortOrder.LayoutOrder;grid.Parent=scroll
  local pad=Instance.new('UIPadding');pad.PaddingTop=UDim.new(0,4);pad.PaddingLeft=UDim.new(0,4);pad.Parent=scroll
  local UIS=h.UserInputService;local drag,origin,start
  bar.InputBegan:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=true;start=UIS:GetMouseLocation();origin=frame.Position end end)
  UIS.InputEnded:Connect(function(input)if input.UserInputType==Enum.UserInputType.MouseButton1 then drag=false end end)
  UIS.InputChanged:Connect(function(input)
   if drag and input.UserInputType==Enum.UserInputType.MouseMovement then local m=UIS:GetMouseLocation();frame.Position=UDim2.new(origin.X.Scale,origin.X.Offset+m.X-start.X,origin.Y.Scale,origin.Y.Offset+m.Y-start.Y)end
  end)
  self.open=true;rebuild()
 end
 function self:toggle()if gui then destroy()else build()end end
 function self:step(now)
  if not gui or now<(self.nextAt or 0)then return end;self.nextAt=now+.4
  local v=h.values
  local key=table.concat({v.SkinInvType,v.SkinRarityFilter,v.SkinSearch,tostring(v.SkinFavOnly),v.SkinKnife,v.SkinGun,extras.version},'|')
  if key~=lastKey then lastKey=key;local ok,err=pcall(rebuild);if not ok then h:fail('Skin inventory',tostring(err))end end
 end
 h.cleanups[#h.cleanups+1]=destroy
 return self
end
return SkinInventory
