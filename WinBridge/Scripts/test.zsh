#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/TestModuleCache
typeset -a common
common=(Sources/{Models,LocalFiles,WindowsLaunchers,ApplicationManagement,Compatibility}.swift)
compile_test() {
    local output=$1
    shift
    xcrun swiftc -module-cache-path build/TestModuleCache -swift-version 5 -parse-as-library "$@" -o "$output"
}
if [[ ${1:-} == --runtime ]]; then
    contents="$PWD/build/WinBridge.app/Contents"
    runner=$(mktemp -d "$PWD/build/runtime-test.XXXXXX")
    bundle="$runner/RuntimeTests.app/Contents"
    mkdir -p "$bundle/MacOS"
    ln -s "$contents/Resources" "$bundle/Resources"
    ln -s "$contents/Frameworks" "$bundle/Frameworks"
    compile_test "$bundle/MacOS/RuntimeTests" "$common[@]" Tests/CompatibilityRuntimeTests.swift
    "$bundle/MacOS/RuntimeTests"
    exit
fi
for name in LocalFiles Library FactorioGraphics BedrockLauncher WindowsMachines WindowsLaunchers ApplicationManagement Compatibility; do
    case "$name" in
        LocalFiles|FactorioGraphics|BedrockLauncher|WindowsMachines) sources=(Sources/$name.swift) ;;
        Library) sources=(Sources/Models.swift) ;;
        *) sources=("$common[@]") ;;
    esac
    compile_test "build/${name}Tests" "$sources[@]" "Tests/${name}Tests.swift"
    "build/${name}Tests"
done
