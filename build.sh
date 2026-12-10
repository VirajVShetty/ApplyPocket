#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
export APPLYPOCKET_TEST_ROOT="${APPLYPOCKET_TEST_ROOT:-$HOME/.hermes/cache/scratch}"
mkdir -p "$APPLYPOCKET_TEST_ROOT"
SWIFT="${SWIFTC:-/usr/bin/swiftc}"
APP="$PWD/dist/Apply Pocket.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$PWD/.build"
"$SWIFT" -swift-version 5 -O -sdk "$(/usr/bin/xcrun --show-sdk-path)" -target arm64-apple-macosx13.0 Sources/*.swift Tests/FeatureIntegration.swift Tests/VaultIntegration.swift Tests/PasteIntegration.swift Tests/WheelTests.swift Tests/WheelIntegration.swift Tests/ModalSecurityIntegration.swift Tests/QuickCopyIntegration.swift Tests/BubbleMenuIntegration.swift Tests/FieldShortcutIntegration.swift Tests/DockIntegration.swift Tests/CompanyResearchIntegration.swift Tests/ResearchActionsIntegration.swift Tests/DirectCompanyLookupIntegration.swift Tests/CompanyLookupTransportTests.swift Tests/QuestionSummaryIntegration.swift Tests/SummaryActionsIntegration.swift Tests/QuestionSummaryAutomaticTests.swift -o "$APP/Contents/MacOS/ApplyPocket" -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework CryptoKit -framework Security -framework LocalAuthentication -framework WebKit -Xlinker -weak_framework -Xlinker FoundationModels
/usr/bin/plutil -create xml1 "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Clear dict' -c 'Add :CFBundleIdentifier string local.applypocket.app' -c 'Add :CFBundleName string Apply Pocket' -c 'Add :CFBundleDisplayName string Apply Pocket' -c 'Add :CFBundleExecutable string ApplyPocket' -c 'Add :CFBundlePackageType string APPL' -c 'Add :CFBundleShortVersionString string 1.5.2' -c 'Add :CFBundleVersion string 10' -c 'Add :LSMinimumSystemVersion string 13.0' -c 'Add :LSUIElement bool true' -c 'Add :NSHighResolutionCapable bool true' "$APP/Contents/Info.plist"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon' "$APP/Contents/Info.plist"
/usr/bin/codesign --force --deep --options runtime --sign - "$APP"
python3 Tests/icon_test.py
"$SWIFT" -swift-version 5 -parse-as-library Sources/PocketTheme.swift Tests/ThemeTests.swift -o .build/theme-tests -framework AppKit -framework SwiftUI
.build/theme-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/WheelGeometry.swift Tests/WheelGeometryTests.swift -o .build/wheel-geometry-tests
.build/wheel-geometry-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/Core.swift Sources/QuickReplies.swift Sources/QuickCopyModels.swift Tests/QuickCopyModelTests.swift -o .build/quick-copy-model-tests
.build/quick-copy-model-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/Core.swift Sources/QuickReplies.swift Sources/WheelModels.swift Sources/QuickCopyModels.swift Sources/FieldShortcutModels.swift Tests/FieldShortcutModelTests.swift -o .build/field-shortcut-model-tests -framework AppKit -framework Carbon
.build/field-shortcut-model-tests
"$SWIFT" -swift-version 5 Sources/Core.swift Tests/main.swift -o .build/core-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/CompanyResearchModels.swift Sources/CompanySourceLookup.swift Tests/CompanyResearchTests.swift -o .build/company-research-tests
.build/company-research-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/CompanyResearchModels.swift Sources/CompanySourceLookup.swift Tests/CompanySourceLookupTests.swift -o .build/company-source-tests
.build/company-source-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/QuestionSummaryModels.swift Tests/QuestionSummaryTests.swift -o .build/question-summary-tests
.build/question-summary-tests
.build/core-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/QuickReplies.swift Tests/QuickRepliesTests.swift -o .build/quick-tests
.build/quick-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/Core.swift Sources/Backup.swift Tests/BackupTests.swift -o .build/backup-tests
.build/backup-tests
"$SWIFT" -swift-version 5 -parse-as-library Sources/Core.swift Sources/Vault.swift Tests/VaultTests.swift -o .build/vault-tests -framework CryptoKit -framework Security -framework LocalAuthentication
.build/vault-tests
bash Tests/smoke.sh
/usr/bin/codesign --verify --deep --strict "$APP"
printf '\nBuilt and verified: %s\n' "$APP"
