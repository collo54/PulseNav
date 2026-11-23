import 'json_helpers.dart';

enum AlignmentState { none, near, locked }

enum MorseSymbol { dot, dash, gap, idle }

/// Normalized ROI rectangle (all edges in 0..1).
class RoiRect {
  final double left, top, right, bottom;
  const RoiRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  static const RoiRect empty = RoiRect(left: 0, top: 0, right: 0, bottom: 0);

  /// Strict: null unless all four edges are finite numbers in [0..1].
  static RoiRect? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final vals = <double>[];
    for (final k in const ['left', 'top', 'right', 'bottom']) {
      final v = raw[k];
      if (v is! num || !v.toDouble().isFinite) return null;
      final d = v.toDouble();
      if (d < 0 || d > 1) return null;
      vals.add(d);
    }
    return RoiRect(
      left: vals[0],
      top: vals[1],
      right: vals[2],
      bottom: vals[3],
    );
  }

  factory RoiRect.fromJson(Map<String, dynamic> json) => RoiRect(
        left: readDouble(json['left'], fallback: 0, min: 0, max: 1),
        top: readDouble(json['top'], fallback: 0, min: 0, max: 1),
        right: readDouble(json['right'], fallback: 0, min: 0, max: 1),
        bottom: readDouble(json['bottom'], fallback: 0, min: 0, max: 1),
      );

  Map<String, dynamic> toJson() =>
      {'left': left, 'top': top, 'right': right, 'bottom': bottom};

  RoiRect copyWith({
    double? left,
    double? top,
    double? right,
    double? bottom,
  }) =>
      RoiRect(
        left: left ?? this.left,
        top: top ?? this.top,
        right: right ?? this.right,
        bottom: bottom ?? this.bottom,
      );

  @override
  bool operator ==(Object other) =>
      other is RoiRect &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'RoiRect($left, $top, $right, $bottom)';
}

/// One `"frame"` event from the telemetry EventChannel.
class TelemetryFrame {
  final double fingerX, fingerY; // 0..1
  final RoiRect roi;
  final String ocrSnippet;
  final AlignmentState alignment;
  final MorseSymbol symbol;
  final String activeChar;
  final int timestampMs;

  /// False when native tracking reports the hand lost (absent on the wire means true).
  final bool tracking;

  const TelemetryFrame({
    required this.fingerX,
    required this.fingerY,
    required this.roi,
    required this.ocrSnippet,
    required this.alignment,
    required this.symbol,
    required this.activeChar,
    required this.timestampMs,
    this.tracking = true,
  });

  /// Strict parser for the live stream. Returns null for anything that is not a
  /// well-formed `"frame"` event: wrong type, missing or wrong-typed keys,
  /// finger X or Y outside [0..1] (or NaN), unknown alignment or symbol,
  /// or a negative timestamp. Never throws.
  static TelemetryFrame? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      if (raw['type'] != 'frame') return null;
      final x = raw['fingerX'];
      final y = raw['fingerY'];
      if (x is! num || y is! num) return null;
      final fx = x.toDouble(), fy = y.toDouble();
      if (!fx.isFinite || !fy.isFinite) return null;
      if (fx < 0 || fx > 1 || fy < 0 || fy > 1) return null;
      final roi = RoiRect.tryParse(raw['roi']);
      if (roi == null) return null;
      final ocr = raw['ocr'];
      final ch = raw['char'];
      if (ocr is! String || ch is! String) return null;
      final alignment = readEnumOrNull(raw['alignment'], AlignmentState.values);
      final symbol = readEnumOrNull(raw['symbol'], MorseSymbol.values);
      if (alignment == null || symbol == null) return null;
      final ts = raw['ts'];
      if (ts is! int || ts < 0) return null;
      final tr = raw['tracking'];
      if (tr != null && tr is! bool) return null;
      return TelemetryFrame(
        fingerX: fx,
        fingerY: fy,
        roi: roi,
        ocrSnippet: ocr,
        alignment: alignment,
        symbol: symbol,
        activeChar: ch,
        timestampMs: ts,
        tracking: tr ?? true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Tolerant parser: wrong-typed or missing fields take defaults, numbers clamp.
  factory TelemetryFrame.fromJson(Map<String, dynamic> json) {
    final roi = json['roi'];
    return TelemetryFrame(
      fingerX: readDouble(json['fingerX'], fallback: 0, min: 0, max: 1),
      fingerY: readDouble(json['fingerY'], fallback: 0, min: 0, max: 1),
      roi: roi is Map
          ? RoiRect.fromJson(Map<String, dynamic>.from(roi))
          : RoiRect.empty,
      ocrSnippet: readString(json['ocr'], fallback: ''),
      alignment: readEnum(
        json['alignment'],
        AlignmentState.values,
        AlignmentState.none,
      ),
      symbol: readEnum(json['symbol'], MorseSymbol.values, MorseSymbol.idle),
      activeChar: readString(json['char'], fallback: ''),
      timestampMs: readInt(json['ts'], fallback: 0, min: 0),
      tracking: json['tracking'] is bool ? json['tracking'] as bool : true,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': 'frame',
        'fingerX': fingerX,
        'fingerY': fingerY,
        'roi': roi.toJson(),
        'ocr': ocrSnippet,
        'alignment': alignment.name,
        'symbol': symbol.name,
        'char': activeChar,
        'ts': timestampMs,
        'tracking': tracking,
      };

  TelemetryFrame copyWith({
    double? fingerX,
    double? fingerY,
    RoiRect? roi,
    String? ocrSnippet,
    AlignmentState? alignment,
    MorseSymbol? symbol,
    String? activeChar,
    int? timestampMs,
    bool? tracking,
  }) =>
      TelemetryFrame(
        fingerX: fingerX ?? this.fingerX,
        fingerY: fingerY ?? this.fingerY,
        roi: roi ?? this.roi,
        ocrSnippet: ocrSnippet ?? this.ocrSnippet,
        alignment: alignment ?? this.alignment,
        symbol: symbol ?? this.symbol,
        activeChar: activeChar ?? this.activeChar,
        timestampMs: timestampMs ?? this.timestampMs,
        tracking: tracking ?? this.tracking,
      );

  @override
  bool operator ==(Object other) =>
      other is TelemetryFrame &&
      other.fingerX == fingerX &&
      other.fingerY == fingerY &&
      other.roi == roi &&
      other.ocrSnippet == ocrSnippet &&
      other.alignment == alignment &&
      other.symbol == symbol &&
      other.activeChar == activeChar &&
      other.timestampMs == timestampMs &&
      other.tracking == tracking;

  @override
  int get hashCode => Object.hash(
        fingerX,
        fingerY,
        roi,
        ocrSnippet,
        alignment,
        symbol,
        activeChar,
        timestampMs,
        tracking,
      );

  @override
  String toString() => 'TelemetryFrame(${toJson()})';
}
