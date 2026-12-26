import 'package:material_ui/material_ui.dart';

import '../local/practice.dart';
import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../widgets/color_swatch.dart';
import '../widgets/tac.dart';
import 'calibrate_screen.dart';
import 'game_view.dart';

/// One screen for the whole life of a room: lobby, round, results.
class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, required this.client, this.wifi, this.practice});
  final GameClient client;

  /// Set for a game on this Wi-Fi with no server.
  final WifiNote? wifi;

  /// Set for practice against bots.
  final PracticeSession? practice;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([client, ?practice]),
      builder: (context, _) {
        final room = client.room;
        if (client.lost) return const _Lost();
        if (room == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return PopScope(
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) client.leave();
          },
          child: switch (room.phase) {
            Phase.lobby => _Lobby(client: client, room: room, wifi: wifi, practice: practice),
            Phase.playing => GameView(client: client, practice: practice),
            Phase.ended => _Results(client: client, room: room, practice: practice != null),
          },
        );
      },
    );
  }
}

/// What the lobby says about a game on this Wi-Fi.
class WifiNote {
  const WifiNote({required this.hosting, this.hostName = '', this.address});
  final bool hosting;
  final String hostName;

  /// This phone's Wi-Fi address, when it hosts.
  final String? address;
}

class _Lost extends StatelessWidget {
  const _Lost();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: TacBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: TacPanel(
              accent: tacAlert,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off, size: 40, color: tacAlert),
                  const SizedBox(height: 8),
                  Text('CONNECTION LOST', style: tekoStyle(32, spacing: 2)),
                  const SizedBox(height: 4),
                  const Text(
                    'The phone running the game may have closed LensTag or gone out of Wi-Fi range.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: tacMuted),
                  ),
                  const SizedBox(height: 16),
                  TacButton(label: 'Back', onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lines about a Wi-Fi game, shown when the info button is tapped.
List<String> _wifiLines(WifiNote note, bool alone) => note.hosting
    ? [
        'Phones on the same Wi-Fi that open LensTag join this lobby by themselves.',
        'Keep LensTag open on this phone: it runs the game for everyone.',
        if (note.address != null)
          "If a phone doesn't find this game, it can choose Online match, put ${note.address} as the server "
              'and use the room code.',
        if (alone)
          'Nobody yet? Some Wi-Fi (guest or office networks) stops phones from seeing each other. '
              'A phone hotspot always works: one phone turns its hotspot on and everyone connects to it.',
      ]
    : ["${note.hostName}'s phone runs this game. If that phone closes LensTag, the game ends."];

class _Lobby extends StatelessWidget {
  const _Lobby({required this.client, required this.room, this.wifi, this.practice});
  final GameClient client;
  final RoomState room;
  final WifiNote? wifi;
  final PracticeSession? practice;

  Future<void> _start(BuildContext context) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => const _SafetyCheck());
    if (ok != true) return;
    final problem = await client.start();
    if (problem != null && context.mounted) _toast(context, problem);
  }

