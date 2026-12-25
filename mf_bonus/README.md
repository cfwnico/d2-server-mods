# 暗黑破坏神 II 1.14d 服务端插件：全局寻宝值加成 (MF Bonus)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**功能型可配置插件、掉落结算层单点拦截、启动期只读冻结配置、客户端零补丁、存档零污染**  
> **架构决策记录**：[ADR-0003: `mf_bonus` 采用掉落结算层动态拦截与启动只读配置](../docs/adr/0003-mf-bonus-drop-time-interception.md)

---

## 一、 功能概述

本插件在 1.14d 纯服务端掉落品质检定路径中，为所有存在有效**归属玩家**的掉落统一叠加一份可配置的**原始寻宝值**（Raw Magic Find），并在保持原版 1.14d 递减曲线不变的前提下，交由暴雪引擎自动换算为暗金、套装与亮金的**有效寻宝值**（魔法品质不参与递减）。

核心特性：
1. **全职业、全等级、全难度统一生效**：普通、噩梦、地狱三难度下对所有职业与等级统一附加相同的**原始寻宝值**，不做额外过滤。
2. **精准归属判定，避免重复叠加**：
   - 玩家本人击杀、开箱、翻尸（`dwType == 0`）：直接判定该玩家为**归属玩家**，在原版返回值上叠加 1 次 `BonusMF`。
   - 雇佣兵或玩家召唤物击杀（`dwType == 1`）：调用原版 `AIGENERAL_GetMinionOwner`（`0x0058F0D0`）追溯其所属单位，仅当所属单位为玩家（`dwType == 0`）时判定存在有效**归属玩家**，在原版已汇总的（雇佣兵 + 玩家）**原始寻宝值**基础上叠加 1 次 `BonusMF`（绝不重复叠加）。
   - 普通敌对怪物、首领召唤的怪物随从、环境/空指针触发：无有效**归属玩家**，原样返回原版数值。
3. **启动期只读冻结与 Fail-Closed 策略**：
   - 仅在 `DLL_PROCESS_ATTACH` 启动阶段读取一次 `mf_bonus.ini` 并立即冻结，运行期高频掉落路径零锁、零文件 I/O，天然线程安全。
   - 若 `mf_bonus.ini` 缺失或不可读，插件按 **Fail-Closed** 策略自动将 `BonusMF` 设为 `0` 并在日志中输出警告，避免未知默认值意外影响掉落平衡。
4. **存档零污染与安全补丁**：
   - 不挂载临时 `StatList`、不触碰 `.d2s` 角色存档、不与 `announcement` 的进房 Hook（`0x0052D6F2`）冲突；如需向玩家公告当前服务端**原始寻宝值**活动，统一通过 `announcement` 插件配置。
   - 严格遵循安全补丁规范：`VirtualQuery` 跨页可读性校验、原版 5 字节精确比对、高基址安全无符号 `CALL rel32` 编码、页保护还原、`FlushInstructionCache` 及显式卸载所有权隔离还原。

> **说明**：第三方客户端属性面板读取本地 `Stat 80` 时不会显示本插件在服务端掉落结算层附加的**原始寻宝值**，此为有意架构取舍（详见 [ADR-0003](../docs/adr/0003-mf-bonus-drop-time-interception.md)）。

---

## 二、 逆向工程与模块结构

### 2.1 核心 Hook 点（1.14d `Game.exe`，ImageBase `0x00400000`）

1.14d 服务端 `ITEMS_RollItemQuality`（`0x00558640`）中存在唯一的**原始寻宝值**汇总调用点：

```text
[0x00558714] E8 B7 FE FF FF  ; call 0x005585D0 (原版原始寻宝值汇总函数)
```

| 固定地址 (VA) | 作用 | 调用约定 |
| :--- | :--- | :--- |
| `0x00558714` | `ITEMS_RollItemQuality` 内的唯一 MF 汇总调用点 | 5 字节 `CALL rel32`（原版字节 `E8 B7 FE FF FF`） |
| `0x005585D0` | 原版**原始寻宝值**汇总函数 | 自定义寄存器：`ESI = pKiller (?*UnitAny)`，无栈参，返回 `EAX = raw MF (i32)`，保留 `EBX/ESI/EDI/EBP` |
| `0x0058F0D0` | `AIGENERAL_GetMinionOwner` | 自定义寄存器：`ECX = pUnit (*UnitAny)`，无栈参，返回 `EAX = pOwner (?*UnitAny)` |

