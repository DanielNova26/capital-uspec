import 'dart:io';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Ver la versión Web: aquí no hay ventana que reservar.
class VentanaPdf {
  Future<void Function()?> mostrar(Uint8List bytes, String nombre) async {
    final dir = await getTemporaryDirectory();
    final archivo = File('${dir.path}/$nombre.pdf');
    await archivo.writeAsBytes(bytes, flush: true);
    final r = await OpenFilex.open(archivo.path);
    if (r.type == ResultType.noAppToOpen) {
      throw StateError('Instala una aplicación para ver PDF en este equipo.');
    }
    if (r.type != ResultType.done) {
      throw StateError('No se pudo abrir el reporte PDF.');
    }
    return null;
  }

  void cerrar() {}
}
