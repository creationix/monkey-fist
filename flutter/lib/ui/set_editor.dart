// The Custom set's options: seed or set code, grid, level count, difficulty,
// size and mechanics. Home shows it in place of the levels on wide screens, and
// on its own page on phones held upright.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/engine.dart';
import 'theme.dart';

const _grids = {'M': 'Square + hex', 'S': 'Square only', 'H': 'Hex only'};

class SetEditor extends StatefulWidget {
  final SetOpts value;

  /// Each change, as it's made. A pasted Journey code comes as Journey's options.
  final ValueChanged<SetOpts> onChanged;
  const SetEditor({super.key, required this.value, required this.onChanged});

  @override
  State<SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<SetEditor> {
  late SetOpts o = widget.value;
  late final _seed = TextEditingController(text: o.seed);

  @override
  void didUpdateWidget(SetEditor old) {
    super.didUpdateWidget(old);
    o = widget.value;
    if (o.seed != _seed.text && parseCode(_seed.text) == null) _seed.text = o.seed;
  }

  @override
  void dispose() {
    _seed.dispose();
    super.dispose();
  }

  void _set(SetOpts next, {bool seed = true}) {
    setState(() => o = next);
    if (seed && !next.journey && _seed.text != next.seed) _seed.text = next.seed;
    widget.onChanged(next);
  }

  /// The seed field also takes a whole set code, Journey's included.
  void _seedChanged(String text) {
    final parsed = parseCode(text);
    if (parsed != null) {
      _set(parsed);
    } else {
      _set(o.edit(seed: text), seed: false);
    }
  }

  void _dice() {
    final random = math.Random.secure();
    const digits = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    _set(o.edit(seed: [for (var i = 0; i < 10; i++) digits[random.nextInt(36)]].join()));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) => _form(box.maxWidth < 520));

  /// The Custom set's options, laid out like the web game's form: two columns
  /// wider than 600 pixels, one below.
  Widget _form(bool narrow) {
    final lo = o.mirrors || o.springs ? 8 : 4, hi = o.colossal ? 48 : 24;
    final scheme = Theme.of(context).colorScheme;
    final field = BoxDecoration(
      color: scheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: scheme.outlineVariant),
    );
    Widget pair(Widget a, Widget b) => narrow
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 8), b])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: a), const SizedBox(width: 16), Expanded(child: b)],
          );
    Widget group(String legend, Widget a, Widget b) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(legend, style: TextStyle(fontSize: 12, color: appMuted(context))),
        const SizedBox(height: 10),
        pair(a, b),
      ],
    );
    Widget hint(String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, style: TextStyle(fontSize: 12, color: appMuted(context))),
    );
    Widget square(IconData icon, String tip, VoidCallback onTap, Key key) => SizedBox(
      width: 48,
      height: 48,
      child: IconButton.filledTonal(
        key: key,
        tooltip: tip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: scheme.surfaceContainerHighest,
          side: BorderSide(color: scheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: Icon(icon, size: 22, color: kText),
      ),
    );
    final grid = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('Grid'),
        const SizedBox(height: 7),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: field,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('custom-grid'),
              value: o.grid,
              isExpanded: true,
              dropdownColor: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              style: const TextStyle(fontSize: 16, color: kText),
              items: [
                for (final e in _grids.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => _set(o.edit(grid: v)),
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('Seed or set code'),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('custom-seed'),
                controller: _seed,
                onChanged: _seedChanged,
                maxLength: 48,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerLowest,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: kAccent, width: 2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
            square(Icons.casino_outlined, 'Random seed', _dice, const ValueKey('custom-dice')),
            const SizedBox(width: 7),
            square(Icons.replay_rounded, 'Restore default seed', () => _set(o.edit(seed: 'MONKEYFIST')),
                const ValueKey('custom-default-seed')),
          ],
        ),
        const SizedBox(height: 16),
        pair(grid, _slider('Levels', o.count, 1, 200, 'levels', (v) => _set(o.edit(count: v)))),
        const SizedBox(height: 16),
        group(
          'Difficulty · 1 to 100',
          _slider('From', o.min, 1, 100, 'out of 100', (v) => _set(o.edit(min: v, max: math.max(v, o.max)))),
          _slider('To', o.max, 1, 100, 'out of 100', (v) => _set(o.edit(max: v, min: math.min(v, o.min)))),
        ),
        const SizedBox(height: 16),
        group(
          'Size · grid dimensions',
          _slider('Width', o.w, lo, hi, 'columns', (v) => _set(o.edit(w: v))),
          _slider('Height', o.h, lo, hi, 'rows', (v) => _set(o.edit(h: v))),
        ),
        if (lo == 8) hint('Mirrors and springs need at least an 8 × 8 grid.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 30,
          runSpacing: 4,
          children: [
            _check('Mirrors', o.mirrors, (v) => _set(o.edit(mirrors: v))),
            _check('Springs', o.springs, (v) => _set(o.edit(springs: v))),
            _check('Colossal maps', o.colossal, (v) => _set(o.edit(colossal: v))),
          ],
        ),
        if (o.colossal) hint('Enables grids up to 48 × 48. Use zoom to explore.'),
      ],
    );
  }

  Widget _label(String text) => Text(text, style: TextStyle(fontSize: 15, color: appMuted(context)));

  Widget _slider(String label, int value, int min, int max, String unit, ValueChanged<int> change) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: _label(label)),
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: kAccent,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      _RemoteSlider(
        value: value,
        min: min,
        max: max,
        change: change,
        builder: (focusNode) => SizedBox(
          height: 44,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6,
              activeTrackColor: const Color(0xff365965),
              inactiveTrackColor: const Color(0xff365965),
              thumbShape: const _Thumb(),
              trackShape: const RoundedRectSliderTrackShape(),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
              overlayColor: kAccent.withValues(alpha: .12),
              tickMarkShape: SliderTickMarkShape.noTickMark,
              showValueIndicator: ShowValueIndicator.never,
              // The thumb reaches the field's edges, as the web range input's does.
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            child: Slider(
              key: ValueKey('custom-${label.toLowerCase()}'),
              focusNode: focusNode,
              value: value.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max > min ? max - min : null,
              semanticFormatterCallback: (v) => '${v.round()} $unit',
              onChanged: max > min ? (v) => change(v.round()) : null,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _check(String label, bool value, ValueChanged<bool> change) => MergeSemantics(
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => change(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                key: ValueKey('custom-${label.split(' ').first.toLowerCase()}'),
                value: value,
                onChanged: (v) => change(v ?? false),
                activeColor: kAccent,
                checkColor: kOnAccent,
                side: BorderSide(color: appMuted(context), width: 1.5),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 15)),
          ],
        ),
      ),
    ),
  );
}

