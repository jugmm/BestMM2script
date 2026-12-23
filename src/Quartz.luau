-- Quartz: a UI library for Roblox Luau. See README.md for the API.

local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local rgb = Color3.fromRGB
local Library = {
	Flags = {},
	ToggleKey = "RightShift",
	Visible = true,
	Unloaded = false,
	EasingStyle = "Exponential",
	EasingDirection = "Out",
	TweenSpeed = 0.3,
	Theme = {
		Accent = rgb(197, 199, 255),
		Background = rgb(22, 21, 28),
		PageHolder = rgb(16, 15, 22),
		PageBackground = rgb(22, 21, 28),
		ElementBackground = rgb(18, 17, 24),
		Outline = rgb(32, 31, 38),
		SelectedText = rgb(255, 255, 255),
		UnselectedText = rgb(180, 180, 184),
		UpperGradient = rgb(22, 21, 28),
		LowerGradient = rgb(18, 17, 24),
	},
}
local theme = Library.Theme

-- Executor functions; all nil in Studio, where saving and the pixel font are turned off.
local env = {
	writefile = writefile, readfile = readfile, isfile = isfile, isfolder = isfolder,
	makefolder = makefolder, listfiles = listfiles, delfile = delfile, getcustomasset = getcustomasset,
}
local hasFiles = env.writefile and env.readfile and env.isfile and env.isfolder and env.makefolder and env.listfiles and env.delfile and true or false

local connections, elements, keybinds, windows, unloadCallbacks, popups, animated = {}, {}, {}, {}, {}, {}, {}
local gui, layer, overlay, main, tooltip, notifyHolder, dock, openButton, hud
local drag, capture

local function bind(signal, fn)
	table.insert(connections, signal:Connect(fn))
end

----------------------------------------------------------------------
-- Pixel font, generated and embedded by build_font.py
----------------------------------------------------------------------

