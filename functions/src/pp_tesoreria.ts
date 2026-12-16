import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v1";
import {signedUserId, sha256} from "./security_policy";
import {fecha} from "./planeacion_policy";
import {TESORERIA_TABLAS as tablas, TesoreriaDato as Dato,
  validarTesoreria as exigir, nivelTesoreria, permisoTesoreria, centavosTesoreria,
  periodoTesoreria, claveFactura, normalizarEmpresaExcel, sumarCentavos,
  appTesoreriaHabilitada, rolConfiguradoVigente, gerenciaPresupuestoVigente,
  TIPOS_DOCUMENTO, TIPOS_CUENTA, BANCOS_EMISORES, digitoTercero, tipoIdBanco,
  tipoDocumentoDe, correoValido, codigoBanco, faltantesTercero, nombreConcepto,
  siguienteCodigoConcepto, siguienteNumeroPlanilla, estadoPlanilla, planillaAnulable,
  hoyBogota, resumenPresupuesto, edadCartera} from "./pp_tesoreria_policy";
import {leerRutPdf} from "./pp_rut";
import {enviarCorreoDesdeCuenta} from "./correo";
import {sendWhatsAppRoute} from "./whatsapp";
import {whatsappRuntime} from "./whatsapp_runtime";

const PROVEEDORES = "TBL_COMPRAS_PROVEEDORES";
const BENEFICIARIOS = "TBL_PAGOS_BENEFICIARIOS";
const NUMEROS = "TBL_PAGOS_BENEFICIARIOS_CUENTA";
const PLANILLAS_FIRMA = "TBL_PP_PLANILLAS";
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
      categoria: categorias.join(", "), pendienteCategoria: categorias.length === 0,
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
      categoria: "", pendienteCategoria: false, tieneRut: false, activo: true, origen: "beneficiarios"};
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

const pesos = (centavos: number) => `$ ${Math.round(centavos / 100).toLocaleString("es-CO")}`;
const html = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, (c) => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;"}[c] as string));

