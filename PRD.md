# Beach Invasion 1945 - Pacific 本地修改器（RE-UE4SS + Lua）PRD

- **文档版本**：v2.0（功能扩展 + 双层中文控制面板，已确认进入实施）
- **更新时间**：2026-11-24
- **目标游戏**：*Beach Invasion 1945 - Pacific*（Steam Win64 Shipping 构建，构建时间 `2025-09-02`）
- **运行引擎**：Unreal Engine 4.27（`++UE4+Release-4.27`，无第三方反作弊，Pak 索引未加密）
- **技术方案**：`RE-UE4SS v4.0.0`（`dwmapi.dll` 代理自动加载）+ 自定义 Lua Mod 脚本 + 原生 Windows WPF 悬浮中文控制面板
- **工作目录**：`UE4SS_Trainer/`（独立隔离于游戏原版目录之外）

---

## 1. 背景与目标

### 1.1 背景与迭代动因
在 v1.0 验证通过（UE4SS 注入、P0 无限弹药/无过热/无敌、P1 伤害倍率与变速均已实测通过）的基础上，结合第二次运行时探针捕获到的全局类 `BP_GameInstanceBH_C` 及实战痛点，v2.0 重点解决两件事：
1. **火力手感与战场节奏扩展**：补充射速倍率、零散布无后坐力、Power-Up 特效弹锁定、全 1~9 号武器槽解锁、空投补给箱、狂潮模式与快速清波，并完善全 6 张地图的精准满血表。
2. **解决“记不住快捷键”痛点**：提供 **双层中文交互界面** —— 游戏外置顶半透明中文悬浮控制面板（一键启动、可点按开关、实时同步状态与热键对照）+ 游戏内原生 HUD 小窗与控制台帮助指令，无需再翻聊天记录查按键。

### 1.2 项目目标
- 构建**纯本地、开源可控、可热更新、可一键卸载**的增强型单机修改方案。
- 基于游戏 UE 反射属性动态探测与跨地图适配（兼容 Iwo / Peleliu / Phill / Alaska / PearlHarbor / WakeIsland）。
- 不修改原版 `.pak` 打包文件（约 2.75 GB），保持游戏本体纯净。

### 1.3 非目标（Non-Goals）
- **不支持联机/合作模式对抗修改**：虽然包内存在 `Content/COOP/LatestMEthod` 相关资产，本项目仅服务于**单人本地游玩**，不绕过主机校验或同步限制。
- **不涉及 DLC 权限标记修改**：不读写任何付费 DLC 解锁标记（如 `bIsDLCEnabled`、`IsLastLevelDLC`）。
- **不引入第三方闭源商业修改器客户端**。

---

## 2. 实测核心游戏实体与反射映射（已验证）

基于 `InvasionBeach_Iwo_WaveMode` 局内探针与 `NewWidgetTest` 全局探针实测结果（详见 [fields_mapping.md](fields_mapping.md)）：

| 类别 | 实测类路径 / 实例 | 关键可改属性 / 函数 |
| :--- | :--- | :--- |
| **全局实例** | `/Game/BH/BP_GameInstanceBH.BP_GameInstanceBH_C` | 全 6 图血量上限 `W1_Health_*`~`W9_Health_*`、`TotalPoints`、`ArtilleryCount`、`MaxCount`、`Flak_01Available`~`Turret_02Available` |
| **玩家控制器** | `BP_COOP_PlayerController_Iwo_C` 等 | `Pawn`、`CoopWidget`、`ScatterValue`、`ScatterIndex`、`FirstPowerUp`、`SecondPowerUp`、`PowerUpCombinationValue`、`WeaponLockArray`、`UpdateSelectedWeaponHealth` |
| **游戏状态** | `BP_COOP_GameState_Iwo_C` 等 | `W1 Health`~`W9 Health`（含 `W3  Health`、`w5 Health`）、`W*MaxHealth*`、`ProgPoints`、`Artillery`、`RemainingEnemies`、`Target Concurrent Enemy Number` |
| **游戏模式** | `BP_COOP_Gamemode_Iwo_C` 等 | `Spawn Supply Box` |
| **武器/炮台** | 继承 `BP_PlayerWeaponPawn_C` | `AmmoCount`/`CurrentAmmo`、`MaxAmmo`、`Heat`、`IsOverheated`/`OverHeat`、`ReloadDuration`、`RoundsPerSecond`/`FireRate`、`ScatterValue`/`CurrentScatter`/`ScatterMult`/`Recoil` |
| **投射物** | `BP_NewMachineGunProjIwo_C` 等 | `BulletSpeed`、`PowerUp`、`PowerUpCombinationVal` |
| **HUD 与控件** | `WBP_Empty_C`、`BP_COOP_WidgetInGame_Iwo_C` | UMG 动态叠加层（`CanvasPanel` + `Border` + `VerticalBox` + `TextBlock`、`AddToViewport(999)`）、`WeaponHealth1`~`9`、`PowerUpSeconds`、`01LockVisibility`~`09LockVisibility` |

---

