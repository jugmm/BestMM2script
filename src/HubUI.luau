local HubUI={}
function HubUI.new(h,Library,combat,farm,esp,boxes)
 local self={controls={},groups={},tabs={},syncing=false,nextStats=0,rosterKey=''}
 Library.ForceCheckbox=false
 Library.Scheme.BackgroundColor=Color3.fromRGB(14,17,23)
 Library.Scheme.MainColor=Color3.fromRGB(23,28,37)
 Library.Scheme.OutlineColor=Color3.fromRGB(47,56,70)
 Library.Scheme.AccentColor=Color3.fromRGB(229,73,103)
 Library.Scheme.FontColor=Color3.fromRGB(232,236,242)
 Library.Scheme.Font=Font.fromEnum(Enum.Font.Gotham)
 Library.TweenInfo=TweenInfo.new(.18,Enum.EasingStyle.Quint,Enum.EasingDirection.Out)
 Library.TabTransitionInfo=TweenInfo.new(.22,Enum.EasingStyle.Quart,Enum.EasingDirection.Out)
 for _,key in ipairs({'TabSwitch','Groupbox','Dropdown','ColorPicker','ToggleWindow'})do Library.Animations[key]=true end
 local window=Library:CreateWindow({Title='MM2 Monitor',Footer='v6 | Home: menu | F8: map | End: stop coin farm',Size=UDim2.fromOffset(920,660),Center=true,AutoShow=true,Resizable=true,ShowCustomCursor=false,NotifySide='Right',ToggleKeybind=Enum.KeyCode.Home})
 self.window=window
 local definitions={{'Auto Farm','coins'},{'Combat','crosshair'},{'Player','user'},{'Visuals','eye'},{'Murderer','swords'},{'Sheriff','shield'},{'Settings','settings'}}
 local groupCount={}
 for _,def in ipairs(definitions)do self.tabs[def[1]]=window:AddTab(def[1],def[2]);groupCount[def[1]]=0 end
 local icons={['Coin farm']='coins',['Full bag and pickups']='briefcase',['Role farm']='trophy',Movement='move',['Movement values']='sliders-horizontal',['World physics']='globe',['Aim assistance']='crosshair',Tracers='move-up-right',Shooting='target',Aim='focus',Melee='swords',Throwing='crosshair',['Player ESP']='users',Boxes='box',['Skeleton and health']='activity',Text='type',['Chams and lines']='scan',Objects='gem',['Role colors']='palette',Optimizer='zap',Performance='gauge',General='settings-2'}
 local descriptions={['Coin farm']='Three movement methods; speeds follow the source ranges.', ['Player ESP']='Pooled R6/R15 overlays with one render scheduler.',Optimizer='Changes are restored when disabled or unloaded.',Performance='Runtime support is checked before enabling controls.',General='Local client options and cosmetic guide.'}
 for _,row in ipairs(h.catalog.rows)do
  local groupKey=row.tab..'/'..row.group;local group=self.groups[groupKey]
  if not group then
   groupCount[row.tab]+=1;group=self.tabs[row.tab]:AddGroupbox({Side=groupCount[row.tab]%2==1 and'Left'or'Right',Name=row.group,Description=descriptions[row.group],IconName=icons[row.group]or'sliders-horizontal'});self.groups[groupKey]=group
  end
  local info={Text=row.label,Default=h.values[row.key],Tooltip=row.help}
  local control
  if row.kind=='toggle'then control=group:AddToggle(row.key,info)
  elseif row.kind=='slider'then info.Min=row.min;info.Max=row.max;info.Rounding=row.round;control=group:AddSlider(row.key,info)
  elseif row.kind=='dropdown'then info.Values=row.values;info.Searchable=#row.values>6;control=group:AddDropdown(row.key,info)
  elseif row.kind=='color'then group:AddLabel(row.label):AddColorPicker(row.key,{Default=h.values[row.key],Title=row.label});control=Library.Options[row.key]end
  self.controls[row.key]=control
  local function update(value)
   if self.syncing or h.dead then return end
   local ok,message=h:set(row.key,value)
   if not ok then
    self.syncing=true
    if row.kind=='color'then control:SetValueRGB(h.values[row.key])else control:SetValue(h.values[row.key])end
    self.syncing=false;h:notify(message)
   end
  end
  control:OnChanged(update)
 end
 local boxGroup=self.groups['Auto Farm/Boxes']
 self.boxLabel=boxGroup:AddLabel('Boxes: Off',true)
 boxGroup:AddButton({Text='Open once',Func=function()boxes:request();h:notify(boxes.status)end})
 h.scope:connect(h.changed.Event,function(key,value)
  local c=self.controls[key];if not c then return end
  self.syncing=true;if typeof(value)=='Color3' then c:SetValueRGB(value)else c:SetValue(value)end;self.syncing=false
 end)
 local session=self.tabs['Auto Farm']:AddGroupbox({Side='Right',Name='Session monitor',IconName='activity'})
 self.farmLabel=session:AddLabel('Farm: Off',true)
 self.roundLabel=session:AddLabel('Round: resolving...',true)
 self.currencyLabel=session:AddLabel('Currency: waiting for a verified counter',true)
 self.monitorLabel=session:AddLabel('Server monitor: connecting...',true)
 session:AddButton({Text='Open floor plan (F8)',Func=function()local m=h.monitor;if m and m.OpenMap then m.OpenMap()end end})
 session:AddButton({Text='Stop farming',Func=function()h:set('Farm',false);h:set('WinInnocent',false);h:set('WinSheriff',false);h:set('WinMurder',false);h:set('FarmEXP',false);h:notify('Farming stopped')end})
 local list=self.tabs.Player:AddGroupbox({Side='Right',Name='Player list',IconName='users',Description='Search by username. Actions use the selected player.'})
 local selected=list:AddDropdown('SelectedPlayer',{Text='Selected player',Values={},Searchable=true,AllowNull=true})
 selected:OnChanged(function(value)h.selected=value end);self.selected=selected
 self.playerLabel=list:AddLabel('Select a player to inspect.',true)
 local spectateScope=nil
 local function endSpectate()
  if spectateScope then spectateScope:destroy();spectateScope=nil end
 end
 list:AddButton({Text='Spectate selected',Func=function()
  endSpectate();local p=h.selected and h.Players:FindFirstChild(h.selected);local hum
  if p then local _,_,found=h:avatar(p);hum=found end
  local camera=h.world.CurrentCamera;if not hum or not camera then h:notify('Select a living player first');return end
  spectateScope=h.Scope.new();spectateScope:patch(camera,'CameraSubject',hum);h:notify('Spectating '..p.Name)
 end})
 list:AddButton({Text='Stop spectating',Func=endSpectate})
 list:AddButton({Text='Teleport to selected',Func=function()
  local p=h.selected and h.Players:FindFirstChild(h.selected);local _,own=h:avatar();local target
  if p then local _,r=h:avatar(p);target=r end
  if own and target then own.CFrame=target.CFrame*CFrame.new(0,0,3)else h:notify('Both players need a living character')end
 end})
 list:AddButton({Text='Copy username',Func=function()if h.selected and type(setclipboard)=='function'then setclipboard(h.selected);h:notify('Username copied')end end})
 local murder=self.groups['Murderer/Melee']
 murder:AddButton({Text='Attack selected player',Func=function()if h.selected then combat:killPass(true,h.selected)else h:notify('Select a player in Player first')end end})
 self.groups['Murderer/Throwing']:AddButton({Text='Throw at current target',Func=function()if not combat:throw()then h:notify('No valid knife target or knife is not ready')end end})
 self.groups['Sheriff/Shooting']:AddButton({Text='Shoot murderer (Q)',Func=function()if not combat:shoot()then h:notify('No valid murderer target or gun is not ready')end end})
 local configs=self.tabs.Settings:AddGroupbox({Side='Left',Name='Configs',IconName='folder',Description='Explicit loading; gameplay toggles stay off on startup.'})
 local profileName='Default'
 configs:AddInput('ProfileName',{Text='Profile name',Default=profileName,ClearTextOnFocus=false,MaxLength=32,Callback=function(value)profileName=value end})
 local profiles=configs:AddDropdown('Profiles',{Text='Saved profiles',Values={},AllowNull=true,Searchable=true})
 local function refreshProfiles()local names={};for name in pairs(h.profiles)do if type(name)=='string'then names[#names+1]=name end end;table.sort(names);profiles:SetValues(names)end
 refreshProfiles()
 configs:AddButton({Text='Save profile',Func=function()local _,message=h:saveProfile(profileName);refreshProfiles();h:notify(message)end})
 configs:AddButton({Text='Load selected profile',Func=function()
  local data=h.profiles[profiles.Value];if not data then h:notify('Select a saved profile');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 configs:AddButton({Text='Reset controls',DoubleClick=true,Func=function()
  local defaults={version=1,values=h.catalog.values()};local _,message=h:apply(defaults);h:notify(message)
 end})
 configs:AddButton({Text='Copy config JSON',Func=function()
  if type(setclipboard)~='function'then h:notify('Clipboard API is unavailable');return end
  setclipboard(h.HttpService:JSONEncode(h:pack()));h:notify('Configuration copied')
 end})
 configs:AddInput('ImportJSON',{Text='Import config JSON',Default='',Placeholder='Paste JSON, then press Enter',Finished=true,ClearTextOnFocus=false,Callback=function(body)
  if body==''then return end;if #body>262144 then h:notify('Configuration exceeds 256 KB');return end
  local ok,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not ok then h:notify('Invalid JSON');return end
  local _,message=h:apply(data);h:notify(message)
 end})
 local about=self.tabs.Settings:AddGroupbox({Side='Right',Name='About',IconName='info'})
 about:AddLabel('MM2 Monitor v6\nObsidian UI (MIT), with original feature adapters.\nVisual references: Coral, Sirocco, and the supplied Lua library.',true)
 self.healthLabel=about:AddLabel('Renderer diagnostics will appear here.',true)
 about:AddLabel('Home toggles the hub. F8 opens the retained floor plan. End stops coin farming. Q fires at the murderer when a gun is ready.',true)
 self.groups['Settings/General']:AddButton({Text='Unload hub',DoubleClick=true,Func=function()Library:Unload()end})
 Library:OnUnload(function()h:destroy()end)
 h.cleanups[#h.cleanups+1]=endSpectate
 h.notification=function(message)if not h.dead then Library:Notify({Title='MM2 Monitor',Description=message,Time=5})end end
 function self:step(now)
  if now<self.nextStats then return end;self.nextStats=now+.5
  self.farmLabel:SetText('Farm: '..h.farmStatus)
  local boxValues=h.catalog.byKey.BoxID.values;local boxKey=table.concat(boxValues,'\0')
  if boxKey~=self.boxKey then self.boxKey=boxKey;self.controls.BoxID:SetValues(boxValues)end
  self.boxLabel:SetText('Boxes: '..boxes.status..' | opened: '..boxes.opened..'\nLast drop: '..boxes.lastDrop)
  local map=h:map();local role,alive=h:role(h.me);self.roundLabel:SetText('Map: '..(map and map.Name or'Lobby / transitioning')..' | '..tostring(role or'Dead')..(alive and''or' | inactive'))
  local monitor=h.monitor;self.monitorLabel:SetText('Server monitor: '..tostring(monitor and monitor.Status or'Unavailable'))
  local snapshot=monitor and monitor.GetCoinSnapshot and monitor.GetCoinSnapshot();local totals={}
  if snapshot then for kind,row in pairs(snapshot.rows or{})do if row.active then totals[#totals+1]=kind..': '..tostring(row.value)..(row.limit and' / '..row.limit or'')..' ['..tostring(row.source)..']'end end end
  self.currencyLabel:SetText(#totals>0 and table.concat(totals,'\n')or'Currency: waiting for an active round counter')
  local names={};for _,p in ipairs(h.roster)do if p~=h.me then names[#names+1]=p.Name end end;table.sort(names)
  local key=table.concat(names,'\0');if key~=self.rosterKey then self.rosterKey=key;selected:SetValues(names)end
  local p=h.selected and h.Players:FindFirstChild(h.selected)
  if p then local r,a=h:role(p);self.playerLabel:SetText(p.DisplayName..' (@'..p.Name..')\n'..tostring(r or'Dead')..' | '..(a and'Alive'or'Inactive'))else self.playerLabel:SetText('Select a player to inspect.')end
  local count=0;for _ in pairs(esp.pool)do count+=1 end
  self.healthLabel:SetText('ESP pools: '..count..' | frames: '..esp.frames..'\nVisibility rays: '..esp.rays..' total\nCoin targets indexed: '..tostring(farm.bin and #farm.bin:GetChildren()or 0))
 end
 return self
end
return HubUI
