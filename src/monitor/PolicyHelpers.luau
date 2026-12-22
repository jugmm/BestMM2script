--!strict
local Helpers={}
function Helpers.finite(n: any): boolean return type(n)=="number" and n==n and math.abs(n)<math.huge end
function Helpers.parseOwn(body: any): {[number]: boolean}
    local ids: {[number]: boolean}={}
    if type(body)~="string" or #body>262144 then return ids end
    for line in (body.."\n"):gmatch("([^\n]*)\n") do
        local text=line:match("^%s*(%d+)%s*$")
        if text and #text<=16 then
            local id=tonumber(text)
            if id and Helpers.finite(id) and id>0 and id<9007199254740992 and id%1==0 then ids[id]=true end
        end
    end
    return ids
end
function Helpers.validJob(id: any): boolean
    if type(id)~="string" or #id~=36 then return false end
    local parts=string.split(id,"-")
    if #parts~=5 then return false end
    local lengths={8,4,4,4,12}
    for i,part in ipairs(parts) do if #part~=lengths[i] or not string.match(part,"^%x+$") then return false end end
    return true
end
function Helpers.skipRecord(row: any,now: number,universe: number,place: number): boolean
    return type(row)=="table" and row.v==2 and row.universe==universe and row.place==place and Helpers.validJob(row.job)
        and Helpers.finite(row.time) and Helpers.finite(row.expires) and row.time<=now+30 and row.expires>now and row.expires>row.time
        and row.expires-row.time<=86400 and (row.kind=="movement" or row.kind=="mix" or row.kind=="legacy")
end
function Helpers.samePreference(a: any,b: any): boolean
    return type(a)=="table" and type(b)=="table" and a.kind~="movement" and a.kind==b.kind and a.reason==b.reason
end
function Helpers.shadowAll(testMode: any,configDryRun: any,dryRunUntil: any,now: number): boolean
    return testMode==true or configDryRun==true or (type(dryRunUntil)=="number" and now<dryRunUntil)
end
return Helpers
