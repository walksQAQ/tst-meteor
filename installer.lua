--=============================================================================
-- installer.lua —— 一键安装 / 升级 MeteorMiner
--
-- 用法（在游戏里的 OC 电脑上）：
--   wget https://raw.githubusercontent.com/walksQAQ/tst-meteor/master/installer.lua /home/installer.lua
--   /home/installer.lua
--
-- 参数：
--   --run       装完直接运行
--   --dry       只下载和校验，不覆盖
--   --mirror    直接从镜像开始试
--
-- 下载通道会**自动挨个试**：直连 → jsDelivr → ghproxy → gitmirror → 旧镜像
-- 某个通道连不上（超时）就整体换下一个，402 之类的错误则换仓库组合。
--=============================================================================

local USER = "walksQAQ"

-- 依次尝试这些「仓库 + 分支」组合
local CANDIDATES = {
    { repo = "tst-meteor", branch = "master" },
    { repo = "tst-meteor", branch = "main" },
    { repo = "gtnh-tst-meteor", branch = "master" },
    { repo = "gtnh-tst-meteor", branch = "main" },
}

-- 下载通道（%s = 用户、仓库、分支、文件名）
local TEMPLATES = {
    { name = "直连",     url = "https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { name = "jsDelivr", url = "https://cdn.jsdelivr.net/gh/%s/%s@%s/%s" },
    { name = "ghproxy",  url = "https://ghproxy.net/https://raw.githubusercontent.com/%s/%s/%s/%s" },
    { name = "gitmirror", url = "https://raw.gitmirror.com/%s/%s/%s/%s" },
    { name = "旧镜像",   url = "https://github.xutongxin.me/https://raw.githubusercontent.com/%s/%s/%s/%s" },
}

local FILES = { "MeteorMiner.lua", "offerings.lua" }

local args = { ... }
local function has(flag)
    for _, value in ipairs(args) do if value == flag then return true end end
    return false
end

local MIRROR_FIRST = has("--mirror")
local DRY = has("--dry")
local RUN_AFTER = has("--run")

local RESOLVED    -- { template = i, candidate = j }
local failures = {}

local function buildUrl(templateIndex, candidateIndex, name)
    local template = TEMPLATES[templateIndex]
    local candidate = CANDIDATES[candidateIndex]
    return string.format(template.url, USER, candidate.repo, candidate.branch, name)
end

--- 下载并校验；返回 tmp, size, 或者 nil, 原因, 类型("network"|"http"|"content")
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

    -- 能编译才算下到了真文件（404 页面是一行文本）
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

--- 下载某个文件，自动在「通道 × 仓库组合」里找一条能走通的路
local function fetch(name)
    -- 已经知道哪条路可用就直接用
    if RESOLVED then
        local url = buildUrl(RESOLVED.template, RESOLVED.candidate, name)
        local tmp, info, kind = download(url, name)
        if tmp then return tmp, info, url end
        failures[#failures + 1] = url .. " → " .. tostring(info)
        RESOLVED = nil
    end

    local order = {}
    if MIRROR_FIRST then
        for index = 2, #TEMPLATES do order[#order + 1] = index end
        order[#order + 1] = 1
    else
        for index = 1, #TEMPLATES do order[#order + 1] = index end
    end

    for _, templateIndex in ipairs(order) do
        local outletDead = false

        for candidateIndex = 1, #CANDIDATES do
            local url = buildUrl(templateIndex, candidateIndex, name)
            local tmp, info, kind = download(url, name)

            if tmp then
                RESOLVED = { template = templateIndex, candidate = candidateIndex }
                return tmp, info, url
            end

            failures[#failures + 1] = url .. " → " .. tostring(info)

            if kind == "network" then
                -- 这个出口整个连不上，别再拿它试别的仓库
                outletDead = true
                break
            end
        end

        if outletDead then
            print(string.format("  %s 连不上，换下一个通道", TEMPLATES[templateIndex].name))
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

    -- 回读校验，防止写入被截断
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
    print(string.format("用户 %s，共 %d 条下载通道", USER, #TEMPLATES))

    for _, name in ipairs(FILES) do
        io.write("下载 " .. name .. " … ")
        local tmp, info, url = fetch(name)

        if not tmp then
            print("失败")
            print("试过这些地址：")
            for _, line in ipairs(info) do print("  " .. line) end
            print("")
            print("常见原因：")
            print("  · 仓库还是空的（没 push）→ 在电脑上执行 git push -u origin master")
            print("  · 网络出不去 → 加 --mirror 再来一次")
            return
        end

        print(string.format("OK（%d 字节）", info))
        if url then print("  来源 " .. url) end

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
