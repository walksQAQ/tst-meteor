--=============================================================================
-- installer.lua —— 一键安装 / 升级 MeteorMiner
--
-- 用法（在游戏里的 OC 电脑上）：
--   wget https://raw.githubusercontent.com/walksQAQ/tst-meteor/master/installer.lua /home/installer.lua
--   /home/installer.lua
--
-- 参数：
--   --run     装完直接运行
--   --dry     只下载和校验，不覆盖
--   --mirror  走镜像（国内网络）
--
-- 仓库名/分支会自己试（tst-meteor 或 gtnh-tst-meteor，master 或 main），
-- 所以改名、换分支都不用改这个脚本。
--=============================================================================

local USER = "walksQAQ"

-- 依次尝试这些「仓库 + 分支」组合，第一个能下且能编译的就用
local CANDIDATES = {
    { repo = "tst-meteor", branch = "master" },
    { repo = "tst-meteor", branch = "main" },
    { repo = "gtnh-tst-meteor", branch = "master" },
    { repo = "gtnh-tst-meteor", branch = "main" },
}

local FILES = { "MeteorMiner.lua", "offerings.lua" }
local MIRROR = "https://github.xutongxin.me/https://raw.githubusercontent.com/"

local args = { ... }
local function has(flag)
    for _, value in ipairs(args) do if value == flag then return true end end
    return false
end

local USE_MIRROR = has("--mirror")
local DRY = has("--dry")
local RUN_AFTER = has("--run")

local RESOLVED = nil     -- 找到可用的 { repo, branch } 后记住

local function urlOf(candidate, name)
    local path = string.format("%s/%s/%s/%s", USER, candidate.repo, candidate.branch, name)
    if USE_MIRROR then return MIRROR .. path end
    return "https://raw.githubusercontent.com/" .. path
end

--- 把一个 URL 下到 /tmp，顺便校验能不能编译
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

    if not ok then return nil, tostring(err) end

    local chunk, compileErr = loadfile(tmp)
    if not chunk then
        -- 多半是 404 页面（"404: Not Found"）
        local head = "?"
        pcall(function()
            local file = assert(io.open(tmp, "r"))
            head = (file:read("*a") or "?"):sub(1, 40)
            file:close()
        end)
        return nil, "内容不是 Lua（" .. head:gsub("%s+", " ") .. "）"
    end

    local size = 0
    pcall(function()
        local file = assert(io.open(tmp, "rb"))
        size = #file:read("*a")
        file:close()
    end)
    if size < 200 then return nil, "内容太短（" .. tostring(size) .. " 字节）" end

    return tmp, size
end

--- 下载某个文件：先试已解析的仓库，否则挨个试
local function fetch(name)
    local tried = {}

    if RESOLVED then
        local tmp, info = download(urlOf(RESOLVED, name), name)
        if tmp then return tmp, info end
        tried[#tried + 1] = urlOf(RESOLVED, name) .. " → " .. tostring(info)
        RESOLVED = nil
    end

    for _, candidate in ipairs(CANDIDATES) do
        local url = urlOf(candidate, name)
        local tmp, info = download(url, name)
        if tmp then
            RESOLVED = candidate
            return tmp, info, url
        end
        tried[#tried + 1] = url .. " → " .. tostring(info)
    end

    return nil, tried
end

local function install(name, tmp)
    local target = "/home/" .. name

    if DRY then
        print(string.format("[dry] %s -> %s", tmp, target))
        return true
    end

    if fs and fs.exists and fs.exists(target) then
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
    print(string.format("用户 %s%s", USER, USE_MIRROR and "（走镜像）" or ""))

    for _, name in ipairs(FILES) do
        io.write("下载 " .. name .. " … ")
        local tmp, info, url = fetch(name)

        if not tmp then
            print("失败")
            print("试过这些地址：")
            for _, line in ipairs(info) do print("  " .. line) end
            print("")
            print("最常见的原因：仓库还是空的（没 push）。")
            print("在电脑上执行： git push -u origin master")
            print("国内网络可以换镜像： /home/installer.lua --mirror")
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
