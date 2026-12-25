# 全插件启用对服务端符文掉落概率影响源码级审计报告

- **调研日期**：2026-12-25
- **调研范围**：`d2-server-mods` 仓库全部 11 个插件源码、默认配置文件（`.ini` / `.json`）、发布产物（`bin/*.dll`）及上级工作区基线文件（`Game.exe`、`Missiles.txt`）
- **目标宿主环境**：Diablo II Lord of Destruction **1.14d** 单体 `Game.exe`（固定基址 `0x00400000`，关闭 ASLR；实测文件版本 `1.14.3.71`，SHA-256 `631066C1649C4EA9FFE48BF97E24C00BCA1F7A6759C21150F1A79982589ADAAF`），运行于基于 `jaenster/d2-dedicated-server` 的 Wine / Linux / Kubernetes 容器集群
- **基线提交**：`de19bd9`（全仓库 11 个插件的 `bin/*.dll` 均与各自 `src/` 最新提交一致，无陈旧二进制）

---

## 一、核心结论（Executive Summary）

1. **直接掉落概率公式：零影响（不会改变单只怪物/单次掷骰的原生符文掉率）**
   - 经逐行审查全部 11 个插件源码，并逐一核验全部 **27 处内存 Hook / Patch**（覆盖 26 个 `Game.exe` 虚拟地址）及 1 处运行时数据表写入，**没有任何插件**接触或修改以下任何机制：
     - `TreasureClassEx`、`Runes 1~17`、`Act X Good` 等宝藏类表与符文权重；
     - `NoDrop` 计算、房间人数（`/players`）或组队加成；
     - 怪物死亡原生掉落函数链（`ITEMS_Drop*`、`MONSTER_DropTreasure`、`ITEMS_RollItem`）；
     - MF（寻宝率）、首杀（Quest Drop）、女伯爵（Countess）或牛王（Cow King）专属掉落表；
     - 引擎主随机数状态 `pGame->pSeed` / `pUnit->pSeed` 或 `D2Common` 64-bit LCG 随机数函数。
2. **服务器符文实际产出与高符体感：存在显著的间接/机制放大效应（尤其多插件叠加时）**
   - **`baal_waves`（直接放大王座/巴尔掉落掷骰次数）**：按仓库默认 `baal_waves.json` 配置，常规回退模式下地狱难度巴尔五小队（含小怪）与世界之石大殿最终巴尔均按 **3 倍生成**（`fallback_multiplier = 3`、`chamber_baal_count = 3`），每只克隆怪均独立走原版 `SERVER_KillMonster` 掉落链，单车地狱巴尔符文掷骰次数约提升至原版的 **3 倍**；深渊团本模式下虽不直接把符文设为固定奖励，但每车必产 **6 件精英暗金**（第 3～5 波各 2 件）且包含大量高 TC 首领（如海法斯特、混沌三统领、电鬼群等）。
   - **`rune_exchange`（高符文直接兑换渠道，与 `baal_waves` 产生强叠加）**：默认配置下，全难度向任意商人出售 170 种底材范围内的**任意精英暗金装备或暗金戒指/项链/护身符**，均在商人杂项页 100% 刷出 **18# Ko ~ 30# Ber**（其中 24# Ist 以上占 `19.19%`，26# Vex 以上占 `9.09%`，30# Ber 占 `0.79%`）。与 `baal_waves` 联用时，可形成高产出的中高级符文兑换循环。
   - **效率倍增类插件（不改单次概率，但大幅抬高单位时间刷图击杀量）**：`cow_portal`（无限刷高符产区奶牛关）、`anya_portal`（保留**安雅红门**速刷皮叔/尼拉塞克）、`infinite_ammo`（**弹药与投掷物**零消耗与**近战隐性消耗**免疫，标马/弓马刷牛零中断）、`viper_bug_fix`（修复**墓穴毒蛇伤害缺陷**）与 `mana_burn_fix`（修复法力燃烧 256 倍秒空蓝）。
3. **全部启用时发现一处实锤多插件 Hook 冲突（与符文爆率无关，但会影响功能正确性）**
   - `announcement`（`announcement/src/main.zig:92`）与 `baal_waves`（`baal_waves/src/main.zig:346`）同时 Hook 了 **`0x0052FD19`**（`QSERVER_TickAllGames` 内 `call 0x0052D870`），且**均未校验原字节、未链式回调前一个 Hook**，直接硬编码 `jmp 0x0052D870`。后加载的 DLL 会静默覆盖先加载 DLL 的帧循环回调（按字母序挂载时，`announcement` 的周期定时广播会完全失效）。
