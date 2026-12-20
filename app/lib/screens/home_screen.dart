import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/lan.dart';
import '../local/wifi_play.dart';
import '../main.dart';
import '../net/game_client.dart';
import '../widgets/neon.dart';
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
    final route = MaterialPageRoute<LanGame>(
      builder: (_) => RoomScreen(client: client, wifi: note),
    );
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

  /// "Play online": server address, host a room, or join one by code.
  Future<void> _openOnline() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: GlassPanel(
                glow: neonViolet,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.public, color: neonViolet),
                          SizedBox(width: 10),
                          Text('Play online', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'For friends on different networks. Online games tell players apart by shirt colour only, '
                        'so wear something bright.',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _code,
                              maxLength: 4,
                              textCapitalization: TextCapitalization.characters,
                              style: const TextStyle(letterSpacing: 6, fontWeight: FontWeight.w800, fontSize: 18),
                              decoration: const InputDecoration(labelText: 'Room code', counterText: ''),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 120,
                            child: NeonButton(
                              label: 'Join',
                              height: 50,
                              colors: const [neonViolet, neonPink],
                              onPressed: _busy
                                  ? null
                                  : () {
                                      Navigator.pop(sheet);
                                      _go(host: false);
                                    },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      GhostButton(
                        label: 'Host a new room',
                        icon: Icons.add_circle_outline,
                        onPressed: _busy
                            ? null
                            : () {
                                Navigator.pop(sheet);
                                _go(host: true);
                              },
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Server',
                          helperText: 'Your own server prints its address when it starts.',
                          suffixIcon: IconButton(
                            tooltip: 'Use the LensTag server',
                            icon: const Icon(Icons.restore, size: 20),
                            onPressed: () => _server.text = defaultServerUrl,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openSafety() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.health_and_safety_outlined, color: neonCyan),
            SizedBox(width: 10),
            Text('Play safe'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SafeLine(Icons.landscape_outlined, 'Open ground only: no roads, water, stairs or traffic.'),
            _SafeLine(Icons.directions_walk, 'Walk, never run, while looking at your screen.'),
            _SafeLine(Icons.groups_outlined, 'Only aim at people who are playing.'),
            _SafeLine(Icons.smartphone, 'Phones only. No toy guns or weapon-shaped props.'),
            _SafeLine(Icons.lock_outline, 'Your camera picture stays on your phone and is never uploaded.'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
      ),
    );
  }

  Widget _brand(bool wide) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        LensTagMark(size: wide ? 92 : 72),
        const SizedBox(height: 18),
        Wordmark(size: wide ? 46 : 38),
        const SizedBox(height: 10),
        Text(
          'Team tag in the real world.\nYour phone is the blaster.',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.4),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          children: const [
            _Feature(Icons.wifi_tethering, 'Wi-Fi lobby, no code'),
            _Feature(Icons.person_search_outlined, 'Knows who you hit'),
            _Feature(Icons.radar, 'Enemy radar'),
          ],
        ),
        const SizedBox(height: 14),
        TextButton.icon(
          onPressed: _openSafety,
          icon: const Icon(Icons.health_and_safety_outlined, size: 18),
          label: const Text('Play safe'),
          style: TextButton.styleFrom(foregroundColor: Colors.white60, padding: EdgeInsets.zero),
        ),
      ],
    );
  }

  Widget _playPanel() {
    final open = [for (final g in _games) g];
    return GlassPanel(
      glow: neonCyan,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionLabel('Your name'),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: _name,
            builder: (context, _) => TextField(
              controller: _name,
              maxLength: 20,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                hintText: 'What should others call you?',
                counterText: '',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(8),
                  child: PlayerAvatar(name: _name.text, size: 32, ring: neonCyan),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          NeonButton(label: 'Play on this Wi-Fi', icon: Icons.wifi, busy: _busy, onPressed: () => _wifi()),
          const SizedBox(height: 8),
          const Text(
            'Everyone on the same Wi-Fi taps this and lands in one lobby.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: neonPink.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: neonPink.withValues(alpha: 0.4)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, color: neonPink, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_error!, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          SectionLabel(
            'Games on this Wi-Fi',
            trailing: open.isEmpty
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PulseDot(size: 6),
                      Text('Looking', style: TextStyle(color: Colors.white38, fontSize: 11)),
                    ],
                  )
                : Tag('${open.length} found'),
          ),
          const SizedBox(height: 8),
          if (open.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'None yet. Tap Play to host one, and friends here will see it.',
                style: TextStyle(color: Colors.white38, fontSize: 13),
              ),
            ),
          for (final g in open)
            _GameTile(
              game: g,
              busy: _busy,
              onJoin: () => _wifi(join: g),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text('Join Wi-Fi games by myself', style: TextStyle(fontSize: 13.5, color: Colors.white70)),
              ),
              Switch(
                value: _autoJoin,
                onChanged: (v) async {
                  setState(() => _autoJoin = v);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('autoJoinWifi', v);
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          GhostButton(label: 'Play online', icon: Icons.public, onPressed: _busy ? null : _openOnline),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(
      body: NeonBackground(
        child: SafeArea(
          child: wide
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Center(child: SingleChildScrollView(child: _brand(true))),
                      ),
                      const SizedBox(width: 32),
                      Expanded(
                        flex: 6,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: _playPanel(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: EdgeInsets.symmetric(horizontal: wideGutter(context, 20), vertical: 24),
                  children: [_brand(false), const SizedBox(height: 24), _playPanel()],
                ),
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: neonCyan),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(fontSize: 12.5, color: Colors.white70, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.game, required this.busy, required this.onJoin});
  final LanGame game;
  final bool busy;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final g = game;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: (g.open ? neonCyan : Colors.white).withValues(alpha: g.open ? 0.35 : 0.1)),
      ),
      child: Row(
        children: [
          PlayerAvatar(name: g.hostName, size: 36, ring: g.open ? neonCyan : null),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("${g.hostName}'s game", style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  '${g.players} ${g.players == 1 ? 'player' : 'players'} · '
                  '${g.open ? 'in the lobby' : 'round being played, join after it'}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          if (g.open)
            FilledButton(
              onPressed: busy ? null : onJoin,
              style: FilledButton.styleFrom(
                backgroundColor: neonCyan,
                foregroundColor: inkDeep,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Join', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          else
            const Icon(Icons.timer_outlined, color: Colors.white38),
        ],
      ),
    );
  }
}

class _SafeLine extends StatelessWidget {
  const _SafeLine(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.white60),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
        ],
      ),
    );
  }
}
