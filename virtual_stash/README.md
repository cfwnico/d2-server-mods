# Virtual Stash（虚拟多页储藏箱）

> **插件形态**：**功能型可配置插件**（32-bit x86 Zig 0.16.0+ DLL + 伴生 Go `pgx/v5` 无状态存储 Sidecar）  
> **目标环境**：Diablo II Lord of Destruction **1.14d**（`Game.exe` 固定基址 `0x00400000`），`jaenster/d2-dedicated-server` Docker + Wine 多节点集群（`mods/` 与 `mods2/`）  
> **详细架构规格**：[virtual-multi-page-stash.md](../docs/specs/virtual-multi-page-stash.md)

---

## 一、功能简介

**虚拟多页储藏箱**在严格满足**纯服务端、客户端零补丁、原生服务端源码零侵入**的前提下，为 1.14d 资料片（LoD）角色提供可配置上限 `1..50` 页（默认 `10` 页）的个人多页储藏空间：

- **双翻页入口（默认 46 格 + 2 格令牌，支持满 48 格纯指令）**：复用原版 `6×8`（48 格）储藏箱视图，默认在右下角 `(4, 7)` / `(5, 7)` 放置不可带出的蓝/橙双色珠宝**翻页令牌**，支持空手点击或**光标持物跨页搬运**；同时支持静默 `.p` 聊天指令翻页，并可在配置中设 `enable_tokens = 0` 回归满 48 格纯指令模式。
- **基础页 `.d2s` 零污染**：所有存盘路径（20 秒自动存盘、退房、断线、跨幕、交易快照、停服）均透明使用内存纯净 `base_page_cache` 写出第 1 页**基础页**，绝不混入**扩展页**物品或**翻页令牌**。停用（重命名为 `.dll.disable`）或移除插件后，原版第 1 页 100% 完整可读，**扩展页**安全留存于 PostgreSQL。
- **老角色占格零破坏**：启用**翻页令牌**时若老角色第 1 页 `(4, 7)` 或 `(5, 7)` 已有装备，原地保留玩家装备绝不强挪，仅提示腾空后重开箱补全令牌，并可立即用 `.p <页码>` 翻页。
- **严格模式隔离域与仅资料片生效**：经典版房间（`D2GameStrc+0x70 == 0`）全链路静默旁路；资料片按 4 个独立**模式隔离域**（`sc_nl_lod`、`sc_lad_lod`、`hc_nl_lod`、`hc_lad_lod`）强隔离。
- **防复制优先（Anti-Dupe-First）与多节点强一致**：多 Docker 游戏服通过内网共享无状态 Go Sidecar 与 PostgreSQL 独立 Schema `virtual_stash.*`，采用角色级单调 `owner_version` 乐观锁围栏（CAS）+ 净存入/净取出非对称跨介质提交序 + 变更前 `page_history` 滚动快照（默认保留最近 10 版）。
- **交易静默回切、唯一品禁入与硬核即时归档**：
  - 处于**扩展页**时发起/接受玩家交易前自动落盘并静默回切至**基础页**（失败则 Fail-Closed 阻断交易）；
  - 处于**扩展页**时拦截 `carry1` 唯一护身符（毁灭/火炬/基德）、赫拉迪克方块及任务物品放入箱内；
  - 硬核角色阵亡瞬间原子迁移全部**扩展页**至只读 `hc_archive` 表并清空活跃 `owners`/`pages`，杜绝同名新建硬核角色继承遗产。

---

## 二、系统架构图

