import 'dart:typed_data';

import 'package:light_console_sdk/light_console_sdk.dart';
import 'package:test/test.dart';

// ── Helpers ──────────────────────────────────────────────────────────

/// Build minimal valid GDTF XML with the given <Wheel> blocks.
String _gdtfXml({
  required String wheelsBlock,
  String fixtureName = 'Test Mover',
  String manufacturer = 'TestCo',
  String dmxModeBlock = '',
}) {
  final dmx = dmxModeBlock.isNotEmpty
      ? dmxModeBlock
      : '''
    <DMXModes>
      <DMXMode Name="Standard">
        <DMXChannels>
          <DMXChannel Offset="0"><LogicalChannel Attribute="Dimmer"/></DMXChannel>
        </DMXChannels>
      </DMXMode>
    </DMXModes>''';

  return '''<?xml version="1.0" encoding="UTF-8"?>
<GDTF DataVersion="1.2">
  <FixtureType Name="$fixtureName" Manufacturer="$manufacturer">
    <Wheels>
$wheelsBlock
    </Wheels>
$dmx
  </FixtureType>
</GDTF>''';
}

/// Build a minimal stored (uncompressed) ZIP local file entry.
///
/// Layout: PK\x03\x04 + 26 header bytes + filename + data
List<int> _storedZipEntry(String fileName, List<int> data) {
  final nameBytes = fileName.codeUnits;
  final nameLen = nameBytes.length;
  final dataLen = data.length;

  // Local file header (30 bytes before filename)
  final header = <int>[
    0x50, 0x4B, 0x03, 0x04, // PK\x03\x04
    0x14, 0x00, // version needed to extract (2.0)
    0x00, 0x00, // general purpose bit flag
    0x00, 0x00, // compression method: 0 = stored
    0x00, 0x00, // last mod file time
    0x00, 0x00, // last mod file date
    0x00, 0x00, 0x00, 0x00, // crc-32 (not checked by extractor)
    // compressed size (4 bytes LE)
    dataLen & 0xFF,
    (dataLen >> 8) & 0xFF,
    (dataLen >> 16) & 0xFF,
    (dataLen >> 24) & 0xFF,
    // uncompressed size (4 bytes LE)
    dataLen & 0xFF,
    (dataLen >> 8) & 0xFF,
    (dataLen >> 16) & 0xFF,
    (dataLen >> 24) & 0xFF,
    // filename length (2 bytes LE)
    nameLen & 0xFF,
    (nameLen >> 8) & 0xFF,
    // extra field length
    0x00, 0x00,
  ];

  return [...header, ...nameBytes, ...data];
}

/// Build a complete stored ZIP with multiple entries.
List<int> _buildStoredZip(Map<String, List<int>> entries) {
  final bytes = <int>[];
  for (final e in entries.entries) {
    bytes.addAll(_storedZipEntry(e.key, e.value));
  }
  // Append a central directory end marker so the scanner stops cleanly.
  bytes.addAll([0x50, 0x4B, 0x05, 0x06, ...List.filled(18, 0)]);
  return bytes;
}

// ── Tests ────────────────────────────────────────────────────────────

