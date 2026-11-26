# Beach Invasion 1945 - Pacific Local Trainer (RE-UE4SS + Lua)

基于 **RE-UE4SS v4.0.0 + Lua** 与 **原生 Windows WPF 中文悬浮控制面板** 的 *Beach Invasion 1945 - Pacific*（UE 4.27 Steam Win64 Shipping）单机本地修改器（v2.0）。

> **声明 / Scope**：
> - 仅限**单人本地游玩**使用，不包含联机/合作模式对抗修改逻辑。
> - **不修改**游戏原版 `.pak` 打包文件，卸载可一键还原纯净游戏目录。
> - **不涉及**任何付费 DLC 解锁或权限绕过标记。

---

## 核心特性（v2.0）

- **全热更新、无侵入部署**：通过 `dwmapi.dll` 代理加载 RE-UE4SS，支持游戏运行中热同步脚本并按 `Ctrl + R` 即时重载。
- **双层中文交互界面**（告别翻聊天记录查按键）：
  1. **外置 WPF 中文悬浮控制面板**（[启动中文修改器面板.bat](启动中文修改器面板.bat)）：暗黑军事风置顶半透明小窗，支持鼠标直接点按开关、拖拽移动、折叠迷你条与双向文件 IPC 实时同步（当前地图、武器、点数、炮击数、剩余敌数）。
  2. **游戏内程序化 UMG HUD 叠加层**（`NumPad *`）：基于 `WBP_Empty_C` 动态绘制在游戏左上角的点击穿透状态小窗，配合控制台指令 `bi_help`。
- **完整实战功能**：无限弹药/免装填、武器无过热、无限耐久/阵地无敌（`ApplyDamage` 拦截 + 100ms 槽位兜底）、全 6 图精准满血、商店点数、10x 伤害倍率、游戏变速、射速倍率、零散布无后坐力、Power-Up 特效弹锁定与高弹速、全 1~9 号武器解锁、炮击支援、召唤空投补给箱、狂潮模式、快速清波、非覆盖式运行时字段探针。

---

## 快速安装与使用

### 1. 目录准备
将本仓库放到游戏根目录下的 `UE4SS_Trainer/` 文件夹（与 `BeachInvasion1945P/`、`Engine/` 同级）：

```text
Beach Invasion 1945 - Pacific/
├── BeachInvasion1945P/
├── Engine/
└── UE4SS_Trainer/          <-- 本仓库目录
```

### 2. 放置 RE-UE4SS v4.0.0（仅首次）
由于上游二进制包较大（约 39 MB），本仓库不包含 `vendor/`。请从官方 Release 下载 **`zDEV-UE4SS_v4.0.0.zip`**：
- 下载地址：<https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0>
- 将压缩包内容解压到 `UE4SS_Trainer/vendor/ue4ss_template/`，确保存在：
  - `UE4SS_Trainer/vendor/ue4ss_template/dwmapi.dll`
  - `UE4SS_Trainer/vendor/ue4ss_template/ue4ss/UE4SS.dll`

