# 1.14d 储藏箱物品位流序列化、热替换与生命周期钩子调研报告

- **调研日期**：2026-12-25
- **对应议题**：`cfwnico/d2-server-mods#7`（父议题 `#6`）
- **调研目标**：针对纯服务端、客户端零补丁约束下的**虚拟多页储藏箱**架构，直接反汇编本地 1.14d 单体 `Game.exe`，实锤以下三组底层机制的精确虚拟地址（VA）、调用约定、结构体偏移、协议字节布局与安全边界：
  1. 原生 `.d2s` 物品位流编解码函数与嵌套镶嵌物无损序列化链路；
  2. 储藏箱（`page == 4`）内存热替换、UnitId 分配机制、客户端 S2C 同步安全边界及特殊物品校验；
  3. 玩家进房加载、开关储藏箱、原版 `.d2s` 定时存盘/退房存盘及异常断线/房间销毁的完整生命周期钩子与调用时序。
- **最高权威一手源**：`C:\Users\胡润迪\Desktop\D2\Game.exe`（Diablo II Lord of Destruction **1.14d** 单体合并程序，固定加载基址 `0x00400000`，关闭 ASLR；`.text` `0x00401000..0x006CB5A1`、`.rdata` `0x006CC000..0x00704A10`、`.data` `0x00705000..0x00994CA4`）
- **仓库参照来源**：`plugins/GLOSSARY.md`、`plugins/cube_enhance/src/d2engine.zig`、`plugins/rune_exchange/src/d2engine.zig`、`plugins/docs/research/npc-shop-ui-as-stash-feasibility.md`

---

## 一、核心结论（Executive Summary）

1. **物品无损序列化/反序列化完全可复用原生引擎函数（100% 无损）**：
   - 服务端可直接调用 `D2Common` 原生位流编码器 `0x006313E0`（`ITEMS_SerializeItem`，`__stdcall`，`ret 0x18`），传入 `bSaveHeader=1, bIncludeSocketed=1, bGamble=0`，单次调用即可将任意储藏箱物品（含全部词缀、无形、打孔、符文之语、刻名、数量、耐久、`(x, y)` 坐标与 `page=4`）**连同其全部嵌套镶嵌物**按连续字节对齐的 `"JM"` 位流无损序列化到缓冲区。
   - 还原时严格镜像原版 `SAVE_ReadItems`（`0x005335E0`）与 `ITEMS_DuplicateItem`（`0x0055A2A0`）：用 `0x0062E410` 解析父物品头部（取得 `nSocketedCount`），用 `0x00558CB0` 创建父物品 `UnitAny` 并还原全部属性与回复定时器，按 `nBytesRead` 推进偏移循环反序列化每个镶嵌子物品并嵌入父物品，若带 `ITEMFLAG_RUNEWORD (0x04000000)` 则调用 `0x0062BED0` 校验/重算符文之语属性。
2. **开箱原地热替换在零补丁客户端上完全安全——但严禁使用 S2C `0x0A` 卸载**：
   - **关键防崩实证**：客户端 S2C `0x0A`（`0x0045CC10 -> 0x00465EE0 -> 0x00465870 -> 0x004C1A70`）仅销毁客户端 `UnitAny`，**不会调用 `INVENTORY_RemoveItem (0x0063AD90)` 从 `pPlayer->pInventory` 与 `6×8` 网格矩阵中摘除指针**，若用于储藏箱换页必然导致网格残留悬空指针与 UAF 崩溃。
   - **唯一安全协议链**：必须先对当前页每件需卸载物品调用服务端 `0x0055E000`（`removePlayerItem`）——它先发送 **S2C `0x9D action=0x05`（`flags=0x20` `ITEMUPDATE_DESTROY`）**，再移除服务端节点并递归释放全部镶嵌子物品；客户端 `0x004C2C80` 收到后依次完成：① `0x0063AD90` 清空 `6×8` 网格与链表、② **`0x00487990` 无条件清空悬停 Tooltip 指针 `[0x007BCBF4]`**（彻底杜绝悬停崩溃）、③ `0x00465EE0 -> 0x004C1A70 -> 0x00466CB0` 销毁父子客户端单位。全部卸载完成后，再加载目标页物品并调用 `0x0053ED50` 下发 **S2C `0x9C action=0x04`**（自动经 `0x0053EA50` 附发每个镶嵌物的 **S2C `0x9D action=0x13`**）。
   - **UnitId 永不复用**：服务端 `0x00552EE0` 对 `UNIT_ITEM` 维护单调递增 32 位计数器 `D2GameStrc+0xA0`（`1..0xFFFFFFFE`），重载出的物品天然获得全新 `dwUnitId`，零 ID 碰撞风险。
   - **特殊物品边界**：引擎唯一携带校验 `0x0055CC90`（毁灭/火炬/基德 `carry1`、任务物品、赫拉迪克方块）仅在拾取/交易/商店发奖时扫描当前在线的 `pPlayer->pInventory`，不会在 `PutItemInInv (0x00560200)` 执行。若允许此类物品存入**扩展页**，切回**基础页**后玩家可再拾取第二件导致双持。工程上应禁止 `carry1` 唯一护身符、任务物品与赫拉迪克方块进入**扩展页**（或同步拦截 `0x0055CC90`）。
3. **全链路生命周期钩子高度收敛，防 `.d2s` 污染与防回档有唯一黄金收口点**：
   - 玩家进房 `.d2s` 加载完成点：`0x00539760`（`CLIENTS_JoinGame`）内 `0x005345A0`（`SAVE_LoadCharacter`）返回 `0` 后；此时 `pPlayer->pInventory` 与**模式隔离域**字段（`D2GameStrc+0x70`、`+0x74`、`D2ClientStrc+0x0A`）均已完全就绪。
   - 开箱/关箱：`0x00564CD0`（可写表项 `0x00732D98`，发 S2C `0x77 0x10`）捕获开箱；C2S `0x4F`（`0x006E0F90 -> 0x0054C7C0 -> 0x00564D50`）`buttonId=0x12` 捕获按钮关箱，同时需监控 `0x00554190`（`SUNIT_ClearInteract`，含 `0x005BF0C0` 强关箱 S2C `0x77 0x11` 等 29 处调用）覆盖走开/死亡/开方块等隐式关箱。
   - 原版 `.d2s` 所有存盘路径（定时自动存盘 `0x0052D440 -> 0x0052CA10`、超时断线 `0x0052D350`、正常退房/异常掉线 `0x00539DA0 -> 0x0052C900`、硬核死亡 `0x0057FCA0`、跨幕 `0x0052E2A0`）**100% 汇聚到 `0x00532400`（`SAVE_SavePlayer`）与 `0x00569AD0`（`SAVE_SerializeCharacter`）**。在此处拦截并确保写入 `.d2s` 字节流的始终是**基础页**（剥离**翻页令牌**）且同步落盘当前**扩展页**，即可从根本上保证原版 `.d2s` 永不被污染且停用插件后**基础页**完整可读。

---

## 二、问题 1：物品无损位流序列化与反序列化（`Game.exe` 1.14d 实锤）

### 2.1 核心编解码函数签名与调用约定

