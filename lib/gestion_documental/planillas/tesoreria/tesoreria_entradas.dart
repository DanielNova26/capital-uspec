import 'dart:math';

import 'package:flutter/material.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

class EntradasTab extends StatefulWidget {
  const EntradasTab({super.key, required this.ctx});
  final TesoreriaCtx ctx;

  @override
  State<EntradasTab> createState() => _EntradasTabState();
}

class _EntradasTabState extends State<EntradasTab> {
  final _form = GlobalKey<FormState>();
  final _valor = TextEditingController();
  final _numero = TextEditingController();
  final _referencia = TextEditingController();
  final _observacion = TextEditingController();
  final _aleatorio = Random.secure();
  String? _concepto;
  late String _fecha = widget.ctx.hoyIso;
  String? _error;
  bool _guardando = false;
  TesoreriaDato? _solicitud;

  @override
  void dispose() {
    _valor.dispose();
    _numero.dispose();
    _referencia.dispose();
    _observacion.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_guardando ||
        !widget.ctx.registraEjecutado ||
        !_form.currentState!.validate()) {
      return;
    }
    final ctx = widget.ctx;
    final datos = <String, dynamic>{
      'conceptoId': _concepto,
      'numeroRecibo': _numero.text.trim(),
      'fecha': _fecha,
      'valorCentavos': centavosDesdeTexto(_valor.text),
      'referencia': _referencia.text.trim(),
      'observacion': _observacion.text.trim(),
    };
    final anterior = _solicitud;
    _solicitud = {
      ...datos,
      'solicitudId':
          anterior != null &&
              datos.entries.every((e) => anterior[e.key] == e.value)
          ? anterior['solicitudId']
          : List.generate(
              4,
              (_) => _aleatorio.nextInt(1 << 30).toRadixString(16),
            ).join('-'),
    };
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await ctx.operar('registrarEntrada', _solicitud!);
      if (!mounted) return;
      _valor.clear();
      _numero.clear();
      _referencia.clear();
      _observacion.clear();
      _solicitud = null;
      avisoTesoreria(context, 'Recibo de caja registrado.');
      await ctx.recargar();
    } catch (e) {
      if (mounted) setState(() => _error = mensajeErrorTesoreria(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _nuevo() {
    if (_guardando) return;
    setState(() {
      _form.currentState?.reset();
      _concepto = null;
      _fecha = widget.ctx.hoyIso;
      _valor.clear();
      _numero.clear();
      _referencia.clear();
      _observacion.clear();
      _solicitud = null;
      _error = null;
    });
    FocusScope.of(context).unfocus();
  }

  Widget _formulario(List<TesoreriaDato> conceptos) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey(_concepto),
              initialValue: _concepto,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Concepto de entrada',
              ),
              items: [
                for (final c in conceptos)
                  DropdownMenuItem(
                    value: '${c['id']}',
                    child: Text(
                      '${c['codigo']} · ${c['nombre']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _guardando ? null : (id) => _concepto = id,
              validator: (id) => conceptos.any((c) => c['id'] == id)
                  ? null
                  : 'Selecciona un concepto activo',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _numero,
              enabled: !_guardando,
              decoration: const InputDecoration(labelText: 'Número de recibo',
                helperText: 'Referencia del comprobante de caja'),
              maxLength: 50,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _guardando
                  ? null
                  : () async {
                      final fecha = await elegirFechaTesoreria(
                        context,
                        _fecha,
                        ultima: widget.ctx.hoy,
                      );
                      if (mounted && fecha != null) {
                        setState(() => _fecha = fecha);
                      }
                    },
              icon: const Icon(Icons.event_outlined),
              label: Text('Fecha de ingreso · ${fechaCorta(_fecha)}'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _valor,
              enabled: !_guardando,
              decoration: const InputDecoration(
                labelText: 'Valor recibido',
                prefixText: r'$ ',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: formatoPesosTesoreria,
              validator: (v) => (centavosDesdeTexto(v ?? '') ?? 0) > 0
                  ? null
                  : 'Escribe un valor mayor que cero',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _referencia,
              enabled: !_guardando,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Referencia del ingreso (opcional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _observacion,
              enabled: !_guardando,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Observación (opcional)',
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: const Icon(Icons.check),
              label: Text(_guardando ? 'Guardando…' : 'Registrar recibo'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _historial(bool amplia) {
    final ctx = widget.ctx;
    final entradas = ctx.entradas
      ..sort((a, b) => '${b['fecha']}'.compareTo('${a['fecha']}'));
    final mes = periodoDe(ctx.hoy);
    final totalMes = sumaCentavos(
      entradas.where((e) => '${e['fecha']}'.startsWith(mes)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KpiTesoreria(
          titulo: 'Recibos registrados · ${mesLargo(mes)}',
          valor: copTesoreria(totalMes),
          icono: Icons.south_west,
          ancho: double.infinity,
        ),
        const SizedBox(height: 12),
        Text(
          'Historial de recibos',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (entradas.isEmpty)
          const VacioTesoreria('Aún no hay recibos registrados.')
        else if (amplia)
          tablaHorizontal(
            PagedDataTable(
              etiqueta: 'recibos',
              tabla: DataTable(
                columns: const [
                  DataColumn(label: Text('Número de recibo')),
                  DataColumn(label: Text('Fecha')),
                  DataColumn(label: Text('Concepto')),
                  DataColumn(label: Text('Valor'), numeric: true),
                  DataColumn(label: Text('Referencia y observación')),
                ],
                rows: [
                  for (final e in entradas)
                    DataRow(
                      cells: [
                        DataCell(Text('${e['numeroRecibo'] ?? ''}')),
                        DataCell(Text(fechaCorta(e['fecha']))),
                        DataCell(Text(ctx.nombreConcepto(e['conceptoId']))),
                        DataCell(Text(copTesoreria(e['valorCentavos']))),
                        DataCell(Text(_detalle(e))),
                      ],
                    ),
                ],
              ),
            ),
          )
        else
          PagedListSection<TesoreriaDato>(
            items: entradas,
            etiqueta: 'recibos',
            itemBuilder: (context, e, _) => Card(
              child: ListTile(
                title: Text(ctx.nombreConcepto(e['conceptoId'])),
                subtitle: Text(
                  [
                    '${fechaCorta(e['fecha'])} · ${copTesoreria(e['valorCentavos'])}',
                    if (_detalle(e).isNotEmpty) _detalle(e),
                  ].join('\n'),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _detalle(TesoreriaDato entrada) => [
    if ('${entrada['numeroRecibo'] ?? ''}'.isNotEmpty) 'Recibo ${entrada['numeroRecibo']}',
    '${entrada['referencia'] ?? ''}',
    '${entrada['observacion'] ?? ''}',
  ].where((s) => s.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final amplia = anchoAmplio(c, context);
      final conceptos = widget.ctx.conceptosActivos('entrada');
      final formulario = !widget.ctx.registraEjecutado
          ? null
          : conceptos.isEmpty
          ? const VacioTesoreria(
              'Crea un concepto de entrada para registrar ingresos.',
            )
          : _formulario(conceptos);
      final historial = _historial(amplia);
      return ListView(
        padding: EdgeInsets.all(amplia ? 24 : 16),
        children: [
          EncabezadoTesoreria(
            titulo: 'Recibo de caja',
            ayuda:
                'Registra ingresos recibidos. El valor suma al ejecutado del mes de ingreso.',
            acciones: [
              if (widget.ctx.registraEjecutado) OutlinedButton.icon(
                onPressed: _guardando ? null : _nuevo,
                icon: const Icon(Icons.add), label: const Text('Nuevo'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (amplia && formulario != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 340, child: formulario),
                const SizedBox(width: 16),
                Expanded(child: historial),
              ],
            )
          else ...[
            if (formulario != null) ...[formulario, const SizedBox(height: 12)],
            historial,
          ],
        ],
      );
    },
  );
}
