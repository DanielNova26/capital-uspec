import 'package:cloud_functions/cloud_functions.dart';
import '../pp_models.dart';

typedef TesoreriaDato = Map<String, dynamic>;

List<TesoreriaDato> filasTesoreria(Object? value) => value is List
    ? value.whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList()
    : [];

class TesoreriaService {
  TesoreriaService(this.empresaId, {FirebaseFunctions? functions})
    : _functions = functions;

  final String empresaId;
  final FirebaseFunctions? _functions;

  Future<TesoreriaDato> operar(
    String accion, [
    TesoreriaDato datos = const {},
  ]) async {
    final result =
        await (_functions ??
                FirebaseFunctions.instanceFor(region: 'us-central1'))
            .httpsCallable('ppTesoreriaOperar', options: HttpsCallableOptions(
              timeout: const Duration(seconds: 120)))
            .call({'empresaId': empresaId, 'accion': accion, 'datos': datos});
    return Map<String, dynamic>.from(result.data as Map);
  }
}

bool tesoreriaEditaPresupuesto(
  String nivel, {
  bool gerenciaAutorizada = false,
}) => nivel == PpRoles.desarrollador || gerenciaAutorizada;
bool tesoreriaPreparaPagos(String nivel) =>
    PpRoles.puedeEjecutar('preparar_tesoreria', nivel);

/// Sin doble conteo: una reserva no es pago ni ejecución bancaria.
TesoreriaDato resumenTesoreria({
  required String periodo,
  required List<TesoreriaDato> conceptos,
  required List<TesoreriaDato> presupuesto,
  required List<TesoreriaDato> cuentas,
  required List<TesoreriaDato> borradores,
}) {
  final entradas = conceptos
      .where((c) => c['tipo'] == 'entrada')
      .map((c) => c['id'])
      .toSet();
  var entrada = 0;
  var salida = 0;
  for (final p in presupuesto.where((p) => p['periodo'] == periodo)) {
    final valor = (p['valorCentavos'] as num).toInt();
    if (entradas.contains(p['conceptoId'])) {
      entrada += valor;
    } else {
      salida += valor;
    }
  }
  final reserva = borradores
      .where((b) => b['periodo'] == periodo && b['estado'] == 'borrador')
      .fold<int>(0, (s, b) => s + (b['totalCentavos'] as num).toInt());
  final pendiente = cuentas
      .where((c) => ['pendiente', 'reservada'].contains(c['estado']))
      .fold<int>(0, (s, c) => s + (c['saldoCentavos'] as num).toInt());
  return {
    'entradas': entrada,
    'salidas': salida,
    'flujo': entrada - salida,
    'reservado': reserva,
    'pendiente': pendiente,
  };
}