local FONT_ID = "e3c72994"
local REGULAR_TTF = "AAEAAAAKAIAAAwAgT1MvMknKaMYAAAEoAAAAYGNtYXAJAix5AAADJAAAANpnbHlm8EHMpgAABNAAABwIaGVhZDa2YxgAAACsAAAANmhoZWEMggicAAAA5AAAACRobXR4HSr+1AAAAYgAAAGcbG9jYV4JZN0AAAQAAAAA0G1heHAAdQBMAAABCAAAACBuYW1lkTChhAAAINgAAABvcG9zdAADAAAAACFIAAAAIAABAAAAAQAAf1CS5F8PPPUAAwSwAAAAAOdRjygAAAAA51GPKP+c/OAJYAZAAAAAAwACAAAAAAAAAAEAAAOE/tQAAAlg/5wAAAlgAAEAAAAAAAAAAAAAAAAAAABnAAEAAABnAEoADQAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAwLFAZAABQAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAAEAAAAAAAAAAAAPz8/PwAAACAkZQOE/tQAAAOEASwAAAAAAAAAAAAAAAAAAAAgAAACWAAAAZAAAAK8AAACvAAAArwAAAK8AAAETAAAArwAAAK8AAACvAAAArwAAAH0AAACWAAAArwAAAK8AAADhAAAArwAAAK8AAACvAAAArwAAAK8AAAB9AAAArwAAAEsAAABkAAAArwAAAH0AAADIAAAAyAAAAMgAAADIAAAArwAAAK8AAADIAAAAyAAAAH0AAACvAAAAyAAAAK8AAADhAAAAyAAAAMgAAADIAAAAyAAAAMgAAACvAAAArwAAAMgAAADhAAABRQAAAMgAAACvAAAAyAAAAK8AAACvAAAArwAAAK8AAADIAAAArwAAAK8AAACvAAAArwAAAK8AAABLAAAAfQAAAEsAAADIAAAArwAAAOEAAADIAAAArwAAAOEAAACWAAAAfQAAAK8AAABLP+cASwAAAEs/5wBLAAAASz/nAJYAAADIAAAArwAAAK8AAADIAAAAlgAAAEsAAABkAAAAZAAAAGQAAABkAAAAfQAAAH0AAAB9AAAAfQAAAK8AAABkAAABRQAAAXcAAAEsAAABRQAAAlgAAAGQAAAAAAAAgAAAAMAAAAUAAMAAQAAABQABADGAAAAEAAQAAMAAAAvADkAQABaAH4AsCRl//8AAAAgADAAOgBBAFsAsCRg//8AAAAFAAD/2gAA/5ncAQABABAAAAAsAAAANgAAAAAAAAABAD8AQABCAEMARABFAEEAVwBYAEoAUgBNAFAATABVAE4ATwBdAFMAXgBGAEcAWQBIAFoAXwBRAGAAAgATAAMAFAAEABUABQAWABcAGAAZAEsABgAHAAgACQAKAAsADAAaAA0ADgAPABAAEQASAFsAVgBcAFQAAAAAAAAAAAAlAEwAbgCaAMgA5wEJAS0BUQFoAYoBqgHQAfYCLwJSAnUClgK5AtEC7wMCAxwDRQNcA30DogPKA+QD/QQSBD0EVgRsBIoEvwTPBP8FJwVKBWcFjwW7BekF+gYWBkIGlAbLBu8HHAdBB1UHhge2B9YH+QgsCEgIfQiqCLsIzgjaCQUJNgmHCcgJ8wopCkQKYAqTCqUKsArACtEK6Ar2CwMLGQsvC04Lbwt9C5ULrwvAC9IL8wwWDDgMWAx7DIwMvQ0FDTwNXg28DgQABAAAAAAB9AJYAAcACwAQABQAAAEzESM1IzUzESE1IQEVIxEzETMVIwGQZGRkZP7UASz+1GRkyMgB9P4MZGQBLGT+cGQBkP5wZAAFAAAAAAH0AlgAAwAHAAwAEAAUAAABMxUjNSE1IQEVIxEzESEVISU1MxUBkGRk/tQBLP7UZGQBLP7UASxkAfRkZGT+cGQBkP5wZGRkZAADAAAAAAH0AlgACQANABEAAAEzFSEVIxEzFSE1ITUhASEVIQGQZP5wZGQBLP7UASz+1AGQ/nAB9MjIAZBkZGT+DGQAAAQAAP84AfQCWAAMABEAFQAaAAAlFSM1ITUhESM1MzUzAzMVITUTIzUzAxUjETMB9GT+1AEsZGRkyGT+1MjIyMhkZGTIZGQBLGRk/URkZAJYZP7UyAGQAAAFAAAAAAOEAlgABgAKAA8AGAAcAAAlFSMRMxUjNzUzFRMVIxEzBREjETMVMxUjNzMVIwH0ZMhkZMhkZGT84GRkZGRkyMhkZAH0ZGRkZP5wZAH0yP7UAlhkZMhkAAMAAAAAAfQCWAADAAcAEAAAATMRIxEjNTMBFSMRMxUzFSMBkGRkyMj+1GRkZGQB9P4MAfRk/nDIAlhkZAAABAAAAAAB9AJYAAMABwAMABAAAAEzESMRITUhARUjETMRIRUhAZBkZP7UASz+1GRkASz+1AH0/nABkGT+cGQBkP5wZAADAAD/OAH0AlgAAwAHABQAAAEzESMRIzUzARUhFSEVIxEzFTMVIwGQZGTIyP7UASz+1GRkZGQB9P5wAZBk/nBkZMgDIGRkAAADAAD/OAH0AlgADAARABUAAAERIzUhNSERIzUzNTMBFSMRMzE1MxUB9GT+1AEsZGRk/nBkZMgB9P1EyGQBLGRk/nBkAZBkZAACAAAAAAEsAlgACAAMAAA3FSMRMxUzFSM3NTMVZGRkZGRkZMjIAlhkZGRkZAAABAAAAAABkAJYAAUACQAQABQAABEzFTMVIzc1IRURFSM1IzUzBxUhNWRkyGQBLGRkyGT+1AH0ZGTIZGT+1GRkZMhkZAADAAAAAAH0AlgACAANABEAAAERIzUjNTMRMwEVIxEzETMVIwH0ZGRkZP5wZGTIyAH0/gxkZAGQ/nBkAfT+DGQABQAAAAAB9AJYAAQACAANABEAFgAAARUjNTMHFSM1BxUjNTMVMxUjAxUjNTMB9GRkZGRkZGRkZGRkZAH0ZMjIyMhkZMjIyAH0ZMgAAAUAAAAAArwCWAADAAcACwAQABUAACUzFSM1IxEzAxUjNTUVIxEzARUjETMBkMjIZGRkyGRkAlhkZGRkZAH0/gxkZMjIAfT+1MgB9AAJAAAAAAH0AlgAAwAHAAsADwATABcAGwAfACMAACUzFSM1IzUzAzMVIzc1MxUHFSM1AzMVIzc1MxUDMxUjNSM1MwGQZGRkZGRkZGRkyGTIZGRkZGRkZGRkZGRkZAEsZGRkZGTIyP7UZGRkZAGQZGRkAAADAAD/OAH0AlgACAANABIAAAERIzUhNSERMwEVIxEzEzMVITUB9GT+1AEsZP5wZGRkyP7UAfT9qGRkAfT+cGQB9P1EZGQABAAAAAAB9AJYAAUACQANABUAADUzFSEVITc1MxU1NTMVNxUjNSE1IRVkAZD+DGRkZGRk/tQB9MhkZMhkZGRkZMhkZGRkAAMAAAAAAfQDIAADAAcAEQAAATMRIxEjNTMlMxEzFSMRIRUhAZBkZMjI/nBkZGQBLP5wAfT+cAGQZMj+1GT+1GQAAAMAAAAAAfQDIAAKAA8AEwAAAREhNSERIzUzETMBFSMRMzE1MxUB9P5wASxkZGT+cGRkyAH0/gxkASxkASz9qGQBkGRkAAACAAAAAAEsAyAACAANAAA3FSMRMxUzFSMTMxUjNWRkZMjIZGTIyMgCvMhkAZBkZAADAAAAAAH0AyAAAwAHAA8AAAEzESMRIzUzJTMRMxUjESMBkGRkyMj+cGRkZGQB9P4MAfRkyP7UZP5wAAACAAAAAABkAyAABAAIAAA3FSMRMyczFSNkZGRkZGTIyAJYyGQAAAMAAP84AMgDIAAEAAgADAAAExEjETMDFSM1EzMVI8hkZGRkZGRkASz+cAK8/URkZAOEZAAFAAAAAAH0AyAACQANABEAFQAZAAA3FSMRMxEzNTMVETMVIzc1MxUDMxUjNSM1M2RkZGRkZGRkZGRkZGRkyMgDIP4MZMgBLGRkZGT+cGRkZAAAAgAAAAABLAMgAAgADAAANxUjETMVMxUjETMVI2RkZMjIyMjIZAK8yGT+cGQAAAIAAAAAAlgDIAAMABEAAAEzETMRIxEhESMRMxETMxUhNQGQZGRk/nBkZMjI/nABkAEs/UQBLP7UArz+1AGQZGQAAAMAAAAAAlgDIAAMABAAFAAAJTMVIREhFSEVIRUhESERMxEDMxUjAZBk/gwB9P5wAZD+cAGQZGRkZGRkAyBkyGT+1AEs/tQCWMgABQAAAAACWAMgAAQACAAMABEAFQAANxUjETMRIRUhJTUzFQEhFSE1BTMVI2RkZAGQ/nABkGT+cAEs/nABkGRkyGQCWP2oZGRkZAK8ZGRkZAACAAAAAAJYAyAACAAMAAAlMxUhESEVIREhETMRAZBk/gwB9P5wAZBkZGQDIGT9qAJY/agAAQAAAAAB9AMgAAwAACUzFSERIRUhFSEVIREBkGT+DAH0/nABLP7UZGQDIGTIZP7UAAABAAAAAAH0AyAACgAANxUjESEVIRUhFSFkZAH0/nABLP7UyMgDIGTIZAAFAAAAAAJYAyAABAAKAA8AFAAYAAAlMxUhNSE1IzUhEQEzFSE1ERUjETMhMxUjAZBk/nABkMgBLP7UyP5wZGQBkGRkZGRkyGT+1AK8ZGT+DMgCWGQAAAEAAAAAAlgDIAAMAAABMxEzESMRIREjETMRASzIZGT+cGRkAfQBLPzgAZD+cAMg/tQAAQAAAAABLAMgAAsAABEhFSMRMxUhNTMRIwEsZGT+1GRkAyBk/ahkZAJYAAADAAAAAAH0AyAABgAKAA4AAAERIxEjNSEBMxUjMyEVIQH0ZMgBLP4MZGRkASz+1AH0/nACWGT9qGRkAAAHAAAAAAJYAyAACgAOABIAFgAaAB4AIgAANxUjETMRMzUzFSM3NTMVETMVIzUjNTMXMxUjAzMVIzc1MxVkZGRkZMjIZGRkZGRkZGRkZGRkZMjIAyD+cGTIyGRk/tRkZGTIZAK8ZGRkZAAAAQAAAAAB9AMgAAYAADcVIRUhETNkAZD+DGTIZGQDIAAFAAAAAAK8AyAAAwAHAAsAFAAdAAABMxUjNSM1Mxc1MxUFESMRMxUzFSMBESMRIzUzNTMBLGRkZGRkZP5wZGRkZAJYZGRkZAH0ZGRkZGRkyP7UAyBkZP7U/tQCWGRkAAAEAAAAAAJYAyAAAwAHAA8AGAAAATMVIzUjNTMXMxEzESMRIyERIxEzFTMVIwEsZGRkZGRkZGRk/tRkZGRkAfRkZGTIAZD84AEs/tQDIGRkAAQAAAAAAlgDIAAEAAgADQASAAAlMxUhNSERMxEBMxUhNREVIxEzAZBk/nABkGT+1Mj+cGRkZGRkAlj9qAK8ZGT+DMgCWAACAAAAAAJYAyAACgAOAAABMxUhESMRIRUhESERMxEBkGT+cGQB9P5wAZBkAZBk/tQDIGT+1AEs/tQABAAA/5wCWAMgAAkADQASABcAACUzFSM1ITUzNTMXETMRATMVITURFSMRMwGQZGT+1MhkZGT+1Mj+cGRkZMhkZGRkAlj9qAK8ZGT+DMgCWAAEAAAAAAJYAyAADgASABYAGgAAATMVIxUjNSMRIxEhFSERIREzEQMzFSM1IzUzAZBkZGTIZAH0/nABkGRkZGRkZAGQZGRk/tQDIGT+1AEs/tT+1GRkZAAABgAAAAAB9AMgAAQACAANABEAFQAZAAATMxUjNRczFSMDIRUhNQMhFSETIzUzATMVI8hkyMhkZGQBLP5wZAGQ/nBkZGQBLGRkAfRkZGRkAfRkZP1EZAH0yP5wyAABAAAAAAH0AyAABwAAESEVIxEjESMB9MhkyAMgZP1EArwAAwAAAAACWAMgAAQACAANAAA3FSMRMxEhFSEBESMRM2RkZAGQ/nAB9GRkyGQCvP1EZAJY/gwCvAAHAAAAAAK8AyAAAwAHAAsADwATABcAGwAAETMVIyEzFSM3NTMVITMVIyEzFSMjMxUjNSM1M2RkAfRkZGRk/ahkZAEsZGRkZGRkZAMgyMjIyMjIyMjIyAAADQAAAAAETAMgAAMABwALAA8AEwAYABwAIAAkACgALAAwADQAAAEzFSM3NTMVBTMVIzUjNTMhMxUjAxUjNTMFMxUjNzUzFQUzFSMjMxUjATMVIzMzFSMBMxUjAZBkZGRk/tRkZGRkASxkZGRkZAGQZGRkZP7UZGRkZGT9RGRkZGRkAfRkZAGQyMjIyMjIyMjIAfRkyMjIyMjIyMjIAyDIyAGQyAAJAAAAAAJYAyAAAwAHAAsADwATABcAGwAfACMAADUzFSM3NTMVAzMVIxczFSM1IzUzFzUzFREzFSM1IzUzETMVI2RkZGTIZGTIyMhkZMhkZGRkZGRkyMjIZGQCWMhkyMhkZGRk/tTIyGQB9MgAAAUAAAAAAfQDIAADAAcACwAPABMAABEzESMhMxUjNxEzEQcRIxEnMxUjZGQBLGRkZGTIZGRkZAMg/tRkZAEs/tRk/nABkGRkAAYAAAAAAlgDIAAFAAkADwATABcAGwAANTMVIRUhNzUzFQMhFSM1IRM1MxU1MxUjNzUzFWQB9P2oZGTIAlhk/gzIZGRkZGTIZGTIZGQCWMhk/nBkZMhkZGRkAAQAAAAAAfQDIAAEAAkADQASAAABESMRMwEVIxEzESEVIRMzFSE1AfRkZP5wZGQBLP7UZMj+1AH0/nACWP4MZAJY/ahkAyBkZAAAAQAAAAAB9AMgAAkAABEhETMVITUzESMBLMj+DMjIAyD9RGRkAlgAAAcAAAAAAfQDIAAFAAkADQARABUAGgAeAAA1MxUhFSE3NTMVNTUzFTUzFSM3NTMVATMVITUHMxUjZAGQ/gxkZGRkZGRk/tTI/tRkZGTIZGTIZGRkZGTIZGTIyAEsZGRkZAAABwAAAAAB9AMgAAMABwALAA8AEwAYABwAADUzFSMzIRUhEzMVIzc1MxUHMxEjAzMVITUHMxUjZGRkASz+1GTIyMhkZGRkyMj+1GRkZMhkZAH0ZGTIyGT+1AK8ZGRkZAAAAgAAAAACWAMgAA8AEwAAEzMRIzUzETMVIxUjNSERMzcVIzVkyGTIyMhk/tRkZGQBLAGQZP4MZMjIAZBkZGQAAAQAAAAAAfQDIAADAAcADwATAAA1MxUjMyEVIQMhFSEVIRUhITMRI2RkZAEs/tRkAfT+cAEs/nABkGRkyGRkAyBkyGT+1AAGAAAAAAH0AyAABAAIAA0AEQAZAB0AAAEzFSM1FzMRIwMzFSE1BTMVIwEVIxEzETMVByEVIQEsZMjIZGRkZP7UASxkZP7UZGRkZAEs/tQB9GRkZP7UArxkZGRk/tTIAlj+1GTIZAADAAAAAAH0AyAABQAJAA4AABEhESM1IQUzFSMVFSMRMwH0ZP5wASxkZGRkAyD+1MjIyGTIASwAAAcAAAAAAfQDIAAEAAgADAARABYAGwAfAAABMxUhNSE1MxUHMxEjAzMVITURFSMRMzUVIzUzESEVIQEsZP7UASxkZGRkZGT+1GRkZGQBLP7UAfRkZMjIZP7UArxkZP4MyAEsyGTI/ahkAAAFAAAAAAH0AyAACAANABIAFgAaAAABESM1ITUhETMnMxUhNRUVIxEzESEVITUjNTMB9GT+1AEsZMhk/tRkZAEs/tRkZAGQ/tTIZAEsZGRkyMgBLP2oZGRkAAACAAAAAABkAyAAAwAHAAARMxEjFTMVI2RkZGQDIP2oZGQAAgAAAlgBLAMgAAMACAAAETMVIyUVIzUzZGQBLGRkAyDIZGTIAAABAAACWABkAyAAAwAAETMVI2RkAyDIAAACAAAAAAJYAyAAHAAgAAAlFSM1IxUjNSM1MzUjNTM1MxUzNTMVMxUjFTMVIyc1IxUB9GTIZGRkZGRkyGRkZGRkZMhkZMjIyGTIZMjIyMhkyGRkyMgAAAMAAAAAAfQDIAAbAB8AIwAAATMVIxUzFSMVIzUjNTM1IzUzNSM1MzUzFTMVIxczFSMBMxUjASxkZGRkZMjIZGRkZGTIyGRkZP5wZGQB9GTIZGRkZMhkZGRkZGTIyAGQZAAADAAAAAACvAMgAAMABwAOABMAGQAdACEAJQApAC0AMQA1AAAlMxUjNSM1MzMjNTMVMxUBFSM1MxUzFSM1IwUzFSMBMxUjNSM1MwEzFSM3NTMVATMVIwc1MxUBkMjIZGRkZGRk/gxkZMhkZAH0ZGT+1GRkyMj+1GRkZGQBkGRkZGRkZGTIyGRkASxkyMjIZGTIAljIyGT9qMjIZGQCWMhkZGQACgAAAAACWAMgAAQACQANABEAFQAZAB0AIQAlACkAABMVIxEzNRUjNTMVMxUjESEVIQEzFSM1IzUzFzUzFQczFSMDMxUjNSM1M2RkZGRkyMgBLP7UASxkZGRkZGRkZGTIZGTIyAEsyAEsyGTIyGT+1GQBLMjIZGRkZMhkArzIyGQAAAYAAAAAAfQDIAADAAcACwAQABQAGAAAATMVIzc1MxUHFSM1ETMVITUTMxUjAzMVIwEsZGRkZMhkyP7UZGRkyGRkAfRkZMjIZMjIAZBkZP1EZAK8ZAAABgAAAAACvAMgAAQADwAUABgAHQAhAAAlMxUhNQEVMxUhNTM1IzUzJyEVITUFMxEjIRUjETMXMxUjAZDI/gwBkGT+1GRkyMgBLP4MAfRkZP4MZGRkZGRkZGQBLGRkZMhkyGRkZP5wyAJYyMgABAAAAAABkAMgAAMABwALAA8AABEzFSMzMxUjFzMVIzUjNTNkZGRkZMhkZGRkAyDIyMjIyMgABAAAAfQBLAMgAAMABwALAA8AABMzFSMzMxUjJxUjNRcVIzVkZGRkZGRkZMhkAyBkZGRkZGRkZAAFAAABLAH0AyAAAwAXABsAHwAjAAARMxUjMzM1MxUzFTMVIxUjFSM1IzUjNTMFMxUjJTMVIwE1MxVkZGRkZGRkZGRkZGRkASxkZP5wZGQBkGQDIGRkZGRkZGRkZGTIZGRkAZBkZAAC/5wAAABkA4QABAAIAAA3FSMRMyMjNTNkZGRkZGTIyAMgZAABAAAAAABkAGQAAwAANTMVI2RkZGQAAv+c/5wAZADIAAMABwAANTMVIyMzFSNkZGRkZMjIZAACAAAAAABkAfQAAwAHAAARMxUjETMVI2RkZGQB9GT+1GQAA/+c/5wAZAH0AAMABwALAAA1MxUjETMVIwMzFSNkZGRkZGRkyMgB9GT+cGQAAAEAAAEsAZABkAAEAAATMxUhNcjI/nABkGRkAAABAAD/nAJYAAAABAAAMyEVITXIAZD9qGRkAAEAAABkAfQCWAAMAAABFTMVIxUjNSM1MzUzASzIyGTIyGQB9GRkyMhkyAAAAgAAAMgB9AH0AAQACQAAATMVITUXIRUhNQGQZP4MZAGQ/gwB9GRkyGRkAAAEAAAAyAJYAZAABAAIAA0AEQAAATMVIzUzNTMVJTMVIzUHMxUjAZBkyMhk/nBkyGRkZAEsZGRkZGRkZGRkAAQAAP+cAZADIAAEAAgADAAQAAABFSM1MwcRIxEDMxUjATMVIwEsZGRkZGRkZAEsZGQB9GTIyP7UASz+1MgDhMgAAAEAAP84AGQDhAAEAAA3ESMRM2RkZMj+cARMAAADAAD/nADIA4QABAAIAAwAADcVIxEzMTUzFQMzFSNkZGRkZGRkyMgDIGRk/OBkAAADAAD/nADIA4QABAAIAAwAABMRIxEzAzMVIxMjNTPIZGTIZGRkZGQBLP7UAyD84GQDhGQAAQAA/5wAyAOEAAgAADcVMxUjETMVI2RkyMhkyMhkA+hkAAEAAP+cAMgDhAAIAAATESM1MxEjNTPIyGRkyAEs/nBkAyBkAAUAAP+cASwDhAADAAcACwAPABMAADMzFSM1IxEzIyM1MzERMxERNTMVyGRkZGRkZGRkZGRkASzIASz+1AEsZGQAAAUAAP+cASwDhAADAAcACwAPABMAABMzFSM1IxEzAzMRIxEjNTMRFSM1yGRkZGRkZGRkZGQB9MjIASz+DP7UAyBk/HxkZAAFAAAAZAEsAlgAAwAHAAsADwATAAATMxUjNSM1MxczFSMDNTMVNTUzFWRkZGRkZGRkZGRkASxkZGTIZAEsZGRkZGQAAAUAAABkASwCWAADAAcACwAPABMAADUzFSM3NTMVNTUzFSczFSM1IzUzZGRkZGTIZGRkZMhkZGRkZGRkyGRkZAAFAAAB9AH0AyAAAwAHAAsADwATAAATMxUjMzMVIycVIzUFMxUjJTMVI8hkZGRkZGRkASxkZP5wZGQDIGRkZGRkZGRkZAAAAgAAAlgAyAMgAAMABwAAETMVIzMzFSNkZGRkZAMgZGQAAAEAAP84BRQD6AAkAAAlESERIzUzNTM1MzUzNTM1MzUzFTMVMxUzFTMVMxUzFSMRIREhAfT+1MhkZGRkZGRkZGRkZGRkyP7U/tRk/tQB9GRkZGRkZGRkZGRkZGRk/gwBkAAABAAA/5wF3APoAAwAGQAmADIAAAEzFTMRIxUjNSMRMzUTIRUzFTMRIREzNTM1ARUjFSM1IxEzNTMVMxMzESERIzUjNSEVMwGQZGRkyGRkyAEsZGT8GGRkA+hkyGRkyGTIZP7UZGQBLGQD6GT+1GRkASxk/ahkZP7UASxkZAGQyGRkASxkZP1E/tQBLGRkZAAAAgAA/zgEsAPoABAAKwAAJRUjFSMVIzUzNTM1MzUzFTMBMxUjFSMVIxUjFSMVIzUjNTM1MzUzNTM1MzUB9GTIyGRkZGRkAfTIZGRkZGTIZGRkZGRkZGRkZMjIZGRkArzIZGRkZGRkZGRkZGRkAAACAAD+1AUUA+gADAARAAABFSERIxEjESMRITUhJSMRIREFFP5wyGTI/nAFFP1EZAEsAfRk/UQBkP5wArzIZAEs/tQAAAIAAPzgCWAGQAA8AEkAABE1MxEzNTM1MzUzNTM1ITUhFSEVMxUzFTMVMxUzETMRIxEjFSMVIxUjFSMVIRUhNSE1IzUjNSM1IzUjESMBMxEhNSERIxEhFSERZGRkZGRkASwCWAEsZGRkZGRkZGRkZGRk/tT9qP7UZGRkZGRkBLBkAfT+DMj+DAH0AfTIASxkZGRkZGRkZGRkZGT+1P2o/tRkZGRkZGRkZGRkZGQBLP7UAfTIAfT+DMj+DAAACAAA/UQGQAOEAAMABwALABAAFAAZAB4AIwAAJSERIREhESEBIREhATMRIREhESERASERIREBESERIQMjESERAZABkP5w/nABkP5wAZD+cARMZP5wAZABkP7UASz+cP5wAZD+cMjIAZBk/nABkAGQ/OD+cAGQ/nABkAGQ/nAEsP5wAZD9RAEs/nABkAGQ/nAAAAAEADYAAQAAAAAAAQAMAAAAAQAAAAAAAgAHAAwAAwABBAkAAQAYABMAAwABBAkAAgAOACtRdWFydHogUGl4ZWxSZWd1bGFyAFEAdQBhAHIAdAB6ACAAUABpAHgAZQBsAFIAZQBnAHUAbABhAHIAAAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
local BOLD_TTF = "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"

