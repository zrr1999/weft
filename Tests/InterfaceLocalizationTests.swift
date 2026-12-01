import Foundation

@main
struct InterfaceLocalizationTests {
    static func main() {
        let chinese = Locale.weftInterface.language.languageCode == .chinese
        precondition(chinese == (CommandLine.arguments.last == "zh-Hans"))
        let camera = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String
        precondition(camera == (chinese ? "你访问的网站可以请求使用摄像头。" : "Web sites you visit can ask to use the camera."))
        precondition(Bundle.main.localizedString(forKey: "missing.test.key", value: "English fallback", table: nil) == "English fallback")
        for count in [0, 1, 2, 21] {
            let title = String(localized: "Move \(count) spaces to their Arc profiles?")
            let english = count == 1 ? "Move 1 space to its Arc profile?" : "Move \(count) spaces to their Arc profiles?"
            precondition(title == (chinese ? "将 \(count) 个空间移至对应的 Arc 配置文件吗？" : english))
        }
        // The region supplies decimal separators even when the interface language is Chinese.
        precondition(Locale.weftInterface.region == Locale.Region("DE"))
        precondition(DownloadRow.progress(1_500_000, of: 2_000_000) == "1,5/2,0 MB")
        precondition(DownloadRow.bytes(1_500_000_000) == "1,5 GB")
        precondition(DownloadRow.bytes(1) == (chinese ? "1字节" : "1 byte"))
        let detail = DownloadRow.libraryDetail(kind: nil, whereFroms: ["https://example.test/video"])
        precondition(detail == (chinese ? "来自 example.test 的下载" : "Download from example.test"))
        precondition(MobileAppIcon.flutedGlass.alternateName == "AppIcon-FlutedGlass")
        precondition(MobileAppIcon.flutedGlass.previewName == "AppIcon-FlutedGlass-Preview")
        precondition(MobileAppIcon.original.label == (chinese ? "经典" : "Original"))
        let profile = BrowserProfile(id: UUID(), name: "Settings")
        precondition(profile.directoryName == "Profile \(profile.id.uuidString)")
        precondition(ProfileNames.name(of: profile.id, profiles: [profile], defaultProfileName: nil) == "Settings")
        let site = "https://settings.example:8080/path"
        let question = PermissionPrompt.question(origin: site, kinds: 1 | 2 | 8)
        precondition(question == (chinese ? "允许 settings.example:8080 访问你的摄像头、麦克风和显示通知吗？"
                                           : "Allow settings.example:8080 to access your camera, microphone and show notifications?"))
        precondition(BrowserLanguages.name("de") == (chinese ? "德语" : "German"))

        let hit = MobileBrowseForMe.Hit(title: "Sources <mine>", url: "https://example.test/English")
        let source = MobileBrowseForMe.Source(hit: hit, title: hit.title, text: "Website content")
        for count in 0...3 {
            let answer = MobileBrowseForMe.Answer(title: "Sources", points: [], sections: [])
            let html = MobileBrowseForMe.pageHTML(query: "Sources", answer: answer,
                sources: Array(repeating: source, count: count), searchURL: hit.url)
            let countLabel = chinese ? "已阅读 \(count) 个网页" : "Read \(count) web page\(count == 1 ? "" : "s")"
            precondition(html.contains(">\(countLabel)<") && html.contains("<h1>Sources</h1>"))
            if count > 0 {
                precondition(html.contains(chinese ? "<h2>来源</h2>" : "<h2>Sources</h2>"))
                precondition(html.contains("Sources &lt;mine&gt;") && html.contains(hit.url))
            }
        }
    }
}
