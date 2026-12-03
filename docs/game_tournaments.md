# Hosted game tournaments (domino, «چاي وچذب», خريطة المعرفة)

Added 2026-11-27 for the 40-player tournaments of 2026-11-30.

## Who does what

- **Admin** (`competitions.manage`): Admin dashboard → «منظّمو البطولات» (or the
  hosts button in «مراقبة الألعاب»). Search by name or account number → «اجعله منظّم».
  The same page lists every hosted tournament («البطولات») and manages any of them.
  **The prize is the admin's:** on a tournament's page «حدّد الجائزة» (route
  `POST /api/games/admin/tournaments/:game/events/:id/prize`). A host never sets or edits it.
- **Host** (an account in `game_tournament_host`): Games page → «بطولاتي (منظّم)» →
  «بطولة جديدة». Picks the game, the name, date/time, number of players
  (4–128; knowledge 2–64), «بالدعوات فقط» (default on) and for domino 1 v 1 or 2 v 2
  and the target (31/51/101).
  On the tournament page the host:
  - adds a player by account number (registered at once, notified);
  - searches anyone by name or number (friends or not) and invites them (they accept or decline);
  - removes players or withdraws invitations before the draw;
  - domino 2 v 2: taps a player to pick their partner (or split them);
  - knowledge: «ابدأ القرعة» once the time has come (the server also starts it by itself at the time);
  - cancels.
- **Players**: Games page → «دعوات البطولات» → «أقبل» / «أعتذر». Invite-only tournaments
  are visible only to their players, invitees and host.

## How each game runs

- **Domino**: check-in opens 15 min before the start (configurable 5–60); whoever is not
  checked in is left out. 2 v 2: partners who chose each other (or the host's pairs) play
  together, the rest are paired by lot; an odd one out waits. 40 people → 20 teams → a
  32-place bracket (12 byes, 4 first-round tables). Partners sit opposite.
  **Voice**: tournament tables talk only in the *talk window*: a minute before the first
  deal and a minute between hands. It ends early when everyone presses «مستعد»; players
  with «دائماً مستعد» never hold the table. While tiles move the server revokes publishing
  (LiveKit) and the app shows «الكلام بين الجولات».
- **«چاي وچذب»**: check-in as above, tables of up to 4 (40 → 10 tables), winners go
  through. Voice and text chat are on at tournament tables all the time (monitored tables
  say so to their players).
- **خريطة المعرفة**: 1 v 1 (each player is a one-person team). 40 → 64-place bracket
  (8 first-round duels, 24 byes). No check-in: an absent player simply times out.

## Admin monitor («مراقبة الألعاب», `games.monitor`)

Cards for all three games → tournaments → bracket → live tables/matches. Domino and
«چاي وچذب» tables are watched like a guest (never a hand), including the talk minute;
knowledge matches show both sides, the score, the question and how many answered.

## Code

- Backend: `backend/src/modules/games/tournaments.js` (hosts, invites, search, host
  routes, knowledge auto-start), `domino.event.js` (teams, talk lobby), `domino.service.js`
  (talk windows, ready, always-ready), `domino.voice.js` (talk-window voice),
  `games.monitor.js` (knowledge). Migration `backend/sql/258_game_tournament_hosts.sql`.
- Tests: `backend/src/tests/tournaments.db.test.js` (40-player domino 2 v 2 to a champion,
  chathab 40 → 10 tables, knowledge 40 → 64 bracket), `test/features/games/tournaments_test.dart`.
- App: `lib/features/games/ui/tournaments/`, `domino/domino_talk_bar.dart`,
  `admin_games_monitor_knowledge.dart`, `data/tournaments_api.dart`.

## Going live (checklist)

1. Commit, then deploy the backend: `cd backend && npm run deploy:railway`
   (migrations 253–258 run on start; 253–257 bring domino and «چاي وچذب» themselves).
2. Check `https://bestoffer-production.up.railway.app/version` (commit SHA) and `/health`, `/ready` = 200.
3. Ship the app (web release and/or Android build) that contains these screens.
4. In the admin panel make the organiser a host; the host creates the tournament(s) and
   adds/invites the 40 players well before 30-11.
5. LiveKit (`LIVEKIT_URL/API_KEY/API_SECRET`) is already set on Railway.
