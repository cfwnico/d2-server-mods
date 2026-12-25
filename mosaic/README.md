# 暗黑破坏神 II 1.14d 服务端插件：马赛克符文之语 (Mosaic)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**功能型可配置插件、纯服务端零补丁、复用休眠符文之语槽位、客户端零弹窗、完全静默聊天、可逆安全降级迁移**  
> **架构决策记录**：[ADR-0006: `mosaic` 采用休眠符文之语槽位、空白顶行叠加 `Mosaic` 刻名与安全降级迁移](../docs/adr/0006-mosaic-dormant-slot-blank-title-and-downgrade.md)

---

## 一、 功能概述

本插件在 **1.14d 纯服务端、客户端零补丁** 约束下，完整移植《暗黑破坏神 II：狱火重生》（D2R 2.6 正式版）刺客专属符文之语 **马赛克（Mosaic）**，并附带 D2R 2.7 风格的刺客聚气投射物**独立命中冷却**修复：

1. **D2R 2.6 正式版配方与 9 条常规词条（放开天梯限制 `nServer = 0`）**：
   - **底材**：3 孔刺客爪（`h2h`，自动覆盖全部普通 / 扩展 / 精英 3 孔爪）。
   - **符文顺序**：`Mal (23#) + Gul (25#) + Amn (11#)`（不含 PTR 残留冰伤）。
   - **完整 9 条常规属性**：
     - 符文自带：`防止怪物治疗`（`Mal`）、`+20% 攻击准确率加成`（`Gul`）、`+7% 击中偷取生命`（`Amn`）
     - 本体 6 条：`+2 刺客武学技能（仅限刺客）`、`+20% 提升攻击速度`、`+200–250% 增强伤害`、`+8–15% 火焰技能伤害`、`+8–15% 冰冷技能伤害`、`+8–15% 闪电技能伤害`
2. **空白顶行 + 自动刻名 `Mosaic`**：
   - 在内存中幂等复用原版**休眠符文之语槽位**（默认 `Runeword140`，严格校验 `nComplete == 0` 后方才写入，绝不覆盖原生启用符文之语）。
   - 将槽位 `wStringId` 覆写为跨全语言单空格 `3995 (0x0F9B)` 以消除无关原版名称干扰，并在合成时强制置位 `ITEMFLAG_PERSONALIZED (0x01000000)` 覆写刻名为 `Mosaic`（即使底材曾由安雅刻过角色名也会覆写）。
3. **聚气保持（Charge Preservation）与 15 秒全量刷新**：
   - 统一覆盖刺客全部 5 种终结技（普通攻击、龙爪、双龙爪两段、神龙摆尾、飞龙在天）。
   - 严格仅统计当前激活主副手（`BODYLOC_RARM = 4`、`BODYLOC_LARM = 5`；`W` 键切副手后在 `11/12` 不计入，背包不计入），自动排除损坏装备（`ITEMFLAG_BROKEN = 0x100`）与不满足力量/敏捷/等级需求的红装未激活爪（`ITEMFLAG_INEFFECTIVE = 0x4000` 及 `StatList` 未挂载到角色）。
   - 仅在终结技**命中目标**（`RESULTFLAG_HIT = 0x1`）时生效；单次终结技同时释放多种聚气时**外层仅掷一次骰子**（默认单爪 50%、双持线性叠加封顶 100%），要么全部保留、跳过 `STATES_ClearProgressiveStates` 清除并统一刷新至 `dwGameFrame + RefreshDurationFrames`（对每条激活聚气 `StatList` 更新 `STATLIST_SetExpireFrame`，并去重注册 1 次 `EVENT_SetEvent(..., 0x0C)`），要么全部消耗，绝不分裂。
4. **刺客 4 种聚气投射物独立命中冷却（`FixAssassinNHD = 1`）**：
   - 严格限定仅作用于 4 种刺客聚气 NHD 投射物：`clawsofthunderbolt (558)`、`clawsofthundernova (559)`、`royalstrikechainlightning (568)`、`royalstrikechaosice (569)`。
   - 绕过原版全局 `STATE_JUSTHIT (0x56)`，改用零堆分配、线程安全的 4 路组相联定长表（4096 项）按 `(pGame, targetType, targetUnitId, casterType, casterUnitId, missileClassId)` 独立记录 `dwGameFrame + bNextDelay` 到期帧，使 4 种弹道间、不同施法者间及同 ID 跨单位类型（PvP / 影子大师）互不吞伤，同时保留同种弹道 4 帧防重复命中保护。其余投射物 100% 走原版逻辑。
5. **安全降级迁移（`DowngradeOnLoad = 1`）**：
   - 停用/卸载本插件前开启过渡期：角色读档携带马赛克以及过渡期内新合成马赛克时，自动将 `0xAB (STATE_RUNEWORD)` 属性无损合并进 `0x40` 基础属性列表、释放 `0xAB` 并清除 `ITEMFLAG_RUNEWORD (0x04000000)`，保留 3 枚符文与 `PersonalizeName` 刻名；过渡期内已降级的马赛克爪继续正常触发**聚气保持**。
