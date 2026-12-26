import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';

typedef _Celda = ({String texto, bool alerta});
const _azul = PdfColor.fromInt(0xFF174788);
const _rojo = PdfColor.fromInt(0xFFB42318);

_Celda _celda(Object? valor, {bool alerta = false}) =>
    (texto: '${valor ?? ''}', alerta: alerta);

Future<Uint8List> informeCarteraPdf({
  required String empresa,
  required DateTime corte,
  required List<TesoreriaDato> facturas,
  required List<String> filtros,
  AgrupacionCartera? agrupacion,
  List<FilaCartera> grupos = const [],
}) {
  final total = sumaCentavos(facturas, 'saldoCentavos');
  final mayor30 = sumaCentavos(
    facturas.where((f) => diasVencidos(f['vencimiento'], corte) > 30),
    'saldoCentavos',
  );
  final porTramo = agrupacion == AgrupacionCartera.edad;
  final porTercero = agrupacion == AgrupacionCartera.tercero;
  final totales = {
    for (final e in kEdadesCartera)
      e: sumaCentavos(
        facturas.where((f) => edadCartera(f['vencimiento'], corte) == e),
        'saldoCentavos',
      ),
  };
  return _crear(
    titulo: agrupacion == null
        ? 'Facturas por pagar'
        : 'Cuentas por pagar por edades',
    empresa: empresa,
    corte: corte,
    filtros: [
      ...filtros,
      if (agrupacion == AgrupacionCartera.categoria)
        'Una factura puede figurar en varias categorías. El saldo general la cuenta una vez.',
    ],
    indicadores: [
      ('Facturas', '${facturas.length}'),
      ('Saldo del reporte', copTesoreria(total)),
      ('Vencido más de 30 días', copTesoreria(mayor30)),
    ],
    maxFilas: facturas.length + grupos.length + 2 * kEdadesCartera.length,
    contenido: [
      if (agrupacion != null) ...[
        _subtitulo(
          'Cartera ${switch (agrupacion) {
            AgrupacionCartera.edad => 'por tramo',
            AgrupacionCartera.categoria => 'por categoría',
            AgrupacionCartera.centro => 'por centro de costo',
            AgrupacionCartera.tercero => 'por tercero',
          }}',
        ),
        _tabla(
          [
            switch (agrupacion) {
              AgrupacionCartera.edad => 'Edad',
              AgrupacionCartera.categoria => 'Categoría',
              AgrupacionCartera.centro => 'Centro de costo',
              AgrupacionCartera.tercero => 'Tercero',
            },
            if (porTercero) 'Categoría',
            if (!porTramo) ...kEdadesCartera,
            'Total',
            '% del total',
          ],
          [
            for (final g in grupos)
              [
                _celda(g.clave, alerta: porTramo && edadMayor30(g.clave)),
                if (porTercero) _celda(g.detalle),
                if (!porTramo)
                  for (final e in kEdadesCartera)
                    _celda(
                      g.porEdad[e] == 0 ? '' : copTesoreria(g.porEdad[e]),
                      alerta: edadMayor30(e),
                    ),
                _celda(
                  copTesoreria(g.total),
                  alerta: porTramo && edadMayor30(g.clave),
                ),
                _celda(
                  porcentajeTesoreria(g.total, total),
                  alerta: porTramo && edadMayor30(g.clave),
                ),
              ],
            // El total cuenta cada factura una sola vez.
            [
              _celda('TOTAL'),
              if (porTercero) _celda(''),
              if (!porTramo)
                for (final e in kEdadesCartera) _celda(copTesoreria(totales[e])),
              _celda(copTesoreria(total)),
              _celda(porcentajeTesoreria(total, total)),
            ],
          ],
          conTotal: true,
          anchos: [
            porTramo ? 3 : 2,
            if (porTercero) 1.5,
            if (!porTramo) ...List.filled(kEdadesCartera.length, 1.0),
            1.1,
            .8,
          ],
          primeraNumerica: porTercero ? 2 : 1,
        ),
      ],
      _subtitulo('Detalle de facturas por edad'),
      for (final edad in kEdadesCartera)
        if (facturas
                .where((f) => edadCartera(f['vencimiento'], corte) == edad)
                .toList()
            case final grupo when grupo.isNotEmpty) ...[
          // Evita que el título de un tramo quede solo al final de la página.
          pw.NewPage(freeSpace: 90),
          _subtitulo(
            '$edad  |  ${grupo.length} factura${grupo.length == 1 ? '' : 's'}'
            '  |  ${copTesoreria(totales[edad])}'
            '  |  ${porcentajeTesoreria(totales[edad]!, total)}',
            alerta: edadMayor30(edad),
          ),
          _detalleFacturas(grupo, corte),
        ],
    ],
  );
}

pw.Table _detalleFacturas(List<TesoreriaDato> facturas, DateTime corte) =>
    _tabla(
      const [
        'Tercero / NIT',
        'Factura',
        'Centro de costo',
        'Vencimiento',
        'Días vencidos',
        'Estado',
        'Valor factura',
        'Saldo',
      ],
      [
        for (final f in facturas)
          (() {
            final dias = diasVencidos(f['vencimiento'], corte);
            return [
              _celda(
                "${f['proveedorNombre'] ?? ''}\n${f['nit'] ?? ''}",
                alerta: dias > 30,
              ),
              _celda(f['factura']),
              _celda(f['centroCosto']),
              _celda(fechaCorta(f['vencimiento']), alerta: dias > 30),
              _celda(dias > 0 ? dias : 'Corriente', alerta: dias > 30),
              _celda(estadoEtiqueta('${f['estado']}')),
              _celda(
                copTesoreria(f['valorFacturaCentavos'] ?? f['saldoCentavos']),
              ),
              _celda(copTesoreria(f['saldoCentavos']), alerta: dias > 30),
            ];
          })(),
      ],
      anchos: const [2.5, 1.1, 1.3, 1.0, .9, .9, 1.2, 1.2],
      primeraNumerica: 6,
    );

