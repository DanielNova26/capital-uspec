import {whatsappRuntime} from "./whatsapp_runtime";
/**
 * Servicio central de WhatsApp.
 *
 * Todas las integraciones (Correo, Compras y módulos futuros) resuelven aquí
 * la configuración de OpenWA por empresa. La API key se cifra en servidor y
 * nunca se devuelve al cliente.
 */
import * as functions from "firebase-functions/v1";
import {whatsappActivoParaRuta} from "./notification_catalog";
import * as admin from "firebase-admin";
import {appsDeEmpresa, raizEsDeEmpresa} from "./apps_por_empresa";
import {cuentaInhabilitada, inhabilitadaEn} from "./acceso";
import {CloudJob, dispatchWhatsApp, WHATSAPP_DAILY_LIMIT, WHATSAPP_DAILY_WARNING,
  WHATSAPP_QUEUE, WHATSAPP_USAGE, whatsappBudgetDay} from "./whatsapp_delivery";
import {correoAlertOmission} from "./correo_alert_policy";
import {CARTERA_CONFIG, CarteraSchedule, diaCartera, filasCartera, generarCarteraPdf, normalizarCarteraSchedule,
  pesosCartera} from "./pp_cartera_whatsapp";
import {hoyBogota, TESORERIA_TABLAS} from "./pp_tesoreria_policy";
import {RESUMEN_PDF_TEMPLATE} from "./pp_resumen_pdf";
import {
  createCipheriv,
  createDecipheriv,
  createHash,
  randomBytes,
} from "crypto";
import {
  applyWhatsAppBranding,
  loadCompanyNotificationBranding,
} from "./notification_branding";

const REGION = "us-central1";
const CONFIG_COLLECTION = "TBL_WHATSAPP_CONFIG";
const LIST_COLLECTION = "TBL_CORREO_LISTADOS";
const PURCHASE_NEW_SUPPLIER_ROUTE = "compras_nuevo_proveedor";
const ADMIN_CLOUD_TEST_TEMPLATE = {
  name: "hello_world",
  language: "en_US",
} as const;
const SUPPORTED_LIST_MODULES = new Set([
  "correo",
  "compras",
  "planillas_pago",
  "interventoria",
  "facturacion",
  "mantenimientodashboard",
]);
const SUPPORTED_ROUTES = new Map<string, string>([
  [PURCHASE_NEW_SUPPLIER_ROUTE, "compras"],
  ["planillas_tesoreria_auditoria", "planillas_pago"],
  ["planillas_tesoreria_borrador", "planillas_pago"],
  ["planillas_auditoria_gerencia", "planillas_pago"],
  ["planillas_gerencia_tesoreria", "planillas_pago"],
  ["interventoria_nueva_acta", "interventoria"],
  ["tesoreria_presupuesto_diario", "planillas_pago"],
  ["tesoreria_cartera_pdf", "planillas_pago"],
]);

interface WhatsAppMessageTemplateDefinition {
  label: string;
  moduleId: string;
  description: string;
  defaultText: string;
  placeholders: string[];
  variableInfo: Record<string, { label: string; sample: string }>;
  metaName: string;
  metaLanguage: string;
  metaCategory: "UTILITY";
  documentHeader?: boolean;
}

interface WhatsAppMessageTemplateConfig {
  text: string;
  enabled: boolean;
}

interface WhatsAppMetaTemplateState {
  id: string;
  name: string;
  language: string;
  category: string;
  status: string;
  bodyText: string;
  variableOrder: string[];
  headerFormat?: string;
  headerText?: string;
  revisionName?: string;
  revisionStatus?: string;
}

const MESSAGE_TEMPLATE_DEFINITIONS: Record<
  string,
  WhatsAppMessageTemplateDefinition
> = {
  correo_alerta: {
    label: "Alerta de correo",
    moduleId: "correo",
    description: "Se usa cuando un correo coincide con uno de los filtros.",
    defaultText: [
      "Hola {destinatario}.",
      "",
      "{icono} *{titulo}*",
      "Buzón: {proveedorIcono} {proveedor} · {buzon}",
      "Tipo: {tipo}",
      "Fecha: {fecha}",
      "Remitente: {remitente}",
      "Asunto: {asunto}",
      "",
      "Ingresa a To Do Gestión para revisar y gestionar este registro.",
    ].join("\n"),
    placeholders: [
      "destinatario",
      "icono",
      "titulo",
      "proveedorIcono",
      "proveedor",
      "buzon",
      "tipo",
      "fecha",
      "remitente",
      "asunto",
    ],
    variableInfo: {
      destinatario: { label: "Persona que recibe", sample: "Daniel" },
      icono: { label: "Emoji del filtro", sample: "⚖️" },
      titulo: { label: "Título de la regla", sample: "Nueva tutela" },
      proveedorIcono: { label: "Emoji del buzón", sample: "📧" },
      proveedor: { label: "Proveedor de correo", sample: "Gmail" },
      buzon: { label: "Buzón monitoreado", sample: "notificaciones@empresa.com" },
      tipo: { label: "Categoría detectada", sample: "Tutela" },
      fecha: { label: "Fecha del correo", sample: "08/09/2026, 10:30" },
      remitente: { label: "Correo remitente", sample: "entidad@ejemplo.gov.co" },
      asunto: { label: "Asunto recibido", sample: "Solicitud de información" },
    },
    metaName: "correo_alerta_v2",
    metaLanguage: "es",
    metaCategory: "UTILITY",
  },
  compras_nuevo_proveedor: {
    label: "Compras · nuevo proveedor",
    moduleId: "compras",
    description: "Se usa al registrar un proveedor que debe notificarse.",
    defaultText: [
      "📣 *Nuevo proveedor registrado*",
      "🏭 *Proveedor:* {proveedor}",
      "🪪 *NIT:* {nit}",
      "📦 *Categorías:* {categorias}",
      "🔎 Ingresa al módulo de Compras para consultar el expediente.",
    ].join("\n"),
    placeholders: ["proveedor", "nit", "categorias"],
    variableInfo: {
      proveedor: { label: "Razón social", sample: "Proveedor de ejemplo S.A.S." },
      nit: { label: "NIT del proveedor", sample: "900123456-7" },
      categorias: { label: "Categorías asignadas", sample: "Abarrotes, aseo" },
    },
    metaName: "compras_nuevo_proveedor",
    metaLanguage: "es",
    metaCategory: "UTILITY",
  },
  planilla_pago_actualizacion: {
    label: "Planillas de pago · actualización",
    moduleId: "planillas_pago",
    description: "Se usa al pasar una planilla a Auditoría o Gerencia.",
    defaultText: [
      "💵 *Actualización de planilla de pago*",
      "📄 Planilla: {planilla}",
      "✅ Estado: {estado}",
      "👤 Acción requerida: {accion}",
      "Ingresa al módulo de Planillas de Pago para continuar.",
    ].join("\n"),
    placeholders: ["planilla", "estado", "accion"],
    variableInfo: {
      planilla: { label: "Nombre de la planilla", sample: "Planilla septiembre 2026" },
      estado: { label: "Etapa completada", sample: "Firmada por Tesorería" },
      accion: { label: "Siguiente responsable", sample: "Revisión de Auditoría" },
    },
    metaName: "planilla_pago_actualizacion",
    metaLanguage: "en",
    metaCategory: "UTILITY",
  },
  tesoreria_presupuesto_diario: {
    label: "Tesorería · presupuesto diario",
    moduleId: "planillas_pago",
    description: "Se envía a las 8:00 a. m. con la ejecución del presupuesto del mes al día anterior.",
    defaultText: [
      "🏢 *{empresa}*",
      "💰 *Presupuesto de {periodo}* · corte {corte}",
      "📥 Entradas ejecutadas: {entradas}",
      "📤 Erogaciones ejecutadas: {salidas}",
      "📊 Resultado: {resultado}",
      "Ingresa a Tesorería para ver el detalle por concepto.",
    ].join("\n"),
    placeholders: ["empresa", "periodo", "corte", "entradas", "salidas", "resultado"],
    variableInfo: {
      empresa: { label: "Nombre de la empresa", sample: "UNIÓN TEMPORAL ALFA" },
      periodo: { label: "Mes del presupuesto", sample: "diciembre 2026" },
      corte: { label: "Fecha de corte", sample: "15/12/2026" },
      entradas: { label: "Entradas ejecutadas", sample: "$ 19.039.000" },
      salidas: { label: "Erogaciones ejecutadas", sample: "$ 10.735.000" },
      resultado: { label: "Superávit o déficit", sample: "Superávit $ 8.304.000" },
    },
    metaName: "tesoreria_presupuesto_diario",
    metaLanguage: "es",
    metaCategory: "UTILITY",
  },
  tesoreria_resumen_pdf: RESUMEN_PDF_TEMPLATE,
  tesoreria_cartera_pdf: {
    label: "Tesorería – informe de cartera (PDF)",
    moduleId: "planillas_pago",
    description: "Informe de cuentas por pagar de la empresa, adjunto en PDF.",
    defaultText: "🏢 *{empresa}*\n📊 Informe de cartera con corte {corte}.\nSaldo pendiente: {saldo}.\nConsulta el detalle en el PDF adjunto.",
    placeholders: ["empresa", "corte", "saldo"],
    variableInfo: {
      empresa: {label: "Empresa", sample: "UT ALFA"},
      corte: {label: "Fecha del informe", sample: "22/12/2026"},
      saldo: {label: "Saldo pendiente", sample: "$ 10.000.000"},
    },
    metaName: "tesoreria_cartera_pdf",
    metaLanguage: "es",
    metaCategory: "UTILITY",
    documentHeader: true,
  },
  interventoria_actividad: {
    label: "Interventoría · nueva acta",
    moduleId: "interventoria",
    description: "Se usa cuando se carga una nueva acta de Interventoría.",
    defaultText: [
      "🦺 *Nueva acta de Interventoría cargada*",
      "📍 Centro de costo: {centroCosto}",
      "📅 Fecha de visita: {fecha}",
      "🔎 Ingresa al módulo de Interventoría para revisar la información.",
    ].join("\n"),
    placeholders: ["centroCosto", "fecha"],
    variableInfo: {
      centroCosto: { label: "Centro de costo (subcentro)", sample: "Planta externa (Estación Soacha)" },
      fecha: { label: "Fecha de la visita", sample: "08/09/2026" },
    },
    metaName: "interventoria_actividad",
    metaLanguage: "es",
    metaCategory: "UTILITY",
  },
  facturacion_documento_rechazado: {
    label: "Facturación · documento rechazado",
    moduleId: "facturacion",
    description:
      "Se envía directamente al responsable del establecimiento cuando Facturación rechaza un documento.",
    defaultText: [
      "⚠️ *Documento rechazado en Facturación*",
      "📍 Establecimiento: {establecimiento}",
      "📄 Documento: {documento}",
      "🗓️ Periodo: {periodo}",
      "📝 Corrección requerida: {motivo}",
      "⏰ Fecha límite: {fechaLimite}",
      "Ingresa a tu tarea en la aplicación, reemplaza el archivo y envíalo nuevamente a revisión.",
    ].join("\n"),
    placeholders: [
      "establecimiento",
      "documento",
      "periodo",
      "motivo",
      "fechaLimite",
    ],
    variableInfo: {
      establecimiento: { label: "Establecimiento", sample: "Complejo Norte" },
      documento: { label: "Documento rechazado", sample: "Factura de servicios" },
      periodo: { label: "Periodo facturado", sample: "Agosto 2026" },
      motivo: { label: "Corrección requerida", sample: "Falta el soporte firmado." },
      fechaLimite: { label: "Fecha límite", sample: "23/09/2026" },
    },
    metaName: "facturacion_documento_rechazado",
    metaLanguage: "en",
    metaCategory: "UTILITY",
  },
};

export interface WhatsAppSendInput {
  telefono: string;
  chatId?: string;
  mensaje: string;
  empresaId: string;
  prioridad: string;
  metadata?: Record<string, unknown>;
  documento?: {id: string; nombre: string};
}

export interface WhatsAppSendResult {
  providerMessageId?: string;
  rawStatus: number;
  renderedMessage?: string;
  queued?: boolean;
  queueId?: string;
  reused?: boolean;
}

export interface WhatsAppRecipientCheck {
  registered: boolean;
  chatId?: string;
}

export interface WhatsAppProvider {
  readonly name: string;
  send(input: WhatsAppSendInput): Promise<WhatsAppSendResult>;
  checkRecipient?(telefono: string): Promise<WhatsAppRecipientCheck>;
  subirPdf?(bytes: Uint8Array, nombre: string): Promise<string>;
}

interface WhatsAppRuntimeConfig {
  empresaId: string;
  provider: string;
  baseUrl: string;
  apiKey: string;
  sessionId: string;
  wabaId: string;
  defaultCountryCode: string;
  enabled: boolean;
  modules: Record<string, boolean>;
  routes: Record<string, string>;
  branding: {
    showEmoji: boolean;
    showCompanyName: boolean;
  };
  messageTemplates: Record<string, WhatsAppMessageTemplateConfig>;
  metaTemplates: Record<string, WhatsAppMetaTemplateState>;
  source: "firestore" | "environment";
}

function db() {
  return admin.firestore();
}

function text(value: unknown): string {
  return (value ?? "").toString().trim();
}

function textList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.map(text).filter(Boolean);
}

function normalize(value: unknown): string {
  return text(value)
    .toLocaleLowerCase("es")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "");
}

function safeId(value: string): string {
  return value.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 480);
}

function normalizedMessageTemplates(
  value: unknown
): Record<string, WhatsAppMessageTemplateConfig> {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  const result: Record<string, WhatsAppMessageTemplateConfig> = {};
  for (const [rawKey, rawValue] of Object.entries(value)) {
    const key = normalize(rawKey);
    if (!MESSAGE_TEMPLATE_DEFINITIONS[key]) continue;
    const raw = rawValue && typeof rawValue === "object" &&
        !Array.isArray(rawValue) ? rawValue as Record<string, unknown> : {};
    const templateText = text(
      typeof rawValue === "string" ? rawValue : raw.text || raw.template
    ).slice(0, 4000);
    if (!templateText) continue;
    result[key] = {
      text: templateText,
      enabled: raw.enabled !== false,
    };
  }
  return result;
}

