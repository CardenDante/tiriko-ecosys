import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../widgets.dart';

/// Sets a new PIN (after login) or unlocks the app with PIN / fingerprint.
class PinScreen extends StatefulWidget {
  const PinScreen({super.key, required this.setup});
  final bool setup;
  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  static const length = 4;
  String _pin = '';
  String? _first;
  String? _message;
  bool _busy = false;
  bool _canBio = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<Auth>();
    auth.canUseBiometrics.then((v) {
      if (!mounted) return;
      setState(() => _canBio = v);
      if (!widget.setup && v && auth.biometricEnabled) auth.unlockWithBiometric();
    });
  }

  Future<void> _digit(String d) async {
    if (_busy || _pin.length >= length) return;
    setState(() => _pin += d);
    if (_pin.length < length) return;

    final auth = context.read<Auth>();
    if (widget.setup) {
      if (_first == null) {
        setState(() {
          _first = _pin;
          _pin = '';
          _message = 'Enter the same PIN again';
        });
      } else if (_first == _pin) {
        var bio = false;
        if (_canBio) {
          bio = await confirm(context, 'Use fingerprint?', 'Unlock Tiriko with your fingerprint or face as well as the PIN.',
              action: 'Use it');
        }
        await auth.setPin(_pin, useBiometric: bio);
      } else {
        setState(() {
          _first = null;
          _pin = '';
          _message = 'The PINs did not match. Choose a PIN';
        });
      }
    } else {
      setState(() => _busy = true);
      final ok = await auth.unlockWithPin(_pin);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pin = '';
        if (!ok) _message = 'Wrong PIN. ${auth.pinTriesLeft} tries left';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<Auth>();
    final title = widget.setup ? (_first == null ? 'Choose a $length-digit PIN' : 'Confirm your PIN') : 'Enter your PIN';

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const Spacer(),
          Text('Hello ${auth.user?['name'] ?? ''}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: navy)),
          const SizedBox(height: 8),
          Text(_message ?? title, style: TextStyle(color: navy.withValues(alpha: .7))),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              length,
              (i) => Container(
                margin: const EdgeInsets.all(8),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? teal : Colors.transparent,
                    border: Border.all(color: teal, width: 2)),
              ),
            ),
          ),
          const Spacer(),
          for (final row in [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['bio', '0', 'del']
          ])
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: row.map((k) {
                Widget child;
                VoidCallback? onTap;
                if (k == 'del') {
                  child = const Icon(Icons.backspace_outlined);
                  onTap = () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1));
                } else if (k == 'bio') {
                  final show = !widget.setup && _canBio && auth.biometricEnabled;
                  child = show ? const Icon(Icons.fingerprint, size: 32) : const SizedBox();
                  onTap = show ? () => auth.unlockWithBiometric() : null;
                } else {
                  child = Text(k, style: const TextStyle(fontSize: 26, color: navy));
                  onTap = () => _digit(k);
                }
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onTap,
                    child: SizedBox(width: 72, height: 72, child: Center(child: child)),
                  ),
                );
              }).toList(),
            ),
          TextButton(onPressed: () => auth.logout(), child: const Text('Log out')),
          const SizedBox(height: 12),
        ]),
      ),
    );
  }
}
