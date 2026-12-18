import AppKit
import WeftCEF

#if !arch(arm64)
#error("weft for macOS requires Apple silicon.")
#endif

if CommandLine.arguments.dropFirst().first == ChromiumFilterLists.origin { ChromiumFilterLists.watch() }
// Chromium's DevTools pipe (extension buttons' popups) can only use descriptors 3 and 4: hold them before AppKit
// or anything else opens a file, and let go just before Chromium starts (#752).
let pipeDescriptorsAtLaunch = DevToolsPipeDescriptors.reserve()

// A staged update run once before it is installed, so macOS has checked the new bundle by the
// time the user starts it (UpdatePrewarm). Nothing else of Weft runs.
if ProcessInfo.processInfo.environment[UpdatePrewarm.environmentKey] == "1" { exit(0) }

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--mcp" {
    MCPConnection.bridge(path: CommandLine.arguments[2])
}

MainActor.assumeIsolated {
    // Start-up phases count from here, before AppDelegate decodes the data folder's files.
    Perf.launch()
    // Order matters: the CefAppProtocol NSApplication must exist before Chromium
    // initializes, and Chromium must be initialized before any browser is made.
    let app = WeftApplication.shared
    // Check before constructing the store or writing any startup files.
    if AppPaths.sharesCraProfile {
        AppDialog(title: String(localized: "Weft and Cra need separate data folders"),
                  message: String(localized: "The Weft data folder points to Cra. Choose a separate folder for Weft, then import from Cra in Settings.")).runModal()
        exit(1)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    Perf.phase("storeLoaded")

    // The newest copy of Weft runs: an older install opens a newer one, and an older
    // Weft holding the profile quits rather than receiving this launch (NewestCopy).
    NewestCopy.openNewerInstalledCopy()
    NewestCopy.replaceOlderRunningCopy()

    // The icon picked in Settings, before the Dock first shows the running app.
    AppIconManager.shared.applyAtLaunch()

    // Passwords and cookies staged by the import go into the profile while no
    // Chromium has it open: before initializing, and only when no other Weft runs.
    // The run loop has not started, so the list can still hold a Weft that just quit.
    let me = ProcessInfo.processInfo.processIdentifier
    // No other Weft runs at all: the performance recorder is shared across data folders.
    let noOtherWeft = !NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0.processIdentifier != me && kill($0.processIdentifier, 0) == 0 })
    // No other Weft has this data folder open (Chromium's profile lock in it): another Weft with a folder of its own,
    // such as a test copy while the installed Weft runs, leaves it to this one (DataFolderOwner, #299).
    let lockTarget = try? FileManager.default.destinationOfSymbolicLink(atPath: AppPaths.chromiumCache.appendingPathComponent("SingletonLock").path)
    var hostBytes = [CChar](repeating: 0, count: 256)
    let host = gethostname(&hostBytes, hostBytes.count) == 0 ? String(cString: hostBytes) : ""
    let profileIsFree = DataFolderOwner.isFree(lockTarget: lockTarget, host: host, me: me) { kill($0, 0) == 0 }
    WeftLog.startSession(owner: profileIsFree)
    // Never open a partially upgraded profile with another key.
    guard SafeStorage.prepare(profileIsFree: profileIsFree) else {
        AppDialog(title: String(localized: "Weft could not unlock this profile"),
                  message: String(localized: "Quit other copies of Weft, unlock your login keychain, and try again. Allow access to the previous key if macOS asks during the upgrade.")).runModal()
        exit(1)
    }
    if profileIsFree {
        let profile = AppPaths.chromiumCache.appendingPathComponent("Default", isDirectory: true)
        ArcProfileImport.applyPending(in: AppPaths.file(ArcProfileImport.inboxName), to: AppPaths.chromiumCache)
        if CredentialImport.hasPending { CredentialImport.applyPending(root: AppPaths.chromiumCache) }
        CredentialImport.repairImportedCookies(profileDir: profile)
        // WebKit's data for a deleted profile goes with its Chromium folder (PageEngines).
        ProfileCleanup.removed = { name in MainActor.assumeIsolated { WebKitStores.removeProfile(folderName: name) } }
        ProfileCleanup.run()
    }

    NativeMessagingHosts.link(into: AppPaths.chromiumCache)

    let extensions = ExtensionStore.loadList(profileIsFree: profileIsFree)
    var paths = extensions.paths
    var scopes = extensions.profiles
    if profileIsFree {
        do {
            paths.append(try ChromiumFilterLists.install())
            scopes = scopes.map { $0 + ",*" }
        } catch { WeftLog.note("network filter setup failed: " + error.localizedDescription) }
    }
    WeftCEFRuntime.setExtensionPaths(paths, profiles: scopes)
    if let p = extensions.profiles { WeftLog.note("extension profiles: \(p)") }

    // Chromium's language follows macOS as in Chrome and Arc: it picks the voice for speech
    // without a lang (#167), Chromium's own pages and dialogs, and pages' default date format.
    let framework = EngineFramework.bundleURL
    let locale = ChromiumLocale.pick(available: framework.flatMap { Bundle(url: $0) }?.localizations ?? [],
                                     preferredLanguages: Locale.preferredLanguages)
    WeftLog.note("chromium locale: \(locale ?? "en-US (default)") for \(Locale.preferredLanguages.prefix(3).joined(separator: ","))")
    // Release the descriptors before Chromium creates the DevTools pipe.
    let freed = DevToolsPipeDescriptors.release()
    WeftLog.note(DevToolsPipeDescriptors.logLine(found: pipeDescriptorsAtLaunch, freed: freed))
    let started = WeftCEFRuntime.initialize(withCachePath: AppPaths.chromiumCache.path,
                                           userAgentProduct: "",
                                           logPath: AppPaths.log.path,
                                           locale: locale,
                                           useChromeStyle: false, // Retained in the prebuilt engine’s selector.
                                           useMockKeychain: !SafeStorage.usesKeychain)
    // Chromium didn't start: another Weft is running and got our command line (just activate it), or it failed.
    @MainActor func didNotStart() -> Never {
        if WeftCEFRuntime.anotherInstanceWasNotified() {
            NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.zrr1999.weft")
                .first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }?
                .activate()
            exit(0)
        }
        let alert = AppDialog(title: String(localized: "weft could not start Chromium"),
                              message: String(localized: "Chromium failed to initialize. See \(AppPaths.log.path)."))
        alert.runModal()
        exit(1)
    }
    if !started { didNotStart() }

    // Chromium calls this from runMessageLoop once startup is complete.
    var ready = false
    WeftCEFRuntime.whenReady {
        ready = true
        ChromiumFilterLists.finishStartupProfileInstall()
        ChromiumBluetoothCache.install()
        ChromiumDockTile.install()
        ChromiumHistorySwipe.install()
        ChromiumQuitCancel.install { delegate.quitWasCancelled() }

        // Only now: the "another Weft is running" and failed-start exits above leave no session marker.
        Perf.phase("chromiumStarted")
        let info = Bundle.main.infoDictionary
        PerfRecorder.configure(owner: profileIsFree && noOtherWeft,
                               recording: PerfSessionRules.recording(setting: delegate.store.settings.perfRecording,
                                                                     environment: ProcessInfo.processInfo.environment),
                               config: .init(folder: AppPaths.file("Perf"), chromiumFolder: AppPaths.chromiumCache),
                               weftVersion: "\(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "?"))",
                               chromiumVersion: WeftCEFRuntime.chromiumVersion(), onboarding: delegate.needsOnboarding)

        // Belt and braces: Chromium's run loop drives NSApplication and should call
        // applicationDidFinishLaunching, but bootstrapping is idempotent either way.
        DispatchQueue.main.async { delegate.bootstrapIfNeeded() }
        HitchMonitor.startIfRequested()
    }
    // Chrome's own window occlusion checker leaves pages white on macOS 27 (#848, ChromiumStartFeatures).
    let productVersion: String = {
        var size = 0
        guard sysctlbyname("kern.osproductversion", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osproductversion", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(cString: bytes)
    }()
    let macOS = ChromiumStartFeatures.macOSMajor(environment: ProcessInfo.processInfo.environment,
                                                 actual: ChromiumStartFeatures.major(productVersion: productVersion)
                                                     ?? ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    WeftCEFRuntime.setEnabledFeatures(ChromiumStartFeatures.enabled(macOSMajor: macOS))
    WeftCEFRuntime.runMessageLoop()
    if !ready { didNotStart() }
    PerfRecorder.quit()
    // A log that ends without this line ended in a crash or a forced quit.
    WeftLog.note("Weft quits")
    WeftLog.flush()
    delegate.applicationWillShutdown()
    WeftCEFRuntime.shutdown()
}
