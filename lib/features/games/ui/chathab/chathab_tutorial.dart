import 'package:flutter/material.dart';

import '../../../mimo/mimo_character.dart';
import '../domino/domino_common.dart';
import 'chathab_cards.dart';

/// How to play «چاي وچذب», in four short steps that Mimo hosts, drawn
/// with the real cards and the tea-glass tray (docs/chathab_spec.md v2).
/// Needs no server, so it opens even while the lobby does not.
class ChathabTutorialScreen extends StatefulWidget {
  const ChathabTutorialScreen({super.key});

  @override
  State<ChathabTutorialScreen> createState() => _ChathabTutorialScreenState();
}

class _ChathabTutorialScreenState extends State<ChathabTutorialScreen> {
  final _pages = PageController();
  int _step = 0;

  static const _steps = [
    (
      'ورقة الطاولة',
      'كل لاعب بإيده 5 ورقات. بكل جولة الطاولة تختار ورقة: ميمو (A) لو الباشا (K) لو الست (Q). والچذّاب ★ يحسب أي ورقة.',
      MimoMood.waving,
    ),
    (
      'العب وگول',
      'بدورك نزّل من ورقة إلى 3 ورقات مقلوبة وكأنها كلها ورقة الطاولة. تگدر تصدگ… أو تچذب شوية 😉',
      MimoMood.wink,
    ),
    (
      'چذّاب!',
      'ما صدگت اللي قبلك؟ اضغط «چذّاب!» وتنقلب الورق. إذا طلع يچذب هو يشرب استكان، وإذا طلع صادق أنت تشربه.',
      MimoMood.laughing,
    ),
    (
      'صينية الاستكانات',
      'كل لاعب عنده صينية بيها 6 استكانات، واحد بس منها حامض 😖 ومحد يدري وين. كل ما تشرب يقل الحلو وتزيد الفرصة: 1 من 6، بعدين 1 من 5… اللي يطلعله الحامض يطلع، وآخر واحد يبقى هو الفائز 🏆',
      MimoMood.thinking,
    ),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) {
    if (step >= _steps.length) return Navigator.of(context).pop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(step);
    } else {
      _pages.animateToPage(
        step,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps.length - 1;
    return Scaffold(
      backgroundColor: chathabCoffee,
      appBar: AppBar(
        backgroundColor: chathabCoffee,
        foregroundColor: chathabCream,
        title: const Text('شلون نلعب چاي وچذب؟'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _step = i),
                    children: [
                      for (final (i, step) in _steps.indexed)
                        _page(i, step.$1, step.$2, step.$3),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _steps.length; i++)
                      AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _step ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _step
                              ? dominoGold
                              : chathabCream.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Row(
                    children: [
                      if (_step > 0)
                        TextButton(
                          onPressed: () => _go(_step - 1),
                          style: TextButton.styleFrom(
                            foregroundColor: chathabCream,
                          ),
                          child: const Text('رجوع'),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: ValueKey(
                            last
                                ? 'chathab-tutorial-done'
                                : 'chathab-tutorial-next',
                          ),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            backgroundColor: dominoGold,
                            foregroundColor: chathabCoffee,
                            textStyle: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: () => _go(_step + 1),
                          child: Text(
                            last ? 'فهمت، يلا نلعب' : 'التالي',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(int i, String title, String body, MimoMood mood) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
    children: [
      SizedBox(height: 200, child: _art(i, mood)),
      const SizedBox(height: 14),
      Text(
        '${i + 1}. $title',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: dominoGold,
          fontSize: 24,
          fontWeight: FontWeight.w900,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        body,
        textAlign: TextAlign.center,
        style: const TextStyle(color: chathabCream, fontSize: 16, height: 1.6),
      ),
    ],
  );

  /// Mimo beside what the step is about.
  Widget _art(int i, MimoMood mood) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    final mimo = SizedBox(
      width: 110,
      height: 130,
      child: MimoCharacter(mood: mood, animate: animate, semanticLabel: 'ميمو'),
    );
    final Widget thing = switch (i) {
      // The four faces of the deck.
      0 => Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        children: [
          for (final kind in chathabKindNames.keys)
            ChathabCard(kind: kind, width: 46),
        ],
      ),
      // Three cards played face down.
      1 => Stack(
        alignment: Alignment.center,
        children: [
          for (final (n, angle) in const [(0, -0.22), (1, 0.0), (2, 0.22)])
            Transform.translate(
              offset: Offset((n - 1) * 22.0, 0),
              child: Transform.rotate(
                angle: angle,
                child: const ChathabCardBack(width: 52),
              ),
            ),
        ],
      ),
      // The call turns them over: these two were not the table card.
      2 => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF14213D),
              border: Border.all(color: dominoGold, width: 2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'چذّاب!',
              style: TextStyle(
                color: chathabCream,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChathabCard(kind: 'king', width: 42),
                SizedBox(width: 4),
                ChathabCard(kind: 'queen', width: 42),
              ],
            ),
          ),
        ],
      ),
      // The tray: two sweet glasses gone, the sour one hides in the other 4.
      _ => const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ChathabGlassTray(drunk: 2, size: 26),
          SizedBox(height: 10),
          Text(
            'حلو 😮‍💨  ·  حامض! 😖',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: chathabCream,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'الفرصة هسة 1 من 4',
            style: TextStyle(color: dominoGold, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        mimo,
        const SizedBox(width: 10),
        Flexible(child: thing),
      ],
    );
  }
}

Future<void> showChathabTutorial(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const ChathabTutorialScreen()));
