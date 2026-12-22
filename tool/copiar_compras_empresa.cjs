// Copia los maestros de Compras de una empresa a otra, con sus archivos
// (solicitud del 22 dic 2026: Capital → Alfa).
// Uso: node tool/copiar_compras_empresa.cjs --origen=A --destino=B --autor=<id>
//      [--alias=<idProveedorOrigen>:<idProveedorDestino>] [--apply]
// Vista previa por defecto. Solo agrega: crea lo que falta y en lo que ya existe
// llena datos y casillas vacías; nunca reemplaza. Los archivos se duplican en la
// carpeta del destino y todo documento copiado queda pendiente de su Calidad.
// No copia accesos, recepciones ni configuración. Repetirla no escribe nada.
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const project = 'integra360-94704';
const bucket = `${project}.firebasestorage.app`;
const resource = `projects/${project}/databases/(default)/documents`;
const base = `https://firestore.googleapis.com/v1/${resource}`;
const COL = {proveedores: 'TBL_COMPRAS_PROVEEDORES', marcas: 'TBL_COMPRAS_MARCAS',
  productos: 'TBL_COMPRAS_PRODUCTOS', fichas: 'TBL_COMPRAS_FICHAS_TECNICAS'};
const TRANSPORTE_PROPIO = ['actaIvcVehiculo', 'examenMedico', 'cursoManipulacion'];
const DATOS = ['nit', 'direccion', 'telefono', 'email', 'departamentoCod', 'departamento', 'ciudadCod', 'ciudad'];

const norm = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .toLowerCase().replace(/[^a-z0-9]+/g, '');
const vacio = v => v === null || v === undefined || String(v).trim() === '' ||
  (Array.isArray(v) && !v.length);
const hash = s => crypto.createHash('sha256').update(s).digest('hex').slice(0, 20);
const tiene = d => !!(d && (d.url || d.path));

const codificar = v => v === null || v === undefined ? {nullValue: null} :
  v instanceof Date ? {timestampValue: v.toISOString()} :
  Array.isArray(v) ? {arrayValue: {values: v.map(codificar)}} :
  typeof v === 'object' ? {mapValue: {fields: campos(v)}} :
  typeof v === 'boolean' ? {booleanValue: v} :
  typeof v === 'number' ? (Number.isInteger(v) ? {integerValue: String(v)} : {doubleValue: v}) :
  {stringValue: v};
const campos = o => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, codificar(v)]));
const decodificar = v => v.mapValue ? Object.fromEntries(Object.entries(v.mapValue.fields || {})
  .map(([k, x]) => [k, decodificar(x)])) : v.arrayValue ? (v.arrayValue.values || []).map(decodificar) :
  'nullValue' in v ? null : v.integerValue !== undefined ? Number(v.integerValue) :
  v.timestampValue !== undefined ? new Date(v.timestampValue) : Object.values(v)[0];

// Mismo NIT, con o sin dígito de verificación ni guion.
function mismoNit(a, b) {
  const partes = s => { const [n, dv = ''] = String(s || '').split('-'); return [n.replace(/\D/g, ''), dv.trim()]; };
  const [na, da] = partes(a);
  const [nb, db] = partes(b);
  if (!na || !nb) return false;
  return na === nb || (!db && !!da && na + da === nb) || (!da && !!db && nb + db === na);
}