| 虚拟地址 (VA) | 推断符号名 | 调用约定与栈平衡 | 参数与返回值 |
| :--- | :--- | :--- | :--- |
| `0x006313E0` | `ITEMS_SerializeItem` | `__stdcall` (`ret 0x18`) | `(UnitAny* pItem, uint8_t* pBuf, size_t nBufSize, BOOL bSaveHeader, BOOL bIncludeSocketed, BOOL bGamble) -> uint32_t nBytesWritten`（缓冲区溢出返回 `0`） |
| `0x006312B0` | `ITEMS_SerializeItem_Impl` | `__fastcall` + 3 栈参 (`ret 0x0C`) | `ECX=pItem, EDX=BitStream* pBs, [esp+4]=bSaveHeader, [esp+8]=bIncludeSocketed, [esp+C]=bGamble -> uint32_t nBytesWritten` |
| `0x0062FFF0` | `ITEMS_SerializeFullItem` | `__stdcall` (`ret 0x10`) | `(UnitAny* pItem, BitStream* pBs, BOOL bSaveHeader, BOOL bGamble)`，序列化完整非简易物品全部字段 |
| `0x0062AF80` | `ITEMS_SerializeCompactItem` | 自定义寄存器 (`ret 0x04`) | `EAX=pItem, EBX=BitStream* pBs, [esp+4]=bSaveHeader`，序列化简易物品（药水/符文/宝石/卷轴/钥匙等 `pItemsTxt->bCompactSave != 0`） |
| `0x0062E410` | `ITEMS_DecodeHeader` | `__stdcall` (`ret 0x10`) | `(const uint8_t* pBuf, size_t nBufSize, BOOL bSaveHeader, ItemHeader* pOutHeader) -> BOOL`（内部固定以版本号 `0x60` 转发 `0x0062AE20`） |
| `0x0062AE20` | `ITEMS_DecodeHeader_Ex` | `__stdcall` (`ret 0x14`) | `(const uint8_t* pBuf, size_t nBufSize, BOOL bSaveHeader, ItemHeader* pOutHeader, uint32_t dwSaveVersion) -> BOOL` |
| `0x00558CB0` | `D2GAME_DeserializeItem` | `__fastcall` + 6 栈参 (`ret 0x18`) | `ECX=pGame, EDX=pRoom(储藏箱传0), [esp+4]=pBuf, [esp+8]=nBufSize, [esp+C]=bSaveHeader(1), [esp+10]=pHeader, [esp+14]=uint32_t* pBytesRead, [esp+18]=dwSaveVersion(0x60) -> UnitAny* pItem` |
| `0x0062E430` | `ITEMS_DeserializeItem` | `__stdcall` (`ret 0x1C`) | `(UnitAny* pItem, const uint8_t* pBuf, size_t nBufSize, BOOL bSaveHeader, BOOL bClientMode(0), uint32_t dwSaveVersion(0x60), uint32_t* pOutError) -> uint32_t nBytesRead` |
| `0x00410E40` | `BitStream_Init` | `__stdcall` (`ret 0x0C`) | `(BitStream* pBs, uint8_t* pBuf, size_t nBytes)`；结构体 20 字节：`+0x00 pCur, +0x04 nMaxBits, +0x08 nBytePos, +0x0C nBitPos, +0x10 bOverflow` |
| `0x00410E90` | `BitStream_GetByteSize` | `__stdcall` (`ret 0x04`) | `(BitStream* pBs) -> uint32_t`（`nBytePos + (nBitPos != 0 ? 1 : 0)`） |
| `0x00411070` | `BitStream_AlignToByte` | `__stdcall` (`ret 0x04`) | `(BitStream* pBs)`：若 `nBitPos != 0` 则前进至下一字节边界并清零新字节 |

### 2.2 序列化细节：`bSaveHeader` 差异与 100% 无损字段核验

反汇编 `0x006312B0`（`0x00631312..0x00631382`）与 `0x0062FFF0`（`0x0063004C..0x00630275`）确认：

1. **`bSaveHeader == 1`（`.d2s` 存档模式）vs `bSaveHeader == 0`（S2C `0x9C` 网络包模式）的关键差异**：
   - `0x00631333..0x00631353`：
     - 当 `bSaveHeader == 1` 时，先写入 16 位魔数 `0x4D4A`（ASCII `"JM"`），并**保留全部 `dwItemFlags`**（仅清除内存临时位 `0x00080000` 并置位 `0x00800000`）。
     - 当 `bSaveHeader == 0` 时，不写 `"JM"`；若物品**未辨识**（`!(dwItemFlags & 0x10)`），`0x0063134D` 会**主动抹除 `ITEMFLAG_SOCKETED (0x0800)`**（防止向客户端提前泄露未辨识装备的打孔状态）！
   - **结论**：持久化**扩展页**数据时**必须传 `bSaveHeader = 1, bIncludeSocketed = 1, bGamble = 0`**，绝不可传 `bSaveHeader = 0`。
2. **全字段无损覆写核验**（对照 `0x0062FFF0` 与 `0x0062E430`）：
   - **格式与定位**：10 位 `wItemFormat`（`ItemData+0x30`）、3 位 `dwMode`（储藏箱物品恒为 `0`）、4 位 `body_location`（`ItemData+0x44`）、4 位 `x`（`0..15`，`0x00630100..0x0063013F`）、4 位 `y`（`0..15`，`0x0063016E..0x006301AD`）、3 位 `page + 1`（`0x006301C2..0x006301E5` 读 `ItemData+0x45` 加 `1`，储藏箱 `page=4` 编为 `5`，解码端 `0x0062AEC4` 执行 `sub al, 1` 还原为 `4`）。
   - **基础标识**：32 位物品代码（4 字节 `ItemsTxt+0x80`，耳朵特判 `"ear "`）、3 位已镶嵌数量（`nSocketedCount`，仅非简易物品写入）。
   - **完整属性**：32 位 `dwUnitId`/种子、`dwItemLevel`、4 位品质（普通/超强/魔法/套装/亮金/暗金/手工）、变体贴图、自动词缀、魔法/亮金/手工前后缀、暗金/套装 `dwFileIndex`、**无形标志**（`ITEMFLAG_ETHEREAL 0x400000` 在 32 位 `dwItemFlags` 中）、**自定义刻名**（`ITEMFLAG_PERSONALIZED 0x100` 写入 16 字节 `szPlayerName`）、**符文之语**（`ITEMFLAG_RUNEWORD 0x04000000` 写入 12 位 `wRuneWordIndex` + 4 位保留位）、防御值、**耐久与最大耐久**、**堆叠数量**（含箭矢/投掷物/书/钥匙）、打孔总数、完整基础 `StatList (flags=0x40)`、套装奖励 `StatList` 及符文之语 `StatList`。
   - **反序列化附带行为（`0x00558CB0`）**：
     - `0x00558D01` 调用 `0x00555230`（`SUNIT_AllocUnit`）分配全新服务端 `UnitAny` 与单调递增的 `dwUnitId`；
     - `0x00558D23` 调用 `0x0062E430` 完整解码；若返回 `0` 或 `*pOutError != 0`，立即调用 `0x00555600` 回收单位并返回 `NULL`（无内存泄漏）；
     - `0x00558D37..0x00558D4C` 置 `0x80000` 并清 `0x2000` 标志；
     - `0x00558D55` 调用 `0x00558530`（读取 stat `0xFC` 自动回复耐久并注册定时器）与 `0x00558D5E` 调用 `0x00558580`（读取 stat `0xFD` 自动回复数量并注册定时器），**完整保留无形自动回复装备（如泰坦的复仇、流亡盾）的回复行为**。

### 2.3 嵌套镶嵌物（宝石/符文/珠宝）与单件缓冲区上限

