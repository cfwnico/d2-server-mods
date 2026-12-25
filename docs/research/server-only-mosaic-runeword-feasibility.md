# 纯服务端零补丁下实现 D2R 2.6 马赛克（Mosaic）符文之语可行性调研报告

- **调研日期**：2026-12-25
- **调研问题**：在本仓库（Diablo II 1.14d 纯服务端插件体系，`plugins/`）的**纯服务端、客户端零补丁（未修改原版 1.14d 客户端）**前提下，是否存在可行方案实现 D2R 2.6 新增的刺客符文之语 **马赛克（Mosaic）**？完整的技术方案、各子系统底层原理、硬限制、取舍方案与风险分别是什么？
- **最高权威一手源**：
  - `C:\Users\胡润迪\Desktop\D2\Game.exe`（Diablo II Lord of Destruction **1.14d** 单体合并二进制，固定基址 `0x00400000`，关闭 ASLR；文件大小 `3,618,792` 字节，文件版本 `1.14.3.71`）
  - `C:\Users\胡润迪\Desktop\D2\Missiles.txt`（本地 1.14d 解包投射物数据表）
  - `ThePhrozenKeep/D2MOO` 开源反编译源码（`SkillAss.h`/`SkillAss.cpp`、`ItemsTbls.h`、`D2Common/Items.cpp`、`D2Game/ItemMode.cpp`）
  - Blizzard D2R 2.6 官方补丁说明与解包 `runes.txt`（`Runeword173 Mosaic`）
- **仓库参照来源**：`plugins/AGENTS.md`、`plugins/插件开发指南.md`、`plugins/GLOSSARY.md`、`plugins/cube_enhance/src/d2engine.zig`、`plugins/viper_bug_fix/src/patcher.zig`

---

## 执行摘要（TL;DR）

> **最终判定：【可行（YES，带明确的客户端文本显示折中）】。**
> 在**纯服务端、客户端零补丁**前提下，马赛克（Mosaic）的**全部核心战斗机制**（`Mal + Gul + Amn` 三孔爪合成、9 条原版常规属性、单持 50% / 双持 100% 终结技不消耗聚气、触发时刷新全部现存聚气 15 秒持续时间、客户端旋转光球视觉同步，甚至顺带解决 1.14d 全局 NextHitDelay 吞伤缺陷）均可在服务端 **100% 精确实现**，且客户端零崩溃、无需伪造任何额外视觉封包。
>
> **唯一不可由服务端绕过的两项客户端硬限制**全部集中在**客户端本地文本渲染层**：
> 1. **符文之语标题名**：客户端收到 `ITEMFLAG_RUNEWORD` (`0x04000000`) 后，将位流中的 16-bit 字段直接当作 `.tbl` 的 `StringID` 查本地字库（`0x0048C17A -> 0x00524A30`）；原版 1.14d 客户端字库不含 `"Mosaic"` / `"马赛克"` 词条。纯服务端折中为**复用原版休眠符文之语槽位**（如 `Runeword140`，且可将其 `wStringId` 覆写为跨语言安全的单空格 `0x0F9B` 以清空干扰标题）并**叠加 `ITEMFLAG_PERSONALIZED` (`0x01000000`) 刻名 `"Mosaic"`**（经反汇编与实机截图双重验证：`0x00484C90` 对符文之语将刻名拼在下方底材行，英文端显示 `Mosaic's Greater Talons`，中文端硬编码显示 `(Mosaic) 巨鹰爪`）。
> 2. **核心机制词条 Tooltip**：原版 1.14d `ItemStatCost.txt` 仅有 359 条属性（ID `0..358`），不含 D2R 2.6 新增的 `charge-noconsume` 词条；客户端位流解码器在 `0x0062D96A` 对 `statId >= 359` 直接中止循环（导致位流错位/坏档），且 `Save Bits == 0` 的未用槽位会被服务端跳过（`0x00630EC2`）。因此装备悬浮框内**无法显示“50% 几率终结技不消耗聚气”文本行**，需通过合成/装备/进房时的 `Packet 0x26` 聊天提示或指令（如 `.mosaic`）补偿告知玩家。
>
> **重大运维警告（一手实锤）**：原版 1.14d 服务端在角色从 `.d2s` 读档时，会对所有带 `ITEMFLAG_RUNEWORD` (`0x04000000`) 的物品调用 `ITEMS_FindRunewordTxtRecord` (`0x0062BED0`) 核验（`0x0053379A` / `0x0056AD78`）；**若将来卸载本插件，原版服务端会直接调用 `0x00563470` 将带有 `ITEMFLAG_RUNEWORD` 的马赛克爪删除没收！** 因此在架构选型上需在“**路线 A：原生金色符文之语形态（须常驻插件或卸载前剥离）**”与“**路线 B：无 `ITEMFLAG_RUNEWORD` 的刻名强化爪形态（100% 卸载免疫删装，但标题为灰色）**”之间做出明确工程取舍。

### 能力边界与方案选型总览

| 子系统能力 | 纯服务端零补丁可行性 | 1.14d `Game.exe` 实锤依据（核心 VA） |
| :--- | :---: | :--- |
| **`Mal + Gul + Amn` 镶嵌 3 孔爪自动合成** | **100% 可行** | `0x00562802 -> 0x0062BED0 -> 0x006600A0` 完全由内存表 `pRunesTxt` (`[0x0096CA9C]`, 步长 `0x120`) 驱动 |
| **9 条常规属性精确生成与客户端展示** | **100% 可行** | 全部 9 条（`+2 Martial Arts`、`20% IAS`、`200-250% ED`、三元素 `+8-15%` 技伤及三符文自带词条）均在原版 1.14d `ItemStatCost` (`0..358`) 中原生存在 |
| **终结技 50%/100% 不消耗聚气 + 15 秒刷新** | **100% 可行** | 全部 5 种终结技统一汇聚至 `SKILLS_ReleaseProgressiveCharges` (`0x005D5220`)；跳过 `0x005D5472`/`0x005D5478` 并同步刷新 `STATLIST_SetExpireFrame` (`0x006260B0`) + `EVENT_SetEvent(..., 0x0C)` (`0x005417D0`) |
| **客户端旋转聚气光球（Orb）视觉完美同步** | **100% 可行** | 客户端 `< 0x00525000` 对聚气状态无本地过期倒计时，且 S2C `0xA3` (`0x004C6AC0`) 不清除原光球；无需额外发包即可保持同步直至服务端发 `0xA9` |
| **顺带解决 1.14d 全局 NextHitDelay 吞伤** | **100% 可行** | 1.14d NHD 完全在服务端通过 `STATE_JUSTHIT (0x56)` 控制（`0x005ADB00` 施加，`0x005A8764`/`0x005ADF90` 判定），纯服务端可平滑升级为 D2R 2.7 独立 NHD |
| **客户端金色标题直接显示 `"Mosaic"` / `"马赛克"`** | **不可行（有折中）** | `0x0048C17A -> 0x00524A30` 仅查客户端本地 `.tbl`；折中：复用休眠槽位（如 `Runeword140` `Tempest`/`暴風雨`，或覆写 `wStringId=0x0F9B` 清空顶行）+ 底材行 `ITEMFLAG_PERSONALIZED` (`0x01000000`) 刻名 `"Mosaic"`（7-bit ASCII） |
| **装备 Tooltip 显示“50% 不消耗聚气”词条行** | **绝对不可行** | `0x0062D96A` 拒绝 `statId >= 359`，`0x00630EC2` 跳过 `SaveBits == 0`，客户端本地无对应 `descstrpos` 文本；需用 `Packet 0x26` / 命令说明补偿 |
| **插件热卸载后装备 100% 留存不蒸发** | **取决于路线** | **带 `ITEMFLAG_RUNEWORD` 时不可行**（`0x0053379A`/`0x0056AD78 -> 0x00563470` 会删装）；**不带 `ITEMFLAG_RUNEWORD`（路线 B）则 100% 留存** |

---

## 一、D2R 2.6 马赛克（Mosaic）官方完整规格

综合 Blizzard D2R 2.6 官方补丁说明与解包 D2R `runes.txt` 原始记录（`Runeword173`）：

