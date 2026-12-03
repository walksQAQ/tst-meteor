--=============================================================================
-- MeteorMiner.lua —— 基于 TST 激光陨星采矿场的自动坠星（血魔法陨星仪式）
--
-- 适用：GTNH 2.9.x + Twist Space Technology（激光陨星采矿场）+ 血魔法
-- 运行：OpenOS（OC 1.7.x），建议 Tier 2 以上电脑 + 两块屏幕拼一起
--
-- 它做的事：
--   1. 读宝珠里的灵魂网络 LP，够不够买下一颗陨星
--   2. 从祭品缓存箱里挑一个白名单祭品，塞进仪式投料口
--   3. 红石脉冲激活陨星仪式（血魔法仪式是一次性的，每颗都要重新激活）
--   4. 等陨星落地 —— TST 采矿机会自己发现陨星并开挖，不需要额外信号
--   5. 读采矿机状态，等它采完（回到「等待陨星」），然后循环
--
-- 数据来源与设计依据见 docs/research.md
--=============================================================================

local component = require("component")
local event = require("event")
local term = require("term")
local computer = require("computer")
local serialization = require("serialization")
local sides = require("sides")

local VERSION = "v0.1"
local CFG_PATH = "/home/MeteorMiner.cfg"
local DIAG_PATH = "/home/MeteorMiner-diag.txt"

--=============================================================================
-- 小工具
--=============================================================================
local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end

local function fmt(n)
    n = math.floor(tonumber(n) or 0)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
end

--- 大数字缩写：1.2M / 34.5K
local function compact(n)
    n = tonumber(n) or 0
    local abs = math.abs(n)
    if abs >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if abs >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if abs >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(math.floor(n))
end

local function now() return computer.uptime() end

local function clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    if m >= 60 then
        return string.format("%d:%02d:%02d", math.floor(m / 60), m % 60, s)
    end
    return string.format("%d:%02d", m, s)
end

local function exists(path)
    local ok, result = pcall(function()
        local f = io.open(path, "r")
        if f then f:close() return true end
        return false
    end)
    return ok and result
end

--=============================================================================
-- 文案
--=============================================================================
local DICT = {
    zh = {
        app         = "陨星自动开采",
        p_status    = "状态",
        p_miner     = "采矿机",
        p_lp        = "灵魂网络",
        p_offer     = "祭品",
        p_log       = "日志",
        p_ctrl      = "操作",
        st_idle     = "待机",
        st_landing  = "陨星落地中",
        st_start    = "等采矿机启动",
        st_mining   = "开采中",
        st_paused   = "已暂停",
        st_error    = "出错中断",
        st_setup    = "等待配线",
        msg_pause   = "已暂停（空格继续）",
        msg_resume  = "已继续",
        msg_nominer = "没有找到激光陨星采矿场：给控制器接适配器后按 R 重扫",
        msg_nored   = "没有红石 IO 端口：仪式没法启动",
        msg_notrans = "没有转运器：祭品塞不进去",
        msg_noitem  = "祭品缓存箱是空的，等待中",
        msg_noorb   = "宝珠箱里没有宝珠，读不到 LP",
        msg_black   = "非白名单祭品，丢进垃圾箱",
        msg_low     = "LP 不足：需要 %s，当前 %s",
        msg_feed    = "投放祭品 %s，启动仪式",
        msg_landed  = "陨星已落下，等采矿机启动",
        msg_started = "采矿机开始工作",
        msg_done    = "这颗采完了（用时 %s）",
        msg_retry   = "采矿机没在 %d 秒内启动，重新召唤（第 %d 次）",
        msg_stall   = "开采超时（%s），检查是否卡住",
        msg_cycle   = "第 %d 颗陨星",
        msg_scan    = "重扫设备：%d 台采矿机",
        msg_diag    = "诊断信息已写入 %s",
        msg_quit    = "已退出",
        k_hint      = "空格 暂停 · F 立即召唤 · R 重扫 · D 诊断 · Q 退出",
    },
    en = {
        app         = "Meteor Auto-Mining",
        p_status    = "State",
        p_miner     = "Miner",
        p_lp        = "Soul network",
        p_offer     = "Offering",
        p_log       = "Log",
        p_ctrl      = "Keys",
        st_idle     = "idle",
        st_landing  = "meteor falling",
        st_start    = "waiting for miner",
        st_mining   = "mining",
        st_paused   = "paused",
        st_error    = "error",
        st_setup    = "wiring",
        msg_pause   = "paused (space to resume)",
        msg_resume  = "resumed",
        msg_nominer = "no meteor miner found: attach an adapter, then press R",
        msg_nored   = "no redstone port: the ritual cannot be started",
        msg_notrans = "no transposer: cannot feed offerings",
        msg_noitem  = "offering cache is empty",
        msg_noorb   = "no orb in the orb chest, LP unknown",
        msg_black   = "offering not whitelisted, sending to trash",
        msg_low     = "not enough LP: need %s, have %s",
        msg_feed    = "fed %s, starting the ritual",
        msg_landed  = "meteor landed, waiting for the miner",
        msg_started = "miner started",
        msg_done    = "meteor cleared (%s)",
        msg_retry   = "miner did not start in %ds, re-summoning (#%d)",
        msg_stall   = "mining timeout (%s)",
        msg_cycle   = "meteor #%d",
        msg_scan    = "rescan: %d miner(s)",
        msg_diag    = "diagnostics written to %s",
        msg_quit    = "bye",
        k_hint      = "space pause - F force - R rescan - D diag - Q quit",
    },
}

