import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../net/game_client.dart';
import '../net/models.dart';
import '../widgets/color_swatch.dart';
import 'calibrate_screen.dart';
import 'game_view.dart';

/// One screen for the whole life of a room: lobby, round, results.
class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key, required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) {
        final room = client.room;
        if (room == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return PopScope(
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) client.leave();
          },
          child: switch (room.phase) {
            Phase.lobby => _Lobby(client: client, room: room),
            Phase.playing => GameView(client: client),
            Phase.ended => _Results(client: client, room: room),
          },
        );
      },
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.client, required this.room});
  final GameClient client;
  final RoomState room;

  Future<void> _start(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => const _SafetyCheck(),
    );
    if (ok != true) return;
    final problem = await client.start();
    if (problem != null && context.mounted) _toast(context, problem);
  }

  @override
  Widget build(BuildContext context) {
    final me = client.me;
    return Scaffold(
      appBar: AppBar(title: const Text('Lobby')),
      body: ListView(
        padding: EdgeInsets.symmetric(horizontal: wideGutter(context, 20), vertical: 20),
        children: [
          const Text('Room code', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
          Text(
            room.code,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w800, letterSpacing: 10, color: neonCyan),
          ),
          if (!client.connected)
            const Text('Reconnecting...', textAlign: TextAlign.center, style: TextStyle(color: neonPink)),
          const SizedBox(height: 16),
          for (final team in const ['red', 'blue']) ...[
            Text(
              team == 'red' ? 'Red side' : 'Blue side',
              style: TextStyle(color: teamColor(team), fontWeight: FontWeight.w700, fontSize: 16),
            ),
            for (final p in room.players.where((p) => p.team == team))
              ListTile(
                leading: ColorDot(color: p.color),
                title: Text(p.name + (p.id == room.hostId ? '  (host)' : '')),
                subtitle: Text(p.color == null ? 'Colour not scanned yet' : 'Ready'),
                trailing: p.color == null
                    ? const Icon(Icons.hourglass_empty, color: Colors.white38)
                    : const Icon(Icons.check_circle, color: Colors.greenAccent),
              ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          if (me != null) ...[
            OutlinedButton.icon(
              onPressed: () async {
                final problem = await client.setTeam(me.team == 'red' ? 'blue' : 'red');
                if (problem != null && context.mounted) _toast(context, problem);
              },
              icon: const Icon(Icons.swap_horiz),
              label: Text('Switch to ${me.team == 'red' ? 'Blue' : 'Red'} side'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => CalibrateScreen(client: client)),
              ),
              icon: const Icon(Icons.palette_outlined),
              label: Text(me.color == null ? 'Scan my colour' : 'Scan my colour again'),
            ),
          ],
          const SizedBox(height: 16),
          if (client.isHost)
            FilledButton.icon(
              onPressed: () => _start(context),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start round'),
            )
          else
            const Text('Waiting for the host to start...', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          const Text(
            'Each player wears one bright item (T-shirt, bib or armband) in a colour nobody else has. '
            'Scan it once in the light you will play in.',
            style: TextStyle(color: Colors.white60),
          ),
        ],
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
    final ranked = [...room.players]..sort((a, b) => b.tags != a.tags ? b.tags - a.tags : b.hits - a.hits);
    final mvp = ranked.isEmpty ? null : ranked.first;
    return Scaffold(
      appBar: AppBar(title: const Text('Round over'), automaticallyImplyLeading: false),
      body: ListView(
        padding: EdgeInsets.symmetric(horizontal: wideGutter(context, 20), vertical: 20),
        children: [
          Text(winner, textAlign: TextAlign.center, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${room.scoreRed}', style: const TextStyle(fontSize: 48, color: teamRed, fontWeight: FontWeight.w800)),
              const Text('  :  ', style: TextStyle(fontSize: 40)),
              Text('${room.scoreBlue}', style: const TextStyle(fontSize: 48, color: teamBlue, fontWeight: FontWeight.w800)),
            ],
          ),
          if (mvp != null && mvp.tags > 0)
            Text('MVP: ${mvp.name}', textAlign: TextAlign.center, style: const TextStyle(color: neonCyan, fontSize: 18)),
          const SizedBox(height: 16),
          for (final p in ranked)
            ListTile(
              leading: ColorDot(color: p.color),
              title: Text(p.name, style: TextStyle(color: teamColor(p.team))),
              subtitle: Text('${p.hits} hits, ${p.headshots} headshots, from ${p.pulses} shots (${p.accuracy}%)'
                  '${p.suspect ? '  · unusually accurate, check it' : ''}'),
              trailing: Text('${p.tags} tags', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 16),
          if (client.isHost)
            FilledButton.icon(
              onPressed: () async {
                final problem = await client.start();
                if (problem != null && context.mounted) _toast(context, problem);
              },
              icon: const Icon(Icons.replay),
              label: const Text('Play again'),
            )
          else
            const Text('Waiting for the host to start the next round...', textAlign: TextAlign.center),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Leave room')),
        ],
      ),
    );
  }
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