function normalizedMetaTemplates(
  value: unknown
): Record<string, WhatsAppMetaTemplateState> {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  const result: Record<string, WhatsAppMetaTemplateState> = {};
  for (const [rawKey, rawValue] of Object.entries(value)) {
    const key = normalize(rawKey);
    if (!MESSAGE_TEMPLATE_DEFINITIONS[key] || !rawValue ||
        typeof rawValue !== "object" || Array.isArray(rawValue)) continue;
    const raw = rawValue as Record<string, unknown>;
    result[key] = {
      id: text(raw.id),
      name: text(raw.name),
      language: text(raw.language),
      category: text(raw.category),
      status: text(raw.status).toUpperCase(),
      bodyText: text(raw.bodyText),
      variableOrder: textList(raw.variableOrder).map(normalize).filter(Boolean),
      headerFormat: text(raw.headerFormat),
      headerText: text(raw.headerText),
      revisionName: text(raw.revisionName),
      revisionStatus: text(raw.revisionStatus),
    };
  }
  return result;
}

function templateVariables(value: unknown): Record<string, string> {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  return Object.fromEntries(
    Object.entries(value as Record<string, unknown>)
      .map(([key, item]) => [normalize(key), text(item).slice(0, 1000)])
      .filter(([key]) => Boolean(key))
  );
}

function renderConfiguredMessage(
  input: WhatsAppSendInput,
  config: WhatsAppRuntimeConfig
): string {
  const templateKey = normalize(input.metadata?.templateKey);
  const configured = config.messageTemplates[templateKey];
  if (!templateKey || !configured?.enabled || !configured.text) {
    return input.mensaje.trim();
  }
  const variables = templateVariables(input.metadata?.templateVariables);
  return configured.text
    .replace(/\{([A-Za-z0-9_]+)\}/g, (_match, rawKey: string) =>
      variables[normalize(rawKey)] || ""
    )
    .split("\n")
    .map((line) => line.trimEnd())
    .filter((line, index, lines) => line || (index > 0 && lines[index - 1]))
    .join("\n")
    .trim();
}

function encryptionKey(): Buffer {
  const configured = text(
    process.env.WHATSAPP_CONFIG_ENCRYPTION_KEY ||
      process.env.CORREO_TOKEN_ENCRYPTION_KEY
  );
  if (!configured) throw new Error("WHATSAPP_CONFIG_ENCRYPTION_KEY_MISSING");
  try {
    const parsed = Buffer.from(configured, "base64");
    if (parsed.length === 32) return parsed;
  } catch (_) {
    // Se deriva una clave estable desde la contraseña configurada.
  }
  return createHash("sha256").update(configured).digest();
}

function encrypt(value: string): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", encryptionKey(), iv);
  const encrypted = Buffer.concat([cipher.update(value, "utf8"), cipher.final()]);
  const tag = cipher.getAuthTag();
  return [
    iv.toString("base64url"),
    tag.toString("base64url"),
    encrypted.toString("base64url"),
  ].join(".");
}

function decrypt(value: string): string {
  const [ivRaw, tagRaw, encryptedRaw] = text(value).split(".");
  if (!ivRaw || !tagRaw || !encryptedRaw) {
    throw new Error("WHATSAPP_CONFIG_CREDENTIAL_INVALID");
  }
  const decipher = createDecipheriv(
    "aes-256-gcm",
    encryptionKey(),
    Buffer.from(ivRaw, "base64url")
  );
  decipher.setAuthTag(Buffer.from(tagRaw, "base64url"));
  return Buffer.concat([
    decipher.update(Buffer.from(encryptedRaw, "base64url")),
    decipher.final(),
  ]).toString("utf8");
}

export function normalizePhone(value: unknown, countryCode: string): string {
  let digits = text(value).replace(/\D/g, "");
  if (!digits) return "";
  if (digits.startsWith("00")) digits = digits.slice(2);
  const prefix = countryCode.replace(/\D/g, "");
  if (prefix && digits.length === 10) digits = `${prefix}${digits}`;
  return digits;
}

function isDeveloper(user: admin.firestore.DocumentData): boolean {
  if (user.desarrollador === true || user.developer === true) return true;
  const roles = [
    user.roleKey,
    user.roleId,
    user.role,
    user.rol,
    user.tipoUsuario,
  ].map(normalize);
  return roles.some((role) =>
    [
      "desarrollador",
      "developer",
      "superadmin",
      "administrador_sistema",
    ].includes(role) ||
    role.endsWith("_desarrollador") ||
    role.endsWith("_developer")
  );
}

function belongsToEmpresa(
  user: admin.firestore.DocumentData,
  empresaId: string
): boolean {
  if (isDeveloper(user)) return true;
  if (textList(user.empresas).includes(empresaId)) return true;
  const detail = user.empresasDetalle;
  if (detail && typeof detail === "object" && !Array.isArray(detail)) {
    if (Object.prototype.hasOwnProperty.call(detail, empresaId)) return true;
  }
  return text(user.empresaId || user.empresa) === empresaId;
}

function companyDetail(
  user: admin.firestore.DocumentData,
  empresaId: string
): admin.firestore.DocumentData | null {
  const detail = user.empresasDetalle;
  if (!detail || typeof detail !== "object" || Array.isArray(detail)) {
    return null;
  }
  const scoped = detail[empresaId];
  return scoped && typeof scoped === "object" && !Array.isArray(scoped)
    ? scoped
    : null;
}

function roleIsAdmin(role: string): boolean {
  return [
    "administrador",
    "admin",
    "superadmin",
    "administrador_sistema",
  ].includes(role) || role.endsWith("_administrador") || role.endsWith("_admin");
}

function appIsAdminDashboard(appId: unknown): boolean {
  const app = normalize(appId);
  if (!app) return false;
  if (["admin", "admindashboard", "administracion", "administraciondashboard"].includes(app)) {
    return true;
  }
  const shortId = app
    .replace(/_?dashboard$/, "")
    .replace(/_?panel$/, "");
  return ["admin", "administracion"].includes(shortId);
}

function hasAdminAccess(
  user: admin.firestore.DocumentData,
  empresaId: string
): boolean {
  if (isDeveloper(user)) return true;
  const scoped = companyDetail(user, empresaId);
  // El Dashboard actual persiste el rol principal como roleKey/roleId dentro
  // de empresasDetalle. Conservamos también los nombres de campos antiguos
  // para no romper empresas creadas antes de la migración multiempresa.
  const roles = [
    scoped?.roleKey,
    scoped?.role_key,
    scoped?.roleId,
    scoped?.role,
    scoped?.rol,
    ...(raizEsDeEmpresa(user, empresaId) ? [
      user.roleKey, user.role_key, user.roleId, user.role,
      user.rol, user.tipoUsuario,
    ] : []),
  ].map(normalize);
  if (roles.some(roleIsAdmin)) return true;

  const appIds = appsDeEmpresa(user, empresaId);
  return appIds.some(appIsAdminDashboard);
}

/**
 * Identidad firmada por Auth v2; nunca acepta una cédula del payload.
 * @param {functions.https.CallableContext} context Sesión verificada por Firebase.
 * @return {string} Documento vinculado a la sesión, o vacío si no es válida.
 */
export function whatsappAdminUserId(
  context: functions.https.CallableContext
): string {
  const auth = context.auth;
  const id = auth?.token.userDocId;
  if (!auth || auth.token.authVersion !== 2 || typeof id !== "string" ||
      !id || id.length > 512 || id.includes("/")) return "";
  const expected = `todo_${createHash("sha256").update(id, "utf8").digest("hex")}`;
  return auth.uid === expected ? id : "";
}

/**
 * Usa la empresa activa y respeta la inhabilitación global y por empresa.
 * @param {admin.firestore.DocumentData} user Ficha del usuario autenticado.
 * @param {string} empresaId Empresa activa solicitada.
 * @return {boolean} Si conserva acceso administrativo en esa empresa.
 */
export function puedeAdministrarWhatsApp(
  user: admin.firestore.DocumentData,
  empresaId: string
): boolean {
  return !cuentaInhabilitada(user) && !inhabilitadaEn(user, empresaId) &&
    companyDetail(user, empresaId)?.activo !== false &&
    belongsToEmpresa(user, empresaId) && hasAdminAccess(user, empresaId);
}

async function requireWhatsAppAdmin(
  data: any,
  context: functions.https.CallableContext
): Promise<{ empresaId: string; userId: string }> {
  const empresaId = text(data?.empresaId);
  const userId = whatsappAdminUserId(context);
  if (!empresaId || !userId) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "Se requiere una sesión segura y empresa. Inicia sesión de nuevo."
    );
  }
  const userDoc = await db().collection("TBL_USUARIOS").doc(userId).get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "Usuario no encontrado.");
  }
  const user = userDoc.data() || {};
  if (!puedeAdministrarWhatsApp(user, empresaId)) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Solo Administración puede configurar WhatsApp."
    );
  }
  return { empresaId, userId: userDoc.id };
}

function envConfig(empresaId: string): WhatsAppRuntimeConfig {
  const provider = normalize(process.env.WHATSAPP_PROVIDER || "openwa");
  const cloudProvider = ["whatsapp_cloud", "cloud", "whatsappcloud"].includes(
    provider
  );
  return {
    empresaId,
    provider,
    baseUrl: text(process.env.WHATSAPP_API_BASE_URL).replace(/\/+$/, ""),
    apiKey: text(
      cloudProvider
        ? process.env.WHATSAPP_CLOUD_ACCESS_TOKEN
        : process.env.WHATSAPP_API_KEY
    ),
    sessionId: text(process.env.WHATSAPP_SESSION_ID),
    wabaId: text(process.env.WHATSAPP_WABA_ID),
    defaultCountryCode: text(
      process.env.WHATSAPP_DEFAULT_COUNTRY_CODE || "57"
    ).replace(/\D/g, ""),
    enabled: true,
    modules: {
      correo: true,
      compras: true,
      planillas_pago: false,
      interventoria: false,
      facturacion: true,
      mantenimientodashboard: false,
    },
    routes: {},
    branding: { showEmoji: true, showCompanyName: false },
    messageTemplates: {},
    metaTemplates: {},
    source: "environment",
  };
}

function normalizedModuleSwitches(value: unknown): Record<string, boolean> {
  const modules = value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
  return {
    correo: modules.correo !== false,
    compras: modules.compras !== false,
    planillas_pago: modules.planillas_pago === true,
    interventoria: modules.interventoria === true,
    facturacion: modules.facturacion !== false,
    mantenimientodashboard: modules.mantenimientodashboard === true,
  };
}

async function loadRuntimeConfig(
  empresaId: string
): Promise<WhatsAppRuntimeConfig> {
  const fallback = envConfig(empresaId);
  const forceEnvironmentCredentials = normalize(
    process.env.WHATSAPP_FORCE_ENV_CONFIG
  ) === "true";
  const snapshot = await db().collection(CONFIG_COLLECTION).doc(empresaId).get();
  if (!snapshot.exists) return fallback;
  const data = snapshot.data() || {};
  let apiKey = fallback.apiKey;
  const encrypted = text(data.apiKeyEncrypted);
  if (encrypted && !forceEnvironmentCredentials) {
    try {
      apiKey = decrypt(encrypted);
    } catch (error) {
      // Una clave de configuración puede haber sido cifrada antes de rotar la
      // clave de Functions. No debe dejar inoperable a Correo ni al panel:
      // se conserva la credencial segura de entorno mientras se guarda de
      // nuevo una API key válida desde Administración.
      console.error("WHATSAPP_CONFIG_CREDENTIAL_DECRYPT_ERROR", {
        message: error instanceof Error ? error.message : String(error),
        usingEnvironmentFallback: Boolean(fallback.apiKey),
      });
      apiKey = fallback.apiKey;
    }
  }
  const modules = normalizedModuleSwitches(data.modules);
  const routesRaw =
    data.routes && typeof data.routes === "object" ? data.routes : {};
  const brandingRaw = data.branding && typeof data.branding === "object" &&
      !Array.isArray(data.branding) ? data.branding : {};
  return {
    empresaId,
    provider: forceEnvironmentCredentials
      ? fallback.provider
      : normalize(data.provider || fallback.provider || "openwa"),
    baseUrl: text(
      forceEnvironmentCredentials ? fallback.baseUrl : data.baseUrl || fallback.baseUrl
    ).replace(/\/+$/, ""),
    apiKey: forceEnvironmentCredentials ? fallback.apiKey : apiKey,
    sessionId: text(
      forceEnvironmentCredentials ? fallback.sessionId : data.sessionId || fallback.sessionId
    ),
    wabaId: text(
      forceEnvironmentCredentials ? fallback.wabaId : data.wabaId || fallback.wabaId
    ),
    defaultCountryCode: text(
      data.defaultCountryCode || fallback.defaultCountryCode || "57"
    ).replace(/\D/g, ""),
    enabled: data.enabled !== false,
    modules,
    routes: Object.fromEntries(
      Object.entries(routesRaw)
        .map(([key, value]) => [normalize(key), text(value)])
        .filter(([, value]) => Boolean(value))
    ),
    branding: {
      showEmoji: brandingRaw.showEmoji !== false,
      showCompanyName: brandingRaw.showCompanyName === true,
    },
    messageTemplates: normalizedMessageTemplates(data.messageTemplates),
    metaTemplates: normalizedMetaTemplates(data.metaTemplates),
    source: "firestore",
  };
}

function assertRuntimeReady(
  config: WhatsAppRuntimeConfig,
  moduleId: string,
  ignoreModuleGate = false
) {
  if (!config.enabled) throw new Error("WHATSAPP_DISABLED");
  if (
    !ignoreModuleGate &&
    moduleId &&
    config.modules[normalize(moduleId)] !== true
  ) {
    throw new Error(`WHATSAPP_MODULE_DISABLED:${normalize(moduleId)}`);
  }
  if (!config.baseUrl || !config.apiKey) {
    throw new Error("WHATSAPP_NOT_CONFIGURED");
  }
  if (
    ["openwa", "openclaw_openwa"].includes(config.provider) &&
    !config.sessionId
  ) {
    throw new Error("WHATSAPP_OPENWA_SESSION_MISSING");
  }
}

