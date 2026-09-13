# 暗黑破坏神 II 1.14d 纯服务端插件开发踩坑实录与核心技术备忘录

> **项目背景**：本项目在无客户端补丁（Vanilla Client）的前提下，基于 Diablo II 1.14d 官方原生服务器核心（`Game.exe` 单一二进制融合架构），开发了纯服务端多页虚拟储物箱（Paged Stash）扩展系统，兼容 Kubernetes (k3s) 云原生部署与 PostgreSQL/Redis 高频自动存盘机制。
> 
> 本文档记录了在该插件及后续服务端插件开发过程中，遭遇的**重大技术缺陷、逆向陷阱、踩坑根因**，以及沉淀出的一整套**极具通用价值的 D2 1.14d 原生内核逆向与插件工程化经验**。

---

## 一、 重大缺陷与排错复盘 (Pitfalls & Debugging Log)

### 踩坑 1：光标“吸附”武器与装备无法丢弃 / 无法放入背包
- **故障现象**：输入 `.p+` 翻页后，仓库物品看似消失，但玩家主手装备的武器（或身上的防具、背包里的符文）被不可控地强制吸附到鼠标光标上，无法丢入背包，也无法丢弃到地面；退出重进游戏甚至导致装备消失。
- **根本原因 (Root Cause)**：
  1. **物品归属多重校验缺失**：早期代码在筛选大仓库物品（`isStashItem`）时，仅判断了 `game_page == 5`。但实际上，玩家身上已装备的物品（如武器、头盔），其 `game_page` 在某些生命周期中可能残留为非零值。
  2. **卸载逻辑误伤装备**：遍历 `pPlayer->pInventory` 时，由于未严格过滤 `body_location != 0`，插件把玩家主手武器（`body_location = 4`）当成大仓库物品执行了 `removeItem` 并向客户端发送了移除封包。
  3. **客户端状态紊乱**：客户端接收到身上的武器被强制摘下但未放入合法的容器网格中，引擎的容错机制将无家可归的物品挂起在光标槽（`pCursorItem`）上。
- **经验与准则**：
  - **黄金铁律：永远严禁触碰 `body_location != 0` 的物品！**（`body_location` 1~10 分别对应头、项链、铠甲、主手、副手、左戒、右戒、腰带、鞋、手套）。
  - 判断大仓库物品必须使用多维交集防护：
    ```zig
    pub fn isStashItem(pItem: *UnitAny) bool {
        if (pItem.dwType != 4) return false;
        const pData = pItem.pUnitData orelse return false;
        const pItemData: *ItemData = @ptrCast(@alignCast(pData));
        if (pItemData.body_location != 0) return false; // 绝不触碰穿戴装备
        if (pItemData.item_location == 4) return true;  // NODEPAGE_STASH
        if (pItemData.game_page == 5 or pItemData.game_page == 7) return true;
        return false;
    }
    ```

---

### 踩坑 2：Fastcall 寄存器传参错误导致 `0xC0000005` 内存越界崩溃
- **故障现象**：在第二页放入装备后退出游戏，重新进入游戏输入 `.p+`，服务器瞬间崩溃（Crash）并中断连接。
- **根本原因 (Root Cause)**：
  - 反编译 `0x00558CB0`（`D2GAME_LoadItemUnit`）发现该函数的真实调用约定为 **Fastcall**：
    - 寄存器要求：`ECX = pGame`, `EDX = pRoom1`（地图房间指针）。
    - 此前调用代码误将 `EDX` 赋值为了 `pPlayer` 指针。
    - 当函数内部执行到 `0x0066BAB0`（`mov eax, [edx + 0x48]`）时，引擎误把 `pPlayer` 当作 `Room1*` 进行指针偏移解引用，而玩家结构体 `+0x48` 处为非内存地址，直接触发段错误（Access Violation `0xC0000005`）。
- **解决方案与经验**：
  - 加载脱离地图的纯背包独立物品时，`EDX` 必须显式清零（`xorl %%edx, %%edx`，即 `pRoom1 = NULL`）。
  - 在 Fastcall 传参的裸汇编内联中，必须显式清零或准备好所有约定的寄存器：
    ```zig
    asm volatile (
        \\pushl 20(%[args])
        \\pushl 16(%[args])
        \\pushl 12(%[args])
        \\pushl 8(%[args])
        \\pushl 4(%[args])
        \\pushl (%[args])
        \\xorl %%edx, %%edx      // pRoom1 = NULL，关键修复！
        \\movl %[game], %%ecx    // ECX = pGame
        \\movl $0x00558CB0, %%eax
        \\call *%%eax
        ...
    );
    ```

