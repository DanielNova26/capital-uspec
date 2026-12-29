import 'dart:typed_data';

const maxAnexosPlanilla = 10;
const maxBytesAnexoPlanilla = 5 * 1024 * 1024;

class AnexoPlanilla {
  const AnexoPlanilla({
    required this.id,
    required this.nombre,
    required this.tipo,
    required this.bytes,
  });
  final String id;
  final String nombre;
  final String tipo;
  final int bytes;
  factory AnexoPlanilla.fromMap(Map<String, dynamic> m) => AnexoPlanilla(
    id: '${m['id'] ?? ''}',
    nombre: '${m['nombre'] ?? ''}',
    tipo: '${m['tipo'] ?? ''}',
    bytes: (m['bytes'] as num?)?.toInt() ?? 0,
  );
  Map<String, dynamic> toMap() => {
    'id': id,
    'nombre': nombre,
    'tipo': tipo,
    'bytes': bytes,
  };
  static List<AnexoPlanilla> lista(Object? value) => value is List
      ? value
            .whereType<Map>()
            .map((v) => AnexoPlanilla.fromMap(Map<String, dynamic>.from(v)))
            .toList()
      : const [];
  String get tamano => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).ceil()} KB';
}

class AnexoLocalPlanilla {
  AnexoLocalPlanilla({required this.nombre, required this.contenido}) {
    if (nombre.trim().isEmpty ||
        nombre.length > 160 ||
        nombre.contains(RegExp(r'[\\/]'))) {
      throw const FormatException(
        'El nombre del anexo debe tener hasta 160 caracteres.',
      );
    }
    if (contenido.isEmpty || contenido.length > maxBytesAnexoPlanilla) {
      throw const FormatException('Cada anexo debe pesar hasta 5 MB.');
    }
    final n = nombre.toLowerCase();
    tipo = n.endsWith('.pdf')
        ? 'application/pdf'
        : n.endsWith('.png')
        ? 'image/png'
        : (n.endsWith('.jpg') || n.endsWith('.jpeg'))
        ? 'image/jpeg'
        : '';
    final png = [137, 80, 78, 71, 13, 10, 26, 10];
    final valido = tipo == 'application/pdf'
        ? contenido.length >= 5 &&
              String.fromCharCodes(contenido.take(5)) == '%PDF-'
        : tipo == 'image/png'
        ? contenido.length >= 8 &&
              png.indexed.every((v) => contenido[v.$1] == v.$2)
        : tipo == 'image/jpeg' &&
              contenido.length >= 3 &&
              contenido[0] == 255 &&
              contenido[1] == 216 &&
              contenido[2] == 255;
    if (!valido) {
      throw const FormatException('Adjunta un PDF, PNG o JPG válido.');
    }
  }
  final String nombre;
  final Uint8List contenido;
  late final String tipo;
  AnexoPlanilla get descriptor => AnexoPlanilla(
    id: '',
    nombre: nombre,
    tipo: tipo,
    bytes: contenido.length,
  );
}
