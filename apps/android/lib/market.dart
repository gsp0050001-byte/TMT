import 'dart:convert';
import 'package:http/http.dart' as http;

const symbols = ['NIFTY', 'BANKNIFTY', 'SENSEX'];
const keys = ['NSE_INDEX|Nifty 50', 'NSE_INDEX|Nifty Bank', 'BSE_INDEX|SENSEX'];
const spots = [22472.35, 48206.75, 74215.60];
const samples = [
  [42, 45, 44, 51, 53, 49, 55, 58, 54, 61, 59, 64, 68],
  [61, 52, 55, 50, 47, 49, 44, 46, 42, 41, 45, 39, 38],
  [49, 50, 48, 51, 54, 52, 56, 60, 55, 57, 62, 60, 59],
];

class Contract {
  final int strike, call, put, dc, dp;
  final double ce, pe;
  const Contract(
    this.strike,
    this.call,
    this.put,
    this.dc,
    this.dp,
    this.ce,
    this.pe,
  );
}

List<Contract> chain(int i, int tick) {
  final step = i == 0 ? 50 : 100;
  final atm = (spots[i] / step).round() * step;
  return [
    for (int k = -5; k <= 5; k++)
      Contract(
        atm + k * step,
        (830 + k * 91 + i * 178 + tick * 4) * 100,
        (1010 - k * 83 - i * 86 + tick * 7) * 100,
        (tick * 4 + k * 13) * 100,
        (tick * 7 - k * 20) * 100,
        105 + (5 - k) * step * .65,
        98 + (5 + k) * step * .65,
      ),
  ];
}

int sum(List<Contract> rows, int Function(Contract) select) =>
    rows.fold(0, (n, r) => n + select(r));
String pcr(int call, int put) =>
    call == 0 ? '—' : (put / call).toStringAsFixed(2);
List<double> prices(int i) => [
  for (final v in samples[i]) spots[i] + (v - samples[i].last) * 3.25,
];

// Session-only, user-issued Upstox access token. Never persist it.
Future<double> quote(int index, String token) async {
  final response = await http
      .get(
        Uri.https('api.upstox.com', '/v2/market-quote/ltp', {
          'instrument_key': keys[index],
        }),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) throw Exception('Quote unavailable');
  final data = jsonDecode(response.body)['data'] as Map;
  return (data.values.single['last_price'] as num).toDouble();
}
