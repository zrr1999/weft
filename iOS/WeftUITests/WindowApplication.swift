import XCTest

final class WindowApplication: XCUIApplication {
    override func launch() {
        if !launchArguments.contains("-AppleLanguages") {
            launchArguments += ["-AppleLanguages", "(en)"]
        }
        super.launch()
    }

    // app.frame is reported portrait-swapped on the open iPhone Duo.
    override var frame: CGRect { windows.firstMatch.frame }

    override func coordinate(withNormalizedOffset offset: CGVector) -> XCUICoordinate {
        windows.firstMatch.coordinate(withNormalizedOffset: offset)
    }
}
