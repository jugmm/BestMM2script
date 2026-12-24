-- The settings search: a bar that fades in when the mouse is near the bottom of the menu window and fades out again when it leaves.
-- Typing lists the matching options above the bar; picking one (click, or Enter for the first) opens the tab it is on.
-- While the pointer is over the bar or its list the menu ignores clicks (getgenv().MM2_UI_BLOCK), so nothing underneath is pressed.
local SearchBar={}
local WIDTH,BAR_H,ROW_H,MAX_ROWS=460,44,34,8
local ZONE=90 -- px above the window's bottom edge that wake the bar
local FONT,FONT_BOLD=Enum.Font.GothamMedium,Enum.Font.GothamBold

function SearchBar.new(h)
 local self={}
 local UIS=h.UserInputService
 local gui=h.scope:own(Instance.new('ScreenGui'));gui.Name='MM2HubSearch';gui.ResetOnSpawn=false;gui.IgnoreGuiInset=true
 gui.DisplayOrder=3000000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
 gui.Parent=(gethui and gethui())or game:GetService('CoreGui')

 local group=Instance.new('CanvasGroup');group.Name='Group';group.AnchorPoint=Vector2.new(.5,1);group.BackgroundTransparency=1
 group.Size=UDim2.fromOffset(WIDTH,BAR_H+ROW_H*MAX_ROWS+22);group.GroupTransparency=1;group.Visible=false;group.Parent=gui

 local function round(frame,radius)local c=Instance.new('UICorner');c.CornerRadius=UDim.new(0,radius);c.Parent=frame;return c end
 local function stroke(frame,thickness)local s=Instance.new('UIStroke');s.Thickness=thickness;s.ApplyStrokeMode=Enum.ApplyStrokeMode.Border;s.Parent=frame;return s end
 local function label(parent,text,size,font,align)
  local l=Instance.new('TextLabel');l.BackgroundTransparency=1;l.Text=text;l.TextSize=size;l.Font=font;l.TextXAlignment=align or Enum.TextXAlignment.Left
  l.TextTruncate=Enum.TextTruncate.AtEnd;l.Parent=parent;return l
 end

 -- the bar
 local bar=Instance.new('Frame');bar.AnchorPoint=Vector2.new(0,1);bar.Position=UDim2.new(0,0,1,0);bar.Size=UDim2.new(1,0,0,BAR_H);bar.BorderSizePixel=0;bar.Parent=group
 round(bar,12);local barStroke=stroke(bar,1.5)
 local lens=Instance.new('Frame');lens.Size=UDim2.fromOffset(14,14);lens.Position=UDim2.fromOffset(16,12);lens.BackgroundTransparency=1;lens.Parent=bar
 round(lens,7);local lensStroke=stroke(lens,2)
 local handle=Instance.new('Frame');handle.Size=UDim2.fromOffset(2,7);handle.Position=UDim2.fromOffset(28,25);handle.Rotation=-45;handle.BorderSizePixel=0;handle.Parent=bar
 local box=Instance.new('TextBox');box.BackgroundTransparency=1;box.Position=UDim2.fromOffset(46,0);box.Size=UDim2.new(1,-110,1,0);box.Font=FONT;box.TextSize=16
 box.TextXAlignment=Enum.TextXAlignment.Left;box.ClearTextOnFocus=false;box.PlaceholderText='Search settings...';box.Text='';box.Parent=bar
 local count=label(bar,'',13,FONT,Enum.TextXAlignment.Right);count.Position=UDim2.new(1,-62,0,0);count.Size=UDim2.fromOffset(48,BAR_H)

 -- the results list, above the bar
 local list=Instance.new('Frame');list.AnchorPoint=Vector2.new(0,1);list.Position=UDim2.new(0,0,1,-(BAR_H+8));list.Size=UDim2.new(1,0,0,0);list.BorderSizePixel=0
 list.ClipsDescendants=true;list.Visible=false;list.Parent=group
 round(list,12);local listStroke=stroke(list,1.5)
 local rows,results={},{}
 for i=1,MAX_ROWS do
  local b=Instance.new('TextButton');b.AutoButtonColor=false;b.Text='';b.BackgroundTransparency=1;b.BorderSizePixel=0
  b.Position=UDim2.fromOffset(5,5+(i-1)*ROW_H);b.Size=UDim2.new(1,-10,0,ROW_H-2);b.Visible=false;b.Parent=list;round(b,8)
  local chip=label(b,'',12,FONT_BOLD);chip.Position=UDim2.fromOffset(12,0);chip.Size=UDim2.fromOffset(74,ROW_H-2)
  local name=label(b,'',15,FONT);name.Position=UDim2.fromOffset(92,0);name.Size=UDim2.new(1,-250,1,0)
  local where=label(b,'',13,FONT,Enum.TextXAlignment.Right);where.Position=UDim2.new(1,-150,0,0);where.Size=UDim2.new(0,138,1,0)
  rows[i]={button=b,chip=chip,name=name,where=where}
  b.MouseEnter:Connect(function()b.BackgroundTransparency=.82 end)
  b.MouseLeave:Connect(function()b.BackgroundTransparency=1 end)
  b.MouseButton1Click:Connect(function()self:choose(results[i])end)
 end

 local theme
 local function restyle()
  theme=h.themeColors and h.themeColors()
  if not theme then return end
  local a=theme.accent;local accent=Color3.fromRGB(a[1],a[2],a[3])
  bar.BackgroundColor3=theme.panelDeep;list.BackgroundColor3=theme.panelDeep
  barStroke.Color=accent;listStroke.Color=accent;listStroke.Transparency=.45;lensStroke.Color=accent;handle.BackgroundColor3=accent
  box.TextColor3=theme.textBright;box.PlaceholderColor3=theme.textDim;count.TextColor3=theme.textDim
  for _,r in ipairs(rows)do r.button.BackgroundColor3=accent;r.chip.TextColor3=accent;r.name.TextColor3=theme.textBright;r.where.TextColor3=theme.textDim end
 end

 local function refresh()
  results=h.search and h.search.find(box.Text,MAX_ROWS)or{}
  local n=#results
  list.Visible=n>0;list.Size=UDim2.new(1,0,0,n>0 and n*ROW_H+10 or 0)
  for i,r in ipairs(rows)do
   local row=results[i];r.button.Visible=row~=nil
   if row then r.chip.Text=row.tab:upper();r.name.Text=row.label;r.where.Text=row.group end
  end
  count.Text=#box.Text>=2 and(n==0 and'none'or n>=MAX_ROWS and MAX_ROWS..'+'or tostring(n))or''
 end
 function self:choose(row)
  if not row then return end
  if h.openTab and h.openTab(row.tab)then h:notify('Opened '..row.tab..': '..row.group)else h:notify(row.tab..' > '..row.group..' > '..row.label)end
  box.Text='';box:ReleaseFocus()
 end
 box:GetPropertyChangedSignal('Text'):Connect(refresh)
 box.FocusLost:Connect(function(enter)if enter then self:choose(results[1])end end)

 local fade,restyled=1,0
 local function update(dt)
  local menu=h.menuState and h.menuState()
  local open=menu and menu.open==true
  local mouse=self.mouseOverride or UIS:GetMouseLocation() -- the override is for tests
  local want,over=false,false
  if open then
   local cx,bottom=menu.x+menu.w/2,menu.y+menu.h-14
   local inZone=mouse.X>=menu.x and mouse.X<=menu.x+menu.w and mouse.Y>=menu.y+menu.h-ZONE and mouse.Y<=menu.y+menu.h+30
   -- the bar and the open list, in the same screen space as the mouse
   local top=bottom-BAR_H-(list.Visible and list.Size.Y.Offset+8 or 0)
   over=fade<.9 and mouse.X>=cx-WIDTH/2 and mouse.X<=cx+WIDTH/2 and mouse.Y>=top and mouse.Y<=bottom
   want=inZone or over or box:IsFocused()
   group.Position=UDim2.fromOffset(cx,bottom+fade*10)
  elseif box:IsFocused()then box:ReleaseFocus()end
  fade=fade+((want and 0 or 1)-fade)*(1-math.exp(-dt*(want and 16 or 9)))
  if fade>.995 then fade=1 end
  group.GroupTransparency=fade;group.Visible=fade<1
  getgenv().MM2_UI_BLOCK=over or nil
  restyled-=dt;if restyled<=0 then restyled=.5;restyle()end
 end
 h.scope:connect(h.RunService.RenderStepped,function(dt)
  local ok,err=pcall(update,dt);if not ok then h:fail('Search bar',tostring(err))end
 end)
 h.cleanups[#h.cleanups+1]=function()getgenv().MM2_UI_BLOCK=nil end
 restyle()
 h.searchBar=self
 return self
end
return SearchBar
