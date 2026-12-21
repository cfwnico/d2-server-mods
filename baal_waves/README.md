# 暗黑破坏神 II 1.14d 服务端 - 巴尔召唤五小队及大殿巴尔倍增插件 (`baal_waves`)

> **版本**：v1.1.0  
> **适用环境**：Diablo II 1.14d Dedicated Server (Wine / Linux / Kubernetes)  
> **开发语言**：Zig 0.16.0 (x86 32-bit PE DLL)  
> **核心原则**：纯服务端实现、客户端零补丁、服务端核心源码零污染、高内聚独立热插拔。

---

## 目录
- [一、功能概述](#一功能概述)
- [二、核心机制与逆向工程细节](#二核心机制与逆向工程细节)
  - [2.1 巴尔王座召怪管线（Level 131）](#21-巴尔王座召怪管线level-131)
  - [2.2 世界之石大殿最终巴尔管线（Level 132）](#22-世界之石大殿最终巴尔管线level-132)
  - [2.3 暴雪怪物实例与叠加特性](#23-暴雪怪物实例与叠加特性)
- [三、Hook 架构与汇编跳板设计](#三hook-架构与汇编跳板设计)
  - [3.1 王座五小队 Hook：`0x0054E67E`](#31-王座五小队-hook0x0054e67e)
  - [3.2 世界之石大殿巴尔 Hook：`0x0054E761`](#32-世界之石大殿巴尔-hook0x0054e761)
- [四、配置文件与热重载说明 (`baal_waves.ini`)](#四配置文件与热重载说明-baal_wavesini)
- [五、多 BOSS 坐标平滑散开算法](#五多-boss-坐标平滑散开算法)
- [六、构建与部署指南](#六构建与部署指南)
- [七、日志规范与排查速查](#七日志规范与排查速查)

---

## 一、功能概述

本插件用于在经典版暗黑破坏神 II 1.14d 游戏服务端中，针对**毁灭王座（Level 131）巴尔召唤的五小队怪物数量**以及**最终世界之石大殿（Level 132）巴尔数量**进行自由调节与倍增。

### 主要特性：
1. **王座五小队完整克隆 BOSS 与小怪**：
   - 支持配置任意整数倍数（默认 3 倍）。
   - 3 倍即生成 **3 个独立的 SuperUnique 暗金 BOSS**（带完整暗金词缀/光环/独立掉落表），以及 **3 倍数量的仆从小怪**。
   - 第 2 波“被诅咒的阿克姆”所附带的骷髅法师群同样获得完整 3 倍克隆。
2. **世界之石大殿多巴尔支持（新增）**：
   - 支持在最终世界之石大殿（Level 132）中生成任意数量的最终巴尔（`baalcrab`，默认 1 只，可配置 1~20 只）。
   - 每只巴尔均具备完整独立首领 AI、技能施放（冰浪、新星、附肢、传送、分身）及全额独立暗金掉落表。
3. **纯服务端零客户端侵入**：
   - 玩家使用原版 1.13c 或 1.14d 客户端联机游玩，无需下载任何补丁、MPQ 或安装客户端插件。
4. **难度门禁与自由定制**：
   - 默认开启 `HellOnly=1`，仅在地狱难度下生效；
   - 支持全局总倍数 `Multiplier=3`，同时支持 1~5 波独立倍数微调（例如第 1~4 波 3 倍，第 5 波 5 倍）；
   - 大殿巴尔数量通过 `ChamberBaalCount` 独立精细配置。
5. **即时热重载（Hot-Reload）**：
   - 修改 `baal_waves.ini` 保存后毫秒级即时生效，无需重启游戏服务端。
6. **多 BOSS 站位自然散开**：
   - 采用径向对称散开算法，五小队及大殿多巴尔均匀分布在中心周围，避免完全重叠挤压卡模。

---

## 二、核心机制与逆向工程细节

### 2.1 巴尔王座召怪管线（Level 131）

巴尔在毁灭王座（`Throne of Destruction`, Level 131）的召怪流程如下：

```
[巴尔 AI: AiThink4.cpp @ 0x005EF362]
  └─> 每 tick 调用 0x005DD0B0 检测王座区域内怪物存活数量
        └─> 当怪物数为 0 且波次 < 5：
              ├─> 播放嘲讽大笑动作
              ├─> 施展技能 286 (Baal Monster Spawn @ 0x005EF210)
              │     └─> 发射投射物 550 (baal spawn monsters)
              └─> 投射物落地触发 pSrvHitFunc: 54 (@ 0x005ACAF0)
                    └─> 预设分发器 0x0054E600
                          └─> 0x0054E67E: call 0x005A49B0 (D2Game_SpawnSuperUnique)
```

- 该函数扫描毁灭王座大厅中央矩形区域内的活动怪物链表；当且仅当区域内怪物数量降为 0（全部击杀或引出大厅外）时，巴尔才会推进波次计数器 `ecx + 0x14` 并召唤下一波。

### 2.2 世界之石大殿最终巴尔管线（Level 132）

玩家击败五小队后进入红门来到世界之石大殿（`The Worldstone Chamber`, Level 132）：
- 大殿地图区块由 `Expansion/baalLair/wstone01.ds1` 驱动；
- 地图加载激活时，区块预设怪物通过 `0x00545C30` 进入预设分发器 `0x0054E600`；
- 大殿巴尔属于普通首领怪物（ClassId: `544`，`baalcrab`），在 `0x0054E600` 分支中进入 `0x0054E761`，执行 `call 0x0054E490`（`D2Game_SpawnPresetMonster`）；
- 插件通过拦截此调用，识别场景为 `Level 132` 且目标怪物为 `544`，根据配置循环多次生成并带独立径向坐标偏移。

### 2.3 暴雪怪物实例与叠加特性

- **固定金怪 Stacks 字段**：在 `SuperUniques.txt` 中，巴尔五小队的 `Stacks` 字段为 `1`，暴雪原生支持并放行多重实例化；
- **大殿巴尔首领特性**：`baalcrab` 属于 `MonStats.txt` 基础首领条目，无固定金怪单例限制，完全支持安全并发多重实例化；首只击杀后完成 Act 5 Quest 6 任务并召唤泰瑞尔，每只击杀均享有全额独立掉落。

---

## 三、Hook 架构与汇编跳板设计

### 3.1 王座五小队 Hook：`0x0054E67E`

在 `0x0054E600` 中拦截固定金怪派发：
```asm
0054E67E: call 0x005A49B0   // <--- 替换为 call Hook_PresetSpawnCall
```

**跳板规范**：
```asm
Hook_PresetSpawnCall:
    pushal                   // 保存通用寄存器 (32 字节)
    pushfl                   // 保存标志位 (4 字节)
    pushl 48(%esp)           // arg5: dwSuperUniqueId
    pushl 48(%esp)           // arg4: nPosY
    pushl 48(%esp)           // arg3: nPosX
    pushl %edx               // arg2: pRoom
    pushl %ecx               // arg1: pGame
    call onPresetSpawnSuperUnique // 调用 Zig 业务逻辑
    add $20, %esp            // 平衡 5 个入参栈
    popfl                    // 恢复标志位
    movl %eax, 28(%esp)      // 将返回值存入 pushal 栈帧中的 saved EAX 位置
    popal                    // 恢复通用寄存器
    ret $12                  // 平衡 fastcall 栈参数 (X, Y, ID) 并返回
```

### 3.2 世界之石大殿巴尔 Hook：`0x0054E761`

在 `0x0054E600` 中拦截大殿预设怪物派发：
```asm
0054E761: call 0x0054E490   // <--- 替换为 call Hook_PresetMonsterSpawnCall
```

**跳板规范**：
```asm
Hook_PresetMonsterSpawnCall:
    pushal                   // 保存通用寄存器 (32 字节)
    pushfl                   // 保存标志位 (4 字节)
    pushl 56(%esp)           // arg6: dwMode
    pushl %edi               // arg5: dwClassId (来自 EDI 寄存器)
    pushl 60(%esp)           // arg4: nPosY
    pushl 60(%esp)           // arg3: nPosX
    pushl 60(%esp)           // arg2: pRoom
    pushl 60(%esp)           // arg1: pGame
    call onPresetSpawnMonster // 调用 Zig 业务逻辑
    add $24, %esp            // 平衡 6 个入参栈
    popfl                    // 恢复标志位
    movl %eax, 28(%esp)      // 写入 saved EAX
    popal                    // 恢复通用寄存器
    ret $20                  // 平衡 stdcall 的 5 个栈参数并返回
```

- **零冲突保证**：两个拦截点均为 5 字节精准 Call-Site 替换，不修改函数头部及深层内部，卸载时 100% 还原原始 5 字节指令。

---

## 四、配置文件与热重载说明 (`baal_waves.ini`)

```ini
[BaalWaves]
; 插件主开关 (1=启用, 0=禁用)
Enabled=1

; 仅在地狱难度生效 (1=仅地狱难度生效, 0=普通/噩梦/地狱全部生效)
HellOnly=1

; 全局怪物倍数 (默认 3 倍，完整复制 3 个 BOSS 和 3 倍小怪)
; 允许取值范围: 1 ~ 20
Multiplier=3

; 各小队独立倍数控制 (0 表示跟随全局 Multiplier 倍数，>0 则单独覆盖该波倍数)
; 第1波: 毁灭的附魔者 (Colenzo the Annihilator / 沉沦巫师)
Wave1_Multiplier=0
; 第2波: 被诅咒的阿克姆 (Achmel the Cursed / 解冻者木乃伊)
Wave2_Multiplier=0
; 第3波: 血腥的巴图克 (Bartuc the Bloody / 崔凡克高阶议会)
Wave3_Multiplier=0
; 第4波: 不洁的凡特 (Ventar the Unholy / 剧毒之王/厄运骑士)
Wave4_Multiplier=0
; 第5波: 古难记录者 (Lister the Tormentor / 毁灭仆从)
Wave5_Multiplier=0

; BOSS 生成散开偏移半径 (单位: 地图格子，默认 2，防止多个 BOSS 完全重叠在同一坐标导致视觉卡模)
SpawnSpread=2

; ==============================================================================
; 世界之石大殿 (Level 132) 最终巴尔控制
; ==============================================================================
; 最终世界之石大殿中巴尔的数量 (默认 1，取值范围: 1 ~ 20)
; 沿用 HellOnly 设定 (仅在地狱难度下生效；普通/噩梦仍为 1 只)
; 设为 1 表示原版单只巴尔，设为 2 表示双巴尔，设为 3 表示 3 只巴尔，依此类推
ChamberBaalCount=1

; 大殿多巴尔生成散开半径 (单位: 地图格子，默认 3，取值范围: 0 ~ 10)
; 推荐设为 3~4，防止大体型巴尔重叠挤压
ChamberBaalSpread=3

; 详细调试日志输出 (1=开启, 0=关闭)
LogVerbose=1
```

---

## 五、多 BOSS 坐标平滑散开算法

为了防止多个 BOSS 在生成时完全重叠在同一个地图坐标导致穿模或卡死，插件内置了径向对称散开模式：

| 副本序号 | 相对中心偏移 $(dx, dy)$ | 方位说明 |
| :---: | :---: | :--- |
| **第 1 副本** | $(0, 0)$ | 原始中心点 |
| **第 2 副本** | $(+2, 0)$ | 正东方向偏移 |
| **第 3 副本** | $(-2, 0)$ | 正西方向偏移 |
| **第 4 副本** | $(0, +2)$ | 正南方向偏移 |
| **第 5 副本** | $(0, -2)$ | 正北方向偏移 |
| **第 6~8 副本**| $(\pm 2, \pm 2)$ | 对角线方位均匀扩散 |

- 五小队偏移受 `SpawnSpread` 缩放（推荐 2 格）；
- 大殿巴尔受 `ChamberBaalSpread` 缩放（推荐 3~4 格，适应巴尔较大体型）。

---

## 六、构建与部署指南

### 6.1 编译产物
使用 Zig 0.16.0 编译器构建：
```bash
cd release/baal_waves
zig build
```
产物输出至 `bin/` 目录：
- `bin/baal_waves.dll`（标准 32 位 PE 动态链接库）
- `bin/baal_waves.pdb`（调试符号）
- `bin/baal_waves.ini`（运行时配置文件）

### 6.2 部署到远程服务器
1. 将 `baal_waves.dll` 和 `baal_waves.ini` 拷贝至服务器的 `/home/cfwd2/d2mods/`；
2. 触发游戏服务 Pod 滚动重启：
   ```bash
   sudo k3s kubectl rollout restart deployment/d2gs-1-14d -n realm
   ```

---

## 七、日志规范与排查速查

插件运行时会向 `Z:\mods\baal_waves.log` 以及 Windows 调试器输出详细记录：

```
[baal_waves] ========================================================================
[baal_waves] Game token 0x00010042: >>> WORLDSTONE CHAMBER BAAL TRIGGERED: 3x Baal Crab <<< at (15120, 5030) diff=2
[baal_waves]   [Baal 1/3] Successfully spawned (GUID 1201) at (15120, 5030)
[baal_waves]   [Baal 2/3] Successfully spawned (GUID 1202) at (15123, 5030)
[baal_waves]   [Baal 3/3] Successfully spawned (GUID 1203) at (15117, 5030)
[baal_waves] Game token 0x00010042: Worldstone Chamber spawned 3/3 Baals (diff=2)
[baal_waves] ========================================================================
```


### 7.2 深渊副本奖励掉落日志范例 (Abyss Raid Rewards Log)

`
[baal_waves] Game 0x00010042: ==================== ABYSS WAVE 1 REWARD DROPS ====================
[baal_waves] Game 0x00010042: Wave Boss slain (GUID 1024, Wave: 【深渊第一波：猩红狂澜与近战破壁】). Spawning 3 white_base rewards:
[baal_waves] Game 0x00010042:   [Drop 1/3] Elite White Base (白色底材) | Name: Archon Plate (执政官铠甲) | Code: [utp ] | Quality: Superior(3) | Sockets: 4 | Non-ETH | iLvl: 85 | ItemGUID: 5012 at (15092, 5028)
[baal_waves] Game 0x00010042:   [Drop 2/3] Elite White Base (白色底材) | Name: Giant Thresher (鲛尾巨斧) | Code: [7tr ] | Quality: Superior(3) | Sockets: 4 | Non-ETH | iLvl: 85 | ItemGUID: 5013 at (15093, 5029)
[baal_waves] Game 0x00010042:   [Drop 3/3] Elite White Base (白色底材) | Name: Monarch (统治者大盾) | Code: [uit ] | Quality: Superior(3) | Sockets: 4 | Non-ETH | iLvl: 85 | ItemGUID: 5014 at (15091, 5027)
[baal_waves] Game 0x00010042: Wave 1 fixed rewards complete (3 items).
[baal_waves] Game 0x00010042: ========================================================================
[baal_waves] Game 0x00010042: Lilith (GUID 1024) slain! Native quest organ dropped: Diablo's Horn (dhn).
`
