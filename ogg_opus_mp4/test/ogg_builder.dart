import 'dart:convert';
import 'dart:typed_data';

/// An Ogg Opus file holding [packets] (20 ms each for the end position), the
/// last [trim] samples marked as padding. Checksums are left at zero.
/// With [holes] (packet number to samples missing before it) or a [start]
/// position, each packet is a page of its own with its true end position.
Uint8List oggOpus(
  List<Uint8List> packets, {
  int preSkip = 0,
  int trim = 0,
  int start = 0,
  Map<int, int> holes = const {},
  String magic = 'OpusHead',
}) {
  final head = ByteData(19);
  head.buffer.asUint8List().setAll(0, ascii.encode(magic));
  head
    ..setUint8(8, 1)
    ..setUint8(9, 1)
    ..setUint16(10, preSkip, Endian.little)
    ..setUint32(12, 48000, Endian.little);
  final out = BytesBuilder();
  var sequence = 0;
  void page(List<int> lacing, List<int> data, int granule, int flags) {
    final header = ByteData(27);
    header.buffer.asUint8List().setAll(0, ascii.encode('OggS'));
    header
      ..setUint8(5, flags)
      ..setUint32(6, granule, Endian.little)
      ..setUint32(14, 1234, Endian.little)
      ..setUint32(18, sequence++, Endian.little)
      ..setUint8(26, lacing.length);
    out
      ..add(header.buffer.asUint8List())
      ..add(lacing)
      ..add(data);
  }

  List<int> lacingOf(int size) =>
      [...List.filled(size ~/ 255, 255), size % 255];
  page([19], head.buffer.asUint8List(), 0, 2);
  final tags = ascii.encode('OpusTags');
  page([tags.length], tags, 0, 0);

  if (holes.isNotEmpty || start > 0) {
    var end = start;
    for (var i = 0; i < packets.length; i++) {
      end += (holes[i] ?? 0) + 960;
      page(lacingOf(packets[i].length), packets[i], end, 0);
    }
    return out.toBytes();
  }
  final lacing = [for (final p in packets) ...lacingOf(p.length)];
  final data = packets.expand((p) => p).toList();
  var at = 0;
  for (var i = 0; i < lacing.length; i += 255) {
    final part = lacing.skip(i).take(255).toList();
    final size = part.fold(0, (sum, l) => sum + l);
    final last = i + 255 >= lacing.length;
    page(
      part,
      data.sublist(at, at + size),
      last ? packets.length * 960 - trim : 0,
      i > 0 && lacing[i - 1] == 255 ? 1 : 0,
    );
    at += size;
  }
  return out.toBytes();
}
