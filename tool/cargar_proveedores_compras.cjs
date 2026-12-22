// Carga de proveedores, marcas, productos, fichas y documentos de Compras
// desde un manifiesto revisado (solicitud del 22 dic 2026).
// Uso: node tool/cargar_proveedores_compras.cjs <manifiesto.json> [--apply]
// Vista previa por defecto. Crea registros nuevos y, con `actualizaciones`, llena
// solo datos y casillas vacías de los existentes: nunca reemplaza lo que ya hay,
// salvo que el documento declare en `reemplaza` el archivo exacto de una carga
// anterior aún sin revisar (el nuevo debe incluir sus páginas). No aprueba documentos (quedan pendientes de Calidad) ni dispara avisos.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const project = 'integra360-94704';
const bucket = `${project}.firebasestorage.app`;
const resource = `projects/${project}/databases/(default)/documents`;
const base = `https://firestore.googleapis.com/v1/${resource}`;
const COL = {proveedores: 'TBL_COMPRAS_PROVEEDORES', marcas: 'TBL_COMPRAS_MARCAS',
  productos: 'TBL_COMPRAS_PRODUCTOS', fichas: 'TBL_COMPRAS_FICHAS_TECNICAS'};
const norm = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .toLowerCase().replace(/\s+/g, ' ').trim();

const codificar = v => v === null || v === undefined ? {nullValue: null} :
  v instanceof Date ? {timestampValue: v.toISOString()} :
  Array.isArray(v) ? {arrayValue: {values: v.map(codificar)}} :
  typeof v === 'object' ? {mapValue: {fields: campos(v)}} :
  typeof v === 'boolean' ? {booleanValue: v} :
  typeof v === 'number' ? {integerValue: String(v)} : {stringValue: v};
const campos = o => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, codificar(v)]));

const decodificar = v => v.mapValue ? Object.fromEntries(Object.entries(v.mapValue.fields || {})
  .map(([k, x]) => [k, decodificar(x)])) : v.arrayValue ? (v.arrayValue.values || []).map(decodificar) :
  'nullValue' in v ? null : v.integerValue !== undefined ? Number(v.integerValue) : Object.values(v)[0];
const vacio = v => v === null || v === undefined || String(v).trim() === '';
const CASILLA = {proveedores: 'documentos', marcas: 'documentosAsociados'};

// Cambios sobre registros existentes. Un valor distinto ya guardado es conflicto;
// el mismo valor se omite, así que repetir la carga no escribe nada.
function planActualizar(m, actuales) {
  const cambios = [];
  const conflictos = [];
  for (const a of m.actualizaciones || []) {
    const x = actuales[a.tipo].find(y => y.id === a.id);
    if (!x) { conflictos.push(`${a.tipo}: falta ${a.nombre}`); continue; }
    const poner = {};
    const documentos = {};
    for (const [k, v] of Object.entries(a.poner || {})) {
      const completaDv = k === 'nit' && !vacio(x.nit) && !x.nit.includes('-') && v.split('-')[0] === x.nit;
      if (x[k] === v) continue;
      if (vacio(x[k]) || completaDv) poner[k] = v;
      else conflictos.push(`${a.nombre}: ${k} ya tiene dato`);
      if (k === 'nit' && actuales.proveedores.some(y => y.id !== a.id && (y.nit || '').split('-')[0] === v.split('-')[0])) {
        conflictos.push(`${a.nombre}: el NIT ya está en otro proveedor`);
      }
    }
    for (const [k, d] of Object.entries(a.documentos || {})) {
      const previo = x[CASILLA[a.tipo]]?.[k];
      if (previo?.path === d.path) continue;
      const ampliable = d.reemplaza && previo?.path === d.reemplaza &&
        previo.estadoCalidad === 'pendiente_revision_calidad' && previo.requerimientoNota == null;
      if (previo && (previo.url || previo.path) && !ampliable) conflictos.push(`${a.nombre}: ${k} ya tiene archivo`);
      else documentos[k] = d;
    }
    const categorias = (a.categorias || []).filter(c => !(x.categorias || []).includes(c));
    if (categorias.length) poner.categorias = [...(x.categorias || []), ...categorias];
    const marcas = (a.marcas || []).filter(n => !(x.marcas || []).some(y => y.marcaId === n.marcaId));
    if (marcas.length) poner.marcas = [...(x.marcas || []), ...marcas];
    if (Object.keys(poner).length || Object.keys(documentos).length) {
      cambios.push({tipo: a.tipo, id: a.id, updateTime: x.updateTime, poner, documentos});
    }
  }
  return {cambios, conflictos};
}

