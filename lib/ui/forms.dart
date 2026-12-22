// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.value = '',
    this.options,
    this.secret = false,
    this.password = false,
    this.number = false,
    this.date = false,
    this.optional = false,
  });
  final String key, label, value;
  final List<String>? options;
  final bool secret, password, number, date, optional;
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Future<Map<String, String>?> showFields(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
) => showDialog<Map<String, String>>(
  context: context,
  builder: (_) => FieldsDialog(title, fields),
);

class FieldsDialog extends StatefulWidget {
  const FieldsDialog(this.title, this.fields, {super.key});
  final String title;
  final List<FieldSpec> fields;
  @override
  State<FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<FieldsDialog> {
  late final values = {
    for (final f in widget.fields)
      f.key: f.value.isNotEmpty ? f.value : (f.options?.firstOrNull ?? ''),
  };
  String? error;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in widget.fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: f.options != null
                    ? DropdownButtonFormField<String>(
                        initialValue: values[f.key],
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: f.label,
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final o in f.options!)
                            DropdownMenuItem(
                              value: o,
                              child: Text(o, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() => values[f.key] = v!),
                      )
                    : f.date
                    ? OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate:
                                DateTime.tryParse(values[f.key]!) ??
                                DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null && mounted)
                            setState(() => values[f.key] = isoDate(picked));
                        },
                        child: Text('${f.label}  ${values[f.key]}'),
                      )
                    : TextFormField(
                        initialValue: values[f.key],
                        obscureText: f.secret || f.password,
                        autocorrect: !f.secret && !f.password,
                        keyboardType: f.number
                            ? const TextInputType.numberWithOptions(
                                decimal: true,
                              )
                            : TextInputType.text,
                        inputFormatters: f.secret
                            ? [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(12),
                              ]
                            : null,
                        decoration: InputDecoration(
                          labelText: f.label,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (v) => values[f.key] = v,
                      ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (widget.fields.any(
            (f) => !f.optional && values[f.key]!.trim().isEmpty,
          )) {
            setState(() => error = 'Complete all required fields.');
            return;
          }
          Navigator.pop(context, {
            for (final f in widget.fields)
              f.key: f.password ? values[f.key]! : values[f.key]!.trim(),
          });
        },
        child: const Text('Save'),
      ),
    ],
  );
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String text,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;
