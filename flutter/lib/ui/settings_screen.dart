import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/progress.dart';
import '../game/sharing.dart';
import 'audio.dart';
import 'theme.dart';

/// The same entry point, in the same corner, on the journey and puzzle screens.
class SettingsButton extends StatelessWidget {
  final VoidCallback onPressed;
  const SettingsButton({super.key, required this.onPressed});
  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: 'Settings',
    onPressed: onPressed,
    icon: const Icon(Icons.settings_outlined),
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
  );
}

Future<void> openSettings(
  BuildContext context,
  Progress progress,
  SfxPlayer audio,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => SettingsScreen(progress: progress, audio: audio),
  ),
);

class SettingsScreen extends StatefulWidget {
  final Progress progress;
  final SfxPlayer audio;
  const SettingsScreen({
    super.key,
    required this.progress,
    required this.audio,
  });
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  void _change(VoidCallback update) {
    setState(() {
      update();
      widget.progress.save();
      widget.audio.setSetting(widget.progress.soundLevel);
      widget.audio.music.setSetting(widget.progress.music);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    final mq = MediaQuery.of(context);
    final side = math.max(
      pageSide(mq.size.width, max: 600),
      math.max(mq.padding.left, mq.padding.right),
    );
    final music = widget.audio.music.supported;
    return Scaffold(
      body: DecoratedBox(
        decoration: appBackground(p.highContrast),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              // Back stays reachable however far the page scrolls.
              pinned: true,
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              toolbarHeight: 72,
              flexibleSpace: PageBackdrop(highContrast: p.highContrast),
              title: Padding(
                padding: EdgeInsets.symmetric(horizontal: side - 10),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Settings',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                side,
                8,
                side,
                24 + mq.padding.bottom,
              ),
              sliver: SliverList.list(
                children: [
                  _section('AUDIO', [
                    _choice(
                      'sound',
                      'Sound effects',
                      Icons.volume_up_outlined,
                      p.soundLevel,
                      const {'off': 'Off', 'soft': 'Soft', 'full': 'Full'},
                      (v) => _change(() => p.soundLevel = v),
                    ),
                    if (music) ...[
                      const SizedBox(height: 24),
                      _choice(
                        'music',
                        'Music',
                        Icons.music_note_outlined,
                        p.music,
                        const {'off': 'Off', 'soft': 'Soft', 'full': 'Full'},
                        (v) => _change(() => p.music = v),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Music plays during puzzles and pauses in menus.',
                        style: TextStyle(
                          fontSize: 12,
                          color: appMuted(context),
                        ),
                      ),
                    ],
                  ]),
                  _section('GAMEPLAY', [
                    _choice(
                      'speed',
                      'Movement speed',
                      Icons.speed_rounded,
                      p.speed,
                      const {
                        'slow': 'Slow',
                        'normal': 'Normal',
                        'fast': 'Fast',
                      },
                      (v) => _change(() => p.speed = v),
                    ),
                  ]),
                  _section('APPEARANCE', [
                    _choice(
                      'graphics',
                      'Art style',
                      Icons.layers_outlined,
                      p.graphics,
                      const {'rope': 'Rope', 'tiles': 'Tiles'},
                      (v) => _change(() => p.graphics = v),
                    ),
                    const SizedBox(height: 24),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      key: const ValueKey('settings-contrast'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'High contrast',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Black backgrounds and clearer grid lines.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: p.highContrast,
                      onChanged: (v) => _change(() => p.highContrast = v),
                    ),
                  ]),
                  _section('FEEDBACK', [
                    OutlinedButton.icon(
                      key: const ValueKey('settings-feedback'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: kText,
                      ),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => FeedbackDialog(sharing: p.sharing),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                      label: const Text('Send feedback'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'A bug, a level that felt wrong, an idea: Tim, who makes Monkey Fist, reads every note.',
                      style: TextStyle(fontSize: 12, color: appMuted(context)),
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    // Shows whether finished levels are shared now, which
                    // before they choose depends on where the app came from
                    // (game/sharing.dart), and sets their choice.
                    SwitchListTile(
                      key: const ValueKey('settings-share'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Share finished levels with Tim, who makes this game.',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Sends the level, your moves and their timing, the score and the app’s version, with no name or account.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: p.sharing.on,
                      onChanged: (v) => _change(() => p.sharing.choice = v),
                    ),
                  ]),
                  Text(
                    'Changes are saved automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: appMuted(context)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Monkey Fist $appVersion (build $appBuild)',
                    key: const ValueKey('settings-version'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: appMuted(context)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w700,
            color: appMuted(context),
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _choice(
    String id,
    String label,
    IconData icon,
    String value,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Icon(icon, size: 20, color: appMuted(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          var widest = 0.0;
          for (final label in options.values) {
            final measure = TextPainter(
              text: TextSpan(
                text: label,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              textScaler: MediaQuery.textScalerOf(context),
              textDirection: Directionality.of(context),
            )..layout();
            if (measure.width > widest) widest = measure.width;
            measure.dispose();
          }
          final vertical =
              (widest + 24) * options.length > constraints.maxWidth;
          return SizedBox(
            width: constraints.maxWidth,
            child: SegmentedButton<String>(
              key: ValueKey('settings-$id'),
              showSelectedIcon: false,
              direction: vertical ? Axis.vertical : Axis.horizontal,
              expandedInsets: vertical ? null : EdgeInsets.zero,
              segments: [
                for (final e in options.entries)
                  ButtonSegment(value: e.key, label: Text(e.value)),
              ],
              selected: {value},
              onSelectionChanged: (v) => change(v.single),
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8),
                ),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? kAccent
                      : Theme.of(context).colorScheme.surface,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? const Color(0xff14242a)
                      : kText,
                ),
              ),
            ),
          );
        },
      ),
    ],
  );
}

/// A note to Tim: a few lines of text, sent to his inbox with the app's version
/// and the device's system version (Sharing.noteText). It stays open after a
/// note is sent, to say so.
class FeedbackDialog extends StatefulWidget {
  final Sharing sharing;
  const FeedbackDialog({super.key, required this.sharing});

  @override
  State<FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<FeedbackDialog> {
  final _text = TextEditingController();
  late final _field = FocusNode(onKeyEvent: _fieldKey);
  final _send = FocusNode(), _close = FocusNode();
  bool _sending = false, _sent = false;
  String _status = '';

  @override
  void dispose() {
    _text.dispose();
    _field.dispose();
    _send.dispose();
    _close.dispose();
    super.dispose();
  }

  /// A text field keeps the arrow keys for its caret, which would hold a TV
  /// remote in it for good. With the caret at the end (always, in an empty
  /// field), Down moves on to the buttons.
  KeyEventResult _fieldKey(FocusNode node, KeyEvent e) {
    final caret = _text.selection;
    if (e is KeyUpEvent ||
        e.logicalKey != LogicalKeyboardKey.arrowDown ||
        !caret.isCollapsed ||
        (caret.end >= 0 && caret.end < _text.text.length)) {
      return KeyEventResult.ignored;
    }
    node.focusInDirection(TraversalDirection.down);
    return KeyEventResult.handled;
  }

  Future<void> _submit() async {
    final note = _text.text.trim();
    if (note.isEmpty || _sending) return;
    // Send is about to be disabled, and a disabled button can't keep the
    // focus: a remote or a keyboard waits on the other button.
    if (_send.hasFocus) _close.requestFocus();
    setState(() {
      _sending = true;
      _status = '';
    });
    final error = await widget.sharing.sendFeedback(widget.sharing.noteText(note));
    if (!mounted) return;
    setState(() {
      _sending = false;
      _status = error ?? 'Thanks: Tim will see it.';
      if (error == null) {
        _sent = true;
        _text.clear();
      }
    });
    // Sent: on to Done, which also puts a phone's keyboard away.
    if (error == null) _close.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = appMuted(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Send feedback',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('feedback-text'),
                controller: _text,
                focusNode: _field,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                maxLength: 3200,
                textCapitalization: TextCapitalization.sentences,
                // Enables Send once there's something to send.
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Your note goes to Tim with the app’s version and your device’s system version.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _status,
                    key: const ValueKey('feedback-status'),
                    style: const TextStyle(fontSize: 14, color: kAccent),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              // Side by side, or one above the other when large text needs the room.
              Wrap(
                alignment: WrapAlignment.end,
                runSpacing: 8,
                children: [
                  TextButton(
                    key: const ValueKey('feedback-close'),
                    focusNode: _close,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () => Navigator.pop(context),
                    child: Text(_sent ? 'Done' : 'Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('feedback-send'),
                    focusNode: _send,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: _sending || _text.text.trim().isEmpty ? null : _submit,
                    child: Text(_sending ? 'Sending…' : 'Send'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
