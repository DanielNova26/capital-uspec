# Geocoding: contención del consumo del 18 de noviembre de 2026

## Ajuste aprobado y recuperación verificada: 30 de noviembre, 19:05 Bogotá

- Correo de Czarmaine, Escalation Manager, a las **16:56** en el hilo
  **78176290** (menciona seguimiento **78178317**): crédito de **COP 474.615**
  aprobado y procesado por el consumo de Geocoding reclamado. El saldo restante
  corresponde a otros consumos de GCP. Reactivación temporal hasta el **7 de
  diciembre de 2026, 14:12:52 Bogotá** (11:12:52 PST). Solicita actualizar el
  medio de pago antes del **6 de diciembre** para evitar otra interrupción.
- Correo de Arianne a las **18:32**, caso original **77760956**: confirma el
  mismo crédito, señala 24–48 horas para reflejarse y cuenta abierta/activa.
  El aviso automático de las **18:33** marca ese caso resuelto. El adicional
  78176290 ya tuvo aviso de cierre a las 17:03. La aprobación es de una sola
  cortesía y no cubre otros consumos ni los futuros.
- **Historial de transacciones comprobado**: noviembre muestra cargos de
  **COP 506.044**, ajuste de servicio del 30 por **−COP 474.615** y saldo final
  **COP 31.429**. El crédito ya está visible, aunque el correo indique posible
  propagación. No confundir costo bruto del proyecto con saldo por pagar.
- Verificación independiente **19:05:38 Bogotá**: Billing HTTP 200,
  `open: true`; lectura de Firestore HTTP 200; listado GCS y metadatos de
  objeto existente por Firebase Storage HTTP 200 (antes 402). Se confirma
  recuperación técnica de esas lecturas; siguen pendientes un inicio de
  sesión y una carga/registro reales en Web, Android e iOS. No se hicieron
  pagos ni cambios de tarjeta, permisos, aplicación o datos de producción.
- Evidencias privadas ignoradas: `outputs/support/ajuste-aprobado-correo-2026-11-30.txt`,
  `escalacion-respuesta-correo-2026-11-30.txt`,
  `ajuste-y-saldo-confirmados-2026-11-30.json` y
  `recuperacion-verificada-2026-11-30.json` en el mismo directorio.

## Nueva suspensión confirmada: 30 de noviembre de 2026

Daniel informa nueva suspensión y caída de la app. En el buzón del proyecto,
Google notificó la suspensión de `0170D4-92CFCA-FB33BD` el **30 a las 10:21
Bogotá**, por cargos pendientes o información de pago no válida, con la misma
advertencia de posible cancelación tras 14 días. Hay avisos previos del 26.
La última respuesta del ajuste es un correo de **Arianne Shiela del 25 a las
19:25**: cuenta activa en ese momento y ajuste todavía en revisión para
aprobación, sin crédito ni decisión comunicados. La consola conserva el caso
**77760956** abierto, atención de Google en curso y prioridad **P3**; dirige
las respuestas al correo, sin opción visible de editar prioridad.

Comprobación técnica del 30 a las **13:20–13:21 Bogotá**:

- Cloud Billing: HTTP 200 y **`open: false`**.
- Firebase Storage, metadatos de un objeto existente: **HTTP 402**, cuenta
  propietaria deshabilitada en estado `delinquent`.
- Una lectura existente de Firestore devuelve HTTP 200; no prueba recuperación
  de los servicios afectados. El vínculo del proyecto aún informa
  `billingEnabled: true`, pero tampoco desmiente la suspensión de la cuenta.
- El bucket y su listado por GCS administrativo devuelven HTTP 200 y el
  agente de reglas conserva su rol. La función de acceso figura ACTIVE,
  sin ejecuciones en la última hora consultada; no valida un ingreso real.

La consola de pagos muestra **saldo COP 505.788** y transacción rechazada en
el medio principal. No hay reapertura directa visible en Administración de
cuentas; solo el aviso de cuenta vencida/información de pago no válida. No se
ejecutó ningún pago ni se cambió la forma de pago. El ajuste reclamado sigue
siendo COP 474.615,40; no se interpreta la diferencia como un acuerdo aprobado.

