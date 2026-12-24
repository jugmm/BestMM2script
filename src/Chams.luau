-- Player chams. Two renderers:
--  * Flat (no material, no gradient, no visible/hidden colors): a Highlight on the target.
--  * Overlay (a material, a gradient, an animated texture, or visible/hidden colors): copies of the target's body parts are drawn in a
--    screen-sized ViewportFrame, so they show through walls with the chosen material. Each part is called visible or hidden by a raycast
--    that ignores the target's own avatar, so hair, clothes and held items never count as walls.
-- What this cannot do: Highlight outlines are the engine's own and cannot be anti-aliased, Roblox has no wireframe or fresnel shading, a
-- ViewportFrame has its own simple lighting (not the map's), and the rim switch is a second outline-only Highlight, not a real rim light.
local Chams={}
Chams.MATERIALS={'None','ForceField','Neon','Glass','Metal','Plastic','Texture'}
Chams.COLOR_MODES={'Role','Solid','Gradient','Rainbow'}
Chams.ANIMATIONS={'None','Pulse','Breathing'}
Chams.DIRECTIONS={'Up','Down'}
-- The settings a cham preset carries.
Chams.KEYS={'Chams','ChamsThrough','ChamAlpha','ChamOutline','ChamMaterial','ChamColorMode','ChamSolid','ChamGradA','ChamGradB','ChamGradC','ChamGradStops',
 'ChamAnim','ChamAnimSpeed','ChamAnimDirection','ChamRainbowSpeed','ChamRainbowSat','ChamRainbowVal','ChamRim','ChamRimColor','ChamTexture','ChamVisCheck','ChamVisColor','ChamHiddenColor',
 'ArmChams','ArmChamColor','GunChams','GunChamColor','KnifeChams','KnifeChamColor','LocalChamMaterial','LocalChamTransparency'}
local PRESETS,FOLDER='MM2Hub/cham_presets','MM2Hub'
local FACES={Enum.NormalId.Top,Enum.NormalId.Bottom,Enum.NormalId.Front,Enum.NormalId.Back,Enum.NormalId.Left,Enum.NormalId.Right}
local MAX_TEXTURED=6
local VISIBILITY_RATE=1/12 -- seconds between visibility rays per target

-- Pure. Samples a list of colors at 0..1.
function Chams.gradient(stops,f)
 local n=#stops;if n==1 then return stops[1]end
 f=math.clamp(f,0,1)*(n-1);local i=math.min(math.floor(f)+1,n-1)
 return stops[i]:Lerp(stops[i+1],f-(i-1))
end
-- Pure. 0..1 shape of the animation at a phase in radians. Pulse is a sine; breathing is the same wave pushed through a clamp so it
-- rests at both ends instead of moving all the time.
function Chams.wave(kind,phase)
 local s=math.sin(phase)
 if kind=='Breathing'then s=math.clamp(s*1.6,-1,1);return .5+.5*s*(3-2*math.abs(s))/1 end
 return .5+.5*s
end
-- Pure. Which renderer a set of settings needs.
function Chams.usesOverlay(values)
 return values.ChamVisCheck==true or(values.ChamMaterial~=nil and values.ChamMaterial~='None')or values.ChamColorMode=='Gradient'
end

function Chams.new(h,style)
 local self={states={}}
 local CoreGui=game:GetService('CoreGui')
 local originals=setmetatable({},{__mode='k'}) -- part -> {Material,Color}, for your own arms and tools
 local function place(instance)
  pcall(function()instance.Parent=CoreGui end)
  if instance.Parent~=CoreGui then pcall(function()instance.Parent=h.me:FindFirstChildOfClass('PlayerGui')end)end
  return instance.Parent~=nil
 end
 local function P(role,name,default)local v=style:get(role,'chams',name);if v==nil then return default end;return v end
 local function customAsset(path)
  if type(path)~='string'or path==''then return nil end
  if path:find('^rbxassetid://')or path:find('^rbxasset://')then return path end
  local make=getcustomasset or getsynasset
  if not make or not isfile or not isfile(path)then return nil end
  local ok,asset=pcall(make,path);return ok and asset or nil
 end
 local function save(part)
  if not originals[part]then originals[part]={Material=part.Material,Color=part.Color}end
 end
 local function restoreParts(list)
  for _,part in ipairs(list or{})do
   local o=originals[part]
   if o and part.Parent then pcall(function()part.Material=o.Material;part.Color=o.Color end)end
   originals[part]=nil
  end
 end

 -- ===== overlay =====
 local overlay -- {gui,view,camera}
 local function ensureOverlay()
  if overlay and overlay.gui.Parent then return overlay end
  local gui=Instance.new('ScreenGui');gui.Name='MM2HubChamsView';gui.IgnoreGuiInset=true;gui.ResetOnSpawn=false;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
  -- Behind the game's own UI: CoreGui draws above every game screen, so the chams would cover the role banner, buttons and chat.
  -- In PlayerGui with a negative order they sit under all of it; CoreGui is only the fallback.
  local playerGui=h.me:FindFirstChildOfClass('PlayerGui')
  gui.DisplayOrder=-100
  pcall(function()gui.Parent=playerGui end)
  if gui.Parent~=playerGui then
   gui.DisplayOrder=800000
   if not place(gui)then gui:Destroy();return nil end
  end
  local view=Instance.new('ViewportFrame');view.Size=UDim2.fromScale(1,1);view.BackgroundTransparency=1;view.BorderSizePixel=0;view.Active=false;view.Parent=gui
  local camera=Instance.new('Camera');camera.Parent=view;view.CurrentCamera=camera
  overlay={gui=gui,view=view,camera=camera}
  return overlay
 end
 local function dropOverlay()
  if overlay then pcall(function()overlay.gui:Destroy()end);overlay=nil end
 end
 -- Body copies are made from the real parts with everything that would override the chosen look removed: textures, clothing, decals.
 local function strip(copy)
  for _,child in ipairs(copy:GetChildren())do
   if child:IsA('DataModelMesh')then if child:IsA('SpecialMesh')then child.TextureId=''end else child:Destroy()end
  end
  if copy:IsA('MeshPart')then copy.TextureID=''end
  copy.Anchored=true;copy.CanCollide=false;copy.CanQuery=false;copy.CanTouch=false;copy.CastShadow=false;copy.Massless=true;copy.Reflectance=0
 end
 local function sources(char)
  local list={}
  for _,part in ipairs(char:GetChildren())do
   if part:IsA('BasePart')and part.Name~='HumanoidRootPart'then list[#list+1]=part
   elseif part:IsA('Accessory')then local handle=part:FindFirstChild('Handle');if handle and handle:IsA('BasePart')then list[#list+1]=handle end end
  end
  return list
 end
 local function dropModel(st)
  if st.model then pcall(function()st.model:Destroy()end);st.model=nil end
  st.pairs,st.modelChar=nil,nil;st.textures=nil;st.styleAt=nil
 end
 local function ensureModel(st,t,now)
  local o=ensureOverlay();if not o then return false end
  if st.model and st.model.Parent and st.modelChar==t.char and now<(st.modelCheck or 0)then return true end
  st.modelCheck=now+1
  local list=sources(t.char)
  if st.model and st.model.Parent and st.modelChar==t.char and st.modelCount==#list then return true end
  dropModel(st)
  local model=Instance.new('Model');model.Name=t.player.Name;local pairsList={}
  for _,real in ipairs(list)do
   local ok,copy=pcall(real.Clone,real)
   if ok and copy then strip(copy);copy.CFrame=real.CFrame;copy.Parent=model;pairsList[#pairsList+1]={real=real,copy=copy,visible=true}end
  end
  model.Parent=o.view
  st.model,st.pairs,st.modelChar,st.modelCount=model,pairsList,t.char,#list
  return true
 end
 local bulkOK -- nil until BulkMoveTo has been tried; false if this runtime refuses it for parts in a ViewportFrame
 local rayParams=RaycastParams.new();rayParams.FilterType=Enum.RaycastFilterType.Exclude;rayParams.RespectCanCollide=true;rayParams.IgnoreWater=true
 -- A part is visible when nothing but the target's own avatar and yours lies between the camera and it.
 local function updateVisibility(st,t,camera,now)
  if now<(st.visAt or 0)then return end;st.visAt=now+VISIBILITY_RATE
  rayParams.FilterDescendantsInstances={t.char,h.me.Character}
  local from=camera.CFrame.Position
  for _,pair in ipairs(st.pairs)do
   if pair.real.Parent then pair.visible=h.world:Raycast(from,pair.real.Position-from,rayParams)==nil end
  end
 end
 local function dropTextures(st)
  for _,tex in ipairs(st.textures or{})do pcall(function()tex:Destroy()end)end
  st.textures=nil
 end

 local function release(st)
  dropModel(st)
  if st.highlight then pcall(function()st.highlight:Destroy()end);st.highlight=nil end
  if st.rim then pcall(function()st.rim:Destroy()end);st.rim=nil end
 end
 function self:track(player,t)
  local st=self.states[player]
  if not st then st={player=player,offset=(#player.Name*37%100)/100,cache={}};self.states[player]=st end
  st.t=t
 end
 function self:untrack(player)
  local st=self.states[player];if not st then return end
  release(st);self.states[player]=nil
 end
 function self:count()
  local n=0;for _,st in pairs(self.states)do if st.highlight and st.highlight.Enabled then n+=1 end;if st.rim and st.rim.Enabled then n+=1 end end
  return n+(self.localHighlights or 0)
 end
 function self:clear()
  for player in pairs(self.states)do self:untrack(player)end
  dropOverlay()
 end

 local function stops(v)
  local list={v.ChamGradA,v.ChamGradB}
  if v.ChamGradStops>=3 then list[3]=v.ChamGradC end
  return list
 end
 local function setProp(st,instance,name,value)
  local key=tostring(instance)..name;if st.cache[key]~=value then st.cache[key]=value;instance[name]=value end
 end

 -- Local arms, gun and knife. Parts of the held tool are found again every quarter second and whenever the character gets a child, so a
 -- tool that is re-created on equip is picked up again.
 local localPainted={}
 function self:releaseLocal()
  restoreParts(localPainted);localPainted={};self.localHighlights=0
 end
 local nextLocal=0
 local function paintLocal(now)
  local v=h.values
  if not(v.ArmChams or v.GunChams or v.KnifeChams)then if #localPainted>0 then self:releaseLocal()end;return end
  if now<nextLocal then return end;nextLocal=now+.25
  local char=h.me.Character;if not char then return end
  local enum=v.LocalChamMaterial~='None'and Enum.Material[v.LocalChamMaterial]or nil
  local seen={}
  local function paint(part,color)
   if not part:IsA('BasePart')then return end
   seen[part]=true;save(part);if enum and part.Material~=enum then part.Material=enum end;if part.Color~=color then part.Color=color end
  end
  for _,child in ipairs(char:GetChildren())do
   if v.ArmChams and(child.Name:find('Arm')or child.Name:find('Hand'))then paint(child,v.ArmChamColor)end
   if child:IsA('Tool')then
    local gun=child.Name=='Gun'or child:HasTag('Weapon_Gun');local knife=child.Name=='Knife'or child:HasTag('Weapon_Knife')
    local color=gun and v.GunChams and v.GunChamColor or knife and v.KnifeChams and v.KnifeChamColor or nil
    if color then for _,part in ipairs(child:GetDescendants())do paint(part,color)end end
   end
  end
  local keep={}
  for _,part in ipairs(localPainted)do if seen[part]then keep[#keep+1]=part else restoreParts({part})end end
  for part in pairs(seen)do if not table.find(keep,part)then keep[#keep+1]=part end end
  localPainted=keep
 end
 h.scope:connect(h.me.CharacterAdded,function(char)
  self:releaseLocal();nextLocal=0
  h.scope:connect(char.ChildAdded,function()nextLocal=0 end)
 end)
 if h.me.Character then h.scope:connect(h.me.Character.ChildAdded,function()nextLocal=0 end)end

 function self:step(now,dt)
  local v=h.values
  local useOverlay=Chams.usesOverlay(v)
  local flat=Enum.Material.SmoothPlastic
  local materialName=v.ChamMaterial
  local enum=materialName~='None'and materialName~='Texture'and Enum.Material[materialName]or flat
  -- textures are heavy (six per body part), so only the nearest few targets get them
  if materialName=='Texture'then
   local order={};for _,st in pairs(self.states)do st.nearest=false;if st.t then order[#order+1]=st end end
   table.sort(order,function(a,b)return a.t.range<b.t.range end)
   for i=1,math.min(MAX_TEXTURED,#order)do order[i].nearest=true end
  end
  local speed=v.ChamAnimSpeed;local phase=now*speed*2*math.pi
  local used,overlayUsed=0,false
  local camera=h.world.CurrentCamera
  for player,st in pairs(self.states)do
   local t=st.t
   if not t or not t.char.Parent then self:untrack(player)
   else
    local role=t.styleRole
    local show=P(role,'show',true)
    if not show then
     if st.highlight then st.highlight.Enabled=false end;if st.rim then st.rim.Enabled=false end;dropModel(st)
    else
     local base=P(role,'color',t.color)
     local mode=v.ChamColorMode
     if mode=='Solid'then base=v.ChamSolid
     elseif mode=='Rainbow'then base=Color3.fromHSV((now*v.ChamRainbowSpeed*.1+st.offset)%1,v.ChamRainbowSat/100,v.ChamRainbowVal/100)
     elseif mode=='Gradient'then base=Chams.gradient(stops(v),.5)end
     if t.dim and not v.ChamVisCheck then base=base:Lerp(Color3.fromRGB(120,125,140),.4)end
     local fillTransparency=P(role,'fillTransparency',1-v.ChamAlpha/100)
     if v.ChamAnim~='None'then fillTransparency=math.clamp(fillTransparency+(1-Chams.wave(v.ChamAnim,phase+st.offset*math.pi*2))*.5*(1-fillTransparency),0,1)end
     if useOverlay and camera and ensureModel(st,t,now)then
      overlayUsed=true
      if st.highlight then st.highlight:Destroy();st.highlight=nil end
      -- Cost control. A target outside the view is left alone (its copies are off-screen, so the engine culls them), distant ones are
      -- refreshed every 2nd or 3rd frame, the visibility rays run only when the visible/hidden colors use them, the style (color, material,
      -- transparency, size) is rewritten only when it can have changed, and all the poses move in one bulk call.
      local viewport=camera.ViewportSize
      local screen=camera:WorldToViewportPoint(t.root.Position)
      local inView=screen.Z>0 and screen.X>-400 and screen.X<viewport.X+400 and screen.Y>-400 and screen.Y<viewport.Y+400
      st.tick=(st.tick or 0)+1
      local every=t.range<80 and 1 or t.range<160 and 2 or 3
      if inView and st.tick%every==0 then
       if v.ChamVisCheck then updateVisibility(st,t,camera,now)end
       local animated=mode=='Rainbow'or mode=='Gradient'or v.ChamAnim~='None'
       if animated or v.ChamVisCheck or now>=(st.styleAt or 0)then
        st.styleAt=now+.25
        local list,minY,maxY=nil,math.huge,-math.huge
        if mode=='Gradient'then
         list=stops(v)
         for _,pair in ipairs(st.pairs)do local y=pair.real.Position.Y;if y<minY then minY=y end;if y>maxY then maxY=y end end
        end
        local span=math.max(.01,maxY-minY)
        local scroll=v.ChamAnim~='None'and(v.ChamAnimDirection=='Down'and-1 or 1)*phase/(2*math.pi)*.5 or 0
        for _,pair in ipairs(st.pairs)do
         local real,copy=pair.real,pair.copy
         if real.Parent then
          local color=base
          if v.ChamVisCheck then color=pair.visible and v.ChamVisColor or v.ChamHiddenColor
          elseif list then color=Chams.gradient(list,((real.Position.Y-minY)/span+scroll)%1)end
          local size=real.Size;if copy.Size~=size then copy.Size=size end
          if copy.Color~=color then copy.Color=color end
          if copy.Material~=enum then copy.Material=enum end
          local transparency=(real.Transparency>=.95 or real.LocalTransparencyModifier>=.95)and 1 or fillTransparency
          if copy.Transparency~=transparency then copy.Transparency=transparency end
         end
        end
       end
       local copies,frames,count=st.copies,st.frames,0
       if not copies then copies,frames={},{};st.copies,st.frames=copies,frames end
       for _,pair in ipairs(st.pairs)do local real=pair.real;if real.Parent then count+=1;copies[count]=pair.copy;frames[count]=real.CFrame end end
       for i=#copies,count+1,-1 do copies[i]=nil;frames[i]=nil end
       local moved=bulkOK~=false and pcall(h.world.BulkMoveTo,h.world,copies,frames,Enum.BulkMoveMode.FireCFrameChanged)
       if not moved then bulkOK=false;for i=1,count do copies[i].CFrame=frames[i]end end
      end
      -- an animated texture on every face of the copies of the nearest few targets
      if materialName=='Texture'then
       local asset=customAsset(v.ChamTexture)
       if asset and not st.textures and st.nearest then
        st.textures={}
        for _,pair in ipairs(st.pairs)do for _,face in ipairs(FACES)do
         local tex=Instance.new('Texture');tex.Texture=asset;tex.Face=face;tex.StudsPerTileU=2;tex.StudsPerTileV=2;tex.Parent=pair.copy;st.textures[#st.textures+1]=tex
        end end
       end
       if st.textures and not st.nearest then dropTextures(st)end
       if st.textures then
        local offset=phase/(2*math.pi)*2*(v.ChamAnimDirection=='Down'and-1 or 1)
        for _,tex in ipairs(st.textures)do if tex.Parent then tex.OffsetStudsV=offset end end
       end
      elseif st.textures then dropTextures(st)end
     else
      -- flat renderer: a Highlight on the real character
      if st.model then dropModel(st)end
      local outlineOn=P(role,'outline',v.ChamOutline)
      if not st.highlight or not st.highlight.Parent then
       st.highlight=Instance.new('Highlight');st.highlight.Name='MM2HubHighlight';st.cache={}
       if not place(st.highlight)then st.highlight:Destroy();st.highlight=nil end
      end
      local hl=st.highlight
      if hl then
       hl.Adornee=t.char
       setProp(st,hl,'Enabled',used<30)
       setProp(st,hl,'FillColor',base);setProp(st,hl,'OutlineColor',P(role,'outlineColor',base))
       setProp(st,hl,'FillTransparency',fillTransparency);setProp(st,hl,'OutlineTransparency',outlineOn and P(role,'outlineTransparency',.1)or 1)
       setProp(st,hl,'DepthMode',v.ChamsThrough and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded)
       used+=1
      end
     end
     -- rim (approximate): a second Highlight with no fill, only an outline in the rim color
     if v.ChamRim then
      if not st.rim or not st.rim.Parent then st.rim=Instance.new('Highlight');st.rim.Name='MM2HubRim';place(st.rim)end
      local rim=st.rim;rim.Adornee=t.char;rim.Enabled=used<31;rim.FillTransparency=1;rim.OutlineColor=v.ChamRimColor;rim.OutlineTransparency=0;rim.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
      used+=1
     elseif st.rim then st.rim:Destroy();st.rim=nil end
    end
   end
  end
  -- the overlay camera follows yours (after any screen stretch, which is applied before this runs)
  if overlayUsed and overlay and camera then
   overlay.camera.CFrame=camera.CFrame;overlay.camera.FieldOfView=camera.FieldOfView;overlay.camera.CameraType=Enum.CameraType.Scriptable
   -- flat materials get flat light so a color stays the color; real materials get ordinary light
   local flatLook=materialName=='None'or materialName=='Plastic'
   overlay.view.Ambient=flatLook and Color3.new(1,1,1)or Color3.fromRGB(170,170,170)
   overlay.view.LightColor=flatLook and Color3.new(0,0,0)or Color3.fromRGB(170,170,170)
   overlay.view.LightDirection=Vector3.new(-1,-1,-1)
  elseif not overlayUsed and overlay then
   dropOverlay()
  end
 end
 -- Your own arms, gun and knife do not depend on the player ESP being on.
 h.scope:connect(h.RunService.Heartbeat,function()
  local ok,err=pcall(paintLocal,os.clock());if not ok then h:fail('Local chams',tostring(err))end
 end)

 -- Presets: the cham settings as a local JSON file; a file with a wrong shape is refused with the reason.
 local function toData(value)
  if typeof(value)=='Color3'then return{math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}end;return value
 end
 function self:savePreset(name)
  name=tostring(name or''):gsub('[^%w%s_%-]','')
  if not writefile or name:gsub('%s','')==''then return false,'Type a preset name first'end
  if makefolder and isfolder then if not isfolder(FOLDER)then pcall(makefolder,FOLDER)end;if not isfolder(PRESETS)then pcall(makefolder,PRESETS)end end
  local values={};for _,key in ipairs(Chams.KEYS)do values[key]=toData(h.values[key])end
  local ok,err=pcall(writefile,PRESETS..'/'..name..'.json',h.HttpService:JSONEncode({version=1,kind='chams',values=values}))
  return ok,ok and'Saved '..name or tostring(err)
 end
 function self:listPresets()
  local out={}
  if listfiles and isfolder and isfolder(PRESETS)then
   local ok,files=pcall(listfiles,PRESETS)
   if ok then for _,f in ipairs(files)do local n=tostring(f):match('([^/\\]+)%.json$');if n then out[#out+1]=n end end end
  end
  table.sort(out);return out
 end
 function self:loadPreset(name)
  local file=PRESETS..'/'..tostring(name)..'.json'
  if not readfile or not isfile or not isfile(file)then return false,'No preset called '..tostring(name)end
  local ok,body=pcall(readfile,file);if not ok then return false,tostring(body)end
  local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not parsed then return false,'That file is not valid JSON'end
  if type(data)~='table'or data.version~=1 or data.kind~='chams'or type(data.values)~='table'then return false,'Not a cham preset'end
  local staged={}
  for key,raw in pairs(data.values)do
   local row=h.catalog.byKey[key]
   if not row or not table.find(Chams.KEYS,key)then return false,'Unknown setting '..tostring(key)end
   local value=raw;if row.kind=='color'then
    if type(raw)~='table'or type(raw[1])~='number'or type(raw[2])~='number'or type(raw[3])~='number'then return false,key..' has a bad color'end
    value=Color3.fromRGB(raw[1],raw[2],raw[3])
   end
   if not h.catalog.valid(key,value)then return false,key..' has a value outside its range'end
   staged[key]=value
  end
  for key,value in pairs(staged)do h:set(key,value)end
  return true,'Loaded '..name
 end
 function self:destroy()self:clear();self:releaseLocal()end
 return self
end
return Chams
