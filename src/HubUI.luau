-- Builds the menu on Snowfall UI (Drawing based). Every catalog row becomes one option; a poll keeps the menu and h.values in step,
-- so config loads, key presses and code that calls h:set all end up on screen and the other way round.
local HubUI={}
local COLUMN=635 -- usable height of one column, in pixels, with the 720 px window
local HEADER=340 -- width available for the tab names of one tabbed box
local TABS={'Auto Farm','Combat','Player','Visuals','Style','Chams','World','Killfeed','Skins','Murderer','Sheriff','Settings'}
local SHORT={['Skeleton and health']='Skeleton',['Chams and lines']='Chams',['Player ESP']='Players',['Role colors']='Colors',['Aim assistance']='Aim assist',
 ['Session monitor']='Session',['Movement values']='Values',['World physics']='World',['Full bag and pickup']='Full bag'}
local NO_LIMIT={CoinRange={[2000]='No limit'},AutoGunDistance={[1000]='No limit'},MaxCoinDistance={[0]='Any'}}
-- Toggles that get a key chip: the key flips the control.
local KEYED={Blink=true,GrabGun=true,Farm=true,Fly=true,NoClip=true,Speed=true,Jump=true,ESP=true,KillAura=true,AutoShoot=true,AimAssist=true,Chams=true,InspectNow=true}

-- Presets. The panels are derived from one body color the same way the default palette is, so each theme is just an accent and a body.
local function shade(c,f)return Color3.new(math.clamp(c.R*f,0,1),math.clamp(c.G*f,0,1),math.clamp(c.B*f,0,1))end
local function preset(accent,body,snow)
 local base=Color3.fromRGB(body[1],body[2],body[3]);local white=Color3.new(1,1,1)
 return {accent=accent,accentDim={math.floor(accent[1]*.5),math.floor(accent[2]*.5),math.floor(accent[3]*.5)},
  panelTop=shade(base,1.9),panelMid=shade(base,1.65),panelBody=base,panelDeep=shade(base,.65),outline=shade(base,.25),
  textDim=base:Lerp(white,.45),text=base:Lerp(white,.78),textBright=base:Lerp(white,.95),
  snow={on=snow==true,count=72,speed=15,sway=8}}
end
local THEME_ORDER={'Christmas','BitchBot','Halloween','Summer','Midnight','Ocean','Emerald','Mint','Amethyst','Rose','Crimson','Blood Moon','Sunset','Gold','Graphite'}
local THEMES={
 Christmas=preset({86,186,255},{24,31,44},true),Halloween=preset({255,122,24},{22,14,28}),Summer=preset({255,205,64},{14,44,60}),Midnight=preset({125,130,255},{18,18,34}),Ocean=preset({45,205,200},{16,32,36}),
 Emerald=preset({60,220,130},{17,32,24}),Mint=preset({150,240,200},{22,34,32}),Amethyst=preset({175,105,255},{28,20,40}),
 Rose=preset({255,110,175},{36,20,32}),Crimson=preset({235,65,85},{32,18,22}),['Blood Moon']=preset({210,30,50},{14,10,12}),
 Sunset=preset({255,145,60},{36,24,20}),Gold=preset({240,200,70},{30,27,20}),Graphite=preset({210,214,224},{30,30,34}),
}
-- The library's original palette, before the Christmas recolor: neutral greys and a purple accent.
THEMES.BitchBot={accent={127,72,163},accentDim={87,32,123},panelTop=Color3.fromRGB(50,50,50),panelMid=Color3.fromRGB(45,45,45),panelBody=Color3.fromRGB(35,35,35),
 panelDeep=Color3.fromRGB(30,30,30),outline=Color3.fromRGB(20,20,20),textDim=Color3.fromRGB(90,90,90),text=Color3.fromRGB(170,170,170),textBright=Color3.fromRGB(225,225,225),
 snow={on=false,count=72,speed=15,sway=8}}
local THEME_FILE='MM2Hub/theme.txt'
local function savedTheme()
 local ok,raw=pcall(function()return isfile and isfile(THEME_FILE)and readfile(THEME_FILE)end)
 if ok and type(raw)=='string'then raw=raw:match('^%s*(.-)%s*$');if raw=='Snowfall'then return'Christmas'end;if THEMES[raw]then return raw end end
 return'Christmas'
end
local function saveTheme(name)pcall(function()if writefile then if makefolder and isfolder and not isfolder('MM2Hub')then makefolder('MM2Hub')end;writefile(THEME_FILE,name)end end)end

