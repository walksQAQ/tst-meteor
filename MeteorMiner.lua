--=============================================================================
-- MeteorMiner.lua —— 基于 TST 激光陨星采矿场的自动坠星（血魔法陨星仪式）
--
-- 适用：GTNH 2.9.x + Twist Space Technology（激光陨星采矿场）+ 血魔法
-- 运行：OpenOS（OC 1.7.x），Tier 2 以上电脑 + GPU
--
-- 界面：语义配色 + 分组件指纹增量重绘（只重画变了的那块，输入不卡）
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
local computer = require("computer")
local serialization = require("serialization")
local sides = require("sides")
local unicode = require("unicode")

local VERSION = "v0.18.1-gui"
local CFG_PATH = "/home/MeteorMiner.cfg"
-- 「正在跑一颗」的标记文件：正常收尾会删掉它。
-- 下次启动如果发现它还在，说明上次是断电/崩溃等异常停机。
local STATE_PATH = "/home/MeteorMiner.state"

--=============================================================================
-- 小工具
--=============================================================================
local function clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local function fmt(n)
    n = math.floor(tonumber(n) or 0)
    local negative = n < 0
    local text = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if text:sub(1, 1) == "," then text = text:sub(2) end
    return (negative and "-" or "") .. text
end

local function compact(n)
    n = tonumber(n) or 0
    local abs = math.abs(n)
    if abs >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if abs >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if abs >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(math.floor(n))
end

