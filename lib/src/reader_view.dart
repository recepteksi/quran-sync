import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'model.dart';
import 'quran_text.dart';

/// Colours and type for [QuranReaderView]; the host passes its theme.
class QuranReaderStyle {
  /// The default look: light text on a dark background, a gold highlight.
  const QuranReaderStyle({
    this.text = const Color(0xFFF3EEDF),
    this.muted = const Color(0xA6F3EEDF),
    this.accent = const Color(0xFFD9B26A),
    this.mealFontFamily,
    this.arabicFontFamily = 'AmiriQuran',
    this.arabicFontPackage = 'quran_sync',
    this.showHeader = true,
    this.showMeal = true,
    this.followWords = true,
    this.textScale = 1,
    this.arabicScale = 1,
    this.highlight,
    this.highlightPill = true,
  });

  /// Arabic and meal ink.
  final Color text;

  /// Words still to come and secondary text.
  final Color muted;

  /// The surah header's ayah number, and the highlight unless [highlight] is set.
  final Color accent;

  /// The word being recited: its ink and pill (default [accent]).
  final Color? highlight;

  /// A soft rounded pill behind the word being recited (off: the ink alone).
  final bool highlightPill;

  /// The colour of the word being recited.
  Color get highlightColor => highlight ?? accent;

  /// Font of the meal (null = the app default).
  final String? mealFontFamily;

  /// Font of the Arabic.
  final String arabicFontFamily;

  /// Package the Arabic font comes from (null = the app).
  final String? arabicFontPackage;

  /// Shows the surah name and ayah number above the text.
  final bool showHeader;

  /// Shows the meal under the Arabic.
  final bool showMeal;

  /// Lights up the word being recited (off: the whole ayah in full ink; long
  /// ayahs still turn their pages with the recitation).
  final bool followWords;

  /// The reader's text size choice: multiplies the largest size the box allows
  /// (smaller when the ayah needs it to fit).
  final double textScale;

  /// The Arabic's size beside the meal's: above 1 the Arabic grows while the
  /// meal keeps its size, below 1 it shrinks.
  final double arabicScale;
}

/// The ayah being recited: Arabic with the current word highlighted, the meal below.
///
/// Responsive: every size is derived from the box it gets (phone, tablet, desktop,
/// TV, portrait or landscape). Long ayahs are split into pages that fit, and only
/// the page holding the current word is shown.
class QuranReaderView extends StatefulWidget {
  /// The view of [text] at [position], meal in [lang].
  const QuranReaderView({
    super.key,
    required this.text,
    required this.position,
    required this.lang,
    this.style = const QuranReaderStyle(),
    this.idle,
  });

  /// The Quran text.
  final QuranText text;

  /// The reading position to show (the player's [QuranPlayer.position]).
  final ValueListenable<ReadingPosition?> position;

  /// Language of the bundled meal.
  final QuranLang lang;

  /// Colours, fonts and sizes.
  final QuranReaderStyle style;

  /// Shown while nothing is being read.
  final Widget? idle;

  @override
  State<QuranReaderView> createState() => _QuranReaderViewState();
}

