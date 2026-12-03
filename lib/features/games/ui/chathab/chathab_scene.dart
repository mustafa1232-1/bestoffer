import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domino/domino_common.dart';
import 'chathab_cards.dart';
import 'chathab_table_fx.dart';
import 'chathab_table_seat.dart';

/// The three chairs of the café scene (assets/games/chathab/scene.webp).
enum ChathabSpot { left, center, right }

/// Everything below is in scene pixels (docs/chathab_spec.md v2 "Visual v2").
const chathabSceneSize = Size(900, 820);

/// Where the baked plate is (ours covers it), the baked crown/space above
/// it (the card-count badge covers it), and the character's head.
const _plates = {
  ChathabSpot.left: Rect.fromLTRB(66, 154, 254, 246),
  ChathabSpot.center: Rect.fromLTRB(356, 108, 546, 204),
  ChathabSpot.right: Rect.fromLTRB(676, 154, 852, 248),
};
const _badges = {
  ChathabSpot.left: Rect.fromLTRB(122, 102, 198, 158),
  ChathabSpot.center: Rect.fromLTRB(410, 56, 490, 114),
  ChathabSpot.right: Rect.fromLTRB(725, 102, 801, 158),
};
const _heads = {
  ChathabSpot.left: Offset(119, 338),
  ChathabSpot.center: Offset(466, 293),
  ChathabSpot.right: Offset(805, 338),
};

/// The baked card fan on the felt, covered by our pile.
const _pileCover = Rect.fromLTRB(292, 568, 526, 732);

/// The steaming glass on the table: where every penalty glass starts.
const chathabTeaPoint = Offset(181, 640);

/// The viewer sits at the bottom edge (not drawn).
const chathabBottomPoint = Offset(450, 740);

/// What must stay in view however the screen is shaped.
const _keep = Rect.fromLTRB(40, 50, 860, 760);

Offset chathabSpotHead(ChathabSpot spot) => _heads[spot]!;

/// Opponents in turn order after the viewer → chairs: 1 → center;
/// 2 → left, right; 3 → left, center, right.
List<ChathabSpot> chathabSpotsFor(int opponents) => switch (opponents) {
  <= 0 => const [],
  1 => const [ChathabSpot.center],
  2 => const [ChathabSpot.left, ChathabSpot.right],
  _ => const [ChathabSpot.left, ChathabSpot.center, ChathabSpot.right],
};

/// The three seated characters of the 3D page (docs/chathab_spec.md v4).
const chathabSeatKindNames = ['shab', 'haji', 'saad'];
const _defaultKinds = {
  ChathabSpot.left: 'shab',
  ChathabSpot.center: 'haji',
  ChathabSpot.right: 'saad',
};

/// The character a player's Maslaki look asks for.
String chathabPreferredKind(Map<String, dynamic> look) {
  final person = '${look['person'] ?? ''}'.toLowerCase();
  if (RegExp('khala|doctora|saad|sara|noor|zahraa|maryam').hasMatch(person)) return 'saad';
  if (RegExp('haji|sheikh|ustath|ustadh|pasha').hasMatch(person)) {
    return 'haji';
  }
  return 'shab';
}

/// One character per chair, never twice at a table (v4 rule): a look picks
/// its kind when nobody took it yet; the others get their chair's default
/// (left shab, centre haji, right saad) or whatever is still free.
Map<ChathabSpot, String> chathabSeatKinds(
  Map<ChathabSpot, Map<String, dynamic>> looks,
) {
  final spots = [
    for (final spot in ChathabSpot.values)
      if (looks.containsKey(spot)) spot,
  ];
  final kinds = <ChathabSpot, String>{};
  for (final spot in spots) {
    final want = chathabPreferredKind(looks[spot]!);
    if (!kinds.containsValue(want)) kinds[spot] = want;
  }
  for (final spot in spots) {
    if (kinds.containsKey(spot)) continue;
    final fallback = _defaultKinds[spot]!;
    kinds[spot] = kinds.containsValue(fallback)
        ? chathabSeatKindNames.firstWhere((k) => !kinds.containsValue(k))
        : fallback;
  }
  return kinds;
}

/// Where the 3D page drew one opponent, in 0..1 of its viewport.
class ChathabAnchor {
  const ChathabAnchor({required this.head, required this.hand, this.scale = 1});

  final Offset head;
  final Offset hand;
  final double scale;

