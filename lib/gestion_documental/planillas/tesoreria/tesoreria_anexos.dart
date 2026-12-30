import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../pp_anexos_models.dart';
import 'anexo_pdf_memoria.dart';
import 'tesoreria_service.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_widgets.dart';

Future<void> guardarAnexosPlanilla(
  TesoreriaCtx ctx,
  String id,
  List<AnexoLocalPlanilla> archivos, {
  void Function(AnexoLocalPlanilla, List<AnexoPlanilla>)? onSubido,
}) async {
  for (final a in [...archivos]) {
    final r = await ctx.operar('subirAnexoPlanilla', {
      'id': id,
      'nombre': a.nombre,
      'contenido': base64Encode(a.contenido),
    });
    onSubido?.call(a, AnexoPlanilla.lista(r['anexos']));
  }
}

Future<Uint8List> leerAnexoPlanilla(
  OperarTesoreria operar,
  AnexoPlanilla a, {
  String? id,
  String? firmaId,
}) async {
  final r = await operar('verAnexoPlanilla', {
    if (firmaId == null) 'id': id else 'firmaId': firmaId,
    'anexoId': a.id,
  });
  final bytes = base64Decode(r['contenido'] as String);
  if (bytes.length != a.bytes || bytes.length > maxBytesAnexoPlanilla) {
    throw StateError('El archivo no coincide con el anexo. Vuelve a intentar.');
  }
  return bytes;
}

Future<void> mostrarAnexoPlanilla(
  BuildContext context,
  AnexoPlanilla a,
  Future<Uint8List> Function() cargar,
) => showDialog<void>(
  context: context,
  builder: (_) => PointerInterceptor(
    child: _VistaAnexo(anexo: a, cargar: cargar),
  ),
);

class _VistaAnexo extends StatefulWidget {
  const _VistaAnexo({required this.anexo, required this.cargar});
  final AnexoPlanilla anexo;
  final Future<Uint8List> Function() cargar;
  @override
  State<_VistaAnexo> createState() => _VistaAnexoState();
}

class _VistaAnexoState extends State<_VistaAnexo> {
  late Future<Uint8List> _datos = Future.sync(widget.cargar);
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: EdgeInsets.all(size.width < 768 ? 8 : 24),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(1160, size.width - 16),
        height: math.min(850, size.height - 32),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.attach_file, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: widget.anexo.nombre,
                          child: Text(
                            widget.anexo.nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          'Vista previa · ${widget.anexo.tamano}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar vista previa',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<Uint8List>(
                future: _datos,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'No se pudo abrir el anexo. Verifica tu acceso y vuelve a intentar.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () => setState(
                                () => _datos = Future.sync(widget.cargar),
                              ),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (widget.anexo.tipo == 'application/pdf') {
                    return AnexoPdfMemoria(
                      bytes: snap.data!,
                      nombre: widget.anexo.nombre,
                    );
                  }
                  return ColoredBox(
                    color: Colors.white,
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 5,
                      child: Center(
                        child: Image.memory(
                          snap.data!,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Text('No se pudo mostrar la imagen.'),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ListaAnexosPlanilla extends StatelessWidget {
  const ListaAnexosPlanilla({
    super.key,
    required this.anexos,
    required this.cargar,
    this.onQuitar,
  });
  final List<AnexoPlanilla> anexos;
  final Future<Uint8List> Function(AnexoPlanilla) cargar;
  final void Function(AnexoPlanilla)? onQuitar;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final a in anexos)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(
                a.tipo == 'application/pdf'
                    ? Icons.picture_as_pdf_outlined
                    : Icons.image_outlined,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      a.tamano,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Vista previa de ${a.nombre}',
                icon: const Icon(Icons.visibility_outlined),
                onPressed: () =>
                    mostrarAnexoPlanilla(context, a, () => cargar(a)),
              ),
              if (onQuitar != null)
                IconButton(
                  tooltip: 'Quitar ${a.nombre}',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => onQuitar!(a),
                ),
            ],
          ),
        ),
    ],
  );
}

Future<List<AnexoLocalPlanilla>?> elegirArchivosAnexoPlanilla({
  required int cantidadActual,
}) async {
  final r = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
    allowMultiple: true,
    withData: true,
  );
  if (r == null) return null;
  if (r.files.length + cantidadActual > maxAnexosPlanilla) {
    throw const FormatException(
      'Puedes adjuntar hasta diez archivos por planilla.',
    );
  }
  return [for (final f in r.files) _archivoSeleccionado(f)];
}

AnexoLocalPlanilla _archivoSeleccionado(PlatformFile f) {
  if (f.bytes == null || f.size > maxBytesAnexoPlanilla) {
    throw const FormatException('Cada anexo debe pesar hasta 5 MB.');
  }
  return AnexoLocalPlanilla(nombre: f.name, contenido: f.bytes!);
}