4. **若实测确认是“单只普通怪物原生地面符文掉率异常偏高”**
   - 问题不在本仓库 11 个插件源码内，需优先排查服务端外部因素（见第六节排查清单：`/moddata` 或 `-direct -txt` 自定义 `TreasureClassEx.txt`、`Patch_D2.mpq`、容器 `/mods/` 内是否存在仓库外第三方 DLL、房间人数对 `NoDrop` 的压缩效应，以及 1.13c/1.14d 原版高符掉率相对 1.12a 已上调 4～16 倍的版本基线差）。

---

## 二、仓库清点与基线核验

### 2.1 插件清单与二进制同步状态

仓库 `plugins/` 共包含 **11 个独立插件**（4 个功能型可配置插件 + 7 个即插即用插件/即插即用静默插件），经核对 `git log` 全部 `bin/*.dll` 均在对应 `src/` 的最新提交中重编同步：

| 插件目录 | 形态分类 | 最新源码 & DLL 提交 | 配置文件 |
| :--- | :--- | :--- | :--- |
| `announcement` | 功能型可配置插件 | `19a82b9` | `announcement.ini` |
| `anya_portal` | 即插即用静默插件 | `f5581f0` | 无 |
| `baal_waves` | 功能型可配置插件 | `19a82b9` | `baal_waves.json`（注：`bin/baal_waves.ini` 为历史遗留文件，当前 `config.zig` 仅读取 JSON） |
| `cmdline_fix` | 即插即用静默插件 | `f5581f0` | 无 |
| `cow_portal` | 即插即用插件 | `d83cb68` | 无 |
| `cube_enhance` | 功能型可配置插件 | `d248296` | `cube_enhance.ini` |
| `infinite_ammo` | 即插即用静默插件 | `b9c6247` | 无 |
| `larzuk_socket` | 即插即用静默插件 | `ea3dce3` | 无 |
| `mana_burn_fix` | 即插即用插件（带日志） | `19a82b9` | 无 |
| `rune_exchange` | 功能型可配置插件 | `19a82b9` | `rune_exchange.ini` |
| `viper_bug_fix` | 即插即用静默插件 | `de19bd9` | 无 |

### 2.2 上级工作区基线文件核查

- `C:\Users\胡润迪\Desktop\D2\Game.exe`：大小 `3,618,792` 字节，PE `FileVersion = 1.14.3.71`（标准 Diablo II 1.14d 合并单体程序，`.text` 虚拟基址 `0x00401000`、`.data` `0x00705000`）。全部 26 个被 Hook / Patch 的虚拟地址已直接对照该 PE 文件逐字节验证，与源码期望的 1.14d 原版字节 **100% 吻合**。
- `C:\Users\胡润迪\Desktop\D2\Missiles.txt`：大小 `192,979` 字节，为 1.14d 官方解包投射物数据表，系开发 `viper_bug_fix`（`de19bd9`）时的离线对照参考文件，服务端并未通过本仓库插件加载该文件。

---

## 三、全部插件 Hook / Patch 汇总与掉落影响评估总表

> 以下按目标模块（全部位于 `Game.exe`，ImageBase `0x00400000`）的虚拟地址由低到高排序，列出仓库全部 **27 处代码/指针修改**与 **1 处数据表写入**。

