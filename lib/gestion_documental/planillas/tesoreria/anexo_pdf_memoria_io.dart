import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../widgets/gd_pdf_preview.dart';

class AnexoPdfMemoria extends StatelessWidget {
  const AnexoPdfMemoria({super.key, required this.bytes, required this.nombre});
  final Uint8List bytes;
  final String nombre;
  @override
  Widget build(BuildContext context) => buildGdPdfPreview(
    url: '',
    pdfFuture: Future.value(bytes),
    fileName: nombre,
  );
}