---

### 踩坑 3：数据同步污染与“跨页数据相互覆盖”、“左上角格子无法放入”
- **故障现象**：
  1. 切换到第二页，物品无法放入左上角 `(0, 0)` 格子；
  2. 切换到第三页放装备，输入 `.p-` 翻页，第三页的装备覆盖了第二页和第一页的装备。
- **根本原因 (Root Cause)**：
  - **逆向同步逻辑陷阱**：此前代码在存盘前或翻页前，试图调用 `syncCurrentPageFromInv` 函数，从玩家当前 `pInv` 反向遍历物品并写回到当前页结构体。
  - **幽灵节点与空间占用**：在多页切换时，若旧页面的物品在从 `pInv` 摘除时未被彻底清理，`syncCurrentPageFromInv` 会把第一页或残留的物品错误保存进当前页；而且残留的逻辑物品在引擎内部网格数据上仍占用了 `(0, 0)` 坐标，导致物理网格碰撞检测失败，玩家无法放置新物品。
  - **多源数据冲突**：内存中的 `s.pages` 与实际背包形成了双向相互写入的混乱状态，翻页后上一页残留覆盖了下一页。
- **解决方案与经验**：
  - **单一事实原则（Single Source of Truth）**：彻底剔除危险的 `syncCurrentPageFromInv`。
  - 确立清晰单一的单向数据流：
    1. 翻页时，只在 `executePageSwap` 这一处做严格的“摘除原页面（`removeItem`）并暂存进数组”；
    2. “将目标页面物品按真实坐标放回背包（`placeItem`）”；
    3. 存盘时直接序列化该数组中的物品，严禁从运行时背包随意反写。

---

### 踩坑 4：高频自动存盘（约 20 秒）与原版 `.d2s` 存储脱耦冲突
- **故障现象**：玩家在第 2 页或第 3 页整理装备，恰逢服务器 20 秒自动存盘周期触发，或者玩家在第 2 页直接小退，导致第一页主力装备丢失或被覆盖。
- **根本原因 (Root Cause)**：
  - 暴雪原版存盘函数 `SaveToFileBnet`（`0x005324D2`）只认当前玩家背包（`pPlayer->pInventory`）中的实时物品，并直接打包写入 `.d2s`。
  - 如果此时玩家正在翻阅第 2 页，背包里的物品全都是第 2 页的扩展装备，暴雪就会直接将第 2 页装备写入角色的主 `.d2s`，导致原本的第 1 页主力装备在数据库中被永久覆盖！
- **解决方案与架构设计**：
  - **影子复位切片（PreSave / PostSave Hook）**：
    1. Hook 暴雪存盘调用点 `0x005324D2`，注入 `onPreSave` 与 `onPostSave`。
    2. `onPreSave`：如果检测到玩家当前停留在 `current_page > 1`，则以微秒级速度，静默将背包内的物品与第 1 页内存镜像做交换（`swapMemoryToPage1`），让暴雪保存永远且仅能保存第 1 页！同时，插件将第 2~20 页数据持久化写入外置的独立 `.stash` 文件中。
    3. `onPostSave`：暴雪 `.d2s` 写入完毕后，若玩家是在游戏内自动存盘，则立即平滑换回玩家所在页面（`swapMemoryFromPage1To`）；若玩家是退出游戏（`is_exit == 1`），则将角色保留在第 1 页并重置会话。

---

