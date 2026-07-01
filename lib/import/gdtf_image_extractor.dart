import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import '../models/gobo_wheel.dart';
import '../models/gobo_slot.dart';

/// Extracts gobo images and other wheel media from GDTF ZIP archives.
///
/// GDTF files are ZIP archives containing a `description.xml` file and
/// media assets. Gobo images live in the `wheels/` directory as PNG files.
///
/// The GDTF image spec:
/// - **Format:** PNG with alpha channel
/// - **Background (alpha 0):** Gobo holder / frame area
/// - **Black (RGB 0,0,0):** Opaque — blocks light
/// - **White (RGB 255,255,255):** Transparent — passes light
/// - **Colors:** RGB approximation for glass gobos
/// - **Resolution:** 256x256 recommended, max 1024x1024
///
/// Supports both stored (uncompressed) and DEFLATE-compressed ZIP entries.
///
/// Usage:
/// ```dart
/// final extractor = GdtfImageExtractor();
/// final images = extractor.extractImages(zipBytes);
/// // images = {'gobo_star.png': Uint8List(...), 'gobo_breakup.png': ...}
///
/// extractor.linkImagesToWheels(goboWheels, images);
/// // Each GoboSlot now has imageBytes populated
/// ```
class GdtfImageExtractor {
  /// Maximum size for a single extracted file (10MB).
  /// Guards against corrupted size fields causing massive allocations.
  static const int _maxEntrySize = 10 * 1024 * 1024;

  /// Filenames of wheel images found in the ZIP but skipped due to
  /// unsupported compression. Populated by [extractImages] for diagnostics.
  final List<String> skippedEntries = [];

  /// Extract all image files from the `wheels/` directory of a GDTF ZIP.
  ///
  /// Returns a map of filename (without path prefix) -> PNG bytes.
  /// Only extracts files with `.png` extension (case-insensitive).
  ///
  /// Supports stored (method 0) and DEFLATE (method 8) entries.
  /// Entries using other compression methods are added to [skippedEntries].
  Map<String, Uint8List> extractImages(List<int> zipBytes) {
    final images = <String, Uint8List>{};
    skippedEntries.clear();

    for (final entry in _scanEntries(zipBytes)) {
      if (!_isWheelImage(entry.name)) continue;

      final fileName = _extractFileName(entry.name);
      if (fileName.isEmpty) continue;

      final bytes = _extractEntryData(zipBytes, entry);
      if (bytes != null) {
        images[fileName] = bytes;
      } else {
        skippedEntries.add(fileName);
      }
    }

    return images;
  }

  /// Link extracted images to gobo wheel slots.
  ///
  /// Matches each [GoboSlot.mediaFileName] to the corresponding entry
  /// in [images]. Slots with matching images get a new instance with
  /// [GoboSlot.imageBytes] populated.
  ///
  /// Modifies the wheels in place by replacing slots that have matching
  /// images. Returns the number of images successfully linked.
  int linkImagesToWheels(
    List<GoboWheel> wheels,
    Map<String, Uint8List> images,
  ) {
    if (images.isEmpty) return 0;

    var linked = 0;

    for (var wi = 0; wi < wheels.length; wi++) {
      final wheel = wheels[wi];
      final updatedSlots = <GoboSlot>[];

      for (final slot in wheel.slots) {
        if (slot.mediaFileName != null &&
            images.containsKey(slot.mediaFileName)) {
          updatedSlots.add(slot.withImage(images[slot.mediaFileName]));
          linked++;
        } else {
          // Try case-insensitive match
          final match = _findCaseInsensitive(images, slot.mediaFileName);
          if (match != null) {
            updatedSlots.add(slot.withImage(match));
            linked++;
          } else {
            updatedSlots.add(slot);
          }
        }
      }

      wheels[wi] = GoboWheel(
        name: wheel.name,
        wheelIndex: wheel.wheelIndex,
        slots: updatedSlots,
        selectChannelKey: wheel.selectChannelKey,
        rotationChannelKey: wheel.rotationChannelKey,
        modes: wheel.modes,
        isAnimationWheel: wheel.isAnimationWheel,
      );
    }

    return linked;
  }