class _QuranReaderViewState extends State<QuranReaderView> {
  Ayah? _ayah;
  List<String> _basmala = const [];
  (int, int)? _loading;

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_onPosition);
    widget.text.ayah(1, 1).then((a) {
      if (mounted) setState(() => _basmala = a.words);
    });
    _onPosition();
  }

  @override
  void didUpdateWidget(QuranReaderView old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
      _onPosition();
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    super.dispose();
  }

  void _onPosition() {
    final p = widget.position.value;
    if (p == null) return setState(() {});
    final key = (p.surah, p.ayah);
    if (_ayah != null && (_ayah!.surah, _ayah!.number) == key)
      return setState(() {});
    if (_loading == key) return;
    _loading = key;
    widget.text.ayah(p.surah, p.ayah).then((a) {
      if (!mounted || _loading != key) return;
      setState(() => _ayah = a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.position.value;
    final a = _ayah;
    if (p == null || a == null || (a.surah, a.number) != (p.surah, p.ayah)) {
      return widget.idle ?? const SizedBox.shrink();
    }
    return LayoutBuilder(builder: (context, box) => _layout(box.biggest, p, a));
  }

  Widget _layout(Size box, ReadingPosition p, Ayah a) {
    final s = widget.style;
    final info = widget.text.surah(a.surah);
    final short = math.min(box.width, box.height * 1.6);
    final headerSize = (short * .032).clamp(12.0, 34.0);
    final header = s.showHeader ? headerSize * 2.4 : 0.0;
    final words = p.basmala ? _basmala : a.words;
    final current = p.basmala ? 0 : p.word;
    final meal = p.basmala || !s.showMeal ? '' : a.shownMeal(widget.lang);

    // Arabic gets the larger share; the meal what is left (more when it is long).
    final body = Size(box.width, math.max(0, box.height - header));
    final split = _Split.of(
      words,
      meal,
      body,
      s,
      maxSize: (short * .085).clamp(22.0, 120.0) * s.textScale * s.arabicScale,
    );
    final arabicBox = Size(body.width, split.arabicHeight);
    final mealBox = Size(body.width, split.mealHeight + 7);

    final fit = _ArabicFit.of(words, arabicBox, s, maxSize: split.arabicSize);
    final page = fit.pageOf(current);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.showHeader)
          SizedBox(
            height: header,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    p.basmala
                        ? info.name(widget.lang)
                        : '${info.name(widget.lang)} · ${a.number}${fit.pages.length > 1 ? '  (${page + 1}/${fit.pages.length})' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: s.accent,
                      fontSize: headerSize,
                      fontFamily: s.mealFontFamily,
                      letterSpacing: .5,
                    ),
                  ),
                ),
                Text(
                  info.arabic,
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    // Plain Arabic (not Quran script): the platform's Arabic face renders it fully.
                    color: s.muted,
                    fontSize: headerSize * 1.1,
                  ),
                ),
              ],
            ),
          ),
        SizedBox(
          height: arabicBox.height,
          child: Center(
            child: _AyahLine(
              words: [for (final i in fit.pages[page]) words[i]],
              current: s.followWords
                  ? fit.pages[page].indexOf(current - 1)
                  : -1,
              started: s.followWords && (current > 0 || p.basmala),
              end: !p.basmala && page == fit.pages.length - 1
                  ? _ayahEnd(a.number)
                  : null,
              style: fit.style,
              colors: s,
            ),
          ),
        ),
        if (meal.isNotEmpty) ...[
          Container(
            height: 1,
            margin: EdgeInsets.symmetric(
              horizontal: box.width * .2,
              vertical: 3,
            ),
            color: s.muted.withValues(alpha: .25),
          ),
          SizedBox(
            height: mealBox.height - 7,
            child: _Meal(meal, split.mealSize, s),
          ),
        ],
      ],
    );
  }

  /// "۝" with the ayah number in Arabic-Indic digits.
  static String _ayahEnd(int n) =>
      '۝${n.toString().split('').map((d) => String.fromCharCode(0x0660 + int.parse(d))).join()}';
}

/// The Arabic of one page: words already recited in full ink, the current word in
/// the accent on a soft rounded pill, the words still to come dimmed. Static paint
/// only (no blur, shadow or animation), redrawn when the word changes.
class _AyahLine extends LeafRenderObjectWidget {
  const _AyahLine({
    required this.words,
    required this.current,
    required this.started,
    required this.end,
    required this.style,
    required this.colors,
  });

  final List<String> words;

  /// Index in [words] of the word being recited; -1 = none on this page.
  final int current;

  /// False before the first word of the ayah: nothing is dimmed yet.
  final bool started;
  final String? end;
  final TextStyle style;
  final QuranReaderStyle colors;

  @override
  RenderObject createRenderObject(BuildContext context) => _AyahLineBox(this);

