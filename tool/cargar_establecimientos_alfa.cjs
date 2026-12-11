// Carga solicitada el 11 dic 2026. Vista previa por defecto; --apply escribe.
// Una identidad común para Admin, Visitas, Interventoría y Facturación.
// Nunca actualiza registros existentes ni estima coordenadas.
const fs = require('node:fs');
const path = require('node:path');
const catalogo = require('./data/alfa_establecimientos_20261211.json');
const empresaId = 'UNION_TEMPORAL_ALFA';
const project = 'integra360-94704';
const resource = `projects/${project}/databases/(default)/documents`;
const base = `https://firestore.googleapis.com/v1/${resource}`;
const origen = 'solicitud_establecimientos_alfa_20261211';
const slug = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');

function documentosEsperados() {
  if (catalogo.length !== 25) throw Error('Se esperan los 25 establecimientos de la solicitud.');
  const docs = [];
  const ids = new Set();
  for (const row of catalogo) {
    if (!row.nombre?.trim() || !row.direccion?.trim() || !row.direccionAnexo?.trim()) {
      throw Error('Fila incompleta.');
    }
    const centroId = `${empresaId}_${slug(row.nombre)}`;
    if (ids.has(centroId)) throw Error(`Establecimiento duplicado: ${row.nombre}`);
    ids.add(centroId);
    const comun = {empresaId, centroId, ciudad: 'Bogotá D.C.', origen};
    docs.push({path: `TBL_CENTROS_COSTOS/${centroId}`, data: {
      ...comun, nombre: row.nombre, codigo: '', enabled: true,
      enabledInterventoria: true, enabledFacturacion: true,
      direccion: row.direccion, direccionAnexo: row.direccionAnexo,
    }});
    docs.push({path: `TBL_VISITAS_UBICACIONES/${empresaId}_${centroId}`, data: {
      ...comun, centroNombre: row.nombre, subcentroId: '', subcentroNombre: '',
      direccion: row.direccion, direccionAnexo: row.direccionAnexo,
      radioMetros: 150, placeId: '', nombreGoogle: '',
      actualizadoPor: origen,
    }});
  }
  return docs;
}

function planificar(existentes, propios = []) {
  const esperados = documentosEsperados();
  const nuevos = [];
  for (const doc of esperados) {
    const actual = existentes.get(doc.path);
    if (actual) {
      for (const [key, value] of Object.entries(doc.data)) {
        if (actual[key] !== value) throw Error(`Conflicto en ${doc.path}: ${key}. No se sobrescribe.`);
      }
      continue;
    }
    if (doc.path.startsWith('TBL_CENTROS_COSTOS/')) {
      const duplicado = [...existentes.values(), ...propios].find(d =>
        d.empresaId === empresaId && d.nombre && slug(d.nombre) === slug(doc.data.nombre));
      if (duplicado) throw Error(`Ya existe otro identificador para ${doc.data.nombre}.`);
    }
    nuevos.push(doc);
  }
  return nuevos;
}

const codificar = data => Object.fromEntries(Object.entries(data).map(([k, v]) =>
  [k, typeof v === 'boolean' ? {booleanValue: v} :
    typeof v === 'number' ? {integerValue: String(v)} : {stringValue: v}]));
const decodificar = fields => Object.fromEntries(Object.entries(fields || {}).map(([k, v]) =>
  [k, v.stringValue ?? v.booleanValue ?? (v.integerValue !== undefined ? Number(v.integerValue) : v.timestampValue)]));

async function ejecutar() {
  const {getGoogleAccessToken} = require('./firebase_google_auth.cjs');
  const apply = process.argv.includes('--apply');
  const token = await getGoogleAccessToken();
  async function api(url, body) {
    const r = await fetch(url, {method: body ? 'POST' : 'GET',
      headers: {Authorization: `Bearer ${token}`, 'Content-Type': 'application/json'},
      body: body ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(30000)});
    const result = await r.json();
    if (!r.ok) throw Error(`Firestore HTTP ${r.status}: ${result.error?.message || 'solicitud rechazada'}`);
    return result;
  }
  const empresa = await api(`${base}/TBL_EMPRESAS/${empresaId}`);
  if (decodificar(empresa.fields).nombre !== 'Unión Temporal ALFA') throw Error('Empresa destino inesperada.');
  async function leer() {
    const existentes = new Map();
    let propios = [];
    for (const collectionId of ['TBL_CENTROS_COSTOS', 'TBL_VISITAS_UBICACIONES', 'TBL_VISITAS_ESTABLECIMIENTOS']) {
      const result = await api(`${base}:runQuery`, {structuredQuery: {from: [{collectionId}],
        where: {fieldFilter: {field: {fieldPath: 'empresaId'}, op: 'EQUAL', value: {stringValue: empresaId}}}}});
      for (const item of result) {
        if (!item.document) continue;
        const doc = item.document;
        const data = decodificar(doc.fields);
        if (collectionId === 'TBL_VISITAS_ESTABLECIMIENTOS') propios.push(data);
        else existentes.set(doc.name.slice(resource.length + 1), data);
      }
    }
    return {existentes, propios};
  }
  const antes = await leer();
  const nuevos = planificar(antes.existentes, antes.propios);
  const evidencia = {project, empresaId, origen, mode: apply ? 'apply' : 'preview',
    establecimientos: catalogo.length, documentosNuevos: nuevos.length,
    coordenadasPendientes: catalogo.length,
    documentos: nuevos};
  if (apply && nuevos.length) {
    // Commit atómico, solo altas con precondición: una colisión no pisa datos.
    const writes = nuevos.map(doc => ({update: {name: `${resource}/${doc.path}`, fields: codificar(doc.data)},
      currentDocument: {exists: false}, updateTransforms: [
        {fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'},
        {fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'},
      ]}));
    evidencia.resultado = await api(`${base}:commit`, {writes});
  }
  if (apply) {
    const despues = await leer();
    if (planificar(despues.existentes, despues.propios).length) throw Error('La lectura posterior no confirma toda la carga.');
    for (const [key, data] of antes.existentes) {
      if (JSON.stringify(despues.existentes.get(key)) !== JSON.stringify(data)) {
        throw Error(`Registro previo cambió: ${key}. Revisar concurrencia.`);
      }
    }
    evidencia.verificados = documentosEsperados().length;
    evidencia.registrosPreviosConservados = antes.existentes.size;
  }
  const dir = path.resolve(__dirname, '../outputs/support');
  fs.mkdirSync(dir, {recursive: true});
  fs.writeFileSync(path.join(dir, `alfa-establecimientos-20261211-${evidencia.mode}.json`), JSON.stringify(evidencia, null, 2));
  console.log(JSON.stringify({...evidencia, documentos: undefined, resultado: undefined}));
}

module.exports = {empresaId, catalogo, documentosEsperados, planificar};
if (require.main === module) ejecutar().catch(e => {console.error(e.message); process.exitCode = 1;});