### 踩坑 5：符文之语属性丢失与孔内镶嵌物（宝石/符文）被剥离
- **故障现象**：将完整的 4 孔符文之语“精神”水晶剑（Tal+Thul+Ort+Amn）存入第二页，保存并重进游戏后，精神剑的属性全部丢失（+2技能、35%FCR等消失），4 颗符文全部消失，剑退化为一把 4 孔空底材白剑。
- **逆向深度分析 (Deep Reverse Engineering)**：
  1. **暗黑 2 插槽物结构**：镶嵌在底材内的每颗符文/宝石，是**独立的 `UnitAny` 结构体**，挂在底材的 `pItem->pInventory` 链表中，物品模式为 `dwMode = 6`（`ITEMMODE_SOCKET`）。
  2. **序列化机制**：官方函数 `0x006313E0(pItem, pBuffer, max_len, 1, 1, 0)` 序列化底材后，检测到 `pItem->pInventory != NULL`，会自动递归遍历该物品的插槽链表，将 4 颗符文的码流（每颗 14 字节）紧跟在底材（41 字节）后面输出，合并为 97 字节连续流写入 `.stash`。
  3. **反序列化截断（致命根因）**：原版 `loadItemUnit(0x00558CB0)` 只读一个单品！它实例化了底材后，返回消耗了 41 字节，而此前插件的 `loadStashFile` **完全忽略了后方剩余的 56 字节子物品码流**！
  4. **属性未激活**：缺少了子物品，且未调用官方的 `D2GAME_ApplyRuneword(0x00563470)`，底材只是一把普通空剑。随后的自动保存将这把空剑序列化为 41 字节，彻底覆盖并抹除了 `.stash` 中的符文。
- **解决方案**：
  1. 解析物品头 `item_hdr_buf[0x14]` 中的 `socket_count`。
  2. 当 `socket_count > 0` 时，循环向后读取子物品码流，调用 `loadItemUnit` 生成子 Unit，并通过原生接口 `attachSocketItem(0x00531210)` 插入底材插槽（自动计算宝石基础属性）。
  3. 所有符文装载完毕后，检测 `dwItemFlags & 0x04000000`（`ITEMFLAG_RUNEWORD`），若满足条件，调用 `applyRuneword(0x00563470)` 重新计算并注入完整的符文之语全套属性！

---

## 二、 Diablo II 1.14d 内核核心数据结构与地址表

在 1.14d 中，暴雪将 1.13c 原本独立的 `D2Game.dll`、`D2Common.dll`、`D2Client.dll`、`Fog.dll` 等所有模块合并静态编译到了单一的 `Game.exe` 中（基地址统一为 `0x00400000`）。以下为本次逆向确认并验证通过的关键地址与结构。

### 1. 关键内存地址速查表

| 功能类别 | 地址 / 偏移 | 调用约定 | 参数 / 寄存器定义 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| **封包拦截表** | `0x006E0DB0` | 虚表指针 | Packet `0x13` 处理函数指针 | 实体交互（箱子/大仓库/NPC） |
| **封包拦截表** | `0x006E0DC0` | 虚表指针 | Packet `0x15` 处理函数指针 | 玩家聊天输入指令拦截 |
| **封包拦截表** | `0x006E0E18` | 虚表指针 | Packet `0x20` 处理函数指针 | 物品右键使用拦截 |
| **封包拦截表** | `0x006E1000` | 虚表指针 | Packet `0x5D` 处理函数指针 | 客户端心跳 Ping 拦截 |
| **发送封包底座** | `0x0053B280` | stdcall | `(len: u32, pBuf: *u8)`，`EDI=pClient` | 底层通用封包下发函数 |
| **物品删除封包** | `0x0053D090` | fastcall | `ECX=pClient, EDX=pPlayer, push pItem, push Action` | Packet `0x9D` 容器移除物品 |
| **物品添加封包** | `0x0053ED50` | fastcall | `ECX=pClient, EDX=pPlayer, push pItem, push 0` | Packet `0x9C` Action 4 容器添加物品（自动连带下发孔内镶嵌物） |
| **背包移除物品** | `0x0063AD90` | stdcall | `(pInv: *Inventory, pItem: *UnitAny)` | 从背包链表中解除物品节点 |
| **背包放置物品** | `0x0063BCC0` | stdcall | `(pInv, pItem, x, y, inv_grid=12, flags=1, page=4)` | 将物品按网格放入储藏箱 |
| **物品序列化** | `0x006313E0` | stdcall | `(pItem, pBuf, max_len, 1, 1, 0)` | 官方物品打包（含插槽子物品） |
| **解析物品头** | `0x0062AE20` | stdcall | `(pData, max_len, 1, pHeaderBuf, 0x60)` | 读取物品头部（包含孔数、类别） |
| **反序列化物品** | `0x00558CB0` | fastcall | `ECX=pGame, EDX=0 (Room1*)`, 栈参数 6 个 | 从码流实例化单件 `UnitAny` |
| **装填插槽物品** | `0x00531210` | fastcall | `ECX=pGame, EDX=pPlayer, push pParent, push pChild` | 将子物品插入父物品孔内 |
| **符文之语校验** | `0x0062BED0` | stdcall | `(pItem: *UnitAny)` | 返回 0 表示符文之语完成 |
| **激活符文之语** | `0x00563470` | fastcall | `ECX=pGame, EDX=pPlayer, push pItem` | 重新计算并注入符文之语属性 |
| **原生存盘挂载** | `0x005324D2` | Call Hook | `call SaveToFileBnet` 相对跳转点 | 暴雪 `.d2s` 序列化时机钩子 |

