# Swipe & Sketch

Swipe & Sketch is a source-available experimental iPad CAD app for designing 3D-printable parts with Apple Pencil. You sketch lines, rectangles, circles, arcs, slots, ellipses, polygons, and splines on a plane or a face, dimension them, and turn them into solids with extrude, revolve, loft, sweep, fillet, chamfer, shell, holes, threads, and boolean tools, or start from a template (Gridfinity, openGrid, electronics mounts and cases, enclosures) or an imported STEP, STL, or 3MF file or SVG drawing. Then you export 3MF or STL, or send the model straight to your slicer. Solids are built by the [Open CASCADE Technology](https://dev.opencascade.org) modeling kernel. An optional AI assistant, running on Apple Foundation Models or, with your own API key, Claude, can answer questions about a model and change it.

![A shaded solid in Swipe & Sketch](Docs/ShadedSolid.png)

There are no accounts. The app reaches the network only for the optional assistant (Apple's Private Cloud Compute, or Anthropic's, OpenAI's, or Google's API with your own API key) and the walkthroughs the help card plays from swipesketch.com.

## Status

- Version 1.0, experimental and in preparation for the App Store.
- Planned App Store pricing: free download, full 14-day trial, then a $19.99 USD one-time purchase to continue creating and editing. One complete product, with no subscription or separate feature tiers. Viewing, sharing, and full-quality export remain available after the trial. The source is available under the PolyForm Shield License. Optional assistant usage with Claude, OpenAI, or Gemini is billed separately by that company to your own API account.
- Bug reports are welcome. Support and fixes are provided as time allows; there is no guaranteed response time or fix schedule. Keep backups of important projects. Known data-loss defects block release; see [release policy](Docs/ReleasePolicy.md).
- iPad only, iPadOS 27 or later.
- **Apple Pencil is required.** The Pencil draws, selects, and drags geometry. Fingers move the view and press buttons. There is no finger-drawing mode.
- The assistant uses Apple's models (on-device or Private Cloud Compute, free, with Apple Intelligence), or your own API key from Anthropic (Claude), OpenAI, or Google (Gemini). The assistant's model menu has a "Which Model Should I Use?" guide. Modeling works offline; the help card's walkthroughs, Private Cloud Compute, and the API providers need a connection.
- **Claude (optional):** in Settings, paste an Anthropic API key and choose Claude Opus 5.5 · High. The key stays in the iPad's Keychain. When you send a request with Claude chosen, the request, the recent conversation, a description of the model (item names, features, and measurements), and CAD tool results go directly to Anthropic; no project file or canvas image is sent. Anthropic bills the usage to your API account. OpenAI and Gemini work the same way with a key from that company.

## Building

1. Build the modeling kernel once:
   ```sh
   Scripts/build_kernel.sh
   ```
   It clones Open CASCADE 8.0.1 (tag `V8_0_1`) into `build/occt/src`, builds it for iPadOS, the iPadOS simulator, and macOS, and wraps it with the app's C facade into `Vendor/SSKernel.xcframework`. The first run takes about 25 minutes. `Scripts/build_kernel.sh --facade` later rebuilds only the facade.
2. Open **SwipeAndSketch.xcodeproj** in Xcode 27.
3. Select the **SwipeAndSketch** target. Under **Signing & Capabilities**, choose your own team and a bundle identifier of your own.
4. **Private Cloud Compute:** the app's entitlements file requests `com.apple.developer.private-cloud-compute`. If your team doesn't have that entitlement, remove it from `SwipeAndSketch/SwipeAndSketch.entitlements` (or remove the capability in Xcode). The assistant then uses the on-device model only. The app checks for the entitlement (`PrivateCloudEntitlement`) and never calls the cloud model without it.
5. Connect your iPad, trust the Mac, turn on Developer Mode if asked, choose the iPad as the run destination, and press **Run** (⌘R).

**Trial and purchase in your build:** Debug builds run from Xcode with the **SwipeAndSketch** scheme have full access, with no trial or purchase. The **SwipeAndSketch Purchases** scheme uses a local test store (`SwipeAndSketch/Purchases.storekit`) for working on the purchase screens. A Release build (an archive) asks the App Store, and the products exist only for the official app, so to distribute your own build add `SWIPE_SKETCH_SELF_BUILD` to **Active Compilation Conditions** (`SWIFT_ACTIVE_COMPILATION_CONDITIONS`) for Release; it then runs with full access.

The simulator is useful for checking the interface, but Pencil input needs a real iPad.

## Relinking with a modified Open CASCADE

Open CASCADE is statically linked into the app. Its license (GNU LGPL 2.1 with the Open CASCADE exception) lets you replace it with a modified version. To build Swipe & Sketch against your own Open CASCADE:

1. Put your modified Open CASCADE source in `build/occt/src`. `Scripts/build_kernel.sh` only clones when that folder is missing, so it builds whatever is there.
2. Run `Scripts/build_kernel.sh` to rebuild the toolkits and `Vendor/SSKernel.xcframework`.
3. Build and install the app with your own signing team, as in [Building](#building).

You may modify Swipe & Sketch for your own use and reverse engineer it to debug those modifications, whatever the App Store's standard license says. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Running tests

Core tests run on the Mac against the kernel's macOS slice:

```sh
swift test
```

App and UI tests run on an iPadOS 27 iPad simulator:

```sh
xcodebuild test -project SwipeAndSketch.xcodeproj -scheme SwipeAndSketch \
  -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO
```

The core tests cover geometry, profiles and regions, kernel operations, dimensions, snapping, undo and redo, persistence, export, and the assistant's workbench. The hosted app tests drive the canvas's Pencil pipeline and each tool. The UI tests tap real controls. Simulator tests don't prove how the app feels with a real Apple Pencil, or that palm rejection works.

The test target lists two files under `Benchmarks/` that aren't part of this repository. They're left out of every build (`EXCLUDED_SOURCE_FILE_NAMES`), so Xcode shows them as missing and the tests build without them.

## Project layout

- `SwipeAndSketch/Core`: geometry, sketches and regions, solids and their operations, templates, document persistence, and history. Also built as a Swift package (`Package.swift`) for the core tests.
- `SwipeAndSketch/App`: app lifecycle, the Home screen, the modeling session, the interface, help topics, third-party notices, and the assistant panel.
- `SwipeAndSketch/Assistant`: the assistant's model layer: Apple Foundation Models, the Claude, OpenAI, and Gemini clients, the CAD tools, the on-device planner, and model selection. The design proposal it makes first is in `SwipeAndSketch/Core/Design*.swift`. `SwipeAndSketch/Core/AssistantWorkbench.swift` is the model layer it edits through.
- `SwipeAndSketch/Canvas`: SceneKit rendering, the camera and view cube, and Pencil-only canvas input. `KernelSceneGeometry` turns kernel solids into per-face SceneKit geometry.
- `SwipeAndSketch/Kernel`: the C facade over Open CASCADE (`SSKernel.h`). `SwipeAndSketch/Core/SolidKernel.swift` wraps it in Swift.
- `SwipeAndSketchThumbnails`: the Quick Look extension that shows project thumbnails in Files.
- `Tests`: core tests (`Tests/CoreTests`), hosted iPad tests (`Tests/AppTests`), UI tests (`Tests/UITests`), and small fixtures.
- `Scripts`: `build_kernel.sh`, plus `render_template_pictures.sh` for the template gallery's pictures.

The Xcode project is maintained by hand. Add new files to it carefully and don't regenerate it: a generator would overwrite signing, the entitlements, and the kernel link.

More about the kernel integration: [Docs/Kernel.md](Docs/Kernel.md).

## File format

Projects are `.swipesketch` files: versioned JSON with analytic geometry, stable IDs, and explicit millimeter units, saved through UIDocument. The format is described in [Docs/ProjectFiles.md](Docs/ProjectFiles.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). To report a security problem, see [SECURITY.md](SECURITY.md).

## License

Swipe & Sketch's own code is available under the [PolyForm Shield License 1.0.0](LICENSE). You may use, copy, modify, and distribute it, and build on it, for any purpose, including commercial use, except providing a product that competes with Swipe & Sketch, such as another CAD app built from this code, whether sold or free, on the App Store or anywhere else. Anyone who receives a copy from you must also receive the license terms and its `Required Notice:` line. This is a source-available license, not an open-source one. The software is provided without warranty. The license covers the code, not the brand artwork: the logo, the app icon, and the `ss-icon-*` icons are Noventix LLC's, all rights reserved (see [TRADEMARKS.md](TRADEMARKS.md)).

Open CASCADE Technology keeps its own license, and the openGrid material in the openGrid templates keeps its CC BY 4.0 license. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Trademarks

"Swipe & Sketch", its logo, and its app icon are trademarks of Noventix LLC. The software license does not grant trademark rights; redistributed builds must use their own name, icon, and icon artwork. See [TRADEMARKS.md](TRADEMARKS.md).

## Acknowledgements

This software uses [Open CASCADE Technology](https://dev.opencascade.org), licensed under the GNU LGPL 2.1 with the Open CASCADE exception.

The openGrid templates are built from [openGrid](https://www.opengrid.world/), the wall and desk mounting system by David D, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Swipe & Sketch is not affiliated with or endorsed by the openGrid creators.

The Gridfinity templates follow Gridfinity, the open modular storage system created by Zack Freedman (Voidstar Lab) and released under the MIT License. Swipe & Sketch is not affiliated with or endorsed by Zack Freedman or Voidstar Lab. Raspberry Pi is a trademark of Raspberry Pi Ltd, and Arduino® is a trademark of Arduino S.r.l.; see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
