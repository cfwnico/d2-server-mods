# Rune Exchange & Diablo Clone (暗黑破坏神 II 1.14d 交易与超级暗黑二合一插件)

## 1. 插件概述

`rune_exchange` 是专为现代化暗黑破坏神 II 1.14d 服务端定制开发的纯服务端注入插件（Feature DLL）。它融合了**商人暗金换符文**与**单房间超级暗黑破坏神 (Diablo Clone) 触发**两大核心交易功能，统一管理，杜绝多 DLL 冲突。

### 核心功能
- **装备置换高级符文**：玩家将满足条件的暗金装备出售给 NPC（默认支持全部五幕可交易 NPC，如阿卡拉、法拉、奥斯曼、贾梅拉、马拉等）时，自动触发置换机制。
- **超级暗黑破坏神 (Diablo Clone) 触发**：在地狱难度商人处出售指定道具（默认 33# 符文 Zod，100% 几率）时，触发该房间超级暗黑事件，全房间广播 `"Diablo Walks the Earth"`，并替换本房间遇到的下一个暗金金怪（SuperUnique）为超级暗黑破坏神（ID 333）！
- **单房间隔离**：DC 触发严格限定在当前游戏房间，每个房间仅触发一次，不影响全服其他房间。
- **不可回购与原生防刷**：售出的装备/33#符文由引擎原生直接销毁，**绝对无法从 NPC 商店回购**，彻底杜绝刷取漏洞。
- **正常结算金币**：玩家出售装备时，游戏原生金币结算流程不受影响，正常获得金币奖励。
- **NPC 货架即时刷新**：NPC 商店页面会立即刷新出置换生成的指定随机符文（默认 18#~30#，可自由配置至 33#），供玩家在商店中正常回购。
- **聊天栏系统提示**：置换成功后向玩家发送醒目的绿色系统提示（支持中英双语 GBK 编码）；DC 触发时向全房广播金色 `"Diablo Walks the Earth"` 提示。
- **全动态热重载（Hot-Reload）**：无需重启游戏服务端进程或容器 Pod，修改 `rune_exchange.ini` 后在下一次售卖交易时立即生效（基于文件写入时间戳检测，零多余磁盘 I/O 负担）。
- **纯服务端实现**：遵循 MODDING 规范，客户端无需安装任何补丁或修改，原版客户端即可完美兼容体验。

---

## 2. 目录结构说明

```
release/
└── rune_exchange/
    ├── bin/                           # 预编译产物发布目录（开箱即用）
    │   ├── rune_exchange.dll          # 插件动态链接库 (x86 PE)
    │   ├── rune_exchange.pdb          # 调试符号文件
    │   └── rune_exchange.ini          # 默认运行时配置文件
    ├── src/                           # 完整源代码目录
    │   ├── main.zig                   # DLLMain 入口/卸载、0x33 链式裸汇编拦截与怪物生成拦截
    │   ├── exchange.zig               # 置换核心逻辑、过滤检查、防刷处理与随机抽取
    │   ├── dc_core.zig                # 超级暗黑破坏神核心逻辑、房间状态机与并发占位
    │   ├── d2engine.zig               # 1.14d 引擎内存地址、数据结构、玩家身份提取与安全广播
    │   ├── config.zig                 # INI 配置文件读取（支持置换与DC双配置）与热重载
    │   ├── logger.zig                 # 北京时间 (UTC+8) + [acc/char] 独立锁轮转日志 (10MB)
    │   └── prng.zig                   # SplitMix32 / MurmurHash3 伪随机数模块
    ├── build.zig                      # Zig 构建与自动化单元测试脚本（同步输出 DLL + PDB）
    └── README.md                      # 本文档
```

---

## 3. 配置文件详解 (`rune_exchange.ini`)

配置文件采用标准 Windows INI 格式，可在运行时随时修改并实时生效。

