local Boxes={}
local STANDARD={Coins=true,Key=true,Gems=true}
-- Currencies a box accepts, event currencies first, then Coins, Gems, Key. Whatever the box lists is accepted,
-- so a new event never needs a code change.
function Boxes.rank(price)
 local names={}
 for name,cost in pairs(price)do if type(name)=='string'and type(cost)=='number'and cost>=0 then names[#names+1]=name end end
 table.sort(names,function(a,b)
  local sa,sb=STANDARD[a]==true,STANDARD[b]==true
  if sa~=sb then return not sa end
  return a<b
 end)
 return names
end
function Boxes.new(h)
 local self={items={},busy=false,nextOpen=0,opened=0,status='Off',lastDrop='-',catalogAt=0}
 local function load(parent,name)
  local object=parent and parent:FindFirstChild(name);if not object then return nil end
  local ok,value=pcall(require,object);return ok and type(value)=='table'and value or nil
 end
 function self:refresh()
  self.database=self.database or load(h.ReplicatedStorage:FindFirstChild('Database'),'Sync')
  self.profile=self.profile or load(h.ReplicatedStorage:FindFirstChild('Modules'),'ProfileData')
  local db=self.database;if not db then return end
  local items={}
  local function add(id,item)
   if type(id)~='string'or type(item)~='table'or type(item.Price)~='table'or item.Price.Robux~=nil or not next(item.Price)then return end
   local description=db.MysteryBox and db.MysteryBox[id];if not description then return end
   items[#items+1]={id=id,name=tostring(description.ItemName or description.Name or id),price=item.Price,order=tonumber(item.LayoutOrder)or 999}
  end
  for id,item in pairs(db.NewShop or{})do if type(item)=='table'and item.Type=='MysteryBox'then add(id,item)end end
  if #items==0 then for id,item in pairs(db.Shop and db.Shop.Weapons or{})do add(id,item)end end
  table.sort(items,function(a,b)if a.order==b.order then return a.name<b.name end;return a.order<b.order end)
  self.items=items
  local values={'Select a box'};self.display={}
  for _,item in ipairs(items)do values[#values+1]=item.id;self.display[item.id]=item.name end
  h.catalog.byKey.BoxID.values=values
  -- Pay With lists every currency any shown box accepts.
  local pay,seen={'Auto'},{}
  for _,item in ipairs(items)do for _,name in ipairs(Boxes.rank(item.price))do if not seen[name]then seen[name]=true;pay[#pay+1]=name end end end
  h.catalog.byKey.BoxCurrency.values=pay
 end
 function self:balance(currency)
  local p=self.profile;if not p then return 0 end
  local value=p[currency]
  if type(value)~='number'then value=p.Materials and p.Materials.Owned and p.Materials.Owned[currency]end
  if type(value)~='number'then value=p.Weapons and p.Weapons.Owned and p.Weapons.Owned[currency]end
  return type(value)=='number'and value or 0
 end
 function self:request()
  if self.busy or h.dead or os.clock()<self.nextOpen then return end
  local item;for _,candidate in ipairs(self.items)do if candidate.id==h.values.BoxID then item=candidate;break end end
  if not item then self.status='Select an available box';return end
  local currency
  for _,name in ipairs(Boxes.rank(item.price))do
   if (h.values.BoxCurrency=='Auto'or h.values.BoxCurrency==name)and self:balance(name)>=item.price[name]then currency=name;break end
  end
  if not currency then self.status='Insufficient selected currency';return end
  local remotes=h.ReplicatedStorage:FindFirstChild('Remotes');local shop=remotes and remotes:FindFirstChild('Shop');local remote=shop and shop:FindFirstChild('OpenCrate')
  if not remote or not remote:IsA('RemoteFunction')then self.status='OpenCrate unavailable';return end
  self.busy=true;self.status='Opening';self.nextOpen=os.clock()+h.values.BoxDelay
  task.spawn(function()
   local ok,reward=pcall(remote.InvokeServer,remote,item.id,'MysteryBox',currency)
   self.busy=false;if h.dead then return end
   if not ok or not reward then self.status='Server rejected the open';self.nextOpen=os.clock()+math.max(2,h.values.BoxDelay);return end
   self.opened+=1;local weapon=self.database.Weapons and self.database.Weapons[reward]
   self.lastDrop=tostring(weapon and(weapon.ItemName or weapon.Name)or reward);self.status='Opened'
   if h.values.BoxAnimation then local event=shop:FindFirstChild('BoxController');if event and event:IsA('BindableEvent')then event:Fire({{MysteryBoxId=item.id,RewardedItemId=reward}})end end
  end)
 end
 h.setters.AutoBox=function(value)
  if not value then return true end
  if h.values.BoxID=='Select a box'then return false,'Select an available box before enabling Auto Open'end
  return true
 end
 function self:step(now)
  if now>=self.catalogAt then self.catalogAt=now+10;self:refresh()end
  if h.values.AutoBox then self:request()end
 end
 self:refresh();return self
end
return Boxes
