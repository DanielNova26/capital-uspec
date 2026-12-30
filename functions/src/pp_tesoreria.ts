import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v1";
import {randomUUID} from "crypto";
import {signedUserId, sha256} from "./security_policy";
import {fecha} from "./planeacion_policy";
import {TESORERIA_TABLAS as tablas, TesoreriaDato as Dato,
  validarTesoreria as exigir, nivelTesoreria, permisoTesoreria, proyectarSocio, centavosTesoreria,
  periodoTesoreria, claveFactura, normalizarEmpresaExcel, sumarCentavos,
  appTesoreriaHabilitada, rolConfiguradoVigente, gerenciaPresupuestoVigente,
  TIPOS_DOCUMENTO, TIPOS_CUENTA, BANCOS_EMISORES, digitoTercero, tipoIdBanco,
  tipoDocumentoDe, correoValido, codigoBanco, faltantesTercero, nombreConcepto,
  siguienteCodigoConcepto, siguienteNumeroPlanilla, estadoPlanilla, planillaAnulable,
  hoyBogota, resumenPresupuesto, edadCartera, liquidarLinea, disponibleAnticipo, asignarAnticipos,
  TIPOS_ELIMINABLES, proyectarCentros, resolverCentro} from "./pp_tesoreria_policy";
import {leerRutPdf} from "./pp_rut";
import {enviarCorreoDesdeCuenta} from "./correo";
import {sendWhatsAppRoute} from "./whatsapp";
import {whatsappRuntime} from "./whatsapp_runtime";
import {operarAnexosPlanilla} from "./pp_tesoreria_anexos";
import {generarResumenTesoreriaPdf} from "./pp_resumen_pdf";

const PROVEEDORES = "TBL_COMPRAS_PROVEEDORES";
const BENEFICIARIOS = "TBL_PAGOS_BENEFICIARIOS";
const NUMEROS = "TBL_PAGOS_BENEFICIARIOS_CUENTA";
const PLANILLAS_FIRMA = "TBL_PP_PLANILLAS";
const CENTROS = "TBL_CENTROS_COSTOS";
const ENVIOS = "TBL_PP_TESORERIA_ENVIOS";
const ROLES_BANCARIOS = ["tesoreria", "admin_doc", "desarrollador"];

const texto = (v: unknown, max = 160): string => {
  exigir(typeof v === "string" && v.trim().length > 0 && v.length <= max && !v.includes("\u0000"), "Completa los campos de texto.");
  return v.trim().replace(/\s+/g, " ");
};
const opcional = (v: unknown, max = 160): string => {
  const s = String(v ?? "").replace(/\s+/g, " ").trim();
  exigir(s.length <= max && !s.includes("\u0000"), "Hay un campo demasiado largo.");
  return s;
};
const identificador = (v: unknown): string => {
  const s = texto(v); exigir(!s.includes("/") && !/^__.*__$/.test(s), "Identificador inválido."); return s;
};
const documentoTercero = (v: unknown, tipo = "NIT"): string => {
  const s = String(v ?? "").trim().toUpperCase().replace(/[.\s-]/g, "");
  exigir(tipo === "PA" ? /^[A-Z0-9]{5,15}$/.test(s) : /^\d{5,15}$/.test(s),
    "El documento debe tener de 5 a 15 dígitos, sin puntos ni dígito de verificación.");
  return s;
};
const idDe = (...valores: string[]) => sha256(JSON.stringify(valores));
const ultimos4 = (s: string) => s.length <= 4 ? "••••" : `${"•".repeat(Math.min(8, s.length - 4))}${s.slice(-4)}`;
const ts = () => admin.firestore.FieldValue.serverTimestamp();
// Algunos despliegues inicializan Admin sin storageBucket. Usar el mismo
// bucket que los clientes; no deducir un .appspot.com que este proyecto no usa.
const bucket = () => admin.storage().bucket(
  admin.app().options.storageBucket || "integra360-94704.firebasestorage.app");

function pdfDesdeBase64(v: unknown): Buffer {
  exigir(typeof v === "string" && v.length > 100 && v.length <= 8_000_000, "Sube el RUT en PDF (máximo 6 MB).");
  const pdf = Buffer.from(v, "base64");
  exigir(pdf.subarray(0, 5).toString("latin1") === "%PDF-", "El archivo no es un PDF.");
  return pdf;
}

// RUT guardado en el expediente del proveedor en Compras (documentos.rut).
async function rutDelExpediente(db: FirebaseFirestore.Firestore, empresaId: string,
  ref: {proveedorId?: unknown; documento?: unknown}): Promise<{proveedorId: string; path: string}> {
  let p: Dato | undefined;
  if (ref.proveedorId) {
    const snap = await db.collection(PROVEEDORES).doc(identificador(ref.proveedorId)).get();
    p = snap.exists ? {...snap.data(), id: snap.id} : undefined;
  } else {
    const documento = String(ref.documento ?? "").trim();
    exigir(/^[A-Z0-9]{5,15}$/i.test(documento), "Documento inválido.");
    const q = await db.collection(PROVEEDORES).where("empresaId", "==", empresaId).where("nit", "==", documento).limit(2).get();
    exigir(q.size <= 1, "El documento está duplicado en Compras; consolídalo antes de leer su RUT.");
    p = q.docs[0] ? {...q.docs[0].data(), id: q.docs[0].id} : undefined;
  }
  exigir(p?.empresaId === empresaId, "El tercero no está en Compras de esta empresa.");
  const rut = p.documentos?.rut ?? {};
  const path = String(rut.documentoOriginalPath || rut.path || "");
  exigir(path, "El tercero no tiene RUT en su expediente de Compras.");
  exigir(path.startsWith(`compras/${empresaId}/`), "El RUT del expediente no pertenece a esta empresa.");
  return {proveedorId: String(p.id), path};
}

async function leerRutExpediente(db: FirebaseFirestore.Firestore, empresaId: string,
  ref: {proveedorId?: unknown; documento?: unknown}): Promise<Dato> {
  const r = await rutDelExpediente(db, empresaId, ref);
  const archivo = bucket().file(r.path);
  const [meta] = await archivo.getMetadata();
  exigir(Number(meta.size ?? 0) <= 8_000_000, "El RUT del expediente supera 8 MB.");
  const [pdf] = await archivo.download();
  exigir(pdf.subarray(0, 5).toString("latin1") === "%PDF-",
    "El RUT del expediente es una imagen o no es PDF: cárgalo en PDF para leer sus datos.");
  return {...leerRutPdf(pdf), proveedorId: r.proveedorId, origenRut: "expediente"};
}