```text
Runeword173  Mosaic  complete=1  server=1  itype1=h2h  Runes=r23 r25 r11
  T1Code1=skilltab          T1Param1=20  T1Min1=2    T1Max1=2
  T1Code2=charge-noconsume  T1Param2=    T1Min2=50   T1Max2=50
  T1Code3=swing2            T1Param3=    T1Min3=20   T1Max3=20
  T1Code4=dmg%              T1Param4=    T1Min4=200  T1Max4=250
  T1Code5=extra-fire        T1Param5=    T1Min5=8    T1Max5=15
  T1Code6=extra-cold        T1Param6=    T1Min6=8    T1Max6=15
  T1Code7=extra-ltng        T1Param7=    T1Min7=8    T1Max7=15
```

> [!IMPORTANT]
> **一手勘误（暴雪官博 2.6 补丁说明文案乌龙）**：D2R 2.6 PTR 初版曾将马赛克配方定为 `Mal + Gul + Thul`（`Thul` 武器自带 `Adds 3-14 Cold Damage`），正式版上线时改为 **`Mal + Gul + Amn`**（`Amn` 武器自带 `7% Life Stolen Per Hit`），但暴雪官方新闻页面曾长期错误混写了 `Mal + Gul + Thul` 或同时列出 `Adds 3-14 Cold Damage` 与 `7% Life Steal`。经核对解包 `runes.txt` 实装数据，正式版马赛克**不含** `Adds 3-14 Cold Damage`，完整词条总计 **10 条**（3 条符文自带 + 7 条符文之语本体）。

### 1.1 基础配方与限制
- **符文顺序**：**`Mal (23#, r23)` + `Gul (25#, r25)` + `Amn (11#, r11)`**
- **底材限制**：**3 孔刺客爪（`h2h` / Hand-to-Hand）**。在原版 `ItemTypes.txt` 中，精英/技能爪子类 `h2h2` 的 `Equiv1` 指向 `h2h`，因此 `wIType[0] = ITEMTYPE_HAND_TO_HAND` 自动覆盖全部普通/扩展/精英 3 孔爪（例如 `Greater Talons`、`Runic Talons`、`Suwayyah`、`Scissors Suwayyah` 等，不支持 2 孔底材）。
- **等级需求**：**53 级**（由 25# `Gul` 的物品等级需求决定，原版引擎自动取底材与镶嵌符文的最大需求等级）。

### 1.2 完整 10 条属性与 1.14d 原生映射核对

| 来源 | 属性描述（D2R 2.6 正式版） | D2R `runes.txt` Property | 1.14d `ItemStatCost` ID & 名称 | 1.14d 客户端原生支持？ |
| :--- | :--- | :--- | :--- | :---: |
| 符文 `Mal (r23)` | 防止怪物治疗（Prevent Monster Heal） | （来自 `gems.txt` 武器栏 `noheal`） | `117` (`item_preventheal`) | **原生支持** |
| 符文 `Gul (r25)` | +20% 攻击准确率加成（Bonus to Attack Rating） | （来自 `gems.txt` 武器栏 `att%`） | `119` (`item_tohit_percent`) | **原生支持** |
| 符文 `Amn (r11)` | +7% 击中偷取生命（Life Stolen Per Hit） | （来自 `gems.txt` 武器栏 `lifesteal`） | `60` (`lifedrainmindam`) | **原生支持** |
| 符文之语 #1 | **+2 刺客武学技能（仅限刺客）** | `skilltab`, param=`20`, `2..2` | `188` (`item_addskill_tab`), param=`(6<<3)\|2=50` | **原生支持** |
| 符文之语 #2 | **+50% 几率终结技不消耗聚气（触发时刷新全部聚气 15 秒持续时间）** | `charge-noconsume`, `50..50` | **1.14d 原版不存在** | **仅服务端逻辑可模拟，Tooltip 不可显** |
| 符文之语 #3 | **+20% 提升攻击速度（IAS）** | `swing2`, `20..20` | `93` (`item_fasterattackrate`) | **原生支持** |
| 符文之语 #4 | **+200–250% 增强伤害（ED）** | `dmg%`, `200..250` | `17`/`18` (`item_maxdamage_percent`/`item_mindamage_percent`) | **原生支持** |
| 符文之语 #5 | **+8–15% 火焰技能伤害** | `extra-fire`, `8..15` | `329` (`passive_fire_mastery`) | **原生支持** |
| 符文之语 #6 | **+8–15% 冰冷技能伤害** | `extra-cold`, `8..15` | `331` (`passive_cold_mastery`) | **原生支持** |
| 符文之语 #7 | **+8–15% 闪电技能伤害** | `extra-ltng`, `8..15` | `330` (`passive_ltng_mastery`) | **原生支持** |

### 1.3 核心触发机制规则
1. **概率线性叠加**：单手持 1 把马赛克提供 **50%** 几率，主副手同时装备 2 把马赛克累加为 **100%**（绝不消耗聚气）。
2. **适用终结技范围**：全部可释放刺客聚气的近战终结动作——**普通攻击（Normal Attack）**、**龙爪（Dragon Talon）**、**双龙爪（Dragon Claw）**、**神龙摆尾（Dragon Tail）**、**飞龙在天（Dragon Flight）**。
3. **命中前提与刷新语义**：终结技**命中目标（Hit）**触发聚气释放结算时掷一次概率检定；若命中“不消耗”分支，则**保留全部已叠加的聚气层数与状态不清除**，并**将角色身上所有当前激活的聚气持续时间全部重置为完整的 15 秒（`375` 帧 @ 25 FPS）**。若终结技未命中（Miss/被格挡），原版即不释放也不消耗聚气，自然也不触发刷新。

---

## 二、纯服务端实现面临的五大核心技术维度与一手验证

### 2.1 维度一：符文之语合成、位流编码与客户端名称渲染

#### (1) 服务端合成链路与内存 `D2RunesTxt` 表结构（`Game.exe` 实锤）
在 1.14d `Game.exe` 中，镶嵌符文触发符文之语合成的路径高度集中于 `.\ITEMS\ItemMode.cpp`：
- **镶嵌入口（`0x005627B7..0x00562835`）**：
  1. `0x005627B7`：调用 `0x0063B210` 将符文加入目标物品孔容器；
  2. `0x005627ED`：调用 `0x0055C2C0`（`D2GAME_ITEMS_AddStatsFromSocketItem`）应用刚镶入符文的自身词条；
  3. **`0x00562802`**：调用 **`0x0062BED0`**（`ITEMS_FindRunewordTxtRecord(pItem)`）校验是否构成符文之语；
  4. `0x0056280B..0x0056281D`：检查 `pRunesTxt->nServer`（偏移 `+0x81`）与房间天梯标记 `[pGame+0x74]`；
  5. **`0x00562823`**：调用 **`0x006600A0`**（`ITEMS_CreateRuneword`）：
     - 给物品置位 **`ITEMFLAG_RUNEWORD` (`0x04000000`)**（`0x006600D0 -> 0x006280D0`）；
     - 循环 `0..6` 读取 `pRunesTxt->pProperties[i]`（偏移 `+0xB0`，步长 `0x10`），调用 `0x0065FD70` 将 7 条词条写入状态为 **`0xAB` (`STATE_RUNEWORD`)、标志为 `0x40`** 的独立 `StatList` 中！
  6. `0x0056282C` / `0x00562835`：调用 `0x00558530` / `0x00558580` 处理自动修复/补量事件并同步客户端。

- **全局 `Runes` 表位置与精确布局**：
  `DATATBLS_GetRunesTable`（`0x00639CB0`）直接返回全局结构体指针 **`0x0096CA98`**（对照 `D2MOO/source/D2Common/include/DataTbls/ItemsTbls.h` 与 `0x0062BF90..0x0062C038` 反汇编逐字段吻合）：
  - `[0x0096CA98]` (`i32`)：`nRunesTxtRecordCount`（1.14d 原版为 `170`）
  - `[0x0096CA9C]` (`D2RunesTxt*`)：`pRunesTxt` 数组基址，单条记录严格 **`0x120` 字节**：
    - `+0x00` (`char[64]`)：`szName`（如 `"Runeword140"`）
    - `+0x40` (`char[64]`)：`szRuneName`（如 `"Tempest"`）
    - `+0x80` (`u8`)：`nComplete`（`0` 禁用 / `1` 启用；`0x0062BF96` 直接检查 `cmp byte [ebx+0x80], 0`）
    - `+0x81` (`u8`)：`nServer`（天梯限定；设为 `0` 即可全模式生效）
    - **`+0x82` (`u16`)：`wStringId`**（客户端查 `.tbl` 本地化名称用的 16-bit StringID！）
    - `+0x86` (`u16[6]`)：`wIType[6]`（允许底材 `ItemType`，`0x0062C014` 查 `ITEMS_CheckItemTypeId`）
    - `+0x92` (`u16[3]`)：`wEType[3]`（排除底材 `ItemType`）
    - `+0x98` (`i32[6]`)：`nRune[6]`（所需符文 ClassID，`<= 0` 为结束）
    - `+0xB0` (`D2PropertyStrc[7]`)：7 组 `{nProperty, nLayer, nMin, nMax}`（每组 `0x10` 字节，共 `0x70` 字节）