```text
[D2 1.14d 零补丁客户端]
        │  TCP :4000 (原生 C2S 0x15/0x18/0x19/0x1F, S2C 0x26/0x9C/0x9D)
        ▼
┌───────────────────────────────────────────────────────────────────────┐
│ Docker 容器 d2gs-1 / d2gs-2 ... (Wine + Game.exe + d2gs.dll)          │
│   └─ virtual_stash.dll (32-bit x86 Zig 0.16.0+, 14 处零冲突 Hook)     │
│        • 基础页(1): 透明过滤令牌写入原生 .d2s，并维护 base_page_cache │
│        • 扩展页(2..N): D2VS 24B 包膜 + IEEE CRC32 + 两阶段零崩溃热替  │
└───────────────────────────────┬───────────────────────────────────────┘
                                │ Docker 内部私有网络 (禁止暴露公网)
                                │ 定长二进制帧 TCP :7420 (ws2_32.dll + HELLO 鉴权)
                                ▼
┌───────────────────────────────────────────────────────────────────────┐
│ Docker 容器 virtual-stash-sidecar (Go pgx/v5 静态二进制, Scratch 镜像)│
│   • :7420 二进制 RPC (HELLO / LOAD_META / GET_PAGE / COMMIT_SWAP /    │
│                       ARCHIVE_HC)                                     │
│   • :7421 HTTP /healthz (PG SELECT 1 探活)                            │
└───────────────────────────────┬───────────────────────────────────────┘
                                │ SCRAM-SHA-256 连接池
                                ▼
┌───────────────────────────────────────────────────────────────────────┐
│ 集群既有 PostgreSQL 实例 ── 独立 Schema: virtual_stash.*              │
│   • owners        (角色级 owner_version 单调围栏)                     │
│   • pages         (page_no 2..50 D2VS 包膜 + CRC32)                   │
│   • page_history  (变更前历史快照, 每页滚动保留 VS_HISTORY_KEEP 版)   │
│   • hc_archive    (硬核阵亡只读归档, UUID 标识)                       │
└───────────────────────────────────────────────────────────────────────┘
```

### 核心状态流转

```mermaid
stateDiagram-v2
    [*] --> BasePage: 进房 LoD 校验通过 -> LOAD_META
    BasePage --> BasePage: 开箱注入令牌 / 自动存盘跳过令牌写 .d2s
    BasePage --> ExtendedPage: 切页至 P>=2 (缓存基础页 -> 刷 .d2s -> GET_PAGE+预检 -> 两阶段热替)
    ExtendedPage --> ExtendedPage: 关箱/自动存盘落盘 P (base_page_cache 透明代写 .d2s) / 1-RTT COMMIT_SWAP 切页
    ExtendedPage --> BasePage: 切回第 1 页 / 交易入口 0x00566B30 静默回切
    BasePage --> ArchivedHC: 硬核阵亡 0x0057FD83 -> ARCHIVE_HC
    ExtendedPage --> ArchivedHC: 硬核阵亡 0x0057FD83 -> ARCHIVE_HC (跳过回写 Sidecar, 仍纯净写出基础页 .d2s)
    BasePage --> [*]: 退房/断线 0x00539DA0 清理会话与令牌登记
    ExtendedPage --> [*]: 退房前 0x00532400 落盘 P 并代写基础页 .d2s -> 清理会话与令牌登记
```

---

## 三、工程目录结构

