-- Local weapon skins for your own knife and gun, adapted from the supplied skin-changer source.
-- Kept: the eight built-in custom skins (loaded from their Roblox assets), the belt/hip display, the held tool, thrown knives, and the
-- inventory guards that keep the made-up items out of the real inventory and trade lists.
-- Left out: the skin database (the source loads it from __skinData, which was not supplied, so only the custom skins exist), the in-game
-- "Changer" inventory page, and sending your skin to other players.
-- Nothing here is checked against the live game beyond what the notes in docs/STATUS.md list.
local SkinChanger={}

local SKIN_EFFECT_CLASSES={'ParticleEmitter','Fire','Smoke','Sparkles','Light','Beam','Trail','Highlight'}
local SKIN_EFFECT_NAMES={ParticleEmitter=true,Fire=true,Smoke=true,Sparkles=true,PointLight=true,SpotLight=true,SurfaceLight=true}
local SKIN_REMOVED={'LuaSourceContainer','Sound','LayerCollector','Camera','Animation','RemoteEvent','RemoteFunction','BindableEvent','ValueBase','ClickDetector','ProximityPrompt','TouchTransmitter','Humanoid','SoundEffect','Configuration'}

local CUSTOM_SKINS={
	{key='Skin_Oni',nm='Oni Katana',t='Knife',asset=102752176236150,draw='iai',X={0,3.8633,0,0,0.9934,0.1145,0,-0.1145,0.9934,1,0,0},k=0.671,g={0.0034,-1.678,-0.15},trail={{0,-1.05,0},{0,2.15,0.3}},col={255,140,215},col2={255,255,255},glowOnly=true},
	{key='Skin_Enma',nm='Enma',t='Knife',asset=132111895049988,draw='twirl',X={86.827,15.1673,91.0098,1,0,0,0,0,1,0,-1,0},k=0.929,g={0,-1.542,0},trail={{0,-1,0},{0,2.1,0}},col={160,95,255},col2={60,20,140}},
	{key='Skin_PinkRoyale',nm='Pink Royale',t='Gun',asset=18930306534,draw='toss',X={-46.4803,1.0154,-6.947,0,0,1,0,1,0,-1,0,0},k=0.809,g={0,-0.186,0.68},a1={0,-0.526,0.25,1,0,0,0,0.6428,0.766,0,-0.766,0.6428},muzzle={0,0.3,-1.25},col={255,130,220},col2={255,235,250}},
	{key='Skin_KawaiiPop',nm='Kawaii Pop',t='Gun',asset=17241926751,draw='spin',X={81.924,5.4999,-7.502,-0.6225,0.756,-0.2027,0,0.259,0.966,0.7826,0.6013,-0.1612},k=1.45,g={0,-0.2,0.37},a1={0,-0.3,0.1,1,0,0,0,0.6428,0.766,0,-0.766,0.6428},muzzle={0,0.3,-0.75},col={150,215,255},col2={255,255,255}},
	{key='Skin_DragonLore',nm='Dragon Lore',t='Gun',asset=127059994564492,draw='raise',rig='sniper',X={-6.607,0.8748,6.5123,0,0,-1,0,1,0,1,0,0},k=0.39,g={0,-0.137,0.702},fore={0,-0.09,-0.02},muzzle={0,0.015,-1.66},col={255,190,80},col2={255,90,30},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_HydraKRNL',nm='Hydra KRNL',t='Gun',asset=13997931944,draw='sideroll',rig='rifle',X={204.1703,0.7481,-229.0393,1,0,0,0,1,0,0,0,1},k=0.57,g={0,-0.108,0.638},fore={0,-0.04,-0.06},muzzle={0,0.182,-1.454},col={110,255,120},col2={150,80,255},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_EjderVandal',nm='Ejder Vandal',t='Gun',asset=13889045485,draw='aktilt',rig='rifle',X={-345.7522,0.5501,-223.0126,0,0,-1,0,1,0,1,0,0},k=0.77,g={0,-0.131,0.308},fore={0,-0.06,-0.4},muzzle={0,0.208,-1.401},col={255,80,40},col2={255,210,60},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
	{key='Skin_BoneReaper',nm='Bone Reaper',t='Gun',asset=127237945887338,draw='heavy',rig='sniper',X={162.8976,5.0179,-2.2168,-0.5948,0,-0.8039,0,1,0,0.8039,0,-0.5948},k=0.37,g={0,-0.148,0.592},fore={0,-0.08,-0.12},muzzle={0,0.037,-1.665},col={235,225,175},col2={200,30,45},a1={0.13,0,0.08,1,0,0,0,0.7071,0.7071,0,-0.7071,0.7071}},
}
SkinChanger.SKINS=CUSTOM_SKINS

local SkinModel = {}

function SkinModel.decode(environment, value)
	if type(value) ~= "table" then return value end
	local kind = value[1]
	if kind == "V" then return environment.Vector3.new(value[2], value[3], value[4]) end
	if kind == "C" then return environment.Color3.new(value[2], value[3], value[4]) end
	if kind == "F" then return environment.CFrame.new(table.unpack(value, 2, 13)) end
	if kind == "NR" then return environment.NumberRange.new(value[2], value[3]) end
	if kind == "E" then
		local ok, item = pcall(function() return environment.Enum[value[2]][value[3]] end)
		return ok and item or nil
	end
	if kind == "CS" then
		local points = {}
		for index = 2, #value do
			local point = value[index]
			table.insert(points, environment.ColorSequenceKeypoint.new(point[1], environment.Color3.new(point[2], point[3], point[4])))
		end
		local ok, sequence = pcall(environment.ColorSequence.new, points)
		return ok and sequence or nil
	end
	if kind == "NS" then
		local points = {}
		for index = 2, #value do
			local point = value[index]
			table.insert(points, environment.NumberSequenceKeypoint.new(point[1], point[2], point[3] or 0))
		end
		local ok, sequence = pcall(environment.NumberSequence.new, points)
		return ok and sequence or nil
	end
	return nil
end

function SkinModel.frame(environment, values)
	return environment.CFrame.new(table.unpack(values, 1, 12))
end

function SkinModel.mesh(state, meshId)
	if state.meshes[meshId] then return state.meshes[meshId]:Clone() end
	while state.loading[meshId] do state.context.environment.task.wait() end
	if state.meshes[meshId] then return state.meshes[meshId]:Clone() end

	state.loading[meshId] = true
	local environment = state.context.environment
	local ok, result = pcall(function()
		return state.context.insertService:CreateMeshPartAsync(meshId, environment.Enum.CollisionFidelity.Box, environment.Enum.RenderFidelity.Automatic)
	end)
	state.loading[meshId] = nil
	if not ok or not result then return nil end
	state.meshes[meshId] = result
	return result:Clone()
end

function SkinModel.node(state, data, root, references, unresolved, options)
	if options and options.skip and options.skip(data) then return nil end
	local context, environment = state.context, state.context.environment
	local object
	if data.c == "MeshPart" then
		object = SkinModel.mesh(state, data.p.MeshId or "")
		if not object then object = environment.Instance.new("Part"); object.Transparency = 1 end
	end
	if not object then
		local ok, created = pcall(environment.Instance.new, data.c)
		if not ok or not created then return nil end
		object = created
	end
	object.Name = data.n
	for property, value in data.p or {} do
		if property == "MeshId" and data.c == "MeshPart" then continue end
		if type(value) == "table" and value[1] == "R" then
			table.insert(unresolved, {object, property, value[2]})
			continue
		end
		local decoded = SkinModel.decode(environment, value)
		if decoded ~= nil then pcall(function() object[property] = decoded end) end
	end
	if data.i then references[data.i] = object end
	if object:IsA("BasePart") then
		object.Anchored, object.CanCollide, object.CanQuery, object.CanTouch, object.Massless = false, false, false, false, true
		pcall(function() object.AudioCanCollide = false end)
		if root and data.r then
			local weld = environment.Instance.new("Weld")
			weld.Name, weld.Part0, weld.Part1, weld.C0, weld.Parent = "PW", root, object, SkinModel.frame(environment, data.r), object
		end
	end
	for key, value in data.a or {} do pcall(object.SetAttribute, object, key, SkinModel.decode(environment, value)) end
	for _, tag in data.t or {} do pcall(context.collection.AddTag, context.collection, object, tag) end
	local parentRoot = root or object
	for _, child in data.k or {} do
		local built = SkinModel.node(state, child, parentRoot, references, unresolved, options)
		if built then built.Parent = object end
	end
	return object
end

function SkinModel.build(state, data, options)
	local references, unresolved = {}, {}
	local root = SkinModel.node(state, data, nil, references, unresolved, options)
	if not root then return nil end
	for _, reference in unresolved do
		local target = references[reference[3]]
		if target then pcall(function() reference[1][reference[2]] = target end) end
	end
	return root
end

function SkinModel.hasChroma(data)
	for _, tag in data.t or {} do
		if tag == "ChromaPart" or tag == "ChromaDecal" or tag == "ChromaFire" then return true end
	end
	for _, child in data.k or {} do if SkinModel.hasChroma(child) then return true end end
	return false
end

function SkinModel.applyChroma(state, skin, model)
	if not skin.ch or SkinModel.hasChroma(skin.d) then return end
	for _, object in model:GetDescendants() do
		if object:IsA("Decal") and object.Name:lower():find("chroma") then pcall(state.context.collection.AddTag, state.context.collection, object, "ChromaDecal") end
		if object:IsA("Fire") then pcall(state.context.collection.AddTag, state.context.collection, object, "ChromaFire") end
	end
end

local CustomSkin={}

function CustomSkin.isAny(object,classes)
	for _,class in classes do if object:IsA(class) then return true end end
	return false
end

-- Puts the skins into the game's weapon table so the equip code treats them as real items. Returns the keys added, to take them out again.
function CustomSkin.register(state,database,sync)
	local environment=state.context.environment
	local byKey,items,added={}, {},{}
	for _,original in CUSTOM_SKINS do
		local spec=table.clone(original)
		spec.img="rbxthumb://type=Asset&w=150&h=150&id="..spec.asset
		byKey[spec.key]=spec
		table.insert(items,spec)
		local grip={table.unpack(spec.g)}
		for _,value in {1,0,0,0,1,0,0,0,1} do table.insert(grip,value) end
		database[spec.key]={t=spec.t,r="Custom",nm=spec.nm,img=spec.img,src="skin",d={c="Folder",n="SkinCX",p={},k={}},g=grip,a1=spec.a1,hold=spec.hold,cx=spec}
		if sync.Weapons[spec.key]==nil then
			sync.Weapons[spec.key]={ItemName=spec.nm,ItemType=spec.t,Rarity="Custom",Image=spec.img,Year=2026,ItemID=spec.asset,IsCustom=true}
			table.insert(added,spec.key)
		end
	end
	if type(sync.Rarities)=="table" and not sync.Rarities.Custom then sync.Rarities.Custom={Name="Custom",Hex="#2ef2ff",Sort=60,Color={r=46,g=242,b=255}} end
	if type(sync.Rarity)=="table" and not sync.Rarity.Custom then sync.Rarity.Custom=environment.Color3.fromRGB(46,242,255) end
	state.skin={context=state.context,templates={},loading={},failedAt={},owner=state,ITEMS=items,byKey=byKey}
	return added
end

function CustomSkin.template(state,asset)
	local environment=state.context.environment
	-- A failed load is remembered for 30 seconds only, so a transient failure heals itself and a missing asset is not retried every frame.
	if state.templates[asset] then return state.templates[asset] end
	if state.failedAt[asset] and environment.os.clock()-state.failedAt[asset]<30 then return nil end
	while state.loading[asset] do environment.task.wait() end
	if state.templates[asset] then return state.templates[asset] end
	state.loading[asset]=true
	local result
	local ok,objects=pcall(function() return environment.game:GetObjects("rbxassetid://"..asset) end)
	if ok and type(objects)=="table" and #objects>0 then
		result=environment.Instance.new("Folder")
		for _,root in objects do
			for _,object in root:GetDescendants() do
				if object:IsA("LuaSourceContainer") then pcall(function() object.Disabled=true end) end
			end
			for _,object in root:GetDescendants() do
				if CustomSkin.isAny(object,SKIN_REMOVED) then pcall(function() object:Destroy() end) end
			end
			if root:IsA("LuaSourceContainer") then root:Destroy() else root.Parent=result end
		end
	end
	state.loading[asset]=nil
	if result then state.templates[asset]=result; state.failedAt[asset]=nil
	else
		state.failedAt[asset]=environment.os.clock()
		if state.owner.onMissing then pcall(state.owner.onMissing,asset) end
	end
	return result
end

function CustomSkin.scaleSequence(environment,sequence,scale)
	local points={}
	for _,point in sequence.Keypoints do table.insert(points,environment.NumberSequenceKeypoint.new(point.Time,point.Value*scale,point.Envelope*scale)) end
	return environment.NumberSequence.new(points)
end

function CustomSkin.scaleEffect(environment,object,scale)
	pcall(function()
		if object:IsA("ParticleEmitter") then
			object.Size=CustomSkin.scaleSequence(environment,object.Size,scale)
			object.Speed=environment.NumberRange.new(object.Speed.Min*scale,object.Speed.Max*scale)
			object.Acceleration*=scale
			return
		end
		if object:IsA("Beam") then
			object.Width0,object.Width1=object.Width0*scale,object.Width1*scale
			object.CurveSize0,object.CurveSize1=object.CurveSize0*scale,object.CurveSize1*scale
			return
		end
		if object:IsA("Trail") then object.WidthScale=CustomSkin.scaleSequence(environment,object.WidthScale,1); return end
		if object:IsA("Light") then object.Range*=math.max(scale,0.5); return end
		if object:IsA("Fire") then object.Size*=scale end
	end)
end

function CustomSkin.build(state,skin)
	local spec=skin.cx
	local template=spec and CustomSkin.template(state,spec.asset)
	if not template then return nil end
	local environment,scale=state.context.environment,spec.k
	local origin=SkinModel.frame(environment,spec.X)
	local root=environment.Instance.new("Part")
	root.Name,root.Size,root.Transparency="SkinCX",environment.Vector3.new(0.2,0.2,0.2),1
	root.CanCollide,root.CanQuery,root.CanTouch,root.Massless,root.CastShadow=false,false,false,true,false
	local mesh=environment.Instance.new("BlockMesh")
	mesh.Scale,mesh.Parent=environment.Vector3.zero,root
	local copy=template:Clone()
	local parts={}
	for _,object in copy:GetDescendants() do if object:IsA("BasePart") then table.insert(parts,object) end end
	for _,part in parts do
		local visible=part.Transparency<0.999 and math.max(part.Size.X,part.Size.Y,part.Size.Z)<=30
		for _,child in part:GetChildren() do
			if child:IsA("DataModelMesh") and not (child:IsA("SpecialMesh") and child.MeshType==environment.Enum.MeshType.FileMesh) then
				local size=child.Scale
				if math.max(size.X,size.Y,size.Z)>20 then visible=false end
			end
		end
		if not visible then
			for _,object in part:GetDescendants() do if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then visible=true; break end end
		end
		if not visible then continue end
		local relative=origin:ToObjectSpace(part.CFrame)
		for _,child in part:GetChildren() do
			if CustomSkin.isAny(child,{"JointInstance","WeldConstraint","NoCollisionConstraint","RigidConstraint"}) then child:Destroy(); continue end
			if child:IsA("SpecialMesh") then
				if child.MeshType==environment.Enum.MeshType.FileMesh then child.Scale*=scale end
				child.Offset*=scale
				continue
			end
			if child:IsA("BlockMesh") or child:IsA("CylinderMesh") then child.Offset*=scale; continue end
			if child:IsA("Attachment") then child.Position*=scale end
		end
		part.Anchored,part.CanCollide,part.CanQuery,part.CanTouch,part.Massless,part.CastShadow=false,false,false,false,true,false
		pcall(function() part.AudioCanCollide=false end)
		part.Size*=scale
		local weld=environment.Instance.new("Weld")
		weld.Name,weld.Part0,weld.Part1,weld.C0,weld.Parent="PW",root,part,environment.CFrame.new(relative.Position*scale)*relative.Rotation,part
		part.Parent=root
	end
	copy:Destroy()
	for _,object in root:GetDescendants() do
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then CustomSkin.scaleEffect(environment,object,scale) end
		if spec.glowOnly and CustomSkin.isAny(object,{"ParticleEmitter","Fire","Smoke","Sparkles"}) then object:Destroy(); continue end
	end
	root:SetAttribute("SkinCX",true)
	return root
end

local SKIN_RIGS={
	sniper={grip={0.4,0.3,-1.05},pitch=0,left={0.45,-0.05,-0.55},right={-0.05,0,-0.12}},
	rifle={grip={0.4,-0.02,-0.92},pitch=-7,left={0.45,-0.1,-0.5},right={-0.05,-0.05,-0.1}},
}

function CustomSkin.vector(environment,values)
	return environment.Vector3.new(values[1],values[2],values[3])
end

function CustomSkin.joint(character,name)
	local motor
	for _,object in character:GetDescendants() do
		if object.Name~=name then continue end
		if object:IsA("AnimationConstraint") and object.Enabled and object.Attachment0 and object.Attachment1 then
			return {joint=object,c0=object.Attachment0.CFrame,c1=object.Attachment1.CFrame}
		end
		if object:IsA("Motor6D") and object.Enabled and object.Part0 and object.Part1 then
			motor={joint=object,c0=object.C0,c1=object.C1}
		end
	end
	return motor
end

function CustomSkin.rotationBetween(environment,from,to)
	local dot=math.clamp(from:Dot(to),-1,1)
	local axis=from:Cross(to)
	if axis.Magnitude>=1e-6 then return environment.CFrame.fromAxisAngle(axis.Unit,math.acos(dot)) end
	if dot>0 then return environment.CFrame.identity end
	local fallback=math.abs(from.X)<0.9 and environment.Vector3.xAxis or environment.Vector3.yAxis
	return environment.CFrame.fromAxisAngle(from:Cross(fallback).Unit,math.pi)
end

function CustomSkin.solveArm(environment,arm,torso,shift,target,bend)
	local shoulder,elbow,wrist=arm.shoulder,arm.elbow,arm.wrist
	local initial=torso*shoulder.c0*shoulder.c1:Inverse()+torso:VectorToWorldSpace(shift)
	local shoulderPosition=(initial*shoulder.c1).Position
	local upperLength=(elbow.c0.Position-shoulder.c1.Position).Magnitude
	local lowerLength=(wrist.c0.Position-elbow.c1.Position).Magnitude
	local direction=(target*wrist.c1).Position-shoulderPosition
	local distance=math.clamp(direction.Magnitude,math.abs(upperLength-lowerLength)+0.02,upperLength+lowerLength-0.002)
	local axis=direction.Magnitude>1e-4 and direction.Unit or environment.Vector3.new(0,-1,0)
	local wristPosition=shoulderPosition+axis*distance
	local along=(upperLength^2-lowerLength^2+distance^2)/(2*distance)
	local height=math.sqrt(math.max(upperLength^2-along^2,0))
	local perpendicular=bend-axis*bend:Dot(axis)
	perpendicular=perpendicular.Magnitude>1e-4 and perpendicular.Unit or environment.Vector3.new(0,-1,0)
	local elbowPosition=shoulderPosition+axis*along+perpendicular*height
	local currentElbow=(initial*elbow.c0).Position
	local cframe=environment.CFrame
	local upper=cframe.new(shoulderPosition)*CustomSkin.rotationBetween(environment,(currentElbow-shoulderPosition).Unit,(elbowPosition-shoulderPosition).Unit)*cframe.new(-shoulderPosition)*initial
	local lowerBase=upper*elbow.c0*elbow.c1:Inverse()
	local elbowOrigin,currentWrist=(lowerBase*elbow.c1).Position,(lowerBase*wrist.c0).Position
	local lower=cframe.new(elbowOrigin)*CustomSkin.rotationBetween(environment,(currentWrist-elbowOrigin).Unit,(wristPosition-elbowOrigin).Unit)*cframe.new(-elbowOrigin)*lowerBase
	local handOrigin=(lower*wrist.c0).Position
	local hand=cframe.new(handOrigin-target:VectorToWorldSpace(wrist.c1.Position))*target.Rotation
	shoulder.joint.Transform=shoulder.c0:Inverse()*torso:Inverse()*upper*shoulder.c1
	elbow.joint.Transform=elbow.c0:Inverse()*upper:Inverse()*lower*elbow.c1
	wrist.joint.Transform=wrist.c0:Inverse()*lower:Inverse()*hand*wrist.c1
end

function CustomSkin.arm(character,side)
	local arm={shoulder=CustomSkin.joint(character,side.."Shoulder"),elbow=CustomSkin.joint(character,side.."Elbow"),wrist=CustomSkin.joint(character,side.."Wrist")}
	if not arm.shoulder or not arm.elbow or not arm.wrist then return nil end
	return arm
end

function CustomSkin.hold(state,tool,entry,spec,weld)
	local rig=SKIN_RIGS[spec.rig]
	local character=state.context.player.Character
	local torso=character and character:FindFirstChild("UpperTorso")
	if not rig or not torso then return nil end

	local environment=state.context.environment
	local vector,cframe=environment.Vector3,environment.CFrame
	local grip=rig.grip
	local base=cframe.new(vector.new(grip[1]*torso.Size.X/1.4,grip[2]*torso.Size.Y/1.65,grip[3]*torso.Size.X/1.4))
		*cframe.Angles(math.rad(rig.pitch),0,0)*cframe.new(-CustomSkin.vector(environment,spec.g))
	weld.Part0,weld.C0=torso,base

	local step
	local function stop()
		if step then step:Disconnect(); step=nil end
	end
	local function start()
		stop()
		local current=state.context.player.Character
		local upper=current and current:FindFirstChild("UpperTorso")
		local hand=current and current:FindFirstChild("RightHand")
		local attachment=hand and hand:FindFirstChild("RightGripAttachment")
		if not upper or not attachment then return end
		local right,left=CustomSkin.arm(current,"Right"),CustomSkin.arm(current,"Left")
		if not right or not left then return end
		local gripFrame=cframe.new(CustomSkin.vector(environment,spec.g))
		local fore=spec.fore or {spec.g[1],spec.g[2]+0.05,spec.g[3]-0.7}
		local forward=-vector.new(0.45,0.35,-0.82).Unit
		local up=(vector.yAxis-forward*vector.yAxis:Dot(forward)).Unit
		local foreFrame=cframe.fromMatrix(CustomSkin.vector(environment,fore),up,forward)
		local handFrame=attachment.CFrame:Inverse()
		step=state.context.connect(state.context.runService.Stepped,function()
			if not weld.Parent or weld.Part0~=upper or not upper.Parent or tool.Parent~=current then return end
			local torsoFrame=upper.CFrame
			local visualFrame=torsoFrame*weld.C0
			pcall(CustomSkin.solveArm,environment,right,torsoFrame,CustomSkin.vector(environment,rig.right),visualFrame*gripFrame*handFrame,torsoFrame:VectorToWorldSpace(vector.new(0.7,-1,0.6)))
			pcall(CustomSkin.solveArm,environment,left,torsoFrame,CustomSkin.vector(environment,rig.left),visualFrame*foreFrame,torsoFrame:VectorToWorldSpace(vector.new(-0.7,-1,0.3)))
		end)
		table.insert(entry.connections,step)
	end
	table.insert(entry.connections,state.context.connect(tool.Equipped,start))
	table.insert(entry.connections,state.context.connect(tool.Unequipped,stop))
	if tool.Parent==character then start() end
	return base
end

function CustomSkin.easeBack(value)
	return 1+2.70158*(value-1)^3+1.70158*(value-1)^2
end

function CustomSkin.easeOut(value)
	return 1-(1-value)^3
end

local SKIN_DRAWS={
	iai={0.42,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(math.rad(-20)*remaining,math.rad(-150)*remaining,math.rad(-70)*remaining)*pivot:Inverse()
	end},
	twirl={0.62,function(cf,value,pivot)
		local remaining,back=1-CustomSkin.easeOut(value),1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(math.rad(-50)*back,0,0)*cf.Angles(0,-4*math.pi*remaining,0)*pivot:Inverse()
	end},
	toss={0.58,function(cf,value,pivot)
		return cf.new(0,4.6*value*(1-value),0)*pivot*cf.Angles(-2*math.pi*(1-CustomSkin.easeOut(value)),0,0)*pivot:Inverse()
	end},
	spin={0.6,function(cf,value,pivot)
		local shifted=pivot*cf.new(0,0.12,-0.12)
		return shifted*cf.Angles(4*math.pi*(1-CustomSkin.easeOut(value)),0,0)*shifted:Inverse()
	end},
	raise={0.7,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(math.min(value/0.7,1))
		local settle=value>0.72 and value<0.95 and math.sin((value-0.72)/0.23*math.pi) or 0
		return cf.new(0,-0.5*remaining,0.12*settle)*pivot*cf.Angles(math.rad(-55)*remaining,math.rad(20)*remaining,0)*pivot:Inverse()
	end},
	sideroll={0.5,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeBack(value)
		return pivot*cf.Angles(0,math.rad(35)*remaining,math.rad(-90)*remaining)*pivot:Inverse()
	end},
	aktilt={0.7,function(cf,value,pivot)
		local remaining=1-CustomSkin.easeOut(math.min(value/0.62,1))
		local settle=value>0.62 and math.sin((value-0.62)/0.38*math.pi*3)*(1-value)*2.2 or 0
		return pivot*cf.Angles(math.rad(20)*remaining+math.rad(5)*settle,0,math.rad(75)*remaining)*pivot:Inverse()
	end},
	heavy={0.8,function(cf,value,pivot)
		local eased=value<0.5 and 4*value^3 or 1-(-2*value+2)^3/2
		local remaining=1-CustomSkin.easeBack(eased)
		return cf.new(0,-0.9*remaining,0.3*remaining)*pivot*cf.Angles(math.rad(-75)*remaining,0,math.rad(15)*remaining)*pivot:Inverse()
	end},
}

function CustomSkin.effects(environment,visual,skin)
	local spec=skin.cx
	local first,second=environment.Color3.fromRGB(table.unpack(spec.col)),environment.Color3.fromRGB(table.unpack(spec.col2))
	local function attachment(name,position)
		local result=environment.Instance.new("Attachment")
		result.Name,result.Position,result.Parent=name,CustomSkin.vector(environment,position),visual
		return result
	end
	local function sequence(a,b)
		return environment.NumberSequence.new({environment.NumberSequenceKeypoint.new(0,a),environment.NumberSequenceKeypoint.new(1,b)})
	end
	if skin.t=="Knife" then
		local trail=environment.Instance.new("Trail")
		trail.Name,trail.Attachment0,trail.Attachment1="SkinSlash",attachment("SkinT0",spec.trail[1]),attachment("SkinT1",spec.trail[2])
		trail.Lifetime,trail.MinLength,trail.LightEmission,trail.LightInfluence=0.24,0.02,1,0
		trail.Color,trail.Transparency,trail.WidthScale=environment.ColorSequence.new(first,second),sequence(0.1,1),sequence(1,0.25)
		trail.Enabled,trail.Parent=false,visual
		return trail
	end
	local muzzle=attachment("SkinMuzzle",spec.muzzle)
	local flash=environment.Instance.new("ParticleEmitter")
	flash.Name,flash.Texture,flash.Color="SkinFlash","rbxasset://textures/particles/sparkles_main.dds",environment.ColorSequence.new(second,first)
	flash.LightEmission,flash.LightInfluence,flash.Rate=1,0,0
	flash.Lifetime,flash.Speed,flash.SpreadAngle=environment.NumberRange.new(0.08,0.18),environment.NumberRange.new(6,14),environment.Vector2.new(22,22)
	flash.EmissionDirection,flash.Size,flash.Enabled,flash.Parent=environment.Enum.NormalId.Front,sequence(0.7,0),false,muzzle
	local light=environment.Instance.new("PointLight")
	light.Name,light.Color,light.Range,light.Brightness,light.Shadows,light.Parent="SkinMuzzleLight",first,9,0,false,muzzle
	return nil,flash,light
end

function CustomSkin.animate(state,tool,handle,visual,entry,skin)
	local context,environment=state.context,state.context.environment
	local spec,weld=skin.cx,visual:FindFirstChild("SkinGrip")
	if not spec or not weld then return end
	local base=CustomSkin.hold(state,tool,entry,spec,weld) or weld.C0
	local pivot=environment.CFrame.new(CustomSkin.vector(environment,spec.g))
	local trail,flash,light=CustomSkin.effects(environment,visual,skin)
	local parts={}
	for _,object in visual:GetDescendants() do if object:IsA("BasePart") then table.insert(parts,object) end end
	local animation,slash=0,0
	local function set(frame)
		if weld.Parent then weld.C0=frame end
	end
	local function play(duration,update,complete)
		animation+=1
		local token,start=animation,environment.os.clock()
		local connection
		connection=context.connect(context.runService.RenderStepped,function()
			if token~=animation or not weld.Parent then connection:Disconnect(); return end
			local progress=math.clamp((environment.os.clock()-start)/duration,0,1)
			update(progress)
			if progress<1 then return end
			connection:Disconnect()
			set(base)
			if complete then complete(token) end
		end)
		table.insert(entry.connections,connection)
	end
	local draw=SKIN_DRAWS[spec.draw] or SKIN_DRAWS[skin.t=="Knife" and "iai" or "toss"]
	local function drawWeapon()
		if skin.t=="Knife" then
			pcall(function()
				local sound=environment.Instance.new("Sound")
				sound.SoundId,sound.Volume,sound.PlaybackSpeed="rbxasset://sounds/unsheath.wav",0.4,spec.draw=="twirl" and 0.9 or 1.05
				sound.Parent=handle
				sound:Play()
				environment.game:GetService("Debris"):AddItem(sound,2)
			end)
		end
		if trail and spec.draw=="iai" then trail.Enabled=true end
		play(draw[1],function(progress)
			set(base*draw[2](environment.CFrame,progress,pivot))
			local transparency=1-math.clamp(progress/0.15,0,1)
			for _,part in parts do if part.Parent then part.LocalTransparencyModifier=transparency end end
		end,function(token)
			for _,part in parts do if part.Parent then part.LocalTransparencyModifier=0 end end
			if trail then environment.task.delay(0.15,function() if animation==token and slash==0 then trail.Enabled=false end end) end
		end)
	end
	local function activate()
		if trail then
			slash+=1
			local token=slash
			trail.Enabled=true
			environment.task.delay(0.42,function() if slash==token then slash=0; trail.Enabled=false end end)
			return
		end
		pcall(function() flash:Emit(12) end)
		environment.task.spawn(function()
			local start=environment.os.clock()
			while light.Parent and environment.os.clock()-start<0.14 do
				light.Brightness=5*(1-(environment.os.clock()-start)/0.14)
				context.runService.RenderStepped:Wait()
			end
			light.Brightness=0
		end)
		local angle,distance=spec.rig and 7 or 16,spec.rig and 0.14 or 0.2
		play(0.24,function(progress)
			local amount=math.sin(math.min(progress*4,1)*math.pi/2)*(1-progress)^1.5
			set(base*pivot*environment.CFrame.Angles(math.rad(angle)*amount,0,0)*pivot:Inverse()*environment.CFrame.new(0,0,distance*amount))
		end)
	end
	table.insert(entry.connections,context.connect(tool.Equipped,function() environment.task.defer(drawWeapon) end))
	table.insert(entry.connections,context.connect(tool.Activated,activate))
	if tool.Parent==context.player.Character then environment.task.defer(drawWeapon) end
end

local WeaponSkins={}

function WeaponSkins.toolType(state,tool)
	if not tool:IsA("Tool") then return nil end
	if tool.Name=="Gun" or state.context.collection:HasTag(tool,"Weapon_Gun") then return "Gun" end
	if tool.Name=="Knife" or state.context.collection:HasTag(tool,"Weapon_Knife") then return "Knife" end
	return nil
end

function WeaponSkins.disconnect(entry)
	for _,connection in entry.connections do pcall(function() connection:Disconnect() end) end
	if entry.track then pcall(function() entry.track:Stop(0) end) end
	if entry.visual then pcall(function() entry.visual:Destroy() end) end
	for _,saved in entry.restore do
		pcall(function()
			if saved[4] then saved[1]:SetAttribute(saved[2],saved[3]); return end
			saved[1][saved[2]]=saved[3]
		end)
	end
end

local SKIN_SOUND_PROPERTIES = {"SoundId", "Volume", "PlaybackSpeed", "RollOffMaxDistance", "RollOffMinDistance", "RollOffMode", "Looped"}

function WeaponSkins.sound(state, entry, sound, spec)
	if not sound:IsA("Sound") or entry.sounds[sound] then return end
	if entry.visual and sound:IsDescendantOf(entry.visual) then return end
	entry.sounds[sound] = true
	local values = {}
	for _, property in SKIN_SOUND_PROPERTIES do
		if spec.p[property] == nil then continue end
		local value = SkinModel.decode(state.context.environment, spec.p[property])
		values[property] = value
		table.insert(entry.restore, {sound, property, sound[property]})
		pcall(function() sound[property] = value end)
	end
	if values.SoundId then
		table.insert(entry.connections, state.context.connect(sound:GetPropertyChangedSignal("SoundId"), function()
			if sound.SoundId == values.SoundId then return end
			for property, value in values do pcall(function() sound[property] = value end) end
		end))
	end
	for _, effect in spec.fx or {} do
		local ok, object = pcall(state.context.environment.Instance.new, effect.c)
		if not ok or not object then continue end
		for property, value in effect.p or {} do
			pcall(function() object[property] = SkinModel.decode(state.context.environment, value) end)
		end
		object.Name, object.Parent = "SkinFx", sound
		table.insert(entry.restore, {object, "Parent", nil})
	end
end

function WeaponSkins.applySounds(state, entry, tool, skin)
	local specs = {}
	for _, spec in skin.sounds or {} do specs[spec.n] = spec end
	if not next(specs) then return end
	entry.sounds = {}
	local function apply(object)
		local spec = specs[object.Name]
		if spec then WeaponSkins.sound(state, entry, object, spec) end
	end
	for _, object in tool:GetDescendants() do apply(object) end
	table.insert(entry.connections, state.context.connect(tool.DescendantAdded, apply))
end

function WeaponSkins.findBeam(node)
	if not node then return nil end
	if node.c == "Beam" and node.n == "CustomBeam" then return node end
	for _, child in node.k or {} do
		local beam = WeaponSkins.findBeam(child)
		if beam then return beam end
	end
	return nil
end

function WeaponSkins.applyBeam(state, entry, handle, skin)
	local previous = handle:FindFirstChild("CustomBeam")
	if previous then
		table.insert(entry.restore, {previous, "Name", previous.Name})
		previous.Name = "CustomBeamOff"
	end
	local data = WeaponSkins.findBeam(skin.h or skin.d) or WeaponSkins.findBeam(skin.d)
	if not data then return end
	local beam = SkinModel.build(state.model, data)
	if not beam then return end
	beam.Name, beam.Parent, entry.beam = "CustomBeam", handle, beam
end

function WeaponSkins.updateBackpack(state,oldImage,newImage,name)
	local playerGui=state.context.player:FindFirstChild("PlayerGui")
	local backpack=playerGui and playerGui:FindFirstChild("BackpackUI")
	local frame=backpack and backpack:FindFirstChild("BackpackFrame")
	if not frame then return end
	for _,item in frame:GetChildren() do
		local container=item:FindFirstChild("Container")
		local icon=container and container:FindFirstChild("ToolIcon")
		local label=container and container:FindFirstChild("NameLabel")
		if not icon or not label or icon.Image~=oldImage then continue end
		if oldImage=="" and label.Text~=name then continue end
		icon.Image,label.Text=newImage,""
	end
end

function WeaponSkins.clearTool(state,tool)
	local entry=state.tools[tool]
	if not entry then return end
	state.tools[tool]=nil
	WeaponSkins.disconnect(entry)
	if entry.handle then pcall(function() entry.handle.LocalTransparencyModifier=0 end) end
	if tool.Parent and entry.oldTexture~=nil then
		pcall(function() tool.TextureId=entry.oldTexture end)
		WeaponSkins.updateBackpack(state,entry.newTexture,entry.oldTexture,tool.Name)
	end
end

function WeaponSkins.clearDisplay(state,kind)
	state.displayTokens[kind]=(state.displayTokens[kind] or 0)+1
	local entry=state.displays[kind]
	if not entry then return end
	state.displays[kind]=nil
	WeaponSkins.disconnect(entry)
end

function WeaponSkins.hide(state,entry,object,keepHidden)
	local function set(property,value)
		table.insert(entry.restore,{object,property,object[property]})
		object[property]=value
	end
	if object:IsA("BasePart") then
		set("LocalTransparencyModifier",1)
		if keepHidden then
			table.insert(entry.connections,state.context.connect(object:GetPropertyChangedSignal("LocalTransparencyModifier"),function()
				if object.LocalTransparencyModifier~=1 then object.LocalTransparencyModifier=1 end
			end))
		end
	end
	if object:IsA("Decal") or object:IsA("Texture") then set("Transparency",1) end
	if (object:IsA("ParticleEmitter") or object:IsA("Fire") or object:IsA("Smoke") or object:IsA("Sparkles")
		or object:IsA("Light") or object:IsA("Trail") or object:IsA("Highlight")) and not object:IsA("Beam") then set("Enabled",false) end
end

function WeaponSkins.copyEffects(state,from,to,realName)
	local existing={}
	for _,child in from:GetChildren() do
		if not SKIN_EFFECT_NAMES[child.ClassName] or existing[child.ClassName.."|"..child.Name] then continue end
		if child:GetAttribute("SkinFx") or child:GetAttribute("SkinFX") then continue end
		local copy=child:Clone()
		copy:SetAttribute("SkinFx",true)
		copy.Parent=to
	end
end

function WeaponSkins.restoreVisual(visual)
	local objects=visual:GetDescendants()
	table.insert(objects,visual)
	for _,object in objects do
		local transparency,enabled=object:GetAttribute("SkinBase"),object:GetAttribute("SkinOn")
		if transparency~=nil then object.Transparency=transparency end
		if enabled~=nil then object.Enabled=enabled end
	end
end

function WeaponSkins.attachDual(state,entry,dual)
	if not dual:IsA("BasePart") or dual:GetAttribute("SkinDual") or not entry.visual then return end
	dual:SetAttribute("SkinDual",true)
	local visual=entry.visual:Clone()
	local weld=visual:FindFirstChild("SkinGrip")
	if weld then weld.Part0=dual end
	WeaponSkins.restoreVisual(visual)
	visual.CFrame=dual.CFrame*(weld and weld.C0 or state.context.environment.CFrame.identity)
	WeaponSkins.hide(state,entry,dual,true)
	for _,object in dual:GetDescendants() do WeaponSkins.hide(state,entry,object,object:IsA("BasePart")) end
	visual.Parent=dual
	table.insert(entry.restore,{visual,"Parent",nil})
	table.insert(entry.restore,{dual,"SkinDual",nil,true})
end

function WeaponSkins.hideLinked(state,entry,part)
	if not part:IsA("BasePart") or part.Name~="Handle" then return end
	local constraint=part:FindFirstChild("VisualConstraint")
	if not constraint or not constraint:IsA("RigidConstraint") or not constraint.Attachment0 or constraint.Attachment0.Parent~=entry.handle then return end
	part.LocalTransparencyModifier=1
	table.insert(entry.connections,state.context.connect(part:GetPropertyChangedSignal("LocalTransparencyModifier"),function()
		if part.LocalTransparencyModifier~=1 then part.LocalTransparencyModifier=1 end
	end))
	for _,object in part:GetDescendants() do
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then
			table.insert(entry.restore,{object,"Enabled",object.Enabled})
			object.Enabled=false
			continue
		end
		if object:IsA("Decal") or object:IsA("Texture") then object.LocalTransparencyModifier=1 end
	end
end

function WeaponSkins.mountFrame(state,kind)
	local character=state.context.player.Character
	local reference=character and character:FindFirstChild("DisplayRef"..kind)
	local display=reference and reference.Value
	local rigid=display and display:FindFirstChildWhichIsA("RigidConstraint")
	return rigid and rigid.Attachment1 and rigid.Attachment1.CFrame or nil
end

function WeaponSkins.applyDetails(state,entry,tool)
	local skin=state.DB[entry.name]
	if skin and skin.img and skin.img~="" then
		entry.oldTexture,entry.newTexture=tool.TextureId,skin.img
		tool.TextureId=skin.img
		WeaponSkins.updateBackpack(state,entry.oldTexture,entry.newTexture,tool.Name)
		state.context.environment.task.delay(0.5,function()
			if state.tools[tool]==entry then WeaponSkins.updateBackpack(state,entry.oldTexture,entry.newTexture,tool.Name) end
		end)
	end
	local item=state.weapons and state.weapons[entry.name]
	if not item then return end
	for _,property in {"ItemName","Image","Rarity"} do
		local value=tool:GetAttribute(property)
		if value==nil or item[property]==nil then continue end
		table.insert(entry.restore,{tool,property,value,true})
		pcall(tool.SetAttribute,tool,property,item[property])
	end
end

function WeaponSkins.animator(state)
	local character=state.context.player.Character
	local humanoid=character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid:FindFirstChildOfClass("Animator")
end

function WeaponSkins.stopOriginalHold(state,entry,tool,skin)
	local hold=tool:FindFirstChild("CustomHold")
	if not hold or not hold:IsA("Animation") or hold.AnimationId==skin.hold then return end
	local originalId=hold.AnimationId
	local function stop()
		local animator=WeaponSkins.animator(state)
		if not animator then return end
		for _,track in animator:GetPlayingAnimationTracks() do
			if track.Animation and track.Animation.AnimationId==originalId then track:Stop(0) end
		end
	end
	local environment=state.context.environment
	table.insert(entry.connections,state.context.connect(tool.Equipped,function()
		environment.task.delay(0.05,stop)
		environment.task.delay(0.3,stop)
	end))
	if tool.Parent==state.context.player.Character then stop() end
end

function WeaponSkins.playHold(state,entry,tool,animationId)
	local animation=state.context.environment.Instance.new("Animation")
	animation.AnimationId=animationId
	local function play()
		local animator=WeaponSkins.animator(state)
		if not animator then return end
		if not entry.track then
			local ok,track=pcall(animator.LoadAnimation,animator,animation)
			if ok then entry.track=track end
		end
		if entry.track then entry.track:Play() end
	end
	table.insert(entry.connections,state.context.connect(tool.Equipped,play))
	table.insert(entry.connections,state.context.connect(tool.Unequipped,function() if entry.track then entry.track:Stop() end end))
	if tool.Parent==state.context.player.Character then play() end
end

function WeaponSkins.applyHold(state,entry,tool,skin)
	WeaponSkins.stopOriginalHold(state,entry,tool,skin)
	if skin.hold then WeaponSkins.playHold(state,entry,tool,skin.hold) end
end

function WeaponSkins.watchTool(state,entry,tool)
	table.insert(entry.connections,state.context.connect(tool.AncestryChanged,function()
		if not tool.Parent then WeaponSkins.clearTool(state,tool) end
	end))
end

function WeaponSkins.applyTool(state,tool)
	local kind=WeaponSkins.toolType(state,tool)
	if not kind then return end
	local equipped=state.profile.Weapons.Equipped[kind]
	local existing=state.tools[tool]
	if existing and existing.name==equipped then
		if not existing.visual or existing.visual.Parent and existing.visual:IsDescendantOf(tool) then return end
	end
	WeaponSkins.clearTool(state,tool)
	local skin=equipped and state.DB[equipped]
	local real=tool:GetAttribute("ItemID") or state.realName[kind]
	if not state.enabled or not skin or equipped==real then return end

	local context,environment=state.context,state.context.environment
	local handle=tool:FindFirstChild("Handle") or tool:WaitForChild("Handle",5)
	if not handle or not tool.Parent or not state.enabled then return end
	if state.profile.Weapons.Equipped[kind]~=equipped then return end
	local entry={name=equipped,handle=handle,connections={},restore={}}
	state.tools[tool]=entry
	WeaponSkins.applySounds(state,entry,tool,skin)
	local data=skin.h or skin.d
	local visual
	if skin.cx then visual=CustomSkin.build(state.skin,skin) end
	if not skin.cx and data then
		visual=SkinModel.build(state.model,data,{skip=function(node) return node.c=="Beam" and node.n=="CustomBeam" or node.c=="Sound" end})
	end
	if state.tools[tool]~=entry then if visual then visual:Destroy() end; return end
	if not visual then
		if kind=="Gun" then WeaponSkins.applyBeam(state,entry,handle,skin) end
		WeaponSkins.applyDetails(state,entry,tool); WeaponSkins.applyHold(state,entry,tool,skin)
		WeaponSkins.watchTool(state,entry,tool)
		return
	end

	SkinModel.applyChroma(state.model,skin,visual)
	WeaponSkins.copyEffects(state,handle,visual,state.realName[kind])
	visual.Name="VH"
	local offset=environment.CFrame.identity
	if skin.g then offset=tool.Grip*SkinModel.frame(environment,skin.g):Inverse() end
	if not skin.g then
		local mount=WeaponSkins.mountFrame(state,kind) or environment.CFrame.identity
		offset=mount*(skin.a1 and SkinModel.frame(environment,skin.a1) or environment.CFrame.identity):Inverse()
	end
	local weld=environment.Instance.new("Weld")
	weld.Name,weld.Part0,weld.Part1,weld.C0,weld.Parent="SkinGrip",handle,visual,offset,visual
	visual.CFrame,visual.Parent,entry.visual=handle.CFrame*offset,handle,visual

	local appearance,effects={}, {}
	local function capture(object)
		if object:IsA("BasePart") or object:IsA("Decal") or object:IsA("Texture") then
			appearance[object]=object.Transparency
			object:SetAttribute("SkinBase",object.Transparency)
			return
		end
		if (object:IsA("ParticleEmitter") or object:IsA("Fire") or object:IsA("Smoke") or object:IsA("Sparkles")
			or object:IsA("Light") or object:IsA("Trail") or object:IsA("Highlight")) and not object:IsA("Beam") then
			effects[object]=object.Enabled
			object:SetAttribute("SkinOn",object.Enabled)
		end
	end
	capture(visual)
	for _,object in visual:GetDescendants() do capture(object) end
	if skin.cx then pcall(CustomSkin.animate,state,tool,handle,visual,entry,skin) end
	local function updateVisibility()
		local hidden=handle.Transparency>=0.99
		for object,transparency in appearance do if object.Parent then object.Transparency=hidden and 1 or transparency end end
		for object,enabled in effects do if object.Parent then object.Enabled=enabled and not hidden end end
	end
	updateVisibility()
	table.insert(entry.connections,context.connect(handle:GetPropertyChangedSignal("Transparency"),updateVisibility))
	WeaponSkins.hide(state,entry,handle,true)
	for _,object in handle:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		WeaponSkins.hide(state,entry,object,object:IsA("BasePart"))
		if object:IsA("BasePart") and object.Name=="VH" and object.Parent==handle then
			table.insert(entry.restore,{object,"Name",object.Name})
			object.Name="VHOff"
		end
	end
	for _,child in tool:GetChildren() do
		if child.Name=="Dual" then WeaponSkins.attachDual(state,entry,child) end
	end
	table.insert(entry.connections,context.connect(tool.ChildAdded,function(child)
		if child.Name=="Dual" then environment.task.defer(function() if state.tools[tool]==entry then WeaponSkins.attachDual(state,entry,child) end end) end
	end))
	for _,child in context.workspace:GetChildren() do WeaponSkins.hideLinked(state,entry,child) end
	table.insert(entry.connections,context.connect(context.workspace.ChildAdded,function(child)
		if child.Name~="Handle" then return end
		environment.task.defer(function() if state.tools[tool]==entry then WeaponSkins.hideLinked(state,entry,child) end end)
	end))
	if kind=="Gun" then WeaponSkins.applyBeam(state,entry,handle,skin) end
	WeaponSkins.applyDetails(state,entry,tool); WeaponSkins.applyHold(state,entry,tool,skin)
	WeaponSkins.watchTool(state,entry,tool)
end

function WeaponSkins.hideDisplay(entry,object)
	if object:IsA("BasePart") or object:IsA("Decal") then
		table.insert(entry.restore,{object,"Transparency",object.Transparency})
		object.Transparency=1
	end
	if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then
		table.insert(entry.restore,{object,"Enabled",object.Enabled})
		object.Enabled=false
	end
	if object:IsA("BasePart") then
		table.insert(entry.restore,{object,"LocalTransparencyModifier",object.LocalTransparencyModifier})
		object.LocalTransparencyModifier=1
	end
end

function WeaponSkins.enforceHidden(entry)
	for _,saved in entry.restore do
		local object,property=saved[1],saved[2]
		if not object.Parent then continue end
		if property=="Enabled" then object.Enabled=false; continue end
		if property=="Transparency" or property=="LocalTransparencyModifier" then object[property]=1 end
	end
end

function WeaponSkins.firstPerson(state)
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	local head=character and character:FindFirstChild("Head")
	local camera=context.workspace.CurrentCamera
	if context.player.CameraMode==environment.Enum.CameraMode.LockFirstPerson then return 1 end
	if camera and head and (camera.CFrame.Position-head.Position).Magnitude<1.4 then return 1 end
	return 0
end

function WeaponSkins.renderDisplays(state)
	local transparency=WeaponSkins.firstPerson(state)
	for _,entry in state.displays do
		if entry.ltm~=transparency then
			entry.ltm=transparency
			for _,part in entry.parts do if part.Parent then part.LocalTransparencyModifier=transparency end end
			if entry.visual and entry.visual.Parent then
				for _,object in entry.visual:GetDescendants() do
					if not CustomSkin.isAny(object,{"Beam","Trail","ParticleEmitter","Light","Fire","Smoke","Sparkles"}) then continue end
					local original=object:GetAttribute("SkinFpOff")
					if transparency>=1 then
						if original==nil then object:SetAttribute("SkinFpOff",object.Enabled) end
						object.Enabled=false
						continue
					end
					if original~=nil then object.Enabled=original; object:SetAttribute("SkinFpOff",nil) end
				end
			end
		end
		WeaponSkins.enforceHidden(entry)
	end
end

function WeaponSkins.waitMount(state,kind,display,token)
	local task=state.context.environment.task
	for _=1,60 do
		if not display.Parent or state.displayTokens[kind]~=token or not state.enabled then return nil end
		local rigid=display:FindFirstChildWhichIsA("RigidConstraint")
		if rigid and rigid.Attachment0 and rigid.Attachment1 then return rigid end
		task.wait(0.1)
	end
	return nil
end

function WeaponSkins.claimDisplay(state,kind,display)
	local parent=display.Parent or state.context.workspace
	local newer=false
	for _,object in parent:GetChildren() do
		if object.Name~="CustomSkin"..kind or object:GetAttribute("SkinOwner")==state.owner then continue end
		if (object:GetAttribute("SkinBirth") or 0)>state.birth then
			newer=true
			continue
		end
		pcall(function() object:Destroy() end)
	end
	return not newer
end

function WeaponSkins.applyDisplay(state,kind)
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	local reference=character and character:FindFirstChild("DisplayRef"..kind)
	local display=reference and reference.Value
	local equipped=state.profile.Weapons.Equipped[kind]
	local existing=state.displays[kind]
	if existing and existing.name==equipped and existing.display==display and existing.visual and existing.visual.Parent then return end
	WeaponSkins.clearDisplay(state,kind)
	local token=state.displayTokens[kind]
	local skin=state.DB[equipped]
	if not state.enabled or not skin or not display or not display.Parent then return end
	if equipped==state.realName[kind] and not (kind=="Knife" and state.knifeBelt) then return end
	local rigid=WeaponSkins.waitMount(state,kind,display,token)
	if not rigid or not WeaponSkins.claimDisplay(state,kind,display) then return end

	local visual
	if skin.cx then visual=CustomSkin.build(state.skin,skin) end
	if not skin.cx and skin.d then
		visual=SkinModel.build(state.model,skin.d,{skip=function(node) return node.c=="Beam" and node.n=="CustomBeam" end})
	end
	if not visual then return end
	if token~=state.displayTokens[kind] or not state.enabled or not display.Parent or context.player.Character~=character
		or state.profile.Weapons.Equipped[kind]~=equipped then visual:Destroy(); return end
	SkinModel.applyChroma(state.model,skin,visual)
	WeaponSkins.copyEffects(state,display,visual,state.realName[kind])
	visual.Name="CustomSkin"..kind
	visual:SetAttribute("SkinOwner",state.owner)
	visual:SetAttribute("SkinBirth",state.birth)
	local attachment=skin.a1 and SkinModel.frame(environment,skin.a1) or environment.CFrame.identity
	local offset,mount,anchor=rigid.Attachment1.CFrame*attachment:Inverse(),display,nil
	local torso=kind=="Knife" and state.knifeBelt and character:FindFirstChild("LowerTorso")
	local belt=torso and torso:FindFirstChild("KnifeBelt")
	if belt and belt:IsA("Attachment") then
		offset,mount,anchor=belt.CFrame*attachment:Inverse(),torso,belt.Name
	end
	visual.CFrame=mount.CFrame*offset
	local weld=environment.Instance.new("Weld")
	weld.Name,weld.Part0,weld.Part1,weld.C0="SkinMount",mount,visual,offset
	if anchor then weld:SetAttribute("SkinAnchor",anchor) end
	weld.Parent,visual.Parent=visual,display.Parent or context.workspace
	local parts={visual}
	for _,object in visual:GetDescendants() do if object:IsA("BasePart") or object:IsA("Decal") then table.insert(parts,object) end end
	local entry={name=equipped,display=display,visual=visual,mount=mount,parts=parts,ltm=-1,connections={},restore={}}
	state.displays[kind]=entry
	WeaponSkins.hideDisplay(entry,display)
	for _,object in display:GetDescendants() do WeaponSkins.hideDisplay(entry,object) end
	table.insert(entry.connections,context.connect(display.DescendantAdded,function(object)
		environment.task.defer(function() if state.displays[kind]==entry then pcall(WeaponSkins.hideDisplay,entry,object) end end)
	end))
	table.insert(entry.connections,context.connect(display.AncestryChanged,function()
		if not display.Parent then environment.task.defer(function() pcall(WeaponSkins.applyDisplay,state,kind) end) end
	end))
end

function WeaponSkins.refreshTools(state)
	local player=state.context.player
	for _,container in {player:FindFirstChildOfClass("Backpack"),player.Character} do
		if not container then continue end
		for _,tool in container:GetChildren() do
			if WeaponSkins.toolType(state,tool) then state.context.environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,tool) end) end
		end
	end
