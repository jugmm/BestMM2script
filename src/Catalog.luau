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
toggle('Auto Farm','Coin farm','Farm','Auto Farm')
toggle('Auto Farm','Coin farm','Rejoin','Auto Rejoin on Kick')
choice('Auto Farm','Coin farm','FarmMethod','Farm Method','Teleport',{'Under Map','Teleport','Fast'})
choice('Auto Farm','Coin farm','TeleportHome','Teleport Home','Lobby Spawn',{'Lobby Spawn','Map Spawn','Start Position'})
choice('Auto Farm','Coin farm','CoinFilter','Coin Filter','All',{'All','SnowToken','Coin'})
choice('Auto Farm','Coin farm','FarmOrder','Coin Order','Shortest Path',{'Shortest Path','Nearest','Densest Cluster'})
slider('Auto Farm','Coin farm','FarmSpeed','Farm Speed',21,8,22)
slider('Auto Farm','Coin farm','TeleportSpeed','Teleport Speed',25,10,26)
slider('Auto Farm','Coin farm','FastSpeed','Fast Speed',24,8,24)
slider('Auto Farm','Coin farm','MaxCoinDistance','Max Distance (0 = any)',0,0,500)
slider('Auto Farm','Coin farm','StuckTimeout','Stuck Timeout (s)',5,2,12)
for _,r in ipairs({{'FarmGun','Grab dropped gun first'},{'FullShoot','Shoot Murderer on full bag'},{'FullRespawn','Auto-Respawn on full bag'},{'AvoidMurder','Avoid Murderer'},{'FullKill','Kill all on full bag (murder role)'}})do toggle('Auto Farm','Full bag and pickups',r[1],r[2])end
for _,r in ipairs({{'WinInnocent','Innocent Win Farm'},{'WinSheriff','Sheriff Win Farm'},{'WinMurder','Murderer Kill Farm'},{'FarmEXP','EXP Farm'},{'Prestige','Auto Prestige'}})do toggle('Auto Farm','Role farm',r[1],r[2])end
toggle('Auto Farm','Zombies','ZombieShoot','Zombies: shoot as Survivor')
toggle('Auto Farm','Zombies','ZombieKill','Zombies: Kill All as Zombie')
choice('Auto Farm','Boxes','BoxID','Box','Select a box',{'Select a box'})
choice('Auto Farm','Boxes','BoxCurrency','Pay With','Auto',{'Auto'})
slider('Auto Farm','Boxes','BoxDelay','Open Delay (s)',1,.5,5,1)
toggle('Auto Farm','Boxes','BoxAnimation','Show Animation')
toggle('Auto Farm','Session monitor','FloorPlan','Floor Plan (F8)')
toggle('Auto Farm','Boxes','AutoBox','Auto Open')
for _,r in ipairs({{'Fly','Fly'},{'NoClip','No Clip'},{'CameraClip','No Clip Camera'},{'Speed','Walk Speed'},{'Jump','Jump Power'},{'InfJump','Infinite Jumps'},{'Bhop','Bunny Hop'},{'Spin','Spin'},{'AntiFling','Anti-Fling'}})do toggle('Player','Movement',r[1],r[2])end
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
toggle('Combat','Tracers','TracerOthers','Show Other Players\' Shots',true)
color('Combat','Tracers','TracerColor','Tracer Color',{110,210,255})
slider('Combat','Tracers','TracerWidth','Tracer Width',.15,.02,.5,2);slider('Combat','Tracers','TracerDuration','Tracer Duration',1.2,.3,4,1)
toggle('Sheriff','Shooting','AutoShoot','Auto Shoot Murder')
choice('Sheriff','Shooting','ShotTiming','Shot Timing','Accurate',{'Accurate','Instant'})
toggle('Sheriff','Shooting','Wallbang','Wallbang')
toggle('Sheriff','Shooting','AutoGun','Auto Pick Up Gun')
slider('Sheriff','Shooting','AutoGunDistance','Pickup Distance',1000,10,1000)
toggle('Sheriff','Shooting','GrabGun','Pick Up Gun Now')
toggle('Sheriff','Aim','SilentAim','Silent Aim');toggle('Sheriff','Aim','Resolver','Resolver',true)
choice('Sheriff','Aim','AimType','AimBot Type','Direct',{'Direct','Flick Shot'})
choice('Sheriff','Aim','AimPart','Aim Point','Torso',{'Torso','Head'})
slider('Sheriff','Aim','Prediction','Prediction (ms)',60,0,200)
slider('Sheriff','Aim','FlickSpeed','Flick Speed',5,1,10)
slider('Sheriff','Aim','FlickReturn','Flick Return %',100,0,100)
toggle('Murderer','Melee','KillAura','Kill Aura');slider('Murderer','Melee','AuraRadius','Aura Radius',20,5,200)
toggle('Murderer','Melee','KillAll','Kill All');toggle('Murderer','Melee','KillGun','Kill Gun Players')
toggle('Murderer','Throwing','KnifeAim','Knife Throw Aimbot');toggle('Murderer','Throwing','AutoThrow','Auto Throw')
slider('Murderer','Throwing','AutoRange','Auto Range',70,20,200)
choice('Murderer','Throwing','KnifeMode','Target Mode','Smart',{'Smart','Nearest','Crosshair'})
slider('Murderer','Throwing','KnifeDistance','Max Distance',250,30,400)
slider('Murderer','Throwing','KnifeFOV','Aim FOV',360,10,360)
toggle('Murderer','Throwing','KnifeWall','Wall Check',true);toggle('Murderer','Throwing','KnifePredict','Predict Movement',true)
slider('Murderer','Throwing','KnifeLead','Lead %',100,0,150)
toggle('Murderer','Throwing','Sticky','Sticky Target',true);toggle('Murderer','Throwing','TargetMarker','Target Marker',true)
toggle('Visuals','Player ESP','ESP','Enable ESP')
for _,role in ipairs({'Murderer','Sheriff','Hero','Innocent','No Role'})do toggle('Visuals','Player ESP','Show'..role:gsub(' ',''),'Show '..role,true)end
slider('Visuals','Player ESP','ESPRange','Max Distance',1000,50,2000)
toggle('Visuals','Player ESP','Visibility','Visibility Check');toggle('Visuals','Player ESP','DimHidden','Dim Hidden',true)
toggle('Visuals','Boxes','Boxes','Player Box',true)
toggle('Visuals','Boxes','BoxGlow','Box Glow',true)
choice('Visuals','Boxes','BoxStyle','Frame Style','Corners',{'Corners','Full'})
slider('Visuals','Boxes','BoxThickness','Line Thickness',1,.5,5,1)
slider('Visuals','Boxes','CornerLength','Corner Length',22,8,50)
toggle('Visuals','Boxes','BoxFill','Filled Box');slider('Visuals','Boxes','FillAlpha','Fill Strength',8,0,100)
toggle('Visuals','Boxes','Outline','Dark Outline',true)
toggle('Visuals','Skeleton and health','Skeleton','Skeleton');slider('Visuals','Skeleton and health','BoneWidth','Bone Thickness',1.5,.5,4,1)
toggle('Visuals','Skeleton and health','Health','Health Bar');toggle('Visuals','Skeleton and health','HealthNumber','Health Number')
toggle('Visuals','Text','Names','Player Name',true);choice('Visuals','Text','NameMode','Name Mode','Display name',{'Display name','Username','Both'})
toggle('Visuals','Text','RoleText','Role Text',true);toggle('Visuals','Text','Distance','Distance');toggle('Visuals','Text','Weapons','Weapon Text')
slider('Visuals','Text','TextSize','Text Size',11,8,18)
toggle('Visuals','Chams and lines','Chams','Chams');toggle('Visuals','Chams and lines','ChamsThrough','Through Walls')
slider('Visuals','Chams and lines','ChamAlpha','Fill Strength',45,0,100);toggle('Visuals','Chams and lines','ChamOutline','Chams Outline',true)
toggle('Visuals','Chams and lines','Tracers','Tracers');choice('Visuals','Chams and lines','TracerFrom','Start from','Bottom',{'Top','Center','Bottom'})
slider('Visuals','Chams and lines','LineWidth','Tracer Thickness',1,1,4)
toggle('Visuals','Chams and lines','Offscreen','Offscreen Arrows')
toggle('Visuals','Objects','GunESP','Dropped Gun ESP');toggle('Visuals','Objects','CoinESP','Coin ESP')
slider('Visuals','Objects','CoinRange','Coin Distance',2000,20,2000)
choice('Visuals','Objects','CoinESPStyle','Coin Style','Highlight',{'Highlight','Marker','Both'})
choice('Visuals','Objects','CoinESPFilter','Coin Filter','All',{'All','SnowToken','Coin'})
toggle('Visuals','Objects','CoinESPWalls','Coin Through Walls',true)
slider('Visuals','Objects','CoinESPFill','Coin Fill Strength',35,0,100)
slider('Visuals','Objects','CoinESPOutline','Coin Outline Strength',100,0,100)
color('Visuals','Objects','CoinESPColor','Coin Color',{255,200,60})
color('Visuals','Objects','CoinEventColor','Event Coin Color',{110,210,255})
color('Visuals','Objects','GunESPColor','Gun Color',{80,230,110})
toggle('Visuals','Skin changer','SkinChanger','Skin Changer')
choice('Visuals','Skin changer','SkinKnife','Knife Skin','Real',{'Real','Oni Katana','Enma'})
choice('Visuals','Skin changer','SkinGun','Gun Skin','Real',{'Real','Pink Royale','Kawaii Pop','Dragon Lore','Hydra KRNL','Ejder Vandal','Bone Reaper'})
toggle('Visuals','Skin changer','SkinBelt','Knife On Belt')
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','Anticheat','GuardGunGrab','Detect gun grabbing',true);toggle('Settings','Anticheat','GuardLeave','Leave when someone cheats',true)
toggle('Settings','Server hopping','HopAlone','Hop when alone');toggle('Settings','Server hopping','HopRank','Hop for Elite and prestige servers');toggle('Settings','Server hopping','HopMix','Hop for low-level lobbies')
toggle('Settings','General','AntiAFK','Anti AFK',true);slider('Settings','General','Stretch','Screen Stretch',0,0,100)
toggle('Settings','General','Trolly','Trolly NPC');toggle('Settings','General','TrollyDance','Trolly Dances');slider('Settings','General','TrollyVolume','Trolly Volume',100,0,100)
local hints={
 FarmMethod='Teleport waits at home and hops out to one coin at a time, pacing itself by TeleportSpeed. Under Map moves beneath the floor. Fast flies straight at each coin.',
 FarmSpeed='Under Map speed, in studs per second.',TeleportSpeed='Teleport speed, in studs per second.',FastSpeed='Fast speed, in studs per second.',
 TeleportHome='Where Teleport waits and returns after each coin. Lobby Spawn is the middle of the lobby spawns. Map Spawn is the closest spawn on the round map. Start Position is wherever you were when farming began.',
 CoinFilter='All takes every coin. SnowToken takes only the event coins. Coin takes only regular coins.',
 FarmOrder='Shortest Path avoids backtracking. Nearest takes the closest coin. Densest Cluster heads for piles of coins.',
 MaxCoinDistance='Skips coins farther away than this. 0 means no limit.',StuckTimeout='Seconds without getting closer before a coin is skipped.',
 Farm='Collects coins for you. The End key stops it.',Rejoin='Rejoins the game if you get kicked.',
 FarmGun='Grabs the dropped gun before going for coins.',FullShoot='Shoots the murderer once your bag is full.',FullRespawn='Resets your character once your bag is full.',
 AvoidMurder='Ignores coins within 28 studs of the murderer.',FullKill='Kills everyone once your bag is full, if you are the murderer.',
 WinInnocent='Waits at the lobby spawn while you are innocent.',WinSheriff='Goes to the lobby spawn and shoots the murderer as sheriff or hero.',
 WinMurder='Keeps attacking as murderer.',FarmEXP='Runs the sheriff or murderer routine for whichever role you get.',Prestige='Prestiges at level 100, up to prestige 10.',
 ZombieShoot='Shoots zombies while you are a survivor.',ZombieKill='Attacks everyone while you are a zombie.',
 BoxID='The box to open.',BoxCurrency='What to pay with. Auto tries the event currency first, then Coins, Gems and Key. The list comes from the box prices.',BoxDelay='Seconds between opens.',
 BoxAnimation='Plays the opening animation.',AutoBox='Keeps opening the selected box.',FloorPlan='Full-screen floor plan. F8 does the same.',
 InfJump='Jump again while in the air.',NoClip='Walk through walls.',CameraClip='Camera no longer gets blocked by walls.',AntiFling='Caps your velocity so you cannot be flung.',
 Fly='W/A/S/D to move, Space up, Left Ctrl down.',Speed='Overrides your walk speed.',SpeedMethod='WalkSpeed edits the humanoid. CFrame adds extra distance on top.',
 Jump='Overrides your jump power.',Spin='Spins your character.',Bhop='Jumps again on landing while you move.',
 FlySpeed='Studs per second.',SpinSpeed='Degrees per second.',Gravity='Only applies while Custom Gravity is on.',
 AimAssist='Hold right mouse to pull the camera toward the murderer.',AimResponse='How fast the camera follows. Lower is faster.',
 FOV='Shows the aim circle.',FOVSize='Circle radius in pixels.',FOVTransparency='0 is solid, 100 is invisible.',FOVFilled='Fills the aim circle.',FOVFill='Fill opacity, in percent.',
 BulletTracers='Draws a line for every confirmed gun shot.',KnifeTracers='Draws a line that follows each thrown knife.',TracerOthers='Also draws other players\' shots and throws, not only yours.',TracerWidth='Line width in studs.',TracerDuration='Seconds the line takes to fade.',
 AutoShoot='Shoots the murderer when you hold the gun.',AutoGun='Grabs a dropped gun by touching it, from any distance up to Pickup Distance. Only works while you are a living innocent.',AutoGunDistance='Farthest drop Auto Pick Up Gun will go for. The top of the slider means no limit.',GrabGun='Grabs the dropped gun now. Bind a key to it.',AimPoint='Torso is the biggest target. Head is smaller but can be worth more.',Wallbang='Shoots through walls.',
 ShotTiming='The gun can only fire about every 3 s, and the script learns the exact gap from the server. Accurate only shoots a murderer within 150 studs. Instant shoots as soon as the gun is ready.',AimType='Direct snaps to the target. Flick Shot turns the camera briefly, then back.',
 SilentAim='Aims through the weapon code in the game. Needs a compatible game version.',Resolver='Uses recent movement to work out where the target really is.',
 Prediction='How far ahead to aim, in milliseconds.',FlickSpeed='How quick the flick is.',FlickReturn='How much of the flick turns back, in percent.',
 KillAura='Attacks players inside the radius.',AuraRadius='Radius in studs.',KillAll='Attacks everyone at any distance.',KillGun='Targets players holding the gun.',
 KnifeAim='Aims knife throws through the weapon code in the game.',AutoThrow='Throws at the target when it is inside Auto Range.',
 KnifeMode='Smart favors players with guns. Nearest is closest to you. Crosshair is closest to your cursor.',KnifeDistance='Farthest target, in studs.',KnifeFOV='Widest angle a target can be at.',
 KnifeWall='Skips targets behind walls.',KnifePredict='Leads the target using its movement.',KnifeLead='Scales the lead. 100 is normal.',Sticky='Keeps the same target until it is gone.',
 TargetMarker='Marks the current target.',AutoRange='Auto Throw only fires inside this many studs.',
 ESP='Draws boxes and info on players. Redraws every frame.',ESPRange='Hides players farther away than this, in studs.',
 Visibility='Checks if each player is in line of sight.',DimHidden='Dims players behind walls instead of hiding them.',
 Boxes='Box around each player.',BoxGlow='Soft glow around full boxes.',BoxStyle='Corners draws the corners only. Full draws the whole box.',BoxThickness='Line width in pixels.',
 CornerLength='Corner size, in percent of the box.',BoxFill='Fills the box.',FillAlpha='Fill opacity, in percent.',Outline='Dark outline on text and bars.',
 Skeleton='Draws the bones.',BoneWidth='Bone width in pixels.',Health='Health bar on the left of the box.',HealthNumber='Health as a number.',
 Names='Name above the box.',NameMode='Display name, username or both.',RoleText='Role next to the box.',Distance='Distance under the box.',Weapons='Held tool under the distance.',TextSize='Text size in pixels.',
 Chams='Highlights the whole character.',ChamsThrough='Shows highlights through walls.',ChamAlpha='Fill opacity, in percent.',ChamOutline='Thin outline on the highlight.',
 Tracers='Line from the screen edge to each player.',TracerFrom='Where the lines start.',LineWidth='Line width in pixels.',Offscreen='Arrows for players who are off screen.',
 GunESP='Chams on the dropped gun, in the same style as the player chams.',GunESPColor='Color of the dropped gun chams.',CoinESP='Highlights the nearest coins. Roblox draws at most 31 highlights, so only the 31 nearest are lit.',CoinRange='Coins farther from the camera than this are not shown, in studs. The top of the slider means no limit.',CoinESPStyle='Highlight outlines the nearest coins (Roblox draws 31 highlights at most, shared with player chams). Marker draws a dot on every coin. Both does both.',
 CoinESPFilter='All lights every coin. SnowToken lights only the event coins. Coin lights only regular coins.',CoinESPWalls='Shows coin highlights through walls.',
 CoinESPFill='Fill opacity of the coin highlight, in percent.',CoinESPOutline='Outline opacity of the coin highlight, in percent.',CoinESPColor='Color of regular coins.',CoinEventColor='Color of event coins (the Snow Tokens now; whatever the event coin is called next). Any coin that is not a plain Coin uses it.',
 NoShadows='Turns off shadows.',NoLights='Turns off map lights.',NoPost='Turns off post-processing but keeps Anti-Glare.',NoParticles='Turns off particles and trails.',
 NoTextures='Strips textures.',Plastic='Swaps materials for plastic.',Darken='How dark Optimizer makes the world, in percent.',
 FPSUnlock='Raises the FPS cap to 9999 if your executor can.',LowGraphics='Drops graphics quality and simplifies materials.',SimplePlayers='Simplifies other players.',
 StopAnimations='Stops other players\' animations.',BackgroundSaver='Drops to 30 FPS while Roblox is in the background.',No3D='Stops 3D rendering. The menu stays up.',
 HopAlone='Leaves for another server after ten seconds alone in this one.',HopRank='Moves toward servers with Elite or high-prestige players when one has room.',HopMix='Moves toward servers with a mix of low-level players when one has room.',
 GuardGunGrab='Flags a player who takes the dropped gun from far away. A real pickup needs a touch, so that is a remote grab.',GuardLeave='Hops to another server when the monitor confirms someone is moving illegally or a gun grab is caught. Nobody can be kicked from here, only you can leave.',
 AntiAFK='Stops you being kicked for idling.',Stretch='Stretches the picture sideways, like a stretched resolution. Players, the map and the game menus look wider; the cheat menu does not.',SkinChanger='Shows the chosen knife and gun skins on you. Only you see them. Off puts your real weapons back.',SkinKnife='Knife skin to show. Real shows your own knife.',SkinGun='Gun skin to show. Real shows your own gun.',SkinBelt='Shows the knife skin on your belt while it is not in your hand.',Trolly='Shows the Trolly NPC.',TrollyDance='Lets Trolly dance.',TrollyVolume='Trolly volume, in percent.',
}
for _,r in ipairs(C.rows)do r.help=hints[r.key]end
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
