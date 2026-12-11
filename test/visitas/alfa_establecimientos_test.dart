import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/admin/admin_repository.dart';
import 'package:todo/facturacion/facturacion_service.dart';
import 'package:todo/interventoria/interventoria_service.dart';
import 'package:todo/services/task_service.dart';
import 'package:todo/visitas/visitas_models.dart';
import 'package:todo/visitas/visitas_service.dart';

import '../support/memory_firestore.dart';

class _Storage extends Fake implements FirebaseStorage {}

class _Functions extends Fake implements FirebaseFunctions {}

class _Tasks extends Fake implements TaskService {}

void main() {
  const empresa = 'UNION_TEMPORAL_ALFA';
  late MemoryFirestore db;
  late VisitasService visitas;
  late List<Map<String, dynamic>> documentos;

  setUp(() {
    // Usa los documentos del importador real; no reconstruye sus IDs en Dart.
    final result = Process.runSync(
      'node',
      [
        '-e',
        "process.stdout.write(JSON.stringify(require('./tool/cargar_establecimientos_alfa.cjs').documentosEsperados()))",
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
    documentos = (jsonDecode(result.stdout as String) as List)
        .cast<Map<String, dynamic>>();
    db = MemoryFirestore();
    for (final doc in documentos) {
      db.documents[doc['path'] as String] = (doc['data'] as Map)
          .cast<String, dynamic>();
    }
    db.documents['TBL_CENTROS_COSTOS/OTRA_sede'] = {
      'empresaId': 'OTRA',
      'centroId': 'OTRA_sede',
      'nombre': 'Otra sede',
    };
    visitas = VisitasService(db: db, storage: _Storage(), tasks: _Tasks());
  });
  tearDown(() => db.close());

  test(
    'los mismos 25 establecimientos llegan a Admin, Visitas, Interventoría y Facturación',
    () async {
      final esperados = documentos
          .where((d) => (d['path'] as String).startsWith('TBL_CENTROS_COSTOS/'))
          .map((d) => (d['data'] as Map)['centroId'] as String)
          .toSet();
      expect(esperados, hasLength(25));
      final admin = await AdminRepository(db: db).loadCentros(empresa);
      expect(admin.map((c) => c.centroId).toSet(), esperados);
      final centros = await visitas.centrosDeEmpresa(empresa);
      expect(centros.map((c) => c.id).toSet(), esperados);
      expect(centros.every((c) => c.activo && !c.propio), isTrue);
      final enVivo = await visitas.streamCentros(empresa).first;
      expect(enVivo.map((c) => c.id).toSet(), esperados);
      final interventoria = InterventoriaService(
        db: db,
        storage: _Storage(),
        functions: _Functions(),
      );
      final sedes = await interventoria.streamCentrosCosto(empresa).first;
      expect(sedes.map((c) => c.centroId).toSet(), esperados);
      final facturacion = FacturacionService(
        db: db,
        storage: _Storage(),
        notif: _Tasks(),
      );
      final fac = await facturacion.streamEstablecimientos(empresa).first;
      expect(fac, hasLength(25));
      expect(
        fac.map((c) => c.nombre).toSet(),
        centros.map((c) => c.nombre).toSet(),
      );
      expect(await visitas.centrosDeEmpresa('OTRA'), hasLength(1));
    },
  );

  test(
    'Visitas conserva dirección real sin simular geolocalización y aísla empresa',
    () async {
      final ubicaciones = await visitas.ubicacionesDeEmpresa(empresa);
      expect(ubicaciones, hasLength(25));
      for (final u in ubicaciones) {
        expect(u.id, VisitaUbicacion.docId(empresa, u.centroId, ''));
        expect(u.direccion, isNotEmpty);
        expect(u.tieneCoordenadas, isFalse);
        expect(u.radioMetros, kVisitasRadioDefectoMetros);
      }
      final usme = ubicaciones.singleWhere(
        (u) => u.centroNombre.endsWith(' Usme'),
      );
      expect(usme.direccion, 'Calle 95A Sur #14-28 – Usme');
      expect(await visitas.ubicacionesDeEmpresa('OTRA'), isEmpty);
    },
  );
}
