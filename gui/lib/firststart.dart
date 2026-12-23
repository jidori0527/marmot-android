// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// The first start: a server's link, or the address of a subscription, is all
// yamabiko asks for. What it makes of it is a configuration nobody has to see.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'rail.dart';
import 'theme.dart';

class FirstStart extends StatefulWidget {
  /// Starts yamabiko with what was pasted; what it throws is shown.
  final Future<void> Function(String pasted, String home, bool withSystem)
      begin;

  /// Whether yamabiko can be started with the system from here.
  final bool canStartWithSystem;

  /// The country this machine is set to, by its code.
  final Future<String> Function() home;
  const FirstStart(
      {super.key,
      required this.begin,
      required this.canStartWithSystem,
      required this.home});

  @override
  State<FirstStart> createState() => _FirstStartState();
}

class _FirstStartState extends State<FirstStart> {
  final _pasted = TextEditingController();
  final _home = TextEditingController();
  late bool _withSystem = widget.canStartWithSystem;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.home().then((code) {
      if (mounted && _home.text.isEmpty) _home.text = code.toUpperCase();
    }).ignore();
  }

  @override
  void dispose() {
    _pasted.dispose();
    _home.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (t != null && t.isNotEmpty && mounted) setState(() => _pasted.text = t);
  }

  Future<void> _begin() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.begin(
          _pasted.text.trim(), _home.text.trim().toLowerCase(), _withSystem);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: SizedBox(
            width: 560,
            child: Ground(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('first-link'),
                      controller: _pasted,
                      autofocus: true,
                      minLines: 2,
                      maxLines: 5,
                      enabled: !_busy,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                          labelText: tr(
                              "A server's link, or the address of a subscription"),
                          hintText: 'tsubasa://…  /  https://…',
                          suffixIcon: IconButton(
                              tooltip: tr('Paste'),
                              icon: const Icon(Icons.content_paste, size: 18),
                              onPressed: _busy ? null : _paste)),
                    ),
                    const SizedBox(height: 18),
                    Row(children: [
                      SizedBox(
                        width: 130,
                        child: TextField(
                          key: const ValueKey('first-home'),
                          controller: _home,
                          enabled: !_busy,
                          maxLength: 2,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                              labelText: tr('Home country'), counterText: ''),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Text(tr('Its networks stay off the tunnel.'),
                              style: TextStyle(
                                  fontSize: 12, color: context.inkSoft))),
                    ]),
                    const SizedBox(height: 16),
                    Row(children: [
                      FilledButton.icon(
                          key: const ValueKey('first-begin'),
                          onPressed: _busy || _pasted.text.trim().isEmpty
                              ? null
                              : _begin,
                          icon: _busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.play_arrow),
                          label: Text(tr('Start service'))),
                      if (widget.canStartWithSystem) ...[
                        const SizedBox(width: 18),
                        Flexible(
                            child: WithSystem(_withSystem,
                                onChanged: _busy
                                    ? null
                                    : (v) => setState(() => _withSystem = v))),
                      ],
                    ]),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      SelectableText(_error!,
                          style:
                              TextStyle(fontSize: 13, color: context.stopped)),
                    ],
                  ]),
            ),
          ),
        ),
      );
}

/// Whether yamabiko is to start with Windows from now on.
class WithSystem extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const WithSystem(this.value, {super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
        key: const ValueKey('with-system'),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Checkbox(
                value: value,
                onChanged: onChanged == null ? null : (v) => onChanged!(v!)),
            Flexible(
              child: Text(
                  tr('Start with Windows, and ask for rights only this once'),
                  style: const TextStyle(fontSize: 13)),
            ),
          ]),
        ),
      );
}