end

function WeaponSkins.repairDisplays(state)
	if not state.enabled or not state.ready then return end
	local context,environment=state.context,state.context.environment
	local character=context.player.Character
	for _,kind in {"Knife","Gun"} do
		local equipped=state.profile.Weapons.Equipped[kind]
		local reference=character and character:FindFirstChild("DisplayRef"..kind)
		local display=reference and reference.Value
		local wanted=equipped and state.DB[equipped] and (equipped~=state.realName[kind] or kind=="Knife" and state.knifeBelt)
		if not wanted or not display or not display.Parent then continue end
		if not WeaponSkins.claimDisplay(state,kind,display) then WeaponSkins.clearDisplay(state,kind); continue end
		if state.repairing[kind] then continue end
		local entry=state.displays[kind]
		local visual=entry and entry.visual
		local weld=visual and visual:FindFirstChild("SkinMount")
		local valid=entry and entry.name==equipped and entry.display==display and visual and visual.Parent and weld
			and (weld.Part0==display or entry.mount and weld.Part0==entry.mount and entry.mount.Parent)
			and weld.Part1==visual and weld.Enabled and (visual.Position-display.Position).Magnitude<8
		if valid then continue end
		state.repairing[kind]=true
		environment.task.spawn(function()
			pcall(WeaponSkins.clearDisplay,state,kind)
			pcall(WeaponSkins.applyDisplay,state,kind)
			state.repairing[kind]=nil
		end)
	end
	for tool,entry in state.tools do
		if not tool.Parent or entry.visual and (not entry.visual.Parent or not entry.visual:IsDescendantOf(tool)) then
			WeaponSkins.clearTool(state,tool)
		end
	end
	WeaponSkins.refreshTools(state)
