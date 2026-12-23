# D2 Dedicated Server Mods (1.14d)

本仓库用于存放暗黑破坏神 II（Diablo II）1.14d 服务端（基于 [d2-dedicated-server](https://github.com/jaenster/d2-dedicated-server)，Wine / Linux / Kubernetes 容器集群部署）的全部纯服务端特色功能插件（Feature DLLs）的源码、发布产物与技术文档。

> **核心原则**：纯服务端实现、客户端零补丁、原生服务端源码零侵入、各插件高内聚独立热插拔。

---

## 目录架构一览

```text
d2-server-mods/
├── announcement/     # 全功能系统公告推送插件（进服/创房多条推送、房间周期轮播/随机/全推、自定义颜色、中英双语、热重载）
├── baal_waves/       # 地狱难度巴尔五小队与世界之石大殿增强插件（支持 JSON 深渊团本与常规多倍克隆双模式，径向散开，热重载）
├── cmdline_fix/      # 256 字节命令行断言解除补丁插件（多 DLL 挂载防启动崩溃、零 INI、零日志）
├── cow_portal/       # 无限开启秘密奶牛关插件（即插即用、零 INI、零日志文件，全角色全难度击杀牛王后仍可开门）
├── cube_enhance/     # 赫拉迪克方块综合增强插件（暗金重Roll、暗金单变量提满、四阶灵气附魔、Ebug打孔等）
├── larzuk_socket/    # 拉苏克打孔任务无限重复插件（即插即用、零 INI、零日志、客户端零补丁）
├── mana_burn_fix/    # 法力燃烧 256 倍秒空蓝 Bug 修复插件（纯服务端微创 NOP 修复、零 INI、零运行时开销）
├── rune_exchange/    # NPC 出售暗金置换符文与超级暗黑破坏神（DC）单房间触发二合一插件
├── docs/             # 协作与 Agent 工作流规范文档
├── AGENTS.md         # 仓库开发铁律与 Agent 协作约定
├── 插件开发指南.md     # 1.14d 服务端插件逆向、Hook、热重载与工程骨架规范
└── README.md         # 插件总目录索引与通用构建部署说明
```

---

## 已发布的特色功能插件列表

| 插件名称 | 插件目录 | 核心产物文件 | 功能简要说明 |
| :--- | :--- | :--- | :--- |
| **Server Announcement** | [announcement/](announcement/) | `bin/announcement.dll`<br>`bin/announcement.ini` | **全功能服务端公告广播插件**：<br>1. **进服/创房专属公告推送**：玩家进入房间或创建新房间时，定向推送若干条欢迎与规则公告（最多 10 条）；<br>2. **房间生命周期定时广播**：按设定的时间间隔（如每 5 分钟）向全房广播，支持**轮播 (Round-Robin)、伪随机 (Random)、全推 (All)** 三种播放模式；<br>3. **丰富自定义文字颜色**：支持友好英文名称（`gold`, `green`, `orange`, `yellow`, `red`, `blue`, `white`, `purple` 等）与数字色号（0~11）；<br>4. **中英文双语支持**：Packet 0x26 原版系统聊天协议无缝兼容中文版客户端与英文客户端；<br>5. **毫秒级热重载与客户端零补丁**：修改 INI 即时生效，客户端完全无需安装补丁。 |
| **Baal Waves / Abyss Raid** | [baal_waves/](baal_waves/) | `bin/baal_waves.dll`<br>`bin/baal_waves.json`<br>`bin/baal_waves.ini` | **毁灭王座巴尔五小队及世界之石大殿巴尔增强插件**：<br>1. **深渊团本模式（JSON 驱动）**：支持通过 `baal_waves.json` 配置献祭信物触发深渊 5 波自定义首领（独立血量/伤害倍率、光环、词缀、阶段掉落与全房公告）以及世界之石大殿超级巴尔；<br>2. **常规多倍克隆模式**：支持毁灭王座五小队 BOSS 与小怪完整倍增（含第 2 波骷髅法师群）及世界之石大殿最终巴尔（`baalcrab`）数量独立配置；<br>3. **地狱难度门禁与径向散开**：默认仅地狱难度生效，内置径向对称坐标散开算法避免多 BOSS 重叠卡模；<br>4. **双向 Call-Site Hook 与零冲突**：王座（`0x0054E67E`）与大殿（`0x0054E761`）高内聚拦截，与 DC 等插件零冲突，支持配置文件热重载。 |
| **Cmdline Fix** | [cmdline_fix/](cmdline_fix/) | `bin/cmdline_fix.dll` | **命令行 256 字节限制解除插件**：<br>1. **解除启动断言**：将 `0x00405755` 处 `7C 1F` 幂等改写为 `EB 1F`，支持 `--loaddll` 挂载多个插件；<br>2. **即插即用**：零 INI、零日志、带原字节校验与零运行时开销。 |
| **Cow Portal Repeatable** | [cow_portal/](cow_portal/) | `bin/cow_portal.dll` | **无限开启秘密奶牛关插件（即插即用、零 INI、零日志文件）**：<br>1. **击杀牛王后无限开启红门**：全角色普通/噩梦/地狱三难度永久解除击杀母牛之王后无法开启红门的惩罚；<br>2. **三位一体安全机制**：核心开门校验放行 + 历史老角色存档标记自动清理 + 牛王死亡写标阻断，保留原版通关/单局/罗格营地校验与牛王正常掉落，客户端零补丁。 |
| **Cube Enhance** | [cube_enhance/](cube_enhance/) | `bin/cube_enhance.dll`<br>`bin/cube_enhance.ini` | **赫拉迪克方块综合增强引擎插件**：链式双向汇编 Trampoline 包装 Hook 0x4F，避免多插件冲突。已完整集成：<br>1. **暗金装备全变量重 Roll**（保持 ilvl/个性化/无形，天然孔数重抽，打孔及镶嵌物原子回滚安全保留）；<br>2. **暗金装备单变量最大化**（默认暗金 + 已辨识 SOJ + 溶解药剂，随机提满未满词条/升级防具底防，保留镶嵌物与个性化）；<br>3. **装备四阶随机灵气附魔**（原生 Stat 151，客户端免补丁即时显示蓝字，4 阶独立灵气池与权重，失败不扣符文）；<br>4. **无形防具打孔防御增强 (Ebug Socket)**（按房间+玩家隔离后置状态：暴雪原生引擎打孔 + 后置根 StatList 纯白字 1.5 倍防御无缝加成）。 |
| **Larzuk Infinite Socket** | [larzuk_socket/](larzuk_socket/) | `bin/larzuk_socket.dll` | **拉苏克打孔任务无限重复插件**：<br>1. **地狱打孔永久常驻**：击杀地狱督军山克后打孔菜单永久可用（老角色进服自动恢复资格），普通/噩梦保持原版一次性规则；<br>2. **安全退回与即插即用**：原版孔数规则、0 消耗、拒绝装备安全退回背包防城内崩溃、零 INI 零日志。 |
| **Mana Burn Bugfix** | [mana_burn_fix/](mana_burn_fix/) | `bin/mana_burn_fix.dll` | **法力燃烧 256 倍秒空蓝 Bug 纯服务端修复插件 (v1.0.0)**：<br>1. **精准修复原版缺陷**：擦除 `Game.exe` 内存 `0x005A20BF` 与 `0x005A20D7` 处多余的 `shl reg, 8` 指令，彻底消除法力燃烧词缀 256 倍吸蓝溢出；<br>2. **极简零侵入**：无需 INI 配置文件、零运行时性能开销、100% 还原暴雪原版设计（重命名为 `.dll.disable` 即可停用）。 |
| **Rune Exchange & Diablo Clone** | [rune_exchange/](rune_exchange/) | `bin/rune_exchange.dll`<br>`bin/rune_exchange.ini` | **暗金换符文与超级暗黑（DC）二合一交易插件**：统一管理售卖封包 Hook 0x33 与 SuperUnique 怪物生成拦截，杜绝多插件冲突。<br>1. **暗金置换高级符文**：默认置换 18#~30#（可拓展至 33#），支持全难度全幕 NPC，防刷原生不可回购销毁，商店货架即时刷新，绿色系统广播提示，动态加权 PRNG 抽取；<br>2. **超级暗黑破坏神 (DC) 单房间触发**：地狱难度向任意商人售卖 33# 符文（Zod）100% 触发当前房间 DC 事件，全房金色广播 `"Diablo Walks the Earth"`，野外首个 SuperUnique 经典替换为超级暗黑（ID 333），100% 掉落毁灭小护身符（Annihilus），严格单房间隔离与 LRU 状态淘汰；<br>3. **全动态 INI 热重载与链式 Hook 零冲突**。 |

---

## 插件通用编译与测试

项目采用 **Zig (`0.16.0`)** 进行交叉编译，生成标准 32 位 Windows PE 动态链接库（x86 DLL）：

### 1. 编译发布版本

```bash
# 进入各插件子目录编译 ReleaseSafe 生产版本：
cd announcement  && zig build -Doptimize=ReleaseSafe
cd baal_waves    && zig build -Doptimize=ReleaseSafe
cd cmdline_fix   && zig build -Doptimize=ReleaseSafe
cd cow_portal    && zig build -Doptimize=ReleaseSafe
cd cube_enhance  && zig build -Doptimize=ReleaseSafe
cd larzuk_socket && zig build -Doptimize=ReleaseSafe
cd mana_burn_fix && zig build -Doptimize=ReleaseSafe
cd rune_exchange && zig build -Doptimize=ReleaseSafe
```

编译产物（`.dll` 与 `.pdb` 调试符号文件）会自动同步输出至各自子目录下的 `bin/` 文件夹中。

### 2. 运行单元测试与回归测试

以下包含核心逻辑、补丁校验与数值算法的插件提供原生 Zig 自动化测试套件：

```bash
cd cmdline_fix   && zig build test
cd cow_portal    && zig build test
cd cube_enhance  && zig build test
cd larzuk_socket && zig build test
cd rune_exchange && zig build test
```

---

## 插件通用部署说明

1. **宿主机与容器挂载对应关系**：
   - 宿主机目录：`/home/cfwd2/d2mods/`（多节点集群部署时需同步更新 `mods/` 与 `mods2/`，**不要同步 `.log` 文件**）
   - K3s 游戏服务端容器内路径：`/mods/`
   - 驱动器映射（Wine 环境）：`Z:\mods\`

2. **快速部署命令**：
   ```bash
   # 将目标插件 bin/ 目录下的 .dll 及配置文件（.ini / .json，cmdline_fix / cow_portal / larzuk_socket / mana_burn_fix 无需配置文件）
   # 拷贝至服务器对应 mods 目录后，执行优雅滚动重启以载入新 DLL：
   sudo k3s kubectl rollout restart deployment/d2gs-1-14d -n realm
   ```
   - 仅修改支持热重载的 `.ini` / `.json` 配置时，无需重启容器即可生效。
   - 需临时停用某个无开关插件（如 `cmdline_fix.dll`、`cow_portal.dll`、`larzuk_socket.dll`、`mana_burn_fix.dll`）时，可将其重命名为 `*.dll.disable` 并重启容器。

3. **本地自动化部署脚本（位于上级工作区 `../temp/`，不纳入本仓库）**：
   - `../temp/deploy_cube_enhance.py`：一键部署 Cube Enhance
   - `../temp/deploy_mod.py`：通用插件部署与热更新脚本（支持 SFTP 上传与 Pod 滚动重启）

---

## 各插件独立技术文档与规范索引

### 通用开发与协作规范
- [暗黑破坏神 II 1.14d 服务端特色功能插件开发指南](插件开发指南.md)
- [仓库开发铁律与 Agent 协作约定 (AGENTS.md)](AGENTS.md)

### 各插件详细技术文档
详细技术原理、内存地址偏移、Hook 机制、配置表、加权/随机算法数学模型与源码说明，请查阅各插件目录文档：
- [Server Announcement 详细技术文档与使用指南](announcement/README.md)
- [Baal Waves 巴尔五小队及世界之石大殿增强技术文档](baal_waves/README.md)
- [Cmdline Fix 命令行 256 字节限制补丁技术文档](cmdline_fix/README.md)
- [Cow Portal Repeatable 无限开启秘密奶牛关详细技术文档](cow_portal/README.md)
- [Cube Enhance 详细技术文档](cube_enhance/README.md)
- [Larzuk Infinite Socket 拉苏克无限打孔详细技术文档](larzuk_socket/README.md)
- [Mana Burn Bugfix 服务端法力燃烧修复技术文档](mana_burn_fix/README.md)
- [Rune Exchange & Diablo Clone 详细技术文档](rune_exchange/README.md)
