import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/compras/compras_dashboard_screen.dart';
import 'package:todo/compras/compras_models.dart';
import 'package:todo/compras/compras_service.dart';

class MenuService extends Fake implements ComprasService {}

void main() {
  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0]) {
      testWidgets('Calidad: tres accesos a $width px, texto 160 %, $platform', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 900),
                textScaler: TextScaler.linear(1.6),
              ),
              child: Scaffold(
                body: ComprasDashboardMenu(
                  userId: 'persona',
                  empresaId: 'A',
                  rolCompras: kRolCalidadDocumental,
                  service: MenuService(),
                  subtitle: 'Calidad — revisión y aprobación de documentos',
                  accentColor: Colors.green,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final title in [
          'Documentos pendientes',
          'Vigencias documentales',
          'Consultas',
        ]) {
          expect(find.text(title), findsOneWidget);
        }
        for (final title in [
          'Proveedores',
          'Productos',
          'Marcas',
          'Cargar catálogo',
          'Recepciones',
          'Abastecimiento',
          'Solicitudes de Planeación',
          'Recepción activa',
          'Gestión maestra',
        ]) {
          expect(find.text(title), findsNothing);
        }
        await tester.ensureVisible(find.text('Documentos pendientes'));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('Calidad exporta Excel sin recibir permisos operativos', () {
    expect(comprasRolPuedeExportarConsultas(kRolCalidadDocumental), isTrue);
    expect(comprasRolPuedeExportarConsultas(kRolCalidad), isTrue);
    expect(comprasRolPuedeExportarConsultas(kRolAdmin), isTrue);
    for (final role in [
      kRolCompras,
      kRolBodega,
      kRolConsultas,
      null,
      'desconocido',
    ]) {
      expect(comprasRolPuedeExportarConsultas(role), isFalse);
    }
    expect(labelComprasRol(kRolCalidadDocumental), 'Calidad');
    expect(labelComprasRol(kRolCalidad), 'Director de Calidad');
    expect(comprasRolPuedeVerAbastecimiento(kRolCalidadDocumental), isFalse);
    expect(comprasRolPuedeCompletarRecepcion(kRolCalidadDocumental), isFalse);
    expect(
      comprasRolPuedeEliminarPropiasPendientes(kRolCalidadDocumental),
      isFalse,
    );
  });
}
