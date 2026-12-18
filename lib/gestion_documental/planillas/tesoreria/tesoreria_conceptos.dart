// Conceptos de entrada (E01…) y salida (S01…) de la empresa activa.
//
// El código lo asigna el servidor al guardar: un concepto que no se guarda
// no consume consecutivo.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

/// Mayúscula sostenida mientras se escribe; sin espacios dobles.
class MayusculaConceptoFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final texto = newValue.text.toUpperCase().replaceAll(RegExp(r'\s{2,}'), ' ').trimLeft();
    final corrimiento = newValue.text.length - texto.length;
    final pos = (newValue.selection.end - corrimiento).clamp(0, texto.length);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: pos),
    );
  }
}

class ConceptosTab extends StatefulWidget {
  const ConceptosTab({super.key, required this.ctx});
  final TesoreriaCtx ctx;

  @override
  State<ConceptosTab> createState() => _ConceptosTabState();
}

class _ConceptosTabState extends State<ConceptosTab> {
  var _verInactivos = false;
  TesoreriaCtx get ctx => widget.ctx;

  Future<void> _concepto({TesoreriaDato? actual, TesoreriaDato? copia, String tipo = 'salida'}) async {
    final r = await editarConceptoTesoreria(context, ctx, actual: actual, copia: copia, tipo: tipo);
    if (r != null && mounted) {
      avisoTesoreria(
        context,
        actual == null ? 'Concepto ${r['codigo']} creado.' : 'Concepto ${r['codigo']} guardado.',
      );
    }
  }

