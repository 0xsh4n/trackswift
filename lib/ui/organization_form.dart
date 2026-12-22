import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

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
  final email = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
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
      status = value.isEmpty ? '' : 'Checking availability…';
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
      if (!widget.workspaceOnly) 'email': email.text.trim(),
      if (!widget.workspaceOnly) 'password': password.text,
      if (!widget.workspaceOnly) 'confirm': confirm.text,
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in [name, handle, username, email, password, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.workspaceOnly ? 'Set up organization' : 'Create organization',
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Organization name',
                ),
                onChanged: nameChanged,
                validator: (v) =>
                    v == null || v.trim().isEmpty || v.trim().length > 100
                    ? 'Enter a name up to 100 characters'
                    : null,
              ),
              TextFormField(
                controller: handle,
                autocorrect: false,
                textCapitalization: TextCapitalization.none,
                onChanged: handleChanged,
                decoration: InputDecoration(
                  labelText: 'Company ID',
                  prefixText: '@',
                  helperText: status.isEmpty
                      ? 'Your unique public handle'
                      : status,
                  suffixIcon: IconButton(
                    tooltip: 'Suggest a handle',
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
              TextFormField(
                controller: username,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Your username'),
                validator: (v) =>
                    RegExp(r'^[a-z0-9_]{3,32}$')
                        .hasMatch((v ?? '').trim().toLowerCase())
                    ? null
                    : 'Use 3–32 letters, numbers or underscores',
              ),
              if (!widget.workspaceOnly) ...[
                TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (v) =>
                      RegExp(r'^[^ @]+@[^ @]+\.[^ @]+$')
                          .hasMatch((v ?? '').trim())
                      ? null
                      : 'Enter a valid email',
                ),
                TextFormField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                  validator: (v) => (v ?? '').length >= 8
                      ? null
                      : 'Use at least 8 characters',
                ),
                TextFormField(
                  controller: confirm,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                  validator: (v) =>
                      v == password.text ? null : 'Passwords must match',
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const Text('Continue')),
    ],
  );
}
