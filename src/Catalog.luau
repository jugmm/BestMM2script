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
local function text(t,g,k,l,d)return add(t,g,k,l,d or'','text')end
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
toggle('Player','Blink','Blink','Blink (hold position)');choice('Player','Blink','BlinkMethod','Method','Both',{'Both','Sender rate','Bandwidth limit'});slider('Player','Blink','BlinkMax','Max Hold (s)',3,1,10);toggle('Player','Blink','BlinkGhost','Show Server Position',true)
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
toggle('Visuals','Player ESP','EspSelf','Self ESP');toggle('Visuals','Player ESP','Visibility','Visibility Check');toggle('Visuals','Player ESP','DimHidden','Dim Hidden',true)
toggle('Visuals','Boxes','Boxes','Player Box',true)
choice('Visuals','Boxes','BoxColorMode','Box Color','Role colors',{'Role colors','Custom'});color('Visuals','Boxes','BoxColor','Custom Box Color',{255,255,255})
toggle('Visuals','Boxes','BoxGlow','Box Glow',true)
choice('Visuals','Boxes','BoxStyle','Frame Style','Corners',{'Corners','Full','Rounded','Gradient'})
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
toggle('Skins','Changer','SkinChanger','Skin Changer')
text('Skins','Changer','SkinKnife','Knife Skin (key, or Real)','Real')
text('Skins','Changer','SkinGun','Gun Skin (key, or Real)','Real')
toggle('Skins','Changer','SkinBelt','Knife On Belt')
for _,r in ipairs({{'MurdererColor','Murderer Color',{255,64,64}},{'SheriffColor','Sheriff Color',{80,150,255}},{'HeroColor','Hero Color',{255,210,60}},{'InnocentColor','Innocent Color',{90,230,130}},{'UnknownColor','No Role Color',{176,182,204}}})do color('Visuals','Role colors',r[1],r[2],r[3])end
for _,r in ipairs({{'NoShadows','No Shadows'},{'NoLights','No Map Lights'},{'NoPost','No Post Effects'},{'NoParticles','No Particles'},{'NoTextures','No Textures'},{'Plastic','Plastic Materials'},{'AntiGlare','Anti-Glare'}})do toggle('Settings','Optimizer',r[1],r[2])end
slider('Settings','Optimizer','Darken','Darken',45,0,100)
for _,r in ipairs({{'FPSUnlock','FPS Unlocker (9999)'},{'LowGraphics','Low Graphics'},{'SimplePlayers','Simple Players'},{'StopAnimations','Stop Animations (others)'},{'BackgroundSaver','Background Saver'},{'No3D','Disable 3D Rendering'}})do toggle('Settings','Performance',r[1],r[2])end
toggle('Settings','Anticheat','GuardGunGrab','Detect gun grabbing',true);toggle('Settings','Anticheat','GuardLeave','Leave when someone cheats',true)
toggle('Settings','Server hopping','HopAlone','Hop when alone');toggle('Settings','Server hopping','HopRank','Hop for Elite and prestige servers');toggle('Settings','Server hopping','HopMix','Hop for low-level lobbies')
choice('Settings','Color animation','AnimTarget','Color','Pick a color',{'Pick a color'});choice('Settings','Color animation','AnimMode','Animation','Off',{'Off','Rainbow','Pulse'});slider('Settings','Color animation','AnimSpeed','Speed',30,1,100)
toggle('Settings','General','AntiAFK','Anti AFK',true);slider('Settings','General','Stretch','Screen Stretch',0,0,100)
toggle('Settings','General','Trolly','Trolly NPC');toggle('Settings','General','TrollyDance','Trolly Dances');slider('Settings','General','TrollyVolume','Trolly Volume',100,0,100)

