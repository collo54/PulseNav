import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/app_remote_config.dart';

void main() {
  // Requirements 5.4, 5.6, 5.14, 5.15, 5.16
  final file = File('../remoteconfig.template.json');

  Map<String, Object?> templateValues() {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final params = json['parameters'] as Map<String, dynamic>;
    final out = <String, Object?>{};
    params.forEach((key, raw) {
      final p = raw as Map<String, dynamic>;
      final v = (p['defaultValue'] as Map<String, dynamic>)['value'] as String;
      out[key] = switch (p['valueType']) {
        'NUMBER' => num.parse(v) is int && !v.contains('.')
            ? int.parse(v)
            : num.parse(v),
        'BOOLEAN' => v == 'true',
        _ => v,
      };
    });
    return out;
  }

  test('template has exactly the 9 keys', () {
    expect(
      templateValues().keys.toSet(),
      const AppRemoteConfig().toJson().keys.toSet(),
    );
  });

  test('values equal compiled defaults except cloud_fallback_model', () {
    final values = templateValues();
    final defaults = const AppRemoteConfig().toJson();
    for (final key in defaults.keys) {
      if (key == 'cloud_fallback_model') continue;
      expect(values[key], defaults[key], reason: key);
    }
    expect(values['cloud_fallback_model'], 'gemini-3.5-flash-lite');
    expect(AppRemoteConfig.defaultCloudFallbackModel, 'gemini-3.8-flash');
  });

  test('morse_unit_ms is 250 in the template and the compiled default', () {
    expect(templateValues()['morse_unit_ms'], 250);
    expect(const AppRemoteConfig().morseUnitMs, 250);
    expect(AppRemoteConfig.fromJson(const {}).morseUnitMs, 250);
    expect(AppRemoteConfig.fromRemote(const {}).morseUnitMs, 250);
    expect(AppRemoteConfig.fromRemote({'morse_unit_ms': 'x'}).morseUnitMs, 250);
  });

  test('gemini-3.5-flash-lite passes the fromRemote allow-list', () {
    final parsed = AppRemoteConfig.fromRemote(templateValues());
    expect(parsed.cloudFallbackModel, 'gemini-3.5-flash-lite');
    expect(
      parsed.copyWith(cloudFallbackModel: 'gemini-3.8-flash'),
      const AppRemoteConfig(),
    );
  });
}
