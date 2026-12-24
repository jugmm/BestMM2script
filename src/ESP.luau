-- One render scheduler, pooled drawings, cached rig links, and throttled visibility rays.
local ESP={}
ESP.MAX_HIGHLIGHTS=31

-- Pure. A coin without a CoinID passes every filter, the same rule the farm uses.
function ESP.matchesFilter(id,filter)
 if filter==nil or filter=='All'or id==nil then return true end
 return tostring(id)==filter
end
-- Pure. The `limit` entries with the smallest .distance, nearest first; the input is not changed.
function ESP.nearest(entries,limit)
 local sorted=table.clone(entries);table.sort(sorted,function(a,b)return a.distance<b.distance end)
 if #sorted<=limit then return sorted end
 return table.move(sorted,1,limit,1,{})
end
local R6={{'Head','Torso'},{'Torso','Left Arm'},{'Torso','Right Arm'},{'Torso','Left Leg'},{'Torso','Right Leg'}}
local R15={{'Head','UpperTorso'},{'UpperTorso','LowerTorso'},{'UpperTorso','LeftUpperArm'},{'LeftUpperArm','LeftLowerArm'},{'LeftLowerArm','LeftHand'},
 {'UpperTorso','RightUpperArm'},{'RightUpperArm','RightLowerArm'},{'RightLowerArm','RightHand'},{'LowerTorso','LeftUpperLeg'},{'LeftUpperLeg','LeftLowerLeg'},
 {'LeftLowerLeg','LeftFoot'},{'LowerTorso','RightUpperLeg'},{'RightUpperLeg','RightLowerLeg'},{'RightLowerLeg','RightFoot'}}
