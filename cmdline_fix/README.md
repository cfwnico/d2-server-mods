# 暗黑破坏神 II 1.14d 服务端插件：命令行 256 字节限制补丁 (Cmdline Fix)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**即插即用（零 INI、零日志）、纯服务端微创补丁、幂等安全、零运行时开销**

---

## 一、 功能概述

在原版 1.14d `Game.exe` 的启动阶段（`0x00405755`），暴雪内置了一条命令行长度断言检查（`strlen(cmdline) < 256`，指令为 `7C 1F` / `jl +0x1F`）。当服务端通过 `--loaddll` 挂载多个特色功能插件导致总命令行超过 256 字节时，进程会在进入 `WinMain` 前直接触发致命断言并退出。

本插件将该补丁从具体业务插件中独立出来，提供单一职责的底层启动修复：
1. **解除 256 字节命令行断言**：在 `DLL_PROCESS_ATTACH` 阶段将 `0x00405755` 处的 `7C 1F`（`jl +0x1F`）改写为 `EB 1F`（`jmp +0x1F`）。
2. **字节校验与多插件幂等兼容**：写入前先读取原字节——若为原版 `7C 1F` 则执行补丁；若已被其他插件提前改为 `EB 1F` 则直接幂等放行（且卸载时不误撤回其他插件的补丁）；若遇到未知字节则拒绝写入，避免破坏非 1.14d 内存。
3. **即插即用、零配置、零日志**：无需 `.ini` 配置文件，也不写 `.log` 文件，加载完成后零运行时开销。

---

## 二、 源码模块划分

```text
cmdline_fix/
├── build.zig        # x86-windows DLL 构建 + 宿主机 zig build test 测试入口
├── src/
│   ├── patcher.zig  # 0x00405755 字节校验、幂等安装与安全卸载模块（含内存适配器测试）
│   └── main.zig     # 薄 Win32 适配器（VirtualProtect + FlushInstructionCache + DllMain）
└── bin/
    ├── cmdline_fix.dll
    └── cmdline_fix.pdb
```

---

## 三、 编译、测试与部署

### 3.1 运行宿主机单元测试
在 `plugins/cmdline_fix/` 目录下执行：
```bash
zig build test
```

### 3.2 本地编译发布版
在 `plugins/cmdline_fix/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
编译产物自动输出至 `bin/`：
- `bin/cmdline_fix.dll`
- `bin/cmdline_fix.pdb`

### 3.3 挂载至 D2GS 服务端
将 `cmdline_fix.dll` 放置于服务端插件目录（如 `/mods`），在启动参数添加：
```bash
Game.exe ... --loaddll cmdline_fix.dll ...
```
*(建议将 `cmdline_fix.dll` 放在 `--loaddll` 参数靠前位置，确保尽早解除 256 字节启动限制。)*
