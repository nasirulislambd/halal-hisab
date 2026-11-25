import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';
import 'pc_server.dart';

/// 3-dot menu > "Use from PC": switch on the small server and show the address
/// and code to type on the computer.
class PcScreen extends StatefulWidget {
  const PcScreen({super.key});

  @override
  State<PcScreen> createState() => _PcScreenState();
}

class _PcScreenState extends State<PcScreen> {
  static const _screen = MethodChannel('halal_hisab/screen');
  PcServer? _server;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_server != null) return;
    _server = PcServer.of(AppScope.read(context))..addListener(_changed);
    _keepScreenOn(_server!.running);
  }

  @override
  void dispose() {
    _server?.removeListener(_changed);
    _keepScreenOn(false);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _keepScreenOn(_server!.running);
    setState(() {});
  }

  /// While the server runs and this screen is open, the phone screen stays on,
  /// so Android does not put the app to sleep in the middle of PC work.
  void _keepScreenOn(bool on) {
    _screen.invokeMethod('keepOn', {'on': on}).catchError((_) => null);
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    if (on) {
      await _server!.start();
    } else {
      await _server!.stop();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _server!;
    final scheme = Theme.of(context).colorScheme;
    return GlassPage(
      title: tr('পিসি থেকে ব্যবহার', 'Use from PC'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          SoftCard(
            padding: const EdgeInsets.fromLTRB(18, 8, 10, 8),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr('পিসি থেকে ব্যবহার চালু', 'Use from PC'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              subtitle: Text(
                s.running
                    ? tr('চালু আছে। একই WiFi-তে থাকা কম্পিউটার থেকে খুলুন।', 'On. Open it from a computer on the same WiFi.')
                    : tr('বন্ধ। চালু করলে একই WiFi-র কম্পিউটারের ব্রাউজারে হিসাব দেখা ও লেখা যাবে।',
                        'Off. Turn on to see and add entries in a browser on a computer on the same WiFi.'),
              ),
              value: s.running,
              onChanged: _busy ? null : _toggle,
            ),
          ),
          if (!s.running && s.error != null) ...[
            const SizedBox(height: 12),
            _notice(
              context,
              Icons.wifi_find_rounded,
              s.error == 'no_wifi'
                  ? tr('ফোন কোনো WiFi-তে যুক্ত নেই। আগে WiFi চালু করুন (অথবা ফোনের হটস্পট চালু করে কম্পিউটার সেটাতে যুক্ত করুন)।',
                      'The phone is not on a WiFi network. Connect to WiFi first (or turn on the phone\'s hotspot and connect the computer to it).')
                  : tr('সার্ভার চালু করা গেল না। একটু পরে আবার চেষ্টা করুন।', 'Could not start. Please try again in a moment.'),
            ),
          ],
          if (s.running) ...[
            SectionLabel(tr('কম্পিউটারের ব্রাউজারে লিখুন', 'Type this in the computer\'s browser')),
            Glass(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          s.url.replaceFirst('http://', ''),
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 0.2),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('কপি', 'Copy'),
                        icon: const Icon(Icons.copy_rounded),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: s.url));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(tr('ঠিকানা কপি হয়েছে', 'Address copied'))),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('পেয়ারিং কোড', 'Pairing code'),
                    style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final d in s.code.split(''))
                        Container(
                          width: 54,
                          height: 64,
                          margin: const EdgeInsets.only(right: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: AppColors.greenGradient,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            d,
                            style: const TextStyle(
                              color: AppColors.logoLime,
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(
                        s.pairedCount > 0 ? Icons.computer_rounded : Icons.hourglass_empty_rounded,
                        size: 20,
                        color: AppColors.credit(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.pairedCount > 0
                              ? tr('${nd(s.pairedCount)}টি কম্পিউটার যুক্ত', s.pairedCount == 1 ? '1 computer connected' : '${s.pairedCount} computers connected')
                              : tr('কম্পিউটারের অপেক্ষায়…', 'Waiting for a computer…'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: s.resetCode,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        label: Text(tr('নতুন কোড', 'New code')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          SectionLabel(tr('কীভাবে', 'How it works')),
          SoftCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _step(context, 1, tr('ফোন আর কম্পিউটার একই WiFi-তে রাখুন।', 'Keep the phone and the computer on the same WiFi.')),
                _step(context, 2, tr('উপরের সুইচ চালু করুন।', 'Turn on the switch above.')),
                _step(
                  context,
                  3,
                  tr('কম্পিউটারের ব্রাউজারে (Chrome/Edge) ঠিকানাটি লিখুন, তারপর ৪ অঙ্কের কোড দিন।',
                      'In the computer\'s browser (Chrome/Edge), type the address, then the 4-digit code.'),
                ),
                _step(
                  context,
                  4,
                  tr('কাজের সময় এই স্ক্রিন খোলা রাখুন। কাজ শেষে সুইচ বন্ধ করুন।',
                      'Keep this screen open while you work. Turn the switch off when you are done.'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _notice(
            context,
            Icons.lock_outline_rounded,
            tr(
              'সব হিসাব ফোনেই থাকে, কম্পিউটারে কিছু জমা থাকে না। শুধু আপনার বাসার WiFi-র ভেতরে কাজ করে, ইন্টারনেটে কখনো যায় না। সুইচ বন্ধ করলে, অ্যাপ বন্ধ করলে বা ৩০ মিনিট ব্যবহার না হলে নিজে থেকে বন্ধ হয়ে যায়।',
              'All data stays on the phone; nothing is saved on the computer. It works only inside your own WiFi and never goes to the internet. It stops when you turn it off, close the app, or after 30 minutes without use.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(BuildContext context, int n, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.brandGreen.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Text(
            nd(n),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.credit(context)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.4))),
      ],
    ),
  );

  Widget _notice(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.credit(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.45)),
          ),
        ],
      ),
    );
  }
}