// Aviso de pago al tercero, con el mismo detalle que el Excel que usa hoy Tesorería.
export function correoAvisoPago(input: {deudor: string; nit: string; tercero: string;
  lineas: Array<{factura: string; valorCentavos: number}>}): {asunto: string; html: string; texto: string} {
  const total = sumarCentavos(input.lineas.map((l) => l.valorCentavos));
  const filas = input.lineas.map((l) => `<tr><td style="padding:4px 8px;border-bottom:1px solid #e5e7eb">${html(input.deudor)}</td>` +
    `<td style="padding:4px 8px;border-bottom:1px solid #e5e7eb;text-align:right">${html(input.nit)}</td>` +
    `<td style="padding:4px 8px;border-bottom:1px solid #e5e7eb">${html(input.tercero)}</td>` +
    `<td style="padding:4px 8px;border-bottom:1px solid #e5e7eb">${html(l.factura)}</td>` +
    `<td style="padding:4px 8px;border-bottom:1px solid #e5e7eb;text-align:right">${pesos(l.valorCentavos)}</td></tr>`).join("");
  const cuerpo = `<div style="font-family:Arial,sans-serif;font-size:14px;color:#111827">
<p>Estimado,<br><strong>${html(input.tercero)}</strong><br>NIT: ${html(input.nit)}</p>
<p>Informamos que hemos realizado el pago total de las facturas relacionadas a continuación.<br>
Solicitamos verificar estos pagos y emitir estado de cuenta actualizado.</p>
<p style="font-size:18px">Valor transferido: <strong>${pesos(total)}</strong></p>
<p><strong>Detalle de la transferencia:</strong></p>
<table style="border-collapse:collapse;min-width:560px"><thead><tr style="background:#f3f4f6">
<th style="padding:6px 8px;text-align:left">Deudor</th><th style="padding:6px 8px;text-align:right">Identificación</th>
<th style="padding:6px 8px;text-align:left">Nombre tercero</th><th style="padding:6px 8px;text-align:left">No documento</th>
<th style="padding:6px 8px;text-align:right">Valor pagado</th></tr></thead><tbody>${filas}</tbody>
<tfoot><tr style="background:#f3f4f6;font-weight:bold"><td colspan="4" style="padding:6px 8px">Total general</td>
<td style="padding:6px 8px;text-align:right">${pesos(total)}</td></tr></tfoot></table>
<p style="color:#4b5563">Tenga en cuenta que este reporte incluye exclusivamente el valor neto transferido por cada documento.</p>
<p>Cordialmente,<br>Tesorería · ${html(input.deudor)}</p></div>`;
  const plano = [`Estimado,`, input.tercero, `NIT: ${input.nit}`, "",
    "Informamos que hemos realizado el pago total de las facturas relacionadas a continuación.",
    "Solicitamos verificar estos pagos y emitir estado de cuenta actualizado.", "",
    `Valor transferido: ${pesos(total)}`, "", "Detalle de la transferencia:",
    ...input.lineas.map((l) => `${input.deudor} | ${input.nit} | ${l.factura} | ${pesos(l.valorCentavos)}`),
    `Total general: ${pesos(total)}`, "",
    "Tenga en cuenta que este reporte incluye exclusivamente el valor neto transferido por cada documento."].join("\n");
  return {asunto: `Aviso de pago · ${input.deudor} · ${pesos(total)}`, html: cuerpo, texto: plano};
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
    if (accion === "leerRut") {
      await db.runTransaction((tx) => verificarAcceso(tx, db, userId, empresaId, accion));
      exigir(typeof d.pdfBase64 === "string" && d.pdfBase64.length > 100 && d.pdfBase64.length <= 8_000_000,
        "Sube el RUT en PDF (máximo 6 MB).");
      const pdf = Buffer.from(d.pdfBase64, "base64");
      exigir(pdf.subarray(0, 5).toString("latin1") === "%PDF-", "El archivo no es un PDF.");
      return leerRutPdf(pdf);
    }
    if (accion === "enviarAvisosPago") return await enviarAvisos(db, userId, empresaId, d);
    const resultado = await db.runTransaction(async (tx) => {
      const {nivel, config, gerenciaAutorizada, empresaNombre, empresa} =
        await verificarAcceso(tx, db, userId, empresaId, accion);
      const listar = async (tabla: string): Promise<Dato[]> => {
        const s = await tx.get(db.collection(tabla).where("empresaId", "==", empresaId));
        return s.docs.map((doc) => ({...doc.data(), id: doc.id}));
      };
      const guardar = (tabla: string, id: string, datos: Dato) => tx.set(db.collection(tabla).doc(id), {
        ...datos, empresaId, actualizadoPor: userId, updatedAt: ts(),
      }, {merge: true});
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
          correoCuentaId, resumenDiarioWhatsApp};
        guardar(tablas.config, empresaId, nueva);
        auditar({anterior: config, ...nueva});
        return {ok: true};
      }

      if (accion === "cargar") {
        const verNumero = ROLES_BANCARIOS.includes(nivel);
        const conceptos = await listar(tablas.conceptos);
        const planillas = await listar(tablas.borradores);
        const firmaIds = [...new Set(planillas.map((p) => String(p.firmaPlanillaId ?? "")).filter(Boolean))];
        const firmas = firmaIds.length
          ? await tx.getAll(...firmaIds.map((id) => db.collection(PLANILLAS_FIRMA).doc(id))) : [];
        const estadoFirma = new Map(firmas.map((s) => [s.id, s.data()?.empresaId === empresaId ? String(s.data()?.estado ?? "") : "anulada"]));
        const salida: Dato = {
          nivel, empresaNombre,
          config: {operacionHabilitada: config.operacionHabilitada === true, empresaExcel: config.empresaExcel ?? "",
            correoConfigurado: !!config.correoCuentaId, resumenDiarioWhatsApp: config.resumenDiarioWhatsApp === true},
          puedeEditarPresupuesto: nivel === "desarrollador" || gerenciaAutorizada,
          puedeRegistrarEjecutado: permisoTesoreria(nivel, "guardarEjecutado", config.operacionHabilitada === true, gerenciaAutorizada),
          puedeOperar: permisoTesoreria(nivel, "crearPlanilla", config.operacionHabilitada === true, gerenciaAutorizada),
          verNumeroCuenta: verNumero,
          nombresEmpresa: [empresaId, empresa.nombre, empresa.razonSocial, empresa.nombreCorto].filter(Boolean),
          conceptos, presupuesto: await listar(tablas.presupuesto), cuentas: await listar(tablas.cuentas),
          borradores: planillas.map((p) => ({...p, firmaEstado: estadoFirma.get(String(p.firmaPlanillaId ?? "")) ?? "",
            estadoVisible: estadoPlanilla(p, estadoFirma.get(String(p.firmaPlanillaId ?? "")) ?? "")})),
          siguienteNumeroPlanilla: siguienteNumeroPlanilla(planillas),
          siguientesCodigos: {entrada: siguienteCodigoConcepto("entrada", conceptos.map((c) => c.codigo)),
            salida: siguienteCodigoConcepto("salida", conceptos.map((c) => c.codigo))},
          bancosEmisores: BANCOS_EMISORES, hoy: hoyBogota(),
        };
        salida.terceros = proyectarTerceros(await listar(PROVEEDORES), await listar(BENEFICIARIOS),
          verNumero ? await listar(NUMEROS) : [], verNumero);
        return JSON.parse(JSON.stringify(salida));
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
        const id = idDe(empresaId, codigo);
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

      if (accion === "importarCuentas") {
        exigir(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 facturas por lote.");
        const proveedores = await listar(PROVEEDORES);
        const conceptos = await listar(tablas.conceptos);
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
          documentos.set(id, {proveedorId: proveedor?.id ?? "", proveedorNombre: nombre.slice(0, 160),
            nit, factura, deudor: String(f.empresaOrigen ?? "").trim().slice(0, 160) || empresaNombre,
            fechaFactura: f.fechaFactura ? fecha(f.fechaFactura) : "", vencimiento: fecha(f.vencimiento),
            valorFacturaCentavos: f.valorFacturaCentavos ? centavosTesoreria(f.valorFacturaCentavos) : saldo,
            saldoCentavos: saldo, conceptoId, centroCosto: String(f.centroCosto ?? "").trim().slice(0, 160),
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

      // ── Planillas ──────────────────────────────────────────────────────────
      const leerPlanilla = async (id: unknown) => {
        const ref = db.collection(tablas.borradores).doc(identificador(id));
        const p = (await tx.get(ref)).data();
        exigir(p?.empresaId === empresaId, "La planilla no existe en esta empresa.");
        let firmaEstado = "";
        let firmaRef: FirebaseFirestore.DocumentReference | null = null;
        if (p.firmaPlanillaId) {
          firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(p.firmaPlanillaId));
          const f = (await tx.get(firmaRef)).data();
          firmaEstado = f?.empresaId === empresaId ? String(f.estado ?? "") : "anulada";
        }
        return {ref, p: {...p, id: ref.id} as Dato, firmaEstado, firmaRef, estado: estadoPlanilla(p, firmaEstado)};
      };
      const anularFirma = (firmaRef: FirebaseFirestore.DocumentReference | null, firmaEstado: string, motivo: string, planilla: Dato) => {
        if (!firmaRef || ["anulada", "rechazada", ""].includes(firmaEstado)) return;
        exigir(firmaEstado !== "firmada", "La planilla ya está aprobada para pago: no se puede anular ni devolver.");
        tx.update(firmaRef, {estado: "anulada", anuladaPor: userId, anuladaEn: ts(), motivoAnulacion: motivo, updatedAt: ts()});
        tx.create(db.collection("TBL_PP_FLUJO").doc(), {planillaId: firmaRef.id, loteId: String(planilla.firmaLoteId ?? ""),
          empresaId, accion: "anulado", realizadoPor: userId, nombreActor: "Tesorería", observacion: motivo,
          realizadoEn: ts(), metadatos: {origen: "tesoreria", tesoreriaPlanillaId: planilla.id}});
      };
      // Lee y valida las líneas nuevas: facturas de cartera o pagos manuales.
      const prepararLineas = async (entrada: unknown, actuales: Dato[] = []) => {
        exigir(Array.isArray(entrada), "Agrega al menos una línea.");
        const lineas = entrada as Dato[];
        const conceptos = await listar(tablas.conceptos);
        const cuentaIds = lineas.map((l) => String(l.cuentaId ?? "")).filter(Boolean);
        exigir(new Set(cuentaIds).size === cuentaIds.length, "Hay facturas repetidas en la planilla.");
        const cuentas = cuentaIds.length
          ? await tx.getAll(...cuentaIds.map((id) => db.collection(tablas.cuentas).doc(identificador(id)))) : [];
        const nits = new Set<string>();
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
            linea = {id: snap!.id, cuentaId: snap!.id, nit: c.nit, terceroNombre: c.proveedorNombre, proveedorId: c.proveedorId ?? "",
              factura: c.factura, conceptoId: conceptoFinal.id, valorCentavos: centavosTesoreria(c.saldoCentavos)};
          } else {
            exigir(concepto, "Asigna un concepto de salida activo a cada línea.");
            const nit = documentoTercero(l.nit, String(l.tipoDocumento ?? "NIT"));
            linea = {id: idDe(String(Date.now()), nit, String(nuevas.length), String(Math.random())), cuentaId: "", nit,
              terceroNombre: "", proveedorId: "", factura: opcional(l.factura, 100).toUpperCase() || "PAGO DIRECTO",
              conceptoId: concepto.id, valorCentavos: centavosTesoreria(l.valorCentavos)};
          }
          nits.add(linea.nit);
          nuevas.push(linea);
        }
        // Todo tercero de la planilla debe tener sus datos de pago completos.
        const refs = [...nits].map((n) => db.collection(BENEFICIARIOS).doc(`${empresaId}_${n}`));
        const nrefs = [...nits].map((n) => db.collection(NUMEROS).doc(`${empresaId}_${n}`));
        const [benefs, numeros] = refs.length ? await Promise.all([tx.getAll(...refs), tx.getAll(...nrefs)]) : [[], []];
        for (const n of nits) {
          const b = benefs.find((s) => s.id === `${empresaId}_${n}`)?.data();
          const num = numeros.find((s) => s.id === `${empresaId}_${n}`)?.data();
          const falta = faltantesTercero({documento: n, razonSocial: b?.nombre, correoPagos: b?.email,
            bancoCodigo: b?.bancoCodigo, tipoCuenta: b?.tipoCuenta, numeroCuenta: num?.numeroCuenta}, {paraPago: true});
          exigir(!falta.length, `Completa en Terceros los datos de pago de ${b?.nombre || n}: ${falta.join(", ")}.`);
          for (const l of nuevas.filter((x) => x.nit === n)) l.terceroNombre ||= String(b?.nombre ?? n);
        }
        return {lineas: nuevas, cuentas: cuentas.filter((s) => cuentaIds.includes(s.id))};
      };

      if (accion === "crearPlanilla" || accion === "crearBorrador") {
        const entrada = accion === "crearBorrador"
          ? (Array.isArray(d.cuentaIds) ? d.cuentaIds.map((id: string) => ({cuentaId: id})) : null)
          : d.lineas;
        exigir(Array.isArray(entrada) && entrada.length > 0 && entrada.length <= 100, "Agrega entre 1 y 100 líneas a la planilla.");
        const nombre = texto(d.nombre);
        exigir(BANCOS_EMISORES.includes(d.banco), "Selecciona el banco emisor.");
        const fechaPlanilla = d.fecha ? fecha(d.fecha) : hoyBogota();
        const todas = await listar(tablas.borradores);
        const numero = d.numero === undefined || d.numero === null || d.numero === ""
          ? siguienteNumeroPlanilla(todas) : Number(d.numero);
        exigir(Number.isSafeInteger(numero) && numero > 0 && numero < 1e7, "Número de planilla inválido.");
        exigir(!todas.some((p) => p.numero === numero && p.estado !== "anulada"),
          `La planilla N.º ${numero} ya existe. Usa la sugerida (${siguienteNumeroPlanilla(todas)}) o agrega las facturas a esa planilla.`);
        const {lineas, cuentas} = await prepararLineas(entrada);
        const ref = db.collection(tablas.borradores).doc();
        const totalCentavos = sumarCentavos(lineas.map((l) => l.valorCentavos));
        guardar(tablas.borradores, ref.id, {numero, nombre, banco: d.banco, fecha: fechaPlanilla,
          periodo: fechaPlanilla.slice(0, 7), estado: "borrador", lineas, totalCentavos,
          cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean), firmaPlanillaId: "", avisos: {},
          creadoPor: userId, createdAt: ts()});
        for (const s of cuentas) guardar(tablas.cuentas, s.id, {estado: "reservada", borradorId: ref.id});
        auditar({documentoId: ref.id, numero, totalCentavos, lineas: lineas.length});
        return {id: ref.id, numero};
      }

      if (accion === "editarPlanilla") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        exigir(estado === "borrador", "Solo se edita una planilla en borrador. Devuélvela a borrador si ya está en firma.");
        const actuales: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const liberar = new Set<string>(Array.isArray(d.liberar) ? d.liberar.map(String) : []);
        const agregar = Array.isArray(d.agregar) && d.agregar.length ? await prepararLineas(d.agregar, actuales) : {lineas: [], cuentas: []};
        const quedan = actuales.filter((l) => !liberar.has(String(l.id)));
        const lineas = [...quedan, ...agregar.lineas];
        exigir(lineas.length > 0 && lineas.length <= 100, "La planilla debe quedar con 1 a 100 líneas. Para quitarlas todas, anúlala.");
        const liberadas = actuales.filter((l) => liberar.has(String(l.id)) && l.cuentaId);
        const nombre = d.nombre ? texto(d.nombre) : p.nombre;
        const banco = d.banco ?? p.banco;
        exigir(BANCOS_EMISORES.includes(banco), "Selecciona el banco emisor.");
        const totalCentavos = sumarCentavos(lineas.map((l) => l.valorCentavos));
        tx.set(ref, {nombre, banco, lineas, totalCentavos, cuentaIds: lineas.map((l) => l.cuentaId).filter(Boolean),
          actualizadoPor: userId, updatedAt: ts()}, {merge: true});
        for (const s of agregar.cuentas) guardar(tablas.cuentas, s.id, {estado: "reservada", borradorId: ref.id});
        for (const l of liberadas) guardar(tablas.cuentas, l.cuentaId, {estado: "pendiente", borradorId: ""});
        auditar({documentoId: ref.id, numero: p.numero, agregadas: agregar.lineas.length, liberadas: liberar.size, totalCentavos});
        return {id: ref.id, totalCentavos};
      }

      if (accion === "anularPlanilla" || accion === "anularBorrador") {
        const {ref, p, estado, firmaRef, firmaEstado} = await leerPlanilla(d.id);
        exigir(planillaAnulable(estado), estado === "anulada" ? "La planilla ya está anulada."
          : "Una planilla aprobada para pago o pagada no se puede anular.");
        const motivo = opcional(d.motivo, 500) || "Anulada desde Tesorería";
        const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(tablas.cuentas).doc(String(l.cuentaId)));
        const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
        anularFirma(firmaRef, firmaEstado, motivo, p);
        for (const c of cuentas) {
          if (c.data()?.borradorId === ref.id) guardar(tablas.cuentas, c.id, {estado: "pendiente", borradorId: ""});
        }
        tx.set(ref, {estado: "anulada", motivoAnulacion: motivo, anuladaPor: userId, anuladaEn: ts(), updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero, motivo});
        return {id: ref.id};
      }

      if (accion === "devolverBorrador") {
        const {ref, p, estado, firmaRef, firmaEstado} = await leerPlanilla(d.id);
        exigir(["en_firma", "rechazada"].includes(estado), "Solo una planilla en firma o rechazada vuelve a borrador.");
        const motivo = opcional(d.motivo, 500) || "Devuelta a borrador para corregir";
        anularFirma(firmaRef, firmaEstado, motivo, p);
        tx.set(ref, {estado: "borrador", firmaPlanillaId: "", firmaAnteriores: admin.firestore.FieldValue.arrayUnion(String(p.firmaPlanillaId ?? "")),
          updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero, motivo});
        return {id: ref.id};
      }

      if (accion === "vincularFirma") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        exigir(estado === "borrador", "La planilla ya está en firma o cerrada.");
        const firmaRef = db.collection(PLANILLAS_FIRMA).doc(identificador(d.planillaFirmaId));
        const f = (await tx.get(firmaRef)).data();
        exigir(f?.empresaId === empresaId && f.tesoreriaPlanillaId === ref.id && f.estado !== "anulada",
          "El PDF de firma no corresponde a esta planilla.");
        tx.set(ref, {estado: "en_firma", firmaPlanillaId: firmaRef.id, firmaLoteId: String(f.loteId ?? ""),
          enviadaFirmaPor: userId, enviadaFirmaEn: ts(), updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero, planillaFirmaId: firmaRef.id});
        return {id: ref.id};
      }

      if (accion === "confirmarPago") {
        const {ref, p, estado} = await leerPlanilla(d.id);
        exigir(estado === "aprobada_pago", "Solo se confirma el pago de una planilla aprobada para pago (firmada).");
        const fechaPago = d.fechaPago ? fecha(d.fechaPago) : hoyBogota();
        exigir(fechaPago <= hoyBogota(), "La fecha de pago no puede ser futura.");
        const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
        const cuentaRefs = lineas.filter((l) => l.cuentaId).map((l) => db.collection(tablas.cuentas).doc(String(l.cuentaId)));
        const cuentas = cuentaRefs.length ? await tx.getAll(...cuentaRefs) : [];
        for (const c of cuentas) {
          if (c.data()?.borradorId === ref.id) guardar(tablas.cuentas, c.id, {estado: "pagada", pagadaEn: fechaPago});
        }
        tx.set(ref, {estado: "pagada", fechaPago, pagadaPor: userId, pagadaRegistradaEn: ts(), updatedAt: ts()}, {merge: true});
        auditar({documentoId: ref.id, numero: p.numero, fechaPago, totalCentavos: p.totalCentavos});
        return {id: ref.id};
      }

      throw new Error("Acción no implementada.");
    });
    if (accion === "guardarTercero" && resultado.nuevo) {
      // Compras define la categoría del tercero creado en Tesorería.
      resultado.comprasNotificados = await avisarCategoriaCompras(db, empresaId, resultado.proveedorId,
        resultado.razonSocial, resultado.id, userId).catch(() => 0);
    }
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
  const ref = db.collection(tablas.borradores).doc(identificador(d.id));
  const preparado = await db.runTransaction(async (tx) => {
    const {config, empresaNombre} = await verificarAcceso(tx, db, userId, empresaId, "enviarAvisosPago");
    exigir(config.correoCuentaId, "Desarrollo debe elegir en Admin el buzón que envía los avisos de pago.");
    const p = (await tx.get(ref)).data();
    exigir(p?.empresaId === empresaId, "La planilla no existe en esta empresa.");
    let firmaEstado = "";
    if (p.firmaPlanillaId) firmaEstado = String((await tx.get(db.collection(PLANILLAS_FIRMA).doc(identificador(p.firmaPlanillaId)))).data()?.estado ?? "");
    const estado = estadoPlanilla(p, firmaEstado);
    exigir(["aprobada_pago", "pagada"].includes(estado), "Los avisos se envían cuando la planilla está aprobada para pago.");
    const lineas: Dato[] = Array.isArray(p.lineas) ? p.lineas : [];
    const avisos: Dato = p.avisos ?? {};
    const envios: Dato[] = [];
    for (const nit of new Set<string>(d.nits.map(String))) {
      const suyas = lineas.filter((l) => l.nit === nit);
      exigir(suyas.length, `El tercero ${nit} no está en la planilla.`);
      if (["enviado", "enviando"].includes(avisos[nit]?.estado) && d.reenviar !== true) continue;
      const b = (await tx.get(db.collection(BENEFICIARIOS).doc(`${empresaId}_${nit}`))).data();
      const correo = String(b?.email ?? "").trim();
      envios.push({nit, correo, tercero: String(suyas[0].terceroNombre || b?.nombre || nit),
        lineas: suyas.map((l) => ({factura: String(l.factura), valorCentavos: Number(l.valorCentavos)}))});
    }
    for (const e of envios) {
      tx.update(ref, {[`avisos.${e.nit}`]: {estado: correoValido(e.correo) ? "enviando" : "sin_correo",
        correo: e.correo, solicitadoPor: userId, solicitadoEn: ts()}});
    }
    return {envios, cuentaId: String(config.correoCuentaId), empresaNombre};
  });
  let enviados = 0;
  let fallidos = 0;
  for (const e of preparado.envios) {
    if (!correoValido(e.correo)) {
      fallidos++; continue;
    }
    try {
      const msg = correoAvisoPago({deudor: preparado.empresaNombre, nit: e.nit, tercero: e.tercero, lineas: e.lineas});
      const r = await enviarCorreoDesdeCuenta({empresaId, cuentaId: preparado.cuentaId, to: e.correo,
        subject: msg.asunto, html: msg.html, texto: msg.texto});
      await ref.update({[`avisos.${e.nit}`]: {estado: "enviado", correo: e.correo, desde: r.desde,
        messageId: r.messageId, enviadoPor: userId, enviadoEn: ts()}});
      enviados++;
    } catch (error) {
      fallidos++;
      await ref.update({[`avisos.${e.nit}`]: {estado: "fallido", correo: e.correo,
        error: (error instanceof Error ? error.message : String(error)).slice(0, 300), enviadoPor: userId, enviadoEn: ts()}});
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
        const [empresa, conceptos, presupuesto, planillas, cuentas] = await Promise.all([
          db.collection("TBL_EMPRESAS").doc(empresaId).get(), leer(tablas.conceptos), leer(tablas.presupuesto),
          leer(tablas.borradores), leer(tablas.cuentas)]);
        const nombre = String(empresa.get("nombre") || empresa.get("razonSocial") || empresaId);
        const r = resumenPresupuesto({periodo: corte.slice(0, 7), corte, conceptos, presupuesto, planillas});
        const vencida = cuentas.filter((x) => ["pendiente", "reservada"].includes(x.estado) &&
          edadCartera(String(x.vencimiento), corte) !== "CORRIENTE").reduce((s, x) => s + Number(x.saldoCentavos ?? 0), 0);
        const mensaje = mensajePresupuestoDiario(nombre, corte, r, vencida);
        const envio = await sendWhatsAppRoute({empresaId, routeId: "tesoreria_presupuesto_diario", mensaje,
          metadata: {tipo: "tesoreria_presupuesto_diario", templateKey: "tesoreria_presupuesto_diario",
            templateVariables: {empresa: nombre, periodo: corte.slice(0, 7), corte,
              entradas: pesos(r.entradas.ejecutado), salidas: pesos(r.salidas.ejecutado),
              resultado: pesos(r.entradas.ejecutado - r.salidas.ejecutado)}}});
        await marca.set({enviados: envio.sent, omitido: envio.skipped, updatedAt: ts()}, {merge: true});
      } catch (error) {
        functions.logger.error("pp.tesoreria.resumen_diario", {empresaId,
          error: error instanceof Error ? error.message : String(error)});
      }
    }
    return null;
  });
