# D2 Dedicated Server - Release 发布目录

本目录用于存放所有开发完成的暗黑破坏神 II 1.14d 服务端特色功能插件（Feature DLLs）的发布产物、源码与技术文档。

---

## 目录架构一览

```
release/
├── Cube_Enhance/    # 赫拉迪克方块综合增强插件（暗金重Roll、四阶灵气附魔、Ebug打孔等）
├── ladder_items/    # 天梯专属物品与符文之语解锁插件（23个符文之语、方块升级、暗金掉落）
├── rune_exchange/   # NPC 出售暗金置换符文与超级暗黑破坏神（DC）单房间触发二合一插件
├── paged_stash/     # 纯服务端 20 页虚拟储藏箱插件（符文之语/插槽完整支持、20s高频存盘脱耦、无损平移）
├── baal_waves/      # 地狱难度巴尔五小队与世界之石大殿巴尔数量倍增插件（完整克隆五波BOSS/小怪与大殿多巴尔，径向散开，INI可调）
├── larzuk_socket/   # 拉苏克打孔任务无限重复插件（客户端零补丁、原版打孔规则常驻）
├── cow_portal/      # 无限开启秘密奶牛关插件（击杀牛王后方块仍可开门，三难度支持，历史标记清理与阻断）
├── announcement/    # 全功能系统公告推送插件（进服/创房多条推送、房间周期轮播/随机/全推、自定义颜色、中英双语、热重载）
└── README.md        # 插件总目录索引与通用部署规范
```

---

## 已发布的特色功能插件列表