#### (2) 物品位流（`0x9C`/`0x9D` 与 `.d2s`）序列化/反序列化实锤与二手误区纠偏
反汇编 `ITEMS_SerializeItem`（`0x00630876..0x006308B8`）与 `ITEMS_DecodeItemFromBitstream`（`0x0062D1C4..0x0062D2A9`）：

```asm
; 服务端序列化 (0x00630876):
00630876: test eax, 0x4000000        ; ITEMFLAG_RUNEWORD ?
0063087E: call 0x0062bed0            ; pRunesTxt = ITEMS_FindRunewordTxtRecord(pItem)
00630887: movzx eax, word [eax+0x82] ; 取 16-bit wStringId (未找到则 0xFFFF)
006308AF: push 0x10                  ; 写入完整 16 bits!
006308B3: call 0x00410eb0            ; BITMANIP_WriteBits(pBuf, wStringId, 16)

; 客户端/读档反序列化 (0x0062D1C4):
0062D1C4: test eax, 0x4000000        ; ITEMFLAG_RUNEWORD ?
0062D1CB: push 0x10                  ; 读取完整 16 bits!
0062D1D5: call 0x00411020            ; ax = BITMANIP_ReadUnsigned(pBuf, 16)
0062D1EA: mov word [ecx+0x38], ax    ; 直接写入 ItemData->wMagicPrefix[0] (+0x38)!
```

> [!NOTE]
> **纠正二手文档常见误解**：许多 `.d2s` 二手文档称“符文之语写 12-bit Runeword ID + 4-bit 常数 5”，实际在 1.14d 引擎代码中**并没有 12+4 分拆**——引擎直接按 **16-bit `wStringId`** 读写并存入 `ItemData->wMagicPrefix[0]`（之所以历史资料看起来高 4 位常为 `5`，仅仅是因为 `patchstring.tbl` 中大量符文之语字符串的 16-bit `StringID` 落在 `0x5000+` 或 `0x0Axx` 区间，且客户端 `D2Lang_GetLocaleText` 使用高区段区分 `string.tbl`/`patchstring.tbl`/`expansionstring.tbl`）。

紧随 `ITEMFLAG_RUNEWORD` 之后（若非 Ear `0x10000`），位流立即独立处理 **`ITEMFLAG_PERSONALIZED`（注意：真实位掩码为 `0x01000000`，而非 `0x100`！`0x100` 是 `ITEMFLAG_BROKEN`）**：
- `0x0062D27A: test eax, 0x1000000` -> 若置位，循环以 **每字符 7 bits（标准 ASCII `0x00..0x7F`）** 读取至 `ItemData->szPlayerName`（`+0x4A`，16 字节缓冲区，最多 15 字符 + `\0`）。
- **硬约束**：`szPlayerName` 位宽固定为 7-bit，**绝对不能编码中文（UTF-8/GBK 最高位会被截断）**，但可无损传输英文 `"Mosaic"`。

#### (3) 客户端名称渲染与 `RUNEWORD` + `PERSONALIZED` 共存实证
反汇编客户端 `.\UI\inv.cpp`（`0x0048C0A8..0x0048C1D8` 及 `0x0048CAFC -> 0x00484C90`）：
1. **符文之语名称查找完全不读客户端 `Runes.bin`**：
   - `0x0048C17A`: 调用 `ITEMS_GetPrefixId(pItem, 0)`（读 `wMagicPrefix[0]`）；
   - `0x0048C181`: 直接调用 `D2Lang_GetLocaleText(wMagicPrefix[0])` (`0x00524A30`)；
   - `0x0048C186..0x0048C195`: 若查表返回 `NULL`（注意：`0x00524943` 对越界 ID 会强制回退为表内索引 `500`，正常加载 `.tbl` 时几乎不会返回 `NULL`），**不会断言崩溃**，而是安全回退至 `[ebp-0x10]`（即 `0x0048C0A8` 预加载的 `StringID 0x0F9B`，key=`"space"`，值为单个空格 `L" "`）；
   - `0x0048C1AB..0x0048C1D3`: 为非空符文之语名着色 **`0x4`（暗金色）**（`0x004521CD` 遇空串 `L""` 跳过着色），再按 **`[底材名]\n[\xFFc4符文之语名]`** 顺序拼接——因 `D2Win_DrawText` (`0x00501BFF`) **自下而上绘制多行文本**，故 `\n` 后的金色符文之语名画在上方顶行，`\n` 前的灰色底材名画在下方第二行；
   - `0x0048C1D8`: `jmp 0x0048CAFC` -> 调用 **`0x00484C90`**！
2. **`ITEMFLAG_PERSONALIZED` 与 `ITEMFLAG_RUNEWORD` 完美共存（实机截图与反汇编双重纠偏）**：
   - 在 `0x00484C90` 中，客户端检查 `ITEMFLAG_PERSONALIZED (0x01000000)` 且 `ITEMS_GetItemQuality(pItem)` 不在 `5..9`（`SET/RARE/UNIQUE/CRAFTED/TEMPERED`，这些品质在 `0x00484D30` 单独对顶行名称刻名）之间（`0x00484CB8..0x00484CBE`）。
   - 因为所有符文之语底材的 `dwQuality` 均为 `1`（低劣）/ `2`（普通）/ `3`（超强），正好满足 `< 5`！
   - 客户端调用 `0x005272B0` 将刻名拼在整串最前端（即**下方灰色底材名行**，而非上方金色符文之语行！），且各语言格式为硬编码（中文端 `lang=8/9` 硬编码为半角括号 `"(Name) "`，而非 `"的"`）：
     - 英文客户端（`lang=0`）：顶行金色符文之语名（若 `wStringId=0x0F9B` 则为空白行）+ 下行灰色 `Mosaic's Greater Talons` + `'MalGulAmn'`
     - 简/繁中文客户端（`lang=8/9`）：顶行金色符文之语名（若 `wStringId=0x0F9B` 则为空白行）+ 下行灰色 `(Mosaic) 巨鹰爪` + `'MalGulAmn'`
3. **原版 1.14d `Runes.txt` 可复用休眠槽位（`complete=0`）与 `.tbl` 实核排雷**：
   原版 1.14d `Runes.txt` 共有 170 行（`Runeword1..170`），其中启用约 78 个，其余 90+ 槽位 `complete=0`：
   - **排雷警告**：`Runeword97`（注释列写 `Pattern`，`wStringId=20602`）在原版 1.13/1.14d `expansionstring.tbl` 中存在暴雪拼写错误，英文实为 **`Patter`**、官方繁中译作 **`啪噠`**，切勿误用！
   - **译名干净的未启用候选槽位**：`Runeword140`（`20645`，`Tempest` / `暴風雨`）、`Runeword167`（`20672`，`Wonder` / `驚奇`）、`Runeword132`（`20637`，`Starlight` / `星光`）、`Runeword124`（`20629`，`Shadow` / `影子`）、`Runeword86`（`20591`，`Mystery` / `神秘`）、`Runeword106`（`20611`，`Plague` / `瘟疫`）。
   - **空白顶行方案（已拍板采纳，见 ADR-0006）**：复用任一休眠槽位（如 `Runeword140`）并将其 `wStringId` 覆写为跨全语言（含全部社区汉化补丁）稳定存在的单空格 **`3995 (0x0F9B, space)`**，彻底消除无关名称干扰，仅靠底材行 `(Mosaic)` 标识。
4. **客户端渲染符文之语属性来源**：
   在 `ITEMS_SerializeItem`（`0x00630DC6..0x00630E14`）中，当 `ITEMFLAG_RUNEWORD` 置位时，服务端会将 `0x40` 基础属性列表与 `0xAB`（`STATE_RUNEWORD`）符文之语属性列表**全部显式序列化进 `0x9C`/`0x9D` 位流**。客户端渲染属性面板时**100% 解析网络包中的 StatList，完全不从本地 `Runes.bin` 读取词条**——因此服务端赋予的 9 条原版常规属性在未修改客户端上会 100% 精准显示数值与颜色！

