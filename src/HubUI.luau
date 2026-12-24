-- Builds the menu on Snowfall UI (Drawing based). Every catalog row becomes one option; a poll keeps the menu and h.values in step,
-- so config loads, key presses and code that calls h:set all end up on screen and the other way round.
local HubUI={}
local COLUMN=635 -- usable height of one column, in pixels, with the 720 px window
local HEADER=250 -- width available for the tab names of one tabbed box
local TABS={'Auto Farm','Combat','Player','Visuals','Murderer','Sheriff','Settings'}
local SHORT={['Skeleton and health']='Skeleton',['Chams and lines']='Chams',['Player ESP']='Players',['Role colors']='Colors',['Aim assistance']='Aim assist',
 ['Session monitor']='Session',['Movement values']='Values',['World physics']='World',['Full bag and pickup']='Full bag'}
local NO_LIMIT={CoinRange={[2000]='No limit'},AutoGunDistance={[1000]='No limit'},MaxCoinDistance={[0]='Any'}}
-- Toggles that get a key chip: the key flips the control.
local KEYED={GrabGun=true,Farm=true,Fly=true,NoClip=true,Speed=true,Jump=true,ESP=true,KillAura=true,AutoShoot=true,AimAssist=true,Chams=true}
local DANGER={'invalid','not available','failed','rolled back','over 256','no target','not valid'}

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

function HubUI.new(h,Snowfall,combat,farm,esp,boxes)
 local self={bindings={},byKey={},last={},actions={},nextPoll=0,nextStats=0,nextRoster=0,rosterKey=''}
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
  elseif row.kind=='color'then
   -- Colors only exist as an extra on a toggle in this library; the toggle itself does nothing.
   option={type='toggle',name=row.label,value=true,extra={type='single colorpicker',name=row.label,color={math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)}}}
  end
  add(row.tab,row.group,option)
  local binding={key=row.key,tab=row.tab,group=group(row.tab,row.group).name,name=option.name,kind=row.kind,row=row}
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

 action('Murderer','Melee','Attack selected player',function()local player=selected();if player then combat:killPass(true,player.Name)end end)
 action('Murderer','Throwing','Throw at target',function()if not combat:throw()then h:notify('No target, or the knife is not ready')end end)
 action('Sheriff','Shooting','Shoot murderer (Q)',function()if not combat:shoot()then h:notify('No target, or the gun is not ready')end end)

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
 add('Settings','Cheat Settings',{type='toggle',name='Menu Accent',value=false,extra={type='single colorpicker',name='Accent Color',color={86,186,255}}})
 add('Settings','Cheat Settings',{type='toggle',name='Watermark',value=true})
 add('Settings','Cheat Settings',{type='toggle',name='Custom Menu Name',value=false})
 add('Settings','Cheat Settings',{type='textbox',name='MenuName',text='MM2 Monitor'})
 add('Settings','Cheat Settings',{type='button',name='Set Clipboard Game ID'})
 add('Settings','Cheat Settings',{type='button',name='Unload Cheat',doubleclick=true})
 add('Settings','Cheat Settings',{type='toggle',name='Allow Unsafe Features',value=false})
 add('Settings','Configuration',{type='textbox',name='ConfigName',file=true,text=''})
 add('Settings','Configuration',{type='dropbox',name='Configs',value=1,values={'Default'}})
 add('Settings','Configuration',{type='button',name='Load Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Save Config',doubleclick=true})
 add('Settings','Configuration',{type='button',name='Delete Config',doubleclick=true})

 local menutable,overflow={},0
 for _,name in ipairs(TABS)do
  local entries,over=HubUI.layout(tabs[name].order);overflow+=over
  menutable[#menutable+1]={name=name,content=entries}
 end
 self.overflow=overflow
 local menu=Snowfall(menutable);self.menu=menu

 -- Values the library does not own are mirrored once the menu exists.
 for _,binding in ipairs(self.bindings)do self.last[binding.key]=h.values[binding.key]end
 for key in pairs(KEYED)do
  local binding=self.byKey[key]
  if binding then menu.options[binding.tab][binding.group][binding.name][5].event:connect(function()
   if not h.dead then h:set(key,not h.values[key])end
  end)end
 end
 menu.ButtonPressed:connect(function(tab,groupName,name)
  if h.dead then return end
  if name=='Unload Cheat'then self.libraryUnload=true;h:destroy();return end
  local callback=self.actions[tab..'|'..groupName..'|'..name]
  if callback then local ok,message=pcall(callback);if not ok then h:fail('Menu',message)end end
 end)
 if overflow>0 then h:notify(overflow..' menu group(s) are taller than the window')end

 if h.monitor then
  h.monitor.MapToggled=function(open)if not h.dead then h:set('FloorPlan',open)end end
  h.monitor.HubNotify=function(kind,title,body)
   if h.dead then return false end
   local danger=kind=='review'or kind=='confirmed'
   pcall(menu.notify,tostring(title)..': '..tostring(body),danger and rgb(230,70,80)or nil);return true
  end
  h.cleanups[#h.cleanups+1]=function()if h.monitor then h.monitor.MapToggled=nil;h.monitor.HubNotify=nil end end
 end
 h.notification=function(message)
  if h.dead then return end
  local lower=string.lower(message);local danger=false
  for _,word in ipairs(DANGER)do if lower:find(word,1,true)then danger=true;break end end
  pcall(menu.notify,message,danger and rgb(230,70,80)or nil)
 end

 local function read(binding,option)
  local kind,row=binding.kind,binding.row
  if kind=='toggle'then return option[1]
  elseif kind=='slider'then
   local v=option[1];if row.round and row.round>0 then local m=10^row.round;v=math.floor(v*m+.5)/m end
   return math.clamp(v,row.min,row.max)
  elseif kind=='dropdown'then return option[6][option[1]]
  elseif kind=='color'then local c=option[5][1];return rgb(c[1],c[2],c[3])end
 end
 local function write(binding,option,value)
  local kind=binding.kind
  if kind=='toggle'or kind=='slider'then option[1]=value
  elseif kind=='dropdown'then option[1]=table.find(option[6],value)or 1
  elseif kind=='color'then local c=option[5][1];c[1],c[2],c[3]=math.floor(value.R*255+.5),math.floor(value.G*255+.5),math.floor(value.B*255+.5)end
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

 function self:step(now)
  if now>=self.nextPoll then self.nextPoll=now+.1;local t=h.profile and os.clock();self:poll();if t then h:prof('UI poll',t)end end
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
  local count=0;for _ in pairs(esp.pool)do count+=1 end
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
