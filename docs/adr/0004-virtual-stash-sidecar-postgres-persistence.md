---
status: accepted
---

# 虚拟多页储藏箱采用轻量存储 Sidecar + PostgreSQL 独立 Schema 持久化

虽然本仓库插件默认追求单 DLL 独立热插拔，但针对**虚拟多页储藏箱**在 `jaenster/d2-dedicated-server` 多容器 Docker + Wine 集群中的**扩展页**强一致持久化需求，我们决定采用“Go (`pgx/v5`) 轻量存储 Sidecar + 复用集群既有 PostgreSQL（独立 Schema `virtual_stash`）”架构，配合角色级 `owner_version` 乐观锁围栏、按页独立的 `D2VS` 二进制校验包膜，以及 32-bit DLL 通过 `ws2_32.dll` 进行定长二进制帧 TCP 通信（`HELLO` 预共享密钥鉴权 + `500ms`/`1500ms` 严格超时 + Fail-Closed），而不是采用同宿主机共享挂载卷文件锁或直连 Redis 持久化。

## Considered Options

- **同宿主机 Docker 共享挂载卷（独立 `.lock` 哨兵文件 + 非阻塞 `LockFileEx` + 原子替换）**：最贴合单 DLL 零依赖形态，但经 Wine 源码实证，`dwShareMode=0` 跨容器完全失效，阻塞 `LockFileEx` 跨容器会触发 `100ms` 死循环轮询拖死 D2GS 单主线程，底层文件系统不支持锁时会静默降级 `fs_locks=0`；且拓扑被永久锁死在单台 Linux 宿主机本地文件系统，无法跨宿主机集群扩展。
- **复用集群既有 Redis（32-bit DLL 经 `ws2_32.dll` 直连 + Lua CAS）**：无需新增容器且天然支持多机扩展，但上游 `realmd` 的 `charflush` 仅负责将 `.d2s` 刷盘至 PostgreSQL、不会刷写插件自定义 Key；**扩展页**持久性将完全依赖 Redis AOF 或额外自建刷盘器，在运维清空/重建 Redis 缓存时存在整库误清风险。
- **轻量存储 Sidecar + 复用集群 PostgreSQL（已选）**：复用集群已自带的 PostgreSQL 并通过独立 `virtual_stash` Schema 与 `realmd` 原生表零耦合；原生获得 ACID 事务、单次 `COMMIT_SWAP` 1-RTT 跨页原子读写、变更前历史版本表回溯与硬核阵亡原子归档能力，同时彻底绕开 Wine 文件锁陷阱并无缝支持单机与多机集群。

## Consequences

- 部署**虚拟多页储藏箱**插件时，除向各 `d2gs` 容器投放 DLL 与配置外，需在 `compose.yaml` 中伴随启动 1 个无状态 Sidecar 容器（仅监听 Docker 内部私有网络，不暴露公网端口）并在 PostgreSQL 中授予其 `virtual_stash` Schema 权限。
- 32-bit Wine 插件端通过 `ws2_32.dll` 通信时，必须严格遵守临界区串行化完整 `send + recv`、`500ms` 非阻塞 `connect`、`1500ms` 读写超时、异常断连即弃与 Fail-Closed 降级纪律，防止存储抖动拖垮 D2GS 单主线程。
- 插件 DLL 维持纯 Zig 0.16.0 构建，Sidecar 位于插件子目录 `sidecar/` 下并通过 Go + Docker 多阶段构建产出静态镜像，引入了独立于 DLL 的镜像构建步骤，以换取成熟的 PostgreSQL `SCRAM-SHA-256` 认证、连接池与长期低维护成本。
