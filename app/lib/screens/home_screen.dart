import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';
import '../net/game_client.dart';
import 'room_screen.dart';

/// Name, server address, and Host or Join.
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

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      _name.text = p.getString('name') ?? '';
      _server.text = p.getString('server') ?? 'ws://192.168.1.10:8080';
    });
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
        _error = "Can't reach the server. Check the address and that you're on the same Wi-Fi.";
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
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RoomScreen(client: client)));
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
            TextField(
              controller: _server,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Server address',
                helperText: 'Shown when the server starts, e.g. ws://192.168.1.10:8080',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : () => _go(host: true),
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Host a room'),
            ),
            const SizedBox(height: 24),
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