Enviado seguimiento urgente al hilo **77760956**, confirmado por Gmail a las
**13:21 Bogotá**. Cita las confirmaciones de continuidad de Jocelyn (23) y
Jonathan (25, caso 78010643), pide reapertura y restauración verificadas,
escalación a equipo responsable/supervisor por otra suspensión antes de la
decisión, protección de continuidad, condiciones explícitas y fecha de
decisión del ajuste. Se identifica como Codex asistiendo al administrador y no
autoriza pagos. Se abrió también atención humana de Cloud Billing para
coordinar la reactivación con Maps: **Mark Anthony**, asignado a las **13:27**,
recibe las pruebas y la solicitud de reactivar, coordinar la excepción previa,
escalar a equipo responsable/supervisor y revisar prioridad. Todavía no se
confirma reactivación ni recuperación de la app. Mark confirma el caso
original activo/en revisión y anuncia transferencia al equipo dedicado,
pidiendo **5–10 minutos para preparar esa transferencia**, no como plazo
confirmado de restauración. Se acepta esperar en línea y se pide trasladar
las pruebas de la nueva suspensión y de la continuidad aprobada.
El acuse de correo identifica la solicitud adicional de hoy como
**78176290**, creada a las **13:26**. Búsqueda dirigida en todos los buzones,
incluidos mensajes archivados, del caso/cuenta desde el 25: no aparece una
decisión posterior al correo de Arianne del 25. Revisión independiente de
las **13:35**: Billing continúa cerrado y Firebase Storage sigue en 402;
se informa al agente y se pide estado de la transferencia.
Transferencia completada a **Vincent Angelo, Maps Support**, a las **13:42
Bogotá**. Recibe de nuevo la suspensión confirmada, el estado pendiente del
ajuste, las confirmaciones previas y la solicitud de restauración inmediata,
coordinación con equipo/supervisor, continuidad efectiva con duración y
condiciones, explicación de la reincidencia y revisión de prioridad.

**Respuesta de Vincent y reconexión:** explica que las reaperturas temporales
usan intervalos fijos del sistema, no una retención indefinida; al vencer el
intervalo con el ajuste aún pendiente, el sistema devuelve la cuenta al
estado de morosidad. Esto limita la continuidad que se había asegurado el 25.
Confirma que **78176290 está en P2 High Impact / S2 Production Service
Impaired**; no equivale a cambiar la prioridad del caso original observado
como P3. Anuncia solicitud urgente de reapertura al backend, revisión
prioritaria del ajuste y posibilidad de escalación a supervisor por correo.
El ajuste sigue sujeto a aprobación; informa 7–10 días hábiles o más para
revisiones por etapas, sin fecha de decisión concreta.

El control de Chrome se interrumpió antes de confirmar el envío de un nuevo
mensaje; quedó un borrador parcial, no se interpretó como enviado. Daniel
aportó la respuesta completa y pidió reconectar. Retomado el mismo chat,
eliminado el borrador incompleto y verificados los nuevos mensajes enviados:
aceptación de la escalación, solicitud de confirmación/referencia del pedido
urgente y plazo de restauración, vencimiento exacto con zona horaria,
condiciones y responsable de monitorizar/renovar la excepción antes de
vencer mientras el caso original no se resuelva, con constancia por correo.
También se pidió distinguir la afirmación de Vincent de no autorizar pagos
sin consentimiento de una pausa real de los reintentos automáticos de
Collections, que el 23 se habían declarado imposibles de detener. No se
presenta esa frase como garantía de que los cobros automáticos estén pausados.
Comprobación independiente a las **13:55 Bogotá**: Billing sigue en
`open: false` y Storage en **402**. La solicitud anunciada no se interpreta
todavía como aprobación o recuperación.

**Escalación confirmada:** tras pedir confirmación operativa, Vincent indica
que el caso ya está escalado y que el equipo de escalación responderá por
correo **dentro de 24 horas**. No da una hora de restauración ni confirma que
la reapertura esté aprobada. Se pregunta expresamente si ese plazo corresponde
solo a la respuesta por correo o también a la aprobación de reapertura, y se
solicita tramitar la restauración urgente mientras se espera, por separado de
la revisión del ajuste y del correo del supervisor. Las preguntas sobre
vencimiento de una nueva excepción, responsable de renovación y reintentos
automáticos siguen sin respuesta concreta.
Ante esa petición, Vincent acepta **consultar al backend en ese momento para
pedir la reactivación temporal**, solicita 3–5 minutos y se confirma que
seguimos en línea. Ese intervalo corresponde a la consulta, no a una
restauración ya aprobada. La última verificación, a las **14:01 Bogotá**,
sigue devolviendo cuenta cerrada y Storage 402.