1. **序列化：父子逐件连续字节对齐位流**：
   - 在 `0x006312B0` 末尾（`0x00631382..0x006313CE`）：当 `bGamble == 0 && bIncludeSocketed != 0` 且 `pItem->pInventory != NULL` 时，函数自动遍历 `pItem->pInventory` 中的每一个镶嵌子物品（`0x0063B2C0` → `0x0063DFD0` → `0x0063DFA0`），在每个子物品前调用 **`0x00411070`（`BitStream_AlignToByte`）**，再递归调用 `0x006312B0` 将子物品（自带 `"JM"` 魔数头）紧接写入同一缓冲区！
   - 因此，对一件 6 孔镶满珠宝/符文的装备调用一次 `0x006313E0(pItem, buf, bufSize, 1, 1, 0)`，输出即为一个连续块：`[父物品 JM 位流][子物品1 JM 位流]...[子物品N JM 位流]`，返回值为**整个父子组的总字节数**。
2. **反序列化：按 `ItemHeader+0x14`（`nSocketedCount`）逐件消费同一缓冲**：
   - `ItemHeader`（大小至少 `0x28` 字节，由 `0x0062E410` 填充）已实锤布局如下：
     - `+0x00` (`u32`): `dwTxtFileNo`（物品 ClassID，由 `0x00633680` 从 4 字节代码转换）
     - `+0x04` (`u16`): `wPosX`（储藏箱格 `X` 坐标 `0..5`）
     - `+0x06` (`u16`): `wPosY`（储藏箱格 `Y` 坐标 `0..7`）
     - `+0x08` (`u8`): `nMode`（储藏箱为 `0`；已镶嵌子物品为 `6`）
     - `+0x0C` (`u32`): `dwItemFlags`
     - `+0x10` (`u8`): `nPage`（`ItemData+0x45`，储藏箱为 `4`）
     - `+0x11` (`u8`): `nBodyLoc`
     - `+0x14` (`u32`): **`nSocketedCount`**（紧随其后的镶嵌子物品件数 `0..6`）
   - 反序列化循环（与原版 `SAVE_ReadItems` `0x00533624..0x005337AE` 及 `ITEMS_DuplicateItem` `0x0055A2F9..0x0055A41C` 完全一致）：
     1. 调 `0x0062E410(pCur, nRemain, 1, &hdr)` 解父头，记下 `nSockets = hdr.nSocketedCount`；
     2. 调 `0x00558CB0(pGame, NULL, pCur, nRemain, 1, &hdr, &nConsumed, 0x60)` 创建父物品 `pParent`，`pCur += nConsumed; nRemain -= nConsumed`；
     3. 先将 `pParent` 放入玩家储藏箱（`0x00531210` 或 `0x00624690(pParent, 4)` + `0x00560200`）；
     4. 若 `nSockets > 0`，循环 `nSockets` 次：调 `0x0062E410` + `0x00558CB0` 创建子物品 `pGem`，推进 `pCur`/`nRemain`，调 `0x00624690(pGem, 4)` 再调 **`0x00562660`**（或 `0x00531210` `mode==6` 分支）将 `pGem` 嵌入 `pParent`；
     5. 全部子物品嵌入完毕后，若 `ITEMS_GetFlags(pParent) & 0x04000000`（`ITEMFLAG_RUNEWORD`，`0x0053378F`），调用 **`0x0062BED0(pParent)`**（`ITEMS_UpdateRuneword`）验证符文之语；若返回 `0`（不合法或未触发），原版调用 `0x00563470` 回退清理。
3. **缓冲区上限实证**：
   - 网络层单件上限：S2C `0x9C`（`0x0053EB86`）与 S2C `0x9D`（`0x0053CF7F`）的位流缓冲区固定为 **`0xF4`（244 字节）**，整包硬断言 `<= 0xFC`（252 字节；注：网络包调用 `0x006313E0` 时 `bIncludeSocketed=0`，不含镶嵌子件）。
   - 服务端父子整组上限：`SUnitInactive`（`0x00541B3F`）与 `ITEMS_DuplicateItem`（`0x0055A2D4`）为父物品+最多 6 颗镶嵌物分配 **`0x400`（1,024 字节）** 栈缓冲；`SAVE_WriteItems`（`0x0053188A`）分配 **`0x2000`（8,192 字节）**。
   - **溢出安全性**：`BitStream_WriteBits`（`0x00410EB0`，`0x00410EC9..0x00410EE8`）在每次写入前严格比较 `(bytePos*8 + bitPos + nBits) > nMaxBits`，超界立即置 `[pBs+0x10] = 1` 并停止写内存（绝不越界写堆/栈），`0x006313E0` 检测 `[ebp-4] != 0` 后返回 `0`。建议**扩展页**单件（含镶嵌物）序列化缓冲区设为 **`2048` 字节**（`0x800`，足以覆盖极端 6 孔满属性珠宝装备并留出 2 倍安全余量）。

---

## 三、问题 2：储藏箱内存热替换、客户端同步与特殊物品边界

### 3.1 卸载与重载核心引擎函数清单

| 步骤 | 1.14d VA | 函数语义 | 调用约定与关键行为 |
| :--- | :--- | :--- | :--- |
| 遍历物品 | `0x0063B2C0` / `0x0063DFD0` / `0x0063DFA0` | `INVENTORY_GetFirstNode` / `GetItemFromNode` / `GetNextNode` | `__stdcall`；过滤条件：`pItem->dwType == 4 && pItem->dwMode == 0 && pItemData->item_location (ItemData+0x45) == 4`（须先快照指针数组再逐件卸载，避免边遍历边修改链表） |
| **安全卸载 + 通知客户端** | **`0x0055E000`** | `ITEMMODE_RemoveItemFromPlayerInventory` (`removePlayerItem`) | **自定义寄存器**：`ESI=pPlayer, EDI=pItem, [esp+4]=pGame`（`ret 4`）。内部严格按序执行：① `0x0053D010 -> 0x0053CEF0` 发送 **S2C `0x9D action=0x05`（`flags=0x20`）**；② `0x0055DF10 -> 0x0063AD90` 从 `pPlayer->pInventory` 摘链并清零 `6×8` 网格；③ `0x00557FD0 -> 0x00555600 -> 0x00557EE0 -> 0x00555AE0` 销毁服务端 `UnitAny` 并**自动递归销毁全部镶嵌子物品与 `pItem->pInventory`** |
| 反序列化创建 | `0x00558CB0` | `D2GAME_DeserializeItem` | 见 2.1；内调 `0x00555230 -> 0x00552EE0` 分配全新 `dwUnitId` |
| 置入储藏箱 | `0x00560200` | `ITEMMODE_PutItemInInv` | `ECX=szFile, EDX=nLine`，8 个栈参：`[pGame, pPlayer, dwItemId, nPosX, nPosY, bFindFreeSpace(0), bUpdateClient(0/1), pInv(0)]`（`ret 0x20`）。调用前须先 `0x00624690(pItem, 4)` 置 `dwMode=4` 并 `0x00628280(pItem, 4)` 置 `page=4`；函数内部 `0x00560327` 对 `page==4` **自动跳过 `0x0055C270` 护身符被动属性挂载** |
| 嵌入镶嵌子件 | `0x00562660` | `ITEMMODE_InsertSocketedItem` | `ECX=pGame, EDX=pPlayer`，栈参 `[dwGemGuid, dwParentGuid, &outErr, 0, 0, 0, 0]`（`ret 0x1C`）；创建/复用 `pParent->pInventory`、写入子物品并叠加属性。亦可复用 `0x00531210`（`SAVE_PlaceItem`）的 `mode==6` 分支 |
| **通知客户端新增** | **`0x0053ED50`** | `SCMD_SendAddItemToStorage` | `__fastcall` + 2 栈参：`ECX=pClient, EDX=pPlayer, [esp+4]=pItem, [esp+8]=0`（`ret 8`）。内部调 `0x0053EAE0` 发送 **S2C `0x9C action=0x04`**，并随即自动调用 **`0x0053EA50`** 遍历 `pItem->pInventory` 为每个镶嵌子物品发送 **S2C `0x9D action=0x13`（`UPDATEINSOCKET`）** |

