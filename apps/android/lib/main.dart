import 'trading_day.dart';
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
import 'interest.dart';
import 'welcome.dart';
import 'package:url_launcher/url_launcher.dart';
part 'connected.dart';
part 'account.dart';
part 'alerts.dart';

const marketTabs = [3, 0, 1]; // Preserve persisted ALL and alert identifiers.
int marketIndex(int? id) => marketTabs.contains(id) ? id! : 0;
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
  runApp(Cio(await SharedPreferences.getInstance(), autoConnect: true));
}

class Cio extends StatefulWidget {
  static const marketUrl = 'https://13.53.193.63:8000';
  final bool autoConnect;
  final SharedPreferences prefs;
  final Future<Map> Function(String)? dayLoader;
  const Cio(this.prefs, {super.key, this.autoConnect = false, this.dayLoader});
  @override
  State<Cio> createState() => _CioState();
}

class _CioState extends State<Cio> {
  SharedPreferences get prefs => widget.prefs;
  late int theme = prefs.getInt('theme') ?? 1;
  late bool intro = !(prefs.getBool('ready') ?? false);
  late int liveIndex = marketIndex(prefs.getInt('index'));
  late int liveExp = prefs.getInt('expiry') ?? 0;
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
  int get index => liveIndex;
  int get exp => liveExp;
  int get first => index == 3 ? 0 : index;
  Timer? timer, poll;
  Object? feed;
  String? owner;
  bool admin = false;
  String brokerStatus = 'Offline';
  Timer? debounce, marketClock;
  String clockDay = dayKey(ist());
  bool wasClosed = false;
  void checkClock() {
    final key = dayKey(ist());
    final changed = key != clockDay;
    clockDay = key;
    if (changed) {
      live.clear();
      quotes.clear();
      contracts.clear();
      cioSession.clear();
      chartHistory.clear();
      if (!past) clearRecording();
    }
    final transition = wasClosed != closed;
    wasClosed = closed;
    if ((changed || transition) && !past && !sampleMode) {
      update(() {});
      if (!replay || changed) unawaited(loadDay());
    }
  }

