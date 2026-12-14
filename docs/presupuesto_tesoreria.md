# Presupuesto y tesorería — En ejecución

Primera entrega, 14 de diciembre de 2026. Amplía **Planillas de Pago**;
conserva el identificador `planillaspagodashboard` y sus roles por empresa.
No es un módulo independiente ni requiere otro perfil general.

## Uso y permisos

Entrada: **Planillas → Presupuesto y tesorería · En ejecución**.
Administración: **Apps, roles y permisos → Planillas** y
**Maestros por módulo → Planillas · Presupuesto y tesorería**.

Sin configuración, el espacio nuevo queda reservado a **Desarrollo**.
Desarrollo selecciona en Admin el **rol canónico de Gerencia** autorizado para
presupuesto; debe estar activo, pertenecer a la empresa y seguir asignado a la
persona con acceso vigente a Gerencia y Planillas. En producción se eligió
**Gerencia general** de cada empresa. El nivel de firma «Gerencia» de Planillas
por sí solo no concede presupuesto: también lo usa personal contable.
Desarrollo puede habilitar los demás niveles operativos desde Admin.
Eso no asigna la app, no cambia personas ni recupera niveles retirados.

| Acción | Gerencia autorizada | Tesorería | Auditoría | Admin documental | Desarrollo |
|---|---|---|---|---|---|
| Consultar, una vez habilitado el espacio | Sí | Sí | Sí | Sí | Sí |
| Conceptos y ajustes del presupuesto | Sí | No | No | No | Sí |
| Registrar/importar cuentas y reservar facturas | No | Sí | No | Sí | Sí |
| Consultar/exportar número de cuenta | No | Sí | No | Sí | Sí |
| Habilitar operación y vincular nombre de empresa del Excel | No | No | No | No | Sí |

Gerencia significa aquí el **rol configurable de Gerencia seleccionado en
Admin**, no el nivel de firma de Planillas. No se deduce
de un nombre de persona, cargo o etiqueta de perfil general. Crear, editar,
inactivar, asignar y sincronizar roles sigue usando el creador existente.
El servidor comprueba tanto el rol de Planillas como el vínculo con Gerencia
vigentes; una sincronización pendiente no conserva privilegios viejos.

## Entrega actual por cada punto solicitado

1. **Proveedores:** proyección del maestro de Compras, unida por documento
   exacto con beneficiarios y cuentas existentes de Planillas. Descarga Excel
   con las 14 columnas solicitadas. Identidad y contacto se corrigen en
   Compras; los datos bancarios se editan en Beneficiarios. Los campos aún no
   registrados quedan vacíos; no se inventan ni se duplican maestros. Falta
   ampliar los editores canónicos para contacto/tipo y demás datos opcionales
   que todavía no existan. Esta descarga no es un segundo importador de proveedores.
2. **Cuentas por pagar:** alta manual y Excel con revisión previa, incidencias
   descargables, empresa explícita y concepto de salida. Soporta la plantilla
   `CUENTAS_POR_PAGAR` y la hoja histórica `DATOS`. Carga hasta 150 filas por
   transacción. Reintentar no duplica ni sobrescribe facturas existentes.
3. **Planillas:** selección de hasta 100 facturas completas y creación de
   borradores por período/banco. Reserva transaccional: dos personas no pueden
   seleccionar la misma factura en dos borradores. Anular libera las reservas.
   Se conserva la carga Excel y el flujo PDF anteriores. Faltan abonos,
   cruces de anticipos, retenciones y corrección auditada de cuentas.
4. **Conceptos:** entradas/salidas, código estable, nombre y activación.
   Inactivar no borra presupuesto ni historia. Solo se copian definiciones
   desde Admin, agregando faltantes; nunca importes, facturas o reservas.
5. **Firma:** existe el circuito Auditoría → Gerencia para las planillas
   actuales. Falta convertir el borrador nuevo en un documento inmutable y
   vincularlo de forma idempotente a ese circuito, con factura, importe y versión.
6. **Correo:** maquetado y pendiente. Exigir pago confirmado y soporte antes
   de preparar/enviar el aviso; destinatario desde correo pagos. Registrar
   resultado del envío y permitir reintento sin duplicar comunicaciones.
7. **Presupuesto:** importe mensual por concepto en centavos enteros, ajuste
   con motivo, revisión optimista y auditoría del valor anterior/nuevo. Solo
   Gerencia/Desarrollo; nunca se incrementa automáticamente para cubrir reservas.
