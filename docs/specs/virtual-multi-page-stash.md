# 虚拟多页储藏箱（`virtual_stash`）完整架构与功能规格书（Spec）

> **状态**：定稿待实施（Wayfinder 架构探路全部决策已完成）  
> **插件形态**：**功能型可配置插件**（32-bit x86 Zig 0.16.0+ DLL + 伴生 Go `pgx/v5` 无状态存储 Sidecar）  
> **目标环境**：Diablo II Lord of Destruction **1.14d** 单体 `Game.exe`（固定基址 `0x00400000`，关闭 ASLR），`jaenster/d2-dedicated-server` Docker + Wine 多游戏服集群（`mods/` 与 `mods2/`）  
> **关联路线图**：[Map: 纯服务端虚拟多页个人储藏箱插件架构与功能规格](https://github.com/cfwnico/d2-server-mods/issues/6)  
> **关联 ADR**：
> - [ADR-0004: 虚拟多页储藏箱采用轻量存储 Sidecar + PostgreSQL 独立 Schema 持久化](../adr/0004-virtual-stash-sidecar-postgres-persistence.md)
> - [ADR-0005: 虚拟多页储藏箱采用透明 `.d2s` 基础页代写、防复制优先提交序与交易静默回切](../adr/0005-virtual-stash-anti-dupe-and-zero-d2s-pollution.md)  
> **一手调研依据**：
> - [调研 1.14d 储藏箱物品位流序列化、热替换与生命周期钩子](https://github.com/cfwnico/d2-server-mods/issues/7)
> - [调研 1.14d 翻页触发链路（聊天指令 C2S 0x15 与箱内翻页令牌拦截）](https://github.com/cfwnico/d2-server-mods/issues/8)
> - [调研 Docker + Wine 多节点集群存档链路与跨容器共享持久化底座](https://github.com/cfwnico/d2-server-mods/issues/9)

---

## 一、目标、核心铁律与非目标边界

### 1.1 解决的问题与产品形态
在不要求玩家安装任何客户端补丁、不修改 MPQ 与原生服务端源码的前提下，为 1.14d 资料片（LoD）角色提供个人**虚拟多页储藏箱**：复用原版 `6×8`（48 格）储藏箱视图，默认通过右下角 2 格常驻**翻页令牌**（46 格存装备）与静默 `.p` 聊天指令并行翻页，并支持服主在配置中关闭令牌回归满 48 格纯指令模式。

### 1.2 硬性铁律
1. **纯服务端、客户端零补丁、原生服务端源码零侵入、独立构建热插拔**。
2. **基础页 `.d2s` 零污染**：原版 `.d2s` 存档在任何存盘时机（20 秒定时存盘、退房、断线、交易快照、停服）都仅含纯净的第 1 页**基础页**装备且绝不残留**翻页令牌**；服主重命名为 `.dll.disable` 停用或移除插件后，原版第 1 页 100% 完整可读，**扩展页**安全冻结于数据库不丢失。
3. **仅支持资料片（LoD）与严格模式隔离域**：仅对资料片房间（`D2GameStrc+0x70 != 0`）生效；活跃 4 个**模式隔离域**（`sc_nl_lod`、`sc_lad_lod`、`hc_nl_lod`、`hc_lad_lod`）互不互通；硬核角色阵亡后其个人**扩展页**即时归档失效，杜绝同名新建硬核角色继承遗产。
4. **多容器集群强一致与防复制优先（Anti-Dupe-First）**：多 Docker 游戏服节点共享权威数据库底座并由角色级单调版本号围栏保护；跨介质故障窗口优先杜绝装备复制。

### 1.3 明确非目标（Out of Scope）
- 不支持经典版（非资料片 Classic，`6×4` 储藏箱）角色：对 `D2GameStrc+0x70 == 0` 房间完全旁路不介入。
- 不支持账号共享储藏箱页（Shared Stash）。
- 不支持游戏内金币/道具解锁或付费扩容机制（一期直接通过配置开放个人最大页数上限）。
- 不借用原版 NPC 商店界面实现扩展箱（已逆向实锤排除，见 `docs/research/npc-shop-ui-as-stash-feasibility.md`）。
- 不修改客户端文件、MPQ 或扩大原生 `6×8` 单页尺寸。
- 不包含专用虚拟材料计数库或 Web 网页大仓库。
- 不跨 Schema 读取或耦合上游 `realmd` 原生数据库表（普通模式选人界面删号后同账号同域同名重建自然沿用原主键扩展页，由服主按需用标准 SQL 清理）。

---

## 二、总体架构与工程目录骨架

### 2.1 系统拓扑

```text
[D2 1.14d 零补丁客户端]
        │  TCP :4000 (原生 C2S 0x15/0x18/0x19/0x1F, S2C 0x26/0x77/0x9C/0x9D)
        ▼
[Docker 容器 d2gs-1 / d2gs-2 ... (Wine + Game.exe + d2gs.dll + virtual_stash.dll)]
        │  Docker 内部私有网络: 定长二进制帧 TCP (ws2_32.dll, HELLO 密钥鉴权, 500ms/1500ms 超时)
        ▼
[Docker 容器 virtual-stash-sidecar (Go pgx/v5 静态二进制, 无状态)]
        │  PostgreSQL 连接池 (SCRAM-SHA-256)
        ▼
[集群既有 PostgreSQL 实例] ── 独立 Schema: virtual_stash.* (零耦合 realmd 原生表)
```

### 2.2 独立插件目录骨架（`virtual_stash/`）

严格遵循 `插件开发指南.md` 独立自包含原则，插件 DLL 与伴生 Sidecar 共置于 `virtual_stash/` 子目录：

```text
virtual_stash/
├── bin/                                # DLL 发布产物（zig build -Doptimize=ReleaseSafe 同步）
│   ├── virtual_stash.dll               # 32-bit x86 Windows PE DLL
│   ├── virtual_stash.pdb               # 调试符号
│   └── virtual_stash.ini               # 运行时配置模板
├── src/                                # 32-bit Zig 0.16.0+ 插件源码
│   ├── main.zig                        # DllMain、Hook 安装/安全卸载、裸汇编跳板
│   ├── d2engine.zig                    # 1.14d 地址常量、结构体映射、引擎调用与封包构建
│   ├── config.zig                      # 启动期只读 INI 解析与参数钳制
│   ├── logger.zig                      # OutputDebugStringA + Z:\mods\virtual_stash.log 审计日志
│   ├── envelope.zig                    # D2VS 24B 二进制包膜编解码、IEEE CRC32 与单件长度帧校验
│   ├── wire_client.zig                 # ws2_32.dll 二进制 TCP 客户端（非阻塞 connect/超时/临界区锁）
│   ├── session.zig                     # 玩家会话状态、base_page_cache、模式隔离域提取与生命周期表
│   ├── token.zig                       # 翻页令牌生成/识别/刻名/老角色占格避让与防逃逸校验
│   ├── swap_txn.zig                    # 切页事务状态机、防复制提交序、两阶段热替换与失败回滚
│   └── command.zig                     # C2S 0x15 静默 `.p` 指令解析与防抖冷却
├── sidecar/                            # 伴生无状态存储 Sidecar（Go + pgx/v5）
│   ├── Dockerfile                      # 多阶段静态构建（~8–12 MB Scratch/Distroless 镜像）
│   ├── go.mod
│   ├── go.sum
│   ├── cmd/sidecar/main.go             # TCP 二进制服务 + HTTP /healthz 入口
│   ├── internal/proto/                 # 定长二进制帧编解码与 HELLO 鉴权
│   ├── internal/store/                 # PostgreSQL 事务（LOAD_META/GET_PAGE/COMMIT_SWAP/ARCHIVE_HC）
│   └── migrations/001_init.sql         # virtual_stash Schema 幂等建表脚本
├── build.zig                           # 32-bit x86 DLL 交叉编译 + 宿主机 zig build test
├── virtual_stash.ini                   # 配置模板
└── README.md                           # 插件与 Sidecar 部署、运维 SQL 与排障手册
```

---

## 三、持久化架构、数据格式与通信契约

### 3.1 逻辑主键与模式隔离域
- **逻辑主键**：`(account, char_name, mode_scope)`，其中 `account`、`char_name` 必须先经 `boundedCStr` 读取、字符集白名单校验 `[a-zA-Z0-9_-]` 并全小写归一化（上游集群角色名仅同账号内唯一）。
- **字段来源（1.14d 精确偏移）**：
  - `account`：`D2ClientStrc + 0x1D`（最大 50 字节，`PlayerData + 0x9C -> pClient`）
  - `char_name`：`D2ClientStrc + 0x0D`（或 `PlayerData + 0x00`，最大 15 字符）
  - 资料片校验：`D2GameStrc + 0x70 (bExpansion) != 0`（为 `0` 时整插件静默旁路）
  - 天梯标志：`D2GameStrc + 0x74 (dwGameType) != 0`（房间权威域，已自动折算赛季过期）
  - 硬核标志：`([D2GameStrc + 0x1D28] + 0x08) & 0x0800 != 0`（联动校验 `D2ClientStrc + 0x0A & 0x0004`）
  - 硬核阵亡门控：`((D2ClientStrc + 0x0A) & 0x000C) == 0x000C` 或 `pPlayer->dwMode ∈ {0x00, 0x11}` 时拒绝全部**扩展页**读写。
- **活跃 4 个模式隔离域**：`sc_nl_lod`、`sc_lad_lod`、`hc_nl_lod`、`hc_lad_lod`。天梯赛季结算转非天梯时，运行期严格按新房间域寻址，原天梯域数据封存不自动合并。

### 3.2 PostgreSQL Schema（独立 Schema `virtual_stash`）

```sql
CREATE SCHEMA IF NOT EXISTS virtual_stash;

-- 1. 角色级全局单调版本号围栏表（每角色每模式隔离域 1 行）
CREATE TABLE IF NOT EXISTS virtual_stash.owners (
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    owner_version  BIGINT      NOT NULL DEFAULT 1,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (account, char_name, mode_scope)
);

-- 2. 按页独立存储表（page_no >= 2，第 1 页基础页仅存于原生 .d2s）
CREATE TABLE IF NOT EXISTS virtual_stash.pages (
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL CHECK (page_no BETWEEN 2 AND 50),
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL CHECK (item_count BETWEEN 0 AND 48),
    page_version   BIGINT      NOT NULL DEFAULT 1,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_by_gs  TEXT        NOT NULL,
    PRIMARY KEY (account, char_name, mode_scope, page_no),
    FOREIGN KEY (account, char_name, mode_scope)
        REFERENCES virtual_stash.owners(account, char_name, mode_scope)
        ON DELETE CASCADE
);

-- 3. 变更前历史快照表（每页滚动保留最近 10 个变更前版本）
CREATE TABLE IF NOT EXISTS virtual_stash.page_history (
    history_id     BIGSERIAL   PRIMARY KEY,
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL,
    page_version   BIGINT      NOT NULL,
    owner_version  BIGINT      NOT NULL,
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL,
    captured_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    captured_by_gs TEXT        NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_page_history_lookup
    ON virtual_stash.page_history (account, char_name, mode_scope, page_no, history_id DESC);

-- 4. 硬核阵亡长期只读归档表（阵亡瞬间从 owners/pages 原子迁入）
CREATE TABLE IF NOT EXISTS virtual_stash.hc_archive (
    archive_id     UUID        NOT NULL,
    account        TEXT        NOT NULL,
    char_name      TEXT        NOT NULL,
    mode_scope     TEXT        NOT NULL,
    page_no        SMALLINT    NOT NULL,
    owner_version  BIGINT      NOT NULL,
    payload        BYTEA       NOT NULL,
    payload_crc32  INTEGER     NOT NULL,
    item_count     SMALLINT    NOT NULL,
    archived_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    archived_by_gs TEXT        NOT NULL,
    PRIMARY KEY (archive_id, page_no)
);
CREATE INDEX IF NOT EXISTS idx_hc_archive_owner
    ON virtual_stash.hc_archive (account, char_name, mode_scope, archived_at DESC);
```

### 3.3 `D2VS` 二进制包膜与物品组编码格式（小端序）

单页持久化 `payload` 由 **24 字节定长包膜头** + **单件组长度帧数据段** 组成：

| 字节偏移 | 字段名 | 类型 | 约束与语义 |
| :---: | :--- | :--- | :--- |
| `0..3` | `magic` | `[4]u8` | 固定 ASCII `"D2VS"` (`0x44, 0x32, 0x56, 0x53`) |
| `4..5` | `schema_version` | `u16` | 当前固定 `1` |
| `6..7` | `flags` | `u16` | 保留位，默认 `0` |
| `8..9` | `item_count` | `u16` | 顶级储藏箱物品数量 `0..48`（不含镶嵌子件、不含**翻页令牌**） |
| `10..11` | `reserved` | `u16` | 补齐 `0` |
| `12..15` | `payload_len` | `u32` | 紧随头之后的数据段字节数，硬上限 **`65536` 字节** |
| `16..19` | `crc32` | `u32` | 覆盖 `header[0..16]` + `body[0..payload_len]` 的标准 IEEE `CRC32` |
| `20..23` | `reserved2` | `u32` | 补齐 `0` |
| `24..` | `body` | `[]u8` | 连续 `item_count` 个物品组帧：`[u16 group_len][raw "JM" bytes...]` |

- **编码规则**：对页内每件真实储藏箱物品（`dwType==4 && dwMode==0 && ItemData+0x45==4`，排除**翻页令牌**）调用 `0x006313E0(pItem, tmpBuf, 2048, bSaveHeader=1, bIncludeSocketed=1, bGamble=0)`，输出连续 `[父 JM][子1 JM]...[子N JM]` 字节流，前缀 `u16 group_len` 写入 `body`。
- **解码预检（任何一项失败即 Fail-Closed）**：总长 `== 24 + payload_len`、`magic == "D2VS"`、`schema_version == 1`、`item_count <= 48`、`payload_len <= 65536`、IEEE `CRC32` 匹配、且遍历恰好 `item_count` 个帧满足 `sum(2 + group_len) == payload_len`、`group_len >= 4` 且每组首 2 字节为 `"JM"` (`0x4A, 0x4D`)。

### 3.4 DLL ↔ Sidecar 定长二进制帧 TCP 协议
- **通用帧结构（小端序）**：`[u32 frame_len][u8 proto_ver=1][u8 op][u32 req_id][payload...]`（`frame_len` 不含自身 4 字节，最大限制 `131072` 字节）。
- **5 个最小原语**：
  1. `0x01 HELLO`：建连首帧发送 `auth_token` + `gs_id`，服务端返回 `OK` 或 `ERR_UNAUTHORIZED` 并断开。
  2. `0x02 LOAD_META`：输入 `(account, char_name, mode_scope)`；服务端不存在则 `INSERT ... ON CONFLICT DO NOTHING` 初始化 `owner_version = 1`（或返回 `owner_version = 0` 表示尚无扩展页记录），返回当前 `owner_version`。
  3. `0x03 GET_PAGE`：输入 `(account, char_name, mode_scope, target_page)`；返回当前 `owner_version` 及 `target_page` 的 `D2VS` 包膜（空页返回 `0` 字节标记）。
  4. `0x04 COMMIT_SWAP`：输入 `(account, char_name, mode_scope, expected_owner_ver, write_page_no, write_payload, target_page_no_or_0)`；在**单个 PostgreSQL 事务**内执行：
     - 锁定并校验 `owners.owner_version == expected_owner_ver`（不存在且 `expected_owner_ver == 0` 时创建 `owner_version = 1`），不匹配返回 `ERR_VERSION_CONFLICT`；
     - 若 `write_page_no >= 2`：检查旧记录，若旧 `payload_crc32` 与新包膜不同，将旧记录插入 `page_history` 并裁剪超出 `VS_HISTORY_KEEP`（默认 `10`）条的旧历史，再 `UPSERT` `pages`（空包膜可存 24B 空头或删行，须保证 `page_history` 先落）；
     - 递增 `owners.owner_version = owner_version + 1`；
     - 若 `target_page_no_or_0 >= 2`：在同一事务内读出目标页 `payload` 一并返回（实现 **1-RTT 原子切页**）。
  5. `0x05 ARCHIVE_HC`：输入 `(account, char_name, mode_scope, gs_id)`；在单事务内生成 `archive_id (UUID)`，将 `pages` 全部行迁入 `hc_archive`，并删除 `owners`（级联删除 `pages`），返回 `archive_id`。
- **Sidecar 健康检查**：另暴露仅限 Docker 内网的 HTTP `GET /healthz`（执行 PG `SELECT 1` 探活）。
- **32-bit Wine `ws2_32.dll` 5 条硬纪律**：
  1. 单容器内临界区（`CRITICAL_SECTION`）串行化完整 `send + recv` 周期；
  2. `ioctlsocket(FIONBIO, 1)` + 非阻塞 `connect` + `select(connect_timeout_ms=500)` + `getsockopt(SO_ERROR)`，严禁裸阻塞 `connect`；
  3. 切回阻塞模式并设置 `SO_SNDTIMEO` / `SO_RCVTIMEO = io_timeout_ms (1500ms)`；
  4. 任意短读、超时、错帧或断连立即 `closesocket` 置 `INVALID_SOCKET`，下次按需重建并先走 `HELLO`；
  5. 任何错误严格 Fail-Closed，绝不静默继续内存换页。

---

## 四、核心状态机、防复制协议与 1.14d 钩子清单

### 4.1 生命周期与无 `.d2s` 污染状态机

```mermaid
stateDiagram-v2
    [*] --> BasePage: 进房 SAVE_LoadCharacter(0x005345A0)返回0 + bExpansion!=0\n调 Sidecar LOAD_META
    BasePage --> BasePage: 开箱(按空位注入令牌) / 20s自动存盘(跳过令牌写.d2s)
    BasePage --> ExtendedPage: 切页至 P>=2\n1) 刷新base_page_cache\n2) 刷.d2s\n3) GET_PAGE+预检\n4) 两阶段热替换
    ExtendedPage --> ExtendedPage: 关箱(脏则同步落盘,保持页码) / 20s自动存盘(落盘P + base_page_cache代写.d2s)
    ExtendedPage --> ExtendedPage: 切页至 Q>=2\n防复制序(COMMIT_SWAP <-> 刷.d2s) + 两阶段热替换
    ExtendedPage --> BasePage: 切页至 1 / 玩家发起或接受交易前静默回切\n防复制序落盘P + 还原base_page_cache
    BasePage --> [*]: 退房/断线 0x00539DA0 清理会话
    ExtendedPage --> [*]: 退房/断线前 0x00532400 落盘P并代写基础页(.d2s)\n(早于 0x0053A028 GAMEINFO_LEAVE 释锁)
    BasePage --> ArchivedHC: 硬核阵亡 0x0057FD83 -> ARCHIVE_HC
    ExtendedPage --> ArchivedHC: 硬核阵亡 0x0057FD83 -> ARCHIVE_HC
```

### 4.2 关键防复制与零污染约束
1. **透明 `.d2s` 基础页代写（防 20 秒自动存盘污染与界面闪烁）**：
   - 全服所有存盘路径（20 秒自动存盘 `0x0052D440`、45 秒超时 `0x0052D350`、正常退房/断线 `0x00539DA0 -> 0x0052C900`、跨幕 `0x0052E2A0`、停服 `0x0052E9C0`、硬核死亡 `0x0057FD83`）100% 汇聚 `SAVE_SavePlayer (0x00532400)` → `SAVE_SerializeCharacter (0x00569AD0)` → `SAVE_WriteInventoryItems (0x00531BB0)` / `SAVE_WriteItems (0x005317B0)`。
   - **位于基础页时**：序列化器跳过内存中的**翻页令牌**，写出真实第 1 页物品。
   - **位于扩展页时**：在 `0x00532400` 入口先将当前脏**扩展页**同步 `COMMIT_SWAP` 落盘（确保严格完成于 `0x0053A028` 释放 `charlock` 之前）；序列化 `.d2s` 时跳过内存全部 `page==4` 物品，直接注入内存缓存的纯净 `base_page_cache` `"JM"` 记录流——全程零库存扰动、零客户端换页包、零界面闪烁。
2. **防复制优先（Anti-Dupe-First）非对称跨介质提交序**：
   - 离开或关箱持久化脏**扩展页**时对比进入该页时的物品指纹/数量变化：
     - **净存入扩展页（`.d2s` 减少、PG 增加）**：先调 `0x00532400` 同步刷出 `.d2s`（标记重入保护避免循环），再调 Sidecar `COMMIT_SWAP` 写 PG；
     - **净取出扩展页或混合变更（PG 减少）**：先调 Sidecar `COMMIT_SWAP` 写 PG，紧接着同帧同步调 `0x00532400` 刷出 `.d2s`。
   - 将双介质暴露窗口压至 ~1–2ms，且即使在极端毫秒内遭遇容器 `SIGKILL`/断电也绝不出现装备复制。
3. **两阶段零崩溃内存热替换与失败回滚**：
   - 仅在持久化提交成功且目标页 `D2VS` 包膜全部预检通过后进入内存替换：
     - **Phase 1 卸载**：快照当前页待卸物品（跳过光标持物 `dwMode==4`），逐件调 `0x0055E000`（发 S2C `0x9D action=0x05, flags=0x20`，清空客户端 `6×8` 网格与悬停 Tooltip 指针 `[0x007BCBF4]`；**严禁 S2C `0x0A`**）。
     - **Phase 2 加载**：逐组调 `0x0062E410` + `0x00558CB0` + `0x00560200 (bUpdateClient=0)` + 镶嵌物 `0x00562660` + 符文之语 `0x0062BED0`，按需注入**翻页令牌**，全部就绪后逐件调 `0x0053ED50` 发 S2C `0x9C action=0x04`（自动附发镶嵌物 `0x9D action=0x13`）。
     - **Phase 2 中途反序列化失败回滚**：立即用 `0x0055E000` 清理已加载半成品，用离开页内存快照原地重建旧页并同步客户端，推送红色告警且保留数据库坏记录不动。
4. **交易保护**：在 `0x00566B30`（玩家交易发起/接受冻结交易快照前），若处于**扩展页**则同步落盘并后台静默热切回**基础页**，再放行交易（玩家零打扰）。
5. **特殊唯一品禁入扩展页**：处于**扩展页**时，在 `C2S 0x18`/`0x1F` 放入箱内前拦截并拒绝 `carry1` 唯一暗金护身符（毁灭、火炬、基德：`dwQuality == 7 && pUniqueItemsTxt->dwCarry1Mask != 0`）及赫拉迪克方块/全部任务物品（`pItemsTxt->bQuest != 0`），仅允许存放于背包或**基础页**，并推送红字提示。

### 4.3 1.14d 完整 Hook 清单与全仓库 12 插件零冲突核验表

| 挂钩地址 (VA) | 挂钩方式 | 职责 | 共存核验（全仓库 12 插件 + 上游 `d2gs.dll`） |
| :--- | :--- | :--- | :--- |
| `0x00539804` | Call-Site 包装 | 进房 `SAVE_LoadCharacter` 返回 `0` 后初始化会话（过滤经典版） | 避开 `announcement` (`0x0052D6F2`) 与 `larzuk_socket` (`0x0052D5E1`) |
| `0x00732D98` | `.data` 表项链式替换 | `STASH_Open (0x00564CD0)` 捕获开箱、补位令牌与发提示 | 零冲突 |
| `0x00554190` | Inline/Prologue 钩子 | `SUNIT_ClearInteract` 统一捕获 `0x4F 0x12`、开方块 `0x005BF0C0` 及 29 处隐式关箱 | **主动避开 `cube_enhance` 占用的 `0x006E0F90` (C2S `0x4F`)** |
| `0x006E0DC0` | `.data` 封包表链式替换 | C2S `0x15` 拦截 `.p` 聊天指令并返回 `0` 静默消费 | 零冲突 |
| `0x006E0DD8` / `0x006E0DE0` / `0x006E0E10` | `.data` 封包表链式替换 | C2S `0x18`/`0x19`/`0x1F` 拦截**翻页令牌**、支持光标持物切页与拦截唯一品入**扩展页** | 零冲突（**主动避开 `rune_exchange` 占用的 `0x006E0EB0` C2S `0x33`**，令牌靠 `ITEMFLAG_NOSELL` 原生拦截） |
| `0x00532400` / `0x00531BB0` / `0x005317B0` | 存盘链路拦截 | 全路径 `.d2s` 存盘同步落盘脏**扩展页**并透明代写纯净**基础页** | 避开上游 `autosave.zig` (`0x0052D45C`) |
| `0x00566B30` | 交易快照入口前置 | 交易发起/接受前后台静默落盘并切回**基础页** | 零冲突 |
| `0x0057FD83` | Call-Site 包装 | 硬核死亡即时存盘点触发 `ARCHIVE_HC` 原子归档 | 避开上游 `srvtrace.zig` (`0x00535AB0`) |
| `0x00539DA0` / `0x0052E770` | 退出清理钩子 | 释放玩家会话内存与房间级兜底回收 | 避开上游 `rejoin.zig` (`0x0052C70C`) 与 `srvtrace.zig` (`0x0052C500`) |

> 全仓库现有 `announcement`、`anya_portal`、`baal_waves`、`cmdline_fix`、`cow_portal`、`cube_enhance`、`infinite_ammo`、`larzuk_socket`、`mana_burn_fix`、`mf_bonus`、`rune_exchange`、`viper_bug_fix` 12 个插件均已逐文件核实，**100% 零地址冲突**；且所有 `.data` 指针表槽位均读取既有指针实现链式调用，无关 DLL 加载顺序。

---

## 五、玩家交互规范与老角色兼容

### 5.1 翻页令牌设计（默认 46 格装备 + 2 格令牌）
- **固定坐标**：最底行右下角相邻两格——`(4, 7)` 为**上一页**，`(5, 7)` 为**下一页**。
- **底材与视觉**：非紧凑、不可右键使用底材 **`jew`（珠宝）**，**普通白色品质（`dwQuality = 2`，零词缀）**；变体图标（`ItemData+0x49`）：上一页 = **蓝宝石色（`1`）**，下一页 = **橙红色（`4`）**。
- **标志位**：`ITEMFLAG_IDENTIFIED (0x00000010) | ITEMFLAG_NOSELL (0x00001000) | ITEMFLAG_PERSONALIZED (0x01000000)`。
- **动态刻名（`ItemData+0x4A`，7-bit ASCII，严格 `<= 15` 字节）**：
  - 当总页数与当前页拼装不超过 15 字符时：`"<< Prev P<cur>/<max>"` 与 `"Next P<cur>/<max> >>"`（如 `<< Prev P1/10` / `Next P1/10 >>`）；
  - 当两位数页码超 15 字符时自动省略 `P`：`"<< Prev 10/50"`（13B）与 `"Next 10/50 >>"`（13B）。
- **老角色占格避让与纯指令模式**：
  - `enable_tokens = 0` 时完全不注入令牌，`(4, 7)` 与 `(5, 7)` 回归普通储藏格（满 48 格）。
  - `enable_tokens = 1` 时开箱逐格检查 `(4, 7)` 与 `(5, 7)`：空闲格正常注入令牌；已被老角色装备占用的格位**原地保留玩家装备绝不强挪**，暂不注入该令牌，并推送一次提示消息告知腾空后重开箱即可补全令牌、当前可直接用 `.p <页码>` 翻页。

### 5.2 翻页规则、聊天指令与防误操作
- **页数与循环**：默认总计 **`10` 页**（第 1 页**基础页** + 9 页**扩展页**，配置范围 `1..50`）；**首尾循环翻页**（第 1 页点上一页直达尾页，尾页点下一页回到第 1 页）。
- **静默聊天指令（`.` 前缀，大小写不敏感，零公屏广播/气泡）**：
  - `.p <页码>` / `.page <页码>`：直达指定页
  - `.p+` / `.pn`：下一页；`.p-` / `.pp`：上一页
  - `.p`（无参）：查询当前页码与总页数（不统计、不显示物品数量）
  - `.p help`：显示简短指令用法
- **交互细节与护栏**：
  - **支持光标持物跨页搬运**：鼠标抓着装备点击**翻页令牌**（C2S `0x1F`）正常触发翻页，光标上装备原样带入目标页。
  - **场景限定**：仅限**城内且正在打开储藏箱**时允许翻页（野外、关箱、开 NPC 商店/赫拉迪克方块、交易中一律拒绝并红字提示）；`.p` 与 `.p help` 城内随时可用。
  - **防抖与反馈**：内置 **`500ms` 翻页防抖冷却**；开箱或翻页成功推送简洁暗金色系统消息（Packet `0x26`, color `0x04`，**不显示物品数量**）：`[Stash] Page 1/10 [Base]` 或 `[Stash] Page 3/10`；拦截或故障推送红色系统消息说明原因。

---

## 六、配置、运维部署与审计日志规范

### 6.1 启动期只读配置（修改后滚动重启容器生效）
- **插件侧 `virtual_stash.ini`**（位于 `Z:\mods\virtual_stash.ini`，多游戏服 `mods/` 与 `mods2/` 双边同步）：
  ```ini
  [general]
  enabled = 1
  max_pages = 10          ; 合法范围 1..50，越界自动钳制
  enable_tokens = 1       ; 1=46格+2翻页令牌，0=48格纯指令
  cooldown_ms = 500       ; 翻页防抖冷却（毫秒）

  [sidecar]
  host = virtual-stash-sidecar
  port = 7420
  auth_token = CHANGE_ME_STRONG_SECRET
  connect_timeout_ms = 500
  io_timeout_ms = 1500
  gs_id = gs1             ; 各游戏服节点区分（如 gs1 / gs2），写入 updated_by_gs 与审计日志
  ```
- **Sidecar 环境变量（`compose.yaml`）**：
  - `VS_LISTEN_ADDR=:7420`（仅监听 Docker 内部私有网络，严禁暴露宿主机公网端口）
  - `VS_HEALTH_ADDR=:7421`（供 Docker `HEALTHCHECK` 探活）
  - `VS_AUTH_TOKEN=<与 INI 一致的强密钥>`
  - `VS_DATABASE_URL=postgres://<user>:<pass>@postgres:5432/<db>?sslmode=disable`
  - `VS_HISTORY_KEEP=10`
  - `VS_MAX_POOL_CONNS=16`

### 6.2 审计日志规范
遵循 `插件开发指南.md` 功能型可配置插件规范，同时写入 `OutputDebugStringA` 与 `Z:\mods\virtual_stash.log`（不同步 `.log`），单行结构化格式：
```text
[virtual_stash] ts=<ms> level=<INFO|WARN|ERR> event=<EVENT> gs=<id> acct=<acct> char=<char> scope=<scope> from=<p1> to=<p2> owner_ver=<v> detail=<msg>
```
必记关键事件：`STARTUP_CFG`、`SIDECAR_ERR`、`CAS_CONFLICT`（重点防刷信号）、`ENVELOPE_CORRUPT`、`DESER_ROLLBACK`、`HC_ARCHIVED`（含 `archive_id`）、`BLOCKED_UNIQUE_ITEM`。

---

## 七、自动化单测与联机验收测试清单

### 7.1 宿主机自动化单元测试（`zig build test` & `go test ./...`）
- **Zig 侧（零 `Game.exe` 依赖，纯宿主机运行）**：
  - `D2VS` 包膜编解码：空页、满 48 件页、超 `65536B` 拒绝、单比特翻转 CRC 失败、长度帧总和不匹配、首字节非 `"JM"` 失败；
  - 协议帧编解码与短读/截断/超长帧拒绝；
  - `.p` 指令解析（大小写、非法页码、越界、首尾循环计算、防抖冷却）；
  - 令牌动态刻名长度守卫（1..50 页全部组合严格 `<= 15` 字节）；
  - 状态机与防复制非对称提交序单元测试（净存入 / 净取出 / 混合变更 / CAS 冲突 Fail-Closed / Phase 2 失败回滚）；
  - 补丁与表项链式安装/幂等/失败回滚/安全卸载测试（复用 `FakeMemory` 模式）。
- **Go Sidecar 侧（集成测试针对本地/容器 PostgreSQL）**：
  - `HELLO` 错密钥拒绝、并发 `COMMIT_SWAP` 同 `owner_version` 仅 1 成功 1 返回 `ERR_VERSION_CONFLICT`；
  - 变更前历史表 `page_history` 自动写入与严格保留最近 10 版裁剪；
  - `ARCHIVE_HC` 原子迁移至 `hc_archive` 并清空 `owners`/`pages`，后续陈旧节点写请求被拒绝。

### 7.2 真实 1.14d 集群联机与防复制验收矩阵

| 类别 | 验收用例 | 通过标准 |
| :--- | :--- | :--- |
| **无损序列化** | 在第 2 页存入：6 孔镶满珠宝/符文的装备、符文之语（精神/谜团）、无形自回泰坦、带安雅刻名装备、未辨识打孔装备、残量投掷物，切页再切回、退房重进 | 全部属性、孔内镶嵌物、符文之语特效、无形、刻名、耐久、数量、`(x, y)` 坐标 100% 原样无损 |
| **零补丁客户端稳定** | 鼠标悬停在**翻页令牌**或普通装备 Tooltip 上连续快速切页 50 次；空页↔满 46 件页来回切换 | 客户端零闪烁、零悬停崩溃、零物品隐身、零网格错位 |
| **光标持物跨页搬运** | 鼠标从第 1 页抓起 2×4 大装备，直接点 `(5, 7)` 下一页令牌切到第 2 页再放下；反方向从第 2 页抓起切回第 1 页 | 装备全程稳留光标、无吞装无复制、目标页正常放下 |
| **翻页令牌防逃逸** | 尝试左键抓令牌、右键用令牌、光标带物交换令牌、在令牌格放物、或伪造 C2S `0x33` 售卖令牌 | 令牌永不离开固定格位、永不进入背包/光标/地面/NPC 货架 |
| **老角色占格兼容** | 预先用原版把第 1 页 `(4, 7)`、`(5, 7)` 放满装备再启用插件开箱；移走装备后重开箱 | 首次开箱原装备丝毫未动、收到 `.p` 翻页提示；腾空重开箱令牌自动出现 |
| **纯指令模式切换** | 设置 `enable_tokens = 0` 重启后，向 `(4, 7)`、`(5, 7)` 存放装备并用 `.p 2`/`.p+`/`.p-`/`.p` 翻页 | 满 48 格可用、指令静默无公屏广播、消息不显示物品数量 |
| **唯一品与非资料片边界** | 尝试把毁灭/火炬/基德/赫拉迪克方块/任务品放入第 2 页；用经典版角色进房开箱与输 `.p 2` | 唯一品/方块/任务品被红字拦截禁入扩展页；经典版房间完全旁路无令牌无崩溃 |
| **20 秒自动存盘零污染** | 停留在第 3 页打开箱子保持 40 秒（跨越 2 次 20 秒 `autosave.zig`），随后直接停用插件重命名 `.dll.disable` 重进 | 40 秒期间零界面闪烁；停用后第 1 页原版装备 100% 完整且零令牌残留；重新启用插件后第 3 页完整回归 |
| **交易静默回切** | 在第 3 页存装备后关箱，直接与同房另一玩家交易完成或交易中途掉线 | 交易顺畅无打断、原版 `.d2s` 零污染、第 3 页装备完好 |
| **多容器切服强一致** | 在节点 `gs1` 第 2 页放入符文，立刻退房秒进节点 `gs2` 开箱查看第 2 页；重复 20 轮快切 | 100% 读到最新第 2 页，零回档、零丢装、零复制 |
| **硬核阵亡即时归档** | 硬核角色在第 2 页存装备后野外阵亡；随后选人界面删号并重建同名硬核角色进房开箱 | 阵亡瞬间 `hc_archive` 留档且 `owners`/`pages` 清空；同名新硬核角色第 2 页 100% 为空 |
| **故障 Fail-Closed** | 运行期暂停 Sidecar 容器，玩家尝试翻页；随后恢复 Sidecar | 暂停期间 ≤ 2 秒内红字提示拒绝翻页、游戏服主线程不卡死、当前页装备完好；恢复后自动重连正常使用 |
| **多插件共存** | 与现有全部 12 个插件同时挂载，依次验证方块合成（`cube_enhance`）、符文回收（`rune_exchange`）、进房公告（`announcement`）、拉苏克打孔（`larzuk_socket`）与本插件翻页 | 全部 13 个插件互不干扰、零崩溃 |
