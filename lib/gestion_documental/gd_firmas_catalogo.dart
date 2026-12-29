import 'gd_models.dart';

const maxFirmasDocumentales = 5;
const maxBytesFirmaDocumental = 65536;

List<FirmaOpcionDoc> firmasDeUsuario(
  Map<String, dynamic> data,
  String empresaId,
) {
  final detalle = data['empresasDetalle'];
  final bloque = detalle is Map && detalle[empresaId] is Map
      ? detalle[empresaId] as Map
      : const {};
  final catalogo = bloque['firmasDocumentales'];
  if ((bloque['firmaActiva'] ?? data['firmaActiva']) == false) return const [];
  if (catalogo is List && catalogo.isNotEmpty) {
    return [
      for (final f in catalogo.whereType<Map>())
        FirmaOpcionDoc.fromMap(Map<String, dynamic>.from(f)),
    ];
  }
  final legacy = FirmaOpcionDoc.fromMap({
    'id': 'principal',
    'nombre': 'Firma principal',
    'urlFirma': bloque['urlFirma'] ?? data['urlFirma'],
    'pathFirma': bloque['pathFirma'] ?? data['pathFirma'],
    'firmaBlob': bloque['firmaBlob'] ?? data['firmaBlob'],
  });
  return (legacy.firmaBlob?.isNotEmpty == true ||
          legacy.pathFirma?.isNotEmpty == true ||
          legacy.urlFirma?.isNotEmpty == true)
      ? [legacy]
      : const [];
}
