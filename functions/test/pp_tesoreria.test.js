const test = require('node:test');
const assert = require('node:assert/strict');
const p = require('../lib/pp_tesoreria_policy');

const user = (rol) => ({empresaId: 'A', empresas: ['A', 'B'], appsPorEmpresa: true,
  empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: rol}, B: {apps: []}}});

test('presupuesto: solo Gerencia y Desarrollo; el piloto no habilita otros niveles', () => {
  for (const nivel of ['tesoreria', 'auditoria', 'admin_doc', '', 'administrador']) {
    assert.equal(p.permisoTesoreria(nivel, 'guardarPresupuesto', true), false);
  }
  assert.equal(p.permisoTesoreria('gerencia', 'guardarPresupuesto'), false);
  assert.equal(p.permisoTesoreria('gerencia', 'guardarPresupuesto', false, true), true);
  assert.equal(p.permisoTesoreria('desarrollador', 'guardarPresupuesto'), true);
  assert.equal(p.permisoTesoreria('tesoreria', 'importarCuentas'), false);
  assert.equal(p.permisoTesoreria('tesoreria', 'importarCuentas', true), true);
  assert.equal(p.permisoTesoreria('gerencia', 'crearBorrador', true), false);
  assert.equal(p.permisoTesoreria('admin_doc', 'configurar', true), false);
  assert.equal(p.permisoTesoreria('desarrollador', 'registrarPago', true), false);
});

test('firma Gerencia no concede presupuesto: exige el rol canónico autorizado y app de Gerencia', () => {
  const u = user('gerencia');
  const config = {gerenciaRolId: 'A_general'};
  const rol = {empresaId: 'A', type: 'module_role', moduleId: 'gerenciadashboard', enabled: true};
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, rol), false);
  u.empresasDetalle.A.rolGerenciaId = 'A_general';
  u.empresasDetalle.A.apps.push('gerenciadashboard');
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, rol), true);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'B', config, rol), false);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', config, {...rol, enabled: false}), false);
  assert.equal(p.gerenciaPresupuestoVigente(u, 'A', {gerenciaRolId: 'otro'}, rol), false);
});

test('empresa secundaria, rol histórico, revocación, reactivación y cuenta inactiva', () => {
  const u = user('gerencia');
  assert.equal(p.nivelTesoreria(u, 'A'), 'gerencia');
  assert.equal(p.nivelTesoreria(u, 'B'), '');
  assert.equal(p.nivelTesoreria({...u, rolPlanillas: 'gerencia', empresasDetalle: {A: {rolPlanillas: ''}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({empresaId: 'A', rolPlanillas: 'gerencia'}, 'A'), 'gerencia');
  assert.equal(p.nivelTesoreria({...u, activo: false}, 'A'), '');
  assert.equal(p.nivelTesoreria({...u, empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: '', rolPlanillasId: ''}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({...u, empresasDetalle: {A: {apps: [], rolPlanillas: 'gerencia', rolPlanillasId: 'A_ger'}}}, 'A'), '');
  assert.equal(p.nivelTesoreria({desarrollador: true, empresasDetalle: {A: {estadoLaboral: 'inactivo'}}}, 'A'), '');
});

test('app canónica, alias histórico y habilitación coherentes con Home y Admin', () => {
  assert.equal(p.appTesoreriaHabilitada([], 'A'), true);
  assert.equal(p.appTesoreriaHabilitada([{id: 'A_planillas', enabled: false}], 'A'), false);
  assert.equal(p.appTesoreriaHabilitada([{id: 'A_planillas', enabled: false},
    {id: 'A_planillaspagodashboard', enabled: true}], 'A'), true);
  assert.equal(p.appTesoreriaHabilitada([{id: 'viejo', appId: 'planillas', enabled: false, updatedAt: {toMillis: () => 2}},
    {id: 'mas_viejo', appId: 'planillas', enabled: true, updatedAt: {toMillis: () => 1}}], 'A'), false);
});

test('un rol inactivo o cambiado no conserva capacidades antiguas mientras sincroniza', () => {
  const r = {empresaId: 'A', moduleId: 'planillaspagodashboard', type: 'module_role', baseRole: 'gerencia', enabled: true};
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', r), true);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', {...r, enabled: false}), false);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'A', {...r, baseRole: 'auditoria'}), false);
  assert.equal(p.rolConfiguradoVigente('gerencia', 'B', r), false);
});

