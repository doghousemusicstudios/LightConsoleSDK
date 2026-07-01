/// GDTF Gobo Asset Extractor
///
/// Processes .gdtf files from a local directory, extracts gobo PNG images,
/// and organizes them into an asset structure for bundling with ShowUp.
///
/// Usage:
///   dart run tool/extract_gobo_assets.dart <input_dir> [output_dir]
///
/// Example:
///   dart run tool/extract_gobo_assets.dart ~/Downloads/gdtf_files ./gobo_assets
import 'dart:convert';
import 'dart:io';

import 'package:light_console_sdk/light_console_sdk.dart';

void main(List<String> args) async {
  if (args.isEmpty || args.contains('--help') || args.contains('-h')) {
    _printUsage();
    return;
  }

  final inputDir = Directory(args[0]);
  final outputDir = Directory(args.length > 1 ? args[1] : './gobo_assets');

  if (!inputDir.existsSync()) {
    stderr.writeln('Error: Input directory does not exist: ${inputDir.path}');
    exit(1);
  }

  print('GDTF Gobo Asset Extractor');
  print('========================');
  print('Input:  ${inputDir.path}');
  print('Output: ${outputDir.path}');
  print('');

  final gdtfFiles = inputDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.gdtf'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  if (gdtfFiles.isEmpty) {
    stderr.writeln('No .gdtf files found in ${inputDir.path}');
    exit(1);
  }

  print('Found ${gdtfFiles.length} .gdtf files');
  print('');

  final parser = GdtfParser();
  final extractor = GdtfImageExtractor();

  var fixturesProcessed = 0;
  var fixturesWithGobos = 0;
  var fixturesNoGobos = 0;
  var totalImages = 0;
  var totalSkipped = 0;
  final manifestFixtures = <Map<String, dynamic>>[];

  for (final file in gdtfFiles) {
    final fileName = file.uri.pathSegments.last;
    stdout.write('Processing $fileName ... ');

    try {
      final bytes = await file.readAsBytes();

      // Parse fixture definition
      final def = await parser.parse(file);
      if (def == null) {
        print('SKIP (parse failed)');
        continue;
      }

      fixturesProcessed++;

      // Extract gobo wheels
      final goboWheels = def.toGoboWheels();
      if (goboWheels.isEmpty) {
        print('OK (no gobo wheels)');
        fixturesNoGobos++;

        manifestFixtures.add({
          'manufacturer': def.manufacturer,
          'name': def.name,
          'gdtfFile': fileName,
          'wheels': <Map<String, dynamic>>[],
        });
        continue;
      }

      // Extract images from ZIP
      final images = extractor.extractImages(bytes);

      // Link images to wheel slots
      extractor.linkImagesToWheels(goboWheels, images);

      // Count skipped entries
      if (extractor.skippedEntries.isNotEmpty) {
        totalSkipped += extractor.skippedEntries.length;
      }

      // Save images to output directory
      final safeMfr = _safePath(def.manufacturer);
      final safeName = _safePath(def.name);
      final fixtureDir = Directory('${outputDir.path}/$safeMfr/$safeName');

      var fixtureImageCount = 0;
      final manifestWheels = <Map<String, dynamic>>[];

      for (final wheel in goboWheels) {
        final manifestSlots = <Map<String, dynamic>>[];

        for (final slot in wheel.slots) {
          final hasImage = slot.hasImage;

          if (hasImage) {
            if (!fixtureDir.existsSync()) {
              fixtureDir.createSync(recursive: true);
            }
            final safeSlotName = _safePath(slot.name);
            final imagePath = '$safeMfr/$safeName/$safeSlotName.png';
            final imageFile = File('${outputDir.path}/$imagePath');
            await imageFile.writeAsBytes(slot.imageBytes!);
            fixtureImageCount++;

            manifestSlots.add({
              'name': slot.name,
              'type': slot.type.name,
              'hasImage': true,
              'imagePath': imagePath,
              'slotIndex': slot.slotIndex,
            });
          } else {
            manifestSlots.add({
              'name': slot.name,
              'type': slot.type.name,
              'hasImage': false,
              'slotIndex': slot.slotIndex,
            });
          }
        }

        manifestWheels.add({
          'name': wheel.name,
          'wheelIndex': wheel.wheelIndex,
          'isAnimationWheel': wheel.isAnimationWheel,
          'slotCount': wheel.slots.length,
          'goboCount': wheel.goboCount,
          'slots': manifestSlots,
        });
      }

      totalImages += fixtureImageCount;
      if (fixtureImageCount > 0) fixturesWithGobos++;

      manifestFixtures.add({
        'manufacturer': def.manufacturer,
        'name': def.name,
        'gdtfFile': fileName,
        'wheels': manifestWheels,
      });

      final wheelSummary = goboWheels
          .map((w) => '${w.name}: ${w.goboCount} gobos')
          .join(', ');
      print('OK ($fixtureImageCount images, $wheelSummary)');

      if (extractor.skippedEntries.isNotEmpty) {
        print('  Skipped: ${extractor.skippedEntries.join(', ')}');
      }
    } catch (e) {
      print('ERROR: $e');
    }
  }

  // Write manifest
  if (!outputDir.existsSync()) {
    outputDir.createSync(recursive: true);
  }

  final manifest = {
    'generatedAt': DateTime.now().toIso8601String(),
    'toolVersion': '1.0.0',
    'fixtureCount': fixturesProcessed,
    'fixturesWithGobos': fixturesWithGobos,
    'fixturesNoGobos': fixturesNoGobos,
    'totalImages': totalImages,
    'totalSkipped': totalSkipped,
    'fixtures': manifestFixtures,
  };

  final manifestFile = File('${outputDir.path}/gobo_manifest.json');
  await manifestFile.writeAsString(
    const JsonEncoder.withIndent('  ').convert(manifest),
  );

  // Summary
  print('');
  print('========================');
  print('Summary');
  print('========================');
  print('Fixtures processed:    $fixturesProcessed');
  print('  With gobo images:    $fixturesWithGobos');
  print('  Without gobo wheels: $fixturesNoGobos');
  print('Total images extracted: $totalImages');
  if (totalSkipped > 0) {
    print('Entries skipped:       $totalSkipped (unsupported compression)');
  }
  print('Manifest:              ${manifestFile.path}');
  print('');
  print('To bundle with ShowUp, copy the output directory to:');
  print('  showup/packages/flutter-app/assets/gobos/');
}

