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

Future<void> notifications(bool enabled) async {
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  final service = FirebaseMessaging.instance;
  if (enabled) {
    final status = await service.requestPermission();
    if (status.authorizationStatus != AuthorizationStatus.authorized)
      throw StateError('Permission denied');
    await service.setAutoInitEnabled(true);
    await service.subscribeToTopic('market_updates');
  } else {
    await service.unsubscribeFromTopic('market_updates');
    await service.setAutoInitEnabled(false);
    await service.deleteToken();
  }
}
