--[[
	Visual Suite  --  Roblox / Murder Mystery 2
	=============================================================================

	Fifteen features in one file, driven by one CONFIG table, with no dependency
	on any menu library. Load it, call Visuals.init(), change CONFIG, done.

	    local Visuals = loadstring(readfile("visuals.luau"))()
	    Visuals.init()
	    Visuals.look("Cinematic")       -- lighting preset
	    Visuals.sky("Blood Sky")        -- skybox
	    Visuals.weather("Snow", 60)     -- weather
	    Visuals.photo(true)             -- photo mode
	    Visuals.unload()

	Every feature is independent. Turning one off never touches another, and
	unload() restores everything it changed.

	WHAT CAME FROM WHERE
	-----------------------------------------------------------------------
	The 22 skyboxes (with their real face asset ids) and the 22 lighting looks
	are ported data -- hundreds of hand-tuned values that would be pointless to
	invent. Everything else here is written from scratch, because the source had
	no killfeed, killstreak, damage numbers, viewmodel editor, round animations,
	victory screen, photo mode or freecam at all, and its crosshair was a mouse
	cursor picker rather than a game crosshair.

	TWO HONEST NOTES ABOUT MM2
	-----------------------------------------------------------------------
	* Damage numbers: MM2 kills in one hit, so there is no damage to display in
	  normal play. This hooks Humanoid.HealthChanged and shows whatever change
	  occurs, which is correct but will rarely fire in a normal round.
	* Killstreaks: MM2 has no streak system. This counts kills locally, client
	  side, and announces them. It is a cosmetic overlay, not a game mechanic.

	Everything here is client side and cosmetic. None of it is sent to the
	server and none of it changes what other players see.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer
local Camera = Workspace.CurrentCamera
local color = Color3.new

-- =========================================================================
-- CONFIG -- the whole surface area. Change these at runtime; most apply live.
-- =========================================================================
local CONFIG = {
	world = {
		on = false,
		look = "Cinematic",     -- name from LOOKS below
		strength = 1,           -- 0..1 blend of the look's intensity
		timeOn = false, time = 14,
		fogOn = true, fogStart = 70, fogEnd = 650,
		shadows = true, shadowSoftness = 0.2,
		-- each look names a sky that was tuned with it; false keeps your own
		applyLookSky = true,
	},
	sky = { on = false, name = "Blood Sky", celestial = true, stars = 3000 },
	weather = {
		on = false,
		kind = "Snow",          -- Snow Rain Leaves Blossom Embers Ash Mist Pollen Fireflies
		amount = 55, wind = 4, speed = 40,
		tint = color(1, 1, 1),
	},
	textures = {
		on = false,
		material = "Plastic",   -- applied to every unanchored-safe BasePart
		recolor = false, tint = color(0.8, 0.85, 1), blend = 0.35,
		mcTile = 4,   -- Minecraft material: studs per block texture
	},
	crosshair = {
		on = false, replaceCursor = true, shape = "Cross",  -- Dot Cross Circle T Gap Chevron
		size = 10, gap = 4, thickness = 2,
		colour = color(0.2, 1, 0.55), outline = true, dot = true,
		dynamic = true,         -- expands while moving
	},
	sounds = {
		hitOn = false, hitId = "rbxassetid://6732690176", hitVolume = 0.6, hitPitch = 1,
		killOn = false, killId = "rbxassetid://9120658649", killVolume = 0.8, killPitch = 1,
		-- a local file works too: sounds.killFile = "mysound.mp3" next to the script
		hitFile = nil, killFile = nil,
		hitName = "Default", killName = "Default",   -- a file from sounds/hitsounds, by name
	},
	killfeed = {
		on = false, max = 5, life = 6,
		size = 14, fadeOut = true, bg = 0.62,            -- text size, fade near the end, row background opacity
		corner = "Top Right", offsetX = 12, offsetY = 110,
		mineOnly = false, highlight = true, mineColour = color(0.92, 0.26, 0.26),
		unknown = true,                                  -- rows whose killer could not be found (skull and victim)
		showIcons = true, silhouettes = true, conditions = true,
		murdererColour = color(1, 0.35, 0.35),
		sheriffColour = color(0.35, 0.6, 1),
		innocentColour = color(0.6, 0.95, 0.55),
	},
	killstreak = {
		on = false,
		announce = true, sound = true,
		tiers = { [2] = "DOUBLE", [3] = "TRIPLE", [4] = "RAMPAGE", [5] = "UNSTOPPABLE", [7] = "GODLIKE" },
		holdFor = 1.8,
	},
	damage = {
		on = false, life = 0.9, rise = 3, spread = 1.5,
		size = 20, critSize = 28, critAt = 50,
		colour = color(1, 0.92, 0.4), critColour = color(1, 0.45, 0.3),
	},
	viewmodel = {
		on = false,
		x = 0, y = 0, z = 0,
		pitch = 0, yaw = 0, roll = 0,
		fov = 70, scale = 1,
		sway = 0.08, bob = 0.04,
	},
	fov = { on = false, value = 70 },
	camera = {
		on = false,
		shakeOnKill = true, shakeAmount = 0.6,
		fovPunch = true, punchAmount = 4,
		smoothing = 0,          -- 0 = off, up to ~0.9 for heavy smoothing
	},
	rounds = {
		on = false,
		startAnim = "Sweep",    -- Sweep Fade Zoom Shatter None
		endAnim = "Fade",
		duration = 1.4,
		showRoleCard = true,
	},
	victory = {
		on = false,
		style = "Banner",       -- Banner Burst Minimal
		duration = 3.5,
		confetti = true,
	},
	cinematic = {
		on = false,
		bars = true, barSize = 0.12,
		hideUi = true, hideNames = true,
		fov = 55, smoothing = 0.82,
		grain = true, grainAmount = 0.06,
	},
	photo = {
		on = false,
		speed = 60, fastSpeed = 160, sensitivity = 0.3,
		filter = "None",        -- None Noir Warm Cold Vivid Dream Horror
		dof = true, focus = 40, blur = 0,
		hideCharacter = false, hideUi = true,
		key = Enum.KeyCode.P,
	},
}

-- =========================================================================
-- DATA -- ported. 22 skyboxes with their real face asset ids, and 22
-- lighting looks. These values are hand-tuned; they are the one part of
-- this file worth keeping verbatim.
-- =========================================================================
local SKIES = {
	{name = "Realistic Sky", key = "realsky", faces = {18603249071, 18603241716, 18603244510, 18603245276, 18603246382, 18603261859}, celestial = true, stars = 5000},
	{name = "Cloudy Day", key = "cloudyday", faces = {679786546, 680029379, 679786832, 679786679, 679786411, 679787023}, celestial = true, stars = 3000},
	{name = "Mountain Valley", key = "valley", faces = {324014980, 324015477, 324014995, 324014679, 324015013, 324015409}, celestial = true, stars = 3000},
	{name = "Mirror Clouds", key = "mirror", faces = {150335574, 150335585, 150335628, 150335620, 150335610, 150335642}, celestial = true, stars = 1334},
	{name = "Dark Storm", key = "darkstorm", faces = {5098786959, 5098787359, 5098787913, 5098788567, 5098789278, 5098789770}, celestial = true, stars = 0},
	{name = "Rain Sky", key = "rainsky", faces = {4495864450, 4495864887, 4495865458, 4495866035, 4495866584, 4495867486}, celestial = true, stars = 3000},
	{name = "Anime Sky", key = "animesky", faces = {15983968922, 15983966825, 15983965025, 15983967420, 15983966246, 15983964246}, celestial = true, stars = 3000},
	{name = "Anime Ocean", key = "animeocean", faces = {18351376859, 18351374919, 18351376800, 18351376469, 18351376457, 18351377189}, celestial = true, stars = 3000},
	{name = "Heavenly Clouds", key = "heavensky", faces = {81858382098344, 138472117789684, 95687237979398, 84924000207295, 99961685452126, 104038404823203}, celestial = false, stars = 5000},
	{name = "Rainbow Clouds", key = "rainbow", faces = {16573631102, 16573631950, 16573632795, 16573633258, 16573633908, 16573634370}, celestial = true, stars = 3000},
	{name = "Violet Dream", key = "violet", faces = {570557514, 570557775, 570557559, 570557620, 570557672, 570557727}, celestial = false, stars = 3000},
	{name = "Cartoon Sky", key = "cartoon", faces = {5333954202, 5333944933, 5333954202, 5333954202, 5333954202, 5333943668}, celestial = true, stars = 3000},
	{name = "Pastel Sky", key = "pastel", faces = {566605702, 566605472, 566605507, 566605542, 566605588, 566605643}, celestial = false, stars = 3000},
	{name = "Pink Sky", key = "pinksky", faces = {271042516, 271077243, 271042556, 271042310, 271042467, 271077958}, celestial = false, stars = 1334},
	-- drawn by tools/make_minecraft_sky.py; faces and sun/moon are fetched from the repo (see Assets)
	{name = "Minecraft Sky", key = "mcsky", mc = "day", celestial = true, stars = 0},
	{name = "Minecraft Night", key = "mcnight", mc = "night", celestial = true, stars = 3000},
	{name = "Blood Sky", key = "blood", faces = {108929045660200, 78646480540009, 90546017435179, 109838453114563, 94190734796082, 126944775797063}, celestial = false, stars = 3000},
	{name = "Moonlit Night", key = "moonlit", faces = {6285719338, 6285721078, 6285722964, 6285724682, 6285726335, 6285730635}, celestial = false, stars = 3000},
	{name = "Starry Night", key = "starry", faces = {154185004, 154184960, 154185021, 154184943, 154184972, 154185031}, celestial = false, stars = 0},
	{name = "Space Sky", key = "spacesky", faces = {16262356578, 16262358026, 16262360469, 16262362003, 16262363873, 16262366016}, celestial = false, stars = 3000},
	{name = "Earth Orbit", key = "orbit", faces = {166509999, 166510057, 166510116, 166510092, 166510131, 166510114}, celestial = true, stars = 0},
	{name = "Pink Nebula", key = "nebula", faces = {13581437029, 13581439832, 13581447312, 13581443463, 13581452875, 13581450222}, celestial = true, stars = 3000},
	{name = "Rainbow Galaxy", key = "galaxy", faces = {3192404459, 3192404459, 3192404459, 3192404459, 3192404459, 3192404459}, celestial = false, stars = 3000},
	{name = "Clear Blue", key = "clear", faces = {591058823, 591059876, 591058104, 591057861, 591057625, 591059642}, celestial = true, stars = 3000},
	{name = "Realistic Day", key = "realday", faces = {144933338, 144931530, 144933262, 144933244, 144933299, 144931564}, celestial = true, stars = 1500},
	{name = "Cumulus", key = "cumulus", faces = {225469345, 225469349, 225469359, 225469364, 225469372, 225469380}, celestial = false, stars = 0},
	{name = "Golden Clouds", key = "golden", faces = {252760981, 252763035, 252761439, 252760980, 252760986, 252762652}, celestial = true, stars = 3000},
	{name = "Golden Haze", key = "haze", faces = {600830446, 600831635, 600832720, 600886090, 600833862, 600835177}, celestial = true, stars = 3000},
	{name = "Sunset", key = "sunset", faces = {169210090, 169210108, 169210121, 169210133, 169210143, 169210149}, celestial = true, stars = 1000},
	{name = "Fiery Sunset", key = "fiery", faces = {458016711, 458016826, 458016532, 458016655, 458016782, 458016792}, celestial = true, stars = 3000},
	{name = "Amber Dusk", key = "amber", faces = {541743453, 541743443, 541743446, 541743436, 541743435, 541743441}, celestial = true, stars = 3000},
	{name = "Classic Dusk", key = "dusk", faces = {15502525195, 15502522797, 15502524520, 15502522129, 15502523711, 15502526102}, celestial = false, stars = 0},
	{name = "Rose Dusk", key = "rose", faces = {323494035, 323494368, 323494130, 323494252, 323494067, 323493360}, celestial = false, stars = 0},
	{name = "Mountain Sunset", key = "canyon", faces = {248158002, 248157859, 248158032, 248157792, 248157954, 248158064}, celestial = false, stars = 0},
	{name = "Overcast", key = "overcast", faces = {15063412549, 15063341496, 15063442046, 15063367382, 15063435355, 15063353447}, celestial = true, stars = 3000},
	{name = "Storm", key = "storm", faces = {3030637176, 3030631606, 3030636397, 3030637524, 3030637746, 3030631241}, celestial = false, stars = 0},
	{name = "Foggy Sea", key = "fog", faces = {15876597103, 15876592775, 15876640231, 15876638420, 15876595486, 15876639348}, celestial = false, stars = 0},
	{name = "Whiteout", key = "whiteout", faces = {16653221738, 16653222701, 16653224051, 16653225849, 16653227200, 16653228333}, celestial = false, stars = 0},
	{name = "Night Mountains", key = "mountains", faces = {12064107, 12064152, 12064121, 12063984, 12064115, 12064131}, celestial = false, stars = 0},
	{name = "Aurora Fjord", key = "aurora1", faces = {1189339378, 1189340601, 1189339741, 1189339550, 1189339155, 1189340203}, celestial = false, stars = 0},
	{name = "Aurora Lake", key = "aurora2", faces = {340908398, 340908450, 340908468, 340908504, 340908530, 340908586}, celestial = false, stars = 0},
	{name = "Aurora Teal", key = "aurora3", faces = {16207153240, 16207154905, 16207157300, 16207158867, 16207160340, 16207163444}, celestial = false, stars = 0},
	{name = "City Night", key = "city", faces = {9758787043, 9758786250, 9758784754, 9758785370, 9758783070, 9758783885}, celestial = false, stars = 0},
	{name = "Neon Dusk", key = "neon", faces = {5084575798, 5084575916, 5103949679, 5103948542, 5103948784, 5084576400}, celestial = true, stars = 3000},
}

local LOOKS = {
	{name = "Natural", sky = "realday", v = {ambientScale = 0.7, ambientTint = color(0.96,1,1.06), brightScale = 1.12, contrast = 0.13, saturation = 0.1, tint = color(1,0.9804,0.9569), fogColour = color(0.5882,0.6667,0.7529), fogStart = 140, fogEnd = 1100, fogOn = true, bloomOn = true, bloomIntensity = 0.2, bloomSize = 22, bloomThreshold = 1.4, raysOn = true, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.18, sky = "realday"}},
	{name = "Cinematic", sky = "haze", v = {ambientScale = 0.52, ambientTint = color(0.86,0.98,1.16), brightScale = 1.15, contrast = 0.22, saturation = 0.04, tint = color(1,0.9412,0.8706), fogColour = color(0.2039,0.2902,0.3451), fogStart = 70, fogEnd = 650, fogOn = true, bloomOn = true, bloomIntensity = 0.28, bloomSize = 24, bloomThreshold = 1.3, raysOn = true, raysIntensity = 0.07, raysSpread = 0.7, shadowSoftness = 0.14, time = 15.6, timeOn = true, vignette = 24, vignetteOn = true, sky = "haze"}},
	{name = "Golden Hour", sky = "golden", v = {ambientScale = 0.6, ambientTint = color(1.12,0.96,0.82), brightScale = 1.12, contrast = 0.16, saturation = 0.14, tint = color(1,0.9098,0.8), fogColour = color(0.5882,0.3765,0.251), fogStart = 60, fogEnd = 600, fogOn = true, bloomOn = true, bloomIntensity = 0.32, bloomSize = 26, bloomThreshold = 1.2, raysOn = true, raysIntensity = 0.12, raysSpread = 0.85, shadowSoftness = 0.15, time = 17, timeOn = true, vignette = 18, vignetteOn = true, sky = "golden"}},
	{name = "Dusk", sky = "dusk", v = {ambientScale = 0.48, ambientTint = color(1.1,0.86,1.08), brightScale = 1.05, contrast = 0.18, saturation = 0.12, tint = color(1,0.8706,0.8392), fogColour = color(0.251,0.1569,0.2902), fogStart = 40, fogEnd = 480, fogOn = true, bloomOn = true, bloomIntensity = 0.38, bloomSize = 28, bloomThreshold = 1.15, raysOn = true, raysIntensity = 0.09, raysSpread = 0.8, shadowSoftness = 0.18, time = 18.2, timeOn = true, vignette = 24, vignetteOn = true, sky = "dusk"}},
	{name = "Night", sky = "mountains", v = {ambientScale = 0.6, ambientTint = color(0.74,0.88,1.3), brightScale = 1.05, contrast = 0.18, saturation = -0.04, tint = color(0.8471,0.8941,1), fogColour = color(0.0863,0.1176,0.2039), fogStart = 45, fogEnd = 420, fogOn = true, bloomOn = true, bloomIntensity = 0.5, bloomSize = 28, bloomThreshold = 1.05, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.25, exposure = 0.16, exposureOn = true, time = 0.4, timeOn = true, vignette = 28, vignetteOn = true, stars = 5000, celestial = true, sky = "mountains"}},
	{name = "Moonlight", sky = "aurora1", v = {ambientScale = 0.62, ambientTint = color(0.8,0.92,1.25), brightScale = 1.2, contrast = 0.15, saturation = -0.02, tint = color(0.8784,0.9098,1), fogColour = color(0.1569,0.2118,0.3373), fogStart = 80, fogEnd = 700, fogOn = true, bloomOn = true, bloomIntensity = 0.45, bloomSize = 28, bloomThreshold = 1.1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.22, exposure = 0.12, exposureOn = true, time = 23, timeOn = true, vignette = 22, vignetteOn = true, stars = 5000, celestial = true, sky = "aurora1"}},
	{name = "Dark Fog", sky = "fog", v = {ambientScale = 0.56, ambientTint = color(0.8,0.9,1.15), brightScale = 1, contrast = 0.2, saturation = -0.15, tint = color(0.8627,0.8863,0.9333), fogColour = color(0.1333,0.1569,0.2118), fogStart = 10, fogEnd = 230, fogOn = true, bloomOn = true, bloomIntensity = 0.6, bloomSize = 30, bloomThreshold = 1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.35, exposure = 0.05, exposureOn = true, time = 2, timeOn = true, vignette = 34, vignetteOn = true, stars = 2000, celestial = true, sky = "fog"}},
	{name = "Blood Moon", sky = "fiery", v = {ambientScale = 0.5, ambientTint = color(1.35,0.6,0.6), brightScale = 1.1, contrast = 0.24, saturation = 0.08, tint = color(1,0.8078,0.7843), fogColour = color(0.1804,0.0314,0.0471), fogStart = 30, fogEnd = 330, fogOn = true, bloomOn = true, bloomIntensity = 0.55, bloomSize = 30, bloomThreshold = 1.05, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.25, exposure = 0.1, exposureOn = true, time = 0, timeOn = true, vignette = 34, vignetteOn = true, stars = 2500, celestial = true, sky = "fiery"}},
	{name = "Horror", sky = "storm", v = {ambientScale = 0.48, ambientTint = color(0.8,0.95,0.82), brightScale = 1, contrast = 0.28, saturation = -0.4, tint = color(0.8392,0.8863,0.8078), fogColour = color(0.0863,0.1098,0.0863), fogStart = 8, fogEnd = 190, fogOn = true, bloomOn = true, bloomIntensity = 0.4, bloomSize = 24, bloomThreshold = 1.1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.3, exposure = 0.08, exposureOn = true, time = 1, timeOn = true, vignette = 46, vignetteOn = true, stars = 0, celestial = true, sky = "storm"}},
	{name = "Vivid", sky = "cumulus", v = {ambientScale = 0.72, ambientTint = color(1,1,1), brightScale = 1.1, contrast = 0.16, saturation = 0.32, tint = color(1,0.9882,0.9804), fogColour = color(0.549,0.6863,0.8431), fogStart = 160, fogEnd = 1200, fogOn = true, bloomOn = true, bloomIntensity = 0.24, bloomSize = 20, bloomThreshold = 1.35, raysOn = true, raysIntensity = 0.05, raysSpread = 0.65, shadowSoftness = 0.14, sky = "cumulus"}},
	{name = "Overcast", sky = "overcast", v = {ambientScale = 0.66, ambientTint = color(0.94,0.98,1.06), brightScale = 0.95, contrast = 0.1, saturation = -0.18, tint = color(0.9098,0.9333,0.9647), fogColour = color(0.4627,0.4941,0.5412), fogStart = 25, fogEnd = 360, fogOn = true, bloomOn = true, bloomIntensity = 0.1, bloomSize = 22, bloomThreshold = 1.5, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.55, vignette = 14, vignetteOn = true, sky = "overcast"}},
	{name = "Noir", sky = "overcast", v = {ambientScale = 0.5, ambientTint = color(1,1,1), brightScale = 1.1, contrast = 0.36, saturation = -1, tint = color(0.9412,0.9412,0.9647), fogColour = color(0.0941,0.0941,0.1098), fogStart = 30, fogEnd = 320, fogOn = true, bloomOn = true, bloomIntensity = 0.25, bloomSize = 22, bloomThreshold = 1.3, raysOn = true, raysIntensity = 0.05, raysSpread = 0.65, shadowSoftness = 0.12, vignette = 40, vignetteOn = true, sky = "overcast"}},
	{name = "Neon", sky = "neon", v = {ambientScale = 0.55, ambientTint = color(1.1,0.82,1.25), brightScale = 1.25, contrast = 0.2, saturation = 0.26, tint = color(0.9647,0.902,1), fogColour = color(0.1569,0.0549,0.2275), fogStart = 30, fogEnd = 320, fogOn = true, bloomOn = true, bloomIntensity = 0.7, bloomSize = 34, bloomThreshold = 1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.22, exposure = 0.15, exposureOn = true, time = 21, timeOn = true, vignette = 22, vignetteOn = true, stars = 3000, celestial = true, sky = "neon"}},
	{name = "Competitive", sky = "clear", v = {ambientScale = 0.92, ambientTint = color(1,1,1), brightScale = 1.04, contrast = 0.15, saturation = 0.1, tint = color(0.9804,0.9882,1), bloomOn = true, bloomIntensity = 0.1, bloomSize = 16, bloomThreshold = 1.8, raysOn = true, raysIntensity = 0.02, raysSpread = 0.5, shadowSoftness = 0.05, sky = "clear"}},
	{name = "Ultra Realism", sky = "realday", v = {ambientScale = 0.68, ambientTint = color(0.97,1,1.05), brightScale = 1.14, contrast = 0.15, saturation = 0.1, tint = color(1,0.9804,0.9569), fogColour = color(0.5882,0.6745,0.7765), fogStart = 160, fogEnd = 1300, fogOn = true, bloomOn = true, bloomIntensity = 0.22, bloomSize = 22, bloomThreshold = 1.35, raysOn = true, raysIntensity = 0.05, raysSpread = 0.65, shadowSoftness = 0.1, time = 14.2, timeOn = true, sky = "realday"}},
	{name = "Golden Valley", sky = "golden", v = {ambientScale = 0.6, ambientTint = color(1.12,0.96,0.82), brightScale = 1.12, contrast = 0.17, saturation = 0.16, tint = color(1,0.9098,0.8), fogColour = color(0.5882,0.3843,0.2588), fogStart = 70, fogEnd = 650, fogOn = true, bloomOn = true, bloomIntensity = 0.34, bloomSize = 26, bloomThreshold = 1.2, raysOn = true, raysIntensity = 0.15, raysSpread = 0.85, shadowSoftness = 0.14, time = 17.2, timeOn = true, vignette = 18, vignetteOn = true, sky = "golden"}},
	{name = "Rainy Night", sky = "storm", v = {ambientScale = 0.8, ambientTint = color(0.78,0.9,1.25), brightScale = 1.15, contrast = 0.2, saturation = 0.02, tint = color(0.8392,0.8863,1), fogColour = color(0.1804,0.2275,0.3294), fogStart = 50, fogEnd = 560, fogOn = true, bloomOn = true, bloomIntensity = 0.6, bloomSize = 30, bloomThreshold = 1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.22, exposure = 0.34, exposureOn = true, time = 23.5, timeOn = true, vignette = 26, vignetteOn = true, stars = 1500, celestial = true, sky = "storm"}},
	{name = "Neon City", sky = "neon", v = {ambientScale = 0.8, ambientTint = color(1.1,0.82,1.25), brightScale = 1.3, contrast = 0.2, saturation = 0.28, tint = color(0.9647,0.902,1), fogColour = color(0.251,0.102,0.3529), fogStart = 40, fogEnd = 500, fogOn = true, bloomOn = true, bloomIntensity = 0.8, bloomSize = 34, bloomThreshold = 0.95, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.2, exposure = 0.32, exposureOn = true, time = 21, timeOn = true, vignette = 22, vignetteOn = true, stars = 3000, celestial = true, sky = "neon"}},
	{name = "Frostbite", sky = "aurora1", v = {ambientScale = 0.84, ambientTint = color(0.86,0.95,1.22), brightScale = 1.25, contrast = 0.16, saturation = -0.12, tint = color(0.8824,0.9216,1), fogColour = color(0.3765,0.4392,0.5647), fogStart = 80, fogEnd = 700, fogOn = true, bloomOn = true, bloomIntensity = 0.42, bloomSize = 28, bloomThreshold = 1.1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.22, exposure = 0.3, exposureOn = true, time = 22.5, timeOn = true, vignette = 22, vignetteOn = true, stars = 4000, celestial = true, sky = "aurora1"}},
	{name = "Cinematic Film", sky = "haze", v = {ambientScale = 0.52, ambientTint = color(0.86,0.98,1.16), brightScale = 1.15, contrast = 0.23, saturation = 0.04, tint = color(1,0.9412,0.8706), fogColour = color(0.2039,0.2902,0.3451), fogStart = 70, fogEnd = 650, fogOn = true, bloomOn = true, bloomIntensity = 0.28, bloomSize = 24, bloomThreshold = 1.3, raysOn = true, raysIntensity = 0.08, raysSpread = 0.7, shadowSoftness = 0.14, time = 15.6, timeOn = true, vignette = 30, vignetteOn = true, sky = "haze"}},
	{name = "Blood Moon", sky = "fiery", v = {ambientScale = 0.7, ambientTint = color(1.35,0.6,0.6), brightScale = 1.15, contrast = 0.24, saturation = 0.08, tint = color(1,0.8078,0.7843), fogColour = color(0.1804,0.0314,0.0471), fogStart = 30, fogEnd = 340, fogOn = true, bloomOn = true, bloomIntensity = 0.55, bloomSize = 30, bloomThreshold = 1.05, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.25, exposure = 0.26, exposureOn = true, time = 0, timeOn = true, vignette = 34, vignetteOn = true, stars = 2500, celestial = true, sky = "fiery"}},
	{name = "Silent Fog", sky = "fog", v = {ambientScale = 0.74, ambientTint = color(0.82,0.9,1.12), brightScale = 1.05, contrast = 0.22, saturation = -0.2, tint = color(0.8627,0.8863,0.9333), fogColour = color(0.2039,0.2353,0.298), fogStart = 14, fogEnd = 300, fogOn = true, bloomOn = true, bloomIntensity = 0.6, bloomSize = 30, bloomThreshold = 1, raysOn = false, raysIntensity = 0.04, raysSpread = 0.65, shadowSoftness = 0.35, exposure = 0.22, exposureOn = true, time = 2, timeOn = true, vignette = 36, vignetteOn = true, stars = 1500, celestial = true, sky = "fog"}},
}

local function findSky(name)
	for _, s in SKIES do if s.name == name or s.key == name then return s end end
	return nil
end
local function findLook(name)
	for _, l in LOOKS do if l.name == name then return l end end
	return nil
end

-- =========================================================================
-- UTIL -- every Instance this file creates goes through here, so unload()
-- can take all of it back out and nothing leaks between reloads.
-- =========================================================================
local Util = {}
Util.made = {}
Util.conns = {}
Util.saved = {}

function Util.new(class, props, parent)
	local object = Instance.new(class)
	for k, v in pairs(props or {}) do object[k] = v end
	if parent then object.Parent = parent end
	table.insert(Util.made, object)
	return object
end

function Util.connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Util.conns, c)
	return c
end

-- Remember a property once, so restore() puts back the ORIGINAL value rather
-- than whatever a later preset happened to leave behind.
function Util.save(object, prop)
	local key = tostring(object) .. "." .. prop
	if Util.saved[key] == nil then
		Util.saved[key] = { o = object, p = prop, v = object[prop] }
	end
end

function Util.set(object, prop, value)
	Util.save(object, prop)
	pcall(function() object[prop] = value end)
end

function Util.restore()
	for _, s in pairs(Util.saved) do pcall(function() s.o[s.p] = s.v end) end
	Util.saved = {}
end

-- Puts back, and forgets, only what was saved for one object (used when a single feature is switched off).
function Util.restoreOf(object)
	for key, s in pairs(Util.saved) do
		if s.o == object then pcall(function() s.o[s.p] = s.v end); Util.saved[key] = nil end
	end
end

function Util.clear()
	for _, c in Util.conns do pcall(function() c:Disconnect() end) end
	for _, o in Util.made do pcall(function() o:Destroy() end) end
	Util.conns, Util.made = {}, {}
end

function Util.gui(name)
	local parent = (gethui and gethui()) or game:GetService("CoreGui")
	return Util.new("ScreenGui", {
		Name = name, ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 9999,
	}, parent)
end

function Util.lerp(a, b, t) return a + (b - a) * t end

-- Frame-rate independent easing. Without the exponent a "smoothing" value
-- means something different at 30fps and 240fps.
function Util.ease(current, target, smoothing, dt)
	if smoothing <= 0 then return target end
	local step = 1 - (1 - math.min(smoothing, 0.999)) ^ math.max(dt * 60, 0.001)
	return current + (target - current) * step
end

function Util.sound(id, volume, pitch, parent)
	local s = Instance.new("Sound")
	s.SoundId, s.Volume, s.PlaybackSpeed = id, volume or 1, pitch or 1
	s.Parent = parent or SoundService
	s:Play()
	game:GetService("Debris"):AddItem(s, 6)
	return s
end

-- =========================================================================
-- 1 + 2 + 4 + 11  WORLD: lighting, fog, shadows, time of day, camera effects
-- One apply() builds every post-processing effect from the active look. The
-- effects are created once and reused, so changing preset does not churn
-- Instances every frame.
-- =========================================================================
-- declared up front: World.apply() calls Sky.apply(), and Sky is defined below
local Sky

local World = {}
World.fx = {}

function World.effect(name, class)
	local e = World.fx[name]
	if e and e.Parent then return e end
	e = Util.new(class, { Name = "VS_" .. name, Enabled = false }, Lighting)
	World.fx[name] = e
	return e
end

function World.apply()
	local c = CONFIG.world
	if not c.on then return World.off() end
	local look = findLook(c.look)
	if not look then return end
	local v, s = look.v, math.clamp(c.strength, 0, 1)

	-- base lighting
	if v.ambientTint then
		local a = v.ambientTint
		local scale = (v.ambientScale or 0.7) * s
		Util.set(Lighting, "Ambient", color(a.R * scale * 0.5, a.G * scale * 0.5, a.B * scale * 0.5))
		Util.set(Lighting, "OutdoorAmbient", color(a.R * scale, a.G * scale, a.B * scale))
	end
	Util.set(Lighting, "Brightness", Util.lerp(1, v.brightScale or 1, s) * 2)
	Util.set(Lighting, "ExposureCompensation", (v.exposureOn and v.exposure or 0) * s)
	Util.set(Lighting, "GlobalShadows", c.shadows)
	Util.set(Lighting, "ShadowSoftness", c.shadowSoftness or v.shadowSoftness or 0.2)

	-- fog. The look carries a fog colour; the config owns the distances so a
	-- user slider is not stomped every time the preset reapplies.
	if c.fogOn and v.fogColour then
		Util.set(Lighting, "FogColor", v.fogColour)
		Util.set(Lighting, "FogStart", c.fogStart or v.fogStart or 70)
		Util.set(Lighting, "FogEnd", c.fogEnd or v.fogEnd or 650)
	else
		Util.set(Lighting, "FogEnd", 100000)
	end

	-- time of day
	if c.timeOn then
		Util.set(Lighting, "ClockTime", c.time)
	elseif v.timeOn and v.time then
		Util.set(Lighting, "ClockTime", v.time)
	end

	-- colour grade
	local grade = World.effect("Grade", "ColorCorrectionEffect")
	grade.Enabled = true
	grade.Brightness = (v.brightScale and (v.brightScale - 1) or 0) * s * 0.4
	grade.Contrast = (v.contrast or 0) * s
	grade.Saturation = (v.saturation or 0) * s
	grade.TintColor = v.tint or color(1, 1, 1)

	local bloom = World.effect("Bloom", "BloomEffect")
	bloom.Enabled = v.bloomOn == true
	bloom.Intensity = (v.bloomIntensity or 0) * s
	bloom.Size = v.bloomSize or 24
	bloom.Threshold = v.bloomThreshold or 1.2

	local rays = World.effect("Rays", "SunRaysEffect")
	rays.Enabled = v.raysOn == true
	rays.Intensity = (v.raysIntensity or 0) * s
	rays.Spread = v.raysSpread or 0.65

	-- vignette, drawn as a GUI because Roblox has no vignette effect
	World.vignette((v.vignetteOn and (v.vignette or 0) or 0) * s)

	-- each look was tuned against a particular sky; follow it unless told not to
	if c.applyLookSky and look.sky then
		CONFIG.sky.name = look.sky
		CONFIG.sky.on = true
		Sky.apply()
	end
end

function World.vignette(amount)
	if amount <= 0 then
		if World.vig then World.vig.Visible = false end
		return
	end
	if not World.vig or not World.vig.Parent then
		local gui = Util.gui("VS_Vignette")
		local frame = Util.new("Frame", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 1,
		}, gui)
		-- four edge gradients beat one stretched image: no asset, scales cleanly
		for _, side in { "Top", "Bottom", "Left", "Right" } do
			local vertical = side == "Top" or side == "Bottom"
			local bar = Util.new("Frame", {
				Name = side, BorderSizePixel = 0, BackgroundColor3 = color(0, 0, 0),
				Size = vertical and UDim2.fromScale(1, 0.4) or UDim2.fromScale(0.4, 1),
				Position = (side == "Bottom" and UDim2.fromScale(0, 0.6))
					or (side == "Right" and UDim2.fromScale(0.6, 0))
					or UDim2.fromScale(0, 0),
			}, frame)
			local rot = (side == "Top" and 90) or (side == "Bottom" and 270)
				or (side == "Left" and 0) or 180
			Util.new("UIGradient", {
				Rotation = rot,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}, bar)
		end
		World.vig = frame
	end
	World.vig.Visible = true
	for _, bar in World.vig:GetChildren() do
		if bar:IsA("Frame") then bar.BackgroundTransparency = 1 - math.clamp(amount / 100, 0, 0.9) end
	end
