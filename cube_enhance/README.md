# cube_enhance (暗黑破坏神 II 1.14d 赫拉迪克方块综合增强引擎插件)

## 1. 插件概述

`cube_enhance` 是专为现代化暗黑破坏神 II 1.14d 专用服务端深度定制开发的纯服务端注入插件（Feature DLL）。
它采用**统一事件管道（Cube Recipe Pipeline Engine）**设计，全面取代过去为单一功能开发单一 DLL 的传统做法，彻底杜绝多个方块插件重复 Hook 封包 `Packet 0x4F`（点击方块合成按钮 Transmute）所引起的兼容性差、调用冲突与加载时序风险。

---

## 2. 核心架构设计与执行流

插件接管玩家点击方块合成按钮的原始网络协议请求，采用**双向裸汇编 Trampoline 包装架构 (Pre-Handler -> Native Engine -> Post-Handler)**：

```
                    客户端点击 Transmute 按钮 (Packet 0x4F)
                                     │
                                     ▼
                    Hook_SCMD_0x4F 裸汇编 Trampoline 拦截
                                     │
                                     ▼
                      dispatcher.onCubePacketPre()
                                     │
                        ┌────────────┴────────────┐
                        │ 扫描方块内物品链表 (Page 3)│
                        └────────────┬────────────┘
                                     │
        ┌────────────────────────────┼────────────────────────────┐
        ▼                            ▼                            ▼
[Recipe 1: 暗金提满 / 重Roll] [Recipe 2..5: 装备四阶灵气附魔]   [预记录无形防具状态...]
- 暗金+SOJ+wms 单变量提满     - 穿戴装备 + 26#/28#/30#/31#     - 若存在无孔无形防具，按
- 暗金+26#+yps 全变量重Roll   - 原生 Stat 151，客户端即时显示    (pGame,pPlayer) 隔离记录
- 天然变量孔重抽/镶嵌物保留    - Packet 0x0A + 0x9C 平滑刷新
        │                            │
 匹配成功? ─[是]─> 截断封包 (ret 8)   匹配成功? ─[是]─> 截断封包 (ret 8)
        │ [否]                       │ [否]
        └────────────────────────────┼────────────────────────────┘
                                     │
                                     ▼
                     未命中任何特色公式: 优雅透传原生引擎
                   CALL 0x0054C7C0 (暴雪原版 cubemain.bin 合成)
                                     │
       ┌─────────────────────────────┴─────────────────────────────┐
       │ 1. 暴雪原生引擎真实消耗材料 (符文 + 完美宝石)               │
       │ 2. 原生 RNG 掷骰打孔，严格受 gemsockets 与 ilvl 上限约束    │
       │ 3. 触发暴雪原生合成音效 (0x00553380)                       │
       └─────────────────────────────┬─────────────────────────────┘
                                     │
                                     ▼
                      dispatcher.onCubePacketPost()
                                     │
                        ┌────────────┴────────────┐
                        │ 检测目标防具是否成功打孔  │
                        └────────────┬────────────┘
                                     │
                             成功打出凹槽?
                             ├── [是] ──> 提取根 StatList 原无形防御
                             │            计算 +50% EBUG 防御: Def += Def / 2
                             │            仅写入根 StatList (纯白字，绝无蓝字词缀)
                             │            Packet 0x0A + 0x9C 瞬时刷新客户端 Tooltip
                             └── [否] ──> 原样保留
                                     │
                                     ▼
                        返回上层引擎 (ret 8 栈平衡)
```

- **高内聚可扩展性**：未来任何新的方块公式（例如镶嵌物无损拆卸、瓦尔/世界之石腐化、符文之语解体、通货打包等），只需在 `src/recipes/` 下编写独立的 `.zig` 模块并在分发器中登记，无需再改动底层 Hook。
- **纯服务端零补丁**：所有特性完全遵循暴雪原生网络协议（Packet 0x0A / Packet 0x9C Action 4）与原生数据格式同步，客户端无需下载任何补丁或修改。
- **即时刷新无闪退与防吸附 (Zero Desync & No Cursor Lock)**：合成完成后，服务端通过 Packet 0x0A (静默擦除旧图标) 与 Packet 0x9C Action 4 (原生容器添加位流) 瞬时刷新方块内物品，装备平滑驻留方块内不吸附鼠标光标，无需小退重进。

---

## 3. 功能特性一览

### 3.1 暗金装备全变量重 Roll
- **默认配方**：任意已辨识暗金装备 + 26# (Vex) + 解毒药剂 (Antidote Potion)
- **特性**：
  - 严格保持物品原有等级（`dwItemLevel`）、无形状态（Ethereal）、个性化铭刻名字。
  - 使用双源正交随机种子（时钟 Tick 混合黄金分割 Weyl 序列 `0x9E3779B9`），彻底重洗底材基础防御与所有变量词缀。
  - 智能识别天然变量孔数（如盗墓者 1~3 孔、年纪之冠 1~2 孔、符文大师 3~5 孔）并重新随机抽取。
  - 原有打孔及孔内镶嵌的宝石/符文 100% 完整保留，原有附赠属性正确重算。