class OpenWaProvider implements WhatsAppProvider {
  readonly name = "openwa";

  constructor(private readonly config: WhatsAppRuntimeConfig) {}

  async checkRecipient(telefono: string): Promise<WhatsAppRecipientCheck> {
    const phone = normalizePhone(
      telefono,
      this.config.defaultCountryCode
    );
    if (phone.length < 8) throw new Error("WHATSAPP_DESTINATION_INVALID");
    const response = await fetch(
      `${this.config.baseUrl}/sessions/${encodeURIComponent(
        this.config.sessionId
      )}/contacts/check/${encodeURIComponent(phone)}`,
      { headers: { "X-API-Key": this.config.apiKey } }
    );
    const rawText = await response.text();
    if (!response.ok) {
      throw new Error(
        `OPENWA_CONTACT_CHECK_${response.status}:${rawText.slice(0, 300)}`
      );
    }
    let payload: { exists?: unknown; whatsappId?: unknown } = {};
    try {
      payload = JSON.parse(rawText) as {
        exists?: unknown;
        whatsappId?: unknown;
      };
    } catch (_) {
      throw new Error("OPENWA_CONTACT_CHECK_INVALID_RESPONSE");
    }
    return {
      registered: payload.exists === true,
      chatId: text(payload.whatsappId) || undefined,
    };
  }

  async send(input: WhatsAppSendInput): Promise<WhatsAppSendResult> {
    if (input.metadata?.templateKey === "correo_alerta") {
      const session = await sessionState(this.config);
      if (!session.connected) throw new Error("WHATSAPP_SESSION_NOT_READY");
      const expiresAt = Number(input.metadata?.expiresAtMs);
      if (!Number.isFinite(expiresAt) || expiresAt <= Date.now()) {
        throw new Error("CORREO_ALERT_EXPIRED");
      }
    }
    const phone = normalizePhone(
      input.telefono,
      this.config.defaultCountryCode
    );
    if (phone.length < 8) throw new Error("WHATSAPP_DESTINATION_INVALID");
    const response = await fetch(
      `${this.config.baseUrl}/sessions/${encodeURIComponent(
        this.config.sessionId
      )}/messages/send-text`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-API-Key": this.config.apiKey,
        },
        body: JSON.stringify({
          chatId: input.chatId || `${phone}@c.us`,
          text: input.mensaje,
        }),
      }
    );
    const rawText = await response.text();
    if (!response.ok) {
      throw new Error(`OPENWA_${response.status}:${rawText.slice(0, 300)}`);
    }
    let payload: any = {};
    try {
      payload = JSON.parse(rawText);
    } catch (_) {
      // OpenWA puede confirmar con texto plano.
    }
    return {
      rawStatus: response.status,
      providerMessageId: text(
        payload?.id || payload?.messageId || payload?.data?.id
      ),
    };
  }
}

class GenericHttpWhatsAppProvider implements WhatsAppProvider {
  readonly name: string;

  constructor(private readonly config: WhatsAppRuntimeConfig) {
    this.name = config.provider || "http";
  }

  async send(input: WhatsAppSendInput): Promise<WhatsAppSendResult> {
    const response = await fetch(this.config.baseUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${this.config.apiKey}`,
      },
      body: JSON.stringify(input),
    });
    const rawText = await response.text();
    if (!response.ok) {
      throw new Error(`WHATSAPP_HTTP_${response.status}:${rawText.slice(0, 300)}`);
    }
    let payload: any = {};
    try {
      payload = JSON.parse(rawText);
    } catch (_) {
      // Un proveedor genérico puede responder texto plano.
    }
    return {
      rawStatus: response.status,
      providerMessageId: text(
        payload?.id || payload?.messageId || payload?.data?.id
      ),
    };
  }
}

/**
 * Valida el destino antes de adjuntar una credencial de Meta.
 * @param {string} value URL de mensajes configurada en servidor.
 * @return {URL} Endpoint oficial sin parámetros ni credenciales embebidas.
 */
export function metaMessagesUrl(value: string): URL {
  let url: URL;
  try {
    url = new URL(value);
  } catch (_) {
    throw new Error("WHATSAPP_CLOUD_URL_INVALID");
  }
  if (url.origin !== "https://graph.facebook.com" || url.username ||
      url.password || url.search || url.hash ||
      !/^\/v\d+\.\d+\/\d+\/messages\/?$/.test(url.pathname)) {
    throw new Error("WHATSAPP_CLOUD_URL_INVALID");
  }
  return url;
}

/** Envío directo por WhatsApp Cloud API de Meta. */
export class WhatsAppCloudProvider implements WhatsAppProvider {
  readonly name = "whatsapp_cloud";

  constructor(private readonly config: WhatsAppRuntimeConfig) {}

  async subirPdf(bytes: Uint8Array, nombre: string): Promise<string> {
    const url = metaMessagesUrl(this.config.baseUrl);
    url.pathname = url.pathname.replace(/\/messages\/?$/, "/media");
    const datos = new FormData();
    datos.set("messaging_product", "whatsapp");
    datos.set("type", "application/pdf");
    datos.set("file", new Blob([Uint8Array.from(bytes)], {type: "application/pdf"}), nombre);
    const respuesta = await fetch(url, {
      method: "POST", headers: {Authorization: `Bearer ${this.config.apiKey}`},
      body: datos, signal: AbortSignal.timeout(20000), redirect: "error",
    });
    if (!respuesta.ok) throw new Error(`WHATSAPP_CLOUD_MEDIA_${respuesta.status}`);
    const archivo = await respuesta.json() as {id?: string};
    if (!archivo.id) throw new Error("WHATSAPP_CLOUD_MEDIA_ID_MISSING");
    return archivo.id;
  }

  async send(input: WhatsAppSendInput): Promise<WhatsAppSendResult> {
    const destination = normalizePhone(
      input.telefono,
      this.config.defaultCountryCode
    );
    if (destination.length < 8 || destination.length > 15) {
      throw new Error("WHATSAPP_DESTINATION_INVALID");
    }
    const templateKey = normalize(input.metadata?.templateKey);
    const templateState = this.config.metaTemplates[templateKey];
    const definition = MESSAGE_TEMPLATE_DEFINITIONS[templateKey];
    const approvedTemplate = templateState?.status === "APPROVED"
      ? templateState
      : undefined;
    const explicitTemplate = text(input.metadata?.metaTemplateName);
    const configuredTemplate = explicitTemplate ||
      text(approvedTemplate?.name) || text(definition?.metaName);
    const language = text(input.metadata?.metaTemplateLanguage) ||
      text(approvedTemplate?.language) || text(definition?.metaLanguage) || "es";
    // Los avisos automáticos con clave conocida deben salir como plantilla.
    // Si la plantilla no existe en Meta, su error explícito queda auditado.
    const useTemplate = Boolean(explicitTemplate) || Boolean(definition);
    const templateVariables = (Array.isArray(input.metadata?.metaTemplateParameters)
      ? input.metadata!.metaTemplateParameters.map(text)
      : approvedTemplate && approvedTemplate.variableOrder.length === 0 ? [] : templateVariablesFromMetadata(
        input.metadata?.templateVariables,
        approvedTemplate?.variableOrder?.length
          ? approvedTemplate.variableOrder
          : definition?.placeholders || []
      )).map((value) => value.replace(/\s+/g, " ").trim() || "No informado");
    const components: Record<string, unknown>[] = [];
    if (definition?.documentHeader) {
      if (!input.documento || !approvedTemplate || approvedTemplate.headerFormat !== "DOCUMENT") {
        throw new Error("WHATSAPP_DOCUMENT_TEMPLATE_NOT_APPROVED");
      }
      components.push({type: "header", parameters: [{type: "document",
        document: {id: input.documento.id, filename: input.documento.nombre}}]});
    } else if (approvedTemplate?.headerFormat === "TEXT" && /\{\{1\}\}/.test(approvedTemplate.headerText || "")) {
      const company = text(input.metadata?.empresaNombreCorto).replace(/\s+/g, " ").slice(0, 60);
      if (!company) throw new Error("WHATSAPP_COMPANY_HEADER_MISSING");
      components.push({type: "header", parameters: [{type: "text", text: company}]});
    }
    if (templateVariables.length) {
      components.push({type: "body", parameters: templateVariables.map((value) => ({type: "text", text: value}))});
    }
    const body: Record<string, unknown> = input.documento && !definition?.documentHeader ? {
      messaging_product: "whatsapp",
      to: destination,
      type: "document",
      document: {id: input.documento.id, filename: input.documento.nombre, caption: input.mensaje.trim()},
    } : useTemplate
      ? {
        messaging_product: "whatsapp",
        to: destination,
        type: "template",
        template: {
          name: configuredTemplate,
          language: { code: language },
          ...(components.length ? {components} : {}),
        },
      }
      : {
        messaging_product: "whatsapp",
        to: destination,
        type: "text",
        text: { preview_url: false, body: input.mensaje.trim() },
      };
    const response = await fetch(metaMessagesUrl(this.config.baseUrl).toString(), {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${this.config.apiKey}`,
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(12000),
      redirect: "error",
    });
    const rawText = await response.text();
    if (!response.ok) {
      throw new Error(`WHATSAPP_CLOUD_${response.status}:${rawText.slice(0, 300)}`);
    }
    let payload: any = {};
    try {
      payload = JSON.parse(rawText);
    } catch (_) {/* respuesta vacía */}
    return {
      rawStatus: response.status,
      providerMessageId: text(payload?.messages?.[0]?.id || payload?.id || payload?.messageId),
    };
  }
}

function templateVariablesFromMetadata(
  value: unknown,
  order: string[] = []
): string[] {
  if (!value || typeof value !== "object" || Array.isArray(value)) return [];
  const variables = templateVariables(value);
  if (order.length) {
    return order.map((key) => variables[normalize(key)] || "No informado");
  }
  return Object.values(value as Record<string, unknown>).map(text).filter(Boolean);
}

class AuditedWhatsAppProvider implements WhatsAppProvider {
  readonly name: string;

  constructor(
    private readonly delegate: WhatsAppProvider,
    private readonly empresaId: string,
    private readonly moduleId: string,
    private readonly config: WhatsAppRuntimeConfig
  ) {
    this.name = delegate.name;
  }

  checkRecipient(telefono: string): Promise<WhatsAppRecipientCheck> {
    if (!this.delegate.checkRecipient) {
      return Promise.resolve({ registered: true });
    }
    return this.delegate.checkRecipient(telefono);
  }

  async subirPdf(bytes: Uint8Array, nombre: string): Promise<string> {
    if (!this.delegate.subirPdf) throw new Error("WHATSAPP_PDF_NO_SOPORTADO");
    return this.delegate.subirPdf(bytes, nombre);
  }

  async send(input: WhatsAppSendInput): Promise<WhatsAppSendResult> {
    const destination = text(input.telefono).replace(/\D/g, "");
    const branding = await loadCompanyNotificationBranding(this.empresaId);
    const renderedMessage = renderConfiguredMessage({
      ...input, metadata: {...input.metadata, templateVariables: {
        ...templateVariables(input.metadata?.templateVariables),
        empresa: templateVariables(input.metadata?.templateVariables).empresa || branding.shortName,
      }},
    }, this.config);
    const characterizedInput: WhatsAppSendInput = {
      ...input,
      telefono: normalizePhone(input.telefono, this.config.defaultCountryCode),
      mensaje: applyWhatsAppBranding(
        renderedMessage,
        branding,
        this.config.branding
      ),
      metadata: {
        ...(input.metadata || {}),
        ...(MESSAGE_TEMPLATE_DEFINITIONS[normalize(input.metadata?.templateKey)] ? {templateVariables: {
          ...templateVariables(input.metadata?.templateVariables),
          empresa: templateVariables(input.metadata?.templateVariables).empresa || branding.shortName,
        }} : {}),
        empresaNombreCorto: branding.shortName,
        empresaEmoji: branding.emoji,
        empresaColor: branding.color,
        mostrarEmojiEmpresa: this.config.branding.showEmoji,
        mostrarNombreEmpresa: this.config.branding.showCompanyName,
      },
    };
    const details = {
      moduleId: this.moduleId,
      provider: this.name,
      prioridad: input.prioridad,
      routeId: text(input.metadata?.routeId) || null,
      templateKey: text(input.metadata?.templateKey) || null,
      destinationLast4: destination.slice(-4),
    };
    try {
      const result = this.name === "whatsapp_cloud" ? await dispatchWhatsApp({
        store: db(), job: {empresaId: this.empresaId, moduleId: this.moduleId, input: characterizedInput},
        seal: encrypt, send: () => this.delegate.send(characterizedInput),
      }) : await this.delegate.send(characterizedInput);
      await notificarConsumoWhatsApp().catch(() => undefined);
      await this.safeAudit(result.queued ? "send_queued" : result.reused ? "send_reused" : "send_accepted", {
        ...details,
        providerStatus: result.rawStatus,
        providerMessageId: result.providerMessageId || null,
        queueId: result.queueId || null,
      });
      return { ...result, renderedMessage: characterizedInput.mensaje };
    } catch (error) {
      await this.safeAudit("send_failed", {
        ...details,
        error: error instanceof Error
          ? error.message.slice(0, 300)
          : String(error).slice(0, 300),
      });
      throw error;
    }
  }

  private async safeAudit(
    action: string,
    details: Record<string, unknown>
  ): Promise<void> {
    try {
      await audit({
        empresaId: this.empresaId,
        userId: "system",
        action,
        details,
      });
    } catch (error) {
      console.error("WHATSAPP_AUDIT_ERROR", error);
    }
  }
}

export async function createWhatsAppProvider(
  empresaId: string,
  moduleId: string,
  ignoreModuleGate = false,
  resolvedConfig?: WhatsAppRuntimeConfig
): Promise<WhatsAppProvider> {
  const config = resolvedConfig || await loadRuntimeConfig(empresaId);
  const normalizedModuleId = normalize(moduleId);
  assertRuntimeReady(config, normalizedModuleId, ignoreModuleGate);
  let provider: WhatsAppProvider;
  if (["openwa", "openclaw_openwa"].includes(config.provider)) {
    provider = new OpenWaProvider(config);
  } else if (
    ["whatsapp_cloud", "cloud", "whatsappcloud"].includes(config.provider)
  ) {
    provider = new WhatsAppCloudProvider(config);
  } else {
    provider = new GenericHttpWhatsAppProvider(config);
  }
  return new AuditedWhatsAppProvider(
    provider,
    empresaId,
    normalizedModuleId || "unknown",
    config
  );
}