end

function World.off()
	for _, e in pairs(World.fx) do pcall(function() e.Enabled = false end) end
	Util.restoreOf(Lighting)
	if World.vig then World.vig.Visible = false end
end

-- =========================================================================
-- 1  SKY
-- =========================================================================
-- Files from the repo's textures/minecraft folder: fetched once, written to MM2Hub/mc_<name>.png and loaded with
-- getcustomasset. get() returns the asset url, or nil while it downloads (onReady runs when it arrives).
local Assets = { cache = {}, waiting = {} }
Assets.BASE = "https://raw.githubusercontent.com/jugmm/BestMM2script/main/textures/minecraft/"
Assets.SOUND_BASE = "https://raw.githubusercontent.com/jugmm/BestMM2script/main/sounds/hitsounds/"   -- names starting "sounds/" come from here
Assets.ICON_BASE = "https://raw.githubusercontent.com/jugmm/BestMM2script/main/icons/weapons/"      -- names starting "icons/" (a weapon's skin key)

function Assets.get(name, onReady, onFail)
	local known = Assets.cache[name]
	if known then return known end
	if onReady or onFail then
		Assets.waiting[name] = Assets.waiting[name] or {}
		table.insert(Assets.waiting[name], { onReady, onFail })
	end
	if known == false then return nil end          -- already downloading
	Assets.cache[name] = false
	task.spawn(function()
		local ok, result = pcall(function()
			local isSound, isIcon = name:sub(1, 7) == "sounds/", name:sub(1, 6) == "icons/"
			local base = isSound and (getgenv().MM2_SOUND_BASE or Assets.SOUND_BASE)
				or isIcon and (getgenv().MM2_ICON_BASE or Assets.ICON_BASE)
				or (getgenv().MM2_TEXTURE_BASE or Assets.BASE)
			local file = isSound and name:sub(8) or isIcon and (name:sub(7) .. ".png") or (name .. ".png")
			local data = game:HttpGet(base .. file)
			if isSound then assert(data:sub(1, 4) == "OggS", "not an ogg") else assert(data:sub(2, 4) == "PNG", "not a png") end
			local path = "MM2Hub/" .. (isIcon and "wi_" or "mc_") .. (name:gsub("[/%.]", "_")) .. (isSound and ".ogg" or ".png")
			writefile(path, data)
			return getcustomasset(path)
		end)
		if ok then
			Assets.cache[name] = result
			local callbacks = Assets.waiting[name]
			Assets.waiting[name] = nil
			for _, pair in callbacks or {} do if pair[1] then pcall(pair[1]) end end
		else
			local callbacks = Assets.waiting[name]
			Assets.waiting[name] = nil
			for _, pair in callbacks or {} do if pair[2] then pcall(pair[2]) end end
			task.delay(30, function() Assets.cache[name] = nil end)   -- try again later
		end
	end)
	return nil
end

Sky = {}

function Sky.refresh()
	if Sky.live and CONFIG.sky.on then Sky.apply() end
end

function Sky.apply()
	local c = CONFIG.sky
	if not c.on then return Sky.off() end
	local spec = findSky(c.name)
	if not spec then return end
	Sky.live = true

	-- a Minecraft sky needs its files first; until they arrive the current sky stays, and refresh() applies this one
	local urls = {}
	if spec.mc then
		for i, side in { "bk", "dn", "ft", "lf", "rt", "up" } do
			urls[i] = Assets.get("sky/" .. spec.mc .. "_" .. side, Sky.refresh)
			if not urls[i] then return end
		end
	else
		for i = 1, 6 do urls[i] = "rbxassetid://" .. tostring(spec.faces[i]) end
	end

	-- hide the map's own sky rather than destroying it, so unload() is clean
	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") and child.Name ~= "VS_Sky" then Util.set(child, "Parent", nil) end
	end
	local sky = Sky.object
	if not sky or not sky.Parent then
		sky = Util.new("Sky", { Name = "VS_Sky" }, Lighting)
		Sky.object = sky
	end
	local faces = { "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp" }
	for i, prop in faces do
		sky[prop] = urls[i]
	end
	if not Sky.default then
		local probe = Instance.new("Sky")
		Sky.default = { sun = probe.SunTextureId, moon = probe.MoonTextureId, sunSize = probe.SunAngularSize, moonSize = probe.MoonAngularSize }
		probe:Destroy()
	end
	local d = Sky.default
	sky.SunTextureId = spec.mc and Assets.get("sky/sun", Sky.refresh) or d.sun
	sky.MoonTextureId = spec.mc and Assets.get("sky/moon", Sky.refresh) or d.moon
	sky.SunAngularSize = spec.mc and 14 or d.sunSize
	sky.MoonAngularSize = spec.mc and 10 or d.moonSize
	sky.StarCount = c.stars or spec.stars or 3000
	sky.CelestialBodiesShown = c.celestial and spec.celestial ~= false
end

function Sky.off()
	Sky.live = false
	if Sky.object then Sky.object.Parent = nil end
	for _, child in pairs(Util.saved) do
		if child.o and child.o:IsA("Sky") and child.p == "Parent" then
			pcall(function() child.o.Parent = Lighting end)
		end
	end
end

-- =========================================================================
-- 3  WEATHER
-- One ParticleEmitter on a part welded to the camera. Emitting around the
-- camera rather than over the map means the cost is constant whatever the
-- map size, and the effect is always where the player is looking.
-- =========================================================================
local Weather = {}

Weather.KINDS = {
	-- tex = a texture drawn by tools/make_weather_textures.py; texture = what to use if custom files cannot be loaded
	Snow      = { texture = "rbxassetid://241594419", size = 0.35, speed = 14, drag = 2, rot = 40, transparency = 0.1, light = 0.2 },
	Rain      = { tex = "streak", texture = "rbxasset://textures/particles/smoke_main.dds", size = 2.2, speed = 90, drag = 0, rot = 0, transparency = 0.45, upright = true },
	Leaves    = { tex = "leaf", texture = "rbxasset://textures/particles/smoke_main.dds", size = 0.6, speed = 10, drag = 1.6, rot = 220, transparency = 0.05, tint = color(0.85, 0.5, 0.2) },
	Blossom   = { tex = "petal", texture = "rbxasset://textures/particles/smoke_main.dds", size = 0.45, speed = 8, drag = 1.8, rot = 180, transparency = 0.05, tint = color(1, 0.7, 0.85) },
	Embers    = { tex = "dot", texture = "rbxasset://textures/particles/sparkles_main.dds", size = 0.35, speed = -6, drag = 1, rot = 60, transparency = 0.2, light = 1, tint = color(1, 0.5, 0.15) },
	Ash       = { texture = "rbxassetid://241594419", size = 0.3, speed = 5, drag = 2.4, rot = 90, transparency = 0.35, tint = color(0.4, 0.4, 0.42) },
	Mist      = { texture = "rbxassetid://241594419", size = 14, speed = 1.5, drag = 3, rot = 8, transparency = 0.85, tint = color(0.8, 0.85, 0.9) },
	Pollen    = { tex = "dot", texture = "rbxassetid://241594419", size = 0.2, speed = -1.5, drag = 1.2, rot = 30, transparency = 0.2, light = 0.6, tint = color(1, 0.95, 0.6) },
	Fireflies = { tex = "dot", texture = "rbxassetid://241594419", size = 0.3, speed = -1, drag = 1.4, rot = 20, transparency = 0, light = 2, tint = color(0.7, 1, 0.4) },
}

Weather.TEXTURES = {
	dot = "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",
	streak = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAABnklEQVR42u2b247DIAxEx06y6v7/r25321ygD3FUy2Jf4yoDElKgkQgHz+BKAJAXyRi01ioABqsAsAHYRKSe/S1jEngFcAPwbe0/q1vGh2SsvtrqT1YHAGq/UUTAIYEvaz+y5JgJYHQARkYAPgKGDoAIgDgJTEECAqAyRcDEKgFtSECZAKCxC4DRBCdWE9QGAM2A0LfBLoEOIK1EAGAzQXUAlM0E0UiF6fKAGAGUJjj2XYD473BLAnSZ4MAsAXXjK2MiFCVAuQ0OzNtgl0CIgC4BNgDiAAirBJRRAhJkEPuoJKDMEpDMlU85IBEOQEiorXcuLYG48l0Cl5fAJ5YOIHHs+s8zhQccEy7ZEE6NgHAStIbaeufSu4CfOJUE/KqXRh9NHlDwPhtcGE0wAqhsAKoDUNkAwCa/umc6CWwAFgegMnrAwuwBtBFwGN4K4Gl9K1seUGzSswNQ2CTQigAwRcCC/aYY7LmwecCC/bLUAYDOA2YAv9ae2SLgAHAPAGgiYDMD/LH2MysdppdA1uXpEfvd4RveN0cfIrKil3PLCyWDhTW/hywIAAAAAElFTkSuQmCC",
	leaf = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAGEElEQVR42u2bS2xUZRTHf+fOUDqUWirlIQ8Rggr4wCCIEuIrIkaCiSt8JEY3mrh1aWLiUhcmLtxr4sKEEBITNxQSEx+REI1gFElUBBQULC1SaEs783fBucnnzUx7Zzp3ZjrlJjcz0/mm9zv/8z+v7zsf3Liae0myGyDMVhAkFSTNbyYIUZM1/jjwkqQuM1MzQMg3Q3gXdj2wB9gCmKSPzGw4/r6tbV1Sn6S3JJ2SNCbpJ0mvSepqW58gyfyeI+l5SUckjUi65K/HJL0iqbMtQQi0v1nSXkmXJV2UdEHSgINwRNIeSXMaBULUYLtfDOwGHgI6gPPAPqAfuArcDbwO7JAUtUUUCDSfBx4BngJ6gSKQA8aAEUDABLDJQdjWiMjQEJTdq68DdgF3uvAloOD3ODDq8ykB24FXJd2TNQhRg6jfDTzhgs1xbePCd7jwMQDy8LwTeFnSyixBaFQitAl4EljqNDcX1IJcZDwmjDNkPvAs8JykBVmBEDVA+0tc+xsTQ0pAJ3CTgzIYMMD8b0s9WXpaUkcWkSHK0u7dkz/gzi92fFYGiHJzMWfFOuAFYGsWGWKUca6/Ang0cHz/G+bP7/XPgw6GlRn3ILBH0pp6m0KUofZzwGaP+d0VhDNgrr8fC5xj+H0cLXYCuyV11xOEKEPtL3evv7YC9cv+vBye7g+WAc8A21qaAYHt3+cMmB/YeTntLvTQeMlDYa7Cvy65I90NrK4XC6KMtL/Ynd/aCsKXm0OpAgNCsOa5Q31MUmc9QIgyyPhwz70J6ElB/1LgECcbF0eFVcAO4K6WMoEg5+92+t8+FV4ueMHzgbgmmGpOOeB+4OF6OMQsosCtbqt9KbVf8Egw6gDYFKZQ9ARpO7ChZRgQOL87/J47iSBJzx9nf2kjReSl85bpridGdXZ+C9z+l6cUviasnQVLPMqsbqUweIvbfk+Vsb9asORV5Hpgg6RcrWlyVEf6G7ASuM0nl5b++aBErobGJWfaBs8laiqUojrSv9Md4JIqBCm5rwgrQksBXpwXdDvjlrWCCXS7RnpSJD+VUuBrVYAXs2cFsLLW/YR6ArDAtV+ogc6hZqsd3+cMqGk5vd4ALEwseWV9xWawCOhqtgnc5PTPNRAAuQ/p9Tqh8QAECVCX079RlwX7m/M88jSNAZHb4NwabX+y9YA0WWGeGjd6ozpqIz9JLZ9Wmx1VghCGTM2Y/oDE88eAfx3A3hoTojHPI5oGQMknUKxB8xNe51uVWlSwRjDslWRTARjxklY1gGDTMJ0RYIDrm6s0JRX2DGy41klM0/cMAeeAK832AUOey09UqVEL6K8amHcOOGNm44lluYYDMAhcqDKfj5zCYx5Gq0mj49/+CpxpWjWYYMCfbgpRCm0qsOFRzyEKKQspecg9D/zoLKBpmaC/vQycdBZYlXOwKZbFy11F4ARw1MxGmloN+sMngN+A36v0A6UEEGnL4H+Aw8DPrbQkdho47onNVGYQp7EDHst73A8UU4JwDPjKzIam01sY1XlDZAD43oGIMlgPkJfbZ4FDwNGW2hgxsyLwg4OQZpNDHgFIUUjFTnMM+ALoN7PL0+0sjTLYFjsNfA2cmmJtIHZ8g/65N4XZ5B3g/cCJerTVRhm0xVwDvvF7JIVQUcIZTkb9P4C9wOdmVqLVtseD5fGTwEEPU7lJnj2aqAQrdYjkfNx+YF89m6qz6hApup0eAC5WMAULmiNxDVeKFOPAZ8CHZna2nh3lWTVImJldAD4Fviyj2TALvObhrzNhBgpA6gc+MLPj9W6nz7JHyDxMfeKOK59gQZzLj7j2Cwmh4yLpEPCemX2XxVmCfMYtskVJ/VzfMOnj+tZZWCwpqAHCijBWzAHgXTM7PCMPUgRNE4v8gMQZSVckDSXa5Qf985CkYT9D8LGkjTP+7EAAwnJJ70j6OwHCcCD8VUnnJb0vaU3bHJwIQFjhIPzlwg75fcmPzvwi6Q1JN/v4CNrvxMhiSW9KOu2nRK7460FJu/xcQXsJXwaEgqQXJX3rB6felrRqVhykDIWTdK+krcmDVTALjsomBZ2Vx2clRW1p6zPp+g/UWqp6PZrMvwAAAABJRU5ErkJggg==",
	petal = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE8ElEQVR42u2bz2tcVRTHP/dl8sO0EwlNMjFN04aqaYokpqUt1rSBWgUpXWXlSsGN/5DgRtCVILizC3cKigUpRd3ZQFqFFLVtaBqCnaT5upjvwGOaNJm8X5kwBwba3PfuOfec7/nx7rkX2tSmNrWpTW3KlSSF3fwtDwp5LzyEIP+7I8ZfIYRnjc8cSKtLmpB0cYvxi5Im8kZDKU/LS+oH3gU+kvQD8MCPDABzwBeS/gkhLB8YJMQs3y1pXtJ3klb1PK16bF5Sd15IKOWoizPAdeAsIGC5YbzTY9eBJeDnlneBGPRPAO8Dl4GXgI0teG967DLwp6T7IYS7WbtClMPiy8AV4CpQ8eLDNhlpw89cBa5IKnuO0HIKsBIiw/o9YBJ4tkPqDX5m0u+c9Ry0lAJisD0OvAOcB7rs+zu+7mfP+93jWaIgyhD6vcCs09uLoP8iV5gDZiX1ZqWELOH1hhcw6QDXLG363TnPtf9dIGb9QVv/AtDrxTRjveB3ej3HrKTBLFCQqgIsYAcwA7wNjO0i8O0UEMc814ykjrRTYpTBF94o8BYw7VyfRGB5jmnPOZp2hRilDP1OW/+Cg9izhF+cdRRUPOeMpM40XSHtIDgGnHPwihJaP46CyHOeM4/94wIN1p9yzT/QRNrbbVoc8NxTaaIgTQSMWsCJjNJr5LnP1GPBvkCALVECTjtYDaTg+9vFggHzOC2plEZGiFKK/EOG/2tAR0q+v1Us6DCPKfNMnBGiFKwfgJNGQGUPRU+zxVHFvE6m8akcpWD9MnDKluneY9nbTHncbV6nzDsRCtIIViPA68DRjKC/lSscNc+RwmKA4R8B48CrQF+G8G90gz7zHJcUJXGDKCH8+4ATwLEUyt5my+Nj5t2XxA2SusCQNz0Gc1p8XAmD5j2UuwvEIDfsoqRsofJoaATzKpv3cINM2Sogvs9v5hVvYW3miIBN86wAw0n6CElc4JDhdyTvHmMMCUcsw6Ei0mDZAvRRHPVZhnIRCjgMvAz05BwA44GwxzIcLkIBvWbcVaACuixDb24KiEXbblugVMBZgxBr7fVYlj1lgihhX7EUS0tFICDE5Nh/rbFWoCQK2PBPBaZBxeQg10II+M+/jRgk84R/3Qh1OXIvhFaBFeBpgQh4ahlWi3CBFeChmRelgFXLsFKEAh4D9y1AUfTQMjwuog5YA+4BfwHVAuqAqnnfsyz51QGxzchF4A/gEdntBm+3O/zIvBeTNEmS7gcsAb8BCwV8Di+Y91Ku+wENKKgCt4FfqB16zBoFdes/MM/bIYRqIbvCMdjdBb4HbqXYD9ypT3jLPBMfoyul0BrblHST2vbUK8CbGSmivhn6O/AtcNO8Q2EHJesoCCGsSrrhb/MytS3raorfGvUtsAXga+CGeSbuDIUMzgZ9AHxMrXFRTcinvrguR/zPga9CCP+mdYI0ZHQy9BrwCbUDDQDr5hWaWLionR/GAe8zW/5JmsdnQ4YXIqaBD4F5ai2sDdfu2kYZio112z2XgG+AL0MIv7bEhYp4UJLUJemSpE8l3ZG07qPx65LWJD3xb61h7I7fuSSpK8trNSGP6zH+/zi1426z1Pr7I0C/h5djRdWPwE8hhMXt5mqZO0O2WPCdIDX8vZ9aYwPgb2B5i2eee7dlL025k1xf0OZen2npW2Nb+HKIp7sDeVusTfuc/geVAJvVgZPz1AAAAABJRU5ErkJggg==",
}

-- Writes each drawn texture to disk once and loads it as an asset. Returns nil when the
-- executor cannot (no file functions, or the decode fails), so the caller falls back.
Weather.assets = {}
function Weather.texture(kind)
	if not kind.tex then return kind.texture end
	local cached = Weather.assets[kind.tex]
	if cached == nil then
		cached = false
		local decode = (crypt and crypt.base64decode) or base64decode or base64_decode
		local data = Weather.TEXTURES[kind.tex]
		if decode and data and writefile and getcustomasset then
			pcall(function()
				if isfolder and makefolder and not isfolder("MM2Hub") then makefolder("MM2Hub") end
				local path = "MM2Hub/weather_" .. kind.tex .. ".png"
				writefile(path, decode(data))
				cached = getcustomasset(path)
			end)
		end
		Weather.assets[kind.tex] = cached
	end
	return cached or kind.texture
end

function Weather.apply()
	local c = CONFIG.weather
	if not c.on then return Weather.off() end
	local kind = Weather.KINDS[c.kind]
	if not kind then return end

	if not Weather.part or not Weather.part.Parent then
		Weather.part = Util.new("Part", {
			Name = "VS_Weather", Anchored = true, CanCollide = false, CanQuery = false,
			CanTouch = false, Transparency = 1, Size = Vector3.new(1, 1, 1),
			CastShadow = false,
		}, Workspace)
		Weather.emitter = Util.new("ParticleEmitter", { Name = "VS_Fall" }, Weather.part)
		-- follow the camera, one connection for the life of the feature
		Util.connect(RunService.RenderStepped, function()
			if Weather.part and Weather.part.Parent and CONFIG.weather.on then
				Weather.part.CFrame = CFrame.new(Camera.CFrame.Position + Vector3.new(0, 28, 0))
			end
		end)
	end

	local e = Weather.emitter
	local tint = kind.tint or color(1, 1, 1)
	local blend = c.tint or color(1, 1, 1)
	e.Texture = Weather.texture(kind)
	e.Orientation = kind.upright and Enum.ParticleOrientation.FacingCameraWorldUp or Enum.ParticleOrientation.FacingCamera
	e.Color = ColorSequence.new(color(tint.R * blend.R, tint.G * blend.G, tint.B * blend.B))
	e.Rate = math.clamp(c.amount, 0, 100) * 4
	e.Lifetime = NumberRange.new(3, 6)
	e.Speed = NumberRange.new(math.abs(kind.speed) * 0.8, math.abs(kind.speed) * 1.2)
	e.SpreadAngle = Vector2.new(18, 18)
	e.Drag = kind.drag
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-kind.rot, kind.rot)
	e.Size = NumberSequence.new(kind.size)
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.15, kind.transparency),
		NumberSequenceKeypoint.new(0.85, kind.transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.LightEmission = kind.light or 0
	e.LightInfluence = kind.light and 0 or 1
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Acceleration = Vector3.new(c.wind, kind.speed < 0 and 2 or -kind.speed, c.wind * 0.4)
	e.VelocitySpread = 25
	-- a wide box so particles fall across the whole view, not from one point
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Size = NumberSequence.new(kind.size)
	Weather.part.Size = Vector3.new(120, 1, 120)
	e.Enabled = true
end

function Weather.off()
	if Weather.emitter then Weather.emitter.Enabled = false end
end

-- =========================================================================
-- 4  WORLD TEXTURES AND COLOURS
-- Walks the map once and remembers every part it touches, so it can be put
-- back exactly. Skips anything inside a character or a tool, since recolouring
-- players is ESP's job and recolouring your knife fights the skin changer.
-- =========================================================================
local Textures = {}
Textures.touched = {}

local function isGameGeometry(part)
	if not part:IsA("BasePart") then return false end
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then return false end
		model = model:FindFirstAncestorOfClass("Model")
	end
	if part:FindFirstAncestorWhichIsA("Tool") then return false end
	if part:FindFirstAncestorWhichIsA("Accessory") then return false end
	return true
end

-- Minecraft blocks. Every map part near you gets the block texture whose average colour is closest
-- to its own colour, tiled with crisp pixels and tinted to match. Only the nearest MC_MAX parts are
-- dressed (a map has ~10k and each takes 6 Texture objects); the set follows you as you move.
-- Files live in the repo's textures/minecraft folder (tools/make_minecraft_textures.py) and are
-- fetched once each, then loaded with getcustomasset.
local MC = { active = {}, list = {}, enabled = false, clock = 0, scanned = -1e9 }
MC.PALETTE = {
	{ "stone", 126, 126, 126 },
	{ "cobblestone", 128, 127, 128 },
	{ "stone_bricks", 122, 122, 122 },
	{ "dirt", 134, 96, 67 },
	{ "grass_block_top", 83, 109, 51 },
	{ "sand", 219, 207, 163 },
	{ "gravel", 132, 127, 127 },
	{ "oak_planks", 162, 131, 79 },
	{ "spruce_planks", 115, 85, 49 },
	{ "bricks", 151, 98, 83 },
	{ "sandstone", 216, 203, 156 },
	{ "snow", 249, 254, 254 },
	{ "ice", 146, 184, 254 },
	{ "obsidian", 15, 11, 25 },
	{ "netherrack", 98, 38, 38 },
	{ "iron_block", 220, 220, 220 },
	{ "gold_block", 246, 208, 62 },
	{ "diamond_block", 98, 237, 228 },
	{ "oak_leaves", 40, 102, 13 },
	{ "granite", 149, 103, 86 },
	{ "quartz_block_side", 236, 230, 223 },
	{ "deepslate", 80, 80, 83 },
	{ "diorite", 189, 188, 189 },
	{ "packed_ice", 142, 180, 250 },
	{ "mud", 60, 57, 61 },
	{ "white_wool", 234, 236, 237 },
	{ "orange_wool", 241, 118, 20 },
	{ "magenta_wool", 190, 69, 180 },
	{ "light_blue_wool", 58, 175, 217 },
	{ "yellow_wool", 249, 198, 40 },
	{ "lime_wool", 112, 185, 26 },
	{ "pink_wool", 238, 141, 172 },
	{ "gray_wool", 63, 68, 72 },
	{ "light_gray_wool", 142, 142, 135 },
	{ "cyan_wool", 21, 138, 145 },
	{ "purple_wool", 122, 42, 173 },
	{ "blue_wool", 53, 57, 157 },
	{ "brown_wool", 114, 72, 41 },
	{ "green_wool", 85, 110, 28 },
	{ "red_wool", 161, 39, 35 },
	{ "black_wool", 21, 21, 26 },
}
-- Each Roblox material gets the block of the same name; a part with a plain material (Plastic, SmoothPlastic, Neon, Glass...)
-- has nothing to match by name, so it gets the block nearest its colour instead.
MC.BY_MATERIAL = {
	Grass = "grass_block_top", LeafyGrass = "grass_block_top", Sand = "sand", Sandstone = "sandstone", Brick = "bricks",
	Cobblestone = "cobblestone", Pebble = "gravel", Rock = "stone", Concrete = "stone", Pavement = "stone", Asphalt = "deepslate",
	Slate = "deepslate", Basalt = "deepslate", Granite = "granite", Marble = "quartz_block_side", Limestone = "diorite", Salt = "diorite",
	Ground = "dirt", Mud = "mud", Wood = "oak_planks", WoodPlanks = "spruce_planks", Fabric = "white_wool", Snow = "snow", Ice = "ice",
	Glacier = "packed_ice", Metal = "iron_block", Foil = "iron_block", CorrodedMetal = "iron_block", DiamondPlate = "iron_block",
	CrackedLava = "netherrack",
}
MC.ENTRY = {}
for _, e in MC.PALETTE do MC.ENTRY[e[1]] = e end
local MC_RANGE, MC_MAX = 150, 450

function MC.asset(name) return Assets.get(name) end

local function nearestBlock(c)
	local r, g, b = c.R * 255, c.G * 255, c.B * 255
	local best, bestD
	for _, e in MC.PALETTE do
		local d = 2 * (r - e[2]) ^ 2 + 4 * (g - e[3]) ^ 2 + 3 * (b - e[4]) ^ 2
		if not bestD or d < bestD then best, bestD = e, d end
	end
	return best
end

function MC.strip(part)
	local rec = MC.active[part]
	if not rec then return end
	for _, t in rec.tex do pcall(function() t:Destroy() end) end
	MC.active[part] = nil
end

function MC.dress(part, tile)
	local entry = MC.ENTRY[MC.BY_MATERIAL[part.Material.Name]] or nearestBlock(part.Color)
	local url = MC.asset(entry[1])
	if not url then return end
	local c = part.Color
	local tint = color(math.min(c.R * 255 / math.max(entry[2], 1), 1), math.min(c.G * 255 / math.max(entry[3], 1), 1), math.min(c.B * 255 / math.max(entry[4], 1), 1))
	local rec = MC.active[part]
	if rec and rec.name ~= entry[1] then MC.strip(part); rec = nil end
	if not rec then
		rec = { name = entry[1], tex = {} }
		for _, face in Enum.NormalId:GetEnumItems() do
			local t = Instance.new("Texture")
			t.Name, t.Texture, t.Face = "VS_MC", url, face
			t.ResampleMode = Enum.ResamplerMode.Pixelated
			t.Parent = part
			table.insert(rec.tex, t)
		end
		MC.active[part] = rec
	end
	for _, t in rec.tex do t.Color3, t.StudsPerTileU, t.StudsPerTileV = tint, tile, tile end
end

-- Weapons, pets, shop displays and anything in the camera keep their own look: only terrain gets blocks.
MC.WEAPON_WORDS = { "gun", "knife", "weapon", "sword", "blade", "pistol", "bundle", "gamepass" }
local function isWeaponNode(node, memo)
	if not node or node == Workspace then return false end
	if node == Camera then return true end
	local known = memo[node]
	if known ~= nil then return known end
	local result = node:GetAttribute("ItemID") ~= nil
	if not result then
		local name = node.Name:lower()
		for _, word in MC.WEAPON_WORDS do
			if name:find(word, 1, true) then result = true break end
		end
	end
	if not result then result = isWeaponNode(node.Parent, memo) end
	memo[node] = result
	return result
end

function MC.scan()
	MC.list = {}
	local memo = {}
	for _, part in Workspace:GetDescendants() do
		if isGameGeometry(part) and not part:IsA("Terrain") and not part:IsA("TrussPart") and not isWeaponNode(part, memo)
			and not (part:FindFirstChildOfClass("SurfaceAppearance") and math.max(part.Size.X, part.Size.Y, part.Size.Z) < 8) then
			local s = part.Size
			if math.max(s.X, s.Y, s.Z) >= 2 and part.Transparency < 0.4 then table.insert(MC.list, part) end   -- skips coins and decor
		end
	end
	MC.scanned = os.clock()
end

function MC.step()
	if os.clock() - MC.scanned > 10 then MC.scan() end
	local cam = Camera.CFrame.Position
	local near = {}
	for _, part in MC.list do
		if part.Parent then
			local d = (part.Position - cam).Magnitude - part.Size.Magnitude / 2
			if d < MC_RANGE then table.insert(near, { part, d }) end
		end
	end
	table.sort(near, function(a, b) return a[2] < b[2] end)
	local keep, tile = {}, math.clamp(CONFIG.textures.mcTile or 4, 1, 16)
	for i = 1, math.min(#near, MC_MAX) do
		keep[near[i][1]] = true
		MC.dress(near[i][1], tile)
	end
	for part in MC.active do
		if not keep[part] or not part.Parent then MC.strip(part) end
	end
end

function MC.start()
	if MC.enabled then MC.clock = 1 return end   -- settings changed: refresh at the next beat
	MC.enabled, MC.clock = true, 1
	MC.conn = Util.connect(RunService.Heartbeat, function(dt)
		if not MC.enabled then return end
		MC.clock += dt
		if MC.clock >= 1 then MC.clock = 0; MC.step() end
	end)
end

function MC.stop()
	MC.enabled = false
	for part in MC.active do MC.strip(part) end
	MC.list = {}
end

function Textures.apply()
	local c = CONFIG.textures
	local blocks = c.on and c.material == "Minecraft"
	if blocks then MC.start() else MC.stop() end
	if not c.on or blocks then return Textures.off() end   -- blocks leave the real materials alone
	local material = Enum.Material[c.material] or Enum.Material.Plastic
	for _, part in Workspace:GetDescendants() do
		if isGameGeometry(part) and not Textures.touched[part] then
			Textures.touched[part] = { material = part.Material, colour = part.Color }
			part.Material = material
			if c.recolor then
				local o, t, b = part.Color, c.tint, math.clamp(c.blend, 0, 1)
				part.Color = color(
					Util.lerp(o.R, t.R, b),
					Util.lerp(o.G, t.G, b),
					Util.lerp(o.B, t.B, b)
				)
			end
		end
	end
end

function Textures.off()
	for part, saved in pairs(Textures.touched) do
		if part and part.Parent then
			pcall(function() part.Material, part.Color = saved.material, saved.colour end)
		end
	end
	Textures.touched = {}
end

-- =========================================================================
-- 5  CROSSHAIR, with live preview
-- Built from Frames rather than the Drawing API so it works without an
-- executor and can be parented into a preview box at any size.
-- =========================================================================
local Crosshair = {}

function Crosshair.build(parent, scale)
	scale = scale or 1
	local holder = Util.new("Frame", {
		Name = "VS_Cross", Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, parent)
	local arms = {}
	-- 4 arms + centre dot + their outlines, created once and only resized later
	for i = 1, 5 do
		local outline = Util.new("Frame", {
			Name = "O" .. i, BorderSizePixel = 0, BackgroundColor3 = color(0, 0, 0),
			AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 2,
		}, holder)
		local arm = Util.new("Frame", {
			Name = "A" .. i, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 3,
		}, holder)
		arms[i] = { arm = arm, outline = outline }
	end
	return { holder = holder, arms = arms, scale = scale }
end

function Crosshair.draw(widget, spread)
	local c = CONFIG.crosshair
	if not widget then return end
	local k = widget.scale
	local size, gap, thick = c.size * k, (c.gap + (spread or 0)) * k, c.thickness * k
	-- up, down, left, right, dot
	local layout = {
		{ w = thick, h = size, x = 0, y = -(gap + size / 2) },
		{ w = thick, h = size, x = 0, y = (gap + size / 2) },
		{ w = size, h = thick, x = -(gap + size / 2), y = 0 },
		{ w = size, h = thick, x = (gap + size / 2), y = 0 },
		{ w = thick, h = thick, x = 0, y = 0 },
	}
	-- shape variants reuse the same five frames; unused ones are hidden
	local show = { true, true, true, true, c.dot }
	if c.shape == "Dot" then show = { false, false, false, false, true } end
	if c.shape == "T" then show = { false, true, true, true, c.dot } end
	if c.shape == "Chevron" then show = { false, true, true, true, false } end
	if c.shape == "Circle" then show = { true, true, true, true, c.dot } end

	for i, part in widget.arms do
		local l = layout[i]
		part.arm.Visible = show[i] == true
		part.outline.Visible = show[i] == true and c.outline
		part.arm.BackgroundColor3 = c.colour
		part.arm.Size = UDim2.fromOffset(l.w, l.h)
		part.arm.Position = UDim2.new(0.5, l.x, 0.5, l.y)
		part.outline.Size = UDim2.fromOffset(l.w + 2 * k, l.h + 2 * k)
		part.outline.Position = part.arm.Position
		if c.shape == "Circle" then
			local r = part.arm:FindFirstChildOfClass("UICorner") or Util.new("UICorner", {}, part.arm)
			r.CornerRadius = UDim.new(1, 0)
		end
	end
end

-- Replace the system cursor (the arrow, and the reticle shift lock sets) with the crosshair: hide it and put the
-- crosshair where the mouse is. With the mouse locked to the centre the mouse location is the centre, so one rule covers both.
function Crosshair.cursor(replace)
	local widget = Crosshair.widget
	if replace then
		Crosshair.hiding = true
		getgenv().MM2_CROSSHAIR_HIDING = true   -- the menu reads this so it does not remember "hidden" as the original
		UserInputService.MouseIconEnabled = false   -- the game sets this again when shift lock changes, so it is written every frame
		if widget and widget.holder.Parent then
			if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
				-- shift lock and first person pin the mouse to the middle of the view; the reported position can lag behind that,
				-- so the middle is used directly
				widget.holder.Position = UDim2.new()
			else
				-- the layer ignores the GUI inset, which is the space GetMouseLocation reports in
				local mouse, size = UserInputService:GetMouseLocation(), widget.holder.Parent.AbsoluteSize
				widget.holder.Position = UDim2.fromOffset(mouse.X - size.X / 2, mouse.Y - size.Y / 2)
			end
		end
	else
		if Crosshair.hiding then
			Crosshair.hiding = false
			getgenv().MM2_CROSSHAIR_HIDING = nil
			UserInputService.MouseIconEnabled = true
		end
		if widget then widget.holder.Position = UDim2.new() end
	end
end

function Crosshair.apply()
	local c = CONFIG.crosshair
	if not c.on then
		Crosshair.cursor(false)
		if Crosshair.widget then Crosshair.widget.holder.Visible = false end
		return
	end
	if not Crosshair.widget or not Crosshair.widget.holder.Parent then
		local gui = Util.gui("VS_Crosshair")
		gui.DisplayOrder = 2000000   -- above the chams overlay (800000) and the ESP layer (900000), or the crosshair is drawn behind them
		Crosshair.widget = Crosshair.build(gui, 1)
		Util.connect(RunService.RenderStepped, function(dt)
			if not CONFIG.crosshair.on then return end
			Crosshair.cursor(CONFIG.crosshair.replaceCursor)
			local spread = 0
			if CONFIG.crosshair.dynamic then
				local char = LP.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				if root then
					spread = math.clamp(root.AssemblyLinearVelocity.Magnitude * 0.25, 0, 14)
				end
			end
			-- use the dt the signal hands us; waiting on RenderStepped inside a
			-- RenderStepped handler would yield the connection every frame
			Crosshair.spread = Util.ease(Crosshair.spread or 0, spread, 0.25, dt)
			Crosshair.draw(Crosshair.widget, Crosshair.spread)
		end)
	end
	Crosshair.widget.holder.Visible = true
	Crosshair.draw(Crosshair.widget, Crosshair.spread or 0)
end

-- A live preview for a settings panel: parent it into any frame and it mirrors
-- the real crosshair as you change the config.
function Crosshair.preview(parent, scale)
	local widget = Crosshair.build(parent, scale or 1)
	Util.connect(RunService.Heartbeat, function()
		if widget.holder.Parent then Crosshair.draw(widget, 0) end
	end)
	return widget
end

-- =========================================================================
-- 6  HIT AND KILL SOUNDS, with your own files
-- Accepts a Roblox id or a local file. getcustomasset turns a file in the
-- executor's workspace folder into a playable asset, which is what "upload
-- your own" means on this platform.
-- =========================================================================
local Sounds = {}

function Sounds.resolve(id, file)
	if file and type(file) == "string" and #file > 0 then
		local getAsset = getcustomasset or getsynasset
		if getAsset and isfile and isfile(file) then
			local ok, asset = pcall(getAsset, file)
			if ok and asset then return asset end
		end
	end
	return id
end

-- A chosen hitsound (sounds/hitsounds in the repo) is downloaded once and cached; until it has arrived the default plays.
function Sounds.choice(name, id, file)
	if name and name ~= "Default" then
		local url = Assets.get("sounds/" .. name .. ".ogg")
		if url then return url end
	end
	return Sounds.resolve(id, file)
end

function Sounds.hit(force)
	local c = CONFIG.sounds
	if not c.hitOn and not force then return end
	Util.sound(Sounds.choice(c.hitName, c.hitId, c.hitFile), c.hitVolume, c.hitPitch)
end

function Sounds.kill(force)
	local c = CONFIG.sounds
	if not c.killOn and not force then return end
	Util.sound(Sounds.choice(c.killName, c.killId, c.killFile), c.killVolume, c.killPitch)
end

-- start the downloads for what is selected, so the first hit already has its sound
function Sounds.prefetch()
	local c = CONFIG.sounds
	for _, name in { c.hitName, c.killName } do
		if name and name ~= "Default" then Assets.get("sounds/" .. name .. ".ogg") end
	end
end

-- =========================================================================
-- 7  KILLFEED
-- Pooled rows. Rows are reused rather than created per kill, so a busy round
-- does not allocate, and a stale row can never outlive its tween.
-- =========================================================================
local Killfeed = {}
Killfeed.rows = {}   -- oldest first: the newest kill is the bottom row, like CS:GO
local TextService = game:GetService("TextService")
local ROW_H, ICON_W, ICON_H, GAP = 30, 66, 22, 4
local WHITE = color(1, 1, 1)

function Killfeed.ensure()
	if Killfeed.gui and Killfeed.gui.Parent then return end
	local gui = Util.gui("VS_Killfeed")
	Killfeed.gui = gui
	Killfeed.holder = Util.new("Frame", { Name = "Feed", BackgroundTransparency = 1, Size = UDim2.fromOffset(520, 380) }, gui)
	Killfeed.layoutKey = nil
	Killfeed.layout()
end

-- Where the feed sits: a corner of the screen and an offset from it. Cheap enough to run every frame, so the menu changes apply live.
function Killfeed.layout()
	local c = CONFIG.killfeed
	local key = c.corner .. "|" .. c.offsetX .. "|" .. c.offsetY
	if Killfeed.layoutKey == key or not Killfeed.holder then return end
	Killfeed.layoutKey = key
	local right, bottom = c.corner:find("Right") ~= nil, c.corner:find("Bottom") ~= nil
	Killfeed.holder.AnchorPoint = Vector2.new(right and 1 or 0, bottom and 1 or 0)
	Killfeed.holder.Position = UDim2.new(right and 1 or 0, right and -c.offsetX or c.offsetX, bottom and 1 or 0, bottom and -c.offsetY or c.offsetY)
end

local function roleColour(role)
	local c = CONFIG.killfeed
	role = tostring(role):lower()
	if role == "murderer" then return c.murdererColour end
	if role == "sheriff" or role == "hero" then return c.sheriffColour end
	return c.innocentColour
end

-- The icon for a default weapon: a flat, blocky shape drawn from rectangles (x, y, width, height in a 64x22 box, drawn pointing left and mirrored when placed so it points right).
local GLYPHS = {
	Knife = { {2, 5, 4, 2}, {6, 5, 8, 4}, {14, 5, 12, 6}, {26, 5, 8, 8}, {34, 3, 3, 13}, {37, 7, 17, 6}, {54, 6, 4, 8} },
	Gun = { {4, 5, 38, 7}, {4, 3, 4, 2}, {42, 5, 6, 10}, {28, 12, 16, 4}, {40, 12, 9, 10}, {26, 12, 2, 6}, {26, 18, 10, 2} },
}

-- The icons are real anti-aliased textures (tools/make_killfeed_icons.py), written to MM2Hub/kf_<name>.png once and loaded with
-- getcustomasset. Without file support the rectangle shapes below are drawn instead.
Killfeed.ICON_DATA = {
	knife = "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",
	gun = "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",
	skull = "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",
	thrown = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAIMUlEQVR42u2abYycVRXHf+fe+8zO7G4pC3R5URKjQmJtiVJKF0G6BaMJokB0iCIC20JBMPpF5Is63RCjQTAmJoJLl22MCu5+UKIWY0i6VUmBtiAvKUjSgDEEaZHSpduZnefee/zwzGx3+7LsdmZLCfNPNpnJPHvnnnP/55z/OXeghRZaaKGFFlpooYUWWmihhfcfpP5Ch4uWRbuE3m496tVGa/8vI1FAW+59LzBAFRFB9R83XAHajZjX0GBQM/sTlCjZ89KFiUr1Qw+yqj+IoMc7D9wB4xlBpYwqYOa2ipp6QEVUTiR55TSBn2gsWpGRcFw7IDNAFuIkIcR9qLoG1lOsgRBPeq+EgFNFGNn3EGd0ngwsRUwVVI4mmiAmhPgqqf5UQWAkHrUnFYGiYXSxNM3aXqJIfzyuT0QV0U0r3TEtgwqCFg0jTVhx0S6hd3OWAOdieKlk6B01smqzzxxRcjz73ysJYTmpGtAIYiDW1jWSvTaCqKCioBYkoNFMstKIoOppTwqk4Rk++YEh6Nf6/uTdP/GSYWSHyNVZstQdt51MdeIaUl1LYpdgGtxiiNCRg7fKY+TdCpYO/It1JZH+LBRcs2jL6ErL7m6tGzJzpqwxbt1ircekPnXzWRDXsK98HfnkdPAwNhExxKMmd9RImzX4yhsYf5Gc88BOLZVM3fiGGVBPVFNLXV1XzOSoOs0zw2/6FFFvIcQvUUjaGU/BhwAIIqaBzUWcERJTxsul0rP+cdVDy3JTQkC3rT2FhM8yke6S84cePdjLh43vf776BYLeSuQz5CyMV0HVo2KRBvelqlhR2lzEc5WsWP8n3bTSTXV8Qw6YVI9P9S1CkzsI/lpy7lQSA29X75SeB36gw0VLcbFOi+/n15xEar9KGm4mMUtRYLyqIBHBNOVAFMUSKCSOCX+j9AwN6ra1iZw3kB5BCmdJiOLi2WXtkR3Cni7DhXuEfZ0bOan9UnbvhxhTrLGIVEnch/nj6a/XWaDb13wUZDVBryfvzmDCQ9lHjChgm5xWUxbmE8ard0jP0F0zGd9QCOgLqxfwpr4BaogYBIOq58S8o+K/J8sHf6hP33whMdyE1y9TcB3sTyFtQnwfmZopXYWE8fRuWTF4+5FoP50Bj113MWo6IeyBBEhneLz2ebAnkEjA8GOsPZdKqogYFCUxEONrGPMcVj5HzsK+Jsb3kY33dBUc5XSDLB/s000r3Wz0iOjfb3gYsIjGuSh+RMZx0oGYy6j6LCvUahxOoM3BeAoQmhbfMxm/MO+opBtZfuYVQJwqdmZCRt3MeJnDn0f1ZIL+mRBfIO/IlFr9U1X2p6H2tJ1n4wOdOUc53Uqu62qkP7AOZqtEHfBrVM7EqifOQnaZqARxiO6lLbeBkJ5Awf2ICR8m++iM5pb5hhIoJJYQX8JXL5cV94yrlsxcGh5pWMY+++oZ7I8votpOUOYtxg8ndHLOIOymml4gF/1qpw4X7WyU6PQcUK/Xs577jRoWdRtZMlKd3MuWvrvoyN3OWMWDuGNgvMcZS2LKiFwsy9Zv19JKJ/0zZ/yGGKBaMrBD6lJSX74+z//spRhzGkELRO4hDcm8xbuiiAZUHAtykIaIj5fLBUOPzKbczTwRmul7h4sWQKS/puZuPY1qei1vxJtw5myMAe+h6uNkJWiu5RGIWOPoyDkqIRD0EdTcLRcMbq7pe0+jY/EjnfqUbm0x6tfi9WsUklOoeJjwEZGYlcUmn7xqBJSctRQSKKd7SeyDGDsgn7jv6YP319hM8PD9hIhI1G2rVyH2FqrplbQnOapV2FsJyKSaM001XQmgQiExJBaq/mWiDtHetkGW3vufaTOEGiub7gAtlYyIRH2872ck7ttEBR9hrFJTc2KbHt8QAUtnYrN3cSsh/JJOHZaPDbydGV60cGCG0NSboSmtbcKyAc8Tq/tYkBvkzUq19qRF5zgsfUe9X4tvYxwdCVR8xMlGnPkF59z/l7qYyWTtaBARnbersUO29njfc3TklrA/BWPmdJxI7WJsws8uvit+DCsPAQOybP32A48VLYzEuc4XG2PA6A1nkbNdEO7EyCJ8rFk0u0FBNoRkvDa37EHVHrL9vKMW369gZQMaN8iyB/59uBnhsZkK1yY4+revn421V4F6lLFaohPeaSwXJWbW1+WyAQ0TYL5Czl1GxccD3aJ4jHmORO6jo/A7OfvnY/MV30eRBCWf3QzFFGO6iIwRo2KBg8/DiNaoDKIdQH56k2V2keo4bZPkCXQkFh//KucPXj5Jmk0rHaO9sRkZveEQ0OGi5YOFZXjtJpFANF/EmYQ0CFq7ABRRlIBiMLKAxAgxbAd9hlCb0RM92EvIudtIfYGAARQnILxFIksY27lrtlPkY8aA2maenKLxL+HUzu/w+vgBhluBzlxWFit+K87ey77KH+TTv90zzZlPrBES813KGmuzfSFEz8JCF+MT35BVm7+vm0oOjpMfSEyb4K6rzf6Kw5GtN96N8C0S40Cg6ssY8zBG7pNz7988VTiBwLqS8PEsieljfU+Qt8sp+1hrjwN5q6T6Ej2DS+ajrM1LM6RPrl6CleXZG7tFzht4cdoF5kGlSjeVnKzq97ptzTXk3G/YW5lAxKIK3R2OPeWN0jP0+aNpX+c5CR6xH3geeP6Q6ywZCXAYA1b1B1WELWO/p9q5k1PaP8JEgGqAt6uPkrffVEVYt/g9wgAtGUZHsyTY2zurK+bJ0pqNxG8nAm1mg5wzsIX3C/RwOUZVVFU4rn4hMn/00vq1GAC7u1VEAi200EILLbTQQgsttNDCu43/AxvzFI5JulH+AAAAAElFTkSuQmCC",
	air = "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",
	wall = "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",
}
Killfeed.assets = {}
function Killfeed.iconAsset(name)
	local known = Killfeed.assets[name]
	if known ~= nil then return known or nil end
	local url = false
	local decode = (crypt and crypt.base64decode) or base64decode or base64_decode
	if decode and writefile and getcustomasset and Killfeed.ICON_DATA[name] then
		pcall(function()
			if isfolder and makefolder and not isfolder("MM2Hub") then makefolder("MM2Hub") end
			local path = "MM2Hub/kf_" .. name .. ".png"
			writefile(path, decode(Killfeed.ICON_DATA[name]))
			url = getcustomasset(path)
		end)
	end
	Killfeed.assets[name] = url
	return url or nil
end

function Killfeed.picture(name, parent, width, height, position)
	local url = Killfeed.iconAsset(name)
	if not url then return nil end
	return Util.new("ImageLabel", {
		Name = "Icon_" .. name, BackgroundTransparency = 1, Image = url, ScaleType = Enum.ScaleType.Fit,
		Size = UDim2.fromOffset(width, height), Position = position or UDim2.new(),
	}, parent)
end

function Killfeed.glyph(kind, parent)
	local holder = Util.new("Frame", { Name = "Icon", BackgroundTransparency = 1, Size = UDim2.fromOffset(ICON_W, ICON_H) }, parent)
	if Killfeed.picture(kind == "Gun" and "gun" or "knife", holder, ICON_W, ICON_H) then return holder end
	for _, r in GLYPHS[kind] or GLYPHS.Knife do
		Util.new("Frame", {
			BackgroundColor3 = WHITE, BorderSizePixel = 0,
			Position = UDim2.fromOffset(64 - r[1] - r[3], r[2]), Size = UDim2.fromOffset(r[3], r[4]),
		}, holder)
	end
	return holder
end

-- A weapon model drawn flat and white from the side: lit by ambient light only, so it is a pure silhouette. The long axis runs left to right
-- with the handle end (the grip point, else the heavier end) on the left and hanging down, so the weapon points right, so weapons face left the way CS:GO icons do.
function Killfeed.silhouette(model, parent)
	local center, size = model:GetBoundingBox()
	local axes = { { center.RightVector, size.X }, { center.UpVector, size.Y }, { center.LookVector, size.Z } }
	table.sort(axes, function(a, b) return a[2] > b[2] end)
	local long, mid, short = axes[1], axes[2], axes[3]
	local alongLong, alongMid, volume = 0, 0, 0
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			local v = part.Size.X * part.Size.Y * part.Size.Z
			local offset = part.Position - center.Position
			alongLong += v * offset:Dot(long[1]); alongMid += v * offset:Dot(mid[1]); volume += v
		end
	end
	-- a weapon is usually one mesh, so its parts say nothing about which end is the handle; the grip point does
	local grip = model:GetAttribute("grip")
	if typeof(grip) == "Vector3" then
		local offset = grip - center.Position
		alongLong, alongMid = offset:Dot(long[1]), offset:Dot(mid[1])
	end
	local up = (alongMid > 0 and -mid[1] or mid[1])            -- the handle hangs down
	local side = short[1]
	local right = (-side):Cross(up)
	if (right:Dot(long[1]) * alongLong) > 0 then side = -side end   -- handle end to the left, tip to the right
	local fov = 12
	local t = math.tan(math.rad(fov / 2))
	local aspect = ICON_W / ICON_H
	local dist = math.max(long[2] / 2 * 1.1 / (t * aspect), mid[2] / 2 * 1.1 / t) + short[2] / 2
	local view = Util.new("ViewportFrame", {
		Name = "Icon", BackgroundTransparency = 1, Size = UDim2.fromOffset(ICON_W, ICON_H),
		Ambient = WHITE, LightColor = color(0, 0, 0), LightDirection = Vector3.new(0, -1, 0),
	}, parent)
	local camera = Util.new("Camera", { FieldOfView = fov }, view)
	camera.CFrame = CFrame.lookAt(center.Position + side * dist, center.Position, up)
	view.CurrentCamera = camera
	model.Parent = view
	return view
end

-- Small flat icons for how a kill happened, drawn from rectangles in a 14x14 box: {x, y, w, h [, colour]}.
local CONDITIONS = {
	{ key = "thrown", tint = color(1, 0.74, 0.35), rects = { {0, 4, 4, 1}, {0, 8, 5, 1}, {1, 6, 3, 1}, {6, 5, 6, 3}, {11, 3, 2, 7}, {13, 5, 1, 3} } },
	{ key = "air", tint = color(0.48, 0.82, 1), rects = { {6, 1, 2, 1}, {5, 2, 4, 1}, {4, 3, 6, 1}, {3, 4, 8, 1}, {6, 5, 2, 8} } },
	{ key = "wall", tint = color(0.82, 0.82, 0.86), rects = { {0, 1, 14, 3}, {0, 5, 6, 3}, {7, 5, 7, 3}, {0, 9, 14, 3}, {3, 6, 9, 1, color(1, 0.55, 0.2)} } },
}
local COND_SIZE = 16
local SKULL = { {3, 1, 8, 6}, {2, 3, 10, 5}, {4, 8, 6, 4}, {4, 5, 2, 2, color(0.05, 0.05, 0.05)}, {8, 5, 2, 2, color(0.05, 0.05, 0.05)}, {6, 9, 1, 3, color(0.05, 0.05, 0.05)}, {8, 9, 1, 3, color(0.05, 0.05, 0.05)} }
local COND_STEP = COND_SIZE + 4

local function shorten(name)
	name = tostring(name)
	return #name > 18 and name:sub(1, 17) .. "~" or name
end

-- killer / victim are names; killerRole / victimRole tint them; weapon is "Knife" or "Gun"; key is the weapon's skin key if known.
-- tool is the killer's weapon at the moment of the kill: when the skin has no model of its own the icon is made from it.
-- conditions: { thrown = bool, air = bool, wall = bool } -- how it happened, drawn as small icons after the weapon.
function Killfeed.push(killer, victim, killerRole, victimRole, weapon, key, tool, conditions)
	local c = CONFIG.killfeed
	if not c.on and not Killfeed.forced then return end
	local solo = killer == nil -- the killer is not known: skull and victim only
	if solo and not c.unknown and not Killfeed.forced then return end
	Killfeed.ensure()
	local kind = weapon == "Gun" and "Gun" or "Knife"
	if not key and Killfeed.resolveKey then
		local player = Players:FindFirstChild(tostring(killer))
		if player then key = Killfeed.resolveKey(player, kind) end
	end
	local mine = (not solo and tostring(killer) == LP.Name) or tostring(victim) == LP.Name
	if c.mineOnly and not mine and not Killfeed.forced then return end
	local font, size = Enum.Font.GothamBold, c.size + 1
	local killerText, victimText = solo and "" or shorten(killer), shorten(victim)
	local function measure(text) return TextService:GetTextSize(text, size, font, Vector2.new(400, 100)).X end
	local kw, vw = solo and 0 or measure(killerText), measure(victimText)
	local pad = 10
	local shown = {}
	for _, cond in CONDITIONS do if c.conditions and conditions and conditions[cond.key] then table.insert(shown, cond) end end
	local gap = solo and 22 or (c.showIcons and (8 + ICON_W + 8) or 14) + (#shown > 0 and #shown * COND_STEP - 3 + (c.showIcons and 0 or 6) or 0)
	if solo then gap += #shown * COND_STEP end
	local width = pad + kw + gap + vw + pad

	local frame = Util.new("CanvasGroup", {
		Name = "Row", BackgroundColor3 = color(0, 0, 0), BackgroundTransparency = 1 - c.bg, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(width, ROW_H), GroupTransparency = 1,
	}, Killfeed.holder)
	Util.new("UICorner", { CornerRadius = UDim.new(0, 5) }, frame)
	if mine and c.highlight then
		Util.new("UIStroke", { Color = c.mineColour, Thickness = 1.8, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, frame)
	end
	local function name(text, x, w, role, align)
		Util.new("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(w, ROW_H),
			Font = font, TextSize = size, Text = text, TextColor3 = roleColour(role), TextXAlignment = align,
			TextStrokeTransparency = 0.75, TextStrokeColor3 = color(0, 0, 0),
		}, frame)
	end
	if not solo then name(killerText, pad, kw, killerRole, Enum.TextXAlignment.Left) end
	name(victimText, pad + kw + gap, vw, victimRole, Enum.TextXAlignment.Left)

	local now = os.clock()
	local row = { frame = frame, born = now, until_ = now + c.life, alive = true }
	if solo then
		local skull = Util.new("Frame", { Name = "Skull", BackgroundTransparency = 1, Position = UDim2.fromOffset(pad, (ROW_H - COND_SIZE) / 2), Size = UDim2.fromOffset(COND_SIZE, COND_SIZE) }, frame)
		if not Killfeed.picture("skull", skull, COND_SIZE, COND_SIZE) then
			for _, r in SKULL do
				Util.new("Frame", { BackgroundColor3 = r[5] or color(0.92, 0.92, 0.92), BorderSizePixel = 0, Position = UDim2.fromOffset(r[1] * COND_SIZE / 14, r[2] * COND_SIZE / 14), Size = UDim2.fromOffset(r[3] * COND_SIZE / 14, r[4] * COND_SIZE / 14) }, skull)
			end
		end
	elseif c.showIcons then
		local slot = Util.new("Frame", {
			Name = "Slot", BackgroundTransparency = 1, Position = UDim2.fromOffset(pad + kw + 8, (ROW_H - ICON_H) / 2),
			Size = UDim2.fromOffset(ICON_W, ICON_H),
		}, frame)
		row.slot = slot
		Killfeed.glyph(kind, slot)   -- stands in until the weapon's own picture has arrived
		-- Every weapon has a flat white silhouette in the repo (icons/weapons/<skin key>.png, made from the game's own item pictures).
		-- With silhouettes off, or no key, every weapon uses the default knife / gun one. If a picture is missing, a flat render of the
		-- weapon's model is tried, and the stand-in icon stays if there is none.
		local wanted = (c.silhouettes and key) or (kind == "Gun" and "DefaultGun" or "DefaultKnife")
		local function show(build)
			if not row.alive or not slot.Parent then return end
			for _, child in slot:GetChildren() do child:Destroy() end
			build()
		end
		local function picture()
			local url = Assets.cache["icons/" .. wanted]
			if url then show(function() Util.new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Image = url, ScaleType = Enum.ScaleType.Fit, Size = UDim2.fromOffset(ICON_W, ICON_H) }, slot) end) end
		end
		local function fromModel()
			if not (key and c.silhouettes and Killfeed.iconProvider) then return end
			task.spawn(function()
				local ok, model = pcall(Killfeed.iconProvider, key, kind, tool)
				if ok and model then
					if row.alive and slot.Parent then show(function() Killfeed.silhouette(model, slot) end) else model:Destroy() end
				end
			end)
		end
		if Assets.get("icons/" .. wanted, picture, fromModel) then picture() end
	end
	local conditionX = solo and (pad + 20) or (pad + kw + (c.showIcons and (8 + ICON_W + 5) or 8))
	for i, cond in shown do
		local holder = Util.new("Frame", {
			Name = "Cond_" .. cond.key, BackgroundTransparency = 1,
			Position = UDim2.fromOffset(conditionX + (i - 1) * COND_STEP, (ROW_H - COND_SIZE) / 2), Size = UDim2.fromOffset(COND_SIZE, COND_SIZE),
		}, frame)
		if not Killfeed.picture(cond.key, holder, COND_SIZE, COND_SIZE) then
			for _, r in cond.rects do
				Util.new("Frame", {
					BackgroundColor3 = r[5] or cond.tint, BorderSizePixel = 0,
					Position = UDim2.fromOffset(r[1] * COND_SIZE / 14, r[2] * COND_SIZE / 14), Size = UDim2.fromOffset(r[3] * COND_SIZE / 14, r[4] * COND_SIZE / 14),
				}, holder)
			end
		end
	end
	table.insert(Killfeed.rows, row)
	while #Killfeed.rows > c.max do
		local oldest = table.remove(Killfeed.rows, 1)
		oldest.alive = false
		oldest.frame:Destroy()
	end
end

function Killfeed.step(dt)
	local c = CONFIG.killfeed
	local now = os.clock()
	while #Killfeed.rows > c.max do
		local oldest = table.remove(Killfeed.rows, 1)
		oldest.alive = false
		oldest.frame:Destroy()
	end
	for i = #Killfeed.rows, 1, -1 do
		local row = Killfeed.rows[i]
		if now >= row.until_ then
			row.alive = false
			row.frame:Destroy()
			table.remove(Killfeed.rows, i)
		end
	end
	if not Killfeed.holder then return end
	Killfeed.layout()
	local right, bottom = c.corner:find("Right") ~= nil, c.corner:find("Bottom") ~= nil
	local holderW, holderH = Killfeed.holder.Size.X.Offset, Killfeed.holder.Size.Y.Offset
	local ease = 1 - math.exp(-(dt or 1 / 60) * 14)
	local n = #Killfeed.rows
	for i, row in Killfeed.rows do
		local fadeIn = math.clamp((now - row.born) / 0.18, 0, 1)
		local fadeOut = c.fadeOut and math.clamp((row.until_ - now) / 0.5, 0, 1) or 1
		row.frame.GroupTransparency = 1 - math.min(fadeIn, fadeOut)
		row.frame.BackgroundTransparency = 1 - c.bg
		row.frame.AnchorPoint = Vector2.new(right and 1 or 0, 0)
		-- the newest row is the one nearest the bottom of the feed, in every corner
		local target = bottom and (holderH - (n - i + 1) * (ROW_H + GAP) + GAP) or ((i - 1) * (ROW_H + GAP))
		row.y = row.y and row.y + (target - row.y) * ease or target
		local slide = (1 - fadeIn) ^ 2 * 40
		row.frame.Position = UDim2.fromOffset(right and (holderW + slide) or -slide, row.y)
	end
end

function Killfeed.clear()
	for _, row in Killfeed.rows do row.alive = false; row.frame:Destroy() end
	Killfeed.rows = {}
end

-- A few sample rows so the settings can be judged without waiting for a round.
function Killfeed.preview()
	Killfeed.forced = true
	local ok, err = pcall(function()
		Killfeed.push("Murderer", "Innocent", "Murderer", "Innocent", "Knife", "DefaultKnife")
		Killfeed.push("Sheriff", "Murderer", "Sheriff", "Murderer", "Gun", "Luger", nil, { wall = true })
		Killfeed.push("Murderer", LP.Name, "Murderer", "Innocent", "Knife", "TheSeer", nil, { thrown = true, air = true })
		Killfeed.push(nil, "Innocent", "Innocent", "Innocent", nil, nil, nil, { air = true })
	end)
	Killfeed.forced = false
	if not ok then warn("[visuals] killfeed preview: " .. tostring(err)) end
end

-- =========================================================================
-- 8  KILLSTREAK
-- =========================================================================
local Killstreak = {}
Killstreak.count = 0

function Killstreak.ensure()
	if Killstreak.label and Killstreak.label.Parent then return end
	local gui = Util.gui("VS_Streak")
	Killstreak.label = Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.12),
		Position = UDim2.fromScale(0, 0.18), Font = Enum.Font.GothamBlack,
		TextScaled = true, TextColor3 = color(1, 0.85, 0.3),
		TextStrokeTransparency = 0, TextTransparency = 1, Text = "",
	}, gui)
