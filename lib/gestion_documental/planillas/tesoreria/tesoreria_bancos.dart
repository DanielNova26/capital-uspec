import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_listado.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

class BancosTesoreriaTab extends StatelessWidget {
  const BancosTesoreriaTab({super.key, required this.ctx});
  final TesoreriaCtx ctx;

  Future<void> _editar(BuildContext context, [TesoreriaDato? banco]) async {
    final campos = {
      for (final nombre in [
        'codigo',
        'codigoSuperfinanciera',
        'nombreBanco',
        'nombreInterno',
        'numeroCuenta',
      ])
        nombre: TextEditingController(text: '${banco?[nombre] ?? ''}'),
    };
    final form = GlobalKey<FormState>();
    var tipo = '${banco?['tipoCuenta'] ?? '2'}';
    var activo = banco?['activo'] != false;
    var guardando = false;
    String? error;
    final guardado = await mostrarFormularioTesoreria<bool>(
      context,
      titulo: banco == null ? 'Nuevo banco emisor' : 'Editar banco emisor',
      cuerpo: (dctx, cambiar) => Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (clave, etiqueta, limite, numerico) in const [
              ('codigo', 'Código interno', 30, false),
              ('codigoSuperfinanciera', 'Código Superfinanciera', 4, true),
              ('nombreBanco', 'Nombre del banco', 100, false),
              ('nombreInterno', 'Nombre interno de la cuenta', 100, false),
              ('numeroCuenta', 'Número de cuenta', 34, true),
            ]) ...[
              TextFormField(
                controller: campos[clave],
                enabled: !guardando,
                maxLength: limite,
                keyboardType: numerico
                    ? TextInputType.number
                    : TextInputType.text,
                inputFormatters: numerico
                    ? [FilteringTextInputFormatter.digitsOnly]
                    : null,
                decoration: InputDecoration(
                  labelText: etiqueta,
                  counterText: '',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Completa $etiqueta' : null,
              ),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: tipo,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tipo de cuenta'),
              items: [
                for (final t in kTiposCuentaTercero.entries)
                  DropdownMenuItem(value: t.key, child: Text(t.value)),
              ],
              onChanged: guardando ? null : (v) => tipo = v ?? tipo,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Activo para nuevas planillas'),
              value: activo,
              onChanged: guardando ? null : (v) => cambiar(() => activo = v),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(dctx).colorScheme.error),
              ),
          ],
        ),
      ),
      acciones: (dctx, cambiar) => [
        TextButton(
          onPressed: guardando ? null : () => Navigator.pop(dctx),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.save_outlined),
          label: Text(guardando ? 'Guardando…' : 'Guardar banco'),
          onPressed: guardando
              ? null
              : () async {
                  if (form.currentState?.validate() != true) return;
                  cambiar(() {
                    guardando = true;
                    error = null;
                  });
                  try {
                    await ctx.operar('guardarBanco', {
                      if (banco != null) 'id': banco['id'],
                      for (final campo in campos.entries)
                        campo.key: campo.value.text.trim(),
                      'tipoCuenta': tipo,
                      'activo': activo,
                    });
                    await ctx.recargar();
                    if (dctx.mounted) Navigator.pop(dctx, true);
                  } catch (e) {
                    if (dctx.mounted) {
                      cambiar(() => error = mensajeErrorTesoreria(e));
                    }
                  } finally {
                    if (dctx.mounted) cambiar(() => guardando = false);
                  }
                },
        ),
      ],
    );
    if (guardado == true && context.mounted) {
      avisoTesoreria(context, 'Banco guardado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bancos = ctx.filas('bancos')
      ..sort((a, b) => '${a['codigo']}'.compareTo('${b['codigo']}'));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        EncabezadoTesoreria(
          titulo: 'Bancos emisores',
          ayuda:
              'Cuentas bancarias de esta empresa para preparar sus planillas. Cada cuenta tiene un código y un nombre interno.',
          acciones: [
            if (ctx.puedeOperar)
              FilledButton.icon(
                onPressed: () => _editar(context),
                icon: const Icon(Icons.add),
                label: const Text('Nuevo banco'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (bancos.isEmpty)
          const VacioTesoreria('Registra las cuentas bancarias de la empresa.'),
        PagedListSection<TesoreriaDato>(
          items: bancos,
          etiqueta: 'bancos',
          barraArriba: true,
          itemBuilder: (context, b, _) => Card(
            child: ListTile(
              onTap: ctx.puedeOperar ? () => _editar(context, b) : null,
              title: TextoCeldaTesoreria(
                '${b['codigo']} · ${b['nombreInterno']}',
              ),
              subtitle: Text(
                '${b['nombreBanco']} · Código ${b['codigoSuperfinanciera']}\n'
                '${kTiposCuentaTercero['${b['tipoCuenta']}'] ?? 'Completar tipo de cuenta'} · ${b['numeroCuenta'] ?? ''}'
                '${b['activo'] == false ? '\nInactivo' : ''}',
              ),
              trailing: ctx.puedeOperar
                  ? const Icon(Icons.edit_outlined)
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}
