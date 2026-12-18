import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const html=readFileSync(new URL('../frontend/operation-center-private.html',import.meta.url),'utf8');
const js=readFileSync(new URL('../frontend/js/operation-center-private.js',import.meta.url),'utf8');

assert.match(html,/data-real-operation-list/,'Debe existir un listado separado para operaciones empresariales reales.');
assert.match(html,/data-register-form/,'Debe existir un alta de cuenta independiente del alta empresarial.');
assert.doesNotMatch(html,/data-register-company/,'El registro de una cuenta real no debe obligar a elegir una empresa ficticia.');
assert.match(html,/Crear cuenta de acceso/,'La pantalla debe permitir crear una cuenta de acceso normal.');
assert.match(html,/el CEO de FIA&CO revise el alta/,'La entrada debe dirigir al alta empresarial con aprobación manual.');
assert.match(js,/async function signUp\(event\)[\s\S]*?supabase\.signUp\(email,password,\{display_name:displayName\}\)/,'El registro de cuenta no debe crear una solicitud piloto sintética.');
assert.doesNotMatch(js,/async function signUp\(event\)[\s\S]*?pilot_requested:true/,'El registro real no debe marcar la cuenta como solicitud piloto.');
assert.match(js,/rpc\/request_business_registration/,'La empresa debe solicitarse mediante el alta empresarial protegida.');
assert.match(js,/Cuenta sin acceso piloto/,'Una cuenta autenticada sin membresía piloto debe recibir la indicación del acceso piloto.');
assert.match(html,/data-access-request-form/,'La solicitud piloto debe estar separada del alta empresarial revisada por el CEO.');

assert.match(html,/data-real-incident-form/,'Debe existir un formulario específico para incidencias reales.');
assert.match(html,/data-synthetic-scenario/,'Los controles de simulación deben estar aislados del flujo real.');

