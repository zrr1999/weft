// CEF boundaries needed by production download history/destination code; no Chromium runs.
public enum WeftDownloadControl: Int { case pause, resume, cancel }
public enum WeftCEFRuntime {
    public static func setDownloadDestinationHandler(_ handler: @escaping (String?, String, @escaping (String?) -> Void) -> Void) {}
    public static func controlDownload(_ id: UInt32, action: WeftDownloadControl) -> Bool { false }
}
