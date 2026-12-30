import 'dart:convert';
import 'package:flutter/material.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_graficos.dart';
import 'tesoreria_ventana_pdf.dart';
import 'tesoreria_widgets.dart';

class DetalleResumenPresupuesto extends StatelessWidget {
  const DetalleResumenPresupuesto({super.key, required this.resumen});
  final ResumenPresupuesto resumen;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final horizontal =
          c.maxWidth >= 1100 && MediaQuery.textScalerOf(context).scale(1) < 1.5;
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
            Expanded(child: entradas),
            const SizedBox(width: 16),
            Expanded(child: egresos),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [entradas, const SizedBox(height: 12), egresos],
      );
    },
  );
}

class _DetalleConceptos extends StatelessWidget {
  const _DetalleConceptos({
    required this.titulo,
    required this.filas,
    required this.color,
  });
  final String titulo;
  final List<FilaPresupuesto> filas;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final visibles =
        filas
            .where(
              (f) => f.presupuesto != 0 || f.ejecutado != 0 || f.reservado != 0,
            )
            .toList()
          ..sort(
            (a, b) =>
                '${a.concepto['codigo']}'.compareTo('${b.concepto['codigo']}'),
          );
    final presupuesto = filas.fold<int>(0, (s, f) => s + f.presupuesto);
    final ejecutado = filas.fold<int>(0, (s, f) => s + f.ejecutado);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, c) {
            final tabla =
                c.maxWidth >= 540 &&
                MediaQuery.textScalerOf(context).scale(1) < 1.5;
            const estilo = TextStyle(fontSize: 12, height: 1.25);
            Widget importes(
              String concepto,
              int p,
              int e, {
              bool total = false,
            }) {
              final pct = p > 0 ? '${(e / p * 100).toStringAsFixed(1)} %' : '—';
              final texto = estilo.copyWith(
                fontWeight: total ? FontWeight.w800 : FontWeight.w500,
              );
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: tabla
                    ? Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Text(concepto, style: texto),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              copTesoreria(p, entero: true),
                              textAlign: TextAlign.right,
                              style: texto,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: Text(
                              copTesoreria(e, entero: true),
                              textAlign: TextAlign.right,
                              style: texto.copyWith(color: color),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 55,
                            child: Text(
                              pct,
                              textAlign: TextAlign.right,
                              style: texto,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            concepto,
                            style: texto.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Presupuesto ${copTesoreria(p, entero: true)}',
                                style: texto,
                              ),
                              Text(
                                'Ejecutado ${copTesoreria(e, entero: true)}',
                                style: texto.copyWith(color: color),
                              ),
                              Text(pct, style: texto),
                            ],
                          ),
                        ],
                      ),
              );
            }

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
                const SizedBox(height: 8),
                if (tabla)
                  const Row(
                    children: [
                      Expanded(flex: 4, child: Text('Concepto', style: estilo)),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'Presupuesto',
                          textAlign: TextAlign.right,
                          style: estilo,
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'Ejecutado',
                          textAlign: TextAlign.right,
                          style: estilo,
                        ),
                      ),
                      SizedBox(width: 8),
                      SizedBox(
                        width: 55,
                        child: Text(
                          '%',
                          textAlign: TextAlign.right,
                          style: estilo,
                        ),
                      ),
                    ],
                  ),
                if (visibles.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Sin presupuesto ni ejecución en el mes.',
                      style: estilo,
                    ),
                  ),
                for (final f in visibles) ...[
                  importes(
                    '${f.concepto['codigo']} · ${f.concepto['nombre']}',
                    f.presupuesto,
                    f.ejecutado,
                  ),
                if (f.tipo == 'entrada' && (f.entradasRegistradas != 0 || f.ejecutadoManual != 0))
                    Text(
                      'Recibos ${copTesoreria(f.entradasRegistradas, entero: true)}${f.ejecutadoManual == 0 ? '' : ' · Ajuste manual ${copTesoreria(f.ejecutadoManual, entero: true)}'}',
                      style: estilo.copyWith(
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                  const Divider(height: 1),
                ],
                importes('Total', presupuesto, ejecutado, total: true),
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
