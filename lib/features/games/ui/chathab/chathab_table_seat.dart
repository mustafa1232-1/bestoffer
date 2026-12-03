import 'package:flutter/material.dart';

import '../domino/domino_common.dart';
import 'chathab_avatar.dart';
import 'chathab_cards.dart';

/// A player's name plate (docs/chathab_spec.md v2 "Visual v2"): avatar pin,
/// the real name, their tray of six glasses, and the turn glow. Sized in
/// [unit]s: 1 inside the 900×820 scene, about 0.5 in the bottom strip.
class ChathabSeatPlate extends StatelessWidget {
  const ChathabSeatPlate({
    required this.seat,
    required this.name,
    required this.drunk,
    this.cards,
    this.turn = false,
    this.turnLeft,
    this.turnTotal = 30,
    this.turnKey,
    this.out = false,
    this.walkedOut = false,
    this.winner = false,
    this.speaking = false,
    this.away = false,
    this.unit = 1,
    this.onLongPress,
    super.key,
  });

  final Map<String, dynamic> seat;
  final String name;
  final int drunk;

  /// Cards in hand, shown beside the tray (null: shown elsewhere).
  final int? cards;
  final bool turn;

  /// What is left of the turn, when it is this seat's.
  final Duration? turnLeft;
  final int turnTotal;

  /// Changes with each new turn, so the bar starts over.
  final Object? turnKey;
  final bool out;

  /// Out by walking out (no drink): the tray shows no sour glass.
  final bool walkedOut;
  final bool winner;
  final bool speaking;
  final bool away;
  final double unit;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final u = unit;
    final lit = turn || winner;
    final pin = Container(
      padding: EdgeInsets.all(2 * u),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: speaking ? Colors.greenAccent : Colors.transparent,
          width: 3 * u,
        ),
      ),
      child: ChathabAvatar(
        look: dMap(seat['look']),
        imageUrl: seat['imageUrl'] is String
            ? seat['imageUrl'] as String
            : null,
        out: out,
        radius: 22 * u,
      ),
    );
    final left = turnLeft;
    final plate = Container(
      padding: EdgeInsetsDirectional.fromSTEB(2 * u, 2 * u, 12 * u, 2 * u),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF22325A), Color(0xFF101830)],
        ),
        borderRadius: BorderRadius.circular(24 * u),
        border: Border.all(
          color: lit ? dominoGold : const Color(0x99E9C27A),
          width: (lit ? 4 : 2) * u,
        ),
        boxShadow: [
          if (lit)
            BoxShadow(
              color: dominoGold.withValues(alpha: 0.75),
              blurRadius: 8,
              spreadRadius: 3 * u,
            ),
          const BoxShadow(color: Color(0x66000000), blurRadius: 6),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pin,
          SizedBox(width: 4 * u),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    name,
                    maxLines: 1,
                    style: TextStyle(
                      color: lit ? dominoGold : chathabCream,
                      fontSize: 24 * u,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
                SizedBox(height: 4 * u),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChathabGlassTray(
                        drunk: drunk,
                        out: out,
                        left: walkedOut,
                        size: 18 * u,
                      ),
                      if (cards != null && !out) ...[
                        SizedBox(width: 6 * u),
                        ChathabCardBack(width: 14 * u),
                        Text(
                          ' ${cards!}',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            color: chathabCream,
                            fontSize: 18 * u,
                          ),
                        ),
                      ],
                      if (seat['isBot'] == true) ...[
                        SizedBox(width: 6 * u),
                        Icon(
                          Icons.smart_toy_rounded,
                          size: 18 * u,
                          color: chathabCream,
                        ),
                      ],
                    ],
                  ),
                ),
                if (turn && left != null)
                  Padding(
                    padding: EdgeInsets.only(top: 4 * u),
                    child: _TurnBar(
                      key: ValueKey('turn-$turnKey'),
                      left: left,
                      total: turnTotal,
                      height: 5 * u,
                      width: 96 * u,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      label: [
        name,
        'شرب $drunk من ${ChathabGlassTray.glasses}',
        if (cards != null) '$cards ورقة',
        if (turn) 'دوره',
        if (out) walkedOut ? 'طلع من اللعبة' : 'طلع',
        if (away) 'بعيد',
        if (winner) 'الفائز',
      ].join('، '),
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Opacity(
          opacity: away && !out ? 0.7 : 1,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              plate,
              if (out) ChathabOutStamp(unit: u),
            ],
          ),
        ),
      ),
    );
  }
}