Future<Uint8List> informeAnticiposPdf({
  required String empresa,
  required DateTime corte,
  required List<TesoreriaDato> anticipos,
  required List<String> filtros,
}) {
  final saldo = sumaCentavos(anticipos, 'saldoCentavos');
  final disponible = sumaCentavos(anticipos, 'disponibleCentavos');
  return _crear(
    titulo: 'Anticipos por antigüedad',
    empresa: empresa,
    corte: corte,
    filtros: filtros,
    indicadores: [
      ('Anticipos', '${anticipos.length}'),
      ('Saldo a favor', copTesoreria(saldo)),
      ('Disponible para cruzar', copTesoreria(disponible)),
    ],
    maxFilas: anticipos.length,
    contenido: [
      _subtitulo('Detalle de anticipos'),
      _tabla(
        const [
          'Tercero / NIT',
          'Fecha de registro',
          'Antigüedad en días',
          'Valor',
          'Saldo',
          'Disponible',
        ],
        [
          for (final a in anticipos)
            (() {
              final dias = diasAnticipo(a, corte);
              final alerta = (dias ?? 0) > 30;
              return [
                _celda(
                  "${a['terceroNombre'] ?? a['nit'] ?? ''}\n${a['nit'] ?? ''}",
                  alerta: alerta,
                ),
                _celda(fechaCorta(a['fecha'])),
                _celda(dias ?? 'Sin fecha', alerta: alerta),
                _celda(copTesoreria(a['valorCentavos'])),
                _celda(copTesoreria(a['saldoCentavos']), alerta: alerta),
                _celda(copTesoreria(a['disponibleCentavos'])),
              ];
            })(),
        ],
        anchos: const [2.8, 1.2, 1.2, 1.2, 1.2, 1.2],
        primeraNumerica: 3,
      ),
    ],
  );
}

Future<Uint8List> _crear({
  required String titulo,
  required String empresa,
  required DateTime corte,
  required List<String> filtros,
  required List<(String, String)> indicadores,
  required int maxFilas,
  required List<pw.Widget> contenido,
}) async {
  final fuente = pw.Font.ttf(await rootBundle.load('assets/arial.ttf'));
  final documento = pw.Document(title: titulo, author: empresa);
  documento.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.symmetric(horizontal: 34, vertical: 28),
      maxPages: maxFilas + 5,
      theme: pw.ThemeData.withFont(
        base: fuente,
        bold: pw.Font.helveticaBold(),
        fontFallback: [fuente],
      ),
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Text(
                empresa,
                maxLines: 2,
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 11,
                  color: _azul,
                ),
              ),
            ),
            pw.Text(
              'Tesorería  |  ${fechaCorta(fechaIsoDe(corte))}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Página ${ctx.pageNumber} de ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 8),
        ),
      ),
      build: (_) => [
        pw.Text(
          titulo,
          style: pw.TextStyle(
            fontSize: 24,
            fontWeight: pw.FontWeight.bold,
            color: _azul,
          ),
        ),
        pw.SizedBox(height: 6),
        pw.Text(filtros.join('  |  '), style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 12),
        pw.Container(
          color: PdfColors.blue50,
          padding: const pw.EdgeInsets.all(10),
          child: pw.Row(
            children: [
              for (final (nombre, valor) in indicadores)
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        nombre,
                        style: const pw.TextStyle(fontSize: 9, color: _azul),
                      ),
                      pw.Text(
                        valor,
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        ...contenido,
      ],
    ),
  );
  return documento.save();
}

pw.Widget _subtitulo(String texto, {bool alerta = false}) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
  child: pw.Text(
    texto,
    style: pw.TextStyle(
      fontSize: 12,
      color: alerta ? _rojo : _azul,
      fontWeight: pw.FontWeight.bold,
    ),
  ),
);

pw.Table _tabla(
  List<String> titulos,
  List<List<_Celda>> filas, {
  required List<double> anchos,
  required int primeraNumerica,
  bool conTotal = false,
}) => pw.Table(
  columnWidths: {
    for (final (i, ancho) in anchos.indexed) i: pw.FlexColumnWidth(ancho),
  },
  children: [
    pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: _azul),
      children: [
        for (final (i, nombre) in titulos.indexed)
          pw.Padding(
            padding: const pw.EdgeInsets.all(5),
            child: pw.Text(
              nombre,
              textAlign: i >= primeraNumerica
                  ? pw.TextAlign.right
                  : pw.TextAlign.left,
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
      ],
    ),
    for (final (n, fila) in filas.indexed)
      pw.TableRow(
        decoration: pw.BoxDecoration(
          color: n.isEven ? PdfColors.grey100 : PdfColors.white,
        ),
        children: [
          for (final (i, celda) in fila.indexed)
            pw.Padding(
              padding: const pw.EdgeInsets.all(5),
              child: pw.Text(
                celda.texto,
                maxLines: 4,
                textAlign: i >= primeraNumerica
                    ? pw.TextAlign.right
                    : pw.TextAlign.left,
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: conTotal && n == filas.length - 1
                      ? pw.FontWeight.bold
                      : null,
                  color: celda.alerta ? _rojo : PdfColors.grey900,
                ),
              ),
            ),
        ],
      ),
  ],
);