Evidencias privadas ignoradas en `outputs/support/`: `estado-firebase-2026-11-30.json`,
`storage-verificado-2026-11-30.json`, `acceso-verificado-2026-11-30.json`,
`saldo-verificado-2026-11-30.json` y `escalacion-enviada-2026-11-30.txt`.
No se cambiaron aplicación, reglas, IAM, cuotas, claves ni datos operativos.

## Seguimiento del 25 de noviembre de 2026

Daniel informa nueva caída y solicita revisar correos, pedir recuperación si
hay restricciones y precisar cuánto dura la reactivación. Después aclara que
falla la carga de archivos. El pantallazo posterior de Milena en Alfa muestra
`cloud_firestore/permission-denied` al crear un formato en Biblioteca
documental (reportado desde SST), sin aviso de suspensión. Se reproduce el
rechazo del lote padre/primera versión y se corrige a `getAfter()` la
comprobación del padre en la regla de creación de versiones. Once pruebas
pasan después de corregir; antes fallaban las dos creaciones iniciales. La
corrección está publicada en producción (ruleset
`e51a26f6-baaa-4f7c-b8f7-58ab34129dea`); Daniel indica que probarán el reintento
real de Milena después, por lo que la validación funcional permanece pendiente.
El segundo reporte, actas de Popayán, todavía necesita su pantallazo/mensaje;
no se atribuye automáticamente a esta misma causa. Detalle en `MEJORAS.md`.

Comprobaciones de solo lectura a las **16:04 Bogotá**: Billing devuelve
`open: true`, lectura de un documento existente de Firestore HTTP 200 y función
`authIniciarSesion` ACTIVE. Sus dos ejecuciones más recientes de la última hora
terminan HTTP 200; no demuestra una sesión actual de Daniel. La web pública
carga la pantalla de acceso, sin introducir credenciales.

A las **16:10 Bogotá**, el proyecto conserva `billingEnabled: true`, vinculado
a `0170D4-92CFCA-FB33BD`. El bucket operativo responde HTTP 200 en metadatos,
listado mínimo y metadatos de un objeto por Firebase Storage; su vínculo a
Firebase existe y el agente de Storage conserva
`roles/firebaserules.firestoreServiceAgent`. La consulta final de errores de
Storage de las últimas 24 horas devuelve HTTP 200 sin entradas (la consulta
anterior había devuelto 429 y no se interpretó como ausencia de errores).
Estas lecturas administrativas **no validan una subida ni los permisos de la
sesión afectada**. No se confirma una nueva suspensión ni se declara resuelto
el fallo de archivos.

Revisado el buzón del proyecto, no la otra cuenta personal conectada al
conector. La búsqueda del caso, cuenta y suspensiones desde el 23 solo
encuentra los mensajes conocidos: última respuesta del ajuste del 23,
transcripts, alta del caso adicional **77921536** y suspensión del 22. No se
encontró una nueva decisión ni un nuevo aviso de suspensión en esa búsqueda.
El correo de actualización legal de Cloud se refiere a condiciones de 2027,
no constituye una suspensión ni se aceptaron términos.

Con autorización de Daniel, enviado seguimiento al hilo original
**77760956** a las **16:07 Bogotá**; Gmail muestra el mensaje enviado. Explica
la caída reportada y las comprobaciones positivas, sin afirmar una suspensión
no verificada. Solicita revisar restricciones y reactivar si corresponde,
confirmar continuidad hasta la decisión final o fecha/hora/zona exactas de
vencimiento, condiciones y aviso previo, además del estado/plazo del ajuste.
No autoriza pagos. También iniciada atención humana de Cloud Billing:
**Mohammed Abdul**, asignado a las **16:12 Bogotá**, recibe la misma consulta
y pide 5–10 minutos para revisar la cuenta y los casos anteriores.
Tras revisarlos, transfiere a **Jonathan de Maps**, asignado a las
**16:18 Bogotá**, porque no dispone de herramientas del consumo de Maps.
Jonathan recibe la consulta de duración y estado del ajuste; se aclara que el
pantallazo recibido apunta a permisos de Firestore y se está corrigiendo por
separado, sin afirmar una nueva suspensión.

