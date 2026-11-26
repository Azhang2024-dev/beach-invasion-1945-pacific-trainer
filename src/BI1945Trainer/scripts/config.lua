-- BI1945Trainer v2.0 配置文件（小键盘热键 + Ctrl+小键盘扩展热键）
-- 可用 Key 名称参考 ue4ss/Mods/Keybinds/Scripts/main.lua

local Config = {}

Config.Hotkeys = {
    AddArtillery      = Key.NUM_ZERO,   -- NumPad 0: 增加炮击支援次数 (+5)
    InfiniteAmmo      = Key.NUM_ONE,    -- NumPad 1: 无限弹药 / 免装填开关
    NoOverheat        = Key.NUM_TWO,    -- NumPad 2: 武器无过热开关
    GodMode           = Key.NUM_THREE,  -- NumPad 3: 无限耐久 / 阵地无敌开关
    HealFull          = Key.NUM_FOUR,   -- NumPad 4: 一键回满全部武器耐久
    AddShopPoints     = Key.NUM_FIVE,   -- NumPad 5: 增加商店点数 (+5000)
    DamageBoost       = Key.NUM_SIX,    -- NumPad 6: 伤害倍率开关 (10.0x)
    CycleTimeDilation = Key.NUM_SEVEN,  -- NumPad 7: 游戏变速循环 (1x -> 2x -> 4x -> 0.5x)
    ResetAll          = Key.NUM_EIGHT,  -- NumPad 8: 一键全部重置并恢复 1.0x
    ProbeAndDump      = Key.NUM_NINE,   -- NumPad 9: 导出运行时字段探针 (不覆盖)
    ToggleHud         = Key.MULTIPLY,   -- NumPad *: 游戏内 HUD 状态小窗开关
    CycleFireRate     = Key.DIVIDE,     -- NumPad /: 射速倍率循环 (1x -> 2x -> 3x -> 5x)
    NoRecoil          = Key.ADD,        -- NumPad +: 零散布 & 无后坐力开关
    PowerUpLock       = Key.SUBTRACT,   -- NumPad -: 特效弹锁定 & 高弹速开关
    UnlockWeapons     = Key.DECIMAL,    -- NumPad .: 一键解锁当前地图全部 1~9 号武器
}

Config.CtrlHotkeys = {
    SpawnSupplyBox  = Key.NUM_ONE,   -- Ctrl + NumPad 1: 召唤空投补给箱
    HordeMode       = Key.NUM_TWO,   -- Ctrl + NumPad 2: 狂潮模式开关 (提升同屏敌军数量)
    QuickFinishWave = Key.NUM_THREE, -- Ctrl + NumPad 3: 快速清波 (剩余敌数设为 1)
}

Config.Settings = {
    ArtilleryStep         = 5,
    ShopPointsStep        = 5000,
    DamageMultiplier      = 10.0,
    TimeScales            = { 1.0, 2.0, 4.0, 0.5 },
    FireRateScales        = { 1.0, 2.0, 3.0, 5.0 },
    BoostedBulletSpeed    = 60000.0,
    HordeConcurrentTarget = 75,
    HordeMaxCount         = 80,
    DefaultHudVisible     = true,
    LoopIntervalMs        = 100,
    StateSyncIntervalTicks = 10,
    DebugDamageHookLogs   = 5,
    ProbeOutputRelPath    = "../../../UE4SS_Trainer/docs/runtime_probe_latest.txt",
    ProbeFallbackPath     = "ue4ss/BI1945_runtime_probe_latest.txt",
}

return Config