local function wrap(text,width)
 if not text then return nil end
 local lines,line={},''
 for word in tostring(text):gmatch('%S+')do
  if #line+#word+1>width and #line>0 then lines[#lines+1]=line;line=word else line=#line>0 and line..' '..word or word end
 end
 if #line>0 then lines[#lines+1]=line end
 return table.concat(lines,'\n')
end
local function heightOf(option)
 local kind=option.type
 if kind=='slider'then return 30 elseif kind=='dropbox'or kind=='combobox'then return 40
 elseif kind=='button'or kind=='textbox'then return 28 elseif kind=='list'then return 22+22*option.size end
 return 18
end
local function fit(text,limit)text=tostring(text);return #text>limit and text:sub(1,limit-1)..'~'or text end

-- Packs the groups of one tab into two columns. A group that no longer fits becomes another tab of a tabbed box,
-- so nothing can run off the bottom of the window. Returns the menu table entries and how many groups overflowed anyway.
function HubUI.layout(groups)
 for _,g in ipairs(groups)do
  local sum=0;for _,o in ipairs(g.options)do sum+=heightOf(o)end
  g.plain=24+sum+2;g.multi=28+sum+2
 end
 local columns={{h=0,boxes={}},{h=0,boxes={}}}
 local function push(col,box)col.boxes[#col.boxes+1]=box;col.h+=box.h+6 end
 local function header(box,extra)local w=extra and #extra*7+10 or 0;for _,g in ipairs(box.groups)do w+=#g.name*7+10 end;return w end
 local overflow=0
 for _,g in ipairs(groups)do
  local col=columns[1].h<=columns[2].h and columns[1]or columns[2]
  if col.h+g.plain<=COLUMN then push(col,{groups={g},h=g.plain})
  else
   local best,bestCol,bestH,bestTotal
   for _,c in ipairs(columns)do for _,box in ipairs(c.boxes)do
    local newH=g.multi;for _,m in ipairs(box.groups)do newH=math.max(newH,m.multi)end
    local total=c.h-box.h+newH
    if header(box,g.name)<=HEADER and total<=COLUMN+6 and(not bestTotal or total<bestTotal)then best,bestCol,bestH,bestTotal=box,c,newH,total end
   end end
   if best then best.groups[#best.groups+1]=g;bestCol.h+=bestH-best.h;best.h=bestH
   else overflow+=1;push(col,{groups={g},h=g.plain})end
  end
 end
 local entries={}
 for index,col in ipairs(columns)do
  local side=index==1 and'left'or'right'
  for _,box in ipairs(col.boxes)do
   if #box.groups==1 then entries[#entries+1]={name=box.groups[1].name,autopos=side,content=box.groups[1].options}
   else
    local names,entry={},{autopos=side,size=box.h}
    for i,g in ipairs(box.groups)do names[i]=g.name;entry[i]={content=g.options}end
    entry.name=names;entries[#entries+1]=entry
   end
  end
 end
 return entries,overflow
end

function HubUI.new(h,Snowfall,combat,farm,esp,boxes,tools)
 local self={bindings={},byKey={},last={},actions={},nextPoll=0,nextStats=0,nextRoster=0,rosterKey=''}
 local themeName=savedTheme()
 self.themeIndex=table.find(THEME_ORDER,themeName)or 1
 local rgb=Color3.fromRGB
 local tabs={}
 for _,name in ipairs(TABS)do tabs[name]={order={},byName={}}end
 local function group(tab,catalogName)
  local t=tabs[tab];local g=t.byName[catalogName]
  if not g then g={name=SHORT[catalogName]or catalogName,catalog=catalogName,options={},used={}};t.byName[catalogName]=g;t.order[#t.order+1]=g end
  return g
 end
 local function add(tab,catalogName,option)
  local g=group(tab,catalogName)
  while g.used[option.name]do option.name=option.name..' 'end
  g.used[option.name]=true;g.options[#g.options+1]=option;return option
 end
 local function action(tab,catalogName,name,callback)
  local option=add(tab,catalogName,{type='button',name=name})
  self.actions[tab..'|'..group(tab,catalogName).name..'|'..option.name]=callback
  return option
 end

 for _,row in ipairs(h.catalog.rows)do
  local value=h.values[row.key];local option
  if row.kind=='toggle'then
   option={type='toggle',name=row.label,value=value==true,tooltip=wrap(row.help,46)}
   if KEYED[row.key]then option.extra={type='keybind',toggletype=2}end
  elseif row.kind=='slider'then
   local places=row.round or 0
   option={type='slider',name=row.label,value=value,minvalue=row.min,maxvalue=row.max,decimal=places>0 and 10^-places or nil,custom=NO_LIMIT[row.key]}
  elseif row.kind=='dropdown'then
   option={type='dropbox',name=row.label,value=table.find(row.values,value)or 1,values=row.values}
  elseif row.kind=='text'then
   option={type='textbox',name=row.label,text=value}
  elseif row.kind=='color'then
   -- Colors only exist as an extra on a toggle in this library; the toggle itself does nothing.
   option={type='toggle',name=row.label,value=true,extra={type='single colorpicker',name=row.label,color={math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}}}
  end
  add(row.tab,row.group,option)
  local binding={key=row.key,tab=row.tab,group=group(row.tab,row.group).name,name=option.name,kind=row.kind,row=row,def=option}
  self.bindings[#self.bindings+1]=binding;self.byKey[row.key]=binding
 end

 -- Live readouts. They are buttons whose text is rewritten, because this library has no label element.
 action('Auto Farm','Boxes','Open once',function()boxes:request();h:notify(boxes.status)end)
 add('Auto Farm','Boxes',{type='button',name='Boxes'})
 for _,name in ipairs({'Farm','Stats','Round','Currency','Monitor'})do add('Auto Farm','Session monitor',{type='button',name=name})end
 action('Auto Farm','Session monitor','Stop farming',function()for _,key in ipairs({'Farm','WinInnocent','WinSheriff','WinMurder','FarmEXP'})do h:set(key,false)end;h:notify('Farming stopped')end)
 action('Auto Farm','Session monitor','Reset stats',function()farm:resetStats()end)

 -- Player list. Actions use the selected player.
 local spectate
 local function endSpectate()if spectate then spectate:destroy();spectate=nil end end
 add('Player','Players',{type='list',name='Players',multiname={'Player'},size=6,columns=1})
 local function selected()
  local name=self.menu and self.menu.options.Player.Players.Players[1]
  local player=name and h.Players:FindFirstChild(name)
  if not player or player==h.me then h:notify('Pick another player in the list');return nil end
  return player
 end
 action('Player','Players','Spectate',function()
  local player=selected();if not player then return end
  endSpectate();local _,_,hum=h:avatar(player);local camera=h.world.CurrentCamera
  if not hum or not camera then h:notify('That player has no character');return end
  spectate=h.Scope.new();spectate:patch(camera,'CameraSubject',hum);h:notify('Spectating '..player.Name)
 end)
 action('Player','Players','Stop spectating',endSpectate)
 action('Player','Players','Teleport to',function()
  local player=selected();if not player then return end
  local _,own=h:avatar();local _,theirs=h:avatar(player)
  if own and theirs then own.CFrame=theirs.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a character')end
 end)
 action('Player','Players','Copy name',function()
  local player=selected();if not player then return end
  if type(setclipboard)=='function'then setclipboard(player.Name);h:notify('Copied '..player.Name)else h:notify('No clipboard here')end
 end)
 h.cleanups[#h.cleanups+1]=endSpectate

 action('Skins','Changer','Reset skins',function()if h.skins then h.skins.reset()end end)
 action('Skins','Browse','Favourite / Unfavourite',function()tools.extras:toggleFavourite()end)
 action('Skins','Loadouts','Use Current Skins For Role',function()tools.extras:saveLoadout()end)
 action('Skins','Animation','Play / Stop Emote',function()tools.extras:emote()end)
 action('Skins','Inventory','Open Inventory',function()tools.inventory:toggle()end)
 action('Skins','Inventory','Open 3D Preview',function()tools.skinPreview:toggle()end)
 action('Skins','Inventory','Apply Rarity And Nametag',function()tools.extras:applyTag()end)
 action('Skins','Inventory','Add Rarity',function()tools.extras:addRarity()end)
 action('Skins','Victory','Play Pose Now',function()tools.extras:pose()end)
 action('Style','Presets','Save Preset',function()tools.editor:savePreset()end)
 action('Style','Presets','Load Preset',function()tools.editor:loadPreset()end)
 action('Style','Presets','Delete Preset',function()tools.editor:deletePreset()end).doubleclick=true
 action('Style','Presets','Reset This Element',function()tools.editor:resetElement()end)
 action('Style','Presets','Reset This Role',function()tools.editor:resetRole()end).doubleclick=true
 action('Killfeed','Test','Preview Kills',function()h.killfeedPreview()end)
 action('Killfeed','Test','Clear Feed',function()h.killfeedClear()end)
 action('World','Feedback','Preview Hit Sound',function()h.previewSound('hit')end)
 action('World','Feedback','Preview Kill Sound',function()h.previewSound('kill')end)
 action('Style','Presets','Open Preview',function()tools.preview:toggle()end)
 action('Chams','Cham presets','Save Cham Preset',function()tools.editor:saveChamPreset()end)
 action('Chams','Cham presets','Load Cham Preset',function()tools.editor:loadChamPreset()end)
 action('Murderer','Melee','Attack selected player',function()local player=selected();if player then combat:killPass(true,player.Name)end end)
 action('Murderer','Throwing','Throw at target',function()if not combat:throw()then h:notify('No target, or the knife is not ready')end end)
 action('Sheriff','Shooting','Shoot murderer (Q)',function()if not combat:press()then h:notify('No murderer to shoot, or you have no gun')end end)

 action('Settings','Color animation','Stop All Animations',function()h.colorAnim:stopAll()end)

 -- Config backup. The menu's own Configuration group saves and loads files.
 action('Settings','Backup','Copy config JSON',function()
  if type(setclipboard)~='function'then h:notify('No clipboard here');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Config copied')
 end)
 action('Settings','Backup','Paste config JSON',function()
  if type(getclipboard)~='function'then h:notify('No clipboard here');return end
  local ok,body=pcall(getclipboard);if not ok or type(body)~='string'or body==''then h:notify('Clipboard is empty');return end
  if #body>262144 then h:notify('Config is over 256 KB');return end
  local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not parsed then h:notify('That is not valid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end)
 local reset=action('Settings','Backup','Reset all settings',function()local _,message=h:apply({version=1,values=h.catalog.values()});h:notify(message)end)
 reset.doubleclick=true
 add('Settings','Backup',{type='button',name='Diagnostics'})

 -- Floor plan: the toggle drives the monitor, and F8 on the monitor side flips the toggle back.
 h.setters.FloorPlan=function(on)
  local m=h.monitor;if not m then return false,'Floor plan is not available'end
  if m.IsMapOpen and m.IsMapOpen()==on then return true end
  if on and m.OpenMap then m.OpenMap()elseif not on and m.CloseMap then m.CloseMap()end
  return true
 end

 -- Entries the library looks up by name.
 add('Visuals','Keybinds',{type='toggle',name='Log Keybinds',value=false,tooltip='Notify when a key flips a control.'})
 local themeDef=add('Settings','Cheat Settings',{type='dropbox',name='Theme',value=self.themeIndex,values=THEME_ORDER})
 local accentDef=add('Settings','Cheat Settings',{type='toggle',name='Menu Accent',value=false,extra={type='single colorpicker',name='Accent Color',color=table.clone(THEMES[themeName].accent)}})
 add('Settings','Cheat Settings',{type='toggle',name='Watermark',value=false})
 add('Settings','Cheat Settings',{type='toggle',name='Custom Menu Name',value=false})
 add('Settings','Cheat Settings',{type='textbox',name='MenuName',text='bitchbot.cc'})
 add('Settings','Cheat Settings',{type='button',name='Set Clipboard Game ID'})
 add('Settings','Cheat Settings',{type='button',name='Unload Cheat',doubleclick=true})
 add('Settings','Cheat Settings',{type='toggle',name='Allow Unsafe Features',value=false})
 add('Settings','Configuration',{type='textbox',name='ConfigName',file=true,text=''})
 add('Settings','Configuration',{type='dropbox',name='Configs',value=1,values={'Default'}})
 add('Settings','Configuration',{type='button',name='Load Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Save Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Delete Config',doubleclick=true})

 -- Group order per tab. Groups not listed keep their catalog order after the listed ones.
 local GROUP_ORDER={
  Settings={'Cheat Settings','Configuration','Anticheat','Server hopping','General','Optimizer','Performance','Backup'},
 }
 for tabName,wanted in pairs(GROUP_ORDER)do
  local rank={};for i,name in ipairs(wanted)do rank[name]=i end
  local order=tabs[tabName].order
  for i,g in ipairs(order)do g.position=i end
  table.sort(order,function(a,b)
   local ra,rb=rank[a.name]or 100+a.position,rank[b.name]or 100+b.position
   return ra<rb
  end)
 end
 local menutable,overflow={},0
 for _,name in ipairs(TABS)do
  local entries,over=HubUI.layout(tabs[name].order);overflow+=over
  menutable[#menutable+1]={name=name,content=entries}
 end
 self.overflow=overflow
 local menu
 -- Hooks that belong to one menu instance; run again whenever the menu is rebuilt for a new theme.
 local function attach()
  for _,binding in ipairs(self.bindings)do self.last[binding.key]=h.values[binding.key]end
  for key in pairs(KEYED)do
   local binding=self.byKey[key]
   if binding then
    local keybind=menu.options[binding.tab][binding.group][binding.name][5]
    -- only a key that is actually bound may flip a control
    keybind.event:connect(function()if not h.dead and keybind[1]~=nil then h:set(key,not h.values[key])end end)
   end
  end
  menu.ButtonPressed:connect(function(tab,groupName,name)
   if h.dead then return end
   if name=='Unload Cheat'then self.libraryUnload=true;h:destroy();return end
   local callback=self.actions[tab..'|'..groupName..'|'..name]
   if callback then local ok,message=pcall(callback);if not ok then h:fail('Menu',message)end end
  end)
 end
 menu=Snowfall(menutable,THEMES[themeName]);self.menu=menu;attach()
 h.menuState=function()return menu end
 h.themeColors=function()return THEMES[themeName]end
 h.openTab=function(name)if menu and menu.goto_tab then return menu:goto_tab(name)end;return false end
 if overflow>0 then h:notify(overflow..' menu group(s) are taller than the window')end

 -- Notifications for modules switched on or off. A config load can flip dozens at once, so those are merged into one card.
 self.flips={}
 h.scope:connect(h.changed.Event,function(key,value)
  local binding=self.byKey[key]
  if binding and binding.kind=='toggle'and key~='GrabGun'then self.flips[#self.flips+1]={(binding.row.label:gsub('^Enable ','')),value==true}end
 end)
 function self:flushFlips()
  local flips=self.flips;if #flips==0 then return end;self.flips={}
  if #flips>3 then pcall(menu.notify,#flips..' settings changed');return end
  for _,flip in ipairs(flips)do pcall(menu.notify,flip[1]..(flip[2]and' enabled'or' disabled'))end
 end

 if h.monitor then
  h.monitor.MapToggled=function(open)if not h.dead then h:set('FloorPlan',open)end end
  h.monitor.HubNotify=function(kind,title,body)
   if h.dead then return false end
   pcall(menu.notify,tostring(title)..': '..tostring(body));return true
  end
  h.cleanups[#h.cleanups+1]=function()if h.monitor then h.monitor.MapToggled=nil;h.monitor.HubNotify=nil end end
 end
 h.notification=function(message)
  if h.dead then return end
  pcall(menu.notify,message)
 end

 local function read(binding,option)
  local kind,row=binding.kind,binding.row
  if kind=='toggle'then return option[1]
  elseif kind=='slider'then
   local v=option[1];if row.round and row.round>0 then local m=10^row.round;v=math.floor(v*m+.5)/m end
   return math.clamp(v,row.min,row.max)
  elseif kind=='dropdown'then return option[6][option[1]]
  elseif kind=='color'then local c=option[5][1];return rgb(c[1],c[2],c[3])
  elseif kind=='text'then return type(option[1])=='string'and option[1]or nil end
 end
 local function write(binding,option,value)
  local kind=binding.kind
  if kind=='toggle'or kind=='slider'then option[1]=value
  elseif kind=='dropdown'then option[1]=table.find(option[6],value)or 1
  elseif kind=='color'then local c=option[5][1];c[1],c[2],c[3]=math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)
  elseif kind=='text'then option[1]=value;if option[4]and option[4].text then option[4].text.Text=value end end
  menu:refresh_option(binding.tab,binding.group,binding.name)
 end

 function self:poll()
  for _,binding in ipairs(self.bindings)do
   local option=menu.options[binding.tab][binding.group][binding.name]
   -- the box and currency lists are replaced while the game runs
   if binding.kind=='dropdown'and option[6]~=binding.row.values then
    option[6]=binding.row.values;option[1]=table.find(option[6],h.values[binding.key])or 1;menu:refresh_option(binding.tab,binding.group,binding.name)
   end
   local ui,last,live=read(binding,option),self.last[binding.key],h.values[binding.key]
   if ui~=nil then
    if ui~=last then
     self.last[binding.key]=ui
     if ui~=live then
      local ok,message=h:set(binding.key,ui)
      if not ok then write(binding,option,h.values[binding.key]);self.last[binding.key]=h.values[binding.key];if message then h:notify(message)end end
     end
    elseif live~=ui then write(binding,option,live);self.last[binding.key]=live end
   end
  end
 end

 local function text(tab,groupName,name,value)
  local option=menu.options[tab][groupName][name]
  if option and option[4]and option[4].text then option[4].text.Text=fit(value,36)end
 end
 function self:refreshRoster(now)
  local names={};for _,player in ipairs(h.roster)do if player~=h.me then names[#names+1]=player.Name end end
  table.sort(names);local key=table.concat(names,'\0')
  if key==self.rosterKey then return end
  self.rosterKey=key
  local list=menu.options.Player.Players.Players;menu.list.removeall(list)
  for _,name in ipairs(names)do menu.list.addval(list,{{name,Color3.new(1,1,1)}})end
  if list[1]and not table.find(names,list[1])then list[1]=nil end
 end

 -- A theme changes colors the library bakes into every drawing, so the menu is rebuilt from the current values with the new palette.
 function self:rebuild(name)
  if self.rebuilding or not THEMES[name]then return end
  self.rebuilding=true
  for _,binding in ipairs(self.bindings)do
   local def,option=binding.def,menu.options[binding.tab][binding.group][binding.name]
   local value=h.values[binding.key]
   if binding.kind=='toggle'then def.value=value==true
   elseif binding.kind=='slider'then def.value=value
   elseif binding.kind=='dropdown'then def.value=table.find(binding.row.values,value)or 1
   elseif binding.kind=='text'then def.text=value
   elseif binding.kind=='color'then def.extra.color={math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}end
   if def.extra and def.extra.type=='keybind'then def.extra.key=option[5][1]end
  end
  themeName=name;saveTheme(name)
  themeDef.value=table.find(THEME_ORDER,name)or 1;self.themeIndex=themeDef.value;accentDef.extra.color=table.clone(THEMES[name].accent)
  local where={x=menu.x,y=menu.y,tab=menu.activetab}
  pcall(menu.unload,menu)
  local ok,message=pcall(function()menu=Snowfall(menutable,THEMES[name],where);self.menu=menu;attach()end)
  self.rebuilding=false
  if not ok then h:fail('Theme',message)end
 end
 function self:step(now)
  if self.rebuilding then return end
  local picker=menu.options.Settings['Cheat Settings'].Theme
  if picker and picker[1]~=self.themeIndex then
   self.themeIndex=picker[1]
   local name=THEME_ORDER[picker[1]];if name then task.spawn(self.rebuild,self,name);return end
  end
  if now>=self.nextPoll then self.nextPoll=now+.1;local t=h.profile and os.clock();self:poll();self:flushFlips();if t then h:prof('UI poll',t)end end
  if now<self.nextStats then return end;self.nextStats=now+.5
  local statsStart=h.profile and os.clock()
  local rate=farm.activeTime>5 and farm.collected/(farm.activeTime/60)or 0
  text('Auto Farm','Session','Farm','Farm: '..string.lower(h.farmStatus))
  text('Auto Farm','Session','Stats',string.format('%d coins | %.1f/min | %dm%02ds',farm.collected,rate,math.floor(farm.activeTime/60),math.floor(farm.activeTime%60)))
  local map=h:map();local role,alive=h:role(h.me)
  text('Auto Farm','Session','Round',(map and map.Name or'Lobby')..' | '..tostring(role or'dead')..(alive and''or' (inactive)'))
  local monitor=h.monitor;text('Auto Farm','Session','Monitor','Monitor: '..string.lower(tostring(monitor and monitor.Status or'unavailable')))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..' '..tostring(row.value)..(row.limit and'/'..row.limit or'')end end end
  text('Auto Farm','Session','Currency',#totals>0 and table.concat(totals,' | ')or'Waiting for a round counter')
  text('Auto Farm','Boxes','Boxes',boxes.status..' | opened '..boxes.opened..' | '..boxes.lastDrop)
  local count=0;for _,t in pairs(esp.targets)do if t.alpha>0 then count+=1 end end
  text('Settings','Backup','Diagnostics','ESP: '..count..' players | '..#esp.coinList..' coins')
  self:refreshRoster(now)
  if statsStart then h:prof('UI status',statsStart)end
 end

 function self:unload()
  if self.libraryUnload or menu.unloaded then return end
  pcall(menu.unload,menu)
 end
 h.cleanups[#h.cleanups+1]=function()self:unload()end
 return self
end
return HubUI
