-- RGB animation for colour options. Pick any colour in the Settings > Color animation group, then give it Rainbow or Pulse
-- and a speed. An animated colour is written with h:set about 15 times a second, so everything that reads it (boxes, crosshair,
-- chams, weather...) follows with no change of its own. The colour you chose stays as the base and comes back when the animation
-- stops; picking a new colour while it animates makes that the new base. Animations are saved to MM2Hub/color_anim.json.
local ColorAnim={}
local FILE='MM2Hub/color_anim.json'
local RATE=1/15
local CYCLES=1.5 -- cycles per second at speed 100

-- same colour to within one 8-bit step: the menu and config round-trip colours through whole numbers
local function near(a,b)return math.abs(a.R-b.R)<.012 and math.abs(a.G-b.G)<.012 and math.abs(a.B-b.B)<.012 end

function ColorAnim.new(h)
 local self={anim={},written={},recent={}} -- recent: the last few colours written per key
 -- every colour row except the Style tab's editor controls, which stand for whichever element is selected there
 local keys,labels,seen={}, {'Pick a color'},{}
 for _,r in ipairs(h.catalog.rows)do
  if r.kind=='color'and not r.key:find('^Style')then
   local label=r.tab..': '..r.label;if seen[label]then label=r.tab..': '..r.group..' '..r.label end
   seen[label]=true;labels[#labels+1]=label;keys[label]=r.key
  end
 end
 h.catalog.byKey.AnimTarget.values=labels
 local loading=false
 local function selected()return keys[h.values.AnimTarget]end
 local function save()
  local out={};for key,a in pairs(self.anim)do out[key]={mode=a.mode,speed=a.speed}end
  pcall(function()
   if not writefile then return end
   if makefolder and isfolder and not isfolder('MM2Hub')then makefolder('MM2Hub')end
   writefile(FILE,h.HttpService:JSONEncode(out))
  end)
 end
 local ok,raw=pcall(function()return isfile and isfile(FILE)and readfile(FILE)end)
 if ok and type(raw)=='string'then
  local decoded,data=pcall(h.HttpService.JSONDecode,h.HttpService,raw)
  if decoded and type(data)=='table'then
   for key,a in pairs(data)do
    local row=h.catalog.byKey[key]
    if row and row.kind=='color'and type(a)=='table'and(a.mode=='Rainbow'or a.mode=='Pulse')and type(a.speed)=='number'then self.anim[key]={mode=a.mode,speed=math.clamp(a.speed,1,100)}end
   end
  end
 end
 -- show the chosen colour's animation in the controls, without writing it back
 function self:select()
  local key=selected();local a=key and self.anim[key]
  loading=true
  pcall(h.set,h,'AnimMode',a and a.mode or'Off');if a then pcall(h.set,h,'AnimSpeed',a.speed)end
  loading=false
 end
 local function stop(key)
  local a=self.anim[key];if not a then return end
  self.anim[key]=nil;self.written[key]=nil;self.recent[key]=nil
  if a.base then pcall(h.set,h,key,a.base)end
 end
 function self:stopAll()for key in pairs(self.anim)do stop(key)end;save();self:select();h:notify('Color animations stopped')end
 h.setters.AnimTarget=function()task.defer(function()if not h.dead then self:select()end end);return true end
 h.setters.AnimMode=function(value)
  if loading then return true end
  local key=selected()
  if not key then if value~='Off'then h:notify('Pick a color first')end;return true end
  if value=='Off'then stop(key)
  else local a=self.anim[key];if a then a.mode=value else self.anim[key]={mode=value,speed=h.values.AnimSpeed}end end
  save();return true
 end
 h.setters.AnimSpeed=function(value)
  if loading then return true end
  local key=selected();local a=key and self.anim[key];if a then a.speed=value;save()end
  return true
 end

 local accumulated=0
 h.scope:connect(h.RunService.Heartbeat,function(dt)
  accumulated+=dt;if accumulated<RATE then return end;accumulated=0
  local now=os.clock()
  for key,a in pairs(self.anim)do
   local current=h.values[key]
   -- A value that is none of the colours we wrote lately is a new pick, which becomes the base. (The menu hands our own colours
   -- back a moment late, so the last ten ticks count as ours too.)
   local recent=self.recent[key]
   if a.base==nil then a.base=current
   elseif recent then
    local ours=false;for _,c in ipairs(recent)do if near(current,c)then ours=true;break end end
    if not ours then a.base=current end
   end
   local phase=(now*a.speed/100*CYCLES)%1
   local color
   if a.mode=='Rainbow'then color=Color3.fromHSV(phase,1,1)
   else local f=.65+.35*math.sin(phase*2*math.pi);color=Color3.new(a.base.R*f,a.base.G*f,a.base.B*f)end
   h:set(key,color)
   self.written[key]=h.values[key] -- read back: the stored colour can be rounded
   local recent=self.recent[key];if not recent then recent={};self.recent[key]=recent end
   recent[#recent+1]=self.written[key];if #recent>10 then table.remove(recent,1)end
  end
 end)
 h.cleanups[#h.cleanups+1]=function()for key in pairs(self.anim)do stop(key)end end
 self:select()
 return self
end
return ColorAnim