local function decode64(text)
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local value = {}
	for i = 1, 64 do
		value[string.byte(alphabet, i)] = i - 1
	end
	local out = {}
	for i = 1, #text, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local n = value[a] * 262144 + value[b] * 4096 + (value[c] or 0) * 64 + (value[d] or 0)
		local bytes = string.char(n // 65536, n // 256 % 256, n % 256)
		table.insert(out, c == 61 and string.sub(bytes, 1, 1) or d == 61 and string.sub(bytes, 1, 2) or bytes)
	end
	return table.concat(out)
end

local function ensureFolder(path)
	local built = ""
	for part in string.gmatch(path, "[^/]+") do
		built ..= part
		if not env.isfolder(built) then
			env.makefolder(built)
		end
		built ..= "/"
	end
end

local function loadFont()
	if not (hasFiles and env.getcustomasset) then
		return nil
	end
	local ok, result = pcall(function()
		ensureFolder("Quartz/fonts")
		-- The id changes with the font, so an old cached file is never reused.
		local stem = "Quartz/fonts/pixel-" .. FONT_ID
		local family = stem .. ".json"
		if not env.isfile(family) then
			env.writefile(stem .. "-regular.ttf", decode64(REGULAR_TTF))
			env.writefile(stem .. "-bold.ttf", decode64(BOLD_TTF))
			env.writefile(family, HttpService:JSONEncode({ name = "Quartz Pixel", faces = {
				{ name = "Regular", weight = 400, style = "normal", assetId = env.getcustomasset(stem .. "-regular.ttf") },
				{ name = "Bold", weight = 700, style = "normal", assetId = env.getcustomasset(stem .. "-bold.ttf") },
			} }))
		end
		return env.getcustomasset(family)
	end)
	return ok and result or nil
end

local pixelFont = loadFont()
local family = pixelFont or "rbxasset://fonts/families/RobotoMono.json"
local REGULAR = Font.new(family, Enum.FontWeight.Regular)
local BOLD = Font.new(family, Enum.FontWeight.Bold)
-- Exposed so overlays drawn outside the menu (ESP) can use the same face.
Library.Font = { Regular = REGULAR, Bold = BOLD }
-- Icons are glyphs in the pixel font, with plain letters as the fallback.
local ICONS = pixelFont and { home = "\u{2460}", players = "\u{2461}", brush = "\u{2462}", person = "\u{2463}", add = "\u{2464}", checker = "\u{2465}" }
	or { home = "H", players = "L", brush = "S", person = "P", add = "+", checker = "" }

----------------------------------------------------------------------
-- Theming and instance creation
----------------------------------------------------------------------

-- Strong keys on purpose: weak keys drop instances that only the DataModel still references.
local painted, gradients = {}, {}

local function tween(inst, props, seconds)
	local info = TweenInfo.new(seconds or Library.TweenSpeed, Enum.EasingStyle[Library.EasingStyle], Enum.EasingDirection[Library.EasingDirection])
	TweenService:Create(inst, info, props):Play()
end

-- Colors inst[prop] with a theme key and keeps it in sync when the theme changes.
local function paint(inst, prop, key, animate)
	if not painted[inst] then
		painted[inst] = {}
		inst.Destroying:Once(function()
			painted[inst] = nil
		end)
	end
	painted[inst][prop] = key
	if animate then
		tween(inst, { [prop] = theme[key] })
	else
		inst[prop] = theme[key]
	end
end

-- TextSize 11 on purpose: Roblox renders it on a 12 px em, the size the pixel font is drawn for.
local DEFAULTS = {
	Frame = { BorderSizePixel = 0 },
	TextLabel = {
		BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = REGULAR, TextSize = 11, TextColor3 = "SelectedText",
		TextStrokeTransparency = 0, TextXAlignment = Enum.TextXAlignment.Left, Text = "",
	},
	TextButton = { BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", FontFace = REGULAR, TextSize = 11, TextStrokeTransparency = 0, TextColor3 = "SelectedText" },
	TextBox = {
		BackgroundTransparency = 1, BorderSizePixel = 0, ClearTextOnFocus = false, Text = "", FontFace = REGULAR, TextSize = 11, TextStrokeTransparency = 0,
		TextColor3 = "SelectedText", PlaceholderColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Left,
	},
	ScrollingFrame = {
		BorderSizePixel = 0, BackgroundTransparency = 1, ScrollBarThickness = 2, ScrollBarImageColor3 = "Accent", CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		TopImage = "rbxasset://textures/ui/Scroll/scroll-middle.png", BottomImage = "rbxasset://textures/ui/Scroll/scroll-middle.png",
	},
	UIStroke = { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Miter, Color = "Outline" },
	UIListLayout = { SortOrder = Enum.SortOrder.LayoutOrder },
}

-- Color props given as strings are theme keys. Parent is set last.
local function new(class, props, children)
	local inst = Instance.new(class)
	local function apply(set)
		for prop, value in set do
			if prop == "Parent" then
				continue
			elseif type(value) == "string" and (prop == "Color" or string.find(prop, "Color3")) then
				paint(inst, prop, value)
			else
				if painted[inst] then
					painted[inst][prop] = nil -- a fixed color replaces a themed default
				end
				inst[prop] = value
			end
		end
	end
	apply(DEFAULTS[class] or {})
	apply(props)
	for _, child in children or {} do
		child.Parent = inst
	end
	inst.Parent = props.Parent
	return inst
end

local function pad(top, right, bottom, left)
	return new("UIPadding", {
		PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left),
	})
end

local function list(gap, props)
	props = props or {}
	props.Padding = UDim.new(0, gap)
	return new("UIListLayout", props)
end

local HORIZONTAL = Enum.FillDirection.Horizontal

-- Darkens a colored fill along a gradient. Stops are { position, brightness }.
local function shade(rotation, stops)
	local keys = {}
	for _, stop in stops do
		table.insert(keys, ColorSequenceKeypoint.new(stop[1], Color3.new(stop[2], stop[2], stop[2])))
	end
	return new("UIGradient", { Rotation = rotation, Color = ColorSequence.new(keys) })
end

local function glow()
	return new("UIShadow", { Color = "Accent", Transparency = 0.72, BlurRadius = UDim.new(0, 22) })
end

-- A bordered control background. Position and Size describe the fill; the border sits just outside.
-- Always a Frame: a UIGradient would also tint the text of a button or text box.
local function box(props, children)
	props.BackgroundColor3 = rgb(255, 255, 255)
	local frame = new("Frame", props, children)
	new("UIStroke", { Parent = frame })
	local gradient = new("UIGradient", { Rotation = 90, Color = ColorSequence.new(theme.UpperGradient, theme.LowerGradient), Parent = frame })
	gradients[gradient] = true
	gradient.Destroying:Once(function()
		gradients[gradient] = nil
	end)
	return frame
end

function Library:SetColor(key, color)
	assert(theme[key], "Quartz: unknown theme color '" .. tostring(key) .. "'")
	theme[key] = color
	for inst, props in painted do
		for prop, used in props do
			if used == key then
				tween(inst, { [prop] = color })
			end
		end
	end
	if key == "UpperGradient" or key == "LowerGradient" then
		for gradient in gradients do
			gradient.Color = ColorSequence.new(theme.UpperGradient, theme.LowerGradient)
		end
	end
end

----------------------------------------------------------------------
-- Fading whole panels in and out
----------------------------------------------------------------------

local FADES = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextBox = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ViewportFrame = { "BackgroundTransparency", "ImageTransparency" },
	ScrollingFrame = { "BackgroundTransparency", "ScrollBarImageTransparency" },
	UIStroke = { "Transparency" },
	UIShadow = { "Transparency" },
}
local originals, fadeTokens = {}, {}

local function fade(root, visible, done)
	local token = {}
	fadeTokens[root] = token
	local all = root:GetDescendants()
	table.insert(all, root)
	for _, inst in all do
		local props = FADES[inst.ClassName]
		if not props then
			continue
		end
		local saved = originals[inst]
		if not saved then
			saved = {}
			for _, prop in props do
				if inst[prop] < 1 then
					saved[prop] = inst[prop]
					if visible then
						inst[prop] = 1
					end
				end
			end
			originals[inst] = saved
		end
		if next(saved) then
			local goal = saved
			if not visible then
				goal = {}
				for prop in saved do
					goal[prop] = 1
				end
			end
			tween(inst, goal)
		end
	end
	if visible then
		root.Visible = true
	end
	task.delay(Library.TweenSpeed + 0.03, function()
		local current = fadeTokens[root] == token
		if current then
			fadeTokens[root] = nil
			if not visible then
				root.Visible = false
			end
			for _, inst in all do
				for prop, value in originals[inst] or {} do
					inst[prop] = value
				end
				originals[inst] = nil
			end
		end
		if done then
			done()
		end
	end)
end

----------------------------------------------------------------------
-- Input: dragging, popups, tooltips
----------------------------------------------------------------------

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function inside(inst, position)
	local p, s = inst.AbsolutePosition, inst.AbsoluteSize
	return position.X >= p.X and position.X <= p.X + s.X and position.Y >= p.Y and position.Y <= p.Y + s.Y
end

local function onDrag(inst, move, start)
	inst.InputBegan:Connect(function(input)
		if not isPress(input) then
			return
		end
		if start then
			start(input.Position)
		end
		-- Stops the page from scrolling under a touch drag.
		local page = inst:FindFirstAncestorWhichIsA("ScrollingFrame")
		if page then
			page.ScrollingEnabled = false
		end
		drag = { input = input, move = move, page = page }
		move(input.Position)
	end)
end

local function endDrag()
	if drag.page then
		drag.page.ScrollingEnabled = true
	end
	drag = nil
end

-- Lets handle move frame. Works on pixel offsets and keeps part of the frame on screen.
local function draggable(handle, frame)
	local origin, from
	onDrag(handle, function(position)
		local area = overlay.AbsoluteSize
		local x = from.X + position.X - origin.X
		local y = from.Y + position.Y - origin.Y
		frame.Position = UDim2.fromOffset(
			math.round(math.clamp(x, 40 - frame.AbsoluteSize.X, area.X - 40)),
			math.round(math.clamp(y, 0, area.Y - 24))
		)
	end, function(position)
		origin = position
		from = frame.AbsolutePosition - overlay.AbsolutePosition
	end)
end

local function closePopups(keep)
	for i = #popups, (keep or 0) + 1, -1 do
		local popup = table.remove(popups, i)
		if popup.onClose then
			popup.onClose()
		end
		fade(popup.frame, false, function()
			popup.frame:Destroy()
		end)
	end
end

local function popupFor(anchor)
	for i, popup in popups do
		if popup.anchor == anchor then
			return i
		end
	end
	return nil
end

-- Places frame under anchor, or above when there is no room below. Popups can nest.
local function openPopup(frame, anchor, width, height, onClose)
	local depth = 0
	for i, popup in popups do
		if anchor:IsDescendantOf(popup.frame) then
			depth = i
		end
	end
	closePopups(depth)
	local at, screen = anchor.AbsolutePosition - overlay.AbsolutePosition, overlay.AbsoluteSize
	local x = math.max(4, math.min(at.X, screen.X - width - 4))
	local y = at.Y + anchor.AbsoluteSize.Y + 8
	if y + height > screen.Y - 4 then
		y = math.max(4, at.Y - height - 8)
	end
	frame.Position = UDim2.fromOffset(math.round(x), math.round(y))
	frame.ZIndex = 10 + depth
	frame.Visible = false
	frame.Parent = overlay
	table.insert(popups, { frame = frame, anchor = anchor, onClose = onClose })
	fade(frame, true)
end

-- content is a string, or { Title, Text }
local function addTooltip(inst, content)
	local title = type(content) == "table" and content.Title or nil
	local message = type(content) == "table" and content.Text or content
	local token = 0
	inst.MouseEnter:Connect(function()
		token += 1
		local mine = token
		task.wait(0.35)
		if mine ~= token or Library.Unloaded or not Library.Visible then
			return
		end
		tooltip.Title.Text = title or ""
		tooltip.Title.Visible = title ~= nil
		tooltip.Message.Text = message
		local mouse = UIS:GetMouseLocation()
		tooltip.Position = UDim2.fromOffset(mouse.X + 12, mouse.Y + 14)
		fade(tooltip, true)
	end)
	inst.MouseLeave:Connect(function()
		token += 1
		if tooltip.Visible then
			fade(tooltip, false)
		end
	end)
end

-- Name used to store a key, or nil when the input cannot be bound.
local function keyName(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3 then
		return input.UserInputType.Name
	elseif input.KeyCode ~= Enum.KeyCode.Unknown then
		return input.KeyCode.Name
	end
	return nil
end

local function validKey(name)
	if name == "None" or name == "MouseButton2" or name == "MouseButton3" then
		return true
	end
	return type(name) == "string" and (pcall(function()
		return (Enum.KeyCode :: any)[name]
	end))
end

----------------------------------------------------------------------
-- Elements
----------------------------------------------------------------------

local Element = {}
Element.__index = Element

function Element:OnChanged(fn)
	table.insert(self._listeners, fn)
	return self
end

function Element:_fire(...)
	for _, fn in self._listeners do
		task.spawn(fn, ...)
	end
end

function Element:SetVisible(visible)
	self.Row.Visible = visible
	return self
end

function Element:SetDisabled(disabled)
	self.Disabled = disabled
	self._scrim.Visible = disabled
	return self
end

function Element:SetText(message)
	self._label.Text = message
	return self
end

-- Internal elements (inside popups) have no flag.
local function register(flag, el, options)
	if not options.Internal then
		assert(type(flag) == "string" and flag ~= "", "Quartz: every value element needs a flag name")
		assert(not Library.Flags[flag], "Quartz: duplicate flag '" .. flag .. "'")
		Library.Flags[flag] = el
		el.Flag = flag
		el.NoSave = options.NoSave
		table.insert(elements, el)
	end
	if options.Callback then
		el:OnChanged(options.Callback)
	end
end

local Group = {}
Group.__index = Group

-- Base row shared by all elements: a label on the left, `slot` for controls on the right.
local function makeElement(group, kind, options, height, labelColor)
	group._count += 1
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height), LayoutOrder = group._count, Visible = options.Visible ~= false })
	local label = new("TextLabel", {
		Text = options.Text or "", Size = UDim2.new(1, 0, 0, 12), Position = UDim2.fromOffset(0, 1), TextColor3 = labelColor or "SelectedText",
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
	})
	local slot = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 3, Parent = row,
	}, { list(8, { FillDirection = HORIZONTAL }) })
	local scrim = new("TextButton", {
		Size = UDim2.new(1, 4, 1, 4), Position = UDim2.fromOffset(-2, -2), BackgroundColor3 = "ElementBackground",
		BackgroundTransparency = 0.35, Visible = false, ZIndex = 20, Parent = row,
	})
	row.Parent = group._content
	local el = setmetatable({ Type = kind, Row = row, Disabled = false, _label = label, _slot = slot, _scrim = scrim, _listeners = {} }, Element)
	if options.Tooltip then
		addTooltip(row, options.Tooltip)
	end
	if options.Disabled then
		el:SetDisabled(true)
	end
	return el
end

-- An 18 px high field under the row's label.
local function field(el, parentProps)
	local props = { Position = UDim2.fromOffset(1, 17), Size = UDim2.new(1, -2, 0, 18), Parent = el.Row }
	for key, value in parentProps or {} do
		props[key] = value
	end
	return box(props)
end

function Group:AddLabel(message)
	local el = makeElement(self, "Label", { Text = message }, 0)
	el._slot:Destroy()
	el._scrim:Destroy()
	el.Row.AutomaticSize = Enum.AutomaticSize.Y
	el._label.AutomaticSize = Enum.AutomaticSize.Y
	el._label.TextWrapped = true
	el._label.TextTruncate = Enum.TextTruncate.None
	el._label.LineHeight = 1.4
	return el