/// Sanitize a string for use as a filesystem path component.
String _safePath(String name) {
  return name
      .replaceAll(RegExp(r'[^\w\s\-.]'), '')
      .replaceAll(RegExp(r'\s+'), '_')
      .trim();
}

void _printUsage() {
  print('''
GDTF Gobo Asset Extractor

Extracts gobo PNG images from GDTF fixture files and organizes them
into an asset structure for bundling with ShowUp.

Usage:
  dart run tool/extract_gobo_assets.dart <input_dir> [output_dir]

Arguments:
  input_dir   Directory containing .gdtf files
  output_dir  Output directory for extracted assets (default: ./gobo_assets)

Example:
  dart run tool/extract_gobo_assets.dart ~/Downloads/gdtf_files ./gobo_assets

How to get GDTF files:
  1. Go to https://gdtf-share.com and create a free account
  2. Search for fixtures by manufacturer (Martin, Chauvet, Robe, etc.)
  3. Download the .gdtf files for fixtures you want gobo images from
  4. Place them in a directory and run this script

Priority manufacturers (best gobo image coverage):
  - Robe (co-created GDTF standard, excellent coverage)
  - Martin (Companion app auto-syncs GDTF)
  - Clay Paky (official files with gobo images)
  - Chauvet Professional (manufacturer-uploaded)
  - ADJ / American DJ
  - Elation
  - ETC
  - Ayrton
  - GLP

Output structure:
  gobo_assets/
    gobo_manifest.json          <- Index of all extracted data
    Martin/
      MAC_Viper_Performance/
        Star.png
        Breakup.png
        ...
    Robe/
      Robin_600_LEDWash/
        ...
''');
}
