--!strict
-- Shared structural discovery: several event maps use Map instead of Base.
local Resolver={}
function Resolver.resolve(world: any): (any,any,any,number)
    local candidates: {any}={}
    for _,map in ipairs(world:GetChildren()) do
        if map.Name~="Lobby" and (map:IsA("Model") or map:IsA("Folder")) then
            local bin=map:FindFirstChild("CoinContainer")
            local spawns=map:FindFirstChild("Spawns") or map:FindFirstChild("SpawnPoints")
            local geometry=map:FindFirstChild("Base") or map:FindFirstChild("Map")
            if spawns or bin then
                table.insert(candidates,{map=map,geometry=geometry or map,bin=bin})
            end
        end
    end
    if #candidates~=1 then return nil,nil,nil,#candidates end
    local row=candidates[1]
    return row.map,row.geometry,row.bin,1
end
return Resolver
