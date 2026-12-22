import 'package:flutter/widgets.dart';

typedef HomeBuilder = Widget Function(String username, String empresaId);

/// Constructor de la pantalla de inicio, registrado por `main()`.
///
/// Las piezas compartidas (guardia de módulos, encabezado interno) necesitan
/// volver al inicio, pero importarlo directamente creaba un ciclo entre casi
/// todos los módulos: inicio → módulo → pieza compartida → inicio.
HomeBuilder? _homeBuilder;

void registrarHome(HomeBuilder builder) => _homeBuilder = builder;

/// Pantalla de inicio, o null si la app no la registró (pruebas aisladas).
Widget? construirHome(String username, String empresaId) =>
    _homeBuilder?.call(username, empresaId);
