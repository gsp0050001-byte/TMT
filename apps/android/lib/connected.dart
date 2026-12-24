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
          liveIndex = prefs.getInt('index') ?? 0;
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

  void clearRecording() {
    timer?.cancel();
    recorded = [];
    recordLabel = '';
    recordExpiry = '';
    tick = start = elapsed = session = 0;
    stop = 75;
  }

  Future<void> browseRecords() async {
    if (!configured) {
      note('Sign in to a configured recording service.');
      return;
    }
    final i = first;
    try {
      final sessions = (await requestApi('/sessions') as List)
          .where((e) => e['i'] == i && e['count'] >= 2)
          .toList();
      if (sessions.isEmpty) {
        note('No recorded sessions with two or more observations.');
        return;
      }
      options(
        'Recorded • ${symbols[i]}',
        [
          for (final r in sessions)
            "${r['day']} • ${r['expiry']} • ${r['count']} frames",
        ],
        -1,
        (j) async {
          try {
            final r = sessions[j];
            final data = await requestApi(
              "/history?i=$i&day=${r['day']}&expiry=${r['expiry']}",
            );
            final loaded = [for (final m in data) decodeFrame(m)];
            if (loaded.length < 2) return;
            update(() {
              clearRecording();
              replay = true;
              replayIndex = i;
              recorded = loaded;
              recordLabel = r['day'];
              recordExpiry = r['expiry'];
              stop = recorded.length - 1;
            });
          } catch (_) {
            note('Could not load recording.');
          }
        },
      );
    } catch (_) {
      note('Recording service unavailable.');
    }
  }
}