// Decide todo sin tocar la red. `origen` y `destino`: {proveedores, marcas, productos, fichas}.
function planear({origen, destino, empresaOrigen, empresaDestino, alias = {}, marcaSeq = 0, autor, ahora}) {
  const crear = [];
  const cambios = [];
  const archivos = new Map(); // ruta de origen → ruta de destino
  const cuenta = {};
  const avisos = [];
  const nuevoId = id => `copia_${hash(`${empresaDestino}|${id}`)}`;
  const ruta = p => {
    if (!archivos.has(p)) {
      const partes = p.split('/');
      const nombre = partes.pop().slice(-120);
      const carpeta = partes.map(x => x === empresaOrigen ? empresaDestino : x).join('/');
      if (!carpeta.includes(empresaDestino)) throw Error(`Ruta sin la empresa de origen: ${p}`);
      archivos.set(p, `${carpeta}/copia_${hash(p).slice(0, 10)}_${nombre}`);
    }
    return archivos.get(p);
  };
  const adjunto = d => {
    if (!d.path) throw Error(`Documento sin ruta: ${d.nombre}`);
    return {url: {copiaDe: d.path}, nombre: d.nombre, path: ruta(d.path), fechaSubida: d.fechaSubida || ahora,
      fechaVencimiento: d.fechaVencimiento || null, estadoCalidad: 'pendiente_revision_calidad',
      observacionActualizacion: d.observacionActualizacion || null, subidoPor: autor,
      requerimientoRequiereAdjunto: false, soportesRequerimiento: []};
  };
  const adjuntos = ds => Object.fromEntries(Object.entries(ds || {}).filter(([, d]) => tiene(d))
    .map(([k, d]) => [k, adjunto(d)]));
  const comun = x => ({empresaId: empresaDestino, createdAt: ahora,
    sincronizadoDesde: {empresaId: empresaOrigen, docId: x.id, por: autor, at: ahora}});
  // Datos vacíos y casillas sin archivo del registro que ya existe.
  const completar = (tipo, x, y, claves, casilla) => {
    const poner = {};
    for (const k of claves) if (vacio(y[k]) && !vacio(x[k])) poner[k] = x[k];
    const docs = Object.fromEntries(Object.entries(x[casilla] || {})
      .filter(([k, d]) => tiene(d) && !tiene(y[casilla]?.[k])));
    return {tipo, id: y.id, nombre: y.razonSocial || y.descripcion || y.nombre,
      updateTime: y.updateTime, poner, casilla, docs};
  };
  const anotar = c => {
    c.docs = adjuntos(c.docs);
    if (Object.keys(c.poner).length || Object.keys(c.docs).length) cambios.push(c);
  };
  const sumar = (tipo, existe) => {
    cuenta[tipo] ??= {nuevos: 0, existentes: 0};
    cuenta[tipo][existe ? 'existentes' : 'nuevos']++;
  };
  const antiguos = l => [...l].sort((a, b) => new Date(a.createdAt || 0) - new Date(b.createdAt || 0));

  const marcas = new Map();
  const usados = new Set(destino.marcas.map(m => m.codigo).filter(Boolean));
  let seq = Math.max(marcaSeq, ...[...usados].map(c => Number(/^MRC-(\d+)$/.exec(c)?.[1] || 0)));
  const orden = [...origen.marcas].sort((a, b) => String(a.codigo).localeCompare(String(b.codigo)));
  for (const x of orden) {
    const y = destino.marcas.find(m => m.id === nuevoId(x.id)) ||
      antiguos(destino.marcas).find(m => norm(m.descripcion) === norm(x.descripcion));
    sumar('marcas', y);
    if (y) {
      marcas.set(x.id, {marcaId: y.id, codigo: y.codigo, descripcion: y.descripcion});
      anotar(completar('marcas', x, y, [], 'documentosAsociados'));
      continue;
    }
    const codigo = `MRC-${String(++seq).padStart(4, '0')}`;
    marcas.set(x.id, {marcaId: nuevoId(x.id), codigo, descripcion: x.descripcion});
    crear.push(['marcas', nuevoId(x.id), {...comun(x), codigo, descripcion: x.descripcion,
      documentosAsociados: adjuntos(x.documentosAsociados)}]);
  }

  const proveedores = new Map();
  for (const x of origen.proveedores) {
    const iguales = antiguos(destino.proveedores.filter(p => mismoNit(p.nit, x.nit)));
    const y = destino.proveedores.find(p => p.id === (alias[x.id] || nuevoId(x.id))) || iguales[0];
    if (alias[x.id] && y?.id !== alias[x.id]) throw Error(`Alias sin destino: ${alias[x.id]}`);
    if (iguales.length > 1) avisos.push(`${x.razonSocial}: está ${iguales.length} veces en el destino`);
    if (!y) {
      const parecido = destino.proveedores.find(p => norm(p.razonSocial) === norm(x.razonSocial));
      if (parecido) throw Error(`${x.razonSocial}: mismo nombre con otro NIT; definir alias.`);
    }
    sumar('proveedores', y);
    if (y) {
      proveedores.set(x.id, {id: y.id, nombre: y.razonSocial});
      const c = completar('proveedores', x, y, [...DATOS, 'categorias'], 'documentos');
      // El transporte propio que ya cargó el destino manda sobre el externo del origen.
      const propio = TRANSPORTE_PROPIO.some(k => tiene(y.documentos?.[k]));
      const externo = y.transporteExterno === true;
      if (x.transporteExterno === true && !externo && !propio && y.transporteExterno === undefined) {
        c.poner.transporteExterno = true;
      } else if (!externo) delete c.docs.certTransporteExterno;
      anotar(c);
      continue;
    }
    proveedores.set(x.id, {id: nuevoId(x.id), nombre: x.razonSocial});
    crear.push(['proveedores', nuevoId(x.id), {...comun(x), razonSocial: x.razonSocial,
      ...Object.fromEntries(DATOS.map(k => [k, x[k] || ''])), esLocal: x.esLocal === true,
      esPequenoProductor: x.esPequenoProductor === true, categorias: x.categorias || [],
      ...(x.transporteExterno === true ? {transporteExterno: true} : {}),
      documentos: adjuntos(x.documentos), activo: x.activo !== false, estado: x.estado || 'activo',
      creadoPor: autor, notificarWhatsAppNuevoProveedor: false}]);
  }

  const productos = new Map();
  for (const x of origen.productos) {
    const y = destino.productos.find(p => p.id === nuevoId(x.id)) ||
      destino.productos.find(p => !vacio(x.codigo) && norm(p.codigo) === norm(x.codigo)) ||
      antiguos(destino.productos).find(p => norm(p.nombre) === norm(x.nombre));
    const propias = (x.marcas || []).map(m => {
      if (!marcas.has(m.marcaId)) throw Error(`${x.nombre}: marca inexistente ${m.marcaId}`);
      return marcas.get(m.marcaId);
    });
    sumar('productos', y);
    if (y) {
      productos.set(x.id, {id: y.id, nombre: y.nombre, categoria: y.categoria});
      const c = completar('productos', x, y, ['unidadMedida', 'categoria', 'origen'], 'documentosAsociados');
      const faltan = propias.filter(m => !(y.marcas || []).some(z => z.marcaId === m.marcaId));
      if (faltan.length) c.poner.marcas = [...(y.marcas || []), ...faltan];
      anotar(c);
      continue;
    }
    if (Object.keys(x.fichasTecnicasPorMarca || {}).length) throw Error(`${x.nombre}: fichas por marca sin copiar`);
    productos.set(x.id, {id: nuevoId(x.id), nombre: x.nombre, categoria: x.categoria});
    crear.push(['productos', nuevoId(x.id), {...comun(x), codigo: x.codigo || '', nombre: x.nombre,
      unidadMedida: x.unidadMedida || '', categoria: x.categoria || '', esPerecedero: x.esPerecedero === true,
      origen: x.origen || 'NACIONAL', marcas: propias,
      fichaTecnica: tiene(x.fichaTecnica) ? adjunto(x.fichaTecnica) : null, fichasTecnicasPorMarca: {},
      documentosAsociados: adjuntos(x.documentosAsociados)}]);
  }

  for (const x of origen.fichas) {
    const prov = proveedores.get(x.proveedorId);
    const prod = productos.get(x.productoId);
    const marca = marcas.get(x.marcaId);
    if (!prov || !prod || (x.marcaId && !marca)) throw Error(`Ficha con referencia rota: ${x.id}`);
    // Una ficha del destino para la misma combinación manda; las copiadas se
    // reconocen por su id, porque el origen puede tener varias presentaciones.
    const y = destino.fichas.find(f => f.id === nuevoId(x.id)) || destino.fichas.find(f =>
      !f.id.startsWith('copia_') && f.proveedorId === prov.id && f.productoId === prod.id &&
      (f.marcaId || '') === (marca?.marcaId || ''));
    sumar('fichas', y);
    if (y) continue;
    crear.push(['fichas', nuevoId(x.id), {...comun(x), proveedorId: prov.id, proveedorNombre: prov.nombre,
      productoId: prod.id, productoNombre: prod.nombre, productoCategoria: prod.categoria || '',
      marcaId: marca?.marcaId || '', marcaNombre: marca?.descripcion || '', presentacion: x.presentacion || '',
      documentoActual: tiene(x.documentoActual) ? adjunto(x.documentoActual) : null,
      documentoAprobado: null, historial: [], creadoPor: autor}]);
  }
  return {crear, cambios, archivos, cuenta, avisos, marcaSeq: seq};
}