---

### 2.2 维度二：属性传输、原版 `ItemStatCost` 约束与缺失词条展示

1. **越界 Stat ID 的客户端致命中断（硬约束实锤）**：
   在 `ITEMS_DecodeItemFromBitstream`（`0x0062D93F..0x0062D993`）中：
   ```asm
   0062D945: call 0x00411020            ; 读 9-bit statId (0..511)
   0062D94A: cmp eax, 0x1ff             ; 0x1FF 为 StatList 结束哨兵
   0062D952: je  0x0062e1da             ; 正常结束
   0062D96A: cmp eax, dword [ecx+0xbd4] ; 对比 sgptDataTables->nItemStatCostTxtRecordCount (1.14d 原版 = 359)
   0062D973: jge 0x0062e1da             ; statId >= 359 -> 立即提前跳出循环!!
   ```
   一旦服务端写入任何 `statId >= 359` 的自定义属性，未修改客户端读出该 9-bit ID 后会**立刻跳出 StatList 循环**，不消费其后续数值位与 `0x1FF` 结束哨兵，导致紧随其后的 `0xAB` 符文之语属性列表与镶嵌符文位流**全部错位损坏**（网络包渲染乱码/缺失，`.d2s` 读档触发 `*pFail = 1` 坏档）。
2. **`unused183` / `create_season` 等未用槽位无法在零补丁下持久化传输**：
   在 `ITEMS_SerializeItem`（`0x00630EC2`）中：
   ```asm
   00630EC2: cmp byte [esi+0x19], 0x0   ; pItemStatCostTxt->nSaveBits == 0 ?
   00630EC6: je  0x0063121c             ; Save Bits 为 0 -> 直接跳过，不写入位流！
   ```
   原版 1.14d `ItemStatCost.txt` 中的未用槽位（如 `unused183`、`create_season`/`unused184`、`unused187`、`unused189..193`、`unused200..213`）在 1.10+ 格式中 `Save Bits` 均为空（`0`），且 `descfunc` 为空（无任何客户端显示文本）。即使强行在服务端内存改大其 `Save Bits`，未修改客户端本地 `Save Bits` 仍为 `0`（`0x0062AD74` 读 0 bits），反而会导致位流错位！
3. **结论与最优设计**：
   - **绝不向位流写入任何不存在或修改过 `Save Bits` 的 stat**；马赛克的 9 条常规词条全部 100% 复用原版 1.14d `ItemStatCost`（见 1.2 节映射表）。
   - **“50% 不消耗聚气”不需要单独占一个 stat**：服务端判定是否触发不消耗聚气时，直接检查当前激活主副手（`BODYLOC_RARM=4`, `BODYLOC_LARM=5`）是否装备了马赛克爪即可（每把贡献 50%，双持 100%）。
   - **Tooltip 信息缺失的补偿手段**：
     - 玩家成功合成马赛克、装备马赛克、或带马赛克进房时，服务端主动发送暗金色 `Packet 0x26`（`0x0053B280`）清晰提示当前生效的不消耗聚气概率（`50%` / `100%`）；
     - 可选支持聊天命令（如 `.mosaic`）随时查询当前生效概率与刷新状态。

---

### 2.3 维度三：刺客聚气存储、15 秒过期帧与终结技不消耗/刷新机制

这是本调研最核心、也是 1.14d 引擎设计得**最干净可控**的子系统。经对 `Game.exe` 全链路反汇编与 `D2MOO/SkillAss.h` 交叉印证：

#### (1) 刺客 6 种聚气技的存储与 15 秒过期机制（`0x005D3320`）
6 种聚气技分为两组服务入口：`SKILLS_SrvDo034`（`0x005D3490`，Tiger Strike / Cobra Strike / Phoenix Strike）与 `SKILLS_SrvDo035`（`0x005D35D0`，Fists of Fire / Claws of Thunder / Blades of Ice），击中目标后统一调用 **`0x005D3320`** 叠加聚气并设置过期时间：
- 每种聚气对应 `sgptDataTables->pProgressiveStates`（`[sgptDataTables+0x16C]`，数量 `[sgptDataTables+0x170]`）中的一个 `STATE_PROGRESSIVE*` 状态与独立的 `D2StatListExStrc`（标志 `0x02`）；
- `StatList` 中记录：
  - `Stat 0x15E (350)`：聚气技能 ID（`nSkillId`）
  - `Stat 0x15F (351)`：聚气技能等级（`nSkillLevel`）
  - `pSkillsTxt->wAuraStat[0]`（`+0x54`）：当前聚气层数（`1..3`，对应 `progressive_damage` / `progressive_steal` / `progressive_other` / `progressive_fire` / `progressive_cold` / `progressive_lightning`）
- **15 秒过期帧的双重绑定机制（关键实锤！）**：
  ```asm
  005D3360: call 0x00646ca0       ; 计算持续帧数 = 375 帧 (15s * 25fps)
  005D336B: mov edi, [ecx+0xa8]   ; edi = pGame->dwGameFrame
  005D3373: add edi, eax          ; dwExpireFrame = pGame->dwGameFrame + 375
  ...
  005D33BA: push 0x5d3310         ; 注册移除回调 SKILLS_StatRemoveCallback_ProgressiveStrike
  005D33C0: call 0x00625ce0       ; STATLIST_SetStatListRemoveCallback
  ...
  005D33F0: push edi              ; dwExpireFrame
  005D33F1: push esi              ; pStatList
  005D33F2: call 0x006260b0       ; [动作 1] STATLIST_SetExpireFrame(pStatList, dwExpireFrame)
  005D33F7: mov ecx, [ebp+0x8]    ; pGame
  005D33FA: push 0; push 0; push edi; push 0x0c ; EVENTTYPE_STATREGEN/EXPIRE (0x0C)
  005D3401: mov edx, ebx          ; pUnit
  005D3403: call 0x005417d0       ; [动作 2] EVENT_SetEvent(pGame, pUnit, 0x0C, dwExpireFrame, 0, 0)
  ```
  > [!IMPORTANT]
  > **必须同时执行动作 1 与动作 2！** 仅调用 `STATLIST_SetExpireFrame` 而不调用 `EVENT_SetEvent(pGame, pUnit, 0x0C, newExpireFrame, 0, 0)`，会导致旧的 `0x0C` 事件在原 15 秒处检查到 `dwExpireFrame > dwGameFrame` 而跳过清理后，在新的 15 秒处**没有任何事件触发过期清理**（聚气永久不灭）！

#### (2) 全部 5 种终结技的统一消耗汇聚点（`0x005D5220`）
穷举 `Game.exe` 中 `SKILLS_ReleaseProgressiveCharges`（**`0x005D5220`**）的全部调用点（`xref_call 0x005D5220`），共且仅有 **6 处**，精准覆盖刺客全部 5 种终结技：
- `0x0056F1CE`：普通近战攻击（Normal Attack）
- `0x005D5A8C`：龙爪（Dragon Talon，每一脚命中均独立调用）
- `0x005D6399` & `0x005D63E1`：双龙爪（Dragon Claw，主副手两段击各自调用）
- `0x005D71F2`：神龙摆尾（Dragon Tail）
- `0x005D79DF`：飞龙在天（Dragon Flight）

同时核查了猛虎击物理加成 `SKILLS_ApplyProgressivePhysicalDamageBonus`（`0x005D3AC0`）和眼镜蛇击/元素转换 `SKILLS_ApplyProgressiveLeechAndElementalDamage`（`0x005D3BA0`）：**两者均为只读读取聚气 `StatList` 写入伤害结构体，绝不删除任何聚气状态**。

