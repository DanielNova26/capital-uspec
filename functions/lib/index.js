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
exports.dianBuzonEstado = exports.dianTokenCambiarEstado = exports.dianTokenAbrir = exports.dianTokenAccesos = exports.dianTokensListar = exports.gdRevisarRespuesta = exports.correoEnviarRespuesta = exports.correoGuardarBorradorGmail = exports.correoPrepararExpediente = exports.gdRegistrarRespuestaExterna = exports.gdTerminarExpediente = exports.gdCodificarExpedientesHistoricos = exports.gdAsignarExpediente = exports.correoCrearExpediente = exports.correoMiRol = exports.correoEstadoIntegracion = exports.correoProbarWhatsApp = exports.correoProbarRegla = exports.correoProcesarProgramado = exports.correoProcesarHttp = exports.correoProcesar = exports.correoMicrosoftCallback = exports.correoMicrosoftAuthorize = exports.correoGmailCallback = exports.correoGmailAuthorize = exports.icd11Search = exports.carnetPublico = exports.adminMonitorNotificaciones = exports.adminSincronizarMaestros = exports.adminLimpiezaModulo = exports.securityRegistrarUsuarioNuevo = exports.securityAdminAssignInitialPassword = exports.securityAdminClearLoginBlocks = exports.securityAdminResetTemporaryPassword = exports.securityAdminRevokeDisabledSessions = exports.securityAdminRevokeSessions = exports.securityAdminRequirePasswordChange = exports.securityAdminOverview = exports.authCerrarSesionInhabilitado = exports.authCompletarRecuperacion = exports.authPrepararRecuperacion = exports.authCambiarClave = exports.authIniciarSesion = exports.mantenimientoInventario = exports.mantenimientoOrden = exports.talentoCargarPersonal = exports.planeacionOperar = exports.biometricoDispositivo = exports.biometricoGestion = exports.marcacionesPrueba = void 0;
exports.tareasNumerarHistoricas = exports.tareasAsignarNumero = exports.tareasActualizarJefeAlAsignar = exports.tareasSincronizarJefes = exports.tareasReemplazarJefeInmediato = exports.interventoriaPlanesAvisos = exports.interventoriaPlanes = exports.interventoriaSincronizarMejoras = exports.interventoriaSolicitudesReasignacion = exports.interventoriaReasignarHallazgo = exports.interventoriaCorregirUbicacion = exports.interventoriaCambiarAprobador = exports.interventoriaEliminarActa = exports.interventoriaResolverEliminacion = exports.interventoriaSolicitarEliminacion = exports.thNotificarCitacionDescargos = exports.thNotificarPlazosDisciplinarios = exports.whatsappMetaConciliarAuditoria = exports.whatsappMetaWebhook = exports.whatsappProcesarCola = exports.whatsappAdminProbar = exports.whatsappAdminDirectorio = exports.whatsappAdminAsignarListado = exports.whatsappAdminNormalizarNumeros = exports.whatsappAdminGuardarListado = exports.ppTesoreriaCarteraWhatsApp = exports.whatsappAdminEnviarCartera = exports.whatsappAdminGuardarCartera = exports.whatsappAdminEnviarPlantillaRevision = exports.whatsappAdminSincronizarPlantillas = exports.whatsappAdminGuardar = exports.whatsappAdminEstado = exports.comprasNotificarVigenciasDocumentales = exports.comprasNotificarRecepcionCalidad = exports.comprasNotificarNuevoProveedorWhatsApp = exports.comprasConsolidarRequerimiento = exports.comprasLimpiarRechazadosVencidos = exports.facturacionWhatsAppDocumentoRechazado = exports.interventoriaWhatsAppNuevaActa = exports.ppWhatsAppBorradorTesoreria = exports.ppWhatsAppCargaPlanilla = exports.ppWhatsAppCambioFirma = exports.ppStampDirectPdf = exports.ppNotificaciones1600 = exports.ppNotificaciones1200 = exports.ppNotificaciones0800 = exports.dianBuzonProgramado = exports.dianBuzonDesconectar = exports.dianBuzonSincronizar = exports.dianBuzonConectar = void 0;
exports.ppTesoreriaResumenDiario = exports.ppTesoreriaOperar = exports.notifyTaskNews = exports.notifyTaskCompleted = exports.sendTestPushHttp = exports.registerDeviceToken = exports.sendTestPush = exports.citasNutricionRecordatorios0800 = exports.onTaskUpdated = exports.onTaskCreated = exports.retryPendingNotificationDeliveries = exports.onNotificationCreated = exports.comprasGenerarReporteAbastecimiento = exports.comprasReporteAbastecimiento1700 = exports.rutasEtaProximaParada = exports.rutasMovilidadMedirAhora = exports.rutasMovilidadTick = exports.rutasGenerarZip = exports.rutasGenerarInforme = exports.rutasResumenEvidencia = exports.visitasCoordinadoresAlCambiarGrupo = exports.visitasCoordinadoresAlCrear = exports.visitasNumerarHistoricas = exports.visitasAsignarNumero = exports.visitasBuscarLugar = exports.visitasSincronizarOffline = exports.visitasSubirFotoOffline = exports.visitasRevalidarOffline = exports.visitasPrepararOffline = exports.visitasEliminarPrueba = exports.visitasEliminarFormato = exports.visitasEliminar = exports.tareasRecurrentesGenerar = void 0;
// functions/src/index.ts
const functions = __importStar(require("firebase-functions/v1")); // compat v1
const security_policy_1 = require("./security_policy");
const security_admin_1 = require("./security_admin");
const crypto_1 = require("crypto");
const acceso_1 = require("./acceso");
const notification_catalog_1 = require("./notification_catalog");
// API aislada de pruebas de comunicación para ESP32.
var marcaciones_prueba_1 = require("./marcaciones_prueba");
Object.defineProperty(exports, "marcacionesPrueba", { enumerable: true, get: function () { return marcaciones_prueba_1.marcacionesPrueba; } });
var biometrico_1 = require("./biometrico");
Object.defineProperty(exports, "biometricoGestion", { enumerable: true, get: function () { return biometrico_1.biometricoGestion; } });
Object.defineProperty(exports, "biometricoDispositivo", { enumerable: true, get: function () { return biometrico_1.biometricoDispositivo; } });
var planeacion_1 = require("./planeacion");
Object.defineProperty(exports, "planeacionOperar", { enumerable: true, get: function () { return planeacion_1.planeacionOperar; } });
var talento_personal_import_1 = require("./talento_personal_import");
Object.defineProperty(exports, "talentoCargarPersonal", { enumerable: true, get: function () { return talento_personal_import_1.talentoCargarPersonal; } });
var mantenimiento_ordenes_1 = require("./mantenimiento_ordenes");
Object.defineProperty(exports, "mantenimientoOrden", { enumerable: true, get: function () { return mantenimiento_ordenes_1.mantenimientoOrden; } });
var mantenimiento_inventario_1 = require("./mantenimiento_inventario");
Object.defineProperty(exports, "mantenimientoInventario", { enumerable: true, get: function () { return mantenimiento_inventario_1.mantenimientoInventario; } });
// Autenticación privada de To-Do. La contraseña se valida exclusivamente en
// servidor y la aplicación recibe una sesión Firebase individual.
var auth_1 = require("./auth");
Object.defineProperty(exports, "authIniciarSesion", { enumerable: true, get: function () { return auth_1.authIniciarSesion; } });
Object.defineProperty(exports, "authCambiarClave", { enumerable: true, get: function () { return auth_1.authCambiarClave; } });
Object.defineProperty(exports, "authPrepararRecuperacion", { enumerable: true, get: function () { return auth_1.authPrepararRecuperacion; } });
Object.defineProperty(exports, "authCompletarRecuperacion", { enumerable: true, get: function () { return auth_1.authCompletarRecuperacion; } });
Object.defineProperty(exports, "authCerrarSesionInhabilitado", { enumerable: true, get: function () { return auth_1.authCerrarSesionInhabilitado; } });
// Centro de Seguridad — operaciones administrativas sin exponer secretos.
var security_admin_2 = require("./security_admin");
Object.defineProperty(exports, "securityAdminOverview", { enumerable: true, get: function () { return security_admin_2.securityAdminOverview; } });
Object.defineProperty(exports, "securityAdminRequirePasswordChange", { enumerable: true, get: function () { return security_admin_2.securityAdminRequirePasswordChange; } });
Object.defineProperty(exports, "securityAdminRevokeSessions", { enumerable: true, get: function () { return security_admin_2.securityAdminRevokeSessions; } });
Object.defineProperty(exports, "securityAdminRevokeDisabledSessions", { enumerable: true, get: function () { return security_admin_2.securityAdminRevokeDisabledSessions; } });
Object.defineProperty(exports, "securityAdminResetTemporaryPassword", { enumerable: true, get: function () { return security_admin_2.securityAdminResetTemporaryPassword; } });
Object.defineProperty(exports, "securityAdminClearLoginBlocks", { enumerable: true, get: function () { return security_admin_2.securityAdminClearLoginBlocks; } });
Object.defineProperty(exports, "securityAdminAssignInitialPassword", { enumerable: true, get: function () { return security_admin_2.securityAdminAssignInitialPassword; } });
Object.defineProperty(exports, "securityRegistrarUsuarioNuevo", { enumerable: true, get: function () { return security_admin_2.securityRegistrarUsuarioNuevo; } });
// Limpieza por módulo de Admin: datos de prueba, con vista previa.
var limpieza_1 = require("./limpieza");
Object.defineProperty(exports, "adminLimpiezaModulo", { enumerable: true, get: function () { return limpieza_1.adminLimpiezaModulo; } });
// Maestros por módulo de Admin: copiar lo que falta a otras empresas.
var maestros_1 = require("./maestros");
Object.defineProperty(exports, "adminSincronizarMaestros", { enumerable: true, get: function () { return maestros_1.adminSincronizarMaestros; } });
// Monitor de notificaciones de Admin: a quién llegan, por sede y con qué entrega.
var notificaciones_monitor_1 = require("./notificaciones_monitor");
Object.defineProperty(exports, "adminMonitorNotificaciones", { enumerable: true, get: function () { return notificaciones_monitor_1.adminMonitorNotificaciones; } });
// ICD-11 token broker + proxy (Fase B)
var carnet_1 = require("./carnet");
Object.defineProperty(exports, "carnetPublico", { enumerable: true, get: function () { return carnet_1.carnetPublico; } });
var icd11_1 = require("./icd11");
Object.defineProperty(exports, "icd11Search", { enumerable: true, get: function () { return icd11_1.icd11Search; } });
// Correo — OAuth individual Gmail, reglas multiempresa y alertas WhatsApp.
var correo_1 = require("./correo");
Object.defineProperty(exports, "correoGmailAuthorize", { enumerable: true, get: function () { return correo_1.correoGmailAuthorize; } });
Object.defineProperty(exports, "correoGmailCallback", { enumerable: true, get: function () { return correo_1.correoGmailCallback; } });
Object.defineProperty(exports, "correoMicrosoftAuthorize", { enumerable: true, get: function () { return correo_1.correoMicrosoftAuthorize; } });
Object.defineProperty(exports, "correoMicrosoftCallback", { enumerable: true, get: function () { return correo_1.correoMicrosoftCallback; } });
Object.defineProperty(exports, "correoProcesar", { enumerable: true, get: function () { return correo_1.correoProcesar; } });
Object.defineProperty(exports, "correoProcesarHttp", { enumerable: true, get: function () { return correo_1.correoProcesarHttp; } });
Object.defineProperty(exports, "correoProcesarProgramado", { enumerable: true, get: function () { return correo_1.correoProcesarProgramado; } });
Object.defineProperty(exports, "correoProbarRegla", { enumerable: true, get: function () { return correo_1.correoProbarRegla; } });
Object.defineProperty(exports, "correoProbarWhatsApp", { enumerable: true, get: function () { return correo_1.correoProbarWhatsApp; } });
Object.defineProperty(exports, "correoEstadoIntegracion", { enumerable: true, get: function () { return correo_1.correoEstadoIntegracion; } });
Object.defineProperty(exports, "correoMiRol", { enumerable: true, get: function () { return correo_1.correoMiRol; } });
Object.defineProperty(exports, "correoCrearExpediente", { enumerable: true, get: function () { return correo_1.correoCrearExpediente; } });
Object.defineProperty(exports, "gdAsignarExpediente", { enumerable: true, get: function () { return correo_1.gdAsignarExpediente; } });
Object.defineProperty(exports, "gdCodificarExpedientesHistoricos", { enumerable: true, get: function () { return correo_1.gdCodificarExpedientesHistoricos; } });
Object.defineProperty(exports, "gdTerminarExpediente", { enumerable: true, get: function () { return correo_1.gdTerminarExpediente; } });
Object.defineProperty(exports, "gdRegistrarRespuestaExterna", { enumerable: true, get: function () { return correo_1.gdRegistrarRespuestaExterna; } });
Object.defineProperty(exports, "correoPrepararExpediente", { enumerable: true, get: function () { return correo_1.correoPrepararExpediente; } });
Object.defineProperty(exports, "correoGuardarBorradorGmail", { enumerable: true, get: function () { return correo_1.correoGuardarBorradorGmail; } });
Object.defineProperty(exports, "correoEnviarRespuesta", { enumerable: true, get: function () { return correo_1.correoEnviarRespuesta; } });
Object.defineProperty(exports, "gdRevisarRespuesta", { enumerable: true, get: function () { return correo_1.gdRevisarRespuesta; } });
// Tokens DIAN — bóveda cifrada, acceso por empresa y auditoría.
var dian_tokens_1 = require("./dian_tokens");
Object.defineProperty(exports, "dianTokensListar", { enumerable: true, get: function () { return dian_tokens_1.dianTokensListar; } });
Object.defineProperty(exports, "dianTokenAccesos", { enumerable: true, get: function () { return dian_tokens_1.dianTokenAccesos; } });
Object.defineProperty(exports, "dianTokenAbrir", { enumerable: true, get: function () { return dian_tokens_1.dianTokenAbrir; } });
Object.defineProperty(exports, "dianTokenCambiarEstado", { enumerable: true, get: function () { return dian_tokens_1.dianTokenCambiarEstado; } });
// Tokens DIAN — buzón propio (Yahoo/IMAP). Solo baja los correos del
// remitente oficial de la DIAN o con el asunto oficial; ignora el resto.
var dian_mailbox_1 = require("./dian_mailbox");
Object.defineProperty(exports, "dianBuzonEstado", { enumerable: true, get: function () { return dian_mailbox_1.dianBuzonEstado; } });
Object.defineProperty(exports, "dianBuzonConectar", { enumerable: true, get: function () { return dian_mailbox_1.dianBuzonConectar; } });
Object.defineProperty(exports, "dianBuzonSincronizar", { enumerable: true, get: function () { return dian_mailbox_1.dianBuzonSincronizar; } });
Object.defineProperty(exports, "dianBuzonDesconectar", { enumerable: true, get: function () { return dian_mailbox_1.dianBuzonDesconectar; } });
Object.defineProperty(exports, "dianBuzonProgramado", { enumerable: true, get: function () { return dian_mailbox_1.dianBuzonProgramado; } });
// Planillas de Pago — notificaciones programadas (08:00, 12:00, 16:00 hora Colombia)
var pp_notifications_1 = require("./pp_notifications");
Object.defineProperty(exports, "ppNotificaciones0800", { enumerable: true, get: function () { return pp_notifications_1.ppNotificaciones0800; } });
Object.defineProperty(exports, "ppNotificaciones1200", { enumerable: true, get: function () { return pp_notifications_1.ppNotificaciones1200; } });
Object.defineProperty(exports, "ppNotificaciones1600", { enumerable: true, get: function () { return pp_notifications_1.ppNotificaciones1600; } });
var pp_stamp_pdf_1 = require("./pp_stamp_pdf");
Object.defineProperty(exports, "ppStampDirectPdf", { enumerable: true, get: function () { return pp_stamp_pdf_1.ppStampDirectPdf; } });
var workflow_whatsapp_notifications_1 = require("./workflow_whatsapp_notifications");
Object.defineProperty(exports, "ppWhatsAppCambioFirma", { enumerable: true, get: function () { return workflow_whatsapp_notifications_1.ppWhatsAppCambioFirma; } });
Object.defineProperty(exports, "ppWhatsAppCargaPlanilla", { enumerable: true, get: function () { return workflow_whatsapp_notifications_1.ppWhatsAppCargaPlanilla; } });
Object.defineProperty(exports, "ppWhatsAppBorradorTesoreria", { enumerable: true, get: function () { return workflow_whatsapp_notifications_1.ppWhatsAppBorradorTesoreria; } });
Object.defineProperty(exports, "interventoriaWhatsAppNuevaActa", { enumerable: true, get: function () { return workflow_whatsapp_notifications_1.interventoriaWhatsAppNuevaActa; } });
Object.defineProperty(exports, "facturacionWhatsAppDocumentoRechazado", { enumerable: true, get: function () { return workflow_whatsapp_notifications_1.facturacionWhatsAppDocumentoRechazado; } });
var compras_quality_cleanup_1 = require("./compras_quality_cleanup");
Object.defineProperty(exports, "comprasLimpiarRechazadosVencidos", { enumerable: true, get: function () { return compras_quality_cleanup_1.comprasLimpiarRechazadosVencidos; } });
var compras_requirements_1 = require("./compras_requirements");
Object.defineProperty(exports, "comprasConsolidarRequerimiento", { enumerable: true, get: function () { return compras_requirements_1.comprasConsolidarRequerimiento; } });
var compras_notifications_1 = require("./compras_notifications");
Object.defineProperty(exports, "comprasNotificarNuevoProveedorWhatsApp", { enumerable: true, get: function () { return compras_notifications_1.comprasNotificarNuevoProveedorWhatsApp; } });
Object.defineProperty(exports, "comprasNotificarRecepcionCalidad", { enumerable: true, get: function () { return compras_notifications_1.comprasNotificarRecepcionCalidad; } });
var compras_expiration_notifications_1 = require("./compras_expiration_notifications");
Object.defineProperty(exports, "comprasNotificarVigenciasDocumentales", { enumerable: true, get: function () { return compras_expiration_notifications_1.comprasNotificarVigenciasDocumentales; } });
var whatsapp_1 = require("./whatsapp");
Object.defineProperty(exports, "whatsappAdminEstado", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminEstado; } });
Object.defineProperty(exports, "whatsappAdminGuardar", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminGuardar; } });
Object.defineProperty(exports, "whatsappAdminSincronizarPlantillas", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminSincronizarPlantillas; } });
Object.defineProperty(exports, "whatsappAdminEnviarPlantillaRevision", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminEnviarPlantillaRevision; } });
Object.defineProperty(exports, "whatsappAdminGuardarCartera", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminGuardarCartera; } });
Object.defineProperty(exports, "whatsappAdminEnviarCartera", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminEnviarCartera; } });
Object.defineProperty(exports, "ppTesoreriaCarteraWhatsApp", { enumerable: true, get: function () { return whatsapp_1.ppTesoreriaCarteraWhatsApp; } });
Object.defineProperty(exports, "whatsappAdminGuardarListado", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminGuardarListado; } });
Object.defineProperty(exports, "whatsappAdminNormalizarNumeros", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminNormalizarNumeros; } });
Object.defineProperty(exports, "whatsappAdminAsignarListado", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminAsignarListado; } });
Object.defineProperty(exports, "whatsappAdminDirectorio", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminDirectorio; } });
Object.defineProperty(exports, "whatsappAdminProbar", { enumerable: true, get: function () { return whatsapp_1.whatsappAdminProbar; } });
Object.defineProperty(exports, "whatsappProcesarCola", { enumerable: true, get: function () { return whatsapp_1.whatsappProcesarCola; } });
var whatsapp_meta_webhook_1 = require("./whatsapp_meta_webhook");
Object.defineProperty(exports, "whatsappMetaWebhook", { enumerable: true, get: function () { return whatsapp_meta_webhook_1.whatsappMetaWebhook; } });
Object.defineProperty(exports, "whatsappMetaConciliarAuditoria", { enumerable: true, get: function () { return whatsapp_meta_webhook_1.whatsappMetaConciliarAuditoria; } });
// Talento Humano — alerta el día que vence la diligencia de descargos o el
// resultado del proceso disciplinario.
var disciplinary_deadline_notifications_1 = require("./disciplinary_deadline_notifications");
Object.defineProperty(exports, "thNotificarPlazosDisciplinarios", { enumerable: true, get: function () { return disciplinary_deadline_notifications_1.thNotificarPlazosDisciplinarios; } });
Object.defineProperty(exports, "thNotificarCitacionDescargos", { enumerable: true, get: function () { return disciplinary_deadline_notifications_1.thNotificarCitacionDescargos; } });
var interventoria_deletion_1 = require("./interventoria_deletion");
Object.defineProperty(exports, "interventoriaSolicitarEliminacion", { enumerable: true, get: function () { return interventoria_deletion_1.interventoriaSolicitarEliminacion; } });
Object.defineProperty(exports, "interventoriaResolverEliminacion", { enumerable: true, get: function () { return interventoria_deletion_1.interventoriaResolverEliminacion; } });
Object.defineProperty(exports, "interventoriaEliminarActa", { enumerable: true, get: function () { return interventoria_deletion_1.interventoriaEliminarActa; } });
var interventoria_aprobador_1 = require("./interventoria_aprobador");
Object.defineProperty(exports, "interventoriaCambiarAprobador", { enumerable: true, get: function () { return interventoria_aprobador_1.interventoriaCambiarAprobador; } });
Object.defineProperty(exports, "interventoriaCorregirUbicacion", { enumerable: true, get: function () { return interventoria_aprobador_1.interventoriaCorregirUbicacion; } });
Object.defineProperty(exports, "interventoriaReasignarHallazgo", { enumerable: true, get: function () { return interventoria_aprobador_1.interventoriaReasignarHallazgo; } });
var interventoria_reasignacion_1 = require("./interventoria_reasignacion");
Object.defineProperty(exports, "interventoriaSolicitudesReasignacion", { enumerable: true, get: function () { return interventoria_reasignacion_1.interventoriaSolicitudesReasignacion; } });
var interventoria_mejoras_1 = require("./interventoria_mejoras");
Object.defineProperty(exports, "interventoriaSincronizarMejoras", { enumerable: true, get: function () { return interventoria_mejoras_1.interventoriaSincronizarMejoras; } });
var interventoria_planes_1 = require("./interventoria_planes");
Object.defineProperty(exports, "interventoriaPlanes", { enumerable: true, get: function () { return interventoria_planes_1.interventoriaPlanes; } });
Object.defineProperty(exports, "interventoriaPlanesAvisos", { enumerable: true, get: function () { return interventoria_planes_1.interventoriaPlanesAvisos; } });
// Tareas — al cambiar el jefe inmediato de alguien, sus tareas activas pasan
// al jefe nuevo y a él se le avisa.
var jefe_inmediato_sync_1 = require("./jefe_inmediato_sync");
Object.defineProperty(exports, "tareasReemplazarJefeInmediato", { enumerable: true, get: function () { return jefe_inmediato_sync_1.tareasReemplazarJefeInmediato; } });
Object.defineProperty(exports, "tareasSincronizarJefes", { enumerable: true, get: function () { return jefe_inmediato_sync_1.tareasSincronizarJefes; } });
Object.defineProperty(exports, "tareasActualizarJefeAlAsignar", { enumerable: true, get: function () { return jefe_inmediato_sync_1.tareasActualizarJefeAlAsignar; } });
// Tareas — número interno consecutivo por empresa e incorporación de las
// tareas que ya existían (Admin › Migraciones).
var tareas_numero_1 = require("./tareas_numero");
Object.defineProperty(exports, "tareasAsignarNumero", { enumerable: true, get: function () { return tareas_numero_1.tareasAsignarNumero; } });
Object.defineProperty(exports, "tareasNumerarHistoricas", { enumerable: true, get: function () { return tareas_numero_1.tareasNumerarHistoricas; } });
// Tareas repetitivas — cada día crea las tareas de las plantillas que tocan.
var tareas_recurrentes_1 = require("./tareas_recurrentes");
Object.defineProperty(exports, "tareasRecurrentesGenerar", { enumerable: true, get: function () { return tareas_recurrentes_1.tareasRecurrentesGenerar; } });
var visitas_cleanup_1 = require("./visitas_cleanup");
Object.defineProperty(exports, "visitasEliminar", { enumerable: true, get: function () { return visitas_cleanup_1.visitasEliminar; } });
Object.defineProperty(exports, "visitasEliminarFormato", { enumerable: true, get: function () { return visitas_cleanup_1.visitasEliminarFormato; } });
Object.defineProperty(exports, "visitasEliminarPrueba", { enumerable: true, get: function () { return visitas_cleanup_1.visitasEliminarPrueba; } });
var visitas_offline_1 = require("./visitas_offline");
Object.defineProperty(exports, "visitasPrepararOffline", { enumerable: true, get: function () { return visitas_offline_1.visitasPrepararOffline; } });
Object.defineProperty(exports, "visitasRevalidarOffline", { enumerable: true, get: function () { return visitas_offline_1.visitasRevalidarOffline; } });
Object.defineProperty(exports, "visitasSubirFotoOffline", { enumerable: true, get: function () { return visitas_offline_1.visitasSubirFotoOffline; } });
Object.defineProperty(exports, "visitasSincronizarOffline", { enumerable: true, get: function () { return visitas_offline_1.visitasSincronizarOffline; } });
var visitas_lugares_1 = require("./visitas_lugares");
Object.defineProperty(exports, "visitasBuscarLugar", { enumerable: true, get: function () { return visitas_lugares_1.visitasBuscarLugar; } });
var visitas_numero_1 = require("./visitas_numero");
Object.defineProperty(exports, "visitasAsignarNumero", { enumerable: true, get: function () { return visitas_numero_1.visitasAsignarNumero; } });
Object.defineProperty(exports, "visitasNumerarHistoricas", { enumerable: true, get: function () { return visitas_numero_1.visitasNumerarHistoricas; } });
var visitas_coordinadores_1 = require("./visitas_coordinadores");
Object.defineProperty(exports, "visitasCoordinadoresAlCrear", { enumerable: true, get: function () { return visitas_coordinadores_1.visitasCoordinadoresAlCrear; } });
Object.defineProperty(exports, "visitasCoordinadoresAlCambiarGrupo", { enumerable: true, get: function () { return visitas_coordinadores_1.visitasCoordinadoresAlCambiarGrupo; } });
var rutas_1 = require("./rutas");
Object.defineProperty(exports, "rutasResumenEvidencia", { enumerable: true, get: function () { return rutas_1.rutasResumenEvidencia; } });
Object.defineProperty(exports, "rutasGenerarInforme", { enumerable: true, get: function () { return rutas_1.rutasGenerarInforme; } });
Object.defineProperty(exports, "rutasGenerarZip", { enumerable: true, get: function () { return rutas_1.rutasGenerarZip; } });
// Rutas — Estudio de Movilidad: mediciones automáticas de tiempos de
// desplazamiento con tráfico (cron + callable manual).
var rutas_movilidad_1 = require("./rutas_movilidad");
Object.defineProperty(exports, "rutasMovilidadTick", { enumerable: true, get: function () { return rutas_movilidad_1.rutasMovilidadTick; } });
Object.defineProperty(exports, "rutasMovilidadMedirAhora", { enumerable: true, get: function () { return rutas_movilidad_1.rutasMovilidadMedirAhora; } });
Object.defineProperty(exports, "rutasEtaProximaParada", { enumerable: true, get: function () { return rutas_movilidad_1.rutasEtaProximaParada; } });
// Compras — reporte diario de abastecimiento por grupo y período de consumo.
var compras_abastecimiento_reports_1 = require("./compras_abastecimiento_reports");
Object.defineProperty(exports, "comprasReporteAbastecimiento1700", { enumerable: true, get: function () { return compras_abastecimiento_reports_1.comprasReporteAbastecimiento1700; } });
Object.defineProperty(exports, "comprasGenerarReporteAbastecimiento", { enumerable: true, get: function () { return compras_abastecimiento_reports_1.comprasGenerarReporteAbastecimiento; } });
const admin = __importStar(require("firebase-admin"));
const notification_sound_policy_1 = require("./notification_sound_policy");
const interventoria_task_sync_1 = require("./interventoria_task_sync");
const jefe_inmediato_sync_2 = require("./jefe_inmediato_sync");
const tareas_avisos_1 = require("./tareas_avisos");
const tareas_numero_2 = require("./tareas_numero");
console.log("[BUILD] functions v2025-10-09-#fix-notif-subcollection-jsdoc");
admin.initializeApp();
const db = admin.firestore();
const fcm = admin.messaging();
const notificationDeliveryQueue = "TBL_NOTIFICATION_DELIVERY_QUEUE";
const maxPushDeliveryAttempts = 5;
// --------------------------- Helpers ---------------------------
function getAssignedId(d) {
    if (!d)
        return null;
    return (d.assignedTo ||
        d.asignado_uid ||
        d.asignadoUid ||
        d.asignado_a ||
        d.asignadoId ||
        d.asignado ||
        null);
}
function getBossId(d) {
    if (!d)
        return null;
    return d.jefe_uid || d.jefeId || d.jefe || null;
}
function getTaskTitle(d) {
    if (!d)
        return "Nueva tarea";
    d = (0, interventoria_task_sync_1.textoCanonicoTareaInterventoria)(d);
    return (d.title || d.titulo || "Nueva tarea").toString();
}
function getTaskDescription(d) {
    if (!d)
        return "";
    d = (0, interventoria_task_sync_1.textoCanonicoTareaInterventoria)(d);
    return (d.description || d.descripcion || "").toString();
}
async function resolveBossIdFor(assignedId, fromTask) {
    if ((0, tareas_avisos_1.esTareaDeHallazgo)(fromTask || undefined)) {
        return String(fromTask?.jefe_inmediato_uid ?? "").trim() || null;
    }
    const fromDoc = getBossId(fromTask || undefined);
    if (fromDoc)
        return String(fromDoc);
    const u = await db.collection("TBL_USUARIOS").doc(assignedId).get();
    const jid = u.exists ? (u.get("jefeId") || u.get("jefe_uid") || u.get("jefe")) : null;
    return jid ? String(jid) : null;
}
function taskNotificationDescription(data, detail) {
    const date = new Intl.DateTimeFormat("es-CO", {
        timeZone: "America/Bogota", day: "2-digit", month: "2-digit",
        year: "numeric", hour: "2-digit", minute: "2-digit", hour12: false,
    }).format(new Date());
    const responsible = (data?.asignado_nombre ||
        data?.assignedToName || getAssignedId(data) || "Sin asignar").toString();
    const eventType = (data?.lastEventType || "").toString();
    const emitter = (eventType === "solicitud_finalizacion"
        ? (data?.solicitud_finalizacion_by_nombre || responsible)
        : eventType === "finalizado"
            ? responsible
            : (data?.lastEventByName || data?.creador_nombre ||
                data?.creatorName || "Sistema")).toString();
    // "Tarea No. 2088" al principio (4 oct 2026, "mostrar número de tarea").
    return (0, tareas_avisos_1.conNumeroTarea)(data ?? undefined, `${getTaskTitle(data)} · ${detail} · Fecha: ${date} · Emisor: ${emitter} · Responsable: ${responsible}`);
}
function isTrue(v) {
    return v === true;
}
function hasPendingReassign(d) {
    if (!d)
        return false;
    const raw = (d.solicitud_reasignacion_estado ?? "")
        .toString()
        .trim()
        .toLowerCase();
    return isTrue(d.reasignado) || isTrue(d.reasignacion_pendiente) || raw === "pendiente";
}
function taskToDate(value) {
    if (!value)
        return null;
    if (value instanceof admin.firestore.Timestamp)
        return value.toDate();
    if (value instanceof Date)
        return value;
    if (typeof value === "number")
        return new Date(value);
    if (typeof value === "string") {
        const parsed = Date.parse(value);
        if (!Number.isNaN(parsed))
            return new Date(parsed);
    }
    return null;
}
function taskDaysLeft(due) {
    if (!due)
        return null;
    const now = new Date();
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const end = new Date(due.getFullYear(), due.getMonth(), due.getDate(), 23, 59, 59);
    const diffMs = end.getTime() - today.getTime();
    return Math.floor(diffMs / (1000 * 60 * 60 * 24));
}
function resolveTaskStatus(d) {
    const raw = (d?.estado ?? d?.status ?? "")
        .toString()
        .trim()
        .toLowerCase();
    const approved = isTrue(d?.approved);
    const finishRequest = (d?.solicitud_finalizacion_estado ?? "")
        .toString()
        .trim()
        .toLowerCase();
    if (approved || raw === "finalizado" || raw === "finalizada")
        return "finalizado";
    if (raw === "por_aprobar" || raw === "pendiente_aprobacion" || finishRequest === "pendiente") {
        return "por_aprobar";
    }
    if (raw === "devuelta")
        return "devuelta";
    if (hasPendingReassign(d) || raw === "reasignado")
        return "reasignado";
    const due = taskToDate(d?.fecha_limite ?? d?.dueDate);
    const days = taskDaysLeft(due);
    if (raw === "retrasado" || raw === "retrasada" || (days !== null && days < 0))
        return "retrasada";
    return "en_progreso";
}
function statusLabel(status) {
    switch (status) {
        case "en_progreso":
            return "en progreso";
        case "por_aprobar":
            return "pendiente de aprobación";
        case "reasignado":
            return "reasignada";
        case "finalizado":
            return "finalizada";
        case "devuelta":
            return "devuelta";
        case "retrasada":
            return "retrasada";
        default:
            return status;
    }
}
function normalizeTaskModule(value) {
    const raw = (value ?? "")
        .toString()
        .trim()
        .toLowerCase()
        .replace(/[^a-z0-9_]/g, "");
    const aliases = {
        comprasdashboard: "compras",
        compras_bodega: "compras",
        interventoriadashboard: "interventoria",
        facturaciondashboard: "facturacion",
        correodashboard: "correo",
        gestiondocumentaldashboard: "gestion_documental",
        talentohumanodashboard: "talento_humano",
        mantenimientodashboard: "mantenimiento",
        vehiculosdashboard: "vehiculos",
    };
    return aliases[raw] ?? (raw || "tareas");
}
function taskNotificationContext(data) {
    const source = data && typeof data.source === "object"
        ? data.source
        : {};
    const empresaId = (data?.empresaId ?? "").toString().trim();
    const module = normalizeTaskModule(source.moduleId ??
        data?.sourceModule ??
        data?.destinoModulo ??
        data?.module ??
        data?.origen);
    const sourceType = (source.type ?? data?.sourceType ?? data?.origen ?? "manual").toString().trim();
    const sourceEntityId = (source.entityId ??
        data?.sourceEntityId ??
        data?.hallazgoId ??
        data?.facObservacionId ??
        "").toString().trim();
    const taskNumero = (0, tareas_numero_2.numeroDeTarea)(data ?? undefined);
    return {
        ...(empresaId ? { empresaId } : {}),
        module,
        sourceType: sourceType || "manual",
        ...(sourceEntityId ? { sourceEntityId } : {}),
        // La bandeja lo muestra en rojo ("Tarea No. 2088").
        ...(taskNumero !== null ? { taskNumero } : {}),
    };
}
/**
 * Guarda una notificación dentro de Firestore en:
 * TBL_NOTIFICACIONES/{userId}/notifications (subcollection)
 *
 * @param {string} userId - Id del usuario destinatario (docId/cedula/uid según tu app).
 * @param {Record<string, unknown>} payload - Contenido de la notificación (title, description, taskId, type, etc).
 * @param {string} idempotencyKey - Clave estable opcional para evitar duplicados del mismo evento.
 */
