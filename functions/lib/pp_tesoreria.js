"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || function (mod) {
    if (mod && mod.__esModule) return mod;
    var result = {};
    if (mod != null) for (var k in mod) if (k !== "default" && Object.prototype.hasOwnProperty.call(mod, k)) __createBinding(result, mod, k);
    __setModuleDefault(result, mod);
    return result;
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.ppTesoreriaResumenDiario = exports.ppTesoreriaOperar = void 0;
exports.correoAvisoPago = correoAvisoPago;
exports.lineasPagoExcel = lineasPagoExcel;
exports.operarTesoreria = operarTesoreria;
exports.mensajePresupuestoDiario = mensajePresupuestoDiario;
exports.detalleResumenTesoreria = detalleResumenTesoreria;
exports.variablesPresupuestoDiario = variablesPresupuestoDiario;
const admin = __importStar(require("firebase-admin"));
const functions = __importStar(require("firebase-functions/v1"));
const crypto_1 = require("crypto");
const security_policy_1 = require("./security_policy");
const planeacion_policy_1 = require("./planeacion_policy");
const pp_tesoreria_policy_1 = require("./pp_tesoreria_policy");
const pp_rut_1 = require("./pp_rut");
const correo_1 = require("./correo");
const whatsapp_1 = require("./whatsapp");
const whatsapp_runtime_1 = require("./whatsapp_runtime");
const pp_tesoreria_anexos_1 = require("./pp_tesoreria_anexos");
const pp_resumen_pdf_1 = require("./pp_resumen_pdf");
const PROVEEDORES = "TBL_COMPRAS_PROVEEDORES";
const BENEFICIARIOS = "TBL_PAGOS_BENEFICIARIOS";
const NUMEROS = "TBL_PAGOS_BENEFICIARIOS_CUENTA";
const PLANILLAS_FIRMA = "TBL_PP_PLANILLAS";
const CENTROS = "TBL_CENTROS_COSTOS";
const ENVIOS = "TBL_PP_TESORERIA_ENVIOS";
const ROLES_BANCARIOS = ["tesoreria", "admin_doc", "desarrollador"];
const texto = (v, max = 160) => {
    (0, pp_tesoreria_policy_1.validarTesoreria)(typeof v === "string" && v.trim().length > 0 && v.length <= max && !v.includes("\u0000"), "Completa los campos de texto.");
    return v.trim().replace(/\s+/g, " ");
};
const opcional = (v, max = 160) => {
    const s = String(v ?? "").replace(/\s+/g, " ").trim();
    (0, pp_tesoreria_policy_1.validarTesoreria)(s.length <= max && !s.includes("\u0000"), "Hay un campo demasiado largo.");
    return s;
};
const identificador = (v) => {
    const s = texto(v);
    (0, pp_tesoreria_policy_1.validarTesoreria)(!s.includes("/") && !/^__.*__$/.test(s), "Identificador inválido.");
    return s;
};
const documentoTercero = (v, tipo = "NIT") => {
    const s = String(v ?? "").trim().toUpperCase().replace(/[.\s-]/g, "");
    (0, pp_tesoreria_policy_1.validarTesoreria)(tipo === "PA" ? /^[A-Z0-9]{5,15}$/.test(s) : /^\d{5,15}$/.test(s), "El documento debe tener de 5 a 15 dígitos, sin puntos ni dígito de verificación.");
    return s;
};
const idDe = (...valores) => (0, security_policy_1.sha256)(JSON.stringify(valores));
const ultimos4 = (s) => s.length <= 4 ? "••••" : `${"•".repeat(Math.min(8, s.length - 4))}${s.slice(-4)}`;
const ts = () => admin.firestore.FieldValue.serverTimestamp();
// Algunos despliegues inicializan Admin sin storageBucket. Usar el mismo
// bucket que los clientes; no deducir un .appspot.com que este proyecto no usa.
const bucket = () => admin.storage().bucket(admin.app().options.storageBucket || "integra360-94704.firebasestorage.app");
function pdfDesdeBase64(v) {
    (0, pp_tesoreria_policy_1.validarTesoreria)(typeof v === "string" && v.length > 100 && v.length <= 8000000, "Sube el RUT en PDF (máximo 6 MB).");
    const pdf = Buffer.from(v, "base64");
    (0, pp_tesoreria_policy_1.validarTesoreria)(pdf.subarray(0, 5).toString("latin1") === "%PDF-", "El archivo no es un PDF.");
    return pdf;
}
// RUT guardado en el expediente del proveedor en Compras (documentos.rut).
async function rutDelExpediente(db, empresaId, ref) {
    let p;
    if (ref.proveedorId) {
        const snap = await db.collection(PROVEEDORES).doc(identificador(ref.proveedorId)).get();
        p = snap.exists ? { ...snap.data(), id: snap.id } : undefined;
    }
    else {
        const documento = String(ref.documento ?? "").trim();
        (0, pp_tesoreria_policy_1.validarTesoreria)(/^[A-Z0-9]{5,15}$/i.test(documento), "Documento inválido.");
        const q = await db.collection(PROVEEDORES).where("empresaId", "==", empresaId).where("nit", "==", documento).limit(2).get();
        (0, pp_tesoreria_policy_1.validarTesoreria)(q.size <= 1, "El documento está duplicado en Compras; consolídalo antes de leer su RUT.");
        p = q.docs[0] ? { ...q.docs[0].data(), id: q.docs[0].id } : undefined;
    }
    (0, pp_tesoreria_policy_1.validarTesoreria)(p?.empresaId === empresaId, "El tercero no está en Compras de esta empresa.");
    const rut = p.documentos?.rut ?? {};
    const path = String(rut.documentoOriginalPath || rut.path || "");
    (0, pp_tesoreria_policy_1.validarTesoreria)(path, "El tercero no tiene RUT en su expediente de Compras.");
    (0, pp_tesoreria_policy_1.validarTesoreria)(path.startsWith(`compras/${empresaId}/`), "El RUT del expediente no pertenece a esta empresa.");
    return { proveedorId: String(p.id), path };
}
async function leerRutExpediente(db, empresaId, ref) {
    const r = await rutDelExpediente(db, empresaId, ref);
    const archivo = bucket().file(r.path);
    const [meta] = await archivo.getMetadata();
    (0, pp_tesoreria_policy_1.validarTesoreria)(Number(meta.size ?? 0) <= 8000000, "El RUT del expediente supera 8 MB.");
    const [pdf] = await archivo.download();
    (0, pp_tesoreria_policy_1.validarTesoreria)(pdf.subarray(0, 5).toString("latin1") === "%PDF-", "El RUT del expediente es una imagen o no es PDF: cárgalo en PDF para leer sus datos.");
    return { ...(0, pp_rut_1.leerRutPdf)(pdf), proveedorId: r.proveedorId, origenRut: "expediente" };
}
// Guarda el RUT subido en Tesorería en el expediente de Compras, pendiente de
// revisión de Calidad como cualquier documento nuevo. Nunca reemplaza uno existente.
async function guardarRutEnExpediente(db, empresaId, proveedorId, pdf, nombre, userId) {
    const ref = db.collection(PROVEEDORES).doc(identificador(proveedorId));
    const actual = (await ref.get()).data();
    if (actual?.empresaId !== empresaId || actual?.documentos?.rut?.url || actual?.documentos?.rut?.path)
        return false;
    const base = (nombre || "RUT").replace(/[^\w.-]/g, "_").replace(/\.pdf$/i, "").slice(0, 80) || "RUT";
    const path = `compras/${empresaId}/documentos_asociados/${Date.now()}_${base}.pdf`;
    const token = (0, crypto_1.randomUUID)();
    await bucket().file(path).save(pdf, { resumable: false, contentType: "application/pdf",
        metadata: { metadata: { firebaseStorageDownloadTokens: token, origen: "tesoreria" } } });
    const url = `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
    const guardado = await db.runTransaction(async (tx) => {
        const p = (await tx.get(ref)).data();
        if (p?.empresaId !== empresaId || p?.documentos?.rut?.url || p?.documentos?.rut?.path)
            return false;
        tx.update(ref, { "documentos.rut": { url, nombre: `${base}.pdf`, path, fechaSubida: admin.firestore.Timestamp.now(),
                estadoCalidad: "pendiente_revision_calidad", subidoPor: userId, origen: "tesoreria" }, "updatedAt": ts() });
        return true;
    });
    if (!guardado)
        await bucket().file(path).delete().catch(() => undefined);
    return guardado;
}
// Completa, solo donde está vacío, los datos del tercero con su RUT del expediente.
async function completarDesdeRut(db, userId, empresaId, d) {
    await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, "completarDesdeRut"));
    (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(d.documentos) && d.documentos.length > 0 && d.documentos.length <= 10, "Procesa de 1 a 10 terceros por vez.");
    const resultados = [];
    for (const documento of new Set(d.documentos.map((x) => String(x ?? "").trim()))) {
        try {
            const rut = await leerRutExpediente(db, empresaId, { documento });
            (0, pp_tesoreria_policy_1.validarTesoreria)(rut.textoLeido, "El PDF del RUT no contiene texto legible: completa los datos a mano o carga el PDF original de la DIAN.");
            (0, pp_tesoreria_policy_1.validarTesoreria)(rut.documento, "No se pudo identificar el documento del RUT con un DV válido. Revísalo individualmente antes de guardar.");
            (0, pp_tesoreria_policy_1.validarTesoreria)(rut.documento === documento, `El RUT del expediente es de otro documento (${rut.documento}).`);
            const campos = await db.runTransaction(async (tx) => {
                await verificarAcceso(tx, db, userId, empresaId, "completarDesdeRut");
                const pRef = db.collection(PROVEEDORES).doc(String(rut.proveedorId));
                const bRef = db.collection(BENEFICIARIOS).doc(`${empresaId}_${documento}`);
                const [ps, bs] = await Promise.all([tx.get(pRef), tx.get(bRef)]);
                const prov = ps.data() ?? {};
                const benef = bs.data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(prov.empresaId === empresaId && prov.nit === documento, "El proveedor cambió de empresa o documento. Recarga antes de continuar.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(!benef || benef.empresaId === empresaId, "El beneficiario no pertenece a esta empresa.");
                const vacio = (v) => !String(v ?? "").trim();
                const cp = {};
                const cb = {};
                const nombres = new Set();
                const telefono = String(rut.telefono ?? "").replace(/\D/g, "");
                const correo = String(rut.correo ?? "").trim().toLowerCase();
                if (vacio(prov.razonSocial) && rut.razonSocial) {
                    cp.razonSocial = String(rut.razonSocial).toLocaleUpperCase("es-CO");
                    nombres.add("Razón social");
                }
                if (vacio(prov.direccion) && rut.direccion) {
                    cp.direccion = rut.direccion;
                    nombres.add("Dirección");
                }
                if (vacio(prov.ciudad) && rut.ciudad) {
                    cp.ciudad = rut.ciudad;
                    nombres.add("Ciudad");
                }
                if (vacio(prov.telefono) && telefono.length >= 7) {
                    cp.telefono = telefono;
                    nombres.add("Teléfono");
                }
                if (vacio(prov.email) && (0, pp_tesoreria_policy_1.correoValido)(correo)) {
                    cp.email = correo;
                    nombres.add("Correo");
                }
                if (benef) {
                    if (vacio(benef.email) && (0, pp_tesoreria_policy_1.correoValido)(correo)) {
                        cb.email = correo;
                        nombres.add("Correo de pagos");
                    }
                    if (vacio(benef.direccion) && rut.direccion) {
                        cb.direccion = rut.direccion;
                        nombres.add("Dirección");
                    }
                    if (vacio(benef.telefono) && telefono.length >= 7) {
                        cb.telefono = telefono;
                        nombres.add("Teléfono");
                    }
                    if (vacio(benef.digitoVerificacion) && rut.dv) {
                        cb.digitoVerificacion = String(rut.dv);
                        nombres.add("DV");
                    }
                }
                if (Object.keys(cp).length)
                    tx.set(pRef, { ...cp, updatedAt: ts() }, { merge: true });
                if (Object.keys(cb).length)
                    tx.set(bRef, { ...cb, actualizadoPor: userId, updatedAt: ts() }, { merge: true });
                if (nombres.size) {
                    tx.create(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.auditoria).doc(), { empresaId, accion: "completarDesdeRut", actorId: userId,
                        documento, proveedorId: rut.proveedorId, campos: [...nombres], createdAt: ts() });
                }
                return [...nombres];
            });
            resultados.push({ documento, campos });
        }
        catch (error) {
            resultados.push({ documento, campos: [], error: error instanceof Error ? error.message : String(error) });
        }
    }
    return { resultados, completados: resultados.filter((r) => r.campos.length).length };
}
// Nombre como lo admite el banco: mayúscula y máximo 36 caracteres sin partir palabras.
function nombreBancario(nombre) {
    const s = nombre.toLocaleUpperCase("es-CO").replace(/\s+/g, " ").trim();
    if (s.length <= 36)
        return s;
    const corte = s.slice(0, 37).lastIndexOf(" ");
    return (corte > 10 ? s.slice(0, corte) : s.slice(0, 36)).trim();
}
// Proyección de un tercero: Compras (identidad) + beneficiario (pago).
function proyectarTerceros(proveedores, beneficiarios, numeros, verNumero) {
    const porDoc = new Map();
    const activos = [...proveedores].sort((a, b) => Number(b.activo !== false) - Number(a.activo !== false));
    for (const p of activos) {
        const doc = String(p.nit ?? "").trim();
        if (!doc || porDoc.has(doc))
            continue;
        const categorias = Array.isArray(p.categorias) ? p.categorias.map(String).filter(Boolean) : [];
        const rut = p.documentos?.rut;
        porDoc.set(doc, {
            id: doc, documento: doc, proveedorId: p.id, enCompras: true,
            razonSocial: String(p.razonSocial ?? ""), direccion: String(p.direccion ?? ""),
            telefono: String(p.telefono ?? ""), ciudad: String(p.ciudad ?? ""),
            correoCompras: String(p.email ?? ""), contacto: String(p.contacto ?? ""),
            categorias, categoria: categorias.join(", "), pendienteCategoria: categorias.length === 0,
            tieneRut: !!(rut && (rut.url || rut.path)),
            activo: p.activo !== false && p.estado !== "inactivo", origen: String(p.origen ?? "compras"),
        });
    }
    for (const b of beneficiarios) {
        const doc = String(b.cedula ?? "").trim();
        if (!doc)
            continue;
        const t = porDoc.get(doc) ?? { id: doc, documento: doc, enCompras: false, proveedorId: "",
            razonSocial: String(b.nombre ?? ""), direccion: String(b.direccion ?? ""),
            telefono: String(b.telefono ?? ""), ciudad: "", correoCompras: "", contacto: "",
            categorias: [], categoria: "", pendienteCategoria: false, tieneRut: false, activo: true, origen: "beneficiarios" };
        const numero = String(numeros.find((n) => n.id === b.id)?.numeroCuenta ?? "");
        Object.assign(t, {
            beneficiarioId: b.id, tipoDocumento: (0, pp_tesoreria_policy_1.tipoDocumentoDe)(b),
            dv: String(b.digitoVerificacion ?? ""), nombreBanco: String(b.nombre ?? ""),
            correoPagos: String(b.email ?? ""), bancoCodigo: String(b.bancoCodigo ?? ""),
            tipoCuenta: String(b.tipoCuenta ?? "").replace(/^0+/, ""),
            tieneNumero: !!numero || !!b.tieneNumero,
            numeroCuenta: verNumero ? numero : (numero ? ultimos4(numero) : ""),
        });
        if (!t.direccion)
            t.direccion = String(b.direccion ?? "");
        if (!t.telefono)
            t.telefono = String(b.telefono ?? "");
        porDoc.set(doc, t);
    }
    return [...porDoc.values()].map((t) => {
        t.tipoDocumento || (t.tipoDocumento = t.documento.length >= 9 && /^[89]/.test(t.documento) ? "NIT" : "CC");
        t.correoPagos || (t.correoPagos = t.correoCompras);
        t.dv || (t.dv = t.tipoDocumento === "NIT" && /^\d+$/.test(t.documento) ? (0, pp_tesoreria_policy_1.digitoTercero)("NIT", t.documento) : "0");
        t.faltantes = (0, pp_tesoreria_policy_1.faltantesTercero)({ ...t, numeroCuenta: t.tieneNumero ? "x" : "" });
        t.faltantesPago = (0, pp_tesoreria_policy_1.faltantesTercero)({ ...t, numeroCuenta: t.tieneNumero ? "x" : "" }, { paraPago: true });
        t.completo = t.faltantes.length === 0;
        t.conDatosPago = !!String(t.bancoCodigo ?? "").replace(/0/g, "") || !!t.tieneNumero;
        delete t.correoCompras;
        return t;
    }).sort((a, b) => String(a.razonSocial).localeCompare(String(b.razonSocial), "es"));
}
async function destinatariosCompras(db, empresaId) {
    const roles = await db.collection("TBL_COMPRAS_ROLES").where("empresaId", "==", empresaId).get();
    const ids = new Set();
    for (const r of roles.docs) {
        const rol = String(r.get("rol") ?? "").trim().toLowerCase();
        if (!["compras", "admin", "admin documental"].includes(rol) || r.get("activo") === false)
            continue;
        const id = String(r.get("cedula") || r.get("userId") || r.get("uid") || "").trim();
        if (id)
            ids.add(id);
    }
    return [...ids];
}
async function avisarCategoriaCompras(db, empresaId, proveedorId, razonSocial, nit, actorId) {
    const destinos = await destinatariosCompras(db, empresaId);
    await Promise.all(destinos.map(async (userId) => {
        const id = `tesoreria_tercero_categoria_${proveedorId}`;
        const parent = db.collection("TBL_NOTIFICACIONES").doc(userId);
        await parent.set({ updatedAt: ts() }, { merge: true });
        await parent.collection("notifications").doc(id).set({
            id, title: "Tercero nuevo: asigna su categoría",
            description: `Tesorería registró a ${razonSocial} (${nit}). Selecciona en Compras a qué categoría pertenece.`,
            type: "tesoreria_tercero_categoria", taskId: `proveedor:${proveedorId}`, module: "compras_bodega",
            empresaId, fromId: actorId, fromName: "Tesorería", proveedorId, read: false, createdAt: ts(),
        }, { merge: true });
    }));
    return destinos.length;
}
const pesos = (centavos) => `$ ${(centavos / 100).toLocaleString("es-CO", {
    minimumFractionDigits: centavos % 100 ? 2 : 0, maximumFractionDigits: 2,
})}`;
const html = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c]));
function proyectarPlanilla(p, firma, empresaId) {
    const vigente = firma?.empresaId === empresaId &&
        (!firma.tesoreriaPlanillaId || firma.tesoreriaPlanillaId === p.id);
    const firmaEstado = vigente ? String(firma.estado ?? "") : p.firmaPlanillaId ? "anulada" : "";
    const firmadoEn = vigente && firmaEstado === "firmada" ? firma.firmadoEn?.toDate?.() : null;
    return { ...p, firmaEstado, estadoVisible: (0, pp_tesoreria_policy_1.estadoPlanilla)(p, firmaEstado),
        fechaFirmaGerencia: firmadoEn ? (0, pp_tesoreria_policy_1.hoyBogota)(firmadoEn) : p.fechaFirmaGerencia ?? "" };
}
const numeroPlanillaValido = (v) => typeof v === "number" && Number.isSafeInteger(v) && v > 0 && v < 1e7;
// La primera versión guardaba la reserva sin fecha, número ni NIT en las líneas.
function completarBorradorHistorico(p, cuentas) {
    if (p.estado !== "borrador")
        return p;
    const creada = p.createdAt?.toDate?.();
    const lineas = (Array.isArray(p.lineas) ? p.lineas : []).map((l) => {
        if (l.id && l.nit)
            return l;
        const c = cuentas.get(String(l.cuentaId ?? ""));
        if (c?.empresaId !== p.empresaId || c?.borradorId !== p.id || c?.estado !== "reservada" ||
            c.factura !== l.factura || c.proveedorId !== l.proveedorId || c.saldoCentavos !== l.valorCentavos ||
            typeof c.nit !== "string" || !c.nit.trim())
            return l;
        return { ...l, id: l.cuentaId, nit: c.nit, terceroNombre: l.terceroNombre || l.proveedorNombre || c.proveedorNombre || c.nit };
    });
    return { ...p, fecha: p.fecha || (creada ? (0, pp_tesoreria_policy_1.hoyBogota)(creada) : ""), lineas };
}
// Aviso de pago al tercero, con el mismo detalle que el Excel que usa hoy Tesorería.
function correoAvisoPago(input) {
    const total = (0, pp_tesoreria_policy_1.sumarCentavos)(input.lineas.map((l) => l.valorCentavos));
    // Con retenciones, anticipos o abonos el detalle muestra cómo se llegó al neto.
    const detalle = input.lineas.some((l) => Number(l.retencionesCentavos ?? 0) > 0 || Number(l.anticipoCentavos ?? 0) > 0);
    const abonos = input.lineas.some((l) => l.esAbono === true);
    const td = "padding:4px 8px;border-bottom:1px solid #e5e7eb";
    const documento = (l) => `${l.factura}${l.esAbono ? " (abono)" : ""}`;
    const filas = input.lineas.map((l) => `<tr><td style="${td}">${html(input.deudor)}</td>` +
        `<td style="${td};text-align:right">${html(input.nit)}</td>` +
        `<td style="${td}">${html(input.tercero)}</td>` +
        `<td style="${td}">${html(documento(l))}</td>` +
        (detalle ? `<td style="${td};text-align:right">${pesos(Number(l.brutoCentavos ?? l.valorCentavos))}</td>` +
            `<td style="${td};text-align:right">${pesos(Number(l.retencionesCentavos ?? 0))}</td>` +
            `<td style="${td};text-align:right">${pesos(Number(l.anticipoCentavos ?? 0))}</td>` : "") +
        `<td style="${td};text-align:right">${pesos(l.valorCentavos)}</td></tr>`).join("");
    const th = (t, derecha = false) => `<th style="padding:6px 8px;text-align:${derecha ? "right" : "left"}">${t}</th>`;
    const frase = input.porPagar
        ? "Gerencia aprobó para pago los documentos relacionados a continuación. La transferencia está pendiente de confirmación."
        : abonos
            ? "Informamos que hemos realizado el pago de las facturas relacionadas a continuación; los abonos parciales se indican en el detalle."
            : "Informamos que hemos realizado el pago total de las facturas relacionadas a continuación.";
    const etiquetaValor = input.porPagar ? "Valor aprobado para pago" : "Valor transferido";
    const etiquetaDetalle = input.porPagar ? "Detalle de la aprobación" : "Detalle de la transferencia";
    const solicitud = input.porPagar ? "" : "Solicitamos verificar estos pagos y emitir estado de cuenta actualizado.";
    const nota = input.porPagar ? "Los valores corresponden al neto aprobado por documento."
        : "Tenga en cuenta que este reporte incluye exclusivamente el valor neto transferido por cada documento.";
    const cuerpo = `<div style="font-family:Arial,sans-serif;font-size:14px;color:#111827">
<p>Estimado,<br><strong>${html(input.tercero)}</strong><br>NIT: ${html(input.nit)}</p>
<p>${frase}<br>
${solicitud}</p>
<p style="font-size:18px">${etiquetaValor}: <strong>${pesos(total)}</strong></p>
<p><strong>${etiquetaDetalle}:</strong></p>
<table style="border-collapse:collapse;min-width:560px"><thead><tr style="background:#f3f4f6">
${th("Deudor")}${th("Identificación", true)}${th("Nombre tercero")}${th("No documento")}${detalle ? th("Valor aplicado", true) + th("Retenciones", true) + th("Anticipo", true) : ""}${th(input.porPagar ? "Neto aprobado" : "Valor pagado", true)}</tr></thead><tbody>${filas}</tbody>
<tfoot><tr style="background:#f3f4f6;font-weight:bold"><td colspan="${detalle ? 7 : 4}" style="padding:6px 8px">Total general</td>
<td style="padding:6px 8px;text-align:right">${pesos(total)}</td></tr></tfoot></table>
<p style="color:#4b5563">${nota}</p>
<p>Cordialmente,<br>Tesorería · ${html(input.deudor)}</p></div>`;
    const plano = [`Estimado,`, input.tercero, `NIT: ${input.nit}`, "", frase,
        solicitud, "", `${etiquetaValor}: ${pesos(total)}`, "", `${etiquetaDetalle}:`,
        ...input.lineas.map((l) => `${input.deudor} | ${input.nit} | ${documento(l)} | ` +
            (detalle ? `aplicado ${pesos(Number(l.brutoCentavos ?? l.valorCentavos))} - retenciones ` +
                `${pesos(Number(l.retencionesCentavos ?? 0))} - anticipo ${pesos(Number(l.anticipoCentavos ?? 0))} = ` : "") +
            pesos(l.valorCentavos)),
        `Total general: ${pesos(total)}`, "",
        nota].join("\n");
    return { asunto: `${input.porPagar ? "Aviso para pago" : "Aviso de pago"} · ${input.deudor} · ${pesos(total)}`, html: cuerpo, texto: plano };
}
// El PDF y el plano se generaron con estas filas. No se acepta ninguna fila
// ni destinatario suministrado por la petición de correo.
function lineasPagoExcel(firma) {
    const datos = firma.datosExcel ?? {};
    const filas = Array.isArray(datos.filas_rows) && datos.filas_rows.length
        ? datos.filas_rows : datos.fila_row ? [datos.fila_row]
        : Object.keys(datos).length ? [{ valor: firma.valorDetectado, extras: datos }] : [];
    const lineas = [];
    let filasIncompletas = 0;
    for (const row of filas) {
        const campos = new Map(Object.entries(row?.extras ?? {}).map(([k, v]) => [(0, pp_tesoreria_policy_1.normalizarEmpresaExcel)(k).replace(/[^a-z0-9]/g, ""), String(v ?? "").trim()]));
        const extra = (...claves) => claves.map((k) => campos.get(k)).find(Boolean) ?? "";
        const nit = extra("nit", "identificacion", "documento", "cedula").replace(/[.\s]/g, "").split("-")[0];
        const valorCentavos = typeof row?.valor === "number" ? Math.round(row.valor * 100) : 0;
        if (!/^\d{5,15}$/.test(nit) || !Number.isSafeInteger(valorCentavos) || valorCentavos <= 0) {
            filasIncompletas++;
            continue;
        }
        lineas.push({ nit, valorCentavos,
            terceroNombre: extra("proveedor", "beneficiario", "apellidosynombres", "nombre"),
            factura: extra("nofacturaordendecompra", "factura", "nodocumento", "referencia") });
    }
    return { lineas, filasIncompletas };
}
async function leerPagoFirma(tx, db, empresaId, firmaId) {
    const id = identificador(firmaId);
    const firma = (await tx.get(db.collection(PLANILLAS_FIRMA).doc(id))).data();
    (0, pp_tesoreria_policy_1.validarTesoreria)(firma?.empresaId === empresaId && firma.estado === "firmada", "La planilla debe estar firmada por Gerencia en esta empresa.");
    if (firma.tesoreriaPlanillaId) {
        const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc(identificador(firma.tesoreriaPlanillaId));
        const p = (await tx.get(ref)).data();
        (0, pp_tesoreria_policy_1.validarTesoreria)(p?.empresaId === empresaId && p.firmaPlanillaId === id && p.estado !== "anulada", "El PDF aún no está vinculado a una planilla vigente de Tesorería.");
        return { ref, p: proyectarPlanilla({ ...p, id: ref.id }, firma, empresaId),
            solicitud: { id: ref.id }, filasIncompletas: 0, excel: false };
    }
    const ref = db.collection(ENVIOS).doc(idDe("firma-excel", empresaId, id));
    const registro = (await tx.get(ref)).data();
    const { lineas, filasIncompletas } = lineasPagoExcel(firma);
    return { ref, p: { numero: firma.nombrePlanillaDetectado ?? firma.nombreArchivoOriginal ?? "",
            estadoVisible: "aprobada_pago", lineas, fechaPago: "", avisos: registro?.avisos ?? {} },
        solicitud: { firmaId: id }, filasIncompletas, excel: true };
}
async function verificarAcceso(tx, db, userId, empresaId, accion) {
    const user = (await tx.get(db.collection("TBL_USUARIOS").doc(userId))).data() ?? {};
    let nivel = (0, pp_tesoreria_policy_1.nivelTesoreria)(user, empresaId);
    const rolId = user.empresasDetalle?.[empresaId]?.rolPlanillasId;
    if (nivel && nivel !== "desarrollador" && rolId) {
        const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(rolId)))).data();
        // Una inactivación o cambio de capacidades revoca inmediatamente,
        // aunque todavía haya personas pendientes de sincronizar en Admin.
        if (!(0, pp_tesoreria_policy_1.rolConfiguradoVigente)(nivel, empresaId, rol))
            nivel = "";
    }
    const apps = await tx.get(db.collection("TBL_APPS").where("empresaId", "==", empresaId));
    (0, pp_tesoreria_policy_1.validarTesoreria)(accion === "configurar" || (0, pp_tesoreria_policy_1.appTesoreriaHabilitada)(apps.docs.map((s) => ({ ...s.data(), id: s.id })), empresaId), "Tesorería está deshabilitada en esta empresa.");
    const config = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.config).doc(empresaId))).data() ?? {};
    const gerenteId = user.empresasDetalle?.[empresaId]?.rolGerenciaId;
    const gerente = gerenteId ? (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenteId)))).data() : undefined;
    const gerenciaAutorizada = (0, pp_tesoreria_policy_1.gerenciaPresupuestoVigente)(user, empresaId, config, gerente);
    if (!(0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, accion, config.operacionHabilitada === true, gerenciaAutorizada)) {
        throw new functions.https.HttpsError("permission-denied", "Tu nivel en Tesorería no permite esta acción en la empresa activa.");
    }
    const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
    const empresaNombre = String(empresa.nombre || empresa.razonSocial || empresa.nombreCorto || empresaId);
    return { nivel, config, gerenciaAutorizada, empresaNombre, empresa };
}
async function operarTesoreria(raw, context) {
    const userId = (0, security_policy_1.signedUserId)(context);
    try {
        const empresaId = identificador(raw?.empresaId);
        const accion = texto(raw?.accion);
        const d = raw?.datos ?? {};
        const db = admin.firestore();
        if (accion === "resumenPdf") {
            await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, accion));
            const corte = (0, pp_tesoreria_policy_1.hoyBogota)();
            const detalle = await detalleResumenTesoreria(db, empresaId, corte);
            const pdf = await (0, pp_resumen_pdf_1.generarResumenTesoreriaPdf)(detalle);
            return { contenido: Buffer.from(pdf).toString("base64"), nombre: `resumen_tesoreria_${empresaId}_${corte}.pdf` };
        }
        if (["subirAnexoPlanilla", "quitarAnexoPlanilla", "verAnexoPlanilla"].includes(accion)) {
            return await (0, pp_tesoreria_anexos_1.operarAnexosPlanilla)({ db, empresaId, userId, accion, datos: d,
                autorizar: (tx) => verificarAcceso(tx, db, userId, empresaId, accion) });
        }
        if (accion === "leerRut") {
            await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, accion));
            if (d.proveedorId || d.documento) {
                return await leerRutExpediente(db, empresaId, { proveedorId: d.proveedorId, documento: d.documento });
            }
            return (0, pp_rut_1.leerRutPdf)(pdfDesdeBase64(d.pdfBase64));
        }
        if (accion === "completarDesdeRut")
            return await completarDesdeRut(db, userId, empresaId, d);
        if (accion === "enviarAvisosPago")
            return await enviarAvisos(db, userId, empresaId, d);
        // El RUT adjunto se valida antes de guardar el tercero.
        const rutAdjunto = accion === "guardarTercero" && d.rutPdfBase64 ? pdfDesdeBase64(d.rutPdfBase64) : null;
        const resultado = await db.runTransaction(async (tx) => {
            const { nivel, config, gerenciaAutorizada, empresaNombre, empresa } = await verificarAcceso(tx, db, userId, empresaId, accion);
            const listar = async (tabla) => {
                const s = await tx.get(db.collection(tabla).where("empresaId", "==", empresaId));
                return s.docs.map((doc) => ({ ...doc.data(), id: doc.id }));
            };
            let carteraActualizada = false;
            const marcarCartera = () => {
                if (carteraActualizada)
                    return;
                carteraActualizada = true;
                tx.set(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.config).doc(empresaId), { cuentasActualizadasEn: ts() }, { merge: true });
            };
            const guardar = (tabla, id, datos) => {
                tx.set(db.collection(tabla).doc(id), { ...datos, empresaId, actualizadoPor: userId, updatedAt: ts() }, { merge: true });
                if (tabla === pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas)
                    marcarCartera();
            };
            const auditar = (datos) => tx.create(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.auditoria).doc(), {
                empresaId, accion, actorId: userId, ...datos, createdAt: ts(),
            });
            if (accion === "configurar") {
                (0, pp_tesoreria_policy_1.validarTesoreria)(typeof d.operacionHabilitada === "boolean", "Indica si se habilita la operación.");
                const empresaExcel = String(d.empresaExcel ?? "").trim();
                const gerenciaRolId = String(d.gerenciaRolId ?? config.gerenciaRolId ?? "").trim();
                const correoCuentaId = String(d.correoCuentaId ?? config.correoCuentaId ?? "").trim();
                const resumenDiarioWhatsApp = typeof d.resumenDiarioWhatsApp === "boolean"
                    ? d.resumenDiarioWhatsApp : config.resumenDiarioWhatsApp === true;
                const resumenDiarioPdf = typeof d.resumenDiarioPdf === "boolean" ? d.resumenDiarioPdf : config.resumenDiarioPdf === true;
                if (gerenciaRolId) {
                    const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenciaRolId)))).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(rol?.empresaId === empresaId && rol?.moduleId === "gerenciadashboard" &&
                        rol?.type === "module_role" && rol?.enabled === true, "Selecciona un rol activo de Gerencia de esta empresa.");
                }
                if (correoCuentaId) {
                    const cuenta = (await tx.get(db.collection("TBL_CORREO_CUENTAS").doc(identificador(correoCuentaId)))).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(cuenta?.empresaId === empresaId, "Selecciona un buzón conectado de esta empresa.");
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(empresaExcel.length <= 160, "El nombre de empresa en Excel es demasiado largo.");
                const nueva = { operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId,
                    correoCuentaId, resumenDiarioWhatsApp, resumenDiarioPdf };
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.config, empresaId, nueva);
                auditar({ anterior: config, ...nueva });
                return { ok: true };
            }
            if (accion === "cargar") {
                const verNumero = ROLES_BANCARIOS.includes(nivel);
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const bancos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos);
                const planillas = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores);
                const centros = (0, pp_tesoreria_policy_1.proyectarCentros)(await listar(CENTROS));
                const nombresCentro = new Map(centros.map((c) => [c.id, c.nombre]));
                // Si el centro cambió de nombre en el maestro, la factura muestra el vigente.
                const cuentas = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas)).map((c) => ({ ...c,
                    centroCosto: nombresCentro.get(String(c.centroCostoId ?? "")) ?? String(c.centroCosto ?? "") }));
                const ultimaActualizacionCuentas = cuentas.reduce((max, c) => Math.max(max, c.updatedAt?.toMillis?.() ?? 0, c.createdAt?.toMillis?.() ?? 0), config.cuentasActualizadasEn?.toMillis?.() ?? 0);
                const cuentasPorId = new Map(cuentas.map((c) => [c.id, c]));
                const firmaIds = [...new Set(planillas.map((p) => String(p.firmaPlanillaId ?? "")).filter(Boolean))];
                const firmas = firmaIds.length
                    ? await tx.getAll(...firmaIds.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
                const porFirma = new Map(firmas.map((s) => [s.id, s.data()]));
                const salida = {
                    nivel, empresaNombre,
                    config: { operacionHabilitada: config.operacionHabilitada === true, empresaExcel: config.empresaExcel ?? "",
                        correoConfigurado: !!config.correoCuentaId, resumenDiarioWhatsApp: config.resumenDiarioWhatsApp === true,
                        resumenDiarioPdf: config.resumenDiarioPdf === true },
                    puedeEditarPresupuesto: nivel === "desarrollador" || gerenciaAutorizada,
                    puedeRegistrarEjecutado: (0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, "guardarEjecutado", config.operacionHabilitada === true, gerenciaAutorizada),
                    puedeOperar: (0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, "crearPlanilla", config.operacionHabilitada === true, gerenciaAutorizada),
                    puedeEliminar: nivel === "desarrollador",
                    verNumeroCuenta: verNumero,
                    nombresEmpresa: [empresaId, empresa.nombre, empresa.razonSocial, empresa.nombreCorto].filter(Boolean),
                    conceptos, presupuesto: await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto), cuentas,
                    cuentasActualizadasEn: ultimaActualizacionCuentas > 0 ? new Date(ultimaActualizacionCuentas).toISOString() : null,
                    entradas: await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas),
                    centros,
                    anticipos: (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos)).map((a) => ({ ...a, disponibleCentavos: (0, pp_tesoreria_policy_1.disponibleAnticipo)(a) })),
                    borradores: planillas.map((p) => {
                        const salida = proyectarPlanilla(completarBorradorHistorico(p, cuentasPorId), porFirma.get(String(p.firmaPlanillaId ?? "")), empresaId);
                        if (!verNumero && salida.bancoEmisor) {
                            salida.bancoEmisor = { ...salida.bancoEmisor, numeroCuenta: ultimos4(String(salida.bancoEmisor.numeroCuenta ?? "")) };
                        }
                        return salida;
                    }),
                    siguienteNumeroPlanilla: (0, pp_tesoreria_policy_1.siguienteNumeroPlanilla)(planillas),
                    siguientesCodigos: { entrada: (0, pp_tesoreria_policy_1.siguienteCodigoConcepto)("entrada", conceptos.map((c) => c.codigo)),
                        salida: (0, pp_tesoreria_policy_1.siguienteCodigoConcepto)("salida", conceptos.map((c) => c.codigo)) },
                    bancos: bancos.map((b) => ({ ...b, numeroCuenta: verNumero ? b.numeroCuenta ?? "" : ultimos4(String(b.numeroCuenta ?? "")) })),
                    bancosEmisores: pp_tesoreria_policy_1.BANCOS_EMISORES, hoy: (0, pp_tesoreria_policy_1.hoyBogota)(),
                };
                if (nivel === "socio")
                    return JSON.parse(JSON.stringify((0, pp_tesoreria_policy_1.proyectarSocio)(salida)));
                salida.terceros = proyectarTerceros(await listar(PROVEEDORES), await listar(BENEFICIARIOS), verNumero ? await listar(NUMEROS) : [], verNumero);
                return JSON.parse(JSON.stringify(salida));
            }
            if (accion === "detalleAvisosFirma") {
                const { p, solicitud, filasIncompletas, excel } = await leerPagoFirma(tx, db, empresaId, d.firmaId);
                const nits = [...new Set((p.lineas ?? []).map((l) => String(l.nit)))];
                const beneficiarios = nits.length
                    ? await tx.getAll(...nits.map((nit) => db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))) : [];
                const correos = Object.fromEntries(nits.map((nit, i) => [nit, String(beneficiarios[i].get("email") ?? "")]));
                return JSON.parse(JSON.stringify({
                    numero: p.numero ?? "", estadoVisible: p.estadoVisible, lineas: p.lineas ?? [],
                    avisos: p.avisos ?? {}, solicitud, filasIncompletas, correos,
                    hoy: (0, pp_tesoreria_policy_1.hoyBogota)(), fechaPago: p.fechaPago ?? "",
                    puedeConfirmarPago: !excel && p.estadoVisible === "aprobada_pago" &&
                        (0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, "confirmarPago", config.operacionHabilitada === true, gerenciaAutorizada),
                    correoConfigurado: !!config.correoCuentaId,
                    puedeEnviar: (0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, "enviarAvisosPago", config.operacionHabilitada === true, gerenciaAutorizada),
                }));
            }
            if (accion === "guardarBanco") {
                const codigo = texto(d.codigo, 30).toUpperCase();
                const codigoSuperfinanciera = String(d.codigoSuperfinanciera ?? "").trim();
                (0, pp_tesoreria_policy_1.validarTesoreria)(/^\d{1,4}$/.test(codigoSuperfinanciera) && Number(codigoSuperfinanciera) > 0, "El código de Superfinanciera debe tener entre 1 y 4 dígitos.");
                const nombreBanco = texto(d.nombreBanco, 100);
                const nombreInterno = texto(d.nombreInterno, 100);
                const tipoCuenta = String(d.tipoCuenta ?? "");
                (0, pp_tesoreria_policy_1.validarTesoreria)(Object.prototype.hasOwnProperty.call(pp_tesoreria_policy_1.TIPOS_CUENTA, tipoCuenta), "Selecciona el tipo de cuenta.");
                const numeroCuenta = String(d.numeroCuenta ?? "").trim();
                (0, pp_tesoreria_policy_1.validarTesoreria)(/^\d{1,34}$/.test(numeroCuenta), "El número de cuenta debe tener entre 1 y 34 dígitos.");
                const bancos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos);
                const ref = d.id ? db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos).doc(identificador(d.id)) : db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos).doc();
                const anterior = bancos.find((b) => b.id === ref.id);
                (0, pp_tesoreria_policy_1.validarTesoreria)(!d.id || anterior, "El banco no existe en esta empresa.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(!bancos.some((b) => b.id !== ref.id && String(b.codigo).toUpperCase() === codigo), "El código interno ya está registrado en otro banco de esta empresa.");
                const datos = { codigo, codigoSuperfinanciera: codigoSuperfinanciera.padStart(4, "0"), nombreBanco,
                    nombreInterno, tipoCuenta, numeroCuenta, activo: d.activo !== false };
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos, ref.id, { ...datos, ...(!anterior ? { createdAt: ts(), creadoPor: userId } : {}) });
                auditar({ documentoId: ref.id, codigo, nombreBanco, nombreInterno, activo: datos.activo });
                return { id: ref.id };
            }
            if (accion === "guardarTercero") {
                const tipoDocumento = String(d.tipoDocumento ?? "").toUpperCase();
                (0, pp_tesoreria_policy_1.validarTesoreria)(pp_tesoreria_policy_1.TIPOS_DOCUMENTO.includes(tipoDocumento), "Selecciona el tipo de documento.");
                const documento = documentoTercero(d.documento, tipoDocumento);
                const dv = (0, pp_tesoreria_policy_1.digitoTercero)(tipoDocumento, documento);
                (0, pp_tesoreria_policy_1.validarTesoreria)(d.dv === undefined || d.dv === null || String(d.dv) === "" || String(d.dv) === dv, `El dígito de verificación del NIT ${documento} es ${dv}. Revisa el documento antes de guardar.`);
                const razonSocial = texto(d.razonSocial, 160).toLocaleUpperCase("es-CO");
                const direccion = texto(d.direccion, 160);
                const telefono = String(d.telefono ?? "").replace(/\D/g, "");
                (0, pp_tesoreria_policy_1.validarTesoreria)(telefono.length >= 7 && telefono.length <= 15, "Escribe un teléfono de 7 a 15 dígitos.");
                const correoPagos = String(d.correoPagos ?? "").trim().toLowerCase();
                (0, pp_tesoreria_policy_1.validarTesoreria)((0, pp_tesoreria_policy_1.correoValido)(correoPagos), "Escribe el correo de pagos (el mismo del RUT).");
                const bancoCodigo = (0, pp_tesoreria_policy_1.codigoBanco)(d.bancoCodigo);
                const tipoCuenta = String(d.tipoCuenta ?? "").replace(/^0+/, "");
                (0, pp_tesoreria_policy_1.validarTesoreria)(!!pp_tesoreria_policy_1.TIPOS_CUENTA[tipoCuenta], "Selecciona el tipo de cuenta.");
                const numeroCuenta = String(d.numeroCuenta ?? "").replace(/\s/g, "");
                (0, pp_tesoreria_policy_1.validarTesoreria)(/^\d{4,20}$/.test(numeroCuenta), "El número de cuenta debe tener de 4 a 20 dígitos, sin guiones.");
                const ciudad = opcional(d.ciudad, 80);
                const contacto = opcional(d.contacto, 120);
                const benefId = `${empresaId}_${documento}`;
                const benefRef = db.collection(BENEFICIARIOS).doc(benefId);
                const numRef = db.collection(NUMEROS).doc(benefId);
                const [benef, num] = await Promise.all([tx.get(benefRef), tx.get(numRef)]);
                const proveedores = (await listar(PROVEEDORES)).filter((p) => String(p.nit ?? "").trim() === documento);
                (0, pp_tesoreria_policy_1.validarTesoreria)(proveedores.length <= 1, "El documento está duplicado en Compras; consolídalo antes de editar el tercero.");
                let proveedorId = proveedores[0]?.id ?? "";
                const nuevo = !proveedorId;
                if (nuevo) {
                    const ref = db.collection(PROVEEDORES).doc();
                    proveedorId = ref.id;
                    // Identidad completa desde Tesorería; la categoría la define Compras.
                    tx.create(ref, { empresaId, nit: documento, razonSocial, direccion, telefono, email: correoPagos,
                        departamentoCod: "", departamento: "", ciudadCod: "", ciudad, contacto,
                        esLocal: false, esPequenoProductor: false, categorias: [], documentos: {},
                        activo: true, estado: "activo", origen: "tesoreria", pendienteCategoria: true,
                        creadoPor: userId, createdAt: ts(), updatedAt: ts() });
                }
                else {
                    // Compras es dueña de la identidad: Tesorería solo completa lo vacío.
                    const p = proveedores[0];
                    const completar = {};
                    if (!String(p.direccion ?? "").trim())
                        completar.direccion = direccion;
                    if (!String(p.telefono ?? "").trim())
                        completar.telefono = telefono;
                    if (!String(p.email ?? "").trim())
                        completar.email = correoPagos;
                    if (!String(p.ciudad ?? "").trim() && ciudad)
                        completar.ciudad = ciudad;
                    if (Object.keys(completar).length) {
                        tx.set(db.collection(PROVEEDORES).doc(proveedorId), { ...completar, updatedAt: ts() }, { merge: true });
                    }
                }
                const anterior = benef.data() ?? {};
                tx.set(benefRef, { cedula: documento, empresaId, nombre: nombreBancario(razonSocial), bancoCodigo,
                    tipoId: (0, pp_tesoreria_policy_1.tipoIdBanco)(tipoDocumento), tipoDocumento, digitoVerificacion: dv,
                    formaPago: String(anterior.formaPago ?? "1"), tipoCuenta, codigoOficina: String(anterior.codigoOficina ?? "0"),
                    email: correoPagos, direccion, telefono, proveedorId, tieneNumero: true,
                    actualizadoPor: userId, updatedAt: ts() }, { merge: true });
                const numeroAnterior = String(num.data()?.numeroCuenta ?? "");
                if (numeroAnterior !== numeroCuenta) {
                    tx.set(numRef, { cedula: documento, empresaId, numeroCuenta, numeroActualizadoPor: userId,
                        numeroActualizadoEn: ts() }, { merge: true });
                }
                auditar({ documentoId: benefId, documento, tipoDocumento, dv, proveedorId, nuevoEnCompras: nuevo,
                    bancoCodigo, tipoCuenta, cuenta: ultimos4(numeroCuenta),
                    cuentaCambio: numeroAnterior !== numeroCuenta, cuentaAnterior: numeroAnterior ? ultimos4(numeroAnterior) : "" });
                return { id: documento, proveedorId, nuevo, dv, razonSocial };
            }
            if (accion === "guardarConcepto") {
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const nombre = (0, pp_tesoreria_policy_1.nombreConcepto)(d.nombre);
                const activo = d.activo !== false;
                if (d.id) {
                    const actual = conceptos.find((c) => c.id === d.id);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(actual, "El concepto no existe en esta empresa.");
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!conceptos.some((c) => c.id !== actual.id && c.tipo === actual.tipo && c.activo !== false &&
                        (0, pp_tesoreria_policy_1.nombreConcepto)(c.nombre) === nombre), "Ya existe un concepto activo con ese nombre.");
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos, actual.id, { nombre, activo });
                    auditar({ documentoId: actual.id, anterior: actual, codigo: actual.codigo, nombre, activo });
                    return { id: actual.id, codigo: actual.codigo };
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(["entrada", "salida"].includes(d.tipo), "Selecciona si el concepto es de entrada o de salida.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(!conceptos.some((c) => c.tipo === d.tipo && c.activo !== false && (0, pp_tesoreria_policy_1.nombreConcepto)(c.nombre) === nombre), "Ya existe un concepto activo con ese nombre.");
                // El consecutivo se asigna al guardar: lo que no se guarda no lo consume.
                const codigo = (0, pp_tesoreria_policy_1.siguienteCodigoConcepto)(d.tipo, conceptos.map((c) => c.codigo));
                const id = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc().id;
                tx.create(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc(id), { codigo, nombre, tipo: d.tipo, activo: true,
                    consecutivo: Number(codigo.slice(1)), empresaId, actualizadoPor: userId, createdAt: ts(), updatedAt: ts() });
                auditar({ documentoId: id, codigo, nombre, tipo: d.tipo });
                return { id, codigo };
            }
            if (accion === "guardarPresupuesto" || accion === "guardarEjecutado") {
                const conceptoId = identificador(d.conceptoId);
                const concepto = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc(conceptoId))).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(concepto?.empresaId === empresaId && concepto.activo !== false, "Selecciona un concepto activo de esta empresa.");
                const periodo = (0, pp_tesoreria_policy_1.periodoTesoreria)(d.periodo);
                const campo = accion === "guardarPresupuesto" ? "valorCentavos" : "ejecutadoCentavos";
                const valor = (0, pp_tesoreria_policy_1.centavosTesoreria)(d.valorCentavos, true);
                const motivo = opcional(d.motivo, 1000) || "Edición en la tabla de presupuesto";
                const id = idDe(empresaId, conceptoId, periodo);
                const anterior = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto).doc(id))).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)((anterior?.revision ?? 0) === d.revision, "Otra persona cambió este valor. Recarga antes de editar.");
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto, id, { conceptoId, periodo, [campo]: valor,
                    revision: (anterior?.revision ?? 0) + 1, motivo });
                auditar({ documentoId: id, conceptoId, periodo, campo, anteriorCentavos: anterior?.[campo] ?? null,
                    valorCentavos: valor, motivo, revision: (anterior?.revision ?? 0) + 1 });
                return { id, revision: (anterior?.revision ?? 0) + 1 };
            }
            if (accion === "registrarEntrada") {
                const conceptoId = identificador(d.conceptoId);
                const dia = (0, planeacion_policy_1.fecha)(d.fecha);
                (0, pp_tesoreria_policy_1.validarTesoreria)(dia <= (0, pp_tesoreria_policy_1.hoyBogota)(), "La fecha de la entrada no puede ser futura.");
                const valorCentavos = (0, pp_tesoreria_policy_1.centavosTesoreria)(d.valorCentavos);
                const referencia = opcional(d.referencia, 120);
                const observacion = opcional(d.observacion, 500);
                const numeroRecibo = opcional(d.numeroRecibo, 50);
                const id = idDe(empresaId, userId, identificador(d.solicitudId));
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas).doc(id);
                const anterior = (await tx.get(ref)).data();
                if (anterior) {
                    (0, pp_tesoreria_policy_1.validarTesoreria)(anterior.conceptoId === conceptoId && anterior.fecha === dia &&
                        anterior.valorCentavos === valorCentavos && anterior.referencia === referencia &&
                        anterior.observacion === observacion && (anterior.numeroRecibo ?? "") === numeroRecibo, "La solicitud ya se guardó con otros datos. Actualiza la lista.");
                    return { id };
                }
                const concepto = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc(conceptoId))).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(concepto?.empresaId === empresaId && concepto.tipo === "entrada" && concepto.activo !== false, "Selecciona un concepto de entrada activo de esta empresa.");
                const entrada = { conceptoId, fecha: dia, valorCentavos, referencia, observacion, numeroRecibo };
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas, id, { ...entrada, createdAt: ts(), registradoPor: userId });
                auditar({ documentoId: id, ...entrada });
                return { id };
            }
            if (accion === "importarCuentas") {
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 facturas por lote.");
                const proveedores = await listar(PROVEEDORES);
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const centros = (0, pp_tesoreria_policy_1.proyectarCentros)(await listar(CENTROS));
                const nombresEmpresa = [empresaId, config.empresaExcel, empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
                    .filter(Boolean).map(pp_tesoreria_policy_1.normalizarEmpresaExcel);
                const documentos = new Map();
                for (const f of d.filas) {
                    (0, pp_tesoreria_policy_1.validarTesoreria)(nombresEmpresa.includes((0, pp_tesoreria_policy_1.normalizarEmpresaExcel)(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
                    const nit = documentoTercero(f.nit);
                    const candidatos = proveedores.filter((p) => String(p.nit).trim() === nit);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(candidatos.length <= 1, `Tercero duplicado en Compras: ${nit}.`);
                    const proveedor = candidatos[0];
                    const nombre = String(proveedor?.razonSocial ?? f.tercero ?? "").trim();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(nombre.length > 0, `Falta el nombre del tercero ${nit}.`);
                    // El concepto ya no viene del Excel: se elige al preparar la planilla.
                    const conceptoId = String(f.conceptoId ?? "");
                    if (conceptoId) {
                        (0, pp_tesoreria_policy_1.validarTesoreria)(conceptos.some((c) => c.id === conceptoId && c.tipo === "salida" && c.activo !== false), "Concepto de salida inválido.");
                    }
                    const factura = (0, pp_tesoreria_policy_1.claveFactura)(f.factura);
                    const id = idDe(empresaId, nit, factura);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!documentos.has(id), `Factura duplicada en el lote: ${factura}.`);
                    const saldo = (0, pp_tesoreria_policy_1.centavosTesoreria)(f.saldoCentavos);
                    const centro = f.centroCostoId
                        ? centros.find((c) => c.id === f.centroCostoId && c.activo) : (0, pp_tesoreria_policy_1.resolverCentro)(f.centroCosto, centros);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!f.centroCostoId || centro, "Selecciona un centro de costo activo de esta empresa.");
                    documentos.set(id, { proveedorId: proveedor?.id ?? "", proveedorNombre: nombre.slice(0, 160),
                        nit, factura, deudor: String(f.empresaOrigen ?? "").trim().slice(0, 160) || empresaNombre,
                        fechaFactura: f.fechaFactura ? (0, planeacion_policy_1.fecha)(f.fechaFactura) : "", vencimiento: (0, planeacion_policy_1.fecha)(f.vencimiento),
                        valorFacturaCentavos: f.valorFacturaCentavos ? (0, pp_tesoreria_policy_1.centavosTesoreria)(f.valorFacturaCentavos) : saldo,
                        saldoCentavos: saldo, conceptoId, centroCostoId: centro?.id ?? "",
                        centroCosto: centro?.nombre ?? opcional(f.centroCosto),
                        observacion: opcional(f.observacion, 500),
                        estado: "pendiente", borradorId: "", origen: d.origen === "excel" ? "excel" : "manual" });
                }
                const existentes = await tx.getAll(...[...documentos.keys()].map((id) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(id)));
                let creadas = 0;
                for (const [index, [id, datos]] of [...documentos.entries()].entries()) {
                    if (existentes[index].exists)
                        continue; // Nunca cambia saldos ni reservas históricas.
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, id, { ...datos, createdAt: ts() });
                    creadas++;
                }
                auditar({ creadas, omitidas: documentos.size - creadas, origen: d.origen === "excel" ? "excel" : "manual" });
                return { creadas, omitidas: documentos.size - creadas };
            }
            // Clasifica facturas ya registradas; no cambia saldos, reservas ni estados.
            if (accion === "asignarCentroCosto") {
                const ids = Array.isArray(d.ids) ? [...new Set(d.ids.map(identificador))] : [];
                (0, pp_tesoreria_policy_1.validarTesoreria)(ids.length > 0 && ids.length <= 150, "Selecciona entre 1 y 150 facturas.");
                const centroCostoId = String(d.centroCostoId ?? "");
                const centro = centroCostoId
                    ? (0, pp_tesoreria_policy_1.proyectarCentros)(await listar(CENTROS)).find((c) => c.id === centroCostoId && c.activo) : undefined;
                (0, pp_tesoreria_policy_1.validarTesoreria)(!centroCostoId || centro, "Selecciona un centro de costo activo de esta empresa.");
                const cuentas = await tx.getAll(...ids.map((id) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(id)));
                (0, pp_tesoreria_policy_1.validarTesoreria)(cuentas.every((c) => c.data()?.empresaId === empresaId), "Hay facturas que no existen en esta empresa.");
                const centroCosto = centro?.nombre ?? "";
                for (const c of cuentas)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { centroCostoId, centroCosto });
                auditar({ cuentas: cuentas.map((c) => ({ id: c.id, anterior: String(c.get("centroCosto") ?? "") })),
                    centroCostoId, centroCosto });
                return { actualizadas: cuentas.length, centroCosto };
            }
            // ── Planillas ──────────────────────────────────────────────────────────
            const leerPlanilla = async (id) => {
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc(identificador(id));
                const p = (await tx.get(ref)).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(p?.empresaId === empresaId, "La planilla no existe en esta empresa.");
                let firma;
                let firmaRef = null;
                if (p.firmaPlanillaId) {
                    firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(p.firmaPlanillaId));
                    firma = (await tx.get(firmaRef)).data();
                }
                const lineas = Array.isArray(p.lineas) ? p.lineas : [];
                const idsHistoricos = [...new Set(lineas.filter((l) => l.cuentaId && (!l.id || !l.nit))
                        .map((l) => String(l.cuentaId)))];
                const cuentas = p.estado === "borrador" && idsHistoricos.length
                    ? await tx.getAll(...idsHistoricos.map((i) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(i)))) : [];
                const cuentasPorId = new Map(cuentas.map((c) => [c.id, c.data() ?? {}]));
                const completa = completarBorradorHistorico({ ...p, id: ref.id }, cuentasPorId);
                const proyectada = proyectarPlanilla(completa, firma, empresaId);
                return { ref, p: proyectada, firmaEstado: proyectada.firmaEstado, firmaRef, estado: proyectada.estadoVisible,
                    datosHistoricos: !numeroPlanillaValido(p.numero) || !p.fecha || idsHistoricos.length > 0 };
            };
            const numeroDelBorrador = async (p) => {
                const numero = numeroPlanillaValido(p.numero) ? p.numero : (0, pp_tesoreria_policy_1.siguienteNumeroPlanilla)(await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores));
                (0, pp_tesoreria_policy_1.validarTesoreria)(numeroPlanillaValido(numero), "No hay un número de planilla válido para asignar.");
                return numero;
            };
            const anularFirma = (firmaRef, firmaEstado, motivo, planilla) => {
                if (!firmaRef || ["anulada", "rechazada", ""].includes(firmaEstado))
                    return;
                (0, pp_tesoreria_policy_1.validarTesoreria)(firmaEstado !== "firmada", "La planilla ya está aprobada para pago: no se puede anular ni devolver.");
                tx.update(firmaRef, { estado: "anulada", anuladaPor: userId, anuladaEn: ts(), motivoAnulacion: motivo, updatedAt: ts() });
                tx.create(db.collection("TBL_PP_FLUJO").doc(), { planillaId: firmaRef.id, loteId: String(planilla.firmaLoteId ?? ""),
                    empresaId, accion: "anulado", realizadoPor: userId, nombreActor: "Tesorería", observacion: motivo,
                    realizadoEn: ts(), metadatos: { origen: "tesoreria", tesoreriaPlanillaId: planilla.id } });
            };
            const antRef = (id) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos).doc(identificador(id));
            // Cruces de anticipo de un conjunto de líneas: anticipoId → centavos.
            const anticiposDeLineas = (lineas) => {
                const m = new Map();
                for (const l of lineas) {
                    for (const a of Array.isArray(l.anticipos) ? l.anticipos : []) {
                        m.set(String(a.id), (m.get(String(a.id)) ?? 0) + Number(a.valorCentavos ?? 0));
                    }
                }
                return m;
            };
            const leerAnticipos = async (ids) => ids.length
                ? (await tx.getAll(...ids.map(antRef))).filter((x) => x.exists && x.data()?.empresaId === empresaId) : [];
            const validarDatosPago = async (lineas) => {
                const nits = [...new Set(lineas.map((l) => l.nit))];
                if (!nits.length)
                    return [];
                const refs = nits.map((n) => db.collection(BENEFICIARIOS).doc(`${empresaId}_${n}`));
                const nrefs = nits.map((n) => db.collection(NUMEROS).doc(`${empresaId}_${n}`));
                const [beneficiarios, numeros] = await Promise.all([tx.getAll(...refs), tx.getAll(...nrefs)]);
                return nits.map((nit, i) => {
                    const benef = beneficiarios[i].data();
                    const numero = numeros[i].data();
                    const b = benef?.empresaId === empresaId ? benef : undefined;
                    const susLineas = lineas.filter((l) => l.nit === nit);
                    const falta = (0, pp_tesoreria_policy_1.faltantesTercero)({ documento: nit, razonSocial: b?.nombre, correoPagos: b?.email,
                        bancoCodigo: b?.bancoCodigo, tipoCuenta: b?.tipoCuenta,
                        numeroCuenta: numero?.empresaId === empresaId ? numero?.numeroCuenta : undefined }, { paraPago: true });
                    const nombre = b?.nombre || susLineas[0]?.terceroNombre || nit;
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!falta.length, `Completa en Terceros → Todos los datos de pago de ${nombre}: ${falta.join(", ")}.`);
                    for (const l of susLineas)
                        l.terceroNombre || (l.terceroNombre = String(b?.nombre ?? nit));
                    return { documento: nit, razonSocial: String(b.nombre), bancoCodigo: String(b.bancoCodigo),
                        tipoCuenta: String(b.tipoCuenta).replace(/^0+/, ""), numeroCuenta: String(numero.numeroCuenta),
                        tipoDocumento: (0, pp_tesoreria_policy_1.tipoDocumentoDe)(b), dv: String(b.digitoVerificacion ?? "") };
                });
            };
            // Lee y valida las líneas nuevas: facturas de cartera o pagos manuales.
            // Cada línea liquida su abono, retenciones y anticipo cruzado (neto > 0).
            const prepararLineas = async (entrada, planillaId, actuales = []) => {
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(entrada), "Agrega al menos una línea.");
                const lineas = entrada;
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const anticipos = lineas.some((l) => Number(l.anticipoCentavos ?? 0) > 0) ? await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos) : [];
                const reservas = new Map();
                const cuentaIds = lineas.map((l) => String(l.cuentaId ?? "")).filter(Boolean);
                (0, pp_tesoreria_policy_1.validarTesoreria)(new Set(cuentaIds).size === cuentaIds.length, "Hay facturas repetidas en la planilla.");
                const cuentas = cuentaIds.length
                    ? await tx.getAll(...cuentaIds.map((id) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(id)))) : [];
                const nuevas = [];
                for (const l of lineas) {
                    const concepto = conceptos.find((c) => c.id === l.conceptoId && c.tipo === "salida" && c.activo !== false);
                    let linea;
                    if (l.cuentaId) {
                        const snap = cuentas.find((s) => s.id === l.cuentaId);
                        const c = snap?.data();
                        (0, pp_tesoreria_policy_1.validarTesoreria)(c?.empresaId === empresaId && c.estado === "pendiente" && !c.borradorId, "Hay facturas ya incluidas en otra planilla, pagadas o inexistentes. Recarga la cartera.");
                        (0, pp_tesoreria_policy_1.validarTesoreria)(!actuales.some((a) => a.cuentaId === l.cuentaId), "La factura ya está en esta planilla.");
                        const conceptoFinal = concepto ?? conceptos.find((x) => x.id === c.conceptoId && x.tipo === "salida" && x.activo !== false);
                        (0, pp_tesoreria_policy_1.validarTesoreria)(conceptoFinal, `Asigna un concepto de salida a la factura ${c.factura}.`);
                        const saldo = (0, pp_tesoreria_policy_1.centavosTesoreria)(c.saldoCentavos);
                        const liq = (0, pp_tesoreria_policy_1.liquidarLinea)({ bruto: l.aplicadoCentavos ?? saldo, saldo, retenciones: l.retenciones,
                            anticipo: l.anticipoCentavos });
                        linea = { id: snap.id, cuentaId: snap.id, nit: c.nit, terceroNombre: c.proveedorNombre, proveedorId: c.proveedorId ?? "",
                            factura: c.factura, conceptoId: conceptoFinal.id, saldoCentavos: saldo, ...liq };
                    }
                    else {
                        (0, pp_tesoreria_policy_1.validarTesoreria)(concepto, "Asigna un concepto de salida activo a cada línea.");
                        const nit = documentoTercero(l.nit, String(l.tipoDocumento ?? "NIT"));
                        const esAnticipo = l.esAnticipo === true;
                        (0, pp_tesoreria_policy_1.validarTesoreria)(!esAnticipo || !Number(l.anticipoCentavos ?? 0), "Un anticipo no se paga cruzando otro anticipo.");
                        const liq = (0, pp_tesoreria_policy_1.liquidarLinea)({ bruto: l.brutoCentavos ?? l.valorCentavos, retenciones: l.retenciones,
                            anticipo: l.anticipoCentavos });
                        linea = { id: idDe(String(Date.now()), nit, String(nuevas.length), String(Math.random())), cuentaId: "", nit,
                            terceroNombre: "", proveedorId: "", factura: opcional(l.factura, 100).toUpperCase() || (esAnticipo ? "ANTICIPO" : "PAGO DIRECTO"),
                            conceptoId: concepto.id, esAnticipo, ...liq };
                    }
                    linea.anticipos = linea.anticipoCentavos > 0
                        ? (0, pp_tesoreria_policy_1.asignarAnticipos)(anticipos, linea.nit, linea.anticipoCentavos, reservas) : [];
                    nuevas.push(linea);
                }
                await validarDatosPago(nuevas);
                return { lineas: nuevas, cuentas: cuentas.filter((s) => cuentaIds.includes(s.id)), reservas };
            };
            const reservarAnticipos = (planillaId, reservas) => {
                for (const [id, v] of reservas) {
                    tx.update(antRef(id), { [`reservas.${planillaId}`]: admin.firestore.FieldValue.increment(v), updatedAt: ts() });
                }
            };
            const bancoEmisor = async (actual) => {
                if (d.bancoId) {
                    const id = identificador(d.bancoId);
                    if (actual?.bancoId === id && actual.bancoEmisor) {
                        return { bancoId: id, banco: actual.banco, bancoEmisor: actual.bancoEmisor };
                    }
                    const b = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.bancos).doc(id))).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(b?.empresaId === empresaId && b.activo !== false && b.tipoCuenta && b.numeroCuenta, "Selecciona un banco emisor activo y con cuenta de esta empresa.");
                    return { bancoId: id, banco: String(b.nombreInterno),
                        bancoEmisor: { codigo: b.codigo, codigoSuperfinanciera: b.codigoSuperfinanciera,
                            nombreBanco: b.nombreBanco, nombreInterno: b.nombreInterno,
                            tipoCuenta: b.tipoCuenta, numeroCuenta: b.numeroCuenta } };
                }
                if (actual && (d.banco === undefined || d.banco === actual.banco)) {
                    return { banco: actual.banco, ...(actual.bancoId ? { bancoId: actual.bancoId, bancoEmisor: actual.bancoEmisor } : {}) };
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(pp_tesoreria_policy_1.BANCOS_EMISORES.includes(d.banco), "Selecciona el banco emisor.");
                return { banco: d.banco, bancoId: "", bancoEmisor: null };
            };
            if (accion === "crearPlanilla" || accion === "crearBorrador") {
                const entrada = accion === "crearBorrador"
                    ? (Array.isArray(d.cuentaIds) ? d.cuentaIds.map((id) => ({ cuentaId: id })) : null)
                    : d.lineas;
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(entrada) && entrada.length > 0 && entrada.length <= 100, "Agrega entre 1 y 100 líneas a la planilla.");
                const nombre = texto(d.nombre);
                const emisor = await bancoEmisor();
                const fechaPlanilla = d.fecha ? (0, planeacion_policy_1.fecha)(d.fecha) : (0, pp_tesoreria_policy_1.hoyBogota)();
                const todas = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores);
                const numero = d.numero === undefined || d.numero === null || d.numero === ""
                    ? (0, pp_tesoreria_policy_1.siguienteNumeroPlanilla)(todas) : Number(d.numero);
                (0, pp_tesoreria_policy_1.validarTesoreria)(numeroPlanillaValido(numero), "Número de planilla inválido.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(!todas.some((p) => p.numero === numero && p.estado !== "anulada"), `La planilla N.º ${numero} ya existe. Usa la sugerida (${(0, pp_tesoreria_policy_1.siguienteNumeroPlanilla)(todas)}) o agrega las facturas a esa planilla.`);
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc();
                const { lineas, cuentas, reservas } = await prepararLineas(entrada, ref.id);
                const totalCentavos = (0, pp_tesoreria_policy_1.sumarCentavos)(lineas.map((l) => l.valorCentavos));
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores, ref.id, { numero, nombre, ...emisor, fecha: fechaPlanilla,
                    periodo: fechaPlanilla.slice(0, 7), estado: "borrador", lineas, totalCentavos,
                    cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean), firmaPlanillaId: "", avisos: {},
                    creadoPor: userId, createdAt: ts() });
                for (const s of cuentas)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, s.id, { estado: "reservada", borradorId: ref.id });
                reservarAnticipos(ref.id, reservas);
                auditar({ documentoId: ref.id, numero, totalCentavos, lineas: lineas.length });
                return { id: ref.id, numero };
            }
            if (accion === "editarPlanilla") {
                const { ref, p, estado } = await leerPlanilla(d.id);
                (0, pp_tesoreria_policy_1.validarTesoreria)(estado === "borrador", "Solo se edita una planilla en borrador. Devuélvela a borrador si ya está en firma.");
                const numero = await numeroDelBorrador(p);
                const actuales = Array.isArray(p.lineas) ? p.lineas : [];
                const liberar = new Set(Array.isArray(d.liberar) ? d.liberar.map(String) : []);
                const agregar = Array.isArray(d.agregar) && d.agregar.length
                    ? await prepararLineas(d.agregar, ref.id, actuales) : { lineas: [], cuentas: [], reservas: new Map() };
                const quedan = actuales.filter((l) => !liberar.has(String(l.id)));
                const lineas = [...quedan, ...agregar.lineas];
                (0, pp_tesoreria_policy_1.validarTesoreria)(lineas.length > 0 && lineas.length <= 100, "La planilla debe quedar con 1 a 100 líneas. Para quitarlas todas, anúlala.");
                const sueltas = actuales.filter((l) => liberar.has(String(l.id)));
                const liberadas = sueltas.filter((l) => l.cuentaId);
                const refsLiberadas = liberadas.map((l) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(l.cuentaId)));
                const reservasLiberadas = refsLiberadas.length ? await tx.getAll(...refsLiberadas) : [];
                (0, pp_tesoreria_policy_1.validarTesoreria)(reservasLiberadas.every((s) => s.data()?.empresaId === empresaId && s.data()?.borradorId === ref.id &&
                    s.data()?.estado === "reservada"), "La reserva de una factura cambió. Actualiza antes de quitarla.");
                const anticiposSueltos = anticiposDeLineas(sueltas);
                const vivos = new Set((await leerAnticipos([...anticiposSueltos.keys()])).map((x) => x.id));
                const nombre = d.nombre ? texto(d.nombre) : p.nombre;
                const emisor = await bancoEmisor(p);
                const totalCentavos = (0, pp_tesoreria_policy_1.sumarCentavos)(lineas.map((l) => l.valorCentavos));
                tx.set(ref, { numero, ...(p.fecha ? { fecha: p.fecha } : {}), nombre, ...emisor, lineas, totalCentavos,
                    cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean),
                    actualizadoPor: userId, updatedAt: ts() }, { merge: true });
                for (const s of agregar.cuentas)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, s.id, { estado: "reservada", borradorId: ref.id });
                for (const l of liberadas)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, l.cuentaId, { estado: "pendiente", borradorId: "" });
                reservarAnticipos(ref.id, agregar.reservas);
                for (const [id, v] of anticiposSueltos) {
                    if (vivos.has(id))
                        tx.update(antRef(id), { [`reservas.${ref.id}`]: admin.firestore.FieldValue.increment(-v), updatedAt: ts() });
                }
                auditar({ documentoId: ref.id, numero, agregadas: agregar.lineas.length, liberadas: liberar.size, totalCentavos });
                return { id: ref.id, numero, totalCentavos };
            }
            if (accion === "prepararFirma") {
                const { ref, p, estado, datosHistoricos } = await leerPlanilla(d.id);
                (0, pp_tesoreria_policy_1.validarTesoreria)(estado === "borrador", "Solo se prepara el PDF de una planilla en borrador. Actualiza la bandeja.");
                const numero = await numeroDelBorrador(p);
                (0, pp_tesoreria_policy_1.validarTesoreria)(p.fecha, "El borrador no tiene fecha de creación verificable. Solicita revisar su historial antes de enviarlo a firma.");
                const dia = (0, planeacion_policy_1.fecha)(p.fecha);
                const lineas = p.lineas;
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(lineas) && lineas.length && lineas.every((l) => l.id && l.nit), "Hay facturas históricas cuya reserva o tercero ya no coincide. Revisa las líneas antes de generar el PDF.");
                const terceros = await validarDatosPago(lineas);
                if (datosHistoricos) {
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores, ref.id, { numero, fecha: dia, lineas });
                    auditar({ documentoId: ref.id, numero, fecha: dia, lineas: lineas.length });
                }
                return { planilla: { id: ref.id, numero, fecha: dia, nombre: p.nombre, banco: p.banco, lineas }, terceros };
            }
            if (accion === "anularPlanilla" || accion === "anularBorrador") {
                const { ref, p, estado, firmaRef, firmaEstado } = await leerPlanilla(d.id);
                (0, pp_tesoreria_policy_1.validarTesoreria)((0, pp_tesoreria_policy_1.planillaAnulable)(estado), estado === "anulada" ? "La planilla ya está anulada."
                    : "Una planilla aprobada para pago o pagada no se puede anular.");
                const motivo = opcional(d.motivo, 500) || "Anulada desde Tesorería";
                const lineas = Array.isArray(p.lineas) ? p.lineas : [];
                const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(String(l.cuentaId)));
                const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
                const anticipos = await leerAnticipos([...anticiposDeLineas(lineas).keys()]);
                anularFirma(firmaRef, firmaEstado, motivo, p);
                for (const c of cuentas) {
                    if (c.data()?.borradorId === ref.id)
                        guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { estado: "pendiente", borradorId: "" });
                }
                for (const a of anticipos) {
                    tx.update(a.ref, { [`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(), updatedAt: ts() });
                }
                tx.set(ref, { estado: "anulada", motivoAnulacion: motivo, anuladaPor: userId, anuladaEn: ts(), updatedAt: ts() }, { merge: true });
                auditar({ documentoId: ref.id, numero: p.numero ?? null, motivo });
                return { id: ref.id };
            }
            if (accion === "devolverBorrador") {
                const { ref, p, estado, firmaRef, firmaEstado } = await leerPlanilla(d.id);
                (0, pp_tesoreria_policy_1.validarTesoreria)(["en_firma", "rechazada"].includes(estado), "Solo una planilla en firma o rechazada vuelve a borrador.");
                const motivo = opcional(d.motivo, 500) || "Devuelta a borrador para corregir";
                anularFirma(firmaRef, firmaEstado, motivo, p);
                tx.set(ref, { estado: "borrador", firmaPlanillaId: "", firmaAnteriores: admin.firestore.FieldValue.arrayUnion(String(p.firmaPlanillaId ?? "")),
                    updatedAt: ts() }, { merge: true });
                auditar({ documentoId: ref.id, numero: p.numero ?? null, motivo });
                return { id: ref.id };
            }
            if (accion === "vincularFirma") {
                const { ref, p, estado } = await leerPlanilla(d.id);
                const firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(d.planillaFirmaId));
                if (p.firmaPlanillaId === firmaRef.id && ["en_firma", "aprobada_pago", "pagada"].includes(estado)) {
                    return { id: ref.id };
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(estado === "borrador", "La planilla ya está en firma o cerrada.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(numeroPlanillaValido(p.numero) && p.fecha, "Actualiza la aplicación y prepara el borrador antes de vincular el PDF.");
                const f = (await tx.get(firmaRef)).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(f?.empresaId === empresaId && f.tesoreriaPlanillaId === ref.id && f.estado !== "anulada", "El PDF de firma no corresponde a esta planilla.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(f.nombrePlanillaDetectado === String(p.numero), "El número del PDF no coincide con la planilla. Genera un documento actualizado.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(p.lineas) && p.lineas.length && p.lineas.every((l) => l.nit && l.id), "Prepara las facturas y sus terceros antes de vincular el PDF.");
                const datosPago = new Map((await validarDatosPago(p.lineas)).map((t) => [t.documento, t]));
                const filasExcel = f.datosExcel?.filas_rows;
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(filasExcel) && filasExcel.length === p.lineas.length &&
                    p.lineas.every((l, i) => {
                        const fila = filasExcel[i];
                        const tercero = datosPago.get(l.nit);
                        return fila?.extras?.nit === l.nit &&
                            fila.extras.no_factura_orden_de_compra === `${l.factura ?? ""}${l.esAbono === true ? " (ABONO)" : ""}` &&
                            fila.extras.no_cuenta === tercero?.numeroCuenta && fila.extras.codigo_banco === tercero?.bancoCodigo &&
                            Math.round(fila.valor * 100) === l.valorCentavos;
                    }), "Las facturas o los datos de pago cambiaron mientras se generaba el PDF. Actualiza y genera un documento nuevo.");
                tx.set(ref, { estado: "en_firma", firmaPlanillaId: firmaRef.id, firmaLoteId: String(f.loteId ?? ""),
                    enviadaFirmaPor: userId, enviadaFirmaEn: ts(), updatedAt: ts() }, { merge: true });
                tx.update(firmaRef, { anexosTesoreria: Array.isArray(p.anexos) ? p.anexos : [] });
                auditar({ documentoId: ref.id, numero: p.numero, planillaFirmaId: firmaRef.id });
                return { id: ref.id };
            }
            if (accion === "confirmarPago") {
                const { ref, p, estado } = await leerPlanilla(d.id);
                if (estado === "pagada") {
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!d.fechaPago || (0, planeacion_policy_1.fecha)(d.fechaPago) === p.fechaPago, "El pago ya se confirmó con otra fecha.");
                    return { id: ref.id, yaConfirmado: true };
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(estado === "aprobada_pago", "Solo se confirma el pago de una planilla aprobada para pago (firmada).");
                const fechaPago = d.fechaPago ? (0, planeacion_policy_1.fecha)(d.fechaPago) : (0, pp_tesoreria_policy_1.hoyBogota)();
                (0, pp_tesoreria_policy_1.validarTesoreria)(fechaPago <= (0, pp_tesoreria_policy_1.hoyBogota)(), "La fecha de pago no puede ser futura.");
                const lineas = Array.isArray(p.lineas) ? p.lineas : [];
                const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(String(l.cuentaId)));
                const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
                const cruces = anticiposDeLineas(lineas);
                const anticipos = await leerAnticipos([...cruces.keys()]);
                // Abono: la factura baja su saldo en lo aplicado (bruto); si queda saldo,
                // vuelve a pendiente para la siguiente planilla.
                for (const c of cuentas) {
                    const x = c.data() ?? {};
                    if (x.borradorId !== ref.id)
                        continue;
                    const l = lineas.find((y) => y.cuentaId === c.id) ?? {};
                    const bruto = Number(l.brutoCentavos ?? l.valorCentavos ?? 0);
                    const saldo = Math.max(0, Number(x.saldoCentavos ?? 0) - bruto);
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { saldoCentavos: saldo, estado: saldo === 0 ? "pagada" : "pendiente", borradorId: "",
                        ...(saldo === 0 ? { pagadaEn: fechaPago } : {}),
                        abonos: admin.firestore.FieldValue.arrayUnion({ tipo: "planilla", planillaId: ref.id, numero: p.numero ?? null,
                            fecha: fechaPago, brutoCentavos: bruto, retencionesCentavos: Number(l.retencionesCentavos ?? 0),
                            anticipoCentavos: Number(l.anticipoCentavos ?? 0), netoCentavos: Number(l.valorCentavos ?? 0) }) });
                }
                for (const a of anticipos) {
                    const v = cruces.get(a.id) ?? 0;
                    const saldo = Math.max(0, Number(a.data()?.saldoCentavos ?? 0) - v);
                    tx.update(a.ref, { saldoCentavos: saldo, estado: saldo === 0 ? "cruzado" : "abierto",
                        [`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(),
                        movimientos: admin.firestore.FieldValue.arrayUnion({ tipo: "planilla", planillaId: ref.id, numero: p.numero ?? null,
                            fecha: fechaPago, valorCentavos: v }), updatedAt: ts() });
                }
                // Las líneas de anticipo dejan saldo a favor del tercero para cruzarlo después.
                for (const l of lineas.filter((y) => y.esAnticipo === true)) {
                    const valor = Number(l.brutoCentavos ?? l.valorCentavos ?? 0);
                    tx.set(antRef(idDe(empresaId, "anticipo-planilla", ref.id, String(l.id))), { empresaId, nit: l.nit,
                        terceroNombre: String(l.terceroNombre ?? ""), fecha: fechaPago, valorCentavos: valor, saldoCentavos: valor,
                        reservas: {}, movimientos: [], estado: "abierto", origen: "planilla", planillaId: ref.id, numero: p.numero ?? null,
                        descripcion: `Planilla N.º ${p.numero ?? ""} · ${l.factura ?? "ANTICIPO"}`, creadoPor: userId, createdAt: ts(), updatedAt: ts() });
                }
                tx.set(ref, { estado: "pagada", fechaPago, fechaFirmaGerencia: p.fechaFirmaGerencia,
                    pagadaPor: userId, pagadaRegistradaEn: ts(), updatedAt: ts() }, { merge: true });
                auditar({ documentoId: ref.id, numero: p.numero ?? null, fechaPago, totalCentavos: p.totalCentavos });
                return { id: ref.id };
            }
            // ── Anticipos ──────────────────────────────────────────────────────────
            const nombreTercero = async (nit, sugerido = "") => {
                const b = (await tx.get(db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))).data();
                const prov = (await listar(PROVEEDORES)).find((x) => String(x.nit ?? "").trim() === nit);
                return String(prov?.razonSocial || b?.nombre || sugerido || "").trim().slice(0, 160);
            };
            if (accion === "registrarAnticipo") {
                const nit = documentoTercero(d.nit, String(d.tipoDocumento ?? "NIT"));
                const valor = (0, pp_tesoreria_policy_1.centavosTesoreria)(d.valorCentavos);
                const fechaAnticipo = d.fecha ? (0, planeacion_policy_1.fecha)(d.fecha) : (0, pp_tesoreria_policy_1.hoyBogota)();
                (0, pp_tesoreria_policy_1.validarTesoreria)(fechaAnticipo <= (0, pp_tesoreria_policy_1.hoyBogota)(), "La fecha del anticipo no puede ser futura.");
                const nombre = await nombreTercero(nit);
                (0, pp_tesoreria_policy_1.validarTesoreria)(nombre, "Registra primero el tercero en Terceros.");
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos).doc();
                tx.create(ref, { empresaId, nit, terceroNombre: nombre, fecha: fechaAnticipo, valorCentavos: valor,
                    saldoCentavos: valor, reservas: {}, movimientos: [], estado: "abierto", origen: "manual",
                    descripcion: opcional(d.descripcion, 300), creadoPor: userId, createdAt: ts(), updatedAt: ts() });
                auditar({ documentoId: ref.id, nit, valorCentavos: valor, fecha: fechaAnticipo });
                return { id: ref.id };
            }
            if (accion === "importarAnticipos") {
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 anticipos por lote.");
                const proveedores = await listar(PROVEEDORES);
                const nombresEmpresa = [empresaId, config.empresaExcel, empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
                    .filter(Boolean).map(pp_tesoreria_policy_1.normalizarEmpresaExcel);
                const nuevos = new Map();
                for (const f of d.filas) {
                    (0, pp_tesoreria_policy_1.validarTesoreria)(nombresEmpresa.includes((0, pp_tesoreria_policy_1.normalizarEmpresaExcel)(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
                    const nit = documentoTercero(f.nit);
                    const referencia = (0, pp_tesoreria_policy_1.claveFactura)(f.referencia);
                    const id = idDe(empresaId, "anticipo", nit, referencia);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!nuevos.has(id), `Anticipo duplicado en el lote: ${referencia}.`);
                    const valor = (0, pp_tesoreria_policy_1.centavosTesoreria)(f.valorCentavos);
                    const nombre = String(proveedores.find((x) => String(x.nit ?? "").trim() === nit)?.razonSocial ?? f.tercero ?? "").trim();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(nombre, `Falta el nombre del tercero ${nit}.`);
                    nuevos.set(id, { nit, terceroNombre: nombre.slice(0, 160), fecha: f.fecha ? (0, planeacion_policy_1.fecha)(f.fecha) : (0, pp_tesoreria_policy_1.hoyBogota)(),
                        valorCentavos: valor, saldoCentavos: valor, reservas: {}, movimientos: [], estado: "abierto",
                        origen: "excel", referencia, descripcion: `Saldo a favor del Excel · ${referencia}` });
                }
                const existentes = await tx.getAll(...[...nuevos.keys()].map(antRef));
                let creados = 0;
                for (const [i, [id, datos]] of [...nuevos.entries()].entries()) {
                    if (existentes[i].exists)
                        continue;
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos, id, { ...datos, creadoPor: userId, createdAt: ts() });
                    creados++;
                }
                auditar({ creados, omitidos: nuevos.size - creados });
                return { creados, omitidos: nuevos.size - creados };
            }
            if (accion === "cruzarAnticipo") {
                const cRef = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(d.cuentaId));
                const aRef = antRef(String(d.anticipoId ?? ""));
                const [cs, as] = await Promise.all([tx.get(cRef), tx.get(aRef)]);
                const c = cs.data();
                const a = as.data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(c?.empresaId === empresaId && c.estado === "pendiente" && !c.borradorId, "Solo se cruza una factura pendiente que no esté en una planilla.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(a?.empresaId === empresaId && a.nit === c.nit && a.estado !== "anulado", "El anticipo no es de este tercero.");
                const valor = (0, pp_tesoreria_policy_1.centavosTesoreria)(d.valorCentavos);
                (0, pp_tesoreria_policy_1.validarTesoreria)(valor <= Number(c.saldoCentavos ?? 0), "El cruce no puede superar el saldo de la factura.");
                (0, pp_tesoreria_policy_1.validarTesoreria)(valor <= (0, pp_tesoreria_policy_1.disponibleAnticipo)({ ...a, id: as.id }), "El anticipo no tiene ese saldo disponible.");
                const hoy = (0, pp_tesoreria_policy_1.hoyBogota)();
                const saldoFactura = Number(c.saldoCentavos) - valor;
                const saldoAnticipo = Number(a.saldoCentavos) - valor;
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, cRef.id, { saldoCentavos: saldoFactura, estado: saldoFactura === 0 ? "pagada" : "pendiente",
                    ...(saldoFactura === 0 ? { pagadaEn: hoy } : {}),
                    abonos: admin.firestore.FieldValue.arrayUnion({ tipo: "cruce", anticipoId: aRef.id, fecha: hoy,
                        brutoCentavos: valor, retencionesCentavos: 0, anticipoCentavos: valor, netoCentavos: 0 }) });
                tx.update(aRef, { saldoCentavos: saldoAnticipo, estado: saldoAnticipo === 0 ? "cruzado" : "abierto",
                    movimientos: admin.firestore.FieldValue.arrayUnion({ tipo: "cruce", cuentaId: cRef.id, factura: c.factura,
                        fecha: hoy, valorCentavos: valor }), updatedAt: ts() });
                auditar({ documentoId: aRef.id, cuentaId: cRef.id, nit: c.nit, valorCentavos: valor });
                return { saldoFactura, saldoAnticipo };
            }
            // ── Borrado de datos de prueba (solo Desarrollo) ───────────────────────
            if (accion === "eliminar") {
                const tipo = String(d.tipo ?? "");
                (0, pp_tesoreria_policy_1.validarTesoreria)(pp_tesoreria_policy_1.TIPOS_ELIMINABLES.includes(tipo), "Tipo de dato inválido.");
                const motivo = "Eliminado por Desarrollo (datos de prueba)";
                if (tipo === "concepto") {
                    const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc(identificador(d.id));
                    const c = (await tx.get(ref)).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(c?.empresaId === empresaId, "El concepto no existe en esta empresa.");
                    const usada = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores)).find((p) => p.estado !== "anulada" &&
                        (Array.isArray(p.lineas) ? p.lineas : []).some((l) => l.conceptoId === ref.id));
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!usada, `El concepto está en la planilla N.º ${usada?.numero}. Elimina o anula esa planilla primero.`);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!(await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas)).some((e) => e.conceptoId === ref.id), "El concepto tiene entradas registradas. Puedes inactivarlo para conservar su historial.");
                    const cuentas = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas)).filter((x) => x.conceptoId === ref.id);
                    const presupuesto = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto)).filter((x) => x.conceptoId === ref.id);
                    for (const x of cuentas)
                        guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, x.id, { conceptoId: "" });
                    for (const x of presupuesto)
                        tx.delete(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto).doc(x.id));
                    tx.delete(ref);
                    auditar({ tipo, documentoId: ref.id, codigo: c.codigo, nombre: c.nombre, presupuestoEliminado: presupuesto.length });
                    return { eliminados: 1 + presupuesto.length };
                }
                if (tipo === "presupuesto") {
                    const periodo = (0, pp_tesoreria_policy_1.periodoTesoreria)(d.periodo);
                    const filas = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto)).filter((x) => x.periodo === periodo &&
                        (!d.conceptoId || x.conceptoId === d.conceptoId));
                    (0, pp_tesoreria_policy_1.validarTesoreria)(filas.length, "No hay valores de presupuesto para eliminar en ese mes.");
                    for (const x of filas)
                        tx.delete(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto).doc(x.id));
                    auditar({ tipo, periodo, conceptoId: d.conceptoId ?? "", eliminados: filas.length });
                    return { eliminados: filas.length };
                }
                if (tipo === "cuenta") {
                    const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(d.id));
                    const c = (await tx.get(ref)).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(c?.empresaId === empresaId, "La factura no existe en esta empresa.");
                    if (c.borradorId) {
                        const p = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc(identificador(c.borradorId)))).data();
                        (0, pp_tesoreria_policy_1.validarTesoreria)(!p || p.estado === "anulada", `La factura está en la planilla N.º ${p?.numero}. Libérala o elimina la planilla primero.`);
                    }
                    tx.delete(ref);
                    marcarCartera();
                    auditar({ tipo, documentoId: ref.id, nit: c.nit, factura: c.factura, saldoCentavos: c.saldoCentavos });
                    return { eliminados: 1 };
                }
                if (tipo === "planilla") {
                    const { ref, p, estado, firmaRef, firmaEstado } = await leerPlanilla(d.id);
                    const lineas = Array.isArray(p.lineas) ? p.lineas : [];
                    const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(String(l.cuentaId)));
                    const cuentas = (cuentaRefs.length ? await tx.getAll(...cuentaRefs) : []).filter((x) => x.exists);
                    const cruces = anticiposDeLineas(lineas);
                    const anticipos = await leerAnticipos([...cruces.keys()]);
                    const pagada = estado === "pagada";
                    const creados = pagada ? (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos)).filter((a) => a.origen === "planilla" && a.planillaId === ref.id) : [];
                    for (const a of creados) {
                        (0, pp_tesoreria_policy_1.validarTesoreria)(Number(a.saldoCentavos) === Number(a.valorCentavos) && !Object.values(a.reservas ?? {}).some((v) => Number(v) > 0), "El anticipo que creó esta planilla ya se usó; elimina primero ese cruce.");
                    }
                    if (firmaRef && firmaEstado && firmaEstado !== "anulada") {
                        tx.update(firmaRef, { estado: "anulada", anuladaPor: userId, anuladaEn: ts(), motivoAnulacion: motivo, updatedAt: ts() });
                    }
                    for (const c of cuentas) {
                        const x = c.data() ?? {};
                        const abonos = Array.isArray(x.abonos) ? x.abonos : [];
                        const propio = abonos.find((a) => a.tipo === "planilla" && a.planillaId === ref.id);
                        if (pagada && propio) {
                            guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { saldoCentavos: Number(x.saldoCentavos ?? 0) + Number(propio.brutoCentavos ?? 0),
                                estado: "pendiente", borradorId: "", abonos: abonos.filter((a) => a !== propio) });
                        }
                        else if (x.borradorId === ref.id) {
                            guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { estado: "pendiente", borradorId: "" });
                        }
                    }
                    for (const a of anticipos) {
                        const x = a.data() ?? {};
                        const movimientos = Array.isArray(x.movimientos) ? x.movimientos : [];
                        const propio = movimientos.find((m) => m.tipo === "planilla" && m.planillaId === ref.id);
                        tx.update(a.ref, pagada && propio
                            ? { saldoCentavos: Number(x.saldoCentavos ?? 0) + Number(propio.valorCentavos ?? 0), estado: "abierto",
                                movimientos: movimientos.filter((m) => m !== propio), updatedAt: ts() }
                            : { [`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(), updatedAt: ts() });
                    }
                    for (const a of creados)
                        tx.delete(antRef(a.id));
                    tx.delete(ref);
                    auditar({ tipo, documentoId: ref.id, numero: p.numero ?? null, estado, totalCentavos: p.totalCentavos });
                    return { eliminados: 1 };
                }
                if (tipo === "anticipo") {
                    const ref = antRef(String(d.id ?? ""));
                    const a = (await tx.get(ref)).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(a?.empresaId === empresaId, "El anticipo no existe en esta empresa.");
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!Object.values(a.reservas ?? {}).some((v) => Number(v) > 0), "El anticipo está en una planilla; libera esa línea primero.");
                    const movimientos = Array.isArray(a.movimientos) ? a.movimientos : [];
                    const enPlanilla = movimientos.find((m) => m.tipo === "planilla");
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!enPlanilla, `El anticipo se cruzó en la planilla N.º ${enPlanilla?.numero}; elimina primero esa planilla.`);
                    // Los cruces directos se devuelven a la factura.
                    const cruces = movimientos.filter((m) => m.tipo === "cruce" && m.cuentaId);
                    const cuentas = cruces.length
                        ? (await tx.getAll(...cruces.map((m) => db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(String(m.cuentaId))))).filter((x) => x.exists) : [];
                    for (const c of cuentas) {
                        const x = c.data() ?? {};
                        const abonos = Array.isArray(x.abonos) ? x.abonos : [];
                        const devolver = cruces.filter((m) => m.cuentaId === c.id).reduce((acc, m) => acc + Number(m.valorCentavos ?? 0), 0);
                        guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { saldoCentavos: Number(x.saldoCentavos ?? 0) + devolver,
                            estado: x.borradorId ? x.estado : "pendiente",
                            abonos: abonos.filter((y) => !(y.tipo === "cruce" && y.anticipoId === ref.id)) });
                    }
                    tx.delete(ref);
                    auditar({ tipo, documentoId: ref.id, nit: a.nit, valorCentavos: a.valorCentavos, crucesDevueltos: cruces.length });
                    return { eliminados: 1 };
                }
                // Tercero: borra sus datos de pago; el proveedor de Compras solo si nació en Tesorería.
                const documento = String(d.documento ?? "").trim().toUpperCase();
                (0, pp_tesoreria_policy_1.validarTesoreria)(/^[A-Z0-9]{5,15}$/.test(documento), "Documento inválido.");
                const [cuentas, planillas, anticipos, proveedores] = await Promise.all([listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas), listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores),
                    listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.anticipos), listar(PROVEEDORES)]);
                const usos = cuentas.filter((x) => x.nit === documento).length + anticipos.filter((x) => x.nit === documento).length +
                    planillas.filter((p) => p.estado !== "anulada" && (Array.isArray(p.lineas) ? p.lineas : [])
                        .some((l) => l.nit === documento)).length;
                (0, pp_tesoreria_policy_1.validarTesoreria)(!usos, "El tercero tiene facturas, anticipos o planillas: elimínalos primero.");
                const bRef = db.collection(BENEFICIARIOS).doc(`${empresaId}_${documento}`);
                const nRef = db.collection(NUMEROS).doc(`${empresaId}_${documento}`);
                const [bs, ns] = await Promise.all([tx.get(bRef), tx.get(nRef)]);
                const prov = proveedores.filter((x) => String(x.nit ?? "").trim() === documento);
                const borrarProveedor = prov.length === 1 && prov[0].origen === "tesoreria";
                (0, pp_tesoreria_policy_1.validarTesoreria)(bs.exists || borrarProveedor, "El tercero no tiene datos de Tesorería para eliminar; su ficha es de Compras.");
                if (bs.exists)
                    tx.delete(bRef);
                if (ns.exists)
                    tx.delete(nRef);
                let rutPath = "";
                if (borrarProveedor) {
                    tx.delete(db.collection(PROVEEDORES).doc(prov[0].id));
                    const rut = prov[0].documentos?.rut;
                    if (rut?.origen === "tesoreria" && String(rut.path ?? "").startsWith(`compras/${empresaId}/`))
                        rutPath = String(rut.path);
                }
                auditar({ tipo, documento, proveedorEliminado: borrarProveedor });
                return { eliminados: 1, proveedorEliminado: borrarProveedor, rutPath };
            }
            throw new Error("Acción no implementada.");
        });
        if (accion === "guardarTercero" && resultado.nuevo) {
            // Compras define la categoría del tercero creado en Tesorería.
            resultado.comprasNotificados = await avisarCategoriaCompras(db, empresaId, resultado.proveedorId, resultado.razonSocial, resultado.id, userId).catch(() => 0);
        }
        if (rutAdjunto) {
            // El RUT queda en el expediente de Compras, pendiente de revisión de Calidad.
            resultado.rutGuardado = await guardarRutEnExpediente(db, empresaId, resultado.proveedorId, rutAdjunto, String(d.rutNombre ?? "RUT"), userId).catch((error) => {
                functions.logger.error("pp.tesoreria.rut", { error: error instanceof Error ? error.message : String(error) });
                return false;
            });
        }
        if (accion === "eliminar" && resultado.rutPath) {
            await bucket().file(resultado.rutPath).delete().catch(() => undefined);
        }
        if (accion === "eliminar")
            delete resultado.rutPath;
        return resultado;
    }
    catch (error) {
        if (error instanceof functions.https.HttpsError)
            throw error;
        if (error instanceof Error && error.constructor === Error)
            throw new functions.https.HttpsError("failed-precondition", error.message);
        functions.logger.error("pp.tesoreria.error", { tipo: error?.code ?? "unknown" });
        throw new functions.https.HttpsError("internal", "No se pudo completar la operación. Recarga e intenta de nuevo.");
    }
}
// Avisos de pago por tercero. Se reserva cada envío en una transacción
// (sin duplicar si dos personas pulsan a la vez) y luego se envía fuera de
// ella; el resultado queda en la planilla y permite reintentar los fallidos.
async function enviarAvisos(db, userId, empresaId, d) {
    (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(d.nits) && d.nits.length > 0 && d.nits.length <= 100, "Selecciona los terceros a notificar.");
    const preparado = await db.runTransaction(async (tx) => {
        const { config, empresaNombre } = await verificarAcceso(tx, db, userId, empresaId, "enviarAvisosPago");
        (0, pp_tesoreria_policy_1.validarTesoreria)(config.correoCuentaId, "Desarrollo debe elegir en Admin el buzón que envía los avisos de pago.");
        const pago = d.firmaId ? await leerPagoFirma(tx, db, empresaId, d.firmaId) : null;
        const ref = pago?.ref ?? db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc(identificador(d.id));
        let p;
        if (pago) {
            (0, pp_tesoreria_policy_1.validarTesoreria)(!pago.filasIncompletas, "Hay filas incompletas en el Excel de la planilla. Revisa el PDF antes de enviar.");
            p = pago.p;
        }
        else {
            const actual = (await tx.get(ref)).data();
            (0, pp_tesoreria_policy_1.validarTesoreria)(actual?.empresaId === empresaId, "La planilla no existe en esta empresa.");
            const firma = actual.firmaPlanillaId
                ? (await tx.get(db.collection(PLANILLAS_FIRMA).doc(identificador(actual.firmaPlanillaId)))).data()
                : undefined;
            p = proyectarPlanilla({ ...actual, id: ref.id }, firma, empresaId);
        }
        const estado = p.estadoVisible;
        (0, pp_tesoreria_policy_1.validarTesoreria)(["aprobada_pago", "pagada"].includes(estado), "Los avisos se envían cuando la planilla está aprobada para pago.");
        (0, pp_tesoreria_policy_1.validarTesoreria)(!d.estadoEsperado || d.estadoEsperado === estado, "El estado de pago cambió. Actualiza la planilla antes de enviar.");
        const porPagar = estado !== "pagada";
        const tipo = porPagar ? "aprobacion" : "pago";
        const lineas = Array.isArray(p.lineas) ? p.lineas : [];
        const avisos = p.avisos ?? {};
        const envios = [];
        const reenvios = new Set(Array.isArray(d.reenviarNits) ? d.reenviarNits.map(String) : []);
        for (const nit of new Set(d.nits.map(String))) {
            const suyas = lineas.filter((l) => l.nit === nit);
            (0, pp_tesoreria_policy_1.validarTesoreria)(suyas.length, `El tercero ${nit} no está en la planilla.`);
            if (avisos[nit]?.estado === "enviando" ||
                (avisos[nit]?.estado === "enviado" && (avisos[nit].tipo ?? "pago") === tipo &&
                    !reenvios.has(nit) && d.reenviar !== true))
                continue;
            const b = (await tx.get(db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))).data();
            const correo = String(b?.email ?? "").trim();
            envios.push({ nit, correo, tercero: String(suyas[0].terceroNombre || b?.nombre || nit),
                lineas: suyas.map((l) => ({ factura: String(l.factura), valorCentavos: Number(l.valorCentavos),
                    brutoCentavos: Number(l.brutoCentavos ?? l.valorCentavos), retencionesCentavos: Number(l.retencionesCentavos ?? 0),
                    anticipoCentavos: Number(l.anticipoCentavos ?? 0), esAbono: l.esAbono === true })) });
        }
        for (const e of envios) {
            tx.set(ref, {
                ...(pago?.excel ? { empresaId, firmaId: d.firmaId } : {}),
                avisos: { [e.nit]: { estado: (0, pp_tesoreria_policy_1.correoValido)(e.correo) ? "enviando" : "sin_correo",
                        tipo, correo: e.correo, solicitadoPor: userId, solicitadoEn: ts() } },
            }, { merge: true });
        }
        return { ref, envios, cuentaId: String(config.correoCuentaId), empresaNombre, porPagar, tipo };
    });
    const ref = preparado.ref;
    let enviados = 0;
    let fallidos = 0;
    for (const e of preparado.envios) {
        if (!(0, pp_tesoreria_policy_1.correoValido)(e.correo)) {
            fallidos++;
            continue;
        }
        try {
            const msg = correoAvisoPago({ deudor: preparado.empresaNombre, nit: e.nit, tercero: e.tercero,
                lineas: e.lineas, porPagar: preparado.porPagar });
            const r = await (0, correo_1.enviarCorreoDesdeCuenta)({ empresaId, cuentaId: preparado.cuentaId, to: e.correo,
                subject: msg.asunto, html: msg.html, texto: msg.texto });
            await ref.update({ [`avisos.${e.nit}`]: { estado: "enviado", correo: e.correo, desde: r.desde,
                    tipo: preparado.tipo, messageId: r.messageId, enviadoPor: userId, enviadoEn: ts() } });
            enviados++;
        }
        catch (error) {
            fallidos++;
            await ref.update({ [`avisos.${e.nit}`]: { estado: "fallido", correo: e.correo,
                    tipo: preparado.tipo, error: (error instanceof Error ? error.message : String(error)).slice(0, 300),
                    enviadoPor: userId, enviadoEn: ts() } });
        }
    }
    await db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.auditoria).add({ empresaId, accion: "enviarAvisosPago", actorId: userId,
        documentoId: ref.id, enviados, fallidos, omitidos: d.nits.length - preparado.envios.length, createdAt: ts() });
    return { enviados, fallidos, omitidos: d.nits.length - preparado.envios.length };
}
exports.ppTesoreriaOperar = functions.region("us-central1")
    .runWith({ timeoutSeconds: 120, memory: "512MB" }).https.onCall(operarTesoreria);