end

function WeaponSkins.refresh(state)
	if not state.ready then return end
	for _,kind in {"Knife","Gun"} do
		state.context.environment.task.spawn(function() pcall(WeaponSkins.applyDisplay,state,kind) end)
	end
	WeaponSkins.refreshTools(state)
end

function WeaponSkins.spawn(state,key,amount)
	local owned=state.profile.Weapons.Owned
	amount=amount or 1
	owned[key]=(owned[key] or 0)+amount
	local globals=state.context.environment.getgenv()
	globals.__skinSpawned=type(globals.__skinSpawned)=="table" and globals.__skinSpawned or {}
	globals.__skinSpawned[key]=(globals.__skinSpawned[key] or 0)+amount
	pcall(function() state.inventoryChanged:Fire("Weapons",key,owned[key]) end)
end

function WeaponSkins.equip(state,key)
	if not state.ready then return end
	local item=state.weapons[key]
	if not item or item.ItemType~="Knife" and item.ItemType~="Gun" then return end
	local owned=state.profile.Weapons.Owned
	if not owned[key] or owned[key]<1 then WeaponSkins.spawn(state,key,1) end
	state.profile.Weapons.Equipped[item.ItemType]=key
	pcall(function() state.equipService.EquippedChanged:Fire(item.ItemType,key) end)
	WeaponSkins.refresh(state)
