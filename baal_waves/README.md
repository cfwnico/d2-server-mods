# 暗黑破坏神 II 1.14d 服务端 - 巴尔召唤五小队倍增插件 (`baal_waves`)

> **版本**：v1.0.0  
> **适用环境**：Diablo II 1.14d Dedicated Server (Wine / Linux / Kubernetes)  
> **开发语言**：Zig 0.16.0 (x86 32-bit PE DLL)  
> **核心原则**：纯服务端实现、客户端零补丁、服务端核心源码零污染、高内聚独立热插拔。

---

## 目录
- [一、功能概述](#一功能概述)
- [二、核心机制与逆向工程细节](#二核心机制与逆向工程细节)
  - [2.1 巴尔王座召怪管线](#21-巴尔王座召怪管线)
  - [2.2 暴雪 Stacks 原生叠加特性](#22-暴雪-stacks-原生叠加特性)
  - [2.3 区域清空判定与波次流转](#23-区域清空判定与波次流转)
- [三、Hook 架构与汇编跳板设计](#三hook-架构与汇编跳板设计)
- [四、配置文件与热重载说明 (`baal_waves.ini`)](#四配置文件与热重载说明-baal_wavesini)
- [五、多 BOSS 坐标平滑散开算法](#五多-boss-坐标平滑散开算法)
- [六、构建与部署指南](#六构建与部署指南)
- [七、日志规范与排查速查](#七日志规范与排查速查)

---

## 一、功能概述

本插件用于在经典版暗黑破坏神 II 1.14d 游戏服务端中，针对**毁灭王座（Level 131）巴尔召唤的五小队怪物数量**进行自由调节与倍增。

### 主要特性：
1. **完整克隆 BOSS 与小怪**：
   - 支持配置任意整数倍数（默认 3 倍）。
   - 3 倍即生成 **3 个独立的 SuperUnique 暗金 BOSS**（带完整暗金词缀/光环/独立掉落表），以及 **3 倍数量的仆从小怪**。
   - 第 2 波“被诅咒的阿克姆”所附带的骷髅法师群同样获得完整 3 倍克隆。
2. **纯服务端零客户端侵入**：
   - 玩家使用原版 1.13c 或 1.14d 客户端联机游玩，无需下载任何补丁、MPQ 或安装客户端插件。
3. **难度门禁与自由定制**：
   - 默认开启 `HellOnly=1`，仅在地狱难度下生效；
   - 支持全局总倍数 `Multiplier=3`，同时支持 1~5 波独立倍数微调（例如第 1~4 波 3 倍，第 5 波 5 倍）。
4. **即时热重载（Hot-Reload）**：
   - 修改 `baal_waves.ini` 保存后毫秒级即时生效，无需重启游戏服务端。
5. **多 BOSS 站位自然散开**：
   - 采用径向对称散开算法，多个 BOSS 均匀分布在王座中心周围，避免完全重叠挤压卡模。

---

## 二、核心机制与逆向工程细节

### 2.1 巴尔王座召怪管线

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

### 2.2 暴雪 Stacks 原生叠加特性

在 `SuperUniques.txt` 中，暴雪为全游戏固定暗金怪定义了生成规则：
- 普通固定暗金怪（如拉卡尼休、女伯爵、暴躁外皮）的 `Stacks` 字段为 `0`。引擎在首次刷出后会在 `pGame + 0x1D30` 写入位图标记，若重复调用则直接返回 `NULL` 阻止刷新。
- **巴尔五小队的 `Stacks` 字段全部为 `1`**（`0x005A4A09` 检测 `[eax + 0x26] != 0` 直接跳转绕过防重刷位图校验）。
- **结论**：多次连续调用 `0x005A49B0` 生成巴尔五小队，暴雪原版引擎**原生完全允许并支持安全多重实例化**！

### 2.3 区域清空判定与波次流转

巴尔判断玩家是否清理完当前波次的逻辑位于 `0x005DD0B0`：
- 该函数扫描毁灭王座大厅中央矩形区域内的活动怪物链表；
- 当且仅当区域内怪物数量降为 0（全部击杀或引出大厅外）时，巴尔才会推进波次计数器 `ecx + 0x14` 并召唤下一波；
- 因此，无论是 1 只 BOSS 还是 3 只 BOSS，当且仅当全部消灭后才推进波次，逻辑天然闭环。

---

## 三、Hook 架构与汇编跳板设计

### 3.1 拦截点：`0x0054E67E` (Call-Site Interception)

在 `0x0054E600` 中，暴雪通过 5 字节相对调用派发进入 `D2Game_SpawnSuperUnique`：
```asm
0054E670: mov ecx, dword ptr [ebp + 0x10] // Y 坐标
0054E673: mov edx, dword ptr [ebp + 0xc]  // X 坐标
0054E676: push edi                        // dwSuperUniqueId (61..65)
0054E677: push ecx                        // Y
0054E678: mov ecx, dword ptr [ebp - 4]    // pGame
0054E67B: push edx                        // X
0054E67C: mov edx, ebx                    // pRoom
0054E67E: call 0x005A49B0                 // <--- 本插件精确 Hook 点 (替换为 call Hook_PresetSpawnCall)
```

### 3.2 裸函数（Naked）跳板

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
    popal                    // 恢复通用寄存器 (此时 EAX 包含生成的 UnitAny* 指针)
    ret $12                  // 平衡 fastcall 的 3 个栈参数 (X, Y, ID) 并返回
```

- **零冲突保证**：`rune_exchange` 插件在 `0x005A49B0` 函数头部进行拦截，而本插件挂在 `0x0054E67E` 调用点，调用链路完全解耦，两者共存 100% 兼容。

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

; 详细调试日志输出 (1=开启, 0=关闭)
LogVerbose=1
```

---

## 五、多 BOSS 坐标平滑散开算法

为了防止 3 个（或更多）固定金怪 BOSS 在生成时完全重叠在同一个地图坐标，插件内置了径向对称散开模式：

| 副本序号 | 相对中心偏移 $(dx, dy)$ | 方位说明 |
| :---: | :---: | :--- |
| **第 1 副本** | $(0, 0)$ | 原始中心点 |
| **第 2 副本** | $(+2, 0)$ | 正东方向偏移 2 格 |
| **第 3 副本** | $(-2, 0)$ | 正西方向偏移 2 格 |
| **第 4 副本** | $(0, +2)$ | 正南方向偏移 2 格 |
| **第 5 副本** | $(0, -2)$ | 正北方向偏移 2 格 |
| **第 6~8 副本**| $(\pm 2, \pm 2)$ | 对角线方位均匀扩散 |

- 偏移量受 `SpawnSpread` 参数线性缩放。若设为 `0`，则所有副本生成在同一中心，由暴雪引擎原生碰撞体积算法向外推开。

---

## 六、构建与部署指南

### 6.1 编译产物
使用 Zig 0.16.0 编译器构建：
```bash
cd release/baal_waves
zig build -Doptimize=ReleaseSafe
```
产物将输出至 `bin/` 目录：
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

插件运行时会持续向 `Z:\mods\baal_waves.log` 以及 Windows 调试器输出带时间戳与房间 Token 的详细记录：

```
[baal_waves] ========================================================================
[baal_waves] Game token 0x00010042: >>> BAAL WAVE 5 TRIGGERED: Lister the Tormentor (Wave 5) <<<
[baal_waves]   Target Origin: (15093, 5028) | Difficulty: 2 | Multiplier: 3x | Spread: 2
[baal_waves]   [Copy 1/3] Successfully spawned Boss (Unit 0x028A1400, GUID 1042) at (15093, 5028)
[baal_waves]   [Copy 2/3] Successfully spawned Boss (Unit 0x028A2B00, GUID 1043) at (15095, 5028)
[baal_waves]   [Copy 3/3] Successfully spawned Boss (Unit 0x028A4200, GUID 1044) at (15091, 5028)
[baal_waves] Game token 0x00010042: Wave 5 spawn completed (3/3 bosses spawned successfully).
[baal_waves] ========================================================================
```
