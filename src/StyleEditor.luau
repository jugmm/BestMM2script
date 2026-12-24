-- Connects the 'Edit' controls of the Style tab to the per-role style store. Choosing a role and an element loads that element's current values
-- into the controls (without writing them back); changing a control writes one override for the chosen role and element.
local StyleEditor={}

local FONTS={'UI','System','Plex','Monospace'}
-- control key -> style property, with how the control's number maps to the stored one
local MAP={
 StyleShow={'show'},StyleColor={'color'},StyleColor2={'color2'},StyleTransparency={'transparency',100},StyleOutline={'outline'},StyleOutlineColor={'outlineColor'},
 StyleOutlineTransparency={'outlineTransparency',100},StyleThickness={'thickness'},StyleOutlineThickness={'outlineThickness'},StyleFill={'fill'},
 StyleFillTransparency={'fillTransparency',100},StyleBoxStyle={'boxStyle'},StyleCornerLength={'cornerLength',100},StyleSegments={'segments'},StyleFont={'font',nil,true},
 StyleSize={'size'},StyleShadow={'shadow'},StyleShadowColor={'shadowColor'},StyleShadowOffset={'shadowOffset'},StyleShadowTransparency={'shadowTransparency',100},
 StyleBg={'bg'},StyleBgColor={'bgColor'},StyleBgTransparency={'bgTransparency',100},StyleBgPad={'bgPad'},StyleSlot={'slot'},StyleOrder={'order'},
 StyleAnchor={'anchor'},StyleDX={'dx'},StyleDY={'dy'},
}
StyleEditor.MAP=MAP

function StyleEditor.new(h,esp)
 local self={}
 local style,chams=esp.style,esp.chams
 local Style=esp.StyleModule
 local loading=false
 local function role()local r=h.values.StyleRole;return r=='All Roles'and'All'or r end
 local function viewRole()local r=role();return r=='All'and'Innocent'or r end
 local function toStored(key,value)
  local m=MAP[key];if m[3]then return(table.find(FONTS,value)or 3)-1 end
  if m[2]then return value/m[2]end;return value
 end
 local function toControl(key,stored)
  local m=MAP[key];if m[3]then return FONTS[math.floor(stored)+1]or'Plex'end
  if m[2]then return math.floor(stored*m[2]+.5)end;return stored
 end
 -- What an element looks like when nothing is overridden: the same fallbacks the ESP uses.
 local function default(element,prop)
  local v=h.values;local r=viewRole()
  local roleColor=r=='Murderer'and v.MurdererColor or r=='Sheriff'and v.SheriffColor or r=='Hero'and v.HeroColor or r=='Innocent'and v.InnocentColor or v.UnknownColor
  local thickness=element=='box'and v.BoxThickness or element=='skeleton'and v.BoneWidth or element=='tracer'and v.LineWidth or element=='healthBar'and 3 or 1
  local layout=({role={'Above',1},name={'Above',2},distance={'Below',1},weapon={'Below',2},health={'Left',1}})[element]
  local shown=({box=v.Boxes,name=v.Names,role=v.RoleText,distance=v.Distance,weapon=v.Weapons,health=v.HealthNumber,healthBar=v.Health,skeleton=v.Skeleton,tracer=v.Tracers,arrow=v.Offscreen,chams=v.Chams})[element]
  local table_={show=shown,color=element=='role'and roleColor or(element=='name'or element=='distance'or element=='weapon'or element=='health')and Color3.new(1,1,1)or roleColor,
   color2=roleColor:Lerp(Color3.new(1,1,1),.6),transparency=0,outline=v.Outline,outlineColor=Color3.new(0,0,0),outlineTransparency=0,thickness=thickness,outlineThickness=thickness+2,
   fill=v.BoxFill,fillTransparency=element=='chams'and 1-v.ChamAlpha/100 or 1-v.FillAlpha/100,boxStyle=v.BoxStyle,cornerLength=v.CornerLength/100,segments=4,font=2,size=v.TextSize+2,
   shadow=false,shadowColor=Color3.new(0,0,0),shadowOffset=1,shadowTransparency=.3,bg=false,bgColor=Color3.new(0,0,0),bgTransparency=.5,bgPad=3,
   slot=layout and layout[1]or'Above',order=layout and layout[2]or 1,anchor='TopCenter',dx=0,dy=0}
  return table_[prop]
 end
 function self:loadSelection()
  loading=true
  local element,r=h.values.StyleElement,viewRole()
  for key,m in pairs(MAP)do
   local stored=style:get(r,element,m[1]);if stored==nil then stored=default(element,m[1])end
   if stored~=nil then
    local value=toControl(key,stored)
    local row=h.catalog.byKey[key]
    if row.kind=='slider'then value=math.clamp(value,row.min,row.max)end
    pcall(h.set,h,key,value)
   end
  end
  loading=false
 end
 for key,m in pairs(MAP)do
  h.setters[key]=function(value)
   if loading or h.applying then return true end -- a config load carries the controls' values; it must not write them as overrides
   local ok,why=style:set(role(),h.values.StyleElement,m[1],toStored(key,value));if not ok then return false,why end
   return true
  end
 end
 for _,key in ipairs({'StyleRole','StyleElement'})do
  h.setters[key]=function()if not loading then task.defer(function()if not h.dead then self:loadSelection()end end)end;return true end
 end
 style.listeners[#style.listeners+1]=function()if not loading then task.defer(function()if not h.dead then self:loadSelection()end end)end end

 -- presets
 local function refresh(rowKey,list)
  local row=h.catalog.byKey[rowKey];local values={'None'};for _,n in ipairs(list)do values[#values+1]=n end
  row.values=values;if not table.find(values,h.values[rowKey])then h.values[rowKey]='None'end
 end
 function self:refreshPresets()refresh('PresetList',style:listPresets());refresh('ChamPresetList',chams:listPresets())end
 local function report(ok,message)h:notify(message or(ok and'Done'or'Failed'))end
 function self:savePreset()report(style:savePreset(h.values.PresetName));self:refreshPresets()end
 function self:loadPreset()local n=h.values.PresetList;if n=='None'then h:notify('Pick a preset first');return end;report(style:loadPreset(n))end
 function self:deletePreset()local n=h.values.PresetList;if n=='None'then h:notify('Pick a preset first');return end;report(style:deletePreset(n));self:refreshPresets()end
 function self:saveChamPreset()report(chams:savePreset(h.values.ChamPresetName));self:refreshPresets()end
 function self:loadChamPreset()local n=h.values.ChamPresetList;if n=='None'then h:notify('Pick a preset first');return end;report(chams:loadPreset(n))end
 function self:resetElement()style:clear(role(),h.values.StyleElement);h:notify('Reset '..h.values.StyleElement)end
 function self:resetRole()style:clearRole(role());h:notify('Reset '..h.values.StyleRole)end
 h.onApplied=function()task.defer(function()if not h.dead then self:loadSelection()end end)end
 -- Box color: one switch for the color of every role's box. Role colors clears the override, so the box follows the role again.
 local function boxColor(mode,value)
  if mode=='Custom'then style:set('All','box','color',value)else style:clear('All','box','color')end
 end
 h.setters.BoxColorMode=function(value)boxColor(value,h.values.BoxColor);return true end
 h.setters.BoxColor=function(value)if h.values.BoxColorMode=='Custom'then boxColor('Custom',value)end;return true end
 self:refreshPresets();task.defer(function()if not h.dead then self:loadSelection()end end)
 return self
end
return StyleEditor
