import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brand_mark.dart';

String suggestedHandle(String name) {
  var base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  base = base.replaceAll(RegExp(r'^_+|_+$'), '');
  if (base.isEmpty) return 'company';
  if (!RegExp(r'^[a-z]').hasMatch(base)) base = 'company_' + base;
  if (base.length > 34) base = base.substring(0, 34);
  if (base.length < 3) base = base.padRight(3, '_');
  return base;
}

class OrganizationForm extends StatefulWidget {
  const OrganizationForm({
    super.key,
    required this.suggest,
    required this.available,
    this.workspaceOnly = false,
    this.initialName = '',
    this.initialHandle = '',
    this.initialUsername = '',
  });
  final Future<String?> Function(String) suggest;
  final Future<bool> Function(String) available;
  final bool workspaceOnly;
  final String initialName, initialHandle, initialUsername;

  @override
  State<OrganizationForm> createState() => _OrganizationFormState();
}

class _OrganizationFormState extends State<OrganizationForm> {
  late final name = TextEditingController(text: widget.initialName);
  late final handle = TextEditingController(text: widget.initialHandle);
  late final username = TextEditingController(text: widget.initialUsername);
  final form = GlobalKey<FormState>();
  Timer? timer;
  int revision = 0;
  bool manual = false;
  String status = '';
  bool taken = false;
  static final handlePattern = RegExp(r'^[a-z][a-z0-9_]{2,39}$');

  @override
  void initState() {
    super.initState();
    manual = widget.initialHandle.isNotEmpty;
    if (manual) scheduleCheck();
  }

  void nameChanged(String value) {
    if (manual) return;
    handle.text = value.trim().isEmpty ? '' : suggestedHandle(value);
    scheduleCheck(suggestName: true);
  }

  void handleChanged(String value) {
    manual = true;
    scheduleCheck();
  }

  void scheduleCheck({bool suggestName = false}) {
    timer?.cancel();
    final current = ++revision;
    final value = handle.text.trim().toLowerCase();
    final company = name.text.trim();
    setState(() {
      taken = false;
      status = value.isEmpty ? '' : 'Checking availabilityâ€¦';
    });
    if (value.isEmpty) return;
    timer = Timer(const Duration(milliseconds: 450), () async {
      try {
        if (suggestName && !manual) {
          final suggestion = await widget.suggest(company);
          if (!mounted || current != revision) return;
          if (suggestion != null) handle.text = suggestion;
        }
        final candidate = handle.text.trim().toLowerCase();
        final free =
            handlePattern.hasMatch(candidate) &&
            await widget.available(candidate);
        if (!mounted || current != revision) return;
        setState(() {
          taken = !free;
          status = free ? 'Available' : 'Unavailable or invalid';
        });
      } catch (_) {
        if (mounted && current == revision) {
          setState(() => status = 'Could not check availability yet');
        }
      }
    });
  }

  void submit() {
    if (!(form.currentState?.validate() ?? false)) return;
    if (taken) return;
    Navigator.pop(context, {
      'name': name.text.trim(),
      'slug': handle.text.trim().toLowerCase(),
      'username': username.text.trim().toLowerCase(),
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [name, handle, username]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Organization setup')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: BrandMark(size: 48),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Set up your organization',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Choose a name and a unique Company ID for your workspace.',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                        labelText: 'Organization name',
                        prefixIcon: Icon(Icons.business_outlined),
                      ),
                      onChanged: nameChanged,
                      validator: (v) =>
                          v == null || v.trim().isEmpty || v.trim().length > 100
                          ? 'Enter a name up to 100 characters'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: handle,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.none,
                      onChanged: handleChanged,
                      decoration: InputDecoration(
                        labelText: 'Company ID',
                        prefixText: '@',
                        helperText: status.isEmpty
                            ? 'Your unique company handle'
                            : status,
                        suffixIcon: IconButton(
                          tooltip: 'Suggest a Company ID',
                          onPressed: () {
                            manual = false;
                            nameChanged(name.text);
                          },
                          icon: const Icon(Icons.auto_awesome),
                        ),
                      ),
                      validator: (v) =>
                          handlePattern.hasMatch((v ?? '').trim().toLowerCase())
                          ? null
                          : 'Use 3–40 letters, numbers or underscores',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: username,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Your username',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) =>
                          RegExp(r'^[a-z0-9_]{3,32}$')
                              .hasMatch((v ?? '').trim().toLowerCase())
                          ? null
                          : 'Use 3–32 letters, numbers or underscores',
                    ),
                    if (taken) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Choose another Company ID.',
                        style: TextStyle(color: colors.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: submit,
                      child: const Text('Create workspace'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