end

function Group:AddDivider()
	local el = makeElement(self, "Divider", {}, 3)
	el._scrim:Destroy()
	new("Frame", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, 1), BackgroundColor3 = "Outline", Parent = el.Row })
	return el
end

local function makeButton(parent, options, props)
	props.Parent = parent
	local frame = box(props)
	local normal = options.Variant == "Primary" and "Accent" or "SelectedText"
	local label = new("TextLabel", {
		Text = options.Text or "", Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = normal,
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = frame,
	})
	local button = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = frame })
	button.MouseEnter:Connect(function() paint(label, "TextColor3", "Accent", true) end)
	button.MouseLeave:Connect(function() paint(label, "TextColor3", normal, true) end)

	local original, resetThread
	local function disarm()
		label.Text = original
		original = nil
	end
	button.MouseButton1Click:Connect(function()
		if options.Confirm and not original then
			original = label.Text
			label.Text = "Confirm?"
			resetThread = task.delay(2.5, disarm)
			return
		elseif original then
			task.cancel(resetThread)
			disarm()
		end
		local stroke = frame:FindFirstChildOfClass("UIStroke")
		stroke.Color = theme.Accent
		tween(stroke, { Color = theme.Outline })
		if options.Callback then
			task.spawn(options.Callback)
		end
	end)
	return label
end

-- Several buttons side by side. Each: Text, Callback, Confirm, Variant = "Primary"
function Group:AddButtons(buttons, options)
	local el = makeElement(self, "Button", options or {}, 20)
	el._label:Destroy()
	el._slot:Destroy()
	local count = #buttons
	for i, button in buttons do
		-- Whole-pixel edges with a 7 px gap between borders.
		el._label = makeButton(el.Row, button, {
			Position = UDim2.new((i - 1) / count, math.round((i - 1) * 7 / count) + 1, 0, 1),
			Size = UDim2.new(1 / count, -math.round((count - 1) * 7 / count) - 2, 0, 18),
		})
	end
	return el
end

function Group:AddButton(options)
	return self:AddButtons({ options }, options)
end

function Group:AddToggle(flag, options)
	local el = makeElement(self, "Toggle", options, 14, "UnselectedText")
	el.Value = options.Default == true
	el._label.Position = UDim2.fromOffset(22, 2)
	el._label.Size = UDim2.new(1, -22, 0, 12)
	el._slot.Position = UDim2.new(1, 0, 0, 1)
	local check = box({ Position = UDim2.fromOffset(1, 1), Size = UDim2.fromOffset(12, 12), Parent = el.Row })
	local fill = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = "Accent", BackgroundTransparency = 1, Parent = check }, {
		shade(45, { { 0, 0.82 }, { 1, 0.56 } }),
	})
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = el.Row })

	local function render(animate)
		local goal = { BackgroundTransparency = el.Value and 0 or 1 }
		tween(fill, goal, animate and Library.TweenSpeed or 0)
		paint(el._label, "TextColor3", el.Value and "SelectedText" or "UnselectedText", animate)
	end
	function el:Set(value)
		if type(value) ~= "boolean" or value == self.Value then
			return
		end
		self.Value = value
		render(true)
		self:_fire(value)
	end
	hit.MouseButton1Click:Connect(function()
		el:Set(not el.Value)
	end)
	render(false)
	register(flag, el, options)
	return el
end

-- options: Text, Min, Max, Increment, Default, Suffix, Callback
function Group:AddSlider(flag, options)
	local min, max, step = options.Min or 0, options.Max or 100, options.Increment or 1
	assert(max > min and step > 0, "Quartz: slider '" .. tostring(flag) .. "' needs Max > Min and Increment > 0")
	local suffix = options.Suffix or ""
	local el = makeElement(self, "Slider", options, 32)

	local function snap(value)
		value = min + math.round((value - min) / step) * step
		-- %.10g drops float noise such as 0.30000000000000004
		return math.clamp(tonumber(string.format("%.10g", value)) :: number, min, max)
	end
	el.Value = snap(options.Default or min)

	local track = box({ Position = UDim2.fromOffset(11, 17), Size = UDim2.new(1, -24, 0, 9), Parent = el.Row })
	-- Clipped because the Back easing style overshoots the end of the track.
	local clip = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, Parent = track })
	local fill = new("Frame", { BackgroundColor3 = "Accent", Parent = clip }, {
		shade(0, { { 0, 1 }, { 0.38, 0.86 }, { 1, 0.91 } }),
	})
	local value = new("TextBox", {
		AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, FontFace = BOLD,
		TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 4, Parent = track,
	})
	local hit = new("TextButton", { Position = UDim2.fromOffset(10, 13), Size = UDim2.new(1, -22, 0, 17), ZIndex = 2, Parent = el.Row })

	local function render(seconds)
		local alpha = (el.Value - min) / (max - min)
		value.Text = string.format("%.10g", el.Value) .. suffix
		tween(fill, { Size = UDim2.fromScale(alpha, 1) }, seconds)
		-- Keeps the number inside the track at both ends.
		local half, width = value.TextBounds.X / 2, track.AbsoluteSize.X
		local x = math.max(half, math.min(alpha * width, width - half))
		tween(value, { Position = UDim2.fromOffset(math.round(x), 4) }, seconds)
	end
	track:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() render(0) end)
	function el:Set(number)
		if type(number) ~= "number" or number ~= number then
			return
		end
		number = snap(number)
		if number == self.Value then
			return
		end
		self.Value = number
		render()
		self:_fire(number)
	end
	for _, side in { { "-", 0, UDim2.fromOffset(-1, 13), 1 }, { "+", 0, UDim2.new(1, -10, 0, 13), 2 } } do
		local direction = side[1] == "+" and 1 or -1
		local button = new("TextButton", {
			Text = side[1], TextColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Center, Position = side[3],
			Size = UDim2.fromOffset(10, 18), ZIndex = 3, Parent = el.Row,
		})
		button.MouseEnter:Connect(function() paint(button, "TextColor3", "Accent", true) end)
		button.MouseLeave:Connect(function() paint(button, "TextColor3", "UnselectedText", true) end)
		button.MouseButton1Click:Connect(function()
			el:Set(el.Value + step * direction)
		end)
	end
	onDrag(hit, function(position)
		local alpha = (position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)
		el:Set(min + math.clamp(alpha, 0, 1) * (max - min))
	end)
	value.FocusLost:Connect(function()
		el:Set(tonumber(string.match(value.Text, "%-?%d*%.?%d+")))
		render()
	end)
	render(0)
	register(flag, el, options)
	return el
end

-- options: Text, Default, Placeholder, Numeric, Callback. Fires when focus is lost.
function Group:AddInput(flag, options)
	local el = makeElement(self, "Input", options, 37, "UnselectedText")
	el.Value = options.Default or ""
	local textBox = new("TextBox", {
		Text = el.Value, PlaceholderText = options.Placeholder or "", Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0),
		ClipsDescendants = true, Parent = field(el),
	})
	function el:Set(value)
		value = tostring(value)
		if options.Numeric and value ~= "" and not tonumber(value) then
			textBox.Text = self.Value
			return
		end
		textBox.Text = value
		if value ~= self.Value then
			self.Value = value
			self:_fire(value)
		end
	end
	textBox.Focused:Connect(function() paint(el._label, "TextColor3", "Accent", true) end)
	textBox.FocusLost:Connect(function()
		paint(el._label, "TextColor3", "UnselectedText", true)
		el:Set(textBox.Text)
	end)
	register(flag, el, options)
	return el
end

-- Value handling shared by dropdowns and lists.
local function makeChoice(el, options, render)
	el.Values = options.Values or {}
	-- Keeps only known values. Accepts an array or a set for Multi.
	local function clean(value)
		if not options.Multi then
			return table.find(el.Values, value) and value or nil
		end
		local set = {}
		if type(value) == "table" then
			for key, item in value do
				local name = type(key) == "number" and item or item and key
				if table.find(el.Values, name) then
					set[name] = true
				end
			end
		end
		return set
	end
	el.Value = clean(options.Default)
	function el:Set(value)
		local cleaned = clean(value)
		if not options.Multi and (cleaned == self.Value or cleaned == nil and not (value == nil and options.AllowNull)) then
			return
		end
		self.Value = cleaned
		render()
		self:_fire(cleaned)
	end
	function el:SetValues(values)
		self.Values = values
		local before = self.Value
		self.Value = clean(before)
		render(true)
		if not options.Multi and before ~= self.Value then
			self:_fire(self.Value)
		end
	end
	function el:_isSelected(name)
		if options.Multi then
			return self.Value[name] == true
		end
		return self.Value == name
	end
	function el:_pick(name)
		if options.Multi then
			local set = table.clone(self.Value)
			set[name] = not set[name] or nil
			self:Set(set)
		elseif options.AllowNull and self.Value == name then
			self:Set(nil)
		else
			self:Set(name)
		end
	end
end

-- Fills scroll with the element's options. Returns functions to restyle and to filter them.
-- shortcut: one row per value, add row recycling if lists reach thousands
local function optionRows(el, scroll, onPick)
	local rows = {}
	local function mark(name, over)
		local selected = el:_isSelected(name)
		rows[name].FontFace = selected and BOLD or REGULAR
		paint(rows[name], "TextColor3", selected and "Accent" or over and "SelectedText" or "UnselectedText")
	end
	for order, name in el.Values do
		local item = new("TextButton", {
			Text = name, Size = UDim2.new(1, -4, 0, 24), LayoutOrder = order, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd, Parent = scroll,
		}, { pad(0, 4, 0, 6) })
		rows[name] = item
		mark(name)
		item.MouseEnter:Connect(function() mark(name, true) end)
		item.MouseLeave:Connect(function() mark(name) end)
		item.MouseButton1Click:Connect(function()
			el:_pick(name)
			if onPick then
				onPick()
			end
		end)
	end
	return function()
		for name in rows do
			mark(name)
		end
	end, function(query)
		query = string.lower(query)
		for name, item in rows do
			item.Visible = string.find(string.lower(name), query, 1, true) ~= nil
		end
	end
end

local function searchField(props, onChange)
	local frame = box(props)
	local textBox = new("TextBox", { PlaceholderText = "Search...", Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0), Parent = frame })
	textBox:GetPropertyChangedSignal("Text"):Connect(function()
		onChange(textBox.Text)
	end)
	return frame
end

-- options: Text, Values (strings), Default, Multi, AllowNull, Search, Placeholder, Callback
-- Value is a string or nil; with Multi it is a set: { [name] = true }.
function Group:AddDropdown(flag, options)
	local el = makeElement(self, "Dropdown", options, 37, "UnselectedText")
	local frame = field(el)
	local shown = new("TextLabel", { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -24, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, Parent = frame })
	for i = 0, 2 do
		new("Frame", {
			Position = UDim2.new(1, i * 4 - 15, 0, 8), Size = UDim2.fromOffset(2, 2), BackgroundColor3 = "UnselectedText",
			BackgroundTransparency = 0.35, Parent = frame,
		})
	end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = frame })
	local restyle

	makeChoice(el, options, function(rebuilt)
		if rebuilt then
			local index = popupFor(hit)
			if index then
				closePopups(index - 1)
			end
		end
		local text = el.Value
		if options.Multi then
			local names = {}
			for _, name in el.Values do
				if el.Value[name] then
					table.insert(names, name)
				end
			end
			text = #names > 0 and table.concat(names, ", ") or nil
		end
		shown.Text = text or options.Placeholder or ""
		paint(shown, "TextColor3", text and "SelectedText" or "UnselectedText")
		if restyle then
			restyle()
		end
	end)
	el:SetValues(el.Values)

	hit.MouseButton1Click:Connect(function()
		local index = popupFor(hit)
		if index then
			closePopups(index - 1)
			return
		end
		local searchable = options.Search or #el.Values > 12
		local top = searchable and 27 or 1
		local height = math.clamp(#el.Values, 1, 4) * 24 + 4
		local width = frame.AbsoluteSize.X
		local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(width, top + height), Active = true })
		local body = box({ Position = UDim2.fromOffset(0, top), Size = UDim2.new(1, 0, 0, height), Parent = holder })
		local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
		local filter
		restyle, filter = optionRows(el, scroll, function()
			if not options.Multi then
				closePopups((popupFor(hit) or 1) - 1)
			end
		end)
		if searchable then
			searchField({ Position = UDim2.fromOffset(0, 1), Size = UDim2.new(1, 0, 0, 18), Parent = holder }, filter)
		end
		paint(el._label, "TextColor3", "Accent", true)
		openPopup(holder, hit, width, top + height, function()
			restyle = nil
			paint(el._label, "TextColor3", "UnselectedText", true)
		end)
	end)
	register(flag, el, options)
	return el
end

-- An always-open list. Same options as a dropdown, plus Rows (visible rows, default 6).
function Group:AddList(flag, options)
	local searchTop = options.Search and 26 or 0
	local rows = options.Rows or 6
	local el = makeElement(self, "List", options, searchTop + 17 + rows * 24 + 5, "UnselectedText")
	el._label.Position = UDim2.fromOffset(0, searchTop + 1)
	local body = box({ Position = UDim2.fromOffset(1, searchTop + 17), Size = UDim2.new(1, -2, 0, rows * 24 + 4), Parent = el.Row })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
	local restyle, filter
	local function rebuild()
		for _, child in scroll:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		restyle, filter = optionRows(el, scroll)
	end
	makeChoice(el, options, function(rebuilt)
		if rebuilt then
			rebuild()
		else
			restyle()
		end
	end)
	rebuild()
	if options.Search then
		searchField({ Position = UDim2.fromOffset(1, 1), Size = UDim2.new(1, -2, 0, 18), Parent = el.Row }, function(query)
			filter(query)
		end)
	end
	register(flag, el, options)
	return el
end

----------------------------------------------------------------------
-- HUD boxes: watermark, dock, keybind list, spectators
----------------------------------------------------------------------

-- A small accent-framed box that grows with its content. Returns the outer frame and the body.
local function hudBox(parent, position, padding)
	local body = new("Frame", { BackgroundColor3 = "Background", AutomaticSize = Enum.AutomaticSize.XY }, { padding })
	local outer = new("Frame", { Position = position, BackgroundColor3 = "Outline", AutomaticSize = Enum.AutomaticSize.XY, Active = true, Parent = parent }, {
		pad(1, 1, 1, 1), glow(),
		new("Frame", { BackgroundColor3 = "Accent", AutomaticSize = Enum.AutomaticSize.XY }, { pad(1, 1, 1, 1), body }),
	})
	draggable(outer, outer)
	return outer, body