void main() {
  // ────────────────────────────────────────────────────────────────────
  // GDTF XML Parsing Pipeline (end-to-end)
  // ────────────────────────────────────────────────────────────────────
  group('GDTF XML Parsing Pipeline', () {
    final parser = GdtfParser();

    test('parses Slot with MediaFileName before Color', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="star.png" Color="FFFFFF"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      expect(def, isNotNull);
      expect(def!.wheels.length, 1);

      final slot = def.wheels[0].slots[1];
      expect(slot.name, 'Star');
      expect(slot.mediaFileName, 'star.png');
    });

    test('parses Slot with MediaFileName first (before Name)', () {
      // The Name attribute regex uses a negative lookbehind (?<!\w) to avoid
      // matching the "Name=" substring inside "MediaFileName=...".
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot MediaFileName="breakup.png" Name="Breakup"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      expect(def, isNotNull);

      final slot = def!.wheels[0].slots[0];
      expect(slot.name, 'Breakup');
      expect(slot.mediaFileName, 'breakup.png');
    });

    test('parses Slot with no MediaFileName and no Color', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      final slot = def!.wheels[0].slots[0];
      expect(slot.name, 'Open');
      expect(slot.mediaFileName, isNull);
      expect(slot.color, isNull);
    });

    test('parses color-only Slot (Color first, no MediaFileName)', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Color Wheel">
        <Slot Color="FF0000" Name="Red"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      final slot = def!.wheels[0].slots[0];
      expect(slot.name, 'Red');
      expect(slot.color, 'FF0000');
      expect(slot.mediaFileName, isNull);
    });

    test('toGoboWheels correctly filters gobo vs color wheels', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Color Wheel">
        <Slot Name="Open" Color="FFFFFF"/>
        <Slot Name="Red" Color="FF0000"/>
        <Slot Name="Blue" Color="0000FF"/>
      </Wheel>
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="star.png"/>
        <Slot Name="Breakup" MediaFileName="breakup.png"/>
      </Wheel>
      <Wheel Name="Gobo Wheel 2">
        <Slot Name="Open"/>
        <Slot Name="Spiral" MediaFileName="spiral.png"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      expect(def, isNotNull);
      expect(def!.wheels.length, 3); // Raw wheels: 3

      final goboWheels = def.toGoboWheels();
      expect(goboWheels.length, 2); // Color wheel excluded
      expect(goboWheels[0].name, 'Gobo Wheel 1');
      expect(goboWheels[0].wheelIndex, 1);
      expect(goboWheels[0].slots.length, 3);
      expect(goboWheels[1].name, 'Gobo Wheel 2');
      expect(goboWheels[1].wheelIndex, 2);
    });

    test('toGoboWheels resolves slot types correctly', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="star.png"/>
        <Slot Name="Glass Gobo" MediaFileName="glass.png"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      final wheels = def!.toGoboWheels();
      expect(wheels.length, 1);

      expect(wheels[0].slots[0].type, GoboSlotType.open);
      expect(wheels[0].slots[1].type, GoboSlotType.gobo);
      expect(wheels[0].slots[2].type, GoboSlotType.glassGobo);
    });

    test('animation wheel slots resolve to animationWheel type', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Animation Wheel">
        <Slot Name="Open"/>
        <Slot Name="Flame"/>
        <Slot Name="Water"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml);
      final wheels = def!.toGoboWheels();
      expect(wheels.length, 1);
      expect(wheels[0].isAnimationWheel, isTrue);
      expect(wheels[0].slots[0].type, GoboSlotType.open);
      expect(wheels[0].slots[1].type, GoboSlotType.animationWheel);
      expect(wheels[0].slots[2].type, GoboSlotType.animationWheel);
    });

    test('realistic multi-wheel fixture: 2 gobo + 1 color', () {
      final xml = _gdtfXml(
        fixtureName: 'MAC Viper Performance',
        manufacturer: 'Martin',
        wheelsBlock: '''
      <Wheel Name="Color Wheel">
        <Slot Name="Open" Color="FFFFFF"/>
        <Slot Name="Red" Color="FF0000"/>
        <Slot Name="Congo Blue" Color="1A0A5E"/>
        <Slot Name="Green" Color="00FF00"/>
        <Slot Name="Amber" Color="FFB200"/>
        <Slot Name="UV" Color="3F00BF"/>
      </Wheel>
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Indexable Star" MediaFileName="star.png"/>
        <Slot Name="Breakup" MediaFileName="breakup.png"/>
        <Slot Name="Waves" MediaFileName="waves.png"/>
        <Slot Name="Tri Spoke" MediaFileName="tri_spoke.png"/>
        <Slot Name="Atomic" MediaFileName="atomic.png"/>
      </Wheel>
      <Wheel Name="Gobo Wheel 2">
        <Slot Name="Open"/>
        <Slot Name="Glass Gobo Fire" MediaFileName="fire.png"/>
        <Slot Name="Glass Gobo Ice" MediaFileName="ice.png"/>
        <Slot Name="Glass Gobo Rainbow" MediaFileName="rainbow.png"/>
      </Wheel>''',
        dmxModeBlock: '''
    <DMXModes>
      <DMXMode Name="Extended">
        <DMXChannels>
          <DMXChannel Offset="0"><LogicalChannel Attribute="Dimmer"/></DMXChannel>
          <DMXChannel Offset="1"><LogicalChannel Attribute="Pan"/></DMXChannel>
          <DMXChannel Offset="2"><LogicalChannel Attribute="Tilt"/></DMXChannel>
          <DMXChannel Offset="3"><LogicalChannel Attribute="Color1"/></DMXChannel>
          <DMXChannel Offset="4"><LogicalChannel Attribute="Gobo1"/></DMXChannel>
          <DMXChannel Offset="5"><LogicalChannel Attribute="Gobo2"/></DMXChannel>
        </DMXChannels>
      </DMXMode>
    </DMXModes>''',
      );

      final def = parser.parseXmlContent(xml);
      expect(def, isNotNull);
      expect(def!.name, 'MAC Viper Performance');
      expect(def.manufacturer, 'Martin');
      expect(def.wheels.length, 3);

      final goboWheels = def.toGoboWheels();
      expect(goboWheels.length, 2);

      // Gobo Wheel 1: 5 gobos + 1 open = 6 slots
      expect(goboWheels[0].slots.length, 6);
      expect(goboWheels[0].goboCount, 5);
      expect(goboWheels[0].openSlot, isNotNull);
      expect(goboWheels[0].slots[1].mediaFileName, 'star.png');

      // Gobo Wheel 2: 3 glass gobos + 1 open = 4 slots
      expect(goboWheels[1].slots.length, 4);
      expect(goboWheels[1].goboCount, 3);

      // Glass gobos should be typed correctly
      expect(goboWheels[1].slots[1].type, GoboSlotType.glassGobo);

      // DMX mode should parse correctly alongside wheels
      expect(def.modes.length, 1);
      expect(def.modes[0].name, 'Extended');
      expect(def.modes[0].channels.length, 6);
      expect(def.modes[0].channels[4].capability, 'goboWheel');
      expect(def.modes[0].channels[5].capability, 'goboWheel2');
    });

    test('returns null for XML with no DMXModes', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<GDTF DataVersion="1.2">
  <FixtureType Name="Empty" Manufacturer="None">
    <Wheels>
      <Wheel Name="Gobo"><Slot Name="Open"/></Wheel>
    </Wheels>
  </FixtureType>
</GDTF>''';

      final def = parser.parseXmlContent(xml);
      expect(def, isNull);
    });
  });

  // ────────────────────────────────────────────────────────────────────
  // ZIP Extraction Pipeline
  // ────────────────────────────────────────────────────────────────────
  group('ZIP Extraction Pipeline', () {
    final extractor = GdtfImageExtractor();
    final pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

    test('extractImages finds files in wheels/ directory', () {
      final zip = _buildStoredZip({
        'wheels/gobo_star.png': pngMagic,
        'wheels/gobo_breakup.png': [0x89, 0x50, 0x4E, 0x47],
      });

      final images = extractor.extractImages(zip);
      expect(images.length, 2);
      expect(images.containsKey('gobo_star.png'), isTrue);
      expect(images.containsKey('gobo_breakup.png'), isTrue);
      expect(images['gobo_star.png'], Uint8List.fromList(pngMagic));
    });

    test('extractImages ignores files not in wheels/ directory', () {
      final zip = _buildStoredZip({
        'wheels/gobo_star.png': pngMagic,
        'models/fixture.glb': [0x67, 0x6C, 0x54, 0x46], // glTF magic
        'description.xml': [0x3C, 0x3F, 0x78, 0x6D], // <?xm
        'thumbnails/thumb.png': pngMagic,
      });

      final images = extractor.extractImages(zip);
      expect(images.length, 1);
      expect(images.containsKey('gobo_star.png'), isTrue);
    });

    test('extractImages ignores non-.png files in wheels/', () {
      final zip = _buildStoredZip({
        'wheels/gobo_star.png': pngMagic,
        'wheels/readme.txt': [0x48, 0x65, 0x6C, 0x6C, 0x6F], // "Hello"
        'wheels/gobo.svg': [0x3C, 0x73, 0x76, 0x67], // <svg
      });

      final images = extractor.extractImages(zip);
      expect(images.length, 1);
      expect(images.containsKey('gobo_star.png'), isTrue);
    });

    test('listFiles returns all entries', () {
      final zip = _buildStoredZip({
        'description.xml': [0x3C],
        'wheels/gobo_star.png': pngMagic,
        'models/fixture.glb': [0x67],
      });

      final files = extractor.listFiles(zip);
      expect(files.length, 3);
      expect(files, contains('description.xml'));
      expect(files, contains('wheels/gobo_star.png'));
      expect(files, contains('models/fixture.glb'));
    });

    test('truncated ZIP does not crash — returns fewer results', () {
      final fullZip = _buildStoredZip({
        'wheels/gobo_star.png': pngMagic,
        'wheels/gobo_breakup.png': pngMagic,
      });

      // Truncate in the middle of the second entry
      final firstEntrySize = 30 + 'wheels/gobo_star.png'.length + pngMagic.length;
      final truncated = fullZip.sublist(0, firstEntrySize + 15);

      // Should not throw; should return at least the first entry
      final images = extractor.extractImages(truncated);
      expect(images.length, lessThanOrEqualTo(2));
      expect(images.containsKey('gobo_star.png'), isTrue);
    });

    test('oversized compressedSize does not crash', () {
      // Build a single entry manually with a compressedSize larger than
      // the actual data available.
      final nameBytes = 'wheels/huge.png'.codeUnits;
      final data = pngMagic;
      final fakeSize = 0x00FFFFFF; // ~16 MB claimed

      final header = <int>[
        0x50, 0x4B, 0x03, 0x04,
        0x14, 0x00,
        0x00, 0x00,
        0x00, 0x00, // stored
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, // crc
        fakeSize & 0xFF, (fakeSize >> 8) & 0xFF,
        (fakeSize >> 16) & 0xFF, (fakeSize >> 24) & 0xFF,
        fakeSize & 0xFF, (fakeSize >> 8) & 0xFF,
        (fakeSize >> 16) & 0xFF, (fakeSize >> 24) & 0xFF,
        nameBytes.length & 0xFF, (nameBytes.length >> 8) & 0xFF,
        0x00, 0x00,
      ];

      final zip = [...header, ...nameBytes, ...data];

      // Should not throw, should return empty (bounds check fails)
      final images = extractor.extractImages(zip);
      expect(images, isEmpty);
    });

    test('extractImages returns empty map for non-ZIP data', () {
      final images = extractor.extractImages([0, 1, 2, 3, 4, 5]);
      expect(images, isEmpty);
    });

    test('extractImages handles ./wheels/ prefix', () {
      final zip = _buildStoredZip({
        './wheels/gobo_star.png': pngMagic,
      });

      final images = extractor.extractImages(zip);
      expect(images.length, 1);
      expect(images.containsKey('gobo_star.png'), isTrue);
    });
  });

  // ────────────────────────────────────────────────────────────────────
  // GoboModeDefinition edge cases
  // ────────────────────────────────────────────────────────────────────
  group('GoboModeDefinition edge cases', () {
    test('valueToDmx with minValue == maxValue returns dmxStart', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 42,
        dmxEnd: 84,
        minValue: 50,
        maxValue: 50,
      );

      expect(mode.valueToDmx(50), 42);
      expect(mode.valueToDmx(0), 42);
      expect(mode.valueToDmx(999), 42);
    });

    test('dmxToValue with dmxStart == dmxEnd returns minValue', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 100,
        dmxEnd: 100,
        minValue: 45,
        maxValue: 360,
      );

      expect(mode.dmxToValue(100), 45);
      expect(mode.dmxToValue(0), 45);
      expect(mode.dmxToValue(255), 45);
    });

    test('valueToDmx at exact boundary values', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.rotate,
        dmxStart: 64,
        dmxEnd: 191,
        minValue: -100,
        maxValue: 100,
        bidirectional: true,
      );

      // At minValue -> dmxStart
      expect(mode.valueToDmx(-100), 64);
      // At maxValue -> dmxEnd
      expect(mode.valueToDmx(100), 191);
      // At midpoint
      expect(mode.valueToDmx(0), 128);
    });

    test('dmxToValue clamps DMX input to range', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 10,
        dmxEnd: 20,
        minValue: 0,
        maxValue: 100,
      );

      // Below dmxStart: clamp to dmxStart -> minValue
      expect(mode.dmxToValue(0), 0);
      // Above dmxEnd: clamp to dmxEnd -> maxValue
      expect(mode.dmxToValue(255), 100);
    });
  });

  // ────────────────────────────────────────────────────────────────────
  // Attribute Map
  // ────────────────────────────────────────────────────────────────────
  group('Attribute Map', () {
    test('AnimationWheel1 resolves to animationWheel', () {
      expect(resolveGdtfAttribute('AnimationWheel1'), 'animationWheel');
    });

    test('AnimationWheel1Pos resolves to animationWheelRotation', () {
      expect(
          resolveGdtfAttribute('AnimationWheel1Pos'), 'animationWheelRotation');
    });

    test('Gobo2SelectSpin resolves to goboWheel2', () {
      expect(resolveGdtfAttribute('Gobo2SelectSpin'), 'goboWheel2');
    });

    test('unknown attribute returns noFunction', () {
      expect(resolveGdtfAttribute('CompletelyMadeUp'), 'noFunction');
    });

    test('Gobo1 resolves to goboWheel', () {
      expect(resolveGdtfAttribute('Gobo1'), 'goboWheel');
    });

    test('Gobo1Pos resolves to goboRotation', () {
      expect(resolveGdtfAttribute('Gobo1Pos'), 'goboRotation');
    });

    test('GoboWheelSpin resolves to goboWheelSpin', () {
      expect(resolveGdtfAttribute('GoboWheelSpin'), 'goboWheelSpin');
    });

    test('AnimationSystem1 resolves to animationWheel', () {
      expect(resolveGdtfAttribute('AnimationSystem1'), 'animationWheel');
    });

    test('fuzzy match strips trailing digits', () {
      // 'Dimmer' is in the map; 'Dimmer2' strips to 'Dimmer'
      // But actually Dimmer starts with 'Dimmer' prefix, so it matches there.
      // Use 'Frost3' -> strips to 'Frost' -> not in map -> checks prefixes
      // 'Frost1' IS in the map directly, 'Frost3' is not.
      // Stripped 'Frost' is not in the map either.
      // No matching prefix fallback for Frost, so 'noFunction'.
      // Let's test with something that actually fuzzy matches:
      // 'Prism1' IS in the map. 'Prism3' strips to 'Prism' -> not in map -> noFunction.
      // Actually, let's test 'Dimmer2' -> strips to 'Dimmer' -> IS in map -> 'dimmer'.
      expect(resolveGdtfAttribute('Dimmer2'), 'dimmer');
    });

    test('Gobo prefix fallback for unknown gobo attribute', () {
      // 'GoboSomethingNew' starts with 'Gobo' -> 'goboWheel'
      expect(resolveGdtfAttribute('GoboSomethingNew'), 'goboWheel');
    });
  });

  // ────────────────────────────────────────────────────────────────────
  // _resolveSlotType (via toGoboWheels)
  // ────────────────────────────────────────────────────────────────────
  group('Slot type resolution via toGoboWheels', () {
    final parser = GdtfParser();

    GoboSlot _slotByName(List<GoboWheel> wheels, String name) {
      for (final w in wheels) {
        for (final s in w.slots) {
          if (s.name == name) return s;
        }
      }
      throw StateError('Slot "$name" not found');
    }

    test('Slot named "Open" resolves to GoboSlotType.open', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="star.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Open').type, GoboSlotType.open);
    });

    test('Slot named "Open/Hole" resolves to GoboSlotType.open', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open/Hole"/>
        <Slot Name="Star" MediaFileName="star.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Open/Hole').type, GoboSlotType.open);
    });

    test('Slot named "Open Window" resolves to GoboSlotType.gobo (real gobo pattern)', () {
      // "Open Window" is a real gobo pattern name on some fixtures.
      // Only exact "open" or "open/hole" match as the open slot.
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open Window"/>
        <Slot Name="Star" MediaFileName="star.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Open Window').type, GoboSlotType.gobo);
    });

    test('Slot with empty name resolves to GoboSlotType.open', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name=""/>
        <Slot Name="Star" MediaFileName="star.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      // Empty-name slot should be open
      expect(wheels[0].slots[0].type, GoboSlotType.open);
    });

    test('Slot named "Glass Gobo" resolves to GoboSlotType.glassGobo', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Glass Gobo" MediaFileName="glass.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Glass Gobo').type, GoboSlotType.glassGobo);
    });

    test('Slot in animation wheel resolves to GoboSlotType.animationWheel', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Animation Wheel">
        <Slot Name="Open"/>
        <Slot Name="Flame"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Flame').type, GoboSlotType.animationWheel);
    });

    test('regular gobo slot resolves to GoboSlotType.gobo', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Spiral" MediaFileName="spiral.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(_slotByName(wheels, 'Spiral').type, GoboSlotType.gobo);
    });

    test('Color Gobo resolves to GoboSlotType.glassGobo', () {
      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Color Gobo Fire" MediaFileName="fire.png"/>
      </Wheel>''',
      );

      final wheels = parser.parseXmlContent(xml)!.toGoboWheels();
      expect(
          _slotByName(wheels, 'Color Gobo Fire').type, GoboSlotType.glassGobo);
    });
  });

  // ────────────────────────────────────────────────────────────────────
  // Image-to-Wheel Linking (integration)
  // ────────────────────────────────────────────────────────────────────
  group('Image-to-Wheel Linking (integration)', () {
    test('full pipeline: parse XML then link images', () {
      final parser = GdtfParser();
      final extractor = GdtfImageExtractor();

      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="star.png"/>
        <Slot Name="Breakup" MediaFileName="breakup.png"/>
      </Wheel>''',
      );

      final def = parser.parseXmlContent(xml)!;
      final wheels = def.toGoboWheels();

      // Simulate extracted images
      final images = {
        'star.png': Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
        'breakup.png': Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]),
      };

      final linked = extractor.linkImagesToWheels(wheels, images);
      expect(linked, 2);
      expect(wheels[0].slots[0].hasImage, isFalse); // Open
      expect(wheels[0].slots[1].hasImage, isTrue); // Star
      expect(wheels[0].slots[2].hasImage, isTrue); // Breakup
      expect(wheels[0].hasImages, isTrue);
    });

    test('full pipeline: extract from ZIP then link to parsed wheels', () {
      final parser = GdtfParser();
      final extractor = GdtfImageExtractor();

      final xml = _gdtfXml(
        wheelsBlock: '''
      <Wheel Name="Gobo Wheel 1">
        <Slot Name="Open"/>
        <Slot Name="Star" MediaFileName="gobo_star.png"/>
      </Wheel>''',
      );

      final pngData = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      final zip = _buildStoredZip({
        'wheels/gobo_star.png': pngData,
        'description.xml': xml.codeUnits,
      });

      final images = extractor.extractImages(zip);
      expect(images.containsKey('gobo_star.png'), isTrue);

      final def = parser.parseXmlContent(xml)!;
      final wheels = def.toGoboWheels();

      final linked = extractor.linkImagesToWheels(wheels, images);
      expect(linked, 1);
      expect(wheels[0].slots[1].hasImage, isTrue);
      expect(wheels[0].slots[1].imageBytes, Uint8List.fromList(pngData));
    });
  });
}