-- Style editor: the controls under 'Edit' show and change the style of one element for one role; everything else is read by the ESP directly.
local FONTS={'UI','System','Plex','Monospace'}
local ROLES_ALL={'All Roles','Innocent','Sheriff','Murderer','Hero','No Role','Local'}
local ELEMENTS={'box','name','role','distance','weapon','health','healthBar','skeleton','tracer','arrow','chams'}
choice('Style','Edit','StyleRole','Role','All Roles',ROLES_ALL)
choice('Style','Edit','StyleElement','Element','box',ELEMENTS)
toggle('Style','Edit','StyleShow','Show This Element',true)
color('Style','Color','StyleColor','Color',{255,255,255});color('Style','Color','StyleColor2','Second Color (gradient)',{255,255,255})
slider('Style','Color','StyleTransparency','Transparency %',0,0,100)
toggle('Style','Outline','StyleOutline','Outline',true);color('Style','Outline','StyleOutlineColor','Outline Color',{0,0,0})
slider('Style','Outline','StyleOutlineTransparency','Outline Transparency %',0,0,100)
slider('Style','Outline','StyleThickness','Thickness',1,.5,8,1);slider('Style','Outline','StyleOutlineThickness','Outline Thickness',3,1,10,1)
toggle('Style','Fill','StyleFill','Filled');slider('Style','Fill','StyleFillTransparency','Fill Transparency %',92,0,100)
choice('Style','Box','StyleBoxStyle','Frame Style','Corners',{'Corners','Full','Rounded','Gradient'})
slider('Style','Box','StyleCornerLength','Corner Length %',22,5,50);slider('Style','Box','StyleSegments','Gradient Segments',4,2,12)
choice('Style','Text','StyleFont','Font','Plex',FONTS);slider('Style','Text','StyleSize','Size',13,8,32)
toggle('Style','Text','StyleShadow','Shadow');color('Style','Text','StyleShadowColor','Shadow Color',{0,0,0})
slider('Style','Text','StyleShadowOffset','Shadow Offset',1,0,6);slider('Style','Text','StyleShadowTransparency','Shadow Transparency %',30,0,100)
toggle('Style','Text','StyleBg','Background');color('Style','Text','StyleBgColor','Background Color',{0,0,0})
slider('Style','Text','StyleBgTransparency','Background Transparency %',50,0,100);slider('Style','Text','StyleBgPad','Background Padding',3,0,12)
choice('Style','Layout','StyleSlot','Place','Above',{'Above','Below','Left','Right','Anchor'});slider('Style','Layout','StyleOrder','Order',1,1,9)
choice('Style','Layout','StyleAnchor','Anchor','TopCenter',{'TopLeft','TopCenter','TopRight','Left','Center','Right','BottomLeft','BottomCenter','BottomRight'})
slider('Style','Layout','StyleDX','Offset X',0,-400,400);slider('Style','Layout','StyleDY','Offset Y',0,-400,400)
slider('Style','Spacing','EspGapAbove','Gap Above Box',2,0,20);slider('Style','Spacing','EspGapBelow','Gap Below Box',2,0,20);slider('Style','Spacing','EspGapSide','Gap Beside Box',3,0,20)
toggle('Style','Spacing','EspSeparate','Keep Text From Overlapping')
toggle('Style','Spacing','TextScaled','Scale Text With Distance');slider('Style','Spacing','TextMin','Smallest Text',9,8,20);slider('Style','Spacing','TextMax','Largest Text',18,10,32)
slider('Style','Spacing','EspFade','Fade Speed (0 = off)',15,0,100)
toggle('Style','Spacing','BoxAccessories','Include Hats In Box')
text('Style','Presets','PresetName','Preset Name','');choice('Style','Presets','PresetList','Presets','None',{'None'})
-- Chams
toggle('Chams','Chams','ChamSelf','Self Chams');toggle('Chams','Chams','ChamVisCheck','Visible / Hidden Colors');color('Chams','Chams','ChamVisColor','Visible Color',{255,60,60});color('Chams','Chams','ChamHiddenColor','Hidden Color',{60,100,255})
choice('Chams','Chams','ChamMaterial','Material','None',{'None','ForceField','Neon','Glass','Metal','Plastic','Texture'})
choice('Chams','Chams','ChamColorMode','Color Mode','Role',{'Role','Solid','Gradient','Rainbow'})
color('Chams','Chams','ChamSolid','Solid Color',{255,80,200})
color('Chams','Chams','ChamGradA','Gradient Top',{255,80,200});color('Chams','Chams','ChamGradB','Gradient Middle',{120,80,255});color('Chams','Chams','ChamGradC','Gradient Bottom',{60,200,255})
slider('Chams','Chams','ChamGradStops','Gradient Stops',3,2,3)
choice('Chams','Chams','ChamAnim','Animation','None',{'None','Pulse','Breathing'});slider('Chams','Chams','ChamAnimSpeed','Animation Speed',1,.2,5,1)
choice('Chams','Chams','ChamAnimDirection','Direction','Up',{'Up','Down'})
slider('Chams','Chams','ChamRainbowSpeed','Rainbow Speed',10,1,50);slider('Chams','Chams','ChamRainbowSat','Rainbow Saturation %',100,0,100);slider('Chams','Chams','ChamRainbowVal','Rainbow Brightness %',100,0,100)
toggle('Chams','Chams','ChamRim','Rim (approximate)');color('Chams','Chams','ChamRimColor','Rim Color',{255,255,255})
text('Chams','Chams','ChamTexture','Texture File Or rbxassetid','')
toggle('Chams','My weapons','ArmChams','Arm Chams');color('Chams','My weapons','ArmChamColor','Arm Color',{255,120,200})
toggle('Chams','My weapons','GunChams','Gun Chams');color('Chams','My weapons','GunChamColor','Gun Color',{120,200,255})
toggle('Chams','My weapons','KnifeChams','Knife Chams');color('Chams','My weapons','KnifeChamColor','Knife Color',{255,200,120})
choice('Chams','My weapons','LocalChamMaterial','Material','ForceField',{'None','ForceField','Neon','Glass','Metal','Plastic'})
text('Chams','Cham presets','ChamPresetName','Preset Name','');choice('Chams','Cham presets','ChamPresetList','Presets','None',{'None'})
-- World: the visual suite
local SKY_NAMES={'Realistic Sky','Cloudy Day','Mountain Valley','Mirror Clouds','Dark Storm','Rain Sky','Anime Sky','Anime Ocean','Heavenly Clouds','Rainbow Clouds','Violet Dream','Cartoon Sky','Pastel Sky','Pink Sky','Minecraft Sky','Minecraft Night','Blood Sky','Moonlit Night','Starry Night','Space Sky','Earth Orbit','Pink Nebula','Rainbow Galaxy','Clear Blue','Realistic Day','Cumulus','Golden Clouds','Golden Haze','Sunset','Fiery Sunset','Amber Dusk','Classic Dusk','Rose Dusk','Mountain Sunset','Overcast','Storm','Foggy Sea','Whiteout','Night Mountains','Aurora Fjord','Aurora Lake','Aurora Teal','City Night','Neon Dusk'}
local LOOK_NAMES={'Natural','Cinematic','Golden Hour','Dusk','Night','Moonlight','Dark Fog','Blood Moon','Horror','Vivid','Overcast','Noir','Neon','Competitive','Ultra Realism','Golden Valley','Rainy Night','Neon City','Frostbite','Cinematic Film','Silent Fog'}
toggle('World','Look','WorldOn','Lighting Look');choice('World','Look','WorldLook','Look','Cinematic',LOOK_NAMES);slider('World','Look','WorldStrength','Strength %',100,0,100)
toggle('World','Look','WorldLookSky','Use The Look\'s Sky');toggle('World','Look','WorldTimeOn','Set Time Of Day');slider('World','Look','WorldTime','Time Of Day',14,0,24,1)
toggle('World','Look','WorldFogOn','Fog',true);slider('World','Look','WorldFogStart','Fog Start',70,0,1000);slider('World','Look','WorldFogEnd','Fog End',650,50,3000)
toggle('World','Look','WorldShadows','Shadows',true);slider('World','Look','WorldShadowSoft','Shadow Softness',20,0,100)
toggle('World','Sky','SkyOn','Custom Sky');choice('World','Sky','SkyName','Sky','Blood Sky',SKY_NAMES)
toggle('World','Sky','SkyCelestial','Sun And Moon',true);slider('World','Sky','SkyStars','Stars',3000,0,5000)
toggle('World','Weather','WeatherOn','Weather');choice('World','Weather','WeatherKind','Kind','Snow',{'Snow','Rain','Leaves','Blossom','Embers','Ash','Mist','Pollen','Fireflies'})
slider('World','Weather','WeatherAmount','Amount',55,0,100);slider('World','Weather','WeatherWind','Wind',4,0,20);slider('World','Weather','WeatherSpeed','Speed',40,0,100);color('World','Weather','WeatherTint','Tint',{255,255,255})
toggle('World','Map textures','TexOn','Change Map Materials');choice('World','Map textures','TexMaterial','Material','Plastic',{'Plastic','SmoothPlastic','Neon','Glass','Metal','Wood','Marble','Brick','Concrete','Ice','Minecraft'});slider('World','Map textures','TexMcTile','Minecraft Block Size',4,1,16,1)
toggle('World','Map textures','TexRecolor','Tint Map');color('World','Map textures','TexTint','Tint Color',{204,217,255});slider('World','Map textures','TexBlend','Tint Strength %',35,0,100)
toggle('World','Crosshair','CrossOn','Crosshair');choice('World','Crosshair','CrossShape','Shape','Cross',{'Dot','Cross','Circle','T','Gap','Chevron'})
slider('World','Crosshair','CrossSize','Size',10,2,40);slider('World','Crosshair','CrossGap','Gap',4,0,20);slider('World','Crosshair','CrossThickness','Thickness',2,1,6)
color('World','Crosshair','CrossColor','Color',{51,255,140});toggle('World','Crosshair','CrossOutline','Outline',true);toggle('World','Crosshair','CrossReplace','Replace Mouse / Shift Lock Cursor',true);toggle('World','Crosshair','CrossDot','Center Dot',true);toggle('World','Crosshair','CrossDynamic','Grows While Moving',true)
toggle('Killfeed','Feed','KillfeedOn','Killfeed');slider('Killfeed','Feed','KfMax','Max Rows',5,3,10);slider('Killfeed','Feed','KfLife','Show For (s)',6,2,20);slider('Killfeed','Feed','KfSize','Text Size',14,11,20);slider('Killfeed','Feed','KfBg','Background %',62,0,100);toggle('Killfeed','Feed','KfFade','Fade Out',true)
choice('Killfeed','Position','KfCorner','Corner','Top Right',{'Top Right','Top Left','Bottom Right','Bottom Left'});slider('Killfeed','Position','KfX','Offset X',12,0,600);slider('Killfeed','Position','KfY','Offset Y',110,0,600)
toggle('Killfeed','Rows','KfMine','Only Kills I Am In');toggle('Killfeed','Rows','KfHighlight','Outline My Kills',true);color('Killfeed','Rows','KfMineColor','Outline Color',{235,66,66});toggle('Killfeed','Rows','KfUnknown','Show Unknown Killers',true)
toggle('Killfeed','Icons','KillfeedIcons','Weapon Icons',true);toggle('Killfeed','Icons','KfSil','Weapon Silhouettes',true);toggle('Killfeed','Icons','KfCond','Thrown / Air / Wallbang Icons',true)
color('Killfeed','Colors','KfMurderer','Murderer',{255,89,89});color('Killfeed','Colors','KfSheriff','Sheriff And Hero',{89,153,255});color('Killfeed','Colors','KfInnocent','Innocent',{153,242,140})
local HITSOUNDS={'Default','agpa1','agpa2','aimbooster','applepay','bameware','ben','bonk','brotato','click','grenade_jumpthrow','kick','minecraft_bow_ding','minecraft_button','minecraft_egg_throw','minecraft_hit','minecraft_hit_new','minecraft_hit_old','minecraft_xp_gain','money_claim','mouthsound','pop','pubg_pan','quaver','regulus','satisfying_click','spiral_knight','tavern_misc1c','ting','trident_pierce','water_drop','zelda'}
toggle('World','Feedback','HitSoundOn','Hit Sound');choice('World','Feedback','HitSoundName','Hit Sound File','Default',HITSOUNDS);slider('World','Feedback','HitSoundVol','Hit Volume %',60,0,100)
toggle('World','Feedback','KillSoundOn','Kill Sound');choice('World','Feedback','KillSoundName','Kill Sound File','Default',HITSOUNDS);slider('World','Feedback','KillSoundVol','Kill Volume %',80,0,100)
toggle('World','Feedback','KillstreakOn','Killstreak Banner');toggle('World','Feedback','DamageOn','Damage Numbers')
toggle('World','Feedback','CamFxOn','Camera Shake And Punch On Kill')
toggle('World','Rounds','RoundsOn','Round Start And End Banners');choice('World','Rounds','RoundStartAnim','Start','Sweep',{'Sweep','Fade','Zoom','Shatter','None'});choice('World','Rounds','RoundEndAnim','End','Fade',{'Sweep','Fade','Zoom','Shatter','None'})
toggle('World','Rounds','VictoryOn','Victory Screen');choice('World','Rounds','VictoryStyle','Victory Style','Banner',{'Banner','Burst','Minimal'})
toggle('World','Camera','CamFovOn','Custom Field Of View');slider('World','Camera','CamFov','Field Of View',70,30,120,1);toggle('World','Camera','VmOn','Viewmodel Offset');slider('World','Camera','VmX','Viewmodel X',0,-5,5,1);slider('World','Camera','VmY','Viewmodel Y',0,-5,5,1);slider('World','Camera','VmZ','Viewmodel Z',0,-5,5,1);slider('World','Camera','VmFov','Viewmodel FOV',70,30,120)
toggle('World','Camera','CinOn','Cinematic Mode');toggle('World','Camera','CinBars','Letterbox Bars',true);toggle('World','Camera','CinGrain','Film Grain',true)
toggle('World','Camera','PhotoOn','Photo Mode (P)');choice('World','Camera','PhotoFilter','Photo Filter','None',{'None','Noir','Warm','Cold','Vivid','Dream','Horror'})

