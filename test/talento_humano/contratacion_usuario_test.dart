import 'package:flutter_test/flutter_test.dart';
import 'package:todo/talento_humano/personnel_requisition_models.dart';
import 'package:todo/talento_humano/personnel_requisition_service.dart';
import 'package:todo/utils/user_company.dart';

import '../support/memory_firestore.dart';

void main() {
  late MemoryFirestore db;
  late PersonnelRequisitionService service;
  late PersonnelRequisition req;
  const userPath = 'TBL_USUARIOS/12345';
  const reqPath = 'TBL_TH_REQUERIMIENTOS_PERSONAL/req';
  const hire = PersonnelHire(
    document: '12345',
    names: 'Ana',
    surnames: 'Pérez',
    apps: ['tareasdashboard', 'rutasdashboard'],
  );

  setUp(() {
    db = MemoryFirestore();
    service = PersonnelRequisitionService(db: db);
    req = PersonnelRequisition(
      id: 'req',
      empresaId: 'A',
      establishment: 'Sede A',
      position: 'Auxiliar',
      quantity: 1,
      requestDate: DateTime(2026, 12, 10),
    );
    db.documents[reqPath] = req.toMap();
  });
  tearDown(() => db.close());

  Future<bool> contratar() => service.registerHireAndCreateUser(
    requisition: req,
    hire: hire,
    userId: 'reclutador',
  );

  test(
    'alta atómica sin contraseñas en la ficha y cierre de vacante',
    () async {
      expect(await contratar(), isTrue);
      final user = db.documents[userPath]!;
      expect(user.containsKey('password'), isFalse);
      expect(user.containsKey('needsPasswordChange'), isFalse);
      expect(user['role'], 'usuario');
      expect(extractUserApps(user, empresaId: 'A'), contains('rutasdashboard'));
      expect(db.documents[reqPath]!['cantidadContratada'], 1);
      expect(db.documents[reqPath]!['etapa'], 'contratado');
    },
  );

  test(
    'una cuenta migrada conserva autenticación, estado global y rol',
    () async {
      db.documents[userPath] = {
        'cedula': '12345',
        'empresaId': 'A',
        'empresas': ['A'],
        'estado': 'inactivo',
        'authVersion': 2,
        'uid': 'auth-ana',
        'role': 'colaborador',
        'needsPasswordChange': false,
        'empresasDetalle': <String, dynamic>{
          'A': <String, dynamic>{
            'apps': ['comprasdashboard'],
          },
        },
        'appsPorEmpresa': true,
      };
      expect(await contratar(), isFalse);
      final user = db.documents[userPath]!;
      expect(user['estado'], 'inactivo');
      expect(user['authVersion'], 2);
      expect(user['uid'], 'auth-ana');
      expect(user['role'], 'colaborador');
      expect(user['needsPasswordChange'], isFalse);
      expect(user.containsKey('password'), isFalse);
      expect(
        extractUserApps(user, empresaId: 'A'),
        containsAll(['comprasdashboard', 'rutasdashboard']),
      );
    },
  );

  for (final canonical in [true, false]) {
    test(
      'empresa secundaria conserva los accesos ajenos (canónico=$canonical)',
      () async {
        const other = {
          'cargo': 'Cargo B',
          'estadoLaboral': 'inactivo',
          'apps': ['comprasdashboard'],
        };
        db.documents[userPath] = {
          'cedula': '12345',
          'empresaId': 'B',
          'empresas': ['B', 'A'],
          'estado': 'activo',
          'estadoLaboral': 'inactivo',
          'authVersion': 2,
          'apps': ['tareasdashboard'],
          'appsPorEmpresa': canonical,
          'empresasDetalle': <String, dynamic>{
            'B': other,
            'A': <String, dynamic>{
              'apps': ['visitasdashboard'],
            },
          },
        };
        final before = extractUserApps(db.documents[userPath]!, empresaId: 'B');
        expect(await contratar(), isFalse);
        final user = db.documents[userPath]!;
        expect(user['empresaId'], 'B');
        expect(user['estadoLaboral'], 'inactivo');
        expect(user['appsPorEmpresa'], canonical);
        expect(user['apps'], ['tareasdashboard']);
        expect((user['empresasDetalle'] as Map)['B'], other);
        expect(extractUserApps(user, empresaId: 'B'), before);
        expect(
          extractUserApps(user, empresaId: 'A'),
          containsAll(['visitasdashboard', 'rutasdashboard']),
        );
      },
    );
  }

  test('rechazo de ficha no deja una contratación parcial', () async {
    db.rejectWrites.add(userPath);
    await expectLater(contratar(), throwsStateError);
    expect(db.documents.containsKey(userPath), isFalse);
    expect(db.documents[reqPath]!['contratados'], isEmpty);
  });

  test('contratar no vincula una persona de otra empresa', () async {
    db.documents[userPath] = {
      'empresaId': 'B',
      'empresas': ['B'],
    };
    await expectLater(contratar(), throwsStateError);
    expect(db.writes, 0);
    expect(db.documents[reqPath]!['contratados'], isEmpty);
  });
}