test('selección múltiple usa saldos del servidor y rechaza duplicados/reservas', () => {
  const cuentas = [{id: '1', estado: 'pendiente', saldoCentavos: 12345}, {id: '2', estado: 'pendiente', saldoCentavos: 1}];
  assert.equal(p.seleccionarCuentas(['1', '2'], cuentas, '2026-12').totalCentavos, 12346);
  assert.throws(() => p.seleccionarCuentas(['1', '1'], cuentas, '2026-12'));
  assert.throws(() => p.seleccionarCuentas(['1'], [{...cuentas[0], borradorId: 'previo'}], '2026-12'));
  assert.throws(() => p.seleccionarCuentas(['3'], cuentas, '2026-12'));
  assert.throws(() => p.centavosTesoreria(1.5));
  assert.throws(() => p.centavosTesoreria(-1));
  assert.throws(() => p.periodoTesoreria('2026-13'));
  assert.equal(p.centavosTesoreria(0, true), 0);
});

test('dígito de verificación DIAN para NIT; cédula y pasaporte llevan 0', () => {
  assert.equal(p.digitoVerificacionNit('800197268'), '4');
  assert.equal(p.digitoVerificacionNit('890903938'), '8');
  assert.equal(p.digitoVerificacionNit('860034313'), '7');
  assert.equal(p.digitoTercero('NIT', '890903938'), '8');
  assert.equal(p.digitoTercero('CC', '1026593398'), '0');
  assert.equal(p.digitoTercero('PA', 'AB12345'), '0');
  assert.throws(() => p.digitoVerificacionNit('900.123.456'));
  assert.equal(p.tipoIdBanco('NIT'), '2');
  assert.equal(p.tipoIdBanco('CC'), '1');
  assert.equal(p.tipoDocumentoDe({tipoId: '2'}), 'NIT');
  assert.equal(p.tipoDocumentoDe({tipoDocumento: 'ce', tipoId: '2'}), 'CE');
});

test('terceros: faltantes para Tesorería y para pagar', () => {
  const completo = {documento: '900123456', razonSocial: 'X SAS', correoPagos: 'pagos@x.co',
    bancoCodigo: '0007', tipoCuenta: '3', numeroCuenta: '123456', direccion: 'Cra 1', telefono: '3001234567'};
  assert.deepEqual(p.faltantesTercero(completo), []);
  assert.deepEqual(p.faltantesTercero({...completo, direccion: ''}, {paraPago: true}), []);
  assert.deepEqual(p.faltantesTercero({...completo, correoPagos: 'malo', bancoCodigo: '0000', tipoCuenta: '9'}),
    ['Correo de pagos', 'Banco', 'Tipo de cuenta']);
  assert.equal(p.codigoBanco('7'), '0007');
  assert.throws(() => p.codigoBanco('0'));
});

test('conceptos: consecutivo por tipo, mayúscula sostenida y sin espacios sobrantes', () => {
  assert.equal(p.siguienteCodigoConcepto('salida', []), 'S01');
  assert.equal(p.siguienteCodigoConcepto('salida', ['S01', 'S09', 'E05', 'PROV', 's10x']), 'S02');
  assert.equal(p.siguienteCodigoConcepto('entrada', ['S01', 'E05']), 'E01');
  assert.equal(p.nombreConcepto('  gastos   de personal '), 'GASTOS DE PERSONAL');
  assert.throws(() => p.nombreConcepto('   '));
});

