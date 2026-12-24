import 'dart:math';
import 'dart:convert';
import 'package:http/http.dart' as http;

const symbols = ['NIFTY', 'BANKNIFTY', 'SENSEX', 'ALL'];
const keys = ['NSE_INDEX|Nifty 50', 'NSE_INDEX|Nifty Bank', 'BSE_INDEX|SENSEX'];
const metrics = [
  'OI',
  'Δ OI',
  'Δ %',
  'LTP',
  'Volume',
  'IV',
  'Delta',
  'Gamma',
  'Theta',
  'Vega',
  'Bid',
  'Ask',
];
double cio(num call, num put) {
  final base = max(call.abs(), put.abs());
  return base == 0 ? 0 : (put - call) / base * 100;
}

String sentiment(double v) => v >= 20
    ? 'Positive'
    : v <= -20
    ? 'Negative'
    : 'Neutral';
String fmt(num n, [int decimals = 0]) {
  final parts = n.abs().toStringAsFixed(decimals).split('.');
  parts[0] = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return (n < 0 ? '−' : '') + parts.join('.');
}

String signed(num n, [int d = 0]) => '${n > 0 ? '+' : ''}${fmt(n, d)}';
String two(int i) => i.toString().padLeft(2, '0');
String time(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
DateTime ist() =>
    DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));

class Side {
  final int oi, prev;
  final List<num?> extra;
  int get change => oi - prev;
  Side(this.oi, this.prev, this.extra);
  List<num?> get values => [
    oi,
    change,
    prev == 0 ? null : 100 * change / prev,
    ...extra,
  ];
  factory Side.api(Map option) {
    final m = option['market_data'], g = option['option_greeks'] ?? {};
    return Side((m['oi'] as num).toInt(), (m['prev_oi'] as num).toInt(), [
      m['ltp'],
      m['volume'],
      g['iv'],
      g['delta'],
      g['gamma'],
      g['theta'],
      g['vega'],
      m['bid_price'],
      m['ask_price'],
    ]);
  }
}

class Strike {
  final int price;
  final Side call, put;
  Strike(this.price, this.call, this.put);
}

class Frame {
  final DateTime stamp;
  final double spot;
  final List<Strike> rows;
  Frame(this.stamp, this.spot, this.rows);
  late final int center = rows.indexWhere(
    (r) =>
        r ==
        rows.reduce(
          (a, b) => (a.price - spot).abs() < (b.price - spot).abs() ? a : b,
        ),
  );
  int get atm => rows[center].price;
  late final near = rows.sublist(center - 5, center + 6);
  int total(bool put, {bool change = false, bool full = false}) =>
      (full ? rows : near).fold<int>(0, (v, r) {
        final s = put ? r.put : r.call;
        return v + (change ? s.change : s.oi);
      });
  int get dc => total(false, change: true);
  int get dp => total(true, change: true);
  double get score => cio(dc, dp);
  double? ratio(bool full) {
    final c = total(false, full: full);
    return c == 0 ? null : total(true, full: full) / c;
  }
}

const dates = [14, 13, 12];
List<String> expiries(int index) => [
  '2024-03-${[21, 20, 15][index]}',
  '2024-03-${[28, 27, 22][index]}',
];
const lastTick = 75;
Frame sample(int i, int tick, int expiry, int day) {
  final t = tick / 75;
  final step = i == 0 ? 50 : 100;
  final end = [22472.35, 48206.75, 74215.60][i] + (day - 14) * step;
  final spot =
      end +
      step *
          ((t - 1) * (i == 1 ? -2 : 2) +
              .55 * sin(6 * pi * t) +
              .21 * sin(24 * pi * t) +
              .17 * sin(52 * pi * t));
  final anchor = (end / step).round() * step;
  final stamp = DateTime(2024, 3, day, 9, 15 + tick * 5);
  Side side(int k, bool put) {
    final sign = put ? -1 : 1;
    final prev =
        100 * (put ? 1010 : 830) + k * sign * 3500 + i * 12000 + expiry * 18000;
    final flow = (put ? [8400, 3200, 5100] : [4800, 7300, 4900])[i];
    final delta =
        (t * flow +
                sign *
                    (850 * sin(t * 5 * pi) +
                        1150 * sin(t * 10 * pi) +
                        k * 320) +
                expiry * sign * 870 +
                (day - 14) * 230 * sign)
            .round();
    final ltp =
        step * (.75 + max(0.0, sign * ((spot - anchor) / step - k))) +
        expiry * 22;
    return Side(prev + delta, prev, [
      ltp,
      ((prev + delta) * (.12 + t)).round(),
      13 + k.abs() * .42,
      sign * .5 - k * .023,
      .0023,
      -6.8,
      11.2,
      ltp - .15,
      ltp + .15,
    ]);
  }

  return Frame(stamp, spot, [
    for (int k = -15; k <= 15; k++)
      Strike(anchor + k * step, side(k, false), side(k, true)),
  ]);
}

class Feed {
  final String token;
  Feed(this.token);
  Future<List> get(String path, int i, [String? expiry]) async {
    final res = await http
        .get(
          Uri.https('api.upstox.com', '/v2/$path', {
            'instrument_key': keys[i],
            if (expiry != null) 'expiry_date': expiry,
          }),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw StateError('Request failed');
    final data = jsonDecode(res.body)['data'];
    return data is Map ? data.values.toList() : data as List;
  }

  Future<double> quote(int i) async =>
      ((await get('market-quote/ltp', i)).first['last_price'] as num)
          .toDouble();
  Future<List<String>> contracts(int i) async {
    final dates = (await get(
      'option/contract',
      i,
    )).map((row) => row['expiry'] as String).toSet().toList()..sort();
    return dates;
  }

  Future<Frame> chain(int i, String expiry) async {
    final data = await get('option/chain', i, expiry);
    final rows = [
      for (final r in data)
        Strike(
          (r['strike_price'] as num).toInt(),
          Side.api(r['call_options']),
          Side.api(r['put_options']),
        ),
    ]..sort((a, b) => a.price.compareTo(b.price));
    final f = Frame(
      ist(),
      (data.first['underlying_spot_price'] as num).toDouble(),
      rows,
    );
    if (f.center < 5 || f.center + 5 >= rows.length)
      throw StateError('Insufficient strikes');
    return f;
  }
}
