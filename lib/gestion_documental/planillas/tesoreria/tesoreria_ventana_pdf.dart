// Abre un reporte PDF fuera de la pantalla de Tesorería: ventana nueva en Web
// y visor del equipo en Android y iPhone.
export 'tesoreria_ventana_pdf_io.dart'
    if (dart.library.html) 'tesoreria_ventana_pdf_web.dart';