**Nueva confirmación expresa de continuidad:** Jonathan responde por escrito
a la pregunta de si la reactivación dura hasta la decisión final del ajuste:
**sí**; añade que por ahora no hay ninguna gestión que hacer porque durará
hasta esa decisión. No comunica un vencimiento anterior de calendario ni
aprueba un crédito. Se pidió incorporar esta confirmación al caso original
`77760956`, enviarla por correo al administrador y confirmar si sigue vigente
la estimación de 5–10 días hábiles comunicada el 23. El acuse de Google
identifica el chat adicional de hoy como **78010643**, abierto a las 16:12.
Constancia privada: `outputs/support/google-confirma-continuidad-2026-11-25.jpg`
y `chat-continuidad-2026-11-25.txt`.

**Estado económico comunicado por Jonathan:** el equipo interno suele tardar
**7–10 días hábiles** investigando y todavía no tiene novedades del caso
`77760956`. Es una estimación habitual, no una fecha garantizada ni aprobación
del crédito. No precisó desde qué fecha la cuenta; se pidió aclararlo en el
correo de seguimiento, junto a la confirmación y el transcript. Se agradeció
y se solicitó conservar abierto el caso original, pudiendo cerrar solamente
la consulta adicional de hoy tras registrar la confirmación. No se interpreta
que ya hayan aplicado un ajuste, detenido cobros automáticos o garantizado
disponibilidad de todos los módulos. Otra evidencia privada:
`outputs/support/google-estado-ajuste-2026-11-25.jpg`.

Evidencias privadas ignoradas: `outputs/support/estado-firebase-2026-11-25.json`,
`acceso-verificado-2026-11-25.json`, `storage-verificado-2026-11-25.json` y
`seguimiento-enviado-2026-11-25.txt`. Se publicó únicamente la corrección de
reglas documentales indicada arriba; no se cambiaron cuotas, credenciales,
métodos de pago ni datos operativos.

## Última respuesta revisada: 24 de noviembre de 2026

Daniel aportó un PDF de 11 páginas con un correo de Google Cloud Support,
firmado por **Arianne Shiela**, fechado el **23 de noviembre** y referido al
caso **77760956**. La primera página contiene el mensaje nuevo: confirma que
remitió la solicitud al equipo interno el **19 de noviembre**, que aún no
recibe su respuesta y que informará cuando tenga novedades.

El correo no comunica aprobación ni rechazo del ajuste, importe concedido,
crédito aplicado, nueva fecha de decisión o documentación adicional requerida.
Tampoco anuncia otra suspensión ni revoca expresamente la continuidad
confirmada en el chat del 23. Esto describe el contenido del documento; no se
realizó una nueva auditoría de Cloud ni se deduce disponibilidad actual solo
de ese correo. El seguimiento del 23 y el transcript del 18 que aparecen
citados después pertenecen al historial, no son nuevas decisiones.

Fuente: `C:/Users/LENOVO/Downloads/Respuesta.pdf`; páginas renderizadas para
revisión en `outputs/support/respuesta-2026-11-24/`, ignoradas por Git. Solo se
leyó y documentó la respuesta; no se enviaron mensajes ni se hicieron pagos
o cambios en servicios.

Proyecto: `integra360-94704` (379551786878).

## Evidencia

- Cloud Billing registra COP 474.615,40 de Geocoding API para el 1–18 de noviembre; el gráfico concentra el cargo el 15 de noviembre. Es consumo registrado, no el pronóstico ni una confirmación de débito bancario.
- Google Maps Metrics registra 40.002 solicitudes en los siete días anteriores a la revisión, asociadas a «Clave de API 1», mediante Web Service.
- Esa clave coincidía con la que estaba en el HTML público y en Android/iOS. Permitía 31 APIs, sin restricción de aplicaciones. Las tres funciones de Rutas y Lugares también la utilizaban.
- La exposición permitía uso externo. No se ha confirmado quién originó las consultas; no afirmar que hubo un ataque sin evidencia adicional.

## Cambios aplicados en Google Cloud

