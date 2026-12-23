import 'dart:convert';
import 'dart:typed_data';

import 'package:ogg_opus_mp4/ogg_opus_mp4.dart';
import 'package:test/test.dart';

import 'ogg_builder.dart';

void main() {
  // 20 ms mono frames (first byte 0x08); the bytes after it tell them apart.
  Uint8List packet(int i, int size) =>
      Uint8List.fromList([0x08, ...List.filled(size - 1, i & 0xff)]);
  final packets = [for (var i = 0; i < 120; i++) packet(i, 20 + i % 40)];

  group('the reader', () {
    test('gives every packet and the played length', () {
      final opus = OggOpus.parse(oggOpus(packets, preSkip: 312, trim: 100));
      expect(opus.packets.map((p) => p.size), packets.map((p) => p.length));
      expect(opus.packets.every((p) => p.samples == 960), isTrue);
      expect(opus.preSkip, 312);
      expect(opus.playedSamples, 120 * 960 - 312 - 100);
    });

    test('joins a packet that runs over a page boundary', () {
      final long = packet(7, 255 * 255 + 700); // more than one page holds
      final opus = OggOpus.parse(oggOpus([packets.first, long, packets.last]));
      expect(opus.packets[1].size, long.length);
      expect(opus.packets[1].pieces.expand((p) => p), long);
    });

    test('knows the frame lengths of the Opus modes', () {
      int samples(List<int> bytes) =>
          OggOpus.parse(oggOpus([Uint8List.fromList(bytes)]))
              .packets
              .single
              .samples;
      expect(samples([3 << 3, 0]), 2880); // SILK, 60 ms
      expect(samples([12 << 3, 0]), 480); // hybrid, 10 ms
      expect(samples([16 << 3, 0]), 120); // CELT, 2.5 ms
      expect(samples([31 << 3 | 1, 0]), 1920); // two of 20 ms
      expect(samples([31 << 3 | 3, 3]), 2880); // three of 20 ms
    });

    // A 105-minute recording had four holes of 3 s: the end of it was 12 s off
    // when only the packets were counted.
    test('fills a hole in the recording, so later sound keeps its place', () {
      final opus =
          OggOpus.parse(oggOpus(packets, holes: {50: 142560, 80: 500}));
      const filler = 142560 ~/ 960; // 148.5: the half is under one packet
      expect(opus.packets, hasLength(120 + filler + 1));
      expect(opus.packets[50].pieces.single, [0x08]);
      expect(opus.packets[50 + filler].pieces.single, packets[50]);
      expect(opus.playedSamples, (120 + filler + 1) * 960);
    });

    test('a recording cut out of a longer one starts at zero', () {
      final opus = OggOpus.parse(oggOpus(packets, start: 48000 * 600));
      expect(opus.packets, hasLength(120));
      expect(opus.playedSamples, 120 * 960);
    });

    test('refuses a hole of more than an hour', () {
      expect(() => OggOpus.parse(oggOpus(packets, holes: {5: 48000 * 3601})),
          throwsA(isA<FormatException>()));
    });

    test('refuses a second stream, and a page that is missing', () {
      const second = 27 + 1 + 19; // where the second page starts
      final other = oggOpus([Uint8List(3)]);
      other[second + 14] ^= 1; // its serial number
      final gap = oggOpus([Uint8List(3)]);
      gap[second + 5] = 1; // goes on with a packet nobody began
      for (final (bytes, why) in [
        (other, 'More than one Ogg stream'),
        (gap, 'Missing Ogg page'),
      ]) {
        expect(
          () => OggOpus.parse(bytes),
          throwsA(
              isA<FormatException>().having((e) => e.message, 'message', why)),
        );
      }
    });

    test('refuses what is not one complete Opus stream', () {
      final good = oggOpus(packets);
      final throwsFormat = throwsA(isA<FormatException>());
      expect(() => OggOpus.parse(Uint8List(0)), throwsFormat);
      expect(() => OggOpus.parse(Uint8List.fromList(utf8.encode('<html>'))),
          throwsFormat);
      expect(
          () => OggOpus.parse(Uint8List.sublistView(good, 0, good.length - 9)),
          throwsFormat);
      expect(() => OggOpus.parse(oggOpus(packets, magic: 'vorbis__')),
          throwsFormat);
    });

    test('refuses a page that does not begin as one, wherever it is', () {
      final good = oggOpus(packets);
      for (final bytes in [
        Uint8List(100),
        Uint8List.fromList([...good, ...List.filled(100, 7)]),
        Uint8List.fromList([...good, ...ascii.encode('OggS')]),
        Uint8List.sublistView(good, 0, 27), // its table of lengths is cut
      ]) {
        expect(() => OggOpus.parse(bytes), throwsA(isA<FormatException>()));
      }
    });

    test('a recording shorter than its own lead-in plays nothing', () {
      final opus = OggOpus.parse(oggOpus([packet(1, 20)], preSkip: 961));
      expect(opus.playedSamples, 0);
    });
  });

  group('the MP4', () {
    test('has every packet where its table says', () {
      final mp4 = oggOpusToMp4(oggOpus(packets, preSkip: 312));
      final sizes = _table(mp4, 'stsz', skip: 2);
      final offsets = _table(mp4, 'stco', skip: 1);
      expect(sizes, packets.map((p) => p.length));
      expect(offsets, hasLength(3)); // 50 + 50 + 20 packets
      var i = 0;
      for (final offset in offsets) {
        var at = offset;
        for (var k = 0; k < 50 && i < packets.length; k++, i++) {
          expect(mp4.sublist(at, at + sizes[i]), packets[i]);
          at += sizes[i];
        }
      }
      expect(i, packets.length);
      expect(_table(mp4, 'stsc', skip: 1), [1, 50, 1, 3, 20, 1]);
    });

    // WebKit made 1010 s of a 949 s Ogg file and jumped 25 s short; the length
    // and the packet times must come from the packets themselves.
    test('states the exact length and packet times', () {
      final mp4 = oggOpusToMp4(oggOpus(packets, preSkip: 312, trim: 100));
      expect(_table(mp4, 'stts', skip: 1), [120, 960]);
      final elst = _box(mp4, 'elst').buffer.asByteData();
      expect(elst.getUint32(8), 120 * 960 - 312 - 100);
      expect(elst.getUint32(12), 312);
    });

    test('the table fits a short recording and a whole number of seconds', () {
      List<int> chunks(int n) =>
          _table(oggOpusToMp4(oggOpus(packets.take(n).toList())), 'stsc',
              skip: 1);
      expect(chunks(20), [1, 20, 1]);
      expect(chunks(100), [1, 50, 1]);
    });

    test('the sound box is as long as the sound, and closes the file', () {
      final mp4 = oggOpusToMp4(oggOpus(packets));
      final view = ByteData.sublistView(mp4);
      final boxes = <String, int>{};
      for (var at = 0; at < mp4.length;) {
        final size = view.getUint32(at);
        boxes[ascii.decode(mp4.sublist(at + 4, at + 8))] = size;
        at += size;
      }
      expect(boxes.keys, ['ftyp', 'moov', 'mdat']);
      expect(boxes['mdat'], packets.fold(8, (sum, p) => sum + p.length));
      expect(_box(mp4, 'mdhd').buffer.asByteData().getUint32(16), 120 * 960);
    });
  });
}

Uint8List _box(Uint8List mp4, String type) {
  final code = ascii.encode(type);
  for (var i = 4; i < mp4.length - 4; i++) {
    if ([0, 1, 2, 3].every((k) => mp4[i + k] == code[k])) {
      final size = ByteData.sublistView(mp4).getUint32(i - 4);
      return Uint8List.fromList(mp4.sublist(i + 4, i - 4 + size));
    }
  }
  throw StateError('no $type');
}

/// The numbers of a table box after its version and [skip] header numbers.
List<int> _table(Uint8List mp4, String type, {required int skip}) {
  final data = _box(mp4, type).buffer.asByteData();
  return [
    for (var i = 4 + skip * 4; i < data.lengthInBytes; i += 4) data.getUint32(i)
  ];
}
