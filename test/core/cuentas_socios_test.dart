import 'package:flutter_test/flutter_test.dart';
import 'package:todo/utils/user_company.dart';
import 'package:todo/core/personal_empresa_estado.dart';
import 'package:todo/core/team_company_scope.dart';
import 'package:todo/core/task_personas_empresa.dart';
import 'package:todo/gestion_documental/planillas/pp_role_access.dart';

void main() {
  final socio = <String, dynamic>{
    'nombres': 'SOCIO_PRUEBA',
    'tipoCuenta': 'socio',
    'visibleEnPersonal': false,
    'empresaId': 'A',
    'empresas': ['A', 'B'],
    'appsPorEmpresa': true,
    'activo': true,
    'empresasDetalle': {
      for (final e in ['A', 'B'])
        e: {
          'activo': true,
          'apps': ['gerenciadashboard', 'planillaspagodashboard'],
          'rolPlanillas': 'gerencia',
        },
    },
  };
  test(
    'la cuenta conserva las empresas y los accesos sin convertirse en personal',
    () {
      expect(visibleEnPersonal(socio), isFalse);
      expect(empresasSeleccionables(socio), ['A', 'B']);
      for (final e in ['A', 'B']) {
        expect(userHasApp(socio, 'gerenciadashboard', empresaId: e), isTrue);
        expect(ppCanAccess(socio, e), isTrue);
        expect(resolvePpPlanillasRole(socio, e), 'gerencia');
        final estado = PersonalEmpresaEstado(e, {});
        expect(estado.habilitada('SOCIO_PRUEBA', socio), isTrue);
        expect(estado.asignable('SOCIO_PRUEBA', socio), isFalse);
        expect(TeamCompanyScope.scopedPerson(socio, e), isNull);
      }
      expect(ppCanAccess(socio, 'AJENA'), isFalse);
      expect(userHasApp(socio, 'admindashboard', empresaId: 'A'), isFalse);
    },
  );
  test(
    'los directorios y los indicadores no incluyen socios; conservan al empleado normal',
    () {
      final empleado = <String, dynamic>{
        'nombres': 'Persona operativa',
        'empresaId': 'A',
        'empresas': ['A'],
        'activo': true,
      };
      expect(visibleEnPersonal(empleado), isTrue);
      final p = PersonasEmpresa.desdeDatos(
        empresaId: 'A',
        usuarios: {'SOCIO_PRUEBA': socio, '1': empleado},
        cargos: [],
        areas: [],
      );
      expect(p.porId.keys, contains('1'));
      expect(p.porId.keys, isNot(contains('SOCIO_PRUEBA')));
    },
  );
}
