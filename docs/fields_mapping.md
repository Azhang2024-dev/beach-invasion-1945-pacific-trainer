# Beach Invasion 1945 - Pacific 运行时字段映射文档（M2 + v2.0 扩展）

- **来源**：
  - 局内探针：`World /Game/InvasionBeach_Iwo_WaveMode.InvasionBeach_Iwo_WaveMode`
  - 主菜单与全局实例探针：`World /Game/NewWidgetTest.NewWidgetTest`（含 `BP_GameInstanceBH_C`）
  - 本地 GVAS 存档：`%LOCALAPPDATA%/BeachInvasion1945P/Saved/SaveGames/1.sav`、`2.sav`
- **UE 版本**：UE 4.27（`UE4SS v4.0.0` 注入与 `Ctrl+R` 热重载验证通过）

---

## 1. 核心类与关键属性/函数映射

### 1.1 全局游戏实例（GameInstance）
- **实测类**：`/Game/BH/BP_GameInstanceBH.BP_GameInstanceBH_C`（父类 `/Script/BeachInvasion1945P.BHGameInstance`）
- **全 6 张地图 1~9 号武器满血上限表（`FloatProperty`）**：
  - `W1_Health_Iwo` .. `W9_Health_Iwo`
  - `W1_Health_Peleliu` .. `W9_Health_Peleliu`
  - `W1_Health_Phill` .. `W9_Health_Phill`
  - `W1_Health_Alaska` .. `W9_Health_Alaska`
  - `W1_Health_PearlHarbor` .. `W9_Health_PearlHarbor`
  - `W1_Health_WakeIsland` .. `W9_Health_WakeIsland`
- **全局资源、武器解锁与刷怪规模字段**：
  - `TotalPoints`（`IntProperty`）：全局/渐进总点数
  - `ArtilleryCount`（`IntProperty`）：炮击支援次数（与 `GameState.Artillery` 同步）
  - `MaxCount`（`IntProperty`，默认 `40`）、`GoalCount`（`IntProperty`，默认 `50`）、`Wave`（`IntProperty`）
  - `Flak_01Available`、`MG08_01Available`、`Turret_01Available`、`MG42_02Available`、`Flak_02Available`、`MG08_02Available`、`MG42_03Available`、`Flak_03Available`、`Turret_02Available`（`BoolProperty`）

---

### 1.2 玩家控制器（PlayerController）
- **实测类**：`/Game/COOP/LatestMEthod/BP_COOP_PlayerController_Iwo.BP_COOP_PlayerController_Iwo_C`
- **关键属性**：
  - `Pawn`（`ObjectProperty`）：当前附身操控的武器/炮台实例
  - `CoopWidget`（`ObjectProperty`）：当前局内 HUD（如 `BP_COOP_WidgetInGame_Iwo_C`）
  - `ProgShopWidget`（`ObjectProperty`）：渐进商店 UI 实例（打开商店时有效）
  - `SaveGame`（`ObjectProperty`）：`BP_Save_C`
  - `As BP Game Instance BH`（`ObjectProperty`）：`BP_GameInstanceBH_C`
  - `ScatterValue`（`FloatProperty`）、`ScatterIndex`（`FloatProperty`）：玩家准星散布控制
  - `FirstPowerUp`（`ByteProperty`）、`SecondPowerUp`（`ByteProperty`）、`PowerUpCombinationValue`（`IntProperty`）：武器特效弹组合
  - `WeaponLockArray`（`ArrayProperty`）：武器解锁状态数组
  - `PossedRandomWeaponIndex`（`IntProperty`）：当前武器索引
- **关键函数**：
  - `UpdateSelectedWeaponHealth`、`SetPowerUp`、`Call SetPowerUp`、`Increase Artillery Count`

---