```text
virtual_stash/
├── bin/                                # ReleaseSafe 发布产物（zig build -Doptimize=ReleaseSafe 同步）
│   ├── virtual_stash.dll               # 32-bit x86 Windows PE DLL
│   ├── virtual_stash.pdb               # 调试符号
│   └── virtual_stash.ini               # 运行时配置模板
├── src/                                # 32-bit Zig 0.16.0+ 服务端插件源码
│   ├── main.zig                        # DllMain、14 处 Hook 安装/逆序卸载、裸汇编跳板与全链路编排
│   ├── d2engine.zig                    # 1.14d 固定地址、结构体映射、序列化/卸载/热加载/发包封装
│   ├── config.zig                      # 启动期只读 INI 解析与安全边界钳制
│   ├── logger.zig                      # OutputDebugStringA + Z:\mods\virtual_stash.log 结构化审计日志
│   ├── envelope.zig                    # D2VS 24B 二进制包膜编解码、IEEE CRC32 与单件长度帧预检
│   ├── wire_protocol.zig               # 平台无关定长二进制线协议编解码（5 个原语）
│   ├── wire_client.zig                 # 32-bit Wine ws2_32.dll TCP 客户端（临界区锁/非阻塞 connect/超时）
│   ├── session.zig                     # 玩家会话池、base_page_cache、模式隔离域提取与硬核阵亡门控
│   ├── patcher.zig                     # CallSiteHook / DataSlotHook / InlineDetourHook 与回滚管理
│   ├── command.zig                     # C2S 0x15 静默 `.p` 聊天指令解析、首尾循环与防抖冷却
│   ├── swap_txn.zig                    # 两阶段热替换事务机、.d2s 基础页透明拼接与失败回滚
│   ├── token.zig                       # 翻页令牌生成/刻名/老角色占格避让、C2S 0x18/0x19/0x1F 防逃逸决策
│   └── safety.zig                      # 防复制非对称提交序、carry1/任务品拦截、交易静默回切与硬核即时归档
├── sidecar/                            # 伴生无状态存储 Sidecar（Go 1.23 + pgx/v5）
│   ├── Dockerfile                      # 多阶段静态构建（Scratch 极简镜像 + 内置 --healthcheck）
│   ├── go.mod
│   ├── go.sum
│   ├── cmd/sidecar/main.go             # TCP 二进制服务、HTTP /healthz 与优雅停机入口
│   ├── internal/config/                # 环境变量加载与合法性校验
│   ├── internal/envelope/              # Go 侧 D2VS 24B 包膜校验与编码
│   ├── internal/proto/                 # 定长二进制帧编解码与 OwnerKey 白名单校验
│   ├── internal/server/                # TCP 会话鉴权、5 原语分发、/healthz 与 Zig↔Go 互通回归测试
│   ├── internal/store/                 # PostgreSQL 事务（CAS 围栏、page_history 裁剪、ARCHIVE_HC）
│   └── migrations/001_init.sql         # virtual_stash Schema 幂等建表脚本（内嵌自动执行）
├── build.zig                           # 32-bit x86 DLL 交叉编译 + 宿主机全量单元测试
├── virtual_stash.ini                   # 配置模板
└── README.md                           # 本技术与运维手册
```

---

## 四、`compose.yaml` Sidecar 编排示例

> **安全铁律**：`virtual-stash-sidecar` 仅允许加入 Docker 内部私有网络，**严禁映射 `ports:` 到宿主机公网接口**。

```yaml
services:
  virtual-stash-sidecar:
    build:
      context: ./plugins/virtual_stash/sidecar
      dockerfile: Dockerfile
    container_name: virtual-stash-sidecar
    restart: unless-stopped
    environment:
      VS_LISTEN_ADDR: ":7420"
      VS_HEALTH_ADDR: ":7421"
      VS_AUTH_TOKEN: "${VS_AUTH_TOKEN:?must set strong shared secret}"
      VS_DATABASE_URL: "postgres://${PG_USER}:${PG_PASS}@postgres:5432/${PG_DB}?sslmode=disable"
      VS_HISTORY_KEEP: "10"
      VS_MAX_POOL_CONNS: "16"
    depends_on:
      postgres:
        condition: service_healthy
    networks:
      - d2-internal
    healthcheck:
      test: ["/sidecar", "--healthcheck"]
      interval: 15s
      timeout: 3s
      start_period: 5s
      retries: 3
    # 严禁配置 ports: 将 7420/7421 暴露至宿主机公网

  # 游戏服容器（d2gs-1 / d2gs-2）只需与 Sidecar 处于同一 d2-internal 网络即可
  d2gs-1:
    networks:
      - d2-internal
    depends_on:
      virtual-stash-sidecar:
        condition: service_healthy

  d2gs-2:
    networks:
      - d2-internal
    depends_on:
      virtual-stash-sidecar:
        condition: service_healthy
```

### Sidecar 环境变量说明

