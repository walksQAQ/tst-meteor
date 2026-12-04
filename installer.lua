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
-- 下载直接在内存里校验（load），不再落 /tmp 临时文件 ——
-- 老写法「写临时文件 + loadfile 校验」遇到空文件也会编译通过，
-- 结果报成「内容太短（0 字节）」，很难看出真正原因。
--=============================================================================

local computer = require("computer")
local okFs, fs = pcall(require, "filesystem")

local USER = "walksQAQ"

-- 仓库 + 分支组合（默认只试前两个，--all 才全试）
local CANDIDATES = {
    { repo = "tst-meteor", branch = "master" },
    { repo = "tst-meteor", branch = "main" },
    { repo = "gtnh-tst-meteor", branch = "master" },
    { repo = "gtnh-tst-meteor", branch = "main" },
}

-- 下载通道（%s = 用户、仓库、分支、文件名）
local TEMPLATES = {
    { id = "direct",    name = "直连",      url = "https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { id = "jsdelivr",  name = "jsDelivr",  url = "https://cdn.jsdelivr.net/gh/%s/%s@%s/%s" },
    { id = "ghproxy",   name = "ghproxy",   url = "https://ghproxy.net/https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { id = "gitmirror", name = "gitmirror", url = "https://raw.gitmirror.com/%s/%s/%s/%s", slow = true },
    { id = "old",       name = "旧镜像",    url = "https://github.xutongxin.me/https://raw.githubusercontent.com/%s/%s/%s/%s", slow = true },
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

local RESOLVED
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
    if MIRROR_FIRST and not ONLY_CHANNEL and order[1] == 1 then
        table.remove(order, 1)
        order[#order + 1] = 1
    end
    return order
end

--- 下载成字符串；返回 body 或 nil, 原因, 类型("network"|"http"|"content")
local function download(url, name)
    local ok, body = pcall(function()
        local handle, message = require("internet").request(url)
        if not handle then error(message or "request failed") end

        local chunks, total = {}, 0
        while true do
            local chunk, reason = handle.read()
            if not chunk then
                if reason then error(reason) end
                break
            end
            if #chunk > 0 then
                chunks[#chunks + 1] = chunk
                total = total + #chunk
            end
        end

        if total == 0 then error("空响应") end
        return table.concat(chunks)
    end)

    if not ok then
        local message = tostring(body)
        local lower = message:lower()
        local kind = "http"
        if lower:find("timed out", 1, true) or lower:find("timeout", 1, true)
            or lower:find("connect", 1, true) or lower:find("refused", 1, true)
            or lower:find("handshake", 1, true) or lower:find("host", 1, true)
            or lower:find("resolve", 1, true) then
            kind = "network"
        end
        return nil, message, kind
    end

    -- 内存里就校验：大小合理、能编译（404 页面编译不过）
    if #body < 200 then
        return nil, string.format("内容太短（%d 字节）", #body), "content"
    end
    local chunk, compileErr = (loadstring or load)(body, "=" .. name)
    if not chunk then
        return nil, "不是有效的 Lua（多半是 404 页面）：" .. tostring(compileErr):sub(1, 60), "content"
    end

    return body
end

--- 下载某个文件：在「通道 × 仓库组合」里找一条能走通的路
local function fetch(name)
    if RESOLVED then
        local url = buildUrl(RESOLVED.template, RESOLVED.candidate, name)
        local body, info = download(url, name)
        if body then
            print(string.format("  [%s] 直接命中（%d 字节）", TEMPLATES[RESOLVED.template].name, #body))
            return body, url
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
            local body, info, kind = download(url, name)
            local spent = computer.uptime() - started

            if body then
                print(string.format("成功（%.1f 秒，%d 字节）", spent, #body))
                RESOLVED = { template = templateIndex, candidate = candidateIndex }
                return body, url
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

local function install(name, body)
    local target = "/home/" .. name

    if DRY then
        print(string.format("[dry] %d 字节 -> %s", #body, target))
        return true
    end

    -- 空间检查：OC 的盘很小，写不下时给个明白话
    if okFs and fs and fs.spaceTotal then
        local okSpace, total, used = pcall(function()
            return fs.spaceTotal("/home"), fs.spaceUsed("/home")
        end)
        if okSpace and total and used then
            local free = total - used
            if #body > free then
                error(string.format("磁盘空间不够：要 %d 字节，只剩 %d 字节", #body, free))
            end
        end
    end

    if okFs and fs and fs.exists and fs.exists(target) then
        pcall(function() os.remove(target .. ".bak") end)
        pcall(function() fs.copy(target, target .. ".bak") end)
    end

    local file, openErr = io.open(target, "wb")
    if not file then error("打不开 " .. target .. "：" .. tostring(openErr)) end
    local okWrite, writeErr = pcall(function()
        file:write(body)
    end)
    pcall(function() file:close() end)
    if not okWrite then error("写入失败：" .. tostring(writeErr)) end

    -- 回读校验
    local check = io.open(target, "rb")
    if not check then error("写完之后打不开 " .. target) end
    local readBack = check:read("*a") or ""
    check:close()

    if #readBack ~= #body then
        pcall(function() os.remove(target) end)
        error(string.format("写入校验失败（%d / %d 字节），已回滚", #readBack, #body))
    end
    return true
end

--- 读本地文件开头的版本号（用于显示「原来是哪个版本」）
local function localVersion(name)
    local file = io.open("/home/" .. name, "r")
    if not file then return nil end
    local head = file:read(4096) or ""
    file:close()
    return head:match('VERSION%s*=%s*"([^"]+)"')
end

--- 从下载内容里认出这是什么版本 / 有多少条祭品
local function describe(name, body)
    if name == "MeteorMiner.lua" then
        local version = body:match('VERSION%s*=%s*"([^"]+)"')
        if not version then return nil end
        local old = localVersion(name)
        if old and old ~= version then
            return string.format("版本 %s（原来是 %s）", version, old)
        elseif old then
            return string.format("版本 %s（已是最新）", version)
        end
        return string.format("版本 %s", version)
    elseif name == "offerings.lua" then
        local _, entries = body:gsub('%["[^"]+"%]%s*=%s*{', "")
        if entries > 0 then return string.format("祭品表 %d 条", entries) end
        return nil
    end
    return nil
end

local function main()
    print("== MeteorMiner 安装器 ==")
    local names = {}
    for _, index in ipairs(channelOrder()) do names[#names + 1] = TEMPLATES[index].name end
    print(string.format("用户 %s，通道：%s", USER, table.concat(names, " → ")))

    local installedVersion

    for _, name in ipairs(FILES) do
        print("下载 " .. name .. "：")
        local body, url = fetch(name)

        if not body then
            print("失败。试过这些地址：")
            for _, line in ipairs(failures) do print("  " .. line) end
            print("")
            print("怎么办：")
            print("  · 仓库没内容 → git push -u origin master")
            print("  · 网络出不去 → /home/installer.lua --mirror")
            print("  · 指定通道   → /home/installer.lua --channel=ghproxy")
            return
        end

        print("  来源 " .. url)

        -- 下载完先亮出版本，装之前就知道要装的是什么
        local description = describe(name, body)
        if description then print("  " .. description) end
        if name == "MeteorMiner.lua" then
            installedVersion = body:match('VERSION%s*=%s*"([^"]+)"') or installedVersion
        end

        local ok, err = pcall(install, name, body)
        if not ok then
            print("安装失败：" .. tostring(err))
            return
        end
    end

    if installedVersion then
        print(string.format("完成，已安装 %s。运行：MeteorMiner", installedVersion))
    else
        print("完成。运行：MeteorMiner")
    end
    if RUN_AFTER then
        os.execute("MeteorMiner")
    end
end

main()