#### (3) `SKILLS_ReleaseProgressiveCharges` 内部精确清除点（`0x005D5470..0x005D547C`）
在 `0x005D5220` 内部：
- `0x005D5237`：`test byte [pDamage+0x4], 0x1`（`RESULTFLAG_HIT`），未命中直接返回（不释放、不消耗、不刷新，天然契合 D2R 2.6 规则！）；
- `0x005D5280..0x005D5465`：遍历 `sgptDataTables->pProgressiveStates`，对每个生效的聚气 `StatList` 依次执行 `pSkillsTxt->wSrvPrgFunc[0..charge-1]`，并在 `0x005D5465` 调用 `0x00571AA0` 广播 **S2C `0xA3`** 给客户端播放释放特效；
- **`0x005D5470..0x005D549D`**：**全引擎唯一的聚气消耗删除与状态清位点！**
  ```asm
  005D5470: push esi              ; pStatList
  005D5471: push edi              ; pUnit
  005D5472: call 0x006277e0       ; D2Common_RemoveStatListFromUnit (触发 0x005D3310 关掉 STATE_PROGRESSIVE*)
  005D5477: push esi              ; pStatList
  005D5478: call 0x00626cd0       ; STATLIST_FreeStatList
  ...                             ; 循环结束
  005D5497: push edi              ; pUnit
  005D5498: call 0x0063a2d0       ; STATES_ClearProgressiveStates (清除 pUnit 上全部 STATE_PROGRESSIVE* 位并写入 EndStateFlags 触发 S2C 0xA9！)
  ```
- **工程实现极度优雅**：在 `SKILLS_ReleaseProgressiveCharges` 入口（6 处调用点）掷一次马赛克检定（0 爪 = 0%，1 爪 = 50%，2 爪 = 100%）：
  - 若**未触发**不消耗：正常执行 `0x005D5472` + `0x005D5478` + `0x005D5498` 清除全部聚气与状态位；
  - 若**触发**不消耗：在 `0x005D5472` / `0x005D5478` **跳过删除与释放**，改为对每个 `pStatList` 调用 `STATLIST_SetExpireFrame(pStatList, pGame->dwGameFrame + 375)` 并在本次释放中去重注册 1 次 `EVENT_SetEvent(pGame, pUnit, 0x0C, pGame->dwGameFrame + 375, 0, 0)`，同时在 **`0x005D5498` 跳过 `STATES_ClearProgressiveStates (0x0063A2D0)`**，防止循环结束后清掉 `STATE_PROGRESSIVE*` 导致光球熄灭与后续终结技漏检聚气！
  - **注意一个极其细腻的边界**：若聚气是猛虎击（`Tiger Strike`）或眼镜蛇击（`Cobra Strike`），它们在 `0x005D5220` 中 `wSrvPrgFunc` 为空，但仍会进入同一遍历循环并在 `0x005D5470` 处被清理，因此在 `0x005D5472` / `0x005D5478` / `0x005D5498` 三处统一拦截即可**一次性覆盖全部 6 种聚气技的保留与 15 秒刷新**！

---

### 2.4 维度四：客户端视觉光球（Orb）同步与本地预测实锤

在纯服务端零补丁下，最关键的担忧是：“服务端保留并刷新了 15 秒聚气，未修改的 1.14d 客户端会不会在发动终结技时本地提前清掉旋转光球，或者客户端本地 15 秒倒计时到期把光球灭掉？”

对 `Game.exe` 客户端代码段（`< 0x00525000`）全部相关封包与状态函数进行穷举反汇编，**全部实锤为最理想情况**：

1. **S2C 状态封包（`0x007114D0` 表）均不携带过期时间字段**：
   - **S2C `0xA7`**（`0x0045EDE0`, 7B `DelayedState`）：`[0xA7, type, uid(4), stateId]` -> `0x004D9B20` + `0x004D9E60`（点亮状态/光球 Overlay）。
   - **S2C `0xA8`**（`0x0045EE20`, 变长 `SetState`）：`[0xA8, type, uid(4), len, stateId, statBitstream]` -> 更新层数 stat + `0x004D9E60`（刷新 1/2/3 颗旋转光球）。
   - **S2C `0xA9`**（`0x0045EF60`, 7B `EndState`）：`[0xA9, type, uid(4), stateId]` -> `0x004D9F40`（销毁光球 Overlay）+ `0x004D9C30`（删除客户端 `StatList` 并关闭状态）。
   - **S2C `0xAA`**（`0x0045EFA0`, 变长 `AddUnitStates`）：批量状态初始化，同样无过期时间字段。
2. **全客户端对刺客聚气无任何本地 15 秒倒计时**：
   - 穷举全客户端（`< 0x00525000`）对 `STATLIST_SetExpireFrame`（`0x006260B0`）的全部调用，仅存 **2 处**（`0x004E315B` 与 `0x004F257D`），两者均硬编码作用于 `state = 0x0C`（持续 `0x07` 帧），与刺客聚气完全无关。
   - 印证：即便在原版 `0x005D3320` 中，刺客满 3 层聚气后再次攻击刷新 15 秒时（`0x005D3421: cmp eax, ecx; je 0x005d347d`），原版服务端本身就**不会向客户端重发任何 `0xA8` 状态包**！
3. **客户端收到终结技聚气释放包 S2C `0xA3` 时绝不清除光球**：
   - 服务端在 `0x005D5465 -> 0x00571AA0` 发送的是 **S2C `0xA3`**（24 字节），客户端由 `0x0045D5E0 -> 0x004C6AC0` 处理。
   - 反汇编 `0x004C6AC0..0x004C6DD3` 证实：客户端查询现有聚气 `StatList`（`0x004C6B44`），按 `prgstack` 顺序执行客户端视觉投射物回调（`0x004C6C4C` / `0x004C6D1E`），并在 `0x004C6C6B` **将聚气层数原封不动恢复回原始值**；全程**绝不调用 `RemoveStatList` (`0x006277E0`)**（全客户端仅 4 处调用：`0x004C21C1`、`0x004D9C9B` [即 S2C `0xA9`]、`0x004E678E`、`0x004E6811`），也**绝不调用 `STATES_ToggleState(..., 0)` (`0x00639DB0`)**。
4. **结论**：未修改的 1.14d 客户端旋转光球 100% 被动服从服务端。只要服务端在触发马赛克不消耗时跳过 `0x005D5472`/`0x005D5478` 并刷新过期帧，**无需发送任何额外状态包**，客户端屏幕上所有 1~3 颗各色聚气光球就会丝滑保持旋转，直到新的 15 秒真正到期服务端自动触发 `0x005D3310` 推送 `S2C 0xA9` 时才同步熄灭！

---

### 2.5 维度五：`.d2s` 存档持久化与插件热插拔安全性（重大陷阱实锤）

角色保存与读取 `.d2s` 存档时，物品编解码与 `0x9C`/`0x9D` 共用 `ITEMS_SerializeItem`（`0x00630876`）和 `ITEMS_DecodeItemFromBitstream`（`0x0062D1C4`）。**但在角色读档进入房间时，原版 1.14d 服务端存在两处严格的符文之语合法性反作弊校验**：

- **`0x00533789..0x005337AC`**（读档加载角色背包/装备物品循环）
- **`0x0056AD64..0x0056AD92`**（读档/跨容器反序列化单个物品）

```asm
0053378A: call 0x00628110       ; ITEMS_GetItemFlags(pItem)
0053378F: test eax, 0x4000000   ; ITEMFLAG_RUNEWORD ?
00533794: je   0x005337ae
0053379A: call 0x0062bed0       ; ITEMS_FindRunewordTxtRecord(pItem) !!
0053379F: test eax, eax
005337A1: jne  0x005337ae       ; 在 Runes.txt 找到匹配 -> 合法保留
005337A9: call 0x00563470       ; 未找到匹配 -> 调用 0x00563470 销毁删除该装备！！
```

反汇编 **`0x00563470`** 证实：该函数根据 `pItem->dwMode`（`0`=背包/箱子/方块、`1`=穿戴中、`4`=光标上）分别调用移除并释放函数（`0x0055EEA0` / `0x00560CD0` 等），**直接将这件无法在原版 `Runes.txt` 中匹配的符文之语装备永久删除**！

**热插拔与读档安全矩阵**：
1. **插件持续运行时**：
   - 若插件在内存中激活了 `pRunesTxt` 中的复用槽位（`nComplete=1`, `nRune={Mal, Gul, Amn}`, `wIType={h2h}`），则 `0x0062BED0` 在合成、序列化、读档三处全部原生返回该条目——**退出重进 100% 正常，绝不坏档、绝不丢装**。
2. **将来停用/卸载插件时**：
   - **若采用 `ITEMFLAG_RUNEWORD`（路线 A）**：角色 `.d2s` 存档本身**不会损坏无法登录**，但原版服务端读档时 `0x0062BED0` 对 `Mal+Gul+Amn` 返回 `NULL`，**玩家的马赛克爪会被 `0x00563470` 直接没收蒸发**！
   - **若不打 `ITEMFLAG_RUNEWORD`（路线 B）**：原版读档跳过 `0x0053378F`/`0x0056AD6D` 校验，**装备 100% 完整保留在角色身上**（包括 3 枚符文、全部 9 条写入 `0x40` 基础属性列表的常规词条和 `"Mosaic"` 刻名），仅失去“不消耗聚气”的被动效果，重新挂载插件立即恢复全部能力！

