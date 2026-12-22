import 'dart:io';

import 'package:ogg_opus_mp4/ogg_opus_mp4.dart';

/// dart run example/ogg_opus_mp4_example.dart in.opus out.mp4
void main(List<String> args) {
  final mp4 = oggOpusToMp4(File(args[0]).readAsBytesSync());
  File(args[1]).writeAsBytesSync(mp4);
}
