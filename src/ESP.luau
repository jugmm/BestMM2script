-- One render pass per frame: every target is projected once into a screen box, the layout places every element from that box, and the
-- drawing slots are written far to near (Drawing objects have no ZIndex, so creation order is draw order and slot N always sits above slot N-1).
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
local MAX_BONES=14
local DIM=Color3.fromRGB(120,125,140)

function ESP.new(h,Style,Chams)
 local self={h=h,slots={},targets={},frames=0,rays=0,objectAt=0}
 self.StyleModule=Style;self.style=Style.new(h);self.chams=Chams.new(h,self.style)
 local style,chams=self.style,self.chams
 local scope=h.scope
 local gui=scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubESP';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.DisplayOrder=900000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;gui.Parent=h.me:WaitForChild('PlayerGui')
 local CoreGui=game:GetService('CoreGui')
 local function place(instance,fallback)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=fallback or h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 local DrawingLib=type(getgenv)=='function'and getgenv().Drawing or nil
 local drawn={}
 local function drawing(kind,props)
  if not DrawingLib or not DrawingLib.new then return nil end
  local ok,object=pcall(DrawingLib.new,kind);if not ok or not object then return nil end
  for key,value in pairs(props)do pcall(function()object[key]=value end)end
  drawn[#drawn+1]=object;return object
 end
 local BLACK,WHITE,RED,GREEN=Color3.new(0,0,0),Color3.new(1,1,1),Color3.fromRGB(255,0,0),Color3.fromRGB(0,255,0)
 local function text()return drawing('Text',{Size=13,Center=false,Outline=false,OutlineColor=BLACK,Font=2,Color=WHITE,Visible=false})end

 -- A slot is one target's worth of drawings. Creation order inside it is back to front: fill, box outlines, box, bone outlines, bones,
 -- health bar, then for each text a background, a shadow and the text itself, then the tracer and the arrow.
 local function newSlot()
  local row={all={},on={},mark={},frame=0,cornerBack={},corner={},boneBack={},bones={},bg={},shadow={},label={},links={}}
  local function mk(object)row.all[#row.all+1]=object;return object end
  row.mk=mk
  row.fill=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  row.outer=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  row.box=mk(drawing('Square',{Filled=false,Thickness=1,Visible=false}))
  row.inner=mk(drawing('Square',{Filled=false,Thickness=1,Color=BLACK,Visible=false}))
  for i=1,8 do row.cornerBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}));row.corner[i]=mk(drawing('Line',{Thickness=1,Visible=false}))end
  for i=1,MAX_BONES do row.boneBack[i]=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}))end
  for i=1,MAX_BONES do row.bones[i]=mk(drawing('Line',{Thickness=1,Visible=false}))end
  row.barBack=mk(drawing('Square',{Filled=true,Thickness=0,Color=BLACK,Visible=false}))
  row.bar=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
  for _,e in ipairs(Style.TEXT)do
   row.bg[e]=mk(drawing('Square',{Filled=true,Thickness=0,Visible=false}))
   row.shadow[e]=mk(text());row.label[e]=mk(text())
  end
  row.traceBack=mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}))
  row.trace=mk(drawing('Line',{Thickness=1,Visible=false}))
  row.arrowBack=mk(drawing('Triangle',{Filled=false,Thickness=2,Color=BLACK,Visible=false}))
  row.arrow=mk(drawing('Triangle',{Filled=true,Thickness=1,Visible=false}))
  return row
 end
 local function slotFor(rank)
  local slot=self.slots[rank];if not slot then slot=newSlot();self.slots[rank]=slot end;return slot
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
 -- Lines that only some box styles need are made the first time a style asks for them.
 local function lineSet(row,key,count)
  local front,back=row[key],row[key..'Back']
  if not front then front,back={},{};row[key],row[key..'Back']=front,back end
  for i=#front+1,count do back[i]=row.mk(drawing('Line',{Thickness=3,Color=BLACK,Visible=false}));front[i]=row.mk(drawing('Line',{Thickness=1,Visible=false}))end
  return front,back
 end
 local function forget(player)
  self.targets[player]=nil;chams:untrack(player)
 end
 scope:connect(h.Players.PlayerRemoving,forget)
 local function color(role)
  local v=h.values;return role=='Murderer'and v.MurdererColor or role=='Sheriff'and v.SheriffColor or role=='Hero'and v.HeroColor or role=='Innocent'and v.InnocentColor or v.UnknownColor
 end
 local ray=RaycastParams.new();ray.FilterType=Enum.RaycastFilterType.Exclude;ray.RespectCanCollide=true

 -- The box is built from the body parts themselves: each part's center is projected and padded by its own projected radius.
 -- Hats, tools and other accessories are left out unless the setting asks for them.
 local function bodyParts(char,root,accessories)
  local list={}
  for _,part in ipairs(char:GetChildren())do
   if part:IsA('BasePart')and part~=root then list[#list+1]={part=part,radius=math.max(part.Size.X,part.Size.Y,part.Size.Z)/2*1.05}
   elseif accessories and part:IsA('Accessory')then
    local handle=part:FindFirstChild('Handle');if handle and handle:IsA('BasePart')then list[#list+1]={part=handle,radius=math.max(handle.Size.X,handle.Size.Y,handle.Size.Z)/2*1.05}end
   end
  end
  return list
 end
 local function linksFor(char,hum)
  local list={}
  local r15=hum and hum.RigType==Enum.HumanoidRigType.R15 or(not hum and char:FindFirstChild('UpperTorso')~=nil)
  for _,pair in ipairs(r15 and R15 or R6)do
   local a,b=char:FindFirstChild(pair[1]),char:FindFirstChild(pair[2])
   if a and b then list[#list+1]={a,b}end
  end
  return list
 end

 -- Eligibility and the one projection per target. Returns 'box' with t.x,t.y,t.w,t.h, 'arrow' for an off-screen target, or nil.
 function self:gather(player,camera,now)
  local v=h.values;local char,root,hum=h:avatar(player);local role,alive=h:role(player)
  local own=player==h.me
  if own then alive=alive or(hum~=nil and hum.Health>0);role=role or'No Role'end -- no role in the lobby; you are still there
  if not char or not alive or not root or(not own and not v['Show'..tostring(role):gsub(' ','')])then chams:untrack(player);return nil end
  local range=(root.Position-camera.CFrame.Position).Magnitude
  if range>v.ESPRange then chams:untrack(player);return nil end
  local entry=self.targets[player];if not entry then entry={alpha=0};self.targets[player]=entry end
  if v.Visibility and now>=(entry.visibleAt or 0)then
   entry.visibleAt=now+.2;ray.FilterDescendantsInstances={h.me.Character}
   local target=char:FindFirstChild('Head')or root
   local hit=h.world:Raycast(camera.CFrame.Position,target.Position-camera.CFrame.Position,ray);self.rays+=1
   entry.visible=not hit or hit.Instance:IsDescendantOf(char)
  elseif not v.Visibility then entry.visible=true end
  if entry.visible==nil then entry.visible=true end
  if v.Visibility and not v.DimHidden and not entry.visible then chams:untrack(player);return nil end
  local dim=not entry.visible and v.DimHidden
  local c=color(role);if dim then c=c:Lerp(DIM,.4)end
  local t={player=player,char=char,root=root,hum=hum,role=role,styleRole=own and'Local'or tostring(role),color=c,opacity=dim and .45 or 1,range=range,dim=dim}
  if(own and v.ChamSelf)or(not own and v.Chams)then chams:track(player,t)else chams:untrack(player)end
  if own and(self.selfOnly or not v.EspSelf)then return nil end -- self chams only: nothing else to draw
  local p,onscreen=camera:WorldToViewportPoint(root.Position)
  if not onscreen or p.Z<=0 then t.p=p;return'arrow',t end
  if not entry.parts or now>=(entry.partsAt or 0)or entry.partsAccessories~=v.BoxAccessories then
   entry.partsAt=now+1;entry.partsAccessories=v.BoxAccessories;entry.parts=bodyParts(char,root,v.BoxAccessories)
  end
  local scale=camera.ViewportSize.Y/(2*math.tan(math.rad(camera.FieldOfView)/2))
  -- Screen Stretch widens the picture sideways (see Optimizer), so a body part's width grows with it while its height does not.
  local sideways=v.Stretch>0 and 1+v.Stretch/200 or 1
  local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
  for _,part in ipairs(entry.parts)do
   if part.part.Parent then
    local projected=camera:WorldToViewportPoint(part.part.Position)
    if projected.Z>.1 then
     local radius=part.radius*scale/projected.Z;local across=radius*sideways
     if projected.X-across<minX then minX=projected.X-across end;if projected.X+across>maxX then maxX=projected.X+across end
     if projected.Y-radius<minY then minY=projected.Y-radius end;if projected.Y+radius>maxY then maxY=projected.Y+radius end
    end
   end
  end
  if minX==math.huge then return nil end
  t.x,t.y=math.floor(minX),math.floor(minY);t.w,t.h=math.floor(maxX-minX),math.floor(maxY-minY)
  if t.w<=0 or t.h<=0 then return nil end
  return'box',t
 end

 local FONT_BY_INDEX={[0]=0,[1]=1,[2]=2,[3]=3}
 -- Writes one target into one slot. Every value comes from the style (override first, then the menu's global setting).
 function self:write(row,entry,camera,fade,collect)
  begin(row)
  local t,v=entry.t,h.values;local role=t.styleRole;local c=t.color;local op=t.opacity
  local function P(element,name,default)local value=style:get(role,element,name);if value==nil then return default end;return value end
  local function on(element,default)return P(element,'show',default)end
  -- Drawing transparency is inverted (1 is opaque): the one place a style transparency is flipped.
  local function A(element,name,default)return(1-P(element,name or'transparency',default or 0))*fade*op end
  local view=camera.ViewportSize
  if entry.status=='arrow'then
   if on('arrow',v.Offscreen)then
    local p=t.p;local middle=Vector2.new(view.X/2,view.Y/2);local delta=Vector2.new(p.X,p.Y)-middle;if p.Z<=0 then delta=-delta end
    if delta.Magnitude>.01 then
     local u=delta.Unit;local center=middle+u*math.max(40,math.min(view.X,view.Y)/2-50);local side=Vector2.new(-u.Y,u.X)
     local tip,left,right=center+u*13,center-u*7+side*10,center-u*7-side*10
     local back,front=use(row,row.arrowBack),use(row,row.arrow)
     if P('arrow','outline',true)then for _,o in ipairs({back})do o.PointA=tip;o.PointB=left;o.PointC=right;o.Color=P('arrow','outlineColor',BLACK);o.Transparency=(1-P('arrow','outlineTransparency',0))*fade*op end else row.mark[back]=nil end
     front.PointA=tip;front.PointB=left;front.PointC=right;front.Color=P('arrow','color',c);front.Transparency=A('arrow')
    end
   end
   finish(row);return
  end
  local x,y,w,hh=t.x,t.y,t.w,t.h
  -- box
  if on('box',v.Boxes)then
   local bc=P('box','color',c);local outline=P('box','outline',v.Outline);local oc=P('box','outlineColor',BLACK)
   local th=P('box','thickness',v.BoxThickness);local oth=P('box','outlineThickness',th+2)
   local a=A('box');local oa=(1-P('box','outlineTransparency',0))*fade*op
   if P('box','fill',v.BoxFill)then
    local f=use(row,row.fill);f.Position=Vector2.new(x,y);f.Size=Vector2.new(w,hh);f.Color=bc;f.Transparency=(1-P('box','fillTransparency',1-v.FillAlpha/100))*fade*op
   end
   local kind=P('box','boxStyle',v.BoxStyle)
   if kind=='Full'then
    if outline then
     local outer,inner=use(row,row.outer),use(row,row.inner)
     outer.Position=Vector2.new(x-1,y-1);outer.Size=Vector2.new(w+2,hh+2);outer.Color=oc;outer.Transparency=oa
     inner.Position=Vector2.new(x+1,y+1);inner.Size=Vector2.new(w-2,hh-2);inner.Color=oc;inner.Transparency=oa
    end
    local box=use(row,row.box);box.Position=Vector2.new(x,y);box.Size=Vector2.new(w,hh);box.Color=bc;box.Thickness=th;box.Transparency=a
   else
    -- every other style is a list of line segments; corner boxes are the first eight
    local segments={}
    if kind=='Corners'then
     -- a fraction of the smaller side, 0.5 at most, so opposite corners meet and never overlap
     local fraction=math.clamp(P('box','cornerLength',v.CornerLength/100),.05,.5);local len=math.min(w,hh)*fraction
     segments={{x,y,x+len,y},{x,y,x,y+len},{x+w,y,x+w-len,y},{x+w,y,x+w,y+len},{x,y+hh,x+len,y+hh},{x,y+hh,x,y+hh-len},{x+w,y+hh,x+w-len,y+hh},{x+w,y+hh,x+w,y+hh-len}}
    elseif kind=='Rounded'then
     local r=math.max(2,math.min(8,w/3,hh/3))
     local function arc(cx,cy,a0)
      local pts={}
      for i=0,3 do local ang=math.rad(a0+i*30);pts[#pts+1]={cx+math.cos(ang)*r,cy+math.sin(ang)*r}end
      for i=1,3 do segments[#segments+1]={pts[i][1],pts[i][2],pts[i+1][1],pts[i+1][2]}end
     end
     segments[#segments+1]={x+r,y,x+w-r,y};segments[#segments+1]={x+w,y+r,x+w,y+hh-r};segments[#segments+1]={x+w-r,y+hh,x+r,y+hh};segments[#segments+1]={x,y+hh-r,x,y+r}
     arc(x+r,y+r,180);arc(x+w-r,y+r,270);arc(x+w-r,y+hh-r,0);arc(x+r,y+hh-r,90)
    else -- Gradient: N pieces per side, each its own color, so the cost is four lines per piece
     local pieces=math.floor(P('box','segments',4))
     local corners={{x,y},{x+w,y},{x+w,y+hh},{x,y+hh}}
     for side=1,4 do
      local a0,b0=corners[side],corners[side%4+1]
      for i=0,pieces-1 do
       local f0,f1=i/pieces,(i+1)/pieces
       segments[#segments+1]={a0[1]+(b0[1]-a0[1])*f0,a0[2]+(b0[2]-a0[2])*f0,a0[1]+(b0[1]-a0[1])*f1,a0[2]+(b0[2]-a0[2])*f1}
      end
     end
    end
    local front,back
    if kind=='Corners'then front,back=row.corner,row.cornerBack else front,back=lineSet(row,kind=='Rounded'and'round'or'grad',#segments)end
    local c2=P('box','color2',bc:Lerp(WHITE,.6))
    for i,seg in ipairs(segments)do
     if outline then local b=use(row,back[i]);b.From=Vector2.new(seg[1],seg[2]);b.To=Vector2.new(seg[3],seg[4]);b.Color=oc;b.Thickness=oth;b.Transparency=oa end
     local line=use(row,front[i]);line.From=Vector2.new(seg[1],seg[2]);line.To=Vector2.new(seg[3],seg[4])
     line.Color=kind=='Gradient'and bc:Lerp(c2,(i-1)/math.max(1,#segments-1))or bc;line.Thickness=th;line.Transparency=a
    end
   end
  end
  -- skeleton
  if on('skeleton',v.Skeleton)then
   if row.owner~=t.player or row.char~=t.char then row.owner,row.char=t.player,t.char;row.links=linksFor(t.char,t.hum)end
   local th=P('skeleton','thickness',v.BoneWidth);local outline=P('skeleton','outline',v.Outline)
   local sc=P('skeleton','color',c);local oc=P('skeleton','outlineColor',BLACK)
   local oth=P('skeleton','outlineThickness',th+2);local a=A('skeleton');local oa=(1-P('skeleton','outlineTransparency',0))*fade*op
   for i,pair in ipairs(row.links)do if i<=MAX_BONES and pair[1].Parent and pair[2].Parent then
    local pa,va=camera:WorldToViewportPoint(pair[1].Position);local pb,vb=camera:WorldToViewportPoint(pair[2].Position)
    if va and vb then
     if outline then local back=use(row,row.boneBack[i]);back.From=Vector2.new(pa.X,pa.Y);back.To=Vector2.new(pb.X,pb.Y);back.Color=oc;back.Thickness=oth;back.Transparency=oa end
     local bone=use(row,row.bones[i]);bone.From=Vector2.new(pa.X,pa.Y);bone.To=Vector2.new(pb.X,pb.Y);bone.Color=sc;bone.Thickness=th;bone.Transparency=a
    end
   end end
  end
  -- health bar, on the left or right edge
  local hum=t.hum;local ratio=hum and math.clamp(hum.Health/math.max(1,hum.MaxHealth),0,1)or 1
  local barSide,barWidth=P('healthBar','slot','Left'),math.floor(P('healthBar','thickness',3))
  local leftInset,rightInset=0,0
  if on('healthBar',v.Health)then
   local fillHeight=math.max(1,math.floor(hh*ratio));local top=y+hh-fillHeight
   local bx=barSide=='Right'and x+w+4 or x-4-barWidth
   if barSide=='Right'then rightInset=barWidth+5 else leftInset=barWidth+5 end
   local outline=P('healthBar','outline',v.Outline);local fa=A('healthBar')
   if outline then local back=use(row,row.barBack);back.Position=Vector2.new(bx-1,y-1);back.Size=Vector2.new(barWidth+2,hh+2);back.Color=P('healthBar','outlineColor',BLACK);back.Transparency=(1-P('healthBar','outlineTransparency',0))*fade*op end
   local bar=use(row,row.bar);bar.Position=Vector2.new(bx,top);bar.Size=Vector2.new(barWidth,fillHeight);bar.Color=P('healthBar','color',RED:Lerp(GREEN,ratio));bar.Transparency=fa
  end
  -- text elements: set the strings first so their real sizes are known, then place them all from the box in one call
  local baseSize=v.TextSize+2
  local items,info={}, {}
  local tool=t.char:FindFirstChildOfClass('Tool')
  local values={
   name=function()return v.NameMode=='Username'and t.player.Name or v.NameMode=='Both'and(t.player.DisplayName..' (@'..t.player.Name..')')or t.player.DisplayName end,
   role=function()return tostring(t.role)end,
   distance=function()return math.floor(t.range)..'st'end,
   weapon=function()return tool and tool.Name or'none'end,
   health=function()return tostring(math.ceil(hum and hum.Health or 0))end,
  }
  local enabledDefault={name=v.Names,role=v.RoleText,distance=v.Distance,weapon=v.Weapons,health=v.HealthNumber}
  for _,e in ipairs(Style.TEXT)do
   if on(e,enabledDefault[e])then
    local label=use(row,row.label[e])
    local size=P(e,'size',baseSize)
    if v.TextScaled then size=math.clamp(size*math.clamp(40/math.max(t.range,1),.5,1.5),v.TextMin,v.TextMax)end
    label.Text=values[e]();label.Size=size;label.Font=FONT_BY_INDEX[math.floor(P(e,'font',2))]or 2
    label.Outline=P(e,'outline',v.Outline);label.OutlineColor=P(e,'outlineColor',BLACK)
    local bounds=label.TextBounds
    local tw,th=bounds and bounds.X or #label.Text*size*.5,bounds and bounds.Y or size
    local default=Style.DEFAULT_LAYOUT[e]
    items[#items+1]={id=e,w=tw,h=th,slot=P(e,'slot',default.slot),order=P(e,'order',default.order),anchor=P(e,'anchor','TopCenter'),dx=P(e,'dx',0),dy=P(e,'dy',0)}
    info[e]={label=label}
   end
  end
  local rects=Style.layout({x=x,y=y,w=w,h=hh},items,{gapAbove=v.EspGapAbove,gapBelow=v.EspGapBelow,gapSide=v.EspGapSide,leftInset=leftInset,rightInset=rightInset})
  for _,e in ipairs(Style.TEXT)do
   local rect,i=rects[e],info[e]
   if rect and i then
    local label=i.label;local ta=A(e);local tc=P(e,'color',e=='role'and c or WHITE)
    label.Color=tc;label.Position=Vector2.new(rect.x,rect.y);label.Transparency=ta
    local sh,bgo=use(row,row.shadow[e]),use(row,row.bg[e])
    if P(e,'shadow',false)then
     local d=P(e,'shadowOffset',1);sh.Text=label.Text;sh.Size=label.Size;sh.Font=label.Font;sh.Outline=false
     sh.Color=P(e,'shadowColor',BLACK);sh.Position=Vector2.new(rect.x+d,rect.y+d);sh.Transparency=(1-P(e,'shadowTransparency',.3))*fade*op
    else row.mark[sh]=nil end
    if P(e,'bg',false)then
     local pad=P(e,'bgPad',3);bgo.Position=Vector2.new(rect.x-pad,rect.y-pad);bgo.Size=Vector2.new(rect.w+pad*2,rect.h+pad*2)
     bgo.Color=P(e,'bgColor',BLACK);bgo.Transparency=(1-P(e,'bgTransparency',.5))*fade*op
    else row.mark[bgo]=nil end
    if collect and(e=='name'or e=='role')then collect[#collect+1]={rect=rect,objects={label,sh,bgo}}end
   end
  end
  if on('tracer',v.Tracers)then
   local from=Vector2.new(view.X/2,v.TracerFrom=='Top'and 0 or v.TracerFrom=='Center'and view.Y/2 or view.Y)
   local to=Vector2.new(x+w/2,y+hh);local th=P('tracer','thickness',v.LineWidth)
   if P('tracer','outline',v.Outline)then local b=use(row,row.traceBack);b.From=from;b.To=to;b.Color=P('tracer','outlineColor',BLACK);b.Thickness=P('tracer','outlineThickness',th+2);b.Transparency=(1-P('tracer','outlineTransparency',0))*fade*op end
   local trace=use(row,row.trace);trace.From=from;trace.To=to;trace.Color=P('tracer','color',c);trace.Thickness=th;trace.Transparency=A('tracer')
  end
  finish(row)
 end

 local lastFrame=os.clock()
 function self:frame(camera,now)
  local v=h.values;local dt=math.min(now-lastFrame,.1);lastFrame=now
  local speed=v.EspFade/100;local list={}
  for _,player in ipairs(h.roster)do
   if self.selfOnly and player~=h.me then chams:untrack(player)
   elseif player~=h.me or v.EspSelf or v.ChamSelf then
    local status,t=self:gather(player,camera,now)
    local entry=self.targets[player];if not entry then entry={alpha=0};self.targets[player]=entry end
    if status then entry.t,entry.status=t,status end
    local target=status and 1 or 0
    if speed<=0 then entry.alpha=target else entry.alpha+=(target-entry.alpha)*(1-(1-speed)^(dt*60))end
    if target==0 and entry.alpha<.02 then entry.alpha=0;entry.t=nil end
    if entry.t and entry.alpha>0 then list[#list+1]=entry end
   elseif player==h.me then chams:untrack(player);local e=self.targets[player];if e then e.alpha=0;e.t=nil end end
  end
  -- far to near: the nearest target gets the last slot, so its drawings end up on top
  table.sort(list,function(a,b)return a.t.range>b.t.range end)
  local collect=v.EspSeparate and{}or nil
  for rank,entry in ipairs(list)do self:write(slotFor(rank),entry,camera,entry.alpha,collect)end
  for rank=#list+1,#self.slots do local slot=self.slots[rank];begin(slot);finish(slot)end
  if collect and #collect>1 then
   -- nearest first, so the far one gives way
   local rects,before={}, {}
   for i=#collect,1,-1 do local item=collect[i];rects[#rects+1]=item.rect;before[#before+1]=item.rect.y end
   Style.separate(rects)
   for i=#collect,1,-1 do
    local item=collect[i];local delta=item.rect.y-before[#collect-i+1]
    if delta~=0 then for _,object in ipairs(item.objects)do object.Position=object.Position+Vector2.new(0,delta)end end
   end
  end
  chams:step(now,dt)
 end
 function self:hideAll()
  for _,slot in ipairs(self.slots)do begin(slot);finish(slot)end
  for _,entry in pairs(self.targets)do entry.alpha=0;entry.t=nil end
  chams:clear()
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
  used+=self.chams:count()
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
  -- With ESP off, Self Chams still runs on its own: only you are tracked and nothing is drawn.
  if not h.values.ESP and not h.values.ChamSelf then
   if self.drawing then self.drawing=false;self:hideAll()end
   return
  end
  self.selfOnly=not h.values.ESP
  self.drawing=true
  local now=os.clock();self.frames+=1
  local ok,err=pcall(self.frame,self,camera,now);if not ok then h:fail('ESP',tostring(err))end
  if h.profile then h:prof('ESP draw',now)end
 end)
 h.cleanups[#h.cleanups+1]=function()
  self.chams:destroy()
  clearGun();for i,hl in pairs(pool)do pcall(function()hl:Destroy()end);pool[i]=nil end
  for _,object in ipairs(drawn)do pcall(function()object:Remove()end)end;drawn={}
 end
 return self
end
return ESP