```ini
[Settings]
; 是否启用该插件 (1=启用, 0=关闭)
Enable=1

; 是否处于测试阶段 (1=测试模式，所有装备均可触发; 0=正式模式，仅限精英暗金武器/防具及暗金戒指/护身符)
TestMode=0

; 是否仅限阿卡拉 (1=仅第一幕阿卡拉触发; 0=所有可交易NPC触发，包含阿卡拉、法拉、奥斯曼、贾梅拉、马拉)
OnlyAkara=0

; 符文随机范围的下限与上限 (支持 1 到 33 之间的任意区间)
; 默认配置为 18# 到 30#（贝 Ber 封顶，保留终极符文价值，亦可自由调整至 33#）
MinRune=18
MaxRune=30

[RuneWeights]
; 符文生成相对权重（数值越大，生成概率越高）
; 实际生成概率 = 该符文权重 / [MinRune 到 MaxRune 区间内所有有效权重的总和]

; 低级/中级符文 (1#~17#)
1=5000
2=4500
3=4000
4=3500
5=3000
6=2500
7=2200
8=2000
9=1800
10=1600
11=1500
12=1400
13=1300
14=1200
15=1100
16=1050
17=1000

; 高级符文 (18#~33#)
18=1000
19=800
20=600
21=500
22=400
23=300
24=250
25=200
26=150
27=100
28=70
29=50
30=35
31=20
32=10
33=5

[DiabloClone]
; Enable DC trigger (1=enable, 0=disable)
Enable=1

; Trigger item code (misc.txt code field, padded to 4 chars)
; Default r33 = 33# Zod rune
TriggerItemCode=r33

; Trigger chance (1~100, 100=always, 0=never)
TriggerChance=100

; Required difficulty (0=Normal, 1=Nightmare, 2=Hell)
RequiredDifficulty=2

; Debug logging (1=enable, 0=disable)
DebugLog=1
```

### 3.1 概率机制（加权随机算法）

对于区间 $[MinRune, MaxRune]$ 内的任意符文 $i$，其生成概率计算公式为：
$$P(Rune_i) = \frac{W_i}{\sum_{k=MinRune}^{MaxRune} W_k} \times 100\%$$

#### 1. 默认配置下（18#~30#，总权重 4455）理论概率表：
| 符文编号 | 英文名称 | 中文名称 | 默认权重 | 实际生成概率 | 稀有度定位 |
| :---: | :---: | :---: | :---: | :---: | :--- |
| **18#** | Ko | 科 | 1000 | **22.45%** | 常见保底 |
| **19#** | Fal | 法尔 | 800 | **17.96%** | 常见 |
| **20#** | Lem | 蓝姆 | 600 | **13.47%** | 常见实用 |
| **21#** | Pul | 普尔 | 500 | **11.22%** | 中档起步 |
| **22#** | Um | 乌姆 | 400 | **8.98%** | 中档核心 |
| **23#** | Mal | 马尔 | 300 | **6.73%** | 中档核心 |
| **24#** | Ist | 伊司特 | 250 | **5.61%** | 关键通用（MF/打宝） |
| **25#** | Gul | 古尔 | 200 | **4.49%** | 大号起步 |
| **26#** | Vex | 伐克斯 | 150 | **3.37%** | 高级（橡树之心） |
| **27#** | Ohm | 欧姆 | 100 | **2.24%** | 高级（战争召唤） |
| **28#** | Lo | 罗 | 70 | **1.57%** | 稀有（刚毅/悔恨） |
| **29#** | Sur | 瑟 | 50 | **1.12%** | 极稀有 |
| **30#** | Ber | 贝 | 35 | **0.79%** | 终极梦想（谜团/无限） |

#### 2. 若拓展至 33# 顶配时（18#~33#，总权重 4490）补充概率：
| 符文编号 | 英文名称 | 中文名称 | 默认权重 | 实际生成概率 | 稀有度定位 |
| :---: | :---: | :---: | :---: | :---: | :--- |
| **...** | ... | ... | ... | ... | ... |
| **31#** | Jah | 乔 | 20 | **0.45%** | 终极梦想（谜团/最后希望） |
| **32#** | Cham | 查姆 | 10 | **0.22%** | 超稀有（无法冰冻） |
| **33#** | Zod | 佐德 | 5 | **0.11%** | 顶级稀有（永不磨损） |

