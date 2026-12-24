import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const url = String.fromEnvironment('SUPABASE_URL');
const key = String.fromEnvironment('SUPABASE_KEY');
const pushConfigured = bool.fromEnvironment('FIREBASE');
SupabaseClient? db;
Future<void> initialize() async {
  if (url.startsWith('https://') && key.isNotEmpty) {
    await Supabase.initialize(url: url, anonKey: key);
    db = Supabase.instance.client;
  }
}

Future<void> saveProfile(String name) async {
  final client = db!;
  final id = client.auth.currentUser!.id;
  await client.from('profiles').upsert({'id': id, 'name': name});
  await client.auth.updateUser(UserAttributes(data: {'name': name}));
}

const origin = String.fromEnvironment('MARKET_ORIGIN');
bool get configured =>
    origin.startsWith('https://') && db?.auth.currentSession != null;
Future<dynamic> requestApi(String path, [Map? body]) async {
  final session = db?.auth.currentSession;
  if (!configured || session == null) throw StateError('Backend unavailable');
  final req = http.Request(
    body == null ? 'GET' : 'POST',
    Uri.parse('$origin$path'),
  )..followRedirects = false;
  req.headers.addAll({
    'Authorization': 'Bearer ${session.accessToken}',
    'Content-Type': 'application/json',
  });
  if (body != null) req.body = jsonEncode(body);
  final res = await http.Response.fromStream(
    await req.send().timeout(const Duration(seconds: 15)),
  ).timeout(const Duration(seconds: 20));
  if (res.statusCode != 200 || db?.auth.currentUser?.id != session.user.id)
    throw StateError('Service unavailable');
  return jsonDecode(res.body);
}

StreamSubscription<String>? rotation;
StreamSubscription<RemoteMessage>? foreground;
Future<void> notifications(
  bool enabled, {
  void Function(String)? onAlert,
}) async {
  if (!pushConfigured || enabled && !configured)
    throw StateError('Sign in and configure notifications');
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  final service = FirebaseMessaging.instance;
  await rotation?.cancel();
  await foreground?.cancel();
  Future<void> register(String token) async {
    await requestApi('/device', {'token': token, 'remove': !enabled});
  }

  if (enabled) {
    final status = await service.requestPermission();
    if (status.authorizationStatus != AuthorizationStatus.authorized)
      throw StateError('Permission denied');
    await service.setAutoInitEnabled(true);
    final token = await service.getToken();
    if (token == null) throw StateError('Token unavailable');
    await register(token);
    rotation = service.onTokenRefresh.listen((v) async {
      try {
        await register(v);
      } catch (_) {
        onAlert?.call('Re-enable notifications to register this device.');
      }
    });
    foreground = FirebaseMessaging.onMessage.listen(
      (m) => onAlert?.call(m.notification?.body ?? 'Market alert'),
    );
  } else {
    try {
      final token = await service.getToken();
      if (token != null && configured) await register(token);
    } finally {
      await service.setAutoInitEnabled(false);
      await service.deleteToken();
    }
  }
}