> **关于 `bUpdateClient` 参数的即时刷新选择**：若 `0x00560200` 传入 `bUpdateClient = 1`，它会调用 `0x0063CC70`（`INVENTORY_AddItemToUpdateQueue`），延迟到本帧服务端 `0x00597890`（`CLIENTS_FlushInventoryUpdates`）统一刷出；若在**翻页热替换**时传入 `bUpdateClient = 0`（或待全部镶嵌子物品都挂接完毕后）再显式调用 `0x0053ED50`，可精确控制**全部卸载包（`0x9D 0x05`）→ 全部加载包（`0x9C 0x04` + `0x9D 0x13`）**的严格先后到达顺序，且避免在子物品尚未挂载完时提前触发单件同步。

### 3.2 开箱原地切页的零补丁客户端（`D2Client`）安全实证

直接反汇编客户端 `D2Client` 对 S2C `0x0A`、`0x9C`、`0x9D` 的完整处理代码，逐项排查四大潜在崩溃根因：

| 风险项 | 1.14d `D2Client` 实锤行为 | 安全结论与强制约束 |
| :--- | :--- | :--- |
| **1. 用 S2C `0x0A` 移除储藏箱物品（致命陷阱！）** | `0x0045CC10`（S2C `0x0A`）→ `0x00465EE0` → `0x00465E80` → `0x00465870` → `0x004C1A70`：仅销毁该物品的镶嵌子件并释放 `UnitAny`（`0x00620300`），**全程从未调用 `INVENTORY_RemoveItem (0x0063AD90)`**！这会导致客户端 `pPlayer->pInventory` 链表与 `6×8` 网格矩阵（`pGrids[4]->ppItems`）残留指向已释放内存的悬空指针，下一帧绘制箱子或新物品入格必崩（UAF）！ | **绝对禁止使用 S2C `0x0A` 卸载储藏箱物品**；必须走 **`0x0055E000` 发出的 S2C `0x9D action=0x05`（`flags=0x20`）**（注：S2C `0x9C` 的 `action=0x05` 在 `0x0045EB4A` 直接触发引擎致命断言退出，不可误用 `0x9C`） |
| **2. 悬停 Tooltip 指针 `[0x007BCBF4]` 悬空** | 客户端 S2C `0x9D action=0x05`（`0x004C2C80`）在 `0x004C2D10` 调 `0x0063AD90 -> 0x0063AAF0 -> 0x0063A970` 清空 `6×8` 网格与链表后，**在 `0x004C2D74` 强制调用 `0x00487990`**，无条件清零 `[0x007BCBF4]`（悬停物品指针）、`[0x007BCBF8]`、`[0x007BCBE4]`、`[0x007BCBE8]` 并重置 `[0x00721E3C..0x00721E50] = -1`；随后 `0x004C2E3A..0x004C2E42` 因 `flags & 0x20` 调 `0x00465EE0 -> 0x004C1A70 -> 0x00466CB0` 干净销毁父物品及其所有镶嵌子客户端单位。 | **100% 安全，无悬空 Tooltip 崩溃风险**，即使玩家鼠标正悬停在被切走页的装备或**翻页令牌**上 |
| **3. 坐标重叠冲突** | 客户端 S2C `0x9C action=0x04`（`0x004C2AD0`）→ `0x004C2970` → `0x0063BCC0` → `0x0063AFD0` → `0x0063A8A0` 会逐格检查 `grid->ppItems[y*w + x] == NULL`；只要任意目标格非空，`0x0063A8A0` 返回 `0` 导致新物品隐身（仅存在于单位表但未入网格）。 | **必须严格两阶段发包**：Phase 1 先对所有需卸载旧页物品完成 `0x0055E000`（全部 `0x9D 0x05` 先入 TCP 发送队列）；Phase 2 再加载并发送目标页全部 `0x9C 0x04` + `0x9D 0x13`。同 TCP 连接保序到达，客户端入格时 `6×8` 网格必为全空 |
| **4. 旧 UnitId 残留 / 复用冲突** | 服务端 `0x00552EE0`（被 `0x00555230` 调用）从 `D2GameStrc + 0x90 + eUnitType*4`（`UNIT_ITEM` 为 `D2GameStrc + 0xA0`）执行 `++counter`（跳过 `0` 与 `0xFFFFFFFF`，周期 $2^{32}-2 \approx 4.29 \times 10^9$），**房间内永不复用已销毁的 `dwUnitId`**。客户端 S2C `0x9C 0x04` 在 `0x004C2B01` 查表未命中旧 ID，直接走 `0x004C2C17`（`0x004C0F20`）创建全新客户端单位。 | **零 UnitId 冲突**；此外，由于单页最多 48 件（含满镶嵌约几十~百余封包，远低于单帧网络缓冲上限），且全部卸载/新增包在同一次服务帧内连续发出，客户端在同一网络泵周期内消化完毕，视觉上表现为单帧瞬切无闪烁 |

> **光标持物边界**：`pPlayer->pInventory->pCursorItem`（`Inventory+0x20`）的 `dwMode == 4`（`ITEMMODE_ONCURSOR`）、`page == 0xFF`，不命中 `dwMode == 0 && page == 4` 的储藏箱过滤条件，切页时不会被误卸。建议在玩家触发**翻页令牌**时若光标正持物则允许或拒绝翻页由上层策略统一裁定，同时确保**翻页令牌**本身被服务端拦截在点击阶段（C2S `0x19` 抓起前或 `0x1F` 交换前），永不落入玩家光标或背包。

### 3.3 特殊物品引擎校验边界（唯一暗金护身符 / 任务物品 / 赫拉迪克方块）

反汇编 `0x0055CC90`（`ITEMS_CanPlayerCarryItem`）与 `0x0055CA40`（`ITEMS_HasDuplicateCarryOneOrQuest`）实锤如下：

1. **校验逻辑**：
   - **唯一暗金护身符（`carry1`：毁灭、地狱火炬、基德的运气）**：`0x0055CCE3..0x0055CD1C` 检查 `dwQuality == 7`（暗金）且 `UniqueItemsTxt + 0x2C` 的 `carry1` 标志位（掩码 `[0x006CE270]`）非零时，调用 `0x0055CA40` 扫描 `pPlayer->pInventory`（除商人页 `page == 1` 外的背包/方块/储藏箱全部物品），若已存在相同 `dwFileIndex` 则拒绝获得。
   - **任务物品与赫拉迪克方块**：`0x0055CD24..0x0055CE35` 检查 `pItemsTxt->bQuest`（`+0x12A`）非零的物品（包括赫拉迪克方块 `"box "` = `0x20786F62`、A2 赫拉迪克之杖/护身符、A3 玉雕像/吉得宾/卡里姆部件/灵魂石、A4 熔炉锤等），结合任务进度位与 `0x0055CA40` 防止重复持有。
2. **仅 4 处调用点（核心安全盲区！）**：
   - `0x0055CC90` 全服仅有 4 个调用点：`0x0055CF50`（地面拾取）、`0x00562F30` / `0x00563560`（任务/NPC 授予或购买）、`0x005672D0`（玩家间交易确认）。
   - **`PutItemInInv`（`0x00560200`）与 `SAVE_ReadItems`（`0x005335E0`）均不调用 `0x0055CC90`！**