  /// `{head:[x,y], hand:[x,y], scale:s}`, or null when it is not one.
  static ChathabAnchor? parse(Object? raw) {
    if (raw is! Map) return null;
    final head = chathabAnchorPoint(raw['head']);
    if (head == null) return null;
    final scale = raw['scale'];
    return ChathabAnchor(
      head: head,
      hand: chathabAnchorPoint(raw['hand']) ?? head.translate(0, 0.12),
      scale: scale is num && scale.isFinite
          ? scale.toDouble().clamp(0.5, 2.0)
          : 1,
    );
  }
}

/// `[x, y]` in 0..1 (a little outside is fine: a cut-off character).
Offset? chathabAnchorPoint(Object? raw) {
  if (raw is! List || raw.length < 2) return null;
  final x = raw[0], y = raw[1];
  if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
  return Offset(
    x.toDouble().clamp(-0.25, 1.25),
    y.toDouble().clamp(-0.25, 1.25),
  );
}

/// The 3D page's anchors by chair, and the middle of the played cards.
class ChathabAnchors {
  const ChathabAnchors({required this.seats, this.pile});

  final Map<ChathabSpot, ChathabAnchor> seats;
  final Offset? pile;

  /// Until the page says where it drew everyone: its default composition.
  static const fallback = ChathabAnchors(
    seats: {
      ChathabSpot.left: ChathabAnchor(
        head: Offset(0.14, 0.40),
        hand: Offset(0.25, 0.56),
        scale: 1.15,
      ),
      ChathabSpot.center: ChathabAnchor(
        head: Offset(0.5, 0.32),
        hand: Offset(0.5, 0.47),
        scale: 0.85,
      ),
      ChathabSpot.right: ChathabAnchor(
        head: Offset(0.86, 0.40),
        hand: Offset(0.75, 0.56),
        scale: 1.15,
      ),
    },
    pile: Offset(0.5, 0.6),
  );
}

/// One taken chair: its plate and badge (built by the table), a bubble,
/// and how dark the character is drawn (out players fade).
class ChathabSceneSeat {
  const ChathabSceneSeat({
    required this.spot,
    required this.plate,
    required this.badge,
    this.bubble,
    this.dim = 0,
    this.key,
  });

  final ChathabSpot spot;
  final Widget plate;
  final Widget badge;
  final String? bubble;
  final double dim;
  final Key? key;
}

/// A glass on its way to [to] (scene pixels); [tick] makes it start over.
class ChathabSceneDrink {
  const ChathabSceneDrink({
    required this.tick,
    required this.to,
    required this.sour,
    this.spot,
  });

  final int tick;
  final Offset to;
  final bool sour;

  /// The character to tint when the glass was sour (null: the viewer).
  final ChathabSpot? spot;
}

/// The café scene in a fixed-aspect box, scaled like BoxFit.cover (but never
/// cutting the chairs or the felt), with our overlays in scene pixels. The
/// camera leans (≤ 6 %) toward [focus] with an implicit 600 ms move.
class ChathabScene extends StatelessWidget {
  const ChathabScene({
    required this.seats,
    required this.pile,
    this.focus,
    this.drinks = const [],
    this.showPile = true,
    this.animatedBackground,
    this.anchors,
    this.topInset = 0,
    this.bottomInset = 0,
    super.key,
  });

  final List<ChathabSceneSeat> seats;
  final int pile;
  final Offset? focus;
  final List<ChathabSceneDrink> drinks;
  final bool showPile;

  /// A bundled low-poly renderer. Null keeps the universally supported
  /// illustrated fallback (also used when WebGL or a web view is unavailable).
  final Widget? animatedBackground;

  /// Where the 3D page drew the opponents (null: its default composition).
  final ChathabAnchors? anchors;