| 插件名称 | 插件目录 | 核心产物文件 | 功能简要说明 |
| :--- | :--- | :--- | :--- |
| **Server Announcement** | [announcement/](announcement/) | `bin/announcement.dll`<br>`bin/announcement.ini` | **全功能服务端公告广播插件**：<br>1. **进服/创房专属公告推送**：玩家进入房间或创建新房间时，定向推送若干条欢迎与规则公告（最多 10 条）；<br>2. **房间生命周期定时广播**：按设定的时间间隔（如每 5 分钟）向全房广播，支持**轮播 (Round-Robin)、伪随机 (Random)、全推 (All)** 三种播放模式；<br>3. **丰富自定义文字颜色**：支持友好英文名称（`gold`, `green`, `orange`, `yellow`, `red`, `blue`, `white`, `purple` 等）与数字色号（0~11）；<br>4. **中英文双语支持**：Packet 0x26 原版系统聊天协议无缝兼容中文版客户端与英文客户端；<br>5. **毫秒级热重载与客户端零补丁**：修改 INI 即时生效，客户端完全无需安装补丁。 |
| **Cow Portal Repeatable** | [cow_portal/](cow_portal/) | `bin/cow_portal.dll`<br>`bin/cow_portal.ini` | **无限开启秘密奶牛关插件**：<br>1. **击杀牛王后无限开启红门**：彻底解除原版击杀母牛之王后无法开启红门的永久惩罚，罗格营地方块合成维特之脚+回城书永久有效；<br>2. **三难度全覆盖**：普通/噩梦/地狱三难度全部生效，支持 INI 难度模式控制；<br>3. **三位一体安全机制**：核心开门校验放行 + 历史老角色存档标记自动清理 + 牛王死亡写标阻断，零客户端补丁，保留牛王正常掉落。 |
| **Larzuk Infinite Socket** | [larzuk_socket/](larzuk_socket/) | `bin/larzuk_socket.dll`<br>`bin/larzuk_socket.ini` | **拉苏克打孔任务无限重复插件**：<br>1. **地狱打孔永久常驻**：击杀山克后打孔菜单永久可用；<br>2. **原版机制保留**：原版孔数规则、0消耗、安全放掉落崩溃保护。 |
| **Cube Enhance** | [Cube_Enhance/](Cube_Enhance/) | `bin/Cube_Enhance.dll`<br>`bin/Cube_Enhance.ini` | **赫拉迪克方块综合增强引擎插件**：双向汇编 Trampoline 包装 Hook 0x4F，避免多插件冲突。已完整集成：<br>1. **暗金装备全变量重 Roll**（保持 ilvl/个性化/无形，天然孔数重抽，打孔及镶嵌物安全保留）<br>2. **装备四阶随机灵气附魔**（原生 Stat 151，客户端免补丁即时显示蓝字，4 阶独立灵气池与权重）<br>3. **无形防具打孔防御增强 (Ebug Socket)**（优雅后置架构：暴雪原生引擎真实打孔消耗与孔数约束 + 后置根 StatList 纯白字 1.5 倍防御无缝加成） |
| **Ladder Items** | [ladder_items/](ladder_items/) | `bin/ladder_items.dll`<br>`bin/ladder_items.ini` | **纯服务端非天梯全面解锁**：<br>1. **全部 23 个天梯专属符文之语**（精神、眼光、无限、刚毅、悔恨等）<br>2. **天梯专属方块公式**（高阶符文合成、底材升级）<br>3. **天梯专属暗金装备掉落**（格利风之眼、死亡深度、泰瑞尔等）<br>延迟内存安全覆写，零时序冲突 |
| **Rune Exchange & Diablo Clone** | [rune_exchange/](rune_exchange/) | `bin/rune_exchange.dll`<br>`bin/rune_exchange.ini` | **暗金换符文与超级暗黑（DC）二合一交易插件**：统一管理售卖封包 Hook 0x33 与 SuperUnique 怪物生成拦截，杜绝多插件冲突。<br>1. **暗金置换高级符文**：默认置换 18#~30#（可拓展至 33#），支持全难度全幕 NPC，防刷原生不可回购销毁，商店货架即时刷新，绿色系统广播提示，动态加权 PRNG 抽取；<br>2. **超级暗黑破坏神 (DC) 单房间触发**：地狱难度向任意商人售卖 33# 符文（Zod）100% 触发当前房间 DC 事件，全房金色广播 `"Diablo Walks the Earth"`，野外首个 SuperUnique 经典替换为超级暗黑（ID 333），100% 掉落毁灭小护身符（Annihilus），严格单房间隔离与 LRU 状态淘汰；<br>3. **全动态 INI 热重载与链式 Hook 零冲突**。 |
| **Paged Stash** | [paged_stash/](paged_stash/) | `bin/paged_stash.dll`<br>`bin/paged_stash.ini` | **纯服务端 20 页虚拟翻页储藏箱**：<br>1. **双模快捷翻页**：支持聊天框快捷指令（`.page <N>`、`.p+`、`.p-`、`.stash`），支持大仓库常驻回城/辨识卷轴硬件按键点击翻页；<br>2. **符文之语与孔内镶嵌物原生支持**：官方二进制码流级联反序列化，完美支持“精神”剑、“韵律”盾等符文之语与插槽宝石/符文无损跨页存取与属性激活；<br>3. **影子镜像脱耦 20 秒高频存盘**：`onPreSave` 微秒级复位 Page 1，原版 `.d2s` 始终仅锚定第一页主力装备，整理大仓库零回退零抖动；<br>4. **Fail-Safe 未载入防空写与原子落盘**：`.stash.tmp` 配合 `MoveFileExA` 原子替换，数据零损坏；<br>5. **白名单与账号配额体系**：O(1) 内存哈希表秒级匹配，全链路小写规范化。 |
| **Baal Waves Multiplier** | [baal_waves/](baal_waves/) | `bin/baal_waves.dll`<br>`bin/baal_waves.ini` | **毁灭王座巴尔五小队及世界之石大殿巴尔倍增插件 (v1.1.0)**：<br>1. **毁灭王座五小队完整克隆 BOSS 与小怪**：默认 3 倍（可配 1~20 倍），生成 3 个 SuperUnique BOSS（带完整暗金词缀/光环/独立掉落表）与 3 倍小怪（第2波解冻者木乃伊的骷髅法师群同步 3 倍克隆）；<br>2. **世界之石大殿最终巴尔数量可调（新增）**：支持在 Level 132 生成任意数量的最终巴尔（`baalcrab`，默认 1 只，可配 1~20 只），每只巴尔均具备独立 AI、技能与全额独立掉落表；<br>3. **地狱难度门禁与自由微调**：默认 `HellOnly=1` 仅地狱难度生效，五小队支持 1~5 波独立倍数微调，大殿巴尔由 `ChamberBaalCount` 与 `ChamberBaalSpread` 独立控制；<br>4. **多 BOSS 径向对称平滑散开**：内置坐标偏移算法，避免多个 BOSS 或大体型巴尔重叠挤压卡模；<br>5. **双向 Call-Site Hook 与零冲突**：王座（`0x0054E67E`）与大殿（`0x0054E761`）均采用高内聚 Call-Site 拦截，保留原生 Stacks=1 叠加特性，与 DC 等插件零冲突；<br>6. **秒级 INI 热重载与客户端零补丁**：修改 INI 即时生效，客户端完全无需安装补丁。 |