| 环境变量 | 必填 | 默认值 | 合法范围 / 说明 |
| :--- | :---: | :--- | :--- |
| `VS_AUTH_TOKEN` | 是 | 无 | 与各节点 `virtual_stash.ini` 中 `[sidecar] auth_token` 一致的强随机密钥 |
| `VS_DATABASE_URL` | 是 | 无 | PostgreSQL 连接串；启动时自动幂等执行 `migrations/001_init.sql` 创建独立 `virtual_stash` Schema |
| `VS_LISTEN_ADDR` | 否 | `:7420` | 二进制 TCP 监听地址（仅限 Docker 内网） |
| `VS_HEALTH_ADDR` | 否 | `:7421` | HTTP `GET /healthz` 探活地址（执行 PostgreSQL `SELECT 1`） |
| `VS_HISTORY_KEEP` | 否 | `10` | `0..1000`；`page_history` 每页滚动保留的变更前快照份数 |
| `VS_MAX_POOL_CONNS` | 否 | `16` | `1..256`；`pgxpool` 最大数据库连接数 |

---

## 五、双边集群 `mods/` & `mods2/` 部署步骤

多游戏服节点（例如 `d2gs-1` 挂载宿主机 `/home/cfwd2/d2mods/mods/`，`d2gs-2` 挂载 `/home/cfwd2/d2mods/mods2/`，容器内统一映射为 `/mods/` / Wine `Z:\mods\`）部署流程如下：

1. **先构建并启动 Sidecar，验证数据库迁移与探活健康**：
   ```bash
   docker compose up -d --build virtual-stash-sidecar
   docker compose ps virtual-stash-sidecar
   docker logs --tail 30 virtual-stash-sidecar
   # 预期看到迁移成功、TCP 监听 :7420、健康检查状态 healthy
   ```

2. **编译或获取最新 `ReleaseSafe` 产物**：
   ```bash
   cd virtual_stash
   zig build test --summary all
   zig build -Doptimize=ReleaseSafe
   # 产物同步输出至 virtual_stash/bin/{virtual_stash.dll, virtual_stash.pdb, virtual_stash.ini}
   ```

3. **双边同步 DLL 与差异化 INI（切勿同步 `.log` 文件）**：
   - 将 `bin/virtual_stash.dll` 分别拷贝至宿主机 `mods/` 与 `mods2/`。
   - 将 `bin/virtual_stash.ini` 分别拷贝至 `mods/virtual_stash.ini` 与 `mods2/virtual_stash.ini`，填入相同的 `auth_token`，并**务必区分各节点 `gs_id`**（`mods/virtual_stash.ini` 设 `gs_id = gs1`，`mods2/virtual_stash.ini` 设 `gs_id = gs2`），便于在审计日志与数据库 `updated_by_gs` 列追踪写入节点。
   - **不要**把一个节点的 `virtual_stash.log` 覆盖到另一个节点。

4. **滚动重启游戏服容器**：
   ```bash
   docker restart d2gs-1
   # 观察 mods/virtual_stash.log 确认 STARTUP_CFG 与 14 条 HOOK_OK
   docker restart d2gs-2
   # 观察 mods2/virtual_stash.log 确认 STARTUP_CFG 与 14 条 HOOK_OK
   ```

5. **安全停用与回滚（零 `.d2s` 污染保障）**：
   - 如需临时停用，将双边 `virtual_stash.dll` 重命名为 `virtual_stash.dll.disable`（或在 `virtual_stash.ini` 置 `enabled = 0`）并滚动重启游戏服容器。
   - 停用后所有角色原版第 1 页**基础页** 100% 完整可读且无**翻页令牌**残留；所有**扩展页**安全冻结于 PostgreSQL `virtual_stash.pages`，重新启用后无缝恢复。

---

## 六、`virtual_stash.ini` 参数表

> 配置文件路径：`Z:\mods\virtual_stash.ini`。采用**启动期只读冻结**策略（`DLL_PROCESS_ATTACH` 一次性加载，运行期不热重载），修改任意参数后需滚动重启对应游戏服容器生效。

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
gs_id = gs1             ; 节点唯一标识（如 gs1 / gs2）
```

