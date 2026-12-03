--=============================================================================
-- installer.lua —— 一键安装 / 升级 MeteorMiner
--
-- 用法（在游戏里的 OC 电脑上）：
--   wget https://raw.githubusercontent.com/walksQAQ/gtnh-tst-meteor/main/installer.lua /home/installer.lua
--   /home/installer.lua
--
-- 参数：
--   --run     装完直接运行
--   --dry     只下载和校验，不覆盖
--   --mirror  走镜像（国内网络）
--=============================================================================

local USER = "walksQAQ"
local REPO = "gtnh-tst-meteor"
local BRANCH = "main"
local MIRROR = "https://github.xutongxin.me/https://raw.githubusercontent.com/"

local FILES = { "MeteorMiner.lua", "offerings.lua" }

local args = { ... }
local okFs, fs = pcall(require, "filesystem")
if not okFs then fs = nil end
local function has(flag)
    for _, value in ipairs(args) do if value == flag then return true end end
    return false
end

local USE_MIRROR = has("--mirror")
local DRY = has("--dry")
local RUN_AFTER = has("--run")

local function urlOf(name)
    local path = string.format("%s/%s/%s/%s", USER, REPO, BRANCH, name)
    if USE_MIRROR then return MIRROR .. path end
    return "https://raw.githubusercontent.com/" .. path
end

local function fetch(name)
    local url = urlOf(name)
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
        local file = assert(io.open(tmp, "wb"))
        file:write(body)
        file:close()
    end)

    if not ok then return nil, tostring(err) end

    -- 校验：Lua 能编译才算下载完整
    local chunk, compileErr = loadfile(tmp)
    if not chunk then return nil, "编译失败: " .. tostring(compileErr) end

    local size = 0
    pcall(function()
        local file = assert(io.open(tmp, "rb"))
        size = #file:read("*a")
        file:close()
    end)
    if size < 200 then return nil, "内容太短，可能下到了错误页" end

    return tmp, size
end

local function install(name, tmp)
    local target = "/home/" .. name

    if DRY then
        print(string.format("[dry] %s -> %s", tmp, target))
        return true
    end

    -- 备份旧版本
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
    print(string.format("仓库 %s/%s@%s%s", USER, REPO, BRANCH, USE_MIRROR and "（镜像）" or ""))

    for _, name in ipairs(FILES) do
        io.write("下载 " .. name .. " … ")
        local tmp, info = fetch(name)
        if not tmp then
            print("失败")
            print("  " .. tostring(info))
            print("  提示：国内网络加 --mirror 再试一次")
            return
        end
        print(string.format("OK（%d 字节）", info))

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