3. **对虚拟多页储藏箱的工程约束**：
   - 若一件毁灭/火炬/基德/赫拉迪克方块/任务物品被存放于某**扩展页**并被卸出 `pPlayer->pInventory`，原版引擎在玩家位于**基础页**时会判定玩家未持有该物品，从而允许玩家从地面拾取或交易获得**第二件**；随后切回该**扩展页**时，`0x00560200` 不会阻止两件同名 `carry1` 护身符或两个赫拉迪克方块同时进入 `pPlayer->pInventory`（客户端虽不崩，但会破坏原版唯一携带规则，且多方块会导致 `UI_CUBE` 状态错乱）。
   - **强烈建议的硬边界策略**：在储藏箱切页卸载或 C2S `0x18`/`0x1F` 放入**扩展页**时，服务端直接拒绝以下三类物品进入**扩展页**（仅允许存放于**基础页**或背包，并发送聊天提示）：
     - `dwQuality == 7 && (pUniqueItemsTxt->dwCarry1Mask)`（毁灭、地狱火炬、基德的运气）；
     - `pItemsTxt->bQuest != 0`（全部任务物品，自然包含赫拉迪克方块 `"box "`）。
   - 该策略零 Hook 侵入、100% 保持原版唯一携带规则与任务进度一致性。

---

## 四、问题 3：关键生命周期钩子与调用时序（`Game.exe` 1.14d 实锤）

### 4.1 生命周期完整时序图

```mermaid
sequenceDiagram
    participant Net as D2GS / Client
    participant Engine as Game.exe (D2Game)
    participant Plugin as 虚拟多页储藏箱插件
    participant ExtDB as 扩展页外部存储

    Note over Net,ExtDB: 1. 玩家进房 & .d2s 加载完成
    Net->>Engine: 进房握手 -> CLIENTS_JoinGame (0x00539760)
    Engine->>Engine: SAVE_LoadCharacter (0x005345A0) -> SAVE_ReadItems (0x005335E0)
    Note right of Engine: 此时 pPlayer->pInventory 已完整就绪(基础页)
    Engine->>Plugin: [Hook 1] 0x005345A0 返回 0 后
    Plugin->>ExtDB: 按 模式隔离域 + 账号/角色 加载扩展页元信息(保持当前页=基础页)
    Engine->>Net: CLIENTS_FlushInventoryUpdates (0x00597890 @ 0x0053992D)

    Note over Net,ExtDB: 2. 打开/操作/关闭储藏箱
    Net->>Engine: 点击城内储藏箱 -> STASH_Open (0x00564CD0, 表项 0x00732D98)
    Engine->>Plugin: [Hook 2] 0x00732D98 (开箱前/后)
    Engine->>Net: SCMD_SendUiAction (0x0053CAB0, dl=0x10) 打开 UI_STASH
    Plugin->>Net: 注入/维持 翻页令牌 & 聊天提示当前页码
    Net->>Engine: 关闭按钮 C2S 0x4F(0x12) -> 0x00564D50 / 或隐式关闭 0x00554190
    Engine->>Plugin: [Hook 3] 关箱清理/必要时落盘扩展页

    Note over Net,ExtDB: 3. 定时自动存盘 / 退房存盘 / 异常断线
    Engine->>Engine: 定时 0x0052D440(8192帧) / 超时 0x0052D350 / 退房 0x00539DA0->0x0052C900
    Engine->>Plugin: [Hook 4] 拦截 SAVE_SavePlayer (0x00532400) 或 SAVE_SerializeCharacter (0x00569AD0)
    Plugin->>ExtDB: 若当前在扩展页: 序列化并原子落盘当前扩展页
    Plugin->>Engine: 确保仅 基础页(无翻页令牌) 被写入 .d2s 字节流
    Engine->>Net: 0x00531EB0 -> fpSaveDatabaseCharacter ([0x00883D50]+0x0C) 回传 d2gs.dll

    Note over Net,ExtDB: 4. 玩家移除与房间销毁
    Engine->>Plugin: [Hook 5] CLIENTS_RemoveClientFromGame (0x00539DA0) 释放玩家会话状态
    Engine->>Plugin: [Hook 6] GAME_DestroyGame (0x0052E770) 释放房间级状态
```

### 4.2 阶段 1：玩家进房 & `.d2s` 角色数据加载完成

- **完整调用链**：
  `0x00539760`（`CLIENTS_JoinGame`，被 `0x00530190`/`0x0053A2F0`/`0x0053A420` 调用）
  → `0x00539804`: `call 0x005345A0`（`SAVE_LoadCharacter`）
  → `0x005345FB`: `call 0x00534520`（联机/Battle.net `d2gs.dll` 路径，或单机 `0x005344B0 -> 0x005343A0`）
  → `0x0053455E`: `call 0x00534330`（校验 `.d2s` 魔数 `0xAA55AA55` 及版本 `> 0x5B`）
  → `0x00534387`: `call 0x0056B180`（1.10+ `.d2s` 版本 `0x60` 解析总入口）
  → `0x005337F0` → `0x005335E0`（`SAVE_ReadItems`，全部背包/装备/方块/储藏箱物品及镶嵌物反序列化并插入 `pPlayer->pInventory`）。
- **精确就绪时机**：
  - `0x005345A0`（`ECX=pGame, EDX=pClient, stack=[szCharName, bLoad, &pOutPlayer, ...]`）返回 `0`（`0x0053980F`）时，`*pOutPlayer`（即 `CLIENTS_JoinGame` 中的 `[ebp-4]`）及其 `pPlayer->pInventory` **已经 100% 构建完毕**（包含**基础页**全部物品）。
  - 紧随其后在 `0x00539846..0x005398E8`，引擎校验角色与房间的**模式隔离域**兼容性，随后在 `0x0053992D` 调用 `0x00597890`（`CLIENTS_FlushInventoryUpdates`）向客户端推送初始物品列表。
  - **推荐挂钩点**：在 `0x005345A0` 返回后（或 `0x00539760` 返回前）初始化该玩家的**虚拟多页储藏箱**会话状态（初始活跃页 = 第 1 页**基础页**）。
- **模式隔离域（Mode Isolation Scope）1.14d 实锤字段偏移**（均已从 `0x00539846..0x005398E8`、`0x0052C998`、`0x0053FD40` 核验）：
  - **资料片 / 经典版**：`D2GameStrc + 0x70`（`u32 bExpansion`，`0=Classic, 1=LoD`），对应 `D2ClientStrc + 0x0A`（`u16 wCharFlags`）的 bit `0x20`。
  - **普通 / 硬核**：`D2ClientStrc + 0x0A`（`u16 wCharFlags`）的 bit `0x04`（`CHARFLAG_HARDCORE`；bit `0x08` 为已阵亡硬核角色）；房间侧可查 `GAME_GetFlags`（`0x0053FD40`，读取 `[pGame+0x1D28]+0x08`）的 bit `0x800`（`0x005398A3`）。
  - **天梯 / 非天梯**：`D2GameStrc + 0x74`（`u32 dwLadderType`，非 0 为天梯房间，`0x0052C998` 实证）。
  - **账号与角色名**：`D2ClientStrc + 0x1D`（`szAccountName`）、`PlayerData + 0x00`（`szName`，`PlayerData + 0x9C` 为 `pClient`）。

### 4.3 阶段 2：打开储藏箱与关闭储藏箱