### 3.2 调整符文上下限示例（如 22#~30#）
只需将 INI 中的上下限修改为：
```ini
MinRune=22
MaxRune=30
```
- **生效规则**：系统自动仅对 22# 到 30# 的权重求和（总权重为 $400+300+250+200+150+100+70+50+35 = 1555$），18#~21# 和 31#~33# 自动排除（生成概率严格为 0%）。
- **重新归一化后的概率**：
  - **22# (Um 乌姆)**: 25.72%
  - **23# (Mal 马尔)**: 19.29%
  - **24# (Ist 伊司特)**: 16.08%
  - **25# (Gul 古尔)**: 12.86%
  - **26# (Vex 伐克斯)**: 9.65%
  - **27# (Ohm 欧姆)**: 6.43%
  - **28# (Lo 罗)**: 4.50%
  - **29# (Sur 瑟)**: 3.22%
  - **30# (Ber 贝)**: 2.25%

---

## 4. 部署与安装方法

### 4.1 服务端部署步骤
1. 将 `bin/rune_exchange.dll` 与 `bin/rune_exchange.ini` 拷贝至服务器的 Mod 挂载目录：
   ```bash
   # 宿主机路径（对应 k3s 容器内的 /mods/）
   /home/cfwd2/d2mods/rune_exchange.dll
   /home/cfwd2/d2mods/rune_exchange.ini
   ```
2. 确保文件具备读取权限：
   ```bash
   chmod 777 /home/cfwd2/d2mods/rune_exchange.dll /home/cfwd2/d2mods/rune_exchange.ini
   ```
3. 重启 GameServer 实例（通过 Kubernetes Rolling Restart 或 Helm）：
   ```bash
   sudo k3s kubectl rollout restart deployment/d2gs-1-14d -n realm
   ```

### 4.2 自动部署脚本参考 (`temp/deploy_mod.py`)
项目中已配套提供了自动化一键部署脚本 `temp/deploy_mod.py`，执行以下命令即可自动通过 SFTP 上传并触发 Pod 优雅重启：
```bash
python temp/deploy_mod.py
```

### 4.3 运行时日志排查
插件会在以下路径输出详细的操作与调试日志：
- 容器内：`/mods/rune_exchange.log`
- 宿主机：`/home/cfwd2/d2mods/rune_exchange.log`
- 查看命令：
  ```bash
  sudo k3s kubectl exec deployment/d2gs-1-14d -n realm -- tail -n 50 /mods/rune_exchange.log
  ```

---

## 5. 源码编译指南

本项目使用现代化系统编程语言 **Zig** 开发，生成的 32 位 Windows DLL 尺寸小巧、无外部运行时依赖。

### 环境要求
- **编译器**：Zig 0.16.0 (或更高兼容版本)
- **目标架构**：`i386-windows-gnu` / `x86-windows`

### 测试与编译命令
在 `rune_exchange/` 目录下执行：
```bash
zig build test
zig build -Doptimize=ReleaseSafe
```
编译产物 `rune_exchange.dll` 与 `rune_exchange.pdb` 将同步输出至 `zig-out/bin/` 及 `bin/`。

---

## 6. 底层技术实现与逆向分析

### 6.1 封包拦截与分发 Hook
- 暴雪 1.14d `Game.exe` 中，客户端到服务端的封包处理表基址位于 `0x006E0EB0`（对应 Packet `0x33`：`SCMD_0x33_NpcSell`）。
- 原处理函数为 `0x0054BB20`。
- 本插件通过 `VirtualProtect` 替换该跳转表指针为自定义裸函数 `Hook_SCMD_0x33`，实现售卖封包的无侵入式拦截与预处理。

### 6.2 遵循暴雪原生符文之语/无形装备不可回购机制
在逆向 `D2GAME_NpcSell_579510`（`0x00579510`）过程中，发现引擎原生对装备是否能回购的检查逻辑：
```asm
0x00579624: mov dword ptr [ebp - 4], 1      ; 本地变量 can_buyback 默认为 1
0x00579660: push 0x100                      ; ITEMFLAG_CANNOT_STORE
0x00579666: call 0x6280a0                   ; CheckItemFlag
0x0057966f: mov dword ptr [ebp - 4], 0      ; 若包含，can_buyback = 0
0x005796b2: push 0x400000                   ; ITEMFLAG_ETHEREAL
0x005796b8: call 0x6280a0                   ; CheckItemFlag
0x005796c1: mov dword ptr [ebp - 4], 0      ; 若包含，can_buyback = 0
0x005796d4: call 0x55f590                   ; 检查是否镶嵌了宝石/符文（符文之语）
0x005796dd: mov dword ptr [ebp - 4], 0      ; 若有镶嵌，can_buyback = 0
0x00579720: je 0x5798da                    ; 当 can_buyback == 0 时直接跳往 0x5798da！
```
- **核心利用**：在插件调用引擎售卖前，给目标物品赋予标志 `dwItemFlags |= 0x00400100`。
- **效果**：原生引擎直接判定该物品为不可回购装备，自动跳过克隆 NPC 物品（`0x55A2A0`）和货架封包发送（`0x5762C0`），直接在 `0x5798DA` 将物品从玩家背包扣减并销毁，同时正常结算金币并向客户端发送交易确认包 `0x2A`，100% 原生安全无任何副作用。

