"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.TESORERIA_TABLAS = exports.TESORERIA_APP = void 0;
exports.validarTesoreria = validarTesoreria;
exports.nivelTesoreria = nivelTesoreria;
exports.appTesoreriaHabilitada = appTesoreriaHabilitada;
exports.gerenciaPresupuestoVigente = gerenciaPresupuestoVigente;
exports.permisoTesoreria = permisoTesoreria;
exports.rolConfiguradoVigente = rolConfiguradoVigente;
exports.centavosTesoreria = centavosTesoreria;
exports.periodoTesoreria = periodoTesoreria;
exports.claveFactura = claveFactura;
exports.sumarCentavos = sumarCentavos;
exports.seleccionarCuentas = seleccionarCuentas;
exports.normalizarEmpresaExcel = normalizarEmpresaExcel;
const apps_por_empresa_1 = require("./apps_por_empresa");
const acceso_1 = require("./acceso");
exports.TESORERIA_APP = "planillaspagodashboard";
exports.TESORERIA_TABLAS = {
    conceptos: "TBL_PP_CONCEPTOS", presupuesto: "TBL_PP_PRESUPUESTO",
    cuentas: "TBL_PP_CXP", borradores: "TBL_PP_BORRADORES",
    auditoria: "TBL_PP_TESORERIA_AUDITORIA", config: "TBL_PP_TESORERIA_CONFIG",
};
function validarTesoreria(ok, mensaje) {
    if (!ok)
        throw new Error(mensaje);
}
function desarrollo(u) {
    return u.desarrollador === true || u.developer === true ||
        [u.roleKey, u.roleId, u.role, u.rol].some((v) => typeof v === "string" &&
            /^(desarrollador|developer|superadmin|administrador_sistema|.*_(desarrollador|developer))$/.test(v));
}
// Misma autoridad de Desarrollo y rol por empresa que Planillas; nunca por nombre/cargo.
function nivelTesoreria(u, empresaId) {
    if ((0, acceso_1.cuentaInhabilitada)(u) || (0, acceso_1.inhabilitadaEn)(u, empresaId) || u.empresasDetalle?.[empresaId]?.activo === false)
        return "";
    const b = u.empresasDetalle?.[empresaId] ?? {};
    const dev = desarrollo(u) || desarrollo(b);
    if (!(0, acceso_1.empresasSeleccionables)(u).includes(empresaId) && !desarrollo(u))
        return "";
    if (dev)
        return "desarrollador";
    const rol = String(Object.prototype.hasOwnProperty.call(b, "rolPlanillas") ? b.rolPlanillas :
        (0, apps_por_empresa_1.raizEsDeEmpresa)(u, empresaId) ? u.rolPlanillas ?? "" : "").trim().toLowerCase();
    const app = (0, apps_por_empresa_1.appsDeEmpresa)(u, empresaId).some((a) => [exports.TESORERIA_APP, "planillaspago", "planillas"].includes(a));
    // Compatibilidad histórica de Planillas. Admin neutraliza rol y vínculo al
    // revocar por cualquiera de sus tres caminos; un nivel vacío siempre manda.
    if (b.soloTalentoHumano === true || (!app && b.rolPlanillasId))
        return "";
    return ["tesoreria", "auditoria", "gerencia", "admin_doc"].includes(rol) ? rol : "";
}
function appTesoreriaHabilitada(registros, empresaId) {
    const docs = registros.filter((d) => {
        const raw = String(d.appId ?? d.id.replace(`${empresaId}_`, "")).trim().toLowerCase();
        return [exports.TESORERIA_APP, "planillaspago", "planillas"].includes(raw);
    });
    if (!docs.length)
        return true;
    const canonico = docs.find((d) => d.id === `${empresaId}_${exports.TESORERIA_APP}`);
    const recientes = docs.filter((d) => d.updatedAt?.toMillis?.() != null)
        .sort((a, b) => b.updatedAt.toMillis() - a.updatedAt.toMillis());
    return (canonico ?? recientes[0] ?? docs.find((d) => d.enabled !== false) ?? docs[0]).enabled !== false;
}
function gerenciaPresupuestoVigente(u, empresaId, config, rol) {
    const id = u.empresasDetalle?.[empresaId]?.rolGerenciaId;
    return !!id && id === config.gerenciaRolId && !!rol && rol.empresaId === empresaId &&
        rol.type === "module_role" && rol.moduleId === "gerenciadashboard" && rol.enabled === true &&
        (0, apps_por_empresa_1.appsDeEmpresa)(u, empresaId).includes("gerenciadashboard");
}
function permisoTesoreria(nivel, accion, operacionHabilitada = false, gerenciaAutorizada = false) {
    if (!nivel || (!operacionHabilitada && nivel !== "desarrollador" && !gerenciaAutorizada))
        return false;
    if (accion === "cargar")
        return ["tesoreria", "auditoria", "gerencia", "admin_doc", "desarrollador"].includes(nivel);
    if (accion === "configurar")
        return nivel === "desarrollador";
    if (["guardarConcepto", "guardarPresupuesto"].includes(accion))
        return nivel === "desarrollador" || gerenciaAutorizada;
    if (["importarCuentas", "crearBorrador", "anularBorrador"].includes(accion))
        return ["tesoreria", "admin_doc", "desarrollador"].includes(nivel);
    return false;
}
function rolConfiguradoVigente(nivel, empresaId, rol) {
    return !!rol && rol.type === "module_role" && rol.empresaId === empresaId &&
        [exports.TESORERIA_APP, "planillaspago", "planillas"].includes(rol.moduleId) &&
        rol.enabled === true && rol.baseRole === nivel;
}
function centavosTesoreria(v, cero = false) {
    validarTesoreria(typeof v === "number" && Number.isSafeInteger(v) && v >= (cero ? 0 : 1) && v <= 1e14, "El valor debe ser un entero de centavos válido, entre 0 y un billón de pesos.");
    return v;
}
function periodoTesoreria(v) {
    validarTesoreria(typeof v === "string" && /^20\d{2}-(0[1-9]|1[0-2])$/.test(v), "Período inválido (AAAA-MM).");
    return v;
}
function claveFactura(v) {
    const s = String(v ?? "").trim().toUpperCase().replace(/\s+/g, "");
    validarTesoreria(s.length > 0 && s.length <= 100, "Falta el número de factura o es demasiado largo.");
    return s;
}
function sumarCentavos(valores) {
    const total = valores.reduce((a, b) => a + centavosTesoreria(b, true), 0);
    validarTesoreria(Number.isSafeInteger(total) && total <= 1e14, "El total supera el límite permitido.");
    return total;
}
function seleccionarCuentas(ids, cuentas, periodo) {
    periodoTesoreria(periodo);
    validarTesoreria(Array.isArray(ids) && ids.length > 0 && ids.length <= 100 && new Set(ids).size === ids.length, "Selecciona entre 1 y 100 facturas distintas.");
    const seleccion = ids.map((id) => {
        const c = cuentas.find((f) => f.id === id);
        validarTesoreria(c && c.estado === "pendiente" && !c.borradorId, "Hay facturas ya reservadas, ajenas o inexistentes.");
        return c;
    });
    return { cuentaIds: ids, totalCentavos: sumarCentavos(seleccion.map((c) => c.saldoCentavos)),
        lineas: seleccion.map((c) => ({ cuentaId: c.id, proveedorId: c.proveedorId,
            proveedorNombre: c.proveedorNombre, factura: c.factura, conceptoId: c.conceptoId,
            valorCentavos: c.saldoCentavos })), periodo };
}
function normalizarEmpresaExcel(v) {
    return String(v ?? "").trim().normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/\s+/g, " ");
}