toggle('Skins','Victory','VictoryPoseOn','Pose When You Win');choice('Skins','Victory','VictoryPose','Pose','Cheer',{'Wave','Point','Cheer','Laugh','Dance','Dance 2','Dance 3','Salute'})
slider('Skins','Victory','VictoryPoseTime','Pose Length (s)',4,2,10)
choice('Skins','Inventory','SkinInvType','Show','All',{'All','Knife','Gun'});choice('Skins','Inventory','SkinRarityFilter','Rarity','Any',{'Any','Godly','Ancient','Legendary','Unique','Rare','Classic','Custom'})
choice('Skins','Inventory','SkinRarity','Rarity For Picked Skin','Custom',{'Custom','Ancient','Godly','Unique','Legendary','Rare'});text('Skins','Inventory','SkinTag','Nametag For Picked Skin','')
text('Skins','Inventory','NewRarityName','New Rarity Name','');color('Skins','Inventory','NewRarityColor','New Rarity Color',{255,120,255})
-- Skins: extras on top of the skin changer
text('Skins','Browse','SkinSearch','Search Skins','');choice('Skins','Browse','SkinPick','Skin','None',{'None'})
toggle('Skins','Browse','SkinFavOnly','Favourites Only')
toggle('Skins','Loadouts','SkinLoadouts','Skin Per Role');choice('Skins','Loadouts','LoadoutRole','Edit Role','Innocent',{'Innocent','Sheriff','Murderer','Hero'})
text('Skins','Loadouts','LoadoutKnife','Knife For This Role','Real');text('Skins','Loadouts','LoadoutGun','Gun For This Role','Real')
toggle('Skins','Loadouts','SkinRandom','Random Skins Each Round')
toggle('Skins','Effects','TrailOn','Knife Trail');color('Skins','Effects','TrailColor','Trail Color',{255,80,200});slider('Skins','Effects','TrailLife','Trail Life (ds)',3,1,10);slider('Skins','Effects','TrailWidth','Trail Width',3,1,10)
toggle('Skins','Effects','CharmOn','Weapon Charm');choice('Skins','Effects','CharmShape','Charm Shape','Ball',{'Ball','Block','Cylinder'});color('Skins','Effects','CharmColor','Charm Color',{255,220,80})
slider('Skins','Effects','CharmX','Charm X',0,-3,3,1);slider('Skins','Effects','CharmY','Charm Y',-1,-3,3,1);slider('Skins','Effects','CharmZ','Charm Z',0,-3,3,1)
toggle('Skins','Animation','InspectNow','Inspect (bind a key)');toggle('Skins','Animation','AnimPackOn','Replace Walk And Idle');text('Skins','Animation','AnimIdle','Idle Animation Id','');text('Skins','Animation','AnimWalk','Walk Animation Id','');text('Skins','Animation','AnimRun','Run Animation Id','')
text('Skins','Animation','EmoteId','Emote Animation Id','');text('Skins','Animation','InspectId','Inspect Animation Id','')
toggle('Skins','Sounds','WeaponSoundOn','Custom Weapon Sound');text('Skins','Sounds','WeaponSoundId','Sound File Or rbxassetid','');slider('Skins','Sounds','WeaponSoundVol','Volume %',80,0,100)
toggle('Skins','Pets','PetOn','Pet Skin (needs a pet)')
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
 Chams='Highlights the whole character.',ChamsThrough='Shows the flat highlight through walls. Material, gradient and visible/hidden chams always show through walls.',ChamAlpha='Fill opacity, in percent.',ChamOutline='Thin outline on the highlight.',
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

