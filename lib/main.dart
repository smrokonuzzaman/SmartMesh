import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

const serviceId = 'org.smartmesh.offline';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.instance.init();
  runApp(const SmartMeshApp());
}

class SmartMeshApp extends StatelessWidget {
  const SmartMeshApp({super.key});

  @override
  Widget build(BuildContext context) => const CupertinoApp(
        title: 'SmartMesh',
        debugShowCheckedModeBanner: false,
        theme: CupertinoThemeData(
          brightness: Brightness.dark,
          primaryColor: Color(0xFF35D0BA),
          scaffoldBackgroundColor: Color(0xFF0B1220),
          barBackgroundColor: Color(0xFF101928),
        ),
        home: HomePage(),
      );
}

class Store {
  Store._();
  static final Store instance = Store._();

  Database? db;
  SharedPreferences? preferences;

  // Changing this value tells the History page to reload its messages.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  // SQLite is used on Android/iOS/desktop. SharedPreferences is used on web,
  // where sqflite is not supported.
  static const String _webMessagesKey = 'smartmesh_messages';

  Future<void> init() async {
    if (kIsWeb) {
      preferences = await SharedPreferences.getInstance();
      return;
    }

    final databasePath = p.join(await getDatabasesPath(), 'smartmesh.db');
    db = await openDatabase(
      databasePath,
      version: 1,
      onCreate: (database, version) async {
        await database.execute(
          'CREATE TABLE messages('
          'id TEXT PRIMARY KEY, '
          'sender TEXT, '
          'body TEXT, '
          'kind TEXT, '
          'createdAt TEXT, '
          'lat REAL, '
          'lon REAL'
          ')',
        );
      },
    );
  }