// Alerta dentro de la app a Desarrollo, sin usar el canal de pago para avisar
// de su propio consumo. El ID diario evita duplicarla en ejecuciones paralelas.
async function notificarConsumoWhatsApp() {
  const day = whatsappBudgetDay(new Date());
  const ref = db().collection(WHATSAPP_USAGE).doc(day);
  const usage = await ref.get();
  if (Number(usage.get("attempts") || 0) < WHATSAPP_DAILY_WARNING || usage.get("warningNotified")) return;
  const people = await db().collection("TBL_USUARIOS").get();
  const developers = people.docs.filter((d) => isDeveloper(d.data()) && !cuentaInhabilitada(d.data()));
  for (const person of developers) {
    const notification = db().collection("TBL_NOTIFICACIONES").doc(person.id)
      .collection("notifications").doc(`whatsapp_consumo_${day}`);
    await db().runTransaction(async (tx) => {
      if ((await tx.get(notification)).exists) return;
      tx.create(notification, {id: notification.id, title: "Consumo diario de WhatsApp",
        description: `Se alcanzaron ${WHATSAPP_DAILY_WARNING} intentos. El máximo global es ${WHATSAPP_DAILY_LIMIT}.`,
        type: "whatsapp_consumo", module: "admin", read: false,
        empresaId: text(person.get("empresaId")), createdAt: admin.firestore.FieldValue.serverTimestamp()});
    });
  }
  if (developers.length) await ref.set({warningNotified: true}, {merge: true});
}

// Solo permite actualizar la trazabilidad que el servidor adjuntó al crear
// el aviso, dentro de la misma empresa; nunca acepta una ruta desde un callable.
async function actualizarOrigenCola(job: CloudJob, state: string, result?: WhatsAppSendResult) {
  const path = text(job.input.metadata?.deliveryRecordPath);
  if (!/^(TBL_CORREO_ALERTAS|TBL_FAC_REVISIONES|TBL_LLAMADOS_ATENCION)\/[^/]+$/.test(path) &&
      !/^TBL_MANTENIMIENTO_ORDENES\/[^/]+\/enviosPdf\/[^/]+$/.test(path)) return;
  const ref = db().doc(path);
  const companyRef = path.startsWith("TBL_MANTENIMIENTO_ORDENES/") ? ref.parent.parent! : ref;
  const owner = await companyRef.get();
  if (!owner.exists || owner.get("empresaId") !== job.empresaId) return;
  const now = admin.firestore.FieldValue.serverTimestamp();
  const accepted = state === "accepted";
  const fields = path.startsWith("TBL_FAC_REVISIONES/") ? {
    whatsappEstado: accepted ? "enviado" : state, whatsappActualizadoAt: now,
  } : path.startsWith("TBL_LLAMADOS_ATENCION/") ? {
    "avisoCitacion.whatsapp": accepted ? "enviado" : state,
  } : {estado: accepted ? path.startsWith("TBL_CORREO_ALERTAS/") ? "aceptado" : "enviado" : state,
    providerMessageId: result?.providerMessageId || null, updatedAt: now,
    ...(accepted ? {sentAt: now} : {})};
  await ref.update(fields);
}

// Una retirada de empresa posterior al encolado también retira al destinatario.
export function puedeRecibirPendiente(user: admin.firestore.DocumentData, empresaId: string): boolean {
  return !cuentaInhabilitada(user) && !inhabilitadaEn(user, empresaId) &&
    companyDetail(user, empresaId)?.activo !== false && belongsToEmpresa(user, empresaId);
}

async function personaPuedeRecibir(personId: string, empresaId: string): Promise<boolean> {
  if (!personId) return true; // Contacto manual expresamente autorizado en la libreta.
  let person = await db().collection("TBL_USUARIOS").doc(personId).get();
  if (!person.exists) {
    const historical = await db().collection("TBL_USUARIOS").where("cedula", "==", personId).limit(5).get();
    const enabled = historical.docs.find((d) => puedeRecibirPendiente(d.data(), empresaId));
    if (enabled) person = enabled;
  }
  return person.exists && puedeRecibirPendiente(person.data()!, empresaId);
}

async function validarPendiente(job: CloudJob, config: WhatsAppRuntimeConfig): Promise<boolean> {
  if (!config.enabled || config.modules[job.moduleId] !== true) return false;
  assertRuntimeReady(config, job.moduleId);
  if (!isCloudProvider(config.provider)) return false;
  const metadata = job.input.metadata || {};
  const listId = text(metadata.listadoId);
  let listedPersonId = "";
  if (listId) {
    const list = await db().collection(LIST_COLLECTION).doc(listId).get();
    const destination = normalizePhone(job.input.telefono, config.defaultCountryCode);
    if (!list.exists) return false;
    const recipient = destinatariosPdf(list.data()!, job.empresaId, job.moduleId, config.defaultCountryCode)
      .find((person) => person.telefono === destination);
    if (!recipient) return false;
    listedPersonId = recipient.personaId;
    const route = text(metadata.routeId);
    if (route) {
      if (text(config.routes[route]) !== listId) return false;
      const master = await db().collection("TBL_NOTIFICACIONES_CONFIG").doc(job.empresaId).get();
      if (!whatsappActivoParaRuta(route, master.data())) return false;
    }
  }
  const personId = text(metadata.responsableId || metadata.cedula || listedPersonId);
  if (!await personaPuedeRecibir(personId, job.empresaId)) return false;
  const sourcePath = text(metadata.deliveryRecordPath);
  if (sourcePath.startsWith("TBL_FAC_REVISIONES/")) {
    const source = await db().doc(sourcePath).get();
    if (source.get("empresaId") !== job.empresaId || source.get("estado") !== "rechazado" ||
        Number(source.get("version") || 0) !== Number(metadata.revisionVersion)) return false;
  }
  if (metadata.correoMensajeId) {
    const messageId = text(metadata.correoMensajeId);
    const message = await db().collection("TBL_CORREO_MENSAJES").doc(messageId).get();
    const expedienteId = text(message.get("expedienteId")) || safeId(`correo_${messageId}`);
    const expediente = await db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId).get();
    if (expediente.exists && expediente.get("empresaId") !== job.empresaId) return false;
    const receivedAtMs = Number(metadata.expiresAtMs) - 15 * 60000;
    if (correoAlertOmission({receivedAtMs, nowMs: Date.now(), expediente: expediente.data()})) return false;
  }
  return true;
}

export const whatsappProcesarCola = functions.region(REGION)
  .runWith({...whatsappRuntime, timeoutSeconds: 300, maxInstances: 1, memory: "256MB"})
  .pubsub.schedule("every 15 minutes").timeZone("America/Bogota").onRun(async () => {
    await notificarConsumoWhatsApp();
    const pending = await db().collection(WHATSAPP_QUEUE).where("state", "==", "pending").limit(500).get();
    const ordered = pending.docs.sort((a, b) =>
      (a.get("createdAt")?.toMillis?.() || 0) - (b.get("createdAt")?.toMillis?.() || 0));
    const startedAt = Date.now();
    for (const record of ordered) {
      if (Date.now() - startedAt > 230000) break;
      const data = record.data();
      let job: CloudJob;
      try {
        job = JSON.parse(decrypt(data.payloadEncrypted));
        if (job.empresaId !== data.empresaId || job.moduleId !== data.moduleId ||
            job.input.empresaId !== job.empresaId) throw new Error("WHATSAPP_COMPANY_INVALID");
      } catch (_) {
        await record.ref.update({state: "invalid", updatedAt: new Date()});
        continue;
      }
      if (data.expiresAtMs <= Date.now()) {
        await record.ref.update({state: "expired", payloadEncrypted: admin.firestore.FieldValue.delete()});
        await actualizarOrigenCola(job, "vencido_cupo_diario");
        continue;
      }
      try {
        const config = await loadRuntimeConfig(job.empresaId);
        if (!await validarPendiente(job, config)) {
          await record.ref.update({state: "cancelled", payloadEncrypted: admin.firestore.FieldValue.delete()});
          await actualizarOrigenCola(job, "cancelado_cambio_configuracion");
          continue;
        }
        const result = await dispatchWhatsApp({store: db(), job, jobId: record.id, seal: encrypt,
          send: () => new WhatsAppCloudProvider(config).send(job.input)});
        if (result.queued) break;
        await actualizarOrigenCola(job, "accepted", result);
        await db().collection("TBL_WHATSAPP_AUDITORIA").doc(`cola_${record.id}`).set({
          empresaId: job.empresaId, userId: "system", action: "send_accepted",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          details: {provider: "whatsapp_cloud", moduleId: job.moduleId, queueId: record.id,
            providerMessageId: result.providerMessageId || null, reservedDay: whatsappBudgetDay(new Date())},
        });
      } catch (error) {
        console.error("WHATSAPP_QUEUE_ERROR", {jobId: record.id,
          message: error instanceof Error ? error.message.slice(0, 160) : "unknown"});
      }
    }
    await notificarConsumoWhatsApp();
    return null;
  });

async function sessionState(
  config: WhatsAppRuntimeConfig
): Promise<{ connected: boolean; status: string }> {
  if (
    !config.enabled ||
    !config.baseUrl ||
    !config.apiKey ||
    !config.sessionId
  ) {
    return { connected: false, status: "not_configured" };
  }
  if (!["openwa", "openclaw_openwa"].includes(config.provider)) {
    return { connected: false, status: "not_checked" };
  }
  try {
    const response = await fetch(
      `${config.baseUrl}/sessions/${encodeURIComponent(config.sessionId)}`,
      { headers: { "X-API-Key": config.apiKey }, signal: AbortSignal.timeout(10000) }
    );
    if (!response.ok) {
      console.warn("OPENWA_SESSION_STATUS_HTTP_ERROR", {
        httpStatus: response.status,
      });
      return { connected: false, status: "unreachable" };
    }
    const rawPayload = (await response.json()) as unknown;
    const payload = rawPayload && typeof rawPayload === "object"
      ? rawPayload as Record<string, unknown>
      : {};
    const nested = payload.data && typeof payload.data === "object"
      ? payload.data as Record<string, unknown>
      : {};
    const session = payload.session && typeof payload.session === "object"
      ? payload.session as Record<string, unknown>
      : {};
    // OpenWA ha usado tanto { status } como { data: { status } } según
    // la versión; aceptar ambas evita falsos "unknown" en el panel.
    const status = normalize(
      payload.status || nested.status || session.status
    );
    if (!status) {
      console.warn("OPENWA_SESSION_STATUS_UNKNOWN", {
        payloadKeys: Object.keys(payload).slice(0, 12),
      });
    }
    return { connected: status === "ready", status };
  } catch (error) {
    console.error("OPENWA_SESSION_STATUS_REQUEST_ERROR", {
      message: error instanceof Error ? error.message : String(error),
    });
    return { connected: false, status: "unreachable" };
  }
}

/**
 * Motivo legible que Meta devuelve al rechazar una plantilla.
 * @param {string} message Error interno con la respuesta de Meta.
 * @return {string} Motivo, o vacío si no viene.
 */
export function metaErrorReason(message: string): string {
  const field = (name: string) => {
    const found = new RegExp(`"${name}"\\s*:\\s*("(?:[^"\\\\]|\\\\.)*")`).exec(message);
    try {
      return found ? text(JSON.parse(found[1])) : "";
    } catch {
      return "";
    }
  };
  return (field("error_user_msg") || field("message")).slice(0, 300);
}

function adminOperationError(
  error: unknown,
  fallback: string
): functions.https.HttpsError {
  if (error instanceof functions.https.HttpsError) return error;
  const message = error instanceof Error ? error.message : String(error);
  if (message.startsWith("WHATSAPP_DAILY_LIMIT_REACHED")) {
    return new functions.https.HttpsError("resource-exhausted",
      "Se alcanzaron los 250 intentos de hoy. La prueba no se programó; los avisos operativos quedan pendientes.");
  }
  const code = message.split(":", 1)[0];
  console.error("WHATSAPP_ADMIN_OPERATION_FAILED", { code, message });

  if (message.startsWith("WHATSAPP_CONFIG_ENCRYPTION_KEY_MISSING")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "Falta la clave de cifrado de WhatsApp en las variables de Functions."
    );
  }
  if (message.startsWith("WHATSAPP_NOT_CONFIGURED")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "Falta configurar URL o API key de OpenWA en el panel central."
    );
  }
  if (message.startsWith("WHATSAPP_OPENWA_SESSION_MISSING")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "Falta el ID de sesión de OpenWA."
    );
  }
  if (message.startsWith("WHATSAPP_DESTINATION_INVALID")) {
    return new functions.https.HttpsError(
      "invalid-argument",
      "El número de WhatsApp no es válido."
    );
  }
  if (message.startsWith("WHATSAPP_META_TEMPLATES_401") ||
      message.startsWith("WHATSAPP_META_TEMPLATE_CREATE_401")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "Meta rechazó el token. Genera uno permanente con permisos de mensajería y administración."
    );
  }
  if (message.startsWith("WHATSAPP_META_TEMPLATE_SAMPLE_")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "Meta no aceptó el PDF de muestra. Verifica que el token pertenezca a la aplicación de Meta y tenga permiso whatsapp_business_management."
    );
  }
  if (message.startsWith("WHATSAPP_META_TEMPLATES_") ||
      message.startsWith("WHATSAPP_META_TEMPLATE_CREATE_")) {
    const motivo = metaErrorReason(message);
    return new functions.https.HttpsError(
      "failed-precondition",
      "Meta rechazó la operación de plantillas. " +
        (motivo ? `Motivo: ${motivo}` : "Revisa el nombre, el contenido y los ejemplos.")
    );
  }
  if (message.startsWith("OPENWA_CONTACT_CHECK_401") ||
      message.startsWith("OPENWA_401")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "OpenWA rechazó la API key. Guárdala de nuevo en la configuración central."
    );
  }
  if (message.startsWith("OPENWA_CONTACT_CHECK_404") ||
      message.startsWith("OPENWA_404")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "OpenWA no encontró la sesión configurada. Verifica su ID y que esté lista."
    );
  }
  if (message.startsWith("OPENWA_CONTACT_CHECK_") ||
      message.startsWith("OPENWA_")) {
    return new functions.https.HttpsError(
      "failed-precondition",
      "OpenWA rechazó la operación. Verifica que la sesión esté conectada y vuelve a intentar."
    );
  }
  return new functions.https.HttpsError("internal", fallback);
}