/// A slider a TV remote can pass: arrows move between it and the other
/// controls, Select starts changing it (left and right, faster when held), and
/// Select, Back (taken as a key, before Android makes it a system back), up or
/// down finish. Touch and the mouse drag it as ever.
class _RemoteSlider extends StatefulWidget {
  final int value, min, max;
  final ValueChanged<int> change;
  final Widget Function(FocusNode) builder;
  const _RemoteSlider({required this.value, required this.min, required this.max, required this.change, required this.builder});

  @override
  State<_RemoteSlider> createState() => _RemoteSliderState();
}

class _RemoteSliderState extends State<_RemoteSlider> {
  // The slider itself never takes focus: this does, for it.
  final _inner = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool _changing = false;
  int _repeats = 0;
  int? _sent; // the value last sent, until the slider shows it

  @override
  void didUpdateWidget(_RemoteSlider old) {
    super.didUpdateWidget(old);
    _sent = null;
  }

  @override
  void dispose() {
    _inner.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final done = k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.gameButtonA;
    if (!_changing) {
      if (e is KeyDownEvent && done && widget.max > widget.min) {
        setState(() => _changing = true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final by = k == LogicalKeyboardKey.arrowLeft ? -1 : k == LogicalKeyboardKey.arrowRight ? 1 : 0;
    if (by != 0) {
      _repeats = e is KeyRepeatEvent ? _repeats + 1 : 0;
      final step = _repeats > 24 ? 10 : _repeats > 8 ? 5 : 1;
      final now = _sent ?? widget.value, next = (now + by * step).clamp(widget.min, widget.max);
      if (next != now) widget.change(_sent = next);
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final back = k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.gameButtonB;
    if (done || back) {
      setState(() => _changing = false);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      setState(() => _changing = false);
    }
    return KeyEventResult.ignored; // up and down go on to the next control
  }

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: _key,
    onFocusChange: (on) {
      if (!on && _changing) setState(() => _changing = false);
    },
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: _changing ? kAccent.withValues(alpha: .16) : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: widget.builder(_inner),
    ),
  );
}

class _Thumb extends SliderComponentShape {
  const _Thumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.square(28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center.translate(0, 2),
      14,
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    final pressed = activationAnimation.value > .5;
    canvas.drawCircle(center, 14, Paint()..color = pressed ? const Color(0xffffda99) : kAccent);
    canvas.drawCircle(
      center,
      13,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xff17313a),
    );
  }
}
