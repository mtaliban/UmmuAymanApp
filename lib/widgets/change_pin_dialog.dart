import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../theme.dart';
import 'app_icons.dart';

/// K2–K7 — dirisha la Badilisha PIN.
///
/// Kitufe Hifadhi (42, bluu) · hakuna “Rudia PIN”, hakuna “2 / 4”, hakuna
/// kitufe cha Ghairi (X inatosha). Makosa yanaonekana chini ya sehemu yake.
class ChangePinDialog extends StatefulWidget {
  const ChangePinDialog({super.key});

  static Future<void> show(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x73111827),
      builder: (_) => const ChangePinDialog(),
    );
    if (ok == true && context.mounted) _toast(context);
  }

  /// K7 — “✓ PIN imebadilishwa” (sekunde 2.5), mtumiaji anabaki ndani.
  static void _toast(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF111827),
        elevation: 0,
        duration: const Duration(milliseconds: 2500),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Row(children: [
          Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(color: Color(0xFF22C55E), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: const AppIcon(AppIcons.check, size: 15, color: Colors.white),
          ),
          const SizedBox(width: 10),
          const Text('PIN imebadilishwa',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white)),
        ]),
      ));
  }

  @override
  State<ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends State<ChangePinDialog> {
  final _old = TextEditingController(), _new = TextEditingController();
  final _fOld = FocusNode(), _fNew = FocusNode();
  bool _showOld = false, _showNew = false, _busy = false;
  String? _errOld, _errNew, _errAll;

  @override
  void initState() {
    super.initState();
    _fOld.addListener(() => setState(() {}));
    _fNew.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _fOld.dispose();
    _fNew.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final o = _old.text, n = _new.text;
    setState(() {
      _errOld = null;
      _errNew = null;
      _errAll = null;
    });
    if (o.length != 4) {
      setState(() => _errOld = 'Andika PIN ya sasa');
      _fOld.requestFocus();
      return;
    }
    if (n.length != 4) {
      setState(() => _errNew = 'PIN mpya iwe namba 4');
      _fNew.requestFocus();
      return;
    }
    if (n == o) {
      setState(() => _errNew = 'PIN mpya isiwe sawa na ya sasa');
      _fNew.requestFocus();
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.i.changePin(o, n);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : 'Hakuna mtandao — jaribu tena';
      setState(() {
        if (msg.contains('sasa si sahihi')) {
          _errOld = msg;
          _old.clear();
          _fOld.requestFocus();
        } else if (msg.contains('PIN mpya')) {
          _errNew = msg;
          _fNew.requestFocus();
        } else {
          _errAll = msg;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Badilisha PIN',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: C.text)),
                    SizedBox(height: 2),
                    Text('PIN mpya iwe namba 4', style: TextStyle(fontSize: 12.5, color: C.muted)),
                  ]),
                ),
                InkWell(
                  onTap: _busy ? null : () => Navigator.pop(context, false),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: const AppIcon(AppIcons.x, size: 16, color: C.text2),
                  ),
                ),
              ]),
              _label('PIN ya sasa'),
              _field(
                c: _old,
                f: _fOld,
                show: _showOld,
                err: _errOld,
                toggle: () => setState(() => _showOld = !_showOld),
                autofocus: true,
                onFull: () => _fNew.requestFocus(),
                clearErr: () => _errOld = null,
              ),
              _label('PIN mpya'),
              _field(
                c: _new,
                f: _fNew,
                show: _showNew,
                err: _errNew,
                toggle: () => setState(() => _showNew = !_showNew),
                onFull: () => FocusScope.of(context).unfocus(),
                clearErr: () => _errNew = null,
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 42,
                child: FilledButton(
                  onPressed: _busy ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: C.blue,
                    disabledBackgroundColor: C.blue,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: EdgeInsets.zero,
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Hifadhi',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                ),
              ),
              if (_errAll != null) ...[const SizedBox(height: 8), _error(_errAll!)],
            ]),
          ),
        ),
      );

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.text2)),
      );

  Widget _error(String t) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          const AppIcon(AppIcons.alertCircle, size: 14, color: C.red),
          const SizedBox(width: 5),
          Expanded(
            child: Text(t,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
          ),
        ]),
      );

  Widget _field({
    required TextEditingController c,
    required FocusNode f,
    required bool show,
    required String? err,
    required VoidCallback toggle,
    bool autofocus = false,
    required VoidCallback onFull,
    required VoidCallback clearErr,
  }) {
    final focused = f.hasFocus;
    final borderColor = err != null ? C.red : focused ? C.blue : const Color(0xFFD1D5DB);
    final ring = err != null ? const Color(0xFFFEE2E2) : focused ? const Color(0xFFE0F2FE) : Colors.transparent;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: (err != null || focused) ? 1.5 : 1),
          boxShadow: [BoxShadow(color: ring, spreadRadius: 3)],
        ),
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: c,
              focusNode: f,
              autofocus: autofocus,
              obscureText: !show,
              obscuringCharacter: '●',
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              style: TextStyle(
                fontSize: show ? 17 : 13,
                fontWeight: FontWeight.w700,
                color: C.text,
                letterSpacing: show ? 6 : 7,
              ),
              cursorColor: C.blue,
              decoration: const InputDecoration(border: InputBorder.none, isDense: true, counterText: ''),
              onChanged: (v) {
                if (err != null || _errAll != null) {
                  setState(() {
                    clearErr();
                    _errAll = null;
                  });
                }
                if (v.length == 4) onFull();
              },
              onSubmitted: (_) => _save(),
            ),
          ),
          IconButton(
            onPressed: toggle,
            splashRadius: 18,
            icon: AppIcon(show ? AppIcons.eyeOff : AppIcons.eye, size: 18, color: const Color(0xFF9CA3AF)),
          ),
        ]),
      ),
      if (err != null) _error(err),
    ]);
  }
}