export async function getWhatsAppPublicState(
  empresaId: string,
  moduleId: string
) {
  const config = await loadRuntimeConfig(empresaId);
  const state = await sessionState(config);
  return {
    configured: Boolean(
      config.baseUrl &&
        config.apiKey &&
        (!["openwa", "openclaw_openwa"].includes(config.provider) ||
          config.sessionId)
    ),
    enabled: config.enabled,
    moduleEnabled: config.modules[normalize(moduleId)] === true,
    provider: config.provider,
    defaultCountryCode: config.defaultCountryCode,
    connected: state.connected,
    sessionStatus: state.status,
    source: config.source,
  };
}

export async function getWhatsAppRouteListId(
  empresaId: string,
  routeId: string
): Promise<string> {
  const config = await loadRuntimeConfig(empresaId);
  return text(config.routes[normalize(routeId)]);
}

/**
 * Envía un aviso a la lista asignada a un evento centralizado.
 *
 * @param {{empresaId:string, routeId:string, mensaje:string,
 * metadata:(Object|undefined)}} input Empresa, ruta, mensaje y metadatos.
 * @return {Promise<object>} Cuántos envíos se hicieron y si se omitió.
 */
export async function sendWhatsAppRoute(input: {
  empresaId: string;
  routeId: string;
  mensaje: string;
  metadata?: Record<string, unknown>;
  pdf?: {bytes: Uint8Array; nombre: string};
}): Promise<{ sent: number; queued?: number; skipped: boolean; failed?: number; reason?: string }> {
  const routeId = normalize(input.routeId);
  // Cada omisión deja rastro: un aviso que no sale sin decir por qué es
  // exactamente lo que no se pudo diagnosticar el 11 sep 2026.
  const skip = async (motivo: string, extra: Record<string, unknown> = {}) => {
    console.warn("WHATSAPP_ROUTE_SKIPPED", {
      empresaId: input.empresaId, routeId, motivo, ...extra,
    });
    await audit({empresaId: input.empresaId, userId: "system", action: "route_skipped",
      details: {routeId, reason: motivo, ...extra}}).catch(() => undefined);
    return {sent: 0, skipped: true, reason: motivo};
  };
  const moduleId = SUPPORTED_ROUTES.get(routeId);
  if (!moduleId) return skip("ruta_no_soportada");
  const config = await loadRuntimeConfig(input.empresaId);
  if (!config.enabled) return skip("whatsapp_deshabilitado");
  if (config.modules[moduleId] !== true) return skip("modulo_apagado", { moduleId });
  // Maestro de notificaciones: la empresa puede apagar el canal WhatsApp.
  const maestro = await db()
    .collection("TBL_NOTIFICACIONES_CONFIG")
    .doc(input.empresaId)
    .get();
  if (!whatsappActivoParaRuta(routeId, maestro.exists ? maestro.data() : null)) {
    return skip("canal_desactivado_en_maestro", { routeId });
  }
  const listId = text(config.routes[routeId]);
  if (!listId) return skip("ruta_sin_lista");
  const list = await db().collection(LIST_COLLECTION).doc(listId).get();
  if (!list.exists) return skip("lista_no_existe", { listId });
  if (list.get("activo") === false) return skip("lista_inactiva", { listId });
  if (text(list.get("empresaId")) !== input.empresaId) {
    return skip("lista_de_otra_empresa", { listId });
  }
  const allowedModules = normalizedListModules(list.get("modulos"));
  if (allowedModules.length && !allowedModules.includes(moduleId)) {
    return skip("lista_no_cubre_modulo", { listId, moduleId });
  }
  const recipients = normalizedRecipients(
    list.get("destinatarios"),
    config.defaultCountryCode
  )
    .filter((item) => item.activo);
  if (!recipients.length) return skip("lista_sin_destinatarios", { listId });
  // Resolve the language and components actually approved in Meta.
  if (isCloudProvider(config.provider) && moduleId === "planillas_pago" && config.wabaId) {
    try {
      config.metaTemplates = await fetchMetaTemplateStates(config);
    } catch (error) {
      console.warn("WHATSAPP_ROUTE_TEMPLATE_SYNC", {routeId, error: String(error)});
    }
  }
  const provider = await createWhatsAppProvider(input.empresaId, moduleId, false, config);
  let documento: WhatsAppSendInput["documento"];
  if (input.pdf) {
    const template = config.metaTemplates[normalize(input.metadata?.templateKey)];
    if (!provider.subirPdf || provider.name !== "whatsapp_cloud" ||
        template?.status !== "APPROVED" || template.headerFormat !== "DOCUMENT") {
      return skip("plantilla_pdf_no_aprobada");
    }
    documento = {id: await provider.subirPdf(input.pdf.bytes, input.pdf.nombre), nombre: input.pdf.nombre};
  }
  let sent = 0;
  let queued = 0;
  let failed = 0;
  for (const recipient of recipients) {
    try {
      if (!await personaPuedeRecibir(recipient.personaId, input.empresaId)) {
        failed++;
        continue;
      }
      const result = await provider.send({
        telefono: recipient.telefono,
        mensaje: input.mensaje,
        empresaId: input.empresaId,
        prioridad: "normal",
        ...(documento ? {documento} : {}),
        metadata: {
          ...input.metadata,
          routeId,
          listadoId: listId,
          destinatarioNombre: recipient.nombre,
        },
      });
      if (result.queued) queued++;
      else sent++;
      console.log("WHATSAPP_ROUTE_SENT", {
        empresaId: input.empresaId, routeId, listId,
        telefono: recipient.telefono.slice(-4),
      });
    } catch (error) {
      failed++;
      console.error("WHATSAPP_ROUTE_RECIPIENT_ERROR", {
        routeId,
        listId,
        telefono: recipient.telefono.slice(-4),
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }
  await audit({empresaId: input.empresaId, userId: "system", action: "route_result",
    details: {routeId, listId, sent, queued, failed}}).catch(() => undefined);
  return {sent, queued, failed, skipped: false};
}

/**
 * Envía un aviso directo sin depender de una lista del administrador.
 *
 * @param {object} input Datos de empresa, módulo, teléfono y mensaje.
 * @return {Promise<object>} Resultado del envío o motivo de omisión.
 */
export async function sendWhatsAppDirect(input: {
  empresaId: string;
  moduleId: string;
  telefono: string;
  mensaje: string;
  metadata?: Record<string, unknown>;
}): Promise<{ sent: boolean; skipped: boolean; queued?: boolean; reason?: string }> {
  const telefono = text(input.telefono);
  if (!telefono) {
    return { sent: false, skipped: true, reason: "missing_phone" };
  }
  const provider = await createWhatsAppProvider(
    input.empresaId,
    normalize(input.moduleId)
  );
  let chatId = "";
  if (provider.checkRecipient) {
    const check = await provider.checkRecipient(telefono);
    if (!check.registered) {
      return { sent: false, skipped: true, reason: "not_registered" };
    }
    chatId = text(check.chatId);
  }
  const result = await provider.send({
    telefono,
    ...(chatId ? { chatId } : {}),
    mensaje: input.mensaje,
    empresaId: input.empresaId,
    prioridad: "normal",
    metadata: input.metadata,
  });
  return { sent: !result.queued, queued: result.queued === true, skipped: false,
    ...(result.queued ? {reason: "pendiente_cupo_diario"} : {}) };
}

async function audit(input: {
  empresaId: string;
  userId: string;
  action: string;
  details?: Record<string, unknown>;
}) {
  await db().collection("TBL_WHATSAPP_AUDITORIA").add({
    empresaId: input.empresaId,
    userId: input.userId,
    action: input.action,
    details: input.details || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

function isCloudProvider(provider: string): boolean {
  return ["whatsapp_cloud", "cloud", "whatsappcloud"].includes(
    normalize(provider)
  );
}

/** La prueba Cloud usa una plantilla aprobada fuera de la ventana de 24 h.
 * @param {string} provider Proveedor seleccionado.
 * @param {string} userId Identificador del administrador.
 * @return {Record<string, unknown>} Metadatos para el envío de prueba.
 */
export function adminControlledTestMetadata(
  provider: string,
  userId: string
): Record<string, unknown> {
  const metadata: Record<string, unknown> = {
    type: "admin_whatsapp_test",
    userId,
  };
  if (isCloudProvider(provider)) {
    metadata.metaTemplateName = ADMIN_CLOUD_TEST_TEMPLATE.name;
    metadata.metaTemplateLanguage = ADMIN_CLOUD_TEST_TEMPLATE.language;
  }
  return metadata;
}

function metaGraphRoot(config: WhatsAppRuntimeConfig): string {
  const configured = metaMessagesUrl(config.baseUrl);
  const version = configured.pathname
    .split("/")
    .filter(Boolean)
    .find((part) => /^v\d+(?:\.\d+)?$/i.test(part)) || "v25.0";
  return `${configured.origin}/${version}`;
}

function metaBodyText(components: unknown): string {
  if (!Array.isArray(components)) return "";
  const body = components.find((item) =>
    item && typeof item === "object" &&
    normalize((item as Record<string, unknown>).type) === "body"
  ) as Record<string, unknown> | undefined;
  return text(body?.text);
}

function metaHeader(components: unknown): {headerFormat: string; headerText: string} {
  const header = Array.isArray(components) ? components.find((c) => normalize(c?.type) === "header") : null;
  return {headerFormat: text(header?.format).toUpperCase(), headerText: text(header?.text)};
}

function placeholderOrderFromText(
  templateText: string,
  allowed: string[]
): string[] {
  const allowedSet = new Set(allowed.map(normalize));
  const order: string[] = [];
  for (const match of templateText.matchAll(/\{([A-Za-z0-9_]+)\}/g)) {
    const key = normalize(match[1]);
    if (!allowedSet.has(key)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        `La variable {${match[1]}} no está disponible para este mensaje.`
      );
    }
    if (!order.includes(key)) order.push(key);
  }
  return order;
}

function compileMetaTemplate(
  definition: WhatsAppMessageTemplateDefinition,
  draftText: string
): { bodyText: string; variableOrder: string[]; examples: string[] } {
  const source = text(draftText);
  if (!source) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "El borrador de la plantilla está vacío."
    );
  }
  const variableOrder = placeholderOrderFromText(
    source,
    definition.placeholders
  );
  const positions = new Map(
    variableOrder.map((key, index) => [key, index + 1])
  );
  const bodyText = source.replace(
    /\{([A-Za-z0-9_]+)\}/g,
    (_match, rawKey: string) => `{{${positions.get(normalize(rawKey))}}}`
  );
  if (bodyText.length > 1024) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Meta permite máximo 1024 caracteres en el cuerpo de esta plantilla."
    );
  }
  return {
    bodyText,
    variableOrder,
    examples: variableOrder.map((key) => {
      const originalKey = definition.placeholders.find(
        (placeholder) => normalize(placeholder) === key
      );
      return (originalKey && definition.variableInfo[originalKey]?.sample) ||
        "Ejemplo";
    }),
  };
}

/**
 * Empresa como título de la plantilla. Va como texto fijo, no como variable:
 * cada empresa tiene su propia versión y Meta admite 60 caracteres sin
 * emojis, formato ni saltos de línea en el encabezado.
 * @param {string} name Nombre corto de la empresa.
 * @return {string} Título admitido por Meta.
 */
export function metaCompanyHeader(name: string): string {
  return text(name).replace(/[*_~`{}#>[\]]/g, " ")
    .replace(/\p{Extended_Pictographic}|\u200d|\ufe0f/gu, "")
    .replace(/\s+/g, " ").trim().slice(0, 60).trim();
}

// Los textos están en español; algunas plantillas antiguas quedaron en "en".
const REVISION_LANGUAGE = "es";

/**
 * Componentes que se envían a revisión: la empresa como título, o el PDF.
 * @param {object} compiled Cuerpo con variables numeradas y sus ejemplos.
 * @param {string} header Empresa como título.
 * @param {string} sampleHandle Muestra del PDF, si la plantilla lleva documento.
 * @return {Array<object>} Componentes en el formato de Meta.
 */
export function metaTemplateComponents(
  compiled: {bodyText: string; examples: string[]}, header: string, sampleHandle = ""
): Array<Record<string, unknown>> {
  return [
    {type: "HEADER", ...(sampleHandle
      ? {format: "DOCUMENT", example: {header_handle: [sampleHandle]}}
      : {format: "TEXT", text: header})},
    {type: "BODY", text: compiled.bodyText,
      ...(compiled.examples.length ? {example: {body_text: [compiled.examples]}} : {})},
  ];
}

async function companyHeader(empresaId: string): Promise<string> {
  const header = metaCompanyHeader((await loadCompanyNotificationBranding(empresaId)).shortName);
  if (!header) {
    throw new functions.https.HttpsError("failed-precondition",
      "La empresa no tiene un nombre para el título. Complétalo en Admin antes de enviar la plantilla.");
  }
  return header;
}

/**
 * Meta exige una muestra para aprobar plantillas con documento. Se sube un PDF
 * ficticio, sin datos reales, con su carga reanudable.
 * @param {string} root Raíz versionada de Graph.
 * @param {string} token Token de la cuenta de WhatsApp.
 * @param {Uint8Array} bytes PDF de muestra.
 * @return {Promise<string>} Identificador `header_handle`.
 */
export async function subirMuestraMeta(root: string, token: string, bytes: Uint8Array): Promise<string> {
  const pedir = async (url: string, init: RequestInit): Promise<Record<string, unknown>> => {
    const response = await fetch(url, {...init, signal: AbortSignal.timeout(20000), redirect: "error"});
    const raw = await response.text();
    if (!response.ok) throw new Error(`WHATSAPP_META_TEMPLATE_SAMPLE_${response.status}:${raw.slice(0, 500)}`);
    return JSON.parse(raw);
  };
  const app = text((await pedir(`${root}/app?fields=id`, {headers: {Authorization: `Bearer ${token}`}})).id);
  if (!/^\d+$/.test(app)) throw new Error("WHATSAPP_META_TEMPLATE_SAMPLE_APP");
  const query = new URLSearchParams({
    file_name: "muestra_cartera.pdf", file_length: String(bytes.byteLength), file_type: "application/pdf",
  });
  const sesion = text((await pedir(`${root}/${app}/uploads?${query}`, {
    method: "POST", headers: {Authorization: `Bearer ${token}`},
  })).id);
  if (!sesion.startsWith("upload:")) throw new Error("WHATSAPP_META_TEMPLATE_SAMPLE_SESSION");
  const handle = text((await pedir(`${root}/${sesion}`, {
    method: "POST", headers: {Authorization: `OAuth ${token}`, file_offset: "0"},
    body: new Blob([Uint8Array.from(bytes)]),
  })).h);
  if (!handle) throw new Error("WHATSAPP_META_TEMPLATE_SAMPLE_HANDLE");
  return handle;
}

async function muestraCartera(): Promise<Uint8Array> {
  const pdf = await generarCarteraPdf("EMPRESA DE EJEMPLO", "2026-01-31",
    {enabled: false, days: [], desde: "", hasta: ""}, [{proveedorNombre: "Proveedor de ejemplo", nit: "900000000",
      factura: "EJ-001", vencimiento: "2026-01-15", estado: "pendiente", saldoCentavos: 100000000}]);
  return pdf.bytes;
}

// A separate name per company and draft preserves the previously approved
// template, even when several companies use the same WABA.
function revisionTemplateName(config: WhatsAppRuntimeConfig, key: string, header: string): string {
  const definition = MESSAGE_TEMPLATE_DEFINITIONS[key];
  const draft = config.messageTemplates[key]?.text || definition.defaultText;
  const version = createHash("sha256").update(JSON.stringify([
    config.empresaId, draft, definition.documentHeader === true ? "documento" : header, "empresa-header-v2",
  ])).digest("hex").slice(0, 16);
  return `${definition.metaName}_${version}`;
}

async function fetchMetaTemplateStates(
  config: WhatsAppRuntimeConfig
): Promise<Record<string, WhatsAppMetaTemplateState>> {
  if (!isCloudProvider(config.provider)) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "La consulta de plantillas requiere WhatsApp oficial (Meta Cloud API)."
    );
  }
  if (!config.wabaId) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Falta el ID de la cuenta de WhatsApp Business (WABA)."
    );
  }
  const url = new URL(
    `${metaGraphRoot(config)}/${encodeURIComponent(config.wabaId)}/message_templates`
  );
  url.searchParams.set("fields", "id,name,status,language,category,components");
  url.searchParams.set("limit", "250");
  const response = await fetch(url, {
    headers: { "Authorization": `Bearer ${config.apiKey}` },
    signal: AbortSignal.timeout(15000),
    redirect: "error",
  });
  const rawText = await response.text();
  if (!response.ok) {
    throw new Error(`WHATSAPP_META_TEMPLATES_${response.status}:${rawText.slice(0, 500)}`);
  }
  let payload: Record<string, unknown> = {};
  try {
    payload = JSON.parse(rawText) as Record<string, unknown>;
  } catch (_) {
    throw new Error("WHATSAPP_META_TEMPLATES_INVALID_RESPONSE");
  }
  const rows = Array.isArray(payload.data) ? payload.data : [];
  const result: Record<string, WhatsAppMetaTemplateState> = {};
  const header = metaCompanyHeader((await loadCompanyNotificationBranding(config.empresaId)).shortName);
  for (const [key, definition] of Object.entries(MESSAGE_TEMPLATE_DEFINITIONS)) {
    const desiredName = revisionTemplateName(config, key, header);
    const previous = config.metaTemplates[key];
    const namedRows = rows.filter((item) => {
      if (!item || typeof item !== "object") return false;
      const data = item as Record<string, unknown>;
      return [definition.metaName, desiredName, previous?.name].includes(text(data.name));
    }) as Record<string, unknown>[];
    // Se prefiere el idioma definido por la aplicación. Si la plantilla fue
    // creada manualmente con otro código de idioma, se usa esa versión para
    // no obligar a duplicarla cuando Meta ya la aprobó.
    const choose = (name: string | undefined) => {
      const versions = namedRows.filter((item) => text(item.name) === name);
      return versions.find((item) => text(item.status).toUpperCase() === "APPROVED" &&
        text(item.language) === definition.metaLanguage) ||
        versions.find((item) => text(item.status).toUpperCase() === "APPROVED") ||
        versions.find((item) => text(item.language) === definition.metaLanguage) || versions[0];
    };
    const revision = choose(desiredName);
    const old = choose(previous?.name);
    const canonical = choose(definition.metaName);
    const approved = (item: Record<string, unknown> | undefined) => text(item?.status).toUpperCase() === "APPROVED";
    const row = approved(revision) ? revision : approved(old) ? old : approved(canonical) ? canonical :
      revision || old || canonical;
    if (!row) continue;
    const bodyText = metaBodyText(row.components);
    const variableCount = Math.max(
      0,
      ...Array.from(bodyText.matchAll(/\{\{(\d+)\}\}/g))
        .map((match) => Number(match[1]) || 0)
    );
    // Si el texto se editó en Meta, {{1}}, {{2}}… siguen siendo los mismos datos.
    let variableOrder = previous?.name === text(row.name) ? previous.variableOrder : [];
    if (variableOrder.length !== variableCount) {
      const localText = text(row.name) === desiredName
        ? config.messageTemplates[key]?.text || definition.defaultText : definition.defaultText;
      const inferred = placeholderOrderFromText(localText, definition.placeholders);
      variableOrder = inferred.length === variableCount
        ? inferred
        : definition.placeholders.slice(0, variableCount);
    }
    result[key] = {
      id: text(row.id),
      name: text(row.name),
      language: text(row.language),
      category: text(row.category),
      status: text(row.status).toUpperCase() || "UNKNOWN",
      bodyText,
      variableOrder,
      ...metaHeader(row.components),
      revisionName: desiredName,
      revisionStatus: revision ? text(revision.status).toUpperCase() : "MISSING",
    };
  }
  return result;
}

async function persistMetaTemplateStates(
  empresaId: string,
  states: Record<string, WhatsAppMetaTemplateState>,
  userId: string
): Promise<void> {
  await db().collection(CONFIG_COLLECTION).doc(empresaId).set({
    metaTemplates: states,
    metaTemplatesSyncedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedBy: userId,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
}

export const whatsappAdminEstado = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    // No encapsulamos la autorización: un HttpsError de permisos debe llegar
    // al cliente con su código real, no convertirse en un "internal" opaco.
    const caller = await requireWhatsAppAdmin(data, context);
    try {
      const config = await loadRuntimeConfig(caller.empresaId);
      const state = await sessionState(config);
      const companyBranding = await loadCompanyNotificationBranding(
        caller.empresaId
      );
      const pending = await db().collection(WHATSAPP_QUEUE).where("empresaId", "==", caller.empresaId)
        .where("state", "==", "pending").count().get();
      const cartera = await db().collection(CARTERA_CONFIG).doc(caller.empresaId).get();
      const person = await db().collection("TBL_USUARIOS").doc(caller.userId).get();
      const day = whatsappBudgetDay(new Date());
      const usage = isDeveloper(person.data() || {}) ?
        await db().collection(WHATSAPP_USAGE).doc(day).get() : null;
      const messageTemplates = Object.fromEntries(
        Object.entries(MESSAGE_TEMPLATE_DEFINITIONS).map(([key, definition]) => {
          const configured = config.messageTemplates[key];
          return [key, {
            ...definition,
            text: configured?.text || definition.defaultText,
            enabled: configured?.enabled !== false,
            customized: Boolean(configured?.text),
            meta: config.metaTemplates[key] || {
              name: definition.metaName,
              language: definition.metaLanguage,
              category: definition.metaCategory,
              status: "MISSING",
              id: "",
              bodyText: "",
              variableOrder: [],
            },
          }];
        })
      );
      return {
        empresaId: caller.empresaId,
        controlEnvios: {limiteDiarioGlobal: WHATSAPP_DAILY_LIMIT, alertaDiaria: WHATSAPP_DAILY_WARNING,
          pendientesEmpresa: pending.data().count,
          ...(usage ? {diaBogota: day, intentosGlobales: Number(usage.get("attempts") || 0)} : {})},
        provider: config.provider,
        baseUrl: config.baseUrl,
        sessionId: config.sessionId,
        wabaId: config.wabaId,
        defaultCountryCode: config.defaultCountryCode,
        enabled: config.enabled,
        modules: config.modules,
        routes: config.routes,
        carteraSchedule: normalizarCarteraSchedule(cartera.data()),
        branding: {
          ...config.branding,
          emoji: companyBranding.emoji,
        },
        companyBranding: {
          shortName: companyBranding.shortName,
          emoji: companyBranding.emoji,
        },
        messageTemplates,
        apiKeyConfigured: Boolean(config.apiKey),
        apiKeyMasked: config.apiKey
          ? `••••${config.apiKey.slice(-4)}`
          : "",
        source: config.source,
        connected: state.connected,
        sessionStatus: state.status,
      };
    } catch (error) {
      throw adminOperationError(
        error,
        "No fue posible cargar la configuración central de WhatsApp."
      );
    }
  });

export const whatsappAdminGuardar = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const provider = normalize(data?.provider || "openwa");
    const baseUrl = text(data?.baseUrl).replace(/\/+$/, "");
    const sessionId = text(data?.sessionId);
    const wabaId = text(data?.wabaId);
    const defaultCountryCode = text(data?.defaultCountryCode || "57").replace(
      /\D/g,
      ""
    );
    const apiKey = text(data?.apiKey);
    if (!["openwa", "openclaw_openwa", "openclaw", "http", "whatsapp_cloud", "cloud", "whatsappcloud"].includes(provider)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Proveedor de WhatsApp no soportado."
      );
    }
    let parsedUrl: URL;
    try {
      parsedUrl = new URL(baseUrl);
    } catch (_) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "La URL del proveedor de WhatsApp no es válida."
      );
    }
    if (!["http:", "https:"].includes(parsedUrl.protocol)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "La URL debe usar HTTP o HTTPS."
      );
    }
    if (isCloudProvider(provider)) {
      try {
        metaMessagesUrl(baseUrl);
      } catch (_) {
        throw new functions.https.HttpsError("invalid-argument",
          "Meta requiere HTTPS y una URL de mensajes de graph.facebook.com sin credenciales ni parámetros.");
      }
    }
    if (["openwa", "openclaw_openwa"].includes(provider) && !sessionId) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "La sesión de OpenWA es obligatoria."
      );
    }
    if (!defaultCountryCode) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "El código de país es obligatorio."
      );
    }

    const ref = db().collection(CONFIG_COLLECTION).doc(caller.empresaId);
    const current = await ref.get();
    const currentEncrypted = current.exists
      ? text(current.get("apiKeyEncrypted"))
      : "";
    const environmentApiKey = isCloudProvider(provider)
      ? text(process.env.WHATSAPP_CLOUD_ACCESS_TOKEN)
      : text(process.env.WHATSAPP_API_KEY);
    if (!apiKey && !currentEncrypted && !environmentApiKey) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "La API key es obligatoria en la primera configuración."
      );
    }
    const modules = normalizedModuleSwitches(data?.modules);
    if (!Object.prototype.hasOwnProperty.call(data?.modules ?? {}, "mantenimientodashboard")) {
      modules.mantenimientodashboard = current.get("modules.mantenimientodashboard") === true;
    }
    const brandingRaw: Record<string, unknown> | null = data?.branding &&
        typeof data.branding === "object" && !Array.isArray(data.branding)
      ? data.branding as Record<string, unknown>
      : null;
    const hasTemplates = data?.messageTemplates &&
      typeof data.messageTemplates === "object" &&
      !Array.isArray(data.messageTemplates);
    await ref.set(
      {
        empresaId: caller.empresaId,
        provider,
        baseUrl,
        sessionId,
        wabaId,
        defaultCountryCode,
        enabled: data?.enabled !== false,
        modules,
        ...(brandingRaw
          ? {
            branding: {
              showEmoji: brandingRaw.showEmoji !== false,
              showCompanyName: brandingRaw.showCompanyName === true,
            },
          }
          : {}),
        ...(hasTemplates
          ? { messageTemplates: normalizedMessageTemplates(data.messageTemplates) }
          : {}),
        ...(normalize(process.env.WHATSAPP_FORCE_ENV_CONFIG) === "true"
          ? {apiKeyEncrypted: admin.firestore.FieldValue.delete()}
          : apiKey ? {apiKeyEncrypted: encrypt(apiKey)} : {}),
        updatedBy: caller.userId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(!current.exists
          ? { createdAt: admin.firestore.FieldValue.serverTimestamp() }
          : {}),
      },
      { merge: true }
    );
    if (
      brandingRaw &&
      Object.prototype.hasOwnProperty.call(brandingRaw, "emoji")
    ) {
      await db().collection("TBL_EMPRESAS").doc(caller.empresaId).set({
        notificacionEmoji: text(brandingRaw.emoji).slice(0, 16),
        updatedBy: caller.userId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      if (current.exists && current.get("branding.emoji") !== undefined) {
        await ref.update({
          "branding.emoji": admin.firestore.FieldValue.delete(),
        });
      }
    }
    await audit({
      empresaId: caller.empresaId,
      userId: caller.userId,
      action: "config_updated",
      details: {
        provider,
        enabled: data?.enabled !== false,
        modules,
        ...(brandingRaw
          ? {
            branding: {
              showEmoji: brandingRaw.showEmoji !== false,
              showCompanyName: brandingRaw.showCompanyName === true,
              emoji: text(brandingRaw.emoji).slice(0, 16),
              source: "TBL_EMPRESAS.notificacionEmoji",
            },
          }
          : {}),
        ...(hasTemplates
          ? { templates: Object.keys(normalizedMessageTemplates(data.messageTemplates)) }
          : {}),
      },
    });
    return { ok: true };
  });

export const whatsappAdminSincronizarPlantillas = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    try {
      const config = await loadRuntimeConfig(caller.empresaId);
      assertRuntimeReady(config, "admin", true);
      const states = await fetchMetaTemplateStates(config);
      await persistMetaTemplateStates(caller.empresaId, states, caller.userId);
      await audit({
        empresaId: caller.empresaId,
        userId: caller.userId,
        action: "meta_templates_synced",
        details: {
          found: Object.keys(states).length,
          approved: Object.values(states)
            .filter((item) => item.status === "APPROVED").length,
        },
      });
      return { ok: true, metaTemplates: states };
    } catch (error) {
      throw adminOperationError(
        error,
        "No fue posible consultar las plantillas en Meta."
      );
    }
  });

export const whatsappAdminEnviarPlantillaRevision = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const templateKey = normalize(data?.templateKey);
    const definition = MESSAGE_TEMPLATE_DEFINITIONS[templateKey];
    if (!definition) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "La plantilla seleccionada no existe."
      );
    }
    try {
      const config = await loadRuntimeConfig(caller.empresaId);
      assertRuntimeReady(config, "admin", true);
      const existingStates = await fetchMetaTemplateStates(config);
      const header = await companyHeader(caller.empresaId);
      const revisionName = revisionTemplateName(config, templateKey, header);
      const existing = existingStates[templateKey];
      if (existing?.revisionName === revisionName && ["APPROVED", "PENDING", "IN_APPEAL"].includes(existing.revisionStatus || "")) {
        await persistMetaTemplateStates(
          caller.empresaId,
          existingStates,
          caller.userId
        );
        return {
          ok: true,
          alreadyExists: true,
          metaTemplate: existingStates[templateKey],
        };
      }

      const configured = config.messageTemplates[templateKey];
      const compiled = compileMetaTemplate(
        definition,
        configured?.text || definition.defaultText
      );
      const sampleHandle = definition.documentHeader ?
        await subirMuestraMeta(metaGraphRoot(config), config.apiKey, await muestraCartera()) : "";
      const components = metaTemplateComponents(compiled, header, sampleHandle);
      const response = await fetch(
        `${metaGraphRoot(config)}/${encodeURIComponent(config.wabaId)}/message_templates`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Authorization": `Bearer ${config.apiKey}`,
          },
          body: JSON.stringify({
            name: revisionName,
            language: REVISION_LANGUAGE,
            category: definition.metaCategory,
            components,
          }),
          signal: AbortSignal.timeout(15000),
          redirect: "error",
        }
      );
      const rawText = await response.text();
      if (!response.ok) {
        throw new Error(`WHATSAPP_META_TEMPLATE_CREATE_${response.status}:${rawText.slice(0, 1500)}`);
      }
      let payload: Record<string, unknown> = {};
      try {
        payload = JSON.parse(rawText) as Record<string, unknown>;
      } catch (_) {/* Meta puede responder sin cuerpo útil. */}
      const state: WhatsAppMetaTemplateState = {
        id: text(payload.id),
        name: revisionName,
        language: REVISION_LANGUAGE,
        category: text(payload.category) || definition.metaCategory,
        status: text(payload.status).toUpperCase() || "PENDING",
        bodyText: compiled.bodyText,
        variableOrder: compiled.variableOrder,
        headerFormat: definition.documentHeader ? "DOCUMENT" : "TEXT",
        headerText: definition.documentHeader ? "" : header,
        revisionName,
        revisionStatus: text(payload.status).toUpperCase() || "PENDING",
      };
      const active = existing?.status === "APPROVED" && state.status !== "APPROVED"
        ? {...existing, revisionName, revisionStatus: state.status} : state;
      const states = { ...existingStates, [templateKey]: active };
      await persistMetaTemplateStates(caller.empresaId, states, caller.userId);
      await audit({
        empresaId: caller.empresaId,
        userId: caller.userId,
        action: "meta_template_submitted",
        details: {
          templateKey,
          name: revisionName,
          variableOrder: compiled.variableOrder,
          status: state.status,
        },
      });
      return { ok: true, alreadyExists: false, metaTemplate: state };
    } catch (error) {
      throw adminOperationError(
        error,
        "No fue posible enviar la plantilla a revisión de Meta."
      );
    }
  });

export const whatsappAdminGuardarCartera = functions.region(REGION).runWith(whatsappRuntime)
  .https.onCall(async (data, context) => {
    const caller = await requireWhatsAppAdmin(data, context);
    let config;
    try {
      config = normalizarCarteraSchedule(data?.schedule);
    } catch (error) {
      throw new functions.https.HttpsError("invalid-argument", String(error));
    }
    const runtime = await loadRuntimeConfig(caller.empresaId);
    if (config.enabled) {
      const listado = text(runtime.routes.tesoreria_cartera_pdf);
      const list = listado ? await db().collection(LIST_COLLECTION).doc(listado).get() : null;
      if (!runtime.enabled || !runtime.modules.planillas_pago || !isCloudProvider(runtime.provider) ||
          !list?.exists || !destinatariosPdf(list.data()!, caller.empresaId, "planillas_pago", runtime.defaultCountryCode).length) {
        throw new functions.https.HttpsError("failed-precondition", "Activa WhatsApp Cloud y Planillas, y asigna una libreta activa a Cartera.");
      }
    }
    await db().collection(CARTERA_CONFIG).doc(caller.empresaId).set({
      ...config, empresaId: caller.empresaId, updatedBy: caller.userId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    await audit({empresaId: caller.empresaId, userId: caller.userId, action: "cartera_schedule_updated"});
    return {ok: true};
  });

/**
 * Genera el PDF de cartera de una empresa y lo envía a su libreta. `marcaId`
 * impide repetir el mismo envío: el programado usa uno por día.
 * @param {string} empresaId Empresa dueña de la cartera.
 * @param {string} hoy Fecha de corte en Bogotá.
 * @param {CarteraSchedule} config Rango de fechas de factura.
 * @param {string} marcaId Identificador único del envío.
 * @return {Promise<object>} Resultado del envío.
 */
async function enviarInformeCartera(empresaId: string, hoy: string, config: CarteraSchedule, marcaId: string) {
  const empresa = await db().collection("TBL_EMPRESAS").doc(empresaId).get();
  if (!empresa.exists) return {sent: 0, skipped: true, reason: "empresa_no_existe"};
  const marca = db().collection("TBL_PP_TESORERIA_ENVIOS").doc(marcaId);
  const adquirido = await db().runTransaction(async (tx) => {
    if ((await tx.get(marca)).exists) return false;
    tx.create(marca, {empresaId, fecha: hoy, tipo: "cartera_pdf", estado: "procesando",
      createdAt: admin.firestore.FieldValue.serverTimestamp()});
    return true;
  });
  if (!adquirido) return {sent: 0, skipped: true, reason: "ya_enviado"};
  try {
    const snapshot = await db().collection(TESORERIA_TABLAS.cuentas).where("empresaId", "==", empresaId).get();
    const filas = filasCartera(snapshot.docs.map((d) => d.data()), empresaId, config);
    const nombre = text(empresa.get("nombre") || empresa.get("razonSocial")) || empresaId;
    const pdf = await generarCarteraPdf(nombre, hoy, config, filas);
    const result = await sendWhatsAppRoute({
      empresaId, routeId: "tesoreria_cartera_pdf",
      mensaje: `${nombre}: informe de cartera con corte ${hoy}`,
      pdf: {bytes: pdf.bytes, nombre: `cartera_${empresaId}_${hoy}.pdf`},
      metadata: {templateKey: "tesoreria_cartera_pdf", idempotencyKey: marca.id,
        expiresAtMs: Date.now() + 24 * 3600000,
        templateVariables: {empresa: nombre, corte: hoy, saldo: pesosCartera(pdf.saldo)}},
    });
    await marca.set({...result, estado: result.skipped ? "omitido" : "procesado"}, {merge: true});
    return result;
  } catch (error) {
    await marca.set({estado: "error", error: String(error).slice(0, 300)}, {merge: true});
    throw error;
  }
}

/** Envío inmediato desde Admin, con el rango guardado y la libreta asignada. */
export const whatsappAdminEnviarCartera = functions.region(REGION)
  .runWith({...whatsappRuntime, timeoutSeconds: 120})
  .https.onCall(async (data, context) => {
    const caller = await requireWhatsAppAdmin(data, context);
    try {
      const doc = await db().collection(CARTERA_CONFIG).doc(caller.empresaId).get();
      const config = normalizarCarteraSchedule(doc.data());
      // Un doble clic en el mismo minuto no manda dos informes.
      const marcaId = `cartera_manual_${caller.empresaId}_${Math.floor(Date.now() / 60000)}`;
      const result = await enviarInformeCartera(caller.empresaId, hoyBogota(), config, marcaId);
      await audit({empresaId: caller.empresaId, userId: caller.userId, action: "cartera_manual",
        details: {...result}});
      return result;
    } catch (error) {
      throw adminOperationError(error, "No fue posible enviar el informe de cartera.");
    }
  });

export const ppTesoreriaCarteraWhatsApp = functions.region(REGION).runWith({...whatsappRuntime, timeoutSeconds: 540})
  .pubsub.schedule("0 8 * * *").timeZone("America/Bogota").onRun(async () => {
    const hoy = hoyBogota();
    const configs = await db().collection(CARTERA_CONFIG).where("enabled", "==", true).get();
    for (const doc of configs.docs) {
      const empresaId = doc.id;
      try {
        const config = normalizarCarteraSchedule(doc.data());
        if (doc.get("empresaId") !== empresaId || !config.days.includes(diaCartera(hoy))) continue;
        const marcaId = `cartera_${empresaId}_${hoy}`;
        await enviarInformeCartera(empresaId, hoy, config, marcaId);
      } catch (error) {
        await audit({empresaId, userId: "system", action: "route_skipped",
          details: {routeId: "tesoreria_cartera_pdf", reason: String(error).slice(0, 300)}}).catch(() => undefined);
      }
    }
    return null;
  });

function firstText(...values: unknown[]): string {
  for (const value of values) {
    const candidate = text(value);
    if (candidate) return candidate;
  }
  return "";
}

function directoryPersonName(
  user: admin.firestore.DocumentData,
  cv: admin.firestore.DocumentData
): string {
  const explicit = firstText(
    cv.nombreCompleto,
    user.nombreCompleto
  );
  if (explicit) return explicit;
  const separated = [
    firstText(cv.primerNombre, user.primerNombre, user.primer_nombre),
    firstText(cv.segundoNombre, user.segundoNombre, user.segundo_nombre),
    firstText(cv.primerApellido, user.primerApellido, user.primer_apellido),
    firstText(cv.segundoApellido, user.segundoApellido, user.segundo_apellido),
  ].filter(Boolean).join(" ");
  if (separated) return separated;
  const grouped = [
    firstText(cv.nombres, user.nombres),
    firstText(cv.apellidos, user.apellidos),
  ].filter(Boolean).join(" ");
  if (grouped) return grouped;
  return firstText(user.nombre, user.displayName);
}

function inactiveDirectoryPerson(
  user: admin.firestore.DocumentData,
  scoped: admin.firestore.DocumentData | null
): boolean {
  if (scoped?.activo === false || user.activo === false) return true;
  const status = normalize(
    scoped?.estadoLaboral || scoped?.estado ||
    user.estadoLaboral || user.estado || user.estadoUsuario
  );
  return ["inactivo", "retirado", "desvinculado", "eliminado"].includes(status);
}

/** Directorio empresarial para construir listas sin copiar teléfonos a mano. */
export const whatsappAdminDirectorio = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const includeDetails = data?.includeDetails === true;
    const users = db().collection("TBL_USUARIOS");
    const [byCompanies, byCompanyId, byLegacyCompany] = await Promise.all([
      users.where("empresas", "array-contains", caller.empresaId).get(),
      users.where("empresaId", "==", caller.empresaId).get(),
      users.where("empresa", "==", caller.empresaId).get(),
    ]);
    const candidates = new Map<
      string,
      admin.firestore.QueryDocumentSnapshot
    >();
    for (const user of [
      ...byCompanies.docs,
      ...byCompanyId.docs,
      ...byLegacyCompany.docs,
    ]) {
      if (belongsToEmpresa(user.data(), caller.empresaId)) {
        candidates.set(user.id, user);
      }
    }
    const rows = [...candidates.values()].slice(0, 750);
    // La primera respuesta usa solo TBL_USUARIOS para abrir el directorio
    // rápidamente. La interfaz solicita luego los detalles de hoja de vida en
    // segundo plano para completar teléfonos antiguos.
    const cvSnapshots = includeDetails && rows.length
      ? await db().getAll(...rows.map((user) =>
        user.ref.collection("hoja_de_vida").doc("datos")
      ))
      : [];
    const directory = rows.flatMap((user, index) => {
      const root = user.data() || {};
      const cv = includeDetails ? cvSnapshots[index]?.data() || {} : {};
      const scoped = companyDetail(root, caller.empresaId);
      if (inactiveDirectoryPerson(root, scoped)) return [];
      const telefono = firstText(
        cv.telefono,
        root.telefono,
        root.celular,
        root.telefonoCelular,
        root.telefono_contacto,
        root.telefono_movil,
        root.numeroCelular,
        root.numero_celular,
        root.movil,
        root.whatsapp
      ).replace(/\D/g, "");
      const nombre = directoryPersonName(root, cv) || user.id;
      return [{
        id: user.id,
        cedula: firstText(root.cedula, user.id),
        nombre,
        telefono,
        email: firstText(cv.email, root.email, root.correo, root.mail),
        // El cargo de la raíz es de la empresa principal: en otra empresa
        // solo cuenta el de su bloque (raizEsDeEmpresa en la app).
        cargo: firstText(
          scoped?.cargo,
          raizEsDeEmpresa(root, caller.empresaId) ? root.cargo : "",
          raizEsDeEmpresa(root, caller.empresaId) ? root.cargoNombre : ""
        ),
        tieneTelefonoValido: telefono.length >= 8 && telefono.length <= 15,
      }];
    });
    directory.sort((a, b) => a.nombre.localeCompare(b.nombre, "es"));
    await audit({
      empresaId: caller.empresaId,
      userId: caller.userId,
      action: "company_directory_viewed",
      details: { people: directory.length, includeDetails },
    });
    return { ok: true, personas: directory, detailsIncluded: includeDetails };
  });

function normalizedRecipients(
  value: unknown,
  countryCode = ""
): Array<{
  nombre: string;
  telefono: string;
  activo: boolean;
  personaId: string;
  origen: string;
}> {
  if (!Array.isArray(value)) return [];
  const unique = new Map<
    string,
    {
      nombre: string;
      telefono: string;
      activo: boolean;
      personaId: string;
      origen: string;
    }
  >();
  for (const raw of value.slice(0, 250)) {
    if (!raw || typeof raw !== "object") continue;
    const telefono = normalizePhone(
      (raw as any).telefono || (raw as any).phone,
      countryCode
    );
    if (telefono.length < 8 || telefono.length > 15) continue;
    unique.set(telefono, {
      nombre: text((raw as any).nombre).slice(0, 120),
      telefono,
      activo: (raw as any).activo !== false,
      personaId: text((raw as any).personaId).slice(0, 160),
      origen: normalize((raw as any).origen) === "directorio"
        ? "directorio"
        : "manual",
    });
  }
  return [...unique.values()];
}

export function normalizeStoredRecipients(
  value: unknown,
  countryCode: string
): {
  destinatarios: unknown[];
  corregidos: number;
  sinCambio: number;
  invalidos: number;
  duplicados: number;
} {
  if (!Array.isArray(value)) {
    return {
      destinatarios: [],
      corregidos: 0,
      sinCambio: 0,
      invalidos: 0,
      duplicados: 0,
    };
  }
  let corregidos = 0;
  let sinCambio = 0;
  let invalidos = 0;
  let duplicados = 0;
  const validos = new Set<string>();
  const destinatarios = value.slice(0, 250).map((raw) => {
    const record = raw && typeof raw === "object" && !Array.isArray(raw)
      ? raw as Record<string, unknown>
      : null;
    const original = text(record?.telefono || record?.phone || raw);
    const normalized = normalizePhone(original, countryCode);
    if (normalized.length < 8 || normalized.length > 15) {
      invalidos++;
      return raw;
    }
    if (validos.has(normalized)) duplicados++;
    validos.add(normalized);
    if (original === normalized) {
      sinCambio++;
      return raw;
    }
    corregidos++;
    return record
      ? { ...record, telefono: normalized }
      : {
        nombre: "",
        telefono: normalized,
        activo: true,
        personaId: "",
        origen: "manual",
      };
  });
  return { destinatarios, corregidos, sinCambio, invalidos, duplicados };
}

function normalizedListModules(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return [
    ...new Set(
      value.map(normalize).filter((item) => SUPPORTED_LIST_MODULES.has(item))
    ),
  ];
}

export async function listadosPdfWhatsApp(empresaId: string, moduleId: string) {
  const config = await loadRuntimeConfig(empresaId);
  const cloud = isCloudProvider(config.provider) && config.enabled &&
    config.modules[moduleId] === true && !!config.baseUrl && !!config.apiKey;
  if (!cloud) return {disponible: false, listados: []};
  const snap = await db().collection(LIST_COLLECTION).where("empresaId", "==", empresaId).get();
  return {disponible: true, listados: snap.docs.flatMap((doc) => {
    const destinatarios = destinatariosPdf(doc.data(), empresaId, moduleId, config.defaultCountryCode);
    return destinatarios.length ? [{id: doc.id, nombre: text(doc.get("nombre")), cantidad: destinatarios.length}] : [];
  })};
}

function destinatariosPdf(data: FirebaseFirestore.DocumentData, empresaId: string, moduleId: string, indicativo: string) {
  const modulos = normalizedListModules(data.modulos);
  if (data.empresaId !== empresaId || data.activo === false || (modulos.length && !modulos.includes(moduleId))) return [];
  return normalizedRecipients(data.destinatarios, indicativo).filter((d) => d.activo);
}

export async function enviarPdfWhatsApp(input: {
  empresaId: string; moduleId: string; listadoId: string; actorId: string; bytes: Uint8Array;
  nombre: string; mensaje: string; historial: FirebaseFirestore.CollectionReference;
}) {
  const config = await loadRuntimeConfig(input.empresaId);
  const doc = await db().collection(LIST_COLLECTION).doc(input.listadoId).get();
  const personas = doc.exists ? destinatariosPdf(doc.data()!, input.empresaId, input.moduleId, config.defaultCountryCode) : [];
  if (!personas.length) throw new functions.https.HttpsError("invalid-argument", "El listado ya no está disponible.");
  const provider = await createWhatsAppProvider(input.empresaId, input.moduleId).catch(() => null);
  if (!provider?.subirPdf || provider.name !== "whatsapp_cloud") {
    throw new functions.https.HttpsError("failed-precondition", "Activa WhatsApp Cloud para Mantenimiento en Admin.");
  }
  const nombre = input.nombre;
  const mediaId = await provider.subirPdf(input.bytes, nombre).catch(() => {
    throw new functions.https.HttpsError("unavailable", "WhatsApp no pudo recibir el PDF.");
  });
  let enviados = 0;
  let fallidos = 0;
  let porConfirmar = 0;
  for (let i = 0; i < personas.length; i += 15) {
    await Promise.all(personas.slice(i, i + 15).map(async (persona) => {
      const identidad = createHash("sha256").update(JSON.stringify([input.listadoId, persona.telefono])).digest("hex");
      const ref = input.historial.doc(identidad);
      const estado = await db().runTransaction(async (tx) => {
        const previo = (await tx.get(ref)).get("estado");
        if (previo === "enviado" || previo === "enviando") return previo;
        tx.set(ref, {estado: "enviando", listadoId: input.listadoId, actorId: input.actorId,
          updatedAt: admin.firestore.FieldValue.serverTimestamp()});
        return "nuevo";
      });
      if (estado === "enviado") {
        enviados++; return;
      }
      if (estado === "enviando") {
        porConfirmar++; return;
      }
      let resultado: WhatsAppSendResult;
      try {
        resultado = await provider.send({
          telefono: persona.telefono, empresaId: input.empresaId, prioridad: "normal",
          mensaje: input.mensaje, documento: {id: mediaId, nombre},
          metadata: {deliveryRecordPath: ref.path, listadoId: input.listadoId},
        });
      } catch (error) {
        if (error instanceof Error && /^WHATSAPP_CLOUD_(400|401|403|404|429):/.test(error.message)) {
          await ref.update({estado: "fallido"});
          fallidos++;
        } else {
          porConfirmar++;
        }
        return;
      }
      await ref.update({estado: resultado.queued ? "pendiente_cupo" : "enviado",
        providerMessageId: resultado.providerMessageId ?? null, queueId: resultado.queueId || null});
      if (resultado.queued) porConfirmar++;
      else enviados++;
    }));
  }
  return {enviados, fallidos, porConfirmar};
}

export const whatsappAdminGuardarListado = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const config = await loadRuntimeConfig(caller.empresaId);
    const listId = text(data?.listadoId);
    const nombre = text(data?.nombre).slice(0, 160);
    const destinatarios = normalizedRecipients(
      data?.destinatarios,
      config.defaultCountryCode
    );
    const modulos = normalizedListModules(data?.modulos);
    const active = data?.activo !== false;
    if (!nombre) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "El nombre del listado es obligatorio."
      );
    }
    if (!destinatarios.length) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Agrega al menos un número válido al listado."
      );
    }
    if (active && !destinatarios.some((item) => item.activo)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Una lista activa debe tener al menos un destinatario activo."
      );
    }
    if (!modulos.length) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Selecciona al menos un módulo para el listado."
      );
    }
    const ref = listId
      ? db().collection(LIST_COLLECTION).doc(listId)
      : db().collection(LIST_COLLECTION).doc();
    if (listId) {
      const current = await ref.get();
      if (
        !current.exists ||
        text(current.get("empresaId")) !== caller.empresaId
      ) {
        throw new functions.https.HttpsError(
          "not-found",
          "El listado no pertenece a la empresa activa."
        );
      }
    }
    await ref.set(
      {
        empresaId: caller.empresaId,
        nombre,
        activo: active,
        modulos,
        destinatarios,
        origenAdministracionWhatsApp: true,
        updatedBy: caller.userId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(!listId
          ? { createdAt: admin.firestore.FieldValue.serverTimestamp() }
          : {}),
      },
      { merge: true }
    );
    const invalidRouteIds = new Set(
      [...SUPPORTED_ROUTES.entries()]
        .filter(([, moduleId]) => !active || !modulos.includes(moduleId))
        .map(([routeId]) => routeId)
    );
    if (invalidRouteIds.size) {
      const configRef = db()
        .collection(CONFIG_COLLECTION)
        .doc(caller.empresaId);
      const config = await configRef.get();
      const routes = config.exists && config.get("routes")
        ? config.get("routes")
        : {};
      const updatedRoutes = Object.fromEntries(
        Object.entries(routes || {}).map(([key, value]) => [
          key,
          text(value) === ref.id && invalidRouteIds.has(normalize(key))
            ? ""
            : value,
        ])
      );
      await configRef.set(
        {
          routes: updatedRoutes,
          updatedBy: caller.userId,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }
    await audit({
      empresaId: caller.empresaId,
      userId: caller.userId,
      action: listId ? "recipient_list_updated" : "recipient_list_created",
      details: {
        listadoId: ref.id,
        nombre,
        modulos,
        recipients: destinatarios.filter((item) => item.activo).length,
      },
    });
    return { ok: true, listadoId: ref.id };
  });

export const whatsappAdminNormalizarNumeros = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const config = await loadRuntimeConfig(caller.empresaId);
    const lists = await db()
      .collection(LIST_COLLECTION)
      .where("empresaId", "==", caller.empresaId)
      .get();
    let listasActualizadas = 0;
    let numerosCorregidos = 0;
    let numerosSinCambio = 0;
    let numerosInvalidos = 0;
    let numerosDuplicados = 0;
    let batch = db().batch();
    let batchSize = 0;

    for (const list of lists.docs) {
      const result = normalizeStoredRecipients(
        list.get("destinatarios"),
        config.defaultCountryCode
      );
      numerosCorregidos += result.corregidos;
      numerosSinCambio += result.sinCambio;
      numerosInvalidos += result.invalidos;
      numerosDuplicados += result.duplicados;
      if (!result.corregidos) continue;
      batch.set(list.ref, {
        destinatarios: result.destinatarios,
        telefonosNormalizadosAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: caller.userId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      listasActualizadas++;
      batchSize++;
      if (batchSize >= 400) {
        await batch.commit();
        batch = db().batch();
        batchSize = 0;
      }
    }
    if (batchSize) await batch.commit();

    const details = {
      listasRevisadas: lists.size,
      listasActualizadas,
      numerosCorregidos,
      numerosSinCambio,
      numerosInvalidos,
      numerosDuplicados,
      codigoPais: config.defaultCountryCode,
    };
    await audit({
      empresaId: caller.empresaId,
      userId: caller.userId,
      action: "recipient_phones_normalized",
      details,
    });
    return { ok: true, ...details };
  });

export const whatsappAdminAsignarListado = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    const routeId = normalize(data?.routeId);
    const listadoId = text(data?.listadoId);
    const routeModule = SUPPORTED_ROUTES.get(routeId);
    if (!routeModule) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "El evento de WhatsApp no está soportado."
      );
    }
    if (listadoId) {
      const list = await db().collection(LIST_COLLECTION).doc(listadoId).get();
      if (
        !list.exists ||
        text(list.get("empresaId")) !== caller.empresaId ||
        list.get("activo") === false
      ) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Selecciona un listado activo de la empresa."
        );
      }
      const recipients = normalizedRecipients(list.get("destinatarios"));
      if (!recipients.some((item) => item.activo)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "El listado no tiene destinatarios activos."
        );
      }
      const modules = normalizedListModules(list.get("modulos"));
      if (modules.length && !modules.includes(routeModule)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "El listado no está autorizado para el módulo de este evento."
        );
      }
    }
    await db()
      .collection(CONFIG_COLLECTION)
      .doc(caller.empresaId)
      .set(
        {
          routes: { [routeId]: listadoId },
          updatedBy: caller.userId,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    await audit({
      empresaId: caller.empresaId,
      userId: caller.userId,
      action: "recipient_route_updated",
      details: { routeId, listadoId: listadoId || null },
    });
    return { ok: true };
  });

export const whatsappAdminProbar = functions
  .region(REGION)
  .runWith(whatsappRuntime)
  .https.onCall(async (data: any, context: functions.https.CallableContext) => {
    const caller = await requireWhatsAppAdmin(data, context);
    try {
      const telefono = text(data?.telefono);
      const provider = await createWhatsAppProvider(
        caller.empresaId,
        "admin",
        true
      );
      const verification = provider.checkRecipient
        ? await provider.checkRecipient(telefono)
        : null;
      if (verification && !verification.registered) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "El número no está registrado en WhatsApp."
        );
      }
      const result = await provider.send({
        telefono,
        chatId: verification?.chatId,
        empresaId: caller.empresaId,
        prioridad: "prueba",
        mensaje:
          text(data?.mensaje) ||
          "✅ Prueba del servicio central de WhatsApp desde Administración.",
        metadata: adminControlledTestMetadata(provider.name, caller.userId),
      });
      await audit({
        empresaId: caller.empresaId,
        userId: caller.userId,
        action: "test_sent",
        details: {
          provider: provider.name,
          providerStatus: result.rawStatus,
        },
      });
      return {
        ok: true,
        accepted: true,
        provider: provider.name,
        providerMessageId: result.providerMessageId || null,
        status: result.rawStatus,
        testTemplate: isCloudProvider(provider.name)
          ? ADMIN_CLOUD_TEST_TEMPLATE.name
          : null,
        testTemplateLanguage: isCloudProvider(provider.name)
          ? ADMIN_CLOUD_TEST_TEMPLATE.language
          : null,
      };
    } catch (error) {
      throw adminOperationError(
        error,
        "No fue posible ejecutar la prueba de WhatsApp."
      );
    }
  });
