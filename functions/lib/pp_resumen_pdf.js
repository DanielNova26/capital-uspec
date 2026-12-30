"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.pesosResumen = exports.RESUMEN_PDF_TEMPLATE = void 0;
exports.generarResumenTesoreriaPdf = generarResumenTesoreriaPdf;
const pdf_lib_1 = require("pdf-lib");
const pp_tesoreria_policy_1 = require("./pp_tesoreria_policy");
exports.RESUMEN_PDF_TEMPLATE = {
    label: "Tesorería · resumen con PDF", moduleId: "planillas_pago",
    description: "Resumen del presupuesto y ejecución por concepto con el informe PDF adjunto.",
    defaultText: "Resumen de Tesorería de {empresa}, período {periodo}, corte {corte}. Entradas ejecutadas: {entradas}. Egresos ejecutados: {salidas}. Caja neta: {resultado}. Consulta el presupuesto y la ejecución por concepto en el PDF adjunto.",
    placeholders: ["empresa", "periodo", "corte", "entradas", "salidas", "resultado"],
    variableInfo: {
        empresa: { label: "Empresa", sample: "UNIÓN TEMPORAL ALFA" }, periodo: { label: "Mes", sample: "diciembre 2026" },
        corte: { label: "Fecha de corte", sample: "28/12/2026" }, entradas: { label: "Entradas ejecutadas", sample: "$ 19.039.000" },
        salidas: { label: "Egresos ejecutados", sample: "$ 10.735.000" }, resultado: { label: "Caja neta", sample: "$ 8.304.000" },
    },
    metaName: "tesoreria_resumen_pdf", metaLanguage: "es", metaCategory: "UTILITY", documentHeader: true,
};
const pesosResumen = (v) => "$ " + Math.round(v / 100).toLocaleString("es-CO");
exports.pesosResumen = pesosResumen;
async function generarResumenTesoreriaPdf(input) {
    const doc = await pdf_lib_1.PDFDocument.create();
    const font = await doc.embedFont(pdf_lib_1.StandardFonts.Helvetica);
    const bold = await doc.embedFont(pdf_lib_1.StandardFonts.HelveticaBold);
    const azul = (0, pdf_lib_1.rgb)(.09, .28, .54);
    const naranja = (0, pdf_lib_1.rgb)(.96, .43, .13);
    const tenue = (0, pdf_lib_1.rgb)(.94, .96, .98);
    const safe = (v) => [...String(v ?? "").replace(/\s+/g, " ")].map((c) => {
        try {
            font.encodeText(c);
            return c;
        }
        catch {
            return "?";
        }
    }).join("");
    const lineas = (v, ancho, size = 9) => {
        const texto = safe(v);
        const out = [];
        let actual = "";
        for (const c of texto) {
            if (actual && font.widthOfTextAtSize(actual + c, size) > ancho) {
                out.push(actual);
                actual = "";
            }
            actual += c;
        }
        return [...out, actual];
    };
    let pagina = doc.addPage([842, 595]);
    let y = 0;
    const nueva = (primera = false) => {
        if (!primera)
            pagina = doc.addPage([842, 595]);
        pagina.drawRectangle({ x: 0, y: 533, width: 842, height: 62, color: azul });
        pagina.drawText(safe(input.empresa).slice(0, 100), { x: 28, y: 567, size: 13, font: bold, color: (0, pdf_lib_1.rgb)(1, 1, 1) });
        pagina.drawText(`Resumen de Tesorería | ${input.corte.slice(0, 7)} | corte ${input.corte}`, {
            x: 28, y: 545, size: 11, font, color: (0, pdf_lib_1.rgb)(1, 1, 1)
        });
        y = 509;
    };
    nueva(true);
    const texto = (v, x, at, size = 9, fuerte = false) => pagina.drawText(safe(v), { x, y: at, size, font: fuerte ? bold : font, color: azul });
    const titulo = (v) => {
        if (y < 100)
            nueva();
        texto(v, 28, y, 12, true);
        y -= 22;
    };
    const tabla = (headers, rows, widths) => {
        const cabecera = () => {
            if (y < 78)
                nueva();
            pagina.drawRectangle({ x: 24, y: y - 6, width: 794, height: 21, color: tenue });
            let x = 28;
            headers.forEach((h, i) => {
                texto(h, x, y, 9, true);
                x += widths[i];
            });
            y -= 23;
        };
        cabecera();
        for (const row of rows) {
            const cells = row.map((v, i) => lineas(v, widths[i] - 10));
            const alto = Math.max(1, ...cells.map((a) => a.length)) * 12 + 8;
            if (y - alto < 43) {
                nueva();
                cabecera();
            }
            let x = 28;
            cells.forEach((ls, i) => {
                ls.forEach((l, n) => texto(l, x, y - n * 12));
                x += widths[i];
            });
            y -= alto;
            pagina.drawLine({ start: { x: 28, y: y + 5 }, end: { x: 814, y: y + 5 }, color: tenue });
        }
        if (!rows.length) {
            texto("Sin movimientos en este período.", 28, y);
            y -= 22;
        }
        y -= 12;
    };
    const r = input.resumen;
    titulo("Presupuesto y ejecución del mes (COP, valores enteros)");
    tabla(["Concepto", "Presupuestado", "Ejecutado", "En firma", "% ejecución"], [
        ["Entradas", (0, exports.pesosResumen)(r.entradas.presupuesto), (0, exports.pesosResumen)(r.entradas.ejecutado), "$ 0",
            r.entradas.presupuesto > 0 ? (r.entradas.ejecutado / r.entradas.presupuesto * 100).toFixed(1) + "%" : "Sin presupuesto"],
        ["Egresos", (0, exports.pesosResumen)(r.salidas.presupuesto), (0, exports.pesosResumen)(r.salidas.ejecutado), (0, exports.pesosResumen)(r.salidas.reservado),
            r.salidas.presupuesto > 0 ? (r.salidas.ejecutado / r.salidas.presupuesto * 100).toFixed(1) + "%" : "Sin presupuesto"],
        ["Caja neta", (0, exports.pesosResumen)(r.entradas.presupuesto - r.salidas.presupuesto),
            (0, exports.pesosResumen)(r.entradas.ejecutado - r.salidas.ejecutado), "", ""],
    ], [255, 145, 145, 125, 115]);
    // Barras con la misma escala y leyenda que la pantalla.
    const max = Math.max(1, r.entradas.presupuesto, r.entradas.ejecutado, r.salidas.presupuesto, r.salidas.ejecutado);
    for (const [nombre, valores] of [["Entradas", r.entradas], ["Egresos", r.salidas]]) {
        texto(nombre, 28, y + 1, 9, true);
        pagina.drawRectangle({ x: 105, y, width: Math.max(0, valores.presupuesto) / max * 660, height: 7, color: azul });
        pagina.drawRectangle({ x: 105, y: y - 9, width: Math.max(0, valores.ejecutado) / max * 660, height: 7, color: naranja });
        y -= 28;
    }
    texto("Azul: presupuesto | Naranja: ejecutado. Egresos ejecutados desde la firma de Gerencia.", 28, y, 8);
    y -= 27;
    for (const tipo of ["entrada", "salida"]) {
        titulo(tipo === "entrada" ? "Entradas por concepto" : "Egresos por concepto");
        const filas = r.filas.filter((f) => f.tipo === tipo && (f.activo || f.presupuesto || f.ejecutado || f.reservado))
            .sort((a, b) => String(a.codigo).localeCompare(String(b.codigo)));
        tabla(["Código / concepto", "Presupuestado", "Ejecutado", "En firma", "% ejecución"], filas.map((f) => [
            `${f.codigo} · ${f.nombre}`, (0, exports.pesosResumen)(f.presupuesto), (0, exports.pesosResumen)(f.ejecutado), (0, exports.pesosResumen)(f.reservado),
            f.presupuesto > 0 ? (f.ejecutado / f.presupuesto * 100).toFixed(1) + "%" : "Sin presupuesto",
        ]), [255, 145, 145, 125, 115]);
    }
    titulo("Entradas registradas: recibos y referencias");
    const entradas = input.entradas.filter((e) => String(e.fecha).startsWith(input.corte.slice(0, 7)) && e.fecha <= input.corte)
        .sort((a, b) => String(a.fecha).localeCompare(String(b.fecha)));
    tabla(["Fecha", "Recibo / referencia", "Concepto", "Observación", "Valor"], entradas.map((e) => [
        e.fecha, `${e.numeroRecibo || "Sin número"} ${e.referencia || ""}`,
        r.filas.find((f) => f.conceptoId === e.conceptoId)?.nombre || "", e.observacion || "", (0, exports.pesosResumen)(e.valorCentavos),
    ]), [85, 180, 210, 185, 125]);
    const edades = new Map();
    for (const c of input.cuentas.filter((f) => ["pendiente", "reservada"].includes(f.estado))) {
        const edad = (0, pp_tesoreria_policy_1.edadCartera)(String(c.vencimiento), input.corte);
        edades.set(edad, (edades.get(edad) || 0) + Number(c.saldoCentavos || 0));
    }
    if (edades.size) {
        titulo("Cuentas por pagar: saldo vigente por edad");
        tabla(["Edad", "Saldo"], [...edades].map(([e, v]) => [e, (0, exports.pesosResumen)(v)]), [520, 265]);
    }
    else {
        if (y < 55)
            nueva();
        texto("Cuentas por pagar: sin saldos pendientes.", 28, y, 10, true);
    }
    const pages = doc.getPages();
    pages.forEach((p, i) => p.drawText(`Página ${i + 1} de ${pages.length} | Empresa activa | Saldos vigentes al generar`, {
        x: 28, y: 22, size: 8, font, color: azul
    }));
    return doc.save();
}
