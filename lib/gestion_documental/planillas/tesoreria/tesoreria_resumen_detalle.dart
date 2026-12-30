import 'dart:convert';
import 'package:flutter/material.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_ventana_pdf.dart';
import 'tesoreria_widgets.dart';

class DetalleResumenPresupuesto extends StatelessWidget {
  const DetalleResumenPresupuesto({
    super.key,
    required this.resumen,
    this.graficos = const [],
  });
  final ResumenPresupuesto resumen;

  /// En Web amplia van bajo Entradas, junto a la lista larga de Egresos.
  final List<Widget> graficos;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final horizontal =
          c.maxWidth >= 900 && MediaQuery.textScalerOf(context).scale(1) < 1.5;
      final entradas = _DetalleConceptos(
        titulo: 'Entradas · presupuesto y ejecución',
        filas: resumen.entradas.toList(),
        color: colorPresupuesto(context),
      );
      final egresos = _DetalleConceptos(
        titulo: 'Egresos · presupuesto y ejecución',
        filas: resumen.salidas.toList(),
        color: colorEjecutado(context),
      );
      if (horizontal) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [entradas, ...graficos],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: egresos),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [entradas, egresos, ...graficos],
      );
    },
  );
}

/// Un rubro por fila, también los que están en cero. En la tabla ancha todo va
/// en una línea; en el teléfono, el nombre y el porcentaje arriba y los dos
/// valores debajo de su título. No se pagina: por decisión del usuario se ven
/// todos los rubros del presupuesto a la vez, junto a su total.
class _DetalleConceptos extends StatelessWidget {
  const _DetalleConceptos({
    required this.titulo,
    required this.filas,
    required this.color,
  });
  final String titulo;
  final List<FilaPresupuesto> filas;
  final Color color;

  static const _estilo = TextStyle(fontSize: 12, height: 1.25);

  /// Un valor largo se reduce en vez de partirse en dos líneas.
  Widget _valor(String texto, TextStyle estilo, {bool izquierda = false}) =>
      Align(
        alignment: izquierda ? Alignment.centerLeft : Alignment.centerRight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(texto, maxLines: 1, style: estilo),
        ),
      );

  Widget _fila(
    BuildContext context, {
    required bool tabla,
    required String concepto,
    required String presupuesto,
    required String ejecutado,
    required String porcentaje,
    required TextStyle estilo,
    Color? colorEjecutado,
    String? nota,
  }) {
    final estiloEjecutado = estilo.copyWith(color: colorEjecutado);
    final nombre = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(concepto, style: estilo),
        if (nota != null)
          Text(
            nota,
            style: _estilo.copyWith(
              fontSize: 11,
              color: Theme.of(context).hintColor,
            ),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tabla ? 5 : 6),
      child: tabla
          ? Row(
              children: [
                Expanded(flex: 4, child: nombre),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: _valor(presupuesto, estilo)),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: _valor(ejecutado, estiloEjecutado)),
                const SizedBox(width: 8),
                SizedBox(width: 52, child: _valor(porcentaje, estilo)),
              ],
            )
          : Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: nombre),
                    const SizedBox(width: 8),
                    Text(
                      porcentaje,
                      style: estilo.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: _valor(presupuesto, estilo, izquierda: true),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _valor(ejecutado, estiloEjecutado)),
                  ],
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filas = [...this.filas]
      ..sort(
        (a, b) =>
            '${a.concepto['codigo']}'.compareTo('${b.concepto['codigo']}'),
      );
    String pct(int p, int e) =>
        p > 0 ? '${(e / p * 100).toStringAsFixed(1).replaceAll('.', ',')} %' : '—';
    final presupuesto = filas.fold<int>(0, (s, f) => s + f.presupuesto);
    final ejecutado = filas.fold<int>(0, (s, f) => s + f.ejecutado);
    final titulos = _estilo.copyWith(
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, c) {
            final tabla =
                c.maxWidth >= 420 &&
                MediaQuery.textScalerOf(context).scale(1) < 1.5;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                if (filas.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text('Sin rubros registrados.', style: _estilo),
                  )
                else ...[
                  _fila(
                    context,
                    tabla: tabla,
                    concepto:
                        '${filas.length} rubro${filas.length == 1 ? '' : 's'}',
                    presupuesto: 'Presupuesto',
                    ejecutado: 'Ejecutado',
                    porcentaje: '%',
                    estilo: titulos,
                  ),
                  const Divider(height: 1),
                  for (final f in filas) ...[
                    _fila(
                      context,
                      tabla: tabla,
                      concepto: '${f.concepto['codigo']} · ${f.concepto['nombre']}',
                      presupuesto: copTesoreria(f.presupuesto, entero: true),
                      ejecutado: copTesoreria(f.ejecutado, entero: true),
                      porcentaje: pct(f.presupuesto, f.ejecutado),
                      estilo: _estilo.copyWith(fontWeight: FontWeight.w500),
                      colorEjecutado: color,
                      nota:
                          f.tipo == 'entrada' &&
                              (f.entradasRegistradas != 0 ||
                                  f.ejecutadoManual != 0)
                          ? 'Recibos ${copTesoreria(f.entradasRegistradas, entero: true)}${f.ejecutadoManual == 0 ? '' : ' · Ajuste manual ${copTesoreria(f.ejecutadoManual, entero: true)}'}'
                          : null,
                    ),
                    const Divider(height: 1),
                  ],
                  _fila(
                    context,
                    tabla: tabla,
                    concepto: 'Total',
                    presupuesto: copTesoreria(presupuesto, entero: true),
                    ejecutado: copTesoreria(ejecutado, entero: true),
                    porcentaje: pct(presupuesto, ejecutado),
                    estilo: _estilo.copyWith(fontWeight: FontWeight.w800),
                    colorEjecutado: color,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class BotonPdfResumenTesoreria extends StatefulWidget {
  const BotonPdfResumenTesoreria({super.key, required this.ctx});
  final TesoreriaCtx ctx;
  @override
  State<BotonPdfResumenTesoreria> createState() =>
      _BotonPdfResumenTesoreriaState();
}

class _BotonPdfResumenTesoreriaState extends State<BotonPdfResumenTesoreria> {
  bool _ocupado = false;
  Future<void> _abrir() async {
    if (_ocupado) return;
    final ventana = VentanaPdf();
    setState(() => _ocupado = true);
    try {
      final r = await widget.ctx.operar('resumenPdf');
      final abrir = await ventana.mostrar(
        base64Decode(r['contenido'] as String),
        r['nombre'] as String,
      );
      if (abrir != null && mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Resumen PDF listo'),
            content: const Text('El navegador bloqueó la ventana nueva.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cerrar'),
              ),
              FilledButton(
                onPressed: () {
                  abrir();
                  Navigator.pop(ctx);
                },
                child: const Text('Abrir PDF'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      ventana.cerrar();
      if (mounted) {
        avisoTesoreria(context, mensajeErrorTesoreria(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _ocupado ? null : _abrir,
    icon: _ocupado
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.picture_as_pdf_outlined),
    label: const Text('Resumen PDF'),
  );
}
