part of 'main.dart';

extension Connected on _CioState {
  Future<void> enterSession(String? uid) async {
    if (uid == owner) return;
    owner = uid;
    update(() {
      disconnect();
      clearRecording();
      admin = false;
      rules =
          prefs.getStringList(uid == null ? 'alerts2' : 'alerts-$uid') ?? [];
      history =
          prefs.getStringList(uid == null ? 'history' : 'events-$uid') ?? [];
    });
    if (uid == null) return;
    try {
      final row = await db!
          .from('preferences')
          .select('settings')
          .eq('id', uid)
          .maybeSingle();
      if (row != null && owner == uid) {
        final values = row['settings'];
        for (final entry in {
          'theme': 2,
          'speed': 5,
          'chart': 1,
          'index': 3,
          'expiry': 1,
        }.entries) {
          final n = values[entry.key];
          if (n is int && n >= 0 && n <= entry.value)
            prefs.setInt(entry.key, n);
        }
        if (values['full'] is bool) prefs.setBool('full', values['full']);
        update(() {
          theme = prefs.getInt('theme') ?? 1;
          speed = prefs.getInt('speed') ?? 0;
          chartType = prefs.getInt('chart') ?? 0;
          full = prefs.getBool('full') ?? false;
          liveIndex = marketIndex(prefs.getInt('index'));
          liveExp = prefs.getInt('expiry') ?? 0;
        });
      }
    } catch (_) {
      note('Preferences are stored locally until sync succeeds.');
    }
    if (configured && owner == uid) {
      await serviceStatus();
      await syncAlerts();
      if (pushConfigured && prefs.getBool('push') == true && owner == uid)
        await togglePush(true);
    }
  }

  void persist() {
    final uid = owner;
    if (uid == null) return;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 400), () async {
      if (uid != owner) return;
      try {
        await db!.from('preferences').upsert({
          'id': uid,
          'settings': {
            for (final k in [
              'theme',
              'full',
              'speed',
              'chart',
              'index',
              'expiry',
            ])
              if (prefs.containsKey(k)) k: prefs.get(k),
          },
        });
      } catch (_) {
        note('Preference sync unavailable');
      }
    });
  }

  Future<void> serviceStatus() async {
    if (!configured) return;
    try {
      final data = await requestApi('/status');
      update(() {
        admin = data['admin'] == true;
        brokerStatus = data['state'];
      });
    } catch (_) {
      update(() {
        admin = false;
        brokerStatus = 'Access unavailable';
      });
    }
  }

  Future<void> authorize() async {
    try {
      final data = await requestApi('/admin/login', {});
      final uri = Uri.parse(data['url']);
      if (uri.origin != 'https://api.upstox.com' ||
          uri.path != '/v2/login/authorization/dialog' ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication))
        throw StateError('Invalid URL');
    } catch (_) {
      note('Check administrator access and server OAuth configuration.');
    }
  }

  Future<void> syncAlerts({bool write = false}) async {
    if (!configured) return;
    final id = ++syncId;
    try {
      final response = await requestApi(
        '/alerts',
        write
            ? {
                'rules': [
                  for (final s in rules)
                    {...jsonDecode(s) as Map, 'rank': liveExp, 'full': full},
                ],
              }
            : null,
      );
      if (id != syncId) return;
      update(() {
        rules = [for (final r in response['rules']) jsonEncode(r)];
        history = [
          for (final e in response['events'])
            "${e['body']}\n${receipt(e['ts']).toString().substring(0, 19)} IST",
        ];
      });
      prefs.setStringList('alerts-$owner', rules);
      prefs.setStringList('events-$owner', history);
    } catch (_) {
      if (write) note('Rule saved locally. Server sync failed.');
    }
  }
}
