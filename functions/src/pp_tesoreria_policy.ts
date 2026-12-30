import {appsDeEmpresa, raizEsDeEmpresa} from "./apps_por_empresa";
import {cuentaInhabilitada, empresasSeleccionables, inhabilitadaEn} from "./acceso";

export type TesoreriaDato = Record<string, any>;
export const TESORERIA_APP = "planillaspagodashboard";
export const TESORERIA_TABLAS = {
  conceptos: "TBL_PP_CONCEPTOS", presupuesto: "TBL_PP_PRESUPUESTO",
  cuentas: "TBL_PP_CXP", borradores: "TBL_PP_BORRADORES",
  auditoria: "TBL_PP_TESORERIA_AUDITORIA", config: "TBL_PP_TESORERIA_CONFIG",
  anticipos: "TBL_PP_TESORERIA_ANTICIPOS",
  entradas: "TBL_PP_TESORERIA_ENTRADAS",
  bancos: "TBL_PP_TESORERIA_BANCOS",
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
  return ["tesoreria", "auditoria", "gerencia", "admin_doc", "socio"].includes(rol) ? rol : "";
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

// Acciones operativas de Tesorería: terceros, cartera, planillas, pagos y avisos.
export const ACCIONES_OPERACION = ["importarCuentas", "crearBorrador", "anularBorrador",
  "guardarTercero", "leerRut", "crearPlanilla", "editarPlanilla", "anularPlanilla",
  "prepararFirma", "vincularFirma", "devolverBorrador", "confirmarPago", "enviarAvisosPago",
  "registrarAnticipo", "importarAnticipos", "cruzarAnticipo", "completarDesdeRut", "asignarCentroCosto", "guardarBanco",
  "subirAnexoPlanilla", "quitarAnexoPlanilla"];

// Lo mínimo para calcular el Resumen: sin terceros, facturas, bancos ni firmas.
export function proyectarSocio(d: TesoreriaDato): TesoreriaDato {
  const solo = (filas: unknown, campos: string[]) => (Array.isArray(filas) ? filas : []).map((f: TesoreriaDato) =>
    Object.fromEntries(campos.filter((c) => f[c] !== undefined).map((c) => [c, f[c]])));
  return {nivel: "socio", empresaNombre: d.empresaNombre, hoy: d.hoy, config: {},
    puedeEditarPresupuesto: false, puedeRegistrarEjecutado: false, puedeOperar: false,
    puedeEliminar: false, verNumeroCuenta: false, cuentasActualizadasEn: d.cuentasActualizadasEn ?? null,
    conceptos: solo(d.conceptos, ["id", "codigo", "nombre", "tipo", "activo"]),
    presupuesto: solo(d.presupuesto, ["conceptoId", "periodo", "valorCentavos", "ejecutadoCentavos"]),
    entradas: solo(d.entradas, ["conceptoId", "fecha", "valorCentavos"]),
    cuentas: solo(d.cuentas, ["estado", "saldoCentavos", "vencimiento"]),
    borradores: (d.borradores ?? []).map((p: TesoreriaDato) => ({
      ...solo([p], ["estado", "estadoVisible", "fecha", "fechaFirmaGerencia", "fechaPago"])[0],
      lineas: solo(p.lineas, ["conceptoId", "valorCentavos"])}))};
}

// Borrado de datos (pruebas): solo Desarrollo, también con la operación apagada.
export const TIPOS_ELIMINABLES = ["concepto", "presupuesto", "cuenta", "planilla", "anticipo", "tercero"];

export function permisoTesoreria(nivel: string, accion: string, operacionHabilitada = false,
  gerenciaAutorizada = false): boolean {
  if (!nivel || (!operacionHabilitada && nivel !== "desarrollador" && !gerenciaAutorizada)) return false;
  // Socio solo consulta el Resumen, aunque además tenga el rol de Gerencia general.
  if (nivel === "socio") return ["cargar", "resumenPdf"].includes(accion);
  if (["cargar", "detalleAvisosFirma", "verAnexoPlanilla", "resumenPdf"].includes(accion)) return ["tesoreria", "auditoria", "gerencia", "admin_doc", "desarrollador"].includes(nivel);
  if (accion === "configurar" || accion === "eliminar") return nivel === "desarrollador";
  if (["guardarConcepto", "guardarPresupuesto"].includes(accion)) return nivel === "desarrollador" || gerenciaAutorizada;
  // El ejecutado manual (ingresos recibidos y pagos fuera de planilla) lo
  // registra quien opera la caja; Gerencia autorizada también puede corregirlo.
  if (["guardarEjecutado", "registrarEntrada"].includes(accion)) {
    return ["tesoreria", "admin_doc", "desarrollador"].includes(nivel) || gerenciaAutorizada;
  }
  if (ACCIONES_OPERACION.includes(accion)) return ["tesoreria", "admin_doc", "desarrollador"].includes(nivel);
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

// ─── Centros de costo ────────────────────────────────────────────────────────

// Mismo maestro de la empresa (TBL_CENTROS_COSTOS); Tesorería solo lo consulta.
export function proyectarCentros(docs: TesoreriaDato[]): TesoreriaDato[] {
  return docs.map((c) => {
    const codigo = String(c.codigo ?? "").trim();
    return {id: String(c.id), centroId: String(c.centroId ?? c.id).trim(), codigo,
      nombre: String(c.nombre || c.descripcion || codigo || c.id).trim(),
      activo: c.enabled !== false && c.activo !== false};
  }).sort((a, b) => a.nombre.localeCompare(b.nombre, "es"));
}

// Reconoce un centro escrito en el Excel por nombre o código. Si dos centros
// coinciden no se adivina: la factura conserva el texto del archivo.
export function resolverCentro(valor: unknown, centros: TesoreriaDato[]): TesoreriaDato | undefined {
  const v = normalizarEmpresaExcel(valor);
  if (!v) return undefined;
  const candidatos = centros.filter((c) => c.activo && [c.id, c.centroId, c.codigo, c.nombre,
    `${c.codigo} - ${c.nombre}`].some((x) => normalizarEmpresaExcel(x) === v));
  return candidatos.length === 1 ? candidatos[0] : undefined;
}

// ─── Terceros ────────────────────────────────────────────────────────────────

export const TIPOS_DOCUMENTO = ["NIT", "CC", "CE", "PA"] as const;
export const TIPOS_CUENTA: Record<string, string> = {"1": "Corriente", "2": "Ahorros", "3": "Depósito electrónico"};
export const BANCOS_EMISORES = ["Bancolombia", "Bogotá", "BBVA", "Davivienda"];

// Dígito de verificación de la DIAN para un NIT (módulo 11 con los pesos
// oficiales 3, 7, 13, … 71 desde la derecha). 800197268 → 4; 890903938 → 8.
export function digitoVerificacionNit(nit: unknown): string {
  const s = String(nit ?? "").trim();
  validarTesoreria(/^\d{1,15}$/.test(s), "El NIT debe tener solo dígitos, sin puntos ni dígito de verificación.");
  const pesos = [3, 7, 13, 17, 19, 23, 29, 37, 41, 43, 47, 53, 59, 67, 71];
  let suma = 0;
  for (let i = 0; i < s.length; i++) suma += Number(s[s.length - 1 - i]) * pesos[i];
  const r = suma % 11;
  return String(r > 1 ? 11 - r : r);
}

// NIT calcula el dígito; cédulas, extranjería y pasaporte llevan 0.
export function digitoTercero(tipoDocumento: string, documento: string): string {
  return tipoDocumento === "NIT" ? digitoVerificacionNit(documento) : "0";
}

// Código del banco para el tipo de documento: 2 = NIT, 1 = persona natural.
export function tipoIdBanco(tipoDocumento: string): string {
  return tipoDocumento === "NIT" ? "2" : "1";
}

// Tipo de documento semántico de un beneficiario histórico sin ese dato.
export function tipoDocumentoDe(b: TesoreriaDato): string {
  const t = String(b.tipoDocumento ?? "").toUpperCase();
  if ((TIPOS_DOCUMENTO as readonly string[]).includes(t)) return t;
  return String(b.tipoId ?? "") === "2" ? "NIT" : "CC";
}

export function correoValido(v: unknown): boolean {
  const s = String(v ?? "").trim();
  return s.length <= 160 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(s);
}

export function codigoBanco(v: unknown): string {
  const s = String(v ?? "").trim();
  validarTesoreria(/^\d{1,4}$/.test(s) && Number(s) > 0, "Selecciona el banco del tercero.");
  return s.padStart(4, "0");
}

// Faltantes para pagar a un tercero desde Tesorería. Vacío = completo.
export function faltantesTercero(t: TesoreriaDato, opciones: {paraPago?: boolean} = {}): string[] {
  const f: string[] = [];
  if (!String(t.documento ?? "").trim()) f.push("Documento");
  if (!String(t.razonSocial ?? "").trim()) f.push("Nombre o razón social");
  if (!correoValido(t.correoPagos)) f.push("Correo de pagos");
  if (!String(t.bancoCodigo ?? "").replace(/0/g, "")) f.push("Banco");
  if (!TIPOS_CUENTA[String(t.tipoCuenta ?? "").replace(/^0+/, "")]) f.push("Tipo de cuenta");
  if (!String(t.numeroCuenta ?? "").trim()) f.push("Número de cuenta");
  if (opciones.paraPago) return f;
  if (!String(t.direccion ?? "").trim()) f.push("Dirección");
  if (!String(t.telefono ?? "").trim()) f.push("Teléfono");
  return f;
}

// ─── Liquidación de una línea de pago ────────────────────────────────────────

export const TIPOS_RETENCION = ["RETEFUENTE", "RETEIVA", "RETEICA", "OTRA"] as const;

// Una línea paga `bruto` (todo o parte del saldo de la factura: abono) y
// transfiere el neto: bruto menos retenciones y anticipo cruzado. El neto es
// lo que sale del banco y lo que suma al ejecutado del presupuesto.
export function liquidarLinea(input: {bruto: number; saldo?: number;
  retenciones?: unknown; anticipo?: unknown}): TesoreriaDato {
  const bruto = centavosTesoreria(input.bruto);
  if (input.saldo !== undefined) {
    validarTesoreria(bruto <= input.saldo, "El valor a pagar no puede superar el saldo de la factura.");
  }
  const entrada = Array.isArray(input.retenciones) ? input.retenciones : [];
  validarTesoreria(entrada.length <= 6, "Máximo seis retenciones por línea.");
  const retenciones = entrada.map((r: TesoreriaDato) => {
    const tipo = String(r?.tipo ?? "").toUpperCase();
    validarTesoreria((TIPOS_RETENCION as readonly string[]).includes(tipo), "Tipo de retención inválido.");
    return {tipo, valorCentavos: centavosTesoreria(r?.valorCentavos)};
  });
  const retencionesCentavos = sumarCentavos(retenciones.map((r) => r.valorCentavos));
  const anticipoCentavos = input.anticipo === undefined || input.anticipo === null || input.anticipo === 0
    ? 0 : centavosTesoreria(input.anticipo);
  const neto = bruto - retencionesCentavos - anticipoCentavos;
  validarTesoreria(neto > 0, "Las retenciones y el anticipo no pueden igualar ni superar el valor a pagar. " +
    "Para saldar una factura solo con un anticipo, usa «Cruzar anticipo» en Cuentas por pagar.");
  return {brutoCentavos: bruto, retenciones, retencionesCentavos, anticipoCentavos, valorCentavos: neto,
    esAbono: input.saldo !== undefined && bruto < input.saldo};
}

// Saldo de un anticipo que todavía no está reservado en planillas.
export function disponibleAnticipo(a: TesoreriaDato, excepto = ""): number {
  const reservas = a.reservas && typeof a.reservas === "object" ? a.reservas : {};
  const reservado = Object.entries(reservas)
    .filter(([id]) => id !== excepto).reduce((s, [, v]) => s + Number(v ?? 0), 0);
  return Math.max(0, Number(a.saldoCentavos ?? 0) - reservado);
}

// Reparte un cruce entre los anticipos abiertos del tercero, del más antiguo
// al más reciente. Devuelve [{id, valorCentavos}] o falla si no alcanza.
export function asignarAnticipos(anticipos: TesoreriaDato[], nit: string, monto: number,
  usados: Map<string, number> = new Map()): Array<{id: string; valorCentavos: number}> {
  if (monto <= 0) return [];
  const abiertos = anticipos.filter((a) => a.nit === nit && a.estado !== "anulado")
    .sort((a, b) => String(a.fecha ?? "").localeCompare(String(b.fecha ?? "")) || String(a.id).localeCompare(String(b.id)));
  const salida: Array<{id: string; valorCentavos: number}> = [];
  let falta = monto;
  for (const a of abiertos) {
    const libre = disponibleAnticipo(a) - (usados.get(a.id) ?? 0);
    if (libre <= 0) continue;
    const toma = Math.min(libre, falta);
    salida.push({id: a.id, valorCentavos: toma});
    usados.set(a.id, (usados.get(a.id) ?? 0) + toma);
    falta -= toma;
    if (falta === 0) break;
  }
  validarTesoreria(falta === 0, `El tercero ${nit} no tiene anticipos disponibles por ese valor.`);
  return salida;
}

// ─── Conceptos ───────────────────────────────────────────────────────────────

// Mayúscula sostenida, sin espacios sobrantes.
export function nombreConcepto(v: unknown): string {
  const s = String(v ?? "").normalize("NFC").replace(/\s+/g, " ").trim().toLocaleUpperCase("es-CO");
  validarTesoreria(s.length > 0 && s.length <= 80, "Escribe el nombre del concepto (máximo 80 caracteres).");
  return s;
}

// E01, E02… para entradas y S01, S02… para salidas; ignora códigos históricos.
export function siguienteCodigoConcepto(tipo: string, codigos: string[]): string {
  const prefijo = tipo === "entrada" ? "E" : "S";
  const patron = new RegExp(`^${prefijo}(\\d+)$`);
  const usados = new Set(codigos.flatMap((c) => {
    const x = patron.exec(String(c ?? "").trim().toUpperCase());
    return x ? [Number(x[1])] : [];
  }));
  let libre = 1;
  while (usados.has(libre)) libre++;
  return `${prefijo}${String(libre).padStart(2, "0")}`;
}

// ─── Planillas ───────────────────────────────────────────────────────────────

export function siguienteNumeroPlanilla(planillas: TesoreriaDato[]): number {
  return planillas.reduce((m, p) => Math.max(m, Number.isSafeInteger(p.numero) ? p.numero : 0), 0) + 1;
}

// Estado visible de una planilla de Tesorería según su circuito de firmas.
export function estadoPlanilla(p: TesoreriaDato, firmaEstado = ""): string {
  if (["anulada", "pagada", "borrador", "aprobada_pago", "rechazada"].includes(p.estado)) return p.estado;
  if (firmaEstado === "firmada") return "aprobada_pago";
  if (["rechazada", "anulada"].includes(firmaEstado)) return "rechazada";
  return "en_firma";
}

// Solo una planilla aprobada para pago (firmada) o pagada no se puede anular.
export function planillaAnulable(estado: string): boolean {
  return ["borrador", "en_firma", "rechazada"].includes(estado);
}

export function fechaIso(v: unknown, mensaje = "Fecha inválida (AAAA-MM-DD)."): string {
  const s = String(v ?? "").trim();
  validarTesoreria(/^20\d{2}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/.test(s) &&
    !Number.isNaN(Date.parse(`${s}T00:00:00Z`)), mensaje);
  return s;
}

// Edad de cartera: días vencidos desde el vencimiento (negativo = corriente).
export function edadCartera(vencimiento: string, hoy: string): string {
  const dias = Math.round((Date.parse(`${hoy}T00:00:00Z`) - Date.parse(`${vencimiento}T00:00:00Z`)) / 86400000);
  if (Number.isNaN(dias) || dias <= 0) return "CORRIENTE";
  if (dias <= 10) return "1-10 DÍAS";
  if (dias <= 20) return "11-20 DÍAS";
  if (dias <= 30) return "21-30 DÍAS";
  if (dias <= 60) return "31-60 DÍAS";
  return "MÁS DE 60 DÍAS";
}

// Fecha AAAA-MM-DD en Bogotá (UTC-5, sin horario de verano).
export function hoyBogota(ahora = new Date()): string {
  return new Date(ahora.getTime() - 5 * 3600000).toISOString().slice(0, 10);
}

// Resumen del presupuesto de un mes con corte a una fecha.
// Ejecutado al corte de la firma de Gerencia. Planillas históricas pagadas
// sin fecha de firma conservan la fecha de pago como referencia.
export function resumenPresupuesto(input: {
  periodo: string; corte: string; conceptos: TesoreriaDato[];
  presupuesto: TesoreriaDato[]; planillas: TesoreriaDato[]; entradas?: TesoreriaDato[];
}): TesoreriaDato {
  const filas = new Map<string, TesoreriaDato>();
  for (const c of input.conceptos) {
    filas.set(c.id, {conceptoId: c.id, codigo: c.codigo, nombre: c.nombre, tipo: c.tipo,
      activo: c.activo !== false, presupuesto: 0, ejecutado: 0, reservado: 0});
  }
  for (const p of input.presupuesto.filter((x) => x.periodo === input.periodo)) {
    const f = filas.get(p.conceptoId);
    if (!f) continue;
    f.presupuesto += Number(p.valorCentavos ?? 0);
    f.ejecutado += Number(p.ejecutadoCentavos ?? 0);
  }
  for (const e of input.entradas ?? []) {
    if (!String(e.fecha).startsWith(input.periodo) || e.fecha > input.corte) continue;
    const f = filas.get(e.conceptoId);
    if (f?.tipo === "entrada") f.ejecutado += Number(e.valorCentavos ?? 0);
  }
  for (const pl of input.planillas) {
    const estado = pl.estadoVisible ?? estadoPlanilla(pl, pl.firmaEstado);
    const ejecutada = ["aprobada_pago", "pagada"].includes(estado);
    if (!ejecutada && estado !== "en_firma") continue;
    const fecha = String(ejecutada ? pl.fechaFirmaGerencia || (estado === "pagada" && pl.fechaPago) || pl.fecha || "" : pl.fecha ?? "");
    if (fecha.slice(0, 7) !== input.periodo || fecha > input.corte) continue;
    for (const l of Array.isArray(pl.lineas) ? pl.lineas : []) {
      const f = filas.get(l.conceptoId);
      if (!f) continue;
      if (ejecutada) f.ejecutado += Number(l.valorCentavos ?? 0);
      else f.reservado += Number(l.valorCentavos ?? 0);
    }
  }
  const total = (tipo: string, k: string) => [...filas.values()]
    .filter((f) => f.tipo === tipo).reduce((s, f) => s + f[k], 0);
  return {
    filas: [...filas.values()],
    entradas: {presupuesto: total("entrada", "presupuesto"), ejecutado: total("entrada", "ejecutado")},
    salidas: {presupuesto: total("salida", "presupuesto"), ejecutado: total("salida", "ejecutado"),
      reservado: total("salida", "reservado")},
  };
}