  Widget _grupo(String titulo, String tipo, bool amplia) {
    final lista = ctx.conceptos
        .where((c) => c['tipo'] == tipo && (_verInactivos || c['activo'] != false))
        .toList()
      ..sort((a, b) => '${a['codigo']}'.compareTo('${b['codigo']}'));
    final color = tipo == 'entrada' ? Colors.green.shade700 : Colors.indigo.shade600;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  tipo == 'entrada' ? Icons.south_west : Icons.north_east,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$titulo (${lista.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (ctx.editaPresupuesto)
                  FilledButton.tonalIcon(
                    onPressed: () => _concepto(tipo: tipo),
                    icon: const Icon(Icons.add),
                    label: Text(tipo == 'entrada' ? 'Entrada' : 'Salida'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (lista.isEmpty)
              const VacioTesoreria('Sin conceptos.', icono: Icons.category_outlined)
            else
              PagedListSection<TesoreriaDato>(
                items: lista,
                etiqueta: 'conceptos',
                separator: const Divider(height: 1),
                itemBuilder: (context, c, _) {
                  final activo = c['activo'] != false;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: activo ? 0.12 : 0.04),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${c['codigo']}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: activo ? color : Colors.grey,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    title: Text(
                      '${c['nombre']}',
                      style: TextStyle(color: activo ? null : Colors.grey),
                    ),
                    subtitle: activo ? null : const Text('Inactivo'),
                    trailing: ctx.editaPresupuesto || ctx.puedeEliminar
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (ctx.editaPresupuesto)
                                IconButton(
                                  tooltip: 'Copiar concepto',
                                  icon: const Icon(Icons.content_copy_outlined),
                                  onPressed: () => _concepto(copia: c),
                                ),
                              if (ctx.editaPresupuesto)
                                IconButton(
                                  tooltip: 'Editar concepto',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _concepto(actual: c),
                                ),
                              if (ctx.puedeEliminar)
                                BorrarTesoreria(
                                  onPressed: () => eliminarTesoreria(
                                    context,
                                    ctx,
                                    tipo: 'concepto',
                                    datos: {'id': c['id']},
                                    que: 'el concepto ${c['codigo']} · ${c['nombre']}',
                                    detalle:
                                        'También se borran sus valores de presupuesto. Si está en una '
                                        'planilla vigente no se puede eliminar. ',
                                  ),
                                ),
                            ],
                          )
                        : null,
                    onTap: ctx.editaPresupuesto ? () => _concepto(actual: c) : null,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final amplia = anchoAmplio(c, context);
      final entradas = _grupo('Entradas', 'entrada', amplia);
      final salidas = _grupo('Salidas (erogaciones)', 'salida', amplia);
      return ListView(
        padding: EdgeInsets.all(amplia ? 24 : 16),
        children: [
          EncabezadoTesoreria(
            titulo: 'Conceptos',
            ayuda:
                'Entradas (E01, E02…) y salidas (S01, S02…). El código se '
                'asigna al guardar usando el primer código disponible. El nombre va en '
                'mayúscula. Un concepto inactivo deja de ofrecerse en planillas '
                'y presupuesto, pero conserva su historia. Solo Gerencia '
                'autorizada y Desarrollo crean o editan conceptos.',
            acciones: [
              FilterChip(
                selected: _verInactivos,
                onSelected: (v) => setState(() => _verInactivos = v),
                label: const Text('Ver inactivos'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (amplia)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: entradas),
                const SizedBox(width: 16),
                Expanded(child: salidas),
              ],
            )
          else ...[
            entradas,
            const SizedBox(height: 12),
            salidas,
          ],
        ],
      );
    },
  );
}

/// Crear o editar un concepto. El tipo se elige primero: de él sale el código.
Future<TesoreriaDato?> editarConceptoTesoreria(
  BuildContext context,
  TesoreriaCtx ctx, {
  TesoreriaDato? actual,
  TesoreriaDato? copia,
  String tipo = 'salida',
}) {
  final editando = actual != null;
  var tipoSel = '${actual?['tipo'] ?? copia?['tipo'] ?? tipo}';
  var activo = actual?['activo'] != false;
  final nombreCopia = '${copia?['nombre'] ?? ''}';
  final nombre = TextEditingController(text: editando
      ? '${actual['nombre']}'
      : copia == null
          ? ''
          : '${nombreCopia.characters.take(70)} (COPIA)');
  final form = GlobalKey<FormState>();
  var guardando = false;
  String? error;
  final siguientes = Map<String, dynamic>.from(
    ctx.data['siguientesCodigos'] as Map? ?? const {},
  );
  String codigo() => editando
      ? '${actual['codigo']}'
      : '${siguientes[tipoSel] ?? siguienteCodigoConcepto(tipoSel, ctx.conceptos.map((c) => c['codigo']))}';

  return mostrarFormularioTesoreria<TesoreriaDato>(
    context,
    titulo: editando ? 'Editar concepto' : copia != null ? 'Copiar concepto' : 'Nuevo concepto',
    ancho: 460,
    cuerpo: (dctx, setLocal) => Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'entrada',
                icon: Icon(Icons.south_west),
                label: Text('Entrada'),
              ),
              ButtonSegment(
                value: 'salida',
                icon: Icon(Icons.north_east),
                label: Text('Salida'),
              ),
            ],
            selected: {tipoSel},
            onSelectionChanged: editando
                ? null
                : (s) => setLocal(() => tipoSel = s.first),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Código'),
            child: Row(
              children: [
                Text(
                  codigo(),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
                if (!editando) ...[
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Se confirma al guardar',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: nombre,
            autofocus: !editando,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              MayusculaConceptoFormatter(),
              LengthLimitingTextInputFormatter(80),
            ],
            decoration: const InputDecoration(labelText: 'Nombre del concepto'),
            validator: (v) => nombreConceptoNormalizado(v ?? '').length < 3
                ? 'Escribe el nombre'
                : null,
          ),
          if (editando) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Activo'),
              value: activo,
              onChanged: (v) => setLocal(() => activo = v),
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(dctx).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    acciones: (dctx, setLocal) => [
      TextButton(
        onPressed: guardando ? null : () => Navigator.pop(dctx),
        child: const Text('Cancelar'),
      ),
      FilledButton.icon(
        onPressed: guardando
            ? null
            : () async {
                if (!form.currentState!.validate()) return;
                setLocal(() {
                  guardando = true;
                  error = null;
                });
                try {
                  final r = await ctx.operar('guardarConcepto', {
                    if (editando) 'id': actual['id'],
                    'tipo': tipoSel,
                    'nombre': nombreConceptoNormalizado(nombre.text),
                    'activo': activo,
                  });
                  await ctx.recargar();
                  if (dctx.mounted) Navigator.pop(dctx, r);
                } catch (e) {
                  error = mensajeErrorTesoreria(e);
                } finally {
                  if (dctx.mounted) setLocal(() => guardando = false);
                }
              },
        icon: const Icon(Icons.save_outlined),
        label: const Text('Guardar'),
      ),
    ],
  );
}
