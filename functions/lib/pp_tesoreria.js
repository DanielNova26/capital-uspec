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
exports.ppTesoreriaOperar = void 0;
exports.operarTesoreria = operarTesoreria;
const admin = __importStar(require("firebase-admin"));
const functions = __importStar(require("firebase-functions/v1"));
const security_policy_1 = require("./security_policy");
const planeacion_policy_1 = require("./planeacion_policy");
const pp_tesoreria_policy_1 = require("./pp_tesoreria_policy");
const texto = (v, max = 160) => {
    (0, pp_tesoreria_policy_1.validarTesoreria)(typeof v === "string" && v.trim().length > 0 && v.length <= max && !v.includes("\u0000"), "Completa los campos de texto.");
    return v.trim();
};
const identificador = (v) => {
    const s = texto(v);
    (0, pp_tesoreria_policy_1.validarTesoreria)(!s.includes("/") && !/^__.*__$/.test(s), "Identificador inválido.");
    return s;
};
const idDe = (...valores) => (0, security_policy_1.sha256)(JSON.stringify(valores));
// Primera entrega en ejecución: presupuesto real y borradores; no registra pagos ni envía correos.
async function operarTesoreria(raw, context) {
    const userId = (0, security_policy_1.signedUserId)(context);
    try {
        const empresaId = identificador(raw?.empresaId);
        const accion = texto(raw?.accion);
        const d = raw?.datos ?? {};
        const db = admin.firestore();
        return await db.runTransaction(async (tx) => {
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
            (0, pp_tesoreria_policy_1.validarTesoreria)(accion === "configurar" || (0, pp_tesoreria_policy_1.appTesoreriaHabilitada)(apps.docs.map((s) => ({ ...s.data(), id: s.id })), empresaId), "Planillas está deshabilitado en esta empresa.");
            const configRef = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.config).doc(empresaId);
            const config = (await tx.get(configRef)).data() ?? {};
            const gerenteId = user.empresasDetalle?.[empresaId]?.rolGerenciaId;
            const gerente = gerenteId ? (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenteId)))).data() : undefined;
            const gerenciaAutorizada = (0, pp_tesoreria_policy_1.gerenciaPresupuestoVigente)(user, empresaId, config, gerente);
            if (!(0, pp_tesoreria_policy_1.permisoTesoreria)(nivel, accion, config.operacionHabilitada === true, gerenciaAutorizada)) {
                throw new functions.https.HttpsError("permission-denied", "Este espacio está en ejecución. Acceso inicial para Gerencia y Desarrollo; el presupuesto solo lo modifica Gerencia o Desarrollo.");
            }
            const listar = async (tabla) => {
                const s = await tx.get(db.collection(tabla).where("empresaId", "==", empresaId));
                return s.docs.map((doc) => ({ ...doc.data(), id: doc.id }));
            };
            const guardar = (tabla, id, datos) => tx.set(db.collection(tabla).doc(id), {
                ...datos, empresaId, actualizadoPor: userId, updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            const auditar = (datos) => tx.create(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.auditoria).doc(), {
                empresaId, accion, actorId: userId, ...datos, createdAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            if (accion === "configurar") {
                (0, pp_tesoreria_policy_1.validarTesoreria)(typeof d.operacionHabilitada === "boolean", "Indica si se habilita la operación.");
                const empresaExcel = String(d.empresaExcel ?? "").trim();
                const gerenciaRolId = String(d.gerenciaRolId ?? config.gerenciaRolId ?? "").trim();
                if (gerenciaRolId) {
                    const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenciaRolId)))).data();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(rol?.empresaId === empresaId && rol?.moduleId === "gerenciadashboard" &&
                        rol?.type === "module_role" && rol?.enabled === true, "Selecciona un rol activo de Gerencia de esta empresa.");
                }
                (0, pp_tesoreria_policy_1.validarTesoreria)(empresaExcel.length <= 160, "El nombre de empresa en Excel es demasiado largo.");
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.config, empresaId, { operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId });
                auditar({ anterior: config, operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId });
                return { ok: true };
            }
            if (accion === "cargar") {
                const salida = { nivel, config, puedeEditarPresupuesto: nivel === "desarrollador" || gerenciaAutorizada };
                const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
                salida.nombresEmpresa = [empresaId, empresa.nombre, empresa.razonSocial, empresa.nombreCorto].filter(Boolean);
                for (const [key, tabla] of Object.entries(pp_tesoreria_policy_1.TESORERIA_TABLAS)) {
                    if (!["config", "auditoria"].includes(key))
                        salida[key] = await listar(tabla);
                }
                // Solo la proyección operativa del maestro canónico de Compras; no se duplica.
                const beneficiarios = await listar("TBL_PAGOS_BENEFICIARIOS");
                const numeros = ["tesoreria", "admin_doc", "desarrollador"].includes(nivel)
                    ? await listar("TBL_PAGOS_BENEFICIARIOS_CUENTA") : [];
                salida.proveedores = (await listar("TBL_COMPRAS_PROVEEDORES")).map((p) => {
                    const coinciden = beneficiarios.filter((b) => b.cedula === p.nit);
                    const b = coinciden.length === 1 ? coinciden[0] : {};
                    const numero = numeros.find((n) => n.id === b.id);
                    return {
                        id: p.id, nit: p.nit ?? "", razonSocial: p.razonSocial ?? "", direccion: p.direccion ?? "",
                        telefono: p.telefono ?? "", correoRut: p.email ?? "", activo: p.activo !== false && p.estado !== "inactivo",
                        tipoDocumento: b.tipoId ?? "", digitoVerificacion: b.digitoVerificacion ?? "", nombres: b.nombre ?? "",
                        correoPagos: b.email ?? "", banco: b.bancoCodigo ?? "", tipoCuenta: b.tipoCuenta ?? "",
                        numeroCuenta: numero?.numeroCuenta ?? "", contacto: p.contacto ?? "", tipoProveedor: p.tipo ?? "",
                    };
                });
                return JSON.parse(JSON.stringify(salida));
            }
            if (accion === "guardarConcepto") {
                const codigo = texto(d.codigo, 40).toUpperCase();
                (0, pp_tesoreria_policy_1.validarTesoreria)(["entrada", "salida"].includes(d.tipo), "Selecciona entrada o salida.");
                const existentes = (await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos)).filter((c) => c.codigo === codigo);
                (0, pp_tesoreria_policy_1.validarTesoreria)(existentes.length <= 1, "El código está duplicado; consolídalo antes de editar.");
                const actual = existentes[0];
                if (actual)
                    (0, pp_tesoreria_policy_1.validarTesoreria)(actual.tipo === d.tipo, "No se cambia el tipo de un concepto existente. Crea otro código.");
                const id = actual?.id ?? idDe(empresaId, codigo);
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos, id, { codigo, nombre: texto(d.nombre), tipo: d.tipo, activo: d.activo !== false });
                auditar({ documentoId: id, anterior: actual ?? null, codigo,
                    nombre: d.nombre, tipo: d.tipo, activo: d.activo !== false });
                return { id };
            }
            if (accion === "guardarPresupuesto") {
                const conceptoId = identificador(d.conceptoId);
                const concepto = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos).doc(conceptoId))).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(concepto?.empresaId === empresaId && concepto.activo !== false, "Selecciona un concepto activo de esta empresa.");
                const periodo = (0, pp_tesoreria_policy_1.periodoTesoreria)(d.periodo);
                const valorCentavos = (0, pp_tesoreria_policy_1.centavosTesoreria)(d.valorCentavos, true);
                const motivo = texto(d.motivo, 1000);
                const id = idDe(empresaId, conceptoId, periodo);
                const anterior = (await tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto).doc(id))).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)((anterior?.revision ?? 0) === d.revision, "El presupuesto cambió. Recarga antes de ajustar.");
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.presupuesto, id, { conceptoId, periodo, valorCentavos,
                    revision: (anterior?.revision ?? 0) + 1, motivo });
                auditar({ documentoId: id, conceptoId, periodo, anteriorCentavos: anterior?.valorCentavos ?? null,
                    valorCentavos, motivo, revision: (anterior?.revision ?? 0) + 1 });
                return { id };
            }
            if (accion === "importarCuentas") {
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 facturas por lote.");
                const proveedores = await listar("TBL_COMPRAS_PROVEEDORES");
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
                const nombresEmpresa = [empresaId, config.empresaExcel,
                    empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
                    .filter(Boolean).map(pp_tesoreria_policy_1.normalizarEmpresaExcel);
                const documentos = new Map();
                for (const f of d.filas) {
                    (0, pp_tesoreria_policy_1.validarTesoreria)(nombresEmpresa.includes((0, pp_tesoreria_policy_1.normalizarEmpresaExcel)(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
                    const nit = String(f.nit ?? "").trim();
                    (0, pp_tesoreria_policy_1.validarTesoreria)(/^\d{5,15}$/.test(nit), "El documento debe ser texto de 5 a 15 dígitos, sin dígito de verificación.");
                    const candidatos = proveedores.filter((p) => String(p.nit).trim() === nit && p.activo !== false && p.estado !== "inactivo");
                    (0, pp_tesoreria_policy_1.validarTesoreria)(candidatos.length === 1, `Proveedor inexistente, duplicado o inactivo en Compras: ${nit}.`);
                    const concepto = conceptos.find((c) => c.id === f.conceptoId && c.tipo === "salida" && c.activo !== false);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(concepto, "Asigna un concepto de salida activo.");
                    const factura = (0, pp_tesoreria_policy_1.claveFactura)(f.factura);
                    const id = idDe(empresaId, nit, factura);
                    (0, pp_tesoreria_policy_1.validarTesoreria)(!documentos.has(id), `Factura duplicada en el lote: ${factura}.`);
                    documentos.set(id, { proveedorId: candidatos[0].id, proveedorNombre: candidatos[0].razonSocial,
                        nit, factura, vencimiento: (0, planeacion_policy_1.fecha)(f.vencimiento), saldoCentavos: (0, pp_tesoreria_policy_1.centavosTesoreria)(f.saldoCentavos),
                        conceptoId: concepto.id, centroCosto: String(f.centroCosto ?? "").trim().slice(0, 160),
                        estado: "pendiente", borradorId: "", origen: d.origen === "excel" ? "excel" : "manual" });
                }
                const existentes = await Promise.all([...documentos.keys()]
                    .map((id) => tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(id))));
                let creadas = 0;
                for (const [index, [id, datos]] of [...documentos.entries()].entries()) {
                    if (existentes[index].exists)
                        continue; // Nunca cambia saldos ni reservas históricas.
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, id, { ...datos, createdAt: admin.firestore.FieldValue.serverTimestamp() });
                    creadas++;
                }
                auditar({ creadas, omitidas: documentos.size - creadas, origen: d.origen === "excel" ? "excel" : "manual" });
                return { creadas, omitidas: documentos.size - creadas };
            }
            if (accion === "crearBorrador") {
                const ids = d.cuentaIds;
                (0, pp_tesoreria_policy_1.validarTesoreria)(Array.isArray(ids) && ids.length > 0 && ids.length <= 100 && new Set(ids).size === ids.length, "Selecciona hasta 100 facturas distintas.");
                const snapshots = await Promise.all(ids
                    .map((id) => tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(identificador(id)))));
                const cuentas = snapshots.filter((s) => s.data()?.empresaId === empresaId)
                    .map((s) => ({ ...s.data(), id: s.id }));
                const calculo = (0, pp_tesoreria_policy_1.seleccionarCuentas)(ids, cuentas, d.periodo);
                const conceptos = await listar(pp_tesoreria_policy_1.TESORERIA_TABLAS.conceptos);
                const proveedores = await listar("TBL_COMPRAS_PROVEEDORES");
                (0, pp_tesoreria_policy_1.validarTesoreria)(cuentas.every((c) => conceptos.some((v) => v.id === c.conceptoId && v.activo !== false && v.tipo === "salida") &&
                    proveedores.some((p) => p.id === c.proveedorId && p.activo !== false && p.estado !== "inactivo")), "Hay conceptos o proveedores inactivos; revisa las facturas antes de reservar.");
                const nombre = texto(d.nombre);
                (0, pp_tesoreria_policy_1.validarTesoreria)(["Bancolombia", "Bogotá", "BBVA"].includes(d.banco), "Selecciona el banco de salida.");
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc();
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores, ref.id, { ...calculo, nombre, banco: d.banco, estado: "borrador",
                    creadoPor: userId, createdAt: admin.firestore.FieldValue.serverTimestamp() });
                for (const s of snapshots)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, s.id, { estado: "reservada", borradorId: ref.id });
                auditar({ documentoId: ref.id, ...calculo });
                return { id: ref.id };
            }
            if (accion === "anularBorrador") {
                const id = identificador(d.id);
                const ref = db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores).doc(id);
                const borrador = (await tx.get(ref)).data();
                (0, pp_tesoreria_policy_1.validarTesoreria)(borrador?.empresaId === empresaId && borrador.estado === "borrador", "Borrador ajeno, inexistente o ya anulado.");
                const cuentas = await Promise.all(borrador.cuentaIds
                    .map((v) => tx.get(db.collection(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas).doc(v))));
                (0, pp_tesoreria_policy_1.validarTesoreria)(cuentas.every((s) => s.data()?.empresaId === empresaId && s.data()?.borradorId === id), "La reserva cambió. Recarga antes de anular.");
                for (const c of cuentas)
                    guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.cuentas, c.id, { estado: "pendiente", borradorId: "" });
                guardar(pp_tesoreria_policy_1.TESORERIA_TABLAS.borradores, id, { estado: "anulada" });
                auditar({ documentoId: id });
                return { id };
            }
            throw new Error("Acción no implementada.");
        });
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
exports.ppTesoreriaOperar = functions.region("us-central1").https.onCall(operarTesoreria);
