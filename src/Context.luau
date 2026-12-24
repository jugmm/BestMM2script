local Context={}
function Context.new(Scope,Catalog)
 local h={scope=Scope.new(),catalog=Catalog,values=Catalog.values(),dead=false,roles={},roster={},errors={},status='Ready',farmStatus='Off'}
 for _,name in ipairs({'Players','RunService','UserInputService','ReplicatedStorage','TweenService','Lighting','TeleportService','HttpService','Debris','SoundService'})do h[name]=game:GetService(name)end
 h.me=h.Players.LocalPlayer;h.world=workspace
 h.changed=h.scope:own(Instance.new('BindableEvent'))
 h.cleanups={};h.setters={};h.profilePath='MM2Hub_v6_'..h.me.UserId..'.json';h.profiles={}
 function h:notify(message)
  self.status=tostring(message)
  if self.notification then self.notification(self.status)end
 end
 function h:fail(key,message)
  if self.errors[key]==message then return end;self.errors[key]=tostring(message);self:notify(key..': '..tostring(message))
 end
 function h:avatar(player)
  local c=(player or self.me).Character;local root=c and c:FindFirstChild('HumanoidRootPart');local hum=c and c:FindFirstChildOfClass('Humanoid')
  if not root or not hum or hum.Health<=0 then return nil,nil,nil end;return c,root,hum
 end
 local roleMemo=setmetatable({},{__mode='k'})
 function h:role(player)
  local now=os.clock();local memo=roleMemo[player]
  if memo and now-memo[1]<.1 then return memo[2],memo[3]end
  local role,alive=self:computeRole(player);roleMemo[player]={now,role,alive};return role,alive
 end
 function h:computeRole(player)
  local row=self.roles[player.Name]
  if row and(row.Dead==true or row.Killed==true)then return nil,false end
  local c,r,hum=self:avatar(player);if not c then return nil,false end
  local name=row and row.Role or player:GetAttribute('Role')
  if player:GetAttribute('Alive')==false then return nil,false end
  if name=='Innocent'then local backpack=player:FindFirstChildOfClass('Backpack');if c:FindFirstChild('Gun')or backpack and backpack:FindFirstChild('Gun')then name='Hero'end end
  return name or 'No Role',true
 end
 function h:tool(name,equip)
  local c,_,hum=self:avatar();if not c then return nil end
  local t=c:FindFirstChild(name);if not t then local bp=self.me:FindFirstChildOfClass('Backpack');t=bp and bp:FindFirstChild(name);if t and equip then hum:EquipTool(t)end end
  return t
 end
 -- The round map changes a few times an hour, so the child scan is done at most four times a second.
 function h:map()
  local now=os.clock();local memo=self.mapMemo
  if memo and now-memo[1]<.25 and(memo[2]==nil or memo[2].Parent)then return memo[2],memo[3],memo[4]end
  local found,geometry,bin=self:scanMap();self.mapMemo={now,found,geometry,bin};return found,geometry,bin
 end
 function h:scanMap()
  local found,geometry,bin
  for _,m in ipairs(self.world:GetChildren())do
   if m.Name~='Lobby'and(m:IsA('Model')or m:IsA('Folder'))and(m:FindFirstChild('Spawns')or m:FindFirstChild('CoinContainer'))then
    if found then return nil end;found=m;geometry=m:FindFirstChild('Base')or m:FindFirstChild('Map')or m;bin=m:FindFirstChild('CoinContainer')
   end
  end
  return found,geometry,bin
 end
 -- The dropped gun is not always a direct child of workspace, so every GunDrop is tracked as it appears.
 local drops,watching=setmetatable({},{__mode='k'}),false
 local function remember(o)if o.Name=='GunDrop'then drops[o]=true end end
 local function dropPart(o)return o:IsA('BasePart')and o or o:FindFirstChildWhichIsA('BasePart',true)end
 function h:gunDrop()
  if not watching then
   watching=true;self.scope:connect(self.world.DescendantAdded,remember)
   for _,o in ipairs(self.world:GetDescendants())do remember(o)end
  end
  for o in pairs(drops)do
   local part=o.Parent and o:IsDescendantOf(self.world)and dropPart(o)
   if part then return o,part end
   if not o.Parent then drops[o]=nil end
  end
  for _,o in ipairs(self.world:GetChildren())do
   if o:IsA('Tool')and(o.Name=='Gun'or o:FindFirstChild('Shoot'))then
    local part=o:FindFirstChild('Handle')or o:FindFirstChildWhichIsA('BasePart');if part then return o,part end
   end
  end
 end
 -- Optional profiler: set h.profile={} and read it back; costs one nil check per call otherwise.
 function h:prof(name,started)
  local p=self.profile;if not p then return end
  local e=p[name];if not e then e={t=0,n=0,max=0};p[name]=e end
  local d=os.clock()-started;e.t+=d;e.n+=1;if d>e.max then e.max=d end
 end
 function h:set(key,value)
  if not Catalog.valid(key,value)then return false,'Invalid setting: '..tostring(key)end
  if self.values[key]==value then return true end
  if self.setters[key]then
   local ran,ok,message=pcall(self.setters[key],value)
   if not ran then return false,tostring(ok)end
   if ok==false then return false,message end
  end
  if key=='Farm'and value then self:set('Fly',false)elseif key=='Fly'and value then self:set('Farm',false)end
  self.values[key]=value;self.changed:Fire(key,value)
  return true
 end
 function h:pack()
  local out={};for k,v in pairs(self.values)do if k~='FloorPlan'then out[k]=typeof(v)=='Color3'and{math.floor(v.R*255+.5),math.floor(v.G*255+.5),math.floor(v.B*255+.5)}or v end end
  if self.colorAnim then for key,a in pairs(self.colorAnim.anim)do local c=a.base;if c then out[key]={math.floor(c.R*255+.5),math.floor(c.G*255+.5),math.floor(c.B*255+.5)}end end end
  return {version=1,values=out}
 end
 function h:apply(document)
  if type(document)~='table'or document.version~=1 or type(document.values)~='table'then return false,'Invalid v1 configuration'end
  local nextValues={}
  for _,r in ipairs(Catalog.rows)do
   local v=document.values[r.key]
   if v~=nil and r.key~='FloorPlan'then
    if r.kind=='color'and type(v)=='table'and #v==3 then
     for _,n in ipairs(v)do if type(n)~='number'or n~=n or n<0 or n>255 then return false,'Invalid color: '..r.key end end
     v=Color3.fromRGB(v[1],v[2],v[3])
    end
    if not Catalog.valid(r.key,v)then return false,'Invalid value: '..r.key end;nextValues[r.key]=v
   end
  end
  local effectiveFarm=nextValues.Farm;if effectiveFarm==nil then effectiveFarm=self.values.Farm end
  local effectiveFly=nextValues.Fly;if effectiveFly==nil then effectiveFly=self.values.Fly end
  if effectiveFarm and effectiveFly then return false,'Coin farm and Fly are mutually exclusive'end
  local before=table.clone(self.values)
  self.applying=true -- lets controls that only edit something else (the Style tab) know this is a config load, not an edit
  for _,r in ipairs(Catalog.rows)do if nextValues[r.key]~=nil then
   local ok,message=self:set(r.key,nextValues[r.key])
   if not ok then
    self.applying=false
    for _,previous in ipairs(Catalog.rows)do
     local key=previous.key
     if self.values[key]~=before[key]then
      if self.setters[key]then pcall(self.setters[key],before[key])end
      self.values[key]=before[key];self.changed:Fire(key,before[key])
     end
    end
    return false,'Configuration rolled back: '..tostring(message)
   end
  end end
  self.applying=false
  if self.onApplied then pcall(self.onApplied)end
  return true,'Configuration applied'
 end
 function h:saveProfile(name)
  if type(name)~='string'or not name:match('^[%w _%-]+$')or #name>32 then return false,'Use 1-32 letters, numbers, spaces, - or _'end
  self.profiles[name]=self:pack()
  if type(writefile)~='function'then return false,'Saved for this run; file storage is unavailable'end
  local ok,err=pcall(writefile,self.profilePath,self.HttpService:JSONEncode({version=1,profiles=self.profiles}));return ok,ok and 'Profile saved'or tostring(err)
 end
 if type(readfile)=='function'then
  local ok,body=pcall(readfile,h.profilePath)
  if ok and type(body)=='string'and #body<=262144 then local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if parsed and type(data)=='table'and data.version==1 and type(data.profiles)=='table'then h.profiles=data.profiles end end
 end
 local module=h.ReplicatedStorage:FindFirstChild('Modules');module=module and module:FindFirstChild('CurrentRoundClient')
 if module then local ok,round=pcall(require,module);if ok then h.round=round end end
 local function roster()h.roster=h.Players:GetPlayers()end
 roster();h.scope:connect(h.Players.PlayerAdded,roster);h.scope:connect(h.Players.PlayerRemoving,function(p)
  local nextRoster={};for _,player in ipairs(h.roster)do if player~=p then nextRoster[#nextRoster+1]=player end end;h.roster=nextRoster
  h.roles[p.Name]=nil;if h.selected==p.Name then h.selected=nil end
 end)
 function h:stepRoles()self.roles=self.round and self.round.PlayerData or{}end
 h:stepRoles()
 function h:destroy()
  if self.dead then return end;self.dead=true
  for i=#self.cleanups,1,-1 do pcall(self.cleanups[i])end
  self.scope:destroy()
 end
 return h
end
return Context