### 1.3 游戏状态与游戏模式（GameState & GameMode）
- **实测 GameState**：`/Game/COOP/LatestMEthod/BP_COOP_GameState_Iwo.BP_COOP_GameState_Iwo_C`
  - **1~9 号武器槽耐久（注意原版拼写差异）**：
    - 当前耐久（`FloatProperty`）：`W1 Health`、`W2 Health`、**`W3  Health`（双空格）**、`W4 Health`、**`w5 Health`（小写 `w`）**、`W6 Health`、`W7 Health`、`W8 Health`、`W9 Health`
    - 最大耐久（`FloatProperty`）：`W1MaxHealthIwo`..`W9MaxHealthIwo`、`W1MaxHealthPeleliu`..`W9MaxHealthPeleliu`（配合 `T_Iwo_F_Peleliu` 布尔值与 `GameInstance` 6 图满血表兜底）
    - HUD 镜像（`BP_COOP_WidgetInGame_Iwo_C`）：`WeaponHealth1`..`WeaponHealth9`、`PowerUpSeconds`（`IntProperty`）、`01LockVisibility`..`09LockVisibility`（`EnumProperty`，`2` = Collapsed）
  - **点数、炮击、解锁与波次节奏**：
    - `ProgPoints`（`IntProperty`）：渐进模式可用商店升级点数
    - `Artillery`（`IntProperty`）：炮击支援次数
    - `RemainingEnemies`（`IntProperty`）：当前波次剩余敌人数
    - `Target Concurrent Enemy Number`（`IntProperty`，默认 `38`）：同屏目标敌人数
    - `Weapon Lock Array`（`ArrayProperty`）、`WeaponAvailabilityArray`（`ArrayProperty`）、`P1WeaponIndex`（`IntProperty`）
- **实测 GameMode**：`/Game/COOP/LatestMEthod/BP_COOP_Gamemode_Iwo.BP_COOP_Gamemode_Iwo_C`
  - `Spawn Supply Box`：空投补给箱函数

---

### 1.4 武器与炮台 Pawn（Weapons / Turrets）
所有已探明可操控武器均继承 `/Game/COOP/LatestMEthod/BP_PlayerWeaponPawn.BP_PlayerWeaponPawn_C`：

| 武器蓝图类 | 弹药与装填字段 | 热量与过热字段 | 射速与散布/后坐力字段 | 注意事项 |
| :--- | :--- | :--- | :--- | :--- |
| `BP_Type92HMG_C` | 无整数弹药（仅过热） | `Heat` (`Float`), `IsOverheated` (`Bool`) | `RoundsPerSecond` (`6.0`), `ScatterValue` | **`AmmoIn` (`Float=0.0`) 非弹药数，禁止修改** |
| `BP_Type99_LMG_C` | `AmmoCount` (`Int=30`), `MagazineCapacity` (`Int=0`) | `Heat` (`Float`), `IsOverheated` (`Bool`) | `RoundsPerSecond` (`12.0`), `ScatterValue` | `MagazineCapacity` 为 `0`，需缓存历史正值 |
| `BP_SK_Type10_120mm_Cannon_C` | `ReloadRate` (`Float`) | 无 | `can fire` (`Bool`, 小写含空格) | 注意 `"can fire"` 命名差异 |
| `BP_COOP_TankTurret_C` | `CurrentAmmo` (`Int`), `MaxAmmo` (`Int=1`), `Reloading` (`Bool`), `ReloadDuration` (`Float=2.0`) | `OverHeat` (`Bool`) | `FireRate` (`600.0`), `CurrentScatter`, `ScatterMult`, `Recoil`, `CanFire`, `EnableFire`, `Damage` | `MaxAmmo=1`，不可写死成 `30` |
| `BP_Type96_C` | 无整数弹药 | `Heat` (`Float`), `OverHeat` (`Bool`) | `ScatterValue`, `EnableFire`, `Finish` | 通过 `Heat` + `OverHeat` 控制连射 |

---

