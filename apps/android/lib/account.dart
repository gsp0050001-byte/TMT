part of 'main.dart';

extension Account on _CioState {
  Widget avatar() => IconButton(
    tooltip: 'Profile',
    onPressed: profile,
    icon: guest.avatar(p, 16),
  );
  void profile() => sheet(
    'Edit Profile',
    (_) => GuestEditor(guest, prefs, (value) => update(() => guest = value)),
  );
  void aboutTmt() {
    String? failed;
    sheet(
      'About TMT CIO',
      (refreshSheet) => Builder(
        builder: (aboutContext) {
          Widget link(IconData icon, String label, String address) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: p.blue),
            title: Text(label),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () async {
              bool opened;
              try {
                opened = await launchUrl(
                  Uri.parse(address),
                  mode: LaunchMode.externalApplication,
                );
              } catch (_) {
                opened = false;
              }
              if (aboutContext.mounted)
                refreshSheet(() => failed = opened ? null : address);
            },
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              text(
                'TMT CIO – Market Intelligence',
                16,
                p.blue,
                FontWeight.w700,
              ),
              gap,
              const Text(
                'TMT CIO is a market intelligence platform by The Marathi Trader, designed to help traders understand market sentiment through data-driven insights and Open Interest (OI) analysis.',
              ),
              gap,
              text('Developed by The Marathi Trader', 14, p.ink),
              small,
              text(
                'Trade with Data. Follow Rules. Stay Disciplined.',
                13,
                p.green,
              ),
              gap,
              text(
                'Trading involves market risk. TMT CIO provides analytical insights and does not guarantee profits or trading accuracy.',
                13,
                p.sub,
                FontWeight.w400,
              ),
              const Divider(),
              link(
                Icons.language,
                'www.themarathitrader.com',
                'https://www.themarathitrader.com',
              ),
              link(
                Icons.play_circle_outline,
                'YouTube',
                'https://youtube.com/@the_marathi_trader-hz9mq?si=efYIiGJ8m5F8U_Io',
              ),
              link(
                Icons.camera_alt_outlined,
                'Instagram',
                'https://www.instagram.com/themarathitrader_official?hvrq=MWhid2JrcWdxaDU4bg==',
              ),
              link(
                Icons.telegram,
                'Telegram',
                'https://t.me/the_marathi_trader',
              ),
              if (failed != null)
                SelectableText(
                  'Could not open link. Copy it into your browser.\n$failed',
                ),
              TextButton(
                onPressed: () => Navigator.pop(aboutContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void policy(bool privacy) => sheet(
    privacy ? 'Privacy policy' : 'Terms & conditions',
    (_) => text(
      privacy
          ? 'Your display name and photo stay on this device. Your authenticated market server manages Upstox credentials and stores recordings, alert rules and history. Account preferences sync to Supabase. Opting into Firebase sends a device registration token to Google.'
          : 'This preview is for information and testing. Sample prices and illustrative Greeks are simulated. Verify all market data with your broker before making decisions. No orders are placed.',
      14,
      p.sub,
      FontWeight.w500,
    ),
  );
  Future<void> togglePush(bool v) async {
    try {
      await notifications(
        v,
        onAlert: (s) {
          note(s);
          syncAlerts();
        },
      );
      await prefs.setBool('push', v);
      update(() {});
      note(v ? 'Market updates enabled' : 'Notifications off');
    } catch (_) {
      note('Check notification permission and Firebase configuration.');
    }
  }

  Widget pushTile() => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('Market notifications'),
    subtitle: Text(
      pushConfigured ? 'Firebase market updates' : 'Firebase not configured',
    ),
    value: prefs.getBool('push') ?? false,
    onChanged: pushConfigured ? togglePush : null,
  );

  void access() async {
    if (feed is! DeviceFeed) await serviceStatus();
    var host = Cio.marketUrl;

    if (!mounted) return;
    sheet(
      'Upstox market data',
      (set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(
            feed is DeviceFeed
                ? brokerStatus
                : !configured
                ? origin.isEmpty
                      ? 'Connect to TMT CIO. Spot updates every second and option chains every 15 seconds.'
                      : 'Market access unavailable.'
                : 'Service • $brokerStatus',
            14,
            p.sub,
          ),
          gap,
          if (feed == null) ...[
            FilledButton(
              onPressed: () {
                final device = DeviceFeed.parse(host)!;
                nav.currentState!.pop();
                connect(device);
                go(0);
              },
              child: const Text('Connect live feed'),
            ),
          ],
          if (configured || feed != null)
            FilledButton(
              onPressed: () {
                nav.currentState!.pop();
                if (feed != null) {
                  update(disconnect);
                } else {
                  connect();
                }
              },
              child: Text(
                feed == null
                    ? 'Connect with server session'
                    : 'Stop receiving quotes',
              ),
            ),
          if (admin) ...[
            const Divider(),
            text('Administrator • Upstox', 16),
            gap,
            text(
              'Authorize the server in your browser. Broker secrets never enter this app.',
              12,
              p.sub,
            ),
            OutlinedButton(
              onPressed: authorize,
              child: const Text('Authorize or renew Upstox'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  await requestApi('/admin/disconnect', {});
                  update(disconnect);
                  nav.currentState!.pop();
                } catch (_) {
                  note('Server disconnect failed');
                }
              },
              child: const Text('Disconnect server feed'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> settings() {
    Widget tile(
      IconData icon,
      String title,
      String value,
      VoidCallback onTap,
    ) => ListTile(
      leading: Icon(icon, size: 20),
      title: Text(title),
      subtitle: value.isEmpty ? null : Text(value),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: onTap,
    );
    Widget pref(
      IconData icon,
      String title,
      String key,
      List<String> labels,
      int current,
      ValueChanged<int> set,
    ) => tile(
      icon,
      title,
      labels[current],
      () => options(title, labels, current, (v) {
        prefs.setInt(key, v);
        persist();
        update(() => set(v));
      }),
    );
    return [
      panel([
        Row(
          children: [
            guest.avatar(p, 30),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guest.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  small,
                  Row(
                    children: [
                      Icon(
                        Icons.phone_android_rounded,
                        size: 14,
                        color: p.green,
                      ),
                      space,
                      text('Local Profile', 12, p.sub),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        gap,
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: profile,
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Edit Profile'),
          ),
        ),
      ]),
      panel([text('Appearance', 14), gap, segments(modes, theme, setTheme)]),
      panel([
        text('Workspace', 12, p.sub),
        tile(
          Icons.tune,
          'Default index',
          symbols[marketIndex(prefs.getInt('index'))],
          () {
            options(
              'Default index',
              [for (final id in marketTabs) symbols[id]],
              marketTabs.indexOf(marketIndex(prefs.getInt('index'))),
              (choice) {
                final id = marketTabs[choice];
                prefs.setInt('index', id);
                persist();
                update(() => pickIndex(id));
              },
            );
          },
        ),
        pref(
          Icons.calendar_today_outlined,
          'Default expiry',
          'expiry',
          ['Nearest', 'Next'],
          prefs.getInt('expiry') ?? 0,
          changeExp,
        ),
        pref(
          Icons.show_chart,
          'Chart style',
          'chart',
          ['Line', 'Candles'],
          chartType,
          (i) => chartType = i,
        ),
        tile(Icons.history, 'Replay speed', '${speeds[speed]}×', speedPicker),
      ]),
      panel([pushTile()]),
      panel([
        tile(Icons.lock_outline, 'Privacy policy', '', () => policy(true)),
        tile(
          Icons.article_outlined,
          'Terms & conditions',
          '',
          () => policy(false),
        ),
        tile(Icons.info_outline, 'About TMT CIO', 'Version 1.2.17', aboutTmt),
        tile(Icons.restart_alt, 'Restart introduction', '', () {
          prefs.setBool('ready', false);
          update(() {
            intro = true;
            tab = 0;
          });
        }),
      ]),
    ];
  }
}

class Guest {
  static const fallback = 'Guest User';
  final String name;
  final Uint8List? photo;
  Guest(String display, this.photo)
    : name = display.trim().isEmpty ? fallback : display.trim();
  factory Guest.load(SharedPreferences prefs) {
    final saved = prefs.getString('localGuest');
    if (saved != null) {
      try {
        final data = jsonDecode(saved) as Map;
        return Guest(
          data['name'],
          data['photo'] == null ? null : base64Decode(data['photo']),
        );
      } on Exception {
        return Guest(fallback, null);
      }
    }
    final old = prefs.getString('name');
    return Guest(old == null || old == 'Guest' ? fallback : old, null);
  }
  Future<bool> save(SharedPreferences prefs) => prefs.setString(
    'localGuest',
    jsonEncode({
      'name': name,
      if (photo != null) 'photo': base64Encode(photo!),
    }),
  );

  Widget avatar(InkSet p, double radius) {
    final fallbackIcon = name == fallback
        ? Icon(Icons.person_rounded, size: radius * 1.4, color: Colors.white)
        : Text(
            name.characters.first.toUpperCase(),
            style: TextStyle(
              color: Colors.white,
              fontSize: radius,
              fontWeight: FontWeight.w700,
            ),
          );
    return Semantics(
      label: name,
      image: true,
      child: Container(
        height: radius * 2,
        width: radius * 2,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [p.green, const Color(0xff123451)],
          ),
        ),
        child: photo == null
            ? Center(child: fallbackIcon)
            : Image.memory(
                photo!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(child: fallbackIcon),
              ),
      ),
    );
  }
}

class GuestEditor extends StatefulWidget {
  final Guest guest;
  final SharedPreferences prefs;
  final ValueChanged<Guest> saved;
  const GuestEditor(this.guest, this.prefs, this.saved, {super.key});
  @override
  State<GuestEditor> createState() => _GuestEditorState();
}

class _GuestEditorState extends State<GuestEditor> {
  late String name = widget.guest.name;
  late Uint8List? photo = widget.guest.photo;
  bool busy = false;
  String? error;
  Future<void> action(bool pick) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (pick) {
        final bytes = await const MethodChannel(
          'com.tmtcio.app/profile',
        ).invokeMethod<Uint8List>('pickPhoto');
        if (bytes != null && mounted) photo = bytes;
      } else {
        final value = Guest(name, photo);
        if (!await value.save(widget.prefs)) throw Exception();
        widget.saved(value);
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {
      error = pick
          ? 'Could not open this photo. Try another image.'
          : 'Could not save profile. Try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(child: Guest(name, photo).avatar(colors(context), 44)),
      small,
      TextButton.icon(
        onPressed: busy ? null : () => action(true),
        icon: const Icon(Icons.photo_library_outlined),
        label: Text(photo == null ? 'Choose from gallery' : 'Change photo'),
      ),
      if (photo != null)
        TextButton(
          onPressed: busy ? null : () => setState(() => photo = null),
          child: const Text('Remove photo'),
        ),
      gap,
      TextFormField(
        initialValue: widget.guest.name,
        enabled: !busy,
        maxLength: 40,
        decoration: const InputDecoration(
          labelText: 'Display name',
          hintText: Guest.fallback,
        ),
        onChanged: (v) => setState(() => name = v),
      ),
      if (error != null)
        Text(error!, style: TextStyle(color: colors(context).red)),
      gap,
      FilledButton(
        onPressed: busy ? null : () => action(false),
        child: const Text('Save profile'),
      ),
    ],
  );
}
