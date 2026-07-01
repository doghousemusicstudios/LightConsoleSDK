import 'gobo_slot.dart';

/// A gobo wheel on a lighting fixture, parsed from GDTF or OFL data.
///
/// Most moving-head fixtures have 1-2 gobo wheels. Each wheel is a
/// physical carousel holding 5-9 gobo patterns plus an "open" slot.
///
/// The wheel connects to one or more DMX channels:
/// - A **select** channel that chooses which slot is in the beam
/// - An optional **rotation** channel for index angle, spin speed, or shake
///
/// Some fixtures interleave select + mode on a single channel (Pattern A),
/// while others split them across two channels (Pattern B). The
/// [GoboModeDefinition] captures this per-fixture variation.
class GoboWheel {
  /// Display name from GDTF/OFL (e.g., "Gobo Wheel 1", "Fixed Gobos").
  final String name;

  /// Which wheel this is (1-based). Most fixtures have 1-2 wheels.
  final int wheelIndex;

  /// Ordered list of gobo slots on this wheel, including the "open" slot.
  final List<GoboSlot> slots;

  /// DMX channel key for gobo selection (links to fixture definition).
  /// Null if the wheel is informational only (e.g., from OFL metadata
  /// without a resolved DMX channel).
  final String? selectChannelKey;

  /// DMX channel key for gobo rotation/index (separate from select).
  /// Null for fixtures that interleave mode on the select channel.
  final String? rotationChannelKey;

  /// Mode definitions describing how index/rotate/shake map to DMX.
  /// Empty list if mode information isn't available from the source data.
  final List<GoboModeDefinition> modes;

  /// Whether this is an animation wheel (continuous rotating texture)
  /// rather than a standard indexed gobo wheel.
  final bool isAnimationWheel;

  const GoboWheel({
    required this.name,
    required this.wheelIndex,
    required this.slots,
    this.selectChannelKey,
    this.rotationChannelKey,
    this.modes = const [],
    this.isAnimationWheel = false,
  });

  /// All slots that are actual gobos (not open/blank).
  List<GoboSlot> get goboSlots =>
      slots.where((s) => s.type != GoboSlotType.open).toList();

  /// The open (no gobo) slot, if present.
  GoboSlot? get openSlot =>
      slots.where((s) => s.type == GoboSlotType.open).firstOrNull;

  /// Whether any slot has an embedded image.
  bool get hasImages => slots.any((s) => s.imageBytes != null);

  /// Number of actual gobo patterns (excluding open slot).
  int get goboCount => goboSlots.length;

  /// Whether this wheel has separate select and rotation channels.
  bool get hasSplitChannels => rotationChannelKey != null;

  Map<String, dynamic> toJson() => {
        'name': name,
        'wheelIndex': wheelIndex,
        'slots': slots.map((s) => s.toJson()).toList(),
        if (selectChannelKey != null) 'selectChannelKey': selectChannelKey,
        if (rotationChannelKey != null)
          'rotationChannelKey': rotationChannelKey,
        if (modes.isNotEmpty) 'modes': modes.map((m) => m.toJson()).toList(),
        'isAnimationWheel': isAnimationWheel,
      };

  factory GoboWheel.fromJson(Map<String, dynamic> json) => GoboWheel(
        name: json['name'] as String? ?? '',
        wheelIndex: json['wheelIndex'] as int? ?? 1,
        slots: (json['slots'] as List?)
                ?.map((s) => GoboSlot.fromJson(s as Map<String, dynamic>))
                .toList() ??
            [],
        selectChannelKey: json['selectChannelKey'] as String?,
        rotationChannelKey: json['rotationChannelKey'] as String?,
        modes: (json['modes'] as List?)
                ?.map((m) =>
                    GoboModeDefinition.fromJson(m as Map<String, dynamic>))
                .toList() ??
            [],
        isAnimationWheel: json['isAnimationWheel'] as bool? ?? false,
      );
}

/// How the gobo can be controlled once selected.
enum GoboControlMode {
  /// Fixed angle — gobo is stationary at a specific rotation.
  indexed,

  /// Continuous spin at a given speed and direction.
  rotate,

  /// Rapid oscillation back and forth.
  shake,
}

/// Describes how a specific control mode maps to DMX values.
///
/// A fixture might encode index/rotate/shake as different DMX ranges
/// on the same channel, or on a dedicated rotation channel.
class GoboModeDefinition {
  final GoboControlMode mode;

  /// DMX range start for this mode (0-255).
  final int dmxStart;

  /// DMX range end for this mode (0-255).
  final int dmxEnd;

  /// Human-readable unit for the parameter value.
  /// - 'degrees' for index mode (0-360)
  /// - 'percent' for rotate speed (0-100, with direction)
  /// - 'percent' for shake frequency (0-100)
  final String unit;

  /// Minimum user-facing value (e.g., 0 degrees, 0% speed).
  final double minValue;

  /// Maximum user-facing value (e.g., 360 degrees, 100% speed).
  final double maxValue;

  /// For rotate mode: whether the DMX range includes both CW and CCW.
  /// If true, midpoint of the DMX range is "stopped", below is CW, above is CCW.
  final bool bidirectional;

  /// Whether this mode lives on the select channel (interleaved)
  /// or on a separate rotation channel.
  final bool onSelectChannel;

  const GoboModeDefinition({
    required this.mode,
    required this.dmxStart,
    required this.dmxEnd,
    this.unit = 'percent',
    this.minValue = 0,
    this.maxValue = 100,
    this.bidirectional = false,
    this.onSelectChannel = true,
  });

  /// Convert a user-facing value (angle, speed, frequency) to a DMX value.
  int valueToDmx(double value) {
    if (maxValue == minValue) return dmxStart;
    final clamped = value.clamp(minValue, maxValue);
    final normalized = (clamped - minValue) / (maxValue - minValue);
    return (dmxStart + normalized * (dmxEnd - dmxStart)).round().clamp(0, 255);
  }

  /// Convert a DMX value to a user-facing value.
  double dmxToValue(int dmx) {
    if (dmxEnd == dmxStart) return minValue;
    final clamped = dmx.clamp(dmxStart, dmxEnd);
    final normalized = (clamped - dmxStart) / (dmxEnd - dmxStart);
    return minValue + normalized * (maxValue - minValue);
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'dmxStart': dmxStart,
        'dmxEnd': dmxEnd,
        'unit': unit,
        'minValue': minValue,
        'maxValue': maxValue,
        'bidirectional': bidirectional,
        'onSelectChannel': onSelectChannel,
      };

  factory GoboModeDefinition.fromJson(Map<String, dynamic> json) =>
      GoboModeDefinition(
        mode: GoboControlMode.values.firstWhere(
          (m) => m.name == json['mode'],
          orElse: () => GoboControlMode.indexed,
        ),
        dmxStart: json['dmxStart'] as int? ?? 0,
        dmxEnd: json['dmxEnd'] as int? ?? 255,
        unit: json['unit'] as String? ?? 'percent',
        minValue: (json['minValue'] as num?)?.toDouble() ?? 0,
        maxValue: (json['maxValue'] as num?)?.toDouble() ?? 100,
        bidirectional: json['bidirectional'] as bool? ?? false,
        onSelectChannel: json['onSelectChannel'] as bool? ?? true,
      );
}