  /// Extract all file entries from a GDTF ZIP (for diagnostics/debugging).
  /// Returns a list of all filenames found in the archive.
  List<String> listFiles(List<int> zipBytes) {
    return _scanEntries(zipBytes).map((e) => e.name).toList();
  }

  // ── ZIP scanning ──

  /// Scan the ZIP for local file headers and return structured entries.
  /// Advances by entry size (not byte-by-byte) for safety and speed.
  List<_ZipEntry> _scanEntries(List<int> zipBytes) {
    final entries = <_ZipEntry>[];
    var offset = 0;

    while (offset < zipBytes.length - 30) {
      // Local file header signature: PK\x03\x04
      if (zipBytes[offset] != 0x50 ||
          zipBytes[offset + 1] != 0x4B ||
          zipBytes[offset + 2] != 0x03 ||
          zipBytes[offset + 3] != 0x04) {
        // Not at a header — we may have hit the central directory
        // (PK\x01\x02) or end-of-central-directory (PK\x05\x06).
        // Stop scanning rather than byte-walking into data.
        break;
      }

      final compressionMethod =
          zipBytes[offset + 8] | (zipBytes[offset + 9] << 8);
      final compressedSize = _readUint32(zipBytes, offset + 18);
      final uncompressedSize = _readUint32(zipBytes, offset + 22);
      final nameLength =
          zipBytes[offset + 26] | (zipBytes[offset + 27] << 8);
      final extraLength =
          zipBytes[offset + 28] | (zipBytes[offset + 29] << 8);

      final nameStart = offset + 30;
      final nameEnd = nameStart + nameLength;

      // Bounds check: name must fit in buffer
      if (nameEnd > zipBytes.length) break;

      final name = String.fromCharCodes(
        zipBytes.sublist(nameStart, nameEnd),
      );

      final dataStart = nameStart + nameLength + extraLength;
      final dataEnd = dataStart + compressedSize;

      // Bounds check: data must fit in buffer
      if (dataEnd > zipBytes.length) break;

      // Size sanity check: reject implausibly large entries
      if (compressedSize > _maxEntrySize || uncompressedSize > _maxEntrySize) {
        offset = dataEnd;
        continue;
      }

      entries.add(_ZipEntry(
        name: name,
        compressionMethod: compressionMethod,
        compressedSize: compressedSize,
        uncompressedSize: uncompressedSize,
        dataOffset: dataStart,
      ));

      offset = dataEnd;
    }

    return entries;
  }

  /// Extract the data for a single ZIP entry.
  /// Returns null if the compression method is unsupported.
  Uint8List? _extractEntryData(List<int> zipBytes, _ZipEntry entry) {
    final raw = zipBytes.sublist(
      entry.dataOffset,
      entry.dataOffset + entry.compressedSize,
    );

    switch (entry.compressionMethod) {
      case 0: // Stored (no compression)
        return Uint8List.fromList(raw);
      case 8: // DEFLATE
        try {
          final inflated = ZLibDecoder(raw: true).convert(raw);
          return Uint8List.fromList(inflated);
        } catch (_) {
          return null; // Corrupted DEFLATE stream
        }
      default:
        return null; // Unsupported method
    }
  }

  // ── Helpers ──

  bool _isWheelImage(String path) {
    final lower = path.toLowerCase();
    if (!lower.endsWith('.png')) return false;
    // GDTF spec: images in wheels/ directory
    return lower.startsWith('wheels/') || lower.startsWith('./wheels/');
  }

  String _extractFileName(String path) {
    final parts = path.split('/');
    return parts.last;
  }

  Uint8List? _findCaseInsensitive(
    Map<String, Uint8List> images,
    String? fileName,
  ) {
    if (fileName == null) return null;
    final lower = fileName.toLowerCase();
    for (final entry in images.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  int _readUint32(List<int> bytes, int offset) {
    return bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);
  }
}

/// Internal representation of a ZIP local file entry.
class _ZipEntry {
  final String name;
  final int compressionMethod;
  final int compressedSize;
  final int uncompressedSize;
  final int dataOffset;

  const _ZipEntry({
    required this.name,
    required this.compressionMethod,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.dataOffset,
  });
}
