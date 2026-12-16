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
exports.correoEstadoIntegracion = exports.correoMiRol = exports.correoProbarWhatsApp = exports.correoProbarRegla = exports.correoProcesarProgramado = exports.correoProcesarHttp = exports.correoProcesar = exports.correoMicrosoftCallback = exports.correoMicrosoftAuthorize = exports.correoGmailCallback = exports.correoGmailAuthorize = exports.correoEnviarRespuesta = exports.correoGuardarBorradorGmail = exports.gdRevisarRespuesta = exports.correoPrepararExpediente = exports.gdTerminarExpediente = exports.gdRegistrarRespuestaExterna = exports.gdCodificarExpedientesHistoricos = exports.gdAsignarExpediente = exports.correoCrearExpediente = void 0;
exports.readableEmailBody = readableEmailBody;
exports.documentTypeCode = documentTypeCode;
exports.validOptionalDocumentTypeCode = validOptionalDocumentTypeCode;
exports.bogotaDayStamp = bogotaDayStamp;
exports.isDeveloper = isDeveloper;
exports.normalizeRole = normalizeRole;
exports.tieneAppCorreo = tieneAppCorreo;
exports.nivelCorreoDeFicha = nivelCorreoDeFicha;
exports.userDocIdDelToken = userDocIdDelToken;
exports.roleAllows = roleAllows;
exports.ruleMatches = ruleMatches;
exports.enviarCorreoDesdeCuenta = enviarCorreoDesdeCuenta;
exports.signaturePattern = signaturePattern;
exports.ownReplyText = ownReplyText;
exports.classifyCorreoAccountError = classifyCorreoAccountError;
exports.enviarWhatsAppAListado = enviarWhatsAppAListado;
const whatsapp_runtime_1 = require("./whatsapp_runtime");
/**
 * Módulo Correo
 *
 * La lectura de Gmail y el envío de WhatsApp se ejecutan exclusivamente en
 * Cloud Functions. Flutter sólo administra configuración y consulta la
 * trazabilidad; nunca recibe tokens OAuth ni claves de proveedores.
 */
const functions = __importStar(require("firebase-functions/v1"));
const admin = __importStar(require("firebase-admin"));
const storage_1 = require("firebase-admin/storage");
const correo_alert_policy_1 = require("./correo_alert_policy");
const gd_cierre_policy_1 = require("./gd_cierre_policy");
const acceso_1 = require("./acceso");
const apps_por_empresa_1 = require("./apps_por_empresa");
const crypto_1 = require("crypto");
const whatsapp_1 = require("./whatsapp");
const notification_branding_1 = require("./notification_branding");
const REGION = "us-central1";
const GMAIL_SCOPE = [
    "https://www.googleapis.com/auth/gmail.readonly",
    "https://www.googleapis.com/auth/gmail.compose",
].join(" ");
const GMAIL_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth";
const GMAIL_TOKEN_URL = "https://oauth2.googleapis.com/token";
const GMAIL_API_URL = "https://gmail.googleapis.com/gmail/v1/users/me";
const DEFAULT_GMAIL_QUERY = "label:inbox";
const MICROSOFT_GRAPH_API_URL = "https://graph.microsoft.com/v1.0";
// La aplicación de Entra es multiinquilino y sólo admite cuentas laborales o
// educativas. Usar `organizations` permite que cada buzón se autentique contra
// su tenant de origen sin convertirlo en invitado del tenant de Capital USPEC.
const MICROSOFT_AUTHORITY_TENANT = "organizations";
const MICROSOFT_SCOPE = [
    "offline_access",
    "User.Read",
    "Mail.ReadWrite",
    "Mail.Send",
].join(" ");
const MAX_MESSAGES_PER_RUN = 200;
const GMAIL_SCAN_OVERLAP_MS = 10 * 60 * 1000;
const STALE_ALERT_MS = 10 * 60 * 1000;
const MAX_STALE_ALERTS_PER_RUN = 200;
// Máximo de respuestas detectadas antes de este cambio que se completan
// (texto, remitente, adjuntos) en cada corrida del cron.
const MAX_RESPONSE_BACKFILL_PER_RUN = 5;
function db() {
    return admin.firestore();
}
function text(value) {
    return (value ?? "").toString().trim();
}
function textList(value) {
    if (!Array.isArray(value))
        return [];
    return value.map(text).filter(Boolean);
}
function numberValue(value, fallback = 0) {
    const parsed = Number(value);
    return Number.isFinite(parsed) ? parsed : fallback;
}
function timestampValue(value) {
    return value instanceof admin.firestore.Timestamp ? value : null;
}
function normalizeText(value) {
    return text(value)
        .toLocaleLowerCase("es")
        .normalize("NFD")
        .replace(/[\u0300-\u036f]/g, "");
}
const HTML_ENTITIES = {
    nbsp: " ",
    amp: "&",
    lt: "<",
    gt: ">",
    quot: "\"",
    apos: "'",
    ndash: "–",
    mdash: "—",
    hellip: "…",
};
const WINDOWS_1252_BYTES = {
    0x20ac: 0x80, 0x201a: 0x82, 0x0192: 0x83, 0x201e: 0x84,
    0x2026: 0x85, 0x2020: 0x86, 0x2021: 0x87, 0x02c6: 0x88,
    0x2030: 0x89, 0x0160: 0x8a, 0x2039: 0x8b, 0x0152: 0x8c,
    0x017d: 0x8e, 0x2018: 0x91, 0x2019: 0x92, 0x201c: 0x93,
    0x201d: 0x94, 0x2022: 0x95, 0x2013: 0x96, 0x2014: 0x97,
    0x02dc: 0x98, 0x2122: 0x99, 0x0161: 0x9a, 0x203a: 0x9b,
    0x0153: 0x9c, 0x017e: 0x9e, 0x0178: 0x9f,
};
function mojibakeScore(value) {
    return ["Ã", "Â", "â€", "ðŸ", "ï¿½", "�"]
        .reduce((score, token) => score + value.split(token).length - 1, 0);
}
function repairMojibake(value) {
    const before = mojibakeScore(value);
    if (!before)
        return value;
    const bytes = [];
    for (const character of value) {
        const point = character.codePointAt(0) ?? 0;
        const byte = point <= 0xff ? point : WINDOWS_1252_BYTES[point];
        if (byte === undefined)
            return value;
        bytes.push(byte);
    }
    try {
        const candidate = new TextDecoder("utf-8", { fatal: true })
            .decode(Uint8Array.from(bytes));
        return mojibakeScore(candidate) < before ? candidate : value;
    }
    catch (_) {
        return value;
    }
}
function decodeHtmlEntities(value) {
    return value.replace(/&(#(?:x[0-9a-f]+|[0-9]+)|[a-z]+);/gi, (match, raw) => {
        if (!raw.startsWith("#"))
            return HTML_ENTITIES[raw.toLowerCase()] ?? match;
        const hexadecimal = raw.slice(0, 2).toLowerCase() === "#x";
        const parsed = Number.parseInt(raw.slice(hexadecimal ? 2 : 1), hexadecimal ? 16 : 10);
        return Number.isFinite(parsed) && parsed >= 0 && parsed <= 0x10ffff
            ? String.fromCodePoint(parsed)
            : match;
    });
}
/**
 * Normaliza el cuerpo que entregan Gmail y Microsoft 365. Microsoft suele
 * devolver HTML y algunos remitentes envían UTF-8 etiquetado como Windows-1252.
 * Se exporta para comprobar ambos casos sin emulador.
 *
 * @param {unknown} value Cuerpo original del proveedor.
 * @return {string} Texto plano legible.
 */
function readableEmailBody(value) {
    let output = (value ?? "").toString().replace(/\r\n?/g, "\n");
    const isHtml = /<\s*(html|body|div|p|br|table|tr|td|span|style|script|h[1-6]|ul|ol|li)\b/i
        .test(output);
    if (isHtml) {
        output = output
            .replace(/<(style|script)[^>]*>[\s\S]*?<\/\1>/gi, " ")
            .replace(/<br\s*\/?>/gi, "\n")
            .replace(/<\/(p|div|li|tr|h[1-6])\s*>/gi, "\n")
            .replace(/<li[^>]*>/gi, "• ")
            .replace(/<[^>]+>/g, " ");
    }
    return repairMojibake(decodeHtmlEntities(output))
        .replace(/[ \t]+\n/g, "\n")
        .replace(/\n[ \t]+/g, "\n")
        .replace(/[ \t]{2,}/g, " ")
        .replace(/\n{3,}/g, "\n\n")
        .trim();
}
function normalizePhone(value) {
    const digits = text(value).replace(/\D/g, "");
    return digits;
}
function safeId(value) {
    return value.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 480);
}
/**
 * Raíz del código interno: mayúsculas, sin acentos ni signos, máximo 5.
 * Debe coincidir con `GdTipoDocumental.normalizarCodigo` del cliente, porque el
 * código guardado en el maestro es el que llega aquí.
 *
 * Se exporta para poder probarla sin emulador.
 *
 * @param {unknown} value Código crudo del maestro de tipos documentales.
 * @return {string} Raíz normalizada de máximo 3 caracteres.
 */
function documentTypeCode(value) {
    return text(value)
        .toUpperCase()
        .normalize("NFD")
        .replace(/[\u0300-\u036f]/g, "")
        .replace(/[^A-Z0-9]/g, "")
        .slice(0, 3);
}
/**
 * El maestro de tipos documentales se incorporó después de que ya existían
 * expedientes y empresas operando. Por eso el código es obligatorio cuando
 * viene informado, pero su ausencia sigue siendo válida para el flujo legacy:
 * se clasifica y asigna el expediente sin inventar un código interno.
 *
 * @param {unknown} value Código crudo enviado por el cliente.
 * @return {boolean} true cuando está vacío o normaliza a tres caracteres.
 */
function validOptionalDocumentTypeCode(value) {
    const raw = text(value);
    return raw.length === 0 || documentTypeCode(raw).length === 3;
}
/**
 * `ddMMyy` en hora de Bogotá. Con la fecha en UTC, todo lo clasificado después
 * de las 7 p.m. caería en el día siguiente y el consecutivo del día no
 * coincidiría con lo que ve quien clasifica.
 *
 * Se exporta para poder probarla sin emulador.
 *
 * @param {Date} date Fecha a convertir.
 * @return {string} Día en formato `ddMMyy` según hora de Bogotá.
 */
function bogotaDayStamp(date) {
    const parts = new Intl.DateTimeFormat("en-GB", {
        timeZone: "America/Bogota",
        day: "2-digit",
        month: "2-digit",
        year: "2-digit",
    }).formatToParts(date);
    const get = (type) => parts.find((part) => part.type === type)?.value ?? "";
    return `${get("day")}${get("month")}${get("year")}`;
}
function sha256(value) {
    return (0, crypto_1.createHash)("sha256").update(value).digest("hex");
}
/**
 * Rol que el usuario tiene DENTRO de una empresa concreta.
 *
 * Sin esto solo se miraba la raiz del documento (`role`, `rol`,
 * `tipoUsuario`), y en una aplicacion multiempresa el rol vive en
 * `empresasDetalle[empresaId]`: la raiz puede estar vacia o traer el de otra
 * empresa. Es el mismo criterio que `resolveScopedRoleKey` en el cliente.
 *
 * @param {admin.firestore.DocumentData} user Documento del usuario.
 * @param {string} empresaId Empresa activa.
 * @return {string} Rol normalizado, o cadena vacia.
 */
function scopedRoleKey(user, empresaId) {
    const detail = user.empresasDetalle && typeof user.empresasDetalle === "object"
        ? user.empresasDetalle[empresaId]
        : null;
    const key = normalizeText(detail?.roleKey || detail?.role_key);
    if (key)
        return key;
    const roleId = text(detail?.roleId || user.roleId);
    if (roleId) {
        const prefix = `${empresaId}_`;
        return normalizeText(roleId.startsWith(prefix) ? roleId.slice(prefix.length) : roleId);
    }
    return normalizeText(user.role || user.rol || user.tipoUsuario);
}
/**
 * Reconoce al desarrollador, con o sin empresa activa.
 *
 * Antes solo miraba una bandera booleana y los campos de la raiz. El
 * desarrollador de esta aplicacion tambien puede venir marcado por el rol de la
 * empresa o por un `roleId` terminado en `_desarrollador`, que es como los crea
 * el sembrado; con la comprobacion vieja, quien administra el modulo caia al
 * rol por defecto y el servidor le rechazaba clasificar.
 *
 * @param {admin.firestore.DocumentData} user Documento del usuario.
 * @param {string} empresaId Empresa activa, si se conoce.
 * @return {boolean} true si es desarrollador.
 */
function isDeveloper(user, empresaId = "") {
    if (user.desarrollador === true || user.developer === true)
        return true;
    const roles = [user.role, user.rol, user.tipoUsuario]
        .map(normalizeText)
        .filter(Boolean);
    if (empresaId)
        roles.push(scopedRoleKey(user, empresaId));
    const roleId = normalizeText(user.roleId);
    if (roleId.endsWith("_desarrollador") || roleId.endsWith("_developer")) {
        return true;
    }
    return roles.some((role) => ["desarrollador", "developer", "superadmin", "administrador_sistema"].includes(role));
}
function userBelongsToEmpresa(user, empresaId) {
    // Con la empresa, para que al desarrollador se le reconozca tambien cuando
    // su marca vive dentro de esa empresa y no en la raiz.
    if (isDeveloper(user, empresaId))
        return true;
    if (textList(user.empresas).includes(empresaId))
        return true;
    const detail = user.empresasDetalle;
    if (detail && typeof detail === "object" && !Array.isArray(detail)) {
        return Object.prototype.hasOwnProperty.call(detail, empresaId);
    }
    return text(user.empresaId || user.empresa) === empresaId;
}
/**
 * Se exporta para poder probar la jerarquía de roles sin emulador.
 *
 * @param {unknown} value Rol tal como quedó escrito en Firestore.
 * @return {CorreoRole|null} Rol normalizado, o null si no se reconoce.
 */
function normalizeRole(value) {
    const role = normalizeText(value);
    // Los mismos textos que `GdRolCorrespondencia.desdeTexto` del cliente.
    if ([
        "administrador", "admin", "manager", "gestor", "superadmin",
        "desarrollador", "developer",
    ].includes(role)) {
        return "administrador";
    }
    // "clasificador y asignador" es como se nombró el rol en la reunión; se
    // aceptan las formas con las que puede haber quedado escrito a mano.
    if ([
        "clasificador",
        "clasificadora",
        "asignador",
        "clasificador_asignador",
        "clasificador y asignador",
    ].includes(role)) {
        return "clasificador";
    }
    if (["operador", "operator"].includes(role))
        return "operador";
    if (["visor", "viewer", "lectura"].includes(role))
        return "visor";
    return null;
}
async function findUserByIdentity(identity) {
    const direct = await db().collection("TBL_USUARIOS").doc(identity).get();
    if (direct.exists)
        return direct;
    const byUid = await db()
        .collection("TBL_USUARIOS")
        .where("uid", "==", identity)
        .limit(1)
        .get();
    if (!byUid.empty)
        return byUid.docs[0];
    const byCedula = await db()
        .collection("TBL_USUARIOS")
        .where("cedula", "==", identity)
        .limit(1)
        .get();
    return byCedula.empty ? null : byCedula.docs[0];
}
const CORREO_APPS = new Set(["correodashboard", "correo"]);
/**
 * ¿Tiene el módulo Correo en esta empresa? Con los módulos por empresa, igual
 * que `userHasApp(user, 'correodashboard', empresaId)` del cliente.
 *
 * @param {object} user Ficha de TBL_USUARIOS.
 * @param {string} empresaId Empresa activa.
 * @return {boolean} true si la app está asignada en esa empresa.
 */
function tieneAppCorreo(user, empresaId) {
    return (0, apps_por_empresa_1.appsDeEmpresa)(user, empresaId)
        .some((app) => CORREO_APPS.has(normalizeText(app)));
}
/**
 * Nivel que dice la ficha cuando no hay asignación en TBL_CORREO_ROLES. Es
 * espejo de `resolveCorrespondenceRole` (gd_permisos.dart), 28 sep 2026:
 *  - La empresa manda: un `rolCorreo` escrito en el bloque de la empresa se
 *    usa tal cual, y si está vacío o no se reconoce es Visor (se le quitó el
 *    nivel a propósito; no se recupera el de la raíz).
 *  - La raíz solo cuenta si es de esta empresa (la principal).
 *  - Sin ninguna decisión: Operador, salvo que su rol general sea de
 *    administración.
 *
 * @param {object} user Ficha de TBL_USUARIOS.
 * @param {string} empresaId Empresa activa.
 * @return {CorreoRole} Nivel efectivo por la ficha.
 */
function nivelCorreoDeFicha(user, empresaId) {
    const detalle = user.empresasDetalle && typeof user.empresasDetalle === "object"
        ? user.empresasDetalle[empresaId]
        : null;
    const scoped = detalle && typeof detalle === "object" ? detalle : null;
    if (scoped && Object.prototype.hasOwnProperty.call(scoped, "rolCorreo")) {
        return normalizeRole(scoped.rolCorreo) ?? "visor";
    }
    const raiz = (0, apps_por_empresa_1.raizEsDeEmpresa)(user, empresaId);
    if (raiz) {
        const root = normalizeRole(user.rolCorreo);
        if (root)
            return root;
    }
    const general = scoped?.roleKey ?? scoped?.role ?? scoped?.rol ??
        (raiz ? (user.role ?? user.rol ?? user.tipoUsuario) : undefined);
    return normalizeRole(general) === "administrador" ? "administrador" : "operador";
}
async function resolveCorreoRole(userId, user, empresaId) {
    // Un inhabilitado no opera Correo, aunque le quede una sesión viva de
    // antes (ver acceso.ts).
    if ((0, acceso_1.motivoAccesoBloqueado)(user) !== null)
        return null;
    if (isDeveloper(user, empresaId))
        return "administrador";
    // Inhabilitado o trasladado fuera de ESTA empresa: aquí no opera.
    if ((0, acceso_1.empresasDe)(user).includes(empresaId) &&
        !(0, acceso_1.empresasSeleccionables)(user).includes(empresaId)) {
        return null;
    }
    // Sin el módulo en esta empresa no hay nivel, aunque quede una asignación
    // vieja en TBL_CORREO_ROLES: retirar la app retira el acceso.
    if (!userBelongsToEmpresa(user, empresaId) || !tieneAppCorreo(user, empresaId)) {
        return null;
    }
    // Manda `TBL_CORREO_ROLES` (la asignación canónica, protegida por reglas)
    // sobre `rolCorreo` de la ficha: es lo que escribe Admin > Roles de
    // Correspondencia y lo mismo que usa el cliente.
    const byId = await db()
        .collection("TBL_CORREO_ROLES")
        .doc(`${safeId(empresaId)}_${safeId(userId)}`)
        .get();
    const fromDoc = byId.exists && text(byId.get("empresaId")) === empresaId
        ? normalizeRole(byId.get("rol"))
        : null;
    if (fromDoc)
        return fromDoc;
    const byFields = await db()
        .collection("TBL_CORREO_ROLES")
        .where("empresaId", "==", empresaId)
        .where("usuarioId", "==", userId)
        .limit(5)
        .get();
    for (const doc of byFields.docs) {
        const fromFields = normalizeRole(doc.get("rol"));
        if (fromFields)
            return fromFields;
    }
    // Un texto que no se reconoce en la tabla NO corta aquí: se sigue con la
    // ficha, igual que en el cliente.
    return nivelCorreoDeFicha(user, empresaId);
}
/**
 * Id de la ficha de quien llama, sacado del token de Auth v2 que firma
 * `authIniciarSesion` (claim `userDocId`, uid `todo_<sha256>`). Nunca se
 * toma del cuerpo de la petición: con eso cualquiera con sesión podía actuar
 * como otra persona (28 sep 2026).
 *
 * @param {string|undefined} uid UID de Firebase Auth.
 * @param {object|undefined} claims Claims del token.
 * @return {string} El id de TBL_USUARIOS, o vacío si el token no lo acredita.
 */