  @override
  void updateRenderObject(BuildContext context, _AyahLineBox render) =>
      render.line = this;
}

class _AyahLineBox extends RenderBox {
  _AyahLineBox(this._line);

  _AyahLine _line;
  final _painter = TextPainter(
    textDirection: TextDirection.rtl,
    textAlign: TextAlign.center,
  );
  (int, int)? _pill; // character range of the current word

  set line(_AyahLine v) {
    _line = v;
    markNeedsLayout();
  }

  TextSpan _span() {
    final l = _line;
    final c = l.colors;
    final spans = <TextSpan>[];
    var at = 0;
    _pill = null;
    for (final (i, w) in l.words.indexed) {
      final color = i == l.current
          ? c.highlightColor
          : !l.started || l.current < 0 || i < l.current
          ? c.text
          : c.text.withValues(alpha: .5);
      if (i == l.current) _pill = (at, at + w.length);
      spans.add(
        TextSpan(
          text: '$w ',
          style: l.style.copyWith(color: color),
        ),
      );
      at += w.length + 1;
    }
    if (l.end != null)
      spans.add(
        TextSpan(
          text: l.end,
          style: l.style.copyWith(color: c.muted),
        ),
      );
    return TextSpan(children: spans);
  }

  @override
  void performLayout() {
    _painter
      ..text = _span()
      ..layout(maxWidth: constraints.maxWidth);
    size = constraints.constrain(Size(constraints.maxWidth, _painter.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final origin = offset + Offset((size.width - _painter.width) / 2, 0);
    final pill = _pill;
    if (pill != null && _line.colors.highlightPill) {
      final fontSize = _line.style.fontSize ?? 40;
      final paint = Paint()
        ..color = _line.colors.highlightColor.withValues(alpha: .16);
      final edge = Paint()
        ..color = _line.colors.highlightColor.withValues(alpha: .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (final b in _painter.getBoxesForSelection(
        TextSelection(baseOffset: pill.$1, extentOffset: pill.$2),
      )) {
        // Hug the letters: trim the tall line box, pad the sides.
        final r = Rect.fromLTRB(
          b.left - fontSize * .18,
          b.top + fontSize * .28,
          b.right + fontSize * .18,
          b.bottom - fontSize * .12,
        );
        final rr = RRect.fromRectAndRadius(
          r.shift(origin),
          Radius.circular(fontSize * .38),
        );
        canvas
          ..drawRRect(rr, paint)
          ..drawRRect(rr, edge);
      }
    }
    _painter.paint(canvas, origin);
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }
}

/// Font size and word pages for an ayah in a box; cached per ayah and size.
class _ArabicFit {
  _ArabicFit(this.style, this.pages);

  final TextStyle style;
  final List<List<int>> pages; // word indexes per page

  static final _cache = <String, _ArabicFit>{};

  int pageOf(int word) {
    if (word <= 0) return 0;
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].contains(word - 1)) return i;
    }
    return 0;
  }

  static _ArabicFit of(
    List<String> words,
    Size box,
    QuranReaderStyle s, {
    required double maxSize,
  }) {
    final key =
        '${words.length}|${words.first}|${words.last}|${box.width.round()}x${box.height.round()}|$maxSize';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 40) _cache.clear();
    final minSize = math.max(16.0, maxSize * .55);
    TextStyle styleAt(double size) => TextStyle(
      fontFamily: s.arabicFontFamily,
      package: s.arabicFontPackage,
      fontSize: size,
      height: 1.75,
      color: s.text,
    );
    bool fits(List<int> idx, TextStyle st) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${idx.map((i) => words[i]).join(' ')} ۝٠٠٠',
          style: st,
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: box.width);
      final ok = tp.height <= box.height;
      tp.dispose();
      return ok;
    }

    final all = List<int>.generate(words.length, (i) => i);
    // Largest size at which the whole ayah fits.
    for (var size = maxSize; size >= minSize; size *= .92) {
      final st = styleAt(size);
      if (fits(all, st)) return _cache[key] = _ArabicFit(st, [all]);
    }
    // Too long: pages at the smallest size, as many words per page as fit.
    final st = styleAt(minSize);
    final pages = <List<int>>[];
    var start = 0;
    while (start < words.length) {
      var end = start + 1;
      while (end < words.length && fits(all.sublist(start, end + 1), st)) {
        end++;
      }
      pages.add(all.sublist(start, end));
      start = end;
    }
    return _cache[key] = _ArabicFit(st, pages);
  }
}