- Geocoding deshabilitado. Las cuotas diarias de v3 y de los cuatro métodos v4 quedaron en cero, incluso si alguien vuelve a habilitar el servicio.
- Se deshabilitaron además Elevation, Geolocation, Embed, Maps Platform Datasets, Places antigua, Roads, Static Maps, Street View Publish y Time Zone: no se usan en los flujos actuales revisados.
- Web: clave nueva, restringida a los dominios de Hosting del proyecto, los dominios propios y localhost; permite únicamente Maps JavaScript y Directions.
- Android: clave nueva, solo Maps SDK for Android, restringida a `com.todogestion.app` y las tres huellas obtenidas de Google Play, la firma local de distribución y la firma debug.
- iOS: clave nueva, solo Maps SDK for iOS, restringida a `com.capitaluspec.gestionapp`.
- Servidor: `movilidad-backend`, solo Routes y Places (New). `rutasMovilidadMedirAhora`, `rutasMovilidadTick` y `visitasBuscarLugar` se actualizaron y están activas con esa clave privada. Los documentos de configuración por empresa revisados no contenían claves de Google.
- La clave antigua quedó inicialmente solo para SDK Android/iOS. En la revisión del caso, Jason señaló que aún faltaba una restricción de aplicación. **Con autorización expresa de Daniel, se restringió a Android (`com.todogestion.app` y sus cinco firmas verificadas) y se retiró iOS**; nombre actual `maps-legacy-android-restringida`. Las versiones antiguas de iPhone dejan de cargar mapas hasta actualizar a una compilación con la clave iOS nueva. No se modificaron las claves de Firebase ni los permisos de negocio. Su retirada definitiva depende de sustituir las versiones Android antiguas.
- Configuración privada conservada en `functions/.env`, ignorada por Git; no imprimir ni versionar su contenido.

## Cuotas diarias del proyecto

| Servicio y operación | Límite |
| --- | ---: |
| Geocoding, todos los métodos | 0 |
| Maps JavaScript, Map loads | 250 |
| Directions, Requests | 100 |
| Routes, ComputeRoutes | 100 |
| Places (New), SearchText | 20 |
| SDK Android, cargas básicas de mapa | 1.000 |
| SDK iOS, cargas básicas de mapa | 1.000 |
| SDK Android/iOS, Street View y cargas de mapas de pago | 0 |
| Resto de operaciones con cuota diaria de esos servicios | 0 |

Las cuotas se comparten entre empresas y se restablecen según el horario de Google. Al agotarlas, la operación de mapas correspondiente puede dejar de responder durante el resto del día. No aumentar límites sin revisar el consumo real y la tarifa del SKU. Estas cuotas contienen Maps; no sustituyen el control de otros servicios de Firebase/Cloud. No borran los cargos previos.

## Verificación y prevención

`node tool/verificar_claves_maps.cjs --cloud --build` consulta las restricciones reales, contrasta las claves de las fuentes, revisa las tres funciones, comprueba la deshabilitación de servicios y los límites diarios. Es de solo lectura y no imprime claves. El predeploy de Hosting ejecuta esta auditoría para impedir publicar una configuración que se haya abierto de nuevo.

Web 2.8.38+92 publicada. HTML y versión coinciden por SHA-256 en `to-do-gestion.web.app` y `to-do-gestion.com`; la pantalla de acceso carga. La revisión no inició sesión ni ejecutó cálculos operativos. No se verificaron mapas en Android/iOS físicos; iOS necesita compilación y publicación desde macOS. Las versiones Android instaladas conservan el SDK con la clave histórica restringida; se autorizó bloquear mapas de las versiones iOS antiguas hasta actualizarlas.

Android 2.8.38+92 compilado en `outputs/android/to-do-gestion-2.8.38-92.aab`. Bundletool valida el paquete y Jarsigner confirma la firma; el certificado coincide con la firma local de distribución. El manifiesto del AAB contiene la nueva clave restringida de Android. SHA-256: `bee234e596aaf7766188432d3c7c88a4f6511a15db182a344b946de299c3bca8`. El archivo está listo; no se subió a Play Console ni se alteró la versión 91 que ya estaba pendiente de publicar.

## Solicitud de revisión del cargo: caso 77760956