class SeleccionAnexosPlanilla extends StatelessWidget {
  const SeleccionAnexosPlanilla({
    super.key,
    required this.archivos,
    required this.onChanged,
    this.habilitado = true,
    this.existentes = 0,
  });
  final List<AnexoLocalPlanilla> archivos;
  final ValueChanged<List<AnexoLocalPlanilla>> onChanged;
  final bool habilitado;
  final int existentes;
  Future<void> _elegir(BuildContext context) async {
    try {
      final nuevos = await elegirArchivosAnexoPlanilla(
        cantidadActual: archivos.length + existentes,
      );
      if (nuevos == null || !context.mounted) return;
      onChanged([...archivos, ...nuevos]);
    } catch (e) {
      if (context.mounted) {
        avisoTesoreria(
          context,
          e is FormatException
              ? e.message
              : 'No se pudieron seleccionar los anexos.',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(
        context,
      ).colorScheme.primaryContainer.withValues(alpha: 0.22),
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            const Text(
              'Anexos de soporte (opcional)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            OutlinedButton.icon(
              onPressed:
                  habilitado && archivos.length + existentes < maxAnexosPlanilla
                  ? () => _elegir(context)
                  : null,
              icon: const Icon(Icons.attach_file, size: 18),
              label: const Text('Adjuntar'),
            ),
          ],
        ),
        const Text(
          'Recibos, facturas u otros soportes. PDF, PNG o JPG · hasta 5 MB por archivo.',
        ),
        if (archivos.isNotEmpty)
          ListaAnexosPlanilla(
            anexos: [
              for (var i = 0; i < archivos.length; i++)
                AnexoPlanilla(
                  id: '$i',
                  nombre: archivos[i].nombre,
                  tipo: archivos[i].tipo,
                  bytes: archivos[i].contenido.length,
                ),
            ],
            cargar: (a) async => archivos[int.parse(a.id)].contenido,
            onQuitar: !habilitado
                ? null
                : (a) => onChanged([...archivos]..removeAt(int.parse(a.id))),
          ),
      ],
    ),
  );
}

Future<void> editarAnexosBorrador(
  BuildContext context,
  TesoreriaCtx ctx,
  TesoreriaDato p,
) async {
  var actuales = AnexoPlanilla.lista(p['anexos']);
  var archivos = <AnexoLocalPlanilla>[];
  var ocupado = false;
  String? error;
  await mostrarFormularioTesoreria<void>(
    context,
    titulo: 'Anexos · ${folioPlanilla(p)}',
    ancho: 700,
    cuerpo: (dctx, actualizar) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListaAnexosPlanilla(
          anexos: actuales,
          cargar: (a) => leerAnexoPlanilla(ctx.operar, a, id: '${p['id']}'),
          onQuitar: ocupado
              ? null
              : (a) async {
                  actualizar(() {
                    ocupado = true;
                    error = null;
                  });
                  try {
                    final r = await ctx.operar('quitarAnexoPlanilla', {
                      'id': p['id'],
                      'anexoId': a.id,
                    });
                    actuales = AnexoPlanilla.lista(r['anexos']);
                    await ctx.recargar();
                  } catch (e) {
                    error = mensajeErrorTesoreria(e);
                  } finally {
                    if (dctx.mounted) actualizar(() => ocupado = false);
                  }
                },
        ),
        SeleccionAnexosPlanilla(
          archivos: archivos,
          existentes: actuales.length,
          habilitado: !ocupado,
          onChanged: (v) => actualizar(() => archivos = v),
        ),
        if (ocupado) const LinearProgressIndicator(),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(dctx).colorScheme.error),
          ),
      ],
    ),
    acciones: (dctx, actualizar) => [
      TextButton(
        onPressed: ocupado ? null : () => Navigator.pop(dctx),
        child: const Text('Cerrar'),
      ),
      FilledButton(
        onPressed: ocupado || archivos.isEmpty
            ? null
            : () async {
                actualizar(() {
                  ocupado = true;
                  error = null;
                });
                try {
                  await guardarAnexosPlanilla(
                    ctx,
                    '${p['id']}',
                    archivos,
                    onSubido: (a, lista) {
                      archivos = [...archivos]..remove(a);
                      actuales = lista;
                      if (dctx.mounted) actualizar(() {});
                    },
                  );
                  await ctx.recargar();
                  if (dctx.mounted) Navigator.pop(dctx);
                } catch (e) {
                  error = mensajeErrorTesoreria(e);
                } finally {
                  if (dctx.mounted) actualizar(() => ocupado = false);
                }
              },
        child: const Text('Guardar anexos'),
      ),
    ],
  );
}
