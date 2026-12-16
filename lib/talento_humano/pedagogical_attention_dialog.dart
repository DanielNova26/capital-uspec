import 'package:flutter/material.dart';

import 'disciplinary_service.dart';

/// Captura pedagógica compartida; el guardado mantiene la empresa del módulo.
class PedagogicalAttentionDialog extends StatefulWidget {
  final DisciplinaryPerson person;
  final Future<void> Function(DateTime date, String reason, String attention)
  onSave;

  const PedagogicalAttentionDialog({
    super.key,
    required this.person,
    required this.onSave,
  });

  @override
  State<PedagogicalAttentionDialog> createState() =>
      _PedagogicalAttentionDialogState();
}

class _PedagogicalAttentionDialogState
    extends State<PedagogicalAttentionDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _attention = TextEditingController();
  DateTime _date = atMidnight(DateTime.now());
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _attention.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_date, _reason.text.trim(), _attention.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'No fue posible guardar. Revisa la conexión y tus permisos e inténtalo de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('Llamado de atención pedagógico'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${widget.person.name} · CC ${widget.person.cedula}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Registro de orientación y mejora. Puede hacerse antes o '
                    'después de un proceso disciplinario y se conserva por separado '
                    'en la carpeta de la persona.',
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _date,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now(),
                            );
                            if (date != null && mounted) {
                              setState(() => _date = date);
                            }
                          },
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                      'Fecha: ${_date.day.toString().padLeft(2, '0')}/'
                      '${_date.month.toString().padLeft(2, '0')}/${_date.year}',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _reason,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Motivo',
                      border: OutlineInputBorder(),
                    ),
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 500,
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Escribe el motivo.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _attention,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Detalle del llamado pedagógico',
                      hintText:
                          'Describe la orientación y los compromisos de mejora.',
                      border: OutlineInputBorder(),
                    ),
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 5000,
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Escribe el llamado pedagógico.'
                        : null,
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Guardar llamado'),
          ),
        ],
      ),
    );
  }
}
