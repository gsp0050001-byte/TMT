import 'package:flutter/material.dart';
import 'market.dart';
import 'design.dart';

class Chain extends StatefulWidget {
  final Frame frame;
  const Chain(this.frame, {super.key});
  @override
  State<Chain> createState() => _ChainState();
}

class _ChainState extends State<Chain> {
  bool full = false;
  String search = '';
  final columns = {0, 1, 2, 3, 4, 5};
  final left = ScrollController(), right = ScrollController();
  final headers = [ScrollController(), ScrollController()];
  bool moving = false;
  @override
  void initState() {
    super.initState();
    void sync(ScrollController a, ScrollController b) {
      if (moving || !b.hasClients) return;
      moving = true;
      b.jumpTo(a.offset.clamp(0.0, b.position.maxScrollExtent));
      for (final h in headers) {
        if (h.hasClients) h.jumpTo(b.offset);
      }
      moving = false;
    }

    left.addListener(() => sync(left, right));
    right.addListener(() => sync(right, left));
  }

  @override
  void dispose() {
    for (final h in headers) {
      h.dispose();
    }
    left.dispose();
    right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = colors(context), f = widget.frame;
    final rows = (full ? f.rows : f.near)
        .where((r) => r.price.toString().contains(search))
        .toList();
    final maxOi = f.rows.fold<int>(
      1,
      (n, r) => [n, r.call.oi, r.put.oi].reduce((a, b) => a > b ? a : b),
    );
    final cols = columns.toList()..sort();
    void detail(Strike r) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            text('Strike  ${fmt(r.price)}', 18),
            gap,
            for (final (j, s) in metrics.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: text(show(r.call, j), 13, p.red)),
                    text(s, 12, p.sub),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: text(show(r.put, j), 13, p.green),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    Widget side(bool put, [bool header = false]) {
      final c = put ? p.green : p.red;
      return Expanded(
        child: SingleChildScrollView(
          physics: header ? const NeverScrollableScrollPhysics() : null,
          controller: header
              ? headers[put ? 1 : 0]
              : put
              ? right
              : left,
          reverse: !put,
          scrollDirection: Axis.horizontal,
          child: Column(
            children: [
              for (final r in <Strike?>[if (header) null else ...rows])
                GestureDetector(
                  onTap: r == null ? null : () => detail(r),
                  child: Container(
                    height: 40,
                    color: r == null
                        ? p.bg
                        : r.price == f.atm
                        ? p.blue.withAlpha(28)
                        : (put ? r.price > f.spot : r.price < f.spot)
                        ? c.withAlpha(16)
                        : p.card,
                    child: Row(
                      children: [
                        for (final j in put ? cols : cols.reversed)
                          SizedBox(
                            width: 68,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (j == 0 && r != null)
                                  Align(
                                    alignment: put
                                        ? Alignment.centerLeft
                                        : Alignment.centerRight,
                                    child: Container(
                                      width:
                                          66 *
                                          (put ? r.put : r.call).oi /
                                          maxOi,
                                      height: 25,
                                      color: c.withAlpha(32),
                                    ),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  child: fit(
                                    text(
                                      r == null
                                          ? metrics[j]
                                          : show(put ? r.put : r.call, j),
                                      11,
                                      r == null
                                          ? p.sub
                                          : j == 1
                                          ? c
                                          : p.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: segments(
                ['ATM ±5', 'Full chain'],
                full ? 1 : 0,
                (i) => setState(() => full = i == 1),
              ),
            ),
            IconButton(
              tooltip: 'Columns',
              icon: const Icon(Icons.tune),
              onPressed: () => showModalBottomSheet(
                context: context,
                builder: (_) => StatefulBuilder(
                  builder: (_, change) => ListView(
                    children: [
                      for (final (j, s) in metrics.indexed)
                        CheckboxListTile(
                          title: Text(s),
                          value: columns.contains(j),
                          onChanged: (v) {
                            if (v == false && columns.length == 1) return;
                            change(
                              () => setState(() {
                                if (v!) {
                                  columns.add(j);
                                } else {
                                  columns.remove(j);
                                }
                              }),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        small,
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search strike',
          ),
          keyboardType: TextInputType.number,
          onChanged: (s) => setState(() => search = s.trim()),
        ),
        gap,
        pair(text('CALLS   ←', 12, p.red), text('→   PUTS', 12, p.green)),
        small,
        if (rows.isNotEmpty)
          Row(
            children: [
              side(false, true),
              Container(
                width: 72,
                height: 40,
                alignment: Alignment.center,
                color: p.line,
                child: text("Strike", 12),
              ),
              side(true, true),
            ],
          ),
        if (rows.isEmpty)
          text('No strikes match. Try Full chain.')
        else
          SizedBox(
            height: (MediaQuery.sizeOf(context).height - 420).clamp(
              250.0,
              620.0,
            ),
            child: SingleChildScrollView(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  side(false),
                  Column(
                    children: [
                      for (final r in <Strike?>[...rows])
                        InkWell(
                          onTap: r == null ? null : () => detail(r),
                          child: Container(
                            height: 40,
                            width: 72,
                            color: r?.price == f.atm ? p.blue : p.line,
                            alignment: Alignment.center,
                            child: fit(
                              text(
                                r == null ? 'Strike' : fmt(r.price),
                                12,
                                r?.price == f.atm ? p.card : p.ink,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  side(true),
                ],
              ),
            ),
          ),
        small,
        text(
          'Tap a strike for Greeks and quotes. Shading marks ITM.',
          11,
          p.sub,
        ),
      ],
    );
  }

  String show(Side s, int j) {
    final v = s.values[j];
    return v == null
        ? '—'
        : j == 1
        ? signed(v)
        : j == 2
        ? '${signed(v, 1)}%'
        : fmt(
            v,
            [0, 4].contains(j)
                ? 0
                : j == 7
                ? 4
                : 2,
          );
  }
}