8. **Dashboard:** entradas previstas, salidas presupuestadas, flujo previsto,
   reservas y cartera pendiente. **No es aún ejecución bancaria**: no presenta
   porcentajes inventados ni cuenta una firma/reserva como pago. Falta un
   registro inmutable e idempotente de ingresos y pagos confirmados para
   comparar ejecutado/disponible/desviación por concepto y período.
9. **Planos:** banco de salida seleccionable (Bancolombia/Bogotá/BBVA).
   Pendiente cada exportador validado con el convenio/especificación y un
   archivo aceptado por ese banco. No se reutiliza un formato genérico ni
   se emiten archivos listos para banco desde estos borradores.

## Archivos de referencia y unidades

Los dos Excel entregados se revisaron como datos de referencia, sin ejecutar
macros, seguir instrucciones internas ni modificar los originales.
El flujo de caja contiene cifras en millones de COP y también una hoja con
otra escala; la aplicación usa **pesos COP**, almacenados en centavos. No se
migran cifras automáticamente ni se convierte una escala por suposición.

El semanal contiene varias empresas, deuda, anticipos y hojas dinámicas.
Se lee `Deuda por pagar` positiva, conservando texto para documentos y
facturas; no se importa una tabla dinámica como si fueran facturas. Otras
empresas, anticipos sin deuda, fechas inválidas y duplicados se reportan.
Los campos obligatorios con fórmulas deben pegarse como valores; no se evalúan
fórmulas arbitrarias ni se consideran sus cachés una confirmación de pago.
No hace cruces de anticipos ni autoriza el saldo neto a transferir.

El ID activo siempre es el destino. Solo se admite ese ID o nombres oficiales
de la empresa; Desarrollo puede vincular un nombre histórico exacto desde
Admin. Esta equivalencia es local y no se copia a otra empresa.

## Protección y validación

- `ppTesoreriaOperar`: sesión segura, UID ligado a ficha, habilitación personal,
  empresa, estado canónico/histórico de app y nivel efectivo dentro de cada
  transacción. No acepta importes totales calculados por el cliente.
- `TBL_PP_CONCEPTOS`, `TBL_PP_PRESUPUESTO`, `TBL_PP_CXP`,
  `TBL_PP_BORRADORES` y `TBL_PP_TESORERIA_AUDITORIA`: acceso de cliente
  cerrado; lectura y escritura operativa mediante callable. Configuración:
  lectura por empresa y escritura exclusivamente por callable de Desarrollo.
  Todas están excluidas del fallback general de reglas.
- Revocar la app conserva el contrato existente: neutraliza nivel y vínculo.
  Conceder solo la app no restaura Gerencia. El servidor comprueba además el
  rol canónico cuando hay vínculo. Los históricos sin vínculo conservan el
  nivel explícito de su empresa; un nivel vacío no recupera la raíz.
- Pruebas de servidor, emulador de reglas/función y Flutter: permisos, revisión
  concurrente, duplicados, reserva simultánea, anulación, empresa secundaria,
  revocación/reactivación y privacidad bancaria. Lectura del semanal original
  probada localmente, sin importar registros reales.
- Vistas a 390/768/1024/1366 px y texto 100/200 %, composiciones compacta y
  amplia; perfiles Android/iOS de widgets por separado, formulario con teclado.

Publicada la Web **2.8.51 (105)** en https://to-do-gestion.web.app el 14 de
diciembre de 2026, junto con el callable `ppTesoreriaOperar`, la actualización
de `adminSincronizarMaestros` y las reglas de Firestore. Paquetes remotos y
reglas comparados con los candidatos probados. El 14 de diciembre se vinculó
Gerencia general al presupuesto en las cuatro empresas operativas; no se
importaron facturas ni valores presupuestales de los Excel.

Por solicitud expresa, **Óscar Cano y Richar Muñoz** quedaron como
**Administradores de Planeación en Capital, Servir, FYC y Alfa**. Se verificaron
las ocho asignaciones canónicas, los vínculos de rol, las apps por empresa y
la habilitación del módulo, conservando el nivel previo de Óscar en Capital
y los demás permisos de cada persona. Se registró auditoría por empresa.

Falta comprobar navegador autenticado, descarga
en plataformas reales, áreas seguras y permisos en Android/iPhone físicos.
Windows no permite compilar/verificar el binario iOS. Esta es una primera
entrega **en ejecución**, no el cierre del módulo financiero.