end

function Killstreak.add()
	local c = CONFIG.killstreak
	if not c.on then return end
	Killstreak.count += 1
	local word = c.tiers[Killstreak.count]
	-- past the top tier, keep showing the highest one named
	if not word then
		local best
		for n, w in pairs(c.tiers) do
			if Killstreak.count > n and (not best or n > best) then best, word = n, w end
		end
	end
	if not word or not c.announce then return end

	Killstreak.ensure()
	local label = Killstreak.label
	label.Text = word .. (Killstreak.count > 2 and ("  x" .. Killstreak.count) or "")
	label.TextTransparency = 0
	if c.sound then Sounds.kill() end

	local token = (Killstreak.token or 0) + 1
	Killstreak.token = token
	task.delay(c.holdFor, function()
		if Killstreak.token ~= token then return end
		TweenService:Create(label, TweenInfo.new(0.45), { TextTransparency = 1 }):Play()
	end)
end

function Killstreak.reset() Killstreak.count = 0 end

-- =========================================================================
-- 9  FLOATING DAMAGE NUMBERS
-- =========================================================================
local Damage = {}

function Damage.show(worldPosition, amount)
	local c = CONFIG.damage
	if not c.on then return end
	local crit = amount >= c.critAt
	local part = Util.new("Part", {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
		Transparency = 1, Size = Vector3.new(0.1, 0.1, 0.1),
		CFrame = CFrame.new(worldPosition + Vector3.new(
			(math.random() - 0.5) * c.spread, 0, (math.random() - 0.5) * c.spread)),
	}, Workspace)
	local billboard = Util.new("BillboardGui", {
		Size = UDim2.fromOffset(120, 50), AlwaysOnTop = true,
		LightInfluence = 0,
	}, part)
	local label = Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBlack, TextSize = crit and c.critSize or c.size,
		TextColor3 = crit and c.critColour or c.colour,
		TextStrokeTransparency = 0.2,
		Text = (crit and "-" or "-") .. tostring(math.floor(amount + 0.5)),
	}, billboard)

	TweenService:Create(part, TweenInfo.new(c.life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = part.CFrame + Vector3.new(0, c.rise, 0) }):Play()
	TweenService:Create(label, TweenInfo.new(c.life, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	game:GetService("Debris"):AddItem(part, c.life + 0.1)
end

-- =========================================================================
-- 10  VIEWMODEL EDITOR
-- Offsets the held tool relative to the camera. It edits the tool's Grip,
-- which is the only client-authoritative handle on where a tool sits, and
-- restores the original Grip on unload.
-- =========================================================================
local Viewmodel = {}
Viewmodel.grips = {}

function Viewmodel.heldTool()
	local char = LP.Character
	return char and char:FindFirstChildOfClass("Tool") or nil
end

function Viewmodel.apply()
	local c = CONFIG.viewmodel
	if not c.on then return Viewmodel.off() end
	local tool = Viewmodel.heldTool()
	if not tool then return end

	if Viewmodel.grips[tool] == nil then Viewmodel.grips[tool] = tool.Grip end
	local base = Viewmodel.grips[tool]
	local sway, bob = 0, 0
	if c.sway > 0 or c.bob > 0 then
		local char = LP.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local speed = root and root.AssemblyLinearVelocity.Magnitude or 0
		local t = os.clock()
		sway = math.sin(t * 6) * c.sway * math.min(speed / 16, 1)
		bob = math.abs(math.cos(t * 6)) * c.bob * math.min(speed / 16, 1)
	end

	tool.Grip = base
		* CFrame.new(c.x + sway, c.y + bob, c.z)
		* CFrame.Angles(math.rad(c.pitch), math.rad(c.yaw), math.rad(c.roll))
	if c.scale ~= 1 then
		local handle = tool:FindFirstChild("Handle")
		if handle and not Viewmodel.scaled then
			Viewmodel.scaled = { part = handle, size = handle.Size }
			handle.Size = handle.Size * c.scale
		end
	end
	if c.fov and c.fov > 0 then Util.set(Camera, "FieldOfView", c.fov) end
end

function Viewmodel.off()
	for tool, grip in pairs(Viewmodel.grips) do
		if tool and tool.Parent then pcall(function() tool.Grip = grip end) end
	end
	Viewmodel.grips = {}
	if Viewmodel.scaled and Viewmodel.scaled.part then
		pcall(function() Viewmodel.scaled.part.Size = Viewmodel.scaled.size end)
		Viewmodel.scaled = nil
	end
end

-- =========================================================================
-- 11  CAMERA EFFECTS -- shake and FOV punch, driven by kill/hit events
-- =========================================================================
local CameraFx = {}
CameraFx.shake = 0
CameraFx.punch = 0

function CameraFx.kick(amount)
	local c = CONFIG.camera
	if not c.on then return end
	if c.shakeOnKill then CameraFx.shake = math.min(CameraFx.shake + (amount or c.shakeAmount), 3) end
	if c.fovPunch then CameraFx.punch = c.punchAmount end
end

function CameraFx.step(dt)
	local c = CONFIG.camera
	if not c.on then return end
	if CameraFx.shake > 0.001 then
		local s = CameraFx.shake
		Camera.CFrame = Camera.CFrame * CFrame.Angles(
			math.rad((math.random() - 0.5) * s),
			math.rad((math.random() - 0.5) * s),
			math.rad((math.random() - 0.5) * s * 0.5))
		CameraFx.shake = Util.ease(CameraFx.shake, 0, 0.18, dt)
	end
	if CameraFx.punch > 0.01 then CameraFx.punch = Util.ease(CameraFx.punch, 0, 0.22, dt) else CameraFx.punch = 0 end
end

-- The one place the camera's field of view is written. The kill punch used to add to it every frame and nothing
-- took it off again, so each kill left the view wider until it hit the cap. Now: field of view = base + punch, where
-- base is the slider (when on) or whatever the game/other features last set.
local Fov = { base = 70, last = nil, wasOn = false }

function Fov.step()
	local c = CONFIG.fov
	local cur = Camera.FieldOfView
	local punch = (CONFIG.camera.on and CameraFx.punch > 0.01) and CameraFx.punch or 0
	if c.on then
		if not Fov.wasOn then Fov.base = Fov.last and Fov.base or cur end   -- remember what to go back to
	else
		if Fov.wasOn then
			Fov.wasOn, Fov.last = false, nil
			Camera.FieldOfView = Fov.base
			return
		end
		if Fov.last == nil or math.abs(cur - Fov.last) > 1e-3 then Fov.base = cur end   -- someone else moved it
	end
	Fov.wasOn = c.on
	local want = math.clamp((c.on and c.value or Fov.base) + punch, 1, 120)
	if math.abs(want - cur) > 1e-4 then Camera.FieldOfView = want end
	Fov.last = (c.on or punch > 0) and want or nil
end

function Fov.off()
	if Fov.wasOn or Fov.last then pcall(function() Camera.FieldOfView = Fov.base end) end
	Fov.wasOn, Fov.last = false, nil
end

-- =========================================================================
-- 12  ROUND START AND END ANIMATIONS
-- =========================================================================
local Rounds = {}

function Rounds.play(kind, text, subtitle)
	local c = CONFIG.rounds
	if not c.on then return end
	local style = kind == "start" and c.startAnim or c.endAnim
	if style == "None" then return end

	local gui = Util.gui("VS_Round")
	local cover = Util.new("Frame", {
		BackgroundColor3 = color(0, 0, 0), BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = style == "Fade" and 0 or 1,
	}, gui)
	local title = Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.14),
		Position = UDim2.fromScale(0, 0.4), Font = Enum.Font.GothamBlack,
		TextScaled = true, TextColor3 = color(1, 1, 1), Text = text or "",
		TextStrokeTransparency = 0.4,
	}, gui)
	local sub = subtitle and Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.06),
		Position = UDim2.fromScale(0, 0.55), Font = Enum.Font.GothamMedium,
		TextScaled = true, TextColor3 = color(0.8, 0.85, 0.95), Text = subtitle,
	}, gui) or nil

	local half = TweenInfo.new(c.duration / 2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	if style == "Sweep" then
		cover.Size = UDim2.fromScale(0, 1)
		cover.BackgroundTransparency = 0.15
		TweenService:Create(cover, half, { Size = UDim2.fromScale(1, 1) }):Play()
		task.delay(c.duration / 2, function()
			TweenService:Create(cover, half, { Position = UDim2.fromScale(1, 0) }):Play()
		end)
	elseif style == "Zoom" then
		title.TextTransparency = 1
		title.Size = UDim2.fromScale(2, 0.3)
		TweenService:Create(title, half, { Size = UDim2.fromScale(1, 0.14), TextTransparency = 0 }):Play()
	elseif style == "Shatter" then
		-- cheap shatter: a grid of panels flying apart, no assets needed
		cover.BackgroundTransparency = 1
		for i = 1, 24 do
			local shard = Util.new("Frame", {
				BackgroundColor3 = color(0.05, 0.06, 0.09), BorderSizePixel = 0,
				Size = UDim2.fromScale(1 / 6, 1 / 4),
				Position = UDim2.fromScale(((i - 1) % 6) / 6, math.floor((i - 1) / 6) / 4),
			}, cover)
			TweenService:Create(shard, TweenInfo.new(c.duration, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
				Position = shard.Position + UDim2.fromScale((math.random() - 0.5) * 1.6, (math.random() - 0.5) * 1.6),
				Rotation = (math.random() - 0.5) * 120,
				BackgroundTransparency = 1,
			}):Play()
		end
	else -- Fade
		TweenService:Create(cover, TweenInfo.new(c.duration), { BackgroundTransparency = 1 }):Play()
	end

	task.delay(c.duration * 0.7, function()
		for _, l in { title, sub } do
			if l then TweenService:Create(l, TweenInfo.new(0.4), { TextTransparency = 1 }):Play() end
		end
	end)
	task.delay(c.duration + 0.6, function() pcall(function() gui:Destroy() end) end)
end

-- =========================================================================
-- 13  VICTORY SCREEN
-- =========================================================================
local Victory = {}

function Victory.show(titleText, subtitleText, tint)
	local c = CONFIG.victory
	if not c.on then return end
	tint = tint or color(1, 0.82, 0.3)

	local gui = Util.gui("VS_Victory")
	local back = Util.new("Frame", {
		BackgroundColor3 = color(0, 0, 0), BackgroundTransparency = 1,
		BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
	}, gui)
	TweenService:Create(back, TweenInfo.new(0.4), { BackgroundTransparency = 0.45 }):Play()

	local banner = Util.new("Frame", {
		BackgroundColor3 = color(0.05, 0.06, 0.09), BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(c.style == "Minimal" and 0.4 or 0, 0.18),
	}, gui)
	Util.new("UICorner", { CornerRadius = UDim.new(0, 8) }, banner)
	Util.new("UIStroke", { Color = tint, Thickness = 2, Transparency = 0.2 }, banner)

	local title = Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.6),
		Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = tint,
		Text = titleText or "VICTORY", TextTransparency = 1,
	}, banner)
	local sub = Util.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.34),
		Position = UDim2.fromScale(0, 0.62), Font = Enum.Font.GothamMedium,
		TextScaled = true, TextColor3 = color(0.85, 0.9, 1),
		Text = subtitleText or "", TextTransparency = 1,
	}, banner)

	local grow = TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(banner, grow, { Size = UDim2.fromScale(0.52, 0.18) }):Play()
	TweenService:Create(title, TweenInfo.new(0.5), { TextTransparency = 0 }):Play()
	TweenService:Create(sub, TweenInfo.new(0.7), { TextTransparency = 0 }):Play()

	if c.confetti and c.style ~= "Minimal" then
		for i = 1, 60 do
			local bit = Util.new("Frame", {
				BackgroundColor3 = Color3.fromHSV(math.random(), 0.8, 1), BorderSizePixel = 0,
				Size = UDim2.fromOffset(math.random(4, 9), math.random(8, 16)),
				Position = UDim2.fromScale(math.random(), -0.1),
				Rotation = math.random(0, 360),
			}, gui)
			TweenService:Create(bit, TweenInfo.new(c.duration * (0.6 + math.random() * 0.6),
				Enum.EasingStyle.Linear), {
				Position = UDim2.fromScale(bit.Position.X.Scale + (math.random() - 0.5) * 0.3, 1.1),
				Rotation = bit.Rotation + math.random(-360, 360),
				BackgroundTransparency = 1,
			}):Play()
		end
	end

	task.delay(c.duration, function()
		TweenService:Create(back, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(banner, TweenInfo.new(0.4), { Size = UDim2.fromScale(0, 0.18) }):Play()
		task.wait(0.6)
		pcall(function() gui:Destroy() end)
	end)
end

-- =========================================================================
-- 14  CINEMATIC MODE
-- =========================================================================
local Cinematic = {}

function Cinematic.apply()
	local c = CONFIG.cinematic
	if not c.on then return Cinematic.off() end

	if not Cinematic.gui or not Cinematic.gui.Parent then
		local gui = Util.gui("VS_Cinematic")
		Cinematic.gui = gui
		Cinematic.top = Util.new("Frame", {
			BackgroundColor3 = color(0, 0, 0), BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 0), Position = UDim2.fromScale(0, 0),
		}, gui)
		Cinematic.bottom = Util.new("Frame", {
			BackgroundColor3 = color(0, 0, 0), BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 1),
			Size = UDim2.fromScale(1, 0), Position = UDim2.fromScale(0, 1),
		}, gui)
		Cinematic.grain = Util.new("Frame", {
			BackgroundColor3 = color(0.5, 0.5, 0.5), BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		}, gui)
	end

	local bar = c.bars and c.barSize or 0
	local info = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	TweenService:Create(Cinematic.top, info, { Size = UDim2.fromScale(1, bar) }):Play()
	TweenService:Create(Cinematic.bottom, info, { Size = UDim2.fromScale(1, bar) }):Play()
	Cinematic.grain.BackgroundTransparency = c.grain and (1 - c.grainAmount) or 1

	if c.hideUi then Cinematic.setCoreUi(false) end
	if c.fov and c.fov > 0 then Util.set(Camera, "FieldOfView", c.fov) end
