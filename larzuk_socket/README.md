# 暗黑破坏神 II 1.14d 服务端插件：拉苏克无限打孔 (Larzuk Infinite Socket)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**即插即用（零 INI、零日志）、纯服务端生效、客户端零修改（100% 原版直连）、安全无缝**

---

## 一、 功能概述

在《暗黑破坏神 II》原版机制中，第五幕（Act 5）铁匠拉苏克（Larzuk）的第 1 个任务（击杀督军山克）奖励为**“为一件装备增加插槽（Add Sockets）”**。每个角色在每个难度仅有 1 次打孔机会。

本插件挂载即生效，无需任何配置文件或日志文件：
1. **地狱难度无限打孔**：角色在地狱难度击杀督军山克（`Quest 0x23, Bit 0 == 1`）后，拉苏克对话菜单中的“打孔装备”选项**永久常驻**，可反复免费打孔。
2. **老角色进服自动恢复**：安装插件前已用掉地狱打孔机会的老角色，重新加入地狱房间时会自动恢复 `Bit 1 = 1`。
3. **完美保留原版规则**：
   - 普通（Normal）与噩梦（Nightmare）难度严格保持原版一次性奖励机制不变；
   - 100% 沿用暴雪原生孔数计算与打孔逻辑（白装最大孔、蓝装 1~2 孔、黄/暗金/套装 1 孔）；
   - 完全免费（0 金币）。
4. **防哈洛加斯城内掉地崩溃保护**：拦截打孔拒绝分支中原本将装备丢到地上的调用（`0x00563C00`，易在哈洛加斯城内触发客户端断言 `0x6FB55ADB`），改为将装备安全退回玩家背包。
5. **即插即用、零配置、零日志**：无需 `.ini` 配置文件，也不写 `.log` 文件；需停用时将 `larzuk_socket.dll` 重命名为 `larzuk_socket.dll.disable` 并重启服务端即可。

---

## 二、 逆向工程与模块结构

### 2.1 核心 Hook 点（1.14d `Game.exe`，ImageBase `0x00400000`）

本插件采用 4 处原子级 5 字节 `CALL rel32` 拦截，安装前双阶段校验全部原字节，部分失败自动回滚：

```text
[Hook 1: 0x0052D5E1 -> Hook_PlayerJoin] (inside D2GAME_ClientJoin)
  └─ 拦截 call 0x0055B620（在发送 Packet 0x53 任务状态包之前）
     └─ 若为地狱难度且已击杀督军山克（Bit 0 == 1）但 Bit 1 == 0，则自动恢复 Bit 1 = 1
     └─ 无损寄存器与标志位尾跳回原函数 0x0055B620

[Hook 2: 0x0057A477 -> Hook_LarzukSocketReward] (inside Larzuk socket handler)
  └─ 拦截 call 0x005877C0 (ConsumeQuestReward)
     ├─ 普通 / 噩梦难度：原样调用 0x005877C0 消耗一次性奖励
     └─ 地狱难度：跳过消耗调用，直接保持 Bit 0 = 1 与 Bit 1 = 1

[Hook 3: 0x0057A2F7 -> Hook_SafeReturnItem]
[Hook 4: 0x0057A34F -> Hook_SafeReturnItem]
  └─ 拦截打孔被拒（已打孔 / 非法装备等）时的 call 0x00563C00 (DropItemAtPlayerCoords)
     └─ 查找物品 (0x00552F60) → 移出交易节点 (0x0055FE00) → 重置位置为背包 (0x00628280) → 放回背包 (0x00560200)
     └─ 绝不触发城内丢地，消除客户端断言 0x6FB55ADB 崩溃
```

### 2.2 源码模块划分

```text
larzuk_socket/
├── build.zig               # x86-windows DLL 构建 + 宿主机 zig build test 测试入口
├── src/
│   ├── larzuk_policy.zig   # 纯内存打孔与退回策略模块（无全局状态、无 Win32 依赖，含单元测试）
│   ├── patcher.zig         # 1.14d 地址与补丁生命周期模块（双阶段原字节校验、安全回绕 rel32、失败回滚、防误覆写卸载，含内存适配器测试）
│   └── main.zig            # 薄 Win32 / D2 FFI 适配器（寄存器安全汇编包装、空指针守卫、FlushInstructionCache、DllMain）
└── bin/
    ├── larzuk_socket.dll
    └── larzuk_socket.pdb
```

---

## 三、 编译、测试与部署

### 3.1 运行宿主机单元测试
在 `plugins/larzuk_socket/` 目录下执行：
```bash
zig build test
```
脱离 `Game.exe` 与 Wine，在宿主机直接验证地狱难度/督军前置判定、普通与噩梦原版消耗透传、安全退回背包步骤、高位基址 `rel32` 回绕编码、原字节校验、部分失败回滚与跨插件卸载防覆写。

### 3.2 本地编译发布版
在 `plugins/larzuk_socket/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
编译产物自动输出至 `bin/`：
- `bin/larzuk_socket.dll`
- `bin/larzuk_socket.pdb`

### 3.3 挂载至 D2GS 服务端
仅需将 `larzuk_socket.dll` 放置于服务端插件目录（如 `/mods`），在启动参数添加：
```bash
Game.exe ... --loaddll larzuk_socket.dll
```
*(若同时挂载多个插件导致命令行超过 256 字节，请一并挂载独立的 [cmdline_fix](../cmdline_fix/README.md) 插件。)*
