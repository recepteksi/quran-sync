# ogg_opus_mp4

Repackages **Ogg Opus** audio as **MP4**, in memory, without re-encoding. Pure Dart, no
dependencies, works on the web.

## Why
Safari plays Ogg Opus but does not seek in it exactly. An Ogg file has no table of positions, so
WebKit guesses from the average bit rate. In a 15-minute recording a jump to 6:54 landed at
6:29, and `duration` was a minute too long. Every browser on an iPhone or iPad uses WebKit.

An MP4 does have such a table. The same Opus packets in an MP4 seek to the right place:

| asked for | Ogg Opus lands at | the same sound as MP4 |
|---|---|---|
| 37.4 s | 36.0 s | 37.4 s |
| 414.0 s | 389.0 s | 413.95 s |
| 800.0 s | 752.0 s | 799.9 s |

(WebKit on macOS 27, December 2026, a 24 kbit/s speech recording of 949 s.)

## Use
```dart
import 'package:ogg_opus_mp4/ogg_opus_mp4.dart';

final Uint8List mp4 = oggOpusToMp4(oggBytes); // serve or play as audio/mp4
```
In a browser, make a `Blob` of type `audio/mp4` from the result and give its object URL to an
`<audio>` element. Only WebKit needs this: `navigator.vendor` starts with `Apple` there.

`OggOpus.parse` gives the packets, channels, pre-skip and length if you need them yourself.

A recording with holes (packets missing, the page positions jump) keeps its positions: the holes
are filled with silent packets.

## Limits
- One mono or stereo Opus stream per file; anything else throws a `FormatException`.
- The whole file is in memory, and the result is a second copy of it.
- Checksums of the Ogg pages are not verified.
- Tags (title, artist) are not carried over.
