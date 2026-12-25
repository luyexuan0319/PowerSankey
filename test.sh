#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage="$(mktemp -d)"
trap 'for f in "$stage"/*; do [[ ! -f "$f" ]] || unlink "$f"; done; rmdir "$stage"' EXIT
cc -std=c11 -Wall -Wextra -Werror Tests/TelemetryMathTests.c -lm -o "$stage/telemetry"
"$stage/telemetry"
/usr/bin/python3 Tests/CheckCatalogs.py
/usr/bin/python3 Tests/CheckSymbols.py
clang=(/usr/bin/xcrun --sdk macosx clang)
"${clang[@]}" -fobjc-arc -Wall -Wextra -Werror -framework Foundation Tests/UpdateCheckerTests.m -o "$stage/updates"
"$stage/updates" "$stage/digest"
/usr/bin/xcrun --sdk macosx clang -DPF_TESTING=1 -fobjc-arc -Wall -Wextra -Werror -framework Foundation Sources/Localization.m Sources/PowerFlow.m Tests/PowerFlowTests.m -o "$stage/flow"
"$stage/flow" "$PWD/Resources"
/usr/bin/xcrun --sdk macosx swiftc -O -parse-as-library Sources/BalanceReadout.swift Sources/FlowStages.swift Sources/FlowGlassResponse.swift Tests/FlowEnvelopeTests.swift -o "$stage/glass-envelope"
"$stage/glass-envelope"
for name in Localization PowerFlow GlassPanel; do
  "${clang[@]}" -DPF_TESTING=1 -fobjc-arc -c "Sources/$name.m" -o "$stage/$name.o"
done
"${clang[@]}" -DPF_TESTING=1 -fobjc-arc -c Tests/FixedPowerLayoutTests.m -o "$stage/FixedPowerLayoutTests.o"
"${clang[@]}" -DPF_TESTING=1 -fobjc-arc -c Tests/OutputVisibilityTests.m -o "$stage/OutputVisibilityTests.o"
"${clang[@]}" -DPF_TESTING=1 -fobjc-arc -c Tests/LocalizationLayoutTests.m -o "$stage/LocalizationLayoutTests.o"
/usr/bin/xcrun --sdk macosx swiftc -O -swift-version 5 -parse-as-library -module-name LocalizedLayoutTests \
 Sources/BalanceReadout.swift Sources/FlowStages.swift Sources/FlowGlassResponse.swift Sources/LiquidBands.swift "$stage/"*.o \
 -framework AppKit -framework SwiftUI -framework CoreText -o "$stage/localized-layout"
"$stage/localized-layout" "$PWD/Resources"
"${clang[@]}" -fobjc-arc -Wall -Wextra -Werror -framework AppKit Sources/StatusGlyph.m Tests/StatusGlyphTests.m -o "$stage/status-glyph"
"$stage/status-glyph"
