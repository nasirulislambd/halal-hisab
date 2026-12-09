import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../widgets/glass.dart';
import 'app_lock.dart';
import 'lock_screen.dart';

/// The "App lock" card on the Settings screen.
class LockSettingsCard extends StatefulWidget {
  const LockSettingsCard({super.key, required this.lock});
  final AppLock lock;

  @override
  State<LockSettingsCard> createState() => _LockSettingsCardState();
}

class _LockSettingsCardState extends State<LockSettingsCard> {
  bool _deviceCan = false;

  @override
  void initState() {
    super.initState();
    widget.lock.deviceCanUnlock().then((v) {
      if (mounted) setState(() => _deviceCan = v);
    });
  }

  AppLock get lock => widget.lock;

  /// Asks for the current password (or fingerprint) before changing anything.
  Future<bool> _confirm() async {
    if (!lock.enabled) return true;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => LockScreen(
          lock: lock,
          title: tr('বর্তমান পাসওয়ার্ড দিন', 'Enter your current password'),
          onUnlocked: () => Navigator.of(ctx).pop(true),
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _setPin() async {
    if (!await _confirm() || !mounted) return;
    final pin = await showDialog<String>(context: context, builder: (_) => const _NewPinDialog());
    if (pin == null) return;
    await lock.setPin(pin);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('পাসওয়ার্ড সেট হয়েছে', 'Password set'))),
      );
    }
  }

  Future<void> _toggle(bool on) async {
    if (on) return _setPin();
    if (!await _confirm()) return;
    await lock.turnOff();
    if (mounted) setState(() {});
  }

  Future<void> _toggleDevice(bool on) async {
    if (!await _confirm()) return;
    await lock.setUseDevice(on);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('পাসওয়ার্ড দিয়ে অ্যাপ খোলা', 'Password to open the app'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              tr('অ্যাপ খুললে বা ১ মিনিটের বেশি বাইরে থাকার পর পাসওয়ার্ড চাইবে।',
                  'Asked when the app opens, or after it was away for over 1 minute.'),
            ),
            value: lock.enabled,
            onChanged: _toggle,
          ),
          if (lock.enabled) ...[
            // The web version has no fingerprint / Face ID (only the PIN).
            if (!isWeb)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    isDesktop
                        ? tr('Windows Hello দিয়েও খোলা', 'Also unlock with Windows Hello')
                        : tr('ফিঙ্গারপ্রিন্ট / ফোনের লক দিয়েও খোলা', 'Also unlock with fingerprint / phone lock'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  isDesktop
                      ? (_deviceCan
                            ? tr('কম্পিউটারের ফেস, ফিঙ্গারপ্রিন্ট বা Windows PIN।',
                                'The computer\'s face, fingerprint or Windows PIN.')
                            : tr('আগে Windows Settings → Accounts → Sign-in options-এ Windows Hello চালু করুন।',
                                'Set up Windows Hello first (Windows Settings → Accounts → Sign-in options).'))
                      : _deviceCan
                      ? tr('ফোনের ফিঙ্গারপ্রিন্ট, ফেস বা ফোনের নিজের PIN/প্যাটার্ন।',
                          'The phone\'s fingerprint, face, or its own PIN / pattern.')
                      : tr('আগে ফোনের সেটিংসে স্ক্রিন লক চালু করুন।', 'Set a screen lock in the phone\'s settings first.'),
                ),
                value: lock.useDevice && _deviceCan,
                onChanged: _deviceCan ? _toggleDevice : null,
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.password_rounded),
              title: Text(tr('পাসওয়ার্ড বদলান', 'Change password'), style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: _setPin,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 8),
              child: Text(
                isWeb
                    ? tr('পাসওয়ার্ড ভুলে গেলে এই ওয়েব অ্যাপ খোলা যাবে না, তাই পাসওয়ার্ড মনে রাখুন। (তখন ব্রাউজারের সেটিংসে এই সাইটের ডাটা মুছে আবার Drive সিঙ্ক চালু করলে হিসাব ফিরে আসে।)',
                        'Forgot the password? This web app cannot be opened then, so keep the password safe. (Clearing this site\'s data in the browser settings and turning Drive sync on again brings the data back.)')
                    : tr('পাসওয়ার্ড ভুলে গেলে ফিঙ্গারপ্রিন্ট/ফোনের লক দিয়ে খুলে নতুন পাসওয়ার্ড দিন। দুটোই না থাকলে অ্যাপ খোলা যাবে না, তাই পাসওয়ার্ড মনে রাখুন।',
                        'Forgot the password? Unlock with fingerprint / phone lock and set a new one. Without both, the app cannot be opened, so keep the password safe.'),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NewPinDialog extends StatefulWidget {
  const _NewPinDialog();

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _save() {
    final a = _a.text.trim(), b = _b.text.trim();
    if (!AppLock.validPin(a)) {
      setState(() => _err = tr('৪ থেকে ৮টি অঙ্ক দিন।', 'Use 4 to 8 digits.'));
      return;
    }
    if (a != b) {
      setState(() => _err = tr('দুটো পাসওয়ার্ড মেলেনি।', 'The two passwords do not match.'));
      return;
    }
    Navigator.of(context).pop(a);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String label) => InputDecoration(labelText: label, counterText: '');
    return AlertDialog(
      title: Text(tr('নতুন পাসওয়ার্ড', 'New password')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _a,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: AppLock.maxLength,
            decoration: dec(tr('পাসওয়ার্ড (৪-৮টি অঙ্ক)', 'Password (4-8 digits)')),
          ),
          TextField(
            controller: _b,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: AppLock.maxLength,
            decoration: dec(tr('আবার লিখুন', 'Type it again')),
            onSubmitted: (_) => _save(),
          ),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('বাতিল', 'Cancel'))),
        FilledButton(onPressed: _save, child: Text(tr('সেভ', 'Save'))),
      ],
    );
  }
}
