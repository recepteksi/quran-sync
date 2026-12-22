import 'dart:typed_data';

import 'ogg_opus_reader.dart';

const _rate = 48000;
const _packetsPerChunk = 50; // about one second

/// Repackages the Ogg Opus file [ogg] as an MP4 (`audio/mp4`).
///
/// The sound is not touched: the same Opus packets, with a table that says
/// where each one is. Ogg has no such table, and WebKit guesses positions from
/// the average bit rate, seconds off in a long recording; with the table it
/// seeks exactly.
///
/// Throws a [FormatException] when [ogg] is not a complete Ogg file with one
/// mono or stereo Opus stream.
Uint8List oggOpusToMp4(Uint8List ogg) {
  final opus = OggOpus.parse(ogg);
  final packets = opus.packets;
  final ftyp = _box('ftyp', [
    _text('isom'),
    _u32([0x200]),
    _text('isomiso2mp41'),
  ]);
  // The offsets depend only on the size of moov, which they do not change.
  final sized = _moov(opus, 0);
  final dataSize = packets.fold(0, (sum, p) => sum + p.size);
  final dataStart = ftyp.length + sized.length + 8;
  final out = Uint8List(dataStart + dataSize);
  var at = 0;
  void put(Uint8List part) {
    out.setAll(at, part);
    at += part.length;
  }

  put(ftyp);
  put(_moov(opus, dataStart));
  put(_u32([dataSize + 8]));
  put(_text('mdat'));
  for (final p in packets) {
    p.pieces.forEach(put);
  }
  return out;
}

Uint8List _moov(OggOpus opus, int dataStart) {
  final packets = opus.packets;
  final total = packets.fold(0, (sum, p) => sum + p.samples);
  final played = opus.playedSamples;
  const matrix = [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000];

  final durations = <int>[]; // run lengths: count, samples
  for (final p in packets) {
    if (durations.isNotEmpty && durations.last == p.samples) {
      durations[durations.length - 2]++;
    } else {
      durations.addAll([1, p.samples]);
    }
  }
  final offsets = <int>[];
  var offset = dataStart;
  for (var i = 0; i < packets.length; i++) {
    if (i % _packetsPerChunk == 0) offsets.add(offset);
    offset += packets[i].size;
  }
  final full = packets.length ~/ _packetsPerChunk;
  final rest = packets.length % _packetsPerChunk;
  final chunks = [
    if (full > 0) ...[1, _packetsPerChunk, 1],
    if (rest > 0) ...[full + 1, rest, 1],
  ];

  final entry = _box('Opus', [
    _u32([0, 1, 0, 0]),
    _u16([opus.channels, 16, 0, 0]),
    _u32([_rate << 16]),
    _box('dOps', [
      Uint8List.fromList([0, opus.channels]),
      _u16([opus.preSkip]),
      _u32([opus.inputSampleRate]),
      _u16([opus.outputGain]),
      Uint8List(1),
    ]),
  ]);
  final table = _box('stbl', [
    _box('stsd', [
      _u32([0, 1]),
      entry,
    ]),
    _box('stts', [
      _u32([0, durations.length ~/ 2, ...durations]),
    ]),
    _box('stsc', [
      _u32([0, chunks.length ~/ 3, ...chunks]),
    ]),
    _box('stsz', [
      _u32([0, 0, packets.length, for (final p in packets) p.size]),
    ]),
    _box('stco', [
      _u32([0, offsets.length, ...offsets]),
    ]),
    // Opus needs 80 ms of sound before a seek point to settle.
    _box('sgpd', [
      _u32([0x01000000]),
      _text('roll'),
      _u32([2, 1]),
      _u16([-4]),
    ]),
    _box('sbgp', [
      _u32([0]),
      _text('roll'),
      _u32([1, packets.length, 1]),
    ]),
  ]);
  return _box('moov', [
    _box('mvhd', [
      _u32([0, 0, 0, _rate, played, 0x10000]),
      _u16([0x100, 0]),
      _u32([0, 0, ...matrix, 0, 0, 0, 0, 0, 0, 2]),
    ]),
    _box('trak', [
      _box('tkhd', [
        _u32([3, 0, 0, 1, 0, played, 0, 0]),
        _u16([0, 0, 0x100, 0]),
        _u32([...matrix, 0, 0]),
      ]),
      // Skips the encoder's lead-in and leaves out the padding at the end.
      _box('edts', [
        _box('elst', [
          _u32([0, 1, played, opus.preSkip, 0x10000]),
        ]),
      ]),
      _box('mdia', [
        _box('mdhd', [
          _u32([0, 0, 0, _rate, total]),
          _u16([0x55c4, 0]), // language: undetermined
        ]),
        _box('hdlr', [
          _u32([0, 0]),
          _text('soun'),
          _u32([0, 0, 0]),
          Uint8List(1),
        ]),
        _box('minf', [
          _box('smhd', [
            _u32([0, 0]),
          ]),
          _box('dinf', [
            _box('dref', [
              _u32([0, 1]),
              _box('url ', [
                _u32([1]),
              ]),
            ]),
          ]),
          table,
        ]),
      ]),
    ]),
  ]);
}

Uint8List _box(String type, List<Uint8List> parts) {
  final size = parts.fold(8, (sum, p) => sum + p.length);
  final out = Uint8List(size);
  ByteData.sublistView(out).setUint32(0, size);
  out.setAll(4, type.codeUnits);
  var at = 8;
  for (final p in parts) {
    out.setAll(at, p);
    at += p.length;
  }
  return out;
}

Uint8List _text(String s) => Uint8List.fromList(s.codeUnits);

Uint8List _u32(List<int> values) {
  final data = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    data.setUint32(i * 4, values[i]);
  }
  return data.buffer.asUint8List();
}

Uint8List _u16(List<int> values) {
  final data = ByteData(values.length * 2);
  for (var i = 0; i < values.length; i++) {
    data.setUint16(i * 2, values[i] & 0xffff);
  }
  return data.buffer.asUint8List();
}