function userDocIdDelToken(uid, claims) {
    const userDocId = text(claims?.userDocId);
    if (!uid || !userDocId || claims?.authVersion !== 2)
        return "";
    const esperado = `todo_${(0, crypto_1.createHash)("sha256").update(userDocId, "utf8").digest("hex")}`;
    return uid === esperado ? userDocId : "";
}
async function fichaDelToken(uid, claims) {
    const userDocId = userDocIdDelToken(uid, claims);
    if (!userDocId)
        return null;
    const snap = await db().collection("TBL_USUARIOS").doc(userDocId).get();
    return snap.exists ? snap : null;
}
/**
 * Se exporta para poder probar la jerarquía de roles sin emulador.
 *
 * @param {CorreoRole} role Rol del usuario.
 * @param {Array} allowed Roles mínimos aceptados.
 * @return {boolean} true si el rol alcanza alguno de los permitidos.
 */
function roleAllows(role, allowed) {
    const hierarchy = {
        visor: 1,
        operador: 2,
        clasificador: 3,
        administrador: 4,
    };
    return allowed.some((candidate) => hierarchy[role] >= hierarchy[candidate]);
}
async function requireCorreoAccess(data, context, allowedRoles) {
    const empresaId = text(data?.empresaId);
    // Las acciones de Correo manejan OAuth y envíos externos: la identidad sale
    // del token de Auth v2, nunca de un userId o cédula que mande el cliente.
    if (!empresaId || !context.auth) {
        throw new functions.https.HttpsError("unauthenticated", "Se requiere una sesión autenticada y empresaId.");
    }
    const userSnap = await fichaDelToken(context.auth.uid, context.auth.token);
    if (!userSnap) {
        throw new functions.https.HttpsError("unauthenticated", "Se requiere una sesión segura. Cierra sesión y vuelve a entrar.");
    }
    const user = userSnap.data() ?? {};
    if (!userBelongsToEmpresa(user, empresaId)) {
        throw new functions.https.HttpsError("permission-denied", "No perteneces a la empresa seleccionada.");
    }
    const role = await resolveCorreoRole(userSnap.id, user, empresaId);
    if (!role || !roleAllows(role, allowedRoles)) {
        throw new functions.https.HttpsError("permission-denied", "No tienes permisos para esta acción en Correo.");
    }
    return { empresaId, userId: userSnap.id, role };
}
function accountFromSnapshot(snap) {
    const data = snap.data() ?? {};
    return {
        id: snap.id,
        empresaId: text(data.empresaId),
        email: text(data.email),
        nombre: text(data.nombre || data.email),
        activa: data.activa !== false,
        gmailQuery: text(data.gmailQuery) || DEFAULT_GMAIL_QUERY,
        procesarHistoricos: data.procesarHistoricos === true,
        baselineCompletedAt: timestampValue(data.baselineCompletedAt),
        ultimaRevisionAt: timestampValue(data.ultimaRevisionAt),
        enviosBaselineCompletedAt: timestampValue(data.enviosBaselineCompletedAt),
        ultimaRevisionEnviosAt: timestampValue(data.ultimaRevisionEnviosAt),
        proveedor: normalizeText(data.proveedor) === "microsoft" ? "microsoft" : "gmail",
    };
}
function ruleFromSnapshot(snap) {
    const data = snap.data() ?? {};
    const mode = normalizeText(data.modoCoincidencia || data.matchMode);
    const palabrasClave = textList(data.palabrasClave || data.keywords);
    const remitentes = textList(data.remitentes || data.senders);
    const rawFilterType = normalizeText(data.tipoFiltro || data.filterType);
    const category = text(data.categoria) || "General";
    const tipoFiltro = rawFilterType === "remitente" || rawFilterType === "sender"
        ? "remitente"
        : rawFilterType === "combinado" || rawFilterType === "combined"
            ? "combinado"
            : remitentes.length > 0 && palabrasClave.length > 0
                ? "combinado"
                : remitentes.length > 0
                    ? "remitente"
                    : "palabra";
    return {
        id: snap.id,
        nombre: text(data.nombre) || "Regla sin nombre",
        activa: data.activa !== false,
        prioridad: numberValue(data.prioridad, 0),
        categoria: category,
        palabrasClave,
        modoCoincidencia: mode === "todas" || mode === "all" ? "todas" : "alguna",
        buscarEn: textList(data.buscarEn || data.searchFields),
        remitentes,
        asuntoContiene: textList(data.asuntoContiene || data.subjectContains),
        listadoId: text(data.listadoId || data.notificationListId),
        tipoFiltro,
        icono: correoFilterIcon(data.icono || data.emoji, category),
        crearCorrespondencia: data.crearCorrespondencia === true ||
            normalizeText(data.accionCoincidencia) === "correspondencia",
        tipoDocumental: text(data.tipoDocumental) || category,
    };
}
function correoFilterIcon(value, category) {
    const configured = text(value);
    if (configured)
        return configured;
    const normalized = normalizeText(category);
    if (normalized.includes("tutela") ||
        normalized.includes("derecho") ||
        normalized.includes("jurid"))
        return "⚖️";
    if (normalized.includes("requerimiento"))
        return "📌";
    if (normalized.includes("mejora"))
        return "📝";
    if (normalized.includes("pqr"))
        return "📬";
    if (normalized.includes("factura"))
        return "🧾";
    if (normalized.includes("urgente") || normalized.includes("alerta"))
        return "🚨";
    return "📩";
}
function ruleMatches(rule, message) {
    // Acuerdo operativo: las palabras clave se buscan exclusivamente en el
    // asunto. Remitentes y restricciones adicionales se validan aparte.
    const haystack = normalizeText(message.asunto);
    const words = rule.palabrasClave.map(normalizeText).filter(Boolean);
    const matched = words.filter((word) => haystack.includes(word));
    const keywordMatches = words.length > 0 &&
        (rule.modoCoincidencia === "todas"
            ? matched.length === words.length
            : matched.length > 0);
    const sender = normalizeText(message.remitente);
    const normalizedSenders = rule.remitentes.map(normalizeText).filter(Boolean);
    const senderMatches = normalizedSenders.length > 0 &&
        normalizedSenders.some((candidate) => sender.includes(candidate));
    const filterMatches = rule.tipoFiltro === "remitente"
        ? senderMatches
        : rule.tipoFiltro === "combinado"
            ? keywordMatches && senderMatches
            : keywordMatches;
    if (!filterMatches)
        return { matches: false, palabrasClave: [] };
    const subject = normalizeText(message.asunto);
    if (rule.asuntoContiene.length &&
        !rule.asuntoContiene.map(normalizeText).some((candidate) => subject.includes(candidate))) {
        return { matches: false, palabrasClave: [] };
    }
    return { matches: true, palabrasClave: matched };
}
function encryptionKey() {
    const configured = text(process.env.CORREO_TOKEN_ENCRYPTION_KEY);
    if (!configured)
        throw new Error("CORREO_TOKEN_ENCRYPTION_KEY_MISSING");
    try {
        const parsed = Buffer.from(configured, "base64");
        if (parsed.length === 32)
            return parsed;
    }
    catch (_) {
        // Se deriva una clave SHA-256 desde una contraseña si no llega en base64.
    }
    return (0, crypto_1.createHash)("sha256").update(configured).digest();
}
function encrypt(value) {
    const iv = (0, crypto_1.randomBytes)(12);
    const cipher = (0, crypto_1.createCipheriv)("aes-256-gcm", encryptionKey(), iv);
    const encrypted = Buffer.concat([cipher.update(value, "utf8"), cipher.final()]);
    const tag = cipher.getAuthTag();
    return `${iv.toString("base64url")}.${tag.toString("base64url")}.${encrypted.toString("base64url")}`;
}
function decrypt(value) {
    const [ivRaw, tagRaw, encryptedRaw] = text(value).split(".");
    if (!ivRaw || !tagRaw || !encryptedRaw)
        throw new Error("CORREO_TOKEN_INVALID");
    const decipher = (0, crypto_1.createDecipheriv)("aes-256-gcm", encryptionKey(), Buffer.from(ivRaw, "base64url"));
    decipher.setAuthTag(Buffer.from(tagRaw, "base64url"));
    return Buffer.concat([
        decipher.update(Buffer.from(encryptedRaw, "base64url")),
        decipher.final(),
    ]).toString("utf8");
}
function gmailOAuthConfig(required = true) {
    const clientId = text(process.env.GMAIL_OAUTH_CLIENT_ID);
    const clientSecret = text(process.env.GMAIL_OAUTH_CLIENT_SECRET);
    const projectId = text(process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT);
    const redirectUri = text(process.env.GMAIL_OAUTH_REDIRECT_URI) ||
        (projectId ? `https://${REGION}-${projectId}.cloudfunctions.net/correoGmailCallback` : "");
    if (required && (!clientId || !clientSecret || !redirectUri)) {
        throw new Error("GMAIL_OAUTH_NOT_CONFIGURED");
    }
    return { clientId, clientSecret, redirectUri };
}
function microsoftOAuthConfig(required = true) {
    const clientId = text(process.env.MICROSOFT_OAUTH_CLIENT_ID);
    const clientSecret = text(process.env.MICROSOFT_OAUTH_CLIENT_SECRET);
    const projectId = text(process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT);
    const redirectUri = text(process.env.MICROSOFT_OAUTH_REDIRECT_URI) ||
        (projectId
            ? `https://${REGION}-${projectId}.cloudfunctions.net/correoMicrosoftCallback`
            : "");
    if (required && (!clientId || !clientSecret || !redirectUri)) {
        throw new Error("MICROSOFT_OAUTH_NOT_CONFIGURED");
    }
    return { clientId, clientSecret, redirectUri };
}
function microsoftOAuthEndpoint(action) {
    return `https://login.microsoftonline.com/${MICROSOFT_AUTHORITY_TENANT}` +
        `/oauth2/v2.0/${action}`;
}
async function getGmailAccessToken(accountId) {
    const credential = await db().collection("TBL_CORREO_CREDENCIALES").doc(accountId).get();
    if (!credential.exists)
        throw new Error("GMAIL_CREDENTIAL_NOT_FOUND");
    const refreshToken = decrypt(text(credential.get("refreshTokenEncrypted")));
    const config = gmailOAuthConfig();
    const body = new URLSearchParams({
        client_id: config.clientId,
        client_secret: config.clientSecret,
        refresh_token: refreshToken,
        grant_type: "refresh_token",
    });
    const response = await fetch(GMAIL_TOKEN_URL, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: body.toString(),
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 200);
        throw new Error(`GMAIL_TOKEN_REFRESH_${response.status}:${detail}`);
    }
    const payload = (await response.json());
    const accessToken = text(payload.access_token);
    if (!accessToken)
        throw new Error("GMAIL_TOKEN_EMPTY");
    return accessToken;
}
async function getMicrosoftAccessToken(accountId) {
    const credential = await db()
        .collection("TBL_CORREO_CREDENCIALES")
        .doc(accountId)
        .get();
    if (!credential.exists)
        throw new Error("MICROSOFT_CREDENTIAL_NOT_FOUND");
    const refreshToken = decrypt(text(credential.get("refreshTokenEncrypted")));
    const config = microsoftOAuthConfig();
    const body = new URLSearchParams({
        client_id: config.clientId,
        client_secret: config.clientSecret,
        refresh_token: refreshToken,
        grant_type: "refresh_token",
        scope: MICROSOFT_SCOPE,
    });
    const response = await fetch(microsoftOAuthEndpoint("token"), {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: body.toString(),
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 300);
        throw new Error(`MICROSOFT_TOKEN_REFRESH_${response.status}:${detail}`);
    }
    const payload = (await response.json());
    const accessToken = text(payload.access_token);
    if (!accessToken)
        throw new Error("MICROSOFT_TOKEN_EMPTY");
    return accessToken;
}
async function accountAccessToken(account) {
    return account.proveedor === "microsoft"
        ? getMicrosoftAccessToken(account.id)
        : getGmailAccessToken(account.id);
}
async function gmailRequest(accessToken, path, query) {
    const url = new URL(`${GMAIL_API_URL}${path}`);
    Object.entries(query ?? {}).forEach(([key, value]) => url.searchParams.set(key, value));
    const response = await fetch(url, {
        headers: { Authorization: `Bearer ${accessToken}`, Accept: "application/json" },
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 300);
        throw new Error(`GMAIL_API_${response.status}:${detail}`);
    }
    return (await response.json());
}
async function gmailPost(accessToken, path, body, method = "POST") {
    const response = await fetch(`${GMAIL_API_URL}${path}`, {
        method,
        headers: {
            "Authorization": `Bearer ${accessToken}`,
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 500);
        throw new Error(`GMAIL_API_${response.status}:${detail}`);
    }
    return (await response.json());
}
async function graphRequest(accessToken, path, query) {
    const url = new URL(`${MICROSOFT_GRAPH_API_URL}${path}`);
    Object.entries(query ?? {}).forEach(([key, value]) => url.searchParams.set(key, value));
    const response = await fetch(url, {
        headers: {
            Authorization: `Bearer ${accessToken}`,
            Accept: "application/json",
            Prefer: 'outlook.body-content-type="text"',
        },
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 500);
        throw new Error(`MICROSOFT_GRAPH_${response.status}:${detail}`);
    }
    return (await response.json());
}
async function graphWrite(accessToken, path, body, method = "POST") {
    const response = await fetch(`${MICROSOFT_GRAPH_API_URL}${path}`, {
        method,
        headers: {
            Authorization: `Bearer ${accessToken}`,
            Accept: "application/json",
            ...(body ? { "Content-Type": "application/json" } : {}),
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
    });
    if (!response.ok) {
        const detail = (await response.text()).slice(0, 500);
        throw new Error(`MICROSOFT_GRAPH_${response.status}:${detail}`);
    }
    if (response.status === 202 || response.status === 204)
        return {};
    return (await response.json());
}
function decodeBase64Url(value) {
    const raw = text(value);
    if (!raw)
        return "";
    try {
        return Buffer.from(raw, "base64url").toString("utf8");
    }
    catch (_) {
        return "";
    }
}
function extractBody(payload) {
    if (!payload || typeof payload !== "object")
        return "";
    const mimeType = normalizeText(payload.mimeType);
    if (mimeType === "text/plain")
        return decodeBase64Url(payload.body?.data);
    const parts = Array.isArray(payload.parts) ? payload.parts : [];
    const plainPart = parts.find((part) => normalizeText(part?.mimeType) === "text/plain");
    if (plainPart) {
        const plain = extractBody(plainPart);
        if (plain)
            return plain;
    }
    for (const part of parts) {
        const body = extractBody(part);
        if (body)
            return body;
    }
    const decoded = decodeBase64Url(payload.body?.data);
    if (mimeType !== "text/html")
        return decoded;
    return decoded
        .replace(/<style[\s\S]*?<\/style>/gi, " ")
        .replace(/<script[\s\S]*?<\/script>/gi, " ")
        .replace(/<br\s*\/?>/gi, "\n")
        .replace(/<\/p>/gi, "\n")
        .replace(/<[^>]+>/g, " ")
        .replace(/&nbsp;/gi, " ")
        .replace(/&amp;/gi, "&")
        .replace(/&lt;/gi, "<")
        .replace(/&gt;/gi, ">")
        .replace(/[ \t]+/g, " ")
        .replace(/\n{3,}/g, "\n\n")
        .trim();
}
function headersFromPayload(payload) {
    const headers = Array.isArray(payload?.headers) ? payload.headers : [];
    return Object.fromEntries(headers.map((header) => [normalizeText(header?.name), text(header?.value)]));
}
function collectAttachments(payload, output = []) {
    if (!payload || typeof payload !== "object")
        return output;
    const filename = text(payload.filename);
    const attachmentId = text(payload.body?.attachmentId);
    if (filename && attachmentId) {
        output.push({
            filename,
            attachmentId,
            mimeType: text(payload.mimeType) || "application/octet-stream",
            size: numberValue(payload.body?.size),
        });
    }
    const parts = Array.isArray(payload.parts) ? payload.parts : [];
    parts.forEach((part) => collectAttachments(part, output));
    return output;
}
function extractEmailAddress(value) {
    const raw = text(value);
    const bracket = raw.match(/<([^>]+)>/);
    const candidate = text(bracket?.[1] || raw).replace(/^mailto:/i, "");
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(candidate) ? candidate : "";
}
function mimeHeader(value) {
    if (/^[\x20-\x7E]*$/.test(value))
        return value;
    return `=?UTF-8?B?${Buffer.from(value, "utf8").toString("base64")}?=`;
}
function wrapBase64(value) {
    return value.toString("base64").replace(/.{1,76}/g, "$&\r\n").trimEnd();
}
function buildReplyMime(input) {
    const headers = [
        `From: ${input.from}`,
        `To: ${input.to}`,
        ...(input.cc?.length ? [`Cc: ${input.cc.join(", ")}`] : []),
        `Subject: ${mimeHeader(input.subject)}`,
        "MIME-Version: 1.0",
        ...(input.inReplyTo
            ? [`In-Reply-To: ${input.inReplyTo}`, `References: ${input.inReplyTo}`]
            : []),
    ];
    if (!input.attachments.length) {
        return [
            ...headers,
            "Content-Type: text/plain; charset=UTF-8",
            "Content-Transfer-Encoding: base64",
            "",
            wrapBase64(Buffer.from(input.body, "utf8")),
        ].join("\r\n");
    }
    const boundary = `capital_uspec_${(0, crypto_1.randomBytes)(18).toString("hex")}`;
    const parts = [
        ...headers,
        `Content-Type: multipart/mixed; boundary="${boundary}"`,
        "",
        `--${boundary}`,
        "Content-Type: text/plain; charset=UTF-8",
        "Content-Transfer-Encoding: base64",
        "",
        wrapBase64(Buffer.from(input.body, "utf8")),
    ];
    input.attachments.forEach((attachment) => {
        parts.push(`--${boundary}`, `Content-Type: ${attachment.mimeType}; name="${mimeHeader(attachment.filename)}"`, "Content-Transfer-Encoding: base64", `Content-Disposition: attachment; filename="${mimeHeader(attachment.filename)}"`, "", wrapBase64(attachment.bytes));
    });
    parts.push(`--${boundary}--`, "");
    return parts.join("\r\n");
}
/**
 * Envía un correo nuevo (no una respuesta) desde un buzón conectado de la
 * empresa. Lo usan los avisos de pago de Tesorería: el buzón lo elige
 * Desarrollo en Admin y debe pertenecer a la misma empresa.
 *
 * @param {object} input Empresa, buzón, destino, asunto y cuerpos HTML/texto.
 * @return {Promise<object>} Id del mensaje y buzón remitente.
 */
async function enviarCorreoDesdeCuenta(input) {
    const to = extractEmailAddress(input.to);
    if (!to)
        throw new Error("Correo de destino inválido.");
    const account = await db().collection("TBL_CORREO_CUENTAS").doc(input.cuentaId).get();
    if (!account.exists || text(account.get("empresaId")) !== input.empresaId) {
        throw new Error("El buzón de envío ya no está disponible en esta empresa.");
    }
    const desde = text(account.get("email"));
    if (normalizeText(account.get("proveedor")) === "microsoft") {
        const token = await getMicrosoftAccessToken(input.cuentaId);
        await graphWrite(token, "/me/sendMail", {
            message: {
                subject: input.subject,
                body: { contentType: "HTML", content: input.html },
                toRecipients: [{ emailAddress: { address: to } }],
            },
            saveToSentItems: true,
        });
        return { messageId: "", desde };
    }
    const token = await getGmailAccessToken(input.cuentaId);
    const boundary = `capital_uspec_${(0, crypto_1.randomBytes)(18).toString("hex")}`;
    const mime = [
        `From: ${desde}`,
        `To: ${to}`,
        `Subject: ${mimeHeader(input.subject)}`,
        "MIME-Version: 1.0",
        `Content-Type: multipart/alternative; boundary="${boundary}"`,
        "",
        `--${boundary}`,
        "Content-Type: text/plain; charset=UTF-8",
        "Content-Transfer-Encoding: base64",
        "",
        wrapBase64(Buffer.from(input.texto, "utf8")),
        `--${boundary}`,
        "Content-Type: text/html; charset=UTF-8",
        "Content-Transfer-Encoding: base64",
        "",
        wrapBase64(Buffer.from(input.html, "utf8")),
        `--${boundary}--`,
        "",
    ].join("\r\n");
    const raw = Buffer.from(mime, "utf8").toString("base64")
        .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const sent = await gmailPost(token, "/messages/send", { raw });
    return { messageId: text(sent.id), desde };
}
async function getGmailMessage(accessToken, gmailMessageId) {
    // El acuerdo operativo exige clasificar únicamente con metadatos. Usar
    // `metadata` evita descargar el cuerpo y los adjuntos, reduce latencia y
    // elimina los falsos positivos provocados por texto interno del mensaje.
    const raw = await gmailRequest(accessToken, `/messages/${encodeURIComponent(gmailMessageId)}`, {
        format: "metadata",
    });
    const headers = headersFromPayload(raw.payload);
    const rawDate = text(headers.date);
    const parsedDate = rawDate ? new Date(rawDate) : new Date(numberValue(raw.internalDate, Date.now()));
    return {
        gmailMessageId: text(raw.id || gmailMessageId),
        gmailThreadId: text(raw.threadId),
        remitente: text(headers.from),
        asunto: text(headers.subject) || "(Sin asunto)",
        cuerpo: "",
        fecha: Number.isNaN(parsedDate.getTime()) ? new Date() : parsedDate,
    };
}
function microsoftSender(raw) {
    const email = text(raw?.from?.emailAddress?.address);
    const name = text(raw?.from?.emailAddress?.name);
    if (name && email)
        return `${name} <${email}>`;
    return email || name;
}
function parseMicrosoftMessage(raw) {
    const received = new Date(text(raw?.receivedDateTime));
    return {
        gmailMessageId: text(raw?.id),
        gmailThreadId: text(raw?.conversationId),
        remitente: microsoftSender(raw),
        asunto: text(raw?.subject) || "(Sin asunto)",
        cuerpo: "",
        fecha: Number.isNaN(received.getTime()) ? new Date() : received,
        internetMessageId: text(raw?.internetMessageId),
    };
}
async function listMicrosoftMessages(accessToken) {
    const result = await graphRequest(accessToken, "/me/mailFolders/inbox/messages", {
        "$select": [
            "id",
            "conversationId",
            "from",
            "subject",
            "receivedDateTime",
            "internetMessageId",
        ].join(","),
        "$orderby": "receivedDateTime desc",
        "$top": `${MAX_MESSAGES_PER_RUN}`,
    });
    return (result.value ?? [])
        .map(parseMicrosoftMessage)
        .filter((message) => message.gmailMessageId)
        .reverse();
}
async function getGmailOutboundMessage(accessToken, messageId) {
    const raw = await gmailRequest(accessToken, `/messages/${encodeURIComponent(messageId)}`, { format: "metadata" });
    const headers = headersFromPayload(raw.payload);
    const rawDate = text(headers.date);
    const parsedDate = rawDate
        ? new Date(rawDate)
        : new Date(numberValue(raw.internalDate, Date.now()));
    return {
        providerMessageId: text(raw.id || messageId),
        providerThreadId: text(raw.threadId),
        destinatarios: text(headers.to),
        asunto: text(headers.subject) || "(Sin asunto)",
        fecha: Number.isNaN(parsedDate.getTime()) ? new Date() : parsedDate,
        internetMessageId: text(headers["message-id"]),
        remitente: text(headers.from),
    };
}
async function getGmailOutboundBody(accessToken, messageId) {
    const raw = await gmailRequest(accessToken, `/messages/${encodeURIComponent(messageId)}`, { format: "full" });
    return {
        cuerpo: readableEmailBody(extractBody(raw.payload)),
        adjuntos: collectAttachments(raw.payload).map((item) => item.filename),
        remitente: text(headersFromPayload(raw.payload).from),
    };
}
async function listGmailOutboundMessages(accessToken, since) {
    const after = Math.floor((since.toMillis() - GMAIL_SCAN_OVERLAP_MS) / 1000);
    const list = await gmailRequest(accessToken, "/messages", {
        q: `in:sent after:${Math.max(0, after)}`,
        maxResults: `${MAX_MESSAGES_PER_RUN}`,
    });
    const messages = [];
    const refs = (list.messages ?? [])
        .map((item) => text(item.id))
        .filter(Boolean)
        .reverse();
    for (const messageId of refs) {
        messages.push(await getGmailOutboundMessage(accessToken, messageId));
    }
    return messages;
}
function parseMicrosoftOutboundMessage(raw) {
    const sent = new Date(text(raw?.sentDateTime));
    const recipients = Array.isArray(raw?.toRecipients)
        ? raw.toRecipients
            .map((item) => text(item?.emailAddress?.address))
            .filter(Boolean)
            .join(", ")
        : "";
    return {
        providerMessageId: text(raw?.id),
        providerThreadId: text(raw?.conversationId),
        destinatarios: recipients,
        asunto: text(raw?.subject) || "(Sin asunto)",
        fecha: Number.isNaN(sent.getTime()) ? new Date() : sent,
        internetMessageId: text(raw?.internetMessageId),
        // `sender` es quien realmente pulsó Enviar cuando se envía "en nombre de";
        // `from` es el buzón. Se prefiere la persona.
        remitente: microsoftSender({ from: raw?.sender }) || microsoftSender(raw),
    };
}
async function getMicrosoftOutboundBody(accessToken, messageId) {
    const raw = await graphRequest(accessToken, `/me/messages/${encodeURIComponent(messageId)}`, { "$select": "body,hasAttachments,from,sender" });
    const attachments = raw?.hasAttachments
        ? await graphRequest(accessToken, `/me/messages/${encodeURIComponent(messageId)}/attachments`, { "$select": "name,isInline" })
        : { value: [] };
    return {
        cuerpo: readableEmailBody(raw?.body?.content),
        adjuntos: (attachments.value ?? [])
            .filter((item) => item?.isInline !== true)
            .map((item) => text(item?.name))
            .filter(Boolean),
        remitente: microsoftSender({ from: raw?.sender }) || microsoftSender(raw),
    };
}
async function getOutboundBody(account, accessToken, providerMessageId) {
    try {
        return account.proveedor === "microsoft"
            ? await getMicrosoftOutboundBody(accessToken, providerMessageId)
            : await getGmailOutboundBody(accessToken, providerMessageId);
    }
    catch (error) {
        // El cuerpo es informativo: si no se puede leer, la respuesta igual queda
        // trazada como contestada.
        functions.logger.warn("correo.outbound.body", {
            cuentaId: account.id,
            messageId: providerMessageId,
            error: `${error}`,
        });
        return { cuerpo: "", adjuntos: [], remitente: "" };
    }
}
const signatureCandidatesCache = new Map();
function signaturePattern(words) {
    const clean = words.map(normalizeText).filter((w) => w.length > 1);
    if (clean.length < 2)
        return null;
    const escaped = clean.map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
    // Entre palabra y palabra caben hasta dos más: "María [Fernanda] Gómez".
    const gap = "\\s+(?:\\S+\\s+){0,2}";
    return new RegExp(`(^|[^a-z0-9])${escaped.join(gap)}([^a-z0-9]|$)`);
}
// Personal de la empresa con los patrones de nombre que pueden aparecer en
// una firma: el nombre completo y "primer nombre + primer apellido".
async function signatureCandidates(empresaId) {
    const cached = signatureCandidatesCache.get(empresaId);
    if (cached && Date.now() - cached.at < 5 * 60 * 1000)
        return cached.users;
    const users = db().collection("TBL_USUARIOS");
    const [byArray, byField] = await Promise.all([
        users.where("empresas", "array-contains", empresaId).get(),
        users.where("empresaId", "==", empresaId).get(),
    ]);
    const seen = new Map();
    for (const doc of [...byArray.docs, ...byField.docs]) {
        if (seen.has(doc.id))
            continue;
        const data = doc.data();
        const full = text(data.nombre ||
            data.nombreCompleto ||
            `${text(data.nombres || data.primerNombre)} ${text(data.apellidos || data.primerApellido)}`);
        const nombres = text(data.nombres || data.primerNombre).split(/\s+/);
        const apellidos = text(data.apellidos || data.primerApellido).split(/\s+/);
        const patrones = [
            signaturePattern(full.split(/\s+/)),
            signaturePattern([nombres[0], apellidos[0]]),
        ].filter((p) => p !== null);
        if (!full || patrones.length === 0)
            continue;
        seen.set(doc.id, { id: doc.id, nombre: full, patrones });
    }
    const list = [...seen.values()];
    signatureCandidatesCache.set(empresaId, { at: Date.now(), users: list });
    return list;
}
// Parte del correo que escribió quien contesta: se corta en la primera marca
// de texto citado (De:, From:, "El ... escribió:", etc.).
function ownReplyText(cuerpo) {
    const lines = cuerpo.replace(/\r/g, "").split("\n");
    const own = [];
    for (const line of lines) {
        const t = line.trim();
        if (/^(de|from|enviado|sent|para|to)\s*:/i.test(t) ||
            /^-{3,}\s*(mensaje original|original message|forwarded)/i.test(t) ||
            /^(el|on)\s.+(escribi[oó]|wrote)\s*:?$/i.test(t) ||
            t.startsWith(">")) {
            break;
        }
        own.push(t);
    }
    return normalizeText(own.join("\n")).replace(/\s+/g, " ");
}
// Quién firmó la respuesta. Solo se atribuye cuando coincide exactamente una
// persona de la empresa; con dudas se deja vacío antes que inventar.
async function matchSignature(empresaId, cuerpo) {
    const own = ownReplyText(cuerpo);
    if (!own || !empresaId)
        return null;
    const candidates = await signatureCandidates(empresaId);
    const byFull = candidates.filter((c) => c.patrones[0]?.test(own));
    if (byFull.length === 1)
        return { id: byFull[0].id, nombre: byFull[0].nombre };
    if (byFull.length > 1)
        return null;
    const byShort = candidates.filter((c) => c.patrones.some((p) => p.test(own)));
    return byShort.length === 1
        ? { id: byShort[0].id, nombre: byShort[0].nombre }
        : null;
}
// Campos con los que se describe una respuesta detectada en el buzón:
// quién la contestó, qué decía y qué adjuntos llevaba.
async function detectedResponseDetail(expediente, body, fallback) {
    const remitente = body.remitente || fallback.remitente;
    // El buzón es de la empresa y la respuesta sale del mismo buzón en que
    // entró: el remitente no dice quién fue. La persona sale del responsable
    // asignado; si no hay, de la firma del correo.
    let respondidoPorId = text(expediente.responsableId);
    let respondidoPorNombre = text(expediente.responsableNombre);
    let respondidoPorOrigen = respondidoPorId ? "responsable" : "";
    if (!respondidoPorId && body.cuerpo) {
        const firmante = await matchSignature(text(expediente.empresaId), body.cuerpo);
        if (firmante) {
            respondidoPorId = firmante.id;
            respondidoPorNombre = firmante.nombre;
            respondidoPorOrigen = "firma";
        }
    }
    return {
        respuestaRemitente: remitente,
        respondidoPorId,
        respondidoPorNombre,
        respondidoPorOrigen,
        respuestaAdjuntosNombres: body.adjuntos,
        respuestaDetalleAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(text(expediente.respuestaAsunto)
            ? {}
            : { respuestaAsunto: fallback.asunto }),
        ...(text(expediente.respuestaCuerpo) || !body.cuerpo
            ? {}
            : { respuestaCuerpo: body.cuerpo }),
    };
}
// Respuestas que el cron detectó antes de que se guardara el detalle: se
// completan de a pocas por corrida hasta que no quede ninguna sin
// `respuestaDetalleAt`.
async function backfillDetectedResponses(account, accessToken) {
    const snap = await db()
        .collection("TBL_GD_EXPEDIENTES")
        .where("cuentaId", "==", account.id)
        .where("envioOrigen", "==", "buzon_externo")
        .limit(60)
        .get();
    const pending = snap.docs
        .filter((doc) => text(doc.get("empresaId")) === account.empresaId &&
        !doc.get("respuestaDetalleAt") &&
        text(doc.get("providerSentMessageId")))
        .slice(0, MAX_RESPONSE_BACKFILL_PER_RUN);
    for (const doc of pending) {
        const data = doc.data();
        const body = await getOutboundBody(account, accessToken, text(data.providerSentMessageId));
        await doc.ref.set({
            ...(await detectedResponseDetail(data, body, {
                remitente: "",
                asunto: text(data.respuestaAsunto),
            })),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    }
    return pending.length;
}
async function listMicrosoftOutboundMessages(accessToken, since) {
    const overlap = new Date(since.toMillis() - GMAIL_SCAN_OVERLAP_MS);
    const result = await graphRequest(accessToken, "/me/mailFolders/sentitems/messages", {
        "$select": [
            "id",
            "conversationId",
            "toRecipients",
            "subject",
            "sentDateTime",
            "internetMessageId",
            "from",
            "sender",
        ].join(","),
        "$filter": `sentDateTime ge ${overlap.toISOString()}`,
        "$orderby": "sentDateTime desc",
        "$top": `${MAX_MESSAGES_PER_RUN}`,
    });
    return (result.value ?? [])
        .map(parseMicrosoftOutboundMessage)
        .filter((message) => message.providerMessageId)
        .reverse();
}
function alertTemplateVariables(input) {
    const date = new Intl.DateTimeFormat("es-CO", {
        dateStyle: "short",
        timeStyle: "short",
        timeZone: "America/Bogota",
    }).format(input.fecha);
    const normalized = normalizeText(`${input.categoria} ${input.asunto}`);
    const titleText = normalized.includes("plan de mejora")
        ? "Nuevo plan de mejora"
        : normalized.includes("requerimiento")
            ? "Nuevo requerimiento"
            : normalized.includes("pqr")
                ? "Nueva PQR"
                : normalized.includes("tutela")
                    ? "Nueva tutela"
                    : normalized.includes("derecho de peticion")
                        ? "Nuevo derecho de petición"
                        : normalized.includes("subsanacion")
                            ? "Nueva subsanación"
                            : "Nueva alerta de correo";
    return {
        icono: correoFilterIcon(input.icono, input.categoria),
        titulo: titleText,
        proveedorIcono: input.proveedor === "microsoft" ? "📨" : "📧",
        proveedor: input.proveedor === "microsoft" ? "Microsoft 365" : "Gmail",
        buzon: input.correoCuenta,
        tipo: input.categoria || "General",
        fecha: date,
        remitente: input.remitente || "No identificado",
        asunto: input.asunto,
    };
}
function formatAlertMessage(input) {
    const variables = alertTemplateVariables(input);
    return [
        `*${variables.icono} ${variables.titulo}*`,
        `Buzón: ${variables.proveedorIcono} ${variables.proveedor} · ${variables.buzon}`,
        `Tipo: ${variables.tipo}`,
        `Fecha: ${variables.fecha}`,
        `Remitente: ${variables.remitente}`,
        `Asunto: ${variables.asunto}`,
    ].join("\n");
}
function friendlyDeliveryError(error) {
    const technical = error instanceof Error ? error.message : String(error);
    const normalized = normalizeText(technical);
    if (normalized.includes("session is not started") ||
        normalized.includes("whatsapp_session_not_ready") ||
        normalized.includes("whatsapp disconnected")) {
        return {
            user: "WhatsApp está desconectado. No se reenviará el aviso; consulta la aplicación.",
            technical: technical.slice(0, 500),
        };
    }
    if (normalized.includes("contact_check") || normalized.includes("unreachable")) {
        return {
            user: "No fue posible verificar WhatsApp. No se reenviará el aviso; consulta la aplicación.",
            technical: technical.slice(0, 500),
        };
    }
    return {
        user: "No se confirmó el envío. No se reenviará para evitar avisos duplicados o atrasados.",
        technical: technical.slice(0, 500),
    };
}
function classifyCorreoAccountError(error) {
    const technical = error instanceof Error ? error.message : String(error);
    const normalized = normalizeText(technical);
    const requiresReconnect = normalized.includes("invalid_grant") ||
        normalized.includes("credential_not_found") ||
        normalized.includes("refresh_token_missing") ||
        normalized.includes("token has been expired or revoked") ||
        normalized.includes("unsupported state or unable to authenticate data") ||
        normalized.includes("bad decrypt");
    if (requiresReconnect) {
        return {
            user: "El buzón requiere reconexión para continuar actualizándose.",
            technical: technical.slice(0, 500),
            requiresReconnect: true,
        };
    }
    return {
        user: "No fue posible actualizar el buzón. El sistema volverá a intentarlo automáticamente.",
        technical: technical.slice(0, 500),
        requiresReconnect: false,
    };
}
async function getRuleRecipients(listadoId, empresaId, moduleId) {
    if (!listadoId)
        return [];
    const list = await db().collection("TBL_CORREO_LISTADOS").doc(listadoId).get();
    if (!list.exists ||
        list.get("activo") === false ||
        text(list.get("empresaId")) !== empresaId) {
        return [];
    }
    const modules = Array.isArray(list.get("modulos"))
        ? list.get("modulos").map(normalizeText).filter(Boolean)
        : [];
    if (modules.length && !modules.includes(normalizeText(moduleId)))
        return [];
    const recipients = Array.isArray(list.get("destinatarios")) ? list.get("destinatarios") : [];
    return recipients
        .filter((item) => item && item.activo !== false)
        .map((item) => ({ telefono: normalizePhone(item.telefono || item.phone || item), nombre: text(item.nombre) }))
        .filter((item) => item.telefono.length >= 8);
}
async function getActiveRules(empresaId) {
    const snap = await db().collection("TBL_CORREO_REGLAS").where("empresaId", "==", empresaId).get();
    return snap.docs
        .map(ruleFromSnapshot)
        .filter((rule) => rule.activa)
        .sort((a, b) => b.prioridad - a.prioridad || a.nombre.localeCompare(b.nombre));
}
async function claimMessage(account, message) {
    const ref = db()
        .collection("TBL_CORREO_MENSAJES")
        .doc(safeId(`${account.id}_${message.gmailMessageId}`));
    const claimed = await db().runTransaction(async (transaction) => {
        const existing = await transaction.get(ref);
        if (existing.exists)
            return false;
        transaction.create(ref, {
            empresaId: account.empresaId,
            cuentaId: account.id,
            correoCuenta: account.email,
            proveedor: account.proveedor,
            providerMessageId: message.gmailMessageId,
            providerThreadId: message.gmailThreadId,
            gmailMessageId: message.gmailMessageId,
            gmailThreadId: message.gmailThreadId,
            ...(account.proveedor === "microsoft"
                ? {
                    microsoftMessageId: message.gmailMessageId,
                    microsoftConversationId: message.gmailThreadId,
                    internetMessageId: message.internetMessageId || "",
                }
                : {}),
            remitente: message.remitente,
            asunto: message.asunto,
            fechaCorreo: admin.firestore.Timestamp.fromDate(message.fecha),
            estado: "reservado",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return true;
    });
    return claimed ? ref : null;
}
async function sendRuleAlerts(input) {
    const recipients = await getRuleRecipients(input.rule.listadoId, input.empresaId, "correo");
    if (!recipients.length)
        return { sent: 0, failed: 0, skipped: 0 };
    const initialOmission = await alertOmissionForMessage(input.messageRef, input.message.fecha, input.empresaId);
    if (initialOmission) {
        await input.messageRef.set({
            avisoWhatsAppOmitido: initialOmission,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { sent: 0, failed: 0, skipped: recipients.length };
    }
    let provider;
    try {
        provider = await (0, whatsapp_1.createWhatsAppProvider)(input.empresaId, "correo");
    }
    catch (error) {
        const reason = error instanceof Error ? error.message : String(error);
        if (reason === "WHATSAPP_DISABLED" ||
            reason.startsWith("WHATSAPP_MODULE_DISABLED:")) {
            return { sent: 0, failed: 0, skipped: recipients.length };
        }
        throw error;
    }
    const alertMessageInput = {
        categoria: input.rule.categoria,
        remitente: input.message.remitente,
        asunto: input.message.asunto,
        fecha: input.message.fecha,
        correoCuenta: input.account.email,
        proveedor: input.account.proveedor,
        icono: input.rule.icono,
    };
    const messageText = formatAlertMessage(alertMessageInput);
    const messageTemplateVariables = alertTemplateVariables(alertMessageInput);
    let sent = 0;
    let failed = 0;
    let skipped = 0;
    for (const recipient of recipients) {
        const alertId = safeId(`${input.messageRef.id}_${input.rule.id}_${sha256(recipient.telefono).slice(0, 16)}`);
        const alertRef = db().collection("TBL_CORREO_ALERTAS").doc(alertId);
        const shouldSend = await db().runTransaction(async (transaction) => {
            const existing = await transaction.get(alertRef);
            if (existing.exists)
                return false;
            transaction.create(alertRef, {
                empresaId: input.empresaId,
                correoMensajeId: input.messageRef.id,
                reglaId: input.rule.id,
                reglaNombre: input.rule.nombre,
                categoria: input.rule.categoria,
                cuentaId: input.account.id,
                correoCuenta: input.account.email,
                proveedorCorreo: input.account.proveedor,
                destinatario: recipient.telefono,
                destinatarioNombre: recipient.nombre,
                proveedor: provider.name,
                moduleId: "correo",
                estado: "enviando",
                intentos: 1,
                ultimoIntentoAt: admin.firestore.FieldValue.serverTimestamp(),
                mensaje: messageText,
                fechaCorreo: admin.firestore.Timestamp.fromDate(input.message.fecha),
                templateKey: "correo_alerta",
                templateVariables: {
                    ...messageTemplateVariables,
                    destinatario: recipient.nombre || "Usuario",
                },
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            return true;
        });
        if (!shouldSend) {
            skipped += 1;
            continue;
        }
        try {
            const verification = provider.checkRecipient
                ? await provider.checkRecipient(recipient.telefono)
                : null;
            if (verification && !verification.registered) {
                await alertRef.update({
                    estado: "sin_whatsapp",
                    error: "El número no está registrado en WhatsApp.",
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
                failed += 1;
                continue;
            }
            const omission = await alertOmissionForMessage(input.messageRef, input.message.fecha, input.empresaId);
            if (omission) {
                await alertRef.update({
                    estado: "omitido", motivoOmision: omission,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
                skipped++;
                continue;
            }
            const result = await provider.send({
                telefono: recipient.telefono,
                chatId: verification?.chatId,
                mensaje: messageText,
                empresaId: input.empresaId,
                prioridad: input.rule.prioridad >= 80 ? "alta" : "normal",
                metadata: {
                    correoMensajeId: input.messageRef.id,
                    deliveryRecordPath: alertRef.path,
                    cuentaId: input.account.id,
                    correoCuenta: input.account.email,
                    proveedorCorreo: input.account.proveedor,
                    expiresAtMs: input.message.fecha.getTime() + 15 * 60 * 1000,
                    reglaId: input.rule.id,
                    categoria: input.rule.categoria,
                    templateKey: "correo_alerta",
                    templateVariables: {
                        ...messageTemplateVariables,
                        destinatario: recipient.nombre || "Usuario",
                    },
                },
            });
            await alertRef.update({
                // 201 de OpenWA significa que WhatsApp aceptó la solicitud; no
                // confirma la entrega final. La interfaz lo muestra explícitamente.
                estado: result.queued ? "pendiente_cupo" : "aceptado",
                queueId: result.queueId || null,
                providerMessageId: result.providerMessageId || null,
                providerStatus: result.rawStatus,
                mensaje: result.renderedMessage || messageText,
                sentAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            if (result.queued)
                skipped += 1;
            else
                sent += 1;
        }
        catch (error) {
            const detail = friendlyDeliveryError(error);
            await alertRef.update({
                estado: "omitido",
                error: detail.user,
                errorTecnico: detail.technical,
                nextRetryAt: admin.firestore.FieldValue.delete(),
                motivoOmision: "fallo_sin_reenvio",
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            failed += 1;
        }
    }
    return { sent, failed, skipped };
}
/**
 * Envía un aviso de negocio a un listado configurado en el módulo Correo.
 * Mantiene las credenciales de WhatsApp exclusivamente en Cloud Functions y
 * usa una clave de deduplicación para que los reintentos no dupliquen avisos.
 *
 * @param {Object} input Datos de empresa, listado, mensaje y deduplicación.
 */
async function enviarWhatsAppAListado(input) {
    const recipients = await getRuleRecipients(input.listadoId, input.empresaId, input.moduleId || "correo");
    if (!recipients.length)
        return { sent: 0, failed: 0, skipped: 0 };
    const provider = await (0, whatsapp_1.createWhatsAppProvider)(input.empresaId, input.moduleId || "correo");
    const branding = await (0, notification_branding_1.loadCompanyNotificationBranding)(input.empresaId);
    // La caracterización visible se aplica en el proveedor central para que
    // también cubra envíos directos y cualquier módulo futuro.
    const message = input.mensaje.trim();
    const brandedMetadata = {
        ...(input.metadata || {}),
        empresaNombreCorto: branding.shortName,
        empresaEmoji: branding.emoji,
        empresaColor: branding.color,
    };
    let sent = 0;
    let failed = 0;
    let skipped = 0;
    for (const recipient of recipients) {
        const alertId = safeId(`${input.dedupeKey}_${sha256(recipient.telefono).slice(0, 16)}`);
        const alertRef = db().collection("TBL_CORREO_ALERTAS").doc(alertId);
        const shouldSend = await db().runTransaction(async (transaction) => {
            const existing = await transaction.get(alertRef);
            if (existing.exists)
                return false;
            transaction.create(alertRef, {
                empresaId: input.empresaId,
                categoria: text(input.metadata?.categoria) ||
                    (input.moduleId === "compras" ? "Nuevo proveedor" : "Notificación"),
                origen: input.moduleId || "correo",
                moduleId: input.moduleId || "correo",
                origenId: input.dedupeKey,
                destinatario: recipient.telefono,
                destinatarioNombre: recipient.nombre,
                proveedor: provider.name,
                estado: "enviando",
                mensaje: message,
                metadata: { ...brandedMetadata, listadoId: input.listadoId, deliveryRecordPath: alertRef.path },
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            return true;
        });
        if (!shouldSend) {
            skipped += 1;
            continue;
        }
        try {
            const verification = provider.checkRecipient
                ? await provider.checkRecipient(recipient.telefono)
                : null;
            if (verification && !verification.registered) {
                await alertRef.update({
                    estado: "sin_whatsapp",
                    error: "El número no está registrado en WhatsApp.",
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
                failed += 1;
                continue;
            }
            const result = await provider.send({
                telefono: recipient.telefono,
                chatId: verification?.chatId,
                mensaje: message,
                empresaId: input.empresaId,
                prioridad: input.prioridad || "normal",
                metadata: { ...brandedMetadata, listadoId: input.listadoId, deliveryRecordPath: alertRef.path },
            });
            await alertRef.update({
                estado: result.queued ? "pendiente_cupo" : "aceptado",
                queueId: result.queueId || null,
                providerMessageId: result.providerMessageId || null,
                providerStatus: result.rawStatus,
                mensaje: result.renderedMessage || message,
                sentAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            if (result.queued)
                skipped += 1;
            else
                sent += 1;
        }
        catch (error) {
            await alertRef.update({
                estado: "fallido",
                error: error instanceof Error
                    ? error.message.slice(0, 500)
                    : String(error).slice(0, 500),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            failed += 1;
        }
    }
    return { sent, failed, skipped };
}
async function refreshCorreoMessageDeliveryState(messageId) {
    if (!messageId)
        return;
    const alertsQuery = db()
        .collection("TBL_CORREO_ALERTAS")
        .where("correoMensajeId", "==", messageId);
    const messageRef = db().collection("TBL_CORREO_MENSAJES").doc(messageId);
    await db().runTransaction(async (transaction) => {
        const alerts = await transaction.get(alertsQuery);
        if (alerts.empty)
            return;
        const states = alerts.docs.map((doc) => normalizeText(doc.get("estado")));
        const accepted = states.filter((state) => state === "aceptado" || state === "enviado").length;
        const pending = states.some((state) => ["enviando", "reintentando"].includes(state));
        const omitted = states.filter((state) => state === "omitido").length;
        const failed = states.length - accepted - omitted;
        transaction.set(messageRef, {
            estado: omitted === states.length
                ? "sin_aviso_whatsapp"
                : failed === 0
                    ? "alertado"
                    : pending
                        ? "en_proceso"
                        : "procesado_con_errores",
            alertasEnviadas: accepted,
            alertasOmitidas: omitted,
            alertasFallidas: failed,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    });
}
// Retira la cola anterior sin reenviar mensajes, incluso si vuelve OpenWA.
async function retirePendingCorreoAlerts(empresaId) {
    const snap = await db().collection("TBL_CORREO_ALERTAS")
        .where("empresaId", "==", empresaId)
        .where("estado", "in", ["fallido", "enviando", "reintentando"]).get();
    let omitted = 0;
    for (const candidate of snap.docs.filter((doc) => text(doc.get("moduleId")) === "correo" || Boolean(text(doc.get("reglaId")))).slice(0, MAX_STALE_ALERTS_PER_RUN)) {
        const changed = await db().runTransaction(async (tx) => {
            const current = await tx.get(candidate.ref);
            if (!current.exists)
                return false;
            const state = text(current.get("estado"));
            if (!["fallido", "enviando", "reintentando"].includes(state))
                return false;
            const updated = timestampValue(current.get("updatedAt"))?.toMillis() ?? 0;
            if (state !== "fallido" && updated > Date.now() - STALE_ALERT_MS)
                return false;
            tx.update(candidate.ref, {
                estado: "omitido", motivoOmision: "sin_reenvio",
                error: "No se reenvió el aviso acumulado. Consulta el expediente en la aplicación.",
                nextRetryAt: admin.firestore.FieldValue.delete(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            return true;
        });
        if (changed) {
            omitted++;
            await refreshCorreoMessageDeliveryState(text(candidate.get("correoMensajeId")));
        }
    }
    return { omitted };
}
async function alertOmissionForMessage(messageRef, receivedAt, empresaId) {
    const message = await messageRef.get();
    const expedienteId = text(message.get("expedienteId")) || safeId(`correo_${messageRef.id}`);
    const expediente = await db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId).get();
    if (expediente.exists && text(expediente.get("empresaId")) !== empresaId)
        return "empresa_incompatible";
    return (0, correo_alert_policy_1.correoAlertOmission)({
        receivedAtMs: receivedAt.getTime(), nowMs: Date.now(), expediente: expediente.data(),
    });
}
async function ensureAutomaticCorrespondence(input) {
    const expedienteId = safeId(`correo_${input.messageRef.id}`);
    const expedienteRef = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const eventRef = db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc();
    const year = input.message.fecha.getFullYear();
    const counterRef = db()
        .collection("TBL_GD_CONTADORES")
        .doc(`${safeId(input.account.empresaId)}_${year}`);
    return db().runTransaction(async (transaction) => {
        const existing = await transaction.get(expedienteRef);
        if (existing.exists) {
            return {
                created: false,
                expedienteId,
                radicado: text(existing.get("radicado")),
            };
        }
        const counter = await transaction.get(counterRef);
        const sequence = numberValue(counter.get("ultimo")) + 1;
        const radicado = `GD-${year}-${sequence.toString().padStart(6, "0")}`;
        const providerName = input.account.proveedor === "microsoft"
            ? "Microsoft 365"
            : "Gmail";
        const suggestedPriority = input.rule.prioridad >= 80
            ? "alta"
            : input.rule.prioridad >= 40
                ? "media"
                : "baja";
        transaction.set(counterRef, {
            empresaId: input.account.empresaId,
            year,
            ultimo: sequence,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        transaction.create(expedienteRef, {
            empresaId: input.account.empresaId,
            radicado,
            origen: "correo_automatico",
            automatizado: true,
            correoMensajeId: input.messageRef.id,
            cuentaId: input.account.id,
            correoCuenta: input.account.email,
            proveedor: input.account.proveedor,
            providerMessageId: input.message.gmailMessageId,
            providerThreadId: input.message.gmailThreadId,
            gmailMessageId: input.account.proveedor === "gmail"
                ? input.message.gmailMessageId
                : "",
            gmailThreadId: input.account.proveedor === "gmail"
                ? input.message.gmailThreadId
                : "",
            microsoftMessageId: input.account.proveedor === "microsoft"
                ? input.message.gmailMessageId
                : "",
            microsoftConversationId: input.account.proveedor === "microsoft"
                ? input.message.gmailThreadId
                : "",
            internetMessageId: input.message.internetMessageId || "",
            remitente: input.message.remitente,
            asunto: input.message.asunto,
            categoria: input.rule.categoria || "General",
            tipoDocumental: input.rule.tipoDocumental || input.rule.categoria || "General",
            tipoDocumentalSugerido: input.rule.tipoDocumental || input.rule.categoria || "General",
            reglaId: input.rule.id,
            reglaNombre: input.rule.nombre,
            palabrasClave: input.rule.palabrasClave,
            fechaRecepcion: admin.firestore.Timestamp.fromDate(input.message.fecha),
            fechaLimite: null,
            prioridad: suggestedPriority,
            estado: "recibido",
            clasificacionEstado: "pendiente",
            responsableId: "",
            responsableNombre: "",
            creadorId: "sistema",
            creadorNombre: "Automatización de Correo",
            requiereAprobacion: false,
            revisorId: "",
            revisorNombre: "",
            aprobacionEstado: "no_requerida",
            entradaEstado: "pendiente",
            respuestaAsunto: `Re: ${input.message.asunto}`,
            respuestaCuerpo: "",
            respuestaDestinatario: extractEmailAddress(input.message.remitente),
            respuestaCc: [],
            adjuntosEntrada: [],
            adjuntosRespuesta: [],
            tareaId: "",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        transaction.create(eventRef, correspondenceEvent({
            empresaId: input.account.empresaId,
            expedienteId,
            type: "prerradicado_automatico",
            userId: "sistema",
            detail: `Correo recibido en ${input.account.email || providerName}, ` +
                `registrado automáticamente por el filtro ${input.rule.nombre}.`,
        }));
        transaction.set(input.messageRef, {
            expedienteId,
            radicado,
            correspondenciaAutomatica: true,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { created: true, expedienteId, radicado };
    });
}
async function findCorrespondenceForOutbound(account, message) {
    if (!message.providerThreadId)
        return null;
    const fields = account.proveedor === "microsoft"
        ? ["providerThreadId", "microsoftConversationId"]
        : ["providerThreadId", "gmailThreadId"];
    const found = new Map();
    for (const field of fields) {
        const snap = await db()
            .collection("TBL_GD_EXPEDIENTES")
            .where(field, "==", message.providerThreadId)
            .limit(10)
            .get();
        snap.docs
            .filter((doc) => text(doc.get("empresaId")) === account.empresaId &&
            text(doc.get("cuentaId")) === account.id)
            .forEach((doc) => found.set(doc.id, doc));
    }
    const candidates = [...found.values()].filter((doc) => {
        const received = timestampValue(doc.get("fechaRecepcion"))?.toMillis();
        return received !== undefined && message.fecha.getTime() >= received;
    }).sort((a, b) => (timestampValue(b.get("fechaRecepcion"))?.toMillis() ?? 0) -
        (timestampValue(a.get("fechaRecepcion"))?.toMillis() ?? 0));
    return candidates.find((doc) => !(0, correo_alert_policy_1.correspondenceHasResponse)(doc.data())) ?? candidates[0] ?? null;
}
async function claimOutboundMessage(account, message) {
    const ref = db()
        .collection("TBL_CORREO_MENSAJES")
        .doc(safeId(`saliente_${account.id}_${message.providerMessageId}`));
    const claimed = await db().runTransaction(async (transaction) => {
        const existing = await transaction.get(ref);
        if (existing.exists)
            return false;
        transaction.create(ref, {
            empresaId: account.empresaId,
            cuentaId: account.id,
            correoCuenta: account.email,
            proveedor: account.proveedor,
            direccion: "saliente",
            providerMessageId: message.providerMessageId,
            providerThreadId: message.providerThreadId,
            internetMessageId: message.internetMessageId || "",
            destinatarios: message.destinatarios,
            asunto: message.asunto,
            fechaCorreo: admin.firestore.Timestamp.fromDate(message.fecha),
            estado: "reservado_salida",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return true;
    });
    return claimed ? ref : null;
}
async function syncOutboundCorrespondence(account, accessToken, message) {
    const messageRef = await claimOutboundMessage(account, message);
    if (!messageRef)
        return "duplicate";
    const expediente = await findCorrespondenceForOutbound(account, message);
    if (!expediente) {
        await messageRef.set({
            estado: "saliente_sin_expediente",
            procesadoAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return "unlinked";
    }
    const wasResponded = (0, correo_alert_policy_1.correspondenceHasResponse)(expediente.data());
    const existingSentId = text(expediente.get("providerSentMessageId"));
    const existingOrigin = normalizeText(expediente.get("envioOrigen"));
    const existingSentAt = timestampValue(expediente.get("enviadoAt"));
    const sameApplicationSend = wasResponded &&
        existingOrigin === "aplicacion" &&
        existingSentAt !== null &&
        Math.abs(existingSentAt.toMillis() - message.fecha.getTime()) <= 30 * 60 * 1000;
    const batch = db().batch();
    batch.set(messageRef, {
        estado: "trazado",
        expedienteId: expediente.id,
        radicado: text(expediente.get("radicado")),
        procesadoAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    if (existingSentId === message.providerMessageId) {
        await batch.commit();
        return "linked";
    }
    const expedienteUpdate = {
        ultimoCorreoSalienteId: message.providerMessageId,
        ultimoCorreoSalienteAt: admin.firestore.Timestamp.fromDate(message.fecha),
        ultimoCorreoSalienteDestinatarios: message.destinatarios,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (!wasResponded) {
        const body = await getOutboundBody(account, accessToken, message.providerMessageId);
        Object.assign(expedienteUpdate, {
            providerSentMessageId: message.providerMessageId,
            providerSentThreadId: message.providerThreadId,
            gmailSentMessageId: account.proveedor === "gmail"
                ? message.providerMessageId
                : "",
            gmailSentThreadId: account.proveedor === "gmail"
                ? message.providerThreadId
                : "",
            microsoftSentMessageId: account.proveedor === "microsoft"
                ? message.providerMessageId
                : "",
            microsoftSentConversationId: account.proveedor === "microsoft"
                ? message.providerThreadId
                : "",
            enviadoPor: "sistema_correo",
            enviadoAt: admin.firestore.Timestamp.fromDate(message.fecha),
            envioOrigen: "buzon_externo",
            envioCanal: account.proveedor,
            enviadoDesde: account.email,
            ...(text(expediente.get("respuestaDestinatario"))
                ? {}
                : { respuestaDestinatario: message.destinatarios }),
            ...(await detectedResponseDetail(expediente.data(), body, {
                remitente: message.remitente,
                asunto: message.asunto,
            })),
        });
    }
    else if (sameApplicationSend) {
        // Microsoft puede cambiar el id al mover el borrador a Elementos enviados.
        // Se reconcilia el id definitivo sin registrar una segunda respuesta.
        expedienteUpdate.providerSentMessageId = message.providerMessageId;
        expedienteUpdate.providerSentThreadId = message.providerThreadId;
        if (account.proveedor === "microsoft") {
            expedienteUpdate.microsoftSentMessageId = message.providerMessageId;
            expedienteUpdate.microsoftSentConversationId = message.providerThreadId;
        }
    }
    batch.set(expediente.ref, expedienteUpdate, { merge: true });
    if (!sameApplicationSend) {
        const providerName = account.proveedor === "microsoft"
            ? "Microsoft 365"
            : "Gmail";
        batch.create(db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc(), correspondenceEvent({
            empresaId: account.empresaId,
            expedienteId: expediente.id,
            type: wasResponded
                ? "seguimiento_saliente_detectado"
                : "respuesta_externa_detectada",
            userId: "sistema_correo",
            detail: wasResponded
                ? `Se detectó un nuevo correo enviado desde ${providerName} (${account.email}) a ${message.destinatarios}.`
                : `Respuesta enviada directamente desde ${providerName} (${account.email}` +
                    `${message.remitente ? `, remitente ${message.remitente}` : ""}) ` +
                    `a ${message.destinatarios}; la respuesta quedó trazada sin cerrar el proceso.`,
        }));
    }
    await batch.commit();
    return "linked";
}
async function processAccount(account) {
    await db().collection("TBL_CORREO_CUENTAS").doc(account.id).set({
        ultimoIntentoAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    const accessToken = await accountAccessToken(account);
    let messages = [];
    let outboundMessages = [];
    if (account.proveedor === "microsoft") {
        messages = await listMicrosoftMessages(accessToken);
        if (account.enviosBaselineCompletedAt && account.ultimaRevisionEnviosAt) {
            outboundMessages = await listMicrosoftOutboundMessages(accessToken, account.ultimaRevisionEnviosAt);
        }
    }
    else {
        const after = account.ultimaRevisionAt
            ? Math.floor((account.ultimaRevisionAt.toMillis() - GMAIL_SCAN_OVERLAP_MS) / 1000)
            : 0;
        const gmailQuery = [account.gmailQuery, after > 0 ? `after:${after}` : ""]
            .filter(Boolean)
            .join(" ");
        const list = await gmailRequest(accessToken, "/messages", { q: gmailQuery, maxResults: `${MAX_MESSAGES_PER_RUN}` });
        const refs = (list.messages ?? [])
            .map((item) => text(item.id))
            .filter(Boolean)
            .reverse();
        for (const gmailMessageId of refs) {
            messages.push(await getGmailMessage(accessToken, gmailMessageId));
        }
        if (account.enviosBaselineCompletedAt && account.ultimaRevisionEnviosAt) {
            outboundMessages = await listGmailOutboundMessages(accessToken, account.ultimaRevisionEnviosAt);
        }
    }
    const rules = await getActiveRules(account.empresaId);
    const isBaseline = !account.baselineCompletedAt && !account.procesarHistoricos;
    let processed = 0;
    let matched = 0;
    let alertsSent = 0;
    let alertsFailed = 0;
    let duplicates = 0;
    let expedientesCreados = 0;
    let enviosVinculados = 0;
    let enviosSinExpediente = 0;
    let enviosDuplicados = 0;
    const pendingAlerts = [];
    for (const message of messages) {
        const messageRef = await claimMessage(account, message);
        if (!messageRef) {
            duplicates += 1;
            continue;
        }
        processed += 1;
        if (isBaseline) {
            await messageRef.update({
                estado: "ignorado_inicial",
                procesadoAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            continue;
        }
        const result = rules
            .map((rule) => ({ rule, outcome: ruleMatches(rule, message) }))
            .find((entry) => entry.outcome.matches);
        if (!result) {
            await messageRef.update({
                estado: "sin_regla",
                procesadoAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            continue;
        }
        matched += 1;
        if (result.rule.crearCorrespondencia) {
            try {
                const correspondence = await ensureAutomaticCorrespondence({
                    account,
                    messageRef,
                    message,
                    rule: result.rule,
                });
                if (correspondence.created)
                    expedientesCreados += 1;
            }
            catch (error) {
                console.error("[correo] prerradicación automática", messageRef.id, error);
                await messageRef.set({
                    correspondenciaError: "No fue posible crear el control documental automáticamente.",
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                }, { merge: true });
            }
        }
        pendingAlerts.push({ message, messageRef, rule: result.rule, palabrasClave: result.outcome.palabrasClave });
    }
    for (const message of outboundMessages) {
        const result = await syncOutboundCorrespondence(account, accessToken, message);
        if (result === "linked")
            enviosVinculados += 1;
        if (result === "unlinked")
            enviosSinExpediente += 1;
        if (result === "duplicate")
            enviosDuplicados += 1;
    }
    let respuestasCompletadas = 0;
    if (account.enviosBaselineCompletedAt) {
        try {
            respuestasCompletadas = await backfillDetectedResponses(account, accessToken);
        }
        catch (error) {
            functions.logger.warn("correo.outbound.backfill", {
                cuentaId: account.id,
                error: `${error}`,
            });
        }
    }
    // Primero conciliar Enviados; después decidir si el aviso todavía aplica.
    for (const pending of pendingAlerts) {
        const { message, messageRef } = pending;
        const sends = await sendRuleAlerts({
            empresaId: account.empresaId,
            account,
            messageRef,
            message,
            rule: pending.rule,
            palabrasClave: pending.palabrasClave,
        });
        alertsSent += sends.sent;
        alertsFailed += sends.failed;
        await messageRef.update({
            estado: sends.sent ? "alertado" : "sin_aviso_whatsapp",
            reglaId: pending.rule.id,
            reglaNombre: pending.rule.nombre,
            categoria: pending.rule.categoria,
            palabrasClave: pending.palabrasClave,
            alertasEnviadas: sends.sent,
            alertasFallidas: sends.failed,
            alertasOmitidas: sends.skipped,
            procesadoAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    }
    await db().collection("TBL_CORREO_CUENTAS").doc(account.id).set({
        ultimaRevisionAt: admin.firestore.FieldValue.serverTimestamp(),
        ultimaRevisionEnviosAt: admin.firestore.FieldValue.serverTimestamp(),
        ultimoIntentoAt: admin.firestore.FieldValue.serverTimestamp(),
        baselineCompletedAt: account.baselineCompletedAt || admin.firestore.FieldValue.serverTimestamp(),
        enviosBaselineCompletedAt: account.enviosBaselineCompletedAt || admin.firestore.FieldValue.serverTimestamp(),
        ultimoEstado: "ok",
        estadoIntegracion: "conectado",
        requiereReconexion: false,
        ultimoError: admin.firestore.FieldValue.delete(),
        ultimoErrorTecnico: admin.firestore.FieldValue.delete(),
        ultimoResumen: {
            processed,
            matched,
            alertsSent,
            alertsFailed,
            duplicates,
            expedientesCreados,
            enviosVinculados,
            enviosSinExpediente,
            enviosDuplicados,
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return {
        accountId: account.id,
        processed,
        matched,
        alertsSent,
        alertsFailed,
        duplicates,
        expedientesCreados,
        enviosVinculados,
        enviosSinExpediente,
        enviosDuplicados,
        respuestasCompletadas,
        scanned: messages.length,
        outboundScanned: outboundMessages.length,
    };
}
async function processEmpresa(empresaId, accountId = "") {
    let accounts;
    if (accountId) {
        const account = await db().collection("TBL_CORREO_CUENTAS").doc(accountId).get();
        accounts = account.exists ? [accountFromSnapshot(account)] : [];
    }
    else {
        const snap = await db().collection("TBL_CORREO_CUENTAS").where("empresaId", "==", empresaId).get();
        accounts = snap.docs.map(accountFromSnapshot);
    }
    accounts = accounts.filter((account) => account.activa && account.empresaId === empresaId);
    const outcomes = [];
    for (const account of accounts) {
        try {
            outcomes.push(await processAccount(account));
        }
        catch (error) {
            const message = error instanceof Error ? error.message : String(error);
            const friendly = classifyCorreoAccountError(error);
            console.error("[correo] fallo al procesar buzón", {
                accountId: account.id,
                empresaId: account.empresaId,
                proveedor: account.proveedor,
                requiresReconnect: friendly.requiresReconnect,
                technical: friendly.technical,
            });
            await db().collection("TBL_CORREO_CUENTAS").doc(account.id).set({
                ultimoEstado: "error",
                ultimoError: friendly.user,
                ultimoErrorTecnico: friendly.technical,
                requiereReconexion: friendly.requiresReconnect,
                ...(friendly.requiresReconnect
                    ? { estadoIntegracion: "requiere_reconexion" }
                    : {}),
                ultimoIntentoAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            outcomes.push({ accountId: account.id, error: message.slice(0, 500) });
        }
    }
    const totals = outcomes.reduce((acc, item) => ({
        accounts: acc.accounts + 1,
        processed: acc.processed + numberValue(item.processed),
        matched: acc.matched + numberValue(item.matched),
        alertsSent: acc.alertsSent + numberValue(item.alertsSent),
        alertsFailed: acc.alertsFailed + numberValue(item.alertsFailed),
        expedientesCreados: acc.expedientesCreados + numberValue(item.expedientesCreados),
        errors: acc.errors + (item.error ? 1 : 0),
    }), {
        accounts: 0,
        processed: 0,
        matched: 0,
        alertsSent: 0,
        alertsFailed: 0,
        expedientesCreados: 0,
        errors: 0,
    });
    await db().collection("TBL_CORREO_EJECUCIONES").add({
        empresaId,
        ...totals,
        outcomes,
        tipo: "manual_o_programado",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log("[correo] procesamiento", JSON.stringify({ empresaId, ...totals }));
    return { empresaId, ...totals, outcomes };
}
async function acquireScheduleLock() {
    const ref = db().collection("TBL_CORREO_LOCKS").doc("procesamiento_programado");
    return db().runTransaction(async (transaction) => {
        const current = await transaction.get(ref);
        const expiresAt = timestampValue(current.get("expiresAt"))?.toMillis() ?? 0;
        if (expiresAt > Date.now())
            return false;
        transaction.set(ref, {
            // El cron corre cada cinco minutos. Nueve minutos impiden que una
            // ejecución lenta se solape con la siguiente; la tercera puede retomar
            // automáticamente si el proceso anterior murió sin liberar el lock.
            expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 9 * 60 * 1000),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return true;
    });
}
async function releaseScheduleLock() {
    await db().collection("TBL_CORREO_LOCKS").doc("procesamiento_programado").set({
        expiresAt: admin.firestore.Timestamp.fromMillis(0),
        releasedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
}
function correspondenceEvent(input) {
    return {
        empresaId: input.empresaId,
        expedienteId: input.expedienteId,
        tipo: input.type,
        usuarioId: input.userId,
        detalle: input.detail,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
    };
}
async function userName(userId) {
    const snap = await findUserByIdentity(userId);
    if (!snap?.exists)
        return userId;
    const data = snap.data() ?? {};
    const full = text(data.nombre ||
        data.nombreCompleto ||
        `${text(data.nombres || data.primerNombre)} ${text(data.apellidos || data.primerApellido)}`);
    return full || userId;
}
async function hydrateCorrespondenceFromGmail(input) {
    const accessToken = await getGmailAccessToken(input.cuentaId);
    const raw = await gmailRequest(accessToken, `/messages/${encodeURIComponent(input.gmailMessageId)}`, { format: "full" });
    const headers = headersFromPayload(raw.payload);
    const attachments = collectAttachments(raw.payload);
    const stored = [];
    const bucket = admin.storage().bucket();
    for (let index = 0; index < attachments.length; index += 1) {
        const attachment = attachments[index];
        const result = await gmailRequest(accessToken, `/messages/${encodeURIComponent(input.gmailMessageId)}/attachments/${encodeURIComponent(attachment.attachmentId)}`);
        const bytes = Buffer.from(text(result.data), "base64url");
        const filename = attachment.filename.replace(/[\\/:*?"<>|]/g, "_").slice(0, 180);
        const storagePath = [
            "gestion_documental",
            "correspondencia",
            safeId(input.empresaId),
            safeId(input.expedienteId),
            "entrada",
            `${index + 1}_${filename}`,
        ].join("/");
        const file = bucket.file(storagePath);
        const downloadToken = (0, crypto_1.randomBytes)(24).toString("hex");
        await file.save(bytes, {
            resumable: false,
            metadata: {
                contentType: attachment.mimeType,
                metadata: { firebaseStorageDownloadTokens: downloadToken },
            },
        });
        const downloadUrl = `https://firebasestorage.googleapis.com/v0/b/${encodeURIComponent(bucket.name)}` +
            `/o/${encodeURIComponent(storagePath)}?alt=media&token=${downloadToken}`;
        stored.push({
            nombre: attachment.filename,
            mimeType: attachment.mimeType,
            size: bytes.length,
            storagePath,
            downloadUrl,
        });
    }
    await db().collection("TBL_GD_EXPEDIENTES").doc(input.expedienteId).set({
        cuerpoEntrada: readableEmailBody(extractBody(raw.payload)),
        destinatariosOriginales: text(headers.to),
        gmailRfcMessageId: text(headers["message-id"]),
        adjuntosEntrada: stored,
        entradaEstado: "disponible",
        entradaPreparadaAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
}
async function hydrateCorrespondenceFromMicrosoft(input) {
    const accessToken = await getMicrosoftAccessToken(input.cuentaId);
    const raw = await graphRequest(accessToken, `/me/messages/${encodeURIComponent(input.microsoftMessageId)}`, { "$select": "body,toRecipients,internetMessageId,hasAttachments" });
    const attachmentResult = raw.hasAttachments
        ? await graphRequest(accessToken, `/me/messages/${encodeURIComponent(input.microsoftMessageId)}/attachments`)
        : { value: [] };
    const attachments = (attachmentResult.value ?? []).filter((item) => text(item?.["@odata.type"]).endsWith("fileAttachment") &&
        text(item?.contentBytes));
    const stored = [];
    const bucket = admin.storage().bucket();
    for (let index = 0; index < attachments.length; index += 1) {
        const attachment = attachments[index];
        const bytes = Buffer.from(text(attachment.contentBytes), "base64");
        const originalName = text(attachment.name) || `adjunto_${index + 1}`;
        const filename = originalName.replace(/[\\/:*?"<>|]/g, "_").slice(0, 180);
        const storagePath = [
            "gestion_documental",
            "correspondencia",
            safeId(input.empresaId),
            safeId(input.expedienteId),
            "entrada",
            `${index + 1}_${filename}`,
        ].join("/");
        const file = bucket.file(storagePath);
        const downloadToken = (0, crypto_1.randomBytes)(24).toString("hex");
        await file.save(bytes, {
            resumable: false,
            metadata: {
                contentType: text(attachment.contentType) || "application/octet-stream",
                metadata: { firebaseStorageDownloadTokens: downloadToken },
            },
        });
        const downloadUrl = `https://firebasestorage.googleapis.com/v0/b/${encodeURIComponent(bucket.name)}` +
            `/o/${encodeURIComponent(storagePath)}?alt=media&token=${downloadToken}`;
        stored.push({
            nombre: originalName,
            mimeType: text(attachment.contentType) || "application/octet-stream",
            size: bytes.length,
            storagePath,
            downloadUrl,
        });
    }
    const recipients = Array.isArray(raw.toRecipients)
        ? raw.toRecipients
            .map((item) => text(item?.emailAddress?.address))
            .filter(Boolean)
            .join(", ")
        : "";
    await db().collection("TBL_GD_EXPEDIENTES").doc(input.expedienteId).set({
        cuerpoEntrada: readableEmailBody(raw?.body?.content),
        destinatariosOriginales: recipients,
        internetMessageId: text(raw.internetMessageId),
        adjuntosEntrada: stored,
        entradaEstado: "disponible",
        entradaPreparadaAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
}
async function hydrateCorrespondence(input) {
    const account = await db()
        .collection("TBL_CORREO_CUENTAS")
        .doc(input.cuentaId)
        .get();
    if (!account.exists)
        throw new Error("CORREO_ACCOUNT_NOT_FOUND");
    if (normalizeText(account.get("proveedor")) === "microsoft") {
        return hydrateCorrespondenceFromMicrosoft({
            expedienteId: input.expedienteId,
            empresaId: input.empresaId,
            cuentaId: input.cuentaId,
            microsoftMessageId: input.providerMessageId,
        });
    }
    return hydrateCorrespondenceFromGmail({
        expedienteId: input.expedienteId,
        empresaId: input.empresaId,
        cuentaId: input.cuentaId,
        gmailMessageId: input.providerMessageId,
    });
}
function responseAttachmentRows(value) {
    if (!Array.isArray(value))
        return [];
    return value
        .filter((item) => item && typeof item === "object")
        .map((item) => ({
        filename: text(item.nombre || item.filename),
        mimeType: text(item.mimeType) || "application/octet-stream",
        storagePath: text(item.storagePath),
    }))
        .filter((item) => item.filename && item.storagePath);
}
async function buildExpedienteResponse(input) {
    const to = extractEmailAddress(input.doc.get("respuestaDestinatario"));
    const subject = text(input.doc.get("respuestaAsunto"));
    const body = text(input.doc.get("respuestaCuerpo"));
    if (!to || !subject || !body) {
        throw new functions.https.HttpsError("failed-precondition", "Completa destinatario, asunto y respuesta antes de guardar en Gmail.");
    }
    const rows = responseAttachmentRows(input.doc.get("adjuntosRespuesta"));
    const bucket = admin.storage().bucket();
    let totalBytes = 0;
    const attachments = [];
    for (const row of rows) {
        const [bytes] = await bucket.file(row.storagePath).download();
        totalBytes += bytes.length;
        if (totalBytes > 20 * 1024 * 1024) {
            throw new functions.https.HttpsError("failed-precondition", "Los adjuntos superan 20 MB. Reduce el tamaño antes de guardar o enviar.");
        }
        attachments.push({ filename: row.filename, mimeType: row.mimeType, bytes });
    }
    const rawMime = buildReplyMime({
        from: text(input.account.get("email")),
        to,
        cc: textList(input.doc.get("respuestaCc")).map(extractEmailAddress).filter(Boolean),
        subject,
        body,
        inReplyTo: text(input.doc.get("gmailRfcMessageId")),
        attachments,
    });
    return {
        raw: Buffer.from(rawMime, "utf8").toString("base64url"),
        threadId: text(input.doc.get("gmailThreadId")),
        to,
    };
}
async function upsertGmailDraft(input) {
    const response = await buildExpedienteResponse({
        doc: input.doc,
        account: input.account,
    });
    const message = {
        raw: response.raw,
        ...(response.threadId ? { threadId: response.threadId } : {}),
    };
    const existingDraftId = text(input.doc.get("gmailDraftId"));
    let draft;
    if (existingDraftId) {
        try {
            draft = await gmailPost(input.accessToken, `/drafts/${encodeURIComponent(existingDraftId)}`, { id: existingDraftId, message }, "PUT");
        }
        catch (error) {
            const detail = error instanceof Error ? error.message : String(error);
            if (!detail.startsWith("GMAIL_API_404:"))
                throw error;
            draft = await gmailPost(input.accessToken, "/drafts", { message });
        }
    }
    else {
        draft = await gmailPost(input.accessToken, "/drafts", { message });
    }
    return {
        id: text(draft.id),
        messageId: text(draft.message?.id),
        threadId: text(draft.message?.threadId),
    };
}
async function buildMicrosoftResponse(input) {
    const to = extractEmailAddress(input.doc.get("respuestaDestinatario"));
    const subject = text(input.doc.get("respuestaAsunto"));
    const body = text(input.doc.get("respuestaCuerpo"));
    if (!to || !subject || !body) {
        throw new functions.https.HttpsError("failed-precondition", "Completa destinatario, asunto y respuesta antes de guardar el borrador.");
    }
    const rows = responseAttachmentRows(input.doc.get("adjuntosRespuesta"));
    const bucket = admin.storage().bucket();
    let totalBytes = 0;
    const attachments = [];
    for (const row of rows) {
        const [bytes] = await bucket.file(row.storagePath).download();
        totalBytes += bytes.length;
        if (totalBytes > 20 * 1024 * 1024) {
            throw new functions.https.HttpsError("failed-precondition", "Los adjuntos superan 20 MB. Reduce el tamaño antes de guardar o enviar.");
        }
        attachments.push({
            "@odata.type": "#microsoft.graph.fileAttachment",
            "name": row.filename,
            "contentType": row.mimeType,
            "contentBytes": bytes.toString("base64"),
        });
    }
    const recipients = (value) => textList(value)
        .map(extractEmailAddress)
        .filter(Boolean)
        .map((address) => ({ emailAddress: { address } }));
    return {
        message: {
            subject,
            body: { contentType: "Text", content: body },
            toRecipients: [{ emailAddress: { address: to } }],
            ccRecipients: recipients(input.doc.get("respuestaCc")),
        },
        attachments,
        to,
    };
}
async function upsertMicrosoftDraft(input) {
    const response = await buildMicrosoftResponse({ doc: input.doc });
    let draftId = text(input.doc.get("microsoftDraftId"));
    let threadId = text(input.doc.get("providerThreadId"));
    if (!draftId) {
        const sourceId = text(input.doc.get("providerMessageId") || input.doc.get("microsoftMessageId"));
        const draft = sourceId
            ? await graphWrite(input.accessToken, `/me/messages/${encodeURIComponent(sourceId)}/createReply`, {})
            : await graphWrite(input.accessToken, "/me/messages", response.message);
        draftId = text(draft.id);
        threadId = text(draft.conversationId) || threadId;
    }
    if (!draftId)
        throw new Error("MICROSOFT_DRAFT_ID_EMPTY");
    await graphWrite(input.accessToken, `/me/messages/${encodeURIComponent(draftId)}`, response.message, "PATCH");
    const currentAttachments = await graphRequest(input.accessToken, `/me/messages/${encodeURIComponent(draftId)}/attachments`, { "$select": "id" });
    for (const attachment of currentAttachments.value ?? []) {
        const id = text(attachment.id);
        if (id) {
            await graphWrite(input.accessToken, `/me/messages/${encodeURIComponent(draftId)}/attachments/${encodeURIComponent(id)}`, undefined, "DELETE");
        }
    }
    for (const attachment of response.attachments) {
        await graphWrite(input.accessToken, `/me/messages/${encodeURIComponent(draftId)}/attachments`, attachment);
    }
    return { id: draftId, threadId, to: response.to };
}
function gmailPermissionError(error) {
    const detail = error instanceof Error ? error.message : String(error);
    const normalized = normalizeText(detail);
    if (normalized.includes("access_token_scope_insufficient") ||
        normalized.includes("insufficient authentication scopes") ||
        normalized.includes("insufficient permission")) {
        return new functions.https.HttpsError("failed-precondition", "Reconecta este buzón Gmail desde Administración para autorizar Borradores y Envíos.");
    }
    return null;
}
function microsoftPermissionError(error) {
    const detail = error instanceof Error ? error.message : String(error);
    const normalized = normalizeText(detail);
    if (normalized.includes("erroraccessdenied") ||
        normalized.includes("insufficient privileges") ||
        normalized.includes("invalid_grant") ||
        normalized.includes("token_refresh")) {
        return new functions.https.HttpsError("failed-precondition", "Reconecta este buzón Microsoft desde Administración para autorizar Borradores y Envíos.");
    }
    return null;
}
function providerPermissionError(provider, error) {
    return provider === "microsoft"
        ? microsoftPermissionError(error)
        : gmailPermissionError(error);
}
/**
 * Radica un mensaje de Correo como expediente y crea su tarea canónica.
 * El ID determinístico evita duplicados incluso si el usuario hace doble clic.
 *
 * Radicar incluye elegir responsable y fecha límite, así que es una asignación:
 * exige rol `clasificador`.
 */
exports.correoCrearExpediente = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 120, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["clasificador"]);
    const correoMensajeId = text(data?.correoMensajeId);
    const responsableId = text(data?.responsableId);
    if (!correoMensajeId || !responsableId) {
        throw new functions.https.HttpsError("invalid-argument", "El correo y el responsable son obligatorios.");
    }
    const messageRef = db().collection("TBL_CORREO_MENSAJES").doc(correoMensajeId);
    const message = await messageRef.get();
    if (!message.exists || text(message.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Correo no encontrado para esta empresa.");
    }
    const expedienteId = safeId(`correo_${correoMensajeId}`);
    const expedienteRef = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const taskRef = db().collection("TBL_TAREAS").doc();
    const eventRef = db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc();
    const now = new Date();
    const year = now.getFullYear();
    const counterRef = db().collection("TBL_GD_CONTADORES").doc(`${safeId(caller.empresaId)}_${year}`);
    const responsableNombre = text(data?.responsableNombre) || await userName(responsableId);
    const creadorNombre = await userName(caller.userId);
    const fechaLimiteRaw = text(data?.fechaLimite);
    const fechaLimiteDate = fechaLimiteRaw ? new Date(fechaLimiteRaw) : null;
    const fechaLimite = fechaLimiteDate && !Number.isNaN(fechaLimiteDate.getTime())
        ? admin.firestore.Timestamp.fromDate(fechaLimiteDate)
        : null;
    const requiereAprobacion = data?.requiereAprobacion === true;
    const revisorId = requiereAprobacion ? text(data?.revisorId) : "";
    const prioridadRaw = normalizeText(data?.prioridad);
    const prioridad = ["baja", "media", "alta"].includes(prioridadRaw)
        ? prioridadRaw
        : "media";
    const correoCuenta = text(message.get("correoCuenta"));
    const proveedorCorreo = normalizeText(message.get("proveedor")) === "microsoft"
        ? "Microsoft 365"
        : "Gmail";
    const created = await db().runTransaction(async (transaction) => {
        const existing = await transaction.get(expedienteRef);
        if (existing.exists) {
            return {
                created: false,
                radicado: text(existing.get("radicado")),
                tareaId: text(existing.get("tareaId")),
            };
        }
        const counter = await transaction.get(counterRef);
        const sequence = numberValue(counter.get("ultimo")) + 1;
        const radicado = `GD-${year}-${sequence.toString().padStart(6, "0")}`;
        transaction.set(counterRef, {
            empresaId: caller.empresaId,
            year,
            ultimo: sequence,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        transaction.create(expedienteRef, {
            empresaId: caller.empresaId,
            radicado,
            origen: "correo",
            correoMensajeId,
            cuentaId: text(message.get("cuentaId")),
            correoCuenta,
            proveedor: text(message.get("proveedor")) || "gmail",
            providerMessageId: text(message.get("providerMessageId") || message.get("gmailMessageId")),
            providerThreadId: text(message.get("providerThreadId") || message.get("gmailThreadId")),
            gmailMessageId: text(message.get("gmailMessageId")),
            gmailThreadId: text(message.get("gmailThreadId")),
            microsoftMessageId: text(message.get("microsoftMessageId")),
            microsoftConversationId: text(message.get("microsoftConversationId")),
            internetMessageId: text(message.get("internetMessageId")),
            remitente: text(message.get("remitente")),
            asunto: text(message.get("asunto")),
            categoria: text(message.get("categoria")) || "General",
            palabrasClave: textList(message.get("palabrasClave")),
            fechaRecepcion: message.get("fechaCorreo") || admin.firestore.FieldValue.serverTimestamp(),
            fechaLimite,
            prioridad,
            estado: "asignado",
            responsableId,
            responsableNombre,
            creadorId: caller.userId,
            creadorNombre,
            requiereAprobacion,
            revisorId,
            revisorNombre: text(data?.revisorNombre),
            aprobacionEstado: requiereAprobacion ? "pendiente" : "no_requerida",
            entradaEstado: "preparando",
            respuestaAsunto: `Re: ${text(message.get("asunto"))}`,
            respuestaCuerpo: "",
            respuestaDestinatario: extractEmailAddress(message.get("remitente")),
            respuestaCc: [],
            adjuntosEntrada: [],
            adjuntosRespuesta: [],
            tareaId: taskRef.id,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        transaction.create(taskRef, {
            schemaVersion: 2,
            titulo: `Responder ${radicado}: ${text(message.get("asunto"))}`,
            descripcion: `Correspondencia recibida de ${text(message.get("remitente"))} en ${correoCuenta || "el buzón de correo"} (${proveedorCorreo}). Gestiona y responde desde Gestión de Correspondencia.`,
            estado: "en_progreso",
            status: "en_progreso",
            prioridad,
            priority: prioridad,
            asignado_uid: responsableId,
            asignado_nombre: responsableNombre,
            creador_id: caller.userId,
            creador_nombre: creadorNombre,
            aprobador_uid: revisorId || caller.userId,
            aprobador_nombre: text(data?.revisorNombre) || creadorNombre,
            requiere_aprobacion: requiereAprobacion,
            empresaId: caller.empresaId,
            empresas: [caller.empresaId],
            centroId: "global",
            areaId: text(data?.areaId),
            areaNombre: text(data?.areaNombre),
            fecha_creacion: admin.firestore.FieldValue.serverTimestamp(),
            fecha_limite: fechaLimite,
            sourceModule: "gestion_documental",
            sourceType: "correspondencia_correo",
            source: {
                moduleId: "gestion_documental",
                type: "correspondencia_correo",
                entityId: expedienteId,
                entityCollection: "TBL_GD_EXPEDIENTES",
                route: `/gestion-documental/correspondencia/${expedienteId}`,
            },
            correspondenciaId: expedienteId,
            correoMensajeId,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        transaction.create(eventRef, correspondenceEvent({
            empresaId: caller.empresaId,
            expedienteId,
            type: "radicado",
            userId: caller.userId,
            detail: `Correo recibido en ${correoCuenta || proveedorCorreo}, radicado como ${radicado} y asignado a ${responsableNombre}.`,
        }));
        transaction.set(messageRef, {
            expedienteId,
            radicado,
            tareaId: taskRef.id,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { created: true, radicado, tareaId: taskRef.id };
    });
    if (created.created) {
        try {
            await hydrateCorrespondence({
                expedienteId,
                empresaId: caller.empresaId,
                cuentaId: text(message.get("cuentaId")),
                providerMessageId: text(message.get("providerMessageId") || message.get("gmailMessageId")),
            });
        }
        catch (error) {
            console.error("[correo] preparar expediente", expedienteId, error);
            await expedienteRef.set({
                entradaEstado: "error",
                entradaError: "No fue posible descargar el contenido. Usa Reintentar desde el expediente.",
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
        }
    }
    return { ok: true, expedienteId, ...created };
});
/** Clasifica una prerradicación automática y activa su tarea operativa. */
exports.gdAsignarExpediente = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 120, memory: "512MB" })
    .https.onCall(async (data, context) => {
    // Clasificar y asignar es la decisión de fondo del proceso: define qué es
    // el documento, quién responde y para cuándo. Reservada a `clasificador`.
    const caller = await requireCorreoAccess(data, context, ["clasificador"]);
    const expedienteId = text(data?.expedienteId);
    const responsableId = text(data?.responsableId);
    const tipoDocumental = text(data?.tipoDocumental);
    const fechaLimiteRaw = text(data?.fechaLimite);
    const fechaLimiteDate = fechaLimiteRaw ? new Date(fechaLimiteRaw) : null;
    if (!expedienteId ||
        !responsableId ||
        !tipoDocumental ||
        !fechaLimiteDate ||
        Number.isNaN(fechaLimiteDate.getTime())) {
        throw new functions.https.HttpsError("invalid-argument", "Tipo documental, responsable y fecha límite son obligatorios.");
    }
    const responsable = await findUserByIdentity(responsableId);
    if (!responsable?.exists ||
        !userBelongsToEmpresa(responsable.data() ?? {}, caller.empresaId)) {
        throw new functions.https.HttpsError("failed-precondition", "El responsable no pertenece a la empresa activa.");
    }
    const responsableNombre = text(data?.responsableNombre) || await userName(responsable.id);
    const creadorNombre = await userName(caller.userId);
    const tipoCodigoRaw = text(data?.tipoDocumentalCodigo);
    const tipoCodigo = documentTypeCode(tipoCodigoRaw);
    if (!validOptionalDocumentTypeCode(tipoCodigoRaw)) {
        throw new functions.https.HttpsError("invalid-argument", "El tipo documental debe tener un código de exactamente 3 caracteres.");
    }
    const codigoExterno = text(data?.codigoExterno).slice(0, 80);
    const prioridadRaw = normalizeText(data?.prioridad);
    const prioridad = ["baja", "media", "alta"].includes(prioridadRaw)
        ? prioridadRaw
        : "media";
    const requiereAprobacion = data?.requiereAprobacion === true;
    const revisorId = requiereAprobacion ? text(data?.revisorId) : "";
    const expedienteRef = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const initial = await expedienteRef.get();
    if (!initial.exists || text(initial.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    const existingTaskId = text(initial.get("tareaId"));
    const taskRef = existingTaskId
        ? db().collection("TBL_TAREAS").doc(existingTaskId)
        : db().collection("TBL_TAREAS").doc();
    const eventRef = db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc();
    const deadline = admin.firestore.Timestamp.fromDate(fechaLimiteDate);
    let assignedTaskId = taskRef.id;
    let assignedInternalCode = "";
    await db().runTransaction(async (transaction) => {
        const current = await transaction.get(expedienteRef);
        if (!current.exists || text(current.get("empresaId")) !== caller.empresaId) {
            throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
        }
        // El código interno se asigna una sola vez. Una reasignación posterior
        // (otro responsable, otra fecha) conserva el código con el que el
        // expediente ya circuló en oficios y correos.
        const existingInternalCode = text(current.get("codigoInterno"));
        const dayStamp = bogotaDayStamp(new Date());
        const counterRef = tipoCodigo && !existingInternalCode
            ? db()
                .collection("TBL_GD_CONTADORES")
                .doc(safeId(`${caller.empresaId}_${tipoCodigo}_${dayStamp}`))
            : null;
        // Toda lectura de la transacción va antes de cualquier escritura.
        const counter = counterRef ? await transaction.get(counterRef) : null;
        let internalCode = existingInternalCode;
        let internalSequence = 0;
        if (counterRef && counter) {
            internalSequence = numberValue(counter.get("ultimo")) + 1;
            internalCode =
                `${tipoCodigo}${dayStamp}-${internalSequence.toString().padStart(3, "0")}`;
        }
        assignedInternalCode = internalCode;
        const currentTaskId = text(current.get("tareaId"));
        const effectiveTaskRef = currentTaskId
            ? db().collection("TBL_TAREAS").doc(currentTaskId)
            : taskRef;
        const taskId = effectiveTaskRef.id;
        assignedTaskId = taskId;
        if (counterRef && internalSequence > 0) {
            transaction.set(counterRef, {
                empresaId: caller.empresaId,
                tipoDocumentalCodigo: tipoCodigo,
                dia: dayStamp,
                ultimo: internalSequence,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
        }
        const taskPayload = {
            schemaVersion: 2,
            titulo: `Responder ${internalCode || text(current.get("radicado"))}: ` +
                `${text(current.get("asunto"))}`,
            descripcion: `Correspondencia ${tipoDocumental} recibida de ${text(current.get("remitente"))}. ` +
                "Gestiona los avances y la respuesta desde Gestión de Correspondencia.",
            estado: "en_progreso",
            status: "en_progreso",
            prioridad,
            priority: prioridad,
            asignado_uid: responsable.id,
            asignado_nombre: responsableNombre,
            creador_id: caller.userId,
            creador_nombre: creadorNombre,
            aprobador_uid: revisorId || caller.userId,
            aprobador_nombre: text(data?.revisorNombre) || creadorNombre,
            requiere_aprobacion: requiereAprobacion,
            empresaId: caller.empresaId,
            empresas: [caller.empresaId],
            centroId: "global",
            areaId: text(data?.areaId),
            fecha_limite: deadline,
            sourceModule: "gestion_documental",
            sourceType: "correspondencia_correo",
            source: {
                moduleId: "gestion_documental",
                type: "correspondencia_correo",
                entityId: expedienteId,
                entityCollection: "TBL_GD_EXPEDIENTES",
                route: `/gestion-documental/correspondencia/${expedienteId}`,
            },
            correspondenciaId: expedienteId,
            correoMensajeId: text(current.get("correoMensajeId")),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        };
        if (currentTaskId) {
            transaction.set(effectiveTaskRef, taskPayload, { merge: true });
        }
        else {
            transaction.create(effectiveTaskRef, {
                ...taskPayload,
                fecha_creacion: admin.firestore.FieldValue.serverTimestamp(),
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
            });
        }
        transaction.set(expedienteRef, {
            estado: "asignado",
            clasificacionEstado: "clasificado",
            tipoDocumental,
            categoria: tipoDocumental,
            ...(tipoCodigo ? { tipoDocumentalCodigo: tipoCodigo } : {}),
            ...(internalCode ? { codigoInterno: internalCode } : {}),
            codigoExterno,
            prioridad,
            responsableId: responsable.id,
            responsableNombre,
            areaId: text(data?.areaId),
            areaNombre: text(data?.areaNombre),
            fechaLimite: deadline,
            tareaId: taskId,
            requiereAprobacion,
            revisorId,
            revisorNombre: requiereAprobacion ? text(data?.revisorNombre) : "",
            aprobacionEstado: requiereAprobacion ? "pendiente" : "no_requerida",
            clasificadoPor: caller.userId,
            clasificadoAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        transaction.create(eventRef, correspondenceEvent({
            empresaId: caller.empresaId,
            expedienteId,
            type: existingTaskId ? "reasignado" : "clasificado_asignado",
            userId: caller.userId,
            detail: `${tipoDocumental}${internalCode ? ` (${internalCode})` : ""} ` +
                `asignado a ${responsableNombre} con fecha límite ` +
                `${fechaLimiteDate.toISOString().slice(0, 10)}.`,
        }));
    });
    const currentState = text(initial.get("entradaEstado"));
    if (!["disponible", "preparando"].includes(currentState)) {
        await expedienteRef.set({
            entradaEstado: "preparando",
            entradaError: admin.firestore.FieldValue.delete(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        try {
            await hydrateCorrespondence({
                expedienteId,
                empresaId: caller.empresaId,
                cuentaId: text(initial.get("cuentaId")),
                providerMessageId: text(initial.get("providerMessageId") || initial.get("gmailMessageId")),
            });
        }
        catch (error) {
            console.error("[correo] preparar prerradicación", expedienteId, error);
            await expedienteRef.set({
                entradaEstado: "error",
                entradaError: "No fue posible descargar el correo y sus adjuntos. Usa Reintentar.",
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
        }
    }
    return {
        ok: true,
        expedienteId,
        tareaId: assignedTaskId,
        codigoInterno: assignedInternalCode,
    };
});
/**
 * Completa el código interno de expedientes clasificados antes de que existiera
 * el maestro documental. No modifica ningún código ya asignado.
 *
 * La fecha sale de la clasificación original; si el dato legado no la tiene,
 * usa la recepción y, por último, la creación. El contador es independiente
 * por empresa, tipo y día, igual que en la clasificación actual.
 */
exports.gdCodificarExpedientesHistoricos = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 540, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["administrador"]);
    const typeSnap = await db()
        .collection("TBL_GD_TIPOS_DOCUMENTALES")
        .where("empresaId", "==", caller.empresaId)
        .get();
    const codesByName = new Map();
    for (const doc of typeSnap.docs) {
        const row = doc.data();
        const code = documentTypeCode(row.codigo);
        if (code.length !== 3)
            continue;
        const names = [text(row.nombre), text(row.nombreLower), text(row.alias)];
        for (const name of names) {
            const normalized = normalizeText(name);
            if (normalized)
                codesByName.set(normalized, code);
        }
    }
    const expedienteSnap = await db()
        .collection("TBL_GD_EXPEDIENTES")
        .where("empresaId", "==", caller.empresaId)
        .get();
    // Si alguna ejecución anterior dejó códigos pero no contador, el máximo
    // observado evita volver a producir un consecutivo ya usado.
    const maxByGroup = new Map();
    for (const doc of expedienteSnap.docs) {
        const match = text(doc.get("codigoInterno"))
            .toUpperCase()
            .match(/^([A-Z0-9]{3})(\d{6})-(\d+)$/);
        if (!match)
            continue;
        const key = `${match[1]}_${match[2]}`;
        maxByGroup.set(key, Math.max(maxByGroup.get(key) ?? 0, Number(match[3])));
    }
    let actualizados = 0;
    let yaCodificados = 0;
    let sinTipo = 0;
    let sinFecha = 0;
    let errores = 0;
    for (const expediente of expedienteSnap.docs) {
        if (text(expediente.get("codigoInterno"))) {
            yaCodificados++;
            continue;
        }
        const typeNames = [
            text(expediente.get("tipoDocumental")),
            text(expediente.get("categoria")),
            text(expediente.get("tipoDocumentalSugerido")),
        ];
        let typeCode = documentTypeCode(expediente.get("tipoDocumentalCodigo"));
        if (typeCode.length !== 3) {
            typeCode = "";
            for (const name of typeNames) {
                const mapped = codesByName.get(normalizeText(name));
                if (mapped) {
                    typeCode = mapped;
                    break;
                }
            }
        }
        // Respaldo para registros clasificados con un tipo que todavía no está
        // en el maestro. Sigue exactamente la regla de las tres primeras letras.
        if (typeCode.length !== 3) {
            typeCode = documentTypeCode(typeNames.find(Boolean));
        }
        if (typeCode.length !== 3) {
            sinTipo++;
            continue;
        }
        const originalDate = timestampValue(expediente.get("clasificadoAt")) ??
            timestampValue(expediente.get("fechaRecepcion")) ??
            timestampValue(expediente.get("createdAt"));
        if (!originalDate) {
            sinFecha++;
            continue;
        }
        const dayStamp = bogotaDayStamp(originalDate.toDate());
        const groupKey = `${typeCode}_${dayStamp}`;
        const counterRef = db()
            .collection("TBL_GD_CONTADORES")
            .doc(safeId(`${caller.empresaId}_${typeCode}_${dayStamp}`));
        const eventRef = db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc();
        try {
            const assignedSequence = await db().runTransaction(async (transaction) => {
                const [current, counter] = await Promise.all([
                    transaction.get(expediente.ref),
                    transaction.get(counterRef),
                ]);
                if (!current.exists || text(current.get("codigoInterno")))
                    return null;
                const observed = maxByGroup.get(groupKey) ?? 0;
                const sequence = Math.max(numberValue(counter.get("ultimo")), observed) + 1;
                const internalCode = `${typeCode}${dayStamp}-${sequence.toString().padStart(3, "0")}`;
                transaction.set(counterRef, {
                    empresaId: caller.empresaId,
                    tipoDocumentalCodigo: typeCode,
                    dia: dayStamp,
                    ultimo: sequence,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                }, { merge: true });
                transaction.set(expediente.ref, {
                    tipoDocumentalCodigo: typeCode,
                    codigoInterno: internalCode,
                    codigoMigradoAt: admin.firestore.FieldValue.serverTimestamp(),
                    codigoMigradoPor: caller.userId,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                }, { merge: true });
                transaction.create(eventRef, correspondenceEvent({
                    empresaId: caller.empresaId,
                    expedienteId: expediente.id,
                    type: "codigo_interno_migrado",
                    userId: caller.userId,
                    detail: `Código histórico asignado: ${internalCode}.`,
                }));
                return sequence;
            });
            if (assignedSequence != null) {
                maxByGroup.set(groupKey, assignedSequence);
                actualizados++;
            }
        }
        catch (error) {
            errores++;
            console.error("[correspondencia] error codificando histórico", {
                empresaId: caller.empresaId,
                expedienteId: expediente.id,
                error,
            });
        }
    }
    return {
        ok: errores === 0,
        total: expedienteSnap.size,
        actualizados,
        yaCodificados,
        sinTipo,
        sinFecha,
        errores,
    };
});
/**
 * Cierra el proceso por decisión explícita del responsable, o del administrador
 * del módulo.
 *
 * El administrador entra porque en la prueba del 07-ago quedó un expediente que
 * nadie podía cerrar: estaba asignado a otra persona y el administrador recibía
 * "No tienes permiso para realizar esta acción". Sigue siendo una decisión
 * explícita y queda registrado en `terminadoPor` quién la tomó.
 *
 * El expediente pasa a "terminado" de una vez — es la palabra del responsable
 * sobre el proceso, y eso ya lo pidió Oscar tal cual. La tarea vinculada, en
 * cambio, **no** salta a "finalizado": se pone en solicitud de finalización
 * (`por_aprobar`), igual que cualquier otra tarea de la app cuando el
 * asignado dice que terminó. Antes se saltaba ese paso, así que una
 * correspondencia cerrada aparecía en Gestión de tareas como Finalizado sin
 * que el aprobador (`aprobador_uid`, el revisor o quien clasificó) la
 * confirmara — inconsistente con Compras, Facturación e Interventoría, que sí
 * pasan por ahí. `_approveFinish` en `created_tasks_screen.dart` es quien
 * completa el segundo paso.
 */
/** Registra una respuesta ya enviada fuera de la app, sin enviarla ni aprobarla. */
exports.gdRegistrarRespuestaExterna = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    const path = text(data?.storagePath);
    if (!expedienteId || expedienteId.includes("/")) {
        throw new functions.https.HttpsError("invalid-argument", "Expediente inválido.");
    }
    const ref = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const checkAccess = (doc) => {
        if (!doc.exists || text(doc.get("empresaId")) !== caller.empresaId) {
            throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
        }
        if (!(0, correo_alert_policy_1.canRegisterExternalResponse)({
            userId: caller.userId, responsableId: text(doc.get("responsableId")), role: caller.role,
        })) {
            throw new functions.https.HttpsError("permission-denied", "Solo el responsable o administrador puede registrar la respuesta.");
        }
    };
    const current = await ref.get();
    checkAccess(current);
    if ((0, correo_alert_policy_1.correspondenceHasResponse)(current.data() ?? {}))
        return { ok: true, alreadyRegistered: true };
    const prefix = `gestion_documental/correspondencia/${caller.empresaId}/${expedienteId}/soportes-contestado/${caller.userId}/`;
    if (!path.startsWith(prefix) || path.slice(prefix.length).includes("/") || path.includes("..")) {
        throw new functions.https.HttpsError("invalid-argument", "Adjunta un soporte de este expediente.");
    }
    const file = admin.storage().bucket().file(path);
    let metadata;
    try {
        [metadata] = await file.getMetadata();
    }
    catch (_) {
        throw new functions.https.HttpsError("failed-precondition", "El soporte no está disponible. Adjunta de nuevo.");
    }
    const mime = text(metadata.contentType);
    const size = Number(metadata.size);
    if (!["image/png", "image/jpeg", "application/pdf"].includes(mime) || !size || size > 10 * 1024 * 1024) {
        throw new functions.https.HttpsError("invalid-argument", "El soporte debe ser PNG, JPG o PDF de hasta 10 MB.");
    }
    const attachment = {
        nombre: path.slice(prefix.length).replace(/^\d+_/, ""),
        storagePath: path, mimeType: mime, size,
        downloadUrl: await (0, storage_1.getDownloadURL)(file),
        origen: "respuesta_externa_declarada",
    };
    const eventRef = db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc();
    return db().runTransaction(async (tx) => {
        const doc = await tx.get(ref);
        checkAccess(doc);
        if ((0, correo_alert_policy_1.correspondenceHasResponse)(doc.data() ?? {}))
            return { ok: true, alreadyRegistered: true };
        if (["terminado", "finalizado", "cerrado"].includes(text(doc.get("estado")))) {
            throw new functions.https.HttpsError("failed-precondition", "El proceso ya está cerrado.");
        }
        tx.update(ref, {
            respuestaExternaRegistrada: true,
            respuestaExternaRegistradaPor: caller.userId,
            respuestaExternaRegistradaAt: admin.firestore.FieldValue.serverTimestamp(),
            soportesRespuestaExterna: admin.firestore.FieldValue.arrayUnion([attachment]),
            envioOrigen: "declaracion_manual",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.create(eventRef, correspondenceEvent({
            empresaId: caller.empresaId, expedienteId, type: "respuesta_externa_declarada",
            userId: caller.userId,
            detail: "Marcó Ya contesté y adjuntó un soporte. No se envió correo ni se aprobó o cerró el proceso.",
        }));
        return { ok: true, alreadyRegistered: false };
    });
});
exports.gdTerminarExpediente = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    if (!expedienteId || expedienteId.includes("/")) {
        throw new functions.https.HttpsError("invalid-argument", "El expediente es obligatorio.");
    }
    const expedienteRef = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const expediente = await expedienteRef.get();
    if (!expediente.exists || text(expediente.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    const currentState = normalizeText(expediente.get("estado"));
    if (["terminado", "finalizado", "cerrado", "respondido"].includes(currentState)) {
        return { ok: true, alreadyFinished: true };
    }
    const responsableId = text(expediente.get("responsableId"));
    const esAdministrador = caller.role === "administrador";
    if (!esAdministrador && (!responsableId || responsableId !== caller.userId)) {
        throw new functions.https.HttpsError("permission-denied", "Solo el responsable asignado o un administrador del módulo puede " +
            "terminar este proceso.");
    }
    // El cierre lleva motivo y justificación: cerrar sin responder (un correo
    // que no nos compete, una circular informativa) tiene que quedar explicado
    // con palabras en el expediente y en la bitácora, no deducirse después.
    const validado = (0, gd_cierre_policy_1.validateGdCierre)({
        motivo: data?.motivoCierre,
        justificacion: data?.justificacion,
        tieneRespuesta: (0, correo_alert_policy_1.correspondenceHasResponse)(expediente.data() ?? {}),
    });
    if ("error" in validado) {
        throw new functions.https.HttpsError("invalid-argument", validado.error);
    }
    const { cierre } = validado;
    const soporte = await gdCierreSoporte({
        empresaId: caller.empresaId,
        expedienteId,
        userId: caller.userId,
        storagePath: text(data?.soporteStoragePath),
    });
    const tareaId = text(expediente.get("tareaId"));
    const cerradorNombre = await userName(caller.userId);
    const cerradoPorTercero = esAdministrador && responsableId !== caller.userId;
    const detalleCierre = (0, gd_cierre_policy_1.gdCierreEventDetail)({ cerradoPorTercero, cierre });
    const batch = db().batch();
    batch.set(expedienteRef, {
        estado: "terminado",
        terminadoPor: caller.userId,
        terminadoAt: admin.firestore.FieldValue.serverTimestamp(),
        cierreMotivo: cierre.motivo,
        cierreJustificacion: cierre.justificacion,
        cierreSinRespuesta: cierre.sinRespuesta,
        ...(soporte ? { cierreSoportes: admin.firestore.FieldValue.arrayUnion([soporte]) } : {}),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    if (tareaId) {
        // Mismo contrato que `complete_task_screen.dart` cuando el asignado pide
        // finalizar: no se toca `estado` a "finalizado" aquí, solo se abre la
        // solicitud. Quien aparezca en `aprobador_uid` la confirma desde
        // "Tareas por aprobar", como con cualquier otra tarea de la app.
        // El aprobador ve el motivo en el último evento de la tarea, para que
        // no tenga que abrir el expediente a averiguar por qué se cerró.
        batch.set(db().collection("TBL_TAREAS").doc(tareaId), {
            estado: "por_aprobar",
            status: "por_aprobar",
            solicitud_finalizacion_estado: "pendiente",
            solicitud_finalizacion_at: admin.firestore.FieldValue.serverTimestamp(),
            solicitud_finalizacion_by_uid: caller.userId,
            solicitud_finalizacion_by_nombre: cerradorNombre,
            solicitud_finalizacion_motivo: cierre.motivo,
            solicitud_finalizacion_justificacion: cierre.justificacion,
            lastEventType: "solicitud_finalizacion",
            lastEventAt: admin.firestore.FieldValue.serverTimestamp(),
            lastEventText: `Solicitud de finalización enviada por ${cerradorNombre}. ${detalleCierre}`,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    }
    batch.create(db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc(), correspondenceEvent({
        empresaId: caller.empresaId,
        expedienteId,
        type: cierre.sinRespuesta ? "proceso_terminado_sin_respuesta" : "proceso_terminado",
        userId: caller.userId,
        // Que lo cierre un administrador en lugar del responsable, y por qué,
        // tiene que quedar dicho en la bitácora, no deducirse comparando
        // cédulas ni mirando si `enviadoAt` está vacío.
        detail: soporte ? `${detalleCierre} Soporte: ${soporte.nombre}.` : detalleCierre,
    }));
    await batch.commit();
    return { ok: true };
});
/**
 * Soporte opcional del cierre (pantallazo o PDF que explica por qué se cierra:
 * el correo donde otra entidad asumió el caso, por ejemplo). El cliente lo
 * sube a `.../soportes-cierre/{userId}/` y aquí se verifica que exista y sea
 * del expediente y de quien cierra, igual que el soporte de "Ya contesté".
 * @param {object} input Empresa, expediente, quien cierra y ruta en Storage.
 * @return {Promise<Record<string, unknown> | null>} Metadatos del soporte, o null si no se adjuntó.
 */
async function gdCierreSoporte(input) {
    const path = input.storagePath;
    if (!path)
        return null;
    const prefix = `gestion_documental/correspondencia/${input.empresaId}/${input.expedienteId}/soportes-cierre/${input.userId}/`;
    if (!path.startsWith(prefix) || path.slice(prefix.length).includes("/") || path.includes("..")) {
        throw new functions.https.HttpsError("invalid-argument", "Adjunta un soporte de este expediente.");
    }
    const file = admin.storage().bucket().file(path);
    let metadata;
    try {
        [metadata] = await file.getMetadata();
    }
    catch (_) {
        throw new functions.https.HttpsError("failed-precondition", "El soporte no está disponible. Adjunta de nuevo.");
    }
    const mime = text(metadata.contentType);
    const size = Number(metadata.size);
    if (!["image/png", "image/jpeg", "application/pdf"].includes(mime) || !size || size > 10 * 1024 * 1024) {
        throw new functions.https.HttpsError("invalid-argument", "El soporte debe ser PNG, JPG o PDF de hasta 10 MB.");
    }
    return {
        nombre: path.slice(prefix.length).replace(/^\d+_/, ""),
        storagePath: path, mimeType: mime, size,
        downloadUrl: await (0, storage_1.getDownloadURL)(file),
        origen: "cierre",
    };
}
/** Reintenta la descarga del cuerpo y adjuntos del correo original. */
exports.correoPrepararExpediente = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 120, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    const ref = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const doc = await ref.get();
    if (!doc.exists || text(doc.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    await ref.set({ entradaEstado: "preparando", updatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
    await hydrateCorrespondence({
        expedienteId,
        empresaId: caller.empresaId,
        cuentaId: text(doc.get("cuentaId")),
        providerMessageId: text(doc.get("providerMessageId") || doc.get("gmailMessageId")),
    });
    return { ok: true };
});
/** Aprueba o devuelve una respuesta cuando el expediente exige revisión. */
exports.gdRevisarRespuesta = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    const decision = normalizeText(data?.decision);
    if (!["aprobada", "rechazada"].includes(decision)) {
        throw new functions.https.HttpsError("invalid-argument", "Decisión inválida.");
    }
    const ref = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const doc = await ref.get();
    if (!doc.exists || text(doc.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    const assignedReviewer = text(doc.get("revisorId"));
    if (assignedReviewer && assignedReviewer !== caller.userId && caller.role !== "administrador") {
        throw new functions.https.HttpsError("permission-denied", "Solo el revisor asignado puede decidir.");
    }
    const detail = text(data?.comentario);
    await ref.set({
        aprobacionEstado: decision,
        revisionComentario: detail,
        revisadoPor: caller.userId,
        revisadoAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    await db().collection("TBL_GD_EXPEDIENTES_EVENTOS").add(correspondenceEvent({
        empresaId: caller.empresaId,
        expedienteId,
        type: decision,
        userId: caller.userId,
        detail: detail || `Respuesta ${decision}.`,
    }));
    return { ok: true, decision };
});
/** Crea o actualiza el borrador real en la carpeta Borradores de Gmail. */
exports.correoGuardarBorradorGmail = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 120, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    const ref = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const doc = await ref.get();
    if (!doc.exists || text(doc.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    if ((0, correo_alert_policy_1.correspondenceHasResponse)(doc.data() ?? {})) {
        throw new functions.https.HttpsError("failed-precondition", "La respuesta ya fue enviada y no puede volver a guardarse como borrador.");
    }
    const accountId = text(doc.get("cuentaId"));
    const account = await db().collection("TBL_CORREO_CUENTAS").doc(accountId).get();
    if (!account.exists || text(account.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("failed-precondition", "El buzón original ya no está disponible.");
    }
    const provider = normalizeText(account.get("proveedor")) === "microsoft"
        ? "microsoft"
        : "gmail";
    try {
        if (provider === "microsoft") {
            const accessToken = await getMicrosoftAccessToken(accountId);
            const draft = await upsertMicrosoftDraft({ accessToken, doc });
            await ref.set({
                providerDraftId: draft.id,
                microsoftDraftId: draft.id,
                microsoftDraftConversationId: draft.threadId,
                microsoftDraftUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            await db().collection("TBL_GD_EXPEDIENTES_EVENTOS").add(correspondenceEvent({
                empresaId: caller.empresaId,
                expedienteId,
                type: "borrador_microsoft_guardado",
                userId: caller.userId,
                detail: "El borrador fue guardado en Microsoft 365.",
            }));
            return { ok: true, draftId: draft.id, messageId: draft.id };
        }
        const accessToken = await getGmailAccessToken(accountId);
        const draft = await upsertGmailDraft({ accessToken, doc, account });
        await ref.set({
            providerDraftId: draft.id,
            gmailDraftId: draft.id,
            gmailDraftMessageId: draft.messageId,
            gmailDraftThreadId: draft.threadId,
            gmailDraftUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        await db().collection("TBL_GD_EXPEDIENTES_EVENTOS").add(correspondenceEvent({
            empresaId: caller.empresaId,
            expedienteId,
            type: "borrador_gmail_guardado",
            userId: caller.userId,
            detail: "El borrador fue guardado en Gmail.",
        }));
        return { ok: true, draftId: draft.id, messageId: draft.messageId };
    }
    catch (error) {
        const permissionError = providerPermissionError(provider, error);
        if (permissionError) {
            await account.ref.set({
                requiereReconexionEnvio: true,
                ultimoErrorEnvio: permissionError.message,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            throw permissionError;
        }
        throw error;
    }
});
/** Envía la respuesta dentro del mismo hilo sin cerrar el proceso. */
exports.correoEnviarRespuesta = functions
    .region(REGION)
    .runWith({ timeoutSeconds: 120, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    const expedienteId = text(data?.expedienteId);
    const ref = db().collection("TBL_GD_EXPEDIENTES").doc(expedienteId);
    const doc = await ref.get();
    if (!doc.exists || text(doc.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Expediente no encontrado.");
    }
    if ((0, correo_alert_policy_1.correspondenceHasResponse)(doc.data() ?? {})) {
        return {
            ok: true,
            alreadySent: true,
            messageId: text(doc.get("providerSentMessageId") || doc.get("gmailSentMessageId")),
        };
    }
    if (doc.get("requiereAprobacion") === true && text(doc.get("aprobacionEstado")) !== "aprobada") {
        throw new functions.https.HttpsError("failed-precondition", "La respuesta requiere aprobación antes de enviarse.");
    }
    const accountId = text(doc.get("cuentaId"));
    const account = await db().collection("TBL_CORREO_CUENTAS").doc(accountId).get();
    if (!account.exists || text(account.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("failed-precondition", "El buzón original ya no está disponible.");
    }
    const provider = normalizeText(account.get("proveedor")) === "microsoft"
        ? "microsoft"
        : "gmail";
    let sent;
    let draftId = "";
    let to = "";
    try {
        if (provider === "microsoft") {
            const accessToken = await getMicrosoftAccessToken(accountId);
            const draft = await upsertMicrosoftDraft({ accessToken, doc });
            draftId = draft.id;
            to = draft.to;
            await graphWrite(accessToken, `/me/messages/${encodeURIComponent(draft.id)}/send`, {});
            sent = { id: draft.id, threadId: draft.threadId };
        }
        else {
            const accessToken = await getGmailAccessToken(accountId);
            const response = await buildExpedienteResponse({ doc, account });
            to = response.to;
            const draft = await upsertGmailDraft({ accessToken, doc, account });
            draftId = draft.id;
            sent = await gmailPost(accessToken, "/drafts/send", { id: draft.id });
        }
    }
    catch (error) {
        const permissionError = providerPermissionError(provider, error);
        if (permissionError) {
            await account.ref.set({
                requiereReconexionEnvio: true,
                ultimoErrorEnvio: permissionError.message,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            throw permissionError;
        }
        throw error;
    }
    const batch = db().batch();
    batch.set(ref, {
        providerSentMessageId: text(sent.id),
        providerSentThreadId: text(sent.threadId),
        providerDraftSentId: draftId,
        providerDraftId: admin.firestore.FieldValue.delete(),
        gmailSentMessageId: text(sent.id),
        gmailSentThreadId: text(sent.threadId),
        gmailDraftSentId: draftId,
        gmailDraftId: admin.firestore.FieldValue.delete(),
        microsoftSentMessageId: provider === "microsoft" ? text(sent.id) : "",
        microsoftSentConversationId: provider === "microsoft" ? text(sent.threadId) : "",
        microsoftDraftSentId: provider === "microsoft" ? draftId : "",
        microsoftDraftId: admin.firestore.FieldValue.delete(),
        enviadoPor: caller.userId,
        enviadoAt: admin.firestore.FieldValue.serverTimestamp(),
        envioOrigen: "aplicacion",
        envioCanal: provider,
        enviadoDesde: text(account.get("email")),
        ultimoCorreoSalienteId: text(sent.id),
        ultimoCorreoSalienteAt: admin.firestore.FieldValue.serverTimestamp(),
        ultimoCorreoSalienteDestinatarios: to,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    batch.create(db().collection("TBL_GD_EXPEDIENTES_EVENTOS").doc(), correspondenceEvent({
        empresaId: caller.empresaId,
        expedienteId,
        type: "respuesta_enviada",
        userId: caller.userId,
        detail: `Respuesta enviada a ${to} desde ${text(account.get("email"))}.`,
    }));
    await batch.commit();
    return { ok: true, messageId: text(sent.id), threadId: text(sent.threadId) };
});
/** Inicia OAuth individual para un buzón Gmail personal. */
exports.correoGmailAuthorize = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["administrador"]);
    const accountId = text(data?.cuentaId || data?.accountId);
    const account = await db().collection("TBL_CORREO_CUENTAS").doc(accountId).get();
    if (!account.exists || text(account.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Buzón no encontrado para esta empresa.");
    }
    const config = gmailOAuthConfig();
    const state = (0, crypto_1.randomBytes)(32).toString("base64url");
    await db().collection("TBL_CORREO_OAUTH_STATES").doc(state).set({
        empresaId: caller.empresaId,
        cuentaId: accountId,
        userId: caller.userId,
        provider: "gmail",
        expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await account.ref.set({ estadoIntegracion: "autorizacion_pendiente" }, { merge: true });
    const url = new URL(GMAIL_AUTH_URL);
    url.searchParams.set("client_id", config.clientId);
    url.searchParams.set("redirect_uri", config.redirectUri);
    url.searchParams.set("response_type", "code");
    url.searchParams.set("scope", GMAIL_SCOPE);
    url.searchParams.set("access_type", "offline");
    url.searchParams.set("prompt", "consent");
    url.searchParams.set("state", state);
    return { authorizationUrl: url.toString(), redirectUri: config.redirectUri };
});
/** Callback registrado en Google Cloud OAuth. Intercambia y cifra el refresh token. */
exports.correoGmailCallback = functions
    .region(REGION)
    .https.onRequest(async (req, res) => {
    const show = (title, body, status = 200) => {
        res.status(status).set("Content-Type", "text/html; charset=utf-8").send(`<!doctype html><html><body style="font-family:Arial;padding:32px;color:#1e293b"><h2>${title}</h2><p>${body}</p><p>Puedes cerrar esta ventana y volver a la aplicación.</p></body></html>`);
    };
    try {
        const code = text(req.query?.code);
        const state = text(req.query?.state);
        const oauthError = text(req.query?.error);
        if (oauthError)
            return show("Autorización cancelada", "Google no autorizó el acceso al buzón.", 400);
        if (!code || !state)
            return show("Enlace inválido", "Faltan parámetros de autorización.", 400);
        const stateRef = db().collection("TBL_CORREO_OAUTH_STATES").doc(state);
        const stateDoc = await stateRef.get();
        if (!stateDoc.exists)
            return show("Enlace vencido", "Inicia la conexión nuevamente desde Correo.", 400);
        if (text(stateDoc.get("provider")) && text(stateDoc.get("provider")) !== "gmail") {
            return show("Enlace inválido", "El proveedor de autorización no coincide.", 400);
        }
        const expires = timestampValue(stateDoc.get("expiresAt"));
        if (!expires || expires.toMillis() < Date.now()) {
            await stateRef.delete();
            return show("Enlace vencido", "Inicia la conexión nuevamente desde Correo.", 400);
        }
        const config = gmailOAuthConfig();
        const body = new URLSearchParams({
            code,
            client_id: config.clientId,
            client_secret: config.clientSecret,
            redirect_uri: config.redirectUri,
            grant_type: "authorization_code",
        });
        const exchange = await fetch(GMAIL_TOKEN_URL, {
            method: "POST",
            headers: { "Content-Type": "application/x-www-form-urlencoded" },
            body: body.toString(),
        });
        if (!exchange.ok)
            throw new Error(`GMAIL_OAUTH_EXCHANGE_${exchange.status}`);
        const token = (await exchange.json());
        const accessToken = text(token.access_token);
        const refreshToken = text(token.refresh_token);
        if (!accessToken || !refreshToken)
            throw new Error("GMAIL_OAUTH_REFRESH_TOKEN_MISSING");
        const refreshTokenExpiresIn = numberValue(token.refresh_token_expires_in);
        const refreshTokenExpiresAt = refreshTokenExpiresIn > 0
            ? admin.firestore.Timestamp.fromMillis(Date.now() + refreshTokenExpiresIn * 1000)
            : admin.firestore.FieldValue.delete();
        const profile = await gmailRequest(accessToken, "/profile");
        const accountId = text(stateDoc.get("cuentaId"));
        const accountRef = db().collection("TBL_CORREO_CUENTAS").doc(accountId);
        const account = await accountRef.get();
        const accountName = account.get("nombrePersonalizado") === true
            ? text(account.get("nombre"))
            : text(profile.emailAddress);
        await db().collection("TBL_CORREO_CREDENCIALES").doc(accountId).set({
            provider: "gmail",
            refreshTokenEncrypted: encrypt(refreshToken),
            refreshTokenExpiresAt,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        await accountRef.set({
            email: text(profile.emailAddress),
            nombre: accountName,
            proveedor: "gmail",
            activa: true,
            estadoIntegracion: "conectado",
            ultimoEstado: "ok",
            gmailRefreshTokenPresent: true,
            gmailRefreshTokenExpiresAt: refreshTokenExpiresAt,
            gmailScopes: text(token.scope).split(/\s+/).filter(Boolean),
            requiereReconexionEnvio: false,
            requiereReconexion: false,
            conectadoAt: admin.firestore.FieldValue.serverTimestamp(),
            ultimoError: admin.firestore.FieldValue.delete(),
            ultimoErrorEnvio: admin.firestore.FieldValue.delete(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        await stateRef.delete();
        return show("Gmail conectado", "El buzón fue autorizado correctamente.");
    }
    catch (error) {
        console.error("[correo] Gmail OAuth callback error", error);
        return show("No fue posible conectar Gmail", "Revisa la configuración OAuth e inténtalo de nuevo.", 500);
    }
});
/** Inicia OAuth delegado para un buzón Microsoft 365 / Exchange Online. */
exports.correoMicrosoftAuthorize = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["administrador"]);
    const accountId = text(data?.cuentaId || data?.accountId);
    const account = await db().collection("TBL_CORREO_CUENTAS").doc(accountId).get();
    if (!account.exists || text(account.get("empresaId")) !== caller.empresaId) {
        throw new functions.https.HttpsError("not-found", "Buzón no encontrado para esta empresa.");
    }
    const expectedEmail = extractEmailAddress(account.get("email"));
    if (!expectedEmail) {
        throw new functions.https.HttpsError("failed-precondition", "Indica el correo exacto de Microsoft 365 antes de conectarlo.");
    }
    const config = microsoftOAuthConfig();
    const state = (0, crypto_1.randomBytes)(32).toString("base64url");
    await db().collection("TBL_CORREO_OAUTH_STATES").doc(state).set({
        empresaId: caller.empresaId,
        cuentaId: accountId,
        userId: caller.userId,
        provider: "microsoft",
        expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await account.ref.set({
        proveedor: "microsoft",
        estadoIntegracion: "autorizacion_pendiente",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    const url = new URL(microsoftOAuthEndpoint("authorize"));
    url.searchParams.set("client_id", config.clientId);
    url.searchParams.set("redirect_uri", config.redirectUri);
    url.searchParams.set("response_type", "code");
    url.searchParams.set("response_mode", "query");
    url.searchParams.set("scope", MICROSOFT_SCOPE);
    url.searchParams.set("prompt", "select_account");
    url.searchParams.set("state", state);
    return { authorizationUrl: url.toString(), redirectUri: config.redirectUri };
});
/** Callback de Microsoft Entra. Intercambia y cifra el refresh token. */
exports.correoMicrosoftCallback = functions
    .region(REGION)
    .https.onRequest(async (req, res) => {
    const show = (title, body, status = 200) => {
        res.status(status).set("Content-Type", "text/html; charset=utf-8").send(`<!doctype html><html><body style="font-family:Arial;padding:32px;color:#1e293b"><h2>${title}</h2><p>${body}</p><p>Puedes cerrar esta ventana y volver a la aplicación.</p></body></html>`);
    };
    try {
        const code = text(req.query?.code);
        const state = text(req.query?.state);
        const oauthError = text(req.query?.error);
        const adminConsent = normalizeText(req.query?.admin_consent) === "true";
        if (adminConsent) {
            return show("Aprobación administrativa completada", "Integra360 Correo fue autorizado para esta organización. " +
                "Ahora conecta el buzón desde Administración > Correo.");
        }
        if (oauthError) {
            return show("Autorización cancelada", "Microsoft no autorizó el acceso al buzón.", 400);
        }
        if (!code || !state) {
            return show("Enlace inválido", "Faltan parámetros de autorización.", 400);
        }
        const stateRef = db().collection("TBL_CORREO_OAUTH_STATES").doc(state);
        const stateDoc = await stateRef.get();
        if (!stateDoc.exists || text(stateDoc.get("provider")) !== "microsoft") {
            return show("Enlace vencido", "Inicia la conexión nuevamente desde Correo.", 400);
        }
        const expires = timestampValue(stateDoc.get("expiresAt"));
        if (!expires || expires.toMillis() < Date.now()) {
            await stateRef.delete();
            return show("Enlace vencido", "Inicia la conexión nuevamente desde Correo.", 400);
        }
        const config = microsoftOAuthConfig();
        const body = new URLSearchParams({
            code,
            client_id: config.clientId,
            client_secret: config.clientSecret,
            redirect_uri: config.redirectUri,
            grant_type: "authorization_code",
            scope: MICROSOFT_SCOPE,
        });
        const exchange = await fetch(microsoftOAuthEndpoint("token"), {
            method: "POST",
            headers: { "Content-Type": "application/x-www-form-urlencoded" },
            body: body.toString(),
        });
        if (!exchange.ok) {
            const detail = (await exchange.text()).slice(0, 500);
            throw new Error(`MICROSOFT_OAUTH_EXCHANGE_${exchange.status}:${detail}`);
        }
        const token = (await exchange.json());
        const accessToken = text(token.access_token);
        const refreshToken = text(token.refresh_token);
        if (!accessToken || !refreshToken) {
            throw new Error("MICROSOFT_OAUTH_REFRESH_TOKEN_MISSING");
        }
        const profile = await graphRequest(accessToken, "/me", {
            "$select": "mail,userPrincipalName,displayName",
        });
        const accountId = text(stateDoc.get("cuentaId"));
        const email = text(profile.mail || profile.userPrincipalName);
        const accountRef = db().collection("TBL_CORREO_CUENTAS").doc(accountId);
        const account = await accountRef.get();
        const expectedEmail = normalizeText(account.get("email"));
        const authorizedEmails = [profile.mail, profile.userPrincipalName]
            .map(normalizeText)
            .filter(Boolean);
        if (expectedEmail && !authorizedEmails.includes(expectedEmail)) {
            await stateRef.delete();
            await accountRef.set({
                estadoIntegracion: "cuenta_no_coincide",
                ultimoEstado: "error",
                ultimoError: "La cuenta autorizada no coincide con el correo indicado.",
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return show("Cuenta diferente", "Selecciona en Microsoft el mismo correo que indicaste en Integra360.", 400);
        }
        await db().collection("TBL_CORREO_CREDENCIALES").doc(accountId).set({
            provider: "microsoft",
            refreshTokenEncrypted: encrypt(refreshToken),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        await accountRef.set({
            email,
            nombre: account.get("nombrePersonalizado") === true
                ? text(account.get("nombre"))
                : text(profile.displayName) || email,
            proveedor: "microsoft",
            activa: true,
            estadoIntegracion: "conectado",
            ultimoEstado: "ok",
            microsoftRefreshTokenPresent: true,
            microsoftScopes: text(token.scope).split(/\s+/).filter(Boolean),
            requiereReconexionEnvio: false,
            conectadoAt: admin.firestore.FieldValue.serverTimestamp(),
            ultimoError: admin.firestore.FieldValue.delete(),
            ultimoErrorEnvio: admin.firestore.FieldValue.delete(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        await stateRef.delete();
        return show("Microsoft 365 conectado", "El buzón fue autorizado correctamente.");
    }
    catch (error) {
        console.error("[correo] Microsoft OAuth callback error", error);
        return show("No fue posible conectar Microsoft 365", "Revisa la configuración OAuth e inténtalo de nuevo.", 500);
    }
});
/** Procesamiento manual desde Flutter. */
exports.correoProcesar = functions
    .region(REGION)
    .runWith({ ...whatsapp_runtime_1.whatsappRuntime, timeoutSeconds: 300, memory: "512MB" })
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["operador"]);
    return processEmpresa(caller.empresaId, text(data?.cuentaId || data?.accountId));
});
/** Endpoint HTTP equivalente para automatización externa: POST /correo/procesar vía Hosting rewrite. */
exports.correoProcesarHttp = functions
    .region(REGION)
    .runWith(whatsapp_runtime_1.whatsappRuntime)
    .https.onRequest(async (req, res) => {
    if (req.method !== "POST")
        return res.status(405).json({ error: "method-not-allowed" });
    try {
        const authorization = text(req.headers?.authorization);
        const idToken = authorization.startsWith("Bearer ") ? authorization.substring(7) : "";
        if (!idToken)
            return res.status(401).json({ error: "unauthenticated" });
        const decoded = await admin.auth().verifyIdToken(idToken);
        const companyId = text(req.body?.empresaId);
        const userSnap = await fichaDelToken(decoded.uid, decoded);
        if (!companyId || !userSnap?.exists)
            return res.status(401).json({ error: "unauthenticated" });
        const user = userSnap.data() ?? {};
        const role = await resolveCorreoRole(userSnap.id, user, companyId);
        if (!userBelongsToEmpresa(user, companyId) || !role || !roleAllows(role, ["operador"])) {
            return res.status(403).json({ error: "permission-denied" });
        }
        const summary = await processEmpresa(companyId, text(req.body?.cuentaId));
        return res.status(200).json(summary);
    }
    catch (error) {
        console.error("[correo] correoProcesarHttp error", error);
        return res.status(500).json({ error: "internal" });
    }
});
/** Cron de respaldo. El lock evita que dos ejecuciones se solapen. */
exports.correoProcesarProgramado = functions
    .region(REGION)
    .runWith(whatsapp_runtime_1.whatsappRuntime)
    .pubsub.schedule("every 5 minutes")
    .timeZone("America/Bogota")
    .onRun(async () => {
    if (!(await acquireScheduleLock())) {
        console.log("[correo] ejecución omitida: lock activo");
        return null;
    }
    try {
        const accounts = await db().collection("TBL_CORREO_CUENTAS").where("activa", "==", true).get();
        const companies = [...new Set(accounts.docs.map((doc) => text(doc.get("empresaId"))).filter(Boolean))];
        for (const empresaId of companies) {
            try {
                const omissionSummary = await retirePendingCorreoAlerts(empresaId);
                console.log("[correo] avisos retirados", JSON.stringify({ empresaId, ...omissionSummary }));
                await processEmpresa(empresaId);
            }
            catch (error) {
                console.error(`[correo] cron empresa=${empresaId} error`, error);
            }
        }
    }
    finally {
        await releaseScheduleLock();
    }
    return null;
});
/**
 * Prueba una regla sin guardar ni enviar mensajes.
 *
 * Los filtros son de administración: definen qué entra al tablero y qué no, y
 * quien no los administra tampoco necesita probarlos. La pestaña Filtros ya
 * estaba oculta para el resto; esto cierra la puerta de atrás del callable.
 */
exports.correoProbarRegla = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["administrador"]);
    let rule = null;
    const ruleId = text(data?.reglaId);
    if (ruleId) {
        const ruleDoc = await db().collection("TBL_CORREO_REGLAS").doc(ruleId).get();
        if (!ruleDoc.exists || text(ruleDoc.get("empresaId")) !== caller.empresaId) {
            throw new functions.https.HttpsError("not-found", "Regla no encontrada.");
        }
        rule = ruleFromSnapshot(ruleDoc);
    }
    else if (data?.regla && typeof data.regla === "object") {
        const fake = { id: "prueba", data: () => data.regla };
        rule = ruleFromSnapshot(fake);
    }
    if (!rule)
        throw new functions.https.HttpsError("invalid-argument", "reglaId o regla requerido.");
    const outcome = ruleMatches(rule, {
        remitente: text(data?.remitente),
        asunto: text(data?.asunto),
        cuerpo: text(data?.cuerpo),
    });
    return { matches: outcome.matches, palabrasClave: outcome.palabrasClave, categoria: rule.categoria };
});
/** Verifica WhatsApp con una alerta de prueba controlada. */
exports.correoProbarWhatsApp = functions
    .region(REGION)
    .runWith(whatsapp_runtime_1.whatsappRuntime)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["administrador"]);
    const telefono = normalizePhone(data?.telefono);
    if (telefono.length < 8) {
        throw new functions.https.HttpsError("invalid-argument", "Número destino inválido.");
    }
    const provider = await (0, whatsapp_1.createWhatsAppProvider)(caller.empresaId, "correo");
    const verification = provider.checkRecipient
        ? await provider.checkRecipient(telefono)
        : null;
    if (verification && !verification.registered) {
        throw new functions.https.HttpsError("failed-precondition", "El número no está registrado en WhatsApp.");
    }
    const result = await provider.send({
        telefono,
        chatId: verification?.chatId,
        empresaId: caller.empresaId,
        prioridad: "prueba",
        mensaje: text(data?.mensaje) || "✅ Prueba de integración WhatsApp desde el módulo Correo.",
        metadata: {
            ...(0, whatsapp_1.adminControlledTestMetadata)(provider.name, caller.userId),
            type: "correo_test",
        },
    });
    return {
        ok: true,
        accepted: true,
        providerMessageId: result.providerMessageId || null,
        status: result.rawStatus,
        testTemplate: provider.name === "whatsapp_cloud" ? "hello_world" : null,
    };
});
/** Estado no sensible para la pantalla de configuración. */
/**
 * Rol de Correo del usuario que llama, resuelto por el servidor.
 *
 * La interfaz lo pedía leyendo Firestore bajo las reglas, y eso tenía dos
 * formas de fallar sin que el usuario tuviera nada mal: un documento
 * inexistente en TBL_CORREO_ROLES responde permission-denied (la regla mira
 * `resource.data` y `resource` es nulo), y cualquier diferencia entre cómo
 * lee la regla la pertenencia a la empresa y cómo la lee la app deja al
 * usuario sin módulo. Aquí manda `resolveCorreoRole`, que es exactamente lo
 * que el backend aplica en cada acción: si esto dice "administrador", las
 * acciones de administrador van a pasar.
 */
exports.correoMiRol = functions
    .region(REGION)
    .https.onCall(async (data, context) => {
    const empresaId = text(data?.empresaId);
    if (!empresaId || !context.auth) {
        throw new functions.https.HttpsError("unauthenticated", "Se requiere una sesión autenticada y empresaId.");
    }
    const userSnap = await fichaDelToken(context.auth.uid, context.auth.token);
    if (!userSnap) {
        throw new functions.https.HttpsError("unauthenticated", "Se requiere una sesión segura. Cierra sesión y vuelve a entrar.");
    }
    const user = userSnap.data() ?? {};
    if (!userBelongsToEmpresa(user, empresaId)) {
        return { rol: null, motivo: "no_pertenece" };
    }
    const rol = await resolveCorreoRole(userSnap.id, user, empresaId);
    return { rol, motivo: rol ? null : "sin_rol" };
});
exports.correoEstadoIntegracion = functions
    .region(REGION)
    .runWith(whatsapp_runtime_1.whatsappRuntime)
    .https.onCall(async (data, context) => {
    const caller = await requireCorreoAccess(data, context, ["visor"]);
    const gmail = gmailOAuthConfig(false);
    const microsoft = microsoftOAuthConfig(false);
    const whatsappState = await (0, whatsapp_1.getWhatsAppPublicState)(caller.empresaId, "correo");
    return {
        gmailOAuthConfigured: Boolean(gmail.clientId && gmail.clientSecret && gmail.redirectUri),
        gmailRedirectUri: gmail.redirectUri || null,
        microsoftOAuthConfigured: Boolean(microsoft.clientId &&
            microsoft.clientSecret &&
            microsoft.redirectUri),
        microsoftRedirectUri: microsoft.redirectUri || null,
        whatsappConfigured: whatsappState.configured,
        whatsappEnabled: whatsappState.enabled,
        whatsappModuleEnabled: whatsappState.moduleEnabled,
        whatsappProvider: whatsappState.provider,
        whatsappDefaultCountryCode: whatsappState.defaultCountryCode,
        whatsappConnected: whatsappState.connected,
        whatsappSessionStatus: whatsappState.sessionStatus,
        whatsappConfigSource: whatsappState.source,
    };
});