1. **打开储藏箱（唯一服务端入口）**：
   - **`0x00564CD0`（`STASH_Open`）**，位于 `.data` 段可写对象交互函数表槽位 **`0x00732D98`**（可直接像 C2S 封包表一样 4 字节原子链式替换，无需破坏函数序言！）。
   - 调用约定：`__fastcall`（`ECX = D2ObjOperateFnStrc*`：`+0x00 pGame, +0x04 pObject(dwTxtFileNo==0x10B), +0x08 pPlayer, +0x10 dwObjClassId==0x10B`）。
   - 执行序列：① 校验玩家与箱子均在城内（`0x0061AB00`）；② 调 `0x00554120(pPlayer, 2, pStash->dwUnitId)` 记录玩家交互态（写入 `pPlayer+0x64 = dwStashId, +0x68 = 2, +0x6C = 1`）；③ 调 **`0x0053CAB0(pClient, 0x10)`** 发送 **S2C `0x77 action=0x10`** 推开客户端 `UI_STASH`；④ 调 `0x0055FA40(pGame, pPlayer)`。
2. **关闭储藏箱（显式按钮 + 隐式终止全覆盖）**：
   - **显式点击关闭按钮**：客户端发送 **C2S `0x4F`**（7 字节 `[0x4F, u16 buttonId, u16 argHi, u16 argLo]`）→ 封包表 `0x006E0F90` → `0x0054C7C0` → `0x00568060` → 当 `buttonId ∈ {0x12, 0x13, 0x14}` 且当前交互类型 `== 2`（`UNIT_OBJECT`）时调 **`0x00564D50`（`STASH_HandleButton`）**：
     - `buttonId == 0x12`（`0x00564EC7`）：关闭储藏箱，调 `0x00554190(pPlayer)` 清除交互态并调 `0x0055FA40`；
     - `buttonId == 0x13`（`0x00564E63`）：从箱子取出金币（`STAT_GOLDBANK=0x0F -> STAT_GOLD=0x0E`）；
     - `buttonId == 0x14`（`0x00564DD6`）：向箱子存入金币（`STAT_GOLD=0x0E -> STAT_GOLDBANK=0x0F`）。
   - **服务端强制关箱（S2C `0x77 action=0x11`）**：全服唯一发送点为 **`0x005BF0C0`**（玩家在开箱期间右键打开赫拉迪克方块时触发），内部先后调 `0x00554190`、`0x0055FA40` 与 `0x0053CAB0(pClient, 0x11)`。
   - **隐式关箱（走开 / 传送 / 死亡 / 交易 / 断线）**：客户端不会补发 C2S `0x4F 0x12`，而是由服务端在多达 **29 处**调用 **`0x00554190`（`SUNIT_ClearInteract`，`__stdcall(UnitAny* pPlayer)`）** 清除 `pPlayer+0x64..0x6C`。
   - **重要工程启示**：判断玩家“当前是否正开着储藏箱”可直接调用 `0x00554100(pPlayer, &outType, &outId)` 检查返回非 0 且 `outType == 2` 且对应对象 `dwTxtFileNo == 0x10B`；监听 `0x00554190`（或同时监听 C2S `0x4F 0x12` + `0x00554190`）即可 100% 捕获所有显式与隐式关箱事件。

### 4.4 阶段 3：原版 `.d2s` 定时自动存盘、退房存盘与 `d2gs.dll` 回传链

1. **全服所有 `.d2s` 存盘触发源均汇聚于 `0x00532400`（`SAVE_SavePlayer`）**：
   - **调用约定**：`__fastcall(ECX=pGame, EDX=pPlayer)` + 2 栈参 `[const char* szCharName, BOOL bQuit]`（`ret 0x08`）。
   - **全部 8 处调用点（穷举实锤）**：
     1. **`0x0052CA10`（`SAVE_SaveAllClientsInGame`，@ `0x0052CA5A`）**：
        - 被 **`0x0052D440`（`GAME_UpdateClients`）** 定时自动存盘触发：在 `0x0052D45C` 执行 `and eax, 0x80001FFF`（即 `pGame->dwGameFrame % 8192 == 0`，原版约 5.46 分钟；注：`jaenster/d2-dedicated-server` 的 `autosave.zig` 会把此处掩码改写为 `0x800001FF` 即 512 帧 ≈ 20.5 秒！）；
        - 被 `0x005303D0`（`NET_D2GS` 正常退房 `C2S 0x69` / 踢人前全房存盘，@ `0x00530441`）触发。
     2. **`0x0052D350`（客户端心跳超时 / 断线存盘，@ `0x0052D3F9`）**：每帧被 `0x0052D440` 调用；当客户端超过 `0xAFC8` ms（45 秒）无包、或超 10 秒且重传 >10 次、或 `[pClient+0x504] != 0`（已标记断线）时立即调用 `0x00532400`。
     3. **`0x0052C900`（`CLIENTS_SaveLeavingPlayerAndAll`，@ `0x0052C93B` 与 `0x0052C984`）**：被 **`0x00539DA0`（`CLIENTS_RemoveClientFromGame`）** 在 `bSave == 1` 时调用；先以 `bQuit=1` 保存退房玩家，再以 `bQuit=0` 保存同房其他玩家。
     4. **`0x0052E2A0`**（跨幕/关键剧情点全员保存，@ `0x0052E2E5`）。
     5. **`0x0052E9C0`**（服务关闭时遍历全部房间保存，@ `0x0052EA38`）。
     6. **`0x0057FCA0`**（硬核模式死亡即时保存，@ `0x0057FD83`）。
     7. **`0x00534630`**（薄封装导出，@ `0x0053463F`）。
2. **`SAVE_SavePlayer (0x00532400)` 内部如何把 `pPlayer->pInventory` 写入 `.d2s` 并回传 `d2gs.dll`**：
   - 在联机专用服模式（`[0x00883D50] != NULL`，即 `d2gs.dll` 已注册 `D2BattleNetEventCallbackTable`），`0x00532400` 在 `0x005324D2` 调用 **`0x00531EB0`（`SAVE_SendToDatabase`）**：
     1. `0x00531F1C`：调用 **`0x00569AD0`（`SAVE_SerializeCharacter`，`ECX=pGame, EDX=pPlayer, stack=[pBuf, &nOutSize, 0x2000, bIsTrading, bQuit], ret 0x14`）**，依次写入角色头、属性、任务、小站、NPC、技能、物品列表（`0x00569BE9 -> 0x005697B0 -> 0x00531BB0 -> 0x005317B0` `SAVE_WriteItems`）、尸体、佣兵、铁魔；
     2. `0x00531F55..0x00531F7B`：对生成的 `.d2s` 字节流计算校验和（`0x00531E30`）并与 `pClient` 缓存的上次校验和（`0x00538350`）比对，若完全一致则跳过数据库写入；
     3. `0x0053220D`：若有变更，调用 **`gpEventCallbackTable->fpSaveDatabaseCharacter`**（`[[0x00883D50] + 0x0C]`），将 `0x2000` 字节内的 `.d2s` 字节流回传给 `d2gs.dll`（由 `d2gs.dll` 写入 Redis/PostgreSQL），随后调 `0x00538E60` 更新 `pClient` 缓存。
