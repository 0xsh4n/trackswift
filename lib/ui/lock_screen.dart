// Flutter SDK material API remains in use until a dependency change is approved.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../security/lock_controller.dart';
import 'app_text.dart';
import 'brand_mark.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.controller});
  final LockController controller;
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final fields = List.generate(4, (_) => TextEditingController());
  Role selected = Role.staff;
  String? error;
  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final c = widget.controller;
    setState(() => error = null);
    if (!c.configured) {
      if (fields[0].text != fields[1].text ||
          fields[2].text != fields[3].text) {
        setState(() => error = AppText.mismatch);
        return;
      }
      await c.setup(fields[0].text, fields[2].text);
    } else {
      if (!LockController.validPin(fields[0].text)) {
        setState(() => error = 'Enter 6 to 12 digits.');
        return;
      }
      await c.unlock(selected, fields[0].text);
    }
    if (mounted) {
      for (final field in fields) {
        field.clear();
      }
    }
  }

  Widget pinField(int index, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: fields[index],
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(12),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (_) {
        if (index == (widget.controller.configured ? 0 : 3) &&
            !widget.controller.busy)
          submit();
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.failed) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(c.message ?? AppText.storageError),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [BrandMark(), SizedBox(width: 10), Text(AppText.app)],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    c.configured ? AppText.unlock : AppText.setup,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 16),
                  if (!c.configured) ...[
                    const Text(AppText.setupHelp),
                    const SizedBox(height: 16),
                    pinField(0, AppText.ownerPin),
                    pinField(1, AppText.confirmOwner),
                    pinField(2, AppText.staffPin),
                    pinField(3, AppText.confirmStaff),
                  ] else ...[
                    const Text(AppText.chooseRole),
                    const SizedBox(height: 8),
                    SegmentedButton<Role>(
                      segments: const [
                        ButtonSegment(
                          value: Role.staff,
                          label: Text(AppText.staff),
                        ),
                        ButtonSegment(
                          value: Role.owner,
                          label: Text(AppText.owner),
                        ),
                      ],
                      selected: {selected},
                      onSelectionChanged: c.busy
                          ? null
                          : (value) => setState(() {
                              selected = value.first;
                              fields[0].clear();
                              error = null;
                            }),
                    ),
                    const SizedBox(height: 16),
                    pinField(0, AppText.pin),
                  ],
                  if (error != null || c.message != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        error ?? c.message!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (c.waitSeconds > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('Try again in ${c.waitSeconds} seconds.'),
                    ),
                  FilledButton(
                    onPressed: c.busy || c.waitSeconds > 0 ? null : submit,
                    child: Text(c.configured ? AppText.unlock : AppText.create),
                  ),
                  if (c.configured &&
                      selected == Role.owner &&
                      c.biometricEnabled)
                    TextButton(
                      onPressed: c.busy || c.waitSeconds > 0
                          ? null
                          : () => c.biometric(enable: false),
                      child: const Text(AppText.useBiometric),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
