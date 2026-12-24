-- Synthetic unit fixtures only. No Roblox session, network, archive, or UI library runs.
local builtinTypeof=typeof
local function typeof(value)return type(value)=='table'and value.__type or builtinTypeof(value)end
local Color3={}
function Color3.fromRGB(r,g,b)return {__type='Color3',R=r/255,G=g/255,B=b/255}end
local function signal()
 local s={listeners={}}
 function s:Connect(fn)
  local row={fn=fn,Connected=true};function row:Disconnect()self.Connected=false end
  self.listeners[#self.listeners+1]=row;return row
 end
 function s:Fire(...)for _,r in ipairs(self.listeners)do if r.Connected then r.fn(...)end end end
 return s
end
local Instance={}
function Instance.new(kind)
 assert(kind=='BindableEvent','Unexpected fixture type '..kind)
 local object={Event=signal()};function object:Fire(...)self.Event:Fire(...)end
 function object:Destroy()self.destroyed=true end;return object
end
local me={UserId=123,Name='LocalFixture'}
local players={LocalPlayer=me,PlayerAdded=signal(),PlayerRemoving=signal()}
function players:GetPlayers()return {me}end
local storage={};function storage:FindFirstChild()return nil end
local services={Players=players,ReplicatedStorage=storage}
local game={};function game:GetService(name)return services[name]or{}end
local workspace={};function workspace:GetChildren()return{}end
-- MODULES --
local passed=0
local function test(name,fn)fn();passed+=1;print('PASS\t'..name)end
local function equal(a,b)assert(a==b,tostring(a)..' ~= '..tostring(b))end

test('Catalog keys are unique and all defaults validate',function()
 local seen={};for _,r in ipairs(Catalog.rows)do assert(not seen[r.key],r.key);seen[r.key]=true;assert(Catalog.valid(r.key,Catalog.values()[r.key]),r.key)end
 assert(#Catalog.rows>=130)
end)
test('Exactly the seven requested tabs are represented',function()
 local expected={['Auto Farm']=true,Combat=true,Player=true,Visuals=true,Murderer=true,Sheriff=true,Settings=true};local found={}
 for _,r in ipairs(Catalog.rows)do assert(expected[r.tab]);found[r.tab]=true end
 for key in pairs(expected)do assert(found[key])end
end)
test('Interface and Behavior settings are excluded',function()
 for _,r in ipairs(Catalog.rows)do if r.tab=='Settings'then assert(r.group=='General'or r.group=='Performance'or r.group=='Optimizer'or r.group=='Anticheat'or r.group=='Server hopping')end end
end)
test('Gameplay automation defaults off',function()
 for _,key in ipairs({'Farm','Fly','KillAura','KillAll','AutoShoot','AutoThrow','SilentAim','KnifeAim','AutoBox','Prestige','WinInnocent','WinSheriff','WinMurder','FarmEXP','ZombieShoot','ZombieKill'})do equal(Catalog.defaults[key],false)end
end)
test('Toggle values reject numbers and strings',function()assert(not Catalog.valid('Farm',1));assert(not Catalog.valid('Farm','true'))end)
test('Numeric values reject NaN and infinity',function()assert(not Catalog.valid('FarmSpeed',0/0));assert(not Catalog.valid('FarmSpeed',math.huge))end)
test('Sliders accept endpoints and reject out of range',function()
 for _,r in ipairs(Catalog.rows)do if r.kind=='slider'then assert(Catalog.valid(r.key,r.min));assert(Catalog.valid(r.key,r.max));assert(not Catalog.valid(r.key,r.min-.001));assert(not Catalog.valid(r.key,r.max+.001))end end
end)
test('Dropdowns reject unknown options',function()assert(not Catalog.valid('FarmMethod','Walking'));assert(Catalog.valid('FarmMethod','Teleport'))end)
test('Unknown keys are rejected',function()assert(not Catalog.valid('Missing',true))end)
test('Color settings require Color3 values',function()assert(not Catalog.valid('FOVColor',{255,0,0}));assert(Catalog.valid('FOVColor',Color3.fromRGB(255,0,0)))end)
test('Defaults are independent snapshots',function()local a=Catalog.values();a.Farm=true;equal(Catalog.values().Farm,false)end)

test('Scope patches restore the original value',function()local s=Scope.new();local o={x=7};s:patch(o,'x',12);s:patch(o,'x',20);s:restore(o,'x');equal(o.x,7);s:destroy()end)
test('Scope preserves changes owned by another writer',function()local s=Scope.new();local o={x=7};s:patch(o,'x',12);o.x=99;s:destroy();equal(o.x,99)end)
test('Scope connections stop after destruction',function()local s=Scope.new();local n=0;local event=signal();s:connect(event,function()n+=1 end);event:Fire();s:destroy();event:Fire();equal(n,1)end)
test('Scope destroys owned objects in reverse order once',function()
 local s=Scope.new();local order={};for i=1,3 do s:own({Destroy=function()order[#order+1]=i end})end;s:destroy();s:destroy();equal(table.concat(order,','),'3,2,1')
end)
test('Scope restoreAll handles multiple objects and properties',function()
 local s=Scope.new();local a={x=1,y=2};local b={x=4};s:patch(a,'x',20);s:patch(a,'y',30);s:patch(b,'x',40);s:restoreAll();equal(a.x,1);equal(a.y,2);equal(b.x,4);equal(next(s.patches),nil)
end)

local function context()return Context.new(Scope,Catalog)end
test('Context validates before mutation',function()local h=context();local ok=h:set('Farm','yes');equal(ok,false);equal(h.values.Farm,false);h:destroy()end)
test('Farm excludes fly',function()local h=context();h:set('Fly',true);h:set('Farm',true);equal(h.values.Fly,false);equal(h.values.Farm,true);h:destroy()end)
test('Fly excludes farm',function()local h=context();h:set('Farm',true);h:set('Fly',true);equal(h.values.Farm,false);equal(h.values.Fly,true);h:destroy()end)
test('Rejected capability leaves the value unchanged',function()local h=context();h.setters.FPSUnlock=function()return false,'unsupported'end;local ok=h:set('FPSUnlock',true);equal(ok,false);equal(h.values.FPSUnlock,false);h:destroy()end)
test('Throwing capability returns a controlled error',function()local h=context();h.setters.FPSUnlock=function()error('fixture error')end;local ok,message=h:set('FPSUnlock',true);equal(ok,false);assert(string.find(message,'fixture error'));h:destroy()end)
test('Invalid configuration is rejected before any value changes',function()local h=context();local ok=h:apply({version=1,values={Farm=true,WalkSpeed=10000}});equal(ok,false);equal(h.values.Farm,false);h:destroy()end)
test('Malformed configuration shapes are rejected',function()local h=context();for _,v in ipairs({{},'x',{version=2,values={}},{version=1,values=5}})do local ok=h:apply(v);equal(ok,false)end;h:destroy()end)
test('Configurations reject conflicting motion modes',function()local h=context();local ok=h:apply({version=1,values={Farm=true,Fly=true}});equal(ok,false);equal(h.values.Farm,false);equal(h.values.Fly,false);h:destroy()end)
test('Capability rejection rolls back earlier configuration changes',function()
 local h=context();h.setters.WalkSpeed=function(value)return value~=80,'blocked'end
 local ok=h:apply({version=1,values={Farm=true,WalkSpeed=80}});equal(ok,false);equal(h.values.Farm,false);equal(h.values.WalkSpeed,16);h:destroy()
end)
test('Successful config applies values and emits changes',function()local h=context();local n=0;h.scope:connect(h.changed.Event,function()n+=1 end);local ok=h:apply({version=1,values={FarmSpeed=18,NoTextures=true}});equal(ok,true);equal(h.values.FarmSpeed,18);equal(h.values.NoTextures,true);equal(n,2);h:destroy()end)
test('Pack serializes colors as three RGB channels',function()local h=context();local packed=h:pack();equal(packed.version,1);equal(#packed.values.FOVColor,3);equal(packed.values.FOVColor[1],120);h:destroy()end)
test('Config color roundtrip preserves RGB values',function()local h=context();local ok=h:apply(h:pack());equal(ok,true);equal(math.floor(h.values.FOVColor.G*255+.5),220);h:destroy()end)
test('Invalid color channels fail without partial mutation',function()local h=context();local ok=h:apply({version=1,values={Farm=true,FOVColor={-1,0,0}}});equal(ok,false);equal(h.values.Farm,false);h:destroy()end)
test('Profiles reject path traversal and empty names',function()local h=context();for _,name in ipairs({'../target','',string.rep('a',33),'a/b','C:\\file'})do local ok=h:saveProfile(name);equal(ok,false);equal(h.profiles[name],nil)end;h:destroy()end)
test('Profiles retain a session copy when file APIs are missing',function()local h=context();local ok=h:saveProfile('Test profile_1');equal(ok,false);assert(h.profiles['Test profile_1']);h:destroy()end)
test('Player removal filters stale roster immediately',function()local h=context();local p={Name='Fixture'};h.roster={me,p};h.selected=p.Name;players.PlayerRemoving:Fire(p);equal(#h.roster,1);equal(h.selected,nil);h:destroy()end)
test('Box currencies rank event currencies first',function()equal(table.concat(Boxes.rank({Coins=1000,Gems=100,Key=1,SnowTokens2026=600,SnowKey2026=1}),','),'SnowKey2026,SnowTokens2026,Coins,Gems,Key');equal(#Boxes.rank({}),0)end)
test('Context teardown is idempotent and reverse ordered',function()local h=context();local calls={};h.cleanups={function()calls[#calls+1]=1 end,function()calls[#calls+1]=2 end};h:destroy();h:destroy();equal(table.concat(calls,','),'2,1');equal(h.dead,true)end)

print('TOTAL\t'..passed)
for _,r in ipairs(Catalog.rows)do
 local default=type(r.default)=='table'and string.format('#%02X%02X%02X',table.unpack(r.default))or tostring(r.default)
 print('CONTROL\t'..r.tab..'\t'..r.group..'\t'..r.key..'\t'..r.label..'\t'..r.kind..'\t'..default..'\t'..(r.help or''))
end
