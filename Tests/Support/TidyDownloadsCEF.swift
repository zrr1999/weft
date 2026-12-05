// CEF boundaries needed by production download history/destination code; no Chromium runs.
public enum WeftDownloadControl: Int { case pause, resume, cancel }
public enum WeftCEFRuntime {
    public typealias DestinationHandler = (String?, String, @escaping (String?) -> Void) -> Void
    public private(set) static var downloadDestinationHandler: DestinationHandler?
    public static func setDownloadDestinationHandler(_ handler: @escaping DestinationHandler) { downloadDestinationHandler = handler }
    public static func controlDownload(_ id: UInt32, action: WeftDownloadControl) -> Bool { false }
}