end

local function autoLabel(props)
	props.AutomaticSize = Enum.AutomaticSize.XY
	props.Size = UDim2.fromOffset(0, 12)
	return new("TextLabel", props)
end

local SHORT_KEYS = { MouseButton2 = "MB2", MouseButton3 = "MB3" }

local function refreshKeybindList()
	if not hud then
		return
	end
	for _, el in keybinds do
		if not el._listRow then
			local row = box({ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = #keybinds + 1, Visible = false, Parent = hud.keybindRows }, { pad(0, 6, 0, 5) })
			el._listLabel = new("TextLabel", { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), Parent = row })
			el._listRow = row
			el._listed = false
		end
		el._listLabel.Text = string.format("[%s] %s ~ (%s)", SHORT_KEYS[el.Value] or el.Value, el.Name, el.Mode)
		if el._listed ~= el.Active then
			el._listed = el.Active
			fade(el._listRow, el.Active)
		end
	end
end

----------------------------------------------------------------------
-- Keybinds
----------------------------------------------------------------------

local MODES = { "Toggle", "Hold", "Always", "Press" }

-- Builds the key text inside host's slot. `toggle` is set when the key drives a toggle.
local function attachKeybind(el, toggle, flag, options)
	el.Value = validKey(options.Default) and options.Default or "None"
	el.Active = false
	el.Mode = options.Mode or (toggle and "Toggle" or "Press")
	el.Name = options.Text or (toggle and toggle._label.Text) or flag
	assert(table.find(MODES, el.Mode), "Quartz: unknown keybind mode '" .. tostring(el.Mode) .. "'")
	local chip = new("TextButton", {
		Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X, FontFace = BOLD, TextColor3 = "UnselectedText",
		LayoutOrder = 10, ZIndex = 3, Parent = el._slot,
	})

	local function render()
		chip.Text = "<" .. (SHORT_KEYS[el.Value] or el.Value) .. ">"
		paint(chip, "TextColor3", "UnselectedText")
		refreshKeybindList()
	end
	local function activate(active)
		el.Active = active
		if toggle then
			toggle:Set(active)
		end
		if options.Callback then
			task.spawn(options.Callback, active)
		end
		refreshKeybindList()
	end
	function el:Set(value)
		if validKey(value) and value ~= self.Value then
			self.Value = value
			self:_fire(value)
		end
		render()
	end
	function el:SetMode(mode)
		if not table.find(MODES, mode) or mode == self.Mode then
			return
		end
		self.Mode = mode
		if self.Active ~= (mode == "Always") then
			activate(mode == "Always")
		end
		refreshKeybindList()
	end
	-- Called by the global input handler.
	function el:_key(down)
		if self.Disabled or toggle and toggle.Disabled or self.Mode == "Always" then
			return
		elseif self.Mode == "Hold" then
			if self.Active ~= down then
				activate(down)
			end
		elseif not down then
			return
		elseif self.Mode == "Toggle" then
			activate(not (if toggle then toggle.Value else self.Active))
		elseif toggle then
			toggle:Set(not toggle.Value)
		elseif options.Callback then
			task.spawn(options.Callback, true)
		end
	end
	function el:_save()
		return { key = self.Value, mode = self.Mode }
	end
	function el:_load(saved)
		if type(saved) == "table" then
			self:Set(saved.key)
			self:SetMode(saved.mode)
		end
	end

	chip.MouseButton1Click:Connect(function()
		if capture then
			capture(nil)
		end
		chip.Text = "<...>"
		paint(chip, "TextColor3", "Accent")
		capture = function(name)
			capture = nil
			el:Set(name or el.Value)
		end
	end)
	-- Right click picks the mode.
	chip.MouseButton2Click:Connect(function()
		local choice = { Values = MODES, _isSelected = function(_, name) return name == el.Mode end, _pick = function(_, name) el:SetMode(name) end }
		local holder = box({ Size = UDim2.fromOffset(74, #MODES * 24 + 4), Active = true })
		local rows = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = holder }, { list(0) })
		optionRows(choice, rows, function()
			closePopups((popupFor(chip) or 1) - 1)
		end)
		openPopup(holder, chip, 74, #MODES * 24 + 4)
	end)
	if toggle then
		-- Clicking the toggle by hand keeps the list in step.
		toggle:OnChanged(function(value)
			if el.Mode == "Toggle" then
				el.Active = value and el.Value ~= "None"
				refreshKeybindList()
			end
		end)
		el.Active = el.Mode == "Toggle" and toggle.Value and el.Value ~= "None"
	end
	table.insert(keybinds, el)
	-- Callback means "key pressed" here, so it is kept out of the change listeners.
	register(flag, el, { NoSave = options.NoSave })
	render()
	if el.Mode == "Always" then
		activate(true)
	end
	return el
end

-- options: Text, Default (key name), Mode ("Press" | "Toggle" | "Hold" | "Always"), Callback(active)
function Group:AddKeybind(flag, options)
	return attachKeybind(makeElement(self, "Keybind", options, 11), nil, flag, options)
end

----------------------------------------------------------------------
-- Sections, tabs and window frames
----------------------------------------------------------------------

-- A titled section: accent line on top, broken by the title. props describe the fill.
local function makeSection(title, props, titleFont)
	props.BackgroundColor3 = "ElementBackground"
	local section = new("Frame", props, {
		new("UIStroke", {}),
		new("Frame", { Position = UDim2.fromOffset(-1, -1), Size = UDim2.new(1, 2, 0, 2), BackgroundColor3 = "Accent", ZIndex = 2 }),
		-- Cuts the line behind the title.
		new("Frame", { Position = UDim2.fromOffset(5, -1), Size = UDim2.fromOffset(0, 2), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = "PageBackground", ZIndex = 3 }, {
			pad(0, 4, 0, 5),
			new("TextLabel", { Text = title, FontFace = titleFont or BOLD, Position = UDim2.fromOffset(0, -6), Size = UDim2.fromOffset(0, 12), AutomaticSize = Enum.AutomaticSize.X }),
		}),
	})
	return section
end

-- A bare element container, for places that need elements outside a section.
local function plainGroup(props)
	props.BackgroundTransparency = 1
	return setmetatable({ _content = new("Frame", props, { list(6) }), _count = 0 }, Group)
end

local Tab = {}
Tab.__index = Tab

local function addGroup(tab, column, title)
	local group = plainGroup({ Position = UDim2.fromOffset(6, 11), Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	tab._sections += 1
	local section = makeSection(title, { Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = tab._sections, Parent = column })
	new("UIPadding", { PaddingBottom = UDim.new(0, 7), Parent = section })
	group._content.Parent = section
	group.Frame = section
	return group
end

function Tab:AddLeftGroupbox(title)
	return addGroup(self, self._left, title)
end

function Tab:AddRightGroupbox(title)
	return addGroup(self, self._right, title)
end

function Tab:Select()
	local set = self._set
	if set.current == self then
		return
	end
	local depth = 0
	for i, popup in popups do
		if self._button:IsDescendantOf(popup.frame) then
			depth = i
		end
	end
	closePopups(depth)
	for _, tab in set.tabs do
		local on = tab == self
		tab._page.Visible = on
		tab._bar.Visible = on
		tab._button.BackgroundTransparency = on and 0 or 1
		tab._title.FontFace = on and BOLD or REGULAR
		tab._title.Position = UDim2.fromOffset(8, on and 5 or 4)
		paint(tab._title, "TextColor3", on and "SelectedText" or "UnselectedText")
	end
	set.current = self
	local at = self._page.Position
	self._page.Position = at + UDim2.fromOffset(0, 8)
	tween(self._page, { Position = at })
end

-- The outer frame shared by every window. Size and Position describe the fill.
local function makeWindow(title, size, titleFont)
	local frame = new("Frame", { Size = UDim2.fromOffset(size.X, size.Y), BackgroundColor3 = "Background", Active = true, Visible = false }, {
		new("UIStroke", { Color = "Accent" }), glow(),
		new("TextLabel", { Text = title, FontFace = titleFont or BOLD, Position = UDim2.fromOffset(9, 5), Size = UDim2.new(1, -18, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd }),
	})
	local holder = new("Frame", { Position = UDim2.fromOffset(10, 24), Size = UDim2.new(1, -20, 1, -34), BackgroundColor3 = "PageHolder", Parent = frame }, { new("UIStroke", {}) })
	return frame, holder
end

-- The page area inside a holder. top is where its fill starts.
local function makePage(holder, top)
	return new("Frame", { Position = UDim2.fromOffset(7, top), Size = UDim2.new(1, -14, 1, -top - 7), BackgroundColor3 = "PageBackground", Parent = holder }, { new("UIStroke", {}) })
end

local function makeTabSet(holder)
	return {
		tabs = {},
		page = makePage(holder, 27),
		row = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(7, 7), Size = UDim2.new(1, -14, 0, 20), ZIndex = 2, Parent = holder }, { list(0, { FillDirection = HORIZONTAL }) }),
	}
end

-- plain tabs get an empty frame instead of scrolling columns.
local function addTab(set, name, plain)
	local tab = setmetatable({ Name = name, _set = set, _sections = 0 }, Tab)
	tab._button = new("Frame", {
		Size = UDim2.fromOffset(0, 20), BackgroundColor3 = "PageBackground", BackgroundTransparency = 1,
		LayoutOrder = #set.tabs + 1, Parent = set.row,
	})
	tab._title = new("TextLabel", {
		Text = name, TextColor3 = "UnselectedText", Position = UDim2.fromOffset(8, 4), Size = UDim2.fromOffset(0, 12),
		AutomaticSize = Enum.AutomaticSize.X, Parent = tab._button,
	})
	local function fit()
		tab._button.Size = UDim2.fromOffset(math.ceil(tab._title.TextBounds.X) + 16, 20)
	end
	tab._title:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	fit()
	tab._bar = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = tab._button }, {
		new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = "Accent" }),
		new("Frame", { Position = UDim2.fromOffset(-1, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = "Outline" }),
		new("Frame", { Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = "Outline" }),
	})
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = tab._button })
	hit.MouseButton1Click:Connect(function()
		tab:Select()
	end)

	if plain then
		tab._page = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = set.page })
	else
		local columns = list(8, { FillDirection = HORIZONTAL })
		local page = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), ScrollBarThickness = 0, Visible = false, Parent = set.page }, { columns, pad(12, 5, 6, 6) })
		tab._page = page
		local function column(order)
			return new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order, Parent = page }, { list(10) })
		end
		tab._left, tab._right = column(1), column(2)
		-- Two columns side by side, stacked when the window is narrow.
		local function arrange()
			local narrow = page.AbsoluteSize.X < 400
			columns.FillDirection = narrow and Enum.FillDirection.Vertical or HORIZONTAL
			local size = narrow and UDim2.fromScale(1, 0) or UDim2.new(0.5, -4, 0, 0)
			tab._left.Size, tab._right.Size = size, size
		end
		page:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrange)
		page:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			closePopups()
		end)
		arrange()
	end
	table.insert(set.tabs, tab)
	if #set.tabs == 1 then
		tab:Select()
	end
	return tab
end

----------------------------------------------------------------------
-- Color picker
----------------------------------------------------------------------

local function toHex(color)
	return "#" .. string.upper(color:ToHex())
end

