# GDTF Gobo Asset Extractor

Extracts gobo PNG images from GDTF fixture files for bundling with ShowUp.

## Prerequisites

- Dart SDK >= 3.2.0
- A directory of `.gdtf` files downloaded from [GDTF Share](https://gdtf-share.com)

## Getting GDTF Files

1. Create a free account at [gdtf-share.com](https://gdtf-share.com)
2. Search for fixtures by manufacturer
3. Download `.gdtf` files (they're ZIP archives with fixture data + gobo images)

### Priority Manufacturers

Based on the [GDTF gobo audit](../../ShowUp/docs/specs/gdtf-gobo-audit.md), these manufacturers have the best gobo image coverage:

| Tier | Manufacturers | Notes |
|------|--------------|-------|
| **Excellent** | Robe, Martin, Clay Paky | Co-creators/early adopters of GDTF. Manufacturer-uploaded files with accurate gobo PNGs. |
| **Good** | Chauvet Professional, ADJ, Elation, ETC | Manufacturer-uploaded with gobo images. |
| **Partial** | Ayrton, GLP, JB-Lighting, Showtec, Eurolite | Mix of manufacturer and community files. |
| **None** | SHEHDS, Betopper | No GDTF presence. Gobo images need manual creation from product photos. |

### Suggested Fixtures for MVP Bundle (Top 20-30)

**Martin:** MAC Viper, MAC Aura XB, Rush MH series
**Robe:** Robin Pointe, Robin 600, Esprite
**Clay Paky:** Sharpy, Mythos 2, Mini-B
**Chauvet:** Intimidator Spot 375Z, Maverick MK series, Rogue R2
**ADJ:** Vizi Beam, Focus Spot 4Z
**ETC:** Source Four LED, ColorSource Spot
**Elation:** Platinum Spot/Beam series, Smarty Hybrid

## Running the Script

```bash
# From the LightConsoleSDK root directory:
dart run tool/extract_gobo_assets.dart <input_dir> [output_dir]

# Example:
dart run tool/extract_gobo_assets.dart ~/Downloads/gdtf_files ./gobo_assets

# Show help:
dart run tool/extract_gobo_assets.dart --help
```

## Output Structure

```
gobo_assets/
  gobo_manifest.json              # Index of all extracted data
  Martin/
    MAC_Viper_Performance/
      Star.png                    # 256x256 PNG with alpha channel
      Breakup.png
      Circles.png
      ...
  Robe/
    Robin_Pointe/
      ...
  Clay_Paky/
    Sharpy/
      ...
```

### Manifest Format

```json
{
  "generatedAt": "2026-04-13T...",
  "fixtureCount": 25,
  "fixturesWithGobos": 20,
  "totalImages": 142,
  "fixtures": [
    {
      "manufacturer": "Martin",
      "name": "MAC Viper Performance",
      "gdtfFile": "Martin@MAC_Viper_Performance.gdtf",
      "wheels": [
        {
          "name": "Gobo Wheel 1",
          "wheelIndex": 1,
          "goboCount": 7,
          "slots": [
            {"name": "Open", "type": "open", "hasImage": false},
            {"name": "Star", "type": "gobo", "hasImage": true, "imagePath": "Martin/MAC_Viper_Performance/Star.png"}
          ]
        }
      ]
    }
  ]
}
```

## Bundling with ShowUp

After extraction, copy the output to ShowUp's assets:

```bash
cp -r ./gobo_assets/* /path/to/ShowUp/showup/packages/flutter-app/assets/gobos/
```

The `gobo_manifest.json` is used by ShowUp's `GoboImageCache` to resolve gobo thumbnails at runtime.

## GDTF Image Spec

Gobo images follow the GDTF standard (DIN SPEC 15800):

- **Format:** PNG with alpha channel
- **Resolution:** 256x256 recommended, max 1024x1024
- **Background (alpha 0):** Gobo holder / frame area
- **Black (RGB 0,0,0):** Opaque — blocks light
- **White (RGB 255,255,255):** Transparent — passes light
- **Colors:** RGB approximation for glass gobos

This maps directly to Flutter's image rendering — no conversion needed.