const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
    "septiembre", "octubre", "noviembre", "diciembre"];
const pct = (a, b) => b > 0 ? `${Math.round((a / b) * 100)} %` : "—";
// Mensaje diario: título con el nombre de la empresa y corte al día anterior.
function mensajePresupuestoDiario(empresaNombre, corte, r, carteraVencida = 0) {
    const [y, m, dia] = corte.split("-");
    const resultado = r.entradas.ejecutado - r.salidas.ejecutado;
    const disponible = r.salidas.presupuesto - r.salidas.ejecutado - r.salidas.reservado;
    return [
        `🏢 *${empresaNombre.toLocaleUpperCase("es-CO")}*`,
        `💰 *Presupuesto de ${MESES[Number(m) - 1]} ${y}* · corte ${dia}/${m}/${y}`,
        "",
        "📥 *Entradas*",
        `Presupuesto: ${pesos(r.entradas.presupuesto)}`,
        `Ejecutado: ${pesos(r.entradas.ejecutado)} (${pct(r.entradas.ejecutado, r.entradas.presupuesto)})`,
        "",
        "📤 *Erogaciones*",
        `Presupuesto: ${pesos(r.salidas.presupuesto)}`,
        `Ejecutado: ${pesos(r.salidas.ejecutado)} (${pct(r.salidas.ejecutado, r.salidas.presupuesto)})`,
        `En planillas: ${pesos(r.salidas.reservado)}`,
        `Disponible: ${pesos(disponible)}`,
        "",
        `${resultado >= 0 ? "🟢 *Superávit*" : "🔴 *Déficit*"}: ${pesos(Math.abs(resultado))}`,
        ...(carteraVencida > 0 ? [`⏰ Cuentas por pagar vencidas: ${pesos(carteraVencida)}`] : []),
        "",
        "Ingresa a Tesorería para ver el detalle por concepto.",
    ].join("\n");
}
async function detalleResumenTesoreria(db, empresaId, corte) {
    return db.runTransaction(async (tx) => {
        const leer = async (tabla) => (await tx.get(db.collection(tabla).where("empresaId", "==", empresaId)))
            .docs.map((s) => ({ ...s.data(), id: s.id }));
        const [empresa, conceptos, presupuesto, planillas, cuentas, entradas] = await Promise.all([
            tx.get(db.collection("TBL_EMPRESAS").doc(empresaId)), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto),
            leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas)
        ]);
        const ids = [...new Set(planillas.map((p) => String(p.firmaPlanillaId || "")).filter(Boolean))];
        const firmas = ids.length ? await tx.getAll(...ids.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
        const porFirma = new Map(firmas.map((f) => [f.id, f.data()]));
        const nombre = String(empresa.get("nombre") || empresa.get("razonSocial") || empresaId);
        const resumen = (0, pp_tesoreria_policy_1.resumenPresupuesto)({ periodo: corte.slice(0, 7), corte, conceptos, presupuesto, entradas,
            planillas: planillas.map((p) => proyectarPlanilla(p, porFirma.get(String(p.firmaPlanillaId || "")), empresaId)) });
        return { empresa: nombre, corte, resumen, entradas, cuentas };
    });
}
// Variables de la plantilla aprobada en Meta, en el orden de sus marcadores.
function variablesPresupuestoDiario(empresaNombre, corte, r) {
    const [y, m, dia] = corte.split("-");
    const resultado = r.entradas.ejecutado - r.salidas.ejecutado;
    return { empresa: empresaNombre.toLocaleUpperCase("es-CO"), periodo: `${MESES[Number(m) - 1]} ${y}`,
        corte: `${dia}/${m}/${y}`, entradas: pesos(r.entradas.ejecutado), salidas: pesos(r.salidas.ejecutado),
        resultado: `${resultado >= 0 ? "Superávit" : "Déficit"} ${pesos(Math.abs(resultado))}` };
}
exports.ppTesoreriaResumenDiario = functions.region("us-central1").runWith(whatsapp_runtime_1.whatsappRuntime)
    .pubsub.schedule("0 8 * * *").timeZone("America/Bogota").onRun(async () => {
    const db = admin.firestore();
    const hoy = (0, pp_tesoreria_policy_1.hoyBogota)();
    const corte = new Date(Date.parse(`${hoy}T12:00:00Z`) - 86400000).toISOString().slice(0, 10);
    const configs = await db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.config).where("resumenDiarioWhatsApp", "==", true).get();
    for (const c of configs.docs) {
        const empresaId = c.id;
        try {
            // Una sola vez por empresa y día, aunque el programador reintente.
            const marca = db.collection(ENVIOS).doc(`${empresaId}_${hoy}`);
            const nuevo = await db.runTransaction(async (tx) => {
                if ((await tx.get(marca)).exists)
                    return false;
                tx.create(marca, { empresaId, fecha: hoy, corte, createdAt: ts() });
                return true;
            });
            if (!nuevo)
                continue;
            const leer = async (tabla) => (await db.collection(tabla).where("empresaId", "==", empresaId).get())
                .docs.map((s) => ({ ...s.data(), id: s.id }));
            const [empresa, conceptos, presupuesto, planillas, cuentas, entradas] = await Promise.all([
                db.collection("TBL_EMPRESAS").doc(empresaId).get(), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto),
                leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas), leer(pp_tesoreria_policy_1.TESORERIA_TABLAS.entradas)
            ]);
            const firmaIds = [...new Set(planillas.map((p) => String(p.firmaPlanillaId ?? "")).filter(Boolean))];
            const firmas = firmaIds.length
                ? await db.getAll(...firmaIds.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
            const porFirma = new Map(firmas.map((s) => [s.id, s.data()]));
            const nombre = String(empresa.get("nombre") || empresa.get("razonSocial") || empresaId);
            const r = (0, pp_tesoreria_policy_1.resumenPresupuesto)({ periodo: corte.slice(0, 7), corte, conceptos, presupuesto, entradas,
                planillas: planillas.map((p) => proyectarPlanilla(p, porFirma.get(String(p.firmaPlanillaId ?? "")), empresaId)) });
            const vencida = cuentas.filter((x) => ["pendiente", "reservada"].includes(x.estado) &&
                (0, pp_tesoreria_policy_1.edadCartera)(String(x.vencimiento), corte) !== "CORRIENTE").reduce((s, x) => s + Number(x.saldoCentavos ?? 0), 0);
            const mensaje = mensajePresupuestoDiario(nombre, corte, r, vencida);
            const conPdf = c.get("resumenDiarioPdf") === true;
            const pdf = conPdf ? await (0, pp_resumen_pdf_1.generarResumenTesoreriaPdf)({ empresa: nombre, corte, resumen: r, entradas, cuentas }) : null;
            const variables = variablesPresupuestoDiario(nombre, corte, r);
            if (conPdf)
                variables.resultado = pesos(r.entradas.ejecutado - r.salidas.ejecutado);
            const envio = await (0, whatsapp_1.sendWhatsAppRoute)({ empresaId, routeId: "tesoreria_presupuesto_diario", mensaje,
                ...(pdf ? { pdf: { bytes: pdf, nombre: `resumen_tesoreria_${empresaId}_${corte}.pdf` } } : {}),
                metadata: { tipo: "tesoreria_presupuesto_diario", templateKey: conPdf ? "tesoreria_resumen_pdf" : "tesoreria_presupuesto_diario",
                    templateVariables: variables } });
            await marca.set({ enviados: envio.sent, omitido: envio.skipped, updatedAt: ts() }, { merge: true });
        }
        catch (error) {
            functions.logger.error("pp.tesoreria.resumen_diario", { empresaId,
                error: error instanceof Error ? error.message : String(error) });
        }
    }
    return null;
});
