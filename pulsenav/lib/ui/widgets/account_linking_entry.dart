import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/auth_provider.dart';
import 'accessible_control.dart';

/// Account-linking controls (email and password).
///
/// Only the Settings screen and the Caregiver Decks screen (task 7.17) may
/// build this widget. No other screen shows linking controls. Linking keeps
/// the anonymous uid, so existing data stays in place.
class AccountLinkingEntry extends ConsumerStatefulWidget {
  const AccountLinkingEntry({super.key});

  @override
  ConsumerState<AccountLinkingEntry> createState() =>
      _AccountLinkingEntryState();
}

class _AccountLinkingEntryState extends ConsumerState<AccountLinkingEntry> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _linked = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    setState(() => _busy = true);
    final ok = await ref
        .read(linkFailureProvider.notifier)
        .linkEmail(_email.text.trim(), _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _linked = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final failure = ref.watch(linkFailureProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Password'),
        ),
        const SizedBox(height: 8),
        AccessibleControl(
          label: 'Link account',
          fullWidth: true,
          onPressed: _busy ? null : _link,
        ),
        if (failure != null) Text(failure),
        if (_linked) const Text('Account linked'),
      ],
    );
  }
}