function escrituraActualizar(c, urls, autor, ahora) {
  const casilla = CASILLA[c.tipo];
  const docs = Object.fromEntries(Object.entries(c.documentos).map(([k, d]) => [k, adjunto(d, urls, autor, ahora)]));
  const hay = Object.keys(docs);
  return {update: {name: `${resource}/${COL[c.tipo]}/${c.id}`,
    fields: campos({...c.poner, ...(hay.length ? {[casilla]: docs} : {})})},
  updateMask: {fieldPaths: [...Object.keys(c.poner), ...hay.map(k => `${casilla}.${k}`)]},
  currentDocument: {updateTime: c.updateTime},
  updateTransforms: [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}]};
}

function planificar(m, actuales) {
  const conflictos = [];
  const nuevos = {};
  const claves = {proveedores: 'razonSocial', marcas: 'descripcion', productos: 'nombre'};
  for (const tipo of ['proveedores', 'marcas', 'productos', 'fichas']) {
    const porId = new Set(actuales[tipo].map(x => x.id));
    nuevos[tipo] = [];
    for (const x of m[tipo]) {
      if (x.existe) {
        if (!porId.has(x.id)) conflictos.push(`${tipo}: falta el existente ${x.id}`);
        continue;
      }
      if (porId.has(x.id)) continue; // ya cargado por una corrida anterior
      const campo = claves[tipo];
      if (campo && actuales[tipo].some(a => norm(a[campo]) === norm(x[campo]))) {
        conflictos.push(`${tipo}: ya existe ${x[campo]}`);
      }
      const nit = tipo === 'proveedores' && (x.datos.nit || '').split('-')[0];
      if (nit && actuales[tipo].some(a => (a.nit || '').split('-')[0] === nit)) {
        conflictos.push(`proveedores: ya existe el NIT de ${x.razonSocial}`);
      }
      nuevos[tipo].push(x);
    }
  }
  return {nuevos, conflictos};
}

function adjunto(doc, urls, autor, ahora) {
  return {url: urls.get(doc.path), nombre: doc.nombre, path: doc.path, fechaSubida: ahora,
    fechaVencimiento: doc.vence ? new Date(`${doc.vence}T05:00:00Z`) : null,
    estadoCalidad: 'pendiente_revision_calidad',
    observacionActualizacion: doc.obs || null, subidoPor: autor,
    requerimientoRequiereAdjunto: false, soportesRequerimiento: []};
}

function documentos(m, nuevos, urls, autor, ahora) {
  const adj = d => adjunto(d, urls, autor, ahora);
  const mapa = ds => Object.fromEntries(Object.entries(ds).map(([k, d]) => [k, adj(d)]));
  const comun = {empresaId: m.empresaId, createdAt: ahora, origenCarga: m.origen};
  const marcas = new Map(m.marcas.map(x => [x.id, x]));
  const out = [];
  for (const p of nuevos.proveedores) out.push([COL.proveedores, p.id, {...comun,
    nit: '', razonSocial: p.razonSocial, direccion: '', telefono: '', email: '',
    departamentoCod: '', departamento: '', ciudadCod: '', ciudad: '', ...p.datos,
    esLocal: false, esPequenoProductor: false, categorias: p.categorias,
    documentos: mapa(p.documentos), activo: true, estado: 'activo', creadoPor: autor}]);
  for (const x of nuevos.marcas) out.push([COL.marcas, x.id, {...comun, codigo: x.codigo,
    descripcion: x.descripcion, documentosAsociados: mapa(x.documentos)}]);
  for (const x of nuevos.productos) out.push([COL.productos, x.id, {...comun, codigo: '',
    nombre: x.nombre, unidadMedida: x.unidadMedida, categoria: x.categoria,
    esPerecedero: x.esPerecedero, origen: 'NACIONAL', fichaTecnica: null,
    fichasTecnicasPorMarca: {}, documentosAsociados: {},
    marcas: x.marcas.map(id => ({marcaId: id, codigo: marcas.get(id).codigo,
      descripcion: marcas.get(id).descripcion}))}]);
  for (const f of nuevos.fichas) out.push([COL.fichas, f.id, {...comun, proveedorId: f.prov,
    proveedorNombre: f.provN, productoId: f.prod, productoNombre: f.prodN,
    productoCategoria: f.cat, marcaId: f.marca, marcaNombre: f.marcaN, presentacion: f.pres,
    documentoActual: adj(f.doc), documentoAprobado: null, historial: [], creadoPor: autor}]);
  return out;
}

