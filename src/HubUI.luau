-- Builds the menu on Quartz. Every catalog row becomes one element whose flag is the row key.
local HubUI={}
function HubUI.new(h,Library,combat,farm,esp,boxes)
 local self={controls={},groups={},tabs={},syncing=false,nextStats=0}
 local rgb=Color3.fromRGB
 -- Colors are Quartz theme keys. Christmas is the default while the event runs; Classic is Quartz's own palette.
 local THEMES={
  ['Teal Glass']={Accent=rgb(84,222,204),Background=rgb(20,68,68),PageHolder=rgb(14,54,56),PageBackground=rgb(22,76,76),ElementBackground=rgb(17,62,62),
   Outline=rgb(70,160,152),SelectedText=rgb(255,255,255),UnselectedText=rgb(176,214,208),UpperGradient=rgb(24,80,80),LowerGradient=rgb(16,58,58)},
  Christmas={Accent=rgb(230,66,78),Background=rgb(17,23,36),PageHolder=rgb(11,15,25),PageBackground=rgb(17,24,38),ElementBackground=rgb(13,18,30),
   Outline=rgb(36,52,80),SelectedText=rgb(255,255,255),UnselectedText=rgb(176,194,218),UpperGradient=rgb(17,24,38),LowerGradient=rgb(13,18,30)},
  Classic={Accent=rgb(197,199,255),Background=rgb(22,21,28),PageHolder=rgb(16,15,22),PageBackground=rgb(22,21,28),ElementBackground=rgb(18,17,24),
   Outline=rgb(32,31,38),SelectedText=rgb(255,255,255),UnselectedText=rgb(180,180,184),UpperGradient=rgb(22,21,28),LowerGradient=rgb(18,17,24)},
 }
 for key,color in pairs(THEMES['Teal Glass'])do Library.Theme[key]=color end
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
 -- Season: theme switch and a light snowfall inside the window.
 local season=self.tabs.Settings:AddLeftGroupbox('Season')
 local snowOn=true
 season:AddDropdown('ThemePreset',{Text='Theme',Values={'Teal Glass','Christmas','Classic'},Default='Teal Glass',Callback=function(name)
  for key,color in pairs(THEMES[name]or{})do Library:SetColor(key,color)end
 end})
 -- Glass: translucent panels with rounded corners. The amount is the window's transparency; inner panels scale from it.
 local glassFactor={}
 local theme=Library.Theme
 local function round(inst,radius)local c=Instance.new('UICorner');c.CornerRadius=UDim.new(0,radius);c.Parent=inst end
 local frame0=window.Window.Frame
 local glassAmount=22
 local function collect()
 glassFactor[frame0]=1;round(frame0,12)
 for _,d in ipairs(frame0:GetDescendants())do
  if d:IsA('Frame')then
   if d.BackgroundColor3==theme.PageHolder then glassFactor[d]=1.2;round(d,10)
   elseif d.BackgroundColor3==theme.PageBackground and d.Name~='Decor'then glassFactor[d]=1.4;round(d,8)
   elseif d.BackgroundColor3==theme.ElementBackground then glassFactor[d]=1.8;round(d,8)
   elseif d.BackgroundColor3==Color3.new(1,1,1)and d:FindFirstChildOfClass('UIGradient')and d:FindFirstChildOfClass('UIStroke')then glassFactor[d]=1.4;round(d,5)end
  end
 end
 end
 local function applyGlass(percent)
  glassAmount=percent
  for inst,factor in pairs(glassFactor)do if inst.Parent then inst.BackgroundTransparency=math.clamp(percent/100*factor,0,.92)end end
 end
 season:AddSlider('GlassAmount',{Text='Glass',Min=0,Max=60,Default=22,Suffix='%',Tooltip='How see-through the menu is. 0 is solid.',Callback=applyGlass})
 season:AddToggle('Snowfall',{Text='Decorations',Default=true,Tooltip='Snow, string lights and a tree on the menu.',Callback=function(on)snowOn=on end})
 local frame=window.Window.Frame
 local snow=Instance.new('Frame');snow.Name='Snow';snow.BackgroundTransparency=1;snow.Size=UDim2.fromScale(1,1);snow.ClipsDescendants=true;snow.ZIndex=30;snow.Active=false;snow.Parent=frame
 local flakes={}
 for i=1,30 do
  local size=math.random(2,3)
  local flake=Instance.new('Frame');flake.BorderSizePixel=0;flake.BackgroundColor3=Color3.new(1,1,1);flake.BackgroundTransparency=math.random(25,60)/100
  flake.Size=UDim2.fromOffset(size,size);flake.Active=false;flake.Parent=snow
  flakes[i]={frame=flake,x=math.random(),y=math.random(),speed=math.random(18,42),sway=math.random(4,12),phase=math.random()*6.28}
 end
 -- Decorations: a string of blinking lights along the top edge and a small pixel tree beside the title.
 local decor=Instance.new('Frame');decor.Name='Decor';decor.BackgroundTransparency=1;decor.Size=UDim2.fromScale(1,1);decor.ZIndex=31;decor.Active=false;decor.Parent=frame
 local wire=Instance.new('Frame');wire.BorderSizePixel=0;wire.BackgroundColor3=Color3.fromRGB(70,86,118);wire.Position=UDim2.fromOffset(0,2);wire.Size=UDim2.new(1,0,0,1);wire.Active=false;wire.Parent=decor
 local bulbColors={rgb(232,64,76),rgb(70,205,115),rgb(250,202,72),rgb(120,190,255)}
 local bulbs,bulbCount={},0
 local function rebuildLights(width)
  for _,b in ipairs(bulbs)do b:Destroy()end;bulbs={};bulbCount=math.floor(width/16)
  for i=1,bulbCount do
   local bulb=Instance.new('Frame');bulb.BorderSizePixel=0;bulb.BackgroundColor3=bulbColors[(i-1)%#bulbColors+1];bulb.Active=false
   bulb.Size=UDim2.fromOffset(4,5);bulb.Position=UDim2.fromOffset(math.floor((i-.5)*width/bulbCount)-2,3);bulb.Parent=decor;bulbs[i]=bulb
  end
 end
 local TREE={'....y....','...ggg...','..gggrg..','...ggg...','..grgggg.','.ggggbggg','...ggg...','.gbgggrgg','ggggggggg','....t....','....t....'}
 local treeColors={y=rgb(250,214,86),g=rgb(52,160,86),r=rgb(232,64,76),b=rgb(120,190,255),t=rgb(130,88,52)}
 local tree=Instance.new('Frame');tree.Name='Tree';tree.BackgroundTransparency=1;tree.Size=UDim2.fromOffset(18,22);tree.AnchorPoint=Vector2.new(1,0);tree.Position=UDim2.new(1,-10,0,6);tree.Active=false;tree.Parent=decor
 for y,row in ipairs(TREE)do for x=1,#row do
  local color=treeColors[row:sub(x,x)]
  if color then local px=Instance.new('Frame');px.BorderSizePixel=0;px.BackgroundColor3=color;px.Active=false;px.Size=UDim2.fromOffset(2,2);px.Position=UDim2.fromOffset((x-1)*2,(y-1)*2);px.Parent=tree end
 end end
 h.scope:connect(h.RunService.Heartbeat,function(dt)
  decor.Visible=snowOn and frame.Visible
  snow.Visible=snowOn and frame.Visible
  if not snow.Visible then return end
  local area=snow.AbsoluteSize;if area.Y<=0 then return end
  local t=os.clock()
  if math.floor(area.X/16)~=bulbCount then rebuildLights(area.X)end
  for i,b in ipairs(bulbs)do b.BackgroundTransparency=.5+.5*math.sin(t*2.2+i*1.3)*.9 end
  for _,f in ipairs(flakes)do
   f.y+=f.speed*dt/area.Y
   if f.y>1.02 then f.y=-.02;f.x=math.random()end
   f.frame.Position=UDim2.fromOffset(math.floor(f.x*area.X+math.sin(t+f.phase)*f.sway),math.floor(f.y*area.Y))
  end
 end)
 window:AddSettingsTab('Menu')
 -- Quartz's opening fade restores the original opacities when it ends, so glass is applied after it.
 task.delay(.7,function()if not h.dead then collect();applyGlass(glassAmount)end end)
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
