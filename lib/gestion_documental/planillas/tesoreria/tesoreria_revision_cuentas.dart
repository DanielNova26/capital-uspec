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
}) {
  final registradas = {for (final f in cuentas) _clave(f): f};
  final porNit = {for (final t in terceros) t['documento']: t};
  final filas = importacion.filas.map(TesoreriaDato.from).toList();
  final omitidas = <String>{};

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
      if (f['errorValor'] != null) '${f['errorValor']}',
      if (f['observacion'] case final String nota when nota.isNotEmpty) nota,
    ];
    return notas.join('\n');
  }

  return mostrarFormularioTesoreria<List<TesoreriaDato>>(
    context,
    titulo: 'Revisar facturas',
    ancho: 980,
    cuerpo: (dctx, actualizar) {
      final lista = seleccion();
      final amplia =
          MediaQuery.sizeOf(dctx).width >= 900 &&
          MediaQuery.textScalerOf(dctx).scale(16) <= 21;
      Widget acciones(TesoreriaDato f) => Wrap(
        children: [
          if (!registradas.containsKey(_clave(f))) ...[
            IconButton(
              tooltip: omitidas.contains(_clave(f))
                  ? 'Incluir factura'
                  : 'Omitir factura',
              icon: Icon(
                omitidas.contains(_clave(f))
                    ? Icons.add_circle_outline
                    : Icons.remove_circle_outline,
              ),
              onPressed: () => actualizar(() {
                if (!omitidas.remove(_clave(f))) omitidas.add(_clave(f));
              }),
            ),
            IconButton(
              tooltip: 'Corregir valor y registrar observación',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final correccion = await _corregir(dctx, f);
                if (dctx.mounted && correccion != null) {
                  actualizar(() => f.addAll(correccion));
                }
              },
            ),
          ],
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "${lista.length} facturas listas · ${copTesoreria(sumaCentavos(lista, 'saldoCentavos'))}",
            style: Theme.of(dctx).textTheme.titleMedium,
          ),
          if (importacion.anticipos.isNotEmpty)
            Text(
              "${importacion.anticipos.length} saldos a favor · "
              "${copTesoreria(sumaCentavos(importacion.anticipos))} para registrar como anticipos.",
            ),
          const SizedBox(height: 12),
          if (filas.isNotEmpty && amplia)
            tablaHorizontal(
              PagedDataTable(
                etiqueta: 'facturas',
                tabla: DataTable(
                  dataRowMaxHeight: double.infinity,
                  columns: const [
                    DataColumn(label: Text('Factura')),
                    DataColumn(label: Text('Valor factura'), numeric: true),
                    DataColumn(label: Text('Saldo'), numeric: true),
                    DataColumn(label: Text('Observación')),
                    DataColumn(label: Text('Revisión')),
                  ],
                  rows: [
                    for (final f in filas)
                      DataRow(
                        cells: [
                          DataCell(
                            SizedBox(
                              width: 200,
                              child: Text(_identidad(f, porNit)),
                            ),
                          ),
                          DataCell(Text(_importe(f['valorFacturaCentavos']))),
                          DataCell(Text(_importe(f['saldoCentavos']))),
                          DataCell(
                            SizedBox(width: 280, child: Text(observacion(f))),
                          ),
                          DataCell(acciones(f)),
                        ],
                      ),
                  ],
                ),
              ),
            )
          else if (filas.isNotEmpty)
            PagedListSection<TesoreriaDato>(
              items: filas,
              etiqueta: 'facturas',
              itemBuilder: (_, f, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _identidad(f, porNit),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        "Valor ${_importe(f['valorFacturaCentavos'])} · Saldo ${_importe(f['saldoCentavos'])}",
                      ),
                      if (observacion(f).isNotEmpty)
                        Text('Observación\n${observacion(f)}'),
                      acciones(f),
                    ],
                  ),
                ),
              ),
            ),
          if (importacion.incidencias.isNotEmpty) ...[
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'Filas omitidas del Excel (${importacion.incidencias.length})',
              ),
              children: [
                PagedListSection<String>(
                  items: importacion.incidencias,
                  etiqueta: 'incidencias',
                  itemBuilder: (_, texto, _) => ListTile(title: Text(texto)),
                ),
              ],
            ),
          ],
        ],
      );
    },
    acciones: (dctx, _) => [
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
        onPressed: seleccion().isEmpty && importacion.anticipos.isEmpty
            ? null
            : () => Navigator.pop(dctx, seleccion()),
        child: const Text('Cargar revisadas'),
      ),
    ],
  );
}

String _nombre(TesoreriaDato f, Map<Object?, TesoreriaDato> terceros) =>
    "${terceros[f['nit']]?['razonSocial'] ?? f['tercero'] ?? ''}".trim();

String _identidad(TesoreriaDato f, Map<Object?, TesoreriaDato> terceros) =>
    "Fila ${f['filaExcel']} · ${f['factura']}\n"
    "${_nombre(f, terceros)} · ${f['nit']}\nVence ${fechaCorta(f['vencimiento'])}";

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