local function clock(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local m = math.floor(seconds / 60)
    local s = seconds % 60
    if m >= 60 then return string.format("%dh%02dm", math.floor(m / 60), m % 60) end
    return string.format("%d:%02d", m, s)
end

local function now() return computer.uptime() end

local function rect(x, y, w, h)
    return { x = x, y = y, w = w, h = h }
end

local SIDE_LABELS = {
    zh = {
        [sides.down] = "下", [sides.up] = "上", [sides.north] = "北",
        [sides.south] = "南", [sides.west] = "西", [sides.east] = "东",
    },
    en = {
        [sides.down] = "down", [sides.up] = "up", [sides.north] = "north",
        [sides.south] = "south", [sides.west] = "west", [sides.east] = "east",
    },
}

--- 方向在界面上显示成中文（英文界面显示单词）
local function sideLabel(value)
    if value == nil then return (S.cfg.lang == "en") and "none" or "未接" end
    local table_ = SIDE_LABELS[S.cfg.lang] or SIDE_LABELS.zh
    return table_[value] or tostring(value)
end

--=============================================================================
-- 文案
--=============================================================================
local DICT = {
    zh = {
        app = "陨星自动开采",
        p_state = "状态卡",
        p_log = "运行日志",
        p_actions = "操作",
        p_settings = "设置（改完自动存盘）",
        set_hint = "↑↓ 选择 · ←→ 切换方向 · 回车 输入 · X 关闭",
        on = "开",
        off = "关",
        lbl_phase = "阶段",
        lbl_miner = "采矿机",
        lbl_waiting = "等待陨星",
        lbl_mining = "开采中",
        lbl_elapsed = "已采",
        lbl_per_cycle = "周期",
        lbl_prog = "进度",
        lbl_lp = "灵魂网络",
        lbl_need = "本颗需求",
        lbl_margin = "余量",
        lbl_lp_fill = "LP 进度",
        lbl_offer = "祭品",
        lbl_kind = "类型",
        lbl_cycle = "累计",
        lbl_last = "上一颗",
        lbl_scan = "扫描间隔",
        st_idle = "待机",
        st_landing = "陨星落地中",
        st_starting = "等采矿机启动",
        st_mining = "开采中",
        st_paused = "已暂停",
        st_stopped = "未启动",
        st_recover = "异常停机",
        st_error = "出错中断",
        st_none = "未配置",
        st_lp_short = "LP 不足",
        st_no_lp = "读不到 LP",
        kind_1 = "无矿石",
        kind_2 = "混合",
        kind_3 = "纯矿石",
        kind_none = "-",
        btn_start = "启动",
        btn_stop = "停止",
        btn_rescan = "重扫",
        btn_force = "强制",
        btn_quit = "退出",
        btn_settings = "设置",
        hint = "空格 启动/停止 · F 强制 · R 重扫 · S 设置 · Q 退出",
        hint_short = "空格/F/R/S/Q",
        msg_pause = "已暂停（空格继续）",
        msg_resume = "已继续",
        msg_run_on = "started: auto-summoning meteors",
        msg_run_off = "stopped: no new summons (the current meteor may still be mined)",
        msg_run_idle = "ready - press space (or Start) to begin",
        msg_recover = "last shutdown was abnormal: %s",
        msg_recover_at = "last shutdown was abnormal: %s · %s",
        msg_recover_hint = "stopped on purpose so we do not summon twice; press space to continue",
        msg_recover_cleared = "scene confirmed, resuming automation",
        msg_already_mining = "the miner is still mining (a meteor is up there) - not summoning another one. Wait for it to finish, or stop the machine and press R to rescan",
        msg_nominer = "没有找到激光陨星采矿场：给控制器接适配器后按 R",
        msg_nored = "没有红石 IO 端口：仪式没法启动",
        msg_notrans = "没有转运器：祭品塞不进去",
        msg_feed_hint = "提示：投料装置得能把祭品倒在「主仪式石上方一格」。花格箱 / 投掷器这类会自动倒出来的都行；纯箱子不会倒东西",
        msg_noitem = "祭品缓存箱是空的，等待中",
        msg_noorb = "宝珠箱里没有宝珠，读不到 LP",
        msg_black = "非白名单祭品 %s（%s），丢进垃圾箱",
        msg_orb_in_cache = "祭品缓存那格里是宝珠！「祭品缓存」和「宝珠箱」多半配成了同一面，已停机，改设置页方向",
        msg_orb_same_side = "「祭品缓存」和「宝珠箱」配成了同一面：宝珠会被当成祭品。改设置页里的方向再按启动",
        msg_offerings_missing = "祭品表没加载成功（/home/offerings.lua 缺失或损坏），为免把东西全扔了，已暂停。装好 offerings.lua 后按空格继续",
        msg_offerings_ok = "祭品表 %d 条",
        msg_low = "LP 不足：需要 %s（祭品 %s + 激活 %s），当前 %s（够之前不会启动仪式）",
        msg_nolp_read = "读不到 LP：宝珠箱里没有宝珠，或者宝珠那面没接转运器",
        msg_feed = "已把 %s 投入 %s 面的容器，启动仪式",
        msg_feed_fail = "投料失败：%s",
        msg_feed_is_trash = "投料口和垃圾箱配成同一面了：祭品会被直接扔掉。改设置页里的「投料口」",
        msg_feed_is_source = "投料口和祭品缓存配成同一面了：东西出不去。改设置页里的「投料口」",
        msg_landed = "陨星已落下，等采矿机启动",
        msg_force = "强制召唤：跳过 LP 检查，直接投 %s",
        msg_pinned = "LP 一直读成 %s（创造宝珠封顶），需求 %s 等不到「攒够」，按现有量硬上",
        msg_lp_delta = "LP %s → %s（这段时间掉了 %s）",
        msg_summon_ok = "祭品已被消耗，陨星正在落下",
        msg_pinned_skip = "LP 读数一直不动（创造宝珠？），这次不靠 LP 判断，直接等采矿机",
        msg_lp_rising = "LP 正在充能（读数在涨），差值会被充能抵消，这次不靠 LP 判断，直接等采矿机",
        msg_cost_suspect = "LP 掉了 %s，比表里的 %s 多不少：可能还有别的机器在扣 LP，先不改表",
        msg_cost_fixed = "%s 的实测消耗是 %s（表里写 %s），已记下，以后按实测值判断 LP",
        msg_summon_fail = "LP 没变化 = 祭品没被吃掉：检查①投料装置有没有把东西倒在主仪式石上方一格（花格箱要收到红石才会倒）②「投料输出」有没有指到那路红石。改完按空格重新启动",
        msg_started = "采矿机开始工作",
        msg_run_on = "已启动：开始自动召唤陨星",
        msg_run_off = "已停止：不会再召唤新的（当前这颗会让它自己采完）",
        msg_run_idle = "已就绪，按空格（或点「启动」）开始自动召唤",
        msg_recover = "上次异常停机：%s",
        msg_recover_at = "上次异常停机：%s · %s",
        msg_recover_hint = "为避免重复召唤，已停机等你处理；按空格继续",
        msg_recover_cleared = "已确认现场，继续自动运行",
        msg_already_mining = "采矿机还在开采（天上那颗没采完），先别召唤新的。等它采完，或手动停机器后按 F5 重扫",
        msg_done = "这颗采完了（用时 %s）",
        msg_retry = "采矿机没在 %d 秒内启动，重新召唤（第 %d 次）",
        msg_giveup = "多次没启动，已停下：①祭品要作为掉落物落在主仪式石上方一格（塞进箱子不算）②落点别有残块。改完按空格重新启动",
        msg_stall = "开采超时（%s），检查是否卡住",
        msg_cycle = "第 %d 颗陨星",
        msg_scan = "重扫设备：%d 台采矿机",
        msg_quit = "已退出",
        msg_needcfg = "还没有配置：先跑一次向导",
    },
    en = {
        app = "Meteor Auto-Mining",
        p_state = "Status",
        p_log = "Log",
        p_actions = "Actions",
        p_settings = "Settings (saved on change)",
        set_hint = "up/down select - left/right change - enter type - X close",
        on = "on",
        off = "off",
        lbl_phase = "phase",
        lbl_miner = "miner",
        lbl_waiting = "waiting for meteor",
        lbl_mining = "mining",
        lbl_elapsed = "elapsed",
        lbl_per_cycle = "cycle",
        lbl_prog = "progress",
        lbl_lp = "soul network",
        lbl_need = "cost",
        lbl_margin = "left",
        lbl_lp_fill = "LP fill",
        lbl_offer = "offering",
        lbl_kind = "kind",
        lbl_cycle = "total",
        lbl_last = "last",
        lbl_scan = "scan",
        st_idle = "idle",
        st_landing = "meteor falling",
        st_starting = "waiting for miner",
        st_mining = "mining",
        st_paused = "paused",
        st_stopped = "stopped",
        st_recover = "recovered",
        st_error = "error",
        st_none = "not configured",
        st_lp_short = "not enough LP",
        st_no_lp = "LP unknown",
        kind_1 = "no ore",
        kind_2 = "mixed",
        kind_3 = "pure ore",
        kind_none = "-",
        btn_start = "Start",
        btn_stop = "Stop",
        btn_rescan = "Rescan",
        btn_force = "Force",
        btn_quit = "Quit",
        btn_settings = "Setup",
        hint = "space start/stop - F force - R rescan - S setup - Q quit",
        hint_short = "space/F/R/S/Q",
        msg_pause = "paused (space to resume)",
        msg_resume = "resumed",
        msg_nominer = "no meteor miner found: attach an adapter, then press R",
        msg_nored = "no redstone port: the ritual cannot be started",
        msg_notrans = "no transposer: cannot feed offerings",
        msg_feed_hint = "note: the feeder must be able to DROP the offering above the master ritual stone (one block above). Crates/droppers work; a plain chest never drops anything",
        msg_noitem = "offering cache is empty",
        msg_noorb = "no orb in the orb chest, LP unknown",
        msg_black = "offering %s (%s) is not whitelisted, sent to trash",
        msg_orb_in_cache = "the offering cache slot holds a BLOOD ORB! cache and orb sides are probably the same - stopped, fix the sides in Setup",
        msg_orb_same_side = "offering cache and orb chest are on the same side: the orb would be treated as an offering. Fix the sides in Setup",
        msg_offerings_missing = "offerings table failed to load (/home/offerings.lua missing or broken); paused to avoid trashing everything",
        msg_offerings_ok = "offerings table: %d entries",
        msg_low = "not enough LP: need %s (offering %s + activation %s), have %s (the ritual is not started)",
        msg_nolp_read = "cannot read LP: no orb in the orb chest, or that side has no transposer",
        msg_feed = "fed %s into the %s side, starting the ritual",
        msg_feed_fail = "feed failed: %s",
        msg_feed_is_trash = "feed and trash point at the same side: offerings would be thrown away",
        msg_feed_is_source = "feed and cache point at the same side: nothing can move",
        msg_landed = "meteor landed, waiting for the miner",
        msg_force = "force summon: skipping LP checks, feeding %s",
        msg_pinned = "LP always reads %s (creative orb cap) while %s is needed; cannot wait for more, trying anyway",
        msg_pinned_skip = "LP reading never moves (creative orb?) - skipping the LP verdict and waiting for the miner",
        msg_lp_rising = "LP is recharging (reading went up), so the delta is unreliable - skipping the LP verdict and waiting for the miner",
        msg_summon_ok = "offering consumed, the meteor is falling",
        msg_lp_delta = "LP %s -> %s (dropped %s in that window)",
        msg_cost_suspect = "LP dropped %s, far more than the %s in the table: something else may be draining LP, table left alone",
        msg_cost_fixed = "measured cost for %s is %s (table says %s); saved, LP checks will use it",
        msg_summon_fail = "LP unchanged = the offering was not consumed: check that the feeder actually dropped it above the ritual stone (a crate needs a redstone pulse). Press space to restart",
        msg_started = "miner started",
        msg_done = "meteor cleared (%s)",
        msg_retry = "miner did not start in %ds, re-summoning (#%d)",
        msg_giveup = "gave up: check leftover blocks, press F to retry",
        msg_stall = "mining timeout (%s)",
        msg_cycle = "meteor #%d",
        msg_scan = "rescan: %d miner(s)",
        msg_quit = "bye",
        msg_needcfg = "no config yet: run the wizard once",
    },
}

local function t(key, ...)
    local lang = (S and S.cfg and S.cfg.lang) or "zh"
    local pack = DICT[lang] and DICT[lang][key] or DICT.zh[key] or key
    if select("#", ...) > 0 then return string.format(pack, ...) end
    return pack
end

--=============================================================================
-- 主题 + 绘制器
--=============================================================================
local THEME = {
    color = {
        canvas       = 0x0d1117,
        surface      = 0x111827,
        surfaceAlt   = 0x17203a,
        menu         = 0x0b1220,
        text         = 0xe5e7eb,
        muted        = 0x94a3b8,
        accent       = 0x38bdf8,
        success      = 0x22c55e,
        warning      = 0xf59e0b,
        danger       = 0xef4444,
        disabled     = 0x64748b,
        border       = 0x1e3a8a,
        chip         = 0x1e293b,
        chipActive   = 0x334155,
        cellSelected = 0x2b3f57,
        barTrack     = 0x1e293b,
        barOk        = 0x22c55e,
        barWarn      = 0xf59e0b,
        barDanger    = 0xef4444,
        barMark      = 0xcbd5e1,
    },
}

local okGpu, gpu = pcall(function() return component.gpu end)
if not okGpu or not gpu then
    print("没有 GPU，无法运行界面")
    return
end
local W, H = gpu.getResolution()

--- 居中卡片（要放在 W/H 之后，否则拿到的是 nil）
local function cardRect(preferredW, preferredH)
    local cw = math.min(W - 4, preferredW)
    local chh = math.min(H - 2, preferredH)
    local x = math.max(2, math.floor((W - cw) / 2) + 1)
    local y = math.max(2, math.floor((H - chh) / 2) + 1)
    return rect(x, y, cw, chh)
end

local Painter = {}
Painter.__index = Painter

-- 记下进来时终端的前景/背景色，退出时还原（否则 shell 会留一屏深色底）
local ORIG_BG, ORIG_FG
pcall(function()
    ORIG_BG = gpu.getBackground()
    ORIG_FG = gpu.getForeground()
end)

function Painter.new(gpu_, theme)
    return setmetatable({
        gpu = gpu_, theme = theme, fg = nil, bg = nil,
        drawn = {}, epoch = {}, w = 0, h = 0,
    }, Painter)
end

function Painter:reset()
    self.drawn, self.epoch, self.panels, self.backdrops = {}, {}, {}, {}
    self.seq = (self.seq or 0) + 1
end

function Painter:sync()
    if self.w ~= W or self.h ~= H then
        self.w, self.h = W, H
        self:reset()
    end
end

function Painter:color(role, fallback)
    local colors = self.theme.color
    local value = colors[role]
    if type(value) == "number" then return value end
    return colors[fallback or "text"] or 0xffffff
end

function Painter:setForeground(role)
    local color = self:color(role, "text")
    if color ~= self.fg then self.gpu.setForeground(color) self.fg = color end
end

function Painter:setBackground(role)
    local color = self:color(role, "canvas")
    if color ~= self.bg then self.gpu.setBackground(color) self.bg = color end
end

function Painter:fill(box, role)
    if not box then return end
    local x1 = math.max(1, box.x)
    local y1 = math.max(1, box.y)
    local x2 = math.min(W, box.x + box.w - 1)
    local y2 = math.min(H, box.y + box.h - 1)
    if x2 < x1 or y2 < y1 then return end
    self:setBackground(role or "canvas")
    self.gpu.fill(x1, y1, x2 - x1 + 1, y2 - y1 + 1, " ")
    for y = y1, y2 do self.epoch[y] = (self.epoch[y] or 0) + 1 end
end

function Painter:measure(text) return unicode.wlen(tostring(text or "")) end

function Painter:truncate(text, width)
    text = tostring(text or "")
    if width <= 0 then return "" end
    if unicode.wlen(text) <= width then return text end
    local out = ""
    for index = 1, unicode.len(text) do
        local char = unicode.sub(text, index, index)
        if unicode.wlen(out .. char) > width - 1 then break end
        out = out .. char
    end
    return out .. "…"
end

function Painter:text(x, y, text, foreground, background, width)
    if y < 1 or y > H or x < 1 or x > W then return end
    text = tostring(text or "")
    if width then
        text = self:truncate(text, width)
        -- 补空格到整列：新内容比旧内容短时，必须把尾巴擦掉，
        -- 否则上一帧的字会留在后面（例如「未启动」→「待机」会显示成「待机动」）
        local pad = width - self:measure(text)
        if pad > 0 then text = text .. string.rep(" ", pad) end
    end
    if text == "" then return end
    if x + self:measure(text) - 1 > W then text = self:truncate(text, W - x + 1) end
    if text == "" then return end

    local fg = self:color(foreground or "text")
    local bg = self:color(background or "canvas")
    local epoch = self.epoch[y] or 0
    local key = y * 8192 + x
    local prev = self.drawn[key]

    if prev and prev[4] == epoch then
        if prev[1] == text and prev[2] == fg and prev[3] == bg then return end
        local oldLen = self:measure(prev[1])
        local newLen = self:measure(text)
        if oldLen > newLen then text = text .. string.rep(" ", oldLen - newLen) end
    end
    self.drawn[key] = { text, fg, bg, epoch }

    self:setForeground(foreground or "text")
    self:setBackground(background or "canvas")
    self.gpu.set(x, y, text)
end

function Painter:textRight(x, y, width, text, foreground, background)
    local value = tostring(text or "")
    if self:measure(value) > width then value = self:truncate(value, width) end
    local offset = width - self:measure(value)
    -- 带 width 画：左边补空格对齐，右边补空格擦掉上一次的尾巴
    self:text(x, y, string.rep(" ", math.max(0, offset)) .. value, foreground, background, width)
end

--- 底色：只有位置/尺寸/配色变了才重铺（边框/背景这种"装饰"用它，别每帧 fill）
function Painter:backdrop(box, role)
    self.backdrops = self.backdrops or {}
    local signature = table.concat({
        box.x, box.y, box.w, box.h, tostring(role), tostring(self.seq or 0),
    }, "|")
    local key = box.y * 8192 + box.x
    if self.backdrops[key] == signature then return end
    self.backdrops[key] = signature
    self:fill(box, role)
end

function Painter:panel(box, title)
    if box.w < 2 or box.h < 2 then return end

    -- 边框和标题只在「位置/尺寸/标题变了」或整屏重画时才铺一次，
    -- 否则每帧重铺会把整块文字缓存打掉，白白重发一堆像素
    self.panels = self.panels or {}
    local signature = table.concat({
        box.x, box.y, box.w, box.h, tostring(title), tostring(self.seq or 0),
    }, "|")
    local key = box.y * 8192 + box.x
    if self.panels[key] == signature then return end
    self.panels[key] = signature

    self:fill(box, "surface")
    self:setForeground("border")
    self:setBackground("surface")
    self.gpu.set(box.x, box.y, "┌" .. string.rep("─", box.w - 2) .. "┐")
    if box.h > 2 then
        self.gpu.fill(box.x, box.y + 1, 1, box.h - 2, "│")
        self.gpu.fill(box.x + box.w - 1, box.y + 1, 1, box.h - 2, "│")
    end
    self.gpu.set(box.x, box.y + box.h - 1, "└" .. string.rep("─", box.w - 2) .. "┘")
    if title and box.w > 8 and box.h > 2 then
        -- 不要传 width：补空格会把右边那串边框横线擦掉
        self:text(box.x + 2, box.y, " " .. title .. " ", "accent", "surface")
    end
end

function Painter:barDelta(box, ratio, fillRole, trackRole, prevFilled)
    ratio = math.max(0, math.min(1, tonumber(ratio) or 0))
    local filled = math.floor(box.w * ratio)
    local track = trackRole or "barTrack"
    local ink = fillRole or "barOk"

    if prevFilled == nil then
        self:fill(box, track)
        if filled > 0 then self:fill(rect(box.x, box.y, filled, box.h), ink) end
    elseif filled > prevFilled then
        self:fill(rect(box.x + prevFilled, box.y, filled - prevFilled, box.h), ink)
    elseif filled < prevFilled then
        self:fill(rect(box.x + filled, box.y, prevFilled - filled, box.h), track)
    end
    return filled
end

function Painter:button(box, text, active, disabled, fgRole, bgRole)
    local bg = disabled and "chip" or (active and "chipActive" or (bgRole or "chip"))
    self:fill(box, bg)
    local fg = disabled and "disabled" or (fgRole or (active and "accent" or "text"))
    local pad = math.max(0, math.floor((box.w - self:measure(text)) / 2))
    self:text(box.x + pad, box.y, text, fg, bg, box.w - pad)
end

local painter = Painter.new(gpu, THEME)

--=============================================================================
-- 状态
--=============================================================================
local DEFAULTS = {
    lang = "zh",
    side_ritual = sides.south,
    side_item_in = sides.up,
    side_feed = sides.down,
    side_trash = sides.north,
    side_orb = nil,
    verify_lp = false,           -- 默认不靠 LP 差值判断召唤成没成功（交给采矿机状态）
    lp_margin = 1000,
    activation_cost = 100000,    -- 激活水晶每敲一次扣的 LP（一颗只需敲一次）
    pulse_len = 0.5,             -- 红石脉冲时长（秒）：敲一次就松手，长时间保持会反复激活
    land_delay = 12,
    start_timeout = 90,
    mine_timeout = 3600,
    ritual_retry = 2,
    keep_miner_on = true,
    require_lp = true,       -- 读不到 LP 就不启动（false = 盲跑，不推荐）
    poll = 1.0,                  -- 状态机节拍（秒）
    probe_interval = 2.0,        -- 待机时采矿机状态读取间隔（秒）
    progress_interval = 5.0,     -- 开采中进度读取间隔（秒），调大能减轻 MC 主线程负担
    pick_interval = 2.0,         -- 待机时检查祭品箱的间隔（秒），越大越省
    lp_interval = 3.0,           -- LP 读取间隔（秒）
    ui_interval = 0.5,           -- 界面重绘间隔（秒）
}

S = {
    cfg = {},
    enabled = false,        -- 不开机自动跑，等玩家按空格/点「启动」
    phase = "idle",
    phaseAt = 0,
    cycle = 0,
    started = 0,
    lastDuration = nil,
    logs = {},
    logsMax = 120,
    miners = {},
    redstone = nil,
    transposer = nil,
    offerings = {},
    lp = nil,
    offering = nil,
    retries = 0,
    waitingCount = 0,
    probe = { prog = 0, maxp = 0 },
    page = "main",          -- main | settings
    sfield = 2,             -- 1 是分组标题，从第一个可选项开始（openPage 里还会再校正）
    edit = nil,
    dirty = true,
    running = true,
    barFilled = nil,
}

--=============================================================================
-- 配置 / 祭品表
--=============================================================================
local function loadConfig()
    S.cfg = {}
    for key, value in pairs(DEFAULTS) do S.cfg[key] = value end

    local file = io.open(CFG_PATH, "r")
    if not file then return false end
    local text = file:read("*a")
    file:close()

    local ok, data = pcall(serialization.unserialize, text)
    if ok and type(data) == "table" then
        for key, value in pairs(data) do S.cfg[key] = value end
        return true
    end
    return false
end

local function saveConfig()
    pcall(function()
        local file = assert(io.open(CFG_PATH, "w"))
        file:write(serialization.serialize(S.cfg))
        file:close()
    end)
end

--=============================================================================
-- 异常停机检测
--
-- 发起召唤时写一个标记文件，收尾（采完 / 正常退出）时删掉。
-- 下次启动如果发现标记还在 → 上次是断电/崩溃 → 不自动继续，停机等玩家处理。
--=============================================================================

local function markRunning(what)
    pcall(function()
        local file = assert(io.open(STATE_PATH, "w"))
        file:write(string.format("what=%s\nat=%s\ncycle=%d\n",
            tostring(what or "?"), os.date("%Y-%m-%d %H:%M:%S"), S.cycle or 0))
        file:close()
    end)
end

local function clearRunning()
    pcall(function() os.remove(STATE_PATH) end)
end

--- 有标记就返回里面的内容（字符串），没有就 nil
local function loadRunning()
    local file = io.open(STATE_PATH, "r")
    if not file then return nil end
    local text = file:read("*a") or ""
    file:close()
    return text ~= "" and text or "?"
end

--- 读祭品表；返回条数。表空了/读不到是要命的：所有物品都会被当成白名单外丢掉
local function loadOfferings()
    S.offerings = {}
    local ok, data = pcall(function()
        local chunk = assert(loadfile("/home/offerings.lua"))
        return chunk()
    end)
    if ok and type(data) == "table" then
        S.offerings = data
    end

    local count = 0
    for _ in pairs(S.offerings) do count = count + 1 end
    S.offeringCount = count
    S.offeringBroken = (count == 0)
    return count
end

local function offeringInfo(stack)
    if type(stack) ~= "table" or not stack.name then return nil end
    return S.offerings[stack.name .. ":" .. tostring(stack.damage or 0)] or S.offerings[stack.name]
end

--- TST 激光陨星采矿场会把整颗陨星（矿石 + 填充方块）全部挖掉，
--- 所以白名单里的祭品一律接受，不再按类型过滤
local function allowed(info)
    return info ~= nil
end

local function say(text)
    text = tostring(text)
    -- 同样的消息 8 秒内只记一次，避免「LP 不足」把日志刷满
    local last = S.logs[#S.logs]
    if last and last.text == text and (now() - (last.at or 0)) < 8 then return end

    S.logs[#S.logs + 1] = { at = now(), text = text }
    while #S.logs > S.logsMax do table.remove(S.logs, 1) end
    S.dirty = true
end

--=============================================================================
-- 设备
--=============================================================================
local function scan()
    S.redstone, S.transposer, S.miners = nil, nil, {}
    S.invSize = {}          -- 重扫后库存大小缓存作废
    S.orbScannedAt = nil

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
                    or (lower:find("laser", 1, true) and lower:find("miner", 1, true)) then
                    S.miners[#S.miners + 1] = proxy
                end
            end
        end
    end

    S.dirty = true
    return #S.miners
end

local function setMinersAllowed(state)
    for _, proxy in ipairs(S.miners) do pcall(proxy.setWorkAllowed, state) end
end

--=============================================================================
-- 状态探测
--=============================================================================
local POLL_TICKS = 200

local function parseProgressText(lines)
    local progSec, maxSec
    for _, line in ipairs(lines or {}) do
        local p, m = tostring(line):match("进度[:：]%s*(%d+)%s*秒%s*/%s*(%d+)%s*秒")
        if p then progSec, maxSec = tonumber(p), tonumber(m) end
    end
    return progSec, maxSec
end

local function probe()
    local result = { mining = false, waiting = false, active = false, prog = 0, maxp = 0, detail = "" }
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
        }

        if entry.maxp == 0 then
            local okS, lines = pcall(proxy.getSensorInformation)
            if okS and type(lines) == "table" then
                local p, m = parseProgressText(lines)
                if m then
                    entry.prog, entry.maxp = (p or 0) * 20, m * 20
                end
            end
        end

        if entry.maxp > 0 then sawAnything = true end

        -- 等待陨星时机器跑的是 200 tick 的假配方；有些版本/读数可能给秒数 10
        local thisWaiting = (entry.maxp == POLL_TICKS) or (entry.maxp == 10)
        if entry.active and entry.maxp > 0 and not thisWaiting then result.mining = true end
        if entry.active then result.active = true end
        if not thisWaiting then waitingEverywhere = false end

        result.prog, result.maxp = entry.prog, entry.maxp
        result.detail = string.format("%d/%d", entry.prog, entry.maxp)
    end

    if not result.active then
        -- 机器没在动（关机 / 没电 / 面前没有陨星）也算等待
        result.waiting = true
        result.mining = false
    else
        result.waiting = (not result.mining) and (waitingEverywhere or not sawAnything)
    end
    return result
end

--=============================================================================
-- 祭品 / LP / 仪式
--=============================================================================
--- 库存大小缓存：每次 pickOffering 都问一遍 getInventorySize 白花调用
local function invSize(side)
    S.invSize = S.invSize or {}
    local cached = S.invSize[side]
    if cached then return cached end
    local ok, size = pcall(S.transposer.getInventorySize, side)
    if ok and size then
        S.invSize[side] = size
        return size
    end
    return nil
end

local function firstSlot(side)
    if not S.transposer then return nil end
    local size = invSize(side)
    if not size then return nil end
    for slot = 1, size do
        local okStack, stack = pcall(S.transposer.getStackInSlot, side, slot)
        if okStack and stack then return slot, stack end
    end
    return nil
end

--- 从物品堆里读灵魂网络 LP（血魔法宝珠带 networkEssence）
local function stackEssence(stack)
    if type(stack) ~= "table" then return nil end
    local ok, value = pcall(function() return stack.networkEssence end)
    if ok and type(value) == "number" then return value end
    return nil
end

--- 在一堆面里找放宝珠的那一面（找到就记住，省得每次全扫）
local ALL_SIDES = { sides.down, sides.up, sides.north, sides.south, sides.west, sides.east }

local function rememberOrbSide(side)
    if S.cfg.side_orb == side then return end
    S.cfg.side_orb = side
    saveConfig()
    say(string.format("自动认到宝珠在 %s 面（已存进 cfg）", tostring(side)))
end

--- 记一下 LP 读数有没有在动。
--- 创造类宝珠（阿蒙克那种「始终存储等同上限」）读出来永远是同一个数，
--- 这时候「LP 有没有掉」就不能用来判断祭品吃没吃掉了。
--- 另外「充能很快」时读数一直在涨，差值同样会被充能抵消甚至变成负数。
local function noteLP(value)
    if value == nil then return nil end
    -- 涨 / 跌：用上一次读数做比较（充能速度快的存档要靠它判断差值可不可信）
    if S.lpLast ~= nil then
        S.lpRising = value > S.lpLast
    end
    if S.lpLast == value then
        S.lpSame = (S.lpSame or 0) + 1
    else
        S.lpSame = 0
        S.lpLast = value
    end
    S.lpPinned = (S.lpSame or 0) >= 3
    return value
end

--- 读 LP：先看配置/记住的那一面，读不到就全扫一遍（10 秒最多扫一次）
local function readLP()
    if not S.transposer then return nil end

    local side = S.cfg.side_orb
    if side ~= nil then
        local _, stack = firstSlot(side)
        local lp = stackEssence(stack)
        if lp then return noteLP(lp) end
    end

    if S.orbScannedAt and (now() - S.orbScannedAt) < 10 then return nil end
    S.orbScannedAt = now()

    local best
    for _, candidate in ipairs(ALL_SIDES) do
        if candidate ~= side then
            local okSize, size = pcall(S.transposer.getInventorySize, candidate)
            if okSize and size then
                for slot = 1, math.min(size, 9) do
                    local ok, stack = pcall(S.transposer.getStackInSlot, candidate, slot)
                    local lp = ok and stackEssence(stack)
                    if lp then
                        if not best or lp > best then best = lp end
                        rememberOrbSide(candidate)
                    end
                end
            end
        end
    end

    return noteLP(best)
end

local function pickOffering()
    local side = S.cfg.side_item_in
    if not S.transposer or side == nil then return nil end

    local slot, stack = firstSlot(side)
    if not stack then
        S.nextOffering = nil
        return nil
    end

    -- 宝珠（带 networkEssence 的东西）永远不是祭品：
    -- 一旦在这里看到它，说明「祭品缓存」和「宝珠箱」配到了同一面，
    -- 绝对不能把它当"非白名单祭品"丢垃圾箱
    if stackEssence(stack) ~= nil then
        say(t("msg_orb_in_cache"))
        S.enabled = false
        return nil
    end

    -- 祭品表没加载成功时，绝不能把东西当"非白名单"丢掉：那样会一箱一箱全扔了
    if S.offeringBroken then
        say(t("msg_offerings_missing"))
        S.enabled = false
        return nil
    end

    local info = offeringInfo(stack)
    if not info or not allowed(info) then
        if S.cfg.side_trash ~= nil then
            pcall(S.transposer.transferItem, side, S.cfg.side_trash, 64, slot)
            say(string.format(t("msg_black"),
                tostring(stack.label or stack.name), tostring(stack.name)))
        end
        return nil
    end

    local item = {
        slot = slot, name = stack.name, label = stack.label or stack.name,
        type = info.type, lp = info.lp,
        damage = stack.damage or 0,
        key = stack.name .. ":" .. tostring(stack.damage or 0),
    }
    S.nextOffering = item          -- 还没投出去的那颗：界面用它算「本颗需求 / 余量」
    return item
end

--- 把祭品塞进「投料口」那一面的容器
--- 注意：仪式吃的是「丢在主仪式石上方一格的物品实体」，塞进箱子本身不解决问题，
--- 箱子下面得接投掷器/漏斗把东西吐出来（或者干脆用投掷器当投料口）。
local function feedOffering(item)
    if S.cfg.side_feed == nil then return false, "没有设置投料口方向" end
    local ok, moved = pcall(S.transposer.transferItem, S.cfg.side_item_in, S.cfg.side_feed, 1, item.slot)
    if not ok then return false, "转运器报错：" .. tostring(moved) end
    local count = tonumber(moved) or 0
    if count <= 0 then
        return false, string.format("%s 面没有能接收物品的容器（或者已经满了）",
            sideLabel(S.cfg.side_feed))
    end
    return true
end

local function ritualOn()
    if not S.redstone or S.cfg.side_ritual == nil then return false end
    return pcall(S.redstone.setOutput, S.cfg.side_ritual, 15)
end

local function ritualOff()
    if S.redstone and S.cfg.side_ritual ~= nil then
        pcall(S.redstone.setOutput, S.cfg.side_ritual, 0)
    end
end

--=============================================================================
-- 状态机
--=============================================================================
local function setPhase(phase)
    S.phase = phase
    S.phaseAt = now()
    -- 回到待机时，下一次立刻重新读 LP（别拿上一轮缓存的）
    if phase == "idle" then S.lpAt = nil S.pickAt = nil end
    -- 进新阶段立刻重读一次机器状态，别拿上一阶段的旧数据画界面
    S.probeAt = nil
    S.dirty = true
end

--- 单颗实际消耗：优先用「真机测到的值」，没有才用祭品表里的标称值。
--- 祭品表是人工整理的，个别催化物跟仪式里真实扣的数量对不上，测一次就能纠正。
local function costOf(item)
    if not item then return 0 end
    local key = item.key or ((item.name or "?") .. ":" .. tostring(item.damage or 0))
    local measured = S.cfg.costs and tonumber(S.cfg.costs[key])
    local catalog = tonumber(item.lp) or 0
    if measured and measured > 0 then
        -- 明显超过表值的「实测」多半是把别的机器的消耗算进来了，不采信
        if catalog > 0 and measured > catalog * 1.6 then
            S.cfg.costs[key] = nil
            return catalog
        end
        return measured
    end
    return catalog
end

local function costMeasured(item)
    if not item then return false end
    local key = item.key or ((item.name or "?") .. ":" .. tostring(item.damage or 0))
    return (S.cfg.costs and S.cfg.costs[key]) ~= nil
end

--- 一次召唤要准备多少 LP：祭品 + 激活水晶那一下（每颗都要重新激活）
local function activationCost()
    return tonumber(S.cfg.activation_cost) or 0
end

local function lpNeeded(item)
    return costOf(item) + activationCost() + (tonumber(S.cfg.lp_margin) or 0)
end

--- wiki 原版脚本的兼容做法：只要 `需求 <= 当前 + 100` 就放行。
--- 这个 100 LP 的宽容度正好让「祭品需求 10亿+1、宝珠上限 10亿」这种差 1 点的情况能通过。
local LP_TOLERANCE = 100

local function lpEnough(lp, item)
    if not lp then return false end
    return lp + LP_TOLERANCE >= lpNeeded(item)
end

--- 创造类宝珠（阿蒙克）上限 10 亿，读数永远等于上限；
--- 只有「读数封顶 + 接近 10 亿」才当成创造宝珠，普通宝珠攒不动就是真的不够
local function orbCapped(lp)
    return S.lpPinned and (tonumber(lp) or 0) >= 900000000
end

--- 真正发起一轮：lp 检查在这里再兜一次底（绝不在 LP 不够时启动仪式）
--- force = true 时跳过所有 LP 检查（「强制召唤」按钮，给超上限祭品/创造宝珠用）
local function startCycle(item, force)
    if #S.miners == 0 then say(t("msg_nominer")) setPhase("error") return false end
    if not S.redstone then say(t("msg_nored")) setPhase("error") return false end
    if not S.transposer then say(t("msg_notrans")) setPhase("error") return false end

    -- 机器还在采：说明天上已经有一颗了，绝不能再召唤一颗
    if S.probe and S.probe.mining then
        say(t("msg_already_mining"))
        return false
    end

    item = item or pickOffering()
    if not item then say(t("msg_noitem")) return false end

    local lp = readLP()
    S.lp = lp

    -- LP 门槛保留：不够就不启动（这是明确要求，别删）
    if force then
        say(string.format(t("msg_force"), item.label))
        S.lpShort = nil
    elseif lp == nil then
        S.lpShort = true
        if S.cfg.require_lp ~= false then
            say(t("msg_nolp_read"))
            setPhase("no_lp")
            return false
        end
    elseif not lpEnough(lp, item) and not orbCapped(lp) then
        S.lpShort = true
        say(string.format(t("msg_low"), fmt(lpNeeded(item)), fmt(costOf(item)),
            fmt(activationCost()), fmt(lp)))
        setPhase("waiting_lp")
        return false
    end

    -- LP 读数一直不动（创造类宝珠读出来永远封顶），需求又比它大：
    -- 这种情况下「攒够」永远等不到，直接按现有量尝试，失败也没别的办法
    if not force and lp and not lpEnough(lp, item) and orbCapped(lp) then
        say(string.format(t("msg_pinned"), compact(lp), compact(lpNeeded(item))))
    end

    S.lpShort = nil
    S.lpBeforeSummon = lp      -- 记下来，落地后用 LP 差值确认祭品有没有被吃

    -- 投料口和垃圾箱配成同一面 → 等于把祭品直接扔掉，必须拦住
    if S.cfg.side_feed ~= nil and S.cfg.side_feed == S.cfg.side_trash then
        say(t("msg_feed_is_trash"))
        setPhase("error")
        return false
    end
    if S.cfg.side_feed ~= nil and S.cfg.side_feed == S.cfg.side_item_in then
        say(t("msg_feed_is_source"))
        setPhase("error")
        return false
    end

    local fed, feedErr = feedOffering(item)
    if not fed then
        say(string.format(t("msg_feed_fail"), tostring(feedErr)))
        setPhase("error")
        return false
    end

    S.offering = item
    -- 只「敲一下」：激活水晶是按红石信号工作的，信号一直挂着会持续再敲，
    -- 每敲一次就是额外 10 万 LP，还会反复投祭品。所以给短脉冲，到点立刻松手。
    ritualOn()
    S.pulseAt = now()
    S.pulseDone = false
    markRunning(item.label)   -- 标记「正在跑一颗」，异常停机时下次启动能发现
    say(string.format(t("msg_feed"), item.label, sideLabel(S.cfg.side_feed)))
    S.cycle = S.cycle + 1
    say(string.format(t("msg_cycle"), S.cycle))

    S.started = now()
    S.waitingCount = 0
    setPhase("landing")
    return true
end

local function step()
    local stamp = now()

    -- 采矿机状态不用每 tick 都读：按 probe_interval 来；
    -- 落地/启动要抢时间，开采中可以放慢（减轻 MC 主线程负担）
    local interval = tonumber(S.cfg.probe_interval) or 2.0
    if S.phase == "landing" or S.phase == "starting" then
        interval = math.min(interval, 1.0)
    elseif S.phase == "mining" then
        interval = math.min(interval, tonumber(S.cfg.progress_interval) or 5.0)
    end
    if not S.probeAt or stamp - S.probeAt >= interval then
        S.probe = probe()
        S.probeAt = stamp
    end

    -- 异常停机恢复：只读状态，不动红石、不召唤，等玩家按空格确认
    if S.phase == "recover" then return end

    if S.phase == "landing" then
        -- 脉冲到点就松手：一顆只敲一次
        if not S.pulseDone then
            if now() - (S.pulseAt or 0) >= (tonumber(S.cfg.pulse_len) or 0.5) then
                ritualOff()
                S.pulseDone = true
            end
        end

        if now() - S.phaseAt >= (tonumber(S.cfg.land_delay) or 12) then
            ritualOff()

            -- LP 差值只当「参考日志」：这 12 秒里网络掉了多少，可能混进别的消耗
            -- （其它仪式/祭坛/充能）。默认不拿它判断召唤成没成功（verify_lp = false），
            -- 成功与否交给采矿机状态，避免各种环境因素造成误判。
            local lpNow = readLP()
            local spent
            if lpNow and S.lpBeforeSummon then
                spent = S.lpBeforeSummon - lpNow
            end
            local catalog = (S.offering and tonumber(S.offering.lp)) or 0

            if spent and spent > 0 then
                say(string.format(t("msg_lp_delta"),
                    compact(S.lpBeforeSummon), compact(lpNow), compact(spent)))
            end

            if not S.cfg.verify_lp then
                say(t("msg_landed"))
                setPhase("starting")
                return
            end

            -- 创造宝珠读出来永远一个数：LP 差值不能用来判断祭品吃没吃掉，直接等采矿机
            if orbCapped(S.lpBeforeSummon) then
                say(t("msg_pinned_skip"))
                setPhase("starting")
                return
            end

            -- LP 正在充能（读数在涨）或者这段时间净涨：差值被充能盖住了，不能用来判断
            if S.lpRising or (spent and spent < 0) then
                say(t("msg_lp_rising"))
                setPhase("starting")
                return
            end

            if spent and catalog > 0 and spent >= catalog * 0.5 then
                -- 只有「量到的差值」落在表值的 0.85~1.6 倍之间才认为是同一笔消耗；
                -- 超出这个范围说明还有别的机器在扣 LP（或多个仪式一起响），别拿它改表
                local plausible = spent >= catalog * 0.85 and spent <= catalog * 1.6
                if plausible and S.offering then
                    local key = S.offering.key or ((S.offering.name or "?") .. ":" .. tostring(S.offering.damage or 0))
                    S.costVotes = S.costVotes or {}
                    local vote = S.costVotes[key]
                    if not vote or math.abs(vote - spent) > spent * 0.1 then
                        S.costVotes[key] = spent          -- 第一次：先记一笔，不下结论
                    else
                        -- 连续两次量到差不多的值，才写进 cfg
                        S.cfg.costs = S.cfg.costs or {}
                        if math.abs((S.cfg.costs[key] or 0) - spent) > spent * 0.05 then
                            S.cfg.costs[key] = math.floor(spent)
                            saveConfig()
                            say(string.format(t("msg_cost_fixed"), S.offering.label,
                                compact(spent), compact(catalog)))
                        end
                    end
                elseif spent > catalog * 1.6 then
                    say(string.format(t("msg_cost_suspect"), compact(spent), compact(catalog)))
                end
                say(t("msg_summon_ok"))
                setPhase("starting")
            elseif spent and catalog > 0 then
                say(t("msg_summon_fail"))
                setPhase("error")
            else
                -- 读不到 LP 就退回原来那套：等采矿机自己动
                say(t("msg_landed"))
                setPhase("starting")
            end
        end
        return
    end

    if S.phase == "starting" then
        if S.probe.mining then
            say(t("msg_started"))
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
                say(t("msg_giveup"))
                S.retries = 0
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

        -- 采集间隔大时少等几次，别让「采完之后到下一颗」空太久：
        -- 5 秒一采 → 2 次（约 10 秒）就算采完；快采样时仍要 3 次以防抖
        local needSamples = ((tonumber(S.cfg.progress_interval) or 5) >= 3) and 2 or 3
        if S.waitingCount >= needSamples then
            local spent = now() - S.started
            S.lastDuration = spent
            S.waitingCount = 0
            clearRunning()      -- 这一颗正常收尾，去掉异常停机标记
            say(string.format(t("msg_done"), clock(spent)))
            -- 采完立刻重读一次 LP：仪式刚扣过，界面上的「灵魂网络 / 余量」要跟着更新
            S.lp = readLP()
            S.lpAt = now()
            setPhase("idle")
            return
        end

        if now() - S.started > (tonumber(S.cfg.mine_timeout) or 3600) then
            say(string.format(t("msg_stall"), clock(now() - S.started)))
            setPhase("error")
        end
        return
    end

    -- 待机 / 等 LP：定期重新评估（LP 一够就立刻开工）
    if not S.enabled then return end

    -- 空箱子检查是最费组件调用的一项（整箱扫一遍），待机时按 pick_interval 查就够
    local pickGap = tonumber(S.cfg.pick_interval) or 2.0
    if S.pickAt and stamp - S.pickAt < pickGap then return end
    S.pickAt = stamp

    local item = pickOffering()
    if not item then
        if S.phase ~= "idle" then setPhase("idle") end
        return
    end

    -- LP 也不用每 tick 读：按 lp_interval，刚回到待机时强制读一次
    local lpGap = tonumber(S.cfg.lp_interval) or 3.0
    if not S.lpAt or stamp - S.lpAt >= lpGap then
        S.lp = readLP()
        S.lpAt = stamp
    end
    local lp = S.lp

    -- LP 门槛：不够就停在「LP 不足」等充能（明确要求，别改成放行）
    if lp == nil and S.cfg.require_lp ~= false then
        if S.phase ~= "no_lp" then
            say(t("msg_nolp_read"))
            setPhase("no_lp")
        end
        return
    end

    -- 创造宝珠读数永远封顶：这种情况等不到「攒够」，直接放行让 startCycle 决定
    if lp and not lpEnough(lp, item) and not orbCapped(lp) then
        -- 读数已经贴着 10 亿上限、但还没攒够 3 次确认：先别喊不足，免得创造宝珠开机时误报一次
        if (tonumber(lp) or 0) >= 900000000 and (S.lpSame or 0) < 3 then return end
        S.lpShort = true
        if S.phase ~= "waiting_lp" then
            say(string.format(t("msg_low"), fmt(lpNeeded(item)), fmt(costOf(item)),
                fmt(activationCost()), fmt(lp)))
            setPhase("waiting_lp")
        end
        return
    end

    S.lpShort = nil
    if S.phase ~= "idle" then setPhase("idle") end
    startCycle(item)
end

--=============================================================================
-- 布局
--=============================================================================
local LAYOUT = {}

local function relayout()
    W, H = gpu.getResolution()
    painter:sync()

    local headerH = 1
    local bodyY = headerH + 1
    local bodyH = H - headerH

    local leftW = 38
    local twoColumn = (W >= 92 and bodyH >= 16)

    if twoColumn then
        leftW = clamp(math.floor(W * 0.40), 34, 46)
        local statusH = clamp(13, 10, bodyH - 5)
        LAYOUT.header = rect(1, 1, W, 1)
        LAYOUT.status = rect(1, bodyY, leftW, statusH)
        LAYOUT.actions = rect(1, bodyY + statusH, leftW, bodyH - statusH)
        LAYOUT.log = rect(leftW + 2, bodyY, W - leftW - 1, bodyH)
    else
        local statusH = clamp(bodyH - 8, 8, 13)
        LAYOUT.header = rect(1, 1, W, 1)
        LAYOUT.status = rect(1, bodyY, W, statusH)
        LAYOUT.actions = nil
        LAYOUT.log = rect(1, bodyY + statusH, W, bodyH - statusH)
    end
end

--=============================================================================
-- 组件
--=============================================================================
--=============================================================================
-- 设置页
--=============================================================================
-- SIDE_LABELS / sideLabel 挪到文件前面了（投料失败提示要用）

-- 方向循环表：SIDE_NONE 表示「未接」，其余是 sides 的值。
-- 必须是稠密数组（不能有 nil 洞），否则 ipairs / # 会在洞里停住；
-- 也不能拿 0 当「未接」—— sides.down 就是 0，会撞车。
local SIDE_NONE = "none"
local SIDE_CYCLE = { SIDE_NONE, sides.down, sides.up, sides.north, sides.south, sides.west, sides.east }

local FIELDS = {
    { kind = "header", label = { "红石 IO", "Redstone IO" } },
    { key = "side_ritual",      label = { "仪式输出", "ritual out" }, kind = "side" },

    { kind = "header", label = { "转运器", "Transposer" } },
    { key = "side_item_in",     label = { "祭品缓存", "offering cache" }, kind = "side" },
    { key = "side_feed",        label = { "投料口", "ritual feed" }, kind = "side" },
    { key = "side_trash",       label = { "垃圾箱", "trash" }, kind = "side" },
    { key = "side_orb",         label = { "宝珠箱", "orb chest" }, kind = "side" },

    { kind = "header", label = { "运行参数", "Run params" } },
    { key = "require_lp",       label = { "必须读到 LP", "require LP" }, kind = "bool" },
    { key = "verify_lp",        label = { "用 LP 校验召唤", "verify by LP" }, kind = "bool" },
    { key = "lp_margin",        label = { "LP 余量", "LP margin" }, kind = "num", step = 1000, min = 0, max = 1e9 },
    { key = "activation_cost",  label = { "单次激活 (LP)", "activation (LP)" }, kind = "num", step = 10000, min = 0, max = 10000000 },
    { key = "pulse_len",        label = { "脉冲时长 (秒)", "pulse length (s)" }, kind = "num", step = 0.1, min = 0.1, max = 5 },
    { key = "land_delay",       label = { "落地等待 (秒)", "land delay (s)" }, kind = "num", step = 1, min = 1, max = 120 },
    { key = "start_timeout",    label = { "启动超时 (秒)", "start timeout (s)" }, kind = "num", step = 5, min = 10, max = 600 },
    { key = "mine_timeout",     label = { "开采超时 (秒)", "mine timeout (s)" }, kind = "num", step = 60, min = 60, max = 86400 },
    { key = "ritual_retry",     label = { "启动重试次数", "retry count" }, kind = "num", step = 1, min = 0, max = 10 },
    { key = "probe_interval",   label = { "扫描间隔 (秒)", "probe interval (s)" }, kind = "num", step = 0.5, min = 0.5, max = 30 },
    { key = "progress_interval", label = { "开采读数 (秒)", "mining read (s)" }, kind = "num", step = 1, min = 1, max = 30 },
    { key = "pick_interval",   label = { "查箱间隔 (秒)", "chest check (s)" }, kind = "num", step = 1, min = 1, max = 30 },
    { key = "lp_interval",      label = { "LP 读取间隔 (秒)", "LP interval (s)" }, kind = "num", step = 0.5, min = 0.5, max = 30 },
    { key = "keep_miner_on",    label = { "退出时保留采矿机", "keep miner on quit" }, kind = "bool" },
    { key = "lang",             label = { "界面语言", "language" }, kind = "lang" },
}

local function fieldLabel(field)
    local lang = (S.cfg.lang == "en") and 2 or 1
    return field.label[lang] or field.label[1]
end

local function isHeader(field)
    return field and field.kind == "header"
end

--- 上下移动光标时跳过分组标题
local function moveField(delta)
    local index = S.sfield
    for _ = 1, #FIELDS do
        index = index + delta
        if index < 1 then index = #FIELDS end
        if index > #FIELDS then index = 1 end
        if not isHeader(FIELDS[index]) then
            S.sfield = index
            break
        end
    end
    S.dirty = true
end

--- 把光标放在第一个可选行上
local function resetFieldCursor()
    for index, field in ipairs(FIELDS) do
        if not isHeader(field) then S.sfield = index return end
    end
    S.sfield = 1
end

local function fieldText(field)
    local value = S.cfg[field.key]
    if field.kind == "side" then return sideLabel(value) end
    if field.kind == "bool" then return value and t("on") or t("off") end
    if field.kind == "lang" then return (value == "en") and "English" or "中文" end
    if field.kind == "num" then
        value = tonumber(value) or 0
        if value >= 1000 then return compact(value) end
        return (value % 1 == 0) and tostring(math.floor(value)) or string.format("%.1f", value)
    end
    return tostring(value)
end

--- 左右调整：数字加减、方向/模式/开关循环
local function adjustField(delta)
    local field = FIELDS[S.sfield]
    if not field or isHeader(field) then return end

    if field.kind == "side" then
        -- 注意：这里用的是「稠密数组 + 0 表示未接」，不能放 nil ——
        -- 数组里有 nil 时 ipairs / # 都会在洞里停下，之前就是因此只能切到相邻一个值
        local current = S.cfg[field.key] or SIDE_NONE
        local index = 1
        for i = 1, #SIDE_CYCLE do
            if SIDE_CYCLE[i] == current then index = i break end
        end
        index = ((index - 1 + delta) % #SIDE_CYCLE) + 1
        local value = SIDE_CYCLE[index]
        S.cfg[field.key] = (value == SIDE_NONE) and nil or value
    elseif field.kind == "bool" then
        S.cfg[field.key] = not S.cfg[field.key]
    elseif field.kind == "lang" then
        S.cfg.lang = (S.cfg.lang == "en") and "zh" or "en"
    elseif field.kind == "num" then
        local value = (tonumber(S.cfg[field.key]) or 0) + (field.step or 1) * delta
        value = clamp(value, field.min or 0, field.max or 1e9)
        S.cfg[field.key] = value
    end

    saveConfig()
    S.dirty = true
end

--- 回车：数字字段进入编辑，其余等同右调
local function fieldEnter()
    local field = FIELDS[S.sfield]
    if not field or isHeader(field) then return end
    if field.kind == "num" then
        -- fresh：第一次敲数字直接替换掉旧值，不用先删
        S.edit = { text = tostring(tonumber(S.cfg[field.key]) or 0), fresh = true }
    else
        adjustField(1)
    end
    S.dirty = true
end

local function commitEdit()
    local field = FIELDS[S.sfield]
    local value = tonumber(S.edit and S.edit.text or "")
    if field and value then
        S.cfg[field.key] = clamp(value, field.min or 0, field.max or 1e9)
        saveConfig()
    end
    S.edit = nil
    S.dirty = true
end

local function editKey(code, char)
    local text = S.edit.text
    -- 退格：LWJGL 的 KEY_BACK 是 14，个别环境给 8
    if code == 14 or code == 8 then
        S.edit.text = text:sub(1, -2)
        S.edit.fresh = false
    elseif char and char:match("^[%d%.]$") then
        if S.edit.fresh then
            S.edit.text = char
            S.edit.fresh = false
        elseif #text < 12 then
            S.edit.text = text .. char
        end
    end
    S.dirty = true
end

local function settingsComponent()
    -- 卡片：上下边框 + 字段区 + 一行提示。宽度按「标签列 + 值列」算，别拉太宽，
    -- 否则标签在左、值甩到最右边，中间一大片空白很难看
    local box = cardRect(math.min(W - 4, 36), math.min(#FIELDS + 2, H - 2))
    if not box or box.w < 30 or box.h < 6 then return nil end

    local function fingerprint()
        local parts = { tostring(S.cfg.lang), tostring(box.w), tostring(box.h),
            tostring(S.sfield), tostring(S.edit and S.edit.text or "") }
        for _, field in ipairs(FIELDS) do
            parts[#parts + 1] = tostring(S.cfg[field.key])
        end
        return table.concat(parts, "|")
    end

    local function draw()
        painter:panel(box, t("p_settings"))

        local x = box.x + 2
        local width = box.w - 4
        -- 标签列 + 值列紧挨着，值在值列里右对齐（值列不占满，免得中间一大片空白）
        local labelW = clamp(math.floor(width * 0.62), 16, 20)
        local valueW = math.min(12, math.max(6, width - labelW))

        -- 字段区：上下边框之间
        local rows = math.max(1, box.h - 2)
        local first = clamp(S.sfield - rows + 1, 1, math.max(1, #FIELDS - rows + 1))

        local y = box.y + 1
        for index = first, math.min(#FIELDS, first + rows - 1) do
            local field = FIELDS[index]

            if isHeader(field) then
                -- 分组标题：一行分隔线，不可选中
                local label = " " .. fieldLabel(field) .. " "
                local used = painter:measure("──") + painter:measure(label)
                painter:text(x, y, "──" .. label .. string.rep("─", math.max(0, width - used)),
                    "accent", "surface", width)
                y = y + 1
            else
                local selected = (index == S.sfield)
                local bg = selected and "cellSelected" or "surface"

                -- 底色只在「这一行的底色变了」时重铺：
                -- 否则滚动以后旧的高亮行没人擦，会留一条残影
                S.rowBg = S.rowBg or {}
                if S.rowBg[index] ~= bg then
                    painter:fill(rect(box.x + 1, y, box.w - 2, 1), bg)
                    S.rowBg[index] = bg
                end

                painter:text(x, y, (selected and "> " or "  ") .. fieldLabel(field),
                    selected and "accent" or "text", bg, labelW)

                local value
                if selected and S.edit then
                    value = S.edit.text .. "_"
                else
                    value = fieldText(field)
                end
                painter:textRight(x + labelW, y, valueW, value,
                    selected and (S.edit and "warning" or "accent") or "muted", bg)
                y = y + 1
            end
        end

        -- 提示放到屏幕最下面一行，卡片本身保持紧凑
        local hint = t("set_hint")
        local hintX = math.max(1, math.floor((W - painter:measure(hint)) / 2) + 1)
        painter:text(hintX, H, hint, "muted", "canvas", W - hintX + 1)
    end

    return { key = "settings", rect = box, fingerprint = fingerprint, draw = draw }
end

local PHASE_KEY = {
    idle = "st_idle", landing = "st_landing", starting = "st_starting",
    mining = "st_mining", error = "st_error",
    waiting_lp = "st_lp_short", no_lp = "st_no_lp",
    recover = "st_recover",
}

local function phaseText()
    if S.phase == "recover" then return t("st_recover"), "danger" end
    if not S.enabled then return t("st_stopped"), "muted" end
    local key = PHASE_KEY[S.phase] or "st_idle"
    local role = (S.phase == "error" or S.phase == "recover") and "danger"
        or (S.phase == "mining") and "success"
        or (S.phase == "waiting_lp") and "warning"
        or (S.phase == "no_lp") and "danger"
        or (S.phase == "idle") and "muted" or "accent"
    return t(key), role
end

local function headerComponent()
    local box = LAYOUT.header
    if not box then return nil end

    local function fingerprint()
        return table.concat({
            tostring(S.cfg.lang), tostring(box.w), tostring(S.enabled),
            tostring(S.phase), tostring(#S.logs), tostring(S.page),
        }, "|")
    end

    local function draw()
        painter:backdrop(box, "menu")
        painter:text(1, 1, " " .. t("app") .. " " .. VERSION, "muted", "menu")
        local hint
        if S.page == "settings" then
            hint = t("set_hint")
        else
            hint = (box.w >= 78) and t("hint") or t("hint_short")
        end
        -- 顶栏提示自己算起点右对齐（不要用 textRight 铺满整行，会把左边的标题擦掉）
        local hintW = painter:measure(hint)
        local hintX = math.max(1, box.w - hintW)
        painter:text(hintX, 1, hint, "muted", "menu", box.w - hintX + 1)
    end

    return { key = "header", rect = box, fingerprint = fingerprint, draw = draw }
end

local function statusComponent()
    local box = LAYOUT.status
    if not box or box.w < 20 or box.h < 6 then return nil end

    local function fingerprint()
        local probeInfo = S.probe or {}
        local item = S.offering or S.nextOffering
        return table.concat({
            tostring(S.cfg.lang), tostring(box.w), tostring(box.h), tostring(S.phase),
            tostring(S.enabled), tostring(probeInfo.prog), tostring(probeInfo.maxp),
            tostring(#S.miners), tostring(S.lp),
            tostring(item and item.label or "-"),
            tostring(S.cycle), tostring(S.lastDuration),
            tostring(S.cfg.probe_interval), tostring(S.cfg.lp_interval),
        }, "|")
    end

    local function draw()
        painter:panel(box, t("p_state"))
        local x = box.x + 2
        local width = box.w - 4
        local y = box.y + 1
        local labelW = clamp(math.floor(width * 0.34), 8, 12)

        local function row(label, value, role)
            if y > box.y + box.h - 2 then return end
            painter:text(x, y, label, "muted", "surface", labelW)
            painter:text(x + labelW, y, value, role or "text", "surface", width - labelW)
            y = y + 1
        end

        local phase, phaseRole = phaseText()
        row(t("lbl_phase"), phase, phaseRole)

        local probeInfo = S.probe or {}

        -- 不画进度条：OC 只能读到「单周期」进度（超频后周期 4 tick，只会跳 25% 台阶），
        -- 机器 GUI 里那个整体百分比没有组件接口，读不到。就老老实实显示状态 + 已采时长。
        if probeInfo.waiting then
            row(t("lbl_miner"), string.format("%d 台 · %s", #S.miners, t("lbl_waiting")), "muted")
            local elapsed = S.started and (now() - S.started) or 0
            local showElapsed = (S.phase == "landing" or S.phase == "starting" or S.phase == "mining")
            painter:text(x + labelW, y, showElapsed and string.format("%s %s",
                t("lbl_elapsed"), clock(elapsed)) or "", "muted", "surface", width - labelW)
        elseif probeInfo.active or S.phase == "mining" then
            row(t("lbl_miner"), string.format("%d 台 · %s", #S.miners, t("lbl_mining")), "success")
            local elapsed = S.started and (now() - S.started) or 0
            painter:text(x + labelW, y, string.format("%s %s", t("lbl_elapsed"), clock(elapsed)),
                "muted", "surface", width - labelW)
        else
            row(t("lbl_miner"), string.format("%d 台 · -", #S.miners), "muted")
            painter:text(x + labelW, y, "", "muted", "surface", width - labelW)
        end
        y = y + 1

        -- 「当前这颗 / 下一颗」：开采中就是正在投的那颗，待机就是缓存箱里排队的下一颗
        local item = S.offering or S.nextOffering

        row(t("lbl_lp"), S.lp and compact(S.lp) or "-", "success")
        -- 「本颗需求」= 祭品 + 激活那一下（这两笔是这次真的会扣掉的）
        local needText = item and (compact(costOf(item) + activationCost()) .. " L") or "-"
        if item and costMeasured(item) then needText = needText .. "·实测" end
        row(t("lbl_need"), needText, "muted")

        -- 余量 = 灵魂网络 −（祭品需求 + LP 余量）：付完这颗之后还剩多少，
        -- 顺便折算成「够几颗」，比一个孤零零的大数字直观
        local left
        if S.lp and item then
            left = S.lp - lpNeeded(item)
        end
        local marginText
        if left then
            marginText = compact(left)
            local perCycle = costOf(item) + activationCost()
            if left >= 0 and perCycle > 0 then
                local count = math.floor(S.lp / perCycle)
                if count > 9999 then count = "9999+" end
                marginText = string.format("%s · 够%s颗", marginText, tostring(count))
            end
        else
            marginText = "-"
        end
        row(t("lbl_margin"), marginText,
            (left and left >= 0) and "success" or (left and "danger" or "muted"))

        -- LP 不够时把「攒到多少了」画出来，能看出还差多少
        if S.lpShort and S.lp and item then
            local need = lpNeeded(item)
            local ratio = need > 0 and (S.lp / need) or 0
            local barW = math.max(4, width - labelW)
            local filled = math.floor(barW * clamp(ratio, 0, 1))
            painter:text(x, y, t("lbl_lp_fill"), "warning", "surface", labelW)
            painter:text(x + labelW, y,
                string.rep("█", filled) .. string.rep("░", barW - filled),
                "warning", "surface", barW)
            y = y + 1
        end

        row(t("lbl_offer"), item and item.label or "-", "accent")

        local kindText = "-"
        if item then kindText = t("kind_" .. tostring(item.type or 0)) end
        row(t("lbl_kind"), kindText, "text")

        row(t("lbl_cycle"), string.format("%d 颗", S.cycle), "text")
        row(t("lbl_last"), S.lastDuration and clock(S.lastDuration) or "-", "muted")
        row(t("lbl_scan"), string.format("%.1f / %.1f / %.1fs",
            tonumber(S.cfg.probe_interval) or 2,
            tonumber(S.cfg.progress_interval) or 0.5,
            tonumber(S.cfg.lp_interval) or 3), "muted")
    end

    return { key = "status", rect = box, fingerprint = fingerprint, draw = draw }
end

local buttons = {}

local function actionsComponent()
    local box = LAYOUT.actions
    if not box or box.w < 20 or box.h < 4 then return nil end

    local function fingerprint()
        return table.concat({
            tostring(S.cfg.lang), tostring(box.w), tostring(box.h),
            tostring(S.enabled), tostring(S.phase),
        }, "|")
    end

    local function draw()
        painter:panel(box, t("p_actions"))
        buttons = {}

        local x = box.x + 2
        local y = box.y + 1
        local width = box.w - 4
        local half = math.floor((width - 1) / 2)

        local function place(defs)
            if y > box.y + box.h - 2 then return end
            local bx = x
            for _, def in ipairs(defs) do
                local w = (def.wide and width) or half
                local slot = rect(bx, y, w, 1)
                painter:button(slot, def.label, def.active, false, def.role)
                buttons[#buttons + 1] = { action = def.action, rect = slot }
                bx = bx + w + 1
            end
            y = y + 2
        end

        place({
            { label = S.enabled and t("btn_stop") or t("btn_start"), action = "toggle", active = S.enabled },
            { label = t("btn_force"), action = "force" },
        })
        place({
            { label = t("btn_rescan"), action = "rescan" },
            { label = t("btn_settings"), action = "settings" },
        })
        place({ { label = t("btn_quit"), action = "quit", wide = true, role = "danger" } })
    end

    return { key = "actions", rect = box, fingerprint = fingerprint, draw = draw }
end

local function logComponent()
    local box = LAYOUT.log
    if not box or box.w < 16 or box.h < 3 then return nil end

    local function fingerprint()
        local last = S.logs[#S.logs]
        local first = S.logs[math.max(1, #S.logs - box.h + 2)]
        return table.concat({
            tostring(S.cfg.lang), tostring(box.w), tostring(box.h), tostring(#S.logs),
            last and last.text or "", first and first.text or "",
        }, "|")
    end

    local function draw()
        painter:panel(box, t("p_log"))
        local x = box.x + 2
        local width = box.w - 4
        local rows = box.h - 2
        local from = math.max(1, #S.logs - rows + 1)
        local y = box.y + 1

        for index = from, #S.logs do
            if y > box.y + box.h - 2 then break end
            local entry = S.logs[index]
            local stamp = os.date("%H:%M", math.floor(entry.at or 0) % 86400)
            painter:text(x, y, stamp, "muted", "surface")
            painter:text(x + 6, y, entry.text, "text", "surface", width - 6)
            y = y + 1
        end
    end

    return { key = "log", rect = box, fingerprint = fingerprint, draw = draw }
end

local components = {}

local function buildComponents()
    components = {}
    if S.page == "settings" then
        local settings = settingsComponent()
        if settings then components[#components + 1] = settings end
        return
    end

    for _, factory in ipairs({ headerComponent, statusComponent, actionsComponent, logComponent }) do
        local component_ = factory()
        if component_ then components[#components + 1] = component_ end
    end
end

local function forceRedraw()
    painter:reset()
    painter:fill(rect(1, 1, W, H), "canvas")
    for _, component_ in ipairs(components) do component_.last = nil end
    S.barFilled = nil
    S.rowBg = nil          -- 整屏重画后，行底色缓存作废
end

local function render()
    painter:sync()
    for _, component_ in ipairs(components) do
        local ok, signature = pcall(component_.fingerprint)
        if not ok then signature = tostring(signature) end
        if component_.last ~= signature then
            component_.last = signature
            pcall(component_.draw)
        end
    end
end

--=============================================================================
-- 诊断
--=============================================================================
--=============================================================================
-- 输入
--=============================================================================
local function openPage(page)
    S.page = page
    S.edit = nil
    if page == "settings" then resetFieldCursor() end
    buildComponents()
    forceRedraw()
    S.dirty = true
end

local function doAction(action)
    if action == "toggle" then
        if not S.enabled and S.phase == "recover" then
            -- 玩家确认过现场了：清掉标记再继续
            clearRunning()
            S.recovered = nil
            setPhase("idle")
            S.enabled = true
            say(t("msg_recover_cleared"))
            S.dirty = true
            return
        end
        S.enabled = not S.enabled
        if S.enabled then
            if S.phase == "error" then setPhase("idle") end
            say(t("msg_run_on"))
        else
            ritualOff()
            say(t("msg_run_off"))
        end
    elseif action == "rescan" then
        say(string.format(t("msg_scan"), scan()))
    elseif action == "force" then
        -- 强制召唤：不管 LP 够不够，直接投一颗
        if not S.enabled then S.enabled = true end
        startCycle(nil, true)
    elseif action == "settings" then
        openPage("settings")
    elseif action == "quit" then
        S.running = false
    end
    S.dirty = true
end

--- 设置页的按键
local function settingsKey(code, char)
    if S.edit then
        if code == 28 or code == 156 then   -- 回车 / 小键盘回车
            commitEdit()
        elseif char == "x" or char == "X" or code == 1 then
            S.edit = nil
            S.dirty = true
        else
            editKey(code, char)
        end
        return true
    end

    -- 方向项：直接敲字母就设成那一面，不用一圈圈转；"-" 清空
    local field = FIELDS[S.sfield]
    if field and field.kind == "side" and char then
        local map = {
            d = sides.down, u = sides.up, n = sides.north,
            s = sides.south, w = sides.west, e = sides.east,
        }
        local lower = char:lower()
        if map[lower] then
            S.cfg[field.key] = map[lower]
            saveConfig()
            S.dirty = true
            return true
        elseif char == "-" then
            S.cfg[field.key] = nil
            saveConfig()
            S.dirty = true
            return true
        end
    end

    if code == 200 then                    -- ↑
        moveField(-1)
        return true
    elseif code == 208 then                -- ↓
        moveField(1)
        return true
    elseif code == 203 then                -- ←
        adjustField(-1)
        return true
    elseif code == 205 then                -- →
        adjustField(1)
        return true
    elseif code == 28 or code == 156 then  -- 回车
        fieldEnter()
        return true
    elseif char == "x" or char == "X" or code == 1 then
        saveConfig()
        openPage("main")
        return true
    end
    return false
end

--- OC 的 key_down 信号是 (address, char, code, player)：
--- 第二个参数是字符（数字码点或字符串），第三个才是键码。别弄反了。
local function normalizeKey(charArg, codeArg)
    local char = charArg
    if type(char) == "number" then
        char = (char > 0) and string.char(char) or nil
    elseif type(char) ~= "string" or char == "" then
        char = nil
    end
    return char, tonumber(codeArg) or 0
end

local function onEvent(name, address, arg1, arg2, arg3)
    if name == "key_down" then
        local char, code = normalizeKey(arg1, arg2)
        if S.page == "settings" then
            settingsKey(code, char)
            return
        end

        -- 空格：char 是 " "（码点 32），有些版本只看键码 57
        if char == " " or code == 57 then doAction("toggle")
        elseif char == "f" or char == "F" then doAction("force")
        elseif char == "r" or char == "R" then doAction("rescan")
        elseif char == "s" or char == "S" then doAction("settings")
        elseif char == "q" or char == "Q" then doAction("quit")
        end
    elseif name == "touch" then
        local x, y = arg1, arg2
        S.lastTouch = tostring(x) .. "," .. tostring(y)
        for _, button in ipairs(buttons) do
            local box = button.rect
            -- 上下各放宽一格：点偏一行也能生效（相邻按钮相隔 2 行，不会误触）
            if x >= box.x and x < box.x + box.w and y >= box.y and y <= box.y + 1 then
                S.lastTouch = S.lastTouch .. " → " .. tostring(button.action)
                doAction(button.action)
                return
            end
        end
    elseif name == "screen_resized" then
        relayout()
        buildComponents()
        forceRedraw()
    end
end

--=============================================================================
-- 主循环
--=============================================================================
--- 退出时把屏幕和配色还给终端：不然 shell 提示符会顶着一屏深色底
local function cleanup()
    ritualOff()
    if not S.cfg.keep_miner_on then setMinersAllowed(false) end

    pcall(function()
        gpu.setBackground(ORIG_BG or 0x000000)
        gpu.setForeground(ORIG_FG or 0xFFFFFF)
        gpu.fill(1, 1, W, H, " ")
    end)
    pcall(function()
        local term = require("term")
        term.clear()
        term.setCursor(1, 1)
    end)
end

local function wizard()
    -- 极简向导：直接写默认值，方向留给人改 cfg
    saveConfig()
    say(t("msg_needcfg"))
end

local function main()
    local hadConfig = loadConfig()
    loadOfferings()
    scan()

    relayout()
    buildComponents()
    forceRedraw()

    if not hadConfig then wizard() end
    setMinersAllowed(true)

    if #S.miners == 0 then say(t("msg_nominer")) end
    if not S.redstone then say(t("msg_nored")) end
    if not S.transposer then say(t("msg_notrans")) end

    -- 祭品表加载情况必须报出来：表空了会把整箱东西都当"非白名单"丢掉
    if S.offeringBroken then
        say(t("msg_offerings_missing"))
    else
        say(string.format(t("msg_offerings_ok"), S.offeringCount or 0))
    end

    -- 不自动开始：等玩家按空格 / 点「启动」
    say(t("msg_run_idle"))

    -- 打开程序就扫一次：灵魂网络 + 缓存箱里排队的下一颗（界面立刻有数字，不用等启动）
    S.lp = readLP()
    S.lpAt = now()
    if S.lp == nil then
        say(t("msg_noorb"))
    end
    -- 方向自检：祭品缓存和宝珠箱配成同一面的话，宝珠会被当成祭品，必须拦下来
    if S.cfg.side_orb ~= nil and S.cfg.side_item_in == S.cfg.side_orb then
        say(t("msg_orb_same_side"))
        S.enabled = false
    else
        S.nextOffering = pickOffering()
    end

    -- 上次没正常收尾（断电/崩溃/中途退出）：停机等玩家确认，绝不自动继续召唤
    local leftover = loadRunning()
    if leftover then
        ritualOff()                       -- 红石可能还挂着，先放开
        S.recovered = leftover
        S.probe = probe()                 -- 看看机器现在在干嘛
        setPhase("recover")
        S.enabled = false

        -- 标记文件里是 what=/at=/cycle=，别整段塞进日志（会撑爆一行被截断）
        -- 先把「空格 + 键名=」拆成换行，再逐行取值（防止值里带空格时吃穿）
        local normalized = leftover:gsub("%s([%a_][%w_]*)=", "\n%1=") .. "\n"
        local what, when = "?", nil
        for line in normalized:gmatch("([^\n]*)\n") do
            local key, value = line:match("^([%w_]+)=(.*)$")
            if key == "what" then
                what = value
            elseif key == "at" then
                local mo, d, h, mi = value:match("^%d+%-(%d%d)%-(%d%d) (%d%d):(%d%d)")
                if mo then when = string.format("%s-%s %s:%s", mo, d, h, mi) end
            end
        end
        say(string.format(when and t("msg_recover_at") or t("msg_recover"), what, when))
        say(t("msg_recover_hint"))
        if S.probe and S.probe.mining then
            say(t("msg_already_mining"))
        end
    end

    local nextState = 0
    local nextDraw = 0

    -- 画一帧；出错只记日志，绝不让异常把主循环掀掉
    -- （以前退出时那一帧如果报错，程序会直接崩在这一帧上，屏幕就停在深色界面）
    local function safeRender()
        local ok, err = pcall(render)
        if not ok then
            pcall(function() say("界面出错: " .. tostring(err)) end)
        end
    end

    while S.running do
        -- 等待时长必须是有限正数：算出来是 NaN 的话 event.pull 会一直挂着，
        -- 表现就是「点退出没反应」
        local wait = math.min(nextState, nextDraw) - now()
        if wait ~= wait or wait < 0.05 then wait = 0.05 end
        if wait > 0.5 then wait = 0.5 end

        local eventName, address, arg1, arg2, arg3 = event.pull(wait)

        if eventName then
            if eventName == "interrupted" then
                S.running = false
            else
                local ok, err = pcall(onEvent, eventName, address, arg1, arg2, arg3)
                if not ok then
                    pcall(function() say("输入处理出错: " .. tostring(err)) end)
                end
            end
            -- 退出就不要再多画一帧了，直接跳出
            if not S.running then break end
            safeRender()
            nextDraw = now() + 0.25
        end

        local stamp = now()
        if stamp >= nextState then
            if S.enabled and S.phase ~= "error" then
                local ok, err = pcall(step)
                if not ok then
                    say("状态机出错: " .. tostring(err))
                    setPhase("error")
                end
            end
            -- 脉冲期间把节拍加快到 0.25 秒，别让 0.5 秒的脉冲被拉成 1 秒
            local tick = tonumber(S.cfg.poll) or 1.0
            if S.phase == "landing" and not S.pulseDone then tick = 0.25 end
            nextState = stamp + tick
            S.dirty = true
        end

        if stamp >= nextDraw then
            safeRender()
            nextDraw = stamp + 0.5
        end
    end

    cleanup()
    print(t("msg_quit"))
end

main()