local more={
 StyleRole='Which role the controls below edit. All Roles changes every role at once.',StyleElement='Which part of the ESP the controls below edit.',
 StyleShow='Shows or hides this element for this role. It starts out following the main switch for it.',StyleColor='Color of this element. Starts as the role color.',
 StyleColor2='Second color, used by the Gradient box.',StyleTransparency='0 is solid, 100 is invisible.',StyleOutline='Dark outline behind this element.',
 StyleOutlineTransparency='0 is solid, 100 is invisible.',StyleThickness='Line width in pixels.',StyleOutlineThickness='Width of the outline behind lines.',
 StyleFill='Fills the box.',StyleFillTransparency='0 is solid, 100 is invisible.',
 StyleBoxStyle='Corners and Full are cheap. Rounded uses 16 lines and Gradient uses four per segment, each with an outline, so they cost more.',
 StyleCornerLength='Share of the smaller side. At 50 the corners meet and the box is whole.',StyleSegments='Pieces per side of a Gradient box. Every piece is a line, so higher costs more.',
 StyleFont='Drawing fonts are a small fixed set.',StyleSize='Text size in pixels. Fixed unless Scale Text With Distance is on.',
 StyleShadow='A darker copy of the text drawn behind it.',StyleBg='A filled rectangle behind the text.',StyleBgPad='Space between the text and the rectangle edge.',
 StyleSlot='Above and Below stack over and under the box; Left and Right stack beside it. Anchor puts the element on a point of the box plus the offsets below.',
 StyleOrder='Position in its stack. 1 is next to the box.',StyleAnchor='Point of the box the element is attached to (used by Place: Anchor).',
 StyleDX='Pixels right of the anchor.',StyleDY='Pixels below the anchor.',
 EspGapAbove='Space between the box and the stack above it.',EspGapBelow='Space between the box and the stack below it.',EspGapSide='Space beside the box.',
 InspectNow='Plays the Inspect animation. Bind a key to it with the key chip.',EspSeparate='Moves overlapping name and role text of different players apart.',TextScaled='Text shrinks with distance, between the two sizes below.',
 TextMin='Smallest scaled text.',TextMax='Largest scaled text.',EspFade='How quickly players fade in and out. 0 turns fading off.',
 EspSelf='Draws your own ESP (box, name, skeleton...) too. Uses the Local role style in the Style tab.',ChamSelf='Chams on your own character, with the material and colors set in this tab. Works without Chams or Self ESP on. In first person only the parts you can see are drawn.',BoxAccessories='Counts hats in the box size. Tools are never counted.',
 PresetName='Name for the preset to save. Presets are plain files in MM2Hub/esp_presets; nothing is uploaded.',PresetList='Saved ESP presets.',
 ChamVisCheck='Parts you can see get the visible color and parts behind walls get the hidden color. Each part is checked with a ray that ignores that player\'s own hair, clothes and items. Draws a copy of the body over the screen, so the material below applies too.',ChamVisColor='Color of the parts in view.',ChamHiddenColor='Color of the parts behind walls.',ChamMaterial='Writes this material onto the target\'s parts and puts the original back afterwards. Texture needs a file or asset below.',
 ChamColorMode='Role uses the role color. Gradient runs down the body. Rainbow cycles.',ChamGradStops='Two or three colors. A preset file holds more.',
 ChamAnim='Pulse follows a sine wave. Breathing is slower and rests at both ends.',ChamAnimSpeed='Cycles per second.',ChamAnimDirection='Which way gradients and textures scroll.',
 ChamRainbowSpeed='Hue cycles per 10 seconds.',ChamRim='A second outline-only highlight in the rim color. This is an approximation; Roblox has no real rim light.',
 ChamTexture='A file in your executor workspace (png or jpg), or rbxassetid://. Only read from your machine.',
 ChamOutline='Thin outline on the highlight. It is the engine\'s own outline and cannot be smoothed.',
 ArmChams='Colors your own arms.',GunChams='Colors your own gun.',KnifeChams='Colors your own knife.',LocalChamMaterial='Material for your arms, gun and knife.',
 ChamPresetName='Name for the cham preset to save.',ChamPresetList='Saved cham presets.',
 WorldOn='Applies a lighting look.',WorldLook='Hand-tuned lighting look.',WorldStrength='How much of the look is applied.',WorldLookSky='Each look names a sky it was tuned with. On: the look switches the sky to that one and keeps it there, so the Custom Sky controls are overridden while a look is on. Off: the Custom Sky switch and list decide.',SkyOn='Replaces the sky.',SkyName='Skybox to show.',
 WeatherOn='Draws weather around you. Only you see it.',TexMaterial='Material the map is changed to. Minecraft tiles block textures instead: each part gets the block named like its own material (Brick gets bricks, Grass gets grass, Wood gets planks...) and plain plastic gets the block nearest its color. Needs Change Map Materials on.',TexMcTile='How many studs one Minecraft block texture covers. Smaller is finer.',TexOn='Changes the material of the map. Heavy on big maps.',CrossOn='Draws a crosshair.',KfMax='How many kills show at once.',KfLife='How long a kill stays on screen.',KfSize='Size of the names.',KfBg='How solid the dark row behind a kill is.',KfFade='Rows fade out at the end instead of vanishing.',KfCorner='Which corner of the screen the feed sits in. Newest kills are always at the bottom of the feed.',KfX='Distance from the screen edge, sideways.',KfY='Distance from the screen edge, up or down.',KfMine='Only show kills you are in: yours, and the one that killed you.',KfHighlight='A colored outline on rows you are in.',KfMineColor='The outline color.',KfUnknown='Rows where the killer could not be found show a skull and the victim. Off hides them.',KillfeedIcons='The weapon icon between the names.',KfSil='Every weapon shows its own flat silhouette, made from the game\'s item pictures. Off shows the default knife or gun silhouette for everything.',KfCond='Small icons for thrown knives, kills in the air and shots through walls.',KfMurderer='Murderer name color.',KfSheriff='Sheriff and Hero name color.',KfInnocent='Innocent name color.',HitSoundName='Which sound plays on a hit: the game default or one of the collected hitsounds. It downloads once, then plays from a local copy. Use Preview to hear it.',KillSoundName='Which sound plays on a kill.',KillfeedOn='A CS:GO style feed at the top right: killer, weapon icon, small icons for thrown, airborne and wallbang kills, victim, with a red outline on kills you are in. Killers are found from the round roles; deaths outside a round are ignored. Every weapon shows a flat silhouette of its own.',KillfeedIcons='The weapon icon between the names.',Blink='Holds your position on the server while you keep moving on your screen; turn it off to send it all at once. Only what you send is held, so you still see everyone move. Needs a key bind or this switch.',BlinkMethod='Sender rate slows how often your position is sent; Bandwidth limit caps what you send; Both does both. If other players still see you moving, try another method. The effect can only be confirmed from another account.',BlinkMax='It lets go by itself after this long, because a position held too long can get you corrected or kicked.',BlinkGhost='A marker where the server last saw you.',AnimTarget='The color option to animate: any color in the menu. Its animation shows below.',AnimMode='Off keeps the color you picked. Rainbow cycles through every hue. Pulse fades the color you picked up and down. Pick the color again later to change or stop it.',AnimSpeed='How fast it cycles. 1 is about a minute a cycle, 100 about two a second.',BoxColorMode='Role colors: each box takes its role color (Murderer, Sheriff...). Custom: every box uses the color below. This replaces any box color set in the Style tab.',BoxColor='The color every box uses when Box Color is Custom.',CrossReplace='Hides the mouse arrow and the shift lock reticle and puts the crosshair where the mouse is (the center while shift lock or first person holds it there).',
 HitSoundOn='Plays a sound on a hit.',KillSoundOn='Plays a sound on a kill.',
 KillstreakOn='Counts your kills on this client and announces streaks.',DamageOn='Shows health changes. MM2 kills in one hit, so this rarely fires.',
 CamFxOn='Shakes the camera on a kill.',CamFovOn='Overrides the camera field of view with the slider below. Off: the game decides.',CamFov='Camera field of view in degrees (Roblox default is 70).',RoundsOn='Banners at round start and end.',VictoryOn='Victory screen.',VmOn='Offsets the first-person view.',CinOn='Letterbox bars and a tighter field of view.',
 PhotoOn='Free camera. P toggles it.',
 SkinSearch='Filters the skin list by name.',SkinPick='Equips the chosen skin. The list shows up to 80 matches: use the search, type and rarity filters to narrow it. Only skins the game itself lists can be equipped.',SkinFavOnly='Shows only favourites.',
 SkinLoadouts='Switches skins when your role changes.',SkinRandom='Picks a random skin at the start of each round (a role change after a lobby counts as a round start).',
 TrailOn='A trail behind your knife. Only you see it.',CharmOn='A small part on your weapon handle.',
 AnimPackOn='Replaces your walk, run and idle animations. Only you see them.',EmoteId='Animation id to play locally. Others cannot see it.',InspectId='Animation id played by the Inspect key.',
 WeaponSoundOn='Replaces weapon sounds on your tools. Only you hear it.',PetOn='Not available: no pet model has been found on this client.',
}
for k,v in pairs(more)do hints[k]=v end

