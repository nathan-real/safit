import 'dart:typed_data';

/// Contenu d'un message « Heart Rate Measurement » (caractéristique Bluetooth
/// standard 0x2A37), envoyé environ une fois par seconde par la ceinture.
class HeartRateMeasurement {
  const HeartRateMeasurement({required this.bpm, this.rrIntervalsMs = const []});

  /// FC, ou null si la ceinture ne mesure rien (pas de contact avec la peau).
  final int? bpm;

  /// Durées entre battements (ms) depuis le message précédent.
  final List<int> rrIntervalsMs;

  /// Décode les octets reçus. Renvoie null si le message est incomplet.
  ///
  /// Octet 0 : options. Bit 0 = FC sur 2 octets, bit 2 = contact peau géré,
  /// bit 1 = contact détecté, bit 3 = énergie présente, bit 4 = RR présents.
  static HeartRateMeasurement? parse(Uint8List bytes) {
    if (bytes.length < 2) return null;
    final data = ByteData.sublistView(bytes);
    final flags = bytes[0];
    final wideBpm = flags & 0x01 != 0;
    final contactLost = flags & 0x04 != 0 && flags & 0x02 == 0;
    final hasEnergy = flags & 0x08 != 0;
    final hasRr = flags & 0x10 != 0;

    var offset = wideBpm ? 3 : 2;
    if (bytes.length < offset) return null;
    final bpm = wideBpm ? data.getUint16(1, Endian.little) : bytes[1];
    if (bpm == 0 || contactLost) return const HeartRateMeasurement(bpm: null);

    if (hasEnergy) offset += 2;
    final rr = <int>[];
    if (hasRr) {
      // Les RR sont exprimés en 1/1024 s.
      for (; offset + 2 <= bytes.length; offset += 2) {
        rr.add((data.getUint16(offset, Endian.little) * 1000 / 1024).round());
      }
    }
    return HeartRateMeasurement(bpm: bpm, rrIntervalsMs: rr);
  }
}
