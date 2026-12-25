-- bitchbot key UI: a reduced fork of the supplied bitchbot.lua library.
-- Original Drawing renderer, CoolBox, Button, TextBox and window construction retained.
-- Source: https://github.com/muzscripter/ui-librarys/blob/main/bitchbot.lua
-- Original source SHA256: 83ed5ae63d293d8c0db36ab79d96535f37a145ed17ffffd3e3927b4b7761f247
-- No Arqel dependency. Gameplay, networking tweaks, hooks and configuration menus removed.
local Bbot = {
    Appearance = { Title = "bitchbot", LogoURL = "https://bitchbot.cc/assets/bbot-logo.png" },
    Links = { Discord = "https://discord.gg/bbot", GetKey = "https://jnkie.com/get-key/bitchbot" },
}

function Bbot:LaunchJunkie(config)
    config = config or {}
    local env = getgenv()
    env.UI_CLOSED = false
    if type(env.SCRIPT_KEY) == "string" and env.SCRIPT_KEY:match("%S") then return true end
    assert(not env.BBOT_KEY_UI_ACTIVE, "A bitchbot key window is already open.")
    assert(type(Drawing) == "table" and type(Drawing.new) == "function", "bitchbot requires Drawing API support.")
    local Players = game:GetService("Players")
    local Input = game:GetService("UserInputService")
    local RunService = game:GetService("RunService")
    local player = assert(Players.LocalPlayer, "A client player is required.")
    local camera = assert(workspace.CurrentCamera, "A camera is required.")
    local viewport = camera.ViewportSize
    local menu = { w = math.min(500, viewport.X - 24), h = 390,
        postable = {}, clrs = { norm = {}, dark = {} } }
    menu.x = math.floor((viewport.X - menu.w) / 2)
    menu.y = math.max(0, math.floor((viewport.Y - menu.h) / 2))
    local allrender, connections, gui = {}, {}, nil
    local RGB = Color3.fromRGB
    local Draw = {}
    local done, selectedKey, busy, linkBusy = false, nil, false, false
    local sdk, cachedLink, cachedAt
    local keyInput, keyDrawing, statusDrawing
    local buttons = {}
    local function connect(signal, callback)
        connections[#connections + 1] = signal:Connect(callback)
    end
    local function cleanup()
        for _, connection in ipairs(connections) do pcall(function() connection:Disconnect() end) end
        if gui then pcall(function() gui:Destroy() end) end
        local removed = {}
        for _, list in ipairs(allrender) do
            for _, drawing in pairs(list) do
                if not removed[drawing] then
                    removed[drawing] = true
                    pcall(function() drawing:Remove() end)
                end
            end
        end
        env.BBOT_KEY_UI_ACTIVE = nil
    end

local Lerp = function(delta, from, to)
	if (delta > 1) then
		return to
	end
	if (delta < 0) then
		return from
	end
	return from + (to - from) * delta
end

local ColorRange = function(value, ranges)
	if value <= ranges[1].start then
		return ranges[1].color
	end
	if value >= ranges[#ranges].start then
		return ranges[#ranges].color
	end

	local selected = #ranges
	for i = 1, #ranges - 1 do
		if value < ranges[i + 1].start then
			selected = i
			break
		end
	end
	local minColor = ranges[selected]
	local maxColor = ranges[selected + 1]
	local lerpValue = (value - minColor.start) / (maxColor.start - minColor.start)
	return Color3.new(
		Lerp(lerpValue, minColor.color.r, maxColor.color.r),
		Lerp(lerpValue, minColor.color.g, maxColor.color.g),
		Lerp(lerpValue, minColor.color.b, maxColor.color.b)
	)
end


-- Retained original library methods (minor portability/cleanup edits).
	function Draw:OutlinedRect(visible, pos_x, pos_y, width, height, clr, tablename)
		local temptable = Drawing.new("Square")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Filled = false
		temptable.Thickness = 1
		temptable.Transparency = clr[4] / 255
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:FilledRect(visible, pos_x, pos_y, width, height, clr, tablename)
		local temptable = Drawing.new("Square")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Filled = true
		temptable.Thickness = 1
		temptable.Transparency = clr[4] / 255
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:Image(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		local temptable = Drawing.new("Image")
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = Vector2.new(width, height)
		temptable.Transparency = transparency
		temptable.Data = imagedata
		table.insert(tablename, temptable)
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
	end

	function Draw:OutlinedText(text, font, visible, pos_x, pos_y, size, centered, clr, clr2, tablename)
		local temptable = Drawing.new("Text")
		temptable.Text = text
		temptable.Visible = visible
		temptable.Position = Vector2.new(pos_x, pos_y)
		temptable.Size = size
		temptable.Center = centered
		temptable.Color = RGB(clr[1], clr[2], clr[3])
		temptable.Transparency = clr[4] / 255
		temptable.Outline = true
		temptable.OutlineColor = RGB(clr2[1], clr2[2], clr2[3])
		temptable.Font = font
		if not table.find(allrender, tablename) then
			table.insert(allrender, tablename)
		end
		if tablename then
			table.insert(tablename, temptable)
		end
		return temptable
	end

	function Draw:MenuOutlinedRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:OutlinedRect(visible, pos_x + menu.x, pos_y + menu.y, width, height, clr, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

	end

	function Draw:MenuFilledRect(visible, pos_x, pos_y, width, height, clr, tablename)
		Draw:FilledRect(visible, pos_x + menu.x, pos_y + menu.y, width, height, clr, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

	end

	function Draw:MenuImage(visible, imagedata, pos_x, pos_y, width, height, transparency, tablename)
		Draw:Image(visible, imagedata, pos_x + menu.x, pos_y + menu.y, width, height, transparency, tablename)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })

	end

	function Draw:MenuBigText(text, visible, centered, pos_x, pos_y, tablename)
		local text = Draw:OutlinedText(
			text,
			2,
			visible,
			pos_x + menu.x,
			pos_y + menu.y,
			13,
			centered,
			{ 255, 255, 255, 255 },
			{ 0, 0, 0 },
			tablename
		)
		table.insert(menu.postable, { tablename[#tablename], pos_x, pos_y })


		return text
	end

	function Draw:CoolBox(name, x, y, width, height, tab)
		Draw:MenuOutlinedRect(true, x, y, width, height, { 0, 0, 0, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, width - 2, height - 2, { 20, 20, 20, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 2, y + 2, width - 3, 1, { 127, 72, 163, 255 }, tab)
		table.insert(menu.clrs.norm, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 3, width - 3, 1, { 87, 32, 123, 255 }, tab)
		table.insert(menu.clrs.dark, tab[#tab])
		Draw:MenuOutlinedRect(true, x + 2, y + 4, width - 3, 1, { 20, 20, 20, 255 }, tab)

		for i = 0, 7 do
			Draw:MenuFilledRect(true, x + 2, y + 5 + (i * 2), width - 4, 2, { 45, 45, 45, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = RGB(45, 45, 45) }, [2] = { start = 7, color = RGB(35, 35, 35) } }
			)
		end

		Draw:MenuBigText(name, true, false, x + 6, y + 5, tab)
	end

	function Draw:Button(name, x, y, length, tab)
		local temptable = {}

		for i = 0, 8 do
			Draw:MenuFilledRect(true, x + 2, y + 2 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = RGB(50, 50, 50) }, [2] = { start = 8, color = RGB(35, 35, 35) } }
			)
			table.insert(temptable, tab[#tab])
		end

		Draw:MenuOutlinedRect(true, x, y, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, length - 2, 20, { 0, 0, 0, 255 }, tab)
		temptable.text = Draw:MenuBigText(name, true, true, x + math.floor(length * 0.5), y + 4, tab)

		return temptable
	end

	function Draw:TextBox(name, text, x, y, length, tab)
		for i = 0, 8 do
			Draw:MenuFilledRect(true, x + 2, y + 2 + (i * 2), length - 4, 2, { 0, 0, 0, 255 }, tab)
			tab[#tab].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = RGB(50, 50, 50) }, [2] = { start = 8, color = RGB(35, 35, 35) } }
			)
		end

		Draw:MenuOutlinedRect(true, x, y, length, 22, { 30, 30, 30, 255 }, tab)
		Draw:MenuOutlinedRect(true, x + 1, y + 1, length - 2, 20, { 0, 0, 0, 255 }, tab)
		Draw:MenuBigText(text, true, false, x + 6, y + 4, tab)

		return tab[#tab]
	end

    local ok, failure = pcall(function()
    env.BBOT_KEY_UI_ACTIVE = true
	local bbmenu = {}
	do
		Draw:MenuOutlinedRect(true, 0, 0, menu.w, menu.h, { 0, 0, 0, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 1, 1, menu.w - 2, menu.h - 2, { 20, 20, 20, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 2, 2, menu.w - 3, 1, { 127, 72, 163, 255 }, bbmenu)
		table.insert(menu.clrs.norm, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 2, 3, menu.w - 3, 1, { 87, 32, 123, 255 }, bbmenu)
		table.insert(menu.clrs.dark, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 2, 4, menu.w - 3, 1, { 20, 20, 20, 255 }, bbmenu)

		for i = 0, 19 do
			Draw:MenuFilledRect(true, 2, 5 + i, menu.w - 4, 1, { 20, 20, 20, 255 }, bbmenu)
			bbmenu[6 + i].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = RGB(50, 50, 50) }, [2] = { start = 20, color = RGB(35, 35, 35) } }
			)
		end
		Draw:MenuFilledRect(true, 2, 25, menu.w - 4, menu.h - 27, { 35, 35, 35, 255 }, bbmenu)

		Draw:MenuBigText(self.Appearance.Title, true, false, 6, 6, bbmenu)

		Draw:MenuOutlinedRect(true, 8, 22, menu.w - 16, menu.h - 30, { 0, 0, 0, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 9, 23, menu.w - 18, menu.h - 32, { 20, 20, 20, 255 }, bbmenu)
		Draw:MenuOutlinedRect(true, 10, 24, menu.w - 19, 1, { 127, 72, 163, 255 }, bbmenu)
		table.insert(menu.clrs.norm, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 10, 25, menu.w - 19, 1, { 87, 32, 123, 255 }, bbmenu)
		table.insert(menu.clrs.dark, bbmenu[#bbmenu])
		Draw:MenuOutlinedRect(true, 10, 26, menu.w - 19, 1, { 20, 20, 20, 255 }, bbmenu)

		for i = 0, 14 do
			Draw:MenuFilledRect(true, 10, 27 + (i * 2), menu.w - 20, 2, { 45, 45, 45, 255 }, bbmenu)
			bbmenu[#bbmenu].Color = ColorRange(
				i,
				{ [1] = { start = 0, color = RGB(50, 50, 50) }, [2] = { start = 15, color = RGB(35, 35, 35) } }
			)
		end
		Draw:MenuFilledRect(true, 10, 57, menu.w - 20, menu.h - 67, { 35, 35, 35, 255 }, bbmenu)
	end
    local ui = {}
    Draw:CoolBox("Key system", 16, 62, menu.w - 32, 310, ui)
    Draw:MenuBigText("Complete the checkpoint, then enter your key.", true, false, 26, 92, ui)
    Draw:MenuBigText("SCRIPT KEY", true, false, 26, 116, ui)
    keyDrawing = Draw:TextBox("Key", "Paste your key here", 26, 137, menu.w - 52, ui)
    Draw:MenuBigText("KEY PAGE", true, false, 26, 211, ui)
    local linkText = Draw:MenuBigText(self.Links.GetKey, true, false, 26, 233, ui)
    statusDrawing = Draw:MenuBigText("Waiting for a key.", true, false, 26, 320, ui)
    local statusSecond = Draw:MenuBigText("", true, false, 26, 338, ui)
    Draw:MenuBigText("JNKIE authentication", true, false, 26, 352, ui)
    Draw:MenuBigText("bitchbot / access", true, false, 48, 33, ui)

    local function setStatus(text, color)
        if done then return end
        local chars = math.max(20, math.floor((menu.w - 56) / 7))
        local first, rest = text, ""
        if #text > chars then
            local cut = chars
            while cut > 1 and text:sub(cut, cut) ~= " " do cut = cut - 1 end
            if cut <= 1 then cut = chars end
            first, rest = text:sub(1, cut), text:sub(cut + 1)
        end
        statusDrawing.Text, statusSecond.Text = first, rest:sub(1, chars)
        statusDrawing.Color, statusSecond.Color = color or RGB(190,190,190), color or RGB(190,190,190)
    end
    local function shortLink(link)
        local chars = math.max(20, math.floor((menu.w - 60) / 7))
        return #link > chars and link:sub(1, chars - 3) .. "..." or link
    end
    linkText.Text = shortLink(self.Links.GetKey)
    local function getSDK()
        if not sdk then
            local value = loadstring(game:HttpGet("https://jnkie.com/sdk/library.lua"))()
            assert(type(value) == "table", "JNKIE SDK unavailable")
            value.service = config.Service or 126593
            value.identifier = tostring(config.Identifier or "1149670")
            value.provider = config.Provider or "Script Key"
            sdk = value
        end
        return sdk
    end
    local function copy(text, message)
        if type(setclipboard) == "function" and pcall(setclipboard, text) then
            setStatus(message, RGB(150,215,165))
        else
            setStatus("Clipboard unavailable. Use the selectable link field.", RGB(235,170,120))
            if keyInput then keyInput:ReleaseFocus() end
            if gui then
                local fallback = gui:FindFirstChild("CopyLink")
                if fallback then fallback.Text = text; fallback.Visible = true; fallback:CaptureFocus() end
            end
        end
    end
    local function addButton(name, x, y, width, callback)
        local visuals = Draw:Button(name, x, y, width, ui)
        buttons[#buttons + 1] = { x=x, y=y, w=width, h=22, visuals=visuals, callback=callback }
        return visuals
    end
    local errors = {
        KEY_INVALID = "Invalid key. Check it or get a new key.",
        KEY_EXPIRED = "Your key expired. Get a new key.",
        HWID_MISMATCH = "Key bound to another device. Request an HWID reset.",
        HWID_BANNED = "This device is blocked. Contact the owner.",
        SERVICE_MISMATCH = "That key belongs to another service.",
        KEY_INVALIDATED = "This key is disabled or used. Contact the owner.",
        ALREADY_USED = "One-time key already checked. Contact the owner.",
        DISCORD_REDEEM_REQUIRED = "Redeem this key in Discord first.",
        ["http 429"] = "Too many requests. Wait before trying again.",
    }
    local verify
    local function submit()
        if done or busy or linkBusy then return end
        local candidate = keyInput.Text:match("^%s*(.-)%s*$")
        if candidate == "" then setStatus("Paste a key first.", RGB(240,130,140)); return end
        busy = true
        keyInput.TextEditable = false
        verify.text.Text = "Checking..."
        setStatus("Checking your key with JNKIE...")
        local success, result = pcall(function() return getSDK().check_key(candidate) end)
        busy = false
        if done then return end
        keyInput.TextEditable = true
        verify.text.Text = "Verify key"
        if not success or type(result) ~= "table" then
            setStatus("Could not reach JNKIE. Try again.", RGB(240,130,140))
        elseif result.valid ~= true then
            setStatus(errors[result.error] or "Key rejected. Check it or contact the owner.", RGB(240,130,140))
        else
            selectedKey = result.is_keyless and "KEYLESS" or candidate
            done = true
        end
    end
    local half = math.floor((menu.w - 64) / 2)
    local getButton
    getButton = addButton("Get key", 26, 176, half, function()
        if done or busy or linkBusy then return end
        if cachedLink and os.clock() - cachedAt < 300 then
            copy(cachedLink, "Key link copied. Open it in your browser.")
            return
        end
        linkBusy = true
        getButton.text.Text = "Getting link..."
        setStatus("Requesting a key link...")
        local success, link = pcall(function() return getSDK().get_key_link() end)
        linkBusy = false
        if done then return end
        getButton.text.Text = "Get key"
        if success and type(link) == "string" and link:match("^https://%S+$") then
            cachedLink, cachedAt = link, os.clock()
            linkText.Text = shortLink(link)
            copy(link, "Key link copied. Open it in your browser.")
        else
            copy(self.Links.GetKey, "Key page copied. Link generation unavailable.")
        end
    end)
    verify = addButton("Verify key", 38 + half, 176, half, submit)
    addButton("Copy link", 26, 272, half, function()
        copy(cachedLink or self.Links.GetKey, "Key link copied.")
    end)
    addButton("Discord", 38 + half, 272, half, function()
        copy(self.Links.Discord, "Discord invite copied: discord.gg/bbot")
    end)
    addButton("X", menu.w - 27, 5, 20, function() done = true end)

    -- Native input is only an invisible keyboard/paste bridge. All key-window
    -- visuals above are rendered by the retained bitchbot Drawing methods.
    gui = Instance.new("ScreenGui")
    gui.Name = "BbotKeyInputBridge"
    gui.IgnoreGuiInset = true
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 1000
    gui.Parent = player:WaitForChild("PlayerGui")
    keyInput = Instance.new("TextBox")
    keyInput.Name = "KeyInput"
    keyInput.BackgroundTransparency = 1
    keyInput.TextTransparency = 1
    keyInput.TextStrokeTransparency = 1
    keyInput.ClearTextOnFocus = false
    keyInput.MultiLine = false
    keyInput.Text = ""
    keyInput.Size = UDim2.fromOffset(menu.w - 52, 22)
    keyInput.Position = UDim2.fromOffset(menu.x + 26, menu.y + 137)
    keyInput.Parent = gui
    local copyField = Instance.new("TextBox")
    copyField.Name = "CopyLink"
    copyField.Visible = false
    copyField.ClearTextOnFocus = false
    copyField.MultiLine = false
    copyField.TextSize = 13
    copyField.Size = UDim2.fromOffset(menu.w - 52, 22)
    -- Place below the Drawing window so it cannot be obscured by Drawing.
    copyField.Position = UDim2.fromOffset(menu.x + 26, menu.y + menu.h + 4)
    copyField.Parent = gui
    connect(keyInput:GetPropertyChangedSignal("Text"), function()
        local text = keyInput.Text:gsub("[%c]", "")
        local chars = math.max(10, math.floor((menu.w - 68) / 7))
        keyDrawing.Text = text == "" and "Paste your key here" or text:sub(-chars)
    end)
    connect(keyInput.FocusLost, function(enterPressed) if enterPressed then submit() end end)
    connect(gui.Destroying, function() done = true end)

    local dragStart, dragOrigin, dragTouch
    local function move(x, y)
        menu.x = math.floor(x)
        menu.y = math.floor(y)
        for _, item in ipairs(menu.postable) do item[1].Position = Vector2.new(menu.x + item[2], menu.y + item[3]) end
        keyInput.Position = UDim2.fromOffset(menu.x + 26, menu.y + 137)
        copyField.Position = UDim2.fromOffset(menu.x + 26, menu.y + menu.h + 4)
    end
    local function pointer(input)
        if input.UserInputType == Enum.UserInputType.Touch then return Vector2.new(input.Position.X, input.Position.Y) end
        return Input:GetMouseLocation()
    end
    local function inside(px, py, x, y, w, h)
        return px >= x and px <= x+w and py >= y and py <= y+h
    end
    connect(Input.InputBegan, function(input)
        if done then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local p = pointer(input)
        local x, y = p.X - menu.x, p.Y - menu.y
        for _, b in ipairs(buttons) do
            if inside(x,y,b.x,b.y,b.w,b.h) then b.callback(); return end
        end
        if inside(x,y,26,137,menu.w-52,22) then keyInput:CaptureFocus(); return end
        if inside(x,y,0,0,menu.w,24) then
            dragStart, dragOrigin = p, Vector2.new(menu.x,menu.y)
            dragTouch = input.UserInputType == Enum.UserInputType.Touch and input or nil
        end
    end)
    connect(Input.InputChanged, function(input)
        if done or not dragStart then return end
        if dragTouch and input ~= dragTouch then return end
        if not dragTouch and input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local p = pointer(input)
        local view = camera.ViewportSize
        move(math.max(0,math.min(view.X-menu.w,dragOrigin.X+p.X-dragStart.X)),
            math.max(0,math.min(math.max(0,view.Y-menu.h),dragOrigin.Y+p.Y-dragStart.Y)))
    end)
    connect(Input.InputEnded, function(input)
        if input == dragTouch or input.UserInputType == Enum.UserInputType.MouseButton1 then dragStart=nil; dragTouch=nil end
    end)
    connect(RunService.RenderStepped, function()
        if done then return end
        local p = Input:GetMouseLocation()
        for _, b in ipairs(buttons) do
            local hover = inside(p.X-menu.x,p.Y-menu.y,b.x,b.y,b.w,b.h)
            b.visuals.text.Color = hover and RGB(175,125,210) or RGB(255,255,255)
        end
    end)
    connect(camera:GetPropertyChangedSignal("ViewportSize"), function()
        local view = camera.ViewportSize
        move(math.max(0,math.min(menu.x,view.X-menu.w)),math.max(0,math.min(menu.y,math.max(0,view.Y-menu.h))))
    end)

    -- Drawing.Image accepts PNG bytes directly, so no asset ID or disk file is needed.
    task.spawn(function()
        local success, bytes = pcall(function() return game:HttpGet(self.Appearance.LogoURL) end)
        if not done and success and type(bytes)=="string" and bytes:sub(1,8)=="\137PNG\r\n\26\n" then
            pcall(function() Draw:MenuImage(true,bytes,18,29,24,24,1,ui) end)
        end
    end)
    repeat task.wait() until done
    end)
    done = true
    cleanup()
    if not ok then error("bitchbot key UI failed: " .. tostring(failure), 0) end
    if not selectedKey then env.UI_CLOSED = true; return false end
    env.SCRIPT_KEY = selectedKey
    return true
end

return Bbot