### 1.5 投射物、敌方单位、HUD 与伤害管线
- **投射物**：`BP_NewMachineGunProjIwo_C`（`BulletSpeed` 默认 `25000.0`、`PowerUp`、`PowerUpCombinationVal`、`Damage`）
- **敌方基类与实体**：`BP_CharacterBase_C`、`BP_VehicleBase_C`、`BP_PlaneBase_C`、`BP_COOP_LandingCraftIwo_C`
- **HUD 与 UMG 叠加层**：程序化 UMG `UUserWidget`（基于 `/Game/BH/Widgets/WBP_Empty.WBP_Empty_C` + `CanvasPanel` + `Border` + `VerticalBox` + `TextBlock`，`AddToViewport(999)`，`ESlateVisibility` `3`=`HitTestInvisible` / `1`=`Collapsed`；注：游戏 `BP_HudBH_C` 未重写 `ReceiveDrawHUD`，因此不采用 `ReceiveDrawHUD` 钩子）
- **伤害管线**：`/Script/Engine.GameplayStatics:ApplyDamage`、`ApplyPointDamage`、`ApplyRadialDamage`、`ApplyRadialDamageWithFalloff`

---

## 2. v2.0 小键盘热键映射总表（需开启 NumLock）

| 热键 | 功能 | 类型 | 默认参数 / 说明 |
| :--- | :--- | :--- | :--- |
| `NumPad 1` | 无限弹药 / 免装填 | 开关 | 补满整数弹药、清除装填、`ReloadDuration = 0.05s` |
| `NumPad 2` | 武器无过热 | 开关 | 锁定 `Heat = 0.0`、`IsOverheated/OverHeat = false` |
| `NumPad 3` | 无限耐久 / 阵地无敌 | 开关 | 伤害拦截归零 + 100ms 兜底回满 |
| `NumPad 4` | 一键回满武器耐久 | 单次触发 | 按 6 图满血表回满 `1~9` 号武器槽并刷新 HUD |
| `NumPad 5` | 增加商店点数 | 单次触发 | 每次 `+5000` (`ProgPoints` / `TotalPoints`) |
| `NumPad 6` | 伤害倍率提升 | 开关 | 对敌方及玩家范围伤害放大 `10.0x` |
| `NumPad 7` | 游戏时间流速循环 | 循环切换 | `1.0x -> 2.0x -> 4.0x -> 0.5x -> 1.0x` |
| `NumPad 8` | 一键重置全部 | 单次触发 | 关闭全部持续开关、还原所有原始数值与 `1.0x` |
| `NumPad 9` | 导出运行时探针 | 单次触发 | 输出 `runtime_probe_<World>_<Time>.txt`（亦支持 `bi_probe`） |
| `NumPad 0` | 增加炮击支援次数 | 单次触发 | 每次 `+5`（同步 `Artillery` 与 `ArtilleryCount`） |
| `NumPad /` | 射速倍率循环 | 循环切换 | `1.0x -> 2.0x -> 3.0x -> 5.0x -> 1.0x` |
| `NumPad +` | 零散布 & 无后坐力 | 开关 | 归零武器散布与后坐力（关闭时恢复原值） |
| `NumPad -` | 特效弹锁定 & 高弹速 | 开关 | 锁定 Power-Up + 倒计时维持 + 弹速 `60000` |
| `NumPad .` | 解锁全部 1~9 号武器 | 单次触发 | 自校准解锁极性并开放全部武器槽位 |
| `NumPad *` | 游戏内 HUD 小窗开关 | 开关 | 开关游戏左上角状态叠加层（亦支持控制台 `bi_help`） |
| `Ctrl + NumPad 1` | 召唤空投补给箱 | 单次触发 | 调用 `GameMode["Spawn Supply Box"]` |
| `Ctrl + NumPad 2` | 狂潮模式（同屏大军） | 开关 | 同屏目标敌数设为 `75` / 上限 `80` |
| `Ctrl + NumPad 3` | 快速清波 | 单次触发 | 将 `RemainingEnemies` 设为 `1` |
