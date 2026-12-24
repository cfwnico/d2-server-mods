# 暗黑破坏神 II 1.14d 服务端插件：墓穴毒蛇伤害缺陷修复 (Viper Bug Fix)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**即插即用静默插件（零 INI、零日志、零调试输出）、客户端零补丁、纯服务端后置过滤、原字节严格校验**  
> **架构决策记录**：[ADR-0002: Post-Calculation Damage Filtering at 0x0059F91A](../docs/adr/0002-viper-bug-fix-post-calc-damage-filtering.md)

---

## 一、 功能概述

在《暗黑破坏神 II》1.14d 原版服务端中，第五幕瓦特之厅（尼拉塞克神殿）的墓穴毒蛇存在经典的**墓穴毒蛇伤害缺陷**：
- 墓穴毒蛇发射的主投射物**毒蛇标枪**（`Missiles.txt` `Id = 648`, `viper_poisjav`, `SrcDamage = 128`）沿飞行路径持续生成子投射物**毒蛇毒云**（`Id = 649`, `viper_poisjavcloud`）；
- `viper_poisjavcloud` 自身未配置独立 `EType/EMin/EMax/ELen/Skill`，而是通过 `SrcMissDmg = 128` 触发**父弹道伤害继承**，从**毒蛇标枪**完整复制了物理伤害以及金怪词缀带来的元素伤害与吸取效果；
- 当角色或佣兵在**毒蛇毒云**内移动、或与随从重叠触发每帧碰撞检测时，这些异常继承的物理与元素伤害会按帧重复结算，导致高血量角色在极短时间内被异常瞬秒。

本插件采用**即插即用静默插件**形态，在不修改 `Missiles.txt`、不硬编码任何毒素数值的前提下精准修复**墓穴毒蛇伤害缺陷**：
1. **100% 保留原版毒素持续伤害**：先执行暴雪原版伤害计算逻辑，再针对**毒蛇毒云**（`dwUnitType == 3` 且 `dwClassId == 649`）仅保留 `D2DamageStrc` 中的 4 个毒素字段（`pois_min`、`pois_max`、`pois_len`、`pois_count`），完整继承原版随难度缩放的毒素伤害。
2. **彻底清除异常继承伤害**：将**毒蛇毒云**其余全部伤害字段清零（包括物理伤害、命中标志、金怪火/冰/电/魔法/燃烧附魔、生命/法力/体力吸取、眩晕及恶魔/不死增伤百分比），杜绝每帧物理/元素瞬秒。
3. **不误伤其他弹道**：**毒蛇标枪**（`Id = 648`）直击伤害、`viper_fire`（`Id = 650`）以及其他所有投射物与单位均原样放行，零副作用。
4. **即插即用静默插件**：无配置文件、不写入 `.log` 文件、不调用 `OutputDebugStringA`，安装前执行严格原字节校验，停用仅需将 `viper_bug_fix.dll` 重命名为 `viper_bug_fix.dll.disable` 或移出插件目录并重启服务端。

---

## 二、 逆向工程与模块结构

### 2.1 核心 Hook 点（1.14d `Game.exe`，ImageBase `0x00400000`）

1.14d 服务端中 `MISSILES_CalculateDamageData`（`0x0064B860`，`__stdcall`）存在唯一调用点 `0x0059F91A`：

```text
[0x0059F91A] E8 41 BF 0A 00  ; call 0x0064B860 (MISSILES_CalculateDamageData)
```

- 原版函数签名：
  `void __stdcall MISSILES_CalculateDamageData(D2DamageStrc* pDamage, UnitAny* pOwner, UnitAny* pSrcMissile, UnitAny* pMissile, int32_t nSkillLevel)`
- 插件通过 5 字节 `CALL rel32` 重定向至 `hookCalculateMissileDamage`（原生 `callconv(.winapi)`，无需内联汇编）：
  1. 先原样调用 `0x0064B860` 完成原版伤害计算；
  2. 若 `pMissile != null`、`pDamage != null` 且满足 `pMissile->unit_type == 3 && pMissile->class_id == 649`（**毒蛇毒云**），仅保留 `D2DamageStrc` 偏移 `+0x34..+0x40` 的 4 个毒素字段，其余字段全部清零（总结构大小 `0x7C` = 124 字节）。

> 为什么采用后置过滤而非清空 `SrcMissDmg` 或静态 NOP？详见 [ADR-0002](../docs/adr/0002-viper-bug-fix-post-calc-damage-filtering.md)。

### 2.2 源码模块划分

```text
viper_bug_fix/
├── build.zig           # x86-windows DLL 构建 + 宿主机 zig build test 测试入口
├── src/
│   ├── viper_policy.zig # D2DamageStrc 布局断言、目标弹道判定与纯毒素后置过滤（含单元测试）
│   ├── patcher.zig      # 0x0059F91A 原字节校验、CALL rel32 编解码与安全安装/卸载（含内存适配器测试）
│   └── main.zig         # 静默 Win32 适配器（VirtualQuery + VirtualProtect + FlushInstructionCache + Hook + DllMain）
└── bin/
    ├── viper_bug_fix.dll
    └── viper_bug_fix.pdb
```

---

## 三、 编译、测试与部署

### 3.1 运行宿主机单元测试
在 `viper_bug_fix/` 目录下执行：
```bash
zig build test
```
脱离 `Game.exe` 与 Wine，在宿主机验证：
- `D2DamageStrc` 与 `UnitHeader` 编译期大小/偏移断言；
- **毒蛇毒云**（`Id 649`）仅保留 4 个毒素字段且其余字段全清零；
- **毒蛇标枪**（`Id 648`）、`viper_fire`（`Id 650`）、非弹道单位及空指针完全不受影响；
- `0x0059F91A` 高地址（`>= 0x80000000`）无溢出 `CALL rel32` 编解码、原字节校验、幂等安装、写失败保护与外部插件链式 Hook 防覆盖卸载。

### 3.2 本地编译发布版
在 `viper_bug_fix/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
编译产物自动输出至 `bin/`：
- `bin/viper_bug_fix.dll`
- `bin/viper_bug_fix.pdb`

### 3.3 挂载至 D2GS 服务端
将 `viper_bug_fix.dll` 放置于服务端插件目录（如 `/mods`），在启动参数添加：
```bash
Game.exe ... --loaddll viper_bug_fix.dll
```
*(本插件保持单一职责，不包含命令行长度补丁；若同时挂载多个 DLL 导致命令行超过 256 字节，请配合 `cmdline_fix.dll` 使用。)*