end

function Cinematic.setCoreUi(enabled)
	local StarterGui = game:GetService("StarterGui")
	for _, which in { "PlayerList", "Chat", "Health", "Backpack" } do
		pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType[which], enabled) end)
	end
end

function Cinematic.step(dt)
	local c = CONFIG.cinematic
	if not c.on then return end
	if c.grain and Cinematic.grain then
		-- flicker the grain so it reads as film rather than a flat grey veil
		Cinematic.grain.BackgroundTransparency = 1 - (c.grainAmount * (0.6 + math.random() * 0.4))
	end
	if c.smoothing > 0 then
		Cinematic.last = Cinematic.last or Camera.CFrame
		Cinematic.last = Cinematic.last:Lerp(Camera.CFrame,
			1 - (1 - math.min(c.smoothing, 0.99)) ^ math.max(dt * 60, 0.001))
		Camera.CFrame = Cinematic.last
	else
		Cinematic.last = nil
	end
end

function Cinematic.off()
	if Cinematic.gui then
		local info = TweenInfo.new(0.35)
		if Cinematic.top then TweenService:Create(Cinematic.top, info, { Size = UDim2.fromScale(1, 0) }):Play() end
		if Cinematic.bottom then TweenService:Create(Cinematic.bottom, info, { Size = UDim2.fromScale(1, 0) }):Play() end
		if Cinematic.grain then Cinematic.grain.BackgroundTransparency = 1 end
	end
	Cinematic.last = nil
	Cinematic.setCoreUi(true)
