-- Settings search: matches every option whose name, group, tab or key contains all the typed words. The fade-in bar (SearchBar) uses it.
local Search={}

function Search.new(h)
 local self={}
 function self.find(query,limit)
  local words={}
  for word in tostring(query or''):lower():gmatch('%S+')do words[#words+1]=word end
  if #words==0 or #table.concat(words)<2 then return{}end
  local found={}
  for _,r in ipairs(h.catalog.rows)do
   if r.label and #found<(limit or 40)then
    local hay=(r.label..' '..r.group..' '..r.tab..' '..r.key):lower();local all=true
    for _,word in ipairs(words)do if not hay:find(word,1,true)then all=false;break end end
    if all then found[#found+1]=r end
   end
  end
  return found
 end
 h.search=self
 return self
end
return Search
