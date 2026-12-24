-- The builder supplies local module factories and the retained monitor backend.
local Runtime={}
function Runtime.start(modules,Library,monitor)
 local h=modules.Context.new(modules.Scope,modules.Catalog);h.Scope=modules.Scope;h.monitor=monitor
 local env=type(getgenv)=='function'and getgenv()or _G
 local previous=env.MM2_MONITOR_HUB;if previous and previous.Destroy then previous.Destroy()end
 local oldStop=monitor and monitor.Stop
 h.cleanups[#h.cleanups+1]=function()
  if env.MM2_MONITOR_HUB and env.MM2_MONITOR_HUB.Context==h then env.MM2_MONITOR_HUB=nil end
  if oldStop then oldStop()end
 end
 local ui
 local ok,result=xpcall(function()
  local movement=modules.Movement.new(h,modules.Scope)
  local combat=modules.Combat.new(h,modules.Scope)
  local farm=modules.Farm.new(h,movement,combat)
  local boxes=modules.Boxes.new(h)
  modules.Blink.new(h)
  local optimizer=modules.Optimizer.new(h,modules.Scope)
  local guard=modules.Guard.new(h)
  h.skins=modules.SkinChanger.new(h,modules.SkinDb)
  local esp=modules.ESP.new(h,modules.EspStyle,modules.Chams)
  local editor=modules.StyleEditor.new(h,esp)
  h.colorAnim=modules.ColorAnim.new(h)
  modules.Search.new(h)
  modules.SearchBar.new(h)
  local world=modules.World.new(h,modules.Visuals)
  modules.KillIcons.new(h,modules.Visuals,modules.SkinChanger)
  local extras=modules.SkinExtras.new(h,h.skins,world,h.skins.entries)
  local preview=modules.EspPreview.new(h,esp,modules.EspStyle)
  local skinPreview=modules.SkinPreview.new(h,extras,modules.SkinChanger,h.skins.entries)
  local inventory=modules.SkinInventory.new(h,extras,h.skins.entries)
  ui=modules.HubUI.new(h,Library,combat,farm,esp,boxes,{editor=editor,extras=extras,preview=preview,skinPreview=skinPreview,inventory=inventory})
  local nextRoles,nextCombat=0,0
  local function guarded(name,fn,...)
   local t=h.profile and os.clock();local success,message=pcall(fn,...);if t then h:prof(name,t)end;if not success then h:fail(name,tostring(message))end
  end
  h.scope:connect(h.RunService.Heartbeat,function(dt)
   local now=os.clock();dt=math.min(dt,.1)
   if now>=nextRoles then nextRoles=now+.2;guarded('Roles',h.stepRoles,h)end
   guarded('Movement',movement.step,movement,dt)
   guarded('Farm',farm.step,farm,dt,now)
   guarded('Optimizer',optimizer.step,optimizer,now)
   guarded('Guard',guard.step,guard,now)
   guarded('World',world.step,world,now)
   guarded('SkinExtras',extras.step,extras,now)
   guarded('Preview',preview.step,preview,now)
   guarded('SkinPreview',skinPreview.step,skinPreview,now)
   guarded('SkinInventory',inventory.step,inventory,now)
   guarded('Boxes',boxes.step,boxes,now)
   if now>=nextCombat then nextCombat=now+.1;guarded('Combat',combat.step,combat,now)end
   guarded('UI',ui.step,ui,now)
  end)
  return {Context=h,UI=ui,Guard=guard,Destroy=function()if ui then ui:unload()end;h:destroy()end,Set=function(key,value)return h:set(key,value)end,Get=function()return h:pack()end}
 end,debug.traceback)
 if not ok then pcall(function()if ui then ui:unload()end end);h:destroy();error(result,0)end
 env.MM2_MONITOR_HUB=result
 if monitor then monitor.Stop=result.Destroy end
 h:notify('Loaded. Modules start off; Anti AFK and the anticheat are on.')
 return result
end
return Runtime