### 6.3 Packet 0x26 封包解析器对齐
客户端接收 `0x26`（系统通知封包）时，长度解析器位于 `0x0052B98E`，处理函数位于 `0x0045DFC0`：
- **封包结构**：
  - `[0]`: `0x26`（Opcode）
  - `[1]`: `0x04`（Chat Type: 4 = 聊天栏系统公告）
  - `[2..3]`: `0x00, 0x00`
  - `[4..7]`: `0x00000000`（Unit ID）
  - `[8]`: `0x02`（Color: 2 = 绿色 Green 系统公告，清晰醒目；货架满载警告使用 0x01 = 红色 Red）
  - `[9]`: `0x00`
  - `[10]`: `0x00`（发送者空字符串结尾 `\0`）
  - `[11..]`: 消息正文字符串（以 `\0` 结尾）
- **长度匹配**：解析器要求总长度严格等于 `12 + msg.len`。插件精确匹配该长度，消除了 TCP 流粘包与截断隐患。

### 6.4 符文货架生成与页面归属
- 调用内部函数 `0x00576330`（`D2GAME_GenerateNpcItem`），以 `ilvl = 90` 参数生成符文，保证 1#~33# 全号段符文均能稳定挂载进 NPC 商店 inventory。
- 根据 `ItemTypes.txt` / `misc.txt`，符文属于杂项（Page 2 Misc / 【其他】货架）。
- **客户端同步机制**：原版暗黑 II 客户端的商店页面是客户端根据标签页独立请求的。在【装甲】或【武器】页面售卖暗金装备后，服务端正常销毁装备并结算金币，符文已安全生成并挂载在 NPC 的【其他】货架上。通过 Packet 0x26 发送系统消息提示玩家切换至【其他】页面，玩家点击【其他】标签页时，客户端发送 Page 2 请求，服务端标准流程同步货架数据，符文即刻呈现在【其他】页面上，完美兼容所有原版与 MOD 客户端。

### 6.5 多线程并发安全与数据同步
- D2GS 服务端可能为每个连入游戏客户端分配独立的逻辑处理线程。
- 插件在 `exchange.zig` 中引入 Windows 核心 `CRITICAL_SECTION` 临界区保护，在 DLL 加载时通过 `DllMain` 自动初始化（`InitializeCriticalSection`）。
- 每次 `onSellPacket` 触发时立即进入临界区加锁（`EnterCriticalSection`），配合 Zig 的 `defer unlock()` 保证即便中途任何分支返回，锁均能被严格释放，确保多线程并发下 INI 热重载与 PRNG 状态更新的绝对原子性。

### 6.6 工业级伪随机数生成器（PRNG）与雪崩散列
- **双重动态物理熵源**：
  1. 调用 Win32 API `GetTickCount()` 获取操作系统毫秒级开机时间戳，利用玩家每次交互与网络封包到达的微秒/毫秒抖动引入真实物理熵；
  2. 混合服务端 `pPlayer` 内存指针、NPC GUID 与暗金物品唯一的 `dwUnitId`。
