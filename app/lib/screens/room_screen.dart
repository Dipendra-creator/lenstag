import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../widgets/color_swatch.dart';
import '../widgets/neon.dart';
import 'calibrate_screen.dart';
import 'game_view.dart';

/// One screen for the whole life of a room: lobby, round, results.
class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, required this.client, this.wifi});
  final GameClient client;

  /// Set for a game on this Wi-Fi with no server.
  final WifiNote? wifi;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: client,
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
            Phase.lobby => _Lobby(client: client, room: room, wifi: wifi),
            Phase.playing => GameView(client: client),
            Phase.ended => _Results(client: client, room: room),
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
      body: NeonBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: GlassPanel(
              glow: neonPink,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off, size: 44, color: neonPink),
                  const SizedBox(height: 12),
                  const Text('Lost the game', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                    'The phone running it may have closed LensTag or gone out of Wi-Fi range.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 18),
                  NeonButton(label: 'Back', onPressed: () => Navigator.of(context).pop()),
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
          "If a phone doesn't find this game, it can tap Play online, put ${note.address} as the server "
              'and use the room code.',
        if (alone)
          'Nobody yet? Some Wi-Fi (guest or office networks) stops phones from seeing each other. '
              'A phone hotspot always works: one phone turns its hotspot on and everyone connects to it.',
      ]
    : ["${note.hostName}'s phone runs this game. If that phone closes LensTag, the game ends."];

class _Lobby extends StatelessWidget {
  const _Lobby({required this.client, required this.room, this.wifi});
  final GameClient client;
  final RoomState room;
  final WifiNote? wifi;