async function ejecutar() {
  const [archivo, ...flags] = process.argv.slice(2);
  const apply = flags.includes('--apply');
  const autor = (flags.find(f => f.startsWith('--autor=')) || '').slice(8);
  if (!archivo || !autor) throw Error('Faltan el manifiesto o --autor=<id de usuario>.');
  const m = JSON.parse(fs.readFileSync(archivo, 'utf8'));
  if (!m.origen) throw Error('El manifiesto no indica el origen.');
  const token = await require('./firebase_google_auth.cjs').getGoogleAccessToken();
  const auth = {Authorization: `Bearer ${token}`};
  async function api(url, body) {
    const r = await fetch(url, {method: body ? 'POST' : 'GET',
      headers: {...auth, 'Content-Type': 'application/json'},
      body: body && JSON.stringify(body), signal: AbortSignal.timeout(60000)});
    const j = await r.json();
    if (!r.ok) throw Error(`HTTP ${r.status}: ${j.error?.message}`);
    return j;
  }
  async function leer() {
    const out = {};
    await Promise.all(Object.entries(COL).map(async ([tipo, collectionId]) => {
      const rows = await api(`${base}:runQuery`, {structuredQuery: {from: [{collectionId}],
        where: {fieldFilter: {field: {fieldPath: 'empresaId'}, op: 'EQUAL',
          value: {stringValue: m.empresaId}}}}});
      out[tipo] = rows.filter(r => r.document).map(({document: d}) => ({
        id: d.name.split('/').pop(),
        ...decodificar({mapValue: {fields: d.fields}}), updateTime: d.updateTime}));
    }));
    return out;
  }
  const antes = await leer();
  const {nuevos, conflictos} = planificar(m, antes);
  const act = planActualizar(m, antes);
  conflictos.push(...act.conflictos);
  const cuenta = Object.fromEntries(Object.entries(nuevos).map(([k, v]) => [k, v.length]));
  cuenta.actualizados = act.cambios.length;
  console.log(JSON.stringify({modo: apply ? 'apply' : 'preview', empresa: m.empresaId, cuenta, conflictos}));
  if (conflictos.length) throw Error('Hay conflictos; no se escribió nada.');
  if (!apply) return;

  const config = await api(`${base}/TBL_COMPRAS_CONFIG/${m.empresaId}`);
  if (nuevos.marcas.length && Number(config.fields.marcaSeq?.integerValue || 0) !== m.marcaSeqAntes) {
    throw Error('El consecutivo de marcas cambió; regenerar el manifiesto.');
  }
  const urls = new Map();
  const cola = [...m.archivos];
  const api0 = `https://storage.googleapis.com/storage/v1/b/${bucket}/o/`;
  await Promise.all(Array.from({length: 8}, async () => {
    for (let a; (a = cola.shift());) {
      const bytes = fs.readFileSync(a.local);
      if (crypto.createHash('sha256').update(bytes).digest('hex') !== a.sha256) throw Error(`Cambió ${a.path}`);
      const previo = await fetch(api0 + encodeURIComponent(a.path), {headers: auth});
      let meta = previo.ok ? await previo.json() : null;
      if (!meta) {
        const limite = crypto.randomUUID();
        const cab = JSON.stringify({name: a.path, contentType: a.ct,
          metadata: {firebaseStorageDownloadTokens: crypto.randomUUID()}});
        const r = await fetch(`https://storage.googleapis.com/upload/storage/v1/b/${bucket}/o?uploadType=multipart&ifGenerationMatch=0`, {
          method: 'POST', headers: {...auth, 'Content-Type': `multipart/related; boundary=${limite}`},
          body: Buffer.concat([Buffer.from(`--${limite}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${cab}\r\n--${limite}\r\nContent-Type: ${a.ct}\r\n\r\n`),
            bytes, Buffer.from(`\r\n--${limite}--`)]), signal: AbortSignal.timeout(120000)});
        meta = await r.json();
        if (!r.ok) throw Error(`Storage HTTP ${r.status}: ${meta.error?.message}`);
      }
      if (Number(meta.size) !== a.size) throw Error(`Tamaño distinto: ${a.path}`);
      urls.set(a.path, `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/${encodeURIComponent(a.path)}` +
        `?alt=media&token=${meta.metadata.firebaseStorageDownloadTokens}`);
    }
  }));
  console.log(`archivos en Storage: ${urls.size}`);
  const escritos = documentos(m, nuevos, urls, autor, new Date());
  if (JSON.stringify(escritos).includes('undefined')) throw Error('Adjunto sin URL.');
  const writes = escritos.map(([c, id, data]) => ({
    update: {name: `${resource}/${c}/${id}`, fields: campos(data)}, currentDocument: {exists: false},
    updateTransforms: [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}]}));
  const cambios = act.cambios.map(c => escrituraActualizar(c, urls, autor, new Date()));
  if (JSON.stringify(cambios).includes('undefined')) throw Error('Adjunto sin URL.');
  writes.push(...cambios);
  if (nuevos.marcas.length) writes.push({
    update: {name: `${resource}/TBL_COMPRAS_CONFIG/${m.empresaId}`, fields: {marcaSeq: {integerValue: String(m.marcaSeq)}}},
    updateMask: {fieldPaths: ['marcaSeq']}, currentDocument: {updateTime: config.updateTime}});
  if (writes.length) await api(`${base}:commit`, {writes}); // un solo commit: todo o nada
  const despues = await leer();
  const queda = planificar(m, despues);
  if (Object.values(queda.nuevos).some(v => v.length)) throw Error('La lectura posterior no confirma toda la carga.');
  if (planActualizar(m, despues).cambios.length) throw Error('La lectura posterior no confirma los datos completados.');
  let intactos = 0;
  for (const tipo of Object.keys(COL)) for (const x of antes[tipo]) {
    const y = despues[tipo].find(z => z.id === x.id);
    const c = act.cambios.find(z => z.id === x.id && z.tipo === tipo);
    if (!c) {
      if (y?.updateTime !== x.updateTime) throw Error(`Cambió un registro previo: ${x.id}`);
      intactos++;
      continue;
    }
    const resto = o => { // todo lo que esta carga no debía tocar
      const {updateTime, updatedAt, ...r} = structuredClone(o);
      for (const k of Object.keys(c.poner)) delete r[k];
      for (const k of Object.keys(c.documentos)) if (r[CASILLA[tipo]]) delete r[CASILLA[tipo]][k];
      if (r[CASILLA[tipo]] && !Object.keys(r[CASILLA[tipo]]).length) delete r[CASILLA[tipo]];
      return r;
    };
    require('node:assert').deepStrictEqual(resto(y), resto(x), `Cambió otro dato de ${x.id}`);
  }
  const dir = path.resolve(__dirname, '../outputs/support');
  fs.mkdirSync(dir, {recursive: true});
  fs.writeFileSync(path.join(dir, `${m.origen}-resultado.json`), JSON.stringify({cuenta, archivos: m.archivos.length,
    intactos, actualizados: act.cambios, omitidos: m.omitidos, documentos: escritos.map(([c, id]) => `${c}/${id}`)}, null, 1));
  console.log(JSON.stringify({escritos: writes.length, previosIntactos: intactos}));
}

module.exports = {planificar, planActualizar, escrituraActualizar, documentos, norm};
if (require.main === module) ejecutar().catch(e => {console.error(e.message); process.exitCode = 1;});