| 节区 | 参数名 | 默认值 | 合法范围 / 钳制策略 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `[general]` | `enabled` | `1` | `0` / 非 `0` | `0` 时跳过所有 Hook 安装与 Sidecar 连接 |
| `[general]` | `max_pages` | `10` | `1..50`（越界自动钳制） | 个人储藏箱总页数（第 1 页**基础页** + 2..N **扩展页**） |
| `[general]` | `enable_tokens` | `1` | `0` / 非 `0` | `1` 启用右下角 2 格**翻页令牌**（46 格可用）；`0` 满 48 格纯指令模式 |
| `[general]` | `cooldown_ms` | `500` | `0..60000` ms | 两次翻页最小间隔防抖冷却 |
| `[sidecar]` | `host` | `virtual-stash-sidecar` | 最多 127 字节 ASCII | Sidecar Docker 内网主机名或 IPv4 |
| `[sidecar]` | `port` | `7420` | `1..65535` | Sidecar 二进制 TCP 端口 |
| `[sidecar]` | `auth_token` | `""`（空则拒绝建连） | 最多 127 字节 ASCII | 与 `VS_AUTH_TOKEN` 一致的鉴权密钥（审计日志自动脱敏不打印明文） |
| `[sidecar]` | `connect_timeout_ms` | `500` | `50..10000` ms | 非阻塞 `connect` + `select` 建连超时 |
| `[sidecar]` | `io_timeout_ms` | `1500` | `100..30000` ms | `SO_SNDTIMEO` / `SO_RCVTIMEO` 读写超时 |
| `[sidecar]` | `gs_id` | `gs1` | 最多 31 字节 `[a-zA-Z0-9_.-]` | 游戏服节点标识，写入审计日志、`pages.updated_by_gs` 与归档表 |

---

## 七、玩家交互与静默指令速查

- **翻页令牌**（`enable_tokens = 1`）：
  - `(4, 7)` 蓝宝石色珠宝 `<< Prev P<cur>/<max>`（两位数页码自动紧凑为 `<< Prev 10/50`）：上一页（第 1 页循环至尾页）。
  - `(5, 7)` 橙红色珠宝 `Next P<cur>/<max> >>`（两位数页码自动紧凑为 `Next 10/50 >>`）：下一页（尾页循环至第 1 页）。
  - 支持鼠标抓起装备直接点击**翻页令牌**（C2S `0x1F`），光标装备原样带入目标页。
- **静默聊天指令**（大小写不敏感，零公屏广播/气泡）：
  - `.p <页码>` / `.page <页码>`：直达指定页（仅城内且打开储藏箱时有效）
  - `.p+` / `.pn`：下一页；`.p-` / `.pp`：上一页
  - `.p`：查询当前页码与总页数（城内随时可用，不显示物品数量）
  - `.p help`：显示指令帮助
- **页码记忆与边界规则**：
  - 同局游戏内关闭并重开储藏箱保持当前页码；退出游戏重建/换房默认回到第 1 页**基础页**。
  - 处于**扩展页**时禁止放入 `carry1` 唯一护身符（毁灭、火炬、基德）、赫拉迪克方块与任务物品。

---

## 八、服主常用运维 SQL

> 所有主键字段 `account`、`char_name` 均已全小写归一化；`mode_scope` 取值为 `sc_nl_lod`、`sc_lad_lod`、`hc_nl_lod`、`hc_lad_lod`。  
> **操作前注意**：修改或恢复某角色**扩展页**数据时，请先确认该角色已下线离开游戏房间，避免与在线会话版本号冲突。

### 1. 查看角色当前元数据与全部扩展页摘要

