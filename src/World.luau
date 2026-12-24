-- Menu bridge for the visual suite (src/Visuals.luau) and the round signal other features use.
-- Each control writes one field of the suite's CONFIG, then asks the suite to apply it. The suite starts when the first control is switched on
-- and takes back everything it changed when the hub unloads.
local World={}

local pct=function(v)return v/100 end
local same=function(v)return v end
-- control key -> {section, field, conversion}
local MAP={
 WorldOn={'world','on'},WorldLook={'world','look'},WorldStrength={'world','strength',pct},WorldTimeOn={'world','timeOn'},WorldTime={'world','time'},
 WorldFogOn={'world','fogOn'},WorldFogStart={'world','fogStart'},WorldFogEnd={'world','fogEnd'},WorldShadows={'world','shadows'},WorldShadowSoft={'world','shadowSoftness',pct},
 SkyOn={'sky','on'},SkyName={'sky','name'},SkyCelestial={'sky','celestial'},SkyStars={'sky','stars'},
 WeatherOn={'weather','on'},WeatherKind={'weather','kind'},WeatherAmount={'weather','amount'},WeatherWind={'weather','wind'},WeatherSpeed={'weather','speed'},WeatherTint={'weather','tint'},
 TexOn={'textures','on'},TexMaterial={'textures','material'},TexRecolor={'textures','recolor'},TexTint={'textures','tint'},TexBlend={'textures','blend',pct},TexMcTile={'textures','mcTile'},
 CrossOn={'crosshair','on'},CrossShape={'crosshair','shape'},CrossSize={'crosshair','size'},CrossGap={'crosshair','gap'},CrossThickness={'crosshair','thickness'},
 CrossColor={'crosshair','colour'},CrossOutline={'crosshair','outline'},CrossReplace={'crosshair','replaceCursor'},CrossDot={'crosshair','dot'},CrossDynamic={'crosshair','dynamic'},
 HitSoundOn={'sounds','hitOn'},HitSoundName={'sounds','hitName'},KillSoundName={'sounds','killName'},HitSoundVol={'sounds','hitVolume',pct},KillSoundOn={'sounds','killOn'},KillSoundVol={'sounds','killVolume',pct},
 KillfeedOn={'killfeed','on'},KillfeedIcons={'killfeed','showIcons'},KfMax={'killfeed','max'},KfLife={'killfeed','life'},KfSize={'killfeed','size'},KfBg={'killfeed','bg',pct},KfFade={'killfeed','fadeOut'},KfCorner={'killfeed','corner'},KfX={'killfeed','offsetX'},KfY={'killfeed','offsetY'},KfMine={'killfeed','mineOnly'},KfHighlight={'killfeed','highlight'},KfMineColor={'killfeed','mineColour'},KfUnknown={'killfeed','unknown'},KfSil={'killfeed','silhouettes'},KfCond={'killfeed','conditions'},KfMurderer={'killfeed','murdererColour'},KfSheriff={'killfeed','sheriffColour'},KfInnocent={'killfeed','innocentColour'},KillstreakOn={'killstreak','on'},DamageOn={'damage','on'},CamFxOn={'camera','on'},CamFovOn={'fov','on'},CamFov={'fov','value'},
 RoundsOn={'rounds','on'},RoundStartAnim={'rounds','startAnim'},RoundEndAnim={'rounds','endAnim'},VictoryOn={'victory','on'},VictoryStyle={'victory','style'},
 VmOn={'viewmodel','on'},VmX={'viewmodel','x'},VmY={'viewmodel','y'},VmZ={'viewmodel','z'},VmFov={'viewmodel','fov'},
 CinOn={'cinematic','on'},CinBars={'cinematic','bars'},CinGrain={'cinematic','grain'},
}
local APPLIED={world=true,sky=true,weather=true,textures=true,crosshair=true}

function World.new(h,Visuals)
 local self={listeners={}}
 local started=false
 -- A look follows its own sky only when asked to; otherwise it would override the Custom Sky controls every time anything is applied.
 Visuals.CONFIG.world.applyLookSky=h.values.WorldLookSky==true
 local function start()
  if started then return end;started=true
  Visuals.setRoleProvider(function(player)local role=h:role(player);return role end)
  Visuals.init()
 end
 h.previewSound=function(which)start()Visuals.previewSound(which)end
 h.killfeedPreview=function()start()Visuals.killfeedPreview()end
 h.killfeedClear=function()start()Visuals.killfeedClear()end
 for key,m in pairs(MAP)do
  h.setters[key]=function(value)
   local section=Visuals.CONFIG[m[1]]
   if not section then return false,'The visual suite has no section '..m[1]end
   start()
   section[m[2]]=(m[3]or same)(value)
   if m[1]=='cinematic'and m[2]=='on'then Visuals.cinematic(value)
   elseif m[1]=='sounds'and(m[2]=='hitName'or m[2]=='killName')then Visuals.prefetchSounds()
   elseif APPLIED[m[1]]then Visuals.applyAll()end
   return true
  end
 end
 h.setters.WorldLookSky=function(value)
  Visuals.CONFIG.world.applyLookSky=value==true
  if started then Visuals.applyAll()end
  return true
 end
 h.setters.PhotoOn=function(value)start();Visuals.photoMode(value);return true end
 h.setters.PhotoFilter=function(value)start();Visuals.CONFIG.photo.filter=value;Visuals.filter(value);return true end

 -- Round signal. A round is on while the map exists and you hold a real role; listeners get ('start', role) and ('end').
 local active=false;local nextAt=0;local wasAlive=false
 function self:onRound(fn)self.listeners[#self.listeners+1]=fn end
 function self:step(now)
  if now<nextAt then return end;nextAt=now+.5
  local role,alive=h:role(h.me);local map=h:map()
  local live=map~=nil and(role=='Innocent'or role=='Sheriff'or role=='Murderer'or role=='Hero')
  if live then wasAlive=alive==true end
  if live and not active then
   active=true
   if started and h.values.RoundsOn then Visuals.onRoundStart('ROUND START','You are '..tostring(role))end
   for _,fn in ipairs(self.listeners)do pcall(fn,'start',role)end
  elseif not live and active then
   active=false
   if started and h.values.RoundsOn then Visuals.onRoundEnd('ROUND OVER')end
   if started and h.values.VictoryOn and wasAlive then Visuals.onVictory('VICTORY','You made it to the end')end
   for _,fn in ipairs(self.listeners)do pcall(fn,'end',nil,wasAlive)end
  end
 end
 h.cleanups[#h.cleanups+1]=function()if started then pcall(Visuals.unload)end end
 return self
end
return World