assert.match(js,/organizations\.is_synthetic=eq\.false&organizations\.status=eq\.active/,'La lista de empresas del usuario debe limitarse a sus membresías reales y activas.');
assert.match(js,/is_synthetic=eq\.false&order=updated_at\.desc/,'La consulta de operaciones reales debe quedar filtrada y protegida por RLS.');
assert.match(js,/state\.realOperations=operations\.filter\(item=>item\.is_synthetic===false\)/,'El listado debe incluir los borradores reales propios además de operaciones compartidas.');
assert.match(js,/state\.soloFirstOperations=operations\.filter\(item=>item\.is_synthetic===false&&item\.created_by===state\.user\?\.id/,'La gestión de enlaces externos debe quedar limitada al creador de la operación.');
assert.match(js,/open\.addEventListener\('click',\(\)=>loadDetail\(operation\)\)/,'Las operaciones compartidas deben abrir el detalle autenticado existente.');
assert.match(js,/\$\('\[data-synthetic-scenario\]',ui\.detail\)\.hidden=op\.is_synthetic!==true/,'Las simulaciones no deben aparecer en operaciones reales.');
assert.match(js,/\$\('\[data-real-incident-form\]',ui\.detail\)\.hidden=op\.is_synthetic===true\|\|\['completed','cancelled'\]\.includes\(op\.status\)\|\|!acceptedRealParticipant/,'Solo participantes empresariales que ya aceptaron pueden registrar incidencias y nunca en expedientes cerrados.');
assert.match(js,/metadata:\{synthetic:state\.selected\?\.is_synthetic===true\}/,'La confirmación debe reflejar el tipo real de expediente.');
assert.match(js,/async function submitRealIncident\(event\)[\s\S]*?getPendingRequestKey\('real_operation_incident'/,'El registro de incidencias reales debe reutilizar una clave idempotente.');
assert.match(js,/IDEMPOTENCY_KEY_REUSED[\s\S]*?clearPendingRequestKey\(pending\.storageKey\)/,'Una incidencia repetida debe verificarse antes de confirmar.');
assert.match(js,/async function resolveRealIncident\(incident\)[\s\S]*?state\.selected\.created_by!==state\.user\?\.id/,'La interfaz solo debe ofrecer resolución al creador de la operación.');
assert.match(js,/realIncidentActions\.append\(button\)/,'Las incidencias abiertas deben ofrecer resolución cuando corresponda.');
assert.match(js,/op\.is_synthetic===false&&acceptedRealParticipant&&op\.created_by===state\.user\?\.id/,'Solo el creador que haya aceptado su participación puede resolver incidencias reales.');

assert.match(html,/data-real-operation-create-form/,'Debe existir un formulario para crear borradores tripartitos reales.');
assert.match(html,/data-real-operation-create-message/,'El formulario debe explicar los requisitos de acceso empresarial.');
assert.match(html,/name="seller"/,'Debe seleccionar una empresa vendedora.');
assert.match(html,/name="carrier"/,'Debe seleccionar una empresa transportista.');
assert.match(html,/name="buyer"/,'Debe seleccionar una empresa compradora.');
assert.match(html,/data-search-partner="seller"/,'Debe existir búsqueda de empresas vendedoras aprobadas.');
assert.match(html,/data-search-partner="carrier"/,'Debe existir búsqueda de empresas transportistas aprobadas.');
assert.match(html,/data-search-partner="buyer"/,'Debe existir búsqueda de empresas compradoras aprobadas.');
assert.match(js,/organizations\.length===0/,'El formulario debe poder iniciarse desde una sola empresa propia.');
assert.match(js,/create_real_operation_draft/,'La creación real debe tener clave idempotente propia.');
assert.match(js,/\/rest\/v1\/rpc\/create_operation_draft/,'La interfaz debe llamar al RPC real de borradores, no al RPC sintético.');
assert.match(js,/target_seller_organization:\s*seller/,'La solicitud debe enviar el vendedor al RPC real.');
assert.match(js,/target_carrier_organization:\s*carrier/,'La solicitud debe enviar el transportista al RPC real.');
assert.match(js,/target_buyer_organization:\s*buyer/,'La solicitud debe enviar el comprador al RPC real.');
assert.match(js,/state\.soloFirstOrganizations\.some\(item=>item\.organization_id===owner\)/,'La empresa responsable debe pertenecer al usuario.');
assert.match(js,/rpc\/search_operation_partner_organizations/,'La búsqueda debe usar el RPC restringido del servidor.');
assert.match(js,/state\.partnerSearchResults\.seller\.some/,'Cada papel debe seleccionarse entre los resultados devueltos por el servidor.');
assert.match(js,/async function publishRealOperationDraft[\s\S]*?rpc\/transition_operation/,'La publicación debe pasar por la transición protegida por L3.');
assert.match(js,/TRUST_LEVEL_REQUIRED:L3_SHARED/,'La interfaz debe explicar el bloqueo de publicación sin L3.');
assert.match(html,/data-ceo-authority-panel/,'Debe existir el panel privado de nombramiento empresarial controlado por el CEO.');
assert.match(js,/rpc\/list_organization_authority_candidates/,'La lista de candidatos debe estar protegida por el servidor.');
assert.match(js,/rpc\/authorize_organization_l3_authority/,'El nombramiento debe usar el RPC auditado del CEO.');
assert.match(js,/No se ha concedido administración de plataforma/,'El nombramiento de autoridad empresarial no debe conceder administración de plataforma.');
assert.match(js,/Las invitaciones todavía no están publicadas y no se han enviado correos/,'La creación debe diferenciar borrador de invitación publicada y no enviar correos.');

assert.ok(js.includes("operation_confirmations?select=id,participant_role,confirmation_type,confirmed_by,confirmed_at"),'El detalle real debe consultar las confirmaciones registradas para evitar acciones duplicadas.');
assert.ok(js.includes("if(role==='seller'&&status==='accepted')")&&js.includes("add('terms','Confirmar condiciones')")&&js.indexOf("add('terms','Confirmar condiciones')")<js.indexOf("add('dispatch','Confirmar expedición')"),'El vendedor debe confirmar condiciones antes de expedir.');
assert.ok(js.includes("else if(role==='carrier'&&status==='accepted')")&&js.includes("add('pickup','Confirmar recogida')"),'El transportista solo puede confirmar recogida mientras la operación está aceptada.');
assert.ok(js.includes("else if(role==='carrier'&&status==='in_transit')")&&js.includes("add('delivery','Confirmar entrega')"),'La entrega solo debe ofrecerse cuando la operación esté en tránsito.');
assert.ok(js.includes("else if(role==='buyer'&&['delivered','completed'].includes(status))")&&js.includes("add('receipt','Confirmar recepción')")&&js.includes("add('completion','Confirmar cierre')"),'El comprador debe poder confirmar recepción y cierre sin perder la segunda acción al completarse el expediente.');
assert.ok(js.includes("async function refreshRealOperation(operationId)")&&js.includes("state.realOperations.find(item=>item.id===operationId)")&&js.includes("loadDetail(updated)"),'Las acciones reales deben recargar el expediente real y no depender del listado sintético.');

console.log('Real enterprise operation UI contract passed');
