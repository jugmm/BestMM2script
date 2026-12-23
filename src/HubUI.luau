-- Builds the menu on Quartz. Every catalog row becomes one element whose flag is the row key.
local HubUI={}
function HubUI.new(h,Library,combat,farm,esp,boxes)
 local self={controls={},groups={},tabs={},syncing=false,nextStats=0}
 local window=Library:CreateWindow({Title='MM2 Monitor',Size=Vector2.new(601,802),ToggleKey='Home',ConfigFolder='MM2 Monitor'})
 self.window=window
 local names={'Auto Farm','Combat','Player','Visuals','Murderer','Sheriff','Settings'}
 local sides={}
 for _,name in ipairs(names)do self.tabs[name]=window:AddTab(name);sides[name]=0 end
 -- Toggles that get a key chip. Everything else is menu-only.
 local keyed={Farm=true,Fly=true,NoClip=true,Speed=true,Jump=true,ESP=true,KillAura=true,AutoShoot=true,AimAssist=true,Chams=true}
 for _,row in ipairs(h.catalog.rows)do
  local groupKey=row.tab..'/'..row.group;local group=self.groups[groupKey]
  if not group then
   sides[row.tab]+=1
   group=sides[row.tab]%2==1 and self.tabs[row.tab]:AddLeftGroupbox(row.group)or self.tabs[row.tab]:AddRightGroupbox(row.group)
   self.groups[groupKey]=group
  end
  local info={Text=row.label,Default=h.values[row.key],Tooltip=row.help}
  local control
  if row.kind=='toggle'then
   control=group:AddToggle(row.key,info)
   if keyed[row.key]then control:AddKeybind(row.key..'Key',{Text=row.label,Default='None',Mode='Toggle'})end
  elseif row.kind=='slider'then info.Min=row.min;info.Max=row.max;info.Increment=10^-(row.round or 0);control=group:AddSlider(row.key,info)
  elseif row.kind=='dropdown'then info.Values=row.values;info.Search=#row.values>8;control=group:AddDropdown(row.key,info)
  elseif row.kind=='color'then control=group:AddColorPicker(row.key,info)end
  self.controls[row.key]=control
  control:OnChanged(function(value)
   if self.syncing or h.dead or value==nil then return end
   local ok,message=h:set(row.key,value)
   if not ok then
    self.syncing=true;control:Set(h.values[row.key]);self.syncing=false;h:notify(message)
   end
  end)
 end
 h.scope:connect(h.changed.Event,function(key,value)
  local c=self.controls[key];if not c then return end
  self.syncing=true;c:Set(value);self.syncing=false
 end)

 -- Floor plan: the toggle drives the monitor, and F8 on the monitor side flips the toggle back.
 h.setters.FloorPlan=function(on)
  local m=h.monitor;if not m then return false,'Floor plan is not available'end
  if m.IsMapOpen and m.IsMapOpen()==on then return true end
  if on and m.OpenMap then m.OpenMap()elseif not on and m.CloseMap then m.CloseMap()end
  return true
 end
 if h.monitor then
  h.monitor.MapToggled=function(open)if not h.dead then h:set('FloorPlan',open)end end
  local kinds={review='Danger',confirmed='Danger',cleared='Info'}
  h.monitor.HubNotify=function(kind,title,body)
   if h.dead then return false end
   Library:Notify({Title=title,Content=body,Type=kinds[kind]or'Info',Duration=kind=='review'and 7 or 5});return true
  end
  h.cleanups[#h.cleanups+1]=function()if h.monitor then h.monitor.MapToggled=nil;h.monitor.HubNotify=nil end end
 end

 -- ESP preview window: follows the ESP toggles and the innocent role color.
 local preview=window:AddPreview({Title='ESP Preview'})
 local partFor={Boxes='Box',Names='Name',Health='Health',Distance='Distance',Weapons='Tool',RoleText='Flags'}
 local function syncPreview(key,value)
  if partFor[key]then preview:Set(partFor[key],value==true)
  elseif key=='InnocentColor'and typeof(value)=='Color3'then for _,part in ipairs({'Box','Name','Flags'})do preview:SetColor(part,value)end end
 end
 for key in pairs(partFor)do syncPreview(key,h.values[key])end
 syncPreview('InnocentColor',h.values.InnocentColor)
 h.scope:connect(h.changed.Event,syncPreview)

 -- Boxes and session groups
 local boxGroup=self.groups['Auto Farm/Boxes']
 self.boxLabel=boxGroup:AddLabel('Boxes: off')
 boxGroup:AddButton({Text='Open once',Callback=function()boxes:request();h:notify(boxes.status)end})
 local session=self.groups['Auto Farm/Session monitor']
 self.farmLabel=session:AddLabel('Farm: off')
 self.statsLabel=session:AddLabel('Farmed: 0 coins | 0.0/min')
 self.roundLabel=session:AddLabel('Round: resolving...')
 self.currencyLabel=session:AddLabel('Currency: waiting for a counter')
 self.monitorLabel=session:AddLabel('Server monitor: connecting...')
 session:AddButtons({
  {Text='Stop farming',Callback=function()for _,key in ipairs({'Farm','WinInnocent','WinSheriff','WinMurder','FarmEXP'})do h:set(key,false)end;h:notify('Farming stopped')end},
  {Text='Reset stats',Callback=function()farm:resetStats()end},
 })

 -- Player list window. Actions use the selected player.
 local spectate
 local function endSpectate()if spectate then spectate:destroy();spectate=nil end end
 local function target(player)
  if player==h.me then h:notify('Pick another player');return nil end
  return player
 end
 window:AddPlayerList({
  Title='Players',
  OnSelect=function(player)h.selected=player~=h.me and player.Name or nil end,
  Buttons={
   {Text='Spectate',Callback=function(player)
    if not target(player)then return end
    endSpectate();local _,_,hum=h:avatar(player);local camera=h.world.CurrentCamera
    if not hum or not camera then h:notify('That player has no character');return end
    spectate=h.Scope.new();spectate:patch(camera,'CameraSubject',hum);h:notify('Spectating '..player.Name)
   end},
   {Text='Stop spectating',Callback=endSpectate},
   {Text='Teleport to',Callback=function(player)
    if not target(player)then return end
    local _,own=h:avatar();local _,theirs=h:avatar(player)
    if own and theirs then own.CFrame=theirs.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a character')end
   end},
   {Text='Copy name',Callback=function(player)if type(setclipboard)=='function'then setclipboard(player.Name);h:notify('Copied '..player.Name)else h:notify('No clipboard here')end end},
  },
 })
 h.cleanups[#h.cleanups+1]=endSpectate

 self.groups['Murderer/Melee']:AddButton({Text='Attack selected player',Callback=function()if h.selected then combat:killPass(true,h.selected)else h:notify('Pick a player in the player list first')end end})
 self.groups['Murderer/Throwing']:AddButton({Text='Throw at target',Callback=function()if not combat:throw()then h:notify('No target, or the knife is not ready')end end})
 self.groups['Sheriff/Shooting']:AddButton({Text='Shoot murderer (Q)',Callback=function()if not combat:shoot()then h:notify('No target, or the gun is not ready')end end})

 -- Config backup. Saving and loading configs lives on the Menu tab.
 local backup=self.tabs.Settings:AddRightGroupbox('Backup')
 backup:AddButton({Text='Copy config JSON',Callback=function()
  if type(setclipboard)~='function'then h:notify('No clipboard here');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Config copied')
 end})
 backup:AddInput('ImportJSON',{Text='Import config JSON',Placeholder='Paste JSON, then click away',NoSave=true,Callback=function(body)
  if body==''then return end
  if #body>262144 then h:notify('Config is over 256 KB');return end
  local ok,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not ok then h:notify('That is not valid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 backup:AddButton({Text='Reset all settings',Confirm=true,Callback=function()
  local _,message=h:apply({version=1,values=h.catalog.values()});h:notify(message)
 end})
 self.healthLabel=backup:AddLabel('ESP diagnostics will show here.')
 window:AddSettingsTab('Menu')
 Library:OnUnload(function()h:destroy()end)

 local function classify(message)
  local m=string.lower(message)
  if m:find('invalid')or m:find('not available')or m:find('failed')or m:find('rolled back')or m:find('over 256')or m:find('no target')or m:find('not valid')then return'Danger'end
  return'Info'
 end
 h.notification=function(message)
  if not h.dead then Library:Notify({Content=message,Type=classify(message),Duration=4})end
 end

 function self:step(now)
  if now<self.nextStats then return end;self.nextStats=now+.5
  self.farmLabel:SetText('Farm: '..string.lower(h.farmStatus))
  local rate=farm.activeTime>5 and farm.collected/(farm.activeTime/60)or 0
  self.statsLabel:SetText(string.format('Farmed: %d coins | %.1f/min | %dm %02ds',farm.collected,rate,math.floor(farm.activeTime/60),math.floor(farm.activeTime%60)))
  local boxValues=h.catalog.byKey.BoxID.values;local boxKey=table.concat(boxValues,'\0')
  if boxKey~=self.boxKey then self.boxKey=boxKey;self.controls.BoxID:SetValues(boxValues)end
  local payValues=h.catalog.byKey.BoxCurrency.values;local payKey=table.concat(payValues,'\0')
  if payKey~=self.payKey then self.payKey=payKey;self.controls.BoxCurrency:SetValues(payValues)end
  self.boxLabel:SetText('Boxes: '..boxes.status..' | opened '..boxes.opened..'\nLast drop: '..boxes.lastDrop)
  local map=h:map();local role,alive=h:role(h.me)
  self.roundLabel:SetText('Map: '..(map and map.Name or'lobby')..' | '..tostring(role or'dead')..(alive and''or' | inactive'))
  local monitor=h.monitor;self.monitorLabel:SetText('Server monitor: '..string.lower(tostring(monitor and monitor.Status or'unavailable')))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..': '..tostring(row.value)..(row.limit and' / '..row.limit or'')end end end
  self.currencyLabel:SetText(#totals>0 and table.concat(totals,'\n')or'Currency: waiting for a round counter')
  local count=0;for _ in pairs(esp.pool)do count+=1 end
  self.healthLabel:SetText('ESP: '..count..' players | '..esp.frames..' frames | '..esp.rays..' rays\nCoins tracked: '..tostring(farm.bin and #farm.bin:GetChildren()or 0))
 end
 return self
end
return HubUI