end

function WeaponSkins.resetSlot(state,kind)
	local original=state.realName[kind]
	if not original or not state.ready then return end
	state.profile.Weapons.Equipped[kind]=original
	pcall(function() state.equipService.EquippedChanged:Fire(kind,original) end)
	WeaponSkins.refresh(state)
end

function WeaponSkins.setEnabled(state,enabled)
	state.enabled=not not enabled
	if not state.enabled then
		for kind in state.displays do WeaponSkins.clearDisplay(state,kind) end
		for tool in state.tools do WeaponSkins.clearTool(state,tool) end
		return
	end
	WeaponSkins.refresh(state)
end

function WeaponSkins.watchCharacter(state,character)
	if not character then return end
	local context,environment=state.context,state.context.environment
	context.connect(character.ChildAdded,function(child)
		if WeaponSkins.toolType(state,child) then environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,child) end) end
		if child:IsA("ObjectValue") and child.Name:find("^DisplayRef") then
			environment.task.spawn(function() WeaponSkins.readRealInventory(state) end)
			local kind=child.Name:sub(11)
			environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end)
			context.connect(child.Changed,function() environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end) end)
		end
	end)
	for _,kind in {"Knife","Gun"} do
		local reference=character:FindFirstChild("DisplayRef"..kind)
		if reference then
			context.connect(reference.Changed,function() environment.task.delay(0.3,function() pcall(WeaponSkins.applyDisplay,state,kind) end) end)
		end
	end
	WeaponSkins.refresh(state)