| # | 目标 VA（长度） | 1.14d 原字节（实测核验） | 所属插件 | 补丁/Hook 机制与目标函数 | 源码证据 | 接触掉落/RNG 链路？ | 多插件冲突评估 |
| :-: | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `0x00405755` (2B) | `7C 1F` | `cmdline_fix` | 字节补丁：`jl +0x1F` → `jmp +0x1F` (`EB 1F`)，解除 256 字节命令行断言 | `cmdline_fix/src/patcher.zig:10-12` | 否 | 无（幂等校验，全插件同开必需） |
| 2 | `0x0052D5E1` (5B) | `E8 3A E0 02 00` | `larzuk_socket` | Call-Site Hook（`D2GAME_ClientJoin` 内 `call 0x0055B620`），地狱击杀督军山克后恢复 A5Q1 Bit 1 | `larzuk_socket/src/patcher.zig:8-9`, `main.zig:278-295` | 否 | 无 |
| 3 | `0x0052D6F2` (5B) | `E8 49 D3 01 00` | `announcement` | Call-Site Hook（`D2GAME_ClientJoin` 内 `call 0x0054AA40`），进房推送欢迎公告 Packet `0x26` | `announcement/src/d2engine.zig:65-66`, `main.zig:17-37` | 否 | 无（与 #2 相距 273B） |
| 4 | **`0x0052FD19` (5B)** | `E8 52 DB FF FF` | **`announcement`** | Call-Site Hook（`QSERVER_TickAllGames` 内 `call 0x0052D870`），房内定时广播（本地 LCG，不碰引擎种子） | `announcement/src/d2engine.zig:70-71`, `main.zig:45-61` | 否 | **【严重冲突】与 #5 重叠覆写** |
| 5 | **`0x0052FD19` (5B)** | `E8 52 DB FF FF` | **`baal_waves`** | Call-Site Hook（同上 `0x0052FD19`），深渊团本结束后自动退出倒计时（默认 `auto_exit_seconds=0`） | `baal_waves/src/d2engine.zig:277-278`, `main.zig:118-135` | 否 | **【严重冲突】与 #4 重叠覆写** |
| 6 | `0x0054E67E` (5B) | `E8 2D 63 05 00` | `baal_waves` | Call-Site Hook（巴尔五小队刷怪点 `call 0x005A49B0`），回退模式 3 倍生成或深渊模式替换波次 | `baal_waves/src/d2engine.zig:272`, `main.zig:14-31`, `spawner.zig:162-322` | **间接影响**：倍增怪物数 → 3 倍原版掉落掷骰 | 与 #22 处于调用者/被调者关系（无地址覆盖，存在逻辑联动） |
| 7 | `0x0054E761` (5B) | `E8 2A FD FF FF` | `baal_waves` | Call-Site Hook（世界之石大殿巴尔刷怪点 `call 0x0054E490`），回退模式 3 倍巴尔或深渊超级巴尔 | `baal_waves/src/d2engine.zig:273`, `main.zig:39-57`, `spawner.zig:326-399` | **间接影响**：3 倍巴尔 → 3 倍巴尔原版掉落掷骰 | 无 |
| 8 | `0x00559E8B` (6B) | `0F 84 E9 01 00 00` | `infinite_ammo` | 字节补丁：`je` → `jmp 0x0055A07A; nop`，跳过投掷武器**近战隐性消耗** | `infinite_ammo/src/patcher.zig:46-48` | 否 | 无 |
| 9 | `0x0056C33D` (7B) | `8B F8 83 EF 01 79 09` | `infinite_ammo` | 字节补丁：`sub edi, 1; jns` → `cmp edi, 0; jg`，**弹药与投掷物**远程消耗不减量 | `infinite_ammo/src/patcher.zig:20-22` | 否 | 无 |
| 10 | `0x0056C3D7` (3B) | `8D 47 01` | `infinite_ammo` | 字节补丁：`lea eax, [edi+1]` → `lea eax, [edi]`，保持返回值语义一致 | `infinite_ammo/src/patcher.zig:31-33` | 否 | 无 |
| 11 | `0x0057A2F7` (5B) | `E8 04 99 FE FF` | `larzuk_socket` | Call-Site Hook（拉苏克打孔被拒分支 1 `call 0x00563C00`），改为安全退回背包 | `larzuk_socket/src/patcher.zig:16`, `main.zig:320-335` | 否 | 无 |
| 12 | `0x0057A34F` (5B) | `E8 AC 98 FE FF` | `larzuk_socket` | Call-Site Hook（拉苏克打孔被拒分支 2 `call 0x00563C00`），改为安全退回背包 | `larzuk_socket/src/patcher.zig:17`, `main.zig:320-335` | 否 | 无 |
| 13 | `0x0057A477` (5B) | `E8 44 D3 00 00` | `larzuk_socket` | Call-Site Hook（拉苏克消耗任务奖励 `call 0x005877C0`），地狱难度保留 A5Q1 Bit 0/1 | `larzuk_socket/src/patcher.zig:12-13`, `main.zig:299-315` | 否 | 无 |
| 14 | `0x0057CCB0` (6B) | `55 8B EC 83 EC 20` | `baal_waves` | Inline JMP6 Hook（`SERVER_KillMonster` 入口，支持链式调用 `d2gs.dll`），仅在深渊模式下拦截三块暗金护身符重随及发放固定奖励 | `baal_waves/src/d2engine.zig:280`, `main.zig:63-116`, `spawner.zig:473-907` | **挂载在死亡链路，但不改原生符文掉落/概率**（仅深渊模式追加非符文固定奖励） | 无（已做 `prev_killmonster_entry` 链式兼容） |
| 15 | `0x0058B9D7` (6B) | `0F 85 C5 00 00 00` | `anya_portal` | 字节补丁：`jnz 0x0058BAA2` → 6x `nop`，跳过**痛苦之厅小站**关闭**安雅红门**判断 | `anya_portal/src/patcher.zig:15-17` | 否（仅提升刷皮叔/神殿效率） | 无 |
| 16 | `0x00593E5E` (5B) | `E8 FD 84 0C 00` | `cow_portal` | Call-Site Hook（牛王死亡队伍通知 `call setQuestBit`），拦截写 Quest 4 Bit 10 | `cow_portal/src/patcher.zig:10`, `main.zig:139-148` | 否（仅允许无限开牛关） | 无 |
| 17 | `0x00593EF6` (5B) | `E8 65 84 0C 00` | `cow_portal` | Call-Site Hook（牛王击杀者回调 `call setQuestBit`），拦截写 Quest 4 Bit 10 | `cow_portal/src/patcher.zig:12`, `main.zig:139-148` | 否 | 无 |
| 18 | `0x00594174` (5B) | `E8 97 81 0C 00` | `cow_portal` | Call-Site Hook（牛关开门检测 `call testQuestBit`），清除并绕过 Quest 4 Bit 10 | `cow_portal/src/patcher.zig:8`, `main.zig:125-135` | 否 | 无 |
| 19 | `0x0059F91A` (5B) | `E8 41 BF 0A 00` | `viper_bug_fix` | Call-Site Hook（`call 0x0064B860 MISSILES_CalculateDamageData`），对**毒蛇毒云**（`Id 649`）执行后置纯毒素过滤 | `viper_bug_fix/src/patcher.zig:9-13`, `main.zig:131-140`, `viper_policy.zig:94-100` | 否 | 无 |
| 20 | `0x005A20BF` (3B) | `C1 E6 08` | `mana_burn_fix` | 字节补丁：`shl esi, 8` → 3x `nop`（`MONSTERUNIQUE_UMod25_ManaSteal` 最小吸蓝） | `mana_burn_fix/src/d2engine.zig:22-26` | 否 | 无 |
| 21 | `0x005A20D7` (3B) | `C1 E7 08` | `mana_burn_fix` | 字节补丁：`shl edi, 8` → 3x `nop`（`MONSTERUNIQUE_UMod25_ManaSteal` 最大吸蓝） | `mana_burn_fix/src/d2engine.zig:23-26` | 否 | 无 |
| 22 | `0x005A49B0` (9B) | `55 8B EC 81 EC 10 01 00 00` | `rune_exchange` | Inline JMP+4xNOP Hook（`D2Game_SpawnSuperUnique` 入口），单房间触发 DC 后替换首个暗金固定怪为超级暗黑（ID 333） | `rune_exchange/src/d2engine.zig:120,404-431`, `main.zig:33-64` | 否（仅替换一次 SuperUnique 为 DC，必掉毁灭小符） | 无地址覆盖（与 #6 为调用链关系） |
| 23 | `0x005B23C0` (6B) | `55 8B EC 83 EC 28` | `baal_waves` | Inline JMP6 Hook（`D2GAME_SpawnMonster` 入口），深渊模式下禁用超级暗黑/墨菲斯托召唤小怪 | `baal_waves/src/d2engine.zig:284`, `main.zig:155-199`, `spawner.zig:418-457` | 否 | 无（链式保存 `prev_spawnmonster_entry`） |
| 24 | `0x005E924A` (5B) | `E8 C1 F5 FF FF` | `baal_waves` | Call-Site Hook（Diablo AI），深渊模式下绕过 `d2gs.dll` Uber 召怪 AI | `baal_waves/src/d2engine.zig:288`, `main.zig:205-244` | 否 | 无（链式保存 `prev_diablo_ai_call`） |
| 25 | `0x005FD200` (5B) | `C2 04 00 CC CC` | `baal_waves` | Inline JMP5 Hook（Mephisto 召怪点），深渊模式下屏蔽 `d2gs.dll` 骷髅召唤 | `baal_waves/src/d2engine.zig:292`, `main.zig:249-283` | 否 | 无（链式保存 `prev_mephisto_ai_call`） |
| 26 | `0x006E0EB0` (4B) | `20 BB 54 00` (`0x0054BB20`) | `rune_exchange` | 封包跳转表 Hook（C2S Packet `0x33` 售卖），卖精英暗金在商人杂项页刷 18#~30# 符文；地狱卖 33# 触发 DC | `rune_exchange/src/d2engine.zig:117,364-383`, `exchange.zig:156-322` | **不改掉落率，但直接以商店兑换产出高级符文**（本地 SplitMix32 PRNG） | 无（链式保存 `g_next_sell_handler`） |
| 27 | `0x006E0F90` (4B) | `C0 C7 54 00` (`0x0054C7C0`) | `cube_enhance` | 封包跳转表 Hook（C2S Packet `0x4F` 赫拉迪克方块合成），暗金重洗/单属性提满/灵气附魔/EBUG 打孔 | `cube_enhance/src/d2engine.zig:168,266-288`, `dispatcher.zig:109-203` | 否（不产符文，反而消耗 26#/28#/30#/31# 符文；本地 SplitMix32 PRNG） | 无（链式保存 `g_next_cube_handler`） |
| (数据) | `*0x0096C854` | 运行时 `UniqueItems` 表 | `baal_waves` | `DllMain` 调用 `setUniqueCharmsEnabled(true)` 置位 `cm1`/`cm2`/`cm3` 的 `enabled` 标志 | `baal_waves/src/main.zig:310-311`, `d2engine.zig:953-1010` | 否（仅涉及暗金护身符，与符文无关；且若 `DllMain` 早于 TXT 加载则因表指针为 0 直接跳过） | 无 |