6. **静默聊天与零热路径日志**：
   - 绝不发送任何 `Packet 0x26` 聊天封包，不新增聊天命令；
   - 仅在插件启动、配置加载、Hook 安装/卸载、表初始化/还原以及执行**安全降级迁移**时写入 `mosaic.log`，战斗、聚气触发与 NHD 热路径**零日志、零文件 I/O**。

---

## 二、 逆向验证与 1.14d 内存地址总表

所有 Hook 点、调用约定与原始指令字节均已在本地 1.14d `Game.exe`（`ImageBase = 0x00400000`）反汇编实证，且与既有全部插件（含 `larzuk_socket` 的 `0x0052D5E1`、`announcement` 的 `0x0052D6F2`、`viper_bug_fix` 的 `0x0059F91A`）零地址冲突。

### 2.1 18 处 Call-Site Hook 清单（13 核心 + 5 NHD，全为 5 字节 `E8 rel32`）

| 分组 | 调用点 (VA) | 原版字节 | 原目标 (VA) | 作用说明 |
| :--- | :--- | :--- | :--- | :--- |
| 核心 | `0x0053379A` | `E8 31 87 0F 00` | `0x0062BED0` | 角色读档符文之语校验：触发懒初始化与 `DowngradeOnLoad` 迁移 |
| 核心 | `0x0056AD78` | `E8 53 11 0C 00` | `0x0062BED0` | 物品反序列化符文之语校验：触发懒初始化与 `DowngradeOnLoad` 迁移 |
| 核心 | `0x00562802` | `E8 C9 96 0C 00` | `0x0062BED0` | 镶嵌符文之语匹配前确保 `pRunesTxt` 槽位已幂等初始化 |
| 核心 | `0x00562823` | `E8 78 D8 0F 00` | `0x006600A0` | `ITEMS_CreateRuneword` 后置刻名覆写与过渡期新建降级 |
| 核心 | `0x0056F1CE` | `E8 4D 60 06 00` | `0x005D5220` | 普通近战攻击释放聚气外层拦截 |
| 核心 | `0x005D5A8C` | `E8 8F F7 FF FF` | `0x005D5220` | 龙爪（Dragon Talon）释放聚气外层拦截 |
| 核心 | `0x005D6399` | `E8 82 EE FF FF` | `0x005D5220` | 双龙爪（Dragon Claw）主手击释放聚气外层拦截 |
| 核心 | `0x005D63E1` | `E8 3A EE FF FF` | `0x005D5220` | 双龙爪（Dragon Claw）副手击释放聚气外层拦截 |
| 核心 | `0x005D71F2` | `E8 29 E0 FF FF` | `0x005D5220` | 神龙摆尾（Dragon Tail）释放聚气外层拦截 |
| 核心 | `0x005D79DF` | `E8 3C D8 FF FF` | `0x005D5220` | 飞龙在天（Dragon Flight）释放聚气外层拦截 |
| 核心 | `0x005D5472` | `E8 69 23 05 00` | `0x006277E0` | 聚气清除点 1：保留时跳过移除，同步刷新过期帧与去重注册 `0x0C` 事件 |
| 核心 | `0x005D5478` | `E8 53 18 05 00` | `0x00626CD0` | 聚气清除点 2：保留时跳过对应已保留 `StatList` 的释放 |
| 核心 | `0x005D5498` | `E8 33 4E 06 00` | `0x0063A2D0` | 聚气状态位清除点（`STATES_ClearProgressiveStates`）：保留时跳过清位，防止熄灭光球并阻断下次释放 |
| NHD | `0x005AE07A` | `E8 81 FA FF FF` | `0x005ADB00` | 投射物命中 NHD 施加点 1（`ECX=pMissile, EBX=pTarget`） |
| NHD | `0x005AE0EE` | `E8 0D FA FF FF` | `0x005ADB00` | 投射物命中 NHD 施加点 2（`ECX=pMissile, EBX=pTarget`） |
| NHD | `0x005B02BB` | `E8 40 D8 FF FF` | `0x005ADB00` | 投射物命中 NHD 施加点 3（`ECX=pMissile, EBX=pTarget`） |
| NHD | `0x005A8764` | `E8 87 16 09 00` | `0x00639DF0` | NHD 碰撞检查点 1（`[EBP+8]=pGame, [EBP+0xC]=pMissile`） |
| NHD | `0x005ADF90` | `E8 5B BE 08 00` | `0x00639DF0` | NHD 碰撞检查点 2（`[EBP-0xC]=pGame, EDI=pMissile`） |

### 2.2 已验证关键数据表与引擎调用约定