---

## 插件通用编译与构建

项目采用 **Zig (0.16.0)** 进行交叉编译，生成标准 32 位 Windows PE 动态链接库（x86 DLL）：

```bash
# 进入各插件子目录编译 ReleaseSafe 生产版本：
cd release/Cube_Enhance && zig build -Doptimize=ReleaseSafe
cd release/ladder_items && zig build -Doptimize=ReleaseSafe
cd release/rune_exchange && zig build -Doptimize=ReleaseSafe
cd release/paged_stash && zig build -Doptimize=ReleaseSafe
cd release/baal_waves && zig build -Doptimize=ReleaseSafe
cd release/larzuk_socket && zig build -Doptimize=ReleaseSafe
cd release/cow_portal && zig build -Doptimize=ReleaseSafe
cd release/announcement && zig build -Doptimize=ReleaseSafe
```
编译产物（`.dll`、`.pdb` 符号文件）会自动输出至各自子目录下的 `bin/` 文件夹中。

---

## 插件通用部署说明

1. **宿主机与容器挂载对应关系**：
   - 宿主机目录：`/home/cfwd2/d2mods/`
   - K3s 游戏服务端容器内路径：`/mods/`
   - 驱动器映射（Wine 环境）：`Z:\mods\`

2. **快速部署命令**：
   ```bash
   # 将目标插件的 bin 目录下 .dll 和 .ini 拷贝至服务器 /home/cfwd2/d2mods/
   # 并执行优雅滚动重启以载入新 DLL：
   sudo k3s kubectl rollout restart deployment/d2gs-1-14d -n realm
   ```

3. **自动化部署脚本**：
   项目在 `temp/` 目录下配套提供了自动化部署脚本，支持一键 SFTP 上传与 Pod 滚动重启：
   - `temp/deploy_cube_enhance.py`：一键部署 Cube Enhance
   - `temp/deploy_ladder.py`：一键部署 Ladder Items
   - `temp/deploy_paged_stash.py`：一键部署 Paged Stash
   - `temp/deploy_mod.py`：通用插件部署与热更新脚本（支持一键部署 rune_exchange 等）

---

## 各插件独立技术文档索引

详细技术原理、内存地址偏移、Hook 机制、INI 配置表、加权/随机算法数学模型与源码说明，请查阅各个插件目录下的技术文档：
- [Cube Enhance 详细技术文档](Cube_Enhance/README.md)
- [Ladder Items 详细技术文档](ladder_items/README.md)
- [Rune Exchange & Diablo Clone 详细技术文档](rune_exchange/README.md)
- [Paged Stash 详细技术文档与使用指南](paged_stash/README.md)
- [Paged Stash 核心技术踩坑实录与经验备忘录](paged_stash/DEV_PITFALLS_AND_EXPERIENCE.md)
- [Baal Waves 巴尔五小队及世界之石大殿巴尔倍增技术文档](baal_waves/README.md)
- [Larzuk Infinite Socket 拉苏克无限打孔详细技术文档](larzuk_socket/README.md)
- [Cow Portal Repeatable 无限开启秘密奶牛关详细技术文档](cow_portal/README.md)
- [Server Announcement 详细技术文档与使用指南](announcement/README.md)