-- options: Default, Transparency, Animated (adds the Settings tab with fading and rainbow)
local function attachColorPicker(el, flag, options)
	el.Value = options.Default or rgb(255, 255, 255)
	el.Transparency = options.Transparency or 0
	el.Mode = "Solid"
	el.ColorA, el.ColorB, el.Speed = rgb(255, 255, 255), rgb(0, 0, 0), 50
	local hue, sat, val = el.Value:ToHSV()
	local swatch = new("TextButton", {
		Size = UDim2.fromOffset(30, 12), LayoutOrder = 20, ZIndex = 3, BackgroundTransparency = 0, BackgroundColor3 = el.Value, Parent = el._slot,
	}, { shade(24, { { 0, 1 }, { 1, 0.42 } }), new("UIStroke", {}) })
	local renderPopup

	local function change(color, transparency)
		if color == el.Value and transparency == el.Transparency then
			return
		end
		el.Value, el.Transparency = color, transparency
		swatch.BackgroundColor3 = color
		el:_fire(color, transparency)
	end
	function el:Set(color, transparency)
		if typeof(color) ~= "Color3" then
			return
		end
		hue, sat, val = color:ToHSV()
		change(color, math.clamp(transparency or self.Transparency, 0, 1))
		if renderPopup then
			renderPopup()
		end
	end
	function el:SetMode(mode)
		self.Mode = mode
		animated[self] = mode ~= "Solid" or nil
	end
	-- Called every frame while the mode is not Solid.
	function el:_animate(clock)
		if self.Mode == "Rainbow" then
			self:Set(Color3.fromHSV(clock * self.Speed / 250 % 1, 0.75, 1))
		else
			self:Set(self.ColorA:Lerp(self.ColorB, (math.sin(clock * self.Speed / 25) + 1) / 2))
		end
	end
	function el:_save()
		return {
			color = toHex(self.Value), alpha = self.Transparency, mode = self.Mode,
			a = toHex(self.ColorA), b = toHex(self.ColorB), speed = self.Speed,
		}
	end
	function el:_load(saved)
		if type(saved) ~= "table" then
			return
		end
		local function read(hex, fallback)
			local ok, color = pcall(Color3.fromHex, hex)
			return ok and color or fallback
		end
		self:Set(read(saved.color, self.Value), tonumber(saved.alpha))
		if options.Animated then
			self.ColorA, self.ColorB = read(saved.a, self.ColorA), read(saved.b, self.ColorB)
			self.Speed = tonumber(saved.speed) or self.Speed
			self:SetMode((saved.mode == "Fading" or saved.mode == "Rainbow") and saved.mode or "Solid")
		end
	end

	swatch.MouseButton1Click:Connect(function()
		local index = popupFor(swatch)
		if index then
			closePopups(index - 1)
			return
		end
		local frame, holder = makeWindow(options.Text or "Colorpicker", Vector2.new(285, 312), REGULAR)
		local set = makeTabSet(holder)
		local page = addTab(set, "Color", true)._page

		local square = new("Frame", { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(194, 182), Active = true, Parent = page })
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), Parent = square }, { new("UIGradient", { Transparency = NumberSequence.new(0, 1) }) })
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(0, 0, 0), ZIndex = 2, Parent = square }, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }) })
		local cursor = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(4, 4), ZIndex = 3, Parent = square }, { new("UIStroke", { Color = rgb(0, 0, 0) }) })

		local function strip(x)
			local bar = new("Frame", { Position = UDim2.fromOffset(x, 6), Size = UDim2.fromOffset(17, 182), BackgroundColor3 = rgb(255, 255, 255), ClipsDescendants = true, Active = true, Parent = page })
			local marker = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.new(1, 0, 0, 1), ZIndex = 4, BackgroundColor3 = rgb(255, 255, 255), Parent = bar }, { new("UIStroke", { Color = rgb(0, 0, 0) }) })
			return bar, marker
		end
		local alphaBar, alphaMarker = strip(207)
		for i = 0, 11 do
			for j = 0, 1 do
				new("TextLabel", {
					Text = ICONS.checker, TextColor3 = rgb(190, 190, 190), TextStrokeTransparency = 1,
					Position = UDim2.fromOffset(j * 16, i * 16), Size = UDim2.fromOffset(16, 12), Parent = alphaBar,
				})
			end
		end
		local alphaFill = new("Frame", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = alphaBar }, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0, 1) }) })
		local hueBar, hueMarker = strip(229)
		local stops = {}
		for i = 0, 6 do
			table.insert(stops, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6 % 1, 1, 1)))
		end
		new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), Parent = hueBar }, { new("UIGradient", { Rotation = 90, Color = ColorSequence.new(stops) }) })

		local function entry(y, parse)
			local textBox = new("TextBox", { Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0), Parent = box({ Position = UDim2.fromOffset(6, y), Size = UDim2.fromOffset(239, 18), Parent = page }) })
			textBox.FocusLost:Connect(function()
				local ok, color = pcall(parse, textBox.Text)
				if ok and color then
					el:Set(color)
				end
				if renderPopup then
					renderPopup()
				end
			end)
			return textBox
		end
		local rgbBox = entry(195, function(text)
			local r, g, b = string.match(text, "(%d+)%D+(%d+)%D+(%d+)")
			return r and rgb(math.min(tonumber(r), 255), math.min(tonumber(g), 255), math.min(tonumber(b), 255))
		end)
		local hexBox = entry(220, Color3.fromHex)

		function renderPopup()
			square.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
			alphaFill.BackgroundColor3 = el.Value
			cursor.BackgroundColor3 = el.Value
			cursor.Position = UDim2.fromScale(sat, 1 - val)
			alphaMarker.Position = UDim2.fromScale(0, el.Transparency)
			hueMarker.Position = UDim2.fromScale(0, hue)
			local c = el.Value
			rgbBox.Text = string.format("%d, %d, %d", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
			hexBox.Text = toHex(c)
		end
		-- hue/sat/val are kept apart from Value so dragging through grey or black keeps the hue.
		local function pick(transparency)
			change(Color3.fromHSV(hue, sat, val), transparency or el.Transparency)
			if renderPopup then
				renderPopup()
			end
		end
		local function along(bar, position)
			return math.clamp((position.Y - bar.AbsolutePosition.Y) / bar.AbsoluteSize.Y, 0, 1)
		end
		onDrag(square, function(position)
			sat = math.clamp((position.X - square.AbsolutePosition.X) / square.AbsoluteSize.X, 0, 1)
			val = 1 - along(square, position)
			pick()
		end)
		onDrag(hueBar, function(position)
			hue = along(hueBar, position)
			pick()
		end)
		onDrag(alphaBar, function(position)
			pick(along(alphaBar, position))
		end)

		if options.Animated then
			local group = plainGroup({ Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 1, -12), Parent = addTab(set, "Settings", true)._page })
			group:AddDropdown(nil, { Internal = true, Text = "Mode", Values = { "Solid", "Fading", "Rainbow" }, Default = el.Mode, Callback = function(mode) el:SetMode(mode) end })
			group:AddColorPicker(nil, { Internal = true, Text = "Color", Default = el.ColorA, Callback = function(color) el.ColorA = color end })
			group:AddColorPicker(nil, { Internal = true, Text = "Color", Default = el.ColorB, Callback = function(color) el.ColorB = color end })
			group:AddSlider(nil, { Internal = true, Text = "Speed", Min = 1, Max = 100, Default = el.Speed, Suffix = "%", Callback = function(speed) el.Speed = speed end })
		end
		renderPopup()
		openPopup(frame, swatch, 285, 312, function()
			renderPopup = nil
		end)
	end)
	register(flag, el, options)
	return el
end

-- options: Text, Default (Color3), Transparency, Animated, Callback(color, transparency)
function Group:AddColorPicker(flag, options)
	return attachColorPicker(makeElement(self, "ColorPicker", options, 12, "UnselectedText"), flag, options)
end

-- An element that lives in a toggle's row.
local function addon(host, kind)
	assert(host.Type == "Toggle", "Quartz: Add" .. kind .. " on an element works for toggles only")
	return setmetatable({ Type = kind, Row = host.Row, _slot = host._slot, _label = host._label, _scrim = host._scrim, _listeners = {} }, Element)
end

function Element:AddKeybind(flag, options)
	attachKeybind(addon(self, "Keybind"), self, flag, options or {})
	return self
end

function Element:AddColorPicker(flag, options)
	attachColorPicker(addon(self, "ColorPicker"), flag, options or {})
	return self
end

----------------------------------------------------------------------
-- Library functions
----------------------------------------------------------------------

local topZ = 1

local function setOpen(win, open)
	if win.Open == open then
		return
	end
	win.Open = open
	if win._icon then
		paint(win._icon, "TextColor3", open and "Accent" or "UnselectedText", true)
	end
	if Library.Visible then
		fade(win.Frame, open)
	end
end

local function addWindow(frame, position, icon, open)
	frame.Position = UDim2.fromOffset(math.round(position.X), math.round(position.Y))
	frame.Parent = layer
	draggable(frame, frame)
	local win = { Frame = frame, Open = false, _home = frame.Position }
	table.insert(windows, win)
	if icon then
		local cell = box({ Size = UDim2.fromOffset(25, 26), LayoutOrder = #windows, Parent = dock.cells })
		win._icon = new("TextLabel", {
			Text = ICONS[icon] or icon, TextStrokeTransparency = 1, TextColor3 = "UnselectedText", TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1), Parent = cell,
		})
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = cell })
		hit.MouseButton1Click:Connect(function()
			setOpen(win, not win.Open)
		end)
	end
	if open ~= false then
		setOpen(win, true)
	end
	return win
end

function Library:SetAccent(color)
	self:SetColor("Accent", color)
end

function Library:Toggle(visible)
	if visible == nil then
		visible = not self.Visible
	end
	if visible == self.Visible or not main then
		return
	end
	self.Visible = visible
	closePopups()
	if tooltip.Visible then
		fade(tooltip, false)
	end
	for _, win in windows do
		if win.Open then
			fade(win.Frame, visible)
		end
	end
	fade(dock.frame, visible)
	openButton.Visible = not visible and UIS.TouchEnabled
	hud.modal.Visible = visible
end

-- options: Title (optional, accent), Content, Duration (seconds), Type ("Info" | "Danger"). A string works too.
function Library:Notify(options)
	if self.Unloaded or not notifyHolder then
		return
	end
	if type(options) == "string" then
		options = { Content = options }
	end
	local duration = options.Duration or 5
	local color = options.Type == "Danger" and rgb(230, 80, 80) or "Accent"
	-- Without content the title is the message.
	local title, message = options.Title, options.Content
	if not message then
		title, message = nil, title or ""
	end
	local text = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY }, { list(3), pad(10, 8, 10, 10) })
	local function line(content, props)
		props.Text = content
		props.TextWrapped = true
		props.LineHeight = 1.4
		props.Parent = text
		new("UISizeConstraint", { MaxSize = Vector2.new(320, math.huge), Parent = autoLabel(props) })
	end
	if title then
		line(title, { FontFace = BOLD, TextColor3 = color, LayoutOrder = 1 })
	end
	line(message, { LayoutOrder = 2 })
	local holder = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Visible = false, Parent = notifyHolder })
	local card = box({ AutomaticSize = Enum.AutomaticSize.XY, Position = UDim2.fromOffset(-60, 0), Active = true, Parent = holder }, { text })
	local lines = new("Frame", { BackgroundTransparency = 1, Parent = card }, { new("Frame", { Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = color }) })
	-- Follows the text by hand: a scale size inside an automatic parent would stretch it.
	local function fit()
		lines.Size = UDim2.fromOffset(text.AbsoluteSize.X, text.AbsoluteSize.Y)
	end
	text:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	local progress = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = color, Parent = lines })

	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		tween(card, { Position = UDim2.fromOffset(-60, 0) })
		fade(holder, false, function()
			holder:Destroy()
		end)
	end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = lines })
	hit.MouseButton1Click:Connect(close)
	fade(holder, true)
	tween(card, { Position = UDim2.new() })
	TweenService:Create(progress, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(0, 2) }):Play()
	task.delay(duration, close)
end

function Library:SetWatermark(visible)
	hud.watermark.Visible = visible
end

function Library:SetKeybindList(visible)
	hud.keybinds.Visible = visible
end

function Library:SetSpectatorList(visible)
	hud.spectators.Visible = visible
end

-- names: array of strings to show under "Spectators".
function Library:SetSpectators(names)
	hud.spectatorNames.Text = table.concat(names, "\n")
	hud.spectatorNames.Visible = #names > 0
end

function Library:OnUnload(fn)
	table.insert(unloadCallbacks, fn)
end

function Library:Unload()
	if self.Unloaded then
		return
	end
	self.Unloaded = true
	for _, connection in connections do
		connection:Disconnect()
	end
	for _, fn in unloadCallbacks do
		task.spawn(fn)
	end
	if gui then
		gui:Destroy()
	end
end

----------------------------------------------------------------------
-- Screen setup and global input
----------------------------------------------------------------------