end

-- Thrown knives: the flying knife and the one stuck in the wall get the skin too.
local ThrownSkins={}

function ThrownSkins.signature(part)
	if part:IsA("MeshPart") then return part.MeshId.."|"..part.TextureID end
	local mesh=part:FindFirstChildWhichIsA("SpecialMesh")
	return mesh and mesh.MeshId.."|"..mesh.TextureId or ""
end

function ThrownSkins.cloneVisual(state,part,source)
	local visual=source:Clone()
	local weld=visual:FindFirstChild("SkinGrip")
	local offset=weld and weld.C0 or state.context.environment.CFrame.identity
	if weld then weld.Part0,weld.Part1=part,visual end
	WeaponSkins.restoreVisual(visual)
	local objects=visual:GetDescendants()
	table.insert(objects,visual)
	for _,object in objects do
		if object:IsA("BasePart") or object:IsA("Decal") then pcall(function() object.LocalTransparencyModifier=0 end) end
	end
	visual.CFrame,visual.Parent=part.CFrame*offset,part
	return visual
end

function ThrownSkins.hide(part,visual)
	part.LocalTransparencyModifier=1
	part:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
		if part.LocalTransparencyModifier~=1 then part.LocalTransparencyModifier=1 end
	end)
	for _,object in part:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		if CustomSkin.isAny(object,SKIN_EFFECT_CLASSES) then object.Enabled=false; continue end
		if object:IsA("Decal") or object:IsA("Texture") then object.LocalTransparencyModifier=1 end
	end