## 3. 功能需求（Functional Requirements）

### 3.1 v1.0 基线功能（已保留并优化）
1. **无限弹药 / 免装填（`NumPad 1`）**：自动补满整数弹药、清除装填标记、缩短 `ReloadDuration` 至 `0.05s`（关闭时恢复原值），显式避开 `BP_Type92HMG_C.AmmoIn`。
2. **武器无过热（`NumPad 2`）**：锁定 `Heat = 0.0` 并清除 `IsOverheated` / `OverHeat`。
3. **无限耐久 / 阵地无敌（`NumPad 3`）**：拦截 `ApplyDamage` / `ApplyPointDamage` 对玩家武器的伤害，并 100ms 轮询兜底回满 `W1~W9` 槽位。
4. **一键回满全部武器耐久（`NumPad 4`）**：结合 **6 张地图血量上限表**（`GameState` + `BP_GameInstanceBH_C` 的 `Iwo`/`Peleliu`/`Phill`/`Alaska`/`PearlHarbor`/`WakeIsland`），精准回满全部武器槽并同步 HUD。
5. **商店点数增加（`NumPad 5`）**：每次 `+5000`（`ProgPoints` / `TotalPoints`）。
6. **伤害倍率提升（`NumPad 6`）**：对敌方单位与玩家造成的范围爆炸伤害放大 `10.0x`。
7. **游戏变速（`NumPad 7`）** 与 **一键重置（`NumPad 8`）**：`1.0x -> 2.0x -> 4.0x -> 0.5x -> 1.0x`；`NumPad 8` 一键关闭全部持续开关、恢复 `ReloadDuration` / 射速 / 后坐力 / 狂潮人数与 `1.0x` 速度。
8. **炮击支援次数增加（`NumPad 0`）**：每次 `+5`，同步写入 `GameState.Artillery` 与 `GameInstance.ArtilleryCount`。
9. **不覆盖探针导出（`NumPad 9` / `bi_probe`）**：输出带地图短名与时间戳的 `docs/runtime_probe_<World>_<Time>.txt`，同时更新 `docs/runtime_probe_latest.txt`。

### 3.2 v2.0 新增游戏玩法功能
10. **射速倍率循环（`NumPad /`）**：
    - 在 `1.0x -> 2.0x -> 3.0x -> 5.0x -> 1.0x` 间循环调节当前武器射速（`RoundsPerSecond` / `FireRate`），切回 `1.0x` 时还原武器原始射速。
11. **零散布 & 无后坐力（`NumPad +`）**：
    - 开启后实时归零当前武器的 `ScatterValue`、`CurrentScatter`、`ScatterMult`、`Recoil` 与 `PlayerController.ScatterValue`、`ScatterIndex`，关闭时自动恢复原始 `ScatterMult`/`Recoil`。
12. **Power-Up 特效弹锁定 + 超高速弹道（`NumPad -`）**：
    - 锁定玩家激活 Power-Up 组合（`FirstPowerUp` / `SecondPowerUp` / `PowerUpCombinationValue`）并将 HUD 倒计时 `PowerUpSeconds` 维持在充足余量（`< 30` 时重置为 `99`）。
    - 在投射物 `BeginPlay` 时把玩家子弹/炮弹 `BulletSpeed` 提升至 `60000.0` 并确保生效特效标记，降低对高速俯冲战机的提前量需求。
13. **一键解锁本图全部 1~9 号武器槽（`NumPad .`）**：
    - 自动校准当前正在操控武器的锁定极性，解锁 `PlayerController.WeaponLockArray`、`GameState["Weapon Lock Array"]`、`WeaponAvailabilityArray`，同步隐藏 HUD 锁图标（`01LockVisibility`~`09LockVisibility`）并开放 `GameInstance` 中 `*Available` 标记。
14. **战场节奏三连控制（`Ctrl + NumPad 1 / 2 / 3`）**：
    - `Ctrl + NumPad 1` **空投补给箱**：安全校验后调用 `GameMode["Spawn Supply Box"]`。
    - `Ctrl + NumPad 2` **狂潮模式开关**：切换 `GameState["Target Concurrent Enemy Number"] = 75` 与 `GameInstance.MaxCount = 80`，关闭时恢复原值。
    - `Ctrl + NumPad 3` **快速清波**：当 `GameState.RemainingEnemies > 1` 时直接设为 `1`，击杀最后 1 个敌人即可正常触发过波结算与商店。

### 3.3 v2.0 双层中文交互 UX（核心痛点解决方案）
15. **外置原生 Windows WPF 悬浮中文控制面板（主方案）**
    - **启动入口**：[启动中文修改器面板.bat](启动中文修改器面板.bat)（调用 [scripts/overlay.ps1](scripts/overlay.ps1)，UTF-8 with BOM 编码）。
    - **界面特性**：无边框暗黑军事风格置顶小窗（`Topmost` 可切换）、支持拖拽移动、透明度滑块（`55%`~`100%`）、折叠/展开迷你条。
    - **双向实时同步**：通过轻量化文件 IPC（`UE4SS_Trainer/runtime/state.json` 与 `cmd.txt`）每 250ms 同步一次状态。面板顶部展示实时地图、当前武器、商店点数、炮击数与剩余敌数；每项功能同时标出**中文名称 + 对应小键盘快捷键 + 可点击开关/触发按钮**（既能直接鼠标点按操作，也能当作实时热键备忘单）。
