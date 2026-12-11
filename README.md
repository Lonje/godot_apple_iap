# Godot Apple In-App Purchase

In-app purchases with StoreKit 2 for Godot 4 games on **iOS, macOS, visionOS and tvOS**, and on watchOS through a
Godot port with the same interface: one engine singleton,
`IOSInAppPurchase`, with the same `request()` method and `response` signal on every platform, so one script sells
the same products everywhere (for example an app with one App Store Connect record and universal purchases).

This is a fork of [hrk4649/godot_ios_plugin_iap](https://github.com/hrk4649/godot_ios_plugin_iap), the iOS plugin,
whose Swift code it shares. The macOS, visionOS and tvOS builds live here because the original stays iOS-only
([#24](https://github.com/hrk4649/godot_ios_plugin_iap/pull/24),
[#25](https://github.com/hrk4649/godot_ios_plugin_iap/pull/25)). Fixes that concern iOS go upstream as well
([#26](https://github.com/hrk4649/godot_ios_plugin_iap/pull/26): StoreKit answers lost once Godot freed another
instance of the class; fixed here).

| Platform | Form | Where Godot looks | Build |
|---|---|---|---|
| iOS | Apple embedded plugin (`.gdip` + xcframework) | `res://ios/plugins/` | `script/build.sh -b` |
| visionOS | Apple embedded plugin (`.gdip` + xcframework) | `res://visionos/plugins/` | `script/build.sh -v` |
| macOS 12+ | GDExtension (universal dylib) | `res://addons/ios_in_app_purchase_macos/` | `macos/build.sh` |
| tvOS | Apple embedded plugin (`.gdip` + xcframework), needs a Godot build with tvOS | `res://tvos/plugins/` | `script/build_tvos.sh <godot tree>` |
| watchOS | built into a Godot watchOS port (singleton `WatchInAppPurchase`) | none | none |

## Contents

- [Features](#features)
- [Usage](#usage)
- [Requests and responses](#requests-and-responses)
- [iOS](#ios)
- [visionOS](#visionos)
- [macOS](#macos)
- [tvOS (Apple TV)](#tvos-apple-tv)
- [watchOS (Apple Watch)](#watchos-apple-watch)
- [Testing purchases](#testing-purchases)
- [Bug reports](#bug-reports)
- [Acknowledgements](#acknowledgements)
- [License](#license)

## Features

- Product list, purchase, current entitlements, transaction history, restore (`AppStore.sync()`)
- Purchases made outside the app (`Transaction.updates`) reported as purchase responses
- Optional manual finishing of transactions (`setAutoFinish`, `finishTransaction`), the order Apple recommends
- The same singleton and requests on iOS, macOS, visionOS and tvOS (and the same requests on watchOS)

## Usage

```gdscript
var store

func _ready() -> void:
	if not Engine.has_singleton("IOSInAppPurchase"):
		return  # not an Apple platform, or the plugin is not enabled in the export preset
	store = Engine.get_singleton("IOSInAppPurchase")
	# Connect before any request, so no response is missed.
	store.response.connect(_on_response)
	store.request("startUpdateTask", {})
	store.request("products", {"productIDs": ["com.example.full_version"]})
	store.request("transactionCurrentEntitlements", {})

func buy() -> void:
	store.request("purchase", {"productID": "com.example.full_version"})

func _on_response(response_name: String, data: Dictionary) -> void:
	match response_name:
		"products":
			print(data.get("products", []))
		"purchase":
			if data["result"] == "success":
				print("bought ", data["productID"])
		"transactionCurrentEntitlements":
			for t in data.get("transactions", []):
				print("owned ", t["productID"])
```

`request()` returns 0 when the request was accepted and 1 when it failed.
Every answer comes as the `response` signal. On iOS and visionOS it may arrive on a StoreKit thread (use
`call_deferred` for scene changes, as the sample does); on macOS it is already deferred to the main thread.

A full example is the sample project, [`iap-sample-project/main.gd`](iap-sample-project/main.gd).

## Requests and responses

This plugin singleton's ```request``` method calls the methods implemented in StoreKit.
```request``` takes two arguments, a name of request and a Dictionary that contains key and values used in the request. 
```request``` method returns 0 if the request is succeeded or 1 if failed. 

All response from the plugin singleton is returned as a signal named ```response```. 
It is recommended that connecting to ```response``` signal before calling ```request``` method not to miss the responses.

This is a list of requests.
The list shows what each request does and what information is returned in response.

- `startUpdateTask`
    - starts a task to receive callbacks from [Transaction.updates](https://developer.apple.com/documentation/storekit/transaction/updates)
    - returns purchase response when purchasing is done outside of the app
- `products`
	- gets a list of products.
	- requires "productIDs" which value is an array of product id registered in app store or StoreKit configuration
	- returns the result of [Product.products()](https://developer.apple.com/documentation/storekit/product/products(for:))
- `purchase`
	- purchases an item specified by its product id
	- requires "productID"
	- returns the result of [Product.purchase()](https://developer.apple.com/documentation/storekit/product/purchase(options:))
	- the result includes [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo)
- `purchasedProducts`
	- gets a list of products the user purchased
	- no argument required
	- returns a list of products the user purchased. a product with revocationDate is not included in the list
- `transactionCurrentEntitlements`
	- returns a result of [Transaction.currentEntitlements](https://developer.apple.com/documentation/storekit/transaction/currententitlements)
	- no argument required
	- Verified purchased items include [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo)
- `transactionAll`
	- returns a result of [Transaction.all](https://developer.apple.com/documentation/storekit/transaction/all)
	- no argument required
	- Verified purchased items include [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo)
- `proceedUnfinishedTransactions`
	- proceeds unfinished transactions
	- no argument required
	- returns results as purchase response
- `appStoreSync`
	- call [AppStore.sync()](https://developer.apple.com/documentation/storekit/appstore/sync()) to restore transaction information ```when a user suspects the app isn’t showing all the transactions.```
	- Calling this method causes that Apple ID Login popup shows
	- no argument required
- `setAutoFinish`
	- requires "autoFinish" (bool). The default is true, which keeps the existing behaviour: verified transactions are finished before they are reported
	- with false, verified transactions are reported unfinished, and the app calls `finishTransaction` after it has delivered the content. This is the order Apple recommends for [Transaction.finish()](https://developer.apple.com/documentation/storekit/transaction/finish()): if the app quits in between, the transaction comes back from `proceedUnfinishedTransactions` or `startUpdateTask` instead of being lost
	- call it before `startUpdateTask` and `proceedUnfinishedTransactions`
	- every purchase response now includes "transactionID"
- `finishTransaction`
	- requires "transactionID" (String), from a purchase response
	- finishes that transaction. One reported before the app last quit is looked up in [Transaction.unfinished](https://developer.apple.com/documentation/storekit/transaction/unfinished)
	- returns a `finishTransaction` response with "result" "success", or "error" if no such unfinished transaction exists
	- because an unfinished transaction is delivered again after a relaunch, record delivered transaction IDs so the same purchase is not delivered twice

## iOS

If you export to an iOS device for the first time, export without the plugin first and run the project from Xcode, to
make sure the export itself works ([Exporting for iOS](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html)).

### Install

Build the plugin (below), then copy it into your project:

```bash
% cd godot_ios_plugin_iap
% ./copy_plugin.sh ../your_godot_project
```

In the iOS export preset set the Bundle Identifier and turn on `Ios In App Purchase` under `Plugins` (image).
The exported project may fail to start in the Simulator; use a device.

![export preset](asset/install_02.png)

The original iOS-only plugin is also in the Godot Asset Library ("Godot iOS plugin for In-App purchase"); it does not
have the fixes made here yet.

### Build

Needs Xcode (iOS deployment target 15), scons and Python. Godot's headers come from the engine's source of the version
you export with:

```bash
% cd godot_ios_plugin_iap
% script/build.sh -g            # clean the godot directory
% script/build.sh -G 4.8        # download the Godot source
% script/build.sh -Ht 600       # generate the headers (waits up to 600 s)
% script/build.sh -b            # build bin/framework/ios-in-app-purchase.{release,debug}.xcframework
```

`script/build.sh -iG 4.8 -Hb` does the same in one call.

## visionOS

Godot's visionOS export reads Apple embedded plugins from `res://visionos/plugins/`, the way the iOS export reads
`res://ios/plugins/`. The same Swift and Objective-C++ sources build for visionOS (device and simulator); the one
difference is the purchase itself: visionOS has no `Product.purchase(options:)`, so the plugin calls
`purchase(confirmIn:)` with the app's active window scene.

```bash
% cd godot_ios_plugin_iap
# Godot headers as for iOS (script/build.sh -G 4.8 -H), then:
% script/build.sh -v
```

`-v` writes `bin/framework/visionos/ios-in-app-purchase.{release,debug}.xcframework` (slices `xros-arm64` and
`xros-arm64-simulator`). Copy them with `ios-in-app-purchase.gdip` into your project's
`visionos/plugins/ios-in-app-purchase/` and turn on `Ios In App Purchase` under `Plugins` in the visionOS export preset.
The singleton and the requests are the same as on iOS.

## macOS

StoreKit 2 is the same on macOS (12 and later), so the plugin's Swift code (`godot_plugin/SwiftClass.swift`) also
runs in a macOS game. Godot loads no iOS-style plugin on macOS; there the plugin is a GDExtension in `macos/`, built
with [godot-cpp](https://github.com/godotengine/godot-cpp) from the same Swift file. It registers the same engine
singleton, `IOSInAppPurchase`, with the same `request` method and `response` signal, so one script serves both
platforms, for example an app sold on iOS and macOS with one App Store Connect record and universal purchases:

```gdscript
if OS.get_name() in ["iOS", "macOS"] and Engine.has_singleton("IOSInAppPurchase"):
    var store = Engine.get_singleton("IOSInAppPurchase")
    store.response.connect(_on_response)
    store.request("products", {"productIDs": ["com.example.full_version"]})
```

On macOS the `response` signal is emitted on the main thread (deferred to the end of the frame): StoreKit answers
on its own threads.

### Build

Needs Xcode and scons (godot-cpp is fetched once, tag `godot-4.5-stable`, so the extension works in Godot 4.5 and
later):

```bash
% macos/build.sh
```

It writes a universal (arm64 and x86_64) `macos/addon/ios_in_app_purchase_macos/bin/libios_in_app_purchase.macos.dylib`
for macOS 12 and later. Copy `macos/addon/ios_in_app_purchase_macos` into your project's `addons/`. Exclude that
folder (`addons/ios_in_app_purchase_macos/*`) from the export presets of other platforms, or they warn that the
extension has no library for them.

## tvOS (Apple TV)

StoreKit 2 is the same on tvOS, and so is the plugin: `script/build_tvos.sh` compiles the iOS plugin's sources with
the `appletvos` and `appletvsimulator` SDKs. Godot itself has no tvOS platform yet (the port is proposed in
[godotengine/godot#118332](https://github.com/godotengine/godot/pull/118332)), so you export with a Godot build that
has it, and the plugin must be built against that very source tree: it is linked statically into its export
templates, and the engine's defines (`THREADS_ENABLED` and others) change the layout of its classes.

```bash
# In the Godot tree with platform/tvos: build its tvOS templates first (scons platform=tvos ...),
# so the generated headers exist. Then:
% cd godot_ios_plugin_iap
% script/build_tvos.sh /path/to/godot
```

It writes `bin/tvos/ios-in-app-purchase.{release,debug}.xcframework` (slices `tvos-arm64` and
`tvos-arm64-simulator`, tvOS 26 and later; `MIN_TVOS=<version>` changes that). Copy them with
`ios-in-app-purchase.gdip` into your project's `tvos/plugins/ios-in-app-purchase/` and turn the plugin on in the tvOS
export preset. The singleton and the requests are the same as on iOS. Checked on an Apple TV 4K (3rd generation):
the products load from the App Store.

## watchOS (Apple Watch)

Godot has no watchOS platform and no plugins can be loaded there, so this repository has no watchOS build. A Godot
watchOS port ([theromis/godot, branch `watchos`](https://github.com/theromis/godot/tree/watchos)) has the same StoreKit
2 code built into the engine (`platform/watchos/store_watchos.swift`) as the singleton `WatchInAppPurchase`, with the
same `request(name, data)` method and `response(name, data)` signal. It answers `products`, `purchase`,
`purchasedProducts`, `appStoreSync` and `startUpdateTask` as described above, so a script only picks the singleton's
name:

```gdscript
for name in ["IOSInAppPurchase", "WatchInAppPurchase"]:
	if Engine.has_singleton(name):
		store = Engine.get_singleton(name)
		break
```

A watch app that ships inside an iOS app shares the iOS app's purchases (the same App Store Connect record), so a
purchase made on the iPhone shows on the watch through `purchasedProducts` or `startUpdateTask`.

## Testing purchases

Purchases reach the App Store sandbox only from an app signed with the bundle ID of an App Store Connect record whose
in-app purchases are set up (or with a StoreKit configuration file in Xcode).

- iOS, visionOS and tvOS: run the build from Xcode on a device (or the visionOS or tvOS simulator) and sign in to a sandbox Apple
  Account when the purchase asks, or in Settings, Developer.
- macOS: sign the exported app for development (Apple Development), sign in to a sandbox Apple Account in System
  Settings, App Store, Sandbox Account (or when the purchase asks), then run it.

## Bug reports

Report problems in this repository's [issues](https://github.com/Lonje/godot_apple_iap/issues). A problem that is
also in the original iOS plugin is welcome in its [issues](https://github.com/hrk4649/godot_ios_plugin_iap/issues)
too.

## Acknowledgements

Thank you [hrk4649](https://github.com/hrk4649) for the original iOS plugin, and
[DrMoriarty](https://github.com/DrMoriarty) and [cengiz-pz](https://github.com/cengiz-pz), whose works it is built on:

- Godot iOS Plugin template https://github.com/DrMoriarty/godot_ios_plugin_template
- In-app Review Plugin https://github.com/cengiz-pz/godot-ios-inapp-review-plugin (license in
  `godot_ios_plugin_iap/script/LICENSE`)

## License

```
MIT License

Copyright (c) 2025-2026 Hiroki Taira
Copyright (c) 2026 Lonje (macOS and visionOS builds)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
