# 暗黑破坏神 II 1.14d 服务端插件：无限开启秘密奶牛关 (Cow Portal Repeatable)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**即插即用（零 INI、零日志）、纯服务端生效、客户端零修改（100% 原版直连）、安全无缝**

---

## 一、 功能概述

在《暗黑破坏神 II》原版机制中，秘密奶牛关（The Secret Cow Level / 哞哞农场）存在一次性惩罚机制：
- 角色在某个难度（普通 Normal / 噩梦 Nightmare / 地狱 Hell）击杀母牛之王（The Cow King）后，会被永久写入 `Quest 4, Bit 10`（牛王已死标记）；
- 一旦被标记，该角色在此难度将永久无法通过赫拉迪克方块合成「维特之脚 + 回城书」开启奶牛关红门；
- 联机游戏中，同场景内任意队友击杀牛王也会导致在场队友被一同写上已杀标记。

本插件挂载即生效，无需任何配置文件或日志文件：
1. **全角色、全难度无限开启红门**：普通 / 噩梦 / 地狱三难度全部常驻生效，任何角色击杀牛王后仍可在罗格营地反复合成开启红门。
2. **三位一体保护**：
   - **开门校验放行**：拦截开门时的牛王死亡检测（`Quest 4, Bit 10`），始终放行；
   - **历史存档自动清理**：对安装插件前已击杀过牛王的老角色，在尝试合成开启红门（`0x00594174`）或由未击杀过牛王的同场景队友击杀牛王（`0x00593E5E`）时，自动将 `Quest 4, Bit 10` 清零并安全写回存档；
   - **牛王死亡写标阻断**：击杀牛王时阻断向击杀者与同场景队友写入 `Quest 4, Bit 10`。
3. **100% 保留暴雪原版规则与爆率**：
   - 保留牛王正常暗金/套装掉落；
   - 保留“必须已通关当前难度（Quest 40, Bit 0）”、“必须在第 1 幕罗格营地（Act 1 Town）”以及“单局仅开一次红门（Quest 4, Bit 11）”的原版校验。
4. **即插即用、零配置、零日志文件**：无需 `.ini` 配置文件，也不向磁盘写 `.log` 文件（仅在补丁校验失败等异常路径通过 `OutputDebugStringA` 输出调试诊断）；需停用时将 `cow_portal.dll` 重命名为 `cow_portal.dll.disable` 并重启服务端即可。

---

## 二、 逆向工程与模块结构

### 2.1 核心 Hook 点（1.14d `Game.exe`，ImageBase `0x00400000`）

本插件采用 3 处原子级 5 字节 `CALL rel32` 拦截，完全避让其他插件：

```text
[Hook 1: 0x00594174 -> Hook_CheckCowKingBit]
  └─ 拦截 0x00594140 内的 call 0x0065C310 (testQuestBit)
     └─ 若 questId == 4 && bit == 10: 清理已有 Bit 10 并返回 0 放行，其余原样透传

[Hook 2: 0x00593E5E -> Hook_SetCowKingBit] (同场景队友写标点)
[Hook 3: 0x00593EF6 -> Hook_SetCowKingBit] (击杀者写标点)
  └─ 拦截 call 0x0065C360 (setQuestBit)
     └─ 若 questId == 4 && bit == 10: 阻断写入并清理已有 Bit 10，其余原样透传
```

### 2.2 源码模块划分

```text
cow_portal/
├── build.zig           # x86-windows DLL 构建 + 宿主机 zig build test 测试入口
├── src/
│   ├── cow_policy.zig  # 纯内存任务位判定模块（无全局状态、无 Win32 依赖，含单元测试）
│   ├── patcher.zig     # 1.14d 地址与补丁生命周期模块（双阶段原字节校验、安全回绕 rel32、失败回滚、防误覆写卸载，含内存适配器测试）
│   └── main.zig        # 薄 Win32 / D2 FFI 适配器（VirtualProtect + FlushInstructionCache + DllMain）
└── bin/
    ├── cow_portal.dll
    └── cow_portal.pdb
```

---

## 三、 编译、测试与部署

### 3.1 运行宿主机单元测试
在 `cow_portal/` 目录下执行：
```bash
zig build test
```
脱离 `Game.exe` 与 Wine，在宿主机直接验证任务位策略、高位基址 `rel32` 回绕编码、原字节校验、部分失败回滚与跨插件卸载防覆写。

### 3.2 本地编译发布版
在 `cow_portal/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
编译产物自动输出至 `bin/`：
- `bin/cow_portal.dll`
- `bin/cow_portal.pdb`

### 3.3 挂载至 D2GS 服务端
仅需将 `cow_portal.dll` 放置于服务端插件目录（如 `/mods`），在启动参数添加：
```bash
Game.exe ... --loaddll cow_portal.dll
```
*(插件已内置 `0x00405755` 256 字节命令行断言幂等补丁，挂载多个 DLL 参数超长不会崩溃)*
