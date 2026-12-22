import 'dart:typed_data';

/// One Opus packet: where it lies in the source and how long it sounds.
class OggOpusPacket {
  /// A packet made of the given byte [pieces], lasting [samples] at 48 kHz.
  const OggOpusPacket(this.pieces, this.samples);

  /// The packet's bytes, as views into the source (more than one when the
  /// packet runs over a page boundary).
  final List<Uint8List> pieces;

  /// Length in samples at 48 kHz.
  final int samples;

  /// Size in bytes.
  int get size => pieces.fold(0, (sum, p) => sum + p.length);
}

/// An Ogg Opus file taken apart (RFC 3533 and RFC 7845).
class OggOpus {
  OggOpus._(this.channels, this.preSkip, this.inputSampleRate, this.outputGain,
      this.packets, this._endGranule);

  /// Number of channels, 1 or 2.
  final int channels;

  /// Samples at 48 kHz to drop from the start of the decoded sound.
  final int preSkip;

  /// The sample rate of the original recording (information only).
  final int inputSampleRate;

  /// Gain to apply when decoding, in 1/256 dB.
  final int outputGain;

  /// The audio packets in order.
  final List<OggOpusPacket> packets;

  final int _endGranule;

  /// Samples at 48 kHz that are heard: without [preSkip] and the end padding.
  int get playedSamples {
    final decoded = packets.fold(0, (sum, p) => sum + p.samples);
    final end =
        _endGranule > 0 && _endGranule < decoded ? _endGranule : decoded;
    return end > preSkip ? end - preSkip : 0;
  }

  /// Reads [bytes]. Throws a [FormatException] when they are not a complete
  /// Ogg file with one mono or stereo Opus stream.
  factory OggOpus.parse(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    final packets = <OggOpusPacket>[];
    var open = <Uint8List>[];
    Uint8List? head;
    var headers = 0;
    int? serial;
    var endGranule = 0;
    var at = 0;
    while (at < bytes.length) {
      if (at + 27 > bytes.length || view.getUint32(at) != 0x4f676753) {
        throw FormatException('No Ogg page', null, at);
      }
      final segments = bytes[at + 26];
      var data = at + 27 + segments;
      if (data > bytes.length) throw FormatException('Cut Ogg page', null, at);
      serial ??= view.getUint32(at + 14, Endian.little);
      if (view.getUint32(at + 14, Endian.little) != serial) {
        throw FormatException('More than one Ogg stream', null, at);
      }
      final continued = bytes[at + 5] & 1 == 1;
      if (continued != open.isNotEmpty) {
        throw FormatException('Missing Ogg page', null, at);
      }
      // Two 32-bit halves: the web has no 64-bit integers.
      final low = view.getUint32(at + 6, Endian.little);
      final high = view.getUint32(at + 10, Endian.little);
      if (high != 0xffffffff) endGranule = high * 0x100000000 + low;
      var start = data;
      for (var i = 0; i < segments; i++) {
        final lacing = bytes[at + 27 + i];
        data += lacing;
        if (data > bytes.length) {
          throw FormatException('Cut Ogg page', null, at);
        }
        if (lacing == 255) continue;
        open.add(Uint8List.sublistView(bytes, start, data));
        start = data;
        if (headers == 0) {
          head = _join(open);
        } else if (headers > 1) {
          packets.add(OggOpusPacket(open, _samples(open)));
        }
        headers++;
        open = [];
      }
      if (start < data) open.add(Uint8List.sublistView(bytes, start, data));
      at = data;
    }
    if (open.isNotEmpty) throw const FormatException('Last packet is cut');
    if (head == null ||
        head.length < 19 ||
        String.fromCharCodes(head, 0, 8) != 'OpusHead') {
      throw const FormatException('Not an Opus stream');
    }
    if (head[18] != 0) {
      throw const FormatException('Only mono and stereo Opus are supported');
    }
    if (packets.isEmpty) throw const FormatException('No audio');
    final h = ByteData.sublistView(head);
    return OggOpus._(
      head[9],
      h.getUint16(10, Endian.little),
      h.getUint32(12, Endian.little),
      h.getInt16(16, Endian.little),
      packets,
      endGranule,
    );
  }

  static Uint8List _join(List<Uint8List> pieces) {
    final out = BytesBuilder(copy: false);
    pieces.forEach(out.add);
    return out.toBytes();
  }

  /// Length from the packet's first byte or two (RFC 6716, section 3.1).
  static int _samples(List<Uint8List> pieces) {
    final bytes = pieces.expand((p) => p).take(2).toList();
    if (bytes.isEmpty) throw const FormatException('Empty Opus packet');
    final config = bytes[0] >> 3;
    final frame = config < 12
        ? const [480, 960, 1920, 2880][config & 3]
        : config < 16
            ? const [480, 960][config & 1]
            : const [120, 240, 480, 960][config & 3];
    final code = bytes[0] & 3;
    if (code == 3 && bytes.length < 2) {
      throw const FormatException('Cut Opus packet');
    }
    final frames = code == 0
        ? 1
        : code == 3
            ? bytes[1] & 63
            : 2;
    return frame * frames;
  }
}
