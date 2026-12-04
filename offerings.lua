--=============================================================================
-- offerings.lua —— 陨星仪式的祭品表（催化物 → 类型 / LP 消耗）
--
-- 数据来源：GTNH 中文维基《指南:坠星标位自动化》里 2.9.X 版的 OC 程序表
--           https://gtnh.huijiwiki.com/wiki/指南:坠星标位自动化
-- 维基教程内容为公共版权（贡献者署名仅作溯源）。
--
-- 类型（仅作显示用，不再用于过滤）：
--   1 = 无矿石   —— 只有石头/填充方块，采完就没了
--   2 = 混合     —— 既有矿石也有填充方块
--   3 = 纯矿石   —— 只有矿石
--
-- 注：TST 激光陨星采矿场会把整颗陨星（矿石 + 填充方块）全部挖掉，
--     所以白名单里的祭品一律接受，类型只用来在界面上标一下。
--
-- 你可以直接改这个文件加自己的祭品：键是 "item.name:damage"（damage 可省略），
-- 值是 { type = 1|2|3, lp = 需要的 LP }。
--=============================================================================

local offerings = {
    -- A 类：无矿石
    ["minecraft:melon_block:0"] = { type = 1, lp = 123456, label = "西瓜" },
    ["minecraft:tnt:0"] = { type = 1, lp = 775000, label = "TNT" },
    ["minecraft:soul_sand:0"] = { type = 1, lp = 5000000, label = "灵魂沙" },
    ["etfuturum:amethyst_cluster_2:6"] = { type = 1, lp = 234567, label = "紫水晶簇" },
    ["etfuturum:blue_ice:0"] = { type = 1, lp = 275000, label = "蓝冰" },
    ["etfuturum:honeycomb:0"] = { type = 1, lp = 800050, label = "蜜脾" },
    ["etfuturum:netherite_scrap:0"] = { type = 1, lp = 9876543, label = "下界合金碎片" },
    ["MagicBees:item.frenziedFrame:0"] = { type = 1, lp = 500666, label = "狂热框架" },
    ["GalacticraftMars:item.itemBasicAsteroids:0"] = { type = 1, lp = 1000000, label = "重型装甲板" },
    ["universalsingularities:universal.extraUtilities.singularity:0"] = { type = 1, lp = 5000200, label = "不稳定金属奇点" },
    ["dreamcraft:item.HeavyDutyPlateTier4:0"] = { type = 1, lp = 7500000, label = "重型合金锭 T4" },
    ["dreamcraft:item.HeavyDutyPlateTier5:0"] = { type = 1, lp = 10000000, label = "重型合金锭 T5" },
    ["dreamcraft:item.HeavyDutyPlateTier6:0"] = { type = 1, lp = 15000000, label = "重型合金锭 T6" },
    ["dreamcraft:item.HeavyDutyPlateTier7:0"] = { type = 1, lp = 30000000, label = "重型合金锭 T7" },
    ["dreamcraft:item.HeavyDutyPlateTier8:0"] = { type = 1, lp = 50000000, label = "重型合金锭 T8" },
    ["Botania:alfheimPortal:0"] = { type = 1, lp = 50000000, label = "精灵门核心" },
    ["Botania:laputaShard:0"] = { type = 1, lp = 1000000001, label = "拉普达碎片 I" },
    ["gregtech:gt.metaitem.01:32462"] = { type = 1, lp = 500000, label = "重型合金锭 T1" },
    ["gregtech:gt.metaitem.01:32463"] = { type = 1, lp = 750000, label = "重型合金锭 T2" },
    ["gregtech:gt.blockcasings4:7"] = { type = 1, lp = 6669666, label = "聚变线圈方块" },
    ["BiomesOPlenty:mud:1"] = { type = 1, lp = 700000, label = "流沙" },

    -- B 类：混合
    ["minecraft:end_stone:0"] = { type = 2, lp = 500000, label = "末地石" },
    ["appliedenergistics2:tile.BlockSkyChest:1"] = { type = 2, lp = 600002, label = "陨石块箱子" },
    ["harvestcraft:cheeseItem:0"] = { type = 2, lp = 650000, label = "芝士" },
    ["Thaumcraft:ItemSanitySoap:0"] = { type = 2, lp = 800000, label = "祛邪肥皂" },
    ["minecraft:fish:3"] = { type = 2, lp = 6666666, label = "河豚" },
    ["gregtech:gt.metaitem.01:32680"] = { type = 2, lp = 300000, label = "发射器 (LV)" },
    ["gregtech:gt.metaitem.01:32690"] = { type = 2, lp = 300000, label = "传感器 (LV)" },
    ["gregtech:gt.metaitem.02:30500"] = { type = 2, lp = 420000, label = "精致的钻石" },
    ["gregtech:gt.metaitem.01:24347"] = { type = 2, lp = 500000, label = "火石透镜" },
    ["gregtech:gt.metaitem.01:32464"] = { type = 2, lp = 1000000, label = "重型合金锭 T3" },
    ["gregtech:gt.metaitem.01:32672"] = { type = 2, lp = 1000000, label = "力场发生器 (HV)" },
    ["gregtech:gt.metaitem.01:32674"] = { type = 2, lp = 1500000, label = "力场发生器 (IV)" },
    ["gregtech:gt.blockmachines:1182"] = { type = 2, lp = 3250000, label = "进阶电路组装机 II" },
    ["gregtech:gt.blockmachines:10990"] = { type = 2, lp = 44000000, label = "精英回收机" },
    ["ForbiddenMagic:FMResource:3"] = { type = 2, lp = 700700, label = "腐血碎片" },
    ["Botania:starfield:0"] = { type = 2, lp = 800800, label = "星空制造器" },

    -- C 类：纯矿石
    ["minecraft:nether_star:0"] = { type = 3, lp = 750000, label = "下界之星" },
    ["GalacticraftAmunRa:tile.machines2:1"] = { type = 3, lp = 1000000001, label = "离子推进器喷口" },
    ["kubatech:defc.casing:8"] = { type = 3, lp = 90000000, label = "血腥灵宝聚合机械方块" },
    ["gregtech:gt.metaitem.01:32692"] = { type = 3, lp = 500000, label = "传感器 (HV)" },
    ["gregtech:gt.metaitem.01:32682"] = { type = 3, lp = 2000000, label = "发射器 (HV)" },
    ["gregtech:gt.metaitem.01:32670"] = { type = 3, lp = 600000, label = "力场发生器 (LV)" },
    ["gregtech:gt.blockmachines:482"] = { type = 3, lp = 1200000, label = "进阶复制机" },
    ["gregtech:gt.blockmachines:214"] = { type = 3, lp = 2000000, label = "进阶组装机 III" },
    ["gregtech:gt.blockmachines:463"] = { type = 3, lp = 6000000, label = "进阶质量发生器 II" },
    ["gregtech:gt.blockmachines:465"] = { type = 3, lp = 2500000, label = "进阶质量发生器 IV" },
    ["gregtech:gt.blockmachines:10951"] = { type = 3, lp = 100000000, label = "精英质量发生器 II" },
    ["gregtech:gt.blockmachines:406"] = { type = 3, lp = 10000000, label = "精英打包机 I" },
    ["gregtech:gt.blockmachines:345"] = { type = 3, lp = 12500000, label = "进阶扫描仪 IV" },
    ["gregtech:gt.blockmachines:1186"] = { type = 3, lp = 80000000, label = "进阶电路组装机 VI" },
    ["gregtech:gt.blockmachines:28050"] = { type = 3, lp = 125000000, label = "终极作物合成器" },
    ["gregtech:gt.blockmachines:14009"] = { type = 3, lp = 1000000001, label = "太空采矿模块 MK-III" },
    ["gregtech:gt.metaitem.03:32091"] = { type = 3, lp = 25000000, label = "晶体主机" },
    ["gregtech:gt.metaitem.03:32094"] = { type = 3, lp = 50000000, label = "湿件超级计算机" },
}

return offerings