3. **防 `.d2s` 污染的两大必防边界（一手反汇编关键发现！）**：
   - **边界 A（定时自动存盘 / 20 秒 `autosave.zig` 窗口）**：在 `d2-dedicated-server` 下，每 ~20 秒就会触发 `0x0052D440 -> 0x0052CA10 -> 0x00532400`。若玩家此时正停留在**扩展页**，**绝不能让 `0x005317B0` 直接把内存中的**扩展页**或**翻页令牌**写进 `.d2s`**！必须在 Hook `0x00532400`（或 `0x00569AD0` / `0x00531BB0`）中：
     - 先将当前内存中的**扩展页**物品序列化并原子落盘至外部存储；
     - 在调用原版 `SAVE_SerializeCharacter` 期间，向 `.d2s` 写入**基础页**的权威物品集合（且不含**翻页令牌**）——**注意**：在定时自动存盘期间切勿向客户端下发换页包，只需对序列化过程透明替换（例如临时在服务端侧仅做内存无网络包的储藏箱替换后立即还原，或直接拦截 `0x005317B0` 针对 `page==4` 物品注入已缓存的**基础页**字节流并跳过内存中的**扩展页**物品与**翻页令牌**）！
     - **强烈推荐后者（拦截 `0x005317B0` / `0x005316D0` 或 `0x00569AD0` 无扰动序列化方案）**：在内存缓存**基础页**最新字节流（每当在**基础页**切出或修改时刷新），存盘触发时若玩家正处于**扩展页**，无需触碰 `pPlayer->pInventory` 或向客户端发任何网络包，直接把内存中活跃**扩展页**写入外部存储，并让 `.d2s` 仅序列化**基础页**数据，彻底消除 20 秒自动存盘时的界面闪烁与并发风险！
   - **边界 B（玩家间交易快照陷阱：`0x00531BB0` → `0x005675E0`）**：反汇编 `0x00531BB0`（`0x00531BC6..0x00531BDD`）发现，当玩家处于交易中（`bIsTrading != 0`）时，引擎不会读取实时的 `pPlayer->pInventory`，而是通过 `0x005675E0` 直接写出**发起交易瞬间**由 `0x00566B30 -> 0x00531BB0` 冻结的交易备份快照！因此**必须阻止玩家在非基础页状态下进入玩家交易（或在关箱/发起交易时强制切回基础页），且交易快照构建函数 `0x00531BB0` 同样被上述存盘过滤覆盖**，否则交易中掉线会通过交易快照把**扩展页**或**翻页令牌**回写进 `.d2s`。

### 4.5 阶段 4：异常断线、退房与房间销毁清理

1. **异常断线与正常退房统一清理点：`0x00539DA0`（`CLIENTS_RemoveClientFromGame`）**：
   - **调用约定**：`__fastcall(ECX=pGame, EDX=dwClientId)` + 1 栈参 `[BOOL bSave]`（`ret 0x04`）。
   - **全路径汇聚**：
     - 正常退房（C2S `0x69`）：`0x005303D0`（先调 `0x0052CA10` 全员存盘）→ `0x005304FE` → `0x00530503: call 0x00539DA0`；
     - 异常 TCP 断线 / 45 秒心跳超时：`0x0052D350`（先存盘）→ `0x0052FD90`（`QSERVER_DispatchAndCleanup`）→ `0x0052E320` → `0x0052C570` → `0x0052C58C: call 0x00539DA0`；
     - 服务关闭强退：`0x0052E9C0` / `0x005645E0` → `0x00539DA0`。
   - **内部精确顺序**：
     1. `0x00539DF0..0x00539E03`：若 `bSave == 1`，调 `0x0052C900` → `0x00532400` 保存退房玩家及同房玩家；
     2. `0x00539E21..0x0053A013`：从全局客户端哈希表摘除 `D2ClientStrc`；
     3. `0x0053A088..0x0053A091`：调 `0x00568640` 取消未完成交易；
     4. `0x0053A0B7`：调 `0x00555600`（`SUNIT_RemoveUnit`）销毁 `pPlayer`（及其 `pInventory` 全部物品）；
     5. 释放 `D2ClientStrc`。
   - **钩子策略**：在 `0x00539DA0` 入口（执行 `0x0052C900` 前）已由 `0x00532400` 保证落盘；在 `0x00539DA0` 返回前（或 `SUNIT_RemoveUnit` 之后）清理插件内该 `dwClientId`/`pPlayer` 的内存会话槽位与锁，防止内存泄漏与悬空指针。
2. **房间销毁清理点：`0x0052E770`（`GAME_DestroyGame`）**：
   - 被 `0x0052FD90`（`QSERVER_DispatchAndCleanup` @ `0x0052FE7C`）在房间无活跃客户端（`[pGame+0x8C] == 0`）且超过空房保留期（`0x493E0` ms = 5 分钟，或房间帧数 `< 0x5DC` / `>= 0x1D4C`）时调用，也被 `0x0052E9C0` / `0x005645E0` 在停服时调用。
   - 内部先调 `gpEventCallbackTable->fpCloseGame`（`[[0x00883D50] + 0x00]` @ `0x0052E821`），再释放 `D2GameStrc`（`0x0052C7F0` + `0x0052E5D0`）。
   - **钩子策略**：挂钩 `0x0052E770` 作为房间级兜底回收点，清理该 `pGame` 关联的全部残留状态表项。

---

## 五、附录：`Game.exe`（1.14d）实证虚拟地址总索引