local function ensureGui(title)
	if gui then
		return
	end
	local parent = gethui and gethui() or Players.LocalPlayer:WaitForChild("PlayerGui")
	-- Running a script twice replaces its window. Destroying the old gui unloads the old library.
	local previous = parent:FindFirstChild("Quartz_" .. title)
	if previous then
		previous:Destroy()
	end
	gui = new("ScreenGui", {
		Name = "Quartz_" .. title, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = parent,
	})
	gui.Destroying:Once(function()
		Library:Unload()
	end)
	local function full(z)
		return new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z, Parent = gui })
	end
	local hudLayer
	hudLayer, layer, overlay = full(1), full(2), full(3)

	notifyHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(31, 81), Size = UDim2.fromOffset(330, 600), ZIndex = 20, Parent = overlay }, { list(7) })
	tooltip = box({ AutomaticSize = Enum.AutomaticSize.XY, Visible = false, ZIndex = 40, Parent = overlay }, { list(4), pad(8, 9, 8, 9) })
	autoLabel({ Name = "Title", FontFace = BOLD, TextColor3 = "Accent", LayoutOrder = 1, Parent = tooltip })
	new("UISizeConstraint", { MaxSize = Vector2.new(260, math.huge), Parent = autoLabel({ Name = "Message", TextWrapped = true, LineHeight = 1.4, LayoutOrder = 2, Parent = tooltip }) })

	hud = {}
	local body
	hud.watermark, body = hudBox(hudLayer, UDim2.fromOffset(60, 60), pad(8, 9, 8, 9))
	hud.watermark.Visible = false
	new("UIListLayout", { FillDirection = HORIZONTAL, SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	hud.watermarkTitle = autoLabel({ Text = title, FontFace = BOLD, TextColor3 = "Accent", LayoutOrder = 1, Parent = body })
	hud.watermarkText = autoLabel({ LayoutOrder = 2, Parent = body })

	hud.spectators, body = hudBox(hudLayer, UDim2.fromOffset(396, 116), pad(12, 12, 12, 12))
	hud.spectators.Visible = false
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), Parent = body })
	autoLabel({ Text = "Spectators", FontFace = BOLD, LayoutOrder = 1, Parent = body })
	hud.spectatorNames = autoLabel({ LineHeight = 1.4, Visible = false, LayoutOrder = 2, Parent = body })

	hud.keybinds = new("Frame", {
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Position = UDim2.new(0, 24, 0.45, 0), Active = true, Visible = false, Parent = hudLayer,
	}, { list(2) })
	new("Frame", { BackgroundColor3 = "Accent", AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 21), LayoutOrder = 1, Parent = hud.keybinds }, {
		shade(20, { { 0, 0.72 }, { 0.45, 0.86 }, { 0.6, 0.6 }, { 0.8, 0.84 }, { 1, 0.66 } }), glow(), pad(0, 7, 0, 5),
		new("TextLabel", { Text = "Keybinds", FontFace = BOLD, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0) }),
	})
	hud.keybindRows = new("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, LayoutOrder = 2, Parent = hud.keybinds }, { list(2) })
	draggable(hud.keybinds, hud.keybinds)
	-- Frees the mouse in first person while the menu is open.
	hud.modal = new("TextButton", { Modal = true, Size = UDim2.new(), Visible = false, Parent = gui })

	bind(RunService.Heartbeat, function()
		for el in animated do
			el:_animate(os.clock())
		end
	end)
	bind(UIS.InputBegan, function(input, processed)
		if capture then
			local name = keyName(input)
			if name == "Escape" or name == "Backspace" then
				capture("None")
			elseif name or isPress(input) then
				capture(name)
			end
			return
		end
		if isPress(input) then
			-- Close popups down to the one that was clicked.
			for i = #popups, 1, -1 do
				if inside(popups[i].frame, input.Position) or inside(popups[i].anchor, input.Position) then
					break
				end
				closePopups(i - 1)
			end
			-- Raise the clicked window, unless the click landed on a popup.
			local top
			for _, win in windows do
				if #popups == 0 and win.Frame.Visible and inside(win.Frame, input.Position) and (not top or win.Frame.ZIndex > top.Frame.ZIndex) then
					top = win
				end
			end
			if top then
				topZ += 1
				top.Frame.ZIndex = topZ
			end
		end
		local name = keyName(input)
		if not name or UIS:GetFocusedTextBox() then
			return
		elseif name == Library.ToggleKey then
			-- Ignores `processed`: games that bind this key would otherwise lock the menu shut.
			Library:Toggle()
			return
		elseif processed then
			return
		end
		for _, key in keybinds do
			if key.Value == name then
				key:_key(true)
			end
		end
	end)
	bind(UIS.InputEnded, function(input)
		if drag and (input == drag.input or input.UserInputType == Enum.UserInputType.MouseButton1 and isPress(drag.input)) then
			endDrag()
		end
		local name = keyName(input)
		for _, key in keybinds do
			if name and key.Value == name and key.Mode == "Hold" then
				key:_key(false)
			end
		end
	end)
	bind(UIS.InputChanged, function(input)
		if drag and (input == drag.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
			drag.move(input.Position)
		end
	end)
end

local function screenSize()
	return workspace.CurrentCamera.ViewportSize
end

----------------------------------------------------------------------
-- Loader
----------------------------------------------------------------------

-- options: Title, Products = { { Name, Updated, Status, StatusColor, Image } }, OnExecute(product), OnExit()
function Library:CreateLoader(options)
	ensureGui(options.Title or "Loader")
	local size, screen = Vector2.new(534, 308), screenSize()
	local frame, holder = makeWindow(options.Title or "Loader", size, REGULAR)
	frame.Position = UDim2.fromOffset(math.max(0, (screen.X - size.X) // 2), math.max(0, (screen.Y - size.Y) // 2))
	frame.Parent = layer
	draggable(frame, frame)
	local section = makeSection("Products", { Position = UDim2.fromOffset(6, 12), Size = UDim2.new(1, -12, 1, -18), Parent = makePage(holder, 7) }, REGULAR)
	local names, byName = {}, {}
	for _, product in options.Products do
		table.insert(names, product.Name)
		byName[product.Name] = product
	end

	local info = box({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 7, 1, -7), Size = UDim2.new(1, -14, 0, 72), Parent = section })
	local image = new("ImageLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(52, 52), Parent = info })
	local lines = {}
	for i = 1, 3 do
		lines[i] = new("TextLabel", { Position = UDim2.fromOffset(76, i * 15 - 1), Size = UDim2.new(1, -230, 0, 12), RichText = true, Parent = info })
	end
	local state = { _count = 0 }
	local function render()
		local product = byName[state.Value]
		image.Image = product.Image or ""
		lines[1].Text = "Game: " .. product.Name
		lines[2].Text = "Last Updated: " .. (product.Updated or "N/A")
		lines[3].Text = string.format('Status: <font color="%s">%s</font>', toHex(product.StatusColor or rgb(80, 220, 80)), product.Status or "Online")
	end
	local body = box({ Position = UDim2.fromOffset(7, 37), Size = UDim2.new(1, -14, 1, -124), Parent = section })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), Parent = body }, { list(0) })
	local restyle, filter
	makeChoice(state, { Values = names, Default = names[1] }, function()
		restyle()
		render()
	end)
	state._fire = function() end
	restyle, filter = optionRows(state, scroll)
	searchField({ Position = UDim2.fromOffset(7, 12), Size = UDim2.new(1, -14, 0, 18), Parent = section }, function(query)
		filter(query)
	end)
	render()

	local loader = {}
	function loader:Close(done)
		fade(frame, false, function()
			frame:Destroy()
			if done then
				done()
			end
		end)
	end
	local group = plainGroup({ Position = UDim2.new(1, -142, 0, 12), Size = UDim2.fromOffset(130, 46), Parent = info })
	group:AddButton({ Text = "Execute", Callback = function()
		loader:Close(function()
			options.OnExecute(byName[state.Value])
		end)
	end })
	group:AddButton({ Text = "Exit", Callback = function()
		loader:Close(function()
			if options.OnExit then
				options.OnExit()
			end
			if not main then
				self:Unload()
			end
		end)
	end })
	fade(frame, true)
	return loader
end

----------------------------------------------------------------------
-- Window and side panels
----------------------------------------------------------------------

local Window = {}
Window.__index = Window

function Window:AddTab(name)
	return addTab(self._set, name)
end

-- Where side panels sit around the main window; nil when the screen is too small to show them at start.
function Window:_place(slot, size)
	if self._wide then
		return self._slots[slot], true
	end
	local screen = screenSize()
	return Vector2.new(math.max(0, (screen.X - size.X) // 2), math.max(0, (screen.Y - size.Y) // 2)), false
end

-- An extra window with its own tabs. options: Title, Size (Vector2), Position (Vector2), Icon, Open
function Window:AddPanel(options)
	local size = options.Size or Vector2.new(400, 400)
	local frame, holder = makeWindow(options.Title, size)
	local position = options.Position or self:_place("none", size) or (screenSize() - size) / 2
	local panel = setmetatable({ _set = makeTabSet(holder) }, { __index = { AddTab = Window.AddTab } })
	panel.Window = addWindow(frame, position, options.Icon or string.sub(options.Title, 1, 1), options.Open)
	return panel
end

local PRIORITY_COLORS = { Client = rgb(118, 128, 205), Friendly = rgb(70, 200, 90), Enemy = rgb(230, 80, 80), Neutral = rgb(255, 255, 255) }

-- options: Title, OnSelect(player), OnPriority(player, priority), Buttons = { { Text, Callback(player) } }
function Window:AddPlayerList(options)
	options = options or {}
	local size = Vector2.new(535, 531)
	local frame, holder = makeWindow(options.Title or "Playerlist", size)
	local position, open = self:_place("players", size)
	local section = makeSection("Players", { Position = UDim2.fromOffset(6, 12), Size = UDim2.new(1, -12, 1, -18), Parent = makePage(holder, 7) }, REGULAR)
	local playerList = { Selected = Players.LocalPlayer }
	local priorities, rows = {}, {}
	local query = ""

	local footer = 58 + 26 * math.max(0, #(options.Buttons or {}))
	footer = math.max(footer, 84)
	local tableBox = box({ Position = UDim2.fromOffset(7, 38), Size = UDim2.new(1, -14, 1, -(38 + footer + 15)), Parent = section })
	local function cells(parent, texts, font)
		local labels = {}
		for i, text in texts do
			labels[i] = new("TextLabel", {
				Text = text, FontFace = font or REGULAR, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.new((i - 1) / 3, 4, 0, 0), Size = UDim2.new(1 / 3, -8, 1, 0), Parent = parent,
			})
		end
		return labels
	end
	cells(new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Parent = tableBox }), { "Name", "Team", "Priority" })
	new("Frame", { Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = "Outline", Parent = tableBox })
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(1, 23), Size = UDim2.new(1, -2, 1, -24), Parent = tableBox }, { list(0) })

	local detail = box({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 7, 1, -7), Size = UDim2.new(1, -14, 0, footer), Parent = section })
	local avatar = new("ImageLabel", { BackgroundColor3 = "PageHolder", Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(62, 62), Parent = detail }, { new("UIStroke", {}) })
	local info = {}
	for i = 1, 3 do
		info[i] = new("TextLabel", { Position = UDim2.fromOffset(84, i * 15 - 4), Size = UDim2.new(1, -236, 0, 12), TextTruncate = Enum.TextTruncate.AtEnd, Parent = detail })
	end
	local controls = plainGroup({ Position = UDim2.new(1, -142, 0, 10), Size = UDim2.new(0, 130, 1, -12), Parent = detail })
	local picker = controls:AddDropdown(nil, { Internal = true, Text = "Priority", Values = { "Neutral", "Friendly", "Enemy" }, Default = "Neutral" })
	for _, button in options.Buttons or {} do
		controls:AddButton({ Text = button.Text, Callback = function() button.Callback(playerList.Selected) end })
	end

	function playerList:GetPriority(player)
		return player == Players.LocalPlayer and "Client" or priorities[player.UserId] or "Neutral"
	end
	local function render()
		for player, row in rows do
			local selected, priority = player == playerList.Selected, playerList:GetPriority(player)
			row.frame.BackgroundTransparency = selected and 0 or 1
			row.labels[1].FontFace = selected and BOLD or REGULAR
			paint(row.labels[1], "TextColor3", selected and "Accent" or "SelectedText")
			row.labels[2].Text = player.Team and player.Team.Name or "None"
			row.labels[3].Text = priority
			row.labels[3].TextColor3 = PRIORITY_COLORS[priority]
			row.frame.Visible = query == "" or string.find(string.lower(player.Name .. " " .. player.DisplayName), query, 1, true) ~= nil
		end
		local player = playerList.Selected
		avatar.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", player.UserId)
		info[1].Text = string.format("Name: %s (%s)", player.DisplayName, player.Name)
		info[2].Text = "Priority: " .. playerList:GetPriority(player)
		info[3].Text = "Team: " .. (player.Team and player.Team.Name or "None")
	end
	local syncing = false
	function playerList:Select(player)
		self.Selected = player
		syncing = true
		picker:Set(priorities[player.UserId] or "Neutral")
		syncing = false
		picker:SetDisabled(player == Players.LocalPlayer)
		render()
		if options.OnSelect then
			task.spawn(options.OnSelect, player)
		end
	end
	function playerList:SetPriority(player, priority)
		assert(PRIORITY_COLORS[priority] and priority ~= "Client", "Quartz: unknown priority '" .. tostring(priority) .. "'")
		if player == Players.LocalPlayer then
			return
		end
		priorities[player.UserId] = priority
		if player == self.Selected then
			syncing = true
			picker:Set(priority)
			syncing = false
		end
		render()
		if options.OnPriority then
			task.spawn(options.OnPriority, player, priority)
		end
	end
	local function applyPicker(priority)
		if not syncing then
			playerList:SetPriority(playerList.Selected, priority)
		end
	end
	-- Runs in step with Set, unlike OnChanged listeners that may be resumed later.
	picker._fire = function(_, priority)
		applyPicker(priority)
	end

	local function add(player)
		local rowFrame = new("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = "Outline", LayoutOrder = player == Players.LocalPlayer and 0 or 1, Parent = scroll })
		local labels = cells(rowFrame, { player.DisplayName, "", "" })
		painted[labels[3]].TextColor3 = nil -- colored by priority, not by the theme
		for i = 1, 2 do
			new("Frame", { Position = UDim2.new(i / 3, 0, 0, 5), Size = UDim2.fromOffset(1, 12), BackgroundColor3 = "SelectedText", Parent = rowFrame })
		end
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = rowFrame })
		hit.MouseButton1Click:Connect(function()
			playerList:Select(player)
		end)
		rows[player] = { frame = rowFrame, labels = labels }
		bind(player:GetPropertyChangedSignal("Team"), function()
			if rows[player] then
				render()
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		add(player)
	end
	bind(Players.PlayerAdded, function(player)
		add(player)
		render()
	end)
	bind(Players.PlayerRemoving, function(player)
		if rows[player] then
			rows[player].frame:Destroy()
			rows[player] = nil
		end
		if playerList.Selected == player then
			playerList:Select(Players.LocalPlayer)
		end
	end)
	searchField({ Position = UDim2.fromOffset(7, 12), Size = UDim2.new(1, -14, 0, 18), Parent = section }, function(text)
		query = string.lower(text)
		render()
	end)
	playerList:Select(Players.LocalPlayer)
	playerList.Window = addWindow(frame, position, options.Icon or "players", open)
	return playerList
end

-- A grid of image cards. options: Title, Icon, OnAdd (shows an "Add" card)
function Window:AddGrid(options)
	local size = Vector2.new(582, 448)
	local frame, holder = makeWindow(options.Title, size)
	local position, open = self:_place("grid", size)
	local scroll = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), Parent = makePage(holder, 7) }, {
		pad(6, 6, 6, 6),
		new("UIGridLayout", { CellSize = UDim2.fromOffset(103, 103), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local grid, count = {}, 0
	local function card(text, color, callback)
		count += 1
		local cell = box({ LayoutOrder = count, Parent = scroll })
		local label = new("TextLabel", {
			Text = text, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.new(0, 4, 1, color == "SelectedText" and -24 or -38), Size = UDim2.new(1, -8, 0, 12), Parent = cell,
		})
		local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = cell })
		hit.MouseEnter:Connect(function() paint(label, "TextColor3", "Accent", true) end)
		hit.MouseLeave:Connect(function() paint(label, "TextColor3", color, true) end)
		hit.MouseButton1Click:Connect(function()
			if callback then
				task.spawn(callback)
			end
		end)
		return cell
	end
	-- options: Text, Image (asset id), Callback. Returns a function that removes the card.
	function grid:AddCard(cardOptions)
		local cell = card(cardOptions.Text, "SelectedText", cardOptions.Callback)
		local image = cardOptions.Image
		new("ImageLabel", {
			Image = type(image) == "number" and "rbxassetid://" .. image or image or "", BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 11), Size = UDim2.fromOffset(60, 60), Parent = cell,
		})
		return function()
			cell:Destroy()
		end
	end
	if options.OnAdd then
		new("TextLabel", {
			Text = ICONS.add, TextStrokeTransparency = 1, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 35),
			Size = UDim2.new(1, 0, 0, 12), Parent = card("Add", "UnselectedText", options.OnAdd),
		})
	end
	grid.Window = addWindow(frame, position, options.Icon or "brush", open)
	return grid
end

-- Shows your own character with a sample overlay. Set(part, visible) switches the parts:
-- Box, Name, Health, Distance, Tool, Flags. SetColor(part, color) recolors them.
function Window:AddPreview(options)
	options = options or {}
	local size = Vector2.new(330, 408)
	local frame, holder = makeWindow(options.Title or "Preview", size)
	local position, open = self:_place("preview", size)
	local page = makePage(holder, 7)
	local area = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(122, 182), BackgroundTransparency = 1, Parent = page })
	local view = new("ViewportFrame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(138, 138, 138), BorderSizePixel = 0, Ambient = rgb(170, 170, 170), LightColor = rgb(255, 255, 255), Parent = area })
	local camera = new("Camera", { FieldOfView = 40, Parent = view })
	view.CurrentCamera = camera

	local function text(content, props)
		props.Text = content
		props.Parent = area
		return new("TextLabel", props)
	end
	local CENTER = Enum.TextXAlignment.Center
	local parts = {
		Box = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = area }, {
			new("UIStroke", { Color = rgb(255, 255, 255) }), new("UIShadow", { Color = rgb(255, 255, 255), Transparency = 0.75, BlurRadius = UDim.new(0, 18) }),
		}),
		Name = text(Players.LocalPlayer.DisplayName, { Position = UDim2.new(-0.5, 0, 0, -17), Size = UDim2.new(2, 0, 0, 12), TextXAlignment = CENTER }),
		Flags = text("Flags", { Position = UDim2.new(1, 6, 0, -2), Size = UDim2.fromOffset(60, 12) }),
		Distance = text("100st", { Position = UDim2.new(0, 0, 1, 4), Size = UDim2.new(1, 0, 0, 12), TextXAlignment = CENTER }),
		Tool = text("none", { Position = UDim2.new(0, 0, 1, 19), Size = UDim2.new(1, 0, 0, 12), TextXAlignment = CENTER }),
		Health = new("Frame", { Position = UDim2.new(0, -7, 0, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = rgb(255, 255, 255), Parent = area }, {
			new("UIStroke", { Color = rgb(0, 0, 0) }),
			new("UIGradient", { Rotation = 90, Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, rgb(0, 255, 0)), ColorSequenceKeypoint.new(0.5, rgb(255, 165, 0)), ColorSequenceKeypoint.new(1, rgb(255, 0, 0)),
			}) }),
		}),
	}
	local model
	local function load(character)
		if model then
			model:Destroy()
		end
		local archivable = character.Archivable
		character.Archivable = true
		model = character:Clone()
		character.Archivable = archivable
		for _, inst in model:GetDescendants() do
			if inst:IsA("LuaSourceContainer") then
				inst:Destroy()
			end
		end
		model.Parent = view
		model:PivotTo(CFrame.new())
		camera.CFrame = CFrame.lookAt(Vector3.new(0, 0.2, -9.5), Vector3.new(0, -0.1, 0))
	end
	if Players.LocalPlayer.Character then
		load(Players.LocalPlayer.Character)
	end
	bind(Players.LocalPlayer.CharacterAppearanceLoaded, load)
	bind(RunService.Heartbeat, function()
		if model and frame.Visible then
			model:PivotTo(CFrame.Angles(0, os.clock() * 0.6 % (2 * math.pi), 0))
		end
	end)

	local preview = {}
	function preview:Set(part, visible)
		assert(parts[part], "Quartz: unknown preview part '" .. tostring(part) .. "'").Visible = visible
	end
	function preview:SetColor(part, color)
		local inst = assert(parts[part], "Quartz: unknown preview part '" .. tostring(part) .. "'")
		if inst:IsA("TextLabel") then
			painted[inst].TextColor3 = nil
			inst.TextColor3 = color
		elseif part == "Box" then
			inst:FindFirstChildOfClass("UIStroke").Color = color
			inst:FindFirstChildOfClass("UIShadow").Color = color
		else
			inst:FindFirstChildOfClass("UIGradient").Color = ColorSequence.new(color)
		end
	end
	preview.Window = addWindow(frame, position, options.Icon or "person", open)
	return preview
