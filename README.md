# D2 Dedicated Server - Release 发布目录

本目录用于存放所有开发完成的暗黑破坏神 II 1.14d 服务端特色功能插件（Feature DLLs）的发布产物、源码与技术文档。

---

## 目录架构一览

```
release/
├── Cube_Enhance/    # 赫拉迪克方块综合增强插件（暗金重Roll、四阶灵气附魔、Ebug打孔等）
├── ladder_items/    # 天梯专属物品与符文之语解锁插件（23个符文之语、方块升级、暗金掉落）
├── rune_exchange/   # NPC 出售暗金置换高级符文插件（18#~33# 阶梯置换与全图广播）
└── README.md        # 插件总目录索引与通用部署规范
```

---

## 已发布的特色功能插件列表

| 插件名称 | 插件目录 | 核心产物文件 | 功能简要说明 |
| :--- | :--- | :--- | :--- |
| **Cube Enhance** | [Cube_Enhance/](Cube_Enhance/) | `bin/Cube_Enhance.dll`<br>`bin/Cube_Enhance.ini` | **赫拉迪克方块综合增强引擎插件**：统一事件管道 Hook 0x4F，避免多插件冲突。已完整集成：<br>1. **暗金装备全变量重 Roll**（保持 ilvl/个性化/无形，天然孔数重抽，打孔及镶嵌物安全保留）<br>2. **装备四阶随机灵气附魔**（原生 Stat 151，客户端免补丁即时显示蓝字，4 阶独立灵气池与权重）<br>3. **无形防具打孔防御增强 (Ebug Socket)**（还原经典 1.10~1.13c 无形防具方块打孔 1.5 倍防御加成） |
| **Ladder Items** | [ladder_items/](ladder_items/) | `bin/ladder_items.dll`<br>`bin/ladder_items.ini` | **纯服务端非天梯全面解锁**：<br>1. **全部 23 个天梯专属符文之语**（精神、眼光、无限、刚毅、悔恨等）<br>2. **天梯专属方块公式**（高阶符文合成、底材升级）<br>3. **天梯专属暗金装备掉落**（格利风之眼、死亡深度、泰瑞尔等）<br>延迟内存安全覆写，零时序冲突 |
| **Rune Exchange** | [rune_exchange/](rune_exchange/) | `bin/rune_exchange.dll`<br>`bin/rune_exchange.ini` | **NPC 出售暗金装备置换高级符文**：<br>1. 默认置换 18#~30#（可拓展至 33#），支持全难度全幕 NPC<br>2. 防刷不可回购，商店货架即时刷新，绿色系统广播提示，全动态 INI 热重载 |

---

## 插件通用编译与构建

项目采用 **Zig (0.16.0)** 进行交叉编译，生成标准 32 位 Windows PE 动态链接库（x86 DLL）：

```bash
# 进入各插件子目录编译 ReleaseSafe 生产版本：
cd release/Cube_Enhance && zig build -Doptimize=ReleaseSafe
cd release/ladder_items && zig build -Doptimize=ReleaseSafe
cd release/rune_exchange && zig build -Doptimize=ReleaseSafe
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
   - `temp/deploy_mod.py`：通用插件部署与热更新脚本

---

## 各插件独立技术文档索引

详细技术原理、内存地址偏移、Hook 机制、INI 配置表、加权/随机算法数学模型与源码说明，请查阅各个插件目录下的技术文档：
- [Cube Enhance 详细技术文档](Cube_Enhance/README.md)
- [Ladder Items 详细技术文档](ladder_items/README.md)
- [Rune Exchange 详细技术文档](rune_exchange/README.md)
