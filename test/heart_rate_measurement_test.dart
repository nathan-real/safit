import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:safit/services/ble/heart_rate_measurement.dart';

HeartRateMeasurement? _parse(List<int> bytes) =>
    HeartRateMeasurement.parse(Uint8List.fromList(bytes));

void main() {
  test('FC et deux intervalles RR, convertis de 1/1024 s en ms', () {
    // 0x0400 = 1024 -> 1000 ms ; 0x0333 = 819 -> 800 ms.
    final m = _parse([0x10, 72, 0x00, 0x04, 0x33, 0x03])!;
    expect(m.bpm, 72);
    expect(m.rrIntervalsMs, [1000, 800]);
  });

  test('FC seule', () {
    final m = _parse([0x00, 150])!;
    expect(m.bpm, 150);
    expect(m.rrIntervalsMs, isEmpty);
  });

  test('FC sur 2 octets, énergie ignorée, puis RR', () {
    final m = _parse([0x19, 0x2C, 0x01, 0xFF, 0xFF, 0x00, 0x02])!;
    expect(m.bpm, 300);
    expect(m.rrIntervalsMs, [500]);
  });

  test('Sans contact avec la peau ou FC à 0 : pas de mesure', () {
    expect(_parse([0x04, 80])!.bpm, isNull);
    expect(_parse([0x06, 80])!.bpm, 80);
    expect(_parse([0x00, 0])!.bpm, isNull);
  });

  test('Message incomplet ignoré', () {
    expect(_parse([]), isNull);
    expect(_parse([0x10]), isNull);
    expect(_parse([0x01, 72]), isNull);
    // RR coupé en deux : la FC reste valable.
    expect(_parse([0x10, 72, 0x00])!.rrIntervalsMs, isEmpty);
  });
}
