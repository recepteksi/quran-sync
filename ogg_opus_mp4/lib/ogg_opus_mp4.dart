/// Repackages Ogg Opus audio as MP4, in memory and without re-encoding.
library;

export 'src/ogg_opus_reader.dart' show OggOpus, OggOpusPacket;
export 'src/ogg_opus_to_mp4.dart' show oggOpusToMp4;
