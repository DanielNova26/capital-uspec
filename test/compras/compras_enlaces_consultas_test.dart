import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/compras/compras_catalog_logic.dart';
import 'package:todo/compras/compras_models.dart';
import 'package:todo/compras/compras_proveedor_widgets.dart';

void main() {
  final cero = Timestamp.fromMillisecondsSinceEpoch(0);

  ProveedorDoc proveedor(String id, String nit, String nombre) => ProveedorDoc(
    id: id,
    empresaId: 'e1',
    nit: nit,
    razonSocial: nombre,
    createdAt: cero,
  );

  ProductoDoc producto(String id, String nombre) => ProductoDoc(
    id: id,
    empresaId: 'e1',
    nombre: nombre,
    unidadMedida: 'KG',
    categoria: 'Frutas',
    marcas: const [],
    createdAt: cero,
  );

  group('entidad enlazada desde una ficha', () {
    final proveedores = [
      proveedor('a', '900', 'Frutas del Campo'),
      proveedor('b', '901', 'Repetido SAS'),
      proveedor('c', '902', 'REPETIDO SAS'),
    ];

    test('resuelve por id, por NIT y por nombre único', () {
      expect(buscarProveedorEnlazado(proveedores, id: 'b')?.id, 'b');
      expect(buscarProveedorEnlazado(proveedores, id: '902')?.id, 'c');
      expect(
        buscarProveedorEnlazado(
          proveedores,
          id: 'borrado',
          nombre: 'FRUTAS DEL CAMPO',
        )?.id,
        'a',
      );
    });

    test('no adivina entre nombres repetidos ni vacíos', () {
      expect(
        buscarProveedorEnlazado(proveedores, id: '', nombre: 'Repetido SAS'),
        isNull,
      );
      expect(buscarProveedorEnlazado(proveedores, id: ''), isNull);
    });

    test('el producto usa el nombre solo si falta su id', () {
      final productos = [producto('p1', 'Mora'), producto('p2', 'Lulo')];
      expect(
        buscarProductoEnlazado(productos, id: 'p2', nombre: 'Mora')?.id,
        'p2',
      );
      expect(
        buscarProductoEnlazado(productos, id: '', nombre: 'mora')?.id,
        'p1',
      );
      expect(buscarProductoEnlazado(productos, id: 'x', nombre: 'Uva'), isNull);
    });
  });

  Future<void> montar(
    WidgetTester tester,
    Widget child, {
    required double ancho,
    double escala = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(ancho, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(escala)),
          child: app!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
  }

  for (final (ancho, escala) in [(320.0, 1.0), (320.0, 2.0), (1200.0, 1.0)]) {
    testWidgets('ficha enlazada navega sin desbordes a $ancho x$escala', (
      tester,
    ) async {
      final toques = <String>[];
      await montar(
        tester,
        FichasVinculadasSection(
          titulo: 'Fichas técnicas de sus productos',
          mensajeVacio: 'Sin fichas',
          fichas: [
            for (var i = 0; i < 21; i++)
              FichaVinculada(
                titulo: 'Producto con un nombre bastante largo $i',
                detalle: 'Marca de prueba · Presentación por 500 gramos',
                estado: 'Aprobado con requerimientos',
                color: Colors.orange,
                onAbrirEntidad: () => toques.add('entidad$i'),
                onVerFicha: () => toques.add('ficha$i'),
                onVerDocumento: () => toques.add('doc$i'),
              ),
          ],
        ),
        ancho: ancho,
        escala: escala,
      );
      expect(tester.takeException(), isNull);
      // 20 por página, como todos los listados.
      expect(find.byIcon(Icons.history), findsNWidgets(20));
      await tester.tap(find.textContaining('largo 0'));
      await tester.tap(find.byIcon(Icons.history).first);
      await tester.tap(find.byIcon(Icons.open_in_new).first);
      expect(toques, ['entidad0', 'ficha0', 'doc0']);
    });

    testWidgets(
      'transporte externo se activa sin desbordes a $ancho x$escala',
      (tester) async {
        bool? valor;
        await montar(
          tester,
          ProveedorTransporteExternoCard(
            transporteExterno: false,
            onChanged: (v) => valor = v,
          ),
          ancho: ancho,
          escala: escala,
        );
        await tester.tap(find.text('Contratación de transporte externo'));
        expect(valor, isTrue);
        await montar(
          tester,
          ProveedorTransporteExternoCard(
            transporteExterno: true,
            documentosConservados: 2,
            onChanged: (_) {},
          ),
          ancho: ancho,
          escala: escala,
        );
        expect(find.textContaining('se conservan'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
