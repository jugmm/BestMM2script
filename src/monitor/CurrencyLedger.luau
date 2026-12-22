--!strict
-- Cumulative local bag receipts and HUD reconciliation share one round high-water mark.
local Ledger={}
Ledger.__index=Ledger
local kinds={Coin=true,SnowToken=true}
local function amount(n: any): boolean
    return type(n)=="number" and n==n and n>=0 and n<=1000000000 and n%1==0
end
function Ledger.parse(text: any): number?
    if type(text)~="string" or #text>32 then return nil end
    local trimmed=string.match(text :: string,"^%s*(.-)%s*$") or ""
    if string.find(trimmed,",",1,true) then
        local groups=string.split(trimmed,",")
        if #groups[1]<1 or #groups[1]>3 then return nil end
        for i,group in ipairs(groups) do
            if not string.match(group,"^%d+$") or (i>1 and #group~=3) then return nil end
        end
    end
    local cleaned=string.gsub(trimmed,",", "")
    local digits=string.match(cleaned,"^%d+$")
    local n=digits and tonumber(digits)
    return amount(n) and n or nil
end
local function row(): any
    return {value=0,high=0,initialized=false,authoritative=false,armed=false,active=nil,limit=nil,lastHud=nil,source="baseline"}
end
function Ledger.new(stats: any,clock: any): any
    stats.verifiedGains=stats.verifiedGains or {Coin=0,SnowToken=0}
    return setmetatable({stats=stats,clock=clock,rows={Coin=row(),SnowToken=row()},round=0,
        receipts=0,hudGains=0,duplicates=0,rejected=0,disagreements=0,destroyed=false},Ledger)
end
function Ledger._credit(self: any,kind: string,n: number,source: string): number
    local r=self.rows[kind]
    local gain=math.max(0,n-r.high)
    r.high=math.max(r.high,n)
    r.value=n
    r.source=source
    if gain>0 then
        self.stats[kind]=(self.stats[kind] or 0)+gain
        self.stats.verifiedGains[kind]=(self.stats.verifiedGains[kind] or 0)+gain
        if self.stats.cycleGain then self.stats.cycleGain[kind]=(self.stats.cycleGain[kind] or 0)+gain end
    end
    return gain
end
function Ledger.startRound(self: any)
    if self.destroyed then return end
    self.round+=1
    for kind,old in pairs(self.rows :: {[string]: any}) do
        local nextRow=row()
        nextRow.initialized=true
        nextRow.armed=true
        nextRow.lastHud=old.lastHud
        self.rows[kind]=nextRow
    end
end
function Ledger.started(self: any,info: any)
    if self.destroyed or type(info)~="table" then return end
    for kind,r in pairs(self.rows :: {[string]: any}) do
        local config=info[kind]
        r.active=type(config)=="table"
        if r.active and amount(config.CollectionLimit) and config.CollectionLimit>0 then r.limit=config.CollectionLimit end
    end
end
function Ledger.receipt(self: any,kind: any,n: any,limit: any): number
    if self.destroyed or not kinds[kind] or not amount(n) or (amount(limit) and n>limit) then
        self.rejected+=1
        return 0
    end
    local r=self.rows[kind]
    if not r.initialized then r.high=n; r.value=n; r.initialized=true end
    if amount(limit) and limit>0 then r.limit=limit end
    if r.limit and n>r.limit then self.rejected+=1; return 0 end
    r.authoritative=true
    r.armed=false
    r.active=true
    r.lastReceipt=self.clock()
    self.receipts+=1
    if n<=r.high then self.duplicates+=1 end
    -- Lower/out-of-order values never reduce the high-water mark or add a second gain.
    if n<r.value then return 0 end
    return self:_credit(kind,n,"server cumulative")
end
function Ledger.hud(self: any,kind: string,text: any,visible: boolean): number
    if self.destroyed or not kinds[kind] then return 0 end
    local n=Ledger.parse(text)
    if n==nil then self.rejected+=1; return 0 end
    local r=self.rows[kind]
    if not r.initialized then
        r.high=n; r.value=n; r.lastHud=n; r.initialized=true
        return 0
    end
    if r.authoritative then
        if n~=r.value and n~=r.lastHud and self.clock()-(r.lastReceipt or 0)>1 then self.disagreements+=1 end
        r.lastHud=n
        return 0
    end
    if r.armed then
        if n==0 or (r.lastHud~=nil and n<r.lastHud) or r.lastHud==0 then r.armed=false
        else r.lastHud=n; return 0 end
    end
    r.lastHud=n
    if not visible or r.active==false or (r.limit and n>r.limit) then return 0 end
    -- A HUD reset alone is insufficient to declare a new round and replay its gains.
    if n<r.high then return 0 end
    local gain=self:_credit(kind,n,"HUD cumulative")
    self.hudGains+=gain
    return gain
end
function Ledger.current(self: any,kind: string): number?
    local r=self.rows[kind]
    return r and r.initialized and r.value or nil
end
function Ledger.export(self: any): any
    local rows={}
    for kind,r in pairs(self.rows :: {[string]: any}) do rows[kind]=table.clone(r) end
    return {round=self.round,rows=rows}
end
function Ledger.restore(self: any,data: any)
    if type(data)~="table" or type(data.rows)~="table" then return end
    for kind,r in pairs(data.rows :: {[string]: any}) do
        if kinds[kind] and type(r)=="table" and amount(r.high) and amount(r.value) and r.value<=r.high then
            self.rows[kind]=table.clone(r)
        end
    end
    self.round=type(data.round)=="number" and data.round or 0
end
function Ledger.snapshot(self: any): any
    return {round=self.round,rows=self:export().rows,receipts=self.receipts,hudGains=self.hudGains,
        duplicates=self.duplicates,rejected=self.rejected,disagreements=self.disagreements}
end
function Ledger.Destroy(self: any)
    self.destroyed=true
end
Ledger.validAmount=amount
return Ledger
