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
exports.MAX_BYTES_ANEXO = exports.MAX_ANEXOS_PLANILLA = void 0;
exports.validarAnexoPlanilla = validarAnexoPlanilla;
exports.validarBorradorAnexos = validarBorradorAnexos;
exports.rutaAnexoPlanilla = rutaAnexoPlanilla;
exports.operarAnexosPlanilla = operarAnexosPlanilla;
const admin = __importStar(require("firebase-admin"));
const crypto_1 = require("crypto");
exports.MAX_ANEXOS_PLANILLA = 10;
exports.MAX_BYTES_ANEXO = 5 * 1024 * 1024;
const exigir = (ok, mensaje) => {
    if (!ok)
        throw new Error(mensaje);
};
const idValido = (v) => {
    exigir(typeof v === "string" && /^[A-Za-z0-9_-]{1,160}$/.test(v), "Identificador de anexo o planilla inválido.");
    return v;
};
function validarAnexoPlanilla(nombre, contenido) {
    exigir(typeof nombre === "string" && nombre.trim().length > 0 && nombre.length <= 160 &&
        !/[\\/]/.test(nombre) && ![...nombre].some((c) => c.charCodeAt(0) < 32), "El nombre del archivo no es válido (máximo 160 caracteres).");
    exigir(typeof contenido === "string" && contenido.length <= Math.ceil(exports.MAX_BYTES_ANEXO / 3) * 4 &&
        contenido.length % 4 === 0 && /^[A-Za-z0-9+/]*={0,2}$/.test(contenido), "Adjunta un PDF o imagen de hasta 5 MB.");
    const bytes = Buffer.from(contenido, "base64");
    exigir(bytes.length > 0 && bytes.length <= exports.MAX_BYTES_ANEXO, "Cada anexo debe pesar entre 1 byte y 5 MB.");
    const n = nombre.trim();
    const tipo = bytes.subarray(0, 5).toString("ascii") === "%PDF-" && /[.]pdf$/i.test(n) ? "application/pdf" :
        bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) && /[.]png$/i.test(n) ? "image/png" :
            bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255 && /[.]jpe?g$/i.test(n) ? "image/jpeg" : "";
    exigir(tipo, "El archivo debe ser un PDF, PNG o JPG válido y coincidir con su extensión.");
    const id = (0, crypto_1.createHash)("sha256").update(n).update("\0").update(bytes).digest("hex");
    return { id, nombre: n, tipo, bytes };
}
function validarBorradorAnexos(p, empresaId) {
    exigir(p?.empresaId === empresaId, "La planilla no pertenece a esta empresa.");
    exigir(p?.estado === "borrador" && !p?.firmaPlanillaId, "Los anexos solo se cambian en borrador, antes de enviar a Auditoría.");
}
function rutaAnexoPlanilla(empresaId, planillaId, anexoId) {
    return `tesoreria_anexos/${idValido(empresaId)}/${idValido(planillaId)}/${idValido(anexoId)}`;
}
async function operarAnexosPlanilla({ db, empresaId, userId, accion, datos: d, autorizar }) {
    const bucket = admin.storage().bucket(admin.app().options.storageBucket || "integra360-94704.firebasestorage.app");
    const ref = db.collection("TBL_PP_BORRADORES").doc(idValido(d.id || d.firmaId));
    const lista = (p) => Array.isArray(p.anexos) ? p.anexos : [];
    if (accion === "verAnexoPlanilla") {
        const anexoId = idValido(d.anexoId);
        const info = await db.runTransaction(async (tx) => {
            await autorizar(tx);
            let p;
            let anexos;
            let borradorId;
            if (d.firmaId) {
                const f = (await tx.get(db.collection("TBL_PP_PLANILLAS").doc(idValido(d.firmaId)))).data();
                exigir(f?.empresaId === empresaId && f?.tesoreriaPlanillaId, "La firma no pertenece a esta empresa o no tiene anexos de Tesorería.");
                borradorId = idValido(f.tesoreriaPlanillaId);
                anexos = Array.isArray(f.anexosTesoreria) ? f.anexosTesoreria : [];
            }
            else {
                p = (await tx.get(ref)).data();
                exigir(p?.empresaId === empresaId, "La planilla no pertenece a esta empresa.");
                borradorId = ref.id;
                anexos = lista(p);
            }
            const a = anexos.find((x) => x.id === anexoId);
            exigir(a && a.path === rutaAnexoPlanilla(empresaId, borradorId, anexoId), "El anexo no está vinculado a esta planilla.");
            exigir(a.bytes > 0 && a.bytes <= exports.MAX_BYTES_ANEXO, "El anexo supera el tamaño permitido.");
            return a;
        });
        const file = bucket.file(info.path);
        const [metadata] = await file.getMetadata();
        exigir(Number(metadata.size) === info.bytes && metadata.contentType === info.tipo, "El archivo no coincide con el anexo registrado.");
        const [bytes] = await file.download();
        return { nombre: info.nombre, tipo: info.tipo, contenido: bytes.toString("base64") };
    }
    const anexo = accion === "subirAnexoPlanilla" ? validarAnexoPlanilla(d.nombre, d.contenido) : null;
    const anexoId = anexo?.id ?? idValido(d.anexoId);
    const revisar = async (tx) => {
        await autorizar(tx);
        const p = (await tx.get(ref)).data();
        validarBorradorAnexos(p, empresaId);
        const anexos = lista(p);
        exigir(!anexo || anexos.some((a) => a.id === anexoId) || anexos.length < exports.MAX_ANEXOS_PLANILLA, "Puedes adjuntar hasta diez archivos por planilla.");
        return anexos;
    };
    await db.runTransaction(revisar);
    const path = rutaAnexoPlanilla(empresaId, ref.id, anexoId);
    if (anexo) {
        try {
            await bucket.file(path).save(anexo.bytes, { resumable: false, preconditionOpts: { ifGenerationMatch: 0 },
                metadata: { contentType: anexo.tipo, contentDisposition: "attachment", cacheControl: "private, no-store" } });
        }
        catch (error) {
            if (Number(error.code) !== 412)
                throw error;
            // Reintento del mismo archivo: el nombre y los bytes determinan la ruta.
            const [m] = await bucket.file(path).getMetadata();
            exigir(Number(m.size) === anexo.bytes.length && m.contentType === anexo.tipo, "El archivo existente no coincide. Vuelve a cargarlo.");
        }
    }
    return db.runTransaction(async (tx) => {
        const actuales = await revisar(tx);
        const nuevos = anexo ? (actuales.some((a) => a.id === anexoId) ? actuales : [...actuales, {
                id: anexoId, nombre: anexo.nombre, tipo: anexo.tipo, bytes: anexo.bytes.length, path,
                creadoPor: userId, creadoEn: admin.firestore.Timestamp.now(),
            }]) : actuales.filter((a) => a.id !== anexoId);
        tx.update(ref, { anexos: nuevos, actualizadoPor: userId, updatedAt: admin.firestore.FieldValue.serverTimestamp() });
        tx.create(db.collection("TBL_PP_TESORERIA_AUDITORIA").doc(), { empresaId, accion, actorId: userId,
            documentoId: ref.id, anexoId, nombre: anexo?.nombre ?? actuales.find((a) => a.id === anexoId)?.nombre ?? "",
            createdAt: admin.firestore.FieldValue.serverTimestamp() });
        // Quitar del borrador no borra el objeto: una versión anterior firmada puede usarlo.
        return { id: ref.id, anexos: nuevos };
    });
}