---

### 2. 核心结构体关键布局

#### (1) `UnitAny` (基础实体结构体，物品、角色通用)
```zig
pub const UnitAny = extern struct {
    dwType: DWORD,        // 0x00 (0=玩家, 1=怪物/NPC, 4=物品)
    dwTxtFileNo: DWORD,   // 0x04 (物品类别 Class ID)
    _08: DWORD,           // 0x08
    dwUnitId: DWORD,      // 0x0C (唯一 GUID)
    dwMode: DWORD,        // 0x10 (物品模式: 0=存储, 1=穿戴, 4=光标上, 6=插槽中)
    pUnitData: ?*anyopaque,// 0x14 (物品为 ItemData*, 玩家为 PlayerData*)
    dwAct: DWORD,         // 0x18
    pAct: ?*anyopaque,    // 0x1C
    dwSeed: [2]DWORD,     // 0x20
    _28: DWORD,           // 0x28
    pPath: ?*StaticPath,  // 0x2C (位置指针，背包中指代网格坐标)
    _30: [5]DWORD,        // 0x30
    pStats: ?*anyopaque,  // 0x44 (属性池指针)
    _48: [6]DWORD,        // 0x48
    pInventory: ?*Inventory, // 0x60 (关键: 玩家背包指针 / 物品插槽背包指针!)
    _64: [6]DWORD,        // 0x64
    pTimerArgs: ?*anyopaque, // 0x7C
};
```

#### (2) `ItemData` (物品私有数据)
```zig
pub const ItemData = extern struct {
    dwQuality: DWORD,     // 0x00 (1=劣质, 2=普通, 4=魔法, 5=套装, 6=亮金, 7=暗金)
    dwSeed: [2]DWORD,     // 0x04
    nPlayerGUID: DWORD,   // 0x0C
    nModSeed: DWORD,      // 0x10
    eItemCmd: DWORD,      // 0x14
    dwItemFlags: DWORD,   // 0x18 (0x00000800=有孔, 0x04000000=符文之语)
    _1C: [2]DWORD,        // 0x1C
    dwActionStamp: DWORD, // 0x24
    dwFileIndex: DWORD,   // 0x28
    dwItemLevel: DWORD,   // 0x2C (物品等级 ilvl)
    wItemFormat: WORD,    // 0x30
    // ... 词缀字段 (0x32..0x43) ...
    body_location: BYTE,  // 0x44 (穿戴位置: 1=头, 4=右手武器, 5=左手盾... 0=无/容器内)
    item_location: BYTE,  // 0x45 (0=容器, 1=装备, 2=腰带, 3=地面, 4=大仓库)
    _46: BYTE,            // 0x46
    _47: BYTE,            // 0x47
    bEarLevel: BYTE,      // 0x48
    bVariant: BYTE,       // 0x49 (关键: 孔内已镶嵌物品数量 bSocketedItems!)
    szPlayerName: [16]u8, // 0x4A..0x5A
    wRuneWordIndex: WORD, // 0x5A..0x5C
    pOwnerInventory: ?*Inventory, // 0x5C..0x60
    pPrevItem: ?*UnitAny, // 0x60..0x64
    pNextItem: ?*UnitAny, // 0x64..0x68
    game_page: BYTE,      // 0x68 (页面: 1=物品栏, 4=方块, 5=大仓库原版, 7=动态放置大仓库)
    node_page: BYTE,      // 0x69 (1=网格容器)
};
```

#### (3) `ItemHeader` 解析缓存结构（`readItemHeader` 输出的 64 字节）
- `+0x00` (`DWORD`): 物品基础 Class ID
- `+0x04` (`WORD`): 物品 X 坐标
- `+0x06` (`WORD`): 物品 Y 坐标
- `+0x08` (`BYTE`): 所在页面容器
- `+0x0C` (`DWORD`): 物品标志位 `dwItemFlags`
- `+0x10` (`BYTE`): 装备槽位 `body_location`
- `+0x14` (`DWORD`): **`socket_count`（该物品拥有的孔内镶嵌物总数）**

