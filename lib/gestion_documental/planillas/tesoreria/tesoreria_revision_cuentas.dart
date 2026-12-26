import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';

import '../../../widgets/paged_list.dart';
import 'tesoreria_excel.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';
import 'tesoreria_widgets.dart';

String _clave(TesoreriaDato f) =>
    "${f['nit']}|${'${f['factura']}'.toUpperCase().replaceAll(RegExp(r'\s+'), '')}";

Future<List<TesoreriaDato>?> revisarFacturasTesoreria(
  BuildContext context,
  ImportacionTesoreria importacion, {
  required List<TesoreriaDato> cuentas,
  required List<TesoreriaDato> terceros,
  List<TesoreriaDato> centros = const [],
}) {
  final registradas = {for (final f in cuentas) _clave(f): f};
  final porNit = {for (final t in terceros) t['documento']: t};
  final filas = importacion.filas.map(TesoreriaDato.from).toList();
  final omitidas = <String>{};
  final centrosConocidos = {
    for (final c in centros)
      for (final v in [c['id'], c['centroId'], c['codigo'], c['nombre'], '${c['codigo']}${c['nombre']}'])
        normalizarTesoreria(v),
  };
  bool centroSinMaestro(TesoreriaDato f) {
    final centro = normalizarTesoreria(f['centroCosto']);
    return centros.isNotEmpty && centro.isNotEmpty && !centrosConocidos.contains(centro);
  }


  List<TesoreriaDato> seleccion() => filas
      .where(
        (f) =>
            !registradas.containsKey(_clave(f)) &&
            !omitidas.contains(_clave(f)) &&
            f['errorValor'] == null &&
            _nombre(f, porNit).isNotEmpty,
      )
      .toList();

  String observacion(TesoreriaDato f) {
    final actual = registradas[_clave(f)];
    final notas = <String>[
      if (actual != null) 'Ya registrada. Se conserva la factura existente.',
      if (actual != null &&
          actual['valorFacturaCentavos'] != f['valorFacturaCentavos'])
        "Valor registrado ${copTesoreria(actual['valorFacturaCentavos'])} · Excel ${copTesoreria(f['valorFacturaCentavos'])}.",
      if (actual != null && actual['saldoCentavos'] != f['saldoCentavos'])
        "Saldo registrado ${copTesoreria(actual['saldoCentavos'])} · Excel ${copTesoreria(f['saldoCentavos'])}.",
      if (actual != null && actual['vencimiento'] != f['vencimiento'])
        "Vencimiento registrado ${fechaCorta(actual['vencimiento'])} · Excel ${fechaCorta(f['vencimiento'])}.",
      if (actual == null && _nombre(f, porNit).isEmpty)
        'Falta el nombre del tercero. Corrige el Excel.',
      if (actual == null && centroSinMaestro(f))
        "El centro de costo ${f['centroCosto']} no está en el maestro. Se guarda como está escrito.",
      if (f['errorValor'] != null) '${f['errorValor']}',
      if (f['observacion'] case final String nota when nota.isNotEmpty) nota,
    ];
    return notas.join('\n');
  }

  return showDialog<List<TesoreriaDato>>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dctx, actualizar) {
        final tema = Theme.of(dctx);
        final compacta = MediaQuery.sizeOf(dctx).width < 720;
        final lista = seleccion();

        Widget acciones(TesoreriaDato f, {required bool amplia}) {
          final clave = _clave(f);
          if (registradas.containsKey(clave)) return const SizedBox.shrink();
          final omitida = omitidas.contains(clave);
          final etiqueta = omitida ? 'Incluir factura' : 'Omitir factura';
          void alternar() => actualizar(() {
            if (!omitidas.remove(clave)) omitidas.add(clave);
          });
          Future<void> corregir() async {
            final correccion = await _corregir(dctx, f);
            if (dctx.mounted && correccion != null) {
              actualizar(() => f.addAll(correccion));
            }
          }

          final icono = Icon(
            omitida ? Icons.add_circle_outline : Icons.remove_circle_outline,
          );
          const corregirAyuda = 'Corregir valor y registrar observación';
          if (amplia) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(tooltip: etiqueta, icon: icono, onPressed: alternar),
                IconButton(
                  tooltip: corregirAyuda,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: corregir,
                ),
              ],
            );
          }
          return Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: alternar,
                icon: icono,
                label: Text(etiqueta),
              ),
              Tooltip(
                message: corregirAyuda,
                child: TextButton.icon(
                  onPressed: corregir,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Corregir valor'),
                ),
              ),
            ],
          );
        }

        Widget etiquetaFactura(TesoreriaDato f) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${f['factura']} · fila ${f['filaExcel']}',
              style: tema.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(_nombre(f, porNit)),
            Text(
              "${f['nit']} · Vence ${fechaCorta(f['vencimiento'])}",
              style: tema.textTheme.bodySmall,
            ),
          ],
        );

        Widget importe(String campo, TesoreriaDato f) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(_importe(f[campo]), style: tema.textTheme.bodyMedium),
        );

        final contenido = Padding(
          padding: EdgeInsets.all(compacta ? 16 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Revisar facturas', style: tema.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                "${lista.length} facturas listas · ${copTesoreria(sumaCentavos(lista, 'saldoCentavos'))}",
                style: tema.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, restricciones) {
                    final amplia =
                        restricciones.maxWidth >= 870 &&
                        MediaQuery.textScalerOf(context).scale(16) <= 20;
                    return Column(
                      children: [
                        if (amplia && filas.isNotEmpty)
                          Material(
                            color: tema.colorScheme.surfaceContainerHigh,
                            child: const _FilaRevision(
                              factura: Text('Factura y tercero'),
                              valor: Text(
                                'Valor factura',
                                textAlign: TextAlign.end,
                              ),
                              saldo: Text('Saldo', textAlign: TextAlign.end),
                              observacion: Text('Observación'),
                              acciones: Text(
                                'Revisión',
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Scrollbar(
                            child: ListView(
                              padding: EdgeInsets.zero,
                              children: [
                                if (filas.isNotEmpty)
                                  PagedListSection<TesoreriaDato>(
                                    items: filas,
                                    etiqueta: 'facturas',
                                    separator: const Divider(height: 1),
                                    itemBuilder: (context, f, _) {
                                      final nota = observacion(f);
                                      if (amplia) {
                                        return _FilaRevision(
                                          factura: etiquetaFactura(f),
                                          valor: importe(
                                            'valorFacturaCentavos',
                                            f,
                                          ),
                                          saldo: importe('saldoCentavos', f),
                                          observacion: Text(nota),
                                          acciones: acciones(f, amplia: true),
                                        );
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            etiquetaFactura(f),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 20,
                                              runSpacing: 4,
                                              children: [
                                                Text(
                                                  "Valor ${_importe(f['valorFacturaCentavos'])}",
                                                ),
                                                Text(
                                                  "Saldo ${_importe(f['saldoCentavos'])}",
                                                ),
                                              ],
                                            ),
                                            if (nota.isNotEmpty) ...[
                                              const SizedBox(height: 6),
                                              Text('Observación\n$nota'),
                                            ],
                                            acciones(f, amplia: false),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                if (importacion.anticipos.isNotEmpty)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      "${importacion.anticipos.length} saldos a favor · "
                                      "${copTesoreria(sumaCentavos(importacion.anticipos))}",
                                    ),
                                    subtitle: const Text(
                                      'Se registrarán como anticipos.',
                                    ),
                                  ),
                                if (importacion.incidencias.isNotEmpty)
                                  ExpansionTile(
                                    tilePadding: EdgeInsets.zero,
                                    title: Text(
                                      'Filas omitidas del Excel (${importacion.incidencias.length})',
                                    ),
                                    children: [
                                      PagedListSection<String>(
                                        items: importacion.incidencias,
                                        etiqueta: 'incidencias',
                                        itemBuilder: (_, texto, _) =>
                                            ListTile(title: Text(texto)),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const Divider(),
              Wrap(
                alignment: WrapAlignment.end,
                runSpacing: 4,
                spacing: 8,
                children: [
                  if (importacion.incidencias.isNotEmpty)
                    TextButton(
                      onPressed: () => FileSaver.instance.saveFile(
                        name: 'incidencias_cuentas_por_pagar',
                        bytes: Uint8List.fromList(
                          utf8.encode(importacion.incidencias.join('\n')),
                        ),
                        fileExtension: 'txt',
                        mimeType: MimeType.text,
                      ),
                      child: const Text('Informe de incidencias'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(dctx),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    onPressed: lista.isEmpty && importacion.anticipos.isEmpty
                        ? null
                        : () => Navigator.pop(dctx, lista),
                    child: const Text('Cargar revisadas'),
                  ),
                ],
              ),
            ],
          ),
        );
        return compacta
            ? Dialog.fullscreen(child: SafeArea(child: contenido))
            : Dialog(
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
                constraints: const BoxConstraints(maxWidth: 1280),
                clipBehavior: Clip.antiAlias,
                child: SizedBox.expand(child: contenido),
              );
      },
    ),
  );
}

class _FilaRevision extends StatelessWidget {
  const _FilaRevision({
    required this.factura,
    required this.valor,
    required this.saldo,
    required this.observacion,
    required this.acciones,
  });

  final Widget factura;
  final Widget valor;
  final Widget saldo;
  final Widget observacion;
  final Widget acciones;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(
      children: [
        Expanded(flex: 4, child: factura),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: valor),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: saldo),
        const SizedBox(width: 20),
        Expanded(flex: 4, child: observacion),
        const SizedBox(width: 12),
        SizedBox(width: 104, child: acciones),
      ],
    ),
  );
}

String _nombre(TesoreriaDato f, Map<Object?, TesoreriaDato> terceros) =>
    "${terceros[f['nit']]?['razonSocial'] ?? f['tercero'] ?? ''}".trim();

String _importe(Object? valor) =>
    valor == null ? 'Por corregir' : copTesoreria(valor);

Future<TesoreriaDato?> _corregir(
  BuildContext context,
  TesoreriaDato fila,
) async {
  final form = GlobalKey<FormState>();
  String pesos(Object? centavos) => centavos is int
      ? (centavos / 100).toStringAsFixed(2).replaceFirst('.', ',')
      : '';
  var valor = pesos(fila['valorFacturaCentavos']);
  var saldo = pesos(fila['saldoCentavos']);
  var motivo = '${fila['observacion'] ?? ''}';
  return mostrarFormularioTesoreria<TesoreriaDato>(
    context,
    titulo: "Revisar factura ${fila['factura']}",
    cuerpo: (_, _) => Form(
      key: form,
      child: Column(
        children: [
          TextFormField(
            initialValue: valor,
            decoration: const InputDecoration(
              labelText: 'Valor de la factura (COP)',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: formatoPesosTesoreria,
            onChanged: (v) => valor = v,
            validator: (v) => (centavosDesdeTexto(v ?? '') ?? 0) > 0
                ? null
                : 'Escribe un valor positivo',
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: saldo,
            decoration: const InputDecoration(
              labelText: 'Saldo por pagar (COP)',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: formatoPesosTesoreria,
            onChanged: (v) => saldo = v,
            validator: (v) => (centavosDesdeTexto(v ?? '') ?? 0) > 0
                ? null
                : 'Escribe un saldo positivo',
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: motivo,
            decoration: const InputDecoration(
              labelText: 'Observación del cambio',
            ),
            maxLength: 360,
            maxLines: 3,
            onChanged: (v) => motivo = v,
            validator: (v) => (v ?? '').trim().isEmpty
                ? 'Indica el motivo de la corrección'
                : null,
          ),
        ],
      ),
    ),
    acciones: (ctx, _) => [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          final nuevoValor = centavosDesdeTexto(valor);
          final nuevoSaldo = centavosDesdeTexto(saldo);
          Navigator.pop(ctx, <String, dynamic>{
            'valorFacturaCentavos': nuevoValor,
            'saldoCentavos': nuevoSaldo,
            'errorValor': null,
            'observacion':
                "${motivo.trim()} · Valor ${_importe(fila['valorFacturaCentavos'])} → "
                "${_importe(nuevoValor)} · Saldo ${_importe(fila['saldoCentavos'])} → ${_importe(nuevoSaldo)}",
          });
        },
        child: const Text('Aplicar corrección'),
      ),
    ],
  );
}
