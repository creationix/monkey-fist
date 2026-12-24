// The Levels page (the web game's chooser). Journey: twelve chapters of ten;
// the first ten are open, clearing a chapter's last level opens the next ten,
// and every level in an open chapter is playable at once. Custom: a set woven
// from a seed, grid, size, difficulty and mechanics, with every level open.
// Both offer Continue for the puzzle in progress and a set link to share.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/engine.dart';
import '../game/levels.dart';
import '../game/progress.dart';
import 'audio.dart';
import 'game_screen.dart';
import 'privacy_screen.dart';
import 'theme.dart';
import 'set_editor.dart';
import 'settings_screen.dart';

const _site = 'https://monkey-fist.creationix.com/web/';

/// The header's one-line description of a set.
String setSummary(SetOpts o) => o.journey
    ? '120 tangles · square + hex'
    : '${o.count} tangles · ${o.w} × ${o.h} · ${const {'M': 'square + hex', 'S': 'square', 'H': 'hex'}[o.grid]}';

class HomeScreen extends StatefulWidget {
  final Progress progress;
  final LevelStore store;
  final SfxPlayer audio;
  const HomeScreen({
    super.key,
    required this.progress,
    required this.store,
    required this.audio,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final session = PlaySession();
  late SetOpts draft = parseCode(widget.progress.code) ?? journeyOpts;
  bool _copied = false;

  /// Wide screens show the Custom set's options in place of the levels.
  bool _editing = false;
  final _editButton = FocusNode();

  String get _code => setCode(draft);

  @override
  void initState() {
    super.initState();
    // Weave the first open level while the menu is showing.
    widget.store.prefetch(_resume(), _code);
    // Where the app came from is known only after a moment.
    widget.progress.addListener(_askToShare);
    WidgetsBinding.instance.addPostFrameCallback((_) => _askToShare());
  }

  @override
  void dispose() {
    widget.progress.removeListener(_askToShare);
    _editButton.dispose();
    super.dispose();
  }

  /// The first level without a score.
  int _resume() {
    final scores = widget.progress.scoresFor(_code);
    var i = 0;
    while (scores.containsKey(i)) {
      i++;
    }
    return math.min(i, widget.progress.availableFor(draft) - 1);
  }

  bool get _inSession => session.game != null && setCode(session.opts) == _code;

  Future<void> _open(int index) async {
    final p = widget.progress;
    p.code = _code;
    if (!draft.journey) p.custom = draft;
    p.save();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          opts: draft,
          index: index,
          progress: p,
          store: widget.store,
          audio: widget.audio,
          session: session,
        ),
      ),
    );
    if (mounted) setState(() => _copied = false);
    _askToShare();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: '$_site?set=$_code'));
    if (mounted) setState(() => _copied = true);
  }

  void _show(SetOpts next) => setState(() {
    draft = next;
    _copied = false;
    if (next.journey) _editing = false;
  });

  /// A Custom option changed: show the new set and keep it for next time.
  void _edit(SetOpts next) {
    _show(next);
    if (next.journey) return;
    widget.progress.custom = next;
    widget.progress.save(notify: false);
  }

  void _custom() {
    if (draft.journey) _show(widget.progress.custom ?? customSet());
  }

  /// Edit the Custom set: beside the panel on wide screens, on its own page on
  /// phones held upright.
  Future<void> _editSet(bool wide) async {
    if (wide) {
      setState(() => _editing = true);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Custom set')),
          body: DecoratedBox(
            decoration: appBackground(widget.progress.highContrast),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SetEditor(
                  value: draft,
                  onChanged: (next) {
                    _edit(next);
                    if (next.journey) Navigator.of(context).pop();
                  },
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('custom-done'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _doneEditing() {
    setState(() => _editing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _editButton.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    final size = MediaQuery.sizeOf(context);
    // Landscape: TVs, tablets, laptops and phones on their side.
    final wide = size.width >= 640 && size.width > size.height * 1.1;
    return PopScope(
      // Back while editing the set returns to the levels.
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _doneEditing();
      },
      child: Scaffold(
        body: DecoratedBox(
          decoration: appBackground(p.highContrast),
          child: wide ? _wide(context, size) : _narrow(context),
        ),
      ),
    );
  }

  /// The panel down the left (title, set, progress, Play) and the levels, or
  /// the Custom set's options, filling the rest.
  Widget _wide(BuildContext context, Size size) {
    final mq = MediaQuery.of(context);
    final panel = (size.width * .32).clamp(280.0, 380.0);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: panel + mq.padding.left,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20 + mq.padding.left, 16 + mq.padding.top, 20, 20 + mq.padding.bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(),
                const SizedBox(height: 16),
                _tabs(true),
                const SizedBox(height: 16),
                ..._setCard(context, wide: true),
              ],
            ),
          ),
        ),
        VerticalDivider(width: 1, color: scheme.outlineVariant),
        Expanded(
          child: _editing
              ? _editorPane(context)
              : CustomScrollView(
                  slivers: [
                    for (var c = 0; c * 10 < draft.count; c++)
                      ..._group(context, c, widget.progress, 20, top: c == 0 ? 16 + mq.padding.top : 22, right: 20 + mq.padding.right),
                    SliverToBoxAdapter(child: SizedBox(height: 24 + mq.padding.bottom)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _editorPane(BuildContext context) {
    final mq = MediaQuery.of(context);
    return FocusTraversalGroup(
      child: ListView(
        padding: EdgeInsets.fromLTRB(24, 16 + mq.padding.top, 24 + mq.padding.right, 24 + mq.padding.bottom),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Custom set', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              FilledButton(
                key: const ValueKey('custom-done'),
                autofocus: true,
                onPressed: _doneEditing,
                child: const Text('Done'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SetEditor(value: draft, onChanged: _edit),
        ],
      ),
    );
  }

  /// Phones held upright: one column, the header pinned above it.
  Widget _narrow(BuildContext context) {
    final p = widget.progress;
    final mq = MediaQuery.of(context);
    final side = math.max(pageSide(mq.size.width), math.max(mq.padding.left, mq.padding.right));
    final scale = mq.textScaler;
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          automaticallyImplyLeading: false,
          titleSpacing: 0,
          toolbarHeight: scale.scale(28) + scale.scale(12) + 36,
          flexibleSpace: PageBackdrop(highContrast: p.highContrast),
          title: Padding(padding: EdgeInsets.symmetric(horizontal: side), child: _title()),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _tabs(false),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _setCard(context, wide: false),
                  ),
                ),
              ],
            ),
          ),
        ),
        for (var c = 0; c * 10 < draft.count; c++) ..._group(context, c, p, side),
        SliverToBoxAdapter(child: SizedBox(height: 24 + mq.padding.bottom)),
      ],
    );
  }

  Widget _title() => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Monkey Fist',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.7),
            ),
            const SizedBox(height: 4),
            Text(
              setSummary(draft),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: appMuted(context)),
            ),
          ],
        ),
      ),
      SettingsButton(onPressed: _settings),
    ],
  );

  Future<void> _settings() async {
    await openSettings(context, widget.progress, widget.audio);
    if (mounted) setState(() {});
  }

  bool _asking = false;

  /// Asks a tester, once, whether to share finished levels: never over a puzzle,
  /// and with neither answer favoured. Leaving without one is a no.
  Future<void> _askToShare() async {
    if (!mounted || _asking || !widget.progress.sharing.ask || ModalRoute.of(context)?.isCurrent != true) return;
    _asking = true;
    final yes = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        Widget answer(String text, bool value) => OutlinedButton(
          key: ValueKey('share-$value'),
          autofocus: !value,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(context, value),
          child: Text(text),
        );
        return AlertDialog(
          scrollable: true,
          title: const Text('Share finished levels?'),
          content: const Text(
            'You’re testing Monkey Fist. Sharing sends Tim, who makes it, each Journey level you finish: your moves and '
            'their timing, the score and the app’s version, with no name or account. It helps him find levels that are '
            'too hard or broken. You can change this in Settings.',
          ),
          actions: [answer('No thanks', false), answer('Share', true)],
        );
      },
    );
    _asking = false;
    widget.progress.sharing.choice = yes ?? false;
    widget.progress.save();
  }

  /// Said beside Play while finished levels are shared. All of it opens Settings, where the
  /// switch is: one target for a finger, and one stop for a keyboard or a TV
  /// remote.
  Widget _sharingNote() => Semantics(
    button: true,
    child: InkWell(
      key: const ValueKey('home-sharing'),
      borderRadius: BorderRadius.circular(8),
      onTap: _settings,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text.rich(
          const TextSpan(
            children: [
              TextSpan(text: 'Finished levels are shared with Tim, who makes this game. Change this in '),
              TextSpan(
                text: 'Settings',
                style: TextStyle(color: kAccent, decoration: TextDecoration.underline, decorationColor: kAccent),
              ),
              TextSpan(text: '.'),
            ],
          ),
          style: TextStyle(fontSize: 12, height: 1.5, color: appMuted(context)),
        ),
      ),
    ),
  );

  /// Journey or Custom, as two toggle buttons.
  Widget _tabs(bool slim) {
    final scheme = Theme.of(context).colorScheme;
    Widget tab(String title, String detail, bool on, VoidCallback tap, Key key) => Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          key: key,
          color: on ? scheme.secondaryContainer : scheme.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: on ? kAccent : scheme.outlineVariant),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: tap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: slim ? 10 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: on ? kAccent : kText),
                  ),
                  const SizedBox(height: 3),
                  Text(detail, style: TextStyle(fontSize: 11, color: appMuted(context))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        tab('Journey', '120 levels', draft.journey, () => _show(journeyOpts), const ValueKey('set-journey')),
        const SizedBox(width: 8),
        tab('Custom', 'Make it yours', !draft.journey, _custom, const ValueKey('set-custom')),
      ],
    );
  }

  /// Progress, Play (the first level without a score) or Continue (the puzzle
  /// in progress), and for Custom a summary of the set and Edit set; then the
  /// unlock rule and the set link.
  List<Widget> _setCard(BuildContext context, {required bool wide}) {
    final scheme = Theme.of(context).colorScheme;
    final muted = appMuted(context);
    final total = draft.count * 3;
    final stars = widget.progress.scoresFor(_code).values.fold<int>(0, (a, b) => a + b.stars);
    final resuming = _inSession && session.active;
    final target = resuming ? session.index : _resume();
    final o = draft;
    return [
      Row(
        children: [
          const Expanded(
            child: Text('Your progress', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          Text('$stars / $total ★', style: const TextStyle(fontSize: 13, color: kAccent)),
        ],
      ),
      const SizedBox(height: 10),
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: stars / total,
          minHeight: 4,
          color: kAccent,
          backgroundColor: scheme.surfaceContainerHighest,
        ),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        autofocus: true, // a TV remote's Select plays at once
        key: const ValueKey('home-play'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        onPressed: () => _open(target),
        icon: const Icon(Icons.play_arrow_rounded),
        label: Text('${resuming ? 'Continue' : 'Play'} level ${target + 1}'),
      ),
      if (widget.progress.sharing.on) ...[
        const SizedBox(height: 6),
        _sharingNote(),
      ],
      if (!o.journey) ...[
        const SizedBox(height: 18),
        Container(
          key: const ValueKey('custom-summary'),
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Seed ${o.seed}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                [
                  '${o.w} × ${o.h} · ${const {'M': 'square + hex', 'S': 'square', 'H': 'hex'}[o.grid]}',
                  'difficulty ${o.min}–${o.max}',
                  if (o.mirrors) 'mirrors',
                  if (o.springs) 'springs',
                ].join(' · '),
                style: TextStyle(fontSize: 12, height: 1.4, color: muted),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('custom-edit'),
                  focusNode: _editButton,
                  onPressed: () => _editSet(wide),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Edit set'),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        o.journey
            ? 'Clear each group’s last level to open the next ten. Play any open level.'
            : 'Every level is open. Ropes fill the chosen grid; difficulty changes how much unlocking they need.',
        style: TextStyle(fontSize: 12, height: 1.5, color: muted),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 20,
        children: [
          for (final (text, tap) in [
            (_copied ? 'Link copied' : 'Copy set link', _copy),
            ('Privacy', () => openPrivacy(context)),
          ])
            TextButton(
              onPressed: tap,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 0)),
              child: Text(text, style: const TextStyle(fontSize: 12, color: kAccent)),
            ),
        ],
      ),
      Text('Tap to slide. Mirrors turn. Springs reverse.', style: TextStyle(fontSize: 11, color: muted)),
    ];
  }

  /// A group of ten levels: a Journey chapter (locked until the one before is
  /// cleared) or a range of Custom levels.
  List<Widget> _group(BuildContext context, int c, Progress p, double side, {double top = 22, double? right}) {
    final first = c * 10, last = math.min(draft.count, first + 10);
    final open = first < p.availableFor(draft);
    final range = 'Levels ${first + 1}–$last';
    final current = _inSession ? session.index : _resume();
    final scores = p.scoresFor(_code);
    final title = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(side, top, right ?? side, 12),
        sliver: SliverToBoxAdapter(
          child: draft.journey
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Chapter ${c + 1}', style: title)),
                        if (!open)
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: appMuted(context),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$range${open ? '' : ' · Clear level $first to unlock'}',
                      style: TextStyle(fontSize: 12, color: appMuted(context)),
                    ),
                  ],
                )
              : Text(range, style: title),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.only(left: side, right: right ?? side),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context);
            final measure = TextPainter(
              text: const TextSpan(
                text: '200',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              textScaler: scale,
              textDirection: Directionality.of(context),
            )..layout();
            final minimum = math.max(48.0, measure.width + 24);
            measure.dispose();
            // Ten to a row, or five, so a chapter's rows are even.
            final fit = ((constraints.crossAxisExtent + 10) / (minimum + 10)).floor().clamp(1, 10);
            final columns = fit >= 10 ? 10 : fit >= 5 ? 5 : fit;
            final width =
                (constraints.crossAxisExtent - (columns - 1) * 10) / columns;
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: math.max(
                  width.clamp(58, 84),
                  scale.scale(18) + scale.scale(10) + 13 + 24,
                ),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, k) => _levelButton(first + k, open, scores[first + k], first + k == current),
                childCount: last - first,
              ),
            );
          },
        ),
      ),
    ];
  }

  Widget _levelButton(int i, bool open, Best? best, bool current) {
    final scheme = Theme.of(context).colorScheme;
    final hc = widget.progress.highContrast;
    final hex = levelHex(draft, i);
    return Opacity(
      opacity: open ? 1 : (hc ? .65 : .45),
      child: Semantics(
        button: true,
        enabled: open,
        excludeSemantics: true,
        onTap: open ? () => _open(i) : null,
        label:
            'Level ${i + 1}, ${hex ? 'hex' : 'square'}${!open ? ', locked' : best == null ? '' : ', ${best.stars} stars${best.crown ? ' and a crown' : ''}'}',
        child: Material(
          color: best != null && !hc ? kSolved : scheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: current
                ? const BorderSide(color: kAccent)
                : hc
                ? BorderSide(color: scheme.outlineVariant)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: open ? () => _open(i) : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GridIcon(hex: hex),
                const SizedBox(height: 2),
                Text(
                  '${i + 1}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (best?.crown ?? false) ...[
                      const CrownIcon(size: 10),
                      const SizedBox(width: 1),
                    ],
                    Text(
                      best == null ? '' : '★' * best.stars + '☆' * (3 - best.stars),
                      style: const TextStyle(
                        fontSize: 10,
                        letterSpacing: 1,
                        color: kAccent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The web slider's thumb: an accent disc with a dark rim and a soft shadow.
