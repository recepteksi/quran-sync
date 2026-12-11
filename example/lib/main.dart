// quran_sync example: choose a reader and a surah, press play, and the word being
// recited lights up. Readers come from quran.com (internet needed). To run it:
//   cd example && flutter create . && flutter run
import 'package:material_ui/material_ui.dart';
import 'package:quran_sync/quran_sync.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initQuranSync();
  runApp(const MaterialApp(home: ExamplePage()));
}

class ExamplePage extends StatefulWidget {
  const ExamplePage({super.key});

  @override
  State<ExamplePage> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  final catalog = AudioCatalog.empty.withReciters(QuranCom.reciters());
  late final player = QuranPlayer(catalog);
  QuranText? text;
  String reciterId = QuranCom.readers.first.id;
  int surah = 1;

  @override
  void initState() {
    super.initState();
    // The package bundles no translation: show Saheeh International (quran.com
    // translation 20) under the Arabic, fetched a surah at a time.
    QuranText.load().then(
      (t) => setState(
        () => text = t..translation = (id: 20, source: QuranTranslations()),
      ),
    );
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<void> _play() => player.play(
    [AyahRange(surah, 1, text!.ayahCount(surah))],
    reciterId: reciterId,
    loop: false,
  );

  @override
  Widget build(BuildContext context) {
    final t = text;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1726),
      appBar: AppBar(title: const Text('quran_sync')),
      body: t == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Wrap(
                  spacing: 12,
                  children: [
                    DropdownButton<String>(
                      value: reciterId,
                      items: [
                        for (final r in QuranCom.readers)
                          DropdownMenuItem(value: r.id, child: Text(r.english)),
                      ],
                      onChanged: (v) => setState(() => reciterId = v!),
                    ),
                    DropdownButton<int>(
                      value: surah,
                      items: [
                        for (final s in t.surahs)
                          DropdownMenuItem(
                            value: s.number,
                            child: Text('${s.number}. ${s.english}'),
                          ),
                      ],
                      onChanged: (v) => setState(() => surah = v!),
                    ),
                    FilledButton(onPressed: _play, child: const Text('Play')),
                    OutlinedButton(
                      onPressed: player.togglePause,
                      child: const Text('Pause'),
                    ),
                  ],
                ),
                // QuranTicker drives the player's timer; the view follows its position.
                Expanded(
                  child: QuranTicker(
                    player: player,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: QuranReaderView(
                        text: t,
                        position: player.position,
                        lang: QuranLang.en,
                        style: const QuranReaderStyle(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