/// The meal under the Arabic, in a size close to the Arabic's.
class _Meal extends StatelessWidget {
  const _Meal(this.text, this.size, this.s);

  final String text;
  final double size;
  final QuranReaderStyle s;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: _mealStyle(s, size),
      overflow: TextOverflow.fade,
    ),
  );
}

TextStyle _mealStyle(QuranReaderStyle s, double size) => TextStyle(
  color: s.text.withValues(alpha: .9),
  fontSize: size,
  height: 1.3,
  fontFamily: s.mealFontFamily,
);

/// How the body is shared: the largest Arabic size at which the whole ayah and its meal
/// (at [mealRatio] of that size, which reads about as large) both fit. When even the
/// smallest Arabic size does not fit, the meal keeps at most [_mealMax] of the height
/// and the Arabic is paged in the rest.
class _Split {
  _Split(this.arabicSize, this.arabicHeight, this.mealSize, this.mealHeight);

  final double arabicSize;
  final double arabicHeight;
  final double mealSize;
  final double mealHeight;

  /// Amiri's letters read smaller than a Latin face at the same point size.
  static const mealRatio = .72;
  static const _mealMax = .45;
  static const _gap = 16.0;
  static final _cache = <String, _Split>{};

  static double _height(InlineSpan span, TextDirection dir, double width) {
    final tp = TextPainter(
      text: span,
      textDirection: dir,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width);
    final h = tp.height;
    tp.dispose();
    return h;
  }

  static _Split of(
    List<String> words,
    String meal,
    Size body,
    QuranReaderStyle s, {
    required double maxSize,
  }) {
    final key =
        '${words.length}|${words.first}|${meal.hashCode}|${body.width.round()}x${body.height.round()}|$maxSize|${s.arabicScale}|${s.mealFontFamily}';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 60) _cache.clear();
    final minSize = math.max(16.0, maxSize * .55);
    final arabic = '${words.join(' ')} \u06DD٠٠٠';
    double arabicH(double size) => _height(
      TextSpan(
        text: arabic,
        style: TextStyle(
          fontFamily: s.arabicFontFamily,
          package: s.arabicFontPackage,
          fontSize: size,
          height: 1.75,
        ),
      ),
      TextDirection.rtl,
      body.width,
    );
    double mealH(double size) => meal.isEmpty
        ? 0
        : _height(
            TextSpan(text: meal, style: _mealStyle(s, size)),
            TextDirection.ltr,
            body.width,
          );
    final gap = meal.isEmpty ? 0.0 : _gap;
    // The meal keeps its size when only the Arabic is scaled.
    final ratio = mealRatio / s.arabicScale;
    for (var size = maxSize; size >= minSize; size *= .93) {
      final ha = arabicH(size);
      final hm = mealH(size * ratio);
      if (ha + hm + gap <= body.height) {
        // Spare height goes to the Arabic box (it is centred there).
        return _cache[key] = _Split(
          size,
          body.height - hm - gap,
          size * ratio,
          hm,
        );
      }
    }
    // Long ayah: meal as large as fits its share, the Arabic paged in the rest.
    var mealSize = minSize * ratio;
    var hm = mealH(mealSize);
    while (hm > body.height * _mealMax && mealSize > 10) {
      mealSize *= .93;
      hm = mealH(mealSize);
    }
    return _cache[key] = _Split(minSize, body.height - hm - gap, mealSize, hm);
  }
}