- **雪崩散列算法（MurmurHash3 / SplitMix32 Avalanche Mixer）**：
  为彻底消除简单线性累加在连续物品 ID 下产生的算术步进缺陷，内部加入高质量乘法散列与多轮双向位移扰动：
  ```zig
  prng_state ^= GetTickCount();
  prng_state ^= @as(u32, @truncate(pPlayer)) +% @as(u32, @truncate(npc_id)) +% item_id;
  prng_state +%= 0x9e3779b9; // 黄金分割常数，规避零态死锁

  var mix: u32 = prng_state;
  mix ^= mix >> 16;
  mix *%= 0x85ebca6b;
  mix ^= mix >> 13;
  mix *%= 0xc2b2ae35;
  mix ^= mix >> 16;

  const picked = g_config.pickRune(mix);
  ```
  该算法保证哪怕输入仅有 1 个 bit 变化（甚至通过修改器导入完全相同的复制装备），输出的 32 位全域数值都会发生剧烈雪崩跳跃，生成结果呈现绝对的均匀分布与不可预测性。

### 6.7 INI 配置毫秒级热检测优化
- 废弃每次封包直接发起 35+ 次 `GetPrivateProfileIntA` 磁盘 I/O 的低效设计。
- 引入 Win32 `GetFileAttributesExA` 获取文件的 `ftLastWriteTime`，仅在文件修改时间戳变更时才调用解析器重载配置。
- 常规运行状态下热路径仅消耗 1 次元数据比对，带来极高执行效率与零磁盘 I/O 负担。

---

## 7. 已知问题与排查修复记录

- [x] **【已修复】NPC 盔甲/武器页面空间不足时售卖未刷出符文**：
  - **根本原因**：
    1. 早期版本中精英底材列表 `elite_codes` 缺失了包括 `uar `（神圣盔甲，泰瑞尔的力量底材）在内的多项精英装备代码；
    2. 默认配置启用了 `OnlyAkara=1`，导致玩家在其他幕 NPC（如第四幕贾梅拉 Jamella）测试时直接被判定为非置换目标，退回到原生售卖逻辑；
    3. 原生售卖逻辑在装备页满且非置换接管时，因货架空间不足拒绝交易，导致符文未生成。
  - **修复方案**：补全所有 170 种权威精英装备/首饰代码，将 `OnlyAkara` 默认调整为 `0`。并在拦截点赋予目标装备 `0x00400100` 标记，确保无论对应装备货架是否填满，原生引擎均判定不可回购并直接销毁给钱，100% 触发服务端符文生成。

- [x] **【已修复】装甲栏满售卖暗金装备时客户端报错崩溃 (`Unrecoverable internal error 6fb3209f, line #58`)**：
  - **根本原因**：此前尝试主动向客户端推送 Packet 0x9D Action 0x13 (`ITEMACTION_TO_STORE`)。在 1.13c 客户端逆向分析发现，当客户端当前显示【装甲】页时，接收到属于【其他】页的 0x9D 动作，其状态机在 `0x6FB33880` 解码后错误将目标 NPC 单位 (`UnitType=1`) 传递给镶嵌逻辑 `0x6FB31FF0`，触发 `cmp [edi], 4` 断言失败，抛出致命 Halt 崩溃。
  - **修复方案**：彻底移除多余的 0x9D 强制推送，符文生成在 NPC 内存货架后，由客户端在切换【其他】标签或重新对话时按原生协议安全拉取，彻底杜绝客户端崩溃。

- [x] **【已修复】等权重测试下符文呈规律性递增（15#->16#->17#...）问题**：
  - **根本原因**：旧版随机数生成仅使用 `seed_counter +%= 0x19660d + pPlayer + npc_id + item_id` 纯加法。在暗黑2中连续生成的物品或 ATMA 导入装备具有连续或固定的 `dwUnitId`，当权重均等时，每次售卖产生的线性增量模总权重恰好形成固定步长，导致选取的区间每 1~2 件装备刚好推进一个号段。
  - **修复方案**：全面重构随机数生成模块，引入系统物理毫秒时钟（`GetTickCount()`）与 MurmurHash3 / SplitMix32 乘法雪崩散列器，即使导入完全同 ID 的暗金装备，抽取结果也完全均匀随机，并在日志输出当前交易的随机种子 `(seed: 0x...)` 供审计。

- [x] **【已优化】多线程并发安全与数据竞争隐患**：
  - **解决方案**：引入 Win32 `CRITICAL_SECTION` 临界区对交易封包入口、配置热重载与随机状态进行独占加锁，杜绝并发竞争。