---

## 四、高关注度插件深度审计（第一手源码实证）

### 4.1 `baal_waves`：唯一挂载在怪物死亡链路上的插件

`baal_waves` 是全部 11 个插件中**唯一 Hook 了怪物死亡函数 `SERVER_KillMonster`（`0x0057CCB0`）**的插件，因此是本次排查的最高优先级目标。经逐行跟踪其汇编跳板与业务代码：

1. **普通野外怪物死亡（非深渊团本模式或非王座/大殿场景）**：
   - `Hook_KillMonsterShim`（`baal_waves/src/main.zig:79-116`）保存 `EBX/ESI/EDI`，将原始栈参 `bRemove`（`[esp+20]`）与 `pAttacker`（`[esp+16]`，推入 `bRemove` 后顺移至 `[esp+20]`）原样转发给 `KillMonster_Relocated`（原版 `SERVER_KillMonster` 或上游 `d2gs.dll` 的 `killMonsterShim`），栈平衡 `ret $8` 严格正确。
   - `preKillMonster`（`spawner.zig:476-491`）、`postKillMonster`（`spawner.zig:496-511`）和 `onKillMonster`（`spawner.zig:701-907`）均严格判断 `state.is_raid`（且前两者同时校验场景为 `LEVEL_THRONE_OF_DESTRUCTION = 131` 或 `LEVEL_WORLDSTONE_CHAMBER = 132`）。
   - **结论**：对于普通房间（非深渊模式）或王座/大殿外的任何怪物，三个回调均直接早退（zero side-effect），**既不修改任何掉落表、也不触碰任何随机数种子、也不触发二次掉落**。
