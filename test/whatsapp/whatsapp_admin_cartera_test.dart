import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/admin/whatsapp_admin_panel.dart';
import 'package:todo/admin/whatsapp_admin_service.dart';
import 'package:todo/whatsapp/whatsapp_recipient_models.dart';

class _Servicio implements WhatsAppAdminService {
  Map<String, dynamic>? guardado;
  int envios = 0;
  @override
  Future<Map<String, dynamic>> estado({
    required String empresaId,
    required String userId,
  }) async => {
    'provider': 'whatsapp_cloud',
    'defaultCountryCode': '57',
    'modules': {'planillas_pago': true},
    'routes': {'tesoreria_cartera_pdf': 't'},
    'carteraSchedule': {'enabled': true, 'days': [1], 'desde': '', 'hasta': ''},
  };
  @override
  Stream<List<WhatsAppListado>> streamListados(String empresaId) =>
      Stream.value([
        const WhatsAppListado(
          id: 't',
          empresaId: 'e',
          nombre: 'Tesorería',
          modulos: ['planillas_pago'],
          destinatarios: [
            WhatsAppDestinatario(nombre: 'Ana', telefono: '3001234567'),
          ],
        ),
      ]);
  @override
  Stream<List<Map<String, dynamic>>> streamReglasCorreo(String e) =>
      Stream.value([]);
  @override
  Stream<List<Map<String, dynamic>>> streamEnvios(String e) => Stream.value([]);
  @override
  Stream<List<Map<String, dynamic>>> streamAuditoria(String e) =>
      Stream.value([
        {
          'action': 'route_skipped',
          'details': {
            'routeId': 'planillas_tesoreria_borrador',
            'reason': 'ruta_sin_lista',
          },
        },
      ]);
  @override
  Future<void> guardarCartera({
    required String empresaId,
    required String userId,
    required Map<String, dynamic> schedule,
  }) async {
    expect(empresaId, 'e');
    guardado = schedule;
  }

  @override
  Future<Map<String, dynamic>> enviarCartera({
    required String empresaId,
    required String userId,
  }) async {
    envios++;
    return {'skipped': true, 'reason': 'plantilla_pdf_no_aprobada'};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final ancho in [390.0, 768.0, 1024.0, 1366.0]) {
    testWidgets('programa y envía la cartera a $ancho', (tester) async {
      tester.view.physicalSize = Size(ancho, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final servicio = _Servicio();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: AdminWhatsAppPanel(
              userId: 'u',
              empresaId: 'e',
              service: servicio,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No tiene libreta asignada en esta empresa'),
        findsOneWidget,
      );
      Future<void> tocar(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tocar(find.widgetWithText(FilterChip, 'Vie'));
      await tocar(find.text('Guardar programación'));
      expect(servicio.guardado!['days'], [1, 5]);

      final enviar = find.widgetWithText(OutlinedButton, 'Enviar ahora');
      await tocar(enviar);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(servicio.envios, 0);
      await tocar(enviar);
      await tester.tap(find.widgetWithText(FilledButton, 'Enviar ahora'));
      await tester.pump();
      expect(servicio.envios, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
    });
  }

  test('explica por qué no salió el informe', () {
    final r = resultadoCarteraLegible({'skipped': true, 'reason': 'ruta_sin_lista'});
    expect(r.error, isTrue);
    expect(r.texto, contains('Asigna primero una libreta'));
    expect(resultadoCarteraLegible({'sent': 2}).error, isFalse);
  });
}
