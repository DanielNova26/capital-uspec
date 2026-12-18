// Resumen de Tesorería: el mes en curso, la cartera por edades y lo que
// falta por hacer, con un vistazo gráfico y su detalle.

import 'package:flutter/material.dart';

import 'tesoreria_graficos.dart';
import 'tesoreria_logic.dart';
import 'tesoreria_widgets.dart';

class ResumenTab extends StatelessWidget {
  const ResumenTab({super.key, required this.ctx, required this.irA});
  final TesoreriaCtx ctx;

  /// Abre otra pestaña por su nombre: terceros, presupuesto, cuentas, planillas.
  final ValueChanged<String> irA;

  @override
  Widget build(BuildContext context) {
    final periodo = periodoDe(ctx.hoy);
    final r = resumenPresupuestoMes(
      periodo: periodo,
      conceptos: ctx.conceptos,
      presupuesto: ctx.filas('presupuesto'),
      planillas: ctx.planillas,
      entradas: ctx.entradas,
      corte: ctx.hoyIso,
    );
    final cuentas = ctx.filas('cuentas');
    final porEdad = agruparCartera(cuentas, hoy: ctx.hoy, por: AgrupacionCartera.edad);
    final totales = totalesPorEdad(porEdad);
    final cartera = totales.values.fold<int>(0, (a, b) => a + b);
    final vencida = cartera - (totales[kEdadesCartera.first] ?? 0);
    final topTerceros = agruparCartera(
      cuentas,
      hoy: ctx.hoy,
      por: AgrupacionCartera.tercero,
      categoriasPorNit: ctx.categoriasPorNit,
    ).take(5).toList();
    final planillas = ctx.planillas;
    int contar(String e) => planillas.where((p) => estadoPlanilla(p) == e).length;
    int sumar(String e) => planillas
        .where((p) => estadoPlanilla(p) == e)
        .fold(0, (s, p) => s + ((p['totalCentavos'] as num?)?.toInt() ?? 0));
    const estados = ['borrador', 'en_firma', 'rechazada', 'aprobada_pago', 'pagada'];
    final mayor = estados.map(contar).reduce((a, b) => a > b ? a : b);
    final porCompletar = ctx.terceros
        .where((t) => t['conDatosPago'] == true && ((t['faltantes'] as List?) ?? const []).isNotEmpty)
        .length;
    final resultado = r.resultadoEjecutado;

    return LayoutBuilder(
      builder: (context, c) {
        final amplia = anchoAmplio(c, context);
        final util = c.maxWidth - (amplia ? 48 : 32);
        final mitad = amplia ? (util - 16) / 2 : util;
        final graficoMes = _Tarjeta(
          titulo: 'Presupuesto y ejecución · ${mesLargo(periodo)}',
          accion: TextButton(onPressed: () => irA('presupuesto'), child: const Text('Ver detalle')),
          child: GraficoPresupuestoMes(r, alto: 220),
        );
        final graficoEdades = _Tarjeta(
          titulo: 'Cuentas por pagar por edades',
          accion: TextButton(onPressed: () => irA('cuentas'), child: const Text('Ver detalle')),
          child: cartera == 0
              ? const VacioTesoreria('Sin cuentas por pagar abiertas.')
              : GraficoEdades(totales, alto: 220),
        );
        return ListView(
          padding: EdgeInsets.all(amplia ? 24 : 16),
          children: [
            EncabezadoTesoreria(
              titulo: 'Resumen',
              ayuda:
                  'Vista general de la empresa activa: presupuesto del mes en '
                  'curso, cuentas por pagar por edades, planillas y terceros por '
                  'completar. Toca "Ver detalle" para ir a cada pestaña.',
            ),
            const SizedBox(height: 12),
            ActualizacionCarteraTesoreria(ctx: ctx),
            const SizedBox(height: 12),
            FilaKpi([
              KpiTesoreria(
                titulo: 'Entradas del mes',
                valor: copTesoreria(r.entradasEjecutado),
                detalle: 'de ${copTesoreria(r.entradasPresupuesto)} presupuestado',
                avance: r.entradasPresupuesto > 0 ? r.entradasEjecutado / r.entradasPresupuesto : null,
                icono: Icons.south_west,
                color: colorPresupuesto(context),
              ),
              KpiTesoreria(
                titulo: 'Erogaciones del mes',
                valor: copTesoreria(r.salidasEjecutado),
                detalle: 'de ${copTesoreria(r.salidasPresupuesto)} presupuestado',
                avance: r.salidasPresupuesto > 0 ? r.salidasEjecutado / r.salidasPresupuesto : null,
                icono: Icons.north_east,
                color: colorEjecutado(context),
              ),
              KpiTesoreria(
                titulo: resultado >= 0 ? 'Superávit del mes' : 'Déficit del mes',
                valor: copTesoreria(resultado.abs()),
                avance: r.entradasPresupuesto > 0 ? resultado.abs() / r.entradasPresupuesto : null,
                etiquetaAvance: 'del presupuesto de entradas',
                icono: resultado >= 0 ? Icons.trending_up : Icons.trending_down,
                color: resultado >= 0 ? colorBueno(context) : colorCritico(context),
              ),
              KpiTesoreria(
                titulo: 'Cuentas por pagar',
                valor: copTesoreria(cartera),
                detalle: 'Vencido ${copTesoreria(vencida)}',
                avance: cartera > 0 ? vencida / cartera : null,
                etiquetaAvance: 'vencido',
                icono: Icons.receipt_long_outlined,
                color: vencida > 0 ? colorCritico(context) : null,
              ),
            ]),
            const SizedBox(height: 16),
            if (amplia)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: graficoMes),
                  const SizedBox(width: 16),
                  Expanded(child: graficoEdades),
                ],
              )
            else ...[
              graficoMes,
              const SizedBox(height: 12),
              graficoEdades,
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: mitad,
                  child: _Tarjeta(
                    titulo: 'Planillas',
                    accion: TextButton(onPressed: () => irA('planillas'), child: const Text('Abrir')),
                    child: Column(
                      children: [
                        for (final e in estados)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    EstadoTesoreriaChip(e),
                                    Text('${contar(e)} · ${copTesoreria(sumar(e))}'),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ExcludeSemantics(
                                  child: LinearProgressIndicator(
                                    value: mayor == 0 ? 0 : contar(e) / mayor,
                                    minHeight: 9,
                                    borderRadius: BorderRadius.circular(8),
                                    color: colorEstadoTesoreria(context, e),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (porCompletar > 0)
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_search_outlined, color: Colors.orange.shade800),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text('$porCompletar tercero${porCompletar == 1 ? '' : 's'} por completar'),
                                  ),
                                ],
                              ),
                              TextButton(onPressed: () => irA('terceros'), child: const Text('Completar')),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: mitad,
                  child: _Tarjeta(
                    titulo: 'Terceros con mayor saldo',
                    child: topTerceros.isEmpty
                        ? const VacioTesoreria('Sin saldos por pagar.')
                        : Column(
                            children: [
                              for (final f in topTerceros)
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(f.clave, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    f.vencido > 0 ? 'Vencido ${copTesoreria(f.vencido)}' : 'Al día',
                                  ),
                                  trailing: Text(
                                    copTesoreria(f.total),
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.child, this.accion});
  final String titulo;
  final Widget child;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Con texto grande la acción baja a la siguiente línea.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                titulo,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              ?accion,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}
