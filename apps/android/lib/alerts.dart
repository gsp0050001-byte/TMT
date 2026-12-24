part of 'main.dart';

const conditions = [
  'Spot price',
  'CIO %',
  'PCR',
  'Call OI change',
  'Put OI change',
  'ATM strike change',
];

extension Alerts on _CioState {
  String describe(Map r) =>
      "${symbols[r['i']]}  ·  ${conditions[r['type']]}${r['type'] == 5 ? '' : " ${r['above'] ? '≥' : '≤'} ${r['value']}"}";
  void saveRules() {
    prefs.setStringList('alerts2', rules);
    update(() {});
  }

  void evaluate(int i, Frame? f, double spot) {
    for (int n = 0; n < rules.length; n++) {
      final r = jsonDecode(rules[n]);
      if (r['i'] != i || !r['on']) continue;
      final k = r['type'],
          v = <num?>[spot, f?.score, f?.ratio(full), f?.dc, f?.dp, f?.atm][k];
      if (v == null) continue;
      final old = previous[rules[n]];
      previous[rules[n]] = v.toDouble();
      if (k == 5
          ? old != null && old != v
          : (r['above'] ? v >= r['value'] : v <= r['value'])) {
        final entry =
            '${describe(r)}  •  ${fmt(v, 2)}\n${ist().toString().substring(0, 19)} IST';
        history.insert(0, entry);
        prefs.setStringList('history', history);
        r['on'] = false;
        r['hit'] = true;
        rules[n] = jsonEncode(r);
        saveRules();
        note(entry);
      }
    }
  }

  void edit([int? n]) {
    final Map r = n == null
        ? {'i': first, 'type': 0, 'above': true, 'value': null}
        : jsonDecode(rules[n]);
    String error = '';
    sheet(
      n == null ? 'Create alert' : 'Edit alert',
      (change) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          segments(
            symbols.take(3).toList(),
            r['i'],
            (i) => change(() => r['i'] = i),
          ),
          gap,
          DropdownButtonFormField<int>(
            initialValue: r['type'],
            items: [
              for (final (j, s) in conditions.indexed)
                DropdownMenuItem(value: j, child: text(s)),
            ],
            onChanged: (i) => change(() => r['type'] = i),
          ),
          gap,
          if (r['type'] != 5) ...[
            segments(
              ['Above or equal', 'Below or equal'],
              r['above'] ? 0 : 1,
              (i) => change(() => r['above'] = i == 0),
            ),
            gap,
            TextFormField(
              initialValue: r['value']?.toString(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(labelText: 'Threshold'),
              onChanged: (v) => r['value'] = double.tryParse(v),
            ),
            gap,
          ],
          if (error.isNotEmpty) text(error, 13, p.red),
          FilledButton(
            onPressed: () {
              final double? v = r['value'];
              if (r['type'] != 5 &&
                  (v == null ||
                      !v.isFinite ||
                      r['type'] == 1 && v.abs() > 200 ||
                      [0, 2].contains(r['type']) && v < 0)) {
                change(
                  () => error = 'Enter a valid threshold for this metric.',
                );
                return;
              }
              r['on'] = true;
              r['hit'] = false;
              if (n == null) {
                rules.add(jsonEncode(r));
              } else {
                rules[n] = jsonEncode(r);
              }
              saveRules();
              nav.currentState!.pop();
            },
            child: const Text('Save alert'),
          ),
        ],
      ),
    );
  }

  List<Widget> alertPage() {
    final visible = rules.indexed.where(
      (e) => (jsonDecode(e.$2)['hit'] == true) == (alertTab == 1),
    );
    return [
      pair(
        text('Market alerts', 18),
        FilledButton.icon(
          onPressed: () => edit(),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Create'),
        ),
      ),
      gap,
      segments(
        ['Active', 'Triggered', 'History'],
        alertTab,
        (i) => update(() => alertTab = i),
      ),
      gap,
      if (alertTab == 2)
        for (final h in history) panel([text(h)])
      else
        for (final (n, s) in visible) ruleCard(n, jsonDecode(s)),
      if (alertTab == 2 ? history.isEmpty : visible.isEmpty)
        panel([
          Icon(Icons.notifications_none, size: 32, color: p.sub),
          gap,
          Center(
            child: text(
              [
                'No watch rules yet',
                'No alerts triggered',
                'No recorded events',
              ][alertTab],
              15,
            ),
          ),
          gap,
          text(
            'Rules run in the foreground on connected Upstox data. Samples and replay never trigger alerts.',
            13,
            p.sub,
          ),
        ]),
      panel([pushTile()]),
    ];
  }

  Widget ruleCard(int n, Map r) => panel([
    pair(
      text(describe(r), 14),
      Switch(
        value: r['on'],
        onChanged: (v) {
          r['on'] = v;
          r['hit'] = false;
          rules[n] = jsonEncode(r);
          saveRules();
        },
      ),
    ),
    pair(
      text(
        r['on']
            ? feed == null
                  ? 'Waiting for Upstox'
                  : 'Monitoring connected feeds'
            : r['hit'] == true
            ? 'Triggered'
            : 'Paused',
        11,
        p.sub,
      ),
      Row(
        children: [
          IconButton(
            tooltip: 'Edit',
            onPressed: () => edit(n),
            icon: const Icon(Icons.edit_outlined, size: 19),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: () {
              rules.removeAt(n);
              saveRules();
            },
            icon: const Icon(Icons.delete_outline, size: 19),
          ),
        ],
      ),
    ),
  ]);
}
