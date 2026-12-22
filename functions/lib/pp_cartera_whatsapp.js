"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.pesosCartera = exports.CARTERA_CONFIG = void 0;
exports.normalizarCarteraSchedule = normalizarCarteraSchedule;
exports.diaCartera = diaCartera;
exports.filasCartera = filasCartera;
exports.generarCarteraPdf = generarCarteraPdf;
const pdf_lib_1 = require("pdf-lib");
const pp_tesoreria_policy_1 = require("./pp_tesoreria_policy");
exports.CARTERA_CONFIG = "TBL_PP_TESORERIA_CARTERA_CONFIG";
function normalizarCarteraSchedule(value) {
    const p = (value || {});
    const days = Array.isArray(p.days) ? [...new Set(p.days.filter((d) => typeof d === "number" && Number.isInteger(d) && d >= 1 && d <= 7))].sort() : [];
    const date = (v) => {
        if (v == null || v === "")
            return "";
        if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(v) ||
            !Number.isFinite(Date.parse(v)) || new Date(v).toISOString().slice(0, 10) !== v) {
            throw new Error("Fecha inválida.");
        }
        return v;
    };
    const desde = date(p.desde);
    const hasta = date(p.hasta);
    if (desde && hasta && desde > hasta)
        throw new Error("El rango de fechas está invertido.");
    if (p.enabled === true && !days.length)
        throw new Error("Selecciona al menos un día de envío.");
    return { enabled: p.enabled === true, days, desde, hasta };
}
function diaCartera(hoy) {
    return new Date(hoy + "T12:00:00Z").getUTCDay() || 7;
}
function filasCartera(cuentas, empresaId, config) {
    return cuentas.filter((c) => c.empresaId === empresaId &&
        ["pendiente", "reservada"].includes(c.estado) &&
        Number.isSafeInteger(c.saldoCentavos) && c.saldoCentavos > 0 &&
        (!config.desde || (c.fechaFactura && c.fechaFactura >= config.desde)) &&
        (!config.hasta || (c.fechaFactura && c.fechaFactura <= config.hasta)))
        .sort((a, b) => String(a.vencimiento || "").localeCompare(String(b.vencimiento || "")) ||
        String(a.proveedorNombre || "").localeCompare(String(b.proveedorNombre || "")));
}
const pesosCartera = (n) => "$ " + (n / 100).toLocaleString("es-CO", {
    minimumFractionDigits: 2, maximumFractionDigits: 2,
});
exports.pesosCartera = pesosCartera;
async function generarCarteraPdf(empresa, corte, config, filas) {
    const pdf = await pdf_lib_1.PDFDocument.create();
    const normal = await pdf.embedFont(pdf_lib_1.StandardFonts.Helvetica);
    const bold = await pdf.embedFont(pdf_lib_1.StandardFonts.HelveticaBold);
    const navy = (0, pdf_lib_1.rgb)(.09, .20, .36);
    const muted = (0, pdf_lib_1.rgb)(.33, .37, .43);
    // StandardFonts are WinAnsi; replace unsupported characters, not entire rows.
    const safe = (v) => Array.from(String(v ?? "").replace(/\s+/g, " ")).map((c) => {
        try {
            normal.encodeText(c);
            return c;
        }
        catch {
            return "?";
        }
    }).join("");
    const fit = (v, width, size) => {
        let t = safe(v);
        if (normal.widthOfTextAtSize(t, size) <= width)
            return t;
        while (t.length && normal.widthOfTextAtSize(t + "...", size) > width)
            t = t.slice(0, -1);
        return t + "...";
    };
    const saldo = filas.reduce((sum, f) => sum + f.saldoCentavos, 0);
    const vencido = filas.filter((f) => (0, pp_tesoreria_policy_1.edadCartera)(String(f.vencimiento), corte) !== "CORRIENTE")
        .reduce((sum, f) => sum + f.saldoCentavos, 0);
    const grupos = new Map();
    for (const f of filas) {
        const edad = (0, pp_tesoreria_policy_1.edadCartera)(String(f.vencimiento), corte);
        grupos.set(edad, (grupos.get(edad) || 0) + f.saldoCentavos);
    }
    const totalPages = Math.max(1, Math.ceil(filas.length / 18));
    for (let i = 0; i < totalPages; i++) {
        const page = pdf.addPage([842, 595]);
        const draw = (v, x, y, width, size = 10, weight = false, color = navy) => page.drawText(fit(v, width, size), { x, y, size, font: weight ? bold : normal, color });
        page.drawRectangle({ x: 0, y: 518, width: 842, height: 77, color: navy });
        draw(empresa, 28, 562, 785, 18, true, (0, pdf_lib_1.rgb)(1, 1, 1));
        draw("Informe de cartera | Cuentas por pagar", 28, 536, 785, 14, false, (0, pdf_lib_1.rgb)(1, 1, 1));
        draw(`Corte actual: ${corte}  |  Fecha de factura: ${config.desde || "sin inicio"} a ${config.hasta || "sin fin"}`, 28, 496, 785, 10);
        draw(`Facturas: ${filas.length}   |   Saldo: ${(0, exports.pesosCartera)(saldo)}   |   Vencido: ${(0, exports.pesosCartera)(vencido)}`, 28, 475, 785, 12, true);
        const resumen = [...grupos].map(([edad, valor]) => `${edad}: ${(0, exports.pesosCartera)(valor)}`);
        draw(resumen.slice(0, 3).join("  |  "), 28, 455, 785, 9);
        draw(resumen.slice(3).join("  |  "), 28, 440, 785, 9);
        const xs = [28, 248, 367, 466, 577, 670];
        const widths = [212, 111, 91, 103, 85, 144];
        page.drawRectangle({ x: 24, y: 408, width: 794, height: 21, color: (0, pdf_lib_1.rgb)(.88, .92, .96) });
        ["Proveedor / NIT", "Factura", "Vence", "Edad", "Estado", "Saldo (COP)"].forEach((v, j) => draw(v, xs[j], 415, widths[j], 10, true));
        filas.slice(i * 18, (i + 1) * 18).forEach((f, j) => {
            const y = 393 - j * 20;
            if (j % 2 === 0)
                page.drawRectangle({ x: 24, y: y - 5, width: 794, height: 20, color: (0, pdf_lib_1.rgb)(.96, .97, .98) });
            const values = [`${f.proveedorNombre || ""} / ${f.nit || ""}`, f.factura, f.vencimiento,
                (0, pp_tesoreria_policy_1.edadCartera)(String(f.vencimiento), corte), f.estado, (0, exports.pesosCartera)(f.saldoCentavos)];
            values.forEach((v, k) => draw(v, xs[k], y, widths[k], 9));
        });
        if (!filas.length)
            draw("No hay facturas pendientes en el rango seleccionado.", 28, 384, 785);
        draw("Saldos vigentes al generar el informe; no reconstruye saldos históricos.", 28, 27, 680, 9, false, muted);
        draw(`Página ${i + 1} de ${totalPages}`, 714, 27, 100, 9, false, muted);
    }
    return { bytes: await pdf.save(), saldo, vencido };
}