end

-- =========================================================================
-- 15  PHOTO MODE -- freecam with filters
-- Takes the camera to Scriptable and flies it on WASD/QE. Restores the
-- camera type, subject and FOV on exit, which is what makes it safe to
-- toggle mid-round.
-- =========================================================================
local Photo = {}
Photo.move = Vector3.zero
Photo.look = Vector2.zero
Photo.fast = false

Photo.FILTERS = {
	None   = nil,
	Noir   = { Saturation = -1, Contrast = 0.35, Brightness = 0, TintColor = color(1, 1, 1) },
	Warm   = { Saturation = 0.15, Contrast = 0.12, Brightness = 0.03, TintColor = color(1, 0.92, 0.82) },
	Cold   = { Saturation = -0.1, Contrast = 0.16, Brightness = 0, TintColor = color(0.82, 0.9, 1) },
	Vivid  = { Saturation = 0.45, Contrast = 0.2, Brightness = 0.02, TintColor = color(1, 1, 1) },
	Dream  = { Saturation = 0.25, Contrast = -0.1, Brightness = 0.08, TintColor = color(1, 0.94, 1) },
	Horror = { Saturation = -0.55, Contrast = 0.4, Brightness = -0.06, TintColor = color(0.82, 1, 0.85) },
}

function Photo.set(on)
	local c = CONFIG.photo
	c.on = on and true or false

	if c.on then
		Photo.savedType = Camera.CameraType
		Photo.savedSubject = Camera.CameraSubject
		Photo.savedFov = Camera.FieldOfView
		Camera.CameraType = Enum.CameraType.Scriptable
		Photo.cf = Camera.CFrame
		if c.hideUi then Cinematic.setCoreUi(false) end
		if c.hideCharacter then Photo.setCharacter(false) end
		Photo.filter()
		Photo.dof()
	else
		if Photo.savedType then
			Camera.CameraType = Photo.savedType
			Camera.CameraSubject = Photo.savedSubject
			Camera.FieldOfView = Photo.savedFov
		end
		if Photo.grade then Photo.grade.Enabled = false end
		if Photo.dofFx then Photo.dofFx.Enabled = false end
		Cinematic.setCoreUi(true)
		Photo.setCharacter(true)
		Photo.move, Photo.look = Vector3.zero, Vector2.zero
	end