2. **常规回退模式下的地狱巴尔车（最显著的符文产出放大点）**：
   - 当未携带钥匙 `key ` 进入地狱难度毁灭王座时，`onPresetSpawnSuperUnique`（`spawner.zig:290-322`）按 `baal_waves.json` 默认值 **`fallback_multiplier = 3`** 循环调用原版 `0x005A49B0` 3 次，将五小队（每队含金怪及其原生小怪群）全部 3 倍刷出；`onPresetSpawnMonster`（`spawner.zig:380-399`）按 **`chamber_baal_count = 3`** 循环调用原版 `0x0054E490` 3 次，在世界之石大殿刷出 **3 只完整巴尔**。
   - 每一只克隆怪物与巴尔死亡时，都会独立走完暴雪原版 1.14d 的 TreasureClass 掉落流程。虽然单只怪的符文掉落概率公式未变，但**单次巴尔车内的有效符文掉落掷骰次数直接翻了约 3 倍**（特别是第 3 波 3 倍议会成员与 3 只 mlvl 99 巴尔）。
3. **深渊团本模式（携带钥匙 `key `）**：
   - `onKillMonster`（`spawner.zig:730-898`）会在第 1～5 波首领死亡后调用 `spawnEliteBase` / `spawnEliteUnique` 额外生成固定奖励，在超级巴尔死亡后生成 `elx `（灵药）和 `std `（英雄旗帜）。
   - 核查 `d2engine.zig:1416-1627` 中的 `ELITE_UNIQUES`、`ELITE_RUNWORD_BASES`、`ETH_ELITE_RUNWORD_BASES` 与 `baal_waves.json:412-426`：**固定奖励池内不包含任何符文**，且随机抽取完全使用插件独立的 SplitMix64 状态 `g_rng_state`（`d2engine.zig:324-399`，`rdtsc` + QPC 熵源），不读写 `pGame->pSeed`。
   - `postKillMonster`（`spawner.zig:513-582`）仅拦截并移除深渊地牢内掉落的三块暗金护身符（毁灭/火炬/基德）并重随一件精英暗金，不触碰符文。
   - **但**：深渊模式每波配置了大量高 TC 怪物（海法斯特、混沌三统领、电鬼群等）且第 3～5 波必掉 **6 件精英暗金**，当与 `rune_exchange` 同时启用时，这些精英暗金可直接兑换为 6 枚 18#～30# 高级符文。

