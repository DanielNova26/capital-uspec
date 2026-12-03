import 'package:flutter_test/flutter_test.dart';
import 'package:todo/rutas/rutas_geocerca.dart';
import 'package:todo/rutas/rutas_models.dart';

void main() {
  const a = RutaStop(nombre: 'A', lat: 4.6000, lng: -74.1000, orden: 1);
  const b = RutaStop(nombre: 'B', lat: 4.6100, lng: -74.1000, orden: 2);
  final stops = [a, b];
  // ~0.0001° de latitud ≈ 11 m.
  final t0 = DateTime(2026, 12, 3, 8, 0);

  GeocercaParadas geo() => GeocercaParadas(radioMetros: 100);

  test('llegada al entrar al radio y sin eventos mientras sigue dentro', () {
    final g = geo();
    expect(
      g.procesar(stops: stops, lat: 4.6050, lng: -74.1, ahora: t0),
      isEmpty,
    );
    final ev = g.procesar(
      stops: stops,
      lat: 4.6002,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 1)),
    );
    expect(ev.single.tipo, GeocercaTipo.llegada);
    expect(ev.single.stop.nombre, 'A');
    expect(g.enParada, isTrue);
    expect(
      g.procesar(
        stops: stops,
        lat: 4.6003,
        lng: -74.1,
        ahora: t0.add(const Duration(minutes: 5)),
      ),
      isEmpty,
    );
  });

  test('salida exige dos lecturas fuera y usa la última hora dentro', () {
    final g = geo();
    g.procesar(stops: stops, lat: 4.6001, lng: -74.1, ahora: t0);
    g.procesar(
      stops: stops,
      lat: 4.6005,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 10)),
    );
    // Una lectura fuera (≈ 220 m): todavía no sale.
    expect(
      g.procesar(
        stops: stops,
        lat: 4.6020,
        lng: -74.1,
        ahora: t0.add(const Duration(minutes: 11)),
      ),
      isEmpty,
    );
    final ev = g.procesar(
      stops: stops,
      lat: 4.6030,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 12)),
    );
    expect(ev.single.tipo, GeocercaTipo.salida);
    expect(ev.single.at, t0.add(const Duration(minutes: 10)));
    expect(ev.single.minutosEnSitio, 10);
    expect(g.enParada, isFalse);
  });

  test('un rebote de GPS que vuelve a entrar no parte la visita', () {
    final g = geo();
    g.procesar(stops: stops, lat: 4.6001, lng: -74.1, ahora: t0);
    g.procesar(
      stops: stops,
      lat: 4.6020,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 1)),
    );
    final ev = g.procesar(
      stops: stops,
      lat: 4.6002,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 2)),
    );
    expect(ev, isEmpty);
    expect(g.llegadaAt, t0);
  });

  test('lecturas imprecisas se ignoran', () {
    final g = geo();
    final ev = g.procesar(
      stops: stops,
      lat: 4.6001,
      lng: -74.1,
      precisionMetros: 400,
      ahora: t0,
    );
    expect(ev, isEmpty);
    expect(g.enParada, isFalse);
  });

  test('pasar de una parada a otra entrega salida y llegada juntas', () {
    final g = geo();
    g.procesar(stops: stops, lat: 4.6001, lng: -74.1, ahora: t0);
    g.procesar(
      stops: stops,
      lat: 4.6050,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 5)),
    );
    final ev = g.procesar(
      stops: stops,
      lat: 4.6101,
      lng: -74.1,
      ahora: t0.add(const Duration(minutes: 9)),
    );
    expect(ev.map((e) => e.tipo), [GeocercaTipo.salida, GeocercaTipo.llegada]);
    expect(ev.last.stop.nombre, 'B');
  });

  test('restaurar retoma la visita abierta sin duplicar la llegada', () {
    final g = geo()..restaurar(stopIndex: 0, llegadaAt: t0);
    expect(
      g.procesar(
        stops: stops,
        lat: 4.6001,
        lng: -74.1,
        ahora: t0.add(const Duration(minutes: 3)),
      ),
      isEmpty,
    );
    expect(g.llegadaAt, t0);
  });

  test('desfase contra la hora planificada', () {
    expect(
      GeocercaParadas.desfaseMinutos('08:00', DateTime(2026, 12, 3, 8, 12)),
      12,
    );
    expect(
      GeocercaParadas.desfaseMinutos('08:00', DateTime(2026, 12, 3, 7, 50)),
      -10,
    );
    expect(GeocercaParadas.desfaseMinutos('', t0), isNull);
    expect(GeocercaParadas.desfaseMinutos('25:99', t0), isNull);
  });

  test('horaPlanificada viaja en el mapa de la parada', () {
    final s = RutaStop.fromMap({'nombre': 'X', 'horaPlanificada': '07:30'});
    expect(s.horaPlanificada, '07:30');
    expect(s.toMap()['horaPlanificada'], '07:30');
    expect(RutaStop.fromMap({'nombre': 'Y'}).horaPlanificada, '');
  });
}