end

function Photo.setCharacter(visible)
	local char = LP.Character
	if not char then return end
	for _, part in char:GetDescendants() do
		if part:IsA("BasePart") or part:IsA("Decal") then
			if visible then
				if Photo.hidden and Photo.hidden[part] then
					pcall(function() part.Transparency = Photo.hidden[part] end)
				end
			else
				Photo.hidden = Photo.hidden or {}
				if Photo.hidden[part] == nil then Photo.hidden[part] = part.Transparency end
				pcall(function() part.Transparency = 1 end)
			end
		end
	end
	if visible then Photo.hidden = nil end
end

function Photo.filter()
	local c = CONFIG.photo
	local spec = Photo.FILTERS[c.filter]
	if not Photo.grade or not Photo.grade.Parent then
		Photo.grade = Util.new("ColorCorrectionEffect", { Name = "VS_PhotoGrade" }, Lighting)
	end
	if not spec then Photo.grade.Enabled = false return end
	Photo.grade.Enabled = true
	for k, v in pairs(spec) do Photo.grade[k] = v end
end

function Photo.dof()
	local c = CONFIG.photo
	if not Photo.dofFx or not Photo.dofFx.Parent then
		Photo.dofFx = Util.new("DepthOfFieldEffect", { Name = "VS_PhotoDof" }, Lighting)
	end
	Photo.dofFx.Enabled = c.dof == true
	Photo.dofFx.FocusDistance = c.focus
	Photo.dofFx.InFocusRadius = 20
	Photo.dofFx.FarIntensity = math.clamp(c.blur, 0, 1)
	Photo.dofFx.NearIntensity = 0