  int syncId = 0;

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
    wasClosed = closed;
    marketClock = Timer.periodic(
      const Duration(seconds: 30),
      (_) => checkClock(),
    );
    if (widget.autoConnect && !configured && widget.dayLoader == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) connect(DeviceFeed.parse(Cio.marketUrl)!);
      });
    } else if (widget.dayLoader != null || configured)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(loadDay());
      });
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
    marketClock?.cancel();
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
      if (i != 2) timer?.cancel();
      if (i == 2 && !replay && !sampleMode) resetPlayer();
      replay = i == 2;
    });
    if (!past &&
        !sampleMode &&
        !fetching &&
        (i == 2 || (i < 2 && closed && archive == null)))
      unawaited(loadDay());
  }

  final cioSession = CioSession();
  void disconnect() {
    brokerStatus = "Offline";
    clearRecording();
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
        note('Market feed unavailable. Check server access.');
        return;
      }
      poll = Timer(Duration(seconds: retrySeconds), () => listenDevice(device));
      retrySeconds = min(30, retrySeconds * 2);
    }

    subscription = device
        .updates(liveExp)
        .listen(
          (data) {
            if (!mounted || request != id || data['heartbeat'] == true) return;
            try {
              final closing =
                  brokerStatus != 'market closed' &&
                  data['state'] == 'market closed';
              brokerStatus = data['state'] as String;
              if (closing && !past && !replay) {
                wasClosed = true;
                unawaited(loadDay());
              }
              for (int i = 0; i < 2; i++) {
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
                    ist().difference(date).inSeconds.abs() > 345) {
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
                  if (frame.stamp.minute % 15 == 0) {
                    cioSession.add(i, frame, raw["expiry"]);
                  }
                  final history = live[i] ??= [];
                  if (history.isEmpty ||
                      frame.stamp.isAfter(history.last.stamp))
                    history.add(frame);
                  if (history.length > 300) history.removeAt(0);
                }
                if (live[i] != null &&
                    ist().difference(live[i]!.last.stamp).inSeconds.abs() > 345)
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
      preview = false;
      feed = device ?? Object();
      replay = false;
      timer?.cancel();
      retrySeconds = 1;
      loading = true;
    });
    unawaited(loadDay());
    if (device != null) {
      listenDevice(device);
      return;
    }
    refresh();
    poll = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
  }

  int request = 0;
  Future<void> refresh() async {
    final api = feed;
    if (api == null) return;
    final id = ++request;
    try {
      final response = await requestApi('/snapshot?rank=$liveExp&scope=nse');
      if (id != request || api != feed) return;
      brokerStatus = response['state'];
      for (int i = 0; i < 2; i++) {
        final item = response['items'][i];
        contracts[i] = List<String>.from(item['dates']);
        if (item['frame'] != null) {
          final f = decodeFrame(item['frame']);
          if (f.stamp.minute % 15 == 0) {
            cioSession.add(i, f, item['frame']['expiry']);
          }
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

  int selectionRevision = 0;
  DateTime? selected;
  DateTime get date => selected ?? todayIST();
  bool get past => selected != null;
  bool preview = false, fetching = false;
  TradingDay? archive;
  int dateRequest = 0;
  String? recordingError;
  bool get sampleMode => preview && !past && feed == null;
  bool get holiday =>
      archive?.holiday == true ||
      date.weekday >= 6 &&
          !(archive?.data.values.any(
                (a) => a.isNotEmpty && dayKey(a.first.stamp) == dayKey(date),
              ) ??
              false);
  bool get closed {
    final now = ist();
    return brokerStatus == 'market closed' ||
        now.hour * 60 + now.minute >= 930 ||
        now.hour * 60 + now.minute < 555 ||
        holiday;
  }

  bool get historical => !sampleMode && (past || replay || closed);
  bool get showQuotes => !historical && !sampleMode;
  bool get viewing => historical && recorded.isNotEmpty;
  List<Frame> get recorded {
    if (index == 3 && archive != null) {
      return archive!.data.values.fold<List<Frame>>(
        const [],
        (a, b) => a.length >= b.length ? a : b,
      );
    }
    return archive?.data[first] ?? const [];
  }

  bool get reverseReplay => !past && !sampleMode;
  int get replayOrigin => reverseReplay ? stop : start;
  int get replayEnd => reverseReplay ? start : stop;

  void resetPlayer() {
    timer?.cancel();
    start = elapsed = session = 0;
    stop = sampleMode ? 75 : max(0, recorded.length - 1);
    tick = replayOrigin;
  }

  void clearRecording() {
    dateRequest++;
    archive = null;
    recordingError = null;
    fetching = false;
    resetPlayer();
  }

  void pickIndex(int i) {
    liveIndex = i;
    resetPlayer();
  }

  void pickDate(DateTime d) {
    if (d.isAfter(todayIST())) return;
    update(() {
      selectionRevision++;
      selected = DateUtils.isSameDay(d, todayIST())
          ? null
          : DateUtils.dateOnly(d);
      preview = false;
      clearRecording();
    });
    unawaited(loadDay());
  }

  Future<void> loadDay() async {
    final device = feed;
    if (sampleMode ||
        device is! DeviceFeed && !configured && widget.dayLoader == null)
      return;
    final id = ++dateRequest;
    final key = dayKey(date), rank = exp, latest = !past && closed;
    final query =
        'day=$key&rank=$rank&latest=${latest ? 1 : 0}&scope=nse&ohlc=1&premium=1&history=15';
    update(() {
      fetching = true;
      recordingError = null;
    });
    try {
      final Map response = widget.dayLoader != null
          ? await widget.dayLoader!(query)
          : device is DeviceFeed
          ? await device.recordings(query)
          : await requestApi('/day?$query');
      final result = TradingDay.parse(response, key, rank, latest);
      if (!mounted || id != dateRequest || key != dayKey(date)) return;
      update(() {
        archive = result;
        resetPlayer();
        fetching = false;
      });
    } catch (e) {
      if (!mounted || id != dateRequest) return;
      update(() {
        fetching = false;
        recordingError = e is AccessDenied
            ? 'Recording access is disabled on this server.'
            : 'Unable to load recordings. Check your connection and server version.';
      });
    }
  }

  final cache = <(int, int, int, int), Frame>{};
  Frame fixture(int i, int k) =>
      cache.putIfAbsent((i, k, exp, day), () => sample(i, k, exp, day));
  List<Frame> frames(int i) {
    if (sampleMode)
      return [
        for (int k = replay ? start : 0; k <= (replay ? tick : 75); k++)
          fixture(i, k),
      ];
    if (!historical) return live[i] ?? [];
    final series = archive?.data[i] ?? const <Frame>[];
    if (!replay || series.isEmpty) return series;
    if (recorded.isEmpty) return [];
    final until = recorded[tick].stamp;
    return series.takeWhile((f) => !f.stamp.isAfter(until)).toList();
  }

  List<String> datesFor(int i) => sampleMode
      ? expiries(i)
      : historical
      ? archive?.contracts[i] ?? []
      : contracts[i] ?? [];
  String expiry(int i) {
    final list = datesFor(i);
    return exp >= list.length ? 'Unavailable' : list[exp];
  }

  void changeExp(int v) {
    update(() {
      liveExp = v;
      clearRecording();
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
    });
    unawaited(loadDay());
  }

  Future<void> sheet(String title, Widget Function(StateSetter) builder) =>
      showModalBottomSheet(
        context: screen,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => Padding(
          padding: EdgeInsets.only(
            bottom: max(
              MediaQuery.viewInsetsOf(c).bottom,
              MediaQuery.viewPaddingOf(c).bottom,
            ),
          ),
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
            bottom: intro || splash,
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
                    maintainBottomViewPadding: true,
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
  String get marketState {
    if (sampleMode) return replay ? 'Replay • Sample' : 'Sample • Offline';
    if (holiday) return 'Market Holiday';
    if (past) return 'Historical Data';
    if (closed) return 'Market Closed';
    if (replay) return 'Market Replay';
    if (feed == null) return 'Market data offline';
    if (loading) return 'Connecting';
    if (quotes.isEmpty && live.isEmpty) return brokerStatus;
    return 'Live Market';
  }

  Widget status() {
    final series = frames(first);
    final stamp = showQuotes && quotes[first] != null
        ? quotes[first]!.last.date
        : series.isEmpty
        ? null
        : series.last.stamp;
    final c = showQuotes && stamp != null ? p.green : p.sub;
    return pair(
      text(marketState, 12, c),
      text(
        stamp == null
            ? fetching
                  ? 'Loading…'
                  : feed == null
                  ? 'Offline'
                  : 'No updates'
            : '${dayKey(stamp)} · ${time(stamp)} IST',
        10,
        p.sub,
      ),
    );
  }

  Widget dateBar(int j) => Row(
    children: [
      if (j != 1)
        Flexible(
          child: fit(
            text(
              j == 2
                  ? 'Replay session'
                  : past
                  ? 'History'
                  : 'Live Market',
              14,
              p.ink,
              FontWeight.w700,
            ),
          ),
        ),
      Expanded(
        flex: 2,
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('select-day'),
            onPressed: () async {
              final d = await selectTradingDay(screen, date);
              if (mounted && d != null) pickDate(d);
            },
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: fit(
              text(
                sampleMode ? dayKey(fixture(first, 0).stamp) : dayKey(date),
                13,
                p.ink,
              ),
            ),
          ),
        ),
      ),
      TextButton(
        onPressed: () => pickDate(todayIST()),
        child: const Text('Today'),
      ),
    ],
  );
  Widget noRecords() => panel([
    text(
      past
          ? 'No historical records available'
          : 'No recorded session available',
      15,
    ),
    small,
    text(
      recordingError ??
          (feed == null && !configured
              ? 'Connect to your market server in Settings to load recordings.'
              : 'No saved prices for the selected date, index and expiry.'),
      12,
      p.sub,
    ),
    if (feed != null || configured || widget.dayLoader != null)
      TextButton(onPressed: loadDay, child: const Text('Retry')),
  ]);
  Widget previewButton() => TextButton(
    onPressed: () => update(() {
      preview = true;
      clearRecording();
    }),
    child: const Text('Preview sample data'),
  );
  Widget chainPage(List<Widget> leading) {
    final session = sampleMode || historical ? CioSession() : cioSession;
    if (showQuotes && archive?.day == dayKey(date)) {
      for (int i = 0; i < 2; i++) {
        final dates = archive!.contracts[i] ?? [];
        if (dates.length <= exp || dates[exp] != expiry(i)) continue;
        for (final frame in archive!.data[i] ?? const <Frame>[]) {
          session.add(i, frame, expiry(i));
        }
      }
    }
    if (sampleMode || historical) {
      for (int i = 0; i < 2; i++) {
        for (final frame in frames(i)) {
          session.add(i, frame, expiry(i));
        }
      }
    }
    final now = sampleMode ? frames(first).last.stamp : ist();
    return CioChain(
      session,
      now,
      exp == 0 ? 'Nearest expiry' : 'Next expiry',
      sampleMode: sampleMode,
      replay: false,
      leading: leading,
      key: PageStorageKey((dayKey(date), sampleMode, selectionRevision)),
      sourceLabel: historical ? 'Recorded' : 'Upstox',
    );
  }

  Widget page(int j) {
    if (j != tab) return const SizedBox.shrink();
    final data = frames(first);
    final list = <Widget>[
      if (j < 3) ...[
        dateBar(j),
        if (feed == null &&
            !configured &&
            widget.dayLoader == null &&
            !past &&
            !sampleMode)
          previewButton(),
        if (j == 1) ...[
          if (fetching && historical) const LinearProgressIndicator(),
          if (historical &&
              !fetching &&
              archive?.data.values.any((s) => s.isNotEmpty) != true)
            noRecords(),
        ] else ...[
          segments(
            [for (final id in marketTabs) symbols[id]],
            marketTabs.indexOf(index),
            (i) => update(() => pickIndex(marketTabs[i])),
            underline: true,
          ),
          if (j == 2 && (sampleMode || recorded.length > 1)) controls(),
          if (j == 2 && viewing && recorded.length == 1)
            text("One recorded observation. Playback needs two.", 12, p.sub),
          if (fetching && historical) const LinearProgressIndicator(),
          if (fetching && historical && archive == null)
            text('Loading recorded session…', 12, p.sub)
          else if (historical &&
              (index == 3
                  ? archive?.data.values.any((s) => s.isNotEmpty) != true
                  : data.isEmpty && datesFor(index).isEmpty))
            noRecords()
          else if (index == 3) ...[
            gap,
            if (j == 0) ...[
              comparisonRow(indexSummary),
              if (!sampleMode)
                comparisonRow(
                  (i) => PremiumCard(
                    symbols[i],
                    frames(i).lastOrNull,
                    compact: true,
                  ),
                ),
            ] else
              for (int i = 0; i < 2; i++) ...[
                overview(i),
                if (!sampleMode) ...insights(i),
              ],
          ] else ...[
            pair(
              text('Expiry', 13, p.sub),
              TextButton.icon(
                onPressed: datesFor(index).isEmpty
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
            if (loading && showQuotes)
              const Skeleton()
            else if (data.isEmpty) ...[
              panel([
                text(
                  historical
                      ? 'No records for this expiry'
                      : 'Option data unavailable',
                ),
                small,
                text(
                  'Check the server connection and market access in Settings.',
                  12,
                  p.sub,
                ),
              ]),
              if (showQuotes && feed != null) ...[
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
              if (showQuotes && quotes[first] != null)
                panel([
                  text('Spot  ₹${fmt(quotes[first]!.last.v, 2)}', 18),
                  dashboardChart(quotes[first]!, false),
                ]),
            ] else
              ...dashboard(data),
          ],
        ],
      ] else if (j == 3)
        ...alertPage()
      else
        ...settings(),
    ];
    if (j == 1) return chainPage(list);
    return ListView(
      key: PageStorageKey(
        j < 3 ? (j, dayKey(date), sampleMode, selectionRevision) : j,
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        j < 3 ? 0 : 12,
        12,
        max(
          12.0,
          MediaQuery.systemGestureInsetsOf(screen).bottom -
              MediaQuery.paddingOf(screen).bottom,
        ),
      ),
      children: list,
    );
  }

  List<Widget> insights(int i) {
    final list = frames(i);
    final f = list.lastOrNull;
    return [
      if (replay) PremiumCard(symbols[i], f),
      if (f != null)
        panel([
          InterestChart(
            f,
            symbols[i],
            key: ValueKey((i, dayKey(date), exp, replay)),
            expand: () {
              nav.currentState!.push(
                MaterialPageRoute<void>(
                  builder: (context) => ValueListenableBuilder<int>(
                    valueListenable: chartRevision,
                    builder: (context, _, child) {
                      final latest = frames(i).lastOrNull;
                      return Scaffold(
                        appBar: AppBar(
                          title: Text('${symbols[i]} • OI change'),
                        ),
                        body: SafeArea(
                          child: latest == null
                              ? const Center(child: Text('Data Unavailable'))
                              : LayoutBuilder(
                                  builder: (context, box) =>
                                      SingleChildScrollView(
                                        padding: const EdgeInsets.all(12),
                                        child: InterestChart(
                                          latest,
                                          symbols[i],
                                          height: max(190, box.maxHeight - 155),
                                        ),
                                      ),
                                ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ]),
    ];
  }

  Widget comparisonRow(Widget Function(int) buildCard) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: buildCard(0)),
      space,
      Expanded(child: buildCard(1)),
    ],
  );

  Widget indexSummary(int i) {
    final history = frames(i);
    final f = history.lastOrNull;
    final quote = showQuotes ? quotes[i]?.lastOrNull?.v : null;
    final spot = quote ?? f?.spot;
    return InkWell(
      onTap: () => update(() => pickIndex(i)),
      child: panel([
        Center(child: fit(text(symbols[i], 14, p.ink, FontWeight.w800))),
        small,
        Center(child: fit(text(spot == null ? '—' : '₹${fmt(spot, 2)}', 17))),
        gap,
        LayoutBuilder(
          builder: (_, box) {
            final size = min(130.0, box.maxWidth);
            return Center(
              child: SizedBox.square(
                dimension: size,
                child: f == null
                    ? Center(child: fit(text('Data Unavailable', 12, p.sub)))
                    : ring(f, size),
              ),
            );
          },
        ),
        small,
        Center(
          child: fit(
            text(
              f == null ? '—' : sentiment(f.score).toUpperCase(),
              12,
              f == null ? p.sub : p.mood(f.score),
              FontWeight.w800,
            ),
          ),
        ),
        small,
        Center(
          child: fit(
            text(
              "PCR  ${f?.ratio(full)?.toStringAsFixed(2) ?? '—'}",
              12,
              p.blue,
            ),
          ),
        ),
        SizedBox(
          height: 34,
          child: f == null
              ? null
              : Series(
                  quote != null ? quotes[i]! : points(history),
                  spark: true,
                ),
        ),
      ], pad: 10),
    );
  }

  Widget overview(int i) {
    final d = frames(i);
    if (d.isEmpty)
      return panel([
        text('${symbols[i]} • No chain data'),
        if (showQuotes && quotes[i] != null)
          text('₹${fmt(quotes[i]!.last.v, 2)}'),
      ]);
    final f = d.last;
    return InkWell(
      onTap: () => update(() => pickIndex(i)),
      child: panel([
        Row(
          children: [
            SizedBox(
              width: 82,
              child: Column(
                children: [
                  ring(f, 82),
                  fit(
                    text(
                      sentiment(f.score).toUpperCase(),
                      12,
                      p.mood(f.score),
                      FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            space,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text(symbols[i]),
                  fit(
                    text(
                      '₹${fmt(!showQuotes ? f.spot : quotes[i]?.last.v ?? f.spot, 2)}',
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
                showQuotes && quotes[i] != null ? quotes[i]! : points(d),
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
    if (historical) {
      unawaited(loadDay());
      return;
    }
    if (replay || feed == null) return;
    update(() => loading = true);
    final device = feed;
    if (device is DeviceFeed) {
      listenDevice(device);
    } else {
      refresh();
    }
  }

  List<Point> spotSeries(List<Frame> current) {
    if (showQuotes && quotes[first] != null) return quotes[first]!;
    if (historical && current.isNotEmpty) {
      final bars = archive?.spotBars(first, replay ? current.last.stamp : null);
      if (bars != null && bars.isNotEmpty) return bars;
    }
    return points(current);
  }

  ChartData readChart(bool momentum) {
    final current = frames(first);
    final series = momentum ? points(current, true) : spotSeries(current);
    final archive = chartHistory[(first, momentum)];
    final available =
        series.isNotEmpty &&
        !sampleMode &&
        !historical &&
        archive != null &&
        archive.isNotEmpty &&
        archive.last.date == series.last.date;
    return (
      data: available ? archive : series,
      symbol: symbols[first],
      expiry: expiry(first),
      source: sampleMode
          ? (replay ? 'Replay • Sample' : 'Sample • Offline')
          : historical
          ? '${replay ? "Replay" : marketState} · ${this.archive?.day ?? dayKey(date)}'
          : 'Live Market • Upstox',
      loading: historical ? fetching : loading,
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
    final prices = showQuotes && quotes[first] != null
        ? quotes[first]!
        : points(data);
    final delta = (prices.last.v / prices.first.v - 1) * 100;
    final premium = sampleMode ? null : f.currentPremium;
    final decay = sampleMode ? null : f.decay;
    final decayColor = decay == null || decay == 0
        ? p.neutral
        : decay > 0
        ? p.green
        : p.red;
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
                  if (!replay)
                    panel([
                      text('ATM Cost', 12, p.sub),
                      fit(
                        text(
                          premium == null
                              ? 'Data Unavailable'
                              : '₹${fmt(premium, 2)}',
                          premium == null ? 12 : 22,
                          premium == null ? p.sub : p.blue,
                          FontWeight.bold,
                        ),
                      ),
                      Divider(height: 16, color: p.line),
                      text('Decay', 12, p.sub),
                      fit(
                        text(
                          decay == null
                              ? 'Data Unavailable'
                              : '${signed(decay, 2)} pts',
                          decay == null ? 12 : 17,
                          decayColor,
                          FontWeight.bold,
                        ),
                      ),
                      if (decay != null)
                        fit(
                          text(
                            '${signed(f.decayPercent!, 2)}%',
                            14,
                            decayColor,
                          ),
                        ),
                    ], pad: 12)
                  else ...[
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
                    fit(text(fmt(f.atm), 13)),
                  ],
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
      if (showQuotes && feed is DeviceFeed)
        text(
          'OI updated • ${time(f.stamp)}:${two(f.stamp.second)} IST · 5 min interval',
          11,
          p.sub,
        ),
      if (!sampleMode) ...insights(first),
      panel([dashboardChart(points(data, true), true)]),
      panel([dashboardChart(spotSeries(data), false)]),
    ];
  }

  int elapsed = 0;
  void play() {
    timer?.cancel();
    if (start == stop) return;
    if (tick == replayEnd) {
      tick = replayOrigin;
      elapsed = 0;
    }
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => update(() {
        elapsed += speeds[speed];
        final step = reverseReplay ? -1 : 1;
        final series = recorded;
        while (tick != replayEnd) {
          final next = tick + step;
          final interval = sampleMode
              ? 300
              : max(
                  1,
                  series[next].stamp
                      .difference(series[tick].stamp)
                      .inSeconds
                      .abs(),
                );
          if (elapsed < interval) break;
          tick = next;
          elapsed -= interval;
        }
        if (tick == replayEnd) {
          elapsed = 0;
          timer?.cancel();
        }
      }),
    );
  }

  Widget controls() {
    final playing = timer?.isActive ?? false;
    final cursor = (viewing ? recorded[tick].stamp : fixture(first, tick).stamp)
        .add(Duration(seconds: reverseReplay ? -elapsed : elapsed));
    String stamp(int t) =>
        time(viewing ? recorded[t].stamp : sample(first, t, exp, day).stamp);
    return panel([
      if (viewing)
        pair(tag('RECORDED', amber), text(archive!.day, 12, p.sub))
      else
        pair(
          tag('SAMPLE REPLAY', amber),
          TextButton(
            onPressed: () => options(
              'Sample session',
              [for (final d in dates) '$d March 2024'],
              dates.indexOf(day),
              (i) => update(() {
                day = dates[i];
                resetPlayer();
              }),
            ),
            child: text('$day Mar 2024'),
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
          playing || elapsed != 0
              ? '${time(cursor)}:${two(cursor.second)} IST'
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
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Restart',
            icon: const Icon(Icons.replay),
            onPressed: () => update(() {
              elapsed = 0;
              tick = replayOrigin;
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
            ? (reverseReplay
                  ? 'Reverse • Latest to first'
                  : 'Forward • First to latest')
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