### 3.2 暗金装备单变量最大化 (Unique Maximize)
- **默认配方**：任意已辨识暗金装备 + 已辨识乔丹之石 (`soj`) + 溶解药剂 (Thawing Potion)
- **功能细节**：
  - **精准 SOJ 识别**：`Input1=soj` 严格校验戒指底材 (`rin`) + 暗金品质 + `dwFileIndex == 122` + 已辨识状态，支持任意摆放顺序与强化其他暗金戒指（如乌鸦/婚戒），同时 INI 仍随时支持改回 `r27`/`r28` 等普通物品代码热重载生效。
  - **单变量提满**：从目标暗金装备中随机挑选一条尚未达到满值的变量词条，将其直接拉满至理论最大上限（Perfect Value）。
  - **防重选机制**：已经达到理论最大值的变量不会再被选中，每次合成必定在未满变量池中均匀抽取，玩家可通过多次合成将心仪装备逐步打造为“全极品满变神装”。
  - **防具基础防御（Base Def）联动（兼容升级防具与孔内加防珠宝）**：按装备当前实际底材代码查表，普通→扩展→精华升级后的暗金防具亦可准确提满基础防御，且扣除了孔内加防珠宝贡献、绝不覆盖珠宝属性。
  - **100% 保留镶嵌物与安雅个性化**：装备原有的凹槽、孔内镶嵌的符文/宝石/珠宝以及安雅打名完整无损保留。
  - **满变保护机制**：若暗金装备所有变量（含防具基础防御）均已达到最大值，合成不消耗材料，并向玩家发送金色提示公告。

### 3.3 装备四阶随机灵气附魔 (Phase 2)
- **材料需求**：
  - **公式 1**：任意穿戴装备 + 26# (Vex) + 溶解药剂 (Thawing Potion) -> 灵气池 1 (初阶实用/续航灵气)
  - **公式 2**：任意穿戴装备 + 28# (Lo) + 溶解药剂 (Thawing Potion) -> 灵气池 2 (中阶战斗/防御灵气)
  - **公式 3**：任意穿戴装备 + 30# (Ber) + 溶解药剂 (Thawing Potion) -> 灵气池 3 (高阶强力/元素灵气)
  - **公式 4**：任意穿戴装备 + 31# (Jah) + 溶解药剂 (Thawing Potion) -> 灵气池 4 (终极神级/毁灭灵气)
- **底材规则**：
  - 支持所有穿戴装备槽位：武器、盾牌、盔甲、头盔、手套、靴子、腰带、戒指、项链。
  - 严格排除：护身符 (Charm: cm1, cm2, cm3)、珠宝 (Jewel: jew)、箭矢与十字弓弹 (aqv, cqv)、任务道具与消耗品。
  - 重复附魔：暗黑2底层原生规则为单件装备若有多条灵气仅激活其中一条，插件不设人工拦截，损失由玩家自行承担。

### 3.4 经典 1.11 无形防具打孔防御加成 (Ebug Socketing - 优雅后置架构)
- **背景与还原**：在暗黑破坏神 II 1.11/1.12 版本中，无形防具（Ethereal Armor/Shield/Helm）在通过方块公式打孔时，由于暴雪代码重新计算了无形装备的防御加成，会导致基础防御再次乘上 1.5 倍（即 $+50\%$），诞生了“神圣盔甲 ebug 破 1350 防、做刚毅破 4000+ 防”的经典神装机制。1.13 修复了该 BUG，本插件完美还原了这一经典特性！
- **优雅的非侵入式双向 Trampoline 架构**：
  - **100% 暴雪原生引擎接管**：插件不重写打孔逻辑、不触碰材料扣除，直接透传由暴雪原生函数 `0x0054C7C0` 处理 `cubemain.txt` 中的原版打孔配方（衣服: 7#+10#+完美黄；盾牌: 7#+11#+完美红；头盔: 8#+10#+完美蓝）；
  - **100% 原版原生随机数 (RNG) 与孔数上限约束**：孔数由引擎使用内部种子 `pGame->dwSeed` 掷骰 1~6，并严格由 `0x0062BC20` 根据 `armor.txt` 中的 `gemsockets` 字段与 ilvl 阶梯截断，彻底避免手工实现导致的超孔 BUG（如神圣盔甲绝不会打出 5~6 孔）；
  - **底层白字底材隔离（避免魔法蓝字与数值翻倍）**：后置增强仅修改根属性列表（`UnitAny + 0x5C`），绝对不写入 `0x40` 魔法子列表，保证客户端 Tooltip 呈现纯正的白色底材字样（例如 `防御力: 1350`），绝不会出现 `+900 防御` 蓝字词条与防御二次叠加；
  - **极速后置判定与无缝客户端同步**：暴雪原生打孔返回后，插件微秒级完成 EBUG 防御加成，并发送 Packet 0x0A + Packet 0x9C Action 4 刷新，方块内装备不位移、不吸附光标；
  - **极简配置**：INI 仅需在 `[EbugSocket]` 下配置 `Enable=1` 即可开启！