- `0x0096CA98` / `0x0096CA9C`：`nRunesTxtRecordCount (170)` / `pRunesTxt`（每条 `0x120` 字节）
- `0x00744304` (`sgptDataTables`)：`+0xA4` `pPropertiesTxt`（步长 `0x2E`）、`+0xAC` count、`+0xB64` `pMissilesTxt`（步长 `0x1A4`，`+0x188 bNextHit` / `+0x189 bNextDelay`）
- `func[10]` (`0x0065F3F0`, `skilltab`)：对 `nLayer` 执行 `idiv 3` 得 `(classId << 3) | tabIdx`，故 `D2RunesTxt` 中 `nLayer = 20` 自动生成 `stat 188, param = 50`（刺客武学）
- `0x0062A4E0` (`ITEMS_IsUsable`, `__stdcall`)：同时过滤 `ITEMFLAG_BROKEN (0x100)` 与 `ITEMFLAG_INEFFECTIVE (0x4000)`；叠加 `0x00625820` (`STATLIST_GetOwner`) 验证物品 `StatList` 确实挂载于当前角色
- `0x0063A2D0` (`STATES_ClearProgressiveStates`, `__stdcall`, `ret 4`)：将角色 `StateFlags` 中的 `STATE_PROGRESSIVE*` 掩码清零并并入 `EndStateFlags` 触发 `S2C 0xA9`，触发**聚气保持**时必须跳过
- `0x005417D0` (`EVENT_SetEvent`, `__fastcall(ECX=pGame, EDX=pUnit, stack: eventType, expireFrame, 0, 0)`, `ret 0x10`) 与 `0x006260B0` (`STATLIST_SetExpireFrame`, `__stdcall`, `ret 8`) 配套刷新 15 秒过期定时

---

## 三、 配置说明 (`mosaic.ini`)

插件在 `DLL_PROCESS_ATTACH` 启动期按顺序探测 DLL 同目录 `mosaic.ini` 及标准路径（`Z:\mods\mosaic.ini`、`/mods/mosaic.ini`、`.\bin\mosaic.ini`、`.\mosaic.ini`），读取一次并永久冻结；修改配置后滚动重启游戏服容器生效。

```ini
[Mosaic]
Enabled = 1
RunewordSlot = 140
RunewordStringId = 3995
PersonalizeName = Mosaic
NoConsumeChance = 50
RefreshDurationFrames = 375
FixAssassinNHD = 1
DowngradeOnLoad = 0
```

| 参数 | 默认值 | 说明 |
| :--- | :---: | :--- |
| `Enabled` | `1` | `1` 启用、`0` 禁用（禁用时不安装任何 Hook，不修改内存表） |
| `RunewordSlot` | `140` | 1-indexed 原版 `Runes.txt` 休眠槽位（如 `140` = `Runeword140`），严格校验 `nComplete == 0` |
| `RunewordStringId` | `3995` | 覆写该槽位 `wStringId`；`3995 (0x0F9B)` 为跨全语言单空格；`0` 保留槽位原生 `wStringId` |
| `PersonalizeName` | `Mosaic` | 合成时自动覆写的刻名（7-bit ASCII 最长 15 字符）；留空则不刻名 |
| `NoConsumeChance` | `50` | 每把有效马赛克爪提供的**聚气保持**概率（`0..100`），双持累加封顶 `100` |
| `RefreshDurationFrames` | `375` | 触发保留时刷新的聚气持续帧数（25 FPS，`375` = 15 秒，范围 `1..15000`） |
| `FixAssassinNHD` | `1` | `1` 启用刺客 4 种聚气投射物的**独立命中冷却**；`0` 保持原版**全局命中冷却**（且不安装 5 处 NHD Hook） |
| `DowngradeOnLoad` | `0` | `1` 开启**安全降级迁移**过渡期（卸载插件前必经步骤） |

---

## 四、 停用与卸载运维规范（必读）

> [!CAUTION]
> **切勿在默认模式（`DowngradeOnLoad = 0`）下直接删除 `mosaic.dll`！**  
> 原版 1.14d 服务端在角色读档时（`0x0053379A` / `0x0056AD78`）会对带 `ITEMFLAG_RUNEWORD` 的物品核验 `Runes.txt`，卸载插件后原版服务端会将未匹配的马赛克爪直接调用 `0x00563470` 删除。

安全停用标准流程：
1. **与 `virtual_stash` 共存时的前置整理**：若服务器同时启用了**虚拟多页储藏箱**（`virtual_stash`），开启过渡期前需先通知玩家将存放在**扩展页**中的马赛克移回角色身上或**基础页**（`.d2s` 原版储藏箱页），因为 `DowngradeOnLoad` 仅在 `.d2s` 角色/物品读档路径触发；
2. 将 `mosaic.ini` 中 `DowngradeOnLoad` 改为 `1` 并滚动重启游戏服；
3. 保持过渡期运行，令持有马赛克的角色进房读档（`mosaic.log` 会记录每一件已完成迁移的装备；过渡期内新合成的马赛克同样直接产出安全形态，且战斗中**聚气保持**照常生效）；
4. 确认存量装备迁移完毕后，再移除或重命名 `mosaic.dll` 并重启服务。

---

## 五、 编译与测试

```bash
# 运行宿主机单元测试（覆盖 INI 解析钳制、符文序列与有效爪判定、聚气保持概率、独立 NHD 表、18 处 Hook 事务安装/回滚/卸载）
cd mosaic && zig build test

# 编译 32 位 x86 Windows PE DLL 发布产物（自动同步至 bin/mosaic.dll、bin/mosaic.pdb、bin/mosaic.ini）
cd mosaic && zig build -Doptimize=ReleaseSafe
```
