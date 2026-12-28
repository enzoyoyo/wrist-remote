# Asset licensing

The 智表 application icon is original geometric artwork. The app icon and menu bar share the paths in `apps/WristRemoteBridge/Sources/WristBrandMark.swift`. The PNG generator is `scripts/generate-icons.swift`. It uses no external images, fonts, logos, or model-generated assets. The generator, its PNG outputs, and asset-catalog metadata are distributed under GPL-3.0-only with the source code.

Run `make icons` from the repository root to reproduce every committed icon size. The Watch artwork is scaled for its circular mask. The smallest Mac sizes have a wider central cut and a larger pivot. Use `make check-icons` on the same SDK to verify the generated images without modifying them. The monochrome menu bar states are drawn in `apps/WristRemoteBridge/Sources/BridgeMenuIcon.swift`.

Apple platform-generated masks, layout behavior, and system symbols are supplied by Apple SDKs and are subject to the applicable Apple terms. No user photos, device screenshots, private recordings, or personal artwork are included.
