# Ladder Items (暗黑破坏神 II 1.14d 天梯物品与符文之语解锁插件)

## 1. 插件概述

`ladder_items` 是专为暗黑破坏神 II 1.14d 服务端（Linux / Wine / Kubernetes 容器环境）定制开发的高稳定性、纯服务端特色功能插件（Feature DLL）。

### 核心功能
- **全套天梯符文之语解锁（23 个专属符文之语）**：
  在非天梯模式（Non-Ladder）下，玩家即可直接制作原版仅限天梯的全部 23 个强力符文之语：
  - **精神 (Spirit)**：Tal + Thul + Ort + Amn (剑/盾)
  - **眼光 (Insight)**：Ral + Tir + Tal + Sol (长柄武器/法杖)
  - **无限 (Infinity)**：Ber + Mal + Ber + Ist (长柄武器)
  - **刚毅 (Fortitude)**：El + Sol + Dol + Lo (武器/盔甲)
  - **悔恨 (Grief)**：Eth + Tir + Lo + Mal + Ral (剑/斧)
  - **信心 (Faith)**：Ohm + Jah + Lem + Eld (远距离武器)
  - **骄傲 (Pride)**：Cham + Sur + Io + Lo (长柄武器)
  - **死神 (Death)**：Hel + El + Vex + Ort + Gul (剑/斧)
  - **毁灭 (Destruction)**：Vex + Lo + Ber + Jah + Ko (长枪/剑)
  - **梦境 (Dream)**：Io + Jah + Pul (头盔/盾牌)
  - **飞龙 (Dragon)**：Sur + Lo + Sol (盔甲/盾牌)
  - **凤凰 (Phoenix)**：Vex + Vex + Lo + Jah (武器/盾牌)
  - **边缘 (Edge)**：Tir + Tal + Amn (远距离武器)
  - **和谐 (Harmony)**：Tir + Ith + Sol + Ko (远距离武器)
  - **冰冻 (Ice)**：Amn + Shael + Jah + Lo (远距离武器)
  - **最后希望 (Last Wish)**：Jah + Mal + Jah + Sur + Jah + Ber (剑/锤/斧)
  - **执法者 (Lawbringer)**：Amn + Lem + Ko (剑/锤/权杖)
  - **誓约 (Oath)**：Shael + Pul + Mal + Lum (剑/斧/钉头槌)
  - **遵从 (Obedience)**：Hel + Ko + Thul + Eth + Fal (长柄武器)
  - **烙印 (Brand)**：Jah + Lo + Mal + Gul (远距离武器)
  - **裂缝 (Rift)**：Hel + Ko + Lem + Gul (长柄/权杖)
  - **愤怒 (Wrath)**：Pul + Lum + Ber + Mal (远距离武器)
- **天梯专属方块公式解锁（Cube Recipes）**：
  完全解除赫拉迪克方块（Horadric Cube）中天梯专属公式的限制：
  - 高阶符文向上合成公式（16#+ 符文合成升级）。
  - 扩展级暗金/亮金防具与武器升级为精英级底材公式。
- **天梯专属暗金装备掉落解锁（Unique Items）**：
  在非天梯游戏中解锁天梯专属暗金装备的掉落权（如格利风之眼 Griffon's Eye、死亡深度 Death's Fathom、盗墓者 Tomb Reaver、青色愤怒 Azurewrath、泰瑞尔的力量 Tyrael's Might、雷神之击 Thunderstroke 等）。
- **零冲突独立设计**：
  不修改服务端源码，不拦截 `CompileTxt`（根除了原版自带 `ladderitems` 偶发崩溃的隐患），与 `Unique_reroll`、`rune_exchange` 等其他特色插件 100% 完美共存。
- **纯服务端实现，完全静默体验**：
  客户端（无论是 1.13c 还是 1.14d）无需安装任何补丁或修改任何 MPQ 文件，无任何干扰性聊天框提示，原汁原味。

---

## 2. 目录结构说明

