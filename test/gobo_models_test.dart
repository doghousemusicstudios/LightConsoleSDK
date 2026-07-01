import 'dart:typed_data';

import 'package:light_console_sdk/light_console_sdk.dart';
import 'package:test/test.dart';

void main() {
  group('GoboSlot', () {
    test('creates basic gobo slot', () {
      const slot = GoboSlot(
        name: 'Star',
        type: GoboSlotType.gobo,
        slotIndex: 1,
        dmxStart: 8,
        dmxEnd: 15,
      );

      expect(slot.name, 'Star');
      expect(slot.type, GoboSlotType.gobo);
      expect(slot.isOpen, isFalse);
      expect(slot.hasImage, isFalse);
      expect(slot.dmxMidpoint, 12);
    });

    test('open slot identified correctly', () {
      const slot = GoboSlot(
        name: 'Open',
        type: GoboSlotType.open,
        slotIndex: 0,
        dmxStart: 0,
        dmxEnd: 7,
      );

      expect(slot.isOpen, isTrue);
    });

    test('withImage creates copy with image bytes', () {
      const slot = GoboSlot(
        name: 'Breakup',
        type: GoboSlotType.gobo,
        slotIndex: 2,
        mediaFileName: 'gobo_breakup.png',
      );

      expect(slot.hasImage, isFalse);

      final imageBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final withImg = slot.withImage(imageBytes);

      expect(withImg.hasImage, isTrue);
      expect(withImg.name, 'Breakup');
      expect(withImg.mediaFileName, 'gobo_breakup.png');
      expect(withImg.imageSizeBytes, 4);
    });

    test('toJson excludes image bytes', () {
      final slot = GoboSlot(
        name: 'Star',
        type: GoboSlotType.gobo,
        slotIndex: 1,
        dmxStart: 8,
        dmxEnd: 15,
        mediaFileName: 'star.png',
        imageBytes: Uint8List.fromList([1, 2, 3]),
      );

      final json = slot.toJson();
      expect(json['name'], 'Star');
      expect(json['type'], 'gobo');
      expect(json['mediaFileName'], 'star.png');
      expect(json.containsKey('imageBytes'), isFalse);
    });

    test('fromJson round-trips correctly', () {
      const original = GoboSlot(
        name: 'Windows',
        type: GoboSlotType.glassGobo,
        slotIndex: 3,
        dmxStart: 24,
        dmxEnd: 31,
        mediaFileName: 'windows.png',
      );

      final json = original.toJson();
      final restored = GoboSlot.fromJson(json);

      expect(restored.name, 'Windows');
      expect(restored.type, GoboSlotType.glassGobo);
      expect(restored.slotIndex, 3);
      expect(restored.dmxStart, 24);
      expect(restored.dmxEnd, 31);
      expect(restored.mediaFileName, 'windows.png');
    });
  });

  group('GoboWheel', () {
    GoboWheel _makeWheel({int gobos = 5, bool withImages = false}) {
      return GoboWheel(
        name: 'Gobo Wheel 1',
        wheelIndex: 1,
        slots: [
          const GoboSlot(
            name: 'Open',
            type: GoboSlotType.open,
            slotIndex: 0,
            dmxStart: 0,
            dmxEnd: 7,
          ),
          for (var i = 1; i <= gobos; i++)
            GoboSlot(
              name: 'Gobo $i',
              type: GoboSlotType.gobo,
              slotIndex: i,
              dmxStart: i * 8,
              dmxEnd: i * 8 + 7,
              imageBytes: withImages
                  ? Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])
                  : null,
            ),
        ],
      );
    }

    test('goboSlots excludes open slot', () {
      final wheel = _makeWheel(gobos: 5);
      expect(wheel.slots.length, 6); // 5 gobos + 1 open
      expect(wheel.goboSlots.length, 5);
      expect(wheel.goboCount, 5);
    });

    test('openSlot returns the open slot', () {
      final wheel = _makeWheel();
      expect(wheel.openSlot, isNotNull);
      expect(wheel.openSlot!.isOpen, isTrue);
    });

    test('hasImages reflects slot state', () {
      final noImages = _makeWheel(withImages: false);
      expect(noImages.hasImages, isFalse);

      final withImages = _makeWheel(withImages: true);
      expect(withImages.hasImages, isTrue);
    });

    test('hasSplitChannels when rotation channel exists', () {
      const withSplit = GoboWheel(
        name: 'Gobo Wheel 1',
        wheelIndex: 1,
        slots: [],
        selectChannelKey: 'gobo1',
        rotationChannelKey: 'gobo1rot',
      );
      expect(withSplit.hasSplitChannels, isTrue);

      const withoutSplit = GoboWheel(
        name: 'Gobo Wheel 1',
        wheelIndex: 1,
        slots: [],
        selectChannelKey: 'gobo1',
      );
      expect(withoutSplit.hasSplitChannels, isFalse);
    });

    test('toJson/fromJson round-trips', () {
      final original = _makeWheel(gobos: 3);
      final json = original.toJson();
      final restored = GoboWheel.fromJson(json);

      expect(restored.name, 'Gobo Wheel 1');
      expect(restored.wheelIndex, 1);
      expect(restored.slots.length, 4);
      expect(restored.isAnimationWheel, isFalse);
    });
  });

  group('GoboControlMode', () {
    test('enum has three modes', () {
      expect(GoboControlMode.values.length, 3);
      expect(GoboControlMode.values,
          contains(GoboControlMode.indexed));
      expect(GoboControlMode.values, contains(GoboControlMode.rotate));
      expect(GoboControlMode.values, contains(GoboControlMode.shake));
    });
  });

  group('GoboModeDefinition', () {
    test('valueToDmx for index mode (0-360 degrees)', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 0,
        dmxEnd: 255,
        unit: 'degrees',
        minValue: 0,
        maxValue: 360,
      );

      expect(mode.valueToDmx(0), 0);
      expect(mode.valueToDmx(180), 128);
      expect(mode.valueToDmx(360), 255);
    });

    test('valueToDmx clamps out-of-range values', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 0,
        dmxEnd: 255,
        minValue: 0,
        maxValue: 100,
      );

      expect(mode.valueToDmx(-10), 0);
      expect(mode.valueToDmx(200), 255);
    });

    test('dmxToValue reverses valueToDmx', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.indexed,
        dmxStart: 0,
        dmxEnd: 255,
        unit: 'degrees',
        minValue: 0,
        maxValue: 360,
      );

      expect(mode.dmxToValue(0), 0);
      expect(mode.dmxToValue(128), closeTo(180, 1));
      expect(mode.dmxToValue(255), 360);
    });

    test('valueToDmx for partial DMX range', () {
      const mode = GoboModeDefinition(
        mode: GoboControlMode.rotate,
        dmxStart: 128,
        dmxEnd: 191,
        unit: 'percent',
        minValue: 0,
        maxValue: 100,
        bidirectional: true,
      );

      expect(mode.valueToDmx(0), 128);
      expect(mode.valueToDmx(50), 160);
      expect(mode.valueToDmx(100), 191);
    });

    test('toJson/fromJson round-trips', () {
      const original = GoboModeDefinition(
        mode: GoboControlMode.rotate,
        dmxStart: 64,
        dmxEnd: 127,
        unit: 'percent',
        minValue: 0,
        maxValue: 100,
        bidirectional: true,
        onSelectChannel: false,
      );

      final json = original.toJson();
      final restored = GoboModeDefinition.fromJson(json);

      expect(restored.mode, GoboControlMode.rotate);
      expect(restored.dmxStart, 64);
      expect(restored.dmxEnd, 127);
      expect(restored.bidirectional, isTrue);
      expect(restored.onSelectChannel, isFalse);
    });
  });

  group('GdtfImageExtractor', () {
    test('extractImages returns empty map for non-ZIP data', () {
      final extractor = GdtfImageExtractor();
      final result = extractor.extractImages([0, 1, 2, 3]);
      expect(result, isEmpty);
    });

    test('listFiles returns empty for non-ZIP data', () {
      final extractor = GdtfImageExtractor();
      final result = extractor.listFiles([0, 1, 2, 3]);
      expect(result, isEmpty);
    });

    test('linkImagesToWheels returns 0 when no images', () {
      final extractor = GdtfImageExtractor();
      final wheels = [
        GoboWheel(
          name: 'Test',
          wheelIndex: 1,
          slots: [
            const GoboSlot(
              name: 'Star',
              type: GoboSlotType.gobo,
              slotIndex: 1,
              mediaFileName: 'star.png',
            ),
          ],
        ),
      ];

      final linked = extractor.linkImagesToWheels(wheels, {});
      expect(linked, 0);
    });

    test('linkImagesToWheels matches images to slots', () {
      final extractor = GdtfImageExtractor();
      final wheels = [
        GoboWheel(
          name: 'Gobo Wheel',
          wheelIndex: 1,
          slots: [
            const GoboSlot(
              name: 'Open',
              type: GoboSlotType.open,
              slotIndex: 0,
            ),
            const GoboSlot(
              name: 'Star',
              type: GoboSlotType.gobo,
              slotIndex: 1,
              mediaFileName: 'star.png',
            ),
            const GoboSlot(
              name: 'Breakup',
              type: GoboSlotType.gobo,
              slotIndex: 2,
              mediaFileName: 'breakup.png',
            ),
          ],
        ),
      ];

      final images = {
        'star.png': Uint8List.fromList([1, 2, 3]),
        'breakup.png': Uint8List.fromList([4, 5, 6]),
      };

      final linked = extractor.linkImagesToWheels(wheels, images);
      expect(linked, 2);
      expect(wheels[0].slots[0].hasImage, isFalse); // Open — no image
      expect(wheels[0].slots[1].hasImage, isTrue);
      expect(wheels[0].slots[2].hasImage, isTrue);
      expect(wheels[0].slots[1].imageBytes, [1, 2, 3]);
    });

    test('linkImagesToWheels does case-insensitive match', () {
      final extractor = GdtfImageExtractor();
      final wheels = [
        GoboWheel(
          name: 'Gobo Wheel',
          wheelIndex: 1,
          slots: [
            const GoboSlot(
              name: 'Star',
              type: GoboSlotType.gobo,
              slotIndex: 0,
              mediaFileName: 'Star.PNG',
            ),
          ],
        ),
      ];

      final images = {
        'star.png': Uint8List.fromList([1, 2, 3]),
      };

      final linked = extractor.linkImagesToWheels(wheels, images);
      expect(linked, 1);
    });
  });

  group('GdtfFixtureDefinition.toGoboWheels', () {
    test('extracts gobo wheels from GDTF definition', () {
      const def = GdtfFixtureDefinition(
        name: 'MAC Viper',
        manufacturer: 'Martin',
        modes: [],
        wheels: [
          GdtfWheel(name: 'Color Wheel', slots: [
            GdtfWheelSlot(name: 'Open', color: 'FFFFFF'),
            GdtfWheelSlot(name: 'Red', color: 'FF0000'),
          ]),
          GdtfWheel(name: 'Gobo Wheel 1', slots: [
            GdtfWheelSlot(name: 'Open'),
            GdtfWheelSlot(name: 'Star', mediaFileName: 'star.png'),
            GdtfWheelSlot(name: 'Breakup', mediaFileName: 'breakup.png'),
          ]),
          GdtfWheel(name: 'Gobo Wheel 2', slots: [
            GdtfWheelSlot(name: 'Open'),
            GdtfWheelSlot(name: 'Spiral', mediaFileName: 'spiral.png'),
          ]),
        ],
      );

      final goboWheels = def.toGoboWheels();

      expect(goboWheels.length, 2); // Color wheel excluded
      expect(goboWheels[0].name, 'Gobo Wheel 1');
      expect(goboWheels[0].wheelIndex, 1);
      expect(goboWheels[0].slots.length, 3);
      expect(goboWheels[0].slots[0].isOpen, isTrue);
      expect(goboWheels[0].slots[1].name, 'Star');
      expect(goboWheels[0].slots[1].mediaFileName, 'star.png');
      expect(goboWheels[1].name, 'Gobo Wheel 2');
      expect(goboWheels[1].wheelIndex, 2);
    });

    test('identifies animation wheels', () {
      const def = GdtfFixtureDefinition(
        name: 'Sharpy',
        manufacturer: 'Clay Paky',
        modes: [],
        wheels: [
          GdtfWheel(name: 'Animation Wheel', slots: [
            GdtfWheelSlot(name: 'Open'),
            GdtfWheelSlot(name: 'Flame'),
          ]),
        ],
      );

      final goboWheels = def.toGoboWheels();
      expect(goboWheels.length, 1);
      expect(goboWheels[0].isAnimationWheel, isTrue);
      expect(goboWheels[0].slots[1].type, GoboSlotType.animationWheel);
    });

    test('returns empty list when no gobo wheels exist', () {
      const def = GdtfFixtureDefinition(
        name: 'Color Wash',
        manufacturer: 'Generic',
        modes: [],
        wheels: [
          GdtfWheel(name: 'Color Wheel', slots: [
            GdtfWheelSlot(name: 'Red', color: 'FF0000'),
            GdtfWheelSlot(name: 'Blue', color: '0000FF'),
          ]),
        ],
      );

      expect(def.toGoboWheels(), isEmpty);
    });
  });

  group('GdtfShareEntry', () {
    test('fromJson parses API response', () {
      final json = {
        'rid': 12345,
        'fixture': 'MAC Viper Performance',
        'manufacturer': 'Martin',
        'revision': '1.2',
        'filesize': 245000,
        'rating': 4.2,
        'version': '1.2',
        'uploader': 'Manuf.',
        'creator': 'martin_official',
        'uuid': 'abc-123',
        'creationDate': 1672531200,
        'lastModified': 1672531200,
        'modes': [
          {'name': 'Standard', 'dmxFootprint': 38},
        ],
      };

      final entry = GdtfShareEntry.fromJson(json);
      expect(entry.rid, 12345);
      expect(entry.fixture, 'MAC Viper Performance');
      expect(entry.manufacturer, 'Martin');
      expect(entry.isManufacturerUploaded, isTrue);
      expect(entry.modes.length, 1);
      expect(entry.modes[0].dmxFootprint, 38);
    });

    test('isManufacturerUploaded detects community uploads', () {
      final community = GdtfShareEntry.fromJson({
        'rid': 1,
        'fixture': 'Test',
        'manufacturer': 'Test',
        'uploader': 'User',
      });
      expect(community.isManufacturerUploaded, isFalse);
    });
  });

  group('GdtfShareClient filtering', () {
    final entries = [
      GdtfShareEntry.fromJson({
        'rid': 1,
        'fixture': 'MAC Viper',
        'manufacturer': 'Martin',
        'uploader': 'Manuf.',
      }),
      GdtfShareEntry.fromJson({
        'rid': 2,
        'fixture': 'Intimidator Spot 375Z',
        'manufacturer': 'Chauvet',
        'uploader': 'Manuf.',
      }),
      GdtfShareEntry.fromJson({
        'rid': 3,
        'fixture': 'Budget Mover',
        'manufacturer': 'NoName',
        'uploader': 'User',
      }),
    ];

    test('filterByManufacturer is case-insensitive', () {
      final result = GdtfShareClient.filterByManufacturer(entries, 'martin');
      expect(result.length, 1);
      expect(result[0].fixture, 'MAC Viper');
    });

    test('filterByName matches partial name', () {
      final result = GdtfShareClient.filterByName(entries, 'viper');
      expect(result.length, 1);
    });

    test('filterManufacturerUploaded excludes community', () {
      final result = GdtfShareClient.filterManufacturerUploaded(entries);
      expect(result.length, 2);
      expect(result.every((e) => e.isManufacturerUploaded), isTrue);
    });

    test('priorityManufacturers includes key brands', () {
      expect(GdtfShareClient.priorityManufacturers, contains('Robe'));
      expect(GdtfShareClient.priorityManufacturers, contains('Martin'));
      expect(GdtfShareClient.priorityManufacturers, contains('ETC'));
      expect(GdtfShareClient.priorityManufacturers, contains('Clay Paky'));
    });
  });
}
