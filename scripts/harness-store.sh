# Sources shared by the store and command bar harnesses.
STORE_SOURCES=(
  Sources/Weft/Perf/Perf.swift
  Sources/Weft/Services/Import/*.swift
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift
  Sources/Weft/Services/SettingsSyncService.swift Sources/Weft/Services/BundleDirectory.swift
  Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift
  Sources/Weft/App/AppComposition.swift Sources/Weft/App/FeatureFlags.swift
  Tests/Support/ManualScheduler.swift
)
