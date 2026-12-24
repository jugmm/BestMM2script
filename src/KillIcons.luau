-- Weapon icons for the kill feed. A player's equipped weapon is a skin key (EquippedKnife / EquippedGun). Common, Uncommon and Rare
-- skins get the feed's default knife or gun icon; Legendary and above (Godly, Ancient, Unique, Classic, events...) get a flat white
-- silhouette of their own model, built once with the skin changer's model builder and cached.
local KillIcons={}
local PLAIN={Common=true,Uncommon=true,Rare=true}

function KillIcons.new(h,Visuals,SkinChanger)
 local self={templates={},cache={}}
 local sync;pcall(function()sync=require(h.ReplicatedStorage.Database.Sync)end)
 local byKey,byName={},{}
 for _,e in ipairs(h.skins.entries)do byKey[e.key]=e;byName[e.t..'|'..tostring(e.nm):lower()]=e end

 -- Everything that would colour or light the model is removed: it must read as a shape, not as a picture.
 local function flatten(model)
  for _,d in ipairs(model:GetDescendants())do
   if d:IsA('BasePart')then
    if d.Transparency>=.9 then d:Destroy()
    else d.Color=Color3.new(1,1,1);d.Material=Enum.Material.SmoothPlastic;d.Reflectance=0;d.CastShadow=false;if d:IsA('MeshPart')then pcall(function()d.TextureID=''end)end end
   elseif d:IsA('SpecialMesh')then d.TextureId=''
   elseif d:IsA('SurfaceAppearance')or d:IsA('Decal')or d:IsA('Texture')or d:IsA('ParticleEmitter')or d:IsA('Light')or d:IsA('Beam')or d:IsA('Trail')
    or d:IsA('Sound')or d:IsA('Fire')or d:IsA('Smoke')or d:IsA('Sparkles')then d:Destroy()end
  end
 end

 -- A model of the killer's real tool at the moment of the kill, for skins the database has no model of (new events, anything missing).
 -- Parts keep their world positions, so the grip point is the hand's position: handle * Grip^-1.
 local function fromTool(tool)
  local handle=tool:FindFirstChild('Handle');if not handle or not handle:IsA('BasePart')then return nil end
  local model=Instance.new('Model')
  for _,d in ipairs(tool:GetDescendants())do
   if d:IsA('BasePart')and d.Transparency<.9 then
    local ok,copy=pcall(d.Clone,d)
    if ok and copy then
     for _,child in ipairs(copy:GetChildren())do if not child:IsA('DataModelMesh')then child:Destroy()end end -- scripts, welds, effects, attachments go
     copy.Anchored=true;copy.CFrame=d.CFrame;copy.Parent=model
    end
   end
  end
  if #model:GetChildren()==0 then model:Destroy();return nil end
  local ok,hand=pcall(function()return(handle.CFrame*tool.Grip:Inverse()).Position end)
  if ok then model:SetAttribute('grip',hand)end
  return model
 end

 Visuals.setWeaponIcons(function(key,_kind,tool)
  local entry=byKey[key]
  local rarity=sync and sync.Weapons and sync.Weapons[key]and sync.Weapons[key].Rarity or entry and entry.rarity
  if PLAIN[rarity]or key=='DefaultKnife'or key=='DefaultGun'then return nil end
  local template=self.templates[key]
  if template==nil then
   self.templates[key]=false -- being built; a second request meanwhile just keeps the default icon
   local model
   if entry then
    model=SkinChanger.preview(self.cache,entry)
    if model then
     -- where the hand holds it, in the model's own space: that is the handle end, which the icon puts on the right
     local g=entry.raw and entry.raw.g;if type(g)=='table'and #g>=3 then model:SetAttribute('grip',Vector3.new(g[1],g[2],g[3]))end
    end
   end
   if not model and tool and tool.Parent then model=fromTool(tool)end
   if model then flatten(model);self.templates[key]=model else self.templates[key]=nil end -- nil: try again with the next kill
   template=self.templates[key]
  end
  return template and template:Clone()or nil
 end)
 -- What you show is what you chose in the skin changer, not what the game has you equipped.
 Visuals.setWeaponResolver(function(player,kind)
  if player~=h.me or not h.values.SkinChanger then return nil end
  local label=h.values[kind=='Gun'and'SkinGun'or'SkinKnife']
  if not label or label==''or label=='Real'then return nil end
  local entry=byKey[label]or byName[kind..'|'..tostring(label):lower()]
  return entry and entry.t==kind and entry.key or nil
 end)
 h.cleanups[#h.cleanups+1]=function()for _,model in pairs(self.templates)do if model then pcall(function()model:Destroy()end)end end end
 h.killIcons=self
 return self
end
return KillIcons
