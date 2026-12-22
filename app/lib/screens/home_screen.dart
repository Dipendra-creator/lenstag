import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/lan.dart';
import '../local/wifi_play.dart';
import '../main.dart';
import '../net/game_client.dart';
import '../local/practice.dart';
import '../widgets/tac.dart';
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
  _Mode _mode = _Mode.wifi;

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

  /// Practice against bots on this phone alone.
  Future<void> _practice() async {
    final name = await _checkName();
    if (name == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    PracticeSession session;
    try {
      session = await PracticeSession.start(name);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't start practice. Close the app and try again.";
        });
      }
      return;
    }
    if (!mounted) return session.close();
    setState(() => _busy = false);
    _inRoom = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoomScreen(client: session.client, practice: session),
      ),
    );
    _inRoom = false;
    await session.close();
  }

  void _start() {
    switch (_mode) {
      case _Mode.wifi:
        _wifi();
      case _Mode.online:
        _openOnline();
      case _Mode.practice:
        _practice();
    }
  }

  /// "Online match": server address, host a room, or join one by code.
  Future<void> _openOnline() async {
    final name = await _checkName();
    if (name == null || !mounted) return;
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
              child: TacPanel(
                accent: tacAmber,
                title: 'Online match',
                opacity: 1,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'For friends on different networks. Online matches tell players apart by shirt colour '
                        'only, so wear something bright.',
                        style: TextStyle(color: tacMuted, fontSize: 13.5),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _code,
                              maxLength: 4,
                              textCapitalization: TextCapitalization.characters,
                              style: tekoStyle(28, spacing: 8),
                              decoration: const InputDecoration(labelText: 'Room code', counterText: ''),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 130,
                            child: TacButton(
                              label: 'Join',
                              height: 52,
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
                      TacOutlineButton(
                        label: 'Host a new room',
                        icon: Icons.add_circle_outline,
                        onPressed: _busy
                            ? null
                            : () {
                                Navigator.pop(sheet);
                                _go(host: true);
                              },
                      ),
                      const SizedBox(height: 14),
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
        title: Text('PLAY SAFE', style: tekoStyle(30, color: tacAmber, spacing: 2)),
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
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('GOT IT'))],
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: [
        // Your callsign.
        SizedBox(
          width: 280,
          child: TacPanel(
            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
            child: Row(
              children: [
                ListenableBuilder(
                  listenable: _name,
                  builder: (context, _) => PlayerBadge(name: _name.text, edge: tacAmber, size: 38),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('CALLSIGN', style: labelStyle(size: 10)),
                      TextField(
                        controller: _name,
                        maxLength: 20,
                        textCapitalization: TextCapitalization.words,
                        style: tekoStyle(22, spacing: 1.2),
                        decoration: const InputDecoration(
                          isDense: true,
                          counterText: '',
                          filled: false,
                          hintText: 'TAP TO ENTER',
                          contentPadding: EdgeInsets.only(top: 2),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.edit, size: 15, color: tacMuted),
              ],
            ),
          ),
        ),
        const Spacer(),
        _IconPlate(icon: Icons.health_and_safety_outlined, label: 'Safety', onTap: _openSafety),
      ],
    );
  }

  Widget _brand() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LensTagMark(size: 64),
        const SizedBox(height: 10),
        const Wordmark(height: 54),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(width: 22, height: 2, color: tacAmber),
            const SizedBox(width: 8),
            Text('REAL-WORLD SQUAD TAG', style: labelStyle(color: tacText, size: 13)),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Your phone is the blaster.\nTeam up, take cover, tag the other side.',
          style: TextStyle(color: tacMuted, fontSize: 15, height: 1.35),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: const [
            TacTag('4 guns', icon: Icons.local_fire_department_outlined, color: tacText),
            TacTag('Headshots', icon: Icons.gps_fixed, color: tacText),
            TacTag('Enemy radar', icon: Icons.radar, color: tacText),
          ],
        ),
      ],
    );
  }

  Widget _modes() {
    final open = [for (final g in _games) g];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          'Select mode',
          trailing: _mode == _Mode.wifi
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BlinkDot(size: 6),
                    Text(
                      open.isEmpty ? 'SCANNING WI-FI' : '${open.length} GAME${open.length == 1 ? '' : 'S'} NEARBY',
                      style: tekoStyle(15, color: tacAmber, spacing: 1.5),
                    ),
                  ],
                )
              : null,
        ),
        const SizedBox(height: 10),
        _ModeCard(
          icon: Icons.wifi_tethering,
          title: 'Wi-Fi match',
          subtitle: 'Phones on this Wi-Fi find each other. No code.',
          on: _mode == _Mode.wifi,
          onTap: () => setState(() => _mode = _Mode.wifi),
        ),
        const SizedBox(height: 6),
        _ModeCard(
          icon: Icons.public,
          title: 'Online match',
          subtitle: 'Friends anywhere, with a 4-letter room code.',
          on: _mode == _Mode.online,
          onTap: () => setState(() => _mode = _Mode.online),
        ),
        const SizedBox(height: 6),
        _ModeCard(
          icon: Icons.smart_toy_outlined,
          title: 'Practice',
          subtitle: 'Just you against bots. Test guns and aim.',
          on: _mode == _Mode.practice,
          onTap: () => setState(() => _mode = _Mode.practice),
        ),
        if (_mode == _Mode.wifi && open.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final g in open)
            _GameTile(
              game: g,
              busy: _busy,
              onJoin: () => _wifi(join: g),
            ),
        ],
        if (_mode == _Mode.wifi)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Join Wi-Fi games by myself',
                  style: TextStyle(color: tacMuted.withValues(alpha: 0.9), fontSize: 13.5),
                ),
              ),
              Transform.scale(
                scale: 0.8,
                child: Switch(
                  value: _autoJoin,
                  onChanged: (v) async {
                    setState(() => _autoJoin = v);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool('autoJoinWifi', v);
                  },
                ),
              ),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: ShapeDecoration(
              color: tacAlert.withValues(alpha: 0.12),
              shape: cutCorners(6, BorderSide(color: tacAlert.withValues(alpha: 0.6))),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline, color: tacAlert, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!, style: const TextStyle(fontSize: 13.5))),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        TacButton(
          label: switch (_mode) {
            _Mode.wifi => 'Start',
            _Mode.online => 'Go online',
            _Mode.practice => 'Start practice',
          },
          icon: Icons.play_arrow_rounded,
          height: 54,
          fontSize: 30,
          busy: _busy,
          onPressed: _start,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return Scaffold(
      body: TacBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
            child: wide
                ? Column(
                    children: [
                      _topBar(),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: SingleChildScrollView(child: _brand()),
                              ),
                            ),
                            const SizedBox(width: 24),
                            SizedBox(
                              width: 400,
                              child: Center(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: _modes(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView(
                    children: [_topBar(), const SizedBox(height: 20), _brand(), const SizedBox(height: 20), _modes()],
                  ),
          ),
        ),
      ),
    );
  }
}