function ESP.new(h)
 local self={h=h,pool={},elapsed=0,objectAt=0,frames=0,rays=0}
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local CoreGui=game:GetService('CoreGui')
 local function place(instance,fallback)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=fallback or h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 local function frame(parent)
  local f=Instance.new('Frame');f.BackgroundTransparency=1;f.BorderSizePixel=0;f.Parent=parent;return f
 end
 local function line(parent)
  local f=frame(parent);f.BackgroundTransparency=0;f.AnchorPoint=Vector2.new(.5,.5)
  local outline=Instance.new('UIStroke');outline.Name='DarkOutline';outline.Color=Color3.new();outline.Thickness=1;outline.Enabled=false;outline.Parent=f
  return f
 end
 local function label(parent,align)
  local f=Instance.new('TextLabel');f.BackgroundTransparency=1;f.TextWrapped=false;f.TextXAlignment=align or Enum.TextXAlignment.Left
  if h.font then f.FontFace=h.font.Regular else f.Font=Enum.Font.GothamMedium end
  f.Parent=parent;return f
 end
 local function segment(f,a,b,color,width)
  local d=b-a;f.Position=UDim2.fromOffset((a.X+b.X)/2,(a.Y+b.Y)/2);f.Size=UDim2.fromOffset(d.Magnitude,width);f.Rotation=math.deg(math.atan2(d.Y,d.X));f.BackgroundColor3=color;f.Visible=true
 end
 local function build(player,char)
  local row={character=char,links={},visibleAt=0,visible=true}
  row.root=frame(gui)
  row.fill=frame(row.root);row.fill.BackgroundTransparency=1
  row.stroke=Instance.new('UIStroke');row.stroke.Parent=row.fill
  row.glow=Instance.new('UIShadow');row.glow.BlurRadius=UDim.new(0,18);row.glow.Parent=row.fill
  local middle=Enum.TextXAlignment.Center
  row.name=label(row.root,middle);row.flags=label(row.root);row.dist=label(row.root,middle);row.tool=label(row.root,middle)
  row.healthNumber=label(row.root,Enum.TextXAlignment.Right)
  row.healthTrack=frame(row.root);row.healthTrack.BackgroundTransparency=.4;row.healthTrack.BackgroundColor3=Color3.new()
  local trackStroke=Instance.new('UIStroke');trackStroke.Color=Color3.new();trackStroke.Parent=row.healthTrack
  row.healthClip=frame(row.root);row.healthClip.AnchorPoint=Vector2.new(0,1);row.healthClip.ClipsDescendants=true
  row.healthFill=frame(row.healthClip);row.healthFill.AnchorPoint=Vector2.new(0,1);row.healthFill.Position=UDim2.fromScale(0,1);row.healthFill.BackgroundTransparency=0;row.healthFill.BackgroundColor3=Color3.new(1,1,1)
  local ramp=Instance.new('UIGradient');ramp.Rotation=90
  ramp.Color=ColorSequence.new({ColorSequenceKeypoint.new(0,Color3.fromRGB(0,255,0)),ColorSequenceKeypoint.new(.5,Color3.fromRGB(255,165,0)),ColorSequenceKeypoint.new(1,Color3.fromRGB(255,0,0))});ramp.Parent=row.healthFill
  row.arrow=label(row.root);row.arrow.Text='^';row.arrow.TextSize=20;row.arrow.Size=UDim2.fromOffset(24,24);row.arrow.AnchorPoint=Vector2.new(.5,.5)
  row.lines={};row.bones={};for i=1,8 do row.lines[i]=line(row.root)end
  row.trace=line(row.root)
  for _,pair in ipairs(char:FindFirstChild('UpperTorso')and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2]);if a and b then row.links[#row.links+1]={a,b};row.bones[#row.bones+1]=line(row.root)end
  end
  row.highlight=Instance.new('Highlight');row.highlight.Name='MM2HubHighlight';row.highlight.Adornee=char;row.highlight.Enabled=false;place(row.highlight,gui)
  self.pool[player]=row;return row
 end
 local function remove(player)
  local r=self.pool[player];if r then r.highlight:Destroy();r.root:Destroy();self.pool[player]=nil end
 end
 scope:connect(h.Players.PlayerRemoving,remove)
 local function color(role)
  local v=h.values;return role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or role=='Hero'and v.HeroColor or role=='Innocent'and v.InnocentColor or v.UnknownColor
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true
 local corners={Vector3.new(-1,-1,-1),Vector3.new(-1,-1,1),Vector3.new(-1,1,-1),Vector3.new(-1,1,1),Vector3.new(1,-1,-1),Vector3.new(1,-1,1),Vector3.new(1,1,-1),Vector3.new(1,1,1)}
 function self:draw(player,camera,now)
  local v=h.values;local char,root,hum=h:avatar(player);local role,alive=h:role(player)
  local row=self.pool[player]
  if row and row.character~=char then remove(player);row=nil end
  local range=root and(root.Position-camera.CFrame.Position).Magnitude or math.huge
  if not char or not alive or not v.ESP or range>v.ESPRange or not v['Show'..tostring(role):gsub(' ','')]then
   if row then row.root.Visible=false;row.highlight.Enabled=false end;return
  end
  row=row or build(player,char);row.root.Visible=true
  local c=color(role)
  if v.Visibility and now>=row.visibleAt then
   row.visibleAt=now+.2;ray.FilterDescendantsInstances={h.me.Character,gui}
   local target=char:FindFirstChild('Head')or root
   local hit=h.world:Raycast(camera.CFrame.Position,target.Position-camera.CFrame.Position,ray);self.rays+=1
   row.visible=not hit or hit.Instance:IsDescendantOf(char)
  elseif not v.Visibility then row.visible=true end
  if v.Visibility and not v.DimHidden and not row.visible then row.root.Visible=false;row.highlight.Enabled=false;return end
  local alpha=not row.visible and v.DimHidden and .55 or 0
  if alpha>0 then c=c:Lerp(Color3.fromRGB(120,125,140),.4)end
  row.highlight.Enabled=v.Chams
  row.highlight.FillColor=c;row.highlight.OutlineColor=c
  row.highlight.FillTransparency=1-v.ChamAlpha/100
  row.highlight.OutlineTransparency=v.ChamOutline and .1 or 1
  row.highlight.DepthMode=v.ChamsThrough and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  local p,onscreen=camera:WorldToViewportPoint(root.Position)
  for _,f in ipairs(row.lines)do f.Visible=false end
  for _,f in ipairs(row.bones)do f.Visible=false end
  row.fill.Visible=false;row.name.Visible=false;row.flags.Visible=false;row.dist.Visible=false;row.tool.Visible=false;row.healthTrack.Visible=false;row.healthClip.Visible=false;row.healthNumber.Visible=false;row.trace.Visible=false;row.arrow.Visible=false
  if not onscreen or p.Z<=0 then
   if v.Offscreen then
    local view=camera.ViewportSize;local delta=Vector2.new(p.X-view.X/2,p.Y-view.Y/2);if p.Z<=0 then delta=-delta end
    if delta.Magnitude>.01 then local unit=delta.Unit;local radius=math.max(20,math.min(view.X,view.Y)/2-40);row.arrow.Position=UDim2.fromOffset(view.X/2+unit.X*radius,view.Y/2+unit.Y*radius);row.arrow.Rotation=math.deg(math.atan2(unit.Y,unit.X))+90;row.arrow.TextColor3=c;row.arrow.Visible=true end
   end;return
  end
  local height=math.clamp(hum.HipHeight*2+root.Size.Y+2,5,10)
  local minimum,maximum=Vector2.new(math.huge,math.huge),Vector2.new(-math.huge,-math.huge)
  for _,offset in ipairs(corners)do
   local point=root.CFrame:PointToWorldSpace(Vector3.new(offset.X*2,offset.Y*height/2,offset.Z*1.5));local projected=camera:WorldToViewportPoint(point)
   if projected.Z<=.1 then return end
   minimum=Vector2.new(math.min(minimum.X,projected.X),math.min(minimum.Y,projected.Y));maximum=Vector2.new(math.max(maximum.X,projected.X),math.max(maximum.Y,projected.Y))
  end
  local x,y,w,hh=minimum.X,minimum.Y,maximum.X-minimum.X,maximum.Y-minimum.Y
  local full=v.Boxes and v.BoxStyle=='Full'
  row.fill.Position=UDim2.fromOffset(x,y);row.fill.Size=UDim2.fromOffset(w,hh);row.fill.BackgroundColor3=c
  row.fill.BackgroundTransparency=v.BoxFill and 1-v.FillAlpha/100 or 1
  row.fill.Visible=v.Boxes or v.BoxFill
  row.stroke.Enabled=full;row.stroke.Color=c;row.stroke.Thickness=v.BoxThickness;row.stroke.Transparency=alpha
  row.glow.Color=c;row.glow.Transparency=(full and v.BoxGlow)and .75+alpha*.25 or 1
  local function drawLine(i,a,b)segment(row.lines[i],a,b,c,v.BoxThickness);row.lines[i].BackgroundTransparency=alpha;row.lines[i].DarkOutline.Enabled=v.Outline;row.lines[i].DarkOutline.Transparency=alpha end
  if v.Boxes and v.BoxStyle=='Corners'then
   local xx,yy=w*v.CornerLength/100,hh*v.CornerLength/100
   drawLine(1,minimum,minimum+Vector2.new(xx,0));drawLine(2,minimum,minimum+Vector2.new(0,yy))
   drawLine(3,Vector2.new(x+w,y),Vector2.new(x+w-xx,y));drawLine(4,Vector2.new(x+w,y),Vector2.new(x+w,y+yy))
   drawLine(5,Vector2.new(x,y+hh),Vector2.new(x+xx,y+hh));drawLine(6,Vector2.new(x,y+hh),Vector2.new(x,y+hh-yy))
   drawLine(7,maximum,maximum-Vector2.new(xx,0));drawLine(8,maximum,maximum-Vector2.new(0,yy))
  end
  -- Same layout as the menu preview: name above, role flag to the right, distance and tool underneath, health bar on the left.
  for _,f in ipairs({row.name,row.flags,row.dist,row.tool,row.healthNumber})do f.TextSize=v.TextSize;f.TextStrokeTransparency=v.Outline and 0 or 1;f.TextTransparency=alpha end
  row.name.TextColor3=c;row.flags.TextColor3=c;row.dist.TextColor3=Color3.new(1,1,1);row.tool.TextColor3=Color3.new(1,1,1);row.healthNumber.TextColor3=Color3.new(1,1,1)
  row.name.Visible=v.Names;row.name.Position=UDim2.fromOffset(x+w/2-140,y-17);row.name.Size=UDim2.fromOffset(280,12)
  row.name.Text=v.NameMode=='Username'and player.Name or v.NameMode=='Both'and(player.DisplayName..' (@'..player.Name..')')or player.DisplayName
  row.flags.Visible=v.RoleText;row.flags.Text=tostring(role);row.flags.Position=UDim2.fromOffset(x+w+6,y-2);row.flags.Size=UDim2.fromOffset(90,12)
  local below=y+hh+4
  row.dist.Visible=v.Distance;row.dist.Text=math.floor(range)..'st';row.dist.Position=UDim2.fromOffset(x+w/2-70,below);row.dist.Size=UDim2.fromOffset(140,12)
  if v.Distance then below+=15 end
  local tool=v.Weapons and char:FindFirstChildOfClass('Tool')
  row.tool.Visible=v.Weapons==true;row.tool.Text=tool and tool.Name or'none';row.tool.Position=UDim2.fromOffset(x+w/2-70,below);row.tool.Size=UDim2.fromOffset(140,12)
  if v.Health then
   local ratio=math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1)
   row.healthTrack.Visible=true;row.healthTrack.Position=UDim2.fromOffset(x-7,y);row.healthTrack.Size=UDim2.fromOffset(2,hh);row.healthTrack.BackgroundTransparency=.4+alpha*.6
   row.healthClip.Visible=ratio>0;row.healthClip.Position=UDim2.fromOffset(x-7,y+hh);row.healthClip.Size=UDim2.fromOffset(2,math.max(1,hh*ratio));row.healthFill.Size=UDim2.new(1,0,0,hh)
  end
  row.healthNumber.Visible=v.HealthNumber;row.healthNumber.Text=tostring(math.ceil(hum.Health));row.healthNumber.Position=UDim2.fromOffset(x-48,y-2);row.healthNumber.Size=UDim2.fromOffset(34,12)
  if v.Skeleton then
   for i,pair in ipairs(row.links)do if pair[1].Parent and pair[2].Parent then
    local a,va=camera:WorldToViewportPoint(pair[1].Position);local b,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then segment(row.bones[i],Vector2.new(a.X,a.Y),Vector2.new(b.X,b.Y),c,v.BoneWidth)end
   end end
  end
  if v.Tracers then local view=camera.ViewportSize;local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y);segment(row.trace,from,Vector2.new(x+w/2,y+hh),c,v.LineWidth)end
 end
 -- Dropped gun and coin overlays, parented to CoreGui with PlayerGui as the fallback, as in the working reference version.
 local CollectionService=game:GetService('CollectionService')
 local gunBillboard,gunHighlight
 local function clearGun()
  if gunBillboard then pcall(function()gunBillboard:Destroy()end);gunBillboard=nil end
  if gunHighlight then pcall(function()gunHighlight:Destroy()end);gunHighlight=nil end
 end
 function self:gunOverlay()
  if not h.values.GunESP then clearGun();return end
  local _,part=h:gunDrop()
  if not part or not part.Parent then clearGun();return end
  local gold=Color3.fromRGB(255,210,60)
  if not gunBillboard or not gunBillboard.Parent then
   gunBillboard=Instance.new('BillboardGui');gunBillboard.Name='MM2HubGunESP';gunBillboard.Size=UDim2.fromOffset(120,28);gunBillboard.StudsOffsetWorldSpace=Vector3.new(0,2,0);gunBillboard.AlwaysOnTop=true
   local text=label(gunBillboard,Enum.TextXAlignment.Center);text.Size=UDim2.fromScale(1,1);text.Text='GUN';text.TextSize=14;text.TextColor3=gold;text.TextStrokeTransparency=.4
   if not place(gunBillboard)then gunBillboard:Destroy();gunBillboard=nil;return end
  end
  gunBillboard.Adornee=part
  if not gunHighlight or not gunHighlight.Parent then
   gunHighlight=Instance.new('Highlight');gunHighlight.Name='MM2HubGunHighlight';gunHighlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
   gunHighlight.FillColor=gold;gunHighlight.OutlineColor=gold;gunHighlight.FillTransparency=.4;gunHighlight.OutlineTransparency=0
   if not place(gunHighlight)then gunHighlight:Destroy();gunHighlight=nil;return end
  end
  if gunHighlight.Adornee~=part then gunHighlight.Adornee=part end
 end

 -- Roblox draws at most 31 Highlights, so the 31 nearest coins get one each. Adornee follows its part, so no per-frame work.
 local pool,containers,containersAt,shown={},{},0,0
 local function coinId(coin)
  local id=coin:GetAttribute('CoinID');if id~=nil then return id end
  local visual=coin:FindFirstChild('CoinVisual');return visual and visual:GetAttribute('CoinID')or nil
 end
 local function liveCoin(coin)
  if not coin or not coin.Parent or not coin:IsA('BasePart')or not coin:FindFirstChild('TouchInterest')then return false end
  if coin:GetAttribute('Collected')or coin:GetAttribute('Delete')or coin:GetAttribute('RoundEnd')then return false end
  local visual=coin:FindFirstChild('CoinVisual')
  return not(visual and(visual:GetAttribute('Collected')or visual:GetAttribute('Delete')or visual:GetAttribute('RoundEnd')))
 end
 local function coinContainers(now)
  if now-containersAt<.5 then return containers end
  containersAt=now;local found,seen={},{}
  for _,o in ipairs(h.world:GetChildren())do
   local bin=o:FindFirstChild('CoinContainer');if bin and not seen[bin]then seen[bin]=true;found[#found+1]=bin end
  end
  local ok,tagged=pcall(CollectionService.GetTagged,CollectionService,'ServerCoinPart')
  if ok and type(tagged)=='table'then for _,coin in ipairs(tagged)do
   local bin=coin.Parent
   if bin and not seen[bin]and bin~=h.world and bin:IsDescendantOf(h.world)then seen[bin]=true;found[#found+1]=bin end
  end end
  containers=found;return found
 end
 local function clearCoins()
  for _,hl in pairs(pool)do if hl.Parent then hl.Enabled=false;hl.Adornee=nil end end
  shown=0
 end
 local function coinHighlight(index)
  local existing=pool[index];if existing and existing.Parent then return existing end
  local hl=Instance.new('Highlight');hl.Name='MM2HubCoinESP';hl.Enabled=false
  if not place(hl)then hl:Destroy();return nil end
  pool[index]=hl;return hl
 end
 function self:coinOverlay(now)
  local v=h.values
  if not v.CoinESP then if shown>0 then clearCoins()end;return end
  -- Measured from the camera, so coins still show while you are dead, spectating or waiting in the lobby.
  local camera=h.world.CurrentCamera;if not camera then clearCoins();return end
  local origin=camera.CFrame.Position;local limit=v.CoinRange>=2000 and math.huge or v.CoinRange
  local entries={}
  for _,bin in ipairs(coinContainers(now))do if bin.Parent then
   for _,coin in ipairs(bin:GetChildren())do
    if liveCoin(coin)and ESP.matchesFilter(coinId(coin),v.CoinESPFilter)then
     local d=(coin.Position-origin).Magnitude
     -- NaN fails the comparison below, and would otherwise poison the sort
     if d==d and d<=limit then entries[#entries+1]={part=coin,distance=d}end
    end
   end
  end end
  local coins=ESP.nearest(entries,ESP.MAX_HIGHLIGHTS);shown=#coins
  local color=v.CoinESPColor;local fill=1-v.CoinESPFill/100;local outline=1-v.CoinESPOutline/100
  local depth=v.CoinESPWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  for index=1,ESP.MAX_HIGHLIGHTS do
   local entry=coins[index]
   if entry then
    local hl=coinHighlight(index)
    if hl then
     hl.FillColor=color;hl.OutlineColor=color;hl.FillTransparency=fill;hl.OutlineTransparency=outline;hl.DepthMode=depth
     if hl.Adornee~=entry.part then hl.Adornee=entry.part end
     hl.Enabled=true
    end
   else
    local hl=pool[index];if hl and hl.Parent and hl.Enabled then hl.Enabled=false;hl.Adornee=nil end
   end
  end
 end
 function self:objects(now)self:gunOverlay();self:coinOverlay(now)end
 scope:connect(h.RunService.PreRender,function(dt)
  self.elapsed+=dt;if self.elapsed<1/h.values.ESPHertz then return end;self.elapsed=0
  local camera=h.world.CurrentCamera;if not camera then return end
  local now=os.clock();self.frames+=1
  for _,player in ipairs(h.roster)do if player~=h.me then self:draw(player,camera,now)end end
  if now>=self.objectAt then self.objectAt=now+.1;self:objects(now)end
 end)
 h.cleanups[#h.cleanups+1]=function()
  for player in pairs(self.pool)do remove(player)end
  clearGun();for i,hl in pairs(pool)do pcall(function()hl:Destroy()end);pool[i]=nil end
 end
 return self
end
return ESP
