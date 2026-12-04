# 调研笔记：TST 激光陨星采矿场 + 血魔法陨星仪式 + OC 接口

> 本文件是动手前的资料汇总，全部内容来自公开 wiki / 模组源码，已标注出处。
> 代码实现见 `MeteorMiner.lua`。

## 1. 激光陨星采矿场（TST）

来源：[模组内指南（简中）](https://raw.githubusercontent.com/Nxer/Twist-Space-Technology-Mod/938f098a8110dc5d6e7602565c0ab870b294d25c/src/main/resources/assets/gtnhcommunitymod/guidenh/_zh_cn/meteor_miner/index.md)

- 方块：`gregtech:gt.blockmachines:19072`（GT 多方块，走标准 `gt_machine` OC 组件）
- 作用：血魔法坠星仪式把陨星召到井架上方，**这台机器从下往上用激光开采这颗陨星**，产物进输出总线
- 陨星中心 = **守卫者玻璃所在那一格**，在激光信标正上方：T1 是信标往上 51 格，T2/T3 是 48 格
- 需要：设计图（schematic）放控制器槽、维护仓、能源仓、输出总线；**相关区块必须保持加载**
- 自动探测陨星半径，最大开采半径 40 格
- **采完后不用重新开机**：机器会检查守卫者玻璃正上方一格，一旦出现方块就重新探测半径、开始下一轮
- 与「未曾存在之星」联动时采虚拟星体，主机把矿石送进 ME

### 从源码确认的状态位（`TST_LaserMeteorMiner.java`）

来源：[TST 源码 @938f098](https://raw.githubusercontent.com/Nxer/Twist-Space-Technology-Mod/938f098a8110dc5d6e7602565c0ab870b294d25c/src/main/java/com/Nxer/TwistSpaceTechnology/common/machine/TST_LaserMeteorMiner.java)

| 字段/方法 | 含义 |
|---|---|
| `isWaiting` | **等待陨星**；此时跑一个 200 tick 的「假配方」，`lEUt = 0`（不耗电） |
| `hasFinished` | 本轮陨星采完 |
| `isStartInitialized` | 已开始钻探 |
| `currentRadius` | 当前适配到的半径 |
| `isMining()` | `base.isActive() && isStartInitialized && !hasFinished && !isWaiting` |
| `METEOR_POLL_INTERVAL_TICKS` | **200**（= 10 秒，等待陨星时的轮询周期） |
| `checkCenter()` | 判断陨星中心正上方一格是否还是空气 |
| GUI | `showRecipeTextInGUI() = false`，有独立的 MUI2 面板 |

**结论（对我们的自动化）：**
- 机器**不需要红石启动**：陨星一落地它自己就开挖（轮询中心上方一格）
- 「有没有陨星」可以从状态推：等待时 `mMaxProgresstime == 200` 且不耗电
- 机器会一直保持开启，所以自动化的循环点是「等它采完 → 再召唤下一颗」

## 2. 陨星仪式（血魔法 Mark of the Falling Tower）

来源：[GTNH 中文维基·陨星仪式](https://gtnh.huijiwiki.com/wiki/陨星仪式)（据 BloodMagic 1.9.19 源码与 2.9.2 配置撰写）

- 结构 17×17×5，108 块仪式石；**主仪式石**为核心
- 启动消耗 **100,000 LP**（激活水晶激活）；之后每召唤一颗按催化物另扣 LP，**然后仪式停止**
- 召唤流程：激活仪式 → **把催化物丢到主仪式石正上方一格** → LP 够就消耗 1 个催化物 + 对应 LP，陨星从世界高度上限砸下来
- 落点：主仪式石正上方；上面放「接陨方块」（玻璃之类）决定生成高度，建议 40 格以上
- 爆炸：威力 = 半径 × 4，**不破坏方块**（2.9.2 默认配置），会伤生物
- 陨星**只填空气**：上一颗没清干净，下一颗会缺块 —— 召唤前必须清空落点
- 炼金试剂（环境粉末 +2 半径、泥土粉末 +1 等）在召唤时按 1000 AR 各消耗一份

**结论：**
- 每颗陨星 = 一次激活 + 一个催化物，**仪式是一次性**的 → 程序必须每轮重新脉冲红石
- 落点残留必须清理：TST 激光采矿机如果连填充方块一起挖掉就没有这个问题（待实测确认）；否则需要额外的填充机/清理手段

## 3. 血魔法 × OC 的数据接口

来源：[GTNH 中文维基《指南:坠星标位自动化》](https://gtnh.huijiwiki.com/wiki/指南:坠星标位自动化)（2.9.X 版 OC 程序）

**能读到的：**
- **灵魂网络 LP**：把任意等级的宝珠放进箱子，用转运器读物品：
  ```lua
  local orb = transposer.getStackInSlot(side_orb, 1)
  local lp  = orb.networkEssence     -- 灵魂网络当前 LP
  ```
- 祭品身份：`item.name` / `item.damage` / `item.label`
- 仪式启动：`redstone.setOutput(side_ritual, 15)` → 等 ~11 秒 → `setOutput(0)`
- 采矿场完成信号：红石（设备活跃探测覆盖板 / ME 标准发信器数采矿管道）

**读不到的：**
- 仪式本身的状态（是否仍在运行、这次召唤是否成功）—— 只能靠 LP 变化 / 倒计时间接判断
- 陨星半径、矿物组成（NEI 里有，程序里没有）

**结论：** 祭品用「白名单 + 按 item.name:damage 查表」控制，LP 不足就不召唤，避免浪费催化物。

## 4. 与 wiki 那套程序的差异（为什么新写一套）

| | wiki 版（GT++ 采矿场） | 本方案（TST 激光陨星采矿场） |
|---|---|---|
| 启动采矿 | 红石信号 → `setWorkAllowed(true)` | 不需要，陨星落地自动开挖 |
| 完成判定 | 红石信号（覆盖板 / 采矿管道数量） | 读机器状态（等待位 / 进度） |
| 转运动作 | 祭品 → 祭品箱 → 红石脉冲 | 相同 |
| 场地清理 | 填充机 / 奥术钻探机（可选分支） | 待实测：激光是否连填充方块一起清掉 |
| 额外需求 | 无 | 设计图、区块加载、守卫者玻璃位置必须准（48/51 格） |

## 5. 真机实测（2026-12-04，GTNH 2.9.2）

两次真机读到的机器状态（同一个存档、同一台机器；v0.12 之前的诊断功能导出）：

```
采集于开采中：  [1] namemeteorminer active=true prog=0  max=4
采集于待机中：  [1] namemeteorminer active=true prog=60 max=200
```

| 观测 | 结论 |
|---|---|
| 待机（等陨星） | `max = 200`、`active = true`、`prog` 在 0..200 之间循环（10 秒一轮） |
| 开采中 | `max = 4`（超频后一个周期只有 4 tick），`prog` 很快回卷 |
| `getName()` | 返回**未本地化键** `namemeteorminer`（小写），靠子串 `meteorminer` 匹配 |
| LP | 宝珠 `networkEssence` 读数正常（实测 9.99 亿） |

**因此「等待陨星 ⇔ `getWorkMaxProgress() == 200`」被真机确认**，与源码里的
`METEOR_POLL_INTERVAL_TICKS = 200` 完全一致。

> 注意：待机时那 0..200 的 `prog` 是**轮询周期**，不是开采进度，界面上不能当百分比显示。

## 6. 待实测确认

1. ~~`getWorkMaxProgress()` 在「等待」时是否稳定返回 200~~ → **已确认：是 200**
2. 激光采矿机是否会把非矿石填充方块一起清掉（玩家反馈会全挖掉，本项目已按此处理，不再区分祭品类型）
3. 陨星落地到开挖的延迟（默认 `land_delay = 12` 秒，若偏短可调大）
4. T1 井架的 51 格偏差（尚未实测，当前按指南写的 48/51）