### 4.2 `rune_exchange`：不改怪物掉落，但直接提供高号符文兑换产出

- **Hook 点**：
  1. `0x006E0EB0`（Packet `0x33` 售卖分发指针，`rune_exchange/src/d2engine.zig:117,364-383`），链式保存 `g_next_sell_handler`；
  2. `0x005A49B0`（`D2Game_SpawnSuperUnique` 入口 9 字节 Inline Hook，`d2engine.zig:120,404-431`），仅在当前房间已售出触发物（默认地狱难度售出 `r33 ` 佐德符文）且 `dc_pending == true` 时，将下一次 SuperUnique 替换为超级暗黑破坏神（Class ID `333`），随后立即结束 pending 状态，不涉及符文掉落。
- **符文生成路径**（`rune_exchange/src/exchange.zig:270-322`）：
  - 玩家向任意 NPC 出售品质为暗金（`dwQuality == 7`）且底材命中 `elite_codes_sorted`（170 种精英底材 + 暗金戒指 `rin ` / 项链 `amu ` / 护身符 `cm1`/`cm2`/`cm3` / 珠宝 `jew `）的物品时，插件先设置 `ITEMFLAG_NON_BUYBACK`（`0x00400100`）交由原版售卖函数销毁，再使用本地 SplitMix32 PRNG（`prng.zig:4-20`）按权重调用 `D2GAME_GenerateNpcItem`（`0x00576330`）在商人杂项页生成一枚 `ilvl = 90` 的符文。
  - 按 `bin/rune_exchange.ini` 默认配置（`MinRune=18`, `MaxRune=30`，总权重 `4455`）：
    - 18# Ko ~ 23# Mal：权重和 `3600 / 4455`（**`80.81%`**）
    - 24# Ist ~ 25# Gul：权重和 `450 / 4455`（**`10.10%`**）
    - 26# Vex ~ 30# Ber：权重和 `405 / 4455`（**`9.09%`**，其中 28# Lo `1.57%`、29# Sur `1.12%`、30# Ber `0.79%`）
- **结论**：本插件**完全不干预任何怪物掉落逻辑或引擎 RNG**，但开启后会极大提升整个服务器的中高级符文总供给量。

### 4.3 `cube_enhance`：仅拦截方块合成，净消耗而非产出符文

- **Hook 点**：仅替换 `0x006E0F90`（Packet `0x4F` 赫拉迪克方块合成跳转表项，`cube_enhance/src/d2engine.zig:168,266-288`），链式保存 `g_next_cube_handler`。
- **配方逻辑**（`dispatcher.zig:147-180` + `bin/cube_enhance.ini`）：
  - `UniqueMaximize`：消耗 `soj` + `wms`（不涉符文）；
  - `UniqueReroll`：消耗 `r26`（Vex）+ `yps`；
  - `AuraRecipe1~4`：分别消耗 `r26`、`r28`、`r30`、`r31` + `wms`；
  - `EbugSocket`：后置对无形普通防具的根 Stat 31（防御）乘 1.5 倍。
- **RNG 审计**：全部采用本地 SplitMix32 PRNG（`cube_enhance/src/prng.zig`）；`UniqueReroll` 调用 `0x00558D90` 时显式填入自定义 `nInitSeed` / `nModSeed`，仅在玩家点击合成按钮时执行，不干扰怪物掉落链。
- **结论**：对符文掉落率零影响，在经济层面属于高级符文回收口（Sink）。