`Hook_GetRawMagicFind` 裸汇编跳板执行流程：
1. 以入参 `ESI = pKiller` 原样调用 `0x005585D0` 得到原版**原始寻宝值** `orig_mf`；
2. 保存 `EFLAGS / ECX / EDX`，调用 `hookAdjustRawMagicFind(pKiller, orig_mf)`；
3. 当 `Enabled == 1`、`BonusMF > 0` 且存在有效**归属玩家**时，使用有符号防溢出加法将 `BonusMF` 叠加一次并安全钳制在 `3,000,000` 以内（低于原版 `0x00558610` 中 `mf * 600` 的 `i32` 溢出边界）；
4. 恢复寄存器并返回最终**原始寻宝值**至 `EAX`，随后由原版流程按递减公式换算**有效寻宝值**。

### 2.2 源码模块划分

```text
mf_bonus/
├── build.zig           # x86-windows DLL 构建、bin/ 产物同步与宿主机 zig build test 入口
├── mf_bonus.ini        # INI 配置文件模板
├── src/
│   ├── config.zig      # 启动期只读 INI 解析（parseIniBytes 纯函数接缝 + Win32 读取 + 单元测试）
│   ├── policy.zig      # UnitHeader 布局断言、归属玩家解析与防溢出 MF 叠加策略（含单元测试）
│   ├── patcher.zig     # 0x00558714 原字节校验、CALL rel32 编解码与安全安装/卸载（含 FakeMemory 测试）
│   ├── logger.zig      # 线程安全 OutputDebugStringA + mf_bonus.log 日志模块
│   └── main.zig        # Win32 内存适配器、裸汇编跳板、AIGENERAL_GetMinionOwner 包装与 DllMain
└── bin/
    ├── mf_bonus.dll
    ├── mf_bonus.pdb
    └── mf_bonus.ini
```

---

## 三、 配置与日志说明

### 3.1 INI 配置文件 (`mf_bonus.ini`)

插件启动时按以下顺序探测首个可读配置文件，加载后永久冻结（无运行期热重载，修改后需滚动重启服务端容器）：
1. `Z:\mods\mf_bonus.ini`
2. `/mods/mf_bonus.ini`
3. `.\bin\mf_bonus.ini`
4. `bin\mf_bonus.ini`
5. `.\mf_bonus.ini`
6. `mf_bonus.ini`

配置项仅包含 `[Settings]` 节下的 3 个键：

```ini
[Settings]
Enabled=1       ; 1=启用，0=禁用
BonusMF=200     ; 附加原始寻宝值，合法范围 [0, 100000]；负数或非法值回退为 0
LogVerbose=0    ; 0=仅记录启动/卸载关键日志（推荐），1=记录每次生效的掉落加成详情
```

### 3.2 运行日志 (`mf_bonus.log`)

日志同时输出至 Windows 调试器（`OutputDebugStringA`）以及首个可写路径（`Z:\mods\mf_bonus.log`、`/mods/mf_bonus.log`、`mf_bonus.log`）：
- 默认 `LogVerbose=0` 仅记录启动横幅、命中的 INI 路径（或缺失时的 Fail-Closed 警告）、冻结配置摘要、Hook 安装结果与显式卸载还原结果，运行期零额外日志开销；
- 排障验证时可临时设为 `LogVerbose=1` 并重启，观察每次触发的**归属玩家**追踪与**原始寻宝值**变化。

---

## 四、 编译、测试与部署

### 4.1 运行宿主机单元测试
在 `mf_bonus/` 目录下执行：
```bash
zig build test
```
脱离 `Game.exe` 与 Wine，在宿主机验证：
- INI 解析（UTF-8 BOM、`;`/`#` 注释、大小写无关匹配、`[0, 100000]` 范围钳制、非法值回退与 Fail-Closed 默认值）；
- **归属玩家**判定（玩家本人、雇佣兵、玩家召唤物单次叠加；普通敌怪、首领随从、非玩家单位与空/低址指针拦截）；
- 有符号负值 `orig_mf` 叠加与 `mf * 600` 防溢出上限钳制；
- `0x00558714` 高基址安全 `CALL rel32` 编解码、原字节校验、外部已修补所有权隔离与瞬时失败重试卸载。

### 4.2 本地编译发布版
在 `mf_bonus/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
产物自动同步输出至 `bin/`：
- `bin/mf_bonus.dll`
- `bin/mf_bonus.pdb`
- `bin/mf_bonus.ini`

### 4.3 部署至 D2GS 服务端
将 `bin/mf_bonus.dll` 与 `bin/mf_bonus.ini` 部署至服务端插件目录（如 `/mods/`；多游戏服集群需同步更新 `mods/` 与 `mods2/`，不同步 `.log`），在启动参数添加：
```bash
Game.exe ... --loaddll mf_bonus.dll
```
修改 `mf_bonus.ini` 后执行滚动重启生效：
```bash
sudo k3s kubectl rollout restart deployment/d2gs-1-14d -n realm
```
*(本插件保持单一职责，不包含命令行长度补丁；同时挂载多个 DLL 时请搭配 `cmdline_fix.dll` 使用。)*
