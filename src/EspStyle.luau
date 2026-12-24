-- Per-role, per-element ESP style overrides, the pure layout that places every element from one screen box, and local preset files.
-- Nothing here touches the game: layout() and validate() are plain functions of their arguments, so the preview panel and the real ESP
-- run the same code and a layout can be tested without a client.
local Style={}

Style.ROLES={'Innocent','Sheriff','Murderer','Hero','No Role','Local'}
Style.ELEMENTS={'box','name','role','distance','weapon','health','healthBar','skeleton','tracer','arrow','chams'}
Style.TEXT={'name','role','distance','weapon','health'}
Style.SLOTS={'Above','Below','Left','Right','Anchor'}
Style.ANCHORS={'TopLeft','TopCenter','TopRight','Left','Center','Right','BottomLeft','BottomCenter','BottomRight'}
Style.BOX_STYLES={'Corners','Full','Rounded','Gradient'}
Style.FONTS={'UI','System','Plex','Monospace'}
-- Stack order and slot of each text element when nothing is set: role against the box, name above it, distance and weapon below.
Style.DEFAULT_LAYOUT={role={slot='Above',order=1},name={slot='Above',order=2},distance={slot='Below',order=1},weapon={slot='Below',order=2},health={slot='Left',order=1}}

-- name -> {type, min, max} (numbers), or a set of allowed strings
local C,B,N,S='color','bool','num','str'
Style.PROPS={
 show={B},color={C},color2={C},transparency={N,0,1},outline={B},outlineColor={C},outlineTransparency={N,0,1},thickness={N,.5,8},outlineThickness={N,1,10},
 fill={B},fillTransparency={N,0,1},boxStyle={S,Style.BOX_STYLES},segments={N,2,12},cornerLength={N,.05,.5},
 font={N,0,3},size={N,8,32},shadow={B},shadowColor={C},shadowTransparency={N,0,1},shadowOffset={N,0,6},
 bg={B},bgColor={C},bgTransparency={N,0,1},bgPad={N,0,12},
 slot={S,Style.SLOTS},order={N,1,9},anchor={S,Style.ANCHORS},dx={N,-400,400},dy={N,-400,400},
}

local function validProp(name,value)
 local spec=Style.PROPS[name];if not spec then return false,'unknown setting '..tostring(name)end
 local kind=spec[1]
 if kind==C then
  if type(value)=='table'then
   for i=1,3 do if type(value[i])~='number'or value[i]<0 or value[i]>255 then return false,name..' has a bad color'end end;return true
  end
  return typeof(value)=='Color3'
 end
 if kind==B then return type(value)=='boolean'or false,name..' must be on or off'end
 if kind==N then return(type(value)=='number'and value==value and value>=spec[2]and value<=spec[3])or false,name..' must be between '..spec[2]..' and '..spec[3]end
 if kind==S then return(type(value)=='string'and table.find(spec[2],value)~=nil)or false,name..' must be one of '..table.concat(spec[2],', ')end
 return false,'unknown type'
end

-- Pure. A saved preset is {version=1,kind='esp',roles={[role]={[element]={[prop]=value}}}}. Rejects the whole file at the first problem
-- instead of applying a half-config, and says which part was wrong.
function Style.validate(data)
 if type(data)~='table'then return false,'not a table'end
 if data.version~=1 then return false,'unsupported version '..tostring(data.version)end
 if data.kind~='esp'then return false,'this is not an ESP preset (kind '..tostring(data.kind)..')'end
 if type(data.roles)~='table'then return false,'roles are missing'end
 for role,elements in pairs(data.roles)do
  if not table.find(Style.ROLES,role)then return false,'unknown role '..tostring(role)end
  if type(elements)~='table'then return false,role..' is not a table'end
  for element,props in pairs(elements)do
   if not table.find(Style.ELEMENTS,element)then return false,'unknown element '..tostring(element)..' in '..role end
   if type(props)~='table'then return false,role..'.'..element..' is not a table'end
   for name,value in pairs(props)do
    local ok,why=validProp(name,value)
    if not ok then return false,role..'.'..element..': '..tostring(why or name..' is out of range')end
   end
  end
 end
 return true
end

local function toColor(v)if typeof(v)=='Color3'then return v end;return Color3.fromRGB(v[1],v[2],v[3])end
local function fromColor(c)return {math.floor(c.R*255+.5),math.floor(c.G*255+.5),math.floor(c.B*255+.5)}end

local FOLDER,PRESETS,CURRENT='MM2Hub','MM2Hub/esp_presets','MM2Hub/esp_style.json'