---

## 三、 纯服务端无补丁插件开发设计模式与核心准则

### 1. 客户端“无感知状态同步”设计模式
纯服务端 Mod 的最大优势是玩家无需下载补丁，但最大的难点在于客户端与服务端的视觉状态同步。
- **隐藏与显现**：
  - 隐藏物品：必须发送 `Packet 0x0A`（仅从屏幕擦除 Unit ID），绝不能向客户端广播地面丢弃或光标拾取，否则客户端 UI 会弹起物品吸附在鼠标上。
  - 显现物品：必须调用 `0x0053ED50` 发送 `Packet 0x9C` Action 4。该函数不仅向客户端绘制物品，还会自动遍历并调用 `0x53ea50`，把孔内的符文逐一下发给客户端（Packet `0x13`）。
- **非侵入系统消息通道**：
  - 尽量不使用普通聊天消息（`Packet 0x14/0x15`），而应使用原版系统公告封包 `Packet 0x26`（类型 `0x04`），指定颜色如 `0x02`（套装绿色）。这种提示直接显示在屏幕上方，不污染聊天框，高亮醒目且绝对不会引发客户端弹窗崩溃。

### 2. 云原生与存盘脱耦架构准则
1. **原版 `.d2s` 的不可侵犯性**：
   - 不管服务端如何扩展（20 页大仓库、无限大箱子、暗金库等），**角色核心的主手武器、身上的极品防具、Page 1 的核心物品必须始终存放在原版的 `.d2s` 中**。
   - 这样即使插件配置变更、甚至彻底停用或服务器回滚，玩家的主力装备依然完好无损，不会发生全服删档或大面积死档灾难。
2. **原子文件写入（Atomic File Replacement）**：
   - 外置存档（如 `.stash`）写入时，绝不能直接打开原文件截断写入（`CREATE_ALWAYS`）。一旦写入过程中服务器断电或 Pod 被强制杀掉（OOM/Terminating），原存档将直接变为 0 字节损坏。
   - 正确做法：先完整写入同目录临时文件 `.stash.tmp`，刷盘关闭句柄后，使用 `MoveFileExA(..., MOVEFILE_REPLACE_EXISTING)` 原子重命名替换。
3. **安全卫士守则（Fail-Safe Guard）**：
   - 任何涉及读取/存储文件的模块，在执行保存前必须校验 `stash_loaded == true`。如果一个玩家刚进游戏，大仓库文件因为 IO 异常读取失败，插件**绝对禁止**在其退出时执行保存，否则会把空内存直接保存覆盖掉磁盘上的有效历史数据！

### 3. Zig 交叉编译与云原生部署流水线 (CI/CD)
- **极速交叉编译**：使用 Zig 编译 C/C++ 风格的底层 Windows PE DLL 时，仅需几秒：
  ```bash
  zig build -Doptimize=ReleaseSafe
  ```
  生成的 DLL 体积小巧（约 4.6MB 包含完整内联运行时），无任何 VC++ Runtime 依赖。
- **SSH/SFTP 自动化联调**：利用 Python 编写自动化部署脚本（Paramiko），集成：
  1. SFTP 上传 DLL、INI 与白名单；
  2. 自动赋予 777 权限并清理旧日志；
  3. 通过 `k3s kubectl rollout restart` 热重载 Pod；
  4. 自动抓取远程日志与 Wine 输出，在本地 IDE 控制台实现 10 秒闭环快速迭代。

---

## 四、 结语

暗黑破坏神 II 1.14d 作为经典的 32 位 x86 游戏服务端，其内存管理严密、调用约定交替（`stdcall`, `fastcall`, `thiscall`, 寄存器传参并存）。在纯服务端插件开发中，**每一次看似微小的属性丢失或客户端不同步，其背后都是内核内存实体链表与封包状态机的微观不一致所致**。

本次翻页大仓库开发中所验证和总结的这套**插槽物品挂载模型、双向快照存盘脱耦机制、以及调用约定规约**，可作为后续开发各类特色玩法（如大背包、暗金提取、符文合成增强、装备词缀重铸等插件）的宝贵基石。
