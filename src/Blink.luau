-- Blink: holds your position on the server while you keep moving on your own screen, then sends it all at once when you let go.
-- Only what you SEND is held (the physics send rate and the outgoing bandwidth cap), so you keep seeing other players move.
-- A marker shows where the server last saw you. Whether a method really holds depends on the executor and the game: the flag and the
-- cap are set and restored reliably, but the effect on other players is only visible from another account.
local Blink={}
local FLAG='S2PhysicsSenderRate'
local HELD_RATE='-30'
local HELD_KBPS=.01

function Blink.new(h)
 local self={active=false}
 local net=game:GetService('NetworkClient')
 local originalRate,ghost,started
 local function engage()
  local method=h.values.BlinkMethod
  if method~='Bandwidth limit'and getfflag and setfflag then
   local ok,value=pcall(getfflag,FLAG)
   if ok and value~=nil then originalRate=tostring(value);pcall(setfflag,FLAG,HELD_RATE)end
  end
  if method~='Sender rate'then pcall(net.SetOutgoingKBPSLimit,net,HELD_KBPS)end
 end
 local function disengage()
  if originalRate then pcall(setfflag,FLAG,originalRate);originalRate=nil end
  pcall(net.SetOutgoingKBPSLimit,net,0)
 end
 local function dropGhost()if ghost then pcall(function()ghost:Destroy()end);ghost=nil end end
 local function drawGhost(root)
  dropGhost()
  if not h.values.BlinkGhost then return end
  ghost=Instance.new('Part');ghost.Name='MM2HubBlink';ghost.Anchored=true;ghost.CanCollide=false;ghost.CanQuery=false;ghost.CanTouch=false
  ghost.Material=Enum.Material.Neon;ghost.Color=Color3.fromRGB(120,200,255);ghost.Transparency=.55;ghost.Size=Vector3.new(3,5,1.5)
  ghost.CFrame=root.CFrame;ghost.Parent=h.world
 end

 function self:start()
  local _,root,hum=h:avatar();if not root or not hum or hum.Health<=0 then return false,'No living character'end
  engage();drawGhost(root);started=os.clock();self.active=true
  return true
 end
 function self:stop(reason)
  if not self.active then return end
  self.active=false;disengage();dropGhost()
  if reason then h:notify(reason)end
 end
 h.setters.Blink=function(value)
  if value then return self:start()end
  self:stop();return true
 end
 h.scope:connect(h.RunService.Heartbeat,function()
  if not self.active then return end
  local _,root,hum=h:avatar()
  if not root or not hum or hum.Health<=0 then h:set('Blink',false);return end
  -- the longer a position is held, the likelier the server is to correct or kick, so it lets go by itself
  if os.clock()-started>h.values.BlinkMax then h:set('Blink',false);h:notify('Blink released (time limit)')end
 end)
 h.cleanups[#h.cleanups+1]=function()self.active=false;disengage();dropGhost()end
 h.blink=self
 return self
end
return Blink