function Style.new(h)
 local self={data={},listeners={}}
 local function ensure(role,element)
  local r=self.data[role];if not r then r={};self.data[role]=r end
  local e=r[element];if not e then e={};r[element]=e end;return e
 end
 -- Hero shares the Sheriff look unless it has its own.
 function self:get(role,element,name)
  local r=self.data[role];local e=r and r[element];local v=e and e[name]
  if v==nil and role=='Hero'then return self:get('Sheriff',element,name)end
  return v
 end
 function self:set(role,element,name,value)
  local ok,why=validProp(name,value);if not ok then return false,why end
  if typeof(value)=='table'then value=toColor(value)end
  for _,r in ipairs(role=='All'and Style.ROLES or{role})do ensure(r,element)[name]=value end
  self:changed();return true
 end
 function self:clear(role,element,name)
  for _,r in ipairs(role=='All'and Style.ROLES or{role})do
   local rr=self.data[r];local e=rr and rr[element]
   if e then if name then e[name]=nil else rr[element]=nil end end
  end
  self:changed()
 end
 function self:clearRole(role)for _,r in ipairs(role=='All'and Style.ROLES or{role})do self.data[r]=nil end;self:changed()end
 function self:serialize()
  local roles={}
  for role,elements in pairs(self.data)do
   for element,props in pairs(elements)do
    for name,value in pairs(props)do
     roles[role]=roles[role]or{};roles[role][element]=roles[role][element]or{}
     roles[role][element][name]=typeof(value)=='Color3'and fromColor(value)or value
    end
   end
  end
  return {version=1,kind='esp',roles=roles}
 end
 function self:apply(data)
  local ok,why=Style.validate(data);if not ok then return false,why end
  local fresh={}
  for role,elements in pairs(data.roles)do
   fresh[role]={}
   for element,props in pairs(elements)do
    fresh[role][element]={}
    for name,value in pairs(props)do fresh[role][element][name]=Style.PROPS[name][1]==C and toColor(value)or value end
   end
  end
  self.data=fresh;self:changed();return true
 end
 function self:changed()
  self.dirty=true
  if not self.saveQueued then
   self.saveQueued=true
   task.delay(1,function()self.saveQueued=false;if not h.dead then self:saveCurrent()end end)
  end
  for _,fn in ipairs(self.listeners)do pcall(fn)end
 end
 local function ensureFolder(path)
  if makefolder and isfolder and not isfolder(path)then pcall(makefolder,path)end
 end
 function self:saveCurrent()
  if not writefile then return end
  ensureFolder(FOLDER)
  pcall(writefile,CURRENT,h.HttpService:JSONEncode(self:serialize()))
 end
 local function path(name)return PRESETS..'/'..name:gsub('[^%w%s_%-]',''):gsub('^%s+',''):gsub('%s+$','')..'.json'end
 function self:savePreset(name)
  if not writefile or not name or name:gsub('[^%w]','')==''then return false,'Type a preset name first'end
  ensureFolder(FOLDER);ensureFolder(PRESETS)
  local ok,err=pcall(writefile,path(name),h.HttpService:JSONEncode(self:serialize()))
  return ok,ok and'Saved '..name or tostring(err)
 end
 function self:loadPreset(name)
  if not readfile or not isfile then return false,'This executor has no file access'end
  local file=path(name or'');if not isfile(file)then return false,'No preset called '..tostring(name)end
  local ok,body=pcall(readfile,file);if not ok then return false,tostring(body)end
  local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if not parsed then return false,'That file is not valid JSON'end
  local applied,why=self:apply(data);return applied,applied and'Loaded '..name or'Preset rejected: '..tostring(why)
 end
 function self:deletePreset(name)
  local file=path(name or'');if delfile and isfile and isfile(file)then pcall(delfile,file);return true,'Deleted '..name end
  return false,'No preset called '..tostring(name)
 end
 function self:listPresets()
  local out={}
  if listfiles and isfolder and isfolder(PRESETS)then
   local ok,files=pcall(listfiles,PRESETS)
   if ok then for _,f in ipairs(files)do local n=tostring(f):match('([^/\\]+)%.json$');if n then out[#out+1]=n end end end
  end
  table.sort(out);return out
 end
 -- Last session's style comes back on its own.
 if readfile and isfile and isfile(CURRENT)then
  local ok,body=pcall(readfile,CURRENT)
  if ok then local parsed,data=pcall(h.HttpService.JSONDecode,h.HttpService,body);if parsed then self:apply(data);self.dirty=false end end
 end
 return self
end

-- Pure. Where each point of a box is, as fractions of its size.
local ANCHOR={TopLeft={0,0},TopCenter={.5,0},TopRight={1,0},Left={0,.5},Center={.5,.5},Right={1,.5},BottomLeft={0,1},BottomCenter={.5,1},BottomRight={1,1}}
Style.ANCHOR_FRACTION=ANCHOR
-- The point of the element that touches the anchor: the far side from it, so an element anchored to a side lies outside the box. A center
-- axis stays centered.
function Style.OPPOSITE(fr)
 return fr[1]==.5 and .5 or 1-fr[1],fr[2]==.5 and .5 or 1-fr[2]
end

-- Pure. box={x,y,w,h}; items=array of {id,w,h,slot,order,anchor,dx,dy}; opts={gapAbove,gapBelow,gapSide}.
-- Returns {[id]={x,y,w,h}} (top-left rects). Stacks hold their items next to the box: Above grows upward, Below and Left/Right grow
-- downward; an item that is not in the list takes no room, so the stack closes up. An item with slot 'Anchor' sits on the box's anchor
-- point plus (dx,dy), with the element's opposite edge on that spot (so 'Right' lies outside the box), so dragging an element in the preview only changes anchor and offset.
function Style.layout(box,items,opts)
 opts=opts or{};local out={}
 local stacks={Above={},Below={},Left={},Right={}}
 for _,item in ipairs(items)do
  local fr=item.slot=='Anchor'and ANCHOR[item.anchor or'TopCenter']
  if fr then
   local ox,oy=Style.OPPOSITE(fr)
   out[item.id]={x=box.x+box.w*fr[1]+(item.dx or 0)-item.w*ox,y=box.y+box.h*fr[2]+(item.dy or 0)-item.h*oy,w=item.w,h=item.h}
  else local stack=stacks[item.slot]or stacks.Above;stack[#stack+1]=item end
 end
 for _,stack in pairs(stacks)do table.sort(stack,function(a,b)if(a.order or 5)~=(b.order or 5)then return(a.order or 5)<(b.order or 5)end;return a.id<b.id end)end
 local gapA,gapB,gapS=opts.gapAbove or 2,opts.gapBelow or 2,opts.gapSide or 3
 local cursor=box.y-gapA
 for _,item in ipairs(stacks.Above)do
  cursor-=item.h;out[item.id]={x=box.x+box.w/2-item.w/2,y=cursor,w=item.w,h=item.h};cursor-=gapA
 end
 cursor=box.y+box.h+gapB
 for _,item in ipairs(stacks.Below)do
  out[item.id]={x=box.x+box.w/2-item.w/2,y=cursor,w=item.w,h=item.h};cursor+=item.h+gapB
 end
 cursor=box.y
 for _,item in ipairs(stacks.Left)do
  out[item.id]={x=box.x-gapS-item.w-(opts.leftInset or 0),y=cursor,w=item.w,h=item.h};cursor+=item.h+gapS
 end
 cursor=box.y
 for _,item in ipairs(stacks.Right)do
  out[item.id]={x=box.x+box.w+gapS+(opts.rightInset or 0),y=cursor,w=item.w,h=item.h};cursor+=item.h+gapS
 end
 return out
end

-- Pure. The anchor of the box that is closest to the center of a rect, and the (dx,dy) that makes layout() put the rect exactly there.
-- Dragging an element in the preview calls this, so what is saved is what layout() reproduces.
function Style.anchorFor(box,rect)
 local best,bestD,bdx,bdy
 for name,fr in pairs(ANCHOR)do
  local ox,oy=Style.OPPOSITE(fr)
  local dx=rect.x-(box.x+box.w*fr[1]-rect.w*ox);local dy=rect.y-(box.y+box.h*fr[2]-rect.h*oy)
  local d=dx*dx+dy*dy
  if not bestD or d<bestD then best,bestD,bdx,bdy=name,d,dx,dy end
 end
 return best,bdx,bdy
end

-- Pure. Pushes overlapping rects (arrays of {x,y,w,h}) apart downward, in the order given (nearest target first, so far ones move).
function Style.separate(rects)
 for i=2,#rects do
  local r=rects[i]
  for j=1,i-1 do
   local o=rects[j]
   if r.x<o.x+o.w and o.x<r.x+r.w and r.y<o.y+o.h and o.y<r.y+r.h then r.y=o.y+o.h+1 end
  end
 end
 return rects
end

Style.toColor,Style.fromColor=toColor,fromColor
return Style
