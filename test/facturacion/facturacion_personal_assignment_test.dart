import 'dart:async';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/facturacion/facturacion_models.dart';
import 'package:todo/facturacion/facturacion_service.dart';
import 'package:todo/services/task_service.dart';

import '../support/memory_firestore.dart';

class _Storage extends Fake implements FirebaseStorage {}

class _Tasks extends Fake implements TaskService {}

void main() {
  late MemoryFirestore db;
  late FacturacionService service;
  Map<String, dynamic> detail() =>
      db.documents['TBL_USUARIOS/persona']!['empresasDetalle']['A'];

  setUp(() {
    db = MemoryFirestore();
    service = FacturacionService(db: db, storage: _Storage(), notif: _Tasks());
    db.documents['TBL_USUARIOS/persona'] = {
      'cedula': '123',
      'empresaId': 'A',
      'empresas': ['A', 'B'],
      'centroId': 'PASTO',
      'empresasDetalle': {
        'A': <String, dynamic>{
          'rolFac': kRolEstablecimiento,
          'establecimientoFacId': 'PASTO',
          'centroId': 'TUKER',
          'centroCostos': 'Túker',
        },
        'B': <String, dynamic>{
          'rolFac': kRolEstablecimiento,
          'centroId': 'OTRO',
        },
      },
    };
    for (final (id, nombre, empresa) in [
      ('PASTO', 'Pasto', 'A'),
      ('TUKER', 'Túker', 'A'),
      ('OTRO', 'Otro centro', 'B'),
    ]) {
      db.documents['TBL_CENTROS_COSTOS/${empresa}_$id'] = {
        'empresaId': empresa,
        'centroId': id,
        'nombre': nombre,
        'codigo': id,
      };
    }
  });
  tearDown(() => db.close());

  test(
    'traslado en TH prevalece sobre Pasto guardado sin escribir copias',
    () async {
      final info = await service.getRolFac('A', 'persona');
      expect(info.establecimientoId, 'TUKER');
      expect(info.rol, kRolEstablecimiento);
      expect(detail()['establecimientoFacId'], 'PASTO');
      expect(db.writes, 0);
    },
  );

  test(
    'resuelve nombre histórico, código y documento dentro de la empresa',
    () async {
      detail().remove('centroId');
      for (final ref in ['túker', 'TUKER', 'A_TUKER']) {
        detail()['centroCostos'] = ref;
        expect(
          (await service.getRolFac('A', '123')).establecimientoId,
          'TUKER',
        );
      }
      expect(db.writes, 0);
    },
  );

  test('empresa secundaria usa su centro y no el de la raíz', () async {
    expect((await service.getRolFac('B', 'persona')).establecimientoId, 'OTRO');
    detail()['centroId'] = 'OTRO';
    expect((await service.getRolFac('A', 'persona')).establecimientoId, isNull);
  });

  test('retirar centro no restaura el establecimiento histórico', () async {
    detail().addAll({'centroId': '', 'centroCostos': ''});
    final info = await service.getRolFac('A', 'persona');
    expect(resolveFacAccessMode(info), FacAccessMode.missingEstablishment);
  });

  test('ficha antigua sin centro conserva asignación explícita', () async {
    detail().remove('centroId');
    detail().remove('centroCostos');
    db.documents['TBL_USUARIOS/persona']!.remove('centroId');
    expect(
      (await service.getRolFac('A', 'persona')).establecimientoId,
      'PASTO',
    );
  });

  test('sesión abierta recibe traslado, retiro y cambio de nivel', () async {
    detail().addAll({'centroId': 'PASTO', 'centroCostos': 'Pasto'});
    final events = StreamIterator(service.streamRolFac('A', 'persona'));
    addTearDown(events.cancel);
    expect(await events.moveNext(), isTrue);
    expect(events.current.establecimientoId, 'PASTO');
    final next = events.moveNext();
    await db.collection('TBL_USUARIOS').doc('persona').update({
      'empresasDetalle.A.centroId': 'TUKER',
      'empresasDetalle.A.centroCostos': 'Túker',
    });
    expect(await next, isTrue);
    expect(events.current.establecimientoId, 'TUKER');
    final removed = events.moveNext();
    await db.collection('TBL_USUARIOS').doc('persona').update({
      'empresasDetalle.A.centroId': '',
      'empresasDetalle.A.centroCostos': '',
    });
    expect(await removed, isTrue);
    expect(
      resolveFacAccessMode(events.current),
      FacAccessMode.missingEstablishment,
    );
    final roleChanged = events.moveNext();
    await db.collection('TBL_USUARIOS').doc('persona').update({
      'empresasDetalle.A.rolFac': kRolFacVisor,
    });
    expect(await roleChanged, isTrue);
    expect(resolveFacAccessMode(events.current), FacAccessMode.viewer);
  });
}