test('permisos: terceros y planillas para Tesorería; ejecutado también para Gerencia autorizada', () => {
  for (const accion of ['guardarTercero', 'crearPlanilla', 'editarPlanilla', 'anularPlanilla',
    'vincularFirma', 'confirmarPago', 'enviarAvisosPago', 'leerRut']) {
    assert.equal(p.permisoTesoreria('tesoreria', accion, true), true, accion);
    assert.equal(p.permisoTesoreria('auditoria', accion, true), false, accion);
    assert.equal(p.permisoTesoreria('gerencia', accion, true, true), false, accion);
    assert.equal(p.permisoTesoreria('tesoreria', accion, false), false, accion);
  }
  assert.equal(p.permisoTesoreria('tesoreria', 'guardarEjecutado', true), true);
  assert.equal(p.permisoTesoreria('gerencia', 'guardarEjecutado', true, true), true);
  assert.equal(p.permisoTesoreria('auditoria', 'guardarEjecutado', true), false);
  assert.equal(p.permisoTesoreria('tesoreria', 'guardarConcepto', true), false);
});

test('planillas: número sugerido, estados y anulación bloqueada al aprobarse para pago', () => {
  assert.equal(p.siguienteNumeroPlanilla([]), 1);
  assert.equal(p.siguienteNumeroPlanilla([{numero: 4}, {numero: 12}, {numero: 'x'}]), 13);
  assert.equal(p.estadoPlanilla({estado: 'borrador'}), 'borrador');
  assert.equal(p.estadoPlanilla({estado: 'en_firma'}, 'en_revision_auditoria'), 'en_firma');
  assert.equal(p.estadoPlanilla({estado: 'en_firma'}, 'firmada'), 'aprobada_pago');
  assert.equal(p.estadoPlanilla({estado: 'en_firma'}, 'rechazada'), 'rechazada');
  assert.equal(p.estadoPlanilla({estado: 'pagada'}, 'firmada'), 'pagada');
  assert.equal(p.planillaAnulable('borrador'), true);
  assert.equal(p.planillaAnulable('en_firma'), true);
  assert.equal(p.planillaAnulable('aprobada_pago'), false);
  assert.equal(p.planillaAnulable('pagada'), false);
});

test('cartera por edades: negativo o cero es corriente', () => {
  assert.equal(p.edadCartera('2026-12-20', '2026-12-16'), 'CORRIENTE');
  assert.equal(p.edadCartera('2026-12-16', '2026-12-16'), 'CORRIENTE');
  assert.equal(p.edadCartera('2026-12-15', '2026-12-16'), '1-10 DÍAS');
  assert.equal(p.edadCartera('2026-12-05', '2026-12-16'), '11-20 DÍAS');
  assert.equal(p.edadCartera('2026-11-20', '2026-12-16'), '21-30 DÍAS');
  assert.equal(p.edadCartera('2026-11-01', '2026-12-16'), '31-60 DÍAS');
  assert.equal(p.edadCartera('2026-09-10', '2026-12-16'), 'MÁS DE 60 DÍAS');
  assert.equal(p.hoyBogota(new Date('2026-12-17T03:00:00Z')), '2026-12-16');
});

test('presupuesto: firma de Gerencia al corte, entradas y planillas en trámite', () => {
  const conceptos = [{id: 'e', tipo: 'entrada', codigo: 'E01', nombre: 'PAGO CLIENTES'},
    {id: 's', tipo: 'salida', codigo: 'S01', nombre: 'PROVEEDORES'}];
  const presupuesto = [{conceptoId: 'e', periodo: '2026-12', valorCentavos: 1000, ejecutadoCentavos: 400},
    {conceptoId: 's', periodo: '2026-12', valorCentavos: 800, ejecutadoCentavos: 50},
    {conceptoId: 's', periodo: '2026-11', valorCentavos: 9999}];
  const planillas = [
    {estado: 'pagada', fecha: '2026-12-01', fechaPago: '2026-12-10', lineas: [{conceptoId: 's', valorCentavos: 100}]},
    {estado: 'pagada', fecha: '2026-12-01', fechaPago: '2026-12-16', lineas: [{conceptoId: 's', valorCentavos: 70}]},
    {estado: 'en_firma', fecha: '2026-12-12', lineas: [{conceptoId: 's', valorCentavos: 30}]},
    {estado: 'anulada', fecha: '2026-12-12', lineas: [{conceptoId: 's', valorCentavos: 5000}]},
    {estado: 'rechazada', fecha: '2026-12-12', lineas: [{conceptoId: 's', valorCentavos: 5000}]},
    {estado: 'borrador', fecha: '2026-12-12', lineas: [{conceptoId: 's', valorCentavos: 5000}]},
    {estado: 'en_firma', firmaEstado: 'firmada', fecha: '2026-11-28', fechaFirmaGerencia: '2026-12-15',
      lineas: [{conceptoId: 's', valorCentavos: 75}]},
    {estado: 'pagada', fecha: '2026-11-28', fechaFirmaGerencia: '2026-12-10', fechaPago: '2027-01-15',
      lineas: [{conceptoId: 's', valorCentavos: 25}]},
  ];
  const r = p.resumenPresupuesto({periodo: '2026-12', corte: '2026-12-15', conceptos, presupuesto, planillas,
    entradas: [{conceptoId: 'e', fecha: '2026-12-15', valorCentavos: 111},
      {conceptoId: 'e', fecha: '2026-12-16', valorCentavos: 999}]});
  assert.deepEqual(r.entradas, {presupuesto: 1000, ejecutado: 511});
  assert.deepEqual(r.salidas, {presupuesto: 800, ejecutado: 250, reservado: 30});
});