  Future<void> save(Map<String, dynamic> message) async {
    if (kIsWeb) {
      final prefs = preferences ??= await SharedPreferences.getInstance();
      final messages = await _webAll();
      final id = message['id']?.toString();

      // Avoid adding the same message more than once.
      if (id != null &&
          messages.any((item) => item['id']?.toString() == id)) {
        return;
      }

      messages.insert(0, Map<String, dynamic>.from(message));
      await prefs.setString(
        _webMessagesKey,
        jsonEncode(messages.take(200).toList()),
      );
    } else {
      if (db == null) return;
      await db!.insert(
        'messages',
        message,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    revision.value++;
  }

  Future<bool> contains(String id) async {
    if (kIsWeb) {
      final messages = await _webAll();
      return messages.any((message) => message['id']?.toString() == id);
    }

    if (db == null) return false;
    final rows = await db!.query(
      'messages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> _webAll() async {
    final prefs = preferences ??= await SharedPreferences.getInstance();
    final raw = prefs.getString(_webMessagesKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<List<Map<String, dynamic>>> all() async {
    if (kIsWeb) {
      final messages = await _webAll();
      messages.sort((a, b) => (b['createdAt'] ?? '')
          .toString()
          .compareTo((a['createdAt'] ?? '').toString()));
      return messages.take(200).toList();
    }

    if (db == null) return <Map<String, dynamic>>[];
    return db!.query('messages', orderBy: 'createdAt DESC', limit: 200);
  }
}

class Mesh {
  Mesh._();
  static final Mesh instance = Mesh._();

  Nearby? nearby;
  final Map<String, String> peers = <String, String>{};
  final Set<String> seen = <String>{};
  final StreamController<String> events = StreamController<String>.broadcast();
  bool running = false;
  final String name = 'SmartMesh-${Random().nextInt(9000) + 1000}';

  Future<bool> permissions() async {
    final results = await <Future<PermissionStatus>>[
      Permission.bluetoothScan.request(),
      Permission.bluetoothConnect.request(),
      Permission.bluetoothAdvertise.request(),
      Permission.locationWhenInUse.request(),
      Permission.nearbyWifiDevices.request(),
    ].wait;
    return results.every(
      (status) => status.isGranted || status.isLimited,
    );
  }

  void accept(String id) {
    nearby?.acceptConnection(
      id,
      onPayLoadRecieved: (from, payload) {
        if (payload.type == PayloadType.BYTES && payload.bytes != null) {
          receive(from, utf8.decode(payload.bytes!));
        }
      },
    );
  }

  Future<void> start() async {
    if (kIsWeb) {
      events.add('Mesh networking is unavailable in the web browser.');
      return;
    }
    if (running) return;
    if (!await permissions()) {
      events.add('Nearby-device permissions not granted.');
      return;
    }

    try {
      nearby = Nearby();
      await nearby!.startAdvertising(
        name,
        Strategy.P2P_CLUSTER,
        onConnectionInitiated: (id, info) => accept(id),
        onConnectionResult: (id, status) {
          if (status == Status.CONNECTED) {
            peers[id] = id;
            events.add('Peer connected: $id');
          }
        },
        onDisconnected: (id) {
          peers.remove(id);
          events.add('Peer disconnected');
        },
        serviceId: serviceId,
      );

      await nearby!.startDiscovery(
        name,
        Strategy.P2P_CLUSTER,
        onEndpointFound: (id, peerName, service) async {
          if (peers.containsKey(id)) return;
          try {
            await nearby!.requestConnection(
              name,
              id,
              onConnectionInitiated: (endpointId, info) => accept(endpointId),
              onConnectionResult: (endpointId, status) {
                if (status == Status.CONNECTED) {
                  peers[endpointId] = peerName;
                  events.add('Connected to $peerName');
                }
              },
              onDisconnected: (endpointId) {
                peers.remove(endpointId);
                events.add('Peer disconnected');
              },
            );
          } catch (error) {
            events.add('Connection error: $error');
          }
        },
        onEndpointLost: (id) => events.add('Device left range'),
        serviceId: serviceId,
      );
      running = true;
      events.add('Mesh discovery and advertising started.');
    } catch (error) {
      events.add('Could not start mesh: $error');
    }
  }

  Future<void> stop() async {
    if (kIsWeb) {
      peers.clear();
      running = false;
      events.add('Mesh stopped.');
      return;
    }
    await nearby?.stopDiscovery();
    await nearby?.stopAdvertising();
    await nearby?.stopAllEndpoints();
    nearby = null;
    peers.clear();
    running = false;
    events.add('Mesh stopped.');
  }

  Future<void> send(String body, String kind,
      {double? lat, double? lon}) async {
    final id =
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(9999)}';
    final createdAt = DateTime.now().toIso8601String();
    final message = <String, dynamic>{
      'id': id,
      'sender': name,
      'body': body,
      'kind': kind,
      'createdAt': createdAt,
      'lat': lat,
      'lon': lon,
      'ttl': 5,
    };
    seen.add(id);
    await Store.instance.save({
      'id': id,
      'sender': name,
      'body': body,
      'kind': kind,
      'createdAt': createdAt,
      'lat': lat,
      'lon': lon,
    });
    await broadcast(message);
    events.add(
      peers.isEmpty
          ? '$kind saved to history. No peers are connected.'
          : '$kind saved to history and sent to ${peers.length} connected peer(s).',
    );
  }

  Future<void> receive(String endpoint, String raw) async {
    try {
      final message = jsonDecode(raw) as Map<String, dynamic>;
      final id = message['id'] as String?;
      if (id == null || seen.contains(id) || await Store.instance.contains(id)) {
        return;
      }
      seen.add(id);
      await Store.instance.save({
        'id': id,
        'sender': message['sender'] ?? 'Unknown',
        'body': message['body'] ?? '',
        'kind': message['kind'] ?? 'CHAT',
        'createdAt': message['createdAt'] ?? DateTime.now().toIso8601String(),
        'lat': message['lat'],
        'lon': message['lon'],
      });
      events.add('Received ${message['kind']} from ${message['sender']}');
      final ttl = (message['ttl'] as num? ?? 0).toInt();
      if (ttl > 0) {
        message['ttl'] = ttl - 1;
        await broadcast(message, except: endpoint);
      }
    } catch (_) {
      events.add('Invalid message received.');
    }
  }

  Future<void> broadcast(Map<String, dynamic> message,
      {String? except}) async {
    if (kIsWeb) return;
    final bytes = utf8.encode(jsonEncode(message));
    for (final id in peers.keys.toList()) {
      if (id == except) continue;
      try {
        await nearby!.sendBytesPayload(id, bytes);
      } catch (_) {}
    }
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  bool busy = false;
  String status = 'Mesh network stopped';
  StreamSubscription<String>? subscription;

  static const Color bg = Color(0xFF0B1220);
  static const Color surface = Color(0xFF151F30);
  static const Color surface2 = Color(0xFF1C2A3D);
  static const Color accent = Color(0xFF35D0BA);
  static const Color muted = Color(0xFF91A2B7);
  static const Color danger = Color(0xFFFF5263);

  @override
  void initState() {
    super.initState();
    subscription = Mesh.instance.events.stream.listen((message) {
      if (!mounted) return;
      setState(() {
        status = message;
        busy = false;
      });
    });
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  Future<void> start() async {
    setState(() => busy = true);
    await Mesh.instance.start();
    if (mounted) setState(() => busy = false);
  }

  Future<void> compose(String title, String kind) async {
    final controller = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: controller,
            maxLines: 4,
            placeholder: 'Type your message...',
            padding: const EdgeInsets.all(12),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final text = controller.text.trim();
              if (text.isNotEmpty) await Mesh.instance.send(text, kind);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  Future<void> sos() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Send emergency SOS?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'This broadcasts an emergency alert to connected SmartMesh devices.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('SEND SOS'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await Mesh.instance.send('Emergency! I need assistance.', 'SOS');
    }
  }

  Future<void> shareLocation() async {
    if (kIsWeb) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => const CupertinoAlertDialog(
          title: Text('Location unavailable'),
          content: Text('Location sharing requires the Android app.'),
        ),
      );
      return;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => status = 'Location service disabled');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => status = 'Location permission required');
        return;
      }
      final position = await Geolocator.getCurrentPosition();
      await Mesh.instance.send(
        'My location: ${position.latitude}, ${position.longitude}',
        'LOCATION',
        lat: position.latitude,
        lon: position.longitude,
      );
    } catch (error) {
      if (mounted) setState(() => status = 'Location error: $error');
    }
  }

