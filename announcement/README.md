# 暗黑破坏神 II 1.14d 服务端插件：全功能公告推送系统 (Announcement)

> **版本定位**：Diablo II Lord of Destruction v1.14d 单体服务端（`Game.exe`）  
> **设计哲学**：**纯服务端生效、客户端零修改（100% 原版直连）、中英文双语、安全无侵入、高内聚独立热插拔**

---

## 一、 功能概述

本插件为 Diablo II 1.14d 纯服务端提供专属系统级公告广播机制，满足服务器运营、活动宣传、规则说明及玩家提示的全部需求：

1. **进服 / 创房专属公告推送 (Join Announcements)**：
   - 当玩家创建新房间或加入已有房间时，系统自动向该玩家私有推送预设的若干条欢迎与规则公告（最多支持 10 条）。
   - 仅对刚进房的该玩家单独发送，不打扰房间内其他已在游玩的玩家。
2. **房间周期定时广播 (Periodic Announcements)**：
   - 随着房间存续时间，插件根据设定的时间间隔（如默认每 300 秒 / 5 分钟）自动向房间内的所有在线玩家广播公告。
   - **多种播放策略自由配置**：
     - **模式 0：轮播模式（Sequential Round-Robin）**：每次播放下一条公告，周而复始。
     - **模式 1：随机模式（Pseudo-Random）**：每次在公告池中按伪随机算法挑选一条广播。
     - **模式 2：全推模式（Broadcast All）**：每次将公告池内的所有内容依次全部推送一遍。
3. **自定义公告文字颜色 (Rich Custom Colors)**：
   - 支持直观易懂的**友好英文颜色名**（如 `gold`, `green`, `red`, `orange`, `yellow`, `blue`, `white`, `purple` 等）。
   - 同时支持原版 Diablo II 底层色彩编号（`0` ~ `11`）。
   - 每条公告均可单独指定专属颜色，实现不同重要程度的视觉分层。
4. **原生支持中文与英文 (UTF-8 / GBK / ASCII)**：
   - 基于暗黑原版底层消息分发协议，无缝适配中文版客户端与英文原版客户端。
5. **毫秒级热重载支持 (Live Hot-Reloading)**：
   - 配置文件 `announcement.ini` 保存后，插件在毫秒级内自动感知修改并动态生效，无需重启游戏或重新建房。
6. **客户端 100% 免补丁**：
   - 基于标准服务端系统聊天封包（Packet 0x26），原版纯净客户端直连直接显示在游戏聊天框中，零崩溃风险。

---

## 二、 逆向工程与技术原理

### 2.1 网络通信协议逆向 (Packet 0x26)

暗黑破坏神 2 原版单体服务端 `Game.exe` 中，系统级消息封包结构如下：

```
[Packet 0x26: Server Message]
Offset  Size  Field          Description
0x00    1     bCmd           0x26 (Server Chat / Announcement)
0x01    1     bType          0x04 (CHAT_SYSTEM: 系统广播公告)
0x02    1     bLang          0x00 (系统消息语言固定 0)
0x03    1     bUnk           0x00
0x04    4     dwUnitId       0x00000000 (0 表示系统发送)
0x08    1     bColor         字体颜色编号 (0x00~0x0B)
0x09    1     bUnk           0x00
0x0A    1     szSender       0x00 (空字符，代表无前缀昵称)
0x0B    N     szText         公告正文字符串 (以 \0 结尾)
```

- **底层发包辅助函数**：位于 `Game.exe` 的 `0x0053B280` (`SendPacket_Helper`)。
  - 调用规范：寄存器 `EDI = pClient`，栈入参 `[arg1 = TotalPacketLen, arg2 = pBuffer]`。

### 2.2 进服事件拦截点（零冲突）

- **拦截地址**：`0x0052D6F2`（位于 `D2GAME_ClientJoin` 尾部，函数 `0x0052D5B0`）。
- **原指令**：`call 0x0054AA40`（5 字节：`E8 49 D3 01 00`，事件广播分发）。
- **避让原则**：
  - `paged_stash` 拦截于 `0x0052D5D0`（创建/加入封包解包层）。
  - `larzuk_socket` 拦截于 `0x0052D5E1`（玩家进入游戏前置检查层）。
  - 本插件拦截于 `0x0052D6F2`，此时客户端句柄 `pClient` 与人物数据 `UnitAny` 已完全就绪且稳定，执行原始广播后，将进服公告安全直投至该玩家客户端。

### 2.3 房间主循环 Tick 拦截点（零冲突）

