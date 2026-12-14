import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v1";
import {signedUserId, sha256} from "./security_policy";
import {fecha} from "./planeacion_policy";
import {TESORERIA_TABLAS as tablas, TesoreriaDato as Dato,
  validarTesoreria as exigir, nivelTesoreria, permisoTesoreria, centavosTesoreria,
  periodoTesoreria, claveFactura, normalizarEmpresaExcel, seleccionarCuentas,
  appTesoreriaHabilitada, rolConfiguradoVigente, gerenciaPresupuestoVigente} from "./pp_tesoreria_policy";

const texto = (v: unknown, max = 160): string => {
  exigir(typeof v === "string" && v.trim().length > 0 && v.length <= max && !v.includes("\u0000"), "Completa los campos de texto.");
  return v.trim();
};
const identificador = (v: unknown): string => {
  const s = texto(v); exigir(!s.includes("/") && !/^__.*__$/.test(s), "Identificador inválido."); return s;
};
const idDe = (...valores: string[]) => sha256(JSON.stringify(valores));

// Primera entrega en ejecución: presupuesto real y borradores; no registra pagos ni envía correos.
export async function operarTesoreria(raw: Dato, context: functions.https.CallableContext) {
  const userId = signedUserId(context);
  try {
    const empresaId = identificador(raw?.empresaId);
    const accion = texto(raw?.accion);
    const d: Dato = raw?.datos ?? {};
    const db = admin.firestore();
    return await db.runTransaction(async (tx) => {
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
      exigir(accion === "configurar" || appTesoreriaHabilitada(apps.docs.map((s) => ({...s.data(), id: s.id})), empresaId), "Planillas está deshabilitado en esta empresa.");
      const configRef = db.collection(tablas.config).doc(empresaId);
      const config = (await tx.get(configRef)).data() ?? {};
      const gerenteId = user.empresasDetalle?.[empresaId]?.rolGerenciaId;
      const gerente = gerenteId ? (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenteId)))).data() : undefined;
      const gerenciaAutorizada = gerenciaPresupuestoVigente(user, empresaId, config, gerente);
      if (!permisoTesoreria(nivel, accion, config.operacionHabilitada === true, gerenciaAutorizada)) {
        throw new functions.https.HttpsError("permission-denied", "Este espacio está en ejecución. Acceso inicial para Gerencia y Desarrollo; el presupuesto solo lo modifica Gerencia o Desarrollo.");
      }
      const listar = async (tabla: string): Promise<Dato[]> => {
        const s = await tx.get(db.collection(tabla).where("empresaId", "==", empresaId));
        return s.docs.map((doc) => ({...doc.data(), id: doc.id}));
      };
      const guardar = (tabla: string, id: string, datos: Dato) => tx.set(db.collection(tabla).doc(id), {
        ...datos, empresaId, actualizadoPor: userId, updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, {merge: true});
      const auditar = (datos: Dato) => tx.create(db.collection(tablas.auditoria).doc(), {
        empresaId, accion, actorId: userId, ...datos, createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      if (accion === "configurar") {
        exigir(typeof d.operacionHabilitada === "boolean", "Indica si se habilita la operación.");
        const empresaExcel = String(d.empresaExcel ?? "").trim();
        const gerenciaRolId = String(d.gerenciaRolId ?? config.gerenciaRolId ?? "").trim();
        if (gerenciaRolId) {
          const rol = (await tx.get(db.collection("TBL_ROLES").doc(identificador(gerenciaRolId)))).data();
          exigir(rol?.empresaId === empresaId && rol?.moduleId === "gerenciadashboard" &&
            rol?.type === "module_role" && rol?.enabled === true, "Selecciona un rol activo de Gerencia de esta empresa.");
        }
        exigir(empresaExcel.length <= 160, "El nombre de empresa en Excel es demasiado largo.");
        guardar(tablas.config, empresaId, {operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId});
        auditar({anterior: config, operacionHabilitada: d.operacionHabilitada, empresaExcel, gerenciaRolId});
        return {ok: true};
      }
      if (accion === "cargar") {
        const salida: Dato = {nivel, config, puedeEditarPresupuesto: nivel === "desarrollador" || gerenciaAutorizada};
        const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
        salida.nombresEmpresa = [empresaId, empresa.nombre, empresa.razonSocial, empresa.nombreCorto].filter(Boolean);
        for (const [key, tabla] of Object.entries(tablas)) {
          if (!["config", "auditoria"].includes(key)) salida[key] = await listar(tabla);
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
        exigir(["entrada", "salida"].includes(d.tipo), "Selecciona entrada o salida.");
        const existentes = (await listar(tablas.conceptos)).filter((c) => c.codigo === codigo);
        exigir(existentes.length <= 1, "El código está duplicado; consolídalo antes de editar.");
        const actual = existentes[0];
        if (actual) exigir(actual.tipo === d.tipo, "No se cambia el tipo de un concepto existente. Crea otro código.");
        const id = actual?.id ?? idDe(empresaId, codigo);
        guardar(tablas.conceptos, id, {codigo, nombre: texto(d.nombre), tipo: d.tipo, activo: d.activo !== false});
        auditar({documentoId: id, anterior: actual ?? null, codigo,
          nombre: d.nombre, tipo: d.tipo, activo: d.activo !== false});
        return {id};
      }
      if (accion === "guardarPresupuesto") {
        const conceptoId = identificador(d.conceptoId);
        const concepto = (await tx.get(db.collection(tablas.conceptos).doc(conceptoId))).data();
        exigir(concepto?.empresaId === empresaId && concepto.activo !== false, "Selecciona un concepto activo de esta empresa.");
        const periodo = periodoTesoreria(d.periodo);
        const valorCentavos = centavosTesoreria(d.valorCentavos, true);
        const motivo = texto(d.motivo, 1000);
        const id = idDe(empresaId, conceptoId, periodo);
        const anterior = (await tx.get(db.collection(tablas.presupuesto).doc(id))).data();
        exigir((anterior?.revision ?? 0) === d.revision, "El presupuesto cambió. Recarga antes de ajustar.");
        guardar(tablas.presupuesto, id, {conceptoId, periodo, valorCentavos,
          revision: (anterior?.revision ?? 0) + 1, motivo});
        auditar({documentoId: id, conceptoId, periodo, anteriorCentavos: anterior?.valorCentavos ?? null,
          valorCentavos, motivo, revision: (anterior?.revision ?? 0) + 1});
        return {id};
      }
      if (accion === "importarCuentas") {
        exigir(Array.isArray(d.filas) && d.filas.length > 0 && d.filas.length <= 150, "Carga entre 1 y 150 facturas por lote.");
        const proveedores = await listar("TBL_COMPRAS_PROVEEDORES");
        const conceptos = await listar(tablas.conceptos);
        const empresa = (await tx.get(db.collection("TBL_EMPRESAS").doc(empresaId))).data() ?? {};
        const nombresEmpresa = [empresaId, config.empresaExcel,
          empresa.nombre, empresa.razonSocial, empresa.nombreCorto]
          .filter(Boolean).map(normalizarEmpresaExcel);
        const documentos = new Map<string, Dato>();
        for (const f of d.filas) {
          exigir(nombresEmpresa.includes(normalizarEmpresaExcel(f.empresaOrigen)), "El Excel contiene otra empresa o un nombre sin vincular en Admin.");
          const nit = String(f.nit ?? "").trim();
          exigir(/^\d{5,15}$/.test(nit), "El documento debe ser texto de 5 a 15 dígitos, sin dígito de verificación.");
          const candidatos = proveedores.filter((p) => String(p.nit).trim() === nit && p.activo !== false && p.estado !== "inactivo");
          exigir(candidatos.length === 1, `Proveedor inexistente, duplicado o inactivo en Compras: ${nit}.`);
          const concepto = conceptos.find((c) => c.id === f.conceptoId && c.tipo === "salida" && c.activo !== false);
          exigir(concepto, "Asigna un concepto de salida activo.");
          const factura = claveFactura(f.factura);
          const id = idDe(empresaId, nit, factura);
          exigir(!documentos.has(id), `Factura duplicada en el lote: ${factura}.`);
          documentos.set(id, {proveedorId: candidatos[0].id, proveedorNombre: candidatos[0].razonSocial,
            nit, factura, vencimiento: fecha(f.vencimiento), saldoCentavos: centavosTesoreria(f.saldoCentavos),
            conceptoId: concepto.id, centroCosto: String(f.centroCosto ?? "").trim().slice(0, 160),
            estado: "pendiente", borradorId: "", origen: d.origen === "excel" ? "excel" : "manual"});
        }
        const existentes = await Promise.all([...documentos.keys()]
          .map((id) => tx.get(db.collection(tablas.cuentas).doc(id))));
        let creadas = 0;
        for (const [index, [id, datos]] of [...documentos.entries()].entries()) {
          if (existentes[index].exists) continue; // Nunca cambia saldos ni reservas históricas.
          guardar(tablas.cuentas, id, {...datos, createdAt: admin.firestore.FieldValue.serverTimestamp()}); creadas++;
        }
        auditar({creadas, omitidas: documentos.size - creadas, origen: d.origen === "excel" ? "excel" : "manual"});
        return {creadas, omitidas: documentos.size - creadas};
      }
      if (accion === "crearBorrador") {
        const ids = d.cuentaIds;
        exigir(Array.isArray(ids) && ids.length > 0 && ids.length <= 100 && new Set(ids).size === ids.length, "Selecciona hasta 100 facturas distintas.");
        const snapshots = await Promise.all(ids
          .map((id: string) => tx.get(db.collection(tablas.cuentas).doc(identificador(id)))));
        const cuentas = snapshots.filter((s) => s.data()?.empresaId === empresaId)
          .map((s) => ({...s.data(), id: s.id}));
        const calculo = seleccionarCuentas(ids, cuentas, d.periodo);
        const conceptos = await listar(tablas.conceptos);
        const proveedores = await listar("TBL_COMPRAS_PROVEEDORES");
        exigir(cuentas.every((c: Dato) => conceptos.some((v) => v.id === c.conceptoId && v.activo !== false && v.tipo === "salida") &&
          proveedores.some((p) => p.id === c.proveedorId && p.activo !== false && p.estado !== "inactivo")),
        "Hay conceptos o proveedores inactivos; revisa las facturas antes de reservar.");
        const nombre = texto(d.nombre);
        exigir(["Bancolombia", "Bogotá", "BBVA"].includes(d.banco), "Selecciona el banco de salida.");
        const ref = db.collection(tablas.borradores).doc();
        guardar(tablas.borradores, ref.id, {...calculo, nombre, banco: d.banco, estado: "borrador",
          creadoPor: userId, createdAt: admin.firestore.FieldValue.serverTimestamp()});
        for (const s of snapshots) guardar(tablas.cuentas, s.id, {estado: "reservada", borradorId: ref.id});
        auditar({documentoId: ref.id, ...calculo});
        return {id: ref.id};
      }
      if (accion === "anularBorrador") {
        const id = identificador(d.id);
        const ref = db.collection(tablas.borradores).doc(id);
        const borrador = (await tx.get(ref)).data();
        exigir(borrador?.empresaId === empresaId && borrador.estado === "borrador", "Borrador ajeno, inexistente o ya anulado.");
        const cuentas = await Promise.all(borrador.cuentaIds
          .map((v: string) => tx.get(db.collection(tablas.cuentas).doc(v))));
        exigir(cuentas.every((s: FirebaseFirestore.DocumentSnapshot) => s.data()?.empresaId === empresaId && s.data()?.borradorId === id), "La reserva cambió. Recarga antes de anular.");
        for (const c of cuentas) guardar(tablas.cuentas, c.id, {estado: "pendiente", borradorId: ""});
        guardar(tablas.borradores, id, {estado: "anulada"}); auditar({documentoId: id});
        return {id};
      }
      throw new Error("Acción no implementada.");
    });
  } catch (error) {
    if (error instanceof functions.https.HttpsError) throw error;
    if (error instanceof Error && error.constructor === Error) throw new functions.https.HttpsError("failed-precondition", error.message);
    functions.logger.error("pp.tesoreria.error", {tipo: (error as any)?.code ?? "unknown"});
    throw new functions.https.HttpsError("internal", "No se pudo completar la operación. Recarga e intenta de nuevo.");
  }
}

export const ppTesoreriaOperar = functions.region("us-central1").https.onCall(operarTesoreria);
