import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services.dart';
import 'market.dart';

const blue = Color(0xff245cef),
    green = Color(0xff069c72),
    red = Color(0xffe3485a);
const tabs = ['Home', 'Chain', 'Replay', 'Alerts', 'Settings'];
const icons = [
  Icons.home_outlined,
  Icons.table_chart_outlined,
  Icons.history,
  Icons.notifications_outlined,
  Icons.settings_outlined,
];
const modes = ['System', 'White', 'Dark'];
const gap = SizedBox(height: 14);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initialize();
  } catch (_) {
    db = null;
  }
  runApp(Cio(await SharedPreferences.getInstance()));
}

class Cio extends StatefulWidget {
  final SharedPreferences prefs;
  const Cio(this.prefs, {super.key});
  @override
  State<Cio> createState() => _CioState();
}

class _CioState extends State<Cio> {
  SharedPreferences get prefs => widget.prefs;
  late int theme = prefs.getInt('theme') ?? 0;
  late bool intro = !(prefs.getBool('ready') ?? false);
  late int index = prefs.getInt('index') ?? 0;
  int tab = 0, step = 0, tick = 0;
  Timer? timer, poll;
  String token = '', quoteStatus = '';
  final quotes = <double>[];
  final messenger = GlobalKey<ScaffoldMessengerState>();
  late List<String> rules = prefs.getStringList('rules') ?? [];
  bool nearby = false, busy = false;
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      access = TextEditingController(),
      threshold = TextEditingController();
  String get user => db?.auth.currentUser?.email ?? '';
  late String displayName =
      db?.auth.currentUser?.userMetadata?['name'] ??
      prefs.getString('name') ??
      'Guest';
  @override
  void dispose() {
    timer?.cancel();
    poll?.cancel();
    for (final c in [email, password, name, access, threshold]) {
      c.dispose();
    }
    super.dispose();
  }