| 虚拟地址 (VA) | 子系统 | 推断名称 / 作用 | 调用约定 / 备注 |
| :--- | :--- | :--- | :--- |
| `0x00410E40` | `Fog` | `BitStream_Init(pBs, pBuf, nBytes)` | `__stdcall` (`ret 0x0C`) |
| `0x00410E90` | `Fog` | `BitStream_GetByteSize(pBs)` | `__stdcall` (`ret 0x04`) |
| `0x00410EB0` | `Fog` | `BitStream_WriteBits(pBs, dwVal, nBits)` | `__stdcall` (`ret 0x0C`)，越界置 `[pBs+0x10]=1` |
| `0x00411070` | `Fog` | `BitStream_AlignToByte(pBs)` | `__stdcall` (`ret 0x04`) |
| `0x0045CC10` | `D2Client` | S2C `0x0A` (`RemoveObject`) 处理函数 | 调 `0x00465EE0 -> 0x004C1A70`，**不清理库存网格** |
| `0x0045EB10` | `D2Client` | S2C `0x9C` 分发器（`0x04` → `0x004C2AD0`） | `action=0x05` 在 `0x0045EB4A` 断言崩溃 |
| `0x0045EC70` | `D2Client` | S2C `0x9D` 分发器（`0x05` → `0x004C2C80`，`0x13` → `0x004C4990`） | `0x004C2C80` 调 `0x0063AD90` + `0x00487990` + `0x00465EE0` |
| `0x00487990` | `D2Client` | 清空库存悬停 Tooltip 指针（`[0x007BCBF4]=0` 等） | 无参，被 `0x004C2AD0` 与 `0x004C2C80` 主动调用 |
| `0x0052C900` | `D2Game` | `CLIENTS_SaveLeavingPlayerAndAll` | 被 `0x00539DA0` 调用，调 `0x00532400` |
| `0x0052CA10` | `D2Game` | `SAVE_SaveAllClientsInGame` | 遍历 `pGame+0x88` 链表逐个调用 `0x00532400` |
| `0x0052D350` | `D2Game` | 客户端超时（45s `0xAFC8`）/断线检测并存盘 | 每帧被 `0x0052D440` 调用，调 `0x00532400` |
| `0x0052D440` | `D2Game` | `GAME_UpdateClients`（定时自动存盘） | `0x0052D45C` 判定 `dwGameFrame % 8192 == 0` 调 `0x0052CA10` |
| `0x0052E770` | `D2Game` | `GAME_DestroyGame` | 调 `fpCloseGame` 并释放 `D2GameStrc` |
| `0x0052FD90` | `D2Game` | `QSERVER_DispatchAndCleanup` | 驱动断线清理 `0x0052E320` 与空房销毁 `0x0052E770` |
| `0x00531210` | `D2Game` | `SAVE_PlaceItem`（按 `dwMode 0..6` 置入库存/插槽） | 跳转表 `0x0053136C`（`mode=0` → `0x00560200`，`mode=6` → `0x00562660`） |
| `0x005317B0` | `D2Game` | `SAVE_WriteItems`（写入 `"JM"` + 计数 + 全部物品） | 栈缓冲 `0x2000`，调 `0x006313E0` |
| `0x00531BB0` | `D2Game` | `SAVE_WriteInventoryItems` | `bIsTrading!=0` 时改走 `0x005675E0` 交易快照 |
| `0x00531EB0` | `D2Game` | `SAVE_SendToDatabase` | 调 `0x00569AD0`，CRC 判重后调 `[[0x00883D50]+0x0C]` |
| `0x00532400` | `D2Game` | `SAVE_SavePlayer`（**全存盘路径总汇聚点**） | `__fastcall(pGame, pPlayer)` + `[szName, bQuit]` (`ret 0x08`) |
| `0x005335E0` | `D2Game` | `SAVE_ReadItems`（读取 `"JM"` + 父子循环 + 符文之语校验） | 调 `0x0062AE20`、`0x00558CB0`、`0x00531210`、`0x0062BED0` |
| `0x005345A0` | `D2Game` | `SAVE_LoadCharacter`（进房加载 `.d2s` 总入口） | 返回 `0` 后 `pPlayer->pInventory` 完整就绪 |
| `0x00539760` | `D2Game` | `CLIENTS_JoinGame` | 调 `0x005345A0`（`@0x00539804`）与初始同步 `0x00597890`（`@0x0053992D`） |
| `0x00539DA0` | `D2Game` | `CLIENTS_RemoveClientFromGame` | `__fastcall(pGame, dwClientId)` + `[bSave]` (`ret 0x04`) |
| `0x0053CAB0` | `D2Game` | `SCMD_SendUiAction`（发送 S2C `0x77`） | `ECX=pClient, DL=action`（`0x10` 开箱、`0x11` 关箱） |
| `0x0053CEF0` | `D2Game` | S2C `0x9D` 封包构建发送（含 `0x0053EA50` 子件同步） | 单件缓冲 `0xF4`，整包 `<= 0xFC` |
| `0x0053EA50` | `D2Game` | 镶嵌子物品批量发送（S2C `0x9D action=0x13`） | 被 `0x0053EAE0` 与 `0x0053CEF0` 自动调用 |
| `0x0053EAE0` | `D2Game` | S2C `0x9C` 封包构建发送（含 `0x0053EA50` 子件同步） | 单件缓冲 `0xF4`，整包 `<= 0xFC` |
| `0x0053ED50` | `D2Game` | `SCMD_SendAddItemToStorage`（发 S2C `0x9C 0x04`） | `ECX=pClient, EDX=pPlayer, [pItem, 0]` (`ret 0x08`) |
| `0x0053FD40` | `D2Game` | `GAME_GetFlags`（`[pGame+0x1D28]+0x08`） | bit `0x800` 标识硬核房间 |
| `0x0054C7C0` | `D2Game` | C2S `0x4F` 处理函数（表项 `0x006E0F90`） | 转发 `0x00568060` → `0x00564D50`（`0x12/0x13/0x14`） |
| `0x00552EE0` | `D2Game` | `SUNIT_AssignNextUnitId` | 单调递增 `D2GameStrc+0x90+type*4`（物品为 `+0xA0`） |
| `0x00554100` / `0x00554190` | `D2Game` | `SUNIT_GetInteract` / `SUNIT_ClearInteract` | 读写 `pPlayer+0x64..0x6C`；`0x00554190` 有 29 处关箱/结束交互调用 |
| `0x00555600` | `D2Game` | `SUNIT_RemoveUnit` | `UNIT_ITEM` 经 `0x00557EE0 -> 0x00555AE0` 递归销毁镶嵌子件 |
| `0x00558CB0` | `D2Game` | `D2GAME_DeserializeItem` | `__fastcall(pGame, pRoom)` + 6 栈参 (`ret 0x18`) |
| `0x0055CC90` / `0x0055CA40` | `D2Game` | `ITEMS_CanPlayerCarryItem` / 重复 `carry1` 与任务品扫描 | 仅 4 处调用；`PutItemInInv (0x00560200)` 不调用 |
| `0x0055E000` | `D2Game` | `removePlayerItem`（安全卸载并推 S2C `0x9D 0x05`） | `ESI=pPlayer, EDI=pItem, [pGame]` (`ret 0x04`) |
| `0x00560200` | `D2Game` | `PutItemInInv`（按 `(x, y)` 置入 `pPlayer->pInventory`） | `ECX=file, EDX=line` + 8 栈参 (`ret 0x20`)；`page==4` 跳过护身符被动 |
| `0x00562660` | `D2Game` | `ITEMMODE_InsertSocketedItem` | `ECX=pGame, EDX=pPlayer` + 7 栈参 (`ret 0x1C`) |
| `0x00564CD0` | `D2Game` | `STASH_Open`（表项 `0x00732D98`） | 发 S2C `0x77 action=0x10` 打开储藏箱 |
| `0x00564D50` | `D2Game` | `STASH_HandleButton`（`0x12` 关箱、`0x13` 取金、`0x14` 存金） | 被 `0x00568060` 分发 |
| `0x00569AD0` | `D2Game` | `SAVE_SerializeCharacter`（序列化整份 `.d2s` 字节流） | `__fastcall(pGame, pPlayer)` + 5 栈参 (`ret 0x14`) |
| `0x00597890` | `D2Game` | `CLIENTS_FlushInventoryUpdates` | 刷新 `0x0063CC70` 更新队列至客户端 |
| `0x005BF0C0` | `D2Game` | 开方块时强关储藏箱（发 S2C `0x77 action=0x11`） | 全服唯一发送 `0x77 0x11` 处 |
| `0x0062BED0` | `D2Common` | `ITEMS_UpdateRuneword`（校验/重算符文之语） | `__stdcall(UnitAny* pItem) -> BOOL` |
| `0x0062E410` / `0x0062E430` | `D2Common` | `ITEMS_DecodeHeader` / `ITEMS_DeserializeItem` | `__stdcall` (`ret 0x10` / `ret 0x1C`) |
| `0x006313E0` / `0x006312B0` | `D2Common` | `ITEMS_SerializeItem` / 内部递归序列化实现 | `__stdcall` (`ret 0x18`)；`bSaveHeader=1, bIncludeSocketed=1` 无损含子件 |
| `0x0063AD90` / `0x0063AAF0` | `D2Common` | `INVENTORY_RemoveItem`（摘链表并清空网格矩阵） | `__stdcall` (`ret 0x08`) |
| `0x0063BCC0` / `0x0063A8A0` | `D2Common` | `INVENTORY_PlaceItemInGrid` / 网格重叠校验 | 任意目标格非空返回 `0` |
| `0x00883D50` | `D2Game` `.data` | `gpEventCallbackTable`（`d2gs.dll` 事件回调表） | `+0x00 fpCloseGame`、`+0x0C fpSaveDatabaseCharacter`、`+0x28 fpUpdateLadder` |