function conUrls(v, urls) {
  if (v instanceof Date || v === null || typeof v !== 'object') return v;
  if (Array.isArray(v)) return v.map(x => conUrls(x, urls));
  if (typeof v.copiaDe === 'string') {
    if (!urls.has(v.copiaDe)) throw Error(`Archivo sin copiar: ${v.copiaDe}`);
    return urls.get(v.copiaDe);
  }
  return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, conUrls(x, urls)]));
}

async function ejecutar() {
  const args = process.argv.slice(2);
  const valor = k => (args.find(a => a.startsWith(`--${k}=`)) || '').slice(k.length + 3);
  const [empresaOrigen, empresaDestino, autor] = ['origen', 'destino', 'autor'].map(valor);
  const apply = args.includes('--apply');
  if (!empresaOrigen || !empresaDestino || !autor || empresaOrigen === empresaDestino) {
    throw Error('Indica --origen, --destino (distintos) y --autor.');
  }
  const alias = Object.fromEntries(args.filter(a => a.startsWith('--alias=')).map(a => a.slice(8).split(':')));
  const auth = {Authorization: `Bearer ${await require('./firebase_google_auth.cjs').getGoogleAccessToken()}`};
  async function api(url, body, metodo) {
    const r = await fetch(url, {method: metodo || (body ? 'POST' : 'GET'),
      headers: {...auth, 'Content-Type': 'application/json'},
      body: body && JSON.stringify(body), signal: AbortSignal.timeout(90000)});
    const j = await r.json();
    if (!r.ok) throw Error(`HTTP ${r.status}: ${j.error?.message}`);
    return j;
  }
  const leer = async empresaId => Object.fromEntries(await Promise.all(
    Object.entries(COL).map(async ([tipo, collectionId]) => {
      const rows = await api(`${base}:runQuery`, {structuredQuery: {from: [{collectionId}],
        where: {fieldFilter: {field: {fieldPath: 'empresaId'}, op: 'EQUAL', value: {stringValue: empresaId}}}}});
      return [tipo, rows.filter(r => r.document).map(({document: d}) => ({
        ...decodificar({mapValue: {fields: d.fields}}), id: d.name.split('/').pop(), updateTime: d.updateTime}))];
    })));
  await Promise.all([empresaOrigen, empresaDestino].map(e => api(`${base}/TBL_EMPRESAS/${e}`)));
  const [origen, antes, config] = await Promise.all([leer(empresaOrigen), leer(empresaDestino),
    api(`${base}/TBL_COMPRAS_CONFIG/${empresaDestino}`)]);
  const marcaSeq = Number(config.fields.marcaSeq?.integerValue || 0);
  const pedido = {origen, empresaOrigen, empresaDestino, alias, autor, ahora: new Date()};
  const plan = planear({...pedido, destino: antes, marcaSeq});
  console.log(JSON.stringify({modo: apply ? 'apply' : 'preview', cuenta: plan.cuenta, archivos: plan.archivos.size,
    completados: plan.cambios.map(c => `${c.nombre}: ${[...Object.keys(c.poner), ...Object.keys(c.docs)].join(', ')}`),
    avisos: plan.avisos, marcaSeq: [marcaSeq, plan.marcaSeq]}, null, 1));
  if (!apply || (!plan.crear.length && !plan.cambios.length)) return;

  // Copia dentro de Storage; la huella MD5 debe coincidir con el original.
  const api0 = `https://storage.googleapis.com/storage/v1/b/${bucket}/o/`;
  const urls = new Map();
  const cola = [...plan.archivos];
  await Promise.all(Array.from({length: 12}, async () => {
    for (let par; (par = cola.shift());) {
      const [de, a] = par;
      const fuente = await api(api0 + encodeURIComponent(de));
      const previo = await fetch(api0 + encodeURIComponent(a), {headers: auth});
      let meta = previo.ok ? await previo.json() : null;
      if (!meta) {
        meta = await api(`${api0}${encodeURIComponent(de)}/copyTo/b/${bucket}/o/${encodeURIComponent(a)}?ifGenerationMatch=0`, {
          contentType: fuente.contentType, metadata: {firebaseStorageDownloadTokens: crypto.randomUUID()}});
      }
      if (meta.crc32c !== fuente.crc32c || meta.size !== fuente.size) throw Error(`Copia distinta: ${a}`);
      urls.set(de, `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/${encodeURIComponent(a)}` +
        `?alt=media&token=${meta.metadata.firebaseStorageDownloadTokens}`);
    }
  }));
  console.log(`archivos copiados: ${urls.size}`);
  const sello = [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}];
  const writes = plan.crear.map(([tipo, id, data]) => ({
    update: {name: `${resource}/${COL[tipo]}/${id}`, fields: campos(conUrls(data, urls))},
    currentDocument: {exists: false}, updateTransforms: sello}));
  for (const c of plan.cambios) {
    const docs = Object.keys(c.docs);
    writes.push({update: {name: `${resource}/${COL[c.tipo]}/${c.id}`,
      fields: campos(conUrls({...c.poner, ...(docs.length ? {[c.casilla]: c.docs} : {})}, urls))},
    updateMask: {fieldPaths: [...Object.keys(c.poner), ...docs.map(k => `${c.casilla}.${k}`)]},
    currentDocument: {updateTime: c.updateTime}, updateTransforms: sello});
  }
  if (plan.marcaSeq !== marcaSeq) writes.push({
    update: {name: `${resource}/TBL_COMPRAS_CONFIG/${empresaDestino}`, fields: campos({marcaSeq: plan.marcaSeq})},
    updateMask: {fieldPaths: ['marcaSeq']}, currentDocument: {updateTime: config.updateTime}});
  await api(`${base}:commit`, {writes}); // un solo commit: todo o nada

  const despues = await leer(empresaDestino);
  const queda = planear({...pedido, destino: despues, marcaSeq: plan.marcaSeq});
  if (queda.crear.length || queda.cambios.length) throw Error('La lectura posterior no confirma toda la copia.');
  const tocados = new Set(plan.cambios.map(c => c.id));
  let intactos = 0;
  for (const tipo of Object.keys(COL)) for (const x of antes[tipo]) {
    if (tocados.has(x.id)) continue;
    if (despues[tipo].find(y => y.id === x.id)?.updateTime !== x.updateTime) throw Error(`Cambió un registro previo: ${x.id}`);
    intactos++;
  }
  const dir = path.resolve(__dirname, '../outputs/support');
  fs.mkdirSync(dir, {recursive: true});
  fs.writeFileSync(path.join(dir, `copia_compras_${empresaOrigen}_${empresaDestino}.json`), JSON.stringify({
    fecha: pedido.ahora, cuenta: plan.cuenta, avisos: plan.avisos, creados: plan.crear.map(([t, id]) => `${COL[t]}/${id}`),
    completados: plan.cambios.map(({docs, updateTime, ...c}) => ({...c, docs: Object.keys(docs)})),
    archivos: [...plan.archivos]}, null, 1));
  console.log(JSON.stringify({escritos: writes.length, previosIntactos: intactos}));
}

module.exports = {planear, mismoNit, conUrls};
if (require.main === module) ejecutar().catch(e => { console.error(e.message); process.exitCode = 1; });