- [x] **【已优化】INI 频繁读取的磁盘 I/O 开销**：
  - **解决方案**：通过 `GetFileAttributesExA` 缓存文件写入时间戳，改用按需检测式热重载，消除了每单交易 35 次 Win32 INI 读取的系统调用。

- [x] **【已优化】精英底材检索性能提升（O(n) -> O(log n)）**：
  - **解决方案**：将 170 个 4 字节精英装备代码转换为预先排序的 `u32` 数组，由逐项字符串遍历优化为 7~8 次比较的二分查找。

- [x] **【排查备忘】Linux / Wine 容器环境热更新注意事项**：
  - **排查记录**：在 Kubernetes / Wine 环境下，游戏服务端启动时通过 `mmap` 将 DLL 载入内存。直接在宿主机 `/home/cfwd2/d2mods/` 覆盖 DLL 仅解除原有磁盘 inode，容器进程仍在执行标记为 `(deleted)` 的旧内存代码。更新 DLL 后**必须执行 `kubectl rollout restart deployment/d2gs-1-14d -n realm` 重启游戏容器**，新 DLL 才会真正载入生效。

- [x] **【已修复】Packet 0x26 系统消息封包偏移 `[2]` 错误写入颜色值**：
  - **根本原因**：`sendPacketToClient` 函数在构造 Packet 0x26 封包时，将 `color` 同时写入了偏移 `[2]` 和 `[8]`。根据客户端解析规范（6.3 节），偏移 `[2..3]` 应固定为 `0x00, 0x00`，颜色字段仅位于偏移 `[8]`。虽然在当前客户端版本下未观测到明显异常，但该行为不符合封包规范，在某些客户端版本下可能导致系统消息解析异常或不显示。
  - **修复方案**：将 `buf[2] = color` 修正为 `buf[2] = 0x00`，确保封包结构严格符合 6.3 节定义的规范。

- [x] **【已加固】`sendPacketToClient` 非标准调用约定寄存器保护**：
  - **根本原因**：底层发包函数 `0x0053B280` 使用 `EDI` 传递 `pClient` 的非标准调用约定，其内部是否保存/恢复 callee-saved 寄存器（`EBX`、`ESI`、`EBP`）未知。在某些优化级别下，若该函数内部破坏了这些寄存器，可能导致调用方的 Zig 代码行为异常。
  - **修复方案**：在 `call` 指令前后添加 `pushal` / `popal` 指令对，保存并恢复全部 8 个通用寄存器，提供与 `Hook_SCMD_0x33` 等裸函数一致的全寄存器防护等级，彻底消除非标准调用约定下的寄存器污染风险。

- [x] **【已加固】核心数据结构体编译期内存偏移全覆盖校验**：
  - **根本原因**：此前仅对 `UnitAny.pListNext`（`0xE4`）一个字段进行了 `comptime` 偏移断言。`D2GameStrc.nDifficulty`（`0x6D`，DC 难度门控）、`ItemData.dwItemFlags`（`0x18`，不可回购标志位）等关键字段缺乏编译期校验。一旦结构体填充区（`_08`、`_20`、`_30`）的大小在重构中被意外修改，偏移错位将导致读写错误的内存地址，轻则功能失效，重则服务端崩溃。
  - **修复方案**：为三大核心结构体新增全覆盖 `comptime` 断言共 **12 条**：`UnitAny` 校验 `dwType`、`dwTxtFileNo`、`dwUnitId`、`dwMode`、`pUnitData`、`pInventory`、`pListNext` 共 7 处；`ItemData` 校验 `dwQuality`、`dwItemFlags`、`pOwnerInventory`、`pNextItem` 共 4 处；`D2GameStrc` 校验 `nDifficulty` 1 处。任何偏移不一致将在编译阶段即时报错，杜绝运行时隐患。