  Future<void> _start(BuildContext context) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => const _SafetyCheck());
    if (ok != true) return;
    final problem = await client.start();
    if (problem != null && context.mounted) _toast(context, problem);
  }

  void _scan(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CalibrateScreen(client: client)));

  Widget _codePanel(BuildContext context) {
    final note = wifi;
    final alone = room.players.length < 2;
    return GlassPanel(
      glow: neonCyan,
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(note == null ? 'Online room' : 'Wi-Fi game'),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (var i = 0; i < room.code.length; i++)
                      Text(
                        room.code[i],
                        style: TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                          color: Color.lerp(neonCyan, neonPink, room.code.length < 2 ? 0 : i / (room.code.length - 1)),
                        ),
                      ),
                  ].expand((w) => [w, const SizedBox(width: 10)]).toList(),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (!client.connected) ...[
                      const PulseDot(color: neonPink, size: 6),
                      const Text('Reconnecting...', style: TextStyle(color: neonPink, fontSize: 12.5)),
                    ] else ...[
                      const PulseDot(color: Color(0xFF3DFFA0), size: 6),
                      Text(
                        '${room.players.length} ${room.players.length == 1 ? 'player' : 'players'} in the lobby',
                        style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (note != null)
            IconButton(
              tooltip: 'About this game',
              icon: Icon(alone ? Icons.help_outline : Icons.info_outline, color: Colors.white60),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Row(
                    children: [
                      Icon(Icons.wifi, color: neonCyan),
                      SizedBox(width: 10),
                      Text('Wi-Fi game'),
                    ],
                  ),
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
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final me = client.me;
    if (me == null) return const SizedBox.shrink();
    final scanned = me.color != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Team picker.
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              for (final team in const ['red', 'blue'])
                Expanded(
                  child: GestureDetector(
                    onTap: me.team == team
                        ? null
                        : () async {
                            final problem = await client.setTeam(team);
                            if (problem != null && context.mounted) _toast(context, problem);
                          },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: me.team == team ? teamColor(team).withValues(alpha: 0.9) : Colors.transparent,
                      ),
                      child: Text(
                        team == 'red' ? 'Red side' : 'Blue side',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: me.team == team ? Colors.white : Colors.white54,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!scanned)
          NeonButton(
            label: 'Scan me',
            icon: Icons.center_focus_strong,
            colors: const [neonPink, neonViolet],
            onPressed: () => _scan(context),
          )
        else
          GhostButton(label: 'Scan me again', icon: Icons.center_focus_strong, onPressed: () => _scan(context)),
        const SizedBox(height: 12),
        if (client.isHost)
          NeonButton(label: 'Start round', icon: Icons.play_arrow_rounded, onPressed: () => _start(context))
        else
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PulseDot(size: 6),
              Text('Waiting for the host to start', style: TextStyle(color: Colors.white60)),
            ],
          ),
      ],
    );
  }

  Widget _team(String team) {
    final players = room.players.where((p) => p.team == team).toList();
    final c = teamColor(team);
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      glow: c,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                team == 'red' ? 'RED SIDE' : 'BLUE SIDE',
                style: TextStyle(color: c, fontWeight: FontWeight.w900, letterSpacing: 1.4, fontSize: 13),
              ),
              const Spacer(),
              Text(
                '${players.length}',
                style: const TextStyle(color: Colors.white38, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Nobody yet',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white30),
              ),
            ),
          for (final p in players)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  PlayerAvatar(name: p.name, color: p.color == null ? null : toColor(p.color!), ring: c, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name + (p.id == client.playerId ? ' (you)' : ''),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (p.id == room.hostId)
                              const Tag('Host', color: Color(0xFFFFD43D), icon: Icons.star_rounded),
                            if (p.color == null)
                              const Tag('Needs scan', color: Colors.white54, icon: Icons.hourglass_empty)
                            else
                              const Tag('Ready', color: Color(0xFF3DFFA0), icon: Icons.check_rounded),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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
        const SizedBox(width: 12),
        Expanded(child: _team('blue')),
      ],
    );
    const tip = Text(
      'Each player taps Scan me once. On Wi-Fi, LensTag learns how you look (hair, face, clothes) on the game '
      'phones only, so any clothes work. Online games use a bright shirt or band.',
      style: TextStyle(color: Colors.white38, fontSize: 12),
    );
    return Scaffold(
      body: NeonBackground(
        child: SafeArea(
          child: Stack(
            children: [
              if (wide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(56, 12, 24, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 300,
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [_codePanel(context), const SizedBox(height: 14), _controls(context)],
                          ),
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [teams, const SizedBox(height: 12), tip],
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ListView(
                  padding: EdgeInsets.symmetric(horizontal: wideGutter(context, 20), vertical: 56),
                  children: [
                    _codePanel(context),
                    const SizedBox(height: 14),
                    _controls(context),
                    const SizedBox(height: 16),
                    teams,
                    const SizedBox(height: 12),
                    tip,
                  ],
                ),
              Positioned(
                left: 4,
                top: 4,
                child: IconButton(
                  tooltip: 'Leave',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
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
      title: const Text('Before you start'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _labels.length; i++)
            CheckboxListTile(
              value: _checks[i],
              onChanged: (v) => setState(() => _checks[i] = v ?? false),
              title: Text(_labels[i], style: const TextStyle(fontSize: 14)),
              contentPadding: EdgeInsets.zero,
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: _checks.every((c) => c) ? () => Navigator.pop(context, true) : null,
          child: const Text('Start'),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.client, required this.room});
  final GameClient client;
  final RoomState room;

  @override
  Widget build(BuildContext context) {
    final winner = room.scoreRed == room.scoreBlue
        ? 'Draw!'
        : room.scoreRed > room.scoreBlue
        ? 'Red side wins!'
        : 'Blue side wins!';
    final winColor = room.scoreRed == room.scoreBlue ? neonCyan : (room.scoreRed > room.scoreBlue ? teamRed : teamBlue);
    final ranked = [...room.players]..sort((a, b) => b.tags != a.tags ? b.tags - a.tags : b.hits - a.hits);
    final mvp = ranked.isEmpty ? null : ranked.first;
    return Scaffold(
      body: NeonBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                children: [
                  GlassPanel(
                    glow: winColor,
                    child: Column(
                      children: [
                        Text(
                          winner,
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: winColor),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${room.scoreRed}',
                              style: const TextStyle(fontSize: 46, color: teamRed, fontWeight: FontWeight.w900),
                            ),
                            const Text('  :  ', style: TextStyle(fontSize: 36, color: Colors.white38)),
                            Text(
                              '${room.scoreBlue}',
                              style: const TextStyle(fontSize: 46, color: teamBlue, fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                        if (mvp != null && mvp.tags > 0)
                          Tag('MVP  ${mvp.name}', color: const Color(0xFFFFD43D), icon: Icons.emoji_events_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  GlassPanel(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Column(
                      children: [
                        for (final p in ranked)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                PlayerAvatar(
                                  name: p.name,
                                  color: p.color == null ? null : toColor(p.color!),
                                  ring: teamColor(p.team),
                                  size: 34,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        style: TextStyle(color: teamColor(p.team), fontWeight: FontWeight.w800),
                                      ),
                                      Text(
                                        '${p.hits} hits, ${p.headshots} headshots, from ${p.pulses} shots (${p.accuracy}%)'
                                        '${p.suspect ? '  · unusually accurate, check it' : ''}',
                                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                Text('${p.tags} tags', style: const TextStyle(fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (client.isHost)
                    NeonButton(
                      label: 'Play again',
                      icon: Icons.replay_rounded,
                      onPressed: () async {
                        final problem = await client.start();
                        if (problem != null && context.mounted) _toast(context, problem);
                      },
                    )
                  else
                    const Text(
                      'Waiting for the host to start the next round...',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60),
                    ),
                  const SizedBox(height: 6),
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Leave room')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
