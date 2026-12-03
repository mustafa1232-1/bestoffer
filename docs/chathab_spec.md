# «چاي وچذب» — family bluffing card game (spec + contract)

## Rule change (2026-11-28, owner) — last card is called at once

When a player lays their LAST card(s), the next seat holding cards calls «چذّاب!» automatically
(`call` event with `auto: true`; the client shows a bubble). `state.autoCallEmpty === false` turns it
off (rigged unit tests only); tables saved before the change have no flag and get the rule too.

## Visual v5 (2026-11-27) — REAL 3D square table. Supersedes v4/v3 visuals.

Owner: «the table must be SQUARE; one player on my right, one on my left, one in front; I can turn my
head to look at them, and when I turn my head the others see it. Final graphics stage: very beautiful.»
Owner chose real 3D characters (the domino engine) over the flat drawn sprites.

**Engine:** reuse the domino WebGL2 engine (tool/domino/gl.js Renderer/M/Q/G, hand.js arms+fingers+POSES,
people.js SDF-baked people with faces/eyes/moods). New source folder `tool/chathab/` (build.mjs,
index.src.html, scene.js; copy-and-adapt engine files there ONLY if they must change — never break
domino; if you change tool/domino/*, rebuild domino with `node tool/domino/build.mjs` and keep its
Flutter tests green). Output: `assets/games/chathab/scene3d/index.html` (single file, baked geometry,
like domino). Remove the old sprite page assets that are no longer referenced (keep the 2.5D Flutter
fallback and its webp art).
**Layout:** a SQUARE wooden table (felt inset, Maslaki medallion, worn wood, brass corners) in a warm
Iraqi café (reuse the domino café room look). Four chairs, one per side. The viewer sits on the SOUTH
side (camera = viewer's eyes, ~ seated eye height); opponents sit WEST (viewer's left), NORTH
(opposite), EAST (viewer's right), each facing the table centre. 2-player tables: opponent NORTH; 3:
WEST+EAST; 4: all. Watchers: camera hovers behind the SOUTH seat (sees the seat-0 player from behind).
**Characters (3D, dressed like the owner's art):** «حجي» — fez, round glasses, white beard, dark suit;
«شاب» — keffiyeh/shemagh with agal, moustache, olive vest over cream shirt; «الست» — floral headscarf,
gold earrings, burgundy dress. Use the player's look.person to pick among the 11 domino people where it
maps; otherwise those three by seat. Distinct per table. Faces keep domino moods (happy, sour,
thinking, laughing, shocked) — sour after a sour glass (green tint pulse), laughing at a caught liar.
**Look-around:** drag (touch/mouse) turns the viewer's head: yaw −80°..+80°, pitch −35°..+15°, critically
damped spring, double-tap/2-finger tap recentres; optional device tilt only after the player turns it
on. The page emits `{type:'look', yaw, pitch}` (−1..1 normalised, ≥250 ms apart, only when changed by ≥0.05).
Every opponent's head (neck yaw/pitch + eyes) follows THEIR look from state.seats[].look {yaw,pitch} in
the same normalised space relative to their own seat (yaw −1 = their left). Without data (bots,
silent players): they glance naturally — at the player whose turn it is, at the one who just spoke or
played, at the viewer now and then. The viewer's own body is NOT drawn except first-person arms.
**Cards & play (all 3D):** each opponent holds a fan of face-down cards in one hand (count = seats[].cards),
the viewer's own REAL cards are held in first-person hands at the bottom (faces from
assets/games/chathab/p_<kind>.webp drawn on a cream frame with corner letter A/K/Q/★, generated into a
texture at load; no Arabic text in textures except the portrait art's own banner), tap a card to
raise/select it (raycast), emit `{type:'select', ids:[...]}`; Flutter may also send `selected` ids in
state. Played cards fly from the player's hand and land face down in a neat row in the centre
(count = pile); on call the caller points (point pose) at the accused, the last play flips face up
showing kinds, verdict glow green/red. Tea: in front of every player a small brass tray with 6 istikan
glasses (tea-coloured; drunk = empty); a penalty = the player lifts the next glass (glass pose) and
drinks; the sour one shows green tea + sour face + «طلع» handled by Flutter overlay; out players slump
back / dim. Winner: both arms up. Viewer actions animate the first-person arms the same way.
**Overlay contract:** keep `anchors` (head/hand per seat, pile) so Flutter plates/bubbles/HUD stay; keep
`ready`, `unsupported`, `pause`/`resume`, `state` fields of v4 plus seats[].look and `selected`,
`viewerHand:'page'` when the page draws the viewer's cards (Flutter then hides its own fan but keeps the
play/call buttons). Webview/iframe origin checks as now.
**Head sync (server):** `POST /api/games/chathab/rooms/:id/look {yaw,pitch}` (players of that table
only, in-memory, no DB, ≤4/s per player, values clamped and rounded to 0.05) broadcast as realtime
`chathab_look {roomId, seat, yaw, pitch}` to the other seated humans; snapshots carry the latest look
per seat (seats[].look, 10 s TTL). Watchers receive looks via snapshot only. Never logged.
**Performance budget:** ≤ 30 fps (12 reduced motion, 3 hidden), DPR ≤ 1.5 (1.25 balanced, 1 low),
baked meshes, no per-frame allocations in hot paths, one shadow pass at most (or blob shadows),
textures ≤ 1024 px, total page ≤ 2.5 MB. Must look beautiful: warm key light, soft fill, rim light,
filmic tone mapping, subtle vignette, contact shadows, wood/brass/felt materials.

## Visual v4 (2026-11-26 night) — composition of the live table. Wins over v3 where they differ.

Owner reference: a first-person card-table shot (NOT its characters, art, guns or bar): the camera is
the viewer seated at a round table; opponents sit around it — one on the LEFT edge (big, close,
partly cut by the screen edge), one OPPOSITE (smaller, behind the table), one on the RIGHT edge (big,
partly cut); each opponent visibly holds cards / has their face-down cards in front of them; the
cards played this round lie face down in a neat row in the middle of the table; the viewer's own
two hands hold the viewer's real cards big at the bottom of the screen. HUD: top-left last action
(«سعاد كشفت!»), top-centre whose turn + timer ring, top-right «دورك» + my tea tray (drunk/6) and
«احتمال السلامة» = round(100·(1 − 1/(6 − drunk)))% (only while alive); bottom: chat + mic.
Characters: the owner's sprite sheets `scene3d/character_{shab,haji,saad}_seated.webp` (3×2 cells of
512×512: 0 idle hands on knees, 1 talking/explaining, 2 holding cards + placing one, 3 pointing (call /
accuse), 4 sipping tea, 5 both fists up (win)). Faces `face_*.webp`. First-person hands
`first_person_hands_sheet.webp` (3×2: 0 both hands holding a fan, 1 fan + open hand, 2 fan + placing
face-down cards, 3 fan + beckon, 4 sipping tea from an istikan, 5 both fists up). The painted cards
in hand frames are art, NOT the viewer's real hand. Use WebP only (the PNG originals are backed up
in D:/maslaki-pg/art/s3 and must not ship). Opponent kinds are distinct per table: by default
left=shab, centre=haji, right=saad; a player's look.person picks the kind when it does not clash
(khala/doctora/saad → saad; haji/sheikh/ustath/ustadh/pasha → haji; else shab).
Bodies are camera-facing billboards seated on simple 3D chairs BEHIND the table rim (depth test: the
rim hides the lap), never floating, never sitting on the table. Out players: greyed, slumped (idle
frame, 45% alpha). Viewer's hand: Flutter draws the REAL cards (selectable, unchanged behaviour)
big and fanned from the bottom like held cards, with the wrists/sleeves of hands frame 0 (cell y ≥
~40%) drawn BEHIND them; on viewer actions the WebGL page may flash hands frames 2/4/5 briefly.
**Anchors contract (page → Flutter):** whenever layout or camera changes, the page emits
`{type:'anchors', seats:{'<seat>': {head:[x,y], hand:[x,y], scale:s}}, pile:[x,y]}` in 0..1 of the
page viewport; Flutter positions name plates / bubbles / count badges / drink fx at those anchors
when the 3D scene is active (2.5D fallback keeps its own coordinates). State contract (Flutter →
page) stays as in chathab_table_screen.dart `sceneState` (seats with spot, speaking, turn, out,
appearance, look, action/actionTick; viewerAction…; pile; reducedMotion; quality) plus optional
`kind` per seat and `cards` (count) per seat. CPU: 30 fps cap (12 reduced motion, 3 hidden), DPR ≤ 1.5
(1 in low), textures ≤ 1536 px WebP, no allocations per frame beyond small arrays, pause when the
route is covered.

## Visual v3 — lightweight live 3D

The table is no longer required to be a baked picture. Supported Android,
iOS and web devices render the bundled `assets/games/chathab/scene3d` scene:

- low-poly seated characters, a cafe table, chairs and first-person hands;
- active voice drives mouth movement; turn state drives gaze/hand movement;
- play/call/drink/react/leave/win events drive distinct full-body and
  first-person hand gestures; the viewer sees a small 3D fan matching the hand;
- touch/gyro look hints are synchronized as lossy LiveKit data while the room
  voice channel is open. They are capped, untrusted, never persisted, and never
  used to decide a move; without voice, characters keep a local idle gaze;
- the player's selected Maslaki appearance controls skin, sleeve, hat, scarf,
  beard and crown cues in the low-poly character;
- all rendering is local and the server remains authoritative for game rules;
- balanced mode is capped at 30 fps, reduced motion at 12 fps, and background
  tabs at 3 fps; there are no remote models, textures or runtime downloads;
- Lite mode, missing WebGL and a terminated web-content process fall back to
  the accessible illustrated 2.5D scene instead of blocking the game.

The Flutter name plates, turn timer, card counts and speech bubbles remain the
semantic/accessibility layer above the renderer. Arabic remains RTL and must
never be painted into a 3D texture.

## v2 (2026-11-28) — SUPERSEDES the rules/visual parts of v1 below where they differ

Owner direction: game name «چاي وچذب» (code id stays `chathab`; the call button stays «چذّاب!»).
Follow the classic liar's-deck card rules exactly, with the penalty turned into tea (no guns):

**Deck (20):** `ace` ×6 (A, «ميمو»), `king` ×6 (K, «الباشا»), `queen` ×6 (Q, «الست»), `joker` ×2
(«الچذّاب», wild = any). No J in the deck («الأفندي» art is unused in play).
**Round:** table card chosen uniformly from `ace|king|queen`; every alive player gets 5 cards.
Turn: play 1–3 cards face down claiming the table card; the next player may call «چذّاب!» on the
previous play (or play, which accepts it). Players with no cards are skipped; if all other alive
players are empty, the next judge must call (existing auto-call rule). Call: lie if any revealed
card is neither the table card nor a joker → the liar is penalised, else the caller is.
After every call: new round, reshuffle, redeal to alive players, new table card; the penalised
player (if still in) opens, else the next alive seat.
**Penalty = «صينية الاستكانات» (tea-glass roulette, same odds as the classic revolver):** every player
has their own tray of 6 glasses; exactly one is «الحامض» (super sour). Its position is drawn
uniformly at game start per player, server-side, hidden (never in any view, never to admins'
player views). A penalty = drink the next glass of your own tray: if it is the sour one the player
is OUT; otherwise «حلو 😮‍💨» and they stay. So chances are 1/6, 1/5, … 1/1 per player.
Last player standing wins. Tournament time-up (`finalRound`): after the next call the game ends;
winner = alive seat with the fewest glasses drunk; tie → the one not penalised in that call; still
tie → lowest seat.
**View changes:** `game.symbol ∈ ace|king|queen`; card kinds `ace|king|queen|joker`;
`game.lives` is REPLACED by `game.drunk: [per seat 0..5]` and constant `game.glasses: 6`;
snapshot `seats[].lives` → `seats[].drunk` (+ `out`); events: `call {seat,target,cards,lie,drinker}`,
`drink {seat, drunk, sour}` (sour=true ⇒ out), `out {seat, left?}`. Tournament table players:
`lives` → `drunk`. Profile/XP unchanged.

**Visual v2 (light 2.5D, no WebGL):** art in `assets/games/chathab/` cut from the owner's design:
`scene.webp` (900×820 café scene, three characters at the table), `p_ace|p_king|p_queen|p_joker.webp`
(card portraits with their name banner, 300 px wide), `p_afandi.webp` (spare), `c_abuali|c_abujasim|c_suad.webp`
(character busts 300×300), `logo.webp` (game logo 600×405), `box.webp` (box art 700×410).
Scene coordinates (in scene px, 900×820): baked name plates to be COVERED by our plates —
left «أبو علي» (77,161)-(243,238), center «أبو جاسم» (366,115)-(536,196) with crown (420,66)-(479,110),
right «سعاد» (686,161)-(841,240); baked card fan on the felt to cover with our pile (302,576)-(516,722);
deck (558,585)-(713,719); tea glass (128,567)-(234,740); felt logo (402,740)-(503,820); heads:
left (119,338), center (466,293), right (805,338); top 22 px has a sliver of the old title bar.
Seat mapping: the viewer is at the bottom (not drawn — their hand is the card row). Opponents, in turn
order after the viewer: 1 opponent → center; 2 → left, right; 3 → left, center, right. Characters of seats that are not playing are dimmed (dark gradient) and their baked
plate covered by a small «فارغ» plate; watchers see all 4 seats mapped the same way with seat 0 at
the bottom strip. Camera: the scene sits in a fixed-aspect box (BoxFit.cover style math) and gently
pans/zooms (≤ 6%) toward the character whose turn it is (implicit animation, 600 ms, off when
disableAnimations). 3D: cards and pile use Matrix4 perspective (setEntry(3,2,0.0012)) for the
flip on call and the table tilt; hand cards fan with slight rotation; selected card rises.
Glasses: each plate shows a tiny tray of 6 glasses (drunk ones empty). Drink animation on the
penalised character: a glass lifts to them, then «حلو 😮‍💨» (green) or «حامض! 😖» (big, the
character tinted and «طلع» stamp). CPU: no per-frame CustomPainter loops while idle, RepaintBoundary
around scene/hand, images precached, no shaders/blur bigger than 8 px.

Owner request (2026-11-26): a small, kind, family-safe bluffing game with a Maslaki host (Mimo)
and Maslaki outfits; voice chat, text messages and live spectating; tournaments; and an admin
monitoring page (game card → tournaments → bracket → tap a table → live view + chat + listen).
Graphics: simple, clean, funny but serious. Iraqi Arabic UI, RTL.

Not a copy of any commercial game: no bar, no alcohol, no guns/roulette, no animals, no casino
cards. The bluffing mechanic itself is a folk card game ("Cheat" / "I doubt it"). No money,
no betting, no paid items. Server-authoritative; no hand ever leaves the server except to its owner.

## 1. Rules (backend `chathab.logic.js`, pure, deterministic given an RNG)

- 2–4 players at a table. Each starts with **3 lives** shown as tea glasses (استكانات).
- **Deck (20 cards):** `moon` ×6 (هلال 🌙), `star` ×6 (نجمة ⭐), `sun` ×6 (شمس ☀️), `mimo` ×2
  (ميمو, wild: counts as any symbol). Card ids `c0..c19`, kind per id fixed by deck order before
  shuffle; ids are opaque to clients except own hand.
- **Round start:** shuffle, deal 5 cards to each alive player (at most 4×5 = 20). Pick the table
  symbol uniformly from `moon|star|sun`. Opener = loser of the previous round if still alive,
  else the next alive seat after them; first round: random alive seat.
- **Turn (seat with `turn`):**
  - If there is a pending claim from the previous player (`lastPlay` not yet judged), the turn
    holder may **call** «چذّاب!» (`call`) — or play (which accepts the previous claim).
  - **play**: put 1–3 cards from own hand face down, claiming all are the table symbol.
    Not allowed if the hand is empty.
  - If the turn holder has **no cards** and there is a pending claim, the only action is `call`.
  - After a play, the turn passes to the next alive seat **that still has cards OR has a pending
    claim to judge** (i.e. the next alive seat always gets to judge the play it follows).
- **Call:** reveal `lastPlay`'s cards. Lie = any card whose kind is neither the table symbol nor
  `mimo`. If lie → the player who made the play drinks; else the caller drinks.
  **Drink** = lose 1 life ("استكان حامض" 🍋). A player at 0 lives is out (stays as watcher).
- After a call, the round ends: `round_over` pause (server `ROUND_PAUSE_MS` ≈ 4500 ms), then a
  new round is dealt to alive players. If only one alive player remains → `game_over`, winner =
  that seat.
- **Auto-call rule:** if every alive player except the one who made `lastPlay` has 0 cards, the
  next seat must call (its only legal move).
- **Time up (tournament tables):** `state.finalRound = true` → when the next call resolves, the
  game ends: winner = alive seat with most lives; tie → the one who did not drink in that call;
  still tie → lowest seat index among tied (deterministic).
  `state.winner` = winning seat. View exposes `lastRound: true`.
- Events list `state.events` (append-only, `seq` numbered, last 40 kept): `deal`, `play`
  {seat,count}, `call` {seat, target, cards:[kinds], lie, drinker}, `drink` {seat, lives},
  `out` {seat}, `react`, `chat_notice`, `game_over` {winner}.
- `viewFor(state, seat)` (seat null = watcher): `{ phase: waiting|playing|round_over|game_over,
  round, symbol, turn, lives[], counts[] (cards in hand per seat), pile (number of face-down
  cards played this round), lastPlay: {seat, count} | null, canCall, hand (own cards
  [{id, kind}] or []), events, lastRound, winner }`. Never other hands, never the face-down
  kinds until a `call` event reveals them.
- Bots: `chooseMove(state, seat, {persona})` personas: `honest` (rarely lies, calls when count
  impossible), `bluffer` (lies often, calls rarely), `sharp` (counts visible info: own hand +
  revealed cards; calls when probability of truth < 35%). Must only use info its seat can see.

## 2. Backend (Node ESM, Postgres) — files under `backend/src/modules/games/`

- `chathab.logic.js` — rules above, `newGame({target lives=3})`, `dealRound`, `play`, `call`,
  `viewFor`, `chooseMove`, `legalMoves`, `MAX_PLAY=3`. Unit tests `src/tests/chathab.logic.test.js`.
- `chathab.service.js` — rooms like domino (`domino.service.js` is the model; read it first):
  - Tables: `chathab_room` (id, invite_code, host_user_id, visibility `solo|private|public|cup`,
    status `lobby|active|completed|cancelled`, state jsonb, state_version, due_at, winner_seat,
    event_id, event_round, created/started/completed/updated), `chathab_seat` (room_id, seat 0..3,
    user_id null=bot, bot_name, look jsonb, missed_turns, last_seen_at), `chathab_command`
    (idempotency like domino_command), `chathab_message` (id, room_id, user_id, body (masked),
    flagged bool, original (only when flagged, for admins), kind `text|phrase`, created_at),
    `chathab_report` (id, room_id, message_id null, reporter_id, reported_user_id, reason,
    created_at, resolved_at), `chathab_watch` (room_id, user_id, seen_at), `chathab_profile`
    (user_id, games, wins, xp, look jsonb (person, frame, hat, scarf), stats jsonb, badges jsonb).
  - Endpoints (mounted under `/api/games/chathab`, auth required, same `handle` pattern as
    `domino.routes.js`):
    - `GET /home` → `{profile, activeRoomId, live: [tables], event: featured event|null, items}`
    - `POST /rooms` {visibility: solo|private, bots: 1..3 (solo)} → snapshot
    - `POST /quick` {} → public table: joins a waiting public lobby (≤4) or opens one; starts
      when 4 seated or after 20 s with bots filling empty seats (at least 2 humans? no: start
      with whoever is there + bots).
    - `POST /rooms/join` {code} → snapshot (private lobby)
    - `POST /rooms/:id/start` (host, private lobby, ≥2 seated incl. bots option `fill: true`)
    - `GET /rooms/:id` → snapshot (player) — also bumps last_seen_at
    - `POST /rooms/:id/play` {cardIds:[..1-3], commandId}
    - `POST /rooms/:id/call` {commandId}
    - `POST /rooms/:id/react` {reaction} (emoji ids from catalog; 2.5 s rate limit)
    - `POST /rooms/:id/chat` {text?|phrase?} → `{ok}`; text ≤120 chars, 1 per 2 s, masked with
      `maskOffensiveText` from `games.safety.js`; flagged → stored masked, original kept for
      admins; 3 flagged in 10 min → muted 10 min (`CHATHAB_CHAT_MUTED`).
      Watchers may only send `phrase` (from a fixed kind list) — no free text from the stands.
    - `POST /rooms/:id/report` {messageId?, userId?, reason}
    - `POST /rooms/:id/leave`
    - `POST /rooms/:id/again` (non-tournament)
    - `GET /rooms/:id/watch` → watcher snapshot (public/cup tables only; upserts chathab_watch)
    - `POST /rooms/:id/voice` → `{url, token}` LiveKit, players of the table only (all
      visibilities except solo), microphone only, `maxParticipants: 6`.
    - `GET /live` → public/cup active tables with players, watchers.
  - Snapshot shape (player or watcher):
    `{room:{id, inviteCode (players of private only), hostUserId, visibility, status, stateVersion,
      winnerSeat, eventId}, mySeat (null for watchers), watching, watchers,
      seats:[{seat, userId, isBot, name, imageUrl, look, away, lives, out}],
      game: viewFor(...), messages:[{id, userId, name, seat|null, body, kind, at}] (last 40,
      masked only), turnEndsInMs, nextDealInMs, startsInMs, turnSeconds, voiceAvailable,
      monitored (true for public and cup tables: "moderators may watch and listen"), reward, serverTime,
      viewerId (the signed-in viewer, so watchers know their own messages)}`
  - Realtime: `emitRealtimeToUsers(users, "chathab_room_updated", {roomId})` to seated humans
    (and watchers are polled every 2.5 s). Worker loop like `domino.worker.js` (timeouts: turn
    30 s, 2 misses → 6 s turns; bots act with 1–2.5 s human-like delay; idle cleanup).
  - Leaving an active table: a bot takes the seat (ordinary tables). In a tournament table,
    leaving = out of the table (lives → 0).
  - XP: win 40, play 10; daily cap vs bots like domino.
  - `chathab.voice.js` — like `domino.voice.js` (room name `maslaki-chathab-<id>`), plus
    `issueChathabMonitorToken(roomId, adminId)` = hidden, `canPublish:false`, subscribe only.
  - `chathab.event.js` — scheduled tournaments, modelled on `domino.event.js` (read it): same
    statuses (open→checkin→active→completed|cancelled), registration, check-in (must be free:
    no active chathab table), no bots. **Rounds of tables:** each round groups remaining players
    into tables of up to 4 (balanced: sizes differ by ≤1, min 2; a single leftover player gets a
    bye), the winner of each table advances; repeat until one final table; its winner is champion.
    Timed tables (`match_minutes`, default 15) with `finalRound`; no-show = never acted in first
    3 min and last_seen stale → leaves table (out). Only someone who acted goes through: a table
    nobody played sends no one (`winner_slot = -1`), and a round with nobody left cancels the event.
    Tables of a round start together; next round
    starts 90 s after the last table of the round ends (final: 180 s). Notifications like domino
    (type `chathab_event`, payload {target:'chathab_event', eventId, entityId}).
    User endpoints: `GET /events`, `GET /events/:id`, `POST /events/:id/register|unregister|checkin`.
    Admin endpoints under `/api/games/admin/chathab/events` (permission `competitions.manage`):
    list/create/patch/cancel/announce — same body as domino events (title, prize, startsAt,
    maxPlayers ∈ {4,8,16,32,64,128}, matchMinutes, checkinMinutes, requireVerified).
    Event view: `{event:{...same summary shape as domino event...}, myRoomId, myNext, finalRoomId,
      currentRound, players:[{id slot, name, imageUrl, person, out, checkedIn, me}],
      rounds:[{round, label, tables:[{idx, roomId, live, players:[{slot,name,lives,winner}],
      winnerSlot, startsInMs, lastRound}]}]}`
  - Migration `backend/sql/257_chathab.sql` (+ `-- @SPLIT` parts; take strongest locks first,
    `SET LOCAL lock_timeout='10s'` before touching existing tables). DB tests
    `src/tests/chathab.db.test.js` (rooms, hidden hands, chat masking & mute, watch, voice
    allowed/denied, tournament end-to-end with 9 players → tables 3+3+3 → final of 3).

## 3. Admin monitoring (backend `games.monitor.js` + routes under `/api/games/admin/monitor`)

Permission: new `games.monitor` (add to permissions catalog/metadata + registry like
`competitions.manage`; super admin has it). Every listen/view is audit-logged
(`console.info` JSON `admin_game_monitor` + the existing activity audit middleware).
- `GET /games` → `[{game:'domino'|'chathab', title, liveTables, activeEvents, upcomingEvents}]`
- `GET /:game/events` → events of that game (any status, newest first, 30)
- `GET /:game/events/:id` → the event view (bracket) as the admin sees it (no `me`)
- `GET /:game/rooms/:roomId` → watcher snapshot of that table **plus** `chat: [{id, userId,
  name, body, original?, flagged, at}]` (last 200) and `reports` for that room. A reported private
  table gives `reportOnly: true`: its seats, the reported messages and the reports only (no live
  table, no whole chat, no listen). Domino rooms:
  watcher snapshot only (domino has no chat).
- `POST /chathab/rooms/:roomId/listen` → hidden listen-only LiveKit token (only `cup` or
  `public` tables; never private/solo). 503 when LiveKit is not configured.
- `POST /chathab/rooms/:roomId/mute` {userId, minutes} → mutes chat for that user.
Players of public and tournament tables see a small banner (`monitored`) «طاولات البطولة يراقبها المشرفون (الدردشة
والصوت)» — monitoring is disclosed, never secret.

## 4. App (Flutter) — `lib/features/games/ui/chathab/`, API in `lib/features/games/data/chathab_api.dart`

- Look: warm café palette (reuse `dominoGold`, dark coffee backgrounds), round avatars
  (`assets/games/domino/p_<person>.webp` portraits) with Maslaki cosmetics drawn as overlays
  (frame «إطار مسلكي», cap «طاقية مسلكي», scarf «چفية مسلكي», crown «تاج البطل») in brand colors
  (`AppColors.brandGreen/brandGold/brandNavy`). Mimo (`lib/features/mimo/mimo_character.dart`,
  `MimoCharacter(mood: ...)`) sits at the table head as host and reacts: `thinking` on a play,
  `shocked` on a call, `laughing` when a liar is caught, `sad`/`relieved` etc.
- Cards: custom-painted rounded cards with big symbol (moon/star/sun/Mimo), face-down back with
  a subtle Maslaki pattern. Animations: deal, slide to the pile, flip on call, lemon squeeze on
  drink (glass empties, avatar wobbles + sour face emoji 😖), confetti for the winner. Respect
  reduced motion. Big touch targets; select 1–3 cards then «انزّل» ; «چذّاب!» big red button
  when allowed.
- Screens: `chathab_home_screen.dart` (play quick, with friends (code), vs bots, tournaments
  card, live tables, how to play), `chathab_table_screen.dart` (table, chat drawer, voice bar,
  reactions, watchers count, monitored banner), `chathab_event_screen.dart` (like
  `domino_event_screen.dart` with rounds of tables), `chathab_tutorial` (3 short illustrated steps).
- Chat: bottom drawer; quick phrases chips («صدگني 😇», «ما أصدگ 🤨», «حظ أوفر», «لعبة حلوة 👏»,
  «يلا بسرعة ⏳»); free text field for players only; long-press a message → report; per-user
  mute locally; watchers only phrases.
- Voice: reuse `TeamCodeVoiceController` like `domino_voice_bar.dart`; mic off by default; tap to
  talk toggle; show who is speaking on avatars if available.
- Admin: `lib/features/games/ui/admin_games_monitor_screen.dart` — grid of game cards → events
  list → bracket (domino: duels; chathab: tables) → tap a live table → monitor view: live table
  (watcher snapshot, refreshed 2 s), full chat with flagged originals highlighted and mute button,
  reports, and «استمع للمكالمة» (listen-only, chathab tables). Drawer item under games marketing
  group gated by `games.monitor`.

## 5. Visual renderer v3

- The table uses a bundled WebGL renderer with a safe Flutter fallback.
- Players use complete animated-film assets: face, body, clothes, arms, hands and chair.
- Each player and the local first-person hands have six poses: idle, speaking,
  playing cards, calling, drinking tea and winning.
- Reduced-motion and low-performance modes remain available for weaker devices.
