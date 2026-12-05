# weft artwork

The W folds two ribbons into a double V. A narrow gap under the flax tip remains visible in the monochrome menu bar mark.

The editable drawing is [weft-mark.svg](../resources/brand/weft-mark.svg). The macOS app displays it directly. The iPhone launch screen, onboarding and widgets use vector copies. The three named paths also supply the layers of the adaptive app icon. The thirteen picker IDs are shared with existing user settings.

To regenerate the icons on macOS with Xcode and librsvg installed, run `scripts/make-app-icons.py`. It exports the README icon, the monochrome mark, the Icon Composer sources, the Dock previews, the legacy ICNS and the iPhone catalogs. Application builds use the checked-in assets. [View the macOS icon picker](../docs/screenshots/weft-icons.png).

The welcome screen and installer share the [woven paper artwork](../resources/brand/weft-weave.jpg). Finder displays a single background image, with the Simplified Chinese instruction above the English one. Packaging renders both lines from [Installer.xcstrings](../resources/dmg/Installer.xcstrings). Run `swift scripts/make-dmg-background.swift` to preview the result in `build/dmg/background.png`.

<details>
<summary>ImageGen brief for the paper artwork</summary>

Use case: logo-brand supporting editorial photograph. Create one wide landscape artwork, 2:1 composition, for the installer of weft, an independent native browser. A quiet deep petroleum-teal studio field (#15363a). Only along the lowest fifth of the frame and trailing in from the bottom right, several broad strips of pale flax and sea-glass mint paper ribbon cross over and under one another at an oblique angle in a restrained architectural twill. Tight macro product photograph, subtle paper grain, soft directional light, a few natural folded edges and short cast shadows. Keep the top three quarters and the center of the canvas clean, nearly uniform dark teal, so interface elements placed there later will be legible. Editorial and tactile, graphic scale, no letters, logos, labels, arrows, devices, mockups, icons, or border.

</details>
