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
  final _confirmation = TextEditingController();
  bool _signup = false;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _switchMode() {
    _form.currentState?.reset();
    _password.clear();
    _confirmation.clear();
    setState(() {
      _signup = !_signup;
      _obscure = true;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.authenticate(_username.text, _password.text, signup: _signup);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PetraShell(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            children: [
              const SizedBox(height: 20),
              PageHeading(
                title: _signup ? 'Buat akun' : 'Masuk ke PetraPark',
                subtitle: _signup
                    ? 'Daftar untuk melihat ketersediaan lot parkir kampus.'
                    : 'Masuk untuk memantau parkir kampus.',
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
                          autofillHints: [_signup ? AutofillHints.newPassword : AutofillHints.password],
                          textInputAction: _signup ? TextInputAction.next : TextInputAction.done,
                          onFieldSubmitted: (_) { if (!_signup) _submit(); },
                          decoration: InputDecoration(
                            labelText: 'Kata sandi',
                            helperText: _signup ? 'Gunakan 8–128 karakter.' : null,
                            suffixIcon: IconButton(
                              tooltip: _obscure ? 'Tampilkan kata sandi' : 'Sembunyikan kata sandi',
                              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: (v) => (v ?? '').isEmpty ? 'Masukkan kata sandi.' : null,
                        ),
                        if (_signup) ...[
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _confirmation,
                            obscureText: _obscure,
                            decoration: const InputDecoration(labelText: 'Ulangi kata sandi'),
                            onFieldSubmitted: (_) => _submit(),
                            validator: (v) => v != _password.text ? 'Kata sandi tidak cocok.' : null,
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(_error!, style: const TextStyle(color: Pk.error)),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: Text(_busy ? 'Memproses…' : _signup ? 'Daftar' : 'Masuk'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _busy ? null : _switchMode,
                child: Text(_signup ? 'Sudah punya akun? Masuk' : 'Belum punya akun? Daftar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
