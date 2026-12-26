// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:typed_data';

// `dart:html` no informa si el navegador bloqueó la ventana; `window.open` sí.
@JS('window.open')
external _Ventana? _abrir(String url, String destino);

extension type _Ventana._(JSObject _) implements JSObject {
  external _Documento get document;
  external _Ubicacion get location;
  external void close();
}

extension type _Documento._(JSObject _) implements JSObject {
  external set title(String v);
  external _Cuerpo? get body;
}

extension type _Cuerpo._(JSObject _) implements JSObject {
  external set textContent(String v);
}

extension type _Ubicacion._(JSObject _) implements JSObject {
  external void replace(String url);
}

/// Se crea dentro del toque de la persona: Safari y Chrome solo permiten abrir
/// ventanas en ese momento, y el PDF tarda un poco más en generarse.
class VentanaPdf {
  VentanaPdf() : _ventana = _abrir('', '_blank') {
    try {
      _ventana?.document.title = 'Reporte PDF';
      _ventana?.document.body?.textContent = 'Generando el reporte…';
    } catch (_) {
      // Solo es un texto de espera.
    }
  }

  final _Ventana? _ventana;

  /// Muestra el PDF. Si el navegador bloqueó la ventana devuelve la acción
  /// para abrirla con un toque nuevo; nunca reemplaza la aplicación.
  Future<void Function()?> mostrar(Uint8List bytes, String nombre) async {
    // La URL se conserva mientras la aplicación siga abierta: la ventana del
    // PDF la necesita para recargar, guardar o imprimir.
    final url = html.Url.createObjectUrlFromBlob(
      html.Blob([bytes], 'application/pdf'),
    );
    final ventana = _ventana;
    if (ventana == null) return () => _abrir(url, '_blank');
    ventana.location.replace(url);
    return null;
  }

  void cerrar() => _ventana?.close();
}