---


## 4. 目录结构说明

```
cube_enhance/
├── bin/                           # 最终发布目录（开箱即用）
│   ├── cube_enhance.dll           # 插件动态链接库 (x86 PE)
│   ├── cube_enhance.pdb           # 调试符号文件（与 DLL 同步生成）
│   └── cube_enhance.ini           # 运行时配置文件
├── src/                           # 源代码目录
│   ├── main.zig                   # DLL 入口/卸载与 Packet 0x4F 链式裸汇编拦截
│   ├── dispatcher.zig             # 方块完整快照扫描、流水线分发器与业务锁
│   ├── recipe_types.zig           # 纯快照结构与物品分类辅助函数
│   ├── d2engine.zig               # 1.14d 引擎内存映射、玩家身份提取与底层封装
│   ├── config.zig                 # INI 解析、CatalystSpec (含 SOJ)、冲突检测与摘要
│   ├── logger.zig                 # 北京时间 (UTC+8) + [acc/char] 独立锁轮转日志 (10MB)
│   ├── prng.zig                   # 统一 SplitMix32/MurmurHash3 伪随机数模块
│   └── recipes/                   # 独立公式模块目录
│       ├── unique_data.zig        # 114MPQ 暗金/底防权威字典与变量孔派生
│       ├── unique_maximize.zig    # 暗金单变量最大化（含 SOJ 精准匹配与升级防具支持）
│       ├── unique_reroll.zig      # 暗金全变量重 Roll（先插包后迁宝石原子回滚）
│       ├── add_aura.zig           # 装备四阶随机灵气附魔（含失败保护）
│       └── ebug_socket.zig        # 1.11 经典无形防具打孔防御 BUG（按房间+玩家隔离状态）
├── build.zig                      # Zig 构建与自动化单元测试脚本 (0.16.0+)
└── README.md                      # 本说明文档
```


---

## 5. 配置文件与日志详解 (`cube_enhance.ini` / `cube_enhance.log`)

配置文件采用标准 Windows INI 格式，支持游戏运行时实时热重载（每 3 秒防抖刷新，并自动检测配方材料冲突）；日志默认以北京时间（UTC+8）+ `[acc=... char=...]` 格式写入 `cube_enhance.log`，单文件满 10MB 自动轮转 `.old`：

```ini
[Settings]
Enable=1
DebugLog=0

[UniqueReroll]
Enable=1
Input1=r26
Input2=yps

[UniqueMaximize]
Enable=1
Input1=soj
Input2=wms

[EbugSocket]
Enable=1

; 灵气行配置格式：AuraN=技能ID,最小等级,最大等级,抽取权重,灵气名称
[AuraRecipe1]
Enable=1
Input1=r26
Input2=wms
AuraCount=7
Aura1=99,5,15,25,Prayer
Aura2=104,5,12,25,Defiance
Aura3=109,5,12,20,Cleansing
Aura4=115,5,10,15,Vigor
Aura5=108,6,14,15,Blessed Aim
Aura6=102,8,14,10,Holy Fire
Aura7=98,6,12,10,Might

[AuraRecipe2]
Enable=1
Input1=r28
Input2=wms
AuraCount=7
Aura1=120,10,17,25,Meditation
Aura2=125,6,14,20,Salvation
Aura3=103,12,18,15,Thorns
Aura4=119,10,16,15,Sanctuary
Aura5=118,10,16,15,Holy Shock
Aura6=98,12,18,15,Might
Aura7=104,13,18,15,Defiance

[AuraRecipe3]
Enable=1
Input1=r30
Input2=wms
AuraCount=5
Aura1=114,10,16,25,Holy Freeze
Aura2=124,10,16,25,Redemption
Aura3=113,12,18,25,Concentration
Aura4=118,16,22,15,Holy Shock
Aura5=122,8,12,10,Fanaticism

[AuraRecipe4]
Enable=1
Input1=r31
Input2=wms
AuraCount=4
Aura1=123,10,16,30,Conviction
Aura2=122,12,18,30,Fanaticism
Aura3=113,16,22,25,Concentration
Aura4=114,15,20,15,Holy Freeze
```

---

## 6. 测试、编译与部署指南

### 6.1 本地单测与编译
在 `cube_enhance` 目录下执行：
```powershell
zig build test
zig build -Doptimize=ReleaseSafe
```
编译产物 `cube_enhance.dll` 与 `cube_enhance.pdb` 会同步输出至 `zig-out/bin/` 及 `bin/`。

### 6.2 部署注意（重要：旧版大写文件名清理）
Linux 服务器文件系统区分大小写。首次从旧版 `Cube_Enhance.dll` 升级到小写 `cube_enhance.dll` 时，**务必删除服务端 `mods/`（及集群 `mods2/`）目录下残留的 `Cube_Enhance.dll` 和 `Cube_Enhance.ini`**，并上传新的 `cube_enhance.dll` 与 `cube_enhance.ini`，避免新旧两个 DLL 同时被加载。
