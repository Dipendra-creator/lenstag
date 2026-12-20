import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/lan.dart';
import '../local/wifi_play.dart';
import '../main.dart';
import '../net/game_client.dart';
import 'room_screen.dart';

/// Name, then play on this Wi-Fi (no server needed), or through a server.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _name = TextEditingController();
  final _server = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Listens for games on this Wi-Fi the whole time the app is open.
  LanNode? _node;
  StreamSubscription<List<LanGame>>? _nodeSub;
  List<LanGame> _games = const [];

  /// Join a Wi-Fi game by itself as soon as one turns up (once per app start).
  bool _autoJoin = true;
  bool _autoTried = false;
  bool _savedName = false;
  bool _inRoom = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      _name.text = p.getString('name') ?? '';
      _server.text = savedServerOrDefault(p.getString('server'));
      _savedName = _name.text.trim().isNotEmpty;
      if (mounted) setState(() => _autoJoin = p.getBool('autoJoinWifi') ?? true);
      _maybeAutoJoin();
    });
    _openNode();
  }

  Future<void> _openNode() async {
    try {
      final node = await LanNode.open();
      if (!mounted) {
        await node.close();
        return;
      }
      _node = node;
      _nodeSub = node.changes.listen((games) {
        if (!mounted) return;
        setState(() => _games = games);
        _maybeAutoJoin();
      });
    } catch (_) {
      // No Wi-Fi socket (for example the port is busy). The button still tries.
    }
  }

  @override
  void dispose() {
    _nodeSub?.cancel();
    _node?.close();
    super.dispose();
  }

  void _maybeAutoJoin() {
    if (!_autoJoin || _autoTried || !_savedName || _busy || _inRoom) return;
    LanGame? open;
    for (final g in _games) {
      if (g.open) {
        open = g;
        break;
      }
    }
    if (open == null) return;
    _autoTried = true;
    _wifi(join: open);
  }

  Future<String?> _checkName() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name.');
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name);
    return name;
  }

  /// Joins [join], or with no game given, finds or hosts one on this Wi-Fi.
  Future<void> _wifi({LanGame? join}) async {
    final name = await _checkName();
    if (name == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    WifiSeat seat;
    try {
      var node = _node;
      if (node == null) {
        await _openNode();
        node = _node;
      }
      if (join != null) {
        seat = await joinWifiGame(join, name);
      } else if (node == null) {
        throw WifiProblem("Couldn't look for games on this Wi-Fi. Close other game apps and try again.");
      } else {
        seat = await playOnWifi(node, name);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is WifiProblem ? e.message : 'Something went wrong. Try again.';
        });
      }
      return;
    }
    if (!mounted) return seat.close();
    setState(() => _busy = false);
    final host = seat.hostName;
    final note = WifiNote(
      hosting: seat.hosting,
      hostName: host,
      address: seat.addresses.isEmpty
          ? null
          : seat.addresses.map((a) => 'ws://${a.address}:${seat.server?.port}').join(' or '),
    );
    final better = await _enterRoom(seat.client, note: note, seat: seat);
    _node?.host(null);
    await seat.close();
    if (better != null && mounted) await _wifi(join: better);
  }

  /// Shows the room until the player leaves. Returns another Wi-Fi game to move
  /// to when two phones both started hosting at once.
  Future<LanGame?> _enterRoom(GameClient client, {WifiNote? note, WifiSeat? seat}) async {
    final nav = Navigator.of(context);
    final route = MaterialPageRoute<LanGame>(builder: (_) => RoomScreen(client: client, wifi: note));
    _inRoom = true;
    final node = _node;
    node?.quiet = seat != null && !seat.hosting;
    StreamSubscription<List<LanGame>>? watch;
    if (node != null && seat != null && seat.hosting) {
      watch = node.changes.listen((_) {
        final g = betterGameThan(node, seat);
        if (g == null || !route.isActive) return;
        nav.popUntil((r) => r == route);
        nav.pop(g);
      });
    }
    final result = await nav.push(route);
    await watch?.cancel();
    node?.quiet = false;
    _inRoom = false;
    return result;
  }

  Future<void> _go({required bool host}) async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Please enter your name.');
    if (!host && _code.text.trim().length != 4) {
      return setState(() => _error = 'Room codes have 4 letters.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name);
    await prefs.setString('server', _server.text.trim());

    final client = GameClient();
    try {
      await client.connect(_server.text.trim());
    } catch (_) {
      client.dispose();
      return setState(() {
        _busy = false;
        _error = "Can't reach the server. Check your internet connection and the server address.";
      });
    }
    final problem = host ? await client.create(name) : await client.join(_code.text, name);
    if (!mounted) return;
    if (problem != null) {
      client.dispose();
      return setState(() {
        _busy = false;
        _error = problem;
      });
    }
    setState(() => _busy = false);
    await _enterRoom(client);
    client.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: wideGutter(context, 24), vertical: 24),
          children: [
            const SizedBox(height: 24),
            const Text(
              'LensTag',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: neonCyan, letterSpacing: 2),
            ),
            const Text(
              'Real-world team tag through your camera',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _name,
              maxLength: 20,
              decoration: const InputDecoration(labelText: 'Your name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : () => _wifi(),
              icon: const Icon(Icons.wifi),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Play on this Wi-Fi', style: TextStyle(fontSize: 18)),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Everyone on the same Wi-Fi taps this and lands in one lobby. No server or code needed.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60),
              ),
            ),
            const SizedBox(height: 12),
            for (final g in _games)
              Card(
                child: ListTile(
                  leading: Icon(g.open ? Icons.sports_esports : Icons.timer_outlined, color: neonCyan),
                  title: Text("${g.hostName}'s game"),
                  subtitle: Text(
                    '${g.players} ${g.players == 1 ? 'player' : 'players'} · '
                    '${g.open ? 'in the lobby' : 'round being played, join after it'}',
                  ),
                  trailing: g.open
                      ? FilledButton.tonal(onPressed: _busy ? null : () => _wifi(join: g), child: const Text('Join'))
                      : null,
                ),
              ),
            SwitchListTile(
              value: _autoJoin,
              onChanged: (v) async {
                setState(() => _autoJoin = v);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('autoJoinWifi', v);
              },
              title: const Text('Join Wi-Fi games by myself'),
              subtitle: const Text('When the app opens and someone on this Wi-Fi is hosting, go straight to their lobby.'),
              contentPadding: EdgeInsets.zero,
            ),
            ExpansionTile(
              title: const Text('Play online'),
              subtitle: const Text('For phones on different networks. Uses the LensTag server unless you change it.'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                TextField(
                  controller: _server,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: 'Server address',
                    helperText: 'Default: $defaultServerUrl. Your own server prints its address when it starts.',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'Use the LensTag server',
                      icon: const Icon(Icons.restore),
                      onPressed: () => setState(() => _server.text = defaultServerUrl),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _go(host: true),
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('Host a room'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _code,
                        maxLength: 4,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'Room code', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: FilledButton.tonal(
                        onPressed: _busy ? null : () => _go(host: false),
                        child: const Text('Join'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: neonPink)),
              ),
            const SizedBox(height: 24),
            const _SafetyCard(),
          ],
        ),
      ),
    );
  }
}

class _SafetyCard extends StatelessWidget {
  const _SafetyCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Play safe', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            SizedBox(height: 8),
            Text('• Open ground only: no roads, water, stairs or traffic.'),
            Text('• Walk, never run, while looking at your screen.'),
            Text('• Only aim at people who are playing.'),
            Text('• Phones only. No toy guns or weapon-shaped props.'),
            Text('• Your camera picture stays on your phone and is never uploaded.'),
          ],
        ),
      ),
    );
  }
}