end

function ThrownSkins.capture(state,projectile)
	local context,environment=state.context,state.context.environment
	local link=projectile:WaitForChild("HandleLink",3)
	local handle=link and link.Value
	if not handle or state.alive==false then return end

	local character=context.player.Character
	local backpack=context.player:FindFirstChildOfClass("Backpack")
	if character and handle:IsDescendantOf(character) or backpack and handle:IsDescendantOf(backpack) then
		state.lastThrow=environment.os.clock()
	end
	local entry
	for _,tool in state.tools do if tool.handle==handle then entry=tool end end
	if not entry or not entry.visual then return end

	local blade=projectile:FindFirstChild("BladePosition")
	local directionValue=projectile:FindFirstChild("ThrowDirection")
	local direction=directionValue and directionValue:IsA("Vector3Value") and directionValue.Value or nil
	local attribute=projectile:GetAttribute("Direction")
	if environment.typeof(attribute)=="Vector3" and attribute.Magnitude>0 then direction=attribute end
	table.insert(state.throws,{time=environment.os.clock(),origin=blade and blade:IsA("BasePart") and blade.Position or handle.Position,
		direction=direction and direction.Magnitude>0 and direction.Unit or nil,signature=ThrownSkins.signature(handle),template=entry.visual:Clone()})

	local knife=projectile:WaitForChild("KnifeVisual",3)
	if not knife or state.alive==false then return end
	local visual=knife:FindFirstChild("VH") or ThrownSkins.cloneVisual(state,knife,entry.visual)
	WeaponSkins.restoreVisual(visual)
	knife.Transparency=1
	pcall(function() knife.LocalTransparencyModifier=1 end)
	for _,object in knife:GetDescendants() do
		if object==visual or object:IsDescendantOf(visual) then continue end
		if object:IsA("Decal") or object:IsA("Texture") then pcall(function() object.LocalTransparencyModifier=1 end) end
	end