  Widget pageHeader(String eyebrow, String title, String subtitle) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(eyebrow.toUpperCase(),
                style: const TextStyle(
                    color: accent,
                    fontSize: 11,
                    letterSpacing: 1.8,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 7),
            Text(title,
                style: const TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5)),
            const SizedBox(height: 5),
            Text(subtitle,
                style: const TextStyle(color: muted, fontSize: 13, height: 1.4)),
          ],
        ),
      );

  Widget panel({required Widget child,
      EdgeInsets padding = const EdgeInsets.all(16)}) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF26364B)),
        ),
        child: child,
      );

  Widget smallAction({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Color color = accent,
  }) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF26364B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 21),
              ),
              const SizedBox(height: 13),
              Text(title,
                  style: const TextStyle(
                      color: CupertinoColors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14)),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(color: muted, fontSize: 11)),
            ],
          ),
        ),
      );

  Widget dashboard() {
    final active = Mesh.instance.running;
    final peerCount = Mesh.instance.peers.length;
    return CupertinoPageScaffold(
      backgroundColor: bg,
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Row(children: [
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14)),
                child: const Icon(CupertinoIcons.dot_radiowaves_left_right,
                    color: accent, size: 23),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SmartMesh',
                          style: TextStyle(
                              color: CupertinoColors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800)),
                      Text('OFFLINE EMERGENCY NETWORK',
                          style: TextStyle(
                              color: muted, fontSize: 9, letterSpacing: 1.2)),
                    ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                    color: (active ? accent : muted).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(30)),
                child: Row(children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        color: active ? accent : muted, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(active ? 'ACTIVE' : 'OFFLINE',
                      style: TextStyle(
                          color: active ? accent : muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8)),
                ]),
              ),
            ]),
            const SizedBox(height: 27),
            const Text('Stay connected.',
                style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8)),
            const SizedBox(height: 5),
            const Text('Send help requests and messages without internet.',
                style: TextStyle(color: muted, fontSize: 13)),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: sos,
              child: Container(
                padding: const EdgeInsets.all(19),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF6472), Color(0xFFD92D48)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x443F1020),
                        blurRadius: 22,
                        offset: Offset(0, 9))
                  ],
                ),
                child: Row(children: [
                  Container(
                    width: 53,
                    height: 53,
                    decoration: BoxDecoration(
                        color: const Color(0x33FFFFFF),
                        borderRadius: BorderRadius.circular(17)),
                    child: const Icon(CupertinoIcons.exclamationmark_triangle_fill,
                        color: CupertinoColors.white, size: 27),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('EMERGENCY SOS',
                              style: TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.5)),
                          SizedBox(height: 4),
                          Text('Broadcast an urgent alert to nearby peers',
                              style: TextStyle(
                                  color: Color(0xFFFFE5E8), fontSize: 11)),
                        ]),
                  ),
                  const Icon(CupertinoIcons.chevron_right,
                      color: CupertinoColors.white, size: 18),
                ]),
              ),
            ),
            const SizedBox(height: 17),
            panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Expanded(
                        child: Text('NETWORK OVERVIEW',
                            style: TextStyle(
                                color: muted,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2))),
                    Icon(active ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.pause_circle,
                        color: active ? accent : muted, size: 16),
                  ]),
                  const SizedBox(height: 15),
                  Row(children: [
                    Expanded(child: _stat('CONNECTED PEERS', '$peerCount', CupertinoIcons.person_2, accent)),
                    Container(width: 1, height: 43, color: const Color(0xFF2A3A50)),
                    Expanded(child: _stat('NETWORK', active ? 'Running' : 'Stopped', CupertinoIcons.dot_radiowaves_left_right, active ? accent : muted)),
                  ]),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(color: surface2, borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      const Icon(CupertinoIcons.info_circle, color: muted, size: 15),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status, style: const TextStyle(color: muted, fontSize: 11))),
                    ]),
                  ),
                  const SizedBox(height: 13),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      color: accent,
                      borderRadius: BorderRadius.circular(13),
                      onPressed: busy ? null : start,
                      child: Text(
                        busy ? 'Starting network...' : active ? 'Refresh network' : 'Start offline network',
                        style: const TextStyle(color: Color(0xFF071B1B), fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const Text('Quick actions', style: TextStyle(color: CupertinoColors.white, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 11,
              crossAxisSpacing: 11,
              childAspectRatio: 1.28,
              children: [
                smallAction(icon: CupertinoIcons.chat_bubble_text, title: 'Offline chat', subtitle: 'Send a text message', onTap: () => compose('New offline message', 'CHAT')),
                smallAction(icon: CupertinoIcons.location_solid, title: 'Share location', subtitle: 'Send your coordinates', onTap: shareLocation, color: const Color(0xFF65A8FF)),
                smallAction(icon: CupertinoIcons.chat_bubble_text, title: 'Broadcast', subtitle: 'Message nearby peers', onTap: () => compose('Emergency broadcast', 'BROADCAST'), color: const Color(0xFFFFB454)),
                smallAction(icon: CupertinoIcons.device_phone_portrait, title: 'Nearby devices', subtitle: 'View connected peers', onTap: () => setState(() => tab = 1), color: const Color(0xFFB69BFF)),
              ],
            ),
            const SizedBox(height: 19),
            const Row(children: [
              Icon(CupertinoIcons.lock_shield, color: accent, size: 16),
              SizedBox(width: 7),
              Expanded(child: Text('Designed for device-to-device communication when internet is unavailable.', style: TextStyle(color: muted, fontSize: 10, height: 1.4))),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, IconData icon, Color color) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: muted, fontSize: 8, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(color: CupertinoColors.white, fontSize: 14, fontWeight: FontWeight.w800)),
          ])),
        ]),
      );

  Widget services() => CupertinoPageScaffold(
        backgroundColor: bg,
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            pageHeader('SmartMesh tools', 'Services', 'Service information'),
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(CupertinoIcons.clock, color: muted, size: 54),
                    SizedBox(height: 18),
                    Text('This page is not available now.', textAlign: TextAlign.center, style: TextStyle(color: CupertinoColors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      );

  Widget devices() {
    final connectedPeers = Mesh.instance.peers;
    return CupertinoPageScaffold(
      backgroundColor: bg,
      child: SafeArea(
        bottom: false,
        child: Column(children: [
          pageHeader('Mesh connections', 'Nearby devices', 'Devices discovered and connected to your local mesh.'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: panel(child: Row(children: [
              Container(width: 48, height: 48, decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(15)), child: const Icon(CupertinoIcons.wifi, color: accent, size: 24)),
              const SizedBox(width: 13),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Mesh discovery', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(Mesh.instance.running ? 'Searching for nearby devices' : 'Start the network to find peers', style: const TextStyle(color: muted, fontSize: 11)),
              ])),
              Text('${connectedPeers.length}', style: const TextStyle(color: accent, fontSize: 22, fontWeight: FontWeight.w900)),
            ])),
          ),
          const SizedBox(height: 18),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Row(children: [
            const Expanded(child: Text('CONNECTED DEVICES', style: TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.1))),
            Text('${connectedPeers.length} device(s)', style: const TextStyle(color: muted, fontSize: 10)),
          ])),
          const SizedBox(height: 9),
          Expanded(
            child: connectedPeers.isEmpty
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 78, height: 78, decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(25)), child: const Icon(CupertinoIcons.device_phone_portrait, color: muted, size: 34)),
                    const SizedBox(height: 15),
                    const Text('No devices connected', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 5),
                    const Text('Start discovery to look for nearby peers.', style: TextStyle(color: muted, fontSize: 11)),
                  ]))
                : ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    children: connectedPeers.entries.map((entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: panel(child: Row(children: [
                        const Icon(CupertinoIcons.device_phone_portrait, color: accent, size: 22),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(entry.value, style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          const Text('Connected peer', style: TextStyle(color: muted, fontSize: 11)),
                        ])),
                        const Icon(CupertinoIcons.checkmark_circle_fill, color: accent, size: 18),
                      ])),
                    )).toList(),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 105),
            child: Row(children: [
              Expanded(child: CupertinoButton.filled(onPressed: busy ? null : start, borderRadius: BorderRadius.circular(13), child: Text(busy ? 'Starting...' : 'Start discovery'))),
              const SizedBox(width: 10),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 14),
                color: surface2,
                borderRadius: BorderRadius.circular(13),
                onPressed: () async {
                  await Mesh.instance.stop();
                  if (mounted) setState(() => status = 'Mesh stopped.');
                },
                child: const Icon(CupertinoIcons.stop_fill, color: danger, size: 18),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  // History automatically reloads whenever Store.save() stores a message.
  Widget history() => CupertinoPageScaffold(
        backgroundColor: bg,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pageHeader('Your activity', 'Message history', 'Messages saved locally on this device.'),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: Store.instance.revision,
                  builder: (context, revision, child) => FutureBuilder<List<Map<String, dynamic>>>(
                    future: Store.instance.all(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CupertinoActivityIndicator(color: accent));
                      }
                      if (snapshot.hasError) {
                        return const Center(child: Text('Unable to load messages.', style: TextStyle(color: muted)));
                      }
                      if (!snapshot.hasData || snapshot.data!.isEmpty) {
                        return Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(CupertinoIcons.tray, color: muted, size: 48),
                            const SizedBox(height: 15),
                            const Text('Nothing here yet', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                            const SizedBox(height: 6),
                            const Text('Your sent and received messages will appear here.', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 11)),
                          ]),
                        );
                      }

                      final messages = snapshot.data!;
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 110),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final message = messages[index];
                          final kind = (message['kind'] ?? 'CHAT').toString();
                          final color = kind == 'SOS'
                              ? danger
                              : kind == 'LOCATION'
                                  ? const Color(0xFF65A8FF)
                                  : kind == 'BROADCAST'
                                      ? const Color(0xFFFFB454)
                                      : accent;
                          // chat_bubble_text is used for BROADCAST for compatibility
                          // with Flutter versions that do not include CupertinoIcons.megaphone.
                          final icon = kind == 'SOS'
                              ? CupertinoIcons.exclamationmark_triangle
                              : kind == 'LOCATION'
                                  ? CupertinoIcons.location
                                  : CupertinoIcons.chat_bubble_text;
                          final date = (message['createdAt'] ?? '')
                              .toString()
                              .replaceFirst('T', ' ')
                              .split('.')
                              .first;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: panel(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(13)),
                                    child: Icon(icon, color: color, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Expanded(child: Text(kind, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.8))),
                                        Text(date, style: const TextStyle(color: muted, fontSize: 9)),
                                      ]),
                                      const SizedBox(height: 8),
                                      Text((message['body'] ?? '').toString(), style: const TextStyle(color: CupertinoColors.white, fontSize: 13, height: 1.5)),
                                      const SizedBox(height: 8),
                                      Row(children: [
                                        const Icon(CupertinoIcons.person, color: muted, size: 12),
                                        const SizedBox(width: 5),
                                        Expanded(child: Text('From ${message['sender'] ?? 'Unknown'}', style: const TextStyle(color: muted, fontSize: 10))),
                                        const Icon(CupertinoIcons.checkmark_circle_fill, color: accent, size: 13),
                                        const SizedBox(width: 4),
                                        const Text('Saved', style: TextStyle(color: accent, fontSize: 10)),
                                      ]),
                                    ]),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget settings() => CupertinoPageScaffold(
        backgroundColor: bg,
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
            children: [
              pageHeader('Preferences', 'Settings', 'App information, privacy and safety.'),
              panel(child: Column(children: [
                const Row(children: [
                  Icon(CupertinoIcons.lock_shield_fill, color: accent, size: 21),
                  SizedBox(width: 11),
                  Expanded(child: Text('Privacy & safety', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 12),
                const Text('Messages are stored locally on this Android device. SmartMesh uses nearby-device connectivity to exchange messages without relying on internet access.', style: TextStyle(color: muted, fontSize: 12, height: 1.6)),
              ])),
              const SizedBox(height: 12),
              panel(child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(CupertinoIcons.info_circle_fill, color: Color(0xFFFFB454), size: 20),
                  SizedBox(width: 11),
                  Text('Important notice', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w800)),
                ]),
                SizedBox(height: 12),
                Text('SmartMesh is a prototype communication aid. It is not a replacement for official emergency services. Network availability depends on nearby compatible devices and permissions.', style: TextStyle(color: muted, fontSize: 12, height: 1.6)),
              ])),
              const SizedBox(height: 12),
              panel(child: const Row(children: [
                Icon(CupertinoIcons.dot_radiowaves_left_right, color: accent, size: 23),
                SizedBox(width: 11),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('SmartMesh', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w800)),
                  SizedBox(height: 3),
                  Text('Offline Emergency Communication System', style: TextStyle(color: muted, fontSize: 10)),
                ])),
                Text('PROTOTYPE', style: TextStyle(color: accent, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
              ])),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[dashboard(), devices(), services(), history(), settings()];
    return CupertinoTabScaffold(
      tabBar: CupertinoTabBar(
        backgroundColor: const Color(0xF2101928),
        activeColor: accent,
        inactiveColor: muted,
        border: const Border(top: BorderSide(color: Color(0xFF26364B), width: 0.6)),
        onTap: (index) => setState(() => tab = index),
        currentIndex: tab,
        items: const [
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.house_fill), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.device_phone_portrait), label: 'Devices'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.square_grid_2x2), label: 'Services'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.time), label: 'History'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.settings), label: 'Settings'),
        ],
      ),
      tabBuilder: (context, index) => pages[index],
    );
  }
}