async function saveInAppNotification(userId, payload, idempotencyKey) {
    const parentRef = db.collection("TBL_NOTIFICACIONES").doc(userId);
    // (opcional) asegurar doc padre
    await parentRef.set({ updatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
    // subcollection (esto coincide con tu Flutter)
    const subRef = parentRef.collection("notifications");
    let finalPayload = { ...payload };
    const taskId = (payload.taskId ?? "").toString().trim();
    const rawEmpresaId = (payload.empresaId ?? "").toString().trim();
    if (!rawEmpresaId && taskId) {
        try {
            const taskSnap = await db.collection("TBL_TAREAS").doc(taskId).get();
            const taskEmpresaId = (taskSnap.get("empresaId") ?? "").toString().trim();
            if (taskEmpresaId) {
                finalPayload = { ...finalPayload, empresaId: taskEmpresaId };
            }
        }
        catch (error) {
            console.error("[saveInAppNotification] empresaId enrich error:", error);
        }
    }
    const notificationRef = idempotencyKey
        ? subRef.doc((0, crypto_1.createHash)("sha256")
            .update(`${userId}:${idempotencyKey}`)
            .digest("hex"))
        : subRef.doc();
    await notificationRef.set({
        ...finalPayload,
        id: notificationRef.id,
        ...(idempotencyKey ? { idempotencyKey } : {}),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        read: false,
    });
}
async function getTokensFor(userId) {
    const tokensDe = (doc) => {
        const raw = doc.get("fcmTokens") ?? doc.get("fcmToken");
        if (Array.isArray(raw))
            return raw.filter(Boolean).map(String);
        if (typeof raw === "string" && raw)
            return [raw];
        return [];
    };
    // Se busca por docId, luego por cédula y luego por uid, hasta dar con
    // tokens. Un inhabilitado no entra a la app: no se le manda nada al
    // teléfono (seguiría mostrando información de la empresa).
    const direct = await db.collection("TBL_USUARIOS").doc(userId).get();
    const candidatos = [
        async () => direct.exists ? direct : null,
        async () => {
            const q = await db.collection("TBL_USUARIOS").where("cedula", "==", userId).limit(1).get();
            return q.empty ? null : q.docs[0];
        },
        async () => {
            const q = await db.collection("TBL_USUARIOS").where("uid", "==", userId).limit(1).get();
            return q.empty ? null : q.docs[0];
        },
    ];
    for (const buscar of candidatos) {
        const doc = await buscar();
        if (!doc)
            continue;
        if ((0, acceso_1.motivoAccesoBloqueado)(doc.data() || {}) !== null)
            return [];
        const tokens = tokensDe(doc);
        if (tokens.length)
            return tokens;
    }
    return [];
}
async function sendPushTo(tokens, notif, data, silenciosa = false) {
    if (!tokens.length) {
        return { success: 0, failure: 0, retryTokens: [] };
    }
    // Con sonido o en silencio según la notificación (25 sep 2026): ver
    // notification_sound_policy.ts.
    const msg = (0, notification_sound_policy_1.construirMensajePush)(tokens, notif, data, silenciosa);
    const resp = await fcm.sendEachForMulticast(msg);
    // sendEachForMulticast NO lanza aunque fallen todos los tokens: informa el
    // resultado uno por uno. Sin este log la funcion termina en 'ok' con cero
    // entregas y no queda rastro de por que. Fue justo lo que impidio
    // diagnosticar por que en iPhone no llegaba nada.
    //
    // Se registran codigos y conteos, nunca los tokens: identifican al
    // dispositivo de una persona.
    //
    // Codigos que importan:
    //   messaging/third-party-auth-error ......... falta la clave APNs en Firebase
    //   messaging/registration-token-not-registered  token muerto o de sandbox
    //                                               usado contra APNs de produccion
    if (resp.failureCount > 0) {
        const porCodigo = {};
        resp.responses.forEach((r) => {
            if (r.success)
                return;
            const code = r.error?.code || "desconocido";
            porCodigo[code] = (porCodigo[code] ?? 0) + 1;
        });
        functions.logger.warn("push con entregas fallidas", {
            enviados: tokens.length,
            entregados: resp.successCount,
            fallidos: resp.failureCount,
            porCodigo,
        });
    }
    // limpiar tokens inválidos
    const invalid = [];
    const retryTokens = [];
    resp.responses.forEach((r, i) => {
        if (!r.success) {
            const code = r.error?.code || "";
            if (code === "messaging/invalid-registration-token" || code === "messaging/registration-token-not-registered") {
                invalid.push(tokens[i]);
            }
            else {
                retryTokens.push(tokens[i]);
            }
        }
    });
    if (invalid.length) {
        const owners = await db.collection("TBL_USUARIOS").where("fcmTokens", "array-contains-any", invalid).get();
        await Promise.all(owners.docs.map((doc) => doc.ref.update({ fcmTokens: admin.firestore.FieldValue.arrayRemove(...invalid) }).catch(() => null)));
    }
    return {
        success: resp.successCount,
        failure: resp.failureCount,
        retryTokens,
    };
}
function retryDelayMinutes(attempt) {
    const schedule = [5, 15, 60, 240, 1440];
    return schedule[Math.min(Math.max(attempt - 1, 0), schedule.length - 1)];
}
async function updatePushDeliveryState(queueRef, queueData, fields) {
    const state = (fields.state ?? "pending").toString();
    const attemptCount = Number(fields.attemptCount ?? queueData.attemptCount ?? 0);
    const notificationRef = db.doc(queueData.notificationPath);
    await Promise.all([
        queueRef.set({
            ...fields,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true }),
        notificationRef.set({
            pushDelivery: {
                state,
                attemptCount,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                ...(fields.lastError ? { lastError: fields.lastError } : {}),
                ...(fields.deliveredAt ? { deliveredAt: fields.deliveredAt } : {}),
            },
        }, { merge: true }),
    ]);
}
async function enqueuePushDelivery(notificationRef, userId, notifId, title, body, data) {
    const queueRef = db.collection(notificationDeliveryQueue).doc(`${userId}__${notifId}`);
    await db.runTransaction(async (transaction) => {
        const existing = await transaction.get(queueRef);
        const currentState = existing.exists ? (existing.get("state") ?? "").toString() : "";
        if (currentState === "delivered" || currentState === "in_app_only")
            return;
        transaction.set(queueRef, {
            userId,
            notificationPath: notificationRef.path,
            title,
            body,
            data,
            state: "pending",
            attemptCount: existing.exists ? Number(existing.get("attemptCount") ?? 0) : 0,
            nextAttemptAt: admin.firestore.Timestamp.now(),
            createdAt: existing.exists ? existing.get("createdAt") : admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    });
    return queueRef;
}
async function processPushQueueItem(queueRef) {
    const claimed = await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(queueRef);
        if (!snapshot.exists)
            return null;
        const current = snapshot.data();
        if ((current.state ?? "pending") !== "pending")
            return null;
        const now = admin.firestore.Timestamp.now();
        if (current.nextAttemptAt && current.nextAttemptAt.toMillis() > now.toMillis()) {
            return null;
        }
        const attemptCount = Number(current.attemptCount ?? 0) + 1;
        transaction.set(queueRef, {
            attemptCount,
            nextAttemptAt: admin.firestore.Timestamp.fromMillis(now.toMillis() + 10 * 60 * 1000),
            lastAttemptAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { ...current, attemptCount };
    });
    if (!claimed)
        return;
    try {
        const tokens = claimed.retryTokens?.length ? claimed.retryTokens : await getTokensFor(claimed.userId);
        if (!tokens.length) {
            await updatePushDeliveryState(queueRef, claimed, {
                state: "in_app_only",
                attemptCount: claimed.attemptCount ?? 0,
                lastError: "El usuario no tiene un dispositivo registrado; la notificación permanece en la app.",
                deliveredAt: admin.firestore.FieldValue.serverTimestamp(),
                retryTokens: admin.firestore.FieldValue.delete(),
            });
            return;
        }
        const result = await sendPushTo(tokens, { title: claimed.title, body: claimed.body || claimed.title }, claimed.data, (0, notification_sound_policy_1.esSilenciosa)(claimed.data?.silenciosa));
        if (result.retryTokens.length === 0) {
            await updatePushDeliveryState(queueRef, claimed, {
                state: "delivered",
                attemptCount: claimed.attemptCount ?? 0,
                successCount: result.success,
                failureCount: result.failure,
                deliveredAt: admin.firestore.FieldValue.serverTimestamp(),
                retryTokens: admin.firestore.FieldValue.delete(),
                lastError: admin.firestore.FieldValue.delete(),
            });
            return;
        }
        const attempt = Number(claimed.attemptCount ?? 1);
        const exhausted = attempt >= maxPushDeliveryAttempts;
        await updatePushDeliveryState(queueRef, claimed, {
            state: exhausted ? "failed" : "pending",
            attemptCount: attempt,
            retryTokens: result.retryTokens,
            lastError: exhausted
                ? `No fue posible entregar el push después de ${attempt} intentos.`
                : `Entrega temporalmente fallida; quedan ${result.retryTokens.length} dispositivo(s) por reintentar.`,
            nextAttemptAt: exhausted
                ? admin.firestore.FieldValue.delete()
                : admin.firestore.Timestamp.fromMillis(Date.now() + retryDelayMinutes(attempt) * 60 * 1000),
        });
    }
    catch (error) {
        const attempt = Number(claimed.attemptCount ?? 1);
        const exhausted = attempt >= maxPushDeliveryAttempts;
        await updatePushDeliveryState(queueRef, claimed, {
            state: exhausted ? "failed" : "pending",
            attemptCount: attempt,
            lastError: error instanceof Error ? error.message : String(error),
            nextAttemptAt: exhausted
                ? admin.firestore.FieldValue.delete()
                : admin.firestore.Timestamp.fromMillis(Date.now() + retryDelayMinutes(attempt) * 60 * 1000),
        });
    }
}
// DATA-ONLY (silencioso)
async function sendDataOnlyTo(tokens, data) {
    if (!tokens.length)
        return { success: 0, failure: 0 };
    const msg = { tokens, data, android: { priority: "high" } };
    const resp = await fcm.sendEachForMulticast(msg);
    return { success: resp.successCount, failure: resp.failureCount };
}
// --------------------------- Triggers ---------------------------
/**
 * Documento de la persona por id, cédula o uid (igual que `getTokensFor`).
 * @param {string} userId Id del destinatario de la notificación.
 * @return {Promise<admin.firestore.DocumentData | null>} Sus datos, o null.
 */
async function datosDeUsuario(userId) {
    const direct = await db.collection("TBL_USUARIOS").doc(userId).get();
    if (direct.exists)
        return direct.data() ?? null;
    for (const campo of ["cedula", "uid"]) {
        const q = await db.collection("TBL_USUARIOS").where(campo, "==", userId).limit(1).get();
        if (!q.empty)
            return q.docs[0].data();
    }
    return null;
}
/**
 * Filtro central de destinatarios: una persona inhabilitada, o inhabilitada
 * en la empresa del aviso, no recibe nada, sin importar qué módulo lo creó.
 * Si no se encuentra su ficha no se le niega (no se rompe un aviso válido).
 * @param {admin.firestore.DocumentData | null} usuario Ficha de la persona.
 * @param {string} empresaId Empresa del aviso ("" si no tiene).
 * @return {boolean} true si puede recibir el aviso.
 */
function destinatarioHabilitado(usuario, empresaId) {
    if (!usuario)
        return true;
    if ((0, acceso_1.motivoAccesoBloqueado)(usuario) !== null)
        return false;
    if (empresaId && (0, acceso_1.empresasDe)(usuario).includes(empresaId) &&
        !(0, acceso_1.empresasSeleccionables)(usuario).includes(empresaId))
        return false;
    return true;
}
exports.onNotificationCreated = functions
    .region("us-central1")
    .runWith({ failurePolicy: true })
    .firestore.document("TBL_NOTIFICACIONES/{userId}/notifications/{notifId}")
    .onCreate(async (snap, ctx) => {
    const data = snap.data() ?? {};
    const userId = ctx.params.userId;
    const isRead = (data.read ?? false);
    if (isRead)
        return;
    const title = (data.title || "Notificación").toString();
    const body = (0, tareas_avisos_1.cuerpoPushConNumero)(data.taskNumero, (data.description || data.body || "").toString());
    const taskId = data.taskId ? String(data.taskId) : "";
    const type = data.type ? String(data.type) : "";
    const empresaId = data.empresaId ? String(data.empresaId) : "";
    const module = data.module ? String(data.module) : "";
    const sourceEntityId = data.sourceEntityId ? String(data.sourceEntityId) : "";
    const notifId = ctx.params.notifId;
    const silenciosa = (0, notification_sound_policy_1.esSilenciosa)(data.silenciosa);
    // Filtro central de destinatarios habilitados.
    const usuario = await datosDeUsuario(userId);
    if (!destinatarioHabilitado(usuario, empresaId)) {
        await snap.ref.set({
            pushDelivery: {
                state: "omitido_inhabilitado",
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            },
        }, { merge: true });
        return;
    }
    // Maestro de la empresa + preferencias de la persona.
    const [maestro, mias] = await Promise.all([
        empresaId ?
            db.collection("TBL_NOTIFICACIONES_CONFIG").doc(empresaId).get() : null,
        db.collection("TBL_NOTIFICACIONES_PREFERENCIAS").doc(userId).get(),
    ]);
    const plan = (0, notification_catalog_1.planDeEntrega)(type, maestro?.exists ? maestro.data() : null, mias.exists ? mias.data() : null);
    const sinSonido = silenciosa || !plan.sonido;
    if (!plan.push) {
        // Solo campana (o nada, si también está apagada).
        if (plan.app) {
            await snap.ref.set({
                pushDelivery: {
                    state: "in_app_only",
                    lastError: "El push de este tipo está apagado.",
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                },
            }, { merge: true });
        }
        else {
            await snap.ref.delete();
        }
        return;
    }
    if (!plan.app) {
        // Sin campana: se manda el push una vez y no queda registro.
        const tokens = await getTokensFor(userId);
        if (tokens.length) {
            await sendPushTo(tokens, { title, body: body || title }, {
                taskId, type, empresaId, module, sourceEntityId, notifId,
            }, sinSonido);
        }
        await snap.ref.delete();
        return;
    }
    const queueRef = await enqueuePushDelivery(snap.ref, userId, notifId, title, body || title, {
        taskId, type, empresaId, module, sourceEntityId, notifId,
        ...(sinSonido ? { silenciosa: "1" } : {}),
    });
    await processPushQueueItem(queueRef);
});
exports.retryPendingNotificationDeliveries = functions
    .region("us-central1")
    .pubsub.schedule("every 5 minutes")
    .timeZone("America/Bogota")
    .onRun(async () => {
    const due = await db
        .collection(notificationDeliveryQueue)
        .where("state", "==", "pending")
        .where("nextAttemptAt", "<=", admin.firestore.Timestamp.now())
        .limit(100)
        .get();
    await Promise.all(due.docs.map((doc) => processPushQueueItem(doc.ref)));
    console.log("[retryPendingNotificationDeliveries] processed:", due.size);
});
exports.onTaskCreated = functions
    .region("us-central1")
    .firestore.document("TBL_TAREAS/{taskId}")
    .onCreate(async (snap, ctx) => {
    let data = snap.data() ?? {};
    const taskId = ctx.params.taskId;
    const assignedId = getAssignedId(data);
    console.log("[onTaskCreated] taskId:", taskId, "assignedId:", assignedId);
    if (!assignedId)
        return;
    await (0, jefe_inmediato_sync_2.sincronizarJefeActualTarea)(snap.ref);
    const vigente = (await snap.ref.get()).data();
    if (!vigente || getAssignedId(vigente) !== assignedId)
        return;
    data = vigente;
    // Tareas creadas en lote (asignación de un acta, reparación del rezago):
    // el módulo manda UN aviso por persona con el resumen, no uno por tarea.
    if (data.notificarCreacion === false) {
        console.log("[onTaskCreated] aviso agrupado por el módulo:", taskId);
        return;
    }
    // El aviso de la tarea nueva lleva su número ("Tarea No. 2088"), que
    // asigna `tareasAsignarNumero` al mismo tiempo que corre este trigger.
    try {
        const numero = await (0, tareas_avisos_1.esperarNumeroTarea)(async () => (await snap.ref.get()).data());
        if (numero !== null)
            data = { ...data, numero };
    }
    catch (e) {
        console.warn("[onTaskCreated] sin número de tarea:", e);
    }
    const title = getTaskTitle(data);
    const description = taskNotificationDescription(data, getTaskDescription(data) || "Nueva tarea asignada");
    const notificationContext = taskNotificationContext(data);
    const isFacturacionRequirement = (data.origen ?? "").toString() === "facturacion_observacion";
    // Notif al asignado (in-app + push normal)
    try {
        await saveInAppNotification(assignedId, {
            title,
            description,
            taskId,
            type: isFacturacionRequirement
                ? "fac_documento_requerido"
                : "task_assigned",
            ...notificationContext,
        }, `${ctx.eventId}:${assignedId}:assigned`);
    }
    catch (e) {
        console.error("[onTaskCreated] saveInAppNotification error:", e);
    }
    // Solo el responsable y su jefe inmediato reciben la asignación. Al jefe
    // (quien aprueba) le llega en silencio: todavía no tiene nada que hacer.
    const bossId = await resolveBossIdFor(assignedId, data);
    const supervisores = (0, tareas_avisos_1.esTareaDeHallazgo)(data)
        ? (0, tareas_avisos_1.destinatariosSeguimiento)(data, assignedId)
        : bossId && bossId !== assignedId ? [bossId] : [];
    for (const supervisor of supervisores) {
        try {
            await saveInAppNotification(supervisor, {
                title: "Nueva tarea asignada",
                description,
                taskId,
                type: "task_assigned_report",
                silenciosa: (0, notification_sound_policy_1.avisoAlJefeEsSilencioso)("task_assigned_report"),
                ...notificationContext,
            }, `${ctx.eventId}:${supervisor}:assigned_report`);
        }
        catch (e) {
            console.error("[onTaskCreated] supervisor save notif error:", e);
        }
    }
});
exports.onTaskUpdated = functions
    .region("us-central1")
    .firestore.document("TBL_TAREAS/{taskId}")
    .onUpdate(async (change, ctx) => {
    const before = change.before.data();
    let after = change.after.data();
    // El cierre masivo del Admin ya deja auditoría y marca como leídas las
    // notificaciones del módulo. No generar avisos nuevos por ese mismo cierre.
    const isAdminModuleCloseout = (after?.lastEventType ?? "").toString() === "admin_module_closeout" &&
        (before?.lastEventType ?? "").toString() !== "admin_module_closeout";
    if (isAdminModuleCloseout)
        return;
    const prevAssigned = getAssignedId(before || null);
    const newAssigned = getAssignedId(after || null);
    if (newAssigned && newAssigned !== prevAssigned) {
        await (0, jefe_inmediato_sync_2.sincronizarJefeActualTarea)(change.after.ref);
        const vigente = (await change.after.ref.get()).data();
        if (!vigente || getAssignedId(vigente) !== newAssigned)
            return;
        for (const key of ["jefe_inmediato_uid", "jefe_inmediato_nombre", "jefe_uid", "jefe_nombre", "bossId",
            "aprobador_uid", "aprobador_nombre", "approverId", "approverName"]) {
            if (Object.prototype.hasOwnProperty.call(vigente, key))
                after = { ...after, [key]: vigente[key] };
        }
    }
    const taskId = ctx.params.taskId;
    const title = getTaskTitle(after || null);
    const description = taskNotificationDescription(after || null, getTaskDescription(after || null) || "Tarea asignada");
    const statusBefore = resolveTaskStatus(before || null);
    const statusAfter = resolveTaskStatus(after || null);
    const statusChanged = statusBefore !== statusAfter &&
        !(after?.solicitud_reasignacion_tipo === "no_corresponde" && prevAssigned === newAssigned &&
            before?.solicitud_reasignacion_estado !== after?.solicitud_reasignacion_estado);
    const notificationContext = taskNotificationContext(after || null);
    console.log("[onTaskUpdated] taskId:", taskId, "prev:", prevAssigned, "new:", newAssigned);
    // Conjunto de usuarios ya notificados en este update para evitar duplicados.
    const notifiedIds = new Set();
    const assigneeChanged = !!(newAssigned && newAssigned !== prevAssigned);
    // Interventoría: el hallazgo muestra al responsable en Subsanaciones y
    // debe seguir a la tarea, la reasigne quien la reasigne.
    const syncHallazgo = (0, interventoria_task_sync_1.syncHallazgoDesdeTarea)(before, after);
    if (syncHallazgo) {
        try {
            const update = {
                ...syncHallazgo.update,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            };
            if (!syncHallazgo.update.cargoResponsable) {
                const u = await db.collection("TBL_USUARIOS").doc(newAssigned).get();
                const empresaId = (after?.empresaId ?? "").toString();
                const detalle = u.get(`empresasDetalle.${empresaId}`) || {};
                const cargo = (detalle.cargo || u.get("cargo") || "").toString().trim();
                if (cargo)
                    update.cargoResponsable = cargo;
            }
            const hallazgo = db.collection("TBL_INTERVENTORIA_HALLAZGOS").doc(syncHallazgo.hallazgoId);
            await db.runTransaction(async (tx) => {
                const [tareaActual, hallazgoActual] = await tx.getAll(change.after.ref, hallazgo);
                if (getAssignedId(tareaActual.data()) === newAssigned &&
                    hallazgoActual.get("empresaId") === after?.empresaId &&
                    hallazgoActual.get("tareaId") === taskId)
                    tx.update(hallazgo, update);
            });
        }
        catch (e) {
            console.warn("[onTaskUpdated] no se sincronizó el hallazgo:", e);
        }
    }
    if (assigneeChanged) {
        // Notif al nuevo asignado
        try {
            await saveInAppNotification(newAssigned, {
                title,
                description,
                taskId,
                type: prevAssigned ? "task_reassigned" : "task_assigned",
                ...notificationContext,
            }, `${ctx.eventId}:${newAssigned}:reassigned`);
            notifiedIds.add(newAssigned);
        }
        catch (e) {
            console.error("[onTaskUpdated] saveInAppNotification error:", e);
        }
        // Aviso al jefe del nuevo asignado
        const bossId2 = await resolveBossIdFor(newAssigned, after || undefined);
        const supervisores = (0, tareas_avisos_1.esTareaDeHallazgo)(after)
            ? (0, tareas_avisos_1.destinatariosSeguimiento)(after, newAssigned || "")
            : bossId2 && bossId2 !== newAssigned ? [bossId2] : [];
        for (const supervisor of supervisores) {
            try {
                await saveInAppNotification(supervisor, {
                    title: prevAssigned ? "Tarea reasignada" : "Nueva tarea asignada",
                    description,
                    taskId,
                    type: "task_reassigned_report",
                    silenciosa: (0, notification_sound_policy_1.avisoAlJefeEsSilencioso)("task_reassigned_report"),
                    ...notificationContext,
                }, `${ctx.eventId}:${supervisor}:reassigned_report`);
                notifiedIds.add(supervisor);
            }
            catch (e) {
                console.error("[onTaskUpdated] boss save notif error:", e);
            }
        }
    }
    if (statusChanged) {
        const label = statusLabel(statusAfter);
        const isPorAprobar = statusAfter === "por_aprobar";
        const notifTitle = isPorAprobar
            ? "Solicitud de finalización"
            : `Estado de tarea: ${label}`;
        const notifBody = taskNotificationDescription(after || null, isPorAprobar ? "pendiente de aprobación" : label);
        const notifType = isPorAprobar ? "solicitud_finalizacion" : `task_status_${statusAfter}`;
        const bossId = newAssigned
            ? await resolveBossIdFor(newAssigned, after || null)
            : null;
        // Solo notificar a quienes NO recibieron ya la notificación de cambio de asignado
        // Para solicitud_finalizacion: no notificar al propio solicitante (asignado)
        const solicitanteUid = isPorAprobar
            ? (after?.solicitud_finalizacion_by_uid ?? "").toString().trim()
            : "";
        const recipients = new Set();
        if (isPorAprobar) {
            // La solicitud de finalización va a quien la aprueba y a quien
            // asignó la tarea (4 oct 2026: "Finalizar tarea: enviar notificación
            // al usuario que la asignó"). Antes solo al jefe del responsable, que
            // tras una reasignación podía ser el propio responsable.
            for (const uid of (0, tareas_avisos_1.destinatariosSeguimiento)(after, solicitanteUid || newAssigned || "")) {
                if (!notifiedIds.has(uid))
                    recipients.add(uid);
            }
        }
        else {
            if (newAssigned && !notifiedIds.has(newAssigned))
                recipients.add(newAssigned);
            if ((0, tareas_avisos_1.esTareaDeHallazgo)(after)) {
                for (const uid of (0, tareas_avisos_1.destinatariosSeguimiento)(after, newAssigned || "")) {
                    if (!notifiedIds.has(uid))
                        recipients.add(uid);
                }
            }
            else if (bossId && !notifiedIds.has(bossId)) {
                recipients.add(bossId);
            }
        }
        if (recipients.size === 0)
            return;
        await Promise.all(Array.from(recipients).map(async (uid) => {
            try {
                await saveInAppNotification(uid, {
                    title: notifTitle,
                    description: notifBody,
                    taskId,
                    type: notifType,
                    // Al jefe solo le suena la solicitud de aprobar; los demás
                    // cambios de estado le llegan en silencio.
                    silenciosa: uid === bossId && uid !== newAssigned &&
                        (0, notification_sound_policy_1.avisoAlJefeEsSilencioso)(notifType),
                    ...notificationContext,
                }, `${ctx.eventId}:${uid}:${notifType}`);
            }
            catch (e) {
                console.error("[onTaskUpdated] status notif error:", e);
            }
        }));
    }
});
function bogotaDateKey(date = new Date()) {
    const parts = new Intl.DateTimeFormat("en-CA", {
        timeZone: "America/Bogota",
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
    }).formatToParts(date);
    const values = Object.fromEntries(parts.map((p) => [p.type, p.value]));
    return `${values.year}-${values.month}-${values.day}`;
}
function bogotaDayBounds(date = new Date()) {
    const dayKey = bogotaDateKey(date);
    const [year, month, day] = dayKey.split("-").map((v) => Number(v));
    const start = new Date(Date.UTC(year, month - 1, day, 5, 0, 0, 0));
    const end = new Date(start.getTime() + 24 * 60 * 60 * 1000 - 1);
    return { dayKey, start, end };
}
function formatDateCo(dayKey) {
    const [year, month, day] = dayKey.split("-");
    return `${day}/${month}/${year}`;
}
exports.citasNutricionRecordatorios0800 = functions
    .region("us-central1")
    .pubsub.schedule("0 8 * * *")
    .timeZone("America/Bogota")
    .onRun(async () => {
    const { dayKey, start, end } = bogotaDayBounds();
    const citasSnap = await db
        .collection("TBL_CITAS_NUTRICION")
        .where("estado", "==", "agendada")
        .where("fechaReevaluacion", ">=", admin.firestore.Timestamp.fromDate(start))
        .where("fechaReevaluacion", "<=", admin.firestore.Timestamp.fromDate(end))
        .get();
    await Promise.all(citasSnap.docs.map(async (doc) => {
        const data = doc.data();
        const userId = (data.userId ?? "").toString().trim();
        if (!userId)
            return;
        const citaId = (data.citaId ?? doc.id).toString();
        const pacienteId = (data.pacienteId ?? "").toString();
        const pacienteNombre = (data.pacienteNombre ?? "paciente").toString();
        const empresaId = (data.empresaId ?? "").toString().trim();
        const reminderId = `reminder_${citaId}_${dayKey.split("-").join("")}`;
        const notifRef = db
            .collection("TBL_NOTIFICACIONES")
            .doc(userId)
            .collection("notifications")
            .doc(reminderId);
        const existing = await notifRef.get();
        if (existing.exists)
            return;
        await notifRef.set({
            id: reminderId,
            title: "Recordatorio: Reevaluacion nutricional",
            description: `Hoy es la reevaluacion nutricional de ${pacienteNombre}. ` +
                `Fecha programada: ${formatDateCo(dayKey)}.`,
            type: "cita_nutricion_recordatorio",
            taskId: citaId,
            fromId: userId,
            fromName: "Nutricion",
            pacienteId,
            pacienteNombre,
            empresaId,
            scheduledFor: data.fechaReevaluacion ?? admin.firestore.Timestamp.fromDate(start),
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            read: false,
        });
    }));
    console.log(`[citas_nutricion] recordatorios ${dayKey}: ${citasSnap.size}`);
});
// --------------------------- Endpoints de prueba ---------------------------
exports.sendTestPush = functions
    .region("us-central1")
    .https.onCall(async (data, context) => {
    const caller = await (0, security_admin_1.requireAdmin)(data, context);
    await (0, security_policy_1.reserveRequest)(context, `test-push:${caller.userDocId}`, 5);
    const target = await db.collection("TBL_USUARIOS").doc(String(data?.userId || "invalid")).get();
    if (!(0, acceso_1.empresasSeleccionables)(target.data() || {}).includes(caller.empresaId)) {
        throw new functions.https.HttpsError("permission-denied", "Destinatario no autorizado.");
    }
    const userId = (data?.userId || "").toString().trim();
    const title = (data?.title || "⚡ Test push").toString();
    const body = (data?.body || "Hola").toString();
    const taskId = (data?.taskId || "TEST").toString();
    const empresaId = (data?.empresaId || "").toString().trim();
    if (!userId)
        throw new functions.https.HttpsError("invalid-argument", "userId requerido");
    try {
        const payload = { title, description: body, taskId, type: "test" };
        if (empresaId)
            payload.empresaId = empresaId;
        await saveInAppNotification(userId, payload);
    }
    catch (e) {
        console.error("[sendTestPush] saveInAppNotification error:", e);
    }
    return { ok: true };
});
exports.registerDeviceToken = functions
    .region("us-central1")
    .https.onCall(async (data, context) => {
    const caller = await (0, security_policy_1.requireActiveUser)(context);
    await (0, security_policy_1.reserveRequest)(context, `fcm-register:${caller.userDocId}`, 30);
    const cedula = data?.cedula;
    const token = data?.token;
    if (typeof cedula !== "string" || ![caller.userDocId, caller.user.cedula].includes(cedula) ||
        typeof token !== "string" || token.length < 20 || token.length > 4096 || !/^[A-Za-z0-9_:-]+$/.test(token)) {
        throw new functions.https.HttpsError("invalid-argument", "Dispositivo o identidad inválidos.");
    }
    await caller.ref.set({
        fcmToken: token,
        fcmTokens: admin.firestore.FieldValue.arrayUnion(token),
        fcmDevices: { [token]: { platform: String(data?.platform || "unknown").slice(0, 30),
                deviceName: String(data?.deviceName || "").slice(0, 150), updatedAt: Date.now() } },
    }, { merge: true });
    return { ok: true };
});
// Retired diagnostic endpoint: never send messages through a public GET/POST.
exports.sendTestPushHttp = functions.region("us-central1")
    .https.onRequest((_req, res) => {
    res.set("Cache-Control", "no-store").set("X-Content-Type-Options", "nosniff");
    res.status(410).json({ error: "gone" });
});
exports.notifyTaskCompleted = functions
    .region("us-central1")
    .https.onCall(async (data, context) => {
    const taskId = (data?.taskId || "").toString().trim();
    if (!context.auth || context.auth.token.authVersion !== 2 ||
        !context.auth.token.userDocId) {
        throw new functions.https.HttpsError("unauthenticated", "Inicia sesión para notificar la tarea.");
    }
    if (!taskId) {
        throw new functions.https.HttpsError("invalid-argument", "taskId requerido");
    }
    const snap = await db.collection("TBL_TAREAS").doc(taskId).get();
    if (!snap.exists)
        throw new functions.https.HttpsError("not-found", "Tarea no encontrada");
    const task = snap.data() || {};
    const assignedId = getAssignedId(task);
    const bossId = assignedId ? await resolveBossIdFor(assignedId, task) : null;
    const callerId = String(context.auth.token.userDocId);
    if (callerId !== assignedId && callerId !== bossId) {
        throw new functions.https.HttpsError("permission-denied", "No puedes notificar esta tarea.");
    }
    const recipients = [...new Set([assignedId, bossId].filter((id) => !!id))];
    await Promise.all(recipients.map((uid) => saveInAppNotification(uid, {
        title: "Tarea completada",
        description: taskNotificationDescription(task, "finalizada"),
        taskId,
        type: "task_completed",
        ...taskNotificationContext(task),
    })));
    return { ok: true, count: recipients.length };
});
exports.notifyTaskNews = functions
    .region("us-central1")
    .https.onCall(async (data, context) => {
    const taskId = (data?.taskId || "").toString().trim();
    if (!context.auth || context.auth.token.authVersion !== 2 ||
        !context.auth.token.userDocId) {
        throw new functions.https.HttpsError("unauthenticated", "Inicia sesión para notificar la tarea.");
    }
    if (!taskId)
        throw new functions.https.HttpsError("invalid-argument", "taskId requerido");
    const snap = await db.collection("TBL_TAREAS").doc(taskId).get();
    if (!snap.exists)
        throw new functions.https.HttpsError("not-found", "Tarea no encontrada");
    const task = snap.data() || {};
    const assignedId = getAssignedId(task);
    const bossId = assignedId ? await resolveBossIdFor(assignedId, task) : null;
    const callerId = String(context.auth.token.userDocId);
    if (callerId !== assignedId && callerId !== bossId) {
        throw new functions.https.HttpsError("permission-denied", "No puedes notificar esta tarea.");
    }
    const recipients = [...new Set([assignedId, bossId].filter((id) => !!id))];
    await Promise.all(recipients.map(async (uid) => {
        await saveInAppNotification(uid, {
            title: "Novedad en tarea",
            description: taskNotificationDescription(task, (data?.body || "Novedad registrada").toString()),
            taskId,
            type: "task_news",
            ...taskNotificationContext(task),
        });
    }));
    return { ok: true, count: recipients.length };
});
var pp_tesoreria_1 = require("./pp_tesoreria");
Object.defineProperty(exports, "ppTesoreriaOperar", { enumerable: true, get: function () { return pp_tesoreria_1.ppTesoreriaOperar; } });
Object.defineProperty(exports, "ppTesoreriaResumenDiario", { enumerable: true, get: function () { return pp_tesoreria_1.ppTesoreriaResumenDiario; } });