16. **游戏内原生 HUD 提示面板 + 控制台指令（全屏兜底方案）**
    - **`NumPad *`**：开关游戏内左上角半透明 UMG 状态面板（基于 `/Game/BH/Widgets/WBP_Empty.WBP_Empty_C` 动态构建 `CanvasPanel` + `Border` + `VerticalBox` + `TextBlock`，通过 `AddToViewport(999)` 置顶显示，采用 `ESlateVisibility` `3` (`HitTestInvisible`) 点击穿透与 `1` (`Collapsed`) 隐藏，并自动复制已加载控件字体以确保清晰渲染）。
    - **`bi_help`**：在 UE4SS / 游戏控制台输出完整快捷键与当前开关状态表。

---

## 4. 权威快捷键总表（NumLock 需开启）

| 快捷键 | 功能名称 | 类型 | 说明 |
| :--- | :--- | :--- | :--- |
| `NumPad 1` | 无限弹药 / 免装填 | 开关 | 补满整数弹药 + `ReloadDuration = 0.05s` |
| `NumPad 2` | 武器无过热 | 开关 | `Heat = 0.0` + 清除过热状态 |
| `NumPad 3` | 无限耐久 / 阵地无敌 | 开关 | 伤害拦截归零 + 100ms 兜底回满 |
| `NumPad 4` | 一键回满全部武器 | 触发 | 适配 6 张地图满血表并刷新 HUD |
| `NumPad 5` | 商店点数 `+5000` | 触发 | 增加 `ProgPoints` / `TotalPoints` |
| `NumPad 6` | 伤害倍率 `10.0x` | 开关 | 放大敌方单体受击与玩家范围爆炸伤害 |
| `NumPad 7` | 游戏变速循环 | 循环 | `1.0x -> 2.0x -> 4.0x -> 0.5x -> 1.0x` |
| `NumPad 8` | 一键全重置 | 触发 | 关闭全部开关并还原原始属性与 `1.0x` |
| `NumPad 9` | 导出运行时探针 | 触发 | 生成不覆盖的带时间戳探针文件 |
| `NumPad 0` | 炮击支援 `+5` | 触发 | 同步增加 `Artillery` 与 `ArtilleryCount` |
| `NumPad /` | 射速倍率循环 | 循环 | `1.0x -> 2.0x -> 3.0x -> 5.0x -> 1.0x` |
| `NumPad +` | 零散布 & 无后坐力 | 开关 | 归零武器散布与后坐力 |
| `NumPad -` | 特效弹锁定 & 高弹速 | 开关 | 锁定 Power-Up + 弹速提至 `60000` |
| `NumPad .` | 解锁全部 1~9 号武器 | 触发 | 解锁当前关卡所有武器槽位 |
| `NumPad *` | 游戏内 HUD 小窗开关 | 开关 | 控制游戏左上角精简状态叠加层 |
| `Ctrl + NumPad 1` | 召唤空投补给箱 | 触发 | 调用 `GameMode["Spawn Supply Box"]` |
| `Ctrl + NumPad 2` | 狂潮模式（同屏大军） | 开关 | 提升同屏目标敌数至 `75` / 上限 `80` |
| `Ctrl + NumPad 3` | 快速清波 | 触发 | 将剩余敌人数设为 `1` 以便速通本波 |

---

## 5. 目录结构规划（v2.0）

```text
Beach Invasion 1945 - Pacific/
├── BeachInvasion1945P/              # [原版游戏目录] 仅部署时同步到 Binaries/Win64
├── Engine/                          # [原版引擎目录] 不做修改
└── UE4SS_Trainer/                   # [独立工作区]
    ├── PRD.md                       # 本需求文档 (v2.0)
    ├── 启动中文修改器面板.bat          # 一键启动 WPF 悬浮中文控制面板
    ├── docs/                        # 探针产物与字段映射 (fields_mapping.md 等)
    ├── runtime/                     # 轻量化 IPC 运行目录 (state.json / cmd.txt)
    ├── vendor/                      # 官方 RE-UE4SS v4.0.0 压缩包与模板
    ├── src/
    │   ├── config/                  # UE4SS-settings.ini 与 mods.txt
    │   └── BI1945Trainer/
    │       ├── enabled.txt
    │       └── Scripts/
    │           ├── config.lua       # 热键与参数配置
    │           └── main.lua         # 全功能 Lua 修改与 IPC 核心（纯 ASCII）
    └── scripts/
        ├── deploy.ps1               # 一键部署（支持游戏运行中热更新同步）
        ├── uninstall.ps1            # 一键清理恢复原版
        └── overlay.ps1              # 原生 WPF 中文悬浮控制面板 (UTF-8 BOM)
```
