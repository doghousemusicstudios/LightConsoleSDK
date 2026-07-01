import 'dart:typed_data';

/// The type of content in a gobo wheel slot.
enum GoboSlotType {
  /// No gobo — open beam passes through.
  open,

  /// Standard metal gobo — pattern cut from steel/aluminum.
  gobo,

  /// Glass gobo — can include color (printed/coated onto heat-resistant glass).
  glassGobo,

  /// Animation wheel — a continuous rotating disc with irregular pattern
  /// (flames, water, etc.) that creates moving texture when partially
  /// inserted into the beam.
  animationWheel,
}

/// A single slot on a gobo wheel.
///
/// Each slot represents one physical position on the fixture's gobo
/// carousel. The slot may contain a metal gobo, glass gobo, animation
/// wheel segment, or be the "open" position (no gobo in beam).
///
/// Gobo images follow the GDTF spec:
/// - **Format:** PNG with alpha channel
/// - **Background (alpha 0):** Gobo holder / frame area
/// - **Black (RGB 0,0,0):** Opaque — blocks light
/// - **White (RGB 255,255,255):** Transparent — passes light
/// - **Colors:** For glass gobos, actual color data
/// - **Resolution:** 256x256 recommended, max 1024x1024
class GoboSlot {
  /// Display name (e.g., "Star", "Breakup", "Open").
  /// From GDTF `<Slot Name="...">` or OFL wheel slot name.
  final String name;

  /// What kind of gobo this slot holds.
  final GoboSlotType type;

  /// PNG image bytes of the gobo pattern, if available.
  /// Extracted from GDTF ZIP `/wheels/` directory.
  /// Null if no image was found in the source data.
  final Uint8List? imageBytes;

  /// DMX value range start for selecting this slot.
  final int dmxStart;

  /// DMX value range end for selecting this slot.
  final int dmxEnd;

  /// Position on the wheel (0-based). Typically 0 = open, 1-8 = gobos.
  final int slotIndex;

  /// Filename of the image in the GDTF archive (e.g., "gobo_star.png").
  /// Used for cache key and asset path resolution.
  final String? mediaFileName;

  const GoboSlot({
    required this.name,
    required this.type,
    this.imageBytes,
    this.dmxStart = 0,
    this.dmxEnd = 0,
    this.slotIndex = 0,
    this.mediaFileName,
  });

  /// Whether this slot has an embedded gobo image.
  bool get hasImage => imageBytes != null && imageBytes!.isNotEmpty;

  /// Whether this is the open (no gobo) slot.
  bool get isOpen => type == GoboSlotType.open;

  /// The DMX midpoint value for this slot (useful for simple selection).
  int get dmxMidpoint => ((dmxStart + dmxEnd) / 2).round();

  /// Image size in bytes (for cache management).
  int get imageSizeBytes => imageBytes?.length ?? 0;

  /// Create a copy with image bytes attached (used after extraction).
  GoboSlot withImage(Uint8List? bytes) => GoboSlot(
        name: name,
        type: type,
        imageBytes: bytes,
        dmxStart: dmxStart,
        dmxEnd: dmxEnd,
        slotIndex: slotIndex,
        mediaFileName: mediaFileName,
      );

  /// Serialize to JSON. Image bytes are excluded (too large for JSON);
  /// use [mediaFileName] to resolve images from the cache.
  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type.name,
        'dmxStart': dmxStart,
        'dmxEnd': dmxEnd,
        'slotIndex': slotIndex,
        if (mediaFileName != null) 'mediaFileName': mediaFileName,
        // imageBytes intentionally excluded — resolve via cache
      };

  factory GoboSlot.fromJson(Map<String, dynamic> json) => GoboSlot(
        name: json['name'] as String? ?? '',
        type: GoboSlotType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => GoboSlotType.gobo,
        ),
        dmxStart: json['dmxStart'] as int? ?? 0,
        dmxEnd: json['dmxEnd'] as int? ?? 0,
        slotIndex: json['slotIndex'] as int? ?? 0,
        mediaFileName: json['mediaFileName'] as String?,
      );
}
