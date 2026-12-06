import WeftCore
import Testing

struct EngineVersionTests {
    @Test func namesTheChromiumVersion() {
        #expect(EngineVersion.label(chromium: "158.0.8127.37") == "Chromium 158.0.8127.37")
    }
}

struct WeftVersionTests {
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/461"))
    func theCopiedVersionNamesBuildAndEngine() {
        #expect(WeftVersion.line(short: "0.1.45", build: "202611161908", engine: "Chromium 158.0.8127.37")
            == "weft 0.1.45 (202611161908) · Chromium 158.0.8127.37")
    }

    @Test func aMissingBuildOrEngineLeavesItOut() {
        #expect(WeftVersion.line(short: "0.1.45", build: "", engine: "Chromium 158.0.8127.37") == "weft 0.1.45 · Chromium 158.0.8127.37")
        #expect(WeftVersion.line(short: "dev", build: "1", engine: "") == "weft dev (1)")
    }
}
