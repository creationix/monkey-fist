// A ring around whatever a TV remote, a gamepad or a keyboard has focused, over
// the whole app: Material's own focus shading is too faint to follow from a sofa.
// Touch and the mouse never show it (Flutter's highlight mode is "touch" then).
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'theme.dart';

class FocusRing extends StatefulWidget {
  final Widget child;
  const FocusRing({super.key, required this.child});

  /// Focus nodes that show their focus their own way, such as the board's chosen rope.
  static final ringless = <FocusNode>{};

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  Rect? _rect;

  @override
  void initState() {
    super.initState();
    // Each frame, as focus moves or what's focused scrolls into view.
    SchedulerBinding.instance.addPersistentFrameCallback(_check);
  }

  void _check(Duration _) {
    if (!mounted) return;
    final node = FocusManager.instance.primaryFocus;
    final show = FocusManager.instance.highlightMode == FocusHighlightMode.traditional &&
        node != null &&
        node is! FocusScopeNode &&
        node.context != null &&
        !FocusRing.ringless.contains(node);
    final rect = show ? node.rect : null;
    if (rect != _rect) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _rect = rect);
      });
      SchedulerBinding.instance.scheduleFrame();
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      if (_rect != null)
        Positioned.fromRect(
          rect: _rect!.inflate(3),
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kAccent, width: 3),
              ),
            ),
          ),
        ),
    ],
  );
}
