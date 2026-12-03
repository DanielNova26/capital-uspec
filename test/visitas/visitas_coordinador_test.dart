import 'package:flutter_test/flutter_test.dart';
import 'package:todo/admin/table_module_role.dart';
import 'package:todo/admin/table_module_roles_repository.dart';
import 'package:todo/visitas/visitas_models.dart';
import 'package:todo/visitas/visitas_service.dart';

import '../support/memory_firestore.dart';

void main() {
  late MemoryFirestore db;
  late VisitasService svc;
  Map<String, dynamic> persona(String nombre) => {
    'empresaId': 'A',
    'empresas': ['A', 'B'],
    'nombres': nombre,
    'appsPorEmpresa': true,
    'empresasDetalle': {
      'A': {
        'apps': ['visitasdashboard'],
        'areaId': 'nutricion',
      },
      'B': {
        'apps': ['visitasdashboard'],
        'areaId': 'calidad',
      },
    },
  };
  VisitaProfesional visita({String grupo = 'g', String centro = 'C1'}) =>
      VisitaProfesional(
        empresaId: 'A',
        formatoId: '',
        formatoNombre: '',
        areaId: 'nutricion',
        areaNombre: 'Nutrición',
        centroId: centro,
        centroNombre: centro,
        profesionalId: 'prof',
        profesionalNombre: 'Profesional',
        asignadoPorId: 'coor1',
        asignadoPorNombre: 'Coordinador',
        grupoAsignacionId: grupo,
        esPrueba: true,
        fechaProgramada: DateTime(2026, 12, 4),
      );
  setUp(() {
    db = MemoryFirestore();
    svc = VisitasService(db: db);
    for (final id in ['coor1', 'coor2', 'prof']) {
      db.documents['TBL_USUARIOS/$id'] = persona(id);
      db.documents['TBL_VISITAS_ROLES/A_$id'] = {
        'empresaId': 'A',
        'userId': id,
        'nombre': id,
        'rol': id == 'prof' ? 'profesional' : 'coordinador',
        'areaId': 'nutricion',
      };
    }
    db.documents['TBL_VISITAS_GRUPOS/g'] = const VisitaGrupo(
      id: 'g',
      empresaId: 'A',
      nombre: 'Grupo',
      areaId: 'nutricion',
      profesionalIds: ['prof'],
      coordinadorIds: ['coor1', 'coor2'],
      centroIds: ['C1'],
    ).toMap();
  });
  tearDown(() => db.close());

  test(
    'Admin asigna el mismo perfil a dos coordinadores y sincroniza ambos',
    () async {
      db.documents['TBL_USUARIOS/admin'] = {
        ...persona('Admin'),
        'apps': ['admindashboard'],
        'appsPorEmpresa': false,
      };
      final repo = TableModuleRolesRepository(
        config: visitasTableRoles,
        actorId: 'admin',
        db: db,
        camposDeNivel: (empresa, user, level) async => {
          'areaId': visitasRolRequiereArea(level) ? 'nutricion' : '',
        },
      );
      final rol = await repo.save(
        empresaId: 'A',
        name: 'Coordinadores',
        level: 'coordinador',
      );
      for (final id in ['coor1', 'coor2']) {
        await repo.assign(empresaId: 'A', userId: id, roleId: rol.id);
      }
      expect(
        (await svc.equipoVisitas(
          'A',
        )).where((p) => p.rol == 'coordinador').map((p) => p.id),
        ['coor1', 'coor2'],
      );
      await repo.save(
        empresaId: 'A',
        name: rol.name,
        level: 'coordinador',
        previous: rol,
        description: 'Actualizado',
      );
      final result = await repo.synchronize('A', rol.id);
      expect(result.updated, 2);
      expect(result.failedUserIds, isEmpty);
      await repo.setIndividualLevel(empresaId: 'A', userId: 'coor1', level: '');
      expect(await svc.getRolUsuario('A', 'coor1'), isNull);
      expect(await svc.getRolUsuario('A', 'coor2'), 'coordinador');
    },
  );

  test(
    'copias históricas no sustituyen el rol canónico ni reactivan uno vacío',
    () async {
      db.documents['TBL_VISITAS_ROLES/antiguo'] = {
        'empresaId': 'A',
        'userId': 'coor1',
        'nombre': 'Último',
        'rol': 'jefe',
        'areaId': 'nutricion',
      };
      expect(
        (await svc.equipoVisitas('A')).firstWhere((p) => p.id == 'coor1').rol,
        'coordinador',
      );
      db.documents['TBL_VISITAS_ROLES/A_coor1']!['rol'] = '';
      expect(await svc.idsProfesionales('A'), isNot(contains('coor1')));
    },
  );

  test('programa solo el grupo vigente y conserva su referencia', () async {
    await svc.programar(visita());
    final guardada = db.documents.entries
        .singleWhere((e) => e.key.startsWith('TBL_VISITAS/'))
        .value;
    expect(VisitaProfesional.fromMap('v', guardada).grupoAsignacionId, 'g');
    expect(visitasPuedeProgramar('coordinador'), isTrue);
    expect(visitasPuedeGestionarEquipo('coordinador'), isFalse);
    expect(visitasPuedeGestionarFormatos('coordinador'), isFalse);
  });

  test('valida cada establecimiento del lote antes de escribir', () async {
    await expectLater(
      svc.programarVarias([visita(), visita(centro: 'ajeno')]),
      throwsA(isA<VisitasException>()),
    );
    expect(
      db.documents.keys.where((k) => k.startsWith('TBL_VISITAS/')),
      isEmpty,
    );
  });

  test(
    'un lote admite varios grupos autorizados del mismo profesional',
    () async {
      db.documents['TBL_VISITAS_GRUPOS/g2'] = {
        ...db.documents['TBL_VISITAS_GRUPOS/g']!,
        'centroIds': ['C2'],
      };
      expect(
        await svc.programarVarias([
          visita(),
          visita(grupo: 'g2', centro: 'C2'),
        ]),
        hasLength(2),
      );
    },
  );

  test(
    'retirar coordinación o acceso del destinatario bloquea programación',
    () async {
      db.documents['TBL_VISITAS_GRUPOS/g']!['coordinadorIds'] = ['coor2'];
      await expectLater(
        svc.programar(visita()),
        throwsA(isA<VisitasException>()),
      );
      db.documents['TBL_VISITAS_GRUPOS/g']!['coordinadorIds'] = ['coor1'];
      db.documents['TBL_USUARIOS/prof']!['empresasDetalle']['A']['apps'] =
          <String>[];
      await expectLater(
        svc.programar(visita()),
        throwsA(isA<VisitasException>()),
      );
    },
  );
}
