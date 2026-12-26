// Gráficos de Tesorería con fl_chart.
//
// Paleta categórica validada (orden fijo: azul, naranja, aguamarina) y rampa
// ordinal de un solo tono para las edades de cartera. Los textos usan la tinta
// del tema, nunca el color de la serie, y cada gráfico tiene su tabla debajo.

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'tesoreria_logic.dart';

bool _oscuro(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color colorPresupuesto(BuildContext c) =>
    _oscuro(c) ? const Color(0xFF338CED) : const Color(0xFF257DE0);
Color colorEjecutado(BuildContext c) =>
    _oscuro(c) ? const Color(0xFFE76624) : const Color(0xFFF47230);
Color colorReservado(BuildContext c) =>
    _oscuro(c) ? const Color(0xFF00A888) : const Color(0xFF00B894);

/// Verde y rojo de estado: siempre acompañados de ícono y texto.
Color colorBueno(BuildContext c) =>
    _oscuro(c) ? const Color(0xFF53C556) : const Color(0xFF006C10);
Color colorCritico(BuildContext c) => const Color(0xFFDC3C3D);

/// Ocho tonos validados para distinguir conceptos, en orden fijo.
Color colorConceptoEgreso(BuildContext c, int? posicion) {
  if (posicion == null) return Theme.of(c).colorScheme.outline;
  const claros = [
    0xFF257DE0, 0xFFF47230, 0xFF00B894, 0xFFF2A600, //
    0xFFEE7FAC, 0xFF008A17, 0xFF6A4CE2, 0xFFEC4647,
  ];
  const oscuros = [
    0xFF338CED, 0xFFE76624, 0xFF00A888, 0xFFD28E05, //
    0xFFE24D8B, 0xFF0AAC23, 0xFF9887EF, 0xFFEB6263,
  ];
  return Color((_oscuro(c) ? oscuros : claros)[posicion % 8]);
}

const _rampaEdades = [
  Color(0xFF84B9F3),
  Color(0xFF519CED),
  Color(0xFF257DE0),
  Color(0xFF1B64BE),
  Color(0xFF0F4A96),
  Color(0xFF0E3D7E),
];

Color _grid(BuildContext c) =>
    _oscuro(c) ? const Color(0xFF303030) : const Color(0xFFE7E7E7);
Color _tintaSecundaria(BuildContext c) =>
    _oscuro(c) ? const Color(0xFF9C9C9C) : const Color(0xFF666666);

/// Escala del eje: múltiplo "redondo" por encima del máximo.
double _techo(double maximo) {
  if (maximo <= 0) return 1;
  final exp = math.pow(10, (math.log(maximo) / math.ln10).floor()).toDouble();
  for (final m in [1, 2, 2.5, 5, 10]) {
    if (m * exp >= maximo) return m * exp;
  }
  return 10 * exp;
}

class LeyendaTesoreria extends StatelessWidget {
  const LeyendaTesoreria(this.items, {super.key});
  final Map<String, Color> items;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 6,
    children: [
      for (final e in items.entries)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: e.value,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            // Con texto grande en un teléfono la etiqueta baja de línea.
            Flexible(
              child: Text(
                e.key,
                style: TextStyle(
                  fontSize: 12,
                  color: _tintaSecundaria(context),
                ),
              ),
            ),
          ],
        ),
    ],
  );
}

FlTitlesData _titulos(
  BuildContext context, {
  required List<String> etiquetas,
  required double intervalo,
}) => FlTitlesData(
  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
  leftTitles: AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      reservedSize: 64,
      interval: intervalo,
      getTitlesWidget: (v, meta) => v == meta.max && v != 0
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                copTesoreria((v * 100).round(), compacto: true),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10,
                  color: _tintaSecundaria(context),
                ),
              ),
            ),
    ),
  ),
  bottomTitles: AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      reservedSize: 30,
      getTitlesWidget: (v, meta) {
        final i = v.toInt();
        if (i < 0 || i >= etiquetas.length) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            etiquetas[i],
            style: TextStyle(fontSize: 11, color: _tintaSecundaria(context)),
          ),
        );
      },
    ),
  ),
);