---

## 三、可行方案对比与推荐架构设计

### 3.1 四种可行路线横向对比

| 评估维度 | 路线 A：内存复用 `pRunesTxt` 未启用槽位（原生金色符文之语） | 路线 B：无 `ITEMFLAG_RUNEWORD` 强化三孔爪（零删装热插拔版） | 路线 C：路线 A + 卸载前自动降级迁移开关 | 路线 D（参照）：放宽约束加轻客户端 MPQ 补丁 |
| :--- | :--- | :--- | :--- | :--- |
| **客户端零补丁** | **是** | **是** | **是** | 否（需玩家下载 MPQ） |
| **客户端名称显示** | 顶行金色槽位名（如 `Tempest`/`暴風雨`）或覆写 `0x0F9B` 留空 + 底材行 `(Mosaic) 巨鹰爪` / `Mosaic's Greater Talons` | **灰色** `(Mosaic) 巨鹰爪` / `Mosaic's Greater Talons`（无符文之语顶行） | 同路线 A（降级后转为路线 B） | **完美金色** `Mosaic` / `马赛克` |
| **9 条常规属性显示** | 100% 原生完整显示 | 100% 原生完整显示 | 100% 原生完整显示 | 100% 原生完整显示 |
| **“50% 不消耗聚气”Tooltip** | 不可显示（`0x26` 公告/指令补偿） | 不可显示（`0x26` 公告/指令补偿） | 不可显示（`0x26` 公告/指令补偿） | 仍需客户端改 `ItemStatCost.txt` + `.tbl` |
| **合成方式** | 原版直接按序镶嵌 `Mal + Gul + Amn` 自动成装 | 需 Hook `0x00562802` 拦截最后一枚 `Amn` 手动注入 `0x40` 词条 + 刻名 | 同路线 A | 原版直接镶嵌 |
| **热卸载插件安全性** | **危险**：卸载后读档被 `0x00563470` 删除装备 | **100% 安全**：卸载后装备及全部 9 条属性完整留存，重挂即复原 | **安全**：可配 `downgrade_on_load=1` 在读档时安全剥离 `ITEMFLAG_RUNEWORD` 转为路线 B | 不适用 |
| **服务端实现复杂度** | **低（最顺应原版引擎）** | 中（需自写 Roll 属性、注入 `0x40` StatList、刷新客户端） | 中低（路线 A 基础上增 30 行迁移函数） | 高（运维分发客户端补丁成本高） |

### 3.2 推荐架构设计

- **若服务器长期保留马赛克特色玩法、追求最接近原生符文之语的金色视觉体验**：推荐 **路线 C（即“路线 A 为主体 + 内置可选安全剥离开关”）**。
- **若严格奉行“随时直接删 DLL 零运维前置动作且绝不丢玩家任何一件装备”的最高热插拔安全红线**：推荐 **路线 B**（放弃金色标题，换取 100% 原版读档免疫删除）。

#### 核心模块与 1.14d 关键 Hook 点清单（以推荐的路线 A/C 为例，严格遵循 `插件开发指南.md`）

1. **模块 1：符文之语表注册（零 Code Patch，纯内存数据初始化）**
   - 时机：游戏服完成 DataTables 加载后（首次进入 `D2GAME_ClientJoin` 回调 `0x0052D5E1` 或首次调用 `0x00562802` 时幂等初始化一次，并在 `DLL_PROCESS_DETACH` 显式卸载时按原快照还原该槽位）。
   - 目标：`pRunesTxt = *(*D2RunesTxt)(0x0096CA9C)` 中选中一个原版 `nComplete == 0` 的休眠槽位（默认 **`Runeword140`**，并将 `wStringId` 覆写为 `3995 / 0x0F9B` 单空格以避免显示无关名称，均支持通过 INI 调整）。
   - 写入字段：
     - `nComplete = 1`，`nServer = 0`（允许非天梯房间合成）
     - `wIType = { ITEMTYPE_HAND_TO_HAND, 0, 0, 0, 0, 0 }`，`wEType = { 0, 0, 0 }`
     - `nRune = { classId("r23 "), classId("r25 "), classId("r11 "), -1, -1, -1 }`（动态通过 `GetItemClassIdByCode` `0x00633680` 获取，避免硬编码魔数）
     - `pProperties[0..5]` 填入 6 条原版属性（`skilltab 20 2 2`、`swing2 20 20`、`dmg% 200 250`、`extra-fire 8 15`、`extra-cold 8 15`、`extra-ltng 8 15`，第 7 项 `nProperty = -1` 终止；`Mal/Gul/Amn` 自身 3 条由引擎镶嵌自动附加）。
   - **可选刻名增强**：在 `0x00562823`（`call 0x006600A0`）处安装 5 字节 Call-Site Hook：当合成命中的正是马赛克槽位且 INI 开启 `personalize_name = 1` 时，给物品置位 `ITEMFLAG_PERSONALIZED (0x01000000)` 并将 `ItemData->szPlayerName` 写入 `"Mosaic"`，随后向玩家发送暗金色 `Packet 0x26` 播报马赛克核心机制说明。

2. **模块 2：刺客终结技聚气不消耗与 15 秒刷新（核心 Call-Site Hook）**
   - **Hook 点**：`SKILLS_ReleaseProgressiveCharges`（`0x005D5220`）内部或对其全部 6 个调用点 / 内部清除点 `0x005D5472`（`call 0x006277E0`）进行拦截。
   - **最干净的 Hook 方案（推荐）**：直接 Hook **`0x005D5220`** 的 6 个调用点（`0x0056F1CE`、`0x005D5A8C`、`0x005D6399`、`0x005D63E1`、`0x005D71F2`、`0x005D79DF`，或在 `0x005D5472` + `0x005D5478` 安装小型 Call-Site 跳板并由外层 TLS/线程局部标志传递本次攻击的 `preserve_charges` 判定结果！）：
     - 采用**外层（6 处调用点）计算一次本次终结技的 `preserve_charges` 布尔值 + 内层（`0x005D5472` 与 `0x005D5478`）执行保留/刷新**的双层设计，优势在于：
       1. 一次终结技命中（同时释放猛虎 + 眼镜蛇 + 焰拳 + 雷电爪 + 寒冰刃 + 凤凰全部 6 种聚气）**只掷一次概率骰子**（与 D2R 2.6 一致：要么全部保留并刷新，要么全部消耗，不会出现“单马赛克 50% 时一半留着一半消耗”的异常分裂！）；
       2. 完全复用原版 `0x005D5220` 内部全部技能释放逻辑，不重写一行原版释放代码，零兼容性风险！

#### 核心伪代码流程