  void _scan(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CalibrateScreen(client: client)));

  String get _kind => practice != null
      ? 'Practice range'
      : wifi != null
      ? 'Wi-Fi match'
      : 'Online match';

  Widget _header(BuildContext context) {
    final note = wifi;
    final alone = room.players.length < 2;
    return Row(
      children: [
        Material(
          color: tacPanel.withValues(alpha: 0.9),
          shape: cutCorners(8, const BorderSide(color: tacLine)),
          child: InkWell(
            customBorder: cutCorners(8),
            onTap: () => Navigator.of(context).maybePop(),
            child: const Padding(padding: EdgeInsets.all(9), child: Icon(Icons.arrow_back, size: 20)),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_kind.toUpperCase(), style: labelStyle(color: tacAmber, size: 11)),
            Text(practice != null ? 'TRAINING' : 'SQUAD LOBBY', style: tekoStyle(34, spacing: 2)),
          ],
        ),
        const Spacer(),
        if (!client.connected) ...[
          const BlinkDot(color: tacAlert, size: 7),
          Text('RECONNECTING', style: tekoStyle(18, color: tacAlert, spacing: 1.5)),
          const SizedBox(width: 14),
        ],
        if (practice == null) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 14, 0),
            decoration: ShapeDecoration(
              color: tacInk.withValues(alpha: 0.75),
              shape: cutCorners(8, BorderSide(color: tacAmber.withValues(alpha: 0.7))),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('ROOM', style: labelStyle(size: 10)),
                const SizedBox(width: 10),
                Text(room.code, style: tekoStyle(34, color: tacAmber, spacing: 6)),
              ],
            ),
          ),
          if (note != null)
            IconButton(
              tooltip: 'About this game',
              icon: Icon(alone ? Icons.help_outline : Icons.info_outline, color: tacMuted),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('WI-FI MATCH', style: tekoStyle(28, color: tacAmber, spacing: 2)),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in _wifiLines(note, alone))
                        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(l)),
                    ],
                  ),
                  actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _controls(BuildContext context) {
    final me = client.me;
    if (me == null) return const SizedBox.shrink();
    final p = practice;
    return TacPanel(
      title: p != null ? 'Training setup' : 'Loadout',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p != null) ...[
            Text('BOTS', style: labelStyle(size: 11)),
            const SizedBox(height: 6),
            _Segments(
              options: [for (var n = 1; n <= practiceBotNames.length; n++) '$n'],
              selected: p.bots.length - 1,
              onPick: (i) => p.setBotCount(i + 1),
            ),
            const SizedBox(height: 12),
            Text('DIFFICULTY', style: labelStyle(size: 11)),
            const SizedBox(height: 6),
            _Segments(
              options: [for (final d in Difficulty.values) d.label],
              selected: p.difficulty.index,
              onPick: (i) => p.setDifficulty(Difficulty.values[i]),
            ),
            const SizedBox(height: 10),
            const Text(
              'Bots stand around you. Turn with the phone, or drag the screen, to find them. '
              'They shoot back.',
              style: TextStyle(color: tacMuted, fontSize: 12.5),
            ),
          ] else ...[
            Text('SIDE', style: labelStyle(size: 11)),
            const SizedBox(height: 6),
            _Segments(
              options: const ['Red', 'Blue'],
              colors: const [teamRed, teamBlue],
              selected: me.team == 'red' ? 0 : 1,
              onPick: (i) async {
                final problem = await client.setTeam(i == 0 ? 'red' : 'blue');
                if (problem != null && context.mounted) _toast(context, problem);
              },
            ),
            const SizedBox(height: 12),
            if (me.color == null)
              TacButton(
                label: 'Scan me',
                icon: Icons.center_focus_strong,
                color: const Color(0xFFE8EAE4),
                height: 48,
                fontSize: 24,
                onPressed: () => _scan(context),
              )
            else
              TacOutlineButton(
                label: 'Scan again or a friend',
                icon: Icons.center_focus_strong,
                onPressed: () => _scan(context),
              ),
          ],
        ],
      ),
    );
  }

  Widget _team(String team) {
    final players = room.players.where((p) => p.team == team).toList();
    final c = teamColor(team);
    final slots = practice != null && team == 'blue' ? players.length : (players.length < 4 ? 4 : players.length);
    return TacPanel(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      accent: c,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(width: 4, height: 18, color: c),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(team == 'red' ? 'RED SQUAD' : 'BLUE SQUAD', style: tekoStyle(24, color: c, spacing: 2)),
              ),
              const Spacer(),
              Text('${players.length}', style: tekoStyle(22, color: tacMuted)),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < slots; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: i < players.length ? _slot(players[i], c) : _emptySlot(),
            ),
        ],
      ),
    );
  }

  Widget _slot(PlayerState p, Color team) {
    final you = p.id == client.playerId;
    final bot = practice?.bots.any((b) => b.id == p.id) ?? false;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 8, 5),
      decoration: ShapeDecoration(
        color: you ? tacAmber.withValues(alpha: 0.10) : tacInk.withValues(alpha: 0.55),
        shape: cutCorners(7, BorderSide(color: you ? tacAmber.withValues(alpha: 0.6) : tacLine)),
      ),
      child: Row(
        children: [
          bot
              ? Container(
                  width: 32,
                  height: 32,
                  decoration: ShapeDecoration(
                    color: tacPanelHi,
                    shape: cutCorners(7, BorderSide(color: team, width: 2)),
                  ),
                  child: const Icon(Icons.smart_toy_outlined, size: 18, color: tacMuted),
                )
              : PlayerBadge(name: p.name, color: p.color == null ? null : toColor(p.color!), edge: team, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(p.name.toUpperCase(), overflow: TextOverflow.ellipsis, style: tekoStyle(21, spacing: 1)),
            ),
          ),
          if (p.id == room.hostId && practice == null) ...[
            const TacTag('Host', color: Color(0xFFFFD43D), icon: Icons.star_rounded),
            const SizedBox(width: 4),
          ],
          if (bot)
            const TacTag('Bot', color: tacMuted)
          else if (p.color == null)
            const TacTag('Scan', color: tacMuted, icon: Icons.hourglass_empty)
          else
            const TacTag('Ready', color: tacGood, icon: Icons.check),
        ],
      ),
    );
  }

  Widget _emptySlot() => Container(
    height: 44,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: Colors.white.withValues(alpha: 0.02),
      shape: cutCorners(7, BorderSide(color: Colors.white.withValues(alpha: 0.07))),
    ),
    child: Text('OPEN SLOT', style: tekoStyle(17, color: Colors.white24, spacing: 3)),
  );

  Widget _startArea(BuildContext context) {
    if (client.isHost) {
      return TacButton(
        label: practice != null ? 'Deploy' : 'Start round',
        icon: Icons.play_arrow_rounded,
        height: 60,
        fontSize: 32,
        onPressed: () => _start(context),
      );
    }
    return Container(
      height: 60,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: tacPanel.withValues(alpha: 0.9),
        shape: cutCorners(12, const BorderSide(color: tacLine)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BlinkDot(size: 7),
          Text('WAITING FOR HOST', style: tekoStyle(24, color: tacMuted, spacing: 2)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final teams = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _team('red')),
        const SizedBox(width: 10),
        Expanded(child: _team('blue')),
      ],
    );
    final tip = Text(
      practice != null
          ? 'Practice runs only on this phone. Rounds last 2 minutes.'
          : 'Each player taps Scan me once, or picks a friend there and scans them. On Wi-Fi, LensTag learns how you look (hair, face, clothes) on the '
                'game phones only, so any clothes work. Online matches use a bright shirt or band.',
      style: const TextStyle(color: tacMuted, fontSize: 12),
    );
    return Scaffold(
      body: TacBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: wide
                ? Column(
                    children: [
                      _header(context),
                      const SizedBox(height: 10),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(children: [teams, const SizedBox(height: 8), tip]),
                              ),
                            ),
                            const SizedBox(width: 14),
                            SizedBox(
                              width: 280,
                              child: Column(
                                children: [
                                  Expanded(child: SingleChildScrollView(child: _controls(context))),
                                  const SizedBox(height: 10),
                                  _startArea(context),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView(
                    children: [
                      _header(context),
                      const SizedBox(height: 12),
                      teams,
                      const SizedBox(height: 12),
                      _controls(context),
                      const SizedBox(height: 12),
                      _startArea(context),
                      const SizedBox(height: 8),
                      tip,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A row of cut-corner choices, one picked.
class _Segments extends StatelessWidget {
  const _Segments({required this.options, required this.selected, required this.onPick, this.colors});
  final List<String> options;
  final int selected;
  final void Function(int) onPick;
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < options.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == options.length - 1 ? 0 : 6),
              child: GestureDetector(
                onTap: i == selected ? null : () => onPick(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 38,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.only(top: 3),
                  decoration: ShapeDecoration(
                    color: i == selected ? (colors?[i] ?? tacAmber) : tacInk.withValues(alpha: 0.6),
                    shape: cutCorners(6, BorderSide(color: i == selected ? Colors.transparent : tacLine)),
                  ),
                  child: Text(
                    options[i].toUpperCase(),
                    style: tekoStyle(
                      20,
                      color: i == selected ? (colors == null ? tacInk : Colors.white) : tacMuted,
                      spacing: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SafetyCheck extends StatefulWidget {
  const _SafetyCheck();

  @override
  State<_SafetyCheck> createState() => _SafetyCheckState();
}

class _SafetyCheckState extends State<_SafetyCheck> {
  final _checks = [false, false, false];
  static const _labels = [
    'The play area is open ground: no roads, water, stairs or traffic.',
    'Everyone knows to walk, not run.',
    'Nobody nearby who isn\'t playing will be aimed at.',
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('BEFORE YOU START', style: tekoStyle(30, color: tacAmber, spacing: 2)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _labels.length; i++)
            CheckboxListTile(
              value: _checks[i],
              onChanged: (v) => setState(() => _checks[i] = v ?? false),
              title: Text(_labels[i], style: const TextStyle(fontSize: 15)),
              contentPadding: EdgeInsets.zero,
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
        SizedBox(
          width: 140,
          child: TacButton(
            label: 'Start',
            height: 44,
            fontSize: 24,
            onPressed: _checks.every((c) => c) ? () => Navigator.pop(context, true) : null,
          ),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.client, required this.room, this.practice = false});
  final GameClient client;
  final RoomState room;
  final bool practice;

  @override
  Widget build(BuildContext context) {
    final me = client.me;
    final draw = room.scoreRed == room.scoreBlue;
    final winTeam = room.scoreRed > room.scoreBlue ? 'red' : 'blue';
    final won = !draw && me != null && me.team == winTeam;
    final headline = draw ? 'DRAW' : (me == null ? '${winTeam.toUpperCase()} WINS' : (won ? 'VICTORY' : 'DEFEAT'));
    final headColor = draw ? tacText : (won ? tacAmber : tacAlert);
    final ranked = [...room.players]..sort((a, b) => b.tags != a.tags ? b.tags - a.tags : b.hits - a.hits);
    final mvp = ranked.isEmpty ? null : ranked.first;
    return Scaffold(
      body: TacBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left: the outcome.
                SizedBox(
                  width: 300,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('ROUND OVER', style: labelStyle(color: tacAmber, size: 11)),
                      Text(headline, style: tekoStyle(76, color: headColor, spacing: 4)),
                      Row(
                        children: [
                          _ScoreBox(score: room.scoreRed, team: 'red'),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(':', style: tekoStyle(36, color: tacMuted)),
                          ),
                          _ScoreBox(score: room.scoreBlue, team: 'blue'),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (mvp != null && mvp.tags > 0)
                        TacPanel(
                          accent: const Color(0xFFFFD43D),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                          child: Row(
                            children: [
                              const Icon(Icons.military_tech, color: Color(0xFFFFD43D), size: 34),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('MVP', style: labelStyle(size: 10)),
                                    Text(mvp.name.toUpperCase(), style: tekoStyle(26, spacing: 1)),
                                  ],
                                ),
                              ),
                              Text('${mvp.tags}', style: tekoStyle(36, color: const Color(0xFFFFD43D))),
                              const SizedBox(width: 4),
                              Text('TAGS', style: labelStyle(size: 10)),
                            ],
                          ),
                        ),
                      const Spacer(),
                      if (client.isHost)
                        TacButton(
                          label: 'Play again',
                          icon: Icons.replay,
                          height: 56,
                          fontSize: 28,
                          onPressed: () async {
                            final problem = await client.start();
                            if (problem != null && context.mounted) _toast(context, problem);
                          },
                        )
                      else
                        Text(
                          'WAITING FOR HOST',
                          textAlign: TextAlign.center,
                          style: tekoStyle(22, color: tacMuted),
                        ),
                      const SizedBox(height: 8),
                      TacOutlineButton(
                        label: practice ? 'Leave practice' : 'Leave room',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                // Right: everyone's numbers.
                Expanded(
                  child: TacPanel(
                    title: 'Scoreboard',
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                    child: Expanded(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                const SizedBox(width: 44),
                                Expanded(child: Text('PLAYER', style: labelStyle(size: 10))),
                                for (final h in const ['TAGS', 'HITS', 'HEAD', 'ACC'])
                                  SizedBox(
                                    width: 52,
                                    child: Text(h, textAlign: TextAlign.right, style: labelStyle(size: 10)),
                                  ),
                              ],
                            ),
                          ),
                          for (final p in ranked)
                            Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
                              decoration: ShapeDecoration(
                                color: p.id == client.playerId
                                    ? tacAmber.withValues(alpha: 0.10)
                                    : tacInk.withValues(alpha: 0.5),
                                shape: cutCorners(
                                  6,
                                  BorderSide(
                                    color: p.id == client.playerId ? tacAmber.withValues(alpha: 0.5) : tacLine,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(width: 4, height: 28, color: teamColor(p.team)),
                                  const SizedBox(width: 8),
                                  PlayerBadge(
                                    name: p.name,
                                    size: 28,
                                    color: p.color == null ? null : toColor(p.color!),
                                    edge: teamColor(p.team),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.name.toUpperCase(),
                                          overflow: TextOverflow.ellipsis,
                                          style: tekoStyle(19, spacing: 1),
                                        ),
                                        if (p.suspect)
                                          const Text(
                                            'Unusually accurate, check it',
                                            style: TextStyle(color: tacAlert, fontSize: 11),
                                          ),
                                      ],
                                    ),
                                  ),
                                  for (final v in ['${p.tags}', '${p.hits}', '${p.headshots}', '${p.accuracy}%'])
                                    SizedBox(
                                      width: 52,
                                      child: Text(v, textAlign: TextAlign.right, style: tekoStyle(21)),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScoreBox extends StatelessWidget {
  const _ScoreBox({required this.score, required this.team});
  final int score;
  final String team;

  @override
  Widget build(BuildContext context) => Container(
    width: 72,
    height: 58,
    alignment: Alignment.center,
    padding: const EdgeInsets.only(top: 6),
    decoration: ShapeDecoration(color: teamColor(team).withValues(alpha: 0.85), shape: cutCorners(9)),
    child: Text('$score', style: tekoStyle(48, color: Colors.white)),
  );
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
