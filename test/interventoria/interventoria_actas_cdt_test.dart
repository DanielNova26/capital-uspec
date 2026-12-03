import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/interventoria/interventoria_actas_catalogo.dart';
import 'package:todo/interventoria/interventoria_maestro_subsanaciones.dart';
import 'package:todo/interventoria/interventoria_models.dart';
import 'package:todo/interventoria/interventoria_programas.dart';

void main() {
  test('los cuatro formatos externos CDT tienen catálogos separados', () {
    final tipos = tiposActaParaProgramas([
      kProgramaInterventoriaAlcaldiaBogota,
    ]);
    expect(tipos, [
      kActaAlcaldiaPlanta,
      kActaAlcaldiaEstacionPolicia,
      kActaAlcaldiaPlantaCalidad,
      kActaAlcaldiaPlantaSst,
    ]);
    expect(kSeccionesActaAlcaldiaPlantaCalidad.map((s) => s.aspectos.length), [
      2,
      8,
      7,
      8,
    ]);
    expect(kSeccionesActaAlcaldiaPlantaSst.map((s) => s.aspectos.length), [
      8,
      4,
    ]);
    expect(
      construirMaestroSubsanaciones(tipoActa: kActaAlcaldiaPlantaCalidad),
      hasLength(25),
    );
    expect(
      construirMaestroSubsanaciones(tipoActa: kActaAlcaldiaPlantaSst),
      hasLength(12),
    );
  });

  test('Calidad conserva el salto del 4.5 al 4.7 del documento', () {
    final tipo = kActaAlcaldiaPlantaCalidad;
    expect(numeralesDeActaPropia(tipo, 'seccion4'), [
      '4.1',
      '4.2',
      '4.3',
      '4.4',
      '4.5',
      '4.7',
      '4.8',
      '4.9',
    ]);
    expect(numeralPerteneceAActa(tipo, '4.6'), isFalse);
    expect(numeralPerteneceAActa(tipo, '4.9'), isTrue);
    expect(actasPropiasConNumeral('4.6'), isNot(contains(tipo)));
    expect(actasPropiasConNumeral('4.9'), contains(tipo));
    final aspecto = aspectosDeActa(tipo, 'seccion4')[5];
    expect(
      numeralDeNotaEnActa(
        tipo,
        'seccion4',
        InterventoriaNota(aspecto: aspecto, texto: 'Sin cronograma'),
      ),
      '4.7',
    );
    final maestro = construirMaestroSubsanaciones(tipoActa: tipo);
    expect(maestro.map((f) => f.numeral), contains('4.9'));
    expect(maestro.map((f) => f.numeral), isNot(contains('4.6')));
  });

  test('servidor y cliente reconocen las mismas familias propias', () {
    final ts = File(
      'functions/src/interventoria_aprobador_maestro.ts',
    ).readAsStringSync();
    final bloque = RegExp(
      r'const CATALOGO_PROPIO = new Set\(\[([\s\S]*?)\]\)',
    ).firstMatch(ts)!.group(1)!;
    expect(
      RegExp(r'"([A-Z_]+)"').allMatches(bloque).map((m) => m.group(1)).toSet(),
      kSeccionesPorTipoActa.keys.toSet(),
    );
  });

  for (final tipo in [kActaAlcaldiaPlantaCalidad, kActaAlcaldiaPlantaSst]) {
    test('$tipo no hereda cargos de otras actas ni reglas históricas', () {
      expect(familiaReglasActa(tipo), tipo);
      final reglas = <String, dynamic>{
        '1.1': {'responsable': 'Administrador', 'aprobador': 'Gerencia'},
        'REGULAR::1.1': {'responsable': 'Administrador'},
        'ALCALDIA_PLANTA::1.1': {'responsable': 'Administrador'},
      };
      expect(reglaGuardada(reglas, tipo, '1.1'), isNull);
      final base = construirMaestroSubsanaciones(tipoActa: tipo);
      expect(base.every((f) => f.incompleta), isTrue);
      reglas[claveRegla(tipo, '1.1')] = {
        'responsables': ['Supervisor de Hse'],
        'aprobadores': ['Director de calidad'],
      };
      final efectivo = aplicarReglasSubsanacion(base, reglas, tipoActa: tipo);
      expect(efectivo.first.responsables, ['Supervisor de Hse']);
      expect(efectivo.first.aprobadores, ['Director de calidad']);
      expect(efectivo.skip(1).every((f) => f.incompleta), isTrue);
    });

    test('$tipo conserva puntajes y notas al leer y volver a guardar', () {
      final visita = InterventoriaVisita.fromMap('v', {
        'empresaId': 'SECUNDARIA',
        'tipoActa': tipo,
        'itemsEvaluacion': {
          'seccion1': {
            'valor': 91.67,
            'observacionesDetalle': [
              {'texto': 'Observación externa', 'numeralActa': '1.1'},
            ],
          },
        },
        'fechaVisita': Timestamp.fromDate(DateTime(2026, 11, 19)),
      });
      // Firestore resuelve serverTimestamp antes de devolver el documento.
      final copia = InterventoriaVisita.fromMap('v', {
        ...visita.toMap(),
        'updatedAt': Timestamp.fromDate(DateTime(2026, 11, 19)),
      });
      expect(copia.empresaId, 'SECUNDARIA');
      expect(copia.tipoActa, tipo);
      expect(copia.items['seccion1']!.valor, 91.67);
      expect(copia.items['seccion1']!.observaciones.single.numeralActa, '1.1');
      expect(
        copia.items.keys.toSet(),
        categoriasDeActa(tipo).map((c) => c.key).toSet(),
      );
      expect(copia.items.containsKey('horario'), isFalse);
    });
  }

  test('una habilitación explícita de empresa no se amplía sola', () {
    expect(
      tiposActaHabilitadosParaEmpresa(
        const InterventoriaEmpresaConfig(
          programas: [kProgramaInterventoriaAlcaldiaBogota],
          tiposActaHabilitados: [kActaAlcaldiaPlanta],
        ),
      ),
      [kActaAlcaldiaPlanta],
    );
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    for (final width in [390.0, 768.0, 1024.0, 1366.0]) {
      for (final tipo in [kActaAlcaldiaPlantaCalidad, kActaAlcaldiaPlantaSst]) {
        testWidgets('consultar $tipo, $platform, $width, texto 160 %', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 1100);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: platform),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
              home: const Scaffold(body: InterventoriaMaestroSubsanaciones()),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<String>).first);
          await tester.pumpAndSettle();
          final opcion = find.text(etiquetaTipoActa(tipo)).last;
          await tester.ensureVisible(opcion);
          await tester.tap(opcion);
          await tester.pumpAndSettle();
          final numeral = tipo == kActaAlcaldiaPlantaCalidad ? '4.7' : '2.4';
          await tester.enterText(find.byType(TextField).first, numeral);
          await tester.pumpAndSettle();
          final resultado = find.byWidgetPredicate(
            (w) => w is Text && w.data == numeral,
          );
          await tester.ensureVisible(resultado);
          expect(resultado, findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
