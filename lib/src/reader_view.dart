import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:quran_sync/src/model.dart';
import 'package:quran_sync/src/quran_text.dart';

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
    this.headerAtBottom = false,
    this.showMeal = true,
    this.followWords = true,
    this.textScale = 1,
    this.arabicScale = 1,
    this.mealScale = 1,
    this.highlight,
    this.highlightPill = true,
    this.partBox,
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

  /// Puts that line under the text instead of above it.
  final bool headerAtBottom;

  /// Shows the meal under the Arabic.
  final bool showMeal;

  /// Lights up the word being recited (off: the whole ayah in full ink; long
  /// ayahs still turn their pages with the recitation).
  final bool followWords;

  /// The reader's text size choice, for the Arabic and the meal together:
  /// multiplies the size that suits the box. An ayah too long for it is read
  /// in pages rather than in tiny letters.
  final double textScale;

  /// The Arabic's own size: the meal keeps its size.
  final double arabicScale;

  /// The meal's own size: the Arabic keeps its size.
  final double mealScale;

  /// One see-through box behind the Arabic and its meal (and a small one
  /// behind each name of the header line), so the text reads over a photo
  /// (null = no boxes).
  final Color? partBox;
}

/// The ayah being recited: Arabic with the current word highlighted, the meal below.
///
/// Responsive: every size is derived from the box it gets (phone, tablet, desktop,
/// TV, portrait or landscape). A long ayah is split into pages, its meal with it
/// (at the pause marks and the punctuation where possible), and the page holding
/// the current word is shown: no text is ever cut off or too small to read.
class QuranReaderView extends StatefulWidget {
  /// The view of [text] at [position], meal in [lang].
  const QuranReaderView({
    super.key,
    required this.text,
    required this.position,
    required this.lang,
    this.style = const QuranReaderStyle(),
    this.idle,
    this.caption,
    this.page,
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

  /// A short muted text after the surah and ayah in the header line (the
  /// reciter, "loading" …).
  final String? caption;

  /// Told which page of the ayah is shown: (page from 1, pages), for a host
  /// that draws its own header.
  final ValueNotifier<(int, int)>? page;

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
    if (_ayah != null && (_ayah!.surah, _ayah!.number) == key) {
      _loading = key; // another one still on its way comes too late
      return setState(() {});
    }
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
    // What the meal really inherits (family, letter spacing, bold text), so it
    // is measured exactly as it is drawn.
    var base = DefaultTextStyle.of(context).style;
    if (MediaQuery.maybeBoldTextOf(context) ?? false) {
      base = base.copyWith(fontWeight: FontWeight.bold);
    }
    return LayoutBuilder(
      builder: (context, box) => _layout(box.biggest, p, a, base),
    );
  }

  void _tellPage(int page, int pages) {
    final told = widget.page;
    if (told == null || told.value == (page, pages)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) told.value = (page, pages);
    });
  }

  Widget _layout(Size outer, ReadingPosition p, Ayah a, TextStyle base) {
    final s = widget.style;
    final short = math.min(outer.width, outer.height * 1.6);
    final unit = (short * .032).clamp(14.0, 34.0);
    final header = s.showHeader ? unit * 2.2 : 0.0;
    final boxed = s.partBox != null;
    final words = p.basmala ? _basmala : a.words;
    final current = p.basmala ? 0 : p.word;
    final meal = p.basmala || !s.showMeal ? '' : a.shownMeal(widget.lang);
    final side = boxed ? unit * .8 : 0.0;
    final edge = boxed ? unit * .4 : 0.0;
    final fit = _Fit.of(
      words,
      meal,
      Size(
        math.max(1, outer.width - 2 * side),
        math.max(1, outer.height - header - 2 * edge),
      ),
      s,
      base,
      size: (short * .1).clamp(22.0, 140.0),
    );
    final at = fit.pageOf(current);
    final page = fit.pages[at];
    _tellPage(at + 1, fit.pages.length);

    final Widget passage = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: fit.arabicSize * _Fit.above),
        _AyahLine(
          words: [for (final i in page.words) words[i]],
          current: s.followWords ? page.words.indexOf(current - 1) : -1,
          started: s.followWords && (current > 0 || p.basmala),
          end: !p.basmala && at == fit.pages.length - 1
              ? _ayahEnd(a.number)
              : null,
          style: _arabicStyle(s, fit.arabicSize),
          colors: s,
        ),
        SizedBox(height: fit.arabicSize * _Fit.below),
        if (meal.isNotEmpty) ...[
          Container(
            height: 1,
            margin: EdgeInsets.symmetric(horizontal: outer.width * .2),
            color: s.muted.withValues(alpha: .25),
          ),
          SizedBox(height: fit.mealSize * _Fit.mealGap),
          Text(
            page.meal,
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: _mealStyle(s, fit.mealSize),
          ),
        ],
      ],
    );
    final area = Expanded(
      child: Center(
        // Only a window too small for any text is ever scaled.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: outer.width,
            child: boxed
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: s.partBox,
                      borderRadius: BorderRadius.circular(unit * .8),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: side,
                        vertical: edge,
                      ),
                      child: passage,
                    ),
                  )
                : passage,
          ),
        ),
      ),
    );
    final line = s.showHeader
        ? SizedBox(
            height: header,
            child: _HeaderLine(
              surah: p.basmala
                  ? widget.text.surah(a.surah).name(widget.lang)
                  : '${widget.text.surah(a.surah).name(widget.lang)} · ${a.number}'
                        '${fit.pages.length > 1 ? '  (${at + 1}/${fit.pages.length})' : ''}',
              arabic: widget.text.surah(a.surah).arabic,
              caption: widget.caption,
              size: unit,
              style: s,
            ),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (line != null && !s.headerAtBottom) line,
        area,
        if (line != null && s.headerAtBottom) line,
      ],
    );
  }

  /// "۝" with the ayah number in Arabic-Indic digits.
  static String _ayahEnd(int n) =>
      '۝${n.toString().split('').map((d) => String.fromCharCode(0x0660 + int.parse(d))).join()}';
}