```sql
SELECT o.account, o.char_name, o.mode_scope, o.owner_version, o.updated_at AS owner_updated_at,
       p.page_no, p.item_count, octet_length(p.payload) AS payload_bytes,
       to_hex(p.payload_crc32) AS crc32_hex, p.page_version, p.updated_by_gs, p.updated_at
FROM virtual_stash.owners o
LEFT JOIN virtual_stash.pages p
  ON o.account = p.account AND o.char_name = p.char_name AND o.mode_scope = p.mode_scope
WHERE o.account = 'example_acct'
  AND o.char_name = 'example_char'
  AND o.mode_scope = 'sc_lad_lod'
ORDER BY p.page_no;
```

### 2. 单角色扩展页彻底清理（如普通模式删号重练前清空旧数据）

```sql
BEGIN;
-- 删除 owners 自动级联删除 virtual_stash.pages 中该角色该模式隔离域全部扩展页
DELETE FROM virtual_stash.owners
WHERE account = 'example_acct'
  AND char_name = 'example_char'
  AND mode_scope = 'sc_lad_lod';

-- 可选：如确认无需保留历史快照，一并清理 page_history
DELETE FROM virtual_stash.page_history
WHERE account = 'example_acct'
  AND char_name = 'example_char'
  AND mode_scope = 'sc_lad_lod';
COMMIT;
```

### 3. 查看并从 `page_history` 恢复单页历史快照

先查询指定角色某页最近 10 个变更前快照：

```sql
SELECT history_id, page_no, page_version, owner_version, item_count,
       octet_length(payload) AS payload_bytes, to_hex(payload_crc32) AS crc32_hex,
       captured_at, captured_by_gs
FROM virtual_stash.page_history
WHERE account = 'example_acct'
  AND char_name = 'example_char'
  AND mode_scope = 'sc_lad_lod'
  AND page_no = 2
ORDER BY history_id DESC
LIMIT 10;
```

选定目标 `history_id`（例如 `12345`）后，在单事务中恢复至 `pages` 并**递增 `owners.owner_version`**（确保在线旧会话若意外并发提交会触发 `CAS_CONFLICT` 围栏）：

```sql
BEGIN;
WITH snap AS (
    SELECT account, char_name, mode_scope, page_no, payload, payload_crc32, item_count
    FROM virtual_stash.page_history
    WHERE history_id = 12345
),
upsert_owner AS (
    INSERT INTO virtual_stash.owners (account, char_name, mode_scope, owner_version, updated_at)
    SELECT account, char_name, mode_scope, 1, now() FROM snap
    ON CONFLICT (account, char_name, mode_scope)
    DO UPDATE SET owner_version = virtual_stash.owners.owner_version + 1, updated_at = now()
    RETURNING account, char_name, mode_scope
)
INSERT INTO virtual_stash.pages (
    account, char_name, mode_scope, page_no,
    payload, payload_crc32, item_count, page_version, updated_at, updated_by_gs
)
SELECT s.account, s.char_name, s.mode_scope, s.page_no,
       s.payload, s.payload_crc32, s.item_count, 1, now(), 'admin_restore'
FROM snap s
JOIN upsert_owner u USING (account, char_name, mode_scope)
ON CONFLICT (account, char_name, mode_scope, page_no)
DO UPDATE SET
    payload = EXCLUDED.payload,
    payload_crc32 = EXCLUDED.payload_crc32,
    item_count = EXCLUDED.item_count,
    page_version = virtual_stash.pages.page_version + 1,
    updated_at = now(),
    updated_by_gs = 'admin_restore';
COMMIT;
```

### 4. 查看硬核阵亡只读归档（`hc_archive`）

```sql
SELECT archive_id, account, char_name, mode_scope, page_no, owner_version,
       item_count, octet_length(payload) AS payload_bytes,
       to_hex(payload_crc32) AS crc32_hex, archived_at, archived_by_gs
FROM virtual_stash.hc_archive
WHERE account = 'example_acct'
  AND char_name = 'hc_hero'
ORDER BY archived_at DESC, page_no ASC;
```

---

## 九、排障命令与审计日志说明