### 4.4 其余 8 个插件快速核查结论

| 插件 | 核心行为 | 是否触碰掉落/RNG | 间接刷图效率影响 |
| :--- | :--- | :--- | :--- |
| `announcement` | 仅在 `ClientJoin` 与 `GameTick` 发送 Packet `0x26` 公告（随机模式用本地 LCG `(frame ^ 0x9E3779B9) *% 1103515245 +% 12345`） | 否（注意：**不包含任何掉落广播 Hook**） | 无 |
| `anya_portal` | NOP `0x0058B9D7` 6 字节，保留**安雅红门** | 否 | 提升皮叔/神殿速刷效率 |
| `cmdline_fix` | 改 `0x00405755` 2 字节解除命令行长度断言 | 否 | 无（多插件同开必需） |
| `cow_portal` | 拦截 `Quest 4 Bit 10` 读写，允许击杀牛王后无限开牛关 | 否（保留原版牛王掉落） | **高**：地狱奶牛关是最顶级的高符文刷取区之一，无限开门大幅提高全服刷牛频率 |
| `infinite_ammo` | 3 处字节补丁跳过远程数量递减与**近战隐性消耗** | 否 | 中：标马/弓马刷牛关、混沌与王座效率明显提升 |
| `larzuk_socket` | 地狱难度保留 A5Q1 Bit 1，拒绝物品退回背包 | 否 | 无（仅加速底材打孔成型） |
| `mana_burn_fix` | NOP `0x005A20BF`/`0x005A20D7` 消除法力燃烧 256 倍 Bug | 否 | 中：近战与法师刷高密度怪物区生存与效率提升 |
| `viper_bug_fix` | 仅对**毒蛇毒云**（`Id 649`）清零非毒素伤害字段 | 否 | 低-中：尼拉塞克神殿刷钥匙/刷怪更安全 |

---

## 五、全插件同时启用时的底层冲突与稳定性审查

除符文掉落问题外，本次全量汇编与地址交叉审计发现以下 **3 项多插件共存隐患**（均不会导致符文爆率偏高，但建议在生产集群中修复）：

1. **【P1 实锤地址冲突 · 已修复】`announcement` vs `baal_waves` 争抢 `0x0052FD19`（`QSERVER_TickAllGames` 帧循环）**
   - **冲突证据（修复前）**：
     - `announcement/src/d2engine.zig:70` & `main.zig:92`：`hookCallSite(0x0052FD19, &Hook_GameUpdate)` → 跳板尾跳硬编码 `movl $0x0052d870, %eax; jmp *%eax`（`main.zig:55-57`）。
     - `baal_waves/src/d2engine.zig:277` & `main.zig:346`：`hookCallSite(0x0052FD19, &Hook_GameTick)` → 跳板尾跳同样硬编码 `movl $0x0052D870, %eax; jmp *%eax`（`main.zig:131-132`）。
   - **修复前实际后果**：两者均未读取保存该位置原有目标地址，也未执行原字节校验。全部插件同时启用时，后加载者直接覆盖先加载者（字典序加载时 `announcement` 周期公告失效；反序时 `baal_waves` 自动退出倒计时失效）。
   - **修复方案（已落地）**：`announcement`（`0x0052D6F2` 与 `0x0052FD19`）与 `baal_waves`（`0x0052FD19`）均已改为校验 `0xE8` 操作码、解码并保存 `prev_game_tick_call`、跳板尾跳 `jmp *_prev_game_tick_call` 的链式调用点 Hook，且卸载时仅在当前字节仍为自身补丁时恢复捕获到的原始 5 字节，已通过正/反加载序及乱序卸载单元测试。

2. **【P2 高基址 `rel32` 有符号转换溢出风险 · 已修复】**
   - `announcement/src/d2engine.zig`、`baal_waves/src/d2engine.zig`、`rune_exchange/src/d2engine.zig` 原有 5 处 `@as(i32, @intCast(@as(isize, ...)))` 已全部统一改为 32 位无符号回绕算术 `target -% site -% 5`，并补充 `>= 0x80000000` 高基址单元测试与 `ReleaseSafe` 重编产物。