end

function ThrownSkins.match(state,part)
	local now=state.context.environment.os.clock()
	local signature=ThrownSkins.signature(part)
	local best,bestThrow
	for index=#state.throws,1,-1 do
		local throw=state.throws[index]
		if now-throw.time>6 then
			throw.template:Destroy()
			table.remove(state.throws,index)
			continue
		end
		if throw.signature~=signature then continue end
		local displacement=part.Position-throw.origin
		local distance=displacement.Magnitude*0.05
		if throw.direction then
			local along=displacement:Dot(throw.direction)
			distance=along>-3 and (displacement-throw.direction*along).Magnitude or math.huge
		end
		if distance<5 and (not best or distance<best) then best,bestThrow=distance,throw end
	end
	if not bestThrow then return false end
	table.remove(state.throws,table.find(state.throws,bestThrow))
	local template=bestThrow.template
	local visual=ThrownSkins.cloneVisual(state,part,template)
	template:Destroy()
	ThrownSkins.hide(part,visual)
	return true
end

function ThrownSkins.applyStuck(state,part)
	if part:FindFirstChild("VH") or ThrownSkins.match(state,part) then return true end
	if state.context.environment.os.clock()-state.lastThrow>=4 then return false end
	for tool,entry in state.tools do
		if WeaponSkins.toolType(state,tool)~="Knife" or not entry.visual or not entry.visual.Parent or not entry.handle then continue end
		if ThrownSkins.signature(part)~=ThrownSkins.signature(entry.handle) then continue end
		ThrownSkins.hide(part,ThrownSkins.cloneVisual(state,part,entry.visual))
		return true
	end
	return false
end

function ThrownSkins.install(state)
	local context,environment=state.context,state.context.environment
	state.throws,state.pendingThrows,state.lastThrow={}, {},0
	context.connect(context.collection:GetInstanceAddedSignal("ThrowingKnife"),function(projectile)
		environment.task.spawn(function() pcall(ThrownSkins.capture,state,projectile) end)
	end)
	context.connect(context.workspace.ChildAdded,function(part)
		if state.enabled and part.Name=="StuckKnife" and part:IsA("BasePart") then
			table.insert(state.pendingThrows,{part=part,time=environment.os.clock()})
		end
	end)
	environment.task.spawn(function()
		while state.alive and context.isAlive() do
			local now=environment.os.clock()
			for index=#state.pendingThrows,1,-1 do
				local pending=state.pendingThrows[index]
				if not pending.part.Parent or now-pending.time>3 then table.remove(state.pendingThrows,index); continue end
				local ok,applied=pcall(ThrownSkins.applyStuck,state,pending.part)
				if ok and applied then table.remove(state.pendingThrows,index) end
			end
			environment.task.wait(0.05)
		end
		for _,throw in state.throws do pcall(function() throw.template:Destroy() end) end
	end)
end

-- The real inventory is what the server says you own. Made-up items are hidden from the game's own inventory and trade lists while they are built.
function WeaponSkins.updateRealInventory(state,full)
	if type(full)~="table" or type(full.Weapons)~="table" or type(full.Weapons.Equipped)~="table" then return end
	state.realName.Knife,state.realName.Gun=full.Weapons.Equipped.Knife,full.Weapons.Equipped.Gun
	local owned={}
	for key,value in type(full.Weapons.Owned)=="table" and full.Weapons.Owned or {} do
		if type(key)=="string" then owned[key]=true; continue end
		if type(value)=="string" then owned[value]=true end
	end
	for _,unique in type(full.Uniques)=="table" and full.Uniques or {} do
		if type(unique)=="table" and unique.BaseItem then owned[unique.BaseItem]=true end
	end
	state.realOwned=owned
end

function WeaponSkins.readRealInventory(state)
	local ok,full=pcall(state.fullInventory.InvokeServer,state.fullInventory,state.context.player)
	if not ok or not state.alive or not state.context.isAlive() then return end
	WeaponSkins.updateRealInventory(state,full)
end

function WeaponSkins.withRealOwned(state,callback,...)
	local globals=state.context.environment.getgenv()
	local spawned=globals.__skinSpawned
	local owned=state.profile.Weapons and state.profile.Weapons.Owned
	local saved={}
	if type(owned)=="table" and type(spawned)=="table" then
		for key,amount in spawned do
			local current=owned[key]
			if type(current)~="number" then continue end
			saved[key]=current
			local real=current-amount
			owned[key]=real>0 and real or nil
		end
	end
	local result=table.pack(pcall(callback,...))
	if type(owned)=="table" then for key,amount in saved do owned[key]=amount end end
	if not result[1] then error(result[2],0) end
	return table.unpack(result,2,result.n)
end

function WeaponSkins.scrubTrade(state)
	local inventory=state.tradeModule and state.tradeModule.TradeInventory
	local groups=type(inventory)=="table" and type(inventory.Data)=="table" and inventory.Data.Weapons
	if type(groups)~="table" then return end
	local spawned=state.context.environment.getgenv().__skinSpawned or {}
	local owned=state.profile.Weapons and state.profile.Weapons.Owned or {}
	for _,group in groups do
		if type(group)~="table" then continue end
		for key,item in group do
			if not spawned[key] then continue end
			local amount=type(owned[key])=="number" and owned[key]-spawned[key] or nil
			if not amount or amount<=0 then
				if type(item)=="table" and item.Frame then pcall(function() item.Frame:Destroy() end) end
				group[key]=nil
				continue
			end
			if type(item)=="table" then item.Amount=amount end
		end
	end
end

function WeaponSkins.installInventory(state)
	local environment=state.context.environment
	local modules=state.context.storage:WaitForChild("Modules")
	local inventoryModule=modules:WaitForChild("InventoryModule",10)
	if not inventoryModule then return end
	local inventoryOk,inventory=pcall(environment.require,inventoryModule)
	if not state.alive or not inventoryOk or type(inventory)~="table" then return end
	local tradeModule=modules:FindFirstChild("TradeModule")
	if tradeModule then
		local ok,trade=pcall(environment.require,tradeModule)
		if ok and type(trade)=="table" then state.tradeModule=trade end
	end
	local globals=environment.getgenv()
	local originals=globals.__skinInvOrig
	if type(originals)~="table" or originals.mod~=inventory then
		originals={mod=inventory,gi=inventory.GenerateInventory,ui=inventory.UpdateInventory}
		globals.__skinInvOrig=originals
	end
	local wrappers={}
	if type(originals.gi)=="function" then
		wrappers.GenerateInventory=function(...)
			if state.alive then return WeaponSkins.withRealOwned(state,originals.gi,...) end
			return originals.gi(...)
		end
		inventory.GenerateInventory=wrappers.GenerateInventory
	end
	if type(originals.ui)=="function" then
		wrappers.UpdateInventory=function(owner,target,...)
			local trade=state.tradeModule and state.tradeModule.TradeInventory
			if state.alive and target~=nil and (target==trade or target==inventory.MyInventory) then
				return WeaponSkins.withRealOwned(state,originals.ui,owner,target,...)
			end
			return originals.ui(owner,target,...)
		end
		inventory.UpdateInventory=wrappers.UpdateInventory
	end
	state.stopInventory=function()
		if inventory.GenerateInventory==wrappers.GenerateInventory then inventory.GenerateInventory=originals.gi end
		if inventory.UpdateInventory==wrappers.UpdateInventory then inventory.UpdateInventory=originals.ui end
	end
	pcall(WeaponSkins.scrubTrade,state)
end

function WeaponSkins.load(state)
	local context,environment=state.context,state.context.environment
	local database={}
	local storage=context.storage
	local sync=environment.require(storage:WaitForChild("Database"):WaitForChild("Sync"))
	local profile=environment.require(storage:WaitForChild("Modules"):WaitForChild("ProfileData"))
	local equip=environment.require(storage:WaitForChild("ClientServices"):WaitForChild("EquipService"))
	local remotes=storage:WaitForChild("Remotes")
	local inventory=remotes:WaitForChild("Inventory"):WaitForChild("InventoryDataChanged")
	local fullInventory=remotes:WaitForChild("Extras"):WaitForChild("GetFullInventory")
	if not state.alive or not context.isAlive() then return end

	for key,entry in context.skinDb() do
		local listed=sync.Weapons[key]
		if type(entry)=="table" and listed and(entry.t=="Knife" or entry.t=="Gun")and entry.d then database[key]=entry end
	end
	state.addedKeys=CustomSkin.register(state,database,sync)
	state.sync=sync
	state.DB,state.weapons,state.profile,state.equipService,state.inventoryChanged=database,sync.Weapons,profile,equip,inventory
	state.fullInventory=fullInventory
	WeaponSkins.readRealInventory(state)
	if not state.alive or not context.isAlive() then return end
	state.ready=true
	environment.task.spawn(function() pcall(WeaponSkins.installInventory,state) end)
	ThrownSkins.install(state)
	pcall(function()
		context.connect(equip.EquippedChanged.Event,function(kind)
			if kind~="Knife" and kind~="Gun" then return end
			environment.task.defer(function() WeaponSkins.refresh(state) end)
		end)
	end)
	local backpack=context.player:FindFirstChildOfClass("Backpack") or context.player:WaitForChild("Backpack",10)
	if backpack then context.connect(backpack.ChildAdded,function(tool)
		if WeaponSkins.toolType(state,tool) then environment.task.spawn(function() pcall(WeaponSkins.applyTool,state,tool) end) end
	end) end
	context.connect(context.player.CharacterAdded,function(character)
		environment.task.wait(0.5)
		WeaponSkins.watchCharacter(state,character)
	end)
	if context.player.Character then WeaponSkins.watchCharacter(state,context.player.Character) end
	WeaponSkins.refresh(state)
	environment.task.spawn(function()
		while state.alive and context.isAlive() do
			environment.task.wait(1)
			if state.alive and context.isAlive() then pcall(WeaponSkins.repairDisplays,state) end
		end
	end)