  void notify(String msg) =>
      messenger.currentState?.showSnackBar(SnackBar(content: Text(msg)));
  Future<void> action(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (_) {
      notify('Unable to complete request. Check your details and connection.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void choose(int i) {
    disconnect();
    setState(() {
      index = i;
      tick = 0;
    });
    prefs.setInt('index', i);
  }

  void disconnect() {
    poll?.cancel();
    token = '';
    quotes.clear();
    access.clear();
    quoteStatus = '';
  }

  Future<void> fetch() async {
    final selected = index, session = token;
    try {
      final price = await quote(selected, session);
      if (!mounted || token != session || index != selected) return;
      setState(() {
        quotes.add(price);
        if (quotes.length > 90) quotes.removeAt(0);
        quoteStatus =
            'Upstox • ${TimeOfDay.now().format(messenger.currentContext!)}';
      });
      for (final rule in rules) {
        final parts = rule.split(' ');
        final target = double.parse(parts.last);
        if (parts.first == symbols[index] &&
            price >= target &&
            (quotes.length == 1 || quotes[quotes.length - 2] < target))
          notify('$rule • ₹$price');
      }
    } catch (_) {
      if (mounted && token == session)
        setState(() {
          disconnect();
          quoteStatus = 'Connection failed. Check your access token.';
        });
    }
  }

  ThemeData style(Brightness b) {
    final dark = b == Brightness.dark;
    final colors = ColorScheme.fromSeed(seedColor: blue, brightness: b)
        .copyWith(
          primary: dark ? const Color(0xff91afff) : blue,
          surface: dark ? const Color(0xff18243b) : Colors.white,
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: dark
          ? const Color(0xff0e1627)
          : const Color(0xfff5f7fb),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TMT CIO',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    theme: style(Brightness.light),
    darkTheme: style(Brightness.dark),
    themeMode: ThemeMode.values[theme],
    home: Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: blue,
                  borderRadius: BorderRadius.all(Radius.circular(9)),
                ),
                child: Padding(
                  padding: EdgeInsets.all(5),
                  child: Icon(Icons.signal_cellular_alt, color: Colors.white),
                ),
              ),
              Text('  TMT ', style: TextStyle(fontWeight: FontWeight.w800)),
              Text(
                'CIO',
                style: TextStyle(color: blue, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        actions: const [
          Chip(
            label: Text(
              'Sample data',
              style: TextStyle(color: Color(0xff885208), fontSize: 12),
            ),
            backgroundColor: Color(0xfffff5dc),
            side: BorderSide.none,
          ),
          SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: ListView(
          key: ValueKey((tab, step)),
          padding: const EdgeInsets.all(16),
          children: [
            if (intro)
              ...wizard()
            else ...[
              heading(
                [
                  'Market overview',
                  'Advanced option chain',
                  'Historical replay',
                  'Price alerts',
                  'Settings',
                ][tab],
              ),
              gap,
              if (tab < 3) ...[selector(), gap],
              if (tab == 0) ...[
                for (final i in selected) ...dashboard(i),
                if (index < 3) trading(),
              ],
              if (tab == 1) ...optionChain(),
              if (tab == 2) ...replay(),
              if (tab == 3) ...alerts(),
              if (tab == 4) ...settings(),
            ],
          ],
        ),
      ),
      bottomNavigationBar: intro
          ? null
          : NavigationBar(
              height: 72,
              selectedIndex: tab,
              onDestinationSelected: (i) {
                timer?.cancel();
                setState(() => tab = i);
              },
              destinations: [
                for (int i = 0; i < 5; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: tabs[i]),
              ],
            ),
    ),
  );
  List<int> get selected => index == 3 ? [0, 1, 2] : [index];
  Widget heading(String s) => Text(
    s,
    style: const TextStyle(
      fontSize: 23,
      fontWeight: FontWeight.bold,
      letterSpacing: -.6,
    ),
  );
  Widget label(String s) => Text(
    s,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
  );
  Widget panel(List<Widget> children) => Card(
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 14),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0x258495b2)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget selector() => Wrap(
    spacing: 5,
    children: [
      for (final (i, s) in [...symbols, 'ALL'].indexed)
        ChoiceChip(
          showCheckmark: false,
          labelPadding: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          label: Text(s, style: const TextStyle(fontSize: 12)),
          selected: index == i,
          onSelected: (_) => choose(i),
        ),
    ],
  );
  Widget appearance() => Wrap(
    spacing: 8,
    children: [
      for (final (i, s) in modes.indexed)
        ChoiceChip(
          label: Text(s),
          selected: theme == i,
          onSelected: (_) {
            setState(() => theme = i);
            prefs.setInt('theme', i);
          },
        ),
    ],
  );
  List<Widget> wizard() => [
    const SizedBox(height: 48),
    LinearProgressIndicator(value: (step + 1) / 2),
    gap,
    heading(step == 0 ? 'Welcome to TMT CIO' : 'Choose your market'),
    gap,
    Text(
      step == 0
          ? 'Explore open interest, options and momentum with illustrative market data.'
          : 'Select an index or view all three together. You can change this any time.',
    ),
    gap,
    if (step == 0) ...[label('Appearance'), appearance()] else selector(),
    gap,
    FilledButton(
      onPressed: () {
        if (step == 0) {
          setState(() => step = 1);
        } else {
          prefs.setBool('ready', true);
          setState(() => intro = false);
        }
      },
      child: Text(step == 0 ? 'Continue' : 'Open dashboard'),
    ),
    if (step == 1)
      TextButton(
        onPressed: () => setState(() => step = 0),
        child: const Text('Back'),
      ),
  ];
  Widget metric(String s, String v, [Color? color]) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s),
        Text(
          v,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: color,
            fontSize: 18,
          ),
        ),
      ],
    ),
  );
  List<Widget> dashboard(int i) {
    final rows = chain(i, 12), cio = samples[i].last;
    final call = sum(rows, (r) => r.call),
        put = sum(rows, (r) => r.put),
        dc = sum(rows, (r) => r.dc),
        dp = sum(rows, (r) => r.dp);
    return [
      panel([
        label(symbols[i]),
        gap,
        Row(
          children: [
            SizedBox.square(
              dimension: 106,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CircularProgressIndicator(
                      value: cio / 100,
                      strokeWidth: 10,
                      strokeCap: StrokeCap.round,
                      color: blue,
                      backgroundColor: blue.withAlpha(30),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [heading('$cio%'), const Text('CIO')],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Spot price'),
                  heading('₹${spots[i].toStringAsFixed(2)}'),
                  gap,
                  label('PCR   ${pcr(call, put)}'),
                ],
              ),
            ),
          ],
        ),
        gap,
        const Divider(),
        Row(
          children: [
            metric('Call OI', '$call', red),
            metric('Put OI', '$put', green),
          ],
        ),
        gap,
        label('OI change comparison'),
        gap,
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: [
              Expanded(
                flex: dc,
                child: Container(height: 10, color: red),
              ),
              Expanded(
                flex: dp,
                child: Container(height: 10, color: green),
              ),
            ],
          ),
        ),
        gap,
        Row(
          children: [
            metric('Calls', '+$dc', red),
            metric('Puts', '+$dp', green),
          ],
        ),
      ]),
      panel([
        label('${symbols[i]} • CIO momentum'),
        gap,
        chart(samples[i].map((n) => n.toDouble()).toList()),
        const Text(
          '09:15                      Sample                      15:15',
          style: TextStyle(fontSize: 11),
        ),
      ]),
    ];
  }

  Widget chart(List<double> values) =>
      SizedBox(height: 145, child: CustomPaint(painter: Plot(values.toList())));
  Widget trading() => panel([
    label('Trading chart'),
    gap,
    if (token.isEmpty) ...[
      const Text(
        'Sample spot prices • Connect Upstox in Settings for live quotes.',
      ),
      chart(prices(index)),
    ] else ...[
      const Text('LIVE • Upstox • 15 second refresh'),
      if (quotes.isNotEmpty) ...[heading('₹${quotes.last}'), chart(quotes)],
    ],
    Text(quoteStatus),
  ]);
  List<Widget> optionChain() => [
    SwitchListTile(
      title: const Text('Near the money only'),
      value: nearby,
      onChanged: (v) => setState(() => nearby = v),
    ),
    for (final i in selected)
      panel([
        label('${symbols[i]} • ₹${spots[i]}'),
        const Text('Sample expiry • 21 Mar 2024'),
        gap,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 16,
            horizontalMargin: 2,
            columns: [
              for (final h in [
                'Call OI',
                'Δ OI',
                'CE ₹',
                'Strike',
                'PE ₹',
                'Δ OI',
                'Put OI',
              ])
                DataColumn(label: Text(h)),
            ],
            rows: [
              for (final (n, r) in chain(i, 12).indexed)
                if (!nearby || (n - 5).abs() <= 2)
                  DataRow(
                    color: n == 5
                        ? WidgetStatePropertyAll(blue.withAlpha(30))
                        : null,
                    cells: [
                      for (final value in [
                        r.call,
                        r.dc,
                        r.ce.toStringAsFixed(2),
                        r.strike,
                        r.pe.toStringAsFixed(2),
                        r.dp,
                        r.put,
                      ])
                        DataCell(Text('$value')),
                    ],
                  ),
            ],
          ),
        ),
      ]),
  ];
  List<Widget> replay() => [
    label(
      '14 Mar 2024 • ${(9 + tick ~/ 2).toString().padLeft(2, '0')}:${tick.isEven ? '15' : '45'} IST',
    ),
    gap,
    Slider(
      value: tick.toDouble(),
      max: 12,
      divisions: 12,
      onChanged: (v) => setState(() => tick = v.round()),
    ),
    FilledButton.icon(
      onPressed: () {
        if (timer?.isActive == true) {
          setState(() => timer!.cancel());
          return;
        }
        setState(() {
          if (tick == 12) tick = 0;
          timer = Timer.periodic(
            const Duration(seconds: 1),
            (t) => setState(() {
              tick = min(12, tick + 1);
              if (tick == 12) t.cancel();
            }),
          );
        });
      },
      icon: Icon(timer?.isActive == true ? Icons.pause : Icons.play_arrow),
      label: Text(timer?.isActive == true ? 'Pause' : 'Play'),
    ),
    gap,
    for (final i in selected)
      panel([
        label('${symbols[i]} • CIO ${samples[i][tick]}%'),
        heading('₹${prices(i)[tick].toStringAsFixed(2)}'),
        chart(prices(i).take(tick + 1).toList()),
      ]),
  ];
  List<Widget> alerts() => [
    panel([
      label('Spot price at or above'),
      gap,
      selector(),
      gap,
      TextField(
        controller: threshold,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Price in ₹'),
      ),
      gap,
      FilledButton(
        onPressed: () {
          final v = double.tryParse(threshold.text);
          if (v == null || !v.isFinite || v <= 0) {
            notify('Enter a positive price.');
            return;
          }
          setState(() {
            for (final i in selected) {
              final rule = '${symbols[i]} ≥ $v';
              if (!rules.contains(rule)) rules.add(rule);
            }
          });
          prefs.setStringList('rules', rules);
          threshold.clear();
        },
        child: const Text('Create alert'),
      ),
      const Text(
        'Checked in the foreground for the connected Upstox index. Switching indices disconnects the feed.',
      ),
    ]),
    for (final r in rules)
      ListTile(
        title: Text(r),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: () {
            setState(() => rules.remove(r));
            prefs.setStringList('rules', rules);
          },
        ),
      ),
    SwitchListTile(
      title: const Text('Market push notifications'),
      subtitle: Text(
        pushConfigured
            ? 'General Firebase updates'
            : 'Firebase configuration required',
      ),
      value: prefs.getBool('push') ?? false,
      onChanged: !pushConfigured || busy
          ? null
          : (v) => action(() async {
              await notifications(v);
              await prefs.setBool('push', v);
            }),
    ),
  ];
  Future<void> auth(bool signup) => action(() async {
    final credentials = db!.auth;
    if (signup) {
      await credentials.signUp(
        email: email.text.trim(),
        password: password.text,
      );
      if (credentials.currentUser == null)
        notify('Check your email to confirm your account.');
    } else {
      await credentials.signInWithPassword(
        email: email.text.trim(),
        password: password.text,
      );
    }
    password.clear();
    name.clear();
    displayName = credentials.currentUser?.userMetadata?['name'] ?? 'Member';
  });
  List<Widget> settings() => [
    panel([label('Appearance'), appearance()]),
    panel([
      label('User profile'),
      gap,
      Text('$displayName  $user'),
      gap,
      TextField(
        controller: name,
        decoration: const InputDecoration(labelText: 'Display name'),
      ),
      gap,
      OutlinedButton(
        onPressed: busy
            ? null
            : () => action(() async {
                final v = name.text.trim();
                if (v.isEmpty) return;
                if (user.isNotEmpty) {
                  await saveProfile(v);
                } else {
                  await prefs.setString('name', v);
                }
                displayName = v;
                name.clear();
              }),
        child: const Text('Save profile'),
      ),
      if (user.isEmpty) ...[
        gap,
        label('Account'),
        gap,
        if (db == null)
          const Text('Guest mode • Supabase configuration required to sign in.')
        else ...[
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          gap,
          TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          gap,
        ],
        FilledButton(
          onPressed: db == null || busy ? null : () => auth(false),
          child: const Text('Login'),
        ),
        TextButton(
          onPressed: db == null || busy ? null : () => auth(true),
          child: const Text('Sign up'),
        ),
      ] else
        TextButton(
          onPressed: () => action(() async {
            disconnect();
            await db!.auth.signOut();
            displayName = prefs.getString('name') ?? 'Guest';
            name.clear();
          }),
          child: const Text('Log out'),
        ),
    ]),
    panel([
      label('Upstox • read-only quotes'),
      gap,
      if (index == 3)
        const Text('Select one index on Home to connect.')
      else if (token.isEmpty) ...[
        Text(
          'Connect ${symbols[index]} using a temporary access token. Kept in memory only. Only the trading chart and foreground alerts use this feed.',
        ),
        gap,
        TextField(
          controller: access,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Upstox access token'),
        ),
        gap,
        FilledButton(
          onPressed: () {
            if (access.text.trim().isEmpty) return;
            setState(() {
              token = access.text.trim();
              access.clear();
              quoteStatus = 'Connecting…';
            });
            fetch();
            poll = Timer.periodic(const Duration(seconds: 15), (_) => fetch());
          },
          child: const Text('Connect'),
        ),
      ] else
        OutlinedButton(
          onPressed: () => setState(disconnect),
          child: const Text('Disconnect'),
        ),
      Text(quoteStatus),
    ]),
  ];
}

class Plot extends CustomPainter {
  final List<double> values;
  Plot(this.values);
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final low = values.reduce(min), high = values.reduce(max);
    final path = Path();
    for (int j = 0; j < 5; j++) {
      final y = size.height * j / 4;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = const Color(0x298495b2),
      );
    }
    Offset end = Offset.zero;
    for (final (i, v) in values.indexed) {
      end = Offset(
        size.width * i / max(1, values.length - 1),
        high == low
            ? size.height / 2
            : 8 + (size.height - 16) * (high - v) / (high - low),
      );
      if (i == 0) {
        path.moveTo(end.dx, end.dy);
      } else {
        path.lineTo(end.dx, end.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeJoin = StrokeJoin.round
        ..color = blue,
    );
    canvas.drawCircle(end, 4, Paint()..color = blue);
    path
      ..lineTo(end.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [blue.withAlpha(60), blue.withAlpha(0)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(Plot oldDelegate) => true;
}