end

function Photo.step(dt)
	local c = CONFIG.photo
	if not c.on or Camera.CameraType ~= Enum.CameraType.Scriptable then return end
	local speed = (Photo.fast and c.fastSpeed or c.speed) * dt
	local cf = Photo.cf or Camera.CFrame
	-- yaw around world up, pitch around local right: no roll drift over time
	local yaw = CFrame.Angles(0, -Photo.look.X * c.sensitivity * dt, 0)
	local pitch = CFrame.Angles(-Photo.look.Y * c.sensitivity * dt, 0, 0)
	cf = CFrame.new(cf.Position) * yaw * (cf - cf.Position) * pitch
	cf = cf * CFrame.new(Photo.move * speed)
	Photo.cf = cf
	Camera.CFrame = cf
	Photo.look = Vector2.zero
end

function Photo.bindInput()
	local keys = {
		[Enum.KeyCode.W] = Vector3.new(0, 0, -1), [Enum.KeyCode.S] = Vector3.new(0, 0, 1),
		[Enum.KeyCode.A] = Vector3.new(-1, 0, 0), [Enum.KeyCode.D] = Vector3.new(1, 0, 0),
		[Enum.KeyCode.E] = Vector3.new(0, 1, 0), [Enum.KeyCode.Q] = Vector3.new(0, -1, 0),
	}
	Util.connect(UserInputService.InputBegan, function(input, typing)
		if typing then return end
		if input.KeyCode == CONFIG.photo.key then return Photo.set(not CONFIG.photo.on) end
		if not CONFIG.photo.on then return end
		if keys[input.KeyCode] then Photo.move += keys[input.KeyCode] end
		if input.KeyCode == Enum.KeyCode.LeftShift then Photo.fast = true end
	end)
	Util.connect(UserInputService.InputEnded, function(input)
		if keys[input.KeyCode] then Photo.move -= keys[input.KeyCode] end
		if input.KeyCode == Enum.KeyCode.LeftShift then Photo.fast = false end
	end)
	Util.connect(UserInputService.InputChanged, function(input)
		if not CONFIG.photo.on then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			Photo.look += Vector2.new(input.Delta.X, input.Delta.Y)
		elseif input.UserInputType == Enum.UserInputType.MouseWheel then
			CONFIG.photo.focus = math.max(1, CONFIG.photo.focus + input.Position.Z * 5)
			Photo.dof()
		end
	end)
