local Scope={}
Scope.__index=Scope
function Scope.new()return setmetatable({connections={},objects={},patches={},dead=false},Scope)end
function Scope:connect(signal,callback)
 local c=signal:Connect(function(...)if not self.dead then callback(...)end end)
 self.connections[#self.connections+1]=c;return c
end
function Scope:own(object)self.objects[#self.objects+1]=object;return object end
function Scope:patch(object,key,value)
 if not object then return end
 local fields=self.patches[object];if not fields then fields={};self.patches[object]=fields end
 local entry=fields[key]
 if not entry then local ok,old=pcall(function()return object[key]end);if not ok then return end;entry={old=old};fields[key]=entry end
 local ok=pcall(function()object[key]=value end);if ok then entry.written=value end
end
function Scope:restore(object,key)
 local fields=self.patches[object];local entry=fields and fields[key];if not entry then return end
 pcall(function()if object[key]==entry.written then object[key]=entry.old end end)
 fields[key]=nil;if not next(fields)then self.patches[object]=nil end
end
function Scope:restoreAll()
 for o,fields in pairs(self.patches)do for key in pairs(fields)do self:restore(o,key)end end
end
function Scope:destroy()
 if self.dead then return end;self.dead=true
 for _,c in ipairs(self.connections)do pcall(function()c:Disconnect()end)end
 self:restoreAll()
 for i=#self.objects,1,-1 do pcall(function()self.objects[i]:Destroy()end)end
 self.connections={};self.objects={}
end
return Scope