Solicitud enviada el 18 de noviembre de 2026 por Asistencia de Google Maps Platform, como problema de facturación P3, por COP 474.615,40. [Caso 77760956](https://console.cloud.google.com/google/maps-apis/support/cases/detail/77760956?project=integra360-94704). El chat fue asignado a April; se pidió investigar el origen, un ajuste completo (crédito si está pendiente o devolución si ya se pagó) y revisar si se puede suspender la cobranza mientras investigan. No se enviaron claves ni archivos `.env`.

Se presentó en inglés una versión de este texto, con las medidas verificadas y el dato adicional del administrador de que el volumen del domingo no corresponde a su actividad normal:

> Solicito revisar un cargo inesperado de COP 474.615,40 en Geocoding API del proyecto integra360-94704, concentrado el 15 de noviembre de 2026. La revisión del 18 de noviembre encontró 40.002 solicitudes durante los últimos siete días y una clave pública sin restricción de aplicaciones que permitía Geocoding. No hemos podido confirmar el origen del tráfico. Hemos deshabilitado Geocoding, fijado en cero sus cuotas diarias, retirado las APIs de pago de la clave expuesta, separado y restringido las claves de las plataformas, migrado el servidor a una clave privada y limitado las APIs necesarias. Solicitamos investigar el tráfico y evaluar un ajuste o crédito excepcional por este incidente. Podemos aportar el informe de facturación y las métricas, sin revelar credenciales.

El ajuste depende de Google. El caso está enviado y en atención; todavía no hay devolución ni crédito aprobados, ni confirmación de suspensión del cobro.

El historial de transacciones de Google consultado durante el chat muestra un intento de cobro de umbral de COP 450.000 el 15 de noviembre rechazado, con importe de transacción COP 0; el saldo total pendiente mostrado es COP 498.178, que incluye otros servicios. Se informó al agente y se mantuvo la solicitud limitada al importe de Geocoding de COP 474.615,40. La agente April confirmó la fecha del consumo y transfirió el caso a Jason para investigar la actividad antes de devolver la solicitud de ajuste a Facturación.

También se comunicó a Jason la declaración del administrador de que llevaban varios meses utilizando mapas sin un cargo comparable y que el volumen del domingo no corresponde al número de usuarios ni al uso normal. Se pidió contrastar meses anteriores y documentar posibles indicadores de llamadas externas o automatizadas. Son declaraciones del administrador y una solicitud de investigación; todavía no existe una conclusión técnica sobre el origen.

Después se contrastó directamente el informe de Cloud Billing, con el mismo filtro de Geocoding API: del 1 de enero al 31 de octubre de 2026 muestra COP 0,00 y «No hay resultados para mostrar». Se comunicó al especialista como antecedente verificado, comparado con COP 474.615,40 de noviembre. Constancia local: `outputs/support/geocoding-enero-octubre-2026-cero.jpg`.

Jason comunicó que su investigación interna detectó un pico de **40.006 solicitudes**, origen **Filipinas** y **33 % de duplicación**. Daniel confirmó expresamente que no reconoce ningún uso autorizado desde Filipinas; se trasladó esa confirmación a Jason y se pidió documentar el hallazgo como posible uso no autorizado de la clave, devolver el caso a Facturación y recomendar el crédito completo. El dato de 40.006 corresponde al análisis interno del soporte; el primer dato de 40.002 corresponde a la ventana de métricas consultada inicialmente.

Tras cerrar la restricción de aplicación de la clave histórica con autorización de Daniel, Jason confirmó en el chat que verificó la configuración aplicada. Se respondieron las preguntas de Facturación sobre el propósito interno de la app, el uso de Maps y la exposición pública anterior de la clave. Se solicitó devolver el caso a Facturación para decidir el crédito completo, confirmar el plazo y responder sobre la suspensión de reintentos de cobro.

Jason indicó después que ya dispone de toda la información y que, al considerar el uso inesperado e involuntario, enviará el caso a Facturación para una revisión de ajuste de cortesía por única vez. Aclaró que cualquier ajuste requiere aprobación final de Facturación; aún no confirmó importe aprobado, aplicación del crédito ni suspensión de cobranza.

En esta revisión adicional se detectaron y bloquearon también las cuotas de Street View y cargas de mapas de pago de ambos SDK móviles. Las cargas básicas quedan limitadas a 1.000 por día y plataforma. La app revisada no utiliza Street View ni Cloud Map IDs. Esto cierra operaciones de pago que aún permitían las APIs de SDK en la clave histórica; no cambia el bloqueo de Geocoding ya aplicado. La auditoría exige ahora también el paquete y las firmas Android en la clave histórica, además de su única API permitida.

## Seguimiento del 23 de noviembre: suspensión y caída de producción

Google notificó el **22 de noviembre a las 14:23 Bogotá** la suspensión de la
cuenta `0170D4-92CFCA-FB33BD` por cargos pendientes o datos de pago no válidos.
El aviso advierte que, si no se resuelve en 14 días, puede cancelar la cuenta
y los proyectos o servicios relacionados. El 23 la consola muestra
**COP 500.898 de saldo**, con transacción de tarjeta rechazada. La API de
Billing devuelve `open: false`. El proyecto conserva su vinculación; las
124 funciones figuran ACTIVE y la portada Web responde HTTP 200. Esas
respuestas no prueban que los servicios de negocio funcionen: Daniel informa
que toda la operación está caída.

El caso Maps **77760956** sigue «Atención al cliente de Google en curso».
En el buzón correcto `desarrollo.software.it.2025@gmail.com`, una búsqueda
`in:anywhere 77760956` encontró solo el transcript del chat del 18. El buzón
del conector Gmail corresponde a otra cuenta y no permite descartar respuestas
en la cuenta del proyecto; por eso se consultó esta última directamente.

La parte final del transcript, no incluida en el resumen técnico inicial,
identifica a **Arianne Shiela** como agente de Facturación tras Jason.
Confirmó el traslado a revisión interna, indicó un plazo habitual de
24–48 horas **o más**, advirtió que el ajuste podría no cubrir el total y
explicó que no tenía herramientas para pausar los intentos de Collections.
No había aprobado un crédito ni suspendido la cobranza.

Con autorización expresa de Daniel se respondió al mismo hilo de Google
Cloud Support el **23 a las 09:45 Bogotá**, solicitando decisión urgente del
ajuste, revisión de la prioridad P3 por caída total de producción, revisión de
reapertura temporal/pausa del importe disputado y las condiciones de
recuperación si requieren pago. Gmail confirmó el envío. La comunicación se
identifica como Codex asistiendo al administrador; no autoriza cargos.

Se abrió también atención humana de Cloud Billing: **Sravani** confirmó que
la cuenta estaba cerrada y que el ajuste seguía pendiente, y transfirió la
conversación a **Jocelyn**, de Maps, a las **09:59 Bogotá**.

Daniel pidió plantear el pago de los demás servicios sin pagar el consumo
disputado. Se solicitó a Google separar o dejar en espera los
**COP 474.615,40 de Geocoding**, confirmar el importe legítimo restante y
evaluar reactivar Firebase pagando solo ese resto. La diferencia aritmética
respecto del saldo mostrado es **COP 26.282,60**, pero no es una liquidación
confirmada ni prueba que ese pago baste para reactivar. Tras revisar la cuenta,
Jocelyn confirmó que el ajuste sigue pendiente del equipo interno. Solicitó al
equipo especializado mantener el proyecto funcionando mientras revisan el
ajuste y pidió **5–10 minutos para solicitar la reactivación**. Se confirmó
que esperamos esa excepción, sin autorizar el cobro del importe disputado.

**Reactivación aprobada:** Jocelyn confirmó que la solicitud fue aprobada.
La API de Billing pasó de `open: false` a **`open: true`**, comprobado
independientemente a las **10:19 Bogotá**. Dijo que contactaría a quien lleva
el ajuste para monitorizar el caso y mantener el proyecto funcionando durante
la revisión. No se ejecutó ningún pago ni se modificaron métodos de pago.
No consta todavía aceptación del acuerdo de pago separado, crédito ni pausa
de cobranza. Se pidieron por escrito la duración de la excepción, la situación
de los reintentos de cobro y el plazo de la decisión económica.

**Recuperación inicial todavía incompleta:** a las 10:23–10:24, la cuenta
está abierta y el proyecto tiene `billingEnabled: true`, ligado a la misma
cuenta; Firebase muestra plan Blaze. Sin embargo, lecturas mínimas de Firestore
siguen devolviendo HTTP 429 `RESOURCE_EXHAUSTED`, «Quota exceeded».
Una respuesta aislada 404 de un documento inexistente no se consideró prueba
de recuperación; la consulta siguiente volvió a devolver 429.
La consola muestra 81 k lecturas del día frente al tramo gratuito de 50 k.
Service Usage devuelve los límites gratuitos predeterminados sin overrides
de consumidor/administrador. Se pidió a Jocelyn verificar la propagación de
la habilitación de pago y confirmar el plazo o acción necesarios; no se
aumentaron cuotas ni se cambió el plan. Una cuenta abierta por sí sola no
demuestra que la operación de la app esté recuperada.

**Recuperación final comprobada:** a las **10:30 Bogotá** una consulta de
configuración y la lectura de un documento existente volvieron a responder
HTTP 200. Inicialmente persistió 429 en la búsqueda de un documento
inexistente. A las **10:38** la verificación completa devuelve cuenta abierta,
consulta HTTP 200 con un documento, lectura de ese documento HTTP 200 y
404 normal en el documento inexistente, sin el error de cuota. No se aumentó
ningún límite ni se cambió la aplicación. Daniel confirmó expresamente:
«Ya pude entrar». No se probaron por separado todos los módulos ni las tres
plataformas físicas. Se realizó una sola prueba controlada de rechazo de
usuario ficticio: 403 `PERMISSION_DENIED`, «Usuario o contraseña incorrectos»,
sin crear sesión; solo se produjo el rastro técnico del intento fallido. No
se pidieron ni cambiaron contraseñas de personas reales. No se envió un nuevo
caso técnico de Firebase, ya que la recuperación se comprobó durante el chat.

**Condiciones económicas al cierre:** Jocelyn comunicó un nuevo plazo de
**5–10 días hábiles, contados desde el 23 de noviembre**, por alta cantidad
de casos. El importe del ajuste sigue pendiente de revisión; no se aprobó
un crédito total ni el acuerdo de pagar solo el resto. Aclaró que los intentos
automáticos de cobro no pueden detenerse y que, si se cobra antes de finalizar
el ajuste, tramitarían una devolución. No precisó un importe de devolución:
no asumir que todo lo reclamado ya fue aprobado ni garantizado. No se
obtuvo una fecha de vencimiento concreta de la excepción de reactivación.
Confirmó que ya contactó al responsable del caso para monitorizarlo y mantener
activa la cuenta. Se pidió conservar abierto **77760956** y cerrar solamente
el chat/caso adicional de hoy, incorporando el resultado y el plazo al caso
original y enviando el transcript al administrador.

**Confirmación adicional de continuidad:** Daniel pidió volver a preguntar en
el chat que seguía abierto. Se preguntó explícitamente si mantendrían la
cuenta y el proyecto activos durante toda la revisión de 5–10 días hábiles,
hasta una decisión del caso 77760956, sin pagar primero Geocoding, y si existía
vencimiento o condición de nueva suspensión. Jocelyn respondió por escrito:

> We will monitor your case and make sure to keep your billing account until we have the final feedback from the internal team regarding the adjustment request.

En el contexto de la reapertura y de su confirmación previa de mantener activa
la cuenta, confirma continuidad hasta la respuesta final del equipo interno.
No fijó una fecha de vencimiento de calendario ni modificó la aclaración sobre
los cobros automáticos. No interpretar esta continuidad como aprobación del
ajuste, como garantía de reembolso total o como garantía de disponibilidad
de todos los servicios ajena al estado de facturación. Constancia local:
`outputs/support/google-continuidad-hasta-respuesta-final-2026-11-23.jpg`.

Evidencias locales ignoradas: `outputs/support/suspension-verificada-2026-11-23.json`,
`outputs/support/escalacion-suspension-enviada-2026-11-23.jpg` y
`outputs/support/chat-suspension-2026-11-23.txt`. También:
`outputs/support/google-reactivacion-aprobada-2026-11-23.jpg`,
`outputs/support/reactivacion-verificada-2026-11-23.json` y
`outputs/support/cuotas-firestore-2026-11-23.json`,
`outputs/support/acceso-verificado-2026-11-23.json` y
`outputs/support/google-condiciones-reactivacion-2026-11-23.jpg`.