end

-- =========================================================================
-- EVENTS -- what drives the killfeed, streaks, damage numbers and camera kick
--
-- There is no reliable client-side "who killed whom" in MM2, so this watches
-- Humanoid.Died on every character and attributes the kill to the nearest
-- player holding a weapon at the moment of death. That is a heuristic. It is
-- right most of the time and wrong for long-range gun kills across a map.
-- Visuals.onKill() is exposed so you can feed it real data if you have a
-- better source, and the heuristic can be turned off with CONFIG.events.auto.
-- =========================================================================
local Events = {}
CONFIG.events = { auto = true, radius = 60 }

function Events.roleOf(player)
	-- no role source of our own; let the host supply one if it has it
	if Events.roleProvider then
		local ok, role = pcall(Events.roleProvider, player)
		if ok and role then return role end
	end
	return "Innocent"
end

-- The skin key of the weapon a player has equipped: the game keeps it on the player as EquippedKnife / EquippedGun. A host can override
-- this per player (the skin changer does for you, since what you equip is not what you show).
function Events.weaponKey(player, kind)
	if Events.weaponResolver then
		local ok, key = pcall(Events.weaponResolver, player, kind)
		if ok and key then return key end
	end
	return player:GetAttribute(kind == "Gun" and "EquippedGun" or "EquippedKnife")
end
Killfeed.resolveKey = Events.weaponKey

-- The role the host reports for a player, or nil when it does not know (lobby, no provider): "No Role" counts as unknown.
function Events.rawRole(player)
	if not Events.roleProvider then return nil end
	local ok, role = pcall(Events.roleProvider, player)
	if ok and role and role ~= "No Role" then return role end
	return nil
end

-- Who killed the victim, found from roles: the murderer killed most people, and the sheriff or hero killed the murderer. The nearest
-- of those holding a weapon wins (up to 300 studs: guns are long range); with nobody holding one, the murderer if there is exactly one.
-- Without role information it falls back to the nearest weapon holder within CONFIG.events.radius.
function Events.guessKiller(victimChar, victim)
	local root = victimChar:FindFirstChild("HumanoidRootPart")
	if not root then return nil, nil end
	local victimRole = victim and Events.rawRole(victim)
	local hasRoles = victimRole ~= nil
	local best, bestDist, weapon, bestTool
	local murderers = {}
	for _, player in Players:GetPlayers() do
		if player ~= victim then
			local role = hasRoles and Events.rawRole(player) or nil
			local plausible
			if not hasRoles then plausible = true
			elseif victimRole == "Murderer" then plausible = role == "Sheriff" or role == "Hero"
			else plausible = role == "Murderer" or role == "Sheriff" or role == "Hero" end
			if role == "Murderer" then table.insert(murderers, player) end
			local char = player.Character
			local tool = char and char:FindFirstChildOfClass("Tool")
			local theirRoot = char and char:FindFirstChild("HumanoidRootPart")
			if plausible and tool and theirRoot then
				local d = (theirRoot.Position - root.Position).Magnitude
				local limit = hasRoles and 300 or CONFIG.events.radius
				if d <= limit and (not bestDist or d < bestDist) then
					best, bestDist, weapon, bestTool = player, d, tool.Name, tool
				end
			end
		end
	end
	if not best and hasRoles and victimRole ~= "Murderer" and #murderers == 1 then best, weapon = murderers[1], "Knife" end
	return best, weapon, bestTool
end

-- Thrown knives carry the CollectionService tag "ThrowingKnife"; each has a HandleLink pointing at the thrower's knife handle. They are
-- remembered with their last position for a few seconds, because the knife is gone by the time Died fires.
Events.knives = {}
local function ownerOfTool(tool)
	local parent = tool and tool.Parent
	if not parent then return nil end
	return Players:GetPlayerFromCharacter(parent) or (parent:IsA("Backpack") and parent.Parent) or nil
end
function Events.trackKnife(model)
	local link = model:WaitForChild("HandleLink", 3)
	local handle = link and link.Value
	local tool = handle and handle:FindFirstAncestorOfClass("Tool")
	Events.knives[model] = { thrower = ownerOfTool(tool), tool = tool, seen = os.clock() }
end
function Events.stepKnives()
	local now = os.clock()
	for model, rec in Events.knives do
		local visual = model.Parent and (model:FindFirstChild("KnifeVisual") or model:FindFirstChild("BladePosition"))
		if visual and visual:IsA("BasePart") then rec.last, rec.seen = visual.Position, now end
		if now - rec.seen > 4 then Events.knives[model] = nil end
	end
end
-- a knife that was in flight within a second of the death and within 14 studs of the victim
function Events.knifeNear(position)
	local now = os.clock()
	for _, rec in Events.knives do
		if rec.last and now - rec.seen < 1.2 and (rec.last - position).Magnitude < 14 then return rec end
	end
	return nil
end
-- in the air: nothing solid within 4.6 studs under the root (standing it is about 3)
function Events.airborne(char, root)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	return Workspace:Raycast(root.Position, Vector3.new(0, -4.6, 0), params) == nil
end
-- a solid, visible part between the killer's head and the victim: the shot went through something
function Events.throughWall(killer, victimChar)
	local killerChar = killer and killer.Character
	local from = killerChar and (killerChar:FindFirstChild("Head") or killerChar:FindFirstChild("HumanoidRootPart"))
	local to = victimChar:FindFirstChild("HumanoidRootPart")
	if not from or not to then return false end
	local ignore = { killerChar, victimChar }
	local ok, passthrough = pcall(game:GetService("CollectionService").GetTagged, game:GetService("CollectionService"), "WeaponPassthrough")
	if ok then for _, part in passthrough do table.insert(ignore, part) end end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(from.Position, to.Position - from.Position, params)
	return hit ~= nil and hit.Instance.CanCollide and hit.Instance.Transparency < 0.9
end

function Events.onDied(player, char)
	if not CONFIG.events.auto then return end
	-- with a role source, a death of someone without a round role is the lobby or a round reset, not a kill
	if Events.roleProvider and not Events.rawRole(player) then return end
	local killer, weapon, tool = Events.guessKiller(char, player)
	local root = char:FindFirstChild("HumanoidRootPart")
	local conditions = {}
	local knife = root and Events.knifeNear(root.Position)
	-- the murderer's own knife can still be flying when they are shot; it did not kill them
	if knife and (knife.thrower == player or (Events.roleProvider and Events.rawRole(player) == "Murderer")) then knife = nil end
	if killer == player then killer, weapon, tool = nil, nil, nil end
	if knife then
		conditions.thrown = true
		if knife.thrower then killer, weapon, tool = knife.thrower, "Knife", knife.tool or tool end
	end
	if root then conditions.air = Events.airborne(char, root) end
	conditions.wall = weapon == "Gun" and not conditions.thrown and killer ~= nil and Events.throughWall(killer, char)
	Killfeed.push(
		killer and killer.Name or nil, player.Name,
		killer and Events.roleOf(killer) or "Innocent", Events.roleOf(player), weapon, nil, tool, conditions)
	if killer == LP then
		Killstreak.add()
		Sounds.kill()
		CameraFx.kick()
	end
	if player == LP then Killstreak.reset() end
end

function Events.watch(player)
	local function onChar(char)
		local humanoid = char:WaitForChild("Humanoid", 5)
		if not humanoid then return end

		Util.connect(humanoid.Died, function() Events.onDied(player, char) end)

		Util.connect(humanoid.HealthChanged, function(health)
			local previous = Events.health and Events.health[humanoid]
			Events.health = Events.health or {}
			Events.health[humanoid] = health
			if previous and health < previous then
				local amount = previous - health
				if CONFIG.damage.on then
					local root = char:FindFirstChild("HumanoidRootPart")
					if root then Damage.show(root.Position + Vector3.new(0, 2.5, 0), amount) end
				end
				if player ~= LP then Sounds.hit() end
			end
		end)
	end
	if player.Character then task.spawn(onChar, player.Character) end
	Util.connect(player.CharacterAdded, onChar)
end

function Events.install()
	local collection = game:GetService("CollectionService")
	for _, model in collection:GetTagged("ThrowingKnife") do task.spawn(Events.trackKnife, model) end
	Util.connect(collection:GetInstanceAddedSignal("ThrowingKnife"), function(model) task.spawn(Events.trackKnife, model) end)
	Util.connect(RunService.Heartbeat, Events.stepKnives)
	for _, player in Players:GetPlayers() do Events.watch(player) end
	Util.connect(Players.PlayerAdded, Events.watch)
end

-- =========================================================================
-- PUBLIC API
-- =========================================================================
local Visuals = {}
Visuals.CONFIG = CONFIG
Visuals.SKIES = SKIES
Visuals.LOOKS = LOOKS
Visuals.alive = false

function Visuals.applyAll()
	World.apply(); Sky.apply(); Weather.apply(); Textures.apply()
	Crosshair.apply(); Cinematic.apply()
end

function Visuals.init()
	if Visuals.alive then return Visuals end
	Visuals.alive = true
	-- anything an earlier copy of this suite left behind (it names everything VS_) would otherwise sit on top of ours
	for _, child in Lighting:GetChildren() do
		if child.Name:sub(1, 3) == "VS_" then pcall(function() child:Destroy() end) end
	end

	Events.install()
	Photo.bindInput()
	Visuals.applyAll()

	Util.connect(RunService.RenderStepped, function(dt)
		if not Visuals.alive then return end
		-- order matters: viewmodel and photo set the camera, effects nudge it
		if CONFIG.viewmodel.on then Viewmodel.apply() end
		Photo.step(dt)
		Cinematic.step(dt)
		CameraFx.step(dt)
		Fov.step()
		Killfeed.step(dt)
	end)
	return Visuals
end

-- convenience setters; each applies immediately
function Visuals.look(name) CONFIG.world.look = name; CONFIG.world.on = true; World.apply() end
function Visuals.sky(name) CONFIG.sky.name = name; CONFIG.sky.on = true; Sky.apply() end
function Visuals.kick(amount) CameraFx.kick(amount) end   -- the kill camera effect, for tests and scripts
function Visuals.weather(kind, amount)
	CONFIG.weather.kind = kind or CONFIG.weather.kind
	CONFIG.weather.amount = amount or CONFIG.weather.amount
	CONFIG.weather.on = true
	Weather.apply()
end
function Visuals.photoMode(on) Photo.set(on) end
function Visuals.cinematic(on) CONFIG.cinematic.on = on and true or false; Cinematic.apply() end
function Visuals.filter(name) CONFIG.photo.filter = name; Photo.filter() end

-- feed real events in if you have a better source than the heuristic
function Visuals.onKill(killer, victim, killerRole, victimRole, weapon, key, tool, conditions)
	Killfeed.push(killer, victim, killerRole, victimRole, weapon, key, tool, conditions)
	if killer == LP.Name then Killstreak.add(); Sounds.kill(); CameraFx.kick() end
end
function Visuals.onDamage(worldPosition, amount) Damage.show(worldPosition, amount) end
function Visuals.onRoundStart(text, sub) Rounds.play("start", text or "ROUND START", sub) end
function Visuals.onRoundEnd(text, sub) Rounds.play("end", text or "ROUND OVER", sub) end
function Visuals.onVictory(text, sub, tint) Victory.show(text, sub, tint) end
function Visuals.setRoleProvider(fn) Events.roleProvider = fn end
Visuals.detect = { onDied = Events.onDied, airborne = Events.airborne, throughWall = Events.throughWall, knifeNear = Events.knifeNear, trackKnife = Events.trackKnife, guessKiller = Events.guessKiller, rawRole = Events.rawRole }
function Visuals.killfeedPreview() Killfeed.preview() end
function Visuals.killfeedClear() Killfeed.clear() end
function Visuals.prefetchSounds() Sounds.prefetch() end
function Visuals.previewSound(which) if which == "kill" then Sounds.kill(true) else Sounds.hit(true) end end
function Visuals.setWeaponIcons(fn) Killfeed.iconProvider = fn end       -- fn(key, kind) -> a flat model to draw as the icon, or nil for the default icon
function Visuals.setWeaponResolver(fn) Events.weaponResolver = fn end   -- fn(player, kind) -> skin key or nil
function Visuals.crosshairPreview(parent, scale) return Crosshair.preview(parent, scale) end

function Visuals.unload()
	Visuals.alive = false
	Photo.set(false)
	Cinematic.off()
	Crosshair.cursor(false)
	Fov.off()
	MC.stop()
	Textures.off()
	Viewmodel.off()
	World.off()
	Sky.off()
	Weather.off()
	Util.restore()     -- every Util.set, back to its first-seen value
	Util.clear()       -- every Instance and connection this file made
	Killfeed.rows, Killstreak.count = {}, 0
end

-- replace an older copy cleanly if the script is run twice
do
	local globals = (getgenv and getgenv()) or _G
	if globals.__VisualSuite and globals.__VisualSuite.unload then
		pcall(globals.__VisualSuite.unload)
	end
	globals.__VisualSuite = Visuals
end

return Visuals