```zig
// 判定当前激活手上有几把有效马赛克爪（严格只查 BODYLOC_RARM=4 和 BODYLOC_LARM=5）
fn countActiveMosaicClaws(pPlayer: *UnitAny) u32 {
    if (pPlayer.dwType != 0) return 0; // 仅玩家（或按需排除雇佣兵）
    const pInv = pPlayer.pInventory orelse return 0;
    var count: u32 = 0;
    for ([_]u32{ 4, 5 }) |body_loc| { // BODYLOC_RARM=4, BODYLOC_LARM=5（W键切副手会自动互换到 11/12）
        const pItem = inventoryGetItemFromBodyLoc(pInv, body_loc) orelse continue;
        if (isValidActiveMosaicClaw(pItem)) count += 1;
    }
    return count;
}

fn isValidActiveMosaicClaw(pItem: *UnitAny) bool {
    const pData = getItemData(pItem) orelse return false;
    // 1. 排除已损坏装备 (ITEMFLAG_BROKEN = 0x100)
    if ((pData.dwItemFlags & 0x00000100) != 0) return false;
    // 2. 检查底材为爪类 (h2h)
    if (itemsCheckItemTypeId(pItem, ITEMTYPE_HAND_TO_HAND) == 0) return false;
    // 3. 路线 A: 检查 ITEMFLAG_RUNEWORD 且孔内 3 枚符文严格为 Mal + Gul + Amn
    if ((pData.dwItemFlags & 0x04000000) == 0) return false;
    return hasExactRunesInOrder(pItem, .{ RUNE_MAL, RUNE_GUL, RUNE_AMN });
}

// 拦截 SKILLS_ReleaseProgressiveCharges(pGame, pUnit, pDamage)
fn hookReleaseProgressiveCharges(pGame: *Game, pUnit: *UnitAny, pDamage: *Damage) void {
    var should_preserve = false;
    // 严格遵守原版命中前提 (RESULTFLAG_HIT = 0x1)
    if (pDamage != null and (pDamage.wResultFlags & 0x1) != 0) {
        const claws = countActiveMosaicClaws(pUnit);
        const chance = @min(claws * g_config.no_consume_chance_per_claw, 100); // 默认每把 50%，双持 100%
        if (chance >= 100) {
            should_preserve = true;
        } else if (chance > 0) {
            should_preserve = (rollRandom(&pUnit.dwSeed) % 100) < chance;
        }
    }

    // 通过作用域状态传递给内部 0x005D5472 / 0x005D5478 Hook
    g_ctx = .{ .active = should_preserve, .pGame = pGame, .pUnit = pUnit };
    defer g_ctx = .{};

    orig_SKILLS_ReleaseProgressiveCharges(pGame, pUnit, pDamage);
}

// 拦截 0x005D5472: D2Common_RemoveStatListFromUnit(pUnit, pStatList)
fn hookRemoveProgressiveStatList(pUnit: *UnitAny, pStatList: *StatList) void {
    if (g_ctx.active and g_ctx.pUnit == pUnit) {
        // 不移除聚气！改为重置 15 秒 (375 帧) 过期帧并重新注册 0x0C 过期事件
        const new_expire = g_ctx.pGame.dwGameFrame + g_config.refresh_frames; // 默认 375
        statlistSetExpireFrame(pStatList, new_expire);              // 0x006260B0
        eventSetEvent(g_ctx.pGame, pUnit, 0x0C, new_expire, 0, 0);  // 0x005417D0
        return; // 跳过原版移除，客户端光球自动保持旋转！
    }
    orig_RemoveStatListFromUnit(pUnit, pStatList);
}

// 拦截 0x005D5478: STATLIST_FreeStatList(pStatList)
fn hookFreeProgressiveStatList(pStatList: *StatList) void {
    if (g_ctx.active) return; // 严禁释放已保留的 StatList！
    orig_FreeStatList(pStatList);
}
```

#### 启动期只读 INI 配置项建议（遵循“功能型可配置插件”与 ADR-0003/0006 规范）
```ini
[Mosaic]
Enabled = 1
; 复用原版 Runes.txt 休眠槽位编号（默认 140 = Runeword140）
RunewordSlot = 140
; 覆写的客户端显示 StringID（默认 3995 = 0x0F9B 跨语言单空格，清空顶行干扰名；设为 0 则沿用槽位原名）
RunewordStringId = 3995
; 合成时自动刻名（7-bit ASCII 最长 15 字符，默认 Mosaic，留空则不刻名）
PersonalizeName = Mosaic
; 每把马赛克提供的聚气保持概率（默认 50，双持叠加封顶 100）
NoConsumeChance = 50
; 触发聚气保持时刷新的持续帧数（默认 375 = 15 秒 @ 25 FPS）
RefreshDurationFrames = 375
; 是否开启刺客 4 种聚气投射物的纯服务端独立命中冷却修复（0=原版全局NHD, 1=复刻 D2R 2.7 独立NHD）
FixAssassinNHD = 1
; 卸载前安全降级迁移模式（1=读档及新合成均转为无 ITEMFLAG_RUNEWORD 安全形态，过渡期继续触发聚气保持）
DowngradeOnLoad = 0
```

---

## 四、关键风险、已知局限与 1.14d 特有陷阱

### 4.1 陷阱一：1.14d 全局 NextHitDelay (NHD) 与马赛克双持生态冲突（一手实锤！）

这是 1.14d 移植 D2R 2.6 马赛克时**最容易被忽视、但对实战手感影响最致命**的底层差异：

- **本地 `Missiles.txt` 实证**：
  - `L560: clawsofthunderbolt`（雷电爪 3 层电弹）：`NextHit = 1, NextDelay = 4`
  - `L561: clawsofthundernova`（雷电爪 2 层新星）：`NextHit = 1, NextDelay = 4`
  - `L570: royalstrikechainlightning`（凤凰 2 层连锁闪电）：`NextHit = 1, NextDelay = 4`
  - `L571: royalstrikechaosice`（凤凰 3 层寒冰弹）：`NextHit = 1, NextDelay = 4`
  - （注：焰拳 `L558/L559`、寒冰刃 `L562`、凤凰 1 层陨石 `L565-L569` 无 NHD。）
- **`Game.exe` 1.14d 底层实锤**：
  - 1.14d 在 `0x005ADB00`（被 `0x005AE07A`、`0x005AE0EE`、`0x005B02BB` 调用）对命中目标施加**全局唯一状态 `STATE_JUSTHIT (0x56 = 86)`**（持续 `pMissilesTxt->bNextDelay` 即 4 帧，回调 `0x005ADAF0` 解除）。
  - 服务端碰撞判定仅在 **`0x005A8764`** 与 **`0x005ADF90`** 检查 `pMissilesTxt->bNextHit (+0x188) != 0 && STATES_CheckState(pTarget, 0x56) != 0`，一旦目标处于 `STATE_JUSTHIT`，**任何来源的 NHD 投射物全部直接吞伤跳过**！
- **对马赛克双持的毁灭性影响**：
  - 马赛克标准玩法是同时叠满雷电爪 + 凤凰 + 寒冰刃，用 **2~3 帧/脚的龙爪（Dragon Talon）** 高频踢击。在原版 1.14d 全局 NHD 下，雷电爪 2 层新星一命中立刻触发 4 帧 `STATE_JUSTHIT`，将同一脚炸出的雷电爪 3 层电弹、凤凰 2 层闪电 / 3 层冰弹、甚至 3 帧后下一脚释放的全部 NHD 投射物**统统吞掉**，实战伤害大幅缩水且与队友的闪电新星/震波互相吞伤！
- **纯服务端顺带解决方案**：
  - **方案 1（极简暴力，慎用）**：将运行时内存中上述 4 个投射物的 `pMissilesTxt->bNextHit` 置 0。缺点：同一次释放的多发 `clawsofthunderbolt` 或 `royalstrikechaosice` 会重叠命中同一单体，伤害显著高于 D2R 2.7 官方平衡。
  - **方案 2（推荐：纯服务端复刻 D2R 2.7 独立 NHD）**：Hook `0x005ADB00`（施加）与 `0x005A8764` / `0x005ADF90`（检查），当投射物源自上述刺客聚气投射物（或全游戏投射物）时，绕过全局 `STATE_JUSTHIT`，改由插件在内存中按 `(targetUnitId, missileClassId + casterUnitId)` 维护小型定长环形表记录 4 帧到期帧号——**零客户端补丁、完美复刻 D2R 2.7 互不吞伤且防止同发多弹重叠秒杀的官方体验**！

### 4.2 陷阱二：双爪、副手切换（`W` 键）、损坏与多段终结技边界

1. **副手切换（`C2S 0x60` -> `0x0054CE70 -> 0x005616A0`）**：
   - 反汇编 `0x005616A0` 确认，玩家按 `W` 切换武器时，引擎将 `BODYLOC_RARM (4)` ↔ `BODYLOC_RARM2 (11)` 与 `BODYLOC_LARM (5)` ↔ `BODYLOC_LARM2 (12)` 互换。
   - 插件**严禁遍历整个 `pInventory` 统计马赛克数量**（否则切到副手 CTA/Spirit 或放在背包里的马赛克也会生效），必须严格调用 `INVENTORY_GetItemFromBodyLoc`（`0x0063BDE0`）仅检测槽位 `4` 和 `5`。
2. **耐久归零（损坏）装备过滤**：
   - 耐久耗尽的爪子仍留在槽位 `4`/`5`，但带有 `ITEMFLAG_BROKEN (0x100)`；判定函数必须排除带 `0x100` 标记的物品，避免 0 耐久爪白嫖不消耗聚气。
3. **不满足力量/敏捷需求（“红装”）**：
   - 若因装备切换导致属性不足无法实际生效，应进一步校验物品的红装/激活状态（或检查该槽位物品的 `StatList` 是否已挂载到玩家身上），避免未激活的红装爪触发效果。