/// Presupuesto frente a ejecución del mes: entradas y erogaciones.
class GraficoPresupuestoMes extends StatelessWidget {
  const GraficoPresupuestoMes(this.r, {super.key, this.alto = 240});
  final ResumenPresupuesto r;
  final double alto;

  @override
  Widget build(BuildContext context) {
    final p = colorPresupuesto(context);
    final e = colorEjecutado(context);
    final res = colorReservado(context);
    final grupos = [
      [r.entradasPresupuesto, r.entradasEjecutado, null],
      [r.salidasPresupuesto, r.salidasEjecutado, r.salidasReservado],
    ];
    final maximo = grupos
        .expand((g) => g)
        .whereType<int>()
        .fold<int>(0, math.max)
        .toDouble();
    final techo = _techo(maximo / 100);
    const nombres = ['Presupuesto', 'Ejecutado', 'En planillas'];
    final grafico = SizedBox(
      height: (alto - 40).clamp(120, 200).toDouble(),
      child: BarChart(
        BarChartData(
          maxY: techo,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: techo / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: _grid(context), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(
            context,
            etiquetas: const ['Entradas', 'Egresos'],
            intervalo: techo / 4,
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                '${nombres[ri]}\n${copTesoreria((rod.toY * 100).round())}',
                const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          barGroups: [
            for (var g = 0; g < grupos.length; g++)
              BarChartGroupData(
                x: g,
                barsSpace: 2,
                barRods: [
                  for (var i = 0; i < 3; i++)
                    if (grupos[g][i] != null)
                      BarChartRodData(
                        toY: grupos[g][i]! / 100,
                        width: 16,
                        color: [p, e, res][i],
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                ],
              ),
          ],
        ),
      ),
    );
    Widget cifras(int grupo) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          grupo == 0 ? 'Entradas' : 'Egresos',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        for (final (i, total) in grupos[grupo].indexed)
          if (total != null && (i < 2 || total != 0))
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(nombres[i], style: Theme.of(context).textTheme.bodySmall),
                Text(
                  copTesoreria(total, entero: true),
                  style: TextStyle(
                    color: [p, e, res][i],
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        final lateral =
            c.maxWidth >= 520 &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        final anchoCifra = c.maxWidth >= 360
            ? (c.maxWidth - 12) / 2
            : c.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LeyendaTesoreria({
              'Presupuesto': p,
              'Ejecutado': e,
              'En planillas (reservado)': res,
            }),
            const SizedBox(height: 8),
            if (lateral)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: grafico),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 164,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        cifras(0),
                        const SizedBox(height: 8),
                        cifras(1),
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              grafico,
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < grupos.length; i++)
                    SizedBox(width: anchoCifra, child: cifras(i)),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Torta con el peso de cada concepto en las erogaciones. La lista al lado da
/// el nombre, el valor y el porcentaje exactos de cada porción.
class GraficoDistribucionEgresos extends StatefulWidget {
  const GraficoDistribucionEgresos(this.r, {super.key});
  final ResumenPresupuesto r;

  @override
  State<GraficoDistribucionEgresos> createState() =>
      _GraficoDistribucionEgresosState();
}

class _GraficoDistribucionEgresosState
    extends State<GraficoDistribucionEgresos> {
  bool? _presupuesto;
  int? _tocada;

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    // Sin ejecución todavía, lo útil es ver cómo se reparte el presupuesto.
    final presupuesto = _presupuesto ?? r.salidasEjecutado == 0;
    final porciones = distribucionEgresos(
      r.salidas,
      presupuesto ? (f) => f.presupuesto : (f) => f.ejecutado,
    );
    final total = porciones.fold<int>(0, (s, p) => s + p.valor);
    final tocada = _tocada != null && _tocada! < porciones.length
        ? _tocada
        : null;
    final tema = Theme.of(context);

    final torta = SizedBox.square(
      dimension: 190,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              startDegreeOffset: -90,
              sectionsSpace: 2,
              centerSpaceRadius: 46,
              pieTouchData: PieTouchData(
                touchCallback: (evento, respuesta) {
                  final i = evento.isInterestedForInteractions
                      ? respuesta?.touchedSection?.touchedSectionIndex
                      : null;
                  final nueva = i == null || i < 0 ? null : i;
                  if (nueva != _tocada) setState(() => _tocada = nueva);
                },
              ),
              sections: [
                for (final (i, p) in porciones.indexed)
                  PieChartSectionData(
                    value: p.valor / 100,
                    color: colorConceptoEgreso(context, p.color),
                    radius: i == tocada ? 48 : 42,
                    showTitle: false,
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 82,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tocada == null
                    ? copTesoreria(total, compacto: true, entero: true)
                    : porcentajeTesoreria(porciones[tocada].valor, total),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final lista = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, p) in porciones.indexed)
          Container(
            color: i == tocada ? tema.colorScheme.surfaceContainerHighest : null,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 3, right: 8),
                  decoration: BoxDecoration(
                    color: colorConceptoEgreso(context, p.color),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.nombre),
                      Text(
                        copTesoreria(p.valor, entero: true),
                        style: tema.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  porcentajeTesoreria(p.valor, total),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (valor, nombre) in const [
              (false, 'Ejecutado'),
              (true, 'Presupuesto'),
            ])
              ChoiceChip(
                selected: presupuesto == valor,
                label: Text(nombre),
                onSelected: (_) => setState(() {
                  _presupuesto = valor;
                  _tocada = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (total == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              presupuesto
                  ? 'Sin erogaciones presupuestadas.'
                  : 'Sin erogaciones ejecutadas.',
              textAlign: TextAlign.center,
            ),
          )
        else
          LayoutBuilder(
            builder: (context, c) =>
                c.maxWidth >= MediaQuery.textScalerOf(context).scale(44) * 10
                ? Row(
                    children: [
                      torta,
                      const SizedBox(width: 20),
                      Expanded(child: lista),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: torta),
                      const SizedBox(height: 12),
                      lista,
                    ],
                  ),
          ),
      ],
    );
  }
}

/// Cartera por edades: una barra por rango, de corriente a más de 60 días.
class GraficoEdades extends StatelessWidget {
  const GraficoEdades(this.totales, {super.key, this.alto = 220});
  final Map<String, int> totales;
  final double alto;

  static const etiquetas = [
    'Corriente',
    '1-10',
    '11-20',
    '21-30',
    '31-60',
    '+60',
  ];

  @override
  Widget build(BuildContext context) {
    final valores = [for (final e in kEdadesCartera) (totales[e] ?? 0) / 100];
    final techo = _techo(valores.fold<double>(0, math.max));
    return SizedBox(
      height: alto,
      child: BarChart(
        BarChartData(
          maxY: techo,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: techo / 4,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: _grid(context), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(
            context,
            etiquetas: etiquetas,
            intervalo: techo / 4,
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                '${kEdadesCartera[group.x]}\n${copTesoreria((rod.toY * 100).round())}',
                const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < valores.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: valores[i],
                    width: 26,
                    color: edadMayor30(kEdadesCartera[i])
                        ? colorCritico(context)
                        : _rampaEdades[i],
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Barra de avance horizontal con su porcentaje en texto.
class AvanceTesoreria extends StatelessWidget {
  const AvanceTesoreria(this.fraccion, {super.key, this.ancho = 110});
  final double? fraccion;
  final double ancho;

  @override
  Widget build(BuildContext context) {
    final f = fraccion;
    final excedido = f != null && f > 1;
    return SizedBox(
      width: ancho,
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: f == null ? 0 : f.clamp(0, 1).toDouble(),
                minHeight: 8,
                color: excedido
                    ? colorCritico(context)
                    : colorEjecutado(context),
                backgroundColor: _grid(context),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: ancho * 0.6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                f == null ? '—' : '${(f * 100).round()} %',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: excedido ? colorCritico(context) : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