test('aviso de pago y resumen diario: empresa como título y signo pesos', () => {
  const t = require('../lib/pp_tesoreria');
  const m = t.correoAvisoPago({deudor: 'Unión Temporal Alfa', nit: '901579629', tercero: 'GRUPO <X>',
    lineas: [{factura: 'FE780', valorCentavos: 286597900}, {factura: 'FE781', valorCentavos: 247389700}]});
  assert.match(m.asunto, /Unión Temporal Alfa · \$ 5\.339\.876/);
  const aprobacion = t.correoAvisoPago({
    deudor: 'Unión Temporal Alfa', nit: '901579629', tercero: 'GRUPO <X>', porPagar: true,
    lineas: [{factura: 'FE780', valorCentavos: 286597900}],
  });
  assert.match(aprobacion.asunto, /^Aviso para pago/);
  assert.match(aprobacion.texto, /pendiente de confirmación/);
  assert.doesNotMatch(aprobacion.html, /Valor transferido|hemos realizado el pago/);
  assert.match(m.html, /GRUPO &lt;X&gt;/);
  assert.match(m.texto, /pago total de las facturas/);
  const r = {entradas: {presupuesto: 100000, ejecutado: 50000},
    salidas: {presupuesto: 80000, ejecutado: 90000, reservado: 0}};
  const w = t.mensajePresupuestoDiario('Unión Temporal Alfa', '2026-12-15', r, 120000);
  assert.ok(w.startsWith('🏢 *UNIÓN TEMPORAL ALFA*'));
  assert.match(w, /diciembre 2026\* · corte 15\/12\/2026/);
  assert.match(w, /Déficit\*: \$ 400/);
  assert.match(w, /vencidas: \$ 1\.200/);
});

test('RUT: interpreta el texto y lee un PDF comprimido sin librerías externas', async () => {
  const rut = require('../lib/pp_rut');
  const datos = rut.interpretarRut([
    '5. Número de Identificación Tributaria (NIT) 6. DV',
    '9 0 0 1 2 3 4 5 6 - 8',
    '35. Razón social',
    'ALIMENTOS DEL SUR S.A.S.',
    '41. Dirección principal',
    'CR 7 # 12 - 34',
    '42. Correo electrónico PAGOS@ALIMENTOSDELSUR.COM',
    '44. Teléfono 1 3001234567',
  ].join('\n'));
  assert.equal(datos.documento, '900123456');
  assert.equal(datos.dv, '8');
  assert.equal(datos.tipoDocumento, 'NIT');
  assert.equal(datos.razonSocial, 'ALIMENTOS DEL SUR S.A.S.');
  assert.equal(datos.direccion, 'CR 7 # 12 - 34');
  assert.equal(datos.correo, 'pagos@alimentosdelsur.com');
  assert.equal(datos.telefono, '3001234567');
  assert.equal(rut.interpretarRut('NIT 900123456 - 1').documento, '');

  const {PDFDocument, StandardFonts} = require('pdf-lib');
  const doc = await PDFDocument.create();
  const page = doc.addPage();
  const font = await doc.embedFont(StandardFonts.Helvetica);
  page.drawText('35. Razon social', {x: 40, y: 700, size: 10, font});
  page.drawText('COMERCIALIZADORA PUNTO 41 SAS', {x: 40, y: 680, size: 10, font});
  page.drawText('901368212 - 3', {x: 40, y: 660, size: 10, font});
  const leido = rut.leerRutPdf(Buffer.from(await doc.save()));
  assert.equal(leido.textoLeido, true);
  assert.equal(leido.razonSocial, 'COMERCIALIZADORA PUNTO 41 SAS');
  assert.equal(leido.documento, '901368212');
  assert.equal(leido.dv, '3');
});

