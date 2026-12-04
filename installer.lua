--=============================================================================
-- installer.lua —— 一键安装 / 升级 MeteorMiner
--
-- 用法（在游戏里的 OC 电脑上）：
--   wget https://raw.githubusercontent.com/walksQAQ/tst-meteor/master/installer.lua /home/installer.lua
--   /home/installer.lua
--
-- 参数：
--   --run           装完直接运行
--   --dry           只下载和校验，不覆盖
--   --mirror        从镜像开始试（跳过直连）
--   --all           连慢通道一起试（gitmirror / 旧镜像）
--   --channel=名字   直接走指定通道：direct | jsdelivr | ghproxy
--
-- 默认只试 3 条通道（直连 / jsDelivr / ghproxy），每条最多试 2 个仓库组合，
-- 超时立刻换下一条 —— 正常情况下最多等一次超时。
--=============================================================================

local computer = require("computer")

local USER = "walksQAQ"

-- 仓库 + 分支组合（只试前两个，除非 --all）
local CANDIDATES = {
    { repo = "tst-meteor", branch = "master" },
    { repo = "tst-meteor", branch = "main" },
    { repo = "gtnh-tst-meteor", branch = "master" },
    { repo = "gtnh-tst-meteor", branch = "main" },
}

-- 下载通道（%s = 用户、仓库、分支、文件名）
local TEMPLATES = {
    { id = "direct",   name = "直连",     url = "https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { id = "jsdelivr", name = "jsDelivr", url = "https://cdn.jsdelivr.net/gh/%s/%s@%s/%s" },
    { id = "ghproxy",  name = "ghproxy",  url = "https://ghproxy.net/https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { id = "gitmirror", name = "gitmirror", url = "https://raw.gitmirror.com/%s/%s/%s/%s", slow = true },
    { id = "old",      name = "旧镜像",   url = "https://github.xutongxin.me/https://raw.githubusercontent.com/%s/%s/%s/%s", slow = true },
}

local FILES = { "MeteorMiner.lua", "offerings.lua" }

local args = { ... }
local function has(flag)
    for _, value in ipairs(args) do if value == flag then return true end end
    return false
end
local function valueOf(prefix)
    for _, value in ipairs(args) do
        if value:sub(1, #prefix + 1) == prefix .. "=" then return value:sub(#prefix + 2) end
    end
    return nil
end

local MIRROR_FIRST = has("--mirror")
local DRY = has("--dry")
local RUN_AFTER = has("--run")
local TRY_ALL = has("--all")
local ONLY_CHANNEL = valueOf("--channel")

local RESOLVED     -- { template = i, candidate = j }
local failures = {}

local function buildUrl(templateIndex, candidateIndex, name)
    local template = TEMPLATES[templateIndex]
    local candidate = CANDIDATES[candidateIndex]
    return string.format(template.url, USER, candidate.repo, candidate.branch, name)
end

local function channelOrder()
    local order = {}
    for index, template in ipairs(TEMPLATES) do
        local wanted = true
        if ONLY_CHANNEL then
            wanted = (template.id == ONLY_CHANNEL)
        elseif template.slow and not TRY_ALL then
            wanted = false
        end
        if wanted then order[#order + 1] = index end
    end

    -- --mirror：把直连挪到最后
    if MIRROR_FIRST and not ONLY_CHANNEL and order[1] == 1 then
        table.remove(order, 1)
        order[#order + 1] = 1
    end
    return order
end

--- 下载并校验；返回 tmp, size 或者 nil, 原因, 类型("network"|"http"|"content")
local function download(url, name)
    local tmp = "/tmp/" .. name
    os.remove(tmp)

    local ok, err = pcall(function()
        local handle, message = require("internet").request(url)
        if not handle then error(message or "request failed") end

        local chunks = {}
        while true do
            local chunk, reason = handle.read()
            if not chunk then
                if reason then error(reason) end
                break
            end
            chunks[#chunks + 1] = chunk
        end

        local body = table.concat(chunks)
        if body == "" then error("空响应") end

        local file = assert(io.open(tmp, "wb"))
        file:write(body)
        file:close()
    end)

    if not ok then
        local message = tostring(err)
        local lower = message:lower()
        local kind = "http"
        if lower:find("timed out", 1, true) or lower:find("timeout", 1, true)
            or lower:find("connect", 1, true) or lower:find("refused", 1, true)
            or lower:find("host", 1, true) or lower:find("resolve", 1, true) then
            kind = "network"
        end
        return nil, message, kind
    end

    local chunk, compileErr = loadfile(tmp)
    if not chunk then
        local head = "?"
        pcall(function()
            local file = assert(io.open(tmp, "r"))
            head = (file:read("*a") or "?"):sub(1, 40)
            file:close()
        end)
        return nil, "内容不是 Lua（" .. head:gsub("%s+", " ") .. "）", "content"
    end

    local size = 0
    pcall(function()
        local file = assert(io.open(tmp, "rb"))
        size = #file:read("*a")
        file:close()
    end)
    if size < 200 then return nil, "内容太短（" .. tostring(size) .. " 字节）", "content" end

    return tmp, size
end

--- 下载某个文件：在「通道 × 仓库组合」里找一条能走通的路
local function fetch(name)
    if RESOLVED then
        local url = buildUrl(RESOLVED.template, RESOLVED.candidate, name)
        local tmp, info = download(url, name)
        if tmp then
            print(string.format("  [%s] 直接命中", TEMPLATES[RESOLVED.template].name))
            return tmp, info, url
        end
        failures[#failures + 1] = url .. " → " .. tostring(info)
        RESOLVED = nil
    end

    local maxCandidates = TRY_ALL and #CANDIDATES or 2

    for _, templateIndex in ipairs(channelOrder()) do
        local channel = TEMPLATES[templateIndex]
        local outletDead = false

        for candidateIndex = 1, maxCandidates do
            local url = buildUrl(templateIndex, candidateIndex, name)
            io.write(string.format("  [%s] 试 %s/%s … ", channel.name,
                CANDIDATES[candidateIndex].repo, CANDIDATES[candidateIndex].branch))

            local started = computer.uptime()
            local tmp, info, kind = download(url, name)
            local spent = computer.uptime() - started

            if tmp then
                print(string.format("成功（%.1f 秒，%d 字节）", spent, info))
                RESOLVED = { template = templateIndex, candidate = candidateIndex }
                return tmp, info, url
            end

            print(string.format("失败（%.1f 秒）", spent))
            failures[#failures + 1] = url .. " → " .. tostring(info)

            if kind == "network" then
                outletDead = true
                break
            end
        end

        if outletDead then
            print(string.format("  [%s] 连不上，换下一条通道", channel.name))
        end
    end

    return nil, failures
end

local function install(name, tmp)
    local target = "/home/" .. name

    if DRY then
        print(string.format("[dry] %s -> %s", tmp, target))
        return true
    end

    local okFs, fs = pcall(require, "filesystem")
    if okFs and fs and fs.exists(target) then
        pcall(function() os.remove(target .. ".bak") end)
        pcall(function() fs.copy(target, target .. ".bak") end)
    end

    local source = assert(io.open(tmp, "rb"))
    local body = source:read("*a")
    source:close()

    local file = assert(io.open(target, "wb"))
    file:write(body)
    file:close()

    local check = assert(io.open(target, "rb"))
    local written = #check:read("*a")
    check:close()
    if written ~= #body then
        error(string.format("写入 %s 校验失败（%d != %d）", target, written, #body))
    end
    return true
end

local function main()
    print("== MeteorMiner 安装器 ==")
    local order = channelOrder()
    local names = {}
    for _, index in ipairs(order) do names[#names + 1] = TEMPLATES[index].name end
    print(string.format("用户 %s，通道：%s", USER, table.concat(names, " → ")))

    for _, name in ipairs(FILES) do
        print("下载 " .. name .. "：")
        local tmp, info, url = fetch(name)

        if not tmp then
            print("失败。试过这些地址：")
            for _, line in ipairs(info) do print("  " .. line) end
            print("")
            print("怎么办：")
            print("  · 先确认仓库有内容：git push -u origin master")
            print("  · 网络出不去：/home/installer.lua --mirror")
            print("  · 还是不行就手动指定通道：/home/installer.lua --channel=ghproxy")
            return
        end

        print("  来源 " .. url)

        local ok, err = pcall(install, name, tmp)
        if not ok then
            print("安装失败: " .. tostring(err))
            return
        end
    end

    print("完成。运行：MeteorMiner")
    if RUN_AFTER then
        os.execute("MeteorMiner")
    end
end

main()
