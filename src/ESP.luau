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
 local self={h=h,pool={},objectAt=0,frames=0,rays=0}
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local CoreGui=game:GetService('CoreGui')
 local function place(instance,fallback)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=fallback or h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 -- Everything on screen for a player is a Drawing object in the same style as the menu: black outlined boxes, a health bar on the left,
 -- Plex text with a black outline, thin skeleton lines and filled arrows. Objects are created once per player and reused.
 local DrawingLib=type(getgenv)=='function'and getgenv().Drawing or nil
 local drawn={}
 local function drawing(kind,props)
  if not DrawingLib or not DrawingLib.new then return nil end
  local ok,object=pcall(DrawingLib.new,kind);if not ok or not object then return nil end
  for key,value in pairs(props)do pcall(function()object[key]=value end)end
  drawn[#drawn+1]=object;return object
 end
 local BLACK,WHITE,RED,GREEN=Color3.new(0,0,0),Color3.new(1,1,1),Color3.fromRGB(255,0,0),Color3.fromRGB(0,255,0)
 local function text(centered)return drawing('Text',{Size=13,Center=centered~=false,Outline=true,OutlineColor=BLACK,Font=2,Color=WHITE,Visible=false})end
 local function build(player,char)
  local row={character=char,links={},bones={},all={},on={},mark={},frame=0,visibleAt=0,partsAt=0,visible=true,cornerBack={},corner={}}
  local function mk(object)row.all[#row.all+1]=object;return object end
  row.fill=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  row.outer=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  row.box=mk(drawing('Square',{Filled=false,Thickness=1,Visible=false}))
  row.inner=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  for i=1,8 do
   row.cornerBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}));row.corner[i]=mk(drawing('Line',{Thickness=1,Visible=false}))
  end
  row.barBack=mk(drawing('Square',{Filled=true,Thickness=0,Color=BLACK,Visible=false}))
  row.bar=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  row.name,row.dist,row.tool,row.hp=mk(text()),mk(text()),mk(text()),mk(text());row.flag=mk(text(false))
  row.trace=mk(drawing('Line',{Thickness=1,Visible=false}))
  row.arrowBack=mk(drawing('Triangle',{Filled=false,Thickness=2,Color=BLACK,Visible=false}))
  row.arrow=mk(drawing('Triangle',{Filled=true,Thickness=1,Visible=false}))
  for _,pair in ipairs(char:FindFirstChild('UpperTorso')and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2])
   if a and b then row.links[#row.links+1]={a,b}end
  end
  -- Every dark backing line is made before any colored bone, so no backing can cover a neighbouring bone.
  row.boneBack={}
  for i=1,#row.links do row.boneBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}))end
  for i=1,#row.links do row.bones[i]=mk(drawing('Line',{Thickness=1,Visible=false}))end
  row.highlight=Instance.new('Highlight');row.highlight.Name='MM2HubHighlight';row.highlight.Adornee=char;row.highlight.Enabled=false;place(row.highlight,gui)
  self.pool[player]=row;return row
 end
 -- A frame marks what it uses; finish() hides the rest. Visible is only written when it changes.
 local function begin(row)row.frame+=1 end
 local function use(row,object)
  row.mark[object]=row.frame
  if not row.on[object]then row.on[object]=true;object.Visible=true end
  return object
 end
 local function finish(row)
  for _,object in ipairs(row.all)do if row.on[object]and row.mark[object]~=row.frame then row.on[object]=false;object.Visible=false end end
 end
 local function remove(player)
  local r=self.pool[player];if not r then return end
  r.highlight:Destroy()
  for _,object in ipairs(r.all)do pcall(function()object:Remove()end)end
  self.pool[player]=nil
 end
 scope:connect(h.Players.PlayerRemoving,remove)
 local function color(role)
  local v=h.values;return role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or role=='Hero'and v.HeroColor or role=='Innocent'and v.InnocentColor or v.UnknownColor
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true

 -- The box is built from the body parts themselves: each part's center is projected and padded by its own projected radius. At the same instant
 -- this stays within a few percent of projecting every part corner (measured at 1.7% in height, 8% narrow before the 5% pad), where a box measured in the root's space came out 7% to 22% too wide.
 local function bodyParts(char,root)
  local list={}
  for _,part in ipairs(char:GetChildren())do
   if part:IsA('BasePart')and part~=root then list[#list+1]={part=part,radius=math.max(part.Size.X,part.Size.Y,part.Size.Z)/2*1.05}end
  end
  return list
 end
 function self:draw(player,camera,now)
  if not DrawingLib then h:fail('ESP','This executor has no Drawing API');return end
  local v=h.values;local char,root,hum=h:avatar(player);local role,alive=h:role(player)
  local row=self.pool[player]
  if row and row.character~=char then remove(player);row=nil end
  local range=root and(root.Position-camera.CFrame.Position).Magnitude or math.huge
  if not char or not alive or not v.ESP or range>v.ESPRange or not v['Show'..tostring(role):gsub(' ','')]then
   if row then begin(row);finish(row);row.highlight.Enabled=false end;return
  end
  row=row or build(player,char);begin(row)
  local c=color(role)
  if v.Visibility and now>=row.visibleAt then
   row.visibleAt=now+.2;ray.FilterDescendantsInstances={h.me.Character}
   local target=char:FindFirstChild('Head')or root
   local hit=h.world:Raycast(camera.CFrame.Position,target.Position-camera.CFrame.Position,ray);self.rays+=1
   row.visible=not hit or hit.Instance:IsDescendantOf(char)
  elseif not v.Visibility then row.visible=true end
  if v.Visibility and not v.DimHidden and not row.visible then finish(row);row.highlight.Enabled=false;return end
  local dim=not row.visible and v.DimHidden
  if dim then c=c:Lerp(Color3.fromRGB(120,125,140),.4)end
  local opacity=dim and .45 or 1
  row.highlight.Enabled=v.Chams
  row.highlight.FillColor=c;row.highlight.OutlineColor=c
  row.highlight.FillTransparency=1-v.ChamAlpha/100
  row.highlight.OutlineTransparency=v.ChamOutline and .1 or 1
  row.highlight.DepthMode=v.ChamsThrough and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  local p,onscreen=camera:WorldToViewportPoint(root.Position)
  if not onscreen or p.Z<=0 then
   if v.Offscreen then
    local view=camera.ViewportSize;local middle=Vector2.new(view.X/2,view.Y/2);local delta=Vector2.new(p.X,p.Y)-middle;if p.Z<=0 then delta=-delta end
    if delta.Magnitude>.01 then
     local u=delta.Unit;local center=middle+u*math.max(40,math.min(view.X,view.Y)/2-50);local side=Vector2.new(-u.Y,u.X)
     local tip,left,right=center+u*13,center-u*7+side*10,center-u*7-side*10
     for _,object in ipairs({row.arrowBack,row.arrow})do
      use(row,object);object.PointA=tip;object.PointB=left;object.PointC=right;object.Transparency=opacity
     end
     row.arrow.Color=c
    end
   end
   finish(row);return
  end
  -- A bounding box around the visible body parts, tracked every frame so it follows crouching, jumping and tilting.
  if not row.parts or now>=row.partsAt then row.partsAt=now+1;row.parts=bodyParts(char,root)end
  local scale=camera.ViewportSize.Y/(2*math.tan(math.rad(camera.FieldOfView)/2))
  -- Screen Stretch widens the picture sideways (see Optimizer), so a body part's width grows with it while its height does not.
  local sideways=v.Stretch>0 and 1+v.Stretch/200 or 1
  local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
  for _,entry in ipairs(row.parts)do
   local part=entry.part
   if part.Parent then
    local projected=camera:WorldToViewportPoint(part.Position)
    if projected.Z>.1 then
     local radius=entry.radius*scale/projected.Z;local across=radius*sideways
     if projected.X-across<minX then minX=projected.X-across end;if projected.X+across>maxX then maxX=projected.X+across end
     if projected.Y-radius<minY then minY=projected.Y-radius end;if projected.Y+radius>maxY then maxY=projected.Y+radius end
    end
   end
  end
  if minX==math.huge then finish(row);return end
  local x,y=math.floor(minX),math.floor(minY);local w,hh=math.floor(maxX-minX),math.floor(maxY-minY)
  if hh<=0 or w<=0 then finish(row);return end
  local outline=v.Outline
  if v.BoxFill then
   local fill=use(row,row.fill);fill.Position=Vector2.new(x,y);fill.Size=Vector2.new(w,hh);fill.Color=c;fill.Transparency=v.FillAlpha/100*opacity
  end
  if v.Boxes and v.BoxStyle=='Full'then
   if outline then
    local outer,inner=use(row,row.outer),use(row,row.inner)
    outer.Position=Vector2.new(x-1,y-1);outer.Size=Vector2.new(w+2,hh+2);outer.Transparency=opacity
    inner.Position=Vector2.new(x+1,y+1);inner.Size=Vector2.new(w-2,hh-2);inner.Transparency=opacity
   end
   local box=use(row,row.box);box.Position=Vector2.new(x,y);box.Size=Vector2.new(w,hh);box.Color=c;box.Thickness=v.BoxThickness;box.Transparency=opacity
  elseif v.Boxes then
   local xx,yy=w*v.CornerLength/100,hh*v.CornerLength/100
   local segments={{x,y,x+xx,y},{x,y,x,y+yy},{x+w,y,x+w-xx,y},{x+w,y,x+w,y+yy},{x,y+hh,x+xx,y+hh},{x,y+hh,x,y+hh-yy},{x+w,y+hh,x+w-xx,y+hh},{x+w,y+hh,x+w,y+hh-yy}}
   for i,seg in ipairs(segments)do
    if outline then local back=use(row,row.cornerBack[i]);back.From=Vector2.new(seg[1],seg[2]);back.To=Vector2.new(seg[3],seg[4]);back.Thickness=v.BoxThickness+2;back.Transparency=opacity end
    local line=use(row,row.corner[i]);line.From=Vector2.new(seg[1],seg[2]);line.To=Vector2.new(seg[3],seg[4]);line.Color=c;line.Thickness=v.BoxThickness;line.Transparency=opacity
   end
  end
  local size=v.TextSize+2
  local function put(object,value,px,py,tint)
   use(row,object);object.Text=value;object.Size=size;object.Position=Vector2.new(px,py);object.Color=tint or WHITE;object.Outline=outline;object.Transparency=opacity
  end
  if v.Names then
   put(row.name,v.NameMode=='Username'and player.Name or v.NameMode=='Both'and(player.DisplayName..' (@'..player.Name..')')or player.DisplayName,x+w/2,y-size-3)
  end
  -- The role tag sits against the box's right edge, level with its top edge, so it reads as part of the box.
  if v.RoleText then put(row.flag,tostring(role),x+w+(outline and 3 or 2),y,c)end
  local below=y+hh+2
  if v.Distance then put(row.dist,math.floor(range)..'st',x+w/2,below);below+=size end
  if v.Weapons then local tool=char:FindFirstChildOfClass('Tool');put(row.tool,tool and tool.Name or'none',x+w/2,below)end
  if v.Health or v.HealthNumber then
   local ratio=math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1);local fillHeight=math.max(1,math.floor(hh*ratio));local top=y+hh-fillHeight
   if v.Health then
    if outline then local back=use(row,row.barBack);back.Position=Vector2.new(x-8,y-1);back.Size=Vector2.new(5,hh+2);back.Transparency=opacity end
    local bar=use(row,row.bar);bar.Position=Vector2.new(x-7,top);bar.Size=Vector2.new(3,fillHeight);bar.Color=RED:Lerp(GREEN,ratio);bar.Transparency=opacity
   end
   if v.HealthNumber then
    local object=use(row,row.hp);object.Text=tostring(math.ceil(hum.Health));object.Size=math.max(8,size-3);object.Position=Vector2.new(x-(v.Health and 18 or 10),top-6)
    object.Color=WHITE;object.Outline=outline;object.Transparency=opacity
   end
  end
  if v.Skeleton then
   for i,pair in ipairs(row.links)do if pair[1].Parent and pair[2].Parent then
    local a,va=camera:WorldToViewportPoint(pair[1].Position);local b,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then
     if outline then local back=use(row,row.boneBack[i]);back.From=Vector2.new(a.X,a.Y);back.To=Vector2.new(b.X,b.Y);back.Thickness=v.BoneWidth+2;back.Transparency=opacity end
     local bone=use(row,row.bones[i]);bone.From=Vector2.new(a.X,a.Y);bone.To=Vector2.new(b.X,b.Y);bone.Color=c;bone.Thickness=v.BoneWidth;bone.Transparency=opacity
    end
   end end
  end
  if v.Tracers then
   local view=camera.ViewportSize;local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y)
   local trace=use(row,row.trace);trace.From=from;trace.To=Vector2.new(x+w/2,y+hh);trace.Color=c;trace.Thickness=v.LineWidth;trace.Transparency=opacity
  end
  finish(row)
 end
 -- Dropped gun and coin overlays. Highlights and billboards sit in CoreGui (PlayerGui as fallback). Roblox draws at most 31
 -- Highlights at once, shared with the player chams, so the coin pool only gets what chams and the gun leave free.
 -- Screen-space Drawing markers do not depend on any of that and are always on top.
 local CollectionService=game:GetService('CollectionService')
 local gunHighlight,gunPart
 local function clearGun()
  gunPart=nil
  if gunHighlight then pcall(function()gunHighlight:Destroy()end);gunHighlight=nil end
 end
 function self:gunOverlay()
  if not h.values.GunESP then clearGun();return end
  local _,part=h:gunDrop()
  if not part or not part.Parent then clearGun();return end
  gunPart=part
  local v=h.values;local tint=v.GunESPColor
  if not gunHighlight or not gunHighlight.Parent then
   gunHighlight=Instance.new('Highlight');gunHighlight.Name='MM2HubGunHighlight'
   if not place(gunHighlight)then gunHighlight:Destroy();gunHighlight=nil end
  end
  if gunHighlight then
   -- same look as the player chams
   gunHighlight.FillColor=tint;gunHighlight.OutlineColor=tint;gunHighlight.FillTransparency=1-v.ChamAlpha/100;gunHighlight.OutlineTransparency=v.ChamOutline and .1 or 1
   gunHighlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
   if gunHighlight.Adornee~=part then gunHighlight.Adornee=part end
  end
 end

 local pool,containers,containersAt,shown={},{},0,0
 self.coinList={}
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
  shown=0;self.coinList={}
 end
 local function coinHighlight(index)
  local existing=pool[index];if existing and existing.Parent then return existing end
  local hl=Instance.new('Highlight');hl.Name='MM2HubCoinESP';hl.Enabled=false
  if not place(hl)then hl:Destroy();return nil end
  pool[index]=hl;return hl
 end
 function self:coinOverlay(now)
  local v=h.values
  if not v.CoinESP then if shown>0 or #self.coinList>0 then clearCoins()end;return end
  -- Measured from the camera, so coins still show while you are dead, spectating or waiting in the lobby.
  local camera=h.world.CurrentCamera;if not camera then clearCoins();return end
  local origin=camera.CFrame.Position;local limit=v.CoinRange>=2000 and math.huge or v.CoinRange
  -- Distance first (one property read per coin), liveness only for the coins that can make the cut.
  local entries={}
  for _,bin in ipairs(coinContainers(now))do if bin.Parent then
   for _,coin in ipairs(bin:GetChildren())do
    if coin:IsA('BasePart')then
     local d=(coin.Position-origin).Magnitude
     -- NaN fails the comparison below, and would otherwise poison the sort
     if d==d and d<=limit then entries[#entries+1]={part=coin,distance=d}end
    end
   end
  end end
  table.sort(entries,function(a,b)return a.distance<b.distance end)
  local list=table.create(60)
  for _,entry in ipairs(entries)do
   if liveCoin(entry.part)and ESP.matchesFilter(coinId(entry.part),v.CoinESPFilter)then list[#list+1]=entry;if #list>=60 then break end end
  end
  self.coinList=list
  local style=v.CoinESPStyle;local useHighlights=style~='Marker'
  local used=gunHighlight and 1 or 0
  for _,row in pairs(self.pool)do if row.highlight.Enabled then used+=1 end end
  local budget=useHighlights and math.max(0,ESP.MAX_HIGHLIGHTS-used)or 0
  local fill=1-v.CoinESPFill/100;local outline=1-v.CoinESPOutline/100
  local depth=v.CoinESPWalls and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
  shown=0
  for index=1,ESP.MAX_HIGHLIGHTS do
   local entry=index<=budget and self.coinList[index]or nil
   if entry then
    local hl=coinHighlight(index)
    if hl then
     -- event coins carry another CoinID than 'Coin'
     local id=coinId(entry.part);local color=id~=nil and id~='Coin'and v.CoinEventColor or v.CoinESPColor
     hl.FillColor=color;hl.OutlineColor=color;hl.FillTransparency=fill;hl.OutlineTransparency=outline;hl.DepthMode=depth
     local visual=entry.part:FindFirstChild('CoinVisual');local target=visual and visual:IsA('BasePart')and visual or entry.part
     if hl.Adornee~=target then hl.Adornee=target end
     hl.Enabled=true;shown+=1
    end
   else
    local hl=pool[index];if hl and hl.Parent and hl.Enabled then hl.Enabled=false;hl.Adornee=nil end
   end
  end
 end

 local markers={}
 function self:drawMarkers()
  local camera=h.world.CurrentCamera;local v=h.values
  local wantMarkers=v.CoinESP and v.CoinESPStyle~='Highlight'and camera~=nil
  local count=0
  if wantMarkers then
   for _,entry in ipairs(self.coinList)do
    local part=entry.part;if not part.Parent then continue end
    local point=camera:WorldToViewportPoint(part.Position)
    if point.Z>0 then
     count+=1;local dot=markers[count]
     if not dot then dot=drawing('Circle',{Radius=5,Filled=true,NumSides=16,Thickness=1});markers[count]=dot end
     if dot then dot.Position=Vector2.new(point.X,point.Y);local id=coinId(part);dot.Color=id~=nil and id~='Coin'and v.CoinEventColor or v.CoinESPColor;dot.Transparency=math.max(.25,v.CoinESPFill/100);dot.Visible=true end
    end
   end
  end
  for index=count+1,#markers do if markers[index]then markers[index].Visible=false end end
 end
 function self:objects(now)
  local ok,err=pcall(self.gunOverlay,self);if not ok then h:fail('Gun ESP',err)end
  if now>=(self.coinAt or 0)then self.coinAt=now+.2;ok,err=pcall(self.coinOverlay,self,now);if not ok then h:fail('Coin ESP',err)end end
 end
 -- Own connections: an error while drawing players must never stop the gun and coin overlays.
 scope:connect(h.RunService.Heartbeat,function()
  local now=os.clock();if now<self.objectAt then return end
  self.objectAt=now+.1;self:objects(now);if h.profile then h:prof('ESP objects',now)end
 end)
 scope:connect(h.RunService.PreRender,function()
  local ok,err=pcall(self.drawMarkers,self);if not ok then h:fail('ESP markers',err)end
 end)
 scope:connect(h.RunService.PreRender,function()
  local camera=h.world.CurrentCamera;if not camera then return end
  if not h.values.ESP then
   if self.drawing then self.drawing=false;for _,row in pairs(self.pool)do begin(row);finish(row);row.highlight.Enabled=false end end
   return
  end
  self.drawing=true
  local now=os.clock();self.frames+=1
  for _,player in ipairs(h.roster)do if player~=h.me then self:draw(player,camera,now)end end
  if h.profile then h:prof('ESP draw',now)end
 end)
 h.cleanups[#h.cleanups+1]=function()
  for player in pairs(self.pool)do remove(player)end
  clearGun();for i,hl in pairs(pool)do pcall(function()hl:Destroy()end);pool[i]=nil end
  for _,object in ipairs(drawn)do pcall(function()object:Remove()end)end;drawn={}
 end
 return self
end
return ESP
