const test = require('node:test');
const assert = require('node:assert/strict');
const {validarAnexoPlanilla,validarBorradorAnexos,rutaAnexoPlanilla,MAX_BYTES_ANEXO} = require('../lib/pp_tesoreria_anexos');
const {permisoTesoreria} = require('../lib/pp_tesoreria_policy');
test('anexos: tipo real, nombre, base64 y límite de 5 MB',()=>{
  const b=Buffer.from('%PDF-1.7\nDocumento sintético');
  const a=validarAnexoPlanilla(' Recibo.pdf ',b.toString('base64'));
  assert.equal(a.nombre,'Recibo.pdf');assert.equal(a.tipo,'application/pdf');assert.deepEqual(a.bytes,b);
  assert.equal(a.id,validarAnexoPlanilla('Recibo.pdf',b.toString('base64')).id);
  for(const [n,v] of [['recibo.pdf',''],['../recibo.pdf',b.toString('base64')],['recibo.jpg',b.toString('base64')],['x.pdf','%%%%']]){
    assert.throws(()=>validarAnexoPlanilla(n,v));
  }
  const max=Buffer.alloc(MAX_BYTES_ANEXO,32);b.copy(max);
  assert.equal(validarAnexoPlanilla('max.pdf',max.toString('base64')).bytes.length,MAX_BYTES_ANEXO);
  assert.throws(()=>validarAnexoPlanilla('grande.pdf',Buffer.alloc(MAX_BYTES_ANEXO+1).toString('base64')));
});
test('solo borrador de la empresa activa permite cambiar anexos; Auditoría y Gerencia solo leen',()=>{
  validarBorradorAnexos({empresaId:'A',estado:'borrador'},'A');
  for(const p of [{empresaId:'B',estado:'borrador'},{empresaId:'A',estado:'pagada'},
    {empresaId:'A',estado:'borrador',firmaPlanillaId:'firma'}]) assert.throws(()=>validarBorradorAnexos(p,'A'));
  for(const rol of ['tesoreria','admin_doc','desarrollador'])assert.equal(permisoTesoreria(rol,'subirAnexoPlanilla',true),true);
  for(const rol of ['auditoria','gerencia']){
    assert.equal(permisoTesoreria(rol,'subirAnexoPlanilla',true),false);
    assert.equal(permisoTesoreria(rol,'quitarAnexoPlanilla',true),false);
    assert.equal(permisoTesoreria(rol,'verAnexoPlanilla',true),true);
  }
  assert.equal(rutaAnexoPlanilla('A','p','anexo'),'tesoreria_anexos/A/p/anexo');
  assert.throws(()=>rutaAnexoPlanilla('A','../B','anexo'));
});