/// The surah and ayah (with the host's caption) at one end, the surah's Arabic
/// name at the other; over a photo each on its own small box.
class _HeaderLine extends StatelessWidget {
  const _HeaderLine({
    required this.surah,
    required this.arabic,
    required this.caption,
    required this.size,
    required this.style,
  });

  final String surah;
  final String arabic;
  final String? caption;
  final double size;
  final QuranReaderStyle style;

  @override
  Widget build(BuildContext context) {
    final caption = this.caption ?? '';
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _part(
              Text.rich(
                TextSpan(
                  text: surah,
                  children: [
                    if (caption.isNotEmpty)
                      TextSpan(
                        text: '  ·  $caption',
                        style: TextStyle(color: style.muted),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: style.accent,
                  fontSize: size,
                  fontFamily: style.mealFontFamily,
                  letterSpacing: .3,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: size),
        _part(
          Text(
            arabic,
            textDirection: TextDirection.rtl,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              // Plain Arabic (not Quran script): the platform's Arabic face renders it fully.
              color: style.muted,
              fontSize: size * 1.1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _part(Widget child) => style.partBox == null
      ? child
      : DecoratedBox(
          decoration: BoxDecoration(
            color: style.partBox,
            borderRadius: BorderRadius.circular(size * .6),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: size * .7,
              vertical: size * .15,
            ),
            child: child,
          ),
        );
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
    textWidthBasis: TextWidthBasis.longestLine,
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
    if (l.end != null) {
      spans.add(
        TextSpan(
          text: l.end,
          style: l.style.copyWith(color: c.muted),
        ),
      );
    }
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

TextStyle _arabicStyle(QuranReaderStyle s, double size) => TextStyle(
  fontFamily: s.arabicFontFamily,
  package: s.arabicFontPackage,
  fontSize: size,
  height: 1.75,
  color: s.text,
);

TextStyle _mealStyle(QuranReaderStyle s, double size) => TextStyle(
  color: s.text.withValues(alpha: .9),
  fontSize: size,
  height: 1.3,
  fontFamily: s.mealFontFamily,
);

/// One page of an ayah: the indexes of its words and its part of the meal.
typedef _Page = ({List<int> words, String meal});

/// The sizes and pages of an ayah in a box: the fewest pages at which the
/// Arabic and its part of the meal fit together at a readable size, then the
/// largest size at which they do. Cached per ayah, box and style.
class _Fit {
  _Fit(this.arabicSize, this.mealSize, this.pages);

  final double arabicSize;
  final double mealSize;
  final List<_Page> pages;

  /// Amiri's letters read smaller than a Latin face at the same point size.
  static const mealRatio = .72;

  /// Room for the marks above the Arabic and below it, in its font size.
  static const above = .4;
  static const below = .3;

  /// Room between the hairline and the meal, in the meal's font size.
  static const mealGap = .35;

  /// How small the chosen size may get before the ayah takes another page; the
  /// later ones only for a box where no page count is enough.
  static const _floors = [.6, .4, .2];
  static const _maxPages = 24;
  static const _step = .95;

  static final _pauses = RegExp('[ۖ-ۛ]');
  static final _cache = <Object, _Fit>{};

  int pageOf(int word) {
    if (word <= 0) return 0;
    final at = pages.indexWhere((p) => p.words.contains(word - 1));
    return at < 0 ? 0 : at;
  }

  static _Fit of(
    List<String> words,
    String meal,
    Size box,
    QuranReaderStyle s,
    TextStyle base, {
    required double size,
  }) {
    final key = (
      words.join(' '),
      meal,
      box.width.round(),
      box.height.round(),
      (size, s.textScale, s.arabicScale, s.mealScale),
      (s.arabicFontFamily, s.mealFontFamily, base),
    );
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 40) _cache.clear();
    return _cache[key] = _measure(words, meal, box, s, base, size);
  }

  static _Fit _measure(
    List<String> words,
    String meal,
    Size box,
    QuranReaderStyle s,
    TextStyle base,
    double size,
  ) {
    TextStyle arabicAt(double size) => _arabicStyle(s, size);
    TextStyle mealAt(double size) => base.merge(_mealStyle(s, size));
    // No word is ever broken: the longest one fits the line.
    final arabic = _capped(
      words.join(' '),
      size * s.textScale * s.arabicScale,
      arabicAt,
      TextDirection.rtl,
      box.width,
    );
    final mealSize = _capped(
      meal,
      size * mealRatio * s.textScale * s.mealScale,
      mealAt,
      TextDirection.ltr,
      box.width,
    );

    bool fits(_Page page, double f) {
      final a = arabic * f, m = mealSize * f;
      var height = a * (above + below);
      if (meal.isNotEmpty) {
        height += 1 + m * mealGap;
        height += _painted(
          page.meal,
          mealAt(m),
          TextDirection.ltr,
          box.width,
          (t) => t.height,
        );
        if (height > box.height) return false;
      }
      height += _painted(
        '${page.words.map((i) => words[i]).join(' ')} ۝٠٠٠',
        arabicAt(a),
        TextDirection.rtl,
        box.width,
        (t) => t.height,
      );
      return height <= box.height;
    }

    final most = math.min(_maxPages, math.max(1, words.length));
    late List<_Page> pages;
    for (final floor in _floors) {
      for (var n = 1; n <= most; n++) {
        pages = _pagesOf(words, meal, n);
        if (!pages.every((p) => fits(p, floor))) continue;
        var f = 1.0;
        while (f > floor && !pages.every((p) => fits(p, f))) {
          f = math.max(floor, f * _step);
        }
        return _Fit(arabic * f, mealSize * f, pages);
      }
    }
    return _Fit(arabic * _floors.last, mealSize * _floors.last, pages);
  }

  static double _capped(
    String text,
    double size,
    TextStyle Function(double) style,
    TextDirection direction,
    double width,
  ) {
    if (text.isEmpty) return size;
    final longest = _painted(
      text,
      style(size),
      direction,
      double.infinity,
      (t) => t.minIntrinsicWidth,
    );
    return longest <= width ? size : size * width / longest * .98;
  }

  static double _painted(
    String text,
    TextStyle style,
    TextDirection direction,
    double width,
    double Function(TextPainter) read,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width);
    final value = read(painter);
    painter.dispose();
    return value;
  }

  /// [n] pages of about the same length: the Arabic is cut after a pause mark
  /// where one is near, the meal at the same share of its text, after a full
  /// stop or a comma where one is near.
  static List<_Page> _pagesOf(List<String> words, String meal, int n) {
    if (n == 1) {
      return [(words: List.generate(words.length, (i) => i), meal: meal)];
    }
    final ends = <int>[];
    var length = 0;
    for (final w in words) {
      ends.add(length += w.length + 1);
    }
    final mealEnds = [
      for (var i = 0; i < meal.length; i++)
        if (meal[i] == ' ') i,
    ];
    final pages = <_Page>[];
    var from = 0, mealFrom = 0;
    for (var page = 1; page <= n; page++) {
      var to = words.length, mealTo = meal.length;
      if (page < n) {
        to =
            1 +
            _cut(
              ends,
              length * page / n,
              from: from,
              to: words.length - (n - page),
              bonus: (i) => _pauses.hasMatch(words[i]) ? length / n * .2 : 0,
            );
        final first = mealEnds.indexWhere((e) => e > mealFrom);
        if (first >= 0) {
          mealTo =
              mealEnds[_cut(
                mealEnds,
                meal.length * ends[to - 1] / length,
                from: first,
                to: mealEnds.length,
                bonus: (i) => switch (meal[mealEnds[i] - 1]) {
                  '.' || ';' || ':' || '!' || '?' => meal.length / n * .25,
                  ',' || ')' || '”' || '"' => meal.length / n * .15,
                  _ => 0,
                },
              )];
        }
      }
      pages.add((
        words: [for (var i = from; i < to; i++) i],
        meal: meal.substring(mealFrom, mealTo).trim(),
      ));
      from = to;
      mealFrom = mealTo;
    }
    return pages;
  }

  /// The index in [from]..[to] whose position is nearest [target], a good
  /// place to stop counting as nearer by its [bonus].
  static int _cut(
    List<int> positions,
    double target, {
    required int from,
    required int to,
    required double Function(int) bonus,
  }) {
    var best = from;
    var least = double.infinity;
    for (var i = from; i < to; i++) {
      final cost = (positions[i] - target).abs() - bonus(i);
      if (cost < least) {
        least = cost;
        best = i;
      }
    }
    return best;
  }
}