// Guarda el RUT subido en Tesorería en el expediente de Compras, pendiente de
// revisión de Calidad como cualquier documento nuevo. Nunca reemplaza uno existente.
async function guardarRutEnExpediente(db: FirebaseFirestore.Firestore, empresaId: string,
  proveedorId: string, pdf: Buffer, nombre: string, userId: string): Promise<boolean> {
  const ref = db.collection(PROVEEDORES).doc(identificador(proveedorId));
  const actual = (await ref.get()).data();
  if (actual?.empresaId !== empresaId || actual?.documentos?.rut?.url || actual?.documentos?.rut?.path) return false;
  const base = (nombre || "RUT").replace(/[^\w.-]/g, "_").replace(/\.pdf$/i, "").slice(0, 80) || "RUT";
  const path = `compras/${empresaId}/documentos_asociados/${Date.now()}_${base}.pdf`;
  const token = randomUUID();
  await bucket().file(path).save(pdf, {resumable: false, contentType: "application/pdf",
    metadata: {metadata: {firebaseStorageDownloadTokens: token, origen: "tesoreria"}}});
  const url = `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
  const guardado = await db.runTransaction(async (tx) => {
    const p = (await tx.get(ref)).data();
    if (p?.empresaId !== empresaId || p?.documentos?.rut?.url || p?.documentos?.rut?.path) return false;
    tx.update(ref, {"documentos.rut": {url, nombre: `${base}.pdf`, path, fechaSubida: admin.firestore.Timestamp.now(),
      estadoCalidad: "pendiente_revision_calidad", subidoPor: userId, origen: "tesoreria"}, "updatedAt": ts()});
    return true;
  });
  if (!guardado) await bucket().file(path).delete().catch(() => undefined);
  return guardado;
}

// Completa, solo donde está vacío, los datos del tercero con su RUT del expediente.
async function completarDesdeRut(db: FirebaseFirestore.Firestore, userId: string, empresaId: string, d: Dato) {
  await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, "completarDesdeRut"));
  exigir(Array.isArray(d.documentos) && d.documentos.length > 0 && d.documentos.length <= 10,
    "Procesa de 1 a 10 terceros por vez.");
  const resultados: Dato[] = [];
  for (const documento of new Set<string>(d.documentos.map((x: unknown) => String(x ?? "").trim()))) {
    try {
      const rut = await leerRutExpediente(db, empresaId, {documento});
      exigir(rut.textoLeido, "El PDF del RUT no contiene texto legible: completa los datos a mano o carga el PDF original de la DIAN.");
      exigir(rut.documento, "No se pudo identificar el documento del RUT con un DV válido. Revísalo individualmente antes de guardar.");
      exigir(rut.documento === documento, `El RUT del expediente es de otro documento (${rut.documento}).`);
      const campos = await db.runTransaction(async (tx) => {
        await verificarAcceso(tx, db, userId, empresaId, "completarDesdeRut");
        const pRef = db.collection(PROVEEDORES).doc(String(rut.proveedorId));
        const bRef = db.collection(BENEFICIARIOS).doc(`${empresaId}_${documento}`);
        const [ps, bs] = await Promise.all([tx.get(pRef), tx.get(bRef)]);
        const prov = ps.data() ?? {};
        const benef = bs.data();
        exigir(prov.empresaId === empresaId && prov.nit === documento,
          "El proveedor cambió de empresa o documento. Recarga antes de continuar.");
        exigir(!benef || benef.empresaId === empresaId, "El beneficiario no pertenece a esta empresa.");
        const vacio = (v: unknown) => !String(v ?? "").trim();
        const cp: Dato = {};
        const cb: Dato = {};
        const nombres = new Set<string>();
        const telefono = String(rut.telefono ?? "").replace(/\D/g, "");
        const correo = String(rut.correo ?? "").trim().toLowerCase();
        if (vacio(prov.razonSocial) && rut.razonSocial) {
          cp.razonSocial = String(rut.razonSocial).toLocaleUpperCase("es-CO"); nombres.add("Razón social");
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
        if (vacio(prov.email) && correoValido(correo)) {
          cp.email = correo;
          nombres.add("Correo");
        }
        if (benef) {
          if (vacio(benef.email) && correoValido(correo)) {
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
        if (Object.keys(cp).length) tx.set(pRef, {...cp, updatedAt: ts()}, {merge: true});
        if (Object.keys(cb).length) tx.set(bRef, {...cb, actualizadoPor: userId, updatedAt: ts()}, {merge: true});
        if (nombres.size) {
          tx.create(db.collection(tablas.auditoria).doc(), {empresaId, accion: "completarDesdeRut", actorId: userId,
            documento, proveedorId: rut.proveedorId, campos: [...nombres], createdAt: ts()});
        }
        return [...nombres];
      });
      resultados.push({documento, campos});
    } catch (error) {
      resultados.push({documento, campos: [], error: error instanceof Error ? error.message : String(error)});
    }
  }
  return {resultados, completados: resultados.filter((r) => r.campos.length).length};
}

// Nombre como lo admite el banco: mayúscula y máximo 36 caracteres sin partir palabras.
function nombreBancario(nombre: string): string {
  const s = nombre.toLocaleUpperCase("es-CO").replace(/\s+/g, " ").trim();
  if (s.length <= 36) return s;
  const corte = s.slice(0, 37).lastIndexOf(" ");
  return (corte > 10 ? s.slice(0, corte) : s.slice(0, 36)).trim();
}

// Proyección de un tercero: Compras (identidad) + beneficiario (pago).
function proyectarTerceros(proveedores: Dato[], beneficiarios: Dato[], numeros: Dato[], verNumero: boolean): Dato[] {
  const porDoc = new Map<string, Dato>();
  const activos = [...proveedores].sort((a, b) => Number(b.activo !== false) - Number(a.activo !== false));
  for (const p of activos) {
    const doc = String(p.nit ?? "").trim();
    if (!doc || porDoc.has(doc)) continue;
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
    if (!doc) continue;
    const t = porDoc.get(doc) ?? {id: doc, documento: doc, enCompras: false, proveedorId: "",
      razonSocial: String(b.nombre ?? ""), direccion: String(b.direccion ?? ""),
      telefono: String(b.telefono ?? ""), ciudad: "", correoCompras: "", contacto: "",
      categorias: [], categoria: "", pendienteCategoria: false, tieneRut: false, activo: true, origen: "beneficiarios"};
    const numero = String(numeros.find((n) => n.id === b.id)?.numeroCuenta ?? "");
    Object.assign(t, {
      beneficiarioId: b.id, tipoDocumento: tipoDocumentoDe(b),
      dv: String(b.digitoVerificacion ?? ""), nombreBanco: String(b.nombre ?? ""),
      correoPagos: String(b.email ?? ""), bancoCodigo: String(b.bancoCodigo ?? ""),
      tipoCuenta: String(b.tipoCuenta ?? "").replace(/^0+/, ""),
      tieneNumero: !!numero || !!b.tieneNumero,
      numeroCuenta: verNumero ? numero : (numero ? ultimos4(numero) : ""),
    });
    if (!t.direccion) t.direccion = String(b.direccion ?? "");
    if (!t.telefono) t.telefono = String(b.telefono ?? "");
    porDoc.set(doc, t);
  }
  return [...porDoc.values()].map((t) => {
    t.tipoDocumento ||= t.documento.length >= 9 && /^[89]/.test(t.documento) ? "NIT" : "CC";
    t.correoPagos ||= t.correoCompras;
    t.dv ||= t.tipoDocumento === "NIT" && /^\d+$/.test(t.documento) ? digitoTercero("NIT", t.documento) : "0";
    t.faltantes = faltantesTercero({...t, numeroCuenta: t.tieneNumero ? "x" : ""});
    t.faltantesPago = faltantesTercero({...t, numeroCuenta: t.tieneNumero ? "x" : ""}, {paraPago: true});
    t.completo = t.faltantes.length === 0;
    t.conDatosPago = !!String(t.bancoCodigo ?? "").replace(/0/g, "") || !!t.tieneNumero;
    delete t.correoCompras;
    return t;
  }).sort((a, b) => String(a.razonSocial).localeCompare(String(b.razonSocial), "es"));
}

async function destinatariosCompras(db: FirebaseFirestore.Firestore, empresaId: string): Promise<string[]> {
  const roles = await db.collection("TBL_COMPRAS_ROLES").where("empresaId", "==", empresaId).get();
  const ids = new Set<string>();
  for (const r of roles.docs) {
    const rol = String(r.get("rol") ?? "").trim().toLowerCase();
    if (!["compras", "admin", "admin documental"].includes(rol) || r.get("activo") === false) continue;
    const id = String(r.get("cedula") || r.get("userId") || r.get("uid") || "").trim();
    if (id) ids.add(id);
  }
  return [...ids];
}

async function avisarCategoriaCompras(db: FirebaseFirestore.Firestore, empresaId: string,
  proveedorId: string, razonSocial: string, nit: string, actorId: string) {
  const destinos = await destinatariosCompras(db, empresaId);
  await Promise.all(destinos.map(async (userId) => {
    const id = `tesoreria_tercero_categoria_${proveedorId}`;
    const parent = db.collection("TBL_NOTIFICACIONES").doc(userId);
    await parent.set({updatedAt: ts()}, {merge: true});
    await parent.collection("notifications").doc(id).set({
      id, title: "Tercero nuevo: asigna su categoría",
      description: `Tesorería registró a ${razonSocial} (${nit}). Selecciona en Compras a qué categoría pertenece.`,
      type: "tesoreria_tercero_categoria", taskId: `proveedor:${proveedorId}`, module: "compras_bodega",
      empresaId, fromId: actorId, fromName: "Tesorería", proveedorId, read: false, createdAt: ts(),
    }, {merge: true});
  }));
  return destinos.length;
}

const pesos = (centavos: number) => `$ ${(centavos / 100).toLocaleString("es-CO", {
  minimumFractionDigits: centavos % 100 ? 2 : 0, maximumFractionDigits: 2,
})}`;
const html = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, (c) => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;"}[c] as string));

function proyectarPlanilla(p: Dato, firma: Dato | undefined, empresaId: string): Dato {
  const vigente = firma?.empresaId === empresaId &&
    (!firma.tesoreriaPlanillaId || firma.tesoreriaPlanillaId === p.id);
  const firmaEstado = vigente ? String(firma!.estado ?? "") : p.firmaPlanillaId ? "anulada" : "";
  const firmadoEn = vigente && firmaEstado === "firmada" ? firma!.firmadoEn?.toDate?.() : null;
  return {...p, firmaEstado, estadoVisible: estadoPlanilla(p, firmaEstado),
    fechaFirmaGerencia: firmadoEn ? hoyBogota(firmadoEn) : p.fechaFirmaGerencia ?? ""};
}

const numeroPlanillaValido = (v: unknown): v is number =>
  typeof v === "number" && Number.isSafeInteger(v) && v > 0 && v < 1e7;

// La primera versión guardaba la reserva sin fecha, número ni NIT en las líneas.
function completarBorradorHistorico(p: Dato, cuentas: Map<string, Dato>): Dato {
  if (p.estado !== "borrador") return p;
  const creada = p.createdAt?.toDate?.();
  const lineas = (Array.isArray(p.lineas) ? p.lineas : []).map((l: Dato) => {
    if (l.id && l.nit) return l;
    const c = cuentas.get(String(l.cuentaId ?? ""));
    if (c?.empresaId !== p.empresaId || c?.borradorId !== p.id || c?.estado !== "reservada" ||
      c.factura !== l.factura || c.proveedorId !== l.proveedorId || c.saldoCentavos !== l.valorCentavos ||
      typeof c.nit !== "string" || !c.nit.trim()) return l;
    return {...l, id: l.cuentaId, nit: c.nit, terceroNombre: l.terceroNombre || l.proveedorNombre || c.proveedorNombre || c.nit};
  });
  return {...p, fecha: p.fecha || (creada ? hoyBogota(creada) : ""), lineas};
}

// Aviso de pago al tercero, con el mismo detalle que el Excel que usa hoy Tesorería.
export function correoAvisoPago(input: {deudor: string; nit: string; tercero: string;
  porPagar?: boolean;
  lineas: Array<{factura: string; valorCentavos: number; brutoCentavos?: number;
    retencionesCentavos?: number; anticipoCentavos?: number; esAbono?: boolean}>}): {asunto: string; html: string; texto: string} {
  const total = sumarCentavos(input.lineas.map((l) => l.valorCentavos));
  // Con retenciones, anticipos o abonos el detalle muestra cómo se llegó al neto.
  const detalle = input.lineas.some((l) => Number(l.retencionesCentavos ?? 0) > 0 || Number(l.anticipoCentavos ?? 0) > 0);
  const abonos = input.lineas.some((l) => l.esAbono === true);
  const td = "padding:4px 8px;border-bottom:1px solid #e5e7eb";
  const documento = (l: {factura: string; esAbono?: boolean}) => `${l.factura}${l.esAbono ? " (abono)" : ""}`;
  const filas = input.lineas.map((l) => `<tr><td style="${td}">${html(input.deudor)}</td>` +
    `<td style="${td};text-align:right">${html(input.nit)}</td>` +
    `<td style="${td}">${html(input.tercero)}</td>` +
    `<td style="${td}">${html(documento(l))}</td>` +
    (detalle ? `<td style="${td};text-align:right">${pesos(Number(l.brutoCentavos ?? l.valorCentavos))}</td>` +
      `<td style="${td};text-align:right">${pesos(Number(l.retencionesCentavos ?? 0))}</td>` +
      `<td style="${td};text-align:right">${pesos(Number(l.anticipoCentavos ?? 0))}</td>` : "") +
    `<td style="${td};text-align:right">${pesos(l.valorCentavos)}</td></tr>`).join("");
  const th = (t: string, derecha = false) => `<th style="padding:6px 8px;text-align:${derecha ? "right" : "left"}">${t}</th>`;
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
  return {asunto: `${input.porPagar ? "Aviso para pago" : "Aviso de pago"} · ${input.deudor} · ${pesos(total)}`, html: cuerpo, texto: plano};
}

// El PDF y el plano se generaron con estas filas. No se acepta ninguna fila
// ni destinatario suministrado por la petición de correo.
export function lineasPagoExcel(firma: Dato): {lineas: Dato[]; filasIncompletas: number} {
  const datos = firma.datosExcel ?? {};
  const filas = Array.isArray(datos.filas_rows) && datos.filas_rows.length
    ? datos.filas_rows : datos.fila_row ? [datos.fila_row]
      : Object.keys(datos).length ? [{valor: firma.valorDetectado, extras: datos}] : [];
  const lineas: Dato[] = [];
  let filasIncompletas = 0;
  for (const row of filas) {
    const campos = new Map(Object.entries(row?.extras ?? {}).map(([k, v]) =>
      [normalizarEmpresaExcel(k).replace(/[^a-z0-9]/g, ""), String(v ?? "").trim()]));
    const extra = (...claves: string[]) => claves.map((k) => campos.get(k)).find(Boolean) ?? "";
    const nit = extra("nit", "identificacion", "documento", "cedula").replace(/[.\s]/g, "").split("-")[0];
    const valorCentavos = typeof row?.valor === "number" ? Math.round(row.valor * 100) : 0;
    if (!/^\d{5,15}$/.test(nit) || !Number.isSafeInteger(valorCentavos) || valorCentavos <= 0) {
      filasIncompletas++;
      continue;
    }
    lineas.push({nit, valorCentavos,
      terceroNombre: extra("proveedor", "beneficiario", "apellidosynombres", "nombre"),
      factura: extra("nofacturaordendecompra", "factura", "nodocumento", "referencia")});
  }
  return {lineas, filasIncompletas};
}

async function leerPagoFirma(tx: FirebaseFirestore.Transaction, db: FirebaseFirestore.Firestore,
  empresaId: string, firmaId: unknown) {
  const id = identificador(firmaId);
  const firma = (await tx.get(db.collection(PLANILLAS_FIRMA).doc(id))).data();
  exigir(firma?.empresaId === empresaId && firma.estado === "firmada", "La planilla debe estar firmada por Gerencia en esta empresa.");
  if (firma.tesoreriaPlanillaId) {
    const ref = db.collection(tablas.borradores).doc(identificador(firma.tesoreriaPlanillaId));
    const p = (await tx.get(ref)).data();
    exigir(p?.empresaId === empresaId && p.firmaPlanillaId === id && p.estado !== "anulada",
      "El PDF aún no está vinculado a una planilla vigente de Tesorería.");
    return {ref, p: proyectarPlanilla({...p, id: ref.id}, firma, empresaId),
      solicitud: {id: ref.id}, filasIncompletas: 0, excel: false};
  }
  const ref = db.collection(ENVIOS).doc(idDe("firma-excel", empresaId, id));
  const registro = (await tx.get(ref)).data();
  const {lineas, filasIncompletas} = lineasPagoExcel(firma);
  return {ref, p: {numero: firma.nombrePlanillaDetectado ?? firma.nombreArchivoOriginal ?? "",
    estadoVisible: "aprobada_pago", lineas, fechaPago: "", avisos: registro?.avisos ?? {}},
  solicitud: {firmaId: id}, filasIncompletas, excel: true};
}

interface Acceso {
  nivel: string; config: Dato; gerenciaAutorizada: boolean; empresaNombre: string; empresa: Dato;
}

async function verificarAcceso(tx: FirebaseFirestore.Transaction, db: FirebaseFirestore.Firestore,
  userId: string, empresaId: string, accion: string): Promise<Acceso> {
  const user = (await tx.get(db.collection("TBL_USUARIOS").doc(userId))).data() ?? {};
  let nivel = nivelTesoreria(user, empresaId);
  const rolId = user.empresasDetalle?.[empresaId]?.rolPlanillasId;
  if (nivel && nivel !== "desarrollador" && rolId) {
    const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(rolId)))).data();
    // Una inactivación o cambio de capacidades revoca inmediatamente,
    // aunque todavía haya personas pendientes de sincronizar en Admin.
    if (!rolConfiguradoVigente(nivel, empresaId, rol)) nivel = "";
  }
  const apps = await tx.get(db.collection("TBL_APPS").where("empresaId", "==", empresaId));
  exigir(accion === "configurar" || appTesoreriaHabilitada(apps.docs.map((s) => ({...s.data(), id: s.id})), empresaId), "Tesorería está deshabilitada en esta empresa.");
  const config = (await tx.get(db.collection(tablas.config).doc(empresaId))).data() ?? {};
  const gerenteId = user.empresasDetalle?.[empresaId]?.rolGerenciaId;
  const gerente = gerenteId ? (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenteId)))).data() : undefined;
  const gerenciaAutorizada = gerenciaPresupuestoVigente(user, empresaId, config, gerente);
  if (!permisoTesoreria(nivel, accion, config.operacionHabilitada === true, gerenciaAutorizada)) {
    throw new functions.https.HttpsError("permission-denied", "Tu nivel en Tesorería no permite esta acción en la empresa activa.");
  }
  const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
  const empresaNombre = String(empresa.nombre || empresa.razonSocial || empresa.nombreCorto || empresaId);
  return {nivel, config, gerenciaAutorizada, empresaNombre, empresa};
}

export async function operarTesoreria(raw: Dato, context: functions.https.CallableContext) {
  const userId = signedUserId(context);
  try {
    const empresaId = identificador(raw?.empresaId);
    const accion = texto(raw?.accion);
    const d: Dato = raw?.datos ?? {};
    const db = admin.firestore();
    if (accion === "resumenPdf") {
      await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, accion));
      const corte = hoyBogota();
      const detalle = await detalleResumenTesoreria(db, empresaId, corte);
      const pdf = await generarResumenTesoreriaPdf(detalle);
      return {contenido: Buffer.from(pdf).toString("base64"), nombre: `resumen_tesoreria_${empresaId}_${corte}.pdf`};
    }
    if (["subirAnexoPlanilla", "quitarAnexoPlanilla", "verAnexoPlanilla"].includes(accion)) {
      return await operarAnexosPlanilla({db, empresaId, userId, accion, datos: d,
        autorizar: (tx) => verificarAcceso(tx, db, userId, empresaId, accion)});
    }
    if (accion === "leerRut") {
      await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, accion));
      if (d.proveedorId || d.documento) {
        return await leerRutExpediente(db, empresaId, {proveedorId: d.proveedorId, documento: d.documento});
      }
      return leerRutPdf(pdfDesdeBase64(d.pdfBase64));
    }
    if (accion === "completarDesdeRut") return await completarDesdeRut(db, userId, empresaId, d);
    if (accion === "enviarAvisosPago") return await enviarAvisos(db, userId, empresaId, d);
    // El RUT adjunto se valida antes de guardar el tercero.
    const rutAdjunto = accion === "guardarTercero" && d.rutPdfBase64 ? pdfDesdeBase64(d.rutPdfBase64) : null;
    const resultado = await db.runTransaction(async (tx) => {
      const {nivel, config, gerenciaAutorizada, empresaNombre, empresa} =
        await verificarAcceso(tx, db, userId, empresaId, accion);
      const listar = async (tabla: string): Promise<Dato[]> => {
        const s = await tx.get(db.collection(tabla).where("empresaId", "==", empresaId));
        return s.docs.map((doc) => ({...doc.data(), id: doc.id}));
      };
      let carteraActualizada = false;
      const marcarCartera = () => {
        if (carteraActualizada) return;
        carteraActualizada = true;
        tx.set(db.collection(tablas.config).doc(empresaId), {cuentasActualizadasEn: ts()}, {merge: true});
      };
      const guardar = (tabla: string, id: string, datos: Dato) => {
        tx.set(db.collection(tabla).doc(id), {...datos, empresaId, actualizadoPor: userId, updatedAt: ts()}, {merge: true});
        if (tabla === tablas.cuentas) marcarCartera();
      };
      const auditar = (datos: Dato) => tx.create(db.collection(tablas.auditoria).doc(), {
        empresaId, accion, actorId: userId, ...datos, createdAt: ts(),
      });

      if (accion === "configurar") {
        exigir(typeof d.operacionHabilitada === "boolean", "Indica si se habilita la operación.");
        const empresaExcel = String(d.empresaExcel ?? "").trim();
        const gerenciaRolId = String(d.gerenciaRolId ?? config.gerenciaRolId ?? "").trim();
        const correoCuentaId = String(d.correoCuentaId ?? config.correoCuentaId ?? "").trim();
        const resumenDiarioWhatsApp = typeof d.resumenDiarioWhatsApp === "boolean"
          ? d.resumenDiarioWhatsApp : config.resumenDiarioWhatsApp === true;
        const resumenDiarioPdf = typeof d.resumenDiarioPdf === "boolean" ? d.resumenDiarioPdf : config.resumenDiarioPdf === true;
        if (gerenciaRolId) {
          const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenciaRolId)))).data();
          exigir(rol?.empresaId === empresaId && rol?.moduleId === "gerenciadashboard" &&
            rol?.type === "module_role" && rol?.enabled === true, "Selecciona un rol activo de Gerencia de esta empresa.");
        }
        if (correoCuentaId) {
          const cuenta = (await tx.get(db.collection("TBL_CORREO_CUENTAS").doc(identificador(correoCuentaId)))).data();
          exigir(cuenta?.empresaId === empresaId, "Selecciona un buzón conectado de esta empresa.");
        }
        exigir(empresaExcel.length <= 160, "El nombre de empresa en Excel es demasiado largo.");
        const nueva = {operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId,
          correoCuentaId, resumenDiarioWhatsApp, resumenDiarioPdf};
        guardar(tablas.config, empresaId, nueva);
        auditar({anterior: config, ...nueva});
        return {ok: true};
      }

      if (accion === "cargar") {
        const verNumero = ROLES_BANCARIOS.includes(nivel);
        const conceptos = await listar(tablas.conceptos);
        const bancos = await listar(tablas.bancos);
        const planillas = await listar(tablas.borradores);
        const centros = proyectarCentros(await listar(CENTROS));
        const nombresCentro = new Map(centros.map((c) => [c.id, c.nombre]));
        // Si el centro cambió de nombre en el maestro, la factura muestra el vigente.
        const cuentas = (await listar(tablas.cuentas)).map((c) => ({...c,
          centroCosto: nombresCentro.get(String(c.centroCostoId ?? "")) ?? String(c.centroCosto ?? "")})) as Dato[];
        const ultimaActualizacionCuentas = cuentas.reduce((max, c) =>
          Math.max(max, c.updatedAt?.toMillis?.() ?? 0, c.createdAt?.toMillis?.() ?? 0),
        config.cuentasActualizadasEn?.toMillis?.() ?? 0);
        const cuentasPorId = new Map(cuentas.map((c) => [c.id, c]));
        const firmaIds = [...new Set(planillas.map((p) => String(p.firmaPlanillaId ?? "")).filter(Boolean))];
        const firmas = firmaIds.length
          ? await tx.getAll(...firmaIds.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
        const porFirma = new Map(firmas.map((s) => [s.id, s.data()]));
        const salida: Dato = {
          nivel, empresaNombre,
          config: {operacionHabilitada: config.operacionHabilitada === true, empresaExcel: config.empresaExcel ?? "",
            correoConfigurado: !!config.correoCuentaId, resumenDiarioWhatsApp: config.resumenDiarioWhatsApp === true,
            resumenDiarioPdf: config.resumenDiarioPdf === true},
          puedeEditarPresupuesto: nivel === "desarrollador" || gerenciaAutorizada,
          puedeRegistrarEjecutado: permisoTesoreria(nivel, "guardarEjecutado", config.operacionHabilitada === true, gerenciaAutorizada),
          puedeOperar: permisoTesoreria(nivel, "crearPlanilla", config.operacionHabilitada === true, gerenciaAutorizada),
          puedeEliminar: nivel === "desarrollador",
          verNumeroCuenta: verNumero,
          nombresEmpresa: [empresaId, empresa.nombre, empresa.razonSocial, empresa.nombreCorto].filter(Boolean),
          conceptos, presupuesto: await listar(tablas.presupuesto), cuentas,
          cuentasActualizadasEn: ultimaActualizacionCuentas > 0 ? new Date(ultimaActualizacionCuentas).toISOString() : null,
          entradas: await listar(tablas.entradas),
          centros,
          anticipos: (await listar(tablas.anticipos)).map((a) => ({...a, disponibleCentavos: disponibleAnticipo(a)})),
          borradores: planillas.map((p) => {
            const salida = proyectarPlanilla(
              completarBorradorHistorico(p, cuentasPorId), porFirma.get(String(p.firmaPlanillaId ?? "")), empresaId);
            if (!verNumero && salida.bancoEmisor) {
              salida.bancoEmisor = {...salida.bancoEmisor, numeroCuenta: ultimos4(String(salida.bancoEmisor.numeroCuenta ?? ""))};
            }
            return salida;
          }),
          siguienteNumeroPlanilla: siguienteNumeroPlanilla(planillas),
          siguientesCodigos: {entrada: siguienteCodigoConcepto("entrada", conceptos.map((c) => c.codigo)),
            salida: siguienteCodigoConcepto("salida", conceptos.map((c) => c.codigo))},
          bancos: bancos.map((b) => ({...b, numeroCuenta: verNumero ? b.numeroCuenta ?? "" : ultimos4(String(b.numeroCuenta ?? ""))})),
          bancosEmisores: BANCOS_EMISORES, hoy: hoyBogota(),
        };
        if (nivel === "socio") return JSON.parse(JSON.stringify(proyectarSocio(salida)));
        salida.terceros = proyectarTerceros(await listar(PROVEEDORES), await listar(BENEFICIARIOS),
          verNumero ? await listar(NUMEROS) : [], verNumero);
        return JSON.parse(JSON.stringify(salida));
      }

      if (accion === "detalleAvisosFirma") {
        const {p, solicitud, filasIncompletas, excel} = await leerPagoFirma(tx, db, empresaId, d.firmaId);
        const nits = [...new Set<string>((p.lineas ?? []).map((l: Dato) => String(l.nit)))];
        const beneficiarios = nits.length
          ? await tx.getAll(...nits.map((nit) => db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))) : [];
        const correos = Object.fromEntries(nits.map((nit, i) => [nit, String(beneficiarios[i].get("email") ?? "")]));
        return JSON.parse(JSON.stringify({
          numero: p.numero ?? "", estadoVisible: p.estadoVisible, lineas: p.lineas ?? [],
          avisos: p.avisos ?? {}, solicitud, filasIncompletas, correos,
          hoy: hoyBogota(), fechaPago: p.fechaPago ?? "",
          puedeConfirmarPago: !excel && p.estadoVisible === "aprobada_pago" &&
            permisoTesoreria(nivel, "confirmarPago", config.operacionHabilitada === true, gerenciaAutorizada),
          correoConfigurado: !!config.correoCuentaId,
          puedeEnviar: permisoTesoreria(nivel, "enviarAvisosPago", config.operacionHabilitada === true, gerenciaAutorizada),
        }));
      }

      if (accion === "guardarBanco") {
        const codigo = texto(d.codigo, 30).toUpperCase();
        const codigoSuperfinanciera = String(d.codigoSuperfinanciera ?? "").trim();
        exigir(/^\d{1,4}$/.test(codigoSuperfinanciera) && Number(codigoSuperfinanciera) > 0,
          "El código de Superfinanciera debe tener entre 1 y 4 dígitos.");
        const nombreBanco = texto(d.nombreBanco, 100);
        const nombreInterno = texto(d.nombreInterno, 100);
        const tipoCuenta = String(d.tipoCuenta ?? "");
        exigir(Object.prototype.hasOwnProperty.call(TIPOS_CUENTA, tipoCuenta), "Selecciona el tipo de cuenta.");
        const numeroCuenta = String(d.numeroCuenta ?? "").trim();
        exigir(/^\d{1,34}$/.test(numeroCuenta), "El número de cuenta debe tener entre 1 y 34 dígitos.");
        const bancos = await listar(tablas.bancos);
        const ref = d.id ? db.collection(tablas.bancos).doc(identificador(d.id)) : db.collection(tablas.bancos).doc();
        const anterior = bancos.find((b) => b.id === ref.id);
        exigir(!d.id || anterior, "El banco no existe en esta empresa.");
        exigir(!bancos.some((b) => b.id !== ref.id && String(b.codigo).toUpperCase() === codigo),
          "El código interno ya está registrado en otro banco de esta empresa.");
        const datos = {codigo, codigoSuperfinanciera: codigoSuperfinanciera.padStart(4, "0"), nombreBanco,
          nombreInterno, tipoCuenta, numeroCuenta, activo: d.activo !== false};
        guardar(tablas.bancos, ref.id, {...datos, ...(!anterior ? {createdAt: ts(), creadoPor: userId} : {})});
        auditar({documentoId: ref.id, codigo, nombreBanco, nombreInterno, activo: datos.activo});
        return {id: ref.id};
      }

      if (accion === "guardarTercero") {
        const tipoDocumento = String(d.tipoDocumento ?? "").toUpperCase();
        exigir((TIPOS_DOCUMENTO as readonly string[]).includes(tipoDocumento), "Selecciona el tipo de documento.");
        const documento = documentoTercero(d.documento, tipoDocumento);
        const dv = digitoTercero(tipoDocumento, documento);
        exigir(d.dv === undefined || d.dv === null || String(d.dv) === "" || String(d.dv) === dv,
          `El dígito de verificación del NIT ${documento} es ${dv}. Revisa el documento antes de guardar.`);
        const razonSocial = texto(d.razonSocial, 160).toLocaleUpperCase("es-CO");
        const direccion = texto(d.direccion, 160);
        const telefono = String(d.telefono ?? "").replace(/\D/g, "");
        exigir(telefono.length >= 7 && telefono.length <= 15, "Escribe un teléfono de 7 a 15 dígitos.");
        const correoPagos = String(d.correoPagos ?? "").trim().toLowerCase();
        exigir(correoValido(correoPagos), "Escribe el correo de pagos (el mismo del RUT).");
        const bancoCodigo = codigoBanco(d.bancoCodigo);
        const tipoCuenta = String(d.tipoCuenta ?? "").replace(/^0+/, "");
        exigir(!!TIPOS_CUENTA[tipoCuenta], "Selecciona el tipo de cuenta.");
        const numeroCuenta = String(d.numeroCuenta ?? "").replace(/\s/g, "");
        exigir(/^\d{4,20}$/.test(numeroCuenta), "El número de cuenta debe tener de 4 a 20 dígitos, sin guiones.");
        const ciudad = opcional(d.ciudad, 80);
        const contacto = opcional(d.contacto, 120);

        const benefId = `${empresaId}_${documento}`;
        const benefRef = db.collection(BENEFICIARIOS).doc(benefId);
        const numRef = db.collection(NUMEROS).doc(benefId);
        const [benef, num] = await Promise.all([tx.get(benefRef), tx.get(numRef)]);
        const proveedores = (await listar(PROVEEDORES)).filter((p) => String(p.nit ?? "").trim() === documento);
        exigir(proveedores.length <= 1, "El documento está duplicado en Compras; consolídalo antes de editar el tercero.");
        let proveedorId = proveedores[0]?.id ?? "";
        const nuevo = !proveedorId;
        if (nuevo) {
          const ref = db.collection(PROVEEDORES).doc();
          proveedorId = ref.id;
          // Identidad completa desde Tesorería; la categoría la define Compras.
          tx.create(ref, {empresaId, nit: documento, razonSocial, direccion, telefono, email: correoPagos,
            departamentoCod: "", departamento: "", ciudadCod: "", ciudad, contacto,
            esLocal: false, esPequenoProductor: false, categorias: [], documentos: {},
            activo: true, estado: "activo", origen: "tesoreria", pendienteCategoria: true,
            creadoPor: userId, createdAt: ts(), updatedAt: ts()});
        } else {
          // Compras es dueña de la identidad: Tesorería solo completa lo vacío.
          const p = proveedores[0];
          const completar: Dato = {};
          if (!String(p.direccion ?? "").trim()) completar.direccion = direccion;
          if (!String(p.telefono ?? "").trim()) completar.telefono = telefono;
          if (!String(p.email ?? "").trim()) completar.email = correoPagos;
          if (!String(p.ciudad ?? "").trim() && ciudad) completar.ciudad = ciudad;
          if (Object.keys(completar).length) {
            tx.set(db.collection(PROVEEDORES).doc(proveedorId), {...completar, updatedAt: ts()}, {merge: true});
          }
        }
        const anterior = benef.data() ?? {};
        tx.set(benefRef, {cedula: documento, empresaId, nombre: nombreBancario(razonSocial), bancoCodigo,
          tipoId: tipoIdBanco(tipoDocumento), tipoDocumento, digitoVerificacion: dv,
          formaPago: String(anterior.formaPago ?? "1"), tipoCuenta, codigoOficina: String(anterior.codigoOficina ?? "0"),
          email: correoPagos, direccion, telefono, proveedorId, tieneNumero: true,
          actualizadoPor: userId, updatedAt: ts()}, {merge: true});
        const numeroAnterior = String(num.data()?.numeroCuenta ?? "");
        if (numeroAnterior !== numeroCuenta) {
          tx.set(numRef, {cedula: documento, empresaId, numeroCuenta, numeroActualizadoPor: userId,
            numeroActualizadoEn: ts()}, {merge: true});
        }
        auditar({documentoId: benefId, documento, tipoDocumento, dv, proveedorId, nuevoEnCompras: nuevo,
          bancoCodigo, tipoCuenta, cuenta: ultimos4(numeroCuenta),
          cuentaCambio: numeroAnterior !== numeroCuenta, cuentaAnterior: numeroAnterior ? ultimos4(numeroAnterior) : ""});
        return {id: documento, proveedorId, nuevo, dv, razonSocial};
      }

      if (accion === "guardarConcepto") {
        const conceptos = await listar(tablas.conceptos);
        const nombre = nombreConcepto(d.nombre);
        const activo = d.activo !== false;
        if (d.id) {
          const actual = conceptos.find((c) => c.id === d.id);
          exigir(actual, "El concepto no existe en esta empresa.");
          exigir(!conceptos.some((c) => c.id !== actual.id && c.tipo === actual.tipo && c.activo !== false &&
            nombreConcepto(c.nombre) === nombre), "Ya existe un concepto activo con ese nombre.");
          guardar(tablas.conceptos, actual.id, {nombre, activo});
          auditar({documentoId: actual.id, anterior: actual, codigo: actual.codigo, nombre, activo});
          return {id: actual.id, codigo: actual.codigo};
        }
        exigir(["entrada", "salida"].includes(d.tipo), "Selecciona si el concepto es de entrada o de salida.");
        exigir(!conceptos.some((c) => c.tipo === d.tipo && c.activo !== false && nombreConcepto(c.nombre) === nombre),
          "Ya existe un concepto activo con ese nombre.");
        // El consecutivo se asigna al guardar: lo que no se guarda no lo consume.
        const codigo = siguienteCodigoConcepto(d.tipo, conceptos.map((c) => c.codigo));
        const id = db.collection(tablas.conceptos).doc().id;
        tx.create(db.collection(tablas.conceptos).doc(id), {codigo, nombre, tipo: d.tipo, activo: true,
          consecutivo: Number(codigo.slice(1)), empresaId, actualizadoPor: userId, createdAt: ts(), updatedAt: ts()});
        auditar({documentoId: id, codigo, nombre, tipo: d.tipo});
        return {id, codigo};
      }

      if (accion === "guardarPresupuesto" || accion === "guardarEjecutado") {
        const conceptoId = identificador(d.conceptoId);
        const concepto = (await tx.get(db.collection(tablas.conceptos).doc(conceptoId))).data();
        exigir(concepto?.empresaId === empresaId && concepto.activo !== false, "Selecciona un concepto activo de esta empresa.");
        const periodo = periodoTesoreria(d.periodo);
        const campo = accion === "guardarPresupuesto" ? "valorCentavos" : "ejecutadoCentavos";
        const valor = centavosTesoreria(d.valorCentavos, true);
        const motivo = opcional(d.motivo, 1000) || "Edición en la tabla de presupuesto";
        const id = idDe(empresaId, conceptoId, periodo);
        const anterior = (await tx.get(db.collection(tablas.presupuesto).doc(id))).data();
        exigir((anterior?.revision ?? 0) === d.revision, "Otra persona cambió este valor. Recarga antes de editar.");
        guardar(tablas.presupuesto, id, {conceptoId, periodo, [campo]: valor,
          revision: (anterior?.revision ?? 0) + 1, motivo});
        auditar({documentoId: id, conceptoId, periodo, campo, anteriorCentavos: anterior?.[campo] ?? null,
          valorCentavos: valor, motivo, revision: (anterior?.revision ?? 0) + 1});
        return {id, revision: (anterior?.revision ?? 0) + 1};
      }

      if (accion === "registrarEntrada") {
        const conceptoId = identificador(d.conceptoId);
        const dia = fecha(d.fecha);
        exigir(dia <= hoyBogota(), "La fecha de la entrada no puede ser futura.");
        const valorCentavos = centavosTesoreria(d.valorCentavos);
        const referencia = opcional(d.referencia, 120);
        const observacion = opcional(d.observacion, 500);
        const numeroRecibo = opcional(d.numeroRecibo, 50);
        const id = idDe(empresaId, userId, identificador(d.solicitudId));
        const ref = db.collection(tablas.entradas).doc(id);
        const anterior = (await tx.get(ref)).data();
        if (anterior) {
          exigir(anterior.conceptoId === conceptoId && anterior.fecha === dia &&
            anterior.valorCentavos === valorCentavos && anterior.referencia === referencia &&
            anterior.observacion === observacion && (anterior.numeroRecibo ?? "") === numeroRecibo,
          "La solicitud ya se guardó con otros datos. Actualiza la lista.");
          return {id};
        }
        const concepto = (await tx.get(db.collection(tablas.conceptos).doc(conceptoId))).data();
        exigir(concepto?.empresaId === empresaId && concepto.tipo === "entrada" && concepto.activo !== false,
          "Selecciona un concepto de entrada activo de esta empresa.");
        const entrada = {conceptoId, fecha: dia, valorCentavos, referencia, observacion, numeroRecibo};
        guardar(tablas.entradas, id, {...entrada, createdAt: ts(), registradoPor: userId});
        auditar({documentoId: id, ...entrada});
        return {id};
      }

      if (accion === "importarCuentas") {
        exigir(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 facturas por lote.");
        const proveedores = await listar(PROVEEDORES);
        const conceptos = await listar(tablas.conceptos);
        const centros = proyectarCentros(await listar(CENTROS));
        const nombresEmpresa = [empresaId, config.empresaExcel, empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
          .filter(Boolean).map(normalizarEmpresaExcel);
        const documentos = new Map<string, Dato>();
        for (const f of d.filas) {
          exigir(nombresEmpresa.includes(normalizarEmpresaExcel(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
          const nit = documentoTercero(f.nit);
          const candidatos = proveedores.filter((p) => String(p.nit).trim() === nit);
          exigir(candidatos.length <= 1, `Tercero duplicado en Compras: ${nit}.`);
          const proveedor = candidatos[0];
          const nombre = String(proveedor?.razonSocial ?? f.tercero ?? "").trim();
          exigir(nombre.length > 0, `Falta el nombre del tercero ${nit}.`);
          // El concepto ya no viene del Excel: se elige al preparar la planilla.
          const conceptoId = String(f.conceptoId ?? "");
          if (conceptoId) {
            exigir(conceptos.some((c) => c.id === conceptoId && c.tipo === "salida" && c.activo !== false), "Concepto de salida inválido.");
          }
          const factura = claveFactura(f.factura);
          const id = idDe(empresaId, nit, factura);
          exigir(!documentos.has(id), `Factura duplicada en el lote: ${factura}.`);
          const saldo = centavosTesoreria(f.saldoCentavos);
          const centro = f.centroCostoId
            ? centros.find((c) => c.id === f.centroCostoId && c.activo) : resolverCentro(f.centroCosto, centros);
          exigir(!f.centroCostoId || centro, "Selecciona un centro de costo activo de esta empresa.");
          documentos.set(id, {proveedorId: proveedor?.id ?? "", proveedorNombre: nombre.slice(0, 160),
            nit, factura, deudor: String(f.empresaOrigen ?? "").trim().slice(0, 160) || empresaNombre,
            fechaFactura: f.fechaFactura ? fecha(f.fechaFactura) : "", vencimiento: fecha(f.vencimiento),
            valorFacturaCentavos: f.valorFacturaCentavos ? centavosTesoreria(f.valorFacturaCentavos) : saldo,
            saldoCentavos: saldo, conceptoId, centroCostoId: centro?.id ?? "",
            centroCosto: centro?.nombre ?? opcional(f.centroCosto),
            observacion: opcional(f.observacion, 500),
            estado: "pendiente", borradorId: "", origen: d.origen === "excel" ? "excel" : "manual"});
        }
        const existentes = await tx.getAll(...[...documentos.keys()].map((id) => db.collection(tablas.cuentas).doc(id)));
        let creadas = 0;
        for (const [index, [id, datos]] of [...documentos.entries()].entries()) {
          if (existentes[index].exists) continue; // Nunca cambia saldos ni reservas históricas.
          guardar(tablas.cuentas, id, {...datos, createdAt: ts()}); creadas++;
        }
        auditar({creadas, omitidas: documentos.size - creadas, origen: d.origen === "excel" ? "excel" : "manual"});
        return {creadas, omitidas: documentos.size - creadas};
      }

      // Clasifica facturas ya registradas; no cambia saldos, reservas ni estados.
      if (accion === "asignarCentroCosto") {
        const ids = Array.isArray(d.ids) ? [...new Set<string>(d.ids.map(identificador))] : [];
        exigir(ids.length > 0 && ids.length <= 150, "Selecciona entre 1 y 150 facturas.");
        const centroCostoId = String(d.centroCostoId ?? "");
        const centro = centroCostoId
          ? proyectarCentros(await listar(CENTROS)).find((c) => c.id === centroCostoId && c.activo) : undefined;
        exigir(!centroCostoId || centro, "Selecciona un centro de costo activo de esta empresa.");
        const cuentas = await tx.getAll(...ids.map((id) => db.collection(tablas.cuentas).doc(id)));
        exigir(cuentas.every((c) => c.data()?.empresaId === empresaId), "Hay facturas que no existen en esta empresa.");
        const centroCosto = centro?.nombre ?? "";
        for (const c of cuentas) guardar(tablas.cuentas, c.id, {centroCostoId, centroCosto});
        auditar({cuentas: cuentas.map((c) => ({id: c.id, anterior: String(c.get("centroCosto") ?? "")})),
          centroCostoId, centroCosto});
        return {actualizadas: cuentas.length, centroCosto};
      }

      // ── Planillas ──────────────────────────────────────────────────────────
      const leerPlanilla = async (id: unknown) => {
        const ref = db.collection(tablas.borradores).doc(identificador(id));
        const p = (await tx.get(ref)).data();
        exigir(p?.empresaId === empresaId, "La planilla no existe en esta empresa.");
        let firma: Dato | undefined;
        let firmaRef: FirebaseFirestore.DocumentReference | null = null;
        if (p.firmaPlanillaId) {
          firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(p.firmaPlanillaId));
          firma = (await tx.get(firmaRef)).data();
        }
        const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const idsHistoricos = [...new Set<string>(lineas.filter((l) => l.cuentaId && (!l.id || !l.nit))
          .map((l) => String(l.cuentaId)))];
        const cuentas = p.estado === "borrador" && idsHistoricos.length
          ? await tx.getAll(...idsHistoricos.map((i) => db.collection(tablas.cuentas).doc(identificador(i)))) : [];
        const cuentasPorId = new Map(cuentas.map((c) => [c.id, c.data() ?? {}]));
        const completa = completarBorradorHistorico({...p, id: ref.id}, cuentasPorId);
        const proyectada = proyectarPlanilla(completa, firma, empresaId);
        return {ref, p: proyectada, firmaEstado: proyectada.firmaEstado, firmaRef, estado: proyectada.estadoVisible,
          datosHistoricos: !numeroPlanillaValido(p.numero) || !p.fecha || idsHistoricos.length > 0};
      };
      const numeroDelBorrador = async (p: Dato) => {
        const numero = numeroPlanillaValido(p.numero) ? p.numero : siguienteNumeroPlanilla(await listar(tablas.borradores));
        exigir(numeroPlanillaValido(numero), "No hay un número de planilla válido para asignar.");
        return numero;
      };
      const anularFirma = (firmaRef: FirebaseFirestore.DocumentReference | null, firmaEstado: string, motivo: string, planilla: Dato) => {
        if (!firmaRef || ["anulada", "rechazada", ""].includes(firmaEstado)) return;
        exigir(firmaEstado !== "firmada", "La planilla ya está aprobada para pago: no se puede anular ni devolver.");
        tx.update(firmaRef, {estado: "anulada", anuladaPor: userId, anuladaEn: ts(), motivoAnulacion: motivo, updatedAt: ts()});
        tx.create(db.collection("TBL_PP_FLUJO").doc(), {planillaId: firmaRef.id, loteId: String(planilla.firmaLoteId ?? ""),
          empresaId, accion: "anulado", realizadoPor: userId, nombreActor: "Tesorería", observacion: motivo,
          realizadoEn: ts(), metadatos: {origen: "tesoreria", tesoreriaPlanillaId: planilla.id}});
      };
      const antRef = (id: string) => db.collection(tablas.anticipos).doc(identificador(id));
      // Cruces de anticipo de un conjunto de líneas: anticipoId → centavos.
      const anticiposDeLineas = (lineas: Dato[]) => {
        const m = new Map<string, number>();
        for (const l of lineas) {
          for (const a of Array.isArray(l.anticipos) ? l.anticipos : []) {
            m.set(String(a.id), (m.get(String(a.id)) ?? 0) + Number(a.valorCentavos ?? 0));
          }
        }
        return m;
      };
      const leerAnticipos = async (ids: string[]) => ids.length
        ? (await tx.getAll(...ids.map(antRef))).filter((x) => x.exists && x.data()?.empresaId === empresaId) : [];
      const validarDatosPago = async (lineas: Dato[]) => {
        const nits = [...new Set<string>(lineas.map((l) => l.nit))];
        if (!nits.length) return [];
        const refs = nits.map((n) => db.collection(BENEFICIARIOS).doc(`${empresaId}_${n}`));
        const nrefs = nits.map((n) => db.collection(NUMEROS).doc(`${empresaId}_${n}`));
        const [beneficiarios, numeros] = await Promise.all([tx.getAll(...refs), tx.getAll(...nrefs)]);
        return nits.map((nit, i) => {
          const benef = beneficiarios[i].data();
          const numero = numeros[i].data();
          const b = benef?.empresaId === empresaId ? benef : undefined;
          const susLineas = lineas.filter((l) => l.nit === nit);
          const falta = faltantesTercero({documento: nit, razonSocial: b?.nombre, correoPagos: b?.email,
            bancoCodigo: b?.bancoCodigo, tipoCuenta: b?.tipoCuenta,
            numeroCuenta: numero?.empresaId === empresaId ? numero?.numeroCuenta : undefined}, {paraPago: true});
          const nombre = b?.nombre || susLineas[0]?.terceroNombre || nit;
          exigir(!falta.length, `Completa en Terceros → Todos los datos de pago de ${nombre}: ${falta.join(", ")}.`);
          for (const l of susLineas) l.terceroNombre ||= String(b?.nombre ?? nit);
          return {documento: nit, razonSocial: String(b!.nombre), bancoCodigo: String(b!.bancoCodigo),
            tipoCuenta: String(b!.tipoCuenta).replace(/^0+/, ""), numeroCuenta: String(numero!.numeroCuenta),
            tipoDocumento: tipoDocumentoDe(b!), dv: String(b!.digitoVerificacion ?? "")};
        });
      };
      // Lee y valida las líneas nuevas: facturas de cartera o pagos manuales.
      // Cada línea liquida su abono, retenciones y anticipo cruzado (neto > 0).
      const prepararLineas = async (entrada: unknown, planillaId: string, actuales: Dato[] = []) => {
        exigir(Array.isArray(entrada), "Agrega al menos una línea.");
        const lineas = entrada as Dato[];
        const conceptos = await listar(tablas.conceptos);
        const anticipos = lineas.some((l) => Number(l.anticipoCentavos ?? 0) > 0) ? await listar(tablas.anticipos) : [];
        const reservas = new Map<string, number>();
        const cuentaIds = lineas.map((l) => String(l.cuentaId ?? "")).filter(Boolean);
        exigir(new Set(cuentaIds).size === cuentaIds.length, "Hay facturas repetidas en la planilla.");
        const cuentas = cuentaIds.length
          ? await tx.getAll(...cuentaIds.map((id) => db.collection(tablas.cuentas).doc(identificador(id)))) : [];
        const nuevas: Dato[] = [];
        for (const l of lineas) {
          const concepto = conceptos.find((c) => c.id === l.conceptoId && c.tipo === "salida" && c.activo !== false);
          let linea: Dato;
          if (l.cuentaId) {
            const snap = cuentas.find((s) => s.id === l.cuentaId);
            const c = snap?.data();
            exigir(c?.empresaId === empresaId && c.estado === "pendiente" && !c.borradorId,
              "Hay facturas ya incluidas en otra planilla, pagadas o inexistentes. Recarga la cartera.");
            exigir(!actuales.some((a) => a.cuentaId === l.cuentaId), "La factura ya está en esta planilla.");
            const conceptoFinal = concepto ?? conceptos.find((x) => x.id === c.conceptoId && x.tipo === "salida" && x.activo !== false);
            exigir(conceptoFinal, `Asigna un concepto de salida a la factura ${c.factura}.`);
            const saldo = centavosTesoreria(c.saldoCentavos);
            const liq = liquidarLinea({bruto: l.aplicadoCentavos ?? saldo, saldo, retenciones: l.retenciones,
              anticipo: l.anticipoCentavos});
            linea = {id: snap!.id, cuentaId: snap!.id, nit: c.nit, terceroNombre: c.proveedorNombre, proveedorId: c.proveedorId ?? "",
              factura: c.factura, conceptoId: conceptoFinal.id, saldoCentavos: saldo, ...liq};
          } else {
            exigir(concepto, "Asigna un concepto de salida activo a cada línea.");
            const nit = documentoTercero(l.nit, String(l.tipoDocumento ?? "NIT"));
            const esAnticipo = l.esAnticipo === true;
            exigir(!esAnticipo || !Number(l.anticipoCentavos ?? 0), "Un anticipo no se paga cruzando otro anticipo.");
            const liq = liquidarLinea({bruto: l.brutoCentavos ?? l.valorCentavos, retenciones: l.retenciones,
              anticipo: l.anticipoCentavos});
            linea = {id: idDe(String(Date.now()), nit, String(nuevas.length), String(Math.random())), cuentaId: "", nit,
              terceroNombre: "", proveedorId: "", factura: opcional(l.factura, 100).toUpperCase() || (esAnticipo ? "ANTICIPO" : "PAGO DIRECTO"),
              conceptoId: concepto.id, esAnticipo, ...liq};
          }
          linea.anticipos = linea.anticipoCentavos > 0
            ? asignarAnticipos(anticipos, linea.nit, linea.anticipoCentavos, reservas) : [];
          nuevas.push(linea);
        }
        await validarDatosPago(nuevas);
        return {lineas: nuevas, cuentas: cuentas.filter((s) => cuentaIds.includes(s.id)), reservas};
      };
      const reservarAnticipos = (planillaId: string, reservas: Map<string, number>) => {
        for (const [id, v] of reservas) {
          tx.update(antRef(id), {[`reservas.${planillaId}`]: admin.firestore.FieldValue.increment(v), updatedAt: ts()});
        }
      };

      const bancoEmisor = async (actual?: Dato) => {
        if (d.bancoId) {
          const id = identificador(d.bancoId);
          if (actual?.bancoId === id && actual.bancoEmisor) {
            return {bancoId: id, banco: actual.banco, bancoEmisor: actual.bancoEmisor};
          }
          const b = (await tx.get(db.collection(tablas.bancos).doc(id))).data();
          exigir(b?.empresaId === empresaId && b.activo !== false && b.tipoCuenta && b.numeroCuenta,
            "Selecciona un banco emisor activo y con cuenta de esta empresa.");
          return {bancoId: id, banco: String(b.nombreInterno),
            bancoEmisor: {codigo: b.codigo, codigoSuperfinanciera: b.codigoSuperfinanciera,
              nombreBanco: b.nombreBanco, nombreInterno: b.nombreInterno,
              tipoCuenta: b.tipoCuenta, numeroCuenta: b.numeroCuenta}};
        }
        if (actual && (d.banco === undefined || d.banco === actual.banco)) {
          return {banco: actual.banco, ...(actual.bancoId ? {bancoId: actual.bancoId, bancoEmisor: actual.bancoEmisor} : {})};
        }
        exigir(BANCOS_EMISORES.includes(d.banco), "Selecciona el banco emisor.");
        return {banco: d.banco, bancoId: "", bancoEmisor: null};
      };

      if (accion === "crearPlanilla" || accion === "crearBorrador") {
        const entrada = accion === "crearBorrador"
          ? (Array.isArray(d.cuentaIds) ? d.cuentaIds.map((id: string) => ({cuentaId: id})) : null)
          : d.lineas;
        exigir(Array.isArray(entrada) && entrada.length > 0 && entrada.length <= 100, "Agrega entre 1 y 100 líneas a la planilla.");
        const nombre = texto(d.nombre);
        const emisor = await bancoEmisor();
        const fechaPlanilla = d.fecha ? fecha(d.fecha) : hoyBogota();
        const todas = await listar(tablas.borradores);
        const numero = d.numero === undefined || d.numero === null || d.numero === ""
          ? siguienteNumeroPlanilla(todas) : Number(d.numero);
        exigir(numeroPlanillaValido(numero), "Número de planilla inválido.");
        exigir(!todas.some((p) => p.numero === numero && p.estado !== "anulada"),
          `La planilla N.º ${numero} ya existe. Usa la sugerida (${siguienteNumeroPlanilla(todas)}) o agrega las facturas a esa planilla.`);
        const ref = db.collection(tablas.borradores).doc();
        const {lineas, cuentas, reservas} = await prepararLineas(entrada, ref.id);
        const totalCentavos = sumarCentavos(lineas.map((l) => l.valorCentavos));
        guardar(tablas.borradores, ref.id, {numero, nombre, ...emisor, fecha: fechaPlanilla,
          periodo: fechaPlanilla.slice(0, 7), estado: "borrador", lineas, totalCentavos,
          cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean), firmaPlanillaId: "", avisos: {},
          creadoPor: userId, createdAt: ts()});
        for (const s of cuentas) guardar(tablas.cuentas, s.id, {estado: "reservada", borradorId: ref.id});
        reservarAnticipos(ref.id, reservas);
        auditar({documentoId: ref.id, numero, totalCentavos, lineas: lineas.length});
        return {id: ref.id, numero};
      }

      if (accion === "editarPlanilla") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        exigir(estado === "borrador", "Solo se edita una planilla en borrador. Devuélvela a borrador si ya está en firma.");
        const numero = await numeroDelBorrador(p);
        const actuales: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const liberar = new Set<string>(Array.isArray(d.liberar) ? d.liberar.map(String) : []);
        const agregar = Array.isArray(d.agregar) && d.agregar.length
          ? await prepararLineas(d.agregar, ref.id, actuales) : {lineas: [], cuentas: [], reservas: new Map<string, number>()};
        const quedan = actuales.filter((l) => !liberar.has(String(l.id)));
        const lineas = [...quedan, ...agregar.lineas];
        exigir(lineas.length > 0 && lineas.length <= 100, "La planilla debe quedar con 1 a 100 líneas. Para quitarlas todas, anúlala.");
        const sueltas = actuales.filter((l) => liberar.has(String(l.id)));
        const liberadas = sueltas.filter((l) => l.cuentaId);
        const refsLiberadas = liberadas.map((l) => db.collection(tablas.cuentas).doc(identificador(l.cuentaId)));
        const reservasLiberadas = refsLiberadas.length ? await tx.getAll(...refsLiberadas) : [];
        exigir(reservasLiberadas.every((s) => s.data()?.empresaId === empresaId && s.data()?.borradorId === ref.id &&
          s.data()?.estado === "reservada"), "La reserva de una factura cambió. Actualiza antes de quitarla.");
        const anticiposSueltos = anticiposDeLineas(sueltas);
        const vivos = new Set((await leerAnticipos([...anticiposSueltos.keys()])).map((x) => x.id));
        const nombre = d.nombre ? texto(d.nombre) : p.nombre;
        const emisor = await bancoEmisor(p);
        const totalCentavos = sumarCentavos(lineas.map((l) => l.valorCentavos));
        tx.set(ref, {numero, ...(p.fecha ? {fecha: p.fecha} : {}), nombre, ...emisor, lineas, totalCentavos,
          cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean),
          actualizadoPor: userId, updatedAt: ts()}, {merge: true});
        for (const s of agregar.cuentas) guardar(tablas.cuentas, s.id, {estado: "reservada", borradorId: ref.id});
        for (const l of liberadas) guardar(tablas.cuentas, l.cuentaId, {estado: "pendiente", borradorId: ""});
        reservarAnticipos(ref.id, agregar.reservas);
        for (const [id, v] of anticiposSueltos) {
          if (vivos.has(id)) tx.update(antRef(id), {[`reservas.${ref.id}`]: admin.firestore.FieldValue.increment(-v), updatedAt: ts()});
        }
        auditar({documentoId: ref.id, numero, agregadas: agregar.lineas.length, liberadas: liberar.size, totalCentavos});
        return {id: ref.id, numero, totalCentavos};
      }

      if (accion === "prepararFirma") {
        const {ref, p, estado, datosHistoricos} = await leerPlanilla(d.id);
        exigir(estado === "borrador", "Solo se prepara el PDF de una planilla en borrador. Actualiza la bandeja.");
        const numero = await numeroDelBorrador(p);
        exigir(p.fecha, "El borrador no tiene fecha de creación verificable. Solicita revisar su historial antes de enviarlo a firma.");
        const dia = fecha(p.fecha);
        const lineas: Dato[] = p.lineas;
        exigir(Array.isArray(lineas) && lineas.length && lineas.every((l) => l.id && l.nit),
          "Hay facturas históricas cuya reserva o tercero ya no coincide. Revisa las líneas antes de generar el PDF.");
        const terceros = await validarDatosPago(lineas);
        if (datosHistoricos) {
          guardar(tablas.borradores, ref.id, {numero, fecha: dia, lineas});
          auditar({documentoId: ref.id, numero, fecha: dia, lineas: lineas.length});
        }
        return {planilla: {id: ref.id, numero, fecha: dia, nombre: p.nombre, banco: p.banco, lineas}, terceros};
      }

      if (accion === "anularPlanilla" || accion === "anularBorrador") {
        const {ref, p, estado, firmaRef, firmaEstado} = await leerPlanilla(d.id);
        exigir(planillaAnulable(estado), estado === "anulada" ? "La planilla ya está anulada."
          : "Una planilla aprobada para pago o pagada no se puede anular.");
        const motivo = opcional(d.motivo, 500) || "Anulada desde Tesorería";
        const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(tablas.cuentas).doc(String(l.cuentaId)));
        const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
        const anticipos = await leerAnticipos([...anticiposDeLineas(lineas).keys()]);
        anularFirma(firmaRef, firmaEstado, motivo, p);
        for (const c of cuentas) {
          if (c.data()?.borradorId === ref.id) guardar(tablas.cuentas, c.id, {estado: "pendiente", borradorId: ""});
        }
        for (const a of anticipos) {
          tx.update(a.ref, {[`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(), updatedAt: ts()});
        }
        tx.set(ref, {estado: "anulada", motivoAnulacion: motivo, anuladaPor: userId, anuladaEn: ts(), updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero ?? null, motivo});
        return {id: ref.id};
      }

      if (accion === "devolverBorrador") {
        const {ref, p, estado, firmaRef, firmaEstado} = await leerPlanilla(d.id);
        exigir(["en_firma", "rechazada"].includes(estado), "Solo una planilla en firma o rechazada vuelve a borrador.");
        const motivo = opcional(d.motivo, 500) || "Devuelta a borrador para corregir";
        anularFirma(firmaRef, firmaEstado, motivo, p);
        tx.set(ref, {estado: "borrador", firmaPlanillaId: "", firmaAnteriores: admin.firestore.FieldValue.arrayUnion(String(p.firmaPlanillaId ?? "")),
          updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero ?? null, motivo});
        return {id: ref.id};
      }

      if (accion === "vincularFirma") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        const firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(d.planillaFirmaId));
        if (p.firmaPlanillaId === firmaRef.id && ["en_firma", "aprobada_pago", "pagada"].includes(estado)) {
          return {id: ref.id};
        }
        exigir(estado === "borrador", "La planilla ya está en firma o cerrada.");
        exigir(numeroPlanillaValido(p.numero) && p.fecha, "Actualiza la aplicación y prepara el borrador antes de vincular el PDF.");
        const f = (await tx.get(firmaRef)).data();
        exigir(f?.empresaId === empresaId && f.tesoreriaPlanillaId === ref.id && f.estado !== "anulada",
          "El PDF de firma no corresponde a esta planilla.");
        exigir(f.nombrePlanillaDetectado === String(p.numero), "El número del PDF no coincide con la planilla. Genera un documento actualizado.");
        exigir(Array.isArray(p.lineas) && p.lineas.length && p.lineas.every((l: Dato) => l.nit && l.id),
          "Prepara las facturas y sus terceros antes de vincular el PDF.");
        const datosPago = new Map((await validarDatosPago(p.lineas)).map((t) => [t.documento, t]));
        const filasExcel = f.datosExcel?.filas_rows;
        exigir(Array.isArray(filasExcel) && filasExcel.length === p.lineas.length &&
          p.lineas.every((l: Dato, i: number) => {
            const fila = filasExcel[i];
            const tercero = datosPago.get(l.nit);
            return fila?.extras?.nit === l.nit &&
              fila.extras.no_factura_orden_de_compra === `${l.factura ?? ""}${l.esAbono === true ? " (ABONO)" : ""}` &&
              fila.extras.no_cuenta === tercero?.numeroCuenta && fila.extras.codigo_banco === tercero?.bancoCodigo &&
              Math.round(fila.valor * 100) === l.valorCentavos;
          }), "Las facturas o los datos de pago cambiaron mientras se generaba el PDF. Actualiza y genera un documento nuevo.");
        tx.set(ref, {estado: "en_firma", firmaPlanillaId: firmaRef.id, firmaLoteId: String(f.loteId ?? ""),
          enviadaFirmaPor: userId, enviadaFirmaEn: ts(), updatedAt: ts()}, {merge: true});
        tx.update(firmaRef, {anexosTesoreria: Array.isArray(p.anexos) ? p.anexos : []});
        auditar({documentoId: ref.id, numero: p.numero, planillaFirmaId: firmaRef.id});
        return {id: ref.id};
      }

      if (accion === "confirmarPago") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        if (estado === "pagada") {
          exigir(!d.fechaPago || fecha(d.fechaPago) === p.fechaPago, "El pago ya se confirmó con otra fecha.");
          return {id: ref.id, yaConfirmado: true};
        }
        exigir(estado === "aprobada_pago", "Solo se confirma el pago de una planilla aprobada para pago (firmada).");
        const fechaPago = d.fechaPago ? fecha(d.fechaPago) : hoyBogota();
        exigir(fechaPago <= hoyBogota(), "La fecha de pago no puede ser futura.");
        const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(tablas.cuentas).doc(String(l.cuentaId)));
        const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
        const cruces = anticiposDeLineas(lineas);
        const anticipos = await leerAnticipos([...cruces.keys()]);
        // Abono: la factura baja su saldo en lo aplicado (bruto); si queda saldo,
        // vuelve a pendiente para la siguiente planilla.
        for (const c of cuentas) {
          const x = c.data() ?? {};
          if (x.borradorId !== ref.id) continue;
          const l = lineas.find((y) => y.cuentaId === c.id) ?? {};
          const bruto = Number(l.brutoCentavos ?? l.valorCentavos ?? 0);
          const saldo = Math.max(0, Number(x.saldoCentavos ?? 0) - bruto);
          guardar(tablas.cuentas, c.id, {saldoCentavos: saldo, estado: saldo === 0 ? "pagada" : "pendiente", borradorId: "",
            ...(saldo === 0 ? {pagadaEn: fechaPago} : {}),
            abonos: admin.firestore.FieldValue.arrayUnion({tipo: "planilla", planillaId: ref.id, numero: p.numero ?? null,
              fecha: fechaPago, brutoCentavos: bruto, retencionesCentavos: Number(l.retencionesCentavos ?? 0),
              anticipoCentavos: Number(l.anticipoCentavos ?? 0), netoCentavos: Number(l.valorCentavos ?? 0)})});
        }
        for (const a of anticipos) {
          const v = cruces.get(a.id) ?? 0;
          const saldo = Math.max(0, Number(a.data()?.saldoCentavos ?? 0) - v);
          tx.update(a.ref, {saldoCentavos: saldo, estado: saldo === 0 ? "cruzado" : "abierto",
            [`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(),
            movimientos: admin.firestore.FieldValue.arrayUnion({tipo: "planilla", planillaId: ref.id, numero: p.numero ?? null,
              fecha: fechaPago, valorCentavos: v}), updatedAt: ts()});
        }
        // Las líneas de anticipo dejan saldo a favor del tercero para cruzarlo después.
        for (const l of lineas.filter((y) => y.esAnticipo === true)) {
          const valor = Number(l.brutoCentavos ?? l.valorCentavos ?? 0);
          tx.set(antRef(idDe(empresaId, "anticipo-planilla", ref.id, String(l.id))), {empresaId, nit: l.nit,
            terceroNombre: String(l.terceroNombre ?? ""), fecha: fechaPago, valorCentavos: valor, saldoCentavos: valor,
            reservas: {}, movimientos: [], estado: "abierto", origen: "planilla", planillaId: ref.id, numero: p.numero ?? null,
            descripcion: `Planilla N.º ${p.numero ?? ""} · ${l.factura ?? "ANTICIPO"}`, creadoPor: userId, createdAt: ts(), updatedAt: ts()});
        }
        tx.set(ref, {estado: "pagada", fechaPago, fechaFirmaGerencia: p.fechaFirmaGerencia,
          pagadaPor: userId, pagadaRegistradaEn: ts(), updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero ?? null, fechaPago, totalCentavos: p.totalCentavos});
        return {id: ref.id};
      }

      // ── Anticipos ──────────────────────────────────────────────────────────
      const nombreTercero = async (nit: string, sugerido = "") => {
        const b = (await tx.get(db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))).data();
        const prov = (await listar(PROVEEDORES)).find((x) => String(x.nit ?? "").trim() === nit);
        return String(prov?.razonSocial || b?.nombre || sugerido || "").trim().slice(0, 160);
      };

      if (accion === "registrarAnticipo") {
        const nit = documentoTercero(d.nit, String(d.tipoDocumento ?? "NIT"));
        const valor = centavosTesoreria(d.valorCentavos);
        const fechaAnticipo = d.fecha ? fecha(d.fecha) : hoyBogota();
        exigir(fechaAnticipo <= hoyBogota(), "La fecha del anticipo no puede ser futura.");
        const nombre = await nombreTercero(nit);
        exigir(nombre, "Registra primero el tercero en Terceros.");
        const ref = db.collection(tablas.anticipos).doc();
        tx.create(ref, {empresaId, nit, terceroNombre: nombre, fecha: fechaAnticipo, valorCentavos: valor,
          saldoCentavos: valor, reservas: {}, movimientos: [], estado: "abierto", origen: "manual",
          descripcion: opcional(d.descripcion, 300), creadoPor: userId, createdAt: ts(), updatedAt: ts()});
        auditar({documentoId: ref.id, nit, valorCentavos: valor, fecha: fechaAnticipo});
        return {id: ref.id};
      }

      if (accion === "importarAnticipos") {
        exigir(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 anticipos por lote.");
        const proveedores = await listar(PROVEEDORES);
        const nombresEmpresa = [empresaId, config.empresaExcel, empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
          .filter(Boolean).map(normalizarEmpresaExcel);
        const nuevos = new Map<string, Dato>();
        for (const f of d.filas) {
          exigir(nombresEmpresa.includes(normalizarEmpresaExcel(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
          const nit = documentoTercero(f.nit);
          const referencia = claveFactura(f.referencia);
          const id = idDe(empresaId, "anticipo", nit, referencia);
          exigir(!nuevos.has(id), `Anticipo duplicado en el lote: ${referencia}.`);
          const valor = centavosTesoreria(f.valorCentavos);
          const nombre = String(proveedores.find((x) => String(x.nit ?? "").trim() === nit)?.razonSocial ?? f.tercero ?? "").trim();
          exigir(nombre, `Falta el nombre del tercero ${nit}.`);
          nuevos.set(id, {nit, terceroNombre: nombre.slice(0, 160), fecha: f.fecha ? fecha(f.fecha) : hoyBogota(),
            valorCentavos: valor, saldoCentavos: valor, reservas: {}, movimientos: [], estado: "abierto",
            origen: "excel", referencia, descripcion: `Saldo a favor del Excel · ${referencia}`});
        }
        const existentes = await tx.getAll(...[...nuevos.keys()].map(antRef));
        let creados = 0;
        for (const [i, [id, datos]] of [...nuevos.entries()].entries()) {
          if (existentes[i].exists) continue;
          guardar(tablas.anticipos, id, {...datos, creadoPor: userId, createdAt: ts()}); creados++;
        }
        auditar({creados, omitidos: nuevos.size - creados});
        return {creados, omitidos: nuevos.size - creados};
      }

      if (accion === "cruzarAnticipo") {
        const cRef = db.collection(tablas.cuentas).doc(identificador(d.cuentaId));
        const aRef = antRef(String(d.anticipoId ?? ""));
        const [cs, as] = await Promise.all([tx.get(cRef), tx.get(aRef)]);
        const c = cs.data();
        const a = as.data();
        exigir(c?.empresaId === empresaId && c.estado === "pendiente" && !c.borradorId,
          "Solo se cruza una factura pendiente que no esté en una planilla.");
        exigir(a?.empresaId === empresaId && a.nit === c.nit && a.estado !== "anulado", "El anticipo no es de este tercero.");
        const valor = centavosTesoreria(d.valorCentavos);
        exigir(valor <= Number(c.saldoCentavos ?? 0), "El cruce no puede superar el saldo de la factura.");
        exigir(valor <= disponibleAnticipo({...a, id: as.id}), "El anticipo no tiene ese saldo disponible.");
        const hoy = hoyBogota();
        const saldoFactura = Number(c.saldoCentavos) - valor;
        const saldoAnticipo = Number(a.saldoCentavos) - valor;
        guardar(tablas.cuentas, cRef.id, {saldoCentavos: saldoFactura, estado: saldoFactura === 0 ? "pagada" : "pendiente",
          ...(saldoFactura === 0 ? {pagadaEn: hoy} : {}),
          abonos: admin.firestore.FieldValue.arrayUnion({tipo: "cruce", anticipoId: aRef.id, fecha: hoy,
            brutoCentavos: valor, retencionesCentavos: 0, anticipoCentavos: valor, netoCentavos: 0})});
        tx.update(aRef, {saldoCentavos: saldoAnticipo, estado: saldoAnticipo === 0 ? "cruzado" : "abierto",
          movimientos: admin.firestore.FieldValue.arrayUnion({tipo: "cruce", cuentaId: cRef.id, factura: c.factura,
            fecha: hoy, valorCentavos: valor}), updatedAt: ts()});
        auditar({documentoId: aRef.id, cuentaId: cRef.id, nit: c.nit, valorCentavos: valor});
        return {saldoFactura, saldoAnticipo};
      }

      // ── Borrado de datos de prueba (solo Desarrollo) ───────────────────────
      if (accion === "eliminar") {
        const tipo = String(d.tipo ?? "");
        exigir(TIPOS_ELIMINABLES.includes(tipo), "Tipo de dato inválido.");
        const motivo = "Eliminado por Desarrollo (datos de prueba)";
        if (tipo === "concepto") {
          const ref = db.collection(tablas.conceptos).doc(identificador(d.id));
          const c = (await tx.get(ref)).data();
          exigir(c?.empresaId === empresaId, "El concepto no existe en esta empresa.");
          const usada = (await listar(tablas.borradores)).find((p) => p.estado !== "anulada" &&
            (Array.isArray(p.lineas) ? p.lineas : []).some((l: Dato) => l.conceptoId === ref.id));
          exigir(!usada, `El concepto está en la planilla N.º ${usada?.numero}. Elimina o anula esa planilla primero.`);
          exigir(!(await listar(tablas.entradas)).some((e) => e.conceptoId === ref.id),
            "El concepto tiene entradas registradas. Puedes inactivarlo para conservar su historial.");
          const cuentas = (await listar(tablas.cuentas)).filter((x) => x.conceptoId === ref.id);
          const presupuesto = (await listar(tablas.presupuesto)).filter((x) => x.conceptoId === ref.id);
          for (const x of cuentas) guardar(tablas.cuentas, x.id, {conceptoId: ""});
          for (const x of presupuesto) tx.delete(db.collection(tablas.presupuesto).doc(x.id));
          tx.delete(ref);
          auditar({tipo, documentoId: ref.id, codigo: c.codigo, nombre: c.nombre, presupuestoEliminado: presupuesto.length});
          return {eliminados: 1 + presupuesto.length};
        }
        if (tipo === "presupuesto") {
          const periodo = periodoTesoreria(d.periodo);
          const filas = (await listar(tablas.presupuesto)).filter((x) => x.periodo === periodo &&
            (!d.conceptoId || x.conceptoId === d.conceptoId));
          exigir(filas.length, "No hay valores de presupuesto para eliminar en ese mes.");
          for (const x of filas) tx.delete(db.collection(tablas.presupuesto).doc(x.id));
          auditar({tipo, periodo, conceptoId: d.conceptoId ?? "", eliminados: filas.length});
          return {eliminados: filas.length};
        }
        if (tipo === "cuenta") {
          const ref = db.collection(tablas.cuentas).doc(identificador(d.id));
          const c = (await tx.get(ref)).data();
          exigir(c?.empresaId === empresaId, "La factura no existe en esta empresa.");
          if (c.borradorId) {
            const p = (await tx.get(db.collection(tablas.borradores).doc(identificador(c.borradorId)))).data();
            exigir(!p || p.estado === "anulada", `La factura está en la planilla N.º ${p?.numero}. Libérala o elimina la planilla primero.`);
          }
          tx.delete(ref);
          marcarCartera();
          auditar({tipo, documentoId: ref.id, nit: c.nit, factura: c.factura, saldoCentavos: c.saldoCentavos});
          return {eliminados: 1};
        }
        if (tipo === "planilla") {
          const {ref, p, estado, firmaRef, firmaEstado} = await leerPlanilla(d.id);
          const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
          const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(tablas.cuentas).doc(String(l.cuentaId)));
          const cuentas = (cuentaRefs.length ? await tx.getAll(...cuentaRefs) : []).filter((x) => x.exists);
          const cruces = anticiposDeLineas(lineas);
          const anticipos = await leerAnticipos([...cruces.keys()]);
          const pagada = estado === "pagada";
          const creados = pagada ? (await listar(tablas.anticipos)).filter((a) => a.origen === "planilla" && a.planillaId === ref.id) : [];
          for (const a of creados) {
            exigir(Number(a.saldoCentavos) === Number(a.valorCentavos) && !Object.values(a.reservas ?? {}).some((v) => Number(v) > 0),
              "El anticipo que creó esta planilla ya se usó; elimina primero ese cruce.");
          }
          if (firmaRef && firmaEstado && firmaEstado !== "anulada") {
            tx.update(firmaRef, {estado: "anulada", anuladaPor: userId, anuladaEn: ts(), motivoAnulacion: motivo, updatedAt: ts()});
          }
          for (const c of cuentas) {
            const x = c.data() ?? {};
            const abonos: Dato[] = Array.isArray(x.abonos) ? x.abonos : [];
            const propio = abonos.find((a) => a.tipo === "planilla" && a.planillaId === ref.id);
            if (pagada && propio) {
              guardar(tablas.cuentas, c.id, {saldoCentavos: Number(x.saldoCentavos ?? 0) + Number(propio.brutoCentavos ?? 0),
                estado: "pendiente", borradorId: "", abonos: abonos.filter((a) => a !== propio)});
            } else if (x.borradorId === ref.id) {
              guardar(tablas.cuentas, c.id, {estado: "pendiente", borradorId: ""});
            }
          }
          for (const a of anticipos) {
            const x = a.data() ?? {};
            const movimientos: Dato[] = Array.isArray(x.movimientos) ? x.movimientos : [];
            const propio = movimientos.find((m) => m.tipo === "planilla" && m.planillaId === ref.id);
            tx.update(a.ref, pagada && propio
              ? {saldoCentavos: Number(x.saldoCentavos ?? 0) + Number(propio.valorCentavos ?? 0), estado: "abierto",
                movimientos: movimientos.filter((m) => m !== propio), updatedAt: ts()}
              : {[`reservas.${ref.id}`]: admin.firestore.FieldValue.delete(), updatedAt: ts()});
          }
          for (const a of creados) tx.delete(antRef(a.id));
          tx.delete(ref);
          auditar({tipo, documentoId: ref.id, numero: p.numero ?? null, estado, totalCentavos: p.totalCentavos});
          return {eliminados: 1};
        }
        if (tipo === "anticipo") {
          const ref = antRef(String(d.id ?? ""));
          const a = (await tx.get(ref)).data();
          exigir(a?.empresaId === empresaId, "El anticipo no existe en esta empresa.");
          exigir(!Object.values(a.reservas ?? {}).some((v) => Number(v) > 0), "El anticipo está en una planilla; libera esa línea primero.");
          const movimientos: Dato[] = Array.isArray(a.movimientos) ? a.movimientos : [];
          const enPlanilla = movimientos.find((m) => m.tipo === "planilla");
          exigir(!enPlanilla, `El anticipo se cruzó en la planilla N.º ${enPlanilla?.numero}; elimina primero esa planilla.`);
          // Los cruces directos se devuelven a la factura.
          const cruces = movimientos.filter((m) => m.tipo === "cruce" && m.cuentaId);
          const cuentas = cruces.length
            ? (await tx.getAll(...cruces.map((m) => db.collection(tablas.cuentas).doc(String(m.cuentaId))))).filter((x) => x.exists) : [];
          for (const c of cuentas) {
            const x = c.data() ?? {};
            const abonos: Dato[] = Array.isArray(x.abonos) ? x.abonos : [];
            const devolver = cruces.filter((m) => m.cuentaId === c.id).reduce((acc, m) => acc + Number(m.valorCentavos ?? 0), 0);
            guardar(tablas.cuentas, c.id, {saldoCentavos: Number(x.saldoCentavos ?? 0) + devolver,
              estado: x.borradorId ? x.estado : "pendiente",
              abonos: abonos.filter((y) => !(y.tipo === "cruce" && y.anticipoId === ref.id))});
          }
          tx.delete(ref);
          auditar({tipo, documentoId: ref.id, nit: a.nit, valorCentavos: a.valorCentavos, crucesDevueltos: cruces.length});
          return {eliminados: 1};
        }
        // Tercero: borra sus datos de pago; el proveedor de Compras solo si nació en Tesorería.
        const documento = String(d.documento ?? "").trim().toUpperCase();
        exigir(/^[A-Z0-9]{5,15}$/.test(documento), "Documento inválido.");
        const [cuentas, planillas, anticipos, proveedores] = await Promise.all([listar(tablas.cuentas), listar(tablas.borradores),
          listar(tablas.anticipos), listar(PROVEEDORES)]);
        const usos = cuentas.filter((x) => x.nit === documento).length + anticipos.filter((x) => x.nit === documento).length +
          planillas.filter((p) => p.estado !== "anulada" && (Array.isArray(p.lineas) ? p.lineas : [])
            .some((l: Dato) => l.nit === documento)).length;
        exigir(!usos, "El tercero tiene facturas, anticipos o planillas: elimínalos primero.");
        const bRef = db.collection(BENEFICIARIOS).doc(`${empresaId}_${documento}`);
        const nRef = db.collection(NUMEROS).doc(`${empresaId}_${documento}`);
        const [bs, ns] = await Promise.all([tx.get(bRef), tx.get(nRef)]);
        const prov = proveedores.filter((x) => String(x.nit ?? "").trim() === documento);
        const borrarProveedor = prov.length === 1 && prov[0].origen === "tesoreria";
        exigir(bs.exists || borrarProveedor, "El tercero no tiene datos de Tesorería para eliminar; su ficha es de Compras.");
        if (bs.exists) tx.delete(bRef);
        if (ns.exists) tx.delete(nRef);
        let rutPath = "";
        if (borrarProveedor) {
          tx.delete(db.collection(PROVEEDORES).doc(prov[0].id));
          const rut = prov[0].documentos?.rut;
          if (rut?.origen === "tesoreria" && String(rut.path ?? "").startsWith(`compras/${empresaId}/`)) rutPath = String(rut.path);
        }
        auditar({tipo, documento, proveedorEliminado: borrarProveedor});
        return {eliminados: 1, proveedorEliminado: borrarProveedor, rutPath};
      }

      throw new Error("Acción no implementada.");
    });
    if (accion === "guardarTercero" && resultado.nuevo) {
      // Compras define la categoría del tercero creado en Tesorería.
      resultado.comprasNotificados = await avisarCategoriaCompras(db, empresaId, resultado.proveedorId,
        resultado.razonSocial, resultado.id, userId).catch(() => 0);
    }
    if (rutAdjunto) {
      // El RUT queda en el expediente de Compras, pendiente de revisión de Calidad.
      resultado.rutGuardado = await guardarRutEnExpediente(db, empresaId, resultado.proveedorId, rutAdjunto,
        String(d.rutNombre ?? "RUT"), userId).catch((error) => {
        functions.logger.error("pp.tesoreria.rut", {error: error instanceof Error ? error.message : String(error)});
        return false;
      });
    }
    if (accion === "eliminar" && resultado.rutPath) {
      await bucket().file(resultado.rutPath).delete().catch(() => undefined);
    }
    if (accion === "eliminar") delete resultado.rutPath;
    return resultado;
  } catch (error) {
    if (error instanceof functions.https.HttpsError) throw error;
    if (error instanceof Error && error.constructor === Error) throw new functions.https.HttpsError("failed-precondition", error.message);
    functions.logger.error("pp.tesoreria.error", {tipo: (error as any)?.code ?? "unknown"});
    throw new functions.https.HttpsError("internal", "No se pudo completar la operación. Recarga e intenta de nuevo.");
  }
}

// Avisos de pago por tercero. Se reserva cada envío en una transacción
// (sin duplicar si dos personas pulsan a la vez) y luego se envía fuera de
// ella; el resultado queda en la planilla y permite reintentar los fallidos.
async function enviarAvisos(db: FirebaseFirestore.Firestore, userId: string, empresaId: string, d: Dato) {
  exigir(Array.isArray(d.nits) && d.nits.length > 0 && d.nits.length <= 100, "Selecciona los terceros a notificar.");
  const preparado = await db.runTransaction(async (tx) => {
    const {config, empresaNombre} = await verificarAcceso(tx, db, userId, empresaId, "enviarAvisosPago");
    exigir(config.correoCuentaId, "Desarrollo debe elegir en Admin el buzón que envía los avisos de pago.");
    const pago = d.firmaId ? await leerPagoFirma(tx, db, empresaId, d.firmaId) : null;
    const ref = pago?.ref ?? db.collection(tablas.borradores).doc(identificador(d.id));
    let p: Dato;
    if (pago) {
      exigir(!pago.filasIncompletas, "Hay filas incompletas en el Excel de la planilla. Revisa el PDF antes de enviar.");
      p = pago.p;
    } else {
      const actual = (await tx.get(ref)).data();
      exigir(actual?.empresaId === empresaId, "La planilla no existe en esta empresa.");
      const firma = actual.firmaPlanillaId
        ? (await tx.get(db.collection(PLANILLAS_FIRMA).doc(identificador(actual.firmaPlanillaId)))).data()
        : undefined;
      p = proyectarPlanilla({...actual, id: ref.id}, firma, empresaId);
    }
    const estado = p.estadoVisible;
    exigir(["aprobada_pago", "pagada"].includes(estado), "Los avisos se envían cuando la planilla está aprobada para pago.");
    exigir(!d.estadoEsperado || d.estadoEsperado === estado, "El estado de pago cambió. Actualiza la planilla antes de enviar.");
    const porPagar = estado !== "pagada";
    const tipo = porPagar ? "aprobacion" : "pago";
    const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
    const avisos: Dato = p.avisos ?? {};
    const envios: Dato[] = [];
    const reenvios = new Set(Array.isArray(d.reenviarNits) ? d.reenviarNits.map(String) : []);
    for (const nit of new Set<string>(d.nits.map(String))) {
      const suyas = lineas.filter((l) => l.nit === nit);
      exigir(suyas.length, `El tercero ${nit} no está en la planilla.`);
      if (avisos[nit]?.estado === "enviando" ||
        (avisos[nit]?.estado === "enviado" && (avisos[nit].tipo ?? "pago") === tipo &&
          !reenvios.has(nit) && d.reenviar !== true)) continue;
      const b = (await tx.get(db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))).data();
      const correo = String(b?.email ?? "").trim();
      envios.push({nit, correo, tercero: String(suyas[0].terceroNombre || b?.nombre || nit),
        lineas: suyas.map((l) => ({factura: String(l.factura), valorCentavos: Number(l.valorCentavos),
          brutoCentavos: Number(l.brutoCentavos ?? l.valorCentavos), retencionesCentavos: Number(l.retencionesCentavos ?? 0),
          anticipoCentavos: Number(l.anticipoCentavos ?? 0), esAbono: l.esAbono === true}))});
    }
    for (const e of envios) {
      tx.set(ref, {
        ...(pago?.excel ? {empresaId, firmaId: d.firmaId} : {}),
        avisos: {[e.nit]: {estado: correoValido(e.correo) ? "enviando" : "sin_correo",
          tipo, correo: e.correo, solicitadoPor: userId, solicitadoEn: ts()}},
      }, {merge: true});
    }
    return {ref, envios, cuentaId: String(config.correoCuentaId), empresaNombre, porPagar, tipo};
  });
  const ref = preparado.ref;
  let enviados = 0;
  let fallidos = 0;
  for (const e of preparado.envios) {
    if (!correoValido(e.correo)) {
      fallidos++; continue;
    }
    try {
      const msg = correoAvisoPago({deudor: preparado.empresaNombre, nit: e.nit, tercero: e.tercero,
        lineas: e.lineas, porPagar: preparado.porPagar});
      const r = await enviarCorreoDesdeCuenta({empresaId, cuentaId: preparado.cuentaId, to: e.correo,
        subject: msg.asunto, html: msg.html, texto: msg.texto});
      await ref.update({[`avisos.${e.nit}`]: {estado: "enviado", correo: e.correo, desde: r.desde,
        tipo: preparado.tipo, messageId: r.messageId, enviadoPor: userId, enviadoEn: ts()}});
      enviados++;
    } catch (error) {
      fallidos++;
      await ref.update({[`avisos.${e.nit}`]: {estado: "fallido", correo: e.correo,
        tipo: preparado.tipo, error: (error instanceof Error ? error.message : String(error)).slice(0, 300),
        enviadoPor: userId, enviadoEn: ts()}});
    }
  }
  await db.collection(tablas.auditoria).add({empresaId, accion: "enviarAvisosPago", actorId: userId,
    documentoId: ref.id, enviados, fallidos, omitidos: d.nits.length - preparado.envios.length, createdAt: ts()});
  return {enviados, fallidos, omitidos: d.nits.length - preparado.envios.length};
}

export const ppTesoreriaOperar = functions.region("us-central1")
  .runWith({timeoutSeconds: 120, memory: "512MB"}).https.onCall(operarTesoreria);

const MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
  "septiembre", "octubre", "noviembre", "diciembre"];
const pct = (a: number, b: number) => b > 0 ? `${Math.round((a / b) * 100)} %` : "—";

// Mensaje diario: título con el nombre de la empresa y corte al día anterior.
export function mensajePresupuestoDiario(empresaNombre: string, corte: string, r: Dato, carteraVencida = 0): string {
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

export async function detalleResumenTesoreria(db: FirebaseFirestore.Firestore, empresaId: string, corte: string) {
  return db.runTransaction(async (tx) => {
    const leer = async (tabla: string) => (await tx.get(db.collection(tabla).where("empresaId", "==", empresaId)))
      .docs.map((s) => ({...s.data(), id: s.id}) as Dato);
    const [empresa, conceptos, presupuesto, planillas, cuentas, entradas] = await Promise.all([
      tx.get(db.collection("TBL_EMPRESAS").doc(empresaId)), leer(tablas.conceptos), leer(tablas.presupuesto),
      leer(tablas.borradores), leer(tablas.cuentas), leer(tablas.entradas)]);
    const ids = [...new Set(planillas.map((p) => String(p.firmaPlanillaId || "")).filter(Boolean))];
    const firmas = ids.length ? await tx.getAll(...ids.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
    const porFirma = new Map(firmas.map((f) => [f.id, f.data()]));
    const nombre = String(empresa.get("nombre") || empresa.get("razonSocial") || empresaId);
    const resumen = resumenPresupuesto({periodo: corte.slice(0, 7), corte, conceptos, presupuesto, entradas,
      planillas: planillas.map((p) => proyectarPlanilla(p, porFirma.get(String(p.firmaPlanillaId || "")), empresaId))});
    return {empresa: nombre, corte, resumen, entradas, cuentas};
  });
}

// Variables de la plantilla aprobada en Meta, en el orden de sus marcadores.
export function variablesPresupuestoDiario(empresaNombre: string, corte: string, r: Dato): Record<string, string> {
  const [y, m, dia] = corte.split("-");
  const resultado = r.entradas.ejecutado - r.salidas.ejecutado;
  return {empresa: empresaNombre.toLocaleUpperCase("es-CO"), periodo: `${MESES[Number(m) - 1]} ${y}`,
    corte: `${dia}/${m}/${y}`, entradas: pesos(r.entradas.ejecutado), salidas: pesos(r.salidas.ejecutado),
    resultado: `${resultado >= 0 ? "Superávit" : "Déficit"} ${pesos(Math.abs(resultado))}`};
}

export const ppTesoreriaResumenDiario = functions.region("us-central1").runWith(whatsappRuntime)
  .pubsub.schedule("0 8 * * *").timeZone("America/Bogota").onRun(async () => {
    const db = admin.firestore();
    const hoy = hoyBogota();
    const corte = new Date(Date.parse(`${hoy}T12:00:00Z`) - 86400000).toISOString().slice(0, 10);
    const configs = await db.collection(tablas.config).where("resumenDiarioWhatsApp", "==", true).get();
    for (const c of configs.docs) {
      const empresaId = c.id;
      try {
        // Una sola vez por empresa y día, aunque el programador reintente.
        const marca = db.collection(ENVIOS).doc(`${empresaId}_${hoy}`);
        const nuevo = await db.runTransaction(async (tx) => {
          if ((await tx.get(marca)).exists) return false;
          tx.create(marca, {empresaId, fecha: hoy, corte, createdAt: ts()});
          return true;
        });
        if (!nuevo) continue;
        const leer = async (tabla: string) => (await db.collection(tabla).where("empresaId", "==", empresaId).get())
          .docs.map((s) => ({...s.data(), id: s.id}) as Dato);
        const [empresa, conceptos, presupuesto, planillas, cuentas, entradas] = await Promise.all([
          db.collection("TBL_EMPRESAS").doc(empresaId).get(), leer(tablas.conceptos), leer(tablas.presupuesto),
          leer(tablas.borradores), leer(tablas.cuentas), leer(tablas.entradas)]);
        const firmaIds = [...new Set(planillas.map((p) => String(p.firmaPlanillaId ?? "")).filter(Boolean))];
        const firmas = firmaIds.length
          ? await db.getAll(...firmaIds.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
        const porFirma = new Map(firmas.map((s) => [s.id, s.data()]));
        const nombre = String(empresa.get("nombre") || empresa.get("razonSocial") || empresaId);
        const r = resumenPresupuesto({periodo: corte.slice(0, 7), corte, conceptos, presupuesto, entradas,
          planillas: planillas.map((p) => proyectarPlanilla(p, porFirma.get(String(p.firmaPlanillaId ?? "")), empresaId))});
        const vencida = cuentas.filter((x) => ["pendiente", "reservada"].includes(x.estado) &&
          edadCartera(String(x.vencimiento), corte) !== "CORRIENTE").reduce((s, x) => s + Number(x.saldoCentavos ?? 0), 0);
        const mensaje = mensajePresupuestoDiario(nombre, corte, r, vencida);
        const conPdf = c.get("resumenDiarioPdf") === true;
        const pdf = conPdf ? await generarResumenTesoreriaPdf({empresa: nombre, corte, resumen: r, entradas, cuentas}) : null;
        const variables = variablesPresupuestoDiario(nombre, corte, r);
        if (conPdf) variables.resultado = pesos(r.entradas.ejecutado - r.salidas.ejecutado);
        const envio = await sendWhatsAppRoute({empresaId, routeId: "tesoreria_presupuesto_diario", mensaje,
          ...(pdf ? {pdf: {bytes: pdf, nombre: `resumen_tesoreria_${empresaId}_${corte}.pdf`}} : {}),
          metadata: {tipo: "tesoreria_presupuesto_diario", templateKey: conPdf ? "tesoreria_resumen_pdf" : "tesoreria_presupuesto_diario",
            templateVariables: variables}});
        await marca.set({enviados: envio.sent, omitido: envio.skipped, updatedAt: ts()}, {merge: true});
      } catch (error) {
        functions.logger.error("pp.tesoreria.resumen_diario", {empresaId,
          error: error instanceof Error ? error.message : String(error)});
      }
    }
    return null;
  });