  /// The HUD over the top and the viewer's hand over the bottom: the 2.5D
  /// scene fits between them; the 3D page fills the box under them.
  final double topInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (_, box) {
        if (animatedBackground case final live?) {
          return _live(live, Size(box.maxWidth, box.maxHeight));
        }
        final w = box.maxWidth;
        final h = math.max(1.0, box.maxHeight - topInset - bottomInset * 0.75);
        final cover = math.max(
          w / chathabSceneSize.width,
          h / chathabSceneSize.height,
        );
        final keep = math.min(w / _keep.width, h / _keep.height);
        final f = focus;
        final s = math.min(cover, keep) * (f == null ? 1 : 1.05);
        final c = f == null ? _keep.center : Offset.lerp(_keep.center, f, 0.4)!;
        double place(double view, double scene, double centre) {
          final size = scene * s;
          if (size <= view) return (view - size) / 2;
          return (view / 2 - centre * s).clamp(view - size, 0.0);
        }

        // Vertically the chairs' plates never slide under the HUD: the top of
        // what must stay in view wins over the bottom (the hand covers it).
        var ty = place(h, chathabSceneSize.height, c.dy);
        if (chathabSceneSize.height * s > h) {
          ty = math.min(-_keep.top * s, math.max(ty, h - _keep.bottom * s));
        }
        final camera = Matrix4.diagonal3Values(s, s, 1)
          ..setTranslationRaw(
            place(w, chathabSceneSize.width, c.dx),
            topInset + ty,
            0,
          );
        return ClipRect(
          child: ColoredBox(
            color: chathabCoffee,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // A tall screen shows more than the scene: a warm café dusk
                // fills the bands around it. (Not the scene itself: its baked
                // crown and plates would show there uncovered.)
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF1A1009),
                          Color(0xFF2A1A0E),
                          Color(0xFF1A1009),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: chathabSceneSize.width,
                  height: chathabSceneSize.height,
                  child: AnimatedContainer(
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 600),
                    curve: Curves.easeInOutCubic,
                    transform: camera,
                    child: _stage(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _stage() {
    final taken = {for (final s in seats) s.spot: s};
    final tinted = {
      for (final d in drinks)
        if (d.sour && d.spot != null) d.spot!,
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // The café itself never repaints.
        Positioned.fill(
          child: RepaintBoundary(
            child: Image.asset(
              'assets/games/chathab/scene.webp',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, 0.6),
                    radius: 0.9,
                    colors: [Color(0xFF2C4A3E), Color(0xFF3A2414)],
                  ),
                ),
              ),
            ),
          ),
        ),
        // The sliver of the old title bar at the very top.
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 54,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [chathabCoffee, chathabCoffee, Color(0x000C0806)],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
        ),
        // ...and a soft edge at the bottom of the felt.
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 40,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x000C0806), Color(0xB30C0806)],
              ),
            ),
          ),
        ),
        // Dark chairs: nobody there, or out of the game.
        for (final spot in ChathabSpot.values)
          if (!taken.containsKey(spot) ||
              taken[spot]!.dim > 0 ||
              tinted.contains(spot))
            _shade(spot, taken[spot]?.dim ?? 0.78, sour: tinted.contains(spot)),
        // Our felt patch over the baked card fan, and the pile on it.
        Positioned.fromRect(
          rect: _pileCover,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF465545),
              borderRadius: BorderRadius.circular(60),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xFF465545),
                  blurRadius: 8,
                  spreadRadius: 10,
                ),
              ],
            ),
            child: showPile && pile > 0
                ? Center(
                    child: RepaintBoundary(child: ChathabPile(count: pile)),
                  )
                : null,
          ),
        ),
        for (final spot in ChathabSpot.values) ...[
          Positioned.fromRect(
            rect: _badges[spot]!,
            child:
                taken[spot]?.badge ??
                const ChathabCountBadge(cards: 0, empty: true),
          ),
          Positioned.fromRect(
            key: taken[spot]?.key,
            rect: _plates[spot]!,
            child:
                taken[spot]?.plate ??
                ChathabEmptyPlate(key: ValueKey('chathab-empty-${spot.name}')),
          ),
          if (taken[spot]?.bubble case final text?)
            Positioned(
              left: _plates[spot]!.center.dx - 150,
              width: 300,
              top: _plates[spot]!.bottom + 8,
              child: Center(child: ChathabBubble(text: text, fontSize: 26)),
            ),
        ],
        for (final d in drinks)
          Positioned.fill(
            child: ChathabDrinkFx(
              key: ValueKey('drink-${d.tick}'),
              from: chathabTeaPoint,
              to: d.to,
              sour: d.sour,
            ),
          ),
      ],
    );
  }

  /// The live 3D page fills the box; the plates, badges, bubbles and glasses
  /// follow where it says it drew everyone (no baked art to cover).
  /// [v] kept within [lo]..[hi]; [lo] wins when the box is too small.
  static double _within(double v, double lo, double hi) =>
      math.max(lo, math.min(v, math.max(lo, hi)));

  Widget _live(Widget page, Size box) {
    final w = box.width, h = box.height;
    final marks = anchors ?? ChathabAnchors.fallback;
    // Scene pixels → screen: about what the 2.5D camera does on a phone.
    final double k = (math.min(w, h * 1.2) / 900).clamp(0.34, 0.62);
    Offset px(Offset p) => Offset(p.dx * w, p.dy * h);
    final middle = px(marks.pile ?? ChathabAnchors.fallback.pile!);
    final overlays = <Widget>[];
    final bubbles = <Widget>[];
    for (final seat in seats) {
      final mark =
          marks.seats[seat.spot] ?? ChathabAnchors.fallback.seats[seat.spot]!;
      final double u = k * mark.scale.clamp(0.75, 1.35);
      final head = px(mark.head), hand = px(mark.hand);
      final plate = _plates[seat.spot]!.size * u;
      final double cx = _within(
        head.dx,
        plate.width / 2 + 2,
        w - plate.width / 2 - 2,
      );
      final double top = _within(
        head.dy - plate.height - 36 * u,
        math.min(topInset, h - plate.height),
        h - bottomInset - plate.height,
      );
      final badge = _badges[seat.spot]!.size * u;
      overlays
        ..add(
          Positioned(
            left: (hand.dx - badge.width / 2).clamp(
              0.0,
              math.max(0.0, w - badge.width),
            ),
            // Kept above the viewer's held fan (bottomInset), never under it.
            top: _within(
              hand.dy - badge.height / 2,
              topInset,
              h - bottomInset - badge.height,
            ),
            width: badge.width,
            height: badge.height,
            child: FittedBox(
              child: SizedBox.fromSize(
                size: _badges[seat.spot]!.size,
                child: seat.badge,
              ),
            ),
          ),
        )
        ..add(
          Positioned(
            key: seat.key,
            left: cx - plate.width / 2,
            top: top,
            width: plate.width,
            height: plate.height,
            child: FittedBox(
              child: SizedBox.fromSize(
                size: _plates[seat.spot]!.size,
                child: seat.plate,
              ),
            ),
          ),
        );
      if (seat.bubble case final text?) {
        final bw = math.min(w * 0.6, 300 * u * 1.4);
        final double font = math.max(12, 30 * u);
        // About two lines of bubble; when that would run into the viewer's
        // hand, the bubble goes above the plate instead.
        final below = top + plate.height + 4 + font * 3.2 <= h - bottomInset;
        bubbles.add(
          Positioned(
            left: (cx - bw / 2).clamp(0.0, math.max(0.0, w - bw)),
            width: bw,
            top: below ? top + plate.height + 4 : null,
            bottom: below ? null : h - top + 4,
            child: Center(
              child: ChathabBubble(text: text, fontSize: font),
            ),
          ),
        );
      }
    }
    final heads = {
      for (final seat in seats)
        seat.spot: px(
          (marks.seats[seat.spot] ?? ChathabAnchors.fallback.seats[seat.spot]!)
              .head,
        ),
    };
    final viewer = Offset(w / 2, h - bottomInset - 20);
    return ClipRect(
      child: ColoredBox(
        color: chathabCoffee,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: page),
            if (showPile && pile > 0)
              Positioned(
                left: middle.dx + 18,
                top: middle.dy - 12,
                child: Semantics(
                  label: 'الكومة $pile ورقة',
                  child: Container(
                    key: const ValueKey('chathab-pile'),
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: dominoGold,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Color(0x88000000), blurRadius: 4),
                      ],
                    ),
                    child: Text(
                      '$pile',
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        color: chathabRoast,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            ...overlays,
            ...bubbles,
            for (final d in drinks)
              Positioned(
                left: 0,
                top: 0,
                width: w / k,
                height: h / k,
                child: Transform.scale(
                  scale: k,
                  alignment: Alignment.topLeft,
                  child: ChathabDrinkFx(
                    key: ValueKey('drink-${d.tick}'),
                    from: middle / k,
                    to: (d.spot == null ? viewer : heads[d.spot] ?? viewer) / k,
                    sour: d.sour,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A dark (or sour green) glow over one character.
  Widget _shade(ChathabSpot spot, double dim, {bool sour = false}) {
    final head = _heads[spot]!;
    final colour = sour ? const Color(0xFF9DB82E) : Colors.black;
    return Positioned(
      left: head.dx - 260,
      top: head.dy - 230,
      width: 520,
      height: 560,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 0.5,
              colors: [
                colour.withValues(alpha: sour ? 0.45 : dim),
                colour.withValues(alpha: sour ? 0.25 : dim * 0.8),
                colour.withValues(alpha: 0),
              ],
              stops: const [0, 0.7, 1],
            ),
          ),
        ),
      ),
    );
  }
}
