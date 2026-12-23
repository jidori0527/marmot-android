// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// What yamabiko logged, read from its control plane (GET /logs) a second at a
// time while this page is open.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'editing.dart';
import 'l10n.dart';
import 'rail.dart';
import 'theme.dart';

/// One line of the log, with the number yamabiko gave it.
class LogLine {
  final int n;
  final String text;
  const LogLine(this.n, this.text);

  /// The time of day the line starts with, when it has the log's usual stamp,
  /// and the rest of it.
  (String time, String rest) get parts {
    final m = _stamp.firstMatch(text);
    return m == null ? ('', text) : (m.group(1)!, text.substring(m.end));
  }

  static final _stamp =
      RegExp(r'^\d{4}/\d{2}/\d{2} (\d{2}:\d{2}:\d{2})(?:\.\d+)? ');
}

/// What one read of the log gave: lines after the number asked for, and the
/// number of the newest line there is.
class LogPage {
  final int last;
  final List<LogLine> lines;
  const LogPage(this.last, this.lines);

  factory LogPage.fromJson(Map<String, dynamic> j) => LogPage(
        (j['last'] as num?)?.toInt() ?? 0,
        ((j['lines'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .map((m) =>
                LogLine((m['n'] as num?)?.toInt() ?? 0, '${m['text'] ?? ''}'))
            .toList(),
      );
}

class LogsView extends StatefulWidget {
  /// Reads the lines after a number.
  final Future<LogPage> Function(int after) read;

  /// How many lines the page keeps.
  final int keep;

  /// The end of the log on disk, for when yamabiko does not answer.
  final Future<List<String>> Function()? onDisk;
  const LogsView(
      {super.key, required this.read, this.keep = 2000, this.onDisk});

  @override
  State<LogsView> createState() => _LogsViewState();
}

class _LogsViewState extends State<LogsView> {
  final List<LogLine> _lines = [];
  final ScrollController _scroll = ScrollController();
  final TextEditingController _filter = TextEditingController();
  final _filterFocus = FocusNode();
  int _after = 0;
  String? _error;
  bool _follow = true;
  bool _reading = false;
  bool _fromDisk = false; // the lines are the file's
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _read());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    _filter.dispose();
    _filterFocus.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    try {
      final page = await widget.read(_after);
      if (!mounted) return;
      setState(() {
        // A newest line numbered below what was asked after: yamabiko was
        // started again and counts from one. What it sent is its whole log.
        if (page.last < _after || _fromDisk) _lines.clear();
        _fromDisk = false;
        _lines.addAll(page.lines);
        if (_lines.length > widget.keep) {
          _lines.removeRange(0, _lines.length - widget.keep);
        }
        _after = page.last;
        _error = null;
      });
      if (_follow && page.lines.isNotEmpty) _toEnd();
    } catch (e) {
      var kept = const <String>[];
      if (_lines.isEmpty || _fromDisk) {
        try {
          kept = await widget.onDisk?.call() ?? kept;
        } catch (_) {/* none is kept, or it is not ours to read */}
      }
      if (!mounted) return;
      setState(() {
        _error = '$e';
        if (kept.isEmpty) return;
        _fromDisk = true;
        _lines
          ..clear()
          ..addAll([for (final (n, l) in kept.indexed) LogLine(n + 1, l)]);
      });
      if (_follow && kept.isNotEmpty) _toEnd();
    } finally {
      _reading = false;
    }
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  List<LogLine> get _shown {
    final want = _filter.text.trim().toLowerCase();
    if (want.isEmpty) return _lines;
    return _lines.where((l) => l.text.toLowerCase().contains(want)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final mono = TextStyle(
        fontFamily: 'Consolas',
        fontFamilyFallback: const [
          'Cascadia Mono',
          'DejaVu Sans Mono',
          'monospace'
        ],
        fontSize: 12,
        height: 1.45,
        color: context.ink);
    return Keys(
      find: _filterFocus,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          BarHeading(tr('Log'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                    _error != null
                        ? tr('no contact')
                        : (shown.length == _lines.length
                            ? (_lines.length == 1
                                ? tr('1 line')
                                : tr('{n} lines', {'n': _lines.length}))
                            : tr('{shown} of {n} lines',
                                {'shown': shown.length, 'n': _lines.length})),
                    key: const ValueKey('log-count'),
                    style: TextStyle(
                        fontSize: 12,
                        color: _error != null
                            ? context.stopped
                            : context.inkSoft)),
                const SizedBox(width: 14),
                SizedBox(
                  width: 220,
                  height: 34,
                  child: TextField(
                    key: const ValueKey('log-filter'),
                    controller: _filter,
                    focusNode: _filterFocus,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 16),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 32, minHeight: 0),
                        hintText: tr('Find in the log'),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 8)),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: Text(tr('Follow')),
                  selected: _follow,
                  onSelected: (v) {
                    setState(() => _follow = v);
                    if (v) _toEnd();
                  },
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: tr('Copy what is shown'),
                  icon: const Icon(Icons.copy_all_outlined, size: 20),
                  onPressed: shown.isEmpty
                      ? null
                      : () => Clipboard.setData(ClipboardData(
                          text: shown.map((l) => l.text).join('\n'))),
                ),
              ])),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                  color: context.board,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.rule)),
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                          _lines.isEmpty
                              ? (_error != null
                                  ? tr('yamabiko does not answer')
                                  : tr('nothing logged yet'))
                              : tr('no line matches'),
                          style: TextStyle(color: context.inkSoft)))
                  : NotificationListener<UserScrollNotification>(
                      // Scrolling back to read stops the page following the end.
                      onNotification: (n) {
                        if (_follow &&
                            n.metrics.pixels < n.metrics.maxScrollExtent - 24) {
                          setState(() => _follow = false);
                        }
                        return false;
                      },
                      child: SelectionArea(
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          itemCount: shown.length,
                          itemBuilder: (c, i) {
                            final (time, rest) = shown[i].parts;
                            return Text.rich(
                                TextSpan(children: [
                                  if (time.isNotEmpty)
                                    TextSpan(
                                        text: '$time  ',
                                        style:
                                            TextStyle(color: context.inkFaint)),
                                  TextSpan(text: rest),
                                ]),
                                style: mono);
                          },
                        ),
                      ),
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}
