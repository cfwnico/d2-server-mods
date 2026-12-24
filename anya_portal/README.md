# 暗黑破坏神 II 1.14d 服务端插件：安雅红门永久保留 (Anya Portal)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**即插即用静默插件（零 INI、零日志、零调试输出）、纯服务端微创补丁、幂等安全、零运行时开销**

---

## 一、 功能概述

在《暗黑破坏神 II》原版机制中，第五幕哈洛加斯城内安雅身旁的**安雅红门**（通往尼拉塞克神殿的永久红色传送门）会在特定条件下关闭：
- 当**房主**在当前难度已完成**背叛的哈洛加斯**（击杀尼拉塞克，无论是否已向安雅领取装备刻名奖励），**且**已经激活了**痛苦之厅小站**（Level ID 123）时，之后由该**房主**创建的同难度房间将不再自动生成**安雅红门**；
- 玩家被迫在「保留**安雅红门**」与「激活**痛苦之厅小站**」之间二选一。

本插件采用**即插即用静默插件**形态，加载即生效，彻底解除上述限制：
1. **三难度常驻保留安雅红门**：在普通（Normal）、噩梦（Nightmare）、地狱（Hell）三个难度全部生效。只要**房主**满足前置条件，即使已完成**背叛的哈洛加斯**并激活了**痛苦之厅小站**，新建房间仍会在哈洛加斯安雅身旁自动生成**安雅红门**。
2. **保留原版前置条件与联机语义**：
   - 保留**冰之囚牢**（在冰河中解救安雅）前置条件，以及首次与安雅对话触发**背叛的哈洛加斯**的原版流程；
   - 保留原版联机**房主**判定语义：**安雅红门**是否自动生成由当前房间的**房主**存档进度决定，开启后全房共享。
3. **无损兼容老角色存档**：不清除、不修改角色存档中的**痛苦之厅小站**状态。安装插件前已因激活**痛苦之厅小站**而失去**安雅红门**的老角色，新建房间即可自动恢复**安雅红门**，同时继续正常使用**痛苦之厅小站**。
4. **即插即用静默插件与字节校验保护**：
   - 无配置文件，不写入日志文件，且不向调试器输出任何诊断信息；
   - 写入前执行精确原字节校验，已打补丁时幂等放行，未知字节拒绝写入；停用时仅需将 `anya_portal.dll` 重命名为 `anya_portal.dll.disable` 或移出插件目录并重启服务端。

---

## 二、 逆向工程与模块结构

### 2.1 核心补丁点（1.14d `Game.exe`，ImageBase `0x00400000`）

在 `ACT5Q4_Callback13_PlayerStartedGame`（`0x0058B990`）中，当**房主**已完成**背叛的哈洛加斯**（Quest ID `0x26` = 38，`bNotIntro == 0`，涵盖已领取刻名奖励 `Bit 0 == 1` 与已击杀尼拉塞克但尚未刻名 `Bit 1 == 1`，因 `QUESTS_ReadFlags` 于 `0x0065C4D0` 在读档时已置位 `Bit 15`）时，引擎会检查**房主**是否已激活**痛苦之厅小站**：

```text
[0x0058B9BE] call 0x00660E00  ; WAYPOINTS_GetWaypointNoFromLevelId(123 /* LEVEL_HALLSOFPAIN */, &nWpNo)
[0x0058B9D0] call 0x00660E50  ; WAYPOINTS_IsActivated(pCreatorWp[nDifficulty], nWpNo)
[0x0058B9D5] 85 C0            ; test eax, eax
[0x0058B9D7] 0F 85 C5 00 00 00 ; jnz 0x0058BAA2  <-- 补丁点：覆写为 6x NOP (90 90 90 90 90 90)
[0x0058B9DD] 5E C6 83 89 00 00 00 01 ; pop esi; mov byte ptr [ebx+0x89], 1 (bOpenPortalAfterDone = 1)
```

擦除 `0x0058B9D7` 处的 6 字节 `jnz` 后，无论**痛苦之厅小站**是否已激活，执行流都会自然落入 `0x0058B9DD` 将 `pQuestDataEx->bOpenPortalAfterDone (+0x89)` 置为 `1`。随后当玩家进入哈洛加斯并激活安雅（`NPC 0x200`，调用链 `0x005E72B3` -> `0x0058BC80`）时，安雅自动在城内生成通往尼拉塞克神殿（Level `0x79` = 121）的永久红色传送门（Object `0x3C`）并将 `+0x89` 复位为 `0`。

### 2.2 源码模块划分

```text
anya_portal/
├── build.zig        # x86-windows DLL 构建 + 宿主机 zig build test 测试入口
├── src/
│   ├── patcher.zig  # 0x0058B9D7 字节校验、幂等安装与安全卸载模块（含内存适配器单元测试）
│   └── main.zig     # 薄 Win32 适配器（VirtualQuery + VirtualProtect + FlushInstructionCache + DllMain）
└── bin/
    ├── anya_portal.dll
    └── anya_portal.pdb
```

---

## 三、 编译、测试与部署

### 3.1 运行宿主机单元测试
在 `anya_portal/` 目录下执行：
```bash
zig build test
```
脱离 `Game.exe` 与 Wine，在宿主机验证原版安装/幂等重装/安全卸载闭环、外部预打补丁幂等兼容、未知字节拒绝写入、读写失败回退与外部覆写防破坏。

### 3.2 本地编译发布版
在 `anya_portal/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
编译产物自动输出至 `bin/`：
- `bin/anya_portal.dll`
- `bin/anya_portal.pdb`

### 3.3 挂载至 D2GS 服务端
将 `anya_portal.dll` 放置于服务端插件目录（如 `/mods`），在启动参数添加：
```bash
Game.exe ... --loaddll anya_portal.dll
```
*(本插件保持单一职责，不包含命令行长度补丁；若同时挂载多个 DLL 导致命令行超过 256 字节，请配合 `cmdline_fix.dll` 使用。)*