### 1. 常用排障命令

```bash
# 检查 Sidecar 健康状态与运行日志
docker inspect --format='{{.State.Health.Status}}' virtual-stash-sidecar
docker logs --tail 100 virtual-stash-sidecar

# 在游戏服容器内验证 Sidecar 内网连通性（无需公网暴露）
docker exec virtual-stash-sidecar /sidecar --healthcheck

# 查看游戏服双节点结构化审计日志
tail -n 100 /home/cfwd2/d2mods/mods/virtual_stash.log
tail -n 100 /home/cfwd2/d2mods/mods2/virtual_stash.log

# 快速筛选防刷与故障关键事件
grep -E "CAS_CONFLICT|ENVELOPE_CORRUPT|DESER_ROLLBACK|SIDECAR_ERR|HC_ARCHIVED|BLOCKED_UNIQUE_ITEM|HOOK_FAIL" \
  /home/cfwd2/d2mods/mods/virtual_stash.log /home/cfwd2/d2mods/mods2/virtual_stash.log
```

### 2. 结构化审计日志事件说明

日志写入 `OutputDebugStringA` 与 `Z:\mods\virtual_stash.log`，单行格式：
```text
[virtual_stash] ts=<ms> level=<INFO|WARN|ERR> event=<EVENT> gs=<id> acct=<acct> char=<char> scope=<scope> from=<p1> to=<p2> owner_ver=<v> detail=<msg>
```

| 事件名 | 级别 | 含义与处置建议 |
| :--- | :--- | :--- |
| `STARTUP_CFG` | `INFO` | 启动冻结配置摘要（自动隐藏 `auth_token`，仅打印 `token_set=0/1`） |
| `HOOK_OK` / `HOOK_FAIL` | `INFO` / `ERR` | 14 处 1.14d Hook 安装状态；若出现 `HOOK_FAIL` 检查 `Game.exe` 版本或其它插件冲突 |
| `SIDECAR_ERR` | `WARN` / `ERR` | Sidecar 不可达、超时或鉴权失败（触发 Fail-Closed 保护）；检查 `virtual-stash-sidecar` 状态与 `auth_token` |
| `CAS_CONFLICT` | `WARN` | **重点防刷信号**：角色 `owner_version` 发生跨节点并发冲突，本次切页/写回已拒绝 |
| `ENVELOPE_CORRUPT` | `ERR` | 目标页 `D2VS` 包膜头、CRC32 或 `"JM"` 帧校验失败（拒绝卸载当前页）；可由 `page_history` 恢复 |
| `DESER_ROLLBACK` | `ERR` | Phase 2 内存反序列化失败并已自动回滚至离开页快照；检查该页 `payload` 并核对 `page_history` |
| `HC_ARCHIVED` | `INFO` | 硬核角色阵亡瞬间已原子归档至 `hc_archive`（`detail` 附带 `archive_id=<uuid>`） |
| `BLOCKED_UNIQUE_ITEM` | `WARN` | 拦截 `carry1` 唯一护身符、赫拉迪克方块或任务物品进入**扩展页** |

### 3. 本地构建与测试命令

```bash
# 1. Zig 插件单元测试与 ReleaseSafe 32-bit x86 DLL 构建
cd virtual_stash
zig build test --summary all
zig build -Doptimize=ReleaseSafe

# 2. Go Sidecar 单元测试与 Zig↔Go 协议互通回归测试
cd sidecar
go test -v ./...

# 3. 可选：启用真实 PostgreSQL 集成测试
VS_TEST_DATABASE_URL="postgres://user:pass@127.0.0.1:5432/d2test?sslmode=disable" go test -v ./internal/store/...
```

---

## 十、13 项联机防刷验收清单

上线或升级前，请在真实 1.14d 多节点集群环境中逐项核验以下 13 项用例：

