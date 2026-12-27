import 'tesoreria_logic.dart';
import 'tesoreria_service.dart';

class MovimientoPresupuesto {
  const MovimientoPresupuesto({
    required this.fecha,
    required this.conceptoId,
    required this.tipo,
    required this.origen,
    required this.referencia,
    required this.detalle,
    required this.valorCentavos,
    this.reservado = false,
  });
  final String fecha;
  final String conceptoId;
  final String tipo;
  final String origen;
  final String referencia;
  final String detalle;
  final int valorCentavos;
  final bool reservado;
  String get fechaTexto =>
      fecha.length == 7 ? mesLargo(fecha) : fechaCorta(fecha);
  String get estado => reservado ? 'En firma' : 'Ejecutado';
}

List<MovimientoPresupuesto> movimientosPresupuesto({
  required List<String> periodos,
  required List<TesoreriaDato> conceptos,
  required List<TesoreriaDato> presupuesto,
  required List<TesoreriaDato> entradas,
  required List<TesoreriaDato> planillas,
  required String corte,
}) {
  final tipos = {for (final c in conceptos) '${c['id']}': '${c['tipo']}'};
  final meses = periodos.toSet();
  bool enPeriodo(String fecha) =>
      fecha.length >= 7 &&
      meses.contains(fecha.substring(0, 7)) &&
      (fecha.length == 7 || fecha.compareTo(corte) <= 0);
  final filas = <MovimientoPresupuesto>[];
  for (final p in presupuesto) {
    final valor = (p['ejecutadoCentavos'] as num?)?.toInt() ?? 0;
    final concepto = '${p['conceptoId']}';
    if (!enPeriodo('${p['periodo']}') ||
        valor == 0 ||
        !tipos.containsKey(concepto)) {
      continue;
    }
    filas.add(
      MovimientoPresupuesto(
        fecha: '${p['periodo']}',
        conceptoId: concepto,
        tipo: tipos[concepto]!,
        origen: 'Ajuste manual',
        referencia: '',
        detalle: 'Ajuste manual del mes',
        valorCentavos: valor,
      ),
    );
  }
  for (final e in entradas) {
    final concepto = '${e['conceptoId']}';
    if (!enPeriodo('${e['fecha']}') || tipos[concepto] != 'entrada') continue;
    filas.add(
      MovimientoPresupuesto(
        fecha: '${e['fecha']}',
        conceptoId: concepto,
        tipo: 'entrada',
        origen: 'Recibo de caja',
        referencia: '${e['numeroRecibo'] ?? e['referencia'] ?? ''}',
        detalle: [
          '${e['referencia'] ?? ''}',
          '${e['observacion'] ?? ''}',
        ].where((v) => v.isNotEmpty).join(' · '),
        valorCentavos: (e['valorCentavos'] as num?)?.toInt() ?? 0,
      ),
    );
  }
  for (final p in planillas) {
    final estado = estadoPlanilla(p);
    if (!const ['aprobada_pago', 'pagada', 'en_firma'].contains(estado)) {
      continue;
    }
    final fecha = fechaPresupuestalPlanilla(p);
    if (!enPeriodo(fecha)) continue;
    for (final l in filasTesoreria(p['lineas'])) {
      final concepto = '${l['conceptoId']}';
      if (!tipos.containsKey(concepto)) continue;
      filas.add(
        MovimientoPresupuesto(
          fecha: fecha,
          conceptoId: concepto,
          tipo: tipos[concepto]!,
          origen: 'Planilla ${folioPlanilla(p)}',
          referencia: '${l['factura'] ?? ''}',
          detalle: '${l['terceroNombre'] ?? l['nit'] ?? ''}',
          valorCentavos: (l['valorCentavos'] as num?)?.toInt() ?? 0,
          reservado: estado == 'en_firma',
        ),
      );
    }
  }
  filas.sort((a, b) {
    final fecha = a.fecha.compareTo(b.fecha);
    return fecha == 0 ? a.referencia.compareTo(b.referencia) : fecha;
  });
  return filas;
}
