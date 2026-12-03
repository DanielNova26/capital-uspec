// lib/rutas/rutas_geocerca.dart
//
// Detección de llegada y salida por parada (geocerca) del módulo Rutas.
// Lógica PURA: sin Firebase ni Flutter, para probarla con flutter_test.
//
// Reglas:
//  - Llegada: una lectura con precisión aceptable dentro del radio de la parada.
//  - Salida: dos lecturas seguidas fuera del radio ampliado (histéresis), para
//    que el rebote del GPS no parta una visita en varias. La hora de salida es
//    la de la última lectura vista dentro de la parada.
//  - Lecturas con precisión peor que [precisionMaxMetros] se ignoran: un
//    "salto" de GPS no marca ni llegadas ni salidas falsas.

import 'rutas_logic.dart';
import 'rutas_models.dart';

enum GeocercaTipo { llegada, salida }

class GeocercaEvento {
  final GeocercaTipo tipo;
  final int stopIndex;
  final RutaStop stop;

  /// Llegada: hora de la lectura. Salida: última lectura vista dentro.
  final DateTime at;

  /// Solo salida: hora en que se registró la llegada.
  final DateTime? llegadaAt;

  /// Distancia (m) a la parada en la lectura que disparó el evento.
  final double distanciaMetros;

  const GeocercaEvento({
    required this.tipo,
    required this.stopIndex,
    required this.stop,
    required this.at,
    required this.distanciaMetros,
    this.llegadaAt,
  });

  /// Minutos en sitio (solo salida), redondeados hacia arriba a mínimo 0.
  int get minutosEnSitio {
    final l = llegadaAt;
    if (l == null) return 0;
    final m = at.difference(l).inSeconds / 60.0;
    return m <= 0 ? 0 : m.round();
  }
}

class GeocercaParadas {
  GeocercaParadas({
    required this.radioMetros,
    this.factorSalida = 1.5,
    this.precisionMaxMetros = 100,
    this.lecturasParaSalir = 2,
  });

  final int radioMetros;
  final double factorSalida;
  final double precisionMaxMetros;
  final int lecturasParaSalir;

  int? _dentro;
  DateTime? _llegadaAt;
  DateTime? _ultimaDentroAt;
  int _fuera = 0;

  bool get enParada => _dentro != null;
  int? get paradaIndex => _dentro;
  DateTime? get llegadaAt => _llegadaAt;

  /// Reanuda una visita ya abierta (p. ej. la app se reinició con el
  /// conductor todavía en la parada).
  void restaurar({required int stopIndex, required DateTime llegadaAt}) {
    _dentro = stopIndex;
    _llegadaAt = llegadaAt;
    _ultimaDentroAt = llegadaAt;
    _fuera = 0;
  }

  /// Procesa una lectura y devuelve los eventos que provoca (0, 1 o 2: una
  /// salida seguida de la llegada a otra parada).
  List<GeocercaEvento> procesar({
    required List<RutaStop> stops,
    required double lat,
    required double lng,
    double? precisionMetros,
    required DateTime ahora,
  }) {
    if (precisionMetros != null && precisionMetros > precisionMaxMetros) {
      return const [];
    }
    final eventos = <GeocercaEvento>[];

    final actual = _dentro;
    if (actual != null) {
      if (actual >= stops.length || !stops[actual].geocodificada) {
        // La ruta cambió bajo la visita: se cierra con lo último conocido.
        _dentro = null;
        _llegadaAt = null;
        _fuera = 0;
      } else {
        final stop = stops[actual];
        final d = RutasLogic.distanciaMetros(lat, lng, stop.lat, stop.lng);
        if (d >= 0 && d <= radioMetros * factorSalida) {
          _fuera = 0;
          _ultimaDentroAt = ahora;
          return eventos; // sigue en sitio
        }
        _fuera++;
        if (_fuera < lecturasParaSalir) return eventos;
        eventos.add(
          GeocercaEvento(
            tipo: GeocercaTipo.salida,
            stopIndex: actual,
            stop: stop,
            at: _ultimaDentroAt ?? ahora,
            llegadaAt: _llegadaAt,
            distanciaMetros: d,
          ),
        );
        _dentro = null;
        _llegadaAt = null;
        _ultimaDentroAt = null;
        _fuera = 0;
      }
    }

    final idx = RutasLogic.indiceStopMasCercano(stops, lat, lng);
    if (idx < 0) return eventos;
    final d = RutasLogic.distanciaMetros(
      lat,
      lng,
      stops[idx].lat,
      stops[idx].lng,
    );
    if (d >= 0 && d <= radioMetros) {
      _dentro = idx;
      _llegadaAt = ahora;
      _ultimaDentroAt = ahora;
      _fuera = 0;
      eventos.add(
        GeocercaEvento(
          tipo: GeocercaTipo.llegada,
          stopIndex: idx,
          stop: stops[idx],
          at: ahora,
          distanciaMetros: d,
        ),
      );
    }
    return eventos;
  }

  /// Primera parada (por orden) con coordenadas que el conductor aún no ha
  /// visitado hoy. Una visita abierta cuenta como visitada: la próxima es la
  /// siguiente. Null si ya pasó por todas.
  static RutaStop? proximaParadaPendiente(
    List<RutaStop> stops,
    Iterable<RutaVisitaDoc> visitas,
  ) {
    final visitadas = visitas.map((v) => v.paradaNombre).toSet();
    final ordenadas = [...stops]..sort((a, b) => a.orden.compareTo(b.orden));
    for (final s in ordenadas) {
      if (s.geocodificada && !visitadas.contains(s.nombre)) return s;
    }
    return null;
  }

  /// Minutos de desfase de la llegada [real] contra la hora planificada
  /// "HH:mm" de la parada. Positivo = tarde, negativo = temprano, null si la
  /// parada no tiene hora planificada válida.
  static int? desfaseMinutos(String? horaPlanificada, DateTime real) {
    final h = (horaPlanificada ?? '').trim();
    final parts = h.split(':');
    if (parts.length != 2) return null;
    final hh = int.tryParse(parts[0]);
    final mm = int.tryParse(parts[1]);
    if (hh == null || mm == null || hh < 0 || hh > 23 || mm < 0 || mm > 59) {
      return null;
    }
    final plan = DateTime(real.year, real.month, real.day, hh, mm);
    return real.difference(plan).inMinutes;
  }
}