4. **双龙爪（Dragon Claw）与龙爪（Dragon Talon）的多段触发**：
   - 龙爪每踢一脚调用一次 `0x005D5220`，双龙爪左右手各调用一次 `0x005D5220`（`0x005D6399`、`0x005D63E1`）。单马赛克（50%）时，连续多脚/两击会各自独立掷 50% 骰子，直至某次检定失败才消耗；双马赛克（100%）则每一脚/每一击均全量爆发并刷新 15 秒，与 D2R 2.6 行为完全一致。
5. **非线程安全全局变量注意**：
   - `d2gs` 服务端主游戏循环按房间单线程驱动（`pGame` 内部帧循环串行），但若多游戏线程并发执行 `SKILLS_ReleaseProgressiveCharges`，传递 `should_preserve` 必须使用 **`threadlocal`（TLS）变量**而非普通进程全局变量，防止跨房间竞态污染！

### 4.3 陷阱三：客户端生态兼容（中文客户端、物品过滤器 / BH / Maphack）

- **中文客户端名称显示局限**：
  - 启用 `ITEMFLAG_PERSONALIZED` (`"Mosaic"`) 时，受 7-bit ASCII 协议与 `0x005272B0` 硬编码格式制约，刻名落在下方灰色底材行：英文端显示 `Mosaic's Greater Talons`，简体/繁体中文端显示 `(Mosaic) 巨鹰爪`；
  - 启用刻名会覆写底材原有刻名并占用该装备的 A5 安雅刻名位。
- **物品过滤器 / BH / Maphack 兼容**：
  - BH 等客户端过滤器识别符文之语通常依赖 `ITEMFLAG_RUNEWORD` + `wMagicPrefix[0]`（StringID）。保持 `ITEMFLAG_RUNEWORD` 时，客户端过滤器仍将其识别为符文之语高亮显示；若经安全降级迁移去除 `ITEMFLAG_RUNEWORD` 后，过滤器会将其视作普通 3 孔镶嵌爪（可能被严格过滤规则隐藏地上掉落标签，需提醒玩家勿随手丢地）。
- **与本仓库现有插件的兼容性**：
  - 核查仓库全部既有插件，Hook 点均无交集：`cube_enhance`（`C2S 0x4F`）、`rune_exchange`（`C2S 0x33`）、`larzuk_socket`（`0x0052D5E1` 与 `0x0057Axxx`——注：若马赛克同样在 `0x0052D5E1` 初始化表，应改为在 `0x00562802` / `DllMain` 延迟线程或非冲突点初始化，避免与 `larzuk_socket` 竞争同一 5 字节 Call-Site！）、`viper_bug_fix`（`0x0059F91A`）。

---

## 五、参考信源与 1.14d 关键地址索引

### 5.1 外部一手权威信源
1. **Blizzard D2R 2.6 官方规格与解包 `runes.txt`**：`Runeword173 Mosaic`（`h2h`, `r23 + r25 + r11`, `skilltab 20 2 2`, `charge-noconsume 50 50`, `swing2 20 20`, `dmg% 200 250`, `extra-fire/cold/ltng 8 15`）
2. **ThePhrozenKeep/D2MOO 源码对照**：
   - `source/D2Game/include/SKILLS/SkillAss.h`（全部刺客聚气/终结技 1.14d VA 映射）
   - `source/D2Common/include/DataTbls/ItemsTbls.h`（`D2RunesTxt` 0x120 字节结构体定义）
   - `source/D2Common/src/Items/Items.cpp` / `source/D2Game/src/ITEMS/ItemMode.cpp`
3. **本地 1.14d 数据文件**：`C:\Users\胡润迪\Desktop\D2\Missiles.txt`（`L560`, `L561`, `L570`, `L571`）

### 5.2 本地 `Game.exe`（1.14d, ImageBase `0x00400000`）实证地址总表

| 虚拟地址 (VA) | 所属模块 | 实测功能与关键证据 |
| :--- | :--- | :--- |
| `0x0096CA98` / `0x0096CA9C` | `D2Common` | 全局 `Runes.txt` 表头：`[+0x00]=nRunesTxtRecordCount (170)`、`[+0x04]=pRunesTxt`（每条 `0x120` 字节；由 `0x00639CB0` 返回） |
| `0x0062BED0` | `D2Common` | `ITEMS_FindRunewordTxtRecord(pItem)`：核验底材类型、孔内符文序列与 `nComplete (+0x80) != 0` |
| `0x00562802` / `0x006600A0` | `D2Game`/`D2Common` | 镶嵌符文触发符文之语匹配（`0x00562802`）与 `ITEMS_CreateRuneword`（`0x006600A0`，置位 `0x04000000` 并施加 `0xAB` 属性列表） |
| `0x0053379A` / `0x0056AD78` | `D2Game` | `.d2s` 读档符文之语反作弊核验点；若 `0x0062BED0` 返回 `NULL` 则调用 **`0x00563470`** 永久删除该装备 |
| `0x00630876` / `0x00630EC2` | `D2Common` | `ITEMS_SerializeItem`：写 `ITEMFLAG_RUNEWORD` 16-bit `wStringId`（`0x006308AF`）；跳过 `SaveBits == 0` stat（`0x00630EC2`） |
| `0x0062D1C4` / `0x0062D27A` | `D2Common` | `ITEMS_DecodeItemFromBitstream`：读 16-bit 写 `wMagicPrefix[0]`（`+0x38`）；读 `0x01000000` (`PERSONALIZED`) 7-bit ASCII 刻名 |
| `0x0062D94A` / `0x0062D96A` | `D2Common` | 位流 StatList 解码循环：`statId == 0x1FF` 结束，`statId >= [sgptDataTables+0xBD4] (359)` 直接中止循环 |
| `0x0048C10B..0x0048C1D8` | `D2Client` | 客户端符文之语名称渲染：取 `wMagicPrefix[0]` 查 `D2Lang_GetLocaleText` (`0x00524A30`)，空则回退 `0x0F9B`，着金色 `0x4` |
| `0x0048CAFC` / `0x00484C90` | `D2Client` | 客户端 `ITEMFLAG_PERSONALIZED` (`0x01000000`) 刻名拼接：对 `dwQuality < 5`（含全部符文之语）自动在金色名前叠加所有格刻名 |
| `0x005D3310` / `0x005D3320` | `D2Game` | 刺客聚气过期回调（关 `STATE_PROGRESSIVE*`）与聚气叠加函数（`0x006260B0` 设过期帧 + `0x005417D0` 注册 `0x0C` 事件） |
| `0x005D5220` | `D2Game` | `SKILLS_ReleaseProgressiveCharges`：全部 5 种终结技唯一汇聚点（6 处调用：`0x0056F1CE`/`0x005D5A8C`/`0x005D6399`/`0x005D63E1`/`0x005D71F2`/`0x005D79DF`） |
| `0x005D5472` / `0x005D5478` / `0x005D5498` | `D2Game` | `SKILLS_ReleaseProgressiveCharges` 内聚气清除与状态清位点（`RemoveStatListFromUnit` + `FreeStatList` + `STATES_ClearProgressiveStates 0x0063A2D0`） |
| `0x005D3AC0` / `0x005D3BA0` | `D2Game` | 猛虎击/眼镜蛇击/元素转换只读加成函数（不消耗聚气） |
| `0x00571AA0` / `0x0045D5E0` | `D2Game`/`D2Client` | 聚气释放广播 **S2C `0xA3`** 发送与客户端处理（`0x004C6AC0` 仅播特效并还原层数，绝不清除玩家光球） |
| `0x0045EDE0`..`0x0045EFA0` | `D2Client` | S2C `0xA7`/`0xA8`/`0xA9`/`0xAA` 状态包处理（无过期时间字段，光球熄灭完全依赖服务端 `0xA9`） |
| `0x005616A0` / `0x0063BDE0` | `D2Game`/`D2Common` | 武器切换（`C2S 0x60` 交换 `4/5` 与 `11/12`）与 `INVENTORY_GetItemFromBodyLoc` |
| `0x005ADB00` / `0x005ADAF0` | `D2Game` | 1.14d 全局 NHD 施加（挂 `STATE_JUSTHIT=0x56` 持续 `bNextDelay` 帧）与到期回调 |
| `0x005A8764` / `0x005ADF90` | `D2Game` | 1.14d 全局 NHD 碰撞吞伤检查点（查 `bNextHit (+0x188)` 与 `STATES_CheckState(pTarget, 0x56)`） |
