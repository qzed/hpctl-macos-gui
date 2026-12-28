#!/bin/zsh
# Build the app, including the Rust library and its Swift bindings.
#
# Usage:
#   ./build.sh          build build/Headphones.app
#   ./build.sh test     run all tests
#
# Set HPCTL to the path of a local checkout of hpctl to use that instead of
# the commit given in ffi/Cargo.toml.

set -euo pipefail
cd "${0:A:h}"

command=${1:-build}
[[ $command == (build|test) ]] || { echo "usage: $0 [build|test]" >&2; exit 2 }

# Same as in Package.swift and Info.plist.
export MACOSX_DEPLOYMENT_TARGET=14.0

library=target/release/libheadphones_ffi.a
app=build/Headphones.app

# Swift marks the app as built with the SDK of the deployment target, for which
# macOS uses the design of that version. Set the actual SDK to get the current one.
swift_flags=(-Xlinker -platform_version -Xlinker macos
    -Xlinker $MACOSX_DEPLOYMENT_TARGET -Xlinker $(xcrun --sdk macosx --show-sdk-version))

cargo=(cargo --locked)
if [[ -n ${HPCTL:-} ]]; then
    # This also changes the lock file, so keep the original one.
    cargo=(cargo --config "patch.'https://github.com/qzed/hpctl'.headphones.path='${HPCTL:A}/libheadphones'")
    lock=$(mktemp)
    cp Cargo.lock $lock
    trap 'mv $lock Cargo.lock' EXIT
fi

$cargo build --release -p headphones-ffi

# Only replace files that have changed, as everything is built again otherwise.
generated=$(mktemp -d)
$cargo run --quiet --release -p bindgen -- --swift-sources --headers --modulemap \
    --module-name HeadphonesFFI --modulemap-filename module.modulemap $library $generated
mkdir -p Sources/HeadphonesCore Sources/HeadphonesFFI
rsync --checksum $generated/HeadphonesCore.swift Sources/HeadphonesCore/
rsync --checksum $generated/HeadphonesFFI.h $generated/module.modulemap Sources/HeadphonesFFI/
rm -r $generated

# Swift does not notice if only the library has changed.
for config in debug release; do
    for binary in .build/$config/HeadphonesApp(N) .build/$config/HeadphonesPackageTests.xctest(N); do
        [[ $library -nt $binary ]] && rm -r $binary
    done
done

if [[ $command == test ]]; then
    $cargo test --workspace
    swift test $swift_flags
    exit
fi

swift build --configuration release $swift_flags

rm -rf $app
mkdir -p $app/Contents/{MacOS,Resources}
cp Resources/Info.plist $app/Contents/
cp Resources/Compiled/* $app/Contents/Resources/
cp -R Resources/Drawings $app/Contents/Resources/
python3 licenses.py $cargo[2,-1] >$app/Contents/Resources/Licenses.txt
cp .build/release/HeadphonesApp $app/Contents/MacOS/
# Use the certificate created by certificate.sh, if there is one. Otherwise, only
# sign it for this build.
identity=${CODESIGN_IDENTITY:-$(security find-identity -p codesigning |
    awk '/"hpctl-macos-gui"/ && !found++ { print $2 }')}
codesign --force --sign "${identity:--}" $app

echo "Built $app"