```
release/
└── ladder_items/
    ├── bin/                           # 预编译产物发布目录（开箱即用）
    │   ├── ladder_items.dll           # 插件动态链接库 (x86 PE)
    │   ├── ladder_items.pdb           # 调试符号文件
    │   └── ladder_items.ini           # 运行时配置文件
    ├── src/                           # 完整源代码目录
    │   ├── main.zig                   # DllMain 入口
    │   ├── ladder.zig                 # 内存表就绪监听、原子化安全覆写与日志
    │   ├── d2engine.zig               # 1.14d 引擎内存地址常量与 Win32 原语
    │   └── config.zig                 # INI 配置解析
    ├── build.zig                      # Zig 自动化构建脚本
    ├── ladder_items.ini               # 配置文件模板
    └── README.md                      # 本文档
```

---

## 3. 配置文件详解 (`ladder_items.ini`)

配置文件支持放在与 DLL 同级目录或 `Z:\mods\`，标准 Windows INI 格式：

```ini
[Settings]
; 是否启用本插件 (1=启用, 0=禁用)
Enable=1

; 是否开启天梯专属符文之语 (精神 Spirit, 眼光 Insight, 刚毅 Fortitude 等 23 个天梯符文之语)
EnableRunewords=1

; 是否开启天梯专属赫拉迪克方块配方 (符文向上合成升级、暗金/亮金防具武器底材升级等)
EnableCubeRecipes=1

; 是否开启天梯专属暗金装备掉落 (格利风之眼, 死亡深度, 盗墓者, 青色愤怒, 泰瑞尔的力量等)
EnableUniqueItems=1

; 是否输出详细调试日志到 ladder_items.log
DebugLog=1
```

---

## 4. 底层原理与技术优势

### 为什么原有自带的 `ladderitems` 插件不稳定？
原有内置在 `d2gs` 源码中的 `ladderitems.zig` 采用了极其激进的方案：直接 Hook 了 `0x006122F0`（`CompileTxt` 函数入口）。
暗黑 2 引擎在初始化启动阶段，有超过 **80 个 TXT 表**频繁调用该函数。其使用的 9 字节跳板汇编在多线程并发或栈深度较深时，极易破坏堆栈寄存器平衡或因字符串异常导致引擎初始化阶段偶发崩溃（`flaky crash during data load`）。

### 本插件的高稳定性设计（方案一：Post-Init Safe Table Patch）
1. **零代码篡改**：完全不 Hook `CompileTxt`，完全不修改 `Game.exe` 中任何可执行代码字节，完全不碰函数调用跳板。
2. **安全延迟监听**：在 DLL 加载时启动一个极轻量的检测线程，轮询等待暴雪原生引擎将 `runes`、`cubemain`、`uniqueitems` 数据表全部解析并写入全局静态指针（`0x0096CA9C`、`0x0096D628`、`0x0096C854`）。
3. **原子内存就绪覆写**：
   - `runes` 表：修改每行 offset `129` (`server = 0`)。
   - `cubemain` 表：修改每行 offset `1` (`nLadder = 0`)。
   - `uniqueitems` 表：清除每行 offset `44` 标志掩码中的 `bit 3 (0x08)`。
4. **即刻生效并安全退场**：修改完成后，线程记录详细日志并立即退出，运行时无额外 CPU 占用。

---

## 5. 快速部署流程

1. **一键自动化部署**：
   运行 `temp/deploy_ladder.py`，脚本会自动将 `ladder_items.dll` 与 `ladder_items.ini` 通过 SFTP 上传至远程服务器 `/home/cfwd2/d2mods/`，并触发 Kubernetes 滚动更新重启。
2. **手动部署**：
   ```bash
   scp release/ladder_items/bin/ladder_items.dll cfwd2@192.168.0.156:/home/cfwd2/d2mods/
   scp release/ladder_items/bin/ladder_items.ini cfwd2@192.168.0.156:/home/cfwd2/d2mods/
   ssh cfwd2@192.168.0.156 "echo 'woshicaofan' | sudo -S /usr/local/bin/k3s kubectl rollout restart deployment/d2gs-1-14d -n realm"
   ```
3. **查看插件运行日志**：
   ```bash
   tail -n 30 /home/cfwd2/d2mods/ladder_items.log
   ```