end

-- options: Title, Content, Buttons = { { Text, Variant, Callback } }
function Window:Dialog(options)
	closePopups()
	local shadeFrame = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(0, 0, 0), BackgroundTransparency = 0.5, ZIndex = 50, Visible = false, Parent = main })
	local frame, holder = makeWindow(options.Title or "", Vector2.new(320, 0))
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.Visible = true
	frame.Parent = shadeFrame
	holder.Size = UDim2.new(1, -20, 0, 0)
	holder.AutomaticSize = Enum.AutomaticSize.Y
	new("UIPadding", { PaddingBottom = UDim.new(0, 10), Parent = frame })
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), Parent = holder })
	local group = plainGroup({ Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = holder })
	group:AddLabel(options.Content or "")
	local buttons = {}
	for i, action in options.Buttons or { { Text = "OK" } } do
		buttons[i] = { Text = action.Text, Variant = action.Variant, Callback = function()
			fade(shadeFrame, false, function()
				shadeFrame:Destroy()
			end)
			if action.Callback then
				action.Callback()
			end
		end }
	end
	group:AddButtons(buttons)
	fade(shadeFrame, true)
end

----------------------------------------------------------------------
-- Configs
----------------------------------------------------------------------

local function configPath(folder, name)
	-- Letters, digits, space, - and _ only, so a name can never leave the folder.
	name = string.match(string.gsub(tostring(name or ""), "[^%w%-_ ]", ""), "^%s*(.-)%s*$")
	if name == "" then
		return nil
	end
	return folder .. "/" .. name .. ".json"
end

function Window:SaveConfig(name)
	if not hasFiles then
		return false, "File access is not available here"
	end
	local path = configPath(self._folder, name)
	if not path then
		return false, "Enter a config name"
	end
	local flags = {}
	for _, el in elements do
		if not el.NoSave then
			local value = el.Value
			if el._save then
				value = el:_save()
			elseif value == nil then
				value = { __none = true } -- JSON objects cannot hold nil
			end
			flags[el.Flag] = value
		end
	end
	local ok, err = pcall(function()
		ensureFolder(self._folder)
		env.writefile(path, HttpService:JSONEncode({ version = 2, flags = flags }))
	end)
	return ok, not ok and tostring(err) or nil
end

function Window:LoadConfig(name)
	local path = hasFiles and configPath(self._folder, name)
	if not path or not env.isfile(path) then
		return false, "Config not found"
	end
	local ok, data = pcall(function()
		return HttpService:JSONDecode(env.readfile(path))
	end)
	if not ok or type(data) ~= "table" or type(data.flags) ~= "table" then
		return false, "Config file is damaged"
	end
	for _, el in elements do
		local value = data.flags[el.Flag]
		if value == nil or el.NoSave then
			continue
		elseif el._load then
			el:_load(value)
		elseif type(value) == "table" and value.__none then
			el:Set(nil)
		else
			el:Set(value)
		end
	end
	return true
end

function Window:DeleteConfig(name)
	local path = hasFiles and configPath(self._folder, name)
	if not path or not env.isfile(path) then
		return false, "Config not found"
	end
	return (pcall(env.delfile, path))
end

function Window:ListConfigs()
	local names = {}
	if hasFiles and env.isfolder(self._folder) then
		for _, path in env.listfiles(self._folder) do
			local name = string.match(path, "([^/\\]+)%.json$")
			if name then
				table.insert(names, name)
			end
		end
		table.sort(names)
	end
	return names
end

-- Pass nil to turn autoload off.
function Window:SetAutoload(name)
	if hasFiles and env.isfolder(self._folder) then
		env.writefile(self._folder .. "/autoload.txt", name or "")
	end
end

-- Call once, after every element has been created.
function Window:LoadAutoload()
	local path = self._folder .. "/autoload.txt"
	if hasFiles and env.isfile(path) then
		local name = env.readfile(path)
		if name ~= "" then
			return self:LoadConfig(name)
		end
	end
	return false
end

----------------------------------------------------------------------
-- Settings tab
----------------------------------------------------------------------

local THEME_LABELS = {
	{ "ElementBackground", "Element Background" }, { "SelectedText", "Selected Text" }, { "PageHolder", "Page Holder Background" },
	{ "UnselectedText", "Unselected Text" }, { "LowerGradient", "Lower Gradient" }, { "Outline", "Outline" },
	{ "PageBackground", "Page Background" }, { "Background", "Background" }, { "UpperGradient", "Upper Gradient" }, { "Accent", "Accent" },
}

-- Adds a ready-made tab: configs, menu behaviour, HUD and theme colors.
function Window:AddSettingsTab(name)
	local tab = self:AddTab(name or "Settings")

	local configs = tab:AddLeftGroupbox("Configuration")
	if hasFiles then
		local listing = configs:AddList("QuartzConfigList", { Text = "Configs", Values = self:ListConfigs(), Rows = 6, NoSave = true, AllowNull = true })
		local nameBox = configs:AddInput("QuartzConfigName", { Text = "Config Name:", Placeholder = "Type config name here...", NoSave = true })
		listing:OnChanged(function(value)
			nameBox:Set(value or "")
		end)
		local function report(message, ok, err)
			Library:Notify({ Content = ok and message or err or "Something went wrong", Type = ok and "Info" or "Danger", Duration = 3 })
			listing:SetValues(self:ListConfigs())
		end
		local function target()
			return nameBox.Value
		end
		configs:AddButtons({
			{ Text = "Save", Callback = function() report("Saved config " .. target(), self:SaveConfig(target())) end },
			{ Text = "Load", Callback = function() report("Loaded config " .. target(), self:LoadConfig(target())) end },
		})
		configs:AddButtons({
			{ Text = "Delete", Confirm = true, Callback = function() report("Deleted config " .. target(), self:DeleteConfig(target())) end },
			{ Text = "Refresh", Callback = function() listing:SetValues(self:ListConfigs()) end },
		})
		configs:AddButton({ Text = "Load Selected On Start", Callback = function()
			self:SetAutoload(listing.Value)
			Library:Notify({ Content = listing.Value and listing.Value .. " will load on start" or "Load on start is off", Duration = 3 })
		end })
	else
		configs:AddLabel("Saving needs file access, which is not available here.")
	end

	local menu = tab:AddLeftGroupbox("Menu")
	menu:AddDropdown("QuartzEasingStyle", {
		Text = "Easing Style", Values = { "Linear", "Cubic", "Quad", "Quart", "Quint", "Sine", "Exponential", "Back", "Circular" }, Default = Library.EasingStyle,
		Callback = function(value) Library.EasingStyle = value end,
	})
	menu:AddDropdown("QuartzEasingDirection", {
		Text = "Easing Direction", Values = { "In", "Out", "InOut" }, Default = Library.EasingDirection,
		Callback = function(value) Library.EasingDirection = value end,
	})
	menu:AddSlider("QuartzTweenSpeed", {
		Text = "Tweening Speed", Min = 0, Max = 1, Increment = 0.05, Default = Library.TweenSpeed, Suffix = "s",
		Callback = function(value) Library.TweenSpeed = value end,
	})
	local key = menu:AddKeybind("QuartzMenuKey", { Text = "Menu Bind", Default = Library.ToggleKey })
	key:OnChanged(function(value)
		if value == "None" then
			key:Set("RightShift") -- without a key the menu could not be reopened
			return
		end
		Library.ToggleKey = value
	end)
	menu:AddButton({ Text = "Reset Menu Positions", Callback = function()
		for _, win in windows do
			tween(win.Frame, { Position = win._home })
		end
	end })
	menu:AddButton({ Text = "Unload", Confirm = true, Callback = function() Library:Unload() end })

	local display = tab:AddRightGroupbox("HUD")
	display:AddToggle("QuartzWatermark", { Text = "Watermark", Default = true, Callback = function(value) Library:SetWatermark(value) end })
	display:AddDropdown("QuartzWatermarkParts", {
		Text = "Options", Values = { "Title", "Fps", "Ping" }, Default = { "Title", "Fps", "Ping" }, Multi = true,
		Callback = function(value) hud.parts = value end,
	})
	display:AddSlider("QuartzWatermarkRate", {
		Text = "Refresh Rate", Min = 0.1, Max = 5, Increment = 0.1, Default = hud.rate, Suffix = "s",
		Callback = function(value) hud.rate = value end,
	})
	display:AddToggle("QuartzKeybindList", { Text = "Keybind List", Default = true, Callback = function(value) Library:SetKeybindList(value) end })
	display:AddToggle("QuartzSpectatorList", { Text = "Spectator List", Default = true, Callback = function(value) Library:SetSpectatorList(value) end })

	local theming = tab:AddRightGroupbox("Theming")
	for _, entry in THEME_LABELS do
		theming:AddColorPicker("QuartzTheme" .. entry[1], {
			Text = entry[2], Default = theme[entry[1]],
			Callback = function(color) Library:SetColor(entry[1], color) end,
		})
	end
	return tab
end

----------------------------------------------------------------------
-- Main window
----------------------------------------------------------------------

-- options: Title, Size (Vector2), ToggleKey, ConfigFolder, Accent
function Library:CreateWindow(options)
	assert(not main, "Quartz: one window per loaded library")
	local title = options.Title or "Quartz"
	if options.ToggleKey then
		self.ToggleKey = options.ToggleKey
	end
	if options.Accent then
		theme.Accent = options.Accent
	end
	ensureGui(title)
	hud.watermarkTitle.Text = title

	local screen = screenSize()
	local size = options.Size or Vector2.new(601, 802)
	size = Vector2.new(math.min(size.X, screen.X - 24), math.min(size.Y, screen.Y - 90))

	-- The dock shows one button per window.
	local dockFrame, dockBody = hudBox(overlay, UDim2.new(0.5, 0, 0, 28), pad(7, 7, 7, 7))
	dockFrame.AnchorPoint = Vector2.new(0.5, 0)
	dockFrame.Visible = false
	new("UIListLayout", { FillDirection = HORIZONTAL, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1), Parent = dockBody })
	dock = { frame = dockFrame, cells = dockBody }

	local frame, holder = makeWindow(title, size)
	local window = setmetatable({ _set = makeTabSet(holder), _folder = "Quartz/" .. string.gsub(options.ConfigFolder or title, "[^%w%-_ ]", "") }, Window)
	-- Preview, main window, then player list with the grid under it, when there is room for all of them.
	local total = 332 + 10 + size.X + 10 + 584
	window._wide = screen.X >= total + 20 and screen.Y >= 1010
	local left, top = (screen.X - total) // 2, math.max(48, (screen.Y - 991) // 2)
	local x = window._wide and left + 342 or (screen.X - size.X) // 2
	window._slots = {
		preview = Vector2.new(left, top), players = Vector2.new(x + size.X + 10, top), grid = Vector2.new(x + size.X + 10, top + 541),
	}
	main = frame
	window.Window = addWindow(frame, Vector2.new(x, window._wide and top or math.max(80, (screen.Y - size.Y) // 2)), "home")
	fade(dockFrame, true)
	hud.modal.Visible = true

	local grip = new("TextButton", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(14, 14), ZIndex = 5, Parent = main })
	local startSize, startAt
	onDrag(grip, function(position)
		local width = math.max(320, startSize.X + position.X - startAt.X)
		local height = math.max(240, startSize.Y + position.Y - startAt.Y)
		main.Size = UDim2.fromOffset(math.round(width), math.round(height))
	end, function(position)
		closePopups()
		startAt, startSize = position, main.AbsoluteSize
	end)

	openButton = box({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(44, 44), Visible = false, Parent = overlay }, {
		new("TextLabel", { Text = string.upper(string.sub(title, 1, 1)), FontFace = BOLD, TextSize = 23, TextColor3 = "Accent", TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) }),
	})
	new("TextButton", { Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = openButton }).MouseButton1Click:Connect(function()
		self:Toggle(true)
	end)

	-- Watermark
	hud.parts, hud.rate = { Title = true, Fps = true, Ping = true }, 0.5
	local frames, since = 0, os.clock()
	bind(RunService.Heartbeat, function()
		frames += 1
		local elapsed = os.clock() - since
		if elapsed < hud.rate then
			return
		end
		local parts = {}
		if hud.parts.Fps then
			table.insert(parts, math.round(frames / elapsed) .. " fps")
		end
		if hud.parts.Ping then
			table.insert(parts, math.round(Players.LocalPlayer:GetNetworkPing() * 2000) .. " ping")
		end
		hud.watermarkTitle.Visible = hud.parts.Title == true
		hud.watermarkText.Text = (hud.parts.Title and #parts > 0 and " - " or "") .. table.concat(parts, " - ")
		frames, since = 0, os.clock()
	end)
	hud.watermark.Visible = true
	hud.keybinds.Visible = true
	hud.spectators.Visible = true
	refreshKeybindList()
	return window
end

return Library