more2={
 VictoryPoseOn='Plays a pose when a round ends and you were still alive. Only checked as: alive at the last reading before the round ended.',VictoryPose='Standard Roblox emote animations that load on this client.',
 VictoryPoseTime='How long the pose plays.',SkinInvType='Which skins the inventory panel lists.',SkinRarity='Rarity label for the skin picked in the list above. Shown in the inventory panel, the preview and, while the skin changer runs, on the held tool.',
 SkinTag='A line of text shown under the skin in the inventory panel and preview.',NewRarityName='Type a name, pick a color, then press Add Rarity.',NewRarityColor='Color of the new rarity.',
}
for k,v in pairs(more2)do hints[k]=v end
for _,r in ipairs(C.rows)do r.help=hints[r.key]end
local map={};for _,r in ipairs(C.rows)do map[r.key]=r end;C.byKey=map
function C.valid(key,value)
 local r=map[key];if not r then return false end
 if r.kind=='toggle'then return type(value)=='boolean' end
 if r.kind=='slider'then return type(value)=='number'and value==value and value>=r.min and value<=r.max end
 if r.kind=='dropdown'then return table.find(r.values,value)~=nil end
 if r.kind=='color'then return typeof(value)=='Color3'end
 if r.kind=='text'then return type(value)=='string'and #value<=200 end
 return false
end
function C.values()
 local out={};for _,r in ipairs(C.rows)do out[r.key]=r.kind=='color'and Color3.fromRGB(table.unpack(r.default))or r.default end;return out
end
return C
