# D2 Dedicated Server Plugins (1.14d)

本仓库存放暗黑破坏神 II（Diablo II）1.14d 现代化私服服务端（基于 [d2-dedicated-server](https://github.com/jaenster/d2-dedicated-server)，Wine / Docker 集群部署）的纯服务端特色功能插件。

## 项目概况与核心铁律

- **技术栈与构建**：使用 Zig（0.16.0+）交叉编译 32 位 Windows PE 动态链接库（x86 DLL），在各插件子目录运行 `zig build -Doptimize=ReleaseSafe`，产物输出至各自的 `bin/`。
- **核心原则**：纯服务端实现、客户端零补丁、严禁修改原生服务端源码，每个插件保持独立热插拔。
- **权威数据与参考**：
  - 插件总目录与部署说明：见 `README.md`
  - 逆向、Hook、配置热重载与工程骨架规范：严格遵循 `插件开发指南.md`
  - 局域网测试服与远程生产服务器的连接信息及运维命令（仅存于本地，严禁写入本仓库或提交至 Git）：需要调试或部署时，查阅工作区上级目录 `../项目概况.txt`。
  - 暗黑 2 物品/技能/掉落等官方数据：严禁臆想，以工作区上级目录 `../114MPQ/` 中解包的 MPQ/TXT 为准（`../113CleanDLL/` 为 1.13c，与 1.14d 存在内存偏移差异）。
  - 临时辅助/诊断脚本统一放在工作区上级目录 `../temp/`，不污染插件仓库。
  - 多游戏服集群（`mods/` 与 `mods2/`）更新插件 DLL 或 INI/JSON 配置时需双边同步（不同步 `.log`）。

## Agent skills

### Issue tracker

Issues and specs are tracked in GitHub Issues for `cfwnico/d2-server-mods` via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five canonical triage roles (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at the repo root, created lazily). See `docs/agents/domain.md`.
