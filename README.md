# D2 Dedicated Server Mods (1.14d)

本仓库用于存放暗黑破坏神 II（Diablo II）1.14d 服务端（基于 [d2-dedicated-server](https://github.com/jaenster/d2-dedicated-server)，Wine / Linux / Docker 容器集群部署）的全部纯服务端特色功能插件（Feature DLLs）的源码、发布产物与技术文档。

> **核心原则**：纯服务端实现、客户端零补丁、原生服务端源码零侵入、各插件高内聚独立热插拔。

---

## 特色插件列表

| 插件名称 | 功能简要说明 |
| :--- | :--- |
| [**Server Announcement**](announcement/) | **服务端系统公告**：<br>• **进服/建房推送**：玩家进服或创建新房间时，自动发送多条欢迎与规则提示；<br>• **房内定时广播**：支持按时间间隔向全房发送公告，可选顺序轮播、随机或全量推送；<br>• **自定义颜色与双语**：支持多种文字颜色，兼容中英文客户端，修改配置即时生效。 |
| [**Anya Portal**](anya_portal/) | **安雅红门永久保留**：<br>• **踩小站红门不关闭**：普通、噩梦、地狱三难度下，**房主**完成**背叛的哈洛加斯**并激活**痛苦之厅小站**后，新建房间依然在安雅身旁生成**安雅红门**；<br>• **无损兼容老角色与即插即用**：保留**冰之囚牢**前置条件与**房主**判定语义，不改动存档小站（老角色自动恢复红门且小站照常可用），零 INI、零日志、零运行时开销。 |
| [**Baal Waves / Abyss Raid**](baal_waves/) | **巴尔王座与深渊挑战**：<br>• **常规多倍刷怪**：支持将毁灭王座巴尔五小队（含小怪）及最终巴尔数量成倍增加，怪物自动散开避免重叠卡死；<br>• **深渊团本模式**：支持献祭指定物品召唤高难度深渊 5 波自定义首领与超级巴尔，拥有专属血量/伤害、光环、词缀、阶段掉落与全房公告；<br>• **地狱限定与热更新**：默认仅在地狱难度生效，支持自由切换模式，修改配置即时生效。 |
| [**Cmdline Fix**](cmdline_fix/) | **多插件启动支持**：<br>• **解除启动限制**：解除原版服务端启动命令长度限制，支持同时挂载大量插件而不触发启动崩溃；<br>• **即插即用**：无需任何配置或额外文件，放入即生效。 |
| [**Cow Portal Repeatable**](cow_portal/) | **无限开启秘密奶牛关**：<br>• **击杀牛王照样开门**：全角色在普通、噩梦、地狱三难度下，击杀牛王后仍可无限次开启奶牛关红门（老角色存档也会自动解除限制）；<br>• **原汁原味、即插即用**：保留原版通关后在罗格营地开门的规则与牛王正常掉落，无需任何配置。 |
| [**Cube Enhance**](cube_enhance/) | **赫拉迪克方块综合增强**：<br>• **暗金装备重洗**：重洗暗金装备属性数值，保持无形状态与个性化刻字，已打孔和镶嵌的宝石/符文安全保留；<br>• **单属性提满**：使用指定材料（默认暗金 + 已辨识乔丹之石 + 溶解药剂）可将装备随机一项未满属性或防具基础防御直接拉满；<br>• **四阶灵气附魔**：为装备随机附加四阶灵气，游戏内直接显示蓝色属性，失败不扣符文；<br>• **无形防具打孔防翻倍 (Ebug)**：还原经典 Ebug 玩法，方块给无形防具打孔后可获得 1.5 倍防御加成。 |
| [**Infinite Ammo**](infinite_ammo/) | **弹药与投掷物无限数量**：<br>• **远程与技能零消耗**：箭矢、弩箭、标枪、飞刀、飞斧与投掷药水在数量 ≥ 1 时，远程攻击及多重箭、扫射、闪电之怒、双投、穿刺等技能均不扣除数量；<br>• **免疫近战隐性消耗**：投掷武器（含无形装备）用于近战攻击时不再扣减隐性耐久或折算消耗数量，同时保留普通武器/防具耐久及回城书/辨识书/钥匙原版消耗；<br>• **即插即用、客户端零不同步**：零 INI、零日志、全难度生效，保留 `0x3E` 属性同步与自然回复机制，数量为 0 的破损老武器不复活。 |
| [**Larzuk Infinite Socket**](larzuk_socket/) | **拉苏克无限打孔**：<br>• **地狱难度无限打孔**：击杀地狱难度督军山克后，拉苏克的打孔菜单永久可用（老角色进服自动恢复资格），普通和噩梦难度维持原版一次性规则；<br>• **安全退回、即插即用**：延续原版孔数规则且不收取额外费用，不符合要求的装备会安全退回背包，无需任何配置。 |
| [**Mana Burn Bugfix**](mana_burn_fix/) | **法力燃烧 Bug 修复**：<br>• **修复秒空蓝 Bug**：彻底修复原版怪物“法力燃烧”词缀伤害异常暴涨 256 倍导致一击空蓝的恶性 Bug，还原暴雪正常的吸蓝数值；<br>• **即插即用**：无需任何配置，放入即生效，无额外性能负担。 |
| [**MF Bonus**](mf_bonus/) | **全局寻宝值加成**：<br>• **掉落结算层叠加**：全职业、全等级、全难度统一为存在有效**归属玩家**（玩家自身、雇佣兵或召唤物）的掉落叠加一次可配置的**原始寻宝值**，由原版递减公式自动换算**有效寻宝值**；<br>• **启动只读与零存档污染**：启动期一次性冻结 `mf_bonus.ini`（缺失时 Fail-Closed 默认 `BonusMF=0`），运行期零锁、零文件 I/O、零存档接触，客户端零补丁。 |
| [**Mosaic Runeword**](mosaic/) | **马赛克（Mosaic）符文之语**：<br>• **D2R 2.6 正式版复刻**：在内存中复用原版**休眠符文之语槽位**（默认 `Runeword140`，`wStringId=3995` 空白顶行 + 自动刻名 `Mosaic`），支持 3 孔刺客爪 `Mal + Gul + Amn` 全模式合成全部 9 条常规词条；<br>• **聚气保持与独立命中冷却**：全 5 种刺客终结技命中触发**聚气保持**（单爪 50% / 双持 100%）并全量刷新 15 秒持续时间，可选为 4 种刺客聚气投射物启用**独立命中冷却**；<br>• **可逆安全降级迁移**：支持启动期只读 `mosaic.ini` 与 `DowngradeOnLoad` 安全降级迁移通道，完全静默聊天且战斗热路径零日志。 |
| [**Rune Exchange & Diablo Clone**](rune_exchange/) | **暗金换符文与超级暗黑 (DC) 触发**：<br>• **暗金换高级符文**：全难度任意商人处出售暗金装备，可直接兑换 18#～30#（可配至 33#）高级符文，兑换后装备销毁不可回购、货架即时刷新并发送绿色提示；<br>• **单房间召唤超级暗黑**：地狱难度向任意商人出售 1 枚 33# 符文，100% 触发当前房间事件并全房金色提示，野外遇到的第一个特殊固定怪物会变成超级暗黑，必掉毁灭小护身符；<br>• **房间隔离与热更新**：事件仅限当前触发房间生效，修改配置即时生效。 |
| [**Viper Bug Fix**](viper_bug_fix/) | **墓穴毒蛇伤害缺陷修复**：<br>• **后置纯毒素过滤**：拦截投射物伤害计算，针对**毒蛇毒云**（`Id 649`）仅保留原版随难度缩放的毒素伤害并清零异常继承的物理、元素、吸取与命中标志，彻底消除每帧瞬秒 Bug；<br>• **零误伤、即插即用**：**毒蛇标枪**（`Id 648`）直击与其他投射物完全不受影响，零 INI、零日志、客户端零补丁。 |
| [**Virtual Stash**](virtual_stash/) | **虚拟多页储藏箱**：<br>• **客户端零补丁多页扩展**：复用原版 `6×8` 储藏箱视图，为资料片（LoD）角色提供 `1..50` 页个人储藏空间，支持右下角**翻页令牌**（含光标持物跨页搬运与老角色占格避让）及静默 `.p` 聊天指令，也可设 `enable_tokens = 0` 回归满 48 格纯指令模式；<br>• **基础页零污染与防复制优先**：伴生 Go `pgx/v5` 无状态存储 Sidecar + PostgreSQL 独立 Schema 按 4 个**模式隔离域**持久化**扩展页**，所有存盘透明代写纯净**基础页** `.d2s`，内置角色级单调版本号围栏、交易静默回切、`carry1`/任务品禁入与硬核阵亡即时归档。 |

---

## 目录架构一览

```text
d2-server-mods/
├── announcement/     # 全功能系统公告推送插件（进服/创房多条推送、房间周期轮播/随机/全推、自定义颜色、中英双语、热重载）
├── anya_portal/      # 安雅红门永久保留插件（即插即用静默插件，激活痛苦之厅小站并完成背叛的哈洛加斯后仍保留安雅红门）
├── baal_waves/       # 地狱难度巴尔五小队与世界之石大殿增强插件（支持 JSON 深渊团本与常规多倍克隆双模式，径向散开，热重载）
├── cmdline_fix/      # 256 字节命令行断言解除补丁插件（多 DLL 挂载防启动崩溃、零 INI、零日志）
├── cow_portal/       # 无限开启秘密奶牛关插件（即插即用、零 INI、零日志文件，全角色全难度击杀牛王后仍可开门）
├── cube_enhance/     # 赫拉迪克方块综合增强插件（暗金重Roll、暗金单变量提满、四阶灵气附魔、Ebug打孔等）
├── infinite_ammo/    # 弹药与投掷物无限数量即插即用插件（远程/技能与近战隐性消耗双拦截、零 INI、零日志）
├── larzuk_socket/    # 拉苏克打孔任务无限重复插件（即插即用、零 INI、零日志、客户端零补丁）
├── mana_burn_fix/    # 法力燃烧 256 倍秒空蓝 Bug 修复插件（纯服务端微创 NOP 修复、零 INI、零运行时开销）
├── mf_bonus/         # 全局寻宝值加成功能型可配置插件（掉落结算层单点拦截，启动期只读 INI 冻结原始寻宝值）
├── mosaic/           # 马赛克（Mosaic）符文之语插件（休眠槽位复用、聚气保持与 15 秒刷新、独立命中冷却与安全降级迁移）
├── rune_exchange/    # NPC 出售暗金置换符文与超级暗黑破坏神（DC）单房间触发二合一插件
├── viper_bug_fix/    # 墓穴毒蛇伤害缺陷修复插件（即插即用静默插件，毒蛇毒云后置纯毒素过滤、消除异常物理/元素瞬秒）
├── virtual_stash/    # 虚拟多页储藏箱功能型可配置插件（32-bit DLL + Go pgx/v5 Sidecar，基础页零污染、翻页令牌/静默 .p、防复制优先与硬核归档）
├── docs/             # 协作与 Agent 工作流规范文档
├── AGENTS.md         # 仓库开发铁律与 Agent 协作约定
├── GLOSSARY.md       # 领域术语表与统一用语规范
├── 插件开发指南.md     # 1.14d 服务端插件逆向、Hook、热重载与工程骨架规范
└── README.md         # 插件总目录索引与通用构建部署说明
```

---

## 插件通用编译与测试

项目采用 **Zig (`0.16.0`)** 进行交叉编译，生成标准 32 位 Windows PE 动态链接库（x86 DLL）：

### 1. 编译发布版本

```bash
# 进入各插件子目录编译 ReleaseSafe 生产版本：
cd announcement  && zig build -Doptimize=ReleaseSafe
cd anya_portal   && zig build -Doptimize=ReleaseSafe
cd baal_waves    && zig build -Doptimize=ReleaseSafe
cd cmdline_fix   && zig build -Doptimize=ReleaseSafe
cd cow_portal    && zig build -Doptimize=ReleaseSafe
cd cube_enhance  && zig build -Doptimize=ReleaseSafe
cd infinite_ammo && zig build -Doptimize=ReleaseSafe
cd larzuk_socket && zig build -Doptimize=ReleaseSafe
cd mana_burn_fix && zig build -Doptimize=ReleaseSafe
cd mf_bonus      && zig build -Doptimize=ReleaseSafe
cd mosaic        && zig build -Doptimize=ReleaseSafe
cd rune_exchange && zig build -Doptimize=ReleaseSafe
cd viper_bug_fix && zig build -Doptimize=ReleaseSafe
cd virtual_stash && zig build -Doptimize=ReleaseSafe
```

编译产物（`.dll` 与 `.pdb` 调试符号文件）会自动同步输出至各自子目录下的 `bin/` 文件夹中。

### 2. 运行单元测试与回归测试

以下包含核心逻辑、补丁校验与数值算法的插件提供原生 Zig 自动化测试套件：

```bash
cd anya_portal   && zig build test
cd cmdline_fix   && zig build test
cd cow_portal    && zig build test
cd cube_enhance  && zig build test
cd infinite_ammo && zig build test
cd larzuk_socket && zig build test
cd mf_bonus      && zig build test
cd mosaic        && zig build test
cd rune_exchange && zig build test
cd viper_bug_fix && zig build test
cd virtual_stash && zig build test
cd virtual_stash/sidecar && go test ./...
```

---

## 插件通用部署说明

1. **宿主机与容器挂载对应关系**：
   - 宿主机目录：`/home/cfwd2/d2mods/`（多节点集群部署时需同步更新 `mods/` 与 `mods2/`，**不要同步 `.log` 文件**）
   - Docker 游戏服务端容器内路径：`/mods/`
   - 驱动器映射（Wine 环境）：`Z:\mods\`

2. **快速部署命令**：
   ```bash
   # 将目标插件 bin/ 目录下的 .dll 及配置文件（.ini / .json，anya_portal / cmdline_fix / cow_portal / infinite_ammo / larzuk_socket / mana_burn_fix / viper_bug_fix 无需配置文件）
   # 拷贝至服务器对应 mods 目录后，重启对应游戏服 Docker 容器以载入新 DLL：
   docker restart <d2gs_container>
   ```
   - 仅修改支持热重载的 `.ini` / `.json` 配置时，无需重启容器即可生效。
   - 需临时停用某个无开关插件（如 `anya_portal.dll`、`cmdline_fix.dll`、`cow_portal.dll`、`infinite_ammo.dll`、`larzuk_socket.dll`、`mana_burn_fix.dll`、`viper_bug_fix.dll`）时，可将其重命名为 `*.dll.disable` 并重启容器。

3. **本地自动化部署脚本（位于上级工作区 `../temp/`，不纳入本仓库）**：
   - `../temp/deploy_cube_enhance.py`：一键部署 Cube Enhance
   - `../temp/deploy_mod.py`：通用插件部署与热更新脚本（支持 SFTP 上传与 Pod 滚动重启）

---

## 各插件独立技术文档与规范索引

### 通用开发与协作规范
- [暗黑破坏神 II 1.14d 服务端特色功能插件开发指南](插件开发指南.md)
- [仓库开发铁律与 Agent 协作约定 (AGENTS.md)](AGENTS.md)
- [领域术语表与统一用语规范 (GLOSSARY.md)](GLOSSARY.md)

### 各插件详细技术文档
详细技术原理、内存地址偏移、Hook 机制、配置表、加权/随机算法数学模型与源码说明，请查阅各插件目录文档：
- [Server Announcement 详细技术文档与使用指南](announcement/README.md)
- [Anya Portal 安雅红门永久保留技术文档](anya_portal/README.md)
- [Baal Waves 巴尔五小队及世界之石大殿增强技术文档](baal_waves/README.md)
- [Cmdline Fix 命令行 256 字节限制补丁技术文档](cmdline_fix/README.md)
- [Cow Portal Repeatable 无限开启秘密奶牛关详细技术文档](cow_portal/README.md)
- [Cube Enhance 详细技术文档](cube_enhance/README.md)
- [Infinite Ammo 弹药与投掷物无限数量技术文档](infinite_ammo/README.md)
- [Larzuk Infinite Socket 拉苏克无限打孔详细技术文档](larzuk_socket/README.md)
- [Mana Burn Bugfix 服务端法力燃烧修复技术文档](mana_burn_fix/README.md)
- [MF Bonus 全局寻宝值加成技术文档](mf_bonus/README.md)
- [Mosaic 马赛克符文之语技术文档](mosaic/README.md)
- [Rune Exchange & Diablo Clone 详细技术文档](rune_exchange/README.md)
- [Viper Bug Fix 墓穴毒蛇伤害缺陷修复技术文档](viper_bug_fix/README.md)
- [Virtual Stash 虚拟多页储藏箱技术文档与运维手册](virtual_stash/README.md)