test('liquidación de línea: abono, retenciones y anticipo; el neto debe quedar positivo', () => {
  const l = p.liquidarLinea({bruto: 1000000, saldo: 1500000,
    retenciones: [{tipo: 'retefuente', valorCentavos: 25000}, {tipo: 'RETEICA', valorCentavos: 9660}], anticipo: 200000});
  assert.equal(l.brutoCentavos, 1000000);
  assert.equal(l.retencionesCentavos, 34660);
  assert.equal(l.anticipoCentavos, 200000);
  assert.equal(l.valorCentavos, 1000000 - 34660 - 200000);
  assert.equal(l.esAbono, true);
  assert.equal(p.liquidarLinea({bruto: 500, saldo: 500}).esAbono, false);
  assert.throws(() => p.liquidarLinea({bruto: 600, saldo: 500}), /superar el saldo/);
  assert.throws(() => p.liquidarLinea({bruto: 500, anticipo: 500}), /Cruzar anticipo/);
  assert.throws(() => p.liquidarLinea({bruto: 500, retenciones: [{tipo: 'IVA', valorCentavos: 1}]}), /Tipo de retención/);
  assert.throws(() => p.liquidarLinea({bruto: 500, retenciones: Array(7).fill({tipo: 'OTRA', valorCentavos: 1})}), /seis/);
});

test('anticipos: disponible descuenta reservas y el cruce va del más antiguo al más reciente', () => {
  const anticipos = [
    {id: 'b', nit: '900', fecha: '2026-11-20', saldoCentavos: 500, reservas: {}},
    {id: 'a', nit: '900', fecha: '2026-10-01', saldoCentavos: 300, reservas: {pl1: 100}},
    {id: 'c', nit: '901', fecha: '2026-09-01', saldoCentavos: 999, reservas: {}},
    {id: 'x', nit: '900', fecha: '2026-01-01', saldoCentavos: 999, estado: 'anulado', reservas: {}},
  ];
  assert.equal(p.disponibleAnticipo(anticipos[1]), 200);
  assert.equal(p.disponibleAnticipo(anticipos[1], 'pl1'), 300);
  const usados = new Map();
  assert.deepEqual(p.asignarAnticipos(anticipos, '900', 450, usados), [
    {id: 'a', valorCentavos: 200}, {id: 'b', valorCentavos: 250}]);
  // Una segunda línea en la misma planilla no reutiliza lo ya asignado.
  assert.deepEqual(p.asignarAnticipos(anticipos, '900', 250, usados), [{id: 'b', valorCentavos: 250}]);
  assert.throws(() => p.asignarAnticipos(anticipos, '900', 1, usados), /no tiene anticipos disponibles/);
  assert.deepEqual(p.asignarAnticipos(anticipos, '900', 0), []);
});

test('borrar datos de prueba: solo Desarrollo, aun con la operación apagada', () => {
  assert.equal(p.permisoTesoreria('desarrollador', 'eliminar', false, false), true);
  for (const nivel of ['tesoreria', 'admin_doc', 'auditoria', 'gerencia']) {
    assert.equal(p.permisoTesoreria(nivel, 'eliminar', true, true), false, nivel);
  }
  assert.deepEqual(p.TIPOS_ELIMINABLES, ['concepto', 'presupuesto', 'cuenta', 'planilla', 'anticipo', 'tercero']);
  for (const accion of ['registrarAnticipo', 'importarAnticipos', 'cruzarAnticipo', 'completarDesdeRut']) {
    assert.equal(p.permisoTesoreria('tesoreria', accion, true), true, accion);
    assert.equal(p.permisoTesoreria('auditoria', accion, true), false, accion);
  }
});

