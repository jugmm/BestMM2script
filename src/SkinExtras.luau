-- Everything around the skin changer that is not a skin: a searchable skin list with favourites, skins per role, a random skin each round,
-- a knife trail, a weapon charm, replaced weapon sounds, and replaced walk/idle/emote/inspect animations.
-- All of it is done on this client. Roblox normally replicates animations the owner plays, so other players may see the animations; that has not been checked here.
local SkinExtras={}
local FOLDER,FAVS,LOADOUTS,TAGS='MM2Hub','MM2Hub/skin_favourites.json','MM2Hub/skin_loadouts.json','MM2Hub/skin_tags.json'
-- Standard Roblox emote animations; each one was loaded on this client and had a length before being listed.
local POSES={Wave=507770239,Point=507770453,Cheer=507770677,Laugh=507770818,Dance=507771019,['Dance 2']=507776043,['Dance 3']=507777268,Salute=3333474484}
SkinExtras.POSES=POSES
local DEFAULT_RARITIES={{'Custom',{46,242,255}},{'Ancient',{220,60,60}},{'Godly',{255,200,60}},{'Unique',{80,200,120}},{'Legendary',{255,140,0}},{'Rare',{80,140,255}},{'Classic',{190,150,255}}}

function SkinExtras.new(h,skins,world,SKINS)
 local self={h=h,favs={},loadouts={},originals={},version=0,rarities={},tags={}}
 local loading=false
 local function readJson(path)
  if not(readfile and isfile and isfile(path))then return nil end
  local ok,body=pcall(readfile,path);if not ok then return nil end
  local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);return parsed and data or nil
 end
 local function writeJson(path,data)
  if not writefile then return end
  if makefolder and isfolder and not isfolder(FOLDER)then pcall(makefolder,FOLDER)end
  pcall(writefile,path,h.HttpService:JSONEncode(data))
 end
 local favs=readJson(FAVS);if type(favs)=='table'then for _,k in ipairs(favs)do if type(k)=='string'then self.favs[k]=true end end end
 local lo=readJson(LOADOUTS);if type(lo)=='table'then self.loadouts=lo end
 local function bump()self.version+=1 end
 local function saveFavs()local list={};for k in pairs(self.favs)do list[#list+1]=k end;table.sort(list);writeJson(FAVS,list)end


 -- rarities and nametags: cosmetic labels on the skins, kept in a local file
 for _,r in ipairs(DEFAULT_RARITIES)do self.rarities[#self.rarities+1]={name=r[1],color=Color3.fromRGB(r[2][1],r[2][2],r[2][3])}end
 local saved=readJson(TAGS)
 if type(saved)=='table'then
  for _,r in ipairs(type(saved.rarities)=='table'and saved.rarities or{})do
   if type(r)=='table'and type(r.name)=='string'and type(r.color)=='table'and #r.color==3 then
    local exists=false;for _,e in ipairs(self.rarities)do if e.name==r.name then exists=true end end
    if not exists then self.rarities[#self.rarities+1]={name=r.name,color=Color3.fromRGB(r.color[1],r.color[2],r.color[3])}end
   end
  end
  if type(saved.tags)=='table'then self.tags=saved.tags end
 end
 local function saveTags()
  local out={rarities={},tags=self.tags}
  for i=#DEFAULT_RARITIES+1,#self.rarities do local r=self.rarities[i];out.rarities[#out.rarities+1]={name=r.name,color={math.floor(r.color.R*255+.5),math.floor(r.color.G*255+.5),math.floor(r.color.B*255+.5)}}end
  writeJson(TAGS,out)
 end
 local function rarityRow()
  local values={};for _,r in ipairs(self.rarities)do values[#values+1]=r.name end;h.catalog.byKey.SkinRarity.values=values
 end
 rarityRow()
 function self:rarityColor(name)for _,r in ipairs(self.rarities)do if r.name==name then return r.color end end;return self.rarities[1].color end
 -- rarity name, its color and the nametag for a skin spec
 function self:info(spec)
  local t=self.tags[spec.key]or{};local name=t.rarity or spec.rarity or'Custom'
  return name,self:rarityColor(name),t.tag or''
 end
 function self:specOfKey(key)for _,s in ipairs(SKINS)do if s.key==key then return s end end end
 h.skins.rarityProvider=function(key)local spec=self:specOfKey(key);if not spec then return nil end;local name,color=self:info(spec);return name,color end
 function self:applyTag()
  local spec=self:specOf(h.values.SkinPick);if not spec then h:notify('Pick a skin first');return end
  self.tags[spec.key]={rarity=h.values.SkinRarity,tag=h.values.SkinTag};saveTags();bump()
  local name,color=self:info(spec);h.skins.setRarity(spec.key,name,color)
  h:notify(spec.nm..': '..name..(h.values.SkinTag~=''and' | '..h.values.SkinTag or''))
 end
 function self:addRarity()
  local name=h.values.NewRarityName:gsub('^%s+',''):gsub('%s+$','')
  if name==''then h:notify('Type a rarity name first');return end
  for _,r in ipairs(self.rarities)do if r.name:lower()==name:lower()then h:notify(name..' already exists');return end end
  self.rarities[#self.rarities+1]={name=name,color=h.values.NewRarityColor};rarityRow();saveTags();bump();h:notify('Added rarity '..name)
 end

 -- browse
 local MAX_LIST=80
 -- the one filter the list and the inventory panel share
 function self:matches(s,query)
  local v=h.values
  if v.SkinInvType~='All'and s.t~=v.SkinInvType then return false end
  if v.SkinRarityFilter~='Any'and(self:info(s))~=v.SkinRarityFilter then return false end
  if v.SkinFavOnly and not self.favs[s.key]then return false end
  query=query or v.SkinSearch:lower():gsub('^%s+',''):gsub('%s+$','')
  return query==''or s.nm:lower():find(query,1,true)~=nil or s.key:lower():find(query,1,true)~=nil
 end
 local function labelOf(spec)return(self.favs[spec.key]and'* 'or'')..spec.nm..' ('..spec.t..')'end
 local function specOf(label)
  for _,s in ipairs(SKINS)do if labelOf(s)==label then return s end end
 end
 function self:rebuildList()
  local query=h.values.SkinSearch:lower():gsub('^%s+',''):gsub('%s+$','')
  local values={'None'};local matches=0
  for pass=1,2 do -- favourites first
   for _,s in ipairs(SKINS)do
    if(self.favs[s.key]==true)==(pass==1)and self:matches(s,query)then
     matches+=1;if matches<=MAX_LIST then values[#values+1]=labelOf(s)end
    end
   end
  end
  if matches>MAX_LIST then values[#values+1]='... '..(matches-MAX_LIST)..' more, narrow the search'end
  local row=h.catalog.byKey.SkinPick;row.values=values
  if not table.find(values,h.values.SkinPick)then h.values.SkinPick='None'end
 end
 local searchToken=0
 h.setters.SkinSearch=function()searchToken+=1;local mine=searchToken;task.delay(.3,function()if mine==searchToken and not h.dead then self:rebuildList()end end);return true end
 for _,key in ipairs({'SkinFavOnly','SkinInvType','SkinRarityFilter'})do h.setters[key]=function()task.defer(function()if not h.dead then self:rebuildList()end end);return true end end
 function self:specOf(label)return specOf(label)end
 function self:labelOf(spec)return labelOf(spec)end
 h.setters.SkinPick=function(label)
  local spec=specOf(label);if not spec then return true end
  local rarity,_,tag=self:info(spec);task.defer(function()if not h.dead then pcall(h.set,h,'SkinRarity',rarity);pcall(h.set,h,'SkinTag',tag)end end)
  task.defer(function()if not h.dead then h:set(spec.t=='Knife'and'SkinKnife'or'SkinGun',spec.key)end end);return true
 end
 function self:toggleFavourite()
  local spec=specOf(h.values.SkinPick);if not spec then h:notify('Pick a skin first');return end
  self.favs[spec.key]=not self.favs[spec.key]or nil;saveFavs();bump();self:rebuildList()
  h:set('SkinPick',labelOf(spec));h:notify((self.favs[spec.key]and'Favourited 'or'Removed ')..spec.nm)
 end

 -- skins per role
 local function currentLoadout()local role=h.values.LoadoutRole;self.loadouts[role]=self.loadouts[role]or{};return self.loadouts[role]end
 local function loadLoadout()
  loading=true;local l=currentLoadout()
  pcall(h.set,h,'LoadoutKnife',l.Knife or'Real');pcall(h.set,h,'LoadoutGun',l.Gun or'Real');loading=false
 end
 function self:saveLoadout()
  local l=currentLoadout();l.Knife,l.Gun=h.values.SkinKnife,h.values.SkinGun;writeJson(LOADOUTS,self.loadouts);loadLoadout()
  h:notify('Saved your current skins for '..h.values.LoadoutRole)
 end
 h.setters.LoadoutRole=function()task.defer(function()if not h.dead then loadLoadout()end end);return true end
 h.setters.LoadoutKnife=function(v)if not loading then currentLoadout().Knife=v;writeJson(LOADOUTS,self.loadouts)end;return true end
 h.setters.LoadoutGun=function(v)if not loading then currentLoadout().Gun=v;writeJson(LOADOUTS,self.loadouts)end;return true end
 local function pick(kind)
  local pool={};for _,s in ipairs(SKINS)do if s.t==kind and(h.values.SkinRarityFilter=='Any'or(self:info(s))==h.values.SkinRarityFilter)then pool[#pool+1]=s.key end end;return pool[math.random(math.max(1,#pool))]or'Real'
 end
 world:onRound(function(kind,role)
  if kind~='start'then return end
  if h.values.SkinRandom then h:set('SkinKnife',pick('Knife'));h:set('SkinGun',pick('Gun'))
  elseif h.values.SkinLoadouts then
   local l=self.loadouts[role];if l then h:set('SkinKnife',l.Knife or'Real');h:set('SkinGun',l.Gun or'Real')end
  end
 end)

 -- effects on the tools in your hands and backpack
 local function tools()
  local out={};local char=h.me.Character;local pack=h.me:FindFirstChildOfClass('Backpack')
  for _,box in ipairs({char,pack})do if box then for _,t in ipairs(box:GetChildren())do if t:IsA('Tool')then out[#out+1]=t end end end end
  return out
 end
 local function kindOf(tool)
  if tool.Name=='Knife'or tool:HasTag('Weapon_Knife')then return'Knife'end
  if tool.Name=='Gun'or tool:HasTag('Weapon_Gun')then return'Gun'end
 end
 local function assetOf(text)
  text=tostring(text or''):gsub('^%s+',''):gsub('%s+$','')
  if text==''then return nil end
  if text:match('^%d+$')then return'rbxassetid://'..text end
  if text:find('^rbxassetid://')or text:find('^rbxasset://')then return text end
  local make=getcustomasset or getsynasset
  if make and isfile and isfile(text)then local ok,asset=pcall(make,text);if ok then return asset end end
  return nil
 end
 local function removeNamed(handle,name)local o=handle:FindFirstChild(name);if o then o:Destroy()end end
 local function effects()
  local v=h.values
  for _,tool in ipairs(tools())do
   local handle=tool:FindFirstChild('Handle');local kind=kindOf(tool)
   if handle and handle:IsA('BasePart')then
    -- trail between two attachments along the handle's longest side
    if v.TrailOn and kind=='Knife'then
     local trail=handle:FindFirstChild('MM2HubTrail')
     if not trail then
      local size=handle.Size;local axis=size.X>=size.Y and size.X>=size.Z and Vector3.xAxis or size.Y>=size.Z and Vector3.yAxis or Vector3.zAxis
      local half=math.max(size.X,size.Y,size.Z)/2
      local a0,a1=Instance.new('Attachment'),Instance.new('Attachment');a0.Name,a1.Name='MM2HubT0','MM2HubT1';a0.Position=axis*-half;a1.Position=axis*half;a0.Parent,a1.Parent=handle,handle
      trail=Instance.new('Trail');trail.Name='MM2HubTrail';trail.Attachment0,trail.Attachment1=a0,a1;trail.LightEmission=1;trail.Parent=handle
     end
     trail.Color=ColorSequence.new(v.TrailColor);trail.Lifetime=v.TrailLife/10;trail.WidthScale=NumberSequence.new(v.TrailWidth/5,0)
     trail.Transparency=NumberSequence.new(0,1);trail.Enabled=true
    elseif handle:FindFirstChild('MM2HubTrail')then removeNamed(handle,'MM2HubTrail');removeNamed(handle,'MM2HubT0');removeNamed(handle,'MM2HubT1')end
    -- a small part welded to the handle
    local charm=handle:FindFirstChild('MM2HubCharm')
    if v.CharmOn and kind then
     if charm and charm.ClassName~=(v.CharmShape=='Ball'and'Part'or'Part')then charm:Destroy();charm=nil end
     if not charm then
      charm=Instance.new('Part');charm.Name='MM2HubCharm';charm.Size=Vector3.new(.4,.4,.4);charm.CanCollide=false;charm.CanQuery=false;charm.CanTouch=false;charm.Massless=true
      local weld=Instance.new('Weld');weld.Part0=handle;weld.Part1=charm;weld.Parent=charm;charm.Parent=handle
     end
     charm.Shape=v.CharmShape=='Ball'and Enum.PartType.Ball or v.CharmShape=='Cylinder'and Enum.PartType.Cylinder or Enum.PartType.Block
     charm.Color=v.CharmColor;local weld=charm:FindFirstChildOfClass('Weld');if weld then weld.C0=CFrame.new(v.CharmX,v.CharmY,v.CharmZ)end
    elseif charm then charm:Destroy()end
   end
   -- weapon sounds
   for _,sound in ipairs(tool:GetDescendants())do if sound:IsA('Sound')then
    local o=self.originals[sound]
    local asset=v.WeaponSoundOn and assetOf(v.WeaponSoundId)
    if asset then
     if not o then o={SoundId=sound.SoundId,Volume=sound.Volume};self.originals[sound]=o end
     if sound.SoundId~=asset then sound.SoundId=asset end;sound.Volume=v.WeaponSoundVol/100
    elseif o then pcall(function()sound.SoundId=o.SoundId;sound.Volume=o.Volume end);self.originals[sound]=nil end
   end end
  end
  -- animation pack: the character's own Animate script holds the ids
  local char=h.me.Character;local animate=char and char:FindFirstChild('Animate')
  if animate then
   local slots={{'idle','Animation1',v.AnimIdle},{'walk','WalkAnim',v.AnimWalk},{'run','RunAnim',v.AnimRun}}
   for _,s in ipairs(slots)do
    local folder=animate:FindFirstChild(s[1]);local anim=folder and folder:FindFirstChild(s[2])
    if anim and anim:IsA('Animation')then
     local asset=v.AnimPackOn and assetOf(s[3]);local o=self.originals[anim]
     if asset then if not o then o={AnimationId=anim.AnimationId};self.originals[anim]=o end;if anim.AnimationId~=asset then anim.AnimationId=asset end
     elseif o then anim.AnimationId=o.AnimationId;self.originals[anim]=nil end
    end
   end
  end
 end
 local nextEffects=0
 function self:step(now)
  if now<nextEffects then return end;nextEffects=now+.5
  local ok,err=pcall(effects);if not ok then h:fail('Skin effects',tostring(err))end
 end

 -- emote and inspect: load an animation on the local character and play it; playing it again stops it
 local playing={}
 local function play(id,label)
  local asset=assetOf(id);if not asset then h:notify('Type an animation id for '..label..' first');return end
  local char=h.me.Character;local hum=char and char:FindFirstChildOfClass('Humanoid');local animator=hum and hum:FindFirstChildOfClass('Animator')
  if not animator then h:notify('No character to animate');return end
  if playing[label]then pcall(function()playing[label]:Stop()end);playing[label]=nil;return end
  local anim=Instance.new('Animation');anim.AnimationId=asset
  local ok,track=pcall(animator.LoadAnimation,animator,anim);if not ok then h:notify(label..': '..tostring(track));return end
  playing[label]=track;track.Stopped:Connect(function()if playing[label]==track then playing[label]=nil end end);track:Play()
 end
 function self:emote()play(h.values.EmoteId,'Emote')end
 function self:inspect()play(h.values.InspectId,'Inspect')end
 h.setters.InspectNow=function(on)if on then task.defer(function()self:inspect();h:set('InspectNow',false)end)end;return true end

 -- victory pose: a standard emote played when a round ends and you were still alive
 local poseTrack
 function self:pose()
  local id=POSES[h.values.VictoryPose];if not id then return end
  local char=h.me.Character;local hum=char and char:FindFirstChildOfClass('Humanoid');local animator=hum and hum:FindFirstChildOfClass('Animator')
  if not animator then h:notify('No character to pose');return end
  if poseTrack then pcall(function()poseTrack:Stop()end)end
  local anim=Instance.new('Animation');anim.AnimationId='rbxassetid://'..id
  local ok,track=pcall(animator.LoadAnimation,animator,anim);if not ok then h:notify('Pose: '..tostring(track));return end
  poseTrack=track;track.Priority=Enum.AnimationPriority.Action;track.Looped=true;track:Play()
  task.delay(h.values.VictoryPoseTime,function()if poseTrack==track then pcall(function()track:Stop()end);poseTrack=nil end end)
 end
 world:onRound(function(kind,_,alive)if kind=='end'and alive and h.values.VictoryPoseOn then task.delay(.6,function()if not h.dead then self:pose()end end)end end)

 -- pets: only reported, never faked. A pet is looked for as a child of the character or a model named after you in workspace.
 h.setters.PetOn=function(on)
  if not on then return true end
  local found=false
  local char=h.me.Character
  if char then for _,c in ipairs(char:GetChildren())do if c.Name:lower():find('pet')then found=true end end end
  if not found then for _,c in ipairs(h.world:GetChildren())do if c:IsA('Model')and c.Name:lower():find('pet')and c.Name:find(h.me.Name)then found=true end end end
  if not found then h:notify('No pet found on this client, so there is nothing to re-skin');return false,'No pet found'end
  h:notify('A pet was found, but no pet skin path exists yet');return false,'Pet skins are not implemented'
 end

 h.cleanups[#h.cleanups+1]=function()
  for _,tool in ipairs(tools())do
   local handle=tool:FindFirstChild('Handle')
   if handle then removeNamed(handle,'MM2HubTrail');removeNamed(handle,'MM2Hub'..'T0');removeNamed(handle,'MM2HubT1');removeNamed(handle,'MM2HubCharm')end
  end
  for obj,o in pairs(self.originals)do pcall(function()for k,v in pairs(o)do obj[k]=v end end)end
  for _,track in pairs(playing)do pcall(function()track:Stop()end)end
  if poseTrack then pcall(function()poseTrack:Stop()end)end
 end
 self:rebuildList();loadLoadout()
 return self
end
return SkinExtras
