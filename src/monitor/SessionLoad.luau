local function loadSession()
    if type(readfile)~="function" then return end
    local ok,data=pcall(function() return HttpService:JSONDecode(readfile(rateFile)) end)
    if not ok or type(data)~="table" then return end
    if type(data.saver)=="boolean" then stats.saver=data.saver end
    if not DetectorHelpers.finite(data.saved) or not DetectorHelpers.finite(data.start) then return end
    local age=os.time()-data.saved
    if age<0 or age>CONFIG.ResumeSeconds or data.start<0 or data.start>data.saved then return end
    stats.start=data.start
    stats.Coin=CurrencyLedger.validAmount(data.Coin) and data.Coin or 0
    stats.SnowToken=CurrencyLedger.validAmount(data.SnowToken) and data.SnowToken or 0
    stats.originalCap=DetectorHelpers.finite(data.originalCap) and math.max(0,data.originalCap) or nil
    stats.accountingVersion=2
    stats.verifiedSince=DetectorHelpers.finite(data.verifiedSince) and data.verifiedSince or os.time()
    stats.legacyBaseline=type(data.legacyBaseline)=="table" and data.legacyBaseline or
        (data.accountingVersion~=2 and {Coin=stats.Coin,SnowToken=stats.SnowToken} or nil)
    local verified=type(data.verifiedGains)=="table" and data.verifiedGains or {}
    stats.verifiedGains={Coin=CurrencyLedger.validAmount(verified.Coin) and verified.Coin or 0,
        SnowToken=CurrencyLedger.validAmount(verified.SnowToken) and verified.SnowToken or 0}
    if type(data.cycles)=="table" then
        local list={}
        for _,c in ipairs(data.cycles) do
            if type(c)=="table" and DetectorHelpers.finite(c.d) and c.d>0 and c.d<=86400
                and CurrencyLedger.validAmount(c.Coin) and CurrencyLedger.validAmount(c.SnowToken) then
                list[#list+1]={d=c.d,Coin=c.Coin,SnowToken=c.SnowToken}
                if #list>40 then table.remove(list,1) end
            end
        end
        stats.cycles=list
    end
    if DetectorHelpers.finite(data.cycleStart) and data.cycleStart>0 and data.cycleStart<=os.time() then
        stats.cycleStart=data.cycleStart
        local g=type(data.cycleGain)=="table" and data.cycleGain or {}
        stats.cycleGain={Coin=CurrencyLedger.validAmount(g.Coin) and g.Coin or 0,
            SnowToken=CurrencyLedger.validAmount(g.SnowToken) and g.SnowToken or 0}
    end
    if data.accountingVersion~=2 then
        -- Keep the old totals as a labeled baseline, but rebuild rate estimates from new complete cycles.
        stats.legacyRateCycles=stats.cycles
        stats.cycles={}
        stats.cycleStart=nil
        stats.cycleGain=nil
    end
end