- [x] **【已修复】DC 状态注册表满载时静默覆盖活跃房间状态**：
  - **根本原因**：`dc_core.zig` 中 DC 状态注册表（`registry[64]`）在所有 64 个槽位用满后，`getOrCreateState` 无条件强制覆盖 `registry[0]`，导致索引 0 处可能仍活跃的房间（如已触发 DC 但怪物尚未刷出）的状态被静默销毁，理论上可在该房间重复触发 DC。此外，游戏结束后对应的槽位永远不会被标记为 `used = false`，长时间运行的服务端中所有槽位会被永久占满。
  - **修复方案**：为 `GameDCState` 新增 `last_access` 字段（单调递增计数器），在每次 `getOrCreateState` 调用时更新。当注册表满载时改用 **LRU（最近最少使用）淘汰策略**，遍历全部槽位找出 `last_access` 最小（最久未活跃）的条目进行回收，并输出警告日志记录被淘汰的房间 Token 和槽位索引，确保始终优先淘汰最可能已结束的房间。

- [x] **【已修复】`callOrigHandler` 硬编码地址跳过链式 Hook 链**：
  - **根本原因**：`exchange.zig` 中 `callOrigHandler` 固定调用暴雪原版地址 `0x0054BB20`（`ADDR_ORIG_SCMD_0x33`），绕过了 `Hook_SCMD_0x33` 建立的链式 Hook 机制（`g_next_sell_handler`）。在多 DLL 插件并存环境下（如 `rune_exchange.dll` 与其他售卖拦截插件同时加载），若另一个 DLL 先于本插件 Hook 了 Packet 0x33 分发表，`g_next_sell_handler` 将指向该 DLL 的处理函数而非 `0x0054BB20`。本插件在触发符文置换或 DC 时直接跳过中间 DLL 的 Hook，可能导致其他插件的售卖逻辑（如统计、日志、反作弊）被完全绕过。
  - **修复方案**：将 `callOrigHandler` 的调用目标从硬编码 `ADDR_ORIG_SCMD_0x33` 改为 `g_next_sell_handler`，确保沿 Hook 链正确转发。在单 DLL 环境下行为不变（`g_next_sell_handler` 默认值即为 `0x0054BB20`），在多 DLL 环境下则正确尊重链式 Hook 顺序。

- [x] **【已修复】`TriggerChance=0` 被强制覆写为 1%**：
  - **根本原因**：`config.zig` 强制将 `TriggerChance=0` 改为 1，导致用户无法完全禁用 DC 概率触发。而 `dc_core.rollChance` 已正确处理 0% 情况（`if (pct == 0) return false`）。
  - **修复方案**：移除强制覆写行，仅保留上限 100 的边界钳位。`TriggerChance=0` 现在正确表示永不触发。

- [x] **【已修复】INI 配置文件缺少 `[DiabloClone]` 段**：
  - **根本原因**：`rune_exchange.ini` 仅包含 `[Settings]` 和 `[RuneWeights]` 两段，用户无法通过 INI 修改 DC 配置（触发概率、道具、难度等）。
  - **修复方案**：在 INI 模板和 README 第 3 节配置示例中补全 `[DiabloClone]` 段，包含 `Enable`、`TriggerItemCode`、`TriggerChance`、`RequiredDifficulty`、`DebugLog` 共 5 个配置项。

- [x] **【已优化】日志系统无缓冲写入与文件句柄泄漏**：
  - **根本原因**：每次 `logMsg` 调用均直接执行 `SetFilePointer` + `WriteFile` 系统调用（无缓冲），单次交易处理中 3~5 条日志消息产生等量的磁盘 I/O 操作。在高频交易场景下（多玩家同时售卖），密集的系统调用造成性能瓶颈。此外，日志文件句柄 `g_log_handle` 在 DLL 生命周期内永不调用 `CloseHandle` 关闭；`logMsg` 在 `CRITICAL_SECTION` 临界区内部被多次调用，文件 I/O 阻塞延长了锁持有时间，降低了并发性能。
  - **修复方案**：引入 4KB 内存写缓冲区（`g_log_buf`），`logMsg` 仅将格式化消息追加到缓冲区（纯内存操作），当缓冲区接近满载时自动触发刷盘。在 `onSellPacket` 和 `onSuperUniqueSpawnCheck` 的退出路径添加 `defer flushLogBuffer()` 批量写入，将每次交易的磁盘 I/O 从 3~5 次降至 1 次。新增 `closeLog()` 函数在 `DllMain(DLL_PROCESS_DETACH)` 中调用，确保 DLL 卸载时刷盘并正确关闭文件句柄。初始化阶段的日志消息也在 `DLL_PROCESS_ATTACH` 末尾显式刷盘。