### 3. 一键部署
在 `UE4SS_Trainer/` 目录下执行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\deploy.ps1
```

- 如游戏正在运行中，脚本会自动跳过被占用的核心 DLL，仅同步配置与 Lua 脚本，游戏内按 `Ctrl + R` 即可热重载生效（也可显式传 `-ModOnly`）。

### 4. 启动游玩
- 通过 Steam 启动游戏。
- 双击运行 [启动中文修改器面板.bat](启动中文修改器面板.bat) 打开悬浮中文控制面板，或直接在游戏内使用小键盘（需开启 `NumLock`）。

### 5. 一键卸载还原
```powershell
powershell -ExecutionPolicy Bypass -File scripts\uninstall.ps1
```
会移除注入到 `BeachInvasion1945P/Binaries/Win64/` 的 `dwmapi.dll`、`ue4ss/` 与 `UE4SS_SDK/`，游戏本体恢复原版状态。

---

## 快捷键总览（需开启 NumLock）

| 快捷键 | 功能 | 类型 | 说明 |
| :--- | :--- | :--- | :--- |
| `NumPad 1` | 无限弹药 / 免装填 | 开关 | 补满整数弹药 + `ReloadDuration = 0.05s` |
| `NumPad 2` | 武器无过热 | 开关 | 锁定 `Heat = 0.0` 并清除过热状态 |
| `NumPad 3` | 无限耐久 / 阵地无敌 | 开关 | 拦截伤害归零 + 100ms 轮询回满武器槽 |
| `NumPad 4` | 一键回满全部武器 | 触发 | 适配全 6 张地图满血表并刷新 HUD |
| `NumPad 5` | 商店点数 `+5000` | 触发 | 增加 `ProgPoints` / `TotalPoints` |
| `NumPad 6` | 伤害倍率 `10.0x` | 开关 | 放大敌方受击与玩家范围爆炸伤害 |
| `NumPad 7` | 游戏变速循环 | 循环 | `1.0x -> 2.0x -> 4.0x -> 0.5x -> 1.0x` |
| `NumPad 8` | 一键全重置 | 触发 | 关闭全部持续开关、还原原始属性与 `1.0x` |
| `NumPad 9` | 导出运行时探针 | 触发 | 输出带时间戳探针文件（亦支持 `bi_probe`） |
| `NumPad 0` | 炮击支援 `+5` | 触发 | 同步增加 `Artillery` 与 `ArtilleryCount` |
| `NumPad /` | 射速倍率循环 | 循环 | `1.0x -> 2.0x -> 3.0x -> 5.0x -> 1.0x` |
| `NumPad +` | 零散布 & 无后坐力 | 开关 | 归零武器散布与后坐力（关闭时还原） |
| `NumPad -` | 特效弹锁定 & 高弹速 | 开关 | 锁定 Power-Up + 弹速提至 `60000` |
| `NumPad .` | 解锁全部 1~9 号武器 | 触发 | 自校准解锁极性并开放本图所有武器槽 |
| `NumPad *` | 游戏内 HUD 小窗开关 | 开关 | 切换左上角 UMG 状态叠加层（亦支持 `bi_help`） |
| `Ctrl + NumPad 1` | 召唤空投补给箱 | 触发 | 调用 `GameMode["Spawn Supply Box"]` |
| `Ctrl + NumPad 2` | 狂潮模式（同屏大军） | 开关 | 提升同屏目标敌数至 `75` / 上限 `80` |
| `Ctrl + NumPad 3` | 快速清波 | 触发 | 将剩余敌人数设为 `1` 以便速通本波 |

---

## 目录结构

```text
UE4SS_Trainer/
├── README.md
├── PRD.md                           # 需求文档 (v2.0)
├── .gitignore
├── 启动中文修改器面板.bat              # 一键启动 WPF 中文悬浮面板
├── docs/
│   └── fields_mapping.md            # UE 4.27 实测反射字段与函数映射
├── scripts/
│   ├── deploy.ps1                   # 部署与热更新同步脚本
│   ├── uninstall.ps1                # 一键清理还原脚本
│   └── overlay.ps1                  # WPF 悬浮中文面板 (UTF-8 BOM)
└── src/
    ├── config/
    │   ├── UE4SS-settings.ini       # RE-UE4SS 配置（启用热重载）
    │   └── mods.txt                 # Mod 启用列表
    └── BI1945Trainer/
        ├── enabled.txt
        └── scripts/
            ├── config.lua           # 热键与倍率参数配置
            └── main.lua             # Lua 核心实现与 IPC（纯 ASCII）
```

---

## 详细设计文档
- [需求文档 (PRD.md)](PRD.md)
- [运行时反射字段映射 (docs/fields_mapping.md)](docs/fields_mapping.md)
