import AppKit
import SwiftUI

/// Settings' first tab ▸ Sync: iCloud keeps the sidebar, the settings, the shortcuts and the easels the
/// same on the user's Macs (SettingsSyncService); a folder a provider syncs is the other way.
/// Off, the card is one switch and "Use a folder instead…"; on, the state and Stop Syncing.
/// The same bundle backs Export… and Import… for people with one Mac.
struct SyncSection: View {
    @Environment(SettingsSyncService.self) private var sync
    @State private var importing: (URL, SyncBundleSummary)?
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .alert("Use the sidebar from your other Mac?", isPresented: Binding(get: { sync.pendingChoice != nil }, set: { _ in })) {
                Button("Use That Sidebar") { sync.useRemote() }
                Button("Replace It with This Mac’s") { sync.useLocal() }
                Button("Cancel", role: .cancel) { sync.disable() }
            } message: {
                if let found = sync.pendingChoice { Text(Self.describe(found) + String(localized: " Using it replaces this Mac’s sidebar, settings and shortcuts, and adds its easels without removing any of this Mac’s.")) }
            }
            .alert("Import these settings?", isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } })) {
                Button("Import") {
                    if let (url, _) = importing { sync.importBundle(from: url) { notice = $0 ?? String(localized: "Settings imported.") } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let (_, s) = importing { Text(Self.describe(s) + String(localized: " Importing replaces this Mac’s sidebar, settings and shortcuts, and adds its easels without removing any of this Mac’s.")) }
            }
    }

    @ViewBuilder private var content: some View {
        SettingsHeader(String(localized: "Sync"))
        SettingsFeatureCard {
            SettingsPlainRow(SettingsTab.syncSwitch,
                               detail: sync.iCloudAvailable
                                   ? String(localized: "Your spaces, pinned tabs, favorites, easels, settings and shortcuts stay the same on every Mac signed in to this iCloud account.")
                                   : iCloudUnavailableReason,
                               trailing: {
                Toggle(SettingsTab.syncSwitch, isOn: Binding(get: { sync.location == .iCloud }, set: { on in on ? enableICloud() : sync.disable() }))
                    .toggleStyle(.arcSwitch).labelsHidden()
                    .disabled(!sync.iCloudAvailable)
            }) {
                // macOS doesn't tell apps which Apple Account is signed in; System Settings shows it.
                Button("iCloud Settings…") { NSWorkspace.shared.open(Self.appleAccountSettings) }
            }
            if case .folder(let path)? = sync.location {
                SettingsCardDivider()
                SettingsCardRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sync folder").font(.system(size: 13))
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } trailing: {
                    Button("Stop Syncing") { sync.disable() }
                }
            } else if sync.location == nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Or sync through a folder in Dropbox, OneDrive or a similar service").font(.system(size: 13))
                } trailing: {
                    Button("Use a Folder…") { chooseFolder() }
                }
            }
            if sync.location != nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text(status).font(.system(size: 13)).foregroundStyle(sync.error == nil ? .secondary : Color.red)
                } trailing: {
                    if !sync.otherDevices.isEmpty {
                        Text(String(localized: "Also on ") + sync.otherDevices.joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            }
            SettingsCardDivider()
            SettingsCardRow {
                Text("Settings file").font(.system(size: 13))
            } trailing: {
                Button("Export…") { exportBundle() }
                    .disabled(sync.transferring)
                Button("Import…") { importBundle() }
                    .disabled(sync.transferring)
            }
        }
        SettingsFootnote(notice ?? String(localized: "Spaces, pinned tabs, favorites, folders, easels, settings and shortcuts sync. Logins, cookies, history and extensions stay on each Mac."))
    }

    static let appleAccountSettings = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!

    private var iCloudUnavailableReason: String {
        FileManager.default.ubiquityIdentityToken == nil
            ? String(localized: "Sign in to iCloud in System Settings to sync this way.")
            : String(localized: "This build of weft cannot use iCloud. The signed release can.")
    }

    private var status: String {
        if let error = sync.error { return error }
        if sync.awaitingDownload { return String(localized: "Waiting for iCloud to download your other Mac’s sidebar…") }
        if sync.pendingChoice != nil { return String(localized: "Waiting for your choice") }
        guard let date = sync.lastSync else { return String(localized: "Not synced yet") }
        return String(localized: "Synced ") + Self.relative.localizedString(for: date, relativeTo: Date())
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    private static func describe(_ s: SyncBundleSummary) -> String {
        let when = s.writtenAt.formatted(date: .abbreviated, time: .shortened)
        let spaces = s.spaces == 1 ? String(localized: "1 space") : String(localized: "\(s.spaces) spaces")
        let tabs = s.tabs == 1 ? String(localized: "1 tab") : String(localized: "\(s.tabs) tabs")
        return String(localized: "\(s.device) saved \(spaces) and \(tabs) on \(when).")
    }

    private func enableICloud() {
        notice = nil
        if case .failed(let reason) = sync.enableICloud() { notice = reason }
    }

    private func folderPanel(prompt: String, message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = message
        return panel
    }

    private func chooseFolder() {
        let panel = folderPanel(prompt: String(localized: "Sync Here"), message: String(localized: "Choose a folder your Macs share, in Dropbox, OneDrive or a similar service. weft keeps its files in a “Cra” folder inside it."))
        guard panel.runModal() == .OK, let url = panel.url else { return }
        notice = nil
        if case .failed(let reason) = sync.enable(folder: url) { notice = reason }
    }

    private func exportBundle() {
        let panel = folderPanel(prompt: String(localized: "Export"), message: String(localized: "Choose where to save a “Cra” folder with your sidebar, settings, shortcuts and easels."))
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.export(to: url) { notice = $0.map { String(localized: "Not exported: \($0)") } ?? String(localized: "Exported to \((url.path as NSString).abbreviatingWithTildeInPath)/Cra.") }
    }

    private func importBundle() {
        let panel = folderPanel(prompt: String(localized: "Import"), message: String(localized: "Choose the folder that holds the exported “Cra” folder, or that folder itself."))
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.summary(ofBundleIn: url) { summary in
            if let summary { importing = (url, summary) } else { notice = String(localized: "The folder holds no weft settings.") }
        }
    }
}
