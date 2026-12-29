// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../widgets/gd_pdf_preview.dart';

class AnexoPdfMemoria extends StatefulWidget {
  const AnexoPdfMemoria({super.key, required this.bytes, required this.nombre});
  final Uint8List bytes;
  final String nombre;
  @override
  State<AnexoPdfMemoria> createState() => _AnexoPdfMemoriaState();
}

class _AnexoPdfMemoriaState extends State<AnexoPdfMemoria> {
  late final String _url = html.Url.createObjectUrlFromBlob(
    html.Blob([widget.bytes], 'application/pdf'),
  );
  @override
  void dispose() {
    html.Url.revokeObjectUrl(_url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => buildGdPdfPreview(
    url: _url,
    pdfFuture: Future.value(widget.bytes),
    fileName: widget.nombre,
  );
}