test('aviso de pago con abono, retenciones y anticipo; variables de la plantilla diaria', () => {
  const t = require('../lib/pp_tesoreria');
  const m = t.correoAvisoPago({deudor: 'UT Alfa', nit: '900', tercero: 'UNO',
    lineas: [{factura: 'F1', valorCentavos: 76534000, brutoCentavos: 100000000, retencionesCentavos: 3466000,
      anticipoCentavos: 20000000, esAbono: true}]});
  assert.match(m.html, /Retenciones/);
  assert.match(m.html, /F1 \(abono\)/);
  assert.match(m.texto, /abonos parciales/);
  assert.match(m.texto, /aplicado \$ 1\.000\.000 - retenciones \$ 34\.660 - anticipo \$ 200\.000 = \$ 765\.340/);
  const v = t.variablesPresupuestoDiario('Unión Temporal Alfa', '2026-12-15',
    {entradas: {ejecutado: 1903900000}, salidas: {ejecutado: 2000000000}});
  assert.deepEqual(v, {empresa: 'UNIÓN TEMPORAL ALFA', periodo: 'diciembre 2026', corte: '15/12/2026',
    entradas: '$ 19.039.000', salidas: '$ 20.000.000', resultado: 'Déficit $ 961.000'});
});


test('RUT DIAN: NIT del encabezado, ubicación de residencia y primer teléfono; sin números de otras páginas', () => {
  const {interpretarRut} = require('../lib/pp_rut');
  const cabecera = ['Actualización 0 2', '141239919374', '9 0 0 1 2 3 4 5 6 8',
    'Impuestos de Bogotá 3 2', 'Persona jurídica 1', 'PROVEEDOR DE PRUEBA S.A.S.',
    'COLOMBIA 1 6 9 Bogotá D.C. 1 1 Bogotá, D.C. 0 0 1', 'CARRERA 41 A 38 A 09',
    'proveedor@example.com', '1 1 1 0 0 1 3 5 0 3 7 3 9 7 4 2',
    '4 7 2 9 2 0 2 4 0 7', 'Fecha generación documento PDF: hoy', '901368212 - 3'];
  assert.deepEqual(interpretarRut(cabecera.join('\n')), {tipoDocumento: 'NIT', documento: '900123456', dv: '8',
    razonSocial: 'PROVEEDOR DE PRUEBA S.A.S.', direccion: 'CARRERA 41 A 38 A 09', ciudad: 'Bogotá, D.C.',
    telefono: '3503739742', correo: 'proveedor@example.com'});
  const natural = ['Actualización 0 2', '141239919374', '9 0 0 1 2 3 4 5 6 8',
    'Persona natural o sucesión ilíquida 2 Cédula de Ciudadanía 1 3 9 0 0 1 2 3 4 5 6',
    'COLOMBIA 1 6 9 Santander 6 8 Bucaramanga 0 0 1', 'APELLIDO NOMBRE', 'MI COMERCIO',
    'COLOMBIA 1 6 9 Boyacá 1 5 Duitama 2 3 8', 'CL 9 21 36', 'persona@example.com',
    '3 2 0 2 1 1 6 2 4 2 3 1 1 2 8 2 4 3 3 4'].join('\n');
  const d = interpretarRut(natural);
  assert.equal(d.documento, '900123456'); assert.equal(d.tipoDocumento, 'CC'); assert.equal(d.dv, '0');
  assert.equal(d.razonSocial, 'APELLIDO NOMBRE'); assert.equal(d.ciudad, 'Duitama'); assert.equal(d.telefono, '3202116242');
  assert.equal(interpretarRut('Teléfono 901368212 - 3').documento, '');
  assert.equal(interpretarRut('Formulario 901368212 - 3').documento, '');
});

