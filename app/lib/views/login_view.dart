import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/session.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class LoginView extends StatefulWidget {
  const LoginView({super.key});
  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final _login = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false, _hide = true;
  String? _err;

  Future<void> _submit() async {
    setState(() { _busy = true; _err = null; });
    try {
      await Session.to.signIn(_login.text.trim(), _pw.text);
    } on ApiError catch (e) {
      setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _server() {
    final c = TextEditingController(text: Api.i.baseUrl);
    Get.dialog(AlertDialog(
      title: Text('server'.tr),
      content: TextField(controller: c, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: 'https://api.example.com')),
      actions: [
        TextButton(onPressed: Get.back, child: Text('cancel'.tr)),
        FilledButton(onPressed: () { Api.i.setBaseUrl(c.text); Get.back(); }, child: Text('save'.tr)),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = Session.to;
    return Backdrop(
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    RoundButton(icon: Icons.dns_outlined, onTap: _server, tooltip: 'server'.tr),
                    const Spacer(),
                    TextButton(onPressed: () => s.setLang(s.lang.value == 'en' ? 'hi' : 'en'), child: Text('language'.tr)),
                    const SizedBox(width: 6),
                    RoundButton(icon: Theme.of(context).brightness == Brightness.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                        onTap: () => s.toggleDark(context)),
                  ]),
                  const SizedBox(height: 40),
                  Container(
                    width: 64, height: 64, alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(22)),
                    child: Icon(Icons.how_to_vote_rounded, color: p.onInk, size: 32),
                  ),
                  const SizedBox(height: 22),
                  Text('welcome'.tr, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontSize: 32)),
                  const SizedBox(height: 6),
                  Text('welcome_sub'.tr, style: TextStyle(color: p.muted, fontSize: 15)),
                  const SizedBox(height: 28),
                  Glass(
                    padding: const EdgeInsets.all(18),
                    child: AutofillGroup(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        TextField(controller: _login, autofillHints: const [AutofillHints.username], keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(hintText: 'login_hint'.tr, prefixIcon: const Icon(Icons.person_outline_rounded))),
                        const SizedBox(height: 12),
                        TextField(controller: _pw, obscureText: _hide, autofillHints: const [AutofillHints.password], onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(hintText: 'password'.tr, prefixIcon: const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                    onPressed: () => setState(() => _hide = !_hide)))),
                        if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: p.coral))),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _busy ? null : _submit,
                            child: _busy ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: p.onInk)) : Text('signin'.tr)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
