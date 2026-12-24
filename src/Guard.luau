-- Anticheat checks the retained movement monitor does not make.
-- Gun grab from range: a dropped gun is picked up by touching it, so whoever takes it has to be next to it. Someone who ends up holding
-- it after being far away fired the touch remotely (an auto-grab script). Only a client can see this, so it runs here.
local Guard={}
local REACH=18 -- studs a real pickup can start from, with room for network lag and a sprint
local WINDOW=.8 -- seconds of position history that count
local WAIT=2 -- seconds after the drop vanishes to see who is holding a gun
function Guard.new(h)
 local self={samples={},holders={},flagged={},nextAt=0}
 -- The retained monitor owns the hop reasons. Each menu switch drives one of its preferences, and the menu value is pushed once at load,
 -- so a machine that saved other preferences earlier still starts the way the menu says.
 local HOPS={GuardLeave='HopMovement',HopAlone='HopPopulation',HopRank='HopRank',HopMix='HopMix'}
 local monitor=h.monitor
 for key,preference in pairs(HOPS)do
  h.setters[key]=function(on)if monitor and monitor.SetPreference then monitor.SetPreference(preference,on)end;return true end
  if monitor and monitor.SetPreference then pcall(monitor.SetPreference,preference,h.values[key])end
 end

 local function holdsGun(player)local character=player.Character;return character~=nil and character:FindFirstChild('Gun')~=nil end
 local function alert(player,distance)
  local title='Gun taken from range'
  local body=player.Name..' picked up the dropped gun from '..math.floor(distance)..' studs away'
  local monitor=h.monitor
  if monitor and monitor.HubNotify and monitor.HubNotify('confirmed',title,body)then else h:notify(title..': '..body)end
  if h.values.GuardLeave then
   h:notify('Leaving the server')
   task.delay(1.5,function()if not h.dead and h.values.GuardLeave then pcall(h.TeleportService.Teleport,h.TeleportService,game.PlaceId,h.me)end end)
  end
 end

 function self:step(now)
  if now<self.nextAt then return end;self.nextAt=now+.1
  local active=h.values.GuardGunGrab
  if not active then self.pending=nil;self.drop=nil;return end
  local holders={}
  for _,player in ipairs(h.roster)do if player~=h.me then
   local _,root=h:avatar(player)
   if root then
    local list=self.samples[player];if not list then list={};self.samples[player]=list end
    list[#list+1]={t=now,position=root.Position}
    while #list>0 and now-list[1].t>WINDOW+.4 do table.remove(list,1)end
   else self.samples[player]=nil end
   holders[player]=holdsGun(player)
  end end
  local _,part=h:gunDrop()
  if part then self.drop=part.Position;self.pending=nil
  elseif self.drop and not self.pending then self.pending={position=self.drop,at=now,before=self.holders};self.drop=nil end
  local pending=self.pending
  if pending then
   if now-pending.at>WAIT then self.pending=nil
   else
    for player,holding in pairs(holders)do
     if holding and not pending.before[player]and not self.flagged[player]then
      -- closest this player was to the drop while the pickup could have been decided
      local nearest=math.huge
      for _,sample in ipairs(self.samples[player]or{})do
       if sample.t>=pending.at-WINDOW then nearest=math.min(nearest,(sample.position-pending.position).Magnitude)end
      end
      if nearest<math.huge then
       if nearest>REACH then self.flagged[player]=true;alert(player,nearest)end
       self.pending=nil;break
      end
     end
    end
   end
  end
  self.holders=holders
 end
 h.scope:connect(h.Players.PlayerRemoving,function(player)self.samples[player]=nil;self.flagged[player]=nil end)
 return self
end
return Guard
