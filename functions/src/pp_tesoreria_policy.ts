import {appsDeEmpresa, raizEsDeEmpresa} from "./apps_por_empresa";
import {cuentaInhabilitada, empresasSeleccionables, inhabilitadaEn} from "./acceso";

export type TesoreriaDato = Record<string, any>;
export const TESORERIA_APP = "planillaspagodashboard";
export const TESORERIA_TABLAS = {
  conceptos: "TBL_PP_CONCEPTOS", presupuesto: "TBL_PP_PRESUPUESTO",
  cuentas: "TBL_PP_CXP", borradores: "TBL_PP_BORRADORES",
  auditoria: "TBL_PP_TESORERIA_AUDITORIA", config: "TBL_PP_TESORERIA_CONFIG",
};

export function validarTesoreria(ok: unknown, mensaje: string): asserts ok {
  if (!ok) throw new Error(mensaje);
}

function desarrollo(u: TesoreriaDato): boolean {
  return u.desarrollador === true || u.developer === true ||
    [u.roleKey, u.roleId, u.role, u.rol].some((v) => typeof v === "string" &&
      /^(desarrollador|developer|superadmin|administrador_sistema|.*_(desarrollador|developer))$/.test(v));
}

// Misma autoridad de Desarrollo y rol por empresa que Planillas; nunca por nombre/cargo.
export function nivelTesoreria(u: TesoreriaDato, empresaId: string): string {
  if (cuentaInhabilitada(u) || inhabilitadaEn(u, empresaId) || u.empresasDetalle?.[empresaId]?.activo === false) return "";
  const b = u.empresasDetalle?.[empresaId] ?? {};
  const dev = desarrollo(u) || desarrollo(b);
  if (!empresasSeleccionables(u).includes(empresaId) && !desarrollo(u)) return "";
  if (dev) return "desarrollador";
  const rol = String(Object.prototype.hasOwnProperty.call(b, "rolPlanillas") ? b.rolPlanillas :
    raizEsDeEmpresa(u, empresaId) ? u.rolPlanillas ?? "" : "").trim().toLowerCase();
  const app = appsDeEmpresa(u, empresaId).some((a) => [TESORERIA_APP, "planillaspago", "planillas"].includes(a));
  // Compatibilidad histórica de Planillas. Admin neutraliza rol y vínculo al
  // revocar por cualquiera de sus tres caminos; un nivel vacío siempre manda.
  if (b.soloTalentoHumano === true || (!app && b.rolPlanillasId)) return "";
  return ["tesoreria", "auditoria", "gerencia", "admin_doc"].includes(rol) ? rol : "";
}

export function appTesoreriaHabilitada(registros: TesoreriaDato[], empresaId: string): boolean {
  const docs = registros.filter((d) => {
    const raw = String(d.appId ?? d.id.replace(`${empresaId}_`, "")).trim().toLowerCase();
    return [TESORERIA_APP, "planillaspago", "planillas"].includes(raw);
  });
  if (!docs.length) return true;
  const canonico = docs.find((d) => d.id === `${empresaId}_${TESORERIA_APP}`);
  const recientes = docs.filter((d) => d.updatedAt?.toMillis?.() != null)
    .sort((a, b) => b.updatedAt.toMillis() - a.updatedAt.toMillis());
  return (canonico ?? recientes[0] ?? docs.find((d) => d.enabled !== false) ?? docs[0]).enabled !== false;
}

export function gerenciaPresupuestoVigente(u: TesoreriaDato, empresaId: string,
  config: TesoreriaDato, rol: TesoreriaDato | undefined): boolean {
  const id = u.empresasDetalle?.[empresaId]?.rolGerenciaId;
  return !!id && id === config.gerenciaRolId && !!rol && rol.empresaId === empresaId &&
    rol.type === "module_role" && rol.moduleId === "gerenciadashboard" && rol.enabled === true &&
    appsDeEmpresa(u, empresaId).includes("gerenciadashboard");
}

export function permisoTesoreria(nivel: string, accion: string, operacionHabilitada = false,
  gerenciaAutorizada = false): boolean {
  if (!nivel || (!operacionHabilitada && nivel !== "desarrollador" && !gerenciaAutorizada)) return false;
  if (accion === "cargar") return ["tesoreria", "auditoria", "gerencia", "admin_doc", "desarrollador"].includes(nivel);
  if (accion === "configurar") return nivel === "desarrollador";
  if (["guardarConcepto", "guardarPresupuesto"].includes(accion)) return nivel === "desarrollador" || gerenciaAutorizada;
  if (["importarCuentas", "crearBorrador", "anularBorrador"].includes(accion)) return ["tesoreria", "admin_doc", "desarrollador"].includes(nivel);
  return false;
}

export function rolConfiguradoVigente(nivel: string, empresaId: string, rol: TesoreriaDato | undefined): boolean {
  return !!rol && rol.type === "module_role" && rol.empresaId === empresaId &&
    [TESORERIA_APP, "planillaspago", "planillas"].includes(rol.moduleId) &&
    rol.enabled === true && rol.baseRole === nivel;
}

export function centavosTesoreria(v: unknown, cero = false): number {
  validarTesoreria(typeof v === "number" && Number.isSafeInteger(v) && v >= (cero ? 0 : 1) && v <= 1e14,
    "El valor debe ser un entero de centavos válido, entre 0 y un billón de pesos.");
  return v;
}

export function periodoTesoreria(v: unknown): string {
  validarTesoreria(typeof v === "string" && /^20\d{2}-(0[1-9]|1[0-2])$/.test(v), "Período inválido (AAAA-MM).");
  return v;
}

export function claveFactura(v: unknown): string {
  const s = String(v ?? "").trim().toUpperCase().replace(/\s+/g, "");
  validarTesoreria(s.length > 0 && s.length <= 100, "Falta el número de factura o es demasiado largo.");
  return s;
}

export function sumarCentavos(valores: number[]): number {
  const total = valores.reduce((a, b) => a + centavosTesoreria(b, true), 0);
  validarTesoreria(Number.isSafeInteger(total) && total <= 1e14, "El total supera el límite permitido.");
  return total;
}

export function seleccionarCuentas(ids: string[], cuentas: TesoreriaDato[], periodo: string): TesoreriaDato {
  periodoTesoreria(periodo);
  validarTesoreria(Array.isArray(ids) && ids.length > 0 && ids.length <= 100 && new Set(ids).size === ids.length,
    "Selecciona entre 1 y 100 facturas distintas.");
  const seleccion = ids.map((id) => {
    const c = cuentas.find((f) => f.id === id);
    validarTesoreria(c && c.estado === "pendiente" && !c.borradorId, "Hay facturas ya reservadas, ajenas o inexistentes.");
    return c;
  });
  return {cuentaIds: ids, totalCentavos: sumarCentavos(seleccion.map((c) => c.saldoCentavos)),
    lineas: seleccion.map((c) => ({cuentaId: c.id, proveedorId: c.proveedorId,
      proveedorNombre: c.proveedorNombre, factura: c.factura, conceptoId: c.conceptoId,
      valorCentavos: c.saldoCentavos})), periodo};
}

export function normalizarEmpresaExcel(v: unknown): string {
  return String(v ?? "").trim().normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/\s+/g, " ");
}