test('RUT escaneado: ignora imágenes con DecodeParms anidado y metadatos de idioma', () => {
  const {leerRutPdf} = require('../lib/pp_rut');
  const contenido = 'BT (NIT 901368212 - 3 correo@example.com) Tj ET';
  const pdf = Buffer.from('%PDF-1.7\n1 0 obj\n<< /Subtype /Image /DecodeParms << /Predictor 1 >> >>\nstream\n' +
    contenido + '\nendstream\nendobj\n2 0 obj\n<< >>\nstream\n/Lang (es-CO) BT ET /Lang (es-CO)\nendstream\nendobj', 'latin1');
  const d = leerRutPdf(pdf);
  assert.equal(d.textoLeido, false); assert.equal(d.documento, ''); assert.equal(d.correo, '');
});

test('centro de costo: reconoce nombre o código, sin adivinar ni usar inactivos', () => {
  const centros = p.proyectarCentros([
    {id: 'A_1', centroId: '1', codigo: '10', nombre: 'Cómbita'},
    {id: 'A_2', codigo: '20', nombre: 'Picota', enabled: false},
    {id: 'A_3', codigo: '30', nombre: 'Sede Norte'}, {id: 'A_4', codigo: '40', nombre: 'SEDE NORTE'},
  ]);
  assert.equal(p.resolverCentro(' combita ', centros).id, 'A_1');
  assert.equal(p.resolverCentro('10', centros).id, 'A_1');
  assert.equal(p.resolverCentro('Picota', centros), undefined);
  assert.equal(p.resolverCentro('Sede norte', centros), undefined);
  assert.equal(p.resolverCentro('', centros), undefined);
  assert.equal(p.permisoTesoreria('tesoreria', 'asignarCentroCosto', true), true);
  assert.equal(p.permisoTesoreria('auditoria', 'asignarCentroCosto', true), false);
  assert.equal(p.permisoTesoreria('gerencia', 'asignarCentroCosto', true, true), false);
});

test('socio solo consulta el Resumen, también con rol de Gerencia general, y recibe datos mínimos', () => {
  const u = {empresaId: 'A', empresas: ['A'], appsPorEmpresa: true,
    empresasDetalle: {A: {apps: ['planillaspagodashboard'], rolPlanillas: 'socio', rolPlanillasId: 'A_socio'}}};
  assert.equal(p.nivelTesoreria(u, 'A'), 'socio');
  for (const accion of ['cargar', 'resumenPdf']) {
    assert.equal(p.permisoTesoreria('socio', accion, true, true), true);
    assert.equal(p.permisoTesoreria('socio', accion, false, false), false);
  }
  for (const accion of [...p.ACCIONES_OPERACION, 'guardarPresupuesto', 'guardarConcepto', 'guardarEjecutado',
    'registrarEntrada', 'verAnexoPlanilla', 'detalleAvisosFirma', 'configurar', 'eliminar']) {
    assert.equal(p.permisoTesoreria('socio', accion, true, true), false, accion);
  }
  const r = p.proyectarSocio({empresaNombre: 'A', hoy: '2026-12-30', nivel: 'socio', bancos: [{numeroCuenta: '1'}],
    puedeEditarPresupuesto: true, cuentas: [{estado: 'pendiente', saldoCentavos: 5, vencimiento: '2026-12-01',
      nit: '9', proveedorNombre: 'X', factura: 'F'}],
    entradas: [{conceptoId: 'e', fecha: '2026-12-02', valorCentavos: 7, referencia: 'R', observacion: 'O'}],
    borradores: [{id: 'b', estadoVisible: 'pagada', fecha: '2026-12-01', firmaPlanillaId: 'f', bancoEmisor: {numeroCuenta: '1'},
      lineas: [{conceptoId: 's', valorCentavos: 3, nit: '9', terceroNombre: 'X'}]}]});
  assert.deepEqual(r.cuentas, [{estado: 'pendiente', saldoCentavos: 5, vencimiento: '2026-12-01'}]);
  assert.deepEqual(r.entradas, [{conceptoId: 'e', fecha: '2026-12-02', valorCentavos: 7}]);
  assert.deepEqual(r.borradores, [{estadoVisible: 'pagada', fecha: '2026-12-01', lineas: [{conceptoId: 's', valorCentavos: 3}]}]);
  assert.equal(r.puedeEditarPresupuesto, false);
  assert.ok(!('bancos' in r) && !('terceros' in r));
});