- **拦截地址**：`0x0052FD19`（位于 `QSERVER_TickAllGames` 主轮询，函数 `0x0052FC20`）。
- **原指令**：`call 0x0052D870`（5 字节：`E8 52 DB FF FF`，单房间帧更新函数）。
- **逻辑实现**：
  - `ECX` 寄存器传入 `pGame`（房间对象指针）。
  - 读取 `pGame + 0xA8`（`dwGameFrame`，游戏房间帧计数，固定 25 FPS）。
  - 当 `dwGameFrame > 0 && (dwGameFrame % (interval_seconds * 25) == 0)` 时触发广播。
  - 遍历房间单元哈希表（`pGame + 0x1120`，128 桶结构），抓取所有玩家实体（`dwType == 0`）并安全解出 `pClient`，实现房间内全员并发广播。

---

## 三、 配置文件详细说明 (`announcement.ini`)

配置文件可存放于 `announcement.dll` 同级目录或游戏根目录，支持热修改即时生效：

```ini
[Announcement]
; 插件总开关 (1=开启, 0=关闭)
Enabled = 1

; 调试/详细日志开关 (1=开启, 0=关闭)
; 开启后可在 announcement.log 中查看发包记录与进服玩家名称
LogVerbose = 1


[JoinAnnouncements]
; 进服/创房公告总开关 (1=开启, 0=关闭)
Enabled = 1

; 进服公告条数 (支持 1 ~ 10 条: Msg1 ~ Msg10)
Count = 3

; 公告内容与对应文字颜色
Msg1 = Welcome to Diablo II Server! Enjoy your adventure!
Color1 = gold

Msg2 = 歡迎來到暗黑破壞神 II 遊戲伺服器！祝您遊戲愉快！
Color2 = green

Msg3 = 溫馨提示：擊殺牛王後依然可以開啟秘密乳牛關卡，盡情暢玩！
Color3 = orange


[PeriodicAnnouncements]
; 房间周期定时广播总开关 (1=开启, 0=关闭)
Enabled = 1

; 广播间隔时间（秒）。例如 300 表示每 5 分钟 (300 秒) 广播一次
IntervalSeconds = 300

; 播放模式:
;   0 = 轮播模式 (Sequential Round-Robin): 每次播放下一条公告，循环播放
;   1 = 随机模式 (Pseudo-Random): 每次从列表中随机挑选一条公告播放
;   2 = 全推模式 (Broadcast All): 每次将列表中的所有公告全部按序播放一遍
Mode = 0

; 周期公告条数 (支持 1 ~ 10 条: Msg1 ~ Msg10)
Count = 4

; 周期公告列表与对应文字颜色
Msg1 = [系統公告] 房間已運行，伺服器定時自動存檔中，請放心暢玩。
Color1 = gold

Msg2 = [Tips] Type /help to see server commands. Report bugs to admin.
Color2 = green

Msg3 = [遊戲小貼士] 赫拉迪姆方塊合成支援拉蘇克無限打孔與重複開啟乳牛關！
Color3 = yellow

Msg4 = [友情提醒] 請注意遊戲時間，勞逸結合，享受健康遊戲生活！
Color4 = orange
```

### 颜色名称与代码速查表

| 友好名称 (推荐) | 数字代码 | 游戏内实际显示色彩 | 常见使用场景建议 |
| :--- | :---: | :--- | :--- |
| `gold` / `unique` | **4** | 暗金色 | 系统默认公告、重大提示（高贵不刺眼） |
| `green` | **2** | 套装绿色 | 欢迎致辞、玩法提示、绿色健康引导 |
| `orange` / `crafted` | **8** | 手工橙色 | 核心特性介绍、合成提示、醒目规则 |
| `yellow` / `rare` | **9** | 亮金黄色 | 小贴士、指令提示、技巧说明 |
| `red` | **1** | 警告红色 | 违规警告、断线维护通报 |
| `blue` | **3** | 魔法蓝色 | 官方网站、社区QQ群/DC群广播 |
| `white` | **0** | 普通白色 | 常规聊天配色 |
| `purple` | **11** | 紫色 | 特殊活动专属通告 |

---

## 四、 编译与工程构建

### 4.1 本地编译
在 `release/announcement/` 目录下执行：
```bash
zig build -Doptimize=ReleaseSafe
```
构建系统会自动完成以下操作：
1. 编译生成 32 位 x86 Windows PE 动态库；
2. 自动打包输出至 `bin/announcement.dll`、`bin/announcement.pdb`；
3. 自动同步复制最新的 `announcement.ini` 至 `bin/`。

---

## 五、 服务端部署说明

### 5.1 放置文件
将以下文件复制到服务端 mods 目录（如 `/opt/d2server/mods`）：
- `announcement.dll`
- `announcement.ini`

### 5.2 启动参数挂载
在服务端的挂载参数中增加：
```bash
Game.exe ... --loaddll announcement.dll
```
*(若同时挂载多个 DLL 导致命令行超过 256 字节，请配合 `cmdline_fix.dll` 使用)*
