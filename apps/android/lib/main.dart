import 'realtime.dart';
import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'services.dart';
import 'market.dart';
import 'design.dart';
import 'chart.dart';
import 'chain.dart';
import 'welcome.dart';
import 'package:url_launcher/url_launcher.dart';
part 'connected.dart';
part 'account.dart';
part 'alerts.dart';

const tabs = ['Home', 'Chain', 'Replay', 'Alerts', 'Settings'];
const icons = [
  Icons.space_dashboard_outlined,
  Icons.table_chart_outlined,
  Icons.history,
  Icons.notifications_none,
  Icons.settings_outlined,
];
const modes = ['System', 'White', 'Dark'];
const speeds = [1, 2, 5, 10, 30, 60];
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
  late int theme = prefs.getInt('theme') ?? 1;
  late bool intro = !(prefs.getBool('ready') ?? false);
  late int liveIndex = prefs.getInt('index') ?? 0, replayIndex = liveIndex;
  late int liveExp = prefs.getInt('expiry') ?? 0, replayExp = liveExp;
  late bool full = prefs.getBool('full') ?? false;
  late int speed = prefs.getInt('speed') ?? 0,
      chartType = prefs.getInt('chart') ?? 0;
  bool splash = true;
  late Guest guest = Guest.load(prefs);
  int tab = 0,
      day = 14,
      tick = 0,
      start = 0,
      stop = 75,
      session = 0,
      alertTab = 0;
  bool replay = false, loading = false;
  int get index => replay ? replayIndex : liveIndex;
  int get exp => replay ? replayExp : liveExp;
  int get first => index == 3 ? 0 : index;
  Timer? timer, poll;
  Object? feed;
  String? owner;
  bool admin = false;
  String brokerStatus = 'Offline', recordLabel = '', recordExpiry = '';
  Timer? debounce;
  List<Frame> recorded = [];
  int syncId = 0;
  bool get viewing => replay && recorded.isNotEmpty;

  final live = <int, List<Frame>>{},
      contracts = <int, List<String>>{},
      quotes = <int, List<Point>>{};
  final nav = GlobalKey<NavigatorState>();
  final msg = GlobalKey<ScaffoldMessengerState>();
  late InkSet p;
  late BuildContext screen;
  StreamSubscription<AuthState>? authSub;
  late List<String> rules =
      prefs.getStringList('alerts2') ??
      [
        for (final s in prefs.getStringList('rules') ?? [])
          jsonEncode({
            'i': symbols.indexOf(s.split(' ').first),
            'type': 0,
            'above': true,
            'value': double.parse(s.split(' ').last),
            'on': true,
          }),
      ];
  late List<String> history = prefs.getStringList('history') ?? [];
  final previous = <String, double>{};
  @override
  void initState() {
    super.initState();
    authSub = db?.auth.onAuthStateChange.listen((event) {
      if (!mounted) return;
      unawaited(enterSession(event.session?.user.id));
    });
  }

  @override
  void dispose() {
    disconnect();
    debounce?.cancel();
    authSub?.cancel();
    timer?.cancel();
    poll?.cancel();
    chartRevision.dispose();
    super.dispose();
  }

  void update(VoidCallback f) {
    if (mounted) {
      setState(f);
      chartRevision.value++;
    }
  }

  void note(String s) =>
      msg.currentState?.showSnackBar(SnackBar(content: Text(s)));
  void setTheme(int i) {
    update(() => theme = i);
    prefs.setInt('theme', i);
    persist();
  }

  void go(int i) {
    if (i == 3) syncAlerts();
    if (i == 4) serviceStatus();
    update(() {
      tab = i;
      if (i == 2) replay = true;
    });
  }

  final cioSession = CioSession();
  void disconnect() {
    chartHistory.clear();
    cioSession.clear();
    request++;
    liveExp = min(1, liveExp);
    poll?.cancel();
    subscription?.cancel();
    if (feed is DeviceFeed) (feed as DeviceFeed).close();
    feed = null;
    contracts.clear();
    live.clear();
    quotes.clear();
    previous.clear();
    loading = false;
  }

  StreamSubscription<Map>? subscription;
  int retrySeconds = 1;
  void listenDevice(DeviceFeed device) {
    final id = ++request;
    poll?.cancel();
    subscription?.cancel();
    device.close();
    void failed([Object? error]) {
      if (!mounted || request != id) return;
      request++;
      update(() {
        loading = false;
        live.clear();
        quotes.clear();
        contracts.clear();
        brokerStatus = error is AccessDenied ? 'Access denied' : 'Reconnecting';
      });
      if (error is AccessDenied) {
        note('Device access denied. Check your Upstox device code.');
        return;
      }
      poll = Timer(Duration(seconds: retrySeconds), () => listenDevice(device));
      retrySeconds = min(30, retrySeconds * 2);
    }

    subscription = device
        .updates(liveExp)
        .listen(
          (data) {
            if (!mounted || request != id) return;
            try {
              brokerStatus = data['state'] as String;
              for (int i = 0; i < 3; i++) {
                final item = data['items'][i] as Map;
                final price = item['price'];
                final dates = List<String>.from(item['dates']);
                if (contracts[i]?.join(',') != dates.join(',')) {
                  live.remove(i);
                  chartHistory.remove((i, true));
                }
                contracts[i] = dates;
                if (price == null) {
                  live.remove(i);
                  quotes.remove(i);
                  continue;
                }
                final spot = (price['spot'] as num).toDouble();
                final date = receipt(price['ts']);
                if (!spot.isFinite ||
                    spot <= 0 ||
                    ist().difference(date).inSeconds.abs() > 45) {
                  live.remove(i);
                  quotes.remove(i);
                  brokerStatus = 'Stale';
                  continue;
                }
                remember(i, false, date, spot);
                final series = quotes[i] ??= [];
                if (series.isEmpty || date.isAfter(series.last.date))
                  series.add((date: date, v: spot));
                if (series.length > 1500) series.removeAt(0);
                if (item.containsKey('frame')) {
                  final raw = item['frame'];
                  if (raw == null) {
                    live.remove(i);
                    continue;
                  }
                  if (raw['i'] != i ||
                      dates.isEmpty ||
                      raw['expiry'] != dates[min(liveExp, dates.length - 1)])
                    throw const FormatException();
                  final frame = decodeFrame(raw);
                  remember(i, true, frame.stamp, frame.score);
                  cioSession.add(i, frame, raw["expiry"]);
                  final history = live[i] ??= [];
                  if (history.isEmpty ||
                      frame.stamp.isAfter(history.last.stamp))
                    history.add(frame);
                  if (history.length > 300) history.removeAt(0);
                }
                if (live[i] != null &&
                    ist().difference(live[i]!.last.stamp).inSeconds.abs() > 45)
                  live.remove(i);
              }
              retrySeconds = 1;
              update(() => loading = false);
            } catch (e) {
              subscription?.cancel();
              device.close();
              failed(e);
            }
          },
          onError: failed,
          onDone: () => failed(),
          cancelOnError: true,
        );
  }

  void connect([DeviceFeed? device]) {
    update(() {
      disconnect();
      feed = device ?? Object();
      replay = false;
      timer?.cancel();
      retrySeconds = 1;
      loading = true;
    });
    if (device != null) {
      listenDevice(device);
      return;
    }
    refresh();
    poll = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
  }

  int request = 0;
  Future<void> refresh() async {
    final api = feed;
    if (api == null) return;
    final id = ++request;
    try {
      final response = await requestApi('/snapshot?rank=$liveExp');
      if (id != request || api != feed) return;
      brokerStatus = response['state'];
      for (int i = 0; i < 3; i++) {
        final item = response['items'][i];
        contracts[i] = List<String>.from(item['dates']);
        if (item['frame'] != null) {
          final f = decodeFrame(item['frame']);
          cioSession.add(i, f, item['frame']['expiry']);
          final list = live[i] ??= [];
          if (list.isEmpty || list.last.stamp != f.stamp) list.add(f);
          if (list.length > 1500) list.removeAt(0);
          quotes.remove(i);
        } else {
          live.remove(i);
          final price = item['price'];
          if (price == null) {
            quotes.remove(i);
            continue;
          }
          final q = quotes[i] ??= [];
          final ts = receipt(price['ts']);
          if (q.isEmpty || q.last.date != ts)
            q.add((date: ts, v: (price['spot'] as num).toDouble()));
          if (q.length > 1500) q.removeAt(0);
        }
      }
    } catch (_) {
      if (id == request) {
        live.clear();
        quotes.clear();
        brokerStatus = 'Unavailable';
      }
    }
    if (id == request) update(() => loading = false);
  }

  bool get sampleMode => replay ? !viewing : feed == null;
  final cache = <(int, int, int, int), Frame>{};
  Frame fixture(int i, int k) => cache.putIfAbsent((
    i,
    k,
    exp,
    dayForData,
  ), () => sample(i, k, exp, dayForData));
  List<Frame> frames(int i) => viewing
      ? recorded.sublist(0, tick + 1)
      : sampleMode
      ? [
          for (int k = replay ? start : 0; k <= (replay ? tick : 75); k++)
            fixture(i, k),
        ]
      : live[i] ?? [];
  int get dayForData => replay ? day : 14;
  List<String> datesFor(int i) =>
      sampleMode ? expiries(i) : (contracts[i] ?? []);
  String expiry(int i) {
    if (viewing) return recordExpiry;
    final list = datesFor(i);
    return list.isEmpty ? 'Unavailable' : list[min(exp, list.length - 1)];
  }

  void changeExp(int v) {
    update(() {
      if (replay) {
        replayExp = v;
      } else {
        liveExp = v;
        chartHistory.clear();
        cioSession.clear();
        previous.clear();
        live.clear();
        if (feed != null) {
          loading = true;
          if (feed is DeviceFeed) {
            listenDevice(feed as DeviceFeed);
          } else {
            refresh();
          }
        }
      }
    });
  }

  Future<void> sheet(String title, Widget Function(StateSetter) builder) =>
      showModalBottomSheet(
        context: screen,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: StatefulBuilder(
              builder: (_, set) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [text(title, 18), gap, builder(set)],
              ),
            ),
          ),
        ),
      );
  void options(
    String title,
    List<String> labels,
    int active,
    ValueChanged<int> set,
  ) {
    sheet(
      title,
      (_) => Column(
        children: [
          for (final (i, s) in labels.indexed)
            ListTile(
              title: Text(s),
              trailing: i == active
                  ? Icon(Icons.check_circle, color: p.green)
                  : null,
              onTap: () {
                nav.currentState!.pop();
                set(i);
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TMT CIO',
    debugShowCheckedModeBanner: false,
    navigatorKey: nav,
    scaffoldMessengerKey: msg,
    theme: style(false),
    darkTheme: style(true),
    themeMode: ThemeMode.values[theme],
    home: Builder(
      builder: (ctx) {
        screen = ctx;
        p = colors(ctx);
        return Scaffold(
          body: SafeArea(
            bottom: intro,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: intro
                    ? Welcome(theme, setTheme, () {
                        prefs.setBool('ready', true);
                        update(() {
                          intro = false;
                          splash = true;
                        });
                      }, togglePush)
                    : splash
                    ? TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 1050),
                        onEnd: () => update(() => splash = false),
                        builder: (_, value, child) => Opacity(
                          opacity: min(1.0, value * 2),
                          child: Transform.scale(
                            scale: .84 + .16 * value,
                            child: child,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            logo(84),
                            gap,
                            text('TMT CIO', 26, p.ink),
                            small,
                            text('Market Intelligence', 13, p.green),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          header(),
                          Expanded(
                            child: IndexedStack(
                              index: tab,
                              children: [
                                for (int j = 0; j < 5; j++)
                                  TickerMode(enabled: j == tab, child: page(j)),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          bottomNavigationBar: intro || splash
              ? null
              : Container(
                  decoration: BoxDecoration(
                    color: p.card,
                    border: Border(top: BorderSide(color: p.line)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        for (final (i, s) in tabs.indexed)
                          Expanded(
                            child: Semantics(
                              selected: tab == i,
                              button: true,
                              child: InkWell(
                                onTap: () => go(i),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      width: tab == i ? 32 : 0,
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: p.green,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    small,
                                    Icon(
                                      icons[i],
                                      size: 22,
                                      color: tab == i ? p.green : p.sub,
                                    ),
                                    const SizedBox(height: 3),
                                    fit(
                                      text(s, 11, tab == i ? p.green : p.sub),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
        );
      },
    ),
  );
  Widget header() => Container(
    color: p.card,
    padding: const EdgeInsets.fromLTRB(16, 6, 12, 8),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: fit(brand(p))),
            IconButton(
              tooltip: p.dark ? 'White theme' : 'Dark theme',
              onPressed: () => setTheme(p.dark ? 1 : 2),
              icon: Icon(
                p.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                size: 21,
              ),
            ),
            IconButton(
              tooltip: 'Alerts',
              onPressed: () => go(3),
              icon: const Icon(Icons.notifications_none),
            ),
            avatar(),
          ],
        ),
        if (tab < 3) status(),
      ],
    ),
  );
  Widget status() {
    final stamp = viewing
        ? recorded[tick].stamp
        : sampleMode
        ? sample(first, replay ? tick : 75, exp, dayForData).stamp
        : quotes[first]?.last.date ?? live[first]?.last.stamp;
    final state = viewing
        ? 'Recorded replay'
        : replay
        ? 'Replay • Sample'
        : feed == null
        ? 'Sample • Offline'
        : loading
        ? 'Connecting'
        : stamp == null
        ? brokerStatus == 'authorization required'
              ? 'Reauthorize'
              : feed is DeviceFeed
              ? brokerStatus
              : 'Disconnected'
        : ist().difference(stamp).inSeconds > 45
        ? 'Stale'
        : live[first] != null
        ? feed is DeviceFeed
              ? 'Upstox • Live'
              : 'Upstox • Chain'
        : 'Upstox • Spot only';
    final c = (sampleMode || viewing)
        ? (p.dark ? const Color(0xffffa75f) : amber)
        : state.startsWith('Upstox')
        ? p.green
        : p.red;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: pair(
        Row(
          children: [
            Icon(Icons.circle, size: 8, color: c),
            space,
            text(state, 11, c),
          ],
        ),
        text(
          stamp == null
              ? 'No updates'
              : '${viewing
                    ? recordLabel
                    : sampleMode
                    ? '14 Mar 2024'.replaceFirst('14', '$dayForData')
                    : 'Received'}  ·  ${time(stamp)}:${two(stamp.second)} IST',
          10,
          p.sub,
        ),
      ),
    );
  }

  Widget chainPage() {
    final session = sampleMode || viewing ? CioSession() : cioSession;
    if (sampleMode || viewing) {
      for (int i = 0; i < 3; i++) {
        if (viewing && i != replayIndex) continue;
        for (final frame in frames(i)) {
          session.add(i, frame, expiry(i));
        }
      }
    }
    final now = viewing || sampleMode ? frames(first).last.stamp : ist();
    return CioChain(
      session,
      now,
      viewing
          ? recordExpiry
          : exp == 0
          ? 'Nearest expiry'
          : 'Next expiry',
      sampleMode: sampleMode,
      replay: replay,
    );
  }

  Widget page(int j) {
    if (j == 1) return tab == 1 ? chainPage() : const SizedBox.shrink();
    final data = frames(first);
    final list = <Widget>[
      if (j < 3) ...[
        if (j != 2)
          segments(['Live Market', 'Market Replay'], replay ? 1 : 0, (i) {
            update(() => replay = i == 1);
            if (i == 0)
              timer?.cancel();
            else
              go(2);
          }),
        segments(
          ['ALL', ...symbols.take(3)],
          (index + 1) % 4,
          (i) => update(() {
            if (replay) {
              if (viewing) clearRecording();
              replayIndex = (i + 3) % 4;
            } else {
              liveIndex = (i + 3) % 4;
            }
          }),
          underline: true,
        ),
        if (j == 2) controls(),
        if (index == 3) ...[
          gap,
          for (int i = 0; i < 3; i++) overview(i),
        ] else ...[
          pair(
            text('Expiry', 13, p.sub),
            TextButton.icon(
              onPressed: viewing || datesFor(index).isEmpty
                  ? null
                  : () => options(
                      'Select expiry',
                      datesFor(index),
                      exp,
                      changeExp,
                    ),
              icon: const Icon(Icons.calendar_month_outlined, size: 16),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  text(expiry(index), 13),
                  const Icon(Icons.expand_more, size: 16),
                ],
              ),
            ),
          ),
          if (loading && !sampleMode)
            const Skeleton()
          else if (data.isEmpty) ...[
            panel([
              text('Option data unavailable'),
              small,
              text(
                'Check the server connection and market access in Settings.',
                12,
                p.sub,
              ),
            ]),
            if (!replay && feed != null) ...[
              if (quotes[first] == null)
                OutlinedButton(
                  onPressed: () => openChart(false, chartType, 0, 1),
                  child: const Text('View spot chart'),
                ),
              OutlinedButton(
                onPressed: () => openChart(true, 0, 0, 1),
                child: const Text('View CIO momentum chart'),
              ),
              TextButton(onPressed: retryChart, child: const Text('Retry')),
            ],
            if (!replay && quotes[first] != null)
              panel([
                text('Spot  ₹${fmt(quotes[first]!.last.v, 2)}', 18),
                dashboardChart(quotes[first]!, false),
              ]),
          ] else
            ...dashboard(data),
        ],
      ] else if (j == 3)
        ...alertPage()
      else
        ...settings(),
    ];
    return ListView(
      key: PageStorageKey(j),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
      children: list,
    );
  }

  Widget overview(int i) {
    final d = frames(i);
    if (d.isEmpty)
      return panel([
        text('${symbols[i]} • No chain data'),
        if (!replay && quotes[i] != null) text('₹${fmt(quotes[i]!.last.v, 2)}'),
      ]);
    final f = d.last;
    return InkWell(
      onTap: () => update(() {
        if (replay) {
          replayIndex = i;
        } else {
          liveIndex = i;
        }
      }),
      child: panel([
        Row(
          children: [
            ring(f, 82),
            space,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text(symbols[i]),
                  fit(
                    text(
                      '₹${fmt(replay ? f.spot : quotes[i]?.last.v ?? f.spot, 2)}',
                      19,
                    ),
                  ),
                  text(
                    'PCR  ${f.ratio(full)?.toStringAsFixed(2) ?? '—'}',
                    12,
                    p.blue,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 80,
              height: 44,
              child: Series(
                !replay && quotes[i] != null ? quotes[i]! : points(d),
                spark: true,
              ),
            ),
          ],
        ),
      ]),
    );
  }

  final chartRevision = ValueNotifier<int>(0);
  final chartHistory = <(int, bool), List<Point>>{};
  void remember(int i, bool momentum, DateTime date, double value) {
    final history = chartHistory[(i, momentum)] ??= [];
    if (history.isNotEmpty && !DateUtils.isSameDay(history.last.date, date))
      history.clear();
    if (history.isEmpty || date.isAfter(history.last.date))
      history.add((date: date, v: value));
  }

  void retryChart() {
    if (replay || feed == null) return;
    update(() => loading = true);
    final device = feed;
    if (device is DeviceFeed) {
      listenDevice(device);
    } else {
      refresh();
    }
  }

  ChartData readChart(bool momentum) {
    final current = frames(first);
    final series = !momentum && !replay && quotes[first] != null
        ? quotes[first]!
        : points(current, momentum);
    final archive = chartHistory[(first, momentum)];
    final available =
        series.isNotEmpty &&
        !sampleMode &&
        !viewing &&
        archive != null &&
        archive.isNotEmpty &&
        archive.last.date == series.last.date;
    return (
      data: available ? archive : series,
      symbol: symbols[first],
      expiry: expiry(first),
      source: viewing
          ? 'Recorded replay'
          : replay
          ? 'Replay • Sample'
          : sampleMode
          ? 'Sample • Offline'
          : 'Live Market • Upstox',
      loading: !replay && loading,
      status: brokerStatus == 'connected'
          ? 'Waiting for fresh market observations'
          : brokerStatus,
    );
  }

  void openChart(bool momentum, int mode, int average, int minutes) {
    nav.currentState!.push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: momentum ? '/chart/cio' : '/chart/spot'),
        builder: (_) => TradingChart(
          momentum: momentum,
          mode: mode,
          minutes: minutes,
          average: average,
          changes: chartRevision,
          read: () => readChart(momentum),
          retry: retryChart,
        ),
      ),
    );
  }

  Widget dashboardChart(List<Point> data, bool momentum) => Series(
    data,
    key: ValueKey((momentum, chartType)),
    momentum: momentum,
    initial: momentum ? 0 : chartType,
    open: (mode, average, minutes) =>
        openChart(momentum, mode, average, minutes),
  );

  List<Point> points(List<Frame> d, [bool score = false]) => [
    for (final f in d) (date: f.stamp, v: score ? f.score : f.spot),
  ];
  List<Widget> dashboard(List<Frame> data) {
    final f = data.last;
    final prices = !replay && quotes[first] != null
        ? quotes[first]!
        : points(data);
    final delta = (prices.last.v / prices.first.v - 1) * 100;
    final width = max(1, max(f.dc.abs(), f.dp.abs()));
    Widget oi(bool put) {
      final c = put ? p.green : p.red;
      final n = put ? f.dp : f.dc;
      return Expanded(
        child: panel([
          pair(
            text(put ? 'Put OI' : 'Call OI', 12, p.sub),
            tag(put ? 'PE' : 'CE', c),
          ),
          small,
          fit(text(fmt(f.total(put)), 19)),
          small,
          fit(text('${signed(n)}  Δ OI', 12, c)),
          gap,
          LayoutBuilder(
            builder: (_, box) => Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: p.line,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Positioned(
                  left: box.maxWidth / 2 * (1 + min(n, 0) / width),
                  child: Container(
                    height: 6,
                    width: box.maxWidth * .5 * n.abs() / width,
                    color: c,
                  ),
                ),
                Container(width: 1, height: 12, color: p.sub),
              ],
            ),
          ),
        ], pad: 12),
      );
    }

    return [
      panel([
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text('${symbols[index]}  •  SPOT', 11, p.sub),
                  fit(
                    text(
                      '₹${fmt(prices.last.v, 2)}',
                      25,
                      p.ink,
                      FontWeight.w700,
                    ),
                  ),
                  small,
                  text(
                    '${signed(delta, 2)}%  since start',
                    11,
                    delta >= 0 ? p.green : p.red,
                  ),
                ],
              ),
            ),
            space,
            SizedBox(
              width: 115,
              height: 54,
              child: InkWell(
                onTap: () => openChart(false, chartType, 0, 1),
                child: Series(prices, spark: true),
              ),
            ),
          ],
        ),
        const Divider(),
        Row(
          children: [
            ring(f, min(152.0, MediaQuery.sizeOf(screen).width * .38)),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text('Put / Call Ratio', 12, p.sub),
                  text(
                    f.ratio(full)?.toStringAsFixed(2) ?? '—',
                    24,
                    p.blue,
                    FontWeight.bold,
                  ),
                  InkWell(
                    onTap: () => options(
                      'PCR scope',
                      ['ATM ±5', 'Full chain'],
                      full ? 1 : 0,
                      (i) {
                        update(() => full = i == 1);
                        prefs.setBool('full', full);
                        persist();
                      },
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: tag(full ? 'Full chain' : 'ATM ±5', p.blue),
                    ),
                  ),
                  small,
                  text('ATM strike', 12, p.sub),
                  fit(text('${fmt(f.atm)}  ·  11 strikes', 13)),
                ],
              ),
            ),
          ],
        ),
      ]),
      Row(children: [oi(false), space, oi(true)]),
      panel([
        pair(
          text('Net OI change', 13, p.sub),
          text(signed(f.dp - f.dc), 17, p.mood(f.score)),
        ),
        small,
        text('Put Δ − Call Δ   •   vs previous close', 11, p.sub),
      ], pad: 12),
      if (!replay && feed is DeviceFeed)
        text(
          'OI updated • ${time(f.stamp)}:${two(f.stamp.second)} IST · 15s interval',
          11,
          p.sub,
        ),
      panel([dashboardChart(points(data, true), true)]),
      panel([dashboardChart(prices, false)]),
    ];
  }

  int elapsed = 0;
  void play() {
    timer?.cancel();
    if (tick >= stop) tick = start;
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => update(() {
        elapsed += speeds[speed];
        final interval = viewing && tick < stop
            ? max(
                1,
                recorded[tick + 1].stamp
                    .difference(recorded[tick].stamp)
                    .inSeconds,
              )
            : 300;
        if (elapsed >= interval) {
          tick = min(stop, tick + 1);
          elapsed -= interval;
        }
        if (tick == stop) {
          elapsed = 0;
          timer?.cancel();
        }
      }),
    );
  }

  Widget controls() {
    final playing = timer?.isActive ?? false;
    String stamp(int t) =>
        time(viewing ? recorded[t].stamp : sample(first, t, exp, day).stamp);
    return panel([
      pair(
        tag(viewing ? 'RECORDED' : 'SAMPLE REPLAY', amber),
        TextButton(
          onPressed: viewing
              ? browseRecords
              : () => options(
                  'Historical date • sample coverage',
                  [for (final d in dates) '$d March 2024'],
                  dates.indexOf(day),
                  (i) => update(() {
                    day = dates[i];
                    tick = start;
                  }),
                ),
          child: text(viewing ? recordLabel : '$day Mar 2024'),
        ),
      ),
      if (configured)
        TextButton(
          onPressed: viewing ? () => update(clearRecording) : browseRecords,
          child: Text(
            viewing ? 'Return to sample sessions' : 'Browse recordings',
          ),
        ),
      if (!viewing)
        segments(
          ['Full session', 'Morning', 'Afternoon'],
          session,
          (i) => update(() {
            session = i;
            start = i == 2 ? 33 : 0;
            stop = i == 1 ? 33 : 75;
            tick = start;
            elapsed = 0;
            timer?.cancel();
          }),
        ),
      gap,
      pair(
        text(
          playing
              ? '${time((viewing ? recorded[tick].stamp : fixture(first, tick).stamp).add(Duration(seconds: elapsed)))}:${two(elapsed % 60)} IST'
              : '${stamp(tick)} IST',
          18,
        ),
        text('${tick - start + 1} / ${stop - start + 1} frames', 11, p.sub),
      ),
      Slider(
        value: tick.toDouble(),
        min: start.toDouble(),
        max: stop.toDouble(),
        divisions: stop - start,
        onChanged: (v) => update(() {
          elapsed = 0;
          tick = v.round();
        }),
      ),
      pair(text(stamp(start), 11, p.sub), text(stamp(stop), 11, p.sub)),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Restart',
            icon: const Icon(Icons.replay),
            onPressed: () => update(() {
              elapsed = 0;
              tick = start;
            }),
          ),
          IconButton(
            tooltip: 'Step back',
            onPressed: () => update(() {
              elapsed = 0;
              tick = max(start, tick - 1);
            }),
            icon: const Icon(Icons.skip_previous),
          ),
          IconButton.filled(
            tooltip: playing ? 'Pause' : 'Play',
            onPressed: () => update(() {
              if (playing) {
                timer!.cancel();
              } else {
                play();
              }
            }),
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
          IconButton(
            tooltip: 'Step forward',
            onPressed: () => update(() {
              elapsed = 0;
              tick = min(stop, tick + 1);
            }),
            icon: const Icon(Icons.skip_next),
          ),
          TextButton(
            onPressed: () => speedPicker(),
            child: text('${speeds[speed]}×'),
          ),
        ],
      ),
      text(
        viewing
            ? 'Recorded snapshots • actual receipt intervals'
            : '3 sample sessions  •  5 min per frame',
        11,
        p.sub,
      ),
    ]);
  }

  void speedPicker() =>
      options('Playback speed', [for (final v in speeds) '${v}×'], speed, (i) {
        update(() {
          speed = i;
          if (timer?.isActive == true) play();
        });
        prefs.setInt('speed', i);
        persist();
      });
}
