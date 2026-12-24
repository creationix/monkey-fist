// The privacy policy, inside the app: both stores ask for that, and it opens no
// browser. assets/privacy.md is a copy of the site's privacy.md, which a test
// keeps the same.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

Future<void> openPrivacy(BuildContext context) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const PrivacyScreen()));

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static final _policy = rootBundle.loadString('assets/privacy.md');

  /// The policy's paragraphs and list items, each on one line.
  static List<String> paragraphs(String markdown) => markdown
      .split(RegExp(r'\n\n|\n(?=- )'))
      .map((each) => each.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((each) => each.isNotEmpty && !each.startsWith('# '))
      .toList();

  /// `**bold**` is all the policy uses.
  static Widget _paragraph(String text) {
    final parts = text.replaceFirst(RegExp(r'^- '), '').split('**');
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, part) in parts.indexed)
            TextSpan(text: part, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
        ],
      ),
      style: const TextStyle(fontSize: 15, height: 1.5),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy policy')),
    body: FutureBuilder(
      future: _policy,
      builder: (context, policy) => ListView(
        padding: EdgeInsets.symmetric(horizontal: pageSide(MediaQuery.sizeOf(context).width, max: 600), vertical: 16),
        children: [
          // Each takes the focus, so a TV remote can move down the page.
          for (final each in paragraphs(policy.data ?? ''))
            Focus(
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: _paragraph(each)),
            ),
        ],
      ),
    ),
  );
}
