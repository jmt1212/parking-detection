import 'package:flutter/material.dart';

import '../api.dart';
import '../common.dart';
import '../theme.dart';
import '../widgets/petra.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.authenticate(_username.text, _password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PetraShell(
      onBack: () => Navigator.pop(context),
      backTooltip: 'Kembali',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            children: [
              const SizedBox(height: 20),
              const PageHeading(
                title: 'Masuk sebagai admin',
                subtitle: 'Gunakan akun admin untuk mengelola parkir kampus.',
                center: true,
              ),
              const SizedBox(height: 28),
              Panel(
                child: Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _username,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'Nama pengguna'),
                          validator: (v) => (v ?? '').trim().isEmpty ? 'Masukkan nama pengguna.' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          obscureText: _obscure,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Kata sandi',
                            suffixIcon: IconButton(
                              tooltip: _obscure ? 'Tampilkan kata sandi' : 'Sembunyikan kata sandi',
                              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: (v) => (v ?? '').isEmpty ? 'Masukkan kata sandi.' : null,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(_error!, style: const TextStyle(color: Pk.error)),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Memproses…' : 'Masuk')),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminLoginButton extends StatelessWidget {
  const AdminLoginButton({super.key});

  @override
  Widget build(BuildContext context) {
    return HeaderButton(
      label: 'Masuk sebagai admin',
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage())),
    );
  }
}