enum _Mode { wifi, online, practice }

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.on,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
        decoration: ShapeDecoration(
          color: on ? tacAmber.withValues(alpha: 0.13) : tacPanel.withValues(alpha: 0.9),
          shape: cutCorners(10, BorderSide(color: on ? tacAmber : tacLine, width: on ? 1.6 : 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: ShapeDecoration(color: on ? tacAmber : tacPanelHi, shape: cutCorners(8)),
              child: Icon(icon, color: on ? tacInk : tacMuted, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      title.toUpperCase(),
                      style: tekoStyle(23, color: on ? tacText : const Color(0xFFC9CFCA), spacing: 1.5),
                    ),
                  ),
                  Text(subtitle, style: const TextStyle(color: tacMuted, fontSize: 12.5)),
                ],
              ),
            ),
            if (on) const Icon(Icons.chevron_right, color: tacAmber),
          ],
        ),
      ),
    );
  }
}

class _IconPlate extends StatelessWidget {
  const _IconPlate({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tacPanel.withValues(alpha: 0.9),
      shape: cutCorners(8, const BorderSide(color: tacLine)),
      child: InkWell(
        customBorder: cutCorners(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 6),
          child: Row(
            children: [
              Icon(icon, size: 18, color: tacMuted),
              const SizedBox(width: 6),
              Text(label.toUpperCase(), style: tekoStyle(18, color: tacText, spacing: 1.5)),
            ],
          ),
        ),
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
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      decoration: ShapeDecoration(
        color: tacInk.withValues(alpha: 0.7),
        shape: cutCorners(8, BorderSide(color: g.open ? tacAmber.withValues(alpha: 0.6) : tacLine)),
      ),
      child: Row(
        children: [
          PlayerBadge(name: g.hostName, size: 30, edge: g.open ? tacAmber : null),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("${g.hostName}'s squad".toUpperCase(), style: tekoStyle(18, spacing: 1)),
                Text(
                  '${g.players} ${g.players == 1 ? 'player' : 'players'} · '
                  '${g.open ? 'in the lobby' : 'round being played, join after it'}',
                  style: const TextStyle(color: tacMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (g.open)
            SizedBox(
              width: 82,
              child: TacButton(label: 'Join', height: 36, fontSize: 20, onPressed: busy ? null : onJoin),
            )
          else
            const Icon(Icons.timer_outlined, color: tacMuted),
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
          Icon(icon, size: 18, color: tacAmber),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        ],
      ),
    );
  }
}
