#!/bin/bash
# Production bounded quote scripts on a controlled DOM surface, and the Chromium bridge's isolated-world evaluation.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-ask-quotes.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
cat > "$TEST_DIR/Export.swift" <<'SWIFT'
import Foundation
@main enum Export {
    static func main() {
        let lease = UUID()
        print(AskOnPageQuoteDOM.lookup("fixture", url: "https://example.test/article", lease: lease))
        try! AskOnPageQuoteDOM.retire(lease).write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
    }
}
SWIFT
# Exercise the production implementation without launching Chromium.
python3 - "$TEST_DIR/QuoteEvaluation+Production.mm" <<'PYBRIDGE'
from pathlib import Path
import sys
source = Path("engine/chromium/weft/bridge.mm").read_text()
start = source.index("- (void)evaluateInIsolatedWorld:")
end = source.index("- (WeftSSLStatus*)sslStatus", start)
Path(sys.argv[1]).write_text(source[start:end])
PYBRIDGE
xcrun clang++ -std=c++17 -fobjc-arc -Wno-nullability-completeness -I "$TEST_DIR" \
  -framework Foundation Tests/AskOnPageEvaluationTests.mm -o "$TEST_DIR/ask-quote-evaluation-tests"
"$TEST_DIR/ask-quote-evaluation-tests"
C=Packages/WeftCore/Sources/WeftCore
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "$C/SpaceTheme.swift" "$C/AskOnPage.swift" "$C/AskOnPagePrompt.swift" "$C/AskOnPageContent.swift" \
  "$TEST_DIR/Export.swift" -o "$TEST_DIR/ask-quote-export"
"$TEST_DIR/ask-quote-export" "$TEST_DIR/ask-quote-retire.js" > "$TEST_DIR/ask-quote.js"
node Tests/AskOnPageQuoteDOMTests.js "$TEST_DIR/ask-quote.js" "$TEST_DIR/ask-quote-retire.js"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/ask-quote-evaluation-tests" "$TEST_DIR/ask-quote-export" "$WEFT_TEST_KEEP/"