/// The red «طلع» stamp over a plate of a player who drank the sour glass.
class ChathabOutStamp extends StatelessWidget {
  const ChathabOutStamp({this.unit = 1, super.key});

  final double unit;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Transform.rotate(
      angle: -0.22,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 10 * unit,
          vertical: 2 * unit,
        ),
        decoration: BoxDecoration(
          color: chathabCream.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(8 * unit),
          border: Border.all(color: chathabRed, width: 4 * unit),
        ),
        child: Text(
          'طلع',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: chathabRed,
            fontSize: 34 * unit,
            fontWeight: FontWeight.w900,
            height: 1.1,
          ),
        ),
      ),
    ),
  );
}

/// The plate of a chair nobody sits on.
class ChathabEmptyPlate extends StatelessWidget {
  const ChathabEmptyPlate({super.key});

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xF0151A26),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0x55E9C27A), width: 2),
    ),
    child: const FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        'فارغ',
        style: TextStyle(
          color: Colors.white54,
          fontSize: 28,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Above each plate: how many cards are in that hand, or the winner's crown.
class ChathabCountBadge extends StatelessWidget {
  const ChathabCountBadge({
    required this.cards,
    this.winner = false,
    this.empty = false,
    super.key,
  });

  final int cards;
  final bool winner;
  final bool empty;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: winner
          ? dominoGold
          : (empty ? const Color(0xF0151A26) : const Color(0xFF14213D)),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xAAE9C27A), width: 2),
      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 5)],
    ),
    child: empty
        ? const SizedBox.shrink()
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: winner
                ? const Text(
                    '👑',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: 34),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ChathabCardBack(width: 22),
                      Text(
                        ' $cards',
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                          color: chathabCream,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
          ),
  );
}

/// A speech bubble (chat, phrases, reactions) under a plate.
class ChathabBubble extends StatelessWidget {
  const ChathabBubble({required this.text, this.fontSize = 24, super.key});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: fontSize * 0.6,
      vertical: fontSize * 0.3,
    ),
    decoration: BoxDecoration(
      color: chathabCream,
      borderRadius: BorderRadius.circular(fontSize * 0.8),
      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4)],
    ),
    child: Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      textScaler: TextScaler.noScaling,
      style: TextStyle(color: chathabRoast, fontSize: fontSize, height: 1.2),
    ),
  );
}

/// The turn clock as a thin bar that empties; still when motion is off.
class _TurnBar extends StatelessWidget {
  const _TurnBar({
    required this.left,
    required this.total,
    required this.height,
    required this.width,
    super.key,
  });

  final Duration left;
  final int total;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    final start = (left.inMilliseconds / (total * 1000)).clamp(0.0, 1.0);
    Widget bar(double v) => ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        width: width,
        height: height,
        child: LinearProgressIndicator(
          value: v,
          backgroundColor: const Color(0x33FFFFFF),
          color: v < 0.25 ? chathabRed : dominoGold,
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return bar(start);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: start, end: 0),
        duration: left,
        builder: (_, v, _) => bar(v),
      ),
    );
  }
}

/// The HUD's turn clock: a ring that empties around the seconds left; still
/// (and redrawn only by the table) when motion is off.
class ChathabTurnRing extends StatelessWidget {
  const ChathabTurnRing({
    required this.left,
    required this.total,
    this.size = 30,
    this.mine = false,
    super.key,
  });

  final Duration left;
  final int total;
  final double size;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final start = (left.inMilliseconds / (total * 1000)).clamp(0.0, 1.0);
    Widget ring(double v) => SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xCC14213D),
          shape: BoxShape.circle,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              value: v,
              strokeWidth: size * 0.11,
              backgroundColor: const Color(0x33FFFFFF),
              color: v < 0.25 ? chathabRed : dominoGold,
            ),
            Center(
              child: Text(
                '${(v * total).ceil()}',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: mine ? dominoGold : chathabCream,
                  fontSize: size * 0.4,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return ring(start);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: start, end: 0),
        duration: left,
        builder: (_, v, _) => ring(v),
      ),
    );
  }
}
