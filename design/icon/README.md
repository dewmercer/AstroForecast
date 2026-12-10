# App icon sources

The app icon shows "seeing": one four-point star, smeared and twinkling on the left (turbulent air) and pin-sharp on the right (steady air).

| Source | Rendered to | Appearance |
| --- | --- | --- |
| `icon.svg` | `AppIcon.png` | Default. Full-bleed navy background, opaque. |
| `icon-dark.svg` | `AppIcon-Dark.png` | Dark. Transparent background; iOS supplies the dark backdrop. |
| `icon-tinted.svg` | `AppIcon-Tinted.png` | Tinted. Grayscale on transparent; iOS maps luminance to the tint. |

The PNGs live in `AstroForecast/Assets.xcassets/AppIcon.appiconset/`. To re-render after editing an SVG (from the repo root, needs `rsvg-convert` from `brew install librsvg`):

```sh
SET=AstroForecast/Assets.xcassets/AppIcon.appiconset
rsvg-convert -w 1024 -h 1024 -b '#070b24' design/icon/icon.svg -o $SET/AppIcon.png
rsvg-convert -w 1024 -h 1024 design/icon/icon-dark.svg   -o $SET/AppIcon-Dark.png
rsvg-convert -w 1024 -h 1024 design/icon/icon-tinted.svg -o $SET/AppIcon-Tinted.png
```

The default icon must have no alpha channel; `-b` flattens it. Check with `sips -g hasAlpha $SET/AppIcon.png` (expect `no`).

Keep the subject within the inner 80% of the canvas (about 102 to 922 px) so the iOS corner mask never clips the glow.