end

function WeaponSkins.install(context)
	local environment,globals=context.environment,context.environment.getgenv()
	local previous=globals.__skinChangerWeapons
	if previous and previous.destroy then pcall(previous.destroy); globals.__skinChangerWeapons=nil end
	local connections,originalConnect={},context.connect
	context=table.clone(context)
	context.connect=function(signal,callback)
		local connection=originalConnect(signal,callback)
		table.insert(connections,connection)
		return connection
	end
	local state={context=context,DB={},realName={},displays={},displayTokens={},tools={},conns=connections,repairing={},
		enabled=true,alive=true,ready=false,knifeBelt=false,model={context=context,meshes={},loading={}}}
	state.owner=context.http:GenerateGUID(false)
	state.birth=context.workspace:GetServerTimeNow()
	context.connect(context.runService.RenderStepped,function()
		if next(state.displays) then pcall(WeaponSkins.renderDisplays,state) end
	end)
	state.equip=function(key) WeaponSkins.equip(state,key) end
	state.resetSlot=function(kind) WeaponSkins.resetSlot(state,kind) end
	state.setKnifeBelt=function(value)
		state.knifeBelt=not not value
		WeaponSkins.clearDisplay(state,"Knife")
		if state.ready then environment.task.spawn(function() pcall(WeaponSkins.applyDisplay,state,"Knife") end) end
	end
	state.equipped=function(kind) return state.ready and state.profile.Weapons.Equipped[kind] or nil end
	state.destroy=function()
		state.alive=false
		for _,connection in state.conns do pcall(function() connection:Disconnect() end) end
		WeaponSkins.setEnabled(state,false)
		if state.stopInventory then pcall(state.stopInventory) end
		for _,mesh in state.model.meshes do pcall(function() mesh:Destroy() end) end
		if state.sync and state.addedKeys then for _,key in state.addedKeys do state.sync.Weapons[key]=nil end end
		if state.skin then
			for _,template in state.skin.templates do pcall(function() template:Destroy() end) end
		end
	end
	globals.__skinChangerWeapons=state
	environment.task.spawn(function()
		local ok,raised=pcall(WeaponSkins.load,state)
		if not ok then state.lastError=tostring(raised) end
	end)
	return state
end

-- The hub side: three menu choices (on/off, knife, gun) and a belt switch drive the state above.
local ENVIRONMENT={
	getgenv=getgenv,task=task,os=os,game=game,Instance=Instance,Vector3=Vector3,Vector2=Vector2,Color3=Color3,CFrame=CFrame,UDim2=UDim2,
	Enum=Enum,NumberRange=NumberRange,NumberSequence=NumberSequence,NumberSequenceKeypoint=NumberSequenceKeypoint,ColorSequence=ColorSequence,
	ColorSequenceKeypoint=ColorSequenceKeypoint,typeof=typeof,require=require,
}

-- A model of one skin for a preview. Parts are placed from their weld offsets by hand, because nothing simulates physics in a ViewportFrame.
-- `cache` is a table {} kept by the caller so each asset is only fetched once. Returns the model, or nil and the reason.
function SkinChanger.preview(cache,entry)
	cache.context=cache.context or{environment=ENVIRONMENT,collection=game:GetService('CollectionService'),insertService=game:GetService('InsertService')}
	cache.templates=cache.templates or{};cache.loading=cache.loading or{};cache.failedAt=cache.failedAt or{};cache.owner=cache.owner or{}
	cache.model=cache.model or{context=cache.context,meshes={},loading={}}
	local ok,root
	if entry.cx then ok,root=pcall(CustomSkin.build,cache,{cx=entry.cx,t=entry.t})
	else ok,root=pcall(SkinModel.build,cache.model,entry.raw.d,{skip=function(node)return node.c=='Beam'and node.n=='CustomBeam'end})end
	if not ok then return nil,tostring(root)end
	if not root then return nil,'the game returns no model for this asset'end
	if not root:IsA('BasePart')then return nil,'unexpected model shape'end
	root.Anchored=true;root.CFrame=CFrame.new()
	for _,weld in ipairs(root:GetDescendants())do
		if weld:IsA('Weld')and weld.Part0==root and weld.Part1 then weld.Part1.Anchored=true;weld.Part1.CFrame=root.CFrame*weld.C0;weld:Destroy()end
	end
	local model=Instance.new('Model');root.Parent=model;model.PrimaryPart=root
	return model
end

local RARITY_RANK={Custom=0,Ancient=1,Unique=2,Godly=3,Classic=4,Legendary=5,Rare=6}

function SkinChanger.new(h,skinDb)
	local self={}
	local environment=ENVIRONMENT
	-- Every skin the menu can offer: the custom eight, plus each database skin the game itself lists (a weapon the game does not list cannot be equipped).
	local list,byKey,byName={}, {}, {}
	do
		local ok,sync=pcall(function()return environment.require(h.ReplicatedStorage.Database.Sync)end)
		local listed=ok and type(sync)=='table'and sync.Weapons or nil
		for key,e in skinDb()do
			if type(e)=='table'and e.d and(e.t=='Knife'or e.t=='Gun')and(not listed or listed[key])then
				list[#list+1]={key=key,nm=e.nm or key,t=e.t,rarity=e.r or'Rare',chroma=e.ch==true,img=e.img,raw=e}
			end
		end
		for _,spec in ipairs(CUSTOM_SKINS)do list[#list+1]={key=spec.key,nm=spec.nm,t=spec.t,rarity='Custom',img='rbxthumb://type=Asset&w=150&h=150&id='..spec.asset,cx=spec}end
		table.sort(list,function(a,b)
			local ra,rb=(RARITY_RANK[a.rarity]or 9)+(a.chroma and .5 or 0),(RARITY_RANK[b.rarity]or 9)+(b.chroma and .5 or 0)
			if ra~=rb then return ra<rb end
			if a.t~=b.t then return a.t<b.t end
			return a.nm:lower()<b.nm:lower()
		end)
		for _,e in ipairs(list)do byKey[e.key]=e;byName[e.t..'|'..e.nm:lower()]=e end
	end
	self.entries,self.byKey=list,byKey
	local applyRarities -- defined below; start() needs it
	local addedRarities={} -- rarity names this run put into the game's table, taken out again by stop()
	local SLOTS={Knife='SkinKnife',Gun='SkinGun'}
	-- A menu value is 'Real', a skin key, or a display name (older saved configs hold names).
	local function skinKey(kind,label)
		local e=byKey[label]or byName[kind..'|'..tostring(label):lower()]
		return e and e.t==kind and e.key or nil
	end
	local function use(kind,label)
		local state=self.state;if not state or not state.ready then return end
		local key=skinKey(kind,label)
		if label~='Real'and label~=''and not key then h:notify(tostring(label)..' is not a '..kind..' skin')end
		if key then if state.equipped(kind)~=key then state.equip(key)end
		elseif state.equipped(kind)~=state.realName[kind] then state.resetSlot(kind)end
	end
	local function start()
		if self.state then return end
		local state=WeaponSkins.install({
			environment=environment,connect=function(signal,callback)return signal:Connect(callback)end,
			player=h.me,players=h.Players,workspace=h.world,runService=h.RunService,collection=game:GetService('CollectionService'),
			http=h.HttpService,insertService=game:GetService('InsertService'),storage=h.ReplicatedStorage,isAlive=function()return not h.dead end,skinDb=skinDb,
		})
		self.state=state
		-- Checked on the live client: GetObjects returns nothing for Enma and Dragon Lore (3 retries each), so say so instead of showing nothing.
		state.onMissing=function(asset)
			for _,spec in ipairs(CUSTOM_SKINS)do
				if spec.asset==asset then h:fail('Skins',spec.nm..' cannot be shown: the game returns no model for its asset')end
			end
		end
		task.spawn(function()
			for _=1,300 do if state.ready or self.state~=state or h.dead then break end;task.wait(.1)end
			if self.state~=state then return end
			if not state.ready then h:fail('Skins',state.lastError or'the game modules did not load');return end
			applyRarities()
			state.setKnifeBelt(h.values.SkinBelt)
			for kind,setting in pairs(SLOTS)do use(kind,h.values[setting])end
		end)
	end
	local function stop()
		local state=self.state;if not state then return end
		self.state=nil
		if state.ready then state.resetSlot('Knife');state.resetSlot('Gun')end
		if state.sync and type(state.sync.Rarities)=='table'then for _,name in ipairs(addedRarities)do state.sync.Rarities[name]=nil end end
		addedRarities={}
		state.destroy()
	end
	-- Custom rarities: written into the game's own rarity and weapon tables while the changer runs, so a held tool reports them.
	local function hex(c)return string.format('#%02x%02x%02x',math.floor(c.R*255+.5),math.floor(c.G*255+.5),math.floor(c.B*255+.5))end
	function self.setRarity(key,name,color)
		local state=self.state;if not state or not state.ready or not state.sync then return end
		local item=state.sync.Weapons[key];if not item then return end
		item.Rarity=name
		if type(state.sync.Rarities)=='table'and not state.sync.Rarities[name]then
			state.sync.Rarities[name]={Name=name,Hex=hex(color),Sort=60,Color={r=math.floor(color.R*255+.5),g=math.floor(color.G*255+.5),b=math.floor(color.B*255+.5)}}
			addedRarities[#addedRarities+1]=name
		end
	end
	applyRarities=function()
		if not self.rarityProvider then return end
		for _,spec in ipairs(CUSTOM_SKINS)do local name,color=self.rarityProvider(spec.key);if name then self.setRarity(spec.key,name,color)end end
	end
	h.setters.SkinChanger=function(on)if on then start()else stop()end;return true end
	h.setters.SkinKnife=function(label)use('Knife',label);return true end
	h.setters.SkinGun=function(label)use('Gun',label);return true end
	h.setters.SkinBelt=function(on)if self.state and self.state.ready then self.state.setKnifeBelt(on)end;return true end
	function self.reset()h:set('SkinKnife','Real');h:set('SkinGun','Real')end
	h.cleanups[#h.cleanups+1]=stop
	return self
end

return SkinChanger
