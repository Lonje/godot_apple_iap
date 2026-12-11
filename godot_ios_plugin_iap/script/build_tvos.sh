#!/bin/bash
# Builds the plugin for tvOS: the same StoreKit 2 code as the iOS plugin (godot_plugin/), compiled with the appletvos
# and appletvsimulator SDKs into ios-in-app-purchase.{debug,release}.xcframework under bin/tvos/.
#
#   script/build_tvos.sh <godot source tree>
#
# The plugin is linked statically into the engine, so build it against the headers of the very Godot tree that
# built the tvOS export templates (run scons for platform=tvos there first, so its generated headers exist).
# Copy bin/tvos/*.xcframework and ios-in-app-purchase.gdip into your project's tvos/plugins/ios-in-app-purchase/.
#
# It compiles the sources directly, as macos/build.sh does: the Xcode project only lists iOS platforms, and
# xcodebuild picks a run destination before it applies SDK overrides.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
GODOT_DIR="$(cd "${1:?usage: build_tvos.sh <godot source tree>}" && pwd)"
MIN_TVOS="${MIN_TVOS:-26.0}"
SRC="$HERE/godot_plugin"
OUT=ios-in-app-purchase
CLASS=IOSInAppPurchase
WORK="$HERE/bin/tvos/obj"
FRAMEWORKDIR="$HERE/bin/tvos"

if [[ ! -f "$GODOT_DIR/platform/tvos/detect.py" ]]; then
	echo "error: $GODOT_DIR has no tvOS platform" >&2
	exit 1
fi

rm -rf "$WORK" "$FRAMEWORKDIR/$OUT.release.xcframework" "$FRAMEWORKDIR/$OUT.debug.xcframework"

build_slice() { # <config: release|debug> <sdk> <target triple suffix>
	local config=$1 sdk=$2 suffix=$3
	local dir="$WORK/$config-$sdk" sdk_path target defines opt
	sdk_path="$(xcrun --sdk "$sdk" --show-sdk-path)"
	target="arm64-apple-tvos$MIN_TVOS$suffix"
	mkdir -p "$dir"
	# The engine's own defines: some change class layouts (THREADS_ENABLED gives Object a real mutex), and the plugin's
	# objects must match the engine it is linked into. The simulator templates are built without Metal.
	defines=(-DTHREADS_ENABLED -DCOREAUDIO_ENABLED -DMINIZIP_ENABLED -DBROTLI_ENABLED -DOVERRIDE_ENABLED -DGLES3_ENABLED)
	if [[ $sdk == appletvos ]]; then
		defines+=(-DMETAL_ENABLED -DRD_ENABLED -DMOBILE_RD_ENABLED -DFORWARD_RD_ENABLED)
	fi
	if [[ $config == debug ]]; then
		defines+=(-DDEBUG_ENABLED)
		opt=-Onone
	else
		defines+=(-DNDEBUG)
		opt=-O
	fi
	xcrun swiftc -sdk "$sdk_path" -target "$target" $opt -parse-as-library -module-name godot_plugin \
		-import-objc-header "$SRC/godot_plugin-Bridging-Header.h" \
		-emit-object -o "$dir/SwiftClass.o" \
		-emit-objc-header-path "$dir/godot_plugin-Swift.h" "$SRC/SwiftClass.swift"
	for src in godot_plugin godot_plugin_class; do
		xcrun clang++ -isysroot "$sdk_path" -target "$target" -std=gnu++17 -O2 -fno-exceptions -fobjc-arc -fmodules -fcxx-modules \
			"${defines[@]}" -DPluginClass=$CLASS -DTVOS_ENABLED -DAPPLE_EMBEDDED_ENABLED -DUNIX_ENABLED \
			-I"$GODOT_DIR" -I"$GODOT_DIR/platform/tvos" -I"$dir" \
			-c "$SRC/$src.mm" -o "$dir/$src.o"
	done
	libtool -static -o "$dir/$OUT.a" "$dir/SwiftClass.o" "$dir/godot_plugin.o" "$dir/godot_plugin_class.o"
}

for config in release debug; do
	build_slice $config appletvos ""
	build_slice $config appletvsimulator "-simulator"
	xcodebuild -create-xcframework \
		-library "$WORK/$config-appletvos/$OUT.a" \
		-library "$WORK/$config-appletvsimulator/$OUT.a" \
		-output "$FRAMEWORKDIR/$OUT.$config.xcframework"
done
echo "built $FRAMEWORKDIR/$OUT.{release,debug}.xcframework"