| # | 验收类别 | 验收用例 | 通过标准 |
| :-: | :--- | :--- | :--- |
| 1 | **无损序列化** | 在第 2 页存入：6 孔镶满珠宝/符文的装备、符文之语（精神/谜团）、无形自回泰坦、带安雅刻名装备、未辨识打孔装备、残量投掷物，切页再切回、退房重进 | 全部属性、孔内镶嵌物、符文之语特效、无形、刻名、耐久、数量、`(x, y)` 坐标 100% 原样无损 |
| 2 | **零补丁客户端稳定** | 鼠标悬停在**翻页令牌**或普通装备 Tooltip 上连续快速切页 50 次；空页↔满 46 件页来回切换 | 客户端零闪烁、零悬停崩溃、零物品隐身、零网格错位 |
| 3 | **光标持物跨页搬运** | 鼠标从第 1 页抓起 2×4 大装备，直接点 `(5, 7)` 下一页令牌切到第 2 页再放下；反方向从第 2 页抓起切回第 1 页 | 装备全程稳留光标、无吞装无复制、目标页正常放下 |
| 4 | **翻页令牌防逃逸** | 尝试左键抓令牌、右键用令牌、光标带物交换令牌、在令牌格放物、或伪造 C2S `0x33` 售卖令牌 | 令牌永不离开固定格位、永不进入背包/光标/地面/NPC 货架 |
| 5 | **老角色占格兼容** | 预先用原版把第 1 页 `(4, 7)`、`(5, 7)` 放满装备再启用插件开箱；移走装备后重开箱 | 首次开箱原装备丝毫未动、收到 `.p` 翻页提示；腾空重开箱令牌自动出现 |
| 6 | **纯指令模式切换** | 设置 `enable_tokens = 0` 重启后，向 `(4, 7)`、`(5, 7)` 存放装备并用 `.p 2`/`.p+`/`.p-`/`.p` 翻页 | 满 48 格可用、指令静默无公屏广播、消息不显示物品数量 |
| 7 | **唯一品与非资料片边界** | 尝试把毁灭/火炬/基德/赫拉迪克方块/任务品放入第 2 页；用经典版角色进房开箱与输 `.p 2` | 唯一品/方块/任务品被红字拦截禁入**扩展页**；经典版房间完全旁路无令牌无崩溃 |
| 8 | **20 秒自动存盘零污染** | 停留在第 3 页打开箱子保持 40 秒（跨越 2 次 20 秒 `autosave.zig`），随后停用插件重命名 `.dll.disable` 重进 | 40 秒期间零界面闪烁；停用后第 1 页**基础页**原版装备 100% 完整且零令牌残留；重新启用插件后第 3 页完整回归 |
| 9 | **交易静默回切** | 在第 3 页存装备后关箱，直接与同房另一玩家交易完成或交易中途掉线 | 交易顺畅无打断、原版 `.d2s` 零污染、第 3 页装备完好 |
| 10 | **多容器切服强一致** | 在节点 `gs1` 第 2 页放入符文，立刻退房秒进节点 `gs2` 开箱查看第 2 页；重复 20 轮快切 | 100% 读到最新第 2 页，零回档、零丢装、零复制 |
| 11 | **硬核阵亡即时归档** | 硬核角色在第 2 页存装备后野外阵亡；随后选人界面删号并重建同名硬核角色进房开箱 | 阵亡瞬间 `hc_archive` 留档且 `owners`/`pages` 清空；同名新硬核角色第 2 页 100% 为空 |
| 12 | **故障 Fail-Closed** | 运行期暂停 Sidecar 容器，玩家尝试翻页；随后恢复 Sidecar | 暂停期间 ≤ 2 秒内红字提示拒绝翻页、游戏服主线程不卡死、当前页装备完好；恢复后自动重连正常使用 |
| 13 | **多插件共存** | 与仓库现有全部插件同时挂载，依次验证方块合成（`cube_enhance`）、符文回收（`rune_exchange`）、进房公告（`announcement`）、拉苏克打孔（`larzuk_socket`）与本插件翻页 | 全部插件互不干扰、零崩溃 |
