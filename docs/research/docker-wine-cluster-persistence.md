# Docker + Wine 多节点集群存档链路与跨容器共享持久化底座调研报告

> **调研日期**：2026-12-25  
> **关联议题**：[`cfwnico/d2-server-mods#9`](https://github.com/cfwnico/d2-server-mods/issues/9)（为**虚拟多页储藏箱**架构设计 #10 / #11 提供底层事实依据）  
> **术语基准**：全文严格遵循仓库 `GLOSSARY.md`（**虚拟多页储藏箱**、**基础页**、**扩展页**、**翻页令牌**、**模式隔离域**）  
> **一手权威源**：
> 1. 上游 `jaenster/d2-dedicated-server` 源码（`main` @ `b7212d748187887521d8f76a10cdd9af0d8a4cd4`）
> 2. 本地 1.14d 单体 `Game.exe`（`3,618,792` 字节，PE `ImageBase = 0x00400000`，`DllCharacteristics = 0x0000` 关闭 ASLR）逐字节反汇编实证，并交叉核对 `ThePhrozenKeep/D2MOO`（`master` @ `4c74633c781b89b57a9ea029d3c6ada96b926669`）与仓库现有插件源码
> 3. Wine 官方源码 `wine-mirror/wine`（`master` @ `4b6832c74120862389b8a273a68a00efd1fbc288`：`server/fd.c`、`dlls/ntdll/unix/file.c`）与 Linux VFS/POSIX 文件锁规范

---

## 一、核心结论摘要（TL;DR）

1. **`jaenster/d2-dedicated-server` 已彻底移除 D2DBS，游戏服直连 Redis 读写 `.d2s`**：
   - 上游集群采用 `realmd` + `d2ingress`（或 `realmd` 内嵌边缘代理）+ 多 `d2gs`（Docker + Wine `Game.exe` + 32-bit Zig `d2gs.dll`）+ **Redis**（热态与协调中心）+ **PostgreSQL**（持久层）。
   - `d2gs.dll` 在 Wine 进程内通过 Winsock2（`ws2_32.dll`）直连 Redis，利用 `realmd:charver:<account>/<name>` Lua 脚本进行**版本号围栏写入（fenced CAS）**；`realmd` 的 `charflush` 后台协程再把 `realmd:dirty` 集合异步刷入 PostgreSQL。
   - 退房链路在 `Game.exe` 中严格按 `SavePlayer`（`0x00539E03` → `fpSaveDatabaseCharacter` 同步写 Redis）→ `onPlayerLeave`（`0x0053A028` → 推 `GAMEINFO_LEAVE` 至 `realmd:gsev`）→ `fpLeaveGame`（`0x0053A1B8`）的顺序执行；但跨节点切换仍存在 **4 类实证竞态窗口**（详见 §2.3），其中**基础页**（`.d2s`）与**扩展页**（外部存储）分属不同存储介质，若不联动刷盘，节点崩溃将在自动存盘间隔（上游默认 512 帧 / ~20 秒）内产生**物品复制或丢失**。
2. **1.14d `Game.exe` 角色唯一身份与**模式隔离域**精确偏移已逐字节实锤**：
   - 上游集群中角色名**仅在同账号内唯一，并非全服唯一**（`packages/gs-store/savequeue.zig:16-20`）；因此**扩展页**存储主键必须由 `(account_lower, char_lower, mode_scope)` 共同构成。
   - 从 `UnitAny` → `PlayerData (+0x9C pClient)` → `D2ClientStrc` 与 `D2GameStrc` 可 100% 确定性提取全部身份与**模式隔离域**字段（见 §3.1 总表）：账号名 `D2ClientStrc+0x1D`、角色名 `D2ClientStrc+0x0D`、状态位 `D2ClientStrc+0x0A`（`0x04` 硬核、`0x08` 阵亡、`0x20` 资料片、`0x40` 天梯），以及房间权威域 `D2GameStrc+0x70`（`bExpansion`）、`D2GameStrc+0x74`（`dwGameType` 天梯，已自动折算赛季过期）、`D2GameStrc+0x1D28 -> +0x08`（`D2ArenaStrc.fFlags & 0x800` 硬核）。
   - 硬核角色死亡事件已定位至 `0x0057FD36..0x0057FD88`：先 `CLIENTS_SetFlags(pClient, 0x08, 1)` 置 `DEAD` 位，紧接着若为硬核（`0x04`）立即在 `0x0057FD83` 调 `SaveGameAllGameTypes` 落盘，随后在 `0x0054C13B` 踢出房间。
3. **Wine 文件锁致命陷阱实锤与跨容器持久化底座选型结论**：
   - 经 Wine `server/fd.c` 源码逐行核实：**`CreateFileA` 的 `dwShareMode = 0`（`check_sharing`）仅在单容器 `wineserver` 内存中生效，跨 Docker 容器 100% 失效！**
   - `LockFileEx` 经 `set_unix_lock` 调用 Linux `fcntl(F_SETLK)`，在**同宿主机共享 ext4/xfs/tmpfs 挂载卷**下虽能跨独立 `wineserver` 容器互斥，但存在 5 个致命工程陷阱（FS 不支持时**静默降级返回成功**、阻塞锁跨容器触发 **100ms 死循环轮询**卡死主线程、异步锁未实现、对数据文件本身加锁会被 `MoveFileExA`/`rename` 换 inode 破坏、无法跨宿主机扩展）。
   - **选型建议**：
     - 若面向 `jaenster/d2-dedicated-server` 原生多容器/可多机扩展集群，**强烈推荐方案 2（跨容器轻量外部存储服务：通过 `ws2_32.dll` 访问 Docker 内网轻量 Sidecar 或直接复用集群已有 Redis + PostgreSQL 体系，配乐观锁版本号围栏与 ≤1~2s 严格短超时）**；上游 `d2gs.dll` 已亲身验证 32-bit Zig DLL 在 Wine 下使用 `ws2_32.dll` 的高稳定性。
     - 若部署拓扑**严格锁定单 Linux 宿主机 Docker Compose**且强约束“零新增外部服务”，**方案 1 仅在同时满足以下硬约束时可行**：挂载宿主机本地 ext4/xfs/tmpfs 卷 + 永不删除的独立 `.lock` 哨兵文件 + 非阻塞 `LockFileEx(LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY)` 配启动自检 + `temp + FlushFileBuffers(file) + MoveFileExA(MOVEFILE_REPLACE_EXISTING) + FlushFileBuffers(dir)`。

---

## 二、`d2-dedicated-server` 原生 `.d2s` 存档链路与多节点切换时序

### 2.1 集群拓扑与无 D2DBS 存档架构

根据上游 [`REALM.md`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/REALM.md)、[`docs/redis.md`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/docs/redis.md) 与 [`deploy/compose.yaml`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/deploy/compose.yaml)：

- **已废弃传统 D2DBS 与点对点控制连接**：端口 `6113`（独立 d2cs）、`6114`（d2dbs）与 `6115`（GS 控制连接）全部移除（`docs/redis.md:166-178`）。`realmd` 与各个 Docker + Wine `d2gs` 容器**彼此不直接建连**，全部通过 **Redis** 交换建房/进房指令队列（`realmd:gsq:<gsid>`）、回执（`realmd:gsreply:<seq>`）、游戏事件流（`realmd:gsev`）、角色锁（`realmd:charlock:<account>/<name>`）与热态 `.d2s` 字节流（`realmd:char:<account>:<name>`）。
- **双层存储职责划分**：
  - **Redis（热态权威读写层，必选，须配置 `noeviction` 且脏键严禁设 TTL）**：直接服务全部 `d2gs` 节点的 `.d2s` 读写与互斥锁。
  - **PostgreSQL（冷态持久层，必选）**：由每个 `realmd` 实例内无协调运行的 `charflush` 协程（[`apps/realmd/charflush.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/realmd/charflush.zig)）以 1s 空闲 / 50ms 忙碌周期扫描 `realmd:dirty`，读取版本号后将最新 `.d2s` 写入 PostgreSQL，仅当 `charver` 未变化时才通过 Lua 脚本 `clearDirtyIfUnchanged` 移出 `dirty` 集合。
- **单 `d2gs` 容器进程模型**：由 [`deploy/gs-entrypoint.sh`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/deploy/gs-entrypoint.sh) 在容器内拉起独立 `Xvfb` + 独立 `WINEPREFIX` + 独立 `wineserver` 运行 `Game.exe`，通过 `dbghelp.dll` 代理加载 `d2gs.dll` 及 `/mods/*.dll`。默认每容器最多承载 **7 房**（`apps/d2gs/d2gs.zig:63`，受 Fog 8 个内存池限制；开启 `--poolgrow` 扩展至 31 房），靠多容器水平扩展。

### 2.2 角色进房、定时存盘与退房解锁精确回调时序

结合上游 [`apps/d2gs/engine/realm.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/d2gs/engine/realm.zig)、[`apps/d2gs/runtime/autosave.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/d2gs/runtime/autosave.zig)、[`apps/d2gs/realmclient/d2cs.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/d2gs/realmclient/d2cs.zig)、[`apps/realmd/d2cs.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/realmd/d2cs.zig)、[`apps/realmd/fleet.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/realmd/fleet.zig) 以及本地 1.14d `Game.exe` 反汇编，全生命周期精确时序如下：

```mermaid
sequenceDiagram
    participant C as 客户端
    participant R as realmd
    participant RD as Redis
    participant A as d2gs 节点 A (Game.exe + d2gs.dll)
    participant PG as PostgreSQL

    Note over C,RD: 阶段 1：进房加锁与 .d2s 加载
    C->>R: MCP JOINGAME
    R->>RD: SET NX realmd:charlock:<acct>/<char> = game:<id> (TTL 60s待确认; 冲突时轮询等待 ≤1500ms)
    R->>RD: SADD realmd:gamechars:<id> & warmChar (Redis miss 时从 PG SET NX 回填)
    R->>RD: RPUSH realmd:gsq:<gsidA> (JOINGAMEREQ: gameid, token, char, account)
    A->>RD: 拉取 JOINGAMEREQ → 记入 gs_seats (char -> account)
    C->>A: TCP :4000 GAMELOGON (经 d2ingress/edge 重写 token 为 engine gameid)
    A->>A: NET_D2GS_SERVER_SrvJoinGame → fpGetDatabaseCharacter (vtable+0x08)
    A->>RD: 先读 GET realmd:charver:<acct>/<char>，再读 GET realmd:char:<acct>:<char>
    A->>A: 写回 account 到 pClient+0x1D；入队 Pending；下一 Tick pumpDelivery() → 0x005306E0 交付引擎
    A->>RD: srvtrace onPlayerJoin (0x0052C410) → 推 GAMEINFO_ENTER 到 realmd:gsev
    R->>RD: 消费 gsev → confirmGameChar (charlock 续租至 300s)

    Note over A,PG: 阶段 2：运行期定时存盘（~20s）
    A->>A: UpdateClients (0x0052D440): dwGameFrame & 0x800001FF == 0 (autosave.zig 缩至 512 帧 ≈ 20s)
    A->>A: SaveAllPlayers (0x0052CA10) → SaveGameAllGameTypes (0x00532400) → SaveToFileBnet (0x00531EB0)
    Note right of A: 若字节未变化仅走 fpRelock，不触碰 Redis
    A->>RD: fpSaveDatabaseCharacter (vtable+0x0C) → Lua EVAL putCharFenced (校验 charver 一致 → SET char + INCR charver + SADD dirty)
    R->>RD: charflush 协程异步读取 dirty + 最新 bytes
    R->>PG: 写入 PostgreSQL → clearDirtyIfUnchanged (版本未变才 SREM dirty)

    Note over C,RD: 阶段 3：退房存盘与释放角色锁（Game.exe 实证顺序）
    C->>A: 离开房间 / 断线 (Packet 0x69 或超时 CheckClientTimeouts 0x0052D3D0)
    A->>A: [若正常退房 0x0052D3F9] 先调一次 SaveGameAllGameTypes (0x00532400)
    A->>A: SERVER_DisconnectClient (0x0052CAF0) → CleanUpClient (0x00539DA0, bSavePlayer=1)
    A->>A: ① 0x00539E03: SavePlayer (0x0052C900) → SaveGameAllGameTypes → fpSaveDatabaseCharacter (同步写 Redis!)
    A->>A: ② 0x00539E20..0x0053A018: 从 gQServerClientById / pClientList / gQServerClientByName 摘链
    A->>RD: ③ 0x0053A028: 调 0x0052C500 (srvtrace onPlayerLeave) → 推 GAMEINFO_LEAVE 到 realmd:gsev
    A->>A: ④ 0x0053A1B8: 调 fpLeaveGame (vtable+0x04; 上游为 balanced no-op stub)
    R->>RD: 消费 gsev (fleet.zig) → releaseGameCharExact Lua 校验 owner 后 DEL charlock
```

**关键字节级核实结论**：
- **加载阶段版本号读取顺序（`packages/gs-store/gs_store.zig:291-294`）**：`getCharVersioned` 严格**先读 `charver`、再读 `.d2s` 字节**，确保若并发写入插在两次读之间，本节点拿到偏旧版本号，后续保存会被围栏拒绝（向保守方向失败）。
- **周期存盘间隔（`apps/d2gs/runtime/autosave.zig:32-47`）**：原版 `Game.exe` 在 `0x0052D45C` 用 `AND EAX, 0x80001FFF` 实现每 8192 帧（~5.5 分钟）存盘；上游默认覆写为 **512 帧（~20 秒）**。
- **退房写盘与发离开通知的先后顺序（本地 `Game.exe` 实证）**：
  - 在 `CleanUpClient`（`0x00539DA0`）中，`SavePlayer`（`0x00539E03` → `0x0052C900` → `0x00532400` → `fpSaveDatabaseCharacter`）执行在 `0x0053A028`（`call 0x0052C500`，即 `srvtrace` 的 `onPlayerLeave` → 推 `GAMEINFO_LEAVE`）**之前**。
  - 这意味着在 Redis 健康的正常退房路径上，**`.d2s` 已经同步写入 Redis 并递增 `charver`，之后才通知 `realmd` 释放 `charlock`**。
  - 注意：`SavePlayer`（`0x0052C900`）不仅在 `0x0052C93B` 保存离房角色自身，还会在 `0x0052C946..0x0052C989` 遍历 `pGame->pClientList`（`+0x88`）顺带保存同房其余所有玩家（暴雪原版交易防复制机制）。

### 2.3 节点 A 退房 → 节点 B 秒进的互斥窗口与 4 大潜在竞态

| 编号 | 竞态场景 | 触发机理（一手源码依据） | 对**虚拟多页储藏箱**的直接影响 |
| :--- | :--- | :--- | :--- |
| **R1** | **跨节点快切排队窗口（≤1500ms）** | 玩家离开节点 A 后立即在 `realmd` 建房/进房到节点 B。`realmd` 在 [`apps/realmd/d2cs.zig:136,839,1082`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/realmd/d2cs.zig) 对 `charlock` 轮询等待至多 `seat_release_ms = 1500ms`；一旦 `realmd` 从 `gsev` 消费到 `GAMEINFO_LEAVE` 并删除 `charlock`，节点 B 立即放行加载。 | 若**扩展页**写盘动作滞后于 `0x0053A028`（例如放在 `fpLeaveGame` `0x0053A1B8` 或异步后台线程无锁写入），节点 B 将在节点 A 写完前就读到旧**扩展页**，造成跨节点回档或双写覆盖！**结论：扩展页必须同步写穿（write-through）或严格在 `0x0053A028` 之前完成持久化。** |
| **R2** | **Redis 瞬断导致 `savequeue` 延迟重试与 `GAMEINFO_LEAVE` 错序** | 当 `fpSaveDatabaseCharacter` 遭遇 Redis 瞬断（`.unavailable`）时，`putCharDurable`（[`gs_store.zig:437`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/packages/gs-store/gs_store.zig)）将 `.d2s` 暂存节点 A 内存 `savequeue`（上限 8 槽、最久 120s）并正常返回；`CleanUpClient` 随后仍会执行 `0x0053A028` 发出 `GAMEINFO_LEAVE`。若 Redis 在 50ms 后恢复，`charlock` 被释放，节点 B 加载到旧版 `.d2s` 并写入新版本，节点 A 稍后重试时触发 `.stale` 丢弃退房存档。 | **扩展页**若与 `.d2s` 共用 Redis 或独立存储，也必须携带**独立单调版本号（乐观锁 CAS）**，绝不能无条件重试覆盖更新会话的写入。 |
| **R3** | **基础页（`.d2s`）与扩展页（外置存储）跨介质裂脑窗口（最致命！）** | **基础页**随 `.d2s` 每 ~20 秒自动存盘或在退房时保存；**扩展页**在玩家点击**翻页令牌**切页时独立读写外部存储。若玩家将装备从**基础页**移至**扩展页**（切页立即落盘外置存储），随后节点 A 在下一次 `.d2s` 存盘前发生 `SIGKILL`/OOM/崩溃：重启后 `.d2s` 回滚至 20 秒前（装备仍在**基础页**），而外置存储已含该装备（**扩展页**也有）→ **跨介质刷装备（Dupe）**！反向移动（扩展页 → 基础页）再遇节点崩溃 → **物品永久丢失**！ | **架构硬要求**：涉及**基础页**与**扩展页**双向交换（切页保存/换出）时，**强烈建议在写完扩展页后（或写入前严格按单调防复制序）主动调用引擎 `SaveGameAllGameTypes` (`0x00532400`) 立即刷出 `.d2s`**，将裂脑暴露窗口从 20 秒压缩至单次同步写盘的毫秒级！ |
| **R4** | **节点 A 硬崩溃（OOM / `SIGKILL`）后的锁释放延迟** | 节点 A 硬死时 `GAMEINFO_LEAVE` 永不发送。`charlock` 将持续占用直至以下三者之一发生：① 节点 A 重启发送 `.addrinfo` 触发 `expireGamesByGs` + `releaseOrphanCharLocks()`（[`apps/realmd/fleet.zig:388-401`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/realmd/fleet.zig)）；② `sweepGameSeats` 判定 `seat_unreported_s = 240s` 超时；③ `charlock` 租约 TTL `300s` 到期。 | **扩展页**底座的锁机制必须具备**进程崩溃自动回收能力**（内核 `fcntl` 锁随进程释放，或 Redis/DB 乐观锁无长持有悲观锁），严禁使用可能永久滞留的静态锁文件。 |

*(注：同节点快速重进还存在原版 1~2 秒 `gQServerClientByName` 残影座位窗口，上游已由 [`apps/d2gs/runtime/rejoin.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/d2gs/runtime/rejoin.zig) 在 `0x0052C70C` 拦截并调用 `SERVER_DisconnectClient` 主动清理。)*

---

## 三、1.14d `Game.exe` 角色唯一身份与模式隔离域精确内存偏移

以下全部偏移均直接在本地 `C:\Users\胡润迪\Desktop\D2\Game.exe`（基址 `0x00400000`，关闭 ASLR）反汇编核实，并与 `ThePhrozenKeep/D2MOO` 及仓库 `cube_enhance/src/d2engine.zig`、`baal_waves/src/d2engine.zig`、`announcement/src/d2engine.zig` 交叉验证一致。

### 3.1 角色身份与模式隔离域精确结构体路径总表

| 业务字段 | 起始结构 → 精确路径与偏移 | 类型 / 位掩码 | 本地 `Game.exe` 机器码实证依据 |
| :--- | :--- | :--- | :--- |
| **PlayerData 指针** | `UnitAny + 0x14` (`pUnitData`) | `*PlayerData`（需确认 `UnitAny+0x00 dwType == 0`） | `UNIT_GetPlayerData @ 0x006221A0`；仓库 `cube_enhance/src/d2engine.zig:14` |
| **D2ClientStrc 指针** | `PlayerData + 0x9C` (`pClient`) | `*D2ClientStrc` | `PLAYER_GetClient @ 0x005531C0`: `8B 80 9C 00 00 00` (`mov eax, [eax+0x9C]`) |
| **角色名 (`szCharName`)** | `PlayerData + 0x00` 或 `D2ClientStrc + 0x00D` | `char[16]`（NUL 结尾 ASCII，最长 15 字符） | `CleanUpClient @ 0x00539E40` (`8D 47 0D`: `lea eax, [edi+0x0D]`) & `0x0053A12B` (`8D 56 0D`)；`rejoin.zig:31` |
| **账号名 (`szAccountName`)** | `D2ClientStrc + 0x01D` | `char[50..64]`（NUL 结尾，`0x1D..0x5F` 共 67 字节，止于 `+0x60 pClientContainer`） | `GetAccountName @ 0x005392F0`: `6A 32 83 C1 1D` (`push 0x32; add ecx, 0x1D; call SStrCopy`)；`realm.zig:94-103` 在进房时将真实账号写入 `pClient+0x1D` |
| **角色存档状态字 (`tSaveFlags`)** | `D2ClientStrc + 0x00A` | `u16`（位字段） | `CLIENTS_GetFlags @ 0x00538640`: `0F B7 41 0A C3` (`movzx eax, word ptr [ecx+0x0A]`)；`CLIENTS_CheckFlag @ 0x00538670` |
| ↳ **普通 vs 硬核 (SC/HC)** | `D2ClientStrc + 0x00A` bit 2 (`0x0004`)；**房间级**：`D2GameStrc + 0x1D28` (`pArenaCtrl`) → `+ 0x08` (`fFlags`) bit 11 (`0x0800`) | `bool`（`1`=硬核 HC，`0`=普通 SC） | `PLRSAVE2_CheckPlayerFlags @ 0x00569E17`: `F6 C3 04` (`test bl, 0x04`) + `0x00569E31`: `call 0x0053FD40` (`ARENA_GetFlags`: `8B 81 28 1D 00 00; ... 8B 40 08`) + `A9 00 08 00 00` (`test eax, 0x800`) |
| ↳ **资料片 vs 经典版 (LoD/Classic)** | `D2ClientStrc + 0x00A` bit 5 (`0x0020`)；**房间级**：`D2GameStrc + 0x70` (`bExpansion`) 或 `fFlags & 0x100000` | `u32`（`1`=资料片 LoD，`0`=经典版 Classic） | `PLRSAVE2_CheckPlayerFlags @ 0x00569D8D`: `83 E7 20` (`and edi, 0x20`) + `0x00569D94`: `83 7E 70 00` (`cmp [esi+0x70], 0`)；`GAME_CreateBattleNetGame @ 0x00530A9C..0x00530AC2` |
| ↳ **天梯 vs 非天梯 (Ladder)** | `D2ClientStrc + 0x00A` bit 6 (`0x0040`)；**房间级（推荐权威源）**：`D2GameStrc + 0x74` (`dwGameType`) 或 `fFlags & 0x200000` | `u32`（`1`=天梯 Ladder，`0`=非天梯 Non-Ladder） | `PLRSAVE2_CheckPlayerFlags @ 0x00569DD2`: `F6 C3 40` + `0x00569DE5` `CompareFileTime(pClient+0x190, ladderEpoch)` + `0x00569DEF`: `83 7E 74 00` (`cmp [esi+0x74], 0`)；`GAME_CreateBattleNetGame @ 0x00530ACC..0x00530AE4`: `pGame+0x74 = (flags >> 21) & 1` |
| ↳ **硬核已阵亡标志 (Dead/Ghost)** | `D2ClientStrc + 0x00A` bit 3 (`0x0008`)；联动 `UnitAny + 0x10` (`dwMode == 0x11` `PLRMODE_DEAD`) | `bool`（永久阵亡硬核需满足 `(tSaveFlags & 0x000C) == 0x000C`） | `PLRSAVE2_CheckPlayerFlags @ 0x00569E1C`: `F6 C3 08` (`test bl, 0x08` 拒绝死硬核进房)；`0x0057FD46`: 死亡时调 `CLIENTS_SetFlags(pClient, 0x08, 1)` |
| **房间令牌 / ID** | `D2GameStrc + 0x00` (`nToken`)、`+0x28` (`nGameId`)、`+0x2A` (`szGameName[16]`) | `u32` / `u16` / `char[16]` | `GAME_CreateBattleNetGame @ 0x00530A66` (`66 89 4F 28`)；`rejoin.zig:34` |
| **房间难度 (`nDifficulty`)** | `D2GameStrc + 0x6D`（或 `(fFlags >> 12) & 0x7`） | `u8`（`0`=普通、`1`=噩梦、`2`=地狱） | `PLRSAVE2_CheckPlayerFlags @ 0x00569E67`: `8A 46 6D`；`Send_0x01_GameFlags @ 0x0053B35E`: `8A 46 6D` |
| **房间客户端链表与帧号** | `D2GameStrc + 0x88` (`pClientList`)、`+0x8C` (`nClients`)、`+0xA8` (`dwGameFrame`)；`D2ClientStrc + 0x174` (`pPlayer`)、`+0x1A8` (`pGame`)、`+0x3D4` (`dwFlags`, `0x01`=Alive)、`+0x4A8` (`pNext`) | 指针 / `u32` | `GetPlayerFromClient @ 0x00537889..0x00537898`；`CleanUpClient @ 0x00539ED0`；`SavePlayer @ 0x0052C946` |

### 3.2 三个高危细节与硬核死亡事件回调实证

1. **天梯过期折算陷阱（必须以 `D2GameStrc+0x74` 为有效天梯域）**：
   - 在 `PLRSAVE2_CheckPlayerFlags`（`0x00569DD2..0x00569E10`）中，即使角色 `tSaveFlags` 的 `0x40`（Ladder）位仍为 1，若战网赛季重置后其 `pClient+0x190`（`nSaveCreationTimestamp`）早于 `fpGetLadderStartTime`（`CompareFileTime <= 0`），引擎会将其视为**非天梯角色**并只允许进入 `pGame->dwGameType == 0` 的非天梯房间！
   - 因此，**模式隔离域**的 3 位组合推荐**直接读取已通过进房校验的房间权威域**（或与角色 `tSaveFlags` 交叉断言）：
     - `is_expansion = (pGame->bExpansion != 0)`（`D2GameStrc + 0x70`）
     - `is_ladder    = (pGame->dwGameType != 0)`（`D2GameStrc + 0x74`）
     - `is_hardcore  = ((pGame->pArenaCtrl->fFlags & 0x0800) != 0)`（`D2GameStrc + 0x1D28 -> +0x08`）
2. **账号名不可省略且须大小写归一化**：
   - 上游 `jaenster/d2-dedicated-server` 明确说明**角色名仅在单账号下唯一，不同账号可存在同名角色**（`apps/d2gs/engine/realm.zig:222-227`、`packages/gs-store/savequeue.zig:16-20`），且引擎匹配忽略大小写（`eqlIgnoreCase`）。
   - 同时需防范进房早期 `pClient+0x1D` 为空或未终结的情况（使用 `boundedCStr(pClient + 0x1D, 50)` 并校验 `keyable` 字符集 `[a-zA-Z0-9_-]`，拒绝包含 `..`、`/`、`\` 的非法路径字符）。
3. **硬核角色死亡事件链（`0x0057FD36..0x0057FD88`）与检测方式**：
   - 玩家角色在局内死亡时，`Game.exe` 依次执行：
     - `0x0057FD36`: `call 0x005531C0`（`PLAYER_GetClient`）
     - `0x0057FD46`: `call 0x00538650(pClient, 0x08, 1)`（置位 `D2ClientStrc+0x0A` bit 3 = `CLIENTSAVEFLAG_DEAD`）
     - `0x0057FD5B`: `call 0x00538670(pClient, 0x04)`（检查是否硬核 `CLIENTSAVEFLAG_HARDCORE`）
     - `0x0057FD83`: 若为硬核且处于战网模式，**当场调用 `SaveGameAllGameTypes` (`0x00532400`) 立刻将 `DEAD` 标志写入 `.d2s`**！
     - `0x0057FD88`: 将 `pPlayer->dwMode` 设为 `0x11`（`PLRMODE_DEAD`）。
     - 随后玩家按 ESC 退出/复活包进入 `0x0054C100`，在 `0x0054C12C` 检出硬核后于 `0x0054C13B` 调 `SERVER_DisconnectClient(pGame, pClient, 3)` 强制断开。
   - **对扩展页的意义**：
     - 普通模式角色死亡落地时也会瞬时置位 `0x08`（城内点复活后清除），因此判断**硬核已阵亡**必须判断 `(tSaveFlags & 0x000C) == 0x000C`（即同时具备 `HARDCORE` 与 `DEAD`），并可在每次翻页/储藏箱交互前先检查 `pPlayer->dwMode != 0x00 && pPlayer->dwMode != 0x11 && (tSaveFlags & 0x000C) != 0x000C`，彻底封堵已阵亡硬核角色（或死亡瞬间）触发翻页/修改**扩展页**的边界漏洞；若需在硬核阵亡时执行**扩展页**冻结或归档，可 Hook `0x0057FD83`（硬核死亡强制存盘 Call-Site）或 `0x00535AB0`（`srvtrace.zig:1730` 已验证的死亡回调）。

---

## 四、Docker + Wine 32-bit DLL 跨容器强一致持久化方案深度对比

### 4.1 Wine 官方源码实证：Win32 文件锁与原子替换在跨容器下的真实语义

每个 Docker 游戏服容器拥有**各自独立的 `wineserver` 进程**（见 `deploy/gs-entrypoint.sh`），不同容器的 `wineserver` 之间**完全不共享任何内存状态**，唯一的交集是 Linux 宿主机内核（同宿主机挂载卷场景）或 Docker 虚拟网络。

经逐行审查 `wine-mirror/wine`（commit `4b6832c7`）源码，各项 Win32 文件原语在跨容器环境下的真实行为如下表：

| Win32 API | Wine 源码实现位置 | 底层 Linux Syscall | 跨独立 Docker 容器（同宿主机 ext4/xfs 共享卷）是否有效？ | 致命陷阱与工程边界 |
| :--- | :--- | :--- | :---: | :--- |
| **`CreateFileA` 独占共享模式 (`dwShareMode = 0`)** | [`server/fd.c:1572-1615`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/fd.c#L1572-L1615) `check_sharing()` | **无！**（仅遍历本 `wineserver` 内存链表 `fd->inode->open`） | **完全失效（NO）** | 容器 A 以 `dwShareMode=0` 独占打开后，容器 B 仍可同时打开并并发覆写，**绝对不可用于跨容器互斥**！ |
| **`LockFileEx`（非阻塞 `LOCKFILE_FAIL_IMMEDIATELY`）** | [`dlls/ntdll/unix/file.c:6823-6879`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/dlls/ntdll/unix/file.c#L6823-L6879) `NtLockFile()` → [`server/fd.c:1457-1499`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/fd.c#L1457-L1499) `lock_fd()` → [`server/fd.c:1216-1274`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/fd.c#L1216-L1274) `set_unix_lock()` | **`fcntl(fd->unix_fd, F_SETLK, &fl)`**（POSIX 进程级记录锁；非 `F_OFD_SETLK`、非 `flock`） | **有条件有效（YES，仅同宿主机共享 inode）** | ① 同宿主机不同容器的 `wineserver` 拥有独立内核 `files_struct*`，`F_SETLK` 可跨容器互斥，且容器崩溃/OOM 时内核自动释放锁；② **静默降级陷阱**（`server/fd.c:1241-1247`）：若底层 FS 返回 `ENOLCK`/`ENOTSUP`/`EIO`，Wine 静默置 `fd->fs_locks = 0` 并返回**成功**！③ 同容器内 Wine 通过 `inode_add_closed_fd`（`server/fd.c:1156-1160`）延迟 `close(unix_fd)` 规避了单 `wineserver` 内 `close` 误释 `F_SETLK` 锁的经典 POSIX 坑。 |
| **`LockFileEx`（阻塞等待，无 `FAIL_IMMEDIATELY`）** | [`dlls/ntdll/unix/file.c:6871-6876`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/dlls/ntdll/unix/file.c#L6871-L6876) | `fcntl(F_SETLK)` + 失败后在 `ntdll` 死循环 `NtDelayExecution(-100ms)` | **高危（会卡死主线程）** | 跨容器锁冲突时 `lock_fd` 返回 `handle=0, STATUS_PENDING`，`NtLockFile` **每次死睡 100ms 重试**，无上限超时！在 D2GS 单主线程上会直接拖垮整服 Tick；且 `OVERLAPPED` 异步锁在 `file.c:6861` 明确标注 `FIXME("Async I/O lock wait not implemented, might deadlock")`。 |
| **`CreateFileA(CREATE_NEW)` 锁文件** | [`server/fd.c:1959`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/fd.c#L1959) | `open(..., O_CREAT \| O_EXCL, ...)` | **原子创建有效，但有僵尸锁风险** | 同宿主机 VFS 原子互斥，但容器崩溃/OOM 后锁文件永久残留在磁盘，必须引入租约超时破锁逻辑，易受时钟偏差与长 GC 误破活锁影响。 |
| **`FlushFileBuffers(hFile)` / `FlushFileBuffers(hDir)`** | [`dlls/ntdll/unix/file.c:6683-6705`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/dlls/ntdll/unix/file.c#L6683-L6705) `NtFlushBuffersFileEx()` | **`fsync(fd)`**（支持 `FD_TYPE_FILE` **及 `FD_TYPE_DIR`**！） | **有效（YES）** | 对文件句柄直接调 `fsync(fd)`；对以 `FILE_FLAG_BACKUP_SEMANTICS` 打开的目录句柄同样命中 `type == FD_TYPE_DIR` 并调用 `fsync(dir_fd)`，满足 POSIX 断电目录项持久性要求。 |
| **`MoveFileExA(tmp, dst, MOVEFILE_REPLACE_EXISTING)`** | [`server/fd.c:2890-2960`](https://github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/fd.c#L2890-L2960) `set_fd_name()` | **`rename(fd->unix_name, name)`** | **同挂载点内原子替换有效（YES）** | **两大陷阱**：① `rename()` 替换目标路径为**新 inode**，若之前把 `LockFileEx` 加在数据文件本身，锁会遗留在已 unlink 的旧 inode 上彻底失效，**必须锁定永不被替换的独立 `.lock` 哨兵文件**；② `server/fd.c:2919-2929` 禁止覆盖“本容器 `wineserver` 内尚有打开句柄”的目标文件（报 `STATUS_ACCESS_DENIED`），因此写入前本容器必须先关闭旧句柄。 |

### 4.2 方案 1 vs 方案 2 工程约束全面对比

| 评估维度 | 方案 1：Docker 共享宿主机挂载卷 + 原子文件写入 + 独立 `.lock` 哨兵文件 | 方案 2A：32-bit Zig DLL 通过 `ws2_32` 直连集群既有 Redis（+ Sidecar/扩展刷盘 PG） | 方案 2B：32-bit Zig DLL 通过 `ws2_32` 访问 Docker 内网轻量存储 Sidecar（HTTP+JSON 或二进制 TCP → PostgreSQL / SQLite WAL） |
| :--- | :--- | :--- | :--- |
| **部署拓扑上限** | **严格限于单台 Linux 宿主机**（bind mount / local Docker volume）。跨宿主机 K8s/Swarm 需挂载 NFS/SMB/EFS，将遭遇 NLM 锁故障、属性缓存陈旧与高尾延迟。 | **天然支持单机 Docker Compose 与多机 K8s 水平扩展**（与上游 `d2-dedicated-server` 拓扑 100% 对齐）。 | **天然支持单机与多机集群**（后端连既有 PostgreSQL 即可跨机；单机也可先用 SQLite WAL，后续无痛切 PG）。 |
| **Wine 32-bit API 稳定性与实证** | 需严格规避 `dwShareMode=0`、阻塞 `LockFileEx`、`rename` 换 inode、FS 静默降级 `fs_locks=0` 等 5 处 Wine 陷阱；且须自行验证容器宿主机文件系统类型。 | **已有上游生产实证**：`jaenster/d2-dedicated-server` 的 [`packages/gs-store/gs_store.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/packages/gs-store/gs_store.zig) 已在 Wine 32-bit Zig DLL 中稳定运行 `ws2_32.dll` + RESP 协议通信。 | **高稳定性**：仅依赖 `ws2_32.dll` 标准 `socket/connect/setsockopt/send/recv/closesocket`，不依赖 Wine 文件锁/文件系统语义，也无需在 32-bit Wine 中编译 `libpq`/OpenSSL/SQLite。 |
| **并发与强一致模型** | 独立 `.lock` 哨兵文件 `LockFileEx(EXCLUSIVE \| FAIL_IMMEDIATELY)` + 短退避重试 + `temp + fsync(file) + rename + fsync(dir)` + 文件头版本号校验。 | Redis 单线程原子 **Lua `EVAL` 乐观锁版本号围栏**（与 `putCharFenced` 同构），无锁竞争、无僵尸锁、无死锁。 | Sidecar 内部执行 PostgreSQL `UPDATE ... WHERE version = $expected`（或 SQLite `BEGIN IMMEDIATE` 事务），单次原子 CAS 写入，天然抗竞态与崩溃。 |
| **主线程阻塞风险与延迟** | 同宿主机 NVMe ext4 下通常 **0.5~5ms**；但 `fsync` 在宿主机高磁盘负载/机械盘下可飙至 20~100ms+，且一旦误用阻塞 `LockFileEx` 会触发 100ms 死睡。 | Docker 同机内网 RTT **0.2~1.5ms**；须设 `SO_RCVTIMEO`/`SO_SNDTIMEO`（1000~2000ms）及非阻塞 `connect` 超时（500ms），避免对端异常卡死 D2GS 单主线程。 | 同机内网 RTT + PG/SQLite WAL 提交 **1~5ms**；同样必须配严格短超时 + 连接池/单锁序列化（避免 `gs_store.zig:53` 记录的并发串包问题）。 |
| **故障恢复与防数据丢失** | 依赖宿主机磁盘备份；容器崩盘时内核自动释放 `F_SETLK` 锁，残留 `.tmp` 文件启动时清理即可。 | **注意持久性缺口**：若仅写 Redis 而未写入上游 `realmd` 的 `charflush`（上游 `charflush` 只刷 `.d2s` 到 PG，不会自动刷插件自定义 key！），则 Redis 重启/清空会导致**扩展页**全部丢失，必须额外开启 Redis AOF `appendfsync everysec` 或配独立 PG 刷盘器。 | **ACID 级持久性**：写入返回成功即已落盘 PostgreSQL（或 SQLite WAL），重启/迁移/灾备与主库完全一致，无“热冷分层漏刷”隐患。 |
| **运维复杂度与“零额外依赖”契合度** | **最低**（无需新增容器进程，只需在 `compose.yaml` 给各 `gs` 容器挂载同一宿主机卷 `/stash`）。 | **低**（复用既有 Redis，但需确保 Redis AOF 持久化或新增刷盘逻辑，并配置 `D2GS_REDIS_ADDR` 透传给插件）。 | **中**（需在 `compose.yaml` 新增 1 个极简静态二进制 Sidecar 容器，约 5~10 MB，连接既有 PostgreSQL 或挂载单文件 SQLite）。 |

### 4.3 针对 D2GS 单主线程网络 I/O 阻塞边界的专项约束（方案 2 必读）

结合上游 [`apps/d2gs/d2gs.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/apps/d2gs/d2gs.zig) 与 [`packages/gs-store/gs_store.zig`](https://github.com/jaenster/d2-dedicated-server/blob/b7212d748187887521d8f76a10cdd9af0d8a4cd4/packages/gs-store/gs_store.zig) 的实战教训，32-bit Wine Zig DLL 使用 `ws2_32.dll` 必须遵守 5 条硬边界：

1. **单容器内线程安全**：虽然 `QSERVER_TickAllGames` 是单主线程循环，但若插件同时在封包回调与心跳/定时器/工作线程访问同一 socket，必须用原子自旋/临界区锁保护完整 `send + recv` 周期，否则会复现上游记录的**响应错位串包故障**（`gs_store.zig:53-57`）。
2. **禁止裸 `connect` 无限阻塞**：`SO_SNDTIMEO`/`SO_RCVTIMEO` 在 Wine/Win32 下**不控制 `connect()` 超时**！在目标 IP 不可达（黑洞路由）时同步 `connect()` 可卡死 20~75 秒直接拖死全节点房间。必须用 `ioctlsocket(FIONBIO, 1)` + `connect` + `select(timeout=500ms)` + `getsockopt(SO_ERROR)` 后切回阻塞模式并设置 `SO_RCVTIMEO/SO_SNDTIMEO = 1500ms`。
3. **单次翻页全链路预算 ≤ 1500ms，失败即拒绝切页（Fail-Closed）**：切页操作属于低频用户主动交互（通常每分钟 0~数次，数据包仅数 KB），1~5ms 同步往返对 25fps（40ms/帧）完全无感；若后端超时/拒绝/版本冲突，**立即中止本次切页，保持当前页不变，并通过 Packet `0x26` 提示玩家重试**，严禁静默落空或继续交换内存物品。
4. **切页触发 `.d2s` 联动落盘消解裂脑**：完成**基础页** ↔ **扩展页**交换并确认外部存储 CAS 落盘成功后，立即对当前角色调用 `SaveGameAllGameTypes`（`0x00532400`）刷出最新 `.d2s`，把“扩展页已写、基础页未写”的跨介质裂脑窗口压缩到毫秒级。
5. **异常断连即弃用连接**：任何 `send`/`recv` 短读、超时或协议解析错误，立刻 `closesocket` 置 `INVALID_SOCKET`，下次按需重建连接，防止半包残留污染后续玩家数据（`gs_store.zig:164-166`）。

---

## 五、给下游架构设计（#10 / #11）的直接工程建议

1. **推荐持久化底座分层策略**：
   - **默认首选（云原生 / 多容器推荐）：方案 2B（轻量存储 Sidecar + PostgreSQL）或方案 2A（复用既有 Redis + AOF/PG 持久化）**。因为 `jaenster/d2-dedicated-server` 本身已经强依赖 Redis 与 PostgreSQL，引入极简 Sidecar（复用既有 PostgreSQL 实例建一张 `stash_pages` 表，含 `(account, char_name, mode_scope, page_no)` 联合主键与 `version BIGINT` 乐观锁列）既无需在 32-bit Wine 中踩文件锁深坑，又能无缝支持单机 Docker Compose 与多机 K8s 集群，且具备完整 ACID 持久性与运维可观测性。
   - **备选轻量模式（纯单机零 Sidecar 约束）：方案 1（同宿主机共享卷）**。仅当项目明确限定“只支持单宿主机 Docker Compose 且不允许新增 Sidecar/复用 PG”时启用；必须采用**独立持久 `.lock` 文件 + 非阻塞 `LockFileEx` + 退避重试 + `temp/fsync/MoveFileExA/dir-fsync` + 文件头版本校验**，并在插件启动时执行 `LockFileEx` 跨句柄自检以防范文件系统静默降级 `fs_locks = 0`。
2. **统一主键与隔离契约**：
   - 逻辑主键统一为：`(lowercase(account), lowercase(char_name), mode_scope)`，其中 `mode_scope` 由房间权威字段计算：`{sc|hc}_{nl|lad}_{cls|lod}`（共 8 个互斥**模式隔离域**，来源：`D2GameStrc+0x1D28->+0x08 & 0x800`、`D2GameStrc+0x74`、`D2GameStrc+0x70`）。
   - 任何涉及**扩展页**的读写均前置校验：`pClient+0x0A` 不满足硬核已阵亡（`(tSaveFlags & 0x0C) != 0x0C`）且 `pPlayer->dwMode != 0x00 && pPlayer->dwMode != 0x11`。
3. **写盘时序红线**：
   - **扩展页**必须在**翻页令牌**触发切页时同步持久化（写穿），并在玩家退房路径上严禁将任何未落盘的**扩展页**脏状态延迟到 `0x0053A028`（`onPlayerLeave` → `GAMEINFO_LEAVE`）之后。