local function t(key, ...)
    local pack = DICT.zh[key] or key
    if select("#", ...) > 0 then return string.format(pack, ...) end
    return pack
end

--=============================================================================
-- 配置
--=============================================================================
local DEFAULTS = {
    lang = "zh",
    -- 红石
    side_ritual = sides.south,
    side_cleanup = nil,          -- 可选的清理信号（填充机等），没接就 nil
    -- 转运器
    side_item_in = sides.up,     -- 祭品缓存箱
    side_feed = sides.down,      -- 仪式投料口（投掷器/箱子）
    side_trash = sides.north,    -- 垃圾箱
    side_orb = nil,              -- 宝珠箱（读 LP）
    -- 行为
    mode = 3,                    -- 1=全部 2=排除无矿 3=只要纯矿
    lp_margin = 1000,            -- LP 余量，避免刚好差一点
    land_delay = 12,             -- 红石脉冲后等多久算落地（秒）
    start_timeout = 90,          -- 落地后等采矿机启动的上限（秒）
    mine_timeout = 3600,         -- 单颗开采上限（秒）
    ritual_retry = 2,            -- 采矿机没启动时重试几次
    keep_miner_on = true,        -- 退出时是否让采矿机继续开着
    poll = 0.5,                  -- 状态机轮询间隔（秒）
}

local S = {
    cfg = {},
    paused = false,
    phase = "idle",
    phaseAt = 0,
    cycle = 0,
    started = 0,
    lastDone = nil,
    lastDuration = nil,
    logs = {},
    logsMax = 200,
    miners = {},
    redstone = nil,
    transposer = nil,
    offerings = {},
    lp = nil,
    offering = nil,        -- 当前选中的祭品 {name,label,type,lp,count}
    retries = 0,
    minerSeen = false,
    waitingCount = 0,
    probe = {},
    lastError = nil,
    dirty = true,
}

