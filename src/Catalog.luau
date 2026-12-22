-- Behavioral names and ranges were checked against the supplied Pulse source.
-- No Interface or Behavior settings page is created.
local C={rows={},defaults={}}
local function add(tab,group,key,label,default,kind,more)
 local r={tab=tab,group=group,key=key,label=label,default=default,kind=kind or'toggle'}
 for k,v in pairs(more or{})do r[k]=v end
 C.rows[#C.rows+1]=r;C.defaults[key]=default;return r
end
local function toggle(t,g,k,l,d)return add(t,g,k,l,d or false)end
local function slider(t,g,k,l,d,a,b,round)return add(t,g,k,l,d,'slider',{min=a,max=b,round=round or 0})end
local function choice(t,g,k,l,d,values)return add(t,g,k,l,d,'dropdown',{values=values})end
local function color(t,g,k,l,rgb)return add(t,g,k,l,rgb,'color')end
choice('Auto Farm','Coin farm','FarmMethod','Farm Method','Under Map',{'Under Map','Teleport','Fast'})
slider('Auto Farm','Coin farm','FarmSpeed','Farm Speed',21,8,22)
slider('Auto Farm','Coin farm','TeleportSpeed','Teleport Speed',25,10,26)
slider('Auto Farm','Coin farm','FastSpeed','Fast Speed',24,8,24)
toggle('Auto Farm','Coin farm','Farm','Auto Farm')
toggle('Auto Farm','Coin farm','Rejoin','Auto Rejoin on Kick')
for _,r in ipairs({{'FarmGun','Pick Up Gun'},{'FullShoot','Shoot Murderer on full bag'},{'FullRespawn','Auto-Respawn on full bag'},{'AvoidMurder','Avoid Murderer'},{'FullKill','Kill all on full bag (murder role)'}})do toggle('Auto Farm','Full bag and pickups',r[1],r[2])end
for _,r in ipairs({{'WinInnocent','Innocent Win Farm'},{'WinSheriff','Sheriff Win Farm'},{'WinMurder','Murderer Kill Farm'},{'FarmEXP','EXP Farm'},{'Prestige','Auto Prestige'}})do toggle('Auto Farm','Role farm',r[1],r[2])end
toggle('Auto Farm','Zombies','ZombieShoot','Zombies: shoot as Survivor')
toggle('Auto Farm','Zombies','ZombieKill','Zombies: Kill All as Zombie')
choice('Auto Farm','Boxes','BoxID','Box','Select a box',{'Select a box'})
choice('Auto Farm','Boxes','BoxCurrency','Pay With','Auto',{'Auto','Candies2026','HalloweenKey2026','Coins','Key','Gems'})
slider('Auto Farm','Boxes','BoxDelay','Open Delay (s)',1,.5,5,1)
toggle('Auto Farm','Boxes','BoxAnimation','Show Animation')
toggle('Auto Farm','Boxes','AutoBox','Auto Open')
for _,r in ipairs({{'InfJump','Infinite Jumps'},{'NoClip','No Clip'},{'CameraClip','No Clip Camera'},{'AntiFling','Anti-Fling'},{'Fly','Fly'},{'Speed','Walk Speed'},{'Jump','Jump Power'},{'Spin','Spin'},{'Bhop','Bunny Hop'}})do toggle('Player','Movement',r[1],r[2])end
slider('Player','Movement values','WalkSpeed','Walk Speed Value',16,16,100)
choice('Player','Movement values','SpeedMethod','Speed Method','WalkSpeed',{'WalkSpeed','CFrame'})
slider('Player','Movement values','JumpPower','Jump Power Value',50,50,200)
slider('Player','Movement values','FlySpeed','Fly Speed',40,10,150)
slider('Player','Movement values','SpinSpeed','Spin Speed',90,0,720)
toggle('Player','World physics','CustomGravity','Custom Gravity');slider('Player','World physics','Gravity','Gravity',196.2,0,250,1)
toggle('Combat','Aim assistance','AimAssist','Aim Assist')
slider('Combat','Aim assistance','AimResponse','Aim response time',.12,.02,.5,2)
toggle('Combat','Aim assistance','FOV','Show Aim FOV')
slider('Combat','Aim assistance','FOVSize','FOV Size',220,40,1500)
color('Combat','Aim assistance','FOVColor','FOV Color',{120,220,255})
slider('Combat','Aim assistance','FOVTransparency','FOV Transparency',20,0,100)
toggle('Combat','Aim assistance','FOVFilled','Filled FOV');slider('Combat','Aim assistance','FOVFill','Fill Strength',12,1,60)
toggle('Combat','Tracers','BulletTracers','Bullet Tracers');toggle('Combat','Tracers','KnifeTracers','Knife Tracers')
color('Combat','Tracers','TracerColor','Tracer Color',{110,210,255})
slider('Combat','Tracers','TracerWidth','Tracer Width',.08,.02,.3,2);slider('Combat','Tracers','TracerDuration','Tracer Duration',1.2,.3,4,1)
toggle('Sheriff','Shooting','AutoShoot','Auto Shoot Murder');toggle('Sheriff','Shooting','AutoGun','Auto Pick Up Gun');toggle('Sheriff','Shooting','Wallbang','Wallbang')
choice('Sheriff','Shooting','ShotTiming','Shot Timing','Accurate',{'Accurate','Instant'})
choice('Sheriff','Aim','AimType','AimBot Type','Direct',{'Direct','Flick Shot'})
toggle('Sheriff','Aim','SilentAim','Silent Aim');toggle('Sheriff','Aim','Resolver','Resolver',true)
slider('Sheriff','Aim','Prediction','Prediction (ms)',60,0,200)
slider('Sheriff','Aim','FlickSpeed','Flick Speed',5,1,10)
slider('Sheriff','Aim','FlickReturn','Flick Return %',100,0,100)
toggle('Murderer','Melee','KillAura','Kill Aura');slider('Murderer','Melee','AuraRadius','Aura Radius',20,5,200)
toggle('Murderer','Melee','KillAll','Kill All');toggle('Murderer','Melee','KillGun','Kill Gun Players')
toggle('Murderer','Throwing','KnifeAim','Knife Throw Aimbot');toggle('Murderer','Throwing','AutoThrow','Auto Throw')
choice('Murderer','Throwing','KnifeMode','Target Mode','Smart',{'Smart','Nearest','Crosshair'})
slider('Murderer','Throwing','KnifeDistance','Max Distance',250,30,400)
slider('Murderer','Throwing','KnifeFOV','Aim FOV',360,10,360)
toggle('Murderer','Throwing','KnifeWall','Wall Check',true);toggle('Murderer','Throwing','KnifePredict','Predict Movement',true)
slider('Murderer','Throwing','KnifeLead','Lead %',100,0,150)
toggle('Murderer','Throwing','Sticky','Sticky Target',true);toggle('Murderer','Throwing','TargetMarker','Target Marker',true)
slider('Murderer','Throwing','AutoRange','Auto Range',70,20,200)
toggle('Visuals','Player ESP','ESP','Enable ESP')
for _,role in ipairs({'Murderer','Sheriff','Hero','Innocent','No Role'})do toggle('Visuals','Player ESP','Show'..role:gsub(' ',''),'Show '..role,true)end
slider('Visuals','Player ESP','ESPRange','Max Distance',1000,50,2000)
slider('Visuals','Player ESP','ESPHertz','ESP refresh rate',60,15,120)
toggle('Visuals','Player ESP','Visibility','Visibility Check');toggle('Visuals','Player ESP','DimHidden','Dim Hidden',true)
toggle('Visuals','Boxes','Boxes','Player Box',true)
choice('Visuals','Boxes','BoxStyle','Frame Style','Corners',{'Corners','Full'})
slider('Visuals','Boxes','BoxThickness','Line Thickness',1,.5,5,1)
slider('Visuals','Boxes','CornerLength','Corner Length',22,8,50)
toggle('Visuals','Boxes','BoxFill','Filled Box');slider('Visuals','Boxes','FillAlpha','Fill Strength',8,0,100)
toggle('Visuals','Boxes','Outline','Dark Outline',true)
toggle('Visuals','Skeleton and health','Skeleton','Skeleton');slider('Visuals','Skeleton and health','BoneWidth','Bone Thickness',1.5,.5,4,1)
toggle('Visuals','Skeleton and health','Health','Health Bar');toggle('Visuals','Skeleton and health','HealthNumber','Health Number')
toggle('Visuals','Text','Names','Player Name',true);choice('Visuals','Text','NameMode','Name Mode','Display name',{'Display name','Username','Both'})
toggle('Visuals','Text','RoleText','Role Text',true);toggle('Visuals','Text','Distance','Distance');toggle('Visuals','Text','Weapons','Weapon Text')
slider('Visuals','Text','TextSize','Text Size',12,10,20)
toggle('Visuals','Chams and lines','Chams','Chams');toggle('Visuals','Chams and lines','ChamsThrough','Through Walls')
slider('Visuals','Chams and lines','ChamAlpha','Fill Strength',45,0,100);toggle('Visuals','Chams and lines','ChamOutline','Chams Outline',true)
toggle('Visuals','Chams and lines','Tracers','Tracers');choice('Visuals','Chams and lines','TracerFrom','Start from','Bottom',{'Top','Center','Bottom'})
slider('Visuals','Chams and lines','LineWidth','Tracer Thickness',1,1,4)
toggle('Visuals','Chams and lines','Offscreen','Offscreen Arrows')
toggle('Visuals','Objects','GunESP','Dropped Gun ESP');toggle('Visuals','Objects','CoinESP','Coin ESP')
slider('Visuals','Objects','CoinRange','Pickup range',200,20,500)
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','General','AntiAFK','Anti AFK',true);slider('Settings','General','Stretch','Screen Stretch',0,0,100)
toggle('Settings','General','Trolly','Trolly NPC');toggle('Settings','General','TrollyDance','Trolly Dances');slider('Settings','General','TrollyVolume','Trolly Volume',100,0,100)
local hints={
 FarmMethod='Under Map follows local floors, Teleport uses paced pickup visits, and Fast travels directly between pickups.',
 FarmSpeed='Travel speed for Under Map, in studs per second.',TeleportSpeed='Controls the delay between Teleport visits according to target distance.',FastSpeed='Direct travel speed for Fast, in studs per second.',
 Farm='Collect pickups in the active round. End stops coin farming. Fly and coin farming exclude each other.',
 Rejoin='Attempt to rejoin this place after a Roblox error message. No rejoin occurs while this is off.',
 FarmGun='Prioritize a dropped gun before choosing another coin.',FullShoot='Try to shoot the murderer after the verified active bag reaches its collection limit.',
 FullRespawn='Reset your character after the active bag has remained full for one second.',FullKill='Try a melee attack pass after the bag fills while you are murderer.',
 AvoidMurder='Skip pickups within 28 studs of the currently known murderer.',WinInnocent='Remain near a lobby spawn while the round identifies you as an innocent.',
 WinSheriff='Move toward a lobby spawn and try to shoot the murderer while sheriff or hero.',WinMurder='Attempt repeated melee attacks while the round identifies you as murderer.',
 FarmEXP='Use the corresponding murderer or sheriff role routine when that role is active.',Prestige='Prestige at level 100, up to prestige X, using replicated profile and level data.',
 ZombieShoot='While Survivor, select a living Zombie for the shooting routine.',ZombieKill='While Zombie, attempt melee attacks against living opponents.',
 BoxID='Choose an available box from the current replicated shop catalog. No Robux-priced boxes are included.',
 BoxCurrency='Auto selects the first supported currency with sufficient replicated balance. Choosing a currency restricts payment to that currency.',
 BoxDelay='Minimum interval between automatic box-open requests, in seconds. A previous request must finish first.',
 BoxAnimation='Request the local box-opening presentation after a successful server response.',AutoBox='Spend the selected game currency on the chosen box repeatedly. Explicitly select a box first.',
 InfJump='Accept jump requests while airborne.',NoClip='Disable character collisions locally while enabled; restore owned collision changes when disabled.',
 CameraClip='Use Invisicam for local camera obstruction handling.',AntiFling='Clamp exceptionally high linear and angular velocity on your character. This does not guarantee immunity.',
 Fly='Fly with W/A/S/D, Space, and Left Ctrl. Text input pauses these movement keys.',Speed='Override normal walking speed using the selected method.',
 SpeedMethod='WalkSpeed changes the humanoid speed. CFrame adds only the distance above the current normal walk speed.',
 Jump='Override jump power while enabled. Disabling restores the previous owned values.',Spin='Rotate your character around its vertical axis while walking.',Bhop='Request another jump when moving on a solid floor.',
 FlySpeed='Fly speed in studs per second.',SpinSpeed='Rotation speed in degrees per second.',Gravity='Local workspace gravity. The override applies only while Custom Gravity is on.',
 AimAssist='While holding the right mouse button, ease the camera toward a visible murderer inside the FOV.',AimResponse='Camera response time in seconds. Smaller values follow more quickly.',
 FOV='Draw the aim radius around the cursor.',FOVSize='Aim circle radius, in screen pixels.',FOVTransparency='Outline transparency: 0 is opaque and 100 is invisible.',
 FOVFilled='Add a faint fill inside the aim circle.',FOVFill='Opacity of the aim-circle fill, in percent.',BulletTracers='Draw a short local tracer for shots issued by this hub.',KnifeTracers='Draw a short local tracer for throws issued by this hub.',
 TracerWidth='World tracer thickness in studs.',TracerDuration='World tracer lifetime, in seconds.',
 AutoShoot='Attempt shots at a living murderer when a gun and supported shooting remote are available.',AutoGun='Try to collect a dropped gun within 10 studs of your character.',Wallbang='Allow this hub to request shots without a clear local line of sight. The server still decides whether a shot is valid.',
 ShotTiming='Accurate spaces attempts by 0.55 seconds. Instant uses a 0.15-second request interval; game cooldowns still apply.',
 AimType='Direct sends the target shot immediately. Flick Shot briefly turns the camera, then restores the requested amount if the camera has stayed unchanged.',
 SilentAim='Use supported WeaponService target functions for gun targeting. Unsupported game versions leave this control off.',Resolver='Prefer measured recent target displacement when it is available and within the movement bound.',
 Prediction='Gun prediction lead in milliseconds.',FlickSpeed='Controls the brief camera-flick interval.',FlickReturn='Percentage of the flick angle restored after the shot.',
 KillAura='Attempt melee contacts against living opponents inside the radius.',AuraRadius='Maximum aura distance, in studs.',KillAll='Attempt melee contacts against living opponents without the aura-distance filter.',KillGun='Restrict the repeated melee routine to known sheriff or hero players.',
 KnifeAim='Use supported WeaponService target functions for knife aiming. Requires a compatible module.',AutoThrow='Attempt a throw at the selected target when it is inside Auto Range.',
 KnifeMode='Nearest prefers world distance, Crosshair prefers on-screen cursor proximity, and Smart gives gun roles higher priority.',KnifeDistance='Maximum candidate distance in studs.',KnifeFOV='Full angular target cone, in degrees.',
 KnifeWall='Require a clear local line of sight for knife target selection.',KnifePredict='Lead the target using recent measured or replicated velocity.',KnifeLead='Scale the 120 ms base knife lead.',Sticky='Give the current valid target a selection preference. Invalid targets are still replaced.',TargetMarker='Show a small TARGET tag on the current knife target.',AutoRange='Maximum automatic-throw distance, in studs.',
 ESP='Draw local player overlays for the enabled roles. Drawings are reused between frames.',ESPRange='Cull player overlays beyond this distance in studs.',ESPHertz='Maximum overlay refresh rate. The actual rate is limited by the client frame rate.',
 Visibility='Check occlusion at most five times per second per displayed player.',DimHidden='With Visibility Check enabled, dim occluded players instead of hiding their overlays.',
 Boxes='Draw a full rectangle or corner frame around the projected character bounds.',BoxStyle='Corners uses eight short edge segments. Full uses a continuous rectangle.',BoxThickness='Box-line thickness in pixels.',CornerLength='Length of each corner segment as a percentage of its corresponding box edge.',
 BoxFill='Fill the projected character rectangle.',FillAlpha='Box fill opacity, in percent.',Outline='Add a dark stroke to box lines and text for contrast.',
 Skeleton='Draw cached R6 or R15 rig links. Missing or unstreamed limbs are skipped.',BoneWidth='Skeleton-line thickness in pixels.',Health='Draw the current health ratio beside the box.',HealthNumber='Show rounded current health next to the health bar position.',
 Names='Show the selected player name format above each box.',NameMode='Choose display name, username, or both.',RoleText='Show the current replicated role below the box.',Distance='Show camera-to-player distance in studs.',Weapons='Show an equipped Tool name when one is present.',TextSize='Overlay text size in pixels.',
 Chams='Highlight the character using its role color.',ChamsThrough='Allow highlights to remain visible through geometry.',ChamAlpha='Highlight fill opacity, in percent.',ChamOutline='Show a thin highlight outline.',
 Tracers='Draw a screen-space line from the selected screen origin to each player.',TracerFrom='Choose the screen-edge or screen-center line origin.',LineWidth='Screen tracer thickness in pixels.',Offscreen='Point toward players outside the viewport using a screen-clamped arrow.',
 GunESP='Label replicated dropped guns.',CoinESP='Label nearby pickups, capped at 150 simultaneous labels.',CoinRange='Maximum camera-to-pickup label distance, in studs.',
 NoShadows='Disable global shadows while enabled.',NoLights='Disable local Light instances in the map.',NoPost='Disable local post-processing effects, preserving the Anti-Glare control.',NoParticles='Disable emitters, trails, beams, smoke, fire, and sparkles locally.',NoTextures='Hide local decals and textures.',Plastic='Use SmoothPlastic for local parts.',AntiGlare='Apply a local color correction effect controlled by Darken.',Darken='Strength of the Anti-Glare darkening, in percent.',
 FPSUnlock='Request an FPS cap of 9999 if this runtime exposes FPS cap controls. It does not guarantee that frame rate.',LowGraphics='Lower saved graphics quality, simplify local materials, and suppress selected effects.',SimplePlayers='Hide other players\' accessory parts and decals and suppress their shadows.',StopAnimations='Pause currently playing animation tracks on other players. Restore recorded speeds when disabled.',
 BackgroundSaver='Request a 30 FPS cap while the Roblox window is unfocused. Restore the previous owned cap on focus or unload.',No3D='Disable 3D world rendering while keeping the 2D hub available. Disabling or unloading restores rendering.',
 AntiAFK='Send an idle-controller action when Roblox reports local inactivity, if the runtime supports it.',Stretch='Apply a local vertical camera-projection scale after the normal camera update.',Trolly='Show the original lightweight local guide mascot near the position where it was enabled.',TrollyDance='Animate the local mascot and play a short local sound periodically.',TrollyVolume='Local mascot sound volume, in percent.'
}
for _,r in ipairs(C.rows)do
 r.help=hints[r.key]or(r.key:match('Color$')and('Choose the '..r.label:lower()..'.'))or(r.key:match('^Show')and('Include '..r.label:sub(6)..' players in the ESP role filter.'))or('Configure '..r.label:lower()..'.')
 if r.kind=='slider'then r.help=r.help..' Range: '..r.min..' to '..r.max..'; default: '..r.default..'.'end
end
local map={};for _,r in ipairs(C.rows)do map[r.key]=r end;C.byKey=map
function C.valid(key,value)
 local r=map[key];if not r then return false end
 if r.kind=='toggle'then return type(value)=='boolean' end
 if r.kind=='slider'then return type(value)=='number'and value==value and value>=r.min and value<=r.max end
 if r.kind=='dropdown'then return table.find(r.values,value)~=nil end
 if r.kind=='color'then return typeof(value)=='Color3'end
 return false
end
function C.values()
 local out={};for _,r in ipairs(C.rows)do out[r.key]=r.kind=='color'and Color3.fromRGB(table.unpack(r.default))or r.default end;return out
end
return C