3. **【P3 `baal_waves` 与 `rune_exchange` 的预期内逻辑联动】**
   - `baal_waves` Hook `0x0054E67E`（调用点），`rune_exchange` Hook `0x005A49B0`（函数入口），无内存地址重叠。当房间内刚通过卖 33# 触发了超级暗黑（`dc_pending = true`）且随后触发地狱王座巴尔五小队回退刷怪时，`baal_waves` 调用 `0x005A49B0` 会命中 `rune_exchange` 并将第一只波次金怪替换为超级暗黑（符合原版 DC 规则，非 Bug）。

---

## 六、服务端“符文掉落概率异常偏高”外部排查清单

> **边界声明**：以下内容属于 **本仓库 11 个插件源码之外的外部运维/架构排查建议**，并非来自本仓库源码实证，用于在排除上述插件因素后继续定位生产服真实原因。

如果服主/玩家确认异常的是**“单只普通怪物地面原生掉落高号符文的概率明显高于 1.14d 原版”**（而非 `baal_waves` 3 倍王座/巴尔或 `rune_exchange` 暗金换符文所致），建议按以下优先级逐项核查服务端容器：

1. **检查 `d2-dedicated-server` 是否挂载了自定义 Excel TXT 或修改过的 MPQ**：
   - 检查 K3s Deployment（如 `deployment/d2gs-1-14d`）的环境变量 `D2GS_EXTRA_ARGS` 是否包含 `-direct -txt`，以及容器内 `/moddata/data/global/excel/TreasureClassEx.txt`（或覆盖的 `Patch_D2.mpq`）是否存在改动。
   - 重点比对 `TreasureClassEx.txt` 中 `Runes 1`～`Runes 17` 的 `Prob1`/`Prob2`、`Act 1~5 (H) Good` 的 `Prob`（原版 `Act 5 (H) Good` 中 `Runes 17` 权重为 `14`，珠宝/宝石等总和远大于此），以及各怪物 TC 的 `NoDrop` 列是否被批量调低或清零。
2. **盘点生产容器 `/mods/`（及 `/mods2/`）实际挂载的完整 DLL 列表与启动命令行**：
   - 通过 `kubectl exec` 检查容器内 `/mods/` 与 `Game.exe` 实际 `--loaddll` 参数，确认是否存在**未纳入本 Git 仓库的第三方插件或老旧测试 DLL**（例如单独打过 `NoDrop=0`、多倍掉落或强制模拟高 `/players` 的 DLL），以及上游 `d2gs.dll` 自身版本与配置（`expmod` 等内置开关通常只改经验，但也应核对其配置与版本）。
3. **核查房间人数（含多开/挂机小号）对 `NoDrop` 的指数压降效应**：
   - Diablo II 1.14d 的 `NoDrop` 并非线性变化，而是以有效人数 `N_eff = 1 + floor(同区域组队人数/2) + floor(非同区域人数/2)` 做幂次计算。以常见普通怪物（基础 `NoDrop = 100 / 160 = 62.5%`）为例：
     - `P1`（单人）：不掉物概率 `62.5%`，掉物率 `37.5%`
     - `P3`（或 5 人不同区）：不掉物概率骤降至 `~38.8%`，掉物率升至 `~61.2%`（**约 1.63 倍**）
     - `P5`：掉物率 `~76.0%`（**约 2.03 倍**）
     - `P7/P8`：掉物率 `~85.7%`（**约 2.29 倍**）
   - 若私服玩家普遍多开或组队刷图（叠加 `cow_portal` 无限刷牛 + `baal_waves` 3 倍王座），高符实际产出速度可达单人 P1 的 **5～10 倍以上**，极易产生“爆率调高了”的体感。
4. **核对版本认知基线（1.14d 原版 vs 1.11b/1.12a 经典记忆）**：
   - 暴雪在 **1.13c**（1.14d 完全沿用 1.13c 的 `TreasureClassEx.txt` 符文概率）中大幅上调了中高级符文原生权重，相较于 1.12a 及更早版本，**28# Lo ~ 33# Zod 的单次原生掉落概率提升了约 4～16 倍**（例如 33# Zod 约提升 16 倍，30# Ber / 31# Jah 约提升 8～10 倍）。
5. **用日志与样本数据区分“自然掉落”与“插件产出”**：
   - 检查生产服 `/mods/rune_exchange.log` 与 `/mods/baal_waves.log`，先将“商人兑换产出的 18#～30# 符文”和“3 倍巴尔/王座刷出的符文”剥离，再对单人 P1 野外常规场景（如地穴/古代通道/单人牛关）进行大样本统计，即可准确判断是否真有底层掉落率异常。