local function say(text)
    S.logs[#S.logs + 1] = { at = now(), text = tostring(text) }
    while #S.logs > S.logsMax do table.remove(S.logs, 1) end
    S.dirty = true
end

local function loadConfig()
    S.cfg = {}
    for k, v in pairs(DEFAULTS) do S.cfg[k] = v end
    if not exists(CFG_PATH) then return false end

    local ok, data = pcall(function()
        local f = assert(io.open(CFG_PATH, "r"))
        local text = f:read("*a")
        f:close()
        return serialization.unserialize(text)
    end)
    if ok and type(data) == "table" then
        for k, v in pairs(data) do S.cfg[k] = v end
        return true
    end
    return false
end

local function saveConfig()
    local ok = pcall(function()
        local f = assert(io.open(CFG_PATH, "w"))
        f:write(serialization.serialize(S.cfg))
        f:close()
    end)
    return ok
end

--=============================================================================
-- 祭品表
--=============================================================================
local function loadOfferings()
    local ok, data = pcall(function()
        -- 同目录的 offerings.lua
        local chunk = assert(loadfile("/home/offerings.lua"))
        return chunk()
    end)
    if ok and type(data) == "table" then
        S.offerings = data
        return true
    end
    S.offerings = {}
    return false
end

local function offeringInfo(stack)
    if type(stack) ~= "table" or not stack.name then return nil end
    local key = stack.name .. ":" .. tostring(stack.damage or 0)
    local info = S.offerings[key] or S.offerings[stack.name]
    return info
end

--- 这个祭品在当前模式下能不能用
local function allowed(info)
    if not info then return false end
    local mode = tonumber(S.cfg.mode) or 3
    if mode == 1 then return true end
    if mode == 2 then return info.type ~= 1 end
    return info.type == 3
end

--=============================================================================
-- 设备扫描
--=============================================================================
local function scan()
    S.redstone = nil
    S.transposer = nil
    S.miners = {}

    for address, ctype in component.list() do
        if ctype == "redstone" and not S.redstone then
            S.redstone = component.proxy(address)
        elseif ctype == "transposer" and not S.transposer then
            S.transposer = component.proxy(address)
        elseif ctype == "gt_machine" then
            local proxy = component.proxy(address)
            local ok, name = pcall(proxy.getName)
            if ok and type(name) == "string" then
                local lower = name:lower()
                if lower:find("meteorminer", 1, true) or lower:find("meteor_miner", 1, true)
                    or lower:find("laser", 1, true) and lower:find("miner", 1, true) then
                    S.miners[#S.miners + 1] = proxy
                end
            end
        end
    end

    S.dirty = true
    return #S.miners
end

--- 给所有采矿机设「允许工作」
local function setMinersAllowed(state)
    for _, proxy in ipairs(S.miners) do
        pcall(proxy.setWorkAllowed, state)
    end
end

--=============================================================================
-- 采矿机状态探测
--=============================================================================
--- 等陨星时机器跑的是一个 200 tick 的假配方（源码 METEOR_POLL_INTERVAL_TICKS）
local POLL_TICKS = 200

--- 从传感器文本里抠进度（GT 面板显示的是「秒」）
local function parseProgressText(lines)
    local progSec, maxSec, consumption
    for _, line in ipairs(lines or {}) do
        local p, m = tostring(line):match("进度[:：]%s*(%d+)%s*秒%s*/%s*(%d+)%s*秒")
        if p then progSec = tonumber(p) maxSec = tonumber(m) end
        local c = tostring(line):match("当前消耗[:：]%s*([%d,%.]+)")
        if c then consumption = tonumber((c:gsub(",", ""))) end
    end
    return progSec, maxSec, consumption
end

--- 读一次所有采矿机的状态
--- 返回 { mining=bool, waiting=bool, active=bool, prog=, maxp=, source=, detail= }
local function probe()
    local result = {
        mining = false, waiting = false, active = false,
        prog = 0, maxp = 0, source = "none", detail = "",
    }
    if #S.miners == 0 then return result end

    local waitingEverywhere = true
    local sawAnything = false

    for _, proxy in ipairs(S.miners) do
        local okA, active = pcall(proxy.isMachineActive)
        local okP, prog = pcall(proxy.getWorkProgress)
        local okM, maxp = pcall(proxy.getWorkMaxProgress)

        local entry = {
            active = (okA and active) and true or false,
            prog = okP and (tonumber(prog) or 0) or 0,
            maxp = okM and (tonumber(maxp) or 0) or 0,
            source = "oc",
        }

        -- OC 读不到就退回传感器文本
        if entry.maxp == 0 then
            local okS, lines = pcall(proxy.getSensorInformation)
            if okS and type(lines) == "table" then
                local p, m, c = parseProgressText(lines)
                if m then
                    entry.prog = (p or 0) * 20
                    entry.maxp = m * 20
                    entry.source = "text"
                    entry.consumption = c
                end
            end
        end

        if entry.maxp > 0 then sawAnything = true end

        local thisWaiting = (entry.maxp == POLL_TICKS)
        -- 文本兜底：等待时是 10 秒
        if entry.source == "text" and entry.maxp == POLL_TICKS then thisWaiting = true end

        if entry.active and entry.maxp > 0 and not thisWaiting then
            result.mining = true
        end
        if entry.active then result.active = true end
        if not thisWaiting then waitingEverywhere = false end

        result.prog = entry.prog
        result.maxp = entry.maxp
        result.source = (result.source == "none") and entry.source or result.source
        result.detail = string.format("%s %d/%d", entry.source, entry.prog, entry.maxp)
    end

    -- 没有任何读数的情形（机器没开 / 结构没成型）也算「没在开采」
    result.waiting = (not result.mining) and (waitingEverywhere or not sawAnything)
    if not result.active and not sawAnything then
        result.waiting = true
    end
    return result
end

--=============================================================================
-- 祭品 / LP
--=============================================================================
local function firstSlot(side)
    if not S.transposer then return nil end
    local ok, size = pcall(S.transposer.getInventorySize, side)
    if not ok or not size then return nil end
    for slot = 1, size do
        local okStack, stack = pcall(S.transposer.getStackInSlot, side, slot)
        if okStack and stack then return slot, stack end
    end
    return nil
end

local function readLP()
    local side = S.cfg.side_orb
    if not S.transposer or side == nil then return nil end

    local slot, stack = firstSlot(side)
    if not stack then return nil end

    local ok, lp = pcall(function() return stack.networkEssence end)
    if ok and type(lp) == "number" then return lp end
    return nil
end

local function pickOffering()
    local side = S.cfg.side_item_in
    if not S.transposer or side == nil then return nil end

    local slot, stack = firstSlot(side)
    if not stack then return nil end

    local info = offeringInfo(stack)
    if not info or not allowed(info) then
        -- 白名单外的直接丢垃圾箱，避免卡住流水线
        if S.cfg.side_trash ~= nil then
            pcall(S.transposer.transferItem, side, S.cfg.side_trash, 64, slot)
            say(t("msg_black") .. " " .. tostring(stack.label or stack.name))
        end
        return nil
    end

    return {
        slot = slot,
        name = stack.name,
        label = stack.label or stack.name,
        damage = stack.damage or 0,
        size = stack.size or 1,
        type = info.type,
        lp = info.lp,
    }
end

local function feedOffering(item)
    local ok, moved = pcall(S.transposer.transferItem,
        S.cfg.side_item_in, S.cfg.side_feed, 1, item.slot)
    return ok and (tonumber(moved) or 0) > 0
end

--=============================================================================
-- 仪式
--=============================================================================
local function ritualOn()
    if not S.redstone or S.cfg.side_ritual == nil then return false end
    local ok = pcall(S.redstone.setOutput, S.cfg.side_ritual, 15)
    return ok
end

local function ritualOff()
    if not S.redstone or S.cfg.side_ritual == nil then return end
    pcall(S.redstone.setOutput, S.cfg.side_ritual, 0)
end

local function cleanupOn()
    if not S.redstone or S.cfg.side_cleanup == nil then return end
    pcall(S.redstone.setOutput, S.cfg.side_cleanup, 15)
end

local function cleanupOff()
    if not S.redstone or S.cfg.side_cleanup == nil then return end
    pcall(S.redstone.setOutput, S.cfg.side_cleanup, 0)
end

--=============================================================================
-- 状态机
--=============================================================================
local function setPhase(phase)
    S.phase = phase
    S.phaseAt = now()
end

local function startCycle(forced)
    if #S.miners == 0 then
        say(t("msg_nominer"))
        setPhase("error")
        return false
    end
    if not S.redstone then
        say(t("msg_nored"))
        setPhase("error")
        return false
    end
    if not S.transposer then
        say(t("msg_notrans"))
        setPhase("error")
        return false
    end

    local item = pickOffering()
    if not item then
        say(t("msg_noitem"))
        return false
    end

    local lp = readLP()
    S.lp = lp
    if lp == nil then
        say(t("msg_noorb"))
        return false
    end
    if lp < item.lp + (tonumber(S.cfg.lp_margin) or 0) then
        say(string.format(t("msg_low"), fmt(item.lp), fmt(lp)))
        return false
    end

    if not feedOffering(item) then
        say(t("msg_noitem"))
        return false
    end

    S.offering = item
    ritualOn()
    say(string.format(t("msg_feed"), item.label))
    S.cycle = S.cycle + 1
    say(string.format(t("msg_cycle"), S.cycle))

    S.started = now()
    S.minerSeen = false
    S.waitingCount = 0
    setPhase("landing")
    return true
end

local function step()
    S.probe = probe()

    if S.phase == "landing" then
        local elapsed = now() - S.phaseAt
        if elapsed >= (tonumber(S.cfg.land_delay) or 12) then
            ritualOff()
            say(t("msg_landed"))
            setPhase("starting")
        end
        return
    end

    if S.phase == "starting" then
        if S.probe.mining then
            say(t("msg_started"))
            S.minerSeen = true
            S.waitingCount = 0
            S.retries = 0
            setPhase("mining")
            return
        end
        if now() - S.phaseAt > (tonumber(S.cfg.start_timeout) or 90) then
            S.retries = S.retries + 1
            if S.retries <= (tonumber(S.cfg.ritual_retry) or 2) then
                say(string.format(t("msg_retry"), S.cfg.start_timeout, S.retries))
                ritualOff()
                setPhase("idle")
            else
                say("多次没启动，先停下：检查落点是否被上一颗的残块堵住，看完按 R 重扫再按 F 重试")
                S.retries = 0
                cleanupOn()
                setPhase("error")
            end
        end
        return
    end

    if S.phase == "mining" then
        if S.probe.waiting then
            S.waitingCount = S.waitingCount + 1
        else
            S.waitingCount = 0
        end

        -- 连续 3 次（约 1.5 秒）都读到「等待」才算采完，避开切周期的抖动
        if S.waitingCount >= 3 then
            local spent = now() - S.started
            S.lastDuration = spent
            S.lastDone = now()
            S.waitingCount = 0
            cleanupOff()
            say(string.format(t("msg_done"), clock(spent)))
            setPhase("idle")
            return
        end

        if now() - S.started > (tonumber(S.cfg.mine_timeout) or 3600) then
            say(string.format(t("msg_stall"), clock(now() - S.started)))
            setPhase("error")
        end
        return
    end

    -- idle：一有空就召唤下一颗
    if S.phase == "idle" and not S.paused then
        startCycle(false)
    end
end

--=============================================================================
-- 界面
--=============================================================================
local PHASE_TEXT = {
    idle = "st_idle", landing = "st_landing", starting = "st_start",
    mining = "st_mining", paused = "st_paused", error = "st_error",
}

local function phaseLabel()
    if S.paused then return t("st_paused") end
    return t(PHASE_TEXT[S.phase] or "st_idle")
end

local function render()
    term.clear()
    local w, h = term.getSize()

    local title = string.format(" %s %s ", t("app"), VERSION)
    term.setCursor(1, 1)
    term.write(title .. string.rep("─", math.max(0, w - #title)))

    -- 状态区
    local line = 2
    local function row(label, value)
        term.setCursor(1, line)
        term.write(string.format("%-12s", label) .. tostring(value):sub(1, w - 13))
        line = line + 1
    end

    row(t("p_status"), phaseLabel())

    local p = S.probe or {}
    local minerText = string.format("%d 台", #S.miners)
    if p.detail and p.detail ~= "" then minerText = minerText .. "  " .. p.detail end
    if p.maxp and p.maxp > 0 then
        minerText = minerText .. string.format("  %d%%", math.floor((p.prog / p.maxp) * 100))
    end
    row(t("p_miner"), minerText)

    local lpText = S.lp and fmt(S.lp) or "-"
    if S.offering then
        lpText = lpText .. string.format("   需求 %s (%s)", fmt(S.offering.lp), S.offering.label)
    end
    row(t("p_lp"), lpText)

    if S.offering then
        local kinds = { "?", "无矿石", "混合", "纯矿石" }
        row(t("p_offer"), string.format("%s · %s", S.offering.label, kinds[S.offering.type] or "?"))
    else
        row(t("p_offer"), "-")
    end

    if S.lastDuration then
        row("上一颗", string.format("%s  ·  累计 %d 颗", clock(S.lastDuration), S.cycle))
    end

    -- 日志区
    line = line + 1
    term.setCursor(1, line)
    term.write(string.rep("─", w))
    line = line + 1
    term.setCursor(1, line)
    term.write(" " .. t("p_log"))

    local rows = h - line - 1
    line = line + 1
    local from = math.max(1, #S.logs - rows + 1)
    for index = from, #S.logs do
        if line > h - 1 then break end
        local entry = S.logs[index]
        term.setCursor(1, line)
        term.write(string.format("[%s] %s", os.date("%H:%M:%S", math.floor(entry.at) % 86400), entry.text):sub(1, w))
        line = line + 1
    end

    term.setCursor(1, h)
    term.write(t("k_hint"):sub(1, w))
end

--=============================================================================
-- 诊断
--=============================================================================
local function dumpDiag()
    local lines = {
        "MeteorMiner " .. VERSION,
        os.date("%Y-%m-%d %H:%M:%S"),
        "phase = " .. tostring(S.phase) .. "  paused=" .. tostring(S.paused),
        "miners = " .. #S.miners,
        "redstone = " .. tostring(S.redstone ~= nil),
        "transposer = " .. tostring(S.transposer ~= nil),
        "lp = " .. tostring(S.lp),
    }

    for index, proxy in ipairs(S.miners) do
        local okName, name = pcall(proxy.getName)
        local okA, active = pcall(proxy.isMachineActive)
        local okP, prog = pcall(proxy.getWorkProgress)
        local okM, maxp = pcall(proxy.getWorkMaxProgress)
        lines[#lines + 1] = string.format("[%d] %s active=%s prog=%s max=%s",
            index, tostring(okName and name or "?"), tostring(active), tostring(prog), tostring(maxp))

        local okS, info = pcall(proxy.getSensorInformation)
        if okS and type(info) == "table" then
            for _, text in ipairs(info) do
                lines[#lines + 1] = "    " .. tostring(text):gsub("§.", "")
            end
        end
    end

    pcall(function()
        local f = assert(io.open(DIAG_PATH, "w"))
        f:write(table.concat(lines, "\n"))
        f:close()
    end)

    say(string.format(t("msg_diag"), DIAG_PATH))
end

--=============================================================================
-- 配置向导
--=============================================================================
local SIDE_KEYS = { n = sides.north, s = sides.south, e = sides.east, w = sides.west, u = sides.up, d = sides.down }

local function askSide(prompt, default)
    while true do
        term.write(string.format("%s [n/s/e/w/u/d，默认 %s]: ", prompt, default or "-"))
        local raw = term.read()
        -- 非交互环境（或输入被关掉）直接用默认值，别卡死
        if raw == nil then return default and SIDE_KEYS[default] or nil end

        local input = tostring(raw):lower():gsub("%s", "")
        if input == "" then
            return default and SIDE_KEYS[default] or nil
        elseif SIDE_KEYS[input] then
            return SIDE_KEYS[input]
        elseif input == "-" then
            return nil
        else
            term.write("方向无效，重来\n")
        end
    end
end

local function wizard()
    term.clear()
    term.setCursor(1, 1)
    term.write("第一次运行，先配线（方向简写 n/s/e/w/u/d，填 - 表示不接）\n\n")
    S.cfg.side_ritual = askSide("红石：控制仪式启动的方向", "s")
    S.cfg.side_item_in = askSide("转运器：祭品缓存箱方向", "u")
    S.cfg.side_feed = askSide("转运器：仪式投料口方向", "d")
    S.cfg.side_trash = askSide("转运器：垃圾箱方向", "n")
    S.cfg.side_orb = askSide("转运器：宝珠箱方向（读 LP）", "-")
    S.cfg.side_cleanup = askSide("红石：清理信号方向（可选）", "-")

    term.write("\n模式：1=全部祭品 2=排除无矿石 3=只要纯矿石 [默认 3]: ")
    local mode = tonumber(term.read() or "")
    S.cfg.mode = (mode == 1 or mode == 2 or mode == 3) and mode or 3

    saveConfig()
    term.write("\n已保存到 " .. CFG_PATH .. "\n按任意键继续…")
    os.sleep(1)
end

--=============================================================================
-- 主循环
--=============================================================================
local function onKey(_, _, code, name)
    if code == 32 then                      -- 空格
        S.paused = not S.paused
        say(S.paused and t("msg_pause") or t("msg_resume"))
    elseif name == "f" then
        if S.phase == "idle" then startCycle(true) end
    elseif name == "r" then
        local count = scan()
        say(string.format(t("msg_scan"), count))
    elseif name == "d" then
        dumpDiag()
    elseif name == "q" then
        S.running = false
    end
end

local function cleanup()
    ritualOff()
    cleanupOff()
    if not S.cfg.keep_miner_on then setMinersAllowed(false) end
end

local function main()
    if MM_DEBUG then print("dbg: start") end
    local hadConfig = loadConfig()
    if MM_DEBUG then print("dbg: config", tostring(hadConfig)) end
    local okOff = loadOfferings()
    if MM_DEBUG then
        local count = 0
        for _ in pairs(S.offerings) do count = count + 1 end
        print("dbg: offerings", tostring(okOff), count)
    end
    scan()
    if MM_DEBUG then print("dbg: scan", #S.miners) end

    if not hadConfig then wizard() end
    if MM_DEBUG then print("dbg: after wizard") end

    setMinersAllowed(true)

    if #S.miners == 0 then say(t("msg_nominer")) end
    if not S.redstone then say(t("msg_nored")) end
    if not S.transposer then say(t("msg_notrans")) end

    S.running = true
    local nextTick = 0
    local nextDraw = 0

    while S.running do
        local name, address, arg1, arg2 = event.pull(0.2)
        if name == "key_down" then
            onKey(name, address, arg1, arg2)
        elseif name == "interrupted" then
            S.running = false
        elseif name == "component_added" or name == "component_removed" then
            S.dirty = true
        end

        local stamp = now()
        if stamp >= nextTick then
            if not S.paused and S.phase ~= "error" then
                local ok, err = pcall(step)
                if not ok then
                    say("状态机出错: " .. tostring(err))
                    setPhase("error")
                end
            end
            nextTick = stamp + (tonumber(S.cfg.poll) or 0.5)
        end

        if stamp >= nextDraw then
            render()
            nextDraw = stamp + 0.5
        end
    end

    cleanup()
    term.clear()
    term.setCursor(1, 1)
    print(t("msg_quit"))
end

main()
